# Part of test/bubble-route.py (exec'd there: uses its check(), tool(), fake(), reset_log(), logged(), log, cfg).
# Bubble v3 (2026-12-20): `plan` is local rules only and never runs a model; `claude -p` runs only from `ask`.
# Regression `bubble-no-implicit-cloud` (tests/regressions.yaml): every claude call below is recorded by a fake.

CLAUDE_LOG = os.path.join(t, "claude-calls")
fake("claude", 'echo "claude $*" >> "%s"\nprintf \'{"is_error":false,"structured_output":{"category":"other",'
               '"tool":"none","reply":"ok"}}\'\n' % CLAUDE_LOG)


def n_calls():
    return claude_calls().count("claude -p")


def claude_calls():
    try:
        with open(CLAUDE_LOG) as f:
            return f.read()
    except OSError:
        return ""


def local(text, env=None):
    rc, p = plan_of(text, env=dict({"OMAMOBILE_BUBBLE_DRYRUN": "1"}, **(env or {})), cmd="plan")
    return rc, p


# (utterance, expected tool, setting_id, value / app)
MATCH = [
    ("set brightness to 40", "setting", "display.brightness", "40"),
    ("Set the brightness to 40 percent", "setting", "display.brightness", "40"),
    ("brightness 75", "setting", "display.brightness", "75"),
    ("please set brightness to fifty", "setting", "display.brightness", "50"),
    ("turn on the hotspot", "setting", "connectivity.hotspot", "true"),
    ("Turn on Wi-Fi hotspot.", "setting", "connectivity.hotspot", "true"),
    ("hotspot off", "setting", "connectivity.hotspot", "false"),
    ("wifi off", "setting", "connectivity.wifi", "false"),
    ("Turn off Wi-Fi", "setting", "connectivity.wifi", "false"),
    ("can you switch the wifi on please", "setting", "connectivity.wifi", "true"),
    ("turn bluetooth on", "setting", "connectivity.bluetooth", "true"),
    ("disable mobile data", "setting", "connectivity.mobile_data", "false"),
    ("do not disturb on", "setting", "notifications.dnd", "true"),
    ("turn off night light", "setting", "display.nightlight", "false"),
    ("silent mode", "setting", "sound.mode", "silent"),
    ("Put the phone on silent", "setting", "sound.mode", "silent"),
    ("vibrate mode", "setting", "sound.mode", "vibrate"),
    ("normal mode", "setting", "sound.mode", "ring"),
    ("set volume to 30", "setting", "sound.volume.media", "30"),
    ("ring volume to 60 percent", "setting", "sound.volume.ring", "60"),
    ("volume up", "volume", None, "up"),
    ("turn the volume down", "volume", None, "down"),
    ("make it louder", "volume", None, "up"),
    ("open camera", "open_app", None, "camera"),
    ("take a photo", "open_app", None, "camera"),
    ("launch firefox", "open_app", None, "firefox"),
    ("call Ramya", "call", None, None),
    ("Call mom please", "call", None, None),
    ("text Ramya saying I'll be late", "sms", None, None),
    ("set an alarm for 7:30 am", "alarm", None, "07:30"),
    ("wake me up at 6 pm", "alarm", None, "18:00"),
    ("set an alarm in 10 minutes", "alarm", None, "+10m"),
    ("Set a timer for 10 minutes.", "timer", None, "600s"),
    ("timer for five minutes", "timer", None, "300s"),
    ("start a 90 second timer", "timer", None, "90s"),
    ("a ten-minute timer", "timer", None, "600s"),
    ("set a timer for half an hour", "timer", None, "1800s"),
    ("start a timer for an hour", "timer", None, "3600s"),
    ("stop the timer", "timer", None, "stop"),
    ("Directions to the Railway Station", "map", None, "the Railway Station"),
    ("navigate to MG Road", "map", None, "MG Road"),
    ("show me Cubbon Park on the map", "map", None, "Cubbon Park"),
]
for text, tool_, sid, val in MATCH:
    rc, p = local(text)
    ok = p.get("category") == "phone" and p.get("tool") == tool_ and p.get("model") == "local"
    if sid:
        ok = ok and p.get("setting_id") == sid
    if val is not None:
        ok = ok and val in (p.get("value"), p.get("app"), p.get("when"))
    check("local grammar: %r -> %s" % (text, tool_), ok, json.dumps(p)[:300])

# Near misses and things that must go to the user, not to a rule (and never to a model).
NO_MATCH = [
    "airplane mode on",                       # deliberately outside the allowlist
    "turn on the wifi analyzer app",          # the whole utterance must match
    "turn on flashlight",
    "call me a taxi",
    "call back",
    "text mom",                               # no message
    "set an alarm for the thing",
    "set an alarm for 25:00",
    "set brightness",
    "brightness is too low",
    "the brightness keeps changing by itself",
    "open a github issue",
    "open the door",
    "start a timer",
    "directions",
    "take me home",
    "set a timer for 0 minutes",
    "set a timer for 30 hours",
    "what's the weather like",
    "debug why wifi drops after suspend",
    "volume",
    "up",
    "ring",
    "mute the argument",
    "turn wifi",
    "how do I turn off wifi",
    "I want to take a break",
    "hotspot is not working",
    "bluetooth keeps disconnecting",
    "silent night",
    "wifi",
]
for text in NO_MATCH:
    rc, p = local(text)
    check("local grammar: %r does NOT match" % text, p.get("category") == "unmatched" and rc == 0
          and not p.get("tool"), json.dumps(p)[:300])

