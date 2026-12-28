#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""wifi-no-internet against simulated networks and a simulated clock."""
import importlib.machinery, importlib.util, json, os, re, subprocess, sys, tempfile, threading, unittest, unittest.mock
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader('wni', os.path.join(here, '..', 'libexec', 'wifi-no-internet'))
W = importlib.util.module_from_spec(importlib.util.spec_from_loader('wni', loader))
loader.exec_module(W)
W.log = lambda text: None


class Air:
    """networks: name -> {'net': f(t) -> 'ok' | 'portal' | 'none', 'signal', 'auto', 'stamp', 'priority', 'mode', 'joins'}"""
    def __init__(self, **networks):
        self.n = {k: dict({'net': lambda t: 'ok', 'signal': 70, 'auto': 'yes', 'stamp': '9', 'priority': 0, 'mode': 'infrastructure',
                           'joins': True}, **v) for k, v in networks.items()}
        self.t, self.on, self.moves, self.scans, self.picks, self.waits = 0.0, 'a', [], 0, [], 0
        self.connecting, self.ev, self.auto_back = None, [], None
        self.metric, self.saved, self.reapplies, self.reapply_works, self.told = ['700', '700'], ['700', '700'], [], True, []

    def now(self):
        return self.t

    lit = True

    def dark(self):
        return not self.lit

    def state(self):
        return self.on, self.n[self.on]['net'](self.t) if self.on else None

    def pick(self):
        """what someone does by hand: a name, '+name' (still connecting), None (disconnect), 'off' (Wi-Fi off)"""
        while self.picks and self.picks[0][0] <= self.t:
            who = self.picks.pop(0)[1]
            self.connecting = None
            if who in (None, 'off'):
                self.ev.append((20, 0) if who else (110, 39))
                self.on = None
            else:
                if self.on:
                    self.ev.append((110, 60))
                self.on, self.connecting = (None, who[1:]) if who[0] == '+' else (who, None)

    def states(self, path):
        assert path in (None, '/wifi')
        got, self.ev = self.ev, []
        return got

    def wait(self, seconds):
        self.waits += 1
        first = self.state()
        end = self.t + (seconds if seconds is not None else 10 ** 9)
        while self.t < min(end, self.limit):
            self.t += 1
            self.pick()
            if self.state() != first or self.ev:
                return
        self.t = min(end, self.limit)

    def tell(self, what):
        self.told.append((self.t, what))

    def nmcli(self, *argv, timeout=20):
        if 'cell' in argv and '-g' in argv:
            return 0, '\n'.join(self.metric) + '\n'
        if 'modify' in argv:
            assert argv[2:5] == ('--temporary', 'uuid', 'cell') and argv[5::2] == ('ipv4.route-metric', 'ipv6.route-metric')
            self.metric = list(argv[6::2])
            return 0, ''
        if 'reapply' in argv or argv[-1] == 'cell':
            self.reapplies.append(argv[-1])
            return 0 if argv[-1] == 'cell' or self.reapply_works else 1, ''
        if 'UUID,TYPE,DEVICE' in argv:
            return 0, 'cell:gsm:cdc-wdm0\na:802-11-wireless:wlan0\n'
        if 'show' in argv and 'device' in argv:
            on, net = self.state()
            c = {'ok': '4 (full)', 'portal': '2 (portal)', 'none': '3 (limited)', None: '1 (none)'}[net]
            return 0, ('GENERAL.TYPE:gsm\nGENERAL.STATE:100 (connected)\nGENERAL.CON-UUID:cell\nGENERAL.IP4-CONNECTIVITY:4 (full)\n'
                       'GENERAL.IP6-CONNECTIVITY:4 (full)\n\nGENERAL.TYPE:wifi\nGENERAL.DEVICE:wlan0\nGENERAL.DBUS-PATH:/wifi\nGENERAL.STATE:%s\nGENERAL.CON-UUID:%s\n'
                       'GENERAL.IP4-CONNECTIVITY:%s\nGENERAL.IP6-CONNECTIVITY:1 (none)\n' % ('100 (connected)' if on else '50 (x)' if self.connecting else '30 (x)', on or self.connecting or '', c))
        if 'list' in argv:
            self.scans += 1
            self.t += 3
            self.pick()
            return 0, ''.join('%d:Net \\: %s\n' % (v['signal'], k) for k, v in self.n.items() if v['signal'])
        if 'up' in argv:
            who = argv[-1]
            self.t += 5
            self.moves.append((self.t, who))
            if self.on or self.connecting:
                self.ev.append((110, 60))
            self.connecting = None
            self.on = who if self.n[who]['joins'] and self.n[who]['signal'] else None
            if not self.on:
                self.ev.append((120, 4))
                self.on = self.auto_back
            self.pick()
            return 0 if self.on == who else 4, ''
        if '-g' in argv:
            return 0, 'Net \\: %s\n%s\n' % (argv[-1], self.n[argv[-1]]['mode'])
        return 0, 'cell:gsm:yes:0:5\n' + ''.join('%s:802-11-wireless:%s:%d:%s\n' % (k, v['auto'], v['priority'], v['stamp']) for k, v in self.n.items())

    asked, checked, url = 0, 0, True

    def answers(self, dev):
        assert dev == 'wlan0'
        self.asked += 1
        self.t += 1
        return self.n[self.on]['net'](self.t) == 'ok' if self.url and self.on else '' if not self.url else False

    def ask(self):
        self.checked += 1

    def go(self, seconds, leave=True):
        self.limit = self.t + seconds
        w = W.Watch(self, leave)
        while self.t < self.limit:
            self.wait(W.once(w))
        return self


