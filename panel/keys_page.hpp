// The Patchbay page in the pause menu: which key and which button does what, in the look of the game's own settings. Original code.
//
// The mod says what there is to set, one line for each: id|label|group|key|usual key|kind|buttons|usual buttons|section|about, with ; between them.
//   group    two keys only get into each other's way within one group, or if one of them is in g, which is always in use
//   kind     b: one button. c: two buttons, the first one held, or one that stands for itself. -: nothing to set, and buttons is what does it, in words
//   section  the heading above the line, or nothing. about: what it is for
// What the player sets goes back as id|key|buttons, with a space between them. A key that is taken already changes places with the old one, so that every
// action always has one.
//
// Under SOUND are the volumes, which come in a list of their own: id|label|kind|value|usual value|most|sound|how loud the mod plays it|about.
//   kind     s: a switch, 0 or 1. v: a volume in hundredths. w: one with a voice, which is only heard once you are done, or it would begin anew at every step
// What is set goes back as id|value. Without that list there is no such side.
//
// This file knows nothing of VISE, and of Windows only the numbers of the keys, so that it can be tested.
#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace keys {

struct Named {
    int vk;
    const char *name; // as VISE knows it
    const char *shown;
};

// Not the letters, which are their own names. The digits, arrows and Escape are missing on purpose: they pick lines and close things.
inline constexpr Named kNamed[] = {{0x20, "SPACE", "Space"}, {0x09, "TAB", "Tab"}, {0x0D, "ENTER", "Enter"}, {0x08, "BACKSPACE", "Backspace"}, {0x14, "CAPSLOCK", "Caps Lock"},
    {0xA0, "LSHIFT", "Left Shift"}, {0xA1, "RSHIFT", "Right Shift"}, {0xA2, "LCTRL", "Left Ctrl"}, {0xA3, "RCTRL", "Right Ctrl"}, {0xA4, "LALT", "Left Alt"}, {0xA5, "RALT", "Right Alt"},
    {0x21, "PAGEUP", "Page Up"}, {0x22, "PAGEDOWN", "Page Down"}, {0x23, "END", "End"}, {0x24, "HOME", "Home"}, {0x2D, "INSERT", "Insert"}, {0x2E, "DELETE", "Delete"},
    {0x04, "MMB", "Middle mouse"}, {0x05, "XBUTTON1", "Mouse 4"}, {0x06, "XBUTTON2", "Mouse 5"},
    {0x60, "NUMPAD0", "Num 0"}, {0x61, "NUMPAD1", "Num 1"}, {0x62, "NUMPAD2", "Num 2"}, {0x63, "NUMPAD3", "Num 3"}, {0x64, "NUMPAD4", "Num 4"}, {0x65, "NUMPAD5", "Num 5"},
    {0x66, "NUMPAD6", "Num 6"}, {0x67, "NUMPAD7", "Num 7"}, {0x68, "NUMPAD8", "Num 8"}, {0x69, "NUMPAD9", "Num 9"},
    {0x6A, "MULTIPLY", "Num *"}, {0x6B, "ADD", "Num +"}, {0x6D, "SUBTRACT", "Num -"}, {0x6E, "DECIMAL", "Num ."}, {0x6F, "DIVIDE", "Num /"}};

struct Button {
    uint32_t bit; // as XInput has it
    const char *name;
    const char *xbox;
    const char *ps;
};

inline constexpr Button kButtons[12] = {{0x1000, "A", "A", "Cross"}, {0x2000, "B", "B", "Circle"}, {0x4000, "X", "X", "Square"}, {0x8000, "Y", "Y", "Triangle"}, {0x0100, "LB", "LB", "L1"}, {0x0200, "RB", "RB", "R1"},
    {0x0040, "LS", "LS", "L3"}, {0x0080, "RS", "RS", "R3"}, {0x0001, "DPAD_UP", "D-pad up", "D-pad up"}, {0x0002, "DPAD_DOWN", "D-pad down", "D-pad down"},
    {0x0004, "DPAD_LEFT", "D-pad left", "D-pad left"}, {0x0008, "DPAD_RIGHT", "D-pad right", "D-pad right"}};

// What VISE calls a key, empty if it cannot be used.
inline std::string key_name(int vk)
{
    if (vk >= 'A' && vk <= 'Z')
        return std::string(1, static_cast<char>(vk));
    if (vk >= 0x70 && vk <= 0x87)
        return "F" + std::to_string(vk - 0x6F);
    for (const auto &n : kNamed)
        if (n.vk == vk)
            return n.name;
    return {};
}

