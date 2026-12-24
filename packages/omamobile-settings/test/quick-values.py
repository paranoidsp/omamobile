#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""What the first page shows is read without a command for each value (settings-return-rereads), against made-up
busctl, nmcli, gsettings, Hyprland sockets and files. Odd answers go to the setting's own command."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import socket
import sys
import tempfile
import threading
import tomllib

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
d = tempfile.mkdtemp(prefix="quick-values.")
for x in ("bin", "root/usr/bin", "root/sys/class/backlight/panel", "run/hypr/sig", "home/.local/state/omarchy/current",
          "home/.local/state/omarchy/notifications", "home/.local/state/omamobile", "home/.config/omamobile", "home/.config/omarchy", "home/.config/mobile-os"):
    os.makedirs(os.path.join(d, x))
for k in ("XDG_STATE_HOME", "XDG_CONFIG_HOME", "OMAMOBILE_SETTINGS_NO_QUICK"):
    os.environ.pop(k, None)
os.environ.update(HOME=d + "/home", PATH=d + "/bin:" + os.environ["PATH"], OMAMOBILE_QUICK_ROOT=d + "/root", XDG_RUNTIME_DIR=d + "/run", HYPRLAND_INSTANCE_SIGNATURE="sig")
loader = importlib.machinery.SourceFileLoader("oset", os.path.join(HERE, "..", "bin", "omamobile-set"))
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("oset", loader))
loader.exec_module(m)
n, bad = 0, 0


def ok(good, what, more=""):
    global n, bad
    n += 1
    bad += not good
    print(f"{'ok' if good else 'not ok'} {n} - {what}" + ("" if good else f"  ({more})"))


def put(path, text, mode=0o644):
    with open(os.path.join(d, path), "w") as f:
        f.write(text)
    os.chmod(os.path.join(d, path), mode)


def answer(name, data):
    put("ans-" + name, json.dumps(data) if not isinstance(data, str) else data)


put("bin/busctl", f'''#!/bin/sh
case "$*" in
*WirelessEnabled*) f=nm ;; *org.bluez*) f=bluez ;; *ModemManager1*) f=mm ;; *HasAmbientLight*) f=light ;; *) exit 1 ;;
esac
[ -s {d}/ans-$f ] && cat {d}/ans-$f
''', 0o755)
put("bin/nmcli", f"#!/bin/sh\ncat {d}/ans-nmcli\n", 0o755)
put("bin/gsettings", f'#!/bin/sh\ncase "$*" in *feedbackd*) cat {d}/ans-feedback ;; *) cat {d}/ans-sources ;; esac\n', 0o755)
for x in ("nmcli", "mmcli", "omamobile-saver"):
    put("root/usr/bin/" + x, "", 0o755)


def modem(power=3, state=8, why=0, more=0):
    one = {"org.freedesktop.ModemManager1.Modem": {"PowerState": {"type": "u", "data": power}, "State": {"type": "i", "data": state}, "StateFailedReason": {"type": "u", "data": why}}}
    answer("mm", {"type": "a{oa{sa{sv}}}", "data": [{f"/m/{i}": one for i in range(1 + more)}]})


def bluez(on):
    answer("bluez", {"data": [{"/": {}, "/org/bluez/hci0": {"org.bluez.Adapter1": {"Powered": {"type": "b", "data": on}}}}]})


def serve(name, reply):
    s = socket.socket(socket.AF_UNIX)
    s.bind(f"{d}/run/hypr/sig/{name}")
    s.listen(8)

    def loop():
        while True:
            c, _ = s.accept()
            with c:
                try:
                    c.recv(100)
                    c.sendall(reply[0].encode())
                except OSError:   # only looked whether anyone listens
                    pass
    threading.Thread(target=loop, daemon=True).start()


