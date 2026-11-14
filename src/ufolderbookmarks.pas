unit uFolderBookmarks;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils, uThisPCPath;

const
  FolderBookmarksExtension = 'fbm';
  BookmarkThisPCPath = ThisPCPath;

type
  TFolderBookmarks = class
  private
    FFileName: String;
    FPaths: TStringList;
    FLabels: TStringList;
    FSavedPaths, FSavedLabels: TStringList;
    FLoadError: String;
    FVisible: Boolean;
    FWidth: Integer;
    procedure WriteState(Paths, Labels: TStrings);
    procedure Commit(Paths, Labels: TStrings);
    function GetPath(Index: Integer): String;
    function GetDisplayName(Index: Integer): String;
    function GetCount: Integer;
    function GetModified: Boolean;
  public
    constructor Create(const FileName: String);
    destructor Destroy; override;
    procedure Load;
    procedure Save;
    function Add(const Path: String): Boolean;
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
    property PaneVisible: Boolean read FVisible;
    property PaneWidth: Integer read FWidth;
    property LoadError: String read FLoadError;
    property Modified: Boolean read GetModified;
  end;

implementation

uses fpjson, jsonparser, LazFileUtils, LazUTF8;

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

function BookmarkDocument(Paths, Labels: TStrings): TJSONObject;
var
  Items: TJSONArray;
  Item: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'Fantaz Bookmarks');
  Result.Add('version', 1);
  Items := TJSONArray.Create;
  Result.Add('bookmarks', Items);
  for I := 0 to Paths.Count - 1 do
  begin
    Item := TJSONObject.Create;
    if Paths[I] = BookmarkThisPCPath then Item.Add('kind', 'this-pc')
    else Item.Add('kind', 'folder');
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

procedure ReadBookmarkPaths(Root: TJSONObject; Paths, Labels: TStrings);
var
  Items: TJSONArray;
  Item: TJSONObject;
  I, J: Integer;
  Path, Name: String;
  Duplicate: Boolean;
