unit uExplorerReplacementTest;

{$mode objfpc}{$H+}

interface

procedure RunExplorerReplacementTest;

implementation

uses
  Classes, SysUtils, Windows, Registry, Forms, Controls, Graphics,
  uExplorerReplacement, fOptionsExplorerReplacement, fOptionsFrame;

var
  TestRoot: String;
  WriteCount: Integer;
  FailAt: Integer = -1;
  ErrorCount: Integer;

type
  TTestBackend = class(TExplorerReplacement)
    procedure BeforeWrite(Index: Integer); override;
  end;
  TTestPage = class(TfrmOptionsExplorerReplacement)
    function CreateBackend: TExplorerReplacement; override;
    function ApplicationPath: String; override;
    procedure ReportError(const Message: String); override;
  end;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure TTestBackend.BeforeWrite(Index: Integer);
begin
  Inc(WriteCount);
  if Index = FailAt then RaiseLastOSError(ERROR_ACCESS_DENIED);
end;

function TTestPage.CreateBackend: TExplorerReplacement;
begin
  Result := TTestBackend.Create(UTF8Decode(TestRoot), False);
end;

function TTestPage.ApplicationPath: String;
begin
  Result := ParamStr(0);
end;

procedure TTestPage.ReportError(const Message: String);
begin
  Inc(ErrorCount);
  Check(Message <> '', 'Apply failures explain the error');
end;

procedure RunExplorerReplacementTest;
const
  WinE = 'CLSID\{52205fd8-5dfb-447d-801a-d0b52f2e83e1}\shell\open\command';
