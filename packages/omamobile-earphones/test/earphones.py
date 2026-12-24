#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-earphones: both protocols, the state file and the notices. No Bluetooth, made-up addresses."""
import importlib.machinery, importlib.util, json, os, stat, tempfile, unittest
from pathlib import Path

ld = importlib.machinery.SourceFileLoader('earphones', str(Path(__file__).resolve().parents[1] / 'bin/omamobile-earphones'))
E = importlib.util.module_from_spec(importlib.util.spec_from_loader(ld.name, ld))
ld.exec_module(E)
E.log = lambda m: None
ONE, TWO = '02:00:00:00:00:01', '02:00:00:00:00:02'


class Protocols(unittest.TestCase):
    def test_airpods(self):
        # LibrePods' example: right 100 %, left 99 % charging, case 17 %
        m = bytes.fromhex('04000400040003' + '0201640201' + '0401630101' + '0801110201')
        self.assertEqual(E.Apple().feed(m)[0], {'right': (100, False), 'left': (99, True), 'case': (17, False)})
        away = bytes.fromhex('04000400040003' + '0201640201' + '0401630201' + '0801000401')
        self.assertEqual(set(E.Apple().feed(away)[0]), {'left', 'right'})
        for other in (b'', m[:6], bytes.fromhex('0400040006000101'), m[:9]):
            self.assertFalse(E.Apple().feed(other)[0])

    def test_oneplus(self):
        f = E.Oppo.frame
        self.assertEqual(f(0x0100, 1).hex(), 'aa0700000001010000')
        p = E.Oppo()
        note = f(0x0204, 255, bytes.fromhex('0102015a025a'))
        self.assertEqual(p.feed(note)[0], {'left': (90, False), 'right': (90, False)})
        answer = f(0x8106, 4, bytes.fromhex('00' + '03' + '01e4' + '0264' + '0332'))
        stream = b'\x00\x13' + f(0x8100, 1, bytes(130)) .replace(b'\xaa\x89', b'\xaa\x89\x01', 1) + answer
        got = None
        for i in range(0, len(stream), 7):           # cut anywhere
            got = p.feed(stream[i:i + 7])[0] or got
        self.assertEqual(got, {'left': (100, True), 'right': (100, False), 'case': (50, False)})
        self.assertTrue(p.feed(f(0x0500, 9))[1].startswith(bytes.fromhex('aa0c0000008509')))
        self.assertEqual(p.feed(f(0x8106, 4, b'\x02'))[0], None)

    def test_a_false_start_holds_nothing_up(self):
        f = E.Oppo.frame
        p = E.Oppo()                                  # AA inside other bytes, "length" 1000, then a real message
        good = f(0x8106, 4, bytes.fromhex('00010150'))
        self.assertEqual(p.feed(b'\xaa\xe8\x07\x11\x22' + good)[0], {'left': (80, False)})
        self.assertIsNone(E.Oppo().feed(b'\xaa\x0b\x00\x01' + good[4:])[0])
        p = E.Oppo(); got = [p.feed(bytes([b]))[0] for b in good]
        self.assertEqual(got[-1], {'left': (80, False)})

    def test_which(self):
        self.assertIs(E.protocol([E.APPLE_UUID.upper()]), E.Apple)
        self.assertIs(E.protocol([E.OPPO_UUID]), E.Oppo)
        self.assertIsNone(E.protocol(['0000110b-0000-1000-8000-00805f9b34fb']))


