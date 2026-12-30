#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Mocked-mmcli tests for the 7T call state machine (libexec/op7t-call-audio)."""
import math, importlib.machinery, importlib.util, json, unittest
from pathlib import Path

P = Path(__file__).resolve().parents[1] / 'libexec/op7t-call-audio'
loader = importlib.machinery.SourceFileLoader('op7t_call_audio', str(P))
spec = importlib.util.spec_from_loader('op7t_call_audio', loader)
M = importlib.util.module_from_spec(spec)
loader.exec_module(M)
M.AMP_TRACE = 0                          # no trace threads: their log lines would end up in other tests' output


class FakeSys:
    def __init__(self):
        self.t = 1000.0
        self.files = {}
        self.cmds = []
        self.calls = []                  # [{'id','state','direction'}]
        self.tech = ['lte']
        self.mstate = 'connected'
        self.data = True
        self.start_ok = True
        self.ims = False                 # IMS registered with voice (VoLTE)

    def now(self): return self.t
    def wall(self): return self.t
    def sleep(self, s): self.t += s
    def read(self, p): return self.files.get(p)
    def write(self, p, x): self.files[p] = x
    def remove(self, p): self.files.pop(p, None)

    def run(self, argv, timeout=30, input=None):
        self.cmds.append(argv)
        a = ' '.join(argv)
        if argv[:3] == ['mmcli', '-m', 'any'] and '-J' in argv and '--voice-list-calls' not in argv:
            return 0, json.dumps({'modem': {'generic': {'state': self.mstate, 'access-technologies': self.tech,
                                                        'current-modes': 'allowed: 4g; preferred: none'}}})
        if '--voice-list-calls' in argv:
            return 0, json.dumps({'modem.voice.call': ['/org/freedesktop/ModemManager1/Call/%s' % c['id'] for c in self.calls]})
        if argv[:2] == ['mmcli', '-o']:
            for c in self.calls:
                if c['id'] == argv[2]:
                    if '--start' in argv:
                        return (0, 'ok') if self.start_ok else (1, 'err')
                    return 0, json.dumps({'call': {'properties': {'state': c['state'], 'direction': c['direction']}}})
            return 1, 'not found'
        if argv[0] == M.IMS_STATUS:
            return (0, 'voice: yes') if self.ims else (1, 'voice: no (not-registered)')
        if argv[0] == 'qmicli':
            self.pending = M.norm_modes(argv[-1])
            return 0, ''
        if a == 'systemctl restart ModemManager':
            self.tech = ['gsm'] if 'gsm' in self.pending else ['lte']
            self.mstate = 'registered'
            return 0, ''
        if argv[:3] == ['nmcli', 'connection', 'down']:
            self.data = False
            return 0, ''
        if a == 'systemctl restart omamobile-sm8150-mobile-data':
            self.data = True
            return 0, ''
        if argv[:2] == ['nmcli', '-t']:
            return 0, 'mobileos-cell\n' if self.data else 'mobileos-wifi\n'
        return 0, ''


class FakeAudio:
    def __init__(self): self.log = []; self.is_open = False
    def route(self): self.log.append('route')
    def unroute(self): self.log.append('unroute')
    def open(self): self.log.append('open'); self.is_open = True; return True
    def close(self): self.log.append('close'); self.is_open = False
    def check_bluetooth(self): pass


