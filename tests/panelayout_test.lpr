program PaneLayoutTest;

{$mode objfpc}{$H+}

uses SysUtils, uPaneLayout;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Width, Bookmarks, Preview, Center, Mode: Integer;
begin
  for Mode := 0 to 1 do
  begin
    Center := 240 + Mode * 120;
    for Width := 0 to 2200 do
    begin
      Bookmarks := 450;
      Preview := 900;
      FitSidePaneWidths(Width, Center, 120, 200, Bookmarks, Preview);
      Check((Bookmarks >= 0) and (Preview >= 0), 'Sidebar widths stay nonnegative');
      if Width >= Center then
        Check(Bookmarks + Preview <= Width - Center, 'File pane retains its reserved width')
      else Check(Bookmarks + Preview = 0, 'Sidebars cannot consume an undersized center');
      if Width >= Center + 320 then
        Check((Bookmarks >= 120) and (Preview >= 200), 'Sidebar minimums fit when space permits');
    end;
  end;
  Bookmarks := 210; Preview := 0;
  FitSidePaneWidths(800, 360, 120, 200, Bookmarks, Preview);
  Check((Bookmarks = 210) and (Preview = 0), 'Hidden preview consumes no space');
  Bookmarks := 0; Preview := 320;
  FitSidePaneWidths(800, 240, 120, 200, Bookmarks, Preview);
  Check((Bookmarks = 0) and (Preview = 320), 'Hidden bookmarks consume no space');
  WriteLn('Narrow-window, center-reservation, sidebar-minimum and hidden-pane checks passed.');
end.
