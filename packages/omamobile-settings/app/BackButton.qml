// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// "‹ Back" at the top of a page, the one for all of them (Main.qml, JournalView.qml): sign and word on one middle line,
// also where the button is taller than they are.
SettingsButton {
    id: control
    property color ink: SettingsStyle.foreground
    flat: true
    leftPadding: 0; rightPadding: 12; topPadding: 0; bottomPadding: 0
    implicitHeight: Math.max(52, contentMinimumHeight)
    Accessible.name: qsTr("Back")
    contentItem: Item {
        implicitWidth: words.implicitWidth
        implicitHeight: words.implicitHeight
        Row {
            id: words
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            SettingsLabel { objectName: "backSign"; text: "‹"; font.pixelSize: SettingsStyle.fontPx(30); color: control.ink }
            SettingsLabel { objectName: "backWord"; text: qsTr("Back"); font.pixelSize: SettingsStyle.fontPx(17); color: control.ink; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
