unit uShellRevealTest;

{$mode objfpc}{$H+}

interface

procedure RunShellRevealTest;

implementation

uses
  Classes, SysUtils, Windows, ShlObj, ActiveX, ComObj, Forms, Process, fMain, uFileView,
  uColumnsFileView, uFile, uGlobsPaths, uCmdLineParams, uFileViewNotebook, uFilePanelSelect;

type
  TViewAccess = class(TFileView);
  TColumnsAccess = class(TColumnsFileView);

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure Pump;
begin
  Application.ProcessMessages;
  Sleep(5);
end;

procedure RunShellRevealTest;
var
  Fixture, Target, EventName, RightPath: String;
  Ready: THandle;
  Bridge: TProcess;
  Deadline, Started: QWord;
  ParentPidl, ItemPidl: PItemIDList;
  Files: TFiles;
  Stream: TFileStream;
  I, TabCount: Integer;
  Params: TCommandLineParams;
  Columns: TColumnsAccess;
begin
  Fixture := gpCfgDir + 'reveal fixture';
  ForceDirectories(Fixture);
  for I := 0 to 239 do
  begin
    Stream := TFileStream.Create(Fixture + DirectorySeparator + Format('file %.3d.txt', [I]), fmCreate);
    Stream.Free;
  end;
  Target := Fixture + DirectorySeparator + 'file 219 - reveal.exe';
  Stream := TFileStream.Create(Target, fmCreate);
  Stream.Free;
  // Start in another folder with a non-default active pane.
  frmMain.SetActiveFrame(fpRight);
  RightPath := frmMain.FrameRight.CurrentPath;
  TabCount := frmMain.LeftTabs.PageCount;
  EventName := 'Local\FantazRevealTest-' + IntToStr(GetCurrentProcessId);
  Ready := CreateEventW(nil, True, False, PWideChar(UTF8Decode(EventName)));
  Check(Ready <> 0, 'Create isolated helper-ready event');
  Bridge := TProcess.Create(nil);
  try
    Bridge.Executable := ExtractFilePath(ParamStr(0)) + 'fantaz-shell.exe';
    Bridge.Options := [poNoConsole];
    Bridge.Parameters.Add('--application');
    Bridge.Parameters.Add(ParamStr(0));
    Bridge.Parameters.Add('--servername');
    Bridge.Parameters.Add(String(CommandLineParams.Servername));
    Bridge.Parameters.Add('--config-dir');
    Bridge.Parameters.Add(gpCfgDir);
    Bridge.Parameters.Add('--ready-event');
    Bridge.Parameters.Add(EventName);
    Bridge.Parameters.Add(Fixture);
    Started := GetTickCount64;
    Bridge.Execute;
    Deadline := GetTickCount64 + 8000;
    repeat Pump until (WaitForSingleObject(Ready, 0) = WAIT_OBJECT_0) or
      not Bridge.Running or (GetTickCount64 > Deadline);
    Check(WaitForSingleObject(Ready, 0) = WAIT_OBJECT_0, 'Native helper registers the shell view');
    repeat Pump until ((frmMain.FrameLeft.CurrentPath = IncludeTrailingPathDelimiter(Fixture)) and
      not TViewAccess(frmMain.FrameLeft).IsLoadingFileList) or (GetTickCount64 > Deadline);
    Check(frmMain.FrameLeft.CurrentPath = IncludeTrailingPathDelimiter(Fixture), 'Folder opens immediately in the default left pane');
    Check(GetTickCount64 - Started < 2500, 'Bridge must not wait for selection before opening the folder');
    Check(frmMain.LeftTabs.PageCount = TabCount + 1, 'Folder request adds exactly one tab');
    frmMain.FrameLeft.SelectFile(Fixture + DirectorySeparator + 'file 001.txt');

    ParentPidl := nil;
    ItemPidl := nil;
    try
      OleCheck(SHParseDisplayName(PWideChar(UTF8Decode(Fixture)), nil, ParentPidl, 0, nil));
      OleCheck(SHParseDisplayName(PWideChar(UTF8Decode(Target)), nil, ItemPidl, 0, nil));
      // Electron supplies an absolute child PIDL here. Windows passes the last
      // child to our IShellView.SelectItem implementation.
      Started := GetTickCount64;
      OleCheck(SHOpenFolderAndSelectItems(ParentPidl, 1, ItemPidl, 0));
      Deadline := GetTickCount64 + 8000;
      repeat Pump until ((frmMain.FrameLeft.GetActiveFileName = ExtractFileName(Target)) and
        not TViewAccess(frmMain.FrameLeft).IsLoadingFileList) or (GetTickCount64 > Deadline);
      Check(frmMain.FrameLeft.GetActiveFileName = ExtractFileName(Target), 'Native external reveal focuses the exact file');
      Files := frmMain.FrameLeft.CloneSelectedFiles;
      try
        Check((Files.Count = 1) and (Files[0].FullPath = Target), 'Exact file replaces the previous selection');
      finally Files.Free; end;
      Check(frmMain.LeftTabs.PageCount = TabCount + 1, 'Selection follow-up reuses the opened tab');
      Check(frmMain.FrameRight.CurrentPath = RightPath, 'Reveal keeps the right pane at its previous folder');
      Check(frmMain.ActiveFrame = frmMain.FrameLeft, 'Reveal activates the fixed default left pane');
      Columns := TColumnsAccess(frmMain.FrameLeft);
      Check(Columns.GetActiveFileIndex >= Columns.GetVisibleFilesIndexes.First,
        'Requested file is scrolled into view (top)');
      Check(Columns.GetActiveFileIndex <= Columns.GetVisibleFilesIndexes.Last,
        'Requested file is scrolled into view (bottom)');
      WriteLn('Native reveal selected and scrolled to the exact EXE: ', GetTickCount64 - Started, ' ms');
      Deadline := GetTickCount64 + 2000;
      repeat Pump until not Bridge.Running or (GetTickCount64 > Deadline);
      Check(not Bridge.Running, 'Bridge exits promptly after delivering selection');
    finally
      CoTaskMemFree(ParentPidl);
      CoTaskMemFree(ItemPidl);
    end;
    // A later ordinary folder request still shows contents and cancels selection.
    FillChar(Params, SizeOf(Params), 0);
    Params.ActivePanelPath := gpCfgDir;
    frmMain.LoadTabsCommandLine(Params);
    Deadline := GetTickCount64 + 3000;
    repeat Pump until not TViewAccess(frmMain.FrameLeft).IsLoadingFileList or
      (GetTickCount64 > Deadline);
    Check(frmMain.FrameLeft.CurrentPath = gpCfgDir, 'Ordinary folder requests open contents');
    // A direct full-file request in a fresh tab must defer the mark until the
    // first async listing is ready, including the plain CLI path used by apps.
    Params.NewTab := True;
    Params.ActivePanelPath := Target;
    frmMain.LoadTabsCommandLine(Params);
    Deadline := GetTickCount64 + 3000;
    repeat Pump until not TViewAccess(frmMain.FrameLeft).IsLoadingFileList or
      (GetTickCount64 > Deadline);
    Files := frmMain.FrameLeft.CloneSelectedFiles;
    try
      Check((Files.Count = 1) and (Files[0].FullPath = Target), 'Fresh file tab selects the requested EXE');
    finally Files.Free; end;
    WriteLn('Native shell reveal and Fantaz selection checks passed.');
  finally
    if Bridge.Running then Bridge.Terminate(1);
    Bridge.Free;
    CloseHandle(Ready);
  end;
end;

end.
