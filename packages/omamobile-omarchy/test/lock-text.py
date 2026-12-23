#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The setting "Hide notification text" (settings.d/50-lock.toml) through the real omamobile-set, in a throwaway home: on and off
make and remove exactly the flag file that the lock's patches 0023 and 0027 read. What the lock then draws: test/lock-glance.qml."""
import glob, json, os, re, subprocess, sys, tempfile

PKG = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SET = os.path.join(PKG, "..", "omamobile-settings", "bin", "omamobile-set")
ID = "lock.hide_text"


def ok(cond, what):
    if not cond:
        sys.exit("not ok - lock text: " + what)


read = {}
for n in ("0023", "0027"):
    text = open(glob.glob(os.path.join(PKG, "patches", n + "-*.patch"))[0]).read()
    read[n] = set(re.findall(r'^\+.*"(/\.local/state/omarchy/toggles/lock-hide[a-z-]*)"', text, re.M))
flags = read["0023"] | read["0027"]
ok(len(flags) == 1 and read["0023"], "the lock reads one flag (%s)" % read)

with tempfile.TemporaryDirectory() as d:
    schema = d + "/schema"
    os.makedirs(schema)
    os.makedirs(d + "/home")
    with open(schema + "/50-lock.toml", "w") as f:
        f.write(open(os.path.join(PKG, "settings.d", "50-lock.toml")).read())
    env = {"PATH": "/usr/bin", "HOME": d + "/home", "USER": "tester", "OMAMOBILE_SETTINGS_TEST": "1", "OMAMOBILE_SETTINGS_SCHEMA_DIRS": schema,
           "OMAMOBILE_SETTINGS_TRUST_DIRS": schema, "OMAMOBILE_SETTINGS_REPO": d + "/repo", "OMAMOBILE_SETTINGS_STATE": d + "/state"}
    flag = d + "/home" + flags.pop()

    def oset(*a):
        r = subprocess.run([sys.executable, "-B", SET, *a], capture_output=True, text=True, env=env, timeout=60)
        return r.returncode, (r.stdout + r.stderr).strip()

    ok(not os.path.exists(flag), "off to begin with")
    for value, there in (("on", True), ("off", False), ("on", True)):
        rc, out = oset("set", ID, value)
        ok(rc == 0 and os.path.exists(flag) == there, "%s: the flag is %s (rc %d, %s)" % (value, "there" if there else "gone", rc, out[-300:]))
    os.remove(flag)  # changed with `omarchy toggle`
    rc, out = oset("restore")
    ok(rc == 0 and not os.path.exists(flag), "a session start leaves a choice made outside alone (rc %d, %s)" % (rc, out[-300:]))
print("ok - lock text: the setting makes and removes the flag the lock reads")
