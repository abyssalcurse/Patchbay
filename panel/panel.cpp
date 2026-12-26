// patchbay-panel: switches a shop's alarm off the way a press on its panel does, from afar, and reads all controllers. Original code.
//
// What a press on the panel changes, seen in the game on 2026-12-24 by comparing the shop before and after one:
// - The shop (its number at +184) gets 1000 more in its flags at +48C.
// - Four of its devices, as many as it has of kind 0, go from +190 0, +1A8 101 or 102 to +190 1, +1A8 0. All devices are in the list at +10.
// - It has a list at +F0 that leads to what it keeps of each person in it. There, at +18, are the marks as one number, which gets the mark 28, and at +1C
//   the same number once more, which is cleared.
// Version 2.0 only set the marks and waited for the shop to do the rest. It does not: they follow from the press, not the other way round. So this one
// makes the same changes, and with that neither the police nor the camera sign came in a robbery (2026-12-24). The four hang under the ceiling and are
// the cameras. What sort of thing a device is, its first number says: it points into the game, for the cameras to 637C770. If there are not as many of
// these as the shop has of kind 0, it takes one that is on, and looks for the values that so many devices share with it. Only if these clearly point to the
// same ones is anything changed. In the shop of the recording it is known: the 7th to the 10th. The numbers above are all it ever changes. If it is not
// clear, everything about the devices goes into the log.
// From the street the shop has no record of the person yet, so that part cannot be done, and the player still had to press the panel inside (2026-12-24). So
// .off can be given again for the same shop, once there is a record, and does what is still missing. And until .release it looks two or three times a
// second whether the game has switched the alarm or a camera on again, as it may when the shop is entered, and switches it off again.
// Even so the alarm went off in a robbery with 2.4 (2026-12-24): the shop's flags got 100 more, and the panel's own +D0 went from 0 to 2. By hand
// its +68 goes from 1 to 2 and its +D0 from 0 to 1, as the press begins. The 1000 in the flags seems to be about the cameras only. So the panel is
// switched off as well. And while a shop is kept switched off, the call with which the game's scripts raise its alarm is swallowed, as the bank heist mod
// does it for banks.
// With 2.5 the alarm still went off as a door was broken open (2026-12-24): the panel was off and was simply set to 2, and no script had called. The
// game's own code raises it, with the 100 in the flags. So this one looks through the game's code, once at the start, for the places that set just this bit
// at just this distance (+48C in the shop, or +124 in the part of the shop that begins at +368), and sits in front of the functions they are in. When a
// short one of them is called for the shop that is kept switched off, it is not run. For everything else it runs as always.
//
// Where the shop is: the call with which scripts send events to devices leads to a function that is called with the shop itself first. So Patchbay sends one
// event that means nothing, and this plugin sees which shop goes by.
//
// Orders from Patchbay are events, and arrive a turn or more after they were sent, in order: patchbay.alarm.shop "number" (begin), .device "number" (an
// event with that number will be sent), .listen (that was all), .off "marks devices all" (what marks the person has now, 0 for none; how many devices of
// kind 0 the shop has, and how many in all), .stop, .release (leave the last shop alone again). Answers, patchbay.alarm.state: "none" when it cannot, "listening", then "ready", or "blind" when
// nothing went by; after .off "off" when it is off and stays so, or "failed". Instead of .off there is .where "all" (how many devices the shop has in all):
// each device that is no camera is sent back as patchbay.alarm.spot "panel x y z", panel 1 for what is taken for the alarm panel (its prompt went away as
// it was pressed in the recording; its first number points to 637C050), these first, and then the state "told". So Patchbay knows where to look for the
// panel of a shop where nobody has seen it yet.
// Since 2.7 it helps with safes too, by looking only. Instead of .off there is .safe "all count x y z": how many devices in all, how many safes, and where the
// safe is that is to be opened. The answer is "safe N", which one of the shop's safes it is, or "safe -1". For the next seconds it writes down what changes in
// all devices of the shop, and says "changed" when it is that safe, which tells whether what Patchbay sends to it does anything. And whenever the game sends
// something to a safe itself, that goes into the log.
// Needs VISE 0.9.8 and the game build 1.0.2.1; on any other it does not touch anything.
//
// It also reads all Xbox controllers, because VISE reads only the first one while the game listens to all: with two connected Patchbay could be deaf to
// the one in your hands. While there is one, each change goes out as patchbay.pads "buttons lt rt lx ly rx ry real kind", the six in thousandths, real 1 when one of
// them is not the keyboard playing a controller, kind the one that was used last: 0 Xbox, 1 DualSense, 2 DualShock 4; when there is none, "off".
// Since 2.9 it reads PlayStation controllers as well, see ps_pads.hpp.
//
// And since 2.10 there is a line for Patchbay in the pause menu, for keys and buttons. Scripts can only put a line there that does nothing. It stands by itself
// and not in the list "VISE Plugins", because that list needs VISE's overlay, which is off with frame generation. patchbay.menu "on" asks for it, "" takes it
// away. Since 2.12 the page comes up right there, over the open pause menu, though no script runs then: patchbay.list says what there is to change, keys_page.hpp
// is the page, screen.hpp the window it is drawn in, and patchbay.binds says what was changed. Since 2.14 the same goes for how loud the mod's sounds are, with
// patchbay.sounds and patchbay.volumes, and sample.hpp plays them so that you hear what you set. Where the page does not work, patchbay.page "open" goes out, and the
// mod shows a page of its own once the pause menu is closed. See the end of this file.
// Vice Patch has lines in that menu too, and since 2.13 all of them get along: neighbour.hpp.

#include <vise.hpp>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#include "keys_page.hpp"
#include "neighbour.hpp"
#include "ps_pads.hpp"
#include "sample.hpp"
#include "screen.hpp"

constexpr int kWays = 33; // the first for the events, the others for what raises the alarm
extern "C" {
void *g_way[kWays] = {};
extern void *const g_ways[kWays];
uint32_t patchbay_note(uint32_t which, const uint64_t *regs, const uint64_t *stack) noexcept;
}

namespace {

// The function that sends an event to a device. And the call of the scripts that leads there, with the number it carries: if that is not at its place,
// nothing is touched.
constexpr uint32_t kTarget = 0x02DFDDF0, kHandler = 0x0446A780, kImage = 184995840;
constexpr uint64_t kHash = 0x1FC70F329BB6F5B9ull;
// In the shop, in what it keeps of a person, and in a device.
constexpr uint32_t kNumber = 0x184, kPeople = 0xF0, kThings = 0x10, kFlags = 0x48C, kFlagOff = 0x1000;
constexpr uint32_t kMarks = 0x18, kAgain = 0x1C, kMarkOff = 1u << 28;
// Of the state only the lower half belongs to a camera: from afar there is something left over from before in the upper one.
constexpr uint32_t kThingOff = 0x190, kThingState = 0x1A8, kStateBits = 0xFFFF, kThingSize = 0x250, kThingPlace = 0x80;
constexpr uint32_t kCamera = 0x0637C770, kPanel = 0x0637C050; // where the first number of a camera points to, and that of an alarm panel
// In a panel: 1 while it can be used, 2 once it was; and 0 nothing, 1 switched off, 2 the alarm went off.
constexpr uint32_t kPanelUsed = 0x68, kPanelHow = 0xD0, kFlagAlarm = 0x100;
constexpr uint32_t kAlarmCall = 0x0446A810; // TRIGGER_ROBBERY_SITE_ALARM: shop, person
constexpr uint64_t kAlarmHash = 0x458EBEB961382E0Aull;
constexpr uint32_t kKnownShop = 2724929834u; // where the recording was made
constexpr size_t kKnownFirst = 6, kKnownMany = 4, kKnownAll = 22;
constexpr int kList = 96; // so many places of the list of persons are gone through

vise::Host g_host(nullptr);
vise_handle_t g_tick{}, g_hook{}, g_alarm_hook{}, g_order[8]{};
bool g_ready = false;
uint64_t g_base = 0;
uint64_t g_image = 0, g_image_size = 0; // of the game, whichever build it is
std::atomic<int> g_lines{0}; // also from the thread of the page
std::vector<std::string> g_queue; // lines for the log, a few each turn

void say(const char *form, ...)
{
    if (++g_lines > 1500)
        return;
    char line[250];
    va_list list;
    va_start(list, form);
    std::vsnprintf(line, sizeof(line), form, list);
    va_end(list);
    g_host.log(VISE_LOG_INFO, line);
}

void state(std::string_view json) { g_host.emit_event("patchbay.alarm.state", json, VISE_EVENT_EMIT_DEFERRED); }

// Neither ever faults, whatever is at the address.
bool peek(uint64_t from, void *to, size_t size) noexcept
{
    SIZE_T got = 0;
    return from > 0x10000 && ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void *>(from), to, size, &got) != 0 && got == size;
}

uint32_t number_at(uint64_t at) noexcept
{
    uint32_t v = 0;
    return peek(at, &v, 4) ? v : 0;
}

uint64_t pointer_at(uint64_t at) noexcept
{
    uint64_t v = 0;
    return peek(at, &v, 8) && (v & 7u) == 0 && v < 0x7FFFFFFFFFFFull ? v : 0;
}

// Only where the game itself writes too.
bool set_number(uint64_t at, uint32_t to) noexcept
{
    MEMORY_BASIC_INFORMATION info{};
    if ((at & 3u) != 0 || VirtualQuery(reinterpret_cast<const void *>(at), &info, sizeof(info)) == 0 || info.State != MEM_COMMIT ||
        (info.Protect & (PAGE_READWRITE | PAGE_EXECUTE_READWRITE)) == 0 || (info.Protect & PAGE_GUARD) != 0)
        return false;
    SIZE_T put = 0;
    return WriteProcessMemory(GetCurrentProcess(), reinterpret_cast<void *>(at), &to, 4, &put) != 0 && put == 4;
}

// ---- the devices that are waited for ----

// The number is set last and cleared first, as the game may come from another thread. state: 0 waited for, 1 it went by.
struct Device {
    std::atomic<uint32_t> number;
    std::atomic<int> state;
    uint64_t shop;
};
constexpr int kDevices = 12;
Device g_device[kDevices]{};
int g_devices = 0;
uint64_t g_listen_until = 0;

// ---- the shop ----

