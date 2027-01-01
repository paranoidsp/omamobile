#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Settings > What's new. Prints one line of JSON.

  whatsnew.py list                  what is new in the installed release, then answers given earlier and not sent yet
  whatsnew.py rate ID good|bad|none what the person thinks of one
  whatsnew.py note ID               a note with it, read from stdin; an empty one takes it back. ID "other" is for
                                    anything else
  whatsnew.py preview               the text that Send would send
  whatsnew.py send                  all answers not sent yet, as one issue

The features are the bullets under "What you notice" in the installed release's own notes
(/usr/share/omamobile-sm8150/release/NOTES.md, the version from release.toml beside it), so nobody writes a file for this
page. Any other package can bring /usr/share/omamobile/whats-new/VERSION.toml as well (README).

Answers are private. They are kept in one file only the person can read, never in a log, and an error never repeats them.
They go nowhere unless ~/.config/omamobile/feedback.toml or /etc/omamobile/feedback.toml names a place: repo = "OWNER/NAME".
That must be a private repository. If it can't be reached, or the phone has no GitHub sign-in yet, the text waits in
~/.local/state/omamobile/feedback/, the folder of the feedback skill. The next Send takes it along, in the same one issue.
"""
import datetime as dt, fcntl, glob, hashlib, json, os, re, shutil, subprocess, sys, tomllib

HOME = os.path.expanduser("~")
STATE = (os.environ.get("XDG_STATE_HOME") or HOME + "/.local/state") + "/omamobile"
ANSWERS = STATE + "/whats-new.json"
OUTBOX = STATE + "/feedback"
FILES = os.environ.get("WHATSNEW_DIR", "/usr/share/omamobile/whats-new")
RELEASE = os.environ.get("WHATSNEW_RELEASE", "/usr/share/omamobile-sm8150/release")
RELEASES_PAGE = "https://github.com/paranoidsp/omamobile-sm8150-repo/releases"
CONFIG = [HOME + "/.config/omamobile/feedback.toml", os.environ.get("WHATSNEW_ETC", "/etc/omamobile/feedback.toml")]
TOKEN = HOME + "/.config/omamobile/github-credentials"
ID = re.compile(r"[a-z0-9][a-z0-9-]{0,40}")
OTHER = "other"


class Fail(Exception):
    pass


# ---- the installed release's notes ---------------------------------------------------------------------------------
HEADING = re.compile(r"(?:#{1,6}[ \t]+|\*\*)What you notice:?(?:\*\*)?:?[ \t]*")


def plain(s):
    """Markdown as words: a link is its text, code with a space in it (a command) stands in quotes."""
    s = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"`([^`]*)`", lambda m: f'"{m[1]}"' if " " in m[1] else m[1], s)
    return " ".join(re.sub(r"\*\*|__(?=\S)|(?<=\S)__", "", s).split())


def bullets(notes):
    """The list under "What you notice", each as one line of markdown."""
    out, inside = [], False
    for line in notes.splitlines():
        if not inside:
            inside = bool(HEADING.fullmatch(line.strip()))
        elif re.match(r"[-*][ \t]+\S", line):
            out.append(line[1:].strip())
        elif line[:1] in (" ", "\t") and line.strip() and out:
            out[-1] += " " + line.strip()
        elif line.strip():
            break
    return out


def feature(version, bullet, before):
    """{id, title, lead, text, say, ...} of one bullet. "**Keyboard:** you can ..." has a title and its text;
    "**Settings** has a page ..." is one sentence with a bold start (lead). say: the whole of it, for the answers."""
    m = re.match(r"\*\*(.+?)\*\*[ \t]*(.*)", bullet)
    title, lead, text = "", "", plain(bullet)
    if m:
        head, rest = plain(m[1]), plain(m[2])
        if head.endswith((":", ".")):
            title, text = head.rstrip(":."), rest[:1].upper() + rest[1:]
        else:
            lead, text = head, rest
    say = f"{title}: {text}" if title else f"{lead} {text}".strip()
    name = title or lead or text
    # from version and title: the same for as long as the release is installed, and another in the next one
    n = before.get(name, 0)
    before[name] = n + 1
    head = "r" + re.sub(r"[^a-z0-9]+", "-", version.lower())[:12] + "-"
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:41 - len(head) - 7].strip("-")
    mark = hashlib.sha1(f"{version}\n{name}\n{n}".encode()).hexdigest()[:6]
    return {"id": head + (slug + "-" if slug else "") + mark, "title": title, "lead": lead, "text": text,
            "say": say[:400], "try": "", "how": ""}


def release():
    """(version, [feature], [paragraphs on what to do after the update]) of the installed release; None without our
    release package. No notes, or no list in them: an empty list, never an older one."""
    try:
        with open(RELEASE + "/release.toml", "rb") as f:
            version = str(tomllib.load(f)["release"]["version"])
    except (OSError, ValueError, KeyError, TypeError):
        return None
    try:
        with open(RELEASE + "/NOTES.md", encoding="utf-8", errors="replace") as f:
            notes = f.read()
    except OSError:
        return version, [], []
    before = {}
    found = [feature(version, b, before) for b in bullets(notes) if plain(b)]
    after = []
    if found:
        # the notes' first such paragraphs: what the owner does, and the step for the kernel's start image
        for start in ("**What you do:**", "**The kernel**"):
            para = re.search(r"^" + re.escape(start) + r".*(?:\n(?![ \t]*$|[-#*]).*)*", notes, re.M)
            if para and (after or start == "**What you do:**"):
                words = plain(para[0].removeprefix("**What you do:**"))
                after.append(words[:1].upper() + words[1:])
    return version, found, after


# ---- other packages' lists -----------------------------------------------------------------------------------------
def releases():
    """[(version, [feature])], the newest first. A file that can't be read is left out, not the page."""
    out = []
    for path in glob.glob(FILES + "/*.toml"):
        version = os.path.basename(path)[:-5]
        if not re.fullmatch(r"\d+(\.\d+)*", version):
            continue
        try:
            with open(path, "rb") as f:
                rows = tomllib.load(f).get("feature", [])
            found = [{k: str(r.get(k, "")) for k in ("id", "text", "try", "how")} for r in rows]
        except (OSError, ValueError, AttributeError, TypeError):
            continue
        out.append((version, [f for f in found if ID.fullmatch(f["id"]) and f["id"] != OTHER and f["text"]]))
    return sorted(out, key=lambda r: [int(n) for n in r[0].split(".")], reverse=True)


