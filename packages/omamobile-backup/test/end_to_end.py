#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-backup whole and for real: made-up phones are folders, restic and rclone are the installed ones, nothing leaves
this computer. Stand-ins only for the charger and the network (ip, nmcli, notify-send, pacman)."""
import hashlib
import json
import os
import re
import shutil
import signal
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = HERE + "/../bin/omamobile-backup"
T = tempfile.mkdtemp(prefix="omamobile-backup-test.")
PLANTED = ["Plantedname", "planted-words", "Planted message", "planted-host", "planted-secret"]
# finish, and the phone dies right after its first rename
CUT = """
import os, sys
from importlib.machinery import SourceFileLoader
tool = SourceFileLoader("tool", sys.argv[1]).load_module()
rename = os.rename
def once(a, b):
    rename(a, b)
    os._exit(99)
os.rename = once
tool.finish()
"""
bad = 0


def ok(good, text, more=""):
    global bad
    bad += not good
    print(("ok - " if good else "FAIL - ") + text + ("" if good else f"   {more}"), flush=True)


class Phone:
    def __init__(self, name):
        self.home = f"{T}/{name}/owner"
        self.power = f"{T}/{name}/power"
        self.env = {"PATH": f"{T}/stub:/usr/bin", "HOME": self.home, "OMAMOBILE_BACKUP_WHAT": HERE + "/../share/what.list",
                    "OMAMOBILE_BACKUP_POWER": self.power, "OMAMOBILE_BACKUP_WATCH": "0.3", "RCLONE_CONFIG": f"{T}/rclone.conf",
                    "STUB": f"{T}/{name}", "TMPDIR": T}
        os.makedirs(self.home)
        self.charger(True)

    def charger(self, on, level=80, temp=300):
        for p, k in (("battery", {"type": "Battery", "capacity": level, "temp": temp, "status": "Discharging"}),
                     ("usb", {"type": "USB", "online": int(on)})):
            os.makedirs(f"{self.power}/{p}", exist_ok=True)
            for n, v in k.items():
                with open(f"{self.power}/{p}/{n}", "w") as f:
                    f.write(f"{v}\n")

    def start(self, *args, **kw):
        return subprocess.Popen([sys.executable, TOOL, *args], env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, **kw)

    def run(self, *args, typed="", **env):
        r = subprocess.run([sys.executable, TOOL, *args], env={**self.env, **env}, input=typed, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
        log.write(f"$ {' '.join(args)}\n{r.stdout}[{r.returncode}]\n")
        everything_said.append(r.stdout)
        return r.returncode, r.stdout.strip()

    def json(self, *args, **kw):
        return json.loads(self.run("--json", *args, **kw)[1])

    def path(self, rel):
        return f"{self.home}/{rel}"

    def write(self, rel, data, mode=0o644):
        os.makedirs(os.path.dirname(self.path(rel)), exist_ok=True)
        with open(self.path(rel), "wb") as f:
            f.write(data if isinstance(data, bytes) else data.encode())
        os.chmod(self.path(rel), mode)

    def state(self, **changes):
        p = self.path(".local/state/omamobile-backup/state.json")
        with open(p) as f:
            s = json.load(f)
        if changes:
            s.update(changes)
            with open(p, "w") as f:
                json.dump(s, f)
        return s


def tree(home, skip=()):
    """every path with its type, rights, time and content"""
    out = {}
    for d, dirs, files in os.walk(home):
        for n in dirs + files:
            p = os.path.join(d, n)
            rel = os.path.relpath(p, home)
            if any(rel == s or rel.startswith(s + "/") for s in skip):
                continue
            s = os.lstat(p)
            if stat.S_ISLNK(s.st_mode):
                out[rel] = ("link", os.readlink(p))
            elif stat.S_ISDIR(s.st_mode):
                out[rel] = ("dir", oct(s.st_mode))
            else:
                with open(p, "rb") as f:
                    out[rel] = ("file", oct(s.st_mode), s.st_mtime_ns, hashlib.sha256(f.read()).hexdigest())
    return out


def rows(db):
    c = sqlite3.connect(db)
    try:
        return c.execute("pragma integrity_check").fetchone()[0], c.execute("select count(*) from m").fetchone()[0]
    finally:
        c.close()


def readable(where):
    """what of the planted names and texts can be read there"""
    hits = []
    for d, dirs, files in os.walk(where):
        for n in dirs + files:
            hits += [w for w in PLANTED if w.lower() in n.lower()]
        for n in files:
            with open(os.path.join(d, n), "rb") as f:
                data = f.read().lower()
            hits += [w for w in PLANTED + [os.uname().nodename, '"username":"' + (os.environ.get("USER") or "-")] if w.lower().encode() in data]
    return hits


def store(kind, where=None):
    root = where or f"{T}/stick/phone-backup"
    return sorted(os.path.join(d, n) for d, _, files in os.walk(f"{root}/{kind}") for n in files)


def written(path):
    """More than a megabyte of it in the last two seconds. restic renames its half-written files while we look."""
    try:
        return os.path.getmtime(path) > time.time() - 2 and os.path.getsize(path) > 1_000_000
    except FileNotFoundError:
        return False


os.makedirs(f"{T}/stub")
for name, body in {
        "ip": 'cat "$STUB/routes" 2>/dev/null || echo \'[{"dev":"wlan0","metric":600}]\'',
        "nmcli": 'cat "$STUB/metered" 2>/dev/null || echo no',
        "notify-send": 'echo "$@" >> "$STUB/notices"',
        "systemctl": "exit 0",
        "pacman": 'case $1 in -Qqe) printf "app-one\\napp-two\\nown-thing\\nlinux-phone\\nomamobile-device-x\\n";; '
                  '-Qq) cat "$STUB/installed" 2>/dev/null;; -Slq) printf "app-one\\napp-two\\nlinux-phone\\n";; esac',
        "flatpak": 'cat "$STUB/flatpaks" 2>/dev/null || echo org.example.App'}.items():
    with open(f"{T}/stub/{name}", "w") as f:
        f.write(f"#!/bin/bash\n{body}\n")
    os.chmod(f"{T}/stub/{name}", 0o755)
with open(f"{T}/rclone.conf", "w") as f:
    f.write(f"[cloud]\ntype = alias\nremote = {T}/cloud\n")
os.makedirs(f"{T}/cloud")
os.makedirs(f"{T}/stick")
log, everything_said = open(os.environ.get("OMAMOBILE_BACKUP_TEST_LOG", T + "/log"), "w"), []

try:
    # ---- a phone with a life
    a = Phone("a")
    for i in range(40):
        a.write(f"Documents/Plantedname {i}.txt", f"planted-words {i}\n" * 50, 0o600 if i % 2 else 0o644)
    a.write("Documents/Sessions/Cookies for Sunday.txt", "flour")      # the owner's, not a browser's
    a.write("Documents/odd [1] * $HOME \\ name?.txt", "odd")
    a.write("Documents/Zürich ☂.txt", "umbrella")
    a.write("Pictures/one.jpg", os.urandom(3_000_000))
    a.write("Recordings/2026 talk/sound.opus", os.urandom(200_000), 0o600)
    a.write(".config/app/settings.toml", "planted-words = 1", 0o600)
    a.write(".config/app/run.sh", "#!/bin/sh", 0o755)
    a.write(".config/app/old.db", "not a database")
    a.write(".local/share/squeekboard/personal-words.txt", "Plantedname\n", 0o600)
    a.write(".local/state/omamobile/alarms.json", '{"06:30": "Plantedname"}')
    os.makedirs(a.path("Empty"))
    os.symlink("../Pictures/one.jpg", a.path("Documents/link"))
    a.write("Locked/inside.txt", "in a folder nobody may write in", 0o400)
    os.chmod(a.path("Locked"), 0o500)
    os.chmod(a.path(".config"), 0o700)
    for rel in (".cache/big", "Projects/x/node_modules/a.js", ".local/share/mise/tool", ".config/chromium/Default/GPUCache/x"):
        a.write(rel, "out")
    a.write("Projects/x/main.py", "print(1)")
    a.write("Projects/private/.nobackup", "")
    a.write("Projects/private/notes", "stays here")
    SECRETS = [".ssh/id_ed25519", ".config/gh/hosts.yml", ".config/chromium/Default/Cookies", ".bash_history", "Projects/x/.env",
               ".config/rclone/rclone.conf", ".local/state/omarchy/clipboard-history.json"]
    for rel in SECRETS:
        a.write(rel, "planted-secret", 0o600)
    a.write(".config/chromium/Default/Bookmarks", "{}")
    # a database an app holds open and writes in: 100 rows are in the -wal only
    DB = ".local/share/omatel/messages.db"
    os.makedirs(os.path.dirname(a.path(DB)))
    writer = sqlite3.connect(a.path(DB))
    writer.execute("pragma journal_mode=wal")
    writer.execute("pragma wal_autocheckpoint=0")
    writer.execute("create table m(t)")
    writer.executemany("insert into m values(?)", [("Planted message",)] * 100)
    writer.commit()

    # ---- set up
    rc, said = a.run("setup", f"{T}/nowhere")
    ok(rc == 1 and "doesn't exist" in said and not os.path.exists(f"{T}/nowhere"), "a folder that isn't there: said, none made", said)
    rc, said = a.run("setup", f"{T}/stick")
    code = re.search(r"(?:[0-9A-Z]{5}-){5}[0-9A-Z]{5}", said)[0]
    ok(rc == 0, "set up, with a code of 6 groups of 5", said)
    everything_said.pop()   # the code is shown to the owner here, and only here
    ok(subprocess.run(["grep", "-rqF", "-e", code, "-e", code.replace("-", ""), a.home], check=False).returncode == 1, "the phone keeps no code")
    ok(stat.S_IMODE(os.stat(a.path(".config/omamobile/backup/key")).st_mode) == 0o600, "its own key is for the owner only")

    # ---- when it runs
    a.charger(False)
    ok(a.run("auto") == (0, "") and not store("snapshots") and "isn't charging" in a.json("status")["problem"], "not charging: nothing, and the reason is shown")
    a.charger(True, level=20)
    a.run("auto")
    ok("20 %" in a.json("status")["problem"], "battery low: nothing")
    a.charger(True, temp=430)
    a.run("auto")
    ok("warm" in a.json("status")["problem"] and not store("snapshots"), "warm: nothing")
    a.charger(True)

    # ---- the first backup
    before = tree(a.home)
    rc, said = a.run("auto")
    ok(rc == 0 and len(store("snapshots")) == 1, "the first backup, by itself", said)
    ok(a.run("auto") == (0, "") and len(store("snapshots")) == 1, "again on the same day: nothing")
    ok(not readable(f"{T}/stick"), "nothing readable at the place: no name, no text, no host, no user", readable(f"{T}/stick"))
    ok(a.json("status")["last_ok"] > time.time() - 120 and a.json("status")["files"] > 40, "the state says when and how much")
    rows_ = a.json("list")["rows"]
    ok(len(rows_) == 1 and rows_[0]["files"] > 40, "the list shows it")
    first = rows_[0]["id"]

    # ---- one file
    a.write("Documents/Plantedname 3.txt", "changed")
    hit = a.json("find", "plantedNAME 3.")["rows"]
    ok([h["path"] for h in hit] == ["Documents/Plantedname 3.txt"], "found by a part of its name", hit)
    r = a.json("get", hit[0]["id"], hit[0]["path"])
    ok(os.path.basename(r.get("path", "")).startswith("Plantedname 3 (20") and open(r["path"]).read().startswith("planted-words 3\n")
       and open(a.path("Documents/Plantedname 3.txt")).read() == "changed", "one file back, beside the one that is there", r)
    os.unlink(r["path"])
    odd = "Documents/odd [1] * $HOME \\ name?.txt"
    os.unlink(a.path(odd))
    a.run("get", "latest", odd)
    ok(tree(a.home).get(odd) == before[odd], "a deleted file with an odd name is back in its place, the same")
    rc, said = a.run("get", "latest", "Documents/none")
    ok(rc == 1 and "isn't in that backup" in said, "a file that isn't there: said so", said)
    a.write("Documents/Plantedname 3.txt", "planted-words 3\n" * 50, 0o600)

    # ---- everything lost; a second phone, with the code alone
    writer.close()
    if before.get(DB + "-wal"):
        ok(True, "the database had its newest rows in the -wal while it was copied")
    b = Phone("b")
    b.write(DB, b"", 0o600)
    w2 = sqlite3.connect(b.path(DB))          # the new phone's own database, open, with a -wal of its own
    w2.execute("pragma journal_mode=wal")
    w2.execute("create table m(t)")
    w2.execute("insert into m values('new phone')")
    w2.commit()
    b.write(".config/app/settings.toml", "the new phone's default")
    b.write("Only here.txt", "stays")
    wrong = code[:-7] + ("A" if code[-7] != "A" else "B") + code[-6:]
    rc, said = b.run("connect", f"{T}/stick", typed=wrong + "\n")
    ok(rc == 1 and "typing mistake" in said, "a typing mistake in the code is named", said)
    sys.path.insert(0, HERE)
    from importlib.machinery import SourceFileLoader
    tool = SourceFileLoader("tool", TOOL).load_module()
    ok(tool.mount_points("1 2 0:3 / /run/media/owner/My\\040Zürich rw - vfat a b") == ["/run/media/owner/My Zürich"], "a stick's name with a space and an umlaut")
    other = tool.grouped(tool.new_code())
    rc, said = b.run("connect", f"{T}/stick", typed=other + "\n")
    ok(rc == 1 and "wrong code" in said and not os.path.exists(b.path(".config/omamobile/backup/conf.json")), "a wrong code opens nothing", said)
    rc, said = b.run("setup", f"{T}/stick")
    ok(rc == 1 and "already" in said, "a new backup never goes over one that is there", said)
    rc, said = b.run("connect", f"{T}/stick", typed=code.lower().replace("-", " ").replace("0", "o").replace("1", "l") + "\n")
    ok(rc == 0, "the code alone opens it, also in small letters, with spaces, o for 0", said)
    b.run("auto")
    ok(len(store("snapshots")) == 1, "the new phone backs up nothing before its owner has chosen")
    rc, said = b.run("restore", "all")
    ok(rc == 0 and open(b.path(".config/app/settings.toml")).read() == "the new phone's default", "fetched; until the next start nothing has changed", said)
    ok(b.run("now")[0] == 75, "no backup in between")
    w2.close()
    rc, said = b.run("finish")
    got = tree(b.home)
    gone = {".cache", "Projects/x/node_modules", ".local/share/mise", "Projects/private/notes", ".config/chromium/Default/GPUCache",
            ".local/state/omamobile-backup", ".config/omamobile", ".local/share/omamobile-backup", ".config/rclone", ".ssh", ".config/gh"} | set(SECRETS)
    want = {k: v for k, v in before.items() if not any(k == g or k.startswith(g + "/") for g in gone) and not k.startswith(DB)}
    wrong_ones = {k: (v, got.get(k)) for k, v in want.items() if got.get(k) != v}
    ok(rc == 0 and not wrong_ones, f"all {len(want)} files and folders are back: content, rights, times, links", wrong_ones)
    ok(rows(b.path(DB)) == ("ok", 100), "the database is whole, with the rows that were only in its -wal", rows(b.path(DB)))
    ok(not any(k.endswith(s.rsplit("/", 1)[-1]) and got[k][0] == "file" for k in got for s in SECRETS if "omamobile-backup" not in k), "no sign-in and no key came along")
    ok(not [k for k in got if "node_modules" in k or "private/notes" in k or "mise" in k], "nor what the list leaves out")
    ok(open(b.path("Only here.txt")).read() == "stays" and
       open(b.path(".local/state/omamobile-backup/before/.config/app/settings.toml")).read() == "the new phone's default",
       "what was there only stays; what was replaced is kept aside")
    with open(f"{T}/b/installed", "w") as f:
        f.write("app-two\n")
    with open(f"{T}/b/flatpaks", "w") as f:
        f.write("\n")
    apps = b.json("apps")
    ok(apps["packages"] == ["app-one"] and apps["unknown"] == ["own-thing"] and apps["flatpaks"] == ["org.example.App"],
       "the app list: what is missing, without the other phone's kernel and drivers", apps)
    rc, said = a.run("list")
    ok(rc == 1 and "took it over" in said, "the old phone's key is shut out", said)
    rc, said = b.run("now")
    ok(rc == 0 and len(store("snapshots")) == 2, "the new phone goes on with the same backup", said)

    # ---- settings alone
    b.write(".config/app/settings.toml", "spoiled")
    b.write("Documents/Plantedname 5.txt", "my newer text")
    b.run("restore", "settings", first)
    b.run("finish")
    now = tree(b.home)
    ok(now[".config/app/settings.toml"] == before[".config/app/settings.toml"] and open(b.path("Documents/Plantedname 5.txt")).read() == "my newer text",
       "the settings alone come back, documents stay as they are")

    # ---- a new code
    new = b.json("new-code")["code"]
    everything_said.pop()
    c = Phone("c")
    ok(c.run("connect", f"{T}/stick", typed=code + "\n")[0] == 1, "after a new code the old one opens nothing")
    ok(b.run("list")[0] == 0 and len(store("keys")) == 2, "the phone goes on; two keys, no more")

    # ---- a cut in the middle of a backup
    b.write("Videos/long.mp4", os.urandom(300_000_000))     # a fast computer is through 60 MB before the cut
    n = len(store("snapshots"))
    p = b.start("now")
    while p.poll() is None and not any(written(x) for x in store("data")):
        time.sleep(0.01)
    cut = p.poll() is None
    subprocess.run(["pkill", "-KILL", "-f", f"{T}/stick/phone-backup"], check=False)
    p.kill()
    p.wait()
    ok(cut and len(store("snapshots")) == n, "killed in the middle of a backup: the earlier ones are there, no half one")
    rc, said = b.run("now")
    ok(rc == 0 and b.run("check", "--all")[0] == 0 and len(b.json("list")["rows"]) == n + 1, "the next one goes through, and every block is sound", said)
    b.write("Videos/long2.mp4", os.urandom(60_000_000))
    b.state(last_ok=0, last_try=0)
    p = b.start("auto")
    time.sleep(1.5)
    b.charger(False)
    p.wait()
    ok("isn't charging" in b.state().get("problem", "") or b.state()["last_ok"] > 0, "unplugged on the way: it stops", b.state())
    print("   ", b.state().get("problem") or "(it had finished before)")
    b.charger(True)
    ok(b.run("now")[0] == 0, "and goes on when plugged in")

    # ---- a cut in the middle of bringing back: fetching, and swapping
    d = Phone("d")
    d.run("connect", f"{T}/stick", typed=new + "\n")
    d.write("Documents/Plantedname 7.txt", "here before")
    empty = tree(d.home, [".local/state/omamobile-backup"])
    p = d.start("restore", "all")
    stage = d.path(".local/state/omamobile-backup")
    while p.poll() is None and not any(x.startswith("stage-") and os.listdir(f"{stage}/{x}") for x in os.listdir(stage)):
        time.sleep(0.005)
    subprocess.run(["pkill", "-KILL", "-f", f"{T}/stick/phone-backup"], check=False)
    p.kill()
    p.wait()
    ok(not os.path.exists(stage + "/pending.json"), "killed while fetching")
    d.run("finish")
    ok(tree(d.home, [".local/state/omamobile-backup", ".cache", ".local"]) == {k: v for k, v in empty.items() if not k.startswith((".cache", ".local"))},
       "nothing in home has changed")
    ok(d.run("restore", "all")[0] == 0, "fetched again")
    cuts = 0                         # cut after the first rename, and again after the next, until nothing is left
    while os.path.exists(stage + "/pending.json") and cuts < 500:
        r = subprocess.run([sys.executable, "-c", CUT, TOOL], env=d.env, check=False)
        cuts += r.returncode == 99
    now, want = tree(d.home), tree(b.home)
    diff = [k for k, v in want.items() if not k.startswith((".cache", ".local/state/omamobile-backup", ".config/omamobile", ".local/share/omamobile-backup", ".bash"))
            and now.get(k) != v and not k.startswith(DB) and "chromium" not in k and k not in (".ssh", ".config/gh", ".config/rclone")]
    ok(cuts > 5 and not diff and not os.path.exists(stage + "/pending.json"), f"cut {cuts} times while swapping, after every rename: everything is in its place at the end", diff[:5])
    ok(open(stage + "/before/Documents/Plantedname 7.txt").read() == "here before", "and what was there is still kept aside")

    # ---- damage
    b = d
    b.run("now")
    # A pack the index names: a killed backup leaves packs behind that belong to no backup, often the largest ones, and restic
    # rightly doesn't read those. Damage there is no damage to a backup, and the check says so.
    def restic(*args):
        return subprocess.run(["restic", "-r", f"{T}/stick/phone-backup", "--password-file", b.path(".config/omamobile/backup/key"),
                               "--no-lock", "--no-cache", *args], capture_output=True, text=True, check=True).stdout
    indexed = {p["id"] for i in restic("list", "index").split() for p in json.loads(restic("cat", "index", i))["packs"]}
    victim = max((f for f in store("data") if os.path.basename(f) in indexed), key=os.path.getsize)
    largest = max(store("data"), key=os.path.getsize)
    print(f"    packs: {len(store('data'))} files, {len(indexed)} in the index; the largest is "
          f"{'in it' if os.path.basename(largest) in indexed else 'a leftover of a killed backup'}")
    os.chmod(victim, 0o600)
    with open(victim, "r+b") as f:
        f.seek(os.path.getsize(victim) // 2)
        x = f.read(1)
        f.seek(-1, 1)
        f.write(bytes([x[0] ^ 1]))
    rc, said = b.run("check", "--all")
    ok(rc == 1 and "damaged" in said and "damaged" in b.json("status")["warning"], "one flipped bit at the place is noticed, and stays in the state", said)
    b.run("auto")
    if 9 <= time.localtime().tm_hour < 21:
        ok("damaged" in open(f"{T}/d/notices").read(), "and the owner gets a notice")
    with open(victim, "r+b") as f:
        f.seek(os.path.getsize(victim) // 2)
        f.write(x)
    ok(b.run("check", "--all")[0] == 0 and not b.json("status")["warning"], "the bit put right: sound again, the warning is gone")
    lost = sorted(store("snapshots"))[0]
    shutil.move(lost, f"{T}/lost")
    b.run("now")
    ok("have gone" in b.json("status")["warning"], "an earlier backup that vanished from the place is noticed", b.json("status"))

    # ---- it stopped working
    e = Phone("e")
    e.write("x", "1")
    rc, said = e.run("setup", f"{T}/stick/second")
    ok(rc == 1, "a folder that isn't there yet is not guessed")
    os.makedirs(f"{T}/stick/second")
    e.run("setup", f"{T}/stick/second")
    everything_said.pop()
    e.run("now")
    shutil.move(f"{T}/stick", f"{T}/pulled")
    rc, said = e.run("now")
    ok(rc == 75 and "Is the stick in" in said and not os.path.exists(f"{T}/stick"), "the stick is out: said, and nothing is written where it was", said)
    e.state(last_ok=int(time.time()) - 4 * 86400, last_try=0)
    e.run("auto")
    e.run("auto")
    ok("No backup for 4 days" in e.json("status")["warning"], "after 4 days the state warns", e.json("status"))
    if 9 <= time.localtime().tm_hour < 21:
        ok(len(open(f"{T}/e/notices").read().splitlines()) == 1, "and one notice came, not two")
    shutil.move(f"{T}/pulled", f"{T}/stick")
    e.state(last_ok=int(time.time()) + 40 * 86400)
    e.run("auto")
    ok(e.state()["last_ok"] < time.time() + 5, "a clock that was wrong doesn't stop the backups for good")

    # ---- a cloud, through rclone
    f_ = Phone("f")
    f_.write("Documents/Plantedname.txt", "planted-words")
    rc, said = f_.run("setup", "cloud:")
    ccode = re.search(r"(?:[0-9A-Z]{5}-){5}[0-9A-Z]{5}", said)[0]
    everything_said.pop()
    with open(f"{T}/f/routes", "w") as f:
        f.write('[{"dev":"wlan0","metric":600},{"dev":"wwan0","metric":100}]')
    rc, said = f_.run("now")
    ok(rc == 75 and "mobile data" in said, "a cloud, on mobile data: nothing", said)
    with open(f"{T}/f/routes", "w") as f:
        f.write('[{"dev":"wlan0","metric":600}]')
    with open(f"{T}/f/metered", "w") as f:
        f.write("yes\n")
    rc, said = f_.run("now")
    ok(rc == 75 and "counts its data" in said, "on a network that counts its data: nothing", said)
    os.unlink(f"{T}/f/metered")
    rc, said = f_.run("now")
    ok(rc == 0 and not readable(f"{T}/cloud"), "through rclone: backed up, nothing readable there", said)
    g = Phone("g")
    g.run("connect", "cloud:", typed=ccode + "\n")
    g.run("restore", "all")
    g.run("finish")
    ok(open(g.path("Documents/Plantedname.txt")).read() == "planted-words", "and back from there with the code alone")

    # ---- the place is full: a disk of 8 MB
    h = Phone("h")
    h.write("Documents/a", os.urandom(1_000_000))
    h.write("Documents/b.new", os.urandom(20_000_000))
    r = subprocess.run(["bwrap", "--dev-bind", "/", "/", "--size", "8000000", "--tmpfs", "/mnt", "bash", "-c", """
        tool() { "$PY" "$TOOL" "$@" 2>&1; echo "[$?]"; }
        mv "$HOME/Documents/b.new" "$HOME/../b"; tool setup /mnt > /dev/null; tool now
        mv "$HOME/../b" "$HOME/Documents/b"; tool now; tool status; rm "$HOME/Documents/b"; tool now; tool check --all; tool list"""],
                       env={**h.env, "PY": sys.executable, "TOOL": TOOL}, capture_output=True, text=True, check=False)
    log.write(r.stdout + r.stderr)
    said = re.findall(r"Done:|The place is full|is sound|\\[\\d+\\]".replace("\\\\", "\\"), r.stdout)
    ok(said == ["Done:", "[0]", "The place is full", "[1]", "The place is full", "[0]", "Done:", "[0]", "is sound", "[0]", "[0]"],
       "the place is full: said; the earlier backup is sound, and the next one that fits goes through", r.stdout + r.stderr)

    # ---- sign-ins and keys, when the owner wants them; old ones go by the rule
    g.write(".ssh/id_ed25519", "planted-secret", 0o600)
    g.run("secrets", "on")
    g.run("now")
    ok(g.json("find", "id_ed25519")["rows"] != [] and g.json("find", "backup/key")["rows"] == [], "switched on: keys go in, this phone's own backup key never")
    key, place = g.path(".config/omamobile/backup/key"), f"{T}/cloud/phone-backup"
    for day in range(1, 300):
        if day < 40 or day % 7 == 0:
            subprocess.run(["restic", "-q", "-r", place, "--password-file", key, "backup", "--host", "phone", "--time",
                            time.strftime("%F 12:00:00", time.localtime(time.time() - day * 86400)), "."], cwd=g.path("Documents"), check=True,
                           env={"PATH": "/usr/bin", "HOME": T, "RESTIC_CACHE_DIR": T + "/rc"})
    g.state(known=[])
    g.run("now")
    left = [round((time.time() - r["time"]) / 86400) for r in g.json("list")["rows"]]
    ok(7 <= len(left) <= 7 + 4 + 6 and left[0] == 0 and max(left) > 100, f"old ones go by the rule; days left: {left}")
    g.write("big", os.urandom(3_000_000))
    g.run("now")
    n = len(g.json("list")["rows"])
    os.unlink(g.path("big"))
    subprocess.run(["restic", "-q", "-r", place, "--password-file", key, "backup", "--host", "phone", "--time",
                    time.strftime("%F 11:00:00", time.localtime(time.time() - 2 * 86400)), "."], cwd=g.path("Documents"), check=True,
                   env={"PATH": "/usr/bin", "HOME": T, "RESTIC_CACHE_DIR": T + "/rc"})
    g.state(known=[])
    g.run("now")
    ok(len(g.json("list")["rows"]) == n + 2, "a home that is suddenly much smaller: backed up, nothing old goes")
    rc, said = g.run("off")
    ok(rc == 0 and not os.path.exists(key) and store("snapshots", place), "switched off: the key is gone from the phone, the backups stay")

    said = "\n".join(everything_said)
    ok(not [w for w in PLANTED if w in re.sub(r"(Brought back: |\"path\": |  )[^\n]*", "", said)], "no output but the owner's own list names a file")
finally:
    log.close()
    if os.environ.get("KEEP"):
        print("kept:", T)
    else:
        for d, _, _ in os.walk(T):
            os.chmod(d, 0o700)
        shutil.rmtree(T)
print(f"{bad} failed" if bad else "all ok")
sys.exit(bool(bad))
