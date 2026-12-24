// A pretend VISE and a pretend shop for patchbay-panel.asi: an image as big as the game's, a shop with a list of who is in it, and three devices.
#include <vise.hpp>
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>
#include <thread>
#include <vector>

static std::vector<std::string> g_log, g_events;
static std::map<uint64_t, void *> g_hooks;
static std::map<uint32_t, std::pair<std::string, vise_event_fn>> g_subs;
static vise_tick_fn g_tick = nullptr;
static uint64_t g_base = 0;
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
static void VISE_CALL h_log(void *, vise_log_level_t, vise_str_view_t m) { g_log.emplace_back(m.data, m.len); }
static vise_status_t VISE_CALL h_tick(void *, vise_tick_fn fn, void *, vise_handle_t *out) { g_tick = fn; out->id = 999; return VISE_OK; }
static vise_status_t VISE_CALL h_untick(void *, vise_handle_t) { g_tick = nullptr; return VISE_OK; }
static vise_status_t VISE_CALL h_cap(void *, vise_str_view_t name, int32_t *out) { *out = std::string(name.data, name.len) == "hooks" ? 1 : 0; return VISE_OK; }
static vise_status_t VISE_CALL h_image(void *, vise_target_image_info_v1 *i) { i->base_address = g_base; i->image_size = 184995840; i->coff_timestamp = g_stamp; return VISE_OK; }
static int g_busy = 0; // so many times a hook cannot be written just then
static vise_status_t VISE_CALL h_hook(void *, const vise_hook_desc_v1 *d, vise_handle_t *out)
{
    if (d->target_rva >= 0x00500000 && d->target_rva < 0x00510000 && g_busy > 0) { --g_busy; return VISE_ERR_UNAVAILABLE; }
    if (d->target_rva == 0x00505000) return VISE_ERR_NOT_SUPPORTED;
    if (d->size != sizeof(*d) || d->flags != 0 || d->reserved != 0 || !d->detour || !d->original) return VISE_ERR_INVALID_ARG;
    *d->original = d->target_rva == 0x0446A810 ? reinterpret_cast<void *>(&alarm_call) : reinterpret_cast<void *>(&game);
    g_hooks[d->target_rva] = d->detour;
    out->id = static_cast<decltype(out->id)>(g_hooks.size());
    return VISE_OK;
}
static vise_status_t VISE_CALL h_unhook(void *, vise_handle_t) { ++g_undone; return VISE_OK; }
static vise_status_t VISE_CALL h_sub(void *, vise_str_view_t name, vise_event_fn fn, void *, vise_handle_t *out) { out->id = ++g_next + 100; g_subs[out->id] = {std::string(name.data, name.len), fn}; return VISE_OK; }
static vise_status_t VISE_CALL h_unsub(void *, vise_handle_t h) { g_subs.erase(h.id); return VISE_OK; }
static vise_status_t VISE_CALL h_emit(void *, vise_str_view_t name, vise_str_view_t json, uint32_t) { g_events.push_back(std::string(name.data, name.len) + " " + std::string(json.data, json.len)); return VISE_OK; }
static void check(bool ok, const char *what) { if (!ok) { ++g_bad; std::printf("FAIL  %s\n", what); for (auto &l : g_log) std::printf("      %s\n", l.c_str()); } }
static int said(const std::string &part) { int n = 0; for (auto &l : g_log) n += l.find(part) != std::string::npos; return n; }
static vise_str_view_t view(const std::string &s) { return {s.data(), static_cast<decltype(vise_str_view_t::len)>(s.size())}; }
// As in the game: an order arrives at the next turn, not at once.
static std::vector<std::pair<std::string, std::string>> g_waiting;
static void send(const std::string &what, const std::string &json = "") { g_waiting.emplace_back(what, json); }
static void deliver(const std::string &what, const std::string &json) { const auto subs = g_subs; const std::string name = "patchbay.alarm." + what; for (auto &[id, s] : subs) if (s.first == name) s.second(nullptr, view(name), view(json)); }
static uint64_t num(const void *p) { return reinterpret_cast<uint64_t>(p); }

int main(int, char **argv)
{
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
    // Controllers. Without VISE's file for them nothing happens, and one alone is left to VISE.
    g_stamp = 1; check(init(&host, &info) == VISE_OK, "init"); tick(); check(g_events.empty(), "controllers out of nowhere");
    HMODULE x = LoadLibraryA(argv[2]); if (!x) { std::printf("FAIL  no pretend controllers: %lu\n", GetLastError()); return 1; }
    const auto pad = reinterpret_cast<void(__cdecl *)(int, int, int, int, int, int)>(reinterpret_cast<void *>(GetProcAddress(x, "test_pad"))); // slot, there, buttons, right trigger, left stick across, up
    const auto asked = reinterpret_cast<int(__cdecl *)()>(reinterpret_cast<void *>(GetProcAddress(x, "test_empty_asked")));
    const auto turns = [&](int n) { for (int i = 0; i < n; ++i) tick(); };
    const auto last = [&](const char *what) { return !g_events.empty() && g_events.back() == std::string("patchbay.pads \"") + what + "\""; };
    pad(0, 1, 0x1000, 0, 0, 0); turns(8); check(g_events.empty() && said("1 Xbox controllers connected") == 1, "one controller is not left to VISE");
    check(asked() <= 4, "it keeps asking for controllers that are not there"); turns(50); check(asked() <= 4, "it asks all the time");
    pad(2, 1, 0, 0, 0, 0); Sleep(2100); turns(5); check(last("4096 0 0 0 0 0 0") && said("2 Xbox controllers connected, all are read") == 1, "the second one is not noticed");
    pad(2, 1, 0x0104, 255, -32768, 9000); turns(1); check(last("4356 0 1000 -1000 46 0 0"), "they are not put together"); const size_t sent = g_events.size(); turns(20); check(g_events.size() == sent, "it says the same again and again");
    pad(0, 1, 0, 0, 7849, 20000); turns(1); check(last("260 0 1000 -1000 487 0 0"), "the stronger one of two sticks"); check(said("buttons come from controller 1") == 1 && said("buttons come from controller 3") == 1, "which one is used");
    pad(2, 0, 0, 0, 0, 0); turns(1); check(last("off"), "one again"); pad(0, 0, 0, 0, 0, 0); turns(3); check(last("off") && g_events.size() == sent + 2, "none");
    stop(&host); g_log.clear(); g_events.clear();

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
    check(init(&host, &info) == VISE_OK && g_tick && g_hooks.size() == 2 && g_hooks.count(0x02DFDDF0) && g_hooks.count(0x0446A810) && said("2.7 ready") == 1, "it does not start");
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
