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

The upstream Windows build uses Lazarus and Free Pascal. Initially these tools
were not found on PATH. A local Lazarus 4.8 / Free Pascal 3.2.2 Win64 toolchain
has since been extracted to `.tools/lazarus`, and the portable application has
been compiled successfully. The toolchain and its configuration stay in ignored
workspace directories. Upstream CI uses stable Lazarus; consult the development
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

## Portable Windows x64 build

Upstream `install/create_packages.bat` supports Inno Setup EXE installers,
WiX MSI installers, and a portable ZIP. Its portable package includes the empty
`settings/doublecmd.inf` marker, which keeps configuration beside the application.

Run the portable build without the installer compilers:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\build-portable.ps1
```

The execution-policy option applies only to this PowerShell process. The script
uses the local toolchain by default; an existing matching installation can be
selected with `-LazarusDir C:\lazarus`. It requires 7-Zip at
`C:\Program Files\7-Zip\7z.exe`, or an explicit `-SevenZip` path.

The script compiles the upstream component and plugin lists, builds the
application in the upstream `DarkWin` mode, extracts debug line information,
and stages files using `install/windows/install.bat`. Runtime libraries come
from the same `doublecmd/external` archive used by upstream Windows CI.

Outputs are under `dist/`:

- `doublecmd-1.3.0-<timestamp>.x86_64-win64-portable.zip`: portable distribution.
- The matching directory contains `doublecmd/doublecmd.exe`, ready to run.
- The ZIP's `.sha256` companion records the archive checksum.
- `doublecmd/BUILD-INFO.json` records the source commit, workspace commit,
  toolchain versions, shallow-history state, and runtime archive checksum.

Each build has logs under `build-logs/portable-<timestamp>/`. Tool downloads,
compiler configuration, and smoke-test extraction live under `.tools/`.
These directories and generated distributions are excluded from Git.

This is a development build of upstream `master` (1.3.0), not the published
1.2.11 release. Because the upstream checkout is shallow, the revision number
displayed by the application is the local Git commit count.

Validation performed: the application and plugins compiled without errors;
7-Zip verified the ZIP; all 23 packaged native executables, DLLs, and plugins
were confirmed as x64 PE images. A copy extracted from the ZIP opened both
file panels, closed normally, and wrote configuration to its own
`settings/doublecmd.xml`. Upstream compiler warnings remain; no upstream
application source changes were needed. Full application feature testing was
not performed.

The local toolchain was extracted with innoextract 1.9 from the official
`lazarus-4.8-fpc-3.2.2-win64.exe` installer on SourceForge. The installer SHA256 is
`ED25EE171D55E23CF14E0633159FDD2325EFBA56E186F8AB817AD3BF97D267D7`.
The build script generates the extracted compiler's missing `fpc.cfg` and a
workspace-specific Lazarus configuration automatically.

## Default folder opener on this computer

The verified portable build has been deployed to the stable per-user location
`%LOCALAPPDATA%\Programs\DoubleCommander`. A Start menu shortcut is also available.
The application remains portable and stores settings in its own `settings` folder.

`tools/set-default-file-manager.ps1` configures the current user's folder and
drive associations and the Windows Win+E launch class. Both the default folder
verb and explicit `open` requests point to Double Commander; requested folders
open in new tabs. The integration adds an **Open in File Explorer** context-menu
entry. Windows still provides the desktop, taskbar, virtual system folders, and
applications' standard file open/save dialogs.

```powershell
# Inspect the integration.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\set-default-file-manager.ps1 -Action Status

# Reapply it, using the already-deployed portable application.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\set-default-file-manager.ps1 -Action Enable

