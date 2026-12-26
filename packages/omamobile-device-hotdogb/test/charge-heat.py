#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""libexec/charge-heat: the decisions against a simulated battery, charger and sensor, then the program itself against a
fake sysfs, killed. Checked at every step: a hot or freezing battery is never charged once seen, and a phone without a
usable sensor charges, at 500 mA at most."""
import fcntl, importlib.machinery, importlib.util, json, os, random, shutil, signal, subprocess, sys, tempfile, time, unittest

PROG = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/libexec/charge-heat'
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader('charge_heat', PROG)
ch = importlib.util.module_from_spec(importlib.util.spec_from_loader('charge_heat', loader))
loader.exec_module(ch)
ch.log = lambda text: None


class Phone:
    """The driver sets its own 1.5 A 1.5 s after the cable goes in."""

    def __init__(self, temp=30.0, level=50, cable=True, saved=None):
        self.t, self.temp, self.lvl, self.cable = 1000.0, temp, level, cable
        self.input, self.current, self.driver_at = True, 1_500_000, None
        self.broken = self.limit = self.refuse = self.refuse_current = False
        self.frozen, self.brd = None, 37.0
        self.awake = self.watched = self.alarm = False
        self.notices, self.shown, self.saved = [], [], saved or {}
        self.see = True
        self.n = 0

    def now(self): return self.t
    def level(self): return self.lvl
    def online(self): return self.cable and self.input
    def limit_holds(self): return self.limit
    def temperature(self):
        self.n += 1
        if self.broken: return 'broken', None
        if self.frozen is not None: return self.frozen, self.frozen
        return (self.temp, self.n), self.temp          # raw moves a little each time
    def set_input(self, on):
        if self.refuse: return False
        self.input = on and not self.limit
        return True
    def board(self): return self.brd
    def set_current(self, ua):
        if self.refuse_current: return False
        self.current = ua
        return True
    def restore_current(self): return self.online() and self.set_current(1_500_000)
    def stay_awake(self, want): self.awake = want
    def guard(self, watch, alarm): self.watched, self.alarm = watch, alarm
    def notice(self, text):
        if self.see: self.notices.append(text)
        return self.see
    def publish(self, state): self.shown.append(state)
    def save(self, data): self.saved = json.loads(json.dumps(data))
    def restore(self): return self.saved

    def plug(self): self.cable, self.driver_at = True, self.t + 1.5
    def run(self, s):
        self.t += s
        if self.driver_at is not None and self.t >= self.driver_at:
            self.current, self.driver_at = 1_500_000, None


class Sim(unittest.TestCase):
    def begin(self, **kw):
        self.p = Phone(**kw)
        self.restart()

    def restart(self):
        self.g = ch.Guard(self.p)
        self.wait = self.g.step(True)
        self.due = None if self.wait is None else self.p.t + self.wait

    def event(self):
        self.wait = self.g.step(True)
        self.due = None if self.wait is None else self.p.t + self.wait

    def go(self, seconds, each=lambda: None):
        end = self.p.t + seconds
        while self.p.t < end - 1e-6:
            self.p.run(0.5)
            each()
            if self.due is not None and self.p.t >= self.due - 1e-6:
                self.wait = self.g.step()
                self.due = None if self.wait is None else self.p.t + self.wait
                if not self.p.input and not self.p.limit:
                    self.assertTrue(self.p.watched and (self.p.alarm or self.p.awake), 'off with nobody sure to look again')

    def test_normal_charge(self):
        self.begin()
        self.assertEqual(self.p.current, 500_000)          # until the sensor has proved itself
        self.go(30)
        self.assertEqual((self.p.input, self.p.current, self.p.notices), (True, 1_500_000, []))
        self.assertTrue(self.p.awake)
        self.go(8 * 3600)
        self.assertEqual((self.p.input, self.p.current, self.p.notices), (True, 1_500_000, []))

    def test_hot(self):
        self.begin(); self.go(60)
        self.p.temp = 42.9; self.go(60)
        self.assertEqual(self.p.current, 1_500_000)
        self.p.temp = 44.9; self.go(60)
        self.assertEqual((self.p.input, self.p.current, self.p.notices), (True, 500_000, []))
        self.p.temp = 45.0; self.go(31)
        self.assertFalse(self.p.input)
        self.assertEqual(len(self.p.notices), 1)
        self.p.temp = 42.1; self.go(3600)
        self.assertFalse(self.p.input)
        self.p.temp = 42.0; self.go(45)                    # three readings, not one
        self.assertTrue(self.p.input)
        self.go(600)
        self.assertEqual(self.p.current, 500_000)         # not yet at full speed
        self.p.temp = 41.0; self.go(60)
        self.assertEqual(self.p.current, 1_500_000)

    def test_cold(self):
        self.begin(); self.go(60)
        self.p.temp = 0.0; self.go(60)
        self.assertTrue(self.p.input)
        self.p.temp = -0.1; self.go(31)
        self.assertFalse(self.p.input)
        self.p.temp = 1.9; self.go(300)
        self.assertFalse(self.p.input)
        self.p.temp = 2.0; self.go(45)
        self.assertTrue(self.p.input)

    def test_one_low_reading_does_not_end_hot(self):
        self.begin(temp=46); self.go(60)
        for low in (30.0, 41.9):
            self.p.temp = low
            for _ in range(2): self.g.step(); self.assertFalse(self.p.input)
            self.p.temp = 45.5; self.g.step()
            self.assertEqual((self.g.mode, self.p.input), ('hot', False))

    def test_wild_jumps(self):
        self.begin(); self.go(60)
        temps = [20.0, 30.0, 40.0]
        def each(): self.p.temp = temps[self.p.n % 3]
        self.go(200, each)
        self.assertEqual((self.g.mode, self.p.current, len(self.p.notices)), ('failed', 500_000, 1))
        self.p.temp = 30.0; self.go(100)
        self.assertEqual((self.g.mode, self.p.current), ('normal', 1_500_000))

    def test_a_jump_to_hot_or_cold_counts_at_once(self):
        for temp in (46.0, -3.0):
            self.begin(); self.go(60); self.p.temp = temp; self.g.step()
            self.assertFalse(self.p.input)

    def test_warm_from_the_start(self):
        self.begin(temp=44); self.go(300)
        self.assertEqual((self.p.input, self.p.current, self.p.notices), (True, 500_000, []))
        self.p.temp = 41.1; self.go(300)
        self.assertEqual(self.p.current, 500_000)
        self.p.temp = 41.0; self.go(31)
        self.assertEqual(self.p.current, 1_500_000)

    def test_hot_at_the_start(self):
        self.begin(temp=50)
        self.assertFalse(self.p.input)

    def test_sensor_lost_cool(self):
        self.begin(); self.go(60)
        self.p.broken = True
        self.go(60, lambda: self.assertTrue(self.p.input))
        self.assertEqual((self.p.current, len(self.p.notices)), (500_000, 1))
        self.go(5 * 3600, lambda: self.assertTrue(self.p.input))
        self.assertEqual(self.p.current, 500_000)
        self.p.broken = False; self.go(60)
        self.assertEqual(self.p.current, 1_500_000)

    def test_two_bad_readings_are_nothing(self):
        self.begin(); self.go(60)
        self.p.broken = True
        n = self.p.n
        while self.p.n < n + 2: self.go(0.5)
        self.p.broken = False; self.go(60)
        self.assertEqual((self.p.current, self.p.notices), (1_500_000, []))

    def test_sensor_lost_warm(self):
        self.begin(temp=43.0); self.go(60)
        self.p.broken = True; self.go(60)
        self.assertFalse(self.p.input)
        self.go(1680)
        self.assertFalse(self.p.input)
        self.go(120)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))
        self.go(7200)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))

    def test_sensor_lost_while_hot(self):
        self.begin(temp=46); self.go(60)
        self.p.broken = True
        self.go(1790, lambda: self.assertFalse(self.p.input))
        self.go(90)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))

    def test_each_loss_after_a_warm_reading_rests(self):
        self.begin(temp=30); self.go(60)
        self.p.broken = True; self.go(4000)
        self.assertTrue(self.p.input)
        self.p.broken, self.p.temp = False, 46; self.go(31)
        self.assertFalse(self.p.input)
        self.p.broken = True; self.go(600)
        self.assertFalse(self.p.input)
        self.go(1500)
        self.assertTrue(self.p.input)

    def test_value_that_never_moves_while_charging(self):
        self.begin(); self.p.frozen = 24.0
        self.go(3600)
        self.assertEqual(self.p.current, 1_500_000)        # the level stands still too
        self.p.lvl = 55; self.go(60)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))
        self.p.lvl = 80; self.go(60)
        self.assertEqual(self.p.current, 500_000)

    def test_value_that_never_moves_while_off(self):
        """A sensor stuck at 50 C must not keep the phone from charging for good, though the level falls."""
        self.begin(); self.p.frozen = 50.0
        def drain(): self.p.lvl = 50 - int((self.p.t - 1000) / 600)
        self.go(7000, drain)
        self.assertFalse(self.p.input)
        self.go(2500, drain)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))
        self.go(3600, drain)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))

    def test_replug_does_not_undo_the_slow_charge(self):
        self.begin(); self.p.broken = True; self.go(60)
        self.p.cable = False; self.event(); self.go(30)
        self.assertFalse(self.p.awake)
        self.assertIsNone(self.wait)                      # no cable: no timer
        self.p.plug(); self.event()
        fast = []
        self.go(600, lambda: self.p.current > 500_000 and fast.append(self.p.t))
        self.assertLess(len(fast) * 0.5, 3)               # the driver's own 1.5 A lasts under 3 s
        self.assertEqual(self.p.current, 500_000)

    def test_replug_without_an_event(self):
        self.begin(); self.p.broken = True; self.go(60)
        self.p.current = 1_500_000; self.go(31)
        self.assertEqual(self.p.current, 500_000)

    def test_restart_keeps_the_rest(self):
        self.begin(temp=44); self.go(60)
        self.p.broken = True; self.go(900)
        self.assertFalse(self.p.input)
        self.p.input = True; self.restart(); self.go(60)   # ExecStopPost switched it on
        self.assertFalse(self.p.input)
        self.go(900)
        self.assertEqual((self.p.input, self.p.current), (True, 500_000))

    def test_restart_while_hot(self):
        self.begin(temp=46); self.p.input = True; self.restart()
        self.assertFalse(self.p.input)

    def test_never_a_reading(self):
        self.begin(); self.p.broken = True; self.p.saved = {}; self.restart(); self.go(3600, lambda: self.assertTrue(self.p.input))
        self.assertEqual((self.p.current, len(self.p.notices)), (500_000, 1))

    def test_limit_holds(self):
        self.begin(); self.go(60)
        self.p.limit, self.p.input = True, False
        self.event(); self.go(3600)
        self.assertFalse(self.p.input or self.p.awake or self.p.watched)
        self.p.temp = 47
        self.p.limit, self.p.input = False, True
        self.event()
        self.assertFalse(self.p.input)                    # hot when the limit lets go
        self.p.limit = True; self.p.temp = 40; self.go(60)
        self.assertFalse(self.p.input)                    # cool, but now the limit wants it off

    def test_limit_lets_go(self):
        """online still reads 0 for a moment then, and no event may follow."""
        self.begin(); self.go(60)
        self.p.limit, self.p.input = True, False
        self.event(); self.go(600)
        self.p.limit, self.p.input = False, True
        self.p.online = lambda: False
        self.wait = self.g.step()
        self.assertIsNotNone(self.wait)
        self.due = self.p.t + self.wait
        del self.p.online
        self.p.temp = 46; self.go(5)
        self.assertFalse(self.p.input)

    def test_unplugged_while_hot(self):
        self.begin(temp=46); self.p.cable = False; self.event(); self.go(120)
        self.assertFalse(self.p.input)
        self.p.temp = 41; self.go(60)
        self.assertTrue(self.p.input)
        self.assertIsNone(self.wait)

    def test_charger_refuses(self):
        self.begin(); self.go(60)
        self.p.refuse, self.p.temp = True, 46; self.go(60)
        self.assertEqual(self.p.current, 500_000)         # at least slowly
        self.assertTrue(self.p.awake and self.wait <= 5)
        self.assertIn('does not answer', self.p.shown[-1]['note'])
        self.p.refuse = False; self.go(6)
        self.assertFalse(self.p.input)

    def test_notice_waits_for_somebody(self):
        self.begin(); self.p.see = False; self.p.temp = 46; self.go(300)
        self.p.see = True; self.go(60)
        self.assertEqual(len(self.p.notices), 1)

    def test_no_notice_storm(self):
        self.begin()
        for i in range(10):
            self.p.temp = 46; self.go(60)
            self.p.temp = 41; self.go(60)
        self.assertEqual(len(self.p.notices), 1)

    def test_frozen_while_the_board_moves(self):
        for board in (45.1, 28.9):
            self.begin(); self.p.frozen = 30.0; self.go(700)
            self.assertEqual(self.p.current, 1_500_000)
            self.p.brd = 37.0 + (board - 37.0) * 0.95; self.go(100)
            self.assertEqual(self.g.mode, 'normal')
            self.p.brd = board; self.go(100)
            self.assertEqual((self.g.mode, self.p.input, self.p.current, len(self.p.notices)), ('failed', True, 500_000, 1))
            self.p.frozen = None; self.go(60)              # it moves again: the doubt ends by itself, without a word
            self.assertEqual((self.g.mode, self.p.current, len(self.p.notices)), ('normal', 1_500_000, 1))

    def test_a_quick_load_is_not_a_frozen_sensor(self):
        self.begin(); self.p.frozen = 30.0; self.go(60)
        self.p.brd = 52.0; self.go(300)
        self.p.frozen = 30.1; self.go(3600)
        self.assertEqual(self.g.mode, 'normal')

    def test_without_the_board_sensor(self):
        self.begin(); self.p.brd = None; self.go(3600)
        self.assertEqual((self.g.mode, self.p.current), ('normal', 1_500_000))
        self.p.temp = 45.0; self.go(31)
        self.assertFalse(self.p.input)

    def test_judge(self):
        k = lambda c: round(c * 10) + 2731
        ok = (k(30), k(30.1), 3850, 300, 38)
        self.assertIsNone(ch.judge(*ok))
        self.assertIsNone(ch.judge(k(30), k(30), 3300, -2500, 0))
        self.assertIsNone(ch.fits(3850, 300, (3500, -1475)))      # the screen went off
        self.assertIsNone(ch.fits(3870, 1100, (3173, -2500)))     # a charger in the middle of a heavy load
        self.assertIsNone(ch.fits(3550, 300, (4200, 300)))        # a voltage of another moment than the current
        self.assertTrue(ch.fits(3400, 300, (4300, 300)))          # nothing explains this
        self.assertTrue(ch.fits(4300, 300, (3400, 300)))
        for i, bad in ((0, None), (0, 0), (0, 65535), (0, k(81)), (0, k(-21)), (1, k(36)), (1, None), (2, 0), (2, 65535),
                       (3, 9000), (4, 101), (4, 65535)):
            self.assertTrue(ch.judge(*ok[:i], bad, *ok[i + 1:]), (i, bad))


class Bus(ch.System):
    """The program's own reading, with a made-up gauge chip behind the bus."""

    def __init__(self, p):
        self.p, self.bus, self.zone, self.before, self.chip = p, 0, None, None, {}
        self.same, self.charger = None, 'Charging'
    def now(self): return self.p.t
    def read(self, supply, name): return self.charger if name == 'status' else None
    def word(self, reg): return self.chip[reg]
    def set(self, c, mv, ma, soc): self.chip = {0x02: round(c * 10) + 2731, 0x1e: round(c * 10) + 2731, 0x04: mv, 0x10: ma & 0xffff, 0x1c: soc}


