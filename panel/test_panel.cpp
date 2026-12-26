// A pretend VISE and a pretend shop for patchbay-panel.asi: an image as big as the game's, a shop with a list of who is in it, and three devices.
#include <vise.hpp>
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include "neighbour.hpp"
#include "ps_pads.hpp"
#include "sample.hpp"
#include "screen.hpp"
#undef small // of Windows
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

static std::vector<std::string> g_log, g_events;
static std::recursive_mutex g_lock; // the page in the pause menu has a thread of its own
using Hold = std::lock_guard<std::recursive_mutex>;
static std::map<uint64_t, void *> g_hooks;
static std::map<uint32_t, std::pair<std::string, vise_event_fn>> g_subs;
static vise_tick_fn g_tick = nullptr;
static uint64_t g_base = 0;
static bool g_menus = false; // whether this VISE has a pause menu for others
static uint32_t g_stamp = 0x6AF783D4u, g_next = 0;
static int g_bad = 0, g_undone = 0, g_ran = 0;
static bool g_same = true;

// Both of the game's functions: whole numbers and fractions, in registers and on the stack. All have to arrive as they were sent.
using Fn = uint64_t(uint64_t a, double b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, double g, uint64_t h);
static uint64_t game(uint64_t a, double b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, double g, uint64_t h)
{
    ++g_ran;
    if (b != 2.5 || g != -7.25 || h != 0x99AABBCCDDEEFF00ull) g_same = false;
    return a ^ c ^ d ^ e ^ f;
}
// The alarm call of the scripts.
struct Call { uint64_t *args; uint64_t *result; int32_t gate; int32_t pad; };
static int g_alarms = 0;
static void alarm_call(Call *) { ++g_alarms; }
static void VISE_CALL h_log(void *, vise_log_level_t, vise_str_view_t m) { const Hold h(g_lock); g_log.emplace_back(m.data, m.len); }
static vise_status_t VISE_CALL h_tick(void *, vise_tick_fn fn, void *, vise_handle_t *out) { g_tick = fn; out->id = 999; return VISE_OK; }
static vise_status_t VISE_CALL h_untick(void *, vise_handle_t) { g_tick = nullptr; return VISE_OK; }
static vise_status_t VISE_CALL h_cap(void *, vise_str_view_t name, int32_t *out) { const std::string n(name.data, name.len); *out = n == "hooks" || (g_menus && n == "pause_menu") ? 1 : 0; return VISE_OK; }
static vise_status_t VISE_CALL h_image(void *, vise_target_image_info_v1 *i) { i->base_address = g_base; i->image_size = 184995840; i->coff_timestamp = g_stamp; return VISE_OK; }
// The source of the pause list, as the game has it in memory: rows with a name of their own, linked to each other.
struct Node { uint8_t raw[0x68]{}; };
template <class T> static T &on(void *n, size_t o) { return *reinterpret_cast<T *>(static_cast<uint8_t *>(n) + o); }
static std::vector<void *> nodes(void *list) { std::vector<void *> out; for (void *c = on<void *>(list, 0x48); c; c = on<void *>(c, 0x30)) out.push_back(c); return out; }
static Node *row(const char *name) { auto *r = new Node, *n = new Node; const uint32_t size = static_cast<uint32_t>(std::strlen(name)) + 1; char *text = new char[size]; std::memcpy(text, name, size); on<const char *>(n, 0) = "Name"; on<uint8_t>(n, 0x1A) = 0x20; on<char *>(n, 0x50) = text; on<uint32_t>(n, 0x58) = on<uint32_t>(n, 0x5C) = size; on<void *>(r, 0x48) = n; return r; }
static char *name(void *r) { return on<char *>(on<void *>(r, 0x48), 0x50); }
static void *copy_node(void *r) { return row(name(r)); }
static void link_node(void *what, void *behind) { on<void *>(what, 0x30) = on<void *>(behind, 0x30); on<void *>(what, 0x28) = on<void *>(behind, 0x28); on<void *>(behind, 0x30) = what; }
static Node *pause_list() { auto *list = new Node; void *last = nullptr; for (const char *n : {"PREFAB_List_Item_Map", "PREFAB_List_Item_Game", "PREFAB_List_Item_Store", "PREFAB_List_Item_Help", "PREFAB_List_Item_Photo", "PREFAB_List_Item_Settings", "Stack"}) { Node *r = row(n); on<void *>(r, 0x28) = list; (last ? on<void *>(last, 0x30) : on<void *>(list, 0x48)) = r; last = r; } return list; }
// What the player reads, as VISE and Vice Patch name the rows (VISE 0.9.8, Vice Patch 1.1.0).
static std::string menu_reads(void *list, bool vise_first, const std::function<void()> &vice_patch)
{
    const auto vise = [&] { const auto all = nodes(list); if (all.size() == 7) { void *mine = copy_node(all[5]); std::memcpy(name(mine), "00000102", 8); link_node(mine, all[5]); } }; if (vise_first) vise(); vice_patch(); if (!vise_first) vise();
    std::vector<std::string> says = {"Map", "Game", "Store", "Help", "Photo Studio"}; const size_t rows = nodes(list).size() - 1; while (says.size() < rows) says.push_back("Settings"); if (rows > 6) says[6] = "Patchbay";
    std::vector<size_t> left; for (size_t i = rows; i-- > 0;) if (says[i] == "Settings") left.push_back(i); if (left.size() >= 3) { says[left[1]] = "Mods"; says[left[0]] = "Exit game"; }
    std::string out; for (size_t i = 5; i < rows; ++i) out += (i > 5 ? ", " : "") + says[i]; return out;
}
static int g_busy = 0; // so many times a hook cannot be written just then
static vise_status_t VISE_CALL h_hook(void *, const vise_hook_desc_v1 *d, vise_handle_t *out)
{
    if (d->target_rva >= 0x00500000 && d->target_rva < 0x00510000 && g_busy > 0) { --g_busy; return VISE_ERR_UNAVAILABLE; }
    if (d->target_rva == 0x00505000) return VISE_ERR_NOT_SUPPORTED;
    if (d->size != sizeof(*d) || d->flags != 0 || d->reserved != 0 || !d->detour || !d->original) return VISE_ERR_INVALID_ARG;
    *d->original = d->target_rva == 0x04FB59E0 ? reinterpret_cast<void *>(&link_node) : d->target_rva == 0x0446A810 ? reinterpret_cast<void *>(&alarm_call) : reinterpret_cast<void *>(&game);
    g_hooks[d->target_rva] = d->detour;
    out->id = static_cast<decltype(out->id)>(g_hooks.size());
    return VISE_OK;
}
static vise_status_t VISE_CALL h_unhook(void *, vise_handle_t) { ++g_undone; return VISE_OK; }
static vise_status_t VISE_CALL h_sub(void *, vise_str_view_t name, vise_event_fn fn, void *, vise_handle_t *out) { out->id = ++g_next + 100; g_subs[out->id] = {std::string(name.data, name.len), fn}; return VISE_OK; }
static vise_status_t VISE_CALL h_unsub(void *, vise_handle_t h) { g_subs.erase(h.id); return VISE_OK; }
static bool g_no_pads = false; // the word on controllers comes every two seconds and is only looked at where it is about them
static vise_status_t VISE_CALL h_emit(void *, vise_str_view_t name, vise_str_view_t json, uint32_t) { const Hold h(g_lock); if (g_no_pads && std::string(name.data, name.len) == "patchbay.pads") return VISE_OK; g_events.push_back(std::string(name.data, name.len) + " " + std::string(json.data, json.len)); return VISE_OK; }
static void check(bool ok, const char *what) { const Hold h(g_lock); if (!ok) { ++g_bad; std::printf("FAIL  %s\n", what); for (auto &l : g_log) std::printf("      %s\n", l.c_str()); } }
static int said(const std::string &part) { const Hold h(g_lock); int n = 0; for (auto &l : g_log) n += l.find(part) != std::string::npos; return n; }
static vise_str_view_t view(const std::string &s) { return {s.data(), static_cast<decltype(vise_str_view_t::len)>(s.size())}; }
constexpr auto &neighbour_copy = neighbour::kCopyCode; constexpr auto &neighbour_link = neighbour::kLinkCode;
// As in the game: an order arrives at the next turn, not at once.
static std::vector<std::pair<std::string, std::string>> g_waiting;
static void send(const std::string &what, const std::string &json = "") { g_waiting.emplace_back(what, json); }
static void deliver(const std::string &what, const std::string &json) { const auto subs = g_subs; const std::string name = "patchbay.alarm." + what; for (auto &[id, s] : subs) if (s.first == name) s.second(nullptr, view(name), view(json)); }
static uint64_t num(const void *p) { return reinterpret_cast<uint64_t>(p); }
// The pause menu of VISE.
static vise_pause_entry_desc_v1 g_entry{}; static std::string g_label; static vise_status_t g_entry_answer = VISE_OK;
static vise_status_t VISE_CALL h_entry(void *, const vise_pause_entry_desc_v1 *d, vise_handle_t *out) { if (g_entry_answer != VISE_OK) return g_entry_answer; g_entry = *d; g_label.assign(d->label.data, d->label.len); out->id = 701; return VISE_OK; }
static vise_status_t VISE_CALL h_unentry(void *, vise_handle_t) { g_entry = {}; g_label.clear(); return VISE_OK; }
static std::atomic<int> g_page_on{0}; static vise_status_t g_page_answer = VISE_OK;
static vise_status_t VISE_CALL h_page(void *, vise_handle_t h, int32_t on) { if (h.id != 701) return VISE_ERR_NOT_FOUND; if (g_page_answer != VISE_OK) return g_page_answer; g_page_on = on; return VISE_OK; }

// Only notes the words, and whether anything is off the screen.
struct Notes final : keys::Pen {
    std::vector<std::string> words; bool out = false;
    void rect(float x, float y, float w, float h, keys::Ink, float) override { out = out || x < 0 || y < 0 || x + w > width + 0.5f || y + h > 1080.5f; }
    void sweep(float, float, float, float, keys::Ink, keys::Ink) override {}
    void backdrop() override { words.clear(); out = false; }
    float wide(keys::Face, float cap, const std::string &t) override { return cap * 0.75f * static_cast<float>(t.size()); }
    void text(keys::Face face, float cap, float x, float y, const std::string &t, keys::Ink, int align) override { const float w = wide(face, cap, t), left = align < 0 ? x : align == 0 ? x - w / 2 : x - w; out = out || left < 0 || y < 0 || left + w > width || y + cap > 1080; words.push_back(t); }
    bool has(const std::string &w) const { return std::find(words.begin(), words.end(), w) != words.end(); }
};