# ---- the answers ---------------------------------------------------------------------------------------------------
class Answers:
    """The file, held for as long as it is read and changed. {"answers": {ID: {text, version, vote, note, state}}, "waiting": NAME}
    state: "" not sent, "waiting" in the outbox file NAME, "sent"."""

    def __enter__(self):
        os.makedirs(STATE, exist_ok=True)
        self.lock = os.open(STATE, os.O_RDONLY)
        fcntl.flock(self.lock, fcntl.LOCK_EX)
        self.data = {"answers": {}, "waiting": ""}
        try:
            with open(ANSWERS) as f:
                kept = json.load(f)
            if not isinstance(kept["answers"], dict) or not all(isinstance(a, dict) for a in kept["answers"].values()):
                raise ValueError
            self.data.update(kept)
        except FileNotFoundError:
            pass
        except (ValueError, KeyError, TypeError):
            os.replace(ANSWERS, ANSWERS + ".damaged-" + dt.datetime.now().strftime("%Y%m%d-%H%M%S"))
        self.all = self.data["answers"]
        # taken from the outbox by the one who files it: sent
        if self.data["waiting"] and not os.path.exists(f"{OUTBOX}/{self.data['waiting']}"):
            for a in self.all.values():
                if a.get("state") == "waiting":
                    a["state"] = "sent"
            self.data["waiting"] = ""
        return self

    def save(self):
        write(ANSWERS, json.dumps(self.data, ensure_ascii=False, indent=1))

    def __exit__(self, *_):
        os.close(self.lock)

    def unsent(self):
        return {i: dict(a) for i, a in self.all.items() if a.get("state") != "sent" and (a.get("vote") or a.get("note"))}


