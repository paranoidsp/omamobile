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
m.inhibit_cmd = lambda *a, **k: []
m.run = lambda cmd, **k: subprocess.CompletedProcess(cmd, 1, "", "no notification service")
try:
    m.ring({}, "d", "Up")
except Endless:
    sys.exit("not ok - an hour later the alarm is still trying: a daily alarm stays silent the next day")
assert now[0] <= 330, now
print("ok - without a notification service the alarm ends after its 5 minutes")
