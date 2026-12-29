// SPDX-License-Identifier: MIT
// The back gesture's pure parts, shared by Back.qml and test/back-model.js
// (through the module.exports at the end).

// Escape to whatever has the keyboard focus: an app's window or a focused
// shell surface (a sheet, the drawer). Hyprland 0.56's Lua dispatcher, as
// Omarchy's own clipboard bindings send keys (default/hypr/bindings/
// clipboard.lua): no window target, so focused layer surfaces get it too, and
// a key down then a key up 50 ms later, because send_shortcut sometimes left
// the synthetic key held. One sh, so the up can't overtake the down.
// The key goes by its code (9: Escape, evdev's KEY_ESC + 8), not its name:
// Hyprland 0.57 answers a name with "send_key_state: key not found" (Pixel 7
// Pro and 9a, 2026-11-10), so the gesture armed, ticked and sent nothing. A
// code doesn't depend on the keyboard layout either.
var ESCAPE_DOWN = 'hl.dsp.send_key_state({ mods = "", key = "code:9", state = "down" })'
var ESCAPE_UP = 'hl.dsp.send_key_state({ mods = "", key = "code:9", state = "up" })'
// But the key itself goes through a virtual keyboard (wtype) when there is
// one: Hyprland answers the dispatches above with "ok" and the focused app
// never sees the key. On the Pixel 7 Pro (2026-11-10, hyprland 0.57.0-3.2)
// Settings on its About page stayed put for send_key_state by code, by the
// name "Esc", with the window named, and for send_shortcut, and went back at
// once for `wtype -k Escape`. A virtual keyboard's key goes wherever the
// keyboard focus is, a focused shell sheet included, as a real key would.
// The dispatches stay as the fallback on a phone without wtype.
//
// A terminal gets no Escape at all: there it is a key programs use (an
// editor's modes, and two in a row is the shell's "complete", which on an
// empty line asks to list every command: Pixel 7 Pro, 2026-11-10), it never
// means "back", and a terminal has no levels, so it is always at its top
// level and Back goes home (omamobile-home). The keyboard's own Esc key is
// there for the key. Matched by the focused window's class, exactly.
var TERMINALS = ["foot", "footclient", "Alacritty", "kitty", "com.mitchellh.ghostty", "org.omarchy.terminal"]
function isTerminal(windowClass) {
  return TERMINALS.indexOf(String(windowClass || "")) >= 0
}
// A browser gets Alt+Left, its own key for the page before: a page doesn't go
// back on Escape, so Back did nothing on the web. Web apps are windows of the
// browser too (chrome-web.whatsapp.com__-Default). With a video on the whole
// window it is Escape after all, which leaves the video (LEAVE_FULLSCREEN). WhatsApp Web's app
// keeps Escape: it has no page before, and Escape closes the chat. The same families as
// bin/omamobile-longpress-menu, and Firefox. (Idea: latentoperator.)
var BROWSERS = /^(?![a-z]+-web\.whatsapp\.com_)(?:(?:google-)?chrome(?:-stable)?|chromium(?:-browser)?|org\.chromium\.Chromium|com\.google\.Chrome|brave-browser|com\.brave\.Browser|vivaldi(?:-stable)?|microsoft-edge(?:-stable)?|thorium-browser|firefox|org\.mozilla\.firefox|(?:chrome|chromium|brave|vivaldi|msedge|thorium)-.+-(?:Default|Profile[_ ]\d+))$/
function isBrowser(windowClass) {
  return BROWSERS.test(String(windowClass || ""))
}
// First of all: a sheet over the window. Hyprland's active window stays the app
// underneath while quick settings, the drawer or Omarchy's menu has the
// keyboard, so without this a page went back under the sheet, or a terminal
// went home, and the sheet stayed. Such a layer wants the keyboard while it is
// open, and gets Escape. `hyprctl layers` doesn't say; Lua does (as in
// bin/omamobile-longpress-menu). No answer: as if there were none.
var SHEET_LUA = 'for _,l in ipairs(hl.get_layers()) do if l.mapped and l.layer>=2 and l.keyboard_interactivity~=0 ' +
                'then return "sheet="..l.namespace end end return "none"'
