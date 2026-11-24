unit uThisPCBenchmark;

{$mode objfpc}{$H+}

interface

procedure RunThisPCBenchmark;

implementation

uses
  Classes, SysUtils, Forms, Controls, ExtCtrls, Types, fMain, uFileView,
  uFileSourceUtil, uThisPCPath, uBookmarksPane, uMediaPreviewPane,
  uFileViewNotebook, Menus, uFolderBookmarks, uGlobsPaths, uFile,
  Graphics, Windows, Win32WSMenus, IntfGraphics, fpjson;

type
  TViewAccess = class(TFileView);

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure Drain;
var
  Deadline: QWord;
begin
  Deadline := GetTickCount64 + 10000;
  repeat
    Application.ProcessMessages;
    if not TViewAccess(frmMain.FrameLeft).IsLoadingFileList then Break;
    Sleep(1);
  until GetTickCount64 >= Deadline;
  Check(not TViewAccess(frmMain.FrameLeft).IsLoadingFileList, 'Directory listing completed');
  Application.ProcessMessages;
end;

procedure Go(const Path: String);
var
  Started, Returned: QWord;
begin
  Started := GetTickCount64;
  if IsThisPCPath(Path) then
    frmMain.FrameLeft.ChangePathToParent(True)
  else
    Check(ChooseFileSource(frmMain.FrameLeft, Path), 'Navigate to ' + Path);
  Returned := GetTickCount64;
  Drain;
  WriteLn('Navigate ', Path, ': UI ', Returned - Started,
    ' ms, settled ', GetTickCount64 - Started, ' ms');
  Check(Returned - Started < 500, 'Navigation must not stall the UI: ' + Path);
end;

procedure CheckTabs(Notebook: TFileViewNotebook);
var
  I, OldIndex: Integer;
  Page: TFileViewPage;
begin
  Check(Notebook.PageCount >= 40, 'Exercise many restored tabs');
  OldIndex := Notebook.PageIndex;
  // Check a newly activated page at both ends and the middle after resizing.
  for I := 0 to 3 do
  begin
    Notebook.PageIndex := (I * (Notebook.PageCount - 1)) div 3;
    Application.ProcessMessages;
    Page := Notebook.ActivePage;
    Check(Page.Align = alClient, 'Active tab follows the notebook viewport');
    Check(Page.FileView.Width = Page.ClientWidth, 'Activated file view fills the new width');
    Check(Page.FileView.Height = Page.ClientHeight, 'Activated file view fills the new height');
  end;
  Notebook.PageIndex := OldIndex;
  Application.ProcessMessages;
end;

procedure ResizeSidebar(Pane: TControl; Splitter: TSplitter);
var
  Started, WidthSet, LayoutSet: QWord;
  OldWidth, InactiveIndex: Integer;
  HiddenBounds: TRect;
begin
  if not Assigned(Pane) or not Pane.Visible then Exit;
  OldWidth := Pane.Width;
  InactiveIndex := (frmMain.LeftTabs.PageIndex + 1) mod frmMain.LeftTabs.PageCount;
  HiddenBounds := frmMain.LeftTabs.Page[InactiveIndex].FileView.BoundsRect;
  Started := GetTickCount64;
  Pane.Width := OldWidth + 20;
  WidthSet := GetTickCount64;
  if Assigned(Splitter) and Assigned(Splitter.OnMoved) then Splitter.OnMoved(Splitter);
  LayoutSet := GetTickCount64;
  Drain;
  WriteLn(Pane.ClassName, ' divider: ', GetTickCount64 - Started,
    ' ms (bounds ', WidthSet - Started, ', layout ', LayoutSet - WidthSet,
    ', settle ', GetTickCount64 - LayoutSet, ')');
  Check(GetTickCount64 - Started < 500, 'Divider release must not resize every hidden tab');
  Check(EqualRect(HiddenBounds, frmMain.LeftTabs.Page[InactiveIndex].FileView.BoundsRect),
    'Inactive file controls retain their viewport until activated');
  CheckTabs(frmMain.LeftTabs);
  Pane.Width := OldWidth;
  if Assigned(Splitter) and Assigned(Splitter.OnMoved) then Splitter.OnMoved(Splitter);
  Drain;
end;

procedure CheckThisPCBookmarkMenus(Bookmarks: TBookmarksPane);
var
  Menu, ReusedMenu: TPopupMenu;
  Item, BackgroundItem, VfsItem: TMenuItem;
  Saved: TFolderBookmarks;
  AFile: TFile;
  I, OriginalCount, ExpectedCount, OriginalDriveIndex: Integer;

  function BookmarkItem(AMenu: TPopupMenu): TMenuItem;
  var J: Integer;
  begin
    Result := nil;
    if Assigned(AMenu) then
      for J := 0 to AMenu.Items.Count - 1 do
        if AMenu.Items[J].Visible and (AMenu.Items[J].Hint = ThisPCPath) then
          Exit(AMenu.Items[J]);
  end;

