unit uExplorerReplacement;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Windows;

type
  TExplorerReplacementStatus = (ersWindows, ersFantaz, ersCustom);

  { Uses the same per-user verbs and IPC arguments as
    tools/set-default-file-manager.ps1. No shell extensions are loaded. }
  TExplorerReplacement = class
  private
    FClassesPath: UnicodeString;
    FNotifyShell: Boolean;
  protected
    procedure BeforeWrite(Index: Integer); virtual;
  public
    constructor Create(const ClassesPath: UnicodeString = 'Software\Classes';
      NotifyShell: Boolean = True);
    function Status(out RegisteredApplication: String): TExplorerReplacementStatus;
    procedure Apply(ReplaceExplorer: Boolean; const Application: String);
  end;

implementation

uses ShellApi;

const
  WinEClass = 'CLSID\{52205fd8-5dfb-447d-801a-d0b52f2e83e1}';

type
  TRegValue = record
    Exists: Boolean;
    Kind: DWORD;
    Data: TBytes;
  end;
  TSetting = record
    Path, Name, Value: UnicodeString;
    // Only these settings determine which manager opens folders.
    IsAssociation: Boolean;
  end;
  TSettings = array of TSetting;

function Settings(const Application: String): TSettings;
var
  FolderClass, Verb: UnicodeString;
  FolderCommand, LaunchCommand: UnicodeString;
  procedure Add(const Path, Name, Value: UnicodeString; Association: Boolean = False);
  var I: Integer;
  begin
    I := Length(Result);
    SetLength(Result, I + 1);
    Result[I].Path := Path;
    Result[I].Name := Name;
    Result[I].Value := Value;
    Result[I].IsAssociation := Association;
  end;