uint32_t g_number = 0;
uint64_t g_shop = 0, g_since = 0;
bool g_waiting = false, g_told = false;
std::vector<uint64_t> g_off; // the devices that were switched off
std::vector<uint64_t> g_panels;

void forget()
{
    for (Device &d : g_device)
        d.number.store(0);
    g_devices = 0;
    g_listen_until = 0;
    g_number = 0;
    g_shop = 0;
    g_waiting = false;
    g_off.clear();
}

struct Thing {
    uint64_t at;
    uint32_t v[kThingSize / 4];
};

// All devices, or none if there are not exactly as many as the shop says.
std::vector<Thing> things_of(size_t all)
{
    std::vector<Thing> out;
    const uint64_t list = pointer_at(g_shop + kThings);
    for (size_t i = 0; list != 0 && i < all; ++i) {
        Thing t{};
        t.at = pointer_at(list + i * 8);
        if (t.at == 0 || !peek(t.at, t.v, sizeof(t.v)))
            return {};
        for (const Thing &o : out)
            if (o.at == t.at)
                return {};
        out.push_back(t);
    }
    return out;
}

bool is_on(const Thing &t) noexcept
{
    const uint32_t how = t.v[kThingState / 4] & kStateBits;
    return t.v[kThingOff / 4] == 0 && (how == 0x101 || how == 0x102);
}

bool is_off(uint64_t camera) noexcept { return number_at(camera + kThingOff) == 1 && (number_at(camera + kThingState) & kStateBits) == 0; }

bool switch_off(uint64_t camera) noexcept { return set_number(camera + kThingOff, 1) && set_number(camera + kThingState, number_at(camera + kThingState) & ~kStateBits); }

// Whether it was changed. Only if it looks like a panel in use: from afar there can be anything in it.
bool panel_off(uint64_t panel) noexcept
{
    const uint32_t used = number_at(panel + kPanelUsed), how = number_at(panel + kPanelHow);
    if ((used == 2 && how == 1) || used > 2 || how > 2)
        return false;
    return set_number(panel + kPanelUsed, 2) && set_number(panel + kPanelHow, 1);
}

// ---- the alarm call of the game's scripts ----

// What the game hands to such a function: where the values are, where the answer goes.
struct Call {
    uint64_t *args;
    uint64_t *result;
    int32_t gate, pad;
};
using Handler = void(Call *);
Handler *g_alarm_call = nullptr;
std::atomic<uint32_t> g_silent{0}; // the shop whose alarm nobody can raise
std::atomic<int> g_swallowed{0};
int g_swallowed_told = 0;

void on_alarm_call(Call *call)
{
    const uint32_t silent = g_silent.load();
    uint64_t *args = nullptr;
    uint64_t number = 0;
    if (silent != 0 && call != nullptr && peek(reinterpret_cast<uint64_t>(&call->args), &args, 8) && peek(reinterpret_cast<uint64_t>(args), &number, 8) &&
        static_cast<uint32_t>(number) == silent) {
        ++g_swallowed;
        return;
    }
    g_alarm_call(call);
}

// ---- what raises the alarm in the game itself ----

constexpr uint32_t kPart = 0x368, kPartFlags = kFlags - kPart;
constexpr uint32_t kShort = 0xC00; // a longer function does more than raise an alarm, so it is always run

struct Raiser {
    uint32_t begin, end, at; // the function, and where in it the bit is set
    bool sure;               // set by one instruction, or by a few that belong together
    bool hooked;
    std::atomic<int> calls, skipped;
    int told;
    std::atomic<uint64_t> last; // when it was called, for whatever, and with what
    uint64_t with[4];
};
Raiser g_raiser[kWays - 1]{};
int g_raisers = 0, g_shown = 0;
vise_handle_t g_raiser_hook[kWays - 1]{};
std::thread g_look;
std::atomic<int> g_look_state{0}; // 1 looking, 2 done, 3 sitting down in front of them, 4 all there
std::atomic<uint64_t> g_silent_shop{0};
struct Hit {
    uint32_t at;
    bool sure, whole; // whole: counted from the beginning of the shop, which few other things are as big as
};
std::vector<Hit> g_hits; // only read when done
uint64_t g_look_ms = 0, g_look_bytes = 0;

uint32_t u32(const uint8_t *p) noexcept
{
    uint32_t v = 0;
    std::memcpy(&v, p, 4);
    return v;
}

// Whether the instruction whose distance is at d sets the bit. There are at least 64 bytes before it and 16 after.
int sets_the_bit(const uint8_t *d) noexcept
{
    const uint32_t distance = u32(d);
    const bool whole = distance == kFlags || distance == kPartFlags, second = distance == kFlags + 1 || distance == kPartFlags + 1; // the second byte alone
    if (!whole && !second)
        return 0;
    // With or without a scale byte before the distance.
    for (int sib = 0; sib < 2; ++sib) {
        const uint8_t mod = d[-1 - sib];
        if ((mod & 0xC0) != 0x80 || ((mod & 7) == 4) != (sib == 1))
            continue;
        const uint8_t op = d[-2 - sib], before = d[-3 - sib];
        const int reg = mod >> 3 & 7;
        if (whole && op == 0x81 && reg == 1 && (before == 0x66 ? (u32(d + 4) & 0xFFFF) == kFlagAlarm : u32(d + 4) == kFlagAlarm))
            return 2; // or [..], 100
        if (second && op == 0x80 && reg == 1 && d[4] == 1)
            return 2; // or byte [.. + 1], 1
        if (whole && op == 0xBA && before == 0x0F && reg == 5 && d[4] == 8)
            return 2; // bts [..], 8
        if (whole && op == 0x89) // mov [..], register: was the bit put into it just before?
            for (int back = 3; back < 40; ++back) {
                const uint8_t *p = d - sib - back;
                if (p[0] == 0x0F && p[1] == 0xBA && p[2] == 0xE8 + reg && p[3] == 8)
                    return 2; // bts register, 8
                if (p[0] == 0x81 && p[1] == 0xC8 + reg && u32(p + 2) == kFlagAlarm)
                    return 2; // or register, 100
                if (reg == 0 && p[0] == 0x0D && u32(p + 1) == kFlagAlarm)
                    return 2; // or eax, 100
            }
        if (whole && op == 0x09)
            return 1; // or [..], register: which bit is not known
    }
    return 0;
}

// The function a place in the code belongs to, from the game's own table of functions. A function in several pieces leads back to its first.
bool function_of(uint32_t at, uint32_t &begin, uint32_t &end) noexcept
{
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 nt{};
    if (!peek(g_base, &dos, sizeof(dos)) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew <= 0 || dos.e_lfanew > 0x1000 || !peek(g_base + static_cast<uint32_t>(dos.e_lfanew), &nt, sizeof(nt)))
        return false;
    const auto &table = nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
    int64_t low = 0, high = static_cast<int64_t>(table.Size / 12) - 1;
    uint32_t e[3]{};
    bool found = false;
    while (low <= high && !found) {
        const int64_t mid = (low + high) / 2;
        if (!peek(g_base + table.VirtualAddress + static_cast<uint64_t>(mid) * 12, e, 12))
            return false;
        if (at < e[0])
            high = mid - 1;
        else if (at >= e[1])
            low = mid + 1;
        else
            found = true;
    }
    if (!found)
        return false;
    for (int i = 0; i < 8; ++i) {
        uint8_t info[4]{};
        if (!peek(g_base + e[2], info, 4))
            return false;
        if ((info[0] >> 3 & 4) == 0)
            break;
        const uint32_t codes = (static_cast<uint32_t>(info[2]) + 1) & ~1u;
        if (!peek(g_base + e[2] + 4 + codes * 2, e, 12))
            return false;
    }
    begin = e[0];
    end = e[1]; // of its first piece
    return begin < end && end <= kImage;
}

// On a thread of its own: all of the game's code, a piece at a time.
void look_through()
{
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
    const uint64_t since = GetTickCount64();
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 nt{};
    if (peek(g_base, &dos, sizeof(dos)) && dos.e_magic == IMAGE_DOS_SIGNATURE && dos.e_lfanew > 0 && dos.e_lfanew <= 0x1000 && peek(g_base + static_cast<uint32_t>(dos.e_lfanew), &nt, sizeof(nt)) &&
        nt.Signature == IMAGE_NT_SIGNATURE) {
        const uint64_t first = g_base + static_cast<uint32_t>(dos.e_lfanew) + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) + nt.FileHeader.SizeOfOptionalHeader;
        constexpr uint32_t kPiece = 1u << 20, kAround = 64;
        std::vector<uint8_t> piece(kPiece + 2 * kAround);
        for (uint32_t i = 0; i < nt.FileHeader.NumberOfSections && i < 40; ++i) {
            IMAGE_SECTION_HEADER part{};
            if (!peek(first + i * sizeof(part), &part, sizeof(part)) || (part.Characteristics & IMAGE_SCN_MEM_EXECUTE) == 0)
                continue;
            const uint32_t end = std::min<uint32_t>(kImage, part.VirtualAddress + part.Misc.VirtualSize);
            for (uint32_t at = part.VirtualAddress + kAround; at + kAround < end; at += kPiece) {
                const uint32_t size = std::min<uint32_t>(kPiece, end - kAround - at);
                if (!peek(g_base + at - kAround, piece.data(), size + 2 * kAround))
                    continue;
                g_look_bytes += size;
                const uint8_t *const p = piece.data() + kAround;
                for (uint32_t k = 0; k < size; ++k)
                    if (p[k + 2] == 0 && p[k + 3] == 0 && (p[k + 1] == 4 || p[k + 1] == 1))
                        if (const int how = sets_the_bit(p + k); how != 0 && g_hits.size() < 2000)
                            g_hits.push_back({at + k, how == 2, (u32(p + k) & ~1u) == kFlags});
            }
        }
    }
    g_look_ms = GetTickCount64() - since;
    g_look_state = 2;
}

