#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Calls through a Bluetooth headset: the daemon's third route and op7t-bt-call, with mixer, link and PipeWire faked."""
import importlib.machinery, importlib.util, json, os, struct, tempfile, unittest
from pathlib import Path
from unittest import mock

LIB = Path(__file__).resolve().parents[1] / 'libexec'


def load(name):
    ld = importlib.machinery.SourceFileLoader(name.replace('-', '_'), str(LIB / name))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader(ld.name, ld))
    ld.exec_module(m)
    return m


M, B = load('op7t-call-audio'), load('op7t-bt-call')
RX, TX = 'SLIMBUS_7_RX Voice Mixer VoiceMMode1', 'VoiceMMode1 Capture Mixer SLIMBUS_7_TX'
PRX, PTX = 'QUAT_MI2S_RX Voice Mixer VoiceMMode1', 'VoiceMMode1 Capture Mixer SLIMBUS_0_TX'


class Daemon(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.mixer, self.events, self.link, self.fail_bt = {}, [], True, False
        self.kernel = '8000'
        t = self

        def cset(pairs):
            for n, v in pairs:
                t.mixer[n] = str(v)
                t.events.append((n, str(v)))

        def pcm_open(a):
            t.events.append(('open', a.play_channels, a.play_rate))
            if t.fail_bt and a.play_channels == 1:
                return False
            a.pcms = [1, 2]
            return True

        def pcm_close(a):
            if a.pcms:
                t.events.append(('close',))
            a.pcms = []
        for p in (mock.patch.object(M, 'cset', side_effect=cset), mock.patch.object(M.VoicePcm, 'open', pcm_open),
                  mock.patch.object(M.VoicePcm, 'close', pcm_close), mock.patch.object(M.time, 'sleep'),
                  mock.patch.object(M, 'cget_value', side_effect=lambda n: t.kernel if n == M.BT_RATE else '90'),
                  mock.patch.object(M, 'tfa_set_mute', side_effect=lambda a, on: t.events.append(('amp', on)) or True),
                  mock.patch.object(M, 'log'), mock.patch.object(M, 'BLUETOOTH', '1'),
                  mock.patch.object(M, 'AUDIO_STATE', self.d + '/audio.json'),
                  mock.patch.object(M, 'BT_STATE', self.d + '/bluetooth.json')):
            p.start(); self.addCleanup(p.stop)
        a = self.a = M.VoicePcmAudio.__new__(M.VoicePcmAudio)
        a.pcms, a.speaker, a.mic_muted, a.gain_saved, a.routed = [], False, False, {}, False
        a.bt_link = lambda: self.link

    def state(self, name='bluetooth'):
        return json.loads(Path('%s/%s.json' % (self.d, name)).read_text())

    def on_phone(self):
        return (self.mixer[PRX], self.mixer[PTX], self.mixer[RX], self.mixer[TX]) == ('1', '1', '0', '0')

    def on_headset(self):
        return (self.mixer[PRX], self.mixer[PTX], self.mixer[RX], self.mixer[TX]) == ('0', '0', '1', '1')

    def test_a_whole_headset_call(self):
        self.a.route()
        self.assertEqual(self.state(), {'want': True, 'on': False, 'failed': False})
        self.a.open()
        self.assertTrue(self.on_phone())
        self.events.clear()
        M.control_line(self.a, 'bluetooth 1')
        self.assertTrue(self.on_headset())
        self.assertEqual(self.mixer[M.BT_RATE], '8000')
        self.assertEqual(self.events[-1], ('open', 1, 8000))
        self.assertLess(self.events.index(('close',)), self.events.index((RX, '1')))     # ports move with no session up
        self.assertLess(self.events.index((PRX, '0')), self.events.index((RX, '1')))
        self.assertEqual(self.state(), {'want': True, 'on': True, 'failed': False})
        self.assertEqual(self.state('audio'), {'in_call': True, 'route': 'bluetooth'})
        self.a.close(); self.a.unroute()
        self.assertEqual((self.mixer[PRX], self.mixer[RX], self.mixer[TX]), ('0', '0', '0'))
        self.assertEqual(self.state(), {'want': False, 'on': False, 'failed': False})
        self.assertFalse(self.state('audio')['in_call'])

    def test_the_link_comes_first(self):
        self.a.route(); self.a.open()
        self.link = False
        self.events.clear()
        M.control_line(self.a, 'bluetooth 1')
        self.assertEqual(self.events, [])
        self.assertTrue(self.on_phone())

    def test_ready_before_the_call_is_answered(self):
        self.a.route()
        M.control_line(self.a, 'bluetooth 1')
        self.assertNotIn(('open', 1, 8000), self.events)
        self.a.open()
        self.assertEqual(self.events[-1], ('open', 1, 8000))
        self.assertNotIn(('amp', True), self.events)

    def test_the_headset_goes_away(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        self.a.check_bluetooth()
        self.assertTrue(self.on_headset())
        self.link = False
        self.a.check_bluetooth()
        self.assertTrue(self.on_phone())
        self.assertTrue(self.a.is_open)
        self.assertEqual(self.events[-2:], [('open', 2, 48000), ('amp', True)])
        self.assertEqual(self.state('audio'), {'in_call': True, 'route': 'earpiece'})

    def test_a_short_gap_in_the_link_moves_nothing(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        answers = iter([False, True])
        self.a.bt_link = lambda: next(answers)
        self.a.check_bluetooth()
        self.assertTrue(self.on_headset())

    def test_the_session_never_sees_the_call_end_while_it_moves(self):
        self.a.route(); self.a.open()
        with mock.patch.object(M, 'audio_state_write') as w:
            self.a.set_bluetooth(True); self.a.set_bluetooth(False)
        self.assertTrue(all(c.args[0] for c in w.call_args_list))

    def test_no_path_to_the_headset_falls_back(self):
        self.a.route(); self.a.open()
        self.fail_bt = True
        self.a.set_bluetooth(True)
        self.assertTrue(self.on_phone())
        self.assertTrue(self.a.is_open)
        self.assertFalse(self.state()['on'])

    def test_no_path_to_the_headset_when_the_call_is_answered(self):
        """The link opened while it rang; the voice path to it does not. The call must not stay silent."""
        self.a.route()
        M.control_line(self.a, 'bluetooth 1')
        self.fail_bt = True
        for _ in range(3):                # Controller.step tries again every 5 s and ignores the result
            if not self.a.is_open:
                self.a.open()
        self.assertTrue(self.a.is_open, 'no sound at all for as long as the link is up')
        self.assertTrue(self.on_phone())

    def test_a_failed_path_is_not_tried_again_and_again(self):
        """op7t-bt-call repeats 'bluetooth 1' twice a second for 8 s; each try cuts the running call."""
        self.a.route(); self.a.open()
        self.fail_bt = True
        self.events.clear()
        for _ in range(16):
            M.control_line(self.a, 'bluetooth 1')
        self.assertLessEqual(self.events.count(('close',)), 2, 'the call on the earpiece was cut each time')

    def test_after_a_failure_the_call_stays_on_the_phone_and_the_next_one_may_try(self):
        self.a.route()
        M.control_line(self.a, 'bluetooth 1')
        self.fail_bt = True
        self.a.open()
        self.assertEqual(self.state(), {'want': True, 'on': False, 'failed': True})
        self.assertEqual(self.state('audio'), {'in_call': True, 'route': 'earpiece'})
        self.fail_bt = False
        M.control_line(self.a, 'bluetooth 1'); M.control_line(self.a, 'speaker 1'); M.control_line(self.a, 'speaker 0')
        self.assertTrue(self.on_phone() and self.a.is_open)
        self.assertTrue(self.state()['failed'])
        self.a.close(); self.a.unroute(); self.a.route(); self.a.open()
        self.assertFalse(self.state()['failed'])
        M.control_line(self.a, 'bluetooth 1')
        self.assertTrue(self.on_headset())

    def test_a_failure_while_muted_stays_muted(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        self.fail_bt = True
        M.control_line(self.a, 'mute 1')
        self.assertTrue(self.on_phone() and self.a.is_open)
        self.assertEqual(self.mixer['AMIC MUX0'], 'ZERO')

    def test_a_call_that_ends_without_a_voice_path_is_over(self):
        """The move fails and the earpiece doesn't open again either; then the caller hangs up."""
        self.a.route(); self.a.open()
        with mock.patch.object(M.VoicePcm, 'open', lambda a: False):
            self.a.set_bluetooth(True)
        self.a.close(); self.a.unroute()      # Controller.step at the end of the call
        self.assertFalse(self.state('audio')['in_call'], 'the phone thinks it is in a call until the next one')

    def test_mute_never_leaves_the_headset_microphone_open(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        M.control_line(self.a, 'mute 1')
        self.assertEqual((self.mixer[TX], self.mixer[PTX], self.mixer['AMIC MUX0']), ('0', '1', 'ZERO'))
        self.assertEqual(self.mixer[RX], '1')            # the other side is still heard
        M.control_line(self.a, 'mute 0')
        self.assertTrue(self.on_headset())

    def test_muted_on_the_phone_stays_muted_on_the_headset_and_back(self):
        self.a.route(); self.a.open(); M.control_line(self.a, 'mute 1')
        self.a.set_bluetooth(True)
        self.assertEqual((self.mixer[TX], self.mixer['AMIC MUX0']), ('0', 'ZERO'))
        self.link = False; self.a.check_bluetooth()
        self.assertEqual(self.mixer['AMIC MUX0'], 'ZERO')

    def test_speaker_and_back(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        self.assertTrue(M.control_line(self.a, 'speaker 1'))
        self.assertTrue(self.on_phone() and self.a.speaker)
        self.assertNotIn(('amp', True), self.events[self.events.index((RX, '1')):])   # both amps play
        M.control_line(self.a, 'speaker 0')
        self.assertTrue(self.on_headset())
        M.control_line(self.a, 'speaker 1')
        self.link = False
        M.control_line(self.a, 'speaker 0')
        self.assertTrue(self.on_phone() and not self.a.speaker)

    def test_off_by_default_and_without_kernel_support(self):
        self.assertEqual(load('op7t-call-audio').BLUETOOTH, '')
        for switch, kernel in (('', '8000'), ('1', None)):
            self.mixer.clear(); self.kernel = kernel
            with mock.patch.object(M, 'BLUETOOTH', switch):
                self.a.route(); self.a.open(); M.control_line(self.a, 'bluetooth 1'); self.a.check_bluetooth()
                self.a.close(); self.a.unroute()
            self.assertFalse([n for n in self.mixer if 'SLIMBUS_7' in n])
            self.assertFalse(os.path.exists(self.d + '/bluetooth.json'))

    def test_the_volume_step_of_the_earpiece_is_left_alone(self):
        self.a.route(); self.a.open(); self.a.set_bluetooth(True)
        with mock.patch.object(M, 'CELLULAR_FLAG', self.d), mock.patch.object(M, 'volume_save') as save, \
                mock.patch('sys.stderr'), mock.patch('sys.stdout'):
            self.assertEqual(M.cmd_call_volume(['set', '9']), 4)
            self.assertEqual(M.cmd_call_volume(['get', '--json']), 0)
        save.assert_not_called()

    def test_link_list_from_the_kernel(self):
        def conns(*rows):
            def ioctl(s, req, buf):
                self.assertEqual(req, 0x800448D4)
                struct.pack_into('=HH', buf, 0, 0, len(rows))
                for i, (kind, state) in enumerate(rows):
                    struct.pack_into('=H6sBBHI', buf, 4 + 16 * i, 3, b'\1' * 6, kind, 1, state, 0)
            return mock.patch('fcntl.ioctl', side_effect=ioctl)
        with mock.patch('socket.socket'):
            for rows, want in (((), False), (((1, 1),), False), (((1, 1), (2, 1)), True), (((0, 1),), True), (((2, 5),), False)):
                with conns(*rows):
                    self.assertEqual(M.sco_link_up(), want, rows)


class RealOpen(unittest.TestCase):
    """VoicePcm.open itself, with only the ALSA library faked: each step that can fail on the way to the headset"""

    def call(self, fail, only_headset=True):
        d = tempfile.mkdtemp()
        a = M.VoicePcmAudio.__new__(M.VoicePcmAudio)
        a.pcms, a.speaker, a.mic_muted, a.gain_saved, a.routed = [], False, False, {}, True
        a.VP, a.UL, a.a = M.ctypes.c_void_p, M.ctypes.c_ulong, mock.Mock()
        a.a.snd_strerror.return_value = b'faked'
        for f in ('open', 'set_params', 'start'):
            def answer(*_, f=f):
                return -5 if f == fail and (a.bluetooth or not only_headset) else 0
            getattr(a.a, 'snd_pcm_' + f).side_effect = answer
        a.bluetooth = a.bt_capable = True
        self.audio = []
        with mock.patch.object(M, 'cset'), mock.patch.object(M, 'log'), mock.patch.object(M.time, 'sleep'), \
                mock.patch.object(M, 'tfa_set_mute'), mock.patch.object(a, 'device', return_value='hw:x,4'), \
                mock.patch.object(M, 'BT_STATE', d + '/bt'), \
                mock.patch.object(M, 'audio_state_write', side_effect=lambda *x: self.audio.append(x)):
            ok = a.open()
        return a, ok

    def test_each_failure_ends_on_the_earpiece(self):
        for step in ('open', 'set_params', 'start'):
            a, ok = self.call(step)
            self.assertTrue(ok and a.is_open and a.bt_failed and not a.bluetooth, step)
            self.assertEqual(a.a.snd_pcm_set_params.call_args_list[-2].args[3:5], (2, 48000), step)
            self.assertEqual(self.audio, [(True, 'earpiece')], step)       # never "the call is over"

    def test_no_failure(self):
        a, ok = self.call(None)
        self.assertTrue(ok and a.bluetooth and not a.bt_failed)
        self.assertEqual(self.audio, [(True, 'bluetooth')])

    def test_the_phone_fails_too_and_is_tried_again_later(self):
        a, ok = self.call('open', only_headset=False)
        self.assertFalse(ok or a.is_open or a.bluetooth)      # Controller.step opens the earpiece again after 5 s


A2DP, CVSD = {'index': 1, 'name': 'a2dp-sink'}, {'index': 7, 'name': 'headset-head-unit-cvsd'}


def device(profile, profiles=(A2DP, {'index': 8, 'name': 'headset-head-unit', 'description': 'x (HSP/HFP, codec mSBC)'}, CVSD)):
    return {'id': 60, 'type': 'PipeWire:Interface:Device', 'info': {'props': {'device.api': 'bluez5'},
            'params': {'EnumProfile': list(profiles), 'Profile': [profile]}}}


class Session(unittest.TestCase):
    def setUp(self):
        self.t, self.cmds, self.told, self.want, self.on = 0.0, [], [], True, False
        self.failed = False
        self.dump, self.link_after, self.autoswitch = [device(A2DP)], 2, 'true'

        def run(argv):
            self.cmds.append(' '.join(argv))
            if argv[0] == 'pw-dump':
                return 0, json.dumps(self.dump)
            if argv[:2] == ['wpctl', 'settings'] and len(argv) == 3:
                return 0, 'Value: %s\n' % self.autoswitch
            return 0, ''

        def tell(line):
            self.told.append(line)
            self.on = len(self.told) > self.link_after
        self.l = B.Link(run=run, tell=tell, state=lambda: (self.want, self.on, self.failed),
                        sleep=lambda s: setattr(self, 't', self.t + s), now=lambda: self.t)
        p = mock.patch.object(B, 'log'); p.start(); self.addCleanup(p.stop)

    def sets(self):
        return [c for c in self.cmds if c.startswith('pw-cli')]

    def test_begin_and_end(self):
        self.assertTrue(self.l.begin())
        self.assertEqual(self.sets()[:2], ['pw-cli set-param 60 Profile { index: 7, save: false }',
                                           'pw-cli set-param 60 Props { bluetoothOffloadActive: true }'])
        self.assertIn('wpctl settings bluetooth.autoswitch-to-headset-profile false', self.cmds)
        self.cmds.clear()
        self.l.end()
        self.assertEqual(self.sets(), ['pw-cli set-param 60 Props { bluetoothOffloadActive: false }',
                                       'pw-cli set-param 60 Profile { index: 1, save: false }'])
        self.assertEqual(self.cmds[-1], 'wpctl settings bluetooth.autoswitch-to-headset-profile true')
        self.cmds.clear(); self.l.end()
        self.assertEqual(self.cmds, [])

    def test_no_headset_changes_nothing(self):
        for self.dump in ([], [device(A2DP, [A2DP])]):
            self.cmds.clear()
            self.assertFalse(self.l.begin())
            self.assertEqual((self.cmds, self.told), (['pw-dump --no-colors'], []))

    def test_no_link_puts_everything_back(self):
        self.link_after = 1000
        self.assertFalse(self.l.begin())
        self.assertLess(self.t, B.LINK_TIMEOUT + 1)
        self.assertEqual(self.sets()[-1], 'pw-cli set-param 60 Profile { index: 1, save: false }')
        self.assertIsNone(self.l.headset)

    def test_the_call_ends_while_the_link_opens(self):
        self.link_after, self.want = 1000, False
        self.assertFalse(self.l.begin())
        self.assertEqual((self.told, self.t), ([], 0.0))

    def test_a_failed_voice_path_closes_the_link_at_once(self):
        self.link_after = 1000
        tell = self.l.tell
        self.l.tell = lambda line: (tell(line), setattr(self, 'failed', True))
        self.assertFalse(self.l.begin())
        self.assertEqual(self.told, ['bluetooth 1'])
        self.assertLess(self.t, 1)
        self.assertEqual(self.sets()[-2:], ['pw-cli set-param 60 Props { bluetoothOffloadActive: false }',
                                            'pw-cli set-param 60 Profile { index: 1, save: false }'])

    def test_a_headset_that_left_and_a_setting_that_was_off(self):
        self.autoswitch = 'false'
        self.l.begin(); self.dump = []; self.cmds.clear(); self.l.end()
        self.assertFalse([c for c in self.cmds if 'Profile' in c or c.startswith('wpctl')])

    def test_only_cvsd(self):
        self.assertEqual(B.find_headset([device(A2DP)])['call'], 7)
        only = {'index': 9, 'name': 'headset-head-unit', 'description': 'Headset Head Unit (HSP/HFP, codec CVSD)'}
        self.assertEqual(B.find_headset([device(A2DP, [A2DP, only])])['call'], 9)
        msbc = {'index': 9, 'name': 'headset-head-unit', 'description': 'Headset Head Unit (HSP/HFP, codec mSBC)'}
        self.assertIsNone(B.find_headset([device(A2DP, [A2DP, msbc])]))


if __name__ == '__main__':
    unittest.main()
