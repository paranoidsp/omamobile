// SPDX-License-Identifier: MIT
// The path on a setting's page and the ways back, with the settings as they are shipped (test/setting-path), at 412 px.
import QtQuick
import QtTest
import "../app"
import "../app/entries.js" as Entries
Rectangle {
    id: root
    width: 412; height: 892
    readonly property string shots: ""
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
        property bool busy: false; property bool checking: false; property bool messageIsError: false; property bool passwordChangeable: true; property bool quiet: false
        property bool profilesKnown: true; property bool historyDeletable: true; property bool keyboardWords: true; property string keyboardVersion: ""
        property string message: ""; property string patternState: ""; property string phone: "op7"; property string profile: "lab"; property string shotFile: ""; property string shotRoute: ""; property string switchingTo: ""; property string version: ""
        property int changedCount: 0; property int saveState: 0; property int saveTurn: 0; property int saveDelay: 5000
        property var categories: ["Display", "Connectivity", "Sound & Haptics", "Keyboard", "Lock & Security", "Power & Battery"].map(c => ({ name: c })); property var pending: []; property var profiles: []; property var settings: []; property var history: []; property var keyboardChanges: []
        signal historyDeleted(bool ok, string why)
        signal passwordDone(var r)
        function setting(id) {
            const e = Entries.all[id]
            if (!e) return ({})
            return Object.assign({ id: id, locked: false, value: values[id] !== undefined ? values[id] : e.default, layer: values[id] !== undefined ? "phone" : "default",
                                   widget: e.type === "bool" ? "toggle" : e.type === "enum" ? "choice" : e.type === "string" ? "text" : "slider" }, e)
        }
        function display(v, id) { const e = Entries.all[id] || {}; return (e.labels || {})[String(v)] || String(v) + (e.unit ? " " + e.unit : "") }
        function historyOf(id) { return [] }
        function settingsIn(c) { return Object.keys(Entries.all).map(setting).filter(s => s.page === c) }
        function category(c) { return ({ name: c, icon: "", count: settingsIn(c).length, changed: 0, checking: false, glance: "" }) }
        function when(at) { return "just now" }
        function search(q) { const w = q.toLowerCase(); return Object.keys(Entries.all).map(setting).filter(s => String(s.title).toLowerCase().indexOf(w) >= 0) }
        function show(s) {}
        function clearMessage() {}
        function put(id, v) { const n = Object.assign({}, values); if (v === undefined) delete n[id]; else n[id] = v; values = n; ++revision }
        function preview(id, v) { did = did.concat(["preview " + id + " " + v]) }
        function set(id, v) { did = did.concat(["set " + id + " " + v]); put(id, v) }
        function reset(id) { did = did.concat(["reset " + id]); put(id, undefined) }
    }
    // Main.qml's margins around the view
    Item { anchors.fill: parent; anchors.margins: 20; JournalView { id: view; anchors.fill: parent } }
    TestCase {
        name: "setting_path"; when: windowShown
        function find(i, test) { if (!i || i.visible === false) return null; if (test(i)) return i; for (const k of Array.from(i.children || [])) { const r = find(k, test); if (r) return r } return null }
        function named(n) { return find(view, i => i.objectName === n) }
        function says(t) { return find(view, i => i.text === t) !== null }
        function stack() { return find(view, i => i.depth !== undefined && i.currentItem !== undefined) }
        function page() { return stack().currentItem }
        function path() { const out = []; for (let i = 0; named("path:" + i) !== null; ++i) out.push(named("path:" + i).text); return out.join(" > ") }
        function inView(item) { const y = item.mapToItem(page(), 0, 0).y; return y >= 0 && y + item.height <= page().height + 1 }
        function rowOf(id) { return find(page().contentItem, i => i.settingId === id && i !== page()) }
        function marked() { return named("mark") }
        // a page that slides in takes no taps until it is there
        function settle() { wait(50); tryVerify(() => !stack().busy, 3000); wait(100) }
        function tapItem(b) { mouseClick(b); settle() }
        function tap(n) { const b = named(n); verify(b !== null, "there is " + n); tapItem(b) }
        function open(category) { view.openCategory(category); settle() }
        // a row further down is scrolled to first, as a finger would
        function tapRow(id) {
            const r = rowOf(id); verify(r !== null, "a row for " + id)
            page().contentY = Math.max(0, Math.min(page().contentHeight - page().height, r.mapToItem(page().contentItem, 0, 0).y - 200))
            wait(50); mouseClick(r, 20, r.height / 2); settle()
        }
        function search(q) { const f = view.searchField; f.text = q; view.query = q; wait(100) }
        function shot(name) { if (root.shots === "") return; wait(300); grabImage(root).save(root.shots + "/" + name + ".png") }
        function onPage(category, id) {
            compare(page().category, category)
            tryVerify(() => marked() !== null, 1000, "marked")
            wait(150)
            const r = rowOf(id); verify(inView(r), id + " is on screen")
            const a = r.mapToItem(root, 0, 0), b = marked().mapToItem(root, 0, 0)
            verify(Math.abs(a.y - b.y) < 2 && Math.abs(a.x - b.x) < 2 && marked().height === r.height, "the mark lies on it")
        }
        function init() { view.home(); store.values = ({}); actions.ran = []; ++store.revision; settle() }

        function test_1_found_back_to_the_neighbours_back_to_the_results() {
            search("hold a key")
            verify(rowOf("keyboard.hold-ms") !== null); shot("1-search")
            tapRow("keyboard.hold-ms")
            compare(page().settingId, "keyboard.hold-ms")
            compare(path(), "Keyboard > Typing"); shot("2-setting")
            view.back(); settle()
            onPage("Keyboard", "keyboard.hold-ms"); shot("3-page")
            compare(stack().depth, 2); compare(path(), "")
            tryVerify(() => marked() === null, 4000, "the mark goes after a moment")
            view.back(); settle()
            compare(stack().depth, 1); compare(view.query, "hold a key"); compare(view.searchField.text, "hold a key")
            verify(rowOf("keyboard.hold-ms") !== null, "the results are still there"); shot("4-results-again")
            view.back(); wait(100)
            compare(view.query, ""); compare(view.searchField.text, ""); verify(!view.back(), "then out of Settings, as before")
        }
        function test_2_a_neighbour_after_the_search() {
            search("hold a key"); tapRow("keyboard.hold-ms"); view.back(); settle()
            const other = store.settingsIn("Keyboard").find(s => s.id !== "keyboard.hold-ms" && s.section === "Typing").id
            tapRow(other); compare(page().settingId, other); compare(stack().depth, 3)
            view.back(); settle(); compare(page().category, "Keyboard"); compare(stack().depth, 2)
            view.back(); settle(); compare(stack().depth, 1); compare(view.query, "hold a key")
        }
        function test_3_from_its_page_back_as_before() {
            open("Keyboard"); tapRow("keyboard.hold-ms"); compare(path(), "Keyboard > Typing"); compare(stack().depth, 3)
            view.back(); settle(); compare(page().category, "Keyboard"); compare(stack().depth, 2); verify(marked() === null, "nothing marked on a plain way back")
            view.back(); settle(); compare(stack().depth, 1); verify(!view.back())
        }
        function test_4_the_path_goes_back_to_the_page_that_is_there() {
            open("Keyboard"); tapRow("keyboard.hold-ms")
            const below = stack().get(1)
            tap("path:0")
            compare(page(), below, "the same page, not a second one"); compare(stack().depth, 2); onPage("Keyboard", "keyboard.hold-ms")
            view.back(); settle(); compare(stack().depth, 1)
        }
        function test_5_the_path_from_a_search() {
            search("hold a key"); tapRow("keyboard.hold-ms"); tap("path:0")
            compare(stack().depth, 2); onPage("Keyboard", "keyboard.hold-ms")
            view.back(); settle(); compare(stack().depth, 1); compare(view.query, "hold a key")
        }
        function test_6_the_section_in_the_path() {
            search("hold a key"); tapRow("keyboard.hold-ms"); tap("path:1")
            compare(page().category, "Keyboard"); tryVerify(() => marked() !== null, 1000)
            const s = named("section:Typing"); verify(inView(rowOf("keyboard.hold-ms")) || s.height > page().height)
            compare(Math.round(marked().height), Math.round(s.height))
        }
        function test_7_a_vibration_setting() {
            search("alarm vibration strength"); tapRow("haptics.alarm.strength")
            compare(path(), "Sound & Haptics > Vibration"); shot("5-vibration-setting")
            view.back(); settle()
            compare(page().key, "vibration"); tryVerify(() => marked() !== null, 1000); wait(150)
            verify(inView(named("haptics.alarm.strength")), "its slider is on screen"); shot("6-vibration-page")
            compare(path(), "Sound & Haptics"); compare(stack().depth, 2)
            view.back(); settle(); compare(stack().depth, 1); compare(view.query, "alarm vibration strength")
        }
        function test_8_vibration_path_up() {
            open("Sound & Haptics"); view.openSetting("haptics.max"); settle()
            tap("path:1"); compare(page().key, "vibration"); compare(stack().depth, 3); tryVerify(() => marked() !== null, 1000)
            tap("path:0"); compare(page().category, "Sound & Haptics"); compare(stack().depth, 2)
            tryVerify(() => marked() !== null, 1000); wait(150); verify(inView(named("vibrationPage")))
        }
        function test_9_opened_from_elsewhere_and_deep_links() {
            view.openAdvanced(); settle(); view.openSetting("keyboard.hold-ms"); settle()
            view.back(); settle(); compare(page().scope, "all", "back to Advanced, as before"); compare(page().category, undefined)
            view.openSetting("keyboard.hold-ms"); settle(); tap("path:0")
            compare(stack().depth, 3); onPage("Keyboard", "keyboard.hold-ms")
            search("hold a key")
            view.showCategory("Display"); settle()   // --page and Open() from outside
            compare(stack().depth, 2); compare(view.query, ""); compare(path(), "")
            view.back(); settle(); compare(stack().depth, 1); verify(!view.back())
        }
        function test_a_the_pattern_without_one_enrolled() {
            store.patternState = "unset"; ++store.revision
            search("pattern"); view.openSetting("lock.pattern"); settle(); view.back(); settle()
            compare(page().category, "Lock & Security"); tryVerify(() => marked() !== null, 1000)
            wait(150); compare(Math.round(marked().height), Math.round(named("patternCard").height))
            store.patternState = ""
        }
        function test_b_pages_of_their_own() {
            const pages = [["Keyboard", "keyboardWords", () => view.openKeyboardWords(), "Keyboard"],
                           ["Keyboard", "keyboardVersion", () => view.openKeyboardVersion(), "Keyboard"],
                           ["Connectivity", "hotspotNames", () => view.openHotspot(), "Connectivity > Sharing"],
                           ["Power & Battery", "deleteHistory", () => view.openDeleteHistory(), "Power & Battery > Battery history"],
                           ["Lock & Security", "changePassword", () => view.openPassword(), "Lock & Security"],
                           ["Sound & Haptics", "vibrationPage", () => view.openVibration(), "Sound & Haptics"]]
            store.keyboardChanges = [{ version: "1", changes: ["x"] }]; ++store.revision
            for (const p of pages) {
                view.home(); settle(); open(p[0]); p[2](); settle()
                compare(path(), p[3]); shot("own-" + p[1])
                tap("path:0")
                compare(page().category, p[0]); compare(stack().depth, 2, p[1])
                tryVerify(() => marked() !== null, 1000, p[1]); wait(150)
                verify(inView(named(p[1])), p[1] + " is on screen")
            }
            store.keyboardChanges = []
        }
        function test_c_large_text_fits_and_has_names() {
            SettingsStyle.tokens = { fontScale: 1.5 }; SettingsStyle.fontScale = 1.5
            search("hold a key"); tapRow("keyboard.hold-ms")
            for (const s of store.settings.concat(Object.keys(Entries.all).map(store.setting))) {
                view.home(); wait(0); view.openSetting(s.id); wait(30)
                for (let i = 0; named("path:" + i) !== null; ++i) {
                    const b = named("path:" + i), x = b.mapToItem(root, 0, 0).x
                    verify(x >= 0 && x + b.width <= root.width - 19, s.id + ": " + b.text + " fits")
                    verify(b.height >= 48 && b.width >= 48, s.id + ": big enough")
                    compare(b.Accessible.name, "Open " + b.text)
                }
            }
            SettingsStyle.tokens = ({}); SettingsStyle.fontScale = 1
        }
        function test_d_pictures() {
            if (root.shots === "") return
            const themes = { dark: { background: "#1a1b26", foreground: "#c0caf5", accent: "#7aa2f7", muted: "#8a92b8" },
                             light: { background: "#eff1f5", foreground: "#4c4f69", accent: "#1e66f5", muted: "#5c5f77" } }
            for (const theme in themes) for (const size of [1, 1.4]) {
                SettingsStyle.tokens = Object.assign({ fontScale: size }, themes[theme]); SettingsStyle.fontScale = size
                root.color = themes[theme].background
                const tag = theme + (size > 1 ? "-large" : "")
                view.home(); view.clearSearch(); wait(300); search("hold a key"); shot(tag + "-1-search")
                tapRow("keyboard.hold-ms"); shot(tag + "-2-setting")
                view.back(); settle(); shot(tag + "-3-page-marked")
                view.back(); settle(); shot(tag + "-4-results-again")
                view.home(); view.openSetting("battery.charge_limit"); settle(); shot(tag + "-5-other-setting")
                view.home(); view.openSetting("haptics.alarm.strength"); settle(); shot(tag + "-6-vibration-setting")
                tap("path:1"); shot(tag + "-7-vibration-page")
                view.home(); open("Power & Battery"); view.openDeleteHistory(); settle(); shot(tag + "-8-own-page")
            }
        }
    }
}
