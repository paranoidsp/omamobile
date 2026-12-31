#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Tests for bin/omamobile-bubble-route (bubble v2): classification fixtures on the mock backend, the
# scrubber, contact resolution (never acting on an ambiguous contact), the phone tool set in dry run with
# fake busctl/omamobile-set that would record any real call, the feedback repo pin, and gh on the phone or the work host.
# Run by test/all; needs only python3. `--live` runs the fixtures against the real model instead
# (a phone signed in to Claude Code; prints a score, doesn't fail test/all).
import importlib.machinery
import importlib.util
import json
import re
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "bin/omamobile-bubble-route")
FIX = os.path.join(HERE, "fixtures/bubble-route-classify.json")
failed = 0


def check(name, cond, detail=""):
    global failed
    if cond:
        print("ok - " + name)
    else:
        failed += 1
        print("not ok - %s %s" % (name, detail))


t = tempfile.mkdtemp()
bin_ = os.path.join(t, "bin"); os.makedirs(bin_)
log = os.path.join(t, "log")
contacts = os.path.join(t, "contacts", "default"); os.makedirs(contacts)
cfg = os.path.join(t, "bubble.json")
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "workbox"}, f)


fb = os.path.join(t, "feedback.conf")
with open(fb, "w") as f:
    f.write("# where this phone's feedback goes\nREPO=someone/feedback\n")


def fake(name, body):
    p = os.path.join(bin_, name)
    with open(p, "w") as f:
        f.write("#!/bin/sh\n" + body)
    os.chmod(p, 0o755)


# Anything that would place a call, send a text or change a setting is a fake that records it.
for n in ("busctl", "omamobile-set", "omamobile-bubble", "mobile-os", "systemd-run", "ssh"):
    fake(n, 'echo "%s $*" >> "%s"\ncat >/dev/null\n' % (n, log))
fake("gh", 'echo "gh $*" >> "%s"\ncase "$1" in auth) exit "${FAKE_GH_AUTH:-0}";; issue) cat > "%s.body"; '
           'echo https://github.com/someone/feedback/issues/999;; esac\n' % (log, log))
fake("nmcli", 'printf "Home Net 5G:802-11-wireless\\nWired:802-3-ethernet\\n"\n')
fake("pacman", 'printf "omamobile-shell 0.2.182-1.15\\nfirefox 140\\n"\n')

cards = {
    "ramya.vcf": "BEGIN:VCARD\nVERSION:3.0\nFN:Ramya Iyer\nTEL;TYPE=CELL:+91 98450 12345\nEND:VCARD\n",
    "mom.vcf": "BEGIN:VCARD\nVERSION:3.0\nFN:Mom\nTEL;TYPE=CELL:+91 99000 11111\nEND:VCARD\n",
    "arun1.vcf": "BEGIN:VCARD\nVERSION:3.0\nFN:Arun Kumar\nTEL:+91 90000 22222\nEND:VCARD\n",
    "arun2.vcf": "BEGIN:VCARD\nVERSION:3.0\nFN:Arun Shah\nTEL:+91 90000 33333\nEND:VCARD\n",
    "dev.vcf": "BEGIN:VCARD\nVERSION:3.0\nFN:Dev Rao\nTEL;TYPE=CELL:+91 90000 44444\nTEL;TYPE=WORK:+91 80 4000\n 5555\nEND:VCARD\n",
}
for name, body in cards.items():
    with open(os.path.join(contacts, name), "w") as f:
        f.write(body)

ENV = dict(os.environ, PATH=bin_ + ":" + os.environ.get("PATH", ""), OMAMOBILE_BUBBLE_CONFIG=cfg,
           OMAMOBILE_FEEDBACK_CONF=fb,
           OMAMOBILE_CONTACTS_DIR=os.path.join(t, "contacts"), OMAMOBILE_BUBBLE_LLM="mock",
           OMAMOBILE_BUBBLE_FAKE_INFO="- Device: OnePlus 7\n- Wi-Fi ssid=HomeNet at 192.168.1.20",
           XDG_RUNTIME_DIR=t)
