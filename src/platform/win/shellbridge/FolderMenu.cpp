// Fantaz File Explorer. GPL-2.0-or-later.
// Shell extensions live only in this short-lived STA process.
#include "FolderMenu.h"
#include <shlobj.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <uxtheme.h>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>
#ifdef FANTAZ_MENU_TEST
#include <cstdio>
#define MENU_TEST_STAGE(text) std::fprintf(stderr, "%s\n", text)
#else
#define MENU_TEST_STAGE(text) ((void)0)
#endif

namespace {
constexpr UINT FirstShellId = 1, LastShellId = 0x6fff, FirstFantazId = 0x8000;
constexpr wchar_t WindowClass[] = L"FantazFolderMenuWindow";
constexpr wchar_t ReadyProperty[] = L"Fantaz.FolderMenuReady.v1";
constexpr DWORD RequestMagic = 0x314d5a46; // FZM1

struct Request {
    POINT point{};
    HWND parent{};
    bool dark{}, extended{};
    std::vector<std::wstring> paths, captions;
};

// Length-prefixed UTF-16 strings keep Unicode, long paths and multiple targets
// out of command-line quoting. Reject oversized/truncated requests up front.
class Reader {
    std::vector<BYTE> data;
    size_t offset = 0;
public:
    explicit Reader(const wchar_t* path) {
        HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, nullptr,
            OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file == INVALID_HANDLE_VALUE) return;
        LARGE_INTEGER size{};
        if (GetFileSizeEx(file, &size) && size.QuadPart > 0 && size.QuadPart <= 4 * 1024 * 1024) {
            data.resize(static_cast<size_t>(size.QuadPart));
            DWORD read = 0;
            if (!ReadFile(file, data.data(), static_cast<DWORD>(data.size()), &read, nullptr) ||
                read != data.size()) data.clear();
        }
        CloseHandle(file);
    }
    template<class T> bool take(T& value) {
        if (sizeof(T) > data.size() - offset) return false;
        memcpy(&value, data.data() + offset, sizeof(T));
        offset += sizeof(T);
        return true;
    }
    bool strings(std::vector<std::wstring>& values, DWORD limit) {
        DWORD count = 0;
        if (!take(count) || !count || count > limit) return false;
        for (DWORD i = 0; i < count; ++i) {
            DWORD length = 0;
            if (!take(length) || !length || length > 32768 ||
                length * sizeof(wchar_t) > data.size() - offset) return false;
            std::wstring value(length, L'\0');
            memcpy(value.data(), data.data() + offset, length * sizeof(wchar_t));
            offset += length * sizeof(wchar_t);
            if (value.find(L'\0') != std::wstring::npos) return false;
            values.push_back(std::move(value));
        }
        return true;
    }
    bool request(Request& request) {
        DWORD magic = 0, flags = 0;
        uint64_t parent = 0;
        return take(magic) && magic == RequestMagic && take(request.point.x) &&
            take(request.point.y) && take(parent) && take(flags) &&
            (request.parent = reinterpret_cast<HWND>(static_cast<uintptr_t>(parent)), true) &&
            (request.dark = (flags & 1) != 0, request.extended = (flags & 2) != 0, true) &&
            strings(request.paths, 4096) && strings(request.captions, 2) &&
            request.captions.size() == 2 && offset == data.size();
    }
};

struct MenuState {
    IContextMenu2* menu2 = nullptr;
    IContextMenu3* menu3 = nullptr;
    HWND parent = nullptr;
};

