#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-update and its stand-ins against fakes: no sudo, pacman, network,
# systemd or Omarchy command of this machine is run. Uses the real `script`
# (util-linux) for the pty. The one socket opened is to a web server this
# test starts on 127.0.0.1, for the index probe's own answers.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
PKG=$PWD
failures=0
ok() { if eval "$2"; then echo "ok - $1"; else echo "not ok - $1"; failures=$((failures + 1)); fi; }

t=$(mktemp -d)
trap 'pkill -f "$t/" 2>/dev/null; rm -rf "$t"' EXIT
fake=$t/fake
mkdir -p "$fake" "$t/home" "$t/run" "$t/real" "$t/power"
export HOME=$t/home XDG_RUNTIME_DIR=$t/run XDG_STATE_HOME=$t/home/.local/state
export OMAMOBILE_OMARCHY_LIB=$PKG/lib OMAMOBILE_OMARCHY_LOG=$t/omarchy-update.log
export OMAMOBILE_UPDATE_GUARD=$t/no-guard OMAMOBILE_SUDO=$fake/sudo OMAMOBILE_SYSTEMD_RUN=$fake/systemd-run OMAMOBILE_SYSTEMCTL=$fake/systemctl
export OMAMOBILE_CHECKUPDATES=$fake/checkupdates OMAMOBILE_PACMAN=$fake/pacman OMAMOBILE_OMARCHY_UPDATE=$fake/omarchy-update
export OMAMOBILE_PACMAN_CONF=$t/pacman.conf OMAMOBILE_POWER_SUPPLY=$t/power OMAMOBILE_PATCH_STATUS=$t/patch-status.json
export OMAMOBILE_REAL_BIN=$t/real OMAMOBILE_MODULES_DIR=$t/modules OMAMOBILE_NOTIFY=$fake/notify
export OMARCHY_PATH=$t/omarchy CHECKUPDATES_DB=$t/checkup-db
export OMAMOBILE_MIRRORLIST=$t/omamobile-mirrorlist OMAMOBILE_LOCAL_REPO=$t/localrepo
export OMAMOBILE_PACMAN_SYNC=$t/sync OMAMOBILE_CHECKUP_DBS="$t/checkup-db*"
# The device packages' mirrorlist, as shipped (stable on)
packaged_mirrorlist() {
  printf '# Where pacman gets packages\nServer = https://pkgs.omamobile.org/stable/$arch\n#Server = https://pkgs.omamobile.org/development/$arch\n#Server = file:///var/lib/omamobile/repo/$arch\n'
}
packaged_mirrorlist >"$OMAMOBILE_MIRRORLIST"
export OMAMOBILE_BOOT_UPDATE=$fake/omamobile-boot-update OMAMOBILE_BOOT_UPDATE_CONF=$t/boot-update.conf
export PATH=$fake:/usr/bin:/bin
calls=$t/calls

# ---------------------------------------------------------------- fakes
cat >"$fake/sudo" <<EOF
#!/bin/bash
echo "sudo \$*" >>"$calls"
if [[ \$1 == -S ]]; then read -r pw; [[ \$pw == 1234 ]] || exit 1; touch "$t/sudo-ok"; exit 0; fi
if [[ \$1 == -n ]]; then [[ -f "$t/sudo-ok" ]] || exit 1; shift; fi
[[ \${1:-} == -v ]] && exit 0
"\$@"
EOF
cat >"$fake/systemd-run" <<EOF
#!/bin/bash
echo "systemd-run \$*" >>"$calls"
while [[ \$1 != -- ]]; do shift; done; shift
if [[ -e "$t/ask" ]]; then python3 -I "$t/update-fixture.py" status --json >"$t/status-asked.json"; fi
if [[ -e "$t/steal" ]]; then flock "$XDG_RUNTIME_DIR/omamobile-update/run.lock" sleep 12 >/dev/null 2>&1 & sleep 0.5; fi
setsid "\$@" </dev/null >"$t/unit.out" 2>&1 &
EOF
printf '#!/bin/bash\nexit 3\n' >"$fake/systemctl"
# the check's one retry: no real waiting, and a network the test sets
printf '#!/bin/bash\necho "nm-online $*" >>"%s"\n' "$calls" >"$fake/nm-online"
printf '#!/bin/bash\ncat "%s/net" 2>/dev/null || echo connected\n' "$t" >"$fake/nmcli"
chmod +x "$fake/nm-online" "$fake/nmcli"
export OMAMOBILE_UPDATE_KEYS=$t/no-update-keys
export OMAMOBILE_NM_ONLINE=$fake/nm-online OMAMOBILE_NMCLI=$fake/nmcli OMAMOBILE_RETRY_SETTLE=0
cat >"$fake/checkupdates" <<EOF
#!/bin/bash
if [[ -e "$t/sync-fail-once" ]]; then rm "$t/sync-fail-once"; echo "==> ERROR: Cannot fetch updates" >&2; exit 1; fi
if [[ -e "$t/sync-fail" ]]; then cat "$t/sync-fail" >&2; exit 1; fi
cat "$t/updates" 2>/dev/null
[[ -s "$t/updates" ]] || exit 2
EOF
cat >"$fake/pacman" <<EOF
#!/bin/bash
case "\$1" in
  -Q) [[ \$2 == omarchy ]] && echo "omarchy 4.0.4-2" || exit 1 ;;
  -Sup) if [[ -s "$t/plan-fail" ]]; then cat "$t/plan-fail" >&2; exit 1; fi; cat "$t/plan" 2>/dev/null ;;
  -Sl) echo "omamobile omarchy 4.5.0-3"; [[ ! -e "$t/has-installed" ]] || echo "omarchy omarchy 4.0.4-2"; [[ ! -e "$t/guard-ours" ]] || while read -r n _ _ v; do echo "omamobile-sm8150 \$n \$v"; done <"$t/guard-ours" ;;
  -Spdd) [[ "\$*" != *" omarchy/omarchy"* ]] || echo "omarchy 4.0.4-2 omarchy-4.0.4-2-aarch64.pkg.tar.zst"
     [[ "\$*" != *omamobile-sm8150/omamobile-omarchy* ]] || { v=\$(sed -n 's/^omamobile-omarchy .* //p' "$t/guard-ours"); echo "omamobile-omarchy \$v omamobile-omarchy-\$v-any.pkg.tar.zst"; }
     [[ "\$*" != *omamobile-sm8150/omarchy* ]] || { v=\$(sed -n 's/^omarchy .* //p' "$t/guard-ours"); echo "omarchy \$v omarchy-\$v-aarch64.pkg.tar.zst"; exit; }
     while read -r n v; do echo "\$n \$v \$n-\$v-aarch64.pkg.tar.zst"; done <"$t/\$([[ -e $t/newer ]] && echo newer || echo plan)" ;;
  -Swdd) echo "pacman \$*" >>"$calls"
     if [[ "\$*" == *omamobile-sm8150/omarchy* ]]; then v=\$(sed -n 's/^omarchy .* //p' "$t/guard-ours"); : >"$t/pkgcache/omarchy-\$v-aarch64.pkg.tar.zst"; fi
     while read -r n v; do : >"$t/pkgcache/\$n-\$v-aarch64.pkg.tar.zst"; done <"$t/\$([[ -e $t/newer ]] && echo newer || echo plan)" ;;
  -Qmq) echo some-aur-thing ;;
  -Qtdq) echo orphan-lib ;;
  *) echo "pacman \$*" >>"$calls" ;;
esac
EOF
# The trial run of the phone's patches on another Omarchy
cat >"$fake/patches" <<EOF
#!/bin/bash
echo "patches \$*" >>"$calls"
[[ \$1 != apply ]] || { [[ ! -e "$t/applied" ]] || cp "$t/applied" "$t/patch-status.json"; exit 0; }
if [[ -e "$t/trial" ]]; then cat "$t/trial"; exit "\$(cat "$t/trial-rc")"; fi
echo '{"result": "ok"}'
EOF
export OMAMOBILE_PATCHES=$fake/patches
export OMAMOBILE_PKG_CACHE=$t/pkgcache
mkdir -p "$t/pkgcache"
# Omarchy's update, reduced to the calls it makes by name
cat >"$fake/omarchy-update" <<EOF
#!/bin/bash
echo "omarchy-update \$* OMARCHY_UPDATE_LOGGED=\$OMARCHY_UPDATE_LOGGED OMAMOBILE_UPDATE=\$OMAMOBILE_UPDATE" >>"$calls"
echo "omarchy-update OMARCHY_PATH=\${OMARCHY_PATH-unset}" >>"$calls"
for c in omarchy-snapshot omarchy-update-aur-pkgs omarchy-update-orphan-pkgs omarchy-migrate omarchy-update-restart omarchy-update-boot sudo; do
  echo "resolve \$c \$(command -v \$c)" >>"$calls"