sun, mons = ["6500"], [json.dumps([{"focused": False, "scale": 1.0}, {"focused": True, "scale": 2.4000000953674316}])]
serve(".hyprsunset.sock", sun)
serve(".socket.sock", mons)
answer("nm", {"type": "b", "data": True})
answer("light", {"type": "b", "data": True})
answer("nmcli", "802-11-wireless:activated:Home: 5G\ngsm:activated:mobile\n")
answer("feedback", "org.sigxcpu.feedbackd max-haptic-strength 1.0\norg.sigxcpu.feedbackd profile 'quiet'\norg.sigxcpu.feedbackd theme 'omamobile-settings'\n")
answer("sources", "[('xkb', 'de+neo'), ('xkb', 'us')]\n")
modem()
bluez(True)
put("root/sys/class/backlight/panel/brightness", "409\n")
put("root/sys/class/backlight/panel/max_brightness", "1023\n")
put("home/.local/state/omarchy/current/theme.name", "tokyo-night\n")
put("home/.local/state/omarchy/notifications/quiet.json", '{"dnd":true}\n')
put("home/.local/state/omamobile/saver.json", '{"on": true, "by": "hand"}')
put("home/.local/state/omamobile/haptics.json", '{"keypress": 40, "notification": 70, "keys": false}')
put("home/.config/omamobile/autobrightness.conf", "bias=3\non=1\n")
put("home/.config/omamobile/bubble.json", '{"enabled": false}')
put("home/.config/omarchy/shell.json", '{"bar": {"statusIcons": {"speed": false}}}')
put("home/.config/mobile-os/dock.json", '{"scale": 1}')


class Counting(m.Prober):
    """The commands that ran; one that belongs to a setting is not started, only noted."""
    def __init__(self):
        super().__init__(d)
        self.started = []

    def _run(self, argv):
        self.started.append(argv[0])
        return super()._run(argv) if argv[0] in ("busctl", "nmcli", "gsettings") else (0, "BACKEND", "")


def read(argv, path=None, pr=None):
    return m.ask(pr or Counting(), argv, path)[1].strip()


B = "/usr/lib/omamobile-settings/backends/"
WANT = {
    (B + "omarchy.sh", "get", "wifi"): "on", (B + "omarchy.sh", "get", "bluetooth"): "on", (B + "omarchy.sh", "get", "dnd"): "on",
    (B + "omarchy.sh", "get", "theme"): "tokyo-night", (B + "omarchy.sh", "get", "nightlight"): "off", (B + "system.sh", "get", "airplane"): "off",
    (B + "system.sh", "get", "mobile_data"): "on", (B + "system.sh", "get", "hotspot"): "off", (B + "haptics.py", "get", "profile"): "vibrate",
    (B + "haptics.py", "get", "keys"): "off", (B + "haptics.py", "get", "notification"): "70", (B + "input.sh", "get", "layout"): "de+neo",
    (B + "autobrightness.sh", "get", "on"): "on", ("omarchy", "hyprland", "monitor", "scaling"): "2.4", ("/usr/bin/omamobile-saver", "status"): '{"on": true}',
    ("/usr/bin/omamobile-bar-item", "get", "speed"): "off", ("/usr/bin/omamobile-bar-item", "get", "power"): "on",
    ("/usr/bin/omamobile-bubble", "setting", "get", "enabled"): "off", ("/usr/bin/omamobile-sm8150-dock", "get", "enabled"): "true",
    ("/usr/lib/omamobile-settings/autobrightness", "--probe"): "",
}
pr = Counting()
for argv, want in WANT.items():
    got = m.ask(pr, list(argv))
    ok(got[0] == 0 and got[1].strip() == want, f"{' '.join(argv[-2:])}: {want or 'there'}", got)
ok(json.loads(read([B + "display.sh", "get"], "brightness")) == {"brightness": 40}, "brightness, as brightnessctl rounds it")
ok(len(pr.started) <= 7 and "BACKEND" not in str(pr.results), "all of them with 7 programs at most, none of them a setting's own", pr.started)

