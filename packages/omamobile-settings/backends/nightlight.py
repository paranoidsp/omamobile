#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
"""Night light: how warm, how much darker, and by itself from one time to another.

  nightlight.py get|set warmth|dim|schedule|from|to [VALUE]
  nightlight.py switch on|off     by hand: the tile, Settings, a voice command
  nightlight.py status            on or off; still darkened after Omarchy's own "off" is on
  nightlight.py tick              what the timer runs at both times and after a login

On and off are Omarchy's toggle (hyprsunset, always 4000 K); warmth and dimming
are set in hyprsunset after it. Dimming goes below the lowest brightness of the
screen, since it darkens the picture and not the backlight.
Switched off by hand in the evening, it stays off until the next one. At the end
it goes off, whoever switched it on. The phone isn't woken for it.
NIGHTLIGHT_NOW and NIGHTLIGHT_BOOT (tests): the time and the start of the phone; no timer is touched then.
"""
import datetime as dt
import json
import os
import re
import subprocess
import sys
import time

STATE = os.path.join(os.environ.get('XDG_STATE_HOME') or os.path.expanduser('~/.local/state'), 'omamobile')
CONF, DONE = STATE + '/nightlight.json', STATE + '/nightlight-done.json'
UNITS = os.path.join(os.environ.get('XDG_CONFIG_HOME') or os.path.expanduser('~/.config'), 'systemd/user')
TIMER = 'omamobile-nightlight.timer'
DEFAULT = {'warmth': 50, 'dim': 0, 'schedule': False, 'from': '22:00', 'to': '06:30'}
RANGE = {'warmth': (0, 100), 'dim': (0, 60)}
FAKE = os.environ.get('NIGHTLIGHT_NOW')
QUIET = {'stdin': subprocess.DEVNULL, 'stdout': subprocess.DEVNULL, 'stderr': subprocess.DEVNULL, 'timeout': 20}
os.environ.setdefault('OMARCHY_PATH', '/usr/share/omarchy')
if '/usr/share/omarchy/bin' not in os.environ.get('PATH', '').split(':'):
    os.environ['PATH'] = os.environ.get('PATH', '/usr/bin') + ':/usr/share/omarchy/bin'


def valid(key, v):
    if key in RANGE:
        return type(v) is int and RANGE[key][0] <= v <= RANGE[key][1]
    if key == 'schedule':
        return type(v) is bool
    return isinstance(v, str) and re.fullmatch(r'([01]\d|2[0-3]):[0-5]\d', v) is not None


def load(path):
    try:
        with open(path) as f:
            v = json.load(f)
        return v if isinstance(v, dict) else {}
    except (OSError, ValueError):
        return {}


def settings():
    c = load(CONF)
    return {k: c[k] if k in c and valid(k, c[k]) else d for k, d in DEFAULT.items()}


def save(path, value):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + '.new', 'w') as f:
        json.dump(value, f)
    os.replace(path + '.new', path)


def now():
    return dt.datetime.fromisoformat(FAKE) if FAKE else dt.datetime.now()


def boot():
    if FAKE:
        return os.environ.get('NIGHTLIGHT_BOOT', '')
    with open('/proc/sys/kernel/random/boot_id') as f:
        return f.read().strip()


