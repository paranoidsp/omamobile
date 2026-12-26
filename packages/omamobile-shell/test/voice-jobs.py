#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Searches in the background (omamobile-voice-jobs through the desk) with a fake Claude: nothing real is called."""
import importlib.machinery, importlib.util, json, os, shutil, socket, stat, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.realpath(__file__))
BIN = os.path.join(HERE, "..", "bin")
W = tempfile.mkdtemp()
B, LOG, STATE = W + "/bin", W + "/log", W + "/state/omamobile/voice-jobs"
os.makedirs(B)
for name in ("omamobile-set", "omarchy-notification-send"):
    open(B + "/" + name, "w").write('#!/bin/sh\necho "$(basename "$0") $*" >> "%s"\n' % LOG)
open(B + "/omarchy-shell", "w").write('#!/bin/sh\ncat "%s/lock"\n' % W)
# Claude: one line a start in starts, then does what the question says.
open(B + "/claude", "w").write("""#!/usr/bin/env python3
import json, os, subprocess, sys, time
W, a = %r, sys.argv
q = json.loads(sys.stdin.readline())["message"]["content"].split("] ", 1)[1]
end = sys.stdin.read()
open(W + "/starts", "a").write(json.dumps({"argv": a, "env": dict(os.environ), "cwd": os.getcwd(), "in": os.listdir("."), "q": q, "pid": os.getpid(), "end": end}) + "\\n")
jid = a[a.index("--resume" if "--resume" in a else "--session-id") + 1]
d = os.path.expanduser("~/.claude/projects/-x"); os.makedirs(d, exist_ok=True); f = d + "/" + jid + ".jsonl"
if "--resume" in a and not os.path.exists(f): sys.exit(1)
open(f, "a").write(q)
out = lambda **e: print(json.dumps(e), flush=True)
out(type="system", subtype="init", tools=["WebSearch"] + (["Bash"] if "MORETOOLS" in q else []), mcp_servers=[], session_id=jid)
use = lambda n: out(type="assistant", message={"content": [{"type": "tool_use", "name": n, "input": {}}]})
use("WebSearch")
if "OTHERTOOL" in q: use("WebFetch"); time.sleep(30)
if "SLOW" in q:
    subprocess.Popen(["sleep", "30"]); time.sleep(30)
if "SHORT" in q: time.sleep(1.5)
if "NOTHING" in q: sys.exit(1)
out(type="result", result="ANSWER <img src=x> to " + q, is_error="FAIL" in q)
if "LINGER" in q: time.sleep(30)
""" % W)
for f in os.listdir(B):
    os.chmod(B + "/" + f, 0o755)
os.makedirs(W + "/config/omamobile"); os.makedirs(W + "/run", 0o700)
CONF = W + "/config/omamobile/voice-agent.json"
ENV = dict(os.environ, HOME=W, PATH=B + ":/usr/bin:/bin", XDG_RUNTIME_DIR=W + "/run", XDG_CONFIG_HOME=W + "/config", XDG_STATE_HOME=W + "/state",
           OMAMOBILE_VOICE_AGENT_CLAUDE=B + "/claude", OMAMOBILE_BUBBLE_CONFIG=W + "/bubble.json", WAYLAND_DISPLAY="w", DBUS_SESSION_BUS_ADDRESS="unix:path=/none")
ENV.pop("CLAUDE_CONFIG_DIR", None)
failed = 0


def check(name, ok, info=""):
    global failed
    failed += not ok
    print(("ok - " if ok else "not ok - ") + "voice jobs: " + name + ("" if ok else "  " + repr(info)[:1500]))


def put(path, data):
    with open(path + ".n", "w") as f:
        f.write(data if isinstance(data, str) else json.dumps(data))
    os.replace(path + ".n", path)


def text(path):
    try:
        return open(path).read()
    except OSError:
        return ""


