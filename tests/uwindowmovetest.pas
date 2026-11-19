unit uWindowMoveTest;

{$mode objfpc}{$H+}

interface
procedure RunWindowMoveTest;
implementation

uses Classes, SysUtils, Forms, Controls, Windows, LMessages, fMain,
  uMainCommands, uFilePanelSelect, Types, Math, uFileViewNotebook, CommCtrl,
  uGlobs, DCXmlConfig;

type
  TProbe = class
    Control: TWinControl;
    Previous: TWndMethod;
    Moves, Sizes, Paints: Integer;
    Ticks: Int64;
    constructor Create(AControl: TWinControl);
    destructor Destroy; override;
    procedure Receive(var Message: TLMessage);
  end;

var
  Probes: TList;
  NativeCount: array[0..1023] of Integer;
  NativeTicks: array[0..1023] of Int64;
  NativeSteps: Integer;

procedure MoveLoopTick(Window: HWND; Msg: UINT; Id: UINT_PTR; Time: DWORD); stdcall;
begin
  Inc(NativeSteps);
  if NativeSteps <= 40 then
    PostMessage(Window, WM_KEYDOWN, VK_RIGHT, 0)
  else
  begin
    KillTimer(Window, Id);
    PostMessage(Window, WM_KEYDOWN, VK_RETURN, 0);
  end;
end;

