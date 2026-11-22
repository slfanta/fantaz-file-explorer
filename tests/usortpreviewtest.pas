unit uSortPreviewTest;

{$mode objfpc}{$H+}

interface

procedure RunSortPreviewTest;

implementation

uses
  Classes, SysUtils, Forms, Controls, ExtCtrls, Windows, Types, Menus, fMain,
  uMediaPreviewPane, uPaneSplitter, uFileView, uFileViewWorker, uMainCommands,
  uGlobsPaths, uFileSourceUtil, uFileSorting, uExts, uShellContextMenu, uFile,
  uMediaCollectionView, uFilePanelSelect, DCXmlConfig, uGlobs, uFormCommands,
  uBookmarksPane, Graphics, Math, fOptions, fOptionsFrame, fDiffer, fViewer,
  fMultiRename, fOptionsArchivers, fOptionsCustomColumns, fOptionsEditorColors,
  fOptionsFilePanelsColors, fOptionsToolTips;

type
  TSplitterAccess = class(TPaneSplitter);
  TViewAccess = class(TFileView);

procedure Check(Value: Boolean; const Message: String);
begin
  if not Value then raise Exception.Create(Message);
end;

procedure Drain;
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 6000;
  repeat
    Application.ProcessMessages;
    if TViewAccess(frmMain.FrameLeft).GetCurrentWorkType = fvwtNone then Exit;
    Sleep(2);
  until GetTickCount64 > Deadline;
  raise Exception.Create('Async view did not settle');
end;

procedure CheckSort(Descending: Boolean);
const Names: array[0..2] of String = ('alpha.txt', 'beta.txt', 'zulu.txt');
var I, N, Expected: Integer; Files: TFiles;
begin
  Drain;
  N := 0;
  with TViewAccess(frmMain.FrameLeft) do
    for I := 0 to DisplayFiles.Count - 1 do
      if not DisplayFiles[I].FSFile.IsDirectory then
      begin
        Check(N < 3, 'Exactly three fixture files');
        if Descending then Expected := 2 - N else Expected := N;
        Check(DisplayFiles[I].FSFile.Name = Names[Expected], 'Displayed filename order matches requested direction');
        Inc(N);
      end;
  Check(N = 3, 'All fixture files are displayed');
  Files := frmMain.FrameLeft.CloneSelectedFiles;
  try
    Check((Files.Count = 1) and (Files[0].Name = 'beta.txt'), 'Sorting preserves the selected item');
  finally Files.Free; end;
  Check(frmMain.actSortByNameAscending.Checked = not Descending, 'Ascending checked state');
  Check(frmMain.actSortByNameDescending.Checked = Descending, 'Descending checked state');
end;

procedure CheckSortMenu;
var Menu: HMENU; Actions: TExtActionList; I, Index: Integer; Caption: array[0..127] of WideChar;
begin
  Actions := TExtActionList.Create;
  // Real shell menus already contain actions before appending this submenu.
  Actions.Add(TExtActionCommand.Create('Fixture', 'unused', '', ''));
  Menu := CreateSortBySubMenu(Actions);
  try
    Check(GetMenuItemCount(Menu) = 9, 'Native Sort by menu includes the two explicit directions');
    for I := 0 to 1 do
    begin
      Index := GetMenuItemID(Menu, I) - $1000;
      Check((Index > 0) and (Index < Actions.Count), 'Native menu ID maps to its existing action list');
      GetMenuStringW(Menu, I, @Caption[0], Length(Caption), MF_BYPOSITION);
      Check(Pos('Sort by name ', UTF8Encode(UnicodeString(Caption))) = 1, 'Native menu caption states its direction');
      if I = 0 then Check(Actions.ExtActionCommand[Index].CommandName = 'cm_SortByNameAscending', 'Ascending command binding')
      else Check(Actions.ExtActionCommand[Index].CommandName = 'cm_SortByNameDescending', 'Descending command binding');
      (frmMain as IFormCommands).ExecuteCommand(Actions.ExtActionCommand[Index].CommandName, []);
      CheckSort(I = 1);
      // Repeating an explicit direction must never toggle it.
      (frmMain as IFormCommands).ExecuteCommand(Actions.ExtActionCommand[Index].CommandName, []);
      CheckSort(I = 1);
    end;
  finally DestroyMenu(Menu); Actions.Free; end;
  Actions := TExtActionList.Create;
  Menu := CreateSortBySubMenu(Actions);
  try
    Check(GetMenuState(Menu, 0, MF_BYPOSITION) and MF_CHECKED = 0, 'Native ascending unchecked');
    Check(GetMenuState(Menu, 1, MF_BYPOSITION) and MF_CHECKED <> 0, 'Native descending checked');
  finally DestroyMenu(Menu); Actions.Free; end;
