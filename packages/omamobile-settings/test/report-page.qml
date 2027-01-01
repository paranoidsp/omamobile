// SPDX-License-Identifier: MIT
// The Report a problem page by touch, on made-up answers (test/report-page). SHOTS=DIR also saves pictures, at the
// OnePlus 7's size: 480x996 units under the bar, and 480x640 with the keyboard up.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 996
    color: backend.background
    readonly property string shots: ""
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property color accent: "#f7768e"; property real radius: 8
        property var themeTokens: ({})
        function showKeyboard() {}
    }
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        function run(tool, args, input) { calls.push({ verb: args.join(" "), input: input || "", id: ++n }); return n }
        function last(verb) { for (let i = calls.length - 1; i >= 0; --i) if (calls[i].verb === verb) return calls[i]; return null }
        function answer(verb, r) { finished("report", r, last(verb).id) }
    }
    Component { id: made; ReportPage { anchors.fill: parent; anchors.margins: 20 } }
    readonly property string sample: {
        let t = "What went wrong:\nCalls drop at home since the update. My number is [removed].\n\nomamobile report\n\nModel     OnePlus 7\nShell     0.2.189-1.56\nSettings  0.2.0-89\nFailed services: 1\n  omamobile-phone.service (user)\n\n== omamobile-phone.service (user)\n"
        for (let i = 0; i < 30; ++i) t += "2027-01-01T04:49:" + (10 + i) + "+0530 phone[9]: registration lost, trying again on [removed]\n"
        return t
    }
    TestCase {
        name: "report"; when: windowShown
        property var page: null
        function find(i, name) { if (i.objectName === name) return i; for (const c of i.children) { const f = find(c, name); if (f) return f } return null }
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function press(name) {
            wait(30); const b = find(page, name); verify(b !== null && b.visible, "there is " + name)
            const p = b.mapToItem(root, b.width / 2, b.height / 2); verify(p.y > 0 && p.y < root.height, name + " is on the screen"); mouseClick(root, p.x, p.y); wait(30)
        }
        function onScreen(name) { const b = find(page, name); const p = b.mapToItem(root, 0, 0); return b.visible && p.y >= 0 && p.y + b.height <= root.height }
        function shot(name) { if (root.shots === "") return; wait(150); grabImage(root).save(root.shots + "/" + name + ".png") }
        function type(text) { for (const c of text) keyClick(c) }
        function init() { root.height = 996; actions.calls = []; page = made.createObject(root); actions.answer("load", { words: "", report: "" }); wait(50) }
        function cleanup() { page.destroy(); wait(50) }
        function test_1_words_then_report() {
            const words = find(page, "reportWords")
            verify(!find(page, "reportMake").enabled)          // nothing written: nothing to make
            shot("1-empty")
            root.height = 640
            mouseClick(words); type("Calls drop at home. Call 555")
            verify(onScreen("reportMake"), "the button stays on screen with the keyboard up")
            shot("2-typing-keyboard-up")
            press("reportMake")
            compare(actions.last("make").input, "Calls drop at home. Call 555")
            compare(JSON.parse(actions.last("keep").input).words, "Calls drop at home. Call 555")   // kept before anything can fail
            verify(!find(page, "reportMake").enabled)
            actions.answer("make", { error: "The report couldn't be made: nothing is shown as cleaned. What you typed is still here." })
            verify(says("couldn't be made"))
            compare(words.text, "Calls drop at home. Call 555")
            verify(!page.reading)
            shot("3-failed-words-kept")
            root.height = 996
            press("reportMake")
            actions.answer("make", { words: "Calls drop at home. My number is [removed].", removed: ["+44 20 7946 0958"], report: root.sample, note: "" })
            verify(page.reading); verify(page.inner)
            verify(says("names of people in running text can remain: please read it"))
            verify(says("Taken out: +44 20 7946 0958"))
            compare(words.text, "Calls drop at home. Call 555")   // what was typed stays as typed
            for (const b of ["reportCopy", "reportSave", "reportOpen"]) verify(onScreen(b), b)
            shot("4-report")
            root.height = 640
            const box = find(page, "reportText")
            mouseClick(box)
            wait(100)
            for (const b of ["reportCopy", "reportSave", "reportOpen"]) verify(onScreen(b), b + " with the keyboard up")
            verify(box.parent.parent.parent.height >= 80)
            shot("5-report-keyboard-up")
        }
        function test_2_three_ways_and_held_back() {
            find(page, "reportWords").text = "Calls drop"
            page.go("make")
            actions.answer("make", { words: "Calls drop", removed: [], report: root.sample, note: "" })
            press("reportCopy"); compare(actions.last("copy").input, root.sample)
            verify(!find(page, "reportSave").enabled)           // one at a time
            actions.answer("copy", { done: "copy" }); verify(says("Copied."))
            press("reportSave"); actions.answer("save", { done: "save", path: "~/Documents/problem-report-2027-01-01-0915.txt" })
            verify(says("Saved as ~/Documents/problem-report-2027-01-01-0915.txt"))
            shot("6-saved")
            press("reportOpen"); actions.answer("open", { changed: true, report: "cleaned again [removed]", removed: ["192.168.47.11"] })
            compare(find(page, "reportText").text, "cleaned again [removed]")
            verify(says("nothing was passed on yet")); verify(says("192.168.47.11"))
            shot("7-held-back")
            press("reportOpen"); compare(actions.last("open").input, "cleaned again [removed]")
            actions.answer("open", { done: "open", pasted: true })
            verify(says("paste it into the page"))
            shot("8-open-long")
            press("reportOpen"); actions.answer("open", { error: "There is no network, so the page can't be opened now. Copy the report or save it instead." })
            verify(says("no network")); compare(find(page, "reportText").text, "cleaned again [removed]")
        }
        function test_3_back_keeps_what_was_typed() {
            const words = find(page, "reportWords")
            words.text = "Calls drop"; page.go("make")
            actions.answer("make", { words: "Calls drop", removed: [], report: "R", note: "The Wi-Fi names couldn't be read. Look for them yourself." })
            verify(says("couldn't be read"))
            const box = find(page, "reportText")
            mouseClick(box); keyClick("x")
            const edited = box.text
            verify(page.back()); verify(!page.reading)
            compare(words.text, "Calls drop")
            press("reportShow"); compare(box.text, edited)
            page.back()
            compare(JSON.parse(actions.last("keep").input).report, edited)
            shot("9-words-with-report")
            press("reportClear")
            compare(words.text, ""); verify(actions.last("clear") !== null); verify(!find(page, "reportShow").visible)
        }
        function test_4_kept_text_comes_back() {
            page.destroy(); actions.calls = []; page = made.createObject(root)
            actions.answer("load", { words: "half written", report: "" })
            compare(find(page, "reportWords").text, "half written")
        }
    }
}
