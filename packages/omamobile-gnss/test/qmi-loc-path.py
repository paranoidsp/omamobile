#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The Qualcomm path from a LOC report to a client, with a made-up position:
the daemon writes its FIFO, the real bridge serves the socket. Also which
engine locks stop a session, and that nothing logs the position."""
import importlib.machinery
import importlib.util
import io
import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stderr
from pathlib import Path

sys.dont_write_bytecode = True
LIB = Path(__file__).resolve().parent.parent / "lib"
_l = importlib.machinery.SourceFileLoader("qmiloc", str(LIB / "omamobile-gnss-qmi-loc"))
q = importlib.util.module_from_spec(importlib.util.spec_from_loader("qmiloc", _l))
_l.exec_module(q)

LAT, LON = 12.345678, -98.765432  # a point in the Pacific


def u32(v):
    return struct.pack("<I", v)


def report(ms, fix=True):
    """An IND_POSITION as the modem sends it."""
    b = q.tlv(1, u32(0 if fix else 1)) + q.tlv(0x25, struct.pack("<Q", ms))
    if fix:
        b += (q.tlv(0x10, struct.pack("<d", LAT)) + q.tlv(0x11, struct.pack("<d", LON)) + q.tlv(0x23, u32(1))
              + q.tlv(0x24, struct.pack("<fff", 1.5, 0.8, 1.2)) + q.tlv(0x2C, bytes([4]) + struct.pack("<4H", 3, 7, 70, 305)))
    return 4, 1, q.IND_POSITION, q.parse_tlvs(b)


class Loc:
    """A LOC service that answers the lock question and accepts a session."""
    srv = (0, 1)

    def __init__(self, lock=None, clients=None):
        self.sent = []
        self.lock = (q.tlv(0x10, u32(lock)) if lock is not None else b"") + \
            (q.tlv(0x12, struct.pack("<Q", clients)) if clients is not None else b"")

    def call(self, msg, body=b"", ind=None, timeout=5.0):
        self.sent.append(msg)
        return {2: struct.pack("<HH", 0, 0)}, q.parse_tlvs(q.tlv(1, u32(0)) + self.lock)


class Path_(unittest.TestCase):
    def test_which_locks_stop_a_session(self):
        for name, lock, clients, usable in (
                ("none", 1, 0, True), ("no lock field", None, 0, True),
                ("OnePlus 7: network-started sessions only", 3, None, True),
                ("our own sessions", 2, None, False), ("all", 4, None, False),
                ("OnePlus 7T: other clients", None, 2, False), ("network-started and other clients", 3, 2, False)):
            loc = Loc(lock, clients)
            with redirect_stderr(io.StringIO()) as err:
                ok = q.Daemon("/nonexistent", False, False, sysblock="/nonexistent", loc=loc).engine_lock()
            self.assertEqual(ok, usable, name)
            self.assertEqual(loc.sent, [q.GET_ENGINE_LOCK], f"{name}: only the question is sent")
            self.assertEqual("is locked" in err.getvalue(), not usable, name)

    def test_report_to_client_and_nothing_logged(self):
        with tempfile.TemporaryDirectory() as t:
            fifo, err = f"{t}/nmea_out", io.StringIO()
            with redirect_stderr(err):
                d = q.Daemon(fifo, False, False, loc=Loc(1, 0))
                d.open_fifo()
                d.start_session()
            blog = open(f"{t}/bridge.log", "w+")
            bridge = subprocess.Popen([sys.executable, "-B", str(LIB / "omamobile-gnss-nmea"), "--fifo", fifo, "--run", t],
                                      stderr=blog)
            try:
                c = socket.socket(socket.AF_UNIX)
                end = time.monotonic() + 60
                while True:
                    try:
                        c.connect(f"{t}/nmea.sock")
                        break
                    except OSError:
                        self.assertIsNone(bridge.poll(), "the bridge ended")
                        self.assertLess(time.monotonic(), end, "no bridge socket")
                        time.sleep(0.05)
                c.settimeout(0.2)
                got, ms = b"", 1700000000000
                with redirect_stderr(err):
                    d.handle(report(ms, fix=False))
                    # GeoClue drops what came before it connected: keep reporting, as the modem does
                    while b"GNGSA,A,3" not in got and time.monotonic() < end:
                        ms += 1000
                        d.handle(report(ms))
                        try:
                            got += c.recv(65536)
                        except TimeoutError:
                            pass
                self.assertRegex(got, rb"\$GNGGA,[0-9.]+,1220\.7407,N,09845\.9259,W,1,04,0\.8,")
                self.assertRegex(got, rb"\$GNRMC,[0-9.]+,A,1220\.7407,N,09845\.9259,W,")
            finally:
                bridge.terminate()
                bridge.wait()
                os.close(d.fd)
            blog.seek(0)
            logs = err.getvalue() + blog.read()
            self.assertIn("first fix after", logs)
            for part in ("12.34", "98.76", "1220.7", "9845.9", "GNGGA", "GNRMC"):
                self.assertNotIn(part, logs)


if __name__ == "__main__":
    unittest.main()
