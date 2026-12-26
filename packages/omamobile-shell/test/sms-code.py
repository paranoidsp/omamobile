#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""bin/omamobile-sms-code: which messages carry a code, the offer's file, and
the watcher against a fake agent on a private bus (dbus-run-session). Every
message here is made up."""
import importlib.machinery
import importlib.util
import json
import os
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "bin", "omamobile-sms-code")
loader = importlib.machinery.SourceFileLoader("sms_code", TOOL)
mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("sms_code", loader))
loader.exec_module(mod)
bad = 0


def ok(cond, what):
    global bad
    bad += not cond
    print(("ok - " if cond else "not ok - ") + what)


CODES = [
    ("123456", "123456 is your OTP for login to Example Bank. Valid for 10 minutes. Do not share it with anyone."),
    ("482913", "Your OTP for the transaction of INR 2,500.00 at EXAMPLE STORE on card ending 1234 is 482913. Never share your OTP."),
    ("7741", "OTP: 7741"),
    ("551209", "G-551209 is your Google verification code."),
    ("123456", "123-456 is your Example code. Don't share it."),
    ("123456", "Your Example code: 123 456. You can also tap on this link to verify your phone: v.example.com/123456"),
    ("90210", "Your verification code is 90210"),
    ("8080", "Use 8080 as your login code for Example. It expires in 5 min."),
    ("A7K9Q", "Your Example Guard code is A7K9Q"),
    ("747723", "Your example.com code is 747723.\n\n@example.com #747723"),
    ("640118", "Dear customer, 640118 is the one-time password (OTP) to log in at 14:30 on 12-05-2026."),
    ("330271", "Do not share this OTP 330271 with anyone. Example Pay will never call you."),
    ("456789", "Dein Bestätigungscode lautet: 456789"),
    ("204466", "Votre code de vérification est 204466"),
    ("998877", "Tu código de verificación es 998877"),
    ("4821", "Your parcel is out for delivery. Share OTP 4821 with the delivery agent. Call 9000000000 for help."),
    ("112233", "<#> Your Example app code is: 112233\nabCdEfGhIjk"),
    ("615243", "Example: 615243 is your security code. If you didn't request this, call 18001234567."),
    ("667788", "667788 - your password for signing in to Example"),
    ("20262026", "Your one time password is 2026 2026"),
    ("2026", "Your OTP is 2026"),
    ("558812", "Rs.1500 is requested from your a/c XX4321. OTP is 558812. Not you? SMS BLOCK 4321 to 56767"),
]
NONE = [
    "Shall we meet at 1430 by the station? Platform 1234",
    "Rs 5000 debited from A/c XX1234 on 12-05-26. Ref 123456789012. Not you? Call 18001234. Never share your OTP or PIN.",
    "Use code SAVE2026 to get 50% off your next order!",
    "Flat 20% off! Coupon code FEST5000. Shop now",
    "Deliver to PIN code 560001. Your order 123456 has shipped.",
    "Your order 4455667 is confirmed. Track with tracking code 99887766.",
    "The dress code is casual. 2026 party!",
    "Your bill of $1234 is due. Login to pay.",
    "Your appointment is on 12/05/2026 at 1530.",
    "Example Bank will never ask for your OTP. Your balance is 45210.",
    "Call me on 98765432",
    "",
    "Your data pack of 2048 MB expires today. Dial 12345 to renew",
    "Your parcel 88213456 is out for delivery. Delivery PIN is asked at the door.",
    "Your new password was set. If this was not you, call 180012345.",
]
for want, text in CODES:
    got = mod.find_code(text)
    ok(got == want, "%s <- %s%s" % (want, text[:60].replace("\n", " "), "" if got == want else "   GOT %s" % got))
for text in NONE:
    got = mod.find_code(text)
    ok(got is None, "none <- %s%s" % (text[:60], "" if got is None else "   GOT %s" % got))
t0 = time.time()
mod.find_code("code " * 400)
mod.find_code("never share " * 160 + "1234 " * 20)
ok(time.time() - t0 < 1, "a long odd message takes no time (%.2f s)" % (time.time() - t0))


def watcher():
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    t = tempfile.mkdtemp()
    env = dict(os.environ, HOME=t, XDG_RUNTIME_DIR=t + "/run", XDG_DATA_HOME=t + "/data")
    os.makedirs(t + "/run", 0o700)
    os.makedirs(t + "/data/omatel")
    db = sqlite3.connect(t + "/data/omatel/messages.db")
    db.execute("PRAGMA journal_mode = WAL")
    db.execute("CREATE TABLE messages (id INTEGER PRIMARY KEY, direction TEXT, body TEXT, at INTEGER, sent_at INTEGER)")
    now = lambda: int(time.time() * 1000)

    def add(body, direction="in", at=0, sent=None):
        db.execute("INSERT INTO messages (direction, body, at, sent_at) VALUES (?, ?, ?, ?)", (direction, body, now() + at, sent and now() + sent))
        db.commit()
    add("111111 is your OTP")   # there before the start

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()

    class Agent(dbus.service.Object):
        @dbus.service.signal("org.omamobile.Messages1", signature="x")
        def MessagesChanged(self, conversation):
            pass
    name = dbus.service.BusName("org.omamobile.Messages1", bus)
    agent = Agent(bus, "/org/omamobile/Messages1")
    log = open(t + "/log", "w+")
    p = subprocess.Popen([sys.executable, "-B", TOOL, "watch"], env=env, stdout=log, stderr=log)
    path = t + "/run/omamobile-sms-code/offer"

    def wait(cond, s=15):
        end = time.time() + s
        while time.time() < end:
            if cond():
                return True
            time.sleep(0.05)
        return False

    def told():
        agent.MessagesChanged(1)
        bus.flush()

    def code():
        try:
            return json.load(open(path))["code"]
        except FileNotFoundError:
            return None
    try:
        ok(wait(lambda: "watching" in open(t + "/log").read()), "the watcher starts")
        told()
        time.sleep(0.7)
        ok(code() is None, "a message from before the start is left alone")
        add("222222 is your OTP")
        told()
        ok(wait(lambda: code() == "222222"), "a new code is offered")
        o = json.load(open(path))
        ok(set(o) == {"code", "expires", "id"} and 170 < o["expires"] - time.time() <= 181, "with its end in 3 minutes, and nothing else")
        ok(stat.S_IMODE(os.stat(path).st_mode) == 0o600 and stat.S_IMODE(os.stat(os.path.dirname(path)).st_mode) == 0o700, "only the owner can read it")
        add("See you at 1930")
        told()
        time.sleep(0.7)
        ok(code() == "222222", "another message doesn't take it away")
        add("Your OTP is 3333")
        told()
        ok(wait(lambda: code() == "3333"), "a newer code replaces it")
        os.unlink(path)
        told()
        time.sleep(0.7)
        ok(code() is None, "a used one doesn't come back")
        add("Your OTP is 4444", direction="out")
        add("Your OTP is 5555", at=-600000)
        add("Your OTP is 6666", sent=-3600000)
        told()
        time.sleep(0.7)
        ok(code() is None, "not from a sent message, an old one, or one that was an hour on its way")
        run = lambda *a: subprocess.run([sys.executable, "-B", TOOL, *a], env=env, capture_output=True, text=True)
        add("Your OTP is 7777")
        told()
        wait(lambda: code() == "7777")
        ok(run("setting", "get", "enabled").stdout == "true\n", "on by default")
        run("setting", "set", "enabled", "off")  # the word omamobile-set sends
        ok(code() is None and run("setting", "get", "enabled").stdout == "false\n", "switched off: gone at once")
        add("Your OTP is 8888")
        told()
        time.sleep(0.7)
        ok(code() is None, "and nothing is offered while it is off")
        ok(run("setting", "set", "enabled", "on").returncode == 0 and run("setting", "get", "enabled").stdout == "true\n", "switched on again")
        # the newest message is deleted: the store gives its number to the next one
        db.execute("DELETE FROM messages WHERE id = (SELECT max(id) FROM messages)")
        db.commit()
        told()
        time.sleep(0.7)
        ok(code() is None, "a deleted message offers nothing")
        add("Your OTP is 9999")
        told()
        ok(wait(lambda: code() == "9999"), "and the next one, with the same number, is seen")
        run("clear")
        # the store breaks: it says so without a word of any message, and goes on
        db.execute("ALTER TABLE messages RENAME TO hidden")
        db.commit()
        told()
        ok(wait(lambda: "OperationalError" in open(t + "/log").read()), "a store it can't read is said once")
        db.execute("ALTER TABLE hidden RENAME TO messages")
        add("Your OTP is 9999")
        told()
        ok(wait(lambda: code() == "9999"), "and it goes on after it")
        ok(run("clear").returncode == 0 and code() is None, "clear, as after a stop")
        log.flush()
        text = open(t + "/log").read()
        ok(not any(c in text for c in ("OTP", "2222", "3333", "7777", "9999")), "no code and no message in the log")
    finally:
        p.kill()
        p.wait()
    # the offer ends by itself: the same program with a short time
    short = t + "/short"
    open(short, "w").write(open(TOOL).read().replace("KEEP_S = 180", "KEEP_S = 1"))
    p = subprocess.Popen([sys.executable, "-B", short, "watch"], env=env, stdout=log, stderr=log)
    try:
        ok(wait(lambda: open(t + "/log").read().count("watching") == 2), "started again")
        add("Your OTP is 121212")
        told()
        seen = wait(lambda: os.path.exists(path))
        ok(seen and wait(lambda: not os.path.exists(path), 10), "the offer goes when its time is over")
    finally:
        p.kill()
        p.wait()


if os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
    try:
        import dbus  # noqa: F401
        import gi  # noqa: F401
    except ImportError:
        print("ok - the watcher # SKIP no python-dbus or python-gobject")
    else:
        watcher()
else:
    print("ok - the watcher # SKIP run it under dbus-run-session")
sys.exit(1 if bad else 0)
