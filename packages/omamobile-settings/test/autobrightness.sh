#!/bin/bash
# SPDX-License-Identifier: MIT
# The auto-brightness daemon against a fake sensor and screen (--fake), its curve, and its setting backend.
set -euo pipefail
# a time limit of its own: a daemon left behind once kept a run waiting for 1500 s
[[ -n ${AUTOBRIGHTNESS_TIMED:-} ]] || AUTOBRIGHTNESS_TIMED=1 exec timeout -k 10 300 bash "$0" "$@"
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
# the daemons are ended by signal: removing their folder takes the stop file with it before they may have seen it
t=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$t"' EXIT
d=$t/d; mkdir -p "$d" "$t/f"
export XDG_CONFIG_HOME=$t/conf
n=0; ok() { n=$((n + 1)); echo "ok $n - $1"; }; no() { echo "not ok - $1" >&2; exit 1; }
a=$here/libexec/autobrightness
[[ $("$a" --curve 0) == 8 && $("$a" --curve 100) == 54 && $("$a" --curve 100000) == 100 && $("$a" --curve 0 -30) == 5 ]] || no curve
ok "the curve: 8 % in the dark, 54 % at 100 lux, full in sunlight, never below 5 %"
wait_out() { for _ in $(seq 100); do [[ $(cat "$d/out" 2>/dev/null) == "$1" ]] && return 0; sleep 0.05; done; no "brightness $1 (got $(cat "$d/out" 2>/dev/null))"; }
# a device's own curve, and the real file of the two OnePlus
printf 'on=1\ncurve=0:3 100:26 1000:60 3000:99\n' >"$t/dev"; dev() { AUTOBRIGHTNESS_DEFAULT=$t/dev "$a" --curve "$@"; }
[[ $(dev 0) == 5 && $(dev 100) == 26 && $(dev 1000) == 60 && $(dev 90000) == 99 && $(dev 100 10) == 36 ]] || no "device curve"
for x in 'curve=5:3 100:26' 'curve=0:3 100' 'curve=0:x 9:9' 'curve=0:9 100:3' 'curve=0:nan 9:9' 'curve='; do echo "$x" >"$t/dev"; [[ $(dev 100) == 54 ]] || no "broken curve '$x' counts"; done
op=$here/../omamobile-device-sm8150-oneplus/share/autobrightness.default
[[ ! -e $op ]] || { last=0; for x in 0 5 10 100 300 1000 3000 20000; do v=$(AUTOBRIGHTNESS_DEFAULT=$op "$a" --curve $x); ((v >= last)) || no "OnePlus curve falls at $x"; last=$v; done; ((last == 100)) || no "OnePlus: full in the sun"
	(($(AUTOBRIGHTNESS_DEFAULT=$op "$a" --curve 100) == 26)) || no "OnePlus at 100 lux"; }
ok "a device's own curve, a broken one is ignored, the OnePlus curve rises to full"
# someone who taught a brightness against the formula keeps the formula; anyone else gets the device's curve and keeps it when teaching
printf 'on=1\ncurve=0:3 100:26 3000:99\n' >"$t/dev"; mkdir -p "$t/c2/omamobile" "$t/d2"; f=$t/c2/omamobile/autobrightness.conf; echo 100 >"$t/d2/lux"
run2() { rm -f "$t/d2/stop"; echo 50 >"$t/d2/out"; XDG_CONFIG_HOME=$t/c2 AUTOBRIGHTNESS_DEFAULT=$t/dev "$a" --fake "$t/d2" 2>/dev/null & p2=$!; }
end2() { touch "$t/d2/stop"; wait $p2; }; at2() { v=$(cat "$t/d2/out"); ((v >= $1 - 3 && v <= $1 + 3)) || no "$2 (got $v, $(xargs <"$f"))"; }
printf 'on=1\nbias=-14\n' >"$f"; run2; sleep 1.5; end2; at2 40 "taught against the formula: stays"
printf 'on=1\n' >"$f"; run2; sleep 1.5; at2 26 "the device's curve"; echo 40 >"$t/d2/out"; sleep 1; end2; run2; sleep 1.5; end2; at2 40 "taught on the device's curve, after a restart"
printf 'on=1\n' >"$f"; chmod 500 "$t/c2/omamobile"; run2; sleep 1.5; kill -0 $p2 || no "dies on a config that can't be written"; end2; chmod 700 "$t/c2/omamobile"; at2 26 "config can't be written"
ok "a taught brightness stays, and a config that can't be written ends nothing"
# the hand wins where the curve is at an end and beyond the 30 a bias can say, until the light changes
for x in "0 20" "0.3 20" "4500 70" "100 80"; do
	read -r l h <<<"$x"; printf 'on=1\n' >"$f"; echo "$l" >"$t/d2/lux"; run2; sleep 2.5; echo "$h" >"$t/d2/out"; sleep 2; at2 "$h" "by hand at $l lux"
	[[ $x != "0 20" ]] || { echo 100 >"$t/d2/lux"; sleep 2; at2 26 "the light came: the curve again"; }
	end2
