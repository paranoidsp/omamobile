#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
"""How long until the screen turns off, and until the phone locks.

  screentime.py get|set screen_off|lock_after [SECONDS]
  screentime.py choices screen_off|lock_after

Both times are Omarchy's own keys in ~/.config/omarchy/shell.json, the only copy: idle.screensaver (where the
screensaver is off, as on a phone: the screen turns off) and idle.lock (the phone locks), in seconds without input.
screen_off is idle.screensaver, or idle.lock when that is 0 or not before it; lock_after is what lies between them.
Changing one keeps the other. Every other key of the file stays as it was.
"""
import json
import os
import shutil
import sys
import tempfile

CHOICES = {'screen_off': (15, 30, 60, 120, 300, 600), 'lock_after': (0, 30, 60, 300, 900)}
# What the shell takes for a value that is missing (plugins/services/idle/Service.qml)
SHELL_DEFAULT = {'screensaver': 150, 'lock': 300}


def config_path():
    return os.path.join(os.environ.get('XDG_CONFIG_HOME') or os.path.expanduser('~/.config'), 'omarchy/shell.json')


def base_paths():
    """What a new file starts from: the phone's profile, else Omarchy's own."""
    return [os.environ.get('OMAMOBILE_SHELL_PROFILE') or '/usr/share/omamobile/profile/shell.json',
            os.path.join(os.environ.get('OMARCHY_PATH') or '/usr/share/omarchy', 'config/omarchy/shell.json')]


def load(path):
    with open(path) as f:
        data = json.load(f)
    if not isinstance(data, dict) or not isinstance(data.get('idle', {}), dict):
        raise ValueError('not a shell configuration')
    return data


def current():
    """The file the shell reads: the user's, else the one it starts from."""
    for path in [config_path()] + base_paths()[::-1]:
        if os.path.exists(path):
            return load(path)
    return {}


def times(data):
    """(screen off, lock after) in seconds, as the shell will do them."""
    idle = data.get('idle', {})

    def seconds(key):
        # IdleModel.secondsFromConfig: not a number, or below 0, is the default
        try:
            v = int(float(idle.get(key)))
        except (TypeError, ValueError, OverflowError):
            return SHELL_DEFAULT[key]
        return v if v >= 0 else SHELL_DEFAULT[key]

    cover, lock = seconds('screensaver'), seconds('lock')
    if lock == 0:                                  # never locks, set by hand
        return cover, 0
    off = cover if 0 < cover < lock else lock
    return off, lock - off


def write(key, value):
    path = os.path.realpath(config_path())
    if os.path.exists(path):
        data = load(path)                          # a broken file is left as it is
        mode = os.stat(path).st_mode & 0o777
    else:
        base = next((p for p in base_paths() if os.path.exists(p)), None)
        data = load(base) if base else {'version': 1}
        mode = 0o644
    off, after = times(current())                  # the other time stays what `get` shows
    if key == 'screen_off':
        off = value
    else:
        after = value
    if off <= 0:                                   # nothing to count from
        raise ValueError('the screen never turns off: set that time first')
    data['idle'] = dict(data.get('idle', {}), screensaver=off, lock=off + after)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix='.shell.json.')
    try:
        with os.fdopen(fd, 'w') as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.write('\n')
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def main(args):
    if len(args) < 2 or args[0] not in ('get', 'set', 'choices') or args[1] not in CHOICES:
        print(__doc__, file=sys.stderr)
        return 2
    cmd, key = args[0], args[1]
    try:
        now = times(current())[key == 'lock_after']
        if cmd == 'get':
            print(now)
        elif cmd == 'choices':
            # a time written into the file by hand is shown, not hidden
            print('\n'.join(str(c) for c in sorted(set(CHOICES[key]) | {now})))
        else:
            if len(args) != 3 or not args[2].isdigit() or int(args[2]) not in set(CHOICES[key]) | {now}:
                print('%s must be one of %s' % (key, ', '.join(map(str, CHOICES[key]))), file=sys.stderr)
                return 2
            write(key, int(args[2]))
    except (OSError, ValueError) as e:
        print('omarchy/shell.json: %s' % e, file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