class Known(unittest.TestCase):
    def setUp(self):
        self.path, self.t, self.said = tempfile.mkdtemp() + '/x/b.json', 1000, []
        self.s = self.store()

    def store(self):
        return E.Store(self.path, lambda key, title, text, low: self.said.append((low, text)), lambda: self.t)

    def file(self):
        return json.loads(Path(self.path).read_text())['devices']

    def test_file_and_notice(self):
        self.s.connected(ONE, 'Buds', True)
        self.s.heard(ONE, {'right': (75, False), 'left': (80, True)})
        d = self.file()[0]
        self.assertEqual((d['id'], d['name'], d['kind'], d['connected']), (ONE, 'Buds', 'earbuds', True))
        self.assertEqual(d['parts'][0], {'part': 'left', 'percent': 80, 'charging': True, 'live': True, 'at': 1000})
        self.assertEqual(stat.S_IMODE(os.stat(self.path).st_mode), 0o600)
        self.assertEqual(self.said, [(False, 'Left 80% charging   Right 75%')])

    def test_the_case_opens_and_closes(self):
        self.s.connected(ONE, 'Buds', True)
        self.s.heard(ONE, {'left': (80, False)})
        self.t += 300; self.s.heard(ONE, {'left': (79, False), 'case': (50, False)})
        self.assertEqual(self.said[-1], (False, 'Left 79%   Case 50%'))
        self.s.heard(ONE, {'left': (79, False)})
        self.assertEqual([(p['part'], p['live']) for p in self.file()[0]['parts']], [('left', True), ('case', False)])
        self.t += 5; self.s.heard(ONE, {'left': (79, False), 'case': (50, False)})
        self.assertEqual(len(self.said), 2)          # opened again at once: no second notice
        self.s.connected(ONE, None, False)
        self.assertFalse(any(p['live'] for p in self.file()[0]['parts']))
        self.t += 5; self.s.connected(ONE, None, True); self.s.heard(ONE, {'left': (79, False)})
        self.assertEqual(len(self.said), 2)          # a link that drops for a moment
        self.s.connected(ONE, None, False); self.t += 60
        self.s.connected(ONE, None, True); self.s.heard(ONE, {'left': (79, False)})
        self.assertEqual(len(self.said), 3)

    def test_no_more_messages(self):
        self.s.connected(ONE, 'Buds', True); self.s.heard(ONE, {'left': (80, False)}); self.s.lost(ONE)
        d = self.file()[0]
        self.assertEqual((d['connected'], d['parts'][0]['live'], d['parts'][0]['percent']), (True, False, 80))

    def test_low_once(self):
        self.s.connected(ONE, 'Buds', True)
        for percent, charging in ((21, False), (20, False), (19, False), (22, False), (20, False)):
            self.s.heard(ONE, {'left': (percent, charging)})
        self.assertEqual([t for low, t in self.said if low], ['The left one is at 20%'])
        self.s.heard(ONE, {'left': (20, True)}); self.s.heard(ONE, {'left': (18, False)})
        self.assertEqual(len([1 for low, t in self.said if low]), 2)

    def test_only_changes_are_written(self):
        self.s.connected(ONE, 'Buds', True); self.s.heard(ONE, {'left': (80, False)})
        ino = os.stat(self.path).st_ino
        self.t += 60; self.s.heard(ONE, {'left': (80, False)})
        self.assertEqual(os.stat(self.path).st_ino, ino)
        self.t += 600; self.s.heard(ONE, {'left': (80, False)})
        self.assertEqual(self.file()[0]['parts'][0]['at'], 1660)

    def test_after_a_restart_and_a_day(self):
        self.s.connected(ONE, 'Buds', True); self.s.heard(ONE, {'left': (80, False)})
        s = self.store(); s.save()
        self.assertEqual((self.file()[0]['connected'], self.file()[0]['parts'][0]['live']), (False, False))
        self.t += E.KEEP + 1; s.save()
        self.assertEqual(self.file(), [])
        Path(self.path).write_text('{'); self.assertEqual(self.store().devices, {})


