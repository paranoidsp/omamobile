// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// The keyboard's version and what each one changed, newest first (a file of its own package)
Item {
    id: page
    property var changes: []        // [{ version, lines, fresh }], fresh: the last update brought it
    property string installed: ""
    readonly property bool listed: changes.some(c => c.version === installed)
    ListView {
        id: list
        anchors.fill: parent
        clip: true; spacing: 22; boundsBehavior: Flickable.StopAtBounds
        model: page.changes
        header: Item {              // a build without an entry of its own
            visible: page.installed !== "" && !page.listed
            width: list.width; height: visible ? name.implicitHeight + 22 : 0
            SettingsLabel { id: name; width: parent.width; text: qsTr("%1, on this phone").arg(page.installed); color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap }
        }
        delegate: ColumnLayout {
            id: one
            required property var modelData
            width: list.width
            spacing: 8
            SettingsLabel { visible: one.modelData.fresh === true; text: qsTr("New with the last update"); color: SettingsStyle.accent; font.pixelSize: SettingsStyle.fontPx(13); font.weight: Font.DemiBold; wrapMode: Text.Wrap; Layout.fillWidth: true }
            SettingsLabel { text: one.modelData.version === page.installed ? qsTr("%1, on this phone").arg(one.modelData.version) : one.modelData.version; color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap; Layout.fillWidth: true }
            Repeater {
                model: one.modelData.lines
                // (plain: a sign like < is a sign here)
                delegate: SettingsLabel { required property string modelData; text: modelData; textFormat: Text.PlainText; color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(14); wrapMode: Text.Wrap; Layout.fillWidth: true }
            }
        }
    }
}
