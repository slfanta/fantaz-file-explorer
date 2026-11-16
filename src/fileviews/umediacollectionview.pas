unit uMediaCollectionView;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, Grids, Types, DCXmlConfig,
  uFileView, uFileViewWithGrid, uThumbFileView, uMediaCollectionStyle, uFile, uFileSource;

type
  TMediaCollectionView = class;

  TMediaCollectionGrid = class(TThumbDrawGrid)
  private
    function Collection: TMediaCollectionView;
    function Scale(Value: Integer): Integer;
  protected
    procedure UpdateView; override;
    procedure CalculateColumnWidth; override;
    procedure CalculateColRowCount; override;
    function MouseOnGrid(X, Y: LongInt): Boolean; override;
  public
    function ThumbnailRect(const Cell: TRect): TRect;
    function CaptionRect(const Cell: TRect): TRect;
    function ItemRect(const Cell: TRect): TRect;
    procedure DrawCell(ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState); override;
  end;

  { A thumbnail view with its own geometry and style, using the existing file
    model, workers, disk cache, navigation, blue selection and drag/drop. }
  TMediaCollectionView = class(TThumbFileView)
  private
    FStyle: TMediaCollectionStyle;
    FItemWidth, FWheelRemainder: Integer;
    FReady: Boolean;
  protected
    procedure CreateDefault(AOwner: TWinControl); override;
    function GetFileViewGridClass: TFileViewGridClass; override;
    function ThumbnailsInBackground: Boolean; override;
    procedure PrepareThumbnails; override;
    procedure dgPanelMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean); override;
    procedure DoUpdateView; override;
    function GetFileRect(FileIndex: PtrInt): TRect; override;
    function GetIconRect(FileIndex: PtrInt): TRect; override;
    function GetFileIndexFromCursor(X, Y: Integer; out AtFileList: Boolean): PtrInt; override;
    procedure UpdateRenameFileEditPosition(const withExt: Boolean); override;
  public
    constructor Create(AOwner: TWinControl; AFileView: TFileView; AFlags: TFileViewFlags = []); override;
    constructor Create(AOwner: TWinControl; AConfig: TXmlConfig; ANode: TXmlNode; AFlags: TFileViewFlags = []); override;
    procedure LoadConfiguration(AConfig: TXmlConfig; ANode: TXmlNode); override;
    procedure SaveConfiguration(AConfig: TXmlConfig; ANode: TXmlNode; ASaveHistory: Boolean); override;
    procedure CloneTo(FileView: TFileView); override;
    function Clone(NewParent: TWinControl): TMediaCollectionView; override;
    procedure Zoom(Steps: Integer);
    procedure SetItemWidth(Value: Integer);
    procedure ReloadStyle;
    function CachedBitmapBytes: Int64;
    property Style: TMediaCollectionStyle read FStyle;
    property ItemWidth: Integer read FItemWidth;
  end;

implementation

uses
  Forms, Math, LCLType, uGlobsPaths, uGlobs, uDisplayFile,
  uFileViewWorker, uPixmapManager, uDebug, uTypes;

constructor TMediaCollectionView.Create(AOwner: TWinControl; AFileView: TFileView; AFlags: TFileViewFlags);
var WasLoading: Boolean;
begin
  // A view switch can arrive while navigation is loading. CloneTo only copies
  // the last completed list; request the new path in our own worker as needed.
  WasLoading := TMediaCollectionView(AFileView).IsLoadingFileList;
  inherited Create(AOwner, AFileView, AFlags);
  if WasLoading then Reload(True);
end;

constructor TMediaCollectionView.Create(AOwner: TWinControl; AConfig: TXmlConfig;
  ANode: TXmlNode; AFlags: TFileViewFlags);
begin
  inherited Create(AOwner, AConfig, ANode, AFlags);
end;

function TMediaCollectionGrid.Collection: TMediaCollectionView;
begin
  Result := TMediaCollectionView(FThumbView);
end;

function TMediaCollectionGrid.Scale(Value: Integer): Integer;
begin
  Result := MulDiv(Value, Font.PixelsPerInch, 96);
end;

procedure TMediaCollectionGrid.CalculateColumnWidth;
begin
  DefaultColWidth := Scale(Collection.ItemWidth) + Scale(Collection.Style.ColumnGap);
end;

procedure TMediaCollectionGrid.CalculateColRowCount;
var
  Index, ColumnCount, Rows, CellWidth, C, R: Integer;