ENV.pop("OMAMOBILE_BUBBLE_DRYRUN", None)


def tool(*args, env=None, input=None):
    e = dict(ENV, **(env or {}))
    p = subprocess.run([TOOL, *args], capture_output=True, text=True, env=e, input=input, timeout=60)
    return p.returncode, p.stdout, p.stderr


def logged():
    try:
        with open(log) as f:
            return f.read()
    except OSError:
        return ""


def reset_log():
    for p in (log, log + ".body"):
        if os.path.exists(p):
            os.unlink(p)


def plan_of(text, env=None, cmd="ask"):
    """Default: the explicit cloud step (`ask`, here on the mock backend). cmd="plan" is the local-only path."""
    rc, so, se = tool(cmd, text, env=env)
    try:
        return rc, json.loads(so)
    except ValueError:
        return rc, {"_raw": so, "_err": se}


with open(FIX) as f:
    cases = json.load(f)["cases"]

if "--live" in sys.argv:
    # The real model, through this machine's Claude Code login. A score, not a gate.
    good = 0
    for c in cases:
        rc, p = plan_of(c["text"], env={"OMAMOBILE_BUBBLE_LLM": "claude", "OMAMOBILE_BUBBLE_DRYRUN": "1"})
        okc = p.get("category") == c["category"] and (c["category"] != "phone" or p.get("tool") == c.get("tool"))
        good += okc
        print("%s %-55s -> %s/%s" % ("ok " if okc else "BAD", c["text"][:55], p.get("category"), p.get("tool")))
    print("%d/%d" % (good, len(cases)))
    sys.exit(0)

# ---------------------------------------------------------------- classification (mock backend)
for c in cases:
    rc, p = plan_of(c["text"], env={"OMAMOBILE_BUBBLE_DRYRUN": "1"})
    got = p.get("category")
    ok = got == c["category"]
    if ok and c["category"] == "phone":
        ok = p.get("tool") == c["tool"] or (p.get("refused") and c["tool"] in ("call", "sms"))
        if ok and "setting_id" in c:
            ok = p.get("setting_id") == c["setting_id"] and p.get("value") == c["value"]
    check("classify %r -> %s" % (c["text"], c["category"]), ok, json.dumps(p)[:300])

# ---------------------------------------------------------------- contacts
rc, p = plan_of("Call Ramya")
check("call Ramya resolves to one contact and number", p.get("ok") and p.get("name") == "Ramya Iyer"
      and p.get("number") == "+919845012345" and p.get("confirm") is True, json.dumps(p))
check("the confirm line names the contact and the number", "Ramya Iyer" in p.get("summary", "")
      and "+919845012345" in p.get("summary", ""))
rc, p = plan_of("Call Arun")
check("ambiguous first name is refused, with candidates", rc == 4 and not p.get("ok") and
      sorted(p.get("candidates", [])) == ["Arun Kumar", "Arun Shah"], json.dumps(p))
rc, p = plan_of("Call Dev")
check("a contact with two numbers and no preferred one is refused", rc == 4 and p.get("refused"), json.dumps(p))
rc, p = plan_of("Call Nobody Atall")
check("an unknown contact is refused", rc == 4 and p.get("refused"))
rc, p = plan_of("Call 112")
check("emergency numbers are refused", rc == 4 and "emergency" in p.get("error", ""))
rc, p = plan_of("call +91 98450 12345")
check("a spoken number resolves as itself", p.get("ok") and p.get("number") == "+919845012345", json.dumps(p))
rc, so, _ = tool("contacts", "dev rao")
check("folded vCard lines are read (two numbers for Dev)", "2 numbers" in so, so)