inline std::string key_shown(const std::string &name)
{
    for (const auto &n : kNamed)
        if (name == n.name)
            return n.shown;
    return name;
}

inline std::string pad_shown(const std::string &buttons, bool ps)
{
    std::string out;
    size_t from = 0;
    while (from <= buttons.size() && !buttons.empty()) {
        const size_t to = std::min(buttons.find('+', from), buttons.size());
        const std::string one = buttons.substr(from, to - from);
        std::string word = one;
        for (const auto &b : kButtons)
            if (one == b.name)
                word = ps ? b.ps : b.xbox;
        out += (out.empty() ? "" : " + ") + word;
        from = to + 1;
    }
    return out;
}

struct Row {
    std::string id, label;
    char group = 'g';
    std::string key, key0;
    char kind = '-';
    std::string pad, pad0;
    std::string section, about;
};

struct Level {
    std::string id, label;
    char kind = 'v';
    int value = 0, usual = 0, most = 0;
    std::string sound;
    int loud = 0;
    std::string about;
};

// What draws the page. Everything is given for a screen that is 1080 high. Text stands with the top of its capitals at y, cap is how high those are.
enum Face { kPlain, kCondensed, kHeavy };
struct Ink {
    int r, g, b;
    float a = 1;
};
struct Pen {
    float width = 1920; // of the screen, with 1080 for its height
    virtual ~Pen() = default;
    virtual void rect(float x, float y, float w, float h, Ink ink, float round = 0) = 0;
    virtual void sweep(float x, float y, float w, float h, Ink left, Ink right) = 0;      // from one to the other
    virtual void backdrop() = 0;                                                          // the whole screen
    virtual float wide(Face face, float cap, const std::string &text) = 0;
    virtual void text(Face face, float cap, float x, float y, const std::string &text, Ink ink, int align = -1) = 0; // -1 from x on, 0 around it, 1 up to it
};

struct Input {
    std::array<bool, 256> keys{}; // held now
    uint32_t pad = 0;             // held now, of all controllers
    uint32_t stick = 0;           // the left stick as if it was the D-pad: only moves through the list
    bool ps = false;              // the one used last is a PlayStation one
    float x = -1, y = -1;         // the mouse, in the units of the picture
    bool pointer = false;         // Windows does not show the mouse, so the picture has to
};

class Page {
public:
    enum Result { kNothing, kChanged, kClose };

    bool load(std::string_view text)
    {
        std::vector<Row> rows;
        while (!text.empty()) {
            std::array<std::string, 10> f;
            if (!cut(text, f) || f[0].empty() || f[1].empty() || f[2].size() != 1 || f[5].size() != 1)
                return false;
            rows.push_back({f[0], f[1], f[2][0], f[3], f[4], f[5][0], f[6], f[7], f[8], f[9]});
        }
        if (rows.size() > 64)
            return false;
        rows_ = std::move(rows);
        selected_ = std::min(selected_, count());
        return true;
    }

    bool load_sounds(std::string_view text)
    {
        std::vector<Level> levels;
        while (!text.empty()) {
            std::array<std::string, 9> f;
            Level l;
            if (!cut(text, f) || f[0].empty() || f[1].empty() || (f[2] != "s" && f[2] != "v" && f[2] != "w") || !number(f[3], l.value) || !number(f[4], l.usual) || !number(f[5], l.most) || !number(f[7], l.loud) ||
                l.most < 1 || l.value > l.most || l.usual > l.most)
                return false;
            l.id = f[0], l.label = f[1], l.kind = f[2][0], l.sound = f[6], l.about = f[8];
            levels.push_back(l);
        }
        if (levels.size() > 16)
            return false;
        levels_ = std::move(levels);
        if (levels_.empty() && column_ == 2)
            column_ = 0;
        selected_ = std::min(selected_, count());
        return true;
    }

    std::string sounds() const
    {
        std::string out;
        for (const auto &l : levels_)
            out += (out.empty() ? "" : " ") + l.id + "|" + std::to_string(l.value);
        return out;
    }

