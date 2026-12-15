#!/bin/sh
# Start OnePlus 7 MPSS for WCN3998 Wi-Fi (guarded).
# Ported from tools/build-standalone-rootfs.sh for Arch Linux ARM (omamobile).
# Safety invariants:
#   - rmtfs.service must be masked (never write modemst1/2, fsg, fsc).
#   - download_mode must be off/0/N unless /etc/mobile-os/allow-modem-with-dload has a future expires=<epoch>.
#   - recovery is forced to disabled before starting MPSS.
set -eu

DM_FILE=/sys/module/qcom_scm/parameters/download_mode
ATH_DIR=/usr/lib/firmware/ath10k/WCN3990/hw1.0
BDWLAN=/run/msm-firmware-loader/target/bdwlan.bin

find_mpss() {
	for d in /sys/class/remoteproc/remoteproc*; do
		[ -r "$d/name" ] || continue
		case "$(cat "$d/name" 2>/dev/null)" in
			*modem*|*mpss*|*4080000*) echo "$d"; return 0 ;;
		esac
	done
	return 1
}

log() {
	T=$(cut -d' ' -f1 /proc/uptime 2>/dev/null || echo "?")
	logger -t op7-start-wifi "[$T] $*" 2>/dev/null || true
	echo "op7-start-wifi [$T]: $*"
}

if [ "$(systemctl is-enabled rmtfs.service 2>/dev/null || true)" != "masked" ]; then
	log "rmtfs.service is not masked; refusing to start modem"
	exit 1
fi

if [ ! -r "$DM_FILE" ]; then
	log "missing $DM_FILE; refusing to start modem"
	exit 1
fi
DM=$(cat "$DM_FILE")
# Crash-dump override (owner approval 2026-12-15 18:18 IST, docs/runbooks/crashdump.md): MPSS may start
# under download_mode!=off ONLY while /etc/mobile-os/allow-modem-with-dload exists with a future
# expires=<epoch> line. An agent writes it only while daresso's mobile-os-crashdump-watch is armed.
OVR=/etc/mobile-os/allow-modem-with-dload
EXP=""
dload_override_ok() {
	[ -r "$OVR" ] || return 1
	EXP=$(sed -n 's/^expires=\([0-9][0-9]*\)$/\1/p' "$OVR" | head -n1)
	[ -n "$EXP" ] && [ "$(date +%s)" -lt "$EXP" ]
}
case "$DM" in
	off|N|n|0) ;;
	*)
		if dload_override_ok; then
			log "download_mode=$DM but $OVR valid until $EXP; starting modem (crash-dump test)"
		else
			log "download_mode=$DM (not off/0/N) and no valid $OVR; refusing to start modem"
			exit 1
		fi
		;;
esac

RP_DIR=$(find_mpss || true)
if [ -z "$RP_DIR" ] || [ ! -e "$RP_DIR/state" ]; then
	log "MPSS remoteproc not present; skipping"
	exit 0
fi

if [ -d "$ATH_DIR" ]; then
	for f in "$ATH_DIR"/board-2.bin*; do
		[ -e "$f" ] || continue
		mkdir -p "$ATH_DIR/board-2.bin.disabled"
		mv "$f" "$ATH_DIR/board-2.bin.disabled/"
	done
	if [ ! -s "$ATH_DIR/board.bin" ] && [ -r "$BDWLAN" ]; then
		cp -L "$BDWLAN" "$ATH_DIR/board.bin"
		chmod 644 "$ATH_DIR/board.bin"
	fi
fi

i=0
while [ "$i" -lt 15 ]; do
	if systemctl is-active --quiet tqftpserv.service && systemctl is-active --quiet rmtfs-dir.service; then
		break
	fi
	i=$((i + 1))
	sleep 1
done
if ! systemctl is-active --quiet tqftpserv.service || ! systemctl is-active --quiet rmtfs-dir.service; then
	log "tqftpserv or rmtfs-dir not active after 15s; aborting modem start"
	exit 1
fi

if command -v qrtr-lookup >/dev/null 2>&1; then
	j=0
	while [ "$j" -lt 15 ]; do
		QL=$(qrtr-lookup 2>/dev/null || true)
		if printf '%s\n' "$QL" | grep -qE '(^|[[:space:]])4096([[:space:]]|$)|TFTP' && \
		   printf '%s\n' "$QL" | grep -qE '(^|[[:space:]])14([[:space:]]|$)|RMTFS|Remote'; then
			log "QRTR 14+4096 registered after ${j}s; settling 4s"
			break
		fi
		j=$((j + 1))
		sleep 1
	done
	sleep 4
else
	log "qrtr-lookup not found; sleeping 5s for QRTR bind"
	sleep 5
fi

echo disabled > "$RP_DIR/recovery"
STATE=$(cat "$RP_DIR/state")
log "starting $(basename "$RP_DIR") (initial state=$STATE, download_mode=$DM)"
if [ "$STATE" = "offline" ]; then
	echo start > "$RP_DIR/state"
fi
