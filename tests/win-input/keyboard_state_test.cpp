#include "../../windows/src/KeyboardState.hpp"
#include <cassert>
#include <iostream>
using Model = wininput::KeyboardState<int>;
struct Test {
    Model m; int presses = 0;
    void e(bool raw, bool down, unsigned tick, double received, uintptr_t device = 1) {
        bool was = m.active(1);
        m.event(1, raw, device, down, 30, 65, tick, received);
        if (m.active(1) && !was) ++presses;
    }
};
int main() {
    { // Colemak: physical E resolves to VK F, physical F to VK T.
      auto scanToKey = [](unsigned scan) { return scan == 0x12 ? 1 : scan == 0x21 ? 2 : 0; };
      auto layoutVk = [](unsigned scan) -> unsigned { return scan == 0x12 ? 70 : scan == 0x21 ? 84 : 0; };
      const unsigned eVk = wininput::asyncVirtualKey(1, 69, scanToKey, layoutVk);
      const unsigned fVk = wininput::asyncVirtualKey(2, 70, scanToKey, layoutVk);
      assert(eVk == 70 && fVk == 84);
      assert(wininput::asyncVirtualKey(1, 69, scanToKey, [](unsigned) { return 0u; }) == 69);
      assert(wininput::asyncVirtualKey(3, 112, scanToKey, layoutVk) == 112);
      Model m;
      m.event(1, true, 1, true, 0x12, 69, 100, 1);
      m.event(1, false, 0, true, 0x12, 69, 100, 1.01);
      m.poll(1, eVk == 70, 1.3);
      m.poll(2, fVk == 70, 1.3);
      assert(m.active(1) && !m.active(2)); // no phantom F or premature E release
      m.event(1, true, 1, false, 0x12, 69, 110, 1.31);
      m.event(1, false, 0, false, 0x12, 69, 110, 1.32);
      assert(!m.active(1));
    }
    { Test t;
      t.e(false,true,100,1); t.e(false,false,110,1.01);
      t.e(true,true,100,1.1); t.e(true,false,110,1.11);
      assert(t.presses == 1 && !t.m.active(1)); }
    { Test t;
      t.e(true,true,100,1); t.e(false,true,100,1.01);
      t.e(false,false,110,1.02); t.e(true,true,100,1.03);
      assert(t.presses == 1 && t.m.active(1));
      t.e(true,false,110,1.04); assert(!t.m.active(1)); }
    for (bool raw : {false,true}) {
      Test t; t.e(raw,true,100,1); t.e(raw,false,101,1.001);
      t.e(raw,true,102,1.002); t.e(raw,false,103,1.003);
      assert(t.presses == 2 && !t.m.active(1));
    }
    { Test t; t.e(true,true,100,1,1); t.e(true,true,100,1,2);
      t.m.removeDevice(1,1.01); assert(t.m.active(1));
      t.m.removeDevice(2,1.02); assert(!t.m.active(1));
      t.m.poll(1,true,1.03); assert(!t.m.active(1));
      t.e(false,true,100,1.04); assert(t.presses == 1); }
    { Test t; t.e(true,true,100,1); t.e(true,false,110,1.01);
      t.m.poll(1,true,1.02); assert(!t.m.active(1));
      t.m.poll(1,true,1.2); assert(t.m.active(1));
      t.m.poll(1,false,1.3); assert(!t.m.active(1)); }
    { Test t; t.e(false,true,100,1); t.e(true,true,100,1.05);
      t.e(false,false,110,1.06); assert(t.m.active(1) && t.presses == 1);
      t.e(true,false,110,1.07); assert(!t.m.active(1));
      t.m.reset(); assert(!t.m.active(1)); }
    { Test t;
      t.e(true,true,100,1); t.e(true,false,101,1.001);
      t.e(true,true,104,1.004); t.e(true,false,105,1.005);
      t.e(false,true,100,1.04); t.e(false,false,101,1.041);
      t.e(false,true,104,1.044); t.e(false,false,105,1.045);
      assert(t.presses == 2 && !t.m.active(1)); }
    assert(!wininput::validPacket(0xff,65));
    assert(!wininput::validPacket(30,0xff));
    assert(!wininput::validPacket(30,0x100));
    assert(wininput::validPacket(30,65));
    assert(wininput::normalizeScan(0x11d,true,false) == 0xe01d);
    assert(wininput::normalizeScan(0x45,true,true) == 0xe145);
    std::cout << "win-input lifecycle tests passed\n";
}
