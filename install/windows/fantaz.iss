; Fantaz File Explorer per-user Windows x64 installer.
; Application resources and GPL attribution remain in the shared payload.
#ifndef PackageDir
  #error PackageDir must name a clean portable payload
#endif
#ifndef ReleaseVersion
  #define ReleaseVersion "1.3.0"
#endif
#ifndef FileVersion
  #define FileVersion "1.3.0.0"
#endif
#ifndef OutputName
  #define OutputName "Fantaz-File-Explorer-win64-setup"
#endif

[Setup]
AppId={{E2FD8732-92B7-4C61-B147-D3677FF99C1D}
AppName=Fantaz File Explorer
AppVersion={#ReleaseVersion}
AppVerName=Fantaz File Explorer {#ReleaseVersion}
AppPublisher=Fantaz File Explorer contributors
AppCopyright=Double Commander contributors and Fantaz File Explorer contributors
VersionInfoProductName=Fantaz File Explorer
VersionInfoDescription=Fantaz File Explorer Setup
VersionInfoVersion={#FileVersion}
DefaultDirName={localappdata}\Programs\DoubleCommander
DefaultGroupName=Fantaz File Explorer
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile={#SourcePath}..\..\src\doublecmd.ico
UninstallDisplayName=Fantaz File Explorer
UninstallDisplayIcon={app}\doublecmd.exe
LicenseFile={#PackageDir}\doc\COPYING.txt
SourceDir={#PackageDir}
OutputBaseFilename={#OutputName}
Compression=lzma2
SolidCompression=yes
CloseApplications=no
RestartApplications=no
DisableProgramGroupPage=yes
UsePreviousTasks=yes

[Languages]
Name: english; MessagesFile: compiler:Default.isl

[Tasks]
Name: desktopicon; Description: Create a desktop shortcut; Flags: unchecked
Name: startonlogin; Description: Start Fantaz with Windows, quietly in the tray; Flags: unchecked

[Files]
Source: "*"; DestDir: "{app}"; Excludes: "settings\*"; Flags: ignoreversion recursesubdirs createallsubdirs
; Never overwrite or remove the user's saved preferences/bookmarks on upgrade
; or uninstall. The marker keeps this per-user install's settings together.
Source: "settings\*"; DestDir: "{app}\settings"; Flags: onlyifdoesntexist uninsneveruninstall recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Fantaz File Explorer"; Filename: "{app}\doublecmd.exe"; Parameters: "--client --no-splash"; WorkingDir: "{app}"
Name: "{userdesktop}\Fantaz File Explorer"; Filename: "{app}\doublecmd.exe"; Parameters: "--client --no-splash"; WorkingDir: "{app}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "FantazFileExplorer"; ValueData: """{app}\doublecmd.exe"" --client --no-splash --start-in-tray --config-dir=""{app}\settings"""; Tasks: startonlogin

[Run]
Filename: "{app}\doublecmd.exe"; Parameters: "--client --no-splash"; Description: Launch Fantaz File Explorer; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\integration\remove-owned-integration.ps1"" -ApplicationDir ""{app}"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveOwnedFantazIntegration"

[Code]
function CreateFileW(FileName: String; DesiredAccess, ShareMode, Security: LongWord;
  CreationDisposition, FlagsAndAttributes, TemplateFile: LongWord): THandle;
  external 'CreateFileW@kernel32.dll stdcall';
function CloseHandle(Handle: THandle): Boolean;
  external 'CloseHandle@kernel32.dll stdcall';

function ApplicationFileAvailable: Boolean;
var Handle: THandle;
begin
  Result := True;
  if not FileExists(ExpandConstant('{app}\doublecmd.exe')) then Exit;
  Handle := CreateFileW(ExpandConstant('{app}\doublecmd.exe'), $40000000, 7, 0, 3, 0, 0);
  Result := Handle <> THandle(-1);
  if Result then CloseHandle(Handle);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if not ApplicationFileAvailable then
    Result := 'Quit Fantaz File Explorer from its tray menu before updating. The installation folder must also be writable.';
end;

function InitializeUninstall: Boolean;
begin
  Result := ApplicationFileAvailable;
  if not Result and not UninstallSilent then
    MsgBox('Quit Fantaz File Explorer from its tray menu before uninstalling.', mbInformation, MB_OK);
end;
