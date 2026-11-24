unit uBookmarkDropTest;

{$mode objfpc}{$H+}

interface

uses uBookmarksPane;
procedure RunBookmarkDropTest(Pane: TBookmarksPane);

implementation

uses Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Windows, ActiveX, Menus,
  fMain, uFileView, uFileViewWithMainCtrl, uFileViewWorker, uFileSourceUtil,
  uFilePanelSelect, uFolderBookmarks, uDragDropEx, uOleDragDrop, uGlobsPaths, uFile, uFileSource, uOSForms;

type
  TPaneAccess = class(TBookmarksPane);
  TViewAccess = class(TFileView);
  TMainControlAccess = class(TFileViewWithMainCtrl);
  TControlAccess = class(TWinControl);
  TOleTargetAccess = class(TDragDropTargetWindows);
  TCountingDataObject = class(THDropDataObject, IDataObject)
    Requests: Integer;
    function GetData(const Format: TFormatEtc; out Medium: TStgMedium): HRESULT; stdcall;
  end;

function TCountingDataObject.GetData(const Format: TFormatEtc; out Medium: TStgMedium): HRESULT; stdcall;
begin
  Inc(Requests);
  Result := inherited GetData(Format, Medium);
end;

procedure Check(Value: Boolean; const Why: String);
begin
  if not Value then raise Exception.Create(Why);
end;

procedure Drain;
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 5000;
  repeat
    Application.ProcessMessages;
    if TViewAccess(frmMain.FrameRight).GetCurrentWorkType = fvwtNone then Exit;
    Sleep(2);
  until GetTickCount64 >= Deadline;
  raise Exception.Create('Drop fixture listing did not settle');
end;

procedure CheckNativePayloadGate(Pane: TBookmarksPane; const ExistingFile: String);
var Host: TPanel; Owner: TDragDropTargetWindows; Native: TFileDropTarget;
  Data: IDataObject; Payload: TCountingDataObject; Effect: DWORD; I, Requests: Integer;
begin
  Host := TPanel.Create(frmMain);
  Host.Parent := frmMain;
  Host.Visible := False;
  Host.HandleNeeded;
  Owner := TDragDropTargetWindows.Create(Host);
  Owner.FileNamesOnly := True;
  Owner.MaxFileCount := 1;
  Owner.RegisterEvents(@TPaneAccess(Pane).ExternalDragEnter, @TPaneAccess(Pane).ExternalDragOver,
    @TPaneAccess(Pane).ExternalDrop, @TPaneAccess(Pane).ExternalDragLeave);
  Native := TOleTargetAccess(Owner).FDragDropTarget;
  try
    Payload := TCountingDataObject.Create(DROPEFFECT_COPY);
    Data := Payload;
    Payload.Add('Z:\offline single.txt');
    Effect := DROPEFFECT_COPY;
    Check(Native.DragEnter(Data, MK_CONTROL, Classes.Point(0, 0), Effect) = S_OK, 'Native file-only entry succeeds');
    Check(Effect = DROPEFFECT_COPY, 'One native path is eligible without probing its storage');
    Requests := Payload.Requests;
    Check(Requests = 1, 'Native entry obtains path-count metadata once');
    for I := 1 to 1000 do
    begin
      Effect := DROPEFFECT_COPY;
      Native.DragOver(MK_CONTROL, Classes.Point(0, 0), Effect);
    end;
    Check(Payload.Requests = Requests, 'Repeated native hover never rereads payload or storage');
    Native.DragLeave;
    Effect := DROPEFFECT_COPY;
    Native.DragOver(0, Classes.Point(0, 0), Effect);
    Check(Effect = DROPEFFECT_NONE, 'Native leave clears eligibility');
    for I := 1 to 10000 do Payload.Add('Z:\offline ' + IntToStr(I) + '.txt');
    Effect := DROPEFFECT_COPY;
    Native.DragEnter(Data, 0, Classes.Point(0, 0), Effect);
    Check(Effect = DROPEFFECT_NONE, 'Large multi-item native payload is rejected at count gate');
    Effect := DROPEFFECT_COPY;
    Native.Drop(Data, 0, Classes.Point(0, 0), Effect);
    Check(Effect = DROPEFFECT_NONE, 'Rejected native drop reports no operation');
    Data := nil;
    Payload := TCountingDataObject.Create(DROPEFFECT_COPY);
    Data := Payload;
    Effect := DROPEFFECT_COPY;
    Native.DragEnter(Data, 0, Classes.Point(0, 0), Effect);
    Check(Effect = DROPEFFECT_NONE, 'Empty native payload is rejected');
    Data := nil;
    Payload := TCountingDataObject.Create(DROPEFFECT_COPY);
    Data := Payload;
    Payload.Add(ExistingFile);
    Effect := DROPEFFECT_COPY;
    Native.DragEnter(Data, 0, Pane.ClientToScreen(Classes.Point(4, 4)), Effect);
    Check(Effect = DROPEFFECT_COPY, 'Bookmark native target falls back to Copy when source lacks Link');
    Effect := DROPEFFECT_COPY or DROPEFFECT_LINK;
    Native.Drop(Data, 0, Pane.ClientToScreen(Classes.Point(4, 4)), Effect);
    Check(Effect = DROPEFFECT_LINK, 'Accepted native bookmark drop reports Link, never Move');
  finally
    Data := nil;
    Owner.Free;
    Host.Free;
  end;
