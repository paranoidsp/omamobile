#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The hotspot's name and password, for its page in Settings.

  hotspot.py get             {"name", "on", "people"}: people is null when that can't be told
  hotspot.py get password    {"password"}
  hotspot.py set             stdin: {"name": text, "password": text or null (as it is)}

NetworkManager's connection "Hotspot" is the only place where the two stand: the quick settings tile
switches the same one. They go to it over D-Bus, never on a command line, and the password is printed only when asked for,
into the pipe of the app. A hotspot that is off stays off. One that is on starts again with the new values; if it
doesn't, the old ones are put back.
"""
import json
import subprocess
import sys
import time
import uuid

import dbus

NM, ROOT = 'org.freedesktop.NetworkManager', '/org/freedesktop/NetworkManager'
WIFI, SEC = '802-11-wireless', '802-11-wireless-security'
NAME = 'Hotspot'


class Told(Exception):
    """a sentence for the person"""


def iface(path, name):
    return dbus.Interface(dbus.SystemBus().get_object(NM, path), name)


def prop(path, name, key):
    return iface(path, 'org.freedesktop.DBus.Properties').Get(name, key)


def find():
    """(path, settings) of the hotspot, or (None, None)"""
    for path in iface(ROOT + '/Settings', NM + '.Settings').ListConnections():
        s = iface(path, NM + '.Settings.Connection').GetSettings()
        if s['connection']['id'] == NAME and str(s.get(WIFI, {}).get('mode', '')) == 'ap':
            return path, s
    return None, None


def secrets(path):
    return iface(path, NM + '.Settings.Connection').GetSecrets(SEC).get(SEC, {})


def active(path):
    """(active connection, its device) while the hotspot is on"""
    for a in prop(ROOT, NM, 'ActiveConnections'):
        try:
            if prop(a, NM + '.Connection.Active', 'Connection') == path and prop(a, NM + '.Connection.Active', 'State') in (1, 2):
                return a, prop(a, NM + '.Connection.Active', 'Devices')[0]
        except (dbus.DBusException, IndexError):
            pass    # gone meanwhile
    return None, None


def people(device):
    try:
        name = str(prop(device, NM + '.Device', 'Interface'))
        r = subprocess.run(['iw', 'dev', name, 'station', 'dump'], capture_output=True, text=True, timeout=5)
        return sum(line.startswith('Station ') for line in r.stdout.splitlines()) if r.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired, dbus.DBusException):
        return None


def get():
    path, s = find()
    if not path:
        return {'name': '', 'on': False, 'people': 0}
    a, device = active(path)
    return {'name': bytes(s[WIFI]['ssid']).decode(errors='replace'), 'on': a is not None, 'people': people(device) if a else 0}


def start(path, device):
    """on with what is saved now; False if it doesn't come up"""
    try:
        a = iface(ROOT, NM).ActivateConnection(dbus.ObjectPath(path), dbus.ObjectPath(device), dbus.ObjectPath('/'))
        for _ in range(100):
            state = prop(a, NM + '.Connection.Active', 'State')
            if state == 2:
                return True
            if state > 2:
                return False
            time.sleep(0.2)
    except dbus.DBusException:
        pass
    return False


def check(name, password):
    if not isinstance(name, str) or not name.strip() or not name.isprintable():
        raise Told('Give the hotspot a name.')
    if len(name.encode()) > 32:
        raise Told('That name is too long: 32 letters at most, fewer with accents or emoji.')
    if password is not None and not (isinstance(password, str) and 8 <= len(password) <= 63 and all(' ' <= c <= '~' for c in password)):
        raise Told('The password needs 8 to 63 letters, digits or signs, without accents or emoji.')


def change(ask):
    name, password = ask.get('name'), ask.get('password')
    check(name, password)
    ssid = dbus.ByteArray(name.encode())
    path, s = find()
    if not path:
        if password is None:
            raise Told('Choose a password too.')
        iface(ROOT + '/Settings', NM + '.Settings').AddConnection(dbus.Dictionary({
            'connection': {'id': NAME, 'uuid': str(uuid.uuid4()), 'type': WIFI, 'autoconnect': False},
            WIFI: {'mode': 'ap', 'ssid': ssid},
            SEC: {'key-mgmt': 'wpa-psk', 'proto': ['rsn'], 'pairwise': ['ccmp'], 'group': ['ccmp'], 'psk': password},
            'ipv4': {'method': 'shared'}, 'ipv6': {'method': 'ignore'}}, signature='sa{sv}'))
        return
    c = iface(path, NM + '.Settings.Connection')
    old_secret = secrets(path)
    s.setdefault(SEC, dbus.Dictionary({'key-mgmt': 'wpa-psk'}, signature='sv')).update(old_secret)
    if bytes(s[WIFI]['ssid']) == name.encode() and password in (None, str(old_secret.get('psk', ''))):
        return
    before = dbus.Dictionary({k: dbus.Dictionary(v, signature='sv') for k, v in s.items()}, signature='sa{sv}')
    s[WIFI]['ssid'] = ssid
    if password is not None:
        s[SEC]['psk'] = password
    _, device = active(path)
    c.Update(s)
    if device and not start(path, device):
        c.Update(before)
        raise Told('The hotspot did not start with that. The old name and password are back%s.'
                   % ('' if start(path, device) else ', but it is off now'))


def main(a):
    try:
        if a == ['get']:
            out = get()
        elif a == ['get', 'password']:
            path, _ = find()
            out = {'password': str(secrets(path).get('psk', '')) if path else ''}
        elif a == ['set']:
            change(json.load(sys.stdin))
            out = get()
        else:
            sys.exit('usage: hotspot.py get [password] | set')
    except Told as e:
        out = {'error': str(e)}
    except dbus.DBusException as e:     # its name only: a message could repeat what was sent
        denied = e.get_dbus_name().endswith(('PermissionDenied', 'AccessDenied'))
        out = {'error': 'The phone does not allow this change.' if denied else 'The network service did not answer as it should.'}
    except ValueError:
        out = {'error': 'That could not be read.'}
    print(json.dumps(out))


main(sys.argv[1:])
