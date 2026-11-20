unit uFolderBookmarks;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, uThisPCPath;

const
  FolderBookmarksExtension = 'fbm';
  BookmarkThisPCPath = ThisPCPath;

type
  TBookmarkKind = (bkFolder, bkFile, bkDrive, bkShellFolder, bkShellFile, bkThisPC);
  TBookmarkTarget = record
    Path, Name: String;
    Kind: TBookmarkKind;
  end;

  TFolderBookmarks = class
  private
    FFileName: String;
    FPaths, FKinds: TStringList;
    FLabels: TStringList;
    FSavedPaths, FSavedLabels, FSavedKinds: TStringList;
    FLoadError: String;
    FVisible: Boolean;
    FWidth: Integer;
    procedure WriteState(Paths, Labels, Kinds: TStrings);
    procedure Commit(Paths, Labels, Kinds: TStrings);
    function GetPath(Index: Integer): String;
    function GetDisplayName(Index: Integer): String;
    function GetCount: Integer;
    function GetModified: Boolean;
    function GetKind(Index: Integer): TBookmarkKind;
  public
    constructor Create(const FileName: String);
    destructor Destroy; override;
    procedure Load;
    procedure Save;
    function Add(const Path: String): Boolean;
    function AddTarget(const Target: TBookmarkTarget): Boolean;
    procedure Remove(Index: Integer);
    procedure Move(SourceIndex, InsertionIndex: Integer);
    procedure Rename(Index: Integer; const Name: String);
    procedure SavePreferences(Visible: Boolean; Width: Integer);
    function IndexOfPath(const Path: String): Integer;
    procedure ExportToFile(const FileName: String);
    function ImportFromFile(const FileName: String): Integer;
    property Count: Integer read GetCount;
    property Paths[Index: Integer]: String read GetPath; default;
    property DisplayNames[Index: Integer]: String read GetDisplayName;
    property Kinds[Index: Integer]: TBookmarkKind read GetKind;
    property PaneVisible: Boolean read FVisible;
    property PaneWidth: Integer read FWidth;
    property LoadError: String read FLoadError;
    property Modified: Boolean read GetModified;
  end;

function NormalizeBookmarkPath(const Path: String; Kind: TBookmarkKind): String;
function BookmarkIsFile(Kind: TBookmarkKind): Boolean;

implementation

uses fpjson, jsonparser, LazFileUtils, LazUTF8;

const KindNames: array[TBookmarkKind] of String =
  ('folder', 'file', 'drive', 'shell-folder', 'shell-file', 'this-pc');

function BookmarkIsFile(Kind: TBookmarkKind): Boolean;
begin
  Result := Kind in [bkFile, bkShellFile];
end;

function NormalizeBookmarkPath(const Path: String; Kind: TBookmarkKind): String;
begin
  if Kind = bkThisPC then
  begin
    if IsThisPCPath(Path) then Exit(BookmarkThisPCPath) else Exit(Path);
  end;
  if Kind in [bkShellFolder, bkShellFile] then
  begin
    // Shell source paths are virtual, not UNC/filesystem paths. Never expand
    // them or probe device/network storage during load, comparison or drawing.
    Result := Path;
    if Kind = bkShellFolder then Result := IncludeTrailingPathDelimiter(Result)
    else Result := ExcludeTrailingPathDelimiter(Result);
    Exit;
  end;
  if IsDriveRootPath(Path) then Exit(UpCase(Path[1]) + ':\');
  Result := ExpandFileNameUTF8(Path);
  if Kind = bkFile then Result := ExcludeTrailingPathDelimiter(Result)
  else Result := IncludeTrailingPathDelimiter(Result);
end;

function NormalizePath(const Path: String): String;
begin
  if IsThisPCPath(Path) then Exit(BookmarkThisPCPath);
  Result := IncludeTrailingPathDelimiter(ExpandFileNameUTF8(Path));
end;

function SameFolder(const A, B: String): Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := UTF8CompareText(A, B) = 0;
  {$ELSE}
  Result := A = B;
  {$ENDIF}
end;

function BookmarkDocument(Paths, Labels, Kinds: TStrings): TJSONObject;
var
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'Fantaz Bookmarks');
  Result.Add('version', 2);
  Items := TJSONArray.Create;
  Result.Add('bookmarks', Items);
  for I := 0 to Paths.Count - 1 do
  begin
    Item := TJSONObject.Create;
    Item.Add('kind', Kinds[I]);
    Item.Add('path', Paths[I]);
    if Labels[I] <> '' then Item.Add('name', Labels[I]);
    Items.Add(Item);
  end;
