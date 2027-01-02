#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-agent, the audio button's desk, with a stand-in for Claude Code: no model, no network, a tmux of its own."""
import importlib.machinery, importlib.util, json, os, shutil, socket, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.realpath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-agent")
if not shutil.which("tmux"):
    print("skip: no tmux"); sys.exit(0)
loader = importlib.machinery.SourceFileLoader("agent", TOOL)
sys.dont_write_bytecode = True
A = importlib.util.module_from_spec(importlib.util.spec_from_loader("agent", loader)); loader.exec_module(A)
W = tempfile.mkdtemp(prefix="agent-")
B = W + "/bin"; os.makedirs(B)
shutil.copy(HERE + "/agent-standin", B + "/claude"); os.chmod(B + "/claude", 0o755)
open(B + "/omarchy-shell", "w").write('#!/bin/sh\ncat "%s/lock"\n' % W); os.chmod(B + "/omarchy-shell", 0o755)
open(B + "/notify-send", "w").write('#!/bin/sh\necho "$@" >> "%s/notices"\n' % W); os.chmod(B + "/notify-send", 0o755)
failed = 0
def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(("ok - " if ok else "not ok - ") + name + ("" if ok else "\n  %s" % (detail,)))
def put(name, text): open(os.path.join(W, name), "w").write(text)
def got(name):
    try: return open(os.path.join(W, name)).read()
    except OSError: return ""

# pure parts
check("nothing at the start becomes a command, a shell line or a memory", A.clean(" /clear") == "clear" and A.clean("!rm x") == "rm x" and A.clean("# a\nb\x1b[1m") == "a b [1m")
check("new topic, with and without more", A.split_words("New topic. What is the time?") == ("new", "What is the time?") and A.split_words("new topic") == ("new", ""))
check("a sentence about a new topic is just words", A.split_words("tell me about a new topic")[0] == "say")
check("go on with what we had", A.split_words("Go on with what we had.") == ("resume", "") and A.split_words("go on with the list")[0] == "say")
check("a question at the end is open", A.asks("I found two.\n\nWhich **one**?") and not A.asks("Is it? Yes."))
check("a finished background task holds nothing", not A.running({"background_tasks": [{"status": "completed"}]}) and A.running({"background_tasks": [{"status": "running"}]}))
rule = "─" * 30
check("the suggestion in an empty line is nothing", len(A.input_line("%s\n❯\xa0\x1b[7mT\x1b[27m\x1b[2mry it\x1b[0m\n%s\n x" % (rule, rule))) <= 1)
check("a coloured draft is a draft", A.input_line("%s\n❯ \x1b[38;2;2;2;2mhello\x1b[0m\n%s\n" % (rule, rule)) == "hello")
check("a menu is no input line", A.input_line("Do you want to?\n ❯ 1. Yes\n   2. No") is None)
long = "── ↑ 11 more ──────────── Phone ─\n  about it. So you can go and look\n  at the pictures \x1b[7m \x1b[27m\n%s\n" % rule
check("of a long text the end is seen", A.input_line(long) == "… about it. So you can go and look at the pictures", A.input_line(long))
check("and known as the end of what was typed", A.same_words(A.input_line(long), "I said a lot about it. So you can go and look at the pictures")
      and not A.same_words(A.input_line(long), "Something else about it. So you can go and look at the picture"))
check("a border may carry a name", A.input_line("───────────── Phone ─\n❯ hello\n%s\n" % rule) == "hello")
s = json.dumps(A.settings())
check("the session's settings hold hooks only", set(A.settings()) == {"hooks"} and "permissions" not in s)
argv = A.session_argv()
check("no flag touches permissions", not any("permission" in a.lower() or "allowed" in a.lower() or "dangerous" in a.lower() for a in argv[3:] + [argv[1]]))

ENV = dict(os.environ, PATH=B + ":" + os.environ["PATH"], XDG_RUNTIME_DIR=W, XDG_CONFIG_HOME=W + "/config", XDG_DATA_HOME=W + "/data",
           XDG_STATE_HOME=W + "/state", OMAMOBILE_AGENT_SHARE=HERE + "/../agent", STANDIN=W, TERM="xterm-256color",
           OMAMOBILE_AGENT_TEST_SPEAKER=os.path.basename(os.path.realpath(sys.executable)))
