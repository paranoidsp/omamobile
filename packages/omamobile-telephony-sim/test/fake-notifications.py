#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A recording org.freedesktop.Notifications server for the scene tests,
on the session bus it is started on (a private one: test/all runs the
scenes under dbus-run-session). It advertises inline-reply as the phone's
shell does, appends every Notify and CloseNotification to the JSON-lines
file given as its argument, and answers like a person through
`org.omamobile.test.Notifications` at /test: Invoke(u id, s action),
Reply(u id, s text), Dismiss(u id)."""

import json
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

IFACE = "org.freedesktop.Notifications"
TEST = "org.omamobile.test.Notifications"


def plain(v):
    if isinstance(v, (dbus.Boolean,)):
        return bool(v)
    if isinstance(v, (dbus.Byte, dbus.Int16, dbus.Int32, dbus.Int64, dbus.UInt16, dbus.UInt32, dbus.UInt64)):
        return int(v)
    if isinstance(v, (dbus.Array, list)):
        return [plain(x) for x in v]
    if isinstance(v, (dbus.Dictionary, dict)):
        return {str(k): plain(x) for k, x in v.items()}
    return str(v)


class Server(dbus.service.Object):
    def __init__(self, bus, log):
        super().__init__(bus, "/org/freedesktop/Notifications")
        self.add_to_connection(bus, "/test")
        self.log, self.next = log, 0

    SUPPORTS_MULTIPLE_OBJECT_PATHS = True

    def write(self, rec):
        with open(self.log, "a") as f:
            f.write(json.dumps(rec) + "\n")

    @dbus.service.method(IFACE, out_signature="as")
    def GetCapabilities(self):
        return ["actions", "body", "body-markup", "inline-reply", "persistence"]

    @dbus.service.method(IFACE, in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app, replaces, icon, summary, body, actions, hints, timeout):
        if replaces:
            nid = int(replaces)
        else:
            self.next += 1
            nid = self.next
        acts = [str(a) for a in actions]
        self.write({"op": "notify", "id": nid, "app": str(app), "replaces": int(replaces), "summary": str(summary),
                    "body": str(body), "actions": dict(zip(acts[0::2], acts[1::2])), "hints": plain(hints),
                    "timeout": int(timeout)})
        return dbus.UInt32(nid)

    @dbus.service.method(IFACE, in_signature="u")
    def CloseNotification(self, nid):
        self.write({"op": "close", "id": int(nid)})
        self.NotificationClosed(nid, 3)

    @dbus.service.method(IFACE, out_signature="ssss")
    def GetServerInformation(self):
        return ("fake-notifications", "omamobile", "1", "1.2")

    @dbus.service.signal(IFACE, signature="us")
    def ActionInvoked(self, nid, key):
        pass

    @dbus.service.signal(IFACE, signature="uu")
    def NotificationClosed(self, nid, reason):
        pass

    @dbus.service.signal(IFACE, signature="us")
    def NotificationReplied(self, nid, text):
        pass

    @dbus.service.method(TEST, in_signature="us")
    def Invoke(self, nid, key):
        self.ActionInvoked(nid, key)

    @dbus.service.method(TEST, in_signature="us")
    def Reply(self, nid, text):
        self.NotificationReplied(nid, text)

    @dbus.service.method(TEST, in_signature="u")
    def Dismiss(self, nid):
        self.NotificationClosed(nid, 2)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    server = Server(bus, sys.argv[1])  # noqa: F841
    name = dbus.service.BusName(IFACE, bus, do_not_queue=True)  # noqa: F841
    print("ready", flush=True)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
