#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-voice-agent with a fake Claude and fake phone commands: nothing real is called, no network."""
import json, os, shutil, socket, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.realpath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-voice-agent")
W = tempfile.mkdtemp()
B, LOG = W + "/bin", W + "/log"
os.makedirs(B)
FAKE = """#!/bin/sh
echo "$(basename "$0") $*" >> "$LOG"
"""
for name in ("busctl", "omamobile-volume", "omamobile-bubble", "mobile-os", "systemd-run", "gio"):
    open(B + "/" + name, "w").write(FAKE)
open(B + "/omamobile-set", "w").write(FAKE + '[ "$1" = get ] && echo 40; exit 0\n')
open(B + "/omarchy-shell", "w").write("#!/bin/sh\ncat \"$LOCK\"\n")
# Claude: starts the MCP server it is given, and for a sentence like `TOOL call {"who": ...}` calls that tool.
open(B + "/claude", "w").write("""#!/usr/bin/env python3
import json, os, subprocess, sys
a = sys.argv
open(os.environ.get("LOG", "") or os.path.dirname(sys.argv[0]) + "/../log", "a").write("claude started\\n")
open(os.path.dirname(sys.argv[0]) + "/../claude.json", "w").write(json.dumps({"argv": a, "env": dict(os.environ)}))
c = json.loads(a[a.index("--mcp-config") + 1])["mcpServers"]["phone"]
m = subprocess.Popen([c["command"]] + c["args"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1,
                     env=dict(os.environ, **c["env"]))
n = 0
def rpc(method, **params):
    global n
    n += 1
    m.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params}) + "\\n")
    return json.loads(m.stdout.readline())["result"]
rpc("initialize", protocolVersion="2025-06-18")
names = [t["name"] for t in rpc("tools/list")["tools"]]
for line in sys.stdin:
    w = json.loads(line)["message"]["content"].split("] ", 1)[1]
    if w.startswith("TOOL "):
        _, name, args = w.split(" ", 2)
        r = rpc("tools/call", name=name, arguments=json.loads(args))
        say = r["content"][0]["text"]
    elif w in ("HANG", "DEAF"):
        print(json.dumps({"type": "stream_event", "event": {"type": "message_start"}}))
        print(json.dumps({"type": "stream_event", "event": {"delta": {"type": "text_delta", "text": "Once upon"}}}), flush=True)
        while json.loads(sys.stdin.readline() or "{}").get("type") != "control_request" or w == "DEAF":
            pass
        print(json.dumps({"type": "result", "result": "cut off", "is_error": True}), flush=True)
        continue
    else:
        say = "tools: " + " ".join(names)
    print(json.dumps({"type": "result", "result": say, "is_error": False}), flush=True)
""")
for f in os.listdir(B):
    os.chmod(B + "/" + f, 0o755)
os.makedirs(W + "/contacts/a"); os.makedirs(W + "/config/omamobile"); os.makedirs(W + "/run", 0o700)
for i, (name, num) in enumerate((("Testy Example", "+15550100"), ("Sam One", "+15550101"), ("Sam Two", "+15550102"))):
    open(W + "/contacts/a/%d.vcf" % i, "w").write("BEGIN:VCARD\nFN:%s\nTEL;TYPE=CELL:%s\nEND:VCARD\n" % (name, num))
CONF = W + "/config/omamobile/voice-agent.json"
ENV = dict(os.environ, HOME=W, PATH=B + ":" + os.environ["PATH"], LOG=LOG, LOCK=W + "/lock", XDG_RUNTIME_DIR=W + "/run",
           XDG_CONFIG_HOME=W + "/config", XDG_STATE_HOME=W + "/state", OMAMOBILE_CONTACTS_DIR=W + "/contacts",
           OMAMOBILE_VOICE_AGENT_CLAUDE=B + "/claude", OMAMOBILE_BUBBLE_CONFIG=W + "/none")
failed = 0


def check(name, ok, info=""):
    global failed
    failed += not ok
    print(("ok - " if ok else "not ok - ") + "voice agent: " + name + ("" if ok else "  " + repr(info)))


def lock(state):
    open(W + "/lock", "w").write(state + "\n")


