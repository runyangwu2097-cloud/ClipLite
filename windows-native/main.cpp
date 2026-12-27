#include "app.h"
#ifdef TESTING
#include "tests.h"
#endif
int run([[maybe_unused]] bool openGuide = false) {
    instance = GetModuleHandle(nullptr);
    OleInitialize(nullptr);
    BufferedPaintInit();
    INITCOMMONCONTROLSEX cc{sizeof(cc), ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&cc);
    GdiplusStartupInput input;
    if (GdiplusStartup(&graphicsToken, &input, nullptr) != Ok)
        return 2;
    int result = 0;
    try {
#ifdef TESTING
        testing = true;
        result = tests();
#else
        auto lock = CreateMutex(nullptr, TRUE, L"Local\\ClipLite.Native");
        if (!lock || GetLastError() == ERROR_ALREADY_EXISTS)
            return 0;
        wchar_t root[MAX_PATH];
        if (FAILED(SHGetFolderPath(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, root)))
            throw 1;
        auto dir = Str(root) + L"\\ClipLiteNative";
        if (!CreateDirectory(dir.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS)
            throw 1;
        start(dir);
        if (openGuide && !settingsWindow)
            settings(true);
        MSG msg;
        while (GetMessage(&msg, nullptr, 0, 0) > 0) {
            try {
                message(msg);
            } catch (...) {
                notice(L(L"操作失败", L"Operation failed"));
            }
        }
#endif
    } catch (...) {
        result = 1;
        if (!testing)
            MessageBox(nullptr, L"ClipLite Native: startup failed", L"ClipLite", MB_ICONERROR);
    }
    cleanup();
    GdiplusShutdown(graphicsToken);
    BufferedPaintUnInit();
    OleUninitialize();
    return result;
}
#ifdef TESTING
int wmain(int argc, wchar_t **argv) {
    if (argc >= 2 && !wcscmp(argv[1], L"--web"))
        webTest = true;
    if (argc == 2 && !wcscmp(argv[1], L"--receiver"))
        return receiver();
    if (argc == 2 && !wcscmp(argv[1], L"--clipboard"))
        liveClipboard = true;
    return run();
}
#else
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR args, int) { return run(!wcscmp(args, L"--guide")); }
#endif