# ---------------------------------------------------------------- phone actions: confirmation and dry run
reset_log()
rc, p = plan_of("Call Ramya")
rc, so, _ = tool("run", json.dumps(p))
check("a call without --confirmed exits 3 and dials nothing", rc == 3 and "busctl" not in logged(), so)
rc, so, _ = tool("run", json.dumps(p), "--confirmed", env={"OMAMOBILE_BUBBLE_DRYRUN": "1"})
d = json.loads(so)
check("dry run shows the Dial argv and runs nothing", rc == 0 and "Dial" in d.get("out", "")
      and "+919845012345" in d.get("out", "") and "busctl" not in logged(), so)
tampered = dict(p, number="+15550001234")
rc, so, _ = tool("run", json.dumps(tampered), "--confirmed", env={"OMAMOBILE_BUBBLE_DRYRUN": "1"})
check("a plan whose number was changed is refused", rc == 4, so)
rc, p = plan_of("Text Ramya saying I'll be late")
rc, so, _ = tool("run", json.dumps(p), "--confirmed", env={"OMAMOBILE_BUBBLE_DRYRUN": "1"})
check("sms dry run: Messages1.Send with the number and the text", rc == 0 and "Send" in so and "late" in so
      and "busctl" not in logged(), so)
check("sms confirm line quotes the message", "late" in p.get("summary", ""))

reset_log()
rc, p = plan_of("Turn on Wi-Fi")
check("a setting needs no confirmation", p.get("confirm") is False)
rc, so, _ = tool("run", json.dumps(p))
check("setting runs omamobile-set set connectivity.wifi true", rc == 0 and
      "omamobile-set set connectivity.wifi true --actor bubble" in logged(), logged())
rc, so, _ = tool("run", json.dumps(dict(p, setting_id="connectivity.airplane", value="true")))
check("a setting outside the allowed set is refused", rc == 4, so)
rc, so, _ = tool("run", json.dumps(dict(p, setting_id="sound.volume.media", value="250")))
check("an out-of-range value is refused", rc == 4, so)
rc, p = plan_of("set the volume to 400")
check("plan refuses an out-of-range value", rc == 4 and p.get("refused"), json.dumps(p))

reset_log()
rc, p = plan_of("open Firefox")
tool("run", json.dumps(p))
check("open_app goes through omamobile-bubble act open", "omamobile-bubble act open firefox" in logged(), logged())
reset_log()
rc, p = plan_of("Set an alarm for 07:30")
tool("run", json.dumps(p))
check("alarm goes through mobile-os alarm add", "mobile-os alarm add 07:30" in logged(), logged())
rc, p = plan_of("set an alarm for 07:30; rm -rf ~")
check("an alarm time with shell characters is refused", rc == 4, json.dumps(p))

reset_log()
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "dryRun": True}, f)
rc, p = plan_of("Call Ramya")
rc, so, _ = tool("run", json.dumps(p), "--confirmed")
check("dryRun in bubble.json: a confirmed call still dials nothing", rc == 0 and "dry_run" in so
      and "busctl" not in logged(), so)
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "workbox"}, f)

# ---------------------------------------------------------------- work: the work host, Opus, silent window
reset_log()
rc, p = plan_of("Debug why the Wi-Fi drops after suspend")
rc, so, _ = tool("run", json.dumps(p))
check("work waits for a confirm step (it spends Claude usage)", rc == 3 and "window" not in logged(), so)
rc, so, _ = tool("run", json.dumps(p), "--confirmed")
l = logged()
check("work opens a silent window running ssh to workbox", "omamobile-bubble window --app-id "
      "org.omamobile.bubble-work" in l and " ssh -t " in l and " workbox " in l, l)
check("work runs Opus 5.5 there", "claude-opus-5-5" in l, l)
check("work starts in the home folder there unless workDir is set", "cd ~ && exec claude" in l, l)
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "workbox", "workDir": "~/some/repo"}, f)
reset_log()
tool("run", json.dumps({"ok": True, "category": "work", "text": "debug it"}), "--confirmed")
check("workDir from bubble.json is where it starts", "cd ~/some/repo && exec claude" in logged(), logged())
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "workbox"}, f)

