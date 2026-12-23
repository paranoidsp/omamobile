#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Review of the share sheet: where a shared text is left behind, and files that go with their place or not at all."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../bin/omamobile-share")
SECRET = "made-up-Pa55word"


class Share(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.d = d.name
        env = mock.patch.dict(os.environ, HOME=self.d, XDG_RUNTIME_DIR=self.d + "/run", XDG_CACHE_HOME=self.d + "/cache", XDG_STATE_HOME=self.d + "/state")
        env.start()
        self.addCleanup(env.stop)
        sys.dont_write_bytecode = True
        loader = importlib.machinery.SourceFileLoader("share", BIN)
        self.s = importlib.util.module_from_spec(importlib.util.spec_from_loader("share", loader))
        loader.exec_module(self.s)
        self.calls = []
        for name, fake in {"unlocked": lambda: True, "tailscale_status": dict}.items():
            p = mock.patch.object(self.s, name, fake)
            p.start()
            self.addCleanup(p.stop)

    def fake_run(self, argv, **k):
        self.calls.append(argv)
        return subprocess.CompletedProcess(argv, 0, "", "")

    def test_the_text_is_on_no_command_line(self):
        # every program of every user can read a command line; the clipboard page passes a number for that reason
        with mock.patch.object(self.s.subprocess, "run", self.fake_run):
            self.s.show([], SECRET)
        self.assertTrue(self.calls)
        self.assertNotIn(SECRET, json.dumps(self.calls))

    def test_the_text_is_not_kept_after_it_was_shared(self):
        with mock.patch.object(self.s.subprocess, "run", self.fake_run):
            self.s.show([], SECRET)
            with open(self.s.job_file()) as f:
                job = json.load(f)["id"]
            self.s.do(job, "copy")
        left = ""
        if os.path.exists(self.s.job_file()):
            with open(self.s.job_file()) as f:
                left = f.read()
        self.assertNotIn(SECRET, left)

    @unittest.skipUnless(shutil.which("magick"), "no ImageMagick")
    def test_two_pictures_with_one_name(self):
        a, b = self.d + "/x.jpg", self.d + "/x.webp"
        subprocess.run(["magick", "-size", "8x8", "xc:red", a], check=True)
        subprocess.run(["magick", "-size", "9x9", "xc:blue", b], check=True)
        folder = tempfile.mkdtemp(dir=self.d)
        out = [self.s.clean(p, folder) for p in (a, b)]
        self.assertEqual(len(set(out)), 2, "the second picture took the place of the first")

    def test_raw_photos_are_pictures(self):
        # a raw photo is a TIFF inside; as a "file" it goes with its place, and the sheet doesn't say so
        for name in "photo.dng", "photo":
            p = os.path.join(self.d, name)
            with open(p, "wb") as f:
                f.write(b"II*\0\x08\0\0\0" + bytes(64))
            self.assertEqual(self.s.kind_of(p), "picture", name)


if __name__ == "__main__":
    unittest.main()
