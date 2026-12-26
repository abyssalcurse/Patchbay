// Plays one of the mod's own sounds while the game is paused, for the volumes on the page in the pause menu. Original code.
//
// No script runs then that could ask VISE for it, so Windows plays it: from memory, made louder or quieter by the same measure as VISE does.
#pragma once

#include <windows.h>

#include <mmsystem.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace sample {

// Makes a WAV file with 16 bits a sample so loud, in hundredths. False if it is none.
inline bool louder(std::vector<char> &wav, int percent)
{
    if (wav.size() < 44 || std::memcmp(wav.data(), "RIFF", 4) != 0 || std::memcmp(wav.data() + 8, "WAVE", 4) != 0)
        return false;
    bool plain = false;
    for (size_t at = 12; at + 8 <= wav.size();) {
        uint32_t size = 0;
        std::memcpy(&size, wav.data() + at + 4, 4);
        const char *name = wav.data() + at;
        const size_t from = at + 8, room = wav.size() - from;
        if (size > room)
            return false;
        if (std::memcmp(name, "fmt ", 4) == 0 && size >= 16) {
            uint16_t kind = 0, bits = 0;
            std::memcpy(&kind, wav.data() + from, 2);
            std::memcpy(&bits, wav.data() + from + 14, 2);
            plain = kind == 1 && bits == 16;
        } else if (std::memcmp(name, "data", 4) == 0) {
            for (size_t i = from; plain && i + 2 <= from + size; i += 2) {
                int16_t v = 0;
                std::memcpy(&v, wav.data() + i, 2);
                v = static_cast<int16_t>(std::clamp(static_cast<int>(std::lround(v * (percent / 100.0))), -32768, 32767));
                std::memcpy(wav.data() + i, &v, 2);
            }
            return plain;
        }
        at = from + size + (size & 1);
    }
    return false;
}

// Letters, digits and _ only: the name comes from the mod, and the file from its folder.
inline bool proper(const std::string &name)
{
    return !name.empty() && name.size() <= 40 && std::all_of(name.begin(), name.end(), [](char c) { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'; });
}

inline std::vector<char> read(const std::wstring &file)
{
    std::vector<char> out;
    const HANDLE h = CreateFileW(file.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE)
        return out;
    LARGE_INTEGER size{};
    if (GetFileSizeEx(h, &size) && size.QuadPart > 0 && size.QuadPart < 4 * 1024 * 1024) {
        out.resize(static_cast<size_t>(size.QuadPart));
        DWORD got = 0;
        if (!ReadFile(h, out.data(), static_cast<DWORD>(out.size()), &got, nullptr) || got != out.size())
            out.clear();
    }
    CloseHandle(h);
    return out;
}

class Player {
public:
    // From scripts\patchbay_sounds next to the folder the plugin is in. A new one takes the place of the last. Says why not, or nothing.
    const char *play(HMODULE plugin, const std::string &name, int percent, bool mute)
    {
        stop();
        if (percent <= 0)
            return nullptr;
        if (!proper(name))
            return "an odd name";
        wchar_t path[1024]{};
        const DWORD n = GetModuleFileNameW(plugin, path, 1024);
        if (n == 0 || n >= 1024)
            return "the plugin's folder is not known";
        std::wstring dir(path, n);
        for (int i = 0; i < 2; ++i)
            dir.resize(std::min(dir.find_last_of(L"\\/"), dir.size()));
        sound_ = read(dir + L"\\scripts\\patchbay_sounds\\" + std::wstring(name.begin(), name.end()) + L".wav");
        if (sound_.empty())
            return "the file is not there";
        if (!louder(sound_, mute ? 0 : percent))
            return "it is no plain WAV file";
        if (play_ == nullptr) { // Windows' own one, whatever else goes by that name in the game's folder
            wchar_t system[MAX_PATH]{};
            if (const UINT m = GetSystemDirectoryW(system, MAX_PATH); m != 0 && m < MAX_PATH)
                if (const HMODULE lib = LoadLibraryW((std::wstring(system) + L"\\winmm.dll").c_str()))
                    play_ = reinterpret_cast<Play>(reinterpret_cast<void *>(GetProcAddress(lib, "PlaySoundW")));
        }
        if (play_ == nullptr)
            return "Windows has nothing to play it with";
        plays_ = play_(reinterpret_cast<const wchar_t *>(sound_.data()), nullptr, SND_MEMORY | SND_ASYNC | SND_NODEFAULT) != FALSE;
        return plays_ ? nullptr : "Windows does not play it";
    }

    // Has to be called before the plugin goes. Not by a destructor: that would run while Windows unloads things, where nobody may wait for a sound.
    void stop() noexcept
    {
        if (plays_ && play_ != nullptr)
            play_(nullptr, nullptr, 0);
        plays_ = false;
    }

private:
    using Play = BOOL(WINAPI *)(const wchar_t *, HMODULE, DWORD);
    Play play_ = nullptr;
    bool plays_ = false;
    std::vector<char> sound_;
};

} // namespace sample
