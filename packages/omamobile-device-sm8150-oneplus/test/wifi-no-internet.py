#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""wifi-no-internet against simulated networks and a simulated clock."""
import importlib.machinery, importlib.util, json, os, sys, unittest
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
        self.seen = None

    def now(self):
        return self.t

    def state(self):
        return self.on, self.n[self.on]['net'](self.t) if self.on else None

    def pick(self):
        while self.picks and self.picks[0][0] <= self.t:
            self.on = self.picks.pop(0)[1]

    def wait(self, seconds):
        self.waits += 1
        first = self.state()
        end = self.t + (seconds if seconds is not None else 10 ** 9)
        while self.t < min(end, self.limit):
            self.t += 1
            self.pick()
            if self.state() != first:
                return
        self.t = min(end, self.limit)

    def nmcli(self, *argv, timeout=20):
        if 'show' in argv and 'device' in argv:
            on, net = self.state()
            c = {'ok': '4 (full)', 'portal': '2 (portal)', 'none': '3 (limited)', None: '1 (none)'}[net]
            return 0, ('GENERAL.TYPE:gsm\nGENERAL.STATE:100 (connected)\nGENERAL.CON-UUID:cell\nGENERAL.IP4-CONNECTIVITY:4 (full)\n'
                       'GENERAL.IP6-CONNECTIVITY:4 (full)\n\nGENERAL.TYPE:wifi\nGENERAL.STATE:%s\nGENERAL.CON-UUID:%s\n'
                       'GENERAL.IP4-CONNECTIVITY:%s\nGENERAL.IP6-CONNECTIVITY:1 (none)\n' % ('100 (connected)' if on else '30 (x)', on or '', c))
        if 'list' in argv:
            self.scans += 1
            self.t += 3
            self.pick()
            return 0, ''.join('%d:Net \\: %s\n' % (v['signal'], k) for k, v in self.n.items() if v['signal'])
        if 'up' in argv:
            who = argv[-1]
            self.t += 5
            self.moves.append((self.t, who))
            self.on = who if self.n[who]['joins'] and self.n[who]['signal'] else None
            self.pick()
            return 0 if self.on == who else 4, ''
        if '-g' in argv:
            return 0, 'Net \\: %s\n%s\n' % (argv[-1], self.n[argv[-1]]['mode'])
        return 0, 'cell:gsm:yes:0:5\n' + ''.join('%s:802-11-wireless:%s:%d:%s\n' % (k, v['auto'], v['priority'], v['stamp']) for k, v in self.n.items())

    def go(self, seconds):
        self.limit = self.t + seconds
        w = W.Watch(self)
        while self.t < self.limit:
            self.wait(w.step())
        return self


dead = {'net': lambda t: 'none'}


def dies(at):
    return {'net': lambda t: 'ok' if t < at else 'none'}


def names(air):
    return [m[1] for m in air.moves]


class Leave(unittest.TestCase):
    def test_works_nothing_happens(self):
        a = Air(a={}, b={}).go(86400)
        self.assertEqual((a.moves, a.scans), ([], 0))
        self.assertLessEqual(a.waits, 2)                # it slept the whole day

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

    def test_no_wifi(self):
        a = Air(a={}, b={}); a.on = None
        self.assertEqual(a.go(3600).moves, [])


class Messages(unittest.TestCase):
    def test_which_signals_wake_it(self):
        m = lambda **k: json.dumps({'payload': {'data': [W.NM_DEV, {n: {'type': 'u', 'data': v} for n, v in k.items()}, []]}}).encode()
        self.assertTrue(W.matters(m(Ip4Connectivity=3)))
        self.assertTrue(W.matters(m(State=100)))
        self.assertFalse(W.matters(m(LastScan=5)))
        for bad in (b'', b'{}', b'[]', b'null', b'{"payload":null}'):
            self.assertFalse(W.matters(bad))

    def test_names_with_colons(self):
        self.assertEqual(W.fields(r'70:a\:b\\c:d', 2), ['70', r'a:b\c:d'])


if __name__ == '__main__':
    unittest.main()
