// SPDX-License-Identifier: MIT
// "Reset to default": there when somebody set it, or when the phone has something else than the default; it acts only on a tap.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 975
    color: "#1a1b26"
    readonly property string touch: "haptics.touch.enabled"
    property QtObject actions: QtObject { signal finished(string tool, var result, int id); function run(tool, args) { return 0 } }
    property QtObject backend: QtObject { property string shown: ""; property real radius: 0; property var themeTokens: ({}); function icon(n) { return "" } function showKeyboard() {} }
    property QtObject store: QtObject {
        property int revision: 0
        property var row: ({})
        property var resets: []
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: false
        property bool profilesKnown: true; property bool historyDeletable: false; property bool keyboardWords: false; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""
        property int changedCount: 0
        property var categories: []; property var pending: []; property var profiles: []; property var settings: []; property var history: []; property var keyboardChanges: []
        function setting(id) { return id !== root.touch ? ({}) : Object.assign({ id: id, title: "Touch vibration", summary: "", type: "bool", widget: "switch", known: true, saving: false, apply: "live", backend: "command" }, row) }
        function display(v, id) { return String(v) }
        function historyOf(id) { return [] }
        function settingsIn(c) { return [] }
        function category(c) { return ({}) }
        function when(at) { return "just now" }
        function search(q) { return [] }
        function show(s) {}
        function clearMessage() {}
        function reload() {}
        function set(id, v) {}
        function reset(id) { resets = resets.concat([id]) }
    }
    JournalView { id: view; anchors.fill: parent }
    TestCase {
        name: "reset"; when: windowShown
        function find(i, test) { if (!i || i.visible === false) return null; if (test(i)) return i; for (const k of Array.from(i.children || [])) { const r = find(k, test); if (r) return r } return null }
        function button() { return find(view, i => i.text === "Reset to default" && i.clicked !== undefined) }
        function test_button_data() {
            const once = { enforce: "once", default: true }
            return [
                { tag: "carried over as off", row: Object.assign({ layer: "default", value: false, live: false }, once), there: true },
                { tag: "the default itself", row: Object.assign({ layer: "default", value: true, live: true }, once), there: false },
                { tag: "not read yet", row: Object.assign({ layer: "default", value: true }, once), there: false },
                { tag: "set by somebody", row: Object.assign({ layer: "phone", value: true, live: true }, once), there: true },
                { tag: "pinned by the profile", row: Object.assign({ layer: "profile", locked: true, value: false, live: false }, once), there: false },
                { tag: "no default", row: { layer: "default", enforce: false, value: 40, live: 40 }, there: false },
                { tag: "a reset does nothing there", row: { layer: "default", default: true, value: false, live: false }, there: false },
                { tag: "what you made", row: { layer: "default", enforce: false, user_data: true, default: true, value: false, live: false }, there: false }]
        }
        function test_button(d) {
            view.home(); store.resets = []; store.row = d.row; ++store.revision
            view.openSetting(root.touch); wait(400)
            compare(button() !== null, d.there)
            compare(store.resets.length, 0, "nothing is reset without a tap")
            if (d.there) { const b = button(); b.clicked(); compare(store.resets, [root.touch]) }
        }
    }
}
