unit uAutomaticViewMode;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ExtCtrls, DCXmlConfig, uFileView, uFileViewNotebook,
  uFolderViewPolicy;

type
  TManualViewMode = record
    Kind, ColumnSet: String;
    DetailsFontSize, MediaWidth: Integer;
  end;
  TAutomaticViewState = class
    Page: TFileViewPage;
    Token: QWord;
    Path, SuppressedPath: String;
    Pending, Ready, Applied: Boolean;
    SortApplied: Boolean;
    Template: TFolderTemplate;
  end;
  TAutomaticViewChanged = procedure(View: TFileView) of object;

  { Folder classification and manual preference are independent of the
    file-source-owned layout used by This PC and other virtual sources. }
  TAutomaticViewMode = class(TComponent)
  private
    FStates: TList;
    FWorker: TFolderTemplateWorker;
    FTimer: TTimer;
    FConfig: TXmlConfig;
    FManual: TManualViewMode;
    FEnabled, FApplying: Boolean;
    FNextToken: QWord;
    FOnChanged: TAutomaticViewChanged;
    function StateFor(Page: TFileViewPage): TAutomaticViewState;
    procedure Poll(Sender: TObject);
    procedure Apply(State: TAutomaticViewState; Media: Boolean);
    procedure Save;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent; Config: TXmlConfig;
      Resolver: TFolderTemplateResolver = nil); reintroduce;
    destructor Destroy; override;
    procedure SetEnabled(Value: Boolean);
    procedure RememberManual(View: TFileView);
    procedure RememberSort(View: TFileView);
    procedure Schedule(View: TFileView; Force: Boolean = False);
    property Enabled: Boolean read FEnabled;
    property ManualMode: TManualViewMode read FManual;
    property OnChanged: TAutomaticViewChanged read FOnChanged write FOnChanged;
  end;

implementation

uses
  Controls, Math, uColumnsFileView, uBriefFileView, uThumbFileView, uFileViewWorker,
  uMediaCollectionView, uFileSystemFileSource, uFileSourceProperty, uDebug, uColumns, uFileSorting;

type TViewAccess = class(TFileView);

function CaptureManualView(View: TFileView): TManualViewMode;
begin
  Result := Default(TManualViewMode);
  Result.Kind := 'columns';
  Result.ColumnSet := SMALL_DETAILED_COLUMNS;
  Result.DetailsFontSize := 9;
  Result.MediaWidth := 300;
  if View is TMediaCollectionView then
  begin
    Result.Kind := 'media-collection';
    Result.MediaWidth := TMediaCollectionView(View).ItemWidth;
  end
  else if View is TThumbFileView then Result.Kind := 'thumbnails'
  else if View is TBriefFileView then Result.Kind := 'brief'
  else if View is TColumnsFileView then
  begin
    Result.ColumnSet := TColumnsFileView(View).ActiveColm;
    Result.DetailsFontSize := TColumnsFileView(View).DetailsFontSize;
  end;
end;

constructor TAutomaticViewMode.Create(AOwner: TComponent; Config: TXmlConfig;
  Resolver: TFolderTemplateResolver);
begin
  inherited Create(AOwner);
  FConfig := Config;
  FStates := TList.Create;
  FManual := CaptureManualView(nil);
  FEnabled := Config.GetValue(Config.RootNode, 'AutoView/Enabled', False);
  FManual.Kind := Config.GetValue(Config.RootNode, 'AutoView/Manual/Type', FManual.Kind);
  if not (FManual.Kind = 'columns') and not (FManual.Kind = 'brief') and
     not (FManual.Kind = 'thumbnails') and not (FManual.Kind = 'media-collection') then FManual.Kind := 'columns';
  FManual.ColumnSet := Config.GetValue(Config.RootNode, 'AutoView/Manual/Columns', FManual.ColumnSet);
  FManual.DetailsFontSize := EnsureRange(Config.GetValue(Config.RootNode, 'AutoView/Manual/DetailsFontSize', 9), 9, 32);
  FManual.MediaWidth := EnsureRange(Config.GetValue(Config.RootNode, 'AutoView/Manual/MediaWidth', 300), 96, 960);
  FWorker := TFolderTemplateWorker.Create(Resolver);
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 40;
  FTimer.OnTimer := @Poll;
end;

destructor TAutomaticViewMode.Destroy;
var I: Integer;
begin
  FTimer.Enabled := False;
  FWorker.Stop;
  for I := 0 to FStates.Count - 1 do
  begin
    TAutomaticViewState(FStates[I]).Page.RemoveFreeNotification(Self);
    TAutomaticViewState(FStates[I]).Free;
  end;
  FStates.Free;
  inherited Destroy;
