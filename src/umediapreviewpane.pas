unit uMediaPreviewPane;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Controls, ExtCtrls, StdCtrls, ComCtrls, Graphics,
  KASToolBar, KASToolItems, uPreviewTextWorker
  {$IFDEF MSWINDOWS}, Windows, WMPLib_1_0_TLB, ActiveXContainer, uPreviewImageWorker{$ENDIF};

type
  TMediaPreviewPane = class(TPanel)
  private
    FTitle, FFileName, FMessage, FTime: TLabel;
    FSurface, FControls: TPanel;
    FImage: TImage;
    FText: TMemo;
    FTextWorker: TPreviewTextWorker;
    FToolbar: TKASToolBar;
    FPlay, FPause: TKASToolButton;
    FSeek: TTrackBar;
    FLoadTimer, FProgressTimer: TTimer;
    FPath, FLoadedPath: String;
    FMedia, FUpdatingSeek, FDraggingSeek: Boolean;
    {$IFDEF MSWINDOWS}
    FPlayer: IWMPPlayer4;
    FContainer: TActiveXContainer;
    FPlayerWindow: HWND;
    FImageWorker: TPreviewImageWorker;
    FThumbnailCache: TStringList;
    {$ENDIF}
    procedure LoadPending(Sender: TObject);
    procedure ProgressTick(Sender: TObject);
    procedure OperationClick(Sender: TObject);
    function LoadGlyph(Item: TKASToolItem; IconSize: Integer; Background: TColor): Graphics.TBitmap;
    procedure SeekChanged(Sender: TObject);
    procedure SeekMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure SeekMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure SurfaceResize(Sender: TObject);
    procedure ReleaseMedia;
    procedure ClearContent;
    procedure ShowMessage(const AText: String);
    procedure StartPlayback;
    procedure SetSeekPosition;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure PreviewFile(const Path: String);
    procedure SetPaneVisible(ShowPane: Boolean);
    procedure ApplyStyle(HeaderHeight: Integer);
  end;

implementation

uses Forms, LCLIntf, Math, uGlobs, uPixmapManager
  {$IFDEF MSWINDOWS}, IntfGraphics, GraphType{$ENDIF};

function MediaTime(Seconds: Double): String;
var
  N: Int64;
begin
  if IsNan(Seconds) or IsInfinite(Seconds) then Seconds := 0;
  N := Trunc(Max(0, Seconds));
  if N >= 3600 then Result := Format('%d:%.2d:%.2d', [N div 3600, (N div 60) mod 60, N mod 60])
  else Result := Format('%d:%.2d', [N div 60, N mod 60]);
end;

constructor TMediaPreviewPane.Create(AOwner: TComponent);
var
  Item: TKASNormalItem;
