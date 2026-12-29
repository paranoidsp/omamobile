#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A scheduled night with the real scripts: schedule, tile, Settings row, alert slider and what an alarm does. Only
gsettings and the shell are stand-ins. An alarm due while Do not disturb ends must ring (the race is the reviewer's)."""
import os
import struct
import subprocess
import sys
import tempfile
import time

SET = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
PKG = os.path.join(SET, '..')
TILE = PKG + '/omamobile-shell/plugins/omamobile.quicksettings/tile-action.sh'
SLIDER = PKG + '/omamobile-device-sm8150-oneplus/libexec/alert-slider'
HAPTICS = [sys.executable, SET + '/backends/haptics.py']
STUBS = {
    'gsettings': '[ -z "$GDELAY" ] || sleep "$GDELAY"\nif [ "$1" = set ]; then echo "$4" >"$T/prof.n$$"; mv "$T/prof.n$$" "$T/prof"; else echo "\'$(cat "$T/prof")\'"; fi',
    'omarchy-shell': 'case "$*" in *isDnd*) cat "$T/shell" ;; *setDnd*) for l; do :; done; echo "$l" >"$T/shell" ;; esac',
    'qs': 'for l; do :; done; echo "$l" >"$T/shell"',
    'omamobile-sound-osd': 'exit 0', 'systemctl': 'exit 0'}

with tempfile.TemporaryDirectory() as t:
    state = t + '/state/omamobile'
    os.makedirs(t + '/bin'); os.makedirs(state)
    for name, body in STUBS.items():
        with open(t + '/bin/' + name, 'w') as f:
            f.write('#!/bin/sh\n' + body + '\n')
        os.chmod(t + '/bin/' + name, 0o755)
    os.symlink(PKG + '/omamobile-shell/bin/omamobile-ring-mode', t + '/bin/omamobile-ring-mode')
    env = {**os.environ, 'T': t, 'GDELAY': '', 'HOME': t, 'XDG_STATE_HOME': t + '/state', 'XDG_CONFIG_HOME': t + '/config',
           'PATH': t + '/bin:' + os.environ['PATH'], 'DND_FAKE': t, 'OMAMOBILE_TILE_ACTION': TILE, 'HAPTICS_FAKE': t + '/bin',
           'OMARCHY_BIN': t + '/bin', 'SLIDER_BIN': t + '/bin', 'SLIDER_DEV': t + '/ev'}

    def put(name, v):
        with open(t + '/' + name, 'w') as f:
            f.write(v + '\n')

    def phone():
        return tuple(open(t + '/' + n).read().strip() for n in ('shell', 'prof'))

    def run(*a):
        r = subprocess.run(a, env=env, capture_output=True, text=True)
        assert r.returncode == 0, (a, r)
        return r.stdout.strip()

    def tick(at):
        put('now', '2026-12-' + at)
        run(sys.executable, SET + '/backends/dnd-schedule.py', 'tick')

    def slider(v):      # 0 ring (top), 1 vibrate, 2 silent (bottom)
        with open(t + '/ev', 'wb') as f:
            f.write(struct.pack('llHHi', 0, 0, 3, 0x22, v))
        run(sys.executable, SLIDER)

    def evening(v):
        for n in os.listdir(state):
            os.unlink(state + '/' + n)
        put('shell', 'off'); put('prof', 'full'); put('boot', '1'); put('now', '2026-12-24T12:00')
        run(sys.executable, SET + '/backends/dnd-schedule.py', 'set', 'on', 'on')
        slider(v)
        tick('24T22:30')
        assert phone() == ('on', 'silent'), phone()

    def settings(v):
        run('bash', SET + '/backends/omarchy.sh', 'set', 'dnd', v)

    def alarm():
        return run(*HAPTICS, 'alarm')

    for v, mode in ((0, 'full'), (1, 'quiet')):
        evening(v)
        assert alarm() == 'loud'
        tick('25T07:00')
        assert phone() == ('off', mode) and alarm() == 'loud', (v, phone())
        # switched off in Settings in the night: the sound mode is back at once, and stays
        evening(v); settings('off')
        assert phone() == ('off', mode), ('Settings, off', v, phone())
        tick('25T07:00')
        assert phone() == ('off', mode)
        # off and on again in Settings: ends as planned
        evening(v); settings('off'); settings('on')
        assert phone() == ('on', 'silent') and alarm() == 'loud'
        tick('25T07:00')
        assert phone() == ('off', mode)
        # the slider moved to silent in the night: silent stays, with its Do not disturb
        evening(v); slider(2); tick('25T07:00')
        assert phone() == ('on', 'silent') and alarm() == 'off', ('slider to silent', v, phone())
        evening(v); slider(2); settings('off')
        assert phone() == ('off', 'silent'), ('slider on silent, Settings off', phone())
        # moved to silent and back
        evening(v); slider(2); slider(v); tick('25T07:00')
        assert phone() == ('off', mode) and alarm() == 'loud'
    print('ok - after a scheduled night the phone sounds as the slider says')

    env['GDELAY'] = '0.02'
    silent, n = [], 120
    for i in range(n):
        put('prof', 'silent'); put('shell', 'on')
        with open(state + '/dnd-prev-profile', 'w') as f:
            f.write('full\n')
        d = (i - n // 3) * 0.3 / n      # when the alarm asks, before or after Do not disturb ends
        end = lambda: subprocess.Popen(['sh', TILE, 'dnd', 'off'], env=env)
        ask = lambda: subprocess.Popen([*HAPTICS, 'alarm'], env=env, stdout=subprocess.PIPE, text=True)
        if d < 0:
            e = end(); time.sleep(-d); a = ask()
        else:
            a = ask(); time.sleep(d); e = end()
        if a.communicate()[0].strip() != 'loud':
            silent.append(round(d * 1000))
        e.wait()
    assert not silent, '%d of %d alarms silent while Do not disturb ended: %s ms' % (len(silent), n, silent)
    print('ok - an alarm due while Do not disturb ends rings, %d times out of %d' % (n, n))
