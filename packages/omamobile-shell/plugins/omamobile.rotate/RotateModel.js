// SPDX-License-Identifier: MIT
.pragma library

// How long the button stays without a tap.
var SHOWN_MS = 6000

// {from, to} from omamobile-autorotate, both Hyprland transforms; null when it
// isn't an offer.
function parse(json) {
  var o = null
  try { o = JSON.parse(json) } catch (e) { return null }
  if (!o || [0, 1, 3].indexOf(o.from) < 0 || [0, 1, 3].indexOf(o.to) < 0 || o.from === o.to) return null
  return { from: o.from, to: o.to }
}

// Where the button goes in the picture as it is now, and how its sign is
// turned: at the bottom right and upright as the person holding the phone
// sees it.
function place(offer) {
  switch ((offer.to - offer.from + 4) % 4) {
  case 1: return { right: true, bottom: false, angle: -90 }
  case 3: return { right: false, bottom: true, angle: 90 }
  default: return { right: false, bottom: false, angle: 180 }
  }
}

function argv(offer) { return ["omamobile-autorotate", "turn", String(offer.to)] }
