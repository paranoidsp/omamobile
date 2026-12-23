#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/whatsnew.sh with a stand-in gh, in a scratch home; then the files in whats-new/ themselves."""
import glob, json, os, re, subprocess, sys, tempfile, tomllib
SRC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
t = tempfile.mkdtemp(prefix="whatsnew-test.")
H, B, D, G = t + "/home", t + "/bin", t + "/news", t + "/gh"
S = H + "/.local/state/omamobile"
for d in (H + "/.config/omamobile", B, D, G):
    os.makedirs(d)
n = fails = 0


def ok(cond, what, more=""):
    global n, fails
    n += 1
    fails += not cond
    print(f"{'ok' if cond else 'not ok'} {n} - {what}" + ("" if cond else f"\n  {more}"), flush=True)


def be(*a):
    text = a[2] if a[0] == "note" else ""      # a note goes in by stdin
    a = a[:2] if a[0] == "note" else a
    env = {"PATH": B + ":/usr/bin", "HOME": H, "G": G, "WHATSNEW_DIR": D, "WHATSNEW_ETC": t + "/etc.toml"}
    p = subprocess.run(["bash", SRC + "/backends/whatsnew.sh", *a], env=env, input=text, capture_output=True, text=True)
    ok(not p.stderr, f"{a[0]}: nothing on stderr", p.stderr) if p.stderr else None
    return json.loads(p.stdout)


def put(path, text):
    open(path, "w").write(text)


# gh: private or not from $G/private, issues in $G/issue-N; $G/down: no network
put(B + "/gh", '''#!/bin/bash
echo "$* token=$GH_TOKEN" >>"$G/calls"
[[ ! -e $G/down ]] || exit 1
case $1 in
  api) cat "$G/private" ;;
  issue) k=$(ls "$G" | grep -c '^issue-'); { echo "$*"; cat; } >"$G/issue-$k"; echo "https://github.com/some/place/issues/$k" ;;
esac
''')
os.chmod(B + "/gh", 0o755)
put(G + "/private", "true\n")
issues = lambda: sorted(glob.glob(G + "/issue-*"))
outbox = lambda: glob.glob(S + "/feedback/*.md")
row = lambda r, i: next((f for f in r["features"] if f["id"] == i), None)
put(D + "/1.2.3.toml", 'version="1.2.3"\n[[feature]]\nid="alarms"\ntext="Alarms by touch."\ntry="page:alarms"\n[[feature]]\nid="share"\ntext="Share a picture."\n')
put(D + "/1.2.10.toml", 'version="1.2.10"\n[[feature]]\nid="maps"\ntext="Maps."\nhow="Open it."\n')
put(D + "/1.3.0.toml", "broken [")

r = be("list")
ok([(f["id"], f["version"]) for f in r["features"]] == [("maps", "1.2.10"), ("alarms", "1.2.3"), ("share", "1.2.3")], "newest first, older ones without an answer below, a broken file skipped", r)
ok(r["can_send"] is False and "error" in be("send"), "no place to send to: no Send")
r = be("rate", "alarms", "bad")
r = be("note", "alarms", '  Too "loud" $(id)\t`x` ')
ok(row(r, "alarms")["vote"] == "bad" and row(r, "alarms")["note"] == 'Too "loud" $(id) `x`' and r["unsent"] == 1, "a vote and a note are kept, the note as typed", r)
ok(oct(os.stat(S + "/whats-new.json").st_mode)[-3:] == "600", "only the person can read them")
be("rate", "maps", "good")
ok(be("rate", "maps", "none")["unsent"] == 1, "a vote can be taken back")
ok("error" in be("rate", "nosuch", "good") and "error" in be("rate", "other", "good") and "error" in be("rate", "maps", "great"), "unknown ones are refused")
be("rate", "maps", "good"); be("note", "other", "I want a torch")
put(H + "/.config/omamobile/feedback.toml", 'repo = "some/place"\n')
put(H + "/.config/omamobile/github-credentials", "https://x:tok123@github.com\n")
p = be("preview")["preview"]
ok(p.startswith("What's new in v1.2.10: 1 good, 1 not good, 1 with a note only") and "> I want a torch" in p and p.index("Not good") < p.index("## Good"), "the text before it is sent", p)
ok(not os.path.exists(G + "/calls"), "until Send, GitHub is never asked")

put(G + "/down", "")
r = be("send")
ok(r["sent"] is False and r["waiting"] and len(outbox()) == 1 and row(r, "alarms")["state"] == "waiting", "no network: it waits in the outbox", r)
ok(open(outbox()[0]).read().startswith("# What's new in v1.2.10: ") and "\nlabels: feedback\n" in open(outbox()[0]).read(), "... as the feedback skill writes it")
be("rate", "share", "good")
be("send")
ok(len(outbox()) == 1 and "Share a picture." in open(outbox()[0]).read(), "a second try: still one text, with the new answer")
os.remove(G + "/down")
put(G + "/private", "false\n")
r = be("send")
ok("public" in r.get("error", "") and not issues() and len(outbox()) == 1, "never into a public place", r)
put(G + "/private", "true\n")
r = be("send")
text = open(issues()[0]).read()
ok(r["sent"] and len(issues()) == 1 and not outbox() and r["unsent"] == 0, "sent: one issue with everything, nothing left waiting", r)
ok("-R some/place" in text and "--label feedback" in text and all(w in text for w in ("Alarms by touch.", "Maps.", "Share a picture.", "I want a torch", '$(id) `x`')), "all answers are in it", text)
ok("I want" not in open(G + "/calls").read() and "token=tok123" in open(G + "/calls").read(), "the notes are not on the command line; the phone's own token is used")
ok([f["id"] for f in r["features"]] == ["maps"], "sent answers of older releases leave the list", r)
ok("error" in be("send") and len(issues()) == 1, "nothing new: nothing sent")
be("note", "maps", "On second thought")
be("send")
ok(len(issues()) == 2 and "Alarms" not in open(issues()[1]).read(), "changed later: only that goes")

put(G + "/down", "")
be("note", "other", "Second idea"); be("send")
os.makedirs(S + "/feedback/sent"); os.rename(outbox()[0], S + "/feedback/sent/x.md")
r = be("list")
ok(r["other"]["state"] == "sent" and r["unsent"] == 0, "collected from the outbox: counts as sent", r)
put(S + "/whats-new.json", '{"answers": 3')
ok(be("list")["unsent"] == 0 and len(glob.glob(S + "/whats-new.json.damaged-*")) == 1, "a damaged file is set aside, not deleted")

catalog = json.load(open(SRC + "/app/catalog.json"))
pages = re.search(r"^PAGES = \((.*)\)", open(SRC + "/bin/omamobile-set").read(), re.M)[1].replace('"', "").split(", ")
used = set()
for path in sorted(glob.glob(SRC + "/whats-new/*.toml")):
    d = tomllib.load(open(path, "rb"))
    bad = []
    for f in d["feature"]:
        kind, _, name = f.get("try", "").partition(":")
        good = {"": True, "page": name in catalog, "category": name in pages, "app": re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]*", name)}.get(kind)
        if not good or f["id"] in used or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,40}", f["id"]) or len(f["text"]) > 110 or "\n" in f["text"] + f.get("how", "") \
                or set(f) - {"id", "text", "try", "how"} or not ("try" in f or "how" in f):
            bad.append(f)
        used.add(f["id"])
    ok(d["version"] == os.path.basename(path)[:-5] and d["feature"] and not bad, f"{os.path.basename(path)}: every line is right, every 'try' exists", bad)
print(f"{n - fails} of {n} passed")
sys.exit(1 if fails else 0)
