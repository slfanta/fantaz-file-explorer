# Fantaz File Explorer codebase guide

Read this map and inspect the named implementation, base classes and callers
before changing behavior. `PROJECT_SETUP.md` holds build prerequisites, feature
history and validation notes; `AGENTS.md` holds the development/checkpoint rules.
Preserve Double Commander attribution and internal compatibility identifiers.

## Main UI and pane layout

`src/fmain.pas` / `fmain.lfm` own the main window, menus, file-view notebooks,
bookmarks and preview. Layout/persistence belongs here; generic control drawing
and input belongs in shared controls. `src/upanelayout.pas` supplies the pure
`FitSidePaneWidths` allocation function, preserving usable file-pane space.

The visible `TfrmMain` is owned by a hidden `TfrmHackForm` application form.
`fmain.pas` keeps that dialog/ownership anchor at the visible form's final bounds.
On Win32, its native subclass tracks `WM_ENTERSIZEMOVE`/`WM_EXITSIZEMOVE` and
defers anchor synchronization until release. Position-only dragging must not
move the hidden owner per step or relayout/repaint file views. Programmatic
placement, maximize/restore and resize still synchronize through one queued
`QueueBoundsSync` callback. Keep this lifecycle distinction when modifying
window geometry; `test-window-move.ps1` covers it with 80 tabs and a real native
modal move loop without changing the user's cursor position.

**All application pane dividers use `TPaneSplitter` in `src/upanesplitter.pas`.**
This extends Lazarus `TSplitter`; it reuses LCL's aligned/anchored resizing,
constraints, rubber-band indicator and callbacks. The shared class owns the
eight-logical-pixel thickness, DPI-scaled grip, theme/hover colors, horizontal
and vertical input, mouse capture, cancellation and optional position hint.
Its default `rsLine` updates pane layout on release. Do not implement another
drag state machine or divider painting in a form.

- For ordinary side panes, set `Align` and the existing `OnCanResize` / `OnMoved`
  callbacks. LCL finds the adjacent control through `ResizeControl`. Aligned
  siblings are ordered by their bounds, including stale bounds after hiding or
  resizing. `TfrmMain.FitSidePanes` rebinds the preview's `ResizeControl` before
  resuming alignment when needed, keeping its divider on the preview's left
  edge. Preserve that ordering invariant when changing sidebar layout.
- For an existing manually positioned layout, use `Align=alNone`, `Anchors=[]`,
  `ResizeAnchor=akLeft` or `akTop`, and `ResizeControl`. `OnCanOffset` supplies
  bounds; `OnMoved` applies the host's layout. `OnPositionHint` can format a
  percentage while the shared control manages the hint window.
- Read `Thickness` instead of hardcoding divider widths or layout gaps.
  Main file panes retain percentage persistence, their 50/50 double-click and
  percentage context menu. Bookmarks/preview retain their own saved widths.
- Main tree/console/log, viewer, comparison, multi-rename, Options and its
  resizable preview/editor frames use the same component. Resource classes and
  Pascal fields must agree; the unit registers its streamed class at startup.

Toolbar/icon controls already live in `components/KASToolBar`; bookmark and
preview operation rows reuse these controls and the existing icon manager.

Open Options through `ShowOptions` in `src/foptions.pas`, then use its
`IOptionsDialog.GetEditor` path for pages. That entry point initializes the
search cache before constructing `TfrmOptions`; a direct constructor call
bypasses a prerequisite. Use the existing dialog/page lifecycle in tests too.

The About dialog is `src/fAbout.pas` / `fAbout.lfm`, opened by `ShowAboutBox`.
Its existing memo starts with the maintained product's developer/company and
original-contribution copyright, followed by the complete upstream notices.
The footer URL is explicitly the upstream project link. Keep GPL/third-party
attribution and distribution terms when changing product identity text.

## File model, views and background work

`src/fileviews/ufileview.pas` is the file-view/model boundary. It owns listing,
sorting, navigation and selection; `ufileviewwithgrid.pas` supplies grid behavior.
Columns, Brief and Thumbnails derive from this structure. `umediacollectionview`
extends the thumbnail view, retaining its file operations, thumbnail workers,
cache, selection and navigation. Its geometry/style is in
`src/umediacollectionstyle.pas`; the shipped readable defaults are
`install/media-collection.ini`.