rc, p = local("set the volume to 400")
check("an out-of-range level is refused locally (no cloud either)", rc == 4 and p.get("refused"), json.dumps(p))
rc, p = local("set brightness to 3")
check("a brightness below the floor is refused, not guessed", rc == 4 and p.get("refused"), json.dumps(p))
rc, p = local("Call 112")
check("emergency numbers are refused locally", rc == 4 and p.get("refused"), json.dumps(p))
rc, p = local("call Arun")
check("an ambiguous contact is refused locally", rc == 4 and p.get("refused") and len(p.get("candidates", [])) == 2, json.dumps(p))

# So does everything else that cuts a connection, both ways of saying it; turning one on does not.
for words in ("wifi off", "turn off bluetooth", "disable mobile data"):
    rc, p = local(words)
    check(words + " wants a confirm step", p.get("confirm") is True and p.get("summary", "").startswith("Turn off "), json.dumps(p))
    reset_log()
    rc, so, _ = tool("run", json.dumps(dict(p, confirm=False)))
    check(words + " without --confirmed does nothing", rc == 3 and "omamobile-set" not in logged(), so)
for words in ("turn on wifi", "bluetooth on", "enable mobile data", "do not disturb on"):
    check(words + " runs at once", local(words)[1].get("confirm") is False)

# The hotspot drops the Wi-Fi client link: it needs a confirm, even though the words came from a rule.
reset_log()
rc, p = local("turn on the hotspot")
check("hotspot plan wants a confirm step", p.get("confirm") is True, json.dumps(p))
rc, so, _ = tool("run", json.dumps(p))
check("hotspot without --confirmed does nothing", rc == 3 and "omamobile-set" not in logged(), so)
rc, so, _ = tool("run", json.dumps(p), "--confirmed")
check("hotspot confirmed goes through omamobile-set connectivity.hotspot true",
      "omamobile-set set connectivity.hotspot true --actor bubble" in logged(), logged())

# volume up/down and the sound mode (the feedbackd profile) reach the right backend.
reset_log()
fake("omamobile-volume", 'echo "omamobile-volume $*" >> "%s"\n' % log)
rc, p = local("volume down")
tool("run", json.dumps(p))
check("volume down runs omamobile-volume down", "omamobile-volume down" in logged(), logged())
reset_log()
rc, p = local("silent mode")
tool("run", json.dumps(p))
check("silent mode runs omamobile-set sound.mode silent", "omamobile-set set sound.mode silent" in logged(), logged())
reset_log()
rc, p = local("take a photo")
tool("run", json.dumps(p))
check("the camera goes through omamobile-bubble act open camera", "omamobile-bubble act open camera" in logged(), logged())

# ---- bubble-no-implicit-cloud ---------------------------------------------------------------------------
# With the real backend selected and a recording fake `claude` on PATH: nothing but `ask` may run it.
real = {"OMAMOBILE_BUBBLE_LLM": "claude"}
with open(cfg, "w") as f:
    json.dump({"llm": "claude", "workHost": "daresso"}, f)
for text in [m[0] for m in MATCH] + NO_MATCH + ["What's the capital of Australia", "Feedback: the keyboard is too small"]:
    local(text, env=real)
    tool("plan", text, env=real)
check("bubble-no-implicit-cloud: `plan` never runs claude, matched or not (%d utterances)"
      % (len(MATCH) + len(NO_MATCH) + 2), claude_calls() == "", claude_calls())

rc, p = local("what is the capital of Australia", env=real)
check("an unmatched utterance returns the words with no action and no cloud call",
      p.get("category") == "unmatched" and p.get("text") == "what is the capital of Australia"
      and claude_calls() == "", json.dumps(p))
rc, so, _ = tool("run", json.dumps(p), env=real)
check("running an unmatched plan does nothing", rc == 2 and claude_calls() == "", so)

# `run` of a phone plan, a work plan without --confirmed, and a type plan never call claude either.
rc, p = local("turn off wifi", env=real)
tool("run", json.dumps(p), env=real)
check("running a local plan does not call claude", claude_calls() == "")

rc, so, _ = tool("ask", "what is the capital of Australia", env=real)
check("`ask` is the one place claude runs (Haiku, no tools)", "claude -p --model claude-haiku-5-5" in claude_calls()
      and n_calls() == 1, claude_calls())
with open(cfg, "w") as f:
    json.dump({"llm": "claude", "allowCloud": False}, f)
rc, so, _ = tool("ask", "what is the capital of Australia", env=real)
check("allowCloud:false in bubble.json switches Ask Claude off", rc == 1 and "switched off" in so
      and n_calls() == 1, so)
with open(cfg, "w") as f:
    json.dump({"llm": "mock", "workHost": "daresso"}, f)

# Type into app: the words become keystrokes through omamobile-bubble act type; no model.
reset_log()
rc, so, _ = tool("run", json.dumps({"ok": True, "category": "type", "text": "hello there"}), env=real)
check("Type into app runs omamobile-bubble act type", "omamobile-bubble act type hello there" in logged()
      and n_calls() == 1, logged())

# No other code path in this package reaches the model.
with open(TOOL) as f:
    src = f.read()
check("claude_classify has exactly one caller (classify), reached only from plan(allow_cloud=True)",
      src.count("claude_classify(") == 2 and "allow_cloud" in src)

# The grammar table lists itself; every example matches its own rule.
rc, so, _ = tool("grammar")
g = json.loads(so)
check("grammar lists at least 10 rules", rc == 0 and len(g) >= 10, so[:200])
for r in g:
    for ex in r["examples"]:
        rc, p = local(ex)
        check("grammar example %r hits rule %r" % (ex, r["name"]), p.get("rule") == r["name"], json.dumps(p)[:200])
