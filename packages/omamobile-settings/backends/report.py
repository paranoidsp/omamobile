#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Settings > Report a problem: what goes between the page and `omamobile-report`, and the three ways out.

  report.py make    the owner's words on stdin: the words and the whole report, both through `clean`
  report.py copy    the report as the owner left it, on stdin: to the clipboard
  report.py save    ... to a new file
  report.py open    ... to the project's new-issue page in the browser, filled in
  report.py load    what was typed last time
  report.py keep    {"words": ..., "report": ...} on stdin: kept on this phone for the next time
  report.py clear   forget it

Nothing is sent: `open` starts the owner's browser, and the owner presses the button there or doesn't. Every text is
cleaned again on its way out, as the owner may have typed into it. Where cleaning changes something, nothing goes
out: the page gets the changed text, to be read first. Where cleaning fails, nothing goes out either.
The answer is one line of JSON, with "error" in words for the owner when it didn't work."""
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse

# where a report goes
ISSUES_REPOSITORY = "paranoidsp/omamobile-sm8150-repo"   # the packages for these phones

MAX_WORDS, MAX_REPORT = 5000, 100000    # letters
MAX_URL = 4000                          # bytes; GitHub refuses an address of about 8000, and its sign-in page doubles it
HEADING = "What went wrong:"
PASTE = "(The report is too long for this page's address. It has been copied: paste it here.)"
HOME = os.path.expanduser("~")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state"), "omamobile")
DRAFT = os.path.join(STATE, "report-draft.json")
NOT_CLEANED = "Private things couldn't be taken out, so nothing was %s. What you typed is still here."


class Wrong(Exception):
    pass


def tool():
    """omamobile-report, loaded: one look for the names this phone knows serves every text."""
    path = os.environ.get("OMR_TOOL") or shutil.which("omamobile-report") or "/usr/bin/omamobile-report"
    loader = importlib.machinery.SourceFileLoader("omamobile_report", path)
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("omamobile_report", loader))
    loader.exec_module(module)
    return module


def cleaner(report):
    """clean(text), repeated until nothing changes any more: what the page shows passes the next look unchanged."""
    names, missed = report.known_names()

    def clean(text):
        for _ in range(5):
            out = report.clean(text, names)
            if out == text:
                return out
            text = out
        raise RuntimeError("cleaning does not settle")

    return clean, missed


def taken(before, after):
    """The pieces of `before` that [removed] stands for in `after`, for the owner to see."""
    parts = after.split("[removed]")
    if len(parts) == 1:
        return []
    found = re.fullmatch("(.+?)".join(map(re.escape, parts)), before, re.S)
    if not found:
        return []
    got = (g.strip(" \t\n,;") for g in found.groups())
    return list(dict.fromkeys(g for g in got if g and g != "[removed]"))[:20]


def tidy(text):
    """As clean() itself leaves a text without anything private: so that only a removal counts as a change."""
    import unicodedata
    return re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]|[\x00-\x08\x0b-\x1f\x7f\u200b-\u200f\u2060\ufeff\ue000-\uf8ff]", "",
                  unicodedata.normalize("NFC", text.replace("\u2028", "\n").replace("\u2029", "\n")))


def names_note(missed):
    return "The %s names couldn't be read. Look for them yourself." % " and ".join(missed) if missed else ""


def make(words):
    words = tidy(words).strip()
    if not words:
        raise Wrong("Write what went wrong first.")
    if len(words) > MAX_WORDS:
        raise Wrong("That is too long: %d letters at most. Shorten it, nothing is lost." % MAX_WORDS)
    try:
        report = tool()
        clean, missed = cleaner(report)
        said = clean(words)
        full = clean("%s\n%s\n\n%s" % (HEADING, said, report.collect()))
        if not said.strip() or not full.strip():
            raise RuntimeError("nothing came back")
    except Exception:
        raise Wrong("The report couldn't be made: nothing is shown as cleaned. What you typed is still here.")
    return {"words": said, "removed": taken(words, said), "report": full, "note": names_note(missed)}


def checked(text, done):
    """(the text, None) if it may go out as it is; (None, answer) if the owner has to read it again."""
    text = tidy(text)
    if not text.strip():
        raise Wrong("The report is empty.")
    if len(text) > MAX_REPORT:
        raise Wrong("The report is too long: %d letters at most. Shorten it." % MAX_REPORT)
    try:
        clean, _ = cleaner(tool())
        out = clean(text)
        if not out.strip():
            raise RuntimeError("nothing came back")
    except Exception:
        raise Wrong(NOT_CLEANED % done)
    if out != text:
        return None, {"changed": True, "report": out, "removed": taken(text, out)}
    return out, None


