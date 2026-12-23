#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-waydroid-idle: what counts as use, when Android is stopped, and that it never is while in use. No Android here."""
import importlib.machinery as m, importlib.util as u, json, os, subprocess, tempfile, unittest
from unittest import mock
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
l = m.SourceFileLoader('idle', HERE + '/lib/omamobile-waydroid-idle'); i = u.module_from_spec(u.spec_from_loader('idle', l)); l.exec_module(i)


def win(cls, ws):
    return {'class': cls, 'workspace': {'name': ws}}


class View(unittest.TestCase):
    def see(self, monitors=None, clients=None, locked=False):
        got = {'monitors': monitors if monitors is not None else [{'dpmsStatus': True, 'activeWorkspace': {'name': 'android'}, 'specialWorkspace': {'name': ''}}],
               'clients': clients if clients is not None else [win('Waydroid', 'android')], 'locked': {'locked': locked}}
        with mock.patch.object(i, 'ask', got.get), mock.patch.object(i, 'desktop', lambda: None):
            return i.in_view()

    def test_view(self):
        self.assertEqual(self.see(), 'in view')
        self.assertEqual(self.see(clients=[win('waydroid.com.rajarsheechatterjee.LNReader', 'android')]), 'in view')
        self.assertEqual(self.see(clients=[win('waydroidish', 'android'), win('chromium', 'android')]), '')
        self.assertEqual(self.see(clients=[win('Waydroid', '1')]), '')                       # behind another app's screen
        self.assertEqual(self.see(clients=[]), '')
        self.assertEqual(self.see(locked=True), '')
        self.assertEqual(self.see(monitors=[{'dpmsStatus': False, 'activeWorkspace': {'name': 'android'}}]), '')   # screen off
        self.assertTrue(self.see(monitors='broken'))                                          # can't be asked: in use
        self.assertTrue(self.see(clients='broken'))


class Sound(unittest.TestCase):
    def hear(self, state='running', pid=77, main='77', cls='Stream/Output/Audio'):
        dump = [{'id': 5, 'type': 'PipeWire:Interface:Client', 'info': {'props': {'pipewire.sec.pid': pid}}},
                {'id': 9, 'type': 'PipeWire:Interface:Node', 'info': {'state': state, 'props': {'media.class': cls, 'client.id': 5}}}, {'id': 10, 'type': 'PipeWire:Interface:Port', 'info': None}]
        with mock.patch.object(i, 'run', lambda *a: main + '\n' if a[0] == 'systemctl' else json.dumps(dump)):
            return i.sound()

    def test_sound(self):
        self.assertEqual(self.hear(), 'sound')
        self.assertEqual(self.hear(state='suspended'), '')
        self.assertEqual(self.hear(pid=78), '')                                               # the phone's own music
        self.assertEqual(self.hear(main='0'), '')
        self.assertEqual(self.hear(cls='Audio/Sink'), '')


class Limit(unittest.TestCase):
    def limit(self, text):
        with tempfile.NamedTemporaryFile('w') as f:
            f.write(text); f.flush()
            with mock.patch.object(i, 'CONF', f.name), mock.patch('builtins.print'):
                return i.limit()

    def test_limit(self):
        for text, want in {'': 10, 'ANDROID_STOP_AFTER=30': 30, 'ANDROID_STOP_AFTER="5" # min': 5, 'ANDROID_STOP_AFTER=0': 2, 'ANDROID_STOP_AFTER=99999': 240,
                           'ANDROID_STOP_AFTER=never': None, 'ANDROID_STOP_AFTER=soon': 10, 'ANDROID_STOP_AFTER=-3': 10, '#ANDROID_STOP_AFTER=30': 10}.items():
            self.assertEqual(self.limit(text), want, text)
        with mock.patch.object(i, 'CONF', HERE + '/etc/omamobile/waydroid.conf'):
            self.assertEqual(i.limit(), 10)


