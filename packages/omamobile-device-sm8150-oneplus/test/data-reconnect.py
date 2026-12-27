#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""data-reconnect against a simulated phone and clock: hours pass in milliseconds."""
import importlib.machinery, importlib.util, os, unittest

here = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('data_reconnect', os.path.join(here, '..', 'libexec', 'data-reconnect'))
D = importlib.util.module_from_spec(importlib.util.spec_from_loader('data_reconnect', loader))
loader.exec_module(D)
D.log = lambda text: None
GSM = '/org/freedesktop/NetworkManager/Devices/6'


def nm(path, new, old, reason=0):
    return {'path': path, 'interface': D.NM_DEV, 'member': 'StateChanged', 'payload': {'data': [new, old, reason]}}


def modem(old, new):
    return {'interface': D.MM_MODEM, 'member': 'StateChanged', 'payload': {'data': [old, new, 1]}}


def registration(state):
    return {'interface': 'org.freedesktop.DBus.Properties', 'member': 'PropertiesChanged',
            'payload': {'data': [D.MM_MODEM + '.Modem3gpp', {'RegistrationState': {'type': 'u', 'data': state}}, []]}}


class Stop(Exception):
    pass


class Phone:
    """session(t): how long a session begun at t lasts; None = for good, -1 = the connection attempt fails"""
    def __init__(self, session=lambda t: 0, until=None):
        self.t, self.session, self.until = 0.0, session, until
        self.state, self.reason, self.ends, self.radio = 100, 0, 0.0, 'enabled'
        self.tries, self.events, self.saved, self.listening = [], [], (0, None), False
        self.at_up = None
        self.quiesced = False

    def now(self):
        return self.t

    def recall(self):
        return self.saved

    def remember(self, tries, last):
        self.saved = (tries, last)

    def listen(self):
        self.listening = True

    def has_link(self, name):
        return self.state == 100 and (self.ends is None or self.t < self.ends)

    def sleep_quiesced(self):
        return self.quiesced

    def messages(self, seconds):
        assert self.listening
        if self.until is not None and self.t >= self.until:
            raise Stop
        self.events.sort(key=lambda e: e[0])
        if self.events and self.events[0][0] <= self.t + seconds:
            at, msg, action = self.events.pop(0)
            self.t = max(self.t, at)
            if action:
                action(self)
            return [msg] if msg else []
        self.t += seconds
        return []

    def run(self, *argv, timeout=15):
        if 'show' in argv:
            return 0, ('GENERAL.TYPE:wifi\nGENERAL.STATE:100 (connected)\nGENERAL.REASON:0\nGENERAL.CON-UUID:w\nGENERAL.IP-IFACE:wlan0\n'
                       'GENERAL.DBUS-PATH:/x/4\n\nGENERAL.TYPE:gsm\nGENERAL.STATE:%d (x)\nGENERAL.REASON:%d (y)\nGENERAL.CON-UUID:%s\n'
                       'GENERAL.IP-IFACE:%s\nGENERAL.DBUS-PATH:%s\n' % (self.state, self.reason, 'c-1' if self.state == 100 else '',
                                                                       'qmapmux0.0' if self.state == 100 else '', GSM))
        if argv[1] == 'radio':
            return 0, self.radio + '\n'
        assert argv[-3:] == ('up', 'uuid', 'c-1'), argv
        self.tries.append(self.t)
        self.t += 1
        if self.at_up:
            self.at_up(self)
        length = self.session(self.t)
        if length == -1:
            self.state, self.reason = 30, 0
            return 4, ''
        self.state, self.reason, self.ends = 100, 0, None if length is None else self.t + length
        return 0, ''


def off(p):
    p.state, p.reason = 30, 39


def gaps(p):
    return [round(b - a) for a, b in zip([0] + p.tries, p.tries)]


