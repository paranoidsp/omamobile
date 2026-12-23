// SPDX-License-Identifier: MIT
// Pure logic for the agent limits widget: reads the records Omarchy's usage
// collectors print (omarchy-agent-usage-claude and -codex, --limits-only) and
// says what to show. The windows, their names and the rules for them follow
// Omarchy's Agents panel (shell/plugins/agents/Panel.qml, MIT, Copyright (c)
// David Heinemeier Hansson). Node runs it in test/agent-limits-model.js.

var ASK_EVERY = 5 * 60 * 1000
// Numbers older than this are shown with their age.
var CURRENT = 10 * 60 * 1000
// Another computer's come at its own pace, and always show their age.
var CURRENT_OTHER = 45 * 60 * 1000
var COLLECTORS = [
  { id: "claude", name: "Claude", app: "Claude Code" },
  { id: "codex", name: "Codex", app: "Codex" }
]

// At most every five minutes. A clock that went back doesn't block it.
function due(askedAt, now) {
  return !(askedAt > 0) || now < askedAt || now - askedAt >= ASK_EVERY
}

function windowTitle(limit) {
  if (limit.title) return String(limit.title)
  var text = String(limit.label || "").toLowerCase()
  if (/month|30-day/.test(text)) return "Monthly"
  if (/week|7-day|seven/.test(text)) return "Weekly"
  if (/session|\d+\s*-?\s*[hm]/.test(text)) return "Session"
  return String(limit.label || "").replace(/\s*\(.*\)\s*/, "").trim() || "Limit"
}

// "Opus Weekly" is a model's own allowance on the weekly clock.
function scopedPart(title) {
  var match = String(title).match(/^(.+) (Session|Weekly|Monthly)$/)
  return match ? { model: match[1], window: match[2] } : null
}

// One collector's record, or null when it can't be read.
function parse(text, collector, now) {
  var raw
  try { raw = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  var limits = (Array.isArray(raw.limits) ? raw.limits : []).filter(function(l) {
    return l && typeof l === "object" && typeof l.percent === "number" && l.percent >= 0
  }).map(function(l) {
    var reset = new Date(String(l.resetsAt || "")).getTime()
    return { title: windowTitle(l), percent: Math.min(1, l.percent), resetAt: isFinite(reset) ? reset : 0 }
  })
  var status = String(raw.usageStatusText || "")
  var fetched = Number(raw.limitsFetchedAt) || 0
  // Numbers beside a complaint are kept ones, whatever the flag says.
  var stale = raw.limitsStale === true || status !== ""
  return {
    id: collector.id, name: collector.name, app: collector.app,
    used: raw.ready === true || limits.length > 0,
    limits: limits, status: status, help: String(raw.authHelpText || "").slice(0, 200),
    stale: stale, measuredAt: fetched || (stale ? 0 : now)
  }
}

// The new answer over the one before: without numbers of its own it keeps
// the last ones, marked as old. A collector that failed keeps everything.
function merge(before, answer) {
  if (!answer) return before ? Object.assign({}, before, { stale: true }) : null
  if (answer.limits.length || !before || !before.limits.length || answer.status === "" || answer.status === "Waiting for auth") return answer
  return Object.assign({}, answer, { used: true, limits: before.limits, measuredAt: before.measuredAt, stale: true })
}

// Numbers another computer of yours left on the phone (AgentUsage.qml):
// { "from": "desk", "agents": { "claude": { "fetchedAt": ms, "limits": [
//   { "label", "title", "percent", "resetsAt" } ] } } }. Anything else in it is
// ignored. Returns { id: agent }, empty when there is nothing usable.
function parseOther(text, now) {
  var raw, out = {}
  try { raw = JSON.parse(String(text || "")) } catch (e) { return out }
  if (!raw || typeof raw !== "object" || !raw.agents || typeof raw.agents !== "object") return out
  COLLECTORS.forEach(function(collector) {
    var entry = raw.agents[collector.id]
    var at = entry ? Number(entry.fetchedAt) || 0 : 0
    if (!at || at > now + ASK_EVERY) return
    var agent = parse(JSON.stringify({ limits: entry.limits, limitsFetchedAt: at }), collector, now)
    if (!agent || !agent.limits.length) return
    agent.from = String(raw.from || "").slice(0, 30) || "another computer"
    out[collector.id] = agent
  })
  return out
}

// The phone's own numbers, unless the other computer's are newer.
function best(own, other) {
  if (!other) return own
  return own && own.limits.length && own.measuredAt >= other.measuredAt ? own : other
}

// Signed in, or was: an agent never used on this phone has no place here.
function visible(agent) {
  return !!agent && agent.used && !(agent.status === "Waiting for auth" && agent.limits.length === 0)
}

// The rows to draw now. percent is -1 when it isn't known: the numbers are
// old and the window has started over since, so what they said is void.
function rows(agent, now) {
  var aged = old(agent, now)
  var list = agent.limits.map(function(l) {
    var over = l.resetAt > 0 && l.resetAt <= now
    var renewed = over || (l.resetAt === 0 && l.percent === 0)
    return { title: l.title, percent: renewed ? (aged || (over && agent.from) ? -1 : 0) : l.percent, left: over || !l.resetAt ? 0 : l.resetAt - now, scoped: [] }
  })
  var out = list.filter(function(l) { return !scopedPart(l.title) })
  list.forEach(function(l) {
    var part = scopedPart(l.title)
    if (!part) return
    var base = out.filter(function(o) { return o.title === part.window })[0]
    if (!base) out.push(l)
    else if (l.percent >= 0) base.scoped.push({ model: part.model, percent: l.percent })
  })
  return out
}

function old(agent, now) {
  return agent.stale || !(agent.measuredAt > 0) || now - agent.measuredAt > (agent.from ? CURRENT_OTHER : CURRENT)
}

function duration(ms) {
  var minutes = Math.max(1, Math.floor(ms / 60000)), hours = Math.floor(minutes / 60), days = Math.floor(hours / 24)
  return days > 0 ? { key: "agents.durationDaysHours", text: "%1d %2h", values: [days, hours % 24] }
    : hours > 0 ? { key: "agents.durationHoursMinutes", text: "%1h %2m", values: [hours, minutes % 60] }
    : { key: "agents.durationMinutes", text: "%1m", values: [minutes] }
}

if (typeof module !== "undefined") {
  module.exports = { ASK_EVERY: ASK_EVERY, CURRENT: CURRENT, COLLECTORS: COLLECTORS, due: due, parse: parse, parseOther: parseOther, best: best, merge: merge,
    visible: visible, rows: rows, old: old, duration: duration }
}
