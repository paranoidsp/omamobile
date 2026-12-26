#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""bin/omamobile-tailscale against a fake tailscale: what the tile is told, and that only connect, disconnect and the
exit node are ever asked for. The real one is never run."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent.parent
FAKE = '''#!/bin/sh
echo "$*" >>"$T/log"
case $1 in
  status) [ -e "$T/status" ] && cat "$T/status"; [ -e "$T/status" ] ;;
  up) [ -e "$T/hang" ] && exec sleep 60; exit $(cat "$T/rc" 2>/dev/null || echo 0) ;;
  *) exit $(cat "$T/rc" 2>/dev/null || echo 0) ;;
esac
'''


def node(name, ip, **more):
    return dict({"HostName": name, "DNSName": name + ".example.ts.net.", "TailscaleIPs": [ip, "fd7a::1"], "Online": True}, **more)


class Tailscale(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.t = Path(self.dir.name)
        (self.t / "tailscale").write_text(FAKE)
        (self.t / "tailscale").chmod(0o755)

    def tearDown(self):
        self.dir.cleanup()

    def status(self, backend="Running", me=None, peers=(), **more):
        d = {"BackendState": backend, "AuthURL": "https://login.example/secret", "Self": me or node("phone", "100.64.0.1"),
             "Peer": {str(i): p for i, p in enumerate(peers)} or None}
        (self.t / "status").write_text(json.dumps(dict(d, **more)))

    def run_it(self, *argv, program=None):
        env = dict(os.environ, T=str(self.t), OMAMOBILE_TAILSCALE=program or str(self.t / "tailscale"))
        return subprocess.run([sys.executable, "-I", str(HERE / "bin/omamobile-tailscale"), *argv], env=env, capture_output=True, text=True, timeout=30)

    def state(self, **kw):
        r = self.run_it("state", **kw)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def asked(self):
        log = self.t / "log"
        return [l for l in log.read_text().splitlines() if not l.startswith("status")] if log.exists() else []

    def test_states(self):
        self.assertEqual(self.state(program="/nonexistent")["state"], "missing")
        self.assertEqual(self.state()["state"], "service")
        for backend, want in (("Running", "on"), ("Stopped", "off"), ("Starting", "connecting"), ("NoState", "connecting"),
                              ("NeedsLogin", "login"), ("NeedsMachineAuth", "approval")):
            self.status(backend)
            self.assertEqual(self.state()["state"], want, backend)
        self.status(me=node("phone", "100.64.0.1", Online=False))
        self.assertEqual(self.state()["state"], "connecting", "running without a connection is not on")

    def test_the_sign_in_link_goes_nowhere(self):
        for backend in ("NeedsLogin", "Running", "Stopped"):
            self.status(backend)
            self.assertNotIn("login.example", self.run_it("state").stdout)

    def test_devices_and_exits(self):
        self.status(peers=[node("zed", "100.64.0.4", Online=False), node("Home", "100.64.0.2", ExitNodeOption=True), node("old", "100.64.0.5", Online=False, Expired=True),
                           node("friend", "100.64.0.8", ShareeNode=True), node("se-1", "100.64.0.9", DNSName="se-1.mullvad.ts.net.", ExitNodeOption=True)])
        s = self.state()
        self.assertEqual((s["name"], s["ip"], s["exit"]), ("phone", "100.64.0.1", ""))
        self.assertEqual([d["name"] for d in s["devices"]], ["Home", "zed", "old"])
        self.assertEqual([e["ip"] for e in s["exits"]], ["100.64.0.2", "100.64.0.9"])

    def test_the_exit_node_in_use(self):
        self.status(peers=[node("home", "100.64.0.2", Online=False, ExitNode=True)], ExitNodeStatus={"ID": "n1"})
        self.assertEqual(self.state()["exit"], "home")
        self.status(ExitNodeStatus={"ID": "gone"})
        self.assertEqual(self.state()["exit"], "unknown", "an exit node that is no longer there is still said")

    def test_switch(self):
        self.status("Stopped")
        self.assertEqual(self.run_it("switch", "on").returncode, 0)
        self.assertEqual(self.run_it("switch", "off").returncode, 0)
        self.assertEqual(self.asked(), ["up", "down"])

    def test_on_never_starts_a_sign_in(self):
        self.status("NeedsLogin")
        self.assertEqual(self.run_it("switch", "on").returncode, 1)
        (self.t / "status").unlink()
        self.assertEqual(self.run_it("switch", "on").returncode, 1)
        self.assertEqual(self.asked(), [])

    def test_on_without_internet_is_still_on(self):
        self.status("Stopped")
        (self.t / "hang").touch()
        self.assertEqual(self.run_it("switch", "on").returncode, 0)

    def test_a_refusal_is_a_failure(self):
        self.status(peers=[node("home", "100.64.0.2", ExitNodeOption=True)])
        (self.t / "rc").write_text("1")
        for argv in (("switch", "on"), ("switch", "off"), ("exit", "none"), ("exit", "100.64.0.2")):
            self.assertEqual(self.run_it(*argv).returncode, 1, argv)

    def test_exit(self):
        self.status(peers=[node("home", "100.64.0.2", ExitNodeOption=True), node("tv", "100.64.0.3")])
        self.assertEqual(self.run_it("exit", "100.64.0.2").returncode, 0)
        self.assertEqual(self.run_it("exit", "none").returncode, 0)
        self.assertEqual(self.asked(), ["set --exit-node=100.64.0.2 --exit-node-allow-lan-access=true", "set --exit-node="])
        for bad in ("100.64.0.3", "100.64.0.77", "100.1", "home", "--operator=x"):
            self.assertNotEqual(self.run_it("exit", bad).returncode, 0, bad)
        self.assertEqual(len(self.asked()), 2)

    def test_nothing_else_is_offered(self):
        for argv in ((), ("logout",), ("login",), ("switch",), ("switch", "maybe"), ("up",), ("exit",)):
            self.assertEqual(self.run_it(*argv).returncode, 2, argv)
        self.assertEqual(self.asked(), [])

    def test_root_actions(self):
        rows = [l.split() for l in (HERE / "settings-root.d/60-tailscale.conf").read_text().splitlines() if l and l[0] != "#"]
        rx = {r[0]: r[1] for r in rows}
        self.assertEqual({r[0]: r[2:] for r in rows}, {"tailscale": ["/usr/bin/omamobile-tailscale", "switch", "{value}"],
                                                       "tailscale_exit": ["/usr/bin/omamobile-tailscale", "exit", "{value}"],
                                                       "tailscale_service": ["/usr/bin/systemctl", "--no-block", "{value}", "tailscaled.service"]})
        ok = lambda name, v: bool(re.fullmatch(rx[name], v))
        self.assertTrue(ok("tailscale", "on") and ok("tailscale", "off") and ok("tailscale_exit", "none") and ok("tailscale_exit", "100.127.255.254"))
        self.assertTrue(ok("tailscale_service", "start") and ok("tailscale_service", "stop"))
        self.assertFalse(ok("tailscale_service", "restart") or ok("tailscale_service", "mask"))
        self.assertFalse(ok("tailscale", "logout") or ok("tailscale_exit", "10.0.0.1") or ok("tailscale_exit", "home"))


if __name__ == "__main__":
    unittest.main()