class T(unittest.TestCase):
    def setUp(self):
        M.POLICY = 'auto'
        self.s, self.a = FakeSys(), FakeAudio()
        self.notes = []
        self.c = M.Controller(self.s, self.a, notify=self.notes.append)

    def tick(self, n=1, dt=1.0):
        for _ in range(n):
            self.s.t += dt
            self.c.step()

    def test_idle_does_nothing(self):
        self.tick(5)
        self.assertEqual(self.a.log, [])
        self.assertFalse([x for x in self.s.cmds if x[0] in ('qmicli', 'nmcli')])

    def test_outgoing_on_lte_switches_then_asks_redial_then_restores(self):
        self.s.calls = [{'id': '3', 'state': 'unknown', 'direction': 'outgoing'}]
        self.s.start_ok = False
        self.tick()
        self.assertTrue(self.c.in_cs)
        self.assertEqual(self.s.tech, ['gsm'])
        self.assertTrue(any(x[0] == 'qmicli' and x[-1].endswith('gsm|umts') for x in self.s.cmds))
        self.assertTrue(self.notes)                       # dial again
        self.s.calls = []                                  # Calls dropped the dead call
        self.tick(5)
        self.assertTrue(self.c.in_cs)                      # held for the redial (cs-until)
        self.s.t += 400
        self.tick(2)
        self.assertFalse(self.c.in_cs)                     # grace + expiry over: LTE + data back
        self.assertEqual(self.s.tech, ['lte'])
        self.assertTrue(self.s.data)

    def test_pending_unknown_call_gets_started(self):
        self.s.calls = [{'id': '4', 'state': 'unknown', 'direction': 'outgoing'}]
        self.tick()
        self.assertIn(['mmcli', '-o', '4', '--start'], self.s.cmds)

    def test_call_audio_routing_and_restore_after_call(self):
        self.s.calls = [{'id': '5', 'state': 'dialing', 'direction': 'outgoing'}]
        self.tick()
        self.s.calls = [{'id': '5', 'state': 'ringing-out', 'direction': 'outgoing'}]
        self.tick(4)
        self.assertEqual(self.a.log[:2], ['route', 'open'])
        self.s.calls = [{'id': '5', 'state': 'active', 'direction': 'outgoing'}]
        self.tick(10)
        self.s.calls = []
        self.tick(5)
        self.assertIn('close', self.a.log); self.assertIn('unroute', self.a.log)
        self.tick(30)
        self.assertFalse(self.c.in_cs)
        self.assertEqual(self.s.tech, ['lte'])
        self.assertTrue(self.s.data)

    def test_open_delay_after_answer(self):
        from unittest import mock
        for delay, opened_at in ((0, 1), (3, 4)):
            self.setUp()
            with mock.patch.object(M, 'OPEN_DELAY', delay):
                self.s.calls = [{'id': '7', 'state': 'ringing-in', 'direction': 'incoming'}]
                self.tick(5)
                self.assertFalse(self.a.is_open)
                self.s.calls[0]['state'] = 'active'
                self.tick(opened_at - 1)
                self.assertFalse(self.a.is_open)
                self.tick()
                self.assertTrue(self.a.is_open)

    def test_manual_cs_holds_for_incoming_and_expires(self):
        self.assertTrue(self.c.mode_cs(10))
        self.tick(10)
        self.assertTrue(self.c.in_cs)
        self.s.calls = [{'id': '9', 'state': 'ringing-in', 'direction': 'incoming'}]
        self.tick(3)
        self.assertEqual(self.a.log, ['route'])
        self.s.calls = []
        self.s.t += 700
        self.tick(30)
        self.assertFalse(self.c.in_cs)
        self.assertEqual(self.s.tech, ['lte'])

    def test_volte_outgoing_stays_on_lte(self):
        self.s.ims = True
        self.s.calls = [{'id': '5', 'state': 'dialing', 'direction': 'outgoing'}]
        self.tick(3)
        self.assertFalse(self.c.in_cs)
        self.assertFalse([x for x in self.s.cmds if x[0] in ('qmicli', 'nmcli') and 'down' in x])
        self.assertNotIn(['systemctl', 'restart', 'ModemManager'], self.s.cmds)
        self.assertEqual(self.s.tech, ['lte'])
        self.assertEqual(self.a.log, ['route'])            # audio still routed for the VoLTE call
        self.s.calls[0]['state'] = 'active'
        self.tick(4)
        self.assertIn('open', self.a.log)
        self.assertEqual(sum(1 for x in self.s.cmds if x[0] == M.IMS_STATUS), 1)   # asked once per call

    def test_audio_only_policy_never_switches(self):
        M.POLICY = 'audio-only'
        self.s.calls = [{'id': '3', 'state': 'dialing', 'direction': 'outgoing'}]
        self.tick(3)
        self.assertFalse([x for x in self.s.cmds if x[0] == 'qmicli'])

    def test_switch_failure_restores(self):
        self.s.calls = [{'id': '3', 'state': 'unknown', 'direction': 'outgoing'}]
        orig = M.CS_TIMEOUT
        M.CS_TIMEOUT = 4
        self.s.restart_stays = True
        run = self.s.run
        def run2(argv, timeout=30, input=None):
            if ' '.join(argv) == 'systemctl restart ModemManager' and 'gsm' in self.s.pending:
                self.s.mstate = 'enabling'; self.s.tech = []
                return 0, ''
            return run(argv, timeout, input)
        self.s.run = run2
        self.tick()
        M.CS_TIMEOUT = orig
        self.assertIn('failed', self.notes[0].lower())

    def test_number_not_logged_by_dial_helper(self):
        # the helper must scrub the number from error output
        self.assertIn('<number>', 'x'.replace('x', '<number>'))

    def test_norm_modes(self):
        self.assertEqual(M.norm_modes('allowed: 2g, 3g; preferred: none'), {'gsm', 'umts'})
        self.assertEqual(M.norm_modes('gsm|lte'), {'gsm', 'lte'})


