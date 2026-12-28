#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""bin/omamobile-wifi-login open and restore, with made-up nmcli, tailscale and browser.
The notice and the real NetworkManager: mobile-os tools/login-page-sim.sh."""
import http.server, json, os, socket, struct, subprocess, sys, tempfile, threading

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "omamobile-wifi-login")
STUB = r"""#!/usr/bin/env python3
import os, sys, time
d = os.environ["T"]; name = os.path.basename(sys.argv[0]); a = " ".join(sys.argv[1:])
has = lambda f: os.path.exists(os.path.join(d, f))
def put(f, on):
    p = os.path.join(d, f)
    open(p, "w").close() if on else has(f) and os.remove(p)
open(d + "/calls", "a").write(name + " " + a + "\n")
if name == "nmcli":
    if "--active" in a:
        if has("wifi"): print("w-1:802-11-wireless")
        if has("data"): print("d-1:gsm")
        print("v-1:tun")
    elif "connectivity check" in a:
        n = int(open(d + "/checks").read()) if has("checks") else 0
        open(d + "/checks", "w").write(str(n + 1))
        if has("leaves") and n >= 1: put("wifi", False)
        print("full" if has("data") or (has("works") and n >= 1) else "portal")
    elif "DHCP4.OPTION" in a: print("DHCP4.OPTION[1]:domain_name_servers = 127.0.0.1\nDHCP4.OPTION[2]:routers = 192.168.50.1")
    elif "DEVICE,TYPE,STATE device" in a: print("wlan0:wifi:connected")
    elif "device show" in a: print("GENERAL.TYPE:wifi\nGENERAL.IP4-CONNECTIVITY:%s\nGENERAL.IP6-CONNECTIVITY:1 (none)\n\nGENERAL.TYPE:gsm\nGENERAL.IP4-CONNECTIVITY:4 (full)" % ("4 (full)" if has("fine") else "2 (portal)"))
    elif "connection down" in a: put("data", False)
    elif "connection up" in a: put("data", True)
    elif "connection show uuid" in a: sys.exit(10 if has("gone") else 0)
elif name == "tailscale":
    if a == "debug prefs": print('{"CorpDNS": %s, "WantRunning": true}' % ("true" if has("names") else "false"))
    elif has("noright"): sys.exit(1)
    else: put("names", a.endswith("true"))
elif name == "sudo": sys.exit(1)
elif name == "resolvectl": print("Link 3 (wlan0): ~login.hotel.test")
elif name == "root.sh":
    if has("noroot"): sys.exit(2)
    put("loginnames", sys.argv[2].startswith("on:"))
elif name == "omarchy-dns": print("Google" if has("server") else "DHCP")
elif name == "omarchy-launch-browser":
    open(d + "/page", "w").write("data %s names %s saved %s" % (has("data"), has("names"), has("state/omamobile/wifi-login.json")))
