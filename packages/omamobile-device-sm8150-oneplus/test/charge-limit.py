#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""libexec/charge-limit: the decisions against a simulated charger and battery, then the program itself against a fake
sysfs, killed in every way. The rule all of it checks: the charger's input is off only while a hold is justified."""
import importlib.machinery, importlib.util, json, os, shutil, signal, subprocess, sys, tempfile, time, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROG = HERE + '/libexec/charge-limit'
TOOL = HERE + '/bin/omamobile-sm8150-charge-limit'
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader('charge_limit', PROG)
cl = importlib.util.module_from_spec(importlib.util.spec_from_loader('charge_limit', loader))
loader.exec_module(cl)
cl.log = lambda text: None


class Phone:
    """A phone whose battery charges at 0.5 %/min and drains at 0.1 %/min. With the input off, online reads 0."""

    def __init__(self, level=70.0, cable=True):
        self.t, self.soc, self.cable = 1000.0, level, cable
        self.input = True
        self.awake = self.guarded = False
        self.once_mark = None
        self.uv, self.gauge, self.dead_gauge, self.online_dead = 3_900_000, None, False, False
        self.refuse_on = self.refuse_off = False
        self.shown, self.writes, self.peak = [], [], level
        self.on_since = -100

    # what the program uses
    def now(self): return self.t
    def level(self): return None if self.dead_gauge else self.gauge if self.gauge is not None else round(self.soc)
    def voltage(self): return self.uv
    def online(self): return None if self.online_dead else self.cable and self.input and self.t - self.on_since >= 1
    def set_input(self, on):
        self.writes.append((self.t, on))
        if self.refuse_on if on else self.refuse_off: return False
        if on and not self.input: self.on_since = self.t
        self.input = on
        return True
    def once(self): return self.once_mark is not None
    def once_used(self): return self.once_mark == 'plugged'
    def use_once(self): self.once_mark = 'plugged'
    def end_once(self): self.once_mark = None
    def stay_awake(self, want): self.awake = want
    def guard(self, holding): self.guarded = holding
    def publish(self, state): self.shown.append(state)

    # the world
    def pass_time(self, s):
        self.t += s
        self.soc += s / 60 * (0.5 if self.cable and self.input else -0.1)
        self.soc = min(100.0, max(0.0, self.soc))
        self.peak = max(self.peak, self.soc)


