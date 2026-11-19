// Deterministic helper for host lifecycle tests. Never shipped.
#include "../src/platform/win/shellbridge/FolderMenu.cpp"

int wmain(int argc, wchar_t** argv) {
    if (argc != 3 || std::wstring(argv[1]) != L"--folder-menu") return 1;
    Request request;
    if (!Reader(argv[2]).request(request)) return 2;
    if (request.captions[0] == L"stall") { Sleep(15000); return 0; }
    if (request.captions[0] == L"fail") return 3;
    if (request.captions[0] == L"cancel") return 0;
    Sleep(150); // Give the test an opportunity to change selection/pane.
    if (request.captions[0] == L"newtab") return FirstFantazId;
    if (request.captions[0] == L"open") return FirstFantazId + 2;
    return FirstFantazId + 1;
}
