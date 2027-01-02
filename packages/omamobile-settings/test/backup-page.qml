// SPDX-License-Identifier: MIT
// The Backup page by touch, on made-up answers (test/backup-page), at the OnePlus 7's size.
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
        function answer(verb, r) { finished("backup", r, last(verb).id) }
    }
    Component { id: made; BackupPage { anchors.fill: parent; anchors.margins: 20 } }
    readonly property var on: ({ available: true, on: true, place: "/run/media/owner/STICK/phone-backup", secrets: false, waiting: false, unconfirmed: false,
        pending: false, warning: "", here: false, last_ok: 1798750800, size: 2104000000, files: 18240, sent: 1, unread: 0, percent: 0, restored: 0, problem: "", doing: "" })
    TestCase {
        name: "backup"; when: windowShown
        property var page: null
        function find(i, name) { if (i.objectName === name) return i; for (const c of i.children) { const f = find(c, name); if (f) return f } return null }
        function all(i, out) { out = out || []; if (!i.visible) return out; if (typeof i.text === "string" && i.text !== "") out.push(i); for (const c of i.children) all(c, out); return out }
        function says(t) { return all(page).some(i => i.text.indexOf(t) >= 0) }
        function press(name) {
            wait(30); const b = find(page, name); verify(b !== null && b.visible, "there is " + name)
            let p = b.mapToItem(root, b.width / 2, b.height / 2)
            if (p.y > root.height - 30) { page.contentY += p.y - root.height / 2; wait(20); p = b.mapToItem(root, b.width / 2, b.height / 2) }
            mouseClick(root, p.x, p.y); wait(30)
        }
        function shot(name) { if (root.shots === "") return; wait(150); grabImage(root).save(root.shots + "/" + name + ".png") }
        function type(name, text) { const f = find(page, name); mouseClick(f); for (const c of text) keyClick(c); wait(20) }
        function with_(more) { actions.answer("get", Object.assign({}, root.on, more)); wait(50) }
        function init() { actions.calls = []; page = made.createObject(root); wait(50) }
        function cleanup() { page.destroy(); wait(50) }
        function test_1_new() {
            actions.answer("get", { available: true, on: false, places: ["/run/media/owner/STICK", "mycloud:"], user: "owner" })
            wait(50)
            verify(!find(page, "backupSetup").enabled)
            shot("1-where-to")
            type("backupPlace", "mycloud:phone")
            press("backupSetup")
            compare(actions.last("setup").input, "mycloud:phone\n")
            actions.answer("setup", { text: "", code: "ABCDE-FGHJK-MNPQR-STVWX-YZ012-34567" })
            actions.answer("get", Object.assign({}, root.on, { last_ok: 0, unconfirmed: true }))
            wait(50)   // laid out: a tap before that hits nothing
            verify(says("ABCDE-FGHJK\nMNPQR-STVWX\nYZ012-34567"))
            verify(!find(page, "backupWritten").enabled)
            shot("2-code")
            type("backupLast", "3456")
            compare(find(page, "backupLast").text, "3456"); verify(!find(page, "backupWritten").enabled)
            keyClick("7"); wait(20)   // no second tap on the field: two quick ones select the word
            press("backupWritten")
            verify(actions.last("confirm") !== null); verify(!says("ABCDE"))
        }
        function test_2_stands() {
            with_({})
            verify(says("18240 files, 2.1 GB"))
            shot("3-stands")
            press("backupNow"); actions.answer("now", { started: true })
            with_({ doing: "backup", percent: 42 })
            verify(says("Backing up, 42 %")); verify(!find(page, "backupNow").enabled)
            shot("4-running")
            with_({ warning: "No backup for 4 days. The place is full." })
            page.soon = 0
            verify(says("No backup for 4 days")); shot("5-warning")
            press("backupSecrets"); compare(actions.last("secrets on").verb, "secrets on")
            actions.answer("secrets on", { text: "From the next backup on." }); with_({ secrets: true })
            press("backupOff"); verify(actions.last("off") === null, "one tap switches nothing off")
            press("backupOff"); verify(actions.last("off") !== null)
        }
        function test_3_bring_back() {
            with_({})
            press("backupBack")
            actions.answer("list", { rows: [{ id: "aaaaaaaa", time: 1798750800, size: 2104000000, files: 18240 }, { id: "bbbbbbbb", time: 1798664400, size: 2100000000, files: 18200 }] })
            type("backupName", "invoice"); press("backupFind")
            compare(actions.last("find").input, "invoice\n")
            actions.answer("find", { rows: [{ path: "Documents/Invoice 12.pdf", id: "aaaaaaaa", time: 1798750800, size: 230000, folder: false }] })
            wait(50); shot("6-found")
            press("file:Documents/Invoice 12.pdf")
            compare(actions.last("one aaaaaaaa").input, "Documents/Invoice 12.pdf\n")
            actions.answer("one aaaaaaaa", { path: "/home/owner/Documents/Invoice 12.pdf" })
            verify(says("It is back"))
            press("backup:bbbbbbbb"); shot("7-a-day")
            verify(page.back()); verify(!page.back(), "Back leaves the page from its first view")
            with_({ pending: true }); shot("8-fetched")
            press("backupRestart"); verify(actions.last("restart") !== null)
        }
        function test_5_share_new() {
            actions.answer("get", { available: true, on: false, places: ["/run/media/owner/STICK"], user: "owner" })
            wait(30)
            press("backupShare")
            verify(!find(page, "backupPlace").visible); verify(!find(page, "backupSetup").enabled)
            type("shareComputer", "nas.local"); type("shareShare", "backups"); type("shareFolder", "phone-one")
            type("shareUser", "sam"); type("sharePassword", " two  spaces ")
            compare(find(page, "sharePassword").echoMode, TextInput.Password)
            verify(find(page, "sharePassword").displayText.indexOf("spaces") < 0, "the password is not shown")
            shot("10-share-new")
            press("backupSetup")
            compare(actions.last("setup").input, "//nas.local/backups/phone-one\nsam\n two  spaces \n")
            actions.answer("setup", { error: "The computer doesn't accept this name and password." })
            verify(says("doesn't accept")); compare(find(page, "sharePassword").text, " two  spaces ")
            shot("11-share-refused")
            find(page, "shareComputer").text = "smb://nas.local/"
            type("backupOldCode", "ABCDE")
            press("backupConnect")
            compare(actions.last("connect").input, "//nas.local/backups/phone-one\nsam\n two  spaces \nABCDE\n")
        }
        function test_6_share_saved() {
            const share = { computer: "nas.local", port: "", share: "backups", folder: "phone-one/phone-backup", user: "" }
            with_({ share: share, place: "//nas.local/backups/phone-one/phone-backup" })
            verify(says("Computer: nas.local\nShare: backups\nFolder: phone-one/phone-backup\nName: guest"))
            press("shareTest"); actions.answer("test", { text: "The place answers, and the backup is there." })
            verify(says("The place answers"))
            shot("12-share-saved")
            press("shareChange")
            compare(find(page, "editComputer").text, "nas.local")
            find(page, "editComputer").text = "other.local"
            shot("13-share-change")
            press("shareSave")
            compare(actions.last("share").input, "//other.local/backups/phone-one/phone-backup\n\n\n")
            actions.answer("share", { text: "Saved." })
            verify(!find(page, "editComputer").visible)
        }
        function test_7_switches() {
            with_({})
            press("backupMobile"); compare(actions.last("mobile on").verb, "mobile on")
            actions.answer("mobile on", { text: "Saved." }); with_({ mobile_data: true })
            press("backupBattery"); compare(actions.last("battery on").verb, "battery on")
            actions.answer("battery on", { text: "Saved." }); with_({ mobile_data: true, on_battery: true })
            page.contentY = 0; find(page, "backupMobile"); page.contentY = find(page, "backupMobile").mapToItem(page.contentItem, 0, 0).y - 120
            shot("14-settings")
        }
        function test_4_new_phone() {
            actions.answer("get", { available: true, on: false, places: [], user: "owner" })
            wait(30)
            type("backupPlace", "mycloud:"); type("backupOldCode", "ABCDE-FG")
            press("backupConnect")
            compare(actions.last("connect").input, "mycloud:\nABCDE-FG\n")
            actions.answer("connect", { error: "The code has 30 letters and digits; these are 7." })
            verify(says("these are 7"))
            press("backupConnect"); actions.answer("connect", { text: "" })
            with_({ waiting: true, last_ok: 0 }); shot("9-new-phone")
            press("backupAll"); verify(actions.last("bring all latest") !== null)
        }
    }
}
