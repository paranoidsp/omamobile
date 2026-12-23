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
def later():       # until no question is open: confirm_seconds is 1 here, but a busy machine takes longer to act on it
    time.sleep(1.5)
    for _ in range(100):
        if not (os.path.isdir(os.path.join(state, "pending")) and os.listdir(os.path.join(state, "pending"))): break
        time.sleep(.25)
    time.sleep(.5)
def tap(v): return cli("set", ID, v, "--actor", "ui", check=0)
def fresh():
    tap("off"); later(); assert stored("plane") == "0", stored("plane")

for who, env in (("ssh", {"SSH_CONNECTION": "a b c d"}), ("agent", {"CLAUDECODE": "1"}), ("cli", {})):
    fresh(); r = cli("set", ID, "on", env=env); later()
    ok('"pending": true' in r.stdout and stored("plane") == "0", f"set on by {who}, nobody answers: off again", r.stdout)

fresh(); tap("on"); tap("off")          # the last change in the journal is on -> off
cli("undo", ID, "--actor", "ssh"); later()
ok(stored("plane") == "0", "undo over ssh doesn't leave airplane mode on", stored("plane"))

fresh(); tap("on"); on = tip(); tap("off")
cli("rollback", "--to", on, "--actor", "ssh"); later()
ok(stored("plane") == "0", "rollback over ssh doesn't leave airplane mode on", stored("plane"))

H = {"OMAMOBILE_SETTINGS_HEALTHY_S": "0"}
fresh(); tap("on"); cli("restore", env=H); cli("tick", env=H); good = git("tag", "-l", "good/*").split()
assert good and git("rev-parse", good[-1] + "^{commit}").strip() == tip(), "no good tag was made: this test says nothing"
tap("off")      # ten good minutes on a plane make this the state to go back to
for _ in range(3): cli("restore")
later()
ok(stored("plane") == "0", "three bad session starts don't switch airplane mode on by themselves", stored("plane"))

fresh(); tap("on"); cli("set", ID, "off", "--actor", "ssh"); tap("off"); later()
ok(stored("plane") == "0", "a tap answers a question left open by ssh: off stays off", stored("plane"))

# legolas: the edges of the fix
fresh(); tap("on"); cli("set", ID, "off", "--actor", "ssh"); tap("on")
ok(stored("plane") == "1", "a tap back to what the journal has works at once", stored("plane"))
cli("set", ID, "off", "--actor", "ssh"); r = cli("set", ID, "off", "--actor", "ssh"); later()
ok(stored("plane") == "1", "ssh saying it twice is no answer: back on", r.stdout + stored("plane"))
fresh(); tap("on"); open(os.path.join(fake, "plane"), "w").write("0\n")    # the journal says on, a tile switched it off
cli("set", ID, "on", "--actor", "ssh"); r = cli("set", ID, "on", "--actor", "ssh"); later()
ok(stored("plane") == "0", "the same when the journal has it already", r.stdout + stored("plane"))
fresh(); tap("on"); tap("off")
r = cli("undo", ID, "--actor", "ssh"); live = stored("plane"); cli("confirm", ID); later()
ok('"pending": true' in r.stdout and live == "1" and stored("plane") == "1" and val(ID) is True, "undo over ssh, kept: on", r.stdout)
fresh(); tap("on"); cli("set", "audio.volume", "20"); both = tip(); tap("off"); cli("set", "audio.volume", "30")
cli("rollback", "--to", both, "--actor", "ui")
ok(stored("plane") == "1" and stored("vol") == "20", "a rollback in Settings puts airplane mode back too")
tap("off"); cli("set", "audio.volume", "30"); cli("rollback", "--to", both, "--actor", "ui"); tap("off")
r = cli("undo", ID, "--actor", "ui")
ok("pending" not in r.stdout and stored("plane") == "1", "undo in Settings: no question", r.stdout)
tap("off"); cli("set", "audio.volume", "30"); cli("rollback", "--to", both, "--actor", "ui"); roll = tip()
tap("off"); cli("rollback", "--to", both, "--actor", "ui")
r = cli("revert", roll, "--actor", "ssh"); later()
ok(stored("vol") == "30" and stored("plane") == "1" and "stays as it is" in r.stderr,
   "a change of several taken back over ssh: the others go back, airplane mode stays", r.stdout + r.stderr)
print(f"{n - fails} of {n} passed"); shutil.rmtree(tmp, ignore_errors=True); sys.exit(fails > 0)
