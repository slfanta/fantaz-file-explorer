// Fantaz File Explorer native reveal bridge. GPL-2.0-or-later.
// The COM adapter in OpenInFolder.* carries its own MIT notice.
#include "OpenInFolder.h"
#include "FolderMenu.h"
#include "DiskImage.h"
#include <shellapi.h>
#include <vector>

namespace {
constexpr UINT_PTR ExpiryTimer = 1;
constexpr wchar_t WindowClass[] = L"FantazShellRevealBridge";

std::wstring Quote(const std::wstring& value) {
    // Quote a Windows argv value, including trailing backslashes at drive roots.
    std::wstring result = L"\"";
    unsigned slashes = 0;
    for (auto ch : value) {
        if (ch == L'\\') { ++slashes; continue; }
        result.append(slashes * (ch == L'"' ? 2 : 1), L'\\');
        slashes = 0;
        if (ch == L'"') result += L'\\';
        result += ch;
    }
    result.append(slashes * 2, L'\\');
    return result + L'"';
}

bool Launch(const std::wstring& application, const std::wstring& path,
            const std::wstring& server, const std::wstring& config, bool newTab,
            HANDLE* launchedProcess = nullptr) {
    std::wstring args = Quote(application) + L" --client --no-splash ";
    if (!server.empty()) args += L"--servername=" + Quote(server) + L" ";
    if (!config.empty()) args += L"--config-dir=" + Quote(config) + L" ";
    if (newTab) args += L"-T ";
    args += Quote(path);
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(application.c_str(), args.data(), nullptr, nullptr,
                        FALSE, 0, nullptr, nullptr, &startup, &process)) return false;
    AllowSetForegroundWindow(process.dwProcessId);
    CloseHandle(process.hThread);
    if (launchedProcess) *launchedProcess = process.hProcess;
    else CloseHandle(process.hProcess);
    return true;
}

LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wp, LPARAM lp) {
    if (message == WM_TIMER && wp == ExpiryTimer) {
        DestroyWindow(window);
        return 0;
    }
    if (message == WM_CLOSE) { DestroyWindow(window); return 0; }
    if (message == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcW(window, message, wp, lp);
}
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int) {
    int argc = 0;
    auto argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv) return 1;
    if (argc >= 3 && std::wstring(argv[1]) == L"--mount-image") {
        const auto initialized = OleInitialize(nullptr);
        bool mounted = SUCCEEDED(initialized);
        if (mounted)
            for (int i = 2; i < argc; ++i) mounted = MountDiskImage(argv[i]) && mounted;
        LocalFree(argv);
        if (SUCCEEDED(initialized)) OleUninitialize();
        return mounted ? 0 : 1;
    }
    if (argc == 3 && std::wstring(argv[1]) == L"--folder-menu") {
        std::wstring request = argv[2];
        LocalFree(argv);
        return ShowFolderMenu(instance, request.c_str());
    }
    std::wstring application, folder, server, config, readyEvent;
    bool selfTest = false;
    for (int i = 1; i < argc; ++i) {
        std::wstring arg = argv[i];
        if (arg == L"--application" && i + 1 < argc) application = argv[++i];
        else if (arg == L"--servername" && i + 1 < argc) server = argv[++i];
        else if (arg == L"--config-dir" && i + 1 < argc) config = argv[++i];
        else if (arg == L"--ready-event" && i + 1 < argc) readyEvent = argv[++i];
        else if (arg == L"--self-test") selfTest = true;
        else if (folder.empty()) folder = arg;
        else { LocalFree(argv); return 2; }
    }
    LocalFree(argv);
    if (application.empty()) {
        std::vector<wchar_t> module(32768);
        if (!GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size()))) return 3;
        application = module.data();
        application = application.substr(0, application.find_last_of(L"\\/") + 1) + L"doublecmd.exe";
    }
    if (folder.empty()) return 4;
    const auto attributes = GetFileAttributesW(folder.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_DIRECTORY))
        return Launch(application, folder, server, config, false) ? 0 : 5;

    const HRESULT initialized = OleInitialize(nullptr);
    if (FAILED(initialized)) return Launch(application, folder, server, config, true) ? 0 : 6;
    WNDCLASSW wc{};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = instance;
    wc.lpszClassName = WindowClass;
    RegisterClassW(&wc);
    HWND window = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, WindowClass,
        L"Fantaz file reveal", 0, 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);
    auto bridge = new OpenInFolder();
    bridge->SetWindow(window);
    HRESULT registered = window ? bridge->RegisterFolder(folder) : E_FAIL;
    int result = 0;
    HANDLE firstLaunch = nullptr;
    if (SUCCEEDED(registered)) {
        // Open immediately. Windows may supply the selected child afterward;
        // that follow-up reuses this tab through the normal file-path IPC.
        if (!selfTest && !Launch(application, folder, server, config, true, &firstLaunch)) result = 7;
        if (!readyEvent.empty()) {
            HANDLE event = OpenEventW(EVENT_MODIFY_STATE, FALSE, readyEvent.c_str());
            if (event) { SetEvent(event); CloseHandle(event); }
        }
        if (!SetTimer(window, ExpiryTimer, 10000, nullptr)) result = 8;
        if (selfTest) {
            // The argument is a directory containing target.txt. Exercise the
            // real Windows API against our registered shell view, no defaults.
            PIDLIST_ABSOLUTE parent = nullptr, item = nullptr;
            auto target = folder + L"\\target.txt";
            HRESULT hr = SHParseDisplayName(folder.c_str(), nullptr, &parent, 0, nullptr);
            if (SUCCEEDED(hr)) hr = SHParseDisplayName(target.c_str(), nullptr, &item, 0, nullptr);
            if (SUCCEEDED(hr)) {
                PCUITEMID_CHILD child = ILFindLastID(item);
                hr = SHOpenFolderAndSelectItems(parent, 1, &child, 0);
            }
            CoTaskMemFree(parent);
            CoTaskMemFree(item);
            if (FAILED(hr)) result = 9;
        }
        MSG message{};
        while (result == 0 && GetMessageW(&message, nullptr, 0, 0) > 0) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        auto target = bridge->GetResult();
        bridge->RevokeShellWindow();
        if (selfTest) {
            if (target != folder + L"\\target.txt") result = 10;
        } else if (!target.empty()) {
            // A cold app must finish initialization before the follow-up client
            // sends its selection. The caller's shell API has already returned.
            if (firstLaunch) WaitForInputIdle(firstLaunch, 5000);
            if (!Launch(application, target, server, config, false)) result = 11;
        }
    } else if (selfTest) result = 12;
    else if (!Launch(application, folder, server, config, true)) result = 13;
    bridge->RevokeShellWindow();
    if (window && IsWindow(window)) DestroyWindow(window);
    bridge->Release();
    if (firstLaunch) CloseHandle(firstLaunch);
    OleUninitialize();
    return result;
}
