#pragma once
#include "marks.h"
enum class Mode { Select, Region, Image, Rolling };
struct Editor {
    Mode mode = Mode::Select;
    bool longShot = false, drag = false, pan = false, autoRun = false, sent = false, mini = false,
         aligned = true;
    Canvas canvas;
    Picture desktop;
    RECT monitor{}, area{}, initial{}, bar{};
    double scale = 1, zoom = 1, dx = 0, dy = 0;
    int tool = Move, color = 0, weight = 3, hoverTool = -1, grip = -1;
    POINT start{}, last{};
    Str label = L"ClipLite";
    HWND field = nullptr, scrollTarget = nullptr;
    std::vector<int> buttons;
    std::unique_ptr<Stitch> roll;
    int W() { return width(client(editWindow)); }
    int H() { return height(client(editWindow)); }
    void clampPan() {
        dx = min(0., max(dx, W() - canvas.source.w * zoom));
        dy = min(0., max(dy, H() - 125 * scale - canvas.source.h * zoom));
        if (canvas.source.w * zoom < W())
            dx = (W() - canvas.source.w * zoom) / 2;
        if (canvas.source.h * zoom < H() - 125 * scale)
            dy = (H() - 125 * scale - canvas.source.h * zoom) / 2;
    }
    void resize(double z) {
        if (mode != Mode::Image)
            return;
        auto p = cursor();
        ScreenToClient(editWindow, &p);
        if (p.x < 0 || p.y < 0 || p.x >= W() || p.y >= H() - 90 * scale)
            p = {W() / 2, H() / 2};
        double nz = clamp(z, .002, 10.);
        dx = p.x - (p.x - dx) * nz / zoom;
        dy = p.y - (p.y - dy) * nz / zoom;
        zoom = nz;
        clampPan();
        invalidate(editWindow);
    }
    void fit(bool wide) {
        if (mode != Mode::Image)
            return;
        double z = (W() - 36 * scale) / canvas.source.w;
        if (!wide)
            z = min(z, (H() - 130 * scale) / canvas.source.h);
        resize(z);
        dy = 0;
        clampPan();
    }
    void layout() {
        buttons.clear();
        bool image = mode == Mode::Image;
        for (int i = 0; i <= Done; i++) {
            if ((image && (i == Move || i == Scroll)) || (!image && i >= Minus && i <= Wide))
                continue;
            buttons.push_back(i);
        }
        int w = min(W() - 20, int((buttons.size() * 34 + 16) * scale)), h = int(45 * scale);
        int x = image ? (W() - w) / 2 : clamp<int>(area.right - w, 10, max(10, W() - w - 10));
        int y = H() - h - int(14 * scale);
        if (!image) {
            if (area.bottom + h + 20 * scale < H())
                y = area.bottom + 10 * scale;
            else if (area.top > h + 20 * scale)
                y = area.top - h - 10 * scale;
        }
        bar = bounds(x, y, w, h);
        if (field && IsWindowVisible(field))
            MoveWindow(field, x, y > 42 * scale ? y - 38 * scale : y + h + 4, 240 * scale, 32 * scale, TRUE);
    }
    int buttonAt(POINT p) {
        if (!PtInRect(&bar, p) || buttons.empty())
            return -1;
        int i = int((p.x - bar.left - 8 * scale) * buttons.size() / (width(bar) - 16 * scale));
        return i >= 0 && i < (int)buttons.size() ? buttons[i] : -1;
    }
    bool enabled(int i) {
        if (i == Undo)
            return !canvas.marks.empty();
        if (i == Redo)
            return !canvas.redo.empty();
        if (i == Move || i == Scroll)
            return canvas.marks.empty();
        return true;
    }
    void toolbar(Graphics &g) {
        static const int icons[] = {0xe7c2, 0xe739, 0xea3a, 0xe74a, 0xe70f, 0xe7e6, 0xe80a, 0xe8d2,
                                    0xe8fd, 0xe8ab, 0,      0xe8e4, 0xe71f, 0xe8a3, 0xe740, 0xe7c1,
                                    0xe7a7, 0xe7a6, 0xe74b, 0xe8c1, 0xe718, 0xe74e, 0xe711, 0xe73e};
        auto state = g.Save();
        g.TranslateTransform(bar.left, bar.top);
        g.ScaleTransform(scale, scale);
        float w = width(bar) / scale, step = (w - 16) / buttons.size();
        box(g, 0, 0, w, 45, 12, 0xfa1d1d20);
        for (int i = 0; i < (int)buttons.size(); i++) {
            int t = buttons[i];
            float x = 8 + i * step;
            bool sel = t == tool || t == Done;
            if (sel || t == hoverTool)
                box(g, x + 1, 6, step - 2, 33, 6, sel ? 0xff174951 : 0x28ffffff);
            if (t == Palette) {
                SolidBrush brush{Color(colors[color])};
                g.FillEllipse(&brush, x + step / 2 - 8, 14.f, 16.f, 16.f);
            } else if (t == Weight) {
                Pen pen{Color(white), float(weight)};
                g.DrawLine(&pen, x + step * .23f, 22.f, x + step * .77f, 22.f);
            } else if (t == Wide)
                text(g, L"↔", x, 0, step, 45, 19, white, 1);
            else if (t == Number)
                text(g, L"①", x, 0, step, 45, 18, white, 1);
            else if (t == Arrow)
                text(g, L"↗", x, 0, step, 45, 20, white, 1);
            else
                glyph(g, icons[t], x, 0, step, 45, min(17, int(step * .68)),
                      !enabled(t) ? 0xff79797b
                      : sel       ? teal
                                  : white);
        }
        if (hoverTool >= 0 && hoverTool <= Done && !drag) {
            Str hint = toolName(hoverTool);
            if (hoverTool == Weight)
                hint += L" " + to_wstring(weight);
            float x = clamp<float>((last.x - bar.left) / scale - 80, 0, max(0.f, w - 160)),
                  y = bar.top > 44 * scale ? -36 : 52;
            box(g, x, y, 160, 29, 7, 0xf51d1d20);
            text(g, hint, x, y, 160, 29, 12, white, 1);
        }
        g.Restore(state);
    }
    void paint(Graphics &g) {
        int w = W(), h = H();
        g.Clear(Color(0xff303034));
        if (mode == Mode::Rolling) {
            auto state = g.Save();
            g.ScaleTransform(scale, scale);
            text(g, aligned ? to_wstring(roll->full.h) + L" px" : L(L"请滚回重试", L"Scroll back"), 8, 2, 144,
                 30, 13, roll->full.h >= roll->limit() * .9 ? 0xffffb020 : white, 1);
            const wchar_t *labels[] = {autoRun ? L(L"停止", L"Stop") : L(L"自动向下", L"Auto"),
                                       L(L"换边", L"Swap"), L(L"预览", L"Preview"), L(L"完成", L"Done")};
            for (int i = 0; i < 4; i++) {
                box(g, 6 + i * 75, 35, 71, 31, 6, i == 3 ? 0xff174951 : 0x22ffffff);
                text(g, labels[i], 6 + i * 75, 35, 71, 31, 13, i == 3 ? teal : white, 1);
            }
            text(g, L(L"Esc 取消", L"Esc Cancel"), 168, 2, 130, 30, 12, white, 2);
            if (!mini) {
                auto &p = roll->full;
                float z = min(290.f / p.w, 235.f / p.h), x = (310 - p.w * z) / 2;
                drawPic(g, p, x, 76, p.w * z, p.h * z);
                Pen pen(Color(0xff41ee90), 2);
                g.DrawRectangle(&pen, x, 76 + roll->offset * z, p.w * z, roll->frameHeight * z);
            }
            g.Restore(state);
            return;
        }
        if (mode != Mode::Image) {
            drawPic(g, desktop, 0, 0, desktop.w, desktop.h);
            box(g, 0, 0, w, h, 0, 0x75000000);
            if (width(area) > 1 && height(area) > 1) {
                auto bmp = desktop.bitmap();
                Rect r(area.left, area.top, width(area), height(area));
                g.DrawImage(&bmp, r, r.X, r.Y, r.Width, r.Height, UnitPixel);
                Pen pen(Color(teal), 2);
                g.DrawRectangle(&pen, r);
                if (tool == Move) {
                    SolidBrush b{Color(white)};
                    for (int k = 0; k < 9; k++)
                        if (k != 4)
                            g.FillEllipse(&b, int(r.X + r.Width * (k % 3) / 2 - 5),
                                          int(r.Y + r.Height * (k / 3) / 2 - 5), 10, 10);
                    int y = max(4, r.Y - 33);
                    box(g, r.X, y, 135, 27, 7, 0xee1b1b1e);
                    text(g, to_wstring(r.Width) + L" × " + to_wstring(r.Height), r.X, y, 135, 27, 13, white,
                         1);
                }
            }
            if (mode == Mode::Select) {
                if (!drag) {
                    float x = w / 2 - 280 * scale, y = h - 100 * scale;
                    box(g, x, y, 560 * scale, 46 * scale, 12 * scale, 0xf71d1d20);
                    text(g,
                         longShot
                             ? L(L"框选滚动区域    避开固定栏和滚动条     Esc 取消",
                                 L"Select scroll area    Avoid fixed headers    Esc Cancel")
                             : L(L"拖动截屏    单击截取窗口     Ctrl+A 全屏     Esc 取消",
                                 L"Drag to select    Click a window    Ctrl+A Full screen    Esc Cancel"),
                         x, y, 560 * scale, 46 * scale, 14 * scale, white, 1);
                }
                return;
            }
        } else
            text(g,
                 to_wstring(canvas.source.w) + L" × " + to_wstring(canvas.source.h) + L"    ·    " +
                     to_wstring(int(zoom * 100 + .5)) + L"%",
                 0, 0, w, 40 * scale, 13 * scale, white, 1);
        auto state = g.Save();
        if (mode == Mode::Image) {
            g.SetClip(Rect(0, int(42 * scale), w, max(1, h - int(125 * scale))));
            g.TranslateTransform(dx, dy + 42 * scale);
            g.ScaleTransform(zoom, zoom);
            drawPic(g, canvas.source, 0, 0, canvas.source.w, canvas.source.h);
        } else {
            g.SetClip(Rect(area.left, area.top, width(area), height(area)));
            g.TranslateTransform(area.left, area.top);
        }
        canvas.draw(g);
        g.Restore(state);
        if (!drag)
            toolbar(g);
    }
    void selection(RECT r);
    void startRoll();
    void tick();
    void finishRoll();
    void action(int);
    void down(POINT);
    void motion(POINT);
    void up(POINT);
    void key(int);
    PointF point(POINT p) {
        float x = mode == Mode::Image ? (p.x - dx) / zoom : p.x - area.left;
        float y = mode == Mode::Image ? (p.y - dy - 42 * scale) / zoom : p.y - area.top;
        return {clamp(x, 0.f, float(canvas.source.w - 1)), clamp(y, 0.f, float(canvas.source.h - 1))};
    }
} ed;
void cancelEditor() {
    if (!editWindow)
        return;
    auto h = editWindow;
    editWindow = nullptr;
    DestroyWindow(h);
    ed = Editor{};
}
void openEditor(RECT rect) {
    editWindow = window(L"ClipLite · Editor");
    SetWindowPos(editWindow, HWND_TOPMOST, rect.left, rect.top, width(rect), height(rect), SWP_NOACTIVATE);
    SetWindowPos(editWindow, HWND_TOPMOST, rect.left, rect.top, width(rect), height(rect), SWP_NOACTIVATE);
    ed.scale = dpi(editWindow);
    ed.field = CreateWindowEx(0, L"EDIT", L"ClipLite", WS_CHILD | WS_BORDER | ES_AUTOHSCROLL, 0, 0, 1, 1,
                              editWindow, nullptr, instance, nullptr);
    SendMessage(ed.field, WM_SETFONT, (WPARAM)GetStockObject(DEFAULT_GUI_FONT), TRUE);
    ed.layout();
    show(editWindow);
}
void editor(Picture p) {
    if (!p)
        return;
    cancelEditor();
    ed.mode = Mode::Image;
    ed.canvas.source = std::move(p);
    ed.tool = Box;
    auto r = screen(cursor()).rcWork;
    int w = min(1200, width(r)), h = min(850, height(r));
    openEditor(bounds(r.left + (width(r) - w) / 2, r.top + (height(r) - h) / 2, w, h));
    ed.fit(ed.canvas.source.h > ed.canvas.source.w * 2);
}
void capture(bool scrolling) {
    if (editWindow) {
        cancelEditor();
        return;
    }
    if (sleeping || locked)
        return;
    hide(mainWindow);
    hide(menuWindow);
    closePreview();
    DwmFlush();
    ed.monitor = screen(cursor()).rcMonitor;
    ed.longShot = scrolling;
    ed.desktop = Picture::grab(ed.monitor);
    openEditor(ed.monitor);
}
void Editor::selection(RECT r) {
    if (width(r) < 2 || height(r) < 2)
        return;
    area = r;
    mode = Mode::Region;
    canvas.source = desktop.crop(r);
    layout();
    if (longShot)
        startRoll();
}
void Editor::startRoll() {
    RECT r = area;
    OffsetRect(&r, monitor.left, monitor.top);
    int w = int(310 * scale), h = int(320 * scale);
    bool left = r.left - monitor.left > w + 8, right = monitor.right - r.right > w + 8;
    if (!left && !right) {
        if (max(r.top - monitor.top, monitor.bottom - r.bottom) < 80 * scale) {
            notice(L(L"请给工具条留出空间", L"Leave room for controls"));
            longShot = false;
            return;
        }
        mini = true;
        h = int(72 * scale);
    }
    int x = right ? monitor.right - w - 4 : monitor.left + 4,
        y = !left && !right && r.top - monitor.top < 80 * scale ? monitor.bottom - h - 4 : monitor.top + 4;
    hide(editWindow);
    DwmFlush();
    Sleep(120);
    DwmFlush();
    POINT mid{(r.left + r.right) / 2, (r.top + r.bottom) / 2};
    scrollTarget = GetAncestor(WindowFromPoint(mid), GA_ROOT);
    roll = std::make_unique<Stitch>(Picture::grab(r));
    mode = Mode::Rolling;
    area = r;
    desktop = {};
    canvas = {};
    SetWindowPos(editWindow, HWND_TOPMOST, x, y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    SetTimer(editWindow, 3, 450, nullptr);
    invalidate(editWindow);
}
void Editor::tick() {
    if (mode != Mode::Rolling || sleeping || locked)
        return;
    int old = roll->offset;
    aligned = roll->append(Picture::grab(area));
    if (!aligned || (sent && roll->offset == old))
        autoRun = false;
    auto p = cursor();
    sent = false;
    if (autoRun && scrollTarget && !ctrl() && GetKeyState(VK_SHIFT) >= 0 && GetKeyState(VK_MENU) >= 0) {
        if (!PtInRect(&area, p))
            p = {(area.left + area.right) / 2, (area.top + area.bottom) / 2};
        HWND target = WindowFromPoint(p);
        if (GetAncestor(target, GA_ROOT) != scrollTarget) {
            autoRun = false;
            return;
        }
        DWORD_PTR result = 0;
        sent = SendMessageTimeout(target, WM_MOUSEWHEEL, MAKEWPARAM(0, -WHEEL_DELTA), MAKELPARAM(p.x, p.y),
                                  SMTO_ABORTIFHUNG | SMTO_BLOCK, 180, &result) != 0;
        if (!sent)
            autoRun = false;
    }
    invalidate(editWindow);
}
void Editor::finishRoll() {
    auto image = std::move(roll->full);
    editor(std::move(image));
}

void Editor::action(int t) {
    if (!enabled(t))
        return;
    if (t <= Watermark) {
        tool = t;
        if (t == Highlight)
            color = 2;
        if (tool == TextTool || tool == Watermark) {
            ShowWindow(field, SW_SHOW);
            layout();
            SetFocus(field);
            SendMessage(field, EM_SETSEL, 0, -1);
        } else {
            hide(field);
            SetFocus(editWindow);
        }
    } else
        switch (t) {
        case Palette:
            color = (color + 1) % 7;
            break;
        case Weight:
            weight = weight == 3 ? 6 : weight == 6 ? 1 : 3;
            break;
        case Minus:
            resize(zoom / 1.25);
            break;
        case Plus:
            resize(zoom * 1.25);
            break;
        case Fit:
        case Wide:
            fit(t == Wide);
            break;
        case Undo:
        case Redo:
            canvas.undo(t == Redo);
            break;
        case Scroll:
            startRoll();
            break;
        case Ocr:
            ocr(canvas.render());
            break;
        case Pin:
            stick(canvas.render());
            cancelEditor();
            return;
        case Save:
            saveImage(canvas.render());
            break;
        case Cancel:
            cancelEditor();
            return;
        case Done: {
            auto p = canvas.render();
            auto png = p.encode();
            if (Clipboard(mainWindow).put(p, png))
                cancelEditor();
            else
                notice(L(L"复制失败", L"Copy failed"));
            return;
        }
        }
    invalidate(editWindow);
}
void Editor::down(POINT p) {
    if (mode == Mode::Rolling) {
        int i = int((p.x / scale - 6) / 75);
        if (p.y < 35 * scale || p.y > 67 * scale)
            return;
        if (i == 3) {
            finishRoll();
            return;
        }
        if (i == 0) {
            autoRun = !autoRun;
            sent = false;
        }
        if (i == 1 || i == 2) {
            RECT r;
            GetWindowRect(editWindow, &r);
            int x =
                i == 1 ? (r.left <= monitor.left + 10 ? monitor.right - W() - 4 : monitor.left + 4) : r.left;
            int h = i == 2 ? int((mini ? 320 : 72) * scale) : H();
            int y = min<int>(r.top, monitor.bottom - h - 4);
            RECT q = bounds(x, y, W(), h), intersection{};
            if (!IntersectRect(&intersection, &area, &q)) {
                SetWindowPos(editWindow, HWND_TOPMOST, x, y, W(), h, SWP_NOACTIVATE);
                if (i == 2)
                    mini = !mini;
            }
        }
        invalidate(editWindow);
        return;
    }
    if (mode != Mode::Select) {
        int t = buttonAt(p);
        if (t >= 0) {
            action(t);
            return;
        }
    }
    SetFocus(editWindow);
    start = last = p;
    initial = area;
    grip = -1;
    pan = mode == Mode::Image && GetKeyState(VK_SPACE) < 0;
    if (mode == Mode::Region && tool == Move) {
        grip = 4;
        for (int k = 0; k < 9; k++)
            if (k != 4 && abs(area.left + width(area) * (k % 3) / 2 - p.x) < 10 * scale &&
                abs(area.top + height(area) * (k / 3) / 2 - p.y) < 10 * scale)
                grip = k;
        if (grip == 4 && !PtInRect(&area, p))
            return;
    } else if (mode != Mode::Select && !pan) {
        if (mode == Mode::Region && !PtInRect(&area, p))
            return;
        if (mode == Mode::Image && (p.x < dx || p.x > dx + canvas.source.w * zoom || p.y < dy + 42 * scale ||
                                    p.y > dy + 42 * scale + canvas.source.h * zoom))
            return;
        int index = 1;
        for (auto &m : canvas.marks)
            if (m.tool == Number)
                index++;
        canvas.redo.clear();
        canvas.marks.push_back({tool, index, colors[color], float(weight), value(field), {point(p)}});
    }
    drag = true;
    SetCapture(editWindow);
    invalidate(editWindow);
}
void Editor::motion(POINT p) {
    if (!drag) {
        if (mode == Mode::Select || mode == Mode::Rolling)
            return;
        int t = buttonAt(p);
        SetCursor(LoadCursor(nullptr, t >= 0 ? IDC_HAND : tool == Move ? IDC_SIZEALL : IDC_CROSS));
        if (t != hoverTool) {
            last = p;
            hoverTool = t;
            invalidate(editWindow);
        }
        return;
    }
    if (mode == Mode::Select) {
        p.x = clamp<int>(p.x, 0, W());
        p.y = clamp<int>(p.y, 0, H());
        area = {min(start.x, p.x), min(start.y, p.y), max(start.x, p.x), max(start.y, p.y)};
    } else if (pan) {
        dx += p.x - last.x;
        dy += p.y - last.y;
        clampPan();
    } else if (grip >= 0) {
        int x = p.x - start.x, y = p.y - start.y;
        area = initial;
        if (grip == 4)
            OffsetRect(&area, clamp<int>(x, -initial.left, W() - initial.right),
                       clamp<int>(y, -initial.top, H() - initial.bottom));
        else {
            if (grip % 3 == 0)
                area.left = clamp<int>(initial.left + x, 0, initial.right - 2);
            if (grip % 3 == 2)
                area.right = clamp<int>(initial.right + x, initial.left + 2, W());
            if (grip / 3 == 0)
                area.top = clamp<int>(initial.top + y, 0, initial.bottom - 2);
            if (grip / 3 == 2)
                area.bottom = clamp<int>(initial.bottom + y, initial.top + 2, H());
        }
    } else if (!canvas.marks.empty()) {
        auto &pts = canvas.marks.back().points;
        if (tool == PenTool || pts.size() == 1)
            pts.push_back(point(p));
        else
            pts.back() = point(p);
    }
    last = p;
    invalidate(editWindow);
}
void Editor::up(POINT p) {
    if (!drag)
        return;
    motion(p);
    drag = false;
    ReleaseCapture();
    if (mode == Mode::Select) {
        if (width(area) < 3 && height(area) < 3) {
            hide(editWindow);
            auto root = GetAncestor(WindowFromPoint(cursor()), GA_ROOT);
            RECT r{}, clip{};
            if (!GetWindowRect(root, &r) || !IntersectRect(&clip, &monitor, &r)) {
                cancelEditor();
                return;
            }
            OffsetRect(&clip, -monitor.left, -monitor.top);
            area = clip;
            show(editWindow);
        }
        selection(area);
    } else if (grip >= 0) {
        canvas.source = desktop.crop(area);
        layout();
    }
    invalidate(editWindow);
}
void Editor::key(int k) {
    if (k == VK_ESCAPE) {
        cancelEditor();
        return;
    }
    if (mode == Mode::Select) {
        if (ctrl() && k == 'A') {
            drag = false;
            ReleaseCapture();
            selection(client(editWindow));
            invalidate(editWindow);
        }
        return;
    }
    if (mode == Mode::Rolling) {
        if (k == VK_RETURN)
            finishRoll();
        return;
    }
    if (drag)
        return;
    if (k == VK_RETURN)
        action(Done);
    if (!ctrl())
        return;
    if (k == 'Z')
        action(GetKeyState(VK_SHIFT) < 0 ? Redo : Undo);
    if (k == 'Y')
        action(Redo);
    if (k == 'S')
        action(Save);
    if (k == '0')
        fit(false);
    if (k == VK_ADD || k == VK_OEM_PLUS)
        action(Plus);
    if (k == VK_SUBTRACT || k == VK_OEM_MINUS)
        action(Minus);
}
LRESULT editorProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    POINT p{GET_X_LPARAM(l), GET_Y_LPARAM(l)};
    switch (m) {
    case WM_PAINT: {
        Paint paint(h);
        paint.run([](Graphics &g) { ed.paint(g); });
        return 0;
    }
    case WM_TIMER:
        if (w == 3)
            ed.tick();
        return 0;
    case WM_LBUTTONDOWN:
        ed.down(p);
        return 0;
    case WM_MOUSEMOVE:
        ed.motion(p);
        return 0;
    case WM_LBUTTONUP:
        ed.up(p);
        return 0;
    case WM_CLOSE:
    case WM_RBUTTONUP:
        cancelEditor();
        return 0;
    case WM_KEYDOWN:
        ed.key(w);
        return 0;
    case WM_MOUSEWHEEL:
        if (ed.mode == Mode::Image) {
            int delta = GET_WHEEL_DELTA_WPARAM(w);
            if (ctrl())
                ed.resize(ed.zoom * pow(1.2, delta / 120.));
            else {
                ed.dy += delta;
                ed.clampPan();
                invalidate(h);
            }
        }
        return 0;
    case WM_GESTURE: {
        GESTUREINFO gi{sizeof(gi)};
        static double previous;
        if (GetGestureInfo((HGESTUREINFO)l, &gi) && gi.dwID == GID_ZOOM) {
            if (!(gi.dwFlags & GF_BEGIN) && previous > 0)
                ed.resize(ed.zoom * gi.ullArguments / previous);
            previous = gi.ullArguments;
            CloseGestureInfoHandle((HGESTUREINFO)l);
            return 0;
        }
        break;
    }
    }
    return DefWindowProc(h, m, w, l);
}
