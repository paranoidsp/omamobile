// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// Network details (backends/netinfo.py): read when the page opens, when the app comes back and on Refresh. No timer.
// Sending a test and showing the phone's numbers wait for a tap. A tap on a value copies it.
Flickable {
    id: page
    property var sections: []
    property var testRows: []
    property var idRows: []
    property string status: qsTr("Reading the network...")
    property bool testing: false
    property string copied: ""
    property int showId: -1
    property int testId: -1
    property int idsId: -1
    contentHeight: column.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function refresh() { showId = actions.run("netinfo", ["show"]) }
    function test() { if (testing) return; testing = true; testRows = []; testId = actions.run("netinfo", ["test"]) }
    function showIds() { idsId = actions.run("netinfo", ["ids"]) }
    function copy(label, value) { clip_.text = value; clip_.selectAll(); clip_.copy(); clip_.text = ""; copied = label }
    function rowsOf(r) { return r.sections && r.sections.length ? r.sections[0].rows : [] }
    Component.onCompleted: refresh()
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive && page.sections.length > 0) page.refresh() }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "netinfo") return
            if (id === page.showId) { if (r.error) page.status = r.error; else { page.sections = r.sections; page.status = "" } }
            else if (id === page.testId) { page.testing = false; page.testRows = r.error ? [{ label: qsTr("Test"), value: r.error, bad: true }] : page.rowsOf(r) }
            else if (id === page.idsId) page.idRows = r.error ? [{ label: qsTr("This phone"), value: r.error, bad: true }] : page.rowsOf(r)
        }
    }
    TextEdit { id: clip_; visible: false }
    component Head: SettingsLabel { font.weight: Font.DemiBold; font.pixelSize: SettingsStyle.fontPx(17); color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true; Layout.topMargin: 10 }
    component Values: Repeater {
        delegate: SettingsItemDelegate {
            id: line
            required property var modelData
            objectName: "value:" + modelData.label
            Layout.fillWidth: true
            implicitHeight: Math.max(48, text_.implicitHeight + 16)
            onClicked: page.copy(modelData.label, modelData.value)
            contentItem: ColumnLayout {
                id: text_
                spacing: 2
                SettingsLabel { text: page.copied === line.modelData.label ? qsTr("%1 (copied)").arg(line.modelData.label) : line.modelData.label; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true }
                SettingsLabel { text: line.modelData.value; textFormat: Text.PlainText; color: line.modelData.bad ? backend.accent : backend.foreground; font.pixelSize: SettingsStyle.fontPx(15); wrapMode: Text.WrapAtWordBoundaryOrAnywhere; Layout.fillWidth: true }
            }
        }
    }

    ColumnLayout {
        id: column
        width: page.width
        spacing: 6
        SettingsLabel { visible: page.status !== ""; text: page.status; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(14); wrapMode: Text.Wrap; Layout.fillWidth: true }
        Repeater {
            model: page.sections
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 4
                Head { text: modelData.title }
                Values { model: modelData.rows }
            }
        }
        SettingsButton { objectName: "netRefresh"; text: qsTr("Refresh"); Layout.fillWidth: true; Layout.topMargin: 12; onClicked: { page.copied = ""; page.refresh() } }
        SettingsButton { objectName: "netTest"; text: page.testing ? qsTr("Testing...") : qsTr("Test connection"); Layout.fillWidth: true; onClicked: page.test() }
        Values { model: page.testRows }
        SettingsButton { objectName: "netIds"; visible: page.idRows.length === 0; text: qsTr("Show IMEI and numbers"); Layout.fillWidth: true; onClicked: page.showIds() }
        Values { model: page.idRows }
    }
}