# ---------------------------------------------------------------- other: the on-phone agent
reset_log()
rc, p = plan_of("What's the capital of Australia")
rc, so, _ = tool("run", json.dumps(p))
check("other waits for a confirm step", rc == 3 and "bubble start" not in logged(), so)
tool("run", json.dumps(p), "--confirmed")
check("other goes to the on-phone agent with the words", "omamobile-bubble start What" in logged(), logged())

# ---------------------------------------------------------------- feedback: scrubbed, pinned repo, confirm
reset_log()
said = "Feedback: the keyboard is too small when I text Ramya Iyer on +91 98450 12345 from Home Net 5G"
rc, p = plan_of(said)
dr = p.get("draft", {})
body = dr.get("body", "")
check("feedback draft targets someone/feedback", dr.get("repo") == "someone/feedback", json.dumps(dr))
check("feedback draft carries the feedback label and the device", "feedback" in dr.get("labels", []))
for leak in ("Ramya", "98450", "Home Net", "192.168", "HomeNet"):
    check("draft has no %r" % leak, leak not in body and leak not in dr.get("title", ""), body)
check("draft keeps the debug info shape", "## Debug info" in body and "OnePlus 7" in body)
rc, so, _ = tool("run", json.dumps(p))
check("filing needs confirmation", rc == 3 and "gh" not in logged())
rc, so, _ = tool("run", json.dumps(p), "--confirmed")
l = logged()
check("gh issue create names -R someone/feedback", "gh issue create -R someone/feedback" in l, l)
check("every gh issue/label call names the repo", all(" -R someone/feedback" in x for x in l.splitlines()
                                                     if x.startswith("gh issue") or x.startswith("gh label")), l)
check("the feedback label is created if missing", "gh label create feedback -R someone/feedback" in l, l)
check("the issue URL comes back", "issues/999" in so, so)
with open(log + ".body") as f:
    filed = f.read()
check("the filed body is scrubbed", "98450" not in filed and "Ramya" not in filed, filed)
for repo in ("paranoidsp/omamobile", "omamobile/omamobile", "", None):
    rc, so, _ = tool("file", json.dumps(dict(dr, repo=repo)))
    check("filing to %r is refused" % repo, rc == 4, so)
# With no gh sign-in on the phone, the same command runs on the work host.
reset_log()
rc, so, _ = tool("run", json.dumps(p), "--confirmed", env={"FAKE_GH_AUTH": "1"})
l = logged()
check("no gh sign-in: filed through ssh workbox, still -R someone/feedback",
      l.count("ssh ") == 1 and "workbox" in l and "-R someone/feedback" in l and "gh issue create" in l, l)

# With no computer set, nothing is sent anywhere: there is no default.
with open(cfg, "w") as f:
    json.dump({"llm": "mock"}, f)
reset_log()
rc, so, _ = tool("file", json.dumps(dr), env={"FAKE_GH_AUTH": "1"})
check("no workHost and no gh sign-in: not filed, says what to set", rc == 1 and "workHost" in so
      and "ssh " not in logged(), so)
rc, so, _ = tool("run", json.dumps({"ok": True, "category": "work", "text": "debug it"}), "--confirmed")
check("no workHost: work starts no session, says what to set", rc == 1 and "workHost" in so
      and "window" not in logged(), so)
rc, so, _ = tool("ask", "debug the Wi-Fi driver")
check("no workHost: a work request is refused in the popup", rc == 4 and "workHost" in so, so)
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "workbox"}, f)

