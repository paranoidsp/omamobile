// SPDX-License-Identifier: MIT
const assert = require("assert"), M = require("../plugins/omamobile.bar/InUseModel.js")
const ACTIVE = 4, PAUSED = 3
const mic = { name: "alsa_input.mic", isSink: false, isStream: false }, sink = { name: "alsa_output.x", isSink: true, isStream: false }
const cam = { name: "libcamera_input.front", isSink: false, isStream: false }
const app = (name, props) => ({ name, isStream: true, isSink: false, properties: props || {} })
const web = app("Chromium input", { "application.name": "Chromium input", "application.process.binary": "chromium" })
const link = (source, target, state) => ({ source, target, state: state === undefined ? ACTIVE : state })
const use = (groups, call, camera) => M.users(groups, ACTIVE, call, camera)
const none = { microphone: [], camera: [] }
assert.deepStrictEqual(use([link(mic, web)]), { microphone: ["Chromium"], camera: [] })
assert.deepStrictEqual(use([link(mic, web, PAUSED)]), none, "a stream that doesn't run")
assert.deepStrictEqual(use([link(sink, web)]), none, "the phone's own sound")
assert.deepStrictEqual(use([link(web, sink)]), none, "playback")
assert.deepStrictEqual(use([link(mic, app("quickshell-peak-monitor")), link(mic, app("echo-cancel-capture"))]), none, "our own helpers")
assert.deepStrictEqual(use([link(mic, app("pw-record")), link(mic, app("alsa_capture.voxtype"))]).microphone, ["Voice input"])
assert.deepStrictEqual(use([link(mic, app("input.loopback-12"))]).microphone, ["Screen recording"])
assert.deepStrictEqual(use([link(mic, null), link(null, web)]), none)
const both = use([link(mic, web), link(cam, web)], "", '{"camera": [""]}')
assert.deepStrictEqual(both, { microphone: ["Chromium"], camera: ["Chromium"] }, "a camera through PipeWire has one name")
assert.deepStrictEqual(M.lines(both), ["Chromium: microphone and camera"])
assert.deepStrictEqual(use([], "", '{"camera": ["omacam"]}').camera, ["Camera"])
assert.deepStrictEqual(use([], "", '{"camera": [""]}').camera, ["An app"])
const call = s => JSON.stringify({ agent: true, calls: [{ state: s }] })
assert.deepStrictEqual(use([], call("active")).microphone, ["Phone"])
for (const s of ["held", "ringing-in", "ended"]) assert.deepStrictEqual(use([], call(s)), none, s)
assert.deepStrictEqual(use([], "{", "{"), none)
