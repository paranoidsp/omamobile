// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// The keyboard's version and what each one changed, newest first (a file of its own package)
Item {
    id: page
    property var changes: []        // [{ version, lines }]
    ListView {
        id: list
        anchors.fill: parent
        clip: true; spacing: 22; boundsBehavior: Flickable.StopAtBounds
        model: page.changes
        delegate: ColumnLayout {
            id: one
            required property var modelData
            required property int index
            width: list.width
            spacing: 8
            SettingsLabel { text: one.index === 0 ? qsTr("%1, on this phone").arg(one.modelData.version) : one.modelData.version; color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap; Layout.fillWidth: true }
            Repeater {
                model: one.modelData.lines
                // (plain: a sign like < is a sign here)
                delegate: SettingsLabel { required property string modelData; text: modelData; textFormat: Text.PlainText; color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(14); wrapMode: Text.Wrap; Layout.fillWidth: true }
            }
        }
    }
}
