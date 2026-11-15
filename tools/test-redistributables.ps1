[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ReleaseDirectory,
    [string]$SevenZip = 'C:\Program Files\7-Zip\7z.exe'
)
$ErrorActionPreference = 'Stop'
$ReleaseDirectory = (Resolve-Path -LiteralPath $ReleaseDirectory).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$testRoot = Join-Path $repoRoot ('.tools\redistributable-tests\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$application = Join-Path $testRoot 'installed application'
$extract = Join-Path $testRoot 'extracted portable'
New-Item -ItemType Directory -Path $application, $extract -Force > $null
$info = Get-Content -LiteralPath (Join-Path $ReleaseDirectory 'RELEASE-INFO.json') -Raw | ConvertFrom-Json
foreach ($artifact in $info.artifacts) {
    $path = Join-Path $ReleaseDirectory $artifact.file
    if ((Get-FileHash -LiteralPath $path).Hash -cne $artifact.sha256) { throw "Checksum mismatch: $path" }
}
$setup = Join-Path $ReleaseDirectory ($info.artifacts | Where-Object {$_.file -like '*-setup.exe'}).file
$portable = Join-Path $ReleaseDirectory ($info.artifacts | Where-Object {$_.file -like '*-portable.zip'}).file
$uninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{E2FD8732-92B7-4C61-B147-D3677FF99C1D}_is1'
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($uninstallKey)
if ($key) { $key.Dispose(); throw 'A registered Fantaz installation exists; use a separate Windows account/VM for installer lifecycle testing.' }
function Read-Registry([string]$Path, [string]$Name) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    try { if ($key) { $key.GetValue($Name) } } finally { if ($key) { $key.Dispose() } }
}
$runKey = 'Software\Microsoft\Windows\CurrentVersion\Run'
$startupBefore = Read-Registry $runKey 'FantazFileExplorer'
$folderBefore = Read-Registry 'Software\Classes\Directory\shell\open\command' ''

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class FantazPackageTest {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr GetPropW(IntPtr hwnd, string name);
}
'@
function Run-Setup([string]$Label) {
    $log = Join-Path $testRoot ($Label + '.log')
    $arguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /TASKS="" /DIR="' + $application + '" /LOG="' + $log + '"'
    $process = Start-Process -FilePath $setup -ArgumentList $arguments -WindowStyle Hidden -PassThru
    $null = $process.Handle
    if (-not $process.WaitForExit(45000)) { throw "Installer timed out: $log" }
    if ($process.ExitCode -ne 0) { throw "Installer failed ($($process.ExitCode)): $log" }
}
function Test-Application([string]$Directory, [string]$Label) {
    $exe = Join-Path $Directory 'doublecmd.exe'
    $settings = Join-Path $Directory 'settings'
    $server = 'package-qa-' + $Label + '-' + $PID
    $baseArgs = '--servername=' + $server + ' --config-dir="' + $settings + '"'
    $resident = Start-Process -FilePath $exe -ArgumentList ('--start-in-tray --no-splash ' + $baseArgs) -WindowStyle Hidden -PassThru
    $null = $resident.Handle
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(15)
        $ready = $false
        do {
            $resident.Refresh()
            if ($resident.HasExited) { throw "$Label exited during startup." }
            $window = [FantazPackageTest]::FindWindowW('FPCMsgWindowCls', ('doublecmd-' + $server))
            $ready = $window -ne [IntPtr]::Zero -and [FantazPackageTest]::GetPropW($window, 'Fantaz.ResidentReady.v1') -ne [IntPtr]::Zero
            if (-not $ready) { Start-Sleep -Milliseconds 100 }
        } until ($ready -or [DateTime]::UtcNow -gt $deadline)
        if (-not $ready -or $resident.MainWindowHandle -ne 0) { throw "$Label quiet startup failed." }
        $client = Start-Process -FilePath $exe -ArgumentList ('--client --no-splash ' + $baseArgs) -WindowStyle Hidden -PassThru
        if (-not $client.WaitForExit(10000) -or $client.ExitCode -ne 0) { throw "$Label warm client failed." }
        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        do { $resident.Refresh(); if ($resident.MainWindowHandle -eq 0) { Start-Sleep -Milliseconds 100 } }
        until ($resident.MainWindowHandle -ne 0 -or [DateTime]::UtcNow -gt $deadline)
        if ($resident.MainWindowTitle -notlike 'Fantaz File Explorer*') { throw "$Label did not restore its resident window." }
        if ($Label -eq 'installed') {
            $busyLog = Join-Path $testRoot 'resident-install-guard.log'
            $busyArguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /TASKS="" /DIR="' + $application + '" /LOG="' + $busyLog + '"'
            $busySetup = Start-Process -FilePath $setup -ArgumentList $busyArguments -WindowStyle Hidden -PassThru
            $null = $busySetup.Handle
            if (-not $busySetup.WaitForExit(15000) -or $busySetup.ExitCode -eq 0) {
                throw 'Installer must reject replacing the running resident executable.'
            }
            $resident.Refresh()
            if ($resident.HasExited) { throw 'Installer stopped the resident without an explicit Quit.' }
        }
        $quit = Start-Process -FilePath $exe -ArgumentList ('--quit ' + $baseArgs) -WindowStyle Hidden -PassThru
        if (-not $quit.WaitForExit(10000) -or -not $resident.WaitForExit(10000)) { throw "$Label did not quit cleanly." }
        if (@(Get-ChildItem -LiteralPath $settings -Filter '*.err').Count) { throw "$Label logged an application exception." }
    } finally {
        if (-not $resident.HasExited) {
            Start-Process -FilePath $exe -ArgumentList ('--quit ' + $baseArgs) -WindowStyle Hidden -Wait
        }
    }
}
& $SevenZip x -y ('-o' + $extract) $portable > (Join-Path $testRoot 'extract.log')
if ($LASTEXITCODE -ne 0) { throw 'Portable extraction failed.' }
$portableApp = Join-Path $extract 'doublecmd'
$shippedSettings = @(Get-ChildItem -LiteralPath (Join-Path $portableApp 'settings') -Recurse -File)
if ($shippedSettings.Count -ne 2 -or @($shippedSettings | Where-Object {$_.Name -notin @('doublecmd.inf','media-collection.ini')}).Count) {
    throw 'Portable redistributable contains unexpected personal settings.'
}
Test-Application $portableApp 'portable'
Run-Setup 'install'
if ((Read-Registry $uninstallKey 'DisplayName') -ne 'Fantaz File Explorer') { throw 'Registered installer product identity is incorrect.' }
if ((Get-FileHash -LiteralPath (Join-Path $application 'doublecmd.exe')).Hash -ne $info.payloadExecutableSha256) { throw 'Installed executable differs from release.' }
foreach ($name in @('fantaz-shell.exe','integration\remove-owned-integration.ps1','doc\COPYING.txt','LICENSE.shell-bridge.txt')) {
    if (-not (Test-Path -LiteralPath (Join-Path $application $name))) { throw "Missing installer payload: $name" }
}
Test-Application $application 'installed'
$bookmarks = Join-Path $application 'settings\bookmarks.json'
[IO.File]::WriteAllText($bookmarks, '{"format":"Fantaz Bookmarks","version":1,"bookmarks":[]}')
$style = Join-Path $application 'settings\media-collection.ini'
[IO.File]::AppendAllText($style, "`r`n; keep this user-edited style during upgrades`r`n")
$savedBookmarks = (Get-FileHash -LiteralPath $bookmarks).Hash
$savedStyle = (Get-FileHash -LiteralPath $style).Hash
Run-Setup 'upgrade'
if ((Get-FileHash -LiteralPath $bookmarks).Hash -ne $savedBookmarks -or (Get-FileHash -LiteralPath $style).Hash -ne $savedStyle) {
    throw 'Upgrade replaced user settings or bookmarks.'
}
$uninstaller = Join-Path $application 'unins000.exe'
$process = Start-Process -FilePath $uninstaller -ArgumentList ('/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="' + (Join-Path $testRoot 'uninstall.log') + '"') -WindowStyle Hidden -PassThru
$null = $process.Handle
if (-not $process.WaitForExit(45000) -or $process.ExitCode -ne 0) { throw 'Uninstall did not finish successfully.' }
if (Test-Path -LiteralPath (Join-Path $application 'doublecmd.exe')) { throw 'Uninstall retained application executable.' }
if ((Get-FileHash -LiteralPath $bookmarks).Hash -ne $savedBookmarks -or (Get-FileHash -LiteralPath $style).Hash -ne $savedStyle) {
    throw 'Uninstall removed user settings or bookmarks.'
}
if ($null -ne (Read-Registry $uninstallKey 'DisplayName')) { throw 'Uninstall registration was retained.' }
if ((Read-Registry $runKey 'FantazFileExplorer') -cne $startupBefore -or
    (Read-Registry 'Software\Classes\Directory\shell\open\command' '') -cne $folderBefore) {
    throw 'Package tests changed the user startup or folder manager.'
}
[ordered]@{result='passed';release=$info.release;commit=$info.commit;
    checks=@('checksums','clean portable settings','portable resident launch/quit',
    'per-user installation','installed resident launch/quit','running resident upgrade guard','upgrade preserves settings',
    'uninstall preserves settings','user integration unchanged');testDirectory=$testRoot} |
    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $ReleaseDirectory 'VALIDATION.json') -Encoding UTF8
Write-Output 'Portable, installer, upgrade, uninstall and preservation checks passed.'
Write-Output "Validation logs: $testRoot"