def to_clipboard(text):
    # wl-copy stays behind to serve the text: it must not hold this program's output open
    try:
        return subprocess.run(["wl-copy", "--type", "text/plain;charset=utf-8"], input=text.encode("utf-8", "replace"),
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def copy(text):
    text, again = checked(text, "copied")
    if again:
        return again
    if not to_clipboard(text):
        raise Wrong("It couldn't be copied. Save it as a file instead.")
    return {"done": "copy"}


def save(text):
    text, again = checked(text, "saved")
    if again:
        return again
    folder = os.path.join(HOME, "Documents")
    stem = "problem-report-" + time.strftime("%Y-%m-%d-%H%M")
    try:
        os.makedirs(folder, exist_ok=True)
        for n in range(1, 100):
            path = os.path.join(folder, stem + ("-%d" % n if n > 1 else "") + ".txt")
            try:
                fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                break
            except FileExistsError:
                continue
        else:
            raise OSError("no free name")
        try:
            with os.fdopen(fd, "w", encoding="utf-8", errors="replace") as f:
                f.write(text + "\n")
                f.flush()
                os.fsync(f.fileno())
        except OSError:
            os.unlink(path)
            raise
    except OSError:
        raise Wrong("The file couldn't be written. Is the phone full? Copy the report instead.")
    return {"done": "save", "path": "~/" + os.path.relpath(path, HOME)}


def output(*argv):
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=10, env=dict(os.environ, LC_ALL="C.UTF-8"))
    except (OSError, subprocess.SubprocessError):
        return None
    return p.stdout.strip() if p.returncode == 0 else None


def issue_url(title, body):
    return "https://github.com/%s/issues/new?%s" % (
        ISSUES_REPOSITORY, urllib.parse.urlencode({"title": title, "body": body}, errors="replace"))


def fenced(text):
    """As one block: a log line must not turn into a heading, a link or a mention of somebody."""
    fence = "```"
    while fence in text:
        fence += "`"
    return "%stext\n%s\n%s\n" % (fence, text, fence)


def first_words(text):
    """The title: the first line the owner wrote, as it stands in the cleaned report."""
    for line in text.splitlines():
        line = line.strip()
        if line and line != HEADING:
            return line if len(line) <= 70 else line[:70].rsplit(" ", 1)[0] + "..."
    return "Problem report"


def open_page(text):
    text, again = checked(text, "opened")
    if again:
        return again
    if output("nmcli", "networking", "connectivity") == "none":
        raise Wrong("There is no network, so the page can't be opened now. Copy the report or save it instead.")
    if output("xdg-settings", "get", "default-web-browser") == "":
        raise Wrong("There is no web browser on this phone. Copy the report or save it instead.")
    title = first_words(text)
    url, pasted = issue_url(title, fenced(text)), False
    if len(url) > MAX_URL:
        if not to_clipboard(fenced(text)):
            raise Wrong("The report is too long for the page's address and couldn't be copied. Save it as a file instead.")
        # the owner's own words go along where they fit
        words = text.split("\n\nomamobile report\n", 1)[0].removeprefix(HEADING).strip()
        url, pasted = issue_url(title, fenced(words) + "\n" + PASTE), True
        if len(url) > MAX_URL:
            url = issue_url(title, PASTE)
    # Omarchy's way to the browser where it is there
    opener = shutil.which("omarchy-launch-browser") or shutil.which("xdg-open")
    if not opener:
        raise Wrong("There is nothing that opens a web page. Copy the report or save it instead.")
    try:
        p = subprocess.Popen([opener, url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        try:
            if p.wait(timeout=5) != 0:
                raise OSError("the browser did not start")
        except subprocess.TimeoutExpired:
            pass    # it is the browser itself, and it runs
    except OSError:
        raise Wrong("The browser didn't start. Copy the report or save it instead.")
    return {"done": "open", "pasted": pasted}


def load():
    try:
        with open(DRAFT, encoding="utf-8") as f:
            got = json.load(f)
        return {k: got[k] if isinstance(got.get(k), str) else "" for k in ("words", "report")}
    except (OSError, ValueError, AttributeError):
        return {"words": "", "report": ""}


def keep(ask):
    got = json.loads(ask)
    os.makedirs(STATE, mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=STATE, prefix=".report-")    # mode 0600
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({k: str(got.get(k, ""))[:MAX_REPORT] for k in ("words", "report")}, f)
        os.replace(tmp, DRAFT)
    except BaseException:
        os.unlink(tmp)
        raise
    return {"done": "keep"}


def clear():
    try:
        os.unlink(DRAFT)
    except FileNotFoundError:
        pass
    return {"done": "clear"}


def main(argv):
    verbs = {"make": make, "copy": copy, "save": save, "open": open_page, "keep": keep}
    try:
        if argv == ["load"]:
            answer = load()
        elif argv == ["clear"]:
            answer = clear()
        elif len(argv) == 1 and argv[0] in verbs:
            answer = verbs[argv[0]](sys.stdin.buffer.read(1 << 22).decode("utf-8", "replace"))
        else:
            raise Wrong("unknown request")
    except Wrong as e:
        answer = {"error": str(e)}
    except Exception:
        answer = {"error": "That didn't work. What you typed is still here."}
    print(json.dumps(answer))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