class Bluez(unittest.TestCase):
    def test_devices(self):
        did, open_ = [], []

        class Fake:
            failed = False

            def __init__(self, address, proto):
                open_.append((address, proto))

            def close(self):
                open_.pop()
        store = E.Store(tempfile.mkdtemp() + '/b', lambda *a: did.append(a[2]))
        f = E.Follower(store, Fake)
        dev = {'Address': ONE, 'Alias': 'Pods', 'Paired': True, 'Connected': False, 'UUIDs': [E.APPLE_UUID]}
        f.update('/a', 'org.bluez.Device1', dev)
        self.assertEqual(open_, [])
        f.update('/a', 'org.bluez.Device1', {'Connected': True})
        f.update('/a', 'org.bluez.Device1', {'RSSI': -40})
        self.assertEqual(open_, [(ONE, E.Apple)])
        f.update('/a', 'org.bluez.Battery1', {'Percentage': 50})
        self.assertEqual(did, [])                     # its own channel says more
        f.update('/a', 'org.bluez.Device1', {'Connected': False})
        self.assertEqual(open_, [])
        f.update('/a', 'org.bluez.Device1', {'Connected': True}); f.removed('/a', ['org.bluez.Device1'])
        self.assertEqual(open_, [])
        f.update('/b', 'org.bluez.Device1', {'Address': TWO, 'Alias': 'Other', 'Paired': True, 'Connected': True,
                                             'UUIDs': [E.AUDIO_UUIDS[0]]})
        f.update('/b', 'org.bluez.Battery1', {'Percentage': 50})
        self.assertEqual(did, ['Battery 50%'])

    def test_a_channel_that_never_answers(self):
        did = []
        fake = type('C', (), {'failed': False, 'close': lambda self: None})()
        f = E.Follower(E.Store(tempfile.mkdtemp() + '/b', lambda *a: did.append(a[2])), lambda a, p: fake)
        f.update('/a', 'org.bluez.Device1', {'Address': ONE, 'Alias': 'Pods', 'Paired': True, 'Connected': True,
                                             'UUIDs': [E.APPLE_UUID, E.AUDIO_UUIDS[0]]})
        f.update('/a', 'org.bluez.Battery1', {'Percentage': 60})
        self.assertEqual(did, [])
        fake.failed = True; f.check('/a')
        self.assertEqual(did, ['Battery 60%'])
        f.store.heard(ONE, {'left': (61, False)})
        self.assertEqual([p['part'] for p in f.store.devices[ONE]['parts']], ['left'])


class Recorder(unittest.TestCase):
    def test_only_when_on_and_without_the_address(self):
        path, t = tempfile.mkdtemp() + '/r', [1000]
        r = E.Record(path, lambda: t[0])
        r.add(ONE, 'x'); self.assertFalse(os.path.exists(path))
        open(path, 'w').close()
        r.add(ONE, 'dev ' + ONE); r.add(TWO, '< ff020000000002')
        text = open(path).read()
        self.assertIn('1000 A dev <address>', text); self.assertIn('1000 B < ff<address>\n', text)

    def test_other_messages_only_by_type_and_length(self):
        secret = b'SERIAL'
        a = E.Apple()
        battery = bytes.fromhex('04000400040001' + '0401630101')
        for m in (battery, bytes.fromhex('040004001d00') + secret, bytes.fromhex('040004002e00') + secret, b'\x01\x00' + secret):
            a.feed(m)
        self.assertEqual(a.notes, [battery.hex(), '040004001d00 (12 bytes)', '040004002e00 (12 bytes)', '0100 (8 bytes)'])
        o, f = E.Oppo(), E.Oppo.frame
        o.feed(f(0x8106, 4, bytes.fromhex('00010150')) + f(0x0204, 5, bytes.fromhex('01010150')) + f(0x0204, 6, b'\x09' + secret)
               + f(0x8105, 7, secret))
        self.assertEqual(o.notes, ['8106 00010150', '0204 01010150', '0204 (7 bytes)', '8105 (6 bytes)'])

    def test_the_day_starts_at_the_first_message(self):
        path, t = tempfile.mkdtemp() + '/r', [1000]
        open(path, 'w').close()
        r = E.Record(path, lambda: t[0])
        r.add(ONE, 'connected=True'); t[0] += 3 * E.RECORD_TIME
        r.add(ONE, '< 01'); t[0] += E.RECORD_TIME - 5; r.add(ONE, '< 02')
        r = E.Record(path, lambda: t[0]); r.add(ONE, '< 03')            # the service started again
        self.assertEqual(open(path).read().count('<'), 3)
        size = os.path.getsize(path); t[0] += 6; r.add(ONE, '< 04'); E.Record(path, lambda: t[0]).add(ONE, 'late')
        self.assertEqual(os.path.getsize(path), size)
        open(path, 'w').close(); r.add(ONE, '< 05')                    # switched on again
        self.assertIn('< 05', open(path).read())