def starts(): return [json.loads(x) for x in text(W + "/starts").splitlines()]
def jobs(): return json.loads(text(STATE + "/jobs.json") or "[]")
def lock(state): put(W + "/lock", state + "\n")
def conf(**more): put(CONF, dict({"on": True, "jobs": True}, **more))


def ended(pid):
    try:
        return open("/proc/%d/stat" % pid).read().rsplit(") ", 1)[1][0] == "Z"
    except OSError:
        return True


def alive(group):
    """Who of a process group still runs. A dead one nobody has waited for (a CI container's first process doesn't) isn't one."""
    out = subprocess.run(["ps", "-e", "-o", "pgid=,stat=,args="], capture_output=True, text=True, check=True).stdout
    return [x for x in out.splitlines() if x.split()[0] == str(group) and x.split()[1][0] != "Z"]


def settle(limit=12):
    until = time.time() + limit
    while time.time() < until:
        time.sleep(0.1)
        if jobs() and jobs()[0]["status"] != "running":
            time.sleep(0.2)
            return jobs()[0]
    return jobs()[0] if jobs() else {}


class Front:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX); self.s.settimeout(15)
        self.s.connect(W + "/run/omamobile-voice-agent/front"); self.f = self.s.makefile("rw"); self.all = ""

    def send(self, **m):
        self.f.write(json.dumps(m) + "\n"); self.f.flush()

    def until(self, *kinds):
        while True:
            line = self.f.readline(); self.all += line; e = json.loads(line)
            if e.get("event") in kinds:
                return e

    def ask(self, words, yes=True, **more):
        """(the question or None, the end)"""
        self.send(say=words, **more); e = self.until("confirm", "done", "error")
        if e["event"] != "confirm":
            return None, e
        self.send(answer=e["id"], yes=yes)
        return e, self.until("done", "error")


def serve():
    d = subprocess.Popen([sys.executable, "-B", BIN + "/omamobile-voice-agent", "serve"], env=ENV)
    for _ in range(80):
        time.sleep(0.1)
        try:
            return d, Front()
        except OSError:
            pass
    raise SystemExit("not ok - voice jobs: the desk didn't start")


def slow():
    """One that would work for 30 s, once it is at work."""
    n = len(starts()); f.ask("find out SLOW things")
    for _ in range(80):
        time.sleep(0.1)
        if len(starts()) > n:
            time.sleep(0.2)
            return starts()[-1]
    raise SystemExit("not ok - voice jobs: the fake Claude didn't start")