class AfterEmpty(unittest.TestCase):
    """After an empty battery: 30 % from the gauge chip and 6 % from the kernel's gauge. All values made up."""
    go = Sim.go

    def setUp(self):
        self.p = Phone(level=6)
        self.bus = Bus(self.p)
        self.p.temperature = self.bus.temperature
        run = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, run, True)
        self.addCleanup(setattr, ch, 'RUN', ch.RUN)
        ch.RUN = run                                       # no "simulate" file of a real phone

    def test_full_speed_after_an_empty_battery(self):
        self.bus.set(30.0, 3610, 253, 30)
        Sim.restart(self); self.go(20)
        self.assertEqual((self.g.mode, self.p.current, self.p.notices), ('normal', 1_500_000, []))
        # in use on the cable: voltage and current jump, the kernel's level stays 19 to 24 % behind
        for c, mv, ma, soc, level in ((31.0, 3850, 200, 38, 19), (30.9, 3480, -1500, 38, 19), (30.8, 3870, 300, 38, 19),
                                      (31.0, 3480, -1400, 37, 18)) * 25:
            self.bus.set(c, mv, ma, soc); self.p.lvl = level
            self.go(30, lambda: self.assertEqual(self.p.current, 1_500_000))
        self.assertEqual(self.p.notices, [])

    def test_readings_in_use_on_the_cable(self):
        """Made-up pairs under a changing load (gauge chip mV, mA; kernel uV), many over 150 mV apart because the two are read
        at different moments. None may lead to doubt, and the kernel's side must not even be read."""
        r = random.Random(1)
        load = [r.uniform(-1500, 300) for _ in range(400)]
        pairs = [(round(3800 + .22 * a + r.uniform(-40, 40)), round(a), round(3800 + .22 * b) * 1000) for a, b in zip(load, load[1:])]
        self.assertGreater(sum(abs(mv - uv / 1000) > 150 for mv, _, uv in pairs), 80)
        def read(supply, name):
            self.assertEqual((supply, name), ('pm8150b-charger', 'status'))
            return 'Charging'
        self.bus.read = read
        self.p.lvl = 19
        self.bus.set(27.6, 3800, 0, 39)
        Sim.restart(self); self.go(20)
        for current_too in (True, False):                  # and with a current register that lags behind
            for i, (mv, ma, _) in enumerate(pairs):
                self.bus.set(27.6 + i % 3 / 10, mv, ma if current_too else 0, 39)
                raw, temp = self.bus.temperature()         # every pair is judged, whenever the guard looks
                self.assertIsNotNone(temp, raw)
                self.go(3, lambda: self.assertEqual((self.g.mode, self.p.current), ('normal', 1_500_000)))
        self.assertEqual(self.p.notices, [])

    def test_still_stops_a_hot_battery(self):
        self.bus.set(30.0, 3610, 253, 30)
        Sim.restart(self); self.go(20)
        self.bus.set(45.0, 3700, 900, 40); self.go(31)
        self.assertFalse(self.p.input)

    def test_one_jump_is_nothing_and_then_it_is_the_new_normal(self):
        self.bus.set(30.0, 3610, 253, 30)
        Sim.restart(self); self.go(20)
        self.bus.set(30.1, 4500, 253, 30)
        self.go(300, lambda: self.assertEqual(self.p.current, 1_500_000))
        self.assertEqual(self.p.notices, [])

    def wobble(self):
        self.bus.chip[0x04] = 3850 + int(self.p.t * 2) % 7  # a living chip's voltage moves by a few mV

    def test_a_chip_that_hangs(self):
        """It repeats its last five values, 30 C among them, while the battery gets hot, the level stands and the board is mild."""
        for board, says in ((37.0, 'Charging'), (None, 'Charging'), (37.0, 'Unknown'), (37.0, None)):      # only a battery at rest is excused
            self.p.brd, self.p.lvl, self.bus.charger = board, 50, says
            self.bus.set(30.0, 3850, 300, 50)
            Sim.restart(self)
            self.go(1200, self.wobble)
            self.assertEqual((self.g.mode, self.p.current), ('normal', 1_500_000))
            self.p.notices.clear()
            self.go(290); self.assertEqual(self.g.mode, 'normal')
            self.go(100)
            self.assertEqual((self.g.mode, self.p.input, self.p.current, len(self.p.notices)), ('failed', True, 500_000, 1))
            self.go(7200, lambda: self.assertEqual(self.p.current, 500_000))
            self.go(60, self.wobble)                       # it lives again
            self.assertEqual((self.g.mode, self.p.current), ('normal', 1_500_000))

    def test_a_full_battery_at_rest_is_no_fault(self):
        def tiny(): self.bus.chip[0x04] = 4337 + int(self.p.t / 240) % 2     # charging, and 1 mV more or less every 4 min
        self.bus.set(30.0, 4337, 0, 100); self.p.lvl = 100
        Sim.restart(self); self.go(4 * 3600, tiny)
        self.assertEqual((self.g.mode, self.p.notices), ('normal', []))
        self.bus.charger = 'Full'                          # and nothing moves at all
        Sim.restart(self); self.go(4 * 3600)
        self.assertEqual((self.g.mode, self.p.notices), ('normal', []))
        self.bus.charger = 'Charging'; self.go(400)        # it charges again: now it counts
        self.assertEqual(self.g.mode, 'failed')

    def test_a_chip_gone_mad(self):
        self.bus.set(30.0, 3610, 253, 30)
        Sim.restart(self); self.go(20)
        self.bus.chip = dict.fromkeys(self.bus.chip, 0xffff); self.go(60)
        self.assertEqual((self.g.mode, self.p.input, self.p.current, len(self.p.notices)), ('failed', True, 500_000, 1))
        self.bus.set(30.0, 3610, 253, 30); self.go(60)
        self.assertEqual((self.g.mode, self.p.current, len(self.p.notices)), ('normal', 1_500_000, 1))