struct ShellClassKeys {
    std::wstring path = L"Software\\FantazFileExplorer\\MenuHosts\\" + std::to_wstring(GetCurrentProcessId());
    HKEY root = nullptr;
    std::vector<HKEY> keys;
    ShellClassKeys() {
        if (RegCreateKeyExW(HKEY_CURRENT_USER, path.c_str(), 0, nullptr, 0,
            KEY_ALL_ACCESS, nullptr, &root, nullptr) != ERROR_SUCCESS) return;
        for (const auto name : {L"Directory", L"Folder", L"AllFilesystemObjects"}) {
            HKEY source = nullptr, copy = nullptr;
            if (RegOpenKeyExW(HKEY_CLASSES_ROOT, name, 0, KEY_READ, &source) != ERROR_SUCCESS) continue;
            if (RegCreateKeyExW(root, name, 0, nullptr, 0, KEY_ALL_ACCESS,
                nullptr, &copy, nullptr) == ERROR_SUCCESS) {
                const auto copied = SHCopyKeyW(source, nullptr, copy, 0);
#ifdef FANTAZ_MENU_TEST
                std::fprintf(stderr, "Copy shell class result: %ld\n", copied);
#endif
                if (copied == ERROR_SUCCESS) {
                    HKEY handlers = nullptr;
                    if (RegOpenKeyExW(copy, L"shellex\\ContextMenuHandlers", 0, KEY_ALL_ACCESS, &handlers) == ERROR_SUCCESS) {
                        DWORD index = 0;
                        wchar_t handler[256]{};
                        while (true) {
                            DWORD length = ARRAYSIZE(handler);
                            if (RegEnumKeyExW(handlers, index, handler, &length, nullptr, nullptr, nullptr, nullptr) != ERROR_SUCCESS) break;
                            wchar_t clsid[128]{}, module[32768]{};
                            DWORD size = sizeof(clsid);
                            RegGetValueW(handlers, handler, nullptr, RRF_RT_REG_SZ, nullptr, clsid, &size);
                            std::wstring key = L"CLSID\\" + std::wstring(clsid) + L"\\InProcServer32";
                            size = sizeof(module);
                            RegGetValueW(HKEY_CLASSES_ROOT, key.c_str(), nullptr,
                                RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ | RRF_NOEXPAND, nullptr, module, &size);
                            CharLowerBuffW(module, static_cast<DWORD>(wcslen(module)));
                            if (std::wstring(module).find(L"yunshellext") != std::wstring::npos) {
                                // This handler creates a shell view in DllMain and deadlocks
                                // the Windows loader. Omit it only in this private menu copy.
                                if (RegDeleteTreeW(handlers, handler) != ERROR_SUCCESS) ++index;
                            } else ++index;
                        }
                        RegCloseKey(handlers);
                    }
                    keys.push_back(copy);
                } else RegCloseKey(copy);
            }
            RegCloseKey(source);
        }
    }
    ~ShellClassKeys() {
        for (auto key : keys) RegCloseKey(key);
        if (root) RegCloseKey(root);
        RegDeleteTreeW(HKEY_CURRENT_USER, path.c_str());
    }
};

LRESULT CALLBACK MenuWindowProc(HWND window, UINT message, WPARAM wp, LPARAM lp) {
    auto state = reinterpret_cast<MenuState*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (state) {
        if (message == WM_TIMER && !IsWindow(state->parent)) { EndMenu(); return 0; }
        if (message == WM_INITMENUPOPUP || message == WM_DRAWITEM ||
            message == WM_MEASUREITEM || message == WM_MENUCHAR) {
            LRESULT result = 0;
            if (state->menu3 && SUCCEEDED(state->menu3->HandleMenuMsg2(message, wp, lp, &result))) return result;
            if (state->menu2 && SUCCEEDED(state->menu2->HandleMenuMsg(message, wp, lp))) return 0;
        }
    }
    return DefWindowProcW(window, message, wp, lp);
}

void SetDark(HWND window, bool dark) {
    HIGHCONTRASTW contrast{};
    contrast.cbSize = sizeof(contrast);
    if (SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0) &&
        (contrast.dwFlags & HCF_HIGHCONTRASTON)) return;
    auto theme = LoadLibraryExW(L"uxtheme.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!theme) return;
    // Same Windows 10/11 menu theme support used by Fantaz's DarkWin widgetset.
    using PreferredMode = int (WINAPI*)(int);
    using AllowWindow = BOOL (WINAPI*)(HWND, BOOL);
    using FlushMenus = void (WINAPI*)();
    PreferredMode preferred = nullptr;
    AllowWindow allow = nullptr;
    FlushMenus flush = nullptr;
    auto address = GetProcAddress(theme, MAKEINTRESOURCEA(135));
    memcpy(&preferred, &address, sizeof(preferred));
    address = GetProcAddress(theme, MAKEINTRESOURCEA(133));
    memcpy(&allow, &address, sizeof(allow));
    address = GetProcAddress(theme, MAKEINTRESOURCEA(136));
    memcpy(&flush, &address, sizeof(flush));
    if (preferred) preferred(dark ? 2 : 3);
    if (allow) allow(window, dark);
    SetWindowTheme(window, dark ? L"DarkMode_Explorer" : L"Explorer", nullptr);
    if (flush) flush();
    FreeLibrary(theme);
}

