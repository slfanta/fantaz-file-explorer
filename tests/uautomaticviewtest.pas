unit uAutomaticViewTest;

{$mode objfpc}{$H+}

interface

procedure RunAutomaticViewTest;

implementation

uses
  Classes, SysUtils, Windows, Forms, Controls, fMain, uMainCommands, uGlobsPaths,
  uFileView, uFileSourceUtil, uFolderViewPolicy, uAutomaticViewMode,
  uColumnsFileView, uBriefFileView, uThumbFileView, uMediaCollectionView,
  uFileViewNotebook, uColumns, DCXmlConfig, uFilePanelSelect, uCmdLineParams, uFile,
  uFileSorting;

type TViewAccess = class(TFileView);

procedure Check(Value: Boolean; const Message: String);
begin
  if not Value then raise Exception.Create(Message);
end;

procedure PumpFor(Milliseconds: Integer);
var UntilTick: QWord;
begin
  UntilTick := GetTickCount64 + QWord(Milliseconds);
  repeat
    Application.ProcessMessages;
    Sleep(2);
  until GetTickCount64 >= UntilTick;
end;

procedure WaitView(ViewClass: TFileViewClass; const Why: String; Right: Boolean = False);
var UntilTick: QWord; View: TFileView;
begin
  UntilTick := GetTickCount64 + 6000;
  repeat
    PumpFor(10);
    if Right then View := frmMain.FrameRight else View := frmMain.FrameLeft;
    if (View.ClassType = ViewClass) and not TViewAccess(View).IsLoadingFileList then Exit;
  until GetTickCount64 >= UntilTick;
  Check(False, Why + ': actual ' + View.ClassName);
end;

procedure WaitNameSort(Direction: TSortDirection; const Why: String);
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 3000;
  repeat
    PumpFor(10);
    if IsNameSorting(frmMain.FrameLeft.Sorting, Direction) then Exit;
  until GetTickCount64 >= Deadline;
  Check(False, Why);
end;

function SlowResolver(const Path: String): TFolderTemplate;
begin
  Sleep(180);
  Result := ftVideos;
end;

procedure RunAutomaticViewTest;
var
  Root, General, Missing, Pictures, Videos, Documents, Music: String;
  OriginalPage, NewPage: TFileViewPage;
  I: Integer;
  OldView: TFileView;
  Worker: TFolderTemplateWorker;
  Reply: TFolderTemplateResult;
  Started, Deadline: QWord;
  TempConfig: TXmlConfig;
  Controller: TAutomaticViewMode;
  Stream: TFileStream;
  Params: TCommandLineParams;
  Selected: TFiles;
  function Folder(const Name, Template: String; Unicode: Boolean = False): String;
  var Bytes: RawByteString; Text: UnicodeString; Stream: TFileStream;
  begin
    Result := Root + Name + DirectorySeparator;
    ForceDirectories(Result);
    if Template = '' then Exit;
    Stream := TFileStream.Create(Result + 'desktop.ini', fmCreate);
    try
      if Unicode then
      begin
        Text := #$FEFF + UnicodeString('[ViewState]' + #13#10 + 'FolderType=' + Template + #13#10);
        Stream.WriteBuffer(Text[1], Length(Text) * 2);
      end
      else
      begin
        Bytes := '[ViewState]' + #13#10 + 'FolderType=' + Template + #13#10;
        Stream.WriteBuffer(Bytes[1], Length(Bytes));
      end;
    finally Stream.Free; end;
  end;
  procedure Go(const Path: String; Expected: TFileViewClass);
  begin
    Started := GetTickCount64;
    Check(ChooseFileSource(frmMain.FrameLeft, Path), 'Navigate to fixture ' + Path);
    Check(GetTickCount64 - Started < 500, 'Navigation does not block on folder metadata');
    WaitView(Expected, 'Automatic view after ' + Path);
    WriteLn('Automatic folder switch ', ExtractFileName(ExcludeTrailingPathDelimiter(Path)), ': ',
      GetTickCount64 - Started, ' ms');
  end;