end;

procedure TAutomaticViewMode.Save;
begin
  FConfig.SetValue(FConfig.RootNode, 'AutoView/Enabled', FEnabled);
  FConfig.SetValue(FConfig.RootNode, 'AutoView/Manual/Type', FManual.Kind);
  FConfig.SetValue(FConfig.RootNode, 'AutoView/Manual/Columns', FManual.ColumnSet);
  FConfig.SetValue(FConfig.RootNode, 'AutoView/Manual/DetailsFontSize', FManual.DetailsFontSize);
  FConfig.SetValue(FConfig.RootNode, 'AutoView/Manual/MediaWidth', FManual.MediaWidth);
end;

function TAutomaticViewMode.StateFor(Page: TFileViewPage): TAutomaticViewState;
var I: Integer;
begin
  for I := 0 to FStates.Count - 1 do
    if TAutomaticViewState(FStates[I]).Page = Page then Exit(TAutomaticViewState(FStates[I]));
  Result := TAutomaticViewState.Create;
  Result.Page := Page;
  Page.FreeNotification(Self);
  FStates.Add(Result);
end;

procedure TAutomaticViewMode.Notification(AComponent: TComponent; Operation: TOperation);
var I: Integer;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(FStates) then
    for I := FStates.Count - 1 downto 0 do
      if TAutomaticViewState(FStates[I]).Page = AComponent then
      begin
        TAutomaticViewState(FStates[I]).Free;
        FStates.Delete(I);
      end;
end;

procedure TAutomaticViewMode.RememberManual(View: TFileView);
var State: TAutomaticViewState;
begin
  if FApplying or not Assigned(View) or not Assigned(View.FileSource) or
     not View.FileSource.IsClass(TFileSystemFileSource) or
     not (View.NotebookPage is TFileViewPage) then Exit;
  FManual := CaptureManualView(View);
  State := StateFor(TFileViewPage(View.NotebookPage));
  State.SuppressedPath := View.CurrentPath;
  State.Token := 0;
  State.Pending := False;
  State.Ready := False;
  State.Applied := False;
  Save;
end;

procedure TAutomaticViewMode.RememberSort(View: TFileView);
var State: TAutomaticViewState;
begin
  if FApplying or not Assigned(View) or not (View.NotebookPage is TFileViewPage) then Exit;
  State := StateFor(TFileViewPage(View.NotebookPage));
  // An explicit sort is authoritative for this visit, including when the
  // metadata worker has not returned yet. Reopening the folder resets it.
  State.SortApplied := True;
end;

procedure TAutomaticViewMode.SetEnabled(Value: Boolean);
var I: Integer; State: TAutomaticViewState;
begin
  if Value = FEnabled then Exit;
  FEnabled := Value;
  for I := 0 to FStates.Count - 1 do
  begin
    State := TAutomaticViewState(FStates[I]);
    State.Token := 0;
    State.Path := '';
    State.SuppressedPath := '';
    State.Pending := False;
    State.Ready := False;
    if not Value and State.Applied then
    begin
      State.Template := ftGeneral;
      State.Ready := True;
      FTimer.Enabled := True;
    end;
  end;
  Save;
end;

procedure TAutomaticViewMode.Schedule(View: TFileView; Force: Boolean);
var State: TAutomaticViewState;
begin
  if FApplying or not Assigned(View) or not Assigned(View.FileSource) or
     not (View.NotebookPage is TFileViewPage) then Exit;
  State := StateFor(TFileViewPage(View.NotebookPage));
  if not View.FileSource.IsClass(TFileSystemFileSource) or
     (fspDefaultView in View.FileSource.Properties) then
  begin
    State.Token := 0;
    State.Path := '';
    State.Pending := False;
    State.Ready := False;
    Exit;
  end;
  if not Force and (State.SuppressedPath = View.CurrentPath) then Exit;
  if not Force and (State.Path = View.CurrentPath) then
  begin
    if State.Pending or State.Ready then FTimer.Enabled := True;
    Exit;
  end;
  State.SuppressedPath := '';
  State.Path := View.CurrentPath;
  State.SortApplied := False;
  Inc(FNextToken);
  State.Token := FNextToken;
  State.Pending := True;
  State.Ready := False;
  FWorker.Request(State.Token, View.FileSource.GetRealPath(State.Path));
  FTimer.Enabled := True;
end;

procedure TAutomaticViewMode.Apply(State: TAutomaticViewState; Media: Boolean);
var
  OldView, NewView: TFileView;
  Focused, WasLoading: Boolean;
  Mode: TManualViewMode;
