#pragma once
#include <cstdio>
int passed = 0;
bool liveClipboard = false;
void check(bool ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    fflush(stdout);
    if (!ok)
        throw 5;
    passed++;
}
void pump(int ms) {
    auto until = GetTickCount64() + ms;
    MSG msg;
    do {
        while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE))
            message(msg);
        Sleep(8);
    } while (GetTickCount64() < until);
}
void report(const char *label) {
    PROCESS_MEMORY_COUNTERS_EX m{};
    GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&m, sizeof(m));
    printf("%s WorkingSet=%llu KB Private=%llu KB GDI=%lu\n", label, m.WorkingSetSize / 1024,
           m.PrivateUsage / 1024, GetGuiResources(GetCurrentProcess(), GR_GDIOBJECTS));
    fflush(stdout);
}
void inspect(HWND h, const wchar_t *name) {
    pump(400);
    RECT r;
    GetWindowRect(h, &r);
    check(IsWindowVisible(h) && GetAncestor(WindowFromPoint({r.left + 50, r.top + 30}), GA_ROOT) == h,
          "fixture visible");
    auto p = Picture::grab(r);
    auto data = p.encode();
    auto f = _wfopen(name, L"wb");
    if (!f)
        throw 5;
    fwrite(data.data(), 1, data.size(), f);
    fclose(f);
}
Picture sample() {
    Picture p(480, 120);
    auto b = p.bitmap();
    Graphics g(&b);
    g.Clear(Color(white));
    text(g, L"中文测试 2026", 20, 12, 440, 95, 44, 0xff111111);
    return p;
}
void coreTest() {
    check(paused && !active(), "consent disabled");
    check(store.add(L"git status"), "text insert");
    auto id = store.find()[0].id;
    store.change(id, true);
    store.add(L"git status");
    check(store.count(true) == 1 && store.find()[0].pin, "dedup pin");
    store.add(L"GST");
    check(store.find(L"gst")[0].summary == L"GST", "search ranking");
    store.add(Str(185, L'a') + L"中文");
    check(store.find(L"中文").size() == 1, "full body");
    check(!store.add(Str(400000, L'中')), "UTF8 byte limit");
    store.add(L"https://example.test");
    check(store.find(L"", 4).size() == 1, "link filter");
    auto image = sample();
    auto png = image.encode();
    auto decode = Picture::decode(png);
    check(decode.w == 480 && decode.h == 120 && decode.pixels == image.pixels, "lossless PNG");
    check(store.add(L"", png, 480, 120) && store.find(L"", 3).size() == 1, "image store");
    check(!store.add(L"", png, 9999, 9000), "pixel cap");
    store.close();
    store.open(folder + L"\\history.db");
    check(store.count(true) == 5, "restart");
    store.clean(now() + 4 * 86400000LL);
    check(store.find(L"", 3).empty() && store.count(true) == 4, "image expiry");
    store.clean(now() + 31 * 86400000LL);
    check(store.count(true) == 1 && store.find()[0].pin, "expiry keeps pin");
    store.limits.count[0] = 3;
    for (int i = 0; i < 6; i++)
        store.add(to_wstring(i));
    check(store.count(true) == 4, "count limit");
    store.limits = {};
    store.clear(false);
    check(store.count(true) == 1, "clear unpinned");
    store.change(id, false);
    check(!store.count(true), "delete");
    store.limits.mb = 1;
    store.add(Str(480000, L'x'));
    store.change(store.find()[0].id, true);
    check(!store.add(Str(490000, L'y')) && store.count(true) == 1, "budget rollback");
    store.clear(true);
    store.limits = {};
    Picture full(160, 700);
    unsigned seed = 1;
    for (auto &px : full.pixels) {
        seed = 1664525 * seed + 1013904223;
        px = seed | 0xff000000;
    }
    auto frame = [&](int y) { return full.crop(bounds(0, y, 160, 300)); };
    Stitch st(frame(100));
    check(st.append(frame(250)) && st.full.h == 450, "scroll down");
    check(st.append(frame(100)) && st.full.h == 450, "scroll back");
    check(st.append(frame(0)) && st.full.pixels == full.crop(bounds(0, 0, 160, 550)).pixels,
          "scroll up pixels");
    check(!st.append(Picture(160, 300)), "lost overlap");
    Canvas a;
    a.source = image;
    for (int i = Box; i <= Watermark; i++) {
        a.marks.push_back({i, 1, colors[0], 3, L"Hello", {{15, 20}, {170, 90}}});
        check(a.render().pixels != image.pixels, "mark changes pixels");
        a.undo(false);
        check(a.marks.empty(), "undo");
        a.undo(true);
        check(a.render().pixels != image.pixels, "redo");
        a.undo(false);
    }
    report("core");
}
void fill() {
    store.clear(true);
    store.add(L"https://github.com/runyangwu2097-cloud/ClipLite");
    store.add(L"git status --short");
    store.add(L"周五 14:30  产品设计评审 · 会议室 A");
    store.add(L"ClipLite · Native Windows");
    store.change(store.find()[0].id, true);
    auto p = sample();
    store.add(L"", p.encode(), p.w, p.h);
}
int wheelAt = 0;
LRESULT CALLBACK scrollFixture(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
    if (m == WM_MOUSEWHEEL) {
        wheelAt = clamp(wheelAt + (GET_WHEEL_DELTA_WPARAM(w) < 0 ? 80 : -80), 0, 240);
        invalidate(h);
        return 0;
    }
    if (m == WM_PAINT) {
        Paint p(h);
        p.run([&](Graphics &g) {
            g.Clear(Color(0xff000000));
            g.SetSmoothingMode(SmoothingModeNone);
            unsigned s = 135;
            for (int y = 0; y < p.hgt + 240; y++) {
                s = 1664525 * s + 1013904223;
                SolidBrush b(Color(0xff000000 | (s & 0xffffff)));
                g.FillRectangle(&b, 0, y - wheelAt, p.w, 1);
            }
        });
        return 0;
    }
    return DefSubclassProc(h, m, w, l);
}
void monitors() {
    std::vector<RECT> screens;
    EnumDisplayMonitors(
        nullptr, nullptr,
        [](HMONITOR, HDC, LPRECT r, LPARAM arg) -> BOOL {
            ((std::vector<RECT> *)arg)->push_back(*r);
            return TRUE;
        },
        (LPARAM)&screens);
    for (auto r : screens) {
        wheelAt = 0;
        auto rect = bounds(r.left + 80, r.top + 90, min(1120, width(r) - 130), min(700, height(r) - 120));
        auto h = CreateWindowEx(WS_EX_TOPMOST, L"STATIC", L"", WS_POPUP | SS_NOTIFY, rect.left, rect.top,
                                width(rect), height(rect), nullptr, nullptr, instance, nullptr);
        SetWindowSubclass(h, scrollFixture, 1, 0);
        show(h);
        SetWindowPos(h, HWND_TOPMOST, rect.left, rect.top, width(rect), height(rect), SWP_SHOWWINDOW);
        pump(420);
        printf("Monitor %d x %d DPI %u\n", width(r), height(r), GetDpiForWindow(h));
        check(WindowFromPoint({rect.left + 60, rect.top + 70}) == h, "fixture on monitor");
        ed.monitor = rect;
        ed.desktop = Picture::grab(rect);
        openEditor(rect);
        pump(200);
        check(ed.W() == width(rect) && ed.H() == height(rect), "native overlay bounds");
        ed.down({50, 80});
        ed.up({370, 320});
        check(ed.canvas.source.w == 320 && ed.canvas.source.h == 240, "region crop");
        ed.down({200, 180});
        ed.up({215, 195});
        check(ed.area.left == 65 && ed.area.top == 95, "region move");
        ed.down({385, 335});
        ed.up({405, 355});
        check(ed.canvas.source.w == 340 && ed.canvas.source.h == 260, "region resize");
        ed.startRoll();
        pump(300);
        check(ed.mode == Mode::Rolling, "start scrolling");
        auto initialFrame = Picture::grab(ed.area);
        check(ed.roll->full.pixels == initialFrame.pixels, "first frame stable");
        ed.autoRun = true;
        pump(2850);
        auto lastFrame = Picture::grab(ed.area);
        check(initialFrame.pixels[wheelAt * 340] == lastFrame.pixels[0], "scroll overlap");
        printf("Scroll %d height %d\n", wheelAt, ed.roll->full.h);
        check(wheelAt == 240 && ed.roll->full.h == 500, "real wheel capture");
        ed.finishRoll();
        pump(120);
        check(ed.mode == Mode::Image && ed.canvas.source.h == 500, "long image editor");
        cancelEditor();
        DestroyWindow(h);
    }
}
void testDpi(bool guide) {
    HWND h = settingsWindow;
    std::vector<RECT> monitors;
    EnumDisplayMonitors(
        nullptr, nullptr,
        [](HMONITOR m, HDC, LPRECT, LPARAM p) -> BOOL {
            MONITORINFO info{sizeof(info)};
            GetMonitorInfo(m, &info);
            ((std::vector<RECT> *)p)->push_back(info.rcWork);
            return TRUE;
        },
        (LPARAM)&monitors);
    if (!guide)
        SetDlgItemText(h, 14, L"1234");
    bool ok = true;
    for (int i = 0; i < int(monitors.size()) * 2; i++) {
        auto r = monitors[i % monitors.size()];
        SetWindowPos(h, HWND_TOPMOST, r.left + 120, r.top + 130, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
        pump(130);
        int d = GetDpiForWindow(h);
        auto px = [&](int v) { return MulDiv(v, d, 96); };
        RECT a = client(h), b;
        auto ctl = GetDlgItem(h, guide ? 36 : 21);
        GetWindowRect(ctl, &b);
        MapWindowPoints(nullptr, h, (POINT *)&b, 2);
        printf("DPI %d form %dx%d action %ld,%ld expected %d,%d\n", d, width(a), height(a), b.left, b.top,
               px(guide ? 322 : 321), px(guide ? 373 : 390));
        ok &= width(a) == px(guide ? 540 : 484) && height(a) == px(guide ? 436 : 568) &&
              b.left == px(guide ? 322 : 321) && b.top == px(guide ? 373 : 390);
        for (HWND c = GetWindow(h, GW_CHILD); c; c = GetWindow(c, GW_HWNDNEXT)) {
            RECT rect;
            GetWindowRect(c, &rect);
            MapWindowPoints(nullptr, h, (POINT *)&rect, 2);
            LOGFONT font{};
            GetObject((HFONT)SendMessage(c, WM_GETFONT, 0, 0), sizeof(font), &font);
            ok &= rect.left >= 0 && rect.top >= 0 && rect.right <= a.right && rect.bottom <= a.bottom &&
                  abs(font.lfHeight) == px(15);
        }
        if (i < int(monitors.size()))
            inspect(h, ((guide ? Str(L"guide-") : Str(L"settings-")) + to_wstring(d) + L".png").c_str());
    }
    check(ok, "consistent DPI layout and child fonts");
    if (!guide)
        check(value(GetDlgItem(h, 14)) == L"1234", "DPI preserves unsaved edits");
}
void visualTest() {
    monitors();
    fill();
    language = 1;
    locale();
    auto area = screen(cursor()).rcWork;
    auto fixture = CreateWindowEx(WS_EX_TOPMOST, L"STATIC", L"", WS_POPUP | SS_BLACKRECT, area.left, area.top,
                                  width(area), height(area), nullptr, nullptr, instance, nullptr);
    SetWindowPos(fixture, HWND_TOPMOST, area.left, area.top, width(area), height(area), SWP_SHOWWINDOW);
    pump(200);
    auto dc = GetDC(fixture);
    {
        Graphics g(dc);
        LinearGradientBrush grad(Point(0, 0), Point(width(area), height(area)), Color(0xff087ddf),
                                 Color(0xffed6464));
        g.FillRectangle(&grad, 0, 0, width(area), height(area));
    }
    ReleaseDC(fixture, dc);
    toggle(false);
    inspect(mainWindow, L"history.png");
    check(glassPanel, "acrylic");
    check(rows.size() == 5 && GetFocus() == query, "history focus");
    SetWindowText(query, L"gst");
    pump(40);
    check(nRows() == 1, "query");
    SetWindowText(query, L"");
    category = 3;
    refresh();
    check(nRows() == 1 && rows[0].image, "images");
    preview(0);
    pump(100);
    printf("preview %p visible=%d image=%d rows=%d\n", viewWindow, visible(viewWindow), previewImage.w,
           nRows());
    check(visible(viewWindow) && previewImage.w == 480, "image preview");
    inspect(viewWindow, L"preview.png");
    check(viewGlass, "preview acrylic");
    EnumDisplayMonitors(
        nullptr, nullptr,
        [](HMONITOR m, HDC, LPRECT, LPARAM) -> BOOL {
            MONITORINFO info{sizeof(info)};
            GetMonitorInfo(m, &info);
            auto r = info.rcWork;
            SetWindowPos(viewWindow, nullptr, r.left + 40, r.top + 40, 0, 0,
                         SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            pump(100);
            RECT box;
            GetWindowRect(viewerText, &box);
            MapWindowPoints(nullptr, viewWindow, (POINT *)&box, 2);
            check(box.top == MulDiv(58, GetDpiForWindow(viewWindow), 96) &&
                      box.bottom <= client(viewWindow).bottom,
                  "preview DPI inset");
            return TRUE;
        },
        0);
    auto clickZoom = [](int i) {
        double s = dpi(viewWindow);
        SendMessage(viewWindow, WM_LBUTTONDOWN, 0,
                    MAKELPARAM(int(width(client(viewWindow)) - (156 - i * 40) * s), int(26 * s)));
    };
    double before = previewScale;
    clickZoom(0);
    check(previewScale < before, "zoom out button");
    clickZoom(1);
    check(abs(previewScale - before) < .001, "zoom in button");
    clickZoom(2);
    check(abs(previewScale - before) < .001, "fit button");
    previewKey(VK_SPACE);
    check(visible(mainWindow), "preview return");
    hide(mainWindow);
    trayMenu();
    place(menuWindow, 278, 359);
    inspect(menuWindow, L"menu.png");
    check(glassMenu, "menu acrylic");
    SendMessage(menuWindow, WM_KEYDOWN, VK_END, 0);
    check(menuHover == 8, "menu end");
    SendMessage(menuWindow, WM_KEYDOWN, VK_ESCAPE, 0);
    check(!visible(menuWindow), "menu dismiss");
    menuAction(3);
    check(active(), "resume");
    menuAction(3);
    check(!active(), "pause");
    settings(false);
    inspect(settingsWindow, L"settings.png");
    check(formGlass, "settings acrylic");
    testDpi(false);
    bool initialLogin = loginChoice;
    SendDlgItemMessage(settingsWindow, 19, BM_CLICK, 0, 0);
    check(loginChoice != initialLogin, "toggle login draft");
    SendDlgItemMessage(settingsWindow, 19, BM_CLICK, 0, 0);
    SendDlgItemMessage(settingsWindow, 37, BM_CLICK, 0, 0);
    check(guidePage && formGlass, "open acrylic guide from settings");
    pump(80);
    check(visible(settingsWindow), "guide");
    inspect(settingsWindow, L"guide.png");
    testDpi(true);
    SendDlgItemMessage(settingsWindow, 35, BM_CLICK, 0, 0);
    check(!guidePage && visible(settingsWindow), "guide to settings");
    DestroyWindow(settingsWindow);
    auto picture = sample();
    editor(picture);
    pump(100);
    check(visible(editWindow), "editor");
    for (int i = Box; i <= Watermark; i++) {
        ed.action(i);
        ed.down({int(ed.dx + ed.zoom * 15), int(ed.dy + 42 * ed.scale + ed.zoom * 10)});
        ed.motion({int(ed.dx + ed.zoom * 180), int(ed.dy + 42 * ed.scale + ed.zoom * 80)});
        ed.up(ed.last);
        check(ed.canvas.render().pixels != picture.pixels, "editor pixels");
        ed.action(Undo);
        ed.action(Redo);
        check(ed.canvas.marks.size() == 1, "editor redo");
        ed.action(Undo);
    }
    ed.action(Arrow);
    inspect(editWindow, L"editor.png");
    cancelEditor();
    for (int i = 0; i < 4; i++)
        stick(picture);
    check(stickers.size() == 3, "three pins");
    while (!stickerOrder.empty())
        DestroyWindow(stickerOrder.back());
    DestroyWindow(fixture);
    for (int i = 0; i < 42; i++)
        store.add(to_wstring(i));
    toggle(false);
    turn(1);
    check(page == 1 && nRows() == 20, "paging");
    turn(1);
    check(nRows() == 7, "last page");
    turn(-1);
    check(selected == 19, "previous page");
    SendMessage(mainWindow, WM_WTSSESSION_CHANGE, WTS_SESSION_LOCK, 0);
    check(locked && !visible(mainWindow), "lock message");
    SendMessage(mainWindow, WM_WTSSESSION_CHANGE, WTS_SESSION_UNLOCK, 0);
    SendMessage(mainWindow, WM_POWERBROADCAST, PBT_APMSUSPEND, 0);
    check(sleeping, "suspend message");
    SendMessage(mainWindow, WM_POWERBROADCAST, PBT_APMRESUMEAUTOMATIC, 0);
    check(!sleeping && !locked, "resume message");
    report("after UI");
    Str s;
    std::thread worker([&] {
        try {
            s = recognize((BYTE *)picture.pixels.data(), picture.w, picture.h);
        } catch (...) {
        }
    });
    worker.join();
    std::erase(s, L' ');
    check(s.find(L"中文测试") != Str::npos && s.find(L"2026") != Str::npos, "Windows local OCR");
    report("after OCR");
}
#include "live.h"
#include "webtest.h"
int tests() {
    wchar_t tmp[MAX_PATH];
    GetTempPath(MAX_PATH, tmp);
    Str dir = Str(tmp) + L"ClipLiteNative-" + to_wstring(GetCurrentProcessId()) + L"-" +
              to_wstring(GetTickCount64());
    if (!CreateDirectory(dir.c_str(), nullptr))
        return 7;
    int result = 0;
    try {
        start(dir);
        report("startup");
        NONCLIENTMETRICS nm{sizeof(nm)};
        SystemParametersInfoForDpi(SPI_GETNONCLIENTMETRICS, sizeof(nm), &nm, 0, 96);
        char face[200]{};
        WideCharToMultiByte(CP_UTF8, 0, nm.lfMenuFont.lfFaceName, -1, face, 200, nullptr, nullptr);
        printf("System menu %s %ld px weight %ld\n", face, nm.lfMenuFont.lfHeight, nm.lfMenuFont.lfWeight);
        if (webTest)
            browserTest();
        else if (liveClipboard)
            clipboardTest();
        else {
            coreTest();
            visualTest();
        }
        printf("TOTAL %d PASS\n", passed);
    } catch (int code) {
        printf("FAIL code %d after %d checks\n", code, passed);
        result = 1;
    } catch (...) {
        printf("FAIL after %d checks\n", passed);
        result = 1;
    }
    store.close();
    DeleteFile((dir + L"\\history.db").c_str());
    DeleteFile((dir + L"\\settings.ini").c_str());
    RemoveDirectory(dir.c_str());
    return result;
}
