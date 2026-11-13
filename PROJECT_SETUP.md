# Double Commander workspace

## Source and platform

- Official source: https://github.com/doublecmd/doublecmd.git (`origin`).
- Imported branch: `master`, the upstream development branch.
- Imported commit: `655c6b818138dc8350c879c4f59d95059671014f`.
- Baseline checkpoint: `checkpoint/0000-upstream`.
- Local working branch: `work/windows-x64`.
- Workspace setup checkpoint: `checkpoint/0001-workspace-setup`.
- Target system: Windows 11 Pro, 64-bit, AMD64/x86_64.
- Native build target: `x86_64-win64`, with the Lazarus `win32` widgetset
  (this widgetset name also applies to 64-bit Windows).

The official repository shares its source across platforms; a separate Windows
source repository is unnecessary. This checkout follows the development branch,
not a release tag. The latest published release at setup on 2026-11-13 was
`v1.2.11` (Double Commander 1.2.11 gamma).

The clone contains the complete current source tree and starts at one upstream
commit. Older upstream history and release tags were omitted because the full
history transfer was unusually slow. Local commits and checkpoints work normally.
To fetch older history and upstream tags when needed:

```powershell
git fetch --unshallow --tags origin
```

HTTP/1.1 is configured only for this repository because the initial Git transfer
stalled. No global Git settings were changed.

## Building on Windows x64

The upstream Windows build uses Lazarus and Free Pascal. At setup,
`lazbuild`, `lazarus`, and `fpc` were not found on PATH, so compilation was not run.
Install a Windows x64 Lazarus toolchain with its matching Free Pascal compiler
before building. Upstream CI uses stable Lazarus; also consult the development
documentation linked from `README.md` for current requirements.

With the toolchain installed, set `LAZARUS_HOME` to its actual installation
directory and run the upstream build script from the repository root:

```powershell
$env:LAZARUS_HOME = 'C:\lazarus' # Replace with the actual installation directory.
$env:CPU_TARGET = 'x86_64'
$env:OS_TARGET = 'win64'
$env:LCL_PLATFORM = 'win32'
.\build.bat release
```

The `release` mode builds the components, plugins, and application. See
`build.bat` for other modes. Fetch full history before using packaging scripts
that calculate version information from Git history.

## Revision checkpoints

Follow `AGENTS.md`: each completed revision gets a new descriptive commit and a
new increasing `checkpoint/NNNN-short-description` tag. To inspect checkpoints:

```powershell
git log --oneline --decorate
git tag --list 'checkpoint/*' --sort=refname
```

Checkpoint commits are local. The upstream source files were imported unchanged;
the initial workspace revision adds only `AGENTS.md` and this setup note.
