#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Do not disturb by schedule, over made-up nights."""
import os
import subprocess
import tempfile

prog = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'backends', 'dnd-schedule.py')
with tempfile.TemporaryDirectory() as d:
    env = {**os.environ, 'DND_FAKE': d, 'XDG_STATE_HOME': d + '/state', 'XDG_CONFIG_HOME': d + '/config'}

    def put(name, v):
        with open(d + '/' + name, 'w') as f:
            f.write(v)

    def run(*a, rc=0):
        r = subprocess.run([prog, *a], env=env, capture_output=True, text=True)
        assert r.returncode == rc, (a, r)
        return r.stdout.strip()

    def at(t, want, by_hand=None):
        put('now', '2026-12-' + t)
        run('tick')
        got = open(d + '/dnd').read()
        assert got == want, (t, got)
        if by_hand:
            put('dnd', by_hand)

    put('boot', '1'); put('dnd', 'off'); put('now', '2026-12-24T12:00')
    assert [run('get', k) for k in ('on', 'from', 'to', 'nights')] == ['off', '22:30', '07:00', 'every']
    at('24T23:00', 'off')                       # not switched on
    put('now', '2026-12-24T12:00')
    run('set', 'on', 'on')
    at('24T22:29', 'off'); at('24T22:30', 'on'); at('25T03:00', 'on'); at('25T07:00', 'off')
    at('25T23:10', 'on')                        # late: the phone slept through the start
    at('26T02:00', 'on', by_hand='off'); at('26T03:00', 'off'); at('26T07:00', 'off')   # off by hand stays off
    put('dnd', 'on')
    at('26T22:30', 'on'); at('27T07:00', 'on', by_hand='off')       # on by hand before: stays on
    at('27T22:30', 'on', by_hand='off'); put('boot', '2'); at('28T01:00', 'on')  # a restart in the night
    at('28T12:00', 'off')                       # late: slept through the end
    at('28T22:30', 'on')
    run('set', 'on', 'off')
    assert open(d + '/dnd').read() == 'off'     # switched off in the night: at once
    run('set', 'nights', 'work'); run('set', 'from', '13:00'); run('set', 'to', '14:00'); run('set', 'on', 'on')
    at('25T13:30', 'off')                       # a Friday
    at('28T13:30', 'on'); at('28T14:00', 'off')     # a Monday, within one day
    run('set', 'nights', 'weekend'); run('set', 'from', '23:00')
    at('27T01:00', 'on'); at('27T14:00', 'off'); at('27T23:30', 'off')      # Saturday's night is Sunday's too
    for bad in (('from', '24:00'), ('from', '7:00'), ('nights', 'x'), ('on', '1')):
        run('set', *bad, rc=2)
    put('state/omamobile/dnd-schedule.json', 'broken')
    assert run('get', 'on') == 'off'
    # TZ shift back or wrong boot clock after off-by-hand does not forget the night
    put('boot', '10'); put('dnd', 'off'); put('now', '2026-12-24T12:00')
    run('set', 'nights', 'every'); run('set', 'from', '22:30'); run('set', 'to', '07:00'); run('set', 'on', 'on')
    at('24T22:30', 'on', by_hand='off')
    at('24T21:30', 'off')                       # zone shifted back 1 h: keep DONE
    at('24T22:30', 'off')                       # again 22:30: stays off!
    at('25T07:00', 'off')                       # morning clears DONE
    at('25T22:30', 'on')                        # next evening turns on
    at('25T12:00', 'off')                       # on because the clock ran ahead: with the earlier, right time it goes off
print('ok - Do not disturb by schedule')
