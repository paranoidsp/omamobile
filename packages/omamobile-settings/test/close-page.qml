// SPDX-License-Identifier: MIT
// Minus and plus wait half a second for the next tap. Closing the app in that time saves at once.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 975
    readonly property string knob: "test.size"
    property QtObject actions: QtObject { signal finished(string tool, var result, int id); function run(tool, args) { return 0 } }
    property QtObject backend: QtObject { property string shown: ""; property real radius: 0; property var themeTokens: ({}); function icon(n) { return "" } function showKeyboard() {} }
    property QtObject store: QtObject {
        property int revision: 0
        property real value: 12
        property bool saving: false
        property var sets: []
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: false
        property bool profilesKnown: true; property bool historyDeletable: false; property bool keyboardWords: false; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""; property string version: ""
        property int changedCount: 0
        property var categories: []; property var pending: []; property var profiles: []; property var settings: []; property var history: []; property var keyboardChanges: []
        function setting(id) {
            return id !== root.knob ? ({}) : { id: id, title: "Size", summary: "", type: "int", widget: "stepper", min: 9, max: 18, step: 1, default: 12, value: value, layer: "phone", known: true, saving: saving, apply: "live" }
        }
        function display(v, id) { return String(v) }
        function historyOf(id) { return [] }
        function settingsIn(c) { return [] }
        function category(c) { return ({}) }
        function when(at) { return "" }
        function search(q) { return [] }
        function show(s) {}
        function clearMessage() {}
        function reload() {}
        function set(id, v) { sets = sets.concat([v]); value = v; ++revision }
    }
    JournalView { id: view; anchors.fill: parent }
    TestCase {
        name: "close"; when: windowShown
        function find(i, test) { if (!i || i.visible === false) return null; if (test(i)) return i; for (const k of Array.from(i.children || [])) { const r = find(k, test); if (r) return r } return null }
        function tap(name) { const b = find(view, i => i.Accessible && i.Accessible.name === name && i.clicked !== undefined); verify(b !== null, "there is " + name); mouseClick(b) }
        function init() { view.home(); store.saving = false; store.value = 12; store.sets = []; ++store.revision; view.openSetting(root.knob); wait(600) }
        function test_a_tap_then_closed() {
            tap("Larger"); tap("Larger")
            compare(store.sets.length, 0, "it waits for the next tap")
            Qt.application.aboutToQuit()
            compare(store.sets, [14], "closing saves it")
            wait(700)
            compare(store.sets, [14], "once")
        }
        function test_closed_while_the_one_before_is_saved() {
            store.saving = true; ++store.revision
            tap("Smaller"); wait(700)
            compare(store.sets.length, 0, "it waits for the save that runs")
            Qt.application.aboutToQuit()
            compare(store.sets, [11])
        }
        function test_nothing_waits() { Qt.application.aboutToQuit(); compare(store.sets.length, 0) }
    }
}
