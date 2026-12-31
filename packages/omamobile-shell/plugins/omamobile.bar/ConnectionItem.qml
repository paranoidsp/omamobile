// SPDX-License-Identifier: MIT
import QtQuick

// The one sign for the connection with its place to tap: at least 44 px each
// way, though the sign is smaller. A tap says tapped, a downward pull pulled.
Item {
  id: root

  property alias sign: glyph.sign
  property alias foreground: glyph.foreground
  property alias urgent: glyph.urgent
  property alias fontFamily: glyph.fontFamily
  readonly property alias area: touch
  readonly property int minTap: 44
  signal tapped()
  signal pulled()

  implicitWidth: Math.max(28, glyph.implicitWidth)
  implicitHeight: minTap

  ConnectionSign {
    id: glyph
    anchors.centerIn: parent
  }

  MouseArea {
    id: touch
    objectName: "connectionTouch"
    anchors.centerIn: parent
    width: Math.max(root.minTap, root.width + 16)
    height: Math.max(root.minTap, root.height)
    property real pressY: 0
    property bool wasPulled: false
    onPressed: function(mouse) { pressY = mouse.y; wasPulled = false }
    onPositionChanged: function(mouse) {
      if (!wasPulled && mouse.y - pressY > 14) { wasPulled = true; root.pulled() }
    }
    onClicked: if (!wasPulled) root.tapped()
    function triggerPress(button) { root.tapped() }
  }
}
