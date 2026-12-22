#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of libexec/charge-limit (galadriel, 2026-12-22): ways to have the charger's input off with nobody sure to switch it
on. All three failed at 99f90d9f. The simulated phone is the one of charge-limit.py."""
import importlib.machinery, importlib.util, os, sys, unittest
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('charge_limit_test', HERE + '/charge-limit.py')
t = importlib.util.module_from_spec(importlib.util.spec_from_loader('charge_limit_test', loader))
loader.exec_module(t)


class Review(unittest.TestCase):
    begin, run_for, rule = t.Sim.begin, t.Sim.run_for, t.Sim.rule

    def test_on_refused_at_the_end_of_a_hold(self):
        """The input is still off: the watchdog and the 90 min alarm (guard) must stay until it is on."""
        self.begin(level=85)
        self.run_for(60)
        self.assertFalse(self.p.input)
        self.p.refuse_on = self.p.dead_gauge = True
        self.l.step()
        self.assertFalse(self.p.input)
        self.assertTrue(self.p.guarded or self.p.awake, 'input off, no watchdog, no alarm, and the phone may sleep')

    def test_off_reports_an_error_but_happened(self):
        """A bus timeout after the write went through: the input is off, the program believes it is on."""
        self.begin(level=85)
        real = self.p.set_input
        def set_input(on):
            real(on)
            return on
        self.p.set_input = set_input
        self.run_for_free(60)
        self.p.set_input = real                   # only that one write went wrong
        self.run_for_free(3600)
        self.assertTrue(self.p.input or self.p.guarded, 'off for an hour, state %s, next look in %s' % (self.p.shown[-1]['state'], self.wait))

    def test_guard_before_the_input_goes_off(self):
        """A hang between the write and the end of the step (the inhibitor is waited for there) must be covered."""
        self.begin(level=85)
        real, seen = self.p.set_input, []
        def set_input(on):
            if not on: seen.append(self.p.guarded)
            return real(on)
        self.p.set_input = set_input
        self.run_for_free(60)
        self.assertEqual(seen, [True])

    def run_for_free(self, seconds):
        rule, self.rule = self.rule, lambda: None
        try: self.run_for(seconds)
        finally: self.rule = rule


if __name__ == '__main__':
    unittest.main()