end;

procedure ValidateBookmarkName(const Name: String);
begin
  if (Pos(#0, Name) > 0) or (Pos(#10, Name) > 0) or (Pos(#13, Name) > 0) then
    raise EConvertError.Create('Bookmark names must be a single line of text.');
end;

procedure ReadBookmarkPaths(Root: TJSONObject; Paths, Labels, Kinds: TStrings);
var
  Items: TJSONArray;
  Item: TJSONObject;
  I, J: Integer;
  Path, Name: String;
  Duplicate: Boolean;
  Kind: TBookmarkKind;
  KindName: String;
begin
  if not (Root.Get('version', 0) in [1, 2]) then raise EConvertError.Create('Unsupported bookmarks version');
  if not Root.Find('bookmarks', Items) then raise EConvertError.Create('Missing bookmarks list');
  for I := 0 to Items.Count - 1 do
  begin
    if not (Items[I] is TJSONObject) then raise EConvertError.Create('Invalid bookmark');
    Item := TJSONObject(Items[I]);
    KindName := Item.Get('kind', '');
    J := Ord(Low(TBookmarkKind));
    while (J <= Ord(High(TBookmarkKind))) and (KindNames[TBookmarkKind(J)] <> KindName) do Inc(J);
    if J > Ord(High(TBookmarkKind)) then raise EConvertError.Create('Unsupported bookmark kind');
    Kind := TBookmarkKind(J);
    if Kind = bkThisPC then Path := BookmarkThisPCPath
    else
    begin
      Path := Item.Get('path', '');
      if (Path = '') or (Pos(#0, Path) > 0) then
        raise EConvertError.Create('Invalid bookmark path');
      if Kind in [bkShellFolder, bkShellFile] then
      begin
        if Copy(Path, 1, 3) <> '\\\' then raise EConvertError.Create('Invalid shell bookmark path');
      end
      else if not FilenameIsAbsolute(Path) then raise EConvertError.Create('Invalid bookmark path');
      if (Kind = bkDrive) and not IsDriveRootPath(Path) then raise EConvertError.Create('Invalid drive bookmark');
      if (Kind = bkFolder) and IsDriveRootPath(Path) then Kind := bkDrive;
    end;
    Path := NormalizeBookmarkPath(Path, Kind);
    Name := Trim(Item.Get('name', ''));
    ValidateBookmarkName(Name);
    Duplicate := False;
    for J := 0 to Paths.Count - 1 do
      if SameFolder(Paths[J], Path) then Duplicate := True;
    if not Duplicate then
    begin
      Paths.Add(Path);
      Labels.Add(Name);
      Kinds.Add(KindNames[Kind]);
    end;
  end;
end;

constructor TFolderBookmarks.Create(const FileName: String);
begin
  FFileName := FileName;
  FPaths := TStringList.Create;
  FKinds := TStringList.Create;
  FLabels := TStringList.Create;
  FSavedPaths := TStringList.Create;
  FSavedKinds := TStringList.Create;
  FSavedLabels := TStringList.Create;
  FVisible := True;
  FWidth := 210;
end;

destructor TFolderBookmarks.Destroy;
begin
  FPaths.Free;
  FKinds.Free;
  FLabels.Free;
  FSavedPaths.Free;
  FSavedKinds.Free;
  FSavedLabels.Free;
  inherited Destroy;
end;

function TFolderBookmarks.GetCount: Integer;
begin
  Result := FPaths.Count;
end;

function TFolderBookmarks.GetPath(Index: Integer): String;
begin
  Result := FPaths[Index];
end;

function TFolderBookmarks.GetModified: Boolean;
begin
  Result := not FPaths.Equals(FSavedPaths) or not FLabels.Equals(FSavedLabels) or not FKinds.Equals(FSavedKinds);
end;

function TFolderBookmarks.GetKind(Index: Integer): TBookmarkKind;
begin
  for Result := Low(TBookmarkKind) to High(TBookmarkKind) do
    if KindNames[Result] = FKinds[Index] then Exit;
  raise EConvertError.Create('Unsupported bookmark kind');
end;

function TFolderBookmarks.GetDisplayName(Index: Integer): String;
begin
  Result := FLabels[Index];
  if (Result = '') and (FPaths[Index] = BookmarkThisPCPath) then Exit('This PC');
  if Result = '' then Result := ExtractFileName(ExcludeTrailingPathDelimiter(FPaths[Index]));
  if Result = '' then Result := FPaths[Index];
end;

procedure TFolderBookmarks.Load;
var
  Handle: THandle;
  Stream: THandleStream;
  Data: TJSONData;
  Root: TJSONObject;
  NewPaths, NewLabels, NewKinds: TStringList;
  ReadFileName: String;
  NewVisible: Boolean;
  NewWidth: Integer;
begin
  FLoadError := '';
  ReadFileName := FFileName;
  if not FileExistsUTF8(ReadFileName) then
  begin
    ReadFileName := FFileName + '.previous';
    if not FileExistsUTF8(ReadFileName) then
    begin
      FPaths.Clear;
      FKinds.Clear;
      FLabels.Clear;
      FSavedPaths.Clear;
      FSavedKinds.Clear;
      FSavedLabels.Clear;
      Exit;
    end;
  end;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  NewKinds := TStringList.Create;
  try
    try
      Handle := FileOpenUTF8(ReadFileName, fmOpenRead or fmShareDenyWrite);
      if Handle = THandle(-1) then raise EFOpenError.Create('Cannot read bookmarks');
      Stream := THandleStream.Create(Handle);
      try
        Data := GetJSON(Stream);
        try
          if not (Data is TJSONObject) then raise EConvertError.Create('Invalid bookmarks document');
          Root := TJSONObject(Data);
          ReadBookmarkPaths(Root, NewPaths, NewLabels, NewKinds);
          NewVisible := Root.Get('paneVisible', True);
          NewWidth := Root.Get('paneWidth', 210);
          if NewWidth < 120 then NewWidth := 120;
          if NewWidth > 500 then NewWidth := 500;
          FPaths.Assign(NewPaths);
          FKinds.Assign(NewKinds);
          FLabels.Assign(NewLabels);
          FSavedPaths.Assign(NewPaths);
          FSavedKinds.Assign(NewKinds);
          FSavedLabels.Assign(NewLabels);
          FVisible := NewVisible;
          FWidth := NewWidth;
        finally
          Data.Free;
        end;
      finally
        Stream.Free;
        FileClose(Handle);
      end;
    except
      on E: Exception do
      begin
        FLoadError := E.Message;
        raise;
      end;
    end;
  finally
    NewPaths.Free;
    NewLabels.Free;
    NewKinds.Free;
  end;
end;

procedure TFolderBookmarks.WriteState(Paths, Labels, Kinds: TStrings);
var
  Root: TJSONObject;
  Contents, Temporary, Previous: String;
  Stream: THandleStream;
  Handle: THandle;
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; the original file is preserved.');
  Root := BookmarkDocument(Paths, Labels, Kinds);
  try
    Root.Add('paneVisible', FVisible);
    Root.Add('paneWidth', FWidth);
    Contents := Root.FormatJSON;
  finally
    Root.Free;
  end;
  if not ForceDirectoriesUTF8(ExtractFileDir(FFileName)) then raise EWriteError.Create('Cannot create bookmarks folder');
  Temporary := FFileName + '.tmp';
  Previous := FFileName + '.previous';
  Handle := FileCreateUTF8(Temporary);
  if Handle = THandle(-1) then raise EWriteError.Create('Cannot save bookmarks');
  Stream := THandleStream.Create(Handle);
  try
    if Contents <> '' then Stream.WriteBuffer(Contents[1], Length(Contents));
  finally
    Stream.Free;
    FileClose(Handle);
  end;
  if FileExistsUTF8(Previous) and not DeleteFileUTF8(Previous) then raise EWriteError.Create('Cannot replace bookmarks backup');
  if FileExistsUTF8(FFileName) and not RenameFileUTF8(FFileName, Previous) then
    raise EWriteError.Create('Cannot back up bookmarks');
  if not RenameFileUTF8(Temporary, FFileName) then
  begin
    if FileExistsUTF8(Previous) then RenameFileUTF8(Previous, FFileName);
    raise EWriteError.Create('Cannot publish bookmarks');
  end;
end;

function TFolderBookmarks.IndexOfPath(const Path: String): Integer;
var
  Normalized: array[TBookmarkKind] of String;
  Kind: TBookmarkKind;
  I: Integer;
begin
  Result := -1;
  if Path = '' then Exit;
  for Kind := Low(TBookmarkKind) to High(TBookmarkKind) do Normalized[Kind] := '';
  for I := 0 to Count - 1 do
  begin
    Kind := Kinds[I];
    if Normalized[Kind] = '' then Normalized[Kind] := NormalizeBookmarkPath(Path, Kind);
    if SameFolder(FPaths[I], Normalized[Kind]) then Exit(I);
  end;
end;

procedure TFolderBookmarks.ExportToFile(const FileName: String);
var
  Root: TJSONObject;
  Contents: String;
  Stream: THandleStream;
  Handle: THandle;
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; export is unavailable.');
  // Never let an export replace the live store with a preferences-free document.
  if SameFolder(NormalizePath(FileName), NormalizePath(FFileName)) or
     SameFolder(NormalizePath(FileName), NormalizePath(FFileName + '.previous')) then
    raise EWriteError.Create('Choose a separate file for the bookmark export.');
  Root := BookmarkDocument(FPaths, FLabels, FKinds);
  try
    Contents := Root.FormatJSON;
  finally
    Root.Free;
  end;
  Handle := FileCreateUTF8(FileName);
  if Handle = THandle(-1) then raise EWriteError.Create('Cannot create bookmark export');
  Stream := THandleStream.Create(Handle);
  try
    Stream.WriteBuffer(Contents[1], Length(Contents));
  finally
    Stream.Free;
    FileClose(Handle);
  end;
end;

function TFolderBookmarks.ImportFromFile(const FileName: String): Integer;
var
  Data: TJSONData;
  Stream: THandleStream;
  Handle: THandle;
  NewPaths, NewLabels, NewKinds: TStringList;
begin
  Result := 0;
  Handle := FileOpenUTF8(FileName, fmOpenRead or fmShareDenyWrite);
  if Handle = THandle(-1) then raise EFOpenError.Create('Cannot read bookmark import');
  Stream := THandleStream.Create(Handle);
  try
    Data := GetJSON(Stream);
    try
      if not (Data is TJSONObject) then raise EConvertError.Create('Invalid Fantaz Bookmarks file');
      if TJSONObject(Data).Get('format', '') <> 'Fantaz Bookmarks' then
        raise EConvertError.Create('This is not a Fantaz Bookmarks file.');
      NewPaths := TStringList.Create;
      NewLabels := TStringList.Create;
      NewKinds := TStringList.Create;
      try
        NewPaths.Assign(FPaths);
        NewLabels.Assign(FLabels);
        NewKinds.Assign(FKinds);
        // Validate the entire import before publishing any changes. Missing
        // items are retained so exports can be moved between computers.
        ReadBookmarkPaths(TJSONObject(Data), NewPaths, NewLabels, NewKinds);
        Result := NewPaths.Count - Count;
        if Result > 0 then Commit(NewPaths, NewLabels, NewKinds);
      finally
        NewPaths.Free;
        NewLabels.Free;
        NewKinds.Free;
      end;
    finally
      Data.Free;
    end;
  finally
    Stream.Free;
    FileClose(Handle);
  end;
end;

procedure TFolderBookmarks.Commit(Paths, Labels, Kinds: TStrings);
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; the original file is preserved.');
  if Paths <> FPaths then FPaths.Assign(Paths);
  if Labels <> FLabels then FLabels.Assign(Labels);
  if Kinds <> FKinds then FKinds.Assign(Kinds);
end;

procedure TFolderBookmarks.Save;
begin
  WriteState(FPaths, FLabels, FKinds);
  FSavedPaths.Assign(FPaths);
  FSavedLabels.Assign(FLabels);
  FSavedKinds.Assign(FKinds);
end;

function TFolderBookmarks.Add(const Path: String): Boolean;
var Target: TBookmarkTarget;
begin
  Target := Default(TBookmarkTarget);
  Target.Path := Path;
  if IsThisPCPath(Path) then Target.Kind := bkThisPC
  else if IsDriveRootPath(Path) then Target.Kind := bkDrive
  else Target.Kind := bkFolder;
  Result := AddTarget(Target);
end;

function TFolderBookmarks.AddTarget(const Target: TBookmarkTarget): Boolean;
var
  NewPaths, NewLabels, NewKinds: TStringList;
  Normalized: String;
  I: Integer;
begin
  Result := False;
  if (Target.Path = '') or (Pos(#0, Target.Path) > 0) then raise EConvertError.Create('Invalid bookmark path');
  Normalized := NormalizeBookmarkPath(Target.Path, Target.Kind);
  ValidateBookmarkName(Target.Name);
  case Target.Kind of
    bkFolder: if not DirectoryExistsUTF8(Normalized) then raise EConvertError.Create('This folder is unavailable.');
    bkFile: if not FileExistsUTF8(Normalized) then raise EConvertError.Create('This file is unavailable.');
    bkDrive: if not IsDriveRootPath(Normalized) then raise EConvertError.Create('Invalid drive bookmark');
    bkShellFolder, bkShellFile:
      if Copy(Normalized, 1, 3) <> '\\\' then raise EConvertError.Create('Invalid shell bookmark path');
    bkThisPC: if not IsThisPCPath(Normalized) then raise EConvertError.Create('Invalid This PC bookmark');
  end;
  for I := 0 to Count - 1 do if SameFolder(FPaths[I], Normalized) then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  NewKinds := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewKinds.Assign(FKinds);
    NewPaths.Add(Normalized);
    NewLabels.Add(Trim(Target.Name));
    NewKinds.Add(KindNames[Target.Kind]);
    Commit(NewPaths, NewLabels, NewKinds);
    Result := True;
  finally
    NewPaths.Free;
    NewLabels.Free;
    NewKinds.Free;
  end;
end;

procedure TFolderBookmarks.Remove(Index: Integer);
var
  NewPaths, NewLabels, NewKinds: TStringList;
begin
  if (Index < 0) or (Index >= Count) then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  NewKinds := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewKinds.Assign(FKinds);
    NewPaths.Delete(Index);
    NewLabels.Delete(Index);
    NewKinds.Delete(Index);
    Commit(NewPaths, NewLabels, NewKinds);
  finally
    NewPaths.Free;
    NewLabels.Free;
    NewKinds.Free;
  end;
end;

procedure TFolderBookmarks.Move(SourceIndex, InsertionIndex: Integer);
var
  NewPaths, NewLabels, NewKinds: TStringList;
begin
  if (SourceIndex < 0) or (SourceIndex >= Count) or (InsertionIndex < 0) or (InsertionIndex > Count) then Exit;
  if InsertionIndex > SourceIndex then Dec(InsertionIndex);
  if SourceIndex = InsertionIndex then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  NewKinds := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewKinds.Assign(FKinds);
    NewPaths.Move(SourceIndex, InsertionIndex);
    NewLabels.Move(SourceIndex, InsertionIndex);
    NewKinds.Move(SourceIndex, InsertionIndex);
    Commit(NewPaths, NewLabels, NewKinds);
  finally
    NewPaths.Free;
    NewLabels.Free;
    NewKinds.Free;
  end;
end;

procedure TFolderBookmarks.Rename(Index: Integer; const Name: String);
var
  NewLabels: TStringList;
  NewName: String;
begin
  if (Index < 0) or (Index >= Count) then Exit;
  NewName := Trim(Name);
  if NewName = '' then raise EConvertError.Create('Enter a name for the bookmark.');
  ValidateBookmarkName(NewName);
  if NewName = FLabels[Index] then Exit;
  NewLabels := TStringList.Create;
  try
    NewLabels.Assign(FLabels);
    NewLabels[Index] := NewName;
    // The stored path and the directory on disk are never renamed.
    Commit(FPaths, NewLabels, FKinds);
  finally
    NewLabels.Free;
  end;
end;

procedure TFolderBookmarks.SavePreferences(Visible: Boolean; Width: Integer);
var
  OldVisible: Boolean;
  OldWidth: Integer;
begin
  OldVisible := FVisible;
  OldWidth := FWidth;
  FVisible := Visible;
  FWidth := Width;
  try
    // Window/pane preferences must never publish pending list edits.
    WriteState(FSavedPaths, FSavedLabels, FSavedKinds);
  except
    FVisible := OldVisible;
    FWidth := OldWidth;
    raise;
  end;
end;

end.
