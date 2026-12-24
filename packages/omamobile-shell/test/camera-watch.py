#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-camera-watch over a made-up /sys, /proc and /dev: files stand in for the camera nodes."""
import json, os, queue, subprocess, sys, tempfile, threading
from pathlib import Path

prog = Path(__file__).resolve().parent.parent / "bin/omamobile-camera-watch"
with tempfile.TemporaryDirectory() as t:
    t = Path(t)
    v4l, power, dev = t / "sys/class/video4linux", t / "sys/bus/i2c/devices/4-001a/power", t / "dev"
    for name, text in (("video0", "msm_vfe0_rdi0"), ("video9", "Venus Decoder"), ("v4l-subdev3", "imx586 4-001a"), ("v4l-subdev4", "ak7375 4-000c")):
        (v4l / name).mkdir(parents=True)
        (v4l / name / "name").write_text(text + "\n")
    power.mkdir(parents=True), dev.mkdir()
    state = power / "runtime_status"
    state.write_text("suspended\n"), (dev / "video0").touch(), (dev / "video9").touch()

    def process(pid, exe, node):
        (t / "proc" / pid / "fd").mkdir(parents=True)
        os.symlink("/usr/bin/" + exe, t / "proc" / pid / "exe")
        os.symlink(dev / node, t / "proc" / pid / "fd/5")
    process("10", "wireplumber", "video0")
    process("11", "mpv", "video9")

    env = dict(os.environ, OMAMOBILE_CAMERA_SYS=str(t / "sys"), OMAMOBILE_CAMERA_PROC=str(t / "proc"), OMAMOBILE_CAMERA_DEV=str(dev))
    p = subprocess.Popen([sys.executable, "-B", str(prog)], env=env, stdout=subprocess.PIPE, text=True)
    lines = queue.Queue()
    threading.Thread(target=lambda: [lines.put(line) for line in p.stdout], daemon=True).start()

    def said(want, what):
        got = json.loads(lines.get(timeout=20))["camera"]
        assert got == want, "%s: %s, not %s" % (what, got, want)

    def quiet(what):
        try:
            raise AssertionError("%s: %s" % (what, lines.get(timeout=2.5)))
        except queue.Empty:
            pass
    try:
        said([], "PipeWire holds the nodes all the time")
        process("12", "omacam", "video0")
        node = open(dev / "video0")
        quiet("held, but no picture is taken")
        state.write_text("active\n")
        said(["omacam"], "the sensor runs")
        state.write_text("suspended\n")
        said([], "the app went to the background")
        state.write_text("active\n")
        said(["omacam"], "and came back")
        os.unlink(t / "proc/12/fd/5"), state.write_text("suspended\n"), node.close()
        said([], "the app ended")
    finally:
        p.kill()
        p.wait()
print("ok - omamobile-camera-watch")
