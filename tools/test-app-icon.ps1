[CmdletBinding()]
param([string]$Executable = '')

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$lazarus = Join-Path $repoRoot '.tools\lazarus'
$testProject = Join-Path $repoRoot 'src\.appicon_test.lpi'
$testIcon = Join-Path $repoRoot 'src\.appicon_test.ico'
$testOutput = Join-Path $repoRoot '.tools\app-icon-tests'
if ($Executable) { $Executable = (Resolve-Path -LiteralPath $Executable).Path }
if ((Test-Path -LiteralPath $testProject) -or (Test-Path -LiteralPath $testIcon)) {
    throw 'Temporary app-icon test project already exists.'
}
New-Item -ItemType Directory -Path $testOutput -Force | Out-Null
$previousPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    [xml]$project = Get-Content -LiteralPath 'src\doublecmd.lpi' -Raw -Encoding UTF8
    Copy-Item -LiteralPath 'tests\appicon_test.lpr' -Destination $testOutput -Force
    $project.SelectSingleNode('/CONFIG/ProjectOptions/Units/Unit0/Filename').SetAttribute('Value', '..\.tools\app-icon-tests\appicon_test.lpr')
    foreach ($node in $project.SelectNodes('//CompilerOptions/Target/Filename')) {
        $node.SetAttribute('Value', '..\.tools\app-icon-tests\appicon_test')
    }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/UnitOutputDirectory')) {
        $node.SetAttribute('Value', '..\.tools\app-icon-tests\units')
    }
    foreach ($node in $project.SelectNodes('//GraphicApplication')) { $node.SetAttribute('Value', 'False') }
    $project.Save($testProject)
    Copy-Item -LiteralPath 'src\doublecmd.ico' -Destination $testIcon
    $env:PATH = "$lazarus;$lazarus\fpc\3.2.2\bin\x86_64-win64;$previousPath"
    & "$lazarus\lazbuild.exe" '--pcp=.tools\lazarus-config' "--lazarusdir=$lazarus" `
        '--cpu=x86_64' '--os=win64' '--ws=win32' '--build-all' '--bm=DarkWin' $testProject `
        > (Join-Path $testOutput 'build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Test compilation failed: $testOutput\build.log" }
    $testArguments = @((Join-Path $repoRoot 'src\doublecmd.ico'))
    if ($Executable) { $testArguments += $Executable }
    & (Join-Path $testOutput 'appicon_test.exe') @testArguments
    if ($LASTEXITCODE -ne 0) { throw "Icon test failed with exit code $LASTEXITCODE" }
} finally {
    $env:PATH = $previousPath
    Pop-Location
    foreach ($temporaryFile in @($testProject, $testIcon)) {
        if (Test-Path -LiteralPath $temporaryFile) { Remove-Item -LiteralPath $temporaryFile }
    }
}
