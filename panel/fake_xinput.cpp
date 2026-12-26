// Pretend controllers for the test, where the test says what is plugged in and pressed. Built once, there twice: as VISE's xinput1_4.dll, and as windows_xinput.dll in place of Windows' own.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdint>
struct State { DWORD packet; WORD buttons; BYTE lt, rt; SHORT lx, ly, rx, ry; };
static State g_state[4]{}; static bool g_there[4]{}, g_made_up[4]{}; static int g_empty = 0, g_asked = 0; static unsigned g_held_back = 0;
extern "C" {
__declspec(dllexport) DWORD WINAPI XInputGetState(DWORD i, State *out) { ++g_asked; if (i > 3) return ERROR_BAD_ARGUMENTS; if (!g_there[i]) { ++g_empty; return ERROR_DEVICE_NOT_CONNECTED; } *out = g_state[i]; return ERROR_SUCCESS; }
__declspec(dllexport) void __cdecl test_pad(int slot, int there, int buttons, int rt, int lx, int ly) { g_there[slot] = there != 0; g_state[slot] = {1, static_cast<WORD>(buttons), 0, static_cast<BYTE>(rt), static_cast<SHORT>(lx), static_cast<SHORT>(ly), 0, 0}; }
__declspec(dllexport) int __cdecl vise_xinput_has_physical_pad(unsigned i) { return i < 4 && g_there[i] && !g_made_up[i] ? 1 : 0; }
__declspec(dllexport) void __cdecl test_made_up(int slot, int made_up) { g_made_up[slot] = made_up != 0; }
__declspec(dllexport) int __cdecl test_empty_asked() { return g_empty; }
__declspec(dllexport) int __cdecl test_asked() { return g_asked; }
__declspec(dllexport) unsigned __cdecl vise_xinput_get_suppress_mask() { return g_held_back; }
__declspec(dllexport) void __cdecl test_held_back(unsigned mask) { g_held_back = mask; }
}