// A window on the whole screen (state 2, with nothing of the shell around it):
// Back always ends that. A page's own full screen (a video) goes on Escape,
// the browser's own (F11) doesn't: Chromium wants Escape held, which no swipe
// can say, and there is no key for F11 on a phone. So Escape first, and if the
// same window still fills the screen 0.3 s later, Hyprland takes the full
// screen away: maximized (1), as every window here. The browser hears of it
// and brings its own bars back, so F11 isn't needed, which would put the full
// screen back if Escape was only slow. Hyprland's word can't do that. A
// terminal gets no Escape here either; its next Back goes home.
var LEAVE_FULLSCREEN = 'hl.dsp.window.fullscreen_state({ internal = 1, client = 1 })'
var ESCAPE_ARGV = ["sh", "-c",
                   'win=; full=; case $(hyprctl repl "$5" 2>/dev/null) in sheet=*) ;; ' +
                   '*) win=$(hyprctl activewindow -j 2>/dev/null) ;; esac; ' +
                   'fills() { printf %s "$1" | jq -r "select(.fullscreen == 2 or .fullscreenClient == 2) | .address // \"?\"" 2>/dev/null; }; ' +
                   'leave() { hyprctl dispatch "$1" >/dev/null; }; ' +
                   'full=$(fills "$win"); ' +
                   'cls=$(printf %s "$win" | jq -r ".class // empty" 2>/dev/null); ' +
                   'if [ -n "$cls" ]; then for t in $3; do if [ "$t" = "$cls" ]; then ' +
                   'if [ -n "$full" ]; then leave "$6"; exit; fi; exec omamobile-home; fi; done; fi; ' +
                   'if command -v wtype >/dev/null 2>&1; then ' +
                   'if [ -z "$full" ] && printf %s "$win" | jq -e --arg b "$4" "(.class // \"\" | test(\$b))" >/dev/null 2>&1; ' +
                   'then exec wtype -M alt -k Left -m alt; fi; wtype -k Escape; ' +
                   'else hyprctl dispatch "$1" >/dev/null; sleep 0.05; hyprctl dispatch "$2" >/dev/null; fi; ' +
                   'if [ -n "$full" ]; then for i in 1 2 3; do sleep 0.1; ' +
                   '[ "$(fills "$(hyprctl activewindow -j 2>/dev/null)")" = "$full" ] || exit 0; done; leave "$6"; fi',
                   "sh", ESCAPE_DOWN, ESCAPE_UP, TERMINALS.join(" "), BROWSERS.source, SHEET_LUA, LEAVE_FULLSCREEN]

// Home, for an app at its top level: Back is phone-wide, so an app goes back
// one level on Escape while it has one, and at its top level runs this
// command (bin/omamobile-home: the empty workspace and the home page, as the
// home pill). The shell can't tell that an app left Escape unused, so the app
// asks. `shell call omamobile.back home ''` runs it too.
var HOME_ARGV = ["omamobile-home"]

// Sheets on the strips' own layer (Overlay) that fill the screen: they are
// mapped later and lie over the strips, so a swipe from the edge never got to
// Back. While one is open a second pair of strips lies over it. Quick settings
// is one too, but its window stays mapped: it says so itself (BackLink.js).
var SHEETS = ["omamobile-switcher", "omamobile-share", "omamobile-access", "omamobile-keyboard-languages",
              "omarchy-menu", "omarchy-clipboard", "omarchy-emojis", "omarchy-image-selector", "omarchy-network-qr", "omarchy-reminders",
              "omarchy-keyboard-panel"]