function NativeProbe(Window: HWND; Msg: UINT; WParam: Windows.WPARAM;
  LParam: Windows.LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT; stdcall;
var Started, Finished: Int64;
begin
  QueryPerformanceCounter(Started);
  Result := DefSubclassProc(Window, Msg, WParam, LParam);
  QueryPerformanceCounter(Finished);
  if Msg <= High(NativeCount) then
  begin
    Inc(NativeCount[Msg]);
    Inc(NativeTicks[Msg], Finished - Started);
  end;
end;

constructor TProbe.Create(AControl: TWinControl);
begin
  Control := AControl;
  Previous := Control.WindowProc;
  Control.WindowProc := @Receive;
end;

destructor TProbe.Destroy;
begin
  Control.WindowProc := Previous;
  inherited Destroy;
end;

procedure TProbe.Receive(var Message: TLMessage);
var Started, Finished: Int64;
begin
  case Message.Msg of
    LM_MOVE: Inc(Moves);
    LM_SIZE: Inc(Sizes);
    LM_PAINT: Inc(Paints);
  end;
  QueryPerformanceCounter(Started);
  Previous(Message);
  QueryPerformanceCounter(Finished);
  Inc(Ticks, Finished - Started);
end;

procedure Observe(Control: TWinControl);
var I: Integer;
begin
  Probes.Add(TProbe.Create(Control));
  for I := 0 to Control.ControlCount - 1 do
    if Control.Controls[I] is TWinControl then Observe(TWinControl(Control.Controls[I]));
end;

function CompareProbes(A, B: Pointer): Integer;
begin
  if TProbe(A).Ticks > TProbe(B).Ticks then Result := -1
  else if TProbe(A).Ticks < TProbe(B).Ticks then Result := 1 else Result := 0;
end;

procedure Check(Value: Boolean; const Why: String);
begin
  if not Value then raise Exception.Create(Why);
end;

procedure RunWindowMoveTest;
var
  I, N, TotalSizes, TotalPaints: Integer;
  Started, Finished, Frequency, Total, Maximum, NativeTotal, NativeFinished: Int64;
  Bounds, AnchorBounds: TRect;
  Probe, AnchorProbe: TProbe;
  Empty: TForm;
begin
  frmMain.WindowState := wsNormal;
  frmMain.SetBounds(120, 120, 1300, 800);
  for I := 1 to 40 do begin Application.ProcessMessages; Sleep(5); end;
  QueryPerformanceFrequency(Frequency);
  Empty := TForm.Create(nil);
  try
    Empty.SetBounds(120, 120, 1300, 800);
    Empty.Show;
    Application.ProcessMessages;
    Total := 0;
    for I := 0 to 119 do
    begin
      QueryPerformanceCounter(Started);
      SetWindowPos(Empty.Handle, 0, 120 + (I mod 30) * 2, 120 + (I mod 10),
        0, 0, SWP_NOSIZE or SWP_NOACTIVATE or SWP_NOZORDER);
      Application.ProcessMessages;
      QueryPerformanceCounter(Finished);
      Inc(Total, Finished - Started);
    end;
    WriteLn('Empty form movement average=', Total * 1000.0 / Frequency / 120:0:3, ' ms');
  finally Empty.Free; end;
  Application.ProcessMessages;
  Probes := TList.Create;
  try
    Observe(frmMain);
    AnchorProbe := TProbe.Create(Application.MainForm);
    Probes.Add(AnchorProbe);
    Bounds := frmMain.BoundsRect;
    AnchorBounds := Application.MainForm.BoundsRect;
    QueryPerformanceFrequency(Frequency);
    Total := 0; Maximum := 0; NativeTotal := 0;
    SetWindowSubclass(frmMain.Handle, @NativeProbe, 2, 0);
    SendMessage(frmMain.Handle, WM_ENTERSIZEMOVE, 0, 0);
    for I := 0 to 119 do
    begin
      QueryPerformanceCounter(Started);
      SetWindowPos(frmMain.Handle, 0, Bounds.Left + (I mod 30) * 2,
        Bounds.Top + (I mod 10), 0, 0, SWP_NOSIZE or SWP_NOACTIVATE or SWP_NOZORDER);
      QueryPerformanceCounter(NativeFinished);
      Inc(NativeTotal, NativeFinished - Started);
      Application.ProcessMessages;
      QueryPerformanceCounter(Finished);
      Inc(Total, Finished - Started);
      Maximum := Max(Maximum, Finished - Started);
      Check(Application.MainForm.BoundsRect = AnchorBounds, 'Hidden dialog anchor stays stationary throughout a drag');
    end;
    Check(AnchorProbe.Moves = 0, 'No hidden-window move notifications while dragging');
    SendMessage(frmMain.Handle, WM_EXITSIZEMOVE, 0, 0);
    Application.ProcessMessages;
    Check(AnchorProbe.Moves = 1, 'Exactly one hidden-window synchronization after drag release');
    Check(Application.MainForm.BoundsRect = frmMain.BoundsRect, 'Dialog anchor receives the final bounds');
    frmMain.SaveWindowState;
    Check((gConfig.GetValue(gConfig.RootNode, 'MainWindow/Position/Left', -999) = frmMain.Left) and
      (gConfig.GetValue(gConfig.RootNode, 'MainWindow/Position/Top', -999) = frmMain.Top), 'Final position persists');
    RemoveWindowSubclass(frmMain.Handle, @NativeProbe, 2);
    WriteLn('120 title-bar-sized position updates: average=', Total * 1000.0 / Frequency / 120:0:3,
      ' ms; max=', Maximum * 1000.0 / Frequency:0:3, ' ms');
    WriteLn('Native SetWindowPos=', NativeTotal * 1000.0 / Frequency:0:3,
      ' ms; message pump=', (Total - NativeTotal) * 1000.0 / Frequency:0:3, ' ms');
    Probes.Sort(@CompareProbes);
    TotalSizes := 0; TotalPaints := 0;
    for N := 0 to Probes.Count - 1 do
    begin
      Probe := TProbe(Probes[N]);
      Inc(TotalSizes, Probe.Sizes); Inc(TotalPaints, Probe.Paints);
      if (N < 18) or (Probe.Moves > 10) then
        WriteLn(Probe.Control.Name, ': ', Probe.Control.ClassName, ' moves=', Probe.Moves,
          ' sizes=', Probe.Sizes, ' paints=', Probe.Paints,
          ' handlers=', Probe.Ticks * 1000.0 / Frequency:0:3, ' ms');
    end;
    WriteLn('Pure-move totals: size messages=', TotalSizes, '; paint messages=', TotalPaints);
    Check(TotalSizes = 0, 'Pure movement never resizes the panes');
    Check(TotalPaints = 0, 'Pure movement reuses client contents without repainting file views');
    for I := 0 to High(NativeCount) do
      if NativeTicks[I] > Frequency div 1000 then
        WriteLn('Native message ', I, ': count=', NativeCount[I], '; ', NativeTicks[I] * 1000.0 / Frequency:0:3, ' ms');
    Check((frmMain.Width = Bounds.Width) and (frmMain.Height = Bounds.Height), 'Moving retains window dimensions');
    // Exercise the real Windows modal move loop without touching the cursor.
    FillChar(NativeCount, SizeOf(NativeCount), 0);
    FillChar(NativeTicks, SizeOf(NativeTicks), 0);
    NativeSteps := 0;
    N := AnchorProbe.Moves;
    SetWindowSubclass(frmMain.Handle, @NativeProbe, 2, 0);
    SetTimer(frmMain.Handle, 29, 16, @MoveLoopTick);
    SendMessage(frmMain.Handle, WM_SYSCOMMAND, SC_MOVE, 0);
    KillTimer(frmMain.Handle, 29);
    Application.ProcessMessages;
    RemoveWindowSubclass(frmMain.Handle, @NativeProbe, 2);
    WriteLn('Real Windows move-loop steps=', NativeSteps);
    Check((NativeSteps >= 40) and (NativeCount[WM_ENTERSIZEMOVE] = 1) and
      (NativeCount[WM_EXITSIZEMOVE] = 1), 'Exercise the actual Windows modal move-loop boundaries');
    Check(AnchorProbe.Moves - N <= 1, 'Native move loop synchronizes the hidden anchor at most once');
    Check(Application.MainForm.BoundsRect = frmMain.BoundsRect, 'Native move-loop final bounds remain synchronized');
    for I := 0 to High(NativeCount) do
      if NativeTicks[I] > Frequency div 1000 then
        WriteLn('Move-loop native message ', I, ': count=', NativeCount[I], '; ', NativeTicks[I] * 1000.0 / Frequency:0:3, ' ms');
    // Resize retains live layout and saves the final restored size.
    SendMessage(frmMain.Handle, WM_ENTERSIZEMOVE, 0, 0);
    SetWindowPos(frmMain.Handle, 0, 0, 0, Bounds.Width + 40, Bounds.Height + 20,
      SWP_NOMOVE or SWP_NOACTIVATE or SWP_NOZORDER);
    Application.ProcessMessages;
    Check(frmMain.pnlMain.Width > 0, 'Interactive resize continues to lay out file panes');
    SendMessage(frmMain.Handle, WM_EXITSIZEMOVE, 0, 0);
    Application.ProcessMessages;
    frmMain.SaveWindowState;
    Check((gConfig.GetValue(gConfig.RootNode, 'MainWindow/Position/Width', 0) = frmMain.Width) and
      (gConfig.GetValue(gConfig.RootNode, 'MainWindow/Position/Height', 0) = frmMain.Height), 'Final resize dimensions persist');
    frmMain.WindowState := wsMaximized;
    Application.ProcessMessages;
    frmMain.WindowState := wsNormal;
    Application.ProcessMessages;
    Check(Application.MainForm.BoundsRect = frmMain.BoundsRect, 'Maximize/restore synchronizes without a move loop');
    frmMain.SetBounds(Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height);
    Application.ProcessMessages;
    Check(Application.MainForm.BoundsRect = frmMain.BoundsRect, 'Programmatic window placement still synchronizes');
  finally
    for I := 0 to Probes.Count - 1 do TObject(Probes[I]).Free;
    Probes.Free;
  end;
  WriteLn('Window movement checks passed.');
end;
end.