// Once that is done, on the game's thread: which functions they are in, the likeliest first.
void sort_raisers()
{
    if (g_look.joinable())
        g_look.join();
    size_t sure = 0;
    for (const Hit &hit : g_hits)
        sure += hit.sure;
    for (int turn = 0; turn < 3; ++turn)
        for (const Hit &hit : g_hits) {
            uint32_t begin = 0, end = 0;
            if (hit.sure != (turn < 2) || hit.whole != (turn != 1) || g_raisers >= kWays - 1 || !function_of(hit.at, begin, end) || begin == kTarget || begin == kAlarmCall)
                continue;
            bool had = false;
            for (int i = 0; i < g_raisers; ++i)
                had = had || g_raiser[i].begin == begin;
            if (had)
                continue;
            Raiser &r = g_raiser[g_raisers++];
            r.begin = begin;
            r.end = end;
            r.at = hit.at;
            r.sure = hit.sure;
        }
    say("patchbay-panel: looked through %llu MB of the game's code in %llu ms: %zu places set the alarm bit, %zu may, in %d functions", g_look_bytes >> 20, g_look_ms, sure, g_hits.size() - sure, g_raisers);
}

// Sitting in front of one holds the game up for a moment, so two a turn. If it cannot be done just then, it is tried again.
void take_over()
{
    static int at = 0, tries = 0, there = 0, back = 0;
    if (g_look_state.load() == 2) {
        g_look_state = 3;
        sort_raisers();
    }
    if (g_look_state.load() != 3)
        return;
    for (int n = 0; n < 2 && at < g_raisers; ++n) {
        Raiser &r = g_raiser[at];
        vise_hook_desc_v1 desc{};
        desc.size = sizeof(desc);
        desc.target_rva = r.begin;
        desc.detour = g_ways[at + 1];
        desc.original = &g_way[at + 1];
        const auto st = g_host.register_hook(&desc, &g_raiser_hook[at]);
        if (st == VISE_ERR_UNAVAILABLE && ++tries < 60)
            return;
        r.hooked = st == VISE_OK;
        there += r.hooked;
        const bool can = r.sure && r.hooked && r.end - r.begin <= kShort;
        back += can;
        say("patchbay-panel: %X to %X %s the alarm bit at %X%s", r.begin, r.end, r.sure ? "sets" : "may set", r.at, can ? ", can be held back" : r.hooked ? "" : ", cannot sit in front of it");
        ++at;
        tries = 0;
    }
    if (at < g_raisers)
        return;
    g_look_state = 4;
    say("patchbay-panel: in front of %d functions, %d can be held back", there, back);
}

// What was called for the kept shop since the last turn. all: everything, because the alarm went off all the same.
void tell_raisers(bool all)
{
    for (int i = 0; i < g_raisers; ++i) {
        Raiser &r = g_raiser[i];
        const int calls = r.calls.load(), skipped = r.skipped.load();
        if (skipped != r.told && skipped <= 10)
            say("patchbay-panel: the game wanted to raise the alarm (%X), held back (%d)", r.begin, skipped);
        r.told = skipped;
        if (all && calls > 0)
            say("patchbay-panel: called for this shop: %X to %X, %d times, %d held back", r.begin, r.end, calls, skipped);
        // The alarm went off all the same: what was called at that moment, for whatever, and what it is, so that the right one can be told.
        const uint64_t last = r.last.load();
        if (!all || last == 0 || GetTickCount64() - last > 600 || g_shown >= 4)
            continue;
        ++g_shown;
        say("patchbay-panel: called just then: %X to %X, sets it at %X, with %llX %llX %llX %llX", r.begin, r.end, r.at, r.with[0], r.with[1], r.with[2], r.with[3]);
        for (uint32_t at = r.begin; at < r.end && at < r.begin + 0x200; at += 32) {
            uint8_t code[32]{};
            char line[80];
            if (!peek(g_base + at, code, sizeof(code)))
                break;
            for (int k = 0; k < 32; ++k)
                std::snprintf(line + k * 2, 3, "%02X", code[k]);
            say("patchbay-panel:   %X %s", at, line);
        }
    }
}

// ---- the shop that is kept switched off ----

struct Kept {
    uint64_t shop = 0;
    std::vector<uint64_t> panels;
    uint32_t number = 0, flags = 0;
    std::vector<uint64_t> cameras;
    int lines = 0;
};
Kept g_kept;
uint64_t g_kept_next = 0;

void let_go()
{
    g_kept = {};
    g_silent = 0;
    g_silent_shop = 0;
}

void keep_off()
{
    if (const int swallowed = g_swallowed.load(); swallowed != g_swallowed_told) {
        g_swallowed_told = swallowed;
        if (swallowed <= 10)
            say("patchbay-panel: the game's scripts wanted to raise the alarm of shop %u, swallowed (%d)", g_silent.load(), swallowed);
    }
    const uint64_t now = GetTickCount64();
    if (g_kept.shop == 0 || now < g_kept_next)
        return;
    g_kept_next = now + 250;
    if (number_at(g_kept.shop + kNumber) != g_kept.number) {
        say("patchbay-panel: shop %u is gone, so it is let go", g_kept.number);
        let_go();
        return;
    }
    const uint32_t flags = number_at(g_kept.shop + kFlags);
    tell_raisers((flags & ~g_kept.flags & kFlagAlarm) != 0);
    if (flags != g_kept.flags && ++g_kept.lines <= 30)
        say("patchbay-panel: shop %u: flags %08X to %08X%s", g_kept.number, g_kept.flags, flags, (flags & ~g_kept.flags & kFlagAlarm) != 0 ? ", the alarm went off" : "");
    g_kept.flags = flags;
    for (const uint64_t panel : g_kept.panels) {
        const uint32_t used = number_at(panel + kPanelUsed), how = number_at(panel + kPanelHow);
        if (panel_off(panel) && ++g_kept.lines <= 30)
            say("patchbay-panel: shop %u: its panel was %u %u, now it is off", g_kept.number, used, how);
    }
    int again = 0;
    if ((flags & kFlagOff) == 0 && set_number(g_kept.shop + kFlags, flags | kFlagOff)) {
        g_kept.flags = flags | kFlagOff;
        ++again;
    }
    for (const uint64_t camera : g_kept.cameras)
        if (!is_off(camera) && switch_off(camera))
            ++again;
    if (again > 0 && ++g_kept.lines <= 20)
        say("patchbay-panel: shop %u: the game had switched %d things on again, now they are off", g_kept.number, again);
}

bool is_a(const Thing &t, uint32_t what) noexcept { return (t.v[0] | static_cast<uint64_t>(t.v[1]) << 32) == g_base + what; }

// The cameras by what they are, as places in the list.
std::vector<size_t> cameras_of(const std::vector<Thing> &things)
{
    std::vector<size_t> out;
    for (size_t i = 0; i < things.size(); ++i)
        if (is_a(things[i], kCamera))
            out.push_back(i);
    return out;
}

// Which of them are of the kind that is switched off, by what they have in common. how_sure: how many values point to them.
std::vector<size_t> same_kind(const std::vector<Thing> &things, size_t many, int &how_sure)
{
    how_sure = 0;
    std::vector<size_t> on;
    for (size_t i = 0; i < things.size(); ++i)
        if (is_on(things[i]))
            on.push_back(i);
    if (on.empty() || on.size() > many || many == 0)
        return {};
    std::vector<std::pair<std::vector<size_t>, int>> votes;
    for (uint32_t k = 0; k < kThingSize / 4; ++k) {
        if (k == kThingOff / 4 || k == kThingState / 4)
            continue;
        const uint32_t value = things[on[0]].v[k];
        std::vector<size_t> alike;
        for (size_t i = 0; i < things.size(); ++i)
            if (things[i].v[k] == value)
                alike.push_back(i);
        if (alike.size() != many || !std::includes(alike.begin(), alike.end(), on.begin(), on.end()))
            continue;
        // What points into the game itself says what sort of thing it is, and counts for three.
        const uint64_t whole = k + 1 < kThingSize / 4 ? value | static_cast<uint64_t>(things[on[0]].v[k + 1]) << 32 : 0;
        const int weight = (k & 1u) == 0 && whole >= g_base && whole < g_base + kImage ? 3 : 1;
        bool had = false;
        for (auto &[who, count] : votes)
            if (who == alike) {
                count += weight;
                had = true;
            }
        if (!had)
            votes.emplace_back(alike, weight);
    }
    std::sort(votes.begin(), votes.end(), [](const auto &a, const auto &b) { return a.second > b.second; });
    if (votes.empty())
        return on.size() == many ? on : std::vector<size_t>{};
    how_sure = votes[0].second;
    const int next = votes.size() > 1 ? votes[1].second : 0;
    if (how_sure < 3 || how_sure < next * 2)
        return on.size() == many ? on : std::vector<size_t>{};
    return votes[0].first;
}

// Once a session: every device, so that the log shows what there is if it does not work.
void tell_things(const std::vector<Thing> &things)
{
    if (g_told)
        return;
    g_told = true;
    for (size_t i = 0; i < things.size(); ++i) {
        const Thing &t = things[i];
        float at[3]{};
        std::memcpy(at, &t.v[kThingPlace / 4], sizeof(at));
        say("patchbay-panel:   %zu: %08X %08X %08X %08X %08X %08X, off %X, state %X, at %.1f %.1f %.1f", i, t.v[0], t.v[1], t.v[2], t.v[3], t.v[4], t.v[5], t.v[kThingOff / 4], t.v[kThingState / 4],
            static_cast<double>(at[0]), static_cast<double>(at[1]), static_cast<double>(at[2]));
    }
}

// Once a session too.
void tell_everything(const std::vector<Thing> &things)
{
    static bool told = false;
    if (told || things.empty())
        return;
    told = true;
    char line[120];
    for (size_t i = 0; i < things.size() && g_queue.size() < 900; ++i)
        for (uint32_t k = 0; k + 8 <= kThingSize / 4 + 4; k += 8) {
            const uint32_t *v = things[i].v + k;
            const bool half = k + 8 > kThingSize / 4;
            std::snprintf(line, sizeof(line), "patchbay-panel: thing %zu +%X: %08X %08X %08X %08X %08X %08X %08X %08X", i, k * 4, v[0], v[1], v[2], v[3], half ? 0 : v[4], half ? 0 : v[5], half ? 0 : v[6],
                          half ? 0 : v[7]);
            g_queue.emplace_back(line);
        }
}

void answer(const char *json, const char *why)
{
    say("patchbay-panel: %s: flags %08X", why, number_at(g_shop + kFlags));
    state(json);
    forget();
}

