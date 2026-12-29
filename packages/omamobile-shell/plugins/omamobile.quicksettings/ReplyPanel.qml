// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Answers a message from the notification list: who wrote and what, a field,
// Send. It sits right above the on-screen keyboard. A tap outside closes it
// only while nothing is typed. It closes once the sender has the answer; when
// the sender has ended nothing is sent, the text stays, and Copy takes it along
// to the app.
Item {
  id: root

  property bool opened: false
  property var entry: ({})
  property bool failed: false
  property bool sending: false
  property int asked: 0         // which opening of the panel an answer belongs to
  property color foreground: Commons.Color.popups.text
  // (key, text, done): done(true) when the sender has it, done(false) when not.
  property var send: null

  readonly property int touchSize: Math.max(56, Style.space(56))

  function open(what) {
    entry = what
    failed = false
    copied = false
    sending = false
    asked += 1
    field.text = ""
    opened = true
    Qt.callLater(function() { field.forceActiveFocus() })
  }

  function close() {
    opened = false
    copied = false
    sending = false
    asked += 1
    field.text = ""
    field.focus = false
  }

  function submit() {
    if (!field.text.trim() || sending) return
    if (failed) { Quickshell.clipboardText = field.text; copied = true; return }
    if (!send) { failed = true; return }
    sending = true
    var mine = asked
    send(entry.key, field.text, function(took) {
      if (root.asked !== mine) return
      root.sending = false
      if (took) root.close()
      else { root.copied = false; root.failed = true }
    })
  }
  property bool copied: false

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }

  PanelWindow {
    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    // Normal: fit between the status bar and the on-screen keyboard.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-reply"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    ScrimTap {
      anchors.fill: parent
      onTapped: if (!field.text.trim() || root.copied) root.close()
    }

    BorderSurface {
      id: panel
      objectName: "replyPanel"
      x: Style.gapsOut
      width: parent.width - Style.gapsOut * 2
      height: body.implicitHeight + contentTopInset + contentBottomInset
      y: parent.height - Style.gapsOut - height + Math.round((1 - root.reveal) * Style.space(60))
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: Style.spacing.panelPadding

      // Swallow taps so they don't reach the scrim.
      MouseArea { anchors.fill: parent }

      Column {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: panel.contentTopInset
        anchors.leftMargin: panel.contentLeftInset
        anchors.rightMargin: panel.contentRightInset
        spacing: Style.spacing.md

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.entry.summary || root.entry.app || ""
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.title
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          visible: text !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.entry.body || ""
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
          maximumLineCount: 6
          elide: Text.ElideRight
        }

        Text {
          objectName: "replyFailed"
          visible: root.failed
          width: parent.width
          textFormat: Text.PlainText
          text: root.copied ? "Not sent. Your text is copied: open the app and paste it."
            : "Not sent: the app has closed this message. Copy your text and answer in the app."
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }

        Item {
          width: parent.width
          height: root.touchSize

          TextField {
            id: field
            objectName: "replyField"
            anchors.left: parent.left
            anchors.right: sendButton.left
            anchors.rightMargin: Style.spacing.md
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            verticalAlignment: TextInput.AlignVCenter
            foreground: root.foreground
            placeholderText: "Reply"
            maximumLength: 4096
            onTextChanged: if (root.copied) root.copied = false
            onAccepted: root.submit()
            readOnly: root.sending
            // The keyboard's Hide key leaves the focus here, and Qt tells the keyboard
            // nothing when a field in focus is tapped and its cursor stays in place
            // (in an empty one, always). So the tap asks for it, as the Settings app does.
            property real focusedAt: 0
            onActiveFocusChanged: focusedAt = Date.now()
            onReleased: if (activeFocus && !readOnly && Date.now() - focusedAt > 600) Quickshell.execDetached(["busctl", "--user", "call", "sm.puri.OSK0", "/sm/puri/OSK0", "sm.puri.OSK0", "SetVisible", "b", "true"])
            Keys.onEscapePressed: root.close()
          }

          SheetButton {
            id: sendButton
            objectName: "replySend"
            anchors.right: parent.right
            width: Math.max(96, Style.space(104))
            label: root.failed ? (root.copied ? "Copied" : "Copy") : "Send"
            primary: true
            foreground: root.foreground
            enabled: field.text.trim().length > 0 && !root.sending
            onTapped: root.submit()
          }
        }
      }
    }
  }
}