begin
  Root := gpCfgDir + 'template fixture' + DirectorySeparator;
  ForceDirectories(Root);
  General := Folder('general', 'Generic');
  Missing := Folder('unset', '');
  Pictures := Folder('pictures', 'Pictures', True);
  Videos := Folder('videos', 'Videos');
  Documents := Folder('documents', 'Documents');
  Music := Folder('music', 'Music');
  Check(ReadFolderTemplate(Pictures) = ftPictures, 'Read Windows UTF-16 desktop.ini Pictures template');
  Check(ReadFolderTemplate(Videos) = ftVideos, 'Read ANSI Videos template');
  Check(ReadFolderTemplate(General) = ftGeneral, 'Read explicit General items');
  Check(ReadFolderTemplate(Missing) = ftUnspecified, 'Missing metadata is unspecified');
  Check(not UsesMediaCollection(ReadFolderTemplate(Documents)) and
    not UsesMediaCollection(ReadFolderTemplate(Music)), 'Documents and Music keep the manual mode');

  Check(not frmMain.AutomaticViewMode.Enabled, 'Auto switching is opt-in initially');
  frmMain.SetActiveFrame(fpLeft);
  frmMain.Commands.cm_SmallDetailedView([]);
  frmMain.Commands.QueueDetailedZoom(2);
  Check(frmMain.AutomaticViewMode.ManualMode.DetailsFontSize = 11, 'Remember manual detailed font size');
  Go(Videos, TColumnsFileView);
  PumpFor(200);
  Check(frmMain.FrameLeft is TColumnsFileView, 'Disabled policy does not switch media folders');
  WaitNameSort(sdDescending,
    'Video template defaults to name descending even when automatic view mode is off');
  frmMain.Commands.cm_AutomaticViewSwitching([]);
  Check(frmMain.actAutomaticViewSwitching.Checked, 'Show toggle reflects enabled policy');
  WaitView(TMediaCollectionView, 'Enabling applies to the current video folder');
  Check(frmMain.AutomaticViewMode.ManualMode.Kind = 'columns', 'Auto media does not overwrite manual preference');
  Go(Pictures, TMediaCollectionView);
  WaitNameSort(sdDescending, 'Pictures/media folders default to descending names');
  frmMain.AutomaticViewMode.Schedule(frmMain.FrameLeft, True);
  frmMain.Commands.cm_SortByNameAscending([]);
  PumpFor(150);
  Check(IsNameSorting(frmMain.FrameLeft.Sorting, sdAscending), 'Explicit ascending overrides media default for this visit');
  Go(Videos, TMediaCollectionView);
  WaitNameSort(sdDescending, 'Opening another media folder reapplies descending default');
  Go(Pictures, TMediaCollectionView);
  Go(General, TColumnsFileView);
  Check(TColumnsFileView(frmMain.FrameLeft).IsSmallDetailed and
    (TColumnsFileView(frmMain.FrameLeft).DetailsFontSize = 11), 'Restore manual compact details and font size');
  Go(Missing, TColumnsFileView);
  Go(Documents, TColumnsFileView);
  Go(Music, TColumnsFileView);
  Go(Videos, TMediaCollectionView);
  frmMain.Commands.cm_BriefView([]);
  PumpFor(200);
  Check(frmMain.FrameLeft is TBriefFileView, 'Manual choice wins immediately within a media folder');
  Go(Pictures, TMediaCollectionView);
  Go(General, TBriefFileView);
  frmMain.Commands.cm_MediaCollectionView([]);
  TMediaCollectionView(frmMain.FrameLeft).SetItemWidth(396);
  frmMain.RememberUserView(frmMain.FrameLeft);
  Go(Videos, TMediaCollectionView);
  Go(Missing, TMediaCollectionView);
  Check(TMediaCollectionView(frmMain.FrameLeft).ItemWidth = 396, 'Manually chosen media can remain the fallback with its zoom');
  frmMain.Commands.cm_SmallDetailedView([]);
  Go(Pictures, TMediaCollectionView);
  frmMain.Commands.cm_AutomaticViewSwitching([]);
  WaitView(TColumnsFileView, 'Disabling restores the most recent manual mode');
  Go(Videos, TColumnsFileView);
  frmMain.Commands.cm_AutomaticViewSwitching([]);
  WaitView(TMediaCollectionView, 'Re-enabling evaluates the current folder');

  // Explicit source-owned layouts are independent of the filesystem policy.
  Check(ChooseFileSource(frmMain.FrameLeft, 'This PC\'), 'Open virtual This PC');
  PumpFor(200);
  Check(frmMain.FrameLeft is TColumnsFileView, 'This PC retains its own view');
  Check(frmMain.AutomaticViewMode.ManualMode.Kind = 'columns', 'Virtual source never changes the manual preference');
  Go(General, TColumnsFileView);
  WriteLn('Check independent right-pane policy');
  frmMain.SetActiveFrame(fpRight);
  Check(ChooseFileSource(frmMain.FrameRight, Videos), 'Navigate in the other pane');
  WaitView(TMediaCollectionView, 'Right pane receives its own classification', True);
  Check(frmMain.FrameLeft is TColumnsFileView, 'Other pane keeps its current folder view');
  frmMain.SetActiveFrame(fpLeft);

  // A late media result cannot apply after rapid navigation to general items.
  Check(ChooseFileSource(frmMain.FrameLeft, Pictures), 'Schedule media result');
  Check(ChooseFileSource(frmMain.FrameLeft, Missing), 'Navigate away before reply');
  PumpFor(600);
  Check(frmMain.FrameLeft is TColumnsFileView, 'Stale results do not change the new folder');
  WriteLn('Check tab-close cancellation');
  OriginalPage := frmMain.LeftTabs.ActivePage;
  NewPage := frmMain.LeftTabs.AddPage;
  OldView := OriginalPage.FileView.Clone(NewPage);
  frmMain.AssignEvents(OldView);
  frmMain.LeftTabs.PageIndex := frmMain.LeftTabs.PageCount - 1;
  Check(ChooseFileSource(OldView, Videos), 'Schedule template lookup on a disposable tab');
  frmMain.LeftTabs.RemovePage(NewPage);
  PumpFor(300);
  frmMain.LeftTabs.PageIndex := 0;
  Check(frmMain.FrameLeft is TColumnsFileView, 'Closing a tab invalidates pending results safely');

  WriteLn('Check background worker');
  Worker := TFolderTemplateWorker.Create(@SlowResolver);
  Started := GetTickCount64;
  for I := 1 to 20 do Worker.Request(I, General);
  Check(GetTickCount64 - Started < 50, 'Slow metadata request never blocks caller');
  Deadline := GetTickCount64 + 2000;
  repeat PumpFor(10) until Worker.TakeResult(Reply) or (GetTickCount64 > Deadline);
  Check(Reply.Template = ftVideos, 'Worker returns classification with no UI callback');
  Worker.Request(99, Videos);
  Started := GetTickCount64;
  Worker.Stop;
  Check(GetTickCount64 - Started < 50, 'Closing the worker does not wait for slow storage');

  // The independent controller reads/writes only its own preferences.
  TempConfig := TXmlConfig.Create(gpCfgDir + 'policy-persistence.xml');
  try
    Controller := TAutomaticViewMode.Create(nil, TempConfig);
    Controller.RememberManual(frmMain.FrameLeft);
    Controller.SetEnabled(True);
    Controller.Free;
    Check(TempConfig.Save, 'Persist policy config to disk');
    FreeAndNil(TempConfig);
    TempConfig := TXmlConfig.Create(gpCfgDir + 'policy-persistence.xml', True);
    Controller := TAutomaticViewMode.Create(nil, TempConfig);
    try
      Check(Controller.Enabled and (Controller.ManualMode.Kind = 'columns'), 'Enabled and manual preference survive controller restart');
    finally Controller.Free; end;
  finally TempConfig.Free; end;
  Go(General, TColumnsFileView);
  Stream := TFileStream.Create(Videos + 'external-target.txt', fmCreate);
  Stream.Free;
  FillChar(Params, SizeOf(Params), 0);
  Params.ActivePanelPath := Videos + 'external-target.txt';
  frmMain.LoadTabsCommandLine(Params);
  WaitView(TMediaCollectionView, 'External file target uses the template view');
  Selected := frmMain.FrameLeft.CloneSelectedFiles;
  try
    Check((Selected.Count = 1) and (Selected[0].Name = 'external-target.txt'),
      'Automatic layout preserves the exact externally requested selection');
  finally Selected.Free; end;
  WriteLn('Automatic view templates, manual fallback, stale results, virtual sources and persistence checks passed.');
end;

end.