begin
  if Root.Get('version', 0) <> 1 then raise EConvertError.Create('Unsupported bookmarks version');
  if not Root.Find('bookmarks', Items) then raise EConvertError.Create('Missing bookmarks list');
  for I := 0 to Items.Count - 1 do
  begin
    if not (Items[I] is TJSONObject) then raise EConvertError.Create('Invalid bookmark');
    Item := TJSONObject(Items[I]);
    if Item.Get('kind', '') = 'this-pc' then Path := BookmarkThisPCPath
    else
    begin
      if Item.Get('kind', '') <> 'folder' then raise EConvertError.Create('Unsupported bookmark kind');
      Path := Item.Get('path', '');
      if (Path = '') or (Pos(#0, Path) > 0) or not FilenameIsAbsolute(Path) then
        raise EConvertError.Create('Invalid bookmark path');
    end;
    Path := NormalizePath(Path);
    Name := Trim(Item.Get('name', ''));
    ValidateBookmarkName(Name);
    Duplicate := False;
    for J := 0 to Paths.Count - 1 do
      if SameFolder(Paths[J], Path) then Duplicate := True;
    if not Duplicate then
    begin
      Paths.Add(Path);
      Labels.Add(Name);
    end;
  end;
end;

constructor TFolderBookmarks.Create(const FileName: String);
begin
  FFileName := FileName;
  FPaths := TStringList.Create;
  FLabels := TStringList.Create;
  FSavedPaths := TStringList.Create;
  FSavedLabels := TStringList.Create;
  FVisible := True;
  FWidth := 210;
end;

destructor TFolderBookmarks.Destroy;
begin
  FPaths.Free;
  FLabels.Free;
  FSavedPaths.Free;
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
  Result := not FPaths.Equals(FSavedPaths) or not FLabels.Equals(FSavedLabels);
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
  NewPaths, NewLabels: TStringList;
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
      FLabels.Clear;
      FSavedPaths.Clear;
      FSavedLabels.Clear;
      Exit;
    end;
  end;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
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
          ReadBookmarkPaths(Root, NewPaths, NewLabels);
          NewVisible := Root.Get('paneVisible', True);
          NewWidth := Root.Get('paneWidth', 210);
          if NewWidth < 120 then NewWidth := 120;
          if NewWidth > 500 then NewWidth := 500;
          FPaths.Assign(NewPaths);
          FLabels.Assign(NewLabels);
          FSavedPaths.Assign(NewPaths);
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
  end;
end;

procedure TFolderBookmarks.WriteState(Paths, Labels: TStrings);
var
  Root: TJSONObject;
  Contents, Temporary, Previous: String;
  Stream: THandleStream;
  Handle: THandle;
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; the original file is preserved.');
  Root := BookmarkDocument(Paths, Labels);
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
  Normalized: String;
  I: Integer;
begin
  Result := -1;
  if Path = '' then Exit;
  Normalized := NormalizePath(Path);
  for I := 0 to Count - 1 do
    if SameFolder(FPaths[I], Normalized) then Exit(I);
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
  Root := BookmarkDocument(FPaths, FLabels);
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
  NewPaths, NewLabels: TStringList;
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
      try
        NewPaths.Assign(FPaths);
        NewLabels.Assign(FLabels);
        // Validate the entire import before publishing any changes. Missing
        // folders are retained so exports can be moved between computers.
        ReadBookmarkPaths(TJSONObject(Data), NewPaths, NewLabels);
        Result := NewPaths.Count - Count;
        if Result > 0 then Commit(NewPaths, NewLabels);
      finally
        NewPaths.Free;
        NewLabels.Free;
      end;
    finally
      Data.Free;
    end;
  finally
    Stream.Free;
    FileClose(Handle);
  end;
end;

procedure TFolderBookmarks.Commit(Paths, Labels: TStrings);
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; the original file is preserved.');
  if Paths <> FPaths then FPaths.Assign(Paths);
  if Labels <> FLabels then FLabels.Assign(Labels);
end;

procedure TFolderBookmarks.Save;
begin
  WriteState(FPaths, FLabels);
  FSavedPaths.Assign(FPaths);
  FSavedLabels.Assign(FLabels);
end;

function TFolderBookmarks.Add(const Path: String): Boolean;
var
  NewPaths, NewLabels: TStringList;
  Normalized: String;
  I: Integer;
begin
  Result := False;
  Normalized := NormalizePath(Path);
  if (Normalized <> BookmarkThisPCPath) and not DirectoryExistsUTF8(Normalized) then
    raise EConvertError.Create('Only existing folders can be bookmarked.');
  for I := 0 to Count - 1 do if SameFolder(FPaths[I], Normalized) then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewPaths.Add(Normalized);
    NewLabels.Add('');
    Commit(NewPaths, NewLabels);
    Result := True;
  finally
    NewPaths.Free;
    NewLabels.Free;
  end;
end;

procedure TFolderBookmarks.Remove(Index: Integer);
var
  NewPaths, NewLabels: TStringList;
begin
  if (Index < 0) or (Index >= Count) then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewPaths.Delete(Index);
    NewLabels.Delete(Index);
    Commit(NewPaths, NewLabels);
  finally
    NewPaths.Free;
    NewLabels.Free;
  end;
end;

procedure TFolderBookmarks.Move(SourceIndex, InsertionIndex: Integer);
var
  NewPaths, NewLabels: TStringList;
begin
  if (SourceIndex < 0) or (SourceIndex >= Count) or (InsertionIndex < 0) or (InsertionIndex > Count) then Exit;
  if InsertionIndex > SourceIndex then Dec(InsertionIndex);
  if SourceIndex = InsertionIndex then Exit;
  NewPaths := TStringList.Create;
  NewLabels := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewLabels.Assign(FLabels);
    NewPaths.Move(SourceIndex, InsertionIndex);
    NewLabels.Move(SourceIndex, InsertionIndex);
    Commit(NewPaths, NewLabels);
  finally
    NewPaths.Free;
    NewLabels.Free;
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
    Commit(FPaths, NewLabels);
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
    WriteState(FSavedPaths, FSavedLabels);
  except
    FVisible := OldVisible;
    FWidth := OldWidth;
    raise;
  end;
end;

end.