Use the file source interfaces and operation classes for navigation/operations.
This PC is a registered virtual source with its own source-owned view; it is not
a fake filesystem path. `uautomaticviewmode.pas` coordinates optional layout and
folder sort defaults using the cached `ufolderviewpolicy.pas` metadata worker.
Manual choices and pending classification are separate state. Keep storage,
shell metadata, decoders and enumeration off the UI thread.

`src/ufilesorting.pas` supplies existing sort construction/comparison. Commands
and actions are connected by `src/umaincommands.pas` and `fmain.lfm`; published
`cm_*` names remain compatible with shortcuts and menu command dispatch.

## Bookmarks and preview

`src/ufolderbookmarks.pas` is the ordered bookmark/label model and serialization.
Its `TBookmarkTarget` stores a path, label and kind (folder, file, drive, shell
folder/file or This PC). Version 2 JSON and `.fbm` exports preserve these kinds;
the reader also accepts version 1 folder lists. Live and explicitly saved
snapshots include the kinds alongside paths/labels. Do not infer file type by
probing storage when loading, matching or drawing bookmarks.

`src/ubookmarktarget.pas` resolves a target from the existing `IFileSource` and
`TFile` snapshot. It uses This PC drive links, filesystem real paths and native
`TShellFileSource` device paths/attributes. Keep virtual shell paths intact;
never expand them as UNC paths. Context-menu commands capture these targets
before focus/selection changes, using `TMainCommands.AddFilesToBookmarks` for
both the native file menu and folder helper result.

`src/ubookmarkspane.pas` owns its UI, context menus, reorder and operation toolbar.
Only explicit Save changes the startup bookmark list; import/export serve
migration/backup. Opening a bookmark targets the fixed left file pane.
`OnOpenTarget` delegates navigation to the main form and existing
`ChooseFileSource`; file bookmarks reveal/select their file in its parent
without executing it. Pane icons are cached by kind, with no per-row shell or
device lookup. Both source-owned This PC and native Windows device context
menus reuse the existing bookmark action/model.

Bookmark keyboard rename reuses the main `cm_RenameOnly` command: it first asks
`TfrmMain.RenameFocusedBookmark` / `TBookmarksPane.RenameFocusedItem` to handle
focus inside the bookmarks pane, then falls back to the file view. Keep this
focus check ahead of file rename because `THotKeyManager` handles form shortcuts
before the child list receives KeyDown. The pane owns its label dialog and
highlight; single-click/Enter navigation restores list focus when initiated
there. Direct bookmark activation from elsewhere still focuses the left file
pane. Shortcut defaults and versioned migrations live in `uGlobs`' existing
`LoadDefaultHotkeyBindings`; F5 uses `cm_Refresh`, with Ctrl+R retained.

Bookmark drops use the pane's existing insertion indicator and model Move/Add
operations. `TFileView.CloneSingleSelectedOrActiveFile` captures one eligible
operation target without cloning a multi-selection; the pane resolves/caches it
once on drag entry through `uBookmarkTarget`. Movement only updates the insertion
position when it changes. `ClearAfterDragDrop` forwards end/cancel cleanup through
`TfrmMain.EndBookmarkDrag` to clear sidebar feedback even when LCL sends no leave.
LCL also sends a final `dsDragLeave` before Drop and uses its Accept result;
clear only the indicator there, retaining eligibility/snapshot through Drop.
The source file view has already checked the drag threshold before calling
`BeginDrag(True)`. Keep the immediate start: another threshold would begin at
the destination and lose a fast/coalesced move followed directly by release.

External drops use `uDragDropEx.CreateDragDropTarget`, registered/unregistered in
the bookmarks pane's `InitializeWnd`/`FinalizeWnd`. The adapter's optional Windows
`FileNamesOnly` and `MaxFileCount` policy rejects virtual/text payloads and checks
the HDROP count before extracting names. Entry caches eligibility, hover does not
read data, and Drop revalidates it. Other targets retain their default formats.
Bookmark drops request Link (Copy fallback when necessary) and never enter file
copy/move operations. Metadata/storage validation occurs only for the accepted
single item on drop; no directory traversal, media decoding or implicit Save.

