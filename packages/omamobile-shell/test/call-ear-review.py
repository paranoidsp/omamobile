#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""galadriel, 2026-12-23: the panel stays off although Hyprland says it is on (it says so as soon as it is asked, also when the
panel then doesn't follow). Omarchy's real omarchy-brightness-display with a fake hyprctl. Usage: call-ear-review.py [that script]"""
import importlib.machinery
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
real = sys.argv[1] if len(sys.argv) > 1 else "/usr/share/omarchy/bin/omarchy-brightness-display"
sys.dont_write_bytecode = True
ld = importlib.machinery.SourceFileLoader("cp", os.path.join(HERE, "../bin/omamobile-call-proximity"))
cp = importlib.util.module_from_spec(importlib.util.spec_from_loader("cp", ld))
ld.exec_module(cp)
t = tempfile.mkdtemp()
os.environ.update(XDG_RUNTIME_DIR=t, PATH=t + ":" + os.environ["PATH"], T=t)
shutil.copy(real, t + "/omarchy-brightness-display")
# The panel (file "panel") follows an "enable" only from the second one on.
open(t + "/hyprctl", "w").write('''#!/bin/bash
case "$*" in
monitors*) echo "[{\\"name\\":\\"DSI-1\\",\\"focused\\":true,\\"disabled\\":false,\\"dpmsStatus\\":$(cat $T/says)}]" ;;
*disable*) echo false >$T/says; echo Off >$T/panel ;;
*enable*) echo true >$T/says; echo x >>$T/enables; (( $(wc -l <$T/enables) > 1 )) && echo On >$T/panel ;;
esac
exit 0
''')
open(t + "/omarchy-shell", "w").write("#!/bin/bash\nexit 0\n")
for f in ("hyprctl", "omarchy-shell", "omarchy-brightness-display"):
    os.chmod(t + "/" + f, 0o755)
open(t + "/says", "w").write("true")
open(t + "/panel", "w").write("On")
cp.find_touchscreen = lambda sysfs="/sys": None
now = [100.0]
b = cp.Blank(clock=lambda: now[0])


def dark():
    return open(t + "/panel").read().strip() != "On"


b.follow(True, dark())
assert dark(), "the test itself: near turns it off"
for _ in range(60):
    now[0] += 0.5
    b.follow(False, dark())
n = open(t + "/enables").read().count("x")
print("%s - away from the ear, the first switching on had no effect: the panel is %s after 30 s, Hyprland was asked %d time(s)" % (
    "not ok" if dark() else "ok", "dark" if dark() else "lit", n))
sys.exit(dark())
