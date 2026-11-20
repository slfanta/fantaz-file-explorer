// Fantaz File Explorer. GPL-2.0-or-later.
#include "DiskImage.h"
#include <shlobj.h>
#include <shlwapi.h>

const wchar_t* DiskImageClass(const std::wstring& path) {
    const auto extension = PathFindExtensionW(path.c_str());
    if (_wcsicmp(extension, L".iso") == 0 || _wcsicmp(extension, L".img") == 0)
        return L"Windows.IsoFile";
    if (_wcsicmp(extension, L".vhd") == 0 || _wcsicmp(extension, L".vhdx") == 0)
        return L"Windows.VhdFile";
    return nullptr;
}

bool MountDiskImage(const std::wstring& path) {
    const auto imageClass = DiskImageClass(path);
    if (!imageClass) return false;
    SHELLEXECUTEINFOW command{};
    command.cbSize = sizeof(command);
    // Use Windows' installed mount verb even when an archive program owns the
    // extension. No association/registry changes and no PowerShell command.
    command.fMask = SEE_MASK_CLASSNAME | SEE_MASK_INVOKEIDLIST | SEE_MASK_NOASYNC;
    command.lpClass = imageClass;
    command.lpVerb = L"mount";
    command.lpFile = path.c_str();
    command.nShow = SW_SHOWNORMAL;
    LONG references = 0;
    IUnknown* lifetime = nullptr;
    if (FAILED(SHCreateThreadRef(&references, &lifetime))) return false;
    SHSetThreadRef(lifetime);
    SHSetInstanceExplorer(lifetime);
    const LONG idleReferences = references;
    const bool result = ShellExecuteExW(&command) != FALSE;
    // The Windows Mount handler can return before its worker completes. Let
    // the shell retain this host through its normal process/thread references.
    do {
        MSG message{};
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        if (!result || InterlockedCompareExchange(&references, 0, 0) <= idleReferences) break;
        MsgWaitForMultipleObjectsEx(0, nullptr, 50, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    } while (true);
    SHSetInstanceExplorer(nullptr);
    SHSetThreadRef(nullptr);
    lifetime->Release();
    return result;
}
