// A picture over the game's window, for the page in the pause menu. Original code.
//
// While the game is paused no script runs, so nothing of the mod can draw in the game; and VISE's own way to draw into it is off with frame generation.
// So this is a window of its own, right on top of the game's: it never takes the focus, keeps clicks from what is under it, belongs to the game's process and is
// only there while the page is. It is drawn by the processor with Windows' own Direct2D, away from the game's graphics device, and only when something changes.
#pragma once

#include <windows.h>

#include <d2d1.h>
#include <dwrite.h>

#include <cstdint>
#include <string>
#include <vector>

#include "keys_page.hpp"

#pragma comment(lib, "d2d1.lib")
#pragma comment(lib, "dwrite.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "user32.lib")

namespace screen {

template <class T> void drop(T *&p) noexcept
{
    if (p != nullptr)
        p->Release();
    p = nullptr;
}

class Painter final : public keys::Pen {
public:
    ~Painter() override { close(); }

    // A picture of so many pixels. False if Windows does not give one.
    bool size(int w, int h)
    {
        if (w == w_ && h == h_ && target_ != nullptr)
            return true;
        if (factory_ == nullptr && D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &factory_) < 0)
            return false;
        if (write_ == nullptr && DWriteCreateFactory(DWRITE_FACTORY_TYPE_ISOLATED, __uuidof(IDWriteFactory), reinterpret_cast<IUnknown **>(&write_)) < 0)
            return false;
        if (target_ == nullptr) {
            const auto how = D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96, 96);
            if (factory_->CreateDCRenderTarget(&how, &target_) < 0 || target_->CreateSolidColorBrush(D2D1::ColorF(1, 1, 1, 1), &brush_) < 0)
                return false;
            target_->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        }
        for (int i = 0; i < 3; ++i)
            if (!font(i))
                return false;
        free_picture();
        BITMAPINFO info{};
        info.bmiHeader.biSize = sizeof(info.bmiHeader);
        info.bmiHeader.biWidth = w;
        info.bmiHeader.biHeight = -h;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        dc_ = CreateCompatibleDC(nullptr);
        bitmap_ = dc_ != nullptr ? CreateDIBSection(dc_, &info, DIB_RGB_COLORS, &bits_, nullptr, 0) : nullptr;
        if (bitmap_ == nullptr)
            return false;
        before_ = SelectObject(dc_, bitmap_);
        w_ = w;
        h_ = h;
        k_ = static_cast<float>(h) / 1080.f;
        width = static_cast<float>(w) / k_;
        return true;
    }

    bool draw(keys::Page &page)
    {
        const RECT all{0, 0, w_, h_};
        if (target_ == nullptr || target_->BindDC(dc_, &all) < 0)
            return false;
        target_->BeginDraw();
        target_->Clear(D2D1::ColorF(0, 0, 0, 1));
        page.paint(*this);
        const bool good = target_->EndDraw() >= 0;
        GdiFlush();
        return good;
    }

    HDC dc() const { return dc_; }
    int across() const { return w_; }
    int down() const { return h_; }
    const void *bits() const { return bits_; }

    void close() noexcept
    {
        free_picture();
        for (auto &f : fonts_)
            drop(f.format);
        drop(brush_);
        drop(target_);
        drop(write_);
        drop(factory_);
    }

    void rect(float x, float y, float w, float h, keys::Ink ink, float round) override
    {
        brush_->SetColor(colour(ink));
        const D2D1_RECT_F r = D2D1::RectF(x * k_, y * k_, (x + w) * k_, (y + h) * k_);
        if (round > 0)
            target_->FillRoundedRectangle(D2D1::RoundedRect(r, round * k_, round * k_), brush_);
        else
            target_->FillRectangle(r, brush_);
    }

    void sweep(float x, float y, float w, float h, keys::Ink left, keys::Ink right) override
    {
        // White to beyond the middle, then into the other: as the game marks a line.
        const D2D1_GRADIENT_STOP stops[3] = {{0, colour(left)}, {left.a == right.a ? 0.42f : 0.f, colour(left)}, {1, colour(right)}};
        fill(D2D1::RectF(x * k_, y * k_, (x + w) * k_, (y + h) * k_), D2D1::Point2F(x * k_, 0), D2D1::Point2F((x + w) * k_, 0), stops, 3);
    }

    void backdrop() override
    {
        const float w = static_cast<float>(w_), h = static_cast<float>(h_);
        const D2D1_GRADIENT_STOP stops[4] = {{0, D2D1::ColorF(0.255f, 0.165f, 0.300f)}, {0.38f, D2D1::ColorF(0.340f, 0.220f, 0.375f)}, {0.72f, D2D1::ColorF(0.470f, 0.275f, 0.460f)}, {1, D2D1::ColorF(0.565f, 0.320f, 0.525f)}};
        fill(D2D1::RectF(0, 0, w, h), D2D1::Point2F(w * 0.12f, h), D2D1::Point2F(w * 0.88f, h * 0.05f), stops, 4);
    }

    float wide(keys::Face face, float cap, const std::string &text) override
    {
        IDWriteTextLayout *l = lay(face, cap, text);
        if (l == nullptr)
            return 0;
        DWRITE_TEXT_METRICS m{};
        l->GetMetrics(&m);
        l->Release();
        return m.widthIncludingTrailingWhitespace / k_;
    }

    void text(keys::Face face, float cap, float x, float y, const std::string &text, keys::Ink ink, int align) override
    {
        IDWriteTextLayout *l = lay(face, cap, text);
        if (l == nullptr)
            return;
        DWRITE_TEXT_METRICS m{};
        l->GetMetrics(&m);
        DWRITE_LINE_METRICS line{};
        UINT32 lines = 0;
        l->GetLineMetrics(&line, 1, &lines);
        brush_->SetColor(colour(ink));
        const float left = x * k_ - (align == 0 ? m.widthIncludingTrailingWhitespace / 2 : align > 0 ? m.widthIncludingTrailingWhitespace : 0);
        target_->DrawTextLayout(D2D1::Point2F(left, (y + cap) * k_ - line.baseline), l, brush_);
        l->Release();
    }

