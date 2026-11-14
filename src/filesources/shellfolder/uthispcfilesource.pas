unit uThisPCFileSource;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uVirtualFileSource, uFileSource, uFile,
  uFileProperty, uFileSourceProperty, uFileSourceOperation,
  uFileSourceOperationTypes;

type
  { A directory of drive links. All navigation uses the normal file-source stack;
    volumes themselves deliberately have no destructive file operations. }
  TThisPCFileSource = class(TVirtualFileSource)
  private
    FUIHandler: TFileSourceUIHandler;
  protected
    function SetCurrentWorkingDirectory(NewDir: String): Boolean; override;
  public
    destructor Destroy; override;
    class function IsSupportedPath(const Path: String): Boolean; override;
    class function CreateFile(const APath: String): TFile; override;
    class function GetMainIcon(out Path: String): Boolean; override;
    function GetRootDir(Path: String): String; override;
    function IsPathAtRoot(Path: String): Boolean; override;
    function GetParentDir(Path: String): String; override;
    function GetFileSystem: String; override;
    function GetDisplayFileName(AFile: TFile): String; override;
    function GetRealPath(const Path: String): String; override;
    function GetProperties: TFileSourceProperties; override;
    function GetOperationsTypes: TFileSourceOperationTypes; override;
    function GetSupportedFileProperties: TFilePropertiesTypes; override;
    function FileSystemEntryExists(const Path: String;
      const Options: TFileSourceExistsOptions): TFileSourceExistsResult; override;
    function GetDefaultView(out DefaultView: TFileSourceFields): Boolean; override;
    function GetUIHandler: TFileSourceUIHandler; override;
    function CreateListOperation(TargetPath: String): TFileSourceOperation; override;
  end;

implementation

uses
  Windows, Graphics, Types, Variants, Forms, Math, LCLIntf, LCLType, uPixmapManager, uThisPCPath, uDriveSpace,
  uFileSourceListOperation;

const
  SpaceFields: array[0..2] of String = (
    'Plugin(FS).THISPC_CAPACITY{}', 'Plugin(FS).THISPC_FREE{}', 'Plugin(FS).THISPC_USED{}');

type
  { Keep raw 64-bit numbers for sorting; format them only for display. File
    properties have their own cloning contract, unlike extra fields on TFile. }
  TDriveSpaceProperty = class(TFileVariantProperty)
    function Clone: TFileVariantProperty; override;
    function Format(Formatter: IFilePropertyFormatter): String; override;
  end;

  TThisPCListOperation = class(TFileSourceListOperation)
    procedure MainExecute; override;
  end;

  TThisPCUIHandler = class(TFileSourceUIHandler)
  private
    FDriveIcon: Graphics.TBitmap;
  public
    destructor Destroy; override;
    function GetPreferredRowHeight(PixelsPerInch: Integer): Integer; override;
    function GetDefaultSortFunction: String; override;
    procedure draw(var Params: TFileSourceUIParams); override;
    function click(var Params: TFileSourceUIParams): Boolean; override;
  end;

function TDriveSpaceProperty.Clone: TFileVariantProperty;
begin
  Result := TDriveSpaceProperty.Create;
  CloneTo(Result);
end;

function TDriveSpaceProperty.Format(Formatter: IFilePropertyFormatter): String;
begin
  if VarIsEmpty(Value) then Result := 'Unavailable'
  else Result := SpaceText(QWord(Int64(Value)));
end;

procedure TThisPCListOperation.MainExecute;
var
  Mask: DWORD;
  Letter: Char;
  Root: UnicodeString;
  VolumeName, FileSystemName: array[0..MAX_PATH] of WideChar;
  DriveType, I: Integer;
  Info: TDriveSpaceInfo;
  AFile: TFile;
  Prop: TDriveSpaceProperty;
  LabelText: String;