// A second and a half later: whether the game has left it as it is.
void see_after()
{
    if (GetTickCount64() - g_since < 1500)
        return;
    size_t still = 0;
    for (const uint64_t at : g_off)
        still += is_off(at);
    say("patchbay-panel: %zu of %zu devices are still off", still, g_off.size());
    const bool good = number_at(g_shop + kNumber) == g_number && (number_at(g_shop + kFlags) & kFlagOff) != 0 && still == g_off.size();
    if (!good)
        let_go();
    if (good) {
        g_kept = {};
        g_silent = g_number;
        g_silent_shop = g_shop;
        g_kept.shop = g_shop;
        g_kept.number = g_number;
        g_kept.panels = g_panels;
        g_kept.cameras = g_off;
        g_kept.flags = number_at(g_shop + kFlags);
        g_kept_next = 0;
    }
    answer(good ? "\"off\"" : "\"failed\"", good ? "it is off and stays so" : "the game has undone it");
}

// ---- orders ----

// The numbers in a JSON string or a bare number, up to three.
int numbers_of(vise_str_view_t payload, uint64_t (&out)[3])
{
    if (payload.data == nullptr || payload.len > 60)
        return 0;
    std::string s(payload.data, payload.len);
    if (s.size() >= 2 && s.front() == '"' && s.back() == '"')
        s = s.substr(1, s.size() - 2);
    for (const char c : s)
        if ((c < '0' || c > '9') && c != ' ')
            return 0;
    int n = 0;
    const char *at = s.c_str();
    while (n < 3) {
        char *next = nullptr;
        const uint64_t v = std::strtoull(at, &next, 10);
        if (next == at)
            break;
        out[n++] = v;
        at = next;
    }
    return n;
}

void VISE_CALL on_shop(void *, vise_str_view_t, vise_str_view_t payload)
{
    forget();
    uint64_t v[3]{};
    if (numbers_of(payload, v) == 1 && v[0] <= 0xFFFFFFFFull && g_ready)
        g_number = static_cast<uint32_t>(v[0]);
    if (g_number == 0)
        state("\"none\"");
}

void VISE_CALL on_device(void *, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[3]{};
    if (g_number == 0 || g_listen_until != 0 || g_shop != 0 || g_devices >= kDevices || numbers_of(payload, v) != 1 || v[0] == 0 || v[0] > 0xFFFFFFFFull)
        return;
    Device &d = g_device[g_devices++];
    d.shop = 0;
    d.state.store(0);
    d.number.store(static_cast<uint32_t>(v[0]));
}

void VISE_CALL on_listen(void *, vise_str_view_t, vise_str_view_t)
{
    if (g_number == 0 || g_listen_until != 0 || g_shop != 0)
        return;
    g_listen_until = GetTickCount64() + 1500;
    state("\"listening\"");
}

void VISE_CALL on_off(void *, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[3]{};
    if (g_shop == 0 || g_waiting || numbers_of(payload, v) != 3 || v[0] > 0xFFFFFFFFull || v[2] > 200 || v[1] > v[2])
        return;
    const auto things = things_of(static_cast<size_t>(v[2]));
    tell_things(things);
    g_panels.clear();
    for (const Thing &t : things)
        if (is_a(t, kPanel))
            g_panels.push_back(t.at);
    int sure = 0;
    auto which = cameras_of(things);
    const bool by_label = !which.empty() && which.size() == v[1];
    if (!by_label)
        which = same_kind(things, static_cast<size_t>(v[1]), sure);
    // The second time, in the same shop: the same ones, though now none is on.
    if (which.empty() && g_kept.shop == g_shop && g_kept.number == g_number)
        for (size_t i = 0; i < things.size(); ++i)
            if (std::find(g_kept.cameras.begin(), g_kept.cameras.end(), things[i].at) != g_kept.cameras.end())
                which.push_back(i);
    if (!by_label && g_number == kKnownShop && things.size() == kKnownAll && v[1] == kKnownMany) {
        const std::vector<size_t> known{kKnownFirst, kKnownFirst + 1, kKnownFirst + 2, kKnownFirst + 3};
        bool others = false; // one that is on, and is none of them: then the list is not in the order it was
        for (size_t i = 0; i < things.size(); ++i)
            others = others || (is_on(things[i]) && std::find(known.begin(), known.end(), i) == known.end());
        if (!others) {
            say("patchbay-panel: the shop of the recording; by their values it would be %s", which == known ? "the same" : which.empty() ? "not clear" : "others");
            if (which != known)
                tell_everything(things);
            which = known;
        }
    }
    std::string names;
    for (const size_t i : which)
        names += " " + std::to_string(i);
    say("patchbay-panel: %zu of %llu devices read, %llu to switch off:%s, %s", things.size(), v[2], v[1], which.empty() ? " not clear which" : names.c_str(),
        by_label ? "they are cameras" : (std::to_string(sure) + " values say so").c_str());
    if (which.empty()) {
        tell_everything(things);
        answer("\"failed\"", "nothing was changed");
        return;
    }
    // The shop's flag first: with it the shop does not call anybody any more, whatever its devices see.
    const uint32_t before = number_at(g_shop + kFlags);
    bool ok = set_number(g_shop + kFlags, before | kFlagOff);
    for (const size_t i : which) {
        ok = ok && (is_off(things[i].at) || switch_off(things[i].at));
        g_off.push_back(things[i].at);
    }
    int panels = 0;
    for (const uint64_t panel : g_panels) {
        say("patchbay-panel: a panel, %u %u", number_at(panel + kPanelUsed), number_at(panel + kPanelHow));
        panels += panel_off(panel);
    }
    // What it keeps of the person, if it has a record: the one with just these marks. If two have the same, none is touched.
    const uint32_t marks = static_cast<uint32_t>(v[0]);
    const uint64_t list = pointer_at(g_shop + kPeople);
    uint64_t person = 0;
    int found = 0;
    for (int i = 0; list != 0 && marks != 0 && i < kList; ++i) {
        const uint64_t record = pointer_at(list + static_cast<uint64_t>(i) * 8);
        if (record == 0 || record == person || number_at(record + kMarks) != marks)
            continue;
        person = record;
        ++found;
    }
    if (found == 1 && ok)
        ok = set_number(person + kMarks, marks | kMarkOff) && set_number(person + kAgain, 0);
    say("patchbay-panel: %s, flags were %08X, %d of %zu panels, %d records with the marks %08X%s", ok ? "all set" : "not all could be set", before, panels, g_panels.size(), found, marks, found == 1 && ok ? ", set too" : "");
    if (!ok) {
        answer("\"failed\"", "it cannot be written to");
        return;
    }
    g_silent = g_number;
    g_silent_shop = g_shop;
    g_since = GetTickCount64();
    g_waiting = true;
}

void VISE_CALL on_release(void *, vise_str_view_t, vise_str_view_t) { let_go(); }

void VISE_CALL on_where(void *, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[3]{};
    if (g_shop == 0 || g_waiting || numbers_of(payload, v) != 1 || v[0] > 200)
        return;
    const auto things = things_of(static_cast<size_t>(v[0]));
    int panels = 0, others = 0;
    for (int pass = 1; pass >= 0; --pass)
        for (const Thing &t : things) {
            if (is_a(t, kCamera) || is_a(t, kPanel) != (pass == 1))
                continue;
            float at[3]{};
            std::memcpy(at, &t.v[kThingPlace / 4], sizeof(at));
            if (!(std::fabs(at[0]) < 20000.0f && std::fabs(at[1]) < 20000.0f && std::fabs(at[2]) < 5000.0f) || (at[0] == 0.0f && at[1] == 0.0f) || panels + others >= 40)
                continue;
            ++(pass == 1 ? panels : others);
            char json[96];
            std::snprintf(json, sizeof(json), "\"%d %.3f %.3f %.3f\"", pass, static_cast<double>(at[0]), static_cast<double>(at[1]), static_cast<double>(at[2]));
            g_host.emit_event("patchbay.alarm.spot", json, VISE_EVENT_EMIT_DEFERRED);
        }
    say("patchbay-panel: shop %u: %zu of %llu devices read, %d panels, %zu cameras, %d others", g_number, things.size(), v[0], panels, cameras_of(things).size(), others);
    state("\"told\"");
    forget();
}

// ---- safes ----

constexpr uint32_t kSafeKind = 1, kUnlock = 0x5900E392; // joaat unlocksafe
constexpr uint64_t kCalm = 400, kLook = 7000;           // what changes in the first moment does so by itself

struct Safe {
    uint64_t shop = 0, since = 0, next = 0;
    uint32_t number = 0;
    size_t which = SIZE_MAX; // in the list
    std::vector<Thing> before;
    std::vector<std::vector<bool>> had; // what has changed already
    int lines = 0, calm = 0;
    bool changed = false;
};
Safe g_safe;

// What was sent to safes, by whomever. The number is set last, as the game may be on another thread.
struct Sent {
    uint64_t shop;
    uint32_t index;
    std::atomic<uint32_t> number;
};
constexpr int kSent = 40;
Sent g_sent[kSent]{};
std::atomic<int> g_sent_count{0};
int g_sent_told = 0;

// Five numbers with fractions in a JSON string.
bool places_of(vise_str_view_t payload, double (&out)[5])
{
    if (payload.data == nullptr || payload.len < 2 || payload.len > 120 || payload.data[0] != '"')
        return false;
    const std::string s(payload.data + 1, payload.len - 2);
    const char *at = s.c_str();
    for (double &v : out) {
        char *next = nullptr;
        v = std::strtod(at, &next);
        if (next == at || !std::isfinite(v))
            return false;
        at = next;
    }
    return *at == 0;
}

uint64_t sort_of(const Thing &t) noexcept { return t.v[0] | static_cast<uint64_t>(t.v[1]) << 32; }

