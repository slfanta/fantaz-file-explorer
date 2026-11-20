The native adapter accepts a folder path and opens it in Fantaz File Explorer.
Windows can subsequently deliver a selected child through the documented
IShellView COM interface. That child is forwarded through Fantaz's existing
file-path IPC. Ordinary folder opening does not wait for this callback.

OpenInFolder.cpp and OpenInFolder.h are adapted from Files Community under MIT;
see LICENSE.Files-MIT. Changes remove WinRT/WIL dependencies, use bounded native
memory ownership, and register a caller-supplied folder. main.cpp supplies the
Fantaz launch/expiry lifecycle. No COM class registration is persisted.

Build: powershell -NoProfile -ExecutionPolicy Bypass -File tools/build-shell-bridge.ps1
Test: tools/test-shell-reveal.ps1 (requires normal desktop COM access).

Folder context menus use a separate `--folder-menu <request-file>` mode in
FolderMenu.cpp. The GUI writes a bounded FZM1 request with screen coordinates,
owner handle, theme/Shift flags, exact UTF-16 target paths and two captions.
Windows supplies the menu, native application submenus and invocation. Only
New Tab and Add to bookmarks are inserted, with transparent Fantaz icon bitmaps.
Those commands, normal Open and inline Rename return a reserved exit code to
the host; native application commands execute in this helper's STA.

Shell extensions never load into Fantaz's GUI for this path. The host observes
readiness without waiting and falls back after three seconds of construction.
Once a native operation starts it can finish independently of Fantaz's window.
Clipboard operations flush the data before the helper exits.
Native invocation also retains the helper's message loop while extension-owned
dialogs remain visible, including handlers that return before their UI closes.

The installed Baidu YunShellExt handler was observed deadlocking inside DllMain
while creating a shell view. Windows' SHCreateDefaultContextMenu is therefore
given private temporary copies of Directory/Folder/AllFilesystemObjects class
keys with that handler omitted. SHCopyKey retains the native command/handler
data without copying protected source ACLs. The helper deletes its private
HKCU/Software/FantazFileExplorer/MenuHosts/<pid> keys on exit; the host also
cleans them after failure/termination. Windows/global app associations and
handler registrations are not edited. Other native handlers remain intact.

Test: tools/test-folder-context-menu.ps1 checks the real native menu, application
submenus, both icon bitmaps and request validation; a non-shipping stub exercises
failure, timeout, cancellation, origin-tab closure, selection/focus changes,
bookmarking and new-tab routing through the actual GUI command path.

DiskImage.cpp supplies `--mount-image <path> [...]` using Windows' installed
`mount` verb with an explicit Windows.IsoFile/Windows.VhdFile class and
SEE_MASK_INVOKEIDLIST. This retains native mounting when an archive app owns
ISO/IMG extensions. The helper establishes Windows shell thread/process
references and pumps STA messages until the asynchronous handler releases them.
The GUI never waits for mounting. Default associations, drive selection and
permission/error handling remain with Windows. Supported extensions are ISO,
IMG, VHD and VHDX; unrelated archive/sidecar files do not get Mount.

Test: tools/test-disk-image-mount.ps1 -HelperDirectory <directory>. It generates
a small ISO with IMAPI, mounts it through the shipping helper, checks the assigned
drive and known text, verifies all four file associations stayed unchanged and
dismounts only its fixture in finally. Menu eligibility/duplicates/mixed-selection
checks are included in tools/test-sort-preview.ps1.
