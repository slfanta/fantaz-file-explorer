unit uPreviewImageWorker;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils;

type
  // A single bounded decoder. It never touches controls or queues callbacks.
  TPreviewImageWorker = class(TThread)
  private
    FPath: String;
    FWidth, FHeight: Integer;
    FPixels: TBytes;
    FError: String;
    FThumbnail: Boolean;
  protected
    procedure Execute; override;
    procedure Decode;
    procedure DecodeVideoThumbnail;
  public
    constructor Create(const Path: String; VideoThumbnail: Boolean = False);
    property Path: String read FPath;
    property ImageWidth: Integer read FWidth;
    property ImageHeight: Integer read FHeight;
    property Pixels: TBytes read FPixels;
    property Error: String read FError;
    property Thumbnail: Boolean read FThumbnail;
  end;

implementation

uses Windows, ActiveX, ComObj, Math, uDCReadWIC;

type
  IShellItemImageFactory = interface(IUnknown)
    ['{BCC18B79-BA16-442F-80C4-8A59C30C463B}']
    function GetImage(Size: TSize; Flags: Integer; out Bitmap: HBITMAP): HRESULT; stdcall;
  end;

function SHCreateItemFromParsingName(Path: PWideChar; BindContext: Pointer;
  const IID: TGUID; out Item): HRESULT; stdcall; external 'shell32.dll';

constructor TPreviewImageWorker.Create(const Path: String; VideoThumbnail: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPath := Path;
  FThumbnail := VideoThumbnail;
  Start;
end;

procedure TPreviewImageWorker.Execute;
begin
  try
    OleCheck(CoInitializeEx(nil, COINIT_MULTITHREADED));
    try
      if FThumbnail then DecodeVideoThumbnail else Decode;
    finally
      CoUninitialize;
    end;
  except
    on E: Exception do FError := E.Message;
  end;
end;

procedure TPreviewImageWorker.DecodeVideoThumbnail;
const
  ThumbnailOnly = $08;
  InCacheOnly = $10;
var
  Factory: IShellItemImageFactory;
  Bitmap: HBITMAP;
  Bounds: Windows.BITMAP;
  Info: TBitmapInfo;
  DC: HDC;
  Size: TSize;
  WidePath: UnicodeString;
  Status: HRESULT;
begin
  WidePath := UTF8Decode(FPath);
  OleCheck(SHCreateItemFromParsingName(PWideChar(WidePath), nil, IShellItemImageFactory, Factory));
  Size.cx := 320; Size.cy := 320;
  Bitmap := 0;
  // Prefer Windows' existing thumbnail; otherwise extract one still at this
  // small resolution. No player, playback loop or audio device is opened.
  Status := Factory.GetImage(Size, ThumbnailOnly or InCacheOnly, Bitmap);
  if Failed(Status) and not Terminated then
    Status := Factory.GetImage(Size, ThumbnailOnly, Bitmap);
  OleCheck(Status);
  try
    if Terminated then Exit;
    FillChar(Bounds, SizeOf(Bounds), 0);
    if GetObjectW(Bitmap, SizeOf(Bounds), @Bounds) = 0 then RaiseLastOSError;
    FWidth := Bounds.bmWidth;
    FHeight := Abs(Bounds.bmHeight);
    if (FWidth <= 0) or (FHeight <= 0) or (FWidth > 320) or (FHeight > 320) then
      raise EConvertError.Create('Thumbnail exceeds preview limits');
    FillChar(Info, SizeOf(Info), 0);
    Info.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
    Info.bmiHeader.biWidth := FWidth;
    Info.bmiHeader.biHeight := -FHeight;
    Info.bmiHeader.biPlanes := 1;
    Info.bmiHeader.biBitCount := 32;
    Info.bmiHeader.biCompression := BI_RGB;
    SetLength(FPixels, FWidth * FHeight * 4);
    DC := GetDC(0);
    try
      if GetDIBits(DC, Bitmap, 0, FHeight, @FPixels[0], Info, DIB_RGB_COLORS) = 0 then RaiseLastOSError;
    finally
      ReleaseDC(0, DC);
    end;
  finally
    DeleteObject(Bitmap);
  end;
end;

procedure TPreviewImageWorker.Decode;
var
  Factory: IWICImagingFactory;
  Decoder: IWICBitmapDecoder;
  Frame: IWICBitmapFrameDecode;
  Scaler: IWICBitmapScaler;
  Converter: IWICFormatConverter;
  Source: IWICBitmapSource;
  W, H: UINT;
  Scale: Double;
  WidePath: UnicodeString;
begin
  OleCheck(CoCreateInstance(CLSID_WICImagingFactory, nil, CLSCTX_INPROC_SERVER,
    IWICImagingFactory, Factory));
  WidePath := UTF8Decode(FPath);
  OleCheck(Factory.CreateDecoderFromFilename(PWideChar(WidePath), GUID_NULL,
    GENERIC_READ, WICDecodeMetadataCacheOnDemand, Decoder));
  OleCheck(Decoder.GetFrame(0, Frame));
  W := 0; H := 0;
  OleCheck(Frame.GetSize(W, H));
  if (W = 0) or (H = 0) or (QWord(W) * H > 100000000) then
    raise EConvertError.Create('Image exceeds preview limits');
  if Terminated then Exit;
  Scale := Min(1.0, 1600.0 / Max(W, H));
  FWidth := Max(1, Round(W * Scale));
  FHeight := Max(1, Round(H * Scale));
  Source := Frame;
  if (FWidth <> Integer(W)) or (FHeight <> Integer(H)) then
  begin
    OleCheck(Factory.CreateBitmapScaler(Scaler));
    OleCheck(Scaler.Initialize(Frame, FWidth, FHeight, 1));
    Source := Scaler;
  end;
  OleCheck(Factory.CreateFormatConverter(Converter));
  OleCheck(Converter.Initialize(Source, GUID_WICPixelFormat32bppBGRA, 0, nil, 0, 0));
  if Terminated then Exit;
  SetLength(FPixels, FWidth * FHeight * 4);
  OleCheck(Converter.CopyPixels(nil, FWidth * 4, Length(FPixels), @FPixels[0]));
end;

end.
