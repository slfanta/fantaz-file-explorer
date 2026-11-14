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
  Windows, Graphics, Types, Variants, uThisPCPath, uDriveSpace,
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
  VolumeName: array[0..MAX_PATH] of WideChar;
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
    if Info.Available and GetVolumeInformationW(PWideChar(Root), VolumeName,
      Length(VolumeName), nil, nil, nil, nil, 0) then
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
  Result := 'This PC';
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
  Result := [fspVirtual, fspNoneParent, fspDefaultView, fspDontChangePath, fspLinksToLocalFiles];
end;

function TThisPCFileSource.GetOperationsTypes: TFileSourceOperationTypes;
begin
  Result := [fsoList];
end;

function TThisPCFileSource.GetSupportedFileProperties: TFilePropertiesTypes;
begin
  Result := inherited GetSupportedFileProperties + [fpAttributes, fpSize, fpLink,
    fpComment, fpVariant, TFilePropertyType(Ord(fpVariant) + 1), TFilePropertyType(Ord(fpVariant) + 2)];
end;

function TThisPCFileSource.FileSystemEntryExists(const Path: String;
  const Options: TFileSourceExistsOptions): TFileSourceExistsResult;
begin
  Result := TFileSourceExistsResult.notExist;
  if (TFileSourceExistsOption.needDir in Options) and IsThisPCPath(Path) then
    Result := TFileSourceExistsResult.exists;
end;

function TThisPCFileSource.GetDefaultView(out DefaultView: TFileSourceFields): Boolean;
const
  Headers: array[0..3] of String = ('Drive', 'Capacity', 'Free space', 'Used space');
  Widths: array[0..3] of Integer = (46, 18, 18, 18);
var
  I: Integer;
begin
  SetLength(DefaultView, 4);
  for I := 0 to High(DefaultView) do
  begin
    DefaultView[I].Header := Headers[I];
    DefaultView[I].Width := Widths[I];
    if I = 0 then DefaultView[I].Content := '[DC().GETFILENAME{}]'
    else DefaultView[I].Content := '[' + SpaceFields[I - 1] + ']';
    DefaultView[I].Align := taLeftJustify;
  end;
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

procedure TThisPCUIHandler.draw(var Params: TFileSourceUIParams);
var
  Canvas: TCanvas;
  Bar: TRect;
  Used: Int64;
  Prop: TFileVariantProperty;
  OldColor: TColor;
  OldStyle: TBrushStyle;
begin
  if not Params.multiColumns or not Assigned(Params.canvas) then Exit;
  if not SameText(Params.columnFunction,
    '[' + SpaceFields[2] + ']') then Exit;
  if not Params.displayFile.FSFile.SizeProperty.IsValid then Exit;
  Prop := TFileVariantProperty(Params.displayFile.FSFile.Properties[TFilePropertyType(Ord(fpVariant) + 2)]);
  if not Assigned(Prop) or VarIsEmpty(Prop.Value) then Exit;
  Used := Prop.Value;
  Canvas := Params.canvas;
  Bar := Params.drawingRect;
  Inc(Bar.Left, 4); Dec(Bar.Right, 4); Dec(Bar.Bottom, 1);
  Bar.Top := Bar.Bottom - 3;
  if (Bar.Width <= 0) or (Params.displayFile.FSFile.Size <= 0) then Exit;
  OldColor := Canvas.Brush.Color;
  OldStyle := Canvas.Brush.Style;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := clGray;
  Canvas.FillRect(Bar);
  Bar.Right := Bar.Left + Round(Bar.Width * (Used / Params.displayFile.FSFile.Size));
  if Used / Params.displayFile.FSFile.Size >= 0.9 then Canvas.Brush.Color := clRed
  else Canvas.Brush.Color := RGBToColor(0, 120, 215);
  Canvas.FillRect(Bar);
  Canvas.Brush.Color := OldColor;
  Canvas.Brush.Style := OldStyle;
end;

function TThisPCUIHandler.click(var Params: TFileSourceUIParams): Boolean;
begin
  Result := False;
end;

end.