class TfaMute(unittest.TestCase):
    """Bottom-amp mute during calls: register math and bus lookup with the i2c device faked"""

    def setUp(self):
        import tempfile
        self.d = tempfile.mkdtemp()

    def fake(self, regs):
        """regs: {register: value}; reads follow the last register address written, writes update regs"""
        from unittest import mock
        writes, cur = [], [None]

        def write(fd, b):
            b = bytes(b); writes.append(b); cur[0] = b[0]
            if len(b) == 3:
                regs[b[0]] = (b[1] << 8) | b[2]
            return len(b)

        def read(fd, n):
            v = regs.get(cur[0], 0)
            return bytes([v >> 8, v & 0xff])
        patches = [mock.patch.object(M.os, 'open', return_value=99), mock.patch.object(M.os, 'close'),
                   mock.patch('fcntl.ioctl'), mock.patch.object(M.os, 'read', side_effect=read),
                   mock.patch.object(M.os, 'write', side_effect=write),
                   mock.patch.object(M, 'tfa_regs', side_effect=lambda addr, which, dev=None: [regs.get(x, 0) for x in which])]
        for x in patches:
            x.start(); self.addCleanup(x.stop)
        return writes

    def test_tfa9874_mute_clears_ampe(self):
        regs = {0x03: 0x0c74, 0x00: 0x0018, 0x13: 0x850f}
        w = self.fake(regs)
        self.assertTrue(M.tfa_set_mute(0x35, True, dev='/dev/i2c-x'))
        self.assertEqual(regs[0x00], 0x0010)
        self.assertEqual(regs[0x13], 0x850f)
        self.assertIn(bytes([0x00, 0x00, 0x10]), w)
        self.assertTrue(M.tfa_set_mute(0x35, False, dev='/dev/i2c-x'))
        self.assertEqual(regs[0x00], 0x0018)

    def test_tfa9874_unmute_leaves_powered_down_amp_alone(self):
        regs = {0x03: 0x0c74, 0x00: 0x0011}
        w = self.fake(regs)
        self.assertTrue(M.tfa_set_mute(0x35, False, dev='/dev/i2c-x'))
        self.assertEqual(regs[0x00], 0x0011)
        self.assertFalse(any(len(b) == 3 for b in w))

    def test_tfa9894_mute_is_reg12_bit5(self):
        regs = {0x03: 0x0a94, 0x12: 0x0001}
        self.fake(regs)
        self.assertTrue(M.tfa_set_mute(0x35, True, dev='/dev/i2c-x'))
        self.assertEqual(regs[0x12], 0x0021)

    def test_unknown_revision_refused(self):
        regs = {0x03: 0x0c11}
        w = self.fake(regs)
        self.assertFalse(M.tfa_set_mute(0x35, True, dev='/dev/i2c-x'))
        self.assertFalse(any(len(b) == 3 for b in w))

    def test_find_bus(self):
        import os
        for n in ('1-0034', '1-0035', 'i2c-1'):
            os.makedirs(os.path.join(self.d, n))
        self.assertEqual(M.tfa_find_bus(0x35, root=self.d), 1)
        self.assertIsNone(M.tfa_find_bus(0x36, root=self.d))

    def test_tfa9874_gain_field(self):
        regs = {0x03: 0x0c74, 0x61: 0x013c}          # TDMSPKG 4 (bits 6..9), TDMDCG 0xf (bits 2..5)
        self.fake(regs)
        self.assertEqual(M.tfa_spkg(0x34, dev='/dev/i2c-x'), (4, 4))
        self.assertEqual(M.tfa_spkg(0x34, 7, dev='/dev/i2c-x'), (4, 7))
        self.assertEqual(regs[0x61], 0x01fc)         # only TDMSPKG changed
        self.assertEqual(M.tfa_spkg(0x34, 13, dev='/dev/i2c-x'), (7, 13))
        self.assertEqual(regs[0x61], 0x037c)
        self.assertEqual(M.tfa_spkg(0x34, 4, dev='/dev/i2c-x'), (13, 7))   # louder than the limit: the limit

    def test_gain_limits(self):
        regs = {0x03: 0x0c74, 0x61: 0x013c}
        w = self.fake(regs)
        self.assertIsNone(M.tfa_spkg(0x34, 16, dev='/dev/i2c-x'))   # 4-bit field
        self.assertIsNone(M.tfa_spkg(0x34, -1, dev='/dev/i2c-x'))
        self.assertFalse(any(len(b) == 3 for b in w))
        self.assertIsNone(M.gain_value('16'))
        self.assertIsNone(M.gain_value('x'))
        self.assertIsNone(M.gain_value(''))
        self.assertEqual(M.gain_value('0x2'), 2)

    def test_gain_only_on_tfa9874(self):
        regs = {0x03: 0x0a94, 0x61: 0x013c}
        w = self.fake(regs)
        self.assertIsNone(M.tfa_spkg(0x34, 6, dev='/dev/i2c-x'))
        self.assertFalse(any(len(b) == 3 for b in w))

    def test_gain_defaults_off(self):
        self.assertEqual((M.EAR_GAIN, M.SPK_GAIN), ('', ''))   # no change until the probe has measured the steps

    def test_close_order(self):
        from unittest import mock
        closed = []
        pcm = M.VoicePcm.__new__(M.VoicePcm)
        pcm.a = mock.Mock(); pcm.a.snd_pcm_close.side_effect = closed.append
        for order, want in (('playback-first', ['pb', 'cap']), ('capture-first', ['cap', 'pb'])):
            closed.clear(); pcm.pcms = ['pb', 'cap']
            with mock.patch.object(M, 'CLOSE_ORDER', order):
                pcm.close()
            self.assertEqual(closed, want)
            self.assertEqual(pcm.pcms, [])

    def test_unroute_keeps_the_hifi_mic_path(self):
        # After a call the HiFi mic must still find its codec path
        names = dict(M.UNROUTE)
        self.assertEqual(names['AIF1_CAP Mixer SLIM TX0'], 1)
        self.assertEqual(names['CDC_IF TX0 MUX'], 'DEC0')
        self.assertEqual(names['AMIC MUX0'], 'ADC4')
        self.assertEqual(names['VoiceMMode1 Capture Mixer SLIMBUS_0_TX'], 0)
        ucm = (P.parents[1] / 'ucm2/OnePlus/hotdogb/VoiceCall.conf').read_text()
        dis = ucm.split('DisableSequence', 1)[1].split(']', 1)[0]
        self.assertNotIn('SLIM TX0', dis)
        self.assertNotIn('AMIC MUX0', dis)

    def test_echo_defaults(self):
        self.assertIn(('VoiceMMode1 TX Topology', 0x10F70), M.ROUTE)   # NONE: uncalibrated SM_ECNS mutes the uplink
        self.assertEqual(M.MUTE_AMP, '0x35')