begin
  inherited Create(AOwner);
  {$IFDEF MSWINDOWS}FThumbnailCache := TStringList.Create;{$ENDIF}
  Caption := '';
  BevelOuter := bvNone;
  Align := alRight;
  Width := MulDiv(320, Screen.PixelsPerInch, 96);
  Constraints.MinWidth := MulDiv(200, Screen.PixelsPerInch, 96);
  Font.Size := 9;
  Font.Style := [];
  {$IFDEF MSWINDOWS}Font.Name := 'Segoe UI';{$ENDIF}
  FTitle := TLabel.Create(Self);
  FTitle.Parent := Self;
  FTitle.Align := alTop;
  FTitle.AutoSize := False;
  FTitle.Layout := tlCenter;
  FTitle.BorderSpacing.Left := 6;
  FTitle.Caption := 'Preview';
  FFileName := TLabel.Create(Self);
  FFileName.Parent := Self;
  FFileName.Top := 100;
  FFileName.Align := alTop;
  FFileName.AutoSize := False;
  FFileName.Height := MulDiv(24, Screen.PixelsPerInch, 96);
  FFileName.Layout := tlCenter;
  FFileName.BorderSpacing.Left := 6;
  FFileName.ShowHint := True;
  FControls := TPanel.Create(Self);
  FControls.Parent := Self;
  FControls.Align := alBottom;
  FControls.BevelOuter := bvNone;
  FControls.Caption := '';
  FToolbar := TKASToolBar.Create(Self);
  FToolbar.Parent := FControls;
  FToolbar.Align := alTop;
  FToolbar.AutoSize := True;
  FToolbar.EdgeBorders := [];
  FToolbar.OnLoadButtonGlyph := @LoadGlyph;
  FToolbar.OnToolButtonClick := @OperationClick;
  Item := TKASNormalItem.Create;
  Item.Icon := 'media-playback-start'; Item.Text := 'Play'; Item.Hint := 'Play preview';
  FPlay := FToolbar.AddButton(Item);
  Item := TKASNormalItem.Create;
  Item.Icon := 'media-playback-pause'; Item.Text := 'Pause'; Item.Hint := 'Pause preview';
  FPause := FToolbar.AddButton(Item);
  FTime := TLabel.Create(Self);
  FTime.Parent := FControls;
  FTime.Align := alBottom;
  FTime.Alignment := taCenter;
  FTime.Caption := '0:00 / 0:00';
  FSeek := TTrackBar.Create(Self);
  FSeek.Parent := FControls;
  FSeek.Align := alBottom;
  FSeek.Height := MulDiv(24, Screen.PixelsPerInch, 96);
  FSeek.Max := 1000;
  FSeek.Frequency := 0;
  FSeek.TickStyle := tsNone;
  FSeek.ShowHint := True;
  FSeek.Hint := 'Playback position';
  FSeek.OnChange := @SeekChanged;
  FSeek.OnMouseDown := @SeekMouseDown;
  FSeek.OnMouseUp := @SeekMouseUp;
  FSurface := TPanel.Create(Self);
  FSurface.Parent := Self;
  FSurface.Align := alClient;
  FSurface.Caption := '';
  FSurface.BevelOuter := bvNone;
  FSurface.Color := clBlack;
  FSurface.OnResize := @SurfaceResize;
  FMessage := TLabel.Create(Self);
  FMessage.Parent := FSurface;
  FMessage.Align := alClient;
  FMessage.Alignment := taCenter;
  FMessage.Layout := tlCenter;
  FMessage.WordWrap := True;
  FMessage.Font.Color := clSilver;
  FImage := TImage.Create(Self);
  FImage.Parent := FSurface;
  FImage.Align := alClient;
  FImage.Proportional := True;
  FImage.Center := True;
  FImage.Stretch := True;
  FImage.Visible := False;
  FText := TMemo.Create(Self);
  FText.Parent := FSurface;
  FText.Align := alClient;
  FText.ReadOnly := True;
  FText.WordWrap := False;
  FText.ScrollBars := ssAutoBoth;
  FText.BorderStyle := bsNone;
  FText.Visible := False;
  FLoadTimer := TTimer.Create(Self);
  FLoadTimer.Enabled := False;
  FLoadTimer.Interval := 180;
  FLoadTimer.OnTimer := @LoadPending;
  FProgressTimer := TTimer.Create(Self);
  FProgressTimer.Enabled := False;
  FProgressTimer.Interval := 250;
  FProgressTimer.OnTimer := @ProgressTick;
  ApplyStyle(GetSystemMetrics(SM_CYMENU));
  ClearContent;
end;

destructor TMediaPreviewPane.Destroy;
{$IFDEF MSWINDOWS}
var
  I: Integer;
{$ENDIF}
begin
  FLoadTimer.Enabled := False;
  ReleaseMedia;
  if Assigned(FTextWorker) then
  begin
    FTextWorker.Terminate;
    FTextWorker.WaitFor;
    FreeAndNil(FTextWorker);
  end;
  {$IFDEF MSWINDOWS}
  if Assigned(FImageWorker) then
  begin
    FImageWorker.Terminate;
    FImageWorker.WaitFor;
    FreeAndNil(FImageWorker);
  end;
  for I := 0 to FThumbnailCache.Count - 1 do FThumbnailCache.Objects[I].Free;
  FreeAndNil(FThumbnailCache);
  {$ENDIF}
  inherited Destroy;
end;

procedure TMediaPreviewPane.ApplyStyle(HeaderHeight: Integer);
begin
  Color := gColors.FilePanel^.BackColor;
  Font.Color := gColors.FilePanel^.ForeColor;
  FText.Color := Color;
  FText.Font.Assign(Font);
  FTitle.Height := HeaderHeight;
  FToolbar.Flat := gToolBarFlat;
  FToolbar.GlyphSize := gToolBarIconSize;
  FToolbar.ReloadIcons;
  FToolbar.ShowCaptions := False;
  FToolbar.SetButtonSize(gToolBarButtonSize, gToolBarButtonSize);
  FControls.Height := gToolBarButtonSize + MulDiv(44, Screen.PixelsPerInch, 96);
