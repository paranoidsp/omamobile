// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TailscaleModel.js" as TailscaleModel
import "Readable.js" as Readable

// The page behind the Tailscale tile: the switch, this phone's name, the
// other devices and the exit node. The owner reads the state (only while
// this or the sheet is open) and carries out what is asked here.
Item {
  id: root

  property bool opened: false
  property color foreground: Commons.Color.popups.text
  property var info: TailscaleModel.parse("")
  property string pending: ""          // "on" | "off" while the switch works
  property string pendingExit: ""      // the choice being made
  property string failure: ""

  // The back glyph: the owner closes this and brings quick settings back.
  signal backRequested()
  signal switchRequested()
  signal exitRequested(string choice)

  readonly property int touchSize: Math.max(56, Style.space(56))
  readonly property int pad: Style.spacing.panelPadding
  readonly property bool isOn: pending !== "" ? pending === "on" : TailscaleModel.switchedOn(info)
  readonly property bool signedIn: info.name !== undefined
  // also when the exit node in use is no longer in the list: None must be there
  readonly property bool canChoose: info.exits.length > 0 || info.exit !== ""

  function open() { opened = true }
  function close() { opened = false }

  component Line: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  component Heading: Line {
    color: Commons.Color.accent
    font.pixelSize: Readable.px(Style.font.caption)
    font.bold: true
    topPadding: Style.spacing.xl
  }

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }

  PanelWindow {
    id: window

    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-tailscale"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    BorderSurface {
      id: panel

      x: Style.gapsOut
      width: parent.width - Style.gapsOut * 2
      height: parent.height - Style.gapsOut * 2
      y: Style.gapsOut + Math.round((1 - root.reveal) * Style.space(60))
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: root.pad

      focus: root.opened
      // Back to quick settings, as the header's back button.
      Keys.onEscapePressed: root.backRequested()

      // Swallow taps so they don't reach the scrim.
      MouseArea { anchors.fill: parent }

      Item {
        id: body
        anchors.fill: parent
        anchors.topMargin: panel.contentTopInset
        anchors.rightMargin: panel.contentRightInset
        anchors.bottomMargin: panel.contentBottomInset
        anchors.leftMargin: panel.contentLeftInset

        // ---------- Header: back and title
        Item {
          id: header
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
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
            text: "Tailscale"
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
            elide: Text.ElideRight
          }
        }

        Flickable {
          id: flick
          objectName: "tailscaleFlick"
          anchors.top: header.bottom
          anchors.topMargin: Style.spacing.lg
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          contentHeight: content.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Column {
            id: content
            width: flick.width
            spacing: Style.spacing.md

            BorderSurface {
              id: switchRow
              width: parent.width
              height: root.touchSize
              radius: Style.cornerRadius
              color: switchTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
                : root.isOn ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha)
                : Style.normalFillFor(root.foreground, Commons.Color.accent)
              borderSpec: Border.controlSpec(root.isOn ? "selected" : "normal", root.foreground, Commons.Color.accent)
              opacity: switchTouch.enabled ? 1 : 0.45

              Line {
                anchors.left: parent.left
                anchors.leftMargin: Style.spacing.xxl + switchRow.borderLeft
                anchors.right: toggle.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Use Tailscale"
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }
              ToggleSwitch {
                id: toggle
                anchors.right: parent.right
                anchors.rightMargin: Style.spacing.xl + switchRow.borderRight
                anchors.verticalCenter: parent.verticalCenter
                checked: root.isOn
                interactive: false
                foreground: root.foreground
              }
              MouseArea {
                id: switchTouch
                objectName: "tailscaleSwitch"
                anchors.fill: parent
                enabled: root.signedIn && root.info.state !== "approval" && root.pending === ""
                onClicked: root.switchRequested()
              }
            }

            Line {
              text: root.failure || TailscaleModel.explain(root.info, root.pending)
              color: root.failure ? Commons.Color.urgent : root.foreground
              opacity: root.failure ? 1 : 0.7
            }

            Heading { visible: root.signedIn; text: "This phone" }
            Line { visible: root.signedIn; text: root.info.name || ""; font.pixelSize: Style.font.subtitle; font.bold: true }
            Line { visible: root.signedIn && !!root.info.ip; text: root.info.ip || ""; opacity: 0.7 }

            Heading { visible: root.isOn && root.info.devices.length > 0; text: "Your other devices" }
            Repeater {
              model: root.isOn ? root.info.devices : []
              delegate: Item {
                id: device
                required property var modelData
                width: content.width
                height: Math.max(36, deviceName.implicitHeight + Style.spacing.md)
                opacity: device.modelData.online ? 1 : 0.55
                Rectangle {
                  id: dot
                  width: 10; height: 10; radius: 5
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  color: device.modelData.online ? Commons.Color.accent : "transparent"
                  border.width: 1
                  border.color: device.modelData.online ? Commons.Color.accent : root.foreground
                }
                Text {
                  id: deviceName
                  anchors.left: dot.right
                  anchors.leftMargin: Style.spacing.lg
                  anchors.right: deviceState.left
                  anchors.rightMargin: Style.spacing.md
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: device.modelData.name
                  elide: Text.ElideRight
                  color: root.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
                Text {
                  id: deviceState
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: TailscaleModel.deviceStatus(device.modelData)
                  color: root.foreground
                  opacity: 0.7
                  font.family: Style.font.family
                  font.pixelSize: Readable.px(Style.font.caption)
                }
              }
            }

            Heading { visible: root.isOn && root.signedIn; text: "Send internet traffic through (exit node)" }
            Line { visible: root.isOn && root.signedIn && !root.canChoose; opacity: 0.7; text: "None. None of your devices offers it." }
            Repeater {
              model: root.isOn && root.canChoose ? TailscaleModel.exitChoices(root.info) : []
              delegate: BorderSurface {
                id: choice
                required property var modelData
                readonly property bool selected: root.pendingExit !== "" ? root.pendingExit === choice.modelData.id : choice.modelData.selected
                width: content.width
                height: Math.max(root.touchSize, choiceText.implicitHeight + Style.spacing.lg * 2)
                radius: Style.cornerRadius
                opacity: choice.modelData.enabled ? 1 : 0.45
                color: choiceTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
                  : choice.selected ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha)
                  : Style.normalFillFor(root.foreground, Commons.Color.accent)
                borderSpec: Border.controlSpec(choice.selected ? "selected" : "normal", root.foreground, Commons.Color.accent)
                Column {
                  id: choiceText
                  anchors.left: parent.left
                  anchors.leftMargin: Style.spacing.lg
                  anchors.right: mark.left
                  anchors.rightMargin: Style.spacing.md
                  anchors.verticalCenter: parent.verticalCenter
                  Line { text: choice.modelData.title; font.pixelSize: Style.font.subtitle; font.bold: true }
                  Line { text: choice.modelData.detail; opacity: 0.7 }
                }
                Text {
                  id: mark
                  anchors.right: parent.right
                  anchors.rightMargin: Style.spacing.lg
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: choice.selected ? "󰄵" : "󰄱"
                  color: choice.selected ? Commons.Color.accent : root.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.title
                }
                MouseArea {
                  id: choiceTouch
                  anchors.fill: parent
                  enabled: choice.modelData.enabled && !choice.selected && root.pendingExit === ""
                  onClicked: root.exitRequested(choice.modelData.id)
                }
              }
            }
          }
        }
      }
    }
  }
}