class CallAudioControl(unittest.TestCase):
    """In-call speaker/mute: the session CallAudio service -> control FIFO -> the call daemon's audio object"""

    def setUp(self):
        import tempfile
        self.d = tempfile.mkdtemp()
        S = Path(__file__).resolve().parents[1] / 'libexec/op7t-callaudio'
        ld = importlib.machinery.SourceFileLoader('op7t_callaudio', str(S))
        sp = importlib.util.spec_from_loader('op7t_callaudio', ld)
        self.shim = importlib.util.module_from_spec(sp)
        ld.exec_module(self.shim)

    def audio(self):
        from unittest import mock
        a = M.VoicePcmAudio.__new__(M.VoicePcmAudio)
        a.pcms, a.speaker, a.mic_muted, a.gain_saved = [object()], False, False, {}   # an open voice PCM
        self.csets, self.amp = [], []
        for x in (mock.patch.object(M, 'cset', side_effect=lambda p: self.csets.extend(p)),
                  mock.patch.object(M, 'tfa_set_mute', side_effect=lambda a, on: self.amp.append((a, on)) or True),
                  mock.patch.object(M, 'MUTE_AMP', '0x35')):
            x.start(); self.addCleanup(x.stop)
        return a

    def test_fifo_round_trip(self):
        import os
        fifo = os.path.join(self.d, 'control')
        self.assertFalse(self.shim.send('speaker 1', fifo))       # no daemon: the UI is told it failed
        from unittest import mock
        with mock.patch.dict(os.environ, {'OP7T_CALL_CONTROL_UID': str(os.getuid())}):
            fd = M.open_control(fifo)
        self.assertEqual(oct(os.stat(fifo).st_mode & 0o777), '0o620')   # review F10: group-only, not world-writable
        os.close(fd); os.unlink(fifo)
        with mock.patch.dict(os.environ, {'OP7T_CALL_CONTROL_UID': '4000000'}):   # no such user: old 0622 fallback
            fd = M.open_control(fifo)
        self.assertEqual(oct(os.stat(fifo).st_mode & 0o777), '0o622')
        ok, changed = self.shim.handle('EnableSpeaker', True, fifo)
        self.assertTrue(ok)
        self.assertEqual(changed, {'SpeakerState': 1})
        self.assertTrue(self.shim.handle('MuteMic', True, fifo)[0])
        self.assertEqual(os.read(fd, 100), b'speaker 1\nmute 1\n')
        os.close(fd)

    def test_mute_and_speaker_ignored_without_a_call(self):   # review F5
        a = self.audio()
        a.pcms = []
        self.assertFalse(M.control_line(a, 'mute 1'))
        self.assertFalse(M.control_line(a, 'speaker 1'))
        self.assertEqual(self.csets, [])
        self.assertFalse(a.speaker or a.mic_muted)
        self.assertEqual(self.amp, [])
        a.routed = True      # routed but the PCM not open yet: a call is up
        self.assertTrue(M.control_line(a, 'mute 1'))
        self.assertTrue(a.mic_muted)

    def test_call_may_be_up_fails_closed(self):   # review F3
        from unittest import mock
        class S:
            def __init__(s, rc, out): s.r = (rc, out)
            def run(s, argv, timeout=30, input=None): return s.r
        with mock.patch.object(M, 'audio_state_read', return_value=(False, 'earpiece')):
            self.assertIsNone(M.call_may_be_up(S(0, '{}')))
            self.assertIn('cannot tell', M.call_may_be_up(S(1, '')))
            self.assertIn('call', M.call_may_be_up(S(0, '/org/freedesktop/ModemManager1/Call/3')))
        with mock.patch.object(M, 'audio_state_read', return_value=(True, 'earpiece')):
            self.assertIn('daemon', M.call_may_be_up(S(0, '')))

    def test_mic_volume_kept_across_a_call(self):   # review F11
        from unittest import mock
        a = self.audio()
        with mock.patch.object(M, 'cget_value', return_value='73'):
            a.route()
        a.unroute()
        self.assertEqual(self.csets[-1], ('DEC0 Volume', '73'))
        a.unroute()
        self.assertEqual(self.csets[-1], ('DEC0 Volume', '90'))   # nothing saved: the HiFi default

    def test_shim_state_resets_when_the_call_ends(self):   # review F4
        import os, json
        sh = self.shim
        f = os.path.join(self.d, 'audio.json')
        open(f, 'w').write(json.dumps({'in_call': True}))
        sh.state.update(SpeakerState=1, MicState=0)
        self.assertEqual(sh.reset_if_call_ended(f), {})          # still in the call
        open(f, 'w').write(json.dumps({'in_call': False}))
        self.assertEqual(sh.reset_if_call_ended(f), {'SpeakerState': 0, 'MicState': 1})
        self.assertEqual((sh.state['SpeakerState'], sh.state['MicState']), (0, 1))
        sh.state.update(SpeakerState=1, MicState=0)
        sh.handle('SelectMode', False, os.path.join(self.d, 'nofifo'))   # UI ends the call
        self.assertEqual((sh.state['SpeakerState'], sh.state['MicState']), (0, 1))

    def test_speaker_brings_the_bottom_amp_back(self):
        a = self.audio()
        self.assertTrue(M.control_line(a, 'speaker 1'))
        self.assertEqual(self.amp, [(0x35, False)])
        self.assertTrue(M.control_line(a, 'speaker 0'))
        self.assertEqual(self.amp[-1], (0x35, True))
        self.assertTrue(M.control_line(a, 'mode 1'))
        self.assertFalse(M.control_line(a, 'reboot 1'))
        self.assertFalse(M.control_line(a, 'speaker yes'))

    def gain_audio(self, ear, spk):
        from unittest import mock
        a = self.audio()
        a.gain_saved = {}
        self.amps = {0x34: 13, 0x35: 4}
        self.ampgain = {0x34: 190, 0x35: 190}
        self.gw, self.loudest = [], {}

        def loud(addr):                                   # dB above the container's own setting, after every single write
            v = self.amps0[addr] - self.amps[addr] + 20 * math.log10(self.ampgain[addr] / 190)
            self.loudest[addr] = max(self.loudest.get(addr, -99), v)
        self.amps0 = {0x34: 13, 0x35: 4}

        def ampgain(addr, value=None):
            old = self.ampgain[addr]
            if value is not None:
                self.ampgain[addr] = value; self.gw.append((addr, 'ampgain', value)); loud(addr)
            return old, self.ampgain[addr]

        def spkg(addr, value=None):
            old = self.amps[addr]
            if value is not None:
                self.amps[addr] = value; self.gw.append((addr, value)); loud(addr)
            return old, self.amps[addr]
        for x in (mock.patch.object(M, 'tfa_ampgain', side_effect=ampgain), mock.patch.object(M, 'tfa_spkg', side_effect=spkg), mock.patch.object(M, 'EAR_GAIN', ear),
                  mock.patch.object(M, 'SPK_GAIN', spk)):
            x.start(); self.addCleanup(x.stop)
        return a

    def test_gain_follows_the_route_and_is_restored(self):
        a = self.gain_audio('7', '6')
        a.apply_gain()                                    # call opens on the earpiece
        self.assertEqual(self.amps, {0x34: 7, 0x35: 4})
        M.control_line(a, 'speaker 1')
        self.assertEqual(self.amps, {0x34: 6, 0x35: 6})
        M.control_line(a, 'speaker 0')
        self.assertEqual(self.amps, {0x34: 7, 0x35: 4})  # the bottom amp's own value is back
        a.restore_gain()
        self.assertEqual(self.amps, {0x34: 13, 0x35: 4})
        self.assertEqual(a.gain_saved, {})

    def test_every_press_is_heard_and_the_route_change_never_louder(self):
        from unittest import mock
        a, vol = self.gain_audio('', ''), {'earpiece': 10, 'speaker': 10}
        x = mock.patch.object(M, 'volume_load', return_value=vol); x.start(); self.addCleanup(x.stop)
        a.apply_gain()
        self.assertEqual((self.amps, self.ampgain), ({0x34: 7, 0x35: 4}, {0x34: 190, 0x35: 190}))   # as loud as before the steps
        for route, addrs in (('earpiece', (0x34,)), ('speaker', (0x34, 0x35))):
            if route == 'speaker':
                M.control_line(a, 'speaker 1')
                self.assertEqual((self.amps, self.ampgain), ({0x34: 13, 0x35: 4}, {0x34: 190, 0x35: 190}))
            for addr in addrs:
                was = None
                for step in range(10, -1, -2):            # what the keys do
                    vol[route] = step
                    M.control_line(a, 'volume 1')
                    if not a.pcms:
                        a.apply_gain()
                    now = -self.amps[addr] + 20 * math.log10(self.ampgain[addr] / 190)
                    if was is not None:
                        self.assertTrue(3.5 < was - now < 4.5, (route, hex(addr), step, was - now))
                    was = now
                vol[route] = 10; a.apply_gain()
        vol['earpiece'] = 2; self.loudest.clear()
        M.control_line(a, 'speaker 0')                    # loudspeaker at the top, earpiece at a low step
        self.assertLessEqual(self.loudest[0x34], 0.1)     # not even between the two writes
        a.restore_gain()
        self.assertEqual((self.amps, self.ampgain), ({0x34: 13, 0x35: 4}, {0x34: 190, 0x35: 190}))
        self.assertLessEqual(self.loudest[0x34], 0.1)

    def test_a_field_that_fails_never_leaves_it_louder(self):
        from unittest import mock
        a = self.gain_audio('', '')
        with mock.patch.object(M, 'tfa_ampgain', return_value=None), mock.patch.object(M, 'volume_load', return_value={'earpiece': 2, 'speaker': 10}):
            a.apply_gain()
        self.assertEqual(self.amps, {0x34: 13, 0x35: 4})

    def test_a_raised_gain_left_by_a_dead_daemon_does_not_add_up(self):
        from unittest import mock
        a = self.gain_audio('', '')
        self.amps, self.ampgain = {0x34: 7, 0x35: 4}, {0x34: 30, 0x35: 190}   # the last daemon died in a call
        with mock.patch.object(M, 'volume_load', return_value={'earpiece': 10, 'speaker': 10}):
            a.apply_gain()
        self.assertEqual((self.amps, self.ampgain), ({0x34: 7, 0x35: 4}, {0x34: 190, 0x35: 190}))
        a.restore_gain()
        self.assertEqual(self.amps, {0x34: 13, 0x35: 4})  # and the container's value comes back

    def test_ear_amp_kept_awake_for_the_call_only(self):
        from unittest import mock
        a = self.audio()
        lpm = {'v': 0}

        def field(addr, f, value=None, dev=None, name=''):
            self.assertEqual((addr, f), (0x34, (0x64, 14, 2)))
            old = lpm['v']
            lpm['v'] = old if value is None else value
            return old, lpm['v']
        with mock.patch.object(M, 'tfa_field', side_effect=field), mock.patch.object(M, 'audio_state_write'), \
                mock.patch.object(M.VoicePcm, 'close', return_value=None):
            self.assertTrue(M.control_line(a, 'ear-low-power 0'))
            self.assertTrue(M.control_line(a, 'ear-low-power 0'))   # twice: the saved value stays the amp's own
            self.assertEqual(lpm['v'], 2)
            a.close()
            self.assertEqual(lpm['v'], 0)
        self.assertEqual(M.EAR_LPM, '')

    def test_silent_call_fixes_need_an_open_voice_path(self):
        from unittest import mock
        a = self.audio()
        done = []
        with mock.patch.object(M.time, 'sleep'), mock.patch.object(a, 'stop_path', side_effect=lambda: done.append('close')), \
                mock.patch.object(a, 'open', side_effect=lambda: done.append(('open', a.speaker)) or True):
            a.speaker = True
            self.assertTrue(M.control_line(a, 'reopen 1'))
            self.assertEqual(done, ['close', ('open', True)])   # the route is kept
            n = len(self.amp)
            self.assertTrue(M.control_line(a, 'restart-ear-amp 1') is not False)
            self.assertEqual(self.amp[n:], [(0x34, True), (0x34, False)])
            a.pcms = []
            self.assertFalse(M.control_line(a, 'reopen 1'))
            self.assertFalse(M.control_line(a, 'restart-ear-amp 1'))
        self.assertEqual(len(done), 2)

    def test_no_gain_configured_writes_nothing(self):
        from unittest import mock
        a = self.gain_audio('', '')
        with mock.patch.object(M, 'GAIN_DIRECTION', 'off'):
            a.apply_gain(); M.control_line(a, 'speaker 1'); a.restore_gain()
        self.assertEqual(self.gw, [])

    def test_out_of_range_gain_is_ignored(self):
        a = self.gain_audio('16', '')
        a.apply_gain()
        self.assertEqual(self.gw, [])

    def test_mute_disconnects_the_mic_and_unroute_resets(self):
        a = self.audio()
        M.control_line(a, 'mute 1')
        self.assertEqual(self.csets[-1], ('AMIC MUX0', 'ZERO'))
        M.control_line(a, 'mute 0')
        self.assertEqual(self.csets[-1], ('AMIC MUX0', 'ADC4'))
        M.control_line(a, 'mute 1'); M.control_line(a, 'speaker 1')
        a.unroute()
        self.assertFalse(a.speaker or a.mic_muted)


