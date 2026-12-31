// SPDX-License-Identifier: MIT
// Sound & Haptics > Vibration, and the alarm sounds, with the settings as they are shipped (entries.js, from settings.d).
import QtQuick
import QtTest
import "../app"
import "../app/entries.js" as Entries
Rectangle {
    id: root
    width: 480; height: 975
    color: "#1a1b26"
    property QtObject backend: QtObject { property string shown: ""; property real radius: 0; property var themeTokens: ({}); function icon(n) { return "" } function showKeyboard() {} }
    property QtObject actions: QtObject {
        property var ran: []
        signal finished(string tool, var result, int id)
        function run(tool, args) { ran = ran.concat([tool + " " + args.join(" ")]); return ran.length }
    }
    property QtObject store: QtObject {
        id: st
        property int revision: 0
        property var values: ({})
        property var did: []
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: false; property bool quiet: false
        property bool profilesKnown: true; property bool historyDeletable: false; property bool keyboardWords: false; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""; property string version: ""
        property int changedCount: 0; property int saveState: 0; property int saveTurn: 0; property int saveDelay: 5000
        property var categories: []; property var pending: []; property var profiles: []; property var settings: []; property var history: []; property var keyboardChanges: []
        function setting(id) {
            const e = Entries.all[id]
            if (!e) return ({})
            return Object.assign({ id: id, locked: false, value: values[id] !== undefined ? values[id] : e.default, layer: values[id] !== undefined ? "phone" : "default",
                                   widget: e.type === "bool" ? "toggle" : e.type === "enum" ? "choice" : "slider" }, e)
        }
        function display(v, id) { const e = Entries.all[id] || {}; return (e.labels || {})[String(v)] || String(v) + (e.unit ? " " + e.unit : "") }
        function historyOf(id) { return [] }
        function settingsIn(c) { return Object.keys(Entries.all).map(setting).filter(s => s.page === c) }
        function category(c) { return ({}) }
        function when(at) { return "just now" }
        function search(q) { return [] }
        function show(s) {}
        function clearMessage() {}
        function put(id, v) { const n = Object.assign({}, values); if (v === undefined) delete n[id]; else n[id] = v; values = n; ++revision }
        function preview(id, v) { did = did.concat(["preview " + id + " " + v]) }
        function set(id, v) { did = did.concat(["set " + id + " " + v]); put(id, v) }
        function reset(id) { did = did.concat(["reset " + id]); put(id, undefined) }
    }
    JournalView { id: view; anchors.fill: parent }
    TestCase {
        name: "vibration"; when: windowShown
        function find(i, test) { if (!i || i.visible === false) return null; if (test(i)) return i; for (const k of Array.from(i.children || [])) { const r = find(k, test); if (r) return r } return null }
        function named(n) { return find(view, i => i.objectName === n) }
        function tap(n) {
            const b = named(n); verify(b !== null, "there is " + n)
            let f = b; while (f && f.contentY === undefined) f = f.parent
            if (f) f.contentY = Math.max(0, Math.min(f.contentHeight - f.height, b.mapToItem(f.contentItem, 0, 0).y - 200))
            wait(50); mouseClick(b); wait(20)
        }
        function init() { view.home(); store.values = ({}); store.did = []; actions.ran = []; ++store.revision; view.openCategory("Sound & Haptics"); wait(500) }
        function open() { tap("vibrationPage"); wait(500); verify(named("try-alarm") !== null, "the page is open") }
        function test_one_row_leads_to_it() {
            for (const t of ["Alarm vibration strength", "Notification buzz strength", "Vibration limit"])
                verify(find(view, i => i.text === t) === null, t + " is on the Vibration page only")
            verify(find(view, i => i.text === "Alarm sound") !== null)
            open()
            for (const w of ["alarm", "call", "notification", "keypress"]) verify(named("try-" + w) !== null, w)
            verify(named("back-alarm") === null, "nothing to go back from")
        }
        function test_try_plays_that_one_alone() {
            open()
            tap("try-call"); tryCompare(actions, "ran", ["haptics try call"], 2000)
            tap("try-call"); tryCompare(actions, "ran", ["haptics try call", "haptics quiet"], 2000)
            tap("try-alarm"); tryVerify(() => actions.ran.length === 3, 2000)
            actions.finished("haptics", { error: "it could not be played" }, 3); wait(50)
            verify(find(view, i => i.text === "it could not be played") !== null, "a failure is told")
            tap("try-keypress"); tryVerify(() => actions.ran.length === 4, 2000)
            view.back(); tryCompare(actions, "ran", ["haptics try call", "haptics quiet", "haptics try alarm", "haptics try keypress", "haptics quiet"], 2000)
        }
        function test_a_slider_works_at_once_and_is_saved_once() {
            open()
            const s = named("haptics.alarm.strength"); compare(s.value, 60)
            mousePress(s, s.width * .6, s.height / 2); mouseMove(s, s.width * .7, s.height / 2); mouseMove(s, s.width * .8, s.height / 2); mouseRelease(s, s.width * .8, s.height / 2)
            verify(store.did.length > 0 && store.did.every(x => x.startsWith("preview haptics.alarm.strength")), store.did.join())
            tap("try-alarm"); compare(actions.ran.length, 0, "Try waits until the phone has the value"); tryCompare(actions, "ran", ["haptics try alarm"], 2000)
            tryVerify(() => store.did.filter(x => x.startsWith("set ")).length === 1, 3000)
            verify(store.values["haptics.alarm.strength"] > 60)
            wait(1500); compare(store.did.filter(x => x.startsWith("set ")).length, 1)
        }
        function test_soft_and_back() {
            store.put("haptics.call.length", 400); store.put("haptics.alarm.pause", 900); open()
            tap("haptics.alarm.soft-on"); compare(store.did, ["set haptics.alarm.soft true"])
            tap("back-alarm"); compare(store.did, ["set haptics.alarm.soft true", "reset haptics.alarm.pause", "reset haptics.alarm.soft"])
            compare(store.values, { "haptics.call.length": 400 }, "the call keeps its own")
            verify(named("back-alarm") === null && named("back-call") !== null)
        }
        function test_the_limit_is_told() {
            const told = () => find(view, i => String(i.text).startsWith("The vibration limit is 50")) !== null
            open(); verify(!told()); store.put("haptics.max", 50); wait(50); verify(told())
        }
        function test_alarm_sounds() {
            view.openSetting("sound.alarms.sound"); wait(500); actions.ran = []
            tap("sound-bell"); compare(actions.ran, ["haptics hear bell"]); compare(store.values["sound.alarms.sound"], "bell")
            tap("sound-bell"); compare(actions.ran, ["haptics hear bell", "haptics quiet"]); compare(store.did.length, 1)
            tap("sound-full"); view.back(); tryVerify(() => actions.ran[actions.ran.length - 1] === "haptics quiet", 2000)
        }
    }
}