ENV.pop("TMUX", None)
def config(**k): os.makedirs(W + "/config/omamobile", exist_ok=True); put("config/omamobile/bubble.json", json.dumps(k))
class Shell:
    def __init__(self, env=ENV):
        self.p = subprocess.Popen([sys.executable, "-B", TOOL, "serve"], env=env)
        for _ in range(100):
            try: self.s = socket.socket(socket.AF_UNIX); self.s.connect(W + "/omamobile-agent/desk"); break
            except OSError: time.sleep(0.05)
        self.n = 0
    def send(self, **m): self.s.sendall(json.dumps(m).encode() + b"\n")
    def say(self, t): self.n += 1; self.send(say=t, id=self.n)
    def state(self):
        try: return json.load(open(W + "/omamobile-agent/state.json"))
        except (OSError, ValueError): return dict(phase="off", queued=0, unseen=False, question=False, answer="", note="", session="")
    def until(self, f, secs=8):
        end = time.time() + secs
        while time.time() < end:
            if f(self.state()): return True
            time.sleep(0.05)
        return False
    def end(self): self.p.terminate(); self.p.wait(10)
said = lambda: got("said").splitlines()

put("lock", "false\n"); config(sessionKeep=60)
d = Shell(dict(ENV, STANDIN_START="1.5"))
try:
    d.say("turn it down to forty")
    check("words spoken before it is ready are kept", d.until(lambda s: s["queued"] == 1 and s["phase"] == "starting"))
    check("and typed once it is", d.until(lambda s: s["phase"] == "idle" and s["answer"] == "Done, it is at 40.") and said() == ["turn it down to forty"], (d.state(), said()))
    check("the shell hears that they arrived", b'"got": 1' in d.s.recv(65536))
    check("one notice with the first line when nobody looks", d.until(lambda s: s["unseen"] and "Done, it is at 40." in got("notices")), got("notices"))
    d.send(shown=True)
    check("looking clears the dot", d.until(lambda s: not s["unseen"]))
    put("notices", "")
    d.say("slow one"); d.say("the next")
    check("words during a job wait in line", d.until(lambda s: s["phase"] == "working" and s["queued"] == 1))
    check("and follow it", d.until(lambda s: said()[-1:] == ["the next"] and s["phase"] == "idle"), said())
    time.sleep(.5); d.until(lambda s: s["phase"] == "idle"); n = len(said())
    d.say("slow again"); d.until(lambda s: s["phase"] == "working"); d.say("and also this"); d.say("and that")
    check("words that wait can be seen", d.until(lambda s: s["waiting"] == "and also this and that"), d.state())
    check("what was added meanwhile is one message", d.until(lambda s: s["phase"] == "idle" and not s["queued"] and len(said()) > n + 1)
          and said()[n:] == ["slow again", "and also this and that"], said()[n:])
    check("then nothing waits", d.state()["waiting"] == "")
    speech = " ".join("word%d" % i for i in range(400))
    d.say(speech); d.say("short after long")
    check("a long speech is sent by itself, and what follows it too", d.until(lambda s: said()[-1:] == ["short after long"] and s["phase"] == "idle", 12)
          and said()[-2] == speech, (d.state(), [len(x) for x in said()[-2:]]))
    put("notices", "")
    check("no notice while it is on the screen", got("notices") == "", got("notices"))
    d.say("permission please")
    check("a permission prompt shows as waiting", d.until(lambda s: s["phase"] == "waiting"))
    before = got("keys")
    d.say("yes"); time.sleep(1)
    check("nothing is ever typed into a permission prompt", got("keys") == before and d.state()["queued"] == 1, got("keys")[-200:])
    subprocess.run(["tmux", "-S", W + "/omamobile-agent/tmux", "send-keys", "-t", "agent", "Enter"], env=ENV)
    check("after the owner's answer the words follow", d.until(lambda s: said()[-1:] == ["yes"] and s["phase"] == "idle"), said())
    subprocess.run(["tmux", "-S", W + "/omamobile-agent/tmux", "send-keys", "-t", "agent", "my draft"], env=ENV); time.sleep(.2)
    d.say("spoken")
    check("a draft in the line is left alone", d.until(lambda s: "wait" in s["note"]) and said()[-1] == "yes", d.state())
    subprocess.run(["tmux", "-S", W + "/omamobile-agent/tmux", "send-keys", "-t", "agent", "Enter"], env=ENV)
    check("then the words follow", d.until(lambda s: said()[-2:] == ["my draft", "spoken"] and s["phase"] == "idle"), said())
    put("lock", "true\n"); d.say("while locked"); time.sleep(1)
    check("nothing is sent on a locked phone", said()[-1] == "spoken" and d.state()["queued"] == 1)
    put("lock", "false\n")
    check("it follows after unlocking", d.until(lambda s: said()[-1] == "while locked" and s["phase"] == "idle", 9))
    put("lock", ""); d.say("no answer"); time.sleep(.6)
    check("a lock that doesn't answer counts as locked", said()[-1] == "while locked"); put("lock", "false\n")
    d.until(lambda s: said()[-1] == "no answer" and s["phase"] == "idle", 9)
    first = d.state()["session"]
    d.say("new topic, how late is it")
    check("new topic: a new conversation gets the rest", d.until(lambda s: said()[-1] == "how late is it" and s["phase"] == "idle" and s["session"] != first), said())
    second = d.state()["session"]
    d.say("new topic"); d.until(lambda s: s["session"] not in ("", second))
    d.say("go on with what we had")
    check("go on with what we had: the last conversation", d.until(lambda s: s["session"] == second), (second, d.state()))
    check("hooks say nothing to the session", got("hook-output") == "")
    d.until(lambda s: s["phase"] == "idle" and not s["queued"]); time.sleep(.5)
    cpu = lambda: sum(int(x) for x in open("/proc/%d/stat" % d.p.pid).read().rsplit(")", 1)[1].split()[11:15])
    before = cpu(); time.sleep(3)
    check("a waiting desk uses no processor time (it once span, 2026-12-29)", cpu() - before <= 2, cpu() - before)
    # somebody else's words
    env = dict(ENV); n = len(said())
    subprocess.run(["sh", "-c", 'printf \'{"say":"not mine"}\\n\' | perl -MIO::Socket::UNIX -e \'$s=IO::Socket::UNIX->new($ARGV[0]);print $s <STDIN>\' "$0"', W + "/omamobile-agent/desk"], env=env)
    time.sleep(.5)
    check("only the shell hands in words", len(said()) == n)
    subprocess.run(["tmux", "-S", W + "/omamobile-agent/tmux", "respawn-pane", "-k", "-t", "agent", "true"], env=ENV)
    try: d.p.wait(8); gone = True
    except subprocess.TimeoutExpired: gone = False
    check("when Claude Code ends, the desk does too", gone and not os.path.exists(W + "/omamobile-agent/desk"))