    // Whether one is to be heard now, and how loud, in hundredths. Each only once.
    bool sample(uint64_t now, std::string &sound, int &percent)
    {
        if (heard_at_ == 0 || now < heard_at_ || heard_ >= levels_.size())
            return false;
        heard_at_ = 0;
        const Level &l = levels_[heard_];
        sound = l.sound;
        percent = (l.loud * l.value + 50) / 100;
        return true;
    }

    std::string saved() const
    {
        std::string out;
        for (const auto &r : rows_)
            out += (out.empty() ? "" : " ") + r.id + "|" + r.key + "|" + (r.kind == '-' ? std::string() : r.pad);
        return out;
    }

    bool empty() const { return rows_.empty(); }
    bool is_open() const { return open_; }
    bool waits() const { return waits_; }
    size_t selected() const { return selected_; }
    const std::vector<Row> &rows() const { return rows_; }
    const std::vector<Level> &levels() const { return levels_; }
    int side() const { return column_; } // 0 the keyboard, 1 the controller, 2 the sound

    void open()
    {
        open_ = true;
        fresh_ = true;
        waits_ = false;
        message_.clear();
        selected_ = 0;
        first_ = 0;
        spots_.clear();
        repeat_ = 0;
        heard_at_ = 0;
        drags_ = false;
    }
    void close() { open_ = false; }

    // Something the player has to know that did not come from the page.
    void note(const char *text)
    {
        waits_ = false;
        message_ = text;
    }

    // Is another text whenever the picture is another one.
    std::string look() const
    {
        std::string out = std::to_string(selected_) + (column_ == 0 ? "k" : column_ == 1 ? "c" : "l") + (waits_ ? "w" : "") + (by_pad_ ? "p" : "") + (ps_ ? "s" : "") + message_ + "\n";
        if (was_.pointer && was_.x >= 0)
            out += std::to_string(static_cast<int>(was_.x)) + " " + std::to_string(static_cast<int>(was_.y));
        return out + "\n" + saved() + "\n" + sounds();
    }

    // Looks again at what is held.
    Result step(const Input &in, uint64_t now)
    {
        if (fresh_) { // what was held to get here does not count
            fresh_ = false;
            was_ = in;
            return kNothing;
        }
        std::vector<int> fell;
        for (int vk = 1; vk < 256; ++vk)
            if (in.keys[static_cast<size_t>(vk)] && !was_.keys[static_cast<size_t>(vk)])
                fell.push_back(vk);
        const uint32_t pressed = in.pad & ~was_.pad, pushed = in.stick & ~was_.stick;
        const bool moved = in.x != was_.x || in.y != was_.y;
        was_ = in;
        if (!fell.empty())
            by_pad_ = false;
        if ((pressed | pushed) != 0)
            by_pad_ = true;
        ps_ = in.ps;
        const auto key = [&](int vk) { return std::find(fell.begin(), fell.end(), vk) != fell.end(); };
        if (waits_)
            return listen(in, fell, pressed, now);

        if (key(0x1B) || key(0x08) || key(0x02) || (pressed & 0x2000) != 0)
            return kClose;
        const uint32_t all = in.pad | in.stick, fresh = pressed | pushed;
        uint32_t held = (in.keys[0x26] || in.keys['W'] || (all & 1) != 0 ? 1u : 0u) | (in.keys[0x28] || in.keys['S'] || (all & 2) != 0 ? 2u : 0u);
        uint32_t move = (key(0x26) || key('W') || (fresh & 1) != 0 ? 1u : 0u) | (key(0x28) || key('S') || (fresh & 2) != 0 ? 2u : 0u);
        const bool left = key(0x25) || key('A') || (fresh & 4) != 0, right = key(0x27) || key('D') || (fresh & 8) != 0;
        if (column_ == 2) { // there they make it louder and quieter, again and again while they are held
            held |= (in.keys[0x25] || in.keys['A'] || (all & 4) != 0 ? 4u : 0u) | (in.keys[0x27] || in.keys['D'] || (all & 8) != 0 ? 8u : 0u);
            move |= (left ? 4u : 0u) | (right ? 8u : 0u);
        }
        if (held != repeat_) {
            repeat_ = held;
            repeat_at_ = now + 320;
        } else if (held != 0 && now >= repeat_at_) {
            move = held;
            repeat_at_ = now + 90;
        }
        const size_t lines = count() + 1; // the last one puts everything back
        if (move == 1)
            selected_ = (selected_ + lines - 1) % lines;
        else if (move == 2)
            selected_ = (selected_ + 1) % lines;
        const int column = column_;
        const size_t before = selected_;
        if (column_ != 2 && (left || right))
            column_ = left ? 0 : 1;
        if (key('Q') || (pressed & 0x100) != 0)
            turn(std::max(0, column_ - 1));
        if (key('E') || (pressed & 0x200) != 0)
            turn(std::min(levels_.empty() ? 1 : 2, column_ + 1));
        bool go = key(0x0D) || key(0x20) || (pressed & 0x1000) != 0;
        if ((moved || key(0x01)) && in.x >= 0 && !(drags_ && in.keys[0x01])) // a volume that is held on to stays the picked one
            for (const auto &spot : spots_)
                if (in.x >= spot.x && in.x < spot.x + spot.w && in.y >= spot.y && in.y < spot.y + spot.h) {
                    if (spot.tab >= 0) {
                        if (key(0x01)) {
                            turn(spot.tab);
                            break; // the places are those of the old side
                        }
                    } else {
                        selected_ = spot.row;
                        go = go || key(0x01);
                    }
                }
        if (column_ != column || selected_ != before)
            message_.clear();
        if (move != 0 || go)
            message_.clear();
        if (column_ == 2)
            return column == 2 ? sound_step(in, move, go, key('R') || key(0x2E) || (pressed & 0x4000) != 0, key(0x01), now) : kNothing;
        if (selected_ == rows_.size()) {
            if (!go)
                return kNothing;
            for (auto &r : rows_)
                r.key = r.key0, r.pad = r.pad0;
            message_ = "Every key and button is as it was.";
            return kChanged;
        }
        Row &r = rows_[selected_];
        if (key('R') || key(0x2E) || (pressed & 0x4000) != 0) {
            if (column_ == 1 && r.kind == '-')
                return kNothing;
            set(selected_, column_, column_ == 0 ? r.key0 : r.pad0);
            return kChanged;
        }
        if (go) {
            if (column_ == 1 && r.kind == '-') {
                message_ = "On a controller this one stays as it is.";
                return kNothing;
            }
            waits_ = true;
            waits_until_ = now + 8000;
            armed_ = false;
            taken_.clear();
            message_.clear();
        }
        return kNothing;
    }