begin
  if (FUpdateColCount > 0) or not Assigned(FFileView.DisplayFiles) then Exit;
  Inc(FUpdateColCount);
  BeginUpdate;
  try
    Index := CellToIndex(Col, Row);
    ColumnCount := Max(1, ClientWidth div Max(1, DefaultColWidth));
    Rows := Max(1, (FFileView.DisplayFiles.Count + ColumnCount - 1) div ColumnCount);
    ColCount := ColumnCount;
    RowCount := Rows;
    // Keep the requested thumbnail size and gap. Extra viewport space belongs
    // after the last column, rather than being distributed between items.
    CellWidth := Max(1, Min(ClientWidth, DefaultColWidth));
    for C := 0 to ColumnCount - 1 do ColWidths[C] := CellWidth;
    DefaultRowHeight := MediaThumbnailHeight(Max(1, Min(Scale(Collection.ItemWidth),
      CellWidth - Scale(Collection.Style.ColumnGap)))) + Scale(Collection.Style.CaptionGap +
      Collection.Style.CaptionHeight + Collection.Style.RowGap);
    if Index >= 0 then
    begin
      IndexToCell(Index, C, R);
      SetColRow(C, R);
    end;
  finally
    EndUpdate(True);
    Dec(FUpdateColCount);
  end;
end;

procedure TMediaCollectionGrid.UpdateView;
begin
  Flat := True;
  Color := Collection.Style.Background;
  Font.Name := Collection.Style.FontName;
  Font.Size := Collection.Style.FontSize;
  Font.Style := [];
  Canvas.Font.Assign(Font);
  BorderSpacing.Around := Scale(Collection.Style.OuterPadding);
  DefaultRowHeight := Scale(MediaThumbnailHeight(Collection.ItemWidth) +
    Collection.Style.CaptionGap + Collection.Style.CaptionHeight + Collection.Style.RowGap);
  CalculateColumnWidth;
  CalculateColRowCount;
  Invalidate;
end;

function TMediaCollectionGrid.ThumbnailRect(const Cell: TRect): TRect;
var ImageWidth: Integer;
begin
  ImageWidth := Max(1, Min(Scale(Collection.ItemWidth), Cell.Width - Scale(Collection.Style.ColumnGap)));
  Result := Rect(Cell.Left + (Cell.Width - ImageWidth) div 2, Cell.Top,
    Cell.Left + (Cell.Width + ImageWidth) div 2, Cell.Top + MediaThumbnailHeight(ImageWidth));
  Result.Right := Result.Left + ImageWidth;
end;

function TMediaCollectionGrid.CaptionRect(const Cell: TRect): TRect;
begin
  Result := ThumbnailRect(Cell);
  Result.Top := Result.Bottom + Scale(Collection.Style.CaptionGap);
  Result.Bottom := Result.Top + Scale(Collection.Style.CaptionHeight);
end;

function TMediaCollectionGrid.ItemRect(const Cell: TRect): TRect;
begin
  Result := ThumbnailRect(Cell);
  Result.Bottom := CaptionRect(Cell).Bottom;
end;

function TMediaCollectionGrid.MouseOnGrid(X, Y: LongInt): Boolean;
var C, R: Integer;
begin
  MouseToCellWithoutOutbound(X, Y, C, R);
  Result := (CellToIndex(C, R) >= 0) and PtInRect(ItemRect(CellRect(C, R)), Point(X, Y));
end;

procedure TMediaCollectionGrid.DrawCell(ACol, ARow: Integer; ARect: TRect; AState: TGridDrawState);
var
  Index, W, H: Integer;
  Item: TDisplayFile;
  ImageBounds, TextBounds, Dest: TRect;
  Bitmap: TBitmap;
  CaptionText: String;
  Selected: Boolean;
  Ratio: Double;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Collection.Style.Background;
  Canvas.FillRect(ARect);
  Index := CellToIndex(ACol, ARow);
  if Index < 0 then Exit;
  Item := Collection.DisplayFiles[Index];
  // Use the standard selection palette; the caret never adds an extra target.
  Selected := Item.Selected or ((gdSelected in AState) and Collection.Active and
    not Collection.FExplicitSelection and not Collection.HasSelectedFiles);
  if Selected then
  begin
    Canvas.Brush.Color := gColors.FilePanel^.CursorColor;
    Canvas.FillRect(ItemRect(ARect));
  end;
  ImageBounds := ThumbnailRect(ARect);
  Canvas.Brush.Color := Collection.Style.ThumbnailBackground;
  Canvas.FillRect(ImageBounds);
  Bitmap := nil;
  if InRange(Item.Tag, 0, Collection.FBitmapList.Count - 1) then Bitmap := Collection.FBitmapList[Item.Tag];
  if Assigned(Bitmap) and (Bitmap.Width > 0) and (Bitmap.Height > 0) then
  begin
    Ratio := Min(ImageBounds.Width / Bitmap.Width, ImageBounds.Height / Bitmap.Height);
    // Tiny generic icons stay small; photographs and posters scale to the box.
    if (Bitmap.Width <= 64) and (Bitmap.Height <= 64) then Ratio := Min(1.0, Ratio);
    W := Max(1, Round(Bitmap.Width * Ratio));
    H := Max(1, Round(Bitmap.Height * Ratio));
    Dest := Rect(ImageBounds.Left + (ImageBounds.Width - W) div 2,
      ImageBounds.Top + (ImageBounds.Height - H) div 2, 0, 0);
    Dest.Right := Dest.Left + W;
    Dest.Bottom := Dest.Top + H;
    Canvas.StretchDraw(Dest, Bitmap);
  end
  else
    PixMapManager.DrawBitmap(Item, Canvas,
      ImageBounds.Left + (ImageBounds.Width - gIconsSize) div 2,
      ImageBounds.Top + (ImageBounds.Height - gIconsSize) div 2);

  TextBounds := CaptionRect(ARect);
  Canvas.Font.Assign(Font);
  if Selected then Canvas.Font.Color := gColors.FilePanel^.CursorText
  else Canvas.Font.Color := Collection.Style.TextColor;
  CaptionText := Item.DisplayName;
  if Collection.Style.HideExtension and not Item.FSFile.IsDirectory then
    CaptionText := ChangeFileExt(CaptionText, '');
  CaptionText := FitOtherCellText(CaptionText, Canvas, Max(1, TextBounds.Width - Scale(8)));
  Canvas.Brush.Style := bsClear;
  Canvas.TextOut(TextBounds.Left + (TextBounds.Width - Canvas.TextWidth(CaptionText)) div 2,
    TextBounds.Top + (TextBounds.Height - Canvas.TextHeight(CaptionText)) div 2, CaptionText);
  Canvas.Brush.Style := bsSolid;
