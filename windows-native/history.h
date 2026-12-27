#pragma once
#include "ui.h"
bool glassPanel = false, glassMenu = false;
int nRows() { return min(20, (int)rows.size()); }
void selectRow(int i) {
    selected = clamp(i, 0, max(0, nRows() - 1));
    first = clamp(first, max(0, selected - 6), selected);
    first = min(first, max(0, nRows() - 7));
    invalidate(mainWindow);
}
void refresh(int i = 0) {
    auto s = value(query);
    rows = store.find(s, category, page);
    if (page && rows.empty()) {
        page = 0;
        rows = store.find(s, category);
    }
    selectRow(i);
}
void turn(int d) {
    if ((d < 0 && !page) || (d > 0 && rows.size() <= 20))
        return;
    page += d;
    first = 0;
    refresh(d < 0 ? 19 : 0);
}
Str timeLabel(Id stamp) {
    ULARGE_INTEGER u;
    u.QuadPart = stamp * 10000;
    FILETIME t{u.LowPart, u.HighPart}, local;
    SYSTEMTIME s{};
    FileTimeToLocalFileTime(&t, &local);
    FileTimeToSystemTime(&local, &s);
    wchar_t buf[32];
    swprintf_s(buf, L"%02d-%02d %02d:%02d", s.wMonth, s.wDay, s.wHour, s.wMinute);
    return buf;
}
int hit(int x, int y) {
    if (y < 62 && x >= 452 && x < 542)
        return 30 + (x - 452) / 30;
    if (y >= 70 && y < 100 && x >= 15 && x < 545)
        return 40 + (x - 15) / 106;
    if (y >= 108 && y < 395 && x >= 10 && x < 550) {
        int i = first + (y - 108) / 41;
        if (i < nRows())
            return i;
    }
    if (y >= 398 && x >= 488)
        return x < 518 ? 51 : 52;
    return -1;
}
void drawHistory(Graphics &g) {
    g.Clear(Color(glassPanel ? (dark ? 0x29282a32 : 0x39ffffff) : surface));
    glyph(g, 0xe721, 16, 0, 30, 62, 20, muted);
    if (paused)
        text(g, L(L"已暂停", L"Paused"), 387, 0, 60, 62, 12, muted, 2);

    for (int i = 0; i < 3; i++) {
        if (hover == 30 + i)
            box(g, 452 + i * 30, 16, 30, 30, 7, inset);
        if (i < 2)
            captureIcon(g, 467 + 30 * i, 31, i == 1, muted);
        else
            glyph(g, 0xe713, 512, 16, 30, 30, 16, muted);
    }
    box(g, 17, 61, 526, 1, 0, inset);
    box(g, 15, 70, 530, 30, 8, inset);
    const wchar_t *labels[] = {L(L"全部", L"All"), L(L"已固定", L"Pinned"), L(L"文字", L"Text"),
                               L(L"图片", L"Images"), L(L"链接", L"Links")};
    for (int i = 0; i < 5; i++) {
        if (i == category || hover == 40 + i)
            box(g, 17 + i * 106, 72, 102, 26, 6, i == category ? (dark ? 0x99696c78 : 0xeeffffff) : inset);
        text(g, labels[i], 15 + i * 106, 70, 106, 30, 13, ink, 1, false, i == category);
    }
    for (int i = first; i < min(nRows(), first + 7); i++) {
        auto &r = rows[i];
        int y = 108 + (i - first) * 41;
        if (i == selected || i == hover)
            box(g, 12, y + 1, 536, 39, 7, i == selected ? accent : inset);
        if (!r.image)
            glyph(g, link(r.summary) ? 0xe71b : 0xe8e4, 19, y, 34, 41, 17, muted);
        else {
            if (thumbs.size() >= 64 && !thumbs.contains(r.id))
                thumbs.clear();
            if (!thumbs.contains(r.id))
                thumbs.emplace(r.id, Picture::decode(store.picture(r.id), 72));
            auto &p = thumbs[r.id];
            if (p) {
                float scale = 30.f / max(p.w, p.h);
                drawPic(g, p, 36 - p.w * scale / 2, y + 20 - p.h * scale / 2, p.w * scale, p.h * scale);
            }
        }
        if (r.pin)
            glyph(g, 0xe718, 60, y, 18, 41, 13, ink);
        text(g, (r.image ? L(L"图片   ", L"Image   ") : L"") + r.summary, r.pin ? 81 : 60, y,
             r.pin ? 351 : 372, 41, 15, ink);
        text(g, timeLabel(r.stamp), 435, y, 99, 41, 12, muted, 2);
    }
    if (rows.empty())
        text(g,
             paused ? L(L"采集已暂停，可从托盘恢复", L"Capture paused. Resume from the tray.")
                    : (GetWindowTextLength(query) || category ? L(L"没有匹配的记录", L"No matches")
                                                              : L(L"复制文字或图片后，记录会显示在这里",
                                                                  L"Copy text or an image to get started")),
             0, 215, 560, 50, 14, muted, 1);
    Str footer = L(L"点击或 ↵ 粘贴    Ctrl+C 复制    Ctrl+P 固定    Ctrl+Del 删除    ",
                   L"↵ Paste    Ctrl+C Copy    Ctrl+P Pin    Ctrl+Del Delete    ");
    text(g, footer + (GetWindowTextLength(query) ? L"Alt+" : L"") + L(L"空格预览", L"Space Preview"), 19, 399,
         467, 40, 12, muted);
    glyph(g, 0xe76b, 488, 399, 30, 40, 12, page ? ink : 0x70888888);
    glyph(g, 0xe76c, 518, 399, 30, 40, 12, rows.size() > 20 ? ink : 0x70888888);
}
int menuY(int i) { return 7 + i * 34 + (i >= 3 ? 13 : 0) + (i >= 6 ? 13 : 0) + (i >= 8 ? 13 : 0); }
int menuHit(int y) {
    for (int i = 0; i < 9; i++)
        if (y >= menuY(i) && y < menuY(i) + 34)
            return i;
    return -1;
}
void drawMenu(Graphics &g) {
    g.Clear(Color(glassMenu ? (dark ? 0x29282a32 : 0x39ffffff) : surface));
    const wchar_t *titles[] = {L(L"打开历史", L"Open history"),
                               L(L"截屏", L"Capture"),
                               L(L"滚动长截图", L"Scrolling capture"),
                               paused ? L(L"恢复采集", L"Resume capture") : L(L"暂停采集", L"Pause capture"),
                               L(L"清除未固定记录…", L"Clear unpinned…"),
                               L(L"清空全部记录…", L"Clear all…"),
                               L(L"设置", L"Settings"),
                               L(L"关于与使用指南", L"About and guide"),
                               L(L"退出", L"Quit")};
    int icons[] = {0xe77f, 0xe723, 0xe74a, paused ? 0xe768 : 0xe769, 0xe894, 0xe74d, 0xe713, 0xe946, 0xe7e8};
    for (int i = 0; i < 9; i++) {
        int y = menuY(i);
        if (i == 3 || i == 6 || i == 8)
            box(g, 16, y - 7, 246, 1, 0, inset);
        if (i == menuHover)
            box(g, 7, y, 264, 34, 6, accent);
        if (i == 1 || i == 2)
            captureIcon(g, 25, y + 17, i == 2, muted);
        else
            glyph(g, icons[i], 13, y, 24, 34, 16, muted);
        text(g, titles[i], 43, y, 190, 34, 15, ink);
        if (i < 3 && hasKey(keys[i]))
            text(g, keyName(keys[i]), 166, y, 95, 34, 12, muted, 2);
    }
}
void trayMenu() {
    if (locked || sleeping)
        return;
    hide(mainWindow);
    theme();
    glassMenu = glass(menuWindow);
    place(menuWindow, 278, 359, true);
    menuHover = -1;
    show(menuWindow);
}
void toggle(bool hot) {
    if (locked || sleeping || modal || editWindow)
        return;
    if (visible(mainWindow)) {
        hide(mainWindow);
        return;
    }
    if (viewWindow)
        closePreview();
    fromWindow = hot ? GetForegroundWindow() : nullptr;
    fromPid = 0;
    if (fromWindow)
        GetWindowThreadProcessId(fromWindow, &fromPid);
    if (fromPid == GetCurrentProcessId())
        fromWindow = nullptr;
    hide(menuWindow);
    theme();
    glassPanel = glass(mainWindow);
    place(mainWindow, 560, 440);
    double s = dpi(mainWindow);
    if (editFont)
        DeleteObject(editFont);
    editFont = CreateFont(-int(18 * s), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY,
                          0, english ? L"Segoe UI" : L"Microsoft YaHei UI");
    SendMessage(query, WM_SETFONT, (WPARAM)editFont, TRUE);
    MoveWindow(query, 51 * s, 18 * s, 331 * s, 28 * s, TRUE);
    SendMessage(query, EM_SETCUEBANNER, TRUE, (LPARAM)L(L"搜索剪贴板", L"Search clipboard"));
    SetWindowText(query, L"");
    category = page = first = 0;
    hover = -1;
    refresh();
    show(mainWindow);
    SetFocus(query);
}
void captureClipboard() {
    if (!active())
        return;
    auto seq = GetClipboardSequenceNumber();
    if (seq == sequence)
        return;
    Str s;
    Picture pic;
    {
        Clipboard c(mainWindow);
        if (!c.opened)
            return;
        sequence = seq;
        if (!Clipboard::allowed())
            return;
        if (IsClipboardFormatAvailable(Clipboard::png()) || IsClipboardFormatAvailable(CF_BITMAP))
            pic = Clipboard::picture();
        else if (IsClipboardFormatAvailable(CF_UNICODETEXT))
            s = Clipboard::text();
    }
    if (seq != GetClipboardSequenceNumber() || !active())
        return;
    bool changed = pic ? store.add(L"", pic.encode(), pic.w, pic.h) : store.add(s);
    if (changed && visible(mainWindow)) {
        page = first = 0;
        refresh();
    }
}
void paste() {
    KillTimer(mainWindow, 2);
    DWORD pid = 0;
    if (pasteSequence != GetClipboardSequenceNumber() || locked || sleeping)
        return;
    bool ok = fromWindow && GetForegroundWindow() == fromWindow &&
              GetWindowThreadProcessId(fromWindow, &pid) && pid == fromPid;
    for (int k : {16, 17, 18, 91, 92, 86})
        if (GetAsyncKeyState(k) < 0)
            ok = false;
    INPUT in[4]{};
    for (int i = 0; i < 4; i++) {
        in[i].type = INPUT_KEYBOARD;
        in[i].ki.wVk = (i == 0 || i == 3) ? VK_CONTROL : 'V';
        in[i].ki.dwFlags = i >= 2 ? KEYEVENTF_KEYUP : 0;
    }
    if (!ok || SendInput(4, in, sizeof(INPUT)) != 4)
        notice(L(L"已复制，请在目标窗口按 Ctrl+V", L"Copied. Press Ctrl+V to paste."));
}
void choose(int i, bool autoPaste) {
    if (i < 0 || i >= nRows() || locked)
        return;
    auto &r = rows[i];
    bool ok;
    if (r.image) {
        auto data = store.picture(r.id);
        auto p = Picture::decode(data);
        ok = Clipboard(mainWindow).put(p, data);
    } else
        ok = Clipboard(mainWindow).put(store.read(r.id));
    if (!ok) {
        notice(L(L"复制失败", L"Copy failed"));
        return;
    }
    sequence = pasteSequence = GetClipboardSequenceNumber();
    hide(mainWindow);
    if (autoPaste && fromWindow) {
        SetForegroundWindow(fromWindow);
        SetTimer(mainWindow, 2, 115, nullptr);
    }
}
void itemAction(int id) {
    if (selected >= nRows())
        return;
    auto row = rows[selected];
    if (id == 1)
        preview(selected);
    if (id == 2)
        choose(selected, false);
    if (id == 3 || id == 4) {
        store.change(row.id, id == 3);
        thumbs.erase(row.id);
        refresh(selected);
        for (int i = 0; i < nRows(); i++)
            if (rows[i].id == row.id)
                selectRow(i);
    }
    if (id >= 5 && row.image) {
        auto pic = Picture::decode(store.picture(row.id));
        if (!pic)
            return;
        hide(mainWindow);
        if (id == 5)
            ocr(std::move(pic));
        if (id == 6)
            editor(std::move(pic));
        if (id == 7)
            stick(std::move(pic));
        if (id == 8)
            saveImage(pic);
    }
}
void context(int i) {
    if (i < 0 || i >= nRows())
        return;
    selectRow(i);
    HMENU m = CreatePopupMenu();
    AppendMenu(m, 0, 1, L(L"预览\tSpace", L"Preview\tSpace"));
    AppendMenu(m, 0, 2, L(L"复制\tCtrl+C", L"Copy\tCtrl+C"));
    AppendMenu(m, 0, 3, rows[i].pin ? L(L"取消固定", L"Unpin") : L(L"固定\tCtrl+P", L"Pin\tCtrl+P"));
    if (rows[i].image) {
        AppendMenu(m, MF_SEPARATOR, 0, nullptr);
        AppendMenu(m, 0, 5, L(L"提取文字", L"Extract text"));
        AppendMenu(m, 0, 6, L(L"编辑", L"Edit"));
        AppendMenu(m, 0, 7, L(L"贴到桌面", L"Stick to desktop"));
        AppendMenu(m, 0, 8, L(L"另存为 PNG", L"Save as PNG"));
    }
    AppendMenu(m, MF_SEPARATOR, 0, nullptr);
    AppendMenu(m, 0, 4, L(L"删除\tCtrl+Del", L"Delete\tCtrl+Del"));
    auto p = cursor();
    modal = true;
    int cmd = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON, p.x, p.y, 0, mainWindow, nullptr);
    modal = false;
    DestroyMenu(m);
    itemAction(cmd);
}
bool historyKey(int k) {
    bool control = ctrl();
    if (k == VK_ESCAPE)
        hide(mainWindow);
    else if (k == VK_RETURN)
        choose(selected, true);
    else if (k == VK_UP) {
        if (selected)
            selectRow(selected - 1);
        else
            turn(-1);
    } else if (k == VK_DOWN) {
        if (selected + 1 < nRows())
            selectRow(selected + 1);
        else
            turn(1);
    } else if (k == VK_NEXT || k == VK_PRIOR)
        turn(k == VK_NEXT ? 1 : -1);
    else if (k == VK_SPACE && (!GetWindowTextLength(query) || GetKeyState(VK_MENU) < 0))
        itemAction(1);
    else if (control && k == 'P')
        itemAction(3);
    else if (control && k == VK_DELETE)
        itemAction(4);
    else if (control && k == 'C') {
        DWORD a, b;
        SendMessage(query, EM_GETSEL, (WPARAM)&a, (LPARAM)&b);
        if (a != b)
            return false;
        itemAction(2);
    } else if (control && k >= '1' && k <= '9')
        choose(k - '1', true);
    else
        return false;
    return true;
}
