#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/hotspot.py against a made-up NetworkManager on a bus of its own. The names and passwords are made up."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
try:
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib
except ImportError as e:
    print('ok - hotspot backend # skipped:', e)
    sys.exit(0)
if not shutil.which('dbus-daemon'):
    print('ok - hotspot backend # skipped: no dbus-daemon')
    sys.exit(0)

NM, ROOT = 'org.freedesktop.NetworkManager', '/org/freedesktop/NetworkManager'
SEC, WIFI = '802-11-wireless-security', '802-11-wireless'
t = tempfile.mkdtemp()
with open(t + '/bus.conf', 'w') as f:
    f.write('<busconfig><type>system</type><listen>unix:path=%s/bus</listen><policy context="default"><allow send_destination="*"/>'
            '<allow receive_sender="*"/><allow own="*"/></policy></busconfig>' % t)
daemon = subprocess.Popen(['dbus-daemon', '--config-file=' + t + '/bus.conf', '--nofork'])
for _ in range(100):
    if os.path.exists(t + '/bus'):
        break
    time.sleep(0.05)
os.environ['DBUS_SYSTEM_BUS_ADDRESS'] = 'unix:path=' + t + '/bus'
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
name = dbus.service.BusName(NM, bus)
world = {'conns': {}, 'active': None, 'starts': [], 'bad': None, 'deny': False, 'updates': 0}


class Denied(dbus.DBusException):
    _dbus_error_name = NM + '.Settings.PermissionDenied'


class Conn(dbus.service.Object):
    def __init__(self, path, s):
        self.s = s
        super().__init__(name, path)

    @dbus.service.method(NM + '.Settings.Connection', out_signature='a{sa{sv}}')
    def GetSettings(self):      # as NetworkManager: without the password
        return {k: {a: b for a, b in v.items() if a != 'psk'} for k, v in self.s.items()}

    @dbus.service.method(NM + '.Settings.Connection', in_signature='s', out_signature='a{sa{sv}}')
    def GetSecrets(self, _):
        return {SEC: {'psk': self.s[SEC]['psk']}}

    @dbus.service.method(NM + '.Settings.Connection', in_signature='a{sa{sv}}')
    def Update(self, s):
        if world['deny']:
            raise Denied('no: ' + s[SEC]['psk'])
        assert 'psk' in s[SEC]      # one without it would lose the password
        world['updates'] += 1
        self.s = s


class Settings(dbus.service.Object):
    @dbus.service.method(NM + '.Settings', out_signature='ao')
    def ListConnections(self):
        return dbus.Array([dbus.ObjectPath(p) for p in world['conns']], signature='o')

    @dbus.service.method(NM + '.Settings', in_signature='a{sa{sv}}', out_signature='o')
    def AddConnection(self, s):
        return add(s)


class Props(dbus.service.Object):
    def __init__(self, path, get):
        self.get = get
        super().__init__(name, path)

    @dbus.service.method('org.freedesktop.DBus.Properties', in_signature='ss', out_signature='v')
    def Get(self, _, key):
        return self.get(key)

    @dbus.service.method(NM, in_signature='ooo', out_signature='o')
    def ActivateConnection(self, conn, device, _):
        s = world['conns'][str(conn)].s
        world['starts'].append(bytes(s[WIFI]['ssid']).decode())
        world['active'] = 4 if world['bad'] in (world['starts'][-1], 'all') else 2
        return dbus.ObjectPath('/active')


def add(s):
    p = ROOT + '/Settings/%d' % (len(world['conns']) + 1)
    world['conns'][p] = Conn(p, s)
    return dbus.ObjectPath(p)


def conn(id_, mode, ssid, psk):
    return {'connection': {'id': id_, 'type': WIFI, 'uuid': id_}, WIFI: {'mode': mode, 'ssid': dbus.ByteArray(ssid.encode()), 'band': 'bg'},
            SEC: {'key-mgmt': 'wpa-psk', 'psk': psk}, 'ipv4': {'method': 'shared'}}


hot = lambda: next((p for p, c in world['conns'].items() if c.s[WIFI]['mode'] == 'ap'), '/')
Settings(name, ROOT + '/Settings')
Props(ROOT, lambda k: dbus.Array(['/active'] if world['active'] == 2 else [], signature='o'))
Props('/active', lambda k: {'State': dbus.UInt32(world['active'] or 4), 'Connection': dbus.ObjectPath(hot()), 'Devices': dbus.Array(['/dev0'], signature='o')}[k])
Props('/dev0', lambda k: 'wlan0')
loop = GLib.MainLoop()
os.makedirs(t + '/bin')
with open(t + '/bin/iw', 'w') as f:
    f.write('#!/bin/sh\n[ "$*" = "dev wlan0 station dump" ] && printf "Station aa (on wlan0)\\n\\tx\\nStation bb (on wlan0)\\n"\n')
