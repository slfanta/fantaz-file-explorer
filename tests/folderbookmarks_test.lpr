program FolderBookmarksTest;

{$mode objfpc}{$H+}

uses Classes, SysUtils, LazFileUtils, uFolderBookmarks;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Store, Reloaded: TFolderBookmarks;
  Root, A, B, C, FileName, Saved, Corrupt: String;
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
  WriteLn('Bookmark persistence, duplicate prevention, insertion-order moves, folder preservation, missing-path and corruption checks passed.');
end.
