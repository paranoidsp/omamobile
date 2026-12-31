#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/screentime.py against a fixture home: the two times in shell.json, and the two settings that use it."""
import json
import os
import subprocess
import sys
import tempfile
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, '..', 'backends', 'screentime.py')
t = tempfile.TemporaryDirectory()
CONF = t.name + '/config/omarchy/shell.json'
ENV = dict(os.environ, HOME=t.name, XDG_CONFIG_HOME=t.name + '/config', OMARCHY_PATH=t.name + '/omarchy',
           OMAMOBILE_SHELL_PROFILE=t.name + '/profile.json')
PROFILE = {'version': 1, 'bar': {'id': 'omamobile.bar'}, 'idle': {'screensaver': 0, 'lock': 60}}


def check(cond, what):
    if not cond:
        sys.exit('not ok - ' + what)


def run(*args):
    p = subprocess.run([sys.executable, '-I', TOOL, *args], env=ENV, capture_output=True, text=True)
    return p.returncode, p.stdout.split()


def put(data, path=CONF):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(data if isinstance(data, str) else json.dumps(data))


def conf():
    with open(CONF) as f:
        return json.load(f)


def both():
    return run('get', 'screen_off')[1] + run('get', 'lock_after')[1]


check(both() == ['150', '150'], 'no file anywhere: what the shell itself takes (150 s, locks at 300 s)')
put(PROFILE, ENV['OMAMOBILE_SHELL_PROFILE'])
put({'version': 1, 'idle': {'screensaver': 150, 'lock': 300}}, ENV['OMARCHY_PATH'] + '/config/omarchy/shell.json')
check(both() == ['150', '150'] and not os.path.exists(CONF), "a missing file gives Omarchy's default, and reading makes none")
check(run('set', 'screen_off', '30')[0] == 0, 'set with no file')
check(conf()['bar'] == PROFILE['bar'] and conf()['idle'] == {'screensaver': 30, 'lock': 180}, "a new file starts from the phone's profile")

mine = {'version': 1, 'bar': {'layout': ['ä']}, 'plugins': [{'id': 'x'}], 'idle': {'screensaver': 0, 'lock': 60, 'other': 7}}
put(mine)
os.chmod(CONF, 0o600)
check(both() == ['60', '0'], "the phone's own values: off after 1 min, locked with it")
check(run('set', 'screen_off', '120')[0] == 0 and both() == ['120', '0'], 'screen off set, lock stays with it')
check(run('set', 'lock_after', '300')[0] == 0 and both() == ['120', '300'], 'lock after set, screen off stays')
check(conf()['idle'] == {'screensaver': 120, 'lock': 420, 'other': 7}, "Omarchy's two keys hold both")
check(run('set', 'screen_off', '15')[0] == 0 and both() == ['15', '300'], 'the other time is kept')
check({k: v for k, v in conf().items() if k != 'idle'} == {k: v for k, v in mine.items() if k != 'idle'}, 'other keys stay as they were')
check(os.stat(CONF).st_mode & 0o777 == 0o600, "the file's mode stays")

before = open(CONF).read()
for key, value in (('screen_off', '0'), ('screen_off', '45'), ('screen_off', '-60'), ('screen_off', 'never'),
                   ('screen_off', '900'), ('lock_after', '15'), ('lock_after', '1.5'), ('lock_after', '')):
    check(run('set', key, value)[0] != 0, 'refused: %s %r' % (key, value))
check(run('set', 'other', '30')[0] != 0, 'an unknown name is refused')
check(open(CONF).read() == before, 'a refused value changes nothing')

put({'idle': {'screensaver': 0, 'lock': 45}})
check(run('get', 'screen_off')[1] == ['45'] and '45' in run('choices', 'screen_off')[1], 'a time set by hand is shown')
check(run('set', 'lock_after', '30')[0] == 0 and both() == ['45', '30'], 'and kept when the other one is set')
put('{ broken')
check(run('get', 'screen_off')[0] != 0 and run('set', 'screen_off', '30')[0] != 0 and open(CONF).read() == '{ broken',
      'a broken file is left alone')

with open(os.path.join(HERE, '..', 'settings.d', '10-omamobile-settings.toml'), 'rb') as f:
    schema = tomllib.load(f)
for sid, key in (('display.screen_off', 'screen_off'), ('lock.after', 'lock_after')):
    s = schema[sid]
    hay = ' '.join([sid, s['title'], s['summary'], s['page'], s['section'], s['keywords']]).lower()
    check(all(w in hay for w in ('timeout', 'screen', 'lock')), sid + ' is found by timeout, screen and lock')
    check(s['enforce'] is False, sid + ': shell.json is the only copy that is applied')
    offered = run('choices', key)
    put(PROFILE)
    offered = run('choices', key)[1]
    check(offered and all(c in s['labels'] for c in offered) and s['default'] in offered, sid + ': every choice has words')
print('ok - screen off and lock after: two keys of shell.json, wrong values refused, the rest kept')
