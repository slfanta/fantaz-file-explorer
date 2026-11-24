unit uBookmarksPane;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Controls, ExtCtrls, StdCtrls, Graphics, Menus,
  KASToolBar, KASToolItems, uFolderBookmarks, uDragDropEx;

type
  TBookmarkTargetEvent = procedure(const Target: TBookmarkTarget) of object;

  TBookmarksPane = class(TPanel)
  private
    FStore: TFolderBookmarks;
    FList: TListBox;
    FEmpty: TLabel;
    FPopup: TPopupMenu;
    FBackgroundPopup: TPopupMenu;
    FOperations: TKASToolBar;
    FExportButton: TKASToolButton;
    FSaveButton: TKASToolButton;
    FHeader: TPanel;
    FHeaderIcon: TPaintBox;
    FTitle: TLabel;
    FCurrentPath, FCurrentFile: String;
    FCurrentIndex, FHoverIndex: Integer;
    FContextIndex, FDragIndex, FInsertionIndex: Integer;
    FMouseStart: TPoint;
    FDragged: Boolean;
    FFolderIcon, FFileIcon, FDriveIcon, FDeviceIcon: TBitmap;
    FOnOpenTarget: TBookmarkTargetEvent;
    FNativeDropTarget: TDragDropTarget;
    FIncomingSource: TObject;
    FIncomingTarget: TBookmarkTarget;
    FIncomingAllowed: Boolean;
    procedure CaptureDropSource(Source: TObject);
    procedure ClearDropIndicator;
    procedure UpdateDropFeedback(Y: Integer);
    procedure AddDropTarget(const Target: TBookmarkTarget; Y: Integer);
    procedure RefreshItems;
    procedure DrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure DrawBookmarkIcon(Sender: TObject);
    procedure ExportBookmarks(Sender: TObject);
    procedure ImportBookmarks(Sender: TObject);
    procedure OperationClick(Sender: TObject);
    function LoadOperationGlyph(Item: TKASToolItem; IconSize: Integer; Background: TColor): TBitmap;
    procedure ListMouseLeave(Sender: TObject);
    procedure ListContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure RefreshBookmarks(Sender: TObject);
    procedure MeasureBookmarkMenuItem(Sender: TObject; ACanvas: TCanvas; var AWidth, AHeight: Integer);
    procedure ListMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ListMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure ListMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ListDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure ListDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure ListEndDrag(Sender, Target: TObject; X, Y: Integer);
    procedure RemoveBookmark(Sender: TObject);
    procedure RenameBookmark(Sender: TObject);
    procedure ListKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ListFocusChanged(Sender: TObject);
    function InsertionAt(Y: Integer): Integer;
    procedure OpenFolder(Index: Integer);
  protected
    procedure InitializeWnd; override;
    procedure FinalizeWnd; override;
    function ExternalDragEnter(var Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
    function ExternalDragOver(var Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
    function ExternalDrop(const FileNames: TStringList; Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
    function ExternalDragLeave: Boolean;
  public
    constructor Create(AOwner: TComponent; const FileName: String); reintroduce;
    destructor Destroy; override;
    procedure AddFolder(const Path: String);
    procedure AddTarget(const Target: TBookmarkTarget);
    procedure ActivateBookmark(Index: Integer);
    procedure ClearDropFeedback;
    function RenameFocusedItem: Boolean;
    procedure TogglePane;
    procedure SavePreferences;
    procedure SaveBookmarks(Sender: TObject);
    procedure SetCurrentFolder(const Path: String; const ActiveFile: String = '');
    procedure ApplyToolbarStyle;
    procedure MatchHeaderHeight(AHeight: Integer);
    property OnOpenTarget: TBookmarkTargetEvent read FOnOpenTarget write FOnOpenTarget;
  end;

implementation

uses Forms, LCLType, LCLIntf, Math, Dialogs, LazFileUtils, uGlobs,
  uPixmapManager, uBookmarkTarget, uFileView, uFile, uFileSystemFileSource, uFileSource;

constructor TBookmarksPane.Create(AOwner: TComponent; const FileName: String);
var
  Title: TLabel;
  Header: TPanel;
  Icon: TPaintBox;
  Operation: TKASNormalItem;
  Item: TMenuItem;
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  Caption := '';
  Align := alLeft;
  Constraints.MinWidth := MulDiv(120, Screen.PixelsPerInch, 96);
  Constraints.MaxWidth := MulDiv(500, Screen.PixelsPerInch, 96);
  Color := gColors.FilePanel^.BackColor;
  FContextIndex := -1;
  FDragIndex := -1;
  FInsertionIndex := -1;
  FCurrentIndex := -1;
  FHoverIndex := -1;
  FStore := TFolderBookmarks.Create(FileName);
  try
    FStore.Load;
  except
    // Preserve the document and show a nonmodal error in this pane.
  end;
  Width := MulDiv(FStore.PaneWidth, Screen.PixelsPerInch, 96);
  Visible := FStore.PaneVisible;
  Font.Size := 9;
  Font.Style := [];
  {$IFDEF MSWINDOWS}
  Font.Name := 'Segoe UI';
  {$ENDIF}
  Font.Color := gColors.FilePanel^.ForeColor;

  Header := TPanel.Create(Self);
  FHeader := Header;
  Header.Parent := Self;
  Header.Align := alTop;
  Header.Height := GetSystemMetrics(SM_CYMENU);
  if Header.Height <= 0 then Header.Height := MulDiv(20, Screen.PixelsPerInch, 96);
  Header.BevelOuter := bvNone;
  Header.Caption := '';
  Icon := TPaintBox.Create(Self);
  FHeaderIcon := Icon;
  Icon.Parent := Header;
  Icon.SetBounds(MulDiv(6, Screen.PixelsPerInch, 96),
    (Header.Height - MulDiv(16, Screen.PixelsPerInch, 96)) div 2, MulDiv(16, Screen.PixelsPerInch, 96),
    MulDiv(16, Screen.PixelsPerInch, 96));
  Icon.OnPaint := @DrawBookmarkIcon;
  Title := TLabel.Create(Self);
  FTitle := Title;
  Title.Parent := Header;
  Title.Left := MulDiv(28, Screen.PixelsPerInch, 96);
  Title.Caption := 'Bookmarks';
  Title.Font.Style := [];
  Title.Top := (Header.Height - Title.Height) div 2;

  // Reuse the main toolbar's control, theme glyphs and sizing rules.
  FOperations := TKASToolBar.Create(Self);
  FOperations.Parent := Self;
  FOperations.Top := Header.Height;
  FOperations.Align := alTop;
  FOperations.AutoSize := True;
  FOperations.EdgeBorders := [];
  FOperations.Constraints.MinHeight := MulDiv(20, Screen.PixelsPerInch, 96);
  FOperations.BorderSpacing.Left := MulDiv(4, Screen.PixelsPerInch, 96);
  FOperations.ShowHint := True;
  FOperations.OnLoadButtonGlyph := @LoadOperationGlyph;
  FOperations.OnToolButtonClick := @OperationClick;
  ApplyToolbarStyle;
  Operation := TKASNormalItem.Create;
  Operation.Icon := 'document-save';
  Operation.Text := 'Save bookmarks';
  Operation.Hint := 'Save current bookmarks for future startups';
  FSaveButton := FOperations.AddButton(Operation);
  Operation := TKASNormalItem.Create;
  Operation.Icon := 'cm_saveselectiontofile';
  Operation.Text := 'Export bookmarks';
  Operation.Hint := 'Export bookmarks: save a Fantaz Bookmarks (*.' + FolderBookmarksExtension + ') file';
  FExportButton := FOperations.AddButton(Operation);
  Operation := TKASNormalItem.Create;
  Operation.Icon := 'cm_loadselectionfromfile';
  Operation.Text := 'Import bookmarks';
  Operation.Hint := 'Import bookmarks from a Fantaz Bookmarks file; duplicates are skipped';
  FOperations.AddButton(Operation);

  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.Align := alClient;
  FList.BorderStyle := bsNone;
  FList.Color := Color;
  FList.Font.Assign(Font);
  FList.Style := lbOwnerDrawFixed;
  FList.ItemHeight := MulDiv(20, Screen.PixelsPerInch, 96);
  FList.MultiSelect := False;
  FList.DragMode := dmManual;
  FList.OnDrawItem := @DrawItem;
  FList.OnMouseDown := @ListMouseDown;
  FList.OnMouseMove := @ListMouseMove;
  FList.OnMouseLeave := @ListMouseLeave;
  FList.OnContextPopup := @ListContextPopup;
  FList.OnMouseUp := @ListMouseUp;
  FList.OnDragOver := @ListDragOver;
  FList.OnDragDrop := @ListDragDrop;
  FList.OnEndDrag := @ListEndDrag;
  FList.OnKeyDown := @ListKeyDown;
  FList.OnEnter := @ListFocusChanged;
  FList.OnExit := @ListFocusChanged;
  FList.ShowHint := True;
  OnDragOver := @ListDragOver;
  OnDragDrop := @ListDragDrop;
  Header.OnDragOver := @ListDragOver;
  Header.OnDragDrop := @ListDragDrop;
  FOperations.OnDragOver := @ListDragOver;
  FOperations.OnDragDrop := @ListDragDrop;

  FEmpty := TLabel.Create(Self);
  FEmpty.Parent := Self;
  FEmpty.Top := Header.Height + FOperations.Height;
  FEmpty.Align := alTop;
  FEmpty.WordWrap := True;
  FEmpty.BorderSpacing.Around := MulDiv(6, Screen.PixelsPerInch, 96);
  FEmpty.Caption := 'Right-click a file, folder, drive or device and choose Add to bookmarks.';
  FEmpty.Font.Assign(Font);
  FEmpty.OnDragOver := @ListDragOver;
  FEmpty.OnDragDrop := @ListDragDrop;
  if FStore.LoadError <> '' then FEmpty.Caption := 'Bookmarks could not be loaded. The saved list has been preserved.';

  FPopup := TPopupMenu.Create(Self);
  FPopup.OnMeasureItem := @MeasureBookmarkMenuItem;
  Item := TMenuItem.Create(FPopup);
  Item.Caption := 'Save';
  Item.OnClick := @SaveBookmarks;
  FPopup.Items.Add(Item);
  Item := TMenuItem.Create(FPopup);
  Item.Caption := 'Rename bookmark...';
  Item.OnClick := @RenameBookmark;
  FPopup.Items.Add(Item);
  Item := TMenuItem.Create(FPopup);
  Item.Caption := 'Remove from bookmarks';
  Item.OnClick := @RemoveBookmark;
  FPopup.Items.Add(Item);
  FBackgroundPopup := TPopupMenu.Create(Self);
  FBackgroundPopup.OnMeasureItem := @MeasureBookmarkMenuItem;
  Item := TMenuItem.Create(FBackgroundPopup);
  Item.Caption := 'Save';
  Item.OnClick := @SaveBookmarks;
  FBackgroundPopup.Items.Add(Item);
  Item := TMenuItem.Create(FBackgroundPopup);
  Item.Caption := 'Refresh bookmarks';
  Item.OnClick := @RefreshBookmarks;
  FBackgroundPopup.Items.Add(Item);
  PopupMenu := FBackgroundPopup;
  Header.PopupMenu := FBackgroundPopup;
  FOperations.PopupMenu := FBackgroundPopup;
  FEmpty.PopupMenu := FBackgroundPopup;
  FFolderIcon := PixMapManager.GetFolderIcon(MulDiv(16, Screen.PixelsPerInch, 96), Color);
  FFileIcon := PixMapManager.GetThemeIcon('text-x-generic', MulDiv(16, Screen.PixelsPerInch, 96), False);
  FDriveIcon := PixMapManager.GetDefaultDriveIcon(MulDiv(16, Screen.PixelsPerInch, 96), Color);
  FDeviceIcon := PixMapManager.GetThemeIcon('computer', MulDiv(16, Screen.PixelsPerInch, 96), False);
  RefreshItems;
end;

destructor TBookmarksPane.Destroy;
begin
  FreeAndNil(FNativeDropTarget);
  FFolderIcon.Free;
  FFileIcon.Free;
  FDriveIcon.Free;
  FDeviceIcon.Free;
  FStore.Free;
  inherited Destroy;
end;

procedure TBookmarksPane.InitializeWnd;
begin
  inherited InitializeWnd;
  FNativeDropTarget := CreateDragDropTarget(Self);
  if Assigned(FNativeDropTarget) then
  begin
    FNativeDropTarget.FileNamesOnly := True;
    FNativeDropTarget.MaxFileCount := 1;
    FNativeDropTarget.RegisterEvents(@ExternalDragEnter, @ExternalDragOver,
      @ExternalDrop, @ExternalDragLeave);
  end;
end;

procedure TBookmarksPane.FinalizeWnd;
begin
  FreeAndNil(FNativeDropTarget);
  inherited FinalizeWnd;
end;

procedure TBookmarksPane.RefreshItems;
var
  I: Integer;
begin
  FList.Items.BeginUpdate;
  try
    FList.Clear;
    for I := 0 to FStore.Count - 1 do
    begin
      FList.Items.Add(FStore.DisplayNames[I]);
    end;
  finally
    FList.Items.EndUpdate;
  end;
  FList.ItemIndex := -1;
  FCurrentIndex := FStore.IndexOfPath(FCurrentFile);
  if FCurrentIndex < 0 then FCurrentIndex := FStore.IndexOfPath(FCurrentPath);
  if FList.Focused then FList.ItemIndex := FCurrentIndex;
  FHoverIndex := -1;
  FExportButton.Enabled := FStore.LoadError = '';
  FSaveButton.Enabled := (FStore.LoadError = '') and FStore.Modified;
  FPopup.Items[0].Enabled := FSaveButton.Enabled;
  FBackgroundPopup.Items[0].Enabled := FSaveButton.Enabled;
  if FStore.Modified then
  begin
    FTitle.Caption := 'Bookmarks *';
    FTitle.Hint := 'Unsaved changes. Use Save bookmarks to keep this list for future startups.';
  end
  else
  begin
    FTitle.Caption := 'Bookmarks';
    FTitle.Hint := 'The saved bookmarks list.';
  end;
  FTitle.ShowHint := True;
  FEmpty.Visible := FStore.Count = 0;
end;

procedure TBookmarksPane.DrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  TextRect: TRect;
  IconSize, Padding: Integer;
  ItemIcon: TBitmap;
begin
  FList.Canvas.Brush.Color := Color;
  FList.Canvas.Font.Assign(Font);
  if (FList.Focused and (Index = FList.ItemIndex)) or
     (not FList.Focused and (Index = FCurrentIndex)) then
  begin
    FList.Canvas.Brush.Color := gColors.FilePanel^.CursorColor;
    FList.Canvas.Font.Color := gColors.FilePanel^.CursorText;
  end
  else if Index = FHoverIndex then
  begin
    // The same theme blue, softened against the panel for transient hover.
    FList.Canvas.Brush.Color := RGBToColor(
      (Red(ColorToRGB(Color)) + Red(ColorToRGB(gColors.FilePanel^.CursorColor))) div 2,
      (Green(ColorToRGB(Color)) + Green(ColorToRGB(gColors.FilePanel^.CursorColor))) div 2,
      (Blue(ColorToRGB(Color)) + Blue(ColorToRGB(gColors.FilePanel^.CursorColor))) div 2);
    FList.Canvas.Font.Color := gColors.FilePanel^.CursorText;
  end;
  FList.Canvas.FillRect(ARect);
  IconSize := MulDiv(16, Screen.PixelsPerInch, 96);
  Padding := MulDiv(4, Screen.PixelsPerInch, 96);
  ItemIcon := FFolderIcon;
  case FStore.Kinds[Index] of
    bkFile, bkShellFile: ItemIcon := FFileIcon;
    bkDrive: ItemIcon := FDriveIcon;
    bkThisPC, bkShellFolder: ItemIcon := FDeviceIcon;
  end;
  if Assigned(ItemIcon) then
    FList.Canvas.StretchDraw(Rect(ARect.Left + Padding, ARect.Top + (ARect.Height - IconSize) div 2,
      ARect.Left + Padding + IconSize, ARect.Top + (ARect.Height - IconSize) div 2 + IconSize), ItemIcon);
  TextRect := Rect(ARect.Left + IconSize + Padding * 2, ARect.Top, ARect.Right - Padding, ARect.Bottom);
  DrawText(FList.Canvas.Handle, PChar(FList.Items[Index]), -1, TextRect, DT_SINGLELINE or DT_VCENTER or DT_END_ELLIPSIS or DT_NOPREFIX);
  if (FInsertionIndex = Index) or ((FInsertionIndex = FStore.Count) and (Index = FStore.Count - 1)) then
  begin
    FList.Canvas.Pen.Color := gColors.FilePanel^.CursorColor;
    FList.Canvas.Pen.Width := 2;
    if FInsertionIndex = Index then
      FList.Canvas.Line(ARect.Left, ARect.Top, ARect.Right, ARect.Top)
    else
      FList.Canvas.Line(ARect.Left, ARect.Bottom - 1, ARect.Right, ARect.Bottom - 1);
    FList.Canvas.Pen.Width := 1;
  end;
end;

procedure TBookmarksPane.DrawBookmarkIcon(Sender: TObject);
var
  Icon: TPaintBox;
begin
  Icon := TPaintBox(Sender);
  Icon.Canvas.Brush.Color := gColors.FilePanel^.CursorColor;
  Icon.Canvas.Pen.Color := gColors.FilePanel^.ForeColor;
  Icon.Canvas.Polygon([Classes.Point(Icon.Width div 4, 1),
    Classes.Point(Icon.Width * 3 div 4, 1),
    Classes.Point(Icon.Width * 3 div 4, Icon.Height - 2),
    Classes.Point(Icon.Width div 2, Icon.Height * 2 div 3),
    Classes.Point(Icon.Width div 4, Icon.Height - 2)]);
end;

procedure TBookmarksPane.ApplyToolbarStyle;
begin
  FOperations.Constraints.MinHeight := MulDiv(20, Screen.PixelsPerInch, 96);
  FOperations.Flat := gToolBarFlat;
  FOperations.GlyphSize := gToolBarIconSize;
  FOperations.ReloadIcons;
  FOperations.ShowCaptions := False;
  FOperations.SetButtonSize(gToolBarButtonSize, gToolBarButtonSize);
end;

procedure TBookmarksPane.MatchHeaderHeight(AHeight: Integer);
var
  IconSize, Padding: Integer;
begin
  // Apply after parenting/DPI autoscaling; menu metrics are already scaled.
  FHeader.Height := AHeight;
  Padding := MulDiv(6, Screen.PixelsPerInch, 96);
  IconSize := Min(MulDiv(16, Screen.PixelsPerInch, 96), Max(1, AHeight - 2));
  FHeaderIcon.SetBounds(Padding, (AHeight - IconSize) div 2, IconSize, IconSize);
  FTitle.Left := Padding * 2 + IconSize;
  FTitle.Top := (AHeight - FTitle.Height) div 2;
end;

function TBookmarksPane.LoadOperationGlyph(Item: TKASToolItem; IconSize: Integer; Background: TColor): TBitmap;
begin
  Result := PixMapManager.LoadBitmapEnhanced(TKASNormalItem(Item).Icon, IconSize, True, Background, nil);
end;

procedure TBookmarksPane.OperationClick(Sender: TObject);
begin
  if Sender = FSaveButton then SaveBookmarks(Sender)
  else if Sender = FExportButton then ExportBookmarks(Sender) else ImportBookmarks(Sender);
end;

procedure TBookmarksPane.SaveBookmarks(Sender: TObject);
begin
  try
    FStore.Save;
    RefreshItems;
  except
    on E: Exception do MessageDlg('Save bookmarks', E.Message + LineEnding +
      'The current list is still unsaved.', mtError, [mbOK], 0);
  end;
end;

procedure TBookmarksPane.SetCurrentFolder(const Path: String; const ActiveFile: String);
var
  Index: Integer;
begin
  // RefreshItems recomputes this index whenever the list changes. Repeated
  // selection/layout notifications with the same target need no path lookup.
  if (FCurrentPath = Path) and (FCurrentFile = ActiveFile) then Exit;
  FCurrentPath := Path;
  FCurrentFile := ActiveFile;
  Index := FStore.IndexOfPath(ActiveFile);
  if Index < 0 then Index := FStore.IndexOfPath(Path);
  if Index = FCurrentIndex then Exit;
  FCurrentIndex := Index;
  FList.Invalidate;
end;

procedure TBookmarksPane.ExportBookmarks(Sender: TObject);
var
  Dialog: TSaveDialog;
begin
  Dialog := TSaveDialog.Create(Self);
  try
    Dialog.Title := 'Export Fantaz Bookmarks';
    Dialog.DefaultExt := FolderBookmarksExtension;
    Dialog.Filter := 'Fantaz Bookmarks (*.' + FolderBookmarksExtension + ')|*.' + FolderBookmarksExtension;
    Dialog.FileName := 'Fantaz Bookmarks.' + FolderBookmarksExtension;
    Dialog.Options := Dialog.Options + [ofOverwritePrompt, ofPathMustExist];
    if Dialog.Execute then
    try
      FStore.ExportToFile(Dialog.FileName);
    except
      on E: Exception do MessageDlg('Export bookmarks', E.Message, mtError, [mbOK], 0);
    end;
  finally
    Dialog.Free;
  end;
end;

procedure TBookmarksPane.ImportBookmarks(Sender: TObject);
var
  Dialog: TOpenDialog;
  Added: Integer;
begin
  Dialog := TOpenDialog.Create(Self);
  try
    Dialog.Title := 'Import Fantaz Bookmarks';
    Dialog.DefaultExt := FolderBookmarksExtension;
    Dialog.Filter := 'Fantaz Bookmarks (*.' + FolderBookmarksExtension + ')|*.' + FolderBookmarksExtension;
    Dialog.Options := Dialog.Options + [ofFileMustExist, ofPathMustExist];
    if Dialog.Execute then
    try
      Added := FStore.ImportFromFile(Dialog.FileName);
      RefreshItems;
      MessageDlg('Import bookmarks', Format('%d bookmark(s) added. Use Save bookmarks to keep changes for future startups.', [Added]), mtInformation, [mbOK], 0);
    except
      on E: Exception do MessageDlg('Import bookmarks', E.Message, mtError, [mbOK], 0);
    end;
  finally
    Dialog.Free;
  end;
end;

procedure TBookmarksPane.ListMouseLeave(Sender: TObject);
begin
  FHoverIndex := -1;
  FList.Hint := '';
  FList.Invalidate;
end;

procedure TBookmarksPane.ListMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FMouseStart := Classes.Point(X, Y);
  FDragIndex := FList.ItemAtPos(FMouseStart, True);
  FDragged := False;
end;

procedure TBookmarksPane.ListMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  Index: Integer;
begin
  Index := FList.ItemAtPos(Classes.Point(X, Y), True);
  if FHoverIndex <> Index then
  begin
    FHoverIndex := Index;
    FList.Invalidate;
  end;
  if (Index >= 0) and (Index < FStore.Count) then FList.Hint := FStore[Index] else FList.Hint := '';
  if (ssLeft in Shift) and (FDragIndex >= 0) and not FDragged and
     ((Abs(X - FMouseStart.X) > 5) or (Abs(Y - FMouseStart.Y) > 5)) then
  begin
    FDragged := True;
    FList.BeginDrag(False);
  end;
end;

procedure TBookmarksPane.ListMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Index: Integer;
begin
  Index := FList.ItemAtPos(Classes.Point(X, Y), True);
  if (Index < 0) or (Index >= FStore.Count) then Exit;
  if (Button = mbLeft) and not FDragged and (Index = FDragIndex) then OpenFolder(Index);
end;

procedure TBookmarksPane.ListContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
var
  Index: Integer;
  P: TPoint;
begin
  if (MousePos.X = -1) and (MousePos.Y = -1) then
  begin
    Index := FList.ItemIndex;
    MousePos := Classes.Point(4, 4);
    if Index >= 0 then MousePos.Y := FList.ItemRect(Index).Bottom;
  end
  else
    Index := FList.ItemAtPos(MousePos, True);
  P := FList.ClientToScreen(MousePos);
  Handled := True;
  if (Index >= 0) and (Index < FStore.Count) then
  begin
    FContextIndex := Index;
    FPopup.PopupComponent := FList;
    FPopup.PopUp(P.X, P.Y);
  end
  else
  begin
    FBackgroundPopup.PopupComponent := FList;
    FBackgroundPopup.PopUp(P.X, P.Y);
  end;
end;

procedure TBookmarksPane.MeasureBookmarkMenuItem(Sender: TObject; ACanvas: TCanvas; var AWidth, AHeight: Integer);
var
  PreviousFont: TFont;
  DPI: Integer;
begin
  if TMenuItem(Sender).IsLine then Exit;
  DPI := Font.PixelsPerInch;
  if Assigned(GetParentForm(Self)) then DPI := GetParentForm(Self).PixelsPerInch;
  // The dark popup renderer draws with the system menu font. Measure that
  // font explicitly rather than trusting undersized theme text extents.
  PreviousFont := TFont.Create;
  try
    PreviousFont.Assign(ACanvas.Font);
    ACanvas.Font.Assign(Screen.MenuFont);
    ACanvas.Font.Height := MulDiv(ACanvas.Font.Height, DPI, Screen.PixelsPerInch);
    // Include the check/icon gutter and breathing room at both text edges.
    AWidth := Max(AWidth, ACanvas.TextWidth(StripHotKey(TMenuItem(Sender).Caption)) + MulDiv(56, DPI, 96));
    AHeight := Max(AHeight, ACanvas.TextHeight('Wg') + MulDiv(6, DPI, 96));
  finally
    ACanvas.Font.Assign(PreviousFont);
    PreviousFont.Free;
  end;
end;

procedure TBookmarksPane.RefreshBookmarks(Sender: TObject);
begin
  try
    FStore.Load;
    FEmpty.Caption := 'Right-click a folder and choose Add to bookmarks.';
    RefreshItems;
  except
    on E: Exception do
    begin
      FExportButton.Enabled := False;
      FSaveButton.Enabled := False;
      FPopup.Items[0].Enabled := False;
      FBackgroundPopup.Items[0].Enabled := False;
      FEmpty.Caption := 'Bookmarks could not be loaded. The saved list has been preserved.';
      MessageDlg('Refresh bookmarks', E.Message + LineEnding +
        'The displayed bookmarks have been kept.', mtError, [mbOK], 0);
    end;
  end;
end;

procedure TBookmarksPane.OpenFolder(Index: Integer);
var KeepFocus: Boolean;
begin
  if (Index < 0) or (Index >= FStore.Count) then Exit;
  FList.ItemIndex := Index;
  KeepFocus := FList.Focused;
  ActivateBookmark(Index);
  // Opening in the fixed left pane must still allow F2/arrow navigation in
  // the bookmark list that initiated it. Direct external activation is unchanged.
  if KeepFocus and FList.CanFocus then FList.SetFocus;
end;

procedure TBookmarksPane.ActivateBookmark(Index: Integer);
var Target: TBookmarkTarget;
begin
  if (Index < 0) or (Index >= FStore.Count) then Exit;
  Target.Path := FStore[Index];
  Target.Name := FStore.DisplayNames[Index];
  Target.Kind := FStore.Kinds[Index];
  if ((Target.Kind = bkFolder) and not DirectoryExistsUTF8(Target.Path)) or
     ((Target.Kind = bkFile) and not FileExistsUTF8(Target.Path)) then
  begin
    MessageDlg('Bookmark unavailable', 'This bookmarked item is currently unavailable:' + LineEnding + Target.Path, mtInformation, [mbOK], 0);
    Exit;
  end;
  if Assigned(FOnOpenTarget) then FOnOpenTarget(Target);
end;

function TBookmarksPane.InsertionAt(Y: Integer): Integer;
var
  Index: Integer;
  R: TRect;
begin
  Index := FList.ItemAtPos(Classes.Point(2, Y), True);
  if Index < 0 then
  begin
    if Y < 0 then Exit(0) else Exit(FStore.Count);
  end;
  R := FList.ItemRect(Index);
  Result := Index;
  if Y >= (R.Top + R.Bottom) div 2 then Inc(Result);
end;

procedure TBookmarksPane.ClearDropFeedback;
begin
  FIncomingSource := nil;
  FIncomingAllowed := False;
  FIncomingTarget := Default(TBookmarkTarget);
  ClearDropIndicator;
end;

procedure TBookmarksPane.ClearDropIndicator;
begin
  if FInsertionIndex <> -1 then
  begin
    FInsertionIndex := -1;
    FList.Invalidate;
  end;
end;

procedure TBookmarksPane.CaptureDropSource(Source: TObject);
var View: TFileView; AFile: TFile;
begin
  FIncomingSource := Source;
  FIncomingAllowed := False;
  if FStore.LoadError <> '' then Exit;
  if not (Source is TWinControl) or not (TWinControl(Source).Parent is TFileView) then Exit;
  View := TFileView(TWinControl(Source).Parent);
  AFile := View.CloneSingleSelectedOrActiveFile;
  try
    FIncomingAllowed := TryBookmarkTarget(View.FileSource, AFile, FIncomingTarget) and
      (FIncomingTarget.Kind in [bkFile, bkFolder, bkShellFile, bkShellFolder]);
  finally AFile.Free; end;
end;

procedure TBookmarksPane.UpdateDropFeedback(Y: Integer);
var Index: Integer;
begin
  Index := InsertionAt(Y);
  if (FInsertionIndex <> Index) or (FHoverIndex <> -1) then
  begin
    FInsertionIndex := Index;
    FHoverIndex := -1;
    FList.Invalidate;
  end;
  if Y < FList.ItemHeight then FList.TopIndex := Max(0, FList.TopIndex - 1)
  else if Y > FList.ClientHeight - FList.ItemHeight then
    FList.TopIndex := Min(Max(0, FStore.Count - 1), FList.TopIndex + 1);
end;

procedure TBookmarksPane.AddDropTarget(const Target: TBookmarkTarget; Y: Integer);
var Position: Integer;
begin
  Position := InsertionAt(Y);
  // Reuse validation, deduplication, ordering and explicit Save. One UI refresh
  // after the committed in-memory edit; duplicates retain their custom labels.
  if FStore.AddTarget(Target) then
  begin
    FStore.Move(FStore.Count - 1, Position);
    RefreshItems;
  end;
end;

procedure TBookmarksPane.ListDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
var Point: TPoint;
begin
  Accept := False;
  if Source = FList then Accept := FDragIndex >= 0
  else
  begin
    if (Source <> FIncomingSource) or (State = dsDragEnter) then CaptureDropSource(Source);
    Accept := FIncomingAllowed;
  end;
  // LCL sends dsDragLeave immediately before an accepted drop. Clear drawing
  // only here; retain both acceptance and the snapshot until Drop/EndDrag.
  if State = dsDragLeave then
  begin
    ClearDropIndicator;
    Exit;
  end;
  if not Accept then Exit;
  Point := FList.ScreenToClient(TControl(Sender).ClientToScreen(Classes.Point(X, Y)));
  UpdateDropFeedback(Point.Y);
end;

procedure TBookmarksPane.ListDragDrop(Sender, Source: TObject; X, Y: Integer);
var Point: TPoint;
begin
  Point := FList.ScreenToClient(TControl(Sender).ClientToScreen(Classes.Point(X, Y)));
  try
    if Source = FList then
    begin
      FStore.Move(FDragIndex, InsertionAt(Point.Y));
      RefreshItems;
    end
    else if (Source = FIncomingSource) and FIncomingAllowed then
      AddDropTarget(FIncomingTarget, Point.Y);
  except
    on E: Exception do MessageDlg('Bookmarks', E.Message, mtError, [mbOK], 0);
  end;
  ClearDropFeedback;
end;

function TBookmarksPane.ExternalDragEnter(var Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
begin
  ClearDropFeedback;
  if Assigned(ExternalDragSourceControl) then CaptureDropSource(ExternalDragSourceControl);
  Result := ExternalDragOver(Effect, ScreenPoint);
end;

function TBookmarksPane.ExternalDragOver(var Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
begin
  Result := (FStore.LoadError = '') and
    (not Assigned(ExternalDragSourceControl) or FIncomingAllowed);
  if Result then
  begin
    Effect := DropLinkEffect;
    UpdateDropFeedback(FList.ScreenToClient(ScreenPoint).Y);
  end
  else Effect := DropNoEffect;
end;

function TBookmarksPane.ExternalDrop(const FileNames: TStringList; Effect: TDropEffect; ScreenPoint: TPoint): Boolean;
var AFile: TFile; Target: TBookmarkTarget; SourceFS: IFileSource;
begin
  Result := False;
  try
    if not Assigned(FileNames) or (FileNames.Count <> 1) then Exit;
    try
      if Assigned(ExternalDragSourceControl) then
      begin
        if not FIncomingAllowed then Exit;
        Target := FIncomingTarget;
      end
      else
      begin
        if not FilenameIsAbsolute(FileNames[0]) or (Pos(#0, FileNames[0]) > 0) then Exit;
        AFile := TFileSystemFileSource.CreateFileFromFile(FileNames[0]);
        try
          SourceFS := TFileSystemFileSource.GetFileSource;
          if not TryBookmarkTarget(SourceFS, AFile, Target) or
             not (Target.Kind in [bkFile, bkFolder]) then Exit;
        finally SourceFS := nil; AFile.Free; end;
      end;
      AddDropTarget(Target, FList.ScreenToClient(ScreenPoint).Y);
      Result := True;
    except
      // Unavailable/stale external paths are rejected without an operation or
      // a modal dialog inside Windows' synchronous OLE drop callback.
      on E: Exception do Result := False;
    end;
  finally ClearDropFeedback; end;
end;

function TBookmarksPane.ExternalDragLeave: Boolean;
begin
  ClearDropFeedback;
  Result := True;
end;

procedure TBookmarksPane.ListEndDrag(Sender, Target: TObject; X, Y: Integer);
begin
  FInsertionIndex := -1;
  FDragIndex := -1;
  FHoverIndex := -1;
  FList.Invalidate;
end;

procedure TBookmarksPane.RenameBookmark(Sender: TObject);
var
  BookmarkName: String;
  TopIndex, Index: Integer;
begin
  if (FContextIndex < 0) or (FContextIndex >= FStore.Count) then Exit;
  Index := FContextIndex;
  BookmarkName := FStore.DisplayNames[Index];
  if not InputQuery('Rename bookmark', 'Bookmark name (the target stays unchanged):', BookmarkName) then Exit;
  try
    TopIndex := FList.TopIndex;
    FStore.Rename(Index, BookmarkName);
    RefreshItems;
    FList.ItemIndex := Index;
    FList.TopIndex := TopIndex;
  except
    on E: Exception do MessageDlg('Rename bookmark', E.Message, mtError, [mbOK], 0);
  end;
end;

function TBookmarksPane.RenameFocusedItem: Boolean;
var Form: TCustomForm;
begin
  Form := GetParentForm(Self);
  Result := Assigned(Form) and ContainsControl(Form.ActiveControl);
  if not Result then Exit;
  FContextIndex := FList.ItemIndex;
  if FContextIndex < 0 then FContextIndex := FCurrentIndex;
  // Consume the rename command even with an empty list, never fall through
  // to renaming a file in the previously active file pane.
  RenameBookmark(Self);
end;

procedure TBookmarksPane.ListFocusChanged(Sender: TObject);
begin
  if FList.Focused and (FList.ItemIndex < 0) then FList.ItemIndex := FCurrentIndex;
  FList.Invalidate;
end;

procedure TBookmarksPane.RemoveBookmark(Sender: TObject);
begin
  try
    FStore.Remove(FContextIndex);
    RefreshItems;
  except
    on E: Exception do MessageDlg('Bookmarks', E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TBookmarksPane.ListKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    OpenFolder(FList.ItemIndex);
    Key := 0;
  end;
end;

procedure TBookmarksPane.AddFolder(const Path: String);
begin
  FStore.Add(Path);
  RefreshItems;
end;

procedure TBookmarksPane.AddTarget(const Target: TBookmarkTarget);
begin
  FStore.AddTarget(Target);
  RefreshItems;
end;

procedure TBookmarksPane.TogglePane;
begin
  Visible := not Visible;
  SavePreferences;
end;

procedure TBookmarksPane.SavePreferences;
begin
  if FStore.LoadError = '' then
    FStore.SavePreferences(Visible, MulDiv(Width, 96, Screen.PixelsPerInch));
end;

end.