os.chmod(t + '/bin/iw', 0o755)


def run(*a, ask=None):
    """the backend, while this process answers as NetworkManager"""
    out = {}

    def work():
        out['r'] = subprocess.run(['python3', '-I', '-B', HERE + '/backends/hotspot.py', *a], input=json.dumps(ask) if ask is not None else '',
                                  env={**os.environ, 'PATH': t + '/bin:' + os.environ['PATH']}, capture_output=True, text=True, timeout=60)
        GLib.idle_add(loop.quit)
    th = threading.Thread(target=work)
    th.start()
    loop.run()
    th.join()
    r = out['r']
    assert r.returncode == 0 and not r.stderr, r
    for secret in ('made-up-1', 'made-up-2', 'made-up-3'):
        assert a == ('get', 'password') or secret not in r.stdout, 'the password is printed only when asked for'
    return json.loads(r.stdout)


def saved():
    s = world['conns'][hot()].s
    return bytes(s[WIFI]['ssid']).decode(), str(s[SEC]['psk'])


try:
    add(conn('Hotspot', 'infrastructure', 'somebody\'s network of that name', 'not-ours-1'))
    assert run('get') == {'name': '', 'on': False, 'people': 0}
    assert 'password' in run('set', ask={'name': 'Test', 'password': None})['error'] and len(world['conns']) == 1
    # the first one, made here; nothing starts
    assert run('set', ask={'name': 'Tést 1', 'password': 'made-up-1'}) == {'name': 'Tést 1', 'on': False, 'people': 0}
    assert saved() == ('Tést 1', 'made-up-1') and world['starts'] == []
    assert run('get', 'password') == {'password': 'made-up-1'}
    s = world['conns'][hot()].s
    assert s['connection']['autoconnect'] == False and s['ipv4']['method'] == 'shared', s
    # off stays off; only what was given changes; what else stands in it stays
    s['ipv4']['address-data'] = 'kept'
    assert run('set', ask={'name': 'Test 2', 'password': None})['name'] == 'Test 2' and saved() == ('Test 2', 'made-up-1')
    run('set', ask={'name': 'Test 2', 'password': 'made-up-2'})
    assert saved() == ('Test 2', 'made-up-2') and world['starts'] == [] and world['conns'][hot()].s['ipv4']['address-data'] == 'kept'
    n = world['updates']
    run('set', ask={'name': 'Test 2', 'password': 'made-up-2'})
    assert world['updates'] == n, 'the same again changes nothing'
    # on: says who is there, starts again, and goes back if that fails
    world['active'] = 2
    assert run('get') == {'name': 'Test 2', 'on': True, 'people': 2}
    assert run('set', ask={'name': 'Test 3', 'password': 'made-up-3'})['on'] and world['starts'] == ['Test 3']
    world['bad'] = 'Test 4'
    assert 'are back.' in run('set', ask={'name': 'Test 4', 'password': 'made-up-1'})['error']
    assert saved() == ('Test 3', 'made-up-3') and world['starts'][-2:] == ['Test 4', 'Test 3'] and world['active'] == 2
    world['bad'] = 'all'
    assert 'off now' in run('set', ask={'name': 'Test 4', 'password': None})['error'] and saved() == ('Test 3', 'made-up-3')
    world.update(bad=None, active=None)
    # not allowed; NetworkManager's own words, which could hold the password, are not passed on
    world['deny'] = True
    assert run('set', ask={'name': 'Test 5', 'password': 'made-up-1'}) == {'error': 'The phone does not allow this change.'}
    world['deny'] = False
    for ask in ({'name': '', 'password': 'made-up-1'}, {'name': 'x' * 33, 'password': None}, {'name': 'é' * 17, 'password': None}, {'name': 'a\nb', 'password': None},
                {'name': 'Test', 'password': 'short-1'}, {'name': 'Test', 'password': 'x' * 64}, {'name': 'Test', 'password': 'pässword-1'}, {}):
        assert 'error' in run('set', ask=ask), ask
    assert saved() == ('Test 3', 'made-up-3')
    print('ok - hotspot: name and password, off stays off, a failed start goes back, the password only when asked for')
finally:
    daemon.terminate()
    shutil.rmtree(t, ignore_errors=True)
