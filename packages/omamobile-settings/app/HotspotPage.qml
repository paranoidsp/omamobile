// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// The hotspot's name and password (backends/hotspot.py). The password is asked for only when "Show" is tapped, and
// forgotten when the page or the app is left. Nothing here switches the hotspot on or off.
Item {
    id: page
    property var now: ({ name: "", on: false, people: 0 })
    property bool loaded: false
    property bool busy: false
    property bool typed: false          // the password box holds a new one, not the present one
    property bool shown: false
    property bool asking: false         // "they will be cut off": Save or not
    property string status: ""
    property bool wrong: false
    property int getId: -1
    property int secretId: -1
    property int setId: -1
    readonly property bool inner: asking
    readonly property bool made: now.name !== ""
    readonly property bool changed: loaded && (nameField.text !== now.name || typed)
    readonly property bool longEnough: made && !typed || secret.text.length >= 8

    function back() { if (!asking) return false; asking = false; return true }
    function refresh() { if (!busy) getId = actions.run("hotspot", ["get"]) }
    function hide() { shown = false; if (!typed) { quiet = true; secret.clear(); quiet = false } }
    property bool quiet: false          // the page fills the box itself
    function toggle() {
        if (shown) { hide(); return }
        if (typed || !made) shown = true
        else secretId = actions.run("hotspot", ["get", "password"])
    }
    function save() {
        Qt.inputMethod.commit()
        if (busy || !changed || !longEnough || nameField.text.trim() === "") return
        // who is connected now, not when the page was opened
        status = ""; busy = true; checking = true; getId = actions.run("hotspot", ["get"])
    }
    property bool checking: false
    function send() {
        asking = false; busy = true; status = ""; Qt.inputMethod.hide()
        setId = actions.run("hotspot", ["set"], JSON.stringify({ name: nameField.text, password: typed ? secret.text : null }))
    }
    function cutOff() {
        const n = now.people
        return n === null || n === undefined ? qsTr("The hotspot is on. Whoever uses it now will be cut off, and has to connect again with the new name and password.")
            : n === 0 ? qsTr("The hotspot is on. It starts again with the new name and password.")
            : n === 1 ? qsTr("One device uses the hotspot now. It will be cut off, and has to connect again with the new name and password.")
            : qsTr("%1 devices use the hotspot now. They will be cut off, and have to connect again with the new name and password.").arg(n)
    }
    property bool wasInactive: false
    Component.onCompleted: refresh()
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive) { page.wasInactive = true; page.hide(); return }
            if (page.wasInactive) { page.wasInactive = false; page.refresh() }
        }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "hotspot") return
            if (id === page.secretId) {
                page.secretId = -1
                if (r.error) { page.status = r.error; page.wrong = true; return }
                if (page.typed || Qt.application.state !== Qt.ApplicationActive && Qt.platform.pluginName !== "offscreen") return
                page.quiet = true; secret.text = r.password; page.quiet = false; page.shown = true
            } else if (id === page.getId) {
                page.getId = -1
                const saving = page.checking
                page.checking = false; if (saving) page.busy = false
                if (r.error) { page.status = r.error; page.wrong = true; return }
                const first = !page.loaded
                page.now = r; page.loaded = true
                if (first) nameField.text = r.name
                if (!saving) return
                if (r.on) { Qt.inputMethod.hide(); page.asking = true } else page.send()
            } else if (id === page.setId) {
                page.setId = -1; page.busy = false
                page.wrong = r.error !== undefined
                if (page.wrong) { page.status = r.error; return }     // what was typed stays
                page.now = r; nameField.text = r.name; page.typed = false; page.hide()
                page.status = r.on ? qsTr("Saved. The hotspot is on with the new name and password.") : qsTr("Saved, for the next time you switch it on.")
            }
        }
    }
    component Note: SettingsLabel { color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Head: SettingsLabel { color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap; Layout.fillWidth: true }

    ColumnLayout {
        anchors.fill: parent
        visible: !page.asking
        spacing: 12
        Head { text: qsTr("Hotspot name and password") }
        Note { text: page.made || !page.loaded ? qsTr("They stay as they are until you save new ones here.") : qsTr("There is none yet. What you save here is used when you switch the hotspot on.") }
        Note { objectName: "status"; visible: page.status !== ""; text: page.status; color: page.wrong ? SettingsStyle.error : SettingsStyle.foreground }
        Note { text: qsTr("Name") }
        SettingsTextField {
            id: nameField
            objectName: "hotspotName"
            Layout.fillWidth: true
            enabled: page.loaded && !page.busy
            maximumLength: 32
            inputMethodHints: Qt.ImhNoPredictiveText
            onAccepted: secret.forceActiveFocus()
        }
        Note { text: qsTr("Password, at least 8 characters") }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            SettingsTextField {
                id: secret
                objectName: "hotspotPassword"
                Layout.fillWidth: true
                enabled: page.loaded && !page.busy
                maximumLength: 63
                echoMode: page.shown ? TextInput.Normal : TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                placeholderText: page.made ? qsTr("As it is") : ""
                onTextChanged: if (!page.quiet) page.typed = text !== "" 
                // nothing to select is nothing to copy: it stays out of the clipboard and its history
                selectByMouse: false
                onSelectedTextChanged: if (selectedText !== "") deselect()
                onAccepted: page.save()
            }
            SettingsButton { objectName: "showPassword"; Layout.preferredHeight: 48; enabled: page.loaded && !page.busy && (page.made || page.typed); text: page.shown ? qsTr("Hide") : qsTr("Show"); onClicked: page.toggle() }
        }
        SettingsButton {
            objectName: "saveHotspot"
            Layout.fillWidth: true; Layout.preferredHeight: 56; highlighted: true
            enabled: !page.busy && page.changed && page.longEnough && nameField.text.trim() !== ""
            text: page.busy ? qsTr("Saving…") : qsTr("Save")
            onClicked: page.save()
        }
        Item { Layout.fillHeight: true }
    }
    ColumnLayout {
        anchors.fill: parent
        visible: page.asking
        spacing: 12
        Head { text: qsTr("Save and start the hotspot again?") }
        Note { objectName: "cutOff"; text: page.cutOff(); color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(15) }
        SettingsButton { Layout.fillWidth: true; Layout.preferredHeight: 56; highlighted: true; text: qsTr("Save and start again"); onClicked: page.send() }
        SettingsButton { Layout.fillWidth: true; Layout.preferredHeight: 52; text: qsTr("Not now"); onClicked: page.asking = false }
        Item { Layout.fillHeight: true }
    }
}
