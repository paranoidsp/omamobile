#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Patch 0070: lock tells logind LockedHint when locked/unlocked.

Checks both the 4.5 (patches/) and 4.6 (patches-4.6/) patch files for:
1. Structural invariants (no call at Component.onCompleted, deferred to
   strandedLockCheckProc.onExited when !strandedLock, called from beginLock,
   finishUnlock, and onLockedChanged, uses busctl --system SetLockedHint on
   /org/freedesktop/login1/session/auto).
2. Behavioral state machine executed directly in Node from the patch's added
   QML logic (startup deferral, undetermined exit 2, stranded recovery exit 0,
   stranded recovery with missing PAM, unlocked exit 1, lock, unlock,
   duplicate suppression, lock/unlock while in flight, failure without retry
   loop, and recovery on the next transition).
"""
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
SERIES = ("patches", "patches-4.6")
PATCH_NAME = "0070-lock-tell-logind-when-the-session-is-locked.patch"

failures = 0


def ok(cond, what):
    global failures
    if cond:
        print("ok - " + what)
    else:
        failures += 1
        print("not ok - " + what, file=sys.stderr)


def check_patch_file(series):
    path = os.path.join(PKG, series, PATCH_NAME)
    if not os.path.isfile(path):
        ok(False, f"{series}: {PATCH_NAME} exists")
        return None
    text = open(path).read()
    added = "\n".join(line[1:] for line in text.splitlines() if line.startswith("+") and not line.startswith("+++"))
    new_side = "\n".join(line[1:] for line in text.splitlines() if (line.startswith("+") or line.startswith(" ")) and not line.startswith("+++"))
    ok(text.startswith("# SPDX-License-Identifier: MIT"), f"{series}: header starts with SPDX")
    ok("Component.onCompleted" not in text, f"{series}: does not touch Component.onCompleted")
    ok("SetLockedHint" in added
       and '"/org/freedesktop/login1/session/auto"' in added
       and '"org.freedesktop.login1.Session"' in added
       and '"busctl", "--system", "call", "org.freedesktop.login1"' in added,
       f"{series}: calls org.freedesktop.login1.Session.SetLockedHint on session/auto via busctl --system")
    ok("if (!root.strandedLock) root.syncLockedHint()" in added,
       f"{series}: initial hint deferred to strandedLockCheckProc guarded by !strandedLock")
    ok("onLockedChanged: syncLockedHint()" in added,
       f"{series}: reacts to onLockedChanged")
    ok(text.count("+    syncLockedHint()") == 2,
       f"{series}: called from both beginLock() and finishUnlock()")
    ok("root.lockedHintKnown = exitCode === 0" in added
       and "if (exitCode === 0) root.lockedHintSent = lockedHintProc.value" in added
       and "if (root.currentlyLocked() !== lockedHintProc.value) root.syncLockedHint()" in added,
       f"{series}: tracks completion, suppresses retry loop on failure, re-sends on in-flight change")
    return added, new_side


def extract_block(text, start_pat, end_pat):
    m = re.search(start_pat, text, re.S)
    assert m, f"missing block matching {start_pat!r}"
    rest = text[m.start():]
    # Brace-match from first '{'
    i = rest.index("{")
    depth = 0
    for j in range(i, len(rest)):
        if rest[j] == "{":
            depth += 1
        elif rest[j] == "}":
            depth -= 1
            if depth == 0:
                return rest[:j + 1]
    raise AssertionError(f"unclosed braces for {start_pat!r}")


def run_state_machine(series, new_side):
    node = shutil.which("node")
    if not node:
        print(f"ok - {series}: lockedHint state machine # SKIP no node")
        return

    sync_fn = extract_block(new_side, r"function syncLockedHint\(\)", r"\}")
    on_exited = extract_block(new_side, r"onExited: function\(exitCode\)", r"\}")
    on_exited_body = on_exited[on_exited.index("{") + 1:-1]

    # Rewrite bare QML identifiers inside syncLockedHint to reference root/lockedHintProc
    sync_body = sync_fn[sync_fn.index("{") + 1:-1]
    for ident in ("currentlyLocked()", "lockedHintKnown", "lockedHintSent"):
        sync_body = sync_body.replace(ident, "root." + ident)

    driver = r"""
const assert = require("assert");

function makeHarness(opts = {}) {
  const calls = [];
  const root = {
    lockRequested: false,
    sessionLock: { locked: false, secure: false },
    strandedLock: false,
    strandedLockResolved: false,
    passwordPamConfigured: opts.passwordPamConfigured !== false,
    lockedHintKnown: false,
    lockedHintSent: false,
    currentlyLocked() {
      return this.lockRequested || this.sessionLock.locked || this.sessionLock.secure;
    },
    recoverStrandedLock() {
      if (!this.strandedLock || this.currentlyLocked() || !this.passwordPamConfigured) return;
      this.strandedLock = false;
      this.beginLock();
    },
    beginLock() {
      if (!this.passwordPamConfigured) return false;
      this.lockRequested = true;
      this.syncLockedHint();
      return true;
    },
    finishUnlock() {
      if (!this.currentlyLocked()) return;
      this.lockRequested = false;
      this.sessionLock.locked = false;
      this.sessionLock.secure = false;
      this.syncLockedHint();
    },
    onStrandedCheckExited(exitCode) {
      if (exitCode === 2) return;
      this.strandedLockResolved = true;
      this.strandedLock = exitCode === 0 && !this.currentlyLocked();
      this.recoverStrandedLock();
      if (!this.strandedLock) this.syncLockedHint();
    },
    finishCall(exitCode) {
      assert(lockedHintProc.running, "no busctl call in flight");
      lockedHintProc.running = false;
      lockedHintProc.onExited(exitCode);
    },
  };
  const lockedHintProc = {
    value: false,
    command: [],
    _running: false,
    get running() { return this._running; },
    set running(v) {
      this._running = v;
      if (v) calls.push({ value: this.value, command: [...this.command] });
    },
    onExited(exitCode) {
""" + on_exited_body + r"""
    },
  };
  root.syncLockedHint = function() {
""" + sync_body + r"""
  };
  return { root, lockedHintProc, calls };
}