# every first page value of the packages here is known, or listed as one that keeps its command
SLOW_IS_FINE = {"power.heartbeat", "privacy.location"}
missing = []


def walk(t, p):
    for k, v in t.items():
        if isinstance(v, dict):
            sid = f"{p}.{k}" if p else k
            if not isinstance(v.get("type"), str):
                walk(v, sid)
            elif v.get("glance") and sid not in SLOW_IS_FINE and "get" in v:
                if (*v["get"], v["get_path"]) not in m.QUICK if "get_path" in v else tuple(v["get"]) not in m.QUICK:
                    missing.append(sid)
                if "requires" in v and tuple(v["requires"]) not in m.QUICK and v["requires"][0] not in ("test", "/usr/bin/test"):
                    missing.append(sid + " (requires)")


for pkg in sorted(os.listdir(os.path.join(HERE, "..", ".."))):
    sd = os.path.join(HERE, "..", "..", pkg, "settings.d")
    for f in sorted(os.listdir(sd)) if os.path.isdir(sd) else []:
        with open(os.path.join(sd, f), "rb") as fh:
            walk(tomllib.load(fh), "")
ok(not missing, "every value of the first page has a quick answer", missing)

# switched outside: the next read has it
answer("nm", {"type": "b", "data": False})
bluez(False)
modem(power=2, state=3)
answer("nmcli", "wifi:activated:Hotspot\n")
sun[0] = "4000"
put("home/.local/state/omarchy/notifications/quiet.json", '{"dnd":false}\n')
put("home/.local/state/omamobile/saver.json", '{"on": false}')
for argv, want in (("omarchy.sh", "wifi"), "off"), (("omarchy.sh", "bluetooth"), "off"), (("system.sh", "airplane"), "on"), (("system.sh", "mobile_data"), "off"), \
        (("system.sh", "hotspot"), "on"), (("omarchy.sh", "nightlight"), "on"), (("omarchy.sh", "dnd"), "off"):
    ok(read([B + argv[0], "get", argv[1]]) == want, f"after a switch outside, {argv[1]}: {want}")
ok(read(["/usr/bin/omamobile-saver", "status"], "on") == '{"on": false}', "after a switch outside, saver: off")

# not the plain case: the setting's own command decides
modem(state=-1, why=2)
rc, out, _ = m.ask(Counting(), [B + "system.sh", "get", "mobile_data"])
ok(rc != 0 and "SIM" in out, "no SIM: not on this phone, said here")
modem(state=-1, why=5)
ok(read([B + "system.sh", "get", "mobile_data"]) == "BACKEND", "a modem that failed otherwise: asked the backend")
modem(power=0)
ok(read([B + "system.sh", "get", "airplane"]) == "BACKEND", "the modem's power unknown: asked the backend")
modem(more=1)
ok(read([B + "system.sh", "get", "airplane"]) == "BACKEND", "two modems: asked the backend")
answer("nm", "")
ok(read([B + "omarchy.sh", "get", "wifi"]) == "BACKEND", "nobody on the bus: asked the backend")
os.makedirs(d + "/root/sys/class/backlight/second")
ok(read([B + "display.sh", "get"], "brightness") == "BACKEND", "two backlights: asked the backend")
ok(read([B + "display.sh", "get"], "refresh") == "BACKEND", "another value of display.sh: asked the backend")
put("home/.local/state/omarchy/notifications/quiet.json", "broken")
ok(read([B + "omarchy.sh", "get", "dnd"]) == "BACKEND", "a broken file: asked the backend")
os.environ["OMAMOBILE_SETTINGS_NO_QUICK"] = "1"
ok(read([B + "omarchy.sh", "get", "theme"]) == "BACKEND", "OMAMOBILE_SETTINGS_NO_QUICK turns all of it off")
shutil.rmtree(d, ignore_errors=True)
print(f"1..{n}")
sys.exit(1 if bad else 0)
