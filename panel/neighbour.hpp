// Room for Patchbay's line in the pause menu next to those of Vice Patch (github.com/HexAbyss/vice-patch, "Mods" and "Exit game"). Original code.
//
// Both VISE and Vice Patch add a line by copying the source of the Settings row, just before the game reads the list. Vice Patch comes first, as it sits in
// front of VISE. VISE then finds more rows than the game has and adds none, but still puts its label on the seventh: that is Vice Patch's "Mods". Vice Patch in
// turn finds one of its two rows gone and leaves both alone, so there was "Patchbay", a dead second "Settings", and neither "Mods" nor "Exit game".
//
// What is missing is one row. When Vice Patch links in its first copy, this links in another one before it, with the two functions of the game that both use
// for that. VISE gives that one Patchbay's label, and Vice Patch finds both of its own at the end, as it wants them. Nothing is done unless the list is exactly
// as the game makes it, the call comes from Vice Patch, and Patchbay has a line there. If VISE comes first some day, it has added its row by then, and nothing is done.
#pragma once

#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <intrin.h>

#include <atomic>
#include <cstdint>
#include <cstring>

namespace neighbour {

using CopyRow = void *(*)(void *);
using LinkRow = void (*)(void *, void *); // what, behind which
constexpr uint32_t kRouteAt = 0x022BEE30, kCopyAt = 0x040786E0, kLinkAt = 0x04FB59E0;
constexpr uint8_t kCopyCode[] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCF, 0xB9, 0x68, 0, 0, 0};
constexpr uint8_t kLinkCode[] = {0x56, 0x57, 0x48, 0x83, 0xEC, 0x28, 0x48, 0x39, 0xCA, 0x74, 0x38, 0x48, 0x89, 0xD6, 0x48, 0x89, 0xCF};

inline CopyRow g_copy = nullptr;
inline LinkRow g_link = nullptr;                    // the game's own, set by whoever puts link_row() in front of it
inline std::atomic<uint64_t> g_from{0}, g_to{0};    // where Vice Patch is
inline std::atomic<bool> g_line{false};             // Patchbay has a line in the menu
inline std::atomic<uint32_t> g_made{0}, g_faults{0};

template <class T> T get(const void *node, size_t offset) noexcept
{
    T v;
    std::memcpy(&v, static_cast<const uint8_t *>(node) + offset, sizeof(v));
    return v;
}

inline void *first_of(void *node) noexcept { return get<void *>(node, 0x48); }
inline void *next_of(void *node) noexcept { return get<void *>(node, 0x30); }

// The name of a row, in memory of its own. The game finds a row by its name, so no two may have the same.
inline char *name_of(void *row, uint32_t &size) noexcept
{
    int n = 0;
    for (void *c = first_of(row); c != nullptr && n < 64; c = next_of(c), ++n) {
        const char *tag = get<const char *>(c, 0);
        if (tag == nullptr || std::strcmp(tag, "Name") != 0)
            continue;
        char *text = get<char *>(c, 0x50);
        size = get<uint32_t>(c, 0x58);
        return (get<uint8_t>(c, 0x1A) & 0x20) != 0 && text != nullptr && size >= 4 && size <= 256 && get<uint32_t>(c, 0x5C) >= size && text[size - 1] == 0 ? text : nullptr;
    }
    return nullptr;
}

// A copy of the Settings row to be linked in behind it, or nothing if anything is not as it should be.
inline void *extra_row(void *settings) noexcept
{
    void *list = settings != nullptr ? get<void *>(settings, 0x28) : nullptr;
    if (list == nullptr)
        return nullptr;
    int n = 0;
    bool sixth = false;
    char letter = 0;
    char used[16]{};
    for (void *c = first_of(list); c != nullptr && n < 9; c = next_of(c), ++n) {
        sixth = sixth || (n == 5 && c == settings);
        uint32_t size = 0;
        const char *name = name_of(c, size);
        used[n] = name != nullptr && name[size - 3] == '~' ? name[size - 2] : 0;
    }
    if (n != 7 || !sixth)
        return nullptr;
    // Two other last letters than those there are, and none that Vice Patch takes.
    for (const char *l = "GDMRSTY"; *l != 0 && letter == 0; ++l)
        letter = std::memchr(used, *l, sizeof(used)) == nullptr ? *l : 0;
    uint32_t size = 0, copied = 0;
    const char *name = name_of(settings, size);
    if (letter == 0 || name == nullptr)
        return nullptr;
    void *copy = g_copy(settings);
    char *mine = copy != nullptr ? name_of(copy, copied) : nullptr;
    if (mine == nullptr || mine == name || copied != size)
        return nullptr;
    mine[size - 3] = '~';
    mine[size - 2] = letter;
    return copy;
}

inline void *extra_row_guarded(void *settings) noexcept
{
    __try {
        return extra_row(settings);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ++g_faults;
        g_to = 0; // never again
        return nullptr;
    }
}

// In front of the game's function that links a row in behind another.
__declspec(noinline) inline void link_row(void *row, void *after)
{
    const auto from = reinterpret_cast<uint64_t>(_ReturnAddress());
    if (from >= g_from.load(std::memory_order_relaxed) && from < g_to.load(std::memory_order_relaxed) && g_line.load(std::memory_order_relaxed))
        if (void *extra = extra_row_guarded(after); extra != nullptr) {
            g_link(extra, after);
            after = extra;
            ++g_made;
        }
    g_link(row, after);
}

} // namespace neighbour
