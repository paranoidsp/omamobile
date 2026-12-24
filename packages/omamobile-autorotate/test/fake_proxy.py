#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""A made-up iio-sensor-proxy on the session bus, for tests and for a phone that lies still.
Says what DIR/orientation holds, and writes every claim and release to DIR/claims."""
import os
import sys
import gi
gi.require_version('Gio', '2.0')
from gi.repository import Gio, GLib

d = sys.argv[1]
XML = '''<node><interface name="net.hadess.SensorProxy">
<method name="ClaimAccelerometer"/><method name="ReleaseAccelerometer"/>
<property name="HasAccelerometer" type="b" access="read"/>
<property name="AccelerometerOrientation" type="s" access="read"/></interface></node>'''


def held():
    try:
        return open(os.path.join(d, 'orientation')).read().strip() or 'undefined'
    except OSError:
        return 'undefined'


def call(conn, sender, path, iface, method, params, inv):
    with open(os.path.join(d, 'claims'), 'a') as f:
        f.write(method + '\n')
    inv.return_value(None)


def get(conn, sender, path, iface, prop):
    return GLib.Variant('b', True) if prop == 'HasAccelerometer' else GLib.Variant('s', held())


bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.register_object('/net/hadess/SensorProxy', Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, get, None)
Gio.bus_own_name_on_connection(bus, 'net.hadess.SensorProxy', Gio.BusNameOwnerFlags.NONE, None, None)
last = [held()]


def tick():
    now = held()
    if now != last[0]:
        last[0] = now
        bus.emit_signal(None, '/net/hadess/SensorProxy', 'org.freedesktop.DBus.Properties', 'PropertiesChanged',
                        GLib.Variant('(sa{sv}as)', ('net.hadess.SensorProxy',
                                                    {'AccelerometerOrientation': GLib.Variant('s', now)}, [])))
    return True


GLib.timeout_add(50, tick)
GLib.MainLoop().run()
