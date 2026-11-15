unit uTrayResidentTest;

{$mode objfpc}{$H+}

interface

procedure RunTrayResidentTest;

implementation

uses
  Classes, SysUtils, Windows, Registry, Forms, Process, SimpleIPC,
  fMain, uGlobs, uGlobsPaths, uCmdLineParams, uUniqueInstance,
  uWindowsStartup, uFile, uFileView, fOptionsFrame, fOptionsBehavior;

type
  TViewAccess = class(TFileView);
  TReadinessSink = class
    Calls: Integer;
    LastPath: String;
    procedure Receive(Sender: TObject; Params: TCommandLineParams);
  end;

procedure TReadinessSink.Receive(Sender: TObject; Params: TCommandLineParams);
begin
  Inc(Calls);
  LastPath := Params.ActivePanelPath;
end;

procedure Check(Value: Boolean; const Message: String);
begin
  if not Value then raise Exception.Create(Message);
end;

procedure PumpFor(Milliseconds: Integer);
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + QWord(Milliseconds);
  repeat
    Application.ProcessMessages;
    Sleep(2);
  until GetTickCount64 >= Deadline;
end;

procedure RunTrayResidentTest;
var
  AppWindow: HWND;
  ProcessId: DWORD;
  OriginalView: TFileView;
  Started, Deadline: QWord;
  I: Integer;
  Client: TProcess;
  Legacy: TCommandLineParams;
  IPC: TSimpleIPCClient;
  Data: TMemoryStream;
  Files: TFiles;
  FileStream: TFileStream;
  Target, TestKey: String;
  Reg: TRegistry;
  Options: TfrmOptionsBehavior;
  Host: TForm;
  CanClose, CancelSession: Boolean;
  ReadinessServer: TUniqueInstance;
  Sink: TReadinessSink;
  ReadinessName: String;
  procedure SendClient(Background, Quit, FileTarget, ExplicitClient: Boolean);
  begin
    Client := TProcess.Create(nil);
    try
      Client.Executable := ParamStr(0);
      Client.Options := [poNoConsole];
      Client.Parameters.Add('--servername=' + String(CommandLineParams.Servername));
      Client.Parameters.Add('--config-dir=' + gpCfgDir);
      Client.Parameters.Add('--no-splash');
      if Background then Client.Parameters.Add('--start-in-tray');
      if Quit then Client.Parameters.Add('--quit');
      if ExplicitClient then Client.Parameters.Add('--client');
      if FileTarget then Client.Parameters.Add(Target);
      Client.Execute;
      Deadline := GetTickCount64 + 8000;
      repeat PumpFor(10) until not Client.Running or (GetTickCount64 >= Deadline);
      Check(not Client.Running, 'Warm client exits after delivering IPC');
      Check(Client.ExitStatus = 0, 'Warm client succeeds');
    finally
      if Client.Running then Client.Terminate(1);
      Client.Free;
    end;
  end;
