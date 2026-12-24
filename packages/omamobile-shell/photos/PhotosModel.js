// SPDX-License-Identifier: MIT
.pragma library

var MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
var DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

function parse(text) {
  try {
    var o = JSON.parse(text)
    return o && Array.isArray(o.pictures) ? o.pictures : []
  } catch (e) { return [] }
}

function two(n) { return (n < 10 ? "0" : "") + n }

function monthLabel(time, now) {
  var d = new Date(time * 1000), n = new Date(now * 1000)
  return MONTHS[d.getMonth()] + (d.getFullYear() === n.getFullYear() ? "" : " " + d.getFullYear())
}

// "Today, 15:30", "Yesterday, 08:12", "Monday, 21 December, 15:30", with the year when it isn't this one.
function whenLabel(time, now) {
  var d = new Date(time * 1000), n = new Date(now * 1000)
  var clock = two(d.getHours()) + ":" + two(d.getMinutes())
  var day = function(x) { return Date.UTC(x.getFullYear(), x.getMonth(), x.getDate()) / 86400000 }
  var ago = day(n) - day(d)
  if (ago === 0) return "Today, " + clock
  if (ago === 1) return "Yesterday, " + clock
  return DAYS[d.getDay()] + ", " + d.getDate() + " " + MONTHS[d.getMonth()]
    + (d.getFullYear() === n.getFullYear() ? "" : " " + d.getFullYear()) + ", " + clock
}

// The grid as rows for one list: a month's title, then its pictures `columns`
// at a time as indexes into `pictures` (newest first already).
function rows(pictures, columns, now) {
  var out = [], month = null, row = null
  for (var i = 0; i < pictures.length; i++) {
    var d = new Date(pictures[i].time * 1000)
    var key = d.getFullYear() * 12 + d.getMonth()
    if (key !== month) {
      month = key
      row = null
      out.push({ title: monthLabel(pictures[i].time, now), items: [] })
    }
    if (!row || row.items.length === columns) {
      row = { title: "", items: [] }
      out.push(row)
    }
    row.items.push(i)
  }
  return out
}

function without(pictures, paths) {
  return pictures.filter(function(p) { return paths.indexOf(p.path) < 0 })
}

function countText(n) { return n === 1 ? "1 selected" : n + " selected" }

function trashedText(n, failed) {
  var what = n === 1 ? "Moved to the trash" : n + " moved to the trash"
  if (!failed) return what
  return n ? what + ", " + failed + " could not be" : "It could not be deleted"
}

// file:// with everything a URL reads as something else written out.
function url(path) { return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "" }

function color(toml, name, fallback) {
  var m = new RegExp("^" + name + "\\s*=\\s*\"(#[0-9a-fA-F]{6})\"", "m").exec(toml || "")
  return m ? m[1] : fallback
}