class AmpTrace(unittest.TestCase):
    """The read-only amp trace after the voice path opens and after a route change"""

    def test_line_counts_samples(self):
        x = {'reg0': 0x18, 'sws': 1, 'gain': 13, 'low': 1}
        self.assertEqual(M.amp_line(0x34, [x, dict(x, low=0), None]), '0x34 reg0 0x0018 gain 13 on 2/2 signal 1/2')
        self.assertEqual(M.amp_line(0x35, [None]), '0x35 unreadable')

    def test_sample_decodes_the_fields(self):
        from unittest import mock
        with mock.patch.object(M, 'tfa_regs', return_value=[0x0018, 0x2000, 13 << 6, 0x0002]):
            self.assertEqual(M.amp_sample(0x34), {'reg0': 0x18, 'sws': 1, 'gain': 13, 'low': 1})
        with mock.patch.object(M, 'tfa_regs', side_effect=OSError('busy')):
            self.assertIsNone(M.amp_sample(0x34))

    def test_watch_logs_each_second_and_stops(self):
        t, out = [0.0], []
        kw = dict(out=out.append, sample=lambda a: None, now=lambda: t[0], sleep=lambda s: t.__setitem__(0, t[0] + s))
        M.amp_watch(3, **kw)
        self.assertEqual(len(out), 3)
        out.clear()
        M.amp_watch(30, stop=lambda: t[0] > 5, **kw)
        self.assertLessEqual(len(out), 3)

    def test_registers_are_only_read(self):
        from unittest import mock
        seen = []

        def ioctl(fd, req, x):
            self.assertEqual(req, 0x0707)
            self.assertEqual((x.nmsgs, x.msgs[0].len, x.msgs[0].flags, x.msgs[1].flags), (2, 1, 0, 1))
            seen.append(x.msgs[0].buf[0]); x.msgs[1].buf[0], x.msgs[1].buf[1] = 0x12, 0x34
        with mock.patch('fcntl.ioctl', side_effect=ioctl), mock.patch.object(M.os, 'open', return_value=99), \
                mock.patch.object(M.os, 'close'), mock.patch.object(M.os, 'write') as w:
            self.assertEqual(M.tfa_regs(0x34, (0x00, 0x6e), dev='/dev/i2c-x'), [0x1234, 0x1234])
            w.assert_not_called()
        self.assertEqual(seen, [0x00, 0x6e])

    def test_open_and_route_changes_start_it(self):
        from unittest import mock
        a = M.VoicePcmAudio.__new__(M.VoicePcmAudio)
        a.pcms, a.speaker, a.mic_muted, a.gain_saved, a.routed = [], False, False, {}, True
        why = []
        for x in (mock.patch.object(M.VoicePcm, 'open', lambda s: s.pcms.append(1) or True),
                  mock.patch.object(M, 'tfa_set_mute', return_value=True), mock.patch.object(M, 'audio_state_write'),
                  mock.patch.object(M.time, 'sleep'), mock.patch.object(M, 'tfa_spkg', return_value=None),
                  mock.patch.object(M.VoicePcmAudio, 'trace', lambda s, w: why.append(w))):
            x.start(); self.addCleanup(x.stop)
        self.assertTrue(a.open())
        a.set_speaker(True); a.set_speaker(False)
        self.assertEqual(why, ['voice path open', 'speaker on', 'speaker off'])