begin
  Check(CommandLineParams.StartInTray, 'Parse quiet startup flag');
  Check(gKeepRunningInTray, 'Resident behavior is the Windows default');
  Check(not frmMain.Visible, 'Quiet startup never shows the main window');
  Check(frmMain.MainTrayIcon.Visible, 'Quiet startup exposes the tray icon');
  Check(WantsToBeClient, 'Resident mode reuses the existing instance');
  AppWindow := frmMain.Handle;
  ProcessId := GetCurrentProcessId;
  OriginalView := frmMain.FrameLeft;
  PumpFor(200);
  Check(not frmMain.Visible and not Application.Terminated, 'Queued startup work leaves the resident hidden and alive');

  ReadinessName := 'fantaz-readiness-test-' + IntToStr(ProcessId);
  ReadinessServer := TUniqueInstance.Create(ReadinessName, '');
  Sink := TReadinessSink.Create;
  IPC := TSimpleIPCClient.Create(nil);
  Data := TMemoryStream.Create;
  try
    ReadinessServer.RunListen;
    IPC.ServerID := ReadinessName;
    IPC.Connect;
    FillChar(Legacy, SizeOf(Legacy), 0);
    Legacy.ActivePanelPath := 'early-startup-item.txt';
    Data.WriteBuffer(Legacy, SizeOf(Legacy));
    Data.Position := 0;
    IPC.SendMessage(Data.Size, Data);
    PumpFor(50);
    ReadinessServer.OnMessage := @Sink.Receive;
    Check(Sink.Calls = 0, 'Startup requests wait until application readiness');
    ReadinessServer.MarkReady;
    Check((Sink.Calls = 1) and (Sink.LastPath = 'early-startup-item.txt'),
      'Request received before the handler existed is delivered exactly once');
    PumpFor(30);
    Check(Sink.Calls = 1, 'Retained startup request is not duplicated');
  finally
    Data.Free;
    IPC.Free;
    ReadinessServer.Free;
    Sink.Free;
  end;

  TestKey := 'Software\FantazIntegrationTests\Startup-' + IntToStr(ProcessId);
  Reg := TRegistry.Create(KEY_ALL_ACCESS);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    Check(not WindowsStartupEnabled(TestKey), 'No test startup entry initially');
    SetWindowsStartup(True, ParamStr(0), gpCfgDir, TestKey);
    Check(WindowsStartupEnabled(TestKey), 'Enable quiet logon startup');
    Check(Reg.OpenKeyReadOnly(TestKey), 'Read dedicated startup test key');
    Check(Reg.ReadString(FantazStartupValue) = UTF8Encode(WindowsStartupCommand(ParamStr(0), gpCfgDir)),
      'Persist quoted app/config paths and --start-in-tray');
    Reg.CloseKey;
    Reg.OpenKey(TestKey, False);
    Reg.WriteString('AnotherApp', 'retain me');
    Reg.CloseKey;
    SetWindowsStartup(False, '', '', TestKey);
    Check(not WindowsStartupEnabled(TestKey), 'Disable logon startup');
    Reg.OpenKeyReadOnly(TestKey);
    Check(Reg.ReadString('AnotherApp') = 'retain me', 'Disabling startup preserves other entries');
    Reg.CloseKey;
  finally
    Reg.DeleteKey(TestKey);
    Reg.Free;
  end;
  gSaveConfiguration := False;
  gConfirmQuit := False;
  SendClient(True, False, False, True);
  Check(not frmMain.Visible, 'Duplicate startup launch does not open a window');
  Started := GetTickCount64;
  SendClient(False, False, False, False);
  Check(frmMain.Visible and (frmMain.Handle = AppWindow), 'Ordinary launch opens the resident window');
  Check(frmMain.FrameLeft = OriginalView, 'Warm reopen preserves loaded views and tab memory');
  WriteLn('Warm launch to the existing resident: ', GetTickCount64 - Started, ' ms');
  for I := 1 to 3 do
  begin
    frmMain.Close;
    PumpFor(30);
    Check(not frmMain.Visible and not Application.Terminated, 'Close hides instead of terminating');
    Check(frmMain.MainTrayIcon.Visible, 'Tray icon remains available after Close');
    frmMain.MainTrayIconClick(nil);
    PumpFor(30);
    Check(frmMain.Visible and (frmMain.Handle = AppWindow), 'Tray click restores the same window');
    frmMain.MainTrayIconClick(nil);
    Check(frmMain.Visible, 'A repeated tray click or double-click keeps the window open');
  end;
  frmMain.Close;
  SendClient(True, False, False, True);
  Check(not frmMain.Visible, 'Quiet relaunch keeps the standby window hidden');
  // A client built before the appended startup/quit flags still opens it.
  FillChar(Legacy, SizeOf(Legacy), 0);
  IPC := TSimpleIPCClient.Create(nil);
  Data := TMemoryStream.Create;
  try
    IPC.ServerID := ApplicationName + '-' + String(CommandLineParams.Servername);
    IPC.Connect;
    Data.WriteBuffer(Legacy, SizeOf(Legacy) - 2 * SizeOf(Boolean));
    Data.Position := 0;
    IPC.SendMessage(Data.Size, Data);
    PumpFor(100);
  finally Data.Free; IPC.Free; end;
  Check(frmMain.Visible and (GetCurrentProcessId = ProcessId), 'Legacy IPC can restore the resident without starting another process');

  Target := gpCfgDir + 'requested item.txt';
  FileStream := TFileStream.Create(Target, fmCreate);
  FileStream.Free;
  frmMain.Close;
  SendClient(False, False, True, True);
  Deadline := GetTickCount64 + 5000;
  repeat PumpFor(10) until not TViewAccess(frmMain.FrameLeft).IsLoadingFileList or
    (GetTickCount64 > Deadline);
  Files := frmMain.FrameLeft.CloneSelectedFiles;
  try Check((Files.Count = 1) and (Files[0].FullPath = Target), 'Warm file reveal still selects the exact target');
  finally Files.Free; end;
  Check(frmMain.Visible and (frmMain.WindowState = wsMaximized), 'External request opens and maximizes the resident');

  Host := TForm.Create(nil);
  try
    Options := TfrmOptionsBehavior.Create(Host);
    TOptionsEditor(Options).Init(Host, nil, [oeifLoad]);
    Check(Options.cbKeepRunningInTray.Checked, 'Behavior page reflects resident preference');
    Options.cbKeepRunningInTray.Checked := False;
    Options.SaveSettings;
    CanClose := False;
    frmMain.FormCloseQuery(frmMain, CanClose);
    Check(CanClose, 'Turning off standby restores normal Close behavior');
    Options.cbKeepRunningInTray.Checked := True;
    Options.SaveSettings;
  finally Host.Free; end;
  // Do not let normal standby block Windows sign-out or shutdown.
  CancelSession := True;
  Application.OnQueryEndSession(CancelSession);
  Check(not CancelSession, 'Resident standby does not veto Windows session end');
  frmMain.Close;
  Check(not frmMain.Visible and not Application.Terminated,
    'A completed session query does not turn later Close into Quit');
  SendClient(False, True, False, True);
  Check(Application.Terminated, 'Explicit --quit exits the hidden resident through normal save/close');
  WriteLn('Resident startup, Close/reopen, tray, legacy IPC, exact selection and startup registry checks passed.');
end;

end.
