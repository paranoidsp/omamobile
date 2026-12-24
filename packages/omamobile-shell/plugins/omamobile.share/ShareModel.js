// SPDX-License-Identifier: MIT
// What the share sheet shows and what a tap runs, free of QML so that
// test/share-model.js runs it under Node.

// The sheet's part of omamobile-share's job file, checked; null when it is
// unusable or isn't the job `id`.
function parseRequest(json, id) {
  var v
  try { v = JSON.parse(String(json || "")).sheet } catch (e) { return null }
  if (!v || typeof v !== "object" || !/^[0-9a-f]{16}$/.test(String(v.id)) || String(v.id) !== String(id)) return null
  var computers = []
  var list = Array.isArray(v.computers) ? v.computers : []
  for (var i = 0; i < list.length; i++) {
    var c = list[i] || {}
    if (/^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(String(c.to)) && typeof c.name === "string" && c.name !== "")
      computers.push({ name: c.name, to: String(c.to) })
  }
  return {
    id: String(v.id),
    title: typeof v.title === "string" ? v.title : "",
    picture: typeof v.picture === "string" ? v.picture : "",
    copy: v.copy === "text" || v.copy === "picture" ? v.copy : "",
    computers: computers,
    message: v.message === true,
    nearby: v.nearby === true,
    place: v.place === true,
    read: v.read === true,
    qr: v.qr === true,
    code: v.code === true,
    link: typeof v.link === "string" && /^[A-Za-z0-9._:-]+$/.test(v.link) ? v.link : ""
  }
}

// The rows, top to bottom. Every row that sends names its receiver.
function rows(r) {
  if (!r) return []
  var out = []
  if (r.code) {
    if (r.link) out.push({ action: "open", glyph: "󰖟", label: "Open link", detail: "Leads to " + r.link })
    out.push({ action: "copy", glyph: "󰆏", label: "Copy", detail: "The clipboard page doesn't keep it" })
    return out
  }
  if (r.copy) out.push({ action: "copy", glyph: "󰆏", label: r.copy === "picture" ? "Copy picture" : "Copy", detail: r.copy === "picture" ? "To paste in a chat" : "" })
  for (var i = 0; i < r.computers.length; i++)
    out.push({ action: "send", glyph: "󰟀", label: "Send to " + r.computers[i].name, detail: "Your own device, to its Downloads", to: r.computers[i].to })
  if (r.message) out.push({ action: "message", glyph: "󰍩", label: "Message", detail: "Choose the person next" })
  if (r.nearby) out.push({ action: "nearby", glyph: "󰒗", label: "Nearby device", detail: "Choose the device next, in LocalSend" })
  if (r.read) out.push({ action: "read", glyph: "󰴑", label: "Copy text", detail: "Read on this phone, from the picture" })
  if (r.qr) out.push({ action: "qr", glyph: "󰐲", label: "Open QR code", detail: "Shows first what is in it" })
  return out
}

function argv(id, row, keepPlace) {
  var out = ["omamobile-share", "do", id, row.action]
  if (row.to) out.push("--to", row.to)
  if (keepPlace && row.action === "nearby") out.push("--keep-place")
  return out
}

// The line about the location in photos and videos; "" when there are none.
function placeText(r, keepPlace) {
  if (!r || !r.place) return ""
  if (!r.nearby) return "Location and camera details are removed, except for your own devices."
  return keepPlace ? "Nearby: location and camera details stay in. Tap to remove them."
    : "Location and camera details are removed, except for your own devices. Tap to keep them for Nearby."
}

if (typeof module !== "undefined") module.exports = { parseRequest: parseRequest, rows: rows, argv: argv, placeText: placeText }