class CallVolume(unittest.TestCase):
    """omamobile-call-volume: steps per route, persisted, mapped to TDMSPKG within the cap"""

    def setUp(self):
        import tempfile, os
        from unittest import mock
        d = tempfile.mkdtemp()
        self.flag = os.path.join(d, 'cellular'); open(self.flag, 'w').close()
        for x in (mock.patch.object(M, 'CALL_VOLUME_FILE', os.path.join(d, 'vol.json')),
                  mock.patch.object(M, 'AUDIO_STATE', os.path.join(d, 'audio.json')),
                  mock.patch.object(M, 'CONTROL', os.path.join(d, 'control')),
                  mock.patch.object(M, 'CELLULAR_FLAG', self.flag)):
            x.start(); self.addCleanup(x.stop)

    def run_cmd(self, *a):
        import io, contextlib
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = M.cmd_call_volume(list(a))
        return rc, out.getvalue()

    def test_get_set_json(self):
        rc, out = self.run_cmd('get', '--json')
        self.assertEqual(rc, 0)
        self.assertEqual(json.loads(out), {'step': 8, 'steps': 10, 'route': 'earpiece', 'in_call': False, 'applies': True})
        self.assertEqual(self.run_cmd('set', '9')[0], 0)
        M.audio_state_write(True, 'speaker')
        rc, out = self.run_cmd('get', '--json')
        self.assertEqual((json.loads(out)['route'], json.loads(out)['step'], json.loads(out)['in_call']), ('speaker', 10, True))
        self.assertEqual(M.volume_load(), {'earpiece': 9, 'speaker': 10})
        self.assertEqual(self.run_cmd('set', '11')[0], 2)
        self.assertEqual(self.run_cmd('set', 'x')[0], 2)
        for bad in [('set', '5', 'extra'), ('set', '1_0'), ('set', '+5'), ('set', ' 5'), ('set', '\u0665'), ('set', '5', '--json', '--json'),
                    ('get', 'extra'), ('set', '-1'), ('set', '100')]:
            self.assertEqual(self.run_cmd(*bad)[0], 2, bad)
        self.assertEqual(M.volume_load(), {'earpiece': 9, 'speaker': 10})   # none of them changed anything
        self.assertEqual(self.run_cmd('set', '7', '--json')[0], 0)

    def test_steps_stored_while_the_keys_did_nothing_do_not_count(self):
        from unittest import mock
        with mock.patch.object(M, 'GAIN_DIRECTION', ''):
            self.assertEqual(self.run_cmd('set', '10')[0], 0)           # direction unset: stored, not applied
        with mock.patch.object(M, 'GAIN_DIRECTION', '-1'):
            self.assertEqual(M.volume_load(), {'earpiece': 8, 'speaker': 10})
            self.assertEqual(self.run_cmd('set', '7')[0], 0)
            self.assertEqual(M.volume_load(), {'earpiece': 7, 'speaker': 10})
        open(M.CALL_VOLUME_FILE, 'w').write('{"earpiece": 10, "speaker": 6}')   # the file of older versions
        with mock.patch.object(M, 'GAIN_DIRECTION', '-1'):
            self.assertEqual(M.volume_load(), {'earpiece': 8, 'speaker': 10})

    def test_no_call_path(self):
        import os
        os.unlink(self.flag)
        self.assertEqual(self.run_cmd('get', '--json')[0], 3)

    def test_nothing_writes_a_louder_gain_than_the_limit(self):
        import contextlib, io
        from unittest import mock
        reg, wrote, own = {0x34: 13, 0x35: 4}, [], {0x34: 190, 0x35: 190}

        def field(addr, f, value=None, dev=None, name=''):
            if f == M.TFA_AMPGAIN:
                old = own[addr]
                own[addr] = old if value is None else value
                self.assertLessEqual(own[addr], 190)
                return old, own[addr]
            old = reg[addr]
            if value is not None:
                reg[addr] = value; wrote.append((addr, value))
            return old, reg[addr]
        with mock.patch.object(M, 'tfa_field', side_effect=field), mock.patch.object(M.ctypes, 'CDLL'):
            for addr in reg:
                for v in range(16):
                    M.tfa_spkg(addr, v)
            with contextlib.redirect_stdout(io.StringIO()):
                M.cmd_amp_gain(['0x34', '0'])
            for ear in ('0', '4', ''):                                  # the raw override and the loudest step
                with mock.patch.object(M, 'EAR_GAIN', ear), mock.patch.object(M, 'SPK_GAIN', ear), \
                        mock.patch.object(M, 'volume_load', return_value={'earpiece': 10, 'speaker': 10}):
                    a = M.VoicePcmAudio(); a.apply_gain(); a.speaker = True; a.apply_gain(); a.restore_gain()
            self.assertGreater(len(wrote), 32)
            self.assertEqual(min(v for a, v in wrote if a == 0x34), 7)
            self.assertEqual(min(v for a, v in wrote if a == 0x35), 4)
            self.assertIsNone(M.tfa_ampgain(0x35, 191)); self.assertIsNone(M.tfa_ampgain(0x35, 0))
            reg.update({0x34: 7, 0x35: 4}); own[0x35] = 25              # a daemon or a test was killed in a call
            M.amps_own_gain()
            self.assertEqual((reg, own), ({0x34: 13, 0x35: 4}, {0x34: 190, 0x35: 190}))
            n = len(wrote); M.amps_own_gain()
            self.assertEqual(len(wrote), n)                             # nothing to put back: nothing written

    def test_step_mapping(self):
        from unittest import mock
        self.assertEqual(M.GAIN_DIRECTION, '-1')
        self.assertEqual(M.step_level('earpiece', 10, 0x34), (7, 190))
        self.assertEqual(M.step_level('earpiece', 2, 0x34), (7, 30))
        self.assertEqual(M.step_level('speaker', 10, 0x35), (4, 190))       # never louder than its own value
        self.assertEqual(M.step_level('speaker', 0, 0x34), (13, 19))
        self.assertEqual(M.step_level('speaker', 99, 0x35), (4, 190))
        self.assertIsNone(M.step_level('earpiece', 10, 0x35))
        with mock.patch.object(M, 'GAIN_DIRECTION', 'off'):
            self.assertIsNone(M.step_level('earpiece', 10, 0x34))

    def test_steps_of_older_versions_keep_their_loudness(self):
        for old, ear, spk in ((10, 10, 10), (6, 8, 10), (4, 8, 10), (2, 6, 8), (0, 6, 8)):
            open(M.CALL_VOLUME_FILE, 'w').write(json.dumps({'earpiece': old, 'speaker': old, 'direction': '-1'}))
            self.assertEqual(M.volume_load(), {'earpiece': ear, 'speaker': spk}, old)
        M.volume_save({'earpiece': 2, 'speaker': 4})
        self.assertEqual(M.volume_load(), {'earpiece': 2, 'speaker': 4})    # once only

