// SPDX-License-Identifier: MIT
// The hotspot page by touch, on made-up answers (test/hotspot-page [PICTURES_DIR]).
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
        function showKeyboard() {}
    }
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        function run(tool, args, input) { calls.push(args.join("|") + (input ? " " + input : "")); return ++n }
        function answer(r) { finished("hotspot", r, n) }
    }
    HotspotPage { id: page; anchors.fill: parent; anchors.margins: 20 }
    TestCase {
        name: "hotspot"; when: windowShown
        readonly property string shots: ""   // test/hotspot-page puts a folder here
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function item(t) { return all(page).find(i => i.text === t) || null }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function press(t) { wait(30); const i = item(t); verify(i !== null, "there is " + t); const p = i.mapToItem(root, i.width / 2, i.height / 2); verify(p.y > 0 && p.y < root.height, "on the screen"); mouseClick(root, p.x, p.y); wait(30) }
        function shot(name) { if (shots !== "") { wait(50); grabImage(root).save(shots + "/" + name + ".png") } }
        function answer(r) { actions.answer(r); wait(30) }
        function last() { return actions.calls[actions.calls.length - 1] }
        readonly property var ssid: findChild(page, "hotspotName")
        readonly property var secret: findChild(page, "hotspotPassword")
        readonly property var save: findChild(page, "saveHotspot")
        function fresh(r) { page.loaded = false; page.busy = false; page.asking = false; page.status = ""; secret.clear(); page.shown = false; page.refresh(); answer(r); actions.calls = [] }

        function test_1_as_it_is() {
            fresh({ name: "Test 1", on: false, people: 0 }); compare(ssid.text, "Test 1"); compare(secret.text, ""); verify(!save.enabled); shot("hotspot")
            for (const i of all(page)) verify(i.mapToItem(root, i.width, 0).x <= root.width, i.text + " fits the width")
            press("Show"); compare(last(), "get|password"); answer({ password: "made-up-1" }); compare(secret.text, "made-up-1"); compare(secret.echoMode, TextInput.Normal); verify(!save.enabled, "looking is no change"); shot("hotspot-shown")
            secret.selectAll(); compare(secret.selectedText, "", "nothing to copy")
            press("Hide"); compare(secret.text, "", "forgotten"); compare(secret.echoMode, TextInput.Password)
        }
        function test_2_off() {
            fresh({ name: "Test 1", on: false, people: 0 }); ssid.text = "Test 2"; verify(save.enabled); press("Save"); compare(last(), "get"); answer({ name: "Test 1", on: false, people: 0 })
            verify(!page.asking); compare(last(), 'set {"name":"Test 2","password":null}'); answer({ name: "Test 2", on: false, people: 0 }); verify(says("for the next time")); verify(!save.enabled)
            secret.text = "short-1"; verify(!save.enabled, "7 are too few"); secret.text = "made-up-2"; press("Save"); answer({ name: "Test 2", on: false, people: 0 }); compare(last(), 'set {"name":"Test 2","password":"made-up-2"}')
            answer({ error: "The phone does not allow this change." }); verify(says("does not allow")); compare(secret.text, "made-up-2", "what was typed stays"); verify(save.enabled)
        }
        function test_3_on() {
            fresh({ name: "Test 1", on: true, people: 0 }); ssid.text = "Test 3"; press("Save"); answer({ name: "Test 1", on: true, people: 2 }); verify(page.inner && says("2 devices use")); shot("hotspot-cut-off")
            compare(last(), "get", "nothing is saved before the yes"); press("Not now"); verify(!page.inner); compare(ssid.text, "Test 3")
            press("Save"); answer({ name: "Test 1", on: true, people: null }); verify(says("Whoever uses it now")); compare(page.back(), true); verify(!page.inner)
            press("Save"); answer({ name: "Test 1", on: true, people: 1 }); verify(says("One device")); press("Save and start again"); compare(last(), 'set {"name":"Test 3","password":null}'); answer({ name: "Test 3", on: true, people: 0 }); verify(says("on with the new name"))
        }
        function test_4_none_yet() {
            fresh({ name: "", on: false, people: 0 }); verify(says("There is none yet")); ssid.text = "Test 4"; verify(!save.enabled, "a password too"); secret.text = "made-up-4"; verify(save.enabled); press("Show"); compare(secret.echoMode, TextInput.Normal); compare(secret.text, "made-up-4")
        }
        function test_5_refresh_keeps_typed() {
            fresh({ name: "Test 1", on: false, people: 0 })
            ssid.text = "Draft"
            page.wasInactive = true
            page.refresh(); answer({ name: "Other", on: true, people: 3 })
            compare(page.now.on, true); compare(page.now.people, 3)
            compare(ssid.text, "Draft", "refreshing live state must not clobber unsaved edits")
        }
    }
}
