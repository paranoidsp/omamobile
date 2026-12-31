// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The one card a tap on the connection sign opens (bar.connectionSign):
// ConnectionCard in Omarchy's panel, as CellularPanel is built. Wi-Fi is
// switched as quick settings' tile does it, mobile data through its script.
Panel {
  id: root
  moduleName: "omamobile.connection"
  ipcTarget: "omamobile.connection"

  property var card: ({})
  property string wifiGlyph: ""
  property string mobileGlyph: ""
  readonly property string tileScript: String(Qt.resolvedUrl("../omamobile.quicksettings/tile-action.sh")).replace(/^file:\/\//, "")

  Process { id: dataSet }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    tooltipText: ""
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: view.implicitHeight
      onCloseRequested: root.close()

      ConnectionCard {
        id: view
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        card: root.card
        wifiGlyph: root.wifiGlyph
        mobileGlyph: root.mobileGlyph
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        dataBusy: dataSet.running
        onToggleWifi: Networking.wifiEnabled = !Networking.wifiEnabled
        onToggleData: {
          if (dataSet.running) return
          dataSet.command = ["sh", root.tileScript, "mobile-data", root.card.dataOn ? "off" : "on"]
          dataSet.running = true
        }
        onNetworks: {
          root.close()
          if (root.bar.shell) root.bar.shell.summon(root.bar.quickSettingsId, JSON.stringify({ page: "wifi" }))
        }
      }
    }
  }
}