    // The whole page. The sizes are those of the game's settings, as VISE's UI kit has measured them.
    void paint(Pen &d)
    {
        constexpr Ink white{249, 249, 249}, dark{32, 32, 44}, pink{253, 138, 180}, off{165, 163, 166}, line{255, 255, 255, 0.2f}, box{255, 255, 255, 0.09f};
        constexpr float x = 33.2f, w = 963.8f, top = 143.2f, bottom = 830.f, pitch = 68.5f, bar = 67.4f, head = 94.4f;
        spots_.clear();
        d.backdrop();
        d.text(kCondensed, 26, 34.2f, 33.2f, "PATCHBAY", white);
        // The two sides.
        float at = 83;
        const auto side = [&](const char *button, const char *ps, const char *key, float left) { d.text(kCondensed, 17, left, 86, by_pad_ ? (ps_ ? ps : button) : key, white, 0); };
        side("LB", "L1", "Q", 56);
        for (int i = 0; i < (levels_.empty() ? 2 : 3); ++i) {
            const std::string name = i == 0 ? "KEYBOARD" : i == 1 ? "CONTROLLER" : "SOUND";
            const float wide = d.wide(kCondensed, 18.7f, name) + 34;
            d.rect(at, 76.8f, wide, 35.3f, i == column_ ? white : box);
            d.text(kCondensed, 18.7f, at + wide / 2, 85, name, i == column_ ? dark : white, 0);
            spots_.push_back({at, 76.8f, wide, 35.3f, i, 0});
            at += wide + 6;
        }
        side("RB", "R1", "E", at + 20);
        // The lines with their headings: as many as fit, moved so that the picked one is among them.
        struct Line { int row; float h; };
        std::vector<Line> all;
        size_t picked = 0;
        const size_t many = count();
        const bool loud = column_ == 2;
        for (size_t i = 0; i <= many; ++i) {
            if (!loud && i < many && !rows_[i].section.empty())
                all.push_back({-1 - static_cast<int>(i), head});
            all.push_back({static_cast<int>(i), pitch});
            if (i == selected_)
                picked = all.size() - 1;
        }
        const auto high = [&](size_t a, size_t b) { float h = 0; for (size_t n = a; n < b; ++n) h += all[n].h; return h; };
        first_ = std::min(first_, picked);
        if (first_ == picked && picked > 0 && all[picked - 1].row < 0)
            --first_;
        while (first_ < picked && high(first_, picked + 1) > bottom - top)
            ++first_;
        float y = top;
        for (size_t n = first_; n < all.size() && y + all[n].h <= bottom + 0.5f; y += all[n].h, ++n) {
            if (all[n].row < 0) {
                if (y + head + pitch > bottom + 0.5f) // not without a line under it
                    break;
                d.text(kCondensed, 25, 34.2f, y + 50.8f, upper(rows_[static_cast<size_t>(-1 - all[n].row)].section), white);
                continue;
            }
            const size_t i = static_cast<size_t>(all[n].row);
            const bool on = i == selected_, last = i == many, stays = !last && column_ == 1 && rows_[i].kind == '-';
            spots_.push_back({x, y, w, pitch, -1, i});
            if (on)
                d.sweep(x, y, w, bar, white, {150, 150, 158});
            else
                d.rect(x, y + bar, w, 1, line);
            const Ink ink = on ? dark : stays ? off : white;
            d.text(kPlain, 17.6f, 50.8f, y + pitch / 2 - 8.8f, last ? "Restore Defaults" : loud ? levels_[i].label : rows_[i].label, ink);
            if (last)
                continue;
            if (loud) {
                const Level &l = levels_[i];
                const float middle = y + pitch / 2;
                d.text(kPlain, 17.6f, x + w - 34.2f, middle - 8.8f, l.kind == 's' ? (l.value != 0 ? "On" : "Off") : std::to_string(l.value) + "%", ink, 1);
                if (l.kind != 's') {
                    const float full = static_cast<float>(l.most), at_now = kBar * static_cast<float>(l.value) / full;
                    d.rect(kBarX, middle - 3, kBar, 6, {ink.r, ink.g, ink.b, 0.25f}, 3);
                    if (at_now > 0)
                        d.rect(kBarX, middle - 3, at_now, 6, ink, 3);
                    d.rect(kBarX + kBar * static_cast<float>(l.usual) / full - 1, middle - 9, 2, 18, {ink.r, ink.g, ink.b, 0.5f});
                    d.rect(kBarX + at_now - 8, middle - 8, 16, 16, ink, 8);
                }
                if (l.value != l.usual)
                    d.rect(x - 8, y, 4, bar, pink);
                continue;
            }
            const Row &r = rows_[i];
            std::string value = column_ == 0 ? key_shown(r.key) : r.kind == '-' ? r.pad : pad_shown(r.pad, ps_);
            if (on && waits_)
                value = column_ == 0 ? "Press a key" : r.kind == 'c' ? "Hold one, press one" : "Press a button";
            d.text(kPlain, 17.6f, x + w - 34.2f, y + pitch / 2 - 8.8f, value, ink, 1);
            if (column_ == 0 ? r.key != r.key0 : r.pad != r.pad0)
                d.rect(x - 8, y, 4, bar, pink);
        }
        const float whole = high(0, all.size()), room = bottom - top;
        if (whole > room) {
            const float track = 645, thumb = track * room / whole;
            d.rect(x + w + 8.3f, 174.3f + (track - thumb) * std::min(1.f, high(0, first_) / (whole - room)), 8.3f, thumb, {255, 255, 255, 0.22f}, 4);
        }
        // What it is for, and what has just happened.
        const bool last = selected_ == many;
        const std::string about = !message_.empty() ? message_ : waits_ ? "Esc or waiting leaves it as it is." : last ? (loud ? "Every sound as loud as it was." : "Every key and button as it was.") : loud ? levels_[selected_].about : rows_[selected_].about;
        d.text(kCondensed, 25, 1214, 194, upper(last ? "Restore Defaults" : loud ? levels_[selected_].label : rows_[selected_].label), white);
        d.rect(1214, 236.5f, 235, 2, pink);
        d.sweep(1449, 236.5f, 500, 2, pink, {253, 138, 180, 0});
        wrap(d, about, 1214, 272, d.width - 1214 - 56, white);
        if (column_ == 1 && !last && !waits_)
            wrap(d, ps_ ? "L1 + D-pad left always opens the scanner." : "LB + D-pad left always opens the scanner.", 1214, 760, d.width - 1214 - 56, {249, 249, 249, 0.6f});
        if (was_.pointer && was_.x >= 0) {
            d.rect(was_.x - 8, was_.y - 8, 16, 16, dark, 8);
            d.rect(was_.x - 5.5f, was_.y - 5.5f, 11, 11, white, 5.5f);
        }
        // What the buttons do.
        if (waits_)
            return;
        float right = d.width - 40;
        const auto hint = [&](const char *word, const char *button, const char *ps, const char *key) {
            const std::string name = by_pad_ ? (ps_ ? ps : button) : key;
            const float wide = std::max(31.f, d.wide(kHeavy, 15, name) + 18);
            d.rect(right - wide, 1022, wide, 31, by_pad_ ? dark : white, by_pad_ ? 15.f : 3.f);
            d.text(kHeavy, 15, right - wide / 2, 1030, name, by_pad_ ? white : dark, 0);
            right -= wide + 11;
            d.text(kHeavy, 17.6f, right, 1028, word, white, 1);
            right -= d.wide(kHeavy, 17.6f, word) + 20;
        };
        hint("BACK", "B", "Circle", "Esc");
        if (!last)
            hint("RESET", "X", "Square", "R");
        const bool volume = loud && !last && levels_[selected_].kind != 's';
        hint(last ? "RESTORE" : volume ? "LISTEN" : "CHANGE", "A", "Cross", "Enter");
        if (volume)
            hint("LOUDER, QUIETER", "< >", "< >", "< >");
    }

private:
    struct Spot {
        float x, y, w, h;
        int tab; // or -1
        size_t row;
    };
    static constexpr float kBarX = 560, kBar = 300; // where the volumes are on their lines