HBITMAP AppBitmap() {
    wchar_t module[32768]{};
    if (!GetModuleFileNameW(nullptr, module, ARRAYSIZE(module))) return nullptr;
    std::wstring application(module);
    application = application.substr(0, application.find_last_of(L"\\/") + 1) + L"doublecmd.exe";
    HICON icon = nullptr;
    if (!ExtractIconExW(application.c_str(), 0, nullptr, &icon, 1) || !icon) return nullptr;
    const int width = GetSystemMetrics(SM_CXSMICON), height = GetSystemMetrics(SM_CYSMICON);
    BITMAPINFO info{};
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = width;
    info.bmiHeader.biHeight = -height;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    HDC dc = CreateCompatibleDC(nullptr);
    HBITMAP bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (bitmap) {
        memset(bits, 0, width * height * 4);
        auto previous = SelectObject(dc, bitmap);
        DrawIconEx(dc, 0, 0, icon, width, height, 0, nullptr, DI_NORMAL);
        SelectObject(dc, previous);
    }
    DeleteDC(dc);
    DestroyIcon(icon);
    return bitmap;
}

void AddFantazItems(HMENU menu, const Request& request, HBITMAP icon) {
    // Keep all native entries/submenus. Only our two additions get an app icon.
    UINT position = GetMenuItemCount(menu) ? 1 : 0;
    for (UINT i = 0; i < request.captions.size(); ++i) {
        MENUITEMINFOW item{};
        item.cbSize = sizeof(item);
        item.fMask = MIIM_ID | MIIM_STRING | MIIM_BITMAP;
        item.wID = FirstFantazId + i;
        item.dwTypeData = const_cast<wchar_t*>(request.captions[i].c_str());
        item.hbmpItem = icon;
        InsertMenuItemW(menu, position++, TRUE, &item);
    }
    if (GetMenuItemCount(menu) > static_cast<int>(position))
        InsertMenuW(menu, position, MF_BYPOSITION | MF_SEPARATOR, 0, nullptr);
}

bool HasNativeWindows(HWND owner) {
    struct Search { HWND owner; bool found; } search{owner, false};
    EnumWindows([](HWND window, LPARAM parameter) -> BOOL {
        auto search = reinterpret_cast<Search*>(parameter);
        DWORD process = 0;
        GetWindowThreadProcessId(window, &process);
        if (window != search->owner && process == GetCurrentProcessId() && IsWindowVisible(window)) {
            search->found = true;
            return FALSE;
        }
        return TRUE;
    }, reinterpret_cast<LPARAM>(&search));
    return search.found;
}

void WaitForNativeWindows(HWND owner) {
    // InvokeCommand may return before an extension's property/dialog window
    // closes. Keep its STA and owner alive, while Fantaz is already detached.
    const auto settle = GetTickCount64() + 200;
    do {
        MSG message{};
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) return;
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        if (GetTickCount64() >= settle && !HasNativeWindows(owner)) return;
        MsgWaitForMultipleObjectsEx(0, nullptr, 50, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    } while (true);
}

#ifdef FANTAZ_MENU_TEST
int InspectFolderMenu(HMENU menu, IContextMenu* shell, const Request& request);
#endif
}

