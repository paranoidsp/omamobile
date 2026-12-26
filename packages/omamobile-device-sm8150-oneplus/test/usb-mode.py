#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-sm8150-usb-mode against a fake USB port: a scratch configfs, a thread that does what the kernel and the
computer do when the port is bound, and systemctl, ip, ping, tailscale and ufw as small scripts. What matters most: the
network card is there in every mode but charging, charging never cuts the only way in, and nothing outlives a restart."""
import os
import shutil
import signal
import subprocess
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = HERE + '/bin/omamobile-sm8150-usb-mode'
GADGET = HERE + '/libexec/usb-gadget'
UDC = 'a600000.usb'
CONSOLE, WATCH = 'omamobile-sm8150-usb-console.service', 'omamobile-sm8150-usb-charging.service'

STUBS = {
    # units are files in $F/active; a file in $F/broken makes one refuse to start
    'systemctl': '''echo "$*" >>"$F/calls"; verb=$1; shift; while [ "${1#-}" != "$1" ]; do shift; done
case $verb in
is-active) [ -e "$F/active/$1" ] ;;
is-enabled) cat "$F/enabled/$1" 2>/dev/null || { echo not-found; exit 1; } ;;
start) [ ! -e "$F/broken/$1" ] || exit 1; [ ! -e "$F/active/$1" ] || exit 0
  case $1 in *usb-charging*) [ -e "$F/ending" ] || : >"$F/active/$1"
    setsid "$F/watcher.sh" 9>&- >/dev/null 2>>"$F/watchlog" </dev/null & ;; *) : >"$F/active/$1" ;; esac ;;
stop) case $1 in *usb-charging*) kill "$(cat "$F/watcher.pid")" ;; *) rm -f "$F/active/$1" ;; esac ;;
esac''',
    'ip': '''case "$*" in *"addr show dev usb0"*) cat "$F/usb0addr" 2>/dev/null ;; *"route show default"*) cat "$F/routes" 2>/dev/null ;; esac''',
    'ping': '[ -e "$F/router" ]',
    'tailscale': 'cat "$F/tailscale" 2>/dev/null || exit 1',
    'logger': 'echo "$*" >>"$F/log"',
    'ufw': 'cat "$F/ufw" 2>/dev/null || echo "Status: inactive"',
}


class Port(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp(prefix='usb-mode-')
        self.addCleanup(shutil.rmtree, self.d, True)
        for p in ('active', 'enabled', 'broken', 'bin', 'cfs', 'udc/' + UDC, 'net/wlan0/wireless'):
            os.makedirs(f'{self.d}/{p}')
        for name, body in STUBS.items():
            self.put('bin/' + name, '#!/bin/sh\n' + body + '\n')
            os.chmod(f'{self.d}/bin/{name}', 0o755)
        self.put('cgroup', '0::/user.slice/app.slice/settings.service\n')
        self.put('root.sh', f'#!/bin/sh\necho "$*" >>"$F/root"\n[ "$1" = usb_mode ] && exec "{TOOL}" set "$2"\n')
        os.chmod(self.d + '/root.sh', 0o755)
        # the watcher's unit for real: the program, and what systemd runs once it has ended, however
        self.put('watcher.sh', f'#!/bin/sh\nwhile [ -e "$F/ending" ]; do sleep 0.05; done\n: >"$F/active/{WATCH}"\n'
                 f'"{TOOL}" watch & echo $! >"$F/watcher.pid"; wait $!\n: >"$F/ending"; rm -f "$F/active/{WATCH}"\n'
                 f'sleep 0.3; "{TOOL}" unwatched\nrm -f "$F/ending"\n')
        os.chmod(self.d + '/watcher.sh', 0o755)
        self.addCleanup(self.end_watcher)
        self.env = dict(os.environ, F=self.d, PATH=f'{self.d}/bin:' + os.environ['PATH'],
                        OMAMOBILE_USB_CONFIGFS=self.d + '/cfs', OMAMOBILE_UDC_CLASS=self.d + '/udc',
                        OMAMOBILE_USB_NET=self.d + '/net', OMAMOBILE_USB_TTY=self.d + '/ttyGS0',
                        OMAMOBILE_USB_LOCK=self.d + '/lock', OMAMOBILE_USB_CGROUP=self.d + '/cgroup',
                        OMAMOBILE_USB_ROOT_SH=self.d + '/root.sh', OMAMOBILE_USB_WAIT='2',
                        OMAMOBILE_USB_TICK='0.1', OMAMOBILE_USB_LOOK='2',
                        OMAMOBILE_USB_MARK=self.d + '/mark', OMAMOBILE_UDC_WAIT='1')
        self.computer = True       # a computer is on the cable
        self.refuses = None        # a function name that keeps the computer from seeing the phone
        self.stop = threading.Event()
        self.ssh(True)
        self.start_phone()
        self.fresh = self.written()
        self.kernel = threading.Thread(target=self.kernel_loop, daemon=True)
        self.kernel.start()
        self.addCleanup(self.kernel.join)
        self.addCleanup(self.stop.set)
        self.eventually(lambda: self.state() == 'configured')

    # --- the fake phone ---
    def end_watcher(self):
        # a watcher ends by itself when the port is on, or has nothing left to look at
        self.put('cfs/g1/UDC', UDC + '\n') if os.path.isdir(self.d + '/cfs/g1') else None
        for _ in range(200):
            if not self.watched():
                return
            time.sleep(0.05)

    def watched(self):
        return os.path.exists(f'{self.d}/active/{WATCH}') or os.path.exists(self.d + '/ending')

    def put(self, p, text):
        with open(f'{self.d}/{p}', 'w') as f:
            f.write(text)

    def get(self, p):
        try:
            with open(f'{self.d}/{p}') as f:
                return f.read().strip()
        except OSError:
            return ''

    def drop(self, p):
        try:
            os.unlink(f'{self.d}/{p}')
        except FileNotFoundError:
            pass

    @property
    def bound(self):
        return self.get('cfs/g1/UDC')

    def written(self):
        """Which write to the port was the last one. Off and on again changes it, however quickly, so nobody has to be looking"""
        s = os.stat(self.d + '/cfs/g1/UDC')
        return s.st_ino, s.st_mtime_ns

    def linked(self, fn):
        return os.path.islink(f'{self.d}/cfs/g1/configs/c.1/{fn}')

    def state(self):
        return self.get(f'udc/{UDC}/state')

    def kernel_loop(self):
        while not self.stop.is_set():
            now = bool(self.bound)
            seen = now and self.computer and not (self.refuses and self.linked(self.refuses))
            self.put(f'udc/{UDC}/state.new', 'configured\n' if seen else 'not attached\n')
            os.replace(f'{self.d}/udc/{UDC}/state.new', f'{self.d}/udc/{UDC}/state')
            if now:
                os.makedirs(self.d + '/net/usb0', exist_ok=True)
                self.put('usb0addr', '5: usb0 inet 172.16.42.1/24\n')
            if os.path.isdir(self.d + '/cfs/g1/functions/acm.GS0') and not os.path.exists(self.d + '/ttyGS0'):
                self.put('ttyGS0', '')
            time.sleep(0.01)

    def start_phone(self):
        """What a restart leaves: the kernel's configfs is empty and the units run anew."""
        shutil.rmtree(self.d + '/cfs')
        os.mkdir(self.d + '/cfs')
        self.drop('active/' + CONSOLE)
        self.drop('mark')           # /run is empty after a restart
        self.boot_units()

    def boot_units(self):
        subprocess.run(['bash', GADGET], env=self.env, check=True, stdout=subprocess.DEVNULL)
        self.assertEqual(self.run_tool('boot').returncode, 0)

    def ssh(self, on, enabled='enabled'):
        self.put('enabled/sshd.service', enabled + '\n')
        self.put('active/sshd.service', '') if on else self.drop('active/sshd.service')

    def wifi(self, on=True):
        self.put('routes', 'default via 192.168.1.1 dev wlan0 proto dhcp metric 600\n')
        self.put('router', '') if on else self.drop('router')

    def tailnet(self, online=True, state='Running'):
        self.put('tailscale', '{"BackendState": "%s", "Self": {"Online": %s}}' % (state, str(online).lower()))

    def run_tool(self, *a, **kw):
        return subprocess.run([TOOL, *a], env=dict(self.env, **kw), capture_output=True, text=True, timeout=40)

    def mode(self):
        return self.run_tool('get').stdout.strip()

    def eventually(self, f, s=5):
        end = time.time() + s
        while not f():
            self.assertLess(time.time(), end, 'waited too long')
            time.sleep(0.02)

    def network_is_back(self):
        self.assertEqual(self.bound, UDC)
        self.assertTrue(self.linked('ncm.usb0'))
        self.assertFalse(self.linked('acm.GS0'))
        self.assertEqual(self.mode(), 'network')
        self.assertFalse(os.path.exists(f'{self.d}/active/{CONSOLE}'))

    # --- the modes ---
    def test_starts_as_network(self):
        self.network_is_back()

    def test_console_keeps_the_network_card(self):
        r = self.run_tool('set', 'console')
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.mode(), 'console')
        self.assertTrue(self.linked('ncm.usb0') and self.linked('acm.GS0'))
        self.assertEqual(self.bound, UDC)
        self.assertTrue(os.path.exists(f'{self.d}/active/{CONSOLE}'))
        r = self.run_tool('set', 'network')
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.network_is_back()
        # rmdir of the function hangs in the kernel while a login has the port open
        self.assertTrue(os.path.isdir(self.d + '/cfs/g1/functions/acm.GS0'))

    def test_console_twice_and_same_mode_again(self):
        for _ in range(2):
            self.assertEqual(self.run_tool('set', 'console').returncode, 0)
            self.assertEqual(self.run_tool('set', 'network').returncode, 0)
        written = self.written()
        self.assertNotEqual(written, self.fresh)
        self.assertEqual(self.run_tool('set', 'network').returncode, 0)
        time.sleep(0.1)
        self.assertEqual(self.written(), written, 'the same mode again leaves the port alone')

    def test_console_without_a_computer(self):
        self.computer = False
        self.eventually(lambda: self.state() != 'configured')
        self.assertEqual(self.run_tool('set', 'console').returncode, 0)
        self.assertEqual(self.mode(), 'console')

    def test_charging_and_back(self):
        self.wifi()
        r = self.run_tool('set', 'charging')
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((self.bound, self.mode()), ('', 'charging'))
        self.assertTrue(self.watched())
        self.assertEqual(self.run_tool('set', 'network').returncode, 0)
        self.network_is_back()
        self.eventually(lambda: not self.watched())

    def test_console_to_charging_to_console(self):
        self.tailnet()
        for m in ('console', 'charging', 'console'):
            r = self.run_tool('set', m)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertEqual(self.mode(), m)
        self.eventually(lambda: not self.watched())

    def test_wrong_mode(self):
        for a in (('set', 'off'), ('set', ''), ('ask', 'mtp')):
            self.assertEqual(self.run_tool(*a).returncode, 2)
        self.network_is_back()

    def test_phone_without_a_gadget(self):
        shutil.rmtree(self.d + '/cfs/g1')
        self.assertNotEqual(self.run_tool('get').returncode, 0)
        self.assertEqual(self.run_tool('boot').returncode, 0)

    # --- never the only way in ---
    def refused(self, word, **kw):
        for verb in ('ask', 'set'):
            r = self.run_tool(verb, 'charging', **kw)
            self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
            self.assertIn(word, r.stdout)
        time.sleep(0.05)
        self.assertEqual(self.written(), self.fresh, 'the port was never off')
        self.network_is_back()

    def test_charging_refused_with_nothing_else(self):
        self.refused('No Wi-Fi or Tailscale')

    def test_charging_refused_on_dead_wifi(self):
        self.wifi(False)
        self.refused('No Wi-Fi or Tailscale')

    def test_charging_refused_when_tailscale_is_offline(self):
        self.tailnet(online=False)
        self.refused('No Wi-Fi')
        self.tailnet(state='NeedsLogin')
        self.refused('No Wi-Fi')
        self.put('tailscale', 'not json')
        self.refused('No Wi-Fi')

    def test_charging_refused_when_only_mobile_data(self):
        os.makedirs(self.d + '/net/rmnet_data0')
        self.put('routes', 'default via 10.0.0.1 dev rmnet_data0\n')
        self.put('router', '')
        self.refused('No Wi-Fi')

    def test_a_route_over_the_cable_is_not_another_way(self):
        self.put('routes', 'default via 172.16.42.2 dev usb0\n')
        self.put('router', '')
        self.refused('No Wi-Fi')

    def test_charging_refused_when_ssh_died(self):
        self.wifi()
        self.ssh(False)
        self.refused("isn't running")
        self.ssh(False, enabled='')      # systemd gives no answer: in doubt, no
        self.refused("isn't running")

    def test_charging_allowed_when_remote_login_is_off(self):
        self.ssh(False, enabled='disabled')
        self.assertEqual(self.run_tool('ask', 'charging').returncode, 0)
        self.assertEqual(self.mode(), 'charging')

    def test_firewall(self):
        """Asked only as root (this test runs the function with the root check taken out)."""
        with open(TOOL) as f:
            body = f.read()
        self.assertEqual(body.count('  ((EUID)) && return 0\n'), 1)
        self.put('tool', body.replace('  ((EUID)) && return 0\n', ''))
        os.chmod(self.d + '/tool', 0o755)
        self.wifi()
        head = 'Status: active\n\nTo                         Action      From\n--                         ------      ----\n'
        for rules, ok in (('22/tcp on usb0             ALLOW       Anywhere\n', False),
                          ('22/tcp on wlan0            ALLOW       Anywhere\n', True),
                          ('22/tcp                     ALLOW       Anywhere\n', True),
                          ('22/tcp on wlan0            DENY        Anywhere\n', False),
                          ('22/tcp (v6) on wlan0       ALLOW       Anywhere (v6)\n', False),
                          ('2222/tcp on wlan0          ALLOW       Anywhere\n', False)):
            self.put('ufw', head + rules)
            r = subprocess.run([self.d + '/tool', 'way'], env=self.env, capture_output=True, text=True)
            self.assertEqual(r.returncode == 0, ok, rules + r.stdout)

    def test_charging_refused_without_its_watcher(self):
        self.wifi()
        self.put('broken/' + WATCH, '')
        self.assertEqual(self.run_tool('set', 'charging').returncode, 2)
        self.network_is_back()

    def test_the_cable_comes_back_when_the_other_way_is_lost(self):
        self.wifi()
        self.assertEqual(self.run_tool('set', 'charging').returncode, 0)
        time.sleep(1.5)
        self.assertEqual(self.mode(), 'charging', 'as long as Wi-Fi is there')
        self.wifi(False)
        self.eventually(lambda: not self.watched(), 15)
        self.network_is_back()

    # galadriel, 2026-12-23: two ways to have the port off with nobody to switch it on
    def killed(self, want, at):
        """`set want`, stopped where it calls the program `at` with the port off, and killed there with no chance to clean up"""
        real = shutil.which(at)
        self.put('bin/' + at, f'#!/bin/sh\nif [ -z "$(cat "$F/cfs/g1/UDC")" ]; then : >"$F/held"; exec sleep 60; fi\nexec {real} "$@"\n')
        os.chmod(f'{self.d}/bin/{at}', 0o755)
        p = subprocess.Popen([TOOL, 'set', want], env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        self.eventually(lambda: os.path.exists(self.d + '/held'), 10)
        self.assertEqual(self.bound, '')
        time.sleep(0.5)
        self.assertEqual(self.bound, '', 'the watcher leaves a switch alone that is still at work')
        self.drop('bin/' + at)
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()

    def test_a_switch_killed_with_the_port_off(self):
        self.wifi()                 # also with another way in: nobody asked for charging
        self.killed('console', 'mkdir')
        self.eventually(lambda: self.bound and not self.watched(), 10)
        self.network_is_back()

    def test_a_switch_back_killed_with_the_port_off(self):
        for before in ('console', 'charging'):
            self.wifi()
            self.assertEqual(self.run_tool('set', before).returncode, 0)
            self.drop('held')
            if before == 'console':
                self.killed('network', 'rm')
            else:
                self.killed('console', 'mkdir')
            self.eventually(lambda: self.bound and not self.watched(), 10)
            self.network_is_back()

    def test_the_watcher_is_stopped_or_killed(self):
        self.wifi()
        for sig in (signal.SIGTERM, signal.SIGKILL):
            self.assertEqual(self.run_tool('set', 'charging').returncode, 0)
            os.kill(int(self.get('watcher.pid')), sig)
            self.eventually(lambda: self.bound and not self.watched(), 10)
            self.network_is_back()

    def test_off_again_while_the_last_watcher_is_still_ending(self):
        self.wifi()
        for _ in range(3):
            self.assertEqual(self.run_tool('set', 'charging').returncode, 0)
            self.assertEqual(self.run_tool('set', 'network').returncode, 0)
            self.eventually(lambda: os.path.exists(self.d + '/ending'))

    def test_no_switch_without_the_watcher(self):
        self.wifi()
        self.put('broken/' + WATCH, '')
        for want in ('console', 'charging'):
            self.assertEqual(self.run_tool('set', want).returncode, 2)
            self.network_is_back()
        self.assertEqual(self.written(), self.fresh)

    def test_the_unit_puts_the_port_back_however_it_ends(self):
        with open(HERE + '/vendor/systemd/system/' + WATCH) as f:
            self.assertIn('\nExecStopPost=/usr/bin/omamobile-sm8150-usb-mode unwatched\n', f.read())

    def test_a_short_gap_is_forgiven(self):
        self.wifi()
        self.assertEqual(self.run_tool('set', 'charging').returncode, 0)
        # Wi-Fi answers every third time
        self.put('bin/ping', '#!/bin/sh\nn=$(cat "$F/n" 2>/dev/null || echo 0); echo $((n + 1)) >"$F/n"; [ $((n % 3)) = 2 ]\n')
        self.eventually(lambda: int(self.get('n') or 0) >= 7, 15)
        self.assertEqual(self.mode(), 'charging')

    # --- back to network when something goes wrong ---
    def test_back_when_the_computer_does_not_see_the_new_mode(self):
        self.refuses = 'acm.GS0'
        r = self.run_tool('set', 'console')
        self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
        self.assertIn('back to Network', r.stdout)
        self.network_is_back()
        self.eventually(lambda: self.state() == 'configured')

    def test_back_when_the_login_does_not_start(self):
        self.put('broken/' + CONSOLE, '')
        self.assertNotEqual(self.run_tool('set', 'console').returncode, 0)
        self.network_is_back()

    def test_back_when_interrupted(self):
        for sig in (signal.SIGTERM, signal.SIGINT):
            p = subprocess.Popen([TOOL, 'set', 'console'], env=dict(self.env, OMAMOBILE_USB_WAIT='30', OMAMOBILE_USB_TTY=self.d + '/never'),
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 preexec_fn=lambda: signal.signal(signal.SIGINT, signal.default_int_handler))
            self.eventually(lambda: self.linked('acm.GS0') and self.bound)
            self.assertIsNone(p.poll())     # no serial port, so it still waits when the signal comes, however late
            p.send_signal(sig)
            self.assertNotEqual(p.wait(timeout=15), 0)
            self.network_is_back()

    def test_a_hangup_does_not_stop_the_switch(self):
        """An SSH session over the cable hangs up in the middle of its own switch."""
        self.refuses = 'acm.GS0'
        p = subprocess.Popen([TOOL, 'set', 'console'], env=dict(self.env, OMAMOBILE_USB_WAIT='10'),
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.eventually(lambda: self.linked('acm.GS0') and self.bound)
        p.stdout.close()
        p.send_signal(signal.SIGHUP)
        self.refuses = None
        self.assertEqual(p.wait(timeout=15), 0)
        self.assertEqual(self.mode(), 'console')

    # --- restarts ---
    def test_every_restart_is_network(self):
        self.wifi()
        for m in ('console', 'charging'):
            self.assertEqual(self.run_tool('set', m).returncode, 0)
            self.start_phone()
            self.network_is_back()

    def test_a_restart_that_keeps_the_kernel_is_network(self):
        self.wifi()
        for m in ('console', 'charging'):
            self.assertEqual(self.run_tool('set', m).returncode, 0)
            self.drop('active/' + CONSOLE)
            self.boot_units()
            self.network_is_back()

    def test_settings_does_not_put_a_mode_back_at_session_start(self):
        self.wifi()
        self.put('cgroup', '0::/user.slice/user-1000.slice/user@1000.service/app.slice/omamobile-settings-restore.service\n')
        for m in ('console', 'charging'):
            self.assertEqual(self.run_tool('ask', m).returncode, 0)
        self.assertEqual(self.get('root'), '', 'root is not even asked')
        self.network_is_back()

    def test_ask_goes_through_the_root_helper(self):
        self.assertEqual(self.run_tool('ask', 'console').returncode, 0)
        self.assertEqual(self.get('root'), 'usb_mode console')
        self.assertEqual(self.mode(), 'console')

    def test_nothing_is_saved(self):
        """The tool names no file outside /run, /sys, /dev and /proc, and its units are never enabled."""
        with open(TOOL) as f:
            code = '\n'.join(l for l in f.read().splitlines() if not l.lstrip().startswith('#'))
        for word in ('/etc', '/var', 'HOME'):
            self.assertNotIn(word, code)
        for root, _, files in os.walk(HERE + '/vendor/systemd'):
            for u in (CONSOLE, WATCH):
                self.assertFalse(root.endswith('.wants') and u in files, u)


if __name__ == '__main__':
    unittest.main()
