#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""galadriel, review of 70fee2df: airplane mode switched on from elsewhere must not stay without a "Keep".
The set-up (fake backend, scratch repo) is settings-cli.py's own, up to its first test."""
import os, time
HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, "settings-cli.py")).read()
__file__ = os.path.join(HERE, "settings-cli.py")
exec(compile(src[:src.index("# --- schema\n")], "settings-cli.py (set-up)", "exec"))

ID = "radio.plane"
open(os.path.join(schema, "34-plane.toml"), "w").write(
    '["radio.plane"]\ntype = "bool"\nrisk = "lockout"\nenforce = false\nconfirm = "remote"\nmap = { on = "1", off = "0" }\n'
    'set = ["fake-backend", "set", "plane", "{value}"]\nget = ["fake-backend", "get", "plane"]\nget_path = "v"\n')
LATER = 2.5        # confirm_seconds is 1 here
def tap(v): return cli("set", ID, v, "--actor", "ui", check=0)
def fresh():
    tap("off"); time.sleep(LATER); assert stored("plane") == "0", stored("plane")

for who, env in (("ssh", {"SSH_CONNECTION": "a b c d"}), ("agent", {"CLAUDECODE": "1"}), ("cli", {})):
    fresh(); r = cli("set", ID, "on", env=env); time.sleep(LATER)
    ok('"pending": true' in r.stdout and stored("plane") == "0", f"set on by {who}, nobody answers: off again", r.stdout)

fresh(); tap("on"); tap("off")          # the last change in the journal is on -> off
cli("undo", ID, "--actor", "ssh"); time.sleep(LATER)
ok(stored("plane") == "0", "undo over ssh doesn't leave airplane mode on", stored("plane"))

fresh(); tap("on"); on = tip(); tap("off")
cli("rollback", "--to", on, "--actor", "ssh"); time.sleep(LATER)
ok(stored("plane") == "0", "rollback over ssh doesn't leave airplane mode on", stored("plane"))

H = {"OMAMOBILE_SETTINGS_HEALTHY_S": "0"}
fresh(); tap("on"); cli("restore", env=H); cli("tick", env=H); good = git("tag", "-l", "good/*").split()
assert good and git("rev-parse", good[-1] + "^{commit}").strip() == tip(), "no good tag was made: this test says nothing"
tap("off")      # ten good minutes on a plane make this the state to go back to
for _ in range(3): cli("restore")
time.sleep(LATER)
ok(stored("plane") == "0", "three bad session starts don't switch airplane mode on by themselves", stored("plane"))

fresh(); tap("on"); cli("set", ID, "off", "--actor", "ssh"); tap("off"); time.sleep(LATER)
ok(stored("plane") == "0", "a tap answers a question left open by ssh: off stays off", stored("plane"))
print(f"{n - fails} of {n} passed"); shutil.rmtree(tmp, ignore_errors=True); sys.exit(fails > 0)
