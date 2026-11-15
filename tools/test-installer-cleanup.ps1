[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = 'Software\FantazInstallerTests\Cleanup-' + $PID
$classes = "$root\Classes"
$run = "$root\Run"
$application = Join-Path $PSScriptRoot '..\.tools\installer-cleanup-fixture'
$application = [IO.Path]::GetFullPath($application)
$exe = Join-Path $application 'doublecmd.exe'
$command = '"' + (Join-Path $application 'fantaz-shell.exe') + '" "%1"'
function Put([string]$Path, [string]$Name, [string]$Value) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Path)
    try { $key.SetValue($Name, $Value) } finally { $key.Dispose() }
}
function Read([string]$Path, [string]$Name) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    try { if ($key) { $key.GetValue($Name) } } finally { if ($key) { $key.Dispose() } }
}
try {
    Put "$classes\Directory\shell" '' 'DoubleCommander'
    Put "$classes\Directory\shell\DoubleCommander\command" '' $command
    Put "$classes\Directory\shell\DoubleCommander" 'Unrelated' 'keep me'
    Put "$classes\Directory\shell\open\command" '' $command
    Put "$classes\Directory\shell\open\command" 'DelegateExecute' ''
    Put "$classes\Drive\shell\open\command" '' 'another manager'
    Put $run 'FantazFileExplorer' ('"' + $exe + '" --start-in-tray')
    Put $run 'AnotherApp' 'keep me'
    & (Join-Path $PSScriptRoot 'remove-owned-integration.ps1') -ApplicationDir $application -ClassesRoot $classes -StartupRoot $run -NoNotify
    if ($null -ne (Read "$classes\Directory\shell\open\command" '')) { throw 'Owned folder override was retained.' }
    if ($null -ne (Read "$classes\Directory\shell" '')) { throw 'Owned default verb was retained.' }
    if ((Read "$classes\Directory\shell\DoubleCommander" 'Unrelated') -ne 'keep me') { throw 'Unrelated registry data was lost.' }
    if ((Read "$classes\Drive\shell\open\command" '') -ne 'another manager') { throw 'Other manager registration was changed.' }
    if ($null -ne (Read $run 'FantazFileExplorer')) { throw 'Owned startup entry was retained.' }
    if ((Read $run 'AnotherApp') -ne 'keep me') { throw 'Another startup entry was changed.' }
    Put $run 'FantazFileExplorer' '"C:\another-copy\doublecmd.exe" --start-in-tray'
    & (Join-Path $PSScriptRoot 'remove-owned-integration.ps1') -ApplicationDir $application -ClassesRoot $classes -StartupRoot $run -NoNotify
    if ((Read $run 'FantazFileExplorer') -notlike '*another-copy*') { throw 'Another Fantaz startup copy was changed.' }
    'Owned-integration cleanup and preservation checks passed.'
} finally {
    if (-not $root.StartsWith('Software\FantazInstallerTests\Cleanup-')) { throw 'Unexpected cleanup fixture root.' }
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($root, $false)
}