begin
  Check(Assigned(Bookmarks), 'Bookmark pane exists');
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  try
    Saved.Load;
    OriginalCount := Saved.Count;
    ExpectedCount := OriginalCount;
    if Saved.IndexOfPath(ThisPCPath) < 0 then Inc(ExpectedCount);
    OriginalDriveIndex := Saved.IndexOfPath('C:\');
    Check(ChooseFileSource(frmMain.FrameLeft, ThisPCPath), 'Open This PC for its background menu');
    Drain;
    frmMain.FrameLeft.SetActiveFile('C:');
    Drain;
    AFile := frmMain.FrameLeft.CloneActiveFile;
    try Check(Assigned(AFile) and (AFile.Name = 'C:'), 'Keep a drive active during background bookmarking');
    finally AFile.Free; end;
    Menu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, True);
    BackgroundItem := BookmarkItem(Menu);
    Check(Assigned(BackgroundItem), 'This PC empty space offers Add to bookmarks');
    Check(BackgroundItem.Caption = frmMain.actAddToBookmarks.Caption, 'Reuse the existing bookmark command label');
    Check(Menu.Items[1].Action = frmMain.actRefresh, 'Reuse the existing Refresh action');
    ReusedMenu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, True);
    Check((Menu = ReusedMenu) and (Menu.Items.Count = 2), 'Repeated background clicks reuse one menu');
    BackgroundItem.Click;
    Saved.Load;
    Check(Saved.Count = OriginalCount, 'Context addition remains unsaved until Save bookmarks');
    Bookmarks.SaveBookmarks(nil);
    Saved.Load;
    Check((Saved.Count = ExpectedCount) and (Saved.IndexOfPath(ThisPCPath) >= 0), 'Background action bookmarks This PC');
    Check(Saved.IndexOfPath('C:\') = OriginalDriveIndex, 'Background action does not bookmark the selected drive');

    frmMain.Commands.DoOpenVirtualFileSystemList(frmMain.FrameLeft);
    Drain;
    frmMain.FrameLeft.SetActiveFile('This PC');
    Drain;
    Menu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, False);
    VfsItem := BookmarkItem(Menu);
    Check((Menu = frmMain.pmContextMenu) and Assigned(VfsItem), 'VFS This PC row extends the existing virtual menu');
    I := Menu.Items.Count;
    ReusedMenu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, False);
    Check((ReusedMenu = Menu) and (Menu.Items.Count = I), 'VFS context items do not accumulate');
    VfsItem.Click;
    Bookmarks.SaveBookmarks(nil);
    Saved.Load;
    Check(Saved.Count = ExpectedCount, 'Both menus target the same bookmark without duplicates');
    frmMain.FrameLeft.SetActiveFile('Windows devices');
    Drain;
    Menu := frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, False);
    Item := BookmarkItem(Menu);
    Check(not Assigned(Item) and not VfsItem.Visible, 'Other VFS rows do not retain a stale This PC action');
    Check(not Assigned(frmMain.Commands.PrepareVirtualContextMenu(frmMain.FrameLeft, True)),
      'VFS background does not offer a misleading This PC bookmark');
    WriteLn('This PC VFS/background menus, command target, explicit Save and menu reuse checks passed.');
  finally Saved.Free; end;
end;

procedure CheckSaveMenuRendering(Item: TMenuItem; const State: String);
var
  Image: Graphics.TBitmap;
  Pixels: TLazIntfImage;
  Size: Types.TSize;
  X, Y, WhitePixels, GrayPixels: Integer;
  Flags: UINT;
begin
  Image := Graphics.TBitmap.Create;
  try
    Size := MenuItemSize(Item, Image.Canvas.Handle);
    Image.SetSize(Size.cx, Size.cy);
    Image.Canvas.Brush.Color := clBlack;
    Image.Canvas.FillRect(Types.Rect(0, 0, Size.cx, Size.cy));
    if Item.Enabled then Flags := 0 else Flags := ODS_DISABLED;
    DrawMenuItem(Item, Image.Canvas.Handle, Types.Rect(0, 0, Size.cx, Size.cy), ODA_DRAWENTIRE, Flags);
    GdiFlush;
    Pixels := Image.CreateIntfImage;
    try
      WhitePixels := 0;
      GrayPixels := 0;
      for Y := 0 to Pixels.Height - 1 do
        for X := 0 to Pixels.Width - 1 do
          with Pixels.Colors[X, Y] do
          begin
            if (Red > $DDDD) and (Green > $DDDD) and (Blue > $DDDD) then Inc(WhitePixels);
            if (Red >= $8080) and (Red <= $BBBB) and
               (Abs(Integer(Red) - Green) < $0808) and
               (Abs(Integer(Red) - Blue) < $0808) then Inc(GrayPixels);
          end;
      Image.SaveToFile(ExtractFilePath(ParamStr(0)) + 'save-' + State + '.bmp');
      if Item.Enabled then
        Check(WhitePixels > 0, 'Pending bookmark changes draw an enabled white Save caption')
      else
        Check((WhitePixels = 0) and (GrayPixels > 0), 'Unchanged/saved bookmarks draw a grey Save caption');
    finally Pixels.Free; end;
  finally Image.Free; end;