def write(path, text):
    fd = os.open(path + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with open(fd, "w") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(path + ".new", path)


def listing():
    ours = release()
    with Answers() as s:
        out, seen = [], set()

        def row(f, version, a):
            seen.add(f["id"])
            out.append({"title": "", "lead": "", **f, "version": version, "vote": a.get("vote", ""),
                        "note": a.get("note", ""), "state": a.get("state", "")})

        if ours:
            for f in ours[1]:
                row(f, ours[0], s.all.get(f["id"], {}))
        for n, (version, features) in enumerate(releases()):
            for f in features:
                a = s.all.get(f["id"], {})
                if not (f["id"] in seen or (n > 0 and a.get("state") == "sent")):
                    row(f, version, a)
        # said about a release that isn't installed any more, and not sent yet: still to be read and sent
        for i, a in s.unsent().items():
            if i != OTHER and i not in seen:
                row({"id": i, "text": a.get("text", ""), "try": "", "how": ""}, a.get("version", ""), a)
        o = s.all.get(OTHER, {})
        unsent = s.unsent()
        return {"features": out, "other": {"note": o.get("note", ""), "state": o.get("state", "")}, "unsent": len(unsent),
                "waiting": bool(unsent) and all(a.get("state") == "waiting" for a in unsent.values()),
                "can_send": bool(repo()), "release": ours[0] if ours else "", "no_list": bool(ours) and not ours[1],
                "after": ours[2] if ours else [], "releases": RELEASES_PAGE if ours else ""}


def change(i, key, value):
    known = {f["id"]: (f["text"], v) for v, fs in reversed(releases()) for f in fs}
    ours = release()
    if ours:
        known.update({f["id"]: (f["say"], ours[0]) for f in ours[1]})
    with Answers() as s:
        for j, a in s.unsent().items():
            known.setdefault(j, (a.get("text", ""), a.get("version", "")))
        known[OTHER] = ("Anything else", "")
        if i not in known:
            raise Fail("that feature is not in the list")
        a = s.all.get(i, {})
        if a.get(key, "") != value:
            if i == OTHER and a.get("state") == "sent":
                a = {}
            s.all[i] = {**a, "text": known[i][0], "version": known[i][1], key: value, "state": ""}
            s.save()
    return listing()


# ---- sending -------------------------------------------------------------------------------------------------------
def repo():
    for path in CONFIG:
        try:
            with open(path, "rb") as f:
                r = tomllib.load(f).get("repo", "")
        except (OSError, ValueError):
            continue
        if isinstance(r, str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+", r):
            return r
    return ""


def model():
    try:
        with open("/proc/device-tree/model") as f:
            return f.read().strip("\0\n ") or "a phone"
    except OSError:
        return "a computer"


def text(answers):
    """(title, body)"""
    good = [a for a in answers.values() if a.get("vote") == "good"]
    bad = [a for a in answers.values() if a.get("vote") == "bad"]
    rest = [a for a in answers.values() if not a.get("vote")]
    counts = [f"{len(x)} {w}" for x, w in ((good, "good"), (bad, "not good"), (rest, "with a note only")) if x]
    ours = release()
    newest = ours[0] if ours else (releases() or [("?", [])])[0][0]
    lines = []
    for head, group in (("Not good", bad), ("Good", good), ("Notes", rest)):
        if group:
            lines += [f"## {head}", ""]
            for a in group:
                lines.append(f"- {a['text']}" + (f" (v{a['version']})" if a.get("version") else ""))
                if a.get("note"):
                    lines.append(f"  > {a['note']}")
            lines.append("")
    lines += [f"**Phone:** {model()}, {dt.datetime.now():%Y-%m-%d %H:%M}", "", "Sent from Settings > What's new."]
    return f"What's new in v{newest}: {', '.join(counts)}", "\n".join(lines) + "\n"


def gh(*argv, stdin=""):
    """(exit code, stdout). Its messages are not passed on."""
    env = dict(os.environ, GH_PROMPT_DISABLED="1", NO_COLOR="1")
    if not env.get("GH_TOKEN"):
        try:
            with open(TOKEN) as f:
                m = re.search(r"^https://[^:\s]+:([^@\s]+)@github\.com", f.read(), re.M)
            if m:
                env["GH_TOKEN"] = m[1]
        except OSError:
            pass
    try:
        p = subprocess.run(["gh", *argv], input=stdin, capture_output=True, text=True, timeout=30, env=env)
        return p.returncode, p.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def send():
    where = repo()
    if not where:
        raise Fail("this phone has no place to send to; your answers stay here")
    with Answers() as s:
        s.save()
        answers = s.unsent()
    if not answers:
        raise Fail("there is nothing to send")
    title, body = text(answers)
    link = ""
    if shutil.which("gh"):
        rc, private = gh("api", f"repos/{where}", "--jq", ".private")
        if rc == 0 and private != "true":
            raise Fail("the place to send to is public, so nothing was sent; your answers stay here")
        if rc == 0:
            rc, out = gh("issue", "create", "-R", where, "--title", title, "--body-file", "-", "--label", "feedback", stdin=body)
            link = out.splitlines()[-1] if rc == 0 and out else ""
    with Answers() as s:
        name = s.data["waiting"]
        if link:
            if name:
                os.remove(f"{OUTBOX}/{name}")
        else:
            os.makedirs(OUTBOX, mode=0o700, exist_ok=True)
            name = name or f"{dt.datetime.now():%Y-%m-%d-%H%M%S}-whats-new.md"
            write(f"{OUTBOX}/{name}", f"# {title}\nlabels: feedback\n\n{body}")
        s.data["waiting"] = "" if link else name
        for i, a in answers.items():
            now = s.all.get(i, {})
            if (now.get("vote"), now.get("note")) == (a.get("vote"), a.get("note")):     # not changed meanwhile
                now["state"] = "sent" if link else "waiting"
        s.save()
    return {**listing(), "sent": bool(link), "link": link}


def main(a):
    if a == ["list"]:
        return listing()
    if len(a) == 3 and a[0] == "rate" and a[2] in ("good", "bad", "none") and a[1] != OTHER:
        return change(a[1], "vote", "" if a[2] == "none" else a[2])
    if len(a) == 2 and a[0] == "note":
        return change(a[1], "note", " ".join(sys.stdin.buffer.read(16384).decode("utf-8", "replace").split())[:1000])
    if a == ["preview"]:
        with Answers() as s:
            answers = s.unsent()
        title, body = text(answers)
        return {"preview": f"{title}\n\n{body}"}
    if a == ["send"]:
        return send()
    raise Fail("usage: list | rate ID good|bad|none | note ID | preview | send")


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1:])))
    except Fail as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(2)
    except OSError as e:
        print(json.dumps({"error": f"the answers can't be saved: {e.strerror}"}))
        sys.exit(2)