void VISE_CALL on_safe(void *, vise_str_view_t, vise_str_view_t payload)
{
    double v[5]{};
    if (g_shop == 0 || g_waiting || !places_of(payload, v) || v[0] < 1 || v[0] > 200 || v[1] < 1 || v[1] > v[0])
        return;
    const auto things = things_of(static_cast<size_t>(v[0]));
    tell_things(things);
    // The nearest of a sort of which there are as many as safes.
    g_safe = {};
    double least = 2.5;
    int index = -1;
    for (size_t i = 0; i < things.size(); ++i) {
        float at[3]{};
        std::memcpy(at, &things[i].v[kThingPlace / 4], sizeof(at));
        const double away = std::hypot(at[0] - v[2], at[1] - v[3], at[2] - v[4]);
        if (is_a(things[i], kCamera) || is_a(things[i], kPanel) || !(away < least))
            continue;
        size_t alike = 0, before = 0;
        for (size_t k = 0; k < things.size(); ++k)
            if (sort_of(things[k]) == sort_of(things[i])) {
                ++alike;
                before += k < i;
            }
        if (static_cast<double>(alike) != v[1])
            continue;
        least = away;
        index = static_cast<int>(before);
        g_safe.which = i;
    }
    if (index >= 0)
        say("patchbay-panel: shop %u: the safe is device %zu, number %d of %.0f, sort %llX, %.1f m from where it was seen", g_number, g_safe.which, index, v[1], sort_of(things[g_safe.which]) - g_base, least);
    else
        say("patchbay-panel: shop %u: %zu devices read, none is where the safe was seen", g_number, things.size());
    if (!things.empty()) {
        g_safe.shop = g_shop;
        g_safe.number = g_number;
        g_safe.since = GetTickCount64();
        g_safe.before = things;
        g_safe.had.assign(things.size(), std::vector<bool>(kThingSize / 4));
    }
    char json[24];
    std::snprintf(json, sizeof(json), "\"safe %d\"", index);
    state(json);
    forget();
}

void watch_safe()
{
    const int count = std::min(g_sent_count.load(), kSent);
    for (; g_sent_told < count && g_sent[g_sent_told].number.load() != 0; ++g_sent_told) {
        const Sent &sent = g_sent[g_sent_told];
        const uint32_t number = sent.number.load();
        say("patchbay-panel: safe %u of shop %u was sent %X%s", sent.index, number_at(sent.shop + kNumber), number, number == kUnlock ? ", unlocksafe" : "");
    }
    const uint64_t now = GetTickCount64();
    if (g_safe.shop == 0 || now < g_safe.next)
        return;
    g_safe.next = now + 50;
    if (now - g_safe.since > kLook || number_at(g_safe.shop + kNumber) != g_safe.number) {
        say("patchbay-panel: safe: %d values changed, %d more by themselves", g_safe.lines, g_safe.calm);
        g_safe = {};
        return;
    }
    const bool calm = now - g_safe.since < kCalm;
    for (size_t i = 0; i < g_safe.before.size(); ++i) {
        const Thing &was = g_safe.before[i];
        uint32_t is[kThingSize / 4];
        if (!peek(was.at, is, sizeof(is)))
            continue;
        for (uint32_t k = 0; k < kThingSize / 4; ++k) {
            if (is[k] == was.v[k] || g_safe.had[i][k])
                continue;
            g_safe.had[i][k] = true;
            if (calm) {
                ++g_safe.calm;
                continue;
            }
            if (++g_safe.lines <= 60)
                say("patchbay-panel: safe: device %zu +%X: %X to %X%s", i, k * 4, was.v[k], is[k], i == g_safe.which ? ", the safe" : "");
            if (i == g_safe.which && !g_safe.changed) {
                g_safe.changed = true;
                state("\"changed\"");
            }
        }
    }
}

void VISE_CALL on_stop(void *, vise_str_view_t, vise_str_view_t)
{
    if (!g_waiting)
        forget();
}

// The devices went by, or the time is up. Each came with the shop, and the shop has to carry its number.
void sort_out()
{
    g_listen_until = 0;
    uint64_t shop = 0;
    int there = 0;
    for (int n = 0; n < g_devices; ++n)
        if (g_device[n].state.load() != 0) {
            ++there;
            shop = shop != 0 ? shop : g_device[n].shop;
        }
    for (Device &d : g_device)
        d.number.store(0);
    const bool right = shop != 0 && (shop & 7u) == 0 && number_at(shop + kNumber) == g_number;
    say("patchbay-panel: %d of %d devices went by, the shop is at %llX%s", there, g_devices, shop, right ? "" : ", but that is not it");
    if (!right) {
        state("\"blind\"");
        forget();
        return;
    }
    g_shop = shop;
    state("\"ready\"");
}

// ---- controllers ----

bool g_test = false; // no real controllers, keyboard, mouse and focus then

// As XInput gives it.
struct Pad {
    uint32_t packet;
    uint16_t buttons;
    uint8_t lt, rt;
    int16_t lx, ly, rx, ry;
};
static_assert(sizeof(Pad) == 16);
using GetPad = DWORD(WINAPI *)(DWORD, Pad *);
GetPad g_get_pad = nullptr;
// VISE's own xinput1_4.dll notes down which controllers answer whoever asks, and its keyboard plugin steps back for two seconds after each such note, also for a controller the
// game never asks for. So it is only asked itself where Windows' own file cannot be had. It can also stand in for a controller with the keyboard, and says which ones
// are there to be touched.
using IsReal = int(__cdecl *)(uint32_t);
IsReal g_is_real = nullptr;
// The buttons that are held back from the game while a menu is open. The second is in VISE after 0.9.10.
using HeldBack = uint32_t(__cdecl *)();
HeldBack g_held_back[2]{};
bool g_pad_on[4]{}, g_pad_heard[4]{};
uint64_t g_pad_again[4]{};
int g_pad_count = 0, g_pad_kind = 0;
uint64_t g_pad_sent = 0;
uint32_t g_pad_was[4 + ps::Reader::kMost]{};
bool g_ps_said[ps::Reader::kMost]{};
ps::Reader g_ps;
std::string g_pad_said;

// The same middle that does not count, and the same scale, as VISE's vise.input.pad_axis.
int thousandths(int16_t value, int dead) noexcept
{
    const int size = value < 0 ? -static_cast<int>(value) : value;
    if (size <= dead)
        return 0;
    const int scaled = (size - dead) * 1000 / (32767 - dead);
    return (value < 0 ? -1 : 1) * (scaled > 1000 ? 1000 : scaled);
}

template <typename Fn>
Fn from(HMODULE lib, const char *name) noexcept
{
    return lib == nullptr ? nullptr : reinterpret_cast<Fn>(reinterpret_cast<void *>(GetProcAddress(lib, name)));
}

// Where Xbox controllers are read. Once VISE is there, as in the game: that says that it runs with controllers at all.
void find_xinput()
{
    const HMODULE vise = GetModuleHandleW(L"xinput1_4.dll");
    if (vise == nullptr)
        return;
    g_held_back[0] = from<HeldBack>(vise, "vise_xinput_get_suppress_mask");
    g_held_back[1] = from<HeldBack>(vise, "vise_xinput_get_compat_suppress_mask");
    HMODULE lib = nullptr;
    const char *whose = "Windows";
    // Somebody else's file that VISE hands everything on to, like one for controllers that are not Xbox ones.
    if (const auto chain = from<HeldBack>(vise, "vise_xinput_get_chain_state"); chain != nullptr && chain() == 2) {
        lib = GetModuleHandleW(L"xinput1_4_orig.dll");
        whose = "xinput1_4_orig.dll";
    }
    if (lib == nullptr && g_test) {
        lib = GetModuleHandleW(L"windows_xinput.dll");
    } else if (lib == nullptr) {
        wchar_t path[MAX_PATH + 16]{};
        const UINT n = GetSystemDirectoryW(path, MAX_PATH);
        if (n > 0 && n < MAX_PATH && wcscat_s(path, L"\\xinput1_4.dll") == 0)
            lib = LoadLibraryW(path);
    }
    g_get_pad = from<GetPad>(lib, "XInputGetState");
    if (g_get_pad == nullptr) {
        g_get_pad = from<GetPad>(vise, "XInputGetState");
        g_is_real = from<IsReal>(vise, "vise_xinput_has_physical_pad");
        whose = "VISE";
    }
    if (g_get_pad != nullptr)
        say("patchbay-panel: Xbox controllers are read from %s", whose);
}

// What a menu that is open keeps for itself is not for the mod either. All of them: the sticks as well.
uint32_t held_back() noexcept
{
    uint32_t out = 0;
    for (const auto ask : g_held_back)
        out |= ask == nullptr ? 0 : ask();
    return out & 0xFFFF;
}

// Controllers that SDL has, asked the way VISE does it. The launcher brings SDL along; it is never loaded here. True if there is one that is not read in here: another kind,
// like Nintendo's, or a PlayStation one that cannot be opened. VISE finds that one without reaching for the game's input, so the mod may ask it.
bool others_by_sdl(bool xbox, bool shut) noexcept
{
    static HMODULE known = nullptr;
    static uint32_t(__cdecl * was_init)(uint32_t) = nullptr;
    static uint32_t *(__cdecl * all)(int *) = nullptr;
    static void(__cdecl * let)(void *) = nullptr;
    static int(__cdecl * kind_of)(uint32_t) = nullptr;
    static const char *(__cdecl * name_of)(uint32_t) = nullptr;
    const HMODULE lib = GetModuleHandleW(L"SDL3.dll");
    if (lib != known) {
        known = lib;
        was_init = from<decltype(was_init)>(lib, "SDL_WasInit");
        all = from<decltype(all)>(lib, "SDL_GetGamepads");
        let = from<decltype(let)>(lib, "SDL_free");
        kind_of = from<decltype(kind_of)>(lib, "SDL_GetGamepadTypeForID");
        name_of = from<decltype(name_of)>(lib, "SDL_GetGamepadNameForID");
    }
    constexpr uint32_t kGamepads = 0x2000;
    if (lib == nullptr || was_init == nullptr || all == nullptr || let == nullptr || kind_of == nullptr || name_of == nullptr || (was_init(kGamepads) & kGamepads) == 0)
        return false;
    int count = 0;
    uint32_t *ids = all(&count);
    bool out = false;
    for (int i = 0; ids != nullptr && i < count && !out; ++i) {
        const int kind = kind_of(ids[i]); // 2 and 3 Xbox, 5 and 6 PlayStation
        const char *name = name_of(ids[i]);
        const bool made_up = name != nullptr && std::strcmp(name, "VISE Virtual Controller") == 0; // the keyboard
        out = !made_up && !((kind == 2 || kind == 3) && xbox) && !((kind == 5 || kind == 6) && !shut);
    }
    if (ids != nullptr)
        let(ids);
    return out;
}

