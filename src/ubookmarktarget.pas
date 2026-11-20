unit uBookmarkTarget;

{$mode objfpc}{$H+}

interface

uses uFile, uFileSource, uFolderBookmarks;

// Resolve from the file-source snapshot, never from display labels or current
// filesystem availability. Drives/devices may be disconnected when revisited.
function TryBookmarkTarget(Source: IFileSource; AFile: TFile;
  out Target: TBookmarkTarget): Boolean;
function TryBookmarkLocation(Source: IFileSource; const Path: String;
  out Target: TBookmarkTarget): Boolean;

implementation

uses SysUtils, uFileSourceProperty, uThisPCPath, uVfsFileSource, uVfsModule,
  uGlobs {$IFDEF MSWINDOWS}, uShellFileSource{$ENDIF};

function TryBookmarkLocation(Source: IFileSource; const Path: String;
  out Target: TBookmarkTarget): Boolean;
begin
  Target := Default(TBookmarkTarget);
  Result := Assigned(Source) and (Path <> '');
  if not Result then Exit;
  Target.Path := Path;
  if IsThisPCPath(Path) then Target.Kind := bkThisPC
  {$IFDEF MSWINDOWS}
  else if Source.IsClass(TShellFileSource) then Target.Kind := bkShellFolder
  {$ENDIF}
  else if fspDirectAccess in Source.Properties then
  begin
    Target.Path := Source.GetRealPath(Path);
    if IsDriveRootPath(Target.Path) then Target.Kind := bkDrive else Target.Kind := bkFolder;
  end
  else Result := False;
end;

function TryBookmarkTarget(Source: IFileSource; AFile: TFile;
  out Target: TBookmarkTarget): Boolean;
var Module: TVfsModule; Link: String;
begin
  Target := Default(TBookmarkTarget);
  Result := Assigned(Source) and Assigned(AFile) and AFile.IsNameValid;
  if not Result then Exit;
  if Source.IsClass(TVfsFileSource) then
  begin
    Module := gVfsModuleList.VfsModule[AFile.Name];
    Result := Assigned(Module) and IsThisPCPath(Module.Address);
    if Result then begin Target.Path := ThisPCPath; Target.Kind := bkThisPC; end;
    Exit;
  end;
  Target.Path := AFile.FullPath;
  Link := '';
  if Assigned(AFile.LinkProperty) then Link := AFile.LinkProperty.LinkTo;
  if (Source.FileSystem = ThisPCViewFileSystem) or IsDriveRootPath(Link) then
  begin
    if IsDriveRootPath(Link) then Target.Path := Link
    else Target.Path := Source.GetRealPath(AFile.FullPath);
    Result := IsDriveRootPath(Target.Path);
    Target.Kind := bkDrive;
    Target.Name := Source.GetDisplayFileName(AFile);
  end
  {$IFDEF MSWINDOWS}
  else if Source.IsClass(TShellFileSource) then
  begin
    // Shell drive/device rows need not carry FILE_ATTRIBUTE_DIRECTORY.
    if AFile.IsDirectory or AFile.IsSpecial then Target.Kind := bkShellFolder
    else Target.Kind := bkShellFile;
    Target.Name := Source.GetDisplayFileName(AFile);
  end
  {$ENDIF}
  else if fspDirectAccess in Source.Properties then
  begin
    Target.Path := Source.GetRealPath(AFile.FullPath);
    if IsDriveRootPath(Target.Path) then Target.Kind := bkDrive
    else if AFile.IsDirectory or AFile.IsLinkToDirectory then Target.Kind := bkFolder
    else Target.Kind := bkFile;
  end
  else Result := False;
  if Result then Target.Path := NormalizeBookmarkPath(Target.Path, Target.Kind);
end;

end.