class Tries(unittest.TestCase):
    """A channel that closes: real Channel, made-up clock and no sockets"""

    def run_it(self, open_for, message):
        t, waits, lost, failed = [0.0], [], [], []
        glib = type('G', (), {'timeout_add': lambda self, ms, f: waits.append(ms // 1000) or 1, 'source_remove': lambda self, i: None})()
        store = type('S', (), {'heard': lambda self, a, got: None, 'lost': lambda self, a: lost.append(a)})()
        real, E.time.monotonic = E.time.monotonic, lambda: t[0]
        try:
            c = E.Channel(ONE, E.Oppo, store, glib, E.Record('/nonexistent/r'), lambda: failed.append(1))
            for _ in range(20):
                if lost:
                    break
                c.p, c.opened = E.Oppo(), t[0]
                c.sock = type('K', (), {'recv': lambda self, n: message, 'close': lambda self: None})()
                c.read(); t[0] += open_for; c.drop('closed')
        finally:
            E.time.monotonic = real
        return waits, lost, failed

    def test_closing_after_each_message_ends(self):
        waits, lost, failed = self.run_it(2, E.Oppo.frame(0x8106, 4, bytes.fromhex('00010150')))
        self.assertEqual((waits[:5], len(waits), lost), ([1, 3, 8, 20, 60], E.TRIES, [ONE]))
        self.assertTrue(failed)

    def test_a_minute_open_starts_anew(self):
        waits, lost, _ = self.run_it(61, E.Oppo.frame(0x8106, 4, bytes.fromhex('00010150')))
        self.assertEqual((set(waits), lost), ({1}, []))


class Wire(unittest.TestCase):
    def test_a_channel_from_open_to_closed(self):
        import socket, time
        try:
            from gi.repository import GLib
        except ImportError:
            self.skipTest('no python-gobject here')
        ours, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)

        class Proto(E.Oppo):
            open = staticmethod(lambda: (Sock(ours), 15))

        class Sock:                                   # connect_ex can't be replaced on a real socket
            def __init__(self, s): self.s = s
            def connect_ex(self, where): return 0
            def __getattr__(self, name): return getattr(self.s, name)
        heard = []
        store = type('S', (), {'heard': lambda self, a, got: heard.append(got)})()
        c = E.Channel(ONE, Proto, store, GLib, E.Record('/nonexistent/r'))
        c.release(); c.open()
        theirs.settimeout(0.05)
        got, end, ctx = b'', time.time() + 4, GLib.MainContext.default()
        while time.time() < end and got.count(b'\xaa') < 4:
            ctx.iteration(False)
            try:
                got += theirs.recv(999)
            except TimeoutError:
                pass
        self.assertEqual(got, b''.join(E.Oppo().HELLO))
        theirs.send(E.Oppo.frame(0x8106, 4, bytes.fromhex('00' + '01' + '0150')))
        theirs.close()
        while time.time() < end and c.sock:
            ctx.iteration(False)
        self.assertEqual(heard, [{'left': (80, False)}])
        self.assertTrue(c.timer)                      # opens again
        c.close()
        self.assertFalse(c.timer)


if __name__ == '__main__':
    unittest.main()