end;

function TMediaPreviewPane.LoadGlyph(Item: TKASToolItem; IconSize: Integer; Background: TColor): Graphics.TBitmap;
begin
  Result := PixMapManager.LoadBitmapEnhanced(TKASNormalItem(Item).Icon, IconSize, True, Background, nil);
end;

procedure TMediaPreviewPane.ShowMessage(const AText: String);
begin
  FMessage.Caption := AText;
  FMessage.Visible := AText <> '';
end;

procedure TMediaPreviewPane.ReleaseMedia;
begin
  FProgressTimer.Enabled := False;
  {$IFDEF MSWINDOWS}
  if Assigned(FPlayer) then
  try
    FPlayer.controls.stop;
    FPlayer.close;
  except
    // Release a failed decoder too.
  end;
  FreeAndNil(FContainer);
  FPlayer := nil;
  if FPlayerWindow <> 0 then
  begin
    DestroyWindow(FPlayerWindow);
    FPlayerWindow := 0;
  end;
  {$ENDIF}
end;

procedure TMediaPreviewPane.ClearContent;
begin
  ReleaseMedia;
  FLoadedPath := '';
  FMedia := False;
  FImage.Visible := False;
  FImage.Picture.Clear;
  FText.Visible := False;
  FText.Clear;
  if Assigned(FTextWorker) then FTextWorker.Terminate;
  FControls.Visible := False;
  FPlay.Enabled := False;
  FPause.Enabled := False;
  FSeek.Enabled := False;
  FUpdatingSeek := True;
  FSeek.Position := 0;
  FUpdatingSeek := False;
  FTime.Caption := '0:00 / 0:00';
  {$IFDEF MSWINDOWS}
  if Assigned(FImageWorker) then FImageWorker.Terminate;
  {$ENDIF}
  if Assigned(FTextWorker)
     {$IFDEF MSWINDOWS}or Assigned(FImageWorker){$ENDIF} then
  begin
    FLoadTimer.Interval := 100;
    FLoadTimer.Enabled := True;
  end;
  ShowMessage('Select an image, video, audio or text file.');
end;

procedure TMediaPreviewPane.PreviewFile(const Path: String);
begin
  if not Visible or (Path = FPath) then Exit;
  FLoadTimer.Enabled := False;
  FPath := Path;
  ClearContent;
  FFileName.Caption := ExtractFileName(Path);
  FFileName.Hint := Path;
  if Path <> '' then
  begin
    ShowMessage('Loading preview...');
    FLoadTimer.Interval := 180;
    FLoadTimer.Enabled := True;
  end;
end;

procedure TMediaPreviewPane.SetPaneVisible(ShowPane: Boolean);
begin
  if not ShowPane then
  begin
    FLoadTimer.Enabled := False;
    FPath := '';
    FFileName.Caption := '';
    ClearContent;
  end;
  Visible := ShowPane;
end;

procedure TMediaPreviewPane.LoadPending(Sender: TObject);
var
  Ext: String;
  {$IFDEF MSWINDOWS}
  Pixels: TBytes;
  Image: TLazIntfImage;
  Description: TRawImageDescription;
  CachedIndex: Integer;
  Thumbnail: Graphics.TBitmap;
  {$ENDIF}
