#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""omamobile-report: planted private things don't come through, versions, dates and times stay, and `collect` only reads.

Every name, number and address here is made up (documentation ranges, numbers reserved for drama). The phone is
faked: nmcli, bluetoothctl, tailscale, systemctl and journalctl are scripts in a temporary folder."""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-report")
failures = []


def check(ok, what):
    print(("ok - " if ok else "not ok - ") + what)
    if not ok:
        failures.append(what)


# one of each kind, in three spellings where there are several: (line, what must be gone)
PLANTED = {
    "phone number": [
        ("call +44 20 7946 0958 ended", "7946"), ("call 020-7946-0958 ended", "7946"), ("Vera Quillfeather (020) 7946 0958", "7946"),
        ("tel:+442079460958 and 0044 (0)20 7946 0958", "7946"), ("+44.20.7946.0958, +44/20/7946/0958", "7946"),
        ("from=+44\u201320\u20137946\u20130958", "7946"), ("+1 (555) 010-0199", "0199"), ("number 07700900123 ringing", "900123")],
    "IMEI and SIM numbers": [
        ("IMEI 35333333333333", "333333"), ("imei: 35-333333-333333-3", "333333"), ("IMEISV 35 333333 333333 3 01", "333333"),
        ("IMSI=001010123456789", "0123456"), ("+CIMI: 001010123456789", "0123456"), ("imsi001010123456789x", "0123456"),
        ("ICCID 8900000000000000000F", "8900000"), ("iccid: 89 00 00 00 00 00 00 00 00 0", "89 00"), ("SIM 8900-0000-0000-0000-000", "8900-0000")],
    "mail address": [
        ("from vera.q@example.org", "example"), ("<VERA+spam@Mail.Example.ORG>", "VERA"), ("user%40example.org", "example"),
        ("vera at example dot org", "example"), ("sip:vera@pbx.example.net;transport=tls", "pbx"), ("j\u00fcrgen@b\u00fccher.example", "cher")],
    "IP address": [
        ("lease 192.168.1.7", "192.168"), ("gw 10.0.0.1/24", "10.0.0"), ("peer [203.0.113.9]:41641", "203.0"),
        ("self 127.0.0.1", "127.0"), ("usb 172.16.42.1", "172.16"), ("inet6 ::1", "::1"), ("fe80::a8bb:ccff:fedd:eeff%wlan0", "a8bb"),
        ("2001:0db8:0000:0000:0000:ff00:0042:8329", "8329"), ("2001:db8::ff00:42:8329", "8329"), ("FE80:0:0:0:1:2:3:4", "FE80"),
        ("::ffff:192.0.2.128", "192.0"), ("serving on http://[fd00:db8::6258]:41234", "6258"), ("ip-10-1-2-3 up", "10-1-2")],
    "hardware address": [
        ("bss 02:84:6a:11:22:33", "84:6a"), ("BSSID 02-84-6A-11-22-33", "84-6A"), ("by 0284.6a11.2233", "6a11"),
        ("/org/bluez/hci0/dev_AC_12_34_56_78_9A", "34_56"), ("to 0:1c:b3:9:85:15", "b3:9")],
    "Wi-Fi name": [
        ("connection 'Blue Teapot' activated", "Teapot"), ("SSID=BLUE_TEAPOT freq=2412", "TEAPOT"), ("joined blue-teapot.", "teapot"),
        ("ssid=\"Zo\\xc3\\xab's Caf\\xc3\\xa9\"", "Caf"), ("network Zoes Cafe found", "Cafe"), ("Zo\u00eb\u2019s CAF\u00c9 is open", "CAF"),
        ("Neighbour Net is in the air", "Neighbour")],
    "Wi-Fi name the phone doesn't know": [
        ("Activation: starting connection Otter Den (auto)", "Otter"), ("connection 'Gannet Nest' has security\ndevice activated for Gannet Nest.", "Gannet"),
        ("Config: added 'ssid' value 'Gannet Nest'", "Gannet"), ("ssid: Gannet Nest, freq 2412", "Gannet"),
        ("no secrets for O'Brien-WiFi", "Brien")],
    "Bluetooth name": [
        ("Vera's Buds connected", "Buds"), ("VERAS_BUDS: a2dp", "BUDS"), ("Veras-Buds gone", "Buds"),
        ("Device 'Kestrel Pods' paired", "Kestrel"), ("node.description = \"Kestrel Pods\"", "Kestrel")],
    "user's name": [
        ("session of vquill opened", "vquill"), ("Hello Vera Quillfeather", "Quillfeather"), ("QUILLFEATHER, V.", "QUILLFEATHER"),
        ("uid=1000(vquill)", "vquill")],
    "phone's name": [
        ("host quill-phone up", "quill"), ("Host name is Quill_Phone.local", "Quill_Phone"), ("The Quill Phone says hi", "Quill Phone"),
        ("peer quill-laptop seen", "quill-laptop")],
    "contact's name": [("message to \u00c5sa Lindqvist", "Lindqvist"), ("asa lindqvist queued", "asa"), ("LINDQVIST calling", "LINDQVIST")],
    "position": [
        ("fix 51.507222,-0.127500", "127500"), ("lat=51.5 lon=-0.1", "51.5"), ("Latitude: 51.507222 Longitude: -0.127500", "507222"),
        ("48\u00b051'29.6\"N 2\u00b017'40.2\"E", "29.6"), ("geo:48.8584,2.2945", "8584"), ("at 51.5072\u00b0 N, 0.1276\u00b0 W", "1276"),
        ("fix 51,5072 N 0,1276 W", "5072"), ("position -33.8688 151.2093", "8688"), ("plus code 9C3XGV4R+5Q", "9C3X"),
        ("$GPGGA,044921,5130.4332,N,00007.6500,W,1,08", "5130"), ("cell ID: '00C3D4E5'", "C3D4"), ("lac=0x1A2B", "1A2B"),
        ("+CPSI: LTE,Online,001-01,0x1A2B,12345678", "1A2B"), ("timezone changed to Europe/London", "London"),
        ("city: Springfield", "Springfield"), ("10 Gannet Street, SW1A 1AA", "Gannet")],
    "key or token": [
        ("token ghp_" + "a1B2c3D4e5F6g7H8i9J0k1L2", "a1B2"), ("Authorization: Bearer mF_9.B5f-4.1JqM", "1JqM"),
        ("{\"access_token\": \"ya29.a0AfH6SMBx\"}", "a0AfH6"), ("jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl", "c2lnbm"),
        ("blob q7Zr1kP0sVb3mXa9Ld2uTgHfYw8CnJeQ5oIi6tRxAzE=", "q7Zr"), ("wg peer hIQ/ab+Cd9EfGh+1jKlMnOpQrStUvWxYzabcdefgh4=", "jKlMn"),
        ("password=Sommer2026!", "Sommer"), ("--password hunter2", "hunter2"), ("wifi-sec.psk correcthorsebattery", "correcthorse"),
        ("PIN is 4417", "4417"), ("x-api-key: 1234abcd", "1234abcd"), ("AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG/bPxRfi", "bPxRf"),
        ("curl -u otter:hunter2", "hunter2"), ("Set-Cookie: sid=abc123", "abc123"), ("boot 0f1e2d3c4b5a69788796a5b4c3d2e1f0", "0f1e2d"),
        ("uuid 0f1e2d3c-1111-2222-3333-444455556666", "4444"), ("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIabc vera", "C3Nz"),
        ("ED25519 SHA256:Wl3pXb0m2kq9d8s7f6g5h4j3k2l1ZxCvBnMqWeRtYuI", "Wl3p"),
        ("-----BEGIN %s-----\nb3BlbnNzaC1rZXktdjE\n-----END %s-----" % (("PRIVATE KEY",) * 2), "b3Bl"),
        ("PMK - hexdump(len=32): 9f 3a 11 c2 77 8b 0d 4e", "9f 3a"), ("AuthURL is https://login.example.com/a/1a2b3c4d", "1a2b3c"),
        ("nodekey:5f6e7d8c9b0a", "5f6e7d"), ("disco: node [AbC1x] now", "AbC1x"), ("kernel: androidboot.serialno=FAKE9b7c6d", "9b7c"),
        ("ID: ABCDEF1-GHIJK2L-MNOPQR3-STUVWX4-YZ23456", "MNOPQR3")],
    "file name below home": [
        ("/home/vquill/Pictures/Holiday in Rome.jpg is missing", "Rome"), ("open('/home/otter/Tax Return 2025.ods')", "Tax"),
        ("\"/home/otter/My Notes/Dr Otter's letter.txt\"", "letter"), ("~/Music/Otter Band - Song.flac", "Band"),
        ("$HOME/taxes/2025.xlsx", "taxes"), ("/var/home/otter/x/plan", "plan"), ("/run/media/otter/STICK/a.mp4", "STICK"),
        ("saved Documents/divorce papers", "divorce"), ("cat: My Divorce.pdf: No such file", "Divorce"),
        ("home-otter-Holiday\\x20Photos.mount: Failed.", "Holiday"), ("file:///home/otter/secret%20plan", "plan"),
        ("/etc/NetworkManager/system-connections/Gannet Nest.nmconnection", "Gannet")],
    "address of a server": [
        ("https://cloud.example.com/dav?t=1", "example.com"), ("could not reach cloud.example.family port 443", "example.family"),
        ("resolve nas.local failed", "nas.local"), ("peer otter.tail1a2b.ts.net", "tail1a2b"), ("git push git@example.com:otter/notes.git", "notes")],
}

# real-looking lines with nothing private: the versions, dates and times in them must still be there, the rest too
PLAIN = [
    "2026-12-31T04:49:21+0530 systemd[1]: Started omamobile-shell 0.2.189-1.43.",
    "2026-12-31T04:49:21.123456+05:30 kernel: Linux version 7.3.11-sm8150-omamobile-r13",
    "Dec 31 04:49:21 systemd[1]: omamobile-settings-tick.service: Failed with result 'exit-code'.",
    "[ 1234.567890] ath10k_snoc 18800000.wifi: firmware crashed!",
    "[    0.000000] Booting Linux on physical CPU 0x0000000000 [0x51df805e]",
    "[2026-12-30T17:30:05+0530] [ALPM] upgraded omamobile-settings (0.2.0-80 -> 0.2.0-81)",
    "[2026-12-30T17:30:05+0530] [ALPM] upgraded linux-omamobile-sm8150 (7.3.11.r12-4 -> 7.3.11.r13-4)",
    "NetworkManager[612]: <info>  [1767160000.1234] device (wlan0): state change: config -> need-auth",
    "NetworkManager[612]: <info>  [1767160000.1234] NetworkManager (version 1.52.0-1) is starting",
    "ModemManager[700]: <msg> [modem0] state changed (registered -> connecting)",
    "bluetoothd[500]: Bluetooth daemon 5.83",
    "tailscaled[800]: logtail started, version 1.90.6-t1a2b3c4d",
    "python[900]: Python 3.13.7 on 31/12/2026 at 04:49:21",
    "pipewire[950]: spa.alsa: front:0: snd_pcm_avail after recover: Broken pipe",
    "systemd[1]: getty@tty1.service: Scheduled restart job, restart counter is at 5.",
    "systemd[1]: user@1000.service: Main process exited, code=exited, status=1/FAILURE",
    "Traceback (most recent call last):\n  File \"/usr/lib/omamobile-settings/backends/netinfo.py\", line 312, in show",
    "upowerd[1100]: battery at 80 %, 4.21 V, 31.5 C since 2026-12-31 04:49",
    "systemd[1]: Failed to start omamobile-autobrightness.service - Automatic brightness.",
    "kernel: qcom-q6v5-mss 4080000.remoteproc: MBA booted without debug policy, loading mpss",
    "Updated   2026-12-30 17:30 +0530",
    "Settings  0.2.0-81",
    "Kernel    7.3.11-sm8150-omamobile-r13",
    "Omarchy   4.5.3-1",
]

FAKES = {
    "nmcli": """case "$*" in
  *"UUID,TYPE,NAME"*) printf '%s\\n' 'u1:802-11-wireless:Home wifi profile' 'u2:vpn:Quill VPN' 'u3:loopback:lo' ;;
  *"802-11-wireless.ssid"*u1*) echo 'Blue Teapot' ;;
  *"wifi list"*) printf '%s\\n' "Zo\u00eb's Caf\u00e9" 'Neighbour Net' '' ;;
