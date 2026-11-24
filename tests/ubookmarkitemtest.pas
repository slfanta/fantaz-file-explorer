unit uBookmarkItemTest;

{$mode objfpc}{$H+}

interface
procedure RunBookmarkItemTest;
implementation

uses Classes, SysUtils, Forms, Controls, Windows, Menus, fMain, uMainCommands,
  uFile, uFileView, uFileViewWorker, uFileSource, uFileSourceUtil, uFilePanelSelect,
  uFolderBookmarks, uBookmarkTarget, uBookmarksPane, uThisPCPath,
  uShellFileSource, uFileSystemFileSource, uGlobsPaths, uShellContextMenu,
  StdCtrls, ExtCtrls, uGlobs, uHotkeyManager, uFileViewWithMainCtrl, uBookmarkDropTest;

type
  TViewAccess = class(TFileView);
  TMainControlAccess = class(TFileViewWithMainCtrl);
  TKeyboardObserver = class
    RenameCount, ReloadCount: Integer;
    ExpectedName, Replacement, ReloadPath: String;
    CancelRename, DialogTargetMatches: Boolean;
    procedure RenameDialog(Sender: TObject);
    procedure SourceEvent(var Params: TFileSourceEventParams);
  end;
  TActivationObserver = class
    Target: TBookmarkTarget;
    procedure Open(const Value: TBookmarkTarget);
  end;

procedure Check(Value: Boolean; const Why: String);
begin
  if not Value then raise Exception.Create(Why);
end;

procedure TKeyboardObserver.RenameDialog(Sender: TObject);
var Form: TCustomForm; I: Integer;
begin
  Form := Screen.ActiveCustomForm;
  if not Assigned(Form) or (Form = frmMain) then Exit;
  TTimer(Sender).Enabled := False;
  if Form.Caption <> 'Rename bookmark' then
  begin
    Form.ModalResult := mrCancel;
    Exit;
  end;
  for I := 0 to Form.ComponentCount - 1 do
    if Form.Components[I] is TEdit then
    begin
      DialogTargetMatches := TEdit(Form.Components[I]).Text = ExpectedName;
      TEdit(Form.Components[I]).Text := Replacement;
      Inc(RenameCount);
      if CancelRename then Form.ModalResult := mrCancel else Form.ModalResult := mrOK;
      Exit;
    end;
  Form.ModalResult := mrCancel;
end;

procedure TKeyboardObserver.SourceEvent(var Params: TFileSourceEventParams);
begin
  if Params.eventType <> TFileSourceEventType.reload then Exit;
  Inc(ReloadCount);
  if Length(Params.paths) = 1 then ReloadPath := Params.paths[0];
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

procedure CheckKeyboard(Pane: TBookmarksPane; const Fixture, FileName: String);
var
  List: TListBox;
  Observer: TKeyboardObserver;
  Timer: TTimer;
  Saved: TFolderBookmarks;
  Text: TStringList;
  Key: Word;
  I, Index, LeftReloads: Integer;
  Source: IFileSource;
  RightPath, Marker: String;
  R: TRect;
  function Displayed(View: TFileView; const ItemName: String): Boolean;
  var N: Integer;
  begin
    Result := False;
    with TViewAccess(View) do
      for N := 0 to DisplayFiles.Count - 1 do
        if DisplayFiles[N].FSFile.Name = ItemName then Exit(True);
  end;
  procedure WaitDisplayed(View: TFileView; const Name: String);
  var Deadline: QWord; N: Integer;
  begin
    Deadline := GetTickCount64 + 5000;
    repeat
      Application.ProcessMessages;
      if Displayed(View, Name) then Exit;
      Sleep(2);
    until GetTickCount64 > Deadline;
    WriteLn('Refresh wait: path=', View.CurrentPath, ' reload path=', Observer.ReloadPath,
      ' events=', Observer.ReloadCount, ' work=', Ord(TViewAccess(View).GetCurrentWorkType));
    with TViewAccess(View) do
      for N := 0 to DisplayFiles.Count - 1 do WriteLn('Fixture row: ', DisplayFiles[N].FSFile.Name);
    Check(False, 'Refresh publishes the newly created item: ' + Name);
  end;
  procedure Press(KeyCode: Word);
  begin
    Key := KeyCode;
    frmMain.OnKeyDown(frmMain, Key, []);
    Check(Key = 0, 'Main hotkey dispatcher consumes the shortcut');
  end;
