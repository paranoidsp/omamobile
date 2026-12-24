// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// The owner's short forms, and the suggestions that were hidden by holding them (backends/kbdwords.py)
Item {
    id: page
    property var shorts: []
    property var hiddenWords: []
    property bool loaded: false
    property bool busy: false         // a change is running: no second one
    property string status: ""
    property int reqId: -1
    property int changeId: -1
    property string changing: ""      // the verb of changeId
    property var gone: null           // what Undo brings back: { text, verb, ask }
    property var draft: null          // the short form in the form; null: the lists
    readonly property bool inner: draft !== null

    function back() { if (!inner) return false; close(); return true }
    function close() { shortField.focus = false; textField.focus = false; Qt.inputMethod.hide(); draft = null; status = "" }
    function refresh() { if (!busy) reqId = actions.run("kbdwords", ["list"]) }
    function change(verb, ask) { if (busy) return; busy = true; status = ""; gone = null; changing = verb; changeId = actions.run("kbdwords", [verb], JSON.stringify(ask)) }
    function edit(s) { status = ""; draft = s || { short: "", text: "" }; shortField.text = draft.short; textField.text = draft.text; if (!s) shortField.forceActiveFocus() }
    function save() {
        Qt.inputMethod.commit()
        change("set", { old: draft.short, short: shortField.text, text: textField.text })
    }
    function remove(s) { const undo = { text: qsTr("\"%1\" was deleted.").arg(s.short), verb: "set", ask: { old: "", short: s.short, text: s.text } }; change("remove", { short: s.short }); gone = undo }
    function show(word) { const undo = { text: qsTr("\"%1\" may be suggested again.").arg(word), verb: "hide", ask: { word: word } }; change("show", { word: word }); gone = undo }
    function apply(r) { if (r.short) { shorts = r.short; hiddenWords = r.hidden; loaded = true } }
    Component.onCompleted: refresh()
    // a word may have been hidden meanwhile
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) page.refresh() }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "kbdwords") return
            if (id === page.reqId && !page.busy) {
                page.apply(r)
                if (r.error) page.status = r.error
            } else if (id === page.changeId) {
                page.busy = false; page.changeId = -1
                page.apply(r)
                if (r.error) { page.status = r.error; page.gone = null; return }
                if (page.changing === "set" && page.inner) page.close()
            }
        }
    }
    component Note: SettingsLabel { color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Head: SettingsLabel { color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap; Layout.fillWidth: true }

    // ---- the lists
    ColumnLayout {
        anchors.fill: parent
        visible: !page.inner
        spacing: 10
        Note { visible: page.status !== ""; text: page.status; color: SettingsStyle.error }
        RowLayout {
            visible: page.gone !== null && !page.busy
            Layout.fillWidth: true; spacing: 10
            SettingsLabel { text: page.gone ? page.gone.text : ""; color: SettingsStyle.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
            SettingsButton { text: qsTr("Undo"); onClicked: page.change(page.gone.verb, page.gone.ask) }
        }
        Flickable {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true
            contentHeight: rows.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: rows
                width: list.width
                spacing: 10
                Head { text: qsTr("Short forms") }
                Note { text: qsTr("Type one, then a space: the keyboard puts in what it stands for. Backspace right after gives the short form back. In a box for a mail address, tap it above the keys.") }
                Repeater {
                    model: page.shorts
                    delegate: SettingsItemDelegate {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, body.implicitHeight + 24)
                        enabled: !page.busy
                        Accessible.name: modelData.short + ", " + modelData.text
                        onClicked: page.edit(modelData)
                        contentItem: ColumnLayout {
                            id: body
                            spacing: 4
                            SettingsLabel { text: row.modelData.short; color: SettingsStyle.foreground; elide: Text.ElideRight; Layout.fillWidth: true }
                            Note { text: row.modelData.text; textFormat: Text.PlainText; maximumLineCount: 2; elide: Text.ElideRight }
                        }
                    }
                }
                SettingsButton {
                    Layout.fillWidth: true; Layout.preferredHeight: 52
                    enabled: page.loaded && !page.busy
                    text: qsTr("Add short form")
                    onClicked: page.edit(null)
                }
                Head { Layout.topMargin: 16; text: qsTr("Never suggested") }
                Note { text: page.loaded && page.hiddenWords.length === 0 ? qsTr("Nothing here. Hold a suggestion above the keys and tap \"Never show\" to put it here.") : qsTr("You can still type these yourself.") }
                Repeater {
                    model: page.hiddenWords
                    delegate: RowLayout {
                        id: word
                        required property var modelData
                        Layout.fillWidth: true; spacing: 12
                        SettingsLabel { text: word.modelData; textFormat: Text.PlainText; color: SettingsStyle.foreground; elide: Text.ElideRight; Layout.fillWidth: true }
                        SettingsButton { text: qsTr("Show again"); enabled: !page.busy; Accessible.name: qsTr("Show %1 again").arg(word.modelData); onClicked: page.show(word.modelData) }
                    }
                }
                Note { Layout.topMargin: 16; text: qsTr("Both lists stay on this phone, in files any of your apps could read. Don't put a password here.") }
            }
        }
    }

    // ---- the form
    ColumnLayout {
        anchors.fill: parent
        visible: page.inner
        spacing: 12
        Head { text: page.draft && page.draft.short !== "" ? qsTr("Change short form") : qsTr("New short form") }
        Note { visible: page.status !== ""; text: page.status; color: SettingsStyle.error }
        SettingsTextField {
            id: shortField
            objectName: "shortForm"
            Layout.fillWidth: true
            maximumLength: 24
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            placeholderText: qsTr("Short form, for example omw")
            onAccepted: textField.forceActiveFocus()
        }
        SettingsTextField {
            id: textField
            objectName: "standsFor"
            Layout.fillWidth: true
            maximumLength: 500
            // it goes into the middle of a sentence as often as not
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhPreferLowercase
            placeholderText: qsTr("Stands for, for example On my way")
            onAccepted: page.save()
        }
        SettingsButton { Layout.fillWidth: true; Layout.preferredHeight: 56; highlighted: true; enabled: !page.busy && shortField.text.trim() !== "" && textField.text.trim() !== ""; text: qsTr("Save"); onClicked: page.save() }
        SettingsButton {
            visible: page.draft !== null && page.draft.short !== ""
            Layout.fillWidth: true; enabled: !page.busy; text: qsTr("Delete")
            onClicked: { const s = page.draft; page.close(); page.remove(s) }
        }
        Item { Layout.fillHeight: true }
    }
}
