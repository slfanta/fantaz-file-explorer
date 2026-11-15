[CmdletBinding()]
param(
    [string]$PortableDirectory = '',
    [string]$BuildProducts = '',
    [string]$InnoCompiler = '',
    [string]$SevenZip = 'C:\Program Files\7-Zip\7z.exe'
)
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $InnoCompiler) { $InnoCompiler = Join-Path $repoRoot '.tools\inno-setup\ISCC.exe' }
if (-not (Test-Path -LiteralPath $InnoCompiler)) { throw 'Specify an Inno Setup 7 compiler with -InnoCompiler.' }
$logRoot = Join-Path $repoRoot ('build-logs\redistributables-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $logRoot -Force > $null
Push-Location -LiteralPath $repoRoot
try {
    if (@(git status --porcelain).Count) { throw 'Commit the revision before creating redistributables.' }
    if (-not $PortableDirectory) {
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            (Join-Path $PSScriptRoot 'build-portable.ps1'))
        if ($BuildProducts) { $arguments += @('-SkipBuild', '-BuildProducts', $BuildProducts) }
        & powershell.exe @arguments > (Join-Path $logRoot 'portable.log') 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Portable build failed: $logRoot\portable.log" }
        $line = Get-Content (Join-Path $logRoot 'portable.log') | Where-Object { $_ -like 'Portable executable: *' } | Select-Object -Last 1
        if (-not $line) { throw 'Portable builder did not report an executable.' }
        $PortableDirectory = Split-Path -Parent $line.Substring('Portable executable: '.Length)
    }
    $PortableDirectory = (Resolve-Path -LiteralPath $PortableDirectory).Path
    $manifest = Get-Content -LiteralPath (Join-Path $PortableDirectory 'BUILD-INFO.json') -Raw | ConvertFrom-Json
    $commit = (git rev-parse HEAD).Trim()
    if ($manifest.workingTreeDirty -or $manifest.workspaceCommit -ne $commit -or
        (Get-FileHash -LiteralPath (Join-Path $PortableDirectory 'doublecmd.exe')).Hash -ne $manifest.executableSha256) {
        throw 'Portable payload must match the clean current checkpoint.'
    }
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PortableDirectory 'settings') -Recurse -File) {
        if ($file.Name -notin @('doublecmd.inf', 'media-collection.ini')) {
            throw "Personal settings must not enter a redistributable: $($file.Name)"
        }
    }
    foreach ($forbidden in @('cache', '.update')) {
        if (Test-Path -LiteralPath (Join-Path $PortableDirectory $forbidden)) { throw "Payload contains local $forbidden data." }
    }
    $revision = (git rev-list --count HEAD).Trim()
    $version = $manifest.version
    $release = "$version-r$revision"
    $name = "Fantaz-File-Explorer-$release-win64"
    $output = Join-Path $repoRoot "dist\redistributables\$release"
    if (Test-Path -LiteralPath $output) { throw "Release output already exists: $output" }
    New-Item -ItemType Directory -Path $output > $null
    $portableZip = Join-Path $output "$name-portable.zip"
    $stageRoot = Split-Path -Parent $PortableDirectory
    Push-Location -LiteralPath $stageRoot
    try {
        & $SevenZip a -tzip -mx=7 $portableZip (Split-Path -Leaf $PortableDirectory) > (Join-Path $logRoot 'portable-archive.log')
        if ($LASTEXITCODE -ne 0) { throw 'Portable redistribution archive failed.' }
    } finally { Pop-Location }
    & $SevenZip t $portableZip > (Join-Path $logRoot 'portable-verify.log')
    if ($LASTEXITCODE -ne 0) { throw 'Portable redistribution archive verification failed.' }

    $setupName = "$name-setup"
    $compilerArguments = @('--quiet', ('--output-dir=' + $output),
        ('--define=PackageDir=' + $PortableDirectory), ('--define=ReleaseVersion=' + $release),
        ('--define=FileVersion=' + $version + '.' + $revision), ('--define=OutputName=' + $setupName),
        (Join-Path $repoRoot 'install\windows\fantaz.iss'))
    & $InnoCompiler @compilerArguments > (Join-Path $logRoot 'installer-build.log') 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Installer compilation failed: $logRoot\installer-build.log" }
    $setup = Join-Path $output ($setupName + '.exe')
    if (-not (Test-Path -LiteralPath $setup)) { throw 'Installer output is missing.' }
    $source = Join-Path $output "Fantaz-File-Explorer-$release-source.zip"
    git archive --format=zip --prefix=fantaz-file-explorer-source/ ('--output=' + $source) HEAD
    if ($LASTEXITCODE -ne 0) { throw 'Matching source archive failed.' }
    & $SevenZip t $source > (Join-Path $logRoot 'source-verify.log')
    if ($LASTEXITCODE -ne 0) { throw 'Source archive verification failed.' }
    Copy-Item -LiteralPath (Join-Path $repoRoot 'install\README-REDISTRIBUTION.txt') -Destination (Join-Path $output 'README.txt')
    $compilerVersion = ((& $InnoCompiler --version) | Out-String).Trim()
    $artifacts = foreach ($path in @($portableZip, $setup, $source)) {
        [ordered]@{file=[IO.Path]::GetFileName($path); bytes=(Get-Item -LiteralPath $path).Length;
            sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
    }
    [ordered]@{product='Fantaz File Explorer';release=$release;target='Windows x64';
        commit=$commit;checkpoint=(git describe --tags --exact-match);builtAt=(Get-Date).ToString('o');
        installerCompiler=$compilerVersion;installerCompilerSha256=(Get-FileHash -LiteralPath $InnoCompiler).Hash;
        codeSigned=$false;payloadExecutableSha256=$manifest.executableSha256;artifacts=@($artifacts)} |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $output 'RELEASE-INFO.json') -Encoding UTF8
    $artifacts | ForEach-Object { $_.sha256 + '  ' + $_.file } |
        Set-Content -LiteralPath (Join-Path $output 'SHA256SUMS.txt') -Encoding ASCII
    Write-Output "Redistributables: $output"
    Write-Output "Portable: $portableZip"
    Write-Output "Installer: $setup"
    Write-Output "Source: $source"
} finally { Pop-Location }