# ---------------------------------------------------------------- the scrubber on its own
sample = ("call +91 98450 12345 or 9845012345 at 2026-12-20 17:26:49 from 100.101.2.3 op7.tail1234.ts.net "
          "aa:bb:cc:dd:ee:ff ssid=HomeNet omamobile-shell 0.2.182-1.15 7.0.0-r10 ghp_abcdefghijklmnopqrstuvwxyz12 "
          "$6$saltsalt$hashhashhash /home/alex/x fe80::1ff:fe23:4567:890a 48.85837,2.29448 me@example.com "
          "IMEI 8641234" "56789012 password: hunter2 sk-ant-api03-abcdefghijkl")
rc, so, _ = tool("scrub", sample)
for leak in ("98450", "9845012345", "100.101", "tail1234", "aa:bb", "HomeNet", "ghp_", "saltsalt", "alex",
             "fe80", "48.85837", "example.com", "864123456789012", "hunter2", "sk-ant"):
    check("scrub removes %r" % leak, leak not in so, so)
for keep in ("2026-12-20 17:26:49", "0.2.182-1.15", "7.0.0-r10", "omamobile-shell"):
    check("scrub keeps %r" % keep, keep in so, so)
rc, so, _ = tool("scrub", "Ramya Iyer and Home Net 5G said hi")
check("scrub removes contact names and saved Wi-Fi names", "Ramya" not in so and "Home Net" not in so, so)

# ---------------------------------------------------------------- the transcript and the mic
tf = os.path.join(t, "said.txt")
with open(tf, "w") as f:
    f.write("  [BLANK_AUDIO] turn on   wifi (music)\n")
rc, so, _ = tool("transcript", tf, "--wait", "1")
check("transcript is cleaned of Whisper's noise tags", json.loads(so).get("text") == "turn on wifi", so)
rc, so, _ = tool("transcript", os.path.join(t, "missing.txt"), "--wait", "0.2")
check("a missing transcript is empty text, not an error", rc == 0 and json.loads(so).get("text") == "", so)
os.makedirs(os.path.join(t, "voxtype"), exist_ok=True)
with open(os.path.join(t, "voxtype", "state"), "w") as f:
    f.write("recording\n")
rc, so, _ = tool("mic")
check("mic reports a recording still running", rc == 1 and "voxtype:recording" in so, so)
with open(os.path.join(t, "voxtype", "state"), "w") as f:
    f.write("idle\n")

# ---------------------------------------------------------------- the model backend's argv (no network)
fake("claude", 'echo "claude $*" >> "%s"\nprintf \'{"is_error":false,"structured_output":{"category":"phone",'
               '"tool":"setting","setting_id":"connectivity.wifi","value":"off","reply":"ok"}}\'\n' % log)