begin
  FFiles := TFiles.Create(ThisPCPath);
  Mask := GetLogicalDrives;
  for Letter := 'A' to 'Z' do
  begin
    CheckOperationState;
    if (Mask and (DWORD(1) shl (Ord(Letter) - Ord('A')))) = 0 then Continue;
    Info := Default(TDriveSpaceInfo);
    Info.Path := Letter + ':\';
    Root := UTF8Decode(Info.Path);
    DriveType := GetDriveTypeW(PWideChar(Root));
    // Enumeration runs on the existing file-list worker. Do not wake optical
    // media or contact network servers just to display this directory.
    Info.QuerySpace := (DriveType in [DRIVE_FIXED, DRIVE_RAMDISK]) or
      ((DriveType = DRIVE_REMOVABLE) and not (Letter in ['A', 'B']));
    QueryDriveSpace(Info);
    LabelText := '';
    FileSystemName[0] := #0;
    if Info.Available and GetVolumeInformationW(PWideChar(Root), VolumeName,
      Length(VolumeName), nil, nil, nil, FileSystemName, Length(FileSystemName)) then
      LabelText := UTF8Encode(UnicodeString(VolumeName));
    if LabelText = '' then
      case DriveType of
        DRIVE_REMOVABLE: LabelText := 'Removable Disk';
        DRIVE_REMOTE: LabelText := 'Network Drive';
        DRIVE_CDROM: LabelText := 'Optical Drive';
        else LabelText := 'Local Disk';
      end;
    AFile := TThisPCFileSource.CreateFile(ThisPCPath);
    AFile.Name := Letter + ':';
    AFile.CommentProperty.Value := LabelText + ' (' + AFile.Name + ')';
    AFile.TypeProperty.Value := UTF8Encode(UnicodeString(FileSystemName));
    AFile.Attributes := FILE_ATTRIBUTE_DIRECTORY;
    AFile.LinkProperty.LinkTo := Info.Path;
    AFile.IsLinkToDirectory := True;
    AFile.Size := Info.Total;
    AFile.SizeProperty.IsValid := Info.Available;
    for I := 0 to High(SpaceFields) do
    begin
      Prop := TDriveSpaceProperty.Create(SpaceFields[I]);
      if Info.Available then
        case I of
          0: Prop.Value := Int64(Info.Total);
          1: Prop.Value := Int64(Info.Free);
          2: Prop.Value := Int64(Info.Total - Info.Free);
        end;
      AFile.Properties[TFilePropertyType(Ord(fpVariant) + I)] := Prop;
    end;
    FFiles.Add(AFile);
  end;
end;

destructor TThisPCFileSource.Destroy;
begin
  FUIHandler.Free;
  inherited Destroy;
end;

class function TThisPCFileSource.IsSupportedPath(const Path: String): Boolean;
begin
  Result := IsThisPCPath(Path) or
    (SameText(Copy(Path, 1, Length(ThisPCPath)), ThisPCPath) and
     IsDriveRootPath(Copy(Path, Length(ThisPCPath) + 1, MaxInt)));
end;

class function TThisPCFileSource.CreateFile(const APath: String): TFile;
begin
  Result := TFile.Create(APath);
  Result.AttributesProperty := TFileAttributesProperty.CreateOSAttributes;
  Result.SizeProperty := TFileSizeProperty.Create;
  Result.LinkProperty := TFileLinkProperty.Create;
  Result.CommentProperty := TFileCommentProperty.Create;
  Result.TypeProperty := TFileTypeProperty.Create;
end;

class function TThisPCFileSource.GetMainIcon(out Path: String): Boolean;
begin
  Path := '%SystemRoot%\System32\shell32.dll,15';
  Result := True;
end;

function TThisPCFileSource.SetCurrentWorkingDirectory(NewDir: String): Boolean;
begin
  Result := IsThisPCPath(NewDir);
end;

function TThisPCFileSource.GetRootDir(Path: String): String;
begin
  Result := ThisPCPath;
end;

function TThisPCFileSource.IsPathAtRoot(Path: String): Boolean;
begin
  Result := IsThisPCPath(Path);
end;

function TThisPCFileSource.GetParentDir(Path: String): String;
begin
  Result := '';
end;

function TThisPCFileSource.GetFileSystem: String;
begin
  Result := ThisPCViewFileSystem;
end;

function TThisPCFileSource.GetDisplayFileName(AFile: TFile): String;
begin
  if AFile.IsNameValid and (AFile.CommentProperty.Value <> '') then
    Result := AFile.CommentProperty.Value
  else Result := inherited GetDisplayFileName(AFile);
