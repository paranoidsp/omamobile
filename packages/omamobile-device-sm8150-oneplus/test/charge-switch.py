#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""charge-limit and the 7T's charge-heat, both for real, on one fake charger: the input is off while either wants it off,
and on as soon as neither does, whichever of them stops or dies, and in whichever order."""
import json, os, re, shutil, signal, subprocess, sys, tempfile, threading, time, unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIMIT, HEAT = HERE + '/libexec/charge-limit', HERE + '/../omamobile-device-hotdogb/libexec/charge-heat'
UNITS = {'limit': HERE + '/vendor/systemd/system/omamobile-sm8150-charge-limit.service',
         'heat': HERE + '/../omamobile-device-hotdogb/vendor/systemd/system/omamobile-hotdogb-charge-heat.service'}


class Both(unittest.TestCase):
    def setUp(self):
        self.d = d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, d, True)
        for x in ('pm8150b-charger', 'other-battery', 'mouse', 'run-limit', 'run-heat', 'locks', 'bin', 'etc/omamobile'):
            os.makedirs(d + '/' + x)
        for f, v in {'pm8150b-charger/status': 'Charging', 'pm8150b-charger/online': '1', 'pm8150b-charger/current_max': '1500000',
                     'pm8150b-charger/usb_type': '[DCP]', 'other-battery/type': 'Battery', 'other-battery/capacity': '85',
                     'other-battery/voltage_now': '4000000', 'mouse/type': 'Battery', 'mouse/scope': 'Device',
                     'mouse/capacity': '10', 'etc/omamobile/charge-limit': '80'}.items():
            self.put(f, v)
        self.put('bin/systemd-inhibit', '#!/bin/sh\nwhile case $1 in --*) ;; *) false ;; esac; do shift; done\nexec "$@"')
        os.chmod(d + '/bin/systemd-inhibit', 0o755)
        # quick looks; the decisions are the same
        self.prog = {}
        for name, src, subs in (('limit', LIMIT, {r'CHARGE_TICK, HOLD_TICK, RETRY = .*': 'CHARGE_TICK, HOLD_TICK, RETRY = 1, 1, 1'}),
                                ('heat', HEAT, {r'TICK, RETRY, SETTLE, SETTLE_TICK = \S+ \S+ \S+ \S+': 'TICK, RETRY, SETTLE, SETTLE_TICK = 1, 1, 2, 1',
                                                r'LIMIT_TICK = \d+': 'LIMIT_TICK = 1'})):
            with open(src) as f: text = f.read()
            for a, b in subs.items():
                text, n = re.subn(a, b, text, count=1)
                assert n == 1, a
            self.prog[name] = d + '/' + name
            with open(d + '/' + name, 'w') as f: f.write(text)
        self.run = {}
        self.stopped = False
        t = threading.Thread(target=self.charger, daemon=True); t.start()
        self.addCleanup(t.join); self.addCleanup(setattr, self, 'stopped', True)

    def charger(self):
        while not self.stopped:         # with the input off, online reads 0
            want = '0' if self.get('pm8150b-charger/status') == 'Unknown' else '1'
            if self.get('pm8150b-charger/online') != want: self.put('pm8150b-charger/online', want)
            time.sleep(0.05)

    def put(self, f, v):
        with open(self.d + '/' + f + '.t', 'w') as h: h.write(v + '\n')
        os.replace(self.d + '/' + f + '.t', self.d + '/' + f)

    def get(self, f):
        text = ''
        for _ in range(20):             # empty between a program's open and its write; sysfs has no such moment
            try:
                with open(self.d + '/' + f) as h: text = h.read().strip()
            except OSError: return ''
            if text: break
            time.sleep(0.005)
        return text

    def start(self, name):
        d = self.d
        env = dict(os.environ, BATTERY_SYSFS=d, CHARGE_LOCKS=d + '/locks', CHARGE_LIMIT_RUN=d + '/run-limit', CHARGE_HEAT_RUN=d + '/run-heat',
                   OMAMOBILE_ETC=d + '/etc', CHARGE_HEAT_NOTICES=d + '/notices', PATH=d + '/bin:' + os.environ['PATH'])
        env.pop('NOTIFY_SOCKET', None)
        self.run[name] = subprocess.Popen([sys.executable, self.prog[name]], env=env, stdout=subprocess.DEVNULL)
        self.addCleanup(self.end, name, signal.SIGKILL, False)

    def end(self, name, sig, hook=True):
        p = self.run[name]
        if p.poll() is None: p.send_signal(sig)
        p.wait(20)
        if hook:                        # the unit's ExecStopPost, as shipped
            with open(UNITS[name]) as f: line = re.search(r"^ExecStopPost=/bin/sh -c '(.*)'$", f.read(), re.M).group(1)
            line = line.replace('$$', '$').replace('/sys/class/power_supply', self.d).replace('/run/omamobile-charge/', self.d + '/locks/')
            subprocess.run(['sh', '-c', line], timeout=20)

    def is_(self, want, stays=3):
        end = time.monotonic() + 30
        while self.get('pm8150b-charger/status') != want and time.monotonic() < end: time.sleep(0.05)
        end = time.monotonic() + stays
        while time.monotonic() < end:
            self.assertEqual(self.get('pm8150b-charger/status'), want, self.get('run-limit/state.json') + self.get('run-heat/state.json'))
            time.sleep(0.02)

    def temp(self, v): self.put('run-heat/simulate', v)
    def level(self, v): self.put('other-battery/capacity', v)

    def both_off(self):
        """Both run; the guard holds the input off."""
        self.temp('30'); self.start('heat'); self.start('limit')
        self.is_('Unknown')             # the limit
        self.level('70'); self.is_('Charging')
        self.temp('46'); self.is_('Unknown')

    def test_limit_then_guard(self):
        self.both_off()
        self.level('85'); self.is_('Unknown')
        self.temp('40')
        end = time.monotonic() + 30     # the guard lets go, the limit looks, holds
        while '"holding"' not in self.get('run-limit/state.json') and time.monotonic() < end: time.sleep(0.1)
        self.is_('Unknown')
        self.level('70'); self.is_('Charging')

    def test_guard_stops_or_dies_the_limit_goes_on(self):
        for sig in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(sig=sig):
                self.temp('30'); self.level('85')
                self.start('heat'); self.start('limit'); self.is_('Unknown')
                self.end('heat', sig); self.is_('Unknown')
                self.level('70'); self.is_('Charging')
                self.end('limit', signal.SIGKILL)

    def test_limit_stops_or_dies_the_guard_goes_on(self):
        for sig in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(sig=sig):
                self.level('70'); self.temp('46')
                self.start('heat'); self.start('limit'); self.is_('Unknown')
                self.end('limit', sig); self.is_('Unknown')
                self.temp('41'); self.is_('Charging')
                self.end('heat', signal.SIGKILL)

    def test_what_settings_shows(self):
        def get(limit):
            self.put('etc/omamobile/charge-limit', limit)
            env = dict(os.environ, OMAMOBILE_ETC=self.d + '/etc', CHARGE_LIMIT_RUN=self.d + '/run-limit', CHARGE_HEAT_RUN=self.d + '/run-heat')
            return json.loads(subprocess.run([HERE + '/bin/omamobile-sm8150-charge-limit', 'get'], env=env, capture_output=True, check=True).stdout)
        self.assertEqual(get('100')['note'], '')                          # no guard on this phone
        self.put('run-heat/state.json', json.dumps({'state': 'normal', 'note': ''}))
        self.assertTrue(get('100')['note'].startswith("Pauses when hot, that's normal."))
        self.put('run-limit/state.json', json.dumps({'state': 'charging', 'note': 'Charging to 80 %.'}))
        self.assertEqual(get('80')['note'], "Charging to 80 %. Pauses when hot, that's normal.")
        self.put('run-heat/state.json', json.dumps({'state': 'hot', 'note': 'Not charging: hot (46 °C).'}, ensure_ascii=False))
        self.assertEqual((get('80')['note'], get('100')['note']), ('Not charging: hot (46 °C).',) * 2)

    def test_both_die(self):
        self.level('85'); self.temp('46')
        self.start('heat'); self.start('limit'); self.is_('Unknown')
        self.end('limit', signal.SIGKILL); self.end('heat', signal.SIGKILL)
        self.is_('Charging')


if __name__ == '__main__':
    unittest.main()