begin
  OldView := State.Page.FileView;
  if not Assigned(OldView) or not OldView.FileSource.IsClass(TFileSystemFileSource) then Exit;
  Mode := FManual;
  if Media then Mode.Kind := 'media-collection';
  // Same class usually needs no work. A manual column preset must still be
  // restored when the saved source-owned column set differs.
  if (Mode.Kind = 'media-collection') and (OldView is TMediaCollectionView) then
  begin
    if not Media then TMediaCollectionView(OldView).SetItemWidth(Mode.MediaWidth);
    Exit;
  end;
  if ((Mode.Kind = 'thumbnails') and (OldView.ClassType = TThumbFileView)) or
     ((Mode.Kind = 'brief') and (OldView is TBriefFileView)) then Exit;
  if (Mode.Kind = 'columns') and (OldView is TColumnsFileView) then
  begin
    if TColumnsFileView(OldView).ActiveColm <> Mode.ColumnSet then
      TColumnsFileView(OldView).SetColumnSet(Mode.ColumnSet);
    Exit;
  end;
  Focused := OldView.Active and State.Page.IsActive;
  WasLoading := TViewAccess(OldView).IsLoadingFileList;
  NewView := nil;
  FApplying := True;
  try
    if Mode.Kind = 'media-collection' then
      NewView := TMediaCollectionView.Create(State.Page, OldView)
    else if Mode.Kind = 'thumbnails' then
      NewView := TThumbFileView.Create(State.Page, OldView)
    else if Mode.Kind = 'brief' then
      NewView := TBriefFileView.Create(State.Page, OldView)
    else
      NewView := TColumnsFileView.Create(State.Page, OldView, Mode.ColumnSet);
    if (NewView is TColumnsFileView) and
       (Mode.ColumnSet = SMALL_DETAILED_COLUMNS) then
      TColumnsFileView(NewView).ApplySmallDetailed(Mode.DetailsFontSize);
    if (NewView is TMediaCollectionView) and not Media then
      TMediaCollectionView(NewView).SetItemWidth(Mode.MediaWidth);
    State.Page.FileView := NewView;
    if WasLoading then NewView.Reload(True);
    if Focused then NewView.SetFocus;
    if Assigned(FOnChanged) then FOnChanged(NewView);
  finally FApplying := False; end;
end;

procedure TAutomaticViewMode.Poll(Sender: TObject);
var
  Reply: TFolderTemplateResult;
  I: Integer;
  State: TAutomaticViewState;
  View: TFileView;
  Waiting, SortChanged: Boolean;
begin
  while FWorker.TakeResult(Reply) do
    for I := 0 to FStates.Count - 1 do
    begin
      State := TAutomaticViewState(FStates[I]);
      if (State.Token = Reply.Token) and State.Pending then
      begin
        State.Pending := False;
        State.Ready := True;
        State.Template := Reply.Template;
        Break;
      end;
    end;
  Waiting := False;
  for I := 0 to FStates.Count - 1 do
  begin
    State := TAutomaticViewState(FStates[I]);
    Waiting := Waiting or State.Pending;
    if not State.Ready or not State.Page.IsActive then Continue;
    View := State.Page.FileView;
    if not Assigned(View) or ((State.Path <> '') and (View.CurrentPath <> State.Path)) then
    begin
      State.Ready := False;
      Continue;
    end;
    // Do not destroy a view inside its async listing/thumbnail operation.
    // Waiting through timer ticks keeps slow storage/decoders off the UI path.
    if TViewAccess(View).GetCurrentWorkType <> fvwtNone then
    begin
      Waiting := True;
      Continue;
    end;
    State.Ready := False;
    try
      SortChanged := False;
      // The media-folder sort default is independent of the optional view-mode
      // toggle. Both share this one bounded background metadata query.
      if UsesMediaCollection(State.Template) and not State.SortApplied then
      begin
        if not IsNameSorting(View.Sorting, sdDescending) then
        begin
          View.Sorting := NameSorting(sdDescending);
          SortChanged := True;
        end;
        State.SortApplied := True;
      end;
      if FEnabled or State.Applied then
        Apply(State, FEnabled and UsesMediaCollection(State.Template));
      State.Applied := FEnabled and UsesMediaCollection(State.Template);
      if SortChanged and Assigned(FOnChanged) then FOnChanged(State.Page.FileView);
    except
      on E: Exception do DCDebug('Automatic view switching: ', E.Message);
    end;
  end;
  FTimer.Enabled := Waiting;
end;

end.
