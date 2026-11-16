unit uMediaCollectionStyle;

{$mode objfpc}{$H+}

interface

uses SysUtils, Types, Graphics;

const
  MediaCollectionStyleFile = 'media-collection.ini';

type
  TMediaCollectionStyle = record
    ThumbnailWidth, MinimumWidth, MaximumWidth, ZoomStep: Integer;
    ColumnGap, RowGap, CaptionGap, CaptionHeight, OuterPadding: Integer;
    FontName: String;
    FontSize: Integer;
    Background, TextColor, ThumbnailBackground: TColor;
    HideExtension: Boolean;
    CacheWidth, CacheMiB: Integer;
  end;

function DefaultMediaCollectionStyle: TMediaCollectionStyle;
function LoadMediaCollectionStyle(const Path: String): TMediaCollectionStyle;
procedure WriteDefaultMediaCollectionStyle(const Path: String);
function MediaThumbnailHeight(Width: Integer): Integer;

implementation

uses Classes, IniFiles, Math;

function MediaThumbnailHeight(Width: Integer): Integer;
begin
  Result := Max(1, (Width * 9 + 8) div 16);
end;

function DefaultMediaCollectionStyle: TMediaCollectionStyle;
begin
  Result := Default(TMediaCollectionStyle);
  Result.ThumbnailWidth := 300;
  Result.MinimumWidth := 160;
  Result.MaximumWidth := 640;
  Result.ZoomStep := 32;
  Result.ColumnGap := 10;
  Result.RowGap := 28;
  Result.CaptionGap := 14;
  Result.CaptionHeight := 20;
  Result.OuterPadding := 16;
  Result.FontName := {$IFDEF MSWINDOWS}'Segoe UI'{$ELSE}'sans-serif'{$ENDIF};
  Result.FontSize := 9;
  Result.Background := RGBToColor(24, 24, 24);
  Result.TextColor := RGBToColor(245, 245, 245);
  Result.ThumbnailBackground := clBlack;
  Result.HideExtension := True;
  Result.CacheWidth := 640;
  Result.CacheMiB := 48;
end;

procedure WriteDefaultMediaCollectionStyle(const Path: String);
var
  Ini: TMemIniFile;
  Style: TMediaCollectionStyle;
begin
  Style := DefaultMediaCollectionStyle;
  Ini := TMemIniFile.Create(Path);
  try
    Ini.WriteInteger('Layout', 'ThumbnailWidth', Style.ThumbnailWidth);
    Ini.WriteInteger('Layout', 'MinimumWidth', Style.MinimumWidth);
    Ini.WriteInteger('Layout', 'MaximumWidth', Style.MaximumWidth);
    Ini.WriteInteger('Layout', 'ZoomStep', Style.ZoomStep);
    Ini.WriteInteger('Layout', 'ColumnGap', Style.ColumnGap);
    Ini.WriteInteger('Layout', 'RowGap', Style.RowGap);
    Ini.WriteInteger('Layout', 'CaptionGap', Style.CaptionGap);
    Ini.WriteInteger('Layout', 'CaptionHeight', Style.CaptionHeight);
    Ini.WriteInteger('Layout', 'OuterPadding', Style.OuterPadding);
    Ini.WriteString('Font', 'Name', Style.FontName);
    Ini.WriteInteger('Font', 'Size', Style.FontSize);
    Ini.WriteBool('Font', 'HideExtension', Style.HideExtension);
    Ini.WriteString('Colors', 'Background', '#181818');
    Ini.WriteString('Colors', 'Text', '#F5F5F5');
    Ini.WriteString('Colors', 'ThumbnailBackground', '#000000');
    Ini.WriteInteger('Cache', 'ThumbnailWidth', Style.CacheWidth);
    Ini.WriteInteger('Cache', 'MaximumMiB', Style.CacheMiB);
    Ini.UpdateFile;
  finally Ini.Free; end;
end;

function LoadMediaCollectionStyle(const Path: String): TMediaCollectionStyle;
var
  Ini: TMemIniFile;
  function Number(const Section, Name: String; Value, Low, High: Integer): Integer;
  begin
    Result := EnsureRange(Ini.ReadInteger(Section, Name, Value), Low, High);
  end;
  function Color(const Name: String; Fallback: TColor): TColor;
  var S: String; N: LongInt;
  begin
    Result := Fallback;
    S := Trim(Ini.ReadString('Colors', Name, ''));
    if (Length(S) = 7) and (S[1] = '#') and TryStrToInt('$' + Copy(S, 2, 6), N) then
      Result := RGBToColor((N shr 16) and $FF, (N shr 8) and $FF, N and $FF);
  end;
begin
  Result := DefaultMediaCollectionStyle;
  Ini := TMemIniFile.Create(Path);
  try
    Result.MinimumWidth := Number('Layout', 'MinimumWidth', Result.MinimumWidth, 96, 640);
    Result.MaximumWidth := Number('Layout', 'MaximumWidth', Result.MaximumWidth, Result.MinimumWidth, 960);
    Result.ThumbnailWidth := Number('Layout', 'ThumbnailWidth', Result.ThumbnailWidth, Result.MinimumWidth, Result.MaximumWidth);
    Result.ZoomStep := Number('Layout', 'ZoomStep', Result.ZoomStep, 8, 128);
    Result.ColumnGap := Number('Layout', 'ColumnGap', Result.ColumnGap, 4, 80);
    Result.RowGap := Number('Layout', 'RowGap', Result.RowGap, 4, 120);
    Result.CaptionGap := Number('Layout', 'CaptionGap', Result.CaptionGap, 0, 80);
    Result.CaptionHeight := Number('Layout', 'CaptionHeight', Result.CaptionHeight, 16, 64);
    Result.OuterPadding := Number('Layout', 'OuterPadding', Result.OuterPadding, 0, 80);
    Result.FontName := Trim(Ini.ReadString('Font', 'Name', Result.FontName));
    if Result.FontName = '' then Result.FontName := DefaultMediaCollectionStyle.FontName;
    Result.FontSize := Number('Font', 'Size', Result.FontSize, 7, 18);
    Result.HideExtension := Ini.ReadBool('Font', 'HideExtension', Result.HideExtension);
    Result.Background := Color('Background', Result.Background);
    Result.TextColor := Color('Text', Result.TextColor);
    Result.ThumbnailBackground := Color('ThumbnailBackground', Result.ThumbnailBackground);
    Result.CacheWidth := Number('Cache', 'ThumbnailWidth', Result.CacheWidth, 256, 1280);
    Result.CacheMiB := Number('Cache', 'MaximumMiB', Result.CacheMiB, 8, 128);
  finally Ini.Free; end;
end;

end.
