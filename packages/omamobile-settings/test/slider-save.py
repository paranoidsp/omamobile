#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A Settings slider as JournalView.qml has it: ten quick moves are applied each and saved once, a second after the
last; a save that hangs neither locks the slider nor holds what is applied."""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

RUNNER = "/usr/lib/qt6/bin/qmltestrunner"
if not os.path.exists(RUNNER):
    print("ok - slider save # SKIP no qmltestrunner")
    sys.exit(0)
source = (Path(__file__).parent.parent / "app/JournalView.qml").read_text()
start = source.index("                    SettingsSlider {\n                        id: slider\n")
depth = 0
for end in range(source.index("{", start), len(source)):
    depth += {"{": 1, "}": -1}.get(source[end], 0)
    if depth == 0:
        break
slider = re.sub(r"\bSettingsSlider \{", "Slider {", source[start:end + 1]).replace("Layout.fillWidth: true\n", "width: 300; height: 40\n", 1)

qml = """import QtQuick
import QtQuick.Controls
import QtTest
TestCase {
    id: test
    name: "SliderSave"
    when: windowShown
    visible: true
    width: 320
    height: 100
    QtObject {
        id: store
        property var saves: []
        property var applied: []
        function set(id, v) { saves = saves.concat([Math.round(v)]); dp.s = { value: v, min: 0, max: 100, step: 1, type: "int", saving: true } }
        function preview(id, v) { applied = applied.concat([Math.round(v)]) }
    }
    Item {
        id: dp
        property string settingId: "sound.volume.media"
        property bool checking: false
        property bool locked: false
        property bool off: false
        property var s: ({ value: 30, min: 0, max: 100, step: 1, type: "int" })
        %s
    }
    function test_tenQuickMovesOneSave() {
        var s = findChild(dp, "") || dp.children[0]
        s.forceActiveFocus()
        for (var i = 0; i < 10; i++) { keyClick(Qt.Key_Right); wait(50) }
        compare(s.value, 40)
        compare(store.applied.length, 10)
        compare(store.saves.length, 0)
        tryCompare(store, "saves", [40], 2000)
        // the save hangs (saving stays): the slider still moves and applies
        verify(s.enabled)
        for (var j = 0; j < 5; j++) keyClick(Qt.Key_Right)
        compare(s.value, 45)
        compare(store.applied[store.applied.length - 1], 45)
        wait(1500)
        compare(store.saves.length, 1)
        dp.s = { value: 40, min: 0, max: 100, step: 1, type: "int", saving: false }
        tryCompare(store, "saves", [40, 45], 2500)
    }
}
""" % slider

with tempfile.TemporaryDirectory() as d:
    path = Path(d) / "tst_slider.qml"
    path.write_text(qml)
    r = subprocess.run([RUNNER, "-input", str(path)], env=dict(os.environ, QT_QPA_PLATFORM="offscreen"), capture_output=True, text=True, timeout=60)
    print(r.stdout[-3000:])
    sys.exit(r.returncode)