    size_t count() const { return column_ == 2 ? levels_.size() : rows_.size(); }

    void turn(int side)
    {
        if (side == column_)
            return;
        if (side == 2 || column_ == 2) // other lines
            selected_ = first_ = 0;
        column_ = side;
        repeat_ = 0;
        drags_ = false;
    }

    // One line of a list, in as many parts as there have to be.
    template <size_t N> static bool cut(std::string_view &text, std::array<std::string, N> &f)
    {
        const size_t end = std::min(text.find(';'), text.size());
        std::string_view line = text.substr(0, end);
        text.remove_prefix(std::min(end + 1, text.size()));
        for (size_t n = 0; n < N; ++n) {
            const size_t bar = std::min(line.find('|'), line.size());
            f[n] = std::string(line.substr(0, bar));
            if (bar == line.size())
                return n == N - 1;
            line.remove_prefix(bar + 1);
        }
        return false;
    }

    static bool number(const std::string &text, int &out)
    {
        if (text.empty() || text.size() > 4 || !std::all_of(text.begin(), text.end(), [](char c) { return c >= '0' && c <= '9'; }))
            return false;
        out = std::stoi(text);
        return true;
    }

    // On the side for the sound: what a press or the mouse does there.
    Result sound_step(const Input &in, uint32_t move, bool go, bool usual, bool click, uint64_t now)
    {
        if (!in.keys[0x01] || move != 0)
            drags_ = false;
        if (selected_ == levels_.size()) {
            if (!go)
                return kNothing;
            for (auto &l : levels_)
                l.value = l.usual;
            message_ = "Every sound is as loud as it was.";
            return kChanged;
        }
        Level &l = levels_[selected_];
        const int was = l.value;
        if (l.kind == 's') {
            l.value = usual ? l.usual : move == 4 ? 0 : move == 8 ? 1 : go ? 1 - l.value : l.value;
            return l.value != was ? kChanged : kNothing;
        }
        if (click && in.x >= kBarX - 14 && in.x <= kBarX + kBar + 14)
            drags_ = true;
        if (drags_ && in.x >= 0)
            l.value = static_cast<int>(std::lround((in.x - kBarX) / kBar * static_cast<float>(l.most) / 10)) * 10;
        else if (usual)
            l.value = l.usual;
        else if (move == 4 || move == 8)
            l.value = (l.value + 5) / 10 * 10 + (move == 4 ? -10 : 10);
        l.value = std::clamp(l.value, 0, l.most);
        if (l.value != was || (go && !drags_)) {
            heard_ = selected_;
            heard_at_ = now + (l.kind == 'w' || drags_ ? 300 : 0);
        }
        return l.value != was ? kChanged : kNothing;
    }