end;

procedure CheckDialogDividers;
var Options: TfrmOptions; Form: TForm; Editor: TOptionsEditor;
  Dialog: IOptionsDialog; I, N: Integer;
  Editors: array[0..4] of TOptionsEditorClass;
  procedure CheckControls(Owner: TComponent);
  var C: Integer;
  begin
    for C := 0 to Owner.ComponentCount - 1 do
      if Owner.Components[C] is TSplitter then
      begin
        Check(Owner.Components[C] is TPaneSplitter, 'Dialog resource uses the registered shared divider class');
        with TPaneSplitter(Owner.Components[C]) do
          if ResizeAnchor in [akLeft, akRight] then Check(Width = Thickness, 'Dialog divider uses the shared vertical thickness')
          else Check(Height = Thickness, 'Dialog divider uses the shared horizontal thickness');
        Inc(N);
      end;
  end;
begin
  N := 0;
  // Use the real entry point: it initializes the Options search cache before
  // constructing the form. Direct constructor calls bypass that prerequisite.
  Dialog := ShowOptions('');
  Options := GetOptionsForm;
  Options.Hide;
  try
    CheckControls(Options);
    Editors[0] := TfrmOptionsArchivers;
    Editors[1] := TfrmOptionsCustomColumns;
    Editors[2] := TfrmOptionsEditorColors;
    Editors[3] := TfrmOptionsFilePanelsColors;
    Editors[4] := TfrmOptionsToolTips;
    for I := 0 to High(Editors) do
    begin
      Editor := Dialog.GetEditor(Editors[I]);
      CheckControls(Editor);
    end;
  finally
    Options.ModalResult := mrCancel;
    Options.Close;
    Application.ProcessMessages;
  end;
  Form := TfrmDiffer.Create(nil);
  try CheckControls(Form); finally Form.Free; end;
  Form := TfrmViewer.Create(nil);
  try CheckControls(Form); finally Form.Free; end;
  Form := TfrmMultiRename.Create(nil);
  try CheckControls(Form); finally Form.Free; end;
  Check(N = 10, 'Instantiate and validate all ten dialog/option dividers');
  WriteLn('Viewer, comparison, rename and Options divider resource checks passed.');
end;

procedure CheckDiskImageMount;
var Files: TFiles; AFile: TFile; Menu: HMENU; Extension: String; I: Integer;
const Extensions: array[0..3] of String = ('.iso', '.IMG', '.vhd', '.VHDX');
begin
  Files := TFiles.Create(frmMain.FrameLeft.CurrentPath);
  try
    for Extension in Extensions do
    begin
      Files.Clear;
      AFile := frmMain.FrameLeft.FileSource.CreateFileObject(Files.Path);
      AFile.Name := 'image with spaces' + Extension;
      AFile.Attributes := 0;
      Files.Add(AFile);
      Menu := CreatePopupMenu;
      try
        AppendMenuW(Menu, MF_STRING, 1, 'Open');
        Check(AddDiskImageMountItem(Menu, nil, Files), 'Mount is available despite an archive-program association');
        Check((GetMenuItemID(Menu, 0) = $F000) and (GetMenuItemCount(Menu) = 2), 'Mount gets its reserved command ID beside native entries');
        Check(not AddDiskImageMountItem(Menu, nil, Files) and (GetMenuItemCount(Menu) = 2), 'Mount is added only once');
      finally DestroyMenu(Menu); end;
    end;
    AFile := frmMain.FrameLeft.FileSource.CreateFileObject(Files.Path);
    AFile.Name := 'checksum.sha1'; AFile.Attributes := 0; Files.Add(AFile);
    Menu := CreatePopupMenu;
    try Check(not AddDiskImageMountItem(Menu, nil, Files), 'Mixed disk-image/checksum selections do not offer Mount');
    finally DestroyMenu(Menu); end;
    for I := 0 to Files.Count - 1 do Files[I].Attributes := faDirectory;
    Menu := CreatePopupMenu;
    try Check(not AddDiskImageMountItem(Menu, nil, Files), 'Directory selections do not offer image mounting');
    finally DestroyMenu(Menu); end;
  finally Files.Free; end;
  WriteLn('Windows disk-image Mount menu checks passed.');
