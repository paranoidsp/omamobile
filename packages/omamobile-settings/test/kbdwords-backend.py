#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/kbdwords.py on files of its own"""
import json, os, subprocess, tempfile
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with tempfile.TemporaryDirectory() as t:
    d = t + "/squeekboard"
    def do(verb, **ask):
        p = subprocess.run(["bash", HERE + "/backends/kbdwords.sh", verb], input=json.dumps(ask), env={"PATH": os.environ["PATH"], "HOME": t, "XDG_DATA_HOME": t}, capture_output=True, text=True, timeout=30)
        r = json.loads(p.stdout); assert p.returncode == ("error" in r), p; return r
    assert do("list") == {"short": [], "hidden": []}
    r = do("set", old="", short=" OMW ", text=" On my way "); assert r["short"] == [{"short": "omw", "text": "On my way"}], r
    assert oct(os.stat(d + "/short-forms.txt").st_mode & 0o777) == "0o600"
    assert "already" in do("set", old="", short="omw", text="x")["error"]
    for short, text in (("a b", "x"), ("", "x"), ("a.b", "x"), ("a\tb", "x"), ("'a", "x"), ("a" * 25, "x"), ("ab", " "), ("ab", "one\ntwo"), ("ab", "x" * 501), ("ab", "ab")): assert "error" in do("set", old="", short=short, text=text), (short, text)
    open(d + "/short-forms.txt", "a").write("# kept as it is\n")
    r = do("set", old="omw", short="om", text="on my way, \u00fcber"); assert r["short"] == [{"short": "om", "text": "on my way, \u00fcber"}], r
    do("set", old="", short="gr8", text="great")
    assert open(d + "/short-forms.txt").read() == "om\ton my way, \u00fcber\n# kept as it is\ngr8\tgreat\n"
    assert do("remove", short="om")["short"] == [{"short": "gr8", "text": "great"}]
    open(d + "/hidden-words.txt", "w").write("weird\nMonday\n")          # the keyboard writes it
    assert do("list")["hidden"] == ["Monday", "weird"]
    assert do("show", word="weird")["hidden"] == ["Monday"]; assert do("hide", word="weird")["hidden"] == ["Monday", "weird"]
    assert "error" in do("nonsense")
    if os.getuid():
        os.chmod(d, 0o500); r = do("remove", short="gr8"); os.chmod(d, 0o700); assert "could not be saved" in r["error"] and do("list")["short"], r
    assert sorted(os.listdir(d)) == ["hidden-words.txt", "short-forms.txt"]
print("ok - keyboard words backend")