class Sim(unittest.TestCase):
    def begin(self, limit=80, **kw):
        self.p = Phone(**kw)
        self.l = cl.Limiter(self.p, limit)
        self.l.start()
        self.wait = self.l.step()
        self.steps = 1

    def run_for(self, seconds, until=None):
        """Time passes; the gauge sends an event per percent, as the kernel does. The rule is checked at each step."""
        end = self.p.t + seconds
        due = None if self.wait is None else self.p.t + self.wait
        while self.p.t < end - 1e-6:
            before = round(self.p.soc)
            self.p.pass_time(min(1.0, end - self.p.t))
            if round(self.p.soc) != before or (due is not None and self.p.t >= due - 1e-6):
                self.wait = self.l.step()
                self.steps += 1
                due = None if self.wait is None else self.p.t + self.wait
                self.rule()
            if until and until():
                return True
        return False

    def rule(self):
        if not self.p.input:
            self.assertTrue(self.l.holding)
            self.assertTrue(self.p.guarded, 'the watchdog runs while the input is off')
            self.assertGreaterEqual(self.p.level(), cl.FLOOR)
            self.assertGreater(self.p.level(), self.l.resume)

    def event(self):
        self.wait = self.l.step(True)
        self.steps += 1
        self.rule()

    def state(self): return self.p.shown[-1]['state']

    def test_stops_at_the_limit_and_starts_again_below_it(self):
        self.begin(level=70)
        self.assertTrue(self.p.input)
        self.assertTrue(self.run_for(3600, lambda: not self.p.input))
        self.assertEqual(self.p.level(), 80)
        self.assertEqual(self.state(), 'holding')
        self.assertIn('Holding on purpose', self.p.shown[-1]['note'])
        self.assertTrue(self.run_for(7200, lambda: self.p.input))
        self.assertEqual(self.p.level(), 75)
        self.run_for(7 * 86400)
        self.assertLess(self.p.peak, 81.5)
        self.assertGreater(self.p.soc, 73.5)

    def test_every_limit(self):
        for limit in range(50, 100, 5):
            with self.subTest(limit):
                self.begin(limit=limit, level=limit - 2)
                self.run_for(86400)
                self.assertLess(self.p.peak, limit + 1.5)
                self.assertGreater(self.p.soc, limit - 7)

    def test_starts_charging_before_it_knows_anything(self):
        self.begin(level=95)
        self.assertEqual(self.p.writes[0], (1000.0, True))
        self.assertTrue(self.p.input, 'one reading is not enough to stop')
        self.run_for(10)
        self.assertFalse(self.p.input)

    def test_after_a_restart_between_the_two_levels_it_charges(self):
        self.begin(level=77)
        self.run_for(60)
        self.assertTrue(self.p.input)

    def test_no_cable_no_timer(self):
        self.begin(level=90, cable=False)
        self.run_for(60)
        self.assertTrue(self.p.input)
        self.assertIsNone(self.wait)
        n = self.steps
        self.run_for(1800)                        # 3 % less: only the gauge's own events
        self.assertLessEqual(self.steps - n, 4)
        self.assertFalse(self.p.awake)

    def test_unplug_while_holding_switches_the_input_on(self):
        self.begin(level=85)
        self.run_for(60)
        self.assertFalse(self.p.input)
        self.p.cable = False
        self.event()
        self.assertTrue(self.p.input, 'at once, so a new charger is detected in time')
        self.run_for(60)
        self.assertTrue(self.p.input)
        self.assertEqual(self.state(), 'unplugged')
        self.assertIsNone(self.wait)
        self.run_for(1200)
        self.p.cable = True                       # 83 %: the level is over the limit, known after 3 s
        self.event()
        self.assertTrue(self.p.input)
        self.run_for(10)
        self.assertFalse(self.p.input)

    def test_unplug_missed(self):
        self.begin(level=82)
        self.run_for(60)
        self.p.cable = False                      # no event at all
        self.run_for(3 * 3600)
        self.assertTrue(self.p.input)
        self.assertLessEqual(self.p.level(), 75)

    def test_events_with_the_cable_in_cost_little(self):
        self.begin(level=80)
        self.run_for(60)
        for _ in range(60):                       # an event a second
            self.event()
            self.run_for(1)
        looks = [t for t, on in self.p.writes if on][1:]
        self.assertLessEqual(len(looks), 2)
        self.assertFalse(self.p.input)
        self.assertEqual(self.state(), 'holding')

    def test_own_events_are_ignored(self):
        self.begin(level=80)
        self.run_for(20, lambda: not self.p.input)
        n = len(self.p.writes)
        self.event()
        self.assertEqual(len(self.p.writes), n)

    def holding(self, level=80):
        self.begin(level=level)
        self.run_for(60)
        self.assertFalse(self.p.input)

    def test_switched_on_by_somebody_else(self):
        self.holding()
        self.run_for(60)
        self.p.input = True
        self.run_for_unruled(cl.HOLD_TICK + 1)
        self.assertFalse(self.p.input)

    def test_level_unreadable(self):
        self.holding()
        self.p.dead_gauge = True
        self.run_for(cl.HOLD_TICK + 1)
        self.assertTrue(self.p.input)
        self.run_for(3600)
        self.assertTrue(self.p.input)
        self.assertEqual(self.state(), 'fault')
        self.assertIn("can't be read", self.p.shown[-1]['note'])
        self.p.dead_gauge = False
        self.run_for(cl.CHARGE_TICK + 5)
        self.assertFalse(self.p.input)

    def test_level_unreadable_from_the_start(self):
        self.begin(level=95)
        self.p.dead_gauge = True
        self.run_for(86400)
        self.assertTrue(self.p.input)

    def test_voltage_low_or_unreadable(self):
        for uv in (3_400_000, None):
            with self.subTest(uv):
                self.holding()
                self.p.uv = uv
                self.run_for(cl.HOLD_TICK + 1)
                self.assertTrue(self.p.input)
                self.run_for(3600)
                self.assertTrue(self.p.input)

    def test_a_stuck_gauge_does_not_run_the_battery_flat(self):
        self.holding()
        self.p.gauge = 80
        self.run_for(cl.STUCK + 600)
        self.assertTrue(self.p.input)
        self.run_for(86400)
        self.assertTrue(self.p.input)
        self.assertEqual(self.p.soc, 100)
        self.p.gauge = None                       # it moves again: the limit counts again
        self.run_for(600)
        self.assertFalse(self.p.input)

    def test_never_below_20(self):
        self.holding()
        self.p.gauge = 12
        self.run_for(cl.HOLD_TICK + 1)
        self.assertTrue(self.p.input)
        for level in (0, 5, 19):
            self.begin(limit=50, level=level)
            self.assertTrue(self.p.input)

    def test_charger_online_unreadable(self):
        self.begin(level=95)
        self.p.online_dead = True
        self.run_for(3600)
        self.assertTrue(self.p.input)

    def test_the_charger_refuses(self):
        self.begin(level=85)
        self.p.refuse_off = True
        self.run_for(600)
        self.assertTrue(self.p.input)
        self.assertEqual(self.state(), 'fault')
        self.p.refuse_off = False
        self.run_for(cl.CHARGE_TICK + 5)
        self.assertFalse(self.p.input)
        self.p.refuse_on = True                   # and now it does not take "on": try again every 5 s
        self.p.dead_gauge = True
        self.wait = self.l.step()
        self.assertFalse(self.l.holding)
        self.run_for_unruled(60)
        self.assertGreater(sum(on for t, on in self.p.writes if t > self.p.t - 60), 8)
        self.p.refuse_on = False
        self.run_for(10)
        self.assertTrue(self.p.input)

    def run_for_unruled(self, seconds):
        rule, self.rule = self.rule, lambda: None
        self.run_for(seconds)
        self.rule = rule

    def test_once(self):
        self.holding()
        self.p.once_mark = ''
        self.wait = self.l.step()
        self.assertTrue(self.p.input)
        self.run_for(5 * 3600)
        self.assertEqual(self.p.soc, 100)
        self.assertEqual(self.state(), 'once')
        self.assertFalse(self.p.awake)
        self.p.cable = False                      # a loose plug doesn't end it
        self.event()
        self.run_for(300)
        self.p.cable = True
        self.event()
        self.run_for(300)
        self.assertTrue(self.p.input)
        self.p.cable = False
        self.event()
        self.run_for(cl.ONCE_GONE + 60)
        self.assertIsNone(self.p.once_mark)
        self.assertIsNone(self.wait)
        self.p.cable = True
        self.event()
        self.run_for(10)
        self.assertFalse(self.p.input, 'the limit is back')

    def test_once_survives_the_temperature_guard(self):
        """While the guard holds the input off, online is unknown: that is no unplug, however long it takes."""
        self.begin(level=60)
        self.p.once_mark = 'new'
        self.l.step()
        self.p.online_dead = True
        self.run_for(3600)
        self.p.online_dead, self.p.on_since = False, self.p.t + 5     # detection takes a moment
        self.run_for(300)
        self.assertEqual(self.p.once_mark, 'plugged')

    def test_once_asked_for_before_plugging_in(self):
        self.begin(level=85, cable=False)
        self.p.once_mark = ''
        self.wait = self.l.step()
        self.run_for(3 * 3600)
        self.assertEqual(self.p.once_mark, '')
        self.p.cable = True
        self.event()
        self.run_for(4 * 3600)
        self.assertEqual(self.p.soc, 100)

    def test_awake_only_while_charging_to_the_limit(self):
        self.begin(level=70)
        self.run_for(60)
        self.assertTrue(self.p.awake)
        self.run_for(3600, lambda: not self.p.input)
        self.assertFalse(self.p.awake)

    def test_guard_only_while_holding(self):
        self.begin(level=70)
        self.assertFalse(self.p.guarded)
        self.run_for(3600, lambda: not self.p.input)
        self.assertTrue(self.p.guarded)
        self.run_for(7200, lambda: self.p.input)
        self.assertFalse(self.p.guarded)
        self.assertLess(cl.HOLD_TICK * 2, cl.WATCHDOG)