done
ok "what the hand sets stays, in the dark and in the sun too"
export AUTOBRIGHTNESS_DEFAULT=$t/none
# no sample yet (the proxy's LightLevel 0 before the first reading is not darkness): the screen is left alone
echo 60 >"$d/out"; echo 1 >"$d/lit"; mkdir -p "$XDG_CONFIG_HOME/omamobile"
printf 'on=1\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
"$a" --fake "$d" & pid=$!
sleep 0.8; [[ $(cat "$d/out") == 60 ]] || no "no sample: brightness untouched (got $(cat "$d/out"))"
ok "no sample yet: the screen is left alone"
echo 1000 >"$d/lux"
sleep 3; v=$(cat "$d/out"); (( v >= 74 && v <= 77 )) || no "bright room: rose to about 77 (got $v)"
ok "it ramps up in steps to the bright-room level"
[[ $(cat "$d/claimed") == 1 ]] || no claimed; ok "the sensor is claimed while on and lit"
echo 0 >"$d/lit"; sleep 0.4; [[ $(cat "$d/claimed") == 0 ]] || no released; ok "and released while the screen is off"
echo 1 >"$d/lit"; printf 'on=1\nbias=20\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
sleep 2; v=$(cat "$d/out"); (( v >= 94 )) || no "bias +20 (got $v)"; ok "the bias applies at once"
# the user drags the slider to 60 %: the daemon keeps it and learns the offset (60 - 77 = -17)
sleep 0.3; echo 60 >"$d/out"; sleep 0.5
v=$(cat "$d/out"); b=$(sed -n 's/^bias=//p' "$XDG_CONFIG_HOME/omamobile/autobrightness.conf")
(( v >= 59 && v <= 63 )) || no "slider value kept (got $v)"; (( b >= -19 && b <= -15 )) || no "bias learned (got $b)"
ok "a manual brightness change becomes the new bias (Android-style)"
# the battery saver's limit: held in a bright room; the user's hand moves the limit, not what is learned
c=$XDG_CONFIG_HOME/omamobile/autobrightness.conf; near() { v=$(cat "$d/out"); (( v >= $1 - 2 && v <= $1 + 2 )) || no "$2 (got $v, $(xargs <"$c"))"; }
printf 'on=1\nbias=3\nmax=40\n' >"$c"; sleep 2.5; near 40 "the saver's limit"
echo 60 >"$d/out"; sleep 1.2; near 60 "by hand above the limit"; grep -qx max=60 "$c" && grep -qx bias=3 "$c" || no "above: $(xargs <"$c")"
echo 35 >"$d/out"; sleep 1.2; near 35 "by hand below the limit"; grep -qx max=35 "$c" && grep -qx bias=3 "$c" || no "below: $(xargs <"$c")"
printf 'on=1\nbias=3\n' >"$c"; sleep 2.5; near 80 "without the saver as before it"
ok "the battery saver's limit: moved by hand, and nothing is learned from it"
printf 'on=1\nbias=0\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"; echo 0 >"$d/lux"; sleep 1; echo 6 >"$d/out"; sleep 0.6
[[ $(sed -n 's/^bias=//p' "$XDG_CONFIG_HOME/omamobile/autobrightness.conf") == 0 ]] || no "a change down at the floor taught a bias"
ok "no bias is learned at the floor"
# up to 10 s, not a fixed 0.3 s: at load 20 the file is late, or caught half written (2026-12-22)
echo 0 >"$d/lit"; for _ in $(seq 100); do grep -q '"enabled": true' "$d/state.json" && grep -q '"screen_off": true' "$d/state.json" && break; sleep 0.1; done
grep -q '"enabled": true' "$d/state.json" && grep -q '"screen_off": true' "$d/state.json" || no "state: enabled but screen off"
echo 1 >"$d/lit"; ok "the state file tells screen-off from disabled"
printf 'on=0\nbias=0\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
# released first, then the hand: a tick that had read "on" could still write over it (failed once on a loaded runner)
for _ in $(seq 100); do [[ $(cat "$d/claimed") == 0 ]] && break; sleep 0.1; done
echo 30 >"$d/out"; sleep 0.5
[[ $(cat "$d/out") == 30 && $(cat "$d/claimed") == 0 ]] || no "off: idle and released (brightness $(cat "$d/out"), claimed $(cat "$d/claimed"))"; ok "off: the daemon idles and releases the sensor"
touch "$d/stop"; wait $pid; ok "it stops cleanly"
b=$here/backends/autobrightness.sh; rm -f "$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
[[ $("$b" get on) == off ]] || no "default off"; echo on=1 >"$AUTOBRIGHTNESS_DEFAULT"; [[ $("$b" get on) == on ]] || no "device default on"
# No schema default, so nothing writes "off" over the device's choice: no on= line + device on=1 reads on (the 7T
# state read on:false against the sm8150 on=1, 2026-12-20)
python3 -c 'import sys, tomllib; e = tomllib.load(open(sys.argv[1], "rb"))["display.autobrightness"]; sys.exit("default" in e)' \
  "$here/settings.d/40-input.toml" || no "display.autobrightness has no schema default (the device default rules)"
