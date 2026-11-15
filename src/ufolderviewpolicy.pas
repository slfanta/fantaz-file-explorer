unit uFolderViewPolicy;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, SyncObjs;

type
  TFolderTemplate = (ftUnspecified, ftGeneral, ftDocuments, ftMusic, ftPictures, ftVideos);
  TFolderTemplateResult = record
    Token: QWord;
    Path: String;
    Template: TFolderTemplate;
  end;
  TFolderTemplateResolver = function(const Path: String): TFolderTemplate;

  { One sleeping worker reads bounded folder metadata. It never enumerates
    contents or touches controls. Results have tokens so navigation can discard
    stale replies. The worker owns its state and can finish safely after close. }
  TFolderTemplateWorker = class(TThread)
  private
    FLock: TCriticalSection;
    FWake: SyncObjs.TEvent;
    FStopping: Boolean;
    FJobs, FResults: array of TFolderTemplateResult;
    FResolver: TFolderTemplateResolver;
    procedure Execute; override;
  public
    constructor Create(Resolver: TFolderTemplateResolver = nil);
    destructor Destroy; override;
    procedure Request(Token: QWord; const Path: String);
    function TakeResult(out Value: TFolderTemplateResult): Boolean;
    procedure Stop;
  end;

function FolderTemplateFromName(const Name: String): TFolderTemplate;
function ReadFolderTemplate(const Path: String): TFolderTemplate;
function UsesMediaCollection(Template: TFolderTemplate): Boolean;

implementation

uses {$IFDEF MSWINDOWS}Windows{$ELSE}Math{$ENDIF};

function FolderTemplateFromName(const Name: String): TFolderTemplate;
var Value: String;
begin
  Value := LowerCase(Trim(Name));
  Result := ftUnspecified;
  if (Value = 'generic') or (Value = 'notspecified') or (Value = 'general') then Result := ftGeneral
  else if Value = 'documents' then Result := ftDocuments
  else if (Value = 'music') or (Value = 'musicalbum') or (Value = 'musicartist') then Result := ftMusic
  else if (Value = 'pictures') or (Value = 'photoalbum') then Result := ftPictures
  else if Value = 'videos' then Result := ftVideos;
end;

function UsesMediaCollection(Template: TFolderTemplate): Boolean;
begin
  Result := Template in [ftPictures, ftVideos];
end;

function ReadFolderTemplate(const Path: String): TFolderTemplate;
{$IFDEF MSWINDOWS}
var
  IniPath: UnicodeString;
  Buffer: array[0..255] of WideChar;
  Data: WIN32_FILE_ATTRIBUTE_DATA;
{$ENDIF}
begin
  Result := ftUnspecified;
  {$IFDEF MSWINDOWS}
  // Customize -> Optimize this folder for writes this explicit template.
  // GetPrivateProfileStringW handles Windows' UTF-16 desktop.ini files as well
  // as ANSI ones. Limit input and never sniff media or launch a shell provider.
  IniPath := UTF8Decode(IncludeTrailingPathDelimiter(Path) + 'desktop.ini');
  if not GetFileAttributesExW(PWideChar(IniPath), GetFileExInfoStandard, @Data) or
     (Data.nFileSizeHigh <> 0) or (Data.nFileSizeLow > 65536) then Exit;
  Buffer[0] := #0;
  GetPrivateProfileStringW('ViewState', 'FolderType', '', Buffer, Length(Buffer), PWideChar(IniPath));
  Result := FolderTemplateFromName(UTF8Encode(UnicodeString(PWideChar(@Buffer[0]))));
  {$ENDIF}
end;

constructor TFolderTemplateWorker.Create(Resolver: TFolderTemplateResolver);
begin
  inherited Create(True);
  FLock := SyncObjs.TCriticalSection.Create;
  FWake := SyncObjs.TEvent.Create(nil, False, False, '');
  FResolver := Resolver;
  if not Assigned(FResolver) then FResolver := @ReadFolderTemplate;
  Start;
end;

destructor TFolderTemplateWorker.Destroy;
begin
  FWake.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TFolderTemplateWorker.Request(Token: QWord; const Path: String);
var N: Integer;
begin
  FLock.Acquire;
  try
    N := Length(FJobs);
    // A burst of tab changes should not produce an unbounded metadata queue.
    if N >= 128 then N := 127;
    SetLength(FJobs, N + 1);
    FJobs[N] := Default(TFolderTemplateResult);
    FJobs[N].Token := Token;
    FJobs[N].Path := Path;
    FWake.SetEvent;
  finally FLock.Release; end;
end;

function TFolderTemplateWorker.TakeResult(out Value: TFolderTemplateResult): Boolean;
var N: Integer;
begin
  FLock.Acquire;
  try
    N := Length(FResults);
    Result := N > 0;
    if Result then
    begin
      Value := FResults[0];
      if N > 1 then FResults[0] := FResults[N - 1];
      SetLength(FResults, N - 1);
    end;
  finally FLock.Release; end;
end;

procedure TFolderTemplateWorker.Stop;
begin
  FLock.Acquire;
  try
    FStopping := True;
    FreeOnTerminate := True;
    FWake.SetEvent;
  finally FLock.Release; end;
end;

procedure TFolderTemplateWorker.Execute;
type
  TCacheEntry = record
    Path: String;
    Template: TFolderTemplate;
    ReadAt: QWord;
  end;
var
  Job: TFolderTemplateResult;
  Cache: array of TCacheEntry;
  N, I, Found: Integer;
  HaveJob: Boolean;
begin
  Cache := nil;
  repeat
    HaveJob := False;
    FLock.Acquire;
    try
      if FStopping then Exit;
      N := Length(FJobs);
      if N > 0 then
      begin
        // Most recent navigation first; obsolete replies are ignored by token.
        Job := FJobs[N - 1];
        SetLength(FJobs, N - 1);
        HaveJob := True;
      end;
    finally FLock.Release; end;
    if not HaveJob then
    begin
      FWake.WaitFor(INFINITE);
      Continue;
    end;
    Found := -1;
    for I := 0 to High(Cache) do
      if SameText(Cache[I].Path, Job.Path) and (GetTickCount64 - Cache[I].ReadAt < 2000) then
      begin
        Found := I;
        Break;
      end;
    if Found >= 0 then Job.Template := Cache[Found].Template
    else
    begin
      try Job.Template := FResolver(Job.Path);
      except Job.Template := ftUnspecified; end;
      N := Length(Cache);
      if N >= 128 then
      begin
        Found := 0;
        for I := 1 to High(Cache) do
          if Cache[I].ReadAt < Cache[Found].ReadAt then Found := I;
      end
      else
      begin
        Found := N;
        SetLength(Cache, N + 1);
      end;
      Cache[Found].Path := Job.Path;
      Cache[Found].Template := Job.Template;
      Cache[Found].ReadAt := GetTickCount64;
    end;
    FLock.Acquire;
    try
      if FStopping then Exit;
      N := Length(FResults);
      if N >= 128 then N := 127;
      SetLength(FResults, N + 1);
      FResults[N] := Job;
    finally FLock.Release; end;
  until False;
end;

end.
