#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Settings > Alarms through its backend and the real `mobile-os alarm`, with a stand-in systemctl that remembers which timers
run. Nothing rings here."""
import datetime as dt, json, os, re, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
tmp = tempfile.TemporaryDirectory()
T = tmp.name
os.makedirs(T + "/bin"); os.makedirs(T + "/home"); os.makedirs(T + "/rt")
UNITS = T + "/home/.config/systemd/user/"
open(T + "/bin/systemctl", "w").write(f'''#!/usr/bin/python3
import datetime as dt, os, re, sys
units, runs = {UNITS!r}, {T + "/runs"!r}
on = set(open(runs).read().split()) if os.path.exists(runs) else set()
a = sys.argv[2:]
if os.path.exists({T + "/deaf"!r}): sys.exit(1)
if a[0] == "enable": on |= set(a[2:])
if a[0] == "disable": on -= set(a[2:])
open(runs, "w").write(" ".join(sorted(on)))
if a[0] == "show" and "Id" in a:
    for n in a[6:]:
        cal = re.search("OnCalendar=(.*)", open(units + n).read())[1] if n in on else ""
        t = dt.datetime.now().replace(microsecond=0) + dt.timedelta(hours=1) if cal and cal[:2] != "20" else dt.datetime.strptime(cal, "%Y-%m-%d %H:%M:%S") if cal else None
        print("Id=%s\\nNextElapseUSecRealtime=%s\\n" % (n, "@%d" % t.timestamp() if t else ""))
''')
open(T + "/bin/omamobile-alarm-ring", "w").write(f'#!/bin/sh\n[ "$1" = --how ] || exit 9\ncat {T}/way\n')
open(T + "/bin/mobile-os", "w").write(f'#!/bin/sh\nexec python3 "{HERE}/bin/mobile-os" "$@"\n')
open(T + "/way", "w").write("loud\n")
for f in os.listdir(T + "/bin"):
    os.chmod(T + "/bin/" + f, 0o755)
ENV = {"PATH": T + "/bin:/usr/bin:/bin", "HOME": T + "/home", "XDG_RUNTIME_DIR": T + "/rt", "MOBILE_OS_CONF": T + "/conf",
       "MOBILE_OS_STATE": T + "/state", "LC_ALL": "C.UTF-8"}
DIR = T + "/conf/alarms/"
n = 0


def ok(cond, what, got=""):
    global n
    n += 1
    print("%sok %d - %s" % ("" if cond else "not ", n, what))
    if not cond:
        print(got, file=sys.stderr)
        sys.exit(1)


def do(*args):
    p = subprocess.run(["bash", HERE + "/backends/alarms.sh", *args], env=ENV, capture_output=True, text=True, timeout=30)
    try:
        return json.loads(p.stdout)
    except ValueError:
        return {"no json": p.stdout + p.stderr}


def cli(*args):
    return subprocess.run([T + "/bin/mobile-os", *args], env=ENV, capture_output=True, text=True, timeout=30)


def one(r, i):
    return next((a for a in r.get("alarms", []) if a["id"] == i), None)


def timers():
    return set(re.findall(r"mobile-os-alarm-(\S+)\.timer", open(T + "/runs").read()))


r = do("list")
ok(r == {"alarms": [], "stay_off": False, "undo": False}, "no alarms: an empty list", r)
r = do("add", "07:30", "mon,wed", "Work")
work = r.get("id"); a = one(r, work)
ok(a and a["on"] and a["time"] == "07:30" and a["days"] == [0, 2] and a["label"] == "Work" and a["next"] > time.time() and work in timers(),
   "add: it is in the answer with its days and next time, and its timer runs", r)
r = do("off", work)
ok(one(r, work) and not one(r, work)["on"] and work not in timers() and not os.path.exists(UNITS + "mobile-os-alarm-%s.timer" % work),
   "off: it stays in the list, its timer is gone", r)
cli("sync"); cli("alarm", "add", "+3h", "Other")
ok(work not in timers() and not one(do("list"), work)["on"] and "next=off" in cli("alarm", "list").stdout,
   "off survives a restart (sync), and other alarms being set; the command's own list says off")
r = do("on", work)
ok(one(r, work)["on"] and one(r, work)["days"] == [0, 2] and work in timers(), "on: as it was", r)

r = do("edit", work, "", "", "Work, early")
ok((one(r, work)["label"], one(r, work)["time"], one(r, work)["days"]) == ("Work, early", "07:30", [0, 2]), "only the name changes", r)
do("off", work); r = do("edit", work, "", "", "Work")
ok(not one(r, work)["on"], "a new name leaves an alarm off that is off", r)
r = do("edit", work, "06:15", "", "Work")
ok(one(r, work)["on"] and one(r, work)["time"] == "06:15" and one(r, work)["days"] == [0, 2] and "Mon,Wed *-*-* 06:15:00" in open(UNITS + "mobile-os-alarm-%s.timer" % work).read(),
   "a new time turns it on and reaches its timer", r)
r = do("edit", work, "", "once", "Work")
a = one(r, work)
ok(a["days"] == [] and a["date"] and a["time"] == "06:15" and dt.datetime.now().timestamp() < a["next"] <= time.time() + 86400, "from days to once: the next 06:15", r)
day = (dt.date.today() + dt.timedelta(days=5)).isoformat()
cli("alarm", "add", day + " 06:30", "Flight", "--id", "flight", "--cmd", "echo hi")
r = do("edit", "flight", "06:45", "", "Flight")
ok(one(r, "flight")["date"] == day and one(r, "flight")["time"] == "06:45" and "cmd=echo hi" in open(DIR + "flight.alarm").read(),
   "a one-time alarm set for a day (by the assistant) keeps its day and its command", r)
r = do("edit", "flight", "", "mon,tue,wed,thu,fri,sat,sun", "Flight")
ok(one(r, "flight")["days"] == list(range(7)), "from once to every day", r)

names = ['-x', '--json', 'He said "go"; $(touch /tmp/x) `id`', "Zug nach Köln 🚆", "100 % \\", "a\nrepeat=once"]
got = [do("add", "05:00", "sun", x) for x in names]
ok([one(g, g.get("id"))["label"] for g in got] == names[:-1] + ["a repeat=once"], "any name is only a name", got)
u = open(UNITS + "mobile-os-alarm-%s.timer" % got[4]["id"]).read()
ok("100 %%" in u and not re.search(r"\\\n", u), "a % or a backslash doesn't break its timer", u)
r = do("add", "05:00", "sun", "")
ok(one(r, r.get("id"))["label"] == "Alarm", "without a name it is called Alarm", r)

r = do("rm", work)
ok(one(r, work) is None and r["undo"] and work not in timers(), "delete: gone, with its timer", r)
r = do("undo")
ok(one(r, work) and one(r, work)["time"] == "06:15" and work in timers() and not r["undo"] and "error" in do("undo"), "undo: back once, as it was", r)
do("rm", work); do("rm", "flight"); r = do("undo")
ok(r["id"] == "flight" and one(r, work) is None and not r["undo"], "undo is for the last one", r)

past = (dt.datetime.now() - dt.timedelta(hours=2)).strftime("%Y-%m-%d %H:%M:%S")
open(DIR + "old.alarm", "w").write("label=Old\nrepeat=once\ncalendar=%s\nenabled=no\n" % past)
r = do("on", "old")
ok(one(r, "old")["on"] and one(r, "old")["next"] > time.time() + 21 * 3600, "a one-time alarm turned on again after its time: the next day", r)
open(DIR + "old.alarm", "w").write("label=Old\nrepeat=once\ncalendar=%s\n" % past)
do("rm", "old"); r = do("undo")
ok(not one(r, "old")["on"] and "old" not in timers(), "brought back after its time: off, it doesn't ring at once", r)

open(DIR + "own.alarm", "w").write("label=First of the month\nrepeat=own\ncalendar=*-*-01 08:00\n")
cli("sync"); r = do("list")
ok(one(r, "own")["days"] is None and one(r, "own")["calendar"] == "*-*-01 08:00" and one(r, "own")["on"], "a schedule written by hand is shown as it is", r)
ok("error" in do("edit", "own", "07:00", "", "x") and "*-*-01 08:00" in open(DIR + "own.alarm").read(), "and is not changed by half")
for bad in (b"", b"\xff\xfe\x00"):
    open(DIR + "own.alarm", "wb").write(bad); cli("sync"); r = do("list")
    ok(one(r, "own") == {"id": "own", "damaged": True, "next": one(r, "own")["next"]} and one(r, "own")["next"] > time.time(), "damaged: listed, with the time it still rings", r)
    ok("damaged" in do("off", "own").get("error", ""), "damaged: only delete")
r = do("rm", "own"); ok(one(r, "own") is None and "own" not in timers(), "damaged: deleted", r)
r = do("undo"); ok(one(r, "own") and one(r, "own")["damaged"] and one(r, "own")["next"] == 0, "damaged and brought back: it says it won't ring", r)
do("rm", "own")

open(DIR + "work-snz.alarm", "w").write("label=Work (snoozed)\nrepeat=once\ncalendar=%s\n" % (dt.datetime.now() + dt.timedelta(minutes=5)).strftime("%Y-%m-%d %H:%M:%S"))
cli("sync"); ok(one(do("list"), "work-snz")["snooze"], "a snooze is marked"); r = do("off", "work-snz")
ok(one(r, "work-snz") is None and r["undo"], "a snooze turned off is gone", r)

i = do("add", "09:00", "sat", "Rings")["id"]
p = subprocess.Popen(["sleep", "30"])
json.dump({"pid": p.pid, "id": i, "until": time.time() + 12}, open(T + "/rt/omamobile-alarm.json", "w"))
ok(one(do("list"), i)["ringing"], "the one that rings now is marked"); do("off", "flight")
ok(not os.path.exists(T + "/rt/omamobile-alarm-answer.%d" % p.pid), "another one turned off leaves it ringing")
do("off", i); ok(open(T + "/rt/omamobile-alarm-answer.%d" % p.pid).read() == "dismiss", "turned off while it rings, it stops")
p.kill(); p.wait()

open(T + "/way", "w").write("off\n"); ok(do("list")["stay_off"], "it says when the sound mode keeps alarms off"); open(T + "/way", "w").write("loud\n")
open(T + "/deaf", "w").close(); r = do("list"); os.remove(T + "/deaf")
ok(r["alarms"] and all(a["next"] is None for a in r["alarms"]), "systemd doesn't answer: not known, instead of 'won't ring'", r)
for args in (["add", "25:00", "sun", "x"], ["add", "07:00", "someday", "x"], ["on", "nope"], ["rm", "../../x"], ["edit"], ["test", "a"], []):
    ok("error" in do(*args), "refused: %s" % (args or "nothing"), do(*args))
if os.getuid():
    os.chmod(DIR, 0o500); r = do("add", "07:00", "sun", "x"); os.chmod(DIR, 0o700)
    ok("could not be saved" in r.get("error", ""), "no right to write: it says so", r)
print("1..%d" % n)
