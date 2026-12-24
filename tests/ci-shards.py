#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""CI's parallel jobs (.github/workflows/checks.yml): who runs which test.

  tests/ci-shards.py list                 every test CI must run: tests/all --list, every packages/*/test/all, and the
                                       parts of the packages whose test/all has --parts
  tests/ci-shards.py plan N [--since REF] the jobs as JSON, balanced by the seconds in tests/ci-times.tsv. A test that is
                                       not in that file counts as 30 s and still gets a job. --since REF: only what
                                       the commits since REF touch, and what depends on it
  tests/ci-shards.py run DIR TEST...      run them (OMAMOBILE_TEST_JOBS at a time), all of them even after a failure;
                                       writes each one that ran, with its result and seconds, to DIR
  tests/ci-shards.py times DIR            the measured seconds as a new tests/ci-times.tsv
  tests/ci-shards.py check DIR PLAN       after all jobs: every planned test ran exactly once and passed, and the plan
                                       leaves out no test
"""
import collections, concurrent.futures, glob, json, os, re, subprocess, sys, time

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
DEFAULT = 30
# in tests/ but not suites: these two, and what a suite starts
NOT_SUITES = {"tests/all", "tests/packages", "tests/ci-shards.py", "tests/ci-times.tsv", "tests/extract-camera-sve.py"}


def out(*a):
    return subprocess.run(a, check=True, capture_output=True, text=True).stdout


def units():
    """name -> command"""
    u = {}
    for t in out("tests/all", "--list").split():
        if not re.fullmatch(r"packages/[^/]+/test/all", t):  # those come from packages/ below
            u[t] = ["tests/all", t]
    lost = {f for f in glob.glob("tests/*") if os.path.isfile(f)} - set(u) - NOT_SUITES
    if lost:
        sys.exit(f"not ok - in tests/ but in no list: {' '.join(sorted(lost))} (add them to tests/all)")
    for f in sorted(glob.glob("packages/*/test/all")):
        n = f.split("/")[1]
        parts = []
        if re.search(r"^# CI parts: ", open(f).read(), re.M):
            parts = out(f, "--parts").split()
            if not parts:
                sys.exit(f"not ok - {f} --parts names none")
            if len(set(parts)) != len(parts):
                sys.exit(f"not ok - {f} marks two tests with one name")
        if parts:
            for p in parts:
                u[f"packages/{n}:{p}"] = [f, "--part", p]
        else:
            u[f"packages/{n}"] = ["tests/packages", n]
    return u


def touched(ref, names):
    """The tests for what changed since ref. Anything outside packages/ (tools, tests, the workflow): everything."""
    files = out("git", "diff", "--name-only", f"{ref}...HEAD").split()
    if not files or any(not f.startswith("packages/") for f in files):
        return names
    pk = {f.split("/")[1] for f in files}
    every = {f.split("/")[1] for f in glob.glob("packages/*/")}
    # What uses a changed package directly: its PKGBUILD names it, or a test of it has it in a path. Not what uses those
    # in turn: nearly every package hangs together that way. The full run, on main and ci/*, stays the gate.
    word = "|".join(re.escape(p) for p in sorted(pk))
    named = re.compile(rf"(?<![\w-])(?:{word})(?![\w-])")
    inpath = re.compile(rf"/(?:{word})(?![\w-])")
    read = lambda f: open(f, errors="replace").read() if os.path.isfile(f) else ""
    grown = set(pk)
    for p in {f.split("/")[1] for f in glob.glob("packages/*/")} - pk:
        if named.search(read(f"packages/{p}/PKGBUILD")) or any(inpath.search(read(f)) for f in glob.glob(f"packages/{p}/test/**", recursive=True)):
            grown.add(p)
    sec = seconds()
    keep = []
    for n in names:
        if n.startswith("packages/"):
            if n.split("/")[1].split(":")[0] in grown:
                keep.append(n)
        elif n == "scripts-parse":
            keep.append(n)
        # a repository test that names a changed package, and the quick ones that read packages/ at all
        elif named.search(read(n)) or ("packages" in read(n) and sec.get(n, DEFAULT) <= 15):
            keep.append(n)
    return keep


def seconds():
    sec = {}
    for l in open("tests/ci-times.tsv"):
        if l.strip() and not l.startswith("#"):
            k, v = l.split("\t")[:2]
            sec[k] = float(v)
    return sec


