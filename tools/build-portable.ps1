[CmdletBinding()]
param(
    [string]$LazarusDir = '',
    [string]$SevenZip = 'C:\Program Files\7-Zip\7z.exe',
    [switch]$SkipBuild,
    [string]$BuildProducts = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if ($BuildProducts -and -not $SkipBuild) { throw 'BuildProducts requires SkipBuild.' }
if ($BuildProducts) {
    $BuildProducts = (Resolve-Path -LiteralPath $BuildProducts).Path
    foreach ($name in @('doublecmd.exe', 'doublecmd.zdli')) {
        if (-not (Test-Path -LiteralPath (Join-Path $BuildProducts $name))) { throw "Missing build product: $name" }
    }
}
if (-not $LazarusDir) { $LazarusDir = Join-Path $repoRoot '.tools\lazarus' }
$LazarusDir = (Resolve-Path -LiteralPath $LazarusDir).Path
$fpcRoot = Join-Path $LazarusDir 'fpc\3.2.2'
$fpcBin = Join-Path $fpcRoot 'bin\x86_64-win64'
$compiler = Join-Path $fpcBin 'fpc.exe'
$lazbuild = Join-Path $LazarusDir 'lazbuild.exe'
foreach ($requiredTool in @($compiler, $lazbuild, $SevenZip)) {
    if (-not (Test-Path -LiteralPath $requiredTool -PathType Leaf)) {
        throw "Required build tool was not found: $requiredTool"
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$logDir = Join-Path $repoRoot "build-logs\portable-$stamp"
$configDir = Join-Path $repoRoot '.tools\lazarus-config'
$downloadDir = Join-Path $repoRoot '.tools\downloads'
New-Item -ItemType Directory -Path $logDir, $configDir, $downloadDir -Force | Out-Null

function Invoke-BuildTool {
    param([string]$Label, [string]$Program, [string[]]$Arguments)
    $logPath = Join-Path $logDir "$Label.log"
    Write-Host "Running $Label (log: $logPath)"
    # Windows PowerShell represents native stderr as error records. Check the
    # native exit code after recording both output streams instead.
    $ErrorActionPreference = 'Continue'
    & $Program @Arguments > $logPath 2>&1
    $toolExitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($toolExitCode -ne 0) {
        Get-Content -LiteralPath $logPath -Tail 40 | Write-Host
        throw "$Label failed with exit code $toolExitCode. See $logPath"
    }
}

$oldPath = $env:PATH
Push-Location -LiteralPath $repoRoot
try {
    $env:PATH = "$LazarusDir;$fpcBin;$oldPath"
    if (-not (Test-Path -LiteralPath (Join-Path $fpcBin 'fpc.cfg'))) {
        Invoke-BuildTool -Label 'configure-fpc' -Program (Join-Path $fpcBin 'fpcmkcfg.exe') -Arguments @(
            '-d', "basepath=$fpcRoot", '-o', (Join-Path $fpcBin 'fpc.cfg')
        )
    }
    $environmentFile = Join-Path $configDir 'environmentoptions.xml'
    if (-not (Test-Path -LiteralPath $environmentFile)) {
        $xmlLazarus = [Security.SecurityElement]::Escape($LazarusDir)
        $xmlCompiler = [Security.SecurityElement]::Escape($compiler)
        $xmlSource = [Security.SecurityElement]::Escape((Join-Path $fpcRoot 'source'))
        $xmlMake = [Security.SecurityElement]::Escape((Join-Path $fpcBin 'make.exe'))
        @"
<?xml version="1.0"?>
<CONFIG><EnvironmentOptions><Version Value="110"/>
<LazarusDirectory Value="$xmlLazarus"/>
<CompilerFilename Value="$xmlCompiler"/>
<FPCSourceDirectory Value="$xmlSource"/>
<MakeFilename Value="$xmlMake"/>
</EnvironmentOptions></CONFIG>
"@ | Set-Content -LiteralPath $environmentFile -Encoding UTF8
    }

    $commonOptions = @("--pcp=$configDir", "--lazarusdir=$LazarusDir", "--compiler=$compiler",
        '--cpu=x86_64', '--os=win64', '--ws=win32')
    if (-not $SkipBuild) {
        # These package and plugin lists match the upstream Windows build.
        $components = @('chsdet\chsdet.lpk', 'multithreadprocs\multithreadprocslaz.lpk',
            'kascrypt\kascrypt.lpk', 'doublecmd\doublecmd_common.lpk', 'Image32\Image32.lpk',
            'KASToolBar\kascomp.lpk', 'viewer\viewerpackage.lpk', 'gifview\gifview.lpk',
            'synunihighlighter\synuni.lpk', 'virtualterminal\virtualterminal.lpk')
        foreach ($component in $components) {
            $label = 'component-' + [IO.Path]::GetFileNameWithoutExtension($component)
            Invoke-BuildTool -Label $label -Program $lazbuild -Arguments ($commonOptions + @("components\$component"))
        }
        $plugins = @('wcx\base64\src\base64wcx.lpi', 'wcx\deb\src\deb.lpi',
            'wcx\rpm\src\rpm.lpi', 'wcx\sevenzip\src\sevenzipwcx.lpi',
            'wcx\unrar\src\unrar.lpi', 'wcx\zip\src\zip.lpi',
            'wdx\rpm_wdx\src\rpm_wdx.lpi', 'wdx\deb_wdx\src\deb_wdx.lpi',
            'wdx\audioinfo\src\AudioInfo.lpi', 'wfx\ftp\src\ftp.lpi',
            'wlx\wmp\src\wmp.lpi', 'wlx\preview\src\preview.lpi',
            'wlx\richview\src\richview.lpi')
        foreach ($plugin in $plugins) {
            $label = 'plugin-' + [IO.Path]::GetFileNameWithoutExtension($plugin)
            Invoke-BuildTool -Label $label -Program $lazbuild -Arguments ($commonOptions + @("plugins\$plugin"))
        }
        Invoke-BuildTool -Label 'doublecmd' -Program $lazbuild -Arguments ($commonOptions + @('--bm=DarkWin', 'src\doublecmd.lpi'))
        Invoke-BuildTool -Label 'debug-info-tool' -Program $lazbuild -Arguments ($commonOptions + @('tools\extractdwrflnfo.lpi'))
        Invoke-BuildTool -Label 'extract-debug-info' -Program (Join-Path $repoRoot 'tools\extractdwrflnfo.exe') -Arguments @('doublecmd.dbg')
    }

    $runtimeArchive = Join-Path $downloadDir 'windows.7z'
    if (-not (Test-Path -LiteralPath $runtimeArchive)) {
        Invoke-BuildTool -Label 'download-runtime' -Program 'curl.exe' -Arguments @(
            '--fail', '--location', '--retry', '2', '--output', $runtimeArchive,
            'https://raw.githubusercontent.com/doublecmd/external/main/windows.7z')
    }
    $runtimeRoot = Join-Path $repoRoot '.tools\runtime'
    Invoke-BuildTool -Label 'extract-runtime' -Program $SevenZip -Arguments @('x', '-y', "-o$runtimeRoot", $runtimeArchive)
    $runtimeDir = Join-Path $runtimeRoot 'windows\lib\x86_64'
    foreach ($runtimeFile in Get-ChildItem -LiteralPath $runtimeDir -File) {
        $destination = Join-Path $repoRoot $runtimeFile.Name
        # An isolated test instance may still have unchanged runtime DLLs open.
        if ((Test-Path -LiteralPath $destination) -and
            (Get-FileHash -LiteralPath $destination).Hash -eq
            (Get-FileHash -LiteralPath $runtimeFile.FullName).Hash) { continue }
        Copy-Item -LiteralPath $runtimeFile.FullName -Destination $destination -Force
    }

    [xml]$project = Get-Content -LiteralPath 'src\doublecmd.lpi' -Encoding UTF8
    $versionInfo = $project.CONFIG.ProjectOptions.VersionInfo
    $micro = if ($versionInfo.HasChildNodes -and $versionInfo.SelectSingleNode('RevisionNr')) {
        $versionInfo.RevisionNr.Value
    } else { '0' }
    $version = "$($versionInfo.MajorVersionNr.Value).$($versionInfo.MinorVersionNr.Value).$micro"
    $packageName = "fantaz-file-explorer-$version-$stamp.x86_64-win64-portable"
    $stageRoot = Join-Path $repoRoot "dist\$packageName"
    $packageRoot = Join-Path $stageRoot 'doublecmd'
    New-Item -ItemType Directory -Path $stageRoot | Out-Null
    $previousPackDir = $env:BUILD_PACK_DIR
    try {
        $env:BUILD_PACK_DIR = $stageRoot
        Invoke-BuildTool -Label 'stage-portable' -Program $env:ComSpec -Arguments @('/d', '/c', 'install\windows\install.bat')
    } finally {
        $env:BUILD_PACK_DIR = $previousPackDir
    }
    if ($BuildProducts) {
        foreach ($name in @('doublecmd.exe', 'doublecmd.zdli')) {
            Copy-Item -LiteralPath (Join-Path $BuildProducts $name) -Destination $packageRoot -Force
        }
    }
    Invoke-BuildTool -Label 'native-shell-bridge' -Program 'powershell.exe' -Arguments @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $repoRoot 'tools\build-shell-bridge.ps1'), '-OutputDirectory', $packageRoot)
    Copy-Item -LiteralPath (Join-Path $repoRoot 'src\platform\win\shellbridge\LICENSE.Files-MIT') `
        -Destination (Join-Path $packageRoot 'LICENSE.shell-bridge.txt')
    $integrationDir = Join-Path $packageRoot 'integration'
    New-Item -ItemType Directory -Path $integrationDir -Force > $null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'tools\set-default-file-manager.ps1') -Destination $integrationDir
    Copy-Item -LiteralPath (Join-Path $repoRoot 'tools\remove-owned-integration.ps1') -Destination $integrationDir
    Copy-Item -LiteralPath (Join-Path $repoRoot 'install\README-REDISTRIBUTION.txt') -Destination $packageRoot
    # Windows accepts small PNG-compressed ICO entries that Lazarus cannot
    # decode. Exercise TIcon against the actual shipping EXE before archiving.
    Invoke-BuildTool -Label 'validate-app-icon' -Program 'powershell.exe' -Arguments @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $repoRoot 'tools\test-app-icon.ps1'),
        '-Executable', (Join-Path $packageRoot 'doublecmd.exe'))
    $settingsDir = Join-Path $packageRoot 'settings'
    New-Item -ItemType Directory -Path $settingsDir -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $settingsDir 'doublecmd.inf'), [byte[]]@())
    Copy-Item -LiteralPath (Join-Path $repoRoot 'install\media-collection.ini') -Destination $settingsDir

    $requiredFiles = @('doublecmd.exe', 'fantaz-shell.exe', 'integration\set-default-file-manager.ps1',
        'doublecmd.zdli', 'doublecmd.help', 'pinyin.tbl',
        'settings\doublecmd.inf', '7z.dll', 'unrar.dll', 'winpty-agent.exe',
        'plugins\wcx\base64\base64.wcx', 'plugins\wcx\rpm\rpm.wcx',
        'plugins\wcx\sevenzip\sevenzip.wcx', 'plugins\wcx\unrar\unrar.wcx',
        'plugins\wcx\zip\zip.wcx', 'plugins\wdx\rpm_wdx\rpm_wdx.wdx',
        'plugins\wdx\deb_wdx\deb_wdx.wdx', 'plugins\wdx\audioinfo\audioinfo.wdx',
        'plugins\wfx\ftp\ftp.wfx', 'plugins\wlx\richview\richview.wlx',
        'plugins\wlx\preview\preview.wlx', 'plugins\wlx\wmp\wmp.wlx')
    foreach ($relativeFile in $requiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $packageRoot $relativeFile) -PathType Leaf)) {
            throw "Portable package is missing $relativeFile. See $logDir"
        }
    }

    $manifest = [ordered]@{
        product = 'Fantaz File Explorer'
        version = $version
        target = 'x86_64-win64'
        buildMode = 'DarkWin'
        builtAt = (Get-Date).ToString('o')
        workspaceCommit = (git rev-parse HEAD)
        workingTreeDirty = (@(git status --porcelain).Count -gt 0)
        reusedBuildProducts = [bool]$SkipBuild
        executableSha256 = (Get-FileHash -LiteralPath (Join-Path $packageRoot 'doublecmd.exe') -Algorithm SHA256).Hash
        sourceCommit = (git log -1 --format=%H -- src components plugins sdk)
        shallowHistory = ((git rev-parse --is-shallow-repository) -eq 'true')
        lazarus = ((& $lazbuild --version) | Out-String).Trim()
        freePascal = ((& $compiler -iV) | Out-String).Trim()
        runtimeArchiveSha256 = (Get-FileHash -LiteralPath $runtimeArchive -Algorithm SHA256).Hash
    }
    $manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $packageRoot 'BUILD-INFO.json') -Encoding UTF8
    $archive = "$stageRoot.zip"
    Push-Location -LiteralPath $stageRoot
    try {
        Invoke-BuildTool -Label 'archive-portable' -Program $SevenZip -Arguments @('a', '-tzip', '-mx=7', $archive, 'doublecmd')
    } finally { Pop-Location }
    Invoke-BuildTool -Label 'verify-archive' -Program $SevenZip -Arguments @('t', $archive)
    $archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    "$archiveHash  $([IO.Path]::GetFileName($archive))" | Set-Content -LiteralPath "$archive.sha256" -Encoding ASCII
    Write-Host "Portable executable: $(Join-Path $packageRoot 'doublecmd.exe')"
    Write-Host "Portable ZIP: $archive"
    Write-Host "SHA256: $archiveHash"
} finally {
    Pop-Location
    $env:PATH = $oldPath
}
