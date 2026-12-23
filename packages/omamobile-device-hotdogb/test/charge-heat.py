#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""libexec/charge-heat: the decisions against a simulated battery, charger and sensor, then the program itself against a
fake sysfs, killed. Checked at every step: a hot or freezing battery is never charged once seen, and a phone without a
usable sensor charges, at 500 mA at most."""
import fcntl, importlib.machinery, importlib.util, json, os, shutil, signal, subprocess, sys, tempfile, time, unittest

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
        self.frozen = None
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
        self.p.temp = 42.0; self.go(31)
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
        self.p.temp = 2.0; self.go(31)
        self.assertTrue(self.p.input)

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

    def test_judge(self):
        self.assertIsNone(ch.judge(3031, 4000, 60, 62, 4_010_000))
        self.assertTrue(ch.judge(0, 0, 0, 62, 4_010_000))
        self.assertTrue(ch.judge(3031, 4000, 60, None, 4_010_000))
        self.assertTrue(ch.judge(3031, 4000, 60, 80, 4_010_000))
        self.assertTrue(ch.judge(3031, 3500, 60, 62, 4_010_000))
        self.assertTrue(ch.judge(None, 4000, 60, 62, 4_010_000))
        self.assertTrue(ch.judge(65535, 4000, 60, 62, 4_010_000))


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
        """A kernel that limits by temperature itself: the guard ends, with the driver's own current back."""
        self.put('run/simulate', 'bad'); self.start()
        self.until('notices', ch.NOTES['failed'])
        os.mkdir(self.d + '/bq27411-0')
        self.assertEqual(self.p.wait(40), 0)
        self.assertEqual((self.get('pm8150b-charger/status'), self.get('pm8150b-charger/current_max')), ('Charging', '1500000'))

    def test_stop_respects_the_limit(self):
        self.put('run/simulate', '46'); self.start()
        self.until('pm8150b-charger/status', 'Unknown')
        with open(self.d + '/locks/limit', 'a') as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            self.stop()
            self.assertEqual(self.get('pm8150b-charger/status'), 'Unknown')


if __name__ == '__main__':
    unittest.main()