def plan(n, since=None):
    names = list(units())
    if since:
        names = touched(since, names)
    sec = seconds()
    n = min(n, len(names))
    load, jobs = [0.0] * n, [[] for _ in range(n)]
    for t in sorted(names, key=lambda t: (-sec.get(t, DEFAULT), t)):
        i = load.index(min(load))
        load[i] += sec.get(t, DEFAULT)
        jobs[i].append(t)
    return {"include": [{"shard": i + 1, "seconds": round(load[i]), "tests": " ".join(jobs[i])} for i in range(n)]}


def run(d, names):
    os.makedirs(d, exist_ok=True)
    u = units()
    limit = int(os.environ.get("OMAMOBILE_TEST_TIMEOUT", "1500"))
    gh = "GITHUB_ACTIONS" in os.environ

    def one(t):
        a = time.time()
        try:
            r = subprocess.run(u[t], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=limit)
            rc, text = r.returncode, r.stdout
        except subprocess.TimeoutExpired as e:
            rc, text = 124, (e.stdout or b"") + f"\nstopped after {limit} s\n".encode()
        except KeyError:
            rc, text = 2, b"no such test\n"
        return t, rc, time.time() - a, text.decode(errors="replace")

    bad = []
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("OMAMOBILE_TEST_JOBS", "2"))) as ex, \
            open(os.path.join(d, f"ran-{os.getpid()}.tsv"), "w") as f:
        for r in concurrent.futures.as_completed([ex.submit(one, t) for t in names]):
            t, rc, s, text = r.result()
            print(f"::group::{'ok' if rc == 0 else 'NOT OK'} - {t} ({s:.0f} s)" if gh else f"### {t} ({s:.0f} s)")
            print(text.rstrip("\n"))
            if gh:
                print("::endgroup::")
            if rc:
                bad.append(t)
                print(f"{'::error title=' + t + '::' if gh else ''}not ok - {t} (exit {rc}): " + " / ".join(re.findall(r"^not ok.*", text, re.M)[:3]))
            sys.stdout.flush()
            f.write(f"{t}\t{s:.0f}\t{rc}\n")
            f.flush()
    if bad:
        sys.exit("failed: " + " ".join(bad))
    print(f"ok - {len(names)} tests")


def check(d, planned):
    want = [t for j in json.loads(planned)["include"] for t in j["tests"].split()]
    ran, bad = collections.Counter(), []
    rows = []
    for f in glob.glob(os.path.join(d, "**", "ran-*.tsv"), recursive=True):
        for l in open(f):
            t, s, rc = l.rstrip("\n").split("\t")
            ran[t] += 1
            rows.append((float(s), t))
            if rc != "0":
                bad.append(t)
    faults = [f"not ok - {t} did not run" for t in want if not ran[t]]
    faults += [f"not ok - {t} ran {c} times" for t, c in ran.items() if c > 1]
    faults += [f"not ok - {t} ran without being planned" for t in ran if t not in want]
    faults += [f"not ok - {t} failed" for t in bad]
    if os.environ.get("CI_SINCE", "") == "":
        faults += [f"not ok - {t} is in no job" for t in units() if t not in want]
    print("the slowest: " + ", ".join(f"{t} {s:.0f} s" for s, t in sorted(rows, reverse=True)[:15]))
    if faults:
        sys.exit("\n".join(faults))
    print(f"ok - {len(want)} tests, each ran once and passed")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a == ["list"]:
        print("\n".join(units()))
    elif len(a) in (2, 4) and a[0] == "plan":
        print(json.dumps(plan(int(a[1]), a[3] if len(a) == 4 and a[2] == "--since" else None)))
    elif len(a) >= 3 and a[0] == "run":
        run(a[1], a[2:])
    elif len(a) == 2 and a[0] == "times":
        rows = [l.split("\t")[:2] for f in glob.glob(os.path.join(a[1], "**", "ran-*.tsv"), recursive=True) for l in open(f)]
        print("# test\tseconds, from a green run: tests/ci-shards.py times DIR (gh run download RUN -D DIR)")
        print("\n".join("\t".join(r) for r in sorted(rows)))
    elif len(a) == 3 and a[0] == "check":
        check(a[1], a[2])
    else:
        sys.exit(__doc__)