    static std::string upper(std::string t)
    {
        for (auto &c : t)
            c = c >= 'a' && c <= 'z' ? static_cast<char>(c - 32) : c;
        return t;
    }

    static void wrap(Pen &d, const std::string &text, float x, float y, float w, Ink ink)
    {
        std::string line;
        size_t from = 0;
        while (from < text.size()) {
            const size_t to = std::min(text.find(' ', from), text.size());
            const std::string word = text.substr(from, to - from), longer = line.empty() ? word : line + " " + word;
            if (!line.empty() && d.wide(kPlain, 17.6f, longer) > w) {
                d.text(kPlain, 17.6f, x, y, line, ink);
                y += 38.4f;
                line = word;
            } else {
                line = longer;
            }
            from = to + 1;
        }
        d.text(kPlain, 17.6f, x, y, line, ink);
    }

    static bool clash(const Row &a, const Row &b) { return a.group == b.group || a.group == 'g' || b.group == 'g'; }

    void set(size_t at, int column, const std::string &value)
    {
        Row &r = rows_[at];
        std::string &mine = column == 0 ? r.key : r.pad;
        const std::string old = mine;
        message_.clear();
        if (old == value)
            return;
        for (size_t i = 0; i < rows_.size(); ++i) {
            Row &other = rows_[i];
            if (i == at || !(column == 0 ? other.key == value && clash(r, other) : other.kind == r.kind && other.pad == value))
                continue;
            (column == 0 ? other.key : other.pad) = old;
            message_ += (message_.empty() ? "" : " ") + other.label + " is now " + (column == 0 ? key_shown(old) : pad_shown(old, ps_)) + ".";
        }
        mine = value;
        if (message_.empty())
            message_ = r.label + " is now " + (column == 0 ? key_shown(value) : pad_shown(value, ps_)) + ".";
    }

