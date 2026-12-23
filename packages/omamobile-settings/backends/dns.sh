#!/bin/bash
# SPDX-License-Identifier: MIT
# DNS for the Settings app; one line of JSON. omarchy-dns says what is chosen, so Omarchy's own menu and this always agree.
#   dns.sh get server|own
#   dns.sh set server automatic|cloudflare|google|alidns       dns.sh set own "9.9.9.9 1.1.1.1" (empty: automatic)
set -uo pipefail
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
root=${OMAMOBILE_ROOT_SH:-/usr/lib/omamobile-settings/backends/root.sh}
now() { case $(omarchy-dns 2>/dev/null) in Cloudflare) echo cloudflare ;; Google) echo google ;; AliDNS) echo alidns ;; DHCP) echo automatic ;; Custom) echo own ;; *) return 1 ;; esac; }
case "${1:-} ${2:-}" in
  "get server") v=$(now) || fail "omarchy-dns doesn't answer"; printf '{"value":"%s"}\n' "$v" ;;
  "get own") v=''; [[ $(now) != own ]] || v=$(sed -n 's/^servers=//p' /etc/NetworkManager/conf.d/20-omarchy-dns.conf 2>/dev/null | tr -cd '0-9a-fA-F.:,')
    printf '{"value":"%s"}\n' "${v//,/, }" ;;
  "set server") case ${3:-} in
      automatic|cloudflare|google|alidns) exec "$root" dns "$3" ;;
      own) [[ $(now) == own ]] || fail "type the address of your own server in the row below" ;;
      *) fail "not one of the servers" ;; esac ;;
  "set own") v=$(python3 -I - "${3:-}" <<'P'
import ipaddress, sys
try:
    a = [ipaddress.ip_address(w) for w in sys.argv[1].replace(",", " ").split()]
    assert len(a) <= 3 and not any(x.is_loopback or x.is_unspecified or x.is_multicast or x.is_link_local for x in a)
    print("+".join(map(str, a)) or "automatic")
except (ValueError, AssertionError):
    sys.exit(1)
P
    ) || fail "type one to three addresses, for example 9.9.9.9 or 2620:fe::fe"
    # an address that starts with a colon is no plain word for the root helper
    [[ $v != :* && ${#v} -le 63 ]] || fail "too long: type fewer addresses"
    [[ $v != automatic || $(now) == own ]] || exit 0
    exec "$root" dns "$v" ;;
  *) fail "usage: dns.sh get|set server|own [VALUE]" ;;
esac