reset_log()
rc, p = plan_of("please switch the wireless off", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
l = logged()
check("the claude backend asks Haiku 5.5 with a JSON schema and no tools",
      "--model claude-haiku-5-5" in l and "--json-schema" in l and "--tools  " in l, l)
check("its structured answer becomes a checked plan", p.get("setting_id") == "connectivity.wifi"
      and p.get("value") == "false", json.dumps(p))
fake("claude", 'printf \'{"is_error":false,"structured_output":{"category":"phone","tool":"setting",'
               '"setting_id":"connectivity.airplane","value":"on","reply":"ok"}}\'\n')
rc, p = plan_of("airplane mode on", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
check("a model's setting outside the allowed set is refused", rc == 4, json.dumps(p))
fake("claude", "echo 'Not logged in' >&2; exit 1\n")
rc, p = plan_of("turn on wifi", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
check("no Claude login: a clear error, nothing run", rc == 1 and "signed in" in p.get("error", ""), json.dumps(p))

# Ask Claude must never hang: a hard limit, the whole claude process group killed,
# and the popup's Stop (SIGTERM) ends claude too instead of orphaning it. Regression bubble-ask-hang.
import signal as _signal
pidf = os.path.join(t, "claude.pids")
fake("claude", 'echo $$ >> "%s"\n(sleep 120; echo late) &\necho $! >> "%s"\nsleep 120\n' % (pidf, pidf))


def alive(pid):
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().split()[2] != "Z"
    except OSError:
        return False


def pids():
    try:
        return [int(x) for x in open(pidf).read().split()]
    except OSError:
        return []


t0 = time.time()
rc, so, _ = tool("ask", "what is the weather", env={"OMAMOBILE_BUBBLE_LLM": "claude",
                                                    "OMAMOBILE_BUBBLE_ASK_TIMEOUT": "2"})
p = json.loads(so)
took = time.time() - t0
time.sleep(0.3)
check("ask: a claude that never answers ends at the limit with a clear error",
      rc == 1 and "didn't answer in 2 s" in p.get("error", "") and took < 10, "%s %.1fs" % (so, took))
check("ask: the timeout kills claude and what it started (no orphan still spending the plan)",
      pids() and not any(alive(x) for x in pids()), str([(x, alive(x)) for x in pids()]))
os.remove(pidf)
e = dict(ENV, OMAMOBILE_BUBBLE_LLM="claude", OMAMOBILE_BUBBLE_ASK_TIMEOUT="60")
pr = subprocess.Popen([TOOL, "ask", "what is the weather"], env=e, stdout=subprocess.PIPE, text=True)
for _ in range(50):
    if len(pids()) >= 2:
        break
    time.sleep(0.1)
pr.send_signal(_signal.SIGTERM)
pr.wait(timeout=10)
time.sleep(0.3)
check("ask: Stop (SIGTERM to the router) ends claude too",
      pids() and not any(alive(x) for x in pids()), str([(x, alive(x)) for x in pids()]))
for msg, want in (("Invalid API key · Please run /login", "signed in"), ("Claude AI usage limit reached", "usage limit"),
                  ("getaddrinfo EAI_AGAIN api.anthropic.com", "reached")):
    fake("claude", "echo '%s' >&2; exit 1\n" % msg)
    rc, so, _ = tool("ask", "what is the weather", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
    check("ask: %r says %r" % (msg, want), rc == 1 and want in json.loads(so).get("error", ""), so)
fake("claude", 'printf \'{"is_error":false,"structured_output":{"category":"other","tool":"none","reply":"ok"}}\'\n')
rc, so, _ = tool("ask", "what is the weather", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
check("ask: the answer says how long Claude took", rc == 0 and isinstance(json.loads(so).get("secs"), float), so)
fake("claude", 'printf \'{"is_error":false,"structured_output":{"category":"other","tool":"none","reply":"ok",'
               '"answer":"Smokey, Ash or Pebble."}}\'\n')
rc, so, _ = tool("ask", "a name for a grey cat", env={"OMAMOBILE_BUBBLE_LLM": "claude"})
p = json.loads(so)
check("ask: Claude's answer reaches the popup (answer + summary), the agent stays one confirm away",
      rc == 0 and p.get("answer") == "Smokey, Ash or Pebble." and p.get("summary") == p["answer"] and p.get("confirm"), so)
check("the schema has an answer field and the prompt asks for it", '"answer": {"type": "string"}' in open(TOOL).read()
      and "put that answer in answer" in open(TOOL).read())

# The package never relies on gh's default repo.
with open(TOOL) as f:
    src = f.read()
check("the package names no repository of its own", "FEEDBACK_REPO = feedback_repo()" in src
      and not re.search(r'FEEDBACK_REPO = "', src))
rc, so, _ = tool("ask", "Feedback: the keyboard is too small", env={"OMAMOBILE_FEEDBACK_CONF": os.path.join(t, "none")})
check("without a feedback repository nothing is drafted", "no place for feedback" in so and '"draft"' not in so, so)
check("no gh issue argv without -R", "\"issue\", \"create\", \"-R\", FEEDBACK_REPO" in src
      and src.count('"gh", "issue"') == 1)

# ---------------------------------------------------------------- bubble v3: local grammar, no implicit cloud
exec(open(os.path.join(HERE, "bubble-route-local.py")).read())

sys.exit(1 if failed else 0)
