Fantaz File Explorer - Windows x64 development build

Portable:
Extract the ZIP to a writable folder and run doublecmd.exe. Keep the files and
subfolders together, including fantaz-shell.exe. Settings stay in settings\.
Do not run directly inside the ZIP. No installation or administrator account
is required, and launching the portable copy does not register Windows startup.

Installer:
Run the setup EXE. It installs for your Windows account, creates a Start menu
shortcut and includes an uninstaller. Desktop and Windows startup shortcuts are
optional. Windows startup opens quietly in the tray. The internal installation
folder/executable names remain compatible with the upstream codebase.

Close hides the window to the tray, keeping the process ready. Tray click opens
it again. Choose Quit Fantaz File Explorer to exit fully before updating,
moving or uninstalling. Behavior options control standby and Windows startup.
The uninstaller retains your settings and saved bookmarks. It removes startup
and Explorer-replacement registrations only when they point to this copy.

Windows Explorer replacement is available under Configuration -> Options.
Installation alone does not change your folder manager. This PC, Media
collection, bookmarks, preview and automatic folder views are included.

This is a development build based on the Double Commander codebase. Upstream
copyright, GPL license and third-party notices are in doc\ and the license
files. The matching source ZIP and build instructions accompany this release.
BUILD-INFO.json identifies the exact application build; RELEASE-INFO.json and
SHA256SUMS.txt identify and verify the delivered redistributables.

The executable and installer are not code-signed.
