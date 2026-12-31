// SPDX-License-Identifier: MIT
// Font size by minus and plus: Settings itself grows with it, and still every tap in the same place counts.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 975
    color: "#1a1b26"
    readonly property string sizeId: "accessibility.text_size"
    property QtObject actions: QtObject { signal finished(string tool, var result, int id); function run(tool, args) { return 0 } }
    property QtObject backend: QtObject { property string shown: ""; property real radius: 0; property var themeTokens: ({}); function icon(n) { return "" } function showKeyboard() {} }
    property QtObject store: QtObject {
        id: st
        property int revision: 0
        property real value: 12
        property bool saving: false
        property var log: []
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: false
        property bool profilesKnown: true; property bool historyDeletable: false; property bool keyboardWords: false; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""; property string version: ""
        property int changedCount: 0
        property var categories: []; property var pending: []; property var profiles: []; property var settings: []; property var history: []; property var keyboardChanges: []
        function setting(id) {
            return id !== root.sizeId ? ({}) : { id: id, title: "Font size", summary: "Home, bar, lock screen, Settings and most apps. Chromium and web apps keep their own size. An open terminal shows it when opened again.",
                type: "int", widget: "stepper", preview: "text", min: 9, max: 18, step: 1, default: 12, value: value, layer: "phone", known: true, saving: saving, apply: "live" }
        }
        function display(v, id) { return String(v) }
        function historyOf(id) { return log }
        function settingsIn(c) { return [] }
        function category(c) { return ({}) }
        function when(at) { return "just now" }
        function search(q) { return [] }
        function show(s) {}
        function clearMessage() {}
        function reload() {}
        function set(id, v) { log = [{ at: "", actor: "ui", reason: "", subject: "", commit: "c" + log.length, changes: [{ id: id, from: value, to: v, old: value, new: v }] }].concat(log); value = v; saving = true; ++revision; apply.restart() }
    }
    // what the phone does: the size is in shell.toml a moment later
    Timer { id: apply; interval: 100; onTriggered: { SettingsStyle.tokens = { fontScale: root.store.value / 12 }; root.store.saving = false; ++root.store.revision } }
    JournalView { id: view; anchors.fill: parent }
    TestCase {
        name: "fontsize"; when: windowShown
        function find(i, test) { if (!i || i.visible === false) return null; if (test(i)) return i; for (const k of Array.from(i.children || [])) { const r = find(k, test); if (r) return r } return null }
        function button(name) { const b = find(view, i => i.Accessible && i.Accessible.name === name && i.clicked !== undefined); verify(b !== null, "there is " + name); return b }
        function page() { let f = button("Larger"); while (f && f.contentY === undefined) f = f.parent; return f }
        function start(size, height) {
            view.home(); root.height = height
            store.log = []; store.value = size; SettingsStyle.tokens = { fontScale: size / 12 }; ++store.revision
            tryCompare(SettingsStyle, "fontScale", size / 12, 3000)
            view.openSetting(root.sizeId); wait(600)
        }
        function taps(name, pause) {
            const b = button(name), p = b.mapToItem(root, b.width / 2, b.height / 2)
            verify(p.y > 0 && p.y < root.height, name + " is on the screen")
            for (let i = 0; i < 5; ++i) { mouseClick(root, p.x, p.y); wait(pause) }
            wait(700)
        }
        function test_five_taps_in_one_place_data() {
            // slow taps are saved one by one, so the size changes in between; quick ones are saved together
            return [["Larger", 13, 18, 700, 975], ["Larger", 13, 18, 1100, 360], ["Larger", 9, 14, 150, 975],
                    ["Smaller", 18, 13, 700, 975], ["Smaller", 18, 13, 1100, 360], ["Smaller", 14, 9, 700, 360]].map(c => (
                    { tag: c[0] + " from " + c[1] + ", " + c[3] + " ms, " + c[4] + " px", name: c[0], from: c[1], to: c[2], pause: c[3], h: c[4] }))
        }
        function test_five_taps_in_one_place(d) {
            start(d.from, d.h)
            if (d.h < 500) {      // as far down as the button stays on the screen, or the page's end
                const f = page(), y = button(d.name).mapToItem(f.contentItem, 0, 0).y
                f.contentY = Math.max(0, Math.min(y - 10, f.contentHeight - f.height)); wait(50); verify(f.contentY > 0, "scrolled")
            }
            taps(d.name, d.pause)
            compare(store.value, d.to)
            tryVerify(() => Math.abs(SettingsStyle.fontScale - d.to / 12) < .001, 3000, "then Settings has the size itself")
        }
        function test_another_way_applies_at_once() {
            start(12, 975); SettingsStyle.tokens = { fontScale: 1.5 }; compare(SettingsStyle.fontScale, 1.5)
        }
    }
}
