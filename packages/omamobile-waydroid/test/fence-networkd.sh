#!/bin/bash
# SPDX-License-Identifier: MIT
# Review test (galadriel): can an Android app reach the tailnet or the USB network after
# systemd-networkd restarted, or after usb0 was made anew? Both phones run networkd for usb0,
# and it removes every routing rule it didn't make. Real pings through a private network:
# android -> waydroid0 -> phone -> tailscale0 | usb0 | wlan0. Needs unshare with subuids, networkd, ping.
# FENCE=path tries another fence with the same on|off.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
if [[ ${1:-} != inside ]]; then exec unshare --map-auto --map-root-user -nm bash "test/fence-networkd.sh" inside; fi
fence=${FENCE:-lib/omamobile-waydroid-fence}; bad=0
mount -t sysfs -o ro s /sys; mount -t tmpfs t /run
mkdir -p /run/systemd/network /run/systemd/netif; chown -R systemd-network /run/systemd/netif
cp ../omamobile-device-guacamoleb/vendor/systemd/network/20-usb-gadget.network /run/systemd/network/
shopt -s nullglob; for f in ../omamobile-*/vendor/systemd/networkd.conf.d/*.conf systemd/networkd.conf.d/*.conf; do
  mkdir -p /run/systemd/networkd.conf.d; cp "$f" /run/systemd/networkd.conf.d/; done
ip netns add android; ip netns add far
link() { ip link add "$1" type veth peer name "far-$1" netns far; ip -n far link set "far-$1" up; ip link set "$1" up; }
ip link set lo up; ip -n far link set lo up
ip link add waydroid0 type bridge; ip addr add 192.168.240.1/24 dev waydroid0; ip addr add fd00:240::1/64 dev waydroid0 nodad; ip link set waydroid0 up
ip link add va type veth peer name eth0 netns android; ip link set va master waydroid0 up
ip -n android addr add 192.168.240.112/24 dev eth0; ip -n android addr add fd00:240::112/64 dev eth0 nodad; ip -n android link set eth0 up
ip -n android route add default via 192.168.240.1; ip -n android -6 route add default via fd00:240::1
for a in 100.90.1.1/32 1.1.1.1/32; do ip -n far addr add $a dev lo; done; ip -n far addr add fd7a:115c:a1e0::9/128 dev lo nodad
usb() { link usb0; ip addr replace 172.16.42.1/24 dev usb0; ip -n far addr add 172.16.42.2/24 dev far-usb0; }
tail_() { ip route replace 100.64.0.0/10 dev tailscale0 table 52; ip -6 route replace fd7a:115c:a1e0::/48 dev tailscale0 table 52
  for f in -4 -6; do ip $f rule del priority 5270 2>/dev/null || :; ip $f rule add priority 5270 lookup 52; done; }  # tailscaled puts its rules back by itself
link tailscale0; link wlan0; usb
ip addr add 10.9.0.1/24 dev wlan0; ip -n far addr add 10.9.0.2/24 dev far-wlan0; ip route add default via 10.9.0.2
ip addr add 100.100.1.1/32 dev tailscale0; ip addr add fd7a:115c:a1e0::1/128 dev tailscale0 nodad
ip -n far -6 route add default dev far-tailscale0
ip -n far route add 100.100.1.1/32 dev far-tailscale0
nft 'table ip lxc { chain post { type nat hook postrouting priority 100; ip saddr 192.168.240.0/24 ip daddr != 192.168.240.0/24 masquerade; }; }'   # as waydroid-net.sh
for i in tailscale0:far-tailscale0; do a=$(ip -n far -br link show "${i#*:}" | awk '{print $3}')
  ip neigh add 100.90.1.1 lladdr "$a" dev tailscale0; ip neigh add fd7a:115c:a1e0::9 lladdr "$a" dev tailscale0
  b=$(ip -br link show tailscale0 | awk '{print $3}'); for x in fd00:240::112 100.100.1.1; do ip -n far neigh add $x lladdr "$b" dev far-tailscale0; done; done
echo 1 >/proc/sys/net/ipv4/ip_forward; echo 1 >/proc/sys/net/ipv6/conf/all/forwarding
tail_
p() { ip netns exec android ping -c 1 -W 1 "$1" >/dev/null 2>&1 && echo -n "yes " || echo -n "no "; }
look() { tail_; r="$(p 100.90.1.1)$(p fd7a:115c:a1e0::9)$(p 172.16.42.2)$(p 1.1.1.1)"
  if [[ $r == "$2" ]]; then echo "ok - $1: $r"; else echo "not ok - $1: $r (want $2)"; bad=1; fi; }
nd() { SYSTEMD_LOG_LEVEL=err /usr/lib/systemd/systemd-networkd >/dev/null 2>&1 & pid=$!; sleep 3; }
echo "# Android reaches: tailnet, tailnet IPv6, USB, internet"
nd; look "no fence: the test network works" "yes yes yes yes "
bash "$fence" on; look "fence on" "no no no yes "
kill $pid; wait $pid || :; nd; look "systemd-networkd restarted" "no no no yes "
bash "$fence" off; bash "$fence" on
ip link del usb0; sleep 1; usb; sleep 3; look "usb0 made anew" "no no no yes "
kill $pid; exit $bad