done
omarchy-snapshot create; echo "snapshot rc \$?" >>"$calls"
echo -e "\e[32m\nUpdate system packages\e[0m"
printf 'downloading 10%%\rdownloading 50%%\rdownloading 100%%\n'
sudo env OMARCHY_UPDATE_PACMAN=1 pacman -Syu --noconfirm || exit 1
while [[ -e "$t/hold" ]]; do sleep 0.1; done
omarchy-migrate
omarchy-update-aur-pkgs
omarchy-update-orphan-pkgs
omarchy-update-restart
exit \${FAKE_UPDATE_RC:-0}
EOF
printf '#!/bin/bash\necho "real-migrate $*" >>"%s"\n' "$calls" >"$t/real/omarchy-migrate"
printf '#!/bin/bash\necho "real-snapshot $*" >>"%s"\n' "$calls" >"$t/real/omarchy-snapshot"
printf '#!/bin/bash\necho "restart-shell" >>"%s"\n' "$calls" >"$fake/omarchy-restart-shell"
printf '#!/bin/bash\nrm -f "$HOME/.local/state/omarchy/$1"\n' >"$fake/omarchy-state"
printf '#!/bin/bash\necho "restart-waybar" >>"%s"\n' "$calls" >"$fake/omarchy-restart-waybar"
printf '#!/bin/bash\nexit 1\n' >"$fake/pgrep"
printf '#!/bin/bash\necho "notify $*" >>"%s"\n' "$calls" >"$fake/notify"
cat >"$fake/omarchy-update-available" <<EOF
#!/bin/bash
[[ -f "$t/available" ]] || { echo "Omarchy is up to date"; exit 1; }
cat "$t/available"
EOF
# omamobile-boot-update's read-only preflight, answering from $t/preflight
cat >"$fake/omamobile-boot-update" <<EOF
#!/bin/bash
echo "boot-update \$*" >>"$calls"
[[ \$1 == preflight ]] || exit 9
cat "$t/preflight"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["ok"] else 1)' "$t/preflight"
EOF
chmod +x "$fake"/* "$t/real"/*

battery() { # PERCENT STATUS ONLINE
  rm -rf "$t/power"/*
  mkdir -p "$t/power/battery" "$t/power/usb"
  echo Battery >"$t/power/battery/type"; echo 1 >"$t/power/battery/present"
  echo "$1" >"$t/power/battery/capacity"; echo "$2" >"$t/power/battery/status"
  echo USB >"$t/power/usb/type"; echo "$3" >"$t/power/usb/online"
}
good_conf() { printf '[options]\nArchitecture = aarch64\n\n[omamobile]\nInclude = x\n\n[omarchy]\nServer = y\n\n[core]\n[extra]\n[alarm]\n[aur]\n' >"$t/pacman.conf"; }
mkdir -p "$t/modules/$(uname -r)" "$t/omarchy/migrations" "$HOME/.local/state/omarchy/migrations"
printf 'echo "Rebuild the Limine entries"\nsudo limine-update\n' >"$t/omarchy/migrations/1790000001.sh"
printf 'echo "Tweak the bar"\ntrue\n' >"$t/omarchy/migrations/1790000002.sh"
printf 'echo "Prioritize the Omarchy package repository"\nif ! cmp -s /etc/pacman.conf "$pacman_config"; then\n  sudo cp -a /etc/pacman.conf /etc/pacman.conf.bak\n  sudo install -m 644 -o root -g root "$pacman_config" /etc/pacman.conf\nfi\n' >"$t/omarchy/migrations/1790000004.sh"
printf 'echo "Old one"\nsudo limine-update\n' >"$t/omarchy/migrations/1700000000.sh"
touch "$HOME/.local/state/omarchy/migrations/1700000000.sh"
echo "omarchy 4.0.4-2 -> 4.0.5-1" >"$t/updates"
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"
echo '{"result": "ok", "applied": ["0003-x.patch"], "upstream": ["0000-y.patch"], "omarchy": "omarchy 4.0.4-2", "time": "2099-01-01T00:00:00+00:00"}' >"$t/patch-status.json"
# Mock host disk capacity inside the fixture interpreter, not through a new
# production bypass flag. The runtime's 10 GiB rule stays unchanged.
export OMAMOBILE_UPDATE_REAL_SOURCE=$PKG/bin/omamobile-update
cat >"$t/update-fixture.py" <<'PYCODE'
#!/usr/bin/python3 -I
import os, runpy, sys
scope = runpy.run_path(os.environ["OMAMOBILE_UPDATE_REAL_SOURCE"], run_name="update_fixture")
scope["check"].__globals__["free_bytes"] = lambda: 20 * 1024 ** 3
# The channel's index is never asked of a real server here: the probe logs
# the address and answers from the fixture's index-answer file ("missing":
# the server says 404). OMAMOBILE_TEST_REAL_PROBE leaves the real probe in,
# for the checks that aim it at this test's own web server.
def fake_index_missing(url, t=os.environ["OMAMOBILE_TEST_DIR"]):
    with open(os.path.join(t, "probes"), "a") as f:
        f.write(url + "\n")
    try:
        with open(os.path.join(t, "index-answer")) as f:
            return f.read().strip() == "missing"
    except OSError:
        return False
if not os.environ.get("OMAMOBILE_TEST_REAL_PROBE"):
    scope["check"].__globals__["index_missing"] = fake_index_missing
# The run starts itself again (the unit, then inside script's pty) by its
# own path: that is this fixture, so those processes get the stand-ins too
scope["check"].__globals__["__file__"] = os.path.abspath(__file__)
globals().update({k: v for k, v in scope.items() if not k.startswith("__")})
if __name__ == "__main__":
    sys.exit(scope["main"](sys.argv[1:]))
PYCODE
U=$t/update-fixture.py
chmod +x "$U"   # the unit runs it by path
export OMAMOBILE_TEST_DIR=$t

wait_done() {
  for _ in $(seq 600); do grep -cP '^state\tdone' "$XDG_RUNTIME_DIR/omamobile-update/events" >/dev/null 2>&1 && return 0; sleep 0.1; done
  return 1
}

# ---------------------------------------------------------------- checks
good_conf
ok "repository order: [omamobile] first passes" '[[ -z $(python3 -I -B -c "import importlib.machinery as m, importlib.util as u; l=m.SourceFileLoader(\"u\", \"$U\"); s=u.spec_from_loader(\"u\", l); x=u.module_from_spec(s); l.exec_module(x); print(x.repository_order())") ]]'
printf '[options]\n[omarchy]\n[omamobile]\n[core]\n' >"$t/pacman.conf"
out=$(python3 -I "$U" check --json --offline)
ok "repository order: [omarchy] before [omamobile] blocks" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and not d[\"repositories_ok\"]" "$out"'
printf '[options]\n[omamobile]\n[core]\n[omarchy]\n' >"$t/pacman.conf"
out=$(python3 -I "$U" check --json --offline)
ok "repository order: [core] before [omarchy] blocks" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert \"[core]\" in d[\"repositories\"]" "$out"'
for ch in edge rc; do
  printf '[options]\n[omamobile]\nInclude = x\n\n[omarchy]\nSigLevel = Optional TrustAll\nServer = https://pkgs.omarchy.org/%s/$arch\n\n[core]\n' "$ch" >"$t/pacman.conf"
  out=$(python3 -I "$U" check --json --offline)
  ok "channel: [omarchy] on $ch blocks, with the fix" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and \"pkgs.omarchy.org/stable/\" in d[\"repositories\"] and sys.argv[2] + \" channel\" in d[\"repositories\"]" "$out" "$ch"'
done
printf '[options]\n[omamobile]\nInclude = x\nServer = https://pkgs.omarchy.org/edge/$arch\n\n[omarchy]\nServer = https://pkgs.omarchy.org/stable/$arch\n\n[core]\n' >"$t/pacman.conf"
out=$(python3 -I "$U" check --json --offline)
ok "channel: stable passes, whatever another section points at" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"repositories_ok\"]" "$out"'
good_conf

# The [omamobile] channel: reported by check, switched by "channel"
out=$(python3 -I "$U" check --json --offline)
ok "channel: check reports stable" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"channel\"][\"name\"] == \"stable\" and d[\"channel\"][\"server\"] == \"https://pkgs.omamobile.org/stable/\$arch\"" "$out"'
ok "channel: check prints it" 'python3 -I "$U" check --offline | grep -cx "Channel: stable (https://pkgs.omamobile.org/stable/\$arch)" >/dev/null'
mkdir -p "$t/sync" "$t/checkup-db/sync"
touch "$t/sync/omamobile.db" "$t/sync/omamobile.db.sig" "$t/sync/omarchy.db" "$t/checkup-db/sync/omamobile.db"
python3 -I "$U" channel development >/dev/null
ok "channel: development turns its line on and stable off" '[[ $(grep "^Server" "$OMAMOBILE_MIRRORLIST") == "Server = https://pkgs.omamobile.org/development/\$arch" ]] && grep -cx "#Server = https://pkgs.omamobile.org/stable/\$arch" "$OMAMOBILE_MIRRORLIST" >/dev/null'
ok "channel: the old channel's index is dropped, other repositories' kept" '[[ ! -e $t/sync/omamobile.db && ! -e $t/sync/omamobile.db.sig && ! -e $t/checkup-db/sync/omamobile.db && -e $t/sync/omarchy.db ]]'
ok "channel: with no name it reports" '[[ $(python3 -I "$U" channel --json) == "{\"error\": \"\", \"name\": \"development\", \"server\": \"https://pkgs.omamobile.org/development/\$arch\"}" ]]'
rc=0; python3 -I "$U" channel local 2>"$t/err" || rc=$?
ok "channel: local needs a repository on the phone" '[[ $rc == 1 ]] && grep -c "tools/repo-push" "$t/err" >/dev/null && grep -c "^Server = https://pkgs.omamobile.org/development/" "$OMAMOBILE_MIRRORLIST" >/dev/null'
mkdir -p "$t/localrepo/aarch64" && touch "$t/localrepo/aarch64/omamobile.db"
python3 -I "$U" channel local >/dev/null
ok "channel: local, once there is a repository" '[[ $(python3 -I "$U" check --json --offline | python3 -c "import json,sys; print(json.load(sys.stdin)[\"channel\"][\"name\"])") == local ]]'
python3 -I "$U" channel stable >/dev/null
ok "channel: back to stable gives the packaged file again (pacman then sees it unchanged)" 'cmp -s "$OMAMOBILE_MIRRORLIST" <(packaged_mirrorlist)'
rc=0; python3 -I "$U" channel edge 2>/dev/null || rc=$?
ok "channel: only stable, development or local" '[[ $rc == 2 ]] && cmp -s "$OMAMOBILE_MIRRORLIST" <(packaged_mirrorlist)'
printf '# Where pacman gets packages\nServer = file:///var/lib/omamobile/repo/$arch\n' >"$OMAMOBILE_MIRRORLIST"
python3 -I "$U" channel development >/dev/null
ok "channel: an old-style file gains the line, the old one commented" '[[ $(grep -c "^Server" "$OMAMOBILE_MIRRORLIST") == 1 ]] && grep -cx "Server = https://pkgs.omamobile.org/development/\$arch" "$OMAMOBILE_MIRRORLIST" >/dev/null && grep -cx "#Server = file:///var/lib/omamobile/repo/\$arch" "$OMAMOBILE_MIRRORLIST" >/dev/null'
printf 'Server = https://mirror.example/omamobile/$arch\n' >"$OMAMOBILE_MIRRORLIST"
ok "channel: a custom server is reported as custom" '[[ $(python3 -I "$U" channel --json | python3 -c "import json,sys; print(json.load(sys.stdin)[\"name\"])") == custom ]]'
printf '# nothing\n' >"$OMAMOBILE_MIRRORLIST"
out=$(python3 -I "$U" check --json --offline)
ok "channel: a mirrorlist without a Server line blocks the update" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and d[\"channel\"][\"name\"] == \"none\"" "$out"'
packaged_mirrorlist >"$OMAMOBILE_MIRRORLIST"

battery 20 Discharging 0
out=$(python3 -I "$U" check --json --offline)
ok "battery 20%, unplugged: blocked" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"battery_ok\"] and not d[\"ok\"] and \"20%\" in d[\"blockers\"][0]" "$out"'
# A paired controller's battery (scope Device) sorts first and is full: the
# phone's own 20 % still counts, and the controller doesn't make it "charging"
battery 20 Discharging 0
mkdir -p "$t/power/aa-controller-battery"
echo Battery >"$t/power/aa-controller-battery/type"; echo 1 >"$t/power/aa-controller-battery/present"
echo Device >"$t/power/aa-controller-battery/scope"
echo 100 >"$t/power/aa-controller-battery/capacity"; echo Full >"$t/power/aa-controller-battery/status"
out=$(python3 -I "$U" check --json --offline)
ok "battery 20% with a full controller paired: still blocked" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"battery\"][\"percent\"] == 20 and not d[\"battery\"][\"charging\"] and not d[\"battery_ok\"]" "$out"'
# A USB-C source on a kernel with TCPM and no charger driver: the port's
# tcpm-source-psy is online, nothing charges. Still blocked.
battery 20 Discharging 0
mkdir -p "$t/power/tcpm-source-psy-2-0025"
echo USB >"$t/power/tcpm-source-psy-2-0025/type"; echo 1 >"$t/power/tcpm-source-psy-2-0025/online"
out=$(python3 -I "$U" check --json --offline)
ok "battery 20%, only TCPM's port supply online: still blocked" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"battery\"][\"charging\"] and not d[\"battery_ok\"]" "$out"'
battery 20 Discharging 1
out=$(python3 -I "$U" check --json --offline)
ok "battery 20%, charger in: fine" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"battery_ok\"] and d[\"battery\"][\"charging\"]" "$out"'
battery 64 Discharging 0
out=$(python3 -I "$U" check --json)
ok "check: updates, omarchy line, patches, credential" 'python3 -c "
import json,sys; d=json.loads(sys.argv[1])
assert d[\"ok\"], d[\"blockers\"]
assert d[\"omarchy_update\"] == \"omarchy 4.0.4-2 -> 4.0.5-1\" and d[\"update_count\"] == 2
assert d[\"patches\"][\"upstream\"] == [\"0000-y.patch\"] and d[\"credential\"] == \"pin\"
assert d[\"omarchy\"] == \"4.0.4-2\" and d[\"release_notes\"].startswith(\"https://\")
" "$out"'
printf 'omarchy 4.0.5-1\nlinux-aarch64 7.3-1\nlimine 9.0-1\nlinux-firmware-other 1-1\nlinux-api-headers 7-1\n' >"$t/plan"
out=$(python3 -I "$U" check --json)
ok "check: kernels and bootloaders in the plan block, firmware and headers don't" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"boot_packages\"] == [\"limine\", \"linux-aarch64\"] and not d[\"ok\"]" "$out"'
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"
# A plan pacman can't make (#433: [omarchy]'s aquamarine 0.15.1 without the so=15
# our Hyprland needs) is a refusal with pacman's reason, never the plain list
printf "error: failed to prepare transaction (could not satisfy dependencies)\n:: unable to satisfy dependency 'libaquamarine.so=15-64' required by hyprland\n" >"$t/plan-fail"
out=$(python3 -I "$U" check --json)
ok "check: a plan pacman can't make blocks, with pacman's reason" 'python3 -c "
import json,sys; d=json.loads(sys.argv[1]); b=\" \".join(d[\"blockers\"])
assert not d[\"ok\"] and \"can\x27t plan this update\" in b and \"libaquamarine.so=15-64\" in b, d[\"blockers\"]
" "$out"'
rm -f "$t/plan-fail"

# The phone's own kernel package goes through omamobile-boot-update
printf 'omarchy 4.0.5-1\nlinux-omamobile 7.3.0rc6.r453.g0123456789ab-1\nomamobile-boot-update 0.1.0-1\n' >"$t/plan"
echo '{"auto_write": "yes", "ok": true, "problem": ""}' >"$t/preflight"
out=$(python3 -I "$U" check --json)
ok "kernel: linux-omamobile with a ready slot B passes, and will be written" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"ok\"], d[\"blockers\"]; assert d[\"boot_packages\"] == [] and d[\"kernel\"][\"boot_update\"] == \"write\" and d[\"kernel\"][\"version\"].startswith(\"7.3.0rc6\")" "$out"'
ok "kernel: the check is omamobile-boot-update preflight (read-only)" 'grep -c "^boot-update preflight --json$" "$calls" >/dev/null && ! grep -cE "^boot-update (write|hook|rollback)" "$calls" >/dev/null'
echo '{"auto_write": "yes", "ok": false, "problem": "/dev/sda8 (vendor_boot_b) is read-only"}' >"$t/preflight"
out=$(python3 -I "$U" check --json)
ok "kernel: a slot B the hook would refuse blocks the update, naming why" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"vendor_boot_b\" in b and \"slot B\" in b for b in d[\"blockers\"]), d[\"blockers\"]" "$out"'
echo '{"auto_write": "no", "ok": false, "problem": "no /usr/lib/omamobile/twelve/dtbo.img"}' >"$t/preflight"
out=$(python3 -I "$U" check --json)
ok "kernel: AUTO_WRITE off (a development phone): installs, slot B left alone" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"ok\"], d[\"blockers\"]; assert d[\"kernel\"][\"boot_update\"] == \"skip\"" "$out"'
out=$(OMAMOBILE_BOOT_UPDATE=$t/no-such-tool python3 -I "$U" check --json)
ok "kernel: the first kernel package with no config passes (the hook will skip)" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"ok\"], d[\"blockers\"]" "$out"'
echo 'AUTO_WRITE=yes' >"$t/boot-update.conf"
out=$(OMAMOBILE_BOOT_UPDATE=$t/no-such-tool python3 -I "$U" check --json)
ok "kernel: AUTO_WRITE=yes but no omamobile-boot-update to ask: blocked" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"AUTO_WRITE=yes\" in b for b in d[\"blockers\"])" "$out"'
printf 'AUTO_WRITE=yes\nSLOT=a\n' >"$t/boot-update.conf"
out=$(OMAMOBILE_BOOT_UPDATE=$t/no-such-tool python3 -I "$U" check --json)
ok "kernel: a SLOT= line (omamobile-boot-update 0.2.0) is read with AUTO_WRITE=yes, not taken as unreadable" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not any(\"be read\" in b for b in d[\"blockers\"]) and any(\"AUTO_WRITE=yes\" in b for b in d[\"blockers\"]), d" "$out"'
printf 'AUTO_WRITE=yes\nSLOT=a\nSLOT=a\n' >"$t/boot-update.conf"
out=$(OMAMOBILE_BOOT_UPDATE=$t/no-such-tool python3 -I "$U" check --json)
ok "kernel: a second SLOT= line is unreadable, as omamobile-boot-update finds it" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"be read\" in b for b in d[\"blockers\"]), d" "$out"'
echo 'AUTO_WRITE=perhaps' >"$t/boot-update.conf"
out=$(OMAMOBILE_BOOT_UPDATE=$t/no-such-tool python3 -I "$U" check --json)
ok "kernel: an unreadable boot-update.conf blocks" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"be read\" in b for b in d[\"blockers\"])" "$out"'
rm -f "$t/boot-update.conf"
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"
ok "a check that works never asks the server for the channel's index" '[[ ! -e $t/probes ]]'

# A channel with nothing published yet (stable before a first release, local
# before the first repo-push): pacman can't fetch its index, so the check for
# updates fails. That is a normal state, with no blocker and exit 0, when
# the channel's server says the index isn't there; any other failure stays one
printf "error: failed retrieving file 'omamobile.db' from pkgs.omamobile.org : The requested URL returned error: 404\nerror: failed to synchronize all databases (failed to retrieve some files)\n" >"$t/sync-fail"
echo missing >"$t/index-answer"
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "empty channel: check is ok (exit 0), no blocker, nothing to update, and says so" '[[ $rc == 0 ]] && python3 -c "
import json,sys; d=json.loads(sys.argv[1])
assert d[\"ok\"] and d[\"blockers\"] == [] and d[\"update_count\"] == 0 and d[\"updates\"] == [], d
assert d[\"checked\"] is True, d
assert d[\"channel\"][\"empty\"] is True and d[\"channel\"][\"name\"] == \"stable\"
assert \"The stable channel has no updates yet\" in d[\"channel\"][\"note\"], d[\"channel\"]
" "$out"'
ok "empty channel: the index asked for is the channel's own, for aarch64" '[[ $(cat "$t/probes") == https://pkgs.omamobile.org/stable/aarch64/omamobile.db ]]'
rc=0; out=$(python3 -I "$U" check) || rc=$?
ok "empty channel: the plain check says no updates yet, never Blocked" '[[ $rc == 0 ]] && grep -c "^No updates yet: The stable channel has no updates yet" <<<"$out" >/dev/null && ! grep -c "Blocked" <<<"$out" >/dev/null'
echo present >"$t/index-answer"; rm -f "$t/probes"
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "a failed check with the index there (offline, a server error) still blocks" '[[ $rc == 1 && -s $t/probes ]] && python3 -c "
import json,sys; d=json.loads(sys.argv[1])
assert not d[\"ok\"] and d[\"channel\"][\"empty\"] is False and d[\"channel\"][\"note\"] == \"\"
assert any(b.startswith(\"could not check for updates\") and \"404\" in b for b in d[\"blockers\"]), d[\"blockers\"]
" "$out"'
# right after a restart the network may not be up yet: one quiet retry
: >"$calls"; touch "$t/sync-fail-once"; mv "$t/sync-fail" "$t/sync-fail.keep"
rc=0; out=$(python3 -I "$U" check --json 2>"$t/check-err") || rc=$?
ok "check: a first failure is retried after waiting for the network, and says nothing on the sheet" '[[ $(grep -c "^nm-online -q -t 15$" "$calls") == 1 ]] && python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"checked\"] is True and not any(b.startswith(\"could not check\") for b in d[\"blockers\"]), d[\"blockers\"]" "$out"'
ok "check: the failed step is named in the log, with the network state" 'grep -c "loading the package lists (checkupdates) failed, try 1 of 2, exit 1, network connected" "$t/check-err" >/dev/null'
mv "$t/sync-fail.keep" "$t/sync-fail"; : >"$calls"; echo disconnected >"$t/net"
rc=0; out=$(python3 -I "$U" check --json 2>"$t/check-err") || rc=$?
ok "check: failed twice without a network: says so" '[[ $rc == 1 && $(grep -c "^nm-online" "$calls") == 1 && $(grep -c "try . of 2" "$t/check-err") == 2 ]] && python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert any(\"the package lists didn\x27t load, the phone isn\x27t connected\" in b for b in d[\"blockers\"]), d[\"blockers\"]" "$out"'
echo connected >"$t/net"
rc=0; out=$(python3 -I "$U" check --json 2>/dev/null) || rc=$?
ok "check: failed twice with a network: a server didn't answer" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert any(\"a server didn\x27t answer\" in b for b in d[\"blockers\"]), d[\"blockers\"]" "$out"'
rm -f "$t/net"
rc=0; out=$(python3 -I "$U" check) || rc=$?
ok "a failed check doesn't say 0 packages to update" '[[ $rc == 1 && $out == *"; updates not checked"* && $out == *"Blocked: could not check for updates"* && $out != *"package(s) to update"* ]]'
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "a failed check says so to the sheet" '[[ $rc == 1 ]] && python3 -c "import json,sys; assert json.loads(sys.argv[1])[\"checked\"] is False" "$out"'
rc=0; out=$(OMAMOBILE_CHECKUPDATES=/nonexistent python3 -I "$U" check) || rc=$?
ok "nor does a check with no checkupdates to run" '[[ $rc == 1 && $out == *"; updates not checked"* && $out == *"Blocked: checkupdates: "* && $out != *"package(s) to update"* ]]'
rc=0; out=$(python3 -I "$U" check --offline) || rc=$?
ok "check --offline doesn't say 0 packages to update" '[[ $out == *"; updates not checked"* && $out != *"package(s) to update"* ]]'
echo missing >"$t/index-answer"; rm -f "$t/probes"
printf 'Server = https://mirror.example/omamobile/$arch\n' >"$OMAMOBILE_MIRRORLIST"
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "a custom Server line is never read as an empty channel, nor asked" '[[ $rc == 1 && ! -e $t/probes ]] && python3 -c "
import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and d[\"channel\"][\"empty\"] is False" "$out"'
# local: the repository on the phone, no server to ask
printf '#Server = https://pkgs.omamobile.org/stable/$arch\nServer = file:///var/lib/omamobile/repo/$arch\n' >"$OMAMOBILE_MIRRORLIST"
rm -rf "$OMAMOBILE_LOCAL_REPO"
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "empty channel: local with no repository pushed yet is ok too, no server asked" '[[ $rc == 0 && ! -e $t/probes ]] && python3 -c "
import json,sys; d=json.loads(sys.argv[1]); assert d[\"ok\"] and d[\"channel\"][\"empty\"] and \"The local channel\" in d[\"channel\"][\"note\"]" "$out"'
mkdir -p "$OMAMOBILE_LOCAL_REPO/aarch64"; : >"$OMAMOBILE_LOCAL_REPO/aarch64/omamobile.db"
rc=0; out=$(python3 -I "$U" check --json) || rc=$?
ok "local with its index there: a failed check still blocks" '[[ $rc == 1 ]] && python3 -c "
import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and not d[\"channel\"][\"empty\"]" "$out"'
rm -rf "$OMAMOBILE_LOCAL_REPO"
packaged_mirrorlist >"$OMAMOBILE_MIRRORLIST"

# The probe itself, against a web server of this test's on 127.0.0.1: 404 is
# "not there"; a file that is served, a server error and no server at all
# are not
mkdir -p "$t/www/stable/aarch64" "$t/www-code"
: >"$t/www/stable/aarch64/omamobile.db"
cat >"$t/www-code/server.py" <<'PYCODE'
import http.server, os, sys
root = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_HEAD(self):
        code = 500 if self.path.startswith("/broken/") else 200 if os.path.isfile(root + self.path) else 404
        self.send_response(code); self.send_header("Content-Length", "0"); self.end_headers()
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
with open(sys.argv[2] + ".new", "w") as f: f.write(str(s.server_address[1]))
os.rename(sys.argv[2] + ".new", sys.argv[2])
s.serve_forever()
PYCODE
python3 -I -B "$t/www-code/server.py" "$t/www" "$t/www-port" & www=$!
for _ in $(seq 50); do [[ -s $t/www-port ]] && break; sleep 0.1; done
port=$(cat "$t/www-port" 2>/dev/null)
probe() { OMAMOBILE_TEST_REAL_PROBE=1 python3 -I -B -c "import runpy,sys; s=runpy.run_path(sys.argv[1], run_name='probe'); print(s['index_missing'](sys.argv[2]))" "$U" "$1"; }
ok "probe: HTTP 404 is an index that isn't there" '[[ -n $port && $(probe "http://127.0.0.1:$port/development/aarch64/omamobile.db") == True ]]'
ok "probe: an index that is served is there" '[[ $(probe "http://127.0.0.1:$port/stable/aarch64/omamobile.db") == False ]]'
ok "probe: a server error is not an empty channel" '[[ $(probe "http://127.0.0.1:$port/broken/aarch64/omamobile.db") == False ]]'
kill "$www" 2>/dev/null; wait "$www" 2>/dev/null
ok "probe: no answer (offline) is not an empty channel" '[[ $(probe "http://127.0.0.1:$port/development/aarch64/omamobile.db") == False ]]'
rm -f "$t/sync-fail" "$t/index-answer" "$t/probes"

# ---------------------------------------------------------------- the sheet's run
: >"$calls"
rc=0; out=$(printf '1234\n' | python3 -I "$U" start) || rc=$?
ok "start: the PIN is taken (exit 0, '$out')" '[[ $rc == 0 && $out == started ]]'
ok "start: the run finished" wait_done
last=$HOME/.local/state/omamobile/update/last.json
ok "result: ok, with the patch status" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"ok\", d; assert d[\"patches\"][\"result\"] == \"ok\""'
ok "the PIN reached sudo -S on stdin, never argv" 'grep -c "^sudo -S -p  -v$" "$calls" >/dev/null && c=$(<"$calls") && c=${c//"$PKG"/} && c=${c//"$t"/} && [[ $c != *1234* ]]'
ok "no password file left behind" '[[ ! -e $XDG_RUNTIME_DIR/omamobile-update/auth ]]'
ok "the unit runs as omamobile-update" 'grep -c -- "--unit=omamobile-update" "$calls" >/dev/null'
ok "omarchy-update -y, unlogged (script is ours), OMAMOBILE_UPDATE=1" 'grep -c "^omarchy-update -y OMARCHY_UPDATE_LOGGED=1 OMAMOBILE_UPDATE=1" "$calls" >/dev/null'
for c in omarchy-snapshot omarchy-update-aur-pkgs omarchy-update-orphan-pkgs omarchy-migrate omarchy-update-restart omarchy-update-boot sudo; do
  ok "stand-in on PATH: $c" 'grep -c "^resolve $c $PKG/lib/update-bin/$c$" "$calls" >/dev/null'
done
ok "snapshot: skipped with 127, real Snapper never called" 'grep -c "^snapshot rc 127$" "$calls" >/dev/null && ! grep -c real-snapshot "$calls" >/dev/null'
ok "sudo during the update is non-interactive" 'grep -c "^sudo -n env OMARCHY_UPDATE_PACMAN=1 pacman -Syu" "$calls" >/dev/null'
ok "pacman -Syu went through Omarchy's call" 'grep -c "^pacman -Syu --noconfirm" "$calls" >/dev/null'
ok "migrations: Omarchy's migrate runs after the holds" 'grep -c "^real-migrate" "$calls" >/dev/null'
ok "migrations: the Limine one is held and marked done" '[[ -f $HOME/.local/state/omarchy/migrations/1790000001.sh ]] && grep -c "^1790000001.sh	limine" $HOME/.local/state/omamobile/update/held-migrations >/dev/null'
ok "migrations: one that replaces pacman.conf is held, for the install (not its backup)" '[[ -f $HOME/.local/state/omarchy/migrations/1790000004.sh ]] && grep -c "^1790000004.sh	install -m 644 -o root -g root \"\$pacman_config\" /etc/pacman.conf	" $HOME/.local/state/omamobile/update/held-migrations >/dev/null'
ok "migrations: the harmless one is left to Omarchy" '[[ ! -f $HOME/.local/state/omarchy/migrations/1790000002.sh ]]'
ok "migrations: one already done is not held again" '! grep -c "^1700000000.sh" $HOME/.local/state/omamobile/update/held-migrations >/dev/null'
ok "result lists the held migration" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"held\"][0][:2] == [\"1790000001.sh\", \"limine\"]"'
ok "restart: shell restarted, no reboot asked" 'grep -c "^restart-shell$" "$calls" >/dev/null && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"needs_reboot\"] is False"'
ev=$XDG_RUNTIME_DIR/omamobile-update/events
ok "events: Omarchy's green heading is a step" 'grep -cP "^step\tUpdate system packages$" "$ev" >/dev/null'
ok "events: \\r progress is a progress event, the final line a line" 'grep -cP "^progress\tdownloading" "$ev" >/dev/null && grep -cP "^line\tdownloading 100%$" "$ev" >/dev/null'
ok "events: auth ok, result, state done" 'grep -cP "^auth\tok$" "$ev" >/dev/null && grep -cP "^result\t\\{" "$ev" >/dev/null && grep -cP "^state\tdone$" "$ev" >/dev/null'
ok "events: no escape codes" '! grep -cP "\x1b" "$ev" >/dev/null'
ok "the full log is kept" 'grep -c "Update system packages" $HOME/.local/state/omamobile/update/update.log >/dev/null'
st=$(python3 -I "$U" status --json)
ok "status: done, unseen until acknowledged" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"running\"] and d[\"unseen\"]" "$st"'
python3 -I "$U" ack
st=$(python3 -I "$U" status --json)
ok "ack: seen" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"unseen\"]" "$st"'

# A result that asked for a restart stops asking once the phone has started again, by whatever way
cp "$last" "$t/last.keep"
ok "result: carries the boot it was written in" 'grep -c "\"boot_id\": \"$(cat /proc/sys/kernel/random/boot_id)\"" "$last" >/dev/null'
asks() { # asks BOOT_ID_OF_THE_RESULT|- UPTIME_SECONDS: status's needs_reboot, for a result finished at noon, now 13:00, this boot "b2"
  python3 -I -c 'import json,sys; p,b=sys.argv[1:]; d={"result":"ok","finished":"2027-01-01T12:00:00+00:00","needs_reboot":True,"reasons":["a new kernel"]}; d.update({} if b=="-" else {"boot_id":b}); open(p,"w").write(json.dumps(d))' "$last" "$1"
  echo b2 >"$t/boot_id"; echo "$2 0.00" >"$t/uptime"
  OMAMOBILE_BOOT_ID=$t/boot_id OMAMOBILE_UPTIME=$t/uptime OMAMOBILE_NOW=2027-01-01T13:00:00+00:00 python3 -I "$U" status --json |
    python3 -c 'import json,sys; d=json.load(sys.stdin)["last"]; print(d["needs_reboot"], len(d["reasons"]))'
}
ok "status: no restart since the update: still asks" '[[ $(asks b2 60) == "True 1" ]]'
ok "status: started again since (another boot): no longer asks, whatever the clock says" '[[ $(asks b1 999999) == "False 0" ]]'
ok "status: a result with no boot id, from before this start: no longer asks" '[[ $(asks - 600) == "False 0" ]]'
ok "status: a result with no boot id, from this start: still asks" '[[ $(asks - 7200) == "True 1" ]]'
cp "$t/last.keep" "$last"

# Omarchy asked for a restart; Hyprland replaced is the same path
mkdir -p "$HOME/.local/state/omarchy"; touch "$HOME/.local/state/omarchy/reboot-required" "$HOME/.local/state/omarchy/restart-waybar-required"
rm -f "$t/sudo-ok"; : >"$calls"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "reboot-required: the result asks for a restart" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"needs_reboot\"] and d[\"reasons\"] == [\"Omarchy asked for a restart\"]"'
ok "restart-*-required services are restarted" 'grep -c "^restart-waybar$" "$calls" >/dev/null'
rm -f "$HOME/.local/state/omarchy/reboot-required"

# "omarchy update" in a terminal while the sheet's update is going on
rm -f "$t/sudo-ok"; : >"$calls"; touch "$t/hold"
printf '1234\n' | python3 -I "$U" start >/dev/null
for _ in $(seq 100); do grep -c "^pacman -Syu" "$calls" >/dev/null && break; sleep 0.1; done
run=$XDG_RUNTIME_DIR/omamobile-update
echo kept >"$run/held"
files() { (cd "$run" && cat state pid held; cat "$last"; stat -c %i "$last"; head -c 40 "${last%/*}/update.log") | sha256sum; }
before=$(files)
rc=0; out=$(timeout 10 python3 -I "$U" run </dev/null 2>&1) || rc=$?
ok "a second run: refused (exit $rc, '$out')" '[[ $rc == 4 && $out == *"already running"* ]]'
ok "a second run: the first one's files are untouched" '[[ $(files) == "$before" && -s ${last%/*}/update.log ]]'
ok "a second run: status still says running" 'python3 -I "$U" status --json | python3 -c "import json,sys; assert json.load(sys.stdin)[\"running\"]"'
rm -f "$run/held" "$t/hold"; wait_done
ok "a second run: the first one finishes ok" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"ok\", d" && [[ $(grep -c "^omarchy-update -y" "$calls") == 1 ]]'
# A run in a terminal that gets in just before the sheet's own
rm -f "$t/sudo-ok"; touch "$t/steal"; SECONDS=0
rc=0; out=$(printf '1234\n' | timeout 30 python3 -I "$U" start) || rc=$?
ok "a terminal's run was faster: the sheet hears it at once (exit $rc, '$out', $SECONDS s)" '[[ $rc == 4 && $out == running ]]'
rm -f "$t/steal"; flock "$run/run.lock" true
# The lock goes with its run when that one is killed: no child keeps it
rm -f "$t/sudo-ok"; : >"$calls"; touch "$t/hold"
printf '1234\n' | python3 -I "$U" start >/dev/null
for _ in $(seq 100); do grep -c "^pacman -Syu" "$calls" >/dev/null && break; sleep 0.1; done
ok "a run holds the lock" '! flock -n "$run/run.lock" true'
kill -9 "$(<"$run/pid")"; sleep 0.3
ok "a killed run: the lock is free" 'flock -n "$run/run.lock" true'
# In a container whose PID 1 reaps nothing the killed run stays a zombie, which
# still counts as a live pid; systemd reaps it on a phone
echo done >"$run/state"
rm -f "$t/hold"
for _ in $(seq 100); do pgrep -f "$run/auth" >/dev/null || break; sleep 0.1; done

# Patches failed after the update: reported as such
echo '{"result": "failed", "omarchy": "omarchy 4.0.4-2", "time": "2099-01-01T00:00:00+00:00", "failed": {"patch": "0003-x.patch"}, "log": "/var/log/omamobile/omarchy-patches.log"}' >"$t/patch-status.json"
rm -f "$t/sudo-ok"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "patches failed: result patches-failed, with the log" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"patches-failed\" and \"omarchy-patches.log\" in d[\"message\"]"'
# The tool died in the middle: the status is the one of before. The stand-in's apply writes $t/applied, if there is one
unfinished() { : >"$calls"; rm -f "$t/sudo-ok"; echo "$1" >"$t/patch-status.json"; printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done; }
fine='{"result": "ok", "omarchy": "omarchy 4.0.4-2", "time": "2099-01-01T00:00:00+00:00"}'
echo "$fine" >"$t/applied"
unfinished '{"result": "ok", "omarchy": "omarchy 4.0.3-1", "time": "2099-01-01T00:00:00+00:00"}'
ok "patches unfinished, the status is about another Omarchy: applied once more, then ok" '[[ $(grep -c "^patches apply$" "$calls") == 1 ]] && grep -q "\"result\": \"ok\"" "$last"'
unfinished '{"result": "ok", "omarchy": "omarchy 4.0.4-2", "time": "2020-01-01T00:00:00+00:00"}'
ok "patches unfinished, the status is older than the update: applied once more, then ok" '[[ $(grep -c "^patches apply$" "$calls") == 1 ]] && grep -q "\"result\": \"ok\"" "$last"'
rm "$t/applied"; unfinished '{"result": "ok", "omarchy": "omarchy 4.0.4-2", "time": "2020-01-01T00:00:00+00:00"}'
ok "and if that dies too: patches-failed, not updated" '[[ $(grep -c "^patches apply$" "$calls") == 1 ]] && grep -q "\"result\": \"patches-failed\"" "$last"'
unfinished "$fine"
ok "patches finished: not applied again" '! grep -q "^patches apply" "$calls" && grep -q "\"result\": \"ok\"" "$last"'

# Omarchy's update failing: check reports it until a run gets through
unfinished() { python3 -I "$U" check --json --offline | python3 -c "import json,sys; print(json.load(sys.stdin)['unfinished'])"; }
ok "a finished update leaves nothing unfinished" '[[ $(unfinished) == False ]]'
rm -f "$t/sudo-ok"
printf '1234\n' | FAKE_UPDATE_RC=1 python3 -I "$U" start >/dev/null; wait_done
ok "a failing update: check says it is unfinished" '[[ $(unfinished) == True ]]'
rm -f "$t/sudo-ok"
printf '9999\n' | python3 -I "$U" start >/dev/null; wait_done
ok "a wrong PIN doesn't clear it" '[[ $(unfinished) == True ]]'
# The kernel went to slot B during the run that stopped
printf '{"result": "written", "release": "7.9.9-test", "kernel_changed": true, "time": %s, "message": ""}\n' "$(date +%s)" >"$t/boot-unfinished.json"
sleep 1.1
rm -f "$t/sudo-ok"
printf '1234\n' | OMAMOBILE_BOOT_UPDATE_STATUS=$t/boot-unfinished.json python3 -I "$U" start >/dev/null; wait_done
ok "the next update that gets through clears it" '[[ $(unfinished) == False ]]'
ok "and asks for the restart the first one needed" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"needs_reboot\"] and \"7.9.9-test\" in d[\"reasons\"][0], d"'
rm -f "$t/sudo-ok"
printf '9999\n' | python3 -I "$U" start >/dev/null; wait_done
ok "a wrong PIN alone leaves nothing unfinished" '[[ $(unfinished) == False ]]'
rm -f "$t/sudo-ok"
printf '1234\n' | FAKE_UPDATE_RC=1 python3 -I "$U" start >/dev/null; wait_done
ok "a failing update: result failed with the log path" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"failed\" and d[\"log\"] in d[\"message\"]"'

# A run that was killed: status writes the result it could not
run=$XDG_RUNTIME_DIR/omamobile-update
sleep 60 & victim=$!
echo "$victim" >"$run/pid"; echo running >"$run/state"; printf 'step\tUpdate system packages\n' >"$run/events"
st=$(python3 -I "$U" status --json)
ok "a live run: status says running and writes no result" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"running\"] and d[\"last\"][\"result\"] == \"failed\"" "$st" && ! grep -c "^result" "$run/events" >/dev/null'
kill "$victim"; wait "$victim" 2>/dev/null || true
st=$(python3 -I "$U" status --json)
ok "a dead run: status reports it as interrupted, unseen" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"running\"] and d[\"unseen\"] and d[\"last\"][\"result\"] == \"interrupted\"" "$st"'
ok "a dead run: the sheet's events get the result" '[[ $(grep -c "^result" "$run/events") == 1 && $(tail -1 "$run/events") == "state"*done ]]'
echo running >"$run/state"; : >"$run/events"
for _ in 1 2 3; do python3 -I "$U" status --json >"$t/status-$_.json" & pids+=($!); done; wait "${pids[@]}"
ok "a dead run is reported once" '[[ $(grep -c "^result" "$run/events") == 1 ]]'
# Nothing asked for the status since that run died, until the next one starts
echo running >"$run/state"; : >"$run/events"; rm -f "$t/sudo-ok"; touch "$t/ask"
rc=0; out=$(printf '1234\n' | python3 -I "$U" start) || rc=$?
rm -f "$t/ask"; wait_done
ok "a dead run isn't taken for the next update's result (exit $rc, '$out')" '[[ $rc == 0 && $out == started ]]'
ok "the next update's events have its own result only" '[[ $(grep -c "^result" "$run/events") == 1 ]] && grep "^result" "$run/events" | grep -c "\"result\": \"ok\"" >/dev/null'

# Wrong PIN
rm -f "$t/sudo-ok"; : >"$calls"
printf '#!/bin/bash\nsleep 0.5\nexec "%s" "$@"\n' "$fake/pacman" >"$t/slow-pacman"; chmod +x "$t/slow-pacman"
rc=0; out=$(printf '9999\n' | OMAMOBILE_PACMAN=$t/slow-pacman python3 -I "$U" start) || rc=$?
cp "$last" "$t/last-at-return.json"
ok "wrong PIN: start exits 3" '[[ $rc == 3 && $out == auth-failed ]]'
ok "wrong PIN: the result is written when start returns" 'python3 -c "import json; d=json.load(open(\"$t/last-at-return.json\")); assert d[\"result\"] == \"auth-failed\""'
wait_done
ok "wrong PIN: Omarchy's update never ran" '! grep -c "^omarchy-update" "$calls" >/dev/null'
ok "wrong PIN: result auth-failed" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"auth-failed\""'

# A boot package in the plan: refused after sudo, before Omarchy's update
printf 'omarchy 4.0.5-1\nlinux-aarch64 7.3-1\n' >"$t/plan"
rm -f "$t/sudo-ok"; : >"$calls"
rc=0; out=$(printf '1234\n' | python3 -I "$U" start) || rc=$?
wait_done
ok "boot package: Omarchy's update never ran" '! grep -c "^omarchy-update" "$calls" >/dev/null'
ok "boot package: result refused, naming it" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"linux-aarch64\" in d[\"message\"]"'
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"

# The kernel package with a slot B the hook would refuse: refused after sudo,
# before Omarchy's update; with a ready one the update runs
printf 'omarchy 4.0.5-1\nlinux-omamobile 7.3.0rc6.r453.g0123456789ab-1\n' >"$t/plan"
echo '{"auto_write": "yes", "ok": false, "problem": "this board is another phone"}' >"$t/preflight"
rm -f "$t/sudo-ok"; : >"$calls"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "kernel, slot B not ready: Omarchy's update never ran" '! grep -c "^omarchy-update" "$calls" >/dev/null'
ok "kernel, slot B not ready: result refused, naming the reason" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"another phone\" in d[\"message\"], d"'
echo '{"auto_write": "yes", "ok": true, "problem": ""}' >"$t/preflight"
rm -f "$t/sudo-ok"; : >"$calls"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "kernel, slot B ready: the update runs" 'grep -c "^omarchy-update -y" "$calls" >/dev/null && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"ok\", d"'
ok "kernel, slot B ready: the run says the hook writes it" 'grep -c "its pacman hook writes it to slot B" "$HOME/.local/state/omamobile/update/update.log" >/dev/null'
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"

# The restart step reads the boot-update hook's result from this update only
rs() { rm -rf "$t/rs"; OMAMOBILE_UPDATE_DIR=$t/rs OMAMOBILE_BOOT_UPDATE_STATUS=$t/bu.json OMAMOBILE_UPDATE_STARTED=$1 bash lib/update-bin/omarchy-update-restart >/dev/null 2>&1; cat "$t/rs/restart.json"; }
now=$(date +%s)
printf '{"result": "written", "release": "7.3.0-rc6-omamobile-g0123456789ab", "kernel_changed": true, "message": "x", "time": %d}\n' "$now" >"$t/bu.json"
out=$(rs $((now - 5)))
ok "restart: slot B written during the update asks for a restart" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"needs_reboot\"] and \"kernel was updated\" in d[\"reasons\"][0] and \"7.3.0-rc6-omamobile-g0123456789ab\" in d[\"reasons\"][0], d" "$out"'
printf '{"result": "written", "release": "7.3.0-rc6-omamobile-g0123456789ab", "kernel_changed": false, "message": "x", "time": %d}\n' "$now" >"$t/bu.json"
out=$(rs $((now - 5)))
ok "restart: a rewrite of the running kernel's set says boot images, not kernel" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert d[\"needs_reboot\"] and \"boot images were updated\" in d[\"reasons\"][0] and not any(\"kernel was updated\" in r for r in d[\"reasons\"]), d" "$out"'
out=$(rs $((now + 60)))
ok "restart: a result from before this update is ignored" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"needs_reboot\"], d" "$out"'
printf '{"result": "refused", "release": "", "message": "battery at 12%%", "time": %d}\n' "$now" >"$t/bu.json"
out=$(rs $((now - 5)))
ok "restart: a kernel the hook could not write is a warning, not a restart" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"needs_reboot\"] and any(\"battery at 12%\" in w and \"omamobile-boot-update write\" in w for w in d[\"warnings\"]), d" "$out"'
printf '{"result": "skipped", "release": "", "message": "AUTO_WRITE is off", "time": %d}\n' "$now" >"$t/bu.json"
out=$(rs $((now - 5)))
ok "restart: a skipped write (development phone) asks for nothing" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"needs_reboot\"] and not any(\"kernel\" in w for w in d[\"warnings\"]), d" "$out"'

# Omarchy 4.5 runs the restart step in two halves. The first restarts the
# marked services and the shell and decides nothing; the second decides and
# restarts nothing, and still knows which service failed to restart
half() { OMAMOBILE_UPDATE_DIR=$t/rs OMAMOBILE_BOOT_UPDATE_STATUS=$t/bu.json OMAMOBILE_UPDATE_STARTED=$((now - 5)) bash lib/update-bin/omarchy-update-restart "$@" >/dev/null 2>&1; }
printf '{"result": "written", "release": "7.3.0-rc6-omamobile-g0123456789ab", "kernel_changed": true, "message": "x", "time": %d}\n' "$now" >"$t/bu.json"
mkdir -p "$HOME/.local/state/omarchy"
touch "$HOME/.local/state/omarchy/restart-waybar-required" "$HOME/.local/state/omarchy/restart-broken-required"
rm -rf "$t/rs"; : >"$calls"
half --services-only
ok "restart, first half: the marked service and the shell restart, once each" '[[ $(grep -c "^restart-waybar$" "$calls") == 1 && $(grep -c "^restart-shell$" "$calls") == 1 ]]'
ok "restart, first half: no verdict yet" '[[ ! -e $t/rs/restart.json ]]'
: >"$calls"
half --reboot-only
ok "restart, second half: nothing restarts again" '! grep -c "^restart-" "$calls" >/dev/null'
ok "restart, second half: the verdict, with the first half's failed service as a warning" 'python3 -c "import json; d=json.load(open(\"$t/rs/restart.json\")); assert d[\"needs_reboot\"] and \"kernel was updated\" in d[\"reasons\"][0] and d[\"warnings\"] == [\"Restarting broken failed\"], d"'
half --reboot-only
ok "restart, second half alone: no warning left over from an earlier run" 'python3 -c "import json; d=json.load(open(\"$t/rs/restart.json\")); assert d[\"warnings\"] == [], d"'
rc=0; half --sideways || rc=$?
ok "restart: an option it doesn't know is refused" '[[ $rc == 2 ]]'
: >"$calls"; rm -rf "$t/rs"
half
ok "restart, no argument (Omarchy 4.0): both halves in one run" 'grep -c "^restart-shell$" "$calls" >/dev/null && [[ -e $t/rs/restart.json ]]'
rc=0; out=$(bash lib/update-bin/omarchy-update-boot 2>&1) || rc=$?
ok "boot check (Omarchy 4.5): the phone's stand-in passes, silently, without sudo" '[[ $rc == 0 && -z $out ]]'
rc=0; bash lib/update-bin/omarchy-update-boot extra 2>/dev/null || rc=$?
ok "boot check: an argument is refused as Omarchy's is" '[[ $rc == 2 ]]'
printf 'omarchy 4.0.5-1\nmesa 26.1-1\n' >"$t/plan"

# Low battery and wrong repository order: refused before the PIN is used
battery 12 Discharging 0
rm -f "$t/sudo-ok"; : >"$calls"
rc=0; out=$(printf '1234\n' | python3 -I "$U" start) || rc=$?
ok "low battery: refused (exit 5) before sudo" '[[ $rc == 5 ]] && ! grep -c "^sudo" "$calls" >/dev/null'
ok "low battery: result names the battery" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"12%\" in d[\"message\"]"'
battery 64 Discharging 0
printf '[options]\n[core]\n[omamobile]\n[omarchy]\n' >"$t/pacman.conf"
rc=0; out=$(printf '1234\n' | python3 -I "$U" start) || rc=$?
ok "repository order: refused (exit 5)" '[[ $rc == 5 ]]'
good_conf

# Terminal run (what "omarchy update" becomes): same stand-ins, output echoed
rm -f "$t/sudo-ok"; touch "$t/sudo-ok"; : >"$calls"
out=$(python3 -I "$U" -y </dev/null 2>&1); rc=$?
ok "terminal run: exit 0, Omarchy's output shown" '[[ $rc == 0 ]] && grep -c "Update system packages" <<<"$out" >/dev/null'
ok "terminal run: sudo asked interactively once (sudo -v), not -S" 'grep -c "^sudo -v$" "$calls" >/dev/null && ! grep -c "^sudo -S" "$calls" >/dev/null'

# The update on a channel with nothing published yet: done with nothing to
# do (exit 0, result ok), Omarchy's update not started; with the index there,
# the same failed check is still a refusal
printf "error: failed retrieving file 'omamobile.db' from pkgs.omamobile.org : The requested URL returned error: 404\n" >"$t/sync-fail"
echo missing >"$t/index-answer"; : >"$calls"
out=$(python3 -I "$U" -y </dev/null 2>&1); rc=$?
ok "empty channel, terminal run: exit 0 and says the channel has no updates yet" '[[ $rc == 0 ]] && grep -c "omamobile-update: The stable channel has no updates yet" <<<"$out" >/dev/null'
ok "empty channel, terminal run: Omarchy's update never started" '! grep -c "^omarchy-update" "$calls" >/dev/null'
ok "empty channel, terminal run: result ok, marked channel_empty, no restart" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"ok\" and d[\"exit\"] == 0 and d[\"channel_empty\"] is True and not d[\"needs_reboot\"], d"'
rm -f "$t/sudo-ok"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "empty channel, the sheet's run: result ok with the same message" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"ok\" and \"no updates yet\" in d[\"message\"], d"'
echo present >"$t/index-answer"; touch "$t/sudo-ok"; : >"$calls"
out=$(python3 -I "$U" -y </dev/null 2>&1); rc=$?
ok "a failed check with the index there: the update is refused (exit 5), as before" '[[ $rc == 5 ]] && ! grep -c "^omarchy-update" "$calls" >/dev/null && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"channel_empty\" not in d, d"'
rm -f "$t/sync-fail" "$t/index-answer" "$t/probes"
touch "$t/sudo-ok"; : >"$calls"
out=$(python3 -I "$U" -y </dev/null 2>&1); rc=$?
ok "the update after an empty-channel run is an ordinary one again" '[[ $rc == 0 ]] && grep -c "^omarchy-update" "$calls" >/dev/null && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"message\"] == \"Updated\" and \"channel_empty\" not in d, d"'
touch "$t/sudo-ok"
out=$(FAKE_UPDATE_RC=6 python3 -I "$U" -y </dev/null 2>&1); rc=$?
ok "Omarchy's update stopping with exit 6 later is a failure, not an empty channel" '[[ $rc == 6 ]] && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"failed\" and \"channel_empty\" not in d, d"'

# Stand-ins on their own
out=$(OMAMOBILE_UPDATE_DIR=$t/u bash lib/update-bin/omarchy-update-aur-pkgs)
ok "AUR stand-in: lists, never runs yay" 'grep -c "some-aur-thing" <<<"$out" >/dev/null'
out=$(bash lib/update-bin/omarchy-update-orphan-pkgs)
ok "orphan stand-in: lists, keeps" 'grep -c "kept: orphan-lib" <<<"$out" >/dev/null'
rc=0; bash lib/update-bin/omarchy-update-firmware 2>/dev/null || rc=$?
ok "firmware stand-in refuses" '[[ $rc == 1 ]]'
rc=0; OMAMOBILE_HOLD_MIGRATIONS=0 bash lib/update-bin/omarchy-migrate >/dev/null || rc=$?
ok "OMAMOBILE_HOLD_MIGRATIONS=0 holds nothing" '[[ ! -f $HOME/.local/state/omarchy/migrations/1790000002.sh ]]'
# A migration that reorders pacman.conf some other way: [omamobile] goes back on top
good_conf; cp "$t/pacman.conf" "$t/pacman.good"
mkdir -p "$t/reorder"
printf '#!/bin/bash\nsed -i "/^\\[omamobile\\]/,+2d" "%s"\nprintf "\\n[omamobile]\\nInclude = x\\n" >>"%s"\n' "$t/pacman.conf" "$t/pacman.conf" >"$t/reorder/omarchy-migrate"
chmod +x "$t/reorder/omarchy-migrate"
out=$(OMAMOBILE_HOLD_MIGRATIONS=0 OMAMOBILE_REAL_BIN=$t/reorder bash lib/update-bin/omarchy-migrate 2>&1); rc=$?
repos=$(sed -n 's/^\[\(.*\)\]$/\1/p' "$t/pacman.conf" | paste -sd" ")
ok "after migrate: a reorder is undone, [omamobile] first and the rest kept in order" '[[ $rc == 0 && $repos == "options omamobile omarchy core extra alarm aur" ]] && grep -c "moved \[omamobile\] back to the top" <<<"$out" >/dev/null'
good_conf; : >"$calls"
OMAMOBILE_HOLD_MIGRATIONS=0 bash lib/update-bin/omarchy-migrate >/dev/null 2>&1
ok "after migrate: a good order is left alone" 'cmp -s "$t/pacman.conf" "$t/pacman.good" && ! grep -c "^sudo tee" "$calls" >/dev/null'
out=$(bash lib/update-bin/omarchy-migrate --pending)
ok "migrate --pending passes straight through" 'grep -c "^real-migrate --pending" "$calls" >/dev/null'

# run-migration: runs one held migration and takes it off the list
printf 'echo "Held one"\ntouch "%s/ran"\n' "$t" >"$t/omarchy/migrations/1790000003.sh"
printf '1790000003.sh\tlimine\tHeld one\n' >>"$HOME/.local/state/omamobile/update/held-migrations"
python3 -I "$U" run-migration 1790000003.sh >/dev/null
ok "run-migration runs it and clears it from the held list" '[[ -f $t/ran ]] && ! grep -c "^1790000003.sh" $HOME/.local/state/omamobile/update/held-migrations >/dev/null'
rc=0; python3 -I "$U" run-migration '../../etc/x.sh' 2>/dev/null || rc=$?
ok "run-migration takes migration names only" '[[ $rc == 2 ]]'

# notify-check: once per release, tap opens the sheet
: >"$calls"; rm -f "$t/available"
python3 -I "$U" notify-check >/dev/null
ok "notify-check: up to date, no toast" '! grep -c "^notify" "$calls" >/dev/null'
echo "omarchy 4.0.4-2 -> 4.0.5-1" >"$t/available"
for answer in 's "gsm"\nu 3' 's "802-11-wireless"\nu 1' 's "802-11-wireless"\nu 3'; do
  printf '#!/bin/bash\nprintf %%b %q\n' "$answer" >"$fake/busctl"; chmod +x "$fake/busctl"
  ok "notify-check: nothing loaded on mobile data or a metered Wi-Fi ($answer)" \
    '[[ $(OMAMOBILE_BUSCTL=$fake/busctl python3 -I "$U" notify-check) == "not checked on mobile data" ]] && ! grep -c "^notify" "$calls" >/dev/null'
done
printf '#!/bin/bash\nprintf %%b %q\n' 's "802-11-wireless"\nu 4' >"$fake/busctl"; export OMAMOBILE_BUSCTL=$fake/busctl
python3 -I "$U" notify-check >/dev/null; python3 -I "$U" notify-check >/dev/null
ok "notify-check: one toast per release, opening the sheet" '[[ $(grep -c "^notify" "$calls") == 1 ]] && grep -c "summon omamobile.update" "$calls" >/dev/null'

# A root login over SSH (or a TTY) has no Omarchy session environment, and
# Omarchy's update scripts read OMARCHY_PATH under set -u: it still arrives
: >"$calls"
rc=0; out=$(printf '1234\n' | env -u OMARCHY_PATH python3 -I "$U" start) || rc=$?
ok "no OMARCHY_PATH in the environment: the update starts (exit 0, '$out')" '[[ $rc == 0 && $out == started ]]'
wait_done
ok "no OMARCHY_PATH in the environment: omarchy-update still gets Omarchy's (omarchy-update-dev)" 'grep -c "^omarchy-update OMARCHY_PATH=/usr/share/omarchy$" "$calls" >/dev/null'

# As root (a root login over SSH, 2026-11-09) Omarchy's per-user migration
# record is empty and every migration ran again as root: refused, nothing runs
: >"$calls"
for c in run start run-migration; do
  rc=0; out=$(printf '1234\n' | OMAMOBILE_UPDATE_TEST_EUID=0 python3 -I "$U" $c 2>&1) || rc=$?
  ok "as root: $c refused (exit 5) and says why" '[[ $rc == 5 && $out == *"not as root"* ]]'
done
ok "as root: nothing reached omarchy-update or sudo" '[[ ! -s $calls ]]'
rc=0; OMAMOBILE_UPDATE_TEST_EUID=0 python3 -I "$U" check --json >/dev/null || rc=$?
ok "as root: check still answers (read-only, exit $rc)" '[[ $rc == 0 || $rc == 1 ]]'

# Another Omarchy: the phone's patches are tried on it before anything is installed
cp "$t/updates" "$t/updates.ok"; cp "$t/plan" "$t/plan.ok"
printf 'omarchy 4.5.0-3 -> 4.9.0-1\nomamobile-omarchy 1-1 -> 2-1\n' >"$t/updates"; printf 'omarchy 4.9.0-1\nomamobile-omarchy 2-1\n' >"$t/plan"
tryrun() { : >"$calls"; printf '%s\n' "$1" >"$t/trial"; echo "$2" >"$t/trial-rc"; printf '1234\n' | python3 -I "$U" start ${3:-} >/dev/null; wait_done; }
tryrun '{"result": "failed", "message": "0053-x.patch does not apply to omarchy 4.9.0-1"}' 1
ok "trial: the lock's part doesn't fit -> nothing installed, and it says which" '! grep -q "^pacman -Syu" "$calls" && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"0053-x.patch\" in d[\"message\"] and \"waits\" in d[\"message\"], d"'
ok "trial: only these packages are fetched, with sudo, then tried" 'grep -q "^sudo -n $fake/pacman -Swdd --noconfirm .* omarchy omamobile-omarchy$" "$calls" && grep -q "^patches trial --json --package .*/omarchy-4.9.0-1-aarch64.pkg.tar.zst --series-package .*/omamobile-omarchy-2-1-aarch64.pkg.tar.zst$" "$calls"'
j=$(python3 -I "$U" check --json || true)
ok "trial: the sheet says so before the next try" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"0053-x.patch\" in b for b in d[\"blockers\"]), d" "$j"'
printf 'omarchy 4.9.0-1\nomamobile-omarchy 3-1\n' >"$t/plan"; j=$(python3 -I "$U" check --json || true)
ok "trial: a newer version of ours may be tried" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not any(\"0053-x.patch\" in b for b in d[\"blockers\"]), d" "$j"'
printf 'omarchy 4.9.0-2\nomamobile-omarchy 3-1\n' >"$t/newer"
tryrun '{"result": "ok"}' 0; rm "$t/newer"
ok "trial: pacman would take another version than planned -> not updated" '! grep -q "^pacman -Syu\|^patches" "$calls" && grep -q "other versions than planned" "$last"'
printf 'omarchy 4.9.0-1\nomamobile-omarchy 2-1\n' >"$t/plan"
tryrun 'Traceback' 1
ok "trial: no answer -> not updated" '! grep -q "^pacman -Syu" "$calls" && grep -q "could not be tried" "$last"'
tryrun '{"result": "partial", "left_out": ["0068-y.patch"]}' 0
ok "trial: only others don't fit -> the update goes on and names them" 'grep -q "^pacman -Syu" "$calls" && grep -q "left out: 0068-y.patch" "$HOME/.local/state/omamobile/update/update.log"'
j=$(python3 -I "$U" check --json || true)
ok "trial: ... and nothing is held back afterwards" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not any(\"lock screen\" in b for b in d[\"blockers\"]), d" "$j"'
printf 'linux-firmware 1 -> 2\n' >"$t/updates"; printf 'linux-firmware 2\n' >"$t/plan"
tryrun '{"result": "failed", "message": "x"}' 1
ok "trial: an update without Omarchy is not tried" 'grep -q "^pacman -Syu" "$calls" && ! grep -q "^patches\|-Swdd" "$calls"'
printf 'omarchy 4.5.0-3 -> 4.9.0-1\n' >"$t/updates"; printf 'omarchy 4.9.0-1\n' >"$t/plan"
tryrun '{"result": "ok"}' 0
ok "trial: pacman -Syu ignores omarchy/omarchy-dev/omamobile-omarchy and installs the exact tried file via -U" 'grep -q "^pacman -Syu --noconfirm --ignore omarchy --ignore omarchy-dev --ignore omamobile-omarchy$" "$calls" && grep -q "^pacman -U --noconfirm --overwrite /usr/share/omarchy/\* $t/pkgcache/omarchy-4.9.0-1-aarch64.pkg.tar.zst$" "$calls"'
: >"$calls"; printf 'linux-firmware 1 -> 2\n' >"$t/updates"; printf 'linux-firmware 2\n' >"$t/plan"
printf '1234\n' | python3 -I "$U" start >/dev/null; wait_done
ok "trial: without Omarchy in the plan, pacman -Syu still ignores omarchy so a surprise push cannot slip in" 'grep -q "^pacman -Syu --noconfirm --ignore omarchy --ignore omarchy-dev --ignore omamobile-omarchy$" "$calls" && ! grep -q "^pacman -U " "$calls"'
printf 'omarchy 4.5.0-3 -> 4.9.0-1\n' >"$t/updates"; printf 'omarchy 4.9.0-1\n' >"$t/plan"
: >"$calls"; printf '1234\n' | python3 -I "$U" start --skip-patch-trial >/dev/null; wait_done
ok "trial: --skip-patch-trial overrides" 'grep -q "^pacman -Syu --noconfirm$" "$calls" && ! grep -q "^patches\|--ignore omarchy" "$calls"'
# Direct sudo wrapper test: missing tried file fails instead of silently continuing
rc=0; OMAMOBILE_PIN_OMARCHY=1 OMAMOBILE_TRIED_FILES="$t/pkgcache/missing-omarchy.pkg.tar.zst" OMAMOBILE_SUDO=$fake/sudo bash lib/update-bin/sudo env OMARCHY_UPDATE_PACMAN=1 pacman -Syu --noconfirm >/dev/null 2>"$t/pin-err" || rc=$?
ok "trial: missing cached tried package aborts instead of skipping" '[[ $rc == 1 ]] && grep -q "tried package file is missing" "$t/pin-err"'
mv "$t/updates.ok" "$t/updates"; mv "$t/plan.ok" "$t/plan"; rm -f "$t/trial" "$t/trial-rc"

# The device's update guard (omamobile-sm8150-update): the snapshot stand-in begins it before pacman, the update
# commits it after, and a changed system asks for the restart that runs the health check
cat >"$fake/update-guard" <<EOF
#!/bin/bash
echo "guard \$*" >>"$calls"
case \$1 in
  begin) [[ -e "$t/guard-begin-fail" ]] && { echo "update update-x is pending"; exit 1; }; echo external >"$t/guard-mode"; echo upgrading >"$t/guard-state" ;;
  commit) [[ -s "$t/guard-state" ]] || exit 0
          if [[ \$3 != 0 ]]; then echo failed-changed >"$t/guard-state"; echo "omamobile-sm8150-update: the update failed after changing packages"; exit 1; fi
          echo pending-reboot >"$t/guard-state"; echo "omamobile-sm8150-update: update-x installed; restart the phone" ;;
  ours) [[ -e "$t/guard-ours" ]] && { [[ \$2 == --list ]] && cat "$t/guard-ours" || rm "$t/guard-ours"; } ;;
  status) if [[ -s "$t/guard-state" ]]; then printf '{"pending": {"mode": "%s", "state": "%s"}, "last": "x"}\n' "\$(cat $t/guard-mode)" "\$(cat $t/guard-state)"
          else echo '{"pending": null, "last": "x"}'; fi ;;
