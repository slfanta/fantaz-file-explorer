program FolderBookmarksTest;

{$mode objfpc}{$H+}

uses Classes, SysUtils, LazFileUtils, uFolderBookmarks;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure CheckBookmarkLabels(const Root: String);
var
  Store, Reloaded, Imported: TFolderBookmarks;
  A, B, OriginalPath, LabelText, FileName, ExportFile: String;
  Marker: TStringList;
  Raised: Boolean;
begin
  A := Root + '/rename/one/shared';
  B := Root + '/rename/two/shared';
  Check(ForceDirectoriesUTF8(A) and ForceDirectoriesUTF8(B), 'Create same-named folders');
  LabelText := 'Shared - work / ' + #$E6#$B8#$AC#$E8#$A9#$A6;
  FileName := Root + '/labels.json';
  ExportFile := Root + '/labels.' + FolderBookmarksExtension;
  Store := TFolderBookmarks.Create(FileName);
  Marker := TStringList.Create;
  try
    Marker.Text := 'Keep the actual folder and its contents';
    Marker.SaveToFile(A + '/original.txt');
    Store.Add(A);
    Store.Add(B);
    Check((Store.DisplayNames[0] = 'shared') and (Store.DisplayNames[1] = 'shared'), 'Default names use the folder basename');
    OriginalPath := Store[0];
    Store.Rename(0, '  ' + LabelText + '  ');
    Check((Store.Count = 2) and (Store[0] = OriginalPath) and (Store.DisplayNames[0] = LabelText), 'Rename trims the label and keeps the target path');
    Check((Store.DisplayNames[1] = 'shared') and DirectoryExistsUTF8(B), 'Same-named folders remain independent');
    Check(DirectoryExistsUTF8(A) and FileExistsUTF8(A + '/original.txt'), 'Renaming a bookmark preserves the actual directory and its contents');
    Store.Move(0, 2);
    Check((Store[1] = OriginalPath) and (Store.DisplayNames[1] = LabelText), 'Reordering moves the label with its path');
    Store.Remove(0);
    Store.Add(B);
    Check((Store.DisplayNames[0] = LabelText) and (Store.DisplayNames[1] = 'shared'), 'Remove and add keep labels aligned');
    Store.Save;
    Reloaded := TFolderBookmarks.Create(FileName);
    try
      Reloaded.Load;
      Check((Reloaded[0] = OriginalPath) and (Reloaded.DisplayNames[0] = LabelText) and
        (Reloaded.DisplayNames[1] = 'shared'), 'Custom Unicode labels survive restart');
    finally
      Reloaded.Free;
    end;
    Store.ExportToFile(ExportFile);
    Imported := TFolderBookmarks.Create(Root + '/labels-imported.json');
    try
      Check(Imported.ImportFromFile(ExportFile) = 2, 'Import labeled bookmarks');
      Check((Imported.DisplayNames[0] = LabelText) and (Imported[0] = OriginalPath), 'Export/import preserves labels and destinations');
      Imported.Rename(0, 'My local hint');
      Check((Imported.ImportFromFile(ExportFile) = 0) and (Imported.DisplayNames[0] = 'My local hint'), 'Duplicate imports retain existing custom labels');
    finally
      Imported.Free;
    end;
    Raised := False;
    try Store.Rename(0, '  '); except on E: Exception do Raised := True; end;
    Check(Raised and (Store.DisplayNames[0] = LabelText), 'Blank names are rejected without changing the label');
    Raised := False;
    try Store.Rename(0, 'two' + #10 + 'lines'); except on E: Exception do Raised := True; end;
    Check(Raised and (Store.DisplayNames[0] = LabelText), 'Multiline names are rejected');
    // An old document has no optional name field and still loads normally.
    Marker.Text := '{"version":1,"bookmarks":[{"kind":"folder","path":"' +
      StringReplace(OriginalPath, '\', '\\', [rfReplaceAll]) + '"}]}';
    Marker.SaveToFile(Root + '/old-labels.json');
    Reloaded := TFolderBookmarks.Create(Root + '/old-labels.json');
    try
      Reloaded.Load;
      Check((Reloaded.Count = 1) and (Reloaded.DisplayNames[0] = 'shared'), 'Existing unlabeled documents remain compatible');
      Marker.Text := '{invalid json';
      Marker.SaveToFile(Root + '/old-labels.json');
      try Reloaded.Load; except on E: Exception do ; end;
      Raised := False;
      try Reloaded.Rename(0, 'Must not replace damaged file'); except on E: Exception do Raised := True; end;
      Check(Raised and (Reloaded.DisplayNames[0] = 'shared'), 'Failed writes preserve the previous displayed name');
    finally
      Reloaded.Free;
    end;
  finally
    Marker.Free;
    Store.Free;
  end;
end;

procedure CheckExplicitSave(const Root: String);
var
  Store, Restarted, Imported: TFolderBookmarks;
  A, B, FileName, ExportFile: String;
  Raised: Boolean;
begin
  A := Root + '/save/one'; B := Root + '/save/two';
  Check(ForceDirectoriesUTF8(A) and ForceDirectoriesUTF8(B), 'Create explicit-save fixtures');
  FileName := Root + '/explicit.json';
  ExportFile := Root + '/explicit.fbm';
  Store := TFolderBookmarks.Create(FileName);
  try
    Store.Load;
    Store.Add(A);
    Check(Store.Modified and not FileExistsUTF8(FileName), 'Adding changes memory only');
    Store.ExportToFile(ExportFile);
    Check(Store.Modified and not FileExistsUTF8(FileName), 'Export is independent of saving the startup list');
    Store.SavePreferences(False, 290);
    Restarted := TFolderBookmarks.Create(FileName);
    try
      Restarted.Load;
      Check((Restarted.Count = 0) and not Restarted.PaneVisible, 'Preference writes do not save pending additions');
    finally Restarted.Free; end;
    Store.Save;
    Check(not Store.Modified, 'Explicit Save establishes the startup snapshot');
    Store.Add(B); Store.Rename(0, 'Temporary hint'); Store.Move(0, 2); Store.Remove(1);
    Store.SavePreferences(True, 310);
    Restarted := TFolderBookmarks.Create(FileName);
    try
      Restarted.Load;
      Check((Restarted.Count = 1) and (Restarted.IndexOfPath(A) = 0) and
        (Restarted.DisplayNames[0] = 'one'), 'Unsaved add/rename/reorder/remove are discarded on restart');
    finally Restarted.Free; end;
    Store.Load;
    Check(not Store.Modified and (Store.IndexOfPath(A) = 0), 'Refresh restores the last saved list');
    Store.Add(B); Store.Rename(0, 'Saved hint'); Store.Move(0, 2);
    // Make the backup destination unusable without altering the original file.
    if FileExistsUTF8(FileName + '.previous') then DeleteFileUTF8(FileName + '.previous');
    Check(ForceDirectoriesUTF8(FileName + '.previous'), 'Block atomic backup for failure test');
    Raised := False;
    try Store.Save; except on E: Exception do Raised := True; end;
    Check(Raised and Store.Modified and (Store.IndexOfPath(B) = 0), 'Failed Save keeps the pending list for retry');
    Check(RemoveDirUTF8(FileName + '.previous'), 'Remove isolated save-failure fixture');
    Restarted := TFolderBookmarks.Create(FileName);
    try
      Restarted.Load;
      Check((Restarted.Count = 1) and (Restarted.DisplayNames[0] = 'one'), 'Failed Save preserves the prior startup snapshot');
    finally Restarted.Free; end;
    Store.Save;
    Restarted := TFolderBookmarks.Create(FileName);
    try
      Restarted.Load;
      Check((Restarted.Count = 2) and (Restarted.IndexOfPath(B) = 0) and
        (Restarted.DisplayNames[1] = 'Saved hint'), 'Explicit Save persists ordering and custom labels');
    finally Restarted.Free; end;
    Imported := TFolderBookmarks.Create(Root + '/pending-import.json');
    try
      Check(Imported.ImportFromFile(ExportFile) = 1, 'Import creates pending changes');
      Imported.SavePreferences(True, 230);
      Restarted := TFolderBookmarks.Create(Root + '/pending-import.json');
      try
        Restarted.Load;
        Check(Restarted.Count = 0, 'Import does not save the startup list');
        Imported.Save;
        Restarted.Load;
        Check(Restarted.Count = 1, 'Explicit Save publishes imported bookmarks');
      finally Restarted.Free; end;
    finally Imported.Free; end;
  finally Store.Free; end;
end;

procedure CheckItemKinds(const Root: String);
var Store, Reloaded, Imported: TFolderBookmarks; Target: TBookmarkTarget;
  Text: TStringList; FileName, ExportFile, MarkerFile: String; I: Integer;
  Raised: Boolean;
begin
  FileName := Root + '/item-kinds.json';
  ExportFile := Root + '/item-kinds.fbm';
  MarkerFile := Root + '/bookmark file ' + #$E6#$B8#$AC#$E8#$A9#$A6 + '.txt';
  Text := TStringList.Create;
  Store := TFolderBookmarks.Create(FileName);
  Reloaded := TFolderBookmarks.Create(FileName);
  Imported := TFolderBookmarks.Create(Root + '/items-imported.json');
  try
    Text.Text := 'Original file contents'; Text.SaveToFile(MarkerFile);
    Target := Default(TBookmarkTarget);
    Target.Kind := bkFile; Target.Path := MarkerFile;
    Check(Store.AddTarget(Target), 'Add an existing file');
    Check((Store[0] = ExpandFileNameUTF8(MarkerFile)) and (Store.Kinds[0] = bkFile), 'File path has no folder delimiter');
    Check(not Store.AddTarget(Target), 'File duplicate is rejected');
    Target.Kind := bkDrive; Target.Path := 'Z:\'; Target.Name := 'Disconnected drive (Z:)';
    Check(Store.AddTarget(Target), 'Drive bookmarking does not require attached media');
    Target.Kind := bkShellFolder; Target.Path := '\\\This PC\Test phone\'; Target.Name := 'Test phone';
    Check(Store.AddTarget(Target), 'Capture a virtual shell device without binding it');
    Target.Kind := bkShellFile; Target.Path := '\\\This PC\Test phone\Storage\photo.jpg'; Target.Name := 'Phone photo';
    Check(Store.AddTarget(Target), 'Capture a shell file without opening it');
    Store.Add(BookmarkThisPCPath);
    Check(Store.IndexOfPath(MarkerFile) = 0, 'This PC entry cannot match an unrelated file');
    Store.Rename(0, 'My file hint');
    Store.Move(0, Store.Count);
    Check((Store.Kinds[Store.Count - 1] = bkFile) and (Store.DisplayNames[Store.Count - 1] = 'My file hint'), 'Type/label/path move together');
    Store.SavePreferences(False, 230);
    Reloaded.Load;
    Check(Reloaded.Count = 0, 'Typed pending bookmarks are excluded from preference saves');
    Store.Save;
    Reloaded.Load;
    Check((Reloaded.Count = 5) and not Reloaded.Modified, 'All kinds survive explicit Save/restart');
    for I := 0 to Store.Count - 1 do
      Check((Store[I] = Reloaded[I]) and (Store.Kinds[I] = Reloaded.Kinds[I]) and
        (Store.DisplayNames[I] = Reloaded.DisplayNames[I]), 'Types, names and paths round-trip together');
    Store.ExportToFile(ExportFile);
    Check(Imported.ImportFromFile(ExportFile) = 5, 'Import all item kinds');
    Check(Imported.ImportFromFile(ExportFile) = 0, 'Import skips typed duplicates');
    Check(DeleteFileUTF8(MarkerFile), 'Remove only the generated file fixture');
    Reloaded.Load;
    Check((Reloaded.Count = 5) and (Reloaded.Kinds[4] = bkFile), 'Unavailable file bookmarks survive startup');
    Store.Remove(0);
    Check((Store.Kinds[0] = bkShellFolder) and Store.Modified, 'Remove preserves remaining type order');
    Store.Load;
    Check((Store.Kinds[0] = bkDrive) and not Store.Modified, 'Refresh discards unsaved typed removal');
    Text.LoadFromFile(ExportFile);
    Text.Text := StringReplace(Text.Text, 'shell-folder', 'unknown-device', [rfReplaceAll]);
    Text.SaveToFile(ExportFile + '.invalid');
    Raised := False;
    try Imported.ImportFromFile(ExportFile + '.invalid'); except on E: Exception do Raised := True; end;
    Check(Raised and (Imported.Count = 5), 'Invalid typed import preserves the full displayed list');
  finally Imported.Free; Reloaded.Free; Store.Free; Text.Free; end;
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
    Check(Store.Add(BookmarkThisPCPath), 'This PC can be bookmarked without a filesystem path');
    Check(not Store.Add(BookmarkThisPCPath), 'This PC is not duplicated');
    Check(Store.DisplayNames[0] = 'This PC', 'This PC has a readable default name');
    Store.Rename(0, 'My drives');
    ExportFile := Root + '/This PC.' + FolderBookmarksExtension;
    Store.ExportToFile(ExportFile);
    Imported := TFolderBookmarks.Create(Root + '/this-pc-imported.json');
    try
      Check((Imported.ImportFromFile(ExportFile) = 1) and (Imported[0] = BookmarkThisPCPath) and
        (Imported.DisplayNames[0] = 'My drives'), 'This PC kind and custom name survive export/import');
    finally
      Imported.Free;
    end;
    Store.Remove(0);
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
    Store.Save;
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
      Imported.Save;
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
        Reloaded.Save;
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
  CheckBookmarkLabels(Root);
  CheckExplicitSave(Root);
  CheckItemKinds(Root);
  WriteLn('Bookmark persistence, path matching, export/import, merge order, Unicode, duplicate prevention, invalid-import preservation, insertion-order moves, missing-path and corruption checks passed.');
end.
