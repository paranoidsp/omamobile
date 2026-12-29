// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.back/BackModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.back/BackModel.js"))

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("Escape goes through a virtual keyboard, with Hyprland's dispatcher (down then up, one process) as the fallback", () => {
  assert.strictEqual(M.ESCAPE_DOWN, 'hl.dsp.send_key_state({ mods = "", key = "code:9", state = "down" })')
  assert.strictEqual(M.ESCAPE_UP, 'hl.dsp.send_key_state({ mods = "", key = "code:9", state = "up" })')
  const [sh, c, script, name, down, up, terminals, browsers, sheet, leave] = M.ESCAPE_ARGV
  assert.deepStrictEqual([sh, c, name, down, up], ["sh", "-c", "sh", M.ESCAPE_DOWN, M.ESCAPE_UP])
  assert.strictEqual(terminals, M.TERMINALS.join(" "))
  assert.strictEqual(browsers, M.BROWSERS.source)
  assert.strictEqual(sheet, M.SHEET_LUA)
  assert.strictEqual(leave, M.LEAVE_FULLSCREEN)
  // The dispatches are positional arguments, never spliced into the script.
  assert.ok(!script.includes("send_key_state"))
  // wtype when it is there, the dispatches only without it: Hyprland says
  // "ok" to them and the app never sees the key (7 Pro, 2026-11-10)
  assert.ok(script.includes('wtype -k Escape; else hyprctl dispatch "$1"'))
  assert.ok(script.indexOf('hyprctl dispatch "$1"') < script.indexOf("sleep 0.05"))
  assert.ok(script.indexOf("sleep 0.05") < script.indexOf('hyprctl dispatch "$2"'))
})