esac
EOF
chmod +x "$fake/update-guard"
: >"$calls"; : >"$t/guard-state"
# the device repository's key step: as root, before any package list, and its failure stops nothing
printf '#!/bin/bash\necho "keys" >>"%s"; exit 1\n' "$calls" >"$fake/update-keys"; chmod +x "$fake/update-keys"
sed -i '2i echo checkupdates >>"'"$calls"'"' "$fake/checkupdates"
printf '1234\n' | OMAMOBILE_UPDATE_KEYS=$fake/update-keys python3 -I "$U" start >/dev/null; wait_done
ok "keys: fetched through sudo -n before the package lists, a failure is passed over" '[[ $(grep -xE "keys|checkupdates|pacman -Syu.*" "$calls" | cut -d" " -f1 | uniq | sed -n 1,2p | xargs) == "keys checkupdates" ]] && grep -c "^sudo -n $fake/update-keys$" "$calls" >/dev/null && grep -c "^pacman -Syu" "$calls" >/dev/null'
: >"$calls"; OMAMOBILE_UPDATE_KEYS=$fake/update-keys python3 -I "$U" check --json >/dev/null || true
ok "keys: looking for updates in the background asks for nothing (no sudo there)" '! grep -c "^keys$\|update-keys" "$calls" >/dev/null'
: >"$calls"; : >"$t/guard-state"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: snapshot stand-in begins it through sudo -n (rc 0, not 127)" 'grep -c "^sudo -n $fake/update-guard begin$" "$calls" >/dev/null && grep -c "^snapshot rc 0$" "$calls" >/dev/null'
ok "guard: begin before pacman -Syu, commit --rc 0 after the update" 'b=$(grep -n "^guard begin" "$calls" | cut -d: -f1); p=$(grep -n "^pacman -Syu" "$calls" | cut -d: -f1); c=$(grep -n "^guard commit --rc 0$" "$calls" | cut -d: -f1); [[ -n $b && -n $p && -n $c ]] && (( b < p && p < c ))'
ok "guard: a changed system asks for the restart (the health check)" 'python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"needs_reboot\"] and any(\"checks the update\" in r for r in d[\"reasons\"]), d"'
: >"$calls"; : >"$t/guard-state"; echo "omamobile-shell 0.2.182-1.24 -> 0.2.182-1.25" >"$t/guard-ours"
j=$(OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" check --json || true)
ok "guard: the check lists the phone's own newer build, which pacman's plan leaves out" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert \"omamobile-shell 0.2.182-1.24 -> 0.2.182-1.25\" in d[\"updates\"], d" "$j"'
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: ... and the update installs it between pacman and the commit" 'p=$(grep -n "^pacman -Syu" "$calls" | cut -d: -f1); o=$(grep -n "^guard ours$" "$calls" | cut -d: -f1); c=$(grep -n "^guard commit --rc 0$" "$calls" | cut -d: -f1); [[ -n $p && -n $o && -n $c ]] && (( p < o && o < c ))'
ok "guard: ... with no second round of migrations for it" '! sed "1,/^guard ours$/d" "$calls" | grep -c "^real-migrate" >/dev/null'
: >"$calls"; : >"$t/guard-state"; echo "omarchy 4.5.0-3 -> 4.6.2-1" >"$t/guard-ours"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: Omarchy itself from the phone's repository: tried from there, its migrations run after it, before the commit" 'grep -q "^sudo -n $fake/pacman -Swdd .* omamobile-sm8150/omarchy$" "$calls" && o=$(grep -n "^guard ours$" "$calls" | cut -d: -f1); m=$(grep -n "^real-migrate" "$calls" | tail -1 | cut -d: -f1); c=$(grep -n "^guard commit --rc 0$" "$calls" | cut -d: -f1); [[ -n $o && -n $m && -n $c ]] && (( o < m && m < c ))'
# Simulate the device repository bumping omarchy between patch_trial and guard ours
cat >"$fake/omarchy-update-bump" <<EOF
#!/bin/bash
echo "omarchy 4.5.0-3 -> 4.6.3-1" >"$t/guard-ours"
echo "omarchy-update \$* OMARCHY_UPDATE_LOGGED=\$OMARCHY_UPDATE_LOGGED OMAMOBILE_UPDATE=\$OMAMOBILE_UPDATE" >>"$calls"
sudo env OMARCHY_UPDATE_PACMAN=1 pacman -Syu --noconfirm || exit 1
EOF
chmod +x "$fake/omarchy-update-bump"
: >"$calls"; : >"$t/guard-state"; echo "omarchy 4.5.0-3 -> 4.6.2-1" >"$t/guard-ours"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard OMAMOBILE_OMARCHY_UPDATE=$fake/omarchy-update-bump python3 -I "$U" start >/dev/null; wait_done
ok "guard: device repository changing omarchy after the trial refuses guard ours" '! grep -q "^guard ours$" "$calls" && grep -q "changed omarchy to 4.6.3-1 after the patch trial" "$last"'
rm -f "$t/guard-ours" "$fake/omarchy-update-bump"

# A release with new patches of ours and the same Omarchy (v1.6.1, 1 January 2027): they were never tried and then refused
# as untried, after everything else was installed, and the restart took it all back. Every time
cp "$t/updates" "$t/updates.ok"; cp "$t/plan" "$t/plan.ok"; rm -f "$t/trial" "$t/trial-rc"
printf 'linux-firmware 1 -> 2\n' >"$t/updates"; printf 'linux-firmware 2\n' >"$t/plan"
both() { : >"$calls"; : >"$t/guard-state"; printf "$1" >"$t/guard-ours"; printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done; }
went_well() { grep -q "^guard ours$" "$calls" && grep -q "^guard commit --rc 0$" "$calls" && python3 -c "import json; assert json.load(open('$last'))['result'] == 'ok'"; }
touch "$t/has-installed"; both 'omamobile-omarchy 1-1 -> 2-1\n'
ok "same Omarchy, new patches: tried on the Omarchy that is here, then installed" 'went_well && grep -q "^patches trial --json --package .*/omarchy-4.0.4-2-aarch64.pkg.tar.zst --series-package .*/omamobile-omarchy-2-1-any.pkg.tar.zst$" "$calls"'
ok "same Omarchy, new patches: Omarchy itself is not installed again" '! grep -q "^pacman -\(U\|Syu\).*pkgcache/omarchy-" "$calls"'
echo '{"result": "failed", "message": "0053-x.patch does not apply"}' >"$t/trial"; echo 1 >"$t/trial-rc"; both 'omamobile-omarchy 1-1 -> 2-1\n'
ok "same Omarchy, new patches that don't fit: nothing is installed" '! grep -q "^pacman -Syu\|^guard ours$\|^guard begin" "$calls" && grep -q "0053-x.patch" "$last"'
j=$(OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" check --json || true)
ok "same Omarchy, new patches that don't fit: the sheet says so before the next try" 'python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert not d[\"ok\"] and any(\"0053-x.patch\" in b for b in d[\"blockers\"]), d" "$j"'
echo '{"result": "ok"}' >"$t/trial"; echo 0 >"$t/trial-rc"; both 'omamobile-omarchy 1-1 -> 2-1\n'
ok "a second run after a refusal goes through once they fit" went_well
rm "$t/has-installed"; both 'omamobile-omarchy 1-1 -> 2-1\n'
ok "the installed Omarchy is in no repository any more: said, and the update isn't held back for ever" 'went_well && ! grep -q "^patches trial" "$calls" && grep -q "be fetched for the trial" "$HOME/.local/state/omamobile/update/update.log"'
both 'omarchy 4.0.4-2 -> 4.0.4-2.1\nomamobile-omarchy 1-1 -> 2-1\n'
ok "both new: tried together, both installed" 'went_well && grep -q "^patches trial --json --package .*/omarchy-4.0.4-2.1-aarch64.pkg.tar.zst --series-package .*/omamobile-omarchy-2-1-any.pkg.tar.zst$" "$calls"'
both 'omamobile-shell 1-1 -> 1-2\n'
ok "neither new: no trial, the phone's own builds are installed" 'went_well && ! grep -q "^patches trial\|-Swdd" "$calls"'
mv "$t/updates.ok" "$t/updates"; mv "$t/plan.ok" "$t/plan"; rm -f "$t/trial" "$t/trial-rc" "$t/guard-ours"
: >"$calls"; : >"$t/guard-state"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard FAKE_UPDATE_RC=1 python3 -I "$U" start >/dev/null; wait_done
ok "guard: a failed update commits with its exit code and the restart goes back" 'grep -c "^guard commit --rc 1$" "$calls" >/dev/null && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"needs_reboot\"] and any(\"back to before\" in r for r in d[\"reasons\"]), d"'
: >"$calls"; : >"$t/guard-state"; touch "$t/guard-begin-fail"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: begin refused -> no update (it would have no way back), and it says why" '! grep -q "^pacman -Syu\|^guard commit" "$calls" && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"no way back\" in d[\"message\"] and \"is pending\" in d[\"message\"] and not d[\"needs_reboot\"], d"'
rm -f "$t/guard-begin-fail"
: >"$calls"; echo external >"$t/guard-mode"; echo pending-reboot >"$t/guard-state"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: an unfinished update -> restart first, no update" '! grep -q "^pacman -Syu\|^guard begin" "$calls" && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"restart the phone first\" in d[\"message\"], d"'
: >"$calls"; echo boot-b-failed >"$t/guard-state"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: boot_b not verified -> no update, says not to restart" '! grep -q "^pacman -Syu\|^guard begin" "$calls" && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"refused\" and \"Do not restart\" in d[\"message\"], d"'
: >"$calls"; echo rollback-failed >"$t/guard-state"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: a rollback that failed does not block updates for ever" 'grep -q "^guard begin --force$" "$calls" && grep -q "^pacman -Syu" "$calls"'
# boot_b could not be put back during this very update (commit exits 1), and Omarchy wanted a restart
cp "$fake/update-guard" "$fake/update-guard.ok"
sed -i "s/echo pending-reboot >/echo boot-b-failed >/; s/; restart the phone\"/; DO NOT RESTART THE PHONE\"; exit 1/" "$fake/update-guard"
: >"$calls"; : >"$t/guard-state"; mkdir -p "$HOME/.local/state/omarchy"; touch "$HOME/.local/state/omarchy/reboot-required"
printf '1234\n' | OMAMOBILE_UPDATE_GUARD=$fake/update-guard python3 -I "$U" start >/dev/null; wait_done
ok "guard: boot_b not restored -> not Updated, and no restart is asked for" 'grep -q "^pacman -Syu" "$calls" && python3 -c "import json; d=json.load(open(\"$last\")); assert d[\"result\"] == \"boot-unverified\" and not d[\"needs_reboot\"] and not d[\"reasons\"], d"'
rm -f "$HOME/.local/state/omarchy/reboot-required"; mv "$fake/update-guard.ok" "$fake/update-guard"

# ---------------------------------------------------------------- the notice after a rollback
# a made-up history, as `update-guard status` prints it
cat >"$fake/history-guard" <<EOF
#!/bin/bash
[[ \$1 == status ]] || exit 1
echo "pending: none"; echo "history:"; [[ -s "$t/history" ]] && sed 's/^/  /' "$t/history"; true
EOF
printf '#!/bin/bash\n[[ $1 == lock ]] && cat "%s"\n' "$t/locked" >"$fake/omarchy-shell"
chmod +x "$fake/history-guard" "$fake/omarchy-shell"
noted=$XDG_STATE_HOME/omamobile/update/rollback-noticed
mkdir -p "${noted%/*}"
h() { local at=$1; shift; printf '%s\t%s\n' "2027-01-$at+05:30" "$*" >>"$t/history"; }
fresh() { : >"$t/history"; rm -f "$noted"; echo false >"$t/locked"; }
note() { TZ=Asia/Kolkata OMAMOBILE_NOW="2027-01-${1:-01T21:00:00}+05:30" OMAMOBILE_UPDATE_GUARD=$fake/history-guard OMAMOBILE_SHELL=$fake/omarchy-shell python3 -I "$U" rollback-notice; }
says() { python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["state"] == sys.argv[2] and all(w in d.get("body", "") for w in sys.argv[3:]), d' "$@"; }
undone() { h 01T20:25:00 "$1 start external"; h 01T20:25:18 "$1 pacman-failed changed"; h 01T20:27:10 "$1 rollback-failed-update"; h 01T20:27:20 "$1 rolled-back to $1 (old root /x was kept)"; h 01T20:28:50 "$1 rollback-booted "; }

fresh
ok "rollback notice: no history, nothing said" 'says "$(note)" none'
fresh; h 01T20:00:00 "update-a start external"; h 01T20:05:00 "update-a kept"
ok "rollback notice: a kept update, nothing said" 'says "$(note)" none && [[ ! -e $noted ]]'
fresh; undone update-a
echo true >"$t/locked"
ok "rollback notice: locked, later" 'says "$(note)" later && [[ ! -e $noted ]]'
echo false >"$t/locked"
ok "rollback notice: quiet hours, later, also unlocked" 'says "$(note 02T03:30:00)" later && says "$(note 02T07:59:00)" later && [[ ! -e $noted ]]'
first=$(note 02T08:00:00)
ok "rollback notice: after 08:00 it says why and what to do" 'says "$first" show "stopped with an error partway through" "PIN twice" "Report a problem"'
ok "rollback notice: never twice for the same one" 'says "$(note 02T09:00:00)" none'
undone update-b
ok "rollback notice: a second rollback is said once too" 'says "$(note)" show && says "$(note)" none'
fresh; undone update-a; h 01T20:40:00 "update-b kept"
ok "rollback notice: a later kept update, nothing said" 'says "$(note)" none'
fresh; undone update-a
ok "rollback notice: an old record is not news" 'says "$(note 20T12:00:00)" none'
fresh; h 01T20:27:00 "update-a failed: FAIL gpu: no /dev/dri/renderD*;FAIL sound: no sound card"; h 01T20:27:20 "update-a rolled-back to update-a (old root /x was kept)"
ok "rollback notice: the boot after the rollback not checked yet, later" 'says "$(note)" later'
h 01T20:28:50 "update-a rollback-booted "
ok "rollback notice: a failed check in plain words" 'says "$(note)" show "the graphics did not work and there was no sound"'
fresh; h 01T20:27:20 "update-a rolled-back to update-a (old root /x was kept)"; h 01T20:28:50 "update-a rollback-booted "
ok "rollback notice: no reason recorded, says so" 'says "$(note)" show "did not record why"'
fresh; h 01T20:27:20 "boot-previous-a boot-previous to update-a (old root /x was kept)"; h 01T20:28:50 "boot-previous-a rollback-booted "
ok "rollback notice: going back by hand is not one" 'says "$(note)" none'
fresh; undone update-a
printf '{"result": "ok", "finished": "2027-01-01T20:26:00+05:30"}\n' >"$XDG_STATE_HOME/omamobile/update/last.json"
ok "status: a result from before the rollback is not brought up again" 'OMAMOBILE_UPDATE_GUARD=$fake/history-guard python3 -I "$U" status --json | python3 -c "import json,sys; assert not json.load(sys.stdin)[\"unseen\"]"'

exit $((failures > 0))
