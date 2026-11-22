[CmdletBinding()]
param(
    [string]$PortableDirectory = '',
    [switch]$SingleFilePane
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $PortableDirectory) { $PortableDirectory = Join-Path $repoRoot 'dist\Fantaz File Explorer - latest' }
$PortableDirectory = (Resolve-Path -LiteralPath $PortableDirectory).Path
$testRoot = Join-Path $repoRoot '.tools\sort-preview-test'
$testApp = Join-Path $testRoot 'application'
$testSettings = Join-Path $testRoot ('settings-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$projectPath = Join-Path $repoRoot 'src\.sort_preview_test.lpi'
$mainPath = Join-Path $repoRoot 'src\.sort_preview_test.lpr'
$iconPath = Join-Path $repoRoot 'src\.sort_preview_test.ico'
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
$rightVisible = if ($SingleFilePane) { 'False' } else { 'True' }
[IO.File]::WriteAllText((Join-Path $testSettings 'doublecmd.xml'), '<doublecmd><MainWindow><Position Save="True"><Width>962</Width><Height>822</Height><PixelsPerInch>120</PixelsPerInch><Maximized>True</Maximized></Position><Panes><RightVisible>' + $rightVisible + '</RightVisible><PreviewVisible>True</PreviewVisible><PreviewWidth>355</PreviewWidth></Panes></MainWindow></doublecmd>')
$previousPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    $main = Get-Content -LiteralPath 'src\doublecmd.lpr' -Raw -Encoding UTF8
    $main = $main.Replace('  uDebug,', '  uDebug, uSortPreviewTest,')
    $main = $main.Replace('      Application.Run;', @'
      try
        RunSortPreviewTest;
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
    $project.SelectSingleNode('/CONFIG/ProjectOptions/Units/Unit0/Filename').SetAttribute('Value', '.sort_preview_test.lpr')
    foreach ($node in $project.SelectNodes('//CompilerOptions/Target/Filename')) { $node.SetAttribute('Value', '..\.tools\sort-preview-test\application\sort_preview_runner') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/UnitOutputDirectory')) { $node.SetAttribute('Value', '..\.tools\sort-preview-test\units') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/OtherUnitFiles')) { $node.SetAttribute('Value', $node.GetAttribute('Value') + ';..\tests') }
    foreach ($node in $project.SelectNodes('//GraphicApplication')) { $node.SetAttribute('Value', 'False') }
    $project.Save($projectPath)
    $env:PATH = "$lazarus;$lazarus\fpc\3.2.2\bin\x86_64-win64;$previousPath"
    & "$lazarus\lazbuild.exe" '--pcp=.tools\lazarus-config' "--lazarusdir=$lazarus" '--cpu=x86_64' '--os=win64' '--ws=win32' '--build-all' '--bm=DarkWin' $projectPath > (Join-Path $testRoot 'build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $testRoot\build.log" }
    & (Join-Path $repoRoot 'tools\extractdwrflnfo.exe') (Join-Path $testApp 'sort_preview_runner.dbg') > $null
    $testArgs = '--client --no-splash --servername=sort-preview-test --config-dir="' + $testSettings + '" -L "' + $env:SystemDrive + '\"'
    $process = Start-Process -FilePath (Join-Path $testApp 'sort_preview_runner.exe') -ArgumentList $testArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $testRoot 'result.log') -RedirectStandardError (Join-Path $testRoot 'error.log')
    $null = $process.Handle
    if (-not $process.WaitForExit(90000)) {
        Stop-Process -Id $process.Id
        throw "Sort/preview test timed out: $testRoot\result.log"
    }
    Get-Content -LiteralPath (Join-Path $testRoot 'result.log')
    $process.Refresh()
    $exceptionLogs = @(Get-ChildItem -LiteralPath $testSettings -Filter '*.err')
    if ($exceptionLogs.Count -gt 0) {
        $exceptionLogs | ForEach-Object { Get-Content -LiteralPath $_.FullName }
        throw 'Application exception during the replacement test.'
    }
    if (-not (Select-String -LiteralPath (Join-Path $testRoot 'result.log') -SimpleMatch 'Sort and preview divider checks passed.')) {
        throw 'Sort/preview test did not reach its completion marker.'
    }
    if ($process.ExitCode -ne 0) {
        Get-Content -LiteralPath (Join-Path $testRoot 'error.log')
        throw "Sort/preview test failed with exit code $($process.ExitCode)"
    }
} finally {
    $env:PATH = $previousPath
    Pop-Location
    foreach ($path in @($projectPath, $mainPath, $iconPath)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
}