lock("false")
put(CONF, {"on": True})
desk, f = serve()
try:
    c, e = f.ask("find out how high the tower is", yes=False)
    check("off by default: the sentence is an ordinary one", c["text"].startswith("Ask Claude") and not starts(), c)
    conf()
    c, e = f.ask("find out how high the tower is", yes=False)
    check("a search waits for a tap that shows the whole question", c["text"] == "Search the web with Claude, in the background: \u201chow high the tower is\u201d?" and e["text"] == "Not done." and not starts(), (c, e))
    f.send(say="find out how high the tower is"); c = f.until("confirm"); lock("true"); f.send(answer=c["id"], yes=True); e = f.until("done", "error")
    check("a tap after locking starts nothing", "Unlock" in e["text"] and not starts(), e)
    e = f.ask("research towers")[1]; check("locked: no search, not even the question", "Unlock" in e["text"] and not starts(), e); lock("false")

    c, e = f.ask("find out how high the tower is"); j = settle(); s = starts()[0]; a = s["argv"]
    check("after the tap it searches", e["event"] == "done" and j["status"] == "done" and "ANSWER" in j["turns"][0]["a"], (e, j))
    tools = [a[i + 1] for i, x in enumerate(a) if x in ("--tools", "--allowedTools")]
    check("its only tool is the web search", tools == ["WebSearch", "WebSearch"] and "--restricted" in a and "--strict-mcp-config" in a and "--mcp-config" not in a
          and "--add-dir" not in a and "--settings" not in a and "--dangerously-skip-permissions" not in a and a[a.index("--permission-mode") + 1] == "dontAsk", a)
    check("its folder is empty and read only", s["cwd"] == STATE + "/empty" and s["in"] == [] and stat.S_IMODE(os.stat(s["cwd"]).st_mode) == 0o500, s)
    check("no socket, display, bus or key in its environment", not [k for k in s["env"] if k in ("XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS") or "ANTHROPIC" in k], sorted(s["env"]))
    check("the question isn't in the process list", "tower" not in " ".join(a), a)
    check("the process is gone when the answer is there", ended(s["pid"]))
    note = text(LOG)
    check("the notice has neither question nor answer", "Your search is ready" in note and "tower" not in note and "ANSWER" not in note, note)
    check("the answer reaches no front, so no session either", "ANSWER" not in f.all, f.all)
    check("the file is the owner's alone", stat.S_IMODE(os.stat(STATE + "/jobs.json").st_mode) == 0o600)

    c, e = f.ask("and how old", job=j["id"]); k = settle(); s = starts()[1]
    check("a follow-up needs its own tap and resumes the same session", c["text"].startswith("Ask on with Claude") and s["argv"][s["argv"].index("--resume") + 1] == j["id"]
          and len(k["turns"]) == 2 and k["id"] == j["id"], (c, k))
    check("with the same limits", [x for x in s["argv"] if x not in ("--resume", j["id"])] == [x for x in a if x not in ("--session-id", j["id"])], s["argv"])
    check("and isn't another search of the day", json.loads(text(STATE + "/count.json"))["n"] == 1, text(STATE + "/count.json"))
    f.ask("about that search, who built it"); k = settle(); check("or by its words", starts()[2]["q"] == "who built it" and k["id"] == j["id"], (starts()[2]["q"], k))

    s = slow(); lock("true"); time.sleep(0.8)
    check("a search tapped before locking goes on while locked", not ended(s["pid"]) and jobs()[0]["status"] == "running"); lock("false")
    c, e = f.ask("find out more"); check("one at a time", c is None and "still at work" in e["text"], e)
    f.ask("set brightness to 40"); check("the phone's own work goes on beside it", "brightness 40" in text(LOG), text(LOG))
    e = f.ask("stop the search")[1]; j = settle(); check("it can be stopped, with all it started", e["text"] == "Search stopped." and ended(s["pid"]) and j["turns"][-1]["a"] == "Stopped."
          and not alive(s["pid"]), (e, j))
    slow(); f.send(jobStop=jobs()[0]["id"]); j = settle(); check("from its page too", j["turns"][-1]["a"] == "Stopped.", j)
    slow(); conf(jobs=False); j = settle(); check("switched off meanwhile: it ends", "switched off" in j["turns"][-1]["a"] and ended(starts()[-1]["pid"]), j); conf()
    slow(); put(W + "/bubble.json", {"allowCloud": False}); j = settle()
    check("allowCloud false ends it", "switched off" in j["turns"][-1]["a"] and ended(starts()[-1]["pid"]), j)
    c, e = f.ask("find out more"); check("and lets none start", c is None and "switched off" in e["text"], e); put(W + "/bubble.json", {})

    f.ask("find out MORETOOLS"); j = settle(); check("more tools than the web search: killed, answer not kept", j["status"] == "error" and "more than a web search" in j["turns"][0]["a"] and ended(starts()[-1]["pid"]), j)
    f.ask("find out OTHERTOOL"); j = settle(); check("another tool used: killed", j["status"] == "error" and "other than" in j["turns"][0]["a"] and ended(starts()[-1]["pid"]), j)
    n = len(starts()); os.chmod(STATE + "/empty", 0o700); open(STATE + "/empty/CLAUDE.md", "w").write("x")
    e = f.ask("find out more")[1]; check("something in its folder: it doesn't start", "isn't empty" in e["text"] and len(starts()) == n, e); os.unlink(STATE + "/empty/CLAUDE.md")
    e = f.ask("find out " + "x" * 301)[1]; check("a question too long to show isn't asked", "too long" in e["text"], e)
    conf(jobMinutes=0.05); f.ask("find out SLOW things"); t = time.time(); j = settle()
    check("its time up: killed", "time was up" in j["turns"][0]["a"] and time.time() - t < 6 and ended(starts()[-1]["pid"]), j)

    n = json.loads(text(STATE + "/count.json"))["n"]; put(STATE + "/count.json", {"day": time.strftime("%Y-%m-%d"), "n": 9}); conf(jobsPerDay=50)
    f.ask("find out LINGER"); j = settle(); check("a process that stays after its answer is ended", j["status"] == "done" and ended(starts()[-1]["pid"]), j)
    c, e = f.ask("find out more"); check("ten a day, whatever the config says", n == 8 and c is None and "last search for today" in e["text"], (n, c, e))
    c, e = f.ask("go on", job=j["id"]); settle(); check("a follow-up still works then", e["event"] == "done" and starts()[-1]["q"] == "go on", (c, e))
    put(STATE + "/count.json", "broken"); c, e = f.ask("find out more"); check("an unreadable count is a full one", c is None and "for today" in e["text"], e)

    desk.terminate(); desk.wait(15)
    put(STATE + "/count.json", {"day": "2000-01-01", "n": 10}); old = jobs(); jid = old[0]["id"]; old[0]["used"] -= 3601; put(STATE + "/jobs.json", old)
    rec = W + "/.claude/projects/-x/" + jid + ".jsonl"; there = os.path.exists(rec)
    desk, f = serve(); time.sleep(0.3)
    check("after an hour Claude Code's record of it is deleted", there and not os.path.exists(rec))
    c, e = f.ask("and SHORT now", job=jid); j = settle()
    check("a follow-up after an hour starts a new session, and says so", c["text"].startswith("Search the web") and j["id"] != jid and "--session-id" in starts()[-1]["argv"], (c, j))
    f.send(jobForget=j["id"]); time.sleep(0.5); check("deleted from the page: gone, its record too", j["id"] not in text(STATE + "/jobs.json") and not os.path.exists(rec.replace(jid, j["id"])))
    s = slow(); desk.terminate(); desk.wait(15); check("the desk's end is its end", ended(s["pid"]) and jobs()[0]["status"] == "error", jobs()[0])
    old = jobs(); old[0]["status"] = "running"; put(STATE + "/jobs.json", old); desk, f = serve(); j = jobs()[0] if jobs()[0]["status"] != "running" else {}
    check("one cut off by a crash isn't shown as running", "restarted" in j.get("turns", [{}])[-1].get("a", ""), jobs()[0])
    # What the module itself must hold.
    os.environ.update(XDG_STATE_HOME=W + "/other"); sys.dont_write_bytecode = True
    ld = importlib.machinery.SourceFileLoader("vj", BIN + "/omamobile-voice-jobs"); vj = importlib.util.module_from_spec(importlib.util.spec_from_loader("vj", ld)); ld.exec_module(vj)
    J = vj.Jobs(lambda: {"on": True, "jobs": True, "jobMinutes": 600}, lambda: None, lambda: "/none")
    check("ten minutes for a search with its follow-ups", J.limit() == 600 and not J.live({"status": "done", "used": time.time(), "spent": 597}) and J.live({"status": "done", "used": time.time(), "spent": 30}))
    check("no Claude Code there: said, and the next can try", "didn't start" in str(J.start("x")) and J.running is None and J.jobs[0]["status"] == "error", J.jobs)
finally:
    desk.terminate(); desk.wait(15)
    os.path.isdir(STATE + "/empty") and os.chmod(STATE + "/empty", 0o700)
    shutil.rmtree(W, ignore_errors=True)
sys.exit(1 if failed else 0)