end;

procedure RunSortPreviewTest;
var
  I, OldWidth: Integer;
  Preview: TMediaPreviewPane;
  Divider: TSplitterAccess;
  Start: TPoint;
  Fixture: String;
  Stream: TFileStream;
  Saved: TXmlConfig;
  Bookmarks: TBookmarksPane;
  BookmarkDivider: TSplitterAccess;
  procedure CheckSharedDividers;
  var N, Initial, InitialPosition: Integer; P: TPoint; Split: TSplitterAccess;
    procedure CheckDeferredDrag(Target: TControl; Change: Integer; Vertical: Boolean);
    var InitialSize: Integer;
    begin
      P := Types.Point(Split.Width div 2, Split.Height div 2);
      if Vertical then InitialSize := Target.Height else InitialSize := Target.Width;
      Split.MouseDown(mbLeft, [ssLeft], P.X, P.Y);
      if Vertical then Split.MouseMove([ssLeft], P.X, P.Y + Change)
      else Split.MouseMove([ssLeft], P.X + Change, P.Y);
      if Vertical then Check(Target.Height = InitialSize, 'Shared divider defers vertical pane layout')
      else Check(Target.Width = InitialSize, 'Shared divider defers horizontal pane layout');
      if Vertical then Split.MouseUp(mbLeft, [], P.X, P.Y + Change)
      else Split.MouseUp(mbLeft, [], P.X + Change, P.Y);
      Application.ProcessMessages;
      Check(not Split.MouseCapture and not Split.Dragging, 'Shared divider ends capture and dragging');
    end;
  begin
    Bookmarks := nil; BookmarkDivider := nil;
    for N := 0 to frmMain.ComponentCount - 1 do
    begin
      if frmMain.Components[N] is TBookmarksPane then Bookmarks := TBookmarksPane(frmMain.Components[N]);
      if (frmMain.Components[N] is TSplitter) then
      begin
        Check(frmMain.Components[N] is TPaneSplitter, 'Every main-window divider uses the shared class');
        if (TPaneSplitter(frmMain.Components[N]).Align = alLeft) and
          Assigned(TPaneSplitter(frmMain.Components[N]).OnMoved) then
          BookmarkDivider := TSplitterAccess(frmMain.Components[N]);
      end;
    end;
    Check(Assigned(Bookmarks) and Assigned(BookmarkDivider), 'Locate bookmark shared divider');
    if not Bookmarks.Visible then frmMain.ToggleBookmarksPane;
    Check(BookmarkDivider.Width = Divider.Width, 'Bookmark and preview divider thickness match');
    Check(frmMain.MainSplitter.Width = Divider.Width, 'File-pane and preview divider thickness match');
    Check((BookmarkDivider.Cursor = Divider.Cursor) and (frmMain.MainSplitter.Cursor = Divider.Cursor),
      'All vertical dividers use the same resize cursor');
    Split := BookmarkDivider;
    Initial := Bookmarks.Width;
    CheckDeferredDrag(Bookmarks, 40, False);
    Check(Bookmarks.Width = Initial + 40, 'Bookmark divider expands by its drag distance');
    CheckDeferredDrag(Bookmarks, -40, False);
    Check(Bookmarks.Width = Initial, 'Bookmark divider shrinks by its drag distance');
    Split := TSplitterAccess(frmMain.MainSplitter);
    Initial := frmMain.pnlLeft.Width;
    CheckDeferredDrag(frmMain.pnlLeft, 40, False);
    Check(frmMain.pnlLeft.Width = Initial + 40, 'Main divider applies the same horizontal drag');
    CheckDeferredDrag(frmMain.pnlLeft, -40, False);
    Check(frmMain.pnlLeft.Width = Initial, 'Main divider returns to its initial width');
    P := Types.Point(Split.Width div 2, Split.Height div 2);
    InitialPosition := Split.GetSplitterPosition;
    Split.MouseDown(mbLeft, [ssLeft], P.X, P.Y);
    Split.MouseMove([ssLeft], P.X + 40, P.Y);
    Split.CancelDrag;
    Check((Split.GetSplitterPosition = InitialPosition) and (frmMain.pnlLeft.Width = Initial), 'Cancel leaves divider and panes unchanged');
    Split.DblClick;
    Check(Abs(frmMain.MainSplitterPos - 50.0) < 0.01, 'Main divider retains its 50/50 double-click');
    gHorizontalFilePanels := True;
    frmMain.UpdateWindowView;
    Application.ProcessMessages;
    Split := TSplitterAccess(frmMain.MainSplitter);
    Check(Split.Height = Divider.Width, 'Horizontal divider shares the same thickness');
    Check(Split.Cursor = crVSplit, 'Horizontal divider uses the correct resize cursor');
    Initial := frmMain.pnlLeft.Height;
    CheckDeferredDrag(frmMain.pnlLeft, 30, True);
    Check(frmMain.pnlLeft.Height = Initial + 30, 'Shared class supports vertical dragging');
    CheckDeferredDrag(frmMain.pnlLeft, -30, True);
    Check(frmMain.pnlLeft.Height = Initial, 'Shared class reverses vertical dragging');
    gHorizontalFilePanels := False;
    frmMain.UpdateWindowView;
    Application.ProcessMessages;
    WriteLn('Universal divider class, styles, both orientations and cancellation checks passed.');
  end;
  procedure Drag(Delta: Integer);
  begin
    Start := Point(Divider.Width div 2, Divider.Height div 2);
    Divider.MouseDown(mbLeft, [ssLeft], Start.X, Start.Y);
    Check(Divider.MouseCapture, 'Divider captures the mouse during drag');
    OldWidth := Preview.Width;
    Divider.MouseMove([ssLeft], Start.X + Delta, Start.Y);
    Check(Preview.Width = OldWidth, 'Dragging only moves an indicator, deferring expensive pane layout');
    Divider.MouseUp(mbLeft, [], Start.X + Delta, Start.Y);
    Check(not Divider.MouseCapture, 'Divider releases mouse after drag');
    Application.ProcessMessages;
  end;
  procedure CheckDrag(const Context: String);
  var InitialWidth: Integer;
  begin
    Application.ProcessMessages;
    Check(Divider.Visible and Preview.Visible, Context + ': divider visible');
    Check(Divider.ResizeControl = Preview, Context + ': divider targets preview');
    Check(Divider.Left + Divider.Width = Preview.Left, Context + ': divider on preview edge');
    Check(frmMain.ControlAtPos(Point(Divider.Left + Divider.Width div 2,
      Divider.Top + Divider.Height div 2), [capfAllowWinControls]) = Divider,
      Context + ': divider receives mouse hit');
    InitialWidth := Preview.Width;
    Drag(-60);
    Check(Preview.Width = InitialWidth + 60, Context + ': dragging left expands preview');
    Drag(60);
    Check(Preview.Width = InitialWidth, Context + ': dragging right shrinks preview');
    WriteLn(Context, ': drag checks passed');
  end;
  procedure CheckPreviewEdge(const Context: String);
  begin
    Application.ProcessMessages;
    Check(Divider.Left + Divider.Width = Preview.Left, Context + ': divider on preview left edge');
    Check(Divider.ResizeControl = Preview, Context + ': divider targets preview');
    Check(Preview.Left + Preview.Width = frmMain.ClientWidth, Context + ': preview at window right edge');
  end;
  procedure Toggle(const Caption: String);
  var N: Integer;
  begin
    for N := 0 to frmMain.mnuShow.Count - 1 do
      if frmMain.mnuShow[N].Caption = Caption then
      begin
        frmMain.mnuShow[N].Click;
        Application.ProcessMessages;
        Exit;
      end;
    raise Exception.Create('Missing Show item: ' + Caption);
  end;
