unit uFolderContextTest;

{$mode objfpc}{$H+}

interface
procedure RunFolderContextTest;
implementation

uses Classes, SysUtils, Windows, Forms, Controls, Process, fMain,
  uFolderContextMenu, uFile, uFileView, uFileViewNotebook, uFileSourceUtil,
  uGlobsPaths, uMainCommands, uFilePanelSelect, uBookmarksPane, uFolderBookmarks, uBookmarkItemTest;

type
  TObserver = class
    Executed, Fallbacks: Integer;
    Target: String;
    procedure Execute(View: TFileView; Files: TFiles; Command: TFolderMenuCommand);
    procedure Fallback(View: TFileView; X, Y: Integer);
  end;

procedure Check(Value: Boolean; const Message: String);
begin
  if not Value then raise Exception.Create(Message);
end;

procedure TObserver.Execute(View: TFileView; Files: TFiles; Command: TFolderMenuCommand);
begin
  Inc(Executed);
  Check(Command = fmcBookmark, 'Return the requested Fantaz command');
  Check(Files.Count = 1, 'Keep the complete target snapshot');
  Target := Files[0].FullPath;
end;

procedure TObserver.Fallback(View: TFileView; X, Y: Integer);
begin
  Inc(Fallbacks);
end;

procedure Pump(Milliseconds: Integer);
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + QWord(Milliseconds);
  repeat Application.ProcessMessages; Sleep(2); until GetTickCount64 >= Deadline;
end;

procedure WaitHelper(Session: TWindowsFolderMenu);
var Deadline: QWord; I: Integer; Running: Boolean;
begin
  Deadline := GetTickCount64 + 5000;
  repeat
    Pump(10);
    Running := False;
    for I := 0 to Session.ComponentCount - 1 do
      Running := Running or (Session.Components[I] is TProcess);
    if not Running then Exit;
  until GetTickCount64 > Deadline;
  raise Exception.Create('Context helper did not complete');
end;

procedure RunFolderContextTest;
var
  Root, First, Other, Caption: String;
  Session, MainSession: TWindowsFolderMenu;
  Observer: TObserver;
  Files: TFiles;
  View: TFileView;
  Page: TFileViewPage;
  Started: QWord;
  I, TabsBefore: Integer;
  Bookmarks: TBookmarksPane;
  Saved: TFolderBookmarks;
