#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""Gesture model tests for omamobile-sm8150-touchpad (no hardware). Run: python3 test/touchpad.py"""
import os, unittest, importlib.machinery, importlib.util
P = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin/omamobile-sm8150-touchpad")
l = importlib.machinery.SourceFileLoader("tp", P); s = importlib.util.spec_from_loader("tp", l); tp = importlib.util.module_from_spec(s); l.exec_module(tp)
A, S = tp.EV_ABS, tp.EV_SYN

def down(p, slot, tid, x, y, t):
    for e in ((A, tp.ABS_MT_SLOT, slot), (A, tp.ABS_MT_ID, tid), (A, tp.ABS_MT_X, x), (A, tp.ABS_MT_Y, y)): p.feed(*e, t)
    p.feed(S, 0, 0, t)
def move(p, slot, x, y, t):
    p.feed(A, tp.ABS_MT_SLOT, slot, t); p.feed(A, tp.ABS_MT_X, x, t); p.feed(A, tp.ABS_MT_Y, y, t); p.feed(S, 0, 0, t)
def up(p, slot, t):
    p.feed(A, tp.ABS_MT_SLOT, slot, t); p.feed(A, tp.ABS_MT_ID, -1, t); p.feed(S, 0, 0, t)

class T(unittest.TestCase):
    def test_move(self):
        p = tp.Pad(2.0); down(p, 0, 1, 100, 100, 0); move(p, 0, 110, 95, 0.05)
        self.assertIn((tp.EV_REL, tp.REL_X, 20), p.out); self.assertIn((tp.EV_REL, tp.REL_Y, -10), p.out)
    def test_tap_click(self):
        p = tp.Pad(); down(p, 0, 1, 100, 100, 0); up(p, 0, 0.1)
        self.assertIn((tp.EV_KEY, tp.BTN_LEFT, 1), p.out); self.assertIn((tp.EV_KEY, tp.BTN_LEFT, 0), p.out)
    def test_long_press_no_click(self):
        p = tp.Pad(); down(p, 0, 1, 100, 100, 0); up(p, 0, 1.0)
        self.assertFalse([o for o in p.out if o[0] == tp.EV_KEY])
    def test_drag_no_click(self):
        p = tp.Pad(); down(p, 0, 1, 100, 100, 0); move(p, 0, 200, 100, 0.1); up(p, 0, 0.15)
        self.assertFalse([o for o in p.out if o[0] == tp.EV_KEY])
    def test_two_finger_tap_right_click(self):
        p = tp.Pad(); down(p, 0, 1, 100, 100, 0); down(p, 1, 2, 200, 100, 0.01); up(p, 1, 0.1); up(p, 0, 0.11)
        self.assertIn((tp.EV_KEY, tp.BTN_RIGHT, 1), p.out); self.assertNotIn((tp.EV_KEY, tp.BTN_LEFT, 1), p.out)
    def test_two_finger_scroll_no_pointer(self):
        p = tp.Pad(); down(p, 0, 1, 100, 100, 0); down(p, 1, 2, 200, 100, 0.01); p.out = []
        for i in range(1, 6): move(p, 0, 100, 100 + 30 * i, 0.02 * i + 0.01); move(p, 1, 200, 100 + 30 * i, 0.02 * i + 0.01)
        self.assertTrue([o for o in p.out if o[1] == tp.REL_WHEEL]); self.assertFalse([o for o in p.out if o[1] in (tp.REL_X, tp.REL_Y)])

if __name__ == "__main__":
    unittest.main()
