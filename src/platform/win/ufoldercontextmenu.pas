unit uFolderContextMenu;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, ExtCtrls, Process, uFileView, uFile;

const FolderMenuFirstCommand = $8000;
type
  TFolderMenuCommand = (fmcNewTab, fmcBookmark, fmcOpen, fmcRename);
  TFolderMenuExecute = procedure(View: TFileView; Files: TFiles; Command: TFolderMenuCommand) of object;
  TFolderMenuFallback = procedure(View: TFileView; X, Y: Integer) of object;

  { The GUI never constructs or invokes a folder shell extension. One bounded
    request goes to the native helper; a timer observes it without waiting. }
  TWindowsFolderMenu = class(TComponent)
  private
    FProcess: TProcess;
    FTimer: TTimer;
    FView: TFileView;
    FFiles: TFiles;
    FPath, FRequest: String;
    FX, FY: Integer;
    FStarted: QWord;
    FReady: Boolean;
    FOnExecute: TFolderMenuExecute;
    FOnFallback: TFolderMenuFallback;
    procedure Poll(Sender: TObject);
    procedure Clear(TerminateHelper: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function Show(View: TFileView; Files: TFiles; X, Y: Integer;
      const NewTabCaption, BookmarkCaption: String): Boolean;
    property OnExecute: TFolderMenuExecute read FOnExecute write FOnExecute;
    property OnFallback: TFolderMenuFallback read FOnFallback write FOnFallback;
  end;

implementation

uses Windows, Forms, Controls, uGlobsPaths, uDarkStyle, uDebug, JwaWinUser;

function DeleteMenuHostTree(Key: HKEY; SubKey: PWideChar): LongInt; stdcall;
  external 'advapi32.dll' name 'RegDeleteTreeW';

constructor TWindowsFolderMenu.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 50;
  FTimer.OnTimer := @Poll;
end;

destructor TWindowsFolderMenu.Destroy;
begin
  Clear(True);
  inherited Destroy;
end;

procedure TWindowsFolderMenu.Clear(TerminateHelper: Boolean);
var Key: UnicodeString;
begin
  FTimer.Enabled := False;
  if Assigned(FProcess) and TerminateHelper and FProcess.Running then FProcess.Terminate(0);
  if Assigned(FProcess) and TerminateHelper then
  begin
    Key := 'Software\FantazFileExplorer\MenuHosts\' + UnicodeString(IntToStr(FProcess.ProcessID));
    DeleteMenuHostTree(HKEY_CURRENT_USER, PWideChar(Key));
  end;
  FreeAndNil(FProcess);
  if Assigned(FView) then FView.RemoveFreeNotification(Self);
  FView := nil;
  FreeAndNil(FFiles);
  if FRequest <> '' then SysUtils.DeleteFile(FRequest);
  FRequest := '';
  FReady := False;
end;

procedure TWindowsFolderMenu.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FView) then
  begin
    FView := nil;
    Clear(True);
  end;
end;

function TWindowsFolderMenu.Show(View: TFileView; Files: TFiles; X, Y: Integer;
  const NewTabCaption, BookmarkCaption: String): Boolean;
var
  Stream: TFileStream;
  I: Integer;
  Value: LongWord;
  ParentWindow: QWord;
  Helper: String;
  procedure WriteString(const Text: String);
  var Wide: UnicodeString; Count: LongWord;
  begin
    Wide := UTF8Decode(Text);
    Count := Length(Wide);
    Stream.WriteBuffer(Count, SizeOf(Count));
    if Count > 0 then Stream.WriteBuffer(Wide[1], Count * SizeOf(WideChar));
  end;
begin
  Result := False;
  Clear(True);
  Helper := gpExePath + 'fantaz-shell.exe';
  if not FileExists(Helper) or (Files.Count = 0) or (Files.Count > 4096) then Exit;
  FView := View;
  View.FreeNotification(Self);
  FPath := View.CurrentPath;
  FFiles := Files.Clone;
  FX := X; FY := Y;
  try
    FRequest := SysUtils.GetTempFileName(GetTempDir(False), 'fzm');
    Stream := TFileStream.Create(FRequest, fmCreate);
    try
      Value := $314D5A46;
      Stream.WriteBuffer(Value, SizeOf(Value));
      Stream.WriteBuffer(X, SizeOf(X));
      Stream.WriteBuffer(Y, SizeOf(Y));
      ParentWindow := GetParentForm(View).Handle;
      Stream.WriteBuffer(ParentWindow, SizeOf(ParentWindow));
      Value := Ord(g_darkModeEnabled);
      if GetKeyState(VK_SHIFT) < 0 then Value := Value or 2;
      Stream.WriteBuffer(Value, SizeOf(Value));
      Value := Files.Count;
      Stream.WriteBuffer(Value, SizeOf(Value));
      for I := 0 to Files.Count - 1 do WriteString(Files[I].FullPath);
      Value := 2;
      Stream.WriteBuffer(Value, SizeOf(Value));
      WriteString(NewTabCaption);
      WriteString(BookmarkCaption);
    finally Stream.Free; end;
    FProcess := TProcess.Create(Self);
    FProcess.Executable := Helper;
    FProcess.Parameters.Add('--folder-menu');
    FProcess.Parameters.Add(FRequest);
    FProcess.Execute;
    JwaWinUser.AllowSetForegroundWindow(FProcess.ProcessID);
    FStarted := GetTickCount64;
    FTimer.Enabled := True;
    Result := True;
  except
    on E: Exception do
    begin
      DCDebug('Folder context helper: ', E.Message);
      Clear(True);
    end;
  end;
end;

procedure TWindowsFolderMenu.Poll(Sender: TObject);
var
  Window: HWND;
  ProcessId: DWORD;
  Status: LongWord;
  View: TFileView;
  Files: TFiles;
  CanExecute, Fallback: Boolean;
begin
  if not Assigned(FProcess) then Exit;
  if FProcess.Running then
  begin
    Window := FindWindowW('FantazFolderMenuWindow', PWideChar(UTF8Decode(FRequest)));
    if Window <> 0 then
    begin
      GetWindowThreadProcessId(Window, @ProcessId);
      if ProcessId = FProcess.ProcessID then
      begin
        Status := PtrUInt(GetPropW(Window, 'Fantaz.FolderMenuReady.v1'));
        FReady := FReady or (Status <> 0);
        if Status = 2 then
        begin
          // A native app command may own a long-lived dialog. Its helper can
          // finish independently; closing Fantaz must not kill that operation.
          Clear(False);
          Exit;
        end;
      end;
    end;
    if FReady or (GetTickCount64 - FStarted < 3000) then Exit;
    DCDebug('Folder context helper timed out; showing Fantaz actions.');
    Status := 1;
  end
  else Status := FProcess.ExitStatus;
  View := FView;
  Files := FFiles;
  FFiles := nil;
  CanExecute := Assigned(View) and (View.CurrentPath = FPath);
  Fallback := (Status > 0) and (Status < FolderMenuFirstCommand);
  Clear(True);
  try
    if not CanExecute then Exit;
    if Fallback and Assigned(FOnFallback) then FOnFallback(View, FX, FY)
    else if (Status >= FolderMenuFirstCommand) and
      (Status <= FolderMenuFirstCommand + Ord(High(TFolderMenuCommand))) and Assigned(FOnExecute) then
      FOnExecute(View, Files, TFolderMenuCommand(Status - FolderMenuFirstCommand));
  finally Files.Free; end;
end;

end.
