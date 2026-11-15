[CmdletBinding()]
param(
    [ValidateSet('Prepare', 'Enable', 'Restore', 'Status', 'Upgrade')]
    [string]$Action = 'Status',
    [string]$PortableSource = '',
    [string]$ApplicationDir = (Join-Path $env:LOCALAPPDATA 'Programs\DoubleCommander')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$stateDir = Join-Path $env:LOCALAPPDATA 'DoubleCommanderIntegration'
$stateFile = Join-Path $stateDir 'associations-before.json'
$exe = Join-Path $ApplicationDir 'doublecmd.exe'
$classesRoot = 'Software\Classes'
$winEClass = 'CLSID\{52205fd8-5dfb-447d-801a-d0b52f2e83e1}'
# The bridge preserves the selected child from native Windows reveal requests.
# It launches Fantaz through --client and reuses the first instance.
$shellBridge = Join-Path $ApplicationDir 'fantaz-shell.exe'
$folderCommand = '"' + $shellBridge + '" "%1"'
$launchCommand = '"' + $exe + '" --client --no-splash'
$desired = [Collections.Generic.List[object]]::new()

function Add-Setting([string]$Path, [string]$Name, [string]$Value) {
    $desired.Add([pscustomobject]@{Path="$classesRoot\$Path"; Name=$Name; Value=$Value})
}
foreach ($folderClass in @('Directory', 'Drive')) {
    Add-Setting "$folderClass\shell" '' 'DoubleCommander'
    Add-Setting "$folderClass\shell\DoubleCommander" '' 'Open in Fantaz File Explorer'
    Add-Setting "$folderClass\shell\DoubleCommander" 'Icon' $exe
    Add-Setting "$folderClass\shell\DoubleCommander\command" '' $folderCommand
    # Explicit ShellExecute("open", path) must use the same application too.
    Add-Setting "$folderClass\shell\open\command" '' $folderCommand
    Add-Setting "$folderClass\shell\open\command" 'DelegateExecute' ''
    Add-Setting "$folderClass\shell\DoubleCommanderExplorer" '' 'Open in File Explorer'
    Add-Setting "$folderClass\shell\DoubleCommanderExplorer" 'Icon' "$env:WINDIR\explorer.exe"
    Add-Setting "$folderClass\shell\DoubleCommanderExplorer\command" '' ('"' + "$env:WINDIR\explorer.exe" + '" "%1"')
}
# Virtual folders keep the native Windows open implementation.
Add-Setting 'Folder\shell' '' 'open'
foreach ($verb in @('open', 'OpenNewWindow')) {
    Add-Setting "$winEClass\shell\$verb\command" '' $launchCommand
    Add-Setting "$winEClass\shell\$verb\command" 'DelegateExecute' ''
}

function Notify-Associations {
    if (-not ('DoubleCommander.AssociationNotification' -as [type])) {
        Add-Type @'
using System;
using System.Runtime.InteropServices;
namespace DoubleCommander {
    public static class AssociationNotification {
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(uint change, uint flags, IntPtr a, IntPtr b);
    }
}


'@
    }
    [DoubleCommander.AssociationNotification]::SHChangeNotify(0x08000000, 0x2000, [IntPtr]::Zero, [IntPtr]::Zero)
}

if ($Action -eq 'Upgrade') {
    # Migrate only this installation's complete previous registration. Never
    # enable replacement after the user chose Windows or another file manager.
    $legacyCommand = '"' + $exe + '" --client --no-splash -T "%1"'
    foreach ($setting in $desired) {
        $expected = $setting.Value
        if ($expected -ceq $folderCommand) { $expected = $legacyCommand }
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($setting.Path)
        try {
            if ($null -eq $key -or $key.GetValueNames() -notcontains $setting.Name -or
                $key.GetValue($setting.Name) -cne $expected) {
                Write-Output 'Folder manager registration retained; no legacy upgrade required.'
                return
            }
        } finally { if ($null -ne $key) { $key.Dispose() } }
    }
    $Action = 'Enable'
}

if ($Action -eq 'Prepare' -or $Action -eq 'Enable') {
    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
    if (-not (Test-Path -LiteralPath $stateFile)) {
        $snapshots = foreach ($setting in $desired) {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($setting.Path)
            try {
                $existed = $null -ne $key -and $key.GetValueNames() -contains $setting.Name
                [pscustomobject]@{
                    Path=$setting.Path; Name=$setting.Name; Existed=$existed
                    Kind=$(if ($existed) { $key.GetValueKind($setting.Name).ToString() } else { 'String' })
                    Value=$(if ($existed) { $key.GetValue($setting.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } else { $null })
                }
            } finally { if ($null -ne $key) { $key.Dispose() } }
        }
        $absentKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($setting in $desired) {
            $ancestor = $setting.Path
            while ($ancestor -ne $classesRoot) {
                $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($ancestor)
                if ($null -eq $key) { [void]$absentKeys.Add($ancestor) } else { $key.Dispose() }
                $ancestor = $ancestor.Substring(0, $ancestor.LastIndexOf('\'))
            }
        }
        [ordered]@{SavedAt=(Get-Date).ToString('o'); ApplicationDir=$ApplicationDir;
            Values=@($snapshots); AbsentKeys=@($absentKeys)} |
            ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $stateFile -Encoding UTF8
    }
    if ($Action -eq 'Prepare') { Write-Output "Original associations saved to $stateFile"; return }

    if ($PortableSource) {
        $sourceDir = (Resolve-Path -LiteralPath $PortableSource).Path
        if (-not (Test-Path -LiteralPath (Join-Path $sourceDir 'doublecmd.exe')) -or
            -not (Test-Path -LiteralPath (Join-Path $sourceDir 'settings\doublecmd.inf'))) {
            throw 'PortableSource must contain doublecmd.exe and settings\doublecmd.inf.'
        }
        if ([IO.Path]::GetFullPath($sourceDir).TrimEnd('\') -eq [IO.Path]::GetFullPath($ApplicationDir).TrimEnd('\')) {
            throw 'The source and deployed application directory must differ.'
        }
        New-Item -ItemType Directory -Path $ApplicationDir -Force | Out-Null
        # Preserve the deployed portable settings on later updates.
        Get-ChildItem -LiteralPath $sourceDir -Force | Where-Object { $_.Name -notin @('settings', 'cache') } |
            Copy-Item -Destination $ApplicationDir -Recurse -Force
        if (-not (Test-Path -LiteralPath (Join-Path $ApplicationDir 'settings'))) {
            Copy-Item -LiteralPath (Join-Path $sourceDir 'settings') -Destination $ApplicationDir -Recurse
        }
    }
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Application not found: $exe" }
    if (-not (Test-Path -LiteralPath $shellBridge -PathType Leaf)) { throw "Native folder-opening helper not found: $shellBridge" }
    if (-not (Test-Path -LiteralPath (Join-Path $ApplicationDir 'settings\doublecmd.inf'))) {
        throw 'Portable settings marker is missing.'
    }
    foreach ($setting in $desired) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($setting.Path)
        try { $key.SetValue($setting.Name, $setting.Value, [Microsoft.Win32.RegistryValueKind]::String) }
        finally { $key.Dispose() }
    }
    $shell = New-Object -ComObject WScript.Shell
    $shortcutPath = Join-Path ([Environment]::GetFolderPath('Programs')) 'Fantaz File Explorer.lnk'
    if (-not (Test-Path -LiteralPath $shortcutPath)) {
        $shortcut = $shell.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $exe
        $shortcut.WorkingDirectory = $ApplicationDir
        $shortcut.IconLocation = "$exe,0"
        $shortcut.Save()
        $shortcutPath | Set-Content -LiteralPath (Join-Path $stateDir 'created-shortcut.txt') -Encoding UTF8
    }
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $stateDir 'set-default-file-manager.ps1') -Force
    Notify-Associations
    Write-Output "Fantaz File Explorer now opens folders, drives, and the Win+E launch target: $exe"
}

if ($Action -eq 'Restore') {
    if (-not (Test-Path -LiteralPath $stateFile)) { throw "Association backup not found: $stateFile" }
    $state = Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($saved in $state.Values) {
        if (-not $saved.Path.StartsWith("$classesRoot\", [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Backup contains a registry path outside the per-user Classes tree.'
        }
        if ($saved.Existed) {
            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($saved.Path)
            try { $key.SetValue($saved.Name, $saved.Value, [Microsoft.Win32.RegistryValueKind]$saved.Kind) }
            finally { $key.Dispose() }
        } else {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($saved.Path, $true)
            if ($null -ne $key) { try { $key.DeleteValue($saved.Name, $false) } finally { $key.Dispose() } }
        }
    }
    # Remove only empty keys created by this integration, leaving other data intact.
    foreach ($path in @($state.AbsentKeys | Sort-Object Length -Descending)) {
        if (-not $path.StartsWith("$classesRoot\", [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid backup path.' }
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($path)
        $empty = $false
        if ($null -ne $key) {
            try { $empty = $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0 } finally { $key.Dispose() }
        }
        if ($empty) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($path, $false) }
    }
    $shortcutRecord = Join-Path $stateDir 'created-shortcut.txt'
    if (Test-Path -LiteralPath $shortcutRecord) {
        $createdShortcut = (Get-Content -LiteralPath $shortcutRecord -Raw -Encoding UTF8).Trim()
        $expectedShortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Fantaz File Explorer.lnk'
        if ($createdShortcut -eq $expectedShortcut -and (Test-Path -LiteralPath $createdShortcut)) {
            Remove-Item -LiteralPath $createdShortcut
        }
    }
    Notify-Associations
    Write-Output 'Previous per-user folder, drive, and Win+E associations restored. The portable application and backups are retained.'
}

if ($Action -eq 'Status') {
    foreach ($setting in $desired) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($setting.Path)
        $actual = $null
        try { if ($null -ne $key) { $actual = $key.GetValue($setting.Name) } }
        finally { if ($null -ne $key) { $key.Dispose() } }
        [pscustomobject]@{Path="HKCU\$($setting.Path)"; Name=$setting.Name;
            Expected=$setting.Value; Actual=$actual; Matches=($null -ne $actual -and $actual -ceq $setting.Value)}
    }
}
