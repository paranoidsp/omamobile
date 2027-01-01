// SPDX-License-Identifier: MIT
// Main.qml: What's new, "Try it", and Back to the same place in its list (test/whatsnew-page).
import QtQuick
import QtTest
import "../app"
Item {
    id: root
    width: 10; height: 10
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property real radius: 8
        property var themeTokens: ({}); property string title: "Settings"; property var rows: []; property bool searching: false; property bool alone: false
        property string shown: ""; property string page: "root"; property var history: []; property int left: 0
        signal raiseRequested()
        function showKeyboard() {}
        function icon(n) { return "" }
        function navigate(p) { if (p === "root") history = []; else if (p !== page) history = history.concat(page); page = p; return true }
        function back() { if (!history.length) { ++left; return } const p = history[history.length - 1]; history = history.slice(0, -1); page = p }
    }
    property QtObject store: QtObject { property bool ready: true; property bool loading: false }
    property QtObject deviceInfo: QtObject { function refresh() {} }
    property QtObject actions: QtObject {
        id: act
        signal finished(string tool, var result, int id)
        property int n: 0
        function run(tool, args) {
            const id = ++n
            if (tool === "whatsnew") Qt.callLater(() => act.finished(tool, { can_send: true, unsent: 0, waiting: false, other: {}, features: Array.from({ length: 12 }, (_, i) => ({ id: "f" + i, text: "Feature " + i, try: i === 10 ? "category:Connectivity" : "page:apps", how: "", version: "1.2.3", vote: "", note: "", state: "" })) }, id))
            return id
        }
    }
    Loader { id: main; source: "../app/Main.qml" }
    TestCase {
        name: "whatsnew-back"; when: main.status === Loader.Ready
        function find(i, test) { if (test(i)) return i; const c = i.contentItem && i.contentItem !== i.parent ? [i.contentItem] : []; for (const k of c.concat(Array.from(i.children || []))) { const r = find(k, test); if (r) return r } return null }
        function whatsNew() { return find(main.item.contentItem, i => i.startAt !== undefined) }
        function journal() { return find(main.item.contentItem, i => i.showCategory !== undefined) }
        // the sign and the word on one middle line, in a button that is taller than both
        function sign() {
            const w = main.item
            for (const scale of [1, 1.6]) for (const size of [[412, 892], [892, 412]]) {
                w.width = size[0]; w.height = size[1]; SettingsStyle.fontScale = scale; wait(100)
                compare(find(w.contentItem, i => i.objectName === "backWord").font.pixelSize, Math.round(17 * scale))
                const s = find(w.contentItem, i => i.objectName === "backSign"), t = find(w.contentItem, i => i.objectName === "backWord")
                verify(s !== null && t !== null)
                const a = s.mapToItem(w.contentItem, 0, s.height / 2).y, b = t.mapToItem(w.contentItem, 0, t.height / 2).y
                verify(Math.abs(a - b) <= 1, "sign " + a + ", word " + b + " at " + scale + ", " + size)
            }
            SettingsStyle.fontScale = 1; w.width = 412; w.height = 892; wait(100)
        }
        function test_back() {
            const w = main.item
            journal().whatsNewRequested(); tryVerify(() => whatsNew() && whatsNew().loaded); wait(50); compare(backend.shown, "classic:whatsnew")
            sign()
            let p = whatsNew(); p.contentY = 400; p.open("page:apps"); wait(50); compare(backend.shown, "classic:apps")
            w.goBack(); tryVerify(() => whatsNew() && whatsNew().loaded); wait(50); compare(backend.shown, "classic:whatsnew"); tryVerify(() => whatsNew().contentY === 400, 3000, "at the same place")
            p = whatsNew(); p.open("category:Connectivity"); wait(50); compare(backend.shown, "journal:Connectivity")
            journal().deeper(); w.goBack(); compare(backend.shown, "journal:Connectivity", "one step at a time")
            w.goBack(); wait(50); compare(backend.shown, "classic:whatsnew"); tryVerify(() => whatsNew().contentY === 400, 3000, "at the same place")
            w.goBack(); wait(50); compare(backend.shown, "journal:home"); compare(backend.page, "root")
            w.goBack(); compare(backend.left, 1, "then the home screen")
            // the same category from the list itself goes back to the list
            journal().showCategory("Connectivity"); w.goBack(); wait(50); compare(backend.shown, "journal:home")
        }
    }
}