end;

procedure RunBookmarkDropTest(Pane: TBookmarksPane);
var
  List: TListBox; Source: TWinControl; Saved: TFolderBookmarks;
  Names, Text: TStringList;
  Root, FileName, FolderName, OtherName, ManagerFile, LeftPath: String;
  I, InitialCount, FileIndex, FolderIndex, Top, LastY, SourceRefs: Integer;
  Accepted: Boolean; Effect: TDropEffect; P: TPoint; AFile: TFile;
  SourceFS: IFileSource;
  procedure EnterSource;
  begin
    Accepted := False;
    List.OnDragOver(List, Source, 4, 2, dsDragEnter, Accepted);
  end;
  procedure ReloadPane;
  var C, M: Integer; Menu: TPopupMenu;
  begin
    for C := 0 to Pane.ComponentCount - 1 do
      if Pane.Components[C] is TPopupMenu then
      begin
        Menu := TPopupMenu(Pane.Components[C]);
        for M := 0 to Menu.Items.Count - 1 do
          if Menu.Items[M].Caption = 'Refresh bookmarks' then
          begin
            Menu.Items[M].Click;
            Exit;
          end;
      end;
    raise Exception.Create('Existing bookmark Refresh menu missing');
  end;
begin
  List := nil;
  for I := 0 to Pane.ComponentCount - 1 do
    if Pane.Components[I] is TListBox then List := TListBox(Pane.Components[I]);
  Check(Assigned(List), 'Bookmark drop list exists');
  Root := gpCfgDir + 'bookmark drop fixture' + DirectorySeparator;
  FolderName := Root + 'one folder';
  FileName := Root + 'one file ' + UTF8Encode(UnicodeString(#$4E2D#$6587)) + '.txt';
  OtherName := Root + 'other.txt';
  ManagerFile := Root + 'manager.txt';
  ForceDirectories(FolderName);
  Names := TStringList.Create;
  Text := TStringList.Create;
  Saved := TFolderBookmarks.Create(gpCfgDir + 'bookmarks.json');
  try
    Text.Text := 'Bookmark drop leaves this content intact';
    Text.SaveToFile(FileName); Text.SaveToFile(OtherName); Text.SaveToFile(ManagerFile);
    Check(ChooseFileSource(frmMain.FrameRight, Root), 'Open drop source fixture');
    Drain;
    frmMain.SetActiveFrame(fpRight);
    SourceFS := frmMain.FrameRight.FileSource;
    SourceRefs := SourceFS.GetRefCount;
    Source := TMainControlAccess(frmMain.FrameRight).MainControl;
    LeftPath := frmMain.FrameLeft.CurrentPath;
    Saved.Load; InitialCount := Saved.Count;
    frmMain.FrameRight.SelectFile(FileName);
    EnterSource;
    Check(Accepted, 'Accept a single file dragged from a file pane');
    // Retain exactly the captured item when focus/selection later changes.
    frmMain.FrameRight.SelectFile(OtherName);
    for I := 1 to 500 do
      List.OnDragOver(List, Source, 4, 2, dsDragMove, Accepted);
    Check(Accepted, 'Repeated hover reuses the accepted source snapshot');
    List.OnDragOver(List, Source, 4, 2, dsDragLeave, Accepted);
    Check(Accepted, 'LCL pre-drop leave retains acceptance and the captured item');
    List.OnDragDrop(List, Source, 4, 2);
    Check(SourceFS.GetRefCount = SourceRefs, 'Internal drop does not retain the source interface');
    Check(List.Items.Count = InitialCount + 1, 'Single internal drop adds one bookmark');
    Saved.Load;
    Check(Saved.Count = InitialCount, 'Dropping remains unsaved until explicit Save');
    Pane.SaveBookmarks(nil); Saved.Load;
    FileIndex := Saved.IndexOfPath(FileName);
    Check((FileIndex = 0) and (Saved.Kinds[FileIndex] = bkFile) and
      (Saved.IndexOfPath(OtherName) < 0), 'Drop insertion stores the original file and its kind');
    Check(frmMain.FrameLeft.CurrentPath = LeftPath, 'Bookmark drop does not navigate or copy files');

    frmMain.FrameRight.MarkFiles(False);
    with TViewAccess(frmMain.FrameRight) do
      for I := 0 to DisplayFiles.Count - 1 do
        if (DisplayFiles[I].FSFile.FullPath = FileName) or
           (DisplayFiles[I].FSFile.FullPath = OtherName) then MarkFile(DisplayFiles[I], True);
    EnterSource;
    Check(not Accepted, 'Reject dragging multiple selected files');
    List.OnDragDrop(List, Source, 4, 2);
    Check(List.Items.Count = InitialCount + 1, 'Rejected multi-item internal drop has no effect');
    frmMain.FrameRight.SelectFile(OtherName);
    frmMain.FrameRight.MarkFiles(False);
    AFile := frmMain.FrameRight.CloneSingleSelectedOrActiveFile;
    try Check(not Assigned(AFile), 'An explicit empty selection has no drop target'); finally AFile.Free; end;
    EnterSource;
    Check(not Accepted, 'Reject an explicitly empty drag selection');
    frmMain.FrameRight.SelectFile(OtherName);
    EnterSource;
    Check(Accepted, 'Single item can start a new drop session');
    TControlAccess(Source).OnEndDrag(Source, nil, 4, 2);
    List.OnDragDrop(List, Source, 4, 2);
    Check(List.Items.Count = InitialCount + 1, 'Cancelling the source drag clears the captured target');

    Names.Add(OtherName); Names.Add(FolderName);
    P := List.ClientToScreen(Classes.Point(4, 2));
    Check(not TPaneAccess(Pane).ExternalDrop(Names, DropMoveEffect, P), 'Reject external multi-item drop before adding anything');
    Check(List.Items.Count = InitialCount + 1, 'External multi-item payload leaves list unchanged');
    Names.Clear; Names.Add(FolderName);
    Effect := DropMoveEffect;
    Check(TPaneAccess(Pane).ExternalDragEnter(Effect, P) and (Effect = DropLinkEffect), 'Bookmarks advertise reference creation, never source movement');
    Check(TPaneAccess(Pane).ExternalDrop(Names, Effect, P), 'One external folder is accepted');
    Check(SourceFS.GetRefCount = SourceRefs, 'External drop does not retain the source interface');
    Pane.SaveBookmarks(nil); Saved.Load;
    FolderIndex := Saved.IndexOfPath(FolderName);
    Check((FolderIndex = 0) and (Saved.Kinds[FolderIndex] = bkFolder), 'External folder uses existing type resolution and insertion order');
    Check(DirectoryExists(FolderName) and FileExists(FileName), 'Drop preserves both source items');
    Text.LoadFromFile(FileName);
    Check(Trim(Text.Text) = 'Bookmark drop leaves this content intact', 'File contents are unchanged');
    Saved.Rename(FileIndex + 1, 'custom hint'); Saved.Save;
    ReloadPane;
    InitialCount := List.Items.Count;
    Names.Clear; Names.Add(FileName);
    Check(TPaneAccess(Pane).ExternalDrop(Names, DropCopyEffect, P), 'Duplicate single-file drop is harmless');
    Check(List.Items.Count = InitialCount, 'Duplicate drop does not add another entry');
    Check(List.Items[FileIndex + 1] = 'custom hint', 'Duplicate drop preserves the custom bookmark label');
    Names[0] := Root + 'missing.txt';
    Check(not TPaneAccess(Pane).ExternalDrop(Names, DropCopyEffect, P), 'Missing external path is rejected silently');

    List.TopIndex := 0;
    Top := List.ItemRect(0).Top + 2;
    LastY := List.ItemRect(List.Items.Count - 1).Bottom + 2;
    List.OnMouseDown(List, mbLeft, [], 4, Top);
    List.OnDragOver(List, List, 4, LastY, dsDragEnter, Accepted);
    Check(Accepted, 'Existing single-bookmark reordering remains available');
    List.OnDragOver(List, List, 4, LastY, dsDragLeave, Accepted);
    Check(Accepted, 'Bookmark reorder survives LCL pre-drop leave');
    List.OnDragDrop(List, List, 4, LastY);
    List.OnEndDrag(List, List, 4, LastY);
    Check(List.Items.Count = InitialCount, 'Bookmark reordering keeps the same item count');
    Pane.SaveBookmarks(nil); Saved.Load;
    Check(Saved.IndexOfPath(FolderName) = Saved.Count - 1, 'Bookmark reorder uses the existing insertion model');
    TPaneAccess(Pane).ExternalDragLeave;
    CheckNativePayloadGate(Pane, OtherName);
    Pane.SaveBookmarks(nil); Saved.Load;
    Check(Saved.IndexOfPath(OtherName) >= 0, 'Native OLE adapter delivers a single file to the existing bookmark model');
    Check(SourceFS.GetRefCount = SourceRefs, 'Native drop does not retain the source interface');
    InitialCount := List.Items.Count;
    frmMain.FrameRight.SelectFile(ManagerFile);
    frmMain.ShowOnTop;
    Application.ProcessMessages;
    Source.BeginDrag(True);
    DragManager.DragMove(List.ClientToScreen(Classes.Point(4, 2)));
    DragManager.DragStop(True);
    Check(List.Items.Count = InitialCount + 1, 'Real LCL drag manager routes a single file to the bookmark list');
    Pane.SaveBookmarks(nil); Saved.Load;
    Check(Saved.IndexOfPath(ManagerFile) >= 0, 'Drag manager delivery persists its exact file target');
    WriteLn('Single-item bookmark drops, rejection, source retention, Save, reorder and native hover-count checks passed.');
  finally
    SourceFS := nil;
    Saved.Free; Text.Free; Names.Free;
  end;
  // Let bounded property/preview replies finish before the app shutdown check.
  for I := 1 to 50 do begin Application.ProcessMessages; Sleep(2); end;
end;

end.
