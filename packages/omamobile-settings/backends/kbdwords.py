#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Settings > Keyboard > Short forms and hidden words: two files that the keyboard reads (squeekboard-omamobile 1.43.1-24).

  kbdwords.py list
  kbdwords.py set      {"old": "omw", "short": "omw", "text": "on my way"} on stdin; old is empty for a new one
  kbdwords.py remove   {"short": "omw"}
  kbdwords.py show     {"word": "weird"}: may be suggested again
  kbdwords.py hide     {"word": "weird"}: takes that back
Every answer is both lists, or {"error": ...}. The texts come on stdin, as an argument is there for every program to see."""
import json, os, sys, tempfile

DIR = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(os.environ["HOME"], ".local/share"), "squeekboard")
SHORT, HIDDEN = os.path.join(DIR, "short-forms.txt"), os.path.join(DIR, "hidden-words.txt")
MAX_SHORT, MAX_TEXT = 24, 500    # letters; bytes. src/autocorrect/own.rs has the same


class Wrong(Exception): pass


def lines(path):
    try:
        with open(path, encoding="utf-8", errors="surrogateescape", newline="\n") as f: return [l for l in f.read().split("\n") if l]
    except FileNotFoundError: return []


def write(path, new):
    """All or nothing: a full disk must not cost the others"""
    path = os.path.realpath(path)
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".words-")      # mode 0600
    try:
        with os.fdopen(fd, "w", encoding="utf-8", errors="surrogateescape", newline="\n") as f:
            f.write("".join(l + "\n" for l in new)); f.flush(); os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp); raise


def key(line): return line.split("\t", 1)[0].lower() if "\t" in line else None


def is_short(s): return 0 < len(s) <= MAX_SHORT and s[0] != "'" and all(c.isalpha() or c.isnumeric() or c == "'" for c in s)


def is_text(t): return bool(t.strip()) and len(t.encode("utf-8", "surrogateescape")) <= MAX_TEXT and not any(ord(c) < 32 or 127 <= ord(c) < 160 for c in t)


def state():
    pairs = {}
    for l in lines(SHORT):
        if "\t" in l and is_short(l.split("\t", 1)[0]) and is_text(l.split("\t", 1)[1]): pairs[key(l)] = l.split("\t", 1)[1].strip()
    hidden = {l.strip().lower(): l.strip() for l in lines(HIDDEN) if l.strip()}
    return {"short": [{"short": s, "text": pairs[s]} for s in sorted(pairs)], "hidden": [hidden[w] for w in sorted(hidden)]}


def wanted(ask, name):
    v = ask.get(name)
    if not isinstance(v, str): raise Wrong("unknown request")
    return v.replace("\u2019", "'").strip() if name == "short" else v.strip()


def main(argv):
    if argv == ["list"]: return
    if len(argv) != 1: raise Wrong("unknown request")
    ask = json.loads(sys.stdin.read(65536))
    if argv[0] == "set":
        old, short, text = wanted(ask, "old").lower(), wanted(ask, "short").lower(), wanted(ask, "text")
        if not is_short(short): raise Wrong("A short form is one word of letters and digits, %d at most." % MAX_SHORT)
        if not text: raise Wrong("Write what it stands for.")
        if not is_text(text): raise Wrong("What it stands for has to be one line, about %d letters at most." % MAX_TEXT)
        if text == short: raise Wrong("Both are the same.")
        now = lines(SHORT)
        if short != old and any(key(l) == short for l in now): raise Wrong("There is one for \u201c%s\u201d already." % short)
        new, line, put = [], short + "\t" + text, False
        for l in now:
            if key(l) != (old or short): new.append(l)
            elif not put: new.append(line); put = True
        write(SHORT, new if put else new + [line])
    elif argv[0] == "remove":
        gone = wanted(ask, "short").lower(); write(SHORT, [l for l in lines(SHORT) if key(l) != gone])
    elif argv[0] in ("show", "hide"):
        word = wanted(ask, "word")
        if not word or any(ord(c) < 32 for c in word): raise Wrong("unknown request")
        rest = [l for l in lines(HIDDEN) if l.strip().lower() != word.lower()]
        write(HIDDEN, rest + [word] if argv[0] == "hide" else rest)
    else: raise Wrong("unknown request")


try:
    main(sys.argv[1:]); answer = state()
except Wrong as e: answer = {"error": str(e)}
except OSError as e: answer = {"error": "It could not be saved: %s" % (e.strerror or e)}
except ValueError: answer = {"error": "unknown request"}
print(json.dumps(answer)); sys.exit("error" in answer)