end;

procedure CheckBookmarkPaneSaveMenus(Bookmarks: TBookmarksPane);
var
  Popup: TPopupMenu;
  Saved: TFolderBookmarks;
  Bitmap: Graphics.TBitmap;
  Metrics: NONCLIENTMETRICS;
  MenuFont, PreviousFont: HFONT;
  LabelSize: Windows.SIZE;
  ItemSize, NativeSize: Types.TSize;
  NativeMeasure: TMenuMeasureItemEvent;
  Caption: UnicodeString;
  Folder: String;
  I, J, MenuCount, SavedCount: Integer;
begin
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  Bitmap := Graphics.TBitmap.Create;
  try
    Bitmap.SetSize(1, 1);
    Saved.Load;
    SavedCount := Saved.Count;
    MenuCount := 0;
    Metrics := Default(NONCLIENTMETRICS);
    Metrics.cbSize := SizeOf(Metrics);
    Check(SystemParametersInfo(SPI_GETNONCLIENTMETRICS, SizeOf(Metrics), @Metrics, 0), 'Read the Windows menu font');
    Metrics.lfMenuFont.lfHeight := MulDiv(Metrics.lfMenuFont.lfHeight, frmMain.PixelsPerInch, Screen.PixelsPerInch);
    MenuFont := CreateFontIndirect(@Metrics.lfMenuFont);
    Check(MenuFont <> 0, 'Create the native menu font');
    PreviousFont := SelectObject(Bitmap.Canvas.Handle, MenuFont);
    try
      for I := 0 to Bookmarks.ComponentCount - 1 do
        if Bookmarks.Components[I] is TPopupMenu then
        begin
          Popup := TPopupMenu(Bookmarks.Components[I]);
          Popup.PopupComponent := Bookmarks;
          Check(Popup.Items[0].Caption = 'Save', 'Save is first in each bookmark context menu');
          Check(not Popup.Items[0].Enabled, 'Save starts disabled for an unedited list');
          CheckSaveMenuRendering(Popup.Items[0], 'unedited');
          for J := 0 to Popup.Items.Count - 1 do
          begin
            SelectObject(Bitmap.Canvas.Handle, MenuFont);
            Caption := UTF8Decode(StripHotkey(Popup.Items[J].Caption));
            Check(GetTextExtentPoint32W(Bitmap.Canvas.Handle, PWideChar(Caption), Length(Caption), LabelSize),
              'Measure actual menu text with the Windows drawing font');
            NativeMeasure := Popup.OnMeasureItem;
            Popup.OnMeasureItem := nil;
            NativeSize := MenuItemSize(Popup.Items[J], Bitmap.Canvas.Handle);
            Popup.OnMeasureItem := NativeMeasure;
            ItemSize := MenuItemSize(Popup.Items[J], Bitmap.Canvas.Handle);
            Check(ItemSize.cx >= LabelSize.cx + MulDiv(20, frmMain.PixelsPerInch, 96),
              'Native popup measurement fits its text and margins: ' + Popup.Items[J].Caption);
            WriteLn('Bookmark menu ', Popup.Items[J].Caption, ': theme ', NativeSize.cx,
              ', fitted ', ItemSize.cx, ', label ', LabelSize.cx, ' px');
          end;
          Folder := gpCfgDir + 'context-save-' + IntToStr(MenuCount);
          Check(ForceDirectories(Folder), 'Create isolated context-save folder');
          Bookmarks.AddFolder(Folder);
          Check(Popup.Items[0].Enabled, 'Context Save enables for pending edits');
          CheckSaveMenuRendering(Popup.Items[0], 'pending');
          Saved.Load;
          Check(Saved.Count = SavedCount, 'Pending edit remains unsaved before the context action');
          Popup.Items[0].Click;
          Saved.Load;
          Inc(SavedCount);
          Check((Saved.Count = SavedCount) and (Saved.IndexOfPath(Folder) >= 0), 'Context Save persists the current list');
          Check(not Popup.Items[0].Enabled, 'Context Save reflects the clean saved list');
          CheckSaveMenuRendering(Popup.Items[0], 'saved');
          Inc(MenuCount);
        end;
      Check(MenuCount = 2, 'Both bookmark-row and empty-space menus were checked');
    finally
      SelectObject(Bitmap.Canvas.Handle, PreviousFont);
      DeleteObject(MenuFont);
    end;
    WriteLn('Bookmark Save-first menus, native text sizing and both save handlers passed.');
  finally Bitmap.Free; Saved.Free; end;