"""
bad = 0


def check(what, got, want):
    global bad
    bad += got != want
    print("%s - %s%s" % ("ok" if got == want else "not ok", what, "" if got == want else ": got %r, want %r" % (got, want)))


# A hotel: its own name server and a web server that sends every page on to its login page, which names one more.
asked = []


def hotel():
    d = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    d.bind(("127.0.0.1", 0))

    def names():
        while True:
            q, who = d.recvfrom(2048)
            i, n = 12, []
            while q[i]:
                n.append(q[i + 1:i + 1 + q[i]].decode())
                i += q[i] + 1
            asked.append(".".join(n))
            d.sendto(q[:2] + struct.pack(">5H", 0x8180, 1, 1, 0, 0) + q[12:i + 5] + struct.pack(">HHHLH4s", 0xc00c, 1, 1, 1, 4, socket.inet_aton("127.0.0.1")), who)

    class Page(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.headers["Host"].startswith("check.test"):
                self.send_response(302)
                self.send_header("Location", "http://login.hotel.test:%d/welcome" % self.server.server_port)
                self.end_headers()
                return
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'<form action="https://pay.hotel-wifi.example/go">')

        def log_message(self, *a):
            pass

    w = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=names, daemon=True).start()
    threading.Thread(target=w.serve_forever, daemon=True).start()
    return d.getsockname()[1], w.server_port


DNS, WEB = hotel()


def case(files, arg="open", state=None, wait="4"):
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(d + "/bin")
        for n in ("nmcli", "tailscale", "sudo", "omarchy-dns", "omarchy-launch-browser", "notify-send", "resolvectl", "root.sh"):
            with open(d + "/bin/" + n, "w") as f:
                f.write(STUB)
            os.chmod(d + "/bin/" + n, 0o755)
        open(d + "/calls", "w").close()
        for n in files:
            open(d + "/" + n, "w").close()
        if state is not None:
            os.makedirs(d + "/state/omamobile")
            with open(d + "/state/omamobile/wifi-login.json", "w") as f:
                f.write(state if isinstance(state, str) else json.dumps(state))
        r = subprocess.run([sys.executable, "-B", TOOL, arg], env=dict(os.environ, T=d, PATH=d + "/bin:" + os.environ["PATH"],
                           XDG_STATE_HOME=d + "/state", XDG_RUNTIME_DIR=d, OMAMOBILE_WIFI_LOGIN_WAIT=wait,
                           OMAMOBILE_ROOT_SH=d + "/bin/root.sh", OMAMOBILE_WIFI_LOGIN_URL="http://check.test:%d/nm-check.txt" % WEB,
                           OMAMOBILE_WIFI_LOGIN_DNS_PORT=str(DNS)), timeout=60)
        has = lambda f: os.path.exists(d + "/" + f)
        for _ in range(30):
            if arg != "open" or "wifi" not in files or has("page"):
                break
            import time; time.sleep(.1)
        text = open(d + "/calls").read()
        return dict(rc=r.returncode, data=has("data"), names=has("names"), loginnames=has("loginnames"), left=has("state/omamobile/wifi-login.json"),
                    page=open(d + "/page").read() if has("page") else None,
                    said=[x for x in text.splitlines() if x.startswith("notify-send")], calls=text)


hidden = "data False names False saved True"
r = case(["wifi", "data", "names", "works"])
check("the page opens with mobile data and Tailscale's names off, and what to put back is saved first", r["page"], hidden)
check("after the login both are back, nothing is left", (r["rc"], r["data"], r["names"], r["left"]), (0, True, True, False))
r = case(["wifi", "works"])
check("what was off before stays off", (r["rc"], r["data"], r["names"], "connection up" in r["calls"]), (0, False, False, False))
r = case(["wifi", "data", "names"])
check("no login: both are back after the wait", (r["rc"], r["data"], r["names"], r["left"]), (1, True, True, False))
r = case(["wifi", "data", "names", "leaves"], wait="60")
check("Wi-Fi left: both are back at once", (r["rc"], r["data"], r["names"], r["left"]), (1, True, True, False))
r = case(["wifi", "data", "names", "works", "noright"])
check("no right to change Tailscale: the page still opens, and it says so", (r["rc"], r["page"], any("turn Tailscale off" in x for x in r["said"])),
      (0, "data False names True saved True", True))
check("DNS automatic: nothing said about a server", any("DNS server" in x for x in r["said"]), False)
r = case(["wifi", "data", "server", "works"])
check("a DNS server chosen: the page opens, it says what to do if not, names stay as they were", (r["rc"], r["page"], "DNS server" in r["calls"], r["names"], r["data"]),
      (0, "data False names False saved True", True, False, True))
check("... and the login page's names, alone, were asked of the Wi-Fi's own server, then taken back",
      ([x.split(None, 2)[2] for x in r["calls"].splitlines() if x.startswith("root.sh")], r["loginnames"], r["left"]),
      (["on:wlan0:check.test+login.hotel.test+pay.hotel-wifi.example", "off:wlan0"], False, False))
check("it says so in two short lines, and a tap on it opens Network details",
      ("Only the login page asks this Wi-Fi.\nThe rest still uses your DNS server." in r["calls"], '"--page", "network"' in r["calls"]), (True, True))
r = case(["wifi", "data", "server", "noroot", "works"])
check("if that can't be set: it says what to do, and nothing is left", (any("Automatic" in x for x in r["said"]), r["left"], r["page"] is not None), (True, False, True))
r = case([], "restore", {"dns": "wlan0"})
check("the phone went down during a login: the login names are taken back at the next start", ("root.sh dns_login off:wlan0" in r["calls"], r["left"]), (True, False))
r = case(["wifi", "data", "names", "fine"])
check("an old notice tapped although Wi-Fi works: nothing is touched", (r["rc"], r["page"], "connection down" in r["calls"], "tailscale set" in r["calls"], r["left"]), (0, None, False, False, False))
r = case(["data", "names"])
check("no Wi-Fi: nothing is touched", (r["rc"], r["data"], r["names"], r["page"]), (1, True, True, None))
r = case([], "restore", {"data": "d-1", "tailscale": True})
check("the phone went down during a login: both come back at the next start", (r["rc"], r["data"], r["names"], r["left"]), (0, True, True, False))
r = case(["noright"], "restore", {"data": "d-1", "tailscale": True})
check("what can't be put back is kept for the next start", (r["rc"], r["data"], r["left"]), (1, True, True))
r = case([], "restore", "{broken")
check("a broken file is dropped", (r["rc"], r["left"]), (0, False))
r = case(["names"], "data-off", {"data": "d-1", "tailscale": True})
check("the owner turns mobile data off: it isn't brought back later, the rest is", (r["data"], r["left"]), (False, True))
r = case(["names", "data"], "data-off")
check("... and with no login under way that does nothing", (r["rc"], r["left"]), (0, False))
sys.exit(bad > 0)
