#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/netinfo.py against stand-ins for nmcli, resolvectl, iw, mmcli, ip, ping and omarchy-dns. Every value is made
up (documentation addresses, a zero IMEI): nothing is read from the computer this runs on."""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
BACKEND = os.path.join(HERE, "../backends/netinfo.sh")
T = tempfile.mkdtemp(prefix="netinfo-")
FAKE = r'''#!/usr/bin/env python3
import json, os, sys
name, a = os.path.basename(sys.argv[0]), " ".join(sys.argv[1:])
w = json.load(open(os.environ["WORLD"]))
with open(os.environ["WORLD"] + ".calls", "a") as f:
    f.write(name + " " + a + "\n")
for key, out in w.items():
    cmd, _, part = key.partition(" ")
    if cmd == name and part in a:
        if out is None:
            sys.exit(1)
        print(out)
        sys.exit(0)
sys.exit(1)
'''
for name in ("nmcli", "resolvectl", "iw", "mmcli", "ip", "ping", "omarchy-dns", "omamobile-battery"):
    with open(os.path.join(T, name), "w") as f:
        f.write(FAKE)
    os.chmod(os.path.join(T, name), 0o755)
for dev, mac in (("wlan0", "02:00:00:00:00:01"),):
    os.makedirs("%s/sys/class/net/%s/phy80211" % (T, dev))
    open("%s/sys/class/net/%s/phy80211/macaddress" % (T, dev), "w").write(mac + "\n")
    os.makedirs("%s/sys/class/net/%s/statistics" % (T, dev))
    open("%s/sys/class/net/%s/statistics/rx_bytes" % (T, dev), "w").write("5300000\n")
    open("%s/sys/class/net/%s/statistics/tx_bytes" % (T, dev), "w").write("900\n")

WLAN = "\n".join(["GENERAL.HWADDR:02:00:00:00:00:99", "IP4.ADDRESS[1]:192.0.2.20/24", "IP4.GATEWAY:192.0.2.1",
                  "IP6.ADDRESS[1]:2001:db8::20/64", "IP6.ADDRESS[2]:fe80::20/64", "IP6.GATEWAY:--",
                  "DHCP4.OPTION[1]:expiry = 9999999999"])
GSM = "\n".join(["GENERAL.IP-IFACE:mob0", "IP4.ADDRESS[1]:198.51.100.7/30", "IP4.GATEWAY:198.51.100.8"])
MODEM = json.dumps({"modem": {"generic": {"state": "connected", "access-technologies": ["lte"], "signal-quality": {"value": "61"},
                                          "equipment-identifier": "IMEI-MADE-UP", "own-numbers": ["NUMBER-MADE-UP"], "sim": "/x/SIM/0"},
                              "3gpp": {"operator-name": "Example Tel", "registration-state": "home"}}})
WORLD = {
    "nmcli DEVICE,TYPE": "wlan0:wifi:connected:Example Net\nqrtr0:gsm:connected:Example Cell\ntailscale0:tun:connected (externally):tailscale0",
    "nmcli show wlan0": WLAN, "nmcli show qrtr0": GSM,
    "nmcli IN-USE": " :WPA1:1\n*:WPA2 WPA3:36", "nmcli gsm.apn": "apn.example", "nmcli connectivity": "full",
    "iw link": "Connected to 02:00:00:00:00:aa (on wlan0)\n\tSSID: Example Net\n\tfreq: 5180\n\tsignal: -52 dBm\n"
               "\trx bitrate: 433.3 MBit/s VHT-MCS 9\n\ttx bitrate: 390.0 MBit/s",
    "mmcli -m any": MODEM, "mmcli -i": json.dumps({"sim": {"properties": {"iccid": "SIM-MADE-UP"}}}),
    "ip route": json.dumps([{"dev": "wlan0", "gateway": "192.0.2.1"}]), "omarchy-dns ": "Cloudflare",
    "resolvectl dnsovertls": "Global: opportunistic\nLink 2 (wlan0): opportunistic\nLink 3 (mob0): no\nLink 4 (tailscale0): no\nLink 5 (usb0): no",
    "resolvectl default-route": "Link 2 (wlan0): yes\nLink 3 (mob0): yes\nLink 4 (tailscale0): no\nLink 5 (usb0): no",
    "resolvectl domain": "Global:\nLink 2 (wlan0):\nLink 3 (mob0):\nLink 4 (tailscale0):\nDelegate own: example.ts.net",
    "resolvectl dns": "Global: 1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com\n        2606:4700:4700::1111#cloudflare-dns.com\n"
                      "Link 2 (wlan0): 1.1.1.1 1.0.0.1\nLink 3 (mob0): 203.0.113.53 203.0.113.54\nLink 4 (tailscale0):\n"
                      "Link 5 (usb0):\nDelegate own: 100.100.100.100",
    "resolvectl query": "ping.example: 192.0.2.99", "ping ": "1 packets transmitted, 1 received",
    "omamobile-battery network": json.dumps({"network": [
        {"wifi_in_kB": 2000, "wifi_out_kB": 300, "mobile_in_kB": 40, "mobile_out_kB": 1},
        {"wifi_in_kB": 1000, "wifi_out_kB": 0, "mobile_in_kB": 0, "mobile_out_kB": 0}]}),
}
n_ok = 0


def ok(cond, what):
    global n_ok
    if not cond:
        print("not ok - %s" % what, file=sys.stderr)
        sys.exit(1)
    n_ok += 1
    print("ok - %s" % what)


def run(verb, **change):
    world = dict(WORLD)
    world.update({k.replace("_", " ", 1): v for k, v in change.pop("changes", {}).items()})
    path = os.path.join(T, "world.json")
    json.dump(world, open(path, "w"))
    open(path + ".calls", "w").close()
    r = subprocess.run(["bash", BACKEND, verb], capture_output=True, text=True, timeout=60,
                       env=dict(os.environ, PATH=T + ":/usr/bin", WORLD=path, NETINFO_SYS=T + "/sys"))
    out = json.loads(r.stdout)
    got = {s["title"]: {x["label"]: x for x in s["rows"]} for s in out.get("sections", [])}
    return got, out, r, open(path + ".calls").read()


got, out, r, calls = run("show")
ok(list(got) == ["Now", "DNS", "Wi-Fi", "Mobile data"], "the four sections: %s" % list(got))
ok(got["Now"]["New connections go over"]["value"] == "Wi-Fi" and got["Now"]["Internet"]["value"] == "Yes"
   and got["Now"]["VPN"]["value"] == "Tailscale", "what is in use now")
d = {k: v["value"] for k, v in got["DNS"].items()}
ok(d["Your setting"] == "Cloudflare", "the setting")
ok(d["Asked: from your setting"].startswith("Cloudflare: 1.1.1.1, 1.0.0.1, 2606:4700:4700::1111")
   and "encrypted when the server allows it" in d["Asked: from your setting"], "servers of the setting, a wrapped line too")
ok("Asked: Wi-Fi's own" not in d, "the setting's servers on the link are said once")
ok(d["Asked: mobile data's own"] == "203.0.113.53, 203.0.113.54\nnot encrypted", "the mobile network's own servers are shown")
ok(got["DNS"]["Note"]["bad"] and "mobile data" in d["Note"], "and said plainly to be asked too")
ok(d["Names under example.ts.net"] == "100.100.100.100\nasked through Tailscale", "the names kept for Tailscale")
ok(not any(x.startswith("Asked: usb0") for x in d), "a link that takes no lookups is left out")
w = {k: v["value"] for k, v in got["Wi-Fi"].items()}
ok(w["Network"] == "Example Net" and w["Band"] == "5 GHz, channel 36" and w["Signal"] == "very good (-52 dBm)"
   and w["Security"] == "WPA2 WPA3", "Wi-Fi: name, band, signal, security: %s" % w)
ok(w["IPv4"] == "192.0.2.20/24" and w["IPv6"] == "2001:db8::20/64" and w["Gateway"] == "192.0.2.1", "addresses, no link-local")
ok("set by the system" in w["MAC address this network sees"], "a changed MAC address is said")
ok(w["Data today"] == "3.0 MB received, 300 kB sent" and "Data since the phone started" not in w, "today's data per link: %s" % w)
ok(w["Address lease"].endswith("min left"), "lease time")
m = {k: v["value"] for k, v in got["Mobile data"].items()}
ok(m["Provider"] == "Example Tel" and m["Network"] == "LTE" and m["Signal"] == "61 %" and m["APN"] == "apn.example"
   and m["IPv4"] == "198.51.100.7/30", "mobile data: %s" % m)
ok("IMEI-MADE-UP" not in r.stdout and "NUMBER-MADE-UP" not in r.stdout, "no IMEI, number or SIM number in show")
ok(r.stderr == "" and not any(c in calls for c in ("ping", "resolvectl query", "mmcli -i")), "show sends nothing and logs nothing")

got, _, _, _ = run("show", changes={"omamobile-battery_network": None})
ok(got["Wi-Fi"]["Data since the phone started"]["value"] == "5.3 MB received, 900 B sent", "without battery statistics: since the start")
got, _, _, _ = run("show", changes={"omarchy-dns_": "DHCP", "resolvectl_dns": "Link 2 (wlan0): 192.168.1.1\nLink 3 (mob0): 203.0.113.53",
                                    "resolvectl_dnsovertls": "Link 2 (wlan0): no\nLink 3 (mob0): no"})
d = {k: v["value"] for k, v in got["DNS"].items()}
ok(d["Your setting"] == "Automatic" and d["Asked: Wi-Fi's own"].startswith("a private address: 192.168.1.1")
   and "Note" not in d, "automatic: each link's servers, no warning: %s" % d)
got, _, _, _ = run("show", changes={"resolvectl_dns": "Link 2 (wlan0): 192.0.2.1\nLink 4 (tailscale0): 100.100.100.100",
                                    "resolvectl_domain": "Link 4 (tailscale0): ~. example.ts.net",
                                    "resolvectl_default-route": "Link 2 (wlan0): yes\nLink 4 (tailscale0): yes"})
d = {k: v["value"] for k, v in got["DNS"].items()}
ok("Asked: Tailscale's own" in d and "Asked: Wi-Fi's own" not in d, "Tailscale taking every name is what is shown: %s" % d)
got, _, _, _ = run("show", changes={"resolvectl_dns": None, "iw_link": "Not connected.", "mmcli_-m any": None,
                                    "nmcli_DEVICE,TYPE": "wlan0:wifi:disconnected:", "ip_route": None, "nmcli_connectivity": "none"})
ok(got["Now"]["New connections go over"]["bad"] and got["Wi-Fi"]["State"]["value"] == "Not connected"
   and "Mobile data" not in got and got["DNS"]["In use"]["bad"], "no network at all still answers: %s" % got)

got, _, r, calls = run("test")
ok([x["value"].split(",")[0] for x in got["Test"].values()] == ["OK", "OK", "OK"], "test: gateway, name, internet")
got, _, _, _ = run("test", changes={"ping_": None})
ok(got["Test"]["Gateway"]["bad"] and got["Test"]["Gateway"]["value"] == "No answer" and not got["Test"]["Looking up a name"]["bad"],
   "a silent gateway is marked")
got, _, r, _ = run("ids")
i = {k: v["value"] for k, v in got["This phone"].items()}
ok(i == {"IMEI": "IMEI-MADE-UP", "Phone number": "NUMBER-MADE-UP", "SIM number": "SIM-MADE-UP"} and r.stderr == "",
   "ids, only when asked")
got, out, r, _ = run("show", changes={"mmcli_-m any": '{"modem": {"generic": "192.0.2.123 broken"}}'})
ok("error" in out and "192.0.2.123" not in r.stdout + r.stderr, "a fault names its kind, never what was read")
print("1..%d" % n_ok)
