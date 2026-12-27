#pragma once
#include "history.h"
Picture previewImage;
int previewHover = -1;
POINT panAt{};
int previewAction(HWND h, LPARAM l) {
    double s = dpi(h);
    int x = GET_X_LPARAM(l) / s - (width(client(h)) / s - 172), y = GET_Y_LPARAM(l) / s;
    return x >= 0 && x < 160 && y >= 7 && y <= 45 && (previewImage || x >= 120) ? x / 40 : -1;
}
double previewScale = 1, previewY = 0, previewX = 0;
void fitView(bool fit = false) {
    auto &p = previewImage;
    if (!p)
        return;
    auto r = client(viewWindow);
    double s = dpi(viewWindow);
    previewScale = min(3. * s, (width(r) - 24 * s) / p.w);
    if (fit || p.h <= p.w * 2)
        previewScale = min(previewScale, (height(r) - 64 * s) / p.h);
    previewX = previewY = 0;
}
HFONT previewFont;
void layoutViewer(HWND h, int d) {
    auto px = [d](int n) { return MulDiv(n, d, 96); };
    auto rc = client(h);
    auto next = CreateFont(-px(17), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0,
                           english ? L"Segoe UI" : L"Microsoft YaHei UI");
    if (next) {
        SendMessage(viewerText, WM_SETFONT, (WPARAM)next, FALSE);
        if (previewFont)
            DeleteObject(previewFont);
        previewFont = next;
    }
    MoveWindow(viewerText, px(20), px(58), width(rc) - px(40), height(rc) - px(78), TRUE);
}
void fillPreview() {
    auto &r = rows[selected];
    previewImage = {};
    hide(viewerText);
    if (r.image) {
        previewImage = Picture::decode(store.picture(r.id));
        fitView();
    } else {
        SetWindowText(viewerText, store.read(r.id).c_str());

        ShowWindow(viewerText, SW_SHOW);
        SendMessage(viewerText, EM_SETSEL, 0, 0);
    }
    SetWindowText(viewWindow, (to_wstring(selected + 1) + L" / " + to_wstring(nRows()) +
                               L(L"    ↑ ↓ 切换    空格返回", L"    ↑ ↓ Navigate    Space to return"))
                                  .c_str());
    invalidate(viewWindow);
}
void preview(int index) {
    if (index >= nRows() || viewWindow)
        return;
    selected = index;
    hide(mainWindow);
    viewWindow = window(L"ClipLite");
    auto work = screen(cursor()).rcWork;
    SetWindowPos(viewWindow, HWND_TOPMOST, work.left + width(work) * .07, work.top + height(work) * .06,
                 width(work) * .86, height(work) * .88, SWP_NOACTIVATE);
    viewGlass = glass(viewWindow);
    previewHover = -1;
    viewerText = CreateWindowEx(0, L"EDIT", L"", WS_CHILD | WS_VSCROLL | ES_MULTILINE | ES_READONLY, 0, 0, 1,
                                1, viewWindow, nullptr, instance, nullptr);
    layoutViewer(viewWindow, GetDpiForWindow(viewWindow));
    fillPreview();
    show(viewWindow);
}
void closePreview() {
    if (viewWindow)
        DestroyWindow(viewWindow);
}
bool previewKey(int k) {
    if (k == VK_ESCAPE || k == VK_SPACE) {
        closePreview();
        if (!locked) {
            show(mainWindow);
            SetFocus(query);
            selectRow(selected);
        }
        return true;
    }
    if (k == VK_UP || k == VK_DOWN) {
        selected = clamp(selected + (k == VK_UP ? -1 : 1), 0, nRows() - 1);
        fillPreview();
        return true;
    }
    if (!previewImage || !ctrl())
        return false;
    if (k == '0')
        fitView(true);
    else if (k == VK_OEM_PLUS || k == VK_ADD)
        previewScale = min(10., previewScale * 1.2);
    else if (k == VK_OEM_MINUS || k == VK_SUBTRACT)
        previewScale = max(.005, previewScale / 1.2);
    else
        return false;
    invalidate(viewWindow);
    return true;
}
LRESULT viewProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_DESTROY) {
        if (previewFont) {
            DeleteObject(previewFont);
            previewFont = nullptr;
        }
        viewWindow = viewerText = nullptr;
        previewImage = {};
        return 0;
    }
    if (m == WM_DPICHANGED && viewerText) {
        RECT r = *reinterpret_cast<RECT *>(l);
        MONITORINFO info{sizeof(info)};
        GetMonitorInfo(MonitorFromRect(&r, MONITOR_DEFAULTTONEAREST), &info);
        auto work = info.rcWork;
        int vw = width(work) * .86, ht = height(work) * .88;
        SetWindowPos(h, nullptr, clamp<LONG>(r.left, work.left, work.right - vw),
                     clamp<LONG>(r.top, work.top, work.bottom - ht), vw, ht, SWP_NOZORDER | SWP_NOACTIVATE);
        layoutViewer(h, LOWORD(w));
        invalidate(h);
        return 0;
    }
    if (m == WM_CTLCOLORSTATIC) {
        SetTextColor((HDC)w, rgb(ink));
        SetBkColor((HDC)w, rgb(surface));
        return (LRESULT)inputBrush;
    }
    if (m == WM_LBUTTONDOWN) {
        auto i = previewAction(h, l);
        if (i == 3) {
            previewKey(VK_ESCAPE);
            return 0;
        }
        if (i >= 0) {
            if (i == 2)
                fitView(true);
            else
                previewScale = clamp(previewScale * (i ? 1.2 : 1 / 1.2), .005, 10.);
            invalidate(h);
            return 0;
        }
        if (GET_Y_LPARAM(l) < 50 * dpi(h))
            return SendMessage(h, WM_NCLBUTTONDOWN, HTCAPTION, l);
        if (previewImage) {
            panAt = cursor();
            SetCapture(h);
        }
        return 0;
    }
    if (m == WM_LBUTTONUP && GetCapture() == h)
        ReleaseCapture();
    if (m == WM_MOUSELEAVE) {
        previewHover = -1;
        invalidate(h);
    }
    if (m == WM_MOUSEMOVE) {
        TRACKMOUSEEVENT t{sizeof(t), TME_LEAVE, h, 0};
        TrackMouseEvent(&t);
        if (GetCapture() == h) {
            auto pt = cursor();
            previewX += panAt.x - pt.x;
            previewY += panAt.y - pt.y;
            panAt = pt;
            invalidate(h);
        }
        int i = previewAction(h, l);
        if (i != previewHover) {
            previewHover = i;
            invalidate(h);
        }
        if (i >= 0)
            SetCursor(LoadCursor(nullptr, IDC_HAND));
    }
    if (m == WM_MOUSEWHEEL && previewImage) {
        int d = GET_WHEEL_DELTA_WPARAM(w);
        if (ctrl())
            previewKey(d > 0 ? VK_ADD : VK_SUBTRACT);
        else if (w & MK_SHIFT)
            previewX -= d;
        else
            previewY -= d;
        invalidate(h);
        return 0;
    }
    if (m == WM_PAINT) {
        Paint p(h);
        p.run([&](Graphics &g) {
            backdrop(g, viewGlass);
            float s = dpi(h);
            g.ScaleTransform(s, s);
            int a = p.w / s;
            Str title = previewImage ? to_wstring(previewImage.w) + L" × " + to_wstring(previewImage.h) +
                                           L" px    " + to_wstring(lround(100 * previewScale)) + L"%"
                                     : L(L"文本预览", L"Text preview");
            text(g, title, 20, 0, a - 212, 52, 14, ink);

            for (int i = previewImage ? 0 : 3; i < 4; i++) {
                int x = a - 172 + i * 40;
                if (i == previewHover)
                    box(g, x, 10, 32, 32, 7, inset);
                zoomIcon(g, x + 16, 26, i);
            }
            if (!previewImage) {
                box(g, 12, 50, a - 24, p.hgt / s - 62, 10, surface);
                return;
            }
            g.ResetTransform();
            double W = previewImage.w * previewScale, H = previewImage.h * previewScale;
            double vw = p.w - 24 * s, vh = p.hgt - 64 * s;
            previewY = clamp(previewY, 0., max(0., H - vh));
            previewX = clamp(previewX, 0., max(0., W - vw));
            g.SetClip(RectF(12 * s, 52 * s, vw, vh));
            drawPic(g, previewImage, 12 * s + max(0., (vw - W) / 2) - previewX,
                    52 * s + max(0., (vh - H) / 2) - previewY, W, H);
            if (H > vh)
                box(g, p.w - 17 * s, 52 * s + previewY * vh / H, 4 * s, vh * vh / H, 2 * s, 0x88888888);
        });
        return 0;
    }
    return DefWindowProc(h, m, w, l);
}
void stick(Picture p) {
    if (!p)
        return;
    if (stickerOrder.size() >= 3)
        DestroyWindow(stickerOrder.front());
    auto h = window(L(L"贴图 · 双击关闭", L"Double-click to close"), WS_POPUP | WS_THICKFRAME);
    double scale = min({1., 540. / p.w, 660. / p.h});
    place(h, max(60, int(p.w * scale)), max(50, int(p.h * scale)));
    stickers.emplace(h, std::move(p));
    stickerOrder.push_back(h);
    show(h);
}
LRESULT stickerProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_LBUTTONDBLCLK || m == WM_RBUTTONUP || (m == WM_KEYDOWN && w == VK_ESCAPE)) {
        DestroyWindow(h);
        return 0;
    }
    if (m == WM_LBUTTONDOWN) {
        ReleaseCapture();
        SendMessage(h, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        return 0;
    }
    if (m == WM_DESTROY) {
        stickers.erase(h);
        std::erase(stickerOrder, h);
        return 0;
    }
    if (m == WM_PAINT) {
        Paint p(h);
        p.run([&](Graphics &g) {
            g.Clear(Color(0xff25252a));
            auto &a = stickers.at(h);
            float z = min(float(p.w) / a.w, float(p.hgt) / a.h);
            drawPic(g, a, (p.w - a.w * z) / 2, (p.hgt - a.h * z) / 2, a.w * z, a.h * z);
        });
        return 0;
    }
    return DefWindowProc(h, m, w, l);
}
void ocr(Picture p) {
    if (recognizing || !p)
        return;
    if (ocrThread.joinable())
        ocrThread.join();
    recognizing = true;
    auto seq = GetClipboardSequenceNumber();
    ocrThread = std::thread([pic = std::move(p), seq] {
        Str result;
        try {
            result = recognize((BYTE *)pic.pixels.data(), pic.w, pic.h);
        } catch (...) {
        }
        auto s = new Str(std::move(result));
        if (!PostMessage(mainWindow, OcrMsg, seq, (LPARAM)s))
            delete s;
    });
}
void saveImage(const Picture &p) {
    wchar_t name[MAX_PATH] = L"ClipLite.png";
    OPENFILENAME info{sizeof(info)};
    info.hwndOwner = editWindow;
    info.lpstrFile = name;
    info.nMaxFile = MAX_PATH;
    info.lpstrFilter = L"PNG\0*.png\0\0";
    info.lpstrDefExt = L"png";
    info.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
    if (GetSaveFileName(&info)) {
        auto bytes = p.encode();
        HANDLE file =
            CreateFile(name, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file == INVALID_HANDLE_VALUE)
            throw 2;
        DWORD n = 0;
        bool ok = WriteFile(file, bytes.data(), bytes.size(), &n, nullptr);
        CloseHandle(file);
        if (!ok || n != bytes.size())
            throw 2;
    }
}