begin
  Result := nil;
  // Native reveal requests deliver the selected child through IShellView after
  // opening the parent. A plain shell command receives only the folder path.
  FolderCommand := '"' + UTF8Decode(ExtractFilePath(Application)) + 'fantaz-shell.exe" "%1"';
  LaunchCommand := '"' + UTF8Decode(Application) + '" --client --no-splash';
  for FolderClass in ['Directory', 'Drive'] do
  begin
    Add(FolderClass + '\shell', '', 'DoubleCommander', True);
    Add(FolderClass + '\shell\DoubleCommander', '', 'Open in Fantaz File Explorer');
    Add(FolderClass + '\shell\DoubleCommander', 'Icon', UTF8Decode(Application));
    Add(FolderClass + '\shell\DoubleCommander\command', '', FolderCommand, True);
    Add(FolderClass + '\shell\open\command', '', FolderCommand, True);
    Add(FolderClass + '\shell\open\command', 'DelegateExecute', '', True);
    Add(FolderClass + '\shell\DoubleCommanderExplorer', '', 'Open in File Explorer');
    Add(FolderClass + '\shell\DoubleCommanderExplorer', 'Icon',
      UTF8Decode(SysUtils.GetEnvironmentVariable('WINDIR')) + '\explorer.exe');
    Add(FolderClass + '\shell\DoubleCommanderExplorer\command', '',
      '"' + UTF8Decode(SysUtils.GetEnvironmentVariable('WINDIR')) + '\explorer.exe" "%1"');
  end;
  Add('Folder\shell', '', 'open', True);
  for Verb in ['open', 'OpenNewWindow'] do
  begin
    Add(WinEClass + '\shell\' + Verb + '\command', '', LaunchCommand, True);
    Add(WinEClass + '\shell\' + Verb + '\command', 'DelegateExecute', '', True);
  end;
end;

procedure CheckRegistry(Code: LongInt);
begin
  if Code <> ERROR_SUCCESS then RaiseLastOSError(Code);
end;

function ReadValue(const Path, Name: UnicodeString): TRegValue;
var
  Key: HKEY;
  Code: LongInt;
  Size: DWORD;
begin
  Result := Default(TRegValue);
  Code := RegOpenKeyExW(HKEY_CURRENT_USER, PWideChar(Path), 0, KEY_QUERY_VALUE, Key);
  if Code in [ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND] then Exit;
  CheckRegistry(Code);
  try
    Size := 0;
    Code := RegQueryValueExW(Key, PWideChar(Name), nil, @Result.Kind, nil, @Size);
    if Code = ERROR_FILE_NOT_FOUND then Exit;
    CheckRegistry(Code);
    SetLength(Result.Data, Size);
    if Size > 0 then
      CheckRegistry(RegQueryValueExW(Key, PWideChar(Name), nil, @Result.Kind,
        @Result.Data[0], @Size));
    Result.Exists := True;
  finally
    RegCloseKey(Key);
  end;
end;

function StringValue(const Value: UnicodeString): TRegValue;
begin
  Result.Exists := True;
  Result.Kind := REG_SZ;
  SetLength(Result.Data, (Length(Value) + 1) * SizeOf(WideChar));
  if Length(Value) > 0 then Move(Value[1], Result.Data[0], Length(Value) * SizeOf(WideChar));
  Result.Data[High(Result.Data)] := 0;
  Result.Data[High(Result.Data) - 1] := 0;
end;

function ValueString(const Value: TRegValue): String;
var Text: UnicodeString;
begin
  Result := '';
  if not Value.Exists or not (Value.Kind in [REG_SZ, REG_EXPAND_SZ]) then Exit;
  SetLength(Text, Length(Value.Data) div SizeOf(WideChar));
  if Length(Text) > 0 then Move(Value.Data[0], Text[1], Length(Text) * SizeOf(WideChar));
  while (Length(Text) > 0) and (Text[Length(Text)] = #0) do SetLength(Text, Length(Text) - 1);
  Result := UTF8Encode(Text);
end;

procedure WriteValue(const Path, Name: UnicodeString; const Value: TRegValue);
var
  Key: HKEY;
  Code: LongInt;
  Data: Pointer;
begin
  if Value.Exists then
    Code := RegCreateKeyExW(HKEY_CURRENT_USER, PWideChar(Path), 0, nil, 0,
      KEY_SET_VALUE, nil, Key, nil)
  else
    Code := RegOpenKeyExW(HKEY_CURRENT_USER, PWideChar(Path), 0, KEY_SET_VALUE, Key);
  if not Value.Exists and (Code in [ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND]) then Exit;
  CheckRegistry(Code);
  try
    if Value.Exists then
    begin
      Data := nil;
      if Length(Value.Data) > 0 then Data := @Value.Data[0];
      CheckRegistry(RegSetValueExW(Key, PWideChar(Name), 0, Value.Kind, Data, Length(Value.Data)));
    end
    else
    begin
      Code := RegDeleteValueW(Key, PWideChar(Name));
      if Code <> ERROR_FILE_NOT_FOUND then CheckRegistry(Code);
    end;
  finally
    RegCloseKey(Key);
  end;
end;

procedure RemoveEmptyKeys(const Path, StopAt: UnicodeString);
var
  Current: UnicodeString;
  Key: HKEY;
  SubKeys, Values: DWORD;
  Separator: Integer;
begin
  Current := Path;
  while Length(Current) > Length(StopAt) do
  begin
    if RegOpenKeyExW(HKEY_CURRENT_USER, PWideChar(Current), 0, KEY_READ, Key) <> ERROR_SUCCESS then Exit;
    try
      if RegQueryInfoKeyW(Key, nil, nil, nil, @SubKeys, nil, nil, @Values,
        nil, nil, nil, nil) <> ERROR_SUCCESS then Exit;
    finally
      RegCloseKey(Key);
    end;
    if (SubKeys <> 0) or (Values <> 0) then Exit;
    // Never recursively remove a key or discard unrelated values.
    if RegDeleteKeyW(HKEY_CURRENT_USER, PWideChar(Current)) <> ERROR_SUCCESS then Exit;
    Separator := Length(Current);
    while (Separator > 0) and (Current[Separator] <> '\') do Dec(Separator);
    Current := Copy(Current, 1, Separator - 1);
  end;
end;

constructor TExplorerReplacement.Create(const ClassesPath: UnicodeString; NotifyShell: Boolean);
begin
  inherited Create;
  FClassesPath := ClassesPath;
  while (Length(FClassesPath) > 0) and (FClassesPath[Length(FClassesPath)] = '\') do
    Delete(FClassesPath, Length(FClassesPath), 1);
  FNotifyShell := NotifyShell;
end;

procedure TExplorerReplacement.BeforeWrite(Index: Integer);
begin
end;

function TExplorerReplacement.Status(out RegisteredApplication: String): TExplorerReplacementStatus;
var
  Items: TSettings;
  Value: TRegValue;
  Command: String;
  I, QuoteEnd: Integer;
  Native: Boolean;
begin
  RegisteredApplication := '';
  Command := ValueString(ReadValue(FClassesPath + '\Directory\shell\DoubleCommander', 'Icon'));
  if Command <> '' then RegisteredApplication := Command;
  Command := ValueString(ReadValue(FClassesPath + '\Directory\shell\DoubleCommander\command', ''));
  if (RegisteredApplication = '') and (Length(Command) > 1) and (Command[1] = '"') then
  begin
    QuoteEnd := Pos('"', Copy(Command, 2, MaxInt));
    if QuoteEnd > 0 then RegisteredApplication := Copy(Command, 2, QuoteEnd - 1);
  end;
  Items := Settings(RegisteredApplication);
  Native := True;
  Result := ersFantaz;
  for I := 0 to High(Items) do
  begin
    Value := ReadValue(FClassesPath + '\' + Items[I].Path, Items[I].Name);
    if Items[I].IsAssociation and
       (Pos('\DoubleCommander\', Items[I].Path) = 0) then
      Native := Native and not Value.Exists;
    if not Value.Exists or (Value.Kind <> REG_SZ) or
       (ValueString(Value) <> UTF8Encode(Items[I].Value)) then Result := ersCustom;
  end;
  if Native then Result := ersWindows
  else if (RegisteredApplication = '') or not FileExists(UTF8Decode(RegisteredApplication)) then Result := ersCustom;
end;

procedure TExplorerReplacement.Apply(ReplaceExplorer: Boolean; const Application: String);
var
  Items: TSettings;
  Previous: array of TRegValue;
  I, J: Integer;
  Value: TRegValue;
  RollbackError: String;
begin
  if ReplaceExplorer and not FileExists(UTF8Decode(Application)) then
    raise Exception.CreateFmt('Application not found: %s', [Application]);
  if ReplaceExplorer and not FileExists(UTF8Decode(ExtractFilePath(Application) + 'fantaz-shell.exe')) then
    raise Exception.Create('The native folder-opening helper is missing. Use a complete Fantaz portable package.');
  Items := Settings(Application);
  SetLength(Previous, Length(Items));
  // Read everything before the first change. Retain original value types/data.
  for I := 0 to High(Items) do
    Previous[I] := ReadValue(FClassesPath + '\' + Items[I].Path, Items[I].Name);
  I := 0;
  try
    for I := 0 to High(Items) do
    begin
      BeforeWrite(I);
      Value := Default(TRegValue);
      if ReplaceExplorer then Value := StringValue(Items[I].Value);
      // Removing the per-user overrides restores Windows' native, machine-wide
      // implementation. The old integration backup may contain uninstalled Opus.
      WriteValue(FClassesPath + '\' + Items[I].Path, Items[I].Name, Value);
    end;
  except
    on E: Exception do
    begin
      RollbackError := '';
      for J := I - 1 downto 0 do
        try
          WriteValue(FClassesPath + '\' + Items[J].Path, Items[J].Name, Previous[J]);
        except
          on R: Exception do RollbackError := LineEnding + 'Rollback: ' + R.Message;
        end;
      if RollbackError <> '' then raise Exception.Create(E.Message + RollbackError);
      raise;
    end;
  end;
  if not ReplaceExplorer then
    for I := High(Items) downto 0 do
      RemoveEmptyKeys(FClassesPath + '\' + Items[I].Path, FClassesPath);
  if FNotifyShell then SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_FLUSHNOWAIT, nil, nil);
end;

end.
