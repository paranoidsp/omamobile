#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-dns and Tailscale: "always" must not depend on a command that failed, nor ask Tailscale's address over the
open network. Everything the program runs is faked here; nothing is changed outside a temporary folder."""
import importlib.machinery
import importlib.util
import json
import os
import signal
import sys
import tempfile
import time
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True


class Tailscale(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        with mock.patch.dict(os.environ, OMAMOBILE_DNS_PREFIX=self.d.name):
            loader = importlib.machinery.SourceFileLoader("dns", HERE + "/../bin/omamobile-dns")
            self.dns = importlib.util.module_from_spec(importlib.util.spec_from_loader("dns", loader))
            loader.exec_module(self.dns)
        os.makedirs(self.d.name + "/run")
        self.index, self.bound, self.started, self.fakes = 4, None, [], {}
        self.accepts, self.up, self.set_works, self.prefs_work = True, True, True, True
        for name, fake in {"run": self.run_, "answers": lambda *a: True, "connectivity": lambda: "full", "connected": lambda: True,
                           "interface_number": lambda: str(self.index),
                           "only_ipv6": lambda: False, "https_open": lambda *a: True, "notice": lambda *a: None,
                           "listening": lambda: self.started.append(os.path.exists(self.dns.PROXY))}.items():
            p = mock.patch.object(self.dns, name, fake)
            p.start()
            self.fakes[name] = p
            self.addCleanup(p.stop)
        self.addCleanup(self.d.cleanup)

    def run_(self, *argv, timeout=15):
        if argv[:3] == ("tailscale", "debug", "prefs"):
            return (0, json.dumps({"CorpDNS": self.accepts, "WantRunning": self.up})) if self.prefs_work else (1, "")
        if argv[:2] == ("tailscale", "status"):
            return 0, json.dumps({"BackendState": "Running" if self.up else "Stopped", "MagicDNSSuffix": "tail1.ts.net"})
        if argv == ("resolvectl", "domain", "tailscale0"):
            return 0, "Link 4 (tailscale0): tail1.ts.net" + (" ~." if self.accepts and self.up else "")
        if argv[:2] == ("systemctl", "reload") and os.path.exists(self.dns.DELEGATE):
            self.bound = self.index     # resolved turns "%tailscale0" into the interface's number when it reads the file
        if argv[:2] == ("tailscale", "set"):
            if not self.set_works:
                return 1, ""
            self.accepts = argv[2].endswith("true")
        return 0, ""

    def always(self):
        self.dns.put("provider", "quad9")
        self.dns.put("encryption", "always")

    def test_normally(self):
        self.always()
        self.assertFalse(self.accepts)
        self.assertEqual(self.dns.load()["encryption"], "always")

    def test_always_is_not_kept_while_tailscale_still_answers_everything(self):
        for what in ("set_works", "prefs_work"):
            with self.subTest(what):
                self.setUp()
                setattr(self, what, False)
                try:
                    self.always()
                except self.dns.Refused:
                    pass
                self.assertFalse(self.accepts and self.dns.load()["encryption"] == "always",
                                 "Settings says always, but every name goes to Tailscale's server")

    def test_without_tailscale(self):
        self.up = self.prefs_work = False
        self.always()
        self.assertEqual(self.dns.load()["encryption"], "always")

    def test_it_comes_back(self):
        self.always()
        self.up = False
        self.dns.check()
        self.up = True
        self.dns.check()
        with open(self.dns.DELEGATE) as f:
            self.assertIn("100.100.100.100%tailscale0", f.read())

    def test_a_network_that_answers_byte_by_byte(self):
        with mock.patch.object(self.dns, "ask_networks", lambda: time.sleep(30)), \
                mock.patch.object(self.dns.signal, "alarm", lambda s: signal.setitimer(signal.ITIMER_REAL, s / 100)):
            self.assertEqual(self.dns.network_says(), "online")

    def test_removed_while_never_used(self):
        with mock.patch.object(self.dns, "omarchy", lambda: self.fail("the desktop's own choice isn't ours to reset")):
            self.dns.main(["remove"])

    def test_tailscale_switched_off_later(self):
        # without tailscale0, 100.100.100.100 is an address like any other: the question leaves over Wi-Fi, unencrypted
        self.always()
        self.assertTrue(os.path.exists(self.dns.DELEGATE))
        self.up = False
        self.dns.check()
        self.assertFalse(os.path.exists(self.dns.DELEGATE), "names of the owner's devices are asked over the open network")

    def test_a_new_tailscale0_after_a_restart(self):
        # the file is still there from before: resolved read it when there was no tailscale0 yet, and dropped the server
        self.always()
        self.assertEqual(self.bound, 4)
        self.index, self.bound = 7, None
        self.dns.check(joined=True)
        self.assertEqual(self.bound, 7, "resolved has no server for the names of the owner's devices")

    def test_the_same_number_after_a_restart(self):
        self.assertTrue(self.dns.DELEGATE.startswith(self.d.name + "/run/"), "gone with the restart, so it is written and read again")

    def test_tailscale_still_starting(self):
        self.always()
        os.remove(self.dns.DELEGATE)
        real, states = self.run_, ["Starting", "Running"]

        def starting(*argv, timeout=15):
            if argv[:2] == ("tailscale", "status") and len(states) > 1:
                return 0, json.dumps({"BackendState": states.pop(0)})
            return real(*argv, timeout=timeout)
        with mock.patch.object(self.dns, "run", starting):
            self.dns.check()
        self.assertTrue(os.path.exists(self.dns.DELEGATE))

    def test_settings_during_a_check(self):
        # a check waits for Tailscale to start and holds the lock: Settings gets a reason, not its own time limit
        with self.dns.alone(), mock.patch.object(self.dns, "run") as run, mock.patch.object(self.dns.sys, "stderr"):
            began = time.monotonic()
            self.assertEqual(self.dns.main(["root", "provider", "quad9"]), 1)
            self.assertLess(time.monotonic() - began, 7)
        self.assertIn("just starting", run.call_args_list[-1].args[-1])
        self.assertEqual(self.dns.main(["root", "provider", "quad9"]), 0)

    def test_the_look_every_three_minutes(self):
        self.always()
        started = []
        with mock.patch.object(self.dns, "run", lambda *a, **k: started.append(a) or (0, "")):
            self.dns.main(["tick"])
            self.assertFalse(started, "names are answered: nothing else runs")
            with mock.patch.object(self.dns, "answers", lambda *a: False):
                self.dns.main(["tick"])
                self.assertEqual(started.pop()[-1], "omamobile-dns-check.service")
                with mock.patch.object(self.dns, "connected", lambda: False):
                    self.dns.main(["tick"])
                    self.assertFalse(started, "without a network there is nothing to check")
                self.dns.write(self.dns.PAUSED, json.dumps({"why": "login"}))
                self.dns.main(["tick"])
                self.assertFalse(started, "a pause has its own times")
                self.dns.write(self.dns.PAUSED, json.dumps({"why": "names", "next": self.dns.now_s() + 60}))
                self.dns.main(["tick"])
                self.assertFalse(started, "not due yet")
                self.dns.write(self.dns.PAUSED, json.dumps({"why": "names", "next": self.dns.now_s() - 1}))
                self.dns.main(["tick"])
                self.assertEqual(started.pop()[-1], "omamobile-dns-check.service", "a missed try leaves it paused for good")

    def test_a_line_that_freezes_for_five_seconds(self):
        real = importlib.machinery.SourceFileLoader("dns2", HERE + "/../bin/omamobile-dns")
        dns = importlib.util.module_from_spec(importlib.util.spec_from_loader("dns2", real))
        real.exec_module(dns)
        for freeze, through in ((5, True), (60, False)):
            clock = [0.0]

            def asked(port, wait=3):
                clock[0] += 2           # dnsproxy's own time limit
                return clock[0] > freeze
            with mock.patch.object(dns, "asked", asked), mock.patch.object(dns, "listening", lambda *a: True), \
                    mock.patch.object(dns.subprocess, "Popen"), mock.patch.object(dns.time, "monotonic", lambda: clock[0]), \
                    mock.patch.object(dns.time, "sleep", lambda s: clock.__setitem__(0, clock[0] + s)):
                self.assertEqual(dns.https_open(["https://dns.quad9.net/dns-query"]), through)
            self.assertLess(clock[0], 9, "Settings gives the whole change 20 s")

    def test_only_tailscale_is_no_network(self):
        real = self.fakes["connected"].temp_original
        for state, yes in (("connected", True), ("connected (site only)", True), ("connected (local only)", False), ("disconnected", False)):
            with mock.patch.object(self.dns, "run", lambda *a, state=state: (0, state + "\n")):
                self.assertEqual(real(), yes, state)

    def test_dnsproxy_after_a_restart(self):
        # resolved starts before sysinit.target: a unit with the usual order can't come before it, systemd then drops one of the two
        with open(HERE + "/../systemd/omamobile-dns-proxy.service") as f:
            self.assertNotIn("Before=", f.read())
        self.always()
        ran = []
        real = self.run_
        with mock.patch.object(self.dns, "run", lambda *a, **k: ran.append(a) or real(*a, **k)):
            self.dns.check()
        self.assertIn(("systemctl", "start", self.dns.UNIT), ran, "it isn't running, and nothing starts it")

    def test_put_back_as_it_was(self):
        # "when possible" ran without encryption: the old choice comes back at once, without the long look for HTTPS
        self.dns.put("provider", "quad9")
        self.dns.put("encryption", "possible")
        self.dns.settle("plain")
        looked = []
        with mock.patch.object(self.dns, "answers", lambda *a: False), mock.patch.object(self.dns, "https_open", lambda *a: looked.append(1)):
            self.assertRaises(self.dns.Refused, self.dns.put, "provider", "cloudflare")
        self.assertEqual(len(looked), 1)
        self.assertFalse(self.dns.encrypted_now())
        self.assertEqual(self.dns.load()["provider"], "quad9")

    def test_one_lost_packet(self):
        # the network's own server is asked over UDP: one lost answer isn't "no internet"
        self.always()
        replies = ["", "online"]
        with mock.patch.object(self.dns, "answers", lambda *a: False), mock.patch.dict(os.environ, OMAMOBILE_DNS_WAIT="0"), \
                mock.patch.object(self.dns, "network_says", lambda: replies.pop(0)):
            self.dns.check()
        self.assertEqual(self.dns.read_json(self.dns.PAUSED).get("why"), "blocked")

    def test_dnsproxy_takes_questions_before_it_is_asked(self):
        with mock.patch.object(self.dns, "answers", lambda *a: self.dns.connectivity() == "full" and (not self.dns.encrypted_now() or bool(self.started))):
            self.always()
        self.assertTrue(self.started)

    def test_the_timer_in_any_time_zone(self):
        with mock.patch.object(self.dns, "run") as run, mock.patch.object(self.dns.time, "time", lambda: 0):
            self.dns.look_again(600)
        self.assertIn("--on-calendar=1970-01-01 00:10:00 UTC", run.call_args_list[-1].args)

    def test_the_ten_minutes_end_although_tailscale_holds_on(self):
        self.always()
        self.dns.write(self.dns.PAUSED, json.dumps({"why": "login", "networks": [], "until": 0}))
        self.dns.turn_off()
        self.accepts, self.set_works = True, False
        self.dns.check()
        self.assertTrue(self.dns.is_on(), "the network's own server stays in use")


unittest.main()
