#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A lock closes the bar's mobile network card and the Mobile network page,
whose timers run while they are open (CellularPanel.qml, MobileNetwork.qml)."""
from importlib.machinery import SourceFileLoader
from pathlib import Path
import sys

run = SourceFileLoader("quicksettings_lock", "test/quicksettings-lock.py").load_module().run

TEST = """// SPDX-License-Identifier: MIT
import QtQuick
import QtTest

TestCase {
    id: root
    name: "NAME"
    property bool opened: false
    property int refreshed: 0
    property var shell: null
    property string pluginId: "x"
    property var launched: []
    function refresh() { refreshed++ }
    component Process: QtObject {
        property bool running: false
        property var command
        property SplitParser stdout
    }
    component SplitParser: QtObject { signal read(string line) }
    QtObject { id: apnField; property bool focus: false }
    QtObject { id: attachField; property bool focus: false }
    QtObject {
        id: shellStub
        function hide(id) { root.close() }
    }
    CLOSE
    CHECK
    function answer(locked) {
        verify(lockCheck.running);
        lockCheck.stdout.read(locked);
        lockCheck.running = false;
    }
    function test_lock_data() { return [{ tag: "alone", shell: null }, { tag: "summoned", shell: shellStub }]; }
    function test_lock(data) {
        shell = data.shell;
        refreshed = 0;
        launched = [];
        verify(!pollTimer.running, "nothing is asked while it is closed");
        opened = true;
        verify(pollTimer.running);
        compare(lockCheck.command, ["omarchy-shell", "lock", "isLocked"]);
        pollTimer.triggered();
        compare(refreshed, 1);
        answer("false");
        verify(opened);
        pollTimer.triggered();
        answer("true");
        verify(!opened);
        verify(!pollTimer.running);
        compare(launched.length, 0, "the lock's keyboard is left alone");
        opened = true;
        close();
        compare(launched.length, CLOSED, "closed by hand afterwards");
    }
}
"""


def part(source, start, end):
    i = source.index(start)
    return source[i:source.index(end, i)]


def main():
    card = Path("plugins/omamobile.bar/CellularPanel.qml").read_text()
    page = Path("plugins/omamobile.mobilenetwork/MobileNetwork.qml").read_text()
    lock = "  Process {\n    id: lockCheck"
    # The card's close() is Omarchy's Panel's own
    codes = [run("card-lock", TEST.replace("NAME", "CardClosesOnLock").replace("CLOSED", "0")
                 .replace("CLOSE", "function close() { opened = false }")
                 .replace("CHECK", part(card, lock, "  BarIconButton {")))]
    close = part(page, "  function close() {", "  // Back, as on").replace(
        "Quickshell.execDetached(", "root.launched.push(").replace("Quickshell.shellDir", '"dir"')
    codes.append(run("page-lock", TEST.replace("NAME", "PageClosesOnLock").replace("CLOSED", "1")
                     .replace("CLOSE", close).replace("CHECK", part(page, lock, "  // -----"))))
    return max(codes)


if __name__ == "__main__":
    sys.exit(main())
