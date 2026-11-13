unit uFolderBookmarks;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils;

type
  TFolderBookmarks = class
  private
    FFileName: String;
    FPaths: TStringList;
    FLoadError: String;
    FVisible: Boolean;
    FWidth: Integer;
    procedure WriteState(Paths: TStrings);
    procedure Commit(Paths: TStrings);
    function GetPath(Index: Integer): String;
    function GetCount: Integer;
  public
    constructor Create(const FileName: String);
    destructor Destroy; override;
    procedure Load;
    function Add(const Path: String): Boolean;
    procedure Remove(Index: Integer);
    procedure Move(SourceIndex, InsertionIndex: Integer);
    procedure SavePreferences(Visible: Boolean; Width: Integer);
    property Count: Integer read GetCount;
    property Paths[Index: Integer]: String read GetPath; default;
    property PaneVisible: Boolean read FVisible;
    property PaneWidth: Integer read FWidth;
    property LoadError: String read FLoadError;
  end;

implementation

uses fpjson, jsonparser, LazFileUtils, LazUTF8;

function NormalizePath(const Path: String): String;
begin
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

constructor TFolderBookmarks.Create(const FileName: String);
begin
  FFileName := FileName;
  FPaths := TStringList.Create;
  FVisible := True;
  FWidth := 210;
end;

destructor TFolderBookmarks.Destroy;
begin
  FPaths.Free;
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

procedure TFolderBookmarks.Load;
var
  Handle: THandle;
  Stream: THandleStream;
  Data: TJSONData;
  Root, Item: TJSONObject;
  Items: TJSONArray;
  NewPaths: TStringList;
  I, J: Integer;
  Path, ReadFileName: String;
  Duplicate: Boolean;
begin
  FLoadError := '';
  ReadFileName := FFileName;
  if not FileExistsUTF8(ReadFileName) then
  begin
    ReadFileName := FFileName + '.previous';
    if not FileExistsUTF8(ReadFileName) then Exit;
  end;
  NewPaths := TStringList.Create;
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
          if Root.Get('version', 0) <> 1 then raise EConvertError.Create('Unsupported bookmarks version');
          if not Root.Find('bookmarks', Items) then raise EConvertError.Create('Missing bookmarks list');
          for I := 0 to Items.Count - 1 do
          begin
            if not (Items[I] is TJSONObject) then raise EConvertError.Create('Invalid bookmark');
            Item := TJSONObject(Items[I]);
            if Item.Get('kind', '') <> 'folder' then raise EConvertError.Create('Unsupported bookmark kind');
            Path := Item.Get('path', '');
            if (Path = '') or (Pos(#0, Path) > 0) or not FilenameIsAbsolute(Path) then
              raise EConvertError.Create('Invalid bookmark path');
            Path := NormalizePath(Path);
            Duplicate := False;
            for J := 0 to NewPaths.Count - 1 do
              if SameFolder(NewPaths[J], Path) then Duplicate := True;
            if not Duplicate then NewPaths.Add(Path);
          end;
          FPaths.Assign(NewPaths);
          FVisible := Root.Get('paneVisible', True);
          FWidth := Root.Get('paneWidth', 210);
          if FWidth < 120 then FWidth := 120;
          if FWidth > 500 then FWidth := 500;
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
  end;
end;

procedure TFolderBookmarks.WriteState(Paths: TStrings);
var
  Root, Item: TJSONObject;
  Items: TJSONArray;
  Contents, Temporary, Previous: String;
  Stream: THandleStream;
  Handle: THandle;
  I: Integer;
begin
  if FLoadError <> '' then raise EWriteError.Create('Bookmarks could not be loaded; the original file is preserved.');
  Root := TJSONObject.Create;
  try
    Root.Add('version', 1);
    Root.Add('paneVisible', FVisible);
    Root.Add('paneWidth', FWidth);
    Items := TJSONArray.Create;
    Root.Add('bookmarks', Items);
    for I := 0 to Paths.Count - 1 do
    begin
      Item := TJSONObject.Create;
      Item.Add('kind', 'folder');
      Item.Add('path', Paths[I]);
      Items.Add(Item);
    end;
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

procedure TFolderBookmarks.Commit(Paths: TStrings);
begin
  WriteState(Paths);
  FPaths.Assign(Paths);
end;

function TFolderBookmarks.Add(const Path: String): Boolean;
var
  NewPaths: TStringList;
  Normalized: String;
  I: Integer;
begin
  Result := False;
  if not DirectoryExistsUTF8(Path) then raise EConvertError.Create('Only existing folders can be bookmarked.');
  Normalized := NormalizePath(Path);
  for I := 0 to Count - 1 do if SameFolder(FPaths[I], Normalized) then Exit;
  NewPaths := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewPaths.Add(Normalized);
    Commit(NewPaths);
    Result := True;
  finally
    NewPaths.Free;
  end;
end;

procedure TFolderBookmarks.Remove(Index: Integer);
var
  NewPaths: TStringList;
begin
  if (Index < 0) or (Index >= Count) then Exit;
  NewPaths := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewPaths.Delete(Index);
    Commit(NewPaths);
  finally
    NewPaths.Free;
  end;
end;

procedure TFolderBookmarks.Move(SourceIndex, InsertionIndex: Integer);
var
  NewPaths: TStringList;
begin
  if (SourceIndex < 0) or (SourceIndex >= Count) or (InsertionIndex < 0) or (InsertionIndex > Count) then Exit;
  if InsertionIndex > SourceIndex then Dec(InsertionIndex);
  if SourceIndex = InsertionIndex then Exit;
  NewPaths := TStringList.Create;
  try
    NewPaths.Assign(FPaths);
    NewPaths.Move(SourceIndex, InsertionIndex);
    Commit(NewPaths);
  finally
    NewPaths.Free;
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
    WriteState(FPaths);
  except
    FVisible := OldVisible;
    FWidth := OldWidth;
    raise;
  end;
end;

end.