void pads()
{
    if (g_get_pad == nullptr) // without it there may still be PlayStation ones
        find_xinput();
    const uint32_t back = held_back();
    const uint64_t now = GetTickCount64();
    int xbox = 0, others = 0, best[6]{};
    uint32_t buttons = 0;
    bool asked = false, real = false, shut = false;
    // The strongest of each, and which of them was used last: that one gives the buttons their names.
    const auto add = [&](int who, int kind, uint32_t down, const int (&given)[6]) {
        static constexpr int kStill[6]{};
        const int(&at)[6] = back == 0xFFFF ? kStill : given;
        down &= ~back;
        buttons |= down;
        bool moved = (down & ~g_pad_was[who]) != 0;
        for (int k = 0; k < 6; ++k) {
            moved = moved || std::abs(at[k]) > 500;
            if (std::abs(at[k]) > std::abs(best[k]))
                best[k] = at[k];
        }
        g_pad_was[who] = down;
        if (moved)
            g_pad_kind = kind;
    };
    for (DWORD i = 0; i < 4 && g_get_pad != nullptr; ++i) {
        // To ask for one that is not there takes long: one a turn, and each every two seconds.
        if (!g_pad_on[i] && (asked || now < g_pad_again[i]))
            continue;
        asked = asked || !g_pad_on[i];
        Pad pad{};
        g_pad_on[i] = g_get_pad(i, &pad) == ERROR_SUCCESS;
        if (!g_pad_on[i]) {
            g_pad_again[i] = now + 2000;
            g_pad_was[i] = 0;
            continue;
        }
        ++xbox;
        real = real || g_is_real == nullptr || g_is_real(i) != 0;
        if (pad.buttons != 0 && !g_pad_heard[i]) {
            g_pad_heard[i] = true;
            say("patchbay-panel: buttons come from controller %lu", i + 1);
        }
        add(static_cast<int>(i), 0, pad.buttons, {pad.lt * 1000 / 255, pad.rt * 1000 / 255, thousandths(pad.lx, 7849), thousandths(pad.ly, 7849), thousandths(pad.rx, 8689), thousandths(pad.ry, 8689)});
    }
    ps::Reader::Slot slots[ps::Reader::kMost];
    g_ps.read(slots);
    for (int i = 0; i < ps::Reader::kMost; ++i) {
        const ps::Reader::Slot &p = slots[i];
        if (p.shut && !g_ps_said[i])
            say("patchbay-panel: %s is there, but another program keeps it for itself", p.kind == ps::kDualSense ? "DualSense" : "DualShock 4");
        if (p.shut)
            g_ps_said[i] = shut = true;
        // One that has not sent anything yet may be charging, or be held by somebody else.
        if (!p.on || p.reports == 0) {
            g_pad_was[4 + i] = 0;
            g_ps_said[i] = g_ps_said[i] && (p.on || p.shut);
            continue;
        }
        ++others;
        real = true;
        if (!g_ps_said[i]) {
            g_ps_said[i] = true;
            say("patchbay-panel: %s connected by %s", p.kind == ps::kDualSense ? "DualSense" : "DualShock 4", p.cable ? "cable" : "Bluetooth");
            if (xbox == 0)
                g_pad_kind = p.kind;
        }
        const ps::State &q = p.state;
        add(4 + i, p.kind, q.buttons, {q.lt * 1000 / 255, q.rt * 1000 / 255, thousandths(q.lx, 5000), thousandths(q.ly, 5000), thousandths(q.rx, 5000), thousandths(q.ry, 5000)});
    }
    if (others == 0)
        g_pad_kind = 0;
    const int count = xbox + others;
    if (xbox != g_pad_count) {
        g_pad_count = xbox;
        say("patchbay-panel: %d Xbox controllers connected%s", xbox, xbox > 1 ? ", all are read" : "");
    }
    static uint64_t sdl_again = 0;
    static bool sdl = false;
    if (now >= sdl_again) {
        sdl_again = now + 2000;
        sdl = others_by_sdl(g_get_pad != nullptr, shut);
    }
    char text[96]{};
    if (count > 0)
        std::snprintf(text, sizeof(text), "\"%u %d %d %d %d %d %d %d %d %d\"", buttons, best[0], best[1], best[2], best[3], best[4], best[5], real ? 1 : 0, g_pad_kind, sdl ? 1 : 0);
    else
        std::snprintf(text, sizeof(text), "\"%s\"", sdl ? "sdl" : "off");
    // Now and then also when nothing has changed: the mod may have been loaded anew, and has to know that the plugin is there.
    if (g_pad_said == text && now - g_pad_sent < 2000)
        return;
    g_pad_said = text;
    g_pad_sent = now;
    g_host.emit_event("patchbay.pads", text, VISE_EVENT_EMIT_DEFERRED);
}

// ---- the line in the pause menu, and its page ----

vise_handle_t g_entry{}, g_menu_order{}, g_list_order{}, g_sounds_order{};
sample::Player g_player; // only for the page's thread, and once that is gone
int g_mute_said = 0;
std::mutex g_page_lock; // for the next two
keys::Page g_page;
bool g_listed = false; // the mod has said what there is to change
// Shut, open, or just left: then the pause menu still gets nothing, because the press that closed the page would close it as well.
enum Stage { kShut, kOpen, kLeft };
std::atomic<int> g_stage{kShut};
std::atomic<uint64_t> g_accepted_at{0};
std::atomic<uint32_t> g_ticks{0};
std::thread g_page_thread;

// The game's window: the one the player has just picked the line in.
HWND game_window()
{
    const auto ours = [](HWND w) {
        DWORD owner = 0;
        return w != nullptr && GetWindowThreadProcessId(w, &owner) != 0 && owner == GetCurrentProcessId();
    };
    const HWND front = GetForegroundWindow();
    if (ours(front))
        return front;
    for (HWND w = nullptr; (w = FindWindowExW(nullptr, w, L"sgaWindowClass", nullptr)) != nullptr;)
        if (ours(w))
            return w;
    return nullptr;
}

HMODULE own_module() noexcept
{
    HMODULE out = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<const wchar_t *>(&g_ticks), &out);
    return out;
}

// Everything that is held now. On the page's own thread, so it keeps its own memory of empty places.
keys::Input held_now(HWND game, const RECT &at, bool &ps)
{
    static bool on[4]{};
    static uint64_t again[4]{};
    keys::Input in;
    const uint64_t now = GetTickCount64();
    const auto push = [&](int x, int y) { in.stick |= (y > 18000 ? 1u : 0u) | (y < -18000 ? 2u : 0u) | (x < -18000 ? 4u : 0u) | (x > 18000 ? 8u : 0u); };
    bool asked = false;
    for (DWORD i = 0; i < 4 && g_get_pad != nullptr; ++i) {
        if (!on[i] && (asked || now < again[i]))
            continue;
        asked = asked || !on[i];
        Pad pad{};
        on[i] = g_get_pad(i, &pad) == ERROR_SUCCESS;
        if (!on[i]) {
            again[i] = now + 2000;
            continue;
        }
        pad.buttons &= static_cast<uint16_t>(~held_back());
        in.pad |= pad.buttons;
        push(pad.lx, pad.ly);
        if (pad.buttons != 0)
            ps = false;
    }
    ps::Reader::Slot slots[ps::Reader::kMost];
    g_ps.read(slots);
    for (const auto &p : slots)
        if (p.on && p.reports != 0) {
            in.pad |= p.state.buttons;
            push(p.state.lx, p.state.ly);
            if (p.state.buttons != 0) // Steam may pass it on as an Xbox one at the same time
                ps = true;
        }
    in.ps = ps;
    if (g_test || GetForegroundWindow() != game)
        return in;
    for (int vk = 1; vk < 255; ++vk)
        in.keys[static_cast<size_t>(vk)] = (vk < 0xC3 || vk > 0xDA) && (GetAsyncKeyState(vk) & 0x8000) != 0;
    CURSORINFO mouse{};
    mouse.cbSize = sizeof(mouse);
    if (GetCursorInfo(&mouse) && mouse.ptScreenPos.x >= at.left && mouse.ptScreenPos.x < at.right && mouse.ptScreenPos.y >= at.top && mouse.ptScreenPos.y < at.bottom) {
        const float k = 1080.f / static_cast<float>(at.bottom - at.top);
        in.x = static_cast<float>(mouse.ptScreenPos.x - at.left) * k;
        in.y = static_cast<float>(mouse.ptScreenPos.y - at.top) * k;
        in.pointer = (mouse.flags & CURSOR_SHOWING) == 0;
    }
    return in;
}

