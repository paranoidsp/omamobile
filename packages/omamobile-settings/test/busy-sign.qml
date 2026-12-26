// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 412; height: 892
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property real radius: 8
        property var themeTokens: ({})
    }
    SettingsBusy { id: sign; running: false }
    Item { visible: false; SettingsBusy { id: inHidden } }
    TestCase {
        name: "busysign"; when: windowShown
        property int frames: 0
        Connections { target: root.Window.window; function onFrameSwapped() { testCase.frames++ } }
        id: testCase
        function during(ms) { frames = 0; wait(ms); return frames }
        function test_1_few_frames() {
            sign.running = true
            const n = during(2100)
            verify(n >= 3 && n <= 12, n + " frames in 2.1 s")
        }
        function test_2_stops() {
            sign.running = false
            wait(100)
            const s = sign.step, h = inHidden.step
            verify(during(1000) <= 1)
            compare(sign.step, s); compare(inHidden.step, h); compare(sign.visible, false)
        }
    }
}
