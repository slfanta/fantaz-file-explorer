unit uBookmarkItemTest;

{$mode objfpc}{$H+}

interface
procedure RunBookmarkItemTest;
implementation

uses Classes, SysUtils, Forms, Controls, Windows, Menus, fMain, uMainCommands,
  uFile, uFileView, uFileViewWorker, uFileSource, uFileSourceUtil, uFilePanelSelect,
  uFolderBookmarks, uBookmarkTarget, uBookmarksPane, uThisPCPath,
  uShellFileSource, uFileSystemFileSource, uGlobsPaths, uShellContextMenu;

type
  TViewAccess = class(TFileView);
  TActivationObserver = class
    Target: TBookmarkTarget;
    procedure Open(const Value: TBookmarkTarget);
  end;

procedure Check(Value: Boolean; const Why: String);
begin
  if not Value then raise Exception.Create(Why);
end;

procedure TActivationObserver.Open(const Value: TBookmarkTarget);
begin
  Target := Value;
end;

procedure Drain;
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 10000;
  repeat
    Application.ProcessMessages;
    if (TViewAccess(frmMain.FrameLeft).GetCurrentWorkType = fvwtNone) and
      (TViewAccess(frmMain.FrameRight).GetCurrentWorkType = fvwtNone) then Exit;
    Sleep(2);
  until GetTickCount64 > Deadline;
  raise Exception.Create('Bookmark navigation did not settle');
end;

function BookmarkItem(Menu: TPopupMenu): TMenuItem;
var I: Integer;
begin
  Result := nil;
  for I := 0 to Menu.Items.Count - 1 do
    if Menu.Items[I].Visible and (Menu.Items[I].Caption = frmMain.actAddToBookmarks.Caption) then Exit(Menu.Items[I]);
end;

procedure RunBookmarkItemTest;
var
  Pane, DevicePane: TBookmarksPane;
  Saved, Imported: TFolderBookmarks;
  Fixture, FileName, OtherName, Drive, ShellRoot, RightPath: String;
  Text: TStringList;
  Source: IFileSource;
  Files, Selected: TFiles;
  AFile: TFile;
  Target: TBookmarkTarget;
  Menu: TPopupMenu;
  Item: TMenuItem;
  I, InitialCount, MenuCount: Integer;
  Callback: TActivationObserver;
  Tick: QWord;
