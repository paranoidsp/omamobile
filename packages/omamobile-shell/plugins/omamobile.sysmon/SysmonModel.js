// SPDX-License-Identifier: MIT
// The system monitor's pure parts: omamobile-sysmon's samples in, the rows
// the page shows out. No QML here, so test/sysmon-model.js runs it under Node
// through the module.exports below.

var WATCH_ARGV = ["omamobile-sysmon", "watch", "2"]
var APPS_ARGV = ["omamobile-sysmon", "apps"]
var INTERVAL_S = 2

function parseJson(text) {
  try {
    var value = JSON.parse(String(text || ""))
    return value && typeof value === "object" ? value : null
  } catch (e) {
    return null
  }
}

function killArgv(pid, force) {
  var n = Math.floor(Number(pid))
  if (!(n > 1)) return null
  return force ? ["omamobile-sysmon", "kill", "-9", String(n)] : ["omamobile-sysmon", "kill", String(n)]
}

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

// 0..1 fill for a percentage, null (no bar) when unknown.
function fill(pct) {
  return typeof pct === "number" && isFinite(pct) ? clamp(pct / 100, 0, 1) : 0
}

function pctText(pct) {
  return typeof pct === "number" && isFinite(pct) ? Math.round(pct) + "%" : "-"
}

// "ok" | "warn" | "crit": how a bar is coloured.
function level(pct) {
  if (typeof pct !== "number") return "ok"
  return pct >= 90 ? "crit" : pct >= 70 ? "warn" : "ok"
}

function tempLevel(c) {
  if (typeof c !== "number") return "ok"
  return c >= 80 ? "crit" : c >= 65 ? "warn" : "ok"
}

function kbText(kb) {
  if (typeof kb !== "number") return "-"
  var mb = kb / 1024
  if (mb < 1000) return (mb < 10 ? mb.toFixed(1) : Math.round(mb)) + " MB"
  var gb = mb / 1024
  return gb.toFixed(gb < 10 ? 1 : 0) + " GB"
}

function khzText(khz) {
  if (typeof khz !== "number") return "-"
  return khz >= 1000000 ? (khz / 1000000).toFixed(2) + " GHz" : Math.round(khz / 1000) + " MHz"
}

function hzText(hz) {
  return typeof hz === "number" ? khzText(hz / 1000) : "-"
}

function rateText(bps) {
  if (typeof bps !== "number") return "-"
  if (bps < 1000) return Math.round(bps) + " B/s"
  if (bps < 1000000) return (bps / 1000).toFixed(bps < 10000 ? 1 : 0) + " kB/s"
  return (bps / 1000000).toFixed(1) + " MB/s"
}

function tempText(c) {
  return typeof c === "number" ? c.toFixed(c < 100 ? 1 : 0) + "\u00b0C" : "-"
}

var KIND_LABEL = { wifi: "Wi-Fi", cell: "Mobile", usb: "USB", eth: "Ethernet" }

// The CPU section: one row per cluster.
function cpuRows(s) {
  var out = []
  var cl = s && s.cpu && s.cpu.clusters ? s.cpu.clusters : []
  for (var i = 0; i < cl.length; i++) {
    var c = cl[i]
    out.push({
      name: c.name,
      cores: c.cpus ? c.cpus.length : 0,
      pct: c.pct,
      pctText: pctText(c.pct),
      fill: fill(c.pct),
      level: level(c.pct),
      freqText: c.khz === null || c.khz === undefined ? "" : khzText(c.khz),
      freqFill: c.khz && c.max_khz ? clamp(c.khz / c.max_khz, 0, 1) : 0
    })
  }
  return out
}

// Overall CPU load: ticks-weighted by core count.
function cpuTotal(s) {
  var cl = s && s.cpu && s.cpu.clusters ? s.cpu.clusters : []
  var sum = 0, n = 0
  for (var i = 0; i < cl.length; i++) {
    if (typeof cl[i].pct !== "number") continue
    var w = cl[i].cpus ? cl[i].cpus.length : 1
    sum += cl[i].pct * w
    n += w
  }
  return n > 0 ? sum / n : null
}

function loadText(s) {
  var l = s && s.cpu && s.cpu.load
  return l && l.length === 3 ? "Load " + l[0].toFixed(2) + " " + l[1].toFixed(2) + " " + l[2].toFixed(2) : ""
}

// Memory, swap and zram rows; a row the system lacks is absent.
function memRows(s) {
  var m = s && s.mem
  var out = []
  if (!m || !m.total_kb) return out
  var pct = 100 * m.used_kb / m.total_kb
  out.push({ name: "RAM", pct: pct, fill: fill(pct), level: level(pct),
             text: kbText(m.used_kb) + " of " + kbText(m.total_kb) })
  if (m.swap_total_kb > 0) {
    var sp = 100 * m.swap_used_kb / m.swap_total_kb
    out.push({ name: "Swap", pct: sp, fill: fill(sp), level: level(sp),
               text: kbText(m.swap_used_kb) + " of " + kbText(m.swap_total_kb) })
  }
  if (m.zram && m.zram.orig_kb > 0) {
    var ratio = m.zram.compr_kb > 0 ? m.zram.orig_kb / m.zram.compr_kb : 0
    out.push({ name: "zram", pct: null, fill: fill(100 * m.zram.used_kb / Math.max(1, m.zram.disk_kb)), level: "ok",
               text: kbText(m.zram.orig_kb) + " stored in " + kbText(m.zram.used_kb) + (ratio > 0 ? " (" + ratio.toFixed(1) + "x)" : "") })
  }
  return out
}