class Slow(Air):
    """NetworkManager believes what it saw last: when it connected, every 5 minutes, or when it is asked to look"""
    believes, looked, conn, wrong = None, 0, None, None

    def ask(self):
        super().ask()
        self.t += 2
        self.look()

    def look(self):
        self.believes, self.looked, self.conn = self.wrong or self.n[self.on]['net'](self.t) if self.on else None, self.t, self.on
        self.log.append((self.t, self.believes))

    def state(self):
        if not hasattr(self, 'log'):
            self.log = []
        if self.on != self.conn or self.t - self.looked >= 300:
            self.look()
        return self.on, self.believes if self.on else None


dead = {'net': lambda t: 'none'}


def dies(at):
    return {'net': lambda t: 'ok' if t < at else 'none'}


def names(air):
    return [m[1] for m in air.moves]


class Leave(unittest.TestCase):
    def test_a_dark_screen_asks_less_often(self):
        a = Air(a={})
        a.lit = False
        a.go(86400)
        self.assertLessEqual(a.asked, 86400 / W.DARK_EVERY + 1)
        self.assertGreater(a.asked, 86400 / W.DARK_EVERY / 2)

    def test_works_nothing_happens(self):
        a = Air(a={}, b={}).go(86400)
        self.assertEqual((a.moves, a.scans, a.checked), ([], 0, 0))     # nothing asked over mobile data all day
        self.assertLessEqual(a.asked, 86400 / W.EVERY)

    def test_moves_to_one_that_works_and_stays(self):
        a = Air(a=dies(1000), b={}).go(20000)
        self.assertEqual(names(a), ['b'])
        self.assertLess(a.moves[0][0], 1000 + W.HAD + 15)

    def test_does_not_go_back_when_the_first_recovers(self):
        a = Air(a={'net': lambda t: 'none' if 1000 < t < 1200 else 'ok'}, b={}).go(20000)
        self.assertEqual(names(a), ['b'])

    def test_short_loss_is_ignored(self):
        a = Air(a={'net': lambda t: 'none' if t % 300 < 40 and t > 300 else 'ok'}, b={}).go(20000)
        self.assertEqual(a.moves, [])

    def test_never_had_internet_waits_longer(self):
        a = Air(a=dead, b={}).go(5000)
        self.assertEqual(names(a), ['b'])
        self.assertGreater(a.moves[0][0], W.NEVER_HAD)

    def test_strongest_first_priority_before_signal(self):
        a = Air(a=dies(10), b={'signal': 50}, c={'signal': 90}, d={'signal': 45, 'priority': 5}).go(2000)
        self.assertEqual(names(a), ['d'])
        a = Air(a=dies(10), b={'signal': 50}, c={'signal': 90}).go(2000)
        self.assertEqual(names(a), ['c'])

    def test_next_one_when_the_first_choice_fails(self):
        a = Air(a=dies(10), b=dict(dead, signal=90), c={'signal': 80, 'joins': False}, d={'signal': 60}).go(5000)
        self.assertEqual(names(a), ['b', 'c', 'd'])
        self.assertEqual(a.on, 'd')

    def test_all_dead_goes_back_and_waits(self):
        a = Air(a=dies(10), b=dead, c=dead).go(6 * 3600)
        self.assertEqual(names(a)[:3], ['b', 'c', 'a'])
        self.assertEqual(a.on, 'a')
        self.assertLessEqual(a.scans, 9)                # 6 hours
        rounds = [t for t, who in a.moves if who == 'a']
        gaps = [y - x for x, y in zip(rounds, rounds[1:])]
        self.assertGreaterEqual(min(gaps), W.HOLD)
        self.assertGreaterEqual(gaps[-1], W.HOLD_MAX)

    def test_two_flaky_networks_no_ping_pong(self):
        flaky = lambda phase: {'net': lambda t: 'ok' if (t + phase) % 240 < 120 else 'none'}
        a = Air(a=flaky(0), b=flaky(120)).go(6 * 3600)
        gaps = [y[0] - x[0] for x, y in zip(a.moves, a.moves[1:])]
        self.assertLessEqual(len(a.moves), 16)
        self.assertFalse([1 for x, y in zip(a.moves[::2], a.moves[2::2]) if y[0] - x[0] < W.HOLD], gaps)

    def test_no_candidates(self):
        for other in ({'signal': 0}, {'signal': 30}, {'auto': 'no'}, {'stamp': '0'}, {'mode': 'ap'}):
            a = Air(a=dies(10), b=other).go(3 * 3600)
            self.assertEqual(a.moves, [], other)
            self.assertLessEqual(a.scans, 7)

    def test_candidate_that_comes_into_range_later(self):
        a = Air(a=dies(10), b={'signal': 0})
        a.go(1000)
        a.n['b']['signal'] = 80
        self.assertEqual(names(a.go(3600)), ['b'])

    def test_leaves_these_alone(self):
        for v in ({'net': lambda t: 'portal'}, dict(dead, auto='no'), dict(dead, mode='ap')):
            self.assertEqual(Air(a=v, b={}).go(3 * 3600).moves, [], v)

    def test_someone_picks_a_network_meanwhile(self):
        a = Air(a=dies(10), b=dead, c={'signal': 60}, d=dead)
        a.picks = [(75, 'd')]
        a.go(150)
        self.assertEqual(names(a), ['b'])
        self.assertEqual(a.on, 'd')

    def test_picked_during_the_scan(self):
        a = Air(a=dies(10), b={}, c={})
        a.picks = [(57, 'c')]
        a.go(300)
        self.assertEqual((a.moves, a.on), ([], 'c'))

    def test_picked_by_hand_and_never_had_internet(self):
        a = Air(a={}, b=dead, c={})
        a.picks = [(1000, 'b')]
        a.go(6 * 3600)
        self.assertEqual((a.moves, a.scans, a.on), ([], 0, 'b'))

    def test_picked_by_hand_then_lost_its_internet(self):
        a = Air(a={}, b=dies(5000), c={})
        a.picks = [(1000, 'b')]
        self.assertEqual(len(a.go(20000).moves), 1)
        self.assertGreater(a.moves[0][0], 5000)

    def test_picked_again_after_we_left_it(self):
        a = Air(a={'net': lambda t: 'ok' if t < 1000 or 3000 < t < 4000 else 'none'}, b={})
        a.picks = [(1500, 'a')]
        a.go(12 * 3600)
        self.assertEqual((names(a), a.on), (['b'], 'a'))

    def test_wifi_off_or_disconnected_during_the_search(self):
        for what in ('off', None):
            for when in range(56, 110, 3):
                a = Air(a=dies(10), b=dead, c=dead)
                a.picks = [(when, what)]
                a.go(3 * 3600)
                self.assertIsNone(a.on, (what, when))
                self.assertFalse([m for m in a.moves if m[0] > when + 5], (what, when))

    def test_a_pick_that_is_still_connecting(self):
        a = Air(a=dies(10), b={'joins': False, 'signal': 90}, c={'signal': 80}, d={'signal': 60})
        a.picks = [(60, '+d')]
        a.go(170)
        self.assertEqual((names(a), a.connecting), (['b'], 'd'))

    def test_the_first_one_picked_again_during_the_search(self):
        a = Air(a=dies(10), b=dead, c={'signal': 50})
        a.picks = [(75, 'a')]
        a.go(6 * 3600)
        self.assertEqual((names(a), a.on), (['b'], 'a'))

    def test_networkmanager_goes_back_by_itself(self):
        a = Air(a=dies(10), b={'joins': False, 'signal': 90}, c={'signal': 80})
        a.auto_back = 'a'
        self.assertEqual(names(a.go(300)), ['b', 'c'])
        a = Air(a=dies(10), b={'joins': False})
        a.auto_back = 'a'
        self.assertEqual(names(a.go(300)), ['b'])           # no second join of the first

    def test_no_wifi(self):
        a = Air(a={}, b={}); a.on = None
        self.assertEqual(a.go(3600).moves, [])