private:
    struct Font {
        IDWriteTextFormat *format = nullptr;
        float per_cap = 1.4f; // the size of the letters for capitals 1 high
    };

    static D2D1_COLOR_F colour(keys::Ink c) { return D2D1::ColorF(static_cast<float>(c.r) / 255, static_cast<float>(c.g) / 255, static_cast<float>(c.b) / 255, c.a); }

    void fill(const D2D1_RECT_F &r, D2D1_POINT_2F a, D2D1_POINT_2F b, const D2D1_GRADIENT_STOP *stops, UINT32 n)
    {
        ID2D1GradientStopCollection *all = nullptr;
        ID2D1LinearGradientBrush *brush = nullptr;
        if (target_->CreateGradientStopCollection(stops, n, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &all) >= 0 && target_->CreateLinearGradientBrush(D2D1::LinearGradientBrushProperties(a, b), all, &brush) >= 0)
            target_->FillRectangle(r, brush);
        drop(brush);
        drop(all);
    }

    // The game's narrow capitals are close to Bahnschrift, its plain ones to Segoe UI. Both come with Windows 10 and 11; where not, Windows takes another.
    bool font(int i)
    {
        Font &f = fonts_[i];
        if (f.format != nullptr)
            return true;
        const wchar_t *name = i == keys::kPlain ? L"Segoe UI" : L"Bahnschrift";
        const auto weight = i == keys::kPlain ? DWRITE_FONT_WEIGHT_SEMI_BOLD : DWRITE_FONT_WEIGHT_BOLD;
        const auto stretch = i == keys::kPlain ? DWRITE_FONT_STRETCH_NORMAL : i == keys::kCondensed ? DWRITE_FONT_STRETCH_CONDENSED : DWRITE_FONT_STRETCH_SEMI_CONDENSED;
        if (write_->CreateTextFormat(name, nullptr, weight, DWRITE_FONT_STYLE_NORMAL, stretch, 16, L"en-us", &f.format) < 0)
            return false;
        f.format->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
        IDWriteFontCollection *fonts = nullptr;
        IDWriteFontFamily *family = nullptr;
        IDWriteFont *one = nullptr;
        UINT32 at = 0;
        BOOL there = FALSE;
        if (write_->GetSystemFontCollection(&fonts) >= 0 && fonts->FindFamilyName(name, &at, &there) >= 0 && there && fonts->GetFontFamily(at, &family) >= 0 && family->GetFirstMatchingFont(weight, stretch, DWRITE_FONT_STYLE_NORMAL, &one) >= 0) {
            DWRITE_FONT_METRICS m{};
            one->GetMetrics(&m);
            if (m.capHeight > 0)
                f.per_cap = static_cast<float>(m.designUnitsPerEm) / static_cast<float>(m.capHeight);
        }
        drop(one);
        drop(family);
        drop(fonts);
        return true;
    }

    IDWriteTextLayout *lay(keys::Face face, float cap, const std::string &text)
    {
        const std::wstring wide_text(text.begin(), text.end()); // plain letters only
        IDWriteTextLayout *l = nullptr;
        if (write_ == nullptr || write_->CreateTextLayout(wide_text.data(), static_cast<UINT32>(wide_text.size()), fonts_[face].format, 8192, 512, &l) < 0)
            return nullptr;
        l->SetFontSize(cap * fonts_[face].per_cap * k_, {0, static_cast<UINT32>(wide_text.size())});
        return l;
    }

    void free_picture() noexcept
    {
        if (dc_ != nullptr && before_ != nullptr)
            SelectObject(dc_, before_);
        if (bitmap_ != nullptr)
            DeleteObject(bitmap_);
        if (dc_ != nullptr)
            DeleteDC(dc_);
        dc_ = nullptr;
        bitmap_ = nullptr;
        before_ = nullptr;
        bits_ = nullptr;
        w_ = h_ = 0;
    }

    ID2D1Factory *factory_ = nullptr;
    IDWriteFactory *write_ = nullptr;
    ID2D1DCRenderTarget *target_ = nullptr;
    ID2D1SolidColorBrush *brush_ = nullptr;
    Font fonts_[3];
    HDC dc_ = nullptr;
    HBITMAP bitmap_ = nullptr;
    HGDIOBJ before_ = nullptr;
    void *bits_ = nullptr;
    int w_ = 0, h_ = 0;
    float k_ = 1;
};

