#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-dns and Tailscale: "always" must not depend on a command that failed, nor ask Tailscale's address over the
open network. Everything the program runs is faked here; nothing is changed outside a temporary folder."""
import importlib.machinery
import importlib.util
import json
import os
import sys
import tempfile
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
        self.accepts, self.up, self.set_works, self.prefs_work = True, True, True, True
        for name, fake in {"run": self.run_, "answers": lambda *a: True, "connectivity": lambda: "full", "connected": lambda: True,
                           "only_ipv6": lambda: False, "https_open": lambda *a: True, "notice": lambda *a: None}.items():
            p = mock.patch.object(self.dns, name, fake)
            p.start()
            self.addCleanup(p.stop)
        self.addCleanup(self.d.cleanup)

    def run_(self, *argv, timeout=15):
        if argv[:3] == ("tailscale", "debug", "prefs"):
            return (0, json.dumps({"CorpDNS": self.accepts, "WantRunning": self.up})) if self.prefs_work else (1, "")
        if argv[:2] == ("tailscale", "status"):
            return 0, json.dumps({"BackendState": "Running" if self.up else "Stopped", "MagicDNSSuffix": "tail1.ts.net"})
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

    def test_tailscale_switched_off_later(self):
        # without tailscale0, 100.100.100.100 is an address like any other: the question leaves over Wi-Fi, unencrypted
        self.always()
        self.assertTrue(os.path.exists(self.dns.DELEGATE))
        self.up = False
        self.dns.check()
        self.assertFalse(os.path.exists(self.dns.DELEGATE), "names of the owner's devices are asked over the open network")


unittest.main()
