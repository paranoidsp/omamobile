#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""wifi-dead-aps: which access points it skips and when, from real kernel lines; then the real wpa_supplicant (in its own
namespaces, no radio) takes and drops the list. The second part skips where wpa_supplicant or user namespaces are missing."""
import importlib.machinery, importlib.util, os, shutil, struct, subprocess, sys, tempfile, time, unittest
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


    def test_after_joining_the_first_page_comes_before_the_question(self):
        self.a.line('wlan0: deauthenticating from %s by local choice (Reason: 3=DEAUTH_LEAVING)' % B5, 100)       # Wi-Fi off
        for x in ('%s denied authentication (status 33)' % B2, 'RX AssocResp from %s (capab=0x411 status=0 aid=1)' % B5, 'associated'):
            self.a.line('wlan0: ' + x, 103)
        self.assertEqual(self.a.tick(106), 103 + A.SETTLE - 106)
        self.assertEqual(self.asked, [])
        self.a.tick(103 + A.SETTLE)
        self.assertEqual(self.asked, [B2])
        self.assertEqual(self.refuse(120), A.AGAIN)     # that was a move, not a new join: 3 s as before

    def test_switched_off_in_the_middle_of_a_move_is_a_new_join_too(self):
        self.a.line('wlan0: disconnect from AP %s for new auth to %s' % (B5, B2), 100)       # then Wi-Fi off and on: no line for that
        for x in ('%s denied authentication (status 33)' % B2, 'RX AssocResp from %s (capab=0x411 status=0 aid=1)' % B5, 'associated'):
            self.a.line('wlan0: ' + x, 107)
        self.assertEqual(self.a.tick(110), 107 + A.SETTLE - 110)


def question(xid, kind=1, source=bytes(4), to=b'\xff' * 4, ports=(68, 67)):
    body = bytes([1 if ports[0] == 68 else 2, 1, 6, 0]) + xid + bytes(228) + b'\x63\x82\x53\x63' + bytes([53, 1, kind, 255])
    udp = struct.pack('!HHHH', *ports, len(body) + 8, 0) + body
    return struct.pack('!BBHHHBBH', 0x45, 0, 20 + len(udp), 0, 0, 64, 17, 0) + source + to + udp


class Address(unittest.TestCase):
    ONE, TWO = b'\0\0\0\1', b'\0\0\0\2'

    def test_repeated_until_the_answer(self):
        q = A.Question()
        q.seen(question(self.ONE), 0)
        self.assertIsNone(q.due(.1))
        self.assertEqual(q.due(.2), question(self.ONE))
        self.assertIsNone(q.due(.3))
        q.seen(question(self.TWO, 2, b'\1' * 4, ports=(67, 68)), .35)      # an answer to somebody else
        self.assertEqual(q.due(.4), question(self.ONE))
        q.seen(question(self.ONE, 2, b'\1' * 4, ports=(67, 68)), .5)
        self.assertIsNone(q.due(.7))

    def test_ends_before_networkmanager_asks_again_itself(self):
        q = A.Question()
        q.seen(question(self.ONE), 0)
        sent = [t for t in range(1, 60) if q.due(t / 10 + .001)]
        self.assertEqual(len(sent), A.REPEATS)
        self.assertLess(sent[-1] / 10, 2)

    def test_a_renewal_and_noise_are_left_alone(self):
        for packet in (question(self.ONE, 3, b'\1' * 4, b'\2' * 4), b'', b'\x45' * 30, b'\x60' + bytes(300), question(self.ONE, ports=(5353, 5353))):
            q = A.Question()
            q.seen(packet, 0)
            self.assertIsNone(q.due(1))


WIRE = '''
import runpy, socket, sys, time
T = runpy.run_path(sys.argv[1] + '/wifi-dead-aps.py'); question = T['question']
A, one = T['A'], b'\\0\\0\\0\\1'
far = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, socket.htons(0x800)); far.bind(('far', 0x800)); far.settimeout(1)
nm = socket.socket(socket.AF_PACKET, socket.SOCK_DGRAM, 0)
A.WATCH = 3; a = A.Asker(); a.link('near', time.monotonic()); time.sleep(.3)
everyone = b'\\xff' * 6
nm.sendto(b'\\x45' * 60, ('near', 0x800, 0, 0, everyone)); nm.sendto(question(one), ('near', 0x800, 0, 0, everyone))
got = 0
while got < 4:
    got += far.recv(2048) == question(one)
far.sendto(question(one, 5, b'\\1' * 4, ports=(67, 68)), ('far', 0x800, 0, 0, everyone)); time.sleep(.1)
far.setblocking(False)
try:
    while far.recv(2048): pass
except BlockingIOError: pass
time.sleep(.7)
try: far.recv(2048); sys.exit('asked again after the answer')
except BlockingIOError: pass
a.thread.join(4); sys.exit('still listening' if a.thread.is_alive() else 0)
'''


def wire():
    """over a real pair of interfaces: a lost question comes again, an answer ends it, listening ends"""
    ns = ['unshare', '-rn', 'sh', '-c', 'ip link add near type veth peer name far && ip link set near up && ip link set far up && exec "$@"', 'sh']
    if subprocess.run(ns + ['true'], capture_output=True).returncode:
        return print('skip - wifi-dead-aps: no network namespace here')
    p = subprocess.run(ns + [sys.executable, '-B', '-c', WIRE, here], capture_output=True, text=True, timeout=30)
    if p.returncode:
        sys.exit('not ok - wifi-dead-aps: the question for an address over a real link: ' + (p.stderr or p.stdout)[-600:])
    print('ok - wifi-dead-aps: a lost question for an address is asked again until the answer')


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
    wire()
    unittest.main()
