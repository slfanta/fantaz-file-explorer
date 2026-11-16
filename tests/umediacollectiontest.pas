unit uMediaCollectionTest;

{$mode objfpc}{$H+}

interface

procedure RunMediaCollectionTest;

implementation

uses
  Classes, SysUtils, Windows, Forms, Controls, Graphics, Grids, Types, Math, IniFiles,
  fMain, uMainCommands, uFileView, uMediaCollectionView, uMediaCollectionStyle,
  uGlobsPaths, uGlobs, uFileViewNotebook, uFileSourceUtil, uFile, uThumbnails,
  uThumbFileView, DCXmlConfig, uDisplayFile, uFileViewWorker;

type
  TGridAccess = class(TMediaCollectionGrid);
  TViewAccess = class(TMediaCollectionView)
    procedure Wheel(Delta: Integer; Modifiers: TShiftState);
    function Grid: TMediaCollectionGrid;
    procedure Trim;
    function Busy: Boolean;
    function PreviewCount: Integer;
  end;

var
  ProviderCalls: Integer;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

function Landscape(const Path: String; Size: TSize): TBitmap;
var N, I: Integer; Colors: array[0..3] of TColor;
begin
  Result := nil;
  if ExtractFileExt(Path) <> '.fantaztest' then Exit;
  Inc(ProviderCalls);
  N := StrToIntDef(Copy(ExtractFileName(Path), 7, 3), 0);
  Colors[0] := RGBToColor(80, 140, 190);
  Colors[1] := RGBToColor(150, 110, 180);
  Colors[2] := RGBToColor(210, 160, 90);
  Colors[3] := RGBToColor(80, 150, 130);
  Result := TBitmap.Create;
  Result.SetSize(Size.cx, Size.cy);
  // Benign generated landscapes stand in for posters in the render fixture.
  Result.Canvas.Brush.Color := Colors[N mod 4];
  Result.Canvas.FillRect(Rect(0, 0, Size.cx, Size.cy));
  Result.Canvas.Brush.Color := RGBToColor(220, 220, 200);
  Result.Canvas.Pen.Style := psClear;
  Result.Canvas.Ellipse(Size.cx * 3 div 4, Size.cy div 7,
    Size.cx * 3 div 4 + Size.cy div 4, Size.cy * 11 div 28);
  for I := 0 to 2 do
  begin
    Result.Canvas.Brush.Color := RGBToColor(35 + I * 12, 62 + I * 17, 65 + I * 13);
    Result.Canvas.Polygon([Point(-20 + I * Size.cx div 3, Size.cy),
      Point(Size.cx div 6 + I * Size.cx div 3, Size.cy div 3 + (N mod 4) * 15),
      Point(Size.cx div 2 + I * Size.cx div 3, Size.cy)]);
  end;
end;

procedure TViewAccess.Wheel(Delta: Integer; Modifiers: TShiftState);
var Handled: Boolean;
begin
  Handled := False;
  dgPanelMouseWheel(Grid, Modifiers, Delta, Point(20, 20), Handled);
  Check(Handled, 'Wheel gesture is handled by the collection');
end;

function TViewAccess.Grid: TMediaCollectionGrid;
begin
  Result := TMediaCollectionGrid(dgPanel);
end;

function TViewAccess.Busy: Boolean;
begin
  Result := GetCurrentWorkType <> fvwtNone;
end;

function TViewAccess.PreviewCount: Integer;
var I: Integer;
begin
  Result := 0;
  for I := 0 to FBitmapList.Count - 1 do
    if Assigned(FBitmapList[I]) then Inc(Result);
end;

procedure TViewAccess.Trim;
begin
  PrepareThumbnails;
end;

procedure Drain(View: TViewAccess);
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 15000;
  repeat
    Application.ProcessMessages;
    if not View.IsLoadingFileList and not View.Busy then Break;
    Sleep(2);
  until GetTickCount64 > Deadline;
  Check(not View.IsLoadingFileList, 'Async listing settles');
end;

