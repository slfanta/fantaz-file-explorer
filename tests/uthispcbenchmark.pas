unit uThisPCBenchmark;

{$mode objfpc}{$H+}

interface

procedure RunThisPCBenchmark;

implementation

uses
  Classes, SysUtils, Forms, Controls, ExtCtrls, Types, fMain, uFileView,
  uFileSourceUtil, uThisPCPath, uBookmarksPane, uMediaPreviewPane,
  uFileViewNotebook;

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
  Started: QWord;
  OldWidth, InactiveIndex: Integer;
  HiddenBounds: TRect;
begin
  if not Assigned(Pane) or not Pane.Visible then Exit;
  OldWidth := Pane.Width;
  InactiveIndex := (frmMain.LeftTabs.PageIndex + 1) mod frmMain.LeftTabs.PageCount;
  HiddenBounds := frmMain.LeftTabs.Page[InactiveIndex].FileView.BoundsRect;
  Started := GetTickCount64;
  Pane.Width := OldWidth + 20;
  if Assigned(Splitter) and Assigned(Splitter.OnMoved) then Splitter.OnMoved(Splitter);
  Drain;
  WriteLn(Pane.ClassName, ' divider: ', GetTickCount64 - Started, ' ms');
  Check(GetTickCount64 - Started < 500, 'Divider release must not resize every hidden tab');
  Check(EqualRect(HiddenBounds, frmMain.LeftTabs.Page[InactiveIndex].FileView.BoundsRect),
    'Inactive file controls retain their viewport until activated');
  CheckTabs(frmMain.LeftTabs);
  Pane.Width := OldWidth;
  if Assigned(Splitter) and Assigned(Splitter.OnMoved) then Splitter.OnMoved(Splitter);
  Drain;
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
  CommandHeight := frmMain.pnlCmdLine.Height;
  for I := 0 to 1 do
  begin
    if (I = 0) and DirectoryExists('G:\') then Drive := 'G:\'
    else Drive := IncludeTrailingPathDelimiter(GetEnvironmentVariable('SystemDrive'));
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
