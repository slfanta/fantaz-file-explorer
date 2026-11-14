program FolderBookmarksTest;

{$mode objfpc}{$H+}

uses Classes, SysUtils, LazFileUtils, uFolderBookmarks;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Store, Reloaded, Imported: TFolderBookmarks;
  Root, A, B, C, FileName, Saved, Corrupt, ExportFile, ImportFile, BeforeImport: String;
  Text: TStringList;
  Raised: Boolean;
begin
  if ParamCount <> 1 then raise Exception.Create('Pass an isolated fixture directory');
  Root := ExpandFileNameUTF8(ParamStr(1));
  if DirectoryExistsUTF8(Root) then raise Exception.Create('The test fixture must not already exist');
  Check(ForceDirectoriesUTF8(Root), 'Create isolated fixture');
  A := Root + '/folder with spaces';
  B := Root + '/brackets [one] & two';
  C := Root + '/third folder ' + #$E6#$B8#$AC#$E8#$A9#$A6;
  Check(ForceDirectoriesUTF8(A) and ForceDirectoriesUTF8(B) and ForceDirectoriesUTF8(C), 'Create folders');
  FileName := Root + '/bookmarks.json';
  Store := TFolderBookmarks.Create(FileName);
  try
    Store.Load;
    Check((Store.Count = 0) and Store.PaneVisible, 'First-run pane starts empty and visible');
    Check(Store.Add(A), 'Add first folder');
    Check(not Store.Add(A + '/'), 'Trailing slash must not create a duplicate');
    {$IFDEF MSWINDOWS}
    Check(not Store.Add(UpperCase(A)), 'Windows folder identity ignores case');
    {$ENDIF}
    Check(Store.Add(B) and Store.Add(C), 'Add other folders');
    Store.Move(0, 3);
    Check((Pos('brackets', Store[0]) > 0) and (Pos('third folder', Store[1]) > 0) and
      (Pos('folder with spaces', Store[2]) > 0), 'Drag first item to end');
    Store.Move(2, 0);
    Check(Pos('folder with spaces', Store[0]) > 0, 'Drag last item to beginning');
    Store.Move(0, 1);
    Check(Pos('folder with spaces', Store[0]) > 0, 'Drop at adjacent insertion boundary is a no-op');
    Store.Remove(1);
    Check(DirectoryExistsUTF8(B), 'Removing a bookmark must preserve the actual folder');
    Store.SavePreferences(False, 250);
    Check(Store.IndexOfPath(A + '/') = 0, 'Current-folder matching normalizes separators');
    Check(Store.IndexOfPath(B) = -1, 'Unbookmarked folders do not match');
    Check(Store.IndexOfPath('') = -1, 'Virtual and absent paths do not match a bookmark');
    {$IFDEF MSWINDOWS}
    Check(Store.IndexOfPath(UpperCase(C)) = 1, 'Current-folder matching ignores Windows path case');
    {$ENDIF}
    ExportFile := Root + '/Fantaz Bookmarks.' + FolderBookmarksExtension;
    Store.ExportToFile(ExportFile);
    Check(FileExistsUTF8(ExportFile), 'Export uses the searchable Fantaz Bookmarks extension');
    ImportFile := Root + '/imported.json';
    Imported := TFolderBookmarks.Create(ImportFile);
    Text := TStringList.Create;
    try
      Imported.Load;
      Imported.Add(B);
      Imported.SavePreferences(True, 280);
      Check(Imported.ImportFromFile(ExportFile) = 2, 'Import merges new bookmarks');
      Check((Imported.Count = 3) and (Imported.IndexOfPath(B) = 0) and
        (Imported.IndexOfPath(A) = 1) and (Imported.IndexOfPath(C) = 2),
        'Import keeps the current order then appends exported order and Unicode paths');
      Check(Imported.PaneVisible and (Imported.PaneWidth = 280), 'Import does not replace pane preferences');
      Check(Imported.ImportFromFile(ExportFile) = 0, 'Repeated imports skip duplicates');
      Text.LoadFromFile(ImportFile);
      BeforeImport := Text.Text;
      Text.Text := '{"format":"Fantaz Bookmarks","version":1,"bookmarks":[' +
        '{"kind":"folder","path":"' + StringReplace(Root + '/new folder', '\', '\\', [rfReplaceAll]) + '"},' +
        '{"kind":"folder","path":"relative/path"}]}';
      Text.SaveToFile(ExportFile + '.invalid');
      Raised := False;
      try Imported.ImportFromFile(ExportFile + '.invalid'); except on E: Exception do Raised := True; end;
      Check(Raised and (Imported.Count = 3), 'A later invalid path rejects the whole import');
      Text.LoadFromFile(ImportFile);
      Check(Text.Text = BeforeImport, 'Invalid import preserves the saved list byte for byte');
      Text.Text := '{"format":"Other application","version":1,"bookmarks":[]}';
      Text.SaveToFile(ExportFile + '.invalid');
      Raised := False;
      try Imported.ImportFromFile(ExportFile + '.invalid'); except on E: Exception do Raised := True; end;
      Check(Raised, 'Import rejects unrelated documents');
      Text.Text := '{"format":"Fantaz Bookmarks","version":999,"bookmarks":[]}';
      Text.SaveToFile(ExportFile + '.invalid');
      Raised := False;
      try Imported.ImportFromFile(ExportFile + '.invalid'); except on E: Exception do Raised := True; end;
      Check(Raised, 'Import rejects unsupported versions');
      Raised := False;
      try Store.ExportToFile(FileName); except on E: Exception do Raised := True; end;
      Check(Raised, 'Export cannot overwrite the live settings document');
      Reloaded := TFolderBookmarks.Create(ImportFile);
      try
        Reloaded.Load;
        Reloaded.Remove(0);
      finally
        Reloaded.Free;
      end;
      Imported.Load;
      Check((Imported.Count = 2) and (Imported.IndexOfPath(B) = -1), 'Refresh reloads external changes into an existing store');
      Text.Text := '{invalid json';
      Text.SaveToFile(ImportFile);
      Raised := False;
      try Imported.Load; except on E: Exception do Raised := True; end;
      Check(Raised and (Imported.Count = 2), 'Failed refresh keeps the displayed list');
      Text.Text := BeforeImport;
      Text.SaveToFile(ImportFile);
      Imported.Load;
      Check((Imported.Count = 3) and (Imported.LoadError = ''), 'Refresh recovers after the file is repaired');
    finally
      Text.Free;
      Imported.Free;
    end;
    Check(RenameFileUTF8(C, C + '.moved'), 'Temporarily move an exported folder');
    Imported := TFolderBookmarks.Create(Root + '/missing-import.json');
    try
      Check(Imported.ImportFromFile(ExportFile) = 2, 'Import retains folders unavailable on this computer');
      Check(not DirectoryExistsUTF8(Imported[1]), 'Missing bookmark retains the exported path');
    finally
      Imported.Free;
      Check(RenameFileUTF8(C + '.moved', C), 'Restore exported folder');
    end;
    Reloaded := TFolderBookmarks.Create(FileName);
    try
      Reloaded.Load;
      Check((Reloaded.Count = 2) and (Reloaded[0] = Store[0]) and (Reloaded[1] = Store[1]), 'Order and paths survive restart');
      Check(not Reloaded.PaneVisible and (Reloaded.PaneWidth = 250), 'Pane preferences survive restart');
    finally
      Reloaded.Free;
    end;
    Check(RenameFileUTF8(FileName, FileName + '.interrupted'), 'Simulate interrupted publication');
    Reloaded := TFolderBookmarks.Create(FileName);
    try
      Reloaded.Load;
      Check(Reloaded.Count > 0, 'Recover retained previous state when publication was interrupted');
    finally
      Reloaded.Free;
    end;
    Check(RenameFileUTF8(FileName + '.interrupted', FileName), 'Restore primary test document');
    Raised := False;
    try Store.Add(Root + '/missing'); except on E: Exception do Raised := True; end;
    Check(Raised and (Store.Count = 2), 'Missing folders cannot be added');
    Text := TStringList.Create;
    try
      Text.LoadFromFile(FileName);
      Saved := Text.Text;
      Check(Saved <> '', 'Saved document is not empty');
      Corrupt := '{invalid json';
      Text.Text := Corrupt;
      Text.SaveToFile(FileName);
      Reloaded := TFolderBookmarks.Create(FileName);
      try
        Raised := False;
        try Reloaded.Load; except on E: Exception do Raised := True; end;
        Check(Raised, 'Corrupt data is reported');
        Raised := False;
        try Reloaded.Add(A); except on E: Exception do Raised := True; end;
        Check(Raised, 'Corrupt data cannot be overwritten by an add');
        Text.LoadFromFile(FileName);
        Check(Trim(Text.Text) = Corrupt, 'Original corrupt file is preserved');
      finally
        Reloaded.Free;
      end;
    finally
      Text.Free;
    end;
  finally
    Store.Free;
  end;
  WriteLn('Bookmark persistence, path matching, export/import, merge order, Unicode, duplicate prevention, invalid-import preservation, insertion-order moves, missing-path and corruption checks passed.');
end.