def temperature():
    """What hyprsunset is set to, asked directly; None when it isn't running or doesn't say."""
    try:
        r = subprocess.run(['hyprctl', 'hyprsunset', 'temperature'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return None
    m = re.fullmatch(r'(\d+)(\.\d+)?', r.stdout.strip())
    return int(m.group(1)) if m else None


def settled():
    """hyprsunset has run for 3 s: a younger one may still set its own start value over ours (as in Omarchy's toggle)."""
    try:
        r = subprocess.run(['pgrep', '-u', str(os.getuid()), '-x', '-O', '3', 'hyprsunset'], stdin=subprocess.DEVNULL, capture_output=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return False
    return r.returncode == 0


def quick(on):
    """With hyprsunset running, what Omarchy's toggle does (4000 K or ours; 6500 K and the identity), without its four programs and
    their waits: they took 0.8 s on the OnePlus 7. False: not done, go the long way."""
    if temperature() is None or not settled():
        return False
    if on:
        if not colour(settings()):
            return False
    elif not (sunset('temperature', 6500) and sunset('identity') and sunset('gamma', 100)):
        return False
    t = temperature()
    if t is None or (t < 6000) != on:
        return False
    try:        # the sign in Omarchy's bar; nobody waits for it
        subprocess.Popen(['omarchy-shell', '-q', 'nightlight', 'refresh'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass
    return True


def is_on():
    r = subprocess.run(['omarchy', 'toggle', 'nightlight', '--status'], capture_output=True, text=True, timeout=10)
    return '"enabled":true' in r.stdout


def sunset(*words):
    r = subprocess.run(['hyprctl', 'hyprsunset', *map(str, words)], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
    return r.returncode == 0 and r.stdout.strip() == 'ok'


def colour(c):
    """Warmth 0 is 5500 K, 50 Omarchy's 4000 K, 100 is 2500 K. Below 6000 K Omarchy calls it on."""
    for _ in range(10):         # hyprsunset may still be starting
        if sunset('temperature', 5500 - 30 * c['warmth']) and sunset('gamma', 100 - c['dim']):
            return True
        time.sleep(0.2)
    return False


def darker():
    r = subprocess.run(['hyprctl', 'hyprsunset', 'gamma'], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)
    g = r.stdout.strip()
    return re.fullmatch(r'\d+(\.\d+)?', g) is not None and float(g) < 100


def switch(on):
    if quick(on):
        return
    if is_on() != on:
        subprocess.run(['omarchy', 'toggle', 'nightlight'], **QUIET)
        if is_on() != on:
            sys.exit('nightlight: it did not go ' + ('on' if on else 'off'))
    if on:
        if not colour(settings()):
            sys.exit('nightlight: hyprsunset does not answer')
    else:
        sunset('gamma', 100)    # Omarchy's "off" leaves the dimming; without hyprsunset there is none


def parse_iso(v):
    try:
        return dt.datetime.fromisoformat(v) if isinstance(v, str) else None
    except ValueError:
        return None


def window(c, t):
    """(start, end) ISO timestamps of the night t is in, or None."""
    begin, end = (dt.time.fromisoformat(c[k]) for k in ('from', 'to'))
    if begin == end:
        return None
    for day in (t.date(), t.date() - dt.timedelta(days=1)):
        a = dt.datetime.combine(day, begin)
        b = dt.datetime.combine(day + dt.timedelta(days=end <= begin), end)
        if a <= t < b:
            return a.isoformat(), b.isoformat()
    return None


def window_end(c, done):
    """End timestamp of a saved night, falling back to config for older DONE files."""
    end = parse_iso(done.get('end'))
    if end is not None:
        return end
    start = parse_iso(done.get('start'))
    if start is None:
        return None
    begin, stop = (dt.time.fromisoformat(c[k]) for k in ('from', 'to'))
    return dt.datetime.combine(start.date() + dt.timedelta(days=stop <= begin), stop)


def tick(retime=False):
    c, done = settings(), load(DONE)
    t = now()
    w = window(c, t) if c['schedule'] else None
    if w:
        start, end = w
        if done.get('start') != start or (done.get('boot') != boot() and not done.get('by_hand')):
            switch(True)
            save(DONE, {'start': start, 'end': end, 'boot': boot(), 'by_hand': False})
    elif done:
        done_start = parse_iso(done.get('start'))
        done_end = window_end(c, done)
        # Keep "off by hand" when the clock went backwards (wrong clock at start or a timezone shift back). Only that:
        # a light that is on goes off, or a clock that once ran ahead would leave it on until that date.
        if done.get('by_hand') and not retime and c['schedule'] and done_start is not None and done_end is not None and t < done_start:
            return
        switch(False)
        os.unlink(DONE)


def arm(c):
    """The timer's two times; it is off when the switch is."""
    if FAKE:
        return
    drop = UNITS + '/' + TIMER + '.d'
    os.makedirs(drop, exist_ok=True)
    with open(drop + '/times.conf', 'w') as f:
        f.write('# written by Settings, Night light\n[Timer]\nOnCalendar=\nOnCalendar=*-*-* %s:00\nOnCalendar=*-*-* %s:00\n' % (c['from'], c['to']))
    subprocess.run(['systemctl', '--user', 'daemon-reload'], **QUIET)
    subprocess.run(['systemctl', '--user', *(['enable'] if c['schedule'] else ['disable', '--now']), TIMER], **QUIET)
    if c['schedule']:
        subprocess.run(['systemctl', '--user', 'restart', TIMER], **QUIET)


def main(a):
    if a == ['tick']:
        tick()
    elif a == ['status']:
        print('on' if is_on() or darker() else 'off')
    elif a in (['switch', 'on'], ['switch', 'off']):
        switch(a[1] == 'on')
        done = load(DONE)
        if done:
            save(DONE, {**done, 'by_hand': a[1] == 'off'})
    elif len(a) == 2 and a[0] == 'get' and a[1] in DEFAULT:
        v = settings()[a[1]]
        print({True: 'on', False: 'off'}[v] if isinstance(v, bool) else v)
    elif len(a) == 3 and a[0] == 'set' and a[1] in DEFAULT:
        key, v = a[1:]
        if key in RANGE:
            v = int(v) if re.fullmatch(r'\d{1,3}', v) else None
        elif key == 'schedule':
            v = {'on': True, 'off': False}.get(v)
        if not valid(key, v):
            print(json.dumps({'error': 'not a value for ' + key}))
            sys.exit(2)
        c = {**settings(), key: v}
        save(CONF, c)
        if key in RANGE:
            if is_on():
                colour(c)       # seen at once
        else:
            arm(c)
            tick(retime=True)
    else:
        sys.exit(__doc__)


main(sys.argv[1:])
