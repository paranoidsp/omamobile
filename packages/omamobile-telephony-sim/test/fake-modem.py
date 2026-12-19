#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The fake ModemManager against ModemManager 1.24's contract as omatel
reads it (crates/omatel-mm): object layout, property types, call and SMS
state machines, signals, and the control interface. Runs on the private
session bus test/all starts, used here as the "system" bus."""

import json
import os
import subprocess
import sys
import time

import faulthandler
faulthandler.dump_traceback_later(60, exit=True)
import dbus
import dbus.mainloop.glib
from gi.repository import GLib

HERE = os.path.dirname(os.path.abspath(__file__))
FAKE = os.path.join(HERE, "..", "bin", "omamobile-fake-modem")
MM = "org.freedesktop.ModemManager1"
PROPS = "org.freedesktop.DBus.Properties"
failures = 0


def check(name, cond, detail=""):
    global failures
    print("%s - fake modem: %s%s" % ("ok" if cond else "not ok", name, "" if cond else "  # " + str(detail)[:300]))
    if not cond:
        failures += 1


# Refuses the real system bus, and needs an address.
r = subprocess.run([sys.executable, FAKE, "--address", "unix:path=/run/dbus/system_bus_socket"], capture_output=True, text=True, timeout=10)
check("refuses the machine's system bus", r.returncode != 0 and "refusing" in r.stderr, r.stderr)
env = dict(os.environ)
env.pop("DBUS_SYSTEM_BUS_ADDRESS", None)
r = subprocess.run([sys.executable, FAKE], capture_output=True, text=True, timeout=10, env=env)
check("needs a bus address", r.returncode != 0, r.stderr)

addr = os.environ["DBUS_SESSION_BUS_ADDRESS"]
rfd, wfd = os.pipe()
proc = subprocess.Popen([sys.executable, FAKE, "--address", addr, "--ready-fd", str(wfd), "--login1", "yes"], pass_fds=(wfd,))
os.close(wfd)
import atexit
atexit.register(lambda: proc.poll() is None and proc.kill())
check("signals ready", os.read(rfd, 16).startswith(b"ready"))

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
signals = []
for member in ("StateChanged", "CallAdded", "Added", "Deleted", "InterfacesAdded", "PropertiesChanged"):
    bus.add_signal_receiver(lambda *a, m=member, **kw: signals.append((m, kw.get("path"), [str(x) for x in a])),
                            signal_name=member, bus_name=MM, path_keyword="path")


def pump(t=0.3):
    ctx = GLib.MainContext.default()
    end = time.time() + t
    while time.time() < end:
        ctx.iteration(False)
        time.sleep(0.01)


def obj(path):
    return bus.get_object(MM, path, introspect=False)


ctl = dbus.Interface(obj("/org/omatel/MockModem"), "org.omatel.MockModem")
objects = obj("/org/freedesktop/ModemManager1").GetManagedObjects(dbus_interface="org.freedesktop.DBus.ObjectManager")
modem = objects.get("/org/freedesktop/ModemManager1/Modem/0", {})
check("one modem with Modem, 3GPP, Voice and Messaging",
      {"org.freedesktop.ModemManager1.Modem", "org.freedesktop.ModemManager1.Modem.Modem3gpp",
       "org.freedesktop.ModemManager1.Modem.Voice", "org.freedesktop.ModemManager1.Modem.Messaging"} <= set(modem), list(modem))
m = modem.get("org.freedesktop.ModemManager1.Modem", {})
check("modem State is int32 8 (registered)", isinstance(m.get("State"), dbus.Int32) and m["State"] == 8)
check("SignalQuality is (ub)", isinstance(m.get("SignalQuality"), dbus.Struct) and tuple(m["SignalQuality"]) == (64, True))
check("version 1.24.2", obj("/org/freedesktop/ModemManager1").Get(MM, "Version", dbus_interface=PROPS) == "1.24.2")

# An incoming call answered, touch tones, hung up.
call = ctl.Ring("+12025550123")
pump()
check("Ring announces the call (CallAdded, InterfacesAdded)",
      any(s[0] == "CallAdded" and s[2] == [str(call)] for s in signals) and any(s[0] == "InterfacesAdded" for s in signals))
c = obj(call)
props = c.GetAll("org.freedesktop.ModemManager1.Call", dbus_interface=PROPS)
check("a ringing incoming call: State 3, reason 2, Direction 1",
      (props["State"], props["StateReason"], props["Direction"], props["Number"]) == (3, 2, 1, "+12025550123"), dict(props))
try:
    c.SendDtmf("1", dbus_interface="org.freedesktop.ModemManager1.Call")
    check("tones are refused before the call is active", False)
except dbus.DBusException:
    check("tones are refused before the call is active", True)
signals.clear()
c.Accept(dbus_interface="org.freedesktop.ModemManager1.Call")
pump()
check("Accept: StateChanged(3, 4, 3) on the call",
      ("StateChanged", str(call), ["3", "4", "3"]) in signals, signals)
check("Accept: PropertiesChanged State on the call", any(s[0] == "PropertiesChanged" and s[1] == str(call) for s in signals))
c.SendDtmf("1#", dbus_interface="org.freedesktop.ModemManager1.Call")
try:
    c.SendDtmf("x", dbus_interface="org.freedesktop.ModemManager1.Call")
    check("bad tones are refused", False)
except dbus.DBusException:
    check("bad tones are refused", True)
ctl.RemoteHangup(call)
check("the far end hangs up an active call: terminated, reason 4",
      (c.Get("org.freedesktop.ModemManager1.Call", "State", dbus_interface=PROPS),
       c.Get("org.freedesktop.ModemManager1.Call", "StateReason", dbus_interface=PROPS)) == (7, 4))
obj("/org/freedesktop/ModemManager1/Modem/0").DeleteCall(call, dbus_interface="org.freedesktop.ModemManager1.Modem.Voice")
rec = json.loads(ctl.Record())
check("the record has the answer, the tones and the deletion",
      rec["accepted"] == [str(call)] and rec["dtmf"] == ["1#"] and rec["deletedCalls"] == [str(call)] and not rec["calls"], rec)

# An outgoing call rings out and is answered by itself; a missed incoming call.
voice = dbus.Interface(obj("/org/freedesktop/ModemManager1/Modem/0"), "org.freedesktop.ModemManager1.Modem.Voice")
out = voice.CreateCall(dbus.Dictionary({"number": "+12025550199"}, signature="sv"))
obj(out).Start(dbus_interface="org.freedesktop.ModemManager1.Call")
pump(0.7)
check("an outgoing call dials, rings out and is answered",
      obj(out).Get("org.freedesktop.ModemManager1.Call", "State", dbus_interface=PROPS) == 4)
ring2 = ctl.Ring("+12025550123")
ctl.RemoteHangup(ring2)
check("a caller giving up: terminated, reason 5 (refused or busy)",
      obj(ring2).Get("org.freedesktop.ModemManager1.Call", "StateReason", dbus_interface=PROPS) == 5)
try:
    voice.CreateCall(dbus.Dictionary({"number": " "}, signature="sv"))
    check("CreateCall with a blank number is refused", False)
except dbus.DBusException:
    check("CreateCall with a blank number is refused", True)

# SMS: received, sent with a report, the report as a separate SMS, a failed send.
signals.clear()
rx = ctl.ReceiveSms("+12025550142", "hello")
pump()
check("ReceiveSms: Messaging.Added(path, true)", ("Added", "/org/freedesktop/ModemManager1/Modem/0", [str(rx), "1"]) in signals, signals)
sp = obj(rx).GetAll("org.freedesktop.ModemManager1.Sms", dbus_interface=PROPS)
check("a received SMS: State 3, PduType 1 (deliver), a timestamp",
      (sp["State"], sp["PduType"], sp["Text"]) == (3, 1, "hello") and sp["Timestamp"], dict(sp))
messaging = dbus.Interface(obj("/org/freedesktop/ModemManager1/Modem/0"), "org.freedesktop.ModemManager1.Modem.Messaging")
tx = messaging.Create(dbus.Dictionary({"number": "+12025550142", "text": "hi", "delivery-report-request": dbus.Boolean(True)}, signature="sv"))
obj(tx).Send(dbus_interface="org.freedesktop.ModemManager1.Sms")
sp = obj(tx).GetAll("org.freedesktop.ModemManager1.Sms", dbus_interface=PROPS)
check("a sent SMS: State 5, PduType 2, a message reference", (sp["State"], sp["PduType"]) == (5, 2) and sp["MessageReference"] > 0, dict(sp))
rep = ctl.StatusReport(tx, 0)
rp = obj(rep).GetAll("org.freedesktop.ModemManager1.Sms", dbus_interface=PROPS)
check("StatusReport: a separate status-report SMS with the same reference",
      (rp["PduType"], rp["DeliveryState"], rp["MessageReference"]) == (3, 0, sp["MessageReference"]), dict(rp))
ctl.Deliver(tx, 0)
check("Deliver sets DeliveryState on the sent SMS", obj(tx).Get("org.freedesktop.ModemManager1.Sms", "DeliveryState", dbus_interface=PROPS) == 0)
messaging.Delete(rx)
check("Delete removes the SMS", str(rx) not in [str(p) for p in messaging.List()])
ctl.SetFailSends(True)
bad = messaging.Create(dbus.Dictionary({"number": "+12025550142", "text": "x"}, signature="sv"))
try:
    obj(bad).Send(dbus_interface="org.freedesktop.ModemManager1.Sms")
    check("SetFailSends: Send fails", False)
except dbus.DBusException:
    check("SetFailSends: Send fails", obj(bad).Get("org.freedesktop.ModemManager1.Sms", "State", dbus_interface=PROPS) == 0)

# The logind stub for omatel-agent's lock probe.
user = obj("/org/freedesktop/login1/user/self")
_, sess = user.Get("org.freedesktop.login1.User", "Display", dbus_interface=PROPS)
check("login1: locked when started --login1 yes",
      bus.get_object("org.freedesktop.login1", sess, introspect=False).Get("org.freedesktop.login1.Session", "LockedHint", dbus_interface=PROPS) is not None
      and bool(obj(sess).Get("org.freedesktop.login1.Session", "LockedHint", dbus_interface=PROPS)))
ctl.SetLocked("no")
check("login1: SetLocked no unlocks", not bool(obj(sess).Get("org.freedesktop.login1.Session", "LockedHint", dbus_interface=PROPS)))

proc.terminate()
proc.wait(5)
sys.exit(1 if failures else 0)