esac""",
    "bluetoothctl": "echo \"Device 02:11:22:33:44:55 Vera\u2019s Buds\"",
    "tailscale": "echo '{\"Self\":{\"HostName\":\"quill-phone\"},\"Peer\":{\"k\":{\"HostName\":\"quill-laptop\",\"DNSName\":\"quill-laptop.example.ts.net.\"}}}'",
    "systemctl": """case "$1" in
  --system) echo 'wpa_supplicant.service loaded failed failed WPA supplicant'; for i in $(seq 1 ${UNITS:-1}); do echo "x$i.service loaded failed failed x"; done ;;
  --user) echo 'omamobile-phone.service loaded failed failed Phone' ;;
esac""",
    "journalctl": """for i in $(seq 1 60); do echo "2026-12-31T04:49:21+0530 wpa_supplicant[9]: wlan0: SSID='Blue Teapot' call +44 20 7946 0958 from vquill"; done""",
    "version": """echo '{"model":"OnePlus 7T","device":"1.4-1","shell":"0.2.189-1.43","settings":"0.2.0-81","omarchy":"4.5.3-1",
"kernel":"7.3.11-sm8150-omamobile-r13","channel":"stable","last_update":"2026-12-30T17:30:05+0530"}'""",
}


def fixture(root):
    fake, home = os.path.join(root, "bin"), os.path.join(root, "home")
    for d in (fake, os.path.join(home, ".local/share/contacts/book"), os.path.join(root, "etc"), os.path.join(root, "tmp")):
        os.makedirs(d)
    for name, body in FAKES.items():
        with open(os.path.join(fake, name), "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\n" + body + "\n")
        os.chmod(os.path.join(fake, name), 0o755)
    with open(os.path.join(root, "etc/hostname"), "w") as f:
        f.write("quill-phone\n")
    with open(os.path.join(home, ".local/share/contacts/book/a.vcf"), "w", encoding="utf-8") as f:
        f.write("BEGIN:VCARD\nFN:\u00c5sa Lindqvist\nEND:VCARD\n")
    return dict(os.environ, PATH=fake + ":" + os.environ["PATH"], HOME=home, TMPDIR=os.path.join(root, "tmp"), OMR_ROOT=root,
                OMR_PASSWD="vquill:Vera Quillfeather", OMR_VERSION=os.path.join(fake, "version"))