procedure Render(Grid: TMediaCollectionGrid; const Path: String);
var Bitmap: TBitmap; SavedHandle: HDC; C, R: Integer; Cell: TRect;
begin
  Bitmap := TBitmap.Create;
  try
    Bitmap.SetSize(Grid.ClientWidth, Grid.ClientHeight);
    Bitmap.Canvas.Brush.Color := RGBToColor(24, 24, 24);
    Bitmap.Canvas.FillRect(Rect(0, 0, Bitmap.Width, Bitmap.Height));
    SavedHandle := Grid.Canvas.Handle;
    Grid.Canvas.Handle := Bitmap.Canvas.Handle;
    try
      for R := 0 to Min(3, Grid.RowCount - 1) do
        for C := 0 to Grid.ColCount - 1 do
        begin
          Cell := Rect(C * Grid.ColWidths[C], R * Grid.DefaultRowHeight,
            (C + 1) * Grid.ColWidths[C], (R + 1) * Grid.DefaultRowHeight);
          Grid.DrawCell(C, R, Cell, []);
        end;
    finally Grid.Canvas.Handle := SavedHandle; end;
    Bitmap.SaveToFile(Path);
  finally Bitmap.Free; end;
end;

procedure RunMediaCollectionTest;
const ViewportWidths: array[0..4] of Integer = (1250, 1500, 1580, 1800, 2000);
var
  Fixture, Path: String;
  FixtureBitmap: TBitmap;
  I, OriginalWidth, CountBefore, ActiveBefore, PPI, ViewportWidth: Integer;
  OldThumb: TSize;
  View, CopyView: TViewAccess;
  Grid: TMediaCollectionGrid;
  ImageRect, NameRect, Cell: TRect;
  Style: TMediaCollectionStyle;
  Ini: TMemIniFile;
  Saved: TXmlConfig;
  Node: TXmlNode;
  Files: TFiles;
  Started: QWord;
  Bounds1, Bounds2: TRect;
  Restored: TMediaCollectionView;
