#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Network details for the Settings app, as one line of JSON. It reads only, when asked: no daemon, no timer, no log.

  netinfo.py show   what is in use now, DNS, Wi-Fi, mobile data: {"sections": [{"title", "rows": [{"label", "value", "bad"}]}]}
  netinfo.py test   on a tap only, since it sends: the gateway, one name lookup, one address on the internet
  netinfo.py ids    on a tap only: IMEI, phone number, SIM number (never part of `show`)

Addresses and numbers go to stdout for the app and nowhere else: nothing here writes a file or a log, and an
error says which part failed, never what it read."""
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

SYS = os.environ.get("NETINFO_SYS", "/sys")
PROBE_NAME = "ping.omacom.io"      # the name libexec/dns asks for after a change
PROBE_ADDRESS = "1.1.1.1"
KNOWN = {"1.1.1.1": "Cloudflare", "1.0.0.1": "Cloudflare", "2606:4700:4700::1111": "Cloudflare",
         "2606:4700:4700::1001": "Cloudflare", "8.8.8.8": "Google", "8.8.4.4": "Google", "2001:4860:4860::8888": "Google",
         "2001:4860:4860::8844": "Google", "9.9.9.9": "Quad9", "149.112.112.112": "Quad9", "223.5.5.5": "AliDNS",
         "223.6.6.6": "AliDNS", "100.100.100.100": "Tailscale",
         "fd7a:115c:a1e0::53": "Tailscale"}
# a router's or a provider's own: not reachable from outside their network
PRIVATE = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7", "fe80::/10")]


def run(*argv, timeout=4):
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, env=dict(os.environ, LC_ALL="C"))
    except (OSError, subprocess.SubprocessError):
        return ""
    return r.stdout if r.returncode == 0 else ""


def fields(text):
    """`nmcli -t --escape no` lines as {KEY: [values]}; KEY without its [n]."""
    out = {}
    for line in text.splitlines():
        key, sep, value = line.partition(":")
        if sep and value and value != "--":
            out.setdefault(re.sub(r"\[\d+\]$", "", key), []).append(value)
    return out


def first(table, key, default=""):
    return (table.get(key) or [default])[0]


def device(name):
    return fields(run("nmcli", "-t", "--escape", "no", "-f", "GENERAL,IP4,IP6,DHCP4", "device", "show", name))


def links(text):
    """`resolvectl dns|domain|default-route|dnsovertls` as {scope: [words]}. A long list wraps onto indented lines."""
    out, scope = {}, None
    for line in text.splitlines():
        m = re.match(r"(Global|Link \d+ \(([^)]+)\)|Delegate (\S+)):(.*)$", line)
        if m:
            scope = m.group(2) or ("delegate:" + m.group(3) if m.group(3) else "global")
            out[scope] = m.group(4).split()
        elif scope and line.startswith(" "):
            out[scope] += line.split()
    return out


def row(label, value, bad=False):
    return {"label": label, "value": value, "bad": bad} if value else None


def section(title, rows):
    rows = [r for r in rows if r]
    return {"title": title, "rows": rows} if rows else None


# ---------------------------------------------------------------- DNS: what is really asked

def server(word):
    """(address, who) of one resolvectl server word: ADDRESS[:PORT][%IF][#NAME]."""
    address = word.split("#")[0].split("%")[0]
    if address.startswith("["):
        address = address[1:].split("]")[0]
    elif address.count(":") == 1:
        address = address.split(":")[0]
    who = KNOWN.get(address)
    if not who:
        try:
            ip = ipaddress.ip_address(address)
        except ValueError:
            ip = None
        who = "a private address" if ip and any(ip.version == net.version and ip in net for net in PRIVATE) else ""
    return address, who


def secrecy(mode, who):
    if "Tailscale" in who:
        return "through Tailscale"
    return {"yes": "encrypted", "opportunistic": "encrypted when the server allows it, else not"}.get(mode, "not encrypted")


def dns_section(chosen, dns, domains, routes, tls, names):
    """Which servers systemd-resolved asks: the global ones and every link that takes default lookups, all of them,
    unless some have the routing domain "~.", which then take everything. `names` says what each link is."""
    scopes = [s for s, words in dns.items() if words and not s.startswith("delegate:")
              and (s == "global" or routes.get(s, ["no"])[0] == "yes")]
    takes_all = [s for s in scopes if "~." in domains.get(s, [])]
    scopes = takes_all or scopes
    rows = [row("Your setting", chosen)]
    chosen_addresses = {server(w)[0] for w in dns.get("global", [])} if "global" in scopes else set()
    extra = []
    for s in sorted(scopes, key=lambda s: (s != "global", s)):
        found = [server(w) for w in dns[s]]
        if s != "global" and chosen_addresses and {a for a, _ in found} <= chosen_addresses:
            continue     # the setting's own servers, put on the link too: said once
        who = sorted({w for _, w in found if w})
        value = "%s%s\n%s" % ((", ".join(who) + ": ") if who else "", ", ".join(dict.fromkeys(a for a, _ in found)),
                              secrecy(first(tls, s, "no"), who))
        label = ("Asked: from your setting" if s == "global" else "Asked: " + names.get(s, s) + "'s own")
        rows.append(row(label, value))
        if s != "global" and chosen not in ("", "Automatic") and {a for a, _ in found} - chosen_addresses:
            extra.append(names.get(s, s))
    if extra:
        rows.append(row("Note", "Some names can also go to the servers of %s, not only to your choice." % " and ".join(extra), True))
    for s in dns:
        if s.startswith("delegate:") and domains.get(s):
            rows.append(row("Names under " + ", ".join(d.lstrip("~") for d in domains[s]),
                            "%s\n%s" % (", ".join(server(w)[0] for w in dns[s]), "asked through Tailscale"
                                        if any(server(w)[1] == "Tailscale" for w in dns[s]) else "their own server")))
    if len(rows) == 1 or not scopes:
        rows.append(row("In use", "No server: names can't be looked up now.", True))
    rows.append(row("Not covered", "A browser or app with its own encrypted DNS asks its own server."))
    return section("DNS", rows)


# ---------------------------------------------------------------- links

def addresses(d):
    v4 = ", ".join(d.get("IP4.ADDRESS", []))
    v6 = ", ".join(a for a in d.get("IP6.ADDRESS", []) if not a.lower().startswith("fe80"))
    return [row("IPv4", v4), row("IPv6", v6.replace(", ", "\n")),
            row("Gateway", "\n".join(g for g in (first(d, "IP4.GATEWAY"), first(d, "IP6.GATEWAY")) if g))]


def amount(n):
    for unit in ("B", "kB", "MB", "GB"):
        if n < 1000 or unit == "GB":
            return ("%d %s" if unit in ("B", "kB") else "%.1f %s") % (n, unit)
        n /= 1000.0


def used(iface):
    try:
        got = [int(open(os.path.join(SYS, "class/net", iface, "statistics", k)).read()) for k in ("rx_bytes", "tx_bytes")]
    except (OSError, ValueError):
        return None
    return row("Data since the phone started", "%s received, %s sent" % (amount(got[0]), amount(got[1])))


def today():
    """What each link carried since midnight, from the battery statistics where they are installed (per app, summed)."""
    t = time.localtime()
    try:
        rows = json.loads(run("omamobile-battery", "network", "-H", "%.2f" % (t.tm_hour + t.tm_min / 60 + 0.01), "--json"))["network"]
        return {link: tuple(1000 * sum(r.get("%s_%s_kB" % (link, way), 0) for r in rows) for way in ("in", "out"))
                for link in ("wifi", "mobile")}
    except (ValueError, KeyError, TypeError, AttributeError):
        return {}


def carried(got, link, iface):
    if link in got:
        return row("Data today", "%s received, %s sent" % tuple(amount(n) for n in got[link]))
    return used(iface) if iface else None


def channel(mhz):
    if 2412 <= mhz <= 2484:
        return "2.4 GHz", 14 if mhz == 2484 else (mhz - 2407) // 5
    if 5160 <= mhz <= 5885:
        return "5 GHz", (mhz - 5000) // 5
    if mhz >= 5955:
        return "6 GHz", (mhz - 5950) // 5
    return "", 0


def wifi_section(dev, d, link, scan, now, day):
    at = dict(re.findall(r"^\s*(SSID|freq|signal|tx bitrate|rx bitrate): (.*)$", link, re.M))
    ap = re.search(r"Connected to ([0-9a-fA-F:]{17})", link)
    if not ap:
        return section("Wi-Fi", [row("State", "Not connected"), row("MAC address", first(d, "GENERAL.HWADDR"))])
    signal = ""
    if m := re.match(r"(-?\d+)", at.get("signal", "")):
        dbm = int(m.group(1))
        signal = "%s (%d dBm)" % ("very good" if dbm >= -55 else "good" if dbm >= -67 else "weak" if dbm >= -75 else "very weak", dbm)
    band = ""
    if m := re.match(r"(\d+)", at.get("freq", "")):
        name, number = channel(int(m.group(1)))
        band = "%s, channel %d" % (name, number) if name else ""
    security = next((l.split(":")[1] for l in scan.splitlines() if l.startswith("*:") and l.count(":") >= 2), "")
    speed = ", ".join("%s %s" % (w, " ".join(at[k].split()[:2])) for w, k in (("down", "rx bitrate"), ("up", "tx bitrate")) if k in at)
    mac = first(d, "GENERAL.HWADDR")
    try:
        own = open(os.path.join(SYS, "class/net", dev, "phy80211/macaddress")).read().strip()
    except OSError:
        own = ""
    if mac and own:
        mac += "\n" + ("the chip's own" if mac.lower() == own.lower() else "set by the system for this network, not the chip's own")
    lease = ""
    for option in d.get("DHCP4.OPTION", []):
        if m := re.match(r"expiry = (\d+)", option):
            left = max(0, int(m.group(1)) - now)
            lease = "%d h %d min left" % (left // 3600, left % 3600 // 60)
    return section("Wi-Fi", [row("Network", at.get("SSID", "")), row("Signal", signal), row("Band", band), row("Speed", speed),
                             row("Security", security or "none"), row("Access point", ap.group(1).lower()),
                             row("MAC address this network sees", mac)] + addresses(d) + [row("Address lease", lease), carried(day, "wifi", dev)])


def modem():
    try:
        return json.loads(run("mmcli", "-J", "-m", "any"))["modem"]
    except (ValueError, KeyError, TypeError):
        return None


def known(value):
    return value if value and value != "--" else ""


def mobile_section(m, d, apn, day):
    if m is None:
        return None
    g, p = m.get("generic", {}), m.get("3gpp", {})
    tech = ", ".join(t.upper().replace("5GNR", "5G") for t in g.get("access-technologies", []) if known(t))
    quality = known(g.get("signal-quality", {}).get("value", ""))
    iface = first(d, "GENERAL.IP-IFACE")
    return section("Mobile data", [row("Provider", known(p.get("operator-name"))), row("Network", tech),
                                   row("Signal", quality and quality + " %"),
                                   row("Registration", known(p.get("registration-state"))),
                                   row("State", known(g.get("state"))), row("APN", apn)] + addresses(d)
                   + [carried(day, "mobile", iface)])


def show():
    with ThreadPoolExecutor(8) as pool:
        devices = pool.submit(run, "nmcli", "-t", "--escape", "no", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device")
        resolved = {k: pool.submit(run, "resolvectl", k) for k in ("dns", "domain", "default-route", "dnsovertls")}
        chosen = pool.submit(run, "omarchy-dns")
        route = pool.submit(run, "ip", "-j", "route", "get", PROBE_ADDRESS)
        internet = pool.submit(run, "nmcli", "-t", "networking", "connectivity")
        cellular = pool.submit(modem)
        stats = pool.submit(today)
        rows = [line.split(":", 3) for line in devices.result().splitlines() if line.count(":") >= 3]
        wifi = next((r for r in rows if r[1] == "wifi"), None)
        gsm = next((r for r in rows if r[1] == "gsm"), None)
        wd = pool.submit(device, wifi[0]) if wifi else None
        md = pool.submit(device, gsm[0]) if gsm else None
        link = pool.submit(run, "iw", "dev", wifi[0], "link") if wifi else None
        scan = pool.submit(run, "nmcli", "-t", "--escape", "no", "-f", "IN-USE,SECURITY,CHAN", "device", "wifi", "list",
                           "ifname", wifi[0], "--rescan", "no") if wifi else None
        apn = pool.submit(run, "nmcli", "-t", "--escape", "no", "-g", "gsm.apn", "connection", "show", gsm[3]) if gsm and gsm[3] else None
        wd = wd.result() if wd else {}
        md = md.result() if md else {}

    names = {}
    if wifi:
        names[wifi[0]] = "Wi-Fi"
    for name in ((first(md, "GENERAL.IP-IFACE"), gsm[0]) if gsm else ()):
        if name:
            names[name] = "mobile data"
    names["tailscale0"] = "Tailscale"
    try:
        out = json.loads(route.result())[0]["dev"]
    except (ValueError, KeyError, IndexError, TypeError):
        out = ""
    vpns = ([name for _, kind, state, name in rows if kind in ("vpn", "wireguard") and state.startswith("connected")]
            + (["Tailscale"] if any(r[0] == "tailscale0" and r[2].startswith("connected") for r in rows) else []))
    reach = {"full": "Yes", "portal": "A login page is waiting", "limited": "No: the network doesn't lead there",
             "none": "No"}.get(internet.result().strip(), "Not known")
    now_rows = [row("New connections go over", names.get(out, out) or "nothing: no network", not out),
                row("Internet", reach, reach != "Yes"),
                row("VPN", ", ".join(vpns) + (" (all traffic)" if out == "tailscale0" else "") if vpns else "Off")]
    dns = links(resolved["dns"].result())
    choice = chosen.result().strip()
    choice = {"DHCP": "Automatic (from the network)", "Custom": "Your own server"}.get(choice, choice)
    sections = [section("Now", now_rows),
                dns_section("Automatic" if choice.startswith("Automatic") else choice, dns, links(resolved["domain"].result()),
                            links(resolved["default-route"].result()), links(resolved["dnsovertls"].result()), names),
                wifi_section(wifi[0], wd, link.result(), scan.result(), int(time.time()), stats.result()) if wifi else None,
                mobile_section(cellular.result(), md, apn.result().strip() if apn else "", stats.result()) if gsm or cellular.result() else None]
    return {"sections": [s for s in sections if s]}


# ---------------------------------------------------------------- on a tap

def timed(*argv):
    start = time.monotonic()
    ok = subprocess.run(argv, capture_output=True, timeout=8).returncode == 0
    return "OK, %d ms" % ((time.monotonic() - start) * 1000) if ok else ""


def attempt(*argv):
    try:
        return timed(*argv)
    except (OSError, subprocess.SubprocessError):
        return ""


def test():
    try:
        gateway = json.loads(run("ip", "-j", "route", "get", PROBE_ADDRESS))[0].get("gateway", "")
    except (ValueError, IndexError, TypeError, AttributeError):
        gateway = ""
    with ThreadPoolExecutor(3) as pool:
        near = pool.submit(attempt, "ping", "-n", "-c", "1", "-W", "3", gateway) if gateway else None
        name = pool.submit(attempt, "resolvectl", "query", "--cache=no", "--legend=no", PROBE_NAME)
        far = pool.submit(attempt, "ping", "-n", "-c", "1", "-W", "3", PROBE_ADDRESS)
        results = [("Gateway", near.result() if near else None), ("Looking up a name", name.result()),
                   ("Reaching the internet", far.result())]
    return {"sections": [section("Test", [row(k, v if v else "No answer" if v is not None else "None on this link", v == "")
                                          for k, v in results])]}


def ids():
    m = modem()
    if m is None:
        return {"sections": [section("This phone", [row("Modem", "Not answering", True)])]}
    g = m.get("generic", {})
    sim = {}
    if known(g.get("sim")):
        try:
            sim = json.loads(run("mmcli", "-J", "-i", g["sim"]))["sim"].get("properties", {})
        except (ValueError, KeyError, TypeError):
            pass
    numbers = ", ".join(n for n in g.get("own-numbers", []) if known(n))
    return {"sections": [section("This phone", [row("IMEI", known(g.get("equipment-identifier"))),
                                               row("Phone number", numbers or "Not stored on the SIM"),
                                               row("SIM number", known(sim.get("iccid")))])]}


def main(argv):
    verbs = {"show": show, "test": test, "ids": ids}
    if len(argv) != 1 or argv[0] not in verbs:
        print(json.dumps({"error": "usage: netinfo.py show|test|ids"}))
        return 2
    try:
        print(json.dumps(verbs[argv[0]]()))
    except Exception as e:   # the message could hold what was read: name the kind only
        print(json.dumps({"error": "The network couldn't be read (%s)" % type(e).__name__}))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