class Notice(unittest.TestCase):
    def when(self, a, what, after):
        return next(t for t, b in a.log if t >= after and b == what)

    def test_dead_and_back_within_about_a_minute(self):
        a = Slow(a={'net': lambda t: 'none' if 1000 < t < 5000 else 'ok'}).go(9000)
        self.assertLessEqual(self.when(a, 'none', 1000), 1000 + W.EVERY + 5)
        self.assertLessEqual(self.when(a, 'ok', 5000), 5000 + W.EVERY + 5)
        self.assertEqual((a.checked, a.moves), (2, []))

    def test_the_login_ran_out_and_worked_again(self):
        a = Slow(a={'net': lambda t: 'portal' if 1000 < t < 5000 else 'ok'}, b={}).go(9000)
        self.assertLessEqual(self.when(a, 'portal', 1000), 1000 + W.EVERY + 5)
        self.assertLessEqual(self.when(a, 'ok', 5000), 5000 + W.EVERY + 5)
        self.assertEqual(a.moves, [])

    def test_then_it_leaves(self):
        a = Slow(a=dies(1000), b={}).go(3000)
        self.assertEqual(names(a), ['b'])
        self.assertLess(a.moves[0][0], 1000 + W.EVERY + W.HAD + 15)

    def test_told_to_stay(self):
        a = Slow(a=dies(1000), b={}).go(9000, leave=False)
        self.assertEqual((a.moves, a.scans), ([], 0))
        self.assertLessEqual(self.when(a, 'none', 1000), 1000 + W.EVERY + 5)

    def test_networkmanager_keeps_another_opinion(self):
        a = Slow(a=dies(1000)); a.wrong = 'ok'          # e.g. the names don't resolve over this link for us
        self.assertLessEqual(a.go(1000 + 36000).checked, 36000 / W.AGREED + 1)

    def test_networkmanager_keeps_saying_no(self):
        a = Slow(a={}, b={}); a.wrong = 'none'          # the address answers us over this link: it isn't left for that
        a.go(36000)
        self.assertEqual(a.moves, [])
        self.assertLessEqual(a.checked, 36000 / W.AGREED + 1)

    def test_no_test_address(self):
        a = Slow(a=dies(1000)); a.url = None
        self.assertEqual(a.go(9000).checked, 0)
        self.assertLessEqual(a.asked, 200)

    def test_one_failed_question_is_asked_again(self):
        a = Slow(a=dies(1000))
        real, n = a.answers, []
        def answers(dev):
            n.append(1)
            return None if len(n) == 3 else real(dev)
        a.answers = answers
        a.go(3000)
        self.assertLessEqual(self.when(a, 'none', 1000), 1000 + W.EVERY + 5)
        self.assertGreater(len(n), 30)

    def test_wifi_connects_while_it_looks(self):
        a = Air(a=dies(1000)); a.on = None
        emptied = a.states
        def states(path):               # the signals are emptied just after Wi-Fi came up
            a.on = 'a'
            return emptied(path)
        a.states = states
        self.assertGreater(a.go(900).asked, 5)

    def test_no_wifi_nothing_asked(self):
        a = Slow(a={}); a.on = None
        self.assertEqual((a.go(9000).asked, a.checked), (0, 0))


