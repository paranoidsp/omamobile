#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-version against a fake pacman, pacman.log, mirrorlists, device tree and uname: the headline, the package
# filter, channel, last update, pending count (and "unknown" when pacman fails), and --json.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }
cat >"$t/pacman" <<'F'
#!/bin/sh
case "$1" in
  -Q) printf '%s\n' "omamobile-shell 0.2.182-1.15" "omamobile-device-hotdogb 0.1.0-12" "omamobile-device-sm8150-oneplus 0.1.0-22" \
        "squeekboard-omamobile 1.43.1-2" "linux-omamobile 7.3-1" "omarchy 4.1.0-1" "bash 5.3-1" "omamobile-settings 0.2.0-9" ;;
  -Qu) if [ -n "${FAKE_PENDING_FAIL:-}" ]; then exit 2; fi
       [ "${FAKE_PENDING:-2}" = 0 ] && exit 1
       i=0; while [ $i -lt "${FAKE_PENDING:-2}" ]; do echo "pkg$i 1 -> 2"; i=$((i + 1)); done ;;
esac
F
chmod 755 "$t/pacman"
cat >"$t/pacman.log" <<'F'
[2026-12-19T08:20:00+0530] [ALPM] transaction completed
[2026-12-20T18:01:33+0530] [ALPM] upgraded omamobile-device-hotdogb (0.1.0-11 -> 0.1.0-12)
[2026-12-20T18:01:33+0530] [ALPM] transaction completed
[2026-12-20T18:01:39+0530] [ALPM] running 'x.hook'...
F
printf '# c\nServer = https://github.com/x/y/releases/download/testing\n#Server = https://github.com/x/y/releases/download/stable\n' >"$t/sm"
printf 'Server = https://pkgs.omamobile.org/stable/$arch\n' >"$t/om"
printf 'OnePlus 7T\0' >"$t/model"
mkdir "$t/env"; printf 'DEVICE=hotdogb\n' >"$t/env/device.env"
export OMV_PACMAN=$t/pacman OMV_PACMAN_LOG=$t/pacman.log OMV_MIRRORLISTS="$t/omamobile-sm8150-mirrorlist:$t/omamobile-mirrorlist" \
  OMV_MODEL_FILE=$t/model OMV_ENV_GLOB="$t/env/*.env" OMV_UNAME=7.0.0-sm8150-omamobile-r8
cp "$t/sm" "$t/omamobile-sm8150-mirrorlist"; cp "$t/om" "$t/omamobile-mirrorlist"
v=$here/bin/omamobile-version
out=$("$v")
[[ $(head -1 <<<"$out") == "omamobile on OnePlus 7T (hotdogb): device 0.1.0-22 · shell 0.2.182-1.15 · kernel r8" ]] || no "headline: $(head -1 <<<"$out")"
ok "headline: model, codename, glue device version, shell, kernel tag"
grep -q '^  omamobile-device-hotdogb  *0.1.0-12$' <<<"$out" && grep -q '^  squeekboard-omamobile ' <<<"$out" && grep -q '^  linux-omamobile ' <<<"$out" || no "package list"
! grep -qE '^  (bash|omarchy) ' <<<"$out" || no "package list leaked a non-omamobile package"
ok "package list is only omamobile-*, squeekboard-omamobile and linux-omamobile"
grep -q '^Kernel    7.0.0-sm8150-omamobile-r8$' <<<"$out" || no "kernel line"; ok "kernel line is uname -r"
grep -q '^Channel   testing (omamobile-sm8150), stable (omamobile)$' <<<"$out" || no "channel: $out"; ok "channel from the active Server lines (commented ones ignored)"
grep -q '^Updated   2026-12-20 18:01 +0530$' <<<"$out" || no "updated"; ok "last update is the last completed transaction"
grep -q '^Pending   2 updates$' <<<"$out" || no "pending"; ok "pending count from pacman -Qu (no -Sy)"
[[ $(FAKE_PENDING=0 "$v" | grep '^Pending') == "Pending   up to date" ]] || no "up to date"; ok "no pending updates reads 'up to date'"
[[ $(FAKE_PENDING=1 "$v" | grep '^Pending') == "Pending   1 update" ]] || no "singular"; ok "one pending update is singular"
[[ $(FAKE_PENDING_FAIL=1 "$v" | grep '^Pending') == "Pending   unknown" ]] || no "pending unknown"; ok "pacman failing reads 'unknown', not 0"
j=$("$v" --json)
python3 - "$j" <<'P' || no "json"
import json, sys
d = json.loads(sys.argv[1])
assert d["model"] == "OnePlus 7T" and d["codename"] == "hotdogb" and d["device"] == "0.1.0-22" and d["shell"] == "0.2.182-1.15"
assert d["kernel_tag"] == "r8" and d["channel"] == "testing" and d["pending"] == 2 and d["omarchy"] == "4.1.0-1"
assert d["packages"]["omamobile-settings"] == "0.2.0-9" and "bash" not in d["packages"]
assert d["text"].startswith(d["headline"]) and d["last_update"] == "2026-12-20T18:01:33+0530"
P
ok "--json carries the same facts, plus the text for Copy"
# a phone with no device tree, no mirrorlists, no log still prints something useful and exits 0
OMV_MODEL_FILE=$t/none OMV_MIRRORLISTS=$t/none OMV_PACMAN_LOG=$t/none OMV_ENV_GLOB="$t/none/*" OMV_UNAME=6.1.0 "$v" >"$t/bare" || no "bare exit"
head -1 "$t/bare" | grep -c '^omamobile on Unknown device: .*kernel 6.1.0$' >/dev/null || no "bare headline: $(head -1 "$t/bare")"
ok "missing device tree, mirrorlists and log degrade without failing"
echo "1..$n"
