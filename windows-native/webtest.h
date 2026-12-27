#pragma once
bool webTest = false;
void browserTest() {
    HWND browser = nullptr;
    EnumWindows(
        [](HWND h, LPARAM l) -> BOOL {
            wchar_t title[512]{}, cls[128]{};
            GetWindowText(h, title, 512);
            GetClassName(h, cls, 128);
            if (IsWindowVisible(h) && !wcscmp(cls, L"Chrome_WidgetWin_1") &&
                wcsstr(title, L"Extensible Markup Language")) {
                *(HWND *)l = h;
                return FALSE;
            }
            return TRUE;
        },
        (LPARAM)&browser);
    check(browser, "W3C XML specification open in Chrome");
    ShowWindow(browser, SW_MAXIMIZE);
    SetWindowPos(browser, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOSIZE | SWP_NOMOVE | SWP_SHOWWINDOW);
    pump(850);
    RECT r;
    GetClientRect(browser, &r);
    MapWindowPoints(browser, nullptr, (POINT *)&r, 2);
    int x = r.left + int(42 * dpi(browser)), y = r.top + int(146 * dpi(browser));
    auto region = bounds(x, y, min(960, int(width(r) * .72)), min(720, int(r.bottom - y - 60)));
    check(height(region) >= 340, "web viewport");
    for (POINT pt : {POINT{x, y}, POINT{region.right - 1, region.bottom - 1}, POINT{x, region.bottom - 1},
                     POINT{region.right - 1, y}})
        check(GetAncestor(WindowFromPoint(pt), GA_ROOT) == browser, "browser visible");
    ed.monitor = screen({x, y}).rcMonitor;
    ed.desktop = Picture::grab(ed.monitor);
    openEditor(ed.monitor);
    auto local = region;
    OffsetRect(&local, -ed.monitor.left, -ed.monitor.top);
    ed.selection(local);
    ed.startRoll();
    check(ed.scrollTarget == browser, "Chrome scroll target");
    ed.autoRun = true;
    pump(3700);
    ed.autoRun = false;
    pump(600);
    auto &st = *ed.roll;
    printf("Browser %d x %d, stitched %d aligned %d\n", st.full.w, st.frameHeight, st.full.h, ed.aligned);
    auto finalFrame = Picture::grab(region);
    auto end = finalFrame.encode();
    if (auto out = _wfopen(L"web-end.png", L"wb")) {
        fwrite(end.data(), 1, end.size(), out);
        fclose(out);
    }
    auto saved = st.full.crop(bounds(0, st.full.h - st.frameHeight, st.full.w, st.frameHeight));
    size_t different = 0;
    for (size_t i = 0; i < saved.pixels.size(); ++i)
        different += saved.pixels[i] != finalFrame.pixels[i];
    printf("last frame mismatch %zu/%zu\n", different, saved.pixels.size());
    auto png = st.full.encode();
    auto f = _wfopen(L"web.png", L"wb");
    if (f) {
        fwrite(png.data(), 1, png.size(), f);
        fclose(f);
    }
    check(ed.aligned && st.full.h > st.frameHeight + 400, "multiple Chrome scrolls");
    size_t clean = 0, total = 0;
    for (int y = 0; y < saved.h; y++)
        for (int x = 0; x < saved.w; x++) {
            if (x > saved.w / 2 && y > saved.h / 2 && y < saved.h * 9 / 10)
                continue;
            int n = y * saved.w + x;
            total++;
            clean += saved.pixels[n] != finalFrame.pixels[n];
        }
    printf("Outside banner %zu/%zu\n", clean, total);
    check(clean * 100 < total, "Chrome overlap outside fixed banner");
    check(different * 100 < saved.pixels.size() || wcsstr(GetCommandLine(), L"--banner"),
          "whole viewport or declared banner");
    ed.finishRoll();
    check(ed.mode == Mode::Image, "open web capture in editor");
    cancelEditor();
}
