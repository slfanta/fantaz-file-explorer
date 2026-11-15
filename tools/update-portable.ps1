[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Source,
    [string]$Destination = (Join-Path $env:LOCALAPPDATA 'Programs\DoubleCommander'),
    [switch]$WaitForExit,
    [switch]$StartInTray
)

$ErrorActionPreference = 'Stop'
$Source = (Resolve-Path -LiteralPath $Source).Path
$Destination = [IO.Path]::GetFullPath($Destination)
$installedExe = Join-Path $Destination 'doublecmd.exe'
if (-not (Test-Path -LiteralPath (Join-Path $Source 'doublecmd.exe'))) { throw 'Portable source executable is missing.' }
if ($Source.TrimEnd('\') -eq $Destination.TrimEnd('\')) { throw 'Source must differ from the installed directory.' }
$updateRoot = Join-Path $Destination '.update'
New-Item -ItemType Directory -Path $updateRoot -Force | Out-Null
$statusFile = Join-Path $updateRoot 'status.json'
function Write-UpdateStatus([string]$Status, [string]$Message) {
    @{status=$Status; message=$Message; at=(Get-Date).ToString('o'); source=$Source} |
        ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
}

try {
    while (@(Get-CimInstance Win32_Process -Filter "Name = 'doublecmd.exe'" |
            Where-Object { $_.ExecutablePath -eq $installedExe }).Count -gt 0) {
        if (-not $WaitForExit) { throw 'Quit the installed Fantaz File Explorer from its tray menu before applying the update.' }
        Write-UpdateStatus 'waiting' 'The update will apply after Fantaz exits. Use Quit Fantaz File Explorer in its tray menu.'
        Start-Sleep -Seconds 2
    }
    $backup = Join-Path $updateRoot ('backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Path $backup | Out-Null
    foreach ($name in @('doublecmd.exe','doublecmd.zdli','BUILD-INFO.json')) {
        $existing = Join-Path $Destination $name
        if (Test-Path -LiteralPath $existing) { Copy-Item -LiteralPath $existing -Destination $backup }
    }
    $settings = Join-Path $Destination 'settings'
    if (Test-Path -LiteralPath $settings) { Copy-Item -LiteralPath $settings -Destination $backup -Recurse }
    foreach ($item in Get-ChildItem -LiteralPath $Source -Force) {
        if ($item.Name -in @('settings','cache','.update')) { continue }
        Copy-Item -LiteralPath $item.FullName -Destination $Destination -Recurse -Force
    }
    if ((Get-FileHash -LiteralPath $installedExe).Hash -ne
        (Get-FileHash -LiteralPath (Join-Path $Source 'doublecmd.exe')).Hash) {
        throw 'Installed executable checksum verification failed.'
    }
    $integrationScript = Join-Path $Destination 'integration\set-default-file-manager.ps1'
    if (Test-Path -LiteralPath $integrationScript) {
        & $integrationScript -Action Upgrade -ApplicationDir $Destination
    }
    Write-UpdateStatus 'applied' "Installed application updated. Settings and bookmarks retained; backup: $backup"
    if ($StartInTray) {
        $arguments = '--client --no-splash --start-in-tray --config-dir="' + $settings + '"'
        Start-Process -FilePath $installedExe -ArgumentList $arguments -WindowStyle Hidden
    }
} catch {
    Write-UpdateStatus 'failed' $_.Exception.Message
    throw
}