function lastBool(calls) {
  return calls[calls.length - 1].command[calls[calls.length - 1].command.length - 1];
}

// 1. Fresh start: nothing sent before stranded-lock check answers
{
  const h = makeHarness();
  assert.strictEqual(h.calls.length, 0);
}

// 2. Undetermined check (exit 2): still nothing sent
{
  const h = makeHarness();
  h.root.onStrandedCheckExited(2);
  assert.strictEqual(h.calls.length, 0);
}

// 3. Stranded lock recovered (exit 0): sends true once, never false
{
  const h = makeHarness();
  h.root.onStrandedCheckExited(0);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(lastBool(h.calls), "true");
  assert.deepStrictEqual(h.calls[0].command, [
    "busctl", "--system", "call", "org.freedesktop.login1",
    "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session",
    "SetLockedHint", "b", "true",
  ]);
  h.root.finishCall(0);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(h.root.lockedHintKnown, true);
  assert.strictEqual(h.root.lockedHintSent, true);
}

// 4. Stranded lock with missing PAM (exit 0): never sends false
{
  const h = makeHarness({ passwordPamConfigured: false });
  h.root.onStrandedCheckExited(0);
  assert.strictEqual(h.root.strandedLock, true);
  assert.strictEqual(h.calls.length, 0);
}

// 5. Unlocked check (exit 1): sends false once
{
  const h = makeHarness();
  h.root.onStrandedCheckExited(1);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.finishCall(0);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(h.root.lockedHintKnown, true);
  assert.strictEqual(h.root.lockedHintSent, false);
}

// 6. Lock then duplicate sync then unlock then duplicate sync
{
  const h = makeHarness();
  h.root.onStrandedCheckExited(1);
  h.root.finishCall(0);
  h.root.beginLock();
  assert.strictEqual(h.calls.length, 2);
  assert.strictEqual(lastBool(h.calls), "true");
  h.root.finishCall(0);
  h.root.syncLockedHint(); // duplicate
  assert.strictEqual(h.calls.length, 2);
  h.root.finishUnlock();
  assert.strictEqual(h.calls.length, 3);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.finishCall(0);
  h.root.syncLockedHint(); // duplicate
  assert.strictEqual(h.calls.length, 3);
}

// 7. In-flight unlock while true is running -> queues false on completion
{
  const h = makeHarness();
  h.root.beginLock();
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(lastBool(h.calls), "true");
  h.root.finishUnlock();
  assert.strictEqual(h.calls.length, 1); // still waiting on first call
  h.root.finishCall(0);
  assert.strictEqual(h.calls.length, 2);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.finishCall(0);
  assert.strictEqual(h.calls.length, 2);
}

// 8. In-flight lock while false is running -> queues true on completion
{
  const h = makeHarness();
  h.root.onStrandedCheckExited(1);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.beginLock();
  assert.strictEqual(h.calls.length, 1);
  h.root.finishCall(0);
  assert.strictEqual(h.calls.length, 2);
  assert.strictEqual(lastBool(h.calls), "true");
}

// 9. Failure (no logind/busctl) does not retry in a loop, next transition recovers
{
  const h = makeHarness();
  h.root.beginLock();
  assert.strictEqual(h.calls.length, 1);
  h.root.finishCall(1);
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(h.root.lockedHintKnown, false);
  // Unlock retries and succeeds
  h.root.finishUnlock();
  assert.strictEqual(h.calls.length, 2);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.finishCall(0);
  assert.strictEqual(h.root.lockedHintKnown, true);
  assert.strictEqual(h.root.lockedHintSent, false);
}

// 10. Failure while state changed in flight sends the new state once, then stops
{
  const h = makeHarness();
  h.root.beginLock();
  h.root.finishUnlock();
  h.root.finishCall(1);
  assert.strictEqual(h.calls.length, 2);
  assert.strictEqual(lastBool(h.calls), "false");
  h.root.finishCall(1);
  assert.strictEqual(h.calls.length, 2);
}

// 11. sessionLock.secure alone counts as locked via currentlyLocked()
{
  const h = makeHarness();
  h.root.sessionLock.secure = true;
  h.root.syncLockedHint();
  assert.strictEqual(h.calls.length, 1);
  assert.strictEqual(lastBool(h.calls), "true");
}

console.log("PASS");
"""
    p = subprocess.run([node, "-e", driver], capture_output=True, text=True)
    ok(p.returncode == 0 and p.stdout.strip() == "PASS",
       f"{series}: LockedHint state machine (11 scenarios)" + ("" if p.returncode == 0 else f" ({p.stderr.strip()})"))


def main():
    for series in SERIES:
        res = check_patch_file(series)
        if res is not None:
            _added, new_side = res
            run_state_machine(series, new_side)
    if failures:
        sys.exit(1)


if __name__ == "__main__":
    main()
