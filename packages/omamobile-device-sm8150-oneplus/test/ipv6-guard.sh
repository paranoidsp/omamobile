#!/bin/bash
# ipv6-guard in a network namespace of its own (no root, nothing of this machine's network): unshare -rn test/ipv6-guard.sh
set -u
cd "$(dirname "$0")/.."
[[ ${1:-} == inside ]] || { command -v unshare >/dev/null && unshare -rn true 2>/dev/null && exec unshare -rn "$0" inside; echo "skip - ipv6-guard: no network namespace here"; exit 0; }
g=libexec/ipv6-guard
fail() { echo "not ok - ipv6-guard: $1"; ip -4 route; ip -6 route; exit 1; }
for d in wlan0 qmapmux0.0; do ip link add $d type dummy && ip link set $d up; done
ip addr add 192.0.2.2/24 dev wlan0; ip addr add 198.51.100.2/24 dev qmapmux0.0
ip -6 addr add 2001:db8:2::2/64 dev qmapmux0.0 nodad
ip route add default via 198.51.100.1 dev qmapmux0.0 metric 700
ip -6 route add default via 2001:db8:2::1 dev qmapmux0.0 metric 700
out6() { ip -6 route get 2001:db8:ffff::1 2>&1; }
$g once; out6 | grep -q qmapmux0.0 || fail "mobile data alone keeps IPv6"
ip route add default via 192.0.2.1 dev wlan0 metric 600
$g once; out6 | grep -qi "unreachable\|no route" || fail "beside a Wi-Fi without IPv6 nothing goes out over mobile data"
$g once; (( $(ip -6 route show default | grep -c unreachable) == 1 )) || fail "added once"
# the Wi-Fi brings IPv6 of its own: it wins
ip -6 addr add 2001:db8:1::2/64 dev wlan0 nodad; ip -6 route add default via 2001:db8:1::1 dev wlan0 metric 600
out6 | grep -q "dev wlan0" || fail "the Wi-Fi's own IPv6 carries"
ip -6 route del default dev wlan0
# a Wi-Fi without internet goes behind mobile data: IPv6 there again
ip route del default dev wlan0; ip route add default via 192.0.2.1 dev wlan0 metric 20600
$g once; out6 | grep -q qmapmux0.0 || fail "a Wi-Fi without internet does not hold IPv6 back"
ip route del default dev wlan0
# watching: the route follows the changes by itself
$g watch & w=$!; sleep 0.5
ip route add default via 192.0.2.1 dev wlan0 metric 600; sleep 2.5
ip -6 route show default | grep -q unreachable || fail "watch: set when Wi-Fi takes over"
ip route del default dev wlan0; sleep 2.5
ip -6 route show default | grep -q unreachable && fail "watch: removed when Wi-Fi is gone"
ip route add default via 192.0.2.1 dev wlan0 metric 600; sleep 2.5
kill $w; wait $w 2>/dev/null
ip -6 route show default | grep -q unreachable && fail "stopping the service removes the route"
out6 | grep -q qmapmux0.0 || fail "after stop mobile data has IPv6"
echo "ok - ipv6-guard: IPv6 stays off mobile data only while a Wi-Fi carries IPv4"