// The page for keys and buttons by itself.
static void page_alone()
{
    static const char *kRows = "scan|Open Scanner|g|Z|Z|c|LB+DPAD_LEFT|LB+DPAD_LEFT|Scanner and app|Scans what you aim at.;run|Run Hack|g|ENTER|ENTER|b|A|A||Runs it.;leave|Close|g|BACKSPACE|BACKSPACE|b|B|B||Closes.;prev|Page Back|a|O|O|b|LB|LB||Turns.;turn|Turn|l|O|O|-|as run|as run|Locks|Turns a wire.;fwd|Forward|f|W|W|-|left stick|left stick|Flying|Flies.";
    keys::Page p; uint64_t now = 1000; keys::Input none, in; Notes d;
    check(!p.load("x|y") && !p.load("a|b|g|Z|Z|c|A|A") && !p.load("a|b|gg|Z|Z|c|A|A||") && p.empty(), "nonsense passes for a list"); check(p.load(kRows) && p.rows().size() == 6, "the list of keys");
    const auto step = [&](const keys::Input &i) { now += 20; const auto r = p.step(i, now); p.paint(d); return r; };
    const auto tap = [&](std::vector<int> vks) { keys::Input i; for (int v : vks) i.keys[static_cast<size_t>(v)] = true; const auto r = step(i); const auto q = step(none); return r != keys::Page::kNothing ? r : q; };
    const auto hit = [&](uint32_t b) { keys::Input i; i.pad = b; const auto r = step(i); const auto q = step(none); return r != keys::Page::kNothing ? r : q; };
    p.open(); in = none; in.keys[0x0D] = true; step(in); step(in); check(!p.waits(), "the Enter that opened it counts"); step(none);
    check(d.has("PATCHBAY") && d.has("SCANNER AND APP") && d.has("Open Scanner") && d.has("OPEN SCANNER") && d.has("Scans what you aim at.") && d.has("Z") && d.has("LOCKS") && !d.has("Restore Defaults") && d.has("KEYBOARD") && d.has("CONTROLLER") && d.has("Esc") && !d.out, "what is on the page");
    tap({0x0D}); check(p.waits() && d.has("Press a key"), "Enter does not wait for a key"); check(tap({'5'}) == keys::Page::kNothing && p.waits(), "a number is taken"); check(tap({'G'}) == keys::Page::kChanged && p.rows()[0].key == "G" && !p.waits() && d.has("G") && d.has("Open Scanner is now G."), "a new key");
    check(p.saved() == "scan|G|LB+DPAD_LEFT run|ENTER|A leave|BACKSPACE|B prev|O|LB turn|O| fwd|W|", "what goes back to the mod");
    // Taken by another: they change places. Not where the two never meet.
    tap({0x28}); check(!d.has("Open Scanner is now G."), "old news"); tap({0x0D}); check(tap({'G'}) == keys::Page::kChanged && p.rows()[1].key == "G" && p.rows()[0].key == "ENTER" && d.has("Open Scanner is now Enter."), "the two change places");
    tap({0x28}); tap({0x28}); check(p.selected() == 3, "down"); tap({0x0D}); tap({'W'}); check(p.rows()[3].key == "W" && p.rows()[5].key == "W", "the app and flying do not meet"); tap({0x0D}); tap({'G'}); check(p.rows()[3].key == "G" && p.rows()[1].key == "W", "one of the two is always in use");
    check(tap({'R'}) == keys::Page::kChanged && p.rows()[3].key == "O" && p.rows()[4].key == "O", "back to the usual key");
    // Left and right Shift, Ctrl, Alt come twice.
    tap({0x0D}); in = none; in.keys[0x10] = in.keys[0xA0] = true; check(step(in) == keys::Page::kChanged && p.rows()[3].key == "LSHIFT", "left Shift"); step(none);
    tap({0x0D}); check(tap({0x1B}) == keys::Page::kNothing && !p.waits() && p.rows()[3].key == "LSHIFT", "Esc leaves the key as it is"); tap({0x0D}); now += 9000; step(none); check(!p.waits(), "it waits for ever");
    // The controller, with its shoulder buttons and its stick as well.
    hit(0x200); check(d.has("LB + D-pad left") && d.has("RB"), "RB does not change the side"); hit(0x100); check(d.has("LSHIFT") || d.has("Left Shift"), "LB does not change it back"); hit(8);
    hit(1); hit(1); in = none; in.stick = 1; step(in); step(none); check(p.selected() == 0, "up"); in = none; in.pad = 0x1000; step(in); step(in); check(p.waits() && d.has("Hold one, press one"), "A does not wait for buttons"); step(none);
    in = none; in.stick = 2; step(in); step(none); check(p.waits() && p.selected() == 0, "the stick counts as a button");
    check(hit(0x4000) == keys::Page::kNothing && p.waits(), "one button alone opens the scanner"); in = none; in.pad = 0x200; step(in); in.pad = 0x204; check(step(in) == keys::Page::kChanged && p.rows()[0].pad == "RB+DPAD_LEFT", "two buttons"); step(none); check(d.has("RB + D-pad left"), "shown by name");
    hit(0x1000); check(hit(0x40) == keys::Page::kChanged && p.rows()[0].pad == "LS", "a stick by itself"); hit(2); hit(0x1000); check(hit(0x2000) == keys::Page::kChanged && p.rows()[1].pad == "B" && p.rows()[2].pad == "A", "A and B change places"); hit(0x1000); check(hit(1) == keys::Page::kNothing && p.waits(), "the D-pad runs hacks"); hit(0x8000); check(p.rows()[1].pad == "Y", "Y");
    in = none; in.ps = true; step(in); check(d.has("Triangle") && d.has("Cross") && d.has("L1") && d.has("L3") && !d.has("LB"), "names of a PlayStation controller");
    for (int i = 0; i < 4; ++i) hit(2); check(p.selected() == 5, "the last but one"); check(hit(0x1000) == keys::Page::kNothing && !p.waits() && d.has("On a controller this one stays as it is."), "the sticks can be set"); hit(2); check(hit(0x1000) == keys::Page::kChanged && p.rows()[0].key == "Z" && p.rows()[0].pad == "LB+DPAD_LEFT" && p.rows()[1].pad == "A" && p.rows()[3].key == "O", "everything back");
    // The mouse, the way out, and whether it notices when the picture is another one.
    hit(2); check(p.selected() == 0, "round and round"); in = none; in.x = 100; in.y = 143.2f + 94.4f + 68.5f * 2.5f; step(in); check(p.selected() == 2, "the mouse"); in.keys[1] = true; step(in); check(p.waits(), "a click"); tap({0x1B}); in = none; in.x = 100; in.y = 90; step(in); in.keys[1] = true; step(in); check(d.has("Backspace"), "a click on KEYBOARD");
    const std::string look = p.look(); step(none); step(none); check(p.look() == look, "it draws for nothing"); p.note("Something else."); check(p.look() != look, "it misses a change"); step(none); check(d.has("Something else."), "a note");
    in = none; in.x = 5; in.y = 1; in.pointer = true; step(in); const std::string there = p.look(); in.x = 900; step(in); check(p.look() != there, "its own pointer stands still");
    check(tap({0x1B}) == keys::Page::kClose, "Esc closes"); p.open(); step(none); check(hit(0x2000) == keys::Page::kClose, "B closes"); p.open(); step(none); check(tap({0x02}) == keys::Page::kClose, "the right mouse button closes");
    // More lines than fit, from the first to the last and back, on narrow and wide screens.
    std::string many; for (int i = 0; i < 30; ++i) many += (i ? ";" : "") + std::string("k") + std::to_string(i) + "|Line " + std::to_string(i) + "|g|F" + std::to_string(i % 20 + 1) + "|F1|-|as run|as run|" + (i % 7 == 0 ? "Part " + std::to_string(i / 7) : "") + "|About a line that is long enough to need more than one row on the page.";
    check(p.load(many), "thirty lines"); p.open(); step(none); check(!d.has("Line 29"), "all at once");
    for (const float w : {1728.f, 1920.f, 2580.f}) { d.width = w; for (int i = 0; i < 31; ++i) { check(d.has(p.selected() == 30 ? "Restore Defaults" : "Line " + std::to_string(p.selected())) && !d.out, "the picked line is off the page"); tap({0x28}); } for (int i = 0; i < 31; ++i) { tap({0x26}); check(d.has(p.selected() == 30 ? "Restore Defaults" : "Line " + std::to_string(p.selected())) && !d.out, "the picked line is off the page, upwards"); } }
    // The real letters: solid everywhere, and something on it.
    screen::Painter paint; for (const auto &[w, h] : {std::pair{1920, 1080}, std::pair{2474, 1392}, std::pair{3440, 1440}, std::pair{800, 450}}) {
        check(paint.size(w, h) && paint.draw(p), "it cannot draw"); const uint32_t *px = static_cast<const uint32_t *>(paint.bits()); size_t clear = 0, light = 0; for (size_t i = 0; i < static_cast<size_t>(w) * static_cast<size_t>(h); ++i) { clear += (px[i] >> 24) != 255; light += (px[i] & 0xFFFFFF) > 0xF0F0F0; }
        check(clear == 0 && light > static_cast<size_t>(w) * static_cast<size_t>(h) / 200, "the picture"); }
    check(paint.wide(keys::kCondensed, 20, "") == 0 && paint.wide(keys::kPlain, 20, "WWWW") > paint.wide(keys::kPlain, 20, "ii"), "how wide words are");
}

