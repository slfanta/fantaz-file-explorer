[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ApplicationDir,
    [string]$ClassesRoot = 'Software\Classes',
    [string]$StartupRoot = 'Software\Microsoft\Windows\CurrentVersion\Run',
    [switch]$NoNotify
)
$ErrorActionPreference = 'Stop'
$ApplicationDir = [IO.Path]::GetFullPath($ApplicationDir).TrimEnd('\')
$exe = Join-Path $ApplicationDir 'doublecmd.exe'
$bridge = Join-Path $ApplicationDir 'fantaz-shell.exe'
$folderCommands = @(('"' + $bridge + '" "%1"'), ('"' + $exe + '" --client --no-splash -T "%1"'))
$launchCommand = '"' + $exe + '" --client --no-splash'

function Read-Default([string]$Path) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    try { if ($key) { return $key.GetValue('') } }
    finally { if ($key) { $key.Dispose() } }
}
function Remove-Value([string]$Path, [string]$Name) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path, $true)
    try { if ($key) { $key.DeleteValue($Name, $false) } }
    finally { if ($key) { $key.Dispose() } }
}
function Remove-EmptyKey([string]$Path) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    $empty = $false
    try { if ($key) { $empty = $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0 } }
    finally { if ($key) { $key.Dispose() } }
    if ($empty) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($Path, $false) }
}
$changed = $false
foreach ($class in @('Directory', 'Drive')) {
    $shellPath = "$ClassesRoot\$class\shell"
    foreach ($verb in @('DoubleCommander', 'open')) {
        $commandPath = "$shellPath\$verb\command"
        if ((Read-Default $commandPath) -in $folderCommands) {
            Remove-Value $commandPath ''
            Remove-Value $commandPath 'DelegateExecute'
            Remove-EmptyKey $commandPath
            if ($verb -eq 'DoubleCommander') {
                Remove-Value "$shellPath\$verb" ''
                Remove-Value "$shellPath\$verb" 'Icon'
                if ((Read-Default $shellPath) -eq 'DoubleCommander') { Remove-Value $shellPath '' }
                Remove-EmptyKey "$shellPath\$verb"
            }
            $changed = $true
        }
    }
}
$winE = "$ClassesRoot\CLSID\{52205fd8-5dfb-447d-801a-d0b52f2e83e1}\shell"
foreach ($verb in @('open', 'OpenNewWindow')) {
    $path = "$winE\$verb\command"
    if ((Read-Default $path) -eq $launchCommand) {
        Remove-Value $path ''
        Remove-Value $path 'DelegateExecute'
        Remove-EmptyKey $path
        $changed = $true
    }
}
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($StartupRoot, $true)
try {
    if ($key) {
        $command = [string]$key.GetValue('FantazFileExplorer', '')
        if ($command.StartsWith('"' + $exe + '" ', [StringComparison]::OrdinalIgnoreCase)) {
            $key.DeleteValue('FantazFileExplorer', $false)
        }
    }
} finally { if ($key) { $key.Dispose() } }
if ($changed -and -not $NoNotify) {
    Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class FantazUninstallNotification {
    [DllImport("shell32.dll")] public static extern void SHChangeNotify(uint e, uint f, IntPtr a, IntPtr b);
}
'@
    [FantazUninstallNotification]::SHChangeNotify(0x08000000, 0x2000, [IntPtr]::Zero, [IntPtr]::Zero)
}
Write-Output 'Removed integration owned by this Fantaz copy. Other managers and saved settings are retained.'
