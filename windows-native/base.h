#pragma once
#define NOMINMAX

#define _UNICODE
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <commctrl.h>
#include <commdlg.h>
#include <gdiplus.h>
#include <bcrypt.h>
#include <dwmapi.h>
#include <wtsapi32.h>
#include <uxtheme.h>
#include <psapi.h>
#include <algorithm>
#include <memory>
#include <string>
#include <vector>
#include <array>
#include <cmath>
#include <functional>
#include <map>
#include <thread>
#include <atomic>
#include "store.h"
using namespace Gdiplus;
using std::clamp;
using std::max;
using std::min;
using std::to_wstring;
Str recognize(const unsigned char *, int, int);
inline int width(RECT r) { return r.right - r.left; }
inline int height(RECT r) { return r.bottom - r.top; }
inline RECT bounds(int x, int y, int w, int h) { return {x, y, x + w, y + h}; }
inline POINT cursor() {
    POINT p;
    GetCursorPos(&p);
    return p;
}
inline MONITORINFO screen(POINT p) {
    MONITORINFO m{sizeof(m)};
    GetMonitorInfo(MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST), &m);
    return m;
}
inline Str value(HWND edit) {
    Str t(GetWindowTextLength(edit) + 1, 0);
    t.resize(GetWindowText(edit, t.data(), t.size()));
    return t;
}
inline bool validSize(int w, int h) { return w > 0 && h > 0 && Id(w) * h <= 33000000; }
struct Picture {
    int w = 0, h = 0;
    std::vector<DWORD> pixels;
    Picture() = default;
    Picture(int x, int y) : w(x), h(y) {
        if (!validSize(w, h))
            throw 2;
        pixels.resize(w * h);
    }
    explicit operator bool() const { return !pixels.empty(); }
    Bitmap bitmap() const { return Bitmap(w, h, w * 4, PixelFormat32bppARGB, (BYTE *)pixels.data()); }
    void opaque() {
        for (auto &p : pixels)
            p |= 0xff000000;
    }
    Picture crop(RECT r) const {
        if (r.left < 0 || r.top < 0 || r.right > w || r.bottom > h)
            throw 2;
        Picture copy(width(r), height(r));
        for (int i = 0; i < copy.h; i++)
            memcpy(copy.pixels.data() + i * copy.w, pixels.data() + (i + r.top) * w + r.left, copy.w * 4);
        return copy;
    }
    BITMAPINFO info() const {
        BITMAPINFO b{};
        b.bmiHeader = {sizeof(BITMAPINFOHEADER), w, -h, 1, 32, BI_RGB};
        return b;
    }
    static Picture grab(RECT r) {
        Picture p(width(r), height(r));
        auto b = p.info();
        HDC desktop = GetDC(nullptr), dc = CreateCompatibleDC(desktop);
        void *bits = nullptr;
        auto dib = CreateDIBSection(dc, &b, DIB_RGB_COLORS, &bits, nullptr, 0);
        auto prev = SelectObject(dc, dib);
        bool ok = bits && BitBlt(dc, 0, 0, p.w, p.h, desktop, r.left, r.top, SRCCOPY | CAPTUREBLT);
        if (ok) {
            GdiFlush();
            memcpy(p.pixels.data(), bits, p.pixels.size() * 4);
        }
        SelectObject(dc, prev);
        DeleteObject(dib);
        DeleteDC(dc);
        ReleaseDC(nullptr, desktop);
        if (!ok)
            throw 2;
        p.opaque();
        return p;
    }
    static Picture decode(const Bytes &bytes, int edge = 0) {
        if (bytes.empty() || bytes.size() > 20 * 1024 * 1024)
            return {};
        auto raw = SHCreateMemStream(bytes.data(), bytes.size());
        if (!raw)
            return {};
        std::unique_ptr<IStream, void (*)(IStream *)> stream(raw, [](IStream *p) { p->Release(); });
        Bitmap src(raw);
        int w = src.GetWidth(), h = src.GetHeight();
        if (!validSize(w, h))
            return {};
        double scale = edge ? min(1., double(edge) / max(w, h)) : 1.;
        Picture p(max(1, int(w * scale)), max(1, int(h * scale)));
        auto bmp = p.bitmap();
        Graphics g(&bmp);
        g.SetCompositingMode(CompositingModeSourceCopy);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        if (g.DrawImage(&src, Rect(0, 0, p.w, p.h), 0, 0, w, h, UnitPixel) != Ok)
            return {};
        return p;
    }
    Bytes encode() const {
        static const CLSID png{0x557cf406, 0x1a04, 0x11d3, {0x9a, 0x73, 0, 0, 0xf8, 0x1e, 0xf3, 0x2e}};
        IStream *raw = nullptr;
        if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &raw)))
            throw 2;
        std::unique_ptr<IStream, void (*)(IStream *)> stream(raw, [](IStream *p) { p->Release(); });
        auto bmp = bitmap();
        if (bmp.Save(raw, &png, nullptr) != Ok)
            throw 2;
        STATSTG st{};
        if (FAILED(raw->Stat(&st, STATFLAG_NONAME)))
            throw 2;
        Bytes data(st.cbSize.LowPart);
        ULONG n = 0;
        if (FAILED(raw->Seek({}, STREAM_SEEK_SET, nullptr)) ||
            FAILED(raw->Read(data.data(), data.size(), &n)) || n != data.size())
            throw 2;
        return data;
    }
};
struct Stitch {
    Picture full;
    int offset = 0, frameHeight;
    explicit Stitch(Picture p) : full(std::move(p)), frameHeight(full.h) {}
    int limit() const { return min(32760, 33000000 / full.w); }
    bool append(const Picture &p) {
        int w = p.w, h = p.h;
        if (w != full.w || h != frameHeight)
            return false;
        if (std::equal(p.pixels.begin(), p.pixels.end(), full.pixels.begin() + offset * w))
            return true;
        // Compare informative tiles rather than the whole viewport. A fixed banner can
        // obscure a minority of tiles while the document still moves underneath it.
        int best = 0, score = -1;
        for (int d = -h * 3 / 4; d <= h * 3 / 4; d++) {
            int matches = 0, changed = 0;
            const int overlap = h - abs(d);
            for (int k = 0; k < 64 && changed <= 220; k++) {
                int y = max(0, -d) + (2 * k + 1) * overlap / 128;
                for (int j = 0; j < 12; j++) {
                    int err = 0, lo = 255, hi = 0;
                    for (int i = 0; i < 8; i++) {
                        int x = (j * 8 + i) * w / 96;
                        DWORD a = p.pixels[y * w + x], b = full.pixels[(offset + y + d) * w + x];
                        int c = a & 255;
                        lo = min(lo, c);
                        hi = max(hi, c);
                        err += max({abs(c - int(b & 255)), abs(int(a >> 8 & 255) - int(b >> 8 & 255)),
                                    abs(int(a >> 16 & 255) - int(b >> 16 & 255))});
                    }
                    if (err > 40)
                        changed++;
                    else if (hi - lo > 20 ||
                             (y > 0 && p.pixels[y * w + j * w / 12] != p.pixels[(y - 1) * w + j * w / 12]))
                        matches++;
                }
            }
            if (!d && !changed) {
                best = 0;
                score = 1;
                break;
            }
            if (matches < 8 || changed > 220 || matches * 3 < changed)
                continue;
            int quality = matches * 1000 / (matches + changed + 8);
            if (quality > score || (quality == score && abs(d) < abs(best))) {
                best = d;
                score = quality;
            }
        }
        if (score < 0)
            return false;
        int next = offset + best, top = max(0, -next), bottom = max(0, next + h - full.h);
        if (full.h + top + bottom > limit())
            return false;
        if (top)
            full.pixels.insert(full.pixels.begin(), p.pixels.begin(), p.pixels.begin() + top * w);
        // When a fixed obstruction in the lower half has scrolled clear, recover
        // the previously hidden rows from the upper portion of the new viewport.
        if (bottom && best > 0) {
            for (int y = max(0, h / 2 - best); y < min(h - best, h * 3 / 5); ++y) {
                auto src = p.pixels.data() + y * w;
                auto dst = full.pixels.data() + (next + y) * w;
                int mismatch = 0;
                for (int x = 0; x < w; x += 4)
                    mismatch += dst[x] != src[x];
                if (mismatch > w / 48)
                    std::copy_n(src, w, dst);
            }
        }
        if (bottom)
            full.pixels.insert(full.pixels.end(), p.pixels.end() - bottom * w, p.pixels.end());
        full.h += top + bottom;
        offset = next + top;
        return true;
    }
};
struct Clipboard {
    bool opened;
    Clipboard(HWND owner) : opened(OpenClipboard(owner)) {}
    ~Clipboard() {
        if (opened)
            CloseClipboard();
    }
    static UINT png() {
        static UINT f = RegisterClipboardFormat(L"PNG");
        return f;
    }
    static bool allowed() {
        if (IsClipboardFormatAvailable(CF_HDROP))
            return false;
        for (auto n : {L"ExcludeClipboardContentFromMonitorProcessing", L"CanIncludeInClipboardHistory",
                       L"ClipboardViewerIgnore", L"DisableClipboardHistory"})
            if (IsClipboardFormatAvailable(RegisterClipboardFormat(n)))
                return false;
        return true;
    }
    static Str text() {
        auto h = GetClipboardData(CF_UNICODETEXT);
        if (!h)
            return {};
        auto p = (const wchar_t *)GlobalLock(h);
        if (!p)
            return {};
        auto n = wcsnlen(p, min<size_t>(1048577, GlobalSize(h) / 2));
        Str s(p, n);
        GlobalUnlock(h);
        return s;
    }
    static Picture picture() {
        if (IsClipboardFormatAvailable(png())) {
            auto h = GetClipboardData(png());
            auto n = GlobalSize(h);
            if (n > 20 * 1024 * 1024)
                return {};
            if (auto p = (BYTE *)GlobalLock(h)) {
                Bytes b(p, p + n);
                GlobalUnlock(h);
                return Picture::decode(b);
            }
        }
        auto bm = (HBITMAP)GetClipboardData(CF_BITMAP);
        BITMAP info{};
        if (!bm || !GetObject(bm, sizeof(info), &info) || !validSize(info.bmWidth, info.bmHeight))
            return {};
        Picture p(info.bmWidth, info.bmHeight);
        auto b = p.info();
        HDC dc = GetDC(nullptr);
        int n = GetDIBits(dc, bm, 0, p.h, p.pixels.data(), &b, DIB_RGB_COLORS);
        ReleaseDC(nullptr, dc);
        if (n != p.h)
            return {};
        p.opaque();
        return p;
    }
    static bool send(UINT type, const void *data, size_t size, bool reset) {
        auto block = GlobalAlloc(GMEM_MOVEABLE, size);
        auto ptr = GlobalLock(block);
        if (!ptr) {
            GlobalFree(block);
            return false;
        }
        memcpy(ptr, data, size);
        GlobalUnlock(block);
        if ((reset && !EmptyClipboard()) || !SetClipboardData(type, block)) {
            GlobalFree(block);
            return false;
        }
        return true;
    }
    bool put(const Str &s) {
        return opened && !s.empty() && send(CF_UNICODETEXT, s.c_str(), (s.size() + 1) * 2, true);
    }
    bool put(const Picture &p, const Bytes &bytes) {
        if (!opened || !p)
            return false;
        auto info = p.info();
        Bytes b(sizeof(BITMAPINFOHEADER) + p.w * p.h * 4);
        memcpy(b.data(), &info, sizeof(BITMAPINFOHEADER));
        memcpy(b.data() + sizeof(BITMAPINFOHEADER), p.pixels.data(), p.w * p.h * 4);
        if (!send(CF_DIB, b.data(), b.size(), true))
            return false;
        if (!bytes.empty())
            send(png(), bytes.data(), bytes.size(), false);
        return true;
    }
};
