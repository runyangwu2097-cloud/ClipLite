#pragma once
#include "base.h"

constexpr UINT TrayMsg = WM_APP + 1, OcrMsg = WM_APP + 2, PickMsg = WM_APP + 3;
constexpr wchar_t ClassName[] = L"ClipLite.Native.Window";
HINSTANCE instance;
HWND mainWindow, menuWindow, settingsWindow, editWindow, query, viewWindow, viewerText;
HWND fromWindow;
DWORD fromPid, sequence, pasteSequence;
Store store;
Str folder, config;
int language = 0;
bool english = false, paused = true, locked = false, sleeping = false, testing = false, modal = false;
bool active() { return !locked && !sleeping && !paused && !modal; }
const wchar_t *L(const wchar_t *cn, const wchar_t *en) { return english ? en : cn; }
Str keys = L"VAX";
std::vector<wchar_t> registered;
NOTIFYICONDATA tray{};
HICON icon;
HFONT editFont, formFont;
ULONG_PTR graphicsToken;
std::thread ocrThread;
std::atomic_bool recognizing = false;
std::map<Id, Picture> thumbs;
std::map<HWND, Picture> stickers;
std::vector<HWND> stickerOrder;
int page = 0, selected = 0, first = 0, category = 0, hover = -1, menuHover = -1;
std::vector<Row> rows;
bool dark = true, transparent = true, watching = false;
DWORD ink, muted, inset, accent, surface;
HBRUSH inputBrush = nullptr;
constexpr DWORD white = 0xfff6f7fa, teal = 0xff5de9f0;
void notice(const Str &msg) {
    if (testing)
        return;
    tray.uFlags = NIF_INFO;
    tray.dwInfoFlags = NIIF_INFO;
    wcscpy_s(tray.szInfoTitle, L"ClipLite");
    wcsncpy_s(tray.szInfo, msg.c_str(), _TRUNCATE);
    Shell_NotifyIcon(NIM_MODIFY, &tray);
}
void status() {
    tray.uFlags = NIF_TIP;
    wcscpy_s(tray.szTip, paused ? L(L"ClipLite · 已暂停", L"ClipLite · Paused") : L"ClipLite");
    if (!testing)
        Shell_NotifyIcon(NIM_MODIFY, &tray);
}
int setting(const wchar_t *key, int fallback) {
    return GetPrivateProfileInt(L"ClipLite", key, fallback, config.c_str());
}
void save(const wchar_t *k, const Str &s) {
    if (!WritePrivateProfileString(L"ClipLite", k, s.c_str(), config.c_str()))
        throw 1;
}
void setPause(bool v) {
    if (v)
        paused = true;
    save(L"enabled", v ? L"0" : L"1");
    paused = v;
    sequence = GetClipboardSequenceNumber();
    status();
}
void locale() {
    english = language == 2 || (!language && PRIMARYLANGID(GetUserDefaultUILanguage()) != LANG_CHINESE);
}
void load() {
    language = clamp(setting(L"lang", 0), 0, 2);
    locale();
    paused = !setting(L"enabled", 0);
    wchar_t k[8];
    GetPrivateProfileString(L"ClipLite", L"keys", L"VAX", k, 8, config.c_str());
    if (wcslen(k) == 3)
        keys = k;
    auto &v = store.limits;
    v.count[0] = clamp(setting(L"text", 1000), 1, 10000);
    v.count[1] = clamp(setting(L"images", 100), 1, 10000);
    v.days[0] = clamp(setting(L"days", 30), 1, 10000);
    v.days[1] = clamp(setting(L"imageDays", 3), 1, 10000);
    v.mb = clamp(setting(L"mb", 200), 1, 10000);
}
Str keyName(wchar_t c) {
    if (c == '-')
        return L(L"关闭", L"Disabled");
    return Str(c >= 'a' ? L"Ctrl+Shift+" : L"Ctrl+Alt+") + wchar_t(towupper(c));
}
bool hasKey(wchar_t c) { return std::find(registered.begin(), registered.end(), c) != registered.end(); }
bool applyKeys(const Str &proposal, bool startup = false) {
    std::vector<wchar_t> add;
    for (auto c : proposal) {
        if (c == '-')
            continue;
        bool duplicate = std::count(proposal.begin(), proposal.end(), c) > 1;
        if (!duplicate && hasKey(c))
            continue;
        if (!duplicate &&
            RegisterHotKey(mainWindow, c, MOD_CONTROL | MOD_NOREPEAT | (c >= 'a' ? MOD_SHIFT : MOD_ALT),
                           towupper(c))) {
            add.push_back(c);
            continue;
        }
        if (startup) {
            notice(keyName(c) + L(L" 已被占用", L" unavailable"));
            continue;
        }
        for (auto k : add)
            UnregisterHotKey(mainWindow, k);
        return false;
    }
    for (auto c : registered)
        if (proposal.find(c) == Str::npos)
            UnregisterHotKey(mainWindow, c);
    std::erase_if(registered, [&](auto c) { return proposal.find(c) == Str::npos; });
    registered.insert(registered.end(), add.begin(), add.end());
    keys = proposal;
    return true;
}
DWORD reg(const wchar_t *name, DWORD fallback) {
    DWORD v, size = 4;
    return RegGetValue(HKEY_CURRENT_USER,
                       L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", name,
                       RRF_RT_REG_DWORD, nullptr, &v, &size)
               ? fallback
               : v;
}
COLORREF rgb(DWORD c) { return RGB((c >> 16) & 255, (c >> 8) & 255, c & 255); }
void theme() {
    HIGHCONTRAST hc{sizeof(hc)};
    SystemParametersInfo(SPI_GETHIGHCONTRAST, sizeof(hc), &hc, 0);
    dark = !reg(L"AppsUseLightTheme", 1);
    transparent = reg(L"EnableTransparency", 1) && !(hc.dwFlags & HCF_HIGHCONTRASTON);
    ink = dark ? 0xfff4f5f7 : 0xff202126;
    muted = dark ? 0xffd2d5de : 0xff50535d;
    inset = dark ? 0x1bffffff : 0x130e1524;
    surface = dark ? 0xff26272c : 0xfff6f7fa;
    DWORD color = 0xff0088ff;
    BOOL opaque;
    DwmGetColorizationColor(&color, &opaque);
    accent = (color & 0xffffff) | (dark ? 0x80000000 : 0x38000000);
    if (inputBrush)
        DeleteObject(inputBrush);
    inputBrush = CreateSolidBrush(rgb(surface));
}
bool glass(HWND h) {
    int d = dark, r = 2;
    DwmSetWindowAttribute(h, 20, &d, 4);
    DwmSetWindowAttribute(h, 33, &r, 4);
    struct Policy {
        int state, flags;
        DWORD tint;
        int animation;
    } policy{transparent ? 4 : 0, 2, dark ? 0xad262322u : 0xc5fff9f9u, 0};
    struct Data {
        int attr;
        void *ptr;
        size_t size;
    } data{19, &policy, sizeof(policy)};
    using Set = BOOL(WINAPI *)(HWND, Data *);
    static auto set = reinterpret_cast<Set>(
        GetProcAddress(GetModuleHandle(L"user32.dll"), "SetWindowCompositionAttribute"));
    return set && set(h, &data) && transparent;
}
double dpi(HWND h) { return GetDpiForWindow(h) / 96.; }
void invalidate(HWND h) {
    if (h)
        InvalidateRect(h, nullptr, FALSE);
}
void hide(HWND h) {
    if (h)
        ShowWindow(h, SW_HIDE);
}
bool visible(HWND h) { return h && IsWindowVisible(h); }
bool ctrl() { return GetKeyState(VK_CONTROL) < 0; }
RECT client(HWND h) {
    RECT r{};
    GetClientRect(h, &r);
    return r;
}
HWND window(const wchar_t *title, DWORD style = WS_POPUP | WS_CLIPCHILDREN,
            DWORD ex = WS_EX_TOOLWINDOW | WS_EX_TOPMOST) {
    auto h = CreateWindowEx(ex, ClassName, title, style, 0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
    if (!h)
        throw 1;
    return h;
}
void place(HWND h, int w, int height, bool trayMenu = false) {
    auto p = cursor();
    auto area = screen(p).rcWork;
    for (int n = 0; n < 2; n++) {
        int W = lround(w * dpi(h)), H = lround(height * dpi(h));
        int x = (area.left + area.right - W) / 2, y = (area.top + area.bottom - H) / 2;
        if (trayMenu) {
            x = clamp<int>(p.x - W / 2, area.left + 4, max<int>(area.left + 4, area.right - W - 4));
            y = clamp<int>(p.y + H + 6 < area.bottom ? p.y + 4 : p.y - H - 4, area.top + 4,
                           max<int>(area.top + 4, area.bottom - H - 4));
        }
        SetWindowPos(h, HWND_TOPMOST, x, y, W, H, SWP_NOACTIVATE);
    }
}
void show(HWND h) {
    SetWindowPos(h, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
    SetForegroundWindow(h);
    SetFocus(h);
    invalidate(h);
}

void box(Graphics &g, float x, float y, float w, float h, float r, DWORD color) {
    SolidBrush b{Color(color)};
    if (r <= 0) {
        g.FillRectangle(&b, x, y, w, h);
        return;
    }
    GraphicsPath p;
    float d = 2 * r;
    p.AddArc(x, y, d, d, 180, 90);
    p.AddArc(x + w - d, y, d, d, 270, 90);
    p.AddArc(x + w - d, y + h - d, d, d, 0, 90);
    p.AddArc(x, y + h - d, d, d, 90, 90);
    p.CloseFigure();
    g.FillPath(&b, &p);
}
void text(Graphics &g, const Str &s, float x, float y, float w, float h, float size, DWORD color,
          int align = 0, bool symbol = false, bool bold = false) {
    bool cjk = false;
    if (!symbol)
        for (auto ch : s)
            if (ch >= 0x2e80 && ch <= 0xffef) {
                cjk = true;
                break;
            }
    const wchar_t *face = symbol ? L"Segoe Fluent Icons"
                          : cjk  ? L"Microsoft YaHei UI"
                                 : (!bold && size >= 13 ? L"Segoe UI Semibold" : L"Segoe UI");
    Font font(face, size, bold ? FontStyleBold : FontStyleRegular, UnitPixel);
    auto previous = g.GetTextRenderingHint();
    if (cjk)
        g.SetTextRenderingHint(TextRenderingHintAntiAlias);
    StringFormat fmt;
    fmt.SetLineAlignment(StringAlignmentCenter);
    fmt.SetAlignment(StringAlignment(align));
    fmt.SetFormatFlags(StringFormatFlagsNoWrap);
    fmt.SetTrimming(StringTrimmingEllipsisCharacter);
    SolidBrush brush{Color(color)};
    g.DrawString(s.c_str(), s.size(), &font, RectF(x, y, w, h), &fmt, &brush);
    // Boost antialiased edge coverage on translucent surfaces, without
    // shifting glyphs or switching regular Chinese text to full bold.
    if (cjk && !bold && size <= 16 && (color >> 24) == 255) {
        SolidBrush edge(Color((color & 0xffffffu) | 0x90000000u));
        g.DrawString(s.c_str(), s.size(), &font, RectF(x, y, w, h), &fmt, &edge);
    }
    if (cjk)
        g.SetTextRenderingHint(previous);
}
void glyph(Graphics &g, wchar_t c, int x, int y, int w, int h, int size, DWORD color) {
    text(g, Str(1, c), x, y, w, h, size, color, 1, true);
}
DWORD brand() { return dark ? 0xff6beace : 0xff005f6e; }
void backdrop(Graphics &g, bool enabled) {
    g.Clear(Color(enabled ? (dark ? 0x29282a32 : 0x39ffffff) : surface));
}
bool formGlass = false, viewGlass = false;
// Compact line icons in logical pixels, independent of the installed symbol font.
void captureIcon(Graphics &g, int x, int y, bool scrolling, DWORD color) {
    Pen p(Color(color), 1.45f);
    p.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
    for (int a : {-1, 1})
        for (int b : {-1, 1}) {
            g.DrawLine(&p, x + 7 * a, y + 6 * b, x + 4 * a, y + 6 * b);
            g.DrawLine(&p, x + 7 * a, y + 6 * b, x + 7 * a, y + 3 * b);
        }
    if (scrolling) {
        g.DrawLine(&p, x, y - 5, x, y + 5);
        for (int a : {-1, 1})
            for (int b : {-1, 1})
                g.DrawLine(&p, x, y + b * 5, x + a * 2, y + b * 3);
    } else
        g.DrawEllipse(&p, x - 3, y - 3, 6, 6);
}
void zoomIcon(Graphics &g, int x, int y, int action) {
    Pen p(Color(ink), 1.5f);
    p.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
    if (action < 2) {
        g.DrawEllipse(&p, x - 8, y - 8, 12, 12);
        g.DrawLine(&p, x + 3, y + 3, x + 8, y + 8);
        g.DrawLine(&p, x - 5, y - 2, x + 1, y - 2);
        if (action)
            g.DrawLine(&p, x - 2, y - 5, x - 2, y + 1);
    } else if (action == 2) {
        for (int a : {-1, 1}) {
            g.DrawLine(&p, x + a * 2, y + a * 2, x + a * 7, y + a * 7);
            g.DrawLine(&p, x + a * 7, y + a * 7, x + a * 7, y + a * 2);
            g.DrawLine(&p, x + a * 7, y + a * 7, x + a * 2, y + a * 7);
        }
    } else
        for (int a : {-1, 1})
            g.DrawLine(&p, x - 6, y - 6 * a, x + 6, y + 6 * a);
}
void drawPic(Graphics &g, const Picture &p, float x, float y, float w, float h) {
    if (!p)
        return;
    auto b = p.bitmap();
    g.DrawImage(&b, RectF(x, y, w, h), 0, 0, float(p.w), float(p.h), UnitPixel);
}
struct Paint {
    HWND h;
    PAINTSTRUCT ps{};
    HDC dc;
    HPAINTBUFFER buf = nullptr;
    int w, hgt;
    Paint(HWND hwnd) : h(hwnd) {
        dc = BeginPaint(h, &ps);
        auto r = client(h);
        w = width(r);
        hgt = height(r);
    }
    ~Paint() {
        if (buf)
            EndBufferedPaint(buf, TRUE);
        EndPaint(h, &ps);
    }
    template <class F> void run(F paint) {
        RECT r = client(h);
        HDC mem;
        buf = BeginBufferedPaint(dc, &r, BPBF_TOPDOWNDIB, nullptr, &mem);
        RGBQUAD *bits = nullptr;
        int stride = 0;
        if (!buf || FAILED(GetBufferedPaintBits(buf, &bits, &stride)))
            return;
        Bitmap b(w, hgt, stride * 4, PixelFormat32bppPARGB, (BYTE *)bits);
        Graphics g(&b);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        paint(g);
    }
};
void menuAction(int);
void settings(bool);
void capture(bool);
void preview(int);
void closePreview();
void editor(Picture);
void stick(Picture);
void ocr(Picture);
void saveImage(const Picture &);
void cancelEditor();
LRESULT editorProc(HWND, UINT, WPARAM, LPARAM);
LRESULT settingsProc(HWND, UINT, WPARAM, LPARAM);
LRESULT viewProc(HWND, UINT, WPARAM, LPARAM);
