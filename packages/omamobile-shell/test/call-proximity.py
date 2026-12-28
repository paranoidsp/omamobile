#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Tests for bin/omamobile-call-proximity: which call states want the
guard, the proximity switch found by its capabilities in a fake /sys, the
blanking steps (panel off on near, back on far, a panel lit by hand left
alone) with the commands and the clock stubbed, the marker's lock, and the
whole tool in a child process stopped by SIGTERM or SIGHUP, or killed,
while the panel is off."""

import fcntl
import importlib.machinery
import importlib.util
import os
import select
import signal
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-call-proximity")
failures = 0


def check(name, condition, detail=""):
    global failures
    print("%s - call-proximity: %s%s" % ("ok" if condition else "not ok", name, "" if condition else "  # " + str(detail)))
    if not condition:
        failures += 1


loader = importlib.machinery.SourceFileLoader("call_proximity", TOOL)
spec = importlib.util.spec_from_loader("call_proximity", loader)
cp = importlib.util.module_from_spec(spec)
loader.exec_module(cp)


def state(*calls, route="earpiece", agent=True):
    return {"agent": agent, "route": route, "calls": [{"state": c} for c in calls]}


check("an active call on the earpiece wants it", cp.wanted(state("active")))
check("dialling and ringing out want it", cp.wanted(state("dialing")) and cp.wanted(state("ringing-out")))
check("a ringing incoming call doesn't", not cp.wanted(state("ringing-in")))
check("a held call alone doesn't", not cp.wanted(state("held")))
check("one active call among others does", cp.wanted(state("held", "active")))
check("the speaker doesn't", not cp.wanted(state("active", route="speaker")))
check("Bluetooth doesn't", not cp.wanted(state("active", route="bluetooth")))
check("no agent, no call", not cp.wanted(state("active", agent=False)))
check("no calls, nothing", not cp.wanted(state()))
check("the sensor is open from the first ring", cp.warm(state("ringing-in")) and cp.warm(state("active", route="speaker"))
      and not cp.warm(state()) and not cp.warm(state("active", agent=False)))

# The gate: near counts only after far, and not in the first moment.
now = [10.0]
g = cp.Gate(clock=lambda: now[0])
check("a reading right after the opening doesn't count", not g.feed(False) and not g.armed)
now[0] += 1
check("a sensor stuck at near never counts", not any(g.feed(True) for _ in range(50)))
check("far, then near counts", not g.feed(False) and g.feed(True))

with tempfile.TemporaryDirectory() as root:
    def device(n, sw):
        d = os.path.join(root, "class/input/input%d" % n)
        os.makedirs(d + "/capabilities")
        os.makedirs(d + "/event%d" % (n + 3))
        with open(d + "/capabilities/sw", "w") as f:
            f.write(sw + "\n")
    device(4, "0")            # a device without switches
    device(2, "10")           # bit 4 only: SW_MICROPHONE_INSERT
    device(9, "800")          # bit 11: SW_FRONT_PROXIMITY
    check("the proximity switch is found by its capability",
          cp.find_proximity_switch(root) == "/dev/input/event12", cp.find_proximity_switch(root))

ENABLE, DISABLE = cp.dpms("enable")[-1], cp.dpms("disable")[-1]
cp.OFF_FOR = 0

# A finger that is down when the touchscreen is taken: dropped off the button.
with tempfile.TemporaryFile() as screen:
    ids = [7, -1, 9]

    class Slots:
        @staticmethod
        def ioctl(fd, request, arg):
            if request == cp.EVIOCGABS(cp.ABS_MT_SLOT):
                return cp.struct.pack("6i", 0, 0, len(ids) - 1, 0, 0, 0)
            assert request == cp.EVIOCGMTSLOTS(4 * (len(ids) + 1)) and arg[:4] == cp.struct.pack("i", cp.ABS_MT_TRACKING_ID)
            return arg[:4] + cp.struct.pack("3i", *ids)

    real, cp.fcntl = cp.fcntl, Slots
    count = cp.drop_touches(screen.fileno())
    screen.seek(0)
    sent = [cp.EVENT.unpack(e)[2:] for e in iter(lambda: screen.read(cp.EVENT.size), b"")]
    cut = sent.index((0, 0, 0))
    first, second = sent[:cut], sent[cut + 1:]
    check("both fingers that are down are moved to the corner first", count == 2 and
          first == [(3, 0x2f, 0), (3, 0x35, 0), (3, 0x36, 0), (3, 0x2f, 2), (3, 0x35, 0), (3, 0x36, 0), (3, 0, 0), (3, 1, 0)], first)
    check("and lifted in a second step", second == [(3, 0x2f, 0), (3, 0x39, -1), (3, 0x2f, 2), (3, 0x39, -1), (1, 0x14a, 0), (0, 0, 0)], second)
    ids = [-1, -1, -1]
    size = os.fstat(screen.fileno()).st_size
    check("no finger down: nothing is sent", cp.drop_touches(screen.fileno()) == 0 and os.fstat(screen.fileno()).st_size == size)
    cp.fcntl = real


def lockable(path):
    """Whether a shared lock on the marker can be had now, as
    omamobile-keys dark-unlocked tries it: yes means no owner holds it."""
    fd = os.open(path, os.O_RDONLY)
    try:
        fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return True
    except BlockingIOError:
        return False
    finally:
        os.close(fd)


with tempfile.TemporaryDirectory() as run:
    os.environ["XDG_RUNTIME_DIR"] = run
    flag = os.path.join(run, "omamobile-call-proximity")
    check("no marker, nothing stale", not cp.clear_stale())
    with open(flag, "w") as f:
        f.write("4242\n")
    seen = []
    check("a marker no one holds is stale and removed, after the panel was lit",
          cp.clear_stale(lambda: seen.append(os.path.exists(flag))) and seen == [True] and not os.path.exists(flag))

with tempfile.TemporaryDirectory() as run:
    os.environ["XDG_RUNTIME_DIR"] = run
    cp.find_touchscreen = lambda sysfs="/sys": None     # nothing to grab here
    ran, now = [], [100.0]
    b = cp.Blank(run=lambda argv: ran.append(argv[-1]), clock=lambda: now[0])
    flag = os.path.join(run, "omamobile-call-proximity")

    b.follow(False, False)
    check("far on a lit screen does nothing", ran == [] and not b.on)
    b.follow(True, False)
    check("near turns the panel off and marks it", ran == ["off"] and b.on and os.path.exists(flag), ran)
    check("the marker names its owner", open(flag).read() == "%d\n" % os.getpid())
    check("and its owner holds the lock on it", not lockable(flag))
    check("a held marker is not stale", not cp.clear_stale() and os.path.exists(flag))
    now[0] += 0.3
    b.follow(True, False)
    check("a panel still reading lit just after does not count as lit by hand", b.on and ran == ["off"])
    b.follow(False, True)
    check("far turns it back on, and the lock hears it", ran == ["off", "on", "wake"] and not b.on, ran)
    check("the marker stays while the panel still reads dark", os.path.exists(flag) and not lockable(flag))
    now[0] += 0.6
    b.follow(False, True)
    check("not on again too soon", ran == ["off", "on", "wake"], ran)
    now[0] += 0.5
    b.follow(False, True)
    check("still dark after 1 s: on again", ran == ["off", "on", "wake", "on", ENABLE, "wake"], ran)
    now[0] += 0.6
    b.follow(False, False)
    check("seen lit: the marker goes", not os.path.exists(flag) and not b.lighting)
    now[0] += 5
    b.follow(False, True)
    check("dark later (the power key) is left alone", len(ran) == 6, ran)

    ran.clear()
    b.follow(True, False)
    b.follow(False, True)
    b.follow(True, True)
    check("near again while the panel comes on: off again", ran == ["off", "on", "wake", "off"] and b.on, ran)
    ran.clear()
    b.follow(False, True)
    for _ in range(100):
        now[0] += 1
        b.follow(False, True)
    check("a panel that never lights is tried 10 times more, then let go",
          ran.count("on") == 11 and ran.count(ENABLE) == 10 and not os.path.exists(flag), ran)
    check("the second of them switches it off and on", ran[5:10] == ["on", DISABLE, ENABLE, "wake", "on"] and ran.count(DISABLE) == 1, ran)

    ran.clear()
    b.follow(True, True)
    check("near on a panel already dark (the power key) leaves it", ran == [] and not b.on)

    ran.clear()
    b.follow(True, False)
    now[0] += 2
    b.follow(True, False)
    check("lit by hand while near: kept lit, mark gone", ran == ["off"] and not b.on and not os.path.exists(flag), ran)
    b.follow(True, False)
    check("and not turned off again while still near", ran == ["off"] and not b.on, ran)
    b.follow(False, False)
    now[0] += 5
    b.follow(False, False)
    b.follow(True, False)
    check("after far, near turns it off again", ran == ["off", "off"] and b.on, ran)
    b.stop()
    b._clear()

# A sensor service that stops answering, and one that restarted.
sick = object.__new__(cp.IioSource)
sick.near, sick.failing, now = True, None, [0.0]
sick.clock = lambda: now[0]


def silent(*_args):
    raise RuntimeError("timeout")


sick._get = silent
check("one missed answer keeps the state", sick.update() is True)
now[0] = 1.1
try:
    sick.update()
    check("no answer for 1 s: the sensor is gone", False)
except OSError:
    check("no answer for 1 s: the sensor is gone", True)

# Two lines that come at once: the last one counts.
r, w = os.pipe()
watcher = object.__new__(cp.Watcher)
watcher.rest = b""
watcher.fileno = lambda: r
os.write(w, b'{"agent": true, "calls": [{"state": "active"}]}\n{"agent": true, "calls": []}\n{"agent"')
check("the call's start and end in one read: the end counts", watcher.read() == {"agent": True, "calls": []})
os.write(w, b': false}\n')
check("a line in two pieces is put together", watcher.read() == {"agent": False})
os.close(w)
try:
    watcher.read()
    check("the watcher's end is told", False)
except EOFError:
    check("the watcher's end is told", True)
os.close(r)

# A stop that lands during an iio-sensor-proxy call goes through its
# `except Exception`, so the tool still leaves as at a call's end
check("Stop is not an Exception", not issubclass(cp.Stop, Exception))
iio = object.__new__(cp.IioSource)
iio.near = True


def stopped(*_args):
    raise cp.Stop("SIGTERM")


iio._get = stopped
iio._call = stopped
for name, fn in (("update", iio.update), ("close", iio.close)):
    try:
        fn()
        check("a stop during the proxy's %s goes through" % name, False)
    except cp.Stop:
        check("a stop during the proxy's %s goes through" % name, True)

with tempfile.TemporaryDirectory() as d:
    check("off without the device's opt-in file", not cp.enabled(os.path.join(d, "call-proximity")))
    open(os.path.join(d, "call-proximity"), "w").close()
    check("on with it", cp.enabled(os.path.join(d, "call-proximity")))
check("the unit runs only with the opt-in file",
      "ConditionPathExists=/usr/share/omamobile/call-proximity\n" in
      open(os.path.join(os.path.dirname(TOOL), "..", "systemd/user/omamobile-call-proximity.service")).read())

# iio-sensor-proxy's proximity on a private bus: none, claimed, restarted.
FAKE = r"""
import sys
from gi.repository import Gio, GLib
log, has = sys.argv[1], sys.argv[2] == "yes"
xml = ("<node><interface name='net.hadess.SensorProxy'><method name='ClaimProximity'/><method name='ReleaseProximity'/>"
       "<property name='HasProximity' type='b' access='read'/><property name='ProximityNear' type='b' access='read'/>"
       "</interface></node>")