begin
  Path := gpCfgDir + MediaCollectionStyleFile;
  WriteDefaultMediaCollectionStyle(Path);
  Ini := TMemIniFile.Create(Path);
  try
    Ini.WriteInteger('Cache', 'MaximumMiB', 48);
    Ini.UpdateFile;
  finally Ini.Free; end;
  Style := LoadMediaCollectionStyle(Path);
  Check((Style.ThumbnailWidth = 300) and (Style.RowGap = 28) and
    (Style.FontSize = 9), 'Default reference-style geometry');
  gpThumbCacheDir := gpCfgDir + 'thumbnail-cache';
  Fixture := gpCfgDir + 'collection fixture' + DirectorySeparator;
  ForceDirectories(Fixture);
  for I := 0 to 199 do
  begin
    FixtureBitmap := Landscape(Format('Media %.3d.fantaztest', [I]), Size(640, 360));
    try FixtureBitmap.SaveToFile(Fixture + Format('Media %.3d.bmp', [I]));
    finally FixtureBitmap.Free; end;
  end;
  // Generated landscapes exercise the normal thumbnail providers without
  // opening private media. Only the visible range should receive previews.
  ProviderCalls := 0;
  OldThumb := gThumbSize;
  Check(ChooseFileSource(frmMain.FrameLeft, Fixture), 'Open the fixture');
  frmMain.Commands.cm_MediaCollectionView([]);
  Check(frmMain.ActiveFrame is TMediaCollectionView, 'Show command selects the new view');
  Check(frmMain.actMediaCollectionView.Checked, 'Show menu reflects media collection');
  View := TViewAccess(frmMain.ActiveFrame);
  Grid := View.Grid;
  Grid.Align := alNone;
  PPI := Grid.Font.PixelsPerInch;
  Grid.SetBounds(0, 0, MulDiv(1580, PPI, 96), MulDiv(920, PPI, 96));
  Drain(View);
  WriteLn('Grid width=', Grid.Width, ' client=', Grid.ClientWidth, ' cell=',Grid.DefaultColWidth, ' columns=',Grid.ColCount,' ppi=',Grid.Font.PixelsPerInch);
  Check(Grid.ColCount = 5, 'Reference layout fits five 300px cards at this width');
  Cell := Grid.CellRect(0, 0);
  ImageRect := Grid.ThumbnailRect(Cell);
  NameRect := Grid.CaptionRect(Cell);
  Check((ImageRect.Width = MulDiv(300, PPI, 96)) and (Abs(ImageRect.Height * 16 - ImageRect.Width * 9) <= 8), 'Landscape boxes are 16:9');
  Check(NameRect.Top - ImageRect.Bottom = MulDiv(14, PPI, 96), 'Compact caption spacing');
  Check(Grid.DefaultRowHeight - NameRect.Bottom + Cell.Top = MulDiv(28, PPI, 96), 'Compact space between rows');
  Check((Grid.Font.Size = 9) and (Grid.Font.Style = []) and
    (Grid.Font.Name = Style.FontName), 'Small regular sans-serif captions');
  WriteLn('Previews=', View.PreviewCount, ' bytes=', View.CachedBitmapBytes, ' files=', View.DisplayFiles.Count);
  Check(View.PreviewCount > 0, 'Preview worker loads actual visible fixture thumbnails');
  Check(View.PreviewCount < 80, 'Preview generation is limited to the visible range');
  CountBefore := View.PreviewCount;
  // A wider pane may add columns, but must not stretch gaps between the cards.
  for ViewportWidth in ViewportWidths do
  begin
    Grid.Width := MulDiv(ViewportWidth, PPI, 96);
    ImageRect := Grid.ThumbnailRect(Grid.CellRect(0, 0));
    Bounds1 := Grid.ThumbnailRect(Grid.CellRect(1, 0));
    Bounds2 := Grid.ThumbnailRect(Grid.CellRect(Grid.ColCount - 1, 0));
    Check(Bounds1.Left - ImageRect.Right = MulDiv(10, PPI, 96), 'Horizontal gap stays 10 logical pixels across viewport widths');
    Check((ImageRect.Width = MulDiv(300, PPI, 96)) and
      (Bounds2.Width = ImageRect.Width), 'First and last cards retain their requested width');
    Check(Grid.ColWidths[0] = Grid.ColWidths[Grid.ColCount - 1], 'Last column does not absorb unused viewport space');
    Check(not TGridAccess(Grid).MouseOnGrid(Grid.ClientWidth - 1, ImageRect.Top + 2), 'Unused right gutter is empty background');
  end;
  Check(View.PreviewCount = CountBefore, 'Resizing geometry does not synchronously decode thumbnails');
  Grid.Width := MulDiv(1580, PPI, 96);
  Render(Grid, ExtractFilePath(ParamStr(0)) + 'media-collection.bmp');

  Bounds1 := Grid.ItemRect(Grid.CellRect(1, 0));
  Bounds2 := Grid.ItemRect(Grid.CellRect(2, 0));
  TGridAccess(Grid).MouseDown(mbLeft, [], Bounds1.Left - 2, Grid.DefaultRowHeight - 3);
  TGridAccess(Grid).MouseMove([ssLeft], Bounds2.Right - 2, Bounds2.Top + 4);
  TGridAccess(Grid).MouseUp(mbLeft, [], Bounds2.Right - 2, Bounds2.Top + 4);
  Files := View.CloneSelectedFiles;
  try Check(Files.Count = 2, 'Box selection starts in the row gap and selects two cards');
  finally Files.Free; end;

  View.SelectFile(Fixture + 'Media 003.bmp');
  Files := View.CloneSelectedFiles;
  try Check((Files.Count = 1) and (Files[0].Name = 'Media 003.bmp'), 'Selection uses the normal file model');
  finally Files.Free; end;
  ActiveBefore := 0;
  for I := 0 to View.DisplayFiles.Count - 1 do
    if View.DisplayFiles[I].Selected then ActiveBefore := I;
  OriginalWidth := View.ItemWidth;
  CountBefore := View.PreviewCount;
  Started := GetTickCount64;
  View.Wheel(120, [ssCtrl]);
  Check(View.ItemWidth = OriginalWidth + Style.ZoomStep, 'Ctrl+wheel up enlarges items');
  View.Wheel(-120, [ssCtrl]);
  Check(View.ItemWidth = OriginalWidth, 'Ctrl+wheel down shrinks items');
  Check(View.PreviewCount = CountBefore, 'Zoom reuses decoded thumbnails immediately');
  Check(View.DisplayFiles[ActiveBefore].Selected, 'Zoom preserves the selected file');
  Check((gThumbSize.cx = OldThumb.cx) and (gThumbSize.cy = OldThumb.cy), 'Collection zoom leaves ordinary thumbnail settings independent');
  Check(GetTickCount64 - Started < 300, 'Cached layout zoom stays responsive');
  WriteLn('Cached collection zoom up/down: ', GetTickCount64 - Started, ' ms');
  View.Wheel(60, [ssCtrl]);
  Check(View.ItemWidth = OriginalWidth, 'High-resolution wheel preserves partial steps');
  View.Wheel(60, [ssCtrl]);
  Check(View.ItemWidth = OriginalWidth + Style.ZoomStep, 'High-resolution wheel accumulates one notch');
  View.Zoom(-1000);
  Check(View.ItemWidth = Style.MinimumWidth, 'Zoom clamps at minimum');
  View.Zoom(1000);
  Check(View.ItemWidth = Style.MaximumWidth, 'Zoom clamps at maximum');
  Grid.Width := 80;
  Check((Grid.ColCount = 1) and (Grid.RowCount > 0), 'Very narrow panes keep a valid one-column grid');
  ImageRect := Grid.ThumbnailRect(Grid.CellRect(0, 0));
  Check(ImageRect.Width <= 80, 'Narrow panes contain the thumbnail');
  Grid.SetBounds(0, 0, MulDiv(1580, PPI, 96), MulDiv(920, PPI, 96));
  View.Zoom(-1000);
  View.Zoom(4);
  Drain(View);
  // Scroll repeatedly through the fixture; evict offscreen previews and reuse
  // bitmap slots instead of accumulating a bitmap for every directory entry.
  Ini := TMemIniFile.Create(Path);
  try
    Ini.WriteInteger('Cache', 'MaximumMiB', 8);
    Ini.UpdateFile;
  finally Ini.Free; end;
  View.ReloadStyle;
  for I := 2 to 7 do
  begin
    Grid.TopRow := Min(Grid.RowCount - 1, I * 3);
    Drain(View);
    View.Trim;
  end;
  Check(View.CachedBitmapBytes <= Int64(8) * 1024 * 1024 +
    Int64(Grid.ColCount * (Grid.VisibleRowCount + 2)) * 640 * 360 * 4,
    'Cache stays within budget plus the visible page');

  Saved := TXmlConfig.Create(gpCfgDir + 'media-view-test.xml');
  try
    Node := Saved.FindNode(Saved.RootNode, 'FileView', True);
    View.SaveConfiguration(Saved, Node, False);
    Check(Saved.GetAttr(Node, 'Type', '') = 'media-collection', 'Tabs persist the distinct view type');
    Check(Saved.GetValue(Node, 'MediaCollection/ItemWidth', 0) = View.ItemWidth, 'Tabs persist zoom');
    Restored := TMediaCollectionView.Create(frmMain.LeftTabs.ActivePage, Saved, Node);
    try
      Check(Restored.ItemWidth = View.ItemWidth, 'Restored tabs load collection zoom');
    finally Restored.Free; end;
  finally Saved.Free; end;
  CopyView := TViewAccess(View.Clone(frmMain.LeftTabs.ActivePage));
  try Check(CopyView.ItemWidth = View.ItemWidth, 'Cloning retains collection zoom');
  finally CopyView.Free; end;
  Ini := TMemIniFile.Create(Path);
  try
    Ini.WriteInteger('Layout', 'RowGap', 48);
    Ini.WriteString('Colors', 'Background', '#202830');
    Ini.UpdateFile;
  finally Ini.Free; end;
  View.ReloadStyle;
  Check((View.Style.RowGap = 48) and (View.Style.Background = RGBToColor(32, 40, 48)), 'Readable INI edits reload without restarting');
  Ini := TMemIniFile.Create(Path);
  try
    Ini.WriteInteger('Layout', 'MinimumWidth', -40);
    Ini.WriteInteger('Layout', 'MaximumWidth', 0);
    Ini.WriteInteger('Font', 'Size', 900);
    Ini.WriteString('Colors', 'Background', '#invalid');
    Ini.UpdateFile;
  finally Ini.Free; end;
  Style := LoadMediaCollectionStyle(Path);
  Check((Style.MinimumWidth = 96) and (Style.MaximumWidth = 96) and (Style.FontSize = 18),
    'Malformed sizes clamp to usable ranges');
  Check(Style.Background = DefaultMediaCollectionStyle.Background, 'Invalid colors keep the default');
  WriteLn('Media collection layout, zoom, preview, cache and persistence checks passed.');
end;

end.
