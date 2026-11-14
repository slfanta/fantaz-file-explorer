unit uPreviewTextWorker;

{$mode objfpc}{$H+}

interface

uses Classes, SysUtils;

const
  PreviewTextLimit = 256 * 1024;

type
  TPreviewTextWorker = class(TThread)
  private
    FPath, FContents, FError: String;
    FTruncated: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const Path: String);
    property Path: String read FPath;
    property Contents: String read FContents;
    property Error: String read FError;
    property Truncated: Boolean read FTruncated;
  end;

function IsPreviewTextFile(const Path: String): Boolean;

implementation

uses LazFileUtils, LazUTF8, LConvEncoding;

function IsPreviewTextFile(const Path: String): Boolean;
var
  Ext, Base: String;
begin
  Ext := LowerCase(ExtractFileExt(Path));
  Base := LowerCase(ExtractFileName(Path));
  Result := ((Ext <> '') and (Pos('|' + Ext + '|',
    '|.txt|.text|.csv|.tsv|.json|.jsonl|.ndjson|.xml|.xsd|.xsl|.svg|.log|.md|.markdown|' +
    '.ini|.cfg|.conf|.config|.yaml|.yml|.toml|.properties|.env|.gitignore|.gitattributes|' +
    '.html|.htm|.css|.js|.mjs|.ts|.jsx|.tsx|.rs|.py|.pas|.lpr|.c|.cpp|.cc|.h|.hpp|' +
    '.cs|.java|.go|.rb|.php|.sh|.bat|.cmd|.ps1|.sql|.srt|.vtt|.nfo|.m3u|.m3u8|.cue|') > 0))
    or (Base = 'readme') or (Base = 'license') or (Base = 'makefile') or (Base = 'dockerfile');
end;

constructor TPreviewTextWorker.Create(const Path: String);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPath := Path;
  Start;
end;

procedure TPreviewTextWorker.Execute;
var
  FileHandle: THandle;
  Stream: THandleStream;
  Raw: String;
  Count: Integer;
  Encoded: Boolean;
begin
  try
    FileHandle := FileOpenUTF8(FPath, fmOpenRead or fmShareDenyNone);
    if FileHandle = THandle(-1) then raise EFOpenError.Create('Cannot read text');
    Stream := THandleStream.Create(FileHandle);
    try
      FTruncated := Stream.Size > PreviewTextLimit;
      Count := PreviewTextLimit;
      if Stream.Size < Count then Count := Stream.Size;
      SetLength(Raw, Count);
      if Count > 0 then Stream.ReadBuffer(Raw[1], Count);
    finally
      Stream.Free;
      FileClose(FileHandle);
    end;
    if Terminated then Exit;
    FContents := ConvertEncodingToUTF8(Raw, GuessEncoding(Raw), Encoded);
    if Copy(FContents, 1, 3) = #$EF#$BB#$BF then Delete(FContents, 1, 3);
    UTF8FixBroken(FContents);
    if Pos(#0, FContents) > 0 then raise EConvertError.Create('Binary content');
  except
    on E: Exception do
    begin
      FContents := '';
      FError := 'This file could not be read as text.';
    end;
  end;
end;

end.