def call(bus, sender, path, iface, method, args, inv):
    open(log, "a").write(method + "\n")
    inv.return_value(None)
    if method == "ClaimProximity":
        # as iio-sensor-proxy does: a signal to the program that claimed, only
        def told():
            bus.emit_signal(sender, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                            GLib.Variant("(sa{sv}as)", (iface, {"ProximityNear": GLib.Variant("b", True)}, [])))
            return False
        GLib.timeout_add(700, told)
def get(bus, sender, path, iface, prop):
    return GLib.Variant("b", has)
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.register_object("/net/hadess/SensorProxy", Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0], call, get, None)
Gio.bus_own_name_on_connection(bus, "net.hadess.SensorProxy", 0, lambda *a: print("up", flush=True), None)
GLib.MainLoop().run()
"""
if cp.Gio is None:
    print("ok - call-proximity: the sensor service on a private bus # SKIP no python-gobject")
else:
    with tempfile.TemporaryDirectory() as d:
        bus = cp.Gio.TestDBus.new(cp.Gio.TestDBusFlags.NONE)
        bus.up()
        os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = bus.get_bus_address()
        said = os.path.join(d, "said")

        def fake(has):
            p = subprocess.Popen([sys.executable, "-B", "-c", FAKE, said, has], stdout=subprocess.PIPE, text=True)
            p.stdout.readline()
            return p

        cp.find_proximity_switch = lambda sysfs="/sys": None
        check("no sensor service: no source", cp.open_source() is None)
        p = fake("no")
        check("a service without a proximity sensor: no source, nothing claimed", cp.open_source() is None and not os.path.exists(said))
        p.kill(); p.wait()
        p = fake("yes")
        src = cp.open_source()
        check("the sensor is claimed and read", src is not None and src.update() is True and open(said).read() == "ClaimProximity\n")
        check("nothing to read while the sensor says nothing", not select.select([src], [], [], 0.2)[0])
        check("the sensor's own signal wakes the loop", bool(select.select([src], [], [], 3)[0]))
        src.update()
        check("and is used up by the reading", not select.select([src], [], [], 0.2)[0])
        p.kill(); p.wait()
        check("the service going away wakes the loop", bool(select.select([src], [], [], 3)[0]))
        p = fake("yes")
        src.update()
        time.sleep(cp.SENSOR_GONE + 0.1)
        try:
            src.update()
            check("a restarted service lost the claim: the sensor is gone", False)
        except OSError:
            check("a restarted service lost the claim: the sensor is gone", True)
        src.close()
        src = cp.open_source()
        src.close()
        check("and it is claimed again and released", open(said).read() == "ClaimProximity\n" * 2 + "ReleaseProximity\n", open(said).read())
        p.kill(); p.wait()
        bus.down()

# The whole tool in a child process: a call on the earpiece and the proximity
# near, so it turns the panel off and grabs the touchscreen (a FIFO here, the
# grab ioctl recorded); then a signal or a kill. Stand-ins on PATH record the
# panel commands and omamobile-keys.
CHILD = r"""
import importlib.machinery, importlib.util, os, sys, fcntl as real_fcntl
tool, d = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader("call_proximity", tool)
spec = importlib.util.spec_from_loader("call_proximity", loader)
cp = importlib.util.module_from_spec(spec)
loader.exec_module(cp)
def log(line):
    with open(d + "/log", "a") as f:
        f.write(line + "\n")