class Watch(unittest.TestCase):
    """time is made up: each look 30 s later"""
    def go(self, used, there=lambda t: True, after=10, asleep={}, close=lambda n: True, data=lambda t: 0, end=7200, off=True):
        self.t, self.slept, self.closed = 0, 0, []

        def sleep(s):
            self.slept += asleep.get(self.t, 0); self.t += s + asleep.get(self.t, 0)
            if self.t > end:
                raise TimeoutError

        def closes(minutes):
            self.closed.append(self.t); return close(len(self.closed))
        with mock.patch.multiple(i, clock=lambda: self.t - self.slept, service_off=lambda: off, session=lambda: there(self.t), in_view=lambda: used(self.t), sound=lambda: '', moved=lambda: data(self.t),
                                 limit=lambda: after, run_close=closes), mock.patch.object(i.time, 'sleep', sleep), mock.patch('builtins.print'):
            try:
                i.watch(); return self.closed, 'ended at %d' % self.t
            except TimeoutError:
                return self.closed, 'runs'

    def test_watch(self):
        self.assertEqual(self.go(lambda t: ''), ([600], 'ended at 600'))
        self.assertEqual(self.go(lambda t: 'in view'), ([], 'runs'))
        self.assertEqual(self.go(lambda t: 'in view' if t <= 1000 else ''), ([1590], 'ended at 1590'))
        self.assertEqual(self.go(lambda t: 'in view' if t % 570 == 0 else ''), ([], 'runs'))          # a look at it every 9.5 min
        self.assertEqual(self.go(lambda t: '', after=None), ([], 'runs'))
        self.assertEqual(self.go(lambda t: '', data=lambda t: t * 10_000), ([], 'runs'))              # a download
        self.assertEqual(self.go(lambda t: '', data=lambda t: t * 1000), ([600], 'ended at 600'))      # chatter isn't one
        self.assertEqual(self.go(lambda t: '', asleep={60: 3600}), ([4200], 'ended at 4200'))         # time asleep doesn't count
        self.assertEqual(self.go(lambda t: 'in view' if t > 3600 else '', asleep={60: 3600}), ([], 'runs'))   # woken up straight into Android

        # a night of short wake-ups adds up: it is stopped in the end
        self.assertEqual(self.go(lambda t: '', asleep={t: 3570 for t in range(30, 90000, 3600)}, end=90000), ([68430], 'ended at 68430'))

    def test_service_off(self):
        for answer, off in ((None, False), ('', False), ('active\n', False), ('deactivating\n', False), ('inactive\n', True), ('failed\n', True)):
            with mock.patch.object(i, 'run', lambda *a: answer):
                self.assertEqual(i.service_off(), off, answer)

    def test_end(self):
        self.assertEqual(self.go(lambda t: '', there=lambda t: t < 200), ([], 'ended at 210'))        # stopped by hand
        self.assertEqual(self.go(lambda t: '', there=lambda t: None), ([], 'ended at 120'))           # its service is gone
        self.assertEqual(self.go(lambda t: '', there=lambda t: None, off=False), ([600], 'ended at 600'))    # it only doesn't answer
        self.assertEqual(self.go(lambda t: '', there=lambda t: None if t in (90, 300) else True), ([600], 'ended at 600'))
        self.assertEqual(self.go(lambda t: '', close=lambda n: n == 3), ([600, 1200, 1800], 'ended at 1800'))   # it wouldn't stop: again later


class Later(unittest.TestCase):
    def test_later(self):
        with tempfile.TemporaryDirectory() as d:
            open(d + '/s', 'w').write('lxc.mount.entry = /run/user/1000/omamobile-android/native run/xdg/pulse/native none rbind,create=file 0 0\n')
            open(d + '/systemctl', 'w').write('#!/bin/sh\necho "$@" >> %s/calls\nexit 1\n' % d); os.chmod(d + '/systemctl', 0o755)
            env = dict(os.environ, PATH=d + ':' + os.environ['PATH'], WAYDROID_SESSION_CONF=d + '/s')
            prog = [HERE + '/lib/omamobile-waydroid-idle', 'later', 'waydroid', 'lxc', 'start-host']
            self.assertEqual(subprocess.run(prog, env=env).returncode, 0)                    # never keeps Android from starting
            self.assertEqual(open(d + '/calls').read(), 'restart --no-block omamobile-waydroid-idle@1000.service\n')
            env['WAYDROID_SESSION_CONF'] = d + '/none'
            self.assertEqual(subprocess.run(prog, env=env, stderr=subprocess.DEVNULL).returncode, 0)


class Review(unittest.TestCase):
    """a download or sound that the watcher takes for "not used" """
    go = Watch.go

    def test_a_slow_download_of_text(self):
        # a chapter of 15 kB every 5 s: 90 kB between two looks, for 20 minutes
        self.assertEqual(self.go(lambda t: '', data=lambda t: min(t, 1200) // 5 * 15_000, end=1200), ([], 'runs'))

    def test_a_download_right_after_waking_up(self):
        # downloading, the phone sleeps for an hour from 60 s on, and the network needs a minute to come back
        def data(t):
            return 10_000 * (t if t <= 60 else 60 if t < 3750 else t - 3690)
        self.assertEqual(self.go(lambda t: '', data=data, asleep={60: 3600}), ([], 'runs'))

    def test_sound_that_cannot_be_asked(self):
        # Android's sound server runs, PipeWire gives no answer: that is no silence
        for answer in (None, '[ broken'):
            with mock.patch.object(i, 'run', lambda *a: '77\n' if a[0] == 'systemctl' else answer):
                self.assertTrue(i.sound(), answer)


unittest.main()
