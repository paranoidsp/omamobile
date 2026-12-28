// SPDX-License-Identifier: MIT
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Readable.js" as Readable
import "SwitcherModel.js" as SwitcherModel

// Recent apps, after Android: every open window as a card with a picture
// of it, taken as the view opens. Swipe sideways through them (the view
// glides to a centred card), tap one to switch to it, flick it up to close
// it. Home shows the home screen (an empty workspace) and leaves the
// apps open. Summoned by swiping up on the dock (omamobile.launcher).
//
// Every app has a screen (workspace) of its own (omamobile-launch). Hold a
// card for the two ways to change that: "Show with…" puts the app on another
// app's screen, where the two tile as Omarchy tiles them, and "Move to its
// own screen" gives it one back.
//
// A capture Hyprland fails ends for good, and the card stayed empty: each
// card starts it again, and keeps a still of its window to show until its
// capture has a frame, also when the card is rebuilt after another window
// closed. The still is taken at each first frame a capture gets, at about
// the card's logical size: this opening's, when a frame came before the
// failure (the keyboard case), and otherwise the one from the last time
// recent apps were open.
//
// A card has its picture's shape, so the picture fills it: a window beside
// the on-screen keyboard is shorter than the screen, and in a card of the
// screen's shape it stood small between two empty bands. The pictures are
// taken again when the keyboard came or went (retake).
//
// On its side (TOUCH-PLAN 2.4: 1040x480) a card is no wider than the
// screen's shape allows, and the bottom actions keep their row.
//
// A card is named as the app drawer names the app: its desktop entry's
// name, found by the window's class (SwitcherModel.js, which also knows
// Chromium's and Omarchy's web apps), else the window's title.
//
// Windows come from the Wayland foreign-toplevel list, which gives each one
// activate() and close(). Home and the hold actions need Hyprland: the
// actions find a window's Hyprland address and workspace through
// Quickshell.Hyprland and run omamobile-launch with them.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  readonly property string pluginId: (manifest && manifest.id) || "omamobile.switcher"

  property bool opened: false

  // Last used first, as iOS's app switcher and Android's recents order
  // their cards: `used` is the windows by when each last had the focus, the
  // latest first. A window that hasn't had it since the shell started comes
  // after those, by Hyprland's own focus history where it is known, else the
  // newest window first (SwitcherModel.byLastUse).
  property var used: []

  function noteUse(toplevel) {
    if (!toplevel || used[0] === toplevel) return
    var open = ToplevelManager.toplevels.values
    var next = [toplevel]
    for (var i = 0; i < used.length; i++)
      if (used[i] !== toplevel && open.indexOf(used[i]) >= 0) next.push(used[i])
    used = next
  }

  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() { root.noteUse(ToplevelManager.activeToplevel) }
  }

  Component.onCompleted: {
    Hyprland.refreshToplevels()
    noteUse(ToplevelManager.activeToplevel)
  }

  // Hyprland counts a window's place in its focus history from 0, the
  // window that has the focus; -1 where it doesn't say.
  function focusRank(toplevel) {
    var hypr = hyprlandFor(toplevel)
    var ipc = hypr ? (hypr.lastIpcObject || ({})) : ({})
    var rank = Number(ipc.focusHistoryID)
    return isFinite(rank) && rank >= 0 ? rank : -1
  }

  // The order is worked out again whenever Hyprland says anything about a
  // window, a new page title too; `windows` changes only with the order, so
  // the cards aren't made again under the finger.
  readonly property var order: SwitcherModel.byLastUse(ToplevelManager.toplevels.values, used, focusRank)
  property var windows: []
  onOrderChanged: if (!SwitcherModel.sameList(order, windows)) windows = order

  // Each open window's still, from the latest first frame its capture got
  // (SwitcherModel's stills); a window that closed takes its still with it.
  property var stills: []
  onWindowsChanged: setStills(SwitcherModel.prunedStills(stills, windows))
  function keepStill(toplevel, result) {
    if (windows.indexOf(toplevel) >= 0) setStills(SwitcherModel.withStill(stills, toplevel, result))
    else result.destroy()
  }
  // A still that is replaced goes at once. Left to the garbage collector,
  // which can't see how big a picture is, they piled up: 45 to 65 MB after
  // ten openings with ten windows.
  function setStills(next) {
    var gone = SwitcherModel.droppedStills(stills, next)
    stills = next
    for (var i = 0; i < gone.length; i++) gone[i].destroy()
  }
  function stillUrl(toplevel) {
    var still = SwitcherModel.stillOf(stills, toplevel)
    return still && still.url ? still.url : ""
  }

  // ---------------------------------------------------------------- pictures after the keyboard

  // The keyboard resizes every window, those on other screens too, and a
  // picture is a still: one taken before stays as it was. Often the keyboard
  // leaves just after recent apps open, as the app loses the focus. A hidden
  // window doesn't even draw at its new size (Chromium) until the first
  // capture asks it to, so its first picture has the old one in a frame of
  // the new size. So after each such change, and only then, the cards take
  // two pictures (the one taken as recent apps open is the first, when the
  // change was before), once the windows' own resize animation is over and
  // nothing is being swiped; their stills follow the last.
  readonly property int resizeSettle: 450
  property bool windowsResized: false
  property int retakes: 0
  signal retake()
  signal retaken()
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!SwitcherModel.keyboardEvent(event)) return
      root.windowsResized = true
      if (root.opened) root.retakeIn(2)
    }
  }
  function retakeIn(times) {
    windowsResized = false
    retakes = times
    retakeTimer.restart()
  }
  Timer {
    id: retakeTimer
    interval: root.resizeSettle
    onTriggered: {
      if (!root.opened || root.closingAll) return
      if (cards.moving || settle.running) { restart(); return }
      if (root.retakes <= 0) { root.retaken(); return }
      root.retakes--
      root.retake()
      restart()
    }
  }

  // Host lifecycle (`shell summon` / `shell hide`).
  function open(payloadJson) {
    if (passwordPromptOpen) {
      console.log("omamobile-switcher: blocked (password prompt open)")
      Qt.callLater(dismiss)
      return
    }
    opened = true
    if (windowsResized) retakeIn(1)
    confirmClear = false
  }
  function close() {
    // Closed before the pictures were taken again: the next time, then.
    if (retakes > 0) windowsResized = true
    retakes = 0
    retakeTimer.stop()
    opened = false
    confirmClear = false
    closeActions()
  }

  function dismiss() {
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    else close()
  }

  // One level: "Show with…" back to the window's menu, as its Back row.
  function back() {
    if (!opened) return false
    if (actionsOpen && actionPage === "pick") actionPage = "menu"
    else if (actionsOpen) closeActions()
    else dismiss()
    return true
  }

  // Back closes it directly (BackLink.js): Escape needs the keyboard focus.
  Loader {
    id: backLink
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "recent apps"
      item.handler = function() { return root.back() }
      item.active = Qt.binding(function() { return root.opened })
    }
  }
  readonly property bool passwordPromptOpen: backLink.item ? backLink.item.promptOpen === true : false

  function switchTo(toplevel) {
    if (toplevel) toplevel.activate()
    dismiss()
  }

  function goHome() {
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = \"empty\" })"])
    // ...and the home screens (omamobile.home) back on their home page.
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "omamobile.home", "goHome", ""])
    dismiss()
  }

  // Clear all: ask every window to close (the Wayland foreign-toplevel
  // close, which Hyprland turns into the app's own close request), then go
  // back to whatever is left, as Android does. A window still open a couple
  // of seconds later gets the same request again through Hyprland, by its
  // address; an app that asks about unsaved work keeps asking.
  function closeAll() {
    confirmClear = false
    var list = ToplevelManager.toplevels.values.slice()
    var pending = []
    for (var i = 0; i < list.length; i++) pending.push({ toplevel: list[i], address: addressOf(list[i]) })
    console.log("omamobile-switcher: clear all, closing " + list.length + (list.length === 1 ? " window" : " windows"))
    // The cards' live copies stop now; the windows are asked a moment later
    // (see the card's ScreencopyView).
    closingAll = true
    clearAllPending = pending
    clearAllSend.restart()
  }

  property var clearAllPending: []
  property bool closingAll: false

  Timer {
    id: clearAllSend
    interval: 120
    onTriggered: {
      for (var i = 0; i < root.clearAllPending.length; i++) root.clearAllPending[i].toplevel.close()
      clearAllCheck.restart()
      root.dismiss()
      root.closingAll = false
    }
  }

  Timer {
    id: clearAllCheck
    interval: 2000
    onTriggered: {
      var open = ToplevelManager.toplevels.values
      var left = root.clearAllPending.filter(function(item) { return open.indexOf(item.toplevel) >= 0 })
      root.clearAllPending = []
      if (left.length === 0) return
      console.log("omamobile-switcher: clear all, " + left.length + " still open, closing through Hyprland")
      for (var i = 0; i < left.length; i++) {
        if (left[i].address)
          Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.window.close({ window = \"address:" + left[i].address + "\" })"])
      }
    }
  }

  // Clear all closes every app, unsaved work included, so it takes two taps:
  // the first turns it into "Close N apps?", which disarms after a few
  // seconds or when the switcher closes. Both taps must reach the button
  // alone: see the bottom actions' TapHandler.
  property bool confirmClear: false

  function clearAll() {
    if (!confirmClear) {
      confirmClear = true
      disarmClear.restart()
      return
    }
    closeAll()
  }

  Timer {
    id: disarmClear
    interval: 4000
    onTriggered: root.confirmClear = false
  }

  // ---------------------------------------------------------------- hold actions

  // The window whose actions are open, and which page: "menu" or "pick"
  // (the apps it can share a screen with).
  property var actionTarget: null
  property string actionPage: "menu"
  readonly property bool actionsOpen: actionTarget !== null && windows.indexOf(actionTarget) >= 0

  // Hyprland's view of a Wayland toplevel: its address and workspace. By the
  // toplevel mapping when Hyprland offers it, else by class and title.
  function hyprlandFor(toplevel) {
    if (!toplevel) return null
    var list = Hyprland.toplevels.values
    var fallback = null
    for (var i = 0; i < list.length; i++) {
      const candidate = list[i]
      if (candidate.wayland === toplevel) return candidate
      const ipc = candidate.lastIpcObject || ({})
      if (!fallback && candidate.title === toplevel.title && ipc["class"] === toplevel.appId) fallback = candidate
    }
    return fallback
  }

  function addressOf(toplevel) {
    var hypr = hyprlandFor(toplevel)
    return hypr && hypr.address ? String(hypr.address) : ""
  }

  function workspaceOf(toplevel) {
    var hypr = hyprlandFor(toplevel)
    return hypr && hypr.workspace ? hypr.workspace.id : null
  }

  // Other open windows on the same screen.
  function screenMates(toplevel) {
    var ws = workspaceOf(toplevel)
    if (ws === null || ws === undefined) return []
    return windows.filter(function(other) { return other !== toplevel && workspaceOf(other) === ws })
  }

  // Windows on other screens, which this one can join.
  function partners(toplevel) {
    var ws = workspaceOf(toplevel)
    return windows.filter(function(other) {
      return other !== toplevel && (ws === null || ws === undefined || workspaceOf(other) !== ws)
    })
  }

  function openActions(toplevel) {
    if (!toplevel) return
    Hyprland.refreshToplevels()
    actionPage = "menu"
    actionTarget = toplevel
  }

  function closeActions() {
    actionTarget = null
    actionPage = "menu"
  }

  // This window onto other's screen: omamobile-launch moves it there by
  // address and tiles the two.
  function showWith(toplevel, other) {
    var a = addressOf(toplevel)
    var b = addressOf(other)
    if (a && b) Quickshell.execDetached(["omamobile-launch", "show-with", a, b])
    closeActions()
    dismiss()
  }

  function moveToOwnScreen(toplevel) {
    var a = addressOf(toplevel)
    if (a) Quickshell.execDetached(["omamobile-launch", "own-screen", a])
    closeActions()
    dismiss()
  }

  // The app's name: its desktop entry's, else the window's title, else its
  // class. Re-evaluated when the desktop entries change.
  function appName(toplevel) {
    if (!toplevel) return ""
    return SwitcherModel.appName(toplevel.appId, toplevel.title, DesktopEntries.applications.values || [])
  }

  function windowLabel(toplevel) {
    return appName(toplevel)
  }

  readonly property color foreground: Commons.Color.menu.text
  readonly property int touch: Math.max(56, Style.space(56))

  PanelWindow {
    id: overlay

    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "omamobile-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    onVisibleChanged: if (visible) cards.centreOn(0)

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.background
      opacity: 0.94
    }

    // Tapping empty space goes back to whatever was on screen.
    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    Item {
      anchors.fill: parent
      focus: root.opened
      Keys.onEscapePressed: root.back()
    }

    Text {
      anchors.centerIn: parent
      visible: root.windows.length === 0
      textFormat: Text.PlainText
      text: "No recent apps"
      color: Qt.darker(root.foreground, 1.4)
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
    }

    ListView {
      id: cards

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: -Style.space(24)
      height: Math.round(parent.height * 0.68)

      orientation: ListView.Horizontal
      spacing: Style.space(18)
      // Room either side, so the first and the last card can sit centred.
      leftMargin: Math.max(0, (width - cardWidth) / 2)
      rightMargin: leftMargin
      boundsBehavior: Flickable.StopAtBounds
      // The view never moves by itself: the finger moves it, and glide()
      // takes it to a centred card when the finger lets go.
      highlightFollowsCurrentItem: false
      // Every card is made, and its picture taken, as the view opens: a
      // card first made as it slid into view took its picture mid-glide,
      // which showed as a stutter at the end of a swipe.
      cacheBuffer: Math.round(pitch * 12)
      model: root.windows

      // One move from the finger's release to a centred card. The list's own
      // flick coasted to a stop and then slid the nearest card to the centre
      // in a second, separate move (SnapToItem in a strictly enforced
      // range), and the join between the two showed as a hitch. Here the
      // card the throw would reach is chosen at the release, and one
      // ease-out starting at the finger's speed carries the view there.
      readonly property real pitch: cardWidth + spacing
      // How far a throw carries, in seconds of its speed at the release.
      readonly property real carry: 0.18
      function contentXFor(index) { return index * pitch - leftMargin + originX }
      function glide(velocity) {
        if (count === 0) return
        var here = (contentX - originX + leftMargin) / pitch
        var i = Math.max(0, Math.min(count - 1, Math.round(here + velocity * carry / pitch)))
        var to = contentXFor(i)
        var distance = to - contentX
        // An ease-out cubic starts at three times its mean speed: this
        // length starts it at the finger's own speed, within limits.
        var ms = Math.abs(velocity) > 1 && distance * velocity > 0 ? 3000 * Math.abs(distance / velocity) : 260
        settle.duration = Math.max(180, Math.min(460, Math.round(ms)))
        settle.to = to
        currentIndex = i
        keep()
        settle.restart()
      }
      NumberAnimation {
        id: settle
        target: cards
        property: "contentX"
        easing.type: Easing.OutCubic
      }
      // The finger's speed as it lets go: over the drag's last moves, at
      // most 90 ms of them. (The list's own horizontalVelocity read anything
      // from 1300 to 3600 px/s for the same 1560 px/s drag.) A finger that
      // rested before lifting threw nothing.
      property var trail: []
      property var clock: Date.now     // test/switcher-touch puts its own here
      onContentXChanged: {
        if (!dragging) return
        var now = clock()
        trail.push([now, contentX])
        while (trail.length > 2 && now - trail[0][0] > 90) trail.shift()
      }
      function throwSpeed() {
        if (trail.length < 2) return 0
        var first = trail[0], last = trail[trail.length - 1]
        var seconds = (last[0] - first[0]) / 1000
        if (seconds < 0.012 || clock() - last[0] > 80) return 0
        return (last[1] - first[1]) / seconds
      }
      // The list's own flick is off: it starts after dragging ends, and
      // would move the view against the glide.
      maximumFlickVelocity: 0
      onFlickStarted: cancelFlick()
      onDraggingChanged: {
        if (dragging) { settle.stop(); trail = []; return }
        glide(throwSpeed())
      }
      // A finger put down on a moving list stops it there.
      TapHandler {
        gesturePolicy: TapHandler.DragThreshold
        onPressedChanged: if (pressed) settle.stop()
      }

      // A card is always centred, its neighbours peeking in at the sides: a
      // swipe ends on the nearest card (SnapToItem in the strictly enforced
      // centre range), and the newest card is centred when recent apps open.
      // Centring runs again once the window has its size (a layer surface is
      // sized after it is shown, and a range worked out from width 0 left
      // the first card cut off at the left edge) and when the window list
      // changes under the view.
      function centreOn(index) {
        if (count === 0) return
        var i = Math.max(0, Math.min(count - 1, index))
        settle.stop()
        currentIndex = i
        positionViewAtIndex(i, ListView.Center)
        keep()
      }

      // The card the user is on, by its window and by its place.
      // root.windows is a new array whenever a window opens or closes, and a
      // new model puts currentIndex back to 0: closing a card jumped back to
      // the newest one. Come back to the same window, or, when that window
      // is the one that closed, to the card that took its place.
      property var keptWindow: null
      property int keptIndex: 0
      function keep() {
        keptIndex = currentIndex
        keptWindow = root.windows[currentIndex] || null
      }
      function restore() {
        var i = keptWindow ? root.windows.indexOf(keptWindow) : -1
        centreOn(i >= 0 ? i : keptIndex)
      }
      onWidthChanged: Qt.callLater(cards.restore)
      onCountChanged: Qt.callLater(cards.restore)
      onModelChanged: Qt.callLater(cards.restore)

      // 72% of the width upright; on its side, no wider than the screen's
      // shape gives the card's height (the title sits above the card).
      readonly property real previewAspect: overlay.height > 0 ? overlay.width / overlay.height : 1
      readonly property int cardWidth: overlay.width > overlay.height
        ? Math.round(Math.min(width * 0.72, (height - Style.font.body * 1.4 - Style.space(8)) * previewAspect))
        : Math.round(width * 0.72)

      delegate: Item {
        id: slot
        required property var modelData
        required property int index

        width: cards.cardWidth
        height: cards.height

        // Hyprland fails a capture now and then, most often while its window
        // changes size (the keyboard closing as recent apps open), and
        // Quickshell then just ends it ("Ending recording due to screencopy
        // failure"): no frame, and no stopped signal either, which 0.3.2
        // declares but never emits. So a card still without a frame a second
        // on starts its capture again, three times at most while recent apps
        // are open.
        property bool resting: false
        property int retries: 0
        Timer {
          interval: 1000
          repeat: true
          running: root.opened && !capture.hasContent && slot.retries < 3
          onTriggered: {
            slot.retries++
            slot.startAgain()
          }
        }
        function startAgain() {
          resting = true                       // the capture drops its context
          resting = false                      // and makes a new one
        }
        Connections {
          target: root
          function onOpenedChanged() { slot.retries = 0; slot.resting = false }
          // The picture on the card stays until the new one is there.
          function onRetake() {
            if (capture.hasContent) capture.captureFrame()
            else slot.startAgain()
          }
          function onRetaken() { slot.keepStill() }
        }

        // The picture's width over its height: the capture's, else the
        // still's, else the last one this card had, else the screen's.
        property real shape: cards.previewAspect
        readonly property real pictureShape: capture.hasContent
          ? SwitcherModel.shapeOf(capture.sourceSize.width, capture.sourceSize.height)
          : still.visible ? SwitcherModel.shapeOf(still.implicitWidth, still.implicitHeight) : 0
        onPictureShapeChanged: if (pictureShape > 0) shape = pictureShape
        readonly property var cardSize: SwitcherModel.cardSize(shape, width,
          height - title.height - Style.space(8), card.border.width)

        // The capture's frame as this window's still, at about the card's
        // logical size in pixels. grabToImage renders targetSize times the
        // window's pixel ratio (Qt 6.12), so the target is the logical size
        // divided by the screen's ratio. A still is an uncompressed image at 4
        // bytes a pixel, kept until its window closes. Measured on a Pixel 9a,
        // where the card's picture is 288x590, the screen's ratio is 3 and the
        // window draws at 2.67: a still of 256x525 pixels, 0.5 MB. Grabbed at
        // the card's size times the ratio it came out 2304x4720, 43.5 MB a
        // window, and nine windows added about 400 MB to the shell.
        // It shows for about a second, until the capture has a frame again.
        function keepStill() {
          if (!capture.hasContent || capture.width <= 0 || capture.height <= 0) return
          var w = slot.modelData
          var ratio = Math.max(1, Screen.devicePixelRatio)
          capture.grabToImage(function(result) { root.keepStill(w, result) },
                              Qt.size(Math.max(1, Math.round(capture.width / ratio)),
                                      Math.max(1, Math.round(capture.height / ratio))))
        }

        // The app's name, one line, centred over the card.
        Text {
          id: title
          objectName: "cardTitle"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: card.top
          anchors.bottomMargin: Style.space(8)
          opacity: card.opacity
          textFormat: Text.PlainText
          text: root.appName(slot.modelData)
          horizontalAlignment: Text.AlignHCenter
          maximumLineCount: 1
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          id: card

          objectName: "card"
          width: slot.cardSize.width
          height: slot.cardSize.height
          x: Math.round((slot.width - width) / 2)
          // In the middle of the row, under its title.
          y: Math.round((slot.height + title.height + Style.space(8) - height) / 2) + drag.lift
          radius: Style.cornerRadius
          clip: true
          color: Commons.Color.background
          border.width: 2
          border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
          opacity: 1 - Math.min(0.8, Math.abs(drag.lift) / height)

          // The window's still from an earlier frame, until the capture has one.
          Image {
            id: still
            objectName: "cardStill"
            anchors.fill: parent
            anchors.margins: card.border.width
            visible: !capture.hasContent && status === Image.Ready
            source: root.stillUrl(slot.modelData)
            cache: false
          }

          ScreencopyView {
            id: capture
            objectName: "cardCapture"
            anchors.fill: parent
            anchors.margins: card.border.width
            // No live copy of a window that is about to be closed: with the copy
            // still running, the compositor ended it with the window and the
            // shell's next request was a protocol error, which took the whole
            // shell down (it restarted, home screen and all). `resting` drops
            // the source for a moment to start a failed capture again.
            captureSource: root.opened && !slot.resting && !root.closingAll && !card.closing ? slot.modelData : null
            // A still picture, taken as recent apps open: a live copy of
            // every window made the cards stutter under the finger (the
            // compositor redraws each window for each frame of the copy),
            // and iOS's and Android's cards are stills too.
            live: false
            onHasContentChanged: if (hasContent) Qt.callLater(slot.keepStill)
          }

          // Tap to switch; hold for "Show with…" and "Move to its own screen".
          TapHandler {
            onTapped: root.switchTo(slot.modelData)
            onLongPressed: root.openActions(slot.modelData)
          }

          // Flick up to close; anything shorter springs back.
          DragHandler {
            id: drag
            target: null
            xAxis.enabled: false
            property real lift: 0
            onActiveTranslationChanged: lift = Math.min(0, activeTranslation.y)
            onActiveChanged: {
              if (active) return
              if (lift < -card.height * 0.25) {
                closeOut.start()
              } else {
                springBack.start()
              }
            }
          }

          NumberAnimation {
            id: springBack
            target: drag; property: "lift"; to: 0
            duration: Style.duration(160); easing.type: Easing.OutCubic
          }

          // The card's copy stops first and the window is asked to close after
          // the card has flown off, 160 ms later. A window that stays (an app
          // asking about unsaved work) gets its copy back.
          property bool closing: false
          SequentialAnimation {
            id: closeOut
            ScriptAction { script: card.closing = true }
            NumberAnimation { target: drag; property: "lift"; to: -card.height * 1.2; duration: Style.duration(160); easing.type: Easing.InCubic }
            ScriptAction { script: { slot.modelData.close(); drag.lift = 0; stillThere.restart() } }
          }
          Timer {
            id: stillThere
            interval: 1500
            onTriggered: card.closing = false
          }
        }
      }
    }

    // Bottom actions: clear everything (urgent colour, two taps), or go
    // home. Set well apart, so a near miss on Home doesn't arm Clear all.
    //
    // The band they sit in is the switcher's own: it swallows touches, so a
    // tap on or between the buttons never reaches the tap-to-dismiss area
    // underneath. That area is a MouseArea filling the window, and a touch
    // tap reached it as well as the button's TapHandler (a DragThreshold
    // TapHandler only grabs passively, so the press went on down; with a
    // mouse it doesn't). The MouseArea fired first: dismiss() closed the
    // switcher and disarmed Clear all, and the TapHandler then armed it
    // again instead of closing anything. Hyprland saw the switcher close and
    // the app take the focus back, and no window close.
    Item {
      id: actionBand
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: actionRow.height + Style.space(28) * 2
      z: 1

      MouseArea { anchors.fill: parent }
    }

    Row {
      id: actionRow
      z: 2
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(28)
      spacing: Style.space(40)

      Repeater {
        // A fixed model: one that read root.windows rebuilt both buttons
        // whenever a window opened or closed, under a finger too.
        model: [
          { label: "Clear all", action: "clear" },
          { label: "Home", action: "home" }
        ]

        delegate: BorderSurface {
          id: bottomButton
          required property var modelData
          readonly property bool danger: modelData.action === "clear"
          readonly property bool armed: danger && root.confirmClear
          // Opaque over the cards, so the pressed fill is tinted onto it.
          readonly property color base: armed ? Commons.Color.urgent
            : danger ? Qt.tint(Commons.Color.background, Util.alpha(Commons.Color.urgent, 0.18))
            : Commons.Color.background
          visible: !danger || root.windows.length > 0
          width: Math.max(root.touch * 2.6, label.implicitWidth + Style.space(32))
          height: root.touch
          radius: Style.cornerRadius
          color: tap.pressed ? Qt.tint(base, Style.pressedFillFor(root.foreground, Commons.Color.accent)) : base

          Text {
            id: label
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: !bottomButton.armed ? bottomButton.modelData.label
              : root.windows.length === 1 ? "Close 1 app?" : "Close " + root.windows.length + " apps?"
            color: bottomButton.armed ? Commons.Color.background
              : bottomButton.danger ? Commons.Color.urgent : root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: bottomButton.armed
          }

          // Exclusive: the press stops here, so nothing under the button
          // sees the tap (a release off the button is no tap).
          TapHandler {
            id: tap
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: bottomButton.modelData.action === "home" ? root.goHome() : root.clearAll()
          }
        }
      }
    }

    // Hold actions: a sheet over the cards. Tapping outside it closes it.
    Item {
      id: actionLayer
      anchors.fill: parent
      visible: root.actionsOpen
      z: 3

      Rectangle {
        anchors.fill: parent
        color: Commons.Color.menu.background
        opacity: 0.6
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.closeActions()
      }

      BorderSurface {
        id: actionCard
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(16)
        anchors.bottomMargin: Style.space(28)
        height: actionColumn.implicitHeight + Style.space(24)
        radius: Style.cornerRadius
        color: Commons.Color.background

        // Swallows taps between the rows, so they don't close the sheet.
        MouseArea { anchors.fill: parent }

        Column {
          id: actionColumn
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(12)
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.actionPage === "pick" ? "Show with…" : root.windowLabel(root.actionTarget)
            elide: Text.ElideRight
            color: Qt.darker(root.foreground, 1.3)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            bottomPadding: Style.space(6)
          }

          // The menu.
          SheetRow {
            visible: root.actionPage === "menu"
            enabled: root.actionsOpen && root.partners(root.actionTarget).length > 0
            text: "Show with…"
            hint: enabled ? "Share the screen with another open app" : "No other app is open"
            onActivated: root.actionPage = "pick"
          }

          SheetRow {
            visible: root.actionPage === "menu" && root.actionsOpen && root.screenMates(root.actionTarget).length > 0
            text: "Move to its own screen"
            hint: "Stop sharing the screen"
            onActivated: root.moveToOwnScreen(root.actionTarget)
          }

          // The apps to share a screen with.
          Repeater {
            model: root.actionPage === "pick" && root.actionsOpen ? root.partners(root.actionTarget) : []

            delegate: SheetRow {
              required property var modelData
              text: root.appName(modelData)
              hint: modelData.title || ""
              onActivated: root.showWith(root.actionTarget, modelData)
            }
          }

          SheetRow {
            text: root.actionPage === "pick" ? "Back" : "Cancel"
            onActivated: {
              if (root.actionPage === "pick") root.actionPage = "menu"
              else root.closeActions()
            }
          }
        }
      }
    }
  }

  // One row of the hold-actions sheet: a label over a hint.
  component SheetRow: Rectangle {
    id: sheetRow

    property string text: ""
    property string hint: ""
    signal activated()

    width: parent ? parent.width : 0
    height: Math.max(root.touch, rowText.implicitHeight + (rowHint.visible ? rowHint.implicitHeight : 0) + Style.space(16))
    radius: Style.cornerRadius
    color: rowTap.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent) : "transparent"
    opacity: enabled ? 1 : 0.45

    Column {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)

      Text {
        id: rowText
        width: parent.width
        textFormat: Text.PlainText
        text: sheetRow.text
        elide: Text.ElideRight
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
      }

      Text {
        id: rowHint
        width: parent.width
        visible: sheetRow.hint.length > 0
        textFormat: Text.PlainText
        text: sheetRow.hint
        elide: Text.ElideRight
        color: Qt.darker(root.foreground, 1.4)
        font.family: Style.font.family
        font.pixelSize: Readable.px(Style.font.caption)
      }
    }

    MouseArea {
      id: rowTap
      anchors.fill: parent
      enabled: sheetRow.enabled
      onClicked: sheetRow.activated()
    }
  }
}
