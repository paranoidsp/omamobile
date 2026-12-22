#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of libexec/charge-heat (galadriel, 2026-12-22). Expected to FAIL at a70e8215."""
import importlib.machinery, importlib.util, os, random, sys, unittest
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('charge_heat_test', HERE + '/charge-heat.py')
t = importlib.util.module_from_spec(importlib.util.spec_from_loader('charge_heat_test', loader))
loader.exec_module(t)


class Review(unittest.TestCase):
    begin, restart, event, go = t.Sim.begin, t.Sim.restart, t.Sim.event, t.Sim.go

    def test_one_warm_reading_during_the_rest(self):
        """43 to 45 C once during the 30 min rest clears failed_at; the next bad reading then raises TypeError."""
        self.begin(temp=44.0); self.go(60)
        self.p.broken = True; self.go(120)
        self.assertEqual(self.g.mode, 'rest')
        self.p.broken = False; self.g.step()
        self.p.broken = True; self.g.step()
        self.assertFalse(self.p.input)

    def test_on_refused_after_a_hot_phase(self):
        """The input is still off, so online reads 0; the next look takes that for "no cable" and lets the phone sleep."""
        self.begin(); self.go(60)
        self.p.temp = 46.0; self.go(60)
        self.assertFalse(self.p.input)
        self.p.temp, self.p.refuse = 40.0, True
        self.g.step(); self.g.step()
        self.assertTrue(self.p.alarm or self.p.awake, 'input off, no alarm, and the phone may sleep')

    def test_any_order_of_readings(self):
        """No order of good, bad, warm, hot, cold readings, plugs and refusals ends the program or leaves the input off."""
        for seed in range(300):
            r = random.Random(seed)
            self.begin(temp=r.choice([20.0, 44.0]))
            for _ in range(60):
                what = r.randrange(8)
                if what < 3: self.p.temp = r.choice([-5.0, 1.0, 20.0, 41.5, 42.5, 43.5, 44.5, 46.0])
                elif what == 3: self.p.broken = not self.p.broken
                elif what == 4: self.p.cable = not self.p.cable; self.event()
                elif what == 5: self.p.refuse = not self.p.refuse
                elif what == 6: self.restart()
                try: self.go(r.choice([3, 10, 40, 400]))
                except TypeError as e: self.fail('seed %d: %s' % (seed, e))
            self.p.refuse, self.p.broken, self.p.temp = False, r.random() < .5, 20.0
            self.go(ch_rest + 120) if self.due is not None else self.event()
            self.assertTrue(self.p.input, 'seed %d: off in mode %s' % (seed, self.g.mode))


ch_rest = t.ch.REST
if __name__ == '__main__':
    unittest.main()
