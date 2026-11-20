[CmdletBinding()]
param([string]$HelperDirectory = '')
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $HelperDirectory) { $HelperDirectory = Join-Path $repoRoot 'dist\Fantaz File Explorer - latest' }
$helper = Join-Path (Resolve-Path -LiteralPath $HelperDirectory).Path 'fantaz-shell.exe'
if (-not (Test-Path -LiteralPath $helper)) { throw 'Native shell helper is missing.' }
$testRoot = Join-Path $repoRoot ('.tools\disk-image-mount\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$contents = Join-Path $testRoot 'contents'
New-Item -ItemType Directory -Path $contents -Force > $null
$expected = 'Generated Fantaz native Mount verification fixture.'
[IO.File]::WriteAllText((Join-Path $contents 'TEST.TXT'), $expected)

function Read-Association([string]$Extension) {
    $class = [Microsoft.Win32.Registry]::ClassesRoot.OpenSubKey($Extension)
    $choice = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $Extension + '\UserChoice')
    try {
        [ordered]@{extension=$Extension; default=if ($class) {$class.GetValue('')}; userChoice=if ($choice) {$choice.GetValue('ProgId')}} | ConvertTo-Json -Compress
    } finally { if ($class) {$class.Dispose()}; if ($choice) {$choice.Dispose()} }
}
$before = @('.iso','.img','.vhd','.vhdx') | ForEach-Object { Read-Association $_ }
Add-Type @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class FantazDiskImageFixture {
  public static void Save(object source, string path) {
    var stream = (IStream)source;
    byte[] buffer = new byte[65536];
    IntPtr count = Marshal.AllocHGlobal(4);
    try { using (var file = File.Create(path)) {
      while (true) {
        stream.Read(buffer, buffer.Length, count);
        int read = Marshal.ReadInt32(count);
        if (read == 0) break;
        file.Write(buffer, 0, read);
      }
    }} finally { Marshal.FreeHGlobal(count); }
  }
}
'@
$filesystem = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
$filesystem.FileSystemsToCreate = 3
$filesystem.VolumeName = 'FANTAZ_TEST'
$filesystem.Root.AddTree($contents, $false)
$result = $filesystem.CreateResultImage()
$iso = Join-Path $testRoot 'Fantaz native mount.iso'
[FantazDiskImageFixture]::Save($result.ImageStream, $iso)
try {
    $process = Start-Process -FilePath $helper -ArgumentList ('--mount-image "' + $iso + '"') -WindowStyle Hidden -PassThru
    $null = $process.Handle
    if (-not $process.WaitForExit(15000)) { Stop-Process -Id $process.Id; throw 'Native Mount helper timed out.' }
    if ($process.ExitCode -ne 0) { throw "Native Mount helper failed: $($process.ExitCode)" }
    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    $testPath = ''
    do {
        $image = Get-DiskImage -ImagePath $iso
        if ($image.Attached) {
            $volume = $image | Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveLetter -ne [char]0 } | Select-Object -First 1
            if ($volume) { $testPath = [string]$volume.DriveLetter + ':\TEST.TXT' }
            if ($testPath -and (Test-Path -LiteralPath $testPath)) { break }
        }
        Start-Sleep -Milliseconds 100
    } until ([DateTime]::UtcNow -gt $deadline)
    if (-not $image.Attached -or -not $testPath -or -not (Test-Path -LiteralPath $testPath)) { throw 'Windows did not expose the generated ISO as a readable drive.' }
    if ([IO.File]::ReadAllText($testPath) -ne $expected) { throw 'Mounted fixture contents differ.' }
    $after = @('.iso','.img','.vhd','.vhdx') | ForEach-Object { Read-Association $_ }
    if (($before -join "`n") -cne ($after -join "`n")) { throw 'Disk-image associations changed.' }
    [ordered]@{result='passed';checks=@('native Windows mount verb','generated ISO attached','drive assigned','fixture contents readable','file associations unchanged');helperSha256=(Get-FileHash -LiteralPath $helper).Hash} |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'VALIDATION.json') -Encoding UTF8
    'Native Windows image mount, readable drive and unchanged association checks passed.'
} finally {
    $image = Get-DiskImage -ImagePath $iso -ErrorAction SilentlyContinue
    if ($image -and $image.Attached) { Dismount-DiskImage -ImagePath $iso > $null }
}
if ((Get-DiskImage -ImagePath $iso).Attached) { throw 'Generated ISO cleanup did not detach the image.' }
Write-Output "Validation logs: $testRoot"
