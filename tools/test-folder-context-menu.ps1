[CmdletBinding()]
param(
    [string]$PortableDirectory = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $PortableDirectory) { $PortableDirectory = Join-Path $repoRoot 'dist\Fantaz File Explorer - latest' }
$PortableDirectory = (Resolve-Path -LiteralPath $PortableDirectory).Path
$testRoot = Join-Path $repoRoot '.tools\folder-context-test'
$testApp = Join-Path $testRoot 'application'
$testSettings = Join-Path $testRoot ('settings-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$projectPath = Join-Path $repoRoot 'src\.folder_context_test.lpi'
$mainPath = Join-Path $repoRoot 'src\.folder_context_test.lpr'
$iconPath = Join-Path $repoRoot 'src\.folder_context_test.ico'
$lazarus = Join-Path $repoRoot '.tools\lazarus'
foreach ($path in @($projectPath, $mainPath, $iconPath)) {
    if (Test-Path -LiteralPath $path) { throw "Temporary test source already exists: $path" }
}
New-Item -ItemType Directory -Path $testApp, $testSettings -Force > $null
foreach ($item in Get-ChildItem -LiteralPath $PortableDirectory -Force) {
    if ($item.Name -in @('settings','cache','.update')) { continue }
    Copy-Item -LiteralPath $item.FullName -Destination $testApp -Recurse -Force
}
powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'build-shell-bridge.ps1') -OutputDirectory $testApp
if ($LASTEXITCODE -ne 0) { throw 'Native shell bridge build failed.' }
# Reproduce a restored preview pane, rather than only toggling it after startup.
[IO.File]::WriteAllText((Join-Path $testSettings 'doublecmd.xml'), '<doublecmd><MainWindow><Panes><RightVisible>True</RightVisible><PreviewVisible>True</PreviewVisible><PreviewWidth>250</PreviewWidth></Panes></MainWindow></doublecmd>')
# Exercise the upgrade from the existing default F5=Copy shortcut file.
[IO.File]::WriteAllText((Join-Path $testSettings 'shortcuts.scf'), '<doublecmd><Hotkeys Version="73"><Form Name="Main"><Hotkey><Shortcut>F2</Shortcut><Command>cm_RenameOnly</Command></Hotkey><Hotkey><Shortcut>F5</Shortcut><Command>cm_Copy</Command></Hotkey><Hotkey><Shortcut>Ctrl+R</Shortcut><Command>cm_Refresh</Command></Hotkey></Form></Hotkeys></doublecmd>')
$nativeDir = Join-Path $testRoot 'native'
New-Item -ItemType Directory -Path $nativeDir -Force > $null
Copy-Item -LiteralPath (Join-Path $PortableDirectory 'doublecmd.exe') -Destination $nativeDir -Force
$compiler = 'C:\tools\winlibs\gcc-16.1.0-mingw-w64ucrt-14.0.0-r2\mingw64\bin\g++.exe'
$links = @('-lole32','-loleaut32','-lshell32','-lshlwapi','-luuid','-lgdi32','-luxtheme','-ladvapi32')
$flags = @('-std=c++17','-O2','-Wall','-Wextra','-Wno-unused-parameter','-DUNICODE','-D_UNICODE','-municode','-static','-static-libgcc','-static-libstdc++')
& $compiler @flags (Join-Path $repoRoot 'tests\foldermenu_native.cpp') '-o' (Join-Path $nativeDir 'native_menu_test.exe') @links
if ($LASTEXITCODE -ne 0) { throw 'Native folder-menu test compile failed.' }
$nativeFolder = Join-Path $nativeDir 'folder fixture'
New-Item -ItemType Directory -Path $nativeFolder -Force > $null
$native = Start-Process -FilePath (Join-Path $nativeDir 'native_menu_test.exe') -ArgumentList ('"'+$nativeFolder+'" "'+(Join-Path $nativeDir 'request.bin')+'"') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $nativeDir 'result.log') -RedirectStandardError (Join-Path $nativeDir 'error.log')
$null = $native.Handle
if (-not $native.WaitForExit(15000)) { Stop-Process -Id $native.Id; throw 'Native folder-menu test timed out.' }
Get-Content (Join-Path $nativeDir 'result.log')
if ($native.ExitCode -ne 0) { Get-Content (Join-Path $nativeDir 'error.log'); throw 'Native folder-menu test failed.' }
& $compiler @flags (Join-Path $repoRoot 'tests\foldermenu_stub.cpp') '-o' (Join-Path $testApp 'fantaz-shell.exe') @links
if ($LASTEXITCODE -ne 0) { throw 'Folder-menu lifecycle stub compile failed.' }
$previousPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    $main = Get-Content -LiteralPath 'src\doublecmd.lpr' -Raw -Encoding UTF8
    $main = $main.Replace('  uDebug,', '  uDebug, uFolderContextTest,')
    $main = $main.Replace('      Application.Run;', @'
      try
        RunFolderContextTest;
      except
        on E: Exception do
        begin
          WriteLn(StdErr, E.ClassName, ': ', E.Message);
          DumpExceptionBackTrace(StdErr);
          ExitCode := 1;
        end;
      end;
      Application.Terminate;
'@)
    [IO.File]::WriteAllText($mainPath, $main)
    Copy-Item -LiteralPath 'src\doublecmd.ico' -Destination $iconPath
    [xml]$project = Get-Content -LiteralPath 'src\doublecmd.lpi' -Raw -Encoding UTF8
    $project.SelectSingleNode('/CONFIG/ProjectOptions/Units/Unit0/Filename').SetAttribute('Value', '.folder_context_test.lpr')
    foreach ($node in $project.SelectNodes('//CompilerOptions/Target/Filename')) { $node.SetAttribute('Value', '..\.tools\folder-context-test\application\folder_context_runner') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/UnitOutputDirectory')) { $node.SetAttribute('Value', '..\.tools\folder-context-test\units') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/OtherUnitFiles')) { $node.SetAttribute('Value', $node.GetAttribute('Value') + ';..\tests') }
    foreach ($node in $project.SelectNodes('//GraphicApplication')) { $node.SetAttribute('Value', 'False') }
    $project.Save($projectPath)
    $env:PATH = "$lazarus;$lazarus\fpc\3.2.2\bin\x86_64-win64;$previousPath"
    & "$lazarus\lazbuild.exe" '--pcp=.tools\lazarus-config' "--lazarusdir=$lazarus" '--cpu=x86_64' '--os=win64' '--ws=win32' '--build-all' '--bm=DarkWin' $projectPath > (Join-Path $testRoot 'build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $testRoot\build.log" }
    & (Join-Path $repoRoot 'tools\extractdwrflnfo.exe') (Join-Path $testApp 'folder_context_runner.dbg') > $null
    $testArgs = '--client --no-splash --servername=folder-context-test --config-dir="' + $testSettings + '" -L "' + $env:SystemDrive + '\"'
    $process = Start-Process -FilePath (Join-Path $testApp 'folder_context_runner.exe') -ArgumentList $testArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $testRoot 'result.log') -RedirectStandardError (Join-Path $testRoot 'error.log')
    $null = $process.Handle
    if (-not $process.WaitForExit(90000)) {
        Stop-Process -Id $process.Id
        throw "Folder context test timed out: $testRoot\result.log"
    }
    Get-Content -LiteralPath (Join-Path $testRoot 'result.log')
    $process.Refresh()
    $exceptionLogs = @(Get-ChildItem -LiteralPath $testSettings -Filter '*.err')
    if ($exceptionLogs.Count -gt 0) {
        $exceptionLogs | ForEach-Object { Get-Content -LiteralPath $_.FullName }
        throw 'Application exception during the replacement test.'
    }
    if (-not (Select-String -LiteralPath (Join-Path $testRoot 'result.log') -SimpleMatch 'Folder context host lifecycle checks passed.')) {
        throw 'Folder context test did not reach its completion marker.'
    }
    if ($process.ExitCode -ne 0) {
        Get-Content -LiteralPath (Join-Path $testRoot 'error.log')
        throw "Folder context test failed with exit code $($process.ExitCode)"
    }
} finally {
    $env:PATH = $previousPath
    Pop-Location
    foreach ($path in @($projectPath, $mainPath, $iconPath)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
}
