// A pretend SDL3.dll for the test: one controller, or none.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdint>
#include <cstdlib>
static int g_kind = -1; static const char *g_name = ""; static int g_left = 0;
extern "C" {
__declspec(dllexport) uint32_t __cdecl SDL_WasInit(uint32_t what) { return what & 0x2000; }
__declspec(dllexport) uint32_t *__cdecl SDL_GetGamepads(int *count) { *count = g_kind < 0 ? 0 : 1; ++g_left; auto *out = static_cast<uint32_t *>(std::calloc(2, 4)); if (out != nullptr) out[0] = g_kind < 0 ? 0 : 7; return out; }
__declspec(dllexport) void __cdecl SDL_free(void *p) { --g_left; std::free(p); }
__declspec(dllexport) int __cdecl SDL_GetGamepadTypeForID(uint32_t id) { return id == 7 ? g_kind : 0; }
__declspec(dllexport) const char *__cdecl SDL_GetGamepadNameForID(uint32_t id) { return id == 7 ? g_name : nullptr; }
__declspec(dllexport) void __cdecl test_sdl(int kind, const char *name) { g_kind = kind; g_name = name; }
__declspec(dllexport) int __cdecl test_left() { return g_left; }
}