begin
  Pane := nil;
  for I := 0 to frmMain.ComponentCount - 1 do
    if frmMain.Components[I] is TBookmarksPane then Pane := TBookmarksPane(frmMain.Components[I]);
  Check(Assigned(Pane), 'Existing bookmark pane');
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  Imported := TFolderBookmarks.Create(gpCfgDir + 'typed-import.json');
  Text := TStringList.Create;
  try
    Fixture := gpCfgDir + 'item bookmarks' + DirectorySeparator;
    ForceDirectories(Fixture);
    FileName := Fixture + 'notes ' + UTF8Encode(UnicodeString(#$4E2D#$6587)) + '.txt';
    OtherName := Fixture + 'other.txt';
    Text.Text := 'Original fixture contents'; Text.SaveToFile(FileName); Text.SaveToFile(OtherName);
    Check(ChooseFileSource(frmMain.FrameRight, Fixture), 'Open file fixture');
    Drain;
    frmMain.SetActiveFrame(fpRight);
    frmMain.FrameRight.SelectFile(FileName);
    Files := frmMain.FrameRight.CloneSelectedOrActiveFiles;
    Source := frmMain.FrameRight.FileSource;
    try
      Menu := TPopupMenu.Create(nil);
      try
        Check(AddBookmarkMenuItem(Menu, Source, Files), 'Native file menu offers Add to bookmarks');
        Check((Menu.Items.Count = 1) and (Menu.Items[0].Action = frmMain.actAddToBookmarks), 'Native file menu reuses bookmark action');
      finally Menu.Free; end;
      Saved.Load; InitialCount := Saved.Count;
      frmMain.FrameRight.SelectFile(OtherName);
      frmMain.SetActiveFrame(fpLeft);
      frmMain.Commands.AddFilesToBookmarks(Source, Files);
      Saved.Load;
      Check(Saved.Count = InitialCount, 'File bookmark addition is unsaved until explicit Save');
    finally Files.Free; end;
    Pane.SaveBookmarks(nil); Saved.Load;
    I := Saved.IndexOfPath(FileName);
    Check((I >= 0) and (Saved.Kinds[I] = bkFile) and (Saved.IndexOfPath(OtherName) < 0), 'Captured Unicode file target is independent of current selection');
    RightPath := frmMain.FrameRight.CurrentPath;
    Pane.ActivateBookmark(I);
    Drain;
    Check((frmMain.FrameLeft.CurrentPath = Fixture) and (frmMain.FrameRight.CurrentPath = RightPath), 'File bookmark opens its parent in the fixed left pane');
    Selected := frmMain.FrameLeft.CloneSelectedFiles;
    try Check((Selected.Count = 1) and (Selected[0].FullPath = FileName), 'Bookmarked file is selected without executing it');
    finally Selected.Free; end;
    Text.LoadFromFile(FileName); Check(Trim(Text.Text) = 'Original fixture contents', 'Bookmark activation leaves source contents intact');

    Drive := SysUtils.GetEnvironmentVariable('SystemDrive') + '\';
    Check(ChooseFileSource(frmMain.FrameRight, ThisPCPath), 'Open source-owned This PC view');
    Drain;
    frmMain.FrameRight.SelectFile(ThisPCPath + Copy(Drive, 1, 2));
    Menu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameRight, False);
    Item := BookmarkItem(Menu);
    Check(Assigned(Item) and (Item.Hint = Drive), 'This PC drive context resolves to the drive root');
    MenuCount := Menu.Items.Count;
    Check((frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameRight, False) = Menu) and
      (Menu.Items.Count = MenuCount), 'Drive menu item is reused');
    frmMain.SetActiveFrame(fpLeft);
    Item.Click; Pane.SaveBookmarks(nil); Saved.Load;
    I := Saved.IndexOfPath(Drive);
    Check((I >= 0) and (Saved.Kinds[I] = bkDrive), 'Drive bookmark stores its type');
    Check(Pos(Copy(Drive, 1, 2), Saved.DisplayNames[I]) > 0, 'Drive display name includes its letter');
    Pane.ActivateBookmark(I); Drain;
    Check(frmMain.FrameLeft.CurrentPath = Drive, 'Drive bookmark opens root in fixed left pane');

    ShellRoot := '\\\' + TShellFileSource.RootName + '\';
    Check(ChooseFileSource(frmMain.FrameRight, ShellRoot), 'Open native Windows devices view');
    Drain;
    Source := frmMain.FrameRight.FileSource;
    AFile := nil;
    with TViewAccess(frmMain.FrameRight) do
      for I := 0 to DisplayFiles.Count - 1 do
      begin
        if Assigned(DisplayFiles[I].FSFile.LinkProperty) and
          SameText(IncludeTrailingPathDelimiter(DisplayFiles[I].FSFile.LinkProperty.LinkTo), Drive) then
          AFile := DisplayFiles[I].FSFile;
      end;
    Check(Assigned(AFile), 'Native Windows devices listing contains the system drive');
    frmMain.FrameRight.SelectFile(AFile.FullPath);
    Menu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameRight, False);
    Item := BookmarkItem(Menu);
    Check(Assigned(Item) and (Item.Hint = Drive), 'Native devices drive menu also offers the same bookmark root');
    InitialCount := Saved.Count;
    Item.Click; Pane.SaveBookmarks(nil); Saved.Load;
    Check(Saved.Count = InitialCount, 'Both This PC views deduplicate the same drive');

    // Model device metadata without requiring a connected private phone.
    Files := TFiles.Create(ShellRoot);
    try
      AFile := Source.CreateFileObject(ShellRoot);
      AFile.Name := 'Offline test phone'; AFile.Attributes := FILE_ATTRIBUTE_DEVICE or FILE_ATTRIBUTE_DIRECTORY;
      Files.Add(AFile);
      Tick := GetTickCount64;
      Check(TryBookmarkTarget(Source, AFile, Target) and (Target.Kind = bkShellFolder), 'Resolve a shell device from its file-source metadata');
      frmMain.Commands.AddFilesToBookmarks(Source, Files);
      Check(GetTickCount64 - Tick < 250, 'Capturing a shell device does not query its storage');
    finally Files.Free; end;
    Pane.SaveBookmarks(nil); Saved.Load;
    I := Saved.IndexOfPath(Target.Path);
    Check((I >= 0) and (Saved.Kinds[I] = bkShellFolder), 'Shell device path/type survives Save/reload');
    Saved.ExportToFile(gpCfgDir + 'typed.fbm');
    Check(Imported.ImportFromFile(gpCfgDir + 'typed.fbm') = Saved.Count, 'Mixed bookmark list exports/imports');
    Check(Imported.Kinds[Imported.IndexOfPath(FileName)] = bkFile, 'File type survives migration');
    Check(Imported.Kinds[Imported.IndexOfPath(Target.Path)] = bkShellFolder, 'Device type survives migration');
    DevicePane := TBookmarksPane.Create(nil, gpCfgDir + 'bookmarks.json');
    Callback := TActivationObserver.Create;
    try
      DevicePane.OnOpenTarget := @Callback.Open;
      Tick := GetTickCount64;
      DevicePane.ActivateBookmark(I);
      Check((Callback.Target.Path = Target.Path) and (Callback.Target.Kind = bkShellFolder), 'Device activation passes the stored typed destination');
      Check(GetTickCount64 - Tick < 100, 'Device activation does not probe the device in the pane');
    finally Callback.Free; DevicePane.Free; end;
    Check(ChooseFileSource(frmMain.FrameRight, Fixture), 'Return from device namespace'); Drain;
    frmMain.FrameRight.SetActiveFile('..');
    Files := frmMain.FrameRight.CloneSelectedOrActiveFiles;
    try
      if Files.Count > 0 then Check(not TryBookmarkTarget(frmMain.FrameRight.FileSource, Files[0], Target), 'Parent pseudo-row cannot be bookmarked');
    finally Files.Free; end;
    WriteLn('File, drive, native devices, target retention, activation and explicit-save bookmark checks passed.');
  finally Text.Free; Imported.Free; Saved.Free; end;
end;
end.
