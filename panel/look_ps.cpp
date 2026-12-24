// Shows for some seconds what the PlayStation controllers on this PC send. Only listens.  look_ps.exe [seconds]
#include "ps_pads.hpp"
#include <cstdio>
#include <cstdlib>
int main(int argc, char **argv)
{
    ps::Reader reader; reader.start();
    const int seconds = argc > 1 ? std::atoi(argv[1]) : 5; ps::Reader::Slot s[ps::Reader::kMost]; uint32_t seen = 0; uint16_t buttons = 0; int last_lx = 0;
    for (int t = 0; t < seconds * 20; ++t) {
        Sleep(50); reader.read(s);
        for (int i = 0; i < ps::Reader::kMost; ++i) {
            if (!s[i].on) continue;
            seen = s[i].reports; const ps::State &p = s[i].state;
            if (t % 20 == 19 || p.buttons != buttons || std::abs(p.lx - last_lx) > 6000)
                std::printf("%5.2f s  %d: %s, %s, report %u | buttons %04x  L2 %3u R2 %3u  left %6d %6d  right %6d %6d\n", t / 20.0, i, s[i].kind == ps::kDualSense ? "DualSense" : "DualShock 4", s[i].cable ? "cable" : "Bluetooth", s[i].reports, p.buttons, p.lt, p.rt, p.lx, p.ly, p.rx, p.ry);
            buttons = p.buttons; last_lx = p.lx;
        }
    }
    reader.stop(); std::printf(seen ? "it is heard\n" : "none is heard\n"); return seen ? 0 : 1;
}
