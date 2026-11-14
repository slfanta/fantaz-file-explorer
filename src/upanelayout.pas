unit uPaneLayout;

{$mode objfpc}{$H+}

interface

// Keep a usable center while sharing the remaining width between side panes.
procedure FitSidePaneWidths(Available, CenterMinimum, BookmarkMinimum, PreviewMinimum: Integer;
  var Bookmarks, Preview: Integer);

implementation

uses Math;

procedure FitSidePaneWidths(Available, CenterMinimum, BookmarkMinimum, PreviewMinimum: Integer;
  var Bookmarks, Preview: Integer);
var
  Budget, Minimum, Extra, RequestedExtra: Integer;
begin
  Bookmarks := Max(0, Bookmarks);
  Preview := Max(0, Preview);
  Budget := Max(0, Available - CenterMinimum);
  if Bookmarks + Preview <= Budget then Exit;
  BookmarkMinimum := Min(Bookmarks, Max(0, BookmarkMinimum));
  PreviewMinimum := Min(Preview, Max(0, PreviewMinimum));
  Minimum := BookmarkMinimum + PreviewMinimum;
  if Minimum > Budget then
  begin
    if Minimum > 0 then Bookmarks := Int64(Budget) * BookmarkMinimum div Minimum
    else Bookmarks := 0;
    Preview := Budget - Bookmarks;
    Exit;
  end;
  Extra := Budget - Minimum;
  RequestedExtra := Bookmarks + Preview - Minimum;
  if RequestedExtra > 0 then
    Bookmarks := BookmarkMinimum + Int64(Extra) * (Bookmarks - BookmarkMinimum) div RequestedExtra
  else Bookmarks := BookmarkMinimum;
  Preview := Budget - Bookmarks;
end;

end.
