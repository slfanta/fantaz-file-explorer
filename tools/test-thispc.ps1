[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$lazarus = Join-Path $repoRoot '.tools\lazarus'
$testProject = Join-Path $repoRoot 'src\.thispc_test.lpi'
$testOutput = Join-Path $repoRoot '.tools\preview-tests'
if (Test-Path -LiteralPath $testProject) { throw "Temporary test project already exists: $testProject" }
New-Item -ItemType Directory -Path $testOutput -Force | Out-Null
$previousPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    # Reuse the application's packages, platform paths and DarkWin definitions.
    # Keep test units separate so testing cannot replace application units.
    [xml]$project = Get-Content -LiteralPath 'src\doublecmd.lpi' -Raw -Encoding UTF8
    $project.SelectSingleNode('/CONFIG/ProjectOptions/Units/Unit0/Filename').SetAttribute('Value', '..\tests\thispc_test.lpr')
    foreach ($node in $project.SelectNodes('//CompilerOptions/Target/Filename')) {
        $node.SetAttribute('Value', '..\.tools\preview-tests\thispc_test')
    }
    foreach ($node in $project.SelectNodes('//CompilerOptions/SearchPaths/UnitOutputDirectory')) {
        $node.SetAttribute('Value', '..\.tools\preview-tests\thispc-units')
    }
    foreach ($node in $project.SelectNodes('//GraphicApplication')) { $node.SetAttribute('Value', 'False') }
    $project.Save($testProject)
    $env:PATH = "$lazarus;$lazarus\fpc\3.2.2\bin\x86_64-win64;$previousPath"
    & "$lazarus\lazbuild.exe" '--pcp=.tools\lazarus-config' "--lazarusdir=$lazarus" `
        '--cpu=x86_64' '--os=win64' '--ws=win32' '--build-all' '--bm=DarkWin' $testProject `
        > (Join-Path $testOutput 'thispc-build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Test compilation failed: $testOutput\thispc-build.log" }
    & (Join-Path $testOutput 'thispc_test.exe')
    if ($LASTEXITCODE -ne 0) { throw "This PC test failed with exit code $LASTEXITCODE" }
} finally {
    $env:PATH = $previousPath
    Pop-Location
    if (Test-Path -LiteralPath $testProject) { Remove-Item -LiteralPath $testProject }
}