class Fcntl:
    LOCK_EX, LOCK_SH, LOCK_NB = real_fcntl.LOCK_EX, real_fcntl.LOCK_SH, real_fcntl.LOCK_NB
    flock = staticmethod(real_fcntl.flock)
    @staticmethod
    def ioctl(fd, req, arg):
        if req == cp.EVIOCGRAB:
            log("grab %d" % arg)
        else:
            raise OSError("not a touchscreen")
cp.fcntl = Fcntl
release = cp.Blank._release_touch
def logged_release(self):
    if self.touch is not None:
        log("release")
    release(self)
cp.Blank._release_touch = logged_release
class Near:
    # far, then near; what the file "sensor" says once it exists
    n = 0
    def fileno(self): return None
    def update(self):
        self.n += 1
        try:
            word = open(d + "/sensor").read().strip()
        except FileNotFoundError:
            word = ""
        if word == "gone":
            raise OSError("gone")
        return word != "far" and self.n > 5
    def close(self): pass
cp.FRESH = 0.0
cp.open_source = lambda: Near()
cp.find_touchscreen = lambda sysfs="/sys": d + "/touch"
cp.screen_dark = lambda sysfs="/sys": open(d + "/panel").read().strip() == "off"
keep = os.open(d + "/touch", os.O_RDWR)   # a writer, so the FIFO never reads as ended
cp.light_after_kill() if sys.argv[3:] == ["--after-stop"] else cp.main()
"""


def child_env(d, call):
    bin_ = os.path.join(d, "bin")
    os.makedirs(bin_, exist_ok=True)
    stubs = {
        "omamobile-call-watch": "echo '%s'\necho $$ >'%s/watcher'\nexec sleep 600\n" % (call, d),
        "omarchy-brightness-display": 'echo "panel $1" >>"%s/log"; echo "$1" >"%s/panel"\n' % (d, d),
        "omarchy-shell": 'echo "$*" >>"%s/log"\n' % d,
        "omamobile-keys": 'echo "omamobile-keys $*" >>"%s/log"\n' % d,
    }
    for name, body in stubs.items():
        path = os.path.join(bin_, name)
        with open(path, "w") as f:
            f.write("#!/bin/bash\n" + body)
        os.chmod(path, 0o755)
    with open(os.path.join(d, "enable"), "w"):
        pass
    with open(os.path.join(d, "child.py"), "w") as f:
        f.write(CHILD)
    env = dict(os.environ, PATH=bin_ + os.pathsep + os.environ["PATH"], XDG_RUNTIME_DIR=os.path.join(d, "run"),
               OMAMOBILE_CALL_PROXIMITY_ENABLE=os.path.join(d, "enable"))
    return env


IN_CALL = '{"agent": true, "route": "earpiece", "calls": [{"state": "active"}]}'
NO_CALL = '{"agent": true, "route": "earpiece", "calls": []}'


def start_child(d, call, *args):
    env = child_env(d, call)
    return subprocess.Popen([sys.executable, "-B", os.path.join(d, "child.py"), TOOL, d, *args], env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def logged(d):
    try:
        return open(os.path.join(d, "log")).read().split("\n")[:-1]
    except FileNotFoundError:
        return []


def wait_for(cond, timeout=10):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if cond():
            return True
        time.sleep(0.05)
    return False


def blanked_child(d):
    os.makedirs(os.path.join(d, "run"))
    os.mkfifo(os.path.join(d, "touch"))
    with open(os.path.join(d, "panel"), "w") as f:
        f.write("on\n")
    p = start_child(d, IN_CALL)
    ok = wait_for(lambda: logged(d) == ["grab 1", "panel off"])
    return p, ok


for sig in (signal.SIGTERM, signal.SIGHUP):
    with tempfile.TemporaryDirectory() as d:
        flag = os.path.join(d, "run", "omamobile-call-proximity")
        p, ok = blanked_child(d)
        name = signal.Signals(sig).name
        check("%s: the child blanks the panel, grabs and holds the marker" % name,
              ok and os.path.exists(flag) and not lockable(flag), logged(d))
        p.send_signal(sig)
        try:
            out = p.communicate(timeout=10)[0]
        except subprocess.TimeoutExpired:
            p.kill()
            out = p.communicate()[0]
        check("%s while blanked: a clean exit" % name, p.returncode == 0, (p.returncode, out))
        check("%s while blanked: the panel on and the grab released" % name,
              logged(d) == ["grab 1", "panel off", "panel on", "release", "lock wake"], logged(d))
        check("%s while blanked: the marker removed" % name, not os.path.exists(flag))

with tempfile.TemporaryDirectory() as d:
    flag = os.path.join(d, "run", "omamobile-call-proximity")
    p, ok = blanked_child(d)
    check("SIGKILL: the child blanks the panel and holds the marker", ok and not lockable(flag), logged(d))
    p.kill()
    p.communicate()
    check("SIGKILL: the marker stays, but its lock died with its owner",
          os.path.exists(flag) and lockable(flag))
    os.unlink(os.path.join(d, "log"))
    # What the unit runs next (ExecStopPost).
    p = start_child(d, NO_CALL, "--after-stop")
    p.communicate(timeout=10)
    check("SIGKILL: --after-stop lights the panel and removes the marker",
          logged(d) == ["panel on", "lock wake"] and not os.path.exists(flag), logged(d))
    p = start_child(d, NO_CALL, "--after-stop")
    p.communicate(timeout=10)
    check("after a normal stop it does nothing", logged(d) == ["panel on", "lock wake"], logged(d))

# The ways a call or its sensor ends while the phone is at the ear.
def sensor(d, word):
    with open(os.path.join(d, "sensor"), "w") as f:
        f.write(word)


for name, act in (("the phone leaves the ear", lambda d: sensor(d, "far")),
                  ("the sensor is gone", lambda d: sensor(d, "gone")),
                  ("the call watcher dies", lambda d: os.kill(int(open(os.path.join(d, "watcher")).read()), signal.SIGKILL))):
    with tempfile.TemporaryDirectory() as d:
        flag = os.path.join(d, "run", "omamobile-call-proximity")
        p, ok = blanked_child(d)
        began = time.monotonic()
        act(d)
        lit = wait_for(lambda: "panel on" in logged(d))
        took = time.monotonic() - began
        check("%s: the panel is on within 2 s" % name, ok and lit and took < 2, (ok, took, logged(d)))
        check("%s: and the marker goes" % name, wait_for(lambda: not os.path.exists(flag), 3))
        p.terminate()
        p.communicate(timeout=10)

with tempfile.TemporaryDirectory() as d:
    os.makedirs(os.path.join(d, "run"))
    os.mkfifo(os.path.join(d, "touch"))
    flag = os.path.join(d, "run", "omamobile-call-proximity")
    with open(flag, "w") as f:
        f.write("4242\n")
    with open(os.path.join(d, "panel"), "w") as f:
        f.write("on\n")
    p = start_child(d, NO_CALL)
    check("the next start removes a stale marker too",
          wait_for(lambda: not os.path.exists(flag)))
    p.terminate()
    p.communicate(timeout=10)
    check("and lights the panel, locking nothing", logged(d) == ["panel on", "lock wake"], logged(d))

# Without a call nothing wakes the tool: before one, and again after it.
def switches(pid):
    """How often the main thread has woken from a sleep."""
    with open("/proc/%d/task/%d/status" % (pid, pid)) as f:
        return int(f.read().split("\nvoluntary_ctxt_switches:")[1].split()[0])


def quiet(p):
    time.sleep(1.5)                  # whatever was going on has ended
    before = switches(p.pid)
    time.sleep(3)
    return switches(p.pid) - before


with tempfile.TemporaryDirectory() as d:
    os.makedirs(os.path.join(d, "run"))
    os.mkfifo(os.path.join(d, "touch"))
    with open(os.path.join(d, "panel"), "w") as f:
        f.write("on\n")
    env = child_env(d, NO_CALL)
    with open(os.path.join(d, "bin", "omamobile-call-watch"), "w") as f:
        f.write("#!/bin/bash\n"
                "echo '%s'\n" % NO_CALL +
                "until [ -e '%s/ring' ]; do sleep 0.1; done; echo '%s'\n" % (d, IN_CALL) +
                "until [ -e '%s/end' ]; do sleep 0.1; done; echo '%s'\n" % (d, NO_CALL) +
                "exec sleep 600\n")
    p = subprocess.Popen([sys.executable, "-B", os.path.join(d, "child.py"), TOOL, d], env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    n = quiet(p)
    check("no call: not one wake-up in 3 s", n == 0 and logged(d) == [], (n, logged(d)))
    open(os.path.join(d, "ring"), "w").close()
    check("a call starts: the panel goes off at the ear", wait_for(lambda: logged(d) == ["grab 1", "panel off"]), logged(d))
    open(os.path.join(d, "end"), "w").close()
    check("the call ends: the panel is on again", wait_for(lambda: "panel on" in logged(d)), logged(d))
    check("and the marker goes", wait_for(lambda: not os.path.exists(os.path.join(d, "run", "omamobile-call-proximity"))))
    n = quiet(p)
    check("after the call: not one wake-up in 3 s", n == 0, n)
    p.terminate()
    p.communicate(timeout=10)

sys.exit(1 if failures else 0)