def tree(root):
    return sorted((os.path.join(a, f), os.stat(os.path.join(a, f)).st_mtime_ns) for a, ds, fs in os.walk(root) for f in ds + fs)


def tool(env, *args, stdin=""):
    return subprocess.run([sys.executable, "-B", TOOL, *args], input=stdin, capture_output=True, text=True, env=env, timeout=60)


with tempfile.TemporaryDirectory() as root:
    env = fixture(root)
    # the names are learned as on a phone; the lines are then cleaned in this process, one by one
    os.environ.update(env)
    loader = importlib.machinery.SourceFileLoader("report", TOOL)
    report = importlib.util.module_from_spec(importlib.util.spec_from_loader("report", loader))
    loader.exec_module(report)
    names, missed = report.known_names()
    check(not missed and {"Blue Teapot", "Quill VPN", "quill-laptop"} <= names, "the names this phone knows are read")

    for kind, cases in PLANTED.items():
        left = [(line, out) for line, gone in cases for out in [report.clean(line, names, [])]
                if gone.casefold() in out.casefold() or "[removed]" not in out]
        check(not left, "%s: %d spellings removed" % (kind, len(cases)) if not left else "%s came through: %r" % (kind, left))

    changed = [(line, out) for line in PLAIN for out in [report.clean(line, names, [])] if out != line]
    check(not changed, "%d plain log lines stay as they are" % len(PLAIN) if not changed else "plain lines changed: %r" % changed)

    r = tool(env, "clean", stdin="from vquill on quill-phone\n2026-12-31 04:49 v1.2.3\n")
    check(r.returncode == 0 and r.stdout == "from [removed] on [removed]\n2026-12-31 04:49 v1.2.3\n", "clean reads stdin and prints")
    check(report.clean("OnePlus 7T on oneplus-7t", {"oneplus-7t"}, ["OnePlus 7T"]) == "OnePlus 7T on [removed]",
          "the model stays where the host name is like it")

    start = time.monotonic()
    report.clean(("a" * 20000 + " " + "1 " * 5000 + "a." * 5000 + " /x" * 3000 + "\n") * 2, names, [])
    check(time.monotonic() - start < 20, "very long lines are cleaned in reasonable time")

    before = tree(root)
    r = tool(env, "collect")
    out = r.stdout
    check(r.returncode == 0 and tree(root) == before, "collect ends well and writes nothing")
    check(all(w in out for w in ("OnePlus 7T", "0.2.189-1.43", "7.3.11-sm8150-omamobile-r13", "2026-12-30T17:30:05+0530",
                                 "Failed services: 3", "wpa_supplicant.service", "omamobile-phone.service", "[removed]")),
          "collect says version, model, last update, failed services and their logs")
    check(not any(w in out for w in ("Teapot", "7946", "vquill")), "collect goes through clean")
    r = tool(dict(env, UNITS="80"), "collect")
    check(0 < len(r.stdout.splitlines()) <= 200, "collect prints at most 200 lines with 82 failed services")

    with open(os.path.join(root, "bin/bluetoothctl"), "w") as f:
        f.write("#!/bin/sh\nexit 1\n")
    check("Bluetooth names couldn't be read" in tool(env, "collect").stdout, "names that can't be read are said")
    check(tool(env).returncode == 2 and tool(env, "send").returncode == 2, "there is no other command")

if failures:
    sys.exit("not ok - omamobile-report: %d failed" % len(failures))
print("ok - omamobile-report")
