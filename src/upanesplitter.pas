unit uPaneSplitter;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Controls, ExtCtrls, Types, Forms, LMessages;

type
  TSplitterPositionHint = procedure(Sender: TObject; Position: Integer; var Text: String) of object;
  { Keep LCL sizing/constraints and deferred layout, but use the coordinates
    delivered with mouse events instead of a separate native cursor query. }
  TPaneSplitter = class(TSplitter)
  private
    FDragging, FHover: Boolean;
    FStartMouse: TPoint;
    FStartPosition: Integer;
    FHintWindow: THintWindow;
    FOnPositionHint: TSplitterPositionHint;
    function GetThickness: Integer;
    procedure HidePositionHint;
    procedure CancelMode(var Message: TLMessage); message LM_CANCELMODE;
  protected
    procedure Loaded; override;
    procedure SetAlign(Value: TAlign); override;
    function CheckOffset(var NewOffset: Integer): Boolean; override;
    procedure DblClick; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure CancelDrag;
    property Thickness: Integer read GetThickness;
    property Dragging: Boolean read FDragging;
  published
    property OnDblClick;
    property OnPositionHint: TSplitterPositionHint read FOnPositionHint write FOnPositionHint;
  end;

implementation

uses Graphics, LCLType;

constructor TPaneSplitter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := MulDiv(8, Screen.PixelsPerInch, 96);
  ResizeStyle := rsLine;
  AutoSnap := False;
  Cursor := crHSplit;
  Hint := 'Drag to resize panes';
  ShowHint := True;
end;

destructor TPaneSplitter.Destroy;
begin
  CancelDrag;
  inherited Destroy;
end;

function TPaneSplitter.GetThickness: Integer;
begin
  Result := MulDiv(8, Font.PixelsPerInch, 96);
end;

procedure TPaneSplitter.Loaded;
begin
  inherited Loaded;
  if ResizeAnchor in [akLeft, akRight] then Width := Thickness
  else Height := Thickness;
end;

procedure TPaneSplitter.SetAlign(Value: TAlign);
begin
  inherited SetAlign(Value);
  if not (csLoading in ComponentState) then
    if ResizeAnchor in [akLeft, akRight] then Width := Thickness
    else Height := Thickness;
end;

procedure TPaneSplitter.HidePositionHint;
begin
  FreeAndNil(FHintWindow);
end;

procedure TPaneSplitter.CancelDrag;
var Start: TPoint; Moved: TNotifyEvent;
begin
  if FDragging then
  begin
    FDragging := False;
    Start := FStartMouse;
    if ResizeAnchor in [akLeft, akRight] then Inc(Start.X, GetSplitterPosition - FStartPosition)
    else Inc(Start.Y, GetSplitterPosition - FStartPosition);
    Moved := OnMoved;
    OnMoved := nil;
    try StopSplitterMove(Start); finally OnMoved := Moved; end;
    MouseCapture := False;
  end;
  HidePositionHint;
end;

procedure TPaneSplitter.CancelMode(var Message: TLMessage);
begin
  CancelDrag;
end;

procedure TPaneSplitter.DblClick;
begin
  CancelDrag;
  inherited DblClick;
end;

function TPaneSplitter.CheckOffset(var NewOffset: Integer): Boolean;
var HintText: String; R: TRect; P: TPoint;
begin
  Result := inherited CheckOffset(NewOffset);
  if Result and FDragging and Assigned(FOnPositionHint) then
  begin
    HintText := '';
    FOnPositionHint(Self, GetSplitterPosition + NewOffset, HintText);
    if HintText = '' then Exit;
    if not Assigned(FHintWindow) then
    begin
      FHintWindow := THintWindow.Create(Self);
      FHintWindow.Color := Application.HintColor;
    end;
    R := FHintWindow.CalcHintRect(200, HintText, nil);
    P := Mouse.CursorPos;
    OffsetRect(R, P.X + Thickness, P.Y + Thickness);
    FHintWindow.ActivateHint(R, HintText);
  end;
end;

procedure TPaneSplitter.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or not Assigned(ResizeControl) then Exit;
  CancelDrag;
  FStartMouse := ClientToScreen(Point(X, Y));
  FStartPosition := GetSplitterPosition;
  FDragging := True;
  MouseCapture := True;
  StartSplitterMove(FStartMouse);
end;

procedure TPaneSplitter.MouseMove(Shift: TShiftState; X, Y: Integer);
var P: TPoint; Offset: Integer;
begin
  if FDragging and (ssLeft in Shift) then
  begin
    P := ClientToScreen(Point(X, Y));
    if ResizeAnchor in [akLeft, akRight] then Offset := P.X - FStartMouse.X
    else Offset := P.Y - FStartMouse.Y;
    MoveSplitter(Offset - (GetSplitterPosition - FStartPosition));
  end;
end;

procedure TPaneSplitter.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or not FDragging then Exit;
  FDragging := False;
  try
    StopSplitterMove(ClientToScreen(Point(X, Y)));
  finally
    MouseCapture := False;
    HidePositionHint;
  end;
end;

procedure TPaneSplitter.MouseEnter;
begin
  inherited MouseEnter;
  FHover := True;
  Invalidate;
end;

procedure TPaneSplitter.MouseLeave;
begin
  inherited MouseLeave;
  FHover := False;
  Invalidate;
end;

procedure TPaneSplitter.Paint;
var X, Y, N, Dot, Step: Integer;
begin
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  X := Width div 2;
  Y := Height div 2;
  if FHover then Canvas.Pen.Color := clHighlight
  else Canvas.Pen.Color := clBtnShadow;
  if ResizeAnchor in [akLeft, akRight] then Canvas.Line(X, 0, X, Height)
  else Canvas.Line(0, Y, Width, Y);
  Canvas.Brush.Color := Canvas.Pen.Color;
  Dot := MulDiv(2, Font.PixelsPerInch, 96);
  Step := MulDiv(6, Font.PixelsPerInch, 96);
  for N := -1 to 1 do
    if ResizeAnchor in [akLeft, akRight] then
      Canvas.FillRect(Rect(X - Dot div 2, Y + N * Step, X + Dot, Y + N * Step + Dot))
    else
      Canvas.FillRect(Rect(X + N * Step, Y - Dot div 2, X + N * Step + Dot, Y + Dot));
end;

initialization
  RegisterClass(TPaneSplitter);
end.
