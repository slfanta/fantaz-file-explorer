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
