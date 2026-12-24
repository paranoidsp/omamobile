// SPDX-License-Identifier: MIT
// The Apps page by touch, on made-up answers (test/apps-page). SHOTS=DIR also saves pictures of its states.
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
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        property int looked: 0; property int stopping: 0
        // Stop's questions are kept apart: they come with every tap on a row
        function run(tool, args) {
            ++n
            if (tool === "appmgr") { if (args[0] === "stop") stopping = n; else looked = n }
            if (tool !== "appmgr" || args[0] === "stop") { calls.push(args.join(" ")); listed = n }
            return n
        }
        property int listed: 0
        function answer(r) { finished("apps", r, listed) }
    }
    readonly property var wide: [{ level: 2, text: "Read and change all your files" }, { level: 1, text: "Play sound and use the microphone, without asking" }, { level: 0, text: "Use the internet" }]
    function world(o) {
        return Object.assign({ store: { installed: true, verified_only: true }, flatpak: true, shared: 1.15e9, apps: [
            { id: "org.gnome.Maps", name: "Maps", version: "51.1", size: 81e6, data: 3e6, summary: "Find places around the world", from: "Flathub", flathub: true, removable: true,
              publisher: "The GNOME Project", verified: true, by: "gnome.org", permissions: [{ level: 0, text: "Use the internet" }] },
            { id: "org.plain.Player", name: "A player with a rather long name for a phone", version: "2", size: 9e5, data: 0, summary: "Plays things", from: "Flathub", flathub: true, removable: true,
              publisher: "", verified: false, permissions: wide },
            { id: "org.other.Thing", name: "Thing", version: "", size: 2.4e9, data: 0, summary: "", from: "elsewhere", flathub: false, removable: false,
              publisher: "", verified: false, permissions: [] }],
            system: [{ id: "foot", name: "Foot", summary: "Terminal", package: "foot", version: "1.2-1", size: 1.5e6 }, { id: "x", name: "Files", summary: "", package: "nautilus", version: "51-1", size: 0 }] }, o || {})
    }
    AppsPage { id: page; anchors.fill: parent; anchors.margins: 20 }
    TestCase {
        name: "apps"; when: windowShown
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function item(t) { return all(page.contentItem).find(i => i.text === t) || null }
        function says(t) { return all(page.contentItem).some(i => i.text.indexOf(t) >= 0) }
        function press(t) {
            wait(30)
            const i = item(t); verify(i !== null, "there is " + t)
            let p = i.mapToItem(page.contentItem, 0, 0).y
            page.contentY = Math.max(0, Math.min(p - 300, page.contentHeight - page.height)); wait(30)
            p = i.mapToItem(root, i.width / 2, i.height / 2)
            verify(p.y > 0 && p.y < root.height, t + " is on the screen"); mouseClick(root, p.x, p.y); wait(30)
        }
        function shot(name) { if (shots !== "") { wait(50); grabImage(root).save(shots + "/" + name + ".png") } }
        readonly property string shots: ""   // test/apps-page puts a folder here
        function fresh(o) { actions.finished("apps", root.world(o), page.reqId); page.openedId = ""; page.askingId = ""; page.systemShown = false; page.failed = false; page.status = ""; page.contentY = 0; actions.calls = []; wait(30) }

        function test_1_before_anything_opens() {
            fresh(); shot("list")
            verify(says("Published by The GNOME Project")); verify(says("Verified by gnome.org"))
            verify(item("Not verified") !== null, "plain words, without a tap"); verify(says("The publisher is not named"))
            verify(says("Not verified: from elsewhere, not from Flathub"))
            verify(!says("Use the internet"), "folded")
        }
        function test_2_what_it_may_use() {
            fresh(); press("A player with a rather long name for a phone")
            verify(says("Read and change all your files") && says("use the microphone") && says("Plays things")); shot("opened")
            press("Maps"); verify(!says("Plays things"), "one at a time"); verify(says("its own data: 3 MB"))
        }
        function test_3_remove_asks() {
            fresh(); press("Maps"); press("Remove"); compare(actions.calls.length, 0); verify(says("Remove Maps?")); shot("remove")
            press("Cancel"); compare(actions.calls.length, 0); verify(!says("Remove Maps?"))
            press("Open"); compare(actions.calls, ["open org.gnome.Maps"]); verify(says("Find places"), "a button doesn't fold the row"); actions.calls = []
            press("Remove"); press("Remove, keep its data"); compare(actions.calls, ["remove org.gnome.Maps keep"]); verify(says("Removing Maps..."))
            actions.answer({ ok: true }); compare(actions.calls[1], "list")
            const w = root.world(); w.apps.shift(); actions.answer(w); wait(30); verify(item("Maps") === null)
            press("Thing"); verify(item("Remove") === null, "not the person's to remove"); verify(says("use nothing outside its own folder"))
        }
        function test_4_a_failure_stays() {
            fresh(); press("Maps"); press("Remove"); press("Remove with its data"); compare(actions.calls, ["remove org.gnome.Maps delete"])
            actions.answer({ error: "it could not be removed: busy" }); actions.answer(root.world()); wait(30)
            verify(says("it could not be removed: busy")); verify(item("Maps") !== null)
        }
        function test_5_store() {
            fresh(); const s = findChild(page, "verifiedOnly"); verify(s.checked)
            const p = s.mapToItem(root, s.width / 2, s.height / 2); mouseClick(root, p.x, p.y)
            compare(actions.calls, ["store all"]); verify(s.checked, "shows what the store has, not the tap")
            actions.answer({ ok: true }); actions.answer(root.world({ store: { installed: true, verified_only: false } })); wait(30); verify(!s.checked)
            fresh(); press("Open the app store"); compare(actions.calls, ["open io.github.kolunmi.Bazaar"])
            fresh({ store: { installed: false, verified_only: null }, apps: [], shared: 0 }); shot("none")
            verify(says("No app store is installed")); verify(!s.visible); verify(says("None yet")); verify(item("Clean up") === null)
        }
        function test_6_system() {
            fresh(); verify(!says("nautilus")); press("Came with the phone (2)  ›"); verify(says("nautilus 51-1")); shot("system")
            press("Foot"); compare(actions.calls.length, 0); press("Open"); compare(actions.calls, ["open foot"])
        }
        function running(yes) { actions.finished("appmgr", { id: page.openedId, units: yes ? ["app-x.scope"] : [] }, actions.looked); wait(30) }
        function test_8_stop() {
            fresh(); press("Maps"); verify(item("Stop") === null, "not before it is known to run"); running(false); verify(item("Stop") === null)
            press("Maps"); press("Maps"); running(true); shot("running"); press("Stop"); compare(actions.calls, ["stop org.gnome.Maps"]); verify(says("Stopping..."))
            press("Stop"); compare(actions.calls.length, 1, "once")
            actions.finished("appmgr", { ok: true, stopped: ["app-x.scope"] }, actions.stopping); running(false); verify(says("Stopped.") && item("Stop") === null)
            press("Came with the phone (2)  ›"); press("Foot"); verify(!says("Stopped."), "said under its own app only"); running(true); shot("system-running")
            press("Stop"); actions.finished("appmgr", { error: "could not stop it" }, actions.stopping); wait(30); verify(says("could not stop it"))
            const late = actions.looked; press("Files"); actions.finished("appmgr", { units: ["app-foot.scope"] }, late); wait(30); verify(item("Stop") === null, "a late answer about another app")
        }
        function test_7_fits() {
            fresh(); press("A player with a rather long name for a phone"); press("Remove")
            for (const i of all(page.contentItem)) { const x = i.mapToItem(root, 0, 0).x; verify(x >= 0 && x + i.width <= root.width + 1, "inside the screen: " + i.text + " at " + x + " wide " + i.width) }
        }
    }
}
