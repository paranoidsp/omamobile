// SPDX-License-Identifier: MIT
// Several lines of writing that scroll inside their own box: a SettingsTextField with more than one line.
import QtQuick
import QtQuick.Templates as T
import "."
Rectangle {
    id: box
    property alias text: area.text
    property alias area: area
    property alias readOnly: area.readOnly
    property string placeholderText: ""
    property string name: ""
    radius: SettingsStyle.radius(width, 48)
    color: SettingsStyle.fill("normal")
    border.color: SettingsStyle.border(area.activeFocus ? "focus" : "normal")
    border.width: SettingsStyle.borderWidth(area.activeFocus ? "focus" : "normal")
    function leave() { area.focus = false; Qt.inputMethod.hide() }
    function toStart() { scroll.contentY = 0 }
    // the keyboard takes half the screen: the line being written stays in sight
    function follow() {
        if (!area.activeFocus) return
        const r = area.cursorRectangle
        if (r.y < scroll.contentY) scroll.contentY = r.y
        else if (r.y + r.height + area.bottomPadding > scroll.contentY + scroll.height)
            scroll.contentY = Math.max(0, r.y + r.height + area.bottomPadding - scroll.height)
    }
    Flickable {
        id: scroll
        anchors.fill: parent; anchors.margins: 2
        clip: true; boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        onHeightChanged: Qt.callLater(box.follow)
        T.TextArea.flickable: T.TextArea {
            id: area
            objectName: box.name
            implicitWidth: 160
            implicitHeight: contentHeight + topPadding + bottomPadding
            leftPadding: 12; rightPadding: 12; topPadding: 10; bottomPadding: 10
            font.family: SettingsStyle.fontFamily; font.pixelSize: SettingsStyle.fontPx(14)
            color: SettingsStyle.foreground
            selectionColor: SettingsStyle.selection
            selectedTextColor: SettingsStyle.foreground
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            property real focusedAt: 0
            onActiveFocusChanged: focusedAt = Date.now()
            // as SettingsTextField: a tap into a box in focus brings a hidden keyboard back
            onReleased: if (activeFocus && !readOnly && Date.now() - focusedAt > 600) backend.showKeyboard()
        }
    }
    Text {
        x: area.leftPadding; y: area.topPadding
        width: box.width - area.leftPadding - area.rightPadding
        visible: area.length === 0 && area.preeditText.length === 0
        text: box.placeholderText; font: area.font; color: SettingsStyle.muted
        wrapMode: Text.Wrap; textFormat: Text.PlainText
    }
}
