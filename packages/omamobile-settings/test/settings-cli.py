#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline tests for bin/omamobile-set: fake backends, a scratch user repo, no hardware, no network."""
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
CLI = os.path.join(HERE, "..", "bin", "omamobile-set")
fails = 0
n = 0


def ok(cond, name, detail=""):
    global fails, n
    n += 1
    if cond:
        print(f"ok {n} - {name}")
    else:
        fails += 1
        print(f"not ok {n} - {name} {detail}")


tmp = tempfile.mkdtemp(prefix="omamobile-set-test.")
home = os.path.join(tmp, "home")
repo = os.path.join(tmp, "repo")
state = os.path.join(tmp, "state")
schema = os.path.join(tmp, "schema")
fakebin = os.path.join(tmp, "bin")
fake = os.path.join(tmp, "fake")
for d in (home, schema, fakebin, fake):
    os.makedirs(d)

# A fake backend: stores its value in a file; refuses 13; with $FAKE_DIR/drift it reads back something else.
with open(os.path.join(fakebin, "fake-backend"), "w") as f:
    f.write("""#!/bin/sh
store="$FAKE_DIR/$2"
case $1 in
get) if [ -f "$store" ]; then printf '{"available":true,"v":%s}\\n' "$(cat "$store")"; else printf '{"available":true,"v":0}\\n'; fi ;;
set) [ "$3" = 13 ] && { printf '{"error":"thirteen is unlucky"}\\n'; exit 2; }
     if [ -f "$FAKE_DIR/drift" ]; then echo 99 > "$store"; else echo "$3" > "$store"; fi
     printf '{"available":true}\\n' ;;
esac
""")
with open(os.path.join(fakebin, "omarchy"), "w") as f:
    f.write('#!/bin/sh\necho "$*" >> "$FAKE_DIR/hooks"\n')
for x in ("fake-backend", "omarchy"):
    os.chmod(os.path.join(fakebin, x), 0o755)

with open(os.path.join(schema, "10-test.toml"), "w") as f:
    f.write("""
[haptics.keypress.strength]
title = "Tap"
type = "int"
min = 0
max = 100
step = 5
default = 40
per_device = true

["audio.volume"]
type = "int"
min = 0
max = 100
default = 50
set = ["fake-backend", "set", "vol", "{value}"]
get = ["fake-backend", "get", "vol"]
get_path = "v"

["audio.bass"]
type = "int"
min = 0
max = 100
default = 0
set = ["fake-backend", "set", "bass", "{value}"]
get = ["fake-backend", "get", "bass"]
get_path = "v"

["look.anim"]
type = "bool"
default = true
toggle = "no-anim"
toggle_inverted = true

["display.scale"]
type = "float"
min = 1.0
max = 4.0
default = 2.0
set = ["fake-backend", "set", "scale", "{value}"]
get = ["fake-backend", "get", "scale"]
get_path = "v"
risk = "lockout"

["display.zoom"]
type = "float"
min = 1.0
max = 4.0
set = ["fake-backend", "set", "zoom", "{value}"]
get = ["fake-backend", "get", "zoom"]
get_path = "v"
risk = "lockout"

["power.awake"]
type = "bool"
default = false
set = ["fake-backend", "set", "awake", "{value}"]
map = { on = "1", off = "0" }

["net.hotspot_password"]
type = "string"
secret = true

["look.theme"]
type = "enum"
choices = ["dark", "light"]
default = "dark"

["bad entry"]
type = "int"
""")

