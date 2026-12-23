#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Galadriel's review, 2026-12-23: can mobile data or Tailscale's name service stay off after a Wi-Fi login (77e7cd67)?
Uses the made-up nmcli and tailscale of wifi-login.py; `noup` = NetworkManager refuses to bring mobile data up."""
import json, os, signal, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-wifi-login")
text = open(os.path.join(HERE, "wifi-login.py")).read()
STUB = text.split('STUB = r"""', 1)[1].split('"""', 1)[0].replace(
    'elif "connection up" in a: put("data", True)', 'elif "connection up" in a:\n        if has("noup"): sys.exit(4)\n        put("data", True)')
assert "noup" in STUB
bad = 0


def check(what, good, more=""):
    global bad
    bad += not good
    print("%s - %s%s" % ("ok" if good else "not ok", what, "" if good else ": %s" % (more,)))


class Phone:
    def __init__(self, *files, state=None):
        self.tmp = tempfile.TemporaryDirectory()
        self.d = d = self.tmp.name
        os.mkdir(d + "/bin")
        for n in ("nmcli", "tailscale", "sudo", "omarchy-dns", "omarchy-launch-browser", "notify-send"):
            with open(d + "/bin/" + n, "w") as f:
                f.write(STUB)
            os.chmod(d + "/bin/" + n, 0o755)
        for n in ("calls", *files):
            open(d + "/" + n, "w").close()
        if state is not None:
            os.makedirs(d + "/state/omamobile")
            with open(self.file, "w") as f:
                json.dump(state, f)
        self.env = dict(os.environ, T=d, PATH=d + "/bin:" + os.environ["PATH"], XDG_STATE_HOME=d + "/state", XDG_RUNTIME_DIR=d, OMAMOBILE_WIFI_LOGIN_WAIT="4")

    @property
    def file(self):
        return self.d + "/state/omamobile/wifi-login.json"

    def has(self, f):
        return os.path.exists(self.d + "/" + f)

    def saved(self):
        return json.load(open(self.file)) if os.path.exists(self.file) else {}

    def start(self, arg):
        return subprocess.Popen([sys.executable, "-B", TOOL, arg], env=self.env)

    def run(self, arg):
        return self.start(arg).wait(60)

    def said(self):
        return "\n".join(x for x in open(self.d + "/calls").read().splitlines() if x.startswith("notify-send"))


# W1: Tailscale's name service couldn't be put back after the last login. Another login must not forget that: the setting
# outlives a restart of the phone, so nothing would ever switch it on again.
p = Phone("wifi", "works", "noright", state={"tailscale": True})
p.run("open")
check("a second login remembers what the first couldn't put back", p.saved().get("tailscale"), "saved: %s" % p.saved())
os.remove(p.d + "/noright")
p.run("restore")
check("... and it comes back once it can", p.has("names"), "off for good")

# W2: NetworkManager refuses to bring mobile data up (no coverage in the hotel's cellar, the modem is restarting)
p = Phone("wifi", "data", "works", "noup")
p.run("open")
check("mobile data that didn't come back is remembered", p.saved().get("data") == "d-1", "saved: %s" % p.saved())
check("... and nobody says it is back on", "is back on" not in p.said(), p.said())

# W3: killed hard during the login, the phone stays on. Here only what is left behind; see the review for who picks it up.
p = Phone("wifi", "data", "names")
q = p.start("open")
for _ in range(100):
    if p.has("page"):
        break
    time.sleep(.1)
q.send_signal(signal.SIGKILL)
q.wait()
check("killed: what to put back is still written down", p.saved() == {"data": "d-1", "tailscale": True}, p.saved())
p.run("restore")
check("... and restore puts it back", p.has("data") and p.has("names"))

# W4: 10 minutes are 10 minutes, also when the phone sleeps in between
src = open(TOOL).read()
check("the wait counts sleep too", "CLOCK_BOOTTIME" in src or "time.time()" in src, "time.monotonic() stands still while the phone sleeps")

# (arwen) the owner's "off" while a restore is bringing mobile data up; a connection that no longer exists; a tap during a restore
slow = STUB.replace('        put("data", True)', '        time.sleep(2); put("data", True)')
assert slow != STUB
keep, STUB = STUB, slow
p = Phone("wifi", state={"data": "d-1"})
q = p.start("restore")
time.sleep(1)
p.run("data-off")
q.wait()
check("turned off by hand during a restore: it stays off", not p.has("data") and not p.saved(), p.saved())
p = Phone("wifi", "works", state={"data": "d-1"})
q = p.start("restore")
time.sleep(.7)
p.run("open")
q.wait()
check("a tap during a restore still runs the whole login", p.has("page") and p.has("data") and "The login worked" in p.said(), p.said())
STUB = keep
p = Phone("noup", "gone", state={"data": "d-1"})
p.run("restore")
check("a deleted connection isn't tried for ever", not p.saved(), p.saved())
sys.exit(bad > 0)
