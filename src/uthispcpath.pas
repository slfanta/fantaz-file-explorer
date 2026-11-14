unit uThisPCPath;

{$mode objfpc}{$H+}

interface

const
  ThisPCPath = 'This PC\';
  ThisPCViewFileSystem = 'This PC view';

function IsThisPCPath(const Path: String): Boolean;
function IsDriveRootPath(const Path: String): Boolean;

implementation

uses SysUtils;

function IsThisPCPath(const Path: String): Boolean;
begin
  Result := SameText(ExcludeTrailingPathDelimiter(Path), 'This PC') or
            SameText(Path, 'shell:thispc'); // Read early development bookmarks.
end;

function IsDriveRootPath(const Path: String): Boolean;
begin
  Result := (Length(Path) in [2, 3]) and (UpCase(Path[1]) in ['A'..'Z']) and
            (Path[2] = ':') and ((Length(Path) = 2) or (Path[3] = '\'));
end;

end.