class Again(Slow):
    """NetworkManager 1.58 as measured (2026-12-23): after a loss it checks again by itself, each wait twice the last (1, 2, 4 .. 300 s)"""
    span = 1

    def look(self):
        was = self.believes
        super().look()
        self.span = 300 if self.believes == 'ok' else 1 if was == 'ok' else min(self.span * 2, 300)

    def state(self):
        if hasattr(self, 'log') and self.on == self.conn and self.t - self.looked >= self.span:
            self.look()
        return super().state()


class Back(unittest.TestCase):
    """review: the internet is back before it leaves; NetworkManager only hasn't looked since"""
    def left(self, dur):
        out = []
        for start in range(1000, 1060, 3):
            a = Again(a={'net': lambda t: 'none' if start < t < start + dur else 'ok'}, b={}).go(4000)
            out += [int(a.moves[0][0] - start - dur) for _ in a.moves[:1] if a.moves[0][0] > start + dur + 9]   # 3 s scan, 5 s to join
        return out

    def test_a_wifi_that_works_again_is_not_left(self):
        self.assertEqual({d: self.left(d) for d in (30, 45, 60, 75, 90)}, {d: [] for d in (30, 45, 60, 75, 90)})

    def test_it_came_back_in_sleep(self):
        a = Again(a={'net': lambda t: 'none' if 1000 < t < 1200 else 'ok'}, b={})
        wait, slept = a.wait, []
        def sleeps(seconds):                # the phone sleeps for an hour soon after the loss: no timer runs, no check is made
            if a.log and a.log[-1][1] == 'none' and not slept:
                slept.append(1)
                a.t += 3600
                a.looked += 3600
            wait(seconds)
        a.wait = sleeps
        self.assertEqual(a.go(9000).moves, [])


