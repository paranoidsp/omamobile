// SPDX-License-Identifier: MIT
import QtQuick
import "PhotosModel.js" as Model

// One picture on the whole window: swipe to the next, pinch or double tap to
// come closer, a tap hides the words and buttons.
Rectangle {
  id: view
  required property var photos
  property bool bare: false
  // What is really in the window: the words and buttons are about this one.
  readonly property int seen: { var w = pages.width, m = pages.count; return pages.indexAt(pages.contentX + w / 2, 1) }
  readonly property var picture: photos.pictures[seen] || null

  color: "black"
  MouseArea { anchors.fill: parent }

  ListView {
    id: pages
    objectName: "pages"
    anchors.fill: parent
    orientation: ListView.Horizontal
    snapMode: ListView.SnapOneItem
    highlightRangeMode: ListView.StrictlyEnforceRange
    preferredHighlightBegin: 0
    preferredHighlightEnd: width
    highlightMoveDuration: 0
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: width          // the neighbours are ready
    interactive: !currentItem || !currentItem.near
    model: view.photos.pictures
    onMovementEnded: view.photos.viewing = view.seen
    // A new list (one deleted, one brought back) starts at 0: go where we were.
    function settle() {
      forceLayout()
      positionViewAtIndex(Math.max(0, Math.min(count - 1, view.photos.viewing)), ListView.Beginning)
      currentIndex = view.photos.viewing
    }
    Component.onCompleted: settle()
    onModelChanged: Qt.callLater(settle)
    onWidthChanged: Qt.callLater(settle)
    Connections { target: view.photos; function onViewingChanged() { if (view.photos.viewing >= 0 && view.photos.viewing !== view.seen) Qt.callLater(pages.settle) } }

    delegate: Item {
      id: page
      required property var modelData
      required property int index
      readonly property bool near: flick.zoom > 1.01
      width: pages.width
      height: pages.height
      onVisibleChanged: if (!visible) flick.zoom = 1

      Component.onCompleted: view.photos.wantThumb(modelData.path)

      Flickable {
        id: flick
        property real zoom: 1
        anchors.fill: parent
        clip: true
        interactive: page.near
        contentWidth: width * zoom
        contentHeight: height * zoom
        boundsBehavior: Flickable.StopAtBounds

        // Keeps the point under the fingers where it is.
        function zoomTo(z, x, y) {
          z = Math.max(1, Math.min(6, z))
          var k = z / zoom, cx = (contentX + x) * k - x, cy = (contentY + y) * k - y
          zoom = z
          contentX = Math.max(0, Math.min(contentWidth - width, cx))
          contentY = Math.max(0, Math.min(contentHeight - height, cy))
        }

        Item {
          width: flick.contentWidth
          height: flick.contentHeight
          // The small one until the big one is there.
          Image { anchors.fill: parent; visible: big.status !== Image.Ready; fillMode: Image.PreserveAspectFit; asynchronous: true; source: Model.url(view.photos.thumb(page.modelData.path) || "") }
          Image {
            id: big
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            autoTransform: true
            cache: false
            // Twice the window is sharp up to a double tap and keeps a 48 MP picture out of memory.
            sourceSize: Qt.size(Math.max(pages.width, pages.height) * 2 * Screen.devicePixelRatio, Math.max(pages.width, pages.height) * 2 * Screen.devicePixelRatio)
            source: page.modelData.film ? "" : Model.url(page.modelData.path)
          }
          TapHandler {
            onSingleTapped: view.bare = !view.bare
            onDoubleTapped: function(p) { flick.zoomTo(page.near ? 1 : 2.5, p.position.x - flick.contentX, p.position.y - flick.contentY) }
            exclusiveSignals: TapHandler.SingleTap | TapHandler.DoubleTap
          }
        }
        PinchHandler {
          target: null
          enabled: !page.modelData.film
          property real start: 1
          onActiveChanged: if (active) start = flick.zoom
          onActiveScaleChanged: if (active) flick.zoomTo(start * activeScale, centroid.position.x, centroid.position.y)
        }
      }

      Rectangle {
        visible: page.modelData.film
        anchors.centerIn: parent
        width: 88; height: 88; radius: 44
        color: Qt.rgba(0, 0, 0, 0.55)
        border { width: 2; color: "white" }
        Text { anchors.centerIn: parent; text: "󰐊"; color: "white"; font.family: "monospace"; font.pixelSize: 48 }
        MouseArea { objectName: "play"; anchors.fill: parent; onClicked: view.photos.play(page.modelData.path) }
      }
    }
  }

  Rectangle {
    visible: !view.bare
    width: parent.width
    height: 64
    color: Qt.rgba(0, 0, 0, 0.6)
    Tap { id: backTap; objectName: "back"; anchors.verticalCenter: parent.verticalCenter; glyph: "󰁍"; onTapped: view.photos.back() }
    Text {
      anchors { left: backTap.right; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: view.picture ? Model.whenLabel(view.picture.time, view.photos.now) : ""
      color: "white"
      font.family: "monospace"
      font.pixelSize: 16
    }
  }
  Rectangle {
    visible: !view.bare
    anchors.bottom: parent.bottom
    width: parent.width
    height: 64
    color: Qt.rgba(0, 0, 0, 0.6)
    Row {
      anchors.fill: parent
      Tap { objectName: "share"; width: parent.width / 2; height: parent.height; glyph: "󰒖"; label: "Share"; onTapped: if (view.picture) view.photos.share([view.picture.path]) }
      Tap { objectName: "delete"; width: parent.width / 2; height: parent.height; glyph: "󰆴"; label: "Delete"; onTapped: if (view.picture) view.photos.remove([view.picture.path]) }
    }
  }
}
