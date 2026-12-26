// PlayStation controllers, read straight from Windows: DualSense, DualSense Edge and DualShock 4, by cable and by Bluetooth. Original code.
//
// VISE only gets them through what the launcher or SDL makes of them, on some launchers without knowing what they are, on others not at all. What a controller
// sends goes to everybody who listens, so the game keeps its own. This only listens: nothing is ever sent to the controller, as that is how the game does
// its triggers, light and rumble.
#pragma once

#include <windows.h>

#include <cfgmgr32.h>
#include <hidsdi.h>

#include <atomic>
#include <cstdint>
#include <cwctype>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#pragma comment(lib, "hid.lib")
#pragma comment(lib, "cfgmgr32.lib")

namespace ps {

enum Kind : int { kNone = 0, kDualSense = 1, kDualShock = 2 };

// Buttons, triggers and sticks as XInput has them: Cross is A, Circle B, Square X, Triangle Y; up is above 0.
struct State {
    uint16_t buttons = 0;
    uint8_t lt = 0, rt = 0;
    int16_t lx = 0, ly = 0, rx = 0, ry = 0;
};

inline int16_t stick(uint8_t value, bool turned) noexcept
{
    const int v = (static_cast<int>(value) - 128) * 257;
    const int out = turned ? -v : v;
    return static_cast<int16_t>(out > 32767 ? 32767 : out < -32768 ? -32768 : out);
}

// One report as Windows hands it over. False if it is none with buttons in it.
inline bool parse(int kind, const uint8_t *r, size_t n, State &out) noexcept
{
    size_t sticks = 0, buttons = 0, triggers = 0;
    if (n < 10)
        return false;
    if (kind == kDualSense && r[0] == 0x31 && n >= 12) { // Bluetooth, once somebody has asked for all of it
        sticks = 2, triggers = 6, buttons = 9;
    } else if (kind == kDualSense && r[0] == 0x01 && n != 10 && n != 78) { // cable
        sticks = 1, triggers = 5, buttons = 8;
    } else if (kind == kDualShock && r[0] >= 0x11 && r[0] <= 0x19 && n >= 12) { // Bluetooth, all of it
        sticks = 3, buttons = 7, triggers = 10;
    } else if (r[0] == 0x01) { // DualShock 4 by cable, and the short one both send by Bluetooth at first
        sticks = 1, buttons = 5, triggers = 8;
    } else {
        return false;
    }
    const uint8_t a = r[buttons], b = r[buttons + 1];
    static constexpr uint16_t kHat[8] = {0x1, 0x1 | 0x8, 0x8, 0x8 | 0x2, 0x2, 0x2 | 0x4, 0x4, 0x4 | 0x1}; // clockwise from up
    uint16_t down = (a & 0x0F) < 8 ? kHat[a & 0x0F] : 0;
    const struct { uint8_t bit; uint16_t is; } face[4] = {{0x10, 0x4000}, {0x20, 0x1000}, {0x40, 0x2000}, {0x80, 0x8000}},
                                               rest[6] = {{0x01, 0x0100}, {0x02, 0x0200}, {0x10, 0x0020}, {0x20, 0x0010}, {0x40, 0x0040}, {0x80, 0x0080}};
    for (const auto &f : face)
        if (a & f.bit)
            down |= f.is;
    for (const auto &f : rest)
        if (b & f.bit)
            down |= f.is;
    out.buttons = down;
    out.lt = r[triggers];
    out.rt = r[triggers + 1];
    out.lx = stick(r[sticks], false);
    out.ly = stick(r[sticks + 1], true);
    out.rx = stick(r[sticks + 2], false);
    out.ry = stick(r[sticks + 3], true);
    return true;
}

// Which controller a path of Windows belongs to: ...hid#vid_054c&pid_0ce6... by cable, ...vid&0002054c_pid&0ce6... by Bluetooth.
inline int kind_of(std::wstring path) noexcept
{
    for (auto &c : path)
        c = static_cast<wchar_t>(std::towlower(c));
    if (path.find(L"vid_054c") == std::wstring::npos && path.find(L"vid&0002054c") == std::wstring::npos)
        return kNone;
    const auto has = [&](const wchar_t *id) { return path.find(std::wstring(L"pid_") + id) != std::wstring::npos || path.find(std::wstring(L"pid&") + id) != std::wstring::npos; };
    if (has(L"0ce6") || has(L"0df2"))
        return kDualSense;
    return has(L"05c4") || has(L"09cc") || has(L"0ba0") ? kDualShock : kNone;
}

class Reader {
public:
    static constexpr int kMost = 4;
    struct Slot {
        bool on = false, shut = false; // shut: it is there, and somebody else keeps it for himself
        int kind = kNone;
        bool cable = false;
        State state{};
        uint32_t reports = 0;
    };

    void start()
    {
        if (thread_.joinable())
            return;
        stop_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
        if (stop_ != nullptr)
            thread_ = std::thread(&Reader::run, this);
    }

    void stop() noexcept
    {
        if (stop_ != nullptr)
            SetEvent(stop_);
        if (thread_.joinable())
            thread_.join();
        if (stop_ != nullptr)
            CloseHandle(stop_);
        stop_ = nullptr;
    }

    void read(Slot (&out)[kMost])
    {
        const std::lock_guard<std::mutex> hold(lock_);
        for (int i = 0; i < kMost; ++i)
            out[i] = slots_[i];
    }

private:
    struct Device {
        std::wstring path;
        HANDLE file = INVALID_HANDLE_VALUE;
        OVERLAPPED wait{};
        std::vector<uint8_t> report;
        bool asked = false;
    };

