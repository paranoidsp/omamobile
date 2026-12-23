#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Each shared script of ours (*Link.js: one list for all plugins) exists once in the shell.

Omarchy's Quickshell ("//@ pragma OmarchyLoadPatch" in its shell.qml) gives a
component used by name a qs: address, and everything that component loads or
imports as well, Qt.resolvedUrl included. A plugin's main file, and what it
loads by Qt.resolvedUrl, keeps file:. Qt takes the two addresses for two
scripts, each with its own list: whoever registers in one is never heard in
the other (the bar's clock after sleep). So:

- only a plugin's main file and the script's own client import a *Link.js;
- a client is loaded by Qt.resolvedUrl, never used by name;
- and only from a main file, or from a file that a main file loads that way.
"""
import json
from pathlib import Path
import re
import sys

plugins = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "plugins"
bad = []
code = {p: re.sub(r"(?m)^\s*//.*$", "", p.read_text()) for p in plugins.rglob("*.qml")}
mains = {m.parent / e for m in plugins.glob("*/manifest.json") for e in json.loads(m.read_text())["entryPoints"].values()}
scripts = {p: p.read_text() for p in plugins.rglob("*.js")}
links = sorted(plugins.glob("*/*Link.js"))
if len(links) < 4 or not mains <= set(code):
    sys.exit("one-list: the plugins aren't where this test looks")


def by_name(name, text):
    return re.findall(r"(?<!\w)%s\s*\{[^\n]*" % name, text)


def on_file(path):
    """A main file, or loaded by address from one and never used by name."""
    if path in mains:
        return True
    main = [t for p, t in code.items() if p in mains and p.parent == path.parent]
    return (any('Qt.resolvedUrl("%s")' % path.name in t for t in main)
            and not any(by_name(path.stem, t) for t in code.values()))


for js in links:
    client = js.with_name(js.stem + "Client.qml")
    for path, text in code.items():
        where = path.relative_to(plugins)
        if re.search(r'import "[^"]*\b%s"' % re.escape(js.name), text) and path != client and path not in mains:
            bad.append("%s imports %s: only a main file and %s may" % (where, js.name, client.name))
        for use in by_name(client.stem, text):
            # The bar wakes its own clock without the list.
            if "listed: false" not in use:
                bad.append("%s uses %s by name: load it by Qt.resolvedUrl" % (where, client.stem))
        if re.search(r'"[^"]*\b%s"' % re.escape(client.name), text):
            if not re.search(r'Qt\.resolvedUrl\("[^"]*\b%s"\)' % re.escape(client.name), text):
                bad.append("%s loads %s without Qt.resolvedUrl" % (where, client.name))
            if not on_file(path):
                bad.append("%s loads %s, but isn't a main file or loaded from one by Qt.resolvedUrl" % (where, client.name))

    for path, text in scripts.items():
        if re.search(r'(?m)^\s*\.import "[^"]*\b%s"' % re.escape(js.name), text):
            bad.append("%s imports %s: only a main file and %s may" % (path.relative_to(plugins), js.name, client.name))

for line in bad:
    print("not ok - " + line, file=sys.stderr)
if bad:
    sys.exit(1)
print("ok - %d shared scripts, each on one address" % len(links))