// The GPU, or null where there is none.
function gpuView(s) {
  var g = s && s.gpu
  if (!g) return null
  var f = g.hz && g.max_hz ? clamp(g.hz / g.max_hz, 0, 1) : 0
  return { busyKnown: typeof g.busy_pct === "number", busyText: pctText(g.busy_pct), fill: fill(g.busy_pct),
           level: level(g.busy_pct), freqText: hzText(g.hz), freqFill: f, name: g.name || "GPU" }
}

function thermalRows(s) {
  var t = s && s.thermal ? s.thermal : []
  var out = []
  for (var i = 0; i < t.length; i++)
    out.push({ name: t[i].name, text: tempText(t[i].c), level: tempLevel(t[i].c), zone: t[i].zone || "" })
  return out
}

// Battery: null without one. Power reads as a draw while discharging and an
// intake while charging; "Full" and "Not charging" show no flow.
function batteryView(s) {
  var b = s && s.battery
  if (!b) return null
  var st = String(b.status || "Unknown")
  var flow = st === "Charging" ? "in" : st === "Discharging" ? "out" : ""
  var parts = []
  if (typeof b.current_ma === "number") parts.push(Math.round(b.current_ma) + " mA")
  if (typeof b.power_w === "number") parts.push(b.power_w.toFixed(2) + " W")
  return {
    capacity: b.capacity, capacityText: typeof b.capacity === "number" ? b.capacity + "%" : "-",
    fill: fill(b.capacity),
    level: typeof b.capacity === "number" && b.capacity <= 15 && flow !== "in" ? "crit" : "ok",
    status: st, flow: flow,
    flowText: parts.length ? (flow === "in" ? "+" : flow === "out" ? "-" : "") + parts.join("  ") : "",
    tempText: typeof b.temp_c === "number" ? tempText(b.temp_c) : "",
    voltText: typeof b.volt_v === "number" ? b.volt_v.toFixed(2) + " V" : ""
  }
}

// Top apps by energy since unplug, from omamobile-battery (apps view: null
// when it isn't installed or has nothing yet).
function appRows(a) {
  if (!a || a.available !== true || !a.apps || !a.apps.length) return null
  var out = []
  for (var i = 0; i < a.apps.length && i < 5; i++) {
    var r = a.apps[i]
    out.push({ label: String(r.label || "?"), text: (typeof r.mAh === "number" ? r.mAh.toFixed(1) + " mAh" : "") +
               (typeof r.pct === "number" ? "  " + r.pct.toFixed(0) + "%" : ""), pct: r.pct })
  }
  return out
}

function netRows(s) {
  var n = s && s.net ? s.net : []
  var out = []
  for (var i = 0; i < n.length; i++)
    out.push({ name: n[i].name, label: KIND_LABEL[n[i].kind] || n[i].name, iface: n[i].name,
               down: rateText(n[i].rx_bps), up: rateText(n[i].tx_bps),
               downBps: n[i].rx_bps, upBps: n[i].tx_bps })
  return out
}

// Process rows sorted by "cpu" or "mem": the top `limit`.
function procRows(s, sort, limit) {
  var p = s && s.procs ? s.procs.slice() : []
  if (sort === "mem") p.sort(function(a, b) { return b.rss_kb - a.rss_kb })
  else p.sort(function(a, b) { return (b.cpu_pct - a.cpu_pct) || (b.rss_kb - a.rss_kb) })
  p = p.slice(0, limit || 6)
  return p.map(function(r) {
    return { pid: r.pid, name: r.name, cpuText: r.cpu_pct.toFixed(r.cpu_pct < 10 ? 1 : 0) + "%",
             memText: kbText(r.rss_kb), killable: r.killable === true }
  })
}

function killPrompt(row) {
  return row ? "End " + row.name + " (" + row.pid + ")?" : ""
}

// What `shell call omamobile.sysmon snapshot` returns: no process names.
function snapshot(opened, s) {
  return JSON.stringify({ opened: opened, sampled: !!s,
                          cpu: cpuTotal(s), clusters: cpuRows(s).length,
                          gpu: !!gpuView(s), battery: !!batteryView(s), net: netRows(s).length })
}

if (typeof module !== "undefined") {
  module.exports = { WATCH_ARGV: WATCH_ARGV, APPS_ARGV: APPS_ARGV, INTERVAL_S: INTERVAL_S, parseJson: parseJson,
                     killArgv: killArgv, fill: fill, pctText: pctText, level: level, tempLevel: tempLevel,
                     kbText: kbText, khzText: khzText, hzText: hzText, rateText: rateText, tempText: tempText,
                     cpuRows: cpuRows, cpuTotal: cpuTotal, loadText: loadText, memRows: memRows, gpuView: gpuView,
                     thermalRows: thermalRows, batteryView: batteryView, appRows: appRows, netRows: netRows,
                     procRows: procRows, killPrompt: killPrompt, snapshot: snapshot }
}
