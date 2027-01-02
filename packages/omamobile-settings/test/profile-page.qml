// SPDX-License-Identifier: MIT
// A profile's page by touch, on made-up answers (test/profile-page), at the OnePlus 7's size.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 480; height: 996
    color: "#1a1b26"
    readonly property string shots: ""
    property QtObject store: QtObject {
        property string profile: "lab"
        property string switchingTo: ""
        property string message: ""
        property bool messageIsError: false
        property int revision: 1
        property var categories: [{ name: "Lock & Security" }, { name: "Power & Battery" }]
        property var switched: []
        function setting(id) { return id === "gone.setting" ? ({}) : ({ id: id, title: "" }) }
        function display(v, id) { return v === undefined || v === null ? "—" : v === true ? "On" : v === false ? "Off" : String(v) }
        function switchProfile(name) { switched.push(name); switchingTo = name }
    }
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        function run(tool, args, input) { calls.push({ tool: tool, verb: args.join(" "), id: ++n }); return n }
        function answer(r) { finished("profile", r, calls[calls.length - 1].id) }
    }
    readonly property var carry: ({ profile: "carry", active: false,
        changes: [{ id: "lock.lock_on_start", title: "Lock when the phone starts", old: false, "new": true }],
        settings: [{ id: "power.stay_awake", title: "Stay awake", category: "Power & Battery", pinned: false, value: false, phone: true },
                   { id: "lock.lock_on_start", title: "Lock when the phone starts", category: "Lock & Security", pinned: true, value: true },
                   { id: "gone.setting", title: "gone.setting", category: "Other", pinned: false, value: "x" }],
        does: { title: "Out and about", summary: "Locked at start.", notes: ["Test unlock after a switch to it: off"], hide: ["/etc/omamobile/dev-unlock"], asks_password: false, system: [{ path: "/etc/omamobile/dev-unlock", on: false }, { path: "/etc/ssh/sshd_config.d/50-x.conf", on: true }],
                files: [".config/omamobile/home.json"], credentials_unwanted: [".ssh/id_*"] }, does_why: "" })
    Component { id: made; ProfilePage { anchors.fill: parent; anchors.margins: 20; name: "carry" } }
    SignalSpy { id: opened; signalName: "openSetting" }
    TestCase {
        name: "profile"; when: windowShown
        property var page: null
        function find(i, name) { if (i.objectName === name) return i; for (const c of i.children) { const f = find(c, name); if (f) return f } return null }
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i.text); for (const c of i.children) all(c, out); return out }
        function says(t) { return all(page).some(i => i.indexOf(t) >= 0) }
        function at(t) { return all(page).findIndex(i => i.indexOf(t) >= 0) }
        function tap(i) {
            const flick = find(page, "profileScroll")
            let p = i.mapToItem(flick, i.width / 2, i.height / 2)
            if (p.y > flick.height - 10 && i.objectName !== "switchTo") { flick.contentY += p.y - flick.height / 2; wait(30) }
            p = i.mapToItem(root, i.width / 2, i.height / 2)
            mouseClick(root, p.x, p.y); wait(30)
        }
        function shot(name) { if (root.shots === "") return; wait(150); grabImage(root).save(root.shots + "/" + name + ".png") }
        function init() { actions.calls = []; store.profile = "lab"; store.switched = []; store.switchingTo = ""; page = made.createObject(root); opened.target = page; opened.clear(); wait(50) }
        function cleanup() { page.destroy(); wait(50) }
        function test_1_another_profile() {
            compare(actions.calls[0].verb, "show carry")
            actions.answer(root.carry); wait(80)
            shot("1-carry")
            verify(at("What would change now") >= 0 && at("What would change now") < at("In this profile"))
            verify(says("Off  →  On"))
            verify(at("Lock & Security") < at("Power & Battery"), "Settings' order of categories")
            verify(find(find(page, "holds:lock.lock_on_start"), "pin:lock.lock_on_start").visible); verify(!find(page, "pin:power.stay_awake").visible)
            verify(says("This phone has its own, which wins: On"))
            verify(says("Out and about") && says("Locked at start.") && !says("dev-unlock"), "the profile brings its title and words")
            verify(says("Test unlock after a switch to it: off") && says("Sets its own rules for signing in over SSH") && says("Start page") && says("asks for no password"))
            tap(find(page, "holds:lock.lock_on_start"))
            compare(opened.count, 1); compare(opened.signalArguments[0][0], "lock.lock_on_start")
            verify(!find(page, "holds:gone.setting").enabled, "a setting this phone doesn't have has no page")
            tap(find(page, "change:lock.lock_on_start"))
            compare(opened.count, 2)
            compare(store.switched.length, 0, "looking switches nothing")
            tap(find(page, "switchTo"))
            compare(store.switched, ["carry"])
            verify(!find(page, "switchTo").enabled)
            store.switchingTo = ""; store.profile = "carry"; wait(50)
            compare(actions.calls.length, 2, "read again after the switch")
            actions.answer(Object.assign({}, root.carry, { active: true, changes: [] })); wait(50)
            verify(!find(page, "switchTo").visible && !says("What would change") && says("Active now."))
            verify(!says("Switching to it asks"), "the active one is not spoken of as a switch")
        }
        function test_2_active_and_old_tool() {
            store.profile = "carry"; wait(30)
            actions.answer({ profile: "carry", settings: [], changes: [], does: null, does_why: "old" }); wait(50)
            verify(!find(page, "switchTo").visible)
            verify(says("sets nothing of its own") && says("0.4.15 or newer"))
            shot("2-old-tool")
        }
        function test_3_no_answer() {
            actions.answer({ error: "The settings could not be read." }); wait(50)
            verify(says("could not be read"))
        }
    }
}
