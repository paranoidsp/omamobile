// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 412; height: 892
    color: backend.background
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property real radius: 8
        property var themeTokens: ({})
    }
    KeyboardVersionPage {
        id: page; anchors.fill: parent; anchors.margins: 20
        installed: "2.0-9"
        changes: {
            const all = [{ version: "2.0-9", lines: ["In the terminal:", "\u2022 | has = < > and <b>more</b>, " + "a long line ".repeat(20)] }]
            for (let i = 8; i > 0; i--) all.push({ version: "2.0-" + i, lines: ["\u2022 " + "something changed ".repeat(12)] })
            return all
        }
    }
    TestCase {
        name: "kbdversion"; when: windowShown
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function test_1_newest_first() {
            wait(50)
            verify(says("2.0-9, on this phone")); verify(says("< > and <b>more</b>"), "signs are signs")
            for (const i of all(page)) { const right = i.mapToItem(root, i.width, 0).x; verify(right <= root.width - 19, i.text + " fits"); verify(!i.truncated) }
        }
        function test_1b_the_installed_one() {
            page.installed = "2.0-8"; wait(50); verify(says("2.0-8, on this phone") && !says("2.0-9, on"))
            page.installed = "2.0-10"; wait(50); verify(says("2.0-10, on this phone") && !says("2.0-9, on") && says("2.0-9"))
            page.installed = "2.0-9"; wait(50); verify(!says("2.0-10"))
        }
        function test_2_the_oldest_by_finger() {
            for (let n = 0; n < 12; n++) { mouseDrag(root, 200, 800, 0, -650); wait(250) }
            verify(says("2.0-1"))
        }
    }
}
