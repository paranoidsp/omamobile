#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Every setting the packages in this tree offer has something behind it: the commands it names are in one of the
packages (Omarchy's own are looked up where Omarchy is installed), the backend script knows the key, and a root action
is one the root helper takes. A setting without a backend would be a switch that does nothing. Reads files only."""
import glob
import os
import re
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
PACKAGES = os.path.dirname(PKG)
OMARCHY = "/usr/share/omarchy/bin"
# system programs a fragment may name; anything else in /usr/bin has to come from a package here
SYSTEM = {"test", "gsettings", "true"}
# in packages that are not built from this tree
ELSEWHERE = {"omamobile-keyboard-languages"}


def text(p):
    with open(p, errors="replace") as f:
        return f.read()


def entries(t, prefix=""):
    for k, v in t.items():
        if isinstance(v, dict):
            sid = f"{prefix}.{k}" if prefix else k
            if isinstance(v.get("type"), str):
                yield sid, v
            else:
                yield from entries(v, sid)


def in_tree(name):
    """A program NAME somewhere in the packages (bin/NAME, or a file an install script or PKGBUILD puts there)."""
    if any(os.path.basename(p) == name for d in ("bin", "libexec", "lib", "scripts", "") for p in glob.glob(os.path.join(PACKAGES, "*", d, name))):
        return True
    return any(name in text(p) for p in INSTALLERS)


INSTALLERS = glob.glob(os.path.join(PACKAGES, "*", "install")) + glob.glob(os.path.join(PACKAGES, "*", "PKGBUILD"))
ROOT_ACTIONS = set(re.findall(r"^  ([a-z_]+)\)$", text(os.path.join(PKG, "libexec/root-helper")), re.M))
for conf in glob.glob(os.path.join(PACKAGES, "*", "settings-root.d", "*.conf")):
    ROOT_ACTIONS |= {l.split()[0] for l in text(conf).splitlines() if l.strip() and not l.startswith("#")}


def problem(kind, argv):
    cmd, name = argv[0], os.path.basename(argv[0])
    if "/omamobile-settings/backends/" in cmd:
        path = os.path.join(PKG, "backends", name)
        if not os.access(path, os.X_OK):
            return f"no backend script {name}"
        if f'"$source_dir/backends/{name}"' not in text(os.path.join(PKG, "install")):
            return f"the backend script {name} is not installed"
        if name == "root.sh":
            return None if argv[1] in ROOT_ACTIONS else f"the root helper has no action {argv[1]}"
        if name in ("omarchy.sh", "system.sh", "input.sh") and f'"{argv[1]} {argv[2]}")' not in text(path):
            return f"{name} does not know: {argv[1]} {argv[2]}"
        return None
    if cmd.startswith("/usr/lib/omamobile-settings/"):
        return None if os.path.exists(os.path.join(PKG, "libexec", name)) else f"no {cmd}"
    if name == "omarchy":
        if not os.path.isdir(OMARCHY):
            return None
        words = [w for w in argv[1:] if re.fullmatch(r"[a-z0-9-]+", w)]
        found = any(os.path.exists(os.path.join(OMARCHY, "omarchy-" + "-".join(words[:n]))) for n in range(1, len(words) + 1))
        return None if found else f"Omarchy has no {' '.join(argv)}"
    if name == "test":
        return None
    return None if name in SYSTEM | ELSEWHERE or in_tree(name) else f"nothing here installs {cmd}"


bad, n = [], 0
for f in sorted(glob.glob(os.path.join(PACKAGES, "*", "settings.d", "*.toml")) + glob.glob(os.path.join(PACKAGES, "*", "[0-9][0-9]-*.toml"))):
    with open(f, "rb") as fh:
        for sid, s in entries(tomllib.load(fh)):
            n += 1
            where = f"{os.path.relpath(f, PACKAGES)}: {sid}"
            if not s.get("title") or not s.get("page"):
                bad.append(f"{where}: needs a title and a page")
            if "toggle" not in s and "set" not in s:
                bad.append(f"{where}: no set command and no toggle: it would do nothing")
            if "set" in s and "get" not in s:
                bad.append(f"{where}: no get: the app could not show its real state")
            for kind in ("get", "set", "requires", "choices_from"):
                if kind in s and (why := problem(kind, s[kind])):
                    bad.append(f"{where}: {kind}: {why}")
for b in bad:
    print("not ok -", b)
if bad or not n:
    sys.exit(1)
print(f"ok - all {n} settings in the packages have a backend")
