# Contributing to Fantaz File Explorer

We welcome fixes, feature proposals, translations, documentation, and reproducible bug reports. The maintained target is Windows 11 x64. Send Fantaz issues and pull requests to **slfanta/fantaz-file-explorer**.

## Start with an issue or a small change

Search [existing issues](https://github.com/slfanta/fantaz-file-explorer/issues) for the same behavior. If you can reproduce a reported bug, add your steps and build details there. Otherwise, [open a bug report or feature request](https://github.com/slfanta/fantaz-file-explorer/issues/new/choose).

Small fixes and documentation edits can go straight to a pull request. For a larger change, describe the workflow and proposed behavior in an issue first so others can help refine it. Remove personal paths, credentials, and unrelated files from examples and screenshots.

## Build a portable copy

Fork the repository, clone your fork and branch from `work/windows-x64`. In PowerShell, replace `YOUR-USERNAME` with your GitHub username.

```powershell
git clone --branch work/windows-x64 https://github.com/YOUR-USERNAME/fantaz-file-explorer.git
Set-Location fantaz-file-explorer
git switch -c fix-bookmark-focus
```

Use a 64-bit Lazarus installation with Free Pascal 3.2.2. The project has been built with Lazarus 4.8. Place the toolchain in `.tools\lazarus` if you plan to run the UI tests. Install 7-Zip and put a MinGW-w64 C++17 compiler (`g++.exe`) on your PATH for the native shell helper. The first build uses `curl.exe` to download the Windows runtime archive.

From the repository root, run the portable build. It looks for Lazarus in `.tools\lazarus` and 7-Zip in `C:\Program Files\7-Zip` by default.

```powershell
powershell.exe -NoProfile -File .\tools\build-portable.ps1
```

For other locations, pass `-LazarusDir` and `-SevenZip` to the build script. The build prints the portable executable and ZIP paths under `dist`. Start the printed `doublecmd.exe` with a disposable set of files. Leave default folder associations and startup options unchanged while testing. The [setup notes](PROJECT_SETUP.md) also describe the maintainer's local checkout and optional system integration.

## Test your change

Use the [codebase guide](CODEBASE_GUIDE.md) to find the existing implementation and the closest regression test. Reuse shared controls and keep slow file or shell operations off the UI thread.

For example, to test sorting or preview layout, use the directory containing the newly built executable. This runner expects Lazarus under `.tools\lazarus`. Replace the example directory with your actual build path.

```powershell
powershell.exe -NoProfile -File .\tools\test-sort-preview.ps1 -PortableDirectory 'dist\YOUR-BUILD\doublecmd'
```

For UI changes, include the steps you tried, the result, and a screenshot if helpful. For documentation changes, check the links and examples. Mention any checks you could not run.

## Submit a pull request

1. Review the relevant source, tests, and documentation with `git diff` and run `git diff --check`. Leave out generated builds, settings, caches, and local toolchains.
2. Commit the change on your branch and push it to your fork.
3. Open a pull request against **`slfanta/fantaz-file-explorer` → `work/windows-x64`**. Describe the problem, what changed, and how you tested it. Link any related issue.

Maintainers handle checkpoint tags and release packaging. Preserve Double Commander attribution, the [license](LICENSE.md), and third-party notices. Only submit material you have the right to contribute.
