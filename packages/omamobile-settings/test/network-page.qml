// SPDX-License-Identifier: MIT
// The Network details page by touch, on made-up answers (test/network-page). SHOTS=DIR also saves a picture.
import QtQuick
import QtTest
import "../app"
Rectangle {
    id: root
    width: 412; height: 892
    color: backend.background
    readonly property string shots: ""
    property QtObject backend: QtObject {
        property color background: "#1a1b26"; property color foreground: "#c0caf5"; property color muted: "#8089b3"; property color accent: "#f7768e"; property real radius: 8
        property var themeTokens: ({})
    }
    property QtObject actions: QtObject {
        signal finished(string tool, var result, int id)
        property var calls: []
        property int n: 0
        function run(tool, args) { calls.push(tool + " " + args.join(" ")); return ++n }
        function answer(r) { finished("netinfo", r, n) }
    }
    readonly property var made: ({ sections: [
        { title: "Now", rows: [{ label: "New connections go over", value: "Wi-Fi", bad: false }] },
        { title: "DNS", rows: [{ label: "Your setting", value: "Cloudflare", bad: false },
                               { label: "Note", value: "Some names can also go to the servers of mobile data, not only to your choice.", bad: true }] },
        { title: "Wi-Fi", rows: [{ label: "IPv6", value: "2001:db8:1111:2222:3333:4444:5555:6666/64\n2001:db8::20/64", bad: false }] }] })
    NetworkPage { id: page; anchors.fill: parent; anchors.margins: 20 }
    TestCase {
        name: "network"; when: windowShown
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function says(t) { return all(page.contentItem).some(i => i.text.indexOf(t) >= 0) }
        function named(i, name) { if (i.objectName === name) return i; for (const c of i.children) { const f = named(c, name); if (f) return f } return null }
        function press(name) { wait(30); const b = named(page.contentItem, name); verify(b !== null, name); page.contentY = Math.max(0, Math.min(b.mapToItem(page.contentItem, 0, 0).y - 100, page.contentHeight - page.height)); wait(30); mouseClick(b) }
        function test_1_reads_on_opening_only() {
            compare(actions.calls, ["netinfo show"])
            verify(says("Reading"))
            actions.answer(root.made)
            verify(says("Cloudflare")); verify(says("Some names can also go")); verify(says("2001:db8::20/64"))
            wait(1200)
            compare(actions.calls.length, 1)   // no timer reads again
        }
        function test_2_copy_test_and_numbers_wait_for_a_tap() {
            press("value:IPv6")
            verify(says("IPv6 (copied)"))
            press("netTest")
            compare(actions.calls[actions.calls.length - 1], "netinfo test")
            actions.answer({ sections: [{ title: "Test", rows: [{ label: "Gateway", value: "No answer", bad: true }] }] })
            verify(says("No answer"))
            press("netIds")
            compare(actions.calls[actions.calls.length - 1], "netinfo ids")
            actions.answer({ sections: [{ title: "This phone", rows: [{ label: "IMEI", value: "000000000000000", bad: false }] }] })
            verify(says("000000000000000"))
            verify(!named(page.contentItem, "netIds").visible)
            press("netRefresh")
            compare(actions.calls[actions.calls.length - 1], "netinfo show")
        }
        function test_3_picture() {
            if (root.shots === "") return
            page.contentY = 0; wait(100)
            grabImage(root).save(root.shots + "/network.png")
        }
    }
}
