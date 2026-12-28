#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Do not disturb by itself, from one time to another.

  dnd-schedule.py get on|from|to|nights
  dnd-schedule.py set on|from|to|nights VALUE
  dnd-schedule.py tick      what the timer runs at both times and after a login

It switches at the two times only, by the way the quick settings tile does.
Do not disturb that was on already stays on afterwards, and whoever switches
it off in the night has it off until the next evening. The phone isn't woken
for it: a timer that was due in sleep runs when the phone wakes.
If the alert slider moved to silent meanwhile, that stays.
DND_FAKE (tests): a folder with `now` and `boot`, and `dnd` unless the real scripts are to run.
"""
import datetime as dt
import json
import os
import re
import subprocess
import sys

STATE = os.path.join(os.environ.get('XDG_STATE_HOME') or os.path.expanduser('~/.local/state'), 'omamobile')
CONF, DONE = STATE + '/dnd-schedule.json', STATE + '/dnd-schedule-done.json'
UNITS = os.path.join(os.environ.get('XDG_CONFIG_HOME') or os.path.expanduser('~/.config'), 'systemd/user')
TIMER = 'omamobile-dnd-schedule.timer'
TILE = os.environ.get('OMAMOBILE_TILE_ACTION') or '/usr/share/omamobile/shell/plugins/omamobile.quicksettings/tile-action.sh'
DEFAULT = {'on': False, 'from': '22:30', 'to': '07:00', 'nights': 'every'}
# The weekday an evening begins on (Monday 0)
NIGHTS = {'every': range(7), 'work': (6, 0, 1, 2, 3), 'weekend': (4, 5)}
FAKE = os.environ.get('DND_FAKE')
FAKE_DND = FAKE and os.path.exists(FAKE + '/dnd')


def load(path, default):
    try:
        with open(path) as f:
            return {**default, **json.load(f)}
    except (OSError, ValueError, TypeError):
        return dict(default)


def save(path, value):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + '.new', 'w') as f:
        json.dump(value, f)
    os.replace(path + '.new', path)


def now():
    if FAKE:
        with open(FAKE + '/now') as f:
            return dt.datetime.fromisoformat(f.read().strip())
    return dt.datetime.now()


def boot():
    with open(FAKE + '/boot' if FAKE else '/proc/sys/kernel/random/boot_id') as f:
        return f.read().strip()


def is_on():
    if FAKE_DND:
        with open(FAKE + '/dnd') as f:
            return f.read().strip() == 'on'
    r = subprocess.run(['omarchy-shell', 'notifications', 'isDnd'], capture_output=True, text=True, timeout=10).stdout.strip()
    if r not in ('on', 'off'):
        sys.exit('dnd-schedule: the shell does not answer')     # the service tries again
    return r == 'on'


def switch(on):
    word = 'on' if on else 'off'
    if FAKE_DND:
        with open(FAKE + '/dnd', 'w') as f:
            f.write(word)
        return
    subprocess.run(['omarchy-shell', 'notifications', 'setDnd', word], stdout=subprocess.DEVNULL, timeout=10, check=True)
    subprocess.run(['sh', TILE, 'dnd', word], stdout=subprocess.DEVNULL, timeout=20)
    print('do not disturb: ' + word)


def taken_over():
    """The alert slider was moved meanwhile: it forgets what the tile remembered (tile-action.sh)."""
    return not FAKE_DND and not os.path.exists(STATE + '/dnd-prev-profile')


def window(c, t):
    """The start and end of the quiet time t is in, or None."""
    begin, end = (dt.time.fromisoformat(c[k]) for k in ('from', 'to'))
    if begin == end:
        return None
    for day in (t.date(), t.date() - dt.timedelta(days=1)):
        a = dt.datetime.combine(day, begin)
        b = dt.datetime.combine(day + dt.timedelta(days=end <= begin), end)
        if day.weekday() in NIGHTS[c['nights']] and a <= t < b:
            return a, b
    return None


def parse_iso(v):
    try:
        return dt.datetime.fromisoformat(v) if isinstance(v, str) else None
    except ValueError:
        return None


def window_end(c, done):
    """End timestamp of a saved quiet time, falling back to config for older DONE files."""
    end = parse_iso(done.get('end'))
    if end is not None:
        return end
    start = parse_iso(done.get('start'))
    if start is None:
        return None
    begin, stop = (dt.time.fromisoformat(c[k]) for k in ('from', 'to'))
    return dt.datetime.combine(start.date() + dt.timedelta(days=stop <= begin), stop)


def tick(retime=False):
    c, done = load(CONF, DEFAULT), load(DONE, {'start': None, 'end': None, 'ours': False, 'boot': None})
    t = now()
    w = window(c, t) if c['on'] else None
    if w:
        start, end = w[0].isoformat(), w[1].isoformat()
        if done['start'] != start:
            # Quiet time straight after quiet time: what was ours stays ours.
            ours = not is_on() or (done['ours'] and is_on())
        elif done['ours'] and done['boot'] != boot():
            ours = True                 # a restart: the alert slider has set its own
        else:
            return
        if ours and not is_on():
            switch(True)
        save(DONE, {'start': start, 'end': end, 'ours': ours, 'boot': boot()})
    elif done['start']:
        done_start = parse_iso(done.get('start'))
        done_end = window_end(c, done)
        # Keep "off by hand" when the clock went backwards (wrong boot clock or timezone shift back). Only while it is off:
        # left on, a clock that once ran ahead would keep calls silent until that date.
        if not retime and c['on'] and done_start is not None and done_end is not None and t < done_start and not is_on():
            return
        if done['ours'] and is_on() and not taken_over():
            switch(False)
        os.unlink(DONE)


def arm(c):
    """The timer's two times; it is off when the switch is."""
    if FAKE:
        return
    drop = UNITS + '/' + TIMER + '.d'
    os.makedirs(drop, exist_ok=True)
    with open(drop + '/times.conf', 'w') as f:
        f.write('# written by Settings, Do not disturb by schedule\n[Timer]\nOnCalendar=\nOnCalendar=*-*-* %s:00\nOnCalendar=*-*-* %s:00\n' % (c['from'], c['to']))
    q = {'stdout': subprocess.DEVNULL, 'stderr': subprocess.DEVNULL, 'timeout': 20}
    subprocess.run(['systemctl', '--user', 'daemon-reload'], **q)
    subprocess.run(['systemctl', '--user', *(['enable'] if c['on'] else ['disable', '--now']), TIMER], **q)
    if c['on']:
        subprocess.run(['systemctl', '--user', 'restart', TIMER], **q)


def main(a):
    if a == ['tick']:
        tick()
        return
    if len(a) not in (2, 3) or a[0] not in ('get', 'set') or a[1] not in DEFAULT or (a[0] == 'set') != (len(a) == 3):
        sys.exit(__doc__)
    c = load(CONF, DEFAULT)
    if a[0] == 'get':
        v = c[a[1]]
        print({True: 'on', False: 'off'}.get(v, v))
        return
    key, v = a[1:]
    if key == 'on' and v in ('on', 'off'):
        v = v == 'on'
    elif not (key in ('from', 'to') and re.fullmatch(r'([01]\d|2[0-3]):[0-5]\d', v)) and not (key == 'nights' and v in NIGHTS):
        print(json.dumps({'error': 'not a value for ' + key}))
        sys.exit(2)
    c[key] = v
    save(CONF, c)
    arm(c)
    tick(retime=True)


main(sys.argv[1:])