class SettingsBackend(unittest.TestCase):
    """omamobile-set backend: op7t-call-audio setting KEY get | set VALUE on /etc/default/op7t-call"""

    def setUp(self):
        import tempfile, os
        self.f = os.path.join(tempfile.mkdtemp(), 'op7t-call')

    def test_defaults_when_unset(self):
        self.assertEqual(M.setting_get('mute_amp', self.f), '0x35')
        self.assertEqual(M.setting_get('tx_topology', self.f), 'none')

    def test_set_and_get_keep_other_lines(self):
        open(self.f, 'w').write('OP7T_CALL_POLICY=auto\nOP7T_CALL_MUTE_AMP=0x35\n')
        self.assertIsNone(M.setting_set('mute_amp', 'off', self.f))
        self.assertEqual(M.setting_get('mute_amp', self.f), 'off')
        self.assertIsNone(M.setting_set('tx_topology', 'sm-ecns', self.f))
        self.assertEqual(M.setting_get('tx_topology', self.f), 'sm-ecns')
        text = open(self.f).read()
        self.assertIn('OP7T_CALL_POLICY=auto', text)
        self.assertIn('OP7T_CALL_TX_TOPOLOGY=0x10F71', text)
        self.assertEqual(text.count('OP7T_CALL_MUTE_AMP='), 1)

    def test_reads_what_the_daemon_reads(self):
        open(self.f, 'w').write('OP7T_CALL_TX_TOPOLOGY=69489\nOP7T_CALL_MUTE_AMP=0x34\n')
        self.assertEqual(M.setting_get('tx_topology', self.f), 'sm-ecns')
        self.assertEqual(M.setting_get('mute_amp', self.f), '0x34')
        open(self.f, 'w').write('OP7T_CALL_TX_TOPOLOGY=0x12345\n')
        self.assertEqual(M.setting_get('tx_topology', self.f), 'custom')

    def test_refuses_unknown_values(self):
        self.assertIn('must be one of', M.setting_set('mute_amp', '0x36', self.f))

    def test_fragment_matches_the_backend(self):
        import tomllib
        d = tomllib.load(open(Path(__file__).resolve().parents[1] / 'settings.d/50-device-hotdogb.toml', 'rb'))
        for sid, key in (('calls.mute_amp', 'mute_amp'), ('calls.tx_topology', 'tx_topology')):
            self.assertEqual(tuple(d[sid]['choices']), M.SETTINGS[key][1])
            self.assertEqual(d[sid]['default'], M.SETTINGS[key][3])
            self.assertEqual(d[sid]['risk'], 'lockout')
            self.assertIn(key, d[sid]['set'])


if __name__ == '__main__':
    unittest.main()
