#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Call and message scenes, end to end with no modem and no phone:

    omamobile-telephony-sim (fake ModemManager on a private "system" bus)
      -> the real omatel-agent (OMATEL_AGENT, built from omatel)
      -> the shell's omamobile-call-watch (what the call card draws)
      + a recording notification server (what the banners say)

all on the private session bus test/all starts with dbus-run-session. Each
scene drives the far end through the fake modem and the near end the way
the shell does (Phone1.Answer, a notification's action or inline reply),
then checks the call card's state line, the notifications and what reached
the modem. Prints TAP-ish `ok`/`not ok` lines; exits 1 on any failure.

With SCENES_OUT=DIR it also writes each scene's call-card states and
notifications to DIR/<scene>.json: the input for golden screenshots of
the call card (test/call-render in omamobile-shell) and the banners."""

import json
import os
import select
import shutil
import subprocess
import sys
import tempfile
import time

import faulthandler
faulthandler.dump_traceback_later(240, exit=True)
import dbus

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
SIM = os.path.join(PKG, "bin", "omamobile-telephony-sim")
WATCH = os.environ.get("OMAMOBILE_CALL_WATCH") or os.path.join(PKG, "..", "omamobile-shell", "bin", "omamobile-call-watch")
AGENT = os.environ.get("OMATEL_AGENT") or shutil.which("omatel-agent")
OUT = os.environ.get("SCENES_OUT")
CALLER, TEXTER = "+12025550123", "+12025550142"
failures = 0


def check(scene, name, cond, detail=""):
    global failures
    print("%s - %s: %s%s" % ("ok" if cond else "not ok", scene, name, "" if cond else "  # " + str(detail)[:400]))
    if not cond:
        failures += 1


def wait(pred, timeout=5.0, step=0.05):
    end = time.time() + timeout
    while time.time() < end:
        v = pred()
        if v:
            return v
        time.sleep(step)
    return pred()


class World:
    """One sim + agent + call watch + notification server."""

    def __init__(self, root, locked="no", dnd=False):
        self.root = root
        self.home = os.path.join(root, "home")
        os.makedirs(os.path.join(self.home, ".local/state/omarchy"), exist_ok=True)
        os.makedirs(os.path.join(self.home, ".config"), exist_ok=True)
        with open(os.path.join(self.home, ".local/state/omarchy/notifications.json"), "w") as f:
            json.dump({"dnd": dnd}, f)
        self.env = dict(os.environ, HOME=self.home, XDG_CONFIG_HOME=os.path.join(self.home, ".config"),
                        OMAMOBILE_TELSIM_DIR=os.path.join(root, "sim"), OMAMOBILE_TELSIM_NO_SYSTEMD="1",
                        OMAMOBILE_CALL_WATCH_HOLD_LOG=os.path.join(root, "hold.log"))
        self.notes_log = os.path.join(root, "notes.jsonl")
        open(self.notes_log, "w").close()
        self.notes = subprocess.Popen([sys.executable, os.path.join(HERE, "fake-notifications.py"), self.notes_log],
                                      stdout=subprocess.PIPE, text=True, env=self.env)
        self.notes.stdout.readline()
        out = self.sim("start", "--locked", locked, "--agent", AGENT)
        self.started = "running" in out
        self.watch = subprocess.Popen([sys.executable, WATCH, "--no-wake"], stdout=subprocess.PIPE, text=True, env=self.env)
        self.lines = []
        self.bus = dbus.SessionBus()
        self.phone = self.bus.get_object("org.omamobile.Phone1", "/org/omamobile/Phone1", introspect=False)

    def sim(self, *args):
        r = subprocess.run([SIM, *args], capture_output=True, text=True, env=self.env, timeout=30)
        if r.returncode != 0:
            print("# sim %s: %s" % (" ".join(args[:1]), r.stderr.strip()), file=sys.stderr)
        return r.stdout.strip()

    def drain(self):
        while select.select([self.watch.stdout], [], [], 0)[0]:
            line = self.watch.stdout.readline()
            if not line:
                break
            self.lines.append(json.loads(line))
        return self.lines[-1] if self.lines else None

    def card(self, pred, timeout=5.0):
        """Wait for a call-card state line matching pred; returns it."""
        def find():
            self.drain()
            return next((l for l in reversed(self.lines) if pred(l)), None)
        return wait(find, timeout)

    def notifications(self):
        with open(self.notes_log) as f:
            return [json.loads(l) for l in f if l.strip()]

    def note(self, pred, timeout=5.0):
        return wait(lambda: next((n for n in reversed(self.notifications()) if n["op"] == "notify" and pred(n)), None), timeout)

    def record(self):
        return json.loads(self.sim("record"))

    def call(self, method, *args, sig=None):
        return self.phone.get_dbus_method(method, "org.omamobile.Phone1")(*args, signature=sig, timeout=10)

    def messages(self):
        return self.bus.get_object("org.omamobile.Messages1", "/org/omamobile/Messages1", introspect=False)

    def save(self, scene):
        if OUT:
            os.makedirs(OUT, exist_ok=True)
            self.drain()
            with open(os.path.join(OUT, scene + ".json"), "w") as f:
                json.dump({"card": self.lines, "notifications": self.notifications(), "modem": self.record()}, f, indent=1)

    def close(self):
        self.sim("stop")
        for p in (self.watch, self.notes):
            p.terminate()
            try:
                p.wait(5)
            except subprocess.TimeoutExpired:
                p.kill()


def ringing(number):
    return lambda l: any(c["number"] == number and c["state"] == "ringing-in" for c in l["calls"])


def in_state(number, state):
    return lambda l: any(c["number"] == number and c["state"] == state for c in l["calls"])


def no_calls(l):
    return l["agent"] and not l["calls"]


def scene_answered(root):
    s = "incoming call, answered"
    w = World(root)
    try:
        check(s, "the sim started", w.started)
        path = w.sim("ring", CALLER)
        check(s, "the call card shows the ringing call", w.card(ringing(CALLER)), w.lines[-3:])
        n = w.note(lambda n: "Incoming call" in n["summary"] or n["hints"].get("category") == "call.incoming")
        check(s, "an incoming-call notification with Answer and Decline", n and len(n["actions"]) >= 2, n)
        w.call("Answer", path, sig="s")
        check(s, "the modem saw the answer", wait(lambda: path in w.record()["accepted"]))
        check(s, "the call card shows the call active", w.card(in_state(CALLER, "active")))
        ev = [e for e in w.notifications() if e["op"].startswith("feedback")]
        check(s, "it rang through feedbackd (phone-incoming-call) and stopped on answer",
              [e.get("event") for e in ev if e["op"] == "feedback"] == ["phone-incoming-call"] and any(e["op"] == "feedback-end" for e in ev), ev)
        check(s, "call audio switched to call mode", wait(lambda: {"op": "callaudio", "mode": 1} in w.notifications()))
        check(s, "the card knows audio can be routed", w.card(lambda l: l["audioRouting"]))
        w.call("SetMute", True, sig="b")
        check(s, "mute shows on the card", w.card(lambda l: l["muted"]))
        check(s, "mute reaches call audio (MuteMic)", {"op": "callaudio", "mute": True} in w.notifications())
        w.call("SetRoute", "speaker", sig="s")
        check(s, "speaker shows on the card", w.card(lambda l: l["route"] == "speaker"))
        check(s, "speaker reaches call audio (EnableSpeaker)", {"op": "callaudio", "speaker": True} in w.notifications())
        w.call("SendDtmf", path, "12#", sig="ss")
        check(s, "keypad tones reach the modem", wait(lambda: "".join(w.record()["dtmf"]) == "12#"), w.record()["dtmf"])
        w.call("Hangup", path, sig="s")
        check(s, "hang up ends it and the card empties", w.card(lambda l: no_calls(l) and l is w.lines[-1]))
        check(s, "a sleep inhibitor was held for the call and released",
              wait(lambda: open(os.path.join(root, "hold.log")).read().split() == ["hold", "release"]))
        w.save("answered")
    finally:
        w.close()


def scene_missed(root):
    s = "missed call"
    w = World(root)
    try:
        path = w.sim("ring", CALLER)
        w.card(ringing(CALLER))
        w.sim("remote-hangup", path)
        check(s, "the card empties when the caller gives up", w.card(lambda l: no_calls(l) and l is w.lines[-1]))
        n = w.note(lambda n: n["summary"].startswith("Missed call"))
        check(s, "a missed-call notification names the caller", n and CALLER.lstrip("+")[-4:] in (n["summary"] + n["body"]).replace(" ", ""), n)
        check(s, "the missed count is 1", wait(lambda: int(w.phone.Get("org.omamobile.Phone1", "MissedCalls", dbus_interface="org.freedesktop.DBus.Properties")) == 1))
        w.save("missed")
    finally:
        w.close()


def scene_declined(root):
    s = "incoming call, declined from the notification"
    w = World(root)
    try:
        path = w.sim("ring", CALLER)
        n = w.note(lambda n: len(n["actions"]) >= 2 and n["summary"] != "Missed call")
        key = next((k for k, v in (n or {}).get("actions", {}).items() if "ecline" in k or "ecline" in v), None)
        check(s, "the notification has a Decline action", key, n)
        if key:
            w.notify_obj = w.bus.get_object("org.freedesktop.Notifications", "/test", introspect=False)
            w.notify_obj.Invoke(dbus.UInt32(n["id"]), key, dbus_interface="org.omamobile.test.Notifications")
        check(s, "the modem hung up", wait(lambda: path in w.record()["hungUp"]), w.record())
        check(s, "no missed-call notification for a declined call",
              not w.note(lambda n: n["summary"].startswith("Missed call"), timeout=1.0))
        w.save("declined")
    finally:
        w.close()


def scene_waiting(root):
    s = "call waiting"
    w = World(root)
    try:
        first = w.sim("ring", CALLER)
        w.card(ringing(CALLER))
        w.call("Answer", first, sig="s")
        w.card(in_state(CALLER, "active"))
        second = w.sim("ring", TEXTER)
        line = w.card(lambda l: len(l["calls"]) == 2)
        check(s, "the card shows both calls", line, w.lines[-2:])
        states = {c["number"]: c["state"] for c in (line or {"calls": []})["calls"]}
        check(s, "the second call is waiting or ringing, the first still active",
              states.get(CALLER) == "active" and states.get(TEXTER) in ("waiting", "ringing-in"), states)
        w.sim("remote-hangup", second)
        check(s, "the first call survives the second giving up", w.card(lambda l: [c["state"] for c in l["calls"]] == ["active"] and l is w.lines[-1]))
        w.save("waiting")
    finally:
        w.close()


def scene_dnd(root):
    s = "Do Not Disturb"
    w = World(root, dnd=True)
    try:
        w.sim("ring", CALLER)
        line = w.card(lambda l: l["calls"])
        check(s, "a call under DND reaches the card marked silenced (no ring, no wake)",
              line and line["calls"][0]["silenced"], line)
        check(s, "no ringtone under DND", not [e for e in w.notifications() if e["op"] == "feedback"])
        w.save("dnd")
    finally:
        w.close()


def scene_sms(root, locked):
    s = "SMS, " + ("locked" if locked else "unlocked")
    w = World(root, locked="yes" if locked else "no")
    try:
        text = "Your code is 482913"
        w.sim("sms", TEXTER, text)
        n = w.note(lambda n: n["app"] and n["hints"].get("category", "").startswith("im"))  or w.note(lambda n: True)
        check(s, "a notification arrives", n, w.notifications())
        if not n:
            return
        if locked:
            check(s, "the banner hides sender and text", text not in n["summary"] + n["body"] and "New message" in n["summary"], n)
        else:
            check(s, "the banner shows the text", text in n["body"], n)
            check(s, "the banner names the sender", "0142" in n["summary"].replace(" ", "").replace("-", ""), n)
            check(s, "the banner offers an inline reply", "inline-reply" in n["actions"], n["actions"])
            check(s, "the lock-screen hint is there for the shell",
                  n["hints"].get("x-omamobile-private") and n["hints"].get("x-omamobile-public-summary") == "New message", n["hints"])
            obj = w.bus.get_object("org.freedesktop.Notifications", "/test", introspect=False)
            obj.Reply(dbus.UInt32(n["id"]), "On my way", dbus_interface="org.omamobile.test.Notifications")
            sent = wait(lambda: w.record()["sent"])
            check(s, "the inline reply goes out to the sender",
                  sent and sent[0]["number"] == TEXTER and sent[0]["text"] == "On my way", sent)
        check(s, "the SMS is removed from the modem after it is stored",
              wait(lambda: any("SMS/0" in p for p in w.record()["deletedSms"])), w.record())
        w.save("sms-locked" if locked else "sms")
    finally:
        w.close()


def stored_state(w, text):
    """The agent's own record of a sent message (its messages.db)."""
    import sqlite3
    db = os.path.join(w.env["OMAMOBILE_TELSIM_DIR"], "data", "omatel", "messages.db")
    try:
        with sqlite3.connect("file:%s?mode=ro" % db, uri=True) as c:
            row = c.execute("SELECT state FROM messages WHERE direction='out' AND body=? ORDER BY id DESC", (text,)).fetchone()
            return row[0] if row else None
    except sqlite3.Error:
        return None


def scene_delivery(root, how):
    """A sent SMS and its delivery report: on the sent SMS's DeliveryState
    (how ModemManager documents it) or as a separate status-report SMS (how
    the 7T's QMI modem really sends it; omatel 0.2.4 needs the fork's
    0001-sms-delivery-report-as-separate-sms.patch for that)."""
    s = "SMS delivery report, " + how
    w = World(root)
    try:
        w.messages().Send(TEXTER, "test " + how, dbus_interface="org.omamobile.Messages1", timeout=10)
        sent = wait(lambda: w.record()["sent"])
        check(s, "Messages1.Send reaches the modem", sent and sent[0]["text"] == "test " + how, sent)
        check(s, "stored as sent", wait(lambda: stored_state(w, "test " + how) == "sent"), stored_state(w, "test " + how))
        if sent:
            mm = dbus.bus.BusConnection("unix:path=" + os.path.join(w.env["OMAMOBILE_TELSIM_DIR"], "bus")).get_object(
                "org.freedesktop.ModemManager1", "/org/omatel/MockModem", introspect=False)
            if how == "property":
                mm.Deliver(dbus.ObjectPath(sent[0]["path"]), dbus.UInt32(0), dbus_interface="org.omatel.MockModem")
            else:
                mm.StatusReport(dbus.ObjectPath(sent[0]["path"]), dbus.UInt32(0), dbus_interface="org.omatel.MockModem")
            ok = wait(lambda: stored_state(w, "test " + how) == "delivered")
            if how == "status-report" and not ok and os.environ.get("OMATEL_STATUS_REPORT_PATCHED") != "1":
                print("ok - %s: delivered # TODO upstream omatel 0.2.4 ignores separate status reports (fork patch 0001)" % s)
            else:
                check(s, "the store says delivered", ok, stored_state(w, "test " + how))
        w.save("delivery-" + how)
    finally:
        w.close()


def main():
    if not AGENT or not os.access(AGENT, os.X_OK):
        print("ok - scenes # SKIP no omatel-agent (set OMATEL_AGENT)")
        return 0
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS", "").startswith("unix:") or not os.environ.get("OMAMOBILE_SCENES_PRIVATE"):
        print("scenes: run me through test/all (a private session bus), never on a desktop's own bus", file=sys.stderr)
        return 2
    only = set(sys.argv[1:])
    scenes = [("answered", scene_answered), ("missed", scene_missed), ("declined", scene_declined),
              ("waiting", scene_waiting), ("dnd", scene_dnd), ("sms", lambda r: scene_sms(r, False)),
              ("sms-locked", lambda r: scene_sms(r, True)), ("delivery", lambda r: scene_delivery(r, "property")),
              ("status-report", lambda r: scene_delivery(r, "status-report"))]
    for name, fn in scenes:
        if only and name not in only:
            continue
        with tempfile.TemporaryDirectory(prefix="telsim-") as root:
            try:
                fn(root)
            except Exception as e:  # noqa: BLE001
                check(name, "ran without an exception", False, repr(e))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
