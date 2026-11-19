// Tests the shipping menu builder without selecting any shell command.
#define FANTAZ_MENU_TEST
#include "../src/platform/win/shellbridge/FolderMenu.cpp"
#include <iostream>
#include <stdexcept>

namespace {
void Check(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}
int InspectFolderMenu(HMENU menu, IContextMenu*, const Request& request) {
    Check(GetMenuItemCount(menu) > 5, "Windows supplied its native folder menu");
    int additions = 0, submenus = 0;
    bool archiveMenu = false;
    for (int i = 0; i < GetMenuItemCount(menu); ++i) {
        wchar_t text[1024]{};
        MENUITEMINFOW item{};
        item.cbSize = sizeof(item);
        item.fMask = MIIM_ID | MIIM_STRING | MIIM_BITMAP | MIIM_SUBMENU;
        item.dwTypeData = text;
        item.cch = ARRAYSIZE(text);
        Check(GetMenuItemInfoW(menu, i, TRUE, &item), "Read native menu item");
        if (item.wID == FirstFantazId || item.wID == FirstFantazId + 1) {
            Check(text == request.captions[item.wID - FirstFantazId], "Fantaz caption retains Unicode");
            Check(item.hbmpItem != nullptr, "Both Fantaz entries have the application icon");
            BITMAP bitmap{};
            Check(GetObjectW(item.hbmpItem, sizeof(bitmap), &bitmap) != 0 && bitmap.bmBitsPixel == 32,
                "Menu icon uses a transparent 32-bit bitmap");
            bool transparent = false, opaque = false;
            const auto pixels = static_cast<const DWORD*>(bitmap.bmBits);
            for (int pixel = 0; pixels && pixel < bitmap.bmWidth * bitmap.bmHeight; ++pixel) {
                transparent = transparent || (pixels[pixel] >> 24) == 0;
                opaque = opaque || (pixels[pixel] >> 24) != 0;
            }
            Check(transparent && opaque, "Fantaz circle/cursor icon retains its transparent background");
            ++additions;
        }
        if (item.hSubMenu) ++submenus;
        if (std::wstring(text).find(L"7-Zip") != std::wstring::npos) archiveMenu = true;
        const int size = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);
        std::string utf8(size, '\0');
        WideCharToMultiByte(CP_UTF8, 0, text, -1, utf8.data(), size, nullptr, nullptr);
        std::cout << item.wID << ": " << utf8.c_str() << (item.hSubMenu ? " [submenu]" : "") << '\n';
    }
    Check(additions == 2, "Exactly two Fantaz additions");
    Check(submenus > 0, "Native application submenus remain attached");
    HKEY installedArchive = nullptr;
    if (RegOpenKeyExW(HKEY_CLASSES_ROOT, L"Folder\\shellex\\ContextMenuHandlers\\7-Zip", 0,
        KEY_READ, &installedArchive) == ERROR_SUCCESS) {
        RegCloseKey(installedArchive);
        Check(archiveMenu, "Installed 7-Zip submenu remains available");
    }
    return 0;
}
}

int wmain(int argc, wchar_t** argv) {
    try {
        Check(argc == 3, "Expected folder and request paths");
        WNDCLASSW wc{};
        wc.lpfnWndProc = DefWindowProcW;
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpszClassName = L"FantazFolderMenuTestParent";
        RegisterClassW(&wc);
        auto parent = CreateWindowW(wc.lpszClassName, L"Test", WS_POPUP, 0, 0, 1, 1,
            nullptr, nullptr, wc.hInstance, nullptr);
        std::vector<BYTE> bytes;
        auto number = [&](auto value) {
            const auto ptr = reinterpret_cast<const BYTE*>(&value);
            bytes.insert(bytes.end(), ptr, ptr + sizeof(value));
        };
        auto string = [&](const std::wstring& value) {
            number(static_cast<DWORD>(value.size()));
            const auto ptr = reinterpret_cast<const BYTE*>(value.data());
            bytes.insert(bytes.end(), ptr, ptr + value.size() * sizeof(wchar_t));
        };
        number(RequestMagic); number(LONG(10)); number(LONG(10));
        number(uint64_t(reinterpret_cast<uintptr_t>(parent))); number(DWORD(1));
        number(DWORD(1)); string(argv[1]);
        number(DWORD(2)); string(L"Open Folder in a New Tab\tCtrl+Up"); string(L"Add to bookmarks");
        auto file = CreateFileW(argv[2], GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        Check(file != INVALID_HANDLE_VALUE, "Write test request");
        DWORD written = 0;
        Check(WriteFile(file, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr), "Write request bytes");
        CloseHandle(file);
        Request parsed;
        Check(Reader(argv[2]).request(parsed), "Read the production binary request format");
        Check(parsed.paths[0] == argv[1] && parsed.captions.size() == 2, "Preserve exact target and captions");
        // Malformed/truncated requests must not enter the shell.
        file = CreateFileW(argv[2], GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        SetFilePointer(file, -1, nullptr, FILE_END); SetEndOfFile(file); CloseHandle(file);
        Request truncated;
        Check(!Reader(argv[2]).request(truncated), "Reject a truncated UTF-16 string");
        file = CreateFileW(argv[2], GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        WriteFile(file, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr); CloseHandle(file);

        // A synthetic shell submenu verifies ownership and command IDs survive.
        auto synthetic = CreatePopupMenu(), submenu = CreatePopupMenu();
        AppendMenuW(submenu, MF_STRING, 77, L"Archive action");
        AppendMenuW(synthetic, MF_STRING, 1, L"Open");
        AppendMenuW(synthetic, MF_POPUP, reinterpret_cast<UINT_PTR>(submenu), L"7-Zip");
        auto icon = AppBitmap();
        Check(icon != nullptr, "Load the real Fantaz app icon");
        AddFantazItems(synthetic, parsed, icon);
        Check(GetSubMenu(synthetic, 4) == submenu && GetMenuItemID(submenu, 0) == 77,
            "Shell submenu handle and command remain unchanged");
        DestroyMenu(synthetic); DeleteObject(icon);
        WNDCLASSW dialogClass{};
        dialogClass.hInstance = wc.hInstance;
        dialogClass.lpszClassName = L"FantazNativeDialogLifecycleTest";
        dialogClass.lpfnWndProc = [](HWND window, UINT message, WPARAM wp, LPARAM lp) -> LRESULT {
            if (message == WM_TIMER) { DestroyWindow(window); return 0; }
            return DefWindowProcW(window, message, wp, lp);
        };
        RegisterClassW(&dialogClass);
        HWND dialog = CreateWindowW(dialogClass.lpszClassName, L"Lifecycle fixture", WS_POPUP,
            -32000, -32000, 1, 1, parent, nullptr, wc.hInstance, nullptr);
        ShowWindow(dialog, SW_SHOWNOACTIVATE);
        Check(HasNativeWindows(parent), "Find a native extension dialog owned by the helper");
        SetTimer(dialog, 1, 50, nullptr);
        WaitForNativeWindows(parent);
        Check(!IsWindow(dialog), "Pump native dialog messages and retain the host until it closes");
        const int result = ShowFolderMenu(wc.hInstance, argv[2]);
        DestroyWindow(parent); DeleteFileW(argv[2]);
        Check(result == 0, "Query the real Windows folder menu and merge Fantaz entries");
        std::cout << "Native folder menu and Fantaz icon checks passed.\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
