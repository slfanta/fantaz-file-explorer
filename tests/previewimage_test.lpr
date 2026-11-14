program PreviewImageTest;

{$mode objfpc}{$H+}

uses SysUtils, uPreviewImageWorker;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Worker: TPreviewImageWorker;
  Pixels: TBytes;
begin
  if not (ParamCount in [2, 3]) then raise Exception.Create('Pass a 2400x1600 image, an invalid image and optionally a video fixture');
  Worker := TPreviewImageWorker.Create(ParamStr(1));
  try
    Worker.WaitFor;
    Check(Worker.Error = '', 'Valid image decodes');
    Check((Worker.ImageWidth = 1600) and (Worker.ImageHeight = 1067), 'Large image is bounded and preserves aspect ratio');
    Pixels := Worker.Pixels;
    Check(Length(Pixels) = 1600 * 1067 * 4, 'Only scaled pixels are retained');
  finally
    Worker.Free;
  end;
  if ParamCount = 3 then
  begin
    Worker := TPreviewImageWorker.Create(ExpandFileName(ParamStr(3)), True);
    try
      Worker.WaitFor;
      Check((Worker.Error = '') and (Worker.ImageWidth > 0) and (Worker.ImageHeight > 0), 'Video still thumbnail is available without a player: ' + Worker.Error);
      Check((Worker.ImageWidth <= 320) and (Worker.ImageHeight <= 320) and
        (Length(Worker.Pixels) <= 320 * 320 * 4), 'Video thumbnail uses bounded resolution and memory');
    finally
      Worker.Free;
    end;
  end;
  Check(RenameFile(ParamStr(1), ParamStr(1) + '.unlocked'), 'Decoder releases the source file');
  Check(RenameFile(ParamStr(1) + '.unlocked', ParamStr(1)), 'Restore source fixture');
  Worker := TPreviewImageWorker.Create(ParamStr(2));
  try
    Worker.WaitFor;
    Check((Worker.Error <> '') and (Length(Worker.Pixels) = 0), 'Invalid image reports an error without retaining a bitmap');
  finally
    Worker.Free;
  end;
  WriteLn('Scaled image decoding, bounded pixel storage, file release and invalid-image checks passed.');
end.
