unit fOptionsExplorerReplacement;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StdCtrls, ExtCtrls, fOptionsFrame, uExplorerReplacement;

type
  TfrmOptionsExplorerReplacement = class(TOptionsEditor)
    btnApplyReplacement: TButton;
    btnRefresh: TButton;
    pnlActions: TPanel;
    gbFolderManager: TGroupBox;
    lblScope: TLabel;
    lblStatus: TLabel;
    lblApplication: TLabel;
    edtApplication: TEdit;
    lblInstructions: TLabel;
    rbFantaz: TRadioButton;
    rbWindows: TRadioButton;
    procedure ApplyClick(Sender: TObject);
    procedure ChoiceChanged(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
  private
    FBackend: TExplorerReplacement;
    FLoadedChoice: Integer;
    function Choice: Integer;
  protected
    function CreateBackend: TExplorerReplacement; virtual;
    function ApplicationPath: String; virtual;
    procedure ReportError(const Message: String); virtual;
    procedure Init; override;
    procedure Done; override;
    procedure Load; override;
    function Save: TOptionsEditorSaveFlags; override;
  public
    class function GetTitle: String; override;
    class function GetIconIndex: Integer; override;
    function IsSignatureComputedFromAllWindowComponents: Boolean; override;
    function ExtraOptionsSignature(CurrentSignature: DWORD): DWORD; override;
    function CanWeClose(var SaveFlags: TOptionsEditorSaveFlags;
      bForceClose: Boolean = False): Boolean; override;
  end;

implementation

uses Dialogs;

{$R *.lfm}

resourcestring
  rsReplacementTitle = 'Windows File Explorer replacement';
  rsReplacementWindows = 'Current folder manager: Windows File Explorer';
  rsReplacementFantaz = 'Current folder manager: Fantaz File Explorer';
  rsReplacementCustom = 'Current folder manager: custom or incomplete registration';
  rsReplacementRegistered = 'Registered application: %s';
  rsReplacementError = 'Could not change the folder manager: %s';

class function TfrmOptionsExplorerReplacement.GetTitle: String;
begin
  Result := rsReplacementTitle;
end;

class function TfrmOptionsExplorerReplacement.GetIconIndex: Integer;
begin
  Result := 36;
end;

function TfrmOptionsExplorerReplacement.CreateBackend: TExplorerReplacement;
begin
  Result := TExplorerReplacement.Create;
end;

function TfrmOptionsExplorerReplacement.ApplicationPath: String;
begin
  Result := ParamStr(0);
end;

procedure TfrmOptionsExplorerReplacement.Init;
begin
  FBackend := CreateBackend;
  edtApplication.Text := ApplicationPath;
end;

procedure TfrmOptionsExplorerReplacement.Done;
begin
  FreeAndNil(FBackend);
end;

function TfrmOptionsExplorerReplacement.Choice: Integer;
begin
  Result := 0;
  if rbWindows.Checked then Result := 1;
  if rbFantaz.Checked then Result := 2;
end;

procedure TfrmOptionsExplorerReplacement.Load;
var
  Registered: String;
  State: TExplorerReplacementStatus;
begin
  State := FBackend.Status(Registered);
  case State of
    ersWindows: lblStatus.Caption := rsReplacementWindows;
    ersFantaz: lblStatus.Caption := rsReplacementFantaz;
    ersCustom: lblStatus.Caption := rsReplacementCustom;
  end;
  lblStatus.Hint := Format(rsReplacementRegistered, [Registered]);
  rbWindows.Checked := State = ersWindows;
  rbFantaz.Checked := State = ersFantaz;
  FLoadedChoice := Choice;
  ChoiceChanged(nil);
end;

function TfrmOptionsExplorerReplacement.Save: TOptionsEditorSaveFlags;
begin
  Result := [];
  if (Choice = 0) or (Choice = FLoadedChoice) then Exit;
  FBackend.Apply(rbFantaz.Checked, ApplicationPath);
  Load;
end;

procedure TfrmOptionsExplorerReplacement.ApplyClick(Sender: TObject);
begin
  try
    SaveSettings;
  except
    on E: Exception do
      ReportError(E.Message);
  end;
end;

procedure TfrmOptionsExplorerReplacement.ReportError(const Message: String);
begin
  MessageDlg(Format(rsReplacementError, [Message]), mtError, [mbOK], 0);
end;

function TfrmOptionsExplorerReplacement.CanWeClose(
  var SaveFlags: TOptionsEditorSaveFlags; bForceClose: Boolean): Boolean;
begin
  try
    Result := inherited CanWeClose(SaveFlags, bForceClose);
  except
    on E: Exception do
    begin
      ReportError(E.Message);
      Result := False;
    end;
  end;
end;

procedure TfrmOptionsExplorerReplacement.RefreshClick(Sender: TObject);
begin
  LoadSettings;
end;

procedure TfrmOptionsExplorerReplacement.ChoiceChanged(Sender: TObject);
begin
  btnApplyReplacement.Enabled := (Choice <> 0) and (Choice <> FLoadedChoice);
end;

function TfrmOptionsExplorerReplacement.IsSignatureComputedFromAllWindowComponents: Boolean;
begin
  Result := False;
end;

function TfrmOptionsExplorerReplacement.ExtraOptionsSignature(CurrentSignature: DWORD): DWORD;
begin
  Result := Choice;
end;

end.