begin
  FLoadTimer.Enabled := False;
  if not Visible or (FPath = '') then
  begin
    // Drain cancelled workers, then leave no idle polling timer running.
    if Assigned(FTextWorker) then
    begin
      if FTextWorker.Finished then FreeAndNil(FTextWorker)
      else FLoadTimer.Enabled := True;
    end;
    {$IFDEF MSWINDOWS}
    if Assigned(FImageWorker) then
    begin
      if FImageWorker.Finished then FreeAndNil(FImageWorker)
      else FLoadTimer.Enabled := True;
    end;
    {$ENDIF}
    Exit;
  end;
  if Assigned(FTextWorker) then
  begin
    if not FTextWorker.Finished then
    begin
      FLoadTimer.Interval := 100;
      FLoadTimer.Enabled := True;
      Exit;
    end;
    try
      if (FTextWorker.Path = FPath) and (FLoadedPath = FPath) then
      begin
        if FTextWorker.Error = '' then
        begin
          FText.Lines.Text := FTextWorker.Contents;
          FText.Visible := True;
          ShowMessage('');
          if FTextWorker.Truncated then
            FFileName.Caption := ExtractFileName(FPath) + ' (first 256 KB)';
        end
        else ShowMessage(FTextWorker.Error);
      end;
    finally
      FreeAndNil(FTextWorker);
    end;
    if FLoadedPath = FPath then Exit;
  end;
  {$IFDEF MSWINDOWS}
  if Assigned(FImageWorker) then
  begin
    if not FImageWorker.Finished then
    begin
      FLoadTimer.Interval := 100;
      FLoadTimer.Enabled := True;
      Exit;
    end;
    try
      if (FImageWorker.Path = FPath) and (FLoadedPath = FPath) then
      begin
        if (FImageWorker.Error = '') and (Length(FImageWorker.Pixels) > 0) then
        begin
          Pixels := FImageWorker.Pixels;
          Description.Init_BPP32_B8G8R8A8_BIO_TTB(FImageWorker.ImageWidth, FImageWorker.ImageHeight);
          Image := TLazIntfImage.Create(0, 0);
          try
            Image.DataDescription := Description;
            Move(Pixels[0], Image.PixelData^, Length(Pixels));
            FImage.Picture.Bitmap.LoadFromIntfImage(Image);
          finally
            Image.Free;
          end;
          if FImageWorker.Thumbnail then
          begin
            Thumbnail := Graphics.TBitmap.Create;
            Thumbnail.Assign(FImage.Picture.Bitmap);
            FThumbnailCache.AddObject(FPath, Thumbnail);
            if FThumbnailCache.Count > 6 then
            begin
              FThumbnailCache.Objects[0].Free;
              FThumbnailCache.Delete(0);
            end;
          end;
          FImage.Visible := not Assigned(FPlayer);
          ShowMessage('');
        end
        else if not FImageWorker.Thumbnail then ShowMessage('This image could not be previewed.');
      end;
    finally
      FreeAndNil(FImageWorker);
    end;
    if FLoadedPath = FPath then Exit;
  end;
  {$ENDIF}
  if FPath = '' then Exit;
  Ext := LowerCase(ExtractFileExt(FPath));
  FLoadedPath := FPath;
  if IsPreviewTextFile(FPath) then
  begin
    FTextWorker := TPreviewTextWorker.Create(FPath);
    FLoadTimer.Interval := 100;
    FLoadTimer.Enabled := True;
  end
  else if Pos('|' + Ext + '|', '|.jpg|.jpeg|.png|.bmp|.gif|.tif|.tiff|.webp|.heic|.ico|') > 0 then
  begin
    {$IFDEF MSWINDOWS}
    FImageWorker := TPreviewImageWorker.Create(FPath);
    FLoadTimer.Interval := 100;
    FLoadTimer.Enabled := True;
    {$ELSE}
    try
      FImage.Picture.LoadFromFile(FPath);
      FImage.Visible := True;
      ShowMessage('');
    except
      ShowMessage('This image could not be previewed.');
    end;
    {$ENDIF}
  end
  else if Pos('|' + Ext + '|', '|.mp4|.m4v|.mov|.mkv|.avi|.wmv|.webm|.mpg|.mpeg|.mp3|.wav|.wma|.m4a|.aac|.flac|.ogg|.opus|') > 0 then
  begin
    {$IFDEF MSWINDOWS}
    FMedia := True;
    FControls.Visible := True;
    FPlay.Enabled := True;
    ShowMessage('Press Play to preview.');
    if Pos('|' + Ext + '|', '|.mp4|.m4v|.mov|.mkv|.avi|.wmv|.webm|.mpg|.mpeg|') > 0 then
    begin
      CachedIndex := FThumbnailCache.IndexOf(FPath);
      if CachedIndex >= 0 then
      begin
        FImage.Picture.Bitmap.Assign(Graphics.TBitmap(FThumbnailCache.Objects[CachedIndex]));
        FImage.Visible := True;
        FThumbnailCache.Move(CachedIndex, FThumbnailCache.Count - 1);
        ShowMessage('');
      end
      else
      begin
        FImageWorker := TPreviewImageWorker.Create(FPath, True);
        FLoadTimer.Interval := 100;
        FLoadTimer.Enabled := True;
      end;
    end;
    {$ELSE}
    ShowMessage('Media playback is available in the Windows build.');
    {$ENDIF}
  end
  else ShowMessage('No preview for this file type.');
end;

procedure TMediaPreviewPane.SurfaceResize(Sender: TObject);
begin
  {$IFDEF MSWINDOWS}
  if FPlayerWindow <> 0 then
    MoveWindow(FPlayerWindow, 0, 0, FSurface.ClientWidth, FSurface.ClientHeight, True);
  {$ENDIF}