sed -i "/^on=/d" "$XDG_CONFIG_HOME/omamobile/autobrightness.conf" 2>/dev/null || true; [[ $("$b" get on) == on ]] || no "no on= line and device on=1 reads on"
"$b" set on off; [[ $("$b" get on) == off ]] || no off; "$b" set on on; [[ $("$b" get on) == on ]] || no on
"$b" set bias -15; [[ $("$b" get bias) == -15 && $("$b" get on) == on ]] || no bias; "$b" set bias 40 >/dev/null && no "bias 40"
ok "the setting backend: on/off with a device default, bias -30..30, one file"
# Regression tests: dark/disabled idle backoff, bl_power short-circuit, config mtime cache, report skip while dark
python3 - "$a" "$t" <<'PY' || no "dark/disabled idle behavior"
import importlib.machinery, importlib.util, os, sys, tempfile, time
path, tmp = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader("autobrightness_mod", path)
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)

# 1. next_interval_ms
class Dummy:
    def __init__(self, enabled, lit):
        self.enabled, self.lit = enabled, lit
assert mod.next_interval_ms(Dummy(True, True)) == mod.ACTIVE_MS == 1000
assert mod.next_interval_ms(Dummy(True, False)) == mod.IDLE_MS == 10000
assert mod.next_interval_ms(Dummy(False, True)) == mod.IDLE_MS == 10000
assert mod.next_interval_ms(Dummy(False, False)) == mod.IDLE_MS == 10000

# 2. Hardware.lit() reads bl_power before brightness()
calls = []
hw = object.__new__(mod.Hardware)
hw._sys = lambda name: (calls.append(name), "4")[1] if name == "bl_power" else (calls.append(name), "100")[1]
hw.brightness = lambda: (calls.append("brightness"), 50)[1]
assert hw.lit() is False
assert calls == ["bl_power"], f"expected only bl_power read when dark, got {calls}"
calls.clear()
hw._sys = lambda name: (calls.append(name), "0")[1]
assert hw.lit() is True
assert calls == ["bl_power", "brightness"], f"expected bl_power then brightness when lit, got {calls}"

# 3. Config cache invalidates when replaced
conf = os.path.join(tmp, "cache-test.conf")
mod.CONF = conf
mod.DEFAULT = os.path.join(tmp, "no-default")
with open(conf, "w") as f:
    f.write("on=1\nbias=5\n")
assert mod.read_on() is True and mod.read_bias() == 5
with open(conf + ".new", "w") as f:
    f.write("on=0\nbias=9\n")
os.replace(conf + ".new", conf)
assert mod.read_on() is False and mod.read_bias() == 9

# 4. Controller skips brightness() and repeated report() while staying steadily dark
class SpyHw:
    def __init__(self):
        self.lit_val = False
        self.bri_calls = 0
        self.reports = []
        self.claims = []
    def lit(self):
        return self.lit_val
    def has_light(self):
        return True
    def brightness(self):
        self.bri_calls += 1
        return 42
    def claim(self, on):
        self.claims.append(on)
    def report(self, d):
        self.reports.append(d)

with open(conf, "w") as f:
    f.write("on=1\nbias=0\n")
spy = SpyHw()
ctl = mod.Controller(spy)
ctl.tick()
assert len(spy.reports) == 1 and spy.bri_calls == 0
for _ in range(5):
    ctl.tick()
assert len(spy.reports) == 1, f"expected no extra reports while steadily dark, got {len(spy.reports)}"
assert spy.bri_calls == 0, f"expected 0 brightness() reads while dark, got {spy.bri_calls}"
# Turning lit wakes report and brightness immediately
spy.lit_val = True
ctl.tick()
assert len(spy.reports) == 2 and spy.bri_calls >= 1 and spy.claims == [True]
PY
ok "dark/disabled: 10 s backoff, bl_power short-circuit, config cache, skip report/brightness while dark"
echo "1..$n"