# Restore the original per-user associations.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\set-default-file-manager.ps1 -Action Restore
```

For future portable updates, run `Enable` with `-PortableSource` pointing to the
new package's `doublecmd` directory. Existing deployed settings and cache are
preserved. No background hotkey program or logon script is required.

Original registry values, their types, and originally absent keys are recorded
once in `%LOCALAPPDATA%\DoubleCommanderIntegration\associations-before.json`.
The Restore action restores those values and removes only empty registry keys
created by this integration. It retains the application and backups, and removes
the Start menu shortcut created by this script. A copy of the script is stored
in that backup directory so rollback is available independently of the repository.

Directory Opus previously owned the folder associations. Its original registry
commands and a copy of its preferences were backed up before this change. If
Directory Opus subsequently reclaims folders or Win+E, turn off its Explorer
Replacement option and select **Open File Explorer as normal** on its Win+E
preferences page, then reapply this integration. Association rollback restores
the original registry commands; it does not change Directory Opus preferences.

Validation: all 23 configured per-user registry values match the expected
commands, the deployed EXE hash matches the verified portable build, the Start
menu shortcut exists, and Windows' desktop shell remains `explorer.exe`.
Desktop automation was stopped by the user, so folder double-clicks, the physical
Win+E shortcut, and persistence across sign-in have not been verified.

## Revision checkpoints

### Compact details and Explorer-style selection

`Show > Small detailed view` selects a compact, DPI-scaled directory layout:
9-point regular Segoe UI on Windows, 16-pixel icons and approximately 20-pixel
rows at 100% scaling. Its columns are Name (including extensions), Date modified,
Type and Size. Column widths are independent: dragging the right divider keeps
the column's left edge fixed. The name column does not stretch to compensate.

Shift+wheel down reaches the compact 9-point size; Shift+wheel up enlarges the
font, icons, rows and columns together. From Brief or Thumbnails, Shift+wheel
enters the detailed layout. Ctrl+wheel also resizes an already compact view.
The preset is the default for newly created panels; saved tabs retain their
own view and compact font size. The installed settings were backed up under
`.tools/installed-backups/` and existing tab paths/history were preserved while
their views were switched to Small detailed.

All file grids support box selection from blank space. A plain drag replaces
selection, Shift adds, Ctrl toggles, Escape restores the starting selection,
and dragging to an edge scrolls. Selected files use the same blue fill as a
single selected file; the independent keyboard caret does not add another blue
operation target. A plain click replaces the selected set, Ctrl-click toggles,
and Shift-click selects the anchored range. Dragging a selected group preserves
it for file operations; releasing a plain click on that group selects just the
clicked item. Explicitly clearing selection leaves no implicit operation target.

Validation: a Windows x64 release compile and portable ZIP integrity check
passed. The compact layout was visually compared and its divider behavior was
confirmed by the user. The shared box selector marked multiple items in the
detailed fixture. Desktop automation was stopped by the user before final
visual checks of the blue selection update and the Brief/Thumbnails variants;
those changes share the compiled grid implementation. Upstream compiler warnings
remain. No other project's files were changed for this revision.

### Folder bookmarks

The **Bookmarks** main menu sits next to Favorites. **Show bookmarks pane**
toggles a resizable pane to the left of the directory tree and the two file
panels. Folder rows use the same regular 9-point text, small icons and compact
spacing as Small detailed, with no information columns or file-selection marks.

Right-click a local folder in either file pane and choose **Add to bookmarks**.
The menu also adds selected folders; with no selected items it adds the current
folder. Duplicates are ignored. Adding a bookmark makes the pane visible.
Single-click a bookmark to open it in the fixed **left** file pane, the normal
default pane, regardless of which pane was most recently used. Right-click a
bookmark for **Remove from bookmarks**; this removes the saved link only.
Drag a row between other rows to change its order. An insertion line marks the
drop position. Unavailable folders remain bookmarked and show an explanatory
message when opened.

Folders, manual order, pane visibility and width persist in
`settings/bookmarks.json` for the portable installation. The document includes
an entry kind for future extension to files; the current module only accepts
folders. Writes retain a `.previous` document, and an interrupted publication
can load that prior document. Malformed/unsupported documents are preserved
and are never silently overwritten by adding a bookmark.

`tests/folderbookmarks_test.lpr` checks persistence, duplicate normalization,
insertion-order moves, Unicode paths, removal without deleting folders,
unavailable paths, interrupted-save recovery and malformed-data preservation.
Compile it with FPC using `src` and the Lazarus LazUtils compiled units on the
unit path, and pass a new isolated fixture directory to the test executable.
Tests and the Windows x64 portable build passed. Final interactive bookmark
checks remain unverified because desktop automation was stopped by the user.

`tools/update-portable.ps1` applies a built portable directory to the stable
installation, preserving settings, cache and bookmarks. `-WaitForExit` waits
for the installed process to exit, without closing it. The update keeps a backup
and records its status under the installed application's `.update` directory.

### Responsive folder context menus on Windows

The frozen installed process was inspected with GDB. Its main thread was blocked
inside Baidu Netdisk's `YunShellExtV164.dll` during native shell-menu construction,
with other threads waiting for the loader/COM. The block happened before Windows
could display the menu.

Windows file-pane selections containing local folders now use Double Commander's
own popup menu. It includes Open, Open Folder in a New Tab, Add to bookmarks,
clipboard actions, Copy, Move, Rename, Delete and Show File Properties. Opening
this menu does not bind a Windows shell context menu or load its extensions.
Third-party shell-extension commands are consequently absent from folder menus.
File-only and background menus keep their existing behavior. Explicitly opening
Properties still requests the native Windows property dialog.

Validation: a full Windows x64 DarkWin rebuild passed. In an isolated test
configuration, folder right-click menus opened successfully in both file panes;
Add to bookmarks saved the clicked folder, and Open navigated the correct pane.
The process remained responsive and did not load `YunShellExtV164.dll`. The test
instance exited normally. No other project's files or shell-handler registrations
were changed. Upstream compiler warnings remain.

### Bookmark feedback and Fantaz Bookmarks files

The bookmark matching the exact folder open in the left pane has the file-pane
theme's solid blue highlight. Hover uses the same blue blended with the panel
background, and clears when the pointer leaves. Normal navigation and switching
left-pane tabs update the current-folder marker; right-pane navigation does not
change its destination. Bookmarks remain navigation links rather than an
independent set of file-operation selections.

The regular-weight Bookmarks header includes a bookmark icon and uses the main
menu bar's height, with icon and text centered. Its operations row
uses the same `TKASToolBar`, theme icons, button size and icon size as the main
toolbar. Export and Import are icon buttons with tooltips. Export saves an ordered
UTF-8 JSON document as **Fantaz Bookmarks (`*.fbm`)**. Search for `*.fbm` to find
these saved lists. Import validates the format/version and every path before
appending new folders in export order; existing order and pane preferences are
retained, duplicates are skipped, and unavailable paths remain bookmarked.
Malformed or unsupported imports leave the existing saved list unchanged.

Right-click empty space in the bookmark pane for **Refresh bookmarks** to reread
the saved list. A failed refresh keeps the displayed list and reports the error;
refreshing after the file is repaired recovers normally. Folder-row right-clicks
continue to offer Remove from bookmarks.

Validation: the extended storage tests cover normalized current-folder matching,
export/import, Unicode and unavailable paths, ordered merging, duplicate imports,
invalid-import preservation, external-file refresh and recovery. The Windows x64
DarkWin build passes with upstream warnings. Visual checks confirmed the header,
current-folder and hover blue states, and updates after bookmark clicks and normal
folder navigation in an isolated test configuration.
The empty-space refresh menu was tested against an externally edited isolated
bookmark file and displayed the newly added folder while retaining the current
folder highlight.

### External launch activation and target selection

External launches maximize Double Commander and activate its window, including
requests sent to an already running or minimized instance. On Windows, the client
passes foreground permission to the process owning the matching IPC server before
sending its request. Manual launches without a path keep their saved window state.
No global foreground-lock settings or other applications are changed.

A single path opens in the fixed left pane unless a caller explicitly requests
the right pane. Folder paths open their contents, as requested. File paths open
their parent and replace selection with that exact file, using the normal blue
selection style. Selection waits for asynchronous directory loading and works
with `-T` new tabs as well as existing tabs. A path change cancels a pending target.
The bookmark marker follows the folder opened in the left pane.

Bookmark header height is matched to the main menu after parenting and DPI layout;
its icon is fitted and centered in that height. Toolbar glyphs are reloaded at the
current DPI after parenting so they match the main toolbar's rendered icon size.
Export/import use the main toolbar theme's file-transfer artwork, avoiding the
extra internal padding in the generic save/open artwork at 20 pixels. Runtime
inspection confirmed matching toolbar glyph sizes (20 pixels) and row heights
(30 pixels) on this system; the shortened header uses the 25-pixel menu metric.

Validation: Windows x64 DarkWin rebuild passed. An isolated cold client launch
with a spaced filename opened maximized and selected the file. A second client
request reused the existing instance and selected a differently cased file path.
A folder request restored a minimized instance maximized, opened its contents
in the left pane and updated the bookmark marker. Upstream compiler warnings remain.

### Opus shell integration cleanup

The user disabled Explorer Replacement and uninstalled Directory Opus. The main
Opus Shell Execute Hook (`{3CF9ECE0-1A9F-11d2-8C73-00C06C2005DE}`) was removed by
that uninstall. There were still 108 per-user COM registrations pointing to
`Directory Opus\dopuslib.dll`; `tools/cleanup-opus-shell-registrations.ps1` backed
them up and removed only those DLL registrations. Both registry views now report
zero matching per-user registrations. Double Commander's folder associations
remain correct. The running downloader was not stopped; a DLL already loaded
in that process remains until it exits.

The cleanup script supports Status, Cleanup and Restore. For rollback, pass the
directory containing its manifest and individual registry exports using
`-Action Restore -BackupDirectory <directory>`. Local backups are stored beneath
`%LOCALAPPDATA%\DoubleCommanderIntegration`. No downloader project files were
modified, and no Double Commander application rebuild was needed for this cleanup.

### Custom bookmark names

Right-click a bookmark and choose **Rename bookmark...** to give the saved link a
custom display name. The dialog starts with its current name. Only the label is
saved; the target path and the actual folder and its contents are unchanged.
The path remains available in the hover tooltip, and current-folder highlighting
continues to match the target path.

Names are saved as an optional `name` field in `bookmarks.json` and `.fbm` exports.
Existing unlabeled documents remain compatible and show the folder basename.
Reordering carries each label with its path. Import preserves labels on new
bookmarks and keeps local labels when duplicate paths are skipped. Blank and
multiline names are rejected, and failed writes preserve the previous label.

Validation: extended storage tests passed for two folders both named `shared`,
Unicode labels, unchanged paths and directory contents, reorder/remove/add,
restart, export/import and duplicate imports, old documents and failed writes.
The Windows x64 DarkWin build passed with upstream warnings. The user tested
the context menu and successfully named the two isolated bookmarks `shared_one`
and `shared_two`; their original target directories were verified unchanged.

Follow `AGENTS.md`: each completed revision gets a new descriptive commit and a
new increasing `checkpoint/NNNN-short-description` tag. To inspect checkpoints:

```powershell
git log --oneline --decorate
git tag --list 'checkpoint/*' --sort=refname
```

Checkpoint commits are local. The upstream source files were imported unchanged;
the initial workspace revision adds only `AGENTS.md` and this setup note.

### Independent preview, pane layout and This PC

Show now contains **Right file pane**, **Preview pane**, and **This PC**.
The right file pane and preview visibility persist independently. Hiding the right
pane activates the left; explicitly targeted right-pane launches reveal it.
Bookmarks always open in the fixed left pane.

Preview is independent of the existing Quick View callback. It debounces selection
by 180 ms, decodes bounded image/text data in workers, and releases playback when
hidden or changing selection. Windows Media Player COM is created only on Play;
compact theme toolbar buttons provide Play/Pause, with a seek bar and time label.
Video stills use the Windows thumbnail service at 320 px without starting playback.
A bounded six-thumbnail memory cache avoids repeated extraction. Image output is
limited to 1600 px and text to the first 256 KB, read-only, with UTF-8/UTF-16 support.
Media formats depend on installed Windows codecs; unsupported files show a message.

Sidebar splitters draw a guide while dragging and apply width once on release.
The layout reserves usable file-pane width, clamps divider movement and fits both
sidebars on window resize; minimum window width prevents sidebars overlapping the
file area. Windows dark forms delegate native sizing-frame cursor messages to
Windows so all four edges/corners display their usual resize cursors.

**This PC\** is a registered `TVirtualFileSource`, not an overlay. Normal tabs,
file-source history, path resolution, directory links and the standard column grid
are used. An optional root-parent path contract lets filesystem drive roots expose
This PC as their parent while archives/UNC roots retain their normal navigation.
This PC has no parent and exposes no destructive volume operations. Drive links
resolve to real roots, including when opened in new tabs. The old shell namespace
remains available for Windows/MTP devices. This PC is bookmarkable and supports
custom labels and Fantaz Bookmarks import/export.

Drive enumeration uses `GetLogicalDrives`; full 64-bit `GetDiskFreeSpaceExW` values
populate numeric, cloneable properties for Capacity, Free space and Used space.
Usage bars are painted by the file-source UI handler, using the grid-provided canvas
and column function. Queries run on the existing listing worker and skip network
and optical capacity probes to avoid waking media/contacting remote servers.
Unreadable capacities show Unavailable. Explorer-style precision is used.

Validation: Windows x64 DarkWin build passes (upstream warnings remain). The VFS
integration test verifies registration/persisted source class, drive-root parent
contract, drive count, link resolution, cloned property formatting, numeric capacity,
and total/free/used against Windows for all five drives. It also checks all eight
native dark-window edge/corner cursor messages. Run with
`powershell -NoProfile -ExecutionPolicy Bypass -File tools/test-thispc.ps1`.
Image scaling, source release, video thumbnails, audio/video play/pause/seek/resume,
text encoding/limits/binary rejection, narrow-width layout and bookmark storage tests
pass. UI inspection confirmed the normal This PC tab and drive-link navigation;
other windows/user input interrupted some visual checks, so full visual coverage
of every narrow layout and cursor hover is not claimed.

### Explicitly saved bookmark lists

The bookmark toolbar and Bookmarks menu now include **Save bookmarks**. Add,
remove, rename, drag reorder and import update an in-memory working list. The
header shows `Bookmarks *` while it differs from the last saved snapshot; Save
publishes it atomically and clears that marker. Starting again loads the latest
saved snapshot. Closing the app does not save pending list edits or prompt.
Pane visibility/width writes serialize only the saved snapshot, never pending
edits. Refresh reloads the saved list and discards pending edits. Export writes
the current list to a separate `.fbm` backup without saving the startup snapshot;
import creates pending changes that require Save to persist. Existing saved
bookmarks and `.fbm` documents remain compatible.

Validation: extended storage tests cover unsaved changes discarded at startup,
preference writes preserving the saved list, explicit persistence of labels/order,
refresh reset, import/export independence and failed-save retry with the prior
snapshot preserved. The Windows x64 DarkWin build passes.

Checkpoint note: `checkpoint/0013-preview-native-thispc` was accidentally created
before its commit and points to the preceding revision; it is preserved. Use
`checkpoint/0014-preview-native-thispc` for that implementation.

### This PC drive layout and parent navigation

This PC now requests one flexible grid column and a compact 42-pixel drive row
scaled to DPI. The source UI handler paints the drive icon, label, horizontal
usage bar, filesystem type and free/total text; low-space bars turn red. A single
cached drive glyph is reused. No drive I/O or polling occurs during painting.
The grid supplies its actual canvas to the source renderer; normal folder rows
are replaced in this source view. **Show > This PC view** opens/reapplies it.

The source requests fixed ascending order using DC's existing link-target column
function, giving C:, D:, E:, G:, H: independently of volume names or ordinary
folder sorting. Normal file-pane sorting is retained outside This PC. The virtual
source is saveable/loadable, and the previous ordinary view is stored with the tab
so leaving a restored This PC tab also restores the ordinary view.

Drive-root parent navigation now checks the explicit root-parent path before the
filesystem's legacy `fspNoneParent` flag. The real listing worker inserts the green
`..` item at C:\ and other drive roots; the topmost This PC directory has none.
The default shortcut schema is 73 and adds **Alt+Up** to the standard parent command.
`This PC` and `This PC\` are accepted, including as command-line destinations.

Validation: the integration test runs the actual listing worker at C:\ and This PC
to verify parent-row presence/absence, checks ascending drive-letter sorting with
reverse input, filesystem metadata, saved-source support and DPI row sizing, and
renders the actual source rows to `.tools/preview-tests/thispc-layout.bmp` for visual
inspection. The layout matches the requested bar/text structure. Native frame
cursor and full 64-bit drive checks pass. Desktop testing was stopped with Escape;
no further UI automation was used after that interruption.

### Fantaz File Explorer product name and icon

This maintained application is named **Fantaz File Explorer** for development and
shipment. `dcProductName` supplies the application/title-bar/About/splash name;
Windows version metadata, visible shell action/shortcut names and portable package
names use the same product identity. Upstream copyright, license and credits are
retained. Internal executable/unit names, configuration locations and existing
Windows integration identifiers stay compatible.

The app icon is a scalable trace of the supplied orange circle/white cursor artwork.
Only the circle is retained; its exterior is transparent and the cursor stays opaque
white. The screenshot grid is excluded. The SVG and 1024px transparent PNG master
are in `pixmaps/mainicon/cursor`; the embedded SVGZ, Windows ICO (16, 20, 24, 32, 40,
48, 64, 128 and 256px), root PNG and Windows tile artwork derive from it.

Validation: DarkWin builds successfully. Resource inspection of the compiled EXE
verifies its nine embedded ICO sizes, transparent exterior, opaque white cursor,
new SVG artwork and Fantaz File Explorer Windows version metadata. Light/dark
background previews were visually inspected.

Portable packages now use `fantaz-file-explorer-<version>-<timestamp>...` filenames.
`tools/build-portable.ps1 -SkipBuild -BuildProducts <directory>` can package an
already validated `doublecmd.exe` and matching `doublecmd.zdli` from a separate
build directory, so a running development copy does not block releasing a new
portable package. BUILD-INFO records the product and actual EXE SHA256.

### App-icon startup compatibility correction

The first branded build used PNG compression for every ICO entry. Windows could
read it, but Lazarus 4.8's TIcon loader only detects PNG for 256px ICO entries and
interprets smaller entries as DIB data. Startup/tray loading consequently raised
`Bitmap with unknown compression (268435456)`. Inspecting the Windows resources
with Pillow had not exercised this application-specific decoder.

`tools/build-app-icon.py` now builds all nine sizes as uncompressed 32-bit BGRA
DIBs with alpha and explicit AND masks, using the same transparent PNG master.
The orange artwork and opaque white cursor are preserved. Run it with Python and
Pillow when regenerating the Windows icon.

`tools/test-app-icon.ps1` exercises Lazarus TIcon.LoadFromFile and
TIcon.LoadFromResourceName against the source icon, a compiled MAINICON resource,
and optionally `-Executable <shipping-exe>`. Every size must decode, create a
native Windows icon handle, keep exterior alpha zero and retain the opaque white
cursor. Portable packaging now runs this check against the staged shipping EXE
before creating the ZIP, including when reusing existing build products.

Validation reproduced the exact reported exception with the previous icon and
previous shipping EXE; both fixed source/resource and shipping-EXE tests pass.
The DarkWin application rebuild passes with upstream warnings. Cold launches with
fresh and copied settings reach the normal Fantaz File Explorer main window,
remain responsive and create no exception log. The fresh-settings launch includes
the normal splash path. Desktop UI inspection could not run because the computer-
use helper's native pipe was unavailable; these startup checks used application
logs/process state and the real Lazarus icon decoder, without claiming visual QA.

### This PC navigation and divider performance

Profiling a complete application with 80 restored tabs identified two layout
costs. Entering a non-executable file source hid both auto-sized command-bar
children; leaving it showed them again. Collapsing/rebuilding this row spent
roughly 0.6?1.9 seconds on the UI thread in the measured runs. Drive listing and
capacity/volume queries took under a millisecond on the available drives.

The command bar now keeps its geometry and displays the virtual path while its
entry is disabled for sources that cannot execute commands. Related label/entry
changes are batched. File-pane resize also resized the native windows and grids
of every hidden tab. On Windows, inactive tab pages now retain their viewport;
the existing page visibility hook aligns a selected page to the notebook before
activation, including programmatic selection, cloning and removal. This uses the
existing file-view/notebook architecture and keeps the source-owned drive renderer.

The full-app regression measured This PC navigation around 47?93 ms, drive
navigation around 78?109 ms, and bookmark/preview divider updates around 46?78 ms
with 80 tabs. These are local measurements, not universal time guarantees. The
renderer already uses native canvas drawing and a cached glyph; no new background
refresh service or permanent view hierarchy was needed to remove the measured UI
blocking. Column-view clones now retain their column-function signature so cloned
source metadata is not cleared on the first update. Drive drawing also tolerates
metadata temporarily missing during a column change.

Run `tools/test-thispc-performance.ps1` with a portable directory and optionally
`-ReferenceSettings <settings-directory>`. It compiles the actual application with
a test runner, copies resources into `.tools`, creates an isolated 80-tab fixture,
and checks drive-root Up, both sidebar splitters, stable command-bar height,
inactive viewports, tab activation and clone/remove behavior. It rejects exception
logs, missing completion markers, blocked navigation and divider releases. The
application and original user settings are not modified by the test. The regular
This PC integration test covers rendering with missing metadata as well as drive
navigation contracts, ordering, 64-bit figures and native resize cursors.

### Bookmark This PC from context menus

Right-clicking the registered **This PC** entry in `vfs:\` adds the existing
**Add to bookmarks** command to the standard virtual-file menu. Right-clicking
empty space in This PC opens a compact menu with **Add to bookmarks** and the
existing Refresh action. The background target is explicitly `This PC\`, even
when a drive row is selected. Both use the existing bookmark storage/command,
duplicate prevention and explicit Save workflow.

Menu instances/items are created on demand and reused. VFS target resolution uses
the existing registered module address; it does not enumerate drives, query disk
space, load shell extensions or create a new file source. Other virtual entries
retain their original context menus without a stale This PC bookmark action.

Validation: the complete-app test checks both prepared menus and invokes their
actual handlers, verifies This PC is added without the selected drive, saved data
changes only after Save, both paths deduplicate, menu items do not accumulate and
unrelated VFS rows/backgrounds do not expose the action. The 80-tab navigation,
sidebar, activation and clone/remove regression also passes.

### Bookmark-pane Save context actions and menu sizing

Both bookmark-row and empty-space context menus start with **Save**. They call the
same SaveBookmarks handler as the toolbar and reflect its enabled/disabled state:
pending list changes can be saved, and a clean list has Save disabled. Refresh,
rename and remove retain their existing behavior.

Bookmark popup items now measure the actual system menu font at the parent window
DPI and reserve space for the native check/icon gutter and text margins. Popup
calls identify the clicked list as their component so Windows selects the correct
monitor/window DPI. Menus retain the project's standard native/dark drawing and
are measured only when needed; there is no background work.

Validation: the complete-app test checks Save is first in both menus, invokes each
Save handler against isolated folders and verifies only explicit Save changes the
startup list. Win32 MenuItemSize is checked against independent native text/font
measurements for every caption. The longest row caption receives enough width for
text plus margins. This PC menu-target, duplicate, 80-tab navigation, splitter and
tab-activation checks also pass. Desktop screenshot inspection remains unavailable
because the computer-use helper cannot connect; no visual pass is claimed.

### Grey disabled Save text in the dark menu theme

Bookmark Save was already disabled when the working list matched the saved
snapshot, but the dark theme's text callback painted disabled menu captions white.
It now uses the existing COLOR_GRAYTEXT palette entry for native disabled popup
and menu-bar states, matching cached theme handles at each monitor DPI. Pending
changes still draw enabled text normally; saving returns Save to grey. The
bookmark state/storage logic is unchanged.

Validation: a regression renders the actual Win32/Lazarus menu item and checks its
pixels for the unedited, pending and saved states in both bookmark context menus.
It failed before the fix because disabled Save was white, and passes afterward.
Rendered bitmap inspection confirms grey/white/grey. The complete-app Save,
This PC menu, navigation, sidebar and 80-tab activation checks pass as well.

### Windows File Explorer replacement in Options

**Configuration -> Options -> Windows File Explorer replacement** shows the
current folder manager and lets the user select Windows File Explorer or Fantaz
File Explorer. Changes require **Apply change**, or the Options dialog's
**Apply / OK**. Refresh reads the current Windows setting; leaving an unsaved
choice does not apply it. Failures keep Options open and retain the pending
choice for retry. The application path is copyable and the page wraps at narrow
widths using standard native Options controls.

The Windows-only backend uses the existing integration script's per-user
Directory/Drive verbs, explicit `open` commands, Win+E CLSID and `--client`
arguments. All writes are under HKCU\Software\Classes, so neither UAC nor an
administrator operation is necessary. There is no helper process, shell extension
load, polling service or startup registration. Windows receives an asynchronous
association-change notification after apply. Apps that explicitly launch
`explorer.exe` can still use Windows Explorer; the replacement covers registered
folder/drive opening and Win+E.

Selecting Windows removes these per-user overrides and empty integration keys,
allowing the native machine-wide Windows handlers to take over. It deliberately
does not replay the old PowerShell backup, which on this system still references
uninstalled Directory Opus. Other registry values are retained. Before applying,
the backend snapshots all affected values, including their types and raw data;
a failed write rolls back values already changed and reports any rollback error.

Validation: `tools/test-explorer-replacement.ps1` builds the actual application
with an isolated test runner. It writes only a dedicated test registry root and
separate test settings, and suppresses shell notifications. Checks cover quoted
folder and Win+E commands, persistent status, Windows restore, obsolete Opus
commands, unrelated-value preservation, a simulated permission failure with typed
rollback, Options registration, unchanged/cancelled choices, both Apply error
paths, keeping Options open on failure, retry, saved signatures, Refresh and
native control sizing/wrapping at two widths. Native apply reported 0 ms at the timer's resolution in the
local fixture. Rendered normal/narrow page bitmaps were inspected; direct desktop
interaction was unavailable. The user's live default associations were not
toggled for testing. The shipping portable also runs the existing app-icon test.

### Native external reveal keeps the requested file selected

Windows' `SHOpenFolderAndSelectItems` sends two separate pieces of information:
opening the parent directory through its registered command, then selecting the
child through a registered shell view. The previous plain executable command
received only the parent path. A captured VS Code invocation confirmed that the
filename was absent, so changing the file-pane focus alone could not fix it.

The folder/drive registration now launches `fantaz-shell.exe`, a small statically
linked native adapter shipped beside `doublecmd.exe`. It temporarily registers
an `IWebBrowserApp` / `IShellView` with `IShellWindows`, opens Fantaz immediately
using its existing `--client` IPC, and forwards the selected child as the full
file path through the same IPC without creating a second tab. The adapter exits
as soon as selection is delivered; an ordinary folder-open request expires its
registration after 10 seconds. It uses a native message wait and a single expiry
timer, with no permanent service, polling, Explorer injection or shell extension
loaded into other applications. A cold app is allowed to reach input-idle before
the follow-up selection is sent. Win+E still launches Fantaz directly.

The COM adapter is adapted from Files Community's MIT-licensed `OpenInFolder`
implementation, with its notice retained in source and the portable package.
Source: https://github.com/files-community/Files/tree/main/src/Files.App.Launcher
Build it with `tools/build-shell-bridge.ps1` and MinGW-w64 C++ (the local compiler
is GCC 16.1). Portable packaging builds and checks the helper as a required file.
Both the Options backend and integration script use the same new folder command.
Visible product text uses **Fantaz File Explorer**; Double Commander refers to the
upstream codebase, with existing executable names and integration IDs retained.

A second bug affected repeated requests: selecting from the old same-directory
list while an async reload was running consumed the selection request before
the replacement list arrived. Selection now waits for that worker to publish its
list, preserving the exact blue selection after loading and normal scrolling.

Validation: `tools/test-shell-reveal.ps1` builds the actual Fantaz application and
an isolated settings fixture with 241 files. It starts the real native bridge,
uses the Windows shell API with the same absolute child PIDL form as Electron,
and checks an EXE is selected (never executed), replaces the prior selection,
scrolls into view, uses the fixed left pane despite a previously active right
pane, and creates only one tab. It also checks ordinary folder contents and a
fresh full-file tab. The bridge's own `--self-test <fixture-directory>` exercises
the actual native shell view against `target.txt`. Both need desktop COM access;
sandbox-denied COM or registry access is not a valid test pass. The replacement
Options/rollback tests use a dedicated isolated registry root; defaults are not
toggled for tests. Selection and scroll position are verified against the real
file-view state; no desktop visual verification is claimed.

The installed updater migrates a complete legacy registration belonging to that
same installation after copying the helper. It leaves Windows defaults, other
file managers, custom registrations and already-upgraded settings untouched. A
portable copy can explicitly enable replacement through Options as before.

### Correct the installed shell-registration migration

The Upgrade block had accidentally been inserted inside the C# Add-Type here
string. PowerShell syntax checks passed, but Upgrade executed nothing and left
the old folder-only command registered. The native bridge tests had prestarted
it explicitly, so they did not catch this deployment failure. The block now
executes at the script top level, and shell change notification is asynchronous.

`tools/test-integration-script.ps1` verifies the action is executable at the top
level, compiles the actual C# notification definition and checks the unregistered
application guard emits its expected result. The real user's existing Fantaz
registration was migrated and all 23 values verified. A direct Windows
SHOpenFolderAndSelectItems call through the registered handler, without starting
the helper first, returned in 246 ms. The user confirmed the original external
Open in Explorer action now opens promptly and selects the intended file.

### Media collection view

**Show -> Media collection** selects a separate thumbnail view built on the
upstream thumbnail/grid/file model. It uses 16:9 poster boxes (300 logical pixels
wide by default), a dark #181818 background, centered regular 9-point Segoe UI
filenames, 18 pixels between image and caption, and 36 pixels between cards in
successive rows. All geometry follows display DPI. Images retain their aspect
ratio inside the landscape box; filenames are a single ellipsized line and hide
the extension by default. Folders and the parent entry retain normal navigation.

Ctrl+wheel up/down changes item width from 160 to 640 logical pixels in 32-pixel
steps. High-resolution wheel deltas accumulate correctly; ordinary wheel scrolls
and the existing Shift+wheel detailed-view gesture remain available. Selection
and its scroll position survive sizing. Blue selection, keyboard navigation,
file operations, context menus, drag/drop and box selection reuse the established
file-view behavior; the row/column gaps count as empty space for box selection.

`settings/media-collection.ini` is a readable style file with Layout, Font,
Colors and Cache sections. It is shipped in portable builds and generated with
safe defaults if missing from an existing settings directory. Choose the already
active Show preset again to reload edits. Sizes are logical pixels (font Size is
points), colors use #RRGGBB, and invalid dimensions are clamped. Each saved tab
stores the distinct `media-collection` type and its current zoom in tabs.xml.
The existing Small detailed default and ordinary thumbnail size preferences are
independent. This PC restores the media view through the existing source-view
backup/factory architecture.

The view uses native/static previews through the existing thumbnail manager and
its background workers. It requests only visible images plus the normal narrow
prefetch range, with an independent cache namespace and a fixed 640x360 decode
size. Zoom rescales these bitmaps rather than rereading media. Offscreen bitmap
memory is trimmed around a configurable 48 MiB budget; the current visible page
can exceed that budget for unusually large windows. Freed bitmap slots are reused
and publication happens on the GUI thread to keep trimming and painting safe.
There is no animation, media player, full-directory decoding or polling service.
The first version follows the reference layout; previews come from available
providers rather than building multi-frame contact sheets or decorative ratings.

Switching to this view during an asynchronous folder load now starts that path's
listing in the new view, rather than keeping the previous path's cloned list.

Validation: `tools/test-media-collection.ps1` compiles the real app and generates
200 benign landscape BMP fixtures in isolated settings/cache directories. It
checks the five-column layout at 125% DPI, 16:9 bounds, typography and spacing,
visible-only preview generation, native row-gap box selection, exact selection,
Ctrl+wheel/high-resolution deltas, zoom bounds, narrow panes, independent ordinary
thumbnail settings, cache pruning, clone/save/restore and live INI edits with
malformed-value fallback. A cached zoom up/down pair reported 0 ms at the timer's
resolution. The native grid renderer's generated landscape montage was inspected.
The existing complete-app regression also passes for This PC, bookmark menus,
explicit saves, both sidebars, 80-tab deferred layout and tab clone/activation.
Native dark-menu pixel checks require the normal desktop appearance context.

### Conditional view switching from Windows folder optimization

**Show -> Automatic view switching** is an opt-in check item in the view section.
When enabled, filesystem folders explicitly optimized for **Pictures** or
**Videos** use Media collection. General items, Documents, Music and unspecified
folders use the most recent manually selected view. A manually selected Media
collection view can itself be that fallback. Selecting a view manually wins for
the current folder; subsequent navigation resumes the rules. Disabling restores
the manual fallback for automatically adapted visible folders and stops probing.
The check state and manual view type, column set, compact font size and media
width are stored under AutoView in doublecmd.xml using the existing config save.

The code is split into `uFolderViewPolicy` (folder-template metadata and worker)
and `uAutomaticViewMode` (manual preference, per-tab requests, lifecycle and view
selection). Main-form hooks schedule checks after navigation/activation, and
explicit view commands record manual intent. Automatic choices never call those
commands. This PC and other file-source-owned layouts keep precedence and use
the existing source-view restore architecture independently of this policy.

The Windows reader checks the explicit `[ViewState] FolderType` in desktop.ini,
including UTF-16 files, with a 64 KiB input cap. It does not guess from media
counts, scan folder contents, run shell extensions, change Windows optimization
settings or write folder metadata. Unset, unreadable and unknown templates keep
the manual fallback. One worker reads metadata off the UI thread with a bounded
128-entry/two-second cache and bounded request/result buffers. Generation tokens
invalidate replies after navigation, manual choices, disabling or tab removal.
The native timer runs only while results or view work are pending; the worker
sleeps when idle. Shutdown signals the independent worker without waiting for
slow storage. Replacement is deferred while the existing file view is working,
so a thumbnail decoder cannot stall the UI during an automatic transition.

Validation: `tools/test-automatic-view.ps1` builds the actual application with
isolated template folders/settings. Checks cover ANSI/UTF-16 Pictures/Videos,
General/Document/Music/unset behavior, opt-in state, Show toggle, immediate manual
overrides, detailed font restoration, Brief and Media collection fallbacks,
both panes, rapid-navigation stale results, closing a pending tab, This PC,
background request/shutdown latency and real on-disk preference reload. An
external full-file request retains its exact selection across the automatic
view switch. Measured local folder transitions were approximately 30-170 ms.
Media collection layout/zoom/cache/persistence and the existing 80-tab This PC,
bookmark, menu, splitter and tab lifecycle regression also pass. Desktop
Properties verification was stopped by the user with Escape; no completed
visual/UI verification is claimed for that dialog. Tests do not modify other
projects or the user's existing folder-optimization settings.

### Resident tray process and quiet Windows startup

On Windows, closing the Fantaz window now hides it to the existing tray icon
and retains the process, loaded tabs, file views and caches. Opening Fantaz again
or sending an external folder/file request reuses that instance, brings its
window forward and preserves exact file selection. The tray's Open action and
single/double-click restore the same window. **Quit Fantaz File Explorer** in the
tray or main menu (also Alt+X) takes the normal full-save/confirmation/exit path.
File operations continue while hidden. Preview playback/decoding is stopped when
the main window hides and is not restarted by hidden selection updates.

Options -> Behavior contains **Keep Fantaz running in the tray when its window
is closed** and **Start Fantaz with Windows, quietly in the tray**. Resident mode
is the Windows default and implies reuse of an existing instance. Startup is a
per-user HKCU Run value named FantazFileExplorer; its command targets this copy's
executable and configuration with `--client --no-splash --start-in-tray`. It does
not require administrator rights or a service. Turning startup off removes only
this value. The user requested startup registration for the stable installed
copy; portable builds do not register themselves just by running.

Quiet startup creates the application/tray without showing its main window.
Duplicate quiet launches leave a running window/resident alone. `--quit` provides
an explicit client exit for updates/testing and does not start a GUI if none is
running. New flags are appended to the IPC record. Receivers accept the original
record and bound all reads; senders check a native IPC-window capability property
and keep the legacy payload for an older running build. This avoids overrunning
an older receiver during a staged update. Windows session queries bypass standby,
retain existing save prompts and do not leave a permanent quit flag if another
app cancels sign-out. The actual session-end hook still saves/exits normally.

The updater now says to Quit from the tray when waiting for the resident to exit.
Its optional `-StartInTray` starts the installed copy quietly after the verified
update. It preserves all settings and saved bookmarks.

Validation: `tools/test-tray-resident.ps1` builds the actual app with isolated
settings and a dedicated registry test key. It checks a real quiet command line,
no visible startup window, tray availability, duplicate startup, ordinary warm
launch via IPC, stable process/window/view identities across repeated close and
tray reopen, tray double-click behavior, original IPC payload compatibility,
exact file reveal/maximization, Behavior settings, per-user startup enable/remove
and unrelated-value preservation, session-query behavior and explicit --quit.
Warm client launch in the fixture took approximately 0.4-0.6 seconds, including
client initialization. Automatic folder templates/manual fallback, stale replies,
virtual sources and persistence regression tests also pass. No full Windows
sign-out/reboot is performed by the tests.

### Retain client requests received during initialization

The shipping resident smoke check exposed an initialization race: Windows input
idle can happen before Fantaz finishes building its views/command handler. IPC
now retains a bounded queue of early commands even if no handler exists yet,
and delivers them only after the startup path explicitly marks the app ready.
A separate native window property identifies that readiness for verification.
A regression starts a separate IPC server, sends a file request before assigning
its handler, then checks it is delivered exactly once after MarkReady. All
resident startup, legacy payload, close/reopen, file selection and Quit checks
pass with this lifecycle gate.

### Portable and installer redistributables

`tools/build-redistributables.ps1` produces a matched Windows x64 portable ZIP,
per-user setup EXE, exact Git source ZIP, checksums, release metadata and README
under `dist/redistributables/<version>-r<revision>`. It requires a clean checkpoint
and rejects portable payloads containing user settings, cache or updater state.
It uses a newly staged portable build by default; `-BuildProducts` can supply a
separately rebuilt EXE/ZDLI directory and `-PortableDirectory` can supply an
already clean payload matching HEAD. Both binary packages contain the same app,
plugins, runtime libraries, native selection bridge, styles and license notices.

The installer uses `install/windows/fantaz.iss`, with the visible product name
Fantaz File Explorer. It installs without elevation for the current user in the
compatible `%LOCALAPPDATA%/Programs/DoubleCommander` location, adds a Start menu
shortcut and an Apps/uninstall entry, and offers optional desktop/quiet Windows
startup tasks. It does not change the default folder manager during install.
User settings/styles/bookmarks are neither overwritten on upgrade nor removed
on uninstall. The installer detects its running executable and asks the user to
Quit from the tray before updating; it does not kill the resident process.

Uninstall runs `remove-owned-integration.ps1` before removing its payload. The
script removes startup/folder/drive/Win+E values only when the commands identify
this installation; unrelated registry values, another Fantaz copy and another
file manager are retained. Native Windows handlers take over after removal of
owned overrides; the obsolete Directory Opus backup is not replayed. Standard
Windows Explorer fallback context entries can remain because they point to
Windows rather than the removed program.

Inno Setup 7 is the installer build prerequisite. A portable compiler was
obtained from the official JRSoftware is-7_1_1 GitHub release:
`https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe`.
SHA256: `8A5A6711C3766A6E5FB74F280BA0E3551E719CE94538D901FDBD1F8F9920B3F0`.
The official digest and Authenticode signature were verified. Its
`/PORTABLE=1 /CURRENTUSER /VERYSILENT /NOICONS /DIR=<workspace>/.tools/inno-setup`
mode keeps it local; specify another compiler with `-InnoCompiler`. The generated
app/installer are unsigned development builds. GPL and third-party attribution
remain in the payload; the accompanying source ZIP includes the exact checkpoint
and build/packaging instructions rather than local tools, settings or credentials.

Validation: `test-installer-cleanup.ps1` uses an isolated registry root to check
owned cleanup and preservation of unrelated values/managers/copies.
`test-redistributables.ps1 -ReleaseDirectory <release-directory>` verifies all
artifact hashes, extracts the portable ZIP, confirms its clean settings, launches
both the extracted portable app and test-installed app in quiet tray mode, checks
warm restoration and explicit Quit, runs install/upgrade/uninstall, verifies
edited styles and bookmarks survive both upgrade and removal, and confirms the
user's startup/folder registration is unchanged. It also verifies setup refuses
to replace the running resident. The test installs only in a unique .tools fixture
and checks for an existing registered Fantaz installer before touching its own
uninstall key. Logs stay in .tools; release results are in VALIDATION.json.

### Explicit filename sorting and preview divider input

Folder background **Sort by** menus and the Show menu now offer **Sort by name
ascending** and **Sort by name descending**. These commands choose the named
direction directly; repeating one does not reverse it. They use the existing
file-view sorter, retain the selected items and show the current checked state.
The Windows native submenu is built separately from shell-extension verbs.

Windows Pictures/PhotoAlbum and Videos folder templates default to descending
filename order on entry, using the existing cached background metadata worker.
This sort default also applies when automatic view-mode switching is disabled;
it does not change the selected view mode in that case. Explicit sorting wins
for the current visit, including while metadata is pending. A subsequent folder
entry evaluates its default again. Column-header, reverse and command-based
sorting all register manual intent. Virtual sources retain their own layouts.

The preview divider uses a small TSplitter descendant with an eight-logical-pixel
hit area, a visible grip and blue hover feedback. Its input uses the coordinates
delivered with drag events and explicit mouse capture instead of re-querying the
native cursor position. Existing LCL sizing, bounds and resize callbacks remain
in use. Dragging moves only the resize indicator; file/media layout is updated
once on release, and the resulting width is saved in logical pixels.

Validation: `tools/test-sort-preview.ps1` compiles and exercises the actual app
with isolated settings. It checks native menu captions/action IDs/check marks,
repeated ascending/descending commands, displayed order and selection in both
details and media collection. It calls the divider mouse handlers to verify
capture, both directions, deferred layout, restored/toggled preview, one/two file
panes, media/details/brief views, narrow windows, bounds and on-disk width reload.
`tools/test-automatic-view.ps1` passes with descending Pictures/Videos defaults,
automatic view switching disabled, an explicit ascending override while metadata
is pending, and default reapplication on navigation, alongside its existing
manual fallback, stale reply, virtual source, tab lifecycle and persistence tests.

### Fixed media collection spacing

Media collection columns now retain thumbnail width plus the configured fixed
gap instead of dividing the viewport width among columns. The default horizontal
gap is 10 logical pixels; spare space stays after the final column. Narrow panes
still shrink a single card to fit. Default row/caption gaps are reduced from
36/18 to 28/14 pixels in both the loader and shipped readable style file.

Validation: `tools/test-media-collection.ps1` passes, including five viewport
widths from 1250 to 2000 logical pixels. It checks exact 10-pixel gaps, equal first
and last thumbnail sizes, an empty right gutter and no synchronous thumbnail
decoding on resize, alongside box selection, Ctrl+wheel zoom, narrow panes,
cache limits, style reload, cloning and tab persistence. The generated landscape
fixture avoids opening personal media.

### Windows folder menus with Fantaz additions

Local folder right-click now uses the Windows shell menu with only **Open Folder
in a New Tab** and **Add to bookmarks** inserted near the normal Open entry.
Both additions carry the transparent Fantaz application icon. Native entries,
including installed archive/application submenus, retain their shell objects,
owner-draw/submenu message handling and invocation. Open and inline Rename are
routed back to the originating Fantaz pane; other native commands execute in
the shell host, and clipboard commands flush their data before it exits.

`uFolderContextMenu.pas` captures the target list and monitors a short-lived
`fantaz-shell.exe --folder-menu` process through a timer. It never blocks the
GUI waiting for COM or a shell extension. Closed/navigated origin views cancel
or invalidate pending commands; delayed commands retain their exact target
despite focus/selection changes. Failure or a three-second construction timeout
offers the existing Fantaz action menu. A native operation/dialog can finish
independently after the popup has been dismissed.

Native testing reproduced the earlier Baidu `YunShellExt` DllMain deadlock. The
host uses Windows `SHCreateDefaultContextMenu` with temporary private copies of
Directory/Folder/AllFilesystemObjects class keys, omitting that handler in those
copies only. It uses `SHCopyKey` to copy command data without protected source
ACLs. Native applications such as 7-Zip and Bandizip remain in the menu. These
private HKCU/Software/FantazFileExplorer/MenuHosts/<pid> keys are cleaned by the
helper on exit and by Fantaz after a failed/stalled helper. Global Windows class,
handler and replacement registrations are untouched.

Validation: `tools/test-folder-context-menu.ps1` checks the actual Windows menu,
native archive submenus, two Fantaz entries and their transparent icon bitmaps,
exact Unicode request parsing and malformed input. A non-shipping helper stub
exercises cancellation, error, bounded stalls, continued GUI event processing,
navigation/tab-close invalidation and delayed target retention. Tests execute
real bookmark and new-tab commands after changing focus/selection and verify
that they act on the original right-pane folder, honoring the existing preference
for opening tabs in the foreground or background.

### One reusable divider across the application

The existing `TPaneSplitter` is now the shared pane divider throughout `src`.
Bookmarks, preview, the two file panes, tree/console/log, viewer, comparison,
multi-rename and all existing resizable Options frames use it. Its Lazarus
`TSplitter` base retains aligned/anchored sizing, constraints and rubber-band
behavior. The shared class owns drawing, eight-logical-pixel thickness,
DPI-scaled grip, blue hover, both input orientations, mouse capture, deferred
resizing, cancellation and optional percentage hints. The main form's duplicate
drag state machine and hint-window implementation are removed. Its callbacks
retain percentage layout/persistence, bounds, the percentage context menu and
50/50 double-click; sidebar callbacks retain saved widths.

`CODEBASE_GUIDE.md` maps this component and the existing view/model, workers,
bookmarks, preview, Windows integration, testing and packaging boundaries.
`AGENTS.md` now requires reading that guide and relevant project documentation,
tracing existing implementations and reusing shared components before revisions.
The guide must be maintained when responsibilities/components change.

Validation: `test-sort-preview.ps1` passes for identical divider widths/cursors,
bookmark/preview/main dragging, deferred layout, cancellation, both main-pane
orientations, 50/50 reset, width constraints and persistence. It opens Options
through its existing `ShowOptions` entry point and loads every migrated Options
frame plus viewer/comparison/multi-rename, checking all ten dialog dividers.
An initial test incorrectly called the Options constructor directly and bypassed
its required search-cache initialization; the fixture now uses the public
entry point, and the rerun completes without application exceptions.
`test-thispc-performance.ps1` also passes navigation, bookmarks, native menu
sizing and 80-tab deferred layout/lifecycle checks; measured sidebar release
times in that fixture were approximately 78-109 ms. Full Windows x64 DarkWin
compilation passes with existing upstream compiler warnings.

### Retain native menu dialogs after invocation

The folder-menu host now pumps its STA messages after native invocation while
extension-owned dialogs remain visible, with a brief settling interval for
posted window creation. A handler returning from InvokeCommand no longer causes
the host to immediately tear down a still-open native dialog. Fantaz has already
detached and stays responsive. The native test creates an offscreen owned window
that closes through a timer, verifies the message loop services it, and checks
the host returns only after it closes; menu/submenu and transparent icon checks
continue to exercise the shipping builder. Existing shell-reveal regression
also passes exact file selection/scrolling (about 719 ms in its fixture).

### Reduce work during native title-bar movement

`TfrmMain` previously queued a delayed callback for every move/size notification.
Each processed callback synchronized the invisible application owner form through
SetBounds, including every native drag step. The movement fixture observed 119
hidden-owner moves during 120 position updates, despite no pane size/paint work.
The Win32 main-window subclass now tracks native enter/exit-size-move boundaries
and defers that synchronization until release. The visible window remains under
normal Windows movement; live resize layout and DPI handling stay with LCL.
Other bounds changes use a single pending callback instead of queuing duplicates.
The subclass removes itself on native window destruction/recreation.

`tools/test-window-move.ps1` builds the real app with isolated settings and 80
drive-root tabs. It checks zero hidden-owner movement during dragging, one final
sync, no pure-move pane resizing/repainting, final saved position/dimensions,
live resize, maximize/restore and programmatic placement. It also drives the
actual Windows SC_MOVE modal loop with posted arrow/Return messages and a timer,
leaving the physical cursor untouched. An empty form provides a timing reference.
In the initial two-tab fixture, form-handler time for 120 position updates fell
from about 187 ms to 49-62 ms; total movement timing remained around 11-13 ms per
update, close to the empty form. These timings include Windows/compositor and
desktop scheduling and do not establish a guaranteed frame rate. The 80-tab
fixture passes the same movement and persistence invariants.

### About-page developer and company identity

The existing About memo now leads with Fantaz File Explorer, **Developer: Lee
Soon**, **Company: Firmacrest InfoSystems**, and a 2026 copyright notice for
their original Fantaz contributions. Its reserved-rights statement explicitly
allows rights granted by the applicable licenses. This Double Commander-derived
application retains GNU GPL v2-or-later licensing and the full existing upstream
developer, contributor and icon credits; the application is not relabeled as
closed-source commercial software. The existing homepage footer is labeled
**Upstream project** to distinguish it from Firmacrest's identity.

Before editing, the original Pascal/form resources and rendered memo text were
copied to `.tools/backups/about-before-r37/`, with SHA256 hashes and the r36 Git
revision in BACKUP-INFO.json. The original content is also preserved in checkpoint
0036. Validation compared the entire upstream memo section against that backup,
completed a full Windows x64 DarkWin build and opened the actual revised About
dialog in an isolated app instance. The developer/company, copyright, license,
credits and upstream footer were visually checked at the standard window size.

### Windows Mount for disk images with archive-program associations

The system's ISO/IMG defaults and UserChoice entries point to Bandizip, so its
native file menu does not inherit Windows.IsoFile's Mount entry. Fantaz now adds
the existing localized Mount command for ISO/IMG/VHD/VHDX when Windows registers
the corresponding native verb. An existing native Mount item is retained without
adding a duplicate; unsupported files, directories and mixed image/sidecar
selections do not receive it.

The file menu starts the existing native shell helper with the captured paths.
`DiskImage.cpp` invokes Windows' mount verb with an explicit Windows.IsoFile or
Windows.VhdFile class using SEE_MASK_INVOKEIDLIST. Shell thread/process references
and an STA message loop retain the helper while Windows completes its asynchronous
work. Fantaz's GUI stays responsive; Windows controls drive assignment, error
messages and any permission prompt. No extension/default association changes.

Validation: full Windows x64 DarkWin compilation and the existing sort/preview
runner pass, including all four extensions, case-insensitive matching, duplicate
prevention and exclusions for mixed selections/directories. The native test
generates a small ISO with IMAPI, mounts it through the actual helper, verifies
the assigned drive contains its expected TEST.TXT, checks associations remained
unchanged and dismounts the fixture. It does not mount the user's ISO or exercise
permission-dependent VHD/VHDX attachment.

### Bookmarks for files, drives and native shell devices

The existing bookmark model now stores explicit file, folder, drive, shell
folder/file and This PC kinds. Add to bookmarks is available on filesystem file
menus and on drive/device items in both the source-owned This PC view and the
native Windows `\\\This PC\` source. Target resolution uses the listing's existing
metadata and captures the original selection, independent of later pane/focus
changes. A file bookmark opens its parent in the fixed left pane and selects
that file without running it; folder, drive and device bookmarks navigate there.
The pane caches one icon per kind instead of asking Windows/devices per row.

Renaming, reordering, removal, current-item highlighting and explicit Save work
for every kind. Pending edits remain excluded from preference writes and startup
until Save is used. Import/export retains `.fbm` and includes kinds in version 2;
existing version 1 folder lists are accepted and drive roots upgraded in memory.
Older builds cannot read version 2 lists; the deployment updater backs up the
existing executable and settings before replacement. Missing files/disconnected
devices remain in saved/imported lists without storage probes during loading.

Validation: the bookmark model regression passes typed rename/reorder/remove,
Save/restart, preference-only writes, import/export, unavailable paths, legacy
lists and invalid-import preservation. The full application folder-context runner
passes native file menu eligibility, captured Unicode file targets, parent/file
selection in the fixed left pane, drive menus and deduplication across both This
PC sources, device metadata capture, activation callbacks and explicit-save
round trips. Device fixtures use synthetic shell metadata; browsing a physical
phone/device was not exercised. The existing This PC performance regression also
passes source lifecycle, bookmarking, menu sizing and 80-tab deferred resizing.

### Keep the preview divider on its left edge

The preview and its divider are separate LCL `alRight` siblings. LCL sorts them
by their current bounds, so a reversed/stale order can put the divider against
the window's far-right edge and leave it without the intended resize target.
`TfrmMain.FitSidePanes` now rebinds the existing `TPaneSplitter.ResizeControl` to
the preview after width allocation and before alignment resumes whenever their
edges disagree. This repairs an incorrect order during ordinary layout refresh,
startup, resizing and show/hide, while retaining LCL's sizing/constraints and
the shared divider's deferred drag behavior.

The existing sort/preview regression now recreates the reported reversed sibling
order and checks repair, pointer hit testing and dragging in both directions.
It also checks maximize/restore, resizing with preview hidden, reopening, and
one/two file panes. `test-sort-preview.ps1 -SingleFilePane` covers a restored
single file pane, alongside the default two-pane fixture. The repair assertion
fails on the prior source, establishing that the regression detects this bug.
Both fixtures pass the repair/drag checks, existing divider/dialog checks and
logical-width persistence validation with the corrected source.

### Focused bookmark F2 and active file pane F5

The existing main Rename command now delegates to the bookmarks pane when it
contains keyboard focus. F2 edits the highlighted bookmark's label through its
existing rename dialog, preserving the target path and explicit-Save behavior.
Single-click/Enter bookmark navigation retains focus in the initiating list so
F2 is immediately usable; the focused row uses the same blue style as the
current-location highlight shown when the list is inactive. File-pane F2 keeps
its existing inline file rename behavior.

Default hotkeys version 74 replaces the old unmodified F5=Copy mapping with
F5=Refresh through the existing hotkey manager. Ctrl+R remains a refresh shortcut;
custom F5 commands/parameters and modified function-key mappings are preserved.
Refresh continues through `cm_Refresh`, using the active file source and path.

Validation uses the existing full-app folder-context runner with a version 73
shortcut fixture. It checks migration, bookmark click/focus, actual F2 dialog
target and label editing/cancel, target-file preservation, explicit Save, file
inline rename, and F5 reload notifications/content updates in both file panes.
Filesystem watchers are suspended in the refresh fixture so new rows demonstrate
manual refresh rather than an automatic watcher update.
The same application fixture also passes with no shortcut file, confirming
first-run defaults provide both F5 and Ctrl+R. Both runs preserve file contents
and the existing folder/device bookmark and native-context-menu regressions.

### Drop one file or folder into bookmarks

Dragging exactly one file/folder from a Fantaz file pane or Windows into the
bookmarks pane adds it at the insertion line. Multiple-item and empty payloads
are ignored. Existing bookmark reordering, custom labels, duplicate prevention,
and explicit Save semantics are reused; dropping does not copy, move, open or
rename the source item. Missing external paths are rejected without an OLE modal.

The file-view model supplies a bounded single-target clone, stopping at a second
selected row. The bookmark pane resolves that snapshot once on entry, retaining
it across focus/selection changes; hover updates only its insertion position.
Windows drop registration follows native handle initialization/finalization.
The shared adapter has an optional file-name-only/count-limit policy: it checks
HDROP count before allocating names, rejects text/virtual-file materialization,
does no repeated payload reads during hover and revalidates on drop. Default
file-pane and toolbar drop behavior is unchanged. End/cancel reuses the existing
source drag lifecycle to clear captured targets and feedback without polling.

The existing folder-context app runner includes single-file/folder insertion,
multi/empty rejection, source/Unicode snapshot retention, duplicate/custom labels,
explicit Save, source-file preservation, reordering and cancellation checks. Its
native adapter fixture exercises a 10,001-item rejection and verifies that 1,000
hover events cause no further data-object reads, without accessing that fixture's
offline storage paths.

### Avoid repeated selection/highlight work

The main file-selection callback now passes its existing file snapshot to the
bookmark highlighter instead of cloning the active file/properties again on
every selection. A repeated path/file pair bypasses bookmark normalization and
linear matching. Store edits/refresh still recompute the highlight, and hidden
bookmarks or a hidden resident window skip highlight work until shown/restored.
No polling worker, additional timer or persistent file-source cache is added.

The existing 80-tab This PC performance fixture now includes 500 synthetic
bookmarks and 2,000 identical highlight updates. The baseline took 484 ms; after
the change it measures 0 ms at the timer's resolution. This measures eliminated
repeat work, not a guaranteed frame rate or an overall application speedup.
Navigation, tab lifecycle and sidebar checks pass; the measured UI navigation
was 31-157 ms and sidebar release 250-375 ms in the final run. An earlier run
reached the existing 500 ms sidebar limit on a busy desktop; diagnostics now
separate bounds/layout/settling time, and the unchanged timing check passes on
rerun. The hidden-tab geometry invariants remain checked.
The full bookmark/context/drop regression and resident startup/Close/reopen,
legacy IPC, exact file selection and explicit Quit regressions also pass.

### Start file drags after the first threshold

The file-view mouse handler already checks the drag threshold, but then called
`BeginDrag(False)`, starting another threshold at the current cursor position.
A fast/coalesced movement followed by release could therefore select the source
without delivering a drop. It now uses `BeginDrag(True)` after the existing
threshold test, retaining the normal click distance and shared LCL drag lifecycle
for all file views. No extra movement event is required at the destination.

An isolated real-mouse drag reproduced the failure with the prior source and
visually added the Unicode file bookmark after this correction. The app drop
regression also exercises the actual LCL drag manager through enter/move/leave,
drop and source-end cleanup, with the test window shown for native hit testing.
The full context/bookmark/drop regression and media collection layout, zoom,
selection, preview, cache and persistence regression pass after the correction.