class Notice(unittest.TestCase):
    """notify-send and busctl are stand-ins; the notification service is a folder with one file per notice."""

    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.d, True)
        for d in ('bin', 'shown', 'run', 'user/1000'):
            os.makedirs(self.d + '/' + d)
        self.program('setpriv', 'while [ "$1" != env ]; do shift; done; exec "$@"')
        # as the real service: a live id is replaced, any other gets a new number
        self.program('notify-send', 'echo "$*" >>DIR/args; r=; [ "$2" != -r ] || r=$3; for t; do :; done; '
                     'if [ -n "$r" ] && [ -e DIR/shown/$r ]; then n=$r; else n=$(($(cat DIR/n) + 1)); echo $n >DIR/n; fi; '
                     'echo $n; echo "$t" >DIR/shown/$n')
        self.program('busctl', 'case "$*" in *GetNameOwner*) cat DIR/owner ;; *) echo "$*" >>DIR/args ;; esac')
        self.put('n', '0')
        self.put('owner', 's ":1.42"')
        self.put('user/1000/bus', '')
        self.swap(ch, 'BUSES', self.d + '/user/*/bus')
        self.swap(ch, 'RUN', self.d + '/run')
        self.swap(ch.pwd, 'getpwuid', lambda uid: type('P', (), {'pw_gid': uid}))
        self.addCleanup(os.environ.__setitem__, 'PATH', os.environ['PATH'])
        os.environ['PATH'] = self.d + '/bin:' + os.environ['PATH']

    def swap(self, where, name, value):
        self.addCleanup(setattr, where, name, getattr(where, name))
        setattr(where, name, value)

    def put(self, name, text):
        with open(self.d + '/' + name, 'w') as f:
            f.write(text + '\n')

    def program(self, name, script):
        self.put('bin/' + name, '#!/bin/sh\n' + script.replace('DIR', self.d))
        os.chmod(self.d + '/bin/' + name, 0o755)

    def send(self, text):
        self.assertTrue(ch.System.notice(ch.System.__new__(ch.System), text))    # a new guard each time, as after a restart

    def shown(self):
        out = []
        for n in sorted(os.listdir(self.d + '/shown')):
            with open(self.d + '/shown/' + n) as f:
                out.append(f.read().strip())
        return out

    def test_one_at_a_time(self):
        for text in ('hot', 'failed', 'hot again'):
            self.send(text)
            self.assertEqual(self.shown(), [text])
        with open(self.d + '/args') as f:
            calls = f.read().splitlines()
        self.assertEqual(len(calls), 3, 'nothing is closed: the shell would keep the card')
        self.assertTrue(all('x-omamobile-alert:true' in c for c in calls), 'every one makes its sound')

    def test_a_damaged_note_is_no_trouble(self):
        for bad in ('', 'junk', '[]', '{}', '{"service": null, "id": 1}'):
            self.put('run/notice.json', bad)
            self.send('hot')

    def test_a_dismissed_one_is_no_trouble(self):
        self.send('hot')
        os.unlink(self.d + '/shown/1')
        self.send('failed')
        self.assertEqual(self.shown(), ['failed'])

    def test_never_somebody_elses(self):
        self.send('hot')
        self.put('owner', 's ":1.77"')         # the shell was restarted: number 1 is another program's now
        self.send('failed')
        self.assertEqual(self.shown(), ['hot', 'failed'])

    def test_without_busctl_it_is_still_shown(self):
        self.program('busctl', 'exit 1')
        self.send('hot')
        self.send('failed')
        self.assertEqual(self.shown(), ['hot', 'failed'])