// How loud the sounds are, on the third side of the page.
static const char *kSounds = "radio|Radio Calls|s|1|1|1||0|Dispatch talks.;vol_radio|Dispatch|w|100|100|150|radio_check|100|The radio.;vol_hacks|Hacks|v|100|100|150|lock_note_3|60|Locks.;vol_app|App|v|100|100|150|app_page|40|Clicks.";
static void sound_alone()
{
    keys::Page p; uint64_t now = 1000; keys::Input none, in; Notes d; std::string file; int loud = -1; const auto R = keys::Page::kNothing, C = keys::Page::kChanged;
    const auto step = [&](const keys::Input &i) { now += 20; const auto r = p.step(i, now); p.paint(d); check(!d.out, "off the screen"); return r; };
    const auto tap = [&](std::vector<int> vks) { keys::Input i; for (int v : vks) i.keys[static_cast<size_t>(v)] = true; const auto r = step(i); const auto q = step(none); return r != R ? r : q; };
    const auto hit = [&](uint32_t b, bool ps = false) { keys::Input i; i.pad = b; i.ps = ps; const auto r = step(i); keys::Input o; o.ps = ps; const auto q = step(o); return r != R ? r : q; };
    const auto heard = [&](int wait) { std::string out; for (int i = 0; i <= wait; i += 20) { now += 20; if (p.sample(now, file, loud)) out += (out.empty() ? "" : " ") + file + " " + std::to_string(loud); } return out; };
    check(p.load("scan|Open Scanner|g|Z|Z|c|LB+DPAD_LEFT|LB+DPAD_LEFT|Scanner and app|Scans.;run|Run Hack|g|ENTER|ENTER|b|A|A||Runs it."), "list"); p.open(); step(none); hit(0x200); hit(0x200); check(p.side() == 1 && !d.has("SOUND"), "a side for sounds without a list of them");
    for (const char *odd : {"x", "a|b|q|1|1|1|||", "a|b|v|1|1|1||", "a|b|v|x|1|1||0|", "a|b|v|200|100|150||0|", "a|b|v|-1|100|150||0|", "a||v|1|1|1||0|", "a|b|v|1|1|0||0|", "a|b|v|99999|1|1||0|"}) check(!p.load_sounds(odd) && p.levels().empty(), odd);
    check(p.load_sounds(kSounds) && p.levels().size() == 4 && p.sounds() == "radio|1 vol_radio|100 vol_hacks|100 vol_app|100", "the list of sounds"); const std::string keys_were = p.saved();
    // There and back, by buttons and by keys. The arrows stay with the two sides they belong to, for here they turn the volume.
    p.open(); step(none); hit(0x100); check(p.side() == 0 && d.has("SOUND") && !d.has("Radio Calls"), "LB"); hit(8); hit(8); check(p.side() == 1, "the d-pad goes to the sounds"); hit(2); hit(0x200); check(p.side() == 2 && p.selected() == 0 && d.has("Radio Calls") && d.has("Dispatch") && d.has("Hacks") && d.has("App") && d.has("Restore Defaults") && d.has("On") && d.has("100%") && d.has("Dispatch talks.") && d.has("RADIO CALLS") && !d.has("Open Scanner") && !d.has("SCANNER AND APP"), "what is on the side"); hit(0x200); check(p.side() == 2, "beyond the last"); hit(0x100); check(p.side() == 1 && p.selected() == 0 && d.has("Open Scanner"), "back"); tap({'E'}); check(p.side() == 2, "E"); tap({'Q'}); tap({'Q'}); check(p.side() == 0, "Q"); tap({'E'}); tap({'E'});
    // The switch.
    check(tap({0x0D}) == C && p.levels()[0].value == 0 && d.has("Off") && heard(400).empty(), "Enter switches off"); check(hit(4) == R && p.levels()[0].value == 0, "left is off already"); check(hit(8) == C && d.has("On"), "right is on"); check(hit(0x1000) == C && hit(0x4000) == C && p.levels()[0].value == 1, "X puts it back");
    // The volumes. The voice waits until nobody turns it any more, the others are heard at once.
    tap({0x28}); check(p.selected() == 1 && d.has("The radio.") && d.has("LISTEN"), "down"); for (int i = 0; i < 3; ++i) { check(tap({0x25}) == C, "left"); check(heard(60).empty(), "the voice begins at every step"); } check(p.sounds() == "radio|1 vol_radio|70 vol_hacks|100 vol_app|100" && d.has("70%"), "quieter"); check(heard(400) == "radio_check 70" && heard(900).empty(), "it is heard once"); check(hit(0x1000) == R && heard(400) == "radio_check 70", "LISTEN"); check(hit(0x4000) == C && p.levels()[1].value == 100 && heard(400) == "radio_check 100", "X");
    hit(2); check(hit(8) == C && heard(20) == "lock_note_3 66", "louder, as loud as the mod plays it"); for (int i = 0; i < 4; ++i) hit(8); check(p.levels()[2].value == 150 && hit(8) == R && heard(20) == "lock_note_3 90", "the most"); (void)heard(20); check(hit(8) == R && heard(400).empty(), "there is no more");
    // Held: again and again, down to nothing, which is silence.
    in = none; in.stick = 4; int steps = 0; for (int i = 0; i < 200; ++i) steps += step(in) == C; step(none); check(steps == 15 && p.levels()[2].value == 0 && d.has("0%"), "the stick, held"); check(heard(20) == "lock_note_3 0", "0 is not told");
    // An odd number goes to the next full one.
    check(p.load_sounds("vol_radio|Dispatch|v|37|100|150|radio_check|100|"), "37"); check(tap({0x25}) == R, "the last line is picked, not the volume"); tap({0x26}); check(tap({0x25}) == C && p.levels()[0].value == 30, "one down from 37"); check(p.load_sounds(kSounds), "again");
    // The mouse: a click on the bar, held on to, across another line and off the screen, and let go.
    p.open(); step(none); step(none); const float y = 143.2f + 68.5f * 1.5f; in = none; in.x = 700; in.y = y; step(in); check(p.selected() == 1, "the mouse"); in.keys[1] = true; check(step(in) == C && p.levels()[1].value == 70, "a click on the bar"); in.x = 860; check(step(in) == C && p.levels()[1].value == 150, "drag"); in.y += 68.5f; in.x = 660; step(in); check(p.selected() == 1 && p.levels()[1].value == 50 && p.levels()[2].value == 100, "it takes hold of the next one"); in.x = in.y = -1; check(step(in) == R && p.levels()[1].value == 50, "off the screen"); in.x = 760; in.y = y; in.keys[1] = false; step(in); check(p.levels()[1].value == 50, "let go"); (void)heard(400); in.x = 200; step(in); in.keys[1] = true; check(step(in) == R && heard(400) == "radio_check 50", "a click on the name is to listen"); in = none; in.x = 200; in.y = 143.2f + 30; step(in); in.keys[1] = true; check(step(in) == C && p.levels()[0].value == 0, "a click on the switch");
    in = none; in.x = 100; in.y = 90; step(in); in.keys[1] = true; check(step(in) == R && p.side() == 0 && p.levels()[0].value == 0, "a click on KEYBOARD"); step(none); in.keys[1] = false; hit(0x200); hit(0x200);
    const std::string look = p.look(); step(none); step(none); check(p.look() == look, "it draws for nothing"); hit(8); check(p.look() != look, "it misses a change"); hit(1); check(p.selected() == 4 && d.has("Every sound as loud as it was."), "the last line"); check(hit(0x1000) == C && p.sounds() == "radio|1 vol_radio|100 vol_hacks|100 vol_app|100" && p.saved() == keys_were, "everything back, and only here"); check(hit(0x2000) == keys::Page::kClose, "B closes"); p.open(); step(none); check(p.side() == 2, "it forgets the side"); check(p.load_sounds("") && p.side() == 0 && !p.empty(), "no sounds any more");
    // The files: louder, quieter, never beyond what fits, and nonsense.
    std::vector<char> wav(44 + 8); std::memcpy(wav.data(), "RIFF\0\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0", 24); const uint16_t bits = 16; std::memcpy(wav.data() + 34, &bits, 2); std::memcpy(wav.data() + 36, "data\x08\0\0\0", 8); const int16_t tones[4] = {1000, -1000, 30000, -30000}; std::memcpy(wav.data() + 44, tones, 8);
    const auto first = [](const std::vector<char> &w, size_t i) { int16_t v = 0; std::memcpy(&v, w.data() + 44 + i * 2, 2); return static_cast<int>(v); }; auto w = wav; check(sample::louder(w, 100) && w == wav, "100 is as it was"); check(sample::louder(w, 150) && first(w, 0) == 1500 && first(w, 1) == -1500 && first(w, 2) == 32767 && first(w, 3) == -32768, "150"); w = wav; check(sample::louder(w, 0) && first(w, 2) == 0, "0"); w = wav; w[40] = 9; check(!sample::louder(w, 50), "a file that is cut off"); w = wav; w[34] = 8; check(!sample::louder(w, 50), "8 bits"); w.resize(20); check(!sample::louder(w, 50), "too short");
    check(sample::proper("radio_check") && !sample::proper("") && !sample::proper("..\\x") && !sample::proper("a/b") && !sample::proper("a.b"), "names of files"); for (const char *n : {"radio_check", "lock_note_3", "app_page"}) { auto real = sample::read(L"..\\patchbay_sounds\\" + std::wstring(n, n + std::strlen(n)) + L".wav"); check(!real.empty() && sample::louder(real, 50), n); }
}