var
  Backend, Reopened: TExplorerReplacement;
  Reg: TRegistry;
  Host: TForm;
  Page: TTestPage;
  Registered, Before: String;
  I, Count: Integer;
  Found, Failed: Boolean;
  Bitmap: TBitmap;
  Started: QWord;
  Flags: TOptionsEditorSaveFlags;
  function Read(const Path, Name: String): String;
  begin
    Reg.CloseKey;
    Check(Reg.OpenKeyReadOnly(TestRoot + '\' + Path), 'Read key ' + Path);
    Result := Reg.ReadString(Name);
    Reg.CloseKey;
  end;
begin
  TestRoot := 'Software\FantazIntegrationTests\' + IntToStr(GetCurrentProcessId);
  Reg := TRegistry.Create(KEY_ALL_ACCESS);
  Reg.RootKey := HKEY_CURRENT_USER;
  Check(not Reg.KeyExists(TestRoot), 'Use a fresh isolated registry root');
  Backend := TTestBackend.Create(UTF8Decode(TestRoot), False);
  try
    Check(Backend.Status(Registered) = ersWindows, 'Clean account uses Windows');
    Check(not Reg.KeyExists(TestRoot), 'Status must not write any settings');
    Backend.Apply(True, ParamStr(0));
    Check(Backend.Status(Registered) = ersFantaz, 'Enabled status');
    Check(Registered = ParamStr(0), 'Registered application survives quoting');
    Check(Read('Directory\shell\open\command', '') =
      '"' + ExtractFilePath(ParamStr(0)) + 'fantaz-shell.exe" "%1"', 'Native reveal bridge receives the parent');
    Check(Read('Drive\shell\open\command', '') =
      Read('Directory\shell\open\command', ''), 'Drives use the same folder manager');
    Check(Read('Directory\shell\open\command', 'DelegateExecute') = '', 'Disable inherited delegate');
    Check(Read(WinE, '') = '"' + ParamStr(0) + '" --client --no-splash', 'Win+E IPC arguments');
    Reopened := TExplorerReplacement.Create(UTF8Decode(TestRoot), False);
    try
      Check(Reopened.Status(Registered) = ersFantaz, 'Settings persist across backend instances');
    finally Reopened.Free; end;
    Reg.OpenKey(TestRoot + '\Directory\shell\DoubleCommander', False);
    Reg.WriteString('Unrelated', 'retain me');
    Reg.CloseKey;
    Backend.Apply(False, '');
    Check(Backend.Status(Registered) = ersWindows, 'Disable restores Windows defaults');
    Check(Read('Directory\shell\DoubleCommander', 'Unrelated') = 'retain me', 'Preserve unrelated registry values');
    Check(not Reg.KeyExists(TestRoot + '\Drive'), 'Remove empty integration keys');

    // A stale Opus registration is replaced by Windows, never restored from
    // the old PowerShell backup. Fail midway first to exercise exact rollback.
    Reg.OpenKey(TestRoot + '\Directory\shell\open\command', True);
    Reg.WriteExpandString('', '"%ProgramFiles%\old Opus\dopusrt.exe" "%1"');
    Reg.CloseKey;
    Before := Read('Directory\shell\open\command', '');
    FailAt := 8;
    Failed := False;
    try Backend.Apply(True, ParamStr(0)); except on E: EOSError do Failed := True; end;
    Check(Failed, 'Permission failure is returned');
    Check(Read('Directory\shell\open\command', '') = Before, 'Rollback restores prior command');
    Reg.OpenKeyReadOnly(TestRoot + '\Directory\shell\open\command');
    Check(Reg.GetDataType('') = rdExpandString, 'Rollback retains original registry type');
    Reg.CloseKey;
    Check(Read('Directory\shell\DoubleCommander', 'Unrelated') = 'retain me', 'Rollback retains unrelated values');
    FailAt := -1;
    Check(Backend.Status(Registered) = ersCustom, 'Detect custom or partial registration');
    Backend.Apply(False, '');
    Check(Backend.Status(Registered) = ersWindows, 'Windows selection clears stale Opus override');

    Found := False;
    for I := 0 to OptionsEditorClassList.Count - 1 do
      Found := Found or (OptionsEditorClassList[I].EditorClass = TfrmOptionsExplorerReplacement);
    Check(Found, 'Replacement page is registered in Options');
    Host := TForm.Create(nil);
    try
      Host.SetBounds(0, 0, 680, 480);
      Page := TTestPage.Create(Host);
      Page.Align := alClient;
      Count := WriteCount;
      TOptionsEditor(Page).Init(Host, nil, [oeifLoad]);
      Host.HandleNeeded;
      Page.HandleNeeded;
      Check(Page.rbWindows.Checked, 'Page loads actual Windows state');
      Check(not Page.btnApplyReplacement.Enabled, 'Unchanged page cannot apply');
      Page.SaveSettings;
      Check(WriteCount = Count, 'Opening and saving an unchanged page must not write');
      Page.rbFantaz.Checked := True;
      Check(Page.btnApplyReplacement.Enabled, 'Pending replacement enables Apply');
      Check(Page.ComputeCompleteOptionsSignature <> Page.LastLoadedOptionSignature, 'Track pending choice for Options Apply/Cancel');
      Page.Free;
      Check(Backend.Status(Registered) = ersWindows, 'Discarding a choice does not change Windows');
      Page := TTestPage.Create(Host);
      Page.Align := alClient;
      TOptionsEditor(Page).Init(Host, nil, [oeifLoad]);
      Page.rbFantaz.Checked := True;
      FailAt := 8;
      Failed := False;
      try Page.SaveSettings; except on E: EOSError do Failed := True; end;
      Check(Failed and Page.btnApplyReplacement.Enabled, 'Failed apply keeps pending choice for retry');
      Check(Page.ComputeCompleteOptionsSignature <> Page.LastLoadedOptionSignature, 'Failed apply does not mark saved');
      Check(not Page.CanWeClose(Flags, True), 'Failed Options OK/Apply must keep the dialog open');
      Page.ApplyClick(nil);
      Check(ErrorCount = 2, 'Both Apply routes report failures');
      FailAt := -1;
      Started := GetTickCount64;
      Page.ApplyClick(nil);
      WriteLn('Native registration apply: ', GetTickCount64 - Started, ' ms');
      Check(Backend.Status(Registered) = ersFantaz, 'Page Apply uses the registry backend');
      Check(not Page.btnApplyReplacement.Enabled, 'Successful apply clears pending state');
      Check(Page.ComputeCompleteOptionsSignature = Page.LastLoadedOptionSignature, 'Successful apply updates Options signature');
      Page.rbWindows.Checked := True;
      Page.SaveSettings;
      Check(Backend.Status(Registered) = ersWindows, 'Options Save applies Windows choice');
      Backend.Apply(True, ParamStr(0));
      Page.RefreshClick(nil);
      Check(Page.rbFantaz.Checked and not Page.btnApplyReplacement.Enabled, 'Refresh reads external changes');
      // Render the actual native frame at normal and narrow widths. This checks
      // autosizing and button geometry without changing the user desktop.
      Host.Show;
      Application.ProcessMessages;
      Bitmap := TBitmap.Create;
      try
        for I := 0 to 1 do
        begin
          if I = 1 then Host.Width := 460;
          Application.ProcessMessages;
          WriteLn('Layout ', I, ': host=', Host.ClientWidth, ' page=', Page.ClientWidth,
            ' text=', Page.lblInstructions.Left, '+', Page.lblInstructions.Width,
            ' anchor=', Page.lblInstructions.AnchorSideRight.Control.ClassName);
          Bitmap.SetSize(Page.Width, Page.Height);
          Page.PaintTo(Bitmap.Canvas, 0, 0);
          Bitmap.SaveToFile(ExtractFilePath(ParamStr(0)) + 'options-' + IntToStr(I) + '.bmp');
          Check(Page.btnApplyReplacement.Height <= 40, 'Apply button matches standard Options sizing');
          Check(Page.lblInstructions.Top >= Page.lblApplication.Top + Page.lblApplication.Height, 'Wrapped path must not overlap instructions');
          Check(Page.pnlActions.Top >= Page.lblInstructions.Top + Page.lblInstructions.Height, 'Buttons follow wrapped instructions');
          Check(Page.lblInstructions.Left + Page.lblInstructions.Width <= Page.ClientWidth, 'Instructions fit narrow page width');
          Check(Page.edtApplication.Left + Page.edtApplication.Width <= Page.ClientWidth, 'Application path fits narrow page width');
          Check(Page.btnRefresh.Left >= Page.btnApplyReplacement.Left + Page.btnApplyReplacement.Width, 'Buttons do not overlap');

        end;
      finally Bitmap.Free; end;
      Host.Hide;
    finally Host.Free; end;
    WriteLn('Explorer replacement registry and Options lifecycle checks passed.');
  finally
    Backend.Free;
    Reg.CloseKey;
    Reg.DeleteKey(TestRoot);
    Reg.Free;
  end;
end;

end.
