// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// Version and changes: the parts of the phone we build, each with its version; a tap shows what every version changed
Item {
    id: page
    property var parts: backend.changelogs()
    property var shown: null
    readonly property bool inner: shown !== null      // Main.qml: Back goes to the list first
    function back() { shown = null }
    ListView {
        id: list
        objectName: "changesList"
        anchors.fill: parent
        visible: !page.inner
        clip: true; spacing: 8; boundsBehavior: Flickable.StopAtBounds
        model: page.parts
        delegate: SettingsItemDelegate {
            required property var modelData
            width: list.width; implicitHeight: Math.max(72, words.implicitHeight + 24)
            text: modelData.title
            onClicked: page.shown = modelData
            background: Rectangle { radius: SettingsStyle.radius(width, height); color: parent.down ? SettingsStyle.fill("pressed") : SettingsStyle.fill("normal") }
            contentItem: RowLayout {
                spacing: 12
                ColumnLayout {
                    id: words
                    Layout.fillWidth: true; spacing: 4
                    SettingsLabel { text: modelData.title; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(17); wrapMode: Text.Wrap; Layout.fillWidth: true }
                    SettingsLabel { text: modelData.updated ? qsTr("%1, updated %2").arg(modelData.version).arg(modelData.updated) : modelData.version; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.WrapAnywhere; Layout.fillWidth: true }
                }
                SettingsLabel { text: "\u203a"; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(24); Accessible.ignored: true }
            }
        }
        SettingsLabel { visible: list.count === 0; width: parent.width; text: qsTr("No part of this phone brings a list of changes."); wrapMode: Text.Wrap; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(14) }
    }
    ColumnLayout {
        anchors.fill: parent
        visible: page.inner
        spacing: 14
        SettingsLabel { text: page.inner ? page.shown.title : ""; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(20); font.weight: Font.DemiBold; wrapMode: Text.Wrap; Layout.fillWidth: true }
        KeyboardVersionPage {
            Layout.fillWidth: true; Layout.fillHeight: true
            changes: page.inner ? page.shown.changes : []
            installed: page.inner ? page.shown.version : ""
        }
    }
}