// The script itself, against stand-ins on a private PATH: what runs for a
// terminal, for another app, with nothing focused, and without wtype.
test("a terminal gets no Escape: Back goes home; every other window gets the virtual keyboard's Escape", () => {
  const fs = require("fs"), os = require("os"), path = require("path"), cp = require("child_process")
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "back-esc-"))
  const log = path.join(dir, "log")
  const stub = (name, body) => { fs.writeFileSync(path.join(dir, name), "#!/bin/sh\n" + body + "\n", { mode: 0o755 }) }
  const real = n => cp.execSync("command -v " + n, { shell: "/bin/sh" }).toString().trim()
  for (const n of ["sh", "jq", "sleep"]) fs.symlinkSync(real(n), path.join(dir, n))
  stub("hyprctl", 'if [ "$1" = activewindow ]; then if [ -s "$LOG" ] && [ -n "$AFTER" ]; then printf %s "$AFTER"; else printf %s "$ACTIVE"; fi; elif [ "$1" = repl ]; then [ "$2" = "$LUA" ] && printf "%s\n" "$SHEET"; else echo "hyprctl $*" >> "$LOG"; fi')
  stub("omamobile-home", 'echo home >> "$LOG"')
  const run = (active, withWtype, sheet, after) => {
    fs.writeFileSync(log, "")
    if (withWtype) stub("wtype", 'echo "wtype $*" >> "$LOG"'); else fs.rmSync(path.join(dir, "wtype"), { force: true })
    cp.execFileSync(M.ESCAPE_ARGV[0], M.ESCAPE_ARGV.slice(1), { env: { PATH: dir, LOG: log, ACTIVE: active, LUA: M.SHEET_LUA, SHEET: sheet || "none", AFTER: after || "" } })
    return fs.readFileSync(log, "utf8").trim().split("\n").filter(Boolean)
  }
  try {
    for (const t of M.TERMINALS) assert.deepStrictEqual(run(JSON.stringify({ class: t }), true), ["home"], t)
    assert.deepStrictEqual(run('{"class":"org.omamobile.Settings"}', true), ["wtype -k Escape"])
    // a class that only contains a terminal's name is not a terminal
    assert.deepStrictEqual(run('{"class":"footnotes"}', true), ["wtype -k Escape"])
    assert.deepStrictEqual(run('{"class":"my kitty"}', true), ["wtype -k Escape"])
    // a sheet over the window has the keyboard: Escape, to the sheet, whatever is under it
    for (const c of ["chromium", "foot", "org.omamobile.Settings"])
      assert.deepStrictEqual(run(JSON.stringify({ class: c }), true, "sheet=omamobile-quicksettings"), ["wtype -k Escape"], c)
    assert.deepStrictEqual(run('{"class":"foot"}', false, "sheet=omarchy-menu"),
                           ["hyprctl dispatch " + M.ESCAPE_DOWN, "hyprctl dispatch " + M.ESCAPE_UP])
    // Hyprland can't say: as with no sheet
    assert.deepStrictEqual(run('{"class":"foot"}', true, "error: attempt to call a nil value"), ["home"])
    // nothing focused, or no answer: Escape, never home
    assert.deepStrictEqual(run("{}", true), ["wtype -k Escape"])
    assert.deepStrictEqual(run("Invalid", true), ["wtype -k Escape"])
    // a browser or a web app: the page before; but Escape out of a video on the whole window
    const alt = ["wtype -M alt -k Left -m alt"]
    for (const b of ["chromium", "google-chrome", "chrome-messages.google.com__web-Default", "chrome-cinhimbnkkaeohfgghhklpknlkffjgod-Default",
                     "brave-app.hey.com__-Default", "chrome-x.example__a_b-Profile_1", "firefox"]) {
      assert.deepStrictEqual(run(JSON.stringify({ class: b, fullscreen: 0, fullscreenClient: 0 }), true), alt, b)
      assert.ok(M.isBrowser(b), b)
    }
    assert.deepStrictEqual(run('{"class":"chromium","fullscreen":1,"fullscreenClient":1}', true), alt)   // maximized
    assert.deepStrictEqual(run('{"class":"chromium"}', true), alt)
    // On the whole screen: Escape, and nothing more when that ended it (AFTER:
    // what Hyprland says once a key was sent) or another window came to the front
    const leave = "hyprctl dispatch " + M.LEAVE_FULLSCREEN
    const full = (c, f, fc) => JSON.stringify({ address: "0x1", class: c, fullscreen: f, fullscreenClient: fc })
    for (const c of ["chromium", "chrome-web.whatsapp.com__-Default", "mpv"]) {
      assert.deepStrictEqual(run(full(c, 2, 2), true, "", full(c, 1, 1)), ["wtype -k Escape"], c)
      assert.deepStrictEqual(run(full(c, 0, 2), true, "", full(c, 1, 0)), ["wtype -k Escape"], c)
      assert.deepStrictEqual(run(full(c, 2, 2), true, "", full(c, 2, 2).replace("0x1", "0x2")), ["wtype -k Escape"], c)
      assert.deepStrictEqual(run(full(c, 2, 2), true, "", "{}"), ["wtype -k Escape"], c)
      // Escape didn't: Hyprland takes the full screen away. Never F11.
      assert.deepStrictEqual(run(full(c, 2, 2), true), ["wtype -k Escape", leave], c)
      assert.deepStrictEqual(run(full(c, 0, 2), true), ["wtype -k Escape", leave], c)
      assert.deepStrictEqual(run(full(c, 2, 2), false), ["hyprctl dispatch " + M.ESCAPE_DOWN, "hyprctl dispatch " + M.ESCAPE_UP, leave], c)
    }
    // a terminal: no Escape, out of the full screen; from there the next Back goes home
    assert.deepStrictEqual(run(full("foot", 2, 2), true), [leave])
    assert.deepStrictEqual(run(full("foot", 1, 1), true), ["home"])
    // a sheet over it: the sheet only
    assert.deepStrictEqual(run(full("chromium", 2, 2), true, "sheet=omamobile-quicksettings"), ["wtype -k Escape"])
    for (const n of ["chrome-web.whatsapp.com__-Default", "chrome-password-dialog", "chromium-prompt", "google-chrome-helper", "my chromium", "firefoxy", "Claude", "chrome--Default"]) {
      assert.deepStrictEqual(run(JSON.stringify({ class: n }), true), ["wtype -k Escape"], n)
      assert.ok(!M.isBrowser(n), n)
    }
    // without wtype: the dispatches, down then up; a terminal still goes home
    assert.deepStrictEqual(run('{"class":"org.omamobile.Settings"}', false),
                           ["hyprctl dispatch " + M.ESCAPE_DOWN, "hyprctl dispatch " + M.ESCAPE_UP])
    assert.deepStrictEqual(run('{"class":"foot"}', false), ["home"])
  } finally { fs.rmSync(dir, { recursive: true, force: true }) }
  assert.ok(M.isTerminal("foot") && M.isTerminal("org.omarchy.terminal") && !M.isTerminal("") && !M.isTerminal("Foot"))
})

test("no sheet of ours is missing on the list", () => {
  // Every window of ours that fills the screen on the strips' layer is on the
  // list, or Back from the edge does nothing in it (the share sheet, until 1.65).
  const fs = require("fs"), path = require("path"), dir = path.join(__dirname, "../plugins")
  const own = ["omamobile-quicksettings",   // says itself when it opens
               "omamobile-call",            // Back doesn't close a call
               "omamobile-bubble"]          // takes touch only on its button
  let seen = 0
  for (const plugin of fs.readdirSync(dir)) for (const name of fs.existsSync(path.join(dir, plugin, "manifest.json")) ? fs.readdirSync(path.join(dir, plugin)) : []) {
    if (!name.endsWith(".qml")) continue
    for (const part of fs.readFileSync(path.join(dir, plugin, name), "utf8").split("PanelWindow {").slice(1)) {
      const ns = /WlrLayershell\.namespace: "([^"]+)"/.exec(part)
      const upTo = ns ? part.slice(0, ns.index + 300) : ""
      if (!ns || !upTo.includes("WlrLayer.Overlay") || !/anchors \{ top: true; bottom: true; left: true; right: true \}/.test(upTo)) continue
      seen++
      assert.ok(M.SHEETS.includes(ns[1]) || own.includes(ns[1]), ns[1] + " fills the screen over Back's strips, but isn't in BackModel.SHEETS")
    }
  }
  assert.ok(seen >= 6, "found only " + seen + " such windows")
})