finally:
    d.end()
check("the end takes the session with it", subprocess.run(["tmux", "-S", W + "/omamobile-agent/tmux", "has-session"], capture_output=True, env=ENV).returncode != 0)

# only the desk was stopped (an update): the same conversation; it ended by itself: a new one
d = Shell(); d.say("remember this"); d.until(lambda s: s["answer"] != "" and s["phase"] == "idle"); kept = d.state()["session"]; d.end()
d = Shell(); check("after an update the conversation goes on", kept and d.until(lambda s: s["phase"] == "idle" and s["session"] == kept), (kept, d.state()))
d.send(stop=True); d.p.wait(10)
d = Shell(); check("one that was ended is not taken up again", d.until(lambda s: s["phase"] == "idle" and s["session"]) and d.state()["session"] != kept, d.state()); d.end()
last = json.load(open(W + "/state/omamobile/agent.json")); put("state/omamobile/agent.json", json.dumps(dict(last, at=int(time.time()) - 3700, over=False)))
d = Shell(); check("nor one from more than an hour ago", d.until(lambda s: s["phase"] == "idle" and s["session"]) and d.state()["session"] != last["session"], d.state()); d.end()

# the hour, shortened: 60 s is the least the config takes, so the desk is asked directly
class T(A.Desk):
    def start(self, resume=""): self.phase = "idle"; self.fresh = True; self.touch()
t = T(); t.start()
t.last_use -= A.KEEP + 1
check("an hour after the last use it is over", t.expired())
for name, value in (("phase", "working"), ("phase", "waiting"), ("question", True), ("agents", 1), ("background", True), ("queue", [("say", "x")])):
    old = getattr(t, name); setattr(t, name, value)
    check("never while %s is %r" % (name, value), not t.expired()); setattr(t, name, old)
t.fresh = False; t.wake()
check("a press after the hour begins a new conversation", t.fresh and not t.expired())
t.last_use -= A.KEEP_LONG + 1
check("ten minutes are too short for a short conversation", not t.expired())
t.tokens = A.LONG
check("and enough for a long one", t.expired())

# The phone finishes before it sleeps while the desk's session works, not while it waits for the owner.
calls = []
A.hold = lambda verb, *args: calls.append(verb)
t = T(); t.start()
def holds(**state):
    t.phase, t.pending, t.agents, t.background = "idle", None, 0, False
    for name, value in state.items(): setattr(t, name, value)
    t.hold()
    return t.held is not None
for state, want in (({"phase": "working"}, True), ({"phase": "waiting"}, False), ({}, False), ({"background": True}, True),
                    ({"agents": 1}, True), ({"phase": "waiting", "agents": 1}, False), ({"pending": "words"}, True), ({}, False)):
    check("holds the phone awake: %s for %r" % (want, state), holds(**state) == want)
holds(phase="working"); holds(phase="working")
check("taken and dropped once at each change", calls[-2:] == ["drop", "take"], calls)
t.hold(False)
check("dropped when the desk ends", calls[-1] == "drop" and t.held is None, calls)

shutil.rmtree(W, ignore_errors=True)
sys.exit(1 if failed else 0)
