// A pretend Vice Patch for the test: it adds two copies of the Settings row the way the real one does, from a DLL of its own.
#include <cstdint>
#include <cstring>
#define API extern "C" __declspec(dllexport)
static void *get(void *n, int o) { void *v; std::memcpy(&v, static_cast<char *>(n) + o, 8); return v; }
API int __cdecl vp_route(void *, void *) { return 0; } // what it puts in front of the game's function for presses
API void __cdecl vp_add(void *list, void *(*copy)(void *), void (*link)(void *, void *))
{
    int n = 0; void *all[16]{}; for (void *c = get(list, 0x48); c != nullptr && n < 16; c = get(c, 0x30)) all[n++] = c;
    void *previous = all[n - 2];
    for (int i = 0; i < 2; ++i) {
        void *mine = copy(all[5]); char *name = static_cast<char *>(get(get(mine, 0x48), 0x50)); const size_t size = std::strlen(name) + 1; name[size - 3] = '~'; name[size - 2] = "VP"[i];
        link(mine, previous); previous = mine;
    }
}
