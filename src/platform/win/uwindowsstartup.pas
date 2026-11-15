unit uWindowsStartup;

{$mode objfpc}{$H+}

interface

uses SysUtils;

const
  FantazStartupValue = 'FantazFileExplorer';
  WindowsRunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';

function WindowsStartupCommand(const Executable, ConfigDirectory: String): UnicodeString;
function WindowsStartupEnabled(const KeyPath: String = WindowsRunKey): Boolean;
procedure SetWindowsStartup(Enabled: Boolean; const Executable, ConfigDirectory: String;
  const KeyPath: String = WindowsRunKey);

implementation

uses Windows, Registry;

function WindowsStartupCommand(const Executable, ConfigDirectory: String): UnicodeString;
begin
  Result := '"' + UTF8Decode(Executable) + '" --client --no-splash --start-in-tray';
  if ConfigDirectory <> '' then
    Result := Result + ' --config-dir="' + UTF8Decode(ExcludeTrailingPathDelimiter(ConfigDirectory)) + '"';
end;

function WindowsStartupEnabled(const KeyPath: String): Boolean;
var Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(KeyPath) and Reg.ValueExists(FantazStartupValue) then
      Result := Reg.ReadString(FantazStartupValue) <> '';
  finally Reg.Free; end;
end;

procedure SetWindowsStartup(Enabled: Boolean; const Executable, ConfigDirectory, KeyPath: String);
var Reg: TRegistry;
begin
  if Enabled and not FileExists(UTF8Decode(Executable)) then
    raise Exception.CreateFmt('Application not found: %s', [Executable]);
  Reg := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Enabled then
    begin
      if not Reg.OpenKey(KeyPath, True) then RaiseLastOSError(Reg.LastError);
      Reg.WriteString(UnicodeString(FantazStartupValue), WindowsStartupCommand(Executable, ConfigDirectory));
    end
    else if Reg.OpenKey(KeyPath, False) and Reg.ValueExists(FantazStartupValue) then
      if not Reg.DeleteValue(FantazStartupValue) then RaiseLastOSError(Reg.LastError);
  finally Reg.Free; end;
end;

end.