class Program(unittest.TestCase):
    """The real program and a fake sysfs."""

    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.d, True)
        for f, v in {'pm8150b-charger/status': 'Charging', 'pm8150b-charger/online': '1', 'pm8150b-charger/current_max': '1500000',
                     'pm8150b-charger/usb_type': 'Unknown SDP [DCP] CDP', 'qcom-battery/capacity': '50',
                     'thermal_zone0/type': 'cpu0-thermal', 'thermal_zone0/temp': '60000',
                     'thermal_zone3/type': 'pm8150b-thermal', 'thermal_zone3/temp': '37100',
                     'qcom-battery/voltage_now': '3900000'}.items():
            os.makedirs(os.path.dirname(self.d + '/' + f), exist_ok=True)
            self.put(f, v)
        for x in ('run', 'locks', 'bin'): os.mkdir(self.d + '/' + x)
        with open(self.d + '/bin/systemd-inhibit', 'w') as f: f.write('#!/bin/sh\nwhile case $1 in --*) ;; *) false ;; esac; do shift; done\nexec "$@"\n')
        os.chmod(self.d + '/bin/systemd-inhibit', 0o755)
        self.p = None

    def put(self, f, v):
        with open(self.d + '/' + f, 'w') as h: h.write(v + '\n')

    def get(self, f):
        try:
            with open(self.d + '/' + f) as h: return h.read().strip()
        except OSError: return ''

    def start(self):
        env = dict(os.environ, BATTERY_SYSFS=self.d, CHARGE_LOCKS=self.d + '/locks', CHARGE_HEAT_RUN=self.d + '/run',
                   CHARGE_HEAT_NOTICES=self.d + '/notices', PATH=self.d + '/bin:' + os.environ['PATH'])
        env.pop('NOTIFY_SOCKET', None)
        self.p = subprocess.Popen([sys.executable, PROG], env=env, stdout=subprocess.DEVNULL)
        self.addCleanup(self.stop, signal.SIGKILL)

    def stop(self, sig=signal.SIGTERM):
        if self.p.poll() is None:
            self.p.send_signal(sig)
        self.p.wait(20)

    def until(self, f, v):
        end = time.monotonic() + 40
        while time.monotonic() < end:
            if self.get(f) == v: return
            time.sleep(0.05)
        self.fail('%s is "%s", not "%s"; %s' % (f, self.get(f), v, self.get('run/state.json')))

    def test_hot_then_stopped(self):
        self.put('run/simulate', '46'); self.start()
        self.until('pm8150b-charger/status', 'Unknown'); self.until('notices', ch.NOTES['hot'] % '46 °C')
        self.stop()
        self.assertEqual((self.get('pm8150b-charger/status'), self.get('pm8150b-charger/current_max')), ('Charging', '500000'))

    def test_bad_sensor(self):
        self.put('run/simulate', 'bad'); self.start()
        self.until('notices', ch.NOTES['failed'])
        self.assertEqual((self.get('pm8150b-charger/status'), self.get('pm8150b-charger/current_max')), ('Charging', '500000'))

    def test_board_sensor(self):
        self.addCleanup(setattr, ch, 'THERMAL', ch.THERMAL); ch.THERMAL = self.d
        s = ch.System.__new__(ch.System); s.zone = None
        self.assertEqual(s.board(), 37.1)
        self.put('thermal_zone3/temp', '38000'); self.assertEqual(s.board(), 38.0)
        self.put('thermal_zone3/temp', 'junk'); self.assertIsNone(s.board())
        self.put('thermal_zone3/temp', '39000'); self.assertEqual(s.board(), 39.0)

    def test_lock_dies_with_the_program(self):
        self.put('run/simulate', '46'); self.start()
        self.until('pm8150b-charger/status', 'Unknown')
        def held():
            with open(self.d + '/locks/heat', 'a') as f:
                try: fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB); return False
                except OSError: return True
        self.assertTrue(held())
        self.stop(signal.SIGKILL)
        self.assertFalse(held())

    def test_new_kernel(self):
        """A kernel that limits by temperature itself (its gauge has another name, qcom-battery is gone): the guard works all the same."""
        shutil.rmtree(self.d + '/qcom-battery')
        for f, v in {'capacity': '50', 'temp': '460', 'voltage_now': '3900000'}.items():
            os.makedirs(self.d + '/bq27411-0', exist_ok=True); self.put('bq27411-0/' + f, v)
        self.put('run/simulate', '46'); self.start()
        self.until('pm8150b-charger/status', 'Unknown')
        self.assertIsNone(self.p.poll())
        self.put('run/simulate', '30')
        self.until('pm8150b-charger/status', 'Charging'); self.until('pm8150b-charger/current_max', '1500000')
        self.stop()
        self.assertEqual((self.get('pm8150b-charger/status'), self.get('pm8150b-charger/current_max')), ('Charging', '500000'))

    def test_unit(self):
        """Nothing in the unit keeps it from running on such a kernel."""
        with open(os.path.join(os.path.dirname(PROG), '../vendor/systemd/system/omamobile-hotdogb-charge-heat.service')) as f:
            self.assertNotIn('/bq27411-0', f.read())

    def test_stop_respects_the_limit(self):
        self.put('run/simulate', '46'); self.start()
        self.until('pm8150b-charger/status', 'Unknown')
        with open(self.d + '/locks/limit', 'a') as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            self.stop()
            self.assertEqual(self.get('pm8150b-charger/status'), 'Unknown')


if __name__ == '__main__':
    unittest.main()
