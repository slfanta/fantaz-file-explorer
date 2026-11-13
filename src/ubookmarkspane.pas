unit uBookmarksPane;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, Controls, ExtCtrls, StdCtrls, Graphics, Menus,
  uFolderBookmarks;

type
  TBookmarkFolderEvent = procedure(const Path: String) of object;

  TBookmarksPane = class(TPanel)
  private
    FStore: TFolderBookmarks;
    FList: TListBox;
    FEmpty: TLabel;
    FPopup: TPopupMenu;
    FContextIndex, FDragIndex, FInsertionIndex: Integer;
    FMouseStart: TPoint;
    FDragged: Boolean;
    FFolderIcon: TBitmap;
    FOnOpenFolder: TBookmarkFolderEvent;
    procedure RefreshItems;
    procedure DrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure ListMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ListMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure ListMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ListDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure ListDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure ListEndDrag(Sender, Target: TObject; X, Y: Integer);
    procedure RemoveBookmark(Sender: TObject);
    procedure ListKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    function InsertionAt(Y: Integer): Integer;
    procedure OpenFolder(Index: Integer);
  public
    constructor Create(AOwner: TComponent; const FileName: String); reintroduce;
    destructor Destroy; override;
    procedure AddFolder(const Path: String);
    procedure TogglePane;
    procedure SavePreferences;
    property OnOpenFolder: TBookmarkFolderEvent read FOnOpenFolder write FOnOpenFolder;
  end;

implementation

uses Forms, LCLType, LCLIntf, Math, Dialogs, LazFileUtils, uGlobs,
  uPixmapManager;

constructor TBookmarksPane.Create(AOwner: TComponent; const FileName: String);
var
  Title: TLabel;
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

  Title := TLabel.Create(Self);
  Title.Parent := Self;
  Title.Align := alTop;
  Title.Caption := 'Bookmarks';
  Title.BorderSpacing.Around := MulDiv(6, Screen.PixelsPerInch, 96);
  Title.Font.Style := [fsBold];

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
  FList.OnMouseUp := @ListMouseUp;
  FList.OnDragOver := @ListDragOver;
  FList.OnDragDrop := @ListDragDrop;
  FList.OnEndDrag := @ListEndDrag;
  FList.OnKeyDown := @ListKeyDown;
  FList.ShowHint := True;

  FEmpty := TLabel.Create(Self);
  FEmpty.Parent := Self;
  FEmpty.Align := alTop;
  FEmpty.WordWrap := True;
  FEmpty.BorderSpacing.Around := MulDiv(6, Screen.PixelsPerInch, 96);
  FEmpty.Caption := 'Right-click a folder and choose Add to bookmarks.';
  FEmpty.Font.Assign(Font);
  if FStore.LoadError <> '' then FEmpty.Caption := 'Bookmarks could not be loaded. The saved list has been preserved.';

  FPopup := TPopupMenu.Create(Self);
  Item := TMenuItem.Create(FPopup);
  Item.Caption := 'Remove from bookmarks';
  Item.OnClick := @RemoveBookmark;
  FPopup.Items.Add(Item);
  FFolderIcon := PixMapManager.GetFolderIcon(MulDiv(16, Screen.PixelsPerInch, 96), Color);
  RefreshItems;
end;

destructor TBookmarksPane.Destroy;
begin
  FFolderIcon.Free;
  FStore.Free;
  inherited Destroy;
end;

procedure TBookmarksPane.RefreshItems;
var
  I: Integer;
  DisplayName: String;
begin
  FList.Items.BeginUpdate;
  try
    FList.Clear;
    for I := 0 to FStore.Count - 1 do
    begin
      DisplayName := ExtractFileName(ExcludeTrailingPathDelimiter(FStore[I]));
      if DisplayName = '' then DisplayName := FStore[I];
      FList.Items.Add(DisplayName);
    end;
  finally
    FList.Items.EndUpdate;
  end;
  FList.ItemIndex := -1;
  FEmpty.Visible := FStore.Count = 0;
end;

procedure TBookmarksPane.DrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  TextRect: TRect;
  IconSize, Padding: Integer;
begin
  FList.Canvas.Brush.Color := Color;
  FList.Canvas.FillRect(ARect);
  FList.Canvas.Font.Assign(Font);
  IconSize := MulDiv(16, Screen.PixelsPerInch, 96);
  Padding := MulDiv(4, Screen.PixelsPerInch, 96);
  if Assigned(FFolderIcon) then
    FList.Canvas.StretchDraw(Rect(ARect.Left + Padding, ARect.Top + (ARect.Height - IconSize) div 2,
      ARect.Left + Padding + IconSize, ARect.Top + (ARect.Height - IconSize) div 2 + IconSize), FFolderIcon);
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
  P: TPoint;
begin
  Index := FList.ItemAtPos(Classes.Point(X, Y), True);
  if (Index < 0) or (Index >= FStore.Count) then Exit;
  if Button = mbRight then
  begin
    FContextIndex := Index;
    P := FList.ClientToScreen(Classes.Point(X, Y));
    FPopup.PopUp(P.X, P.Y);
  end
  else if (Button = mbLeft) and not FDragged and (Index = FDragIndex) then OpenFolder(Index);
end;

procedure TBookmarksPane.OpenFolder(Index: Integer);
begin
  if (Index < 0) or (Index >= FStore.Count) then Exit;
  if not DirectoryExistsUTF8(FStore[Index]) then
  begin
    MessageDlg('Folder unavailable', 'This bookmarked folder is currently unavailable:' + LineEnding + FStore[Index], mtInformation, [mbOK], 0);
    Exit;
  end;
  if Assigned(FOnOpenFolder) then FOnOpenFolder(FStore[Index]);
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

procedure TBookmarksPane.ListDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Accept := (Source = FList) and (FDragIndex >= 0);
  if not Accept then Exit;
  if State = dsDragLeave then FInsertionIndex := -1 else FInsertionIndex := InsertionAt(Y);
  if Y < FList.ItemHeight then FList.TopIndex := Max(0, FList.TopIndex - 1)
  else if Y > FList.ClientHeight - FList.ItemHeight then
    FList.TopIndex := Min(Max(0, FStore.Count - 1), FList.TopIndex + 1);
  FList.Invalidate;
end;

procedure TBookmarksPane.ListDragDrop(Sender, Source: TObject; X, Y: Integer);
begin
  if Source <> FList then Exit;
  try
    FStore.Move(FDragIndex, InsertionAt(Y));
    RefreshItems;
  except
    on E: Exception do MessageDlg('Bookmarks', E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TBookmarksPane.ListEndDrag(Sender, Target: TObject; X, Y: Integer);
begin
  FInsertionIndex := -1;
  FDragIndex := -1;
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
