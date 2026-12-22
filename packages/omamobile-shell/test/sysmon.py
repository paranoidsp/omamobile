# SPDX-License-Identifier: MIT
"""omamobile-sysmon (the system monitor's sampler) against a made-up /proc and
/sys tree (OMAMOBILE_SYSMON_ROOT): clusters named by size, rates from two
samples, hidden hardware left out, and the kill guard. Run by test/all."""
import importlib.machinery
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

HERE = Path(__file__).resolve().parent
TOOL = HERE.parent / 'bin' / 'omamobile-sysmon'


def load(root):
    os.environ['OMAMOBILE_SYSMON_ROOT'] = str(root)
    loader = importlib.machinery.SourceFileLoader('omamobile_sysmon', str(TOOL))
    spec = importlib.util.spec_from_loader('omamobile_sysmon', loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def put(root, rel, text):
    p = Path(root) / rel.lstrip('/')
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text)


def phone(root, busy=(100, 100, 100, 100, 100, 100, 100, 100), idle=1000):
    stat = 'cpu 0 0 0 0 0 0 0 0\n'
    for i, b in enumerate(busy):
        stat += 'cpu%d %d 0 0 %d 0 0 0 0\n' % (i, b, idle)
    put(root, '/proc/stat', stat)


class Sysmon(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        r = self.root
        for pol, cpus, cur, mx in (('policy0', '0 1 2 3', 1708800, 1785600), ('policy4', '4 5 6', 1497600, 2419200),
                                   ('policy7', '7', 2841600, 2841600)):
            d = '/sys/devices/system/cpu/cpufreq/' + pol
            put(r, d + '/related_cpus', cpus + '\n')
            put(r, d + '/scaling_cur_freq', '%d\n' % cur)
            put(r, d + '/cpuinfo_max_freq', '%d\n' % mx)
        phone(r)
        put(r, '/proc/meminfo', 'MemTotal: 8000000 kB\nMemAvailable: 2000000 kB\nCached: 100 kB\nSwapTotal: 4000000 kB\nSwapFree: 3000000 kB\n')
        put(r, '/sys/block/zram0/mm_stat', '4096000 1024000 1200000 0 1200000 0 0 0 0\n')
        put(r, '/sys/block/zram0/disksize', '4096000000\n')
        put(r, '/sys/class/devfreq/2c00000.gpu/name', '2c00000.gpu\n')
        put(r, '/sys/class/devfreq/2c00000.gpu/cur_freq', '257000000\n')
        put(r, '/sys/class/devfreq/2c00000.gpu/max_freq', '675000000\n')
        put(r, '/sys/class/devfreq/2c00000.gpu/device/power/runtime_active_time', '1000\n')
        for i, (typ, t) in enumerate((('cpu0-thermal', 46700), ('cpu4-top-thermal', 51000), ('gpu-top-thermal', 41300),
                                      ('qcom-battery', 24000), ('weird-thing', 99000), ('dead-zone', -274000))):
            put(r, '/sys/class/thermal/thermal_zone%d/type' % i, typ + '\n')
            put(r, '/sys/class/thermal/thermal_zone%d/temp' % i, '%d\n' % t)
        b = '/sys/class/power_supply/qcom-battery/'
        put(r, b + 'type', 'Battery\n')
        for k, v in (('capacity', 66), ('status', 'Discharging'), ('current_now', -140000), ('voltage_now', 3955312), ('temp', 240)):
            put(r, b + k, '%s\n' % v)
        put(r, '/sys/class/power_supply/usb/type', 'USB\n')
        put(r, '/proc/net/dev', 'Inter-|   Receive |  Transmit\n face |bytes packets errs drop fifo frame compressed multicast|bytes packets\n'
            '    lo: 1000 1 0 0 0 0 0 0 1000 1 0 0 0 0 0 0\n wlan0: 1000 1 0 0 0 0 0 0 500 1 0 0 0 0 0 0\n'
            'qmapmux0.0: 10 1 0 0 0 0 0 0 20 1 0 0 0 0 0 0\n tailscale0: 5 1 0 0 0 0 0 0 5 1 0 0 0 0 0 0\n rmnet_ipa0: 5 1 0 0 0 0 0 0 5 1 0 0 0 0 0 0\n')
        put(r, '/proc/loadavg', '0.87 0.77 0.34 2/697 6200\n')
        self.proc(100, 'chromium (tab)', 500, 2000)
        self.proc(200, 'quietd', 10, 100)
        put(r, '/proc/300/stat', '300 (kthreadd) S 2 0 0 0 0 0 0 0 0 0 5 5 0 0 20 0 1 0 1 0 0 0 0\n')
        self.mod = load(r)

    def tearDown(self):
        os.environ.pop('OMAMOBILE_SYSMON_ROOT', None)
        self.tmp.cleanup()

    def proc(self, pid, comm, ticks, rss_pages):
        # fields after the comm: state ppid ... utime(14) stime(15) ... rss(24)
        f = ['S', '1'] + ['0'] * 9 + [str(ticks), '0'] + ['0'] * 8 + [str(rss_pages)]
        put(self.root, '/proc/%d/stat' % pid, '%d (%s) %s\n' % (pid, comm, ' '.join(f)))

    def two(self):
        s = self.mod.Sampler()
        s.sample()
        phone(self.root, busy=(150, 150, 150, 150, 200, 200, 200, 1100), idle=1000)
        put(self.root, '/sys/class/devfreq/2c00000.gpu/device/power/runtime_active_time', '2000\n')
        put(self.root, '/proc/net/dev', Path(self.root, 'proc/net/dev').read_text().replace('wlan0: 1000', 'wlan0: 201000'))
        self.proc(100, 'chromium (tab)', 700, 2000)
        s.t = time.monotonic() - 2.0  # as if two seconds passed, however busy this machine is
        return s.sample()

    def test_clusters(self):
        out = self.two()
        cl = out['cpu']['clusters']
        self.assertEqual([c['name'] for c in cl], ['Little', 'Big', 'Prime'])
        self.assertEqual([len(c['cpus']) for c in cl], [4, 3, 1])
        self.assertEqual(cl[0]['khz'], 1708800)
        # little: busy +50 of +50+0 idle ticks per core -> 100%; prime: +1000 busy, 0 idle
        self.assertEqual(cl[2]['pct'], 100.0)
        self.assertEqual(out['cpu']['load'], [0.87, 0.77, 0.34])

    def test_memory(self):
        m = self.two()['mem']
        self.assertEqual(m['used_kb'], 6000000)
        self.assertEqual(m['swap_used_kb'], 1000000)
        self.assertEqual(m['zram']['orig_kb'], 4000)
        self.assertEqual(m['zram']['used_kb'], 1171)

    def test_gpu_battery_thermal(self):
        out = self.two()
        self.assertEqual(out['gpu']['hz'], 257000000)
        self.assertAlmostEqual(out['gpu']['busy_pct'], 50.0, delta=1)  # 1000 ms active in 2 s
        self.assertEqual(out['battery']['capacity'], 66)
        self.assertEqual(out['battery']['current_ma'], 140.0)
        self.assertEqual(out['battery']['power_w'], 0.55)
        self.assertEqual(out['battery']['temp_c'], 24.0)
        names = {t['name']: t for t in out['thermal']}
        self.assertEqual(names['CPU']['c'], 51.0)
        self.assertEqual(names['CPU']['zone'], 'cpu4-top-thermal')
        self.assertIn('GPU', names)
        self.assertIn('Battery', names)
        self.assertNotIn('weird-thing', [t['zone'] for t in out['thermal']])
        self.assertNotIn('dead-zone', [t['zone'] for t in out['thermal']])

    def test_the_7t_battery_temperature_is_not_shown(self):
        put(self.tmp.name, '/proc/device-tree/compatible', 'oneplus,hotdogb\0qcom,sm8150\0')
        self.assertIsNone(self.two()['battery']['temp_c'])

    def test_network(self):
        net = {n['name']: n for n in self.two()['net']}
        self.assertEqual(sorted(net), ['qmapmux0.0', 'wlan0'])
        self.assertEqual(net['wlan0']['kind'], 'wifi')
        self.assertAlmostEqual(net['wlan0']['rx_bps'], 100000, delta=500)
        self.assertEqual(net['qmapmux0.0']['kind'], 'cell')

    def test_processes(self):
        out = self.two()
        names = [p['name'] for p in out['procs']]
        self.assertEqual(names[0], 'chromium (tab)')  # parens in comm
        self.assertNotIn('kthreadd', names)
        self.assertAlmostEqual(out['procs'][0]['cpu_pct'], 100.0, delta=1)  # 200 ticks / (2 s * 100)
        self.assertEqual(out['procs'][0]['rss_kb'], 2000 * self.mod.PAGE // 1024)

    def test_missing_hardware(self):
        r = tempfile.TemporaryDirectory()
        put(r.name, '/proc/stat', 'cpu  1 0 0 1 0 0 0 0\ncpu0 1 0 0 1 0 0 0 0\n')
        mod = load(r.name)
        out = mod.Sampler().sample()
        self.assertIsNone(out['gpu'])
        self.assertIsNone(out['battery'])
        self.assertIsNone(out['mem'])
        self.assertEqual(out['thermal'], [])
        self.assertEqual(out['net'], [])
        self.assertEqual(out['cpu']['clusters'][0]['name'], 'CPU')
        self.assertIsNone(out['cpu']['load'])
        r.cleanup()
        os.environ['OMAMOBILE_SYSMON_ROOT'] = self.root

    def test_kill_guard(self):
        for argv in (['kill'], ['kill', 'x'], ['kill', '1'], ['kill', '0'], ['kill', '-9']):
            r = subprocess.run([sys.executable, str(TOOL)] + argv, capture_output=True, text=True,
                               env=dict(os.environ, OMAMOBILE_SYSMON_ROOT=self.root))
            self.assertNotEqual(r.returncode, 0, argv)
        # a process of ours is signalled; a missing one is refused
        real = {k: v for k, v in os.environ.items() if k != 'OMAMOBILE_SYSMON_ROOT'}
        p = subprocess.Popen(['sleep', '30'])
        try:
            r = subprocess.run([sys.executable, str(TOOL), 'kill', str(p.pid)], capture_output=True, text=True, env=real)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(p.wait(timeout=5), -15)
        finally:
            p.kill()
        r = subprocess.run([sys.executable, str(TOOL), 'kill', '4194000'], capture_output=True, text=True, env=real)
        self.assertEqual(r.returncode, 1)

    def test_battery_direction_with_right_and_wrong_status(self):
        b = '/sys/class/power_supply/qcom-battery/'
        # (status, current, cable) -> (shown status, signed mA). Kernels up to r17 swap the status when the charger's is unknown.
        for status, ua, cable, want in (('Discharging', -400000, 0, ('Discharging', -400)), ('Charging', -400000, 0, ('Discharging', -400)),
                                        ('Charging', 1500000, 1, ('Charging', 1500)), ('Discharging', 1500000, 1, ('Charging', 1500)),
                                        ('Charging', -134000, 1, ('Discharging', -134)), ('Full', 0, 1, ('Full', 0))):
            put(self.root, b + 'status', status + '\n')
            put(self.root, b + 'current_now', '%d\n' % ua)
            put(self.root, '/sys/class/power_supply/usb/online', '%d\n' % cable)
            got = self.two()['battery']
            self.assertEqual((got['status'], got['flow_ma']), want)
            self.assertEqual(got['plugged'], bool(cable))


if __name__ == '__main__':
    unittest.main(verbosity=1)
