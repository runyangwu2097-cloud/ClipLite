#pragma once
// Test-only: touch the interactive clipboard only after copying all supported
// global-memory formats. Never serialize, display or log the user's bytes.
struct SavedClipboard {
    struct Part {
        UINT format;
        HGLOBAL copy;
        size_t length;
    };
    std::vector<Part> parts;
    DWORD original = 0;
    HWND peer = nullptr;
    bool restored = false;
    void backup() {
        Clipboard c(mainWindow);
        if (!c.opened)
            throw 11;
        size_t total = 0;
        for (UINT f = EnumClipboardFormats(0); f; f = EnumClipboardFormats(f)) {
            wchar_t name[256]{};
            GetClipboardFormatName(f, name, 256);
            if (f != CF_TEXT && f != CF_UNICODETEXT && f != CF_LOCALE && f != CF_OEMTEXT &&
                wcscmp(name, L"HTML Format") && wcscmp(name, L"Chromium Web Custom MIME Data Format") &&
                wcscmp(name, L"Chromium internal source RFH token") &&
                wcscmp(name, L"Chromium internal source URL"))
                throw 12;
            auto h = GetClipboardData(f);
            auto n = GlobalSize(h);
            if (!n || n > 16 * 1024 * 1024 || (total += n) > 32 * 1024 * 1024)
                throw 13;
            auto b = GlobalAlloc(GMEM_MOVEABLE, n);
            if (!b)
                throw 14;
            parts.push_back({f, b, n});
            auto src = GlobalLock(h), dst = GlobalLock(b);
            if (!src || !dst)
                throw 15;
            memcpy(dst, src, n);
            GlobalUnlock(h);
            GlobalUnlock(b);
        }
        if ((int)parts.size() != CountClipboardFormats())
            throw 16;
        original = GetClipboardSequenceNumber();
    }
    void current() {
        HWND owner = GetClipboardOwner();
        if (original != GetClipboardSequenceNumber() && owner != mainWindow && owner != peer)
            throw 17;
    }
    bool restore() {
        if (restored)
            return true;
        for (int n = 0; n < 80; n++) {
            Clipboard c(mainWindow);
            if (!c.opened) {
                Sleep(15);
                continue;
            }
            if (GetClipboardSequenceNumber() == original)
                return true;
            if (GetClipboardOwner() != mainWindow && GetClipboardOwner() != peer)
                return false;
            if (!EmptyClipboard())
                return false;
            bool ok = true;
            for (auto &b : parts) {
                if (SetClipboardData(b.format, b.copy))
                    b.copy = nullptr;
                else
                    ok = false;
            }
            for (auto &b : parts)
                if (!IsClipboardFormatAvailable(b.format))
                    ok = false;
            restored = true;
            return ok;
        }
        return false;
    }
    ~SavedClipboard() {
        if (original && !restored)
            restore();
        for (auto &b : parts)
            if (b.copy)
                GlobalFree(b.copy);
    }
};
constexpr wchar_t testText[] = L"ClipLite 中文 git status";
constexpr wchar_t fixtureName[] = L"ClipLite native paste fixture";
LRESULT CALLBACK receiverProc(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
    if (m == WM_SETFOCUS && GetDlgItem(h, 101)) {
        SetFocus(GetDlgItem(h, 101));
        return 0;
    }
    if (m == WM_KEYDOWN && w == 'V' && ctrl() && IsClipboardFormatAvailable(CF_DIB)) {
        Clipboard c(h);
        if (c.opened && Clipboard::picture().w == 480)
            SetProp(GetAncestor(h, GA_ROOT), L"ImageOK", (HANDLE)1);
        return 0;
    }
    if (m == WM_CLOSE || m == WM_TIMER) {
        PostQuitMessage(0);
        return 0;
    }
    return DefSubclassProc(h, m, w, l);
}
int receiver() {
    GdiplusStartupInput init;
    ULONG_PTR token;
    GdiplusStartup(&token, &init, nullptr);
    HWND root =
        CreateWindowEx(WS_EX_TOPMOST, L"STATIC", L"ClipLite receiver", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                       140, 140, 520, 200, nullptr, nullptr, GetModuleHandle(nullptr), nullptr);
    HWND edit = CreateWindowEx(0, L"EDIT", L"", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_MULTILINE, 0, 0, 500,
                               145, root, (HMENU)101, GetModuleHandle(nullptr), nullptr);
    SetWindowSubclass(root, receiverProc, 1, 0);
    SetWindowSubclass(edit, receiverProc, 1, 0);
    SetTimer(root, 99, 30000, nullptr);
    ShowWindow(root, SW_SHOWNORMAL);
    show(root);
    SetFocus(edit);
    SetProp(root, fixtureName, (HANDLE)1);
    MSG m;
    while (GetMessage(&m, nullptr, 0, 0) > 0) {
        TranslateMessage(&m);
        DispatchMessage(&m);
    }
    DestroyWindow(root);
    GdiplusShutdown(token);
    return 0;
}
struct Peer {
    PROCESS_INFORMATION pi{};
    HWND window = nullptr;
    void start() {
        wchar_t exe[MAX_PATH];
        GetModuleFileName(nullptr, exe, MAX_PATH);
        Str line = Str(L"\"") + exe + L"\" --receiver";
        STARTUPINFO startup{sizeof(startup)};
        if (!CreateProcess(exe, line.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &startup, &pi))
            throw 19;
        for (int i = 0; i < 80 && !window; i++) {
            pump(40);
            EnumWindows(
                [](HWND h, LPARAM l) -> BOOL {
                    auto &self = *(Peer *)l;
                    DWORD pid;
                    GetWindowThreadProcessId(h, &pid);
                    if (pid == self.pi.dwProcessId && GetProp(h, fixtureName)) {
                        self.window = h;
                        return FALSE;
                    }
                    return TRUE;
                },
                (LPARAM)this);
        }
        check(window != nullptr, "separate Windows receiver");
    }
    ~Peer() {
        if (window)
            PostMessage(window, WM_CLOSE, 0, 0);
        CloseHandle(pi.hProcess);
        CloseHandle(pi.hThread);
    }
};
void clipboardTest() {
    toggle(false);
    pump(400);
    printf("parent foreground=%d\n", GetForegroundWindow() == mainWindow);
    Peer other;
    other.start();
    auto target = other.window;
    auto focusResult = SetForegroundWindow(target);
    pump(500);
    if (GetForegroundWindow() != target) {
        // A background launcher cannot force a foreground change. Exercise a real
        // click inside the private test receiver, only if the point belongs to it.
        auto before = cursor();
        POINT point{65, 55};
        ClientToScreen(target, &point);
        SetCursorPos(point.x, point.y);
        pump(100);
        auto at = cursor();
        if (at.x == point.x && at.y == point.y && GetAncestor(WindowFromPoint(at), GA_ROOT) == target) {
            INPUT clicks[2]{};
            clicks[0].type = clicks[1].type = INPUT_MOUSE;
            clicks[0].mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
            clicks[1].mi.dwFlags = MOUSEEVENTF_LEFTUP;
            SendInput(2, clicks, sizeof(INPUT));
            pump(200);
        }
        at = cursor();
        if (at.x == point.x && at.y == point.y)
            SetCursorPos(before.x, before.y);
    }
    printf("receiver visible=%d requested=%d foreground=%d\n", IsWindowVisible(target), focusResult,
           GetForegroundWindow() == target);
    check(GetForegroundWindow() == target, "receiver ready");
    hide(mainWindow);
    if (GetEnvironmentVariable(L"CLIPLITE_FOCUS_ONLY", nullptr, 0))
        return;
    SavedClipboard saved;
    saved.peer = target;
    saved.backup();
    check(true, "clipboard formats backed up");
    setPause(false);
    saved.current();
    check(Clipboard(mainWindow).put(testText), "write Windows clipboard");
    captureClipboard();
    check(store.find(L"gst").size() == 1, "text capture");
    saved.current();
    setPause(true);
    Clipboard(mainWindow).put(L"skipped");
    captureClipboard();
    setPause(false);
    captureClipboard();
    check(store.count(true) == 1, "pause skips text");
    auto round = [&](bool image) {
        saved.current();
        SetForegroundWindow(target);
        pump(150);
        check(GetForegroundWindow() == target, "target foreground");
        if (!image) {
            check(applyKeys(L"VAX"), "hotkey registration");
            check(!applyKeys(L"VVX") && hasKey('V'), "shortcut conflict rollback");
            INPUT in[6]{};
            int code[] = {VK_CONTROL, VK_MENU, 'V', 'V', VK_MENU, VK_CONTROL};
            for (int i = 0; i < 6; i++) {
                in[i].type = INPUT_KEYBOARD;
                in[i].ki.wVk = code[i];
                in[i].ki.dwFlags = i >= 3 ? KEYEVENTF_KEYUP : 0;
            }
            check(SendInput(6, in, sizeof(INPUT)) == 6, "send keyboard chord");
            pump(420);
            printf("Visible %d original %d\n", visible(mainWindow), fromWindow == target);
        } else
            toggle(true);
        check(visible(mainWindow) && fromWindow == target, "remember original target");
        saved.current();
        category = image ? 3 : 2;
        refresh();
        choose(0, true);
        pump(550);
        if (image)
            check(GetProp(target, L"ImageOK") != nullptr, "cross-process image paste");
        else {
            wchar_t out[128]{};
            SendMessage(GetDlgItem(target, 101), WM_GETTEXT, 128, (LPARAM)out);
            check(!wcscmp(testText, out), "cross-process Unicode paste");
        }
        captureClipboard();
        check(store.count(true) == (image ? 2 : 1), "ignore self write");
    };
    round(false);
    auto image = sample();
    saved.current();
    check(Clipboard(mainWindow).put(image, image.encode()), "clipboard PNG and DIB");
    captureClipboard();
    check(store.find(L"", 3).size() == 1, "capture PNG");
    round(true);
    saved.current();
    check(Clipboard(mainWindow).picture().pixels == image.pixels, "image round trip");
    saved.current();
    {
        Clipboard c(mainWindow);
        c.put(L"fixture");
        int flag = 1;
        Clipboard::send(RegisterClipboardFormat(L"ExcludeClipboardContentFromMonitorProcessing"), &flag, 4,
                        false);
    }
    captureClipboard();
    check(store.count(true) == 2, "privacy marker");
    setPause(true);
    check(saved.restore(), "restore all clipboard formats");
}