test("the open sheets that lie over the strips", () => {
  let s = M.sheetsAfter([], "openlayer", "omamobile-switcher")
  assert.deepStrictEqual(s, ["omamobile-switcher"])
  assert.strictEqual(M.sheetsAfter(s, "openlayer", "omamobile-quicksettings"), s)   // stays mapped: it says itself when it opens
  assert.strictEqual(M.sheetsAfter(s, "openlayer", "omarchy-notifications"), s)   // not a sheet: nothing changes
  assert.strictEqual(M.sheetsAfter(s, "activewindow", "omamobile-switcher"), s)
  s = M.sheetsAfter(s, "openlayer", "omamobile-access")
  s = M.sheetsAfter(s, "openlayer", "omamobile-access")
  assert.deepStrictEqual(M.sheetsAfter(s, "closelayer", "omamobile-access"), ["omamobile-switcher"])
  assert.deepStrictEqual(M.sheetsAfter([], "closelayer", "omamobile-access"), [])
  assert.deepStrictEqual(M.sheetsAfter([], "openlayer", "omarchy-keyboard-panel"), ["omarchy-keyboard-panel"])
})

test("foreign menus, pickers and password prompts are tracked separately from transient overlays", () => {
  let f = M.foreignAfter([], "openlayer", "omarchy-menu")
  assert.deepStrictEqual(f, ["omarchy-menu"])
  assert.strictEqual(M.hasPasswordPrompt(f), false)
  // Transient overlays never hijack Back from shell pages.
  for (const ns of ["omamobile-rotate", "omamobile-in-use", "omamobile-recording", "omarchy-notifications", "omarchy-osd", "omamobile-quicksettings"]) {
    assert.strictEqual(M.isForeignSheet(ns), false, ns)
    assert.strictEqual(M.foreignAfter(f, "openlayer", ns), f, ns)
  }
  // Password prompts are both foreign sheets and password prompts.
  for (const ns of ["omarchy-polkit", "polkit-gnome-authentication-agent-1", "pinentry-gtk", "ssh-askpass", "gcr-prompter"]) {
    assert.strictEqual(M.isPasswordPromptLayer(ns), true, ns)
    assert.strictEqual(M.isForeignSheet(ns), true, ns)
  }
  f = M.foreignAfter(f, "openlayer", "omarchy-polkit")
  assert.deepStrictEqual(f, ["omarchy-menu", "omarchy-polkit"])
  assert.strictEqual(M.hasPasswordPrompt(f), true)
  f = M.foreignAfter(f, "closelayer", "omarchy-polkit")
  assert.deepStrictEqual(f, ["omarchy-menu"])
  assert.strictEqual(M.hasPasswordPrompt(f), false)
  f = M.foreignAfter(f, "openlayer", "walker")
  assert.deepStrictEqual(f, ["omarchy-menu", "walker"])
  f = M.foreignAfter(f, "closelayer", "omarchy-menu")
  f = M.foreignAfter(f, "closelayer", "walker")
  assert.deepStrictEqual(f, [])
})

test("home is the shell's one command, with nothing of Hyprland in it", () => {
  assert.deepStrictEqual(M.HOME_ARGV, ["omamobile-home"])
})

test("inward travel from each edge", () => {
  assert.strictEqual(M.inwardFor(false, 30), 30)
  assert.strictEqual(M.inwardFor(true, -30), 30)
  assert.strictEqual(M.inwardFor(true, 30), -30)
  assert.strictEqual(M.inwardFor(false, undefined), 0)
})

test("progress fills from the edge to the threshold", () => {
  assert.strictEqual(M.progress(0, 56), 0)
  assert.strictEqual(M.progress(-20, 56), 0)
  assert.strictEqual(M.progress(28, 56), 0.5)
  assert.strictEqual(M.progress(200, 56), 1)
  assert.strictEqual(M.progress(28), 28 / M.THRESHOLD)
})

test("a swipe in past the threshold goes back; short, outward or mostly vertical ones don't", () => {
  assert.ok(M.fires(56, 0, 56))
  assert.ok(M.fires(80, 60, 56))
  assert.ok(!M.fires(55, 0, 56))
  assert.ok(!M.fires(-80, 0, 56))
  assert.ok(!M.fires(60, 70, 56))
  assert.ok(!M.fires(60, -70, 56))
  assert.ok(M.fires(M.THRESHOLD, 0))
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - back model: " + name) } catch (e) { failed++; console.log("not ok - back model: " + name + "\n  " + (e.stack || e)) }
}
process.exit(failed ? 1 : 0)