int main(int, char **argv)
{
    // Two runs side by side, because both have to wait a lot: "menu" the pause menu, "shop" everything else.
    const bool menu = std::strcmp(argv[3], "menu") == 0;
    if (menu)
        page_alone();
        sound_alone();
    g_base = num(VirtualAlloc(nullptr, 184995840, MEM_RESERVE, PAGE_NOACCESS));
    const uint64_t hash = 0x1FC70F329BB6F5B9ull;
    VirtualAlloc(reinterpret_cast<void *>(g_base + 0x0446A000), 0x2000, MEM_COMMIT, PAGE_READWRITE);
    HMODULE lib = LoadLibraryA(argv[1]);
    if (!lib) { std::printf("FAIL  the plugin does not load: %lu\n", GetLastError()); return 1; }
    const auto init = reinterpret_cast<vise_plugin_entry_fn>(reinterpret_cast<void *>(GetProcAddress(lib, "vise_plugin_init")));
    const auto stop = reinterpret_cast<vise_plugin_shutdown_fn>(reinterpret_cast<void *>(GetProcAddress(lib, "vise_plugin_shutdown")));
    if (!init || !stop) { std::printf("FAIL  it has no way in or out\n"); return 1; }
    vise_host_api_v1 host{};
    host.size = sizeof(host); host.abi_major = VISE_ABI_MAJOR; host.abi_minor = VISE_ABI_MINOR;
    host.log = h_log; host.register_tick = h_tick; host.unregister_tick = h_untick; host.query_capability = h_cap; host.target_image = h_image;
    host.register_hook = h_hook; host.unregister_hook = h_unhook; host.subscribe_event = h_sub; host.unsubscribe_event = h_unsub; host.emit_event = h_emit;
    host.register_pause_entry = h_entry; host.unregister_pause_entry = h_unentry; host.set_pause_page_active = h_page;
    vise_plugin_info_v1 info{};
    const auto tick = [] { const auto now = g_waiting; g_waiting.clear(); for (auto &[what, json] : now) deliver(what, json); if (g_tick) g_tick(nullptr, 0.016); };
    const auto answer = [](const char *what) { const bool ok = !g_events.empty() && g_events.back() == std::string("patchbay.alarm.state \"") + what + "\""; g_events.clear(); return ok; };
    // The game's code: headers, a table of functions, and functions that set the alarm bit in every way a compiler does it, and some that do something else.
    const auto game_code = [&] {
        auto *base = reinterpret_cast<uint8_t *>(g_base); VirtualAlloc(base, 0x3000, MEM_COMMIT, PAGE_READWRITE); auto *code = static_cast<uint8_t *>(VirtualAlloc(base + 0x00500000, 0x10000, MEM_COMMIT, PAGE_EXECUTE_READWRITE)); std::memset(code, 0x90, 0x10000);
        auto *dos = reinterpret_cast<IMAGE_DOS_HEADER *>(base); dos->e_magic = IMAGE_DOS_SIGNATURE; dos->e_lfanew = 0x100; auto *nt = reinterpret_cast<IMAGE_NT_HEADERS64 *>(base + 0x100);
        nt->Signature = IMAGE_NT_SIGNATURE; nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64); nt->FileHeader.NumberOfSections = 2; auto *part = reinterpret_cast<IMAGE_SECTION_HEADER *>(nt + 1);
        part[0].VirtualAddress = 0x00500000; part[0].Misc.VirtualSize = 0x10000; part[0].Characteristics = IMAGE_SCN_MEM_EXECUTE; part[1].VirtualAddress = 0x1000; part[1].Misc.VirtualSize = 0x1000;
        struct Piece { uint32_t begin, end; std::vector<uint8_t> code; int chained; };
        const std::vector<Piece> all_of = {
            {0x00501000, 0x00501100, {0x81, 0x89, 0x8C, 4, 0, 0, 0, 1, 0, 0}, 0},        // or dword [rcx+48C], 100
            {0x00502000, 0x00502100, {0x41, 0x80, 0x88, 0x25, 1, 0, 0, 1}, 0},           // or byte [r8+125], 1
            {0x00503000, 0x00503100, {0x0F, 0xBA, 0xAB, 0x8C, 4, 0, 0, 8}, 0},           // bts dword [rbx+48C], 8
            {0x00504000, 0x00504100, {0x8B, 0x91, 0x24, 1, 0, 0, 0x0F, 0xBA, 0xEA, 8, 0x89, 0x91, 0x24, 1, 0, 0}, 0}, // mov edx; bts edx, 8; mov back
            {0x00505000, 0x00505100, {0x81, 0x8C, 0x24, 0x8C, 4, 0, 0, 0, 1, 0, 0}, 0},  // the same with a scale byte; VISE cannot move this one
            {0x00506000, 0x00506100, {0x09, 0x81, 0x8C, 4, 0, 0}, 0},                    // or [rcx+48C], eax: who knows
            {0x00507000, 0x00509000, {0x81, 0x89, 0x8C, 4, 0, 0, 0, 1, 0, 0}, 0},        // long: does more than that
            {0x0050A000, 0x0050A100, {0x81, 0x89, 0x8C, 4, 0, 0, 0, 2, 0, 0}, 0},        // another bit
            {0x0050B000, 0x0050B100, {0x81, 0xA1, 0x8C, 4, 0, 0, 0, 1, 0, 0}, 0},        // and, not or
            {0x0050C000, 0x0050C100, {0x90}, 0}, {0x0050D000, 0x0050D100, {0x81, 0x89, 0x8C, 4, 0, 0, 0, 1, 0, 0}, 0x0050C000}}; // a piece of the one before
        uint32_t *table = reinterpret_cast<uint32_t *>(base + 0x1000); uint8_t *infos = base + 0x2000; uint32_t n = 0;
        for (const auto &p : all_of) { std::memcpy(code + (p.begin - 0x00500000) + 0x40, p.code.data(), p.code.size()); table[n * 3] = p.begin; table[n * 3 + 1] = p.end; table[n * 3 + 2] = 0x2000 + n * 32; uint8_t *u = infos + n * 32; u[0] = p.chained != 0 ? 0x21 : 1; u[2] = 1; if (p.chained != 0) std::memcpy(u + 4 + 4, table + (n - 1) * 3, 12); ++n; }
        nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION] = {0x1000, n * 12};
    };
    // PlayStation controllers: what they send, byte by byte. The first is what a DualSense sent by cable on 2026-12-24 with L1 and d-pad left held.
    {
        ps::State q; const auto is = [&](uint16_t down, int lt, int rt, int lx, int ly) { return q.buttons == down && q.lt == lt && q.rt == rt && q.lx == lx && q.ly == ly; };
        uint8_t cable[64] = {0x01, 0x84, 0x81, 0x82, 0x7D, 0, 0, 9, 0x06, 0x01, 0x00};
        check(ps::parse(ps::kDualSense, cable, 64, q) && is(0x0104, 0, 0, 1028, -257), "DualSense by cable");
        uint8_t full[78] = {0x31, 0x10, 0x00, 0xFF, 0x80, 0x80, 0x40, 0xFF, 9, 0x28, 0xF0, 0x00};
        check(ps::parse(ps::kDualSense, full, 78, q) && is(0x1000 | 0x20 | 0x10 | 0x40 | 0x80, 0x40, 0xFF, -32768, -32639), "DualSense by Bluetooth: Cross, Create, Options, L3, R3, stick down left");
        uint8_t small[78] = {0x01, 0xFF, 0x00, 0x80, 0x80, 0x81, 0x02, 0x00, 0x10, 0x20};
        check(ps::parse(ps::kDualSense, small, 78, q) && is(0x8000 | 0x1 | 0x8 | 0x200, 0x10, 0x20, 32639, 32767), "DualSense by Bluetooth, the short report: Triangle, R1, up right");
        check(ps::parse(ps::kDualSense, small, 10, q) && q.buttons == (0x8000 | 0x1 | 0x8 | 0x200), "the short report, cut");
        uint8_t four[64] = {0x01, 0x80, 0x80, 0x80, 0x80, 0x54, 0x01, 0x00, 0xFF, 0x00};
        check(ps::parse(ps::kDualShock, four, 64, q) && is(0x4000 | 0x2000 | 0x2 | 0x100, 0xFF, 0, 0, 0), "DualShock 4 by cable: Square, Circle, down, L1");
        uint8_t blue[78] = {0x11, 0xC0, 0x00, 0x80, 0x80, 0x80, 0x80, 0x18, 0x00, 0x00, 0x00, 0x80};
        check(ps::parse(ps::kDualShock, blue, 78, q) && is(0x4000, 0, 0x80, 0, 0), "DualShock 4 by Bluetooth");
        uint8_t odd[78] = {0x02}; check(!ps::parse(ps::kDualSense, odd, 78, q) && !ps::parse(ps::kDualSense, cable, 5, q) && !ps::parse(ps::kDualShock, full, 78, q), "nonsense counts as a press");
        check(ps::kind_of(L"\\\\?\\HID#VID_054C&PID_0CE6&MI_03#8&15ef&0&0000#{4d1e}") == ps::kDualSense && ps::kind_of(L"\\\\?\\hid#{00001124-0000}_vid&0002054c_pid&0ce6#9&1") == ps::kDualSense
            && ps::kind_of(L"hid#vid_054c&pid_09cc#1") == ps::kDualShock && ps::kind_of(L"hid#vid_054c&pid_1234#1") == ps::kNone && ps::kind_of(L"hid#vid_045e&pid_0ce6#1") == ps::kNone, "which one it is");
    }
    // Controllers. Without VISE's file for them there are none, and the mod knows that the plugin is there.
    g_stamp = 1; check(init(&host, &info) == VISE_OK, "init"); tick(); check(g_events.size() == 1 && g_events[0] == "patchbay.pads \"off\"", "controllers out of nowhere"); g_events.clear();
    HMODULE of_vise = LoadLibraryA(argv[2]); if (!of_vise) { std::printf("FAIL  no pretend controllers: %lu\n", GetLastError()); return 1; }
    const auto from_vise = [&](const char *what) { return reinterpret_cast<void *>(GetProcAddress(of_vise, what)); };
    HMODULE x = of_vise;
    if (!menu) { // where Windows' own file cannot be had it is VISE's, and a keyboard that plays a controller is none one can touch
        reinterpret_cast<void(__cdecl *)(int, int, int, int, int, int)>(from_vise("test_pad"))(0, 1, 0x1000, 0, 0, 0); reinterpret_cast<void(__cdecl *)(int, int)>(from_vise("test_made_up"))(0, 1);
        for (int i = 0; i < 8; ++i) tick();
        check(!g_events.empty() && g_events.back() == "patchbay.pads \"4096 0 0 0 0 0 0 0 0 0\"" && said("are read from VISE") == 1, "without Windows' own file");
        stop(&host); g_log.clear(); g_events.clear(); check(init(&host, &info) == VISE_OK, "once more");
    }
    { char path[MAX_PATH]; GetModuleFileNameA(of_vise, path, MAX_PATH); std::string p(path); p = p.substr(0, p.rfind('\\') + 1) + "windows_xinput.dll"; x = LoadLibraryA(p.c_str()); if (!x) { std::printf("FAIL  no pretend Windows\n"); return 1; } }
    const auto vise_asked = reinterpret_cast<int(__cdecl *)()>(from_vise("test_asked")); const int asked_before = vise_asked();
    const auto pad = reinterpret_cast<void(__cdecl *)(int, int, int, int, int, int)>(reinterpret_cast<void *>(GetProcAddress(x, "test_pad"))); // slot, there, buttons, right trigger, left stick across, up
    const auto asked = reinterpret_cast<int(__cdecl *)()>(reinterpret_cast<void *>(GetProcAddress(x, "test_empty_asked")));
    const auto turns = [&](int n) { for (int i = 0; i < n; ++i) tick(); };
    const auto last = [&](const char *what) { return !g_events.empty() && g_events.back() == std::string("patchbay.pads \"") + what + "\""; };
    const auto made_up = reinterpret_cast<void(__cdecl *)(int, int)>(reinterpret_cast<void *>(GetProcAddress(x, "test_made_up")));
    // The line in the pause menu, with VISE's overlay off as it is with frame generation.
    if (menu) {
        stop(&host);
        const auto order = [&](const std::string &json) { const auto subs = g_subs; for (auto &[id, sub] : subs) if (sub.first == "patchbay.menu") sub.second(nullptr, view(sub.first), view(json)); };
        g_log.clear(); g_events.clear(); check(init(&host, &info) == VISE_OK, "init"); order("\"on\""); check(g_label.empty() && said("does not take a line") == 1, "a VISE without a pause menu");
        g_menus = true; g_entry_answer = VISE_ERR_OUT_OF_MEMORY; order("\"on\""); check(g_label.empty() && said("does not take a line") == 2, "a full pause menu"); g_entry_answer = VISE_OK;
        order("\"on\""); check(g_label == "Patchbay" && g_entry.flags == VISE_PAUSE_ENTRY_FLAG_TOP_LEVEL && g_entry.size == sizeof(g_entry) && said("is in the pause menu") == 1, "it is not in the pause menu"); order("\"on\""); check(said("is in the pause menu") == 1, "twice");
        if (g_entry.on_select == nullptr) { std::printf("panel: FAILED\n"); return 1; } check(g_entry.on_select(nullptr, vise_handle_t{701}) == 1 && !g_events.empty() && g_events.back() == "patchbay.page \"open\"", "to pick it does nothing");
        order("\"\""); check(g_label.empty(), "the mod goes, the line stays"); order("\"on\""); check(g_label == "Patchbay", "a second time");
        // Next to Vice Patch. First as it was up to 2.12, which is what a player saw; then with this plugin.
        {
            order("\"\""); const HMODULE other = LoadLibraryA("build\\test\\VicePatch.dll"); if (!other) { std::printf("FAIL  no pretend Vice Patch\n"); return 1; } g_log.clear(); g_hooks.clear();
            const auto add = reinterpret_cast<void(__cdecl *)(void *, void *(*)(void *), void (*)(void *, void *))>(reinterpret_cast<void *>(GetProcAddress(other, "vp_add"))); void *const list_was = pause_list(); check(menu_reads(list_was, false, [&] { add(list_was, &copy_node, &link_node); }) == "Settings, Patchbay, Settings", "the clash is not what was seen");
            order("\"on\""); for (int i = 0; i < 5; ++i) tick(); check(g_label.empty() && g_hooks.empty(), "it does not wait for Vice Patch");
            // The game's functions, and Vice Patch in front of the one for presses, through a jump nearby.
            const auto room = [&](uint32_t at) { return static_cast<uint8_t *>(VirtualAlloc(reinterpret_cast<void *>((g_base + at) & ~0xFFFull), 0x2000, MEM_COMMIT, PAGE_EXECUTE_READWRITE)) + (at & 0xFFF); }; uint8_t *route = room(0x022BEE30), *copy = room(0x040786E0), *link = room(0x04FB59E0), *island = room(0x022D0000);
            std::memcpy(copy, neighbour_copy, sizeof(neighbour_copy)); const uint8_t rest[] = {0x48, 0x89, 0xF9, 0x48, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x20, 0x5B, 0x5F, 0x5E, 0x41, 0x5E, 0x41, 0x5F, 0xC3}; std::memcpy(copy + sizeof(neighbour_copy), rest, sizeof(rest)); const uint64_t to_copy = num(reinterpret_cast<void *>(&copy_node)); std::memcpy(copy + sizeof(neighbour_copy) + 5, &to_copy, 8); std::memcpy(link, neighbour_link, sizeof(neighbour_link));
            island[0] = 0xFF; island[1] = 0x25; std::memset(island + 2, 0, 4); const uint64_t to_route = num(reinterpret_cast<void *>(GetProcAddress(other, "vp_route"))); std::memcpy(island + 6, &to_route, 8); route[0] = 0xE9; const int32_t rel = static_cast<int32_t>(island - (route + 5)); std::memcpy(route + 1, &rel, 4);
            tick(); check(g_label == "Patchbay" && g_hooks.size() == 1 && g_hooks.count(0x04FB59E0) == 1 && said("next to the lines of Vice Patch") == 1, "no line next to Vice Patch"); const auto with = reinterpret_cast<void (*)(void *, void *)>(g_hooks[0x04FB59E0]);
            for (const bool vise_first : {false, true}) { void *l = pause_list(); const std::string reads = menu_reads(l, vise_first, [&] { add(l, &copy_node, with); }); check(reads == "Settings, Patchbay, Mods, Exit game", reads.c_str()); std::vector<std::string> names; for (void *r : nodes(l)) names.push_back(name(r)); std::sort(names.begin(), names.end()); check(names.size() == 10 && std::adjacent_find(names.begin(), names.end()) == names.end(), "two rows with one name"); }
            tick(); tick(); check(said("side by side") == 1, "the log says nothing of it");
            // Only for Vice Patch, only with a line, and only in a list as the game makes it.
            const auto untouched = [&](void *l, const char *what) { const size_t was = nodes(l).size(); add(l, &copy_node, with); check(nodes(l).size() == was + 2, what); }; void *l = pause_list(); void *mine = copy_node(nodes(l)[5]); with(mine, nodes(l)[5]); check(nodes(l).size() == 8, "a call from somebody else"); untouched(l, "a list with a row of another mod");
            l = pause_list(); on<uint8_t>(on<void *>(nodes(l)[5], 0x48), 0x1A) = 0; untouched(l, "a name that is not the row's own"); l = pause_list(); add(l, &copy_node, with); check(nodes(l).size() == 10, "it has stopped working");
            order("\"\""); check(g_label.empty(), "the mod goes, the line next to Vice Patch stays"); untouched(pause_list(), "a row without a line for it"); order("\"on\""); l = pause_list(); add(l, &copy_node, with); check(nodes(l).size() == 10, "the line is back"); l = pause_list(); on<void *>(nodes(l)[2], 0x48) = reinterpret_cast<void *>(uint64_t{0x10}); add(l, &copy_node, with); check(nodes(l).size() == 9, "nonsense in memory"); untouched(pause_list(), "it goes on after a fault"); stop(&host); check(g_subs.empty(), "stop");
            // Where the game's functions are others, Vice Patch's lines stay whole, and Patchbay has none.
            copy[3] ^= 1; g_log.clear(); g_hooks.clear(); check(init(&host, &info) == VISE_OK, "init"); order("\"on\""); for (int i = 0; i < 5; ++i) tick(); check(g_label.empty() && g_hooks.empty() && said("it would break those of Vice Patch") == 1, "it breaks Vice Patch's lines"); order("\"on\""); copy[3] ^= 1; stop(&host);
            FreeLibrary(other); check(GetModuleHandleA("VicePatch.dll") == nullptr, "the pretend Vice Patch stays"); g_log.clear(); check(init(&host, &info) == VISE_OK, "init"); tick(); order("\"on\""); check(g_label == "Patchbay" && said("next to") == 0, "without Vice Patch");
        }
        // The page over it, in a window off the screen that plays the game. Nothing ticks, as in the paused game.
        const auto list = [&](const std::string &json) { const auto subs = g_subs; for (auto &[id, sub] : subs) if (sub.first == "patchbay.list") sub.second(nullptr, view(sub.first), view(json)); };
        const auto newest = [&] { const Hold h(g_lock); return g_events.empty() ? std::string() : g_events.back(); }; const auto until_so = [&](const std::function<bool()> &so, int ms = 3000) { for (int i = 0; i < ms / 5 && !so(); ++i) Sleep(5); return so(); };
        const auto page = [&] { HWND w = nullptr; while ((w = FindWindowExW(nullptr, w, L"PatchbayPage", nullptr)) != nullptr) { DWORD who = 0; GetWindowThreadProcessId(w, &who); if (who == GetCurrentProcessId()) return w; } return w; }; const auto shown = [&] { const HWND w = page(); return w != nullptr && IsWindowVisible(w); };
        const auto pick = [&] { { const Hold h(g_lock); g_events.clear(); g_log.clear(); } return g_entry.on_select(nullptr, vise_handle_t{701}); }; const auto press = [&](uint32_t kind = VISE_PAUSE_CMD_UNKNOWN) { vise_pause_command_v1 c{}; c.size = sizeof(c); c.kind = kind; return g_entry.on_command(nullptr, vise_handle_t{701}, &c); };
        const auto hit = [&](int buttons, int across = 0, int up = 0) { pad(0, 1, buttons, 0, across, up); Sleep(60); pad(0, 1, 0, 0, 0, 0); Sleep(60); };
        const std::string rows = "\"scan|Open Scanner|g|Z|Z|c|LB+DPAD_LEFT|LB+DPAD_LEFT|Scanner|Scans.;run|Run Hack|g|ENTER|ENTER|b|A|A||Runs.\"", open = "patchbay.page \"open\""; pad(0, 1, 0, 0, 0, 0); for (int i = 1; i < 4; ++i) pad(i, 0, 0, 0, 0, 0); tick();
        list(rows); check(pick() == 1 && newest() == open && said("window was not found") == 1 && g_page_on == 0 && press() == 0, "no window of the game");
        WNDCLASSW kind{}; kind.lpfnWndProc = &DefWindowProcW; kind.lpszClassName = L"sgaWindowClass"; kind.hInstance = GetModuleHandleW(nullptr); RegisterClassW(&kind); const HWND focus = GetForegroundWindow();
        const HWND window = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, L"sgaWindowClass", L"", WS_POPUP, -6000, -5000, 800, 450, nullptr, nullptr, kind.hInstance, nullptr); ShowWindow(window, SW_SHOWNOACTIVATE);
        const auto fits = [&] { RECT a{}, b{}; GetWindowRect(window, &a); return page() != nullptr && GetWindowRect(page(), &b) && EqualRect(&a, &b); };
        list("\"x|y\""); check(said("makes no sense") == 1 && pick() == 1 && newest() == open && g_page_on == 0, "a list that makes no sense"); list(rows); g_page_answer = VISE_ERR_ALREADY_REGISTERED; check(pick() == 1 && newest() == open && said("does not hand over") == 1 && !shown(), "another page is there"); g_page_answer = VISE_OK;
        pad(0, 1, 0x1000, 0, 0, 0); check(pick() == 1 && g_page_on == 1 && press() == 1 && until_so(shown) && fits() && said("the page is on the screen, 800 x 450") == 1 && newest().empty(), "the page does not come up over the pause menu");
        const auto style = GetWindowLongPtrW(page(), GWL_EXSTYLE); check((style & WS_EX_TRANSPARENT) == 0 && (style & WS_EX_LAYERED) != 0 && (style & WS_EX_TOPMOST) != 0 && (style & WS_EX_NOACTIVATE) != 0 && GetForegroundWindow() == focus, "clicks go through it, or it takes the focus"); g_page_on = 0; check(until_so([] { return g_page_on == 1; }), "a pause menu that is built anew gets the presses");
        Sleep(60); pad(0, 1, 0, 0, 0, 0); Sleep(60); check(pick() == 1 && newest().empty(), "picked twice"); hit(8); hit(0, 0, -30000); hit(0x1000); check(newest().empty(), "changed too early"); hit(0x8000); check(until_so([&] { return newest() == "patchbay.binds \"scan|Z|LB+DPAD_LEFT run|ENTER|Y\""; }), "a changed button does not get to the mod");
        SetWindowPos(window, nullptr, -6100, -5100, 1280, 720, SWP_NOZORDER | SWP_NOACTIVATE); check(until_so(fits), "it stays where the window was"); list("\"x|y\""); check(shown(), "a list while it is open");
        pad(0, 1, 0x2000, 0, 0, 0); check(until_so([&] { return !shown(); }) && press() == 1, "B does not close it, or gets to the pause menu as well"); Sleep(400); check(press() == 1, "B is still held"); pad(0, 1, 0, 0, 0, 0); check(until_so([&] { return press() == 0; }) && g_page_on == 0 && newest() != open && said("pause menu: closed") == 1, "the pause menu does not get its presses back");
        // The same pause, once more: what was changed is still there. Then the game goes on without anybody having closed the page.
        check(pick() == 1 && until_so(shown), "a second time"); hit(8); hit(2); hit(0x4000); check(until_so([&] { return newest() == "patchbay.binds \"scan|Z|LB+DPAD_LEFT run|ENTER|A\""; }), "it has forgotten the button"); Sleep(500); check(shown(), "it closes by itself"); for (int i = 0; i < 100 && shown(); ++i) { tick(); Sleep(10); } check(!shown() && until_so([&] { return press() == 0; }) && said("the game goes on") == 1, "it stays when the game goes on");
        // Where scripts run in the pause menu too, that says nothing.
        pick(); for (int i = 0; i < 150; ++i) { tick(); Sleep(10); } check(shown(), "ticks close it though they never stood still"); hit(0x2000); check(until_so([&] { return press() == 0; }), "closed");
        // The volumes: they go to the mod by themselves, and are heard in the paused game, here without a sound. A list that makes no sense takes only them away.
        const auto sounds = [&](const std::string &json) { const auto subs = g_subs; for (auto &[id, sub] : subs) if (sub.first == "patchbay.sounds") sub.second(nullptr, view(sub.first), view(json)); }; sounds("\"" + std::string(kSounds) + "\"");
        pick(); check(until_so(shown), "with volumes"); hit(0x200); hit(0x200); hit(2); hit(4); check(until_so([&] { return newest() == "patchbay.volumes \"radio|1 vol_radio|90 vol_hacks|100 vol_app|100\""; }), "a volume does not get to the mod"); check(until_so([&] { return said("plays radio_check, 90") == 1; }) && said("is not heard") == 0, "the voice is not played"); hit(2); hit(8); check(until_so([&] { return said("plays lock_note_3, 66") == 1; }), "the beep is not played"); { const Hold h(g_lock); bool keys_too = false; for (const auto &e : g_events) keys_too = keys_too || e.rfind("patchbay.binds", 0) == 0; check(!keys_too, "the keys go along"); }
        sounds("\"\""); check(shown(), "a list while it is open"); hit(0x2000); check(until_so([&] { return press() == 0; }), "closed"); pick(); check(until_so(shown), "once more"); hit(0x4000); check(until_so([&] { return newest() == "patchbay.volumes \"radio|1 vol_radio|90 vol_hacks|110 vol_app|100\""; }) || newest().empty(), "the sounds are gone"); hit(0x100); hit(0x100); hit(0x2000); check(until_so([&] { return press() == 0; }), "closed again");
        sounds("\"a|b\""); check(said("the list of volumes makes no sense") == 1, "odd volumes"); pick(); check(until_so(shown) && newest().empty(), "no page without volumes"); hit(0x200); hit(0x200); hit(0x4000); check(until_so([&] { return newest().rfind("patchbay.binds", 0) == 0; }), "the keys do not work without volumes"); hit(0x100); hit(0x2000); check(until_so([&] { return press() == 0; }), "closed, without volumes");
        // A controller that only the game hears: it is told what to do, and then the mod's own page comes.
        pad(0, 0, 0, 0, 0, 0); pick(); check(until_so(shown), "without a controller"); Sleep(1300); press(VISE_PAUSE_CMD_ACCEPT); Sleep(600); check(shown(), "no time to read it"); check(until_so([&] { return newest() == open; }, 7000) && !shown() && until_so([&] { return press() == 0; }) && said("only the game hears") == 1, "nobody gets anywhere with such a controller");
        // The mod goes while it is open, and VISE does.
        pick(); check(until_so(shown), "open"); order("\"\""); check(!shown() && page() == nullptr && g_page_on == 0 && g_label.empty(), "the mod goes, the page stays"); order("\"on\""); pick(); check(until_so(shown), "open again"); stop(&host); check(!shown() && page() == nullptr && g_page_on == 0 && g_label.empty() && g_subs.empty(), "something is left behind"); DestroyWindow(window);
        std::printf("%s\n", g_bad == 0 ? "panel, pause menu: all checks passed" : "panel, pause menu: FAILED");
        return g_bad == 0 ? 0 : 1;
    }
    pad(0, 1, 0x1000, 0, 0, 0); turns(8); check(last("4096 0 0 0 0 0 0 1 0 0") && g_events.size() == 1 && said("1 Xbox controllers connected") == 1 && said("are read from Windows") == 1, "one controller alone is not passed on");
    made_up(0, 1); turns(1); check(last("4096 0 0 0 0 0 0 1 0 0"), "VISE is asked what is real, where Windows says it");
    check(asked() <= 4, "it keeps asking for controllers that are not there"); turns(50); check(asked() <= 4, "it asks all the time");
    pad(2, 1, 0, 0, 0, 0); Sleep(2100); turns(5); check(last("4096 0 0 0 0 0 0 1 0 0") && said("2 Xbox controllers connected, all are read") == 1, "the second one is not noticed");
    pad(2, 1, 0x0104, 255, -32768, 9000); turns(1); check(last("4356 0 1000 -1000 46 0 0 1 0 0"), "they are not put together"); size_t sent = g_events.size(); turns(20); check(g_events.size() == sent, "it says the same again and again"); Sleep(2050); turns(20); check(g_events.size() == ++sent && last("4356 0 1000 -1000 46 0 0 1 0 0"), "a mod that was loaded anew hears nothing of it");
    pad(0, 1, 0, 0, 7849, 20000); turns(1); check(last("260 0 1000 -1000 487 0 0 1 0 0"), "the stronger one of two sticks"); check(said("buttons come from controller 1") == 1 && said("buttons come from controller 3") == 1, "which one is used");
    pad(2, 0, 0, 0, 0, 0); turns(1); check(last("0 0 0 0 487 0 0 1 0 0"), "one again"); pad(0, 0, 0, 0, 0, 0); turns(3); check(last("off") && g_events.size() == sent + 3, "none");
    // What VISE holds back while its menu is open does not get to the mod either.
    const auto back = reinterpret_cast<void(__cdecl *)(unsigned)>(from_vise("test_held_back")); pad(0, 1, 0x1101, 200, 20000, 0); Sleep(2050); turns(6); check(last("4353 0 784 487 0 0 0 1 0 0"), "all of it"); back(0x1000); turns(1); check(last("257 0 784 487 0 0 0 1 0 0"), "A while the menu is open"); back(0xFFFF); turns(1); check(last("0 0 0 0 0 0 0 1 0 0"), "everything held back"); back(0); turns(1); check(last("4353 0 784 487 0 0 0 1 0 0"), "and given back");
    // VISE is only to be asked for what the plugin does not read itself. It never is by the plugin: its keyboard plugin takes every answer as a controller in somebody's hands.
    HMODULE sdl_lib = LoadLibraryA("build\\test\\SDL3.dll"); if (!sdl_lib) { std::printf("FAIL  no pretend SDL\n"); return 1; } const auto sdl = reinterpret_cast<void(__cdecl *)(int, const char *)>(reinterpret_cast<void *>(GetProcAddress(sdl_lib, "test_sdl"))); const auto left = reinterpret_cast<int(__cdecl *)()>(reinterpret_cast<void *>(GetProcAddress(sdl_lib, "test_left")));
    const auto with = [&](int kind, const char *name, const char *want, const char *what) { sdl(kind, name); Sleep(2050); turns(6); check(last(want), what); };
    with(7, "Pro Controller", "4353 0 784 487 0 0 0 1 0 1", "a Switch controller next to an Xbox one"); pad(0, 0, 0, 0, 0, 0); turns(1); check(last("sdl"), "the Switch controller alone"); with(2, "Xbox 360 Controller", "off", "an Xbox one is read in here"); with(6, "DualSense Wireless Controller", "off", "a DualSense that is just being opened"); with(1, "VISE Virtual Controller", "off", "the keyboard passes for a controller"); with(-1, "", "off", "none at all"); check(left() == 0, "SDL's lists are not given back"); FreeLibrary(sdl_lib); Sleep(2050); turns(6); check(last("off"), "SDL is gone");
    check(vise_asked() == asked_before, "VISE's file is asked for controllers");
    stop(&host); g_log.clear(); g_events.clear(); g_no_pads = true;

    // Another build, and one where the call is not at its place.
    for (int i = 0; i < 2; ++i) {
        g_stamp = i == 0 ? 1u : 0x6AF783D4u;
        check(init(&host, &info) == VISE_OK && g_hooks.empty() && said("not the game build") == i + 1, "an unknown game is touched");
        send("shop", "2724929834"); tick(); check(answer("none"), "it does not say that it cannot");
        stop(&host);
    }
    std::memcpy(reinterpret_cast<uint8_t *>(g_base) + 0x0446A780 + 0x31, &hash, 8);
    const uint64_t alarm_hash = 0x458EBEB961382E0Aull; std::memcpy(reinterpret_cast<uint8_t *>(g_base) + 0x0446A810 + 0x31, &alarm_hash, 8);
    g_log.clear(); g_events.clear(); g_undone = 0; game_code(); g_busy = 3;
    check(init(&host, &info) == VISE_OK && g_tick && g_hooks.size() == 2 && g_hooks.count(0x02DFDDF0) && g_hooks.count(0x0446A810) && said("2.15 ready") == 1, "it does not start");
    if (g_hooks.size() != 2) return 1;
    const uint64_t hit_first = GetTickCount64(); while (said("can be held back") < 6 && GetTickCount64() - hit_first < 5000) { tick(); Sleep(5); }
    for (const uint32_t rva : {0x00501000u, 0x00502000u, 0x00503000u, 0x00504000u, 0x00506000u, 0x00507000u, 0x0050C000u}) check(g_hooks.count(rva) == 1, "a function that sets the alarm bit is not found");
    check(g_hooks.count(0x00505000) == 0 && said("505000 to 505100 sets the alarm bit at 505043, cannot sit in front of it") == 1 && g_hooks.count(0x0050A000) == 0 && g_hooks.count(0x0050B000) == 0 && g_hooks.count(0x0050D000) == 0, "one that does something else, or cannot be moved");
    check(said("in front of 7 functions, 5 can be held back") == 1 && said("in 8 functions") == 1, "how many");

    // The shop as it was in the real game, with the numbers from the log: flags A200, marks 60001 twice, 22 devices, the four at 6 to 9 of kind 0. Two
    // of them are 101 and 102 and two look like nothing special. Things of one kind share some values, all share others, and some are chance.
    auto *all = static_cast<uint32_t *>(VirtualAlloc(nullptr, 0x40000, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    uint32_t *shop = all + 0x100 / 4, *people = all + 0x2000 / 4, *things = all + 0x3000 / 4, *person = all + 0x4000 / 4, *clerk = all + 0x5000 / 4;
    const auto thing = [&](int i) { return all + (0x10000 + i * 0x250) / 4; };
    const auto point = [](uint32_t *at, const void *to) { const uint64_t v = num(to); std::memcpy(at, &v, 8); };
    const int kinds[22] = {8, 8, 8, 8, 8, 3, 0, 0, 0, 0, 1, 2, 7, 6, 6, 5, 5, 5, 5, 5, 5, 5};
    bool known_shop = false;
    const auto open_shop = [&] {
        send("release"); tick();
        std::memset(all, 0, 0x40000);
        shop[0x184 / 4] = known_shop ? 2724929834u : 777000111u; shop[0x48C / 4] = 0xA200; point(shop + 0xF0 / 4, people); point(shop + 0x10 / 4, things);
        point(people, person); point(people + 2, person); point(people + 0x28 / 4, clerk); point(people + 0x60 / 4, reinterpret_cast<void *>(uint64_t{0x123456780}));
        person[0x18 / 4] = person[0x1C / 4] = 0x60001; clerk[0x18 / 4] = clerk[0x1C / 4] = 0x800;
        for (int i = 0; i < 22; ++i) {
            uint32_t *t = thing(i); point(things + i * 2, t);
            if (kinds[i] == 3) { t[0x68 / 4] = 1; t[0x5C / 4] = 0x42; } // the panel, in use
            t[0] = 0x07AB0000u + static_cast<uint32_t>(kinds[i]) * 0x40; t[1] = 0x7FF8; t[0x20 / 4] = static_cast<uint32_t>(kinds[i]) + 1; t[0x58 / 4] = 0x3F800000u + static_cast<uint32_t>(kinds[i] * 77); t[0xB0 / 4] = kinds[i] == 0 ? 0xFFFFFFFFu : 0;
            t[0x100 / 4] = 5; t[0x104 / 4] = static_cast<uint32_t>(i * 31); t[0x108 / 4] = i == 6 || i == 8 || i == 3 || i == 12 ? 9u : static_cast<uint32_t>(i + 50); // four by chance
            const float place[3] = {-2060.0f - static_cast<float>(i), 1150.0f, 7.0f}; std::memcpy(t + 0x80 / 4, place, 12); t[0x1A8 / 4] = kinds[i] == 8 ? 0x7 : 0;
        }
        thing(6)[0x1A8 / 4] = 0x101; thing(8)[0x1A8 / 4] = 0x102; thing(7)[0x1A8 / 4] = 0x1; thing(9)[0x1A8 / 4] = 0x2;
    };
    bool undoes = false; // the game puts it back
    const auto play = [&](double seconds) { const uint64_t end = GetTickCount64() + static_cast<uint64_t>(seconds * 1000); while (GetTickCount64() < end) { if (undoes && thing(7)[0x190 / 4] == 1) thing(7)[0x190 / 4] = 0; tick(); Sleep(20); } };
    const auto until = [&](const char *what) { for (int i = 0; i < 250; ++i) { if (!g_events.empty()) return answer(what); play(0.02); } return false; };
    const auto call = [&](uint64_t a, uint64_t c, uint64_t d, uint64_t e, uint64_t f) {
        g_ran = 0; g_same = true;
        const uint64_t r = reinterpret_cast<Fn *>(g_hooks[0x02DFDDF0])(a, 2.5, c, d, e, f, -7.25, 0x99AABBCCDDEEFF00ull);
        check(g_ran == 1 && g_same && r == (a ^ c ^ d ^ e ^ f), "the game's function is not run exactly as it was called");
    };
    // As in the log: the shop, the kind, which, the person, and the number as the fifth, with something in its upper half.
    const auto event = [&](uint32_t number, const void *of = nullptr) { call(num(of != nullptr ? of : shop), 0, 0x100030100ull, 0xC5ECFC6800000000ull | number, 0xC5ECFC6807A04D59ull); };
    uint32_t number = 777000111;
    const auto begin = [&] { g_log.clear(); g_events.clear(); send("shop", std::to_string(number)); send("device", "1001"); send("device", "1002"); send("listen"); tick(); check(answer("listening"), "no answer to listen"); };
    const auto ready = [&] { begin(); event(1001); event(1002); tick(); check(answer("ready"), "it does not find the shop"); };
    const auto same = [&](auto &&act, const char *what) { std::vector<uint32_t> was(all, all + 0x10000); act(); check(std::memcmp(was.data(), all, 0x40000) == 0, what); };

    open_shop(); const size_t before_log = g_log.size();
    same([&] { send("off", "\"393217 4 22\""); send("listen"); send("device", "5"); tick(); tick(); }, "it changes something without having found the shop"); check(g_log.size() == before_log && g_events.empty(), "it says something before it is asked to");
    // As it should be: exactly what the press by hand changed, and nothing else.
    ready(); std::vector<uint32_t> want(all, all + 0x10000);
    const auto in = [&](const uint32_t *p) -> uint32_t & { return want[static_cast<size_t>(p - all)]; };
    in(shop + 0x48C / 4) = 0xB200; for (int i = 6; i <= 9; ++i) { in(thing(i) + 0x190 / 4) = 1; in(thing(i) + 0x1A8 / 4) = 0; } in(person + 0x18 / 4) = 0x10060001; in(person + 0x1C / 4) = 0;
    send("off", "\"393217 4 22\""); tick(); check(std::memcmp(want.data(), all, 0x40000) == 0, "it changes something else than the press by hand, or not all of it");
    check(said("22 of 22 devices read, 4 to switch off: 6 7 8 9, ") == 1 && said("  21: ") == 1 && said("off 0, state 101, at -2066.0 1150.0 7.0") == 1, "the log"); check(g_events.empty(), "it does not see whether it stays so"); check(until("off") && said("4 of 4 devices are still off") == 1, "it does not say that it is off");
    same([&] { play(0.3); send("off", "\"268828673 4 22\""); play(0.2); }, "it goes on"); check(g_events.empty(), "it says more");
    same([&] { ready(); send("off", "\"268828673 4 22\""); tick(); }, "off already, and changed again"); check(until("off") && said("flags were 0000B200") == 1, "off already");
    open_shop(); ready(); send("off", "\"0 4 22\""); send("stop"); tick(); check(shop[0x48C / 4] == 0xB200 && thing(7)[0x190 / 4] == 1 && person[0x18 / 4] == 0x60001, "from the street, without a record"); check(until("off"), "from the street");
    open_shop(); undoes = true; ready(); send("off", "\"393217 4 22\""); tick(); check(until("failed") && said("3 of 4 devices are still off") == 1, "the game undoes it"); undoes = false;
    // When it is not clear which devices they are, nothing is changed: none is on, a wrong number of them, a list that is shorter, one that stands twice.
    const auto unclear = [&](const char *order, const char *what) { same([&] { ready(); send("off", order); tick(); }, what); check(answer("failed") && said("not clear which") == 1, what); };
    open_shop(); thing(6)[0x1A8 / 4] = thing(8)[0x1A8 / 4] = 0; unclear("\"393217 4 22\"", "none is on"); check(said("thing 21 +240: ") == 0, "all at once"); play(0.6); check(said("thing 0 +0: ") == 1 && said("thing 21 +240: ") == 1 && said("patchbay-panel: thing ") == 22 * 19, "all about them in the log when it is not clear"); open_shop(); unclear("\"393217 3 22\"", "three"); unclear("\"393217 0 22\"", "none of that kind"); unclear("\"393217 4 30\"", "a longer list"); point(things + 4, thing(6)); unclear("\"393217 4 22\"", "one twice");
    open_shop(); for (int i = 0; i < 22; ++i) thing(i)[0] = thing(i)[0x20 / 4] = thing(i)[0x58 / 4] = thing(i)[0xB0 / 4] = 1; unclear("\"393217 4 22\"", "only chance speaks for them"); thing(7)[0x1A8 / 4] = thing(9)[0x1A8 / 4] = 0x101; ready(); send("off", "\"393217 4 22\""); tick(); check(until("off"), "all four are on, that is clear enough");
    // Two alike in values and pointing into the game: enough by itself. And all about them in the log when it is not clear.
    open_shop(); for (int i = 0; i < 22; ++i) { thing(i)[0x20 / 4] = thing(i)[0x58 / 4] = thing(i)[0xB0 / 4] = 1; point(thing(i), reinterpret_cast<void *>(g_base + 0x5000 + static_cast<uint32_t>(kinds[i]) * 0x40)); } ready(); send("off", "\"393217 4 22\""); tick(); check(until("off") && said("6 7 8 9, 3 values say so") == 1, "what points into the game");
    // Cameras are known by what they are, also when none is on, as from the street. If their number is wrong, that does not count.
    const auto label = [&](int i) { point(thing(i), reinterpret_cast<void *>(g_base + 0x0637C770)); };
    open_shop(); for (int i = 0; i < 22; ++i) thing(i)[0x1A8 / 4] = 0; for (int i = 6; i <= 9; ++i) label(i); ready(); send("off", "\"0 4 22\""); tick(); check(thing(6)[0x190 / 4] == 1 && thing(9)[0x190 / 4] == 1 && thing(5)[0x190 / 4] == 0 && thing(10)[0x190 / 4] == 0 && said("6 7 8 9, they are cameras") == 1, "cameras that are not on"); check(until("off"), "cameras");
    open_shop(); label(2); label(3); label(11); label(20); thing(6)[0x1A8 / 4] = thing(8)[0x1A8 / 4] = 0; ready(); send("off", "\"0 4 22\""); tick(); check(thing(2)[0x190 / 4] == 1 && thing(20)[0x190 / 4] == 1 && thing(6)[0x190 / 4] == 0, "cameras at other places"); check(until("off"), "cameras at other places, off");
    open_shop(); thing(6)[0x1A8 / 4] = thing(8)[0x1A8 / 4] = 0; for (int i = 6; i <= 8; ++i) label(i); unclear("\"0 4 22\"", "three cameras of four");
    // Where the devices are: the panel first, no cameras, none without a place; nothing is changed.
    open_shop(); for (int i = 6; i <= 9; ++i) label(i); point(thing(5), reinterpret_cast<void *>(g_base + 0x0637C050)); thing(4)[0x80 / 4] = thing(4)[0x84 / 4] = 0; thing(3)[0x80 / 4] = 0x7F800000; thing(2)[0x84 / 4] = 0x7FC00000;
    same([&] { ready(); send("where", "22"); tick(); }, "it changes something"); const auto spots = g_events; check(answer("told") && spots.size() == 16 && spots[0] == "patchbay.alarm.spot \"1 -2065.000 1150.000 7.000\"" && spots[1] == "patchbay.alarm.spot \"0 -2060.000 1150.000 7.000\"" && said("22 of 22 devices read, 1 panels, 4 cameras, 14 others") == 1, "where they are");
    same([&] { ready(); send("where", "30"); tick(); }, "a longer list"); check(g_events.size() == 1 && answer("told"), "a longer list is told as nothing"); for (const char *bad : {"", "\"x\"", "\"22 1\"", "900"}) { ready(); send("where", bad); tick(); check(g_events.empty(), bad); send("stop"); tick(); }
    // From the street, where there is no record: later, inside, the same order does what is missing. And what the game switches on again goes off again.
    open_shop(); shop[0x48C / 4] = 0x200; person[0x18 / 4] = person[0x1C / 4] = 0; for (int i = 6; i <= 9; ++i) { label(i); thing(i)[0x1A8 / 4] = 0x39B20101; } ready(); send("off", "\"0 4 22\""); tick(); check(until("off") && shop[0x48C / 4] == 0x1200 && thing(6)[0x1A8 / 4] == 0x39B20000 && person[0x18 / 4] == 0, "from the street first");
    shop[0x48C / 4] = 0xA200; thing(8)[0x190 / 4] = 0; thing(8)[0x1A8 / 4] = 0x101; person[0x18 / 4] = person[0x1C / 4] = 0x60001; g_log.clear(); play(0.6); check(shop[0x48C / 4] == 0xB200 && thing(8)[0x190 / 4] == 1 && thing(8)[0x1A8 / 4] == 0 && said("the game had switched 2 things on again") == 1 && said("flags 00001200 to 0000A200") == 1, "the shop is entered and all is on again");
    std::vector<uint32_t> inside(all, all + 0x10000); inside[static_cast<size_t>(person - all) + 0x18 / 4] = 0x10060001; inside[static_cast<size_t>(person - all) + 0x1C / 4] = 0; ready(); send("off", "\"393217 4 22\""); tick(); check(std::memcmp(inside.data(), all, 0x40000) == 0 && said("set too") == 1, "what is missing inside, and only that"); check(until("off"), "inside");
    send("release"); tick(); shop[0x48C / 4] = 0xA200; same([&] { play(0.6); }, "after the release"); open_shop(); for (int i = 6; i <= 9; ++i) label(i); ready(); send("off", "\"0 4 22\""); tick(); check(until("off"), "once more"); shop[0x184 / 4] = 9; shop[0x48C / 4] = 0xA200; same([&] { play(0.6); }, "another shop at the same place"); check(said("is gone, so it is let go") == 1, "let go");
    // The panel is switched off too, and so nobody can raise the alarm. If something does it all the same, that is in the log.
    const auto panel_is = [&](uint32_t used, uint32_t how) { return thing(5)[0x68 / 4] == used && thing(5)[0xD0 / 4] == how; };
    const auto raise = [&](uint32_t of) { uint64_t args[3] = {0xABCD00000000ull | of, 1, 2}, result = 0; Call c{args, &result, 1, 0}; g_alarms = 0; reinterpret_cast<void (*)(Call *)>(g_hooks[0x0446A810])(&c); return g_alarms; };
    const auto a_shop = [&] { open_shop(); for (int i = 6; i <= 9; ++i) label(i); point(thing(5), reinterpret_cast<void *>(g_base + 0x0637C050)); };
    a_shop(); check(raise(777000111) == 1, "the alarm call is swallowed though nobody asked"); ready(); send("off", "\"393217 4 22\""); tick(); check(panel_is(2, 1) && thing(5)[0x5C / 4] == 0x42 && thing(4)[0x68 / 4] == 0 && raise(777000111) == 0 && raise(5) == 1, "the panel, or the call of another shop"); check(until("off") && said("1 of 1 panels") == 1 && said("a panel, 1 0") == 1, "off");
    play(0.1); check(said("wanted to raise the alarm of shop 777000111, swallowed (1)") == 1, "the log of the call"); thing(5)[0x68 / 4] = 1; thing(5)[0xD0 / 4] = 0; play(0.4); check(panel_is(2, 1) && said("its panel was 1 0, now it is off") == 1, "a panel that is set back"); shop[0x48C / 4] |= 0x100; thing(5)[0xD0 / 4] = 2; play(0.4); check(panel_is(2, 1) && said("flags 0000B200 to 0000B300, the alarm went off") == 1, "the alarm goes off all the same");
    send("release"); tick(); check(raise(777000111) == 1, "after the release"); thing(5)[0x68 / 4] = 1; same([&] { play(0.4); }, "a panel after the release");
    // What raises the alarm in the game itself: not run for this shop, by whichever name it is called for it, and run for all others. A long one, and one where
    // it is not sure, always.
    a_shop(); const auto enter = [&](uint32_t rva, uint64_t a, uint64_t c = 3) { g_ran = 0; g_same = true; const uint64_t r = reinterpret_cast<Fn *>(g_hooks[rva])(a, 2.5, c, 4, 5, 6, -7.25, 0x99AABBCCDDEEFF00ull); check(g_ran == 0 ? r == 0 : g_same && r == (a ^ c ^ 4 ^ 5 ^ 6), "what comes back"); return g_ran; };
    check(enter(0x00501000, num(shop)) == 1, "held back though nobody asked"); ready(); send("off", "\"393217 4 22\""); tick();
    for (const uint32_t rva : {0x00501000u, 0x00502000u, 0x00503000u, 0x00504000u, 0x0050C000u}) check(enter(rva, num(shop)) == 0 && enter(rva, num(shop) + 0x368) == 0 && enter(rva, 777000111) == 0 && enter(rva, 1, num(shop)) == 0 && enter(rva, num(clerk)) == 1, "one that raises the alarm");
    check(enter(0x00506000, num(shop)) == 1 && enter(0x00507000, num(shop)) == 1, "one that does more, or something else"); check(until("off"), "off"); play(0.4); check(said("the game wanted to raise the alarm (501000), held back (4)") == 1, "the log of what was held back");
    shop[0x48C / 4] |= 0x100; enter(0x00507000, 42); play(0.4); check(said("called for this shop: 507000 to 509000, 1 times, 0 held back") == 1 && said("called just then: 507000 to 509000, sets it at 507042, with 2A ") == 1 && said("507040 818") >= 1, "what was called as the alarm went off all the same");
    send("release"); tick(); check(enter(0x00501000, num(shop)) == 1, "held back after the release");
    // From afar there is anything in it: left alone until it looks like a panel. And when nothing is switched off, neither is the call.
    a_shop(); thing(5)[0x68 / 4] = 0xB595FF54; ready(); send("off", "\"0 4 22\""); tick(); check(panel_is(0xB595FF54, 0) && said("0 of 1 panels") == 1, "something that is no panel yet"); check(until("off"), "off from afar"); thing(5)[0x68 / 4] = 1; play(0.4); check(panel_is(2, 1), "once it is one");
    a_shop(); undoes = true; ready(); send("off", "\"393217 4 22\""); tick(); check(until("failed") && raise(777000111) == 1, "failed, and still no alarm"); undoes = false; raise(1); { Call *none = nullptr; g_alarms = 0; reinterpret_cast<void (*)(Call *)>(g_hooks[0x0446A810])(none); check(g_alarms == 1, "no values"); }
    // The shop of the recording: the same four, though nothing about them says so and none is on.
    known_shop = true; number = 2724929834u; open_shop(); for (int i = 0; i < 22; ++i) thing(i)[0] = thing(i)[0x20 / 4] = thing(i)[0x58 / 4] = thing(i)[0xB0 / 4] = 1; thing(6)[0x1A8 / 4] = thing(8)[0x1A8 / 4] = 0; ready(); send("off", "\"393217 4 22\""); tick();
    check(thing(6)[0x190 / 4] == 1 && thing(9)[0x190 / 4] == 1 && thing(5)[0x190 / 4] == 0 && thing(10)[0x190 / 4] == 0 && shop[0x48C / 4] == 0xB200, "the shop of the recording"); check(until("off") && said("it would be not clear") == 1, "the shop of the recording, off");
    open_shop(); thing(12)[0x1A8 / 4] = 0x101; same([&] { ready(); send("off", "\"393217 4 22\""); tick(); }, "the order has changed"); check(answer("failed"), "the order has changed, failed"); known_shop = false; number = 777000111;
    // Nobody with these marks, or two; a wrong order; another shop goes by; nothing goes by.
    open_shop(); clerk[0x18 / 4] = 0x60001; ready(); send("off", "\"393217 4 22\""); tick(); check(person[0x18 / 4] == 0x60001 && clerk[0x18 / 4] == 0x60001 && shop[0x48C / 4] == 0xB200, "it picks one of two alike"); check(until("off"), "two alike");
    open_shop(); for (const char *bad : {"", "\"x\"", "null", "{\"a\":1}", "\"-5 4 22\"", "\"393217\"", "\"393217 4\"", "\"393217 22 4\"", "\"393217 4 900\"", "\"99999999999 4 22\""}) same([&] { ready(); send("off", bad); tick(); send("stop"); tick(); }, bad);
    shop[0x184 / 4] = 5; same([&] { begin(); event(1001); event(1002); tick(); }, "another shop"); check(answer("blind"), "another shop"); open_shop(); begin(); event(1001, reinterpret_cast<void *>(uint64_t{0x1234567890})); event(1002); tick(); check(answer("blind"), "a wrong address");
    begin(); event(77); Sleep(1550); tick(); check(answer("blind") && said("0 of 2 devices went by") == 1, "nothing goes by"); begin(); std::thread([&] { event(1002); }).join(); Sleep(1550); tick(); check(answer("ready"), "one of them, from another thread"); send("stop"); tick();
    // Safes: only looked at. Which one it is, by its place and by how many of its sort there are; what changes there; and what the game sends to safes.
    const auto safe = [&](const char *order, const char *want_answer, const char *what) { same([&] { ready(); send("safe", order); tick(); }, what); check(answer(want_answer), what); };
    open_shop(); for (int i = 6; i <= 9; ++i) label(i); point(thing(5), reinterpret_cast<void *>(g_base + 0x0637C050));
    safe("\"22 1 -2070.4 1150.2 7.9\"", "safe 0", "the only safe"); check(said("the safe is device 10, number 0 of 1") == 1, "the only safe in the log");
    same([&] { play(0.3); }, "it changes something while it looks"); thing(10)[0x100 / 4] = 77; play(0.15); check(g_events.empty(), "what changes by itself is taken for an answer"); play(0.2);
    thing(12)[0xF4 / 4] = 5; play(0.15); check(g_events.empty() && said("safe: device 12 +F4: 0 to 5") == 1, "another device is taken for the safe"); thing(10)[0x100 / 4] = 78; play(0.1); check(g_events.empty(), "what changes by itself, again");
    thing(10)[0xF4 / 4] = 0x11; play(0.15); check(answer("changed") && said("safe: device 10 +F4: 0 to 11, the safe") == 1, "the safe stirs and nobody notices"); thing(10)[0x68 / 4] = 1; play(0.15); check(g_events.empty(), "it says so twice");
    open_shop(); safe("\"22 2 -2074 1150 7\"", "safe 1", "the second of two"); safe("\"22 1 -2074 1150 7\"", "safe 0", "the nearest of the right number"); check(said("the safe is device 12") == 1, "not one of the two");
    safe("\"22 1 -2150 1150 7\"", "safe -1", "far from all"); safe("\"22 3 -2070 1150 7\"", "safe -1", "none of that number"); safe("\"30 1 -2070 1150 7\"", "safe -1", "a longer list");
    for (const char *bad : {"", "\"\"", "\"x\"", "22", "\"22 1 2 3\"", "\"22 1 2 3 4 5\"", "\"22 0 1 2 3\"", "\"22 23 1 2 3\"", "\"900 1 1 2 3\"", "\"22 1 nan 2 3\"", "\"22 1 inf 2 3\""}) { same([&] { ready(); send("safe", bad); tick(); }, bad); check(g_events.empty(), bad); send("stop"); tick(); }
    using Whole = uint64_t(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t); g_log.clear(); g_ran = 0; reinterpret_cast<Whole *>(g_hooks[0x02DFDDF0])(num(shop), 1, 2, 4, 0xC5ECFC685900E392ull, 6); reinterpret_cast<Whole *>(g_hooks[0x02DFDDF0])(num(shop), 1, 0, 4, 0x1234, 6); reinterpret_cast<Whole *>(g_hooks[0x02DFDDF0])(num(shop), 3, 0, 4, 0x99, 6); tick();
    check(g_ran == 3 && said("safe 2 of shop 777000111 was sent 5900E392, unlocksafe") == 1 && said("safe 0 of shop 777000111 was sent 1234") == 1 && said("99") == 0, "what the game sends to a safe"); for (int i = 0; i < 60; ++i) reinterpret_cast<Whole *>(g_hooks[0x02DFDDF0])(num(shop), 1, 0, 4, 0x1234, 6); tick(); check(said("was sent") == 40, "it fills the log");
    size_t longest = 0; for (auto &l : g_log) longest = l.size() > longest ? l.size() : longest; check(longest <= 250, "a line is too long");
    // The shop is gone in the middle, or cannot be written to: nothing breaks.
    open_shop(); ready(); DWORD how = 0; VirtualProtect(all, 0x40000, PAGE_READONLY, &how); send("off", "\"393217 4 22\""); tick(); check(answer("failed"), "it writes where it must not"); VirtualProtect(all, 0x40000, PAGE_READWRITE, &how);
    ready(); send("off", "\"393217 4 22\""); tick(); VirtualFree(all, 0, MEM_RELEASE); g_events.clear(); Sleep(1550); send("release"); tick(); check(answer("failed"), "gone memory"); begin();
    stop(&host); check(g_undone == 9 && g_tick == nullptr && g_subs.empty(), "it does not leave cleanly");
    std::printf("%s\n", g_bad == 0 ? "panel: all checks passed" : "panel: FAILED");
    return g_bad == 0 ? 0 : 1;
}