def log():
    try:
        return open(LOG).read()
    except OSError:
        return ""


def clear():
    open(LOG, "w").close()


class Front:
    def __init__(self, name="front"):
        self.s = socket.socket(socket.AF_UNIX); self.s.settimeout(8)
        self.s.connect(W + "/run/omamobile-voice-agent/" + name); self.f = self.s.makefile("rw")

    def send(self, **m):
        self.f.write(json.dumps(m) + "\n"); self.f.flush()

    def until(self, *kinds):
        seen = []
        while True:
            e = json.loads(self.f.readline()); seen.append(e)
            if e.get("event") in kinds:
                return e, seen


lock("false")
p = subprocess.run([sys.executable, "-B", TOOL, "serve"], env=ENV, capture_output=True, text=True, timeout=10)
check("off unless its config says on", p.returncode == 3 and not os.path.exists(W + "/run/omamobile-voice-agent"), p)
def conf(**more):
    json.dump(dict({"on": True, "perDay": 23}, **more), open(CONF + ".new", "w")); os.replace(CONF + ".new", CONF)


def cloud(allowed):
    json.dump({"allowCloud": allowed}, open(W + "/none.new", "w")); os.replace(W + "/none.new", W + "/none")


conf(withoutAsking=True)
desk = subprocess.Popen([sys.executable, "-B", TOOL, "serve"], env=ENV)
try:
    for _ in range(50):
        if os.path.exists(W + "/run/omamobile-voice-agent/tools"):
            break
        time.sleep(0.1)
    time.sleep(0.1)
    check("only its user can reach the sockets", oct(os.stat(W + "/run/omamobile-voice-agent").st_mode)[-3:] == "700")
    f = Front()

    clear(); f.send(say="set brightness to 40"); e, _ = f.until("done", "error")
    check("a known sentence runs at once, without Claude", e["event"] == "done" and "display.brightness 40" in log() and "claude" not in log(), (e, log()))
    clear(); f.send(say="call Testy"); c, _ = f.until("confirm")
    check("a call asks first, with the real name and number", c["text"] == "Call Testy Example (+15550100)?" and "Dial" not in log(), c)
    f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error")
    check("and dials after the tap", e["event"] == "done" and "Dial sb +15550100 false" in log(), (e, log()))
    clear(); f.send(say="call Sam"); e, _ = f.until("done", "error", "confirm")
    check("two contacts of that name: no guess", e["event"] == "error" and "Sam One, Sam Two" in e["text"], e)

    clear(); f.send(say="what can you do"); e, _ = f.until("done", "error")
    check("an unknown sentence goes to the session", e["event"] == "done" and e["by"] == "claude" and "set_setting" in e["text"], e)
    f.send(say="and again"); f.until("done", "error")
    check("one process for all sentences", log().count("claude started") == 1, log())
    j = json.load(open(W + "/claude.json")); a = j["argv"]
    check("the session has no built-in tool, settings or servers of its own",
          a[a.index("--tools") + 1] == "" and "--restricted" in a and "--strict-mcp-config" in a
          and a[a.index("--allowedTools") + 1] == "mcp__phone" and a[a.index("--permission-prompts") + 1] == "none"
          and "--dangerously-skip-permissions" not in a, a)
    check("and no key or display from the desk's environment", not [k for k in j["env"] if "ANTHROPIC" in k or "WAYLAND" in k or k == "DBUS_SESSION_BUS_ADDRESS"], sorted(j["env"]))

    for words in ("turn off wifi", 'TOOL set_setting {"id": "connectivity.mobile_data", "value": "off"}'):
        clear(); f.send(say=words); c, _ = f.until("confirm", "done", "error"); asked = c["event"] == "confirm" and "set set" not in log()
        f.send(answer=c.get("id"), yes=False); f.until("done", "error")
        check("cutting a connection waits for a tap: " + words, asked and "set set" not in log(), (c, log()))
    clear(); f.send(say='TOOL send_text {"who": "Testy", "text": "late"}'); c, _ = f.until("confirm")
    check("the session's text waits for a tap, in our words", "Testy Example (+15550100)" in c["text"] and "late" in c["text"] and "Send" not in log(), c)
    t = Front("tools"); t.send(answer=c["id"], yes=True); time.sleep(0.4)
    check("the tools' socket can't give the tap", "Send" not in log(), log())
    f.send(answer=c["id"], yes=False); e, _ = f.until("done", "error")
    check("a no sends nothing, and the session hears it", "Send" not in log() and "didn't agree" in e["text"], (e, log()))
    f.send(say='TOOL call {"who": "Testy"}'); c, _ = f.until("confirm"); f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error")
    check("the session never hears the number", e["text"] == "Done." and "Dial" in log(), (e, log()))
    clear(); f.send(say='TOOL call {"who": "Testy"}'); c, _ = f.until("confirm"); lock("true")
    f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error")
    check("a tap doesn't count once the phone is locked", "Dial" not in log() and "locked" in e["text"], (e, log()))
    lock("false")
    clear(); f.send(say="set a timer for 10 minutes"); e, _ = f.until("done", "error")
    check("a timer is the one of quick settings", e["text"] == "Done: Timer 10 min" and "mobile-os alarm add --id timer +600s Timer" in log(), (e, log()))
    f.send(say='TOOL timer {"what": "left"}'); e, _ = f.until("done", "error"); check("no timer: the session is told so", "No timer" in e["text"], e)
    clear(); f.send(say="stop the timer"); e, _ = f.until("done", "error"); check("nothing to stop: no command", "no timer is running" in e["text"] and "mobile-os" not in log(), (e, log()))
    os.makedirs(W + "/.config/mobile-os/alarms")
    open(W + "/.config/mobile-os/alarms/timer.alarm", "w").write("label = Timer\ncalendar = %s\n" % time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(time.time() + 125)))
    f.send(say='TOOL timer {"what": "left"}'); e, _ = f.until("done", "error"); check("what is left of it", e["text"].startswith("2 min"), e)
    f.send(say='TOOL timer {"what": "stop"}'); e, _ = f.until("done", "error"); check("and it can be stopped", e["text"] == "Done." and "mobile-os alarm rm timer" in log(), (e, log()))
    f.send(say='TOOL timer {"what": "30h"}'); e, _ = f.until("done", "error"); check("a timer over a day is refused", "Refused" in e["text"], e)
    for words in ("directions to the Park & Ride #2", 'TOOL map {"place": "the Park & Ride #2"}'):
        clear(); f.send(say=words); c, _ = f.until("confirm", "done", "error"); asked = "Park & Ride" in c["text"] and "gio" not in log()
        f.send(answer=c.get("id"), yes=True); e, _ = f.until("done", "error")
        check("a place goes to the map after a tap", c["event"] == "confirm" and asked and "gio open geo:0,0?q=the%20Park%20%26%20Ride%20%232\n" in log(), (c, e, log()))
    for words, want in (('TOOL call {"who": "112"}', "emergency"), ('TOOL set_setting {"id": "display.brightness", "value": "1"}', "can't set"),
                        ('TOOL set_setting {"id": "connectivity.airplane", "value": "true"}', "can't set")):
        clear(); f.send(say=words); e, _ = f.until("done", "error")
        check("refused: " + words[5:], want in e["text"] and "claude started" not in log().replace("claude started", "", 1) and "busctl" not in log() and "set set" not in log(), (e, log()))

    clear(); f.send(say="HANG"); e, _ = f.until("text"); check("the answer shows while it is written", e["text"] == "Once upon", e)
    f.send(say="no, something else"); e, seen = f.until("done", "error")
    check("new words cut the answer off, in the same conversation", e["text"].startswith("tools:") and "claude started" not in log(), (e, log()))
    clear(); f.send(say="DEAF"); f.until("text"); f.send(say="go on"); e, _ = f.until("done", "error")
    check("a session that ignores that is replaced", e["text"].startswith("tools:") and log().count("claude started") == 1, (e, log()))
    f.send(say="DEAF"); f.until("text"); f.send(say="stop"); e, _ = f.until("done", "error"); check("stop answers at once", e["text"] == "Stopped.", e)
    time.sleep(0.5); clear(); f.send(ready=True); time.sleep(1); f.send(state=True); s, _ = f.until("state")
    check("the held button starts the session, with no question to it", s["session"] and not s["busy"] and log().count("claude started") == 1, (s, log()))
    f.send(say="hello"); e, _ = f.until("done", "error"); check("and the words go to that one", log().count("claude started") == 1 and e["event"] == "done", (e, log()))
    f.send(say="HANG"); f.until("text"); f.send(say="stop"); f.until("done", "error")
    time.sleep(0.5); f.send(state=True); s, _ = f.until("state")
    check("stop ends the session at once", s["session"] is False, s)

    lock("true")
    clear(); f.send(ready=True); time.sleep(0.6); check("locked: the button starts nothing", "claude" not in log(), log())
    clear(); f.send(say="call Testy"); e, _ = f.until("done", "error", "confirm")
    check("locked: no call, not even the question", e["event"] == "error" and "Unlock" in e["text"], e)
    f.send(say="stop the timer"); e, _ = f.until("done", "error"); check("locked: a timer isn't stopped", "Unlock" in e["text"], e)
    f.send(say="turn off wifi"); e, _ = f.until("done", "error"); check("locked: no radio", "Unlock" in e["text"], e)
    f.send(say="what is my name"); e, _ = f.until("done", "error")
    check("locked: nothing reaches Claude", "Unlock" in e["text"] and "claude" not in log(), (e, log()))
    f.send(say="volume up"); e, _ = f.until("done", "error"); check("locked: the volume works", e["event"] == "done" and "omamobile-volume up" in log(), (e, log()))
    lock(""); f.send(say="turn off wifi"); e, _ = f.until("done", "error"); check("no answer from the lock counts as locked", "Unlock" in e["text"], e)
    lock("false")
    for _ in range(23):
        f.send(say="hello there"); e, _ = f.until("done", "error")
    check("the day's limit holds", "for today" in e["text"], e)
    desk.terminate(); desk.wait(10); clear()
    desk = subprocess.Popen([sys.executable, "-B", TOOL, "serve"], env=ENV); time.sleep(1.5); f = Front()
    f.send(say="hello there"); e, _ = f.until("done", "error")
    check("and still holds after the desk was started again", "for today" in e["text"] and "claude" not in log(), (e, log()))

    conf(perDay=100)
    clear(); f.send(say="what can you do"); c, _ = f.until("confirm", "done", "error"); time.sleep(0.3)
    check("without the setting an unknown sentence waits for a tap", c["event"] == "confirm" and "what can you do" in c["text"] and "claude" not in log(), (c, log()))
    f.send(answer=c["id"], yes=False); e, _ = f.until("done", "error"); check("a no keeps it on the phone", e["text"] == "Not done." and "claude" not in log(), (e, log()))
    f.send(say="what can you do"); c, _ = f.until("confirm"); lock("true"); f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error"); lock("false")
    check("a tap after locking sends nothing", "Unlock" in e["text"] and "claude" not in log(), (e, log()))
    f.send(say="what can you do"); f.until("confirm"); f.send(say="set brightness to 40"); e, _ = f.until("done", "error")
    check("newer words take the question away, and only they are answered", e["event"] == "done" and "claude" not in log(), (e, log()))
    f.send(say="what can you do"); c, _ = f.until("confirm"); f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error")
    check("a yes sends it", e.get("by") == "claude" and log().count("claude started") == 1, (e, log()))
    f.send(say="what can you do"); c, _ = f.until("confirm"); cloud(False); f.send(answer=c["id"], yes=True); e, _ = f.until("done", "error")
    check("Claude switched off while the question is up: nothing is sent", "switched off" in e["text"], e)
    conf(perDay=100, withoutAsking=True); f.send(stop=True); f.until("done"); time.sleep(0.5)
    clear(); f.send(ready=True); time.sleep(0.6); f.send(say="what can you do"); e, _ = f.until("confirm", "done", "error")
    check("allowCloud false: no word to Claude and no session, whatever the other settings", e["event"] == "error" and "switched off" in e["text"] and "claude" not in log(), (e, log()))
    f.send(say="set brightness to 40"); e, _ = f.until("done", "error"); check("and the local rules still work", e["event"] == "done", e)
finally:
    desk.terminate(); desk.wait(10)
    shutil.rmtree(W, ignore_errors=True)
sys.exit(1 if failed else 0)