class Messages(unittest.TestCase):
    def test_which_signals_wake_it(self):
        m = lambda **k: json.dumps({'payload': {'data': [W.NM_DEV, {n: {'type': 'u', 'data': v} for n, v in k.items()}, []]}}).encode()
        self.assertTrue(W.matters(m(Ip4Connectivity=3)))
        self.assertTrue(W.matters(m(State=100)))
        self.assertFalse(W.matters(m(LastScan=5)))
        for bad in (b'', b'{}', b'[]', b'null', b'{"payload":null}'):
            self.assertFalse(W.matters(bad))

    def test_state_changes(self):
        m = lambda member, data: json.dumps({'path': '/w', 'member': member, 'payload': {'data': data}}).encode()
        self.assertEqual(W.state_change(m('StateChanged', [110, 100, 60])), ('/w', 110, 60))
        for bad in (m('StateChanged', [1]), m('Other', [1, 2, 3]), b'', b'[]', b'null', b'{"member":"StateChanged","payload":null}'):
            self.assertIsNone(W.state_change(bad))

    def test_names_with_colons(self):
        self.assertEqual(W.fields(r'70:a\:b\\c:d', 2), ['70', r'a:b\c:d'])


class Switch(unittest.TestCase):
    """the switch in Settings: both parts or none"""
    def test_off_puts_mobile_data_behind_a_dead_wifi_and_on_back(self):
        a = Air(a={})
        self.assertTrue(W.mobile_data(a, True))
        self.assertEqual((a.metric, a.reapplies), (['30000'] * 2, ['cdc-wdm0']))
        self.assertTrue(W.mobile_data(a, True))     # there already: the live connection is left alone
        self.assertEqual(len(a.reapplies), 1)
        self.assertTrue(W.mobile_data(a, False))
        self.assertEqual((a.metric, len(a.reapplies)), (['700'] * 2, 2))

    def test_on_leaves_other_metrics_alone(self):
        a = Air(a={})
        a.metric = ['-1', '650']
        W.mobile_data(a, False)
        self.assertEqual((a.metric, a.reapplies), (['-1', '650'], []))

    def test_a_live_connection_that_refuses_connects_again(self):
        a = Air(a={})
        a.reapply_works = False
        self.assertTrue(W.mobile_data(a, True))
        self.assertEqual(a.reapplies, ['cdc-wdm0', 'cell'])

    def test_off_a_profile_loaded_again_goes_behind_too(self):
        a = Air(a={})
        self.assertEqual(a.go(300, leave=False).metric, ['30000'] * 2)
        self.assertEqual(Air(a={}).go(300).metric, ['700'] * 2)

    def test_the_file(self):
        with tempfile.TemporaryDirectory() as d:
            env = dict(os.environ, WIFI_STAY_FILE=d + '/lib/stay', PATH=d + ':' + os.environ['PATH'])
            with open(d + '/systemctl', 'w') as f:
                f.write('#!/bin/sh\necho "$@" >>%s/log\n' % d)
            os.chmod(d + '/systemctl', 0o755)
            run = lambda *v: subprocess.run([sys.executable, '-B', 'libexec/wifi-no-internet', 'switch', *v], env=env, capture_output=True, text=True)
            got = [run('get').stdout, run('off').returncode, run('get').stdout, run('on').returncode, run('on').returncode, run('get').stdout, run('x').returncode, run().returncode]
            self.assertEqual(got, ['on\n', 0, 'off\n', 0, 0, 'on\n', 2, 2])
            self.assertEqual(open(d + '/log').read().split('\n')[:-1], ['try-restart ' + W.UNIT] * 3)


