// SPDX-License-Identifier: MIT
// The Alarms page by touch, on made-up answers (test/alarms-page [PICTURES_DIR]).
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
        function run(tool, args) { calls.push(args.join("|")); return ++n }
        function answer(r) { finished("alarms", r, n) }
    }
    // Wednesday 2026-12-23, 22:00
    readonly property real at: new Date(2026, 11, 23, 22, 0, 0).getTime() / 1000
    function world(o) {
        return Object.assign({ stay_off: false, undo: false, alarms: [
            { id: "bad", damaged: true, next: at + 9 * 3600 },
            { id: "work", label: "Work", on: true, time: "07:00", days: [0, 1, 2, 3, 4], date: null, next: at + 9 * 3600, snooze: false, ringing: false },
            { id: "swim", label: "Swimming with a rather long name that needs two lines", on: false, time: "08:30", days: [5, 6], date: null, next: 0, snooze: false, ringing: false },
            { id: "flight", label: "Flight", on: true, time: "06:30", days: [], date: "2026-12-28", next: at + 4 * 86400 + 8.5 * 3600, snooze: false, ringing: false }] }, o || {})
    }
    AlarmsPage { id: page; anchors.fill: parent; anchors.margins: 20 }
    TestCase {
        name: "alarms"; when: windowShown
        readonly property string shots: ""   // test/alarms-page puts a folder here
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function item(t) { return all(page).find(i => i.text === t) || null }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function tap(i) { const p = i.mapToItem(root, i.width / 2, i.height / 2); verify(p.y > 0 && p.y < root.height, "on the screen"); mouseClick(root, p.x, p.y); wait(30) }
        function press(t) { wait(30); const i = item(t); verify(i !== null, "there is " + t); tap(i) }
        function flip(id) { const s = findChild(page, "switch-" + id); verify(s !== null && s.visible, "a switch for " + id); tap(s) }
        function shot(name) { if (shots !== "") { wait(50); grabImage(root).save(shots + "/" + name + ".png") } }
        // the page's clock is set after each answer, which sets it to the real time
        function answer(r) { actions.answer(r); page.now = root.at; wait(30) }
        function fresh(o) { page.close(); page.busy = false; page.changeId = -1; page.gone = ""; page.refresh(); answer(world(o)); actions.calls = [] }
        function wheel(name) { return findChild(page, name) }

        function test_1_list() {
            fresh(); shot("list")
            verify(says("07:00") && says("Work") && says("Weekdays, in 9 h 0 min"))
            verify(item("Weekends") !== null, "one that is off says no time"); verify(says("Mon 28 Dec, in 4 d 8 h"), "a day further away")
            verify(says("Damaged alarm") && says("It still rings: Tomorrow, 07:00"))
            verify(findChild(page, "switch-bad").visible === false); verify(findChild(page, "switch-work").checked && !findChild(page, "switch-swim").checked)
            for (const i of all(page)) { const x = i.mapToItem(root, i.width, 0).x; verify(x <= root.width, i.text + " fits the width") }
        }
        function test_2_on_and_off() {
            fresh(); flip("work"); compare(actions.calls, ["off|work"]); flip("swim"); compare(actions.calls.length, 1, "one change at a time")
            let w = world(); w.alarms[1].on = false; w.alarms[1].next = 0; answer(w); verify(!findChild(page, "switch-work").checked)
            flip("work"); compare(actions.calls[1], "on|work"); w = world(); w.id = "work"; answer(w); verify(says("07:00 rings in 9 h 0 min") || says("07:00 rings in"))
            flip("work"); answer({ error: "it could not be saved: No space left on device" }); verify(says("No space left")); compare(actions.calls[3], "list"); answer(world())
            verify(findChild(page, "switch-work").checked, "shows what is, not the tap"); verify(says("No space left"), "the reason stays")
        }
        function test_3_add() {
            fresh(); press("Add alarm"); verify(page.inner && says("New alarm")); shot("new")
            compare(wheel("hours").currentIndex, 7); compare(wheel("minutes").currentIndex, 0); verify(item("Delete") === null)
            verify(says("Rings once: Tomorrow")); press("Mon"); press("Fri"); press("Wed"); verify(says("Repeats: Mon, Wed, Fri")); press("Wed"); press("Fri"); press("Wed"); verify(says("Repeats: Mon, Wed")); shot("days")
            // turn the hours by a finger's drag: the page may not take it for itself
            const h = wheel("hours"), p = h.mapToItem(root, h.width / 2, h.height / 2)
            mousePress(root, p.x, p.y); for (let y = 0; y <= 88; y += 8) { mouseMove(root, p.x, p.y + y); wait(16) } mouseRelease(root, p.x, p.y + 88)
            tryVerify(() => !h.moving && h.currentIndex < 7, 3000, "dragged down, an earlier hour"); h.set(7)
            mouseClick(root, p.x, p.y - h.height / 5); wait(400); compare(h.currentIndex, 6, "a tap on the number above"); wheel("minutes").set(5)
            const f = findChild(page, "alarmName"); tap(f); verify(f.activeFocus); verify(!h.visible, "room for the keyboard"); shot("name")
            f.text = "Yoga \"early\""; press("Save"); compare(actions.calls, ["add|06:05|mon,wed|Yoga \"early\""])
            const w = world(); w.id = "yoga"; w.alarms.push({ id: "yoga", label: "Yoga", on: true, time: "06:05", days: [0, 2], date: null, next: Date.now() / 1000 + 3600, snooze: false, ringing: false }); answer(w)
            verify(!page.inner); verify(says("06:05 rings in 1 h"))
        }
        function test_4_a_failed_save_keeps_the_form() {
            fresh(); press("Add alarm"); press("Save"); compare(actions.calls, ["add|07:00|once|"]); answer({ error: "no room" }); verify(page.inner && says("no room")); compare(page.back(), true); verify(!page.inner); compare(page.back(), false)
        }
        function test_5_change() {
            fresh(); press("Work"); compare(findChild(page, "alarmName").text, "Work"); verify(says("Repeats: Weekdays")); shot("change")
            press("Save"); compare(actions.calls, [], "nothing changed, nothing done"); verify(!page.inner)
            press("Work"); wheel("minutes").set(10); press("Save"); compare(actions.calls, ["edit|work|07:10||Work"]); answer(Object.assign(world(), { id: "work" }))
            press("Flight"); verify(says("Rings once: Mon 28 Dec")); findChild(page, "alarmName").text = "Flight home"; press("Save"); compare(actions.calls[1], "edit|flight|||Flight home"); answer(world())
            press("Work"); for (const d of ["Mon", "Tue", "Wed", "Thu", "Fri"]) press(d); press("Save"); compare(actions.calls[2], "edit|work||once|Work"); answer(world())
        }
        function test_6_delete_and_undo() {
            fresh(); press("Work"); press("Delete"); compare(actions.calls, ["rm|work"]); verify(!page.inner)
            const w = world({ undo: true }); w.alarms.splice(1, 1); answer(w); verify(says("\"Work\" was deleted.")); verify(item("Work") === null); shot("undo")
            press("Undo"); compare(actions.calls[1], "undo"); answer(world()); verify(item("Work") !== null && item("Undo") === null)
            press("Damaged alarm"); verify(!page.inner, "nothing to edit"); press("Delete"); compare(actions.calls[2], "rm|bad")
            answer({ error: "busy" }); verify(says("busy") && item("Undo") === null)
        }
        function test_7_states() {
            const w = world({ stay_off: true }); w.alarms = [
                { id: "work-snz", label: "Work (snoozed)", on: true, time: "22:05", days: [], date: "2026-12-23", next: at + 300, snooze: true, ringing: false },
                { id: "own", label: "First of the month", on: true, time: null, days: null, date: null, calendar: "*-*-01 08:00", next: at + 9 * 86400, snooze: false, ringing: false },
                { id: "lost", label: "Lost", on: true, time: "05:00", days: [0], date: null, next: 0, snooze: false, ringing: false },
                { id: "now", label: "Now", on: true, time: "22:00", days: [2], date: null, next: at + 7 * 86400, snooze: false, ringing: true },
                { id: "past", label: "Past", on: false, time: "09:00", days: [], date: "2026-12-20", next: 0, snooze: false, ringing: false }]
            fresh(w); shot("states")
            verify(says("Rings again in 5 min") && says("Own schedule: *-*-01 08:00") && says("Ringing now") && says("won't ring. Turn it off and on") && item("Once") !== null)
            verify(says("Alarms stay off right now")); press("First of the month"); verify(!page.inner, "a schedule of its own is not for the form")
            fresh({ alarms: [] }); verify(says("No alarms yet")); shot("empty")
        }
        function test_8_an_old_list_is_not_drawn() {
            fresh(); page.refresh(); const old = page.reqId; flip("work"); actions.finished("alarms", world({ alarms: [] }), old); wait(30); verify(item("Work") !== null, "asked for before the change"); answer(world())
        }
    }
}