class Reconnect(unittest.TestCase):
    def test_comes_back(self):
        p = Phone(lambda t: None)
        self.assertEqual(D.follow(p), 'mobile data is up')
        self.assertEqual(p.tries, [2])

    def test_leaves_the_rest_alone(self):
        for state, reason in ((30, 39), (30, 0), (50, 0)):
            p = Phone(); p.state, p.reason = state, reason
            self.assertEqual(D.follow(p), 'nothing to do')
        p = Phone(); p.ends = None                  # up: it was the VoLTE interface that went away
        self.assertEqual(D.follow(p), 'nothing to do')
        self.assertEqual(p.tries, [])

    def test_network_that_ends_every_session_for_12_hours(self):
        for session in (lambda t: 0.3, lambda t: -1):   # ended at once; refused
            p = Phone(session, until=12 * 3600)
            self.assertRaises(Stop, D.follow, p)
            self.assertEqual(gaps(p)[:6], [2, 11, 31, 61, 121, 301])
            self.assertEqual(set(gaps(p)[5:]), {301})           # every 300 s to the end (a try takes 1 s here)
            self.assertGreater(p.tries[-1], 12 * 3600 - 302)
            self.assertGreater(len(p.tries), 140)

    def test_back_after_10_hours(self):
        p = Phone(lambda t: None if t > 36000 else 0.3)
        self.assertEqual(D.follow(p), 'mobile data is up')
        self.assertLess(p.tries[-1], 36000 + 301)

    def test_short_sessions_do_not_start_the_waits_over(self):
        # each session lasts just past the check that finds it up, so the program ends and udev starts it again
        p, runs = Phone(), 0
        while p.t < 6 * 3600:
            p.session = lambda t: 5 + D.WAITS[min(len(p.tries), 5)]
            self.assertEqual(D.follow(p), 'mobile data is up')
            p.t, runs = p.ends, runs + 1
        self.assertGreater(runs, 10)
        self.assertLess(len(p.tries), 50)

    def test_long_session_starts_the_waits_over(self):
        p = Phone(lambda t: None)
        p.t, p.saved = 5000.0, (9, 4000.0)
        D.follow(p)
        self.assertEqual(p.tries, [5002])

    def test_turned_off_ends_it_at_once(self):
        p = Phone()
        p.events = [(5000, nm(GSM, 110, 100, 39), off)]
        self.assertEqual(D.follow(p), 'mobile data was turned off')
        self.assertEqual(p.t, 5000)

    def test_stays_off_when_the_modem_registers_again_and_the_reason_is_lost(self):
        def later(p):
            p.state, p.reason = 30, 42
        p = Phone(lambda t: -1)
        p.events = [(5000, nm(GSM, 110, 100, 39), off), (5000.5, modem(7, 8), later)]
        self.assertEqual(D.follow(p), 'mobile data was turned off')
        self.assertFalse([t for t in p.tries if t > 5000])

    def test_turned_off_while_a_try_runs(self):
        p = Phone(lambda t: -1)

        def tap(p):
            p.at_up = None
            p.events = [(p.t, nm(GSM, 110, 50, 39), off)]
        p.at_up = tap
        self.assertEqual(D.follow(p), 'mobile data was turned off')
        self.assertEqual(len(p.tries), 1)

    def test_off_and_on_again_goes_on(self):
        def on_but_dead(p):
            p.state, p.reason = 100, 0
        p = Phone(until=9000)
        p.events = [(5000, nm(GSM, 110, 100, 39), on_but_dead)]
        self.assertRaises(Stop, D.follow, p)
        self.assertTrue([t for t in p.tries if t > 5000])

    def test_radio_off(self):
        p = Phone(); p.radio = 'disabled'
        self.assertEqual(D.follow(p), 'the mobile radio is off')
        self.assertEqual(p.tries, [])

    def test_sleep_quiesced_stays_quiet(self):
        p = Phone()
        p.quiesced = True
        self.assertEqual(D.follow(p), 'mobile data is down for sleep')
        self.assertEqual(p.tries, [])

    def test_starts_afresh(self):
        for msg in (modem(7, 8), registration(5), registration(1), nm('/x/4', 30, 100, 1), nm('/x/4', 100, 90)):
            p = Phone(until=8000)
            D_at = 7000.0
            p.events = [(D_at, msg, None)]
            self.assertRaises(Stop, D.follow, p)
            after = [t for t in p.tries if t > D_at]
            self.assertLessEqual(after[0], D_at + D.MIN_GAP, msg)
            self.assertLessEqual(after[1] - after[0], 12, msg)      # the short waits again

    def test_ignores_what_changes_nothing(self):
        for msg in (modem(8, 11), modem(11, 8), registration(2), nm(GSM, 100, 90), nm('/x/4', 50, 40), {}, {'payload': None}):
            self.assertIsNone(D.meaning(msg, GSM), msg)

    def test_flapping_registration_is_not_a_flood(self):
        p = Phone(until=3600)
        p.events = [(t, registration(5), None) for t in range(1, 3600)]
        self.assertRaises(Stop, D.follow, p)
        self.assertLess(len(p.tries), 80)           # at most about 6 in 5 minutes

    def test_connecting_is_left_alone(self):
        def busy(p):
            p.state = 50
        p = Phone(until=9000)
        p.events = [(5000, None, busy)]
        self.assertRaises(Stop, D.follow, p)
        self.assertFalse([t for t in p.tries if t > 5000])


class RealMessages(unittest.TestCase):
    def test_nmcli_output_with_no_mobile_device(self):
        p = Phone(); p.run = lambda *a, timeout=15: (0, 'GENERAL.TYPE:wifi\nGENERAL.STATE:100 (connected)\n')
        self.assertEqual(D.follow(p), 'nothing to do')

    def test_messages_are_split_into_lines(self):
        s = D.System()
        r, w = os.pipe()
        s.mon = type('M', (), {'stdout': os.fdopen(r, 'rb', 0)})
        os.write(w, b'{"a":1}\n{"b":')
        self.assertEqual(s.messages(1), [{'a': 1}])
        os.write(w, b'2}\nnot json\n')
        self.assertEqual(s.messages(1), [{'b': 2}])
        self.assertEqual(s.messages(0), [])
        os.close(w)
        pipe = s.mon.stdout
        self.assertEqual(s.messages(1), [])
        pipe.close()
        self.assertIsNone(s.mon)


if __name__ == '__main__':
    unittest.main()
