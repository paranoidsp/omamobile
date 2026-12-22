#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# app/PatternModel.js is the lock's own (omamobile-omarchy patch 0053), vendored so a pattern drawn in Settings is the
# digits the lock sees. This fails when the two drift: copy the patch's file over app/PatternModel.js.
import glob, os, sys
here = os.path.dirname(os.path.abspath(__file__))
patches = glob.glob(os.path.join(here, "../../omamobile-omarchy/patches/*-lock-a-swipe-pattern*.patch"))
if not patches:
    print("ok - pattern model sync # SKIP omamobile-omarchy patch not beside this package")
    sys.exit(0)
lines = open(patches[0]).read().split("\n")
i = next(k for k, l in enumerate(lines) if l.endswith("/shell/plugins/lock/PatternModel.js") and l.startswith("+++"))
j = next(k for k in range(i, len(lines)) if lines[k].startswith("@@"))
out = []
for l in lines[j + 1:]:
    if not l.startswith("+"):
        break
    out.append(l[1:])
want = "\n".join(out) + "\n"
have = open(os.path.join(here, "../app/PatternModel.js")).read()
if have != want:
    print("not ok - app/PatternModel.js differs from the lock's (patch %s)" % os.path.basename(patches[0]))
    sys.exit(1)
print("ok - app/PatternModel.js is the lock's own")
