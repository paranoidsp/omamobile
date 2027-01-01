// SPDX-License-Identifier: MIT
// The What's new page by touch, on made-up answers (test/whatsnew-page [PICTURES_DIR]).
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 412; height: 892
    color: backend.background
    property var went: []
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property real radius: 8
        property var themeTokens: ({})
        function showKeyboard() {}
        function navigate(p) { root.went.push("page " + p) }
    }
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        function run(tool, args, input) { calls.push(tool + " " + args.join("|") + (input ? " <" + input : "")); return ++n }
        function answer(r) { finished("whatsnew", r, n) }
    }
    function world(o, votes) {
        const v = votes || {}
        return Object.assign({ can_send: true, unsent: Object.keys(v).length, waiting: false, other: { note: "", state: "" }, features: [
            { id: "alarms", text: "Set and change alarms by touch.", try: "page:alarms", how: "", version: "1.2.4", vote: v.alarms || "", note: "", state: "" },
            { id: "share", text: "Share a screenshot or recording, or copy text and open QR codes from a picture.", try: "", how: "Take a screenshot, then tap Share on its notice.", version: "1.2.4", vote: v.share || "", note: "", state: "" },
            { id: "data", text: "See how much data each app used.", try: "category:Power & Battery", how: "", version: "1.2.3", vote: "", note: "", state: "" }] }, o || {})
    }
    WhatsNewPage { id: page; anchors.fill: parent; anchors.margins: 20; onCategoryRequested: name => root.went.push("category " + name); onLeaving: root.went.push("leaving") }
    TestCase {
        name: "whatsnew"; when: windowShown
        readonly property string shots: ""   // test/whatsnew-page puts a folder here
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function item(t) { return all(page.contentItem).find(i => i.text === t) || null }
        function says(t) { return all(page.contentItem).some(i => i.text.indexOf(t) >= 0) }
        function tap(i) {
            const y = i.mapToItem(page.contentItem, 0, 0).y
            page.contentY = Math.max(0, Math.min(y - 300, page.contentHeight - page.height)); wait(30)
            const p = i.mapToItem(root, i.width / 2, i.height / 2); verify(p.y > 0 && p.y < root.height, "on the screen"); mouseClick(root, p.x, p.y); wait(30)
        }
        function press(t) { wait(30); const i = item(t); verify(i !== null, "there is " + t); tap(i) }
        function named(n) { const i = findChild(page, n); verify(i !== null && i.visible, "there is " + n); return i }
        function shot(name) { if (shots !== "") { wait(50); grabImage(root).save(shots + "/" + name + ".png") } }
        function fresh(o, v) { page.notes = {}; page.preview = ""; page.status = ""; page.failed = false; page.sending = false; page.ask(["list"]); actions.answer(world(o, v)); wait(30); actions.calls = []; root.went = [] }

        function test_1_try() {
            fresh(); shot("list"); verify(says("From v1.2.3") && !says("From v1.2.4")); verify(says("Nothing to send yet"))
            press("Try it"); compare(root.went, ["leaving", "page alarms"])
            const tries = all(page.contentItem).filter(i => i.text === "Try it"); root.went = []; tap(tries[tries.length - 1]); compare(root.went, ["category Power & Battery"])
        }
        function test_2_vote_and_note() {
            fresh(); verify(!findChild(page, "note-alarms").visible)
            tap(named("bad-alarms")); compare(actions.calls, ["whatsnew rate|alarms|bad"]); actions.answer(world({}, { alarms: "bad" })); wait(30)
            verify(item("✓ Not good") !== null); verify(says("Send (1)"))
            const field = named("note-alarms"); tap(field); verify(field.activeFocus); actions.calls = []
            for (const c of "too loud") keyClick(c)
            compare(actions.calls.length, 0, "not at every key"); tryVerify(() => actions.calls.length === 1, 2000); compare(actions.calls, ["whatsnew note|alarms <too loud"])
            for (const c of " now") keyClick(c)
            const w = world({}, { alarms: "bad" }); w.features[0].note = "too loud"; actions.answer(w); wait(30)
            verify(field.activeFocus && field.text === "too loud now", "an answer doesn't change what is being typed: " + field.text); shot("note")
            tap(named("good-share")); compare(actions.calls.slice(1), ["whatsnew note|alarms <too loud now", "whatsnew rate|share|good"], "typed text is saved first, once")
            fresh({}, { alarms: "bad" }); tap(named("bad-alarms")); compare(actions.calls, ["whatsnew rate|alarms|none"], "again takes it back")
        }
        function test_3_send_shows_the_text_first() {
            fresh({}, { alarms: "bad", share: "good" }); press("Send (2)"); compare(actions.calls, ["whatsnew preview"])
            actions.answer({ preview: "What's new in v1.2.4: 1 good\n\n- <b>Alarms</b>" }); wait(30); shot("preview")
            verify(says("<b>Alarms</b>"), "as plain text"); verify(page.inner && item("Good") === null)
            press("Not yet"); verify(!page.inner); compare(actions.calls.length, 1, "nothing sent")
            press("Send (2)"); actions.answer({ preview: "x" }); wait(30); press("Send it"); compare(actions.calls[2], "whatsnew send"); press("Send it"); compare(actions.calls.length, 3, "once")
            actions.answer(Object.assign(world(), { sent: true })); wait(30); verify(says("Sent. Thank you.") && !page.inner)
        }
        function test_4_waits_and_fails() {
            fresh({}, { alarms: "good" }); press("Send (1)"); actions.answer({ preview: "x" }); wait(30); press("Send it")
            actions.answer(Object.assign(world({ waiting: true }, { alarms: "good" }), { sent: false })); wait(30); verify(says("waits here")); verify(says("Try to send again")); shot("waiting")
            press("Try to send again"); actions.answer({ preview: "x" }); wait(30); press("Send it"); actions.answer({ error: "the place is public" }); wait(30)
            verify(says("the place is public") && !page.inner && item("✓ Good") !== null)
        }
        function test_5_no_place_to_send() { fresh({ can_send: false }, { alarms: "good" }); verify(!says("Send (")); verify(says("stay on the phone.")) }
        function test_7_release_notes() {
            const notes = [
                { id: "a", title: "Keyboard", lead: "", text: "Choose the time.", try: "", how: "", version: "1.6.3", vote: "", note: "", state: "" },
                { id: "b", title: "", lead: "Settings", text: "has <a> page.", try: "", how: "", version: "1.6.3", vote: "", note: "", state: "" },
                { id: "c", title: "", lead: "", text: "Old point.", try: "", how: "", version: "1.6.2", vote: "good", note: "", state: "" }]
            fresh({ release: "1.6.3", features: notes, after: ["update, then restart."], releases: "https://example.org/releases" })
            verify(says("New in v1.6.3.")); verify(item("Keyboard") !== null && item("Choose the time.") !== null)
            compare(named("text-b").text, "<b>Settings</b> has &lt;a&gt; page."); verify(says("From v1.6.2") && !says("From v1.6.3"))
            verify(item("What you do") !== null && item("update, then restart.") !== null); shot("release")
            let opened = ""; page.openLink = url => opened = url; tap(named("releases")); compare(opened, "https://example.org/releases")
            fresh({ release: "1.6.5", no_list: true, features: [], releases: "https://example.org/releases" }); shot("no-list")
            verify(says("This release, v1.6.5, has no list of what is new.")); verify(!says("Nothing to try") && !says("Try a few") && !findChild(page, "text-b"))
        }
        function test_6_fits() { fresh({}, { alarms: "bad", share: "good" }); for (const i of all(page.contentItem)) { const x = i.mapToItem(root, 0, 0).x; verify(x >= 0 && x + i.width <= root.width + 1, "inside the screen: " + i.text) } }
    }
}
