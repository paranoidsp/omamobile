#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-dns without a network: typed addresses, what dnsproxy is told, a name server's reply, the Settings rows"""
import importlib.machinery
import importlib.util
import os
import re
import socket
import struct
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("dns", HERE + "/../bin/omamobile-dns")
dns = importlib.util.module_from_spec(importlib.util.spec_from_loader("dns", loader))
sys.dont_write_bytecode = True
loader.exec_module(dns)
n = 0


def ok(cond, what):
    global n
    n += 1
    print(("ok %d - " if cond else "not ok %d - ") % n + what)
    if not cond:
        sys.exit(1)


def refused(text):
    try:
        dns.own_servers(text)
    except dns.Refused as e:
        return str(e)
    return ""


rows = [l.split() for l in open(HERE + "/../settings-root.d/60-dns.conf") if l.strip() and l[0] != "#"]
allowed = {r[0]: r[1] for r in rows}
for typed, want in {
    "9.9.9.9": ["9.9.9.9"], " 9.9.9.9,  1.1.1.1 ": ["9.9.9.9", "1.1.1.1"], "192.168.1.1": ["192.168.1.1"], "2620:FE::FE": ["2620:fe::fe"],
    "https://dns.quad9.net": ["https://dns.quad9.net/dns-query"], "HTTPS://dns.quad9.net/dns-query": ["https://dns.quad9.net/dns-query"],
    "https://9.9.9.9:8443/x": ["https://9.9.9.9:8443/x"], "": [],
}.items():
    got = dns.own_servers(typed)
    word = "+".join(got) or "none"
    ok(got == want and re.fullmatch(allowed["dns_own"], word) and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._/+:-]{0,63}", word) and ".." not in word,
       "typed %r" % typed)
for typed in ("quad9", "dns.quad9.net", "9.9.9", "9.9.9.999", "0.0.0.0", "127.0.0.1", "::1", "224.0.0.1", "169.254.1.1", "fe80::1", "http://9.9.9.9", "https://", "https://nodot",
              "https://a..b/x", "https://9.9.9.999", "https://a.b/x?y", "https://a.b/'", "https://a.b/\n- x", "9.9.9.9;$(id)", "-9.9.9.9", "https://%s.com" % ("a" * 70)):
    ok(refused(typed), "refused %r: %s" % (typed, refused(typed)[:60]))

base = dict(dns.DEFAULT, provider="quad9")
off, possible, always = (dict(base, encryption=e) for e in dns.ENCRYPTION)
ok(dns.servers(off)[1] == [], "off: no HTTPS")
text = dns.proxy_config(always, *dns.servers(always))
ok("fallback" not in text and not re.search(r"^  - '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+'$", text.replace("  - '127.0.0.1'\n", ""), re.M),
   "always: dnsproxy is given no unencrypted server, not even to find the server's address")
ok("fallback:\n  - '9.9.9.9'" in dns.proxy_config(possible, *dns.servers(possible)), "when possible: the same server without encryption")
ok("https://[2620:fe::fe]/dns-query" in text, "an IPv6 server over HTTPS")
only = dict(always, provider="own", own="https://dns.example.org/dns-query")
ok(dns.servers(only) == ([], ["https://dns.example.org/dns-query"]), "a server typed as https://")

q = b"\x04ping\x06omacom\x02io\x00" + struct.pack(">HH", 1, 1)
head = lambda i, f, a: struct.pack(">6H", i, f, 1, a, 0, 0)
alias = b"\xc0\x0c" + struct.pack(">HHIH", 5, 1, 9, 4) + b"\x01x\xc0\x11"
a = b"\x01x\xc0\x11" + struct.pack(">HHIH", 1, 1, 9, 4) + socket.inet_aton("203.0.113.9")
ok(dns.first_address(head(7, 0x8180, 2) + q + alias + a, 7) == "203.0.113.9", "a reply with an alias before the address")
ok(dns.first_address(head(7, 0x8183, 0) + q, 7) is None and dns.first_address(head(8, 0x8180, 1) + q + a, 7) is None, "no address, and a reply to someone else's question")
bad = 0
for cut in range(len(head(7, 0x8180, 2) + q + alias + a)):
    try:
        dns.first_address((head(7, 0x8180, 2) + q + alias + a)[:cut], 7)
    except (OSError, ValueError, IndexError, struct.error):
        pass
    except Exception:
        bad += 1
ok(not bad, "a reply cut anywhere is only an error that is handled")

page = tomllib.load(open(HERE + "/../settings.d/57-dns.toml", "rb"))
row = lambda key: page["connectivity." + key]
ok(set(row("dns")["choices"]) == set(dns.PROVIDERS) | {"automatic", "own"} == set(re.findall(r"\w+", allowed["dns_provider"])), "Settings, the root helper and the program agree on the servers")
ok(tuple(row("dns_encryption")["choices"]) == dns.ENCRYPTION and set(re.findall(r"\w+", allowed["dns_encryption"])) == set(dns.ENCRYPTION), "and on the encryption")
ok(row("dns")["default"] == dns.DEFAULT["provider"] and row("dns_encryption")["default"] == dns.DEFAULT["encryption"], "and on what is so at first")
print("1..%d" % n)
