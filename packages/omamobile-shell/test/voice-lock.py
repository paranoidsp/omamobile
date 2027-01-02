#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Every lock ends the voice bar's own recording (Voice.qml)."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

TEST = """// SPDX-License-Identifier: MIT
import QtQuick
import QtTest

TestCase {
    id: root
    name: "VoiceLock"
    property string phase: "idle"
    property bool mine: true
    property int cancelled: 0
    BUSY
    component Process: QtObject {
        property bool running: false
        property var command
        property SplitParser stdout
    }
    component SplitParser: QtObject { signal read(string line) }
    function cancel() { cancelled++; phase = "idle"; mine = false; return "ok" }
    LOCK
    CHECK
    function init() { phase = "idle"; mine = false; cancelled = 0; lockCheck.running = false }
    function answer(line) {
        verify(lockCheck.running);
        lockCheck.stdout.read(line);
        lockCheck.running = false;
    }
    function test_lock_data() {
        return [
            { tag: "starting", phase: "starting", mine: true, cancels: 1 },
            { tag: "listening", phase: "listening", mine: true, cancels: 1 },
            { tag: "transcribing", phase: "transcribing", mine: true, cancels: 1 },
            { tag: "not the bar's own", phase: "listening", mine: false, cancels: 0 },
            { tag: "the check before Ask", phase: "result", mine: true, cancels: 0 },
            { tag: "idle", phase: "idle", mine: false, cancels: 0 }
        ];
    }
    function test_lock(data) {
        cancelled = 0;
        phase = data.phase;
        mine = data.mine;
        lock();
        compare(cancelled, data.cancels);
    }
    function test_anyLockEndsIt_data() {
        return [{ tag: "starting" }, { tag: "listening" }, { tag: "transcribing" }];
    }
    function test_anyLockEndsIt(data) {
        mine = true;
        phase = data.tag;
        verify(lockTimer.running && lockTimer.repeat);
        compare(lockTimer.interval, 1000);
        compare(lockCheck.command, ["timeout", "3", "omarchy-shell", "lock", "isLocked"]);
        tryVerify(function() { return lockCheck.running }, 500, "asked as the recording starts");
        answer("false");
        compare(cancelled, 0);
        tryVerify(function() { return lockCheck.running }, 2000, "and again a second later");
        answer("true");
        compare(cancelled, 1);
        verify(!lockTimer.running);
    }
    function test_nothingIsAskedOtherwise_data() {
        return [
            { tag: "idle", phase: "idle", mine: false },
            { tag: "not the bar's own", phase: "listening", mine: false },
            { tag: "the check before Ask", phase: "result", mine: true }
        ];
    }
    function test_nothingIsAskedOtherwise(data) {
        mine = data.mine;
        phase = data.phase;
        verify(!lockTimer.running);
    }
    function test_aLateAnswerIsNotForTheNextRecording() {
        mine = true;
        phase = "listening";
        tryVerify(function() { return lockCheck.running }, 500);
        cancel();
        verify(!lockCheck.running, "the question is dropped with its recording");
    }
    function test_aLateAnswerKeepsTheTranscript() {
        mine = true;
        phase = "transcribing";
        tryVerify(function() { return lockCheck.running }, 500);
        phase = "result";
        verify(!lockCheck.running);
        lockCheck.stdout.read("true");
        compare(cancelled, 0);
    }
}
"""


def main():
    source = Path(sys.argv[1]).read_text()
    busy = next(l for l in source.splitlines() if l.startswith("  readonly property bool busy:"))
    start = source.index("  function lock() {")
    end = source.index("  }\n", start) + 4
    timer = source.index("  Timer {\n    id: lockTimer\n")
    check = source[source.index("  Process {\n    id: lockCheck\n"):source.index("\n  }\n", timer) + 5]
    runner = next(filter(None, map(shutil.which, (
        "qmltestrunner6", "/usr/lib/qt6/bin/qmltestrunner",
        "/usr/lib64/qt6/bin/qmltestrunner", "qmltestrunner"))), None)
    if not runner:
        print("voice-lock: no qmltestrunner")
        return 77
    with tempfile.TemporaryDirectory(prefix="voice-lock-") as directory:
        root = Path(directory)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        (root / "tst_lock.qml").write_text(TEST.replace("BUSY", busy).replace("LOCK", source[start:end]).replace("CHECK", check))
        env = os.environ.copy()
        env.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   QT_QPA_PLATFORMTHEME="generic", XDG_RUNTIME_DIR=str(runtime))
        env.pop("QT_PLUGIN_PATH", None)
        env.pop("QT_QPA_GENERIC_PLUGINS", None)
        result = subprocess.run([runner, "-input", str(root)], env=env,
                                capture_output=True, text=True, timeout=30)
        print(result.stdout + result.stderr, end="")
        return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
