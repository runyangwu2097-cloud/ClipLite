#pragma once
#include "editor.h"
#include "settings.h"
UINT taskbarMessage;
void installTray() {
    tray.cbSize = sizeof(tray);
    tray.hWnd = mainWindow;
    tray.uID = 1;
    tray.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    tray.uCallbackMessage = TrayMsg;
    tray.hIcon = icon;
    wcscpy_s(tray.szTip, L"ClipLite");
    if (!testing) {
        Shell_NotifyIcon(NIM_ADD, &tray);
        status();
    }
}
void suspendUI() {
    sequence = GetClipboardSequenceNumber();
    hide(mainWindow);
    hide(menuWindow);
    closePreview();
    cancelEditor();
    KillTimer(mainWindow, 2);
}
LRESULT dispatch(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_ERASEBKGND && h != settingsWindow)
        return 1;
    if (h == editWindow)
        return editorProc(h, m, w, l);
    if (h == viewWindow)
        return viewProc(h, m, w, l);
    if (h == settingsWindow)
        return settingsProc(h, m, w, l);
    if (stickers.contains(h))
        return stickerProc(h, m, w, l);
    if (h != mainWindow && h != menuWindow)
        return DefWindowProc(h, m, w, l);
    bool menu = h == menuWindow;
    if (m == taskbarMessage && h == mainWindow && taskbarMessage) {
        installTray();
        return 0;
    }
    POINT p{LONG(GET_X_LPARAM(l) / dpi(h)), LONG(GET_Y_LPARAM(l) / dpi(h))};
    switch (m) {
    case WM_PAINT: {
        Paint paint(h);
        paint.run([&](Graphics &g) {
            g.ScaleTransform(dpi(h), dpi(h));
            if (menu)
                drawMenu(g);
            else
                drawHistory(g);
        });
        return 0;
    }
    case WM_CTLCOLOREDIT:
        SetTextColor((HDC)w, rgb(ink));
        SetBkColor((HDC)w, rgb(surface));
        return (LRESULT)inputBrush;
    case WM_ACTIVATE:
        if (LOWORD(w) == WA_INACTIVE && !modal)
            hide(h);
        return 0;
    case WM_SHOWWINDOW:
        if (!w && !menu) {
            thumbs.clear();
            store.exec("PRAGMA shrink_memory");
        }
        break;
    case WM_SETTINGCHANGE:
    case WM_THEMECHANGED:
        if (!menu) {
            theme();
            glassPanel = glass(mainWindow);
            glassMenu = glass(menuWindow);
            if (settingsWindow) {
                formGlass = glass(settingsWindow);
                invalidate(settingsWindow);
            }
            if (viewWindow) {
                viewGlass = glass(viewWindow);
                invalidate(viewWindow);
            }
            invalidate(mainWindow);
            invalidate(menuWindow);
        }
        return 0;
    case WM_HOTKEY: {
        if (locked || sleeping || modal)
            return 0;
        auto action = keys.find(wchar_t(w));
        if (action == 0)
            toggle(true);
        else if (action < 3)
            capture(action == 2);
        return 0;
    }
    case WM_WTSSESSION_CHANGE:
        if (w == WTS_SESSION_LOCK || w == WTS_SESSION_UNLOCK) {
            locked = w == WTS_SESSION_LOCK;
            suspendUI();
        }
        return 0;
    case WM_POWERBROADCAST:
        if (w == PBT_APMSUSPEND || w == PBT_APMRESUMEAUTOMATIC || w == PBT_APMRESUMESUSPEND) {
            sleeping = w == PBT_APMSUSPEND;
            suspendUI();
        }
        return TRUE;
    case WM_TIMER:
        if (w == 1) {
            if (watching)
                KillTimer(h, 1);
            captureClipboard();
            if (watching && active() && sequence != GetClipboardSequenceNumber())
                SetTimer(h, 1, 450, nullptr);
        }
        if (w == 2)
            paste();
        if (w == 3) {
            store.clean();
            thumbs.clear();
            if (!visible(mainWindow))
                store.exec("PRAGMA shrink_memory");
        }
        return 0;
    case WM_CLIPBOARDUPDATE:
        if (watching && active())
            SetTimer(h, 1, 180, nullptr);
        return 0;
    case TrayMsg:
        if (l == WM_LBUTTONUP)
            toggle(false);
        if (l == WM_RBUTTONUP)
            trayMenu();
        return 0;
    case OcrMsg: {
        recognizing = false;
        std::unique_ptr<Str> s((Str *)l);
        if (locked || sleeping)
            return 0;
        if (s->empty()) {
            notice(L(L"未识别到文字，请检查 OCR 语言包", L"No text. Check OCR language packs."));
            return 0;
        }
        if (GetClipboardSequenceNumber() != w) {
            notice(L(L"剪贴板已更新，请重新识别", L"Clipboard changed. Retry OCR."));
            return 0;
        }
        if (Clipboard(h).put(*s))
            notice(L(L"识别结果已复制", L"Text copied"));
        return 0;
    }
    case WM_COMMAND:
        if ((HWND)l == query && HIWORD(w) == EN_CHANGE && visible(mainWindow)) {
            page = first = 0;
            refresh();
        }
        return 0;
    case WM_MOUSEMOVE: {
        TRACKMOUSEEVENT event{sizeof(event), TME_LEAVE, h};
        TrackMouseEvent(&event);
        int i = menu ? menuHit(p.y) : hit(p.x, p.y);
        int &v = menu ? menuHover : hover;
        if (v != i) {
            v = i;
            invalidate(h);
        }
        SetCursor(LoadCursor(nullptr, i >= 0 ? IDC_HAND : IDC_ARROW));
        return 0;
    }
    case WM_MOUSELEAVE:
        (menu ? menuHover : hover) = -1;
        invalidate(h);
        return 0;
    case WM_LBUTTONUP: {
        int i = menu ? menuHit(p.y) : hit(p.x, p.y);
        if (i < 0)
            return 0;
        if (menu) {
            menuAction(i);
            return 0;
        }
        if (i < 20)
            choose(i, true);
        if (i == 30 || i == 31)
            capture(i == 31);
        if (i == 32) {
            hide(h);
            settings(false);
        }
        if (i >= 40 && i < 45) {
            category = i - 40;
            first = page = 0;
            refresh();
            SetFocus(query);
        }
        if (i == 51 || i == 52)
            turn(i == 51 ? -1 : 1);
        return 0;
    }
    case WM_RBUTTONUP:
        if (!menu)
            context(hit(p.x, p.y));
        return 0;
    case WM_MOUSEWHEEL:
        if (!menu) {
            int step = GET_WHEEL_DELTA_WPARAM(w) > 0 ? -3 : 3;
            first = clamp(first + step, 0, max(0, nRows() - 7));
            selectRow(clamp(selected, first, first + 6));
        }
        return 0;
    case WM_KEYDOWN:
        if (menu) {
            if (w == VK_ESCAPE)
                hide(h);
            if (w == VK_UP)
                menuHover = menuHover <= 0 ? 8 : menuHover - 1;
            if (w == VK_DOWN)
                menuHover = (menuHover + 1) % 9;
            if (w == VK_HOME)
                menuHover = 0;
            if (w == VK_END)
                menuHover = 8;
            if (w == VK_RETURN && menuHover >= 0)
                menuAction(menuHover);
            invalidate(h);
        }
        return 0;
    case WM_CLOSE:
        if (menu)
            hide(h);
        else if (!modal)
            PostQuitMessage(0);
        return 0;
    }
    return DefWindowProc(h, m, w, l);
}
LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) {
    try {
        return dispatch(h, m, w, l);
    } catch (...) {
        modal = false;
        if (h == editWindow)
            cancelEditor();
        notice(L(L"操作未完成，请检查剪贴板或存储", L"Operation failed. Check storage or clipboard."));
        return 0;
    }
}
bool message(MSG &msg) {
    if (msg.message == WM_KEYDOWN || msg.message == WM_SYSKEYDOWN) {
        if ((msg.hwnd == mainWindow || msg.hwnd == query) && historyKey(msg.wParam))
            return true;
        if (viewWindow && (msg.hwnd == viewWindow || msg.hwnd == viewerText) && previewKey(msg.wParam))
            return true;
        if (editWindow && msg.hwnd == ed.field && (msg.wParam == VK_ESCAPE || msg.wParam == VK_RETURN)) {
            SetFocus(editWindow);
            return true;
        }
    }
    if (settingsWindow && IsDialogMessage(settingsWindow, &msg))
        return true;
    TranslateMessage(&msg);
    DispatchMessage(&msg);
    return false;
}
LRESULT CALLBACK searchProc(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
    if (m == WM_PAINT && !GetWindowTextLength(h)) {
        Paint paint(h);
        paint.run([&](Graphics &g) {
            g.Clear(Color(glassPanel ? (dark ? 0x29282a32 : 0x39ffffff) : surface));
            g.ScaleTransform(dpi(h), dpi(h));
            text(g, L(L"搜索剪贴板", L"Search clipboard"), 2, 0, 325, 27, 18, muted);
        });
        return 0;
    }
    if (m == WM_MOUSEWHEEL)
        return SendMessage(mainWindow, m, w, l);
    return DefSubclassProc(h, m, w, l);
}
void start(const Str &dir) {
    folder = dir;
    config = folder + L"\\settings.ini";
    load();
    store.open(folder + L"\\history.db");
    icon = LoadIcon(instance, MAKEINTRESOURCE(1));
    taskbarMessage = RegisterWindowMessage(L"TaskbarCreated");
    WNDCLASS wc{};
    wc.style = CS_DBLCLKS | CS_HREDRAW | CS_VREDRAW;
    wc.hInstance = instance;
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.hIcon = icon;
    wc.lpfnWndProc = proc;
    wc.lpszClassName = ClassName;
    if (!RegisterClass(&wc))
        throw 1;
    theme();
    mainWindow = window(L"ClipLite Native");
    menuWindow = window(L"ClipLite Menu");
    query = CreateWindowEx(0, L"EDIT", L"", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 1, 1, mainWindow,
                           nullptr, instance, nullptr);
    SetWindowSubclass(query, searchProc, 1, 0);
    SendMessage(query, EM_SETLIMITTEXT, 1024, 0);
    sequence = GetClipboardSequenceNumber();
    if (!testing) {
        if (!WTSRegisterSessionNotification(mainWindow, NOTIFY_FOR_THIS_SESSION))
            throw 1;
        installTray();
        applyKeys(keys, true);
        watching = AddClipboardFormatListener(mainWindow);
        if (!watching)
            SetTimer(mainWindow, 1, 500, nullptr);
        SetTimer(mainWindow, 3, 3600000, nullptr);
        if (setting(L"enabled", -1) < 0) {
            save(L"enabled", L"0");
            settings(true);
        }
    }
}
void cleanup() {
    if (ocrThread.joinable())
        ocrThread.join();
    MSG msg;
    while (PeekMessage(&msg, mainWindow, OcrMsg, OcrMsg, PM_REMOVE))
        delete (Str *)msg.lParam;
    if (!testing) {
        Shell_NotifyIcon(NIM_DELETE, &tray);
        WTSUnRegisterSessionNotification(mainWindow);
        RemoveClipboardFormatListener(mainWindow);
    }
    for (auto k : registered)
        UnregisterHotKey(mainWindow, k);
    while (!stickerOrder.empty())
        DestroyWindow(stickerOrder.back());
    cancelEditor();
    closePreview();
    if (settingsWindow)
        DestroyWindow(settingsWindow);
    DestroyWindow(menuWindow);
    DestroyWindow(mainWindow);
    store.close();
    if (editFont)
        DeleteObject(editFont);
    if (formFont)
        DeleteObject(formFont);
    if (inputBrush)
        DeleteObject(inputBrush);
}
