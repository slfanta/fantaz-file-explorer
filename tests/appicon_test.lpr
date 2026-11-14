program AppIconTest;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, Graphics, IntfGraphics, Types, SysUtils, LCLType, Windows;

{$R *.res}

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure CheckIcon(Icon: TIcon; const Description: String);
const
  Sizes: array[0..8] of Integer = (16, 20, 24, 32, 40, 48, 64, 128, 256);
var
  I: Integer;
  Pixels: TLazIntfImage;
begin
  Check(Icon.Count = Length(Sizes), Description + ': all nine sizes load');
  for I := 0 to High(Sizes) do
  begin
    Icon.Current := Icon.GetBestIndexForSize(Types.Size(Sizes[I], Sizes[I]));
    Check((Icon.Width = Sizes[I]) and (Icon.Height = Sizes[I]), Description + ': exact size available');
    Check(Icon.Handle <> 0, Description + ': native Windows icon handle is usable');
    Pixels := Icon.CreateIntfImage;
    try
      Check(Pixels.Colors[0, 0].Alpha = 0, Description + ': exterior is transparent');
      with Pixels.Colors[Sizes[I] div 2, Sizes[I] div 2] do
        Check((Alpha = $FFFF) and (Red > $F000) and (Green > $F000) and (Blue > $F000),
          Description + ': white cursor remains opaque');
    finally Pixels.Free; end;
  end;
end;

var
  Icon: TIcon;
  Module: HMODULE;
begin
  try
    Application.Initialize;
    Icon := TIcon.Create;
    try
      Icon.LoadFromFile(ParamStr(1));
      CheckIcon(Icon, 'Source ICO');
      Icon.Clear;
      // The same load that startup/tray/About use, with the actual app icon.
      Icon.LoadFromResourceName(HInstance, 'MAINICON');
      CheckIcon(Icon, 'Embedded MAINICON');
      if ParamCount >= 2 then
      begin
        Module := LoadLibraryExW(PWideChar(UTF8Decode(ExpandFileName(ParamStr(2)))), 0,
          LOAD_LIBRARY_AS_DATAFILE or LOAD_LIBRARY_AS_IMAGE_RESOURCE);
        Check(Module <> 0, 'Open packaged executable resources');
        try
          Icon.Clear;
          Icon.LoadFromResourceName(Module, 'MAINICON');
          CheckIcon(Icon, 'Packaged executable MAINICON');
        finally FreeLibrary(Module); end;
      end;
    finally Icon.Free; end;
    WriteLn('Lazarus source/resource icon loading, all sizes, native handles and alpha checks passed.');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