begin
  Fixture := gpCfgDir + 'sort fixture' + DirectorySeparator;
  ForceDirectories(Fixture);
  for I := 0 to 2 do
  begin
    case I of
      0: Stream := TFileStream.Create(Fixture + 'alpha.txt', fmCreate);
      1: Stream := TFileStream.Create(Fixture + 'beta.txt', fmCreate);
      2: Stream := TFileStream.Create(Fixture + 'zulu.txt', fmCreate);
    end;
    Stream.Free;
  end;
  frmMain.SetActiveFrame(fpLeft);
  Check(ChooseFileSource(frmMain.FrameLeft, Fixture), 'Open sort fixture');
  frmMain.Commands.cm_SmallDetailedView([]);
  Drain;
  frmMain.FrameLeft.SelectFile(Fixture + 'beta.txt');
  CheckSortMenu;
  frmMain.Commands.cm_MediaCollectionView([]);
  Drain;
  CheckSortMenu;
  Preview := nil;
  Divider := nil;
  for I := 0 to frmMain.ComponentCount - 1 do
  begin
    if frmMain.Components[I] is TMediaPreviewPane then Preview := TMediaPreviewPane(frmMain.Components[I]);
    if (frmMain.Components[I] is TSplitter) and
      (TSplitter(frmMain.Components[I]).Align = alRight) then
      Divider := TSplitterAccess(frmMain.Components[I]);
  end;
  Check(Assigned(Preview) and Assigned(Divider), 'Preview and its divider exist');
  if not Preview.Visible then
    for I := 0 to frmMain.mnuShow.Count - 1 do
      if frmMain.mnuShow[I].Caption = 'Preview pane' then frmMain.mnuShow[I].Click;
  Application.ProcessMessages;
  WriteLn('Preview left=', Preview.Left, ' width=', Preview.Width,
    ' divider left=', Divider.Left, ' width=', Divider.Width,
    ' target=', Divider.ResizeControl.ClassName);
  Check(Divider.Left + Divider.Width = Preview.Left, 'Divider must sit on the preview left edge');
  Check(Divider.ResizeControl = Preview, 'Divider must resize the preview');
  Check(Divider.Width >= MulDiv(8, Screen.PixelsPerInch, 96), 'DPI-scaled divider hit area');
  Check(Divider.Left + Divider.Width = Preview.Left, 'Divider tracks the resized preview');
  CheckDrag('Restored preview');
  // Recreate the reported reversed alRight sibling order. A normal layout
  // refresh must repair it, including an already-running affected window.
  frmMain.DisableAlign;
  try Divider.Left := frmMain.ClientWidth;
  finally frmMain.EnableAlign; end;
  Application.ProcessMessages;
  Check(Divider.Left > Preview.Left, 'Reproduce divider outside the preview');
  frmMain.UpdateWindowView;
  CheckPreviewEdge('Repair reversed side-pane order');
  CheckDrag('Repaired preview');
  frmMain.WindowState := wsNormal;
  frmMain.Width := Max(frmMain.Constraints.MinWidth, MulDiv(962, Screen.PixelsPerInch, 120));
  CheckPreviewEdge('Restored to narrow window');
  frmMain.WindowState := wsMaximized;
  CheckPreviewEdge('Maximized preview');
  frmMain.WindowState := wsNormal;
  CheckPreviewEdge('Restored preview again');
  // An invisible right-aligned control keeps stale bounds while the window
  // changes size. Reopening must not sort the divider outside its preview.
  Toggle('Preview pane');
  frmMain.WindowState := wsNormal;
  frmMain.Width := frmMain.Constraints.MinWidth + MulDiv(100, Screen.PixelsPerInch, 96);
  Application.ProcessMessages;
  Toggle('Preview pane');
  Check(Divider.Left + Divider.Width = Preview.Left, 'Preview divider stays inside after resizing while hidden');
  frmMain.Width := Max(frmMain.Width, MulDiv(1200, Screen.PixelsPerInch, 96));
  CheckDrag('Resized while hidden');
  if not frmMain.pnlRight.Visible then Toggle('Right file pane');
  Toggle('Preview pane');
  Toggle('Preview pane');
  CheckDrag('Reopened preview');
  Toggle('Right file pane');
  CheckDrag('Single file pane');
  Toggle('Right file pane');
  CheckDrag('Two file panes');
  frmMain.Commands.cm_SmallDetailedView([]);
  CheckDrag('Detailed view');
  frmMain.Commands.cm_BriefView([]);
  CheckDrag('Brief view');
  CheckSharedDividers;
  frmMain.WindowState := wsNormal;
  frmMain.Width := frmMain.Constraints.MinWidth + MulDiv(200, Screen.PixelsPerInch, 96);
  Application.ProcessMessages;
  CheckDrag('Narrow window');
  Drag(10000);
  Check(Preview.Width = Preview.Constraints.MinWidth, 'Preview stops at its minimum');
  Drag(-10000);
  Check(frmMain.pnlMain.Width >= MulDiv(360, Screen.PixelsPerInch, 96), 'Preview cannot consume the file panes');
  Check(gConfig.Save, 'Save pane width');
  Saved := TXmlConfig.Create(gpCfgDir + 'doublecmd.xml', True);
  try
    Check(Saved.GetValue(Saved.RootNode, 'MainWindow/Panes/PreviewWidth', 0) =
      MulDiv(Preview.Width, 96, Screen.PixelsPerInch), 'Dragged preview width persists in logical pixels');
  finally Saved.Free; end;
  CheckDialogDividers;
  CheckDiskImageMount;
  WriteLn('Sort and preview divider checks passed.');
end;

end.
