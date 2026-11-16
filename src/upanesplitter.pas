unit uPaneSplitter;

{$mode objfpc}{$H+}

interface

uses Classes, Controls, ExtCtrls, Types;

type
  { Keep LCL sizing/constraints and deferred layout, but use the coordinates
    delivered with mouse events instead of a separate native cursor query. }
  TPaneSplitter = class(TSplitter)
  private
    FDragging, FHover: Boolean;
    FStartMouse: TPoint;
    FStartLeft: Integer;
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

implementation

uses Forms, Graphics, LCLType;

constructor TPaneSplitter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := MulDiv(8, Screen.PixelsPerInch, 96);
  ResizeStyle := rsLine;
  AutoSnap := False;
  Cursor := crHSplit;
  Hint := 'Drag to resize preview';
  ShowHint := True;
end;

procedure TPaneSplitter.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or not Assigned(ResizeControl) then Exit;
  FStartMouse := ClientToScreen(Point(X, Y));
  FStartLeft := Left;
  FDragging := True;
  MouseCapture := True;
  StartSplitterMove(FStartMouse);
end;

procedure TPaneSplitter.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  if FDragging and (ssLeft in Shift) then
    MoveSplitter(ClientToScreen(Point(X, Y)).X - FStartMouse.X - (Left - FStartLeft));
end;

procedure TPaneSplitter.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button <> mbLeft) or not FDragging then Exit;
  FDragging := False;
  try
    StopSplitterMove(ClientToScreen(Point(X, Y)));
  finally
    MouseCapture := False;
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
var X, Y, N: Integer;
begin
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  X := Width div 2;
  Y := Height div 2;
  if FHover then Canvas.Pen.Color := clHighlight
  else Canvas.Pen.Color := clBtnShadow;
  Canvas.Line(X, 0, X, Height);
  Canvas.Brush.Color := Canvas.Pen.Color;
  for N := -1 to 1 do
    Canvas.FillRect(Rect(X - 1, Y + N * 6, X + 2, Y + N * 6 + 3));
end;

end.