end;

procedure TMediaCollectionView.ReloadStyle;
var StylePath: String; OldCacheWidth, I: Integer;
begin
  OldCacheWidth := FStyle.CacheWidth;
  StylePath := gpCfgDir + MediaCollectionStyleFile;
  try
    if not FileExists(StylePath) then WriteDefaultMediaCollectionStyle(StylePath);
    FStyle := LoadMediaCollectionStyle(StylePath);
  except
    on E: Exception do
    begin
      FStyle := DefaultMediaCollectionStyle;
      DCDebug('Cannot load media collection style: ', E.Message);
    end;
  end;
  FItemWidth := EnsureRange(FItemWidth, FStyle.MinimumWidth, FStyle.MaximumWidth);
  if FReady then
  begin
    if OldCacheWidth <> FStyle.CacheWidth then
    begin
      StopWorkers;
      FBitmapList.Clear;
      if Assigned(FAllDisplayFiles) then
        for I := 0 to FAllDisplayFiles.Count - 1 do FAllDisplayFiles[I].Tag := -1;
      FThumbnailManager.RequestedSize := Size(FStyle.CacheWidth, MediaThumbnailHeight(FStyle.CacheWidth));
    end;
    UpdateView;
  end;
end;

procedure TMediaCollectionView.CreateDefault(AOwner: TWinControl);
begin
  FStyle := DefaultMediaCollectionStyle;
  FItemWidth := FStyle.ThumbnailWidth;
  ReloadStyle;
  FItemWidth := FStyle.ThumbnailWidth;
  inherited CreateDefault(AOwner);
  // Keep decode resolution independent of zoom. Share providers, but give this
  // view a cache namespace so ordinary square thumbnails do not invalidate it.
  FThumbnailManager.RequestedSize := Size(FStyle.CacheWidth, MediaThumbnailHeight(FStyle.CacheWidth));
  FThumbnailManager.CacheNamespace := 'media-collection:';
  FReady := True;
end;

function TMediaCollectionView.GetFileViewGridClass: TFileViewGridClass;
begin
  Result := TMediaCollectionGrid;
end;

function TMediaCollectionView.ThumbnailsInBackground: Boolean;
begin
  Result := True;
end;

function TMediaCollectionView.CachedBitmapBytes: Int64;
var I: Integer;
begin
  Result := 0;
  for I := 0 to FBitmapList.Count - 1 do
    if Assigned(FBitmapList[I]) then Inc(Result, Int64(FBitmapList[I].Width) * FBitmapList[I].Height * 4);
end;

