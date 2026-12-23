#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""An alarm while nothing can show a notification (the greeter, a dead shell): it rings its 5 minutes and then ends.
If it never ends, its service stays running, and the timer of a daily alarm starts nothing the next day."""
import importlib.machinery, importlib.util, os, subprocess, sys, types
sys.dont_write_bytecode = True
here = os.path.dirname(os.path.abspath(__file__))
l = importlib.machinery.SourceFileLoader("mos", os.path.join(here, "../bin/mobile-os"))
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("mos", l)); l.exec_module(m)
now = [0.0]


class Endless(Exception):
    pass


def sleep(s):
    now[0] += s
    if now[0] > 3600:
        raise Endless


m.time = types.SimpleNamespace(monotonic=lambda: now[0], sleep=sleep, time=lambda: now[0])
child = types.SimpleNamespace(terminate=lambda: None, wait=lambda *a: 0)
m.subprocess = types.SimpleNamespace(Popen=lambda *a, **k: child, PIPE=-1, DEVNULL=-3, TimeoutExpired=subprocess.TimeoutExpired)
m.notify = lambda *a: None
m.inhibit_cmd = lambda *a, **k: []
# the notification service is missing; or it is there and puts every notification away at once
for rc, what in ((1, "without a notification service"), (0, "when the shell shows nothing")):
    now[0] = 0.0
    m.run = lambda cmd, **k: subprocess.CompletedProcess(cmd, rc, "", "")
    child.communicate = lambda *a, **k: ("", None)
    try:
        m.ring({}, "d", "Up")
    except Endless:
        sys.exit(f"not ok - {what}, an hour later the alarm is still trying: a daily alarm stays silent the next day")
    assert 295 <= now[0] <= 330, now
    print(f"ok - {what} the alarm rings its 5 minutes and ends")


# it is shown and nobody touches it: the 5 minutes end it, and notify-send with it
def communicate(timeout=None):
    if killed: return "", None
    now[0] += timeout
    if now[0] > 3600: raise Endless
    raise subprocess.TimeoutExpired("notify-send", timeout)


now[0], killed = 0.0, []
child.communicate, child.kill, child.send_signal = communicate, lambda: sys.exit("not ok - killed: its card stays, with dead buttons"), killed.append
missed = []
m.notify = lambda summary, *a: missed.append(summary)
try:
    m.ring({}, "d", "Up")
except Endless:
    sys.exit("not ok - nobody answers, and it never ends")
assert killed == [2] and missed == ["Missed alarm: Up"] and 295 <= now[0] <= 330, now
print("ok - when nobody answers the alarm rings its 5 minutes, takes its notification down and leaves \"Missed alarm\"")