end;

procedure TMediaPreviewPane.StartPlayback;
begin
  {$IFDEF MSWINDOWS}
  try
    FImage.Visible := False;
    if not Assigned(FPlayer) then
    begin
      FPlayer := CoWindowsMediaPlayer.Create;
      FPlayer.settings.autoStart := False;
      FPlayer.settings.enableErrorDialogs := False;
      FPlayer.settings.invokeURLs := False;
      FPlayer.settings.volume := 50;
      FPlayer.uiMode := 'none';
      FPlayer.enableContextMenu := False;
      FPlayer.stretchToFit := True;
      FPlayerWindow := CreateWindowExW(0, 'STATIC', '', WS_CHILD or WS_VISIBLE or WS_CLIPCHILDREN,
        0, 0, FSurface.ClientWidth, FSurface.ClientHeight, FSurface.Handle, 0, HInstance, nil);
      if FPlayerWindow = 0 then RaiseLastOSError;
      FContainer := TActiveXContainer.Create(Self);
      FContainer.Handle := FPlayerWindow;
      FContainer.ComServer := FPlayer;
      FContainer.Active := True;
      FPlayer.URL := UTF8Decode(FPath);
    end;
    ShowMessage('');
    FPlayer.controls.play;
    FPause.Enabled := True;
    FProgressTimer.Enabled := True;
  except
    ReleaseMedia;
    ShowMessage('This media could not be played with the installed Windows codecs.');
  end;
  {$ENDIF}
end;

procedure TMediaPreviewPane.OperationClick(Sender: TObject);
begin
  if not FMedia then Exit;
  if Sender = FPlay then StartPlayback
  else
  begin
    {$IFDEF MSWINDOWS}
    if Assigned(FPlayer) then
    try
      FPlayer.controls.pause;
      ProgressTick(nil);
      FProgressTimer.Enabled := False;
    except
      ReleaseMedia;
    end;
    {$ENDIF}
  end;
end;

procedure TMediaPreviewPane.ProgressTick(Sender: TObject);
{$IFDEF MSWINDOWS}
var
  Duration, Position: Double;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  if not Assigned(FPlayer) or not Visible then Exit;
  try
    if FPlayer.Error.errorCount > 0 then
    begin
      ReleaseMedia;
      ShowMessage('This media could not be played with the installed Windows codecs.');
      Exit;
    end;
    Duration := 0;
    if Assigned(FPlayer.currentMedia) then Duration := FPlayer.currentMedia.duration;
    Position := FPlayer.controls.currentPosition;
    FSeek.Enabled := (Duration > 0) and not IsNan(Duration) and not IsInfinite(Duration);
    if FSeek.Enabled and not FDraggingSeek then
    begin
      FUpdatingSeek := True;
      FSeek.Position := EnsureRange(Round(Position / Duration * 1000), 0, 1000);
      FUpdatingSeek := False;
    end;
    FTime.Caption := MediaTime(Position) + ' / ' + MediaTime(Duration);
    FPause.Enabled := FPlayer.playState = wmppsPlaying;
    if FPlayer.playState in [wmppsMediaEnded, wmppsStopped, wmppsPaused] then
      FProgressTimer.Enabled := False;
  except
    FUpdatingSeek := False;
    ReleaseMedia;
    ShowMessage('Media preview stopped.');
  end;
  {$ENDIF}
end;

procedure TMediaPreviewPane.SetSeekPosition;
begin
  {$IFDEF MSWINDOWS}
  if Assigned(FPlayer) and Assigned(FPlayer.currentMedia) then
  try
    FPlayer.controls.currentPosition := FPlayer.currentMedia.duration * FSeek.Position / 1000;
    ProgressTick(nil);
  except
    ShowMessage('Seeking is unavailable for this media.');
  end;
  {$ENDIF}
end;

procedure TMediaPreviewPane.SeekChanged(Sender: TObject);
begin
  if not FUpdatingSeek and not FDraggingSeek and FSeek.Enabled then SetSeekPosition;
end;

procedure TMediaPreviewPane.SeekMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDraggingSeek := Button = mbLeft;
end;

procedure TMediaPreviewPane.SeekMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if not FDraggingSeek then Exit;
  FDraggingSeek := False;
  if FSeek.Enabled then SetSeekPosition;
end;

end.
