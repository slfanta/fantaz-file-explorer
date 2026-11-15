unit uFileViewBaseGrid;

{$mode ObjFPC}{$H+}

interface

uses
  Classes, SysUtils, LCLType, Controls, ExtCtrls, Graphics,
  uFileSource, uFileView, uFileViewWithMainCtrl,
  uSmoothScrollingGrid;

type

  { TFileViewBaseGrid }

  TFileViewBaseGrid = class( TSmoothScrollingGrid )
  private
    FBoxStart, FBoxEnd: TPoint;
    FBoxOriginal: array of Boolean;
    FBoxAdd, FBoxToggle: Boolean;
    FBoxPath: String;
    FBoxTimer: TTimer;
    procedure UpdateBoxSelection(X, Y: Integer);
    procedure BoxScrollTimer(Sender: TObject);
    function BoxOrigin: TPoint;
  protected
    FBoxSelecting: Boolean;
    function StartBoxSelection(Button: TMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
    function EndBoxSelection(Button: TMouseButton; X, Y: Integer): Boolean;
    procedure FinishBoxSelection(Restore: Boolean);
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DoExit; override;
    procedure Paint; override;
  protected
    _onDrawCell: TFileViewOnDrawCell;
    property OnDrawCell: TFileViewOnDrawCell read _onDrawCell write _onDrawCell;
  protected
    procedure doCellEnhancedDraw( var params: TFileSourceUIParams );
    function doCellClick( const Shift: TShiftState; const X, Y: Integer ): Boolean;
  protected
    function getFileView: TFileView; virtual; abstract;
    function isMultiColumns: Boolean; virtual;
    function MouseOnGrid(X, Y: LongInt): Boolean; virtual;
    procedure MouseToCellWithoutOutbound(X, Y: Integer; out ACol, ARow: Longint);
    function ConvertToDecorationRect(const drawingRect: TRect): TRect; virtual;
    function CellToIndex(ACol, ARow: Integer): Integer; virtual; abstract;
  public
    function calcTextHeight: Integer; inline;
    function IntfUTF8KeyPress(var UTF8Key: TUTF8Char;
                              RepeatCount: Integer; SystemKey: Boolean): Boolean; override;
  end;

implementation

uses Math, LMessages, Types;

type
  TBoxFileView = class(TFileViewWithMainCtrl);

function TFileViewBaseGrid.BoxOrigin: TPoint;
var
  R: TRect;
begin
  Result := Classes.Point(0, 0);
  if getFileView.DisplayFiles.Count > 0 then
  begin
    R := TBoxFileView(getFileView).GetFileRect(0);
    Result := Classes.Point(R.Left, R.Top);
  end;
end;

function TFileViewBaseGrid.StartBoxSelection(Button: TMouseButton; Shift: TShiftState; X, Y: Integer): Boolean;
var
  I: Integer;
  Origin: TPoint;
  View: TBoxFileView;
begin
  Result := False;
  View := TBoxFileView(getFileView);
  if (Button <> mbLeft) or View.IsLoadingFileList or
     (Y < GCache.FixedHeight) or MouseOnGrid(X, Y) then Exit;
  View.SetFocus;
  View.FExplicitSelection := True;
  View.FMainControlMouseDown := False;
  View.FStartDrag := False;
  View.tmRenameFile.Enabled := False;
  View.FRenameFileIndex := -1;
  FBoxSelecting := True;
  Origin := BoxOrigin;
  FBoxStart := Classes.Point(X - Origin.X, Y - Origin.Y);
  FBoxEnd := FBoxStart;
  FBoxPath := View.CurrentAddress + View.CurrentPath;
  FBoxAdd := ssShift in Shift;
  FBoxToggle := ssCtrl in Shift;
  SetLength(FBoxOriginal, View.DisplayFiles.Count);
  for I := 0 to High(FBoxOriginal) do FBoxOriginal[I] := View.DisplayFiles[I].Selected;
  if FBoxTimer = nil then
  begin
    FBoxTimer := TTimer.Create(Self);
    FBoxTimer.Interval := 80;
    FBoxTimer.OnTimer := @BoxScrollTimer;
  end;
  SetCaptureControl(Self);
  UpdateBoxSelection(X, Y);
  FBoxTimer.Enabled := True;
  Result := True;
end;

procedure TFileViewBaseGrid.UpdateBoxSelection(X, Y: Integer);
var
  I, J: Integer;
  Box, ItemRect, Intersection: TRect;
  Origin: TPoint;
  Hit, Selected: Boolean;
  View: TBoxFileView;
begin
  View := TBoxFileView(getFileView);
  if (Length(FBoxOriginal) <> View.DisplayFiles.Count) or View.IsLoadingFileList or
     (FBoxPath <> View.CurrentAddress + View.CurrentPath) then
  begin
    FinishBoxSelection(False);
    Exit;
  end;
  Origin := BoxOrigin;
  FBoxEnd := Classes.Point(EnsureRange(X, 0, ClientWidth) - Origin.X,
    EnsureRange(Y, GCache.FixedHeight, ClientHeight) - Origin.Y);
  Box := Rect(Min(FBoxStart.X, FBoxEnd.X) + Origin.X, Min(FBoxStart.Y, FBoxEnd.Y) + Origin.Y,
              Max(FBoxStart.X, FBoxEnd.X) + Origin.X + 1, Max(FBoxStart.Y, FBoxEnd.Y) + Origin.Y + 1);
  View.BeginUpdate;
  try
    for I := 0 to High(FBoxOriginal) do
    begin
      ItemRect := View.GetFileRect(I);
      if isMultiColumns then
      begin
        ItemRect.Right := ItemRect.Left;
        for J := 0 to ColCount - 1 do Inc(ItemRect.Right, ColWidths[J]);
      end;
      Hit := IntersectRect(Intersection, Box, ItemRect);
      if FBoxToggle then Selected := FBoxOriginal[I] xor Hit
      else Selected := Hit or (FBoxAdd and FBoxOriginal[I]);
      View.MarkFile(View.DisplayFiles[I], Selected, False);
    end;
    View.Notify([fvnSelectionChanged]);
  finally
    View.EndUpdate;
  end;
  Invalidate;
end;

procedure TFileViewBaseGrid.FinishBoxSelection(Restore: Boolean);
var
  I: Integer;
  View: TBoxFileView;
begin
  FBoxSelecting := False;
  if Assigned(FBoxTimer) then FBoxTimer.Enabled := False;
  View := TBoxFileView(getFileView);
  if Restore and (Length(FBoxOriginal) = View.DisplayFiles.Count) then
  begin
    for I := 0 to High(FBoxOriginal) do View.MarkFile(View.DisplayFiles[I], FBoxOriginal[I], False);
    View.Notify([fvnSelectionChanged]);
  end;
  SetLength(FBoxOriginal, 0);
  if GetCaptureControl = Self then SetCaptureControl(nil);
  Invalidate;
end;

function TFileViewBaseGrid.EndBoxSelection(Button: TMouseButton; X, Y: Integer): Boolean;
begin
  Result := FBoxSelecting and (Button = mbLeft);
  if Result then
  begin
    UpdateBoxSelection(X, Y);
    FinishBoxSelection(False);
  end;
end;

procedure TFileViewBaseGrid.BoxScrollTimer(Sender: TObject);
var
  P: TPoint;
begin
  if not FBoxSelecting then Exit;
  if GetCaptureControl <> Self then
  begin
    FinishBoxSelection(False);
    Exit;
  end;
  P := ScreenToClient(Mouse.CursorPos);
  if P.Y < GCache.FixedHeight then Perform(LM_VSCROLL, SB_LINEUP, 0)
  else if P.Y > ClientHeight - 16 then Perform(LM_VSCROLL, SB_LINEDOWN, 0);
  if P.X < 0 then Perform(LM_HSCROLL, SB_LINELEFT, 0)
  else if P.X > ClientWidth - 16 then Perform(LM_HSCROLL, SB_LINERIGHT, 0);
  UpdateBoxSelection(P.X, P.Y);
end;

procedure TFileViewBaseGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  if FBoxSelecting then UpdateBoxSelection(X, Y)
  else inherited MouseMove(Shift, X, Y);
end;

procedure TFileViewBaseGrid.KeyDown(var Key: Word; Shift: TShiftState);
var
  View: TBoxFileView;
  SavedKey: Word;
begin
  if FBoxSelecting and (Key = VK_ESCAPE) then
  begin
    FinishBoxSelection(True);
    Key := 0;
  end
  else begin
    SavedKey := Key;
    View := TBoxFileView(getFileView);
    if (Shift * [ssShift, ssCtrl, ssAlt] = []) and
       (SavedKey in [VK_UP, VK_DOWN, VK_LEFT, VK_RIGHT, VK_HOME, VK_END, VK_PRIOR, VK_NEXT]) then
    begin
      inherited KeyDown(Key, Shift);
      View.FExplicitSelection := True;
      View.BeginUpdate;
      try
        View.MarkFiles(False);
        View.MarkFile(View.GetActiveDisplayFile, True, False);
        View.FExplorerAnchorIndex := View.GetActiveFileIndex;
        View.Notify([fvnSelectionChanged]);
      finally
        View.EndUpdate;
      end;
    end
    else inherited KeyDown(Key, Shift);
  end;
end;

procedure TFileViewBaseGrid.DoExit;
begin
  if FBoxSelecting then FinishBoxSelection(False);
  inherited DoExit;
end;

procedure TFileViewBaseGrid.Paint;
var
  Box: TRect;
  Origin: TPoint;
begin
  inherited Paint;
  if FBoxSelecting then
  begin
    Origin := BoxOrigin;
    Box := Rect(Max(0, Min(FBoxStart.X, FBoxEnd.X) + Origin.X),
      Max(GCache.FixedHeight, Min(FBoxStart.Y, FBoxEnd.Y) + Origin.Y),
      Min(ClientWidth, Max(FBoxStart.X, FBoxEnd.X) + Origin.X),
      Min(ClientHeight, Max(FBoxStart.Y, FBoxEnd.Y) + Origin.Y));
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Color := clHighlight;
    Canvas.Pen.Style := psDot;
    Canvas.Rectangle(Box);
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Style := bsSolid;
  end;
end;

{ TFileViewBaseGrid }

function TFileViewBaseGrid.doCellClick( const Shift: TShiftState; const X, Y: Integer ): Boolean;
var
  fileView: TFileView;
  handler: TFileSourceUIHandler;
  params: TFileSourceUIParams;
  index: Integer;
begin
  Result:= False;
  fileView:= self.getFileView;

  params:= Default( TFileSourceUIParams );
  params.sender:= fileView;
  params.fs:= fileView.FileSource;
  params.canvas := Canvas;
  params.multiColumns:= self.isMultiColumns;

  handler:= params.fs.GetUIHandler;
  if handler = nil then
    Exit;

  params.shift:= Shift;
  params.x:= X;
  params.y:= Y;
  self.MouseToCellWithoutOutbound( X, Y, params.col, params.row );
  index:= self.CellToIndex( params.col, params.row );
  if index < 0 then
    Exit;

  self.ColRowToOffset(True, True, params.col, params.drawingRect.Left, params.drawingRect.Right );
  self.ColRowToOffset(False, True, params.row, params.drawingRect.Top, params.drawingRect.Bottom );
  params.decorationRect:= self.ConvertToDecorationRect( params.drawingRect );

  params.displayFile:= fileView.DisplayFiles[index];
  Result:= handler.click( params );
end;

procedure TFileViewBaseGrid.doCellEnhancedDraw( var params: TFileSourceUIParams );

  procedure doFileSourceDrawCell( var params: TFileSourceUIParams );
  var
    handler: TFileSourceUIHandler;
  begin
    handler:= params.fs.GetUIHandler;
    if handler = nil then
      Exit;

    handler.draw( params );
  end;

  procedure doOnDrawCell( var params: TFileSourceUIParams );
  begin
    if Assigned(_onDrawCell) and not(CsDesigning in self.ComponentState) then
      _onDrawCell( params );
  end;

var
  fileView: TFileView;
begin
  fileView:= self.getFileView;
  params.sender:= fileView;
  params.fs:= fileView.FileSource;
  params.multiColumns:= self.isMultiColumns;
  params.decorationRect:= self.ConvertToDecorationRect( params.drawingRect );
  params.canvas := Canvas;
  doFileSourceDrawCell( params );
  doOnDrawCell( params );
end;

function TFileViewBaseGrid.MouseOnGrid(X, Y: LongInt): Boolean;
var
  bTemp: Boolean;
  iRow, iCol: LongInt;
begin
  bTemp:= AllowOutboundEvents;
  AllowOutboundEvents:= False;
  MouseToCell(X, Y, iCol, iRow);
  AllowOutboundEvents:= bTemp;
  Result:= not (CellToIndex(iCol, iRow) < 0);
end;

procedure TFileViewBaseGrid.MouseToCellWithoutOutbound(X, Y: Integer; out ACol,
  ARow: Longint);
var
  bTemp: Boolean;
begin
  bTemp:= AllowOutboundEvents;
  AllowOutboundEvents:= False;
  MouseToCell(X, Y, ACol, ARow);
  AllowOutboundEvents:= bTemp;
end;

function TFileViewBaseGrid.ConvertToDecorationRect(const drawingRect: TRect ): TRect;
begin
  Result:= drawingRect;
end;

function TFileViewBaseGrid.calcTextHeight: Integer;
begin
  Result:= self.Canvas.TextHeight('Wg');
end;

function TFileViewBaseGrid.IntfUTF8KeyPress(var UTF8Key: TUTF8Char;
  RepeatCount: Integer; SystemKey: Boolean): Boolean;
begin
  if SystemKey and Assigned(getFileView) then
  begin
    if getFileView.IntfUTF8KeyPress(UTF8Key, -1, SystemKey) then
      Exit(True);
  end;
  Result:= inherited IntfUTF8KeyPress(UTF8Key, RepeatCount, SystemKey);
end;

function TFileViewBaseGrid.isMultiColumns: Boolean;
begin
  Result:= False;
end;

end.

