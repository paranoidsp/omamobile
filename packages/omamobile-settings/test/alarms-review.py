#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of the Alarms page: an alarm that is turned off or deleted while its snooze waits must not ring again."""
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
sys.exit(1 if bad else 0)
