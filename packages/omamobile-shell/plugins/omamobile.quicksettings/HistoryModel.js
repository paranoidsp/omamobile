// SPDX-License-Identifier: MIT
// Notification history: what NotificationHistory.qml keeps of a notification, for how long, and how its page lists it. Pure functions
// (test/history-kept.js). Times are seconds since 1970, as in Omarchy's store.
//
// The rows come from Omarchy's own notification store (its Store.js), after it has taken one-time codes out and left transient ones
// out. It keeps a row for 24 hours, but not one that was swiped away or cleared from the list: that is what this adds.

var DAY = 86400
var DAYS = [1, 3, 7]
var MAX_ROWS = 500
var MAX_CHARS = 262144      // the whole file
var MAX_TITLE = 300
var MAX_BODY = 2000
// Omarchy's placeholder for a notification with a one-time code (Store.js REDACTED_*).
var CODE_TITLE = "Verification notification"
var CODE_BODY = "[redacted]"
// Before this the clock isn't set yet (a phone that starts without a network).
var CLOCK_SET = 1767225600

function str(value, max) {
  return typeof value === "string" ? value.slice(0, max) : ""
}

function seconds(value) {
  return typeof value === "number" && isFinite(value) && value > 0 ? value : 0
}

// ~/.config/omamobile/notification-history.json, written by omamobile-notification-history. No file: on, one day. A file that can't
// be read is off: the owner may have switched it off.
function config(text) {
  if (!String(text || "").trim()) return { enabled: true, days: 1, since: 0 }
  var v = null
  try { v = JSON.parse(text) } catch (error) {}
  if (!v || typeof v !== "object") return { enabled: false, days: 1, since: 0 }
  return { enabled: v.enabled !== false, days: DAYS.indexOf(v.days) >= 0 ? v.days : 1, since: seconds(v.since) }
}

// Text without markup; lines stay.
function plain(text) {
  return str(text, 32768)
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<[^>]*>/g, "")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
    .replace(/&#39;|&apos;/g, "'").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&")
    .replace(/[ \t\r]+/g, " ").replace(/ ?\n ?/g, "\n").replace(/\n{3,}/g, "\n\n")
    .trim()
}

// What is kept of one of Omarchy's rows, or null: no key or time, nothing to read, transient, or with a one-time code.
// No command, picture or link is kept.
function row(entry) {
  if (!entry || typeof entry !== "object") return null
  var key = str(entry.key, 121), ts = seconds(entry.ts)
  if (!/^[A-Za-z0-9_-]{1,120}$/.test(key) || !ts || entry.transient === true) return null
  if (entry.code || entry.codes || (entry.summary === CODE_TITLE && entry.body === CODE_BODY)) return null
  var out = { key: key, ts: ts, app: str(entry.app, 100), source: str(entry.source, 253), title: plain(entry.summary).slice(0, MAX_TITLE),
              body: plain(entry.body).slice(0, MAX_BODY), glyph: str(entry.glyph, 8), urgent: entry.urgency === 2 }
  return out.title || out.body ? out : null
}

// Newest first, and only what is young enough and fits.
function retain(rows, now, days) {
  var out = [], chars = 0
  var sorted = rows.slice().sort(function(a, b) { return b.ts - a.ts })
  for (var i = 0; i < sorted.length && out.length < MAX_ROWS; i++) {
    var r = sorted[i]
    if (r.ts <= now - days * DAY || (now > CLOCK_SET && r.ts > now + DAY)) continue
    chars += JSON.stringify(r).length + 1
    if (chars > MAX_CHARS) break
    out.push(r)
  }
  return out
}

// `rows` with what is new or changed in `entries`, or null when nothing is. `since`: when the history was last cleared or switched
// on; what came before stays out, though Omarchy's list may still have it.
function merge(rows, entries, now, days, since) {
  var at = {}, out = null
  for (var i = 0; i < rows.length; i++) at[rows[i].key] = i
  for (var j = 0; j < entries.length; j++) {
    var e = entries[j]
    if (!e || !(e.ts > since) || e.ts <= now - days * DAY) continue
    var have = at[e.key]
    if (have !== undefined && (out || rows)[have].ts >= e.ts) continue
    var r = row(e)
    if (!r) continue
    if (!out) out = rows.slice()
    if (have === undefined) { at[r.key] = out.length; out.push(r) } else out[have] = r
  }
  return out ? retain(out, now, days) : null
}

function serialise(rows, since) {
  return JSON.stringify({ version: 1, since: since, rows: rows }) + "\n"
}

// The file, read defensively: every row is held to today's rules again.
function parse(text) {
  var none = { rows: [], since: 0 }, raw = String(text || ""), v = null
  if (!raw.trim() || raw.length > MAX_CHARS * 2) return none
  try { v = JSON.parse(raw) } catch (error) { return none }
  if (!v || typeof v !== "object" || !Array.isArray(v.rows)) return none
  var out = [], seen = {}
  for (var i = 0; i < v.rows.length && out.length < MAX_ROWS; i++) {
    var r = v.rows[i]
    if (!r || typeof r !== "object" || seen[r.key]) continue
    var ok = { key: str(r.key, 120), ts: seconds(r.ts), app: str(r.app, 100), source: str(r.source, 253), title: str(r.title, MAX_TITLE),
               body: str(r.body, MAX_BODY), glyph: str(r.glyph, 8), urgent: r.urgent === true }
    if (!ok.key || !ok.ts || !(ok.title || ok.body)) continue
    seen[ok.key] = true
    out.push(ok)
  }
  return { rows: out, since: seconds(v.since) }
}

// Milliseconds until the oldest row is too old, never sooner than an hour: the file is not worth a wake-up each.
function nextExpiry(rows, now, days) {
  if (!rows.length) return 0
  var left = rows[rows.length - 1].ts + days * DAY - now + 1
  return Math.round(Math.max(3600, Math.min(DAY, left)) * 1000)
}

// ---------------------------------------------------------------- the page

var WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
var MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

function dayLabel(ts, now) {
  var d = new Date(ts * 1000), today = new Date(now * 1000)
  var yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)
  if (d.toDateString() === today.toDateString()) return "Today"
  if (d.toDateString() === yesterday.toDateString()) return "Yesterday"
  return WEEKDAYS[d.getDay()] + " " + d.getDate() + " " + MONTHS[d.getMonth()]
}

function timeLabel(ts, twelve) {
  var d = new Date(ts * 1000), h = d.getHours(), m = ("0" + d.getMinutes()).slice(-2)
  return twelve ? ((h % 12) || 12) + ":" + m + (h < 12 ? " AM" : " PM") : ("0" + h).slice(-2) + ":" + m
}

// The page's lines: { day } where a day starts, { entry, time } for a notification.
function lines(rows, now, twelve) {
  var out = [], day = ""
  for (var i = 0; i < rows.length; i++) {
    var label = dayLabel(rows[i].ts, now)
    if (label !== day) out.push({ day: label, entry: null, time: "" })
    day = label
    out.push({ day: "", entry: rows[i], time: timeLabel(rows[i].ts, twelve) })
  }
  return out
}

function keptFor(days) { return days === 1 ? "24 hours" : days + " days" }

if (typeof module !== "undefined") {
  module.exports = { DAY: DAY, MAX_ROWS: MAX_ROWS, MAX_CHARS: MAX_CHARS, MAX_BODY: MAX_BODY, config: config, plain: plain, row: row,
                     retain: retain, merge: merge, serialise: serialise, parse: parse, nextExpiry: nextExpiry, dayLabel: dayLabel,
                     timeLabel: timeLabel, lines: lines, keptFor: keptFor }
}