int ShowFolderMenu(HINSTANCE instance, const wchar_t* requestPath) {
    Request request;
    if (!Reader(requestPath).request(request) || !IsWindow(request.parent)) return 1;
    SetProcessDPIAware();
    if (FAILED(OleInitialize(nullptr))) return 2;
    MenuState state;
    state.parent = request.parent;
    WNDCLASSW wc{};
    wc.lpfnWndProc = MenuWindowProc;
    wc.hInstance = instance;
    wc.lpszClassName = WindowClass;
    RegisterClassW(&wc);
    HWND window = CreateWindowExW(WS_EX_TOOLWINDOW, WindowClass, requestPath,
        WS_POPUP, request.point.x, request.point.y, 1, 1, request.parent, nullptr, instance, nullptr);
    SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&state));
    SetDark(window, request.dark);
    std::vector<PIDLIST_ABSOLUTE> pidls;
    MENU_TEST_STAGE("Parse menu targets");
    std::vector<PCUITEMID_CHILD> children;
    IShellFolder* folder = nullptr;
    IContextMenu* menu = nullptr;
    HMENU popup = nullptr;
    HBITMAP icon = nullptr;
    HRESULT hr = window ? S_OK : E_FAIL;
    ShellClassKeys classes;
    for (const auto& path : request.paths) {
        PIDLIST_ABSOLUTE pidl = nullptr;
        if (SUCCEEDED(hr)) hr = SHParseDisplayName(path.c_str(), nullptr, &pidl, 0, nullptr);
        if (pidl) pidls.push_back(pidl);
    }
    if (SUCCEEDED(hr) && pidls.size() > 1) {
        auto parent = ILCloneFull(pidls[0]);
        ILRemoveLastID(parent);
        for (auto pidl : pidls) {
            auto otherParent = ILCloneFull(pidl);
            ILRemoveLastID(otherParent);
            if (!ILIsEqual(parent, otherParent)) hr = E_INVALIDARG;
            CoTaskMemFree(otherParent);
        }
        CoTaskMemFree(parent);
    }
    // A file-pane selection shares one parent, just like Explorer's folder view.
    if (SUCCEEDED(hr)) hr = SHBindToParent(pidls[0], IID_PPV_ARGS(&folder), nullptr);
    if (SUCCEEDED(hr)) {
        MENU_TEST_STAGE("Get shell context menu");
        for (auto pidl : pidls) children.push_back(ILFindLastID(pidl));
        auto parentPidl = ILCloneFull(pidls[0]);
        ILRemoveLastID(parentPidl);
        DEFCONTEXTMENU definition{};
        definition.hwnd = window;
        definition.pidlFolder = parentPidl;
        definition.psf = folder;
        definition.cidl = static_cast<UINT>(children.size());
        definition.apidl = children.data();
        definition.cKeys = static_cast<UINT>(classes.keys.size());
        definition.aKeys = classes.keys.data();
        hr = classes.keys.empty() ? E_FAIL : SHCreateDefaultContextMenu(&definition, IID_PPV_ARGS(&menu));
#ifdef FANTAZ_MENU_TEST
        std::fprintf(stderr, "Shell classes: %zu; context HRESULT: %lx\n", classes.keys.size(), static_cast<unsigned long>(hr));
#endif
        CoTaskMemFree(parentPidl);
    }
    if (SUCCEEDED(hr)) {
        MENU_TEST_STAGE("Query shell context menu");
        popup = CreatePopupMenu();
        hr = menu->QueryContextMenu(popup, 0, FirstShellId, LastShellId,
            CMF_NORMAL | CMF_EXPLORE | CMF_CANRENAME | (request.extended ? CMF_EXTENDEDVERBS : 0));
    }
    int result = 3;
    if (SUCCEEDED(hr)) {
        menu->QueryInterface(IID_PPV_ARGS(&state.menu2));
        menu->QueryInterface(IID_PPV_ARGS(&state.menu3));
        icon = AppBitmap();
        AddFantazItems(popup, request, icon);
#ifdef FANTAZ_MENU_TEST
        result = InspectFolderMenu(popup, menu, request);
#else
        SetPropW(window, ReadyProperty, reinterpret_cast<HANDLE>(1));
        SetTimer(window, 1, 250, nullptr);
        ShowWindow(window, SW_SHOWNOACTIVATE);
        SetForegroundWindow(window);
        UINT command = TrackPopupMenuEx(popup, TPM_RETURNCMD | TPM_RIGHTBUTTON,
            request.point.x, request.point.y, window, nullptr);
        PostMessageW(window, WM_NULL, 0, 0);
        if (command == FirstFantazId || command == FirstFantazId + 1) result = command;
        else if (command >= FirstShellId && command <= LastShellId) {
            char verb[256]{};
            menu->GetCommandString(command - FirstShellId, GCS_VERBA, nullptr, verb, sizeof(verb));
            // Opening/inline rename belong to the originating Fantaz pane.
            if (_stricmp(verb, "open") == 0 || _stricmp(verb, "explore") == 0) result = FirstFantazId + 2;
            else if (_stricmp(verb, "rename") == 0) result = FirstFantazId + 3;
            else {
                // The host may detach while an extension owns a dialog.
                SetPropW(window, ReadyProperty, reinterpret_cast<HANDLE>(2));
                CMINVOKECOMMANDINFOEX invoke{};
                invoke.cbSize = sizeof(invoke);
                invoke.fMask = CMIC_MASK_UNICODE | CMIC_MASK_PTINVOKE;
                invoke.hwnd = window;
                invoke.lpVerb = MAKEINTRESOURCEA(command - FirstShellId);
                invoke.lpVerbW = MAKEINTRESOURCEW(command - FirstShellId);
                invoke.nShow = SW_SHOWNORMAL;
                invoke.ptInvoke = request.point;
                hr = menu->InvokeCommand(reinterpret_cast<CMINVOKECOMMANDINFO*>(&invoke));
                if (_stricmp(verb, "copy") == 0 || _stricmp(verb, "cut") == 0) OleFlushClipboard();
                WaitForNativeWindows(window);
                result = SUCCEEDED(hr) || hr == HRESULT_FROM_WIN32(ERROR_CANCELLED) ? 0 : 4;
            }
        } else result = 0;
#endif
    }
    if (popup) DestroyMenu(popup);
    if (icon) DeleteObject(icon);
    if (state.menu3) state.menu3->Release();
    if (state.menu2) state.menu2->Release();
    if (menu) menu->Release();
    if (folder) folder->Release();
    for (auto pidl : pidls) CoTaskMemFree(pidl);
    if (window) DestroyWindow(window);
    OleUninitialize();
    return result;
}