    void close(int i)
    {
        Device &d = devices_[i];
        if (d.file != INVALID_HANDLE_VALUE) {
            if (d.asked) {
                DWORD got = 0;
                CancelIoEx(d.file, &d.wait);
                GetOverlappedResult(d.file, &d.wait, &got, TRUE); // the memory is ours again only then
            }
            CloseHandle(d.file);
        }
        if (d.wait.hEvent != nullptr)
            CloseHandle(d.wait.hEvent);
        d = Device{};
        const std::lock_guard<std::mutex> hold(lock_);
        slots_[i] = Slot{};
    }

    void open(int i, const std::wstring &path, int kind)
    {
        Device &d = devices_[i];
        d.path = path; // also when it does not work, so that it is not tried again and again
        d.file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, nullptr);
        if (d.file == INVALID_HANDLE_VALUE) {
            const std::lock_guard<std::mutex> hold(lock_);
            slots_[i] = Slot{false, true, kind, false, State{}, 0};
            return;
        }
        // The controller itself, and not another part of it.
        PHIDP_PREPARSED_DATA about = nullptr;
        HIDP_CAPS caps{};
        const bool pad = HidD_GetPreparsedData(d.file, &about) && HidP_GetCaps(about, &caps) == HIDP_STATUS_SUCCESS && caps.UsagePage == 1 && (caps.Usage == 4 || caps.Usage == 5) && caps.InputReportByteLength >= 10;
        if (about != nullptr)
            HidD_FreePreparsedData(about);
        d.wait.hEvent = pad ? CreateEventW(nullptr, TRUE, FALSE, nullptr) : nullptr;
        if (d.wait.hEvent == nullptr) {
            CloseHandle(d.file);
            d.file = INVALID_HANDLE_VALUE;
            return;
        }
        d.report.resize(caps.InputReportByteLength);
        const std::lock_guard<std::mutex> hold(lock_);
        slots_[i] = Slot{true, false, kind, path.find(L"&0002054c") == std::wstring::npos, State{}, 0};
    }

    // New ones are opened, those that are gone forgotten.
    void look()
    {
        GUID hid{};
        HidD_GetHidGuid(&hid);
        ULONG size = 0;
        std::vector<wchar_t> list;
        if (CM_Get_Device_Interface_List_SizeW(&size, &hid, nullptr, CM_GET_DEVICE_INTERFACE_LIST_PRESENT) != CR_SUCCESS || size < 2)
            return;
        list.resize(size);
        if (CM_Get_Device_Interface_ListW(&hid, nullptr, list.data(), size, CM_GET_DEVICE_INTERFACE_LIST_PRESENT) != CR_SUCCESS)
            return;
        std::vector<std::wstring> there;
        for (const wchar_t *p = list.data(); *p != 0; p += std::wcslen(p) + 1) {
            std::wstring path(p);
            for (auto &c : path)
                c = static_cast<wchar_t>(std::towlower(c));
            if (kind_of(path) != kNone)
                there.push_back(path);
        }
        const auto known = [&](const std::wstring &path) { for (const auto &d : devices_) if (d.path == path) return true; return false; };
        for (int i = 0; i < kMost; ++i) {
            bool still = false;
            for (const auto &path : there)
                still = still || devices_[i].path == path;
            if (!devices_[i].path.empty() && !still)
                close(i);
        }
        // The launcher comes first: some want a controller for themselves, and would not get it once it is open in here. It has had time enough at the second look.
        const auto ripe = [&](const std::wstring &path) { for (const auto &was : seen_) if (was == path) return true; return false; };
        std::vector<std::wstring> open_now;
        for (const auto &path : there)
            if (ripe(path))
                open_now.push_back(path);
        seen_ = there;
        for (const auto &path : open_now)
            for (int i = 0; i < kMost && !known(path); ++i)
                if (devices_[i].path.empty())
                    open(i, path, kind_of(path));
    }

    // Everything one of them has sent. False when it is gone.
    bool drain(int i)
    {
        Device &d = devices_[i];
        for (int k = 0; k < 64; ++k) {
            DWORD got = 0;
            if (!d.asked) {
                ResetEvent(d.wait.hEvent);
                if (!ReadFile(d.file, d.report.data(), static_cast<DWORD>(d.report.size()), nullptr, &d.wait) && GetLastError() != ERROR_IO_PENDING)
                    return false;
                d.asked = true;
            }
            if (!GetOverlappedResult(d.file, &d.wait, &got, FALSE)) {
                if (GetLastError() == ERROR_IO_INCOMPLETE)
                    return true;
                d.asked = false;
                return false;
            }
            d.asked = false;
            const std::lock_guard<std::mutex> hold(lock_);
            if (State s; parse(slots_[i].kind, d.report.data(), got, s)) {
                slots_[i].state = s;
                ++slots_[i].reports;
            }
        }
        return true;
    }

    void run()
    {
        ULONGLONG next = 0;
        for (;;) {
            if (GetTickCount64() >= next) {
                look();
                next = GetTickCount64() + 3000;
            }
            HANDLE all[kMost + 1] = {stop_};
            int which[kMost + 1] = {-1};
            DWORD count = 1;
            for (int i = 0; i < kMost; ++i) {
                if (devices_[i].file == INVALID_HANDLE_VALUE)
                    continue;
                if (!drain(i)) {
                    close(i);
                    continue;
                }
                which[count] = i;
                all[count++] = devices_[i].wait.hEvent;
            }
            if (WaitForMultipleObjects(count, all, FALSE, count > 1 ? 250 : 1000) == WAIT_OBJECT_0)
                break;
        }
        for (int i = 0; i < kMost; ++i)
            close(i);
    }

    HANDLE stop_ = nullptr;
    std::thread thread_;
    std::mutex lock_;
    Slot slots_[kMost]{};
    Device devices_[kMost]{};
    std::vector<std::wstring> seen_; // at the last look
};

} // namespace ps
