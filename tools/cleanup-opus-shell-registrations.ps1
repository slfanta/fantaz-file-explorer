[CmdletBinding()]
param(
    [ValidateSet('Status', 'Cleanup', 'Restore')][string]$Action = 'Status',
    [string]$BackupDirectory = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$classesPath = 'Software\Classes\CLSID'
$opusServerPattern = '\\Directory Opus\\dopuslib(?:32)?\.dll$'

function Find-OpusClasses {
    foreach ($view in @('Registry64', 'Registry32')) {
        $hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
            [Microsoft.Win32.RegistryHive]::CurrentUser,
            [Microsoft.Win32.RegistryView]::$view)
        $classes = $hive.OpenSubKey($classesPath)
        try {
            if (-not $classes) { continue }
            foreach ($id in $classes.GetSubKeyNames()) {
                $server = $classes.OpenSubKey("$id\InprocServer32")
                if (-not $server) { continue }
                try {
                    $path = $server.GetValue('')
                    if ($path -is [string] -and $path -match $opusServerPattern) {
                        [pscustomobject]@{View=$view; Clsid=$id; Server=$path}
                    }
                } finally { $server.Dispose() }
            }
        } finally {
            if ($classes) { $classes.Dispose() }
            $hive.Dispose()
        }
    }
}

if ($Action -eq 'Restore') {
    if (-not $BackupDirectory) { throw 'Pass the cleanup backup directory to restore.' }
    $manifest = Get-Content -LiteralPath (Join-Path $BackupDirectory 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($entry in $manifest.entries) {
        if ($entry.Clsid -notmatch '^\{[0-9a-fA-F-]{36}\}$' -or
            $entry.View -notin @('Registry64', 'Registry32')) { throw 'Invalid rollback entry.' }
        $viewFlag = if ($entry.View -eq 'Registry64') { '/reg:64' } else { '/reg:32' }
        $file = Join-Path $BackupDirectory ($entry.View + '-' + $entry.Clsid + '.reg')
        & reg.exe import $file $viewFlag > $null
        if ($LASTEXITCODE -ne 0) { throw "Cannot restore $($entry.Clsid)" }
    }
    Write-Output "Restored $(@($manifest.entries).Count) Opus registrations."
    return
}

$entries = @(Find-OpusClasses)
if ($Action -eq 'Status') {
    [pscustomobject]@{OpusPerUserComRegistrations=$entries.Count}
    return
}
if ($entries.Count -eq 0) { Write-Output 'No Opus per-user COM registrations remain.'; return }
if (-not $BackupDirectory) {
    $BackupDirectory = Join-Path $env:LOCALAPPDATA (
        'DoubleCommanderIntegration\opus-com-cleanup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
if (Test-Path -LiteralPath $BackupDirectory) { throw 'Choose a new backup directory.' }
New-Item -ItemType Directory -Path $BackupDirectory | Out-Null

# Complete every export before removing any registration.
foreach ($entry in $entries) {
    $viewFlag = if ($entry.View -eq 'Registry64') { '/reg:64' } else { '/reg:32' }
    $file = Join-Path $BackupDirectory ($entry.View + '-' + $entry.Clsid + '.reg')
    & reg.exe export ("HKCU\$classesPath\" + $entry.Clsid) $file $viewFlag > $null
    if ($LASTEXITCODE -ne 0) { throw "Cannot back up $($entry.Clsid)" }
}
@{at=(Get-Date).ToString('o'); entries=$entries} | ConvertTo-Json -Depth 5 |
    Set-Content -LiteralPath (Join-Path $BackupDirectory 'manifest.json') -Encoding UTF8

foreach ($entry in $entries) {
    $hive = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::CurrentUser,
        [Microsoft.Win32.RegistryView]::$($entry.View))
    $class = $hive.OpenSubKey("$classesPath\$($entry.Clsid)", $true)
    try {
        if (-not $class) { continue }
        $server = $class.OpenSubKey('InprocServer32')
        try {
            if (-not $server -or $server.GetValue('') -cne $entry.Server) {
                throw "Registration changed since backup: $($entry.Clsid)"
            }
        } finally { if ($server) { $server.Dispose() } }
        $class.DeleteSubKeyTree('InprocServer32')
        $empty = ($class.SubKeyCount -eq 0 -and $class.ValueCount -eq 0)
        $class.Dispose()
        $class = $null
        if ($empty) { $hive.DeleteSubKey("$classesPath\$($entry.Clsid)") }
    } finally {
        if ($class) { $class.Dispose() }
        $hive.Dispose()
    }
}
if (@(Find-OpusClasses).Count -ne 0) { throw 'Some Opus registrations remain.' }
Write-Output "Removed $($entries.Count) leftover Opus COM registrations."
Write-Output "Rollback backup: $BackupDirectory"
