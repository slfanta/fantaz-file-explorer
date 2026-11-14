program ThisPCTest;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, Controls, SysUtils, Windows, Variants,
  uThisPCPath, uThisPCFileSource, uFileSource, uFile, uFileProperty,
  uFileSourceProperty, uFileSourceOperationTypes, uVfsModule, uFileSystemFileSource,
  uWin32WidgetSetDark, uDarkStyle;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure CheckFrameCursors;
const
  Hits: array[0..7] of Integer = (HTLEFT, HTRIGHT, HTTOP, HTBOTTOM,
    HTTOPLEFT, HTBOTTOMRIGHT, HTTOPRIGHT, HTBOTTOMLEFT);
  Cursors: array[0..7] of PtrUInt = (32644, 32644, 32645, 32645,
    32642, 32642, 32643, 32643);
var
  Form: TForm;
  Previous: HCURSOR;
  I: Integer;
begin
  g_darkModeEnabled := True;
  ApplyDarkStyle;
  Form := TForm.CreateNew(nil);
  Previous := Windows.GetCursor;
  try
    Form.BorderStyle := bsSizeable;
    Form.HandleNeeded;
    Check((GetWindowLongPtr(Form.Handle, GWL_STYLE) and WS_THICKFRAME) <> 0, 'Native sizing frame is enabled');
    for I := 0 to High(Hits) do
    begin
      SendMessage(Form.Handle, WM_SETCURSOR, Form.Handle, Hits[I] or (WM_MOUSEMOVE shl 16));
      Check(Windows.GetCursor = LoadCursor(0, PChar(Cursors[I])), 'Native border/corner cursor follows hit test ' + IntToStr(Hits[I]));
    end;
    WriteLn('Native dark-window resize cursors passed for all four edges and corners.');
  finally
    Windows.SetCursor(Previous);
    Form.Free;
  end;
end;

var
  Source, LocalSource: IFileSource;
  Files: TFiles;
  AFile, Cloned: TFile;
  Mask: DWORD;
  ExpectedCount, I: Integer;
  Root: UnicodeString;
  Available, Total, Free: Int64;
  FreeProperty, UsedProperty: TFileVariantProperty;
  Columns: TFileSourceFields;
begin
  Application.Initialize;
  CheckFrameCursors;
  RegisterVirtualFileSource('This PC', ThisPCPath, TThisPCFileSource);
  Check(gVfsModuleList.GetFileSource(ThisPCPath) = TThisPCFileSource, 'Canonical path resolves through VFS');
  Check(gVfsModuleList.FindFileSource('TThisPCFileSource') = TThisPCFileSource, 'Tab persistence resolves source class');
  Source := TThisPCFileSource.GetFileSource;
  LocalSource := TFileSystemFileSource.GetFileSource;
  Check(LocalSource.GetRootParentPath('C:\') = ThisPCPath, 'Drive Up resolves through the generic root-parent contract');
  Check(LocalSource.GetRootParentPath('\\server\share\') = '', 'UNC roots retain existing behavior');
  Check(Source.GetRootParentPath(ThisPCPath) = '', 'This PC does not create a parent cycle');
  Check(Source.IsPathAtRoot(ThisPCPath) and (Source.GetParentDir(ThisPCPath) = ''), 'This PC is the topmost directory');
  Check(fspNoneParent in Source.Properties, 'Up cannot escape This PC through older source history');
  Check(Source.GetOperationsTypes = [fsoList], 'Drive links cannot be deleted, renamed or copied as volumes');
  Check(Source.GetRealPath(ThisPCPath + 'C:') = 'C:\', 'Drive link resolves to actual root');
  Check(Source.GetRealPath(ThisPCPath) = ThisPCPath, 'This PC remains a virtual directory');
  Check(Source.GetDefaultView(Columns) and (Length(Columns) = 4), 'Native columns expose name, capacity, free and used');
  Files := Source.GetFiles(ThisPCPath);
  try
    Mask := GetLogicalDrives;
    ExpectedCount := 0;
    for I := 0 to 25 do if (Mask and (DWORD(1) shl I)) <> 0 then Inc(ExpectedCount);
    Check(Files.Count = ExpectedCount, 'Drive count matches Windows logical drives');
    for I := 0 to Files.Count - 1 do
    begin
      AFile := Files[I];
      Check(AFile.IsDirectory and AFile.IsLinkToDirectory, 'Each volume is a navigable directory link');
      Check(Source.GetRealPath(AFile.FullPath) = AFile.LinkProperty.LinkTo, 'Normal/new-tab drive paths agree');
      if AFile.SizeProperty.IsValid then
      begin
        Root := UTF8Decode(AFile.LinkProperty.LinkTo);
        Check(GetDiskFreeSpaceExW(PWideChar(Root), Available, Total, @Free), 'Windows capacity query succeeds');
        Check(AFile.Size = Total, 'Listed total matches full 64-bit Windows total');
        FreeProperty := TFileVariantProperty(AFile.Properties[TFilePropertyType(Ord(fpVariant) + 1)]);
        UsedProperty := TFileVariantProperty(AFile.Properties[TFilePropertyType(Ord(fpVariant) + 2)]);
        Check(Abs(Int64(FreeProperty.Value) - Free) < 256 * 1024 * 1024, 'Free agrees within concurrent disk activity');
        Check(Int64(FreeProperty.Value) + Int64(UsedProperty.Value) = AFile.Size, 'Used plus free equals total without overflow');
        Cloned := AFile.Clone;
        try
          Check(Cloned.Properties[fpVariant].Format(nil) = AFile.Properties[fpVariant].Format(nil), 'Property formatting survives normal file cloning');
          Check(VarIsNumeric(TFileVariantProperty(Cloned.Properties[fpVariant]).Value), 'Sorting retains numeric capacity');
        finally Cloned.Free; end;
        WriteLn(Source.GetDisplayFileName(AFile), ': ', AFile.Properties[fpVariant].Format(nil),
          ' total, ', FreeProperty.Format(nil), ' free');
      end;
    end;
    WriteLn('VFS registration, persisted source, directory links, drive count and 64-bit space checks passed.');
  finally Files.Free; end;
end.
