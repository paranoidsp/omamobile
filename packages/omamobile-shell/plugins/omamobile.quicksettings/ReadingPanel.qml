// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The page behind the Reading tile's chevron: the two kinds of reading mode, and what offline costs, in words, before it is tapped.
// The buttons sit at the bottom, for the thumb of one hand.
Item {
  id: root

  property bool opened: false
  // off, on, offline, unfinished
  property string mode: "off"
  property bool busy: false
  property color foreground: Commons.Color.popups.text

  signal backRequested()
  signal chosen(string want)

  readonly property int touchSize: Math.max(56, Style.space(56))
  readonly property int pad: Style.spacing.panelPadding

  function open() { opened = true }
  function close() { opened = false }

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }

  PanelWindow {
    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-reading"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    ScrimTap {
      anchors.fill: parent
      onTapped: root.close()
    }

    BorderSurface {
      id: panel
      x: Style.gapsOut
      width: parent.width - Style.gapsOut * 2
      height: Math.min(parent.height - Style.gapsOut * 2, body.implicitHeight + contentTopInset + contentBottomInset)
      y: parent.height - Style.gapsOut - height + Math.round((1 - root.reveal) * Style.space(60))
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: root.pad
      focus: root.opened
      Keys.onEscapePressed: root.backRequested()

      // Swallow taps so they don't reach the scrim.
      MouseArea { anchors.fill: parent }

      Flickable {
        anchors.fill: parent
        anchors.topMargin: panel.contentTopInset
        anchors.rightMargin: panel.contentRightInset
        anchors.bottomMargin: panel.contentBottomInset
        anchors.leftMargin: panel.contentLeftInset
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: body
          width: parent.width
          spacing: Style.spacing.md

          Item {
            width: parent.width
            height: root.touchSize

            GlyphButton {
              id: back
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              glyph: "󰁍"
              onTapped: root.backRequested()
            }

            Text {
              anchors.left: back.right
              anchors.leftMargin: Style.spacing.lg
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "Reading mode"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }
          }

          Text {
            objectName: "readingState"
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.busy ? "Switching…"
              : root.mode === "offline" ? "On, with airplane mode."
              : root.mode === "on" ? "On. Internet, calls and texts work."
              : root.mode === "unfinished" ? "Something could not be put back yet. Switch off again to finish."
              : "Off."
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: "Saves battery while you read: battery saver, slower processor, no blur, voice typing off."
            color: root.foreground
            opacity: 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            objectName: "readingWarning"
            visible: root.mode !== "offline" && root.mode !== "unfinished"
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: "Offline also switches airplane mode on: no internet, calls or texts, and this phone can't be reached from your other devices until you switch it off."
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          SheetButton {
            objectName: "readingOffline"
            visible: root.mode === "off" || root.mode === "on"
            width: parent.width
            label: "Offline (airplane mode)"
            foreground: root.foreground
            enabled: !root.busy
            onTapped: root.chosen("offline")
          }

          SheetButton {
            objectName: "readingOn"
            visible: root.mode === "off"
            width: parent.width
            label: "Stay connected"
            primary: true
            foreground: root.foreground
            enabled: !root.busy
            onTapped: root.chosen("on")
          }

          SheetButton {
            objectName: "readingOff"
            visible: root.mode !== "off"
            width: parent.width
            label: "Switch off"
            primary: true
            foreground: root.foreground
            enabled: !root.busy
            onTapped: root.chosen("off")
          }
        }
      }
    }
  }
}
