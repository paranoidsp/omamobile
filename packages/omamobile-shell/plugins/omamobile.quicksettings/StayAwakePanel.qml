// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The page behind Stay awake's time in the status bar: how long it still
// lasts, and what then: longer, without an end, off, or sleep right now.
Item {
  id: root

  property bool opened: false
  property bool awake: false
  property string remaining: ""   // "" with no end
  property bool canSleep: false
  property color foreground: Commons.Color.popups.text

  signal backRequested()
  signal moreRequested()
  signal alwaysRequested()
  signal offRequested()
  signal sleepRequested()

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
    WlrLayershell.namespace: "omamobile-stay-awake"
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
              text: "Stay awake"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }
          }

          Text {
            objectName: "awakeLeft"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: !root.awake ? "Off" : root.remaining !== "" ? root.remaining : "No end"
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.title * 2
            font.bold: true
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: !root.awake ? "The screen turns off and the phone sleeps as usual."
              : root.remaining !== "" ? "The screen stays on for that long, then turns off as usual. On the cable the time stands still."
              : "The screen stays on until you switch this off."
            color: root.foreground
            opacity: 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Grid {
            id: grid
            width: parent.width
            columns: 2
            spacing: Style.spacing.md
            readonly property int cell: Math.floor((width - spacing) / 2)
            SheetButton { objectName: "awakeMore"; width: grid.cell; label: "+30 minutes"; foreground: root.foreground; onTapped: root.moreRequested() }
            SheetButton { objectName: "awakeAlways"; width: grid.cell; label: "No end"; foreground: root.foreground; enabled: !root.awake || root.remaining !== ""; onTapped: root.alwaysRequested() }
            SheetButton { objectName: "awakeOff"; width: grid.cell; label: "Turn off"; foreground: root.foreground; enabled: root.awake; onTapped: root.offRequested() }
            SheetButton { objectName: "awakeSleep"; width: grid.cell; label: "Sleep now"; primary: true; foreground: root.foreground; enabled: root.canSleep; onTapped: root.sleepRequested() }
          }
        }
      }
    }
  }
}
