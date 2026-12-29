#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The pull-down's handle, as QuickSettings.qml has it: a swipe up on it closes, a tap expands, under real Qt events.
And the strip at the top edge over a full-screen window: a pull opens quick settings, once; a tap doesn't."""

import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

SOURCE = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "plugins/omamobile.quicksettings/QuickSettings.qml"


def block(text, start):
    """The QML object that begins at `start`, braces matched."""
    depth = 0
    for i in range(text.index("{", start), len(text)):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        if depth == 0:
            return text[start:i + 1]
    raise RuntimeError("unbalanced QML")


RUNNER = "/usr/lib/qt6/bin/qmltestrunner"
if not os.path.exists(RUNNER):
    sys.exit(77)
source = SOURCE.read_text()
sheet_area = block(source, source.index("      MouseArea {\n        id: drag\n"))
row = source.index("      Item {\n        id: handleRow\n")
handle_area = block(source, source.index('        MouseArea {\n          objectName: "handle"', row))
areas = [re.sub(r"\bStyle\.", "style.", a) for a in (sheet_area, handle_area, block(source, source.index("    MouseArea {\n      id: pull\n")))]
if not re.search(r"visible: root\.pullStripShown && \(!root\.opened \|\| pull\.pressed\)", source) or "launcher.saverOnScreen !== true" not in source:
    sys.exit("the top edge strip: over a full-screen window, not over the screensaver, gone once quick settings are open")

qml = """import QtQuick
import QtTest
TestCase {
    id: test
    name: "PullDownHandle"
    when: windowShown
    visible: true
    width: 360
    height: 600
    QtObject { id: style; function space(n) { return n } }
    Item {
        id: root
        anchors.fill: parent
        property bool expanded: false
        property int dismissed: 0
        function dismiss() { dismissed++ }
        property var summoned: []
        readonly property string pluginId: "omamobile.quicksettings"
        property var shell: ({ summon: function(id, payload) { root.summoned = root.summoned.concat([id]) } })
        Item { width: 360; height: 16; z: 5; visible: test.strip; %s }
        Item {
            id: sheet
            width: 360
            height: 400
            y: drag.offset
            %s
            Item {
                id: handleRow
                width: parent.width
                height: 28
                anchors.bottom: parent.bottom
                %s
            }
        }
    }
    property bool strip: false
    function test_pull() {
        strip = true
        mousePress(root, 180, 4); mouseMove(root, 180, 20, 10); compare(root.summoned, [])
        mouseMove(root, 180, 40, 10); mouseMove(root, 180, 90, 10); mouseRelease(root, 180, 90)
        compare(root.summoned, ["omamobile.quicksettings"])
        mouseClick(root, 180, 6); compare(root.summoned.length, 1)
        strip = false
    }
    function init() { root.expanded = false; root.dismissed = 0; drag.offset = 0; wait(10) }
    // from the handle, by `dy` in ten steps, the finger's place on the screen
    function swipe(dy) {
        mousePress(root, 180, 386)
        for (var i = 1; i <= 10; i++) mouseMove(root, 180, 386 + dy * i / 10, 10)
        mouseRelease(root, 180, 386 + dy)
        wait(10)
    }
    function test_swipeUpCloses() { swipe(-300); compare(root.dismissed, 1); compare(root.expanded, false); compare(drag.offset, 0) }
    function test_shortSwipeUpCloses() { swipe(-90); compare(root.dismissed, 1) }
    function test_tapExpands() { swipe(0); compare(root.dismissed, 0); compare(root.expanded, true) }
    function test_aLittleWayDoesNothing() { swipe(-30); compare(root.dismissed, 0); compare(root.expanded, false) }
    function test_swipeDownExpands() { swipe(120); compare(root.dismissed, 0); compare(root.expanded, true) }
}
""" % (areas[2], areas[0], areas[1])

with tempfile.TemporaryDirectory() as d:
    path = Path(d) / "tst_handle.qml"
    path.write_text(qml)
    r = subprocess.run([RUNNER, "-input", str(path)], env=dict(os.environ, QT_QPA_PLATFORM="offscreen"), capture_output=True, text=True, timeout=60)
    print(r.stdout[-3000:])
    sys.exit(r.returncode)