class Sign(unittest.TestCase):
    """what the status bar reads"""
    def test_each_change_once(self):
        a = Air(a=dies(1000))
        a.picks = [(2000, None)]
        a.go(3000)
        self.assertEqual([x for _, x in a.told], ['ok', 'none', ''])

    def test_with_the_switch_off_too(self):
        self.assertEqual([x for _, x in Air(a=dies(1000)).go(2000, leave=False).told], ['ok', 'none'])

    def test_sign_in(self):
        self.assertEqual([x for _, x in Air(a={'net': lambda t: 'portal'}).go(500).told], ['portal'])

    def test_no_wifi_clears_an_old_word(self):
        a = Air(a={})
        a.on = None
        self.assertEqual([x for _, x in a.go(100).told], [''])

    def test_never_empty_on_the_way(self):
        """who reads while the word changes, as the bar does (only whole words count), gets the old one or the new one"""
        with tempfile.TemporaryDirectory() as d, unittest.mock.patch.object(W, 'TOLD', d + '/word'):
            tell, seen, stop = W.System.tell, set(), threading.Event()
            tell(None, 'ok')

            def look():
                while not stop.is_set():
                    text = open(d + '/word').read()
                    if re.match(r'(ok|none|portal)\n', text) or not text:
                        seen.add(text.split('\n')[0])
            t = threading.Thread(target=look); t.start()
            for i in range(4000):
                tell(None, ('none', 'portal', 'ok')[i % 3])
            stop.set(); t.join()
            self.assertEqual(seen, {'ok', 'none', 'portal'})        # '' would take the sign away
            for word, text in (('portal', 'portal\n'), ('ok', 'ok\n'), ('', '')):
                tell(None, word)
                self.assertEqual(open(d + '/word').read(), text)


if __name__ == '__main__':
    unittest.main()