Selection notifications already supply a borrowed `TFile`; pass it to
`UpdateBookmarkFolder(AFile)` instead of cloning it again. The no-argument
overload is for explicit resynchronization. Hidden bookmarks/resident windows
skip highlight work and resynchronize on showing/restoring. The pane returns
early for an unchanged path/file pair; `RefreshItems` recomputes highlight state
when list edits, import or refresh change the store, so that fast path stays valid.

`src/umediapreviewpane.pas` owns the preview surface/player controls. Existing
text/image workers perform bounded asynchronous reads/decoding. Selection
updates are delayed/coalesced; hidden panes stop playback and decoding. Reuse
these workers and caches instead of adding another synchronous media reader.

## Windows integration and folder context menus

The existing `src/platform/win/ushellcontextmenu.pas` handles file/background
menus and Windows submenu/owner-draw messages. Local folder menus are isolated
by `ufoldercontextmenu.pas`: it captures targets, starts the native helper and
polls without waiting. It cancels stale/closed-view requests and falls back to
Fantaz actions if construction fails or exceeds three seconds.

`src/platform/win/shellbridge/FolderMenu.cpp` builds the **Windows** folder menu
and adds only New Tab and Add to bookmarks, with the real Fantaz application
icon. Windows retains native submenu handles, owner drawing and invocation.
Open/inline rename return to the originating Fantaz pane; other shell commands
run in the helper. Clipboard commands flush their data before helper exit.
After native invocation, the helper pumps messages while its native dialogs
remain visible, so an extension returning early does not lose its UI.

The observed Baidu `YunShellExt` handler deadlocks in `DllMain` while creating a
shell view. The helper supplies Windows `SHCreateDefaultContextMenu` with private
temporary copies of the Directory/Folder/AllFilesystemObjects class keys and
omits that handler in those copies only. Global Windows/app registrations are
untouched. Private keys are deleted by the helper and by the host on failure.
Do not restore synchronous extension loading on Fantaz's UI thread.

The same `fantaz-shell.exe` contains the separate `OpenInFolder.*` reveal adapter;
its existing folder/file-selection protocol must stay compatible. Build it with
`tools/build-shell-bridge.ps1`. Windows replacement/startup changes remain in
their existing integration scripts and Options pages.

Disk-image file menus use the existing native shell path and add `Mount` for
ISO/IMG/VHD/VHDX only when Windows has the corresponding mount verb and the
native menu lacks it. `shellbridge/DiskImage.cpp` invokes that verb with the
explicit `Windows.IsoFile` or `Windows.VhdFile` class so archive-program defaults
do not hide it. The GUI starts the existing helper without waiting. Windows
owns mounting, drive assignment and any permission/error UI; shell lifetime
references and a message pump retain the helper through asynchronous completion.
No default associations are changed. `test-disk-image-mount.ps1` generates a
benign ISO, verifies its assigned drive/text and dismounts only that fixture.

## Validation and shipping

Use the existing full-app test runners under `tools/test-*.ps1` with isolated
settings and generated benign fixtures. Extend the closest regression rather
than creating a second feature implementation just for tests. Relevant runners:

- `test-sort-preview.ps1`: real sort menus, selection, pane geometry and dragging.
- `test-window-move.ps1`: native window dragging, hidden-owner updates and saved bounds.
- `test-folder-context-menu.ps1`: native menu/bitmaps, isolated helper lifecycle,
  and actual file/drive/device bookmark actions, activation and explicit Save.
- `test-disk-image-mount.ps1`: native Windows Mount and file-association preservation.
- `test-media-collection.ps1`: fixed gaps, zoom, box selection and thumbnail cache.
- `test-automatic-view.ps1`: templates, manual choices, navigation and stale work.
- `test-thispc-performance.ps1`: source lifecycle, bookmarking and pane resizing.
- `test-tray-resident.ps1` / `test-shell-reveal.ps1`: residency and external reveal.

Build/package through `build-portable.ps1` and `build-redistributables.ps1`.
Each coherent revision requires a commit and increasing checkpoint tag. Shipping
packages require a clean checkpoint and retain GPL/third-party notices. The
resident app must Quit before `update-portable.ps1` replaces its executable;
closing a window merely hides it. Preserve user settings and saved bookmarks.
