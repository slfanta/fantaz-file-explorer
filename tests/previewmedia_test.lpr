program PreviewMediaTest;

{$mode objfpc}{$H+}

uses Windows, ActiveX, ComObj, SysUtils, WMPLib_1_0_TLB, ActiveXContainer;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure Pump(Milliseconds: Integer);
var
  UntilTime: QWord;
  Msg: TMsg;
begin
  UntilTime := GetTickCount64 + QWord(Milliseconds);
  repeat
    while PeekMessage(Msg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(Msg);
      DispatchMessage(Msg);
    end;
    Sleep(10);
  until GetTickCount64 >= UntilTime;
end;

procedure CheckPlayback(const FileName: String);
var
  Player: IWMPPlayer4;
  Container: TActiveXContainer;
  Host: HWND;
  Deadline: QWord;
  BeforePause, Duration: Double;
  FileHandle: THandle;
begin
  Player := CoWindowsMediaPlayer.Create;
  Player.settings.autoStart := False;
  Player.settings.enableErrorDialogs := False;
  Player.settings.invokeURLs := False;
  Player.settings.mute := True;
  Player.uiMode := 'none';
  Player.enableContextMenu := False;
  Host := CreateWindowExW(0, 'STATIC', '', WS_POPUP or WS_CLIPCHILDREN, 0, 0, 320, 200, 0, 0, HInstance, nil);
  Check(Host <> 0, 'Create isolated playback host');
  Container := TActiveXContainer.Create(nil);
  try
    Container.Handle := Host;
    Container.ComServer := Player;
    Container.Active := True;
    Player.URL := UTF8Decode(ExpandFileName(FileName));
    Player.controls.play;
    Deadline := GetTickCount64 + 10000;
    repeat Pump(50); until (Player.playState = wmppsPlaying) or (GetTickCount64 >= Deadline);
    Check(Player.playState = wmppsPlaying, 'Native player starts fixture');
    Pump(700);
    Check(Player.controls.currentPosition > 0, 'Playback progress advances');
    Duration := Player.currentMedia.duration;
    Check(Duration > 10, 'Duration becomes available');
    Player.controls.pause;
    Pump(100);
    BeforePause := Player.controls.currentPosition;
    Pump(300);
    Check((Player.playState = wmppsPaused) and (Abs(Player.controls.currentPosition - BeforePause) < 0.2), 'Pause freezes playback progress');
    Player.controls.currentPosition := Duration / 2;
    Pump(150);
    Check(Abs(Player.controls.currentPosition - Duration / 2) < 0.5, 'Seeking moves to the requested position');
    Player.controls.play;
    Pump(250);
    Check(Player.playState = wmppsPlaying, 'Playback resumes');
    Player.controls.stop;
    Player.close;
  finally
    Container.Free;
    Player := nil;
    DestroyWindow(Host);
  end;
  Pump(100);
  FileHandle := FileOpen(FileName, fmOpenReadWrite or fmShareExclusive);
  Check(FileHandle <> THandle(-1), 'Released preview no longer locks the source');
  FileClose(FileHandle);
end;

begin
  if ParamCount <> 2 then raise Exception.Create('Pass video and audio fixture paths');
  OleCheck(OleInitialize(nil));
  try
    CheckPlayback(ParamStr(1));
    CheckPlayback(ParamStr(2));
  finally
    OleUninitialize;
  end;
  WriteLn('Native video/audio playback, progress, pause, seeking, resume and source-release checks passed.');
end.
