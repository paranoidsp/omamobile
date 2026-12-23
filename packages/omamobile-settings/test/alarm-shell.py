#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A ringing alarm and the shell that shows it, with the real notify-send on a bus of its own. The stand-in for the shell
follows the rule in Omarchy's plugins/notifications/Delivery.js: with Do not disturb on, or an app in full screen, it closes
every notification at once except a critical one from the app name "notify-send". It reports that as close reason 2, the
same as a swipe (seen with Quickshell 0.3.2, `tracked = false`)."""
import os, shutil, subprocess, sys, tempfile, time

here = os.path.dirname(os.path.abspath(__file__))

SHELL = r'''
import sys, dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
quiet, press, log = sys.argv[1] == "quiet", sys.argv[2], sys.argv[3]
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
I = "org.freedesktop.Notifications"
class S(dbus.service.Object):
    n = 0
    @dbus.service.method(I, in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app, rep, icon, summary, body, actions, hints, timeout):
        self.n += 1
        i = self.n
        shown = not quiet or (app == "notify-send" and int(hints.get("urgency", 1)) == 2)
        print("shown" if shown else "put-away", file=open(log, "a"), flush=True)
        if not shown:
            GLib.timeout_add(50, lambda: self.NotificationClosed(i, 2))
        elif press != "-":
            GLib.timeout_add(1500, lambda: (self.ActionInvoked(i, press), self.NotificationClosed(i, 2)) and False)
        return dbus.UInt32(i)
    @dbus.service.method(I, out_signature="as")
    def GetCapabilities(self): return ["actions", "body"]
    @dbus.service.method(I, out_signature="ssss")
    def GetServerInformation(self): return "t", "t", "1", "1.2"
    @dbus.service.method(I, in_signature="u")
    def CloseNotification(self, i): self.NotificationClosed(i, 3)
    @dbus.service.signal(I, signature="uu")
    def NotificationClosed(self, i, r): pass
    @dbus.service.signal(I, signature="us")
    def ActionInvoked(self, i, a): pass
b = dbus.SessionBus(); name = dbus.service.BusName(I, b); s = S(b, "/org/freedesktop/Notifications")
print("up", file=open(log, "a"), flush=True)
GLib.MainLoop().run()
'''


def lines(path):
    return open(path).read().split() if os.path.exists(path) else []


def wait_for(what, count, path, seconds=15):
    end = time.monotonic() + seconds
    while lines(path).count(what) < count:
        if time.monotonic() > end:
            sys.exit(f"not ok - no '{what}' ({count}) within {seconds} s: {lines(path)}")
        time.sleep(.1)


def case(quiet, restart):
    t = tempfile.mkdtemp()
    kids = []
    try:
        log = t + "/log"
        os.makedirs(t + "/bin"); os.makedirs(t + "/conf/alarms")
        open(t + "/shell.py", "w").write(SHELL)
        for name, body in {"omamobile-alarm-ring": f'echo ring >>"{log}"; trap \'echo stop >>"{log}"; exit 0\' TERM; while :; do sleep .1; done',
                           "systemctl": "exit 0", "systemd-inhibit": "exit 0"}.items():
            with open(f"{t}/bin/{name}", "w") as f: f.write("#!/bin/sh\n" + body + "\n")
            os.chmod(f"{t}/bin/{name}", 0o755)
        open(t + "/conf/alarms/a.alarm", "w").write(f"id=a\nlabel=Up\nrepeat=once\ncalendar={time.strftime('%F %T')}\n")
        env = dict(os.environ, PATH=t + "/bin:" + os.environ["PATH"], MOBILE_OS_CONF=t + "/conf", MOBILE_OS_STATE=t + "/state", HOME=t)

        def shell(press):
            before = lines(log).count("up")
            p = subprocess.Popen([sys.executable, t + "/shell.py", quiet, press, log])
            kids.append(p)
            wait_for("up", before + 1, log)
            return p
        s = shell("-" if restart else "dismiss")
        a = subprocess.Popen([os.path.join(here, "../bin/mobile-os"), "_fire", "alarm", "a"], env=env, stdin=subprocess.DEVNULL)
        kids.append(a)
        wait_for("shown", 1, log)
        if restart:
            time.sleep(1.5)
            s.kill(); s.wait()
            time.sleep(2)
            assert a.poll() is None and "stop" not in lines(log), "the alarm ended with the shell"
            shell("dismiss")
            wait_for("shown", 2, log)
        try:
            a.wait(15)
        except subprocess.TimeoutExpired:
            sys.exit(f"not ok - Dismiss doesn't end it: {lines(log)}")
        assert lines(log)[-1] == "stop" and "put-away" not in lines(log), lines(log)
    finally:
        for k in kids:
            if k.poll() is None: k.kill()
            k.wait()
        shutil.rmtree(t)


if "--in-bus" not in sys.argv:
    try:
        import dbus, gi  # noqa: F401
    except ImportError:
        print("skip - needs python-dbus and python-gobject"); sys.exit(0)
    if not all(map(shutil.which, ("notify-send", "dbus-run-session", "busctl"))):
        print("skip - needs notify-send, dbus-run-session and busctl"); sys.exit(0)
    os.execvp("dbus-run-session", ["dbus-run-session", "--", sys.executable, os.path.abspath(__file__), "--in-bus"])
case("quiet", False)
print("ok - Do not disturb on, or an app in full screen: the alarm is shown, and Dismiss ends it")
case("open", True)
print("ok - the shell restarts while it rings: it rings on, is shown again, and Dismiss ends it")
case("quiet", True)
print("ok - the same with Do not disturb on")
