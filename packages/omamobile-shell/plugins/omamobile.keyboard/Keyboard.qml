// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import "KeyboardModel.js" as KeyboardModel

// The on-screen keyboard's show and hide calls, for the rest of the shell:
// squeekboard's sm.puri.OSK0 SetVisible, with its visibility from
// bin/omamobile-osk-watch (squeekboard's Visible on the session bus).
//
// It draws nothing. The controls live on the home pill (omamobile.launcher):
// while the keyboard is up over an app, the pill sits in a strip of its own
// under the keyboard, and a double tap on the pill shows or hides it (since
// 0.2.61 the strip is just the pill, as on Android). The launcher reaches
// these through IPC (`hideKeyboard`, `toggleKeyboard`), as plugins reach each
// other here.
//
// This plugin used to draw a floating "hide keyboard" button just above the
// keyboard's top-left corner (a layer-shell window, bottom-left, normal
// exclusion). Wherever it sat, it covered something in the app: at the right,
// Send and Next; at the left, a terminal's input line. The strip under the
// keyboard covers nothing. (A hide key inside squeekboard's layouts would
// cover nothing either, but the text layouts are squeekboard's own, one per
// language; overriding them means carrying and updating copies of all of
// them.) Since 0.2.61 the US English and terminal layouts we carry
// (squeekboard/keyboards/) have a Hide key in their action row, which
// hypr/phone.lua binds to hideKeyboard; other languages have the double tap.
//
// The one thing it draws, only when asked: the language sheet (since 0.2.65).
// squeekboard's globe key opened squeekboard's own GTK popover, mouse-sized,
// sticking out above the keyboard's surface where taps didn't land. Every
// layout we carry now sends XF86MediaLanguageMenu from the globe instead
// (squeekboard/generate), and hypr/phone.lua binds it to `languages` here: a
// bottom sheet (LanguageWindow.qml, LanguageSheet.qml) with a row per
// language. bin/omamobile-keyboard-languages lists and switches them through
// org.gnome.desktop.input-sources, as squeekboard's popover does.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  // Nothing to summon: it follows the keyboard.
  function open(payloadJson) {
    Qt.callLater(function() {
      if (root.shell && typeof root.shell.hide === "function") root.shell.hide((root.manifest && root.manifest.id) || "omamobile.keyboard")
    })
  }
  function close() {}

  // `shell call omamobile.keyboard state ''`
  function state() {
    return JSON.stringify({ keyboard: oskOpen, watcher: launcher ? launcher.oskWatchRunning === true : oskWatch.running, shownByHand: shownByHand, home: homeOnScreen,
                            languages: languagesOpen, listing: listing })
  }

  // ------------------------------------------------------- the language sheet

  // `shell call omamobile.keyboard languages ''`: the keyboard's globe key
  // (hypr/phone.lua). Opens once the list is read, so the sheet comes up
  // with its rows; a second call while it is open closes it.
  function languages() {
    if (languagesOpen) { closeLanguages(); return "closing" }
    languagesWanted = true
    refreshLanguages()
    return "opening"
  }
  // `shell call omamobile.keyboard closeLanguages ''`
  function closeLanguages() {
    languagesWanted = false
    languagesOpen = false
    return "ok"
  }
  // `shell call omamobile.keyboard pickLanguage 'de'`: switch (adding it when
  // it isn't on the list) and close.
  function pickLanguage(name) {
    var n = String(name || "")
    if (n === "") return "no layout"
    change(["set", n], false)
    closeLanguages()
    return "ok"
  }
  // `shell call omamobile.keyboard removeLanguage 'de'`: take it off the
  // list; the sheet stays open with the new list.
  function removeLanguage(name) {
    var n = String(name || "")
    if (n === "") return "no layout"
    change(["remove", n], true)
    return "ok"
  }

  property bool languagesWanted: false
  property bool languagesOpen: false
  property var listing: null
  property bool relistAfterChange: false

  function refreshLanguages() {
    if (!languagesList.running) languagesList.running = true
  }
  function change(args, relist) {
    if (languagesChange.running) return
    relistAfterChange = relist
    languagesChange.command = ["omamobile-keyboard-languages"].concat(args)
    languagesChange.running = true
  }

  Process {
    id: languagesList
    command: ["omamobile-keyboard-languages", "list"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.listing = KeyboardModel.parseListing(text)
        if (!root.listing) console.warn("omamobile.keyboard: omamobile-keyboard-languages list gave no listing")
        if (root.languagesWanted) root.languagesOpen = true
      }
    }
  }

  Process {
    id: languagesChange
    onExited: function(code) {
      if (code !== 0) console.warn("omamobile.keyboard: " + languagesChange.command.join(" ") + " failed (" + code + ")")
      if (root.relistAfterChange && root.languagesOpen) root.refreshLanguages()
    }
  }

  // Back (omamobile.back's BackLink.js): the language sheet goes back a page
  // or closes. It sits on the keyboard, so it is asked before the keyboard.
  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "keyboard languages"
      item.tier = "on-keyboard"
      item.handler = function() { if (!languageWindow.back()) root.closeLanguages() }
      item.active = Qt.binding(function() { return root.languagesOpen })
    }
  }

  LanguageWindow {
    id: languageWindow
    opened: root.languagesOpen
    listing: root.listing
    onPicked: function(name) { root.pickLanguage(name) }
    onRemoved: function(name) { root.removeLanguage(name) }
    onDismissed: root.closeLanguages()
  }

  // `shell call omamobile.keyboard hideKeyboard ''` / `showKeyboard ''` /
  // `toggleKeyboard ''` (not show/hide: the IPC command line takes `show`
  // for itself)
  function hideKeyboard() { setVisible(false); return "ok" }
  function showKeyboard() { setVisible(true); return "ok" }
  // A text field asks (a tap on it after the Hide key): not a keyboard shown
  // by hand, so it is not put away for the home screen under the drawer.
  function showForField() { setVisible(true); shownByHand = false; return "ok" }
  function toggleKeyboard() {
    var show = KeyboardModel.toggleTarget(oskOpen, lastRequest, Date.now() - lastRequestAt)
    setVisible(show)
    return show ? "showing" : "hiding"
  }

  // The last show or hide asked for, and when (KeyboardModel.toggleTarget).
  property var lastRequest: null
  property real lastRequestAt: 0

  function setVisible(visible) {
    lastRequest = visible
    lastRequestAt = Date.now()
    shownByHand = visible
    shownFor = visible ? ToplevelManager.activeToplevel || lastWindow : null
    if (visible) shownAgainAt = []
    send(visible)
  }
  function send(visible) {
    Quickshell.execDetached(["busctl", "--user", "call", "sm.puri.OSK0", "/sm/puri/OSK0",
                             "sm.puri.OSK0", "SetVisible", "b", visible ? "true" : "false"])
  }

  // Reuse the launcher's single omamobile-osk-watch process when loaded
  // in the full shell; wait briefly for DrawerLinkClient and Launcher to
  // publish before falling back (unless DrawerLinkClient fails to load).
  Loader {
    id: drawerLink
    source: Qt.resolvedUrl("../omamobile.launcher/DrawerLinkClient.qml")
  }
  readonly property var launcher: drawerLink.item ? drawerLink.item.drawer : null
  property bool localOskOpen: false
  property bool oskWatchCooldown: false
  property bool oskWatchGraceDone: false
  readonly property bool oskWatchNeeded: !root.launcher && !root.oskWatchCooldown
    && (root.oskWatchGraceDone || drawerLink.status === Loader.Error)
  readonly property bool oskOpen: launcher ? launcher.oskOpen === true : localOskOpen
  onLauncherChanged: {
    if (launcher) {
      localOskOpen = false
      oskWatchGraceDone = false
    }
  }

  // Back puts the keyboard away before anything else, as on Android: while
  // it is up, the back gesture hides it and sends nothing to the app; the
  // next Back does what it would have done. Through squeekboard's own
  // SetVisible (hideKeyboard), never the screen-keyboard-enabled setting,
  // which turns the keyboard off. Without the watcher (oskOpen stays false)
  // Back goes on as before.
  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "keyboard"
      item.tier = "keyboard"
      item.handler = function() { root.hideKeyboard() }
      item.active = Qt.binding(function() { return root.oskOpen })
    }
  }

  // A keyboard this plugin showed (KeyboardModel.js has why it matters) is
  // put away when the home screen comes up, as a text field's keyboard is.
  property bool shownByHand: false
  // The window it was asked for in, and when it had to be shown again there
  // (KeyboardModel.holds).
  property var shownFor: null
  property var shownAgainAt: []
  // Asked first: a keyboard shown by hand isn't for the lock screen.
  Process {
    id: holdCheck
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var now = Date.now()
        if (String(text).trim() === "true") { root.shownByHand = false; return }
        if (!KeyboardModel.holds(root.shownByHand, root.oskOpen, root.homeOnScreen, root.shownAgainAt, now)) return
        root.shownAgainAt = root.shownAgainAt.concat([now])
        root.send(true)
      }
    }
  }
  // A window that takes the whole screen comes to lie over a keyboard that is
  // up: nobody sees it, and Back would put it away first and seem to do
  // nothing. It goes, and one asked for by hand comes again, over the window.
  readonly property bool fullscreenOnScreen: !!launcher && launcher.fullscreenOnScreen === true
  onFullscreenOnScreenChanged: if (fullscreenOnScreen && oskOpen) send(false)
  readonly property bool homeOnScreen: KeyboardModel.homeOnScreen(Hyprland.focusedWorkspace)
  function checkHome() {
    if (!KeyboardModel.shouldHide(shownByHand, oskOpen, homeOnScreen)) return
    console.log("omamobile.keyboard: home screen up, hiding the keyboard shown by hand")
    setVisible(false)
  }
  onOskOpenChanged: {
    if (!oskOpen && shownByHand && !holdCheck.running) holdCheck.running = true
    checkHome()
  }
  // Any keyboard still up as the home screen comes up goes too
  // (KeyboardModel.js has why): the application under it may have kept its
  // text field.
  property bool wasHome: false
  // The window whose keyboard went that way. Its text field never noticed, so
  // back in it neither squeekboard nor a tap would bring the keyboard again:
  // it is shown here (KeyboardModel.showAgain), if this is the next window.
  property var hiddenFor: null
  property var lastWindow: null
  function windowInFront(toplevel) {
    if (!toplevel) return
    if (shownByHand && KeyboardModel.leftApp(shownFor, toplevel)) {
      console.log("omamobile.keyboard: another app in front, the keyboard shown by hand goes")
      setVisible(false)
    }
    if (KeyboardModel.showAgain(hiddenFor, toplevel, oskOpen)) {
      console.log("omamobile.keyboard: back in the app it was up for, showing the keyboard")
      setVisible(true)
      shownByHand = false
    }
    hiddenFor = null
    lastWindow = toplevel
  }
  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() { root.windowInFront(ToplevelManager.activeToplevel) }
  }
  onHomeOnScreenChanged: {
    if (KeyboardModel.hideAsHomeComesUp(wasHome, homeOnScreen, oskOpen)) {
      console.log("omamobile.keyboard: home screen up, hiding the keyboard")
      hiddenFor = shownByHand ? null : lastWindow
      setVisible(false)
    }
    wasHome = homeOnScreen
    checkHome()
    // Down already as home came up: nothing to hold any more. Not one that was
    // asked for this moment and isn't up yet: checkHome puts that away.
    if (homeOnScreen && !oskOpen && Date.now() - lastRequestAt > KeyboardModel.TOGGLE_SETTLE_MS) shownByHand = false
  }

  Timer {
    id: oskWatchGrace
    interval: 15000
    running: !root.launcher && !root.oskWatchGraceDone && drawerLink.status !== Loader.Error
    onTriggered: root.oskWatchGraceDone = true
  }

  Process {
    id: oskWatch
    command: ["omamobile-osk-watch"]
    running: root.oskWatchNeeded
    stdout: SplitParser {
      onRead: function(line) {
        var words = String(line).trim().split(" ")
        if (words[0] === "visible") root.localOskOpen = words[1] === "true"
      }
    }
    onExited: {
      if (root.launcher) return
      root.localOskOpen = false
      root.oskWatchCooldown = true
      restart.restart()
    }
  }

  Timer {
    id: restart
    interval: 3000
    onTriggered: root.oskWatchCooldown = false
  }
}
