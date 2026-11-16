unit uSortPreviewTest;

{$mode objfpc}{$H+}

interface

procedure RunSortPreviewTest;

implementation

uses
  Classes, SysUtils, Forms, Controls, ExtCtrls, Windows, Types, Menus, fMain,
  uMediaPreviewPane, uPaneSplitter, uFileView, uFileViewWorker, uMainCommands,
  uGlobsPaths, uFileSourceUtil, uFileSorting, uExts, uShellContextMenu, uFile,
  uMediaCollectionView, uFilePanelSelect, DCXmlConfig, uGlobs, uFormCommands;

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

procedure RunSortPreviewTest;
var
  I, OldWidth: Integer;
  Preview: TMediaPreviewPane;
  Divider: TSplitterAccess;
  Start: TPoint;
  Fixture: String;
  Stream: TFileStream;
  Saved: TXmlConfig;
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
  WriteLn('Sort and preview divider checks passed.');
end;

end.
