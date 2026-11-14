program PreviewTextTest;

{$mode objfpc}{$H+}

uses Classes, SysUtils, LazFileUtils, uPreviewTextWorker;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Root, FileName, Expected: String;
  Worker: TPreviewTextWorker;
  Stream: TFileStream;
  Wide: UnicodeString;
  Bom: Word;
begin
  if ParamCount <> 1 then raise Exception.Create('Pass a new fixture directory');
  Root := ExpandFileNameUTF8(ParamStr(1));
  Check(not DirectoryExistsUTF8(Root), 'Use isolated fixtures');
  Check(ForceDirectoriesUTF8(Root), 'Create fixtures');
  Check(IsPreviewTextFile('example.CSV') and IsPreviewTextFile('example.json') and
    IsPreviewTextFile('example.xml') and IsPreviewTextFile('README') and
    not IsPreviewTextFile('example.exe'), 'Recognize text formats and avoid binary executables');
  Expected := '{"name":"' + #$E6#$B8#$AC#$E8#$A9#$A6 + '"}';
  FileName := Root + '/utf8.json';
  Stream := TFileStream.Create(FileName, fmCreate);
  try Stream.WriteBuffer(Expected[1], Length(Expected)); finally Stream.Free; end;
  Worker := TPreviewTextWorker.Create(FileName);
  try
    Worker.WaitFor;
    Check((Worker.Error = '') and (Worker.Contents = Expected) and not Worker.Truncated, 'UTF-8 JSON preserves Unicode');
  finally Worker.Free; end;
  Check(RenameFileUTF8(FileName, FileName + '.unlocked'), 'Text preview releases the file');
  FileName := Root + '/utf16.xml';
  Wide := UTF8Decode(Expected);
  Bom := $FEFF;
  Stream := TFileStream.Create(FileName, fmCreate);
  try
    Stream.WriteBuffer(Bom, 2);
    Stream.WriteBuffer(Wide[1], Length(Wide) * 2);
  finally Stream.Free; end;
  Worker := TPreviewTextWorker.Create(FileName);
  try
    Worker.WaitFor;
    Check((Worker.Error = '') and (Worker.Contents = Expected), 'UTF-16 text converts to readable Unicode');
  finally Worker.Free; end;
  FileName := Root + '/large.log';
  Expected := StringOfChar('x', PreviewTextLimit * 2);
  Stream := TFileStream.Create(FileName, fmCreate);
  try Stream.WriteBuffer(Expected[1], Length(Expected)); finally Stream.Free; end;
  Worker := TPreviewTextWorker.Create(FileName);
  try
    Worker.WaitFor;
    Check((Worker.Error = '') and Worker.Truncated and (Length(Worker.Contents) = PreviewTextLimit), 'Large text reads only a bounded prefix');
  finally Worker.Free; end;
  FileName := Root + '/binary.txt';
  Expected := 'a' + #0 + 'binary';
  Stream := TFileStream.Create(FileName, fmCreate);
  try Stream.WriteBuffer(Expected[1], Length(Expected)); finally Stream.Free; end;
  Worker := TPreviewTextWorker.Create(FileName);
  try
    Worker.WaitFor;
    Check(Worker.Error <> '', 'Mislabelled binary content is rejected');
  finally Worker.Free; end;
  WriteLn('Text format detection, UTF-8/UTF-16, read limits, source release and binary-content checks passed.');
end.
