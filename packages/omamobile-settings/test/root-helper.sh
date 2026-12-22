#!/bin/bash
# SPDX-License-Identifier: MIT
# The S4 root helper's allowlist, in a staging prefix (nothing on this machine is changed): built-in actions write
# what they should, owner-declared actions run with {value}, and anything outside the allowlist is refused.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export OMAMOBILE_SETTINGS_ROOT_PREFIX=$t
h=$here/libexec/root-helper
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }
refuse() { if "$h" "$1" 2>/dev/null; then no "accepted $1"; fi; }

"$h" wifi_powersave:on 2>/dev/null; grep -qx 'wifi.powersave=3' "$t/etc/NetworkManager/conf.d/zzz-omamobile-settings-wifi-powersave.conf" || no "powersave on"
"$h" wifi_powersave:off 2>/dev/null; grep -qx 'wifi.powersave=2' "$t/etc/NetworkManager/conf.d/zzz-omamobile-settings-wifi-powersave.conf" || no "powersave off"
ok "wifi_powersave writes NetworkManager's conf.d file, sorting last"
if [[ -f /usr/share/zoneinfo/Asia/Kolkata ]] && timedatectl list-timezones >/dev/null 2>&1; then
  "$h" timezone:Asia/Kolkata 2>/dev/null || no "a real time zone"; ok "timezone accepts a listed zone"
fi
refuse timezone:Mars/Olympus; refuse timezone:../../etc/shadow; refuse timezone:/etc/passwd
ok "timezone refuses unknown zones and paths"
"$h" location:off 2>/dev/null; c=$t/etc/geoclue/conf.d/99-omamobile-settings-location.conf
[[ $(grep -c '^enable=false' "$c") -ge 6 ]] || no "location off"
"$h" location:on 2>/dev/null; [[ ! -e $c ]] || no "location on"; ok "location off disables geoclue's sources; on removes that"
"$h" update_channel:development 2>/dev/null || no "channel"; refuse update_channel:evil; ok "update_channel takes only its three names"

mkdir -p "$t/usr/share/omamobile/settings-root.d" "$t/usr/bin"
printf '#!/bin/sh\necho "$@" > "%s/ran"\n' "$t" >"$t/usr/bin/heartbeat"; chmod 755 "$t/usr/bin/heartbeat"
echo 'heartbeat (lab|carry|off) /usr/bin/heartbeat set {value}' >"$t/usr/share/omamobile/settings-root.d/50-dev.conf"
"$h" heartbeat:carry 2>/dev/null; [[ $(cat "$t/ran") == "set carry" ]] || no "declared action"
ok "an owner package's declared action runs its command with the value"
refuse heartbeat:turbo; ok "a declared action refuses a value outside its pattern"
dev=$here/../omamobile-device-sm8150-oneplus/settings-root.d/50-sm8150-oneplus.conf
if [[ -f $dev ]]; then   # the OnePlus package's real declarations, with stand-in commands
  cp "$dev" "$t/usr/share/omamobile/settings-root.d/"
  for c in omamobile-sm8150-heartbeat omamobile-sm8150-charge-limit; do
    printf '#!/bin/sh\necho "%s $*" > "%s/ran"\n' "$c" "$t" >"$t/usr/bin/$c"; chmod 755 "$t/usr/bin/$c"
  done
  "$h" heartbeat:lab 2>/dev/null; "$h" charge_limit:80 2>/dev/null
  [[ $(cat "$t/ran") == "omamobile-sm8150-charge-limit set 80" ]] || no "sm8150 declarations"
  refuse charge_limit:100; ok "the OnePlus package's declarations work and keep to their values"
fi
cp "$here/settings-root.d/15-battery-history.conf" "$t/usr/share/omamobile/settings-root.d/"
printf '#!/bin/sh\necho "$*" > "%s/ran"\n' "$t" >"$t/usr/bin/omamobile-battery"; chmod 755 "$t/usr/bin/omamobile-battery"
# every value of every range, against the settings' own min and max
python3 - "$here/settings.d/15-battery-history.toml" "$here/settings-root.d/15-battery-history.conf" <<'EOF' || no "battery history ranges"
import re, sys, tomllib
entries, actions = tomllib.load(open(sys.argv[1], "rb")), {l.split()[0]: l.split() for l in open(sys.argv[2]) if not l.startswith("#")}
assert len(entries) == len(actions) == 4
for sid, s in entries.items():
    a = actions[s["set"][1]]
    got = {v for v in range(0, 12000) if re.fullmatch(a[1], str(v))}
    assert got == set(range(s["min"], s["max"] + 1)), sid
    assert not re.fullmatch(a[1], "0" + str(s["min"])) and a[5] == s["get_path"] and s["default"] in s["choices"], sid
    assert all(s["min"] <= c <= s["max"] for c in s["choices"]) and s["choices"][-1] == s["max"] and s["choices"][0] == s["min"], sid
EOF
"$h" battery_history_limit:200 2>/dev/null; [[ $(cat "$t/ran") == "config set history_limit 200" ]] || no "battery history limit"
"$h" battery_measure_off:900 2>/dev/null; [[ $(cat "$t/ran") == "config set measure_screen_off 900" ]] || no "battery measure"
for v in 0 5 49 1001 5000 50MB 050; do refuse "battery_history_limit:$v"; done
[[ $(cat "$t/ran") == "config set measure_screen_off 900" ]] || no "a refused value reached the recorder"
ok "the battery history settings reach the recorder, and nothing outside their ranges does"
refuse nosuch:on; refuse 'Bad:on'; refuse 'wifi_powersave'; refuse 'wifi_powersave:-rf'; refuse 'wifi_powersave:on;id'
refuse 'heartbeat:lab x'; refuse 'heartbeat:'
ok "unknown actions, options, shell syntax and empty values are refused"
[[ $(grep -c 'polkit.Result.YES' "$here/vendor/polkit/50-omamobile-settings-root.rules") == 1 ]] || no "one grant"
grep -q 'ExecStart=/usr/lib/omamobile-settings/root-helper %I$' "$here/vendor/systemd/system/omamobile-settings-root@.service" || no "unit"
ok "the polkit rule grants one thing: starting the helper's unit"
if command -v node >/dev/null; then
  node -e '
    const fs=require("fs"); let rule; const polkit={Result:{YES:"yes"}, addRule:f=>rule=f};
    eval(fs.readFileSync(process.argv[1],"utf8"));
    const ask=(u,verb="start",local=true)=>rule({id:"org.freedesktop.systemd1.manage-units",lookup:k=>({unit:u,verb})[k]},{local,active:true});
    const esc=require("child_process").execFileSync("systemd-escape",["--template=omamobile-settings-root@.service","update_channel:stable"]).toString().trim();
    if (ask(esc)!=="yes") throw "escaped unit";
    if (ask("omamobile-settings-root@timezone:Asia-Kolkata.service")!=="yes") throw "tz";
    for (const u of ["sshd.service","omamobile-settings-root@x.service.d","omamobile-settings-root@a:b.service.x"]) if (ask(u)) throw u;
    if (ask(esc,"stop")) throw "stop"; if (ask(esc,"start",false)) throw "remote";
  ' "$here/vendor/polkit/50-omamobile-settings-root.rules" || no "polkit rule"
  ok "the polkit rule matches escaped helper units only, start only, local only"
fi
echo "1..$n"
