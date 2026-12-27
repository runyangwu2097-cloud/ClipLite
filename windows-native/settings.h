#pragma once
#include "ui.h"
constexpr wchar_t RunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t RunName[] = L"ClipLite.Native";
bool loginEnabled() {
    DWORD n = 0;
    return RegGetValue(HKEY_CURRENT_USER, RunKey, RunName, RRF_RT_REG_SZ, nullptr, nullptr, &n) ==
           ERROR_SUCCESS;
}
void login(bool enable) {
    if (enable == loginEnabled())
        return;
    wchar_t path[MAX_PATH];
    GetModuleFileName(nullptr, path, MAX_PATH);
    Str cmd = L"\"" + Str(path) + L"\"";
    LSTATUS result =
        enable ? RegSetKeyValue(HKEY_CURRENT_USER, RunKey, RunName, REG_SZ, cmd.c_str(), (cmd.size() + 1) * 2)
               : RegDeleteKeyValue(HKEY_CURRENT_USER, RunKey, RunName);
    if (result)
        throw 1;
}
constexpr wchar_t KeyOptions[] = L"-ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
bool guidePage, loginChoice;
int choices[4];
Str stats;
Str optionName(int i, int k) {
    if (i)
        return keyName(KeyOptions[k]);
    return k == 0 ? L(L"跟随系统", L"System") : k == 1 ? L"简体中文" : L"English";
}
LRESULT CALLBACK formButton(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
    if (m == WM_ERASEBKGND)
        return 1;
    if (m == WM_PAINT) {
        Paint p(h);
        p.run([&](Graphics &g) {
            float s = dpi(h);
            g.ScaleTransform(s, s);
            int a = lround(p.w / s), b = lround(p.hgt / s), id = GetDlgCtrlID(h);
            bool primary = id == 36 || id == 21, link = id >= 31 && id <= 34, picker = id >= 10 && id <= 13;
            auto pt = cursor();
            ScreenToClient(h, &pt);
            auto rc = client(h);
            bool hot = PtInRect(&rc, pt) || GetFocus() == h;
            g.Clear(Color(0u));
            if (!link || hot)
                box(g, 0, 0, a, b, 7, primary ? (hot ? 0xff007f89 : 0xff006672) : hot ? accent : inset);
            Str t = value(h);
            if (id == 19) {
                glyph(g, loginChoice ? 0xe73a : 0xe739, 5, 0, 24, b, 15, loginChoice ? brand() : muted);
                text(g, t, 32, 0, a - 33, b, 13, ink);
            } else if (picker) {
                text(g, t, 10, 0, a - 35, b, 14, ink);
                glyph(g, 0xe70d, a - 29, 0, 26, b, 11, muted);
            } else
                text(g, t, 0, 0, a, b, 14,
                     primary              ? 0xffffffff
                     : link               ? brand()
                     : IsWindowEnabled(h) ? ink
                                          : muted,
                     1, false, primary);
            if (GetFocus() == h)
                box(g, 10, b - 2, a - 20, 2, 1, brand());
        });
        return 0;
    }
    if (m == WM_MOUSEMOVE) {
        TRACKMOUSEEVENT t{sizeof(t), TME_LEAVE, h, 0};
        TrackMouseEvent(&t);
    }
    if (m == WM_MOUSEMOVE || m == WM_MOUSELEAVE || m == WM_SETFOCUS || m == WM_KILLFOCUS || m == WM_ENABLE)
        invalidate(h);
    return DefSubclassProc(h, m, w, l);
}
struct FormItem {
    HWND child;
    int x, y, w, h;
};
std::vector<FormItem> formItems;
void layoutForm(HWND h, int d, RECT suggested) {
    auto px = [d](int v) { return MulDiv(v, d, 96); };
    int w = px(guidePage ? 540 : 484), height = px(guidePage ? 436 : 568);
    auto next = CreateFont(-px(15), 0, 0, 0, FW_MEDIUM, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0,
                           L"Segoe UI");
    if (!next)
        return;
    SetWindowPos(h, nullptr, suggested.left, suggested.top, w, height,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOREDRAW);
    for (auto item : formItems) {
        SendMessage(item.child, WM_SETFONT, (WPARAM)next, FALSE);
        SetWindowPos(item.child, nullptr, px(item.x), px(item.y), px(item.w), px(item.h),
                     SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOREDRAW);
    }
    if (formFont)
        DeleteObject(formFont);
    formFont = next;
    RedrawWindow(h, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
}
void settings(bool guide) {
    if (settingsWindow) {
        if (guide == guidePage) {
            show(settingsWindow);
            return;
        }
        DestroyWindow(settingsWindow);
    }
    guidePage = guide;
    auto h = settingsWindow =
        window(guide ? L(L"关于与使用指南", L"About and guide") : L(L"ClipLite 设置", L"ClipLite Settings"),
               WS_POPUP | WS_CLIPCHILDREN, WS_EX_TOPMOST);
    place(h, guide ? 540 : 484, guide ? 436 : 568);
    formGlass = glass(h);
    formItems.clear();
    auto control = [&](Str t, int id, int x, int y, int w, int ht = 32, bool edit = false) {
        HWND c = CreateWindowEx(0, edit ? L"EDIT" : L"BUTTON", t.c_str(),
                                WS_CHILD | WS_VISIBLE | WS_TABSTOP |
                                    (edit ? ES_NUMBER | ES_CENTER : BS_PUSHBUTTON),
                                0, 0, 1, 1, h, (HMENU)(INT_PTR)id, instance, nullptr);
        formItems.push_back({c, x, y, w, ht});
        if (!edit)
            SetWindowSubclass(c, formButton, 1, 0);
    };
    if (guide) {
        control(L(L"产品官网", L"Website"), 31, 26, 314, 110);
        control(L(L"更新日志", L"Releases"), 32, 151, 314, 110);
        control(L(L"意见反馈", L"Feedback"), 33, 276, 314, 110);
        control(L(L"查看更新", L"Updates"), 34, 401, 314, 110);
        control(L(L"设置", L"Settings"), 35, 32, 373, 126, 36);
        control(paused ? L(L"启用历史记录", L"Enable history") : L(L"完成", L"Done"), 36, 322, 373, 186, 36);
    } else {
        choices[0] = language;
        for (int i = 1; i < 4; i++)
            choices[i] = Str(KeyOptions).find(keys[i - 1]);
        for (int i = 0; i < 4; i++)
            control(optionName(i, choices[i]), 10 + i, 186, 63 + 39 * i, 147, 29);
        loginChoice = loginEnabled();
        control(L(L"登录时启动", L"At login"), 19, 342, 102, 119, 29);
        auto &v = store.limits;
        int values[] = {v.count[0], v.count[1], v.days[0], v.days[1], v.mb};
        for (int i = 0; i < 5; i++)
            control(to_wstring(values[i]), 14 + i, 197, 242 + 39 * i, 90, 22, true);
        control(L(L"应用更改", L"Apply"), 21, 321, 390, 139);
        PROCESS_MEMORY_COUNTERS_EX mem{};
        GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&mem, sizeof(mem));
        WIN32_FILE_ATTRIBUTE_DATA a{};
        GetFileAttributesEx((folder + L"\\history.db").c_str(), GetFileExInfoStandard, &a);
        stats = L(L"记录 ", L"Items ") + to_wstring(store.count(true)) + L(L"      数据库 ", L"      DB ") +
                to_wstring(a.nFileSizeLow >> 20) + L" MiB      RAM " + to_wstring(mem.WorkingSetSize >> 20) +
                L" MiB";
        control(L(L"释放缓存", L"Clear cache"), 20, 26, 501, 136);
        control(L(L"关于与使用指南", L"About and guide"), 37, 277, 501, 183);
    }
    control(L"×", IDCANCEL, guide ? 494 : 440, 12, 30, 28);
    RECT r;
    GetWindowRect(h, &r);
    layoutForm(h, GetDpiForWindow(h), r);
    show(h);
}
void paintForm(HWND h) {
    Paint p(h);
    p.run([&](Graphics &g) {
        backdrop(g, formGlass);
        float s = dpi(h);
        g.ScaleTransform(s, s);
        const wchar_t *names[] = {L(L"剪贴板历史", L"Clipboard history"), L(L"截屏", L"Capture"),
                                  L(L"滚动长截图", L"Scrolling capture")};
        if (guidePage) {
            auto big = (HICON)LoadImage(instance, MAKEINTRESOURCE(1), IMAGE_ICON, 128, 128, LR_SHARED);
            Bitmap logo(big ? big : icon);
            g.DrawImage(&logo, 22, 12, 80, 80);
            text(g, L"LiteKit", 112, 16, 200, 25, 14, brand(), 0, false, true);
            text(g, paused ? L(L"欢迎使用 ClipLite", L"Welcome to ClipLite") : L"ClipLite", 110, 38, 370, 41,
                 26, ink, 0, false, true);
            text(g, L"1.5.0", 394, 15, 84, 24, 13, muted, 2);
            for (int y : {99, 200, 356})
                box(g, 32, y, 476, 1, 0, inset);
            for (int i = 0; i < 3; i++) {
                int y = 108 + i * 28;
                text(g, names[i], 32, y, 245, 27, 14, ink);
                bool conflict = keys[i] != '-' && !hasKey(keys[i]) && !testing;
                text(g, conflict ? L(L"快捷键冲突", L"Conflict") : keyName(keys[i]), 302, y, 206, 27, 14,
                     conflict ? 0xffff982d : brand(), 2, false, true);
            }
            text(g,
                 L(L"空格预览，右键图片可编辑、贴图或识别文字。",
                   L"Press Space to preview. Right-click images for tools."),
                 32, 211, 476, 28, 14, ink);
            text(g,
                 L(L"历史仅存本机，未单独加密。复制密码前请暂停采集。",
                   L"Local history is unencrypted. Pause before copying passwords."),
                 32, 244, 476, 25, 13, muted);
            text(g,
                 L(L"滚动截图时，请避开网页固定栏，按 Esc 取消。",
                   L"Exclude fixed headers when scrolling. Esc cancels."),
                 32, 271, 476, 25, 13, muted);
        } else {
            glyph(g, 0xe713, 19, 12, 35, 32, 19, brand());
            text(g, L(L"ClipLite 设置", L"ClipLite Settings"), 60, 10, 328, 36, 18, ink, 0, false, true);
            for (int i = 0; i < 4; i++)
                text(g, i ? names[i - 1] : L(L"界面语言", L"Language"), 26, 63 + i * 39, 150, 29, 14, ink);
            for (int y : {222, 441})
                box(g, 24, y, 436, 1, 0, inset);
            const wchar_t *titles[] = {L(L"文本上限（条）", L"Text items"), L(L"图片上限（条）", L"Images"),
                                       L(L"文本保留（天）", L"Text days"),
                                       L(L"图片保留（天）", L"Image days"),
                                       L(L"总预算（MiB）", L"Storage (MiB)")};
            for (int i = 0; i < 5; i++) {
                int y = 237 + 39 * i;
                text(g, titles[i], 26, y, 155, 30, 14, ink);
                box(g, 186, y, 112, 30, 7, surface);
            }
            text(g, stats, 26, 451, 433, 34, 14, muted);
        }
    });
}
void applySettings(HWND h) {
    int n[5];
    for (int i = 0; i < 5; i++) {
        n[i] = GetDlgItemInt(h, 14 + i, nullptr, FALSE);
        if (n[i] < 1 || n[i] > 10000) {
            MessageBox(h, L"1 – 10000", L"ClipLite", MB_OK);
            return;
        }
    }
    Str next;
    for (int i = 1; i <= 3; i++) {
        int j = choices[i];
        if (j < 0 || j >= 53)
            return;
        next += KeyOptions[j];
    }
    auto &v = store.limits;
    if ((n[0] < v.count[0] || n[1] < v.count[1] || n[2] < v.days[0] || n[3] < v.days[1] || n[4] < v.mb) &&
        MessageBox(
            h, L(L"降低上限可能立即删除旧记录。继续？", L"Lower limits may delete older items. Continue?"),
            L"ClipLite", MB_YESNO | MB_DEFBUTTON2 | MB_ICONWARNING) != IDYES)
        return;
    if (!applyKeys(next)) {
        MessageBox(
            h, L(L"快捷键重复或已被占用，原组合已保留。", L"Shortcut unavailable. Previous shortcuts kept."),
            L"ClipLite", MB_OK);
        return;
    }
    save(L"keys", next);
    language = choices[0];
    save(L"lang", to_wstring(language));
    locale();
    const wchar_t *names[] = {L"text", L"images", L"days", L"imageDays", L"mb"};
    for (int i = 0; i < 5; i++)
        save(names[i], to_wstring(n[i]));
    v = {{n[0], n[1]}, {n[2], n[3]}, n[4]};
    store.clean();
    thumbs.clear();
    status();
    login(loginChoice);
    DestroyWindow(h);
}
LRESULT settingsProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_DPICHANGED && !formItems.empty()) {
        layoutForm(h, LOWORD(w), *reinterpret_cast<RECT *>(l));
        return 0;
    }
    if (m == WM_DESTROY) {
        formItems.clear();
        settingsWindow = nullptr;
        sequence = GetClipboardSequenceNumber();
    }
    if (m == WM_ERASEBKGND)
        return 1;
    if (m == WM_PAINT) {
        paintForm(h);
        return 0;
    }
    if (m == WM_KEYDOWN && w == VK_ESCAPE) {
        DestroyWindow(h);
        return 0;
    }
    if (m == WM_LBUTTONDOWN) {
        SendMessage(h, WM_NCLBUTTONDOWN, HTCAPTION, l);
        return 0;
    }
    if (m == WM_CTLCOLOREDIT) {
        SetTextColor((HDC)w, rgb(ink));
        SetBkColor((HDC)w, rgb(surface));
        SetBkMode((HDC)w, OPAQUE);
        return (LRESULT)inputBrush;
    }
    if (m == WM_COMMAND) {
        int cmd = LOWORD(w);
        if (cmd == 19) {
            loginChoice = !loginChoice;
            invalidate((HWND)l);
        }
        if (cmd == 37) {
            DestroyWindow(h);
            settings(true);
            return 0;
        }
        if (cmd >= 10 && cmd <= 13 && HIWORD(w) == BN_CLICKED) {
            int idx = cmd - 10;
            auto popup = CreatePopupMenu();
            for (int k = 0; k < (idx ? 53 : 3); k++)
                AppendMenu(popup,
                           MF_STRING | (choices[idx] == k ? MF_CHECKED : 0) |
                               (idx && k == 27 ? MF_MENUBARBREAK : 0),
                           k + 1, optionName(idx, k).c_str());
            RECT rc;
            GetWindowRect((HWND)l, &rc);
            int sel = TrackPopupMenu(popup, TPM_RETURNCMD | TPM_NONOTIFY, rc.left, rc.bottom, 0, h, nullptr);
            DestroyMenu(popup);
            if (sel) {
                choices[idx] = sel - 1;
                SetWindowText((HWND)l, optionName(idx, sel - 1).c_str());
                invalidate((HWND)l);
            }
            return 0;
        }
        if (cmd == IDCANCEL)
            DestroyWindow(h);
        if (cmd == 20) {
            thumbs.clear();
            store.exec("PRAGMA shrink_memory");
            EnableWindow(GetDlgItem(h, 20), FALSE);
        }
        if (cmd == 21)
            applySettings(h);
        if (cmd == 35) {
            DestroyWindow(h);
            settings(false);
        }
        if (cmd == 36) {
            if (paused)
                setPause(false);
            DestroyWindow(h);
        }
        if (cmd >= 31 && cmd <= 34) {
            const wchar_t *urls[] = {L"https://litekit.tjqkas.top/cliplite/",
                                     L"https://github.com/runyangwu2097-cloud/ClipLite/releases",
                                     L"https://github.com/runyangwu2097-cloud/ClipLite/issues",
                                     L"https://litekit.tjqkas.top/downloads/"};
            ShellExecute(h, L"open", urls[cmd - 31], nullptr, nullptr, SW_SHOWNORMAL);
        }
        return 0;
    }
    return DefWindowProc(h, m, w, l);
}
void menuAction(int id) {
    hide(menuWindow);
    if (locked)
        return;
    switch (id) {
    case 0:
        toggle(false);
        break;
    case 1:
    case 2:
        capture(id == 2);
        break;
    case 3:
        setPause(!paused);
        break;
    case 4:
    case 5: {
        bool all = id == 5;
        modal = true;
        Str msg =
            (all ? L(L"清空全部记录", L"Clear all items") : L(L"清除未固定记录", L"Clear unpinned items")) +
            Str(L" (") + to_wstring(store.count(all)) + L")?";
        int answer = MessageBox(nullptr, msg.c_str(), L"ClipLite",
                                MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2 | MB_TOPMOST);
        modal = false;
        sequence = GetClipboardSequenceNumber();
        if (answer == IDYES) {
            store.clear(all);
            thumbs.clear();
        }
        break;
    }
    case 6:
    case 7:
        settings(id == 7);
        break;
    case 8:
        PostMessage(mainWindow, WM_CLOSE, 0, 0);
        break;
    }
}
