#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of the call gain limit (galadriel, 2026-12-22). test_limit_* pass at be85126e. test_trace_* are expected to FAIL there:
tfa_field and tfa_set_mute read a register in two i2c transfers (address, then value), and the amp trace, a thread that
runs for the first 30 s of a call and after each route change, can move the amp's register pointer in between."""
import importlib.machinery, importlib.util, itertools, os, sys, unittest
from unittest import mock
sys.dont_write_bytecode = True
PROG = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'libexec', 'op7t-call-audio')
ld = importlib.machinery.SourceFileLoader('op7t_call_audio', PROG)
M = importlib.util.module_from_spec(importlib.util.spec_from_loader('op7t_call_audio', ld)); ld.exec_module(M)
M.log = lambda *a: None


class Amps:
    """Two TFA9874: registers, one pointer each. `trace_after`: the n-th two-part read is torn by a trace sample."""
    def __init__(self, case):
        self.r = {0x34: {0x03: 0x0c74, 0x00: 0x0008, 0x11: 0x2000, 0x61: 0x037c, 0x6e: 0x0002},
                  0x35: {0x03: 0x0c74, 0x00: 0x0018, 0x11: 0x2000, 0x61: 0x013c, 0x6e: 0x0002}}
        self.ptr, self.now, self.reads, self.tear, self.low = {}, None, 0, None, 13
        for p in (mock.patch.object(M, 'tfa_find_bus', return_value=1), mock.patch.object(M.os, 'open', return_value=99), mock.patch.object(M.os, 'close'),
                  mock.patch('fcntl.ioctl', side_effect=self.ioctl), mock.patch.object(M.os, 'read', side_effect=self.read),
                  mock.patch.object(M.os, 'write', side_effect=self.write), mock.patch.object(M, 'tfa_regs', side_effect=lambda a, regs, dev=None: [self.r[a].get(x, 0) for x in regs])):
            p.start(); case.addCleanup(p.stop)

    def ioctl(self, fd, req, arg): self.now = arg

    def write(self, fd, b):
        b = bytes(b); self.ptr[self.now] = b[0]
        if len(b) == 3:
            self.r[self.now][b[0]] = b[1] << 8 | b[2]
            self.low = min(self.low, self.gain(0x34))
        return len(b)

    def read(self, fd, n):
        self.reads += 1
        if self.reads == self.tear: self.ptr[self.now] = M.AMP_WATCH_REGS[-1]      # the trace read its last register just now
        v = self.r[self.now].get(self.ptr[self.now], 0)
        return bytes([v >> 8, v & 255])

    def gain(self, a): return self.r[a][0x61] >> 6 & 15


class Review(unittest.TestCase):
    def test_limit_every_way(self):
        for env, step, speaker, start in itertools.product(('', '0', '7', '15'), (0, 4, 10), (False, True), (0, 7, 13)):
            a = Amps(self); a.r[0x34][0x61] = 0x003c | start << 6
            audio = M.VoicePcmAudio(); audio.speaker = speaker
            with mock.patch.object(M, 'EAR_GAIN', env), mock.patch.object(M, 'SPK_GAIN', env), mock.patch.object(M, 'volume_load', return_value={'earpiece': step, 'speaker': step}):
                M.amps_own_gain()
                self.assertGreaterEqual(a.gain(0x34), 13)
                audio.apply_gain(); audio.speaker = not speaker; audio.apply_gain()
                self.assertGreaterEqual(a.low, 7, (env, step, speaker, start)); self.assertGreaterEqual(a.gain(0x35), 4)
                audio.restore_gain()
            self.assertEqual((a.gain(0x34), a.gain(0x35)), (13, 4), (env, step, speaker, start))

    def test_trace_during_the_put_back(self):
        for n in range(1, 4):
            a = Amps(self); audio = M.VoicePcmAudio()
            with mock.patch.object(M, 'volume_load', return_value={'earpiece': 10, 'speaker': 6}): audio.apply_gain()
            self.assertEqual(a.gain(0x34), 7)
            a.reads, a.tear = 0, n
            audio.restore_gain()
            with self.subTest(torn_read=n): self.assertEqual('%04x' % a.r[0x34][0x61], '037c')

    def test_trace_during_the_loudspeaker_mute(self):
        for n in range(1, 4):
            a = Amps(self); a.tear = n
            M.tfa_set_mute(0x35, True)
            with self.subTest(torn_read=n): self.assertEqual('%04x' % a.r[0x35][0x00], '0010')


if __name__ == '__main__':
    unittest.main()