    Result listen(const Input &in, const std::vector<int> &fell, uint32_t pressed, uint64_t now)
    {
        const Row &r = rows_[selected_];
        if (now >= waits_until_ || std::find(fell.begin(), fell.end(), 0x1B) != fell.end()) {
            waits_ = false;
            return kNothing;
        }
        if (column_ == 0) {
            for (const int vk : fell) {
                if (vk == 0x10 || vk == 0x11 || vk == 0x12) // the left or the right one comes along with it
                    continue;
                const std::string name = key_name(vk);
                if (name.empty()) {
                    message_ = "Not that one: numbers, arrows, Esc and the mouse buttons stay as they are.";
                    continue;
                }
                waits_ = false;
                set(selected_, 0, name);
                return kChanged;
            }
            return kNothing;
        }
        // The press that got us here has to be let go first.
        if (!armed_) {
            armed_ = in.pad == 0;
            return kNothing;
        }
        for (const auto &b : kButtons)
            if ((pressed & b.bit) != 0 && taken_.size() < 2)
                taken_.push_back(&b);
        if (taken_.empty() || (in.pad != 0 && !(r.kind == 'c' && taken_.size() == 2)))
            return kNothing;
        const Button &one = *taken_[0];
        const bool cross = one.bit < 0x10, thumb = one.bit == 0x40 || one.bit == 0x80;
        std::string value;
        if (r.kind == 'c')
            value = taken_.size() == 2 ? std::string(one.name) + "+" + taken_[1]->name : cross || thumb ? one.name : "";
        else
            value = cross ? "" : one.name;
        taken_.clear();
        if (value.empty()) {
            message_ = r.kind == 'c' ? "Hold one button and press another one." : "The D-pad moves through lists. Take another one.";
            armed_ = in.pad == 0;
            return kNothing;
        }
        waits_ = false;
        set(selected_, 1, value);
        return kChanged;
    }

    std::vector<Row> rows_;
    std::vector<Level> levels_;
    size_t selected_ = 0, first_ = 0, heard_ = 0; // heard_: the volume that is to be heard, at heard_at_
    uint64_t heard_at_ = 0;
    bool drags_ = false; // the mouse has hold of a volume
    int column_ = 0;
    bool open_ = false, fresh_ = false, waits_ = false, armed_ = false, by_pad_ = false, ps_ = false;
    uint64_t waits_until_ = 0, repeat_at_ = 0;
    uint32_t repeat_ = 0;
    std::vector<Spot> spots_; // where the last picture had what, for the mouse
    std::vector<const Button *> taken_;
    std::string message_;
    Input was_{};
};

} // namespace keys