end;

procedure BenchmarkBookmarkHighlight;
var Root, Item: TJSONObject; Items: TJSONArray; Text: TStringList;
  Pane: TBookmarksPane; I: Integer; Path, FileName: String; Started: QWord;
begin
  Root := TJSONObject.Create;
  Text := TStringList.Create;
  try
    Root.Add('version', 2);
    Items := TJSONArray.Create;
    Root.Add('bookmarks', Items);
    for I := 0 to 499 do
    begin
      Item := TJSONObject.Create;
      Item.Add('kind', 'shell-folder');
      Item.Add('path', '\\\This PC\Performance fixture\Folder' + IntToStr(I) + '\');
      Items.Add(Item);
    end;
    FileName := gpCfgDir + 'bookmark-highlight-benchmark.json';
    Text.Text := Root.FormatJSON;
    Text.SaveToFile(FileName);
    Pane := TBookmarksPane.Create(nil, FileName);
    try
      Path := '\\\This PC\Performance fixture\Folder499\';
      Pane.SetCurrentFolder(Path);
      Started := GetTickCount64;
      for I := 1 to 2000 do Pane.SetCurrentFolder(Path);
      WriteLn('Bookmark highlight: 2000 unchanged updates / 500 entries: ', GetTickCount64 - Started, ' ms');
      Pane.SetCurrentFolder('\\\This PC\Performance fixture\Folder0\');
      Pane.SetCurrentFolder(Path);
    finally Pane.Free; end;
  finally Text.Free; Root.Free; end;
end;

procedure RunThisPCBenchmark;
var
  I, J, CommandHeight: Integer;
  Bookmarks: TBookmarksPane;
  Preview: TMediaPreviewPane;
  BookmarkSplitter, PreviewSplitter: TSplitter;
  Drive: String;
begin
  Drain;
  BenchmarkBookmarkHighlight;
  Bookmarks := nil; Preview := nil;
  BookmarkSplitter := nil; PreviewSplitter := nil;
  for J := 0 to frmMain.ComponentCount - 1 do
  begin
    if frmMain.Components[J] is TBookmarksPane then Bookmarks := TBookmarksPane(frmMain.Components[J]);
    if frmMain.Components[J] is TMediaPreviewPane then Preview := TMediaPreviewPane(frmMain.Components[J]);
    if (frmMain.Components[J] is TSplitter) and Assigned(TSplitter(frmMain.Components[J]).OnMoved) then
    begin
      if TSplitter(frmMain.Components[J]).Align = alLeft then BookmarkSplitter := TSplitter(frmMain.Components[J]);
      if TSplitter(frmMain.Components[J]).Align = alRight then PreviewSplitter := TSplitter(frmMain.Components[J]);
    end;
  end;
  CheckBookmarkPaneSaveMenus(Bookmarks);
  CheckThisPCBookmarkMenus(Bookmarks);
  Go(IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('SystemDrive')));
  CommandHeight := frmMain.pnlCmdLine.Height;
  for I := 0 to 1 do
  begin
    if (I = 0) and DirectoryExists('G:\') then Drive := 'G:\'
    else Drive := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('SystemDrive'));
    Go(Drive);
    Check(frmMain.edtCommand.Enabled, 'Command entry works in a local directory');
    Go(ThisPCPath);
    Check(not frmMain.edtCommand.Enabled and frmMain.edtCommand.Visible,
      'Virtual source keeps command-bar layout stable with entry disabled');
    Check(frmMain.pnlCmdLine.Height = CommandHeight, 'Source switch does not collapse the command bar');
    frmMain.ShowCommandLine(True); // Must not focus a disabled control.
    ResizeSidebar(Bookmarks, BookmarkSplitter);
    ResizeSidebar(Preview, PreviewSplitter);
  end;
  CheckTabs(frmMain.RightTabs);
  // Tab insertion, cloning and removal must also maintain a single aligned page.
  with frmMain.LeftTabs do
  begin
    NewPage(ActivePage).MakeActive;
    Check(ActivePage.Align = alClient, 'A cloned tab receives the current viewport');
    RemovePage(PageIndex);
    Check(ActivePage.Align = alClient, 'Removing the active clone restores the next viewport');
  end;
  WriteLn('Navigation, both sidebars, 80-tab deferred layout, activation and clone/remove checks passed.');
end;

end.