class Real(unittest.TestCase):
    """The program itself. The fake charger is a plain file: what was written last is what the charger was told."""

    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.d, True)
        for f, v in {'sys/pm8150b-charger/status': 'Charging', 'sys/pm8150b-charger/online': '1',
                     'sys/qcom-battery/capacity': '85', 'sys/qcom-battery/voltage_now': '4000000',
                     'etc/omamobile/charge-limit': '80', 'run/x': ''}.items():
            self.put(f, v)
        os.mkdir(self.d + '/bin')                 # never a real sleep inhibitor on the machine that runs the tests
        with open(self.d + '/bin/systemd-inhibit', 'w') as f:
            f.write('#!/bin/sh\necho "$@" >> "%s/inhibited"\nshift 4; exec "$@"\n' % self.d)
        os.chmod(self.d + '/bin/systemd-inhibit', 0o755)
        self.env = dict(os.environ, OMAMOBILE_ETC=self.d + '/etc', BATTERY_SYSFS=self.d + '/sys',
                        CHARGE_LIMIT_RUN=self.d + '/run', PATH=self.d + '/bin:' + os.environ['PATH'])
        self.env.pop('NOTIFY_SOCKET', None)

    def put(self, name, text):
        p = os.path.join(self.d, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'w') as f:
            f.write(text + '\n')

    def status(self):
        with open(self.d + '/sys/pm8150b-charger/status') as f:
            return f.read().strip()

    def until(self, what, timeout=20):
        end = time.time() + timeout
        while time.time() < end:
            if what():
                return
            time.sleep(0.05)
        self.fail('timed out; status %s' % self.status())

    @staticmethod
    def alive(group):
        """Its processes that still run. Not one that ended and waits to be collected (Z): where PID 1 collects nothing,
        as in the CI container, that stays for good, and it holds nothing."""
        out = subprocess.run(['ps', '-eo', 'pgid=,stat='], capture_output=True, text=True, check=True).stdout
        return [s for g, s in map(str.split, out.splitlines()) if g == group and s[0] not in 'ZX']

    def start(self):
        p = subprocess.Popen([sys.executable, PROG], env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.addCleanup(p.stdout.close)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        return p

    def tool(self, *a, ok=True):
        r = subprocess.run(['bash', TOOL, *a], env=self.env, capture_output=True, text=True)
        self.assertEqual(r.returncode == 0, ok, r)
        return json.loads(r.stdout)

    def test_hold_and_every_polite_end(self):
        for sig in (signal.SIGTERM, signal.SIGINT):
            p = self.start()
            self.until(lambda: self.status() == 'Unknown')
            self.until(lambda: self.tool('get')['state'] == 'holding')
            p.send_signal(sig)
            self.assertEqual(p.wait(10), 0)
            self.assertEqual(self.status(), 'Charging')

    def test_it_holds_under_each_name_of_the_battery(self):
        """r21 calls it qcom-battery on both phones; with the kernel after it, it is bq27541-0 (OnePlus 7) and bq27411-0 (7T)."""
        for name in ('bq27541-0', 'bq27411-0'):
            shutil.rmtree(self.d + '/sys/qcom-battery', True)
            for f, v in {'type': 'Battery', 'capacity': '85', 'voltage_now': '4000000'}.items():
                self.put('sys/%s/%s' % (name, f), v)
            p = self.start()
            self.until(lambda: self.status() == 'Unknown')
            p.terminate()
            p.wait(10)
            self.assertEqual(self.status(), 'Charging')
            shutil.rmtree(self.d + '/sys/' + name)

    def test_a_crash_inside_puts_charging_back(self):
        p = self.start()
        self.until(lambda: self.status() == 'Unknown')
        shutil.rmtree(self.d + '/sys/qcom-battery')
        # only the tick notices, 4 min later; a stop must still switch it on with no battery to read
        p.terminate()
        p.wait(10)
        self.assertEqual(self.status(), 'Charging')

    def test_kill_9_then_the_stop_hook(self):
        p = self.start()
        self.until(lambda: self.status() == 'Unknown')
        p.kill()
        p.wait()
        self.assertEqual(self.status(), 'Unknown', 'nothing in the process can help here')
        with open(HERE + '/vendor/systemd/system/omamobile-sm8150-charge-limit.service') as f:
            unit = f.read()
        hook = next(l for l in unit.splitlines() if l.startswith('ExecStopPost='))
        script = hook.split("-c '", 1)[1].rstrip("'").replace('/sys/class/power_supply', self.d + '/sys')
        self.assertIn(self.d, script)
        subprocess.run(['/bin/sh', '-c', script], check=True)
        self.assertEqual(self.status(), 'Charging')

    def test_bad_limits_mean_no_limit(self):
        for bad in ('', 'junk', '0', '20', '49', '96', '100', '-80', '80 90', '8e1'):
            self.put('etc/omamobile/charge-limit', bad)
            self.put('sys/pm8150b-charger/status', 'Unknown')
            p = self.start()
            self.assertEqual(p.wait(10), 0, bad)
            self.assertEqual(self.status(), 'Charging', bad)
            self.assertEqual(self.tool('get')['limit'], 100, bad)

    def test_junk_level_never_holds(self):
        for bad in ('', 'junk', '-5', '180', '8 5'):
            self.put('sys/qcom-battery/capacity', bad)
            p = self.start()
            time.sleep(4.5)
            self.assertEqual(self.status(), 'Charging', bad)
            p.terminate()
            p.wait(10)

    def test_no_charger(self):
        shutil.rmtree(self.d + '/sys/pm8150b-charger')
        p = self.start()
        time.sleep(1)
        self.assertIsNone(p.poll())
        p.terminate()
        p.wait(10)

    def test_the_inhibitor_goes_with_it(self):
        self.put('sys/qcom-battery/capacity', '60')
        p = self.start()
        self.until(lambda: os.path.exists(self.d + '/inhibited'))
        kids = subprocess.run(['pgrep', '-P', str(p.pid)], capture_output=True, text=True).stdout.split()
        self.assertEqual(len(kids), 1)
        self.assertTrue(self.alive(kids[0]))
        p.terminate()
        p.wait(10)
        self.assertEqual(self.alive(kids[0]), [])

    def test_the_inhibitor_goes_after_kill_9_too(self):
        self.put('sys/qcom-battery/capacity', '60')
        p = self.start()
        self.until(lambda: os.path.exists(self.d + '/inhibited'))
        kids = subprocess.run(['pgrep', '-P', str(p.pid)], capture_output=True, text=True).stdout.split()
        self.assertTrue(self.alive(kids[0]))
        p.kill()
        p.wait()
        self.until(lambda: not self.alive(kids[0]), 25)

    def test_the_command(self):
        os.unlink(self.d + '/etc/omamobile/charge-limit')
        self.assertEqual(self.tool('get'), {'available': True, 'limit': 100, 'state': 'off', 'once': False, 'note': ''})
        self.assertEqual(self.tool('once', 'get'), {'available': False})
        self.tool('once', 'on', ok=False)
        self.assertEqual(self.tool('set', '80')['limit'], 80)
        for bad in ('45', '81', '105', 'junk', ''):
            self.tool('set', bad, ok=False)
        self.assertEqual(self.tool('get')['limit'], 80)
        self.assertEqual(self.tool('get')['state'], 'fault')   # set, but no service: says so, and it charges
        self.assertEqual(self.tool('once', 'on'), {'available': True, 'on': True})
        self.assertTrue(self.tool('get')['once'])
        self.assertEqual(self.tool('once', 'off'), {'available': True, 'on': False})
        self.tool('once', 'on')
        self.assertEqual(self.tool('set', '100')['limit'], 100)
        self.assertEqual(sorted(os.listdir(self.d + '/etc/omamobile')), [])

    def test_state_and_command_agree(self):
        p = self.start()
        self.until(lambda: self.tool('get')['state'] == 'holding')
        self.assertEqual(self.tool('get'), {'available': True, 'limit': 80, 'resume': 75, 'state': 'holding', 'once': False,
                                            'note': 'Holding on purpose: it reached 80 %. Charges again at 75 %.'})
        p.terminate()


if __name__ == '__main__':
    unittest.main()
