// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// The phone's own backup (backends/backup.sh over omamobile-backup): where to, how it stands, now, and bringing back.
Flickable {
    id: page
    property var state_: ({})           // what the tool last said about itself
    property string view: "main"        // main, back (what there is to bring back)
    property string code: ""            // a new code, on screen until its last group was typed
    property var rows: null             // the backups
    property var chosen: null
    property var found: null
    property var apps: null
    property string status: ""
    property bool bad: false
    property bool busy: false
    property string doing: ""
    property string sure: ""            // a button that wants a second tap
    property bool shared: false         // the place to set up is a network share
    property bool editing: false        // the share of the backup is being changed
    property int reqId: -1
    property int getId: -1
    property int soon: 0                // a job was started: look often for a moment
    readonly property bool working: (state_.doing || "") !== "" || soon > 0
    readonly property bool inner: view !== "main"
    contentHeight: column.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function back() { if (!inner) return false; Qt.inputMethod.hide(); view = "main"; chosen = null; found = null; say(""); return true }
    function say(text, wrong) { status = text; bad = wrong === true }
    function look() { getId = actions.run("backup", ["get"]) }
    function go(args, input) {
        if (busy) return
        Qt.inputMethod.commit(); Qt.inputMethod.hide()
        busy = true; doing = args[0]; sure = ""; say("")
        reqId = actions.run("backup", args, input || "")
    }
    function twice(name, args) { if (sure === name) go(args); else sure = name }
    function when(t) { return t ? Qt.formatDateTime(new Date(t * 1000), "ddd d MMM, hh:mm") : qsTr("never") }
    function size(n) { return n >= 1e9 ? qsTr("%1 GB").arg((n / 1e9).toFixed(1)) : n >= 1e6 ? qsTr("%1 MB").arg(Math.round(n / 1e6)) : qsTr("%1 kB").arg(Math.ceil((n || 0) / 1000)) }
    function answer(r) {
        if (r.error) { say(r.error, true); look(); return }
        if (doing === "setup" || doing === "code") code = r.code
        else if (doing === "list") rows = r.rows
        else if (doing === "find") found = r.rows
        else if (doing === "apps") apps = r
        else if (doing === "one") say(qsTr("It is back: %1").arg(r.path))
        else if (doing === "now" || doing === "bring") soon = 5
        else if (doing === "secrets") say(r.text)
        else if (doing === "off") { rows = null; apps = null }
        if (doing === "connect") placeBox.text = codeBox.text = ""
        if (doing === "setup" || doing === "connect") { newShare.clear(); shared = false }
        if (doing === "share") { oldShare.clear(); editing = false }
        if (doing === "share" || doing === "test") say(r.text)
        if (doing === "bring") back()
        look()
    }
    Component.onCompleted: look()
    Timer { interval: 2000; repeat: true; running: page.working && Qt.application.state === Qt.ApplicationActive; onTriggered: { page.soon = Math.max(0, page.soon - 1); page.look() } }
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) page.look() }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "backup") return
            if (id === page.getId) { if (!r.error) page.state_ = r }
            else if (id === page.reqId) { page.busy = false; page.reqId = -1; page.answer(r) }
        }
    }

    component Head: SettingsLabel { font.weight: Font.DemiBold; font.pixelSize: SettingsStyle.fontPx(17); wrapMode: Text.Wrap; Layout.fillWidth: true; Layout.topMargin: 10 }
    component Say: SettingsLabel { wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Note: Say { color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(13) }
    component Act: SettingsButton { Layout.fillWidth: true; enabled: !page.busy && !page.working }
    component Switched: RowLayout {
        id: row
        property string title: ""
        property string detail: ""
        property string key: ""
        property bool on: false
        property string name: ""
        Layout.fillWidth: true
        ColumnLayout {
            Layout.fillWidth: true; spacing: 2
            Say { text: row.title }
            Note { text: row.detail }
        }
        SettingsSwitch { objectName: row.name; enabled: !page.busy; checked: row.on; onToggled: page.go([row.key, checked ? "on" : "off"]); Accessible.name: row.title }
    }
    component Field: SettingsTextField { Layout.fillWidth: true; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase }
    component ShareFields: ColumnLayout {
        id: fields
        property string name: ""
        property string passwordHint: qsTr("Password (none for a guest)")
        readonly property bool complete: computer.text.trim() !== "" && share.text.trim() !== ""
        // what the tool reads: the place, and on lines of their own the name and the password, as typed
        function place() { return "//" + computer.text.trim().replace(/^(smb:)?[\/\\]+|[\/\\]+$/gi, "") + "/" + share.text.trim().replace(/^\/+|\/+$/g, "") + "/" + folder.text.trim().replace(/^\/+/, "") }
        function input() { Qt.inputMethod.commit(); return place() + "\n" + user.text.trim() + "\n" + password.text + "\n" }
        function fill(s) { computer.text = s.computer.indexOf(":") >= 0 ? "[" + s.computer + "]" : s.computer; if (s.port) computer.text += ":" + s.port; share.text = s.share; folder.text = s.folder; user.text = s.user; password.text = "" }
        function clear() { computer.text = share.text = folder.text = user.text = password.text = "" }
        spacing: 10
        Field { id: computer; objectName: fields.name + "Computer"; placeholderText: qsTr("Computer: its name or address") }
        Field { id: share; objectName: fields.name + "Share"; placeholderText: qsTr("Share") }
        Field { id: folder; objectName: fields.name + "Folder"; placeholderText: qsTr("Folder, one for each phone") }
        Field { id: user; objectName: fields.name + "User"; placeholderText: qsTr("Name (none for a guest)") }
        Field { id: password; objectName: fields.name + "Password"; placeholderText: fields.passwordHint; echoMode: TextInput.Password; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData | Qt.ImhHiddenText }
    }
    component Line: SettingsItemDelegate {
        id: line
        property string title: ""
        property string detail: ""
        Layout.fillWidth: true
        implicitHeight: Math.max(56, words.implicitHeight + 16)
        contentItem: ColumnLayout {
            id: words
            spacing: 2
            Say { text: line.title; wrapMode: Text.WrapAtWordBoundaryOrAnywhere }
            Note { text: line.detail; visible: text !== "" }
        }
    }

    ColumnLayout {
        id: column
        width: page.width
        spacing: 10
        readonly property bool chosenPlace: page.shared ? newShare.complete : placeBox.text.trim() !== ""
        function placeInput() { return page.shared ? newShare.input() : placeBox.text.trim() + "\n" }
        Say { objectName: "backupSays"; visible: page.status !== ""; text: page.status; color: page.bad ? SettingsStyle.error : SettingsStyle.foreground }
        SettingsBusy { visible: page.busy; running: visible; Layout.alignment: Qt.AlignHCenter }
        Say { visible: page.state_.available === false; text: qsTr("The package omamobile-backup isn't installed.") }

        // ---- a new code, once
        ColumnLayout {
            visible: page.code !== ""
            spacing: 10
            Head { text: qsTr("Your backup code") }
            SettingsLabel {
                objectName: "backupCode"
                text: page.code.replace(/^(.{11})-(.{11})-/, "$1\n$2\n")
                font.pixelSize: SettingsStyle.fontPx(26); horizontalAlignment: Text.AlignHCenter; Layout.fillWidth: true
            }
            Say { text: qsTr("Write it down and keep it away from the phone. It opens the backup on a new phone. Without it and without this phone nobody can read the backup, and nobody can help.") }
            Note { text: qsTr("It is not the recovery code of the phone's storage. You see it only now; you can make a new one here at any time.") }
            SettingsTextField {
                id: lastGroup
                objectName: "backupLast"
                Layout.fillWidth: true
                placeholderText: qsTr("Type its last group to go on")
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhUppercaseOnly
            }
            Act {
                objectName: "backupWritten"
                highlighted: true
                text: qsTr("I have written it down")
                enabled: !page.busy && (lastGroup.text + lastGroup.preeditText).trim().toUpperCase() === page.code.slice(-5)
                onClicked: { lastGroup.text = ""; page.code = ""; page.go(["confirm"]) }
            }
        }

        // ---- not set up
        ColumnLayout {
            visible: page.state_.on === false && page.code === ""
            spacing: 10
            Say { text: qsTr("Once a day, while it charges, the phone saves your settings and files in a place you choose. They are encrypted before they leave it.") }
            Head { text: qsTr("Where to?") }
            Note { text: qsTr("A USB stick, a folder, a network share, or a cloud you have signed in to with rclone.") }
            Repeater {
                model: page.state_.places || []
                delegate: Line { required property string modelData; title: modelData; onClicked: { page.shared = false; placeBox.text = modelData } }
            }
            Line { objectName: "backupShare"; title: qsTr("Network share (Samba)"); detail: page.shared ? qsTr("Tap again for a folder or a cloud.") : qsTr("A folder that a computer or a network disk shares"); onClicked: page.shared = !page.shared }
            Field { id: placeBox; objectName: "backupPlace"; visible: !page.shared; placeholderText: qsTr("/folder or cloud:folder") }
            ShareFields { id: newShare; name: "share"; visible: page.shared }
            Act { objectName: "backupSetup"; highlighted: true; enabled: !page.busy && column.chosenPlace && codeBox.text === ""; text: qsTr("Start a new backup there"); onClicked: page.go(["setup"], column.placeInput()) }
            Head { text: qsTr("Coming from another phone?") }
            Note { text: qsTr("Choose the place above and type the backup code of that phone.") }
            SettingsTextField { id: codeBox; objectName: "backupOldCode"; Layout.fillWidth: true; placeholderText: qsTr("Backup code, 6 groups of 5"); inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhUppercaseOnly }
            Act { objectName: "backupConnect"; enabled: !page.busy && column.chosenPlace && codeBox.text.trim() !== ""; text: qsTr("Open that backup"); onClicked: page.go(["connect"], column.placeInput() + codeBox.text.trim() + "\n") }
        }

        // ---- how it stands
        ColumnLayout {
            visible: page.state_.on === true && page.code === "" && page.view === "main"
            spacing: 10
            Say { objectName: "backupWarning"; visible: text !== ""; text: page.state_.warning || ""; color: SettingsStyle.error }
            Head { text: page.state_.last_ok ? qsTr("Last backup: %1").arg(page.when(page.state_.last_ok)) : qsTr("No backup yet") }
            Note { visible: !!page.state_.last_ok; text: qsTr("%1 files, %2").arg(page.state_.files || 0).arg(page.size(page.state_.size)) + (page.state_.unread ? qsTr("; %1 could not be read").arg(page.state_.unread) : "") }
            Say { objectName: "backupDoing"; visible: page.working; text: page.state_.doing === "restore" ? qsTr("Fetching, %1 %").arg(page.state_.percent || 0) : page.state_.doing === "backup" ? qsTr("Backing up, %1 %").arg(page.state_.percent || 0) : qsTr("Starting...") }
            Note { visible: !page.working && !page.state_.warning && text !== ""; text: page.state_.problem || "" }
            Note { text: qsTr("To: %1").arg(page.state_.place || "") + (page.state_.here ? qsTr(" (on this phone: no help when it is lost)") : ""); wrapMode: Text.WrapAtWordBoundaryOrAnywhere }

            // ---- the share it goes to
            ColumnLayout {
                visible: !!page.state_.share
                spacing: 6
                Head { text: qsTr("Network share (Samba)") }
                Note { objectName: "shareSaved"; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    text: !page.state_.share ? "" : qsTr("Computer: %1\nShare: %2\nFolder: %3\nName: %4").arg(page.state_.share.computer + (page.state_.share.port ? ":" + page.state_.share.port : "")).arg(page.state_.share.share).arg(page.state_.share.folder).arg(page.state_.share.user || qsTr("guest")) }
                Act { objectName: "shareTest"; text: qsTr("Check connection"); onClicked: page.go(["test"]) }
                Act { objectName: "shareChange"; flat: true; text: page.editing ? qsTr("Don't change it") : qsTr("Change it"); onClicked: { page.editing = !page.editing; if (page.editing) oldShare.fill(page.state_.share) } }
                ShareFields { id: oldShare; name: "edit"; visible: page.editing; passwordHint: qsTr("Password (empty: as saved)") }
                Act { objectName: "shareSave"; visible: page.editing; highlighted: true; enabled: !page.busy && !page.working && oldShare.complete; text: qsTr("Check and save"); onClicked: page.go(["share"], oldShare.input()) }
                Note { text: qsTr("Switching the backup off, below, also removes this share and its password from the phone.") }
            }

            // ---- when and what
            ColumnLayout {
                spacing: 10
                Head { text: qsTr("Backup settings") }
                Switched {
                    name: "backupMobile"; key: "mobile"; on: page.state_.mobile_data === true
                    title: qsTr("Back up on mobile data")
                    detail: qsTr("Also on Wi-Fi that counts its data. It can use a lot of it, the first time above all.")
                }
                Switched {
                    name: "backupBattery"; key: "battery"; on: page.state_.on_battery === true
                    title: qsTr("Back up without the charger")
                    detail: qsTr("The daily backup also runs on battery, from 30 % up, and uses some of it. The phone isn't woken for it.")
                }
                Switched {
                    name: "backupSecrets"; key: "secrets"; on: page.state_.secrets === true
                    title: qsTr("Sign-ins and keys")
                    detail: qsTr("Off: you sign in again on a new phone. On: whoever opens the backup is signed in as you.")
                }
            }

            ColumnLayout {
                visible: page.state_.pending === true
                spacing: 10
                Say { text: qsTr("Your files are fetched. Restart the phone and they take their places.") }
                Act { objectName: "backupRestart"; highlighted: true; text: qsTr("Restart now"); onClicked: page.go(["restart"]) }
                Act { objectName: "backupCancel"; flat: true; text: qsTr("Don't bring them back"); onClicked: page.go(["cancel"]) }
            }
            ColumnLayout {
                visible: page.state_.waiting === true && page.state_.pending !== true
                spacing: 10
                Say { text: qsTr("The backup is open. What should come to this phone?") }
                Act { objectName: "backupAll"; highlighted: true; text: qsTr("Everything"); onClicked: page.go(["bring", "all", "latest"]) }
                Act { objectName: "backupSettings"; text: qsTr("Only the settings"); onClicked: page.go(["bring", "settings", "latest"]) }
                Act { flat: true; text: qsTr("Nothing, go on from here"); onClicked: page.go(["now"]) }
            }
            ColumnLayout {
                visible: page.state_.waiting !== true && page.state_.pending !== true
                spacing: 10
                Act { objectName: "backupNow"; highlighted: true; text: qsTr("Back up now"); onClicked: page.go(["now"]) }
                Act { objectName: "backupBack"; text: qsTr("Bring something back"); onClicked: { page.view = "back"; page.contentY = 0; page.go(["list"]) } }
                Act { objectName: "backupApps"; visible: !!page.state_.restored && page.apps === null; text: qsTr("Which apps are missing?"); onClicked: page.go(["apps"]) }
                Say { visible: page.apps !== null; text: page.apps === null ? "" : page.apps.packages.length + page.apps.flatpaks.length ? qsTr("Missing: %1").arg(page.apps.packages.concat(page.apps.flatpaks).join(", ")) : qsTr("No app is missing.") }
                Note { visible: page.apps !== null && page.apps.unknown.length > 0; text: page.apps === null ? "" : qsTr("Installed by hand before, not offered here: %1").arg(page.apps.unknown.join(", ")) }
                Act { visible: page.apps !== null && page.apps.packages.length + page.apps.flatpaks.length > 0; text: qsTr("Install them"); onClicked: page.go(["install"]) }
                Say { visible: page.state_.unconfirmed === true; text: qsTr("You haven't said that you wrote the backup code down. Without it the backup is no help on another phone."); color: SettingsStyle.warning }
                Act { objectName: "backupNewCode"; flat: page.state_.unconfirmed !== true; text: page.sure === "code" ? qsTr("The old code stops. Make a new one?") : qsTr("New backup code"); onClicked: page.twice("code", ["code"]) }
                Act { objectName: "backupOff"; flat: true; text: page.sure === "off" ? qsTr("Only the code opens the old backups then. Switch off?") : qsTr("Switch the backup off"); onClicked: page.twice("off", ["off"]) }
            }
        }

        // ---- bring back
        ColumnLayout {
            visible: page.view === "back" && page.code === ""
            spacing: 10
            Head { text: qsTr("One file") }
            SettingsTextField { id: nameBox; objectName: "backupName"; Layout.fillWidth: true; placeholderText: qsTr("A part of its name"); inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase; onAccepted: findIt.clicked() }
            Act { id: findIt; objectName: "backupFind"; enabled: !page.busy && nameBox.text.trim() !== ""; text: qsTr("Find"); onClicked: page.go(["find"], nameBox.text.trim() + "\n") }
            Note { visible: page.found !== null; text: page.found === null ? "" : page.found.length ? qsTr("Tap one: it comes back, beside the one that is there.") : qsTr("Nothing found.") }
            Repeater {
                model: page.found || []
                delegate: Line {
                    required property var modelData
                    objectName: "file:" + modelData.path
                    enabled: !page.busy
                    title: modelData.path; detail: modelData.folder ? qsTr("folder, %1").arg(page.when(modelData.time)) : page.when(modelData.time) + ", " + page.size(modelData.size)
                    onClicked: page.go(["one", modelData.id], modelData.path + "\n")
                }
            }
            Head { text: qsTr("Everything from a day") }
            Repeater {
                model: page.rows || []
                delegate: ColumnLayout {
                    id: day
                    required property var modelData
                    readonly property bool open: page.chosen === modelData.id
                    Layout.fillWidth: true
                    spacing: 6
                    Line { objectName: "backup:" + day.modelData.id; title: page.when(day.modelData.time); detail: qsTr("%1 files, %2").arg(day.modelData.files).arg(page.size(day.modelData.size)); onClicked: page.chosen = day.open ? null : day.modelData.id }
                    Note { visible: day.open; text: qsTr("It is fetched now and takes its place at the next start. What is there is kept aside; files that are only on the phone stay.") }
                    Act { visible: day.open; text: qsTr("Only the settings"); onClicked: page.go(["bring", "settings", day.modelData.id]) }
                    Act { visible: day.open; text: qsTr("Everything"); onClicked: page.go(["bring", "all", day.modelData.id]) }
                }
            }
        }
    }
}
