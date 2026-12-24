// SPDX-License-Identifier: MIT
// The keyboard words page by touch, on made-up answers (test/kbdwords-page [PICTURES_DIR]).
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
        function answer(r) { finished("kbdwords", r, n) }
    }
    readonly property var world: ({ short: [{ short: "gr8", text: "great" }, { short: "home", text: "12 Long Example Street, with a rather long line that takes two of them and then some more, Exampletown" }], hidden: ["weird"] })
    KeyboardWordsPage { id: page; anchors.fill: parent; anchors.margins: 20 }
    TestCase {
        name: "kbdwords"; when: windowShown
        readonly property string shots: ""   // test/kbdwords-page puts a folder here
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function item(t) { return all(page).find(i => i.text === t) || null }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function press(t) { wait(30); const i = item(t); verify(i !== null, "there is " + t); const p = i.mapToItem(root, i.width / 2, i.height / 2); verify(p.y > 0 && p.y < root.height, "on the screen"); mouseClick(root, p.x, p.y); wait(30) }
        function shot(name) { if (shots !== "") { wait(50); grabImage(root).save(shots + "/" + name + ".png") } }
        function answer(r) { actions.answer(r); wait(30) }
        function fresh(r) { page.close(); page.busy = false; page.gone = null; page.refresh(); answer(r || world); actions.calls = [] }
        function last() { return actions.calls[actions.calls.length - 1] }

        function test_1_lists() {
            fresh({ short: [], hidden: [] }); verify(says("Nothing here")); shot("empty")
            fresh(); shot("list"); verify(says("gr8") && says("great") && says("weird"))
            for (const i of all(page)) verify(i.mapToItem(root, i.width, 0).x <= root.width, i.text + " fits the width")
        }
        function test_2_add_and_change() {
            fresh(); press("Add short form"); verify(page.inner); const s = findChild(page, "shortForm"), t = findChild(page, "standsFor"); verify(s.activeFocus)
            s.text = "omw"; t.text = "On my way"; shot("form"); press("Save"); compare(last(), 'set {"old":"","short":"omw","text":"On my way"}')
            answer({ error: "There is one already." }); verify(page.inner && says("There is one already.")); compare(t.text, "On my way", "nothing typed is lost")
            press("Save"); answer(world); verify(!page.inner)
            press("gr8"); compare(s.text, "gr8"); t.text = "great!"; press("Save"); compare(last(), 'set {"old":"gr8","short":"gr8","text":"great!"}'); answer(world)
            press("gr8"); compare(page.back(), true); verify(!page.inner); compare(page.back(), false)
        }
        function test_3_delete_show_undo() {
            fresh(); press("gr8"); press("Delete"); compare(last(), 'remove {"short":"gr8"}'); answer({ short: [], hidden: ["weird"] }); press("Undo"); compare(last(), 'set {"old":"","short":"gr8","text":"great"}'); answer(world); verify(item("Undo") === null)
            press("Show again"); compare(last(), 'show {"word":"weird"}'); answer({ short: world.short, hidden: [] }); shot("undo"); press("Undo"); compare(last(), 'hide {"word":"weird"}')
            answer({ error: "It could not be saved: No space left on device" }); verify(says("No space left"))
        }
    }
}
