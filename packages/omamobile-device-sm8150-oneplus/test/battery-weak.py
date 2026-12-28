#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""battery-weak: when it speaks (made-up numbers), and end to end against a made-up UPower on a private bus.
usage: battery-weak.py PATH-TO-battery-weak"""
import importlib.machinery, importlib.util, os, shutil, subprocess, sys, tempfile, time

path = os.path.abspath(sys.argv[1])
sys.dont_write_bytecode = True
tmp = tempfile.mkdtemp()
os.makedirs(tmp + "/ps/bat"); os.makedirs(tmp + "/bin")
os.environ["BATTERY_WEAK_SYSFS"] = tmp + "/ps"
loader = importlib.machinery.SourceFileLoader("bw", path)
bw = importlib.util.module_from_spec(importlib.util.spec_from_loader("bw", loader))
loader.exec_module(bw)


def check(cond, msg):
    if not cond:
        shutil.rmtree(tmp, True)
        sys.exit("not ok - battery-weak: " + msg)


def said(looks, percent=30, loses=True):
    w = bw.Watch()
    return [t for t, v in looks if w.look(t, v, percent, lambda: loses)]


check(said([(0, 3.6), (5, 3.29), (10, 3.6), (900, 3.29)]) == [], "one dip alone, and another 15 min later: nothing")
check(said([(0, 3.29), (5, 3.28)]) == [5], "held for 5 s")
check(said([(0, 3.29), (5, 3.6), (400, 3.2)]) == [400], "again within 10 min")
check(said([(0, 3.29), (1, 3.29), (2, 3.29)]) == [], "the same dip told three times is one")
check(said([(t, 3.31) for t in range(0, 7200, 5)]) == [], "3.31 V is not low")
check(said([(t, 0.0) for t in range(0, 600, 5)]) == [], "0 V is no reading")
check(said([(t, 3.2) for t in range(0, 7300, 5)]) == [5, 3605, 7205], "once an hour")
check(said([(t, 3.2) for t in range(0, 600, 5)], percent=10) == [], "at 10 % the level says it")
check(said([(t, 3.2) for t in range(0, 600, 5)], loses=False) == [], "not while the battery fills")


def emptied(looks, loses=True):
    w = bw.Empty()
    return [t for t, v in looks if w.look(t, v, 15, lambda: loses)]


low = [(t, 3.15) for t in range(0, 300, 5)]
check(emptied(low) == [60], "low for a minute: shut down, once")
check(emptied([(t, 3.15 if t % 55 else 3.21) for t in range(5, 600, 5)]) == [], "one good reading each minute: never")
check(emptied(low, loses=False) == [], "not while it fills")
check(emptied([(t, 3.20) for t in range(0, 600, 5)]) == [] and emptied([(t, 0.0) for t in range(0, 600, 5)]) == [], "3.20 V is not under, 0 V is no reading")
check(emptied([(t, 3.1) for t in range(0, 600, 50)]) == [], "readings far apart (asleep) say nothing about the time between")
check(emptied([(0, 3.1), (30, 3.1), (70, 3.1)]) == [], "three readings are too few")
check(emptied([(t, 3.1) for t in range(0, 600, 30)]) == [90], "upower's slow pace still gets there")
print("ok - battery-empty: only after a full minute under 3.20 V while it loses charge")


def current(ua):
    with open(tmp + "/ps/bat/current_now", "w") as f:
        f.write("%s\n" % ua)


current(-1064000); check(bw.losing(1, "bat") and bw.losing(5, "bat"), "'charging' on a weak cable, but it loses")
current(900000); check(not bw.losing(1, "bat") and bw.losing(2, "bat"), "it charges; discharging needs no current")
current("x"); check(not bw.losing(1, "bat") and not bw.losing(1, "gone"), "no current, no claim")
print("ok - battery-weak: two dips within ten minutes, only while it loses charge, once an hour")

try:
    from gi.repository import Gio, GLib
except ImportError:
    print("skip - battery-weak: no python-gobject for the run against a bus")
    shutil.rmtree(tmp, True)
    sys.exit(0)

with open(tmp + "/bin/omamobile-saver", "w") as f:
    f.write('#!/bin/sh\necho "saver $*" >>"%s/calls"\n[ ! -e "%s/old" ]\n' % (tmp, tmp))
with open(tmp + "/bin/notify-send", "w") as f:
    f.write('#!/bin/sh\necho "note $*" >>"%s/calls"\n' % tmp)
for n in ("omamobile-saver", "notify-send"):
    os.chmod(tmp + "/bin/" + n, 0o755)
daemon = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
address = daemon.stdout.readline().strip()
child = None
try:
    bus = Gio.DBusConnection.new_for_address_sync(
        address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    props = "".join('<property name="%s" type="%s" access="read"/>' % p for p in
                    (("Type", "u"), ("PowerSupply", "b"), ("Voltage", "d"), ("Percentage", "d"), ("State", "u"), ("NativePath", "s"), ("UpdateTime", "t")))
    info = Gio.DBusNodeInfo.new_for_xml(
        '<node><interface name="org.freedesktop.UPower"><method name="EnumerateDevices"><arg type="ao" direction="out"/></method></interface>'
        '<interface name="org.freedesktop.UPower.Device">%s</interface></node>' % props)
    V = GLib.Variant
    base = "/org/freedesktop/UPower/devices/"
    devices = {base + n: {"Type": V("u", 2), "PowerSupply": V("b", own), "Voltage": V("d", 3.7), "Percentage": V("d", 29.0), "State": V("u", 2),
                          "NativePath": V("s", n), "UpdateTime": V("t", 1)} for n, own in (("bat", True), ("earphones", False))}
    bus.register_object("/org/freedesktop/UPower", info.interfaces[0],
                        lambda c, s, p, i, m, a, inv: inv.return_value(V("(ao)", (list(devices),))), None, None)
    for p in devices:
        bus.register_object(p, info.interfaces[1], None, lambda c, s, path, i, name: devices[path][name], None)
    bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName", V("(su)", ("org.freedesktop.UPower", 0)), None, 0, -1, None)

    def pump(seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            GLib.MainContext.default().iteration(False)
            time.sleep(0.005)

    def news(device, **values):
        values["UpdateTime"] = V("t", devices[base + device]["UpdateTime"].unpack() + 1)
        devices[base + device].update(values)
        bus.emit_signal(None, base + device, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        V("(sa{sv}as)", ("org.freedesktop.UPower.Device", values, [])))
        pump(0.3)

    def calls():
        try:
            with open(tmp + "/calls") as f:
                return f.read().splitlines()
        except OSError:
            return []

    def run(*args):
        global child
        child = subprocess.Popen([path, *args], stdout=subprocess.PIPE, env={
            **os.environ, "DBUS_SESSION_BUS_ADDRESS": address, "BATTERY_WEAK_BUS": "session", "BATTERY_WEAK_GAP": "0.1", "PATH": tmp + "/bin:/usr/bin"})
        os.set_blocking(child.stdout.fileno(), False)
        end, text = time.monotonic() + 15, b""
        while b"listening" not in text and time.monotonic() < end:
            pump(0.05); text += child.stdout.read() or b""
        check(b"listening to bat\n" in text, "listens to the phone's battery only: %r" % text)

    run()
    news("earphones", Voltage=V("d", 3.1)); news("earphones", Voltage=V("d", 3.1))
    current(300000)
    news("bat", Voltage=V("d", 3.2), State=V("u", 1)); news("bat", Voltage=V("d", 3.21))
    news("bat", Voltage=V("d", 3.6), State=V("u", 2)); news("bat", Voltage=V("d", 3.25))
    check(calls() == [], "earphones, charging, and one dip say nothing: %s" % calls())
    current(-900000)
    news("bat", Voltage=V("d", 3.24), State=V("u", 1))
    check(calls() == ["saver weak 29"], "the second dip, on a cable that gives too little: %s" % calls())
    news("bat", Voltage=V("d", 3.1)); news("bat", Voltage=V("d", 3.2))
    check(len(calls()) == 1, "then quiet")
    child.terminate(); child.wait()
    open(tmp + "/old", "w").close(); os.unlink(tmp + "/calls"); run()
    news("bat", Voltage=V("d", 3.1)); news("bat", Voltage=V("d", 3.2))
    check(len(calls()) == 2 and calls()[1].startswith("note -u critical Battery is weaker than shown"), "a shell that doesn't know it: the plain notice: %s" % calls())
    child.terminate(); child.wait(); os.unlink(tmp + "/calls")
    for n in ("wall", "systemctl"):
        with open(tmp + "/bin/" + n, "w") as f:
            f.write('#!/bin/sh\necho "%s $*" >>"%s/calls"\n' % (n, tmp))
        os.chmod(tmp + "/bin/" + n, 0o755)
    os.environ["BATTERY_EMPTY_HELD"] = "1"
    run("--shutdown")
    news("bat", Voltage=V("d", 3.1), State=V("u", 1)); news("bat", Voltage=V("d", 3.11))
    news("bat", Voltage=V("d", 3.6)); news("bat", Voltage=V("d", 3.12))
    check(calls() == [], "a good reading in between: nothing: %s" % calls())
    for _ in range(5):
        news("bat", Voltage=V("d", 3.1))
    check(calls() == ["wall -n Battery empty: shutting down", "systemctl poweroff"], "held low on a weak cable: powers off once: %s" % calls())
finally:
    if child:
        child.terminate()
    daemon.terminate()
    shutil.rmtree(tmp, True)
print("ok - battery-weak: end to end on a private bus")
