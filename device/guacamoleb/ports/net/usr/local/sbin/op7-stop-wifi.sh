#!/bin/sh
# Tear down wlan0 and OnePlus 7 MPSS cleanly on shutdown.
# Ported from tools/build-standalone-rootfs.sh for Arch Linux ARM (omamobile).
set -u

DM_FILE=/sys/module/qcom_scm/parameters/download_mode

log() {
	T=$(cut -d' ' -f1 /proc/uptime 2>/dev/null || echo "?")
	logger -t op7-stop-wifi "[$T] $*" 2>/dev/null || true
	echo "op7-stop-wifi [$T]: $*"
}

log "begin shutdown teardown"
if command -v nmcli >/dev/null 2>&1; then
	nmcli -w 5 dev disconnect wlan0 >/dev/null 2>&1 || true
fi
if ip link show wlan0 >/dev/null 2>&1; then
	ip link set wlan0 down >/dev/null 2>&1 || true
fi
sleep 1
log "wlan0 down complete"

# Keep download_mode while the crash-dump override file exists (a service restart must not disarm the dump).
if [ -w "$DM_FILE" ] && [ ! -e /etc/mobile-os/allow-modem-with-dload ]; then
	echo off > "$DM_FILE" 2>/dev/null || true
fi

# Stop MPSS (modem) only — matched by name so an ADSP remoteproc cannot shift its index.
# Do NOT force-stop ADSP via sysfs while GLINK/APR clients are active (triggers 05c6:900e).
for RP_DIR in /sys/class/remoteproc/remoteproc*; do
	[ -f "$RP_DIR/state" ] || continue
	RP_NAME=$(cat "$RP_DIR/name" 2>/dev/null || basename "$RP_DIR")
	case "$RP_NAME" in
		*modem*|*mpss*|*4080000*) ;;
		*) continue ;;
	esac
	if [ -w "$RP_DIR/recovery" ]; then
		echo disabled > "$RP_DIR/recovery" 2>/dev/null || true
	fi
	ST=$(cat "$RP_DIR/state" 2>/dev/null || echo "unknown")
	log "$(basename "$RP_DIR") ($RP_NAME) initial state=$ST"
	if [ "$ST" = "running" ]; then
		echo stop > "$RP_DIR/state" 2>/dev/null || true
		i=0
		while [ "$i" -lt 10 ]; do
			ST=$(cat "$RP_DIR/state" 2>/dev/null || echo "unknown")
			if [ "$ST" = "offline" ]; then
				break
			fi
			i=$((i + 1))
			sleep 1
		done
		log "$(basename "$RP_DIR") ($RP_NAME) post-stop state=$ST (waited ${i}s)"
	fi
done

sleep 2
sync
log "shutdown teardown complete"