// The page, from the moment the line is picked until the pause menu has its presses back.
void run_page(HWND game, vise_handle_t entry, bool ps)
{
    (void)SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    screen::Painter painter;
    screen::Window window;
    const uint64_t opened = GetTickCount64();
    uint64_t touched = opened, unheard = 0, part_at = opened;
    uint32_t part = g_ticks.load();
    bool still = false, first = true, seen = false; // whether scripts stand still while the menu is open
    std::string drawn;
    RECT was{};
    const char *why = nullptr, *left = "closed";
    if (!window.make())
        why = "Windows gives no window for it";
    while (why == nullptr && g_stage.load() == kOpen) {
        screen::Window::turn();
        const uint64_t now = GetTickCount64();
        RECT at{};
        POINT corner{};
        if (!IsWindow(game)) {
            left = "the game's window is gone";
            break;
        }
        const bool there = !IsIconic(game) && GetClientRect(game, &at) && ClientToScreen(game, &corner) && at.right >= 320 && at.bottom >= 180;
        OffsetRect(&at, corner.x, corner.y);
        const keys::Input in = held_now(game, at, ps);
        if (in.pad != 0 || in.stick != 0 || std::find(in.keys.begin(), in.keys.end(), true) != in.keys.end())
            touched = now;
        // Scripts stand still while the game is paused. If they run again, the pause menu has gone some other way.
        if (now - part_at >= 400) {
            const uint32_t ticks = g_ticks.load();
            const bool runs = ticks - part >= 3;
            if (first)
                still = !runs;
            else if (still && runs) {
                left = "the game goes on";
                break;
            }
            first = false;
            part = ticks;
            part_at = now;
            (void)g_host.set_pause_page_active(entry, true); // it forgets this when it is built anew
        }
        keys::Page::Result what = keys::Page::kNothing;
        std::string saved, look, sound;
        int percent = 0;
        bool heard = false, volumes = false;
        {
            const std::lock_guard<std::mutex> hold(g_page_lock);
            what = g_page.step(in, now);
            // The menu heard somebody accept, and here nothing was touched: only the game hears that controller.
            const uint64_t accepted = g_accepted_at.load();
            if (unheard == 0 && accepted > opened + 500 && now > accepted + 200 && touched + 600 < accepted) {
                unheard = now;
                g_page.note("Only the game hears this controller. Close the pause menu and the page comes up.");
            }
            volumes = g_page.side() == 2;
            if (what == keys::Page::kChanged)
                saved = volumes ? g_page.sounds() : g_page.saved();
            heard = g_page.sample(now, sound, percent);
            look = g_page.look();
        }
        if (!saved.empty())
            g_host.emit_event(volumes ? "patchbay.volumes" : "patchbay.binds", "\"" + saved + "\"", VISE_EVENT_EMIT_DEFERRED);
        if (heard) {
            if (const char *silent = g_player.play(own_module(), sound, percent, g_test); silent != nullptr && g_mute_said++ < 3)
                say("patchbay-panel: %s is not heard in the pause menu: %s", sound.c_str(), silent);
            else if (g_test && silent == nullptr)
                say("patchbay-panel: plays %s, %d", sound.c_str(), percent);
        }
        if (what == keys::Page::kClose)
            break;
        if (unheard != 0 && now > unheard + 5000) {
            why = "only the game hears this controller";
            break;
        }
        if (!there || (!g_test && GetForegroundWindow() != game)) {
            window.hide(); // it must not lie on top of other programs
            drawn.clear();
        } else if (look != drawn || !EqualRect(&at, &was)) {
            const std::lock_guard<std::mutex> hold(g_page_lock);
            if (!painter.size(at.right - at.left, at.bottom - at.top) || !painter.draw(g_page) || !window.show(painter, {at.left, at.top})) {
                why = "it cannot be drawn";
                break;
            }
            if (!seen)
                say("patchbay-panel: the page is on the screen, %ld x %ld, after %llu ms", at.right - at.left, at.bottom - at.top, static_cast<unsigned long long>(GetTickCount64() - opened));
            seen = true;
            drawn = look;
            was = at;
        }
        Sleep(8);
    }
    window.hide();
    if (why != nullptr) {
        say("patchbay-panel: the page in the pause menu: %s; it comes up when the menu is closed", why);
        g_host.emit_event("patchbay.page", "\"open\"", VISE_EVENT_EMIT_DEFERRED);
    } else {
        say("patchbay-panel: the page in the pause menu: %s", left);
    }
    // What closed it has to be let go before the menu hears anything again.
    int was_open = kOpen;
    if (g_stage.compare_exchange_strong(was_open, kLeft)) {
        const uint64_t from = GetTickCount64();
        uint64_t held = from;
        for (uint64_t now = from; now < held + 220 && now < from + 3000 && g_stage.load() == kLeft; now = GetTickCount64()) {
            const keys::Input in = held_now(game, was, ps);
            if (in.pad != 0 || std::find(in.keys.begin(), in.keys.end(), true) != in.keys.end())
                held = now;
            Sleep(8);
        }
    }
    (void)g_host.set_pause_page_active(entry, false);
    const std::lock_guard<std::mutex> hold(g_page_lock);
    g_page.close();
    g_stage.store(kShut);
}

// Opens the page over the pause menu. Everything on the way that may fail ends in false, and then the mod's own page has to do.
bool open_page()
{
    {
        const std::lock_guard<std::mutex> hold(g_page_lock);
        if (!g_listed)
            return false;
        g_page.open();
    }
    const HWND game = game_window();
    if (game == nullptr) {
        say("patchbay-panel: the page in the pause menu: the game's window was not found");
        return false;
    }
    if (const auto st = g_host.set_pause_page_active(g_entry, true); st != VISE_OK) {
        say("patchbay-panel: the pause menu does not hand over its presses (%d)", static_cast<int>(st));
        return false;
    }
    g_accepted_at.store(0);
    g_stage.store(kOpen);
    try {
        g_page_thread = std::thread(&run_page, game, g_entry, g_pad_kind != 0);
    } catch (...) {
        g_stage.store(kShut);
        (void)g_host.set_pause_page_active(g_entry, false);
        return false;
    }
    return true;
}

int32_t VISE_CALL on_picked(void *, vise_handle_t)
{
    if (g_stage.load() != kShut)
        return 1;
    if (g_page_thread.joinable())
        g_page_thread.join(); // it is at its end
    if (!open_page())
        g_host.emit_event("patchbay.page", "\"open\"", VISE_EVENT_EMIT_DEFERRED);
    return 1;
}

// While the page is there the pause menu gets none of the presses.
int32_t VISE_CALL on_menu_press(void *, vise_handle_t, const vise_pause_command_v1 *command)
{
    if (g_stage.load() == kShut)
        return 0;
    if (command != nullptr && command->kind == VISE_PAUSE_CMD_ACCEPT)
        g_accepted_at.store(GetTickCount64());
    return 1;
}

void VISE_CALL on_list(void *, vise_str_view_t, vise_str_view_t payload)
{
    std::string_view text(payload.data == nullptr ? "" : payload.data, payload.data == nullptr ? 0 : payload.len);
    if (text.size() >= 2 && text.front() == '"' && text.back() == '"')
        text = text.substr(1, text.size() - 2);
    if (g_stage.load() != kShut)
        return; // what is on the page is newer
    const std::lock_guard<std::mutex> hold(g_page_lock);
    g_listed = !text.empty() && g_page.load(text);
    if (!g_listed)
        say("patchbay-panel: the list of keys makes no sense, so there is no page over the pause menu");
}

void VISE_CALL on_sounds(void *, vise_str_view_t, vise_str_view_t payload)
{
    std::string_view text(payload.data == nullptr ? "" : payload.data, payload.data == nullptr ? 0 : payload.len);
    if (text.size() >= 2 && text.front() == '"' && text.back() == '"')
        text = text.substr(1, text.size() - 2);
    if (g_stage.load() != kShut)
        return;
    const std::lock_guard<std::mutex> hold(g_page_lock);
    if (!g_page.load_sounds(text)) {
        (void)g_page.load_sounds("");
        say("patchbay-panel: the list of volumes makes no sense, so there are none on the page");
    }
}

// Whether Patchbay's line can go into the menu without breaking Vice Patch's.
enum Near { kAlone, kWait, kFits, kClash };
Near g_near = kAlone;
vise_handle_t g_link_hook{};
uint64_t g_near_from = 0;
bool g_wanted = false; // the mod wants its line
uint32_t g_made_said = 0;

// Whether the function starts with a jump that ends up in this DLL.
bool leads_into(uint64_t function, HMODULE dll) noexcept
{
    uint8_t head[14]{};
    if (!peek(function, head, sizeof(head)) || head[0] != 0xE9)
        return false;
    int32_t far_off = 0;
    std::memcpy(&far_off, head + 1, 4);
    uint64_t to = function + 5 + static_cast<uint64_t>(static_cast<int64_t>(far_off));
    if (peek(to, head, sizeof(head)) && head[0] == 0xFF && head[1] == 0x25 && head[2] == 0 && head[3] == 0 && head[4] == 0 && head[5] == 0)
        std::memcpy(&to, head + 6, 8);
    HMODULE owner = nullptr;
    return GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCWSTR>(to), &owner) != 0 && owner == dll;
}

Near beside_vice_patch()
{
    if (g_near == kFits || g_near == kClash)
        return g_near;
    const HMODULE dll = GetModuleHandleW(L"VicePatch.dll");
    if (dll == nullptr)
        return kAlone;
    const uint64_t now = GetTickCount64(), at = reinterpret_cast<uint64_t>(dll);
    if (g_near_from == 0)
        g_near_from = now;
    const bool late = now - g_near_from > 30000;
    // It looks at the two functions once, right before it goes in front of a third one, and draws its rows over the menu if they are not as they were.
    if (g_image != 0 && !leads_into(g_image + neighbour::kRouteAt, dll) && !late)
        return kWait;
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 nt{};
    uint8_t code[sizeof(neighbour::kCopyCode)]{};
    vise_status_t st = VISE_ERR_NOT_SUPPORTED;
    if (g_image != 0 && neighbour::kLinkAt < g_image_size && peek(g_image + neighbour::kCopyAt, code, sizeof(code)) && std::memcmp(code, neighbour::kCopyCode, sizeof(code)) == 0 &&
        peek(at, &dos, sizeof(dos)) && peek(at + static_cast<uint32_t>(dos.e_lfanew), &nt, sizeof(nt))) {
        neighbour::g_copy = reinterpret_cast<neighbour::CopyRow>(g_image + neighbour::kCopyAt);
        vise_hook_desc_v1 desc{};
        desc.size = sizeof(desc);
        desc.target_rva = neighbour::kLinkAt;
        desc.detour = reinterpret_cast<void *>(&neighbour::link_row);
        desc.original = reinterpret_cast<void **>(&neighbour::g_link);
        desc.expected = neighbour::kLinkCode;
        desc.expected_len = sizeof(neighbour::kLinkCode);
        st = g_host.register_hook(&desc, &g_link_hook);
        if (st == VISE_ERR_UNAVAILABLE && !late)
            return kWait; // it could not be written just now
    }
    if (st != VISE_OK)
        return g_near = kClash;
    neighbour::g_from = at;
    neighbour::g_to = at + nt.OptionalHeader.SizeOfImage;
    return g_near = kFits;
}

