#pragma once
#include "preview.h"
enum Tool {
    Move,
    Box,
    Oval,
    Arrow,
    PenTool,
    Highlight,
    Mosaic,
    TextTool,
    Number,
    Watermark,
    Palette,
    Weight,
    Minus,
    Plus,
    Fit,
    Wide,
    Undo,
    Redo,
    Scroll,
    Ocr,
    Pin,
    Save,
    Cancel,
    Done
};
constexpr DWORD colors[] = {0xffff453a, 0xffff9f0a, 0xffffd60a, 0xff32d74b,
                            0xff389cff, 0xffffffff, 0xff080808};
struct Mark {
    int tool, index;
    DWORD color;
    float weight;
    Str label;
    std::vector<PointF> points;
    void paint(Graphics &g, const Picture &source) const {
        auto a = points.front(), b = points.back();
        float x = min(a.X, b.X), y = min(a.Y, b.Y), w = fabsf(a.X - b.X), h = fabsf(a.Y - b.Y);
        RectF r(x, y, w, h);
        Pen pen(Color(color), weight);
        pen.SetLineJoin(LineJoinRound);
        pen.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
        SolidBrush brush{Color(color)};
        switch (tool) {
        case Box:
            g.DrawRectangle(&pen, r);
            break;
        case Oval:
            g.DrawEllipse(&pen, r);
            break;
        case Arrow: {
            float angle = atan2f(b.Y - a.Y, b.X - a.X), z = min(hypotf(w, h), weight * 3 + 11);
            float dx = z * cosf(angle), dy = z * sinf(angle);
            PointF p[] = {b,
                          {b.X - dx + dy * .45f, b.Y - dy - dx * .45f},
                          {b.X - dx - dy * .45f, b.Y - dy + dx * .45f}};
            g.DrawLine(&pen, a, {b.X - dx * .65f, b.Y - dy * .65f});
            g.FillPolygon(&brush, p, 3);
            break;
        }
        case PenTool:
            if (points.size() > 1)
                g.DrawLines(&pen, points.data(), points.size());
            else
                g.FillEllipse(&brush, x, y, weight, weight);
            break;
        case Highlight: {
            SolidBrush hl(Color((color & 0xffffff) | 0x70'000000));
            g.FillRectangle(&hl, r);
            break;
        }
        case Mosaic: {
            auto state = g.Save();
            g.SetSmoothingMode(SmoothingModeNone);
            int block = 8 + int(weight) * 2;
            for (int j = int(y); j < y + h; j += block)
                for (int i = int(x); i < x + w; i += block) {
                    int col = min(source.w - 1, i + block / 2), row = min(source.h - 1, j + block / 2);
                    brush.SetColor(Color(source.pixels[row * source.w + col] | 0xff000000));
                    g.FillRectangle(&brush, i, j, min(block, int(ceilf(x + w)) - i),
                                    min(block, int(ceilf(y + h)) - j));
                }
            g.Restore(state);
            break;
        }
        case Number:
            g.FillEllipse(&brush, a.X - 17, a.Y - 17, 34.f, 34.f);
            text(g, to_wstring(index), a.X - 17, a.Y - 17, 34, 34, 18,
                 color == 0xffffffff ? 0xff000000 : white, 1, false, true);
            break;
        case Watermark:
        case TextTool: {
            auto state = g.Save();
            g.TranslateTransform(a.X, a.Y);
            if (tool == Watermark)
                g.RotateTransform(-24);
            text(g, label, 0, 0, 5000, 48, 21 + weight * 2,
                 tool == Watermark ? (color & 0xffffff) | 0x80000000 : color, 0, false, true);
            g.Restore(state);
            break;
        }
        }
    }
};
struct Canvas {
    Picture source;
    std::vector<Mark> marks, redo;
    void undo(bool reverse) {
        auto &from = reverse ? redo : marks;
        auto &to = reverse ? marks : redo;
        if (!from.empty()) {
            to.push_back(std::move(from.back()));
            from.pop_back();
        }
    }
    void draw(Graphics &g) const {
        for (auto &m : marks)
            m.paint(g, source);
    }
    Picture render() const {
        Picture p = source;
        if (!marks.empty()) {
            auto b = p.bitmap();
            Graphics g(&b);
            g.SetSmoothingMode(SmoothingModeAntiAlias);
            g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
            draw(g);
        }
        return p;
    }
};
Str toolName(int t) {
    const wchar_t *zh[] = {
        L"移动或缩放选区", L"矩形",     L"椭圆",     L"箭头",     L"画笔",        L"高亮",
        L"马赛克",         L"文字",     L"序号",     L"水印",     L"切换颜色",    L"线宽",
        L"缩小",           L"放大",     L"适应窗口", L"适应宽度", L"撤销 Ctrl+Z", L"重做 Ctrl+Y",
        L"滚动长截图",     L"提取文字", L"贴到桌面", L"保存 PNG", L"取消 Esc",    L"复制并完成 Enter"};
    const wchar_t *en[] = {
        L"Move / Resize",     L"Rectangle",    L"Ellipse", L"Arrow",     L"Pen",         L"Highlight",
        L"Pixelate",          L"Text",         L"Number",  L"Watermark", L"Color",       L"Line width",
        L"Zoom out",          L"Zoom in",      L"Fit",     L"Fit width", L"Undo Ctrl+Z", L"Redo Ctrl+Y",
        L"Scrolling capture", L"Extract text", L"Stick",   L"Save PNG",  L"Cancel Esc",  L"Copy Enter"};
    return english ? en[t] : zh[t];
}