begin
  Root := gpCfgDir + 'context fixture' + DirectorySeparator;
  First := Root + 'folder with spaces ' + UTF8Encode(UnicodeString(#$4E2D#$6587)) + DirectorySeparator;
  Other := Root + 'another folder' + DirectorySeparator;
  ForceDirectories(First); ForceDirectories(Other);
  frmMain.SetActiveFrame(fpRight);
  Check(ChooseFileSource(frmMain.FrameRight, Root), 'Open right-pane fixture');
  Pump(150);
  frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(First));
  Files := frmMain.FrameRight.CloneSelectedOrActiveFiles;
  Check(Files.Count = 1, 'Select one folder');
  Session := TWindowsFolderMenu.Create(nil);
  Observer := TObserver.Create;
  try
    Session.OnExecute := @Observer.Execute;
    Session.OnFallback := @Observer.Fallback;
    Check(Session.Show(frmMain.FrameRight, Files, 100, 100, 'bookmark', 'Bookmarks'), 'Launch helper');
    frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(Other));
    frmMain.SetActiveFrame(fpLeft);
    WaitHelper(Session);
    Check((Observer.Executed = 1) and (Observer.Target = ExcludeTrailingPathDelimiter(First)),
      'A delayed command keeps the original Unicode folder despite focus/selection changes');
    Check(Session.Show(frmMain.FrameRight, Files, 100, 100, 'cancel', 'Bookmarks'), 'Launch canceled menu');
    WaitHelper(Session);
    Check((Observer.Executed = 1) and (Observer.Fallbacks = 0), 'Cancel causes no action or fallback');
    Check(Session.Show(frmMain.FrameRight, Files, 100, 100, 'fail', 'Bookmarks'), 'Launch failing extension');
    WaitHelper(Session);
    Check(Observer.Fallbacks = 1, 'Helper failure offers Fantaz actions');
    Started := GetTickCount64;
    Check(Session.Show(frmMain.FrameRight, Files, 100, 100, 'stall', 'Bookmarks'), 'Launch stalled extension');
    Check(GetTickCount64 - Started < 500, 'Showing a menu never waits for shell construction');
    Pump(120);
    Check(Observer.Fallbacks = 1, 'GUI message processing continues while helper is stalled');
    WaitHelper(Session);
    Check((Observer.Fallbacks = 2) and (GetTickCount64 - Started < 4000), 'Stalled helper is bounded by the three-second deadline');
    Check(Session.Show(frmMain.FrameRight, Files, 100, 100, 'bookmark', 'Bookmarks'), 'Launch before navigation');
    Check(ChooseFileSource(frmMain.FrameRight, Other), 'Navigate while pending');
    WaitHelper(Session);
    Check(Observer.Executed = 1, 'Stale menu cannot operate after the origin navigates');
    Page := frmMain.RightTabs.AddPage;
    View := frmMain.FrameRight.Clone(Page);
    Check(Session.Show(View, Files, 100, 100, 'stall', 'Bookmarks'), 'Launch before tab closes');
    frmMain.RightTabs.RemovePage(Page);
    WaitHelper(Session);
    Check(Observer.Fallbacks = 2, 'Closing the origin cancels its helper without a stale menu');
  finally Files.Free; Session.Free; Observer.Free; end;

  // Exercise the real file-pane routing and actual bookmark command.
  Check(ChooseFileSource(frmMain.FrameRight, Root), 'Restore fixture');
  Pump(100);
  frmMain.SetActiveFrame(fpRight);
  frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(First));
  frmMain.Commands.DoContextMenu(frmMain.FrameRight, 100, 100, False);
  MainSession := nil;
  for I := 0 to frmMain.Commands.ComponentCount - 1 do
    if frmMain.Commands.Components[I] is TWindowsFolderMenu then
      MainSession := TWindowsFolderMenu(frmMain.Commands.Components[I]);
  Check(Assigned(MainSession), 'Folder right-click uses the isolated Windows menu');
  frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(Other));
  frmMain.SetActiveFrame(fpLeft);
  WaitHelper(MainSession);
  Bookmarks := nil;
  for I := 0 to frmMain.ComponentCount - 1 do
    if frmMain.Components[I] is TBookmarksPane then Bookmarks := TBookmarksPane(frmMain.Components[I]);
  Check(Assigned(Bookmarks), 'Bookmark pane exists');
  Bookmarks.SaveBookmarks(nil);
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  try
    Saved.Load;
    Check((Saved.IndexOfPath(First) >= 0) and (Saved.IndexOfPath(Other) < 0),
      'Native menu bookmark command adds only the captured target');
  finally Saved.Free; end;

  Caption := frmMain.actOpenDirInNewTab.Caption;
  frmMain.actOpenDirInNewTab.Caption := 'newtab';
  try
    TabsBefore := frmMain.RightTabs.PageCount;
    frmMain.SetActiveFrame(fpRight);
    frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(First));
    frmMain.Commands.DoContextMenu(frmMain.FrameRight, 100, 100, False);
    frmMain.FrameRight.SelectFile(ExcludeTrailingPathDelimiter(Other));
    frmMain.SetActiveFrame(fpLeft);
    WaitHelper(MainSession);
    Check((frmMain.RightTabs.PageCount = TabsBefore + 1) and
      (frmMain.RightTabs.Page[frmMain.RightTabs.PageCount - 1].FileView.CurrentPath = First),
      'New-tab command opens the captured folder in its originating file pane');
  finally frmMain.actOpenDirInNewTab.Caption := Caption; end;
  RunBookmarkItemTest;
  WriteLn('Folder context host lifecycle checks passed.');
end;
end.
