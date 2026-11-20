[CmdletBinding()]
param([string]$OutputDirectory = '', [string]$Compiler = '')
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repoRoot '.tools\shell-bridge' }
if (-not $Compiler) {
    $found = Get-Command g++.exe -ErrorAction SilentlyContinue
    if ($found) { $Compiler = $found.Source }
    else { $Compiler = 'C:\tools\winlibs\gcc-16.1.0-mingw-w64ucrt-14.0.0-r2\mingw64\bin\g++.exe' }
}
if (-not (Test-Path -LiteralPath $Compiler)) { throw 'A MinGW-w64 C++ compiler is required for the native shell bridge.' }
New-Item -ItemType Directory -Path $OutputDirectory -Force > $null
$source = Join-Path $repoRoot 'src\platform\win\shellbridge'
$output = Join-Path $OutputDirectory 'fantaz-shell.exe'
& $Compiler -std=c++17 -O2 -Wall -Wextra -Wno-unused-parameter -DUNICODE -D_UNICODE `
    -municode -mwindows -static -static-libgcc -static-libstdc++ -s `
    (Join-Path $source 'main.cpp') (Join-Path $source 'OpenInFolder.cpp') `
    (Join-Path $source 'FolderMenu.cpp') `
    (Join-Path $source 'DiskImage.cpp') `
    -o $output -lole32 -loleaut32 -lshell32 -lshlwapi -luuid -lgdi32 -luxtheme -ladvapi32
if ($LASTEXITCODE -ne 0) { throw 'Native shell bridge compilation failed.' }
Write-Output "Native shell bridge: $output"
