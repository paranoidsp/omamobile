// SPDX-License-Identifier: MIT
// "Working on it": three dots, one of them bright, moved on three times a second. Qt's BusyIndicator turns in every
// frame, so the whole window was drawn 60 to 120 times a second for as long as a slow backend took to answer.
import QtQuick
import "."
Item {
    id: busy
    property bool running: true
    property int step: 0
    readonly property real dot: Math.round(Math.min(width, height) / 5)
    implicitWidth: 28; implicitHeight: 28
    visible: running
    Accessible.role: Accessible.Animation
    Accessible.name: qsTr("Working")
    Timer { interval: 350; repeat: true; running: busy.running && busy.visible && Qt.application.state === Qt.ApplicationActive; onTriggered: busy.step = (busy.step + 1) % 3 }
    Row {
        anchors.centerIn: parent
        spacing: busy.dot
        Repeater {
            model: 3
            Rectangle { required property int index; width: busy.dot; height: busy.dot; radius: width / 2; color: SettingsStyle.foreground; opacity: index === busy.step ? 1 : .35 }
        }
    }
}
