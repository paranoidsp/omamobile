#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of the Alarms page: an alarm that is turned off or deleted while its snooze waits must not ring again, and one that
is set while another `mobile-os` tidies the timers (an alarm that just ended does) must keep its timer."""
import os, re
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# the stand-ins and helpers of alarms-list.py, without its checks
exec(open(HERE + "/test/alarms-list.py").read().split('\nr = do("list")\n')[0])


def snoozed(name):
    i = do("add", "06:00", "mon,tue", name)["id"]
    open(DIR + i + "-snz.alarm", "w").write("label=%s (snoozed)\nrepeat=once\ncalendar=%s\n" % (
        name, (dt.datetime.now() + dt.timedelta(minutes=5)).strftime("%Y-%m-%d %H:%M:%S")))
    cli("sync")
    assert i + "-snz" in timers()
    return i


bad = 0
for verb in "off", "rm":
    i = snoozed("Daily")
    do(verb, i)
    still = i + "-snz" in timers()
    bad += still
    print("%sok - %s: its waiting snooze goes too" % ("not " if still else "", verb))

# A second one set or turned on between the first one's look at the files and its look at the timers
FIRST = """
import glob, importlib.machinery, importlib.util, subprocess, sys
l = importlib.machinery.SourceFileLoader("mo", sys.argv[1]); m = importlib.util.module_from_spec(importlib.util.spec_from_loader("mo", l))
sys.dont_write_bytecode = True; l.exec_module(m)
real, other = glob.glob, []
def look(pattern, **k):
    if pattern.endswith("mobile-os-*-*.timer") and not other:
        other.append(subprocess.Popen(sys.argv[2:], stdout=subprocess.DEVNULL))
        try: other[0].wait(3)                    # with a lock it waits for us instead
        except subprocess.TimeoutExpired: pass
    return real(pattern, **k)
glob.glob = look
m.sync(quiet=True)
other[0].wait(20)
"""
i = do("add", "06:00", "mon,tue", "Again")["id"]
do("off", i)
for what, args, ident in (("added", ["alarm", "add", "05:30", "New", "--id", "new"], "new"), ("turned on", ["alarm", "on", i], i)):
    subprocess.run([sys.executable, "-c", FIRST, HERE + "/bin/mobile-os", T + "/bin/mobile-os", *args], env=ENV, timeout=60, check=True)
    lost = ident not in timers()
    bad += lost
    print("%sok - %s while another one tidies: it keeps its timer" % ("not " if lost else "", what))
sys.exit(1 if bad else 0)
