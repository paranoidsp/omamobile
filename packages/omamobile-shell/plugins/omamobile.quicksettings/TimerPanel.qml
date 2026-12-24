// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TimerModel.js" as TimerModel

// The page behind the Timer tile: the time left, big; one tap on a number of
// minutes starts. The buttons sit at the bottom, for the thumb of one hand.
Item {
  id: root

  property bool opened: false
  property string remaining: ""
  property bool busy: false
  // Alarms are off in the sound mode the phone is in: the timer ends unheard.
  property bool unheard: false
  property string failure: ""
  property color foreground: Commons.Color.popups.text

  signal backRequested()
  signal startRequested(int minutes)
  signal moreRequested()
  signal stopRequested()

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
    WlrLayershell.namespace: "omamobile-timer"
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
              text: "Timer"
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }
          }

          Text {
            objectName: "timerLeft"
            visible: root.remaining !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.remaining
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.title * 3
            font.bold: true
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            visible: !root.unheard || root.failure !== "" || root.remaining !== ""
            text: root.failure !== "" ? root.failure
              : root.remaining !== "" ? "A number starts over with that many minutes."
              : "Minutes. It rings like an alarm, also when the phone sleeps."
            color: root.failure !== "" ? Commons.Color.urgent : root.foreground
            opacity: root.failure !== "" ? 1 : 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            objectName: "timerUnheard"
            visible: root.unheard
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: "It won't ring now: alarms are off while the phone is on silent. Settings, Sound, Alarms."
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Grid {
            id: grid
            width: parent.width
            columns: 3
            spacing: Style.spacing.md
            Repeater {
              model: TimerModel.PRESETS
              delegate: SheetButton {
                required property int modelData
                objectName: "timer" + modelData
                width: Math.floor((grid.width - grid.spacing * 2) / 3)
                label: String(modelData)
                foreground: root.foreground
                enabled: !root.busy
                onTapped: root.startRequested(modelData)
              }
            }
          }

          Row {
            visible: root.remaining !== ""
            width: parent.width
            spacing: Style.spacing.md
            SheetButton {
              objectName: "timerMore"
              width: Math.floor((parent.width - parent.spacing) / 2)
              label: "+1 minute"
              foreground: root.foreground
              enabled: !root.busy
              onTapped: root.moreRequested()
            }
            SheetButton {
              objectName: "timerStop"
              width: Math.floor((parent.width - parent.spacing) / 2)
              label: "Stop"
              primary: true
              foreground: root.foreground
              enabled: !root.busy
              onTapped: root.stopRequested()
            }
          }
        }
      }
    }
  }
}