// The window. All of it belongs to the thread that makes it.
class Window {
public:
    ~Window() { close(); }

    bool make()
    {
        if (window_ != nullptr)
            return true;
        HMODULE me = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCWSTR>(&handle), &me);
        WNDCLASSEXW kind{};
        kind.cbSize = sizeof(kind);
        kind.lpfnWndProc = &handle;
        kind.hInstance = me;
        kind.lpszClassName = L"PatchbayPage";
        kind.hCursor = LoadCursorW(nullptr, reinterpret_cast<LPCWSTR>(IDC_ARROW));
        if (RegisterClassExW(&kind) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
            return false;
        module_ = me;
        window_ = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, L"PatchbayPage", L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, me, nullptr);
        return window_ != nullptr;
    }

    // Puts the picture over the inside of the game's window.
    bool show(const Painter &p, POINT at)
    {
        SIZE size{p.across(), p.down()};
        POINT from{0, 0};
        BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
        if (window_ == nullptr || !UpdateLayeredWindow(window_, nullptr, &at, &size, p.dc(), &from, 0, &blend, ULW_ALPHA))
            return false;
        if (!shown_)
            SetWindowPos(window_, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
        shown_ = true;
        return true;
    }

    void hide() noexcept
    {
        if (window_ != nullptr && shown_)
            ShowWindow(window_, SW_HIDE);
        shown_ = false;
    }

    static void turn()
    {
        MSG m;
        while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE))
            DispatchMessageW(&m);
    }

    void close() noexcept
    {
        if (window_ != nullptr) {
            DestroyWindow(window_);
            UnregisterClassW(L"PatchbayPage", module_);
        }
        window_ = nullptr;
        shown_ = false;
    }

private:
    static LRESULT CALLBACK handle(HWND w, UINT m, WPARAM a, LPARAM b)
    {
        if (m == WM_MOUSEACTIVATE)
            return MA_NOACTIVATE;
        return DefWindowProcW(w, m, a, b);
    }

    HWND window_ = nullptr;
    HINSTANCE module_ = nullptr;
    bool shown_ = false;
};

} // namespace screen
