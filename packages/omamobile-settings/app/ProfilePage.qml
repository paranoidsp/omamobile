// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// A profile's page: what is in it, what a switch would change here, and the one button that switches. Looking changes
// nothing (backends/profile.sh only reads). A tap on a setting asks for its page.
Item {
    id: page
    property string name
    signal openSetting(string id)
    property var held: null             // the backend's answer
    property string bad: ""
    property int reqId: -1
    readonly property string scope: ""
    readonly property bool active: store.profile === name
    readonly property var does: held ? held.does : null

    function look() { reqId = actions.run("profile", ["show", name]) }
    Component.onCompleted: look()
    onActiveChanged: look()
    onVisibleChanged: if (visible && held !== null) look()     // back from a setting's page: it may have changed
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "profile" || id !== page.reqId) return
            page.bad = r.error || ""
            if (!r.error) page.held = r
        }
    }

    function title(row) { return (store.revision, store.setting(row.id).title) || row.title }
    function words(v, id) { return (store.revision, store.display(v, id)) }
    function known(id) { return (store.revision, store.setting(id).id) !== undefined }
    // the profile's settings as Settings groups them: its categories in its order, then the rest
    readonly property var groups: {
        if (!held) return []
        const order = (store.revision, store.categories.map(c => c.name)), out = []
        for (const row of held.settings) {
            let g = out.find(x => x.category === row.category)
            if (!g) { g = { category: row.category, rows: [] }; out.push(g) }
            g.rows.push(row)
        }
        const at = c => order.indexOf(c) < 0 ? order.length : order.indexOf(c)
        return out.sort((a, b) => at(a.category) - at(b.category))
    }
    // what it does besides settings, in words; a path nobody has a name for is shown as it is
    readonly property var also: {
        const d = does, out = []
        if (!d) return out
        out.push(d.test_unlock ? qsTr("Test unlock: on after a switch to it (the phone can be unlocked from a computer)")
                               : qsTr("Test unlock: off after a switch to it"))
        for (const s of d.system) {
            if (s.path === "/etc/omamobile/dev-unlock") continue
            const what = s.path.startsWith("/etc/ssh/") ? qsTr("Its own rules for signing in over SSH")
                       : s.path.startsWith("/etc/systemd/journald.conf.d/") ? qsTr("Its own rules for the system log")
                       : s.path.startsWith("/etc/systemd/logind.conf.d/") ? qsTr("Its own rules for the buttons and sleep")
                       : s.path.startsWith("/etc/sudoers.d/") ? qsTr("Its own rights for administrator commands")
                       : s.path === "/etc/omamobile/history-export.conf" ? qsTr("Where the battery history is sent")
                       : s.path
            out.push(s.on ? what : qsTr("%1: taken away").arg(what))
        }
        for (const f of d.files) {
            const what = ({ ".config/omamobile/home.json": qsTr("Start page"),
                            ".config/omamobile/quicksettings.json": qsTr("Quick settings tiles"),
                            ".config/omamobile/saver.json": qsTr("Battery saver"),
                            ".config/omamobile/bubble.json": qsTr("Voice bubble"),
                            ".config/omamobile/autobrightness.conf": qsTr("Auto-brightness curve") })[f]
                  || (f.startsWith(".config/omamobile/keyboard/") ? qsTr("Keyboard") : "~/" + f)
            const line = qsTr("Brings its own: %1").arg(what)
            if (!out.includes(line)) out.push(line)
        }
        if (d.credentials_unwanted.length)
            out.push(qsTr("Wants no saved sign-ins or push keys on the phone. A switch here leaves them and says so."))
        out.push(d.asks_password ? qsTr("Switching to it asks for your password.") : qsTr("Switching to it asks for no password."))
        return out
    }

    component Caption: SettingsLabel {
        color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(12); font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase
        Layout.fillWidth: true; Layout.topMargin: 10; wrapMode: Text.Wrap
    }
    component Note: SettingsLabel { color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Line: SettingsItemDelegate {
        id: line
        property var row
        property string value
        property string note
        property bool pinned: false
        Layout.fillWidth: true
        implicitHeight: Math.max(56, body.implicitHeight + 20)
        enabled: page.known(row.id)
        onClicked: page.openSetting(row.id)
        contentItem: ColumnLayout {
            id: body
            spacing: 4
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                SettingsLabel { text: page.title(line.row); color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                Image {
                    objectName: "pin:" + line.row.id
                    visible: line.pinned
                    source: "icons/lock.svg"; sourceSize: Qt.size(18, 18); Layout.preferredWidth: 18; Layout.preferredHeight: 18
                    Accessible.name: qsTr("pinned: the phone can't change it")
                }
            }
            SettingsLabel { text: line.value; color: SettingsStyle.accent; font.pixelSize: SettingsStyle.fontPx(15); wrapMode: Text.Wrap; Layout.fillWidth: true }
            Note { visible: text !== ""; text: line.note; font.pixelSize: SettingsStyle.fontPx(12) }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8
        Flickable {
            id: scroll
            objectName: "profileScroll"
            Layout.fillWidth: true; Layout.fillHeight: true
            contentWidth: width; contentHeight: column.implicitHeight + 16
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: column
                width: parent.width
                spacing: 8
                SettingsLabel { text: page.name; color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(30); font.weight: Font.DemiBold; wrapMode: Text.Wrap; Layout.fillWidth: true }
                Note {
                    text: [page.active ? qsTr("Active now.") : "",
                           ({ lab: qsTr("Bench phone: heartbeat every 15 min, stays awake, test unlock, debug logs"),
                              carry: qsTr("Out of the house: locked at start, sleeps, hourly heartbeat, no test unlock") })[page.name] || ""].filter(x => x).join(" ")
                    visible: text !== ""
                }
                SettingsLabel { visible: page.bad !== ""; text: page.bad; color: SettingsStyle.warning; wrapMode: Text.Wrap; Layout.fillWidth: true }
                RowLayout {
                    visible: page.held === null && page.bad === ""
                    SettingsBusy { running: parent.visible; implicitWidth: 24; implicitHeight: 24 }
                    Note { text: qsTr("Reading…") }
                }
                ColumnLayout {
                    visible: page.held !== null && !page.active
                    Layout.fillWidth: true; spacing: 8
                    Caption { text: qsTr("What would change now") }
                    Note { visible: page.held !== null && page.held.changes.length === 0; text: qsTr("No setting would change.") }
                    Repeater {
                        model: page.held && !page.active ? page.held.changes : []
                        delegate: Line {
                            required property var modelData
                            objectName: "change:" + modelData.id
                            row: modelData
                            value: page.words(modelData.old, modelData.id) + "  →  " + page.words(modelData.new, modelData.id)
                        }
                    }
                }
                Caption { visible: page.held !== null; text: qsTr("In this profile") }
                Note { visible: page.held !== null && page.held.settings.length === 0; text: qsTr("It sets nothing of its own.") }
                Repeater {
                    model: page.groups
                    delegate: ColumnLayout {
                        id: group
                        required property var modelData
                        Layout.fillWidth: true; spacing: 8
                        SettingsLabel { text: group.modelData.category; color: SettingsStyle.foreground; font.weight: Font.DemiBold; font.pixelSize: SettingsStyle.fontPx(17); Layout.fillWidth: true; Layout.topMargin: 6 }
                        Repeater {
                            model: group.modelData.rows
                            delegate: Line {
                                required property var modelData
                                objectName: "holds:" + modelData.id
                                row: modelData
                                pinned: modelData.pinned
                                value: modelData.value === null || modelData.value === undefined ? qsTr("no value of its own") : page.words(modelData.value, modelData.id)
                                note: modelData.phone === undefined ? "" : qsTr("This phone has its own, which wins: %1").arg(page.words(modelData.phone, modelData.id))
                            }
                        }
                    }
                }
                Caption { visible: page.held !== null; text: qsTr("Besides settings") }
                Repeater {
                    model: page.also
                    delegate: Note { required property var modelData; text: modelData; color: SettingsStyle.foreground }
                }
                Note {
                    objectName: "noDescribe"
                    visible: page.held !== null && page.does === null
                    text: !page.held ? "" : page.held.does_why === "old" ? qsTr("To see this, update omamobile-fleet-agent to 0.4.15 or newer.")
                        : page.held.does_why === "missing" ? qsTr("The profile tool is not installed on this phone.")
                        : qsTr("The profile tool could not say.")
                }
                Note { text: qsTr("From a terminal:  omamobile-profile switch %1").arg(page.name); font.pixelSize: SettingsStyle.fontPx(12) }
            }
        }
        SettingsLabel {
            objectName: "switchMessage"
            visible: store.message !== "" && (store.switchingTo !== "" || store.message.indexOf("profile") >= 0 || store.messageIsError)
            text: store.message; color: store.messageIsError ? SettingsStyle.warning : SettingsStyle.muted
            wrapMode: Text.Wrap; Layout.fillWidth: true
        }
        RowLayout {
            visible: !page.active
            Layout.fillWidth: true
            SettingsBusy { running: store.switchingTo === page.name; visible: running; implicitWidth: 24; implicitHeight: 24 }
            SettingsButton {
                objectName: "switchTo"
                Layout.fillWidth: true; Layout.preferredHeight: 52
                highlighted: true
                enabled: store.switchingTo === ""
                text: store.switchingTo === page.name ? qsTr("Switching…") : qsTr("Switch to %1").arg(page.name)
                onClicked: store.switchProfile(page.name)
            }
        }
    }
}