begin
  List := nil;
  for I := 0 to Pane.ComponentCount - 1 do
    if Pane.Components[I] is TListBox then List := TListBox(Pane.Components[I]);
  Check(Assigned(List), 'Bookmark list for keyboard focus');
  Observer := TKeyboardObserver.Create;
  Timer := TTimer.Create(nil);
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  Text := TStringList.Create;
  try
    Check(HotMan.Forms.Find('Main').Hotkeys.Find(['F5']).Command = 'cm_Refresh', 'Legacy F5 Copy binding migrated to Refresh');
    Check(HotMan.Forms.Find('Main').Hotkeys.Find(['Ctrl+R']).Command = 'cm_Refresh', 'Ctrl+R refresh remains available');
    Saved.Load;
    Index := Saved.IndexOfPath(FileName);
    Check(Index >= 0, 'Saved file bookmark for rename');
    List.SetFocus;
    List.ItemIndex := Index;
    R := List.ItemRect(Index);
    List.OnMouseDown(List, mbLeft, [], 4, (R.Top + R.Bottom) div 2);
    List.OnMouseUp(List, mbLeft, [], 4, (R.Top + R.Bottom) div 2);
    Drain;
    Check(List.Focused and (List.ItemIndex = Index), 'Single-click navigation keeps the bookmark list active for F2');
    Observer.ExpectedName := List.Items[Index];
    Observer.Replacement := 'Keyboard bookmark hint';
    Timer.Interval := 10;
    Timer.OnTimer := @Observer.RenameDialog;
    Timer.Enabled := True;
    Press(VK_F2);
    Timer.Enabled := False;
    Check(Observer.DialogTargetMatches and (Observer.RenameCount = 1) and (List.Items[Index] = Observer.Replacement), 'F2 renames the highlighted bookmark');
    Check(List.Focused and (List.ItemIndex = Index), 'Rename retains list focus and the highlighted item');
    Saved.Load;
    Check(Saved.DisplayNames[Index] = Observer.ExpectedName, 'Keyboard rename stays unsaved until explicit Save');
    Check(FileExists(FileName), 'F2 leaves the actual target filename unchanged');
    Pane.SaveBookmarks(nil);
    Saved.Load;
    Check((Saved[Index] = FileName) and (Saved.DisplayNames[Index] = Observer.Replacement), 'Explicit Save persists the renamed label with the original path');
    List.SetFocus;
    List.ItemIndex := Index;
    Observer.ExpectedName := Observer.Replacement;
    Observer.Replacement := 'Cancelled hint';
    Observer.CancelRename := True;
    Timer.Enabled := True;
    Press(VK_F2);
    Timer.Enabled := False;
    Check((Observer.RenameCount = 2) and (List.Items[Index] = Observer.ExpectedName), 'Cancel leaves the bookmark label unchanged');

    // Exercise the existing file-rename route after moving focus out of bookmarks.
    frmMain.SetActiveFrame(fpLeft);
    frmMain.FrameLeft.SelectFile(FileName);
    Press(VK_F2);
    Application.ProcessMessages;
    Check(TMainControlAccess(frmMain.FrameLeft).edtRename.Visible, 'F2 still opens the file pane inline rename');
    Check(not frmMain.RenameFocusedBookmark, 'File/rename-editor focus cannot rename a bookmark');
    // Cancel through the existing edit's Escape handler.
    TMainControlAccess(frmMain.FrameLeft).edtRename.onKeyESCAPE(
      TMainControlAccess(frmMain.FrameLeft).edtRename);
    Drain;

    RightPath := Fixture + 'refresh right' + DirectorySeparator;
    ForceDirectories(RightPath);
    Check(ChooseFileSource(frmMain.FrameRight, RightPath), 'Separate right-pane refresh fixture');
    Drain;
    Source := frmMain.FrameLeft.FileSource;
    Source.AddEventListener(@Observer.SourceEvent);
    try
      frmMain.SetActiveFrame(fpLeft);
      TViewAccess(frmMain.FrameLeft).EnableWatcher(False);
      Marker := 'refreshed-left.txt';
      Check(not Displayed(frmMain.FrameLeft, Marker), 'Left marker is initially absent');
      Text.Text := 'Refresh fixture'; Text.SaveToFile(Fixture + Marker);
      Observer.ReloadCount := 0;
      Press(VK_F5);
      WaitDisplayed(frmMain.FrameLeft, Marker);
      Drain;
      Check((Observer.ReloadCount = 1) and (Observer.ReloadPath = Fixture), 'F5 reloads the active left path instead of copying');
      Check(Displayed(frmMain.FrameLeft, Marker), 'F5 publishes newly created left-pane contents');
      Check(not FileExists(RightPath + Marker), 'F5 does not copy the selected file to the opposite pane');
      LeftReloads := Observer.ReloadCount;
      frmMain.SetActiveFrame(fpRight);
      TViewAccess(frmMain.FrameRight).EnableWatcher(False);
      Marker := 'refreshed-right.txt';
      Text.SaveToFile(RightPath + Marker);
      Press(VK_F5);
      WaitDisplayed(frmMain.FrameRight, Marker);
      Drain;
      Check((Observer.ReloadCount = LeftReloads + 1) and (Observer.ReloadPath = RightPath), 'F5 follows the active right pane');
      Check(Displayed(frmMain.FrameRight, Marker), 'F5 publishes newly created right-pane contents');
    finally
      Source.RemoveEventListener(@Observer.SourceEvent);
      TViewAccess(frmMain.FrameLeft).EnableWatcher(True);
      TViewAccess(frmMain.FrameRight).EnableWatcher(True);
    end;
    WriteLn('Focused bookmark F2 rename/cancel, explicit Save, file F2 and active-pane F5 refresh checks passed.');
  finally Text.Free; Saved.Free; Timer.Free; Observer.Free; end;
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
    CheckKeyboard(Pane, Fixture, FileName);
    RunBookmarkDropTest(Pane);
    WriteLn('File, drive, native devices, target retention, activation and explicit-save bookmark checks passed.');
  finally Text.Free; Imported.Free; Saved.Free; end;
end;
end.
