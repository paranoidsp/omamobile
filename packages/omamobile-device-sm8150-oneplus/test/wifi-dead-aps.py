#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""wifi-dead-aps: which access points it skips and when, from real kernel lines; then the real wpa_supplicant (in its own
namespaces, no radio) takes and drops the list. The second part skips where wpa_supplicant or user namespaces are missing."""
import importlib.machinery, importlib.util, os, shutil, subprocess, sys, tempfile, time, unittest
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('aps', os.path.join(here, '..', 'libexec', 'wifi-dead-aps'))
A = importlib.util.module_from_spec(importlib.util.spec_from_loader('aps', loader))
loader.exec_module(A)
A.log = lambda text: None
B2, B5, C2 = '02:00:00:00:24:01', '02:00:00:00:50:01', '02:00:00:00:24:02'


class Lines(unittest.TestCase):
    def setUp(self):
        self.said = []
        self.a = A.Aps(lambda dev, aps: self.said.append(set(aps)))

    def feed(self, now, *lines):
        for x in lines:
            self.a.line('wlan0: ' + x, now)
        return self.a.tick(now)

    def hop(self, now, bad, good=B5):
        return self.feed(now, 'disconnect from AP %s for new auth to %s' % (good, bad), 'authenticate with %s (local address=02:00:00:00:00:99)' % bad,
                         'association with %s timed out' % bad, 'RX AssocResp from %s (capab=0x411 status=0 aid=2)' % good, 'associated')

    def test_three_timeouts_then_ignored(self):
        self.hop(0, B2); self.hop(40, B2)
        self.assertEqual(self.said, [])
        self.hop(80, B2)
        self.assertEqual(self.said, [{B2}])

    def test_told_again_on_a_new_connection(self):
        for t in (0, 40, 80):
            self.hop(t, B2)
        self.feed(200, 'deauthenticating from %s by local choice (Reason: 3=DEAUTH_LEAVING)' % B5, 'RX AssocResp from %s (capab=0x411 status=0 aid=1)' % B5, 'associated')
        self.assertEqual(self.said, [{B2}, {B2}])

    def test_one_that_let_us_in_is_never_ignored(self):
        for t in (0, 40, 80, 120):
            self.feed(t, 'association with %s timed out' % B2)
        self.feed(130, 'RX ReassocResp from %s (capab=0x411 status=0 aid=2)' % B2, 'associated')
        for t in (140, 150, 160, 170):
            self.feed(t, 'association with %s timed out' % B2)
        self.assertNotIn(B2, self.a.dead(170))

    def test_a_refusal_is_not_an_entry(self):
        for t in (0, 40, 80):
            self.feed(t, 'association with %s timed out' % B2)
        self.feed(90, 'RX AssocResp from %s (capab=0x411 status=17 aid=0)' % B2)
        self.assertEqual(self.a.dead(90), {B2})

    def test_switching_by_hand_is_not_a_timeout(self):
        for t in range(0, 200, 20):     # Wi-Fi off, or another network picked, while it was joining
            self.feed(t, 'authenticate with %s (local address=02:00:00:00:00:99)' % B2, 'aborting authentication with %s by local choice (Reason: 3=DEAUTH_LEAVING)' % B2,
                      'aborting association with %s by local choice (Reason: 3=DEAUTH_LEAVING)' % B2)
        self.assertEqual((self.a.dead(200), self.said), (set(), []))

    def test_emptied_when_the_link_is_gone(self):
        for t in (0, 40, 80):
            self.hop(t, B2)
        self.assertEqual(self.feed(100, 'Connection to AP %s lost' % B5), A.NO_LINK)
        self.a.tick(104)
        self.assertEqual(self.said, [{B2}])
        self.a.tick(105)
        self.assertEqual(self.said, [{B2}, set()])

    def test_a_quick_move_does_not_empty_it(self):
        for t in (0, 40, 80):
            self.hop(t, B2)
        self.feed(100, 'disconnect from AP %s for new auth to %s' % (B5, C2))
        self.feed(103, 'RX AssocResp from %s (capab=0x411 status=0 aid=2)' % C2, 'associated')
        self.assertNotIn(set(), self.said)

    def test_forgotten_after_an_hour(self):
        for t in (0, 40, 80):
            self.hop(t, B2)
        self.a.tick(80 + A.KEEP)
        self.assertEqual(self.said, [{B2}, set()])

    def test_nothing_to_do_costs_nothing(self):
        self.assertIsNone(self.feed(0, 'RX AssocResp from %s (capab=0x411 status=0 aid=2)' % B5, 'associated'))
        self.assertIsNone(self.feed(1, 'send auth to %s (try 1/3)' % B5, 'authenticated'))
        self.assertEqual(self.said, [])


class Refused(unittest.TestCase):
    def setUp(self):
        self.asked, self.worth = [], True
        self.a = A.Aps(lambda dev, aps: None, lambda dev, ap: self.worth and not self.asked.append(ap))

    def refuse(self, now, status=33):
        for x in ('disconnect from AP %s for new auth to %s' % (B5, B2), '%s denied authentication (status %d)' % (B2, status),
                  'RX AssocResp from %s (capab=0x411 status=0 aid=2)' % B5, 'associated'):
            self.a.line('wlan0: ' + x, now)
        return self.a.tick(now)

    def test_asked_again_after_3_s_until_it_lets_us_in(self):
        self.assertEqual(self.refuse(0), A.AGAIN)
        self.a.tick(3); self.refuse(4); self.a.tick(7)
        self.assertEqual(self.asked, [B2, B2])
        self.a.line('wlan0: RX AssocResp from %s (capab=0x411 status=0 aid=2)' % B2, 8)
        self.a.line('wlan0: associated', 8)
        self.assertIsNone(self.a.tick(60))
        self.assertEqual(len(self.asked), 2)

    def test_three_times_then_rest(self):
        for t in range(0, 60, 5):
            self.refuse(t); self.a.tick(t + 3)
        self.assertEqual(len(self.asked), A.TRIES)
        self.refuse(A.REST + 1); self.a.tick(A.REST + 4)
        self.assertEqual(len(self.asked), A.TRIES + 1)

    def test_not_for_other_refusals_or_a_good_link(self):
        self.refuse(0, status=1); self.a.tick(10)
        self.worth = False
        self.refuse(20); self.a.tick(23)
        self.assertEqual(self.asked, [])

    def test_not_after_switching_by_hand_or_without_a_link(self):
        self.refuse(0)
        self.a.line('wlan0: deauthenticating from %s by local choice (Reason: 3=DEAUTH_LEAVING)' % B5, 1)
        self.a.line('wlan0: associated', 2); self.a.tick(9)
        self.refuse(20)
        self.a.line('wlan0: Connection to AP %s lost' % B5, 21); self.a.tick(24)
        self.assertEqual(self.asked, [])


BUS = '''<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow own="*"/><allow send_type="method_call"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>'''


def real():
    run = lambda *a: subprocess.run(a, check=True, capture_output=True, text=True).stdout
    run('mount', '-t', 'tmpfs', 't', '/run')
    os.mkdir('/run/dbus')
    open('/run/bus.conf', 'w').write(BUS)
    procs = [subprocess.Popen(['dbus-daemon', '--config-file=/run/bus.conf', '--nofork', '--nopidfile'])]
    try:
        for _ in range(50):
            if os.path.exists('/run/dbus/system_bus_socket'):
                break
            time.sleep(.1)
        run('ip', 'link', 'add', 'wlan0', 'type', 'dummy')
        procs.append(subprocess.Popen(['wpa_supplicant', '-u'], stdout=subprocess.DEVNULL))
        b = lambda *a: run('busctl', '--system', *a)
        for _ in range(50):
            if subprocess.run(['busctl', '--system', 'status', A.WPA], capture_output=True).returncode == 0:
                break
            time.sleep(.1)
        iface = b('call', A.WPA, '/fi/w1/wpa_supplicant1', A.WPA, 'CreateInterface', 'a{sv}', '2', 'Ifname', 's', 'wlan0', 'Driver', 's', 'wired').split('"')[1]
        net = b('call', A.WPA, iface, A.WPA + '.Interface', 'AddNetwork', 'a{sv}', '2', 'ssid', 's', 'test', 'key_mgmt', 's', 'NONE').split('"')[1]
        w = A.Wpa()
        w.network['wlan0'] = net        # CurrentNetwork needs a radio
        got = lambda: b('get-property', A.WPA, net, A.WPA + '.Network', 'Properties')
        w('wlan0', {B2, C2})
        assert B2 in got() and C2 in got(), 'not taken: ' + got()
        w('wlan0', set())
        assert B2 not in got(), 'not emptied: ' + got()
        print('ok - wifi-dead-aps: wpa_supplicant takes and drops the list')
    finally:
        for p in procs:
            p.kill()


if __name__ == '__main__':
    if sys.argv[1:] == ['real']:
        real()
        sys.exit()
    ns = ['unshare', '-Urnm', '--pid', '--fork', '--mount-proc', '--kill-child']
    if all(shutil.which(c) for c in ('wpa_supplicant', 'dbus-daemon', 'busctl', 'unshare', 'ip')) and subprocess.run(ns + ['true'], capture_output=True).returncode == 0:
        subprocess.run(ns + [sys.executable, '-B', os.path.abspath(__file__), 'real'], check=True, timeout=60)
    else:
        print('skip - wifi-dead-aps: no wpa_supplicant or user namespaces')
    unittest.main()
