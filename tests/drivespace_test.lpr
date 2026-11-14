program DriveSpaceTest;

{$mode objfpc}{$H+}

uses SysUtils, uDriveSpace;

procedure Check(Condition: Boolean; const Message: String);
begin
  if not Condition then raise Exception.Create(Message);
end;

var
  Info: TDriveSpaceInfo;
  ExpectedTotal, ExpectedFree: Int64;
begin
  Info := Default(TDriveSpaceInfo);
  Info.Path := 'C:\'; Info.QuerySpace := True;
  ExpectedTotal := DiskSize(3);
  ExpectedFree := DiskFree(3);
  QueryDriveSpace(Info);
  Check(Info.Available, 'System drive reports space');
  Check(Info.Total = QWord(ExpectedTotal), 'Total capacity is a full 64-bit value matching Windows');
  Check(Abs(Int64(Info.Free) - ExpectedFree) < 256 * 1024 * 1024, 'Free space matches Windows within concurrent filesystem activity');
  Check(Info.Total > High(LongInt), 'Capacity cannot be truncated to 32 bits');
  Info.Path := 'Z:\'; Info.QuerySpace := False;
  QueryDriveSpace(Info);
  Check(not Info.Available and (Info.Total = 0), 'Skipped drives do not inherit stale capacity');
  Check(Pos('TB', SpaceText(QWord(18) * 1024 * 1024 * 1024 * 1024)) > 0, 'Terabyte drives use readable units');
  Check(SpaceText(QWord(1637) * 1024 * 1024 * 1024 * 1024 div 100) = '16.3 TB', 'Terabyte capacity matches Explorer precision');
  Check(SpaceText(QWord(9528) * 1024 * 1024 * 1024 div 10) = '952 GB', 'Gigabyte capacity matches Explorer precision');
  WriteLn('64-bit drive capacity, free-space, unavailable-drive and terabyte-format checks passed.');
end.
