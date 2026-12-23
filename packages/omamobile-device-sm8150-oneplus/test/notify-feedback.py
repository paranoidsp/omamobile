#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""notify-feedback: event mapping, DND, burst limit (pure), and an end-to-end run over a private session bus.
usage: notify-feedback.py PATH-TO-notify-feedback"""
import importlib.machinery, importlib.util, os, shutil, subprocess, sys, tempfile, time

path = sys.argv[1]
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
tmp = tempfile.mkdtemp()
os.makedirs(tmp + "/bin")
log = tmp + "/fired"
dndfile = tmp + "/dnd"
open(dndfile, "w").write("off")
for name, body in (("fbcli", "#!/bin/sh\nexit 0\n"), ("qs", '#!/bin/sh\ncat "%s"\n' % dndfile)):
    with open(f"{tmp}/bin/{name}", "w") as f:
        f.write(body)
    os.chmod(f"{tmp}/bin/{name}", 0o755)
os.environ.update(NOTIFYFB_BIN=tmp + "/bin", NOTIFYFB_LOG=log)
loader = importlib.machinery.SourceFileLoader("nf", path)
spec = importlib.util.spec_from_loader("nf", loader)
nf = importlib.util.module_from_spec(spec)
loader.exec_module(nf)


def check(cond, msg):
    if not cond:
        print("not ok -", msg, file=sys.stderr)
        sys.exit(1)


E = nf.event_for
check(E("notify-send", 0, {}) == "notification-new-generic", "plain -> generic")
check(E("Signal", 0, {"category": "im.received"}) == "message-new-instant", "im -> instant")
check(E("telegram", 0, {}) == "message-new-instant", "chat app -> instant")
check(E("x", 0, {"category": "email.arrived"}) == "message-new-email", "email")
check(E("omamessages", 0, {}) == "message-new-sms", "omamessages -> sms")
check(E("x", 3, {}) is None, "an update (replaces_id) is silent")
check(E("Battery", 3, {"urgency": 2, "x-omamobile-alert": True}) == "notification-new-generic", "an update that is news sounds")
check(E("x", 0, {"urgency": 0}) is None, "low urgency is silent")
check(E("x", 0, {"urgency": 2}) == "notification-new-generic", "critical -> generic")
check(E("x", 0, {"suppress-sound": True}) is None, "suppress-sound")
check(E("omarchy", 0, {"x-canonical-private-synchronous": "volume"}) is None, "OSD sync tag is silent")

b = nf.Bridge()
check(b.on_notify("a", 0, {}) == "notification-new-generic", "first fires")
check(b.on_notify("a", 0, {}) is None, "second inside the burst window does not")
b = nf.Bridge()
open(dndfile, "w").write("on")
check(b.on_notify("a", 0, {}) is None, "DND on: no feedback")
open(dndfile, "w").write("off")
check(b.on_notify("a", 0, {}) == "notification-new-generic", "DND off: feedback")
print("ok - event mapping, DND and burst limit")

# end to end: a private bus, a fake Notifications server, the monitor, a Notify call
try:
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
except Exception:
    print("skip - no python-gobject for the end-to-end run")
    sys.exit(0)
if not shutil.which("dbus-daemon"):
    print("skip - no dbus-daemon for the end-to-end run")
    sys.exit(0)
dd = subprocess.Popen(["dbus-daemon", "--config-file=" + os.path.join(os.path.dirname(os.path.abspath(__file__)), "session-bus.conf"), "--nofork", "--print-address=1"], stdout=subprocess.PIPE, text=True)
addr = dd.stdout.readline().strip()
mon = None
try:
    env = dict(os.environ, NOTIFYFB_ADDRESS=addr)
    open(log, "w").close()
    mon = subprocess.Popen([sys.executable, "-I", path], env=env, stdout=subprocess.PIPE, text=True)
    check("watching" in mon.stdout.readline(), "monitor started")
    srv = Gio.DBusConnection.new_for_address_sync(
        addr, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    xml = ('<node><interface name="org.freedesktop.Notifications"><method name="Notify">'
           '<arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>'
           '<arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/>'
           '<arg type="u" direction="out"/></method></interface></node>')
    info = Gio.DBusNodeInfo.new_for_xml(xml)

    def handler(conn, sender, opath, iface, method, params, inv):
        inv.return_value(GLib.Variant("(u)", (1,)))

    srv.register_object("/org/freedesktop/Notifications", info.interfaces[0], handler, None, None)
    Gio.bus_own_name_on_connection(srv, "org.freedesktop.Notifications", Gio.BusNameOwnerFlags.NONE, None, None)
    ctx = GLib.MainContext.default()
    t0 = time.time()
    while time.time() - t0 < 0.5:
        ctx.iteration(False)
    cli = Gio.DBusConnection.new_for_address_sync(
        addr, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

    def notify(app, rid, hints):
        cli.call_sync("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
                      "Notify", GLib.Variant("(susssasa{sv}i)", (app, rid, "", "hi", "body", [], hints, -1)), None,
                      Gio.DBusCallFlags.NONE, 3000, None)

    import threading
    # the server answers from this thread's main context: iterate it while calling from a worker
    def call(app, rid, hints):
        t = threading.Thread(target=notify, args=(app, rid, hints))
        t.start()
        while t.is_alive():
            ctx.iteration(False)
            time.sleep(0.01)
        time.sleep(1.2)

    call("notify-send", 0, {"urgency": GLib.Variant("y", 1)})
    call("Signal", 0, {"category": GLib.Variant("s", "im.received")})
    call("progress", 9, {})
    call("notify-send", 0, {"urgency": GLib.Variant("y", 0)})
    got = open(log).read().split()
    check(got == ["notification-new-generic", "message-new-instant"], f"end to end fired events (got {got})")
    print("ok - end to end over a private session bus: Notify calls reach feedbackd as events; updates and low urgency do not")
finally:
    if mon:
        mon.terminate()
    dd.terminate()
    shutil.rmtree(tmp, ignore_errors=True)