// Puts the line into the menu, as soon as that does no harm.
void line_up()
{
    if (!g_wanted || vise_handle_valid(g_entry))
        return;
    const Near how = g_host.has_pause_menu() ? beside_vice_patch() : kAlone;
    if (how == kWait)
        return;
    g_wanted = false;
    if (how == kClash) {
        say("patchbay-panel: no line for Patchbay in the pause menu, as it would break those of Vice Patch. Keys and buttons can be changed in the app, SETTINGS, Controls");
        return;
    }
    vise_pause_entry_desc_v1 desc{};
    desc.size = sizeof(desc);
    desc.flags = VISE_PAUSE_ENTRY_FLAG_TOP_LEVEL;
    desc.label = vise::view("Patchbay");
    desc.on_select = &on_picked;
    desc.on_command = &on_menu_press;
    const auto st = g_host.has_pause_menu() ? g_host.register_pause_entry(&desc, &g_entry) : VISE_ERR_NOT_SUPPORTED;
    if (st != VISE_OK)
        g_entry = {};
    neighbour::g_line = st == VISE_OK;
    if (st == VISE_OK)
        say("patchbay-panel: Patchbay is in the pause menu, for keys and buttons%s", how == kFits ? ", next to the lines of Vice Patch" : "");
    else
        say("patchbay-panel: the pause menu does not take a line for Patchbay (%d). Keys and buttons can be changed in the app, SETTINGS, Controls", static_cast<int>(st));
}

void leave_menu() noexcept
{
    g_wanted = false;
    neighbour::g_line = false;
    g_stage.store(kShut);
    if (g_page_thread.joinable())
        g_page_thread.join();
    g_player.stop();
    if (vise_handle_valid(g_entry))
        (void)g_host.unregister_pause_entry(g_entry);
    g_entry = {};
}

void VISE_CALL on_menu(void *, vise_str_view_t, vise_str_view_t payload)
{
    if (payload.data == nullptr || std::string_view(payload.data, payload.len) != "\"on\"")
        return leave_menu();
    g_wanted = true;
    line_up();
}

void VISE_CALL on_tick(void *, double)
{
    ++g_ticks;
    line_up();
    if (const uint32_t made = neighbour::g_made.load(); made != g_made_said) {
        if (g_made_said == 0)
            say("patchbay-panel: Vice Patch's lines and Patchbay's were put into the pause menu side by side");
        g_made_said = made;
    }
    pads();
    take_over();
    for (size_t i = 0; i < g_queue.size() && i < 30; ++i)
        say("%s", g_queue[i].c_str());
    g_queue.erase(g_queue.begin(), g_queue.begin() + static_cast<std::ptrdiff_t>(std::min<size_t>(g_queue.size(), 30)));
    keep_off();
    watch_safe();
    if (g_waiting) {
        see_after();
    } else if (g_listen_until != 0) {
        int there = 0;
        for (int i = 0; i < g_devices; ++i)
            there += g_device[i].state.load();
        if ((there == g_devices && there > 0) || GetTickCount64() >= g_listen_until)
            sort_out();
    }
}

void stop() noexcept
{
    leave_menu();
    if (vise_handle_valid(g_menu_order))
        g_host.unsubscribe_event(g_menu_order);
    if (vise_handle_valid(g_list_order))
        g_host.unsubscribe_event(g_list_order);
    if (vise_handle_valid(g_sounds_order))
        g_host.unsubscribe_event(g_sounds_order);
    g_menu_order = g_list_order = g_sounds_order = {};
    if (vise_handle_valid(g_link_hook))
        g_host.unregister_hook(g_link_hook);
    g_link_hook = {};
    g_near = kAlone;
    g_near_from = 0;
    g_ps.stop();
    // Controllers are looked for anew the next time, and the mod is told again.
    g_get_pad = nullptr;
    g_is_real = nullptr;
    g_pad_said.clear();
    g_pad_count = g_pad_kind = 0;
    for (int i = 0; i < 4; ++i) {
        g_pad_on[i] = g_pad_heard[i] = false;
        g_pad_again[i] = 0;
    }
    for (auto &was : g_pad_was)
        was = 0;
    for (auto &said : g_ps_said)
        said = false;
    for (auto &order : g_order) {
        if (vise_handle_valid(order))
            g_host.unsubscribe_event(order);
        order = {};
    }
    if (vise_handle_valid(g_hook))
        g_host.unregister_hook(g_hook);
    if (g_look.joinable())
        g_look.join();
    for (auto &hook : g_raiser_hook) {
        if (vise_handle_valid(hook))
            g_host.unregister_hook(hook);
        hook = {};
    }
    if (vise_handle_valid(g_alarm_hook))
        g_host.unregister_hook(g_alarm_hook);
    g_alarm_hook = {};
    if (vise_handle_valid(g_tick))
        g_host.unregister_tick(g_tick);
    g_hook = {};
    g_tick = {};
    g_ready = false;
    let_go();
    g_safe = {};
    forget();
}

} // namespace

// Called before each run of the function, on whatever thread the game is on. Only what goes to a device that is waited for is kept. The number is looked
// for in all values: it is the fifth, but versions 1.1 and 1.2 took it for the sixth and saw nothing.
uint32_t patchbay_note(uint32_t which, const uint64_t *regs, const uint64_t *stack) noexcept
{
    if (which != 0) {
        const uint64_t shop = g_silent_shop.load(std::memory_order_relaxed);
        if (shop == 0)
            return 0;
        Raiser &r = g_raiser[which - 1];
        std::memcpy(r.with, regs, sizeof(r.with));
        r.last = GetTickCount64();
        // The shop, the part of it, or its number, as one of the first three values.
        bool ours = false;
        for (int i = 0; i < 3 && !ours; ++i)
            ours = regs[i] == shop || regs[i] == shop + kPart || regs[i] == g_silent.load(std::memory_order_relaxed);
        if (!ours)
            return 0;
        ++r.calls;
        if (!r.sure || r.end - r.begin > kShort)
            return 0;
        ++r.skipped;
        return 1;
    }
    if (static_cast<uint32_t>(regs[1]) == kSafeKind) {
        if (const int n = g_sent_count.fetch_add(1); n >= 0 && n < kSent) {
            g_sent[n].shop = regs[0];
            g_sent[n].index = static_cast<uint32_t>(regs[2]);
            g_sent[n].number.store(static_cast<uint32_t>(stack[0]));
        }
    }
    for (Device &d : g_device) {
        const uint32_t number = d.number.load();
        if (number == 0 || d.state.load() != 0)
            continue;
        bool here = false;
        for (int i = 1; i < 8 && !here; ++i)
            here = static_cast<uint32_t>(i < 4 ? regs[i] : stack[i - 4]) == number;
        if (!here)
            continue;
        d.shop = regs[0];
        d.state.store(1);
        return 0;
    }
    return 0;
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1 *host, vise_plugin_info_v1 *info)
{
    const vise::Host api(host);
    if (const auto st = api.check(); st != VISE_OK)
        return st;
    if (const auto st = vise::fill_info(info, "patchbay-panel", "2.15.0", "Patchbay"); st != VISE_OK)
        return st;
    g_host = api;
    vise_target_image_info_v1 image{};
    image.size = sizeof(image);
    bool known = api.has_hooks() && api.target_image(&image) == VISE_OK && image.coff_timestamp == 0x6AF783D4u && image.image_size == kImage;
    if (image.base_address != 0) {
        g_image = image.base_address;
        g_image_size = image.image_size;
    }
    if (known) {
        g_base = image.base_address;
        uint8_t code[0xC0]{};
        bool carries = false;
        if (peek(image.base_address + kHandler, code, sizeof(code)))
            for (size_t i = 0; i + 8 <= sizeof(code) && !carries; ++i)
                carries = std::memcmp(code + i, &kHash, 8) == 0;
        known = carries;
    }
    if (!known) {
        api.log(VISE_LOG_INFO, "patchbay-panel: this is not the game build 1.0.2.1, so it touches no shop");
    } else {
        vise_hook_desc_v1 desc{};
        desc.size = sizeof(desc);
        desc.target_rva = kTarget;
        desc.detour = g_ways[0];
        desc.original = &g_way[0];
        g_ready = api.register_hook(&desc, &g_hook) == VISE_OK;
        // The second one is not needed for the rest.
        uint8_t code[0xC0]{};
        bool there = false;
        if (peek(image.base_address + kAlarmCall, code, sizeof(code)))
            for (size_t i = 0; i + 8 <= sizeof(code) && !there; ++i)
                there = std::memcmp(code + i, &kAlarmHash, 8) == 0;
        if (there && g_ready)
            there = api.register_hook(kAlarmCall, &on_alarm_call, &g_alarm_call, &g_alarm_hook) == VISE_OK;
        if (g_ready && g_look_state.load() == 0) {
            g_look_state = 1;
            g_look = std::thread(&look_through);
        }
        if (!there)
            api.log(VISE_LOG_WARN, "patchbay-panel: the alarm call is not where it should be, so it is not swallowed");
        api.log(VISE_LOG_INFO, g_ready ? "patchbay-panel: 2.15 ready" : "patchbay-panel: 2.15 cannot sit in front of the game's function");
    }
    const struct {
        const char *name;
        vise_event_fn fn;
    } orders[8] = {{"patchbay.alarm.shop", &on_shop}, {"patchbay.alarm.device", &on_device}, {"patchbay.alarm.listen", &on_listen},
                   {"patchbay.alarm.off", &on_off}, {"patchbay.alarm.where", &on_where}, {"patchbay.alarm.stop", &on_stop},
                   {"patchbay.alarm.release", &on_release}, {"patchbay.alarm.safe", &on_safe}};
    for (int i = 0; i < 8; ++i)
        if (const auto st = api.subscribe_event(orders[i].name, orders[i].fn, nullptr, &g_order[i]); st != VISE_OK) {
            stop();
            return st;
        }
    if (const auto st = api.register_tick(&on_tick, nullptr, &g_tick); st != VISE_OK) {
        stop();
        return st;
    }
    // Not needed for the rest.
    if (api.subscribe_event("patchbay.menu", &on_menu, nullptr, &g_menu_order) != VISE_OK)
        g_menu_order = {};
    if (api.subscribe_event("patchbay.list", &on_list, nullptr, &g_list_order) != VISE_OK)
        g_list_order = {};
    if (api.subscribe_event("patchbay.sounds", &on_sounds, nullptr, &g_sounds_order) != VISE_OK)
        g_sounds_order = {};
    // The test does without, as it must not depend on what is plugged into the PC.
    g_test = GetEnvironmentVariableW(L"PATCHBAY_NO_PS", nullptr, 0) != 0;
    if (!g_test)
        g_ps.start();
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *) { stop(); }