end;

function TThisPCFileSource.GetRealPath(const Path: String): String;
var
  Drive: String;
begin
  Result := Path;
  if SameText(Copy(Path, 1, Length(ThisPCPath)), ThisPCPath) then
  begin
    Drive := Copy(Path, Length(ThisPCPath) + 1, MaxInt);
    if IsDriveRootPath(Drive) then Result := UpCase(Drive[1]) + ':\';
  end;
end;

function TThisPCFileSource.GetProperties: TFileSourceProperties;
begin
  Result := [fspVirtual, fspNoneParent, fspDefaultView, fspDontChangePath, fspLinksToLocalFiles, fspSaveableLoadable];
end;

function TThisPCFileSource.GetOperationsTypes: TFileSourceOperationTypes;
begin
  Result := [fsoList];
end;

function TThisPCFileSource.GetSupportedFileProperties: TFilePropertiesTypes;
begin
  Result := inherited GetSupportedFileProperties + [fpAttributes, fpSize, fpLink,
    fpComment, fpType, fpVariant, TFilePropertyType(Ord(fpVariant) + 1), TFilePropertyType(Ord(fpVariant) + 2)];
end;

function TThisPCFileSource.FileSystemEntryExists(const Path: String;
  const Options: TFileSourceExistsOptions): TFileSourceExistsResult;
begin
  Result := TFileSourceExistsResult.notExist;
  if (TFileSourceExistsOption.needDir in Options) and IsThisPCPath(Path) then
    Result := TFileSourceExistsResult.exists;
end;

function TThisPCFileSource.GetDefaultView(out DefaultView: TFileSourceFields): Boolean;
begin
  // One flexible grid column: the source's row renderer owns its layout.
  SetLength(DefaultView, 1);
  DefaultView[0].Header := 'Drives';
  DefaultView[0].Width := 100;
  DefaultView[0].Content := '[DC().GETFILENAME{}]';
  DefaultView[0].Align := taLeftJustify;
  Result := True;
end;

function TThisPCFileSource.GetUIHandler: TFileSourceUIHandler;
begin
  if not Assigned(FUIHandler) then FUIHandler := TThisPCUIHandler.Create;
  Result := FUIHandler;
end;

function TThisPCFileSource.CreateListOperation(TargetPath: String): TFileSourceOperation;
begin
  Result := TThisPCListOperation.Create(Self, TargetPath);
end;

destructor TThisPCUIHandler.Destroy;
begin
  FDriveIcon.Free;
  inherited Destroy;
end;

function TThisPCUIHandler.GetPreferredRowHeight(PixelsPerInch: Integer): Integer;
begin
  Result := MulDiv(42, PixelsPerInch, 96);
end;

function TThisPCUIHandler.GetDefaultSortFunction: String;
begin
  Result := 'DC().GETFILELINKTO{}'; // C:\, D:\ ... regardless of volume labels.
end;

procedure TThisPCUIHandler.draw(var Params: TFileSourceUIParams);
var
  Canvas: TCanvas;
  Bar, TextRect, IconRect: TRect;
  AFile: TFile;
  FreeProperty: TFileVariantProperty;
  OldFontName: String;
  OldFontSize: Integer;
  OldFontStyle: TFontStyles;
  OldBrushColor: TColor;
  OldBrushStyle: TBrushStyle;
  Padding, IconSize, NameLeft, DetailLeft, Gap, PPI, TextHeight: Integer;
  Detail: String;
  UsedFraction: Double;

  procedure Text(const Value: String; const R: TRect);
  var
    Bounds: TRect;
  begin
    Bounds := R;
    Canvas.Brush.Style := bsClear;
    DrawText(Canvas.Handle, PChar(Value), -1, Bounds,
      DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX or DT_VCENTER);
    Canvas.Brush.Style := bsSolid;
  end;