procedure TMediaCollectionView.PrepareThumbnails;
var I: Integer; VisibleFiles: TRange; Bytes, Limit: Int64; Item: TDisplayFile;
begin
  // All bitmap publication occurs on this thread. Trim off-screen images only,
  // retaining visible previews even if an unusually large viewport exceeds cap.
  Bytes := CachedBitmapBytes;
  Limit := Int64(FStyle.CacheMiB) * 1024 * 1024;
  if (Bytes <= Limit) or not Assigned(FAllDisplayFiles) then Exit;
  VisibleFiles := GetVisibleFilesIndexes;
  for I := 0 to FAllDisplayFiles.Count - 1 do
  begin
    Item := FAllDisplayFiles[I];
    if InRange(Item.Tag, 0, FBitmapList.Count - 1) and Assigned(FBitmapList[Item.Tag]) and
      ((PtrInt(Item.DisplayItem) < VisibleFiles.First) or (PtrInt(Item.DisplayItem) > VisibleFiles.Last)) and
      (Item.Busy * [bsTag] = []) then
    begin
      Dec(Bytes, Int64(FBitmapList[Item.Tag].Width) * FBitmapList[Item.Tag].Height * 4);
      FBitmapList[Item.Tag] := nil;
      Item.Tag := -1;
      if Bytes <= Limit then Break;
    end;
  end;
end;

procedure TMediaCollectionView.Zoom(Steps: Integer);
begin
  SetItemWidth(FItemWidth + Steps * FStyle.ZoomStep);
end;

procedure TMediaCollectionView.SetItemWidth(Value: Integer);
var Index, NewWidth: Integer;
begin
  NewWidth := EnsureRange(Value, FStyle.MinimumWidth, FStyle.MaximumWidth);
  if NewWidth = FItemWidth then Exit;
  Index := GetActiveFileIndex;
  FItemWidth := NewWidth;
  FUpdatingActiveFile := True;
  try
    TMediaCollectionGrid(dgPanel).UpdateView;
    if Index >= 0 then SetActiveFile(Index, True);
  finally FUpdatingActiveFile := False; end;
  Notify([fvnVisibleFilePropertiesChanged]);
end;

procedure TMediaCollectionView.dgPanelMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
var Steps: Integer;
begin
  if Shift = [ssCtrl] then
  begin
    Inc(FWheelRemainder, WheelDelta);
    Steps := FWheelRemainder div 120;
    FWheelRemainder := FWheelRemainder mod 120;
    if Steps <> 0 then Zoom(Steps);
    Handled := True;
  end
  else inherited dgPanelMouseWheel(Sender, Shift, WheelDelta, MousePos, Handled);
end;

procedure TMediaCollectionView.DoUpdateView;
begin
  inherited DoUpdateView;
  Color := FStyle.Background;
  TabHeader.Visible := False;
  dgPanel.FocusRectVisible := False;
end;

function TMediaCollectionView.GetFileRect(FileIndex: PtrInt): TRect;
begin
  Result := TMediaCollectionGrid(dgPanel).ItemRect(inherited GetFileRect(FileIndex));
end;

function TMediaCollectionView.GetIconRect(FileIndex: PtrInt): TRect;
begin
  Result := TMediaCollectionGrid(dgPanel).ThumbnailRect(inherited GetFileRect(FileIndex));
end;

function TMediaCollectionView.GetFileIndexFromCursor(X, Y: Integer; out AtFileList: Boolean): PtrInt;
begin
  Result := inherited GetFileIndexFromCursor(X, Y, AtFileList);
  if not TMediaCollectionGrid(dgPanel).MouseOnGrid(X, Y) then Result := -1;
end;

procedure TMediaCollectionView.UpdateRenameFileEditPosition(const withExt: Boolean);
var R: TRect;
begin
  R := TMediaCollectionGrid(dgPanel).CaptionRect(dgPanel.CellRect(dgPanel.Col, dgPanel.Row));
  edtRename.Font.Assign(dgPanel.Font);
  edtRename.SetBounds(R.Left, R.Top, R.Width, R.Height);
end;

procedure TMediaCollectionView.LoadConfiguration(AConfig: TXmlConfig; ANode: TXmlNode);
begin
  inherited LoadConfiguration(AConfig, ANode);
  FItemWidth := EnsureRange(AConfig.GetValue(ANode, 'MediaCollection/ItemWidth', FStyle.ThumbnailWidth),
    FStyle.MinimumWidth, FStyle.MaximumWidth);
end;

procedure TMediaCollectionView.SaveConfiguration(AConfig: TXmlConfig; ANode: TXmlNode; ASaveHistory: Boolean);
begin
  inherited SaveConfiguration(AConfig, ANode, ASaveHistory);
  AConfig.SetAttr(ANode, 'Type', 'media-collection');
  AConfig.SetValue(ANode, 'MediaCollection/ItemWidth', FItemWidth);
end;

procedure TMediaCollectionView.CloneTo(FileView: TFileView);
begin
  inherited CloneTo(FileView);
  if FileView is TMediaCollectionView then TMediaCollectionView(FileView).FItemWidth := FItemWidth;
end;

function TMediaCollectionView.Clone(NewParent: TWinControl): TMediaCollectionView;
begin
  Result := TMediaCollectionView.Create(NewParent, Self);
end;

end.