// The open ones after a Hyprland event ("openlayer", "closelayer").
function sheetsAfter(open, name, data) {
  var ns = String(data || "").trim()
  if ((name !== "openlayer" && name !== "closelayer") || SHEETS.indexOf(ns) < 0) return open
  var next = open.filter(function(o) { return o !== ns })
  if (name === "openlayer") next.push(ns)
  return next
}

// Foreign menus, pickers and password prompts that take Back (Escape) before
// any underlying shell surface in BackLink.js. Password prompts also block
// opening recent apps (omamobile.switcher) while they are on screen.
var PASSWORD_PROMPT_RE = /^(?:omarchy-polkit|.*polkit.*|.*pinentry.*|.*askpass.*|gcr-prompter)$/i
var FOREIGN_SHEETS = ["omarchy-polkit", "omarchy-menu", "omarchy-clipboard", "omarchy-emojis",
                      "omarchy-image-selector", "omarchy-network-qr", "omarchy-reminders",
                      "omarchy-keyboard-panel", "walker", "rofi", "wofi", "fuzzel", "tofi"]
function isPasswordPromptLayer(ns) {
  var s = String(ns || "").trim()
  return s !== "" && PASSWORD_PROMPT_RE.test(s)
}
function isForeignSheet(ns) {
  var s = String(ns || "").trim()
  return s !== "" && (FOREIGN_SHEETS.indexOf(s) >= 0 || isPasswordPromptLayer(s))
}
function foreignAfter(open, name, data) {
  var ns = String(data || "").trim()
  if ((name !== "openlayer" && name !== "closelayer") || !isForeignSheet(ns)) return open
  var next = open.filter(function(o) { return o !== ns })
  if (name === "openlayer") next.push(ns)
  return next
}
function hasPasswordPrompt(open) {
  if (!open) return false
  for (var i = 0; i < open.length; i++) if (isPasswordPromptLayer(open[i])) return true
  return false
}

// A video on the whole screen: the first swipe only says that Back is there,
// a second one within this time (ms) goes back.
var AGAIN = 3000

// How far the finger has to come in from the edge (logical px), and how far
// a swipe may wander along the edge for each pixel it comes in: a mostly
// vertical drag that starts on the strip is not a back.
var THRESHOLD = 56

// 0 at the edge, 1 once a release would go back.
function progress(inward, threshold) {
  var t = threshold > 0 ? threshold : THRESHOLD
  var v = Number(inward) || 0
  return v <= 0 ? 0 : Math.min(1, v / t)
}

// inward: px towards the middle of the screen; across: px along the edge.
function fires(inward, across, threshold) {
  var t = threshold > 0 ? threshold : THRESHOLD
  var i = Number(inward) || 0
  return i >= t && Math.abs(Number(across) || 0) < i
}

// The finger's travel towards the middle, from a drag's x translation.
function inwardFor(rightEdge, translationX) {
  var x = Number(translationX) || 0
  return rightEdge ? -x : x
}

if (typeof module !== "undefined") {
  module.exports = { TERMINALS: TERMINALS, isTerminal: isTerminal, BROWSERS: BROWSERS, isBrowser: isBrowser,
    ESCAPE_DOWN: ESCAPE_DOWN, ESCAPE_UP: ESCAPE_UP, ESCAPE_ARGV: ESCAPE_ARGV, SHEET_LUA: SHEET_LUA, LEAVE_FULLSCREEN: LEAVE_FULLSCREEN, HOME_ARGV: HOME_ARGV, THRESHOLD: THRESHOLD,
    SHEETS: SHEETS, sheetsAfter: sheetsAfter,
    PASSWORD_PROMPT_RE: PASSWORD_PROMPT_RE, FOREIGN_SHEETS: FOREIGN_SHEETS,
    isPasswordPromptLayer: isPasswordPromptLayer, isForeignSheet: isForeignSheet,
    foreignAfter: foreignAfter, hasPasswordPrompt: hasPasswordPrompt,
    AGAIN: AGAIN,
    progress: progress, fires: fires, inwardFor: inwardFor
  }
}
