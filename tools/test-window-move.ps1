[CmdletBinding()]
param(
    [string]$PortableDirectory = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $PortableDirectory) { $PortableDirectory = Join-Path $repoRoot 'dist\Fantaz File Explorer - latest' }
$PortableDirectory = (Resolve-Path -LiteralPath $PortableDirectory).Path
$testRoot = Join-Path $repoRoot '.tools\window-move-test'
$testApp = Join-Path $testRoot 'application'
$testSettings = Join-Path $testRoot ('settings-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$projectPath = Join-Path $repoRoot 'src\.window_move_test.lpi'
$mainPath = Join-Path $repoRoot 'src\.window_move_test.lpr'
$iconPath = Join-Path $repoRoot 'src\.window_move_test.ico'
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
# Many inactive tabs must not add work to a position-only change.
$systemDrive = $env:SystemDrive + '\'
[xml]$tabs = '<doublecmd><Tabs><OpenedTabs><Left><ActiveTab>0</ActiveTab></Left><Right><ActiveTab>0</ActiveTab></Right></OpenedTabs></Tabs></doublecmd>'
foreach ($side in @('Left','Right')) {
    $parent = $tabs.SelectSingleNode("/doublecmd/Tabs/OpenedTabs/$side")
    for ($i = 0; $i -lt 40; $i++) {
        $fragment = $tabs.CreateDocumentFragment()
        $fragment.InnerXml = '<Tab><FileView Type="columns"><History><Entry Active="True"><FileSource Type="FileSystem"/><Paths><Path>' + $systemDrive + '</Path></Paths></Entry></History><ColumnsView><DetailsFontSize>9</DetailsFontSize><ColumnsSet>Small detailed</ColumnsSet></ColumnsView></FileView></Tab>'
        $parent.AppendChild($fragment) > $null
    }
}
$tabs.Save((Join-Path $testSettings 'tabs.xml'))
$previousPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    $main = Get-Content -LiteralPath 'src\doublecmd.lpr' -Raw -Encoding UTF8
    $main = $main.Replace('  uDebug,', '  uDebug, uWindowMoveTest,')
    $main = $main.Replace('      Application.Run;', @'
      try
        RunWindowMoveTest;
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
    $project.SelectSingleNode('/CONFIG/ProjectOptions/Units/Unit0/Filename').SetAttribute('Value', '.window_move_test.lpr')
    foreach ($node in $project.SelectNodes('//CompilerOptions/Target/Filename')) { $node.SetAttribute('Value', '..\.tools\window-move-test\application\window_move_runner') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/UnitOutputDirectory')) { $node.SetAttribute('Value', '..\.tools\window-move-test\units') }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/OtherUnitFiles')) { $node.SetAttribute('Value', $node.GetAttribute('Value') + ';..\tests') }
    foreach ($node in $project.SelectNodes('//GraphicApplication')) { $node.SetAttribute('Value', 'False') }
    $project.Save($projectPath)
    $env:PATH = "$lazarus;$lazarus\fpc\3.2.2\bin\x86_64-win64;$previousPath"
    & "$lazarus\lazbuild.exe" '--pcp=.tools\lazarus-config' "--lazarusdir=$lazarus" '--cpu=x86_64' '--os=win64' '--ws=win32' '--build-all' '--bm=DarkWin' $projectPath > (Join-Path $testRoot 'build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $testRoot\build.log" }
    & (Join-Path $repoRoot 'tools\extractdwrflnfo.exe') (Join-Path $testApp 'window_move_runner.dbg') > $null
    $testArgs = '--client --no-splash --servername=window-move-test --config-dir="' + $testSettings + '" -L "' + $env:SystemDrive + '\"'
    $process = Start-Process -FilePath (Join-Path $testApp 'window_move_runner.exe') -ArgumentList $testArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $testRoot 'result.log') -RedirectStandardError (Join-Path $testRoot 'error.log')
    $null = $process.Handle
    if (-not $process.WaitForExit(90000)) {
        Stop-Process -Id $process.Id
        throw "Window movement test timed out: $testRoot\result.log"
    }
    Get-Content -LiteralPath (Join-Path $testRoot 'result.log')
    $process.Refresh()
    $exceptionLogs = @(Get-ChildItem -LiteralPath $testSettings -Filter '*.err')
    if ($exceptionLogs.Count -gt 0) {
        $exceptionLogs | ForEach-Object { Get-Content -LiteralPath $_.FullName }
        throw 'Application exception during the replacement test.'
    }
    if (-not (Select-String -LiteralPath (Join-Path $testRoot 'result.log') -SimpleMatch 'Window movement checks passed.')) {
        throw 'Window movement test did not reach its completion marker.'
    }
    if ($process.ExitCode -ne 0) {
        Get-Content -LiteralPath (Join-Path $testRoot 'error.log')
        throw "Window movement test failed with exit code $($process.ExitCode)"
    }
} finally {
    $env:PATH = $previousPath
    Pop-Location
    foreach ($path in @($projectPath, $mainPath, $iconPath)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
}
