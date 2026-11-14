program ThisPCTest;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, Controls, Graphics, Types, SysUtils, Windows, Variants,
  uThisPCPath, uThisPCFileSource, uFileSource, uFile, uFileProperty,
  uFileSourceProperty, uFileSourceOperationTypes, uVfsModule, uFileSystemFileSource,
  uWin32WidgetSetDark, uDarkStyle, uDisplayFile, uFileViewWorker,
  uFileSorting, uFileFunctions, DCStringHashListUtf8, fQuickSearch,
  uGlobs, uColorExt;

type
  TListCheck = class
    Called, HasParent: Boolean;
    procedure Receive(var AllFiles, FilteredFiles: TDisplayFiles);
  end;

procedure TListCheck.Receive(var AllFiles, FilteredFiles: TDisplayFiles);
var
  I: Integer;
begin
  Called := True;
  for I := 0 to FilteredFiles.Count - 1 do
    if FilteredFiles[I].FSFile.Name = '..' then HasParent := True;
end;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure CheckRootParentRow(const Source: IFileSource; const Path: String; Expected: Boolean);
var
  Builder: TFileListBuilder;
  Capture: TListCheck;
  Existing: TDisplayFiles;
  Hashed: TStringHashListUtf8;
  Options: TQuickSearchOptions;
begin
  gShowIcons := sim_none;
  if not Assigned(gColorExt) then gColorExt := TColorExt.Create;
  Existing := nil; Hashed := nil;
  Options := Default(TQuickSearchOptions);
  Capture := TListCheck.Create;
  try
    Builder := TFileListBuilder.Create(Source, 0, '', Options, Path, nil, False,
      nil, [], nil, @Capture.Receive, Existing, Hashed);
    try
      Builder.Start;
      Check(Capture.Called and (Capture.HasParent = Expected), 'Real listing worker parent-row behavior for ' + Path);
    finally Builder.Free; end;
  finally Capture.Free; end;
end;

procedure CheckFrameCursors;
const
  Hits: array[0..7] of Integer = (HTLEFT, HTRIGHT, HTTOP, HTBOTTOM,
    HTTOPLEFT, HTBOTTOMRIGHT, HTTOPRIGHT, HTBOTTOMLEFT);
  Cursors: array[0..7] of PtrUInt = (32644, 32644, 32645, 32645,
    32642, 32642, 32643, 32643);
var
  Form: TForm;
  Previous: HCURSOR;
  I: Integer;
begin
  g_darkModeEnabled := True;
  ApplyDarkStyle;
  Form := TForm.CreateNew(nil);
  Previous := Windows.GetCursor;
  try
    Form.BorderStyle := bsSizeable;
    Form.HandleNeeded;
    Check((GetWindowLongPtr(Form.Handle, GWL_STYLE) and WS_THICKFRAME) <> 0, 'Native sizing frame is enabled');
    for I := 0 to High(Hits) do
    begin
      SendMessage(Form.Handle, WM_SETCURSOR, Form.Handle, Hits[I] or (WM_MOUSEMOVE shl 16));
      Check(Windows.GetCursor = LoadCursor(0, PChar(Cursors[I])), 'Native border/corner cursor follows hit test ' + IntToStr(Hits[I]));
    end;
    WriteLn('Native dark-window resize cursors passed for all four edges and corners.');
  finally
    Windows.SetCursor(Previous);
    Form.Free;
  end;
end;

var
  Source, LocalSource: IFileSource;
  Files: TFiles;
  AFile, Cloned: TFile;
  Mask: DWORD;
  ExpectedCount, I: Integer;
  Root: UnicodeString;
  Available, Total, Free: Int64;
  FreeProperty, UsedProperty: TFileVariantProperty;
  Columns: TFileSourceFields;
  Preview: Graphics.TBitmap;
  Params: TFileSourceUIParams;
  RowHeight: Integer;
  DisplayFiles: TDisplayFiles;
  Sortings: TFileSortings;
