#!/bin/bash
# SPDX-License-Identifier: MIT
# lib/cards against fakes: which card is taken back when; and the units that run it are staged.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/state/omamobile/update"
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$t/bin/$1"; chmod +x "$t/bin/$1"; }
# nmcli monitor: one line, after the network has become what "$t/next" says
fake nmcli 'if [[ $1 == monitor ]]; then sleep 0.5; [[ -e '"$t"'/next ]] && cp '"$t"'/next '"$t"'/net; echo changed; else cat '"$t"'/net; fi'
fake pacman 'echo "$2 $(cat "'"$t"'/installed")"'
fake omarchy-i18n '[[ $1 == firstRun.wifiTitle ]] && echo "Setup Wi-Fi"'
fake omarchy-shell '[[ ! -e "'"$t"'/shell-down" ]]'
fake omarchy-done '[[ ! -e "'"$t"'/first-run-pending" ]] || { rm "'"$t"'/first-run-pending"; exit 1; }'
fake omarchy-notification-dismiss 'echo "$1" >>"'"$t"'/dismissed"'
fake omarchy-notification-wait 'exit 0'
marker=$t/state/omamobile/cards-wifi-done
echo boot-1 >"$t/boot_id"; export OMAMOBILE_BOOT_ID=$t/boot_id
kernel="New kernel at the next restart"
kernel_seen() { mkdir -p "$t/state/omamobile"; echo boot-1 >"$t/state/omamobile/cards-boot"; }
run() { # run NETWORK INSTALLED COMMAND: sets out (what was taken back) and rc
  echo "$1" >"$t/net"; echo "$2" >"$t/installed"; : >"$t/dismissed"; rc=0
  PATH=$t/bin:$PATH XDG_STATE_HOME=$t/state OMAMOBILE_CARDS_SETTLE=0 OMAMOBILE_CARDS_POLL=0 OMAMOBILE_CARDS_QUIET=0.1 \
    timeout 10 bash lib/cards "$3" || rc=$?
  out=$(paste -sd, "$t/dismissed")
}
is() { [[ $2 == "$3" ]] || fail "$1: '$2', expected '$3'"; }
watch() { # watch NAME NETWORK-AT-START NETWORK-LATER TAKEN RC MARKER(yes|no)
  rm -f "$marker" "$t/next"; [[ -z $3 ]] || echo "$3" >"$t/next"
  run "$2" 4.6.3-1 watch
  is "$1: taken back" "$out" "$4"; is "$1: exit" "$rc" "$5"
  is "$1: marker" "$([[ -e $marker ]] && echo yes || echo no)" "$6"
}

watch "online already: ends" connected "" "Setup Wi-Fi" 0 yes
watch "a network without internet counts" "connected (site only)" "" "Setup Wi-Fi" 0 yes
watch "online later: ends then" disconnected connected "Setup Wi-Fi" 0 yes
# the fake monitor ends after its line: a watch still waiting exits 1, for systemd to start it again
watch "never online: keeps waiting" disconnected connecting "" 1 no
touch "$t/shell-down"; watch "the shell is gone: not done" connected "" "" 1 no; rm "$t/shell-down"
touch "$t/first-run-pending"; watch "first run still going: waits for it" connected "" "Setup Wi-Fi" 0 yes
[[ ! -e $t/first-run-pending ]] || fail "the first run was never asked about"

# the kernel card: this start's is left alone, the first login of the next start takes it back
kernel_seen; run connected 4.6.3-1 update; is "the start the kernel card was sent in" "$out" ""
echo boot-2 >"$t/boot_id"
touch "$t/shell-down"; run connected 4.6.3-1 update; is "no shell yet" "$out" ""; rm "$t/shell-down"
run connected 4.6.3-1 update; is "after the restart" "$out" "$kernel"
run connected 4.6.3-1 update; is "a package change later in that start" "$out" ""
rm "$t/state/omamobile/cards-boot"; run connected 4.6.3-1 update; is "the first login with this version" "$out" "$kernel"
run connected 4.6.3-1 update; is "no offer" "$out" ""
echo 'omarchy 4.6.3-1 -> 4.6.3-1.1' >"$t/state/omamobile/update/notified"
run connected 4.6.3-1 update; is "the offered version is not installed" "$out" ""; is "not installed: exit" "$rc" 0
run disconnected 4.6.3-1.1 update; is "the offered version is installed" "$out" "Update available"
run disconnected 4.6.3-1.2 update; is "a later one is installed" "$out" "Update available"
run connected 4.6.3-1.2 check; is "check does all" "$out" "Setup Wi-Fi,Update available"
echo 'Omarchy update' >"$t/state/omamobile/update/notified"
run disconnected 4.6.3-1.2 update; is "a marker that names no version" "$out" ""

grep -c '^ConditionPathExists=!%S/omamobile/cards-wifi-done$' systemd/user/omamobile-cards.service >/dev/null ||
  fail "the watch does not start again once done"
./install "$t/stage"
for f in usr/lib/omamobile-omarchy/cards usr/lib/systemd/user/omamobile-cards-update.service \
         usr/lib/systemd/user/graphical-session.target.wants/omamobile-cards.service \
         usr/lib/systemd/user/graphical-session.target.wants/omamobile-cards-update.service \
         usr/lib/systemd/user/graphical-session.target.wants/omamobile-cards-update.path; do
  [[ -e $t/stage/$f ]] || fail "not staged: $f"
done
echo "ok - the Wi-Fi card goes once connected and the watch ends for good; the update card goes once installed, the kernel card after the restart"
