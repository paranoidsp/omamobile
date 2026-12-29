#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Night light over made-up evenings, with a stand-in for Omarchy's toggle and hyprsunset."""
import os
import subprocess
import tempfile

prog = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'backends', 'nightlight.py')
with tempfile.TemporaryDirectory() as d:
    os.mkdir(d + '/bin')

    def put(name, v):
        with open(d + '/' + name, 'w') as f:
            f.write(v)

    def text(name):
        with open(d + '/' + name) as f:
            return f.read().strip()

    # Like Omarchy's: off is 6500, on is always 4000, the dimming (gamma) is left alone
    put('bin/omarchy', '''#!/bin/sh
echo "$*" >> %s/toggled
t=$(cat %s/temperature)
[ "$3" = --status ] && { [ "$t" -lt 6000 ] && echo '{"enabled":true}' || echo '{"enabled":false}'; exit; }
[ -e %s/stuck ] && exit
[ "$t" -lt 6000 ] && t=6500 || t=4000
echo $t > %s/temperature
''' % (d, d, d, d))
    # hyprsunset keeps saying 6500 after "identity", as the real one
    put('bin/hyprctl', '#!/bin/sh\n[ "$2" = identity ] && { echo ok; exit; }\n[ $# = 3 ] || { cat %s/"$2"; exit; }\necho "$3" > %s/"$2"\necho ok\n' % (d, d))
    put('bin/pgrep', '#!/bin/sh\n[ ! -e %s/young ]\n' % d)
    put('bin/omarchy-shell', '#!/bin/sh\nexit 0\n')
    put('toggled', '')
    for f in ('omarchy', 'hyprctl', 'pgrep', 'omarchy-shell'):
        os.chmod(d + '/bin/' + f, 0o755)
    env = {**os.environ, 'PATH': d + '/bin:' + os.environ['PATH'], 'XDG_STATE_HOME': d + '/state', 'XDG_CONFIG_HOME': d + '/config',
           'NIGHTLIGHT_NOW': '2026-12-24T12:00', 'NIGHTLIGHT_BOOT': '1'}
    put('temperature', '6500'); put('gamma', '100')

    def run(*a, rc=0):
        r = subprocess.run([prog, *a], env=env, capture_output=True, text=True)
        assert r.returncode == rc, (a, r)
        return r.stdout.strip()

    def screen():
        return int(text('temperature')), int(text('gamma'))

    def at(t, want):
        env['NIGHTLIGHT_NOW'] = '2026-12-' + t
        run('tick')
        assert screen() == want, (t, screen())

    off = (6500, 100)
    assert [run('get', k) for k in ('warmth', 'dim', 'schedule', 'from', 'to')] == ['50', '0', 'off', '22:00', '06:30']
    run('switch', 'on')
    assert screen() == (4000, 100)              # as Omarchy's
    run('set', 'warmth', '100'); run('set', 'dim', '40')
    assert screen() == (2500, 60)               # seen at once
    run('switch', 'on')
    assert screen() == (2500, 60)
    run('switch', 'off')
    assert screen() == off                      # the dimming goes too
    run('set', 'warmth', '0'); run('set', 'dim', '10')
    assert screen() == off                      # chosen while it is off: nothing changes yet
    lit = (5500, 90)                            # and the mildest still counts as on
    at('24T23:00', off)                         # no evening times yet
    env['NIGHTLIGHT_NOW'] = '2026-12-24T12:00'
    run('set', 'schedule', 'on')
    assert screen() == off
    at('24T21:59', off); at('24T22:00', lit); at('25T06:29', lit); at('25T06:30', off)
    at('25T23:40', lit)                         # late: the phone slept through the start
    run('switch', 'off')
    at('26T01:00', off)                         # by hand: off until the next evening
    env['NIGHTLIGHT_BOOT'] = '2'
    at('26T01:10', off)                         # also after a restart
    at('26T06:30', off); at('26T22:00', lit)
    put('temperature', '6500'); put('gamma', '100'); env['NIGHTLIGHT_BOOT'] = '3'
    at('27T02:00', lit)                         # a restart in the night
    at('27T09:00', off)                         # late: slept through the end
    run('switch', 'on')
    at('27T12:00', lit)                         # on by hand in the day stays
    at('27T22:00', lit); at('28T06:30', off)
    at('28T22:00', lit)
    run('set', 'schedule', 'off')
    assert screen() == off
    run('set', 'from', '13:00'); run('set', 'to', '14:00'); run('set', 'schedule', 'on')
    at('29T13:30', lit); at('29T14:00', off)    # within one day
    run('set', 'to', '13:00'); at('29T13:30', off)      # no time at all
    run('set', 'dim', '30'); run('switch', 'on'); assert run('status') == 'on'
    put('temperature', '6500'); assert run('status') == 'on'    # Omarchy's own switch leaves it darkened
    run('switch', 'off'); assert screen() == off and run('status') == 'off'
    for bad in (('warmth', '101'), ('warmth', '-1'), ('dim', '61'), ('dim', 'x'), ('from', '24:00'), ('to', '7:00'), ('schedule', '1')):
        run('set', *bad, rc=2)
    run('get', 'x', rc=1)
    # with hyprsunset running none of that went through Omarchy's toggle, which waits (0.8 s on the OnePlus 7)
    assert [l for l in text('toggled').split('\n') if l and '--status' not in l] == [], text('toggled')
    put('young', '')                            # one that has just started: Omarchy's way, which waits for it
    run('switch', 'on'); assert screen() == (5500, 70) and 'toggle nightlight' in text('toggled').split('\n')
    run('switch', 'off'); assert screen() == off
    put('stuck', '')
    r = subprocess.run([prog, 'switch', 'on'], env=env, capture_output=True, text=True)
    assert r.returncode == 1 and 'did not go on' in r.stderr, r         # the tile goes back
    os.unlink(d + '/stuck')
    put('state/omamobile/nightlight.json', '{"warmth": 7000, "dim": true, "from": 3, "schedule": "yes"}')
    assert [run('get', k) for k in ('warmth', 'dim', 'schedule', 'from')] == ['50', '0', 'off', '22:00']
    put('state/omamobile/nightlight.json', '[')
    assert run('get', 'dim') == '0'
    # Glorfindel's cases: A-F (off by hand survives wrong boot clock and timezone shift back)
    run('set', 'dim', '60'); run('set', 'warmth', '100'); run('set', 'schedule', 'on')
    run('set', 'from', '22:00'); run('set', 'to', '06:30')
    lit_warm = (2500, 40)
    # A: Omarchy's own switch turns it off in the evening
    put('temperature', '6500'); put('gamma', '100'); env['NIGHTLIGHT_BOOT'] = '10'
    at('24T22:00', lit_warm)
    subprocess.run([d + '/bin/omarchy', 'toggle', 'nightlight'], env=env, check=True)
    assert screen() == (6500, 40)
    at('24T23:00', (6500, 40))
    run('switch', 'off'); assert screen() == off
    at('25T07:00', off)
    # B: wrong clock at start after "off by hand"
    at('25T22:00', lit_warm); run('switch', 'off'); assert screen() == off
    env['NIGHTLIGHT_BOOT'] = '11'
    at('25T12:00', off)                         # wrong clock before start: keep DONE (by_hand=true)
    at('25T23:30', off)                         # right clock: must STAY off!
    at('26T06:30', off)                         # morning clears DONE
    # C: time zone 1 hour back after "off by hand"
    at('26T22:30', lit_warm); run('switch', 'off'); assert screen() == off
    at('26T21:30', off)                         # zone back: keep DONE
    at('26T22:00', off)                         # again 22:00: must STAY off!
    at('27T01:00', off)                         # zone on: still off
    at('27T06:30', off)                         # morning clears DONE
    # D: on by hand at 21:00, end 06:30
    run('switch', 'on'); at('27T21:30', lit_warm); at('27T22:00', lit_warm); at('28T06:30', off)
    # E: phone off through the end
    at('28T22:00', lit_warm); put('temperature', '6500'); put('gamma', '100'); env['NIGHTLIGHT_BOOT'] = '12'; at('29T12:00', off)
    # F: over midnight, times changed while it is on
    at('29T23:00', lit_warm); env['NIGHTLIGHT_NOW'] = '2026-12-29T23:00'; run('set', 'from', '23:30'); assert screen() == off
    at('30T00:10', lit_warm)
    # G: on because the clock ran ahead: with the earlier, right time it goes off
    at('29T12:00', off)
print('ok - night light: warmth, dimming and evenings')