begin
  Application.Initialize;
  CheckFrameCursors;
  RegisterVirtualFileSource('This PC', ThisPCPath, TThisPCFileSource);
  Check(gVfsModuleList.GetFileSource(ThisPCPath) = TThisPCFileSource, 'Canonical path resolves through VFS');
  Check(gVfsModuleList.FindFileSource('TThisPCFileSource') = TThisPCFileSource, 'Tab persistence resolves source class');
  Source := TThisPCFileSource.GetFileSource;
  LocalSource := TFileSystemFileSource.GetFileSource;
  Check(LocalSource.GetRootParentPath('C:\') = ThisPCPath, 'Drive Up resolves through the generic root-parent contract');
  Check(LocalSource.GetRootParentPath('\\server\share\') = '', 'UNC roots retain existing behavior');
  Check(Source.GetRootParentPath(ThisPCPath) = '', 'This PC does not create a parent cycle');
  CheckRootParentRow(LocalSource, 'C:\', True);
  CheckRootParentRow(Source, ThisPCPath, False);
  Check(Source.IsPathAtRoot(ThisPCPath) and (Source.GetParentDir(ThisPCPath) = ''), 'This PC is the topmost directory');
  Check(fspNoneParent in Source.Properties, 'Up cannot escape This PC through older source history');
  Check(fspSaveableLoadable in Source.Properties, 'Normal tab history saves and reloads this source');
  Check(Source.GetOperationsTypes = [fsoList], 'Drive links cannot be deleted, renamed or copied as volumes');
  Check(Source.GetRealPath(ThisPCPath + 'C:') = 'C:\', 'Drive link resolves to actual root');
  Check(Source.GetRealPath(ThisPCPath) = ThisPCPath, 'This PC remains a virtual directory');
  Check(Source.GetDefaultView(Columns) and (Length(Columns) = 1), 'This PC requests its own flexible drive-row layout');
  Check(Source.GetUIHandler.GetPreferredRowHeight(192) = 2 * Source.GetUIHandler.GetPreferredRowHeight(96), 'Drive rows scale with DPI');
  Files := Source.GetFiles(ThisPCPath);
  try
    Mask := GetLogicalDrives;
    ExpectedCount := 0;
    for I := 0 to 25 do if (Mask and (DWORD(1) shl I)) <> 0 then Inc(ExpectedCount);
    Check(Files.Count = ExpectedCount, 'Drive count matches Windows logical drives');
    DisplayFiles := TDisplayFiles.Create(True);
    Sortings := nil;
    try
      for I := Files.Count - 1 downto 0 do DisplayFiles.Add(TDisplayFile.Create(Files[I].Clone));
      AddSorting(Sortings, [GetFileFunctionByName(Source.GetUIHandler.GetDefaultSortFunction)], sdAscending);
      TDisplayFileSorter.Sort(DisplayFiles, Sortings);
      for I := 1 to DisplayFiles.Count - 1 do
        Check(DisplayFiles[I - 1].FSFile.Name < DisplayFiles[I].FSFile.Name, 'Drive letters sort ascending regardless of labels');
    finally DisplayFiles.Free; end;
    Preview := Graphics.TBitmap.Create;
    RowHeight := Source.GetUIHandler.GetPreferredRowHeight(Screen.PixelsPerInch);
    try
      Preview.SetSize(720, RowHeight * Files.Count);
      for I := 0 to Files.Count - 1 do
      begin
        Params := Default(TFileSourceUIParams);
        Params.canvas := Preview.Canvas;
        Params.multiColumns := True;
        Params.drawingRect := Types.Rect(0, I * RowHeight, Preview.Width, (I + 1) * RowHeight);
        Params.displayFile := TDisplayFile.Create(Files[I].Clone);
        try
          Preview.Canvas.Brush.Color := RGBToColor(35, 35, 35);
          Preview.Canvas.Font.Color := clWhite;
          Source.GetUIHandler.draw(Params);
          if I = 0 then
          begin
            // During column changes properties can be temporarily absent.
            Params.displayFile.FSFile.ClearVariantProperties;
            Source.GetUIHandler.draw(Params);
            Params.displayFile.Free;
            Params.displayFile := TDisplayFile.Create(Files[I].Clone);
            Source.GetUIHandler.draw(Params);
          end;
        finally Params.displayFile.Free; end;
      end;
      Preview.SaveToFile(ExtractFilePath(ParamStr(0)) + 'thispc-layout.bmp');
    finally Preview.Free; end;
    for I := 0 to Files.Count - 1 do
    begin
      AFile := Files[I];
      Check(AFile.IsDirectory and AFile.IsLinkToDirectory, 'Each volume is a navigable directory link');
      Check(Source.GetRealPath(AFile.FullPath) = AFile.LinkProperty.LinkTo, 'Normal/new-tab drive paths agree');
      if AFile.SizeProperty.IsValid then
      begin
        Check(AFile.TypeProperty.Value <> '', 'Available volumes include filesystem format');
        Root := UTF8Decode(AFile.LinkProperty.LinkTo);
        Check(GetDiskFreeSpaceExW(PWideChar(Root), Available, Total, @Free), 'Windows capacity query succeeds');
        Check(AFile.Size = Total, 'Listed total matches full 64-bit Windows total');
        FreeProperty := TFileVariantProperty(AFile.Properties[TFilePropertyType(Ord(fpVariant) + 1)]);
        UsedProperty := TFileVariantProperty(AFile.Properties[TFilePropertyType(Ord(fpVariant) + 2)]);
        Check(Abs(Int64(FreeProperty.Value) - Free) < 256 * 1024 * 1024, 'Free agrees within concurrent disk activity');
        Check(Int64(FreeProperty.Value) + Int64(UsedProperty.Value) = AFile.Size, 'Used plus free equals total without overflow');
        Cloned := AFile.Clone;
        try
          Check(Cloned.Properties[fpVariant].Format(nil) = AFile.Properties[fpVariant].Format(nil), 'Property formatting survives normal file cloning');
          Check(VarIsNumeric(TFileVariantProperty(Cloned.Properties[fpVariant]).Value), 'Sorting retains numeric capacity');
        finally Cloned.Free; end;
        WriteLn(Source.GetDisplayFileName(AFile), ': ', AFile.Properties[fpVariant].Format(nil),
          ' total, ', FreeProperty.Format(nil), ' free');
      end;
    end;
    WriteLn('VFS registration, persisted source, directory links, drive count and 64-bit space checks passed.');
  finally Files.Free; end;
end.
