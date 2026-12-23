#!/bin/bash
# SPDX-License-Identifier: MIT
# plugins/omamobile.quicksettings/wifi-share.sh with a stand-in omarchy-shell. About 12 s.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/run" "$t/drm/card0-DSI-1"
cat >"$t/bin/omarchy-shell" <<'X'
#!/bin/sh
[ "$2" = isLocked ] && { cat "$T/locked"; exit 0; }
echo "$*" >>"$T/said"
X
chmod +x "$t/bin/omarchy-shell"
export T=$t PATH=$t/bin:$PATH XDG_RUNTIME_DIR=$t/run OMAMOBILE_DRM=$t/drm
s=$here/../plugins/omamobile.quicksettings/wifi-share.sh
fail() { echo "not ok - wifi-share: $1" >&2; cat "$t/said" >&2 || true; exit 1; }
fresh() { : >"$t/said"; echo false >"$t/locked"; echo On >"$t/drm/card0-DSI-1/dpms"; }
hidden() { grep -cx 'shell hide omarchy.wifiqr' "$t/said" || true; }
fresh; echo true >"$t/locked"; sh "$s" wlan0 && fail "opened while locked"; [[ ! -s $t/said ]] || fail "opened while locked"
fresh; : >"$t/locked"; sh "$s" wlan0 && fail "opened without an answer about the lock"; [[ ! -s $t/said ]] || fail "opened without an answer"
fresh; sh "$s" 'x"y' && fail "took a bad interface"; [[ ! -s $t/said ]] || fail "took a bad interface"
for how in locked dark stopped; do
  fresh; sh "$s" wlan0 & p=$!; sleep 1.5
  [[ $(cat "$t/said") == 'shell summon omarchy.wifiqr {"iface":"wlan0"}' ]] || fail "summon"
  case $how in locked) echo true >"$t/locked" ;; dark) echo Off >"$t/drm/card0-DSI-1/dpms" ;; stopped) kill $p ;; esac
  wait $p || true; [[ $(hidden) == 1 ]] || fail "still there when $how"
done
fresh; OMAMOBILE_WIFI_SHARE_S=1 sh "$s" wlan0; [[ $(hidden) == 1 ]] || fail "still there after its time"
fresh; sh "$s" wlan0 & p=$!; sleep .5; OMAMOBILE_WIFI_SHARE_S=3 sh "$s" wlan0 & q=$!
wait $p; [[ $(hidden) == 0 ]] || fail "the first took the second's card away"; wait $q; [[ $(hidden) == 1 ]] || fail "the second"
echo "ok - Wi-Fi as a QR code: only unlocked, gone with the lock, the screen and after its time"
