#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""The real program against a made-up sensor proxy, Hyprland, backlight and shell (run in dbus-run-session)."""
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time

here = os.path.dirname(os.path.abspath(__file__))
prog = os.path.join(here, '..', 'bin', 'omamobile-autorotate')
tmp = tempfile.mkdtemp()
run, state, sysd = (os.path.join(tmp, n) for n in ('run', 'state', 'sys'))
hypr = os.path.join(run, 'hypr', 'test')
bl = os.path.join(sysd, 'class/backlight/panel')
for p in (hypr, state, bl, os.path.join(tmp, 'bin')):
    os.makedirs(p)


def put(path, text):
    with open(path, 'w') as f:
        f.write(text)


def text(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ''


put(bl + '/bl_power', '0')
put(bl + '/brightness', '300')
put(os.path.join(tmp, 'orientation'), 'normal')
put(os.path.join(tmp, 'bin', 'omarchy-shell'), '#!/bin/sh\nshift 3\necho "$*" >> %s/shell\n' % tmp)
os.chmod(os.path.join(tmp, 'bin', 'omarchy-shell'), 0o755)
os.environ.update(XDG_RUNTIME_DIR=run, XDG_STATE_HOME=state, HYPRLAND_INSTANCE_SIGNATURE='test',
                  PATH=os.path.join(tmp, 'bin') + ':' + os.environ['PATH'], GIO_USE_VFS='local')

screen = {'locked': False, 'transform': 0, 'touch': 0, 'mode': '', 'rate': 60.0}


def serve(s):
    import re
    while True:
        c, _ = s.accept()
        q = c.recv(65536).decode()
        if q == 'j/locked':
            a = json.dumps({'locked': screen['locked']})
        elif q == 'j/monitors':
            a = json.dumps([{'name': 'DP-1', 'transform': 0},
                            {'name': 'DSI-1', 'width': 1080, 'height': 2340, 'refreshRate': screen['rate'], 'x': 0, 'y': 0,
                             'scale': 2.5, 'transform': screen['transform']}])
        else:
            t = [int(n) for n in re.findall(r'transform = (\d)', q)]
            screen['transform'], screen['touch'] = t
            before, screen['mode'] = screen['mode'], re.search(r'output = "(\S+)", mode = "([^"]+)"', q).groups()
            screen['rate'] = float(screen['mode'][1].split('@')[1])     # a nested or virtual output takes any rate
            # Hyprland 0.57 tells a lock screen its size when it is made and with a change of mode, not with a turn
            if screen['locked'] and screen['mode'] != before:
                screen['lock'] = t[0]
            a = 'ok'
        c.sendall(a.encode())
        c.close()


def listen(name):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.bind(os.path.join(hypr, name))
    s.listen(8)
    return s


threading.Thread(target=serve, args=(listen('.socket.sock'),), daemon=True).start()
ev = listen('.socket2.sock')
proxy = subprocess.Popen([sys.executable, os.path.join(here, 'fake_proxy.py'), tmp])
time.sleep(0.5)
daemon = subprocess.Popen([prog, '--session', '--sys', sysd])
events, _ = ev.accept()
lock = os.path.join(state, 'omamobile', 'rotation-lock')
bad = 0


def expect(what, cond, limit=4):
    global bad
    end = time.time() + limit
    while time.time() < end and not cond():
        time.sleep(0.05)
    ok = cond()
    bad += not ok
    print(('ok - ' if ok else 'not ok - ') + what, '' if ok else (screen, text(tmp + '/claims'), text(tmp + '/shell')), flush=True)


def near(hz):
    """The mode Hyprland picks is the nearest one, within a hertz."""
    return abs(float(screen['mode'][1].split('@')[1]) - hz) < 0.1


def hold(how):
    put(os.path.join(tmp, 'orientation'), how)


def claims():
    return text(tmp + '/claims').split()


def shell():
    return (text(tmp + '/shell').strip().splitlines() or [''])[-1]


try:
    expect('the first run keeps the screen upright', lambda: os.path.exists(lock))
    expect('a lit, unlocked screen claims the sensor', lambda: claims() == ['ClaimAccelerometer'])
    hold('left-up')
    expect('off: the turn is offered', lambda: shell() == 'offer {"from": 0, "to": 1}')
    expect('off: the screen stays', lambda: screen['transform'] == 0)
    subprocess.run([prog, 'turn', '3'])
    time.sleep(0.4)
    expect('a turn that is not on offer does nothing', lambda: screen['transform'] == 0)
    subprocess.run([prog, 'turn', '1'])
    expect('the button turns picture and touch', lambda: screen['transform'] == screen['touch'] == 1)
    expect('the mode stays, only the own panel turns', lambda: screen['mode'] == ('DSI-1', '1080x2340@60.000'))
    hold('normal')
    expect('off, on its side: upright is offered', lambda: shell() == 'offer {"from": 1, "to": 0}')
    subprocess.run([prog, 'turn', '0'])
    expect('and taken', lambda: screen['transform'] == 0)
    os.unlink(lock)
    time.sleep(0.3)
    hold('right-up')
    expect('on: the screen follows', lambda: screen['transform'] == screen['touch'] == 3)
    hold('bottom-up')
    time.sleep(0.7)
    expect('upside down is ignored', lambda: screen['transform'] == 3)
    hold('left-up'); time.sleep(0.15); hold('right-up'); time.sleep(0.7)
    expect('a short tilt does nothing', lambda: screen['transform'] == 3)
    screen['transform'] = 0
    events.sendall(b'configreloaded>>\n')
    expect('a config reload keeps the turn', lambda: screen['transform'] == 3)
    screen.update(lock=3, locked=True)
    expect('locked: upright, sensor released', lambda: screen['transform'] == 0 and claims()[-1] == 'ReleaseAccelerometer')
    expect('the lock screen is told', lambda: screen['lock'] == 0)
    expect('the panel keeps its mode', lambda: near(60))
    put(bl + '/bl_power', '4')
    n = len(claims())
    hold('left-up')
    time.sleep(1.5)
    expect('dark: no claim, no turn', lambda: len(claims()) == n and screen['transform'] == 0)
    put(bl + '/bl_power', '0')
    screen['locked'] = False
    events.sendall(b'activewindow>>a,b\n')
    expect('unlocked: follows again at once', lambda: screen['transform'] == 1, 1.5)
    mode = screen['mode']
    hold('right-up')
    expect('turned while unlocked: no change of mode', lambda: screen['transform'] == 3 and screen['mode'] == mode)
    screen.update(lock=3, locked=True)
    expect('locked a second time: told again', lambda: screen['transform'] == screen['lock'] == 0)
    screen['locked'] = False
    events.sendall(b'activewindow>>a,b\n')
    expect('and it follows again', lambda: screen['transform'] == 3)
    hold('normal')
    time.sleep(0.2)
    events.sendall(b'activewindow>>a,b\n')
    screen.update(lock=3, locked=True)      # between two of our looks
    expect('locked just as it turns: told too', lambda: screen['transform'] == screen['lock'] == 0)
    screen['locked'] = False
    events.sendall(b'activewindow>>a,b\n')
    hold('left-up')
    expect('and it follows once more', lambda: screen['transform'] == 1)
    put(bl + '/bl_power', '4')
    expect('dark without a lock: released', lambda: claims()[-1] == 'ReleaseAccelerometer')
    put(bl + '/bl_power', '0')
    events.sendall(b'activewindow>>a,b\n')
    expect('lit: claimed', lambda: claims()[-1] == 'ClaimAccelerometer')
    open(lock, 'w').close()
    expect('switched off on its side: upright, turn offered', lambda: screen['transform'] == 0 and shell() == 'offer {"from": 0, "to": 1}')
    n = len(claims())
    proxy.kill(); proxy.wait()
    proxy = subprocess.Popen([sys.executable, os.path.join(here, 'fake_proxy.py'), tmp])
    expect('a restarted sensor proxy is claimed again', lambda: len(claims()) == n + 1)
    subprocess.run([prog, 'turn', '1'])
    expect('turned', lambda: screen['transform'] == 1)
    daemon.terminate()
    daemon.wait(5)
    expect('stopped: the screen goes upright', lambda: screen['transform'] == 0)
finally:
    daemon.kill()
    proxy.kill()
sys.exit(bad != 0)
