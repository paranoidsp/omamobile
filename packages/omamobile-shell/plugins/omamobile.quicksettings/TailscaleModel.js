// SPDX-License-Identifier: MIT
// Pure helpers for the Tailscale tile and page, over the JSON line of
// omamobile-tailscale state. Node runs them in test/tailscale-model.js.

function parse(text) {
  var s = null
  try { s = JSON.parse(String(text || "").trim()) } catch (error) {}
  if (!s || typeof s !== "object" || typeof s.state !== "string") return { state: "missing", devices: [], exits: [], exit: "" }
  s.devices = Array.isArray(s.devices) ? s.devices : []
  s.exits = Array.isArray(s.exits) ? s.exits : []
  s.exit = String(s.exit || "")
  return s
}

function usable(s) { return s.state !== "missing" && s.state !== "service" }
// Switched on, connected or not yet.
function switchedOn(s) { return s.state === "on" || s.state === "connecting" }

// The "Tailscale is off" notices (tile-action.sh sends them) that no longer
// say anything: all of them once it is on again, all but the newest while it
// is off. entries: the shade's, newest first.
function oldNotices(entries, now) {
  var mine = entries.filter(function(e) { return e.app === "Tailscale" && e.summary === "Tailscale is off" })
  return now === "on" ? mine : mine.slice(1)
}

// The tile's line. pending: "on" or "off" while a tap is carried out.
function status(s, pending) {
  if (pending === "on") return "Connecting…"
  if (pending === "off") return "Turning off…"
  switch (s.state) {
  case "missing": return "Not installed"
  case "service": return "Not running"
  case "login": return "Sign in"
  case "approval": return "Approval"
  case "connecting": return "Connecting…"
  case "on": return s.exit ? "Through " + s.exit : "On"
  }
  return "Off"
}

// The page's sentence under the switch.
function explain(s, pending) {
  if (pending === "off" || (!pending && s.state === "off"))
    return "Off: your other devices, the home computer too, can't reach this phone."
  switch (pending ? "connecting" : s.state) {
  case "missing": return "Tailscale is not installed."
  case "service": return "Tailscale's service is not running."
  case "login": return "Sign in once, in a terminal: sudo tailscale up"
  case "approval": return "This phone waits for approval in Tailscale's admin console."
  case "connecting": return "Connecting. Without internet it connects as soon as there is some."
  }
  return "Your devices can reach this phone. Switched off, the home computer can't."
}

function deviceStatus(d) { return d.online ? "Online" : d.expired ? "Sign-in expired" : "Offline" }

// "None" first, then the devices that offer it. One that is offline can't be
// chosen, unless it is the one in use.
function exitChoices(s) {
  var out = [{ id: "none", title: "None", detail: "Straight to the internet", selected: s.exit === "", enabled: true }]
  for (var i = 0; i < s.exits.length; i++) {
    var e = s.exits[i]
    out.push({ id: e.ip, title: e.name, detail: e.online ? "All internet traffic goes through it" : e.used ? "Offline: no internet until you choose None" : "Offline",
               selected: !!e.used, enabled: !!e.online || !!e.used })
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = { parse: parse, usable: usable, switchedOn: switchedOn, oldNotices: oldNotices, status: status, explain: explain,
                     deviceStatus: deviceStatus, exitChoices: exitChoices }
}
