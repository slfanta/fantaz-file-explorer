unit uDriveSpace;

{$mode objfpc}{$H+}

interface

uses SysUtils;

type
  TDriveSpaceInfo = record
    Path: String;
    Total, Free: QWord;
    QuerySpace, Available: Boolean;
  end;

procedure QueryDriveSpace(var Info: TDriveSpaceInfo);
function SpaceText(Bytes: QWord): String;

implementation

{$IFDEF MSWINDOWS}uses Windows;{$ENDIF}

{$IFDEF MSWINDOWS}
function SetThreadErrorMode(NewMode: DWORD; OldMode: PDWORD): BOOL;
  stdcall; external 'kernel32.dll';
{$ENDIF}

function SpaceText(Bytes: QWord): String;
const
  Units: array[0..4] of String = ('B', 'KB', 'MB', 'GB', 'TB');
var
  Value: Double;
  N: Integer;
begin
  Value := Bytes; N := 0;
  while (Value >= 1024) and (N < High(Units)) do begin Value := Value / 1024; Inc(N); end;
  // Explorer truncates to three significant digits for drive capacities.
  if Value >= 100 then Result := Format('%.0f %s', [Double(Trunc(Value)), Units[N]])
  else if Value >= 10 then Result := Format('%.1f %s', [Trunc(Value * 10) / 10, Units[N]])
  else Result := Format('%.2f %s', [Trunc(Value * 100) / 100, Units[N]]);
end;

procedure QueryDriveSpace(var Info: TDriveSpaceInfo);
var
  {$IFDEF MSWINDOWS}
  AvailableToUser, TotalBytes, FreeBytes: Int64;
  WidePath: UnicodeString;
  PreviousErrorMode: DWORD;
  {$ENDIF}
begin
  Info.Available := False;
  Info.Total := 0;
  Info.Free := 0;
  if not Info.QuerySpace then Exit;
  {$IFDEF MSWINDOWS}
  WidePath := UTF8Decode(Info.Path);
  SetThreadErrorMode(SEM_FAILCRITICALERRORS, @PreviousErrorMode);
  try
    if GetDiskFreeSpaceExW(PWideChar(WidePath), AvailableToUser, TotalBytes, @FreeBytes) and (TotalBytes > 0) then
    begin
      Info.Total := TotalBytes;
      if FreeBytes < 0 then Info.Free := 0
      else if FreeBytes > TotalBytes then Info.Free := TotalBytes
      else Info.Free := FreeBytes;
      Info.Available := True;
    end;
  finally
    SetThreadErrorMode(PreviousErrorMode, nil);
  end;
  {$ENDIF}
end;

end.
