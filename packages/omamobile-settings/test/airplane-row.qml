// SPDX-License-Identifier: MIT
// A setting with risk="lockout" and confirm="remote" (airplane mode) must not show "asks to keep" on its row,
// and its detail page explains that a tap here stays while remote callers ask.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 975
    color: "#1a1b26"
    property QtObject actions: QtObject { signal finished(string tool, var result, int id); function run(tool, args) { return 0 } }
    property QtObject backend: QtObject { property string shown: ""; property real radius: 0; property var themeTokens: ({}); function icon(n) { return "" } function showKeyboard() {} }
    property QtObject store: QtObject {
        property int revision: 0
        property var rows: [
            { id: "connectivity.airplane", title: "Airplane mode", summary: "Every radio off.", page: "Connectivity", section: "Radios", type: "bool", widget: "toggle", layer: "default", value: false, locked: false, risk: "lockout", confirm: "remote", confirm_seconds: 15, apply: "live", backend: "command" },
            { id: "connectivity.wifi", title: "Wi-Fi", summary: "The Wi-Fi radio.", page: "Connectivity", section: "Wi-Fi", type: "bool", widget: "toggle", layer: "default", value: true, locked: false, risk: "lockout", confirm_seconds: 15, apply: "live", backend: "command" }
        ]
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: false
        property bool profilesKnown: true; property bool historyDeletable: false; property bool keyboardWords: false; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""
        property int changedCount: 0
        property var categories: [{ name: "Connectivity", icon: "network", count: 2, changed: 0, checking: false, glance: "Radios" }]
        property var pending: []; property var profiles: []; property var settings: rows; property var history: []; property var keyboardChanges: []
        function setting(id) { return rows.find(r => r.id === id) || ({}) }
        function display(v, id) { return v === true ? "On" : v === false ? "Off" : String(v) }
        function historyOf(id) { return [] }
        function settingsIn(c) { return c === "Connectivity" ? rows : [] }
        function category(c) { return categories[0] }
        function when(at) { return "just now" }
        function search(q) { return [] }
        function show(s) {}
        function clearMessage() {}
        function reload() {}
        function set(id, v) {}
        function reset(id) {}
    }
    JournalView { id: view; anchors.fill: parent }
    TestCase {
        name: "airplaneRow"; when: windowShown
        function all(i, out) {
            out = out || []
            if (!i || i.visible === false) return out
            // Chip aliases label.text, so only leaf Text items (have contentWidth) should be counted.
            if (typeof i.text === "string" && i.text !== "" && i.contentWidth !== undefined) out.push(i.text)
            for (const k of Array.from(i.children || [])) all(k, out)
            return out
        }
        function countText(needle) { return all(view).filter(t => t.indexOf(needle) >= 0).length }
        function test_row_chip_and_detail_note() {
            view.home()
            view.openCategory("Connectivity")
            wait(400)
            // Wi-Fi keeps "asks to keep"; airplane (confirm="remote") must not show it.
            compare(countText("asks to keep"), 1)
            view.openSetting("connectivity.airplane")
            wait(400)
            compare(countText("A tap here stays."), 1)
            compare(countText("A change here asks to be kept"), 0)
            view.home()
            view.openSetting("connectivity.wifi")
            wait(400)
            compare(countText("A change here asks to be kept"), 1)
        }
    }
}