begin
  if not Params.multiColumns or not Assigned(Params.canvas) or (Params.col <> 0) then Exit;
  AFile := Params.displayFile.FSFile;
  Canvas := Params.canvas;
  PPI := Screen.PixelsPerInch;
  Padding := MulDiv(6, PPI, 96); Gap := MulDiv(10, PPI, 96);
  IconSize := MulDiv(24, PPI, 96);
  OldFontName := Canvas.Font.Name; OldFontSize := Canvas.Font.Size;
  OldFontStyle := Canvas.Font.Style;
  OldBrushColor := Canvas.Brush.Color; OldBrushStyle := Canvas.Brush.Style;
  try
    Canvas.Brush.Style := bsSolid;
    Canvas.FillRect(Params.drawingRect); // Reuse the grid's current blue selection.
    Canvas.Font.Name := 'Segoe UI'; Canvas.Font.Size := 9; Canvas.Font.Style := [];
    TextHeight := Canvas.TextHeight('Wg');
    if Assigned(PixMapManager) and (not Assigned(FDriveIcon) or (FDriveIcon.Width <> IconSize)) then
    begin
      FreeAndNil(FDriveIcon);
      FDriveIcon := PixMapManager.GetDefaultDriveIcon(IconSize, Canvas.Brush.Color);
    end;
    IconRect := Rect(Params.drawingRect.Left + Padding,
      Params.drawingRect.Top + (Params.drawingRect.Height - IconSize) div 2, 0, 0);
    IconRect.Right := IconRect.Left + IconSize; IconRect.Bottom := IconRect.Top + IconSize;
    if Assigned(FDriveIcon) then Canvas.Draw(IconRect.Left, IconRect.Top, FDriveIcon);
    NameLeft := IconRect.Right + Padding;
    // Capacity text stays beside the bar, including on a narrow file pane.
    DetailLeft := Max(NameLeft + MulDiv(60, PPI, 96),
      Params.drawingRect.Right - Padding - MulDiv(158, PPI, 96));
    TextRect := Rect(NameLeft, Params.drawingRect.Top + Padding div 2,
      DetailLeft - Gap, Params.drawingRect.Top + Padding div 2 + TextHeight);
    Text(AFile.CommentProperty.Value, TextRect);
    TextRect.Left := DetailLeft; TextRect.Right := Params.drawingRect.Right - Padding;
    Text(AFile.TypeProperty.Value, TextRect);
    Bar := Rect(NameLeft, Params.drawingRect.Top + TextHeight + Padding,
      DetailLeft - Gap, Params.drawingRect.Top + TextHeight + Padding + MulDiv(9, PPI, 96));
    Detail := 'Space unavailable';
    FreeProperty := TFileVariantProperty(AFile.Properties[TFilePropertyType(Ord(fpVariant) + 1)]);
    if AFile.SizeProperty.IsValid and (AFile.Size > 0) and Assigned(FreeProperty) and
       not VarIsEmpty(FreeProperty.Value) then
    begin
      UsedFraction := EnsureRange(1 - Int64(FreeProperty.Value) / AFile.Size, 0.0, 1.0);
      Canvas.Brush.Color := RGBToColor(225, 225, 225); Canvas.FillRect(Bar);
      Bar.Right := Bar.Left + Round(Bar.Width * UsedFraction);
      if UsedFraction >= 0.9 then Canvas.Brush.Color := RGBToColor(200, 35, 25)
      else Canvas.Brush.Color := RGBToColor(0, 120, 200);
      Canvas.FillRect(Bar);
      Detail := FreeProperty.Format(nil) + ' free of ' + SpaceText(AFile.Size);
    end;
    Canvas.Brush.Color := OldBrushColor;
    TextRect := Rect(DetailLeft, Bar.Top - MulDiv(3, PPI, 96),
      Params.drawingRect.Right - Padding, Params.drawingRect.Bottom - 1);
    Canvas.Font.Size := 8;
    Text(Detail, TextRect);
  finally
    Canvas.Font.Name := OldFontName; Canvas.Font.Size := OldFontSize;
    Canvas.Font.Style := OldFontStyle;
    Canvas.Brush.Color := OldBrushColor; Canvas.Brush.Style := OldBrushStyle;
  end;
end;

function TThisPCUIHandler.click(var Params: TFileSourceUIParams): Boolean;
begin
  Result := False;
end;

end.
