#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The real daemon against a sensor proxy on a private bus: the light sensor comes up 1, 10 and 60 s late (at the same
time, about a minute in all), the proxy comes up late, is never there, and is restarted."""
import os
import subprocess
import sys
import tempfile
import time

A = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "libexec", "autobrightness")

# The proxy: HasAmbientLight turns true after argv[1] seconds (-1: never); a claim is answered and then 1000 lux sent.
MOCK = r'''
import sys
from gi.repository import Gio, GLib
late = float(sys.argv[1])
XML = """<node><interface name="net.hadess.SensorProxy"><method name="ClaimLight"/><method name="ReleaseLight"/>
<property name="HasAmbientLight" type="b" access="read"/><property name="LightLevel" type="d" access="read"/></interface></node>"""
state = {"HasAmbientLight": False, "LightLevel": 0.0}
def var(k):
    return GLib.Variant("b" if k == "HasAmbientLight" else "d", state[k])
def put(k, v):
    state[k] = v
    bus.emit_signal(None, "/net/hadess/SensorProxy", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", ("net.hadess.SensorProxy", {k: var(k)}, [])))
    return False
def call(c, sender, path, iface, method, args, inv):
    if method == "ClaimLight" and not state["HasAmbientLight"]:
        inv.return_dbus_error("net.hadess.SensorProxy.Error", "no sensor")
        return
    print(method, flush=True)
    inv.return_value(None)
    if method == "ClaimLight":
        GLib.timeout_add(100, put, "LightLevel", 1000.0)
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
bus.register_object("/net/hadess/SensorProxy", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call,
                    lambda c, s, p, i, k: var(k), None)
Gio.bus_own_name_on_connection(bus, "net.hadess.SensorProxy", Gio.BusNameOwnerFlags.NONE, None, None)
if late >= 0:
    GLib.timeout_add(int(1000 * late), put, "HasAmbientLight", True)
GLib.MainLoop().run()
'''


class Phone:
    """a private bus, a screen at 20 %, and the daemon"""

    def __init__(self, name, give_up=600):
        self.name = name
        self.t = tempfile.TemporaryDirectory()
        d = self.t.name
        bl = os.path.join(d, "backlight", "panel")
        os.makedirs(bl)
        os.makedirs(os.path.join(d, "bin"))
        os.makedirs(os.path.join(d, "conf", "omamobile"))
        for f, v in (("brightness", "20"), ("max_brightness", "100"), ("bl_power", "0")):
            open(os.path.join(bl, f), "w").write(v + "\n")
        open(os.path.join(d, "conf", "omamobile", "autobrightness.conf"), "w").write("on=1\n")
        for prog, body in (("brightnessctl", 'v=${@: -1}; echo "${v//[!0-9]/}" >%s/brightness' % bl), ("omarchy-hw-display", "echo panel")):
            p = os.path.join(d, "bin", prog)
            open(p, "w").write("#!/bin/bash\n%s\n" % body)
            os.chmod(p, 0o755)
        conf = os.path.join(d, "bus.conf")
        open(conf, "w").write('<busconfig><type>session</type><listen>unix:path=%s/bus</listen><policy context="default">'
                              '<allow send_destination="*"/><allow own="*"/><allow eavesdrop="true"/></policy></busconfig>' % d)
        self.bus = subprocess.Popen(["dbus-daemon", "--config-file=" + conf, "--nofork", "--print-address"], stdout=subprocess.PIPE, text=True)
        self.env = dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=self.bus.stdout.readline().strip(), PATH=d + "/bin:" + os.environ["PATH"],
                        XDG_CONFIG_HOME=d + "/conf", XDG_RUNTIME_DIR=d, AUTOBRIGHTNESS_DEFAULT=d + "/none",
                        AUTOBRIGHTNESS_BACKLIGHT=d + "/backlight", AUTOBRIGHTNESS_IDLE_MS="10000", AUTOBRIGHTNESS_GIVE_UP_S=str(give_up))
        self.bl = bl
        self.mock = self.daemon = None

    def proxy(self, late):
        self.mock = subprocess.Popen([sys.executable, "-c", MOCK, str(late)], env=self.env, stdout=subprocess.PIPE, text=True)

    def start(self):
        self.log = open(os.path.join(self.t.name, "log"), "w+")
        self.daemon = subprocess.Popen([sys.executable, "-I", A], env=self.env, stderr=self.log)

    def level(self):
        return int(open(self.bl + "/brightness").read().strip() or 0)

    def set(self, v):
        open(self.bl + "/brightness", "w").write("%d\n" % v)

    def wait(self, cond, seconds, what):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if cond():
                return
            if self.daemon.poll() is not None:
                break
            time.sleep(0.1)
        self.log.seek(0)
        sys.exit("not ok - %s: %s (brightness %d, exit %s, %s)" % (self.name, what, self.level(), self.daemon.poll(), self.log.read()[-500:]))

    def end(self):
        for p in (self.daemon, self.mock, self.bus):
            if p and p.poll() is None:
                p.terminate()
                p.wait(10)


phones = []
try:
    late = {n: Phone("sensor %d s late" % n) for n in (1, 10, 60)}
    later = Phone("the proxy itself comes after the daemon")
    never = Phone("never a light sensor", give_up=5)
    phones = [*late.values(), later, never]
    for n, p in late.items():
        p.proxy(n)
        time.sleep(0.3)
        p.start()
    later.start()
    never.proxy(-1)
    time.sleep(0.3)
    never.start()
    t0 = time.monotonic()
    time.sleep(3)
    later.proxy(1)
    later.wait(lambda: later.level() >= 40, 15, "follows the light once the proxy is there")
    print("ok - the proxy comes after the daemon: it waits, then follows the light")
    never.daemon.wait(10)
    assert never.daemon.returncode == 3 and never.level() == 20, (never.daemon.returncode, never.level())
    print("ok - a phone with no light sensor: the screen is left alone and the daemon gives up with exit 3")
    # the proxy restarts: gone for a while, then a new one that knows nothing of the claim
    later.mock.terminate()
    later.mock.wait(5)
    time.sleep(2)
    assert later.daemon.poll() is None, "ended when the proxy went"
    later.set(20)
    later.proxy(1)
    later.wait(lambda: later.level() >= 40, 20, "follows the light again after the proxy's restart")
    print("ok - a restarted proxy doesn't end it: the sensor is claimed again")
    for n, p in sorted(late.items()):
        p.wait(lambda: p.level() >= 40, max(1, t0 + n + 15 - time.monotonic()), "follows the light")
        print("ok - %s: auto-brightness starts when it comes" % p.name)
finally:
    for p in phones:
        p.end()