ENV = dict(os.environ, HOME=home, OMAMOBILE_SETTINGS_REPO=repo, OMAMOBILE_SETTINGS_STATE=state,
           OMAMOBILE_SETTINGS_SCHEMA_DIRS=schema, OMAMOBILE_USER_PHONE="op7", OMAMOBILE_SETTINGS_TEST="1",
           OMAMOBILE_PROFILE="", PATH=fakebin + ":" + os.environ["PATH"], FAKE_DIR=fake,
           OMAMOBILE_SETTINGS_CONFIRM_S="1", OMAMOBILE_SETTINGS_TRUST_DIRS=schema, GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
for k in ("SSH_CONNECTION", "MOBILE_OS_AGENT", "CLAUDECODE", "XDG_STATE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME",
          "OMAMOBILE_PROFILE_FILE", "OMAMOBILE_ACTOR"):
    ENV.pop(k, None)


def cli(*a, env=None, check=None):
    r = subprocess.run([sys.executable, CLI, *a], capture_output=True, text=True, env=dict(ENV, **(env or {})))
    if check is not None and r.returncode != check:
        print(f"# {' '.join(a)} -> rc {r.returncode}\n# out: {r.stdout}\n# err: {r.stderr}")
    return r


def gitr(*a):
    return subprocess.run(["git", "-C", repo, *a], capture_output=True, text=True,
                          env=dict(ENV, GIT_AUTHOR_NAME="host", GIT_AUTHOR_EMAIL="h@x", GIT_COMMITTER_NAME="host",
                                   GIT_COMMITTER_EMAIL="h@x"))


def git(*a):
    return gitr(*a).stdout


def tip():
    return git("rev-parse", "phone/op7").strip()


def val(i, **kw):
    return json.loads(cli("get", i, "--json", **kw).stdout)["value"]


def stored(name):
    p = os.path.join(fake, name)
    return open(p).read().strip() if os.path.exists(p) else None


# --- a mirror like the host's apply-config leaves: main checked out with dotfiles
subprocess.run(["git", "init", "-q", "-b", "main", repo], check=True)
os.makedirs(os.path.join(repo, "common"))
open(os.path.join(repo, "common", ".bashrc"), "w").write("# rc\n")
git("add", "-A")
git("commit", "-qm", "host: initial")
main0 = git("rev-parse", "main").strip()

# --- schema
r = cli("list", "--json")
ids = {s["id"] for s in json.loads(r.stdout)["settings"]}
ok("haptics.keypress.strength" in ids and "bad entry" not in ids, "schema loads; a malformed entry is dropped")
ok("schema entry dropped" in r.stderr, "the dropped entry is reported")
ok(val("haptics.keypress.strength") == 40, "default comes from the schema")

# --- validation
ok(cli("set", "haptics.keypress.strength", "101").returncode == 2, "out of range refused")
ok(cli("set", "battery.charge_limit", "62").returncode == 2, "off-step refused")
ok(next(r for r in json.loads(cli("list", "--json", check=0).stdout)["settings"] if r["id"] == "haptics.keypress.strength")["step"] == 1,
   "a percentage slider goes by ones: the schema's 5 was what made it jump")
ok(cli("set", "haptics.keypress.strength", "abc").returncode == 2, "not an int refused")
ok(cli("set", "look.theme", "pink").returncode == 2, "enum outside its choices refused")
ok(cli("set", "no.such", "1").returncode == 2, "unknown id refused")
ok(cli("set", "net.hotspot_password", "hunter22").returncode == 2, "secret settings are never journaled")
ok(cli("set", "look.theme", "dark", "--actor", "bad actor").returncode == 2, "actor with spaces refused")
ok(gitr("rev-parse", "-q", "--verify", "refs/heads/phone/op7").returncode != 0, "no commit after refusals")

# --- a journal-only set
cli("set", "haptics.keypress.strength", "65", "--actor", "ui", "--reason", "too weak", check=0)
ok(val("haptics.keypress.strength") == 65, "set then get")
body = git("log", "-1", "--format=%B", "phone/op7")
ok("Change: phone haptics.keypress.strength (default) -> 65" in body and "Actor: ui" in body and
   "Reason: too weak" in body, "commit carries Change/Actor/Reason trailers", body)
ok("omamobile-set (ui)" in git("log", "-1", "--format=%an", "phone/op7"), "author names the actor")
ok(git("rev-parse", "main").strip() == main0 and git("status", "--porcelain") == "",
   "main and the mirror's working tree are untouched")
ok(gitr("merge-base", "--is-ancestor", "main", "phone/op7").returncode == 0, "phone/op7 starts from main")
ok("65" in git("show", "phone/op7:settings/phones/op7.toml"), "value stored in settings/phones/op7.toml")
ok('"changed": false' in cli("set", "haptics.keypress.strength", "65").stdout, "same value again: no commit")

# --- command backend with read-back
cli("set", "audio.volume", "70", check=0)
ok(stored("vol") == "70" and val("audio.volume") == 70, "command backend applied and journaled")
ok("hook setting-set audio.volume 70 cli" in open(os.path.join(fake, "hooks")).read(), "omarchy hook setting-set ran")
head = tip()
r = cli("set", "audio.volume", "13")
ok(r.returncode == 1 and "unlucky" in r.stderr and tip() == head, "backend refusal: error, nothing committed", r.stderr)
open(os.path.join(fake, "drift"), "w").close()
r = cli("set", "audio.volume", "80")
os.unlink(os.path.join(fake, "drift"))
ok(r.returncode == 1 and "reads back" in r.stderr and tip() == head, "read-back mismatch: error, nothing committed")
cli("set", "audio.volume", "70", check=0)

cli("set", "power.awake", "on", check=0)
ok(stored("awake") == "1", "map turns a value into the backend's own argument")

# --- toggle backend (inverted: animations on = no flag file)
flag = os.path.join(home, ".local/state/omarchy/toggles/no-anim")
cli("set", "look.anim", "off", check=0)
ok(os.path.exists(flag), "toggle off writes Omarchy's flag file")
cli("set", "look.anim", "on", check=0)
ok(not os.path.exists(flag), "toggle on removes it")

# --- history / undo / revert
h = json.loads(cli("history", "--json").stdout)
ok(len(h) >= 4 and h[0]["changes"][0]["id"] == "look.anim", "history newest first", str(h[:1]))
ok(len(json.loads(cli("history", "audio.volume", "--json").stdout)) == 1, "history of one setting")
cli("set", "audio.volume", "90", check=0)
cli("set", "audio.bass", "20", check=0)
cli("undo", "audio.volume", check=0)
ok(val("audio.volume") == 70 and stored("vol") == "70" and val("audio.bass") == 20,
   "undo ID restores that setting only, through the backend")
ok("Reverts: " in git("log", "-1", "--format=%B", "phone/op7"), "undo is a forward commit with Reverts:")
cli("undo", check=0)
ok(val("audio.volume") == 90, "undo with no id undoes the last change (undoing an undo redoes)")
cli("revert", h[-1]["commit"], check=0)
ok(val("haptics.keypress.strength") == 40, "revert COMMIT takes one old change back to the default")

# --- rollback to a commit and to a time
mark = tip()
time.sleep(1.2)
cli("set", "audio.volume", "10", check=0)
cli("set", "audio.bass", "60", check=0)
r = cli("rollback", "--to", mark, check=0)
ok(val("audio.volume") == 90 and val("audio.bass") == 20 and stored("vol") == "90" and stored("bass") == "20",
   "rollback --to COMMIT restores every value and applies it", r.stdout + r.stderr)
ok(json.loads(cli("diff", "--to", mark, "--json").stdout) == [], "diff against the rollback point is empty")
ok(gitr("merge-base", "--is-ancestor", mark, "phone/op7").returncode == 0, "rollback only adds commits")
time.sleep(1.2)
t = time.strftime("%Y-%m-%d %H:%M:%S")
time.sleep(1.2)
cli("set", "audio.volume", "30", check=0)
r = cli("rollback", "--to", t, check=0)
ok(val("audio.volume") == 90, "rollback --to TIME", r.stderr)
ok(cli("rollback", "--to", "1990-01-01").returncode == 2, "rollback before any history refused")

# --- GitOps: the host commits common + a profile to main; the phone takes main and reapplies
os.makedirs(os.path.join(repo, "settings/profiles"), exist_ok=True)
open(os.path.join(repo, "settings/common.toml"), "w").write('"look.theme" = "light"\n"audio.bass" = 5\n')
open(os.path.join(repo, "settings/profiles/carry.toml"), "w").write('"look.theme" = "dark"\n"audio.bass" = 40\n')
open(os.path.join(repo, "settings/profiles/carry.locks"), "w").write("audio.bass\n")
git("add", "-A")
git("commit", "-qm", "host: common + carry profile")
main1 = git("rev-parse", "main").strip()
r = cli("reapply", "--actor", "fleet", check=0)
ok(val("look.theme") == "light", "host's main is merged in; the common layer applies", r.stderr)
ok(val("audio.bass") == 20, "the phone layer still wins over common")
ok(git("status", "--porcelain") == "" and git("rev-parse", "HEAD").strip() == main1, "merge left the checkout alone")
ok(json.load(open(os.path.join(state, "applied.json")))["main"] == main1, "applied.json records the main commit")
ok(f'main = "{main1}"' in git("show", "phone/op7:settings/phones/op7.applied"), "the journal records it too")
P = {"OMAMOBILE_PROFILE": "carry"}
r = cli("reapply", "--actor", "profile", env=P, check=0)
ok(val("look.theme", env=P) == "dark" and val("audio.bass", env=P) == 40 and stored("bass") == "40",
   "profile switch: profile beats common; a locked id beats the phone layer and is applied", r.stdout)
ok("Profile: carry" in git("log", "-1", "--format=%B", "phone/op7"), "reapply records the active profile")
ok(cli("set", "audio.bass", "30", env=P).returncode == 4, "a locked id refuses a phone-layer change")
cli("set", "audio.bass", "35", "--scope", "profile", env=P, check=0)
ok('"audio.bass" = 35' in git("show", "phone/op7:settings/profiles/carry.toml"), "--scope profile writes the profile")
ok(cli("set", "haptics.keypress.strength", "50", "--scope", "common").returncode == 2,
   "a per-device setting refuses --scope common")
cli("set", "look.theme", "light", env=P, check=0)
ok('"look.theme" = "light"' in git("show", "phone/op7:settings/profiles/carry.toml") and
   "look.theme" not in (git("show", "phone/op7:settings/phones/op7.toml")),
   "no --scope: written to the topmost layer that already holds the key")
before_common = tip()
cli("set", "audio.volume", "60", "--scope", "common", env=P, check=0)
ok('"audio.volume" = 60' in git("show", "phone/op7:settings/common.toml") and val("audio.volume", env=P) == 90,
   "--scope common writes common; the phone layer still wins")
cli("set", "audio.bass", "45", "--scope", "profile", env=P, check=0)
cli("rollback", "--to", before_common, "--scope", "common", env=P, check=0)
ok('"audio.volume"' not in git("show", "phone/op7:settings/common.toml") and val("audio.bass", env=P) == 45,
   "rollback --scope common undoes common only; the profile change stays")

# --- confirm or revert
# The question's timeout follows the machine: 1 s where a call takes a moment, longer where it takes seconds, or the
# answer comes too late and three checks fail that have nothing wrong (the build machine under load, 2026-12-23).
_t = time.monotonic()
cli("pending")
wait_s = max(1, round(6 * (time.monotonic() - _t)))
ENV["OMAMOBILE_SETTINGS_CONFIRM_S"] = str(wait_s)


def gone(done):                                    # the timeout, and time for the process that ends it
    for _ in range(4 * (wait_s + 20)):
        if done():
            return
        time.sleep(.25)


cli("set", "display.scale", "2.0", "--no-confirm", check=0)
head = tip()
r = cli("set", "display.scale", "3.0", check=0)
ok('"pending": true' in r.stdout and stored("scale") == "3.0", "risky change applied live and pending", r.stdout)
ok(tip() == head and "display.scale" in cli("pending").stdout, "pending change not committed yet")
gone(lambda: stored("scale") == "2.0" and not os.listdir(os.path.join(state, "pending")))
ok(stored("scale") == "2.0" and not os.listdir(os.path.join(state, "pending")),
   "unconfirmed change reverted itself after the timeout")
ok(tip() == head, "a reverted change leaves no commit")
cli("set", "display.scale", "2.5", check=0)
cli("confirm", "display.scale", check=0)
ok(stored("scale") == "2.5" and "Confirmed: yes" in git("log", "-1", "--format=%B", "phone/op7"),
   "confirm keeps it and commits it")
time.sleep(wait_s + .5)
ok(stored("scale") == "2.5", "a confirmed change is not reverted later")

# a risky setting the journal has never held (no default): an unconfirmed change goes back to the live value
# from before it, not to "nothing" (OP7 #46: the scale stayed at 2.5 and the banner said "back to 0")
open(os.path.join(fake, "zoom"), "w").write("2.25\n")
r = cli("set", "display.zoom", "2.5", check=0)
ok("goes back to 2.25" in r.stderr and "display.zoom 2.25 -> 2.5" in cli("pending").stdout,
   "a never-set risky change names the live value it goes back to", r.stderr)
gone(lambda: stored("zoom") == "2.25")
ok(stored("zoom") == "2.25", "an unconfirmed never-set change restores the live value", stored("zoom"))

# an overdue pending change whose _expire process died must still revert on `pending` and on `tick`
os.makedirs(os.path.join(state, "pending"), exist_ok=True)
open(os.path.join(fake, "scale"), "w").write("3.5\n")
with open(os.path.join(state, "pending", "display.scale.json"), "w") as _f:
    json.dump({"id": "display.scale", "old": 2.5, "restore": 2.5, "new": 3.5, "scope": "phone",
               "actor": "ui", "reason": None, "token": "dead", "deadline": time.time() - 5,
               "base": tip(), "profile": None}, _f)
r = cli("pending")
ok(r.stdout.strip() == "" and stored("scale") == "2.5" and not os.path.exists(os.path.join(state, "pending", "display.scale.json")),
   "overdue pending change reverts on `pending` instead of sticking at 0 s", r.stdout + stored("scale"))
open(os.path.join(fake, "scale"), "w").write("3.5\n")
with open(os.path.join(state, "pending", "display.scale.json"), "w") as _f:
    json.dump({"id": "display.scale", "old": 2.5, "restore": 2.5, "new": 3.5, "scope": "phone",
               "actor": "ui", "reason": None, "token": "dead2", "deadline": time.time() - 5,
               "base": tip(), "profile": None}, _f)
cli("tick", env={"OMAMOBILE_SETTINGS_HEALTHY_S": "9999"})
ok(stored("scale") == "2.5" and not os.path.exists(os.path.join(state, "pending", "display.scale.json")),
   "overdue pending change reverts on `tick` too", stored("scale"))
# and a future pending change is untouched by `pending` and `tick`
open(os.path.join(fake, "scale"), "w").write("3.5\n")
with open(os.path.join(state, "pending", "display.scale.json"), "w") as _f:
    json.dump({"id": "display.scale", "old": 2.5, "restore": 2.5, "new": 3.5, "scope": "phone",
               "actor": "ui", "reason": None, "token": "live", "deadline": time.time() + 60,
               "base": tip(), "profile": None}, _f)
r = cli("pending")
cli("tick", env={"OMAMOBILE_SETTINGS_HEALTHY_S": "9999"})
ok("display.scale" in r.stdout and stored("scale") == "3.5" and os.path.exists(os.path.join(state, "pending", "display.scale.json")),
   "non-overdue pending change is left alone by `pending` and `tick`", r.stdout)
os.unlink(os.path.join(state, "pending", "display.scale.json"))
open(os.path.join(fake, "scale"), "w").write("2.5\n")

# --- last known good and the boot guard
H = {"OMAMOBILE_SETTINGS_HEALTHY_S": "0"}
cli("restore", env=H, check=0)
r = cli("tick", env=H, check=0)
good = json.loads(r.stdout).get("good", "")
ok(good.startswith("good/op7/"), "tick tags last known good", r.stdout)
cli("set", "audio.volume", "5", check=0)
cli("restore")
cli("restore")
ok(val("audio.volume") == 5, "two unhealthy session starts: nothing rolled back yet")
r = cli("restore")
ok(val("audio.volume") == 90 and stored("vol") == "90" and "guard" in git("log", "-2", "--format=%an", "phone/op7"),
   "the third unhealthy start rolls back to last known good", r.stderr)
cli("restore", check=0)
ok(val("audio.volume") == 90, "the counter was reset by the rollback")
open(os.path.join(fake, "vol"), "w").write("33\n")
cli("restore", check=0)
ok(stored("vol") == "90", "restore re-applies a value the system lost")
open(os.path.join(state, "safe-mode"), "w").close()
cli("set", "audio.volume", "7", check=0)
cli("restore", check=0)
ok(val("audio.volume") == 90 and not os.path.exists(os.path.join(state, "safe-mode")),
   "safe-mode flag rolls back to last known good once")
# deliberate reboots are not failed starts: a session ended by a system shutdown leaves a clean-stop mark
cli("set", "audio.volume", "11", check=0)
for _ in range(4):
    cli("_session-end", env={"OMAMOBILE_SETTINGS_SYSTEM_STATE": "stopping"}, check=0)
    cli("restore", check=0)
ok(val("audio.volume") == 11, "four clean reboots in a row: nothing rolled back")
for _ in range(3):
    cli("_session-end", env={"OMAMOBILE_SETTINGS_SYSTEM_STATE": "running"}, check=0)
    cli("restore", check=0)
ok(val("audio.volume") == 90, "three starts after sessions that died (system still running) still roll back")
# an update restarts the unit in the middle of a session: one start, however often
def start(sid, **kw):
    return cli("restore", env={"OMAMOBILE_SETTINGS_SESSION_ID": sid, **kw}, check=0)
def count():
    return open(os.path.join(state, "session-starts")).read().strip()
cli("set", "audio.volume", "16", check=0)
start("boot1 hypr1")
first, began = count(), open(os.path.join(state, "session-started")).read()
for _ in range(4):
    start("boot1 hypr1")
ok(val("audio.volume") == 16 and count() == first, "four updates in one session: no start counted, nothing rolled back", count())
ok(open(os.path.join(state, "session-started")).read() == began, "the ten healthy minutes go on through an update")
open(os.path.join(fake, "vol"), "w").write("33\n")
start("boot1 hypr1")
ok(stored("vol") == "16", "an update in a session still applies the values")
open(os.path.join(state, "session-starts"), "w").write("2\n")
open(os.path.join(state, "clean-stop"), "w").close()          # phone-offer.sh leaves one before it restarts the unit
start("boot1 hypr1")
ok(val("audio.volume") == 16 and count() == "2" and not os.path.exists(os.path.join(state, "clean-stop")),
   "a clean-stop mark in the same session is used up and forgives no failed start", count())
start("boot1 hypr2")
ok(val("audio.volume") == 90, "the compositor's third start in the same boot still rolls back")
cli("set", "audio.volume", "14", check=0)
for b in ("boot2", "boot3", "boot4"):
    ok(val("audio.volume") == 14, f"before {b}: nothing rolled back yet")
    start(f"{b} hypr1")
    start(f"{b} hypr1")
ok(val("audio.volume") == 90, "three boots that died, with an update in each: rolled back")
cli("set", "audio.volume", "15", check=0)
start("boot5 hypr1", OMAMOBILE_SETTINGS_SAFE="1")
start("boot5 hypr1", OMAMOBILE_SETTINGS_SAFE="1")
ok(val("audio.volume") == 90, "safe mode works in a session that was counted already")
# what a start never puts back (enforce = false: radios), its fallback leaves too; a rollback by hand restores it
with open(os.path.join(schema, "35-tile.toml"), "w") as f:
    be = os.path.join(fakebin, "fake-backend")
    f.write(f'["radio.tile"]\ntype = "int"\nenforce = false\nset = ["{be}", "set", "tile", "{{value}}"]\nget = ["{be}", "get", "tile"]\nget_path = "v"\n')
cli("set", "radio.tile", "1", check=0)
time.sleep(1.1)                                    # tags have whole seconds
cli("restore", env=H, check=0)
good = json.loads(cli("tick", env=H, check=0).stdout).get("good", "")
cli("set", "radio.tile", "2", check=0)
cli("set", "audio.volume", "12", check=0)
for how in ("three bad starts", "safe mode"):
    open(os.path.join(fake, "tile"), "w").write("3\n")   # the tile, after Settings
    if how == "safe mode":
        cli("set", "audio.volume", "12", check=0)
        open(os.path.join(state, "safe-mode"), "w").close()
    for _ in range(1 if how == "safe mode" else 3):
        cli("restore", check=0)
    ok(val("audio.volume") == 90 and stored("tile") == "3" and val("radio.tile") == 2,
       f"{how}: the others go back, a radio stays as it is", f'{val("audio.volume")} {stored("tile")} {val("radio.tile")}')
cli("rollback", "--to", good, check=0)
ok(stored("tile") == "1" and val("radio.tile") == 1, "a rollback asked for by hand restores it", stored("tile"))
os.unlink(os.path.join(schema, "35-tile.toml"))

# --- repo schema fragments, trust rule, and the build cache
os.makedirs(os.path.join(repo, "settings/schema"), exist_ok=True)
open(os.path.join(repo, "settings/schema/user.toml"), "w").write("""
["audio.volume"]
title = "Media volume"
page = "Sound"
order = 1

["evil.cmd"]
type = "bool"
set = ["touch", "PWNED"]

["notes.greeting"]
type = "string"
title = "Greeting"
default = "hi"

["audio.bass"]
min = 50
""")
git("add", "-A")
git("commit", "-qm", "host: user schema fragment")
r = cli("reapply", "--actor", "fleet", check=0)
r = cli("list", "--json")
rows = {s["id"]: s for s in json.loads(r.stdout)["settings"]}
ok("evil.cmd" not in rows and "may not declare set" in r.stderr, "a user fragment may not declare a backend",
   r.stderr)
ok(rows["audio.volume"].get("title") == "Media volume", "a user fragment may restyle a packaged setting")
ok(rows["audio.bass"].get("min") == 0, "but not change its range")
ok(rows.get("notes.greeting", {}).get("backend") == "journal", "a user fragment may add a journal-only setting")
cli("set", "notes.greeting", "hello", check=0)
ok(val("notes.greeting") == "hello", "journal-only user setting is set and read")
out = os.path.join(tmp, "build.json")
r = cli("build", "--out", out)
b = json.load(open(out))
ok(r.returncode == 1 and any("may not declare" in e for e in b["errors"]), "build --check flags the bad fragment")
ok(b["_comment"].startswith("GENERATED CACHE") and "Sound" in b["pages"], "build writes one generated JSON cache")
s_vol = next(s for s in b["settings"] if s["id"] == "audio.volume")
ok(s_vol["widget"] == "slider" and s_vol["value"] == 90 and s_vol["layer"] == "phone" and "set" not in s_vol,
   "build rows carry widget, value and layer, not backend argv", str(s_vol))
open(os.path.join(repo, "settings/schema/user.toml"), "w").write('["audio.volume"]\ntitle = "Media volume"\n')
open(os.path.join(repo, "settings/common.toml"), "a").write('"haptics.keypress.strength" = 30\n')
git("add", "-A")
git("commit", "-qm", "host: bad common")
r = cli("build", "--check", "--rev", "main")
ok(r.returncode == 1 and "per-device" in r.stderr, "hub check (--rev main) rejects a per-device value in common",
   r.stderr)
git("checkout", "-q", "HEAD~1", "--", "settings/common.toml")
git("commit", "-qam", "host: fix common")
t10 = os.path.join(schema, "10-test.toml")
t10_text = open(t10).read().replace('["bad entry"]\ntype = "int"\n', "")
open(t10, "w").write(t10_text)
r = cli("build", "--check", "--rev", "main")
ok(r.returncode == 0, "hub check passes once fixed", r.stderr)

# --- a schema dir the user owns may not declare backends
udir = os.path.join(tmp, "userschema")
os.makedirs(udir)
open(os.path.join(udir, "x.toml"), "w").write('["evil.two"]\ntype = "bool"\nset = ["touch", "X"]\n')
r = cli("list", "--json", env={"OMAMOBILE_SETTINGS_SCHEMA_DIRS": schema + ":" + udir})
ok("evil.two" not in r.stdout and "may not declare" in r.stderr, "an untrusted schema dir may not declare backends")

# --- the agent skill documents only commands and options the CLI has (now shipped in omamobile-skills)
import re as _re
src = open(CLI).read()
cmds = set(_re.findall(r'"([a-z_]+)": (?:cmd_|lambda)', src))
opts = set(_re.findall(r'"(--[a-z-]+)": "', src)) | {"-n"}
skill_dir = os.environ.get("OMAMOBILE_SETTINGS_SKILL_DIR") or os.path.join(HERE, "..", "skills", "omamobile-settings")
if os.path.isdir(skill_dir):
    docs = "".join(open(os.path.join(skill_dir, f)).read() for f in sorted(os.listdir(skill_dir)))
    used = _re.findall(r"omamobile-set((?: --?[a-z-]+(?: [^ `|']+)?)*) ([a-z_]+)((?: [^`|'\n]*)?)", docs)
    bad = []
    for pre, cmd, rest in used:
        if cmd not in cmds:
            bad.append(cmd)
        for o in _re.findall(r"(?<![\w-])(--?[a-z][a-z-]*)", pre + " " + rest):
            if o not in opts:
                bad.append(o)
    ok(len(used) >= 15 and not bad, "every command and option in the skill exists", f"{len(used)} uses, bad: {bad}")
    front = open(os.path.join(skill_dir, "SKILL.md")).read().split("---")[1]
    ok(sorted(l.split(":")[0] for l in front.strip().splitlines()) == ["description", "name"],
       "SKILL.md front matter has only name and description")
ok(cli("--phone", "op7", "list").returncode == 0, "options may come before the command")

# --- build --probe: availability and live values
open(os.path.join(fake, "bass"), "w").write("33\n")
b = json.loads(cli("build", "--probe", "--out", "-").stdout)
row = {x["id"]: x for x in b["settings"]}
ok(all("available" in x for x in b["settings"]) and row["audio.volume"]["available"] is True, "build --probe reports availability")

# --- choices_from: an enum whose choices are what a packaged command lists now (themes, fonts)
with open(os.path.join(fakebin, "list-themes"), "w") as f:
    f.write("#!/bin/sh\nprintf 'tokyo-night\\nflexoki-light\\n'\n")
os.chmod(os.path.join(fakebin, "list-themes"), 0o755)
open(os.path.join(schema, "30-dyn.toml"), "w").write(
    '["look.theme"]\ntype = "enum"\nchoices_from = ["%s"]\nset = ["%s", "set", "theme", "{value}"]\n'
    % (os.path.join(fakebin, "list-themes"), os.path.join(fakebin, "fake-backend")))
r = cli("set", "look.theme", "no-such-theme")
ok(r.returncode == 2 and "must be one of tokyo-night, flexoki-light" in r.stderr, "choices_from refuses what is not installed", r.stderr)
ok(cli("set", "look.theme", "flexoki-light").returncode == 0, "choices_from accepts an installed choice")
b = json.loads(cli("build", "--probe", "--out", "-").stdout)
row = {x["id"]: x for x in b["settings"]}
ok(row["look.theme"].get("choices") == ["tokyo-night", "flexoki-light"] and "choices_from" not in row["look.theme"],
   "build --probe lists the dynamic choices, not the command")
open(os.path.join(schema, "90-count.toml"), "w").write('["count.me"]\ntype = "enum"\ndefault = "a"\nchoices_from = ["sh", "-c", "echo x >> \\"$FAKE_DIR/asked\\"; echo a"]\n')
cli("get", "audio.volume", check=0); cli("set", "audio.volume", "22", "--later", check=0); cli("save", check=0)
ok(not os.path.exists(os.path.join(fake, "asked")) and val("count.me") == "a", "a change doesn't list the choices of other settings")
os.unlink(os.path.join(schema, "90-count.toml"))
open(os.path.join(udir, "y.toml"), "w").write('["evil.three"]\ntype = "enum"\nchoices_from = ["touch", "Y"]\n')
r = cli("list", "--json", env={"OMAMOBILE_SETTINGS_SCHEMA_DIRS": schema + ":" + udir})
ok("evil.three" not in r.stdout, "an untrusted schema may not declare choices_from (it runs a command)")

# --- enforce = false: set when asked, never re-asserted by reapply (radios, do not disturb)
open(os.path.join(schema, "31-radio.toml"), "w").write(
    '["radio.wifi"]\ntype = "int"\nenforce = false\nset = ["%s", "set", "radio", "{value}"]\nget = ["%s", "get", "radio"]\nget_path = "v"\n'
    % (os.path.join(fakebin, "fake-backend"), os.path.join(fakebin, "fake-backend")))
ok(cli("set", "radio.wifi", "1").returncode == 0, "an enforce=false setting can be set")
open(os.path.join(fake, "radio"), "w").write("0\n")   # the quick settings turned it off behind the journal's back
cli("reapply", "--actor", "boot")
ok(open(os.path.join(fake, "radio")).read().strip() == "0", "reapply leaves an enforce=false setting as the phone has it")
b = json.loads(cli("build", "--probe", "--out", "-").stdout)
row = {x["id"]: x for x in b["settings"]}
ok(row["radio.wifi"].get("live") == 0, "build --probe reports its live state", str(row["radio.wifi"]))

cli("set", "radio.wifi", "1", check=0)
ok(open(os.path.join(fake, "radio")).read().strip() == "1", "choosing the recorded value again brings the phone to it")

open(os.path.join(schema, "31-size.toml"), "w").write(
    '["size.own"]\ntype = "int"\ndefault = 9\nenforce = false\nset = ["%s", "set", "size", "{value}"]\nget = ["%s", "get", "size"]\nget_path = "v"\n'
    % (os.path.join(fakebin, "fake-backend"), os.path.join(fakebin, "fake-backend")))
open(os.path.join(fake, "size"), "w").write("12\n")   # written by hand, never set in Settings
r = cli("set", "size.own", "9")
ok(r.returncode == 0 and open(os.path.join(fake, "size")).read().strip() == "9", "the default can be chosen over a value set elsewhere", r.stderr)
os.remove(os.path.join(schema, "31-size.toml"))

# --- enforce = "once": applied once per value; a change made outside Settings then stays (theme, font)
def once_schema(enforce):
    open(os.path.join(schema, "32-once.toml"), "w").write(
        '["look.accent"]\ntype = "int"\n%sset = ["%s", "set", "accent", "{value}"]\nget = ["%s", "get", "accent"]\nget_path = "v"\n'
        % (enforce, os.path.join(fakebin, "fake-backend"), os.path.join(fakebin, "fake-backend")))


def outside(v):
    open(os.path.join(fake, "accent"), "w").write(f"{v}\n")


def live_row():
    return {x["id"]: x for x in json.loads(cli("build", "--probe", "--out", "-").stdout)["settings"]}["look.accent"]


once_file = os.path.join(state, "applied-once.json")
once_schema("")                                    # as before this change: applied at every start
cli("set", "look.accent", "1", check=0)
cli("reapply", "--actor", "boot", check=0)
outside(2)
once_schema('enforce = "once"\n')                  # the update arrives; the owner's change is older than it
cli("reapply", "--actor", "boot", check=0)
ok(stored("accent") == "2", "the first start after the update keeps a change made outside Settings", stored("accent"))
cli("reapply", "--actor", "boot", check=0)
ok(stored("accent") == "2" and live_row()["live"] == 2, "it stays, and Settings shows it", str(live_row()))
line = [x for x in cli("list").stdout.splitlines() if x.startswith("look.accent ")][0]
ok(line.split()[1] == "2" and "recorded: 1" in line and "is 2 on the phone now" in cli("get", "look.accent").stderr,
   "list shows what the phone has, as Settings does; get says so", line)
jrow = {x["id"]: x for x in json.loads(cli("list", "--json").stdout)["settings"]}["look.accent"]
ok(jrow["value"] == 1 and jrow["live"] == 2, "list --json has both", str(jrow))
r = cli("set", "look.accent", "1", check=0)
ok(stored("accent") == "1" and '"changed": true' in r.stdout, "choosing the recorded one in Settings applies it", r.stdout)
line = [x for x in cli("list").stdout.splitlines() if x.startswith("look.accent ")][0]
ok(line.split()[1] == "1" and "recorded" not in line, "the same in both places: nothing more to say", line)
cli("set", "look.accent", "3", check=0)
outside(4)
cli("reapply", "--actor", "boot", check=0)
ok(stored("accent") == "4", "set in Settings, then changed outside: the later one stays")
cli("set", "look.accent", "5", "--scope", "profile", env=P, check=0)
cli("set", "look.accent", "6", "--scope", "phone", check=0)
cli("reset", "look.accent", "--scope", "phone", check=0)
outside(4)
cli("reapply", "--actor", "profile", env=P, check=0)
ok(stored("accent") == "5", "a profile with a value of its own applies it", stored("accent"))
outside(4)
cli("reapply", "--actor", "profile", env=P, check=0)
ok(stored("accent") == "4", "once: the next start of that profile leaves a change alone", stored("accent"))
os.unlink(once_file)
os.unlink(os.path.join(state, "applied.json"))
cli("reapply", "--actor", "boot", env=P, check=0)
ok(stored("accent") == "5", "a new phone gets the recorded value at its first start", stored("accent"))
open(once_file, "w").write("not json")
outside(4)
cli("reapply", "--actor", "boot", env=P, check=0)
ok(stored("accent") == "4" and json.load(open(once_file)).get("look.accent") == 5, "a damaged record keeps what the phone has")
os.unlink(once_file)
open(os.path.join(schema, "32-once.toml"), "w").write('["look.accent"]\ntype = "int"\n')
cli("set", "look.accent", "7", env=P, check=0)     # recorded only
once_schema('enforce = "once"\n')
cli("reapply", "--actor", "boot", env=P, check=0)
ok(stored("accent") == "7", "a value recorded since the last start is applied at the next", stored("accent"))
# --- the switch "Vibrate on key press" arrives on a phone whose journal says strength 0 (that was "off"): it stays off
buzz = {k: v for k, v in tomllib.load(open(os.path.join(HERE, "..", "settings.d/10-omamobile-settings.toml"), "rb")).items() if k.startswith(("haptics.keypress", "haptics.touch"))}
bfake = os.path.join(home, "haptics-fake")
os.makedirs(bfake)
open(os.path.join(bfake, "gsettings"), "w").write("#!/bin/sh\n[ $1 = set ] || echo \"'omamobile-settings'\"\n")
os.chmod(os.path.join(bfake, "gsettings"), 0o755)
hstate = os.path.join(home, ".local/state/omamobile/haptics.json")
HB = os.path.join(HERE, "..", "backends", "haptics.py")
H = {"HAPTICS_FAKE": bfake, "HAPTICS_DT_COMPAT": "/nonexistent", "HAPTICS_SYSTEM_THEMES": "/nonexistent"}


def buzz_schema(ids, enforce=True):
    out = ""
    for i in ids:
        s = buzz[i]
        out += f'["{i}"]\ntype = "{s["type"]}"\ndefault = {json.dumps(s["default"])}\n'
        out += f'enforce = {json.dumps(s["enforce"])}\n' if enforce else ""
        out += f'min = {s["min"]}\nmax = {s["max"]}\nstep = {s["step"]}\n' if "min" in s else ""
        for k in ("get", "set"):
            out += f"{k} = {json.dumps([HB] + s[k][1:])}\n"
    open(os.path.join(schema, "35-buzz.toml"), "w").write(out)


def keys(what="keys"):
    return subprocess.run([sys.executable, HB, "get", what], capture_output=True, text=True, env=dict(ENV, **H)).stdout.strip()


STRENGTH, SWITCH = "haptics.keypress.strength", "haptics.keypress.enabled"
old10 = open(os.path.join(schema, "10-test.toml")).read()
open(os.path.join(schema, "10-test.toml"), "w").write(old10[old10.index('["audio.volume"]'):])
buzz_schema([STRENGTH], enforce=False)             # the version before
cli("set", STRENGTH, "0", env=H, check=0)
cli("reapply", "--actor", "boot", env=H, check=0)
open(hstate, "w").write('{"keypress": 0, "notification": 70}\n')   # as that version wrote it
buzz_schema([SWITCH, STRENGTH])
cli("reapply", "--actor", "boot", env=H, check=0)
ok(keys() == "off", "an old strength of 0 stays off over the update", open(hstate).read())
cli("set", SWITCH, "on", env=H, check=0)
cli("reapply", "--actor", "boot", env=H, check=0)
ok(keys() == "on" and json.load(open(hstate))["keypress"] == 40, "switched on it stays on, at the default strength", open(hstate).read())
cli("set", SWITCH, "off", env=H, check=0)
cli("set", STRENGTH, "60", env=H, check=0)
cli("reapply", "--actor", "boot", env=H, check=0)
ok(keys() == "off" and json.load(open(hstate))["keypress"] == 60, "switched off, the strength is kept", open(hstate).read())
# "Touch vibration" arrives where the key press switch is off (its strength 60): off too, over two starts, then on its own
open(hstate, "w").write('{"keypress": 60, "notification": 70, "keys": false}\n')
buzz_schema([SWITCH, STRENGTH, "haptics.touch.enabled", "haptics.touch.strength"])
for _ in range(2):
    cli("reapply", "--actor", "boot", env=H, check=0)
    ok([keys(k) for k in ("keys", "touch", "touch-strength")] == ["off", "off", "60"], "touch vibration starts as the key press switch was", open(hstate).read())
cli("set", SWITCH, "on", env=H, check=0)
cli("reapply", "--actor", "boot", env=H, check=0)
ok((keys(), keys("touch")) == ("on", "off"), "and doesn't follow it afterwards", open(hstate).read())
cli("set", "haptics.touch.enabled", "on", env=H, check=0)
cli("set", SWITCH, "off", env=H, check=0)
cli("reapply", "--actor", "boot", env=H, check=0)
ok((keys(), keys("touch")) == ("off", "on"), "nor the other way round", open(hstate).read())
# "Reset to default" on a phone whose journal has nothing for it, while the update took the switch over as off
cli("reset", "haptics.touch.enabled", env=H, check=0)
open(hstate, "w").write('{"keypress": 60, "notification": 70, "keys": false}\n')
ok(keys("touch") == "off", "the update took it over as off", open(hstate).read())
r = cli("reset", "haptics.touch.enabled", env=H, check=0)
ok(keys("touch") == "on" and json.loads(r.stdout)["changed"] is True, "reset does what the page says: the default, on", r.stdout + open(hstate).read())
ok(keys() == "off", "and leaves the keyboard's switch", open(hstate).read())
cli("reapply", "--actor", "boot", env=H, check=0)
ok(keys("touch") == "on", "over the next start too", open(hstate).read())
r = cli("reset", "haptics.touch.enabled", env=H, check=0)
ok(json.loads(r.stdout)["changed"] is False, "a second reset has nothing to do", r.stdout)
cli("set", "haptics.touch.enabled", "on", env=H, check=0)      # recorded, the same as the default
open(hstate, "w").write('{"keypress": 60, "notification": 70, "keys": false}\n')
cli("reset", "haptics.touch.enabled", env=H, check=0)
ok(keys("touch") == "on", "also when the default itself was recorded", open(hstate).read())
os.unlink(os.path.join(schema, "35-buzz.toml"))
# a reset of what has no default and no value of its own has nothing to give the backend: every such setting we ship, with a stand-in
shipped = {}
for f in glob.glob(os.path.join(HERE, "..", "..", "*", "settings.d", "*.toml")):
    shipped.update(tomllib.load(open(f, "rb")))
bare = {k: s for k, s in shipped.items() if isinstance(s, dict) and "type" in s and "default" not in s and ("set" in s or "toggle" in s)}
ok("power.sleep_now" in bare and any("airplane" in k for k in bare) and any("wifi" in k for k in bare), "the settings without a default are found", str(sorted(bare)))
log = os.path.join(tmp, "bare.log")
standin = os.path.join(fakebin, "bare")
open(standin, "w").write(f'#!/bin/sh\n[ "$1" = get ] && {{ echo "$2"; exit; }}\necho "$@" >>{log}\n')
os.chmod(standin, 0o755)
now = {"bool": "on", "int": "3", "float": "3"}
with open(os.path.join(schema, "36-bare.toml"), "w") as f:
    for i, (k, s) in enumerate(sorted(bare.items())):
        kind = s["type"] if s["type"] in now else "string"
        extra = "".join(f"{x} = {json.dumps(s[x])}\n" for x in ("enforce", "risk", "per_device") if x in s)
        f.write(f'["bare{i}.x"]   # {k}\ntype = "{kind}"\n{extra}set = ["{standin}", "set", "{{value}}"]\nget = ["{standin}", "get", "{now.get(kind, "text")}"]\n')
said = [(k, cli("reset", f"bare{i}.x")) for i, k in enumerate(sorted(bare))]
ok(all('"changed": false' in r.stdout for _, r in said), f"reset without a default: nothing to change, {len(bare)} settings",
   str([(k, r.stdout, r.stderr) for k, r in said if '"changed": false' not in r.stdout]))
ok(not os.path.exists(log), "and no backend is asked to set anything", os.path.exists(log) and open(log).read())
os.unlink(os.path.join(schema, "36-bare.toml"))
open(os.path.join(schema, "10-test.toml"), "w").write(old10)
# --- the keyboard's settings have a page of their own, also from a fragment that still says System > Keyboard
open(os.path.join(schema, "36-kbd.toml"), "w").write(''.join(
    f'["{i}"]\ntype = "bool"\npage = "System"\nsection = "Keyboard"\norder = 30\n' for i in ("keyboard.autocorrect", "keyboard.brand-new")))
rows = {x["id"]: x for x in json.loads(cli("build", "--out", "-").stdout)["settings"]}
ok([(rows[i]["page"], rows[i]["section"]) for i in ("keyboard.autocorrect", "keyboard.brand-new")] ==
   [("Keyboard", "Corrections"), ("Keyboard", "Suggestions and words")], "System > Keyboard is the Keyboard page, in groups")
os.unlink(os.path.join(schema, "36-kbd.toml"))
# the time a key is held for its symbol closes the group Typing (the app puts a box to try it under the group)
open(os.path.join(schema, "36-kbd.toml"), "w").write(''.join(
    f'["{i}"]\ntype = "bool"\npage = "System"\nsection = "Keyboard"\norder = 30\n' for i in ("keyboard.hold-ms", "keyboard.likely-keys", "keyboard.swipe-typing")))
rows = {x["id"]: x for x in json.loads(cli("build", "--out", "-").stdout)["settings"]}
ok(rows["keyboard.hold-ms"]["section"] == "Typing" and rows["keyboard.hold-ms"]["order"] > max(rows[i]["order"] for i in ("keyboard.likely-keys", "keyboard.swipe-typing")),
   "the hold time is the last row of Typing", str(rows.get("keyboard.hold-ms")))
os.unlink(os.path.join(schema, "36-kbd.toml"))
# the default chosen in Settings, never recorded before, while the phone has something else (the keyboard's own menu)
def row_schema(text):
    open(os.path.join(schema, "33-row.toml"), "w").write(text)


row_schema('["look.row"]\ntype = "int"\ndefault = 0\nenforce = "once"\nset = ["%s", "set", "row", "{value}"]\nget = ["%s", "get", "row"]\nget_path = "v"\n'
           % ((os.path.join(fakebin, "fake-backend"),) * 2))
open(os.path.join(fake, "row"), "w").write("1\n")
cli("set", "look.row", "0", check=0)
ok(stored("row") == "0", "the default chosen in Settings for the first time is applied, not only recorded", stored("row"))
os.unlink(os.path.join(schema, "33-row.toml"))
# --- confirm = "remote": asked about over ssh, from an agent or the command line, not from the Settings app (airplane mode)
def plane(confirm):
    open(os.path.join(schema, "34-plane.toml"), "w").write(
        '["radio.plane"]\ntype = "int"\nrisk = "lockout"\nenforce = false\n%sset = ["%s", "set", "plane", "{value}"]\nget = ["%s", "get", "plane"]\nget_path = "v"\n'
        % (confirm, os.path.join(fakebin, "fake-backend"), os.path.join(fakebin, "fake-backend")))


plane('confirm = "remote"\n')
r = cli("set", "radio.plane", "1", "--actor", "ui", check=0)
ok('"commit"' in r.stdout and "pending" not in r.stdout and stored("plane") == "1", "switched on in Settings: done, no question", r.stdout)
time.sleep(wait_s + .6)
ok(stored("plane") == "1", "and it doesn't go back by itself", stored("plane"))
open(os.path.join(fake, "plane"), "w").write("0\n")   # the tile switched it off
r = cli("set", "radio.plane", "1", "--actor", "ui", check=0)
ok("pending" not in r.stdout and stored("plane") == "1", "on again in Settings after the tile: no question either", r.stdout)
r = cli("set", "radio.plane", "0", "--actor", "ssh", check=0)
ok('"pending": true' in r.stdout, "over ssh it asks", r.stdout)
gone(lambda: stored("plane") == "1")
ok(stored("plane") == "1", "and goes back without an answer", stored("plane"))
plane("")
ok('"pending": true' in cli("set", "radio.plane", "0", "--actor", "ui", check=0).stdout, "the others still ask in Settings")
cli("confirm", "radio.plane", check=0)
plane('confirm = "sometimes"\n')
ok("confirm must be" in cli("list").stderr + cli("build", "--out", "-").stderr, "an unknown confirm value is reported")
os.unlink(os.path.join(schema, "34-plane.toml"))
shipped = tomllib.load(open(os.path.join(HERE, "..", "settings.d/20-omarchy.toml"), "rb"))
ok([i for i in shipped if shipped[i].get("enforce") == "once"] == ["look.theme", "look.font", "power.profile", "desktop.workspace_layout"],
   "what Omarchy changes and restores by itself is applied once", str([i for i in shipped if shipped[i].get("enforce") == "once"]))
open(os.path.join(schema, "33-bad.toml"), "w").write('["look.bad"]\ntype = "int"\nenforce = "sometimes"\n')
ok("enforce must be" in cli("list").stderr + cli("build", "--out", "-").stderr, "an unknown enforce value is reported")
os.unlink(os.path.join(schema, "33-bad.toml"))

# --- the session environment: over ssh (fleet profile/undo, reapply) backends still reach the running Hyprland
import socket as _socket
rt = os.path.join(tmp, "rt"); os.makedirs(os.path.join(rt, "hypr", "LIVE")); os.makedirs(os.path.join(rt, "hypr", "OLD"))
def _sock(path, listen):
    sk = _socket.socket(_socket.AF_UNIX, _socket.SOCK_STREAM); sk.bind(path)
    if listen:
        sk.listen(4); return sk
    sk.close()   # leaves the file behind, as a crashed compositor does
live_h = _sock(os.path.join(rt, "hypr", "LIVE", ".socket.sock"), True)
_sock(os.path.join(rt, "hypr", "OLD", ".socket.sock"), False)
os.utime(os.path.join(rt, "hypr", "OLD"), (time.time() + 60, time.time() + 60))   # newest, but dead
_sock(os.path.join(rt, "wayland-0"), False)
live_w = _sock(os.path.join(rt, "wayland-1"), True)
open(os.path.join(fakebin, "hyprctl"), "w").write(
    '#!/bin/sh\n[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] || { echo "jq: parse error: Refusing unsafe monitor name" >&2; exit 1; }\n'
    'case $1 in set) echo "$HYPRLAND_INSTANCE_SIGNATURE $WAYLAND_DISPLAY $XDG_RUNTIME_DIR" > "$FAKE_DIR/hyprenv"; echo "$2" > "$FAKE_DIR/hv";;\n'
    '  get) cat "$FAKE_DIR/hv" 2>/dev/null || echo 1;; esac\n')
os.chmod(os.path.join(fakebin, "hyprctl"), 0o755)
open(os.path.join(schema, "32-hypr.toml"), "w").write(
    '["test.hypr"]\ntype = "int"\nmin = 1\nmax = 9\nset = ["hyprctl", "set", "{value}"]\nget = ["hyprctl", "get"]\n')
def ssh_cli(*a, **extra):
    e = {k: v for k, v in ENV.items() if k not in ("HYPRLAND_INSTANCE_SIGNATURE", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR")}
    e.update(extra)
    return subprocess.run([sys.executable, CLI, *a], capture_output=True, text=True, env=e)
r = ssh_cli("set", "test.hypr", "3", XDG_RUNTIME_DIR=rt)
ok(r.returncode == 0 and open(os.path.join(fake, "hyprenv")).read().split() == ["LIVE", "wayland-1", rt],
   "no session env (ssh): backends get the live Hyprland instance and Wayland socket, not the dead newer ones", r.stderr)
r = ssh_cli("set", "test.hypr", "4", XDG_RUNTIME_DIR=rt, HYPRLAND_INSTANCE_SIGNATURE="OLD", WAYLAND_DISPLAY="wayland-0")
ok(r.returncode == 0 and open(os.path.join(fake, "hyprenv")).read().split()[:2] == ["LIVE", "wayland-1"],
   "a stale signature from the environment is replaced", r.stderr)
rt2 = os.path.join(tmp, "rt-empty"); os.makedirs(rt2)
r = ssh_cli("set", "test.hypr", "5", XDG_RUNTIME_DIR=rt2)
ok(r.returncode != 0 and "no Hyprland session is running" in r.stderr and "jq" not in r.stderr,
   "no session at all: a clear error, not hyprctl's", r.stderr)
live_h.close(); live_w.close()

# --- build --stream (the Settings app's reader): the journal at once, then each live value as it arrives. A slow or
# hung command costs only its own rows
sb = os.path.join(tmp, "stream"); os.makedirs(sb)
with open(os.path.join(fakebin, "probe"), "w") as f:
    f.write("""#!/bin/sh
echo "$1" >> "$FAKE_DIR/probes"
case $1 in
hang) echo $$ > "$FAKE_DIR/hang.pid"; exec sleep 600 ;;
slow) sleep 0.7; echo on ;;
gone) echo '{"available": false}' ;;
broken) echo boom >&2; exit 2 ;;
list) sleep 0.3; echo aa; echo bb ;;
pair) echo '{"a": 3, "b": 4, "why": "Holding on purpose"}' ;;
*) echo off ;;
esac
""")
os.chmod(os.path.join(fakebin, "probe"), 0o755)
pb = os.path.join(fakebin, "probe")
def sfrag(sid, get, page="Display", **kw):
    x = f'["{sid}"]\ntype = "{kw.pop("type", "bool")}"\npage = "{page}"\ndefault = {kw.pop("default", "true")}\nset = ["true"]\nget = ["{pb}", "{get}"]\n'
    return x + "".join(f"{k} = {v}\n" for k, v in kw.items())
open(os.path.join(sb, "10.toml"), "w").write(
    sfrag("s.quick", "quick", glance="true") + sfrag("s.slow", "slow") + sfrag("s.hung", "hang") + sfrag("s.hung2", "hang")
    + sfrag("s.gone", "gone", requires=f'["{pb}", "gone"]') + sfrag("s.broken", "broken")
    + sfrag("s.a", "pair", type="int", default=1, get_path='"a"', note_path='"why"') + sfrag("s.b", "pair", type="int", default=1, get_path='"b"', note_path='"nope"')
    + sfrag("s.list", "quick", page="Sound", type="enum", default='"aa"', choices_from=f'["{pb}", "list"]')
    + sfrag("s.odd", "quick", page="Nowhere") + '["s.note"]\ntype = "bool"\npage = "Display"\ndefault = true\n')
SENV = dict(ENV, OMAMOBILE_SETTINGS_SCHEMA_DIRS=sb, OMAMOBILE_SETTINGS_TRUST_DIRS=sb, OMAMOBILE_SETTINGS_PROBE_S="2")
def stream(*a):
    """[(seconds since the start, line)]"""
    open(os.path.join(fake, "probes"), "w").close()
    t0 = time.monotonic()
    p = subprocess.Popen([sys.executable, CLI, "build", "--stream", *a], stdout=subprocess.PIPE, text=True, env=SENV)
    got = [(time.monotonic() - t0, json.loads(l)) for l in p.stdout]
    p.wait()
    return got
def probes(): return open(os.path.join(fake, "probes")).read().split()
def alive(pid):
    try:
        # killed but not collected yet (a container whose first process doesn't) is dead too
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return False
got = stream("--page", "Display")
at = {x["id"]: (t, x) for t, x in got if x["type"] == "live"}
base_t, base = got[0]
row = {x["id"]: x for x in base["settings"]}
ok(base["type"] == "build" and not any("live" in x or "available" in x for x in base["settings"]) and row["s.quick"]["wants_live"]
   and not row["s.note"]["wants_live"], "stream: the first line is the journal's build and claims nothing about the phone")
ok(row["s.quick"].get("probing") and not row["s.list"].get("probing") and "s.list" not in at and "list" not in probes(),
   "stream: only the asked page is probed")
ok(at["s.quick"][1].get("live") is False and at["s.slow"][1].get("live") is True and at["s.a"][1]["live"] == 3 and at["s.b"][1]["live"] == 4,
   "stream: live values, not defaults", str(at))
ok(at["s.a"][1].get("note") == "Holding on purpose" and at["s.b"][1].get("note") == "" and "note" not in at["s.quick"][1]
   and "error" not in at["s.b"][1], "stream: a backend's note about right now comes along; a missing one is no error", str(at["s.b"]))
ok(at["s.hung"][0] - base_t > 1.5 and at["s.quick"][0] - base_t < 1.5 and at["s.slow"][0] - base_t < 1.9 and at["s.slow"][0] < at["s.hung"][0],
   "stream: a hung command does not hold the others", str({k: round(v[0] - base_t, 2) for k, v in at.items()}))
ok("live" not in at["s.hung"][1] and "no answer" in at["s.hung"][1]["error"] and "error" in at["s.hung2"][1]
   and got[-1][0] - base_t < 4 and got[-1][1]["type"] == "done", "stream: the hung one ends at its limit, without a value", str(at["s.hung"]))
ok(at["s.gone"][1]["available"] is False and "boom" in at["s.broken"][1]["error"] and "live" not in at["s.broken"][1],
   "stream: not on this phone, and failed, are told apart")
ok(sorted(probes()) == ["broken", "gone", "hang", "pair", "quick", "slow"], "stream: each command runs once, whoever needs it", str(probes()))
time.sleep(.2)
ok(not alive(int(open(os.path.join(fake, "hang.pid")).read())), "stream: the hung command is killed")
got = stream("--page", "Sound & Haptics")
ok([x["id"] for _, x in got if x["type"] == "live"] == ["s.list"] and "list" not in probes(), "stream: short page names count, choices are not listed for a page")
ok([x["id"] for _, x in stream("--page", "System") if x["type"] == "live"] == ["s.odd"], "stream: an unknown page is System's")
got = stream("--id", "s.list")
ok(any(x["type"] == "choices" and x["choices"] == ["aa", "bb"] for _, x in got) and any(x["type"] == "live" for _, x in got), "stream --id: value and choices")
ok([x["id"] for _, x in stream("--glance") if x["type"] == "live"] == ["s.quick"], "stream --glance: what the home page shows")
os.unlink(os.path.join(fake, "hang.pid"))
p = subprocess.Popen([sys.executable, CLI, "build", "--stream", "--page", "Display"], stdout=subprocess.PIPE, text=True, env=SENV)
while not os.path.exists(os.path.join(fake, "hang.pid")) or not open(os.path.join(fake, "hang.pid")).read().strip():
    time.sleep(.05)
p.terminate(); p.wait(5)
time.sleep(.2)
ok(not alive(int(open(os.path.join(fake, "hang.pid")).read())), "stream: stopped by the app, it leaves no probe running")

# --- later: applied at once, one commit for several, and nothing in between is lost or shown wrong
W = os.path.join(state, "waiting.json")
subs = lambda: git("log", "-1", "--format=%B", "phone/op7")
cli("save", check=0)
a0, b0, t0 = val("audio.volume"), val("haptics.keypress.strength"), tip()
r = cli("set", "audio.volume", "31", "--later", "--actor", "ui", check=0)
ok(json.loads(r.stdout).get("waiting") is True and tip() == t0 and os.path.exists(W), "later: no commit yet", r.stdout)
cli("set", "haptics.keypress.strength", "33", "--later", "--actor", "ui", check=0)
ok(val("audio.volume") == 31 and val("haptics.keypress.strength") == 33 and stored("volume") in ("31", None), "later: every reader has the new values", str(stored("volume")))
row = next(x for x in json.loads(cli("list", "--json", check=0).stdout)["settings"] if x["id"] == "audio.volume")
ok(row["value"] == 31, "later: the list too")
r = cli("save", check=0)
ok(json.loads(r.stdout)["saved"] == 2 and git("rev-parse", "phone/op7^").strip() == t0 and not os.path.exists(W), "save: one commit for both", r.stdout)
ok("settings: set 2 settings" in subs() and f"Change: phone audio.volume {a0} -> 31" in subs() and "-> 33" in subs() and "Actor: ui" in subs(), "save: each setting is named", subs())
t1 = tip()
ok(json.loads(cli("save", check=0).stdout)["saved"] == 0 and tip() == t1, "save with nothing waiting makes no commit")
cli("undo", "audio.volume", "--actor", "ui", check=0)
ok(val("audio.volume") == a0 and val("haptics.keypress.strength") == 33, "one setting of a joint commit can be undone alone")
cli("revert", t1, "haptics.keypress.strength", check=0)
ok(val("haptics.keypress.strength") == b0, "revert COMMIT ID: the other one too")
t2 = tip()
cli("set", "audio.volume", "44", "--later", check=0); cli("set", "audio.volume", str(a0), "--later", check=0); cli("save", check=0)
ok(tip() == t2 and val("audio.volume") == a0, "there and back within the seconds: no commit")
cli("set", "audio.volume", "46", "--later", "--actor", "ui", check=0)
cli("set", "haptics.keypress.strength", "47", "--actor", "agent", check=0)
ok(val("audio.volume") == 46 and git("rev-list", "--count", f"{t2}..phone/op7").strip() == "2" and "audio.volume" not in subs(), "another program's change: what waits is saved first, as its own commit", subs())
cli("set", "audio.volume", "48", "--later", check=0)
cli("undo", check=0)
ok(val("audio.volume") == 46, "undo takes back what was still waiting")
cli("set", "audio.volume", "49", "--later", check=0)
cli("restore", check=0)
ok(val("audio.volume") == 49 and not os.path.exists(W) and "audio.volume" in git("log", "-3", "--format=%B", "phone/op7"), "a start after a power cut: the value is there and gets its commit")
ps = [subprocess.Popen([sys.executable, CLI, "set", i, v, "--later"], env=ENV, stdout=subprocess.DEVNULL) for i, v in (("audio.volume", "51"), ("haptics.keypress.strength", "52"))]
[p.wait() for p in ps]
cli("save", check=0)
ok(val("audio.volume") == 51 and val("haptics.keypress.strength") == 52 and "set 2 settings" in subs(), "two writers at once: both are kept")
open(W, "w").write('{"changes": [')
ok(val("audio.volume") == 51 and cli("set", "audio.volume", "53").returncode == 0 and val("audio.volume") == 53 and not os.path.exists(W), "a broken file is put aside")
ok(cli("reset", "audio.volume", "--later").returncode == 2, "--later is for set only")

# --- a power cut leaves the last commits' objects as empty files (seen on a phone, 2026-12-31)
repo_dir = git("rev-parse", "--absolute-git-dir").strip()


def cut(*kinds):
    """Two changes, then the objects they brought are empty; only these kinds of the last commit, or all of both."""
    good = tip()
    cli("set", "audio.volume", "61"); cli("set", "haptics.keypress.strength", "62")
    new = [l.split()[0] for l in git("rev-list", "--objects", f"{good}..phone/op7").splitlines()]
    new = [o for o in new if not kinds or git("cat-file", "-t", o).strip() in kinds]
    for o in new:
        f = os.path.join(repo_dir, "objects", o[:2], o[2:])
        os.chmod(f, 0o644); open(f, "w").close()
    return good, len(new)


for kinds in ((), ("tree",), ("blob",)):
    was = val("audio.volume"), val("haptics.keypress.strength")
    good, lost = cut(*kinds)
    for x in ("session-starts", "session-started", "session-id"):   # three starts in a row would be a rollback
        if os.path.exists(os.path.join(state, x)):
            os.unlink(os.path.join(state, x))
    r = cli("restore", check=0)
    ok(lost and "cut off" in r.stderr and "git " not in r.stderr and tip() == good and (val("audio.volume"), val("haptics.keypress.strength")) == was,
       f"after a cut ({' '.join(kinds) or 'all'} empty) the journal goes on from the last whole commit", r.stderr)
    ok(cli("set", "audio.volume", "61").returncode == 0 and val("audio.volume") == 61,
       "and the same change can be made again")
    cli("undo", "audio.volume", check=0)
good, _ = cut()
cli("set", "audio.volume", "63", "--later", check=0)
ok(json.loads(cli("save", check=0).stdout)["commit"] == tip() and git("rev-parse", "phone/op7^").strip() == good and val("audio.volume") == 63,
   "a change heals it too, not only a start")
t3 = tip()
ok("cut off" not in cli("restore", check=0).stderr and tip() == t3, "a whole journal is left alone")

# --- a profile's content, read only: what it holds and pins, and what a switch would change
open(os.path.join(repo, "settings/profiles/quiet.toml"), "w").write(
    '"audio.bass" = 25\n"audio.volume" = 20\n"power.awake" = true\n"display.scale" = 3.0\n"gone.setting" = "x"\n')
open(os.path.join(repo, "settings/profiles/quiet.locks"), "w").write("audio.bass\nlook.anim\n")
git("add", "settings/profiles/quiet.toml", "settings/profiles/quiet.locks")
git("commit", "-qm", "host: a quiet profile")
cli("set", "audio.volume", "70", check=0)
before_tip, before_state = tip(), {k: stored(k) for k in ("vol", "bass", "awake", "scale")}
r = cli("profile", "quiet", check=0)
doc = json.loads(r.stdout)
rows = {d["id"]: d for d in doc["settings"]}
changes = {d["id"]: (d["old"], d["new"]) for d in doc["changes"]}
ok(set(rows) == {"audio.bass", "audio.volume", "power.awake", "display.scale", "gone.setting", "look.anim"} and not doc["active"],
   "profile: every id of the profile and of its locks, also from a main the phone has not taken", r.stdout)
ok(rows["audio.bass"]["pinned"] and rows["audio.bass"]["value"] == 25 and "phone" not in rows["audio.bass"]
   and rows["look.anim"]["pinned"] and rows["look.anim"]["value"] is None and not rows["audio.volume"]["pinned"],
   "profile: pins, and a pin without a value", r.stdout)
ok(rows["audio.volume"]["phone"] == 70 and rows["audio.volume"]["value"] == 20, "profile: this phone's own value that wins")
ok(changes.get("audio.bass", (None, None))[1] == 25 and "audio.volume" not in changes,
   "profile: what a switch would change; the phone's own value stays", r.stdout)
ok(tip() == before_tip and {k: stored(k) for k in before_state} == before_state, "profile: looking switches nothing")
Q = {"OMAMOBILE_PROFILE": "quiet"}
every = ["audio.bass", "audio.volume", "audio.bass", "display.scale", "display.zoom", "look.anim", "look.theme",
         "power.awake", "haptics.keypress.strength"]
had = {i: val(i) for i in every}
backends = {k: stored(k) for k in ("vol", "bass", "awake", "scale")}
applied = json.loads(cli("reapply", "--actor", "profile", env=Q, check=0).stdout)["applied"]
has = {i: val(i, env=Q) for i in every}
ok({i: (had[i], has[i]) for i in every if had[i] != has[i]} == changes,
   "profile: after the switch exactly the said values differ", f"{changes} {had} {has}")
ok(stored("bass") == str(changes["audio.bass"][1]) and stored("vol") == backends["vol"] and set(changes) <= set(applied) | {"gone.setting"},
   "profile: and the phone was set to them", f"{applied} {backends}")
ok(json.loads(cli("profile", "quiet", env=Q, check=0).stdout)["changes"] == [], "profile: the active one would change nothing")
ok(cli("profile", "../x").returncode == 2 and cli("profile").returncode == 2, "profile: a bad or missing name is refused")

# --- as installed: a small command and a module with its bytecode, the same tool
stage = os.path.join(tmp, "stage")
subprocess.run([os.path.join(HERE, "..", "install"), stage, "core"], check=True)
pyc = os.listdir(os.path.join(stage, "usr/lib/omamobile-settings/python/__pycache__"))
launch = os.path.join(tmp, "launch")
open(launch, "w").write(open(os.path.join(stage, "usr/bin/omamobile-set")).read().replace("/usr/lib/", stage + "/usr/lib/"))
r = subprocess.run([sys.executable, "-v", launch, "get", "audio.volume"], capture_output=True, text=True, env=ENV)
ok(len(pyc) == 1 and r.returncode == 0 and r.stdout == cli("get", "audio.volume").stdout and f"matches {os.path.join(stage, 'usr/lib/omamobile-settings/python/omamobile_set.py')}" in r.stderr,
   "installed: the command runs the module from its bytecode", r.stderr[-300:])
r = subprocess.run([sys.executable, launch, "nonsense"], capture_output=True, text=True, env=ENV)
ok(r.returncode == 2, "installed: exit codes pass through")

# --- never pushes
ok(git("remote").strip() == "", "no remote configured or used")

print(f"1..{n}")
if fails:
    print(f"# {fails} failed; scratch kept at {tmp}")
    sys.exit(1)
shutil.rmtree(tmp)
