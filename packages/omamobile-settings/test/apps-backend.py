#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""backends/apps.sh with stand-ins for flatpak, pacman, gsettings, bazaar and omamobile-launch. Nothing real is touched."""
import gzip, json, os, shutil, subprocess, sys, tempfile
SRC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
tmp = tempfile.mkdtemp(prefix="apps-test.")
B, H, SYS = tmp + "/bin", tmp + "/home", tmp + "/applications"
n = fails = 0


def ok(cond, what, more=""):
    global n, fails
    n += 1
    if not cond:
        fails += 1
    print(f"{'ok' if cond else 'not ok'} {n} - {what}" + ("" if cond else f"\n  {more}"), flush=True)


for d in (B, H + "/.var/app/org.good.Maps/data", SYS, tmp + "/state"):
    os.makedirs(d)
open(H + "/.var/app/org.good.Maps/data/x", "wb").write(b"x" * 9000)
S = tmp + "/state/"
NB = "\u00a0"
open(S + "apps", "w").write("".join("\t".join(r) + "\n" for r in [
    ["org.good.Maps", "Maps", "51.1", f"25.4{NB}MB", "flathub", "user", "aarch64", "own words"],
    ["org.plain.Player", "Player", "2", f"900{NB}kB", "flathub", "user", "aarch64", "Plays"],
    ["org.gone.Tool", "Gone", "1", f"1.2{NB}GB", "flathub", "user", "aarch64", ""],
    ["org.other.Thing", "Thing", "", f"512{NB}bytes", "elsewhere", "user", "aarch64", "claims a lot"],
    ["org.sys.App", "Sys", "3", f"1{NB}MB", "flathub", "system", "aarch64", ""],
]))
open(S + "perm-org.good.Maps", "w").write("[Context]\nshared=network;ipc;\nsockets=wayland;fallback-x11;\ndevices=dri;\n")
open(S + "perm-org.plain.Player", "w").write(
    "[Context]\nshared=network;\nsockets=x11;pulseaudio;!cups;\ndevices=all;\nfilesystems=xdg-music:ro;xdg-download;/opt/x;!home;xdg-run/pipewire-0;\n\n"
    "[Session Bus Policy]\norg.freedesktop.Notifications=talk\norg.freedesktop.secrets=talk\norg.example.Odd=talk\norg.none=none\n\n"
    "[System Bus Policy]\norg.freedesktop.GeoClue2=talk\n\n[Environment]\nA=b=c;%d\n")
open(S + "perm-org.gone.Tool", "w").write("")
open(S + "perm-org.other.Thing", "w").write("[Context]\nfilesystems=host;xdg-run/hypr;xdg-run/app/org.other.Thing;xdg-run/discord-ipc-0;\n\n[Session Bus Policy]\norg.freedesktop.Flatpak=talk\n")
open(S + "verified", "w").write("true")
fake = {
    "flatpak": '''#!/bin/bash
echo "flatpak $*" >>"$S/calls"
case "$1 $2" in
  "list --app") if [[ $3 == --user ]]; then awk -F'\\t' '$6=="user"{print $1}' "$S/apps"; else cat "$S/apps"; fi ;;
  "list --runtime") printf 'org.gnome.Platform\\t1.1\u00a0GB\\tuser\\norg.gnome.Platform.Locale\\t50.0\u00a0MB\\tuser\\n' ;;
  "remotes "*) printf 'flathub\\thttps://dl.flathub.org/repo/\\tuser\\nelsewhere\\thttps://example.org/repo/\\tuser\\n' ;;
  "info --user") cat "$S/perm-$4" ;;
  "info --system") exit 1 ;;
  "uninstall --user") [[ -e $S/stuck ]] && { echo "error: it is stuck" >&2; exit 1; }
     id=${!#}; sed -i "/^$id\\t/d" "$S/apps" ;;
esac
''',
    "gsettings": '#!/bin/bash\n[[ -e $S/noschema ]] && exit 1\ncase $1 in get) cat "$S/verified" ;; set) [[ -e $S/stubborn ]] || echo "$4" >"$S/verified" ;; esac\n',
    "bazaar": "#!/bin/bash\n",
    "omamobile-launch": '#!/bin/bash\necho "launch $* dirs=$XDG_DATA_DIRS" >>"$S/calls"\n',
    "pacman": '''#!/bin/bash
case $1 in
  -Qo) shift; for f; do [[ $f == *foot* ]] && echo "$f is owned by foot 1.2-1" || echo "error: No package owns $f" >&2; done; exit 1 ;;
  -Qi) printf 'Name            : foot\\nVersion         : 1.2-1\\nInstalled Size  : 1.50 MiB\\n' ;;
esac
''',
}
for name, text in fake.items():
    open(f"{B}/{name}", "w").write(text)
    os.chmod(f"{B}/{name}", 0o755)
for name, text in {"foot": "Name=Foot\nName[de]=Fuss\nComment=Terminal", "hidden": "Name=H\nNoDisplay=true", "mine": "Name=Mine"}.items():
    open(f"{SYS}/{name}.desktop", "w").write(f"[Desktop Entry]\nType=Application\n{text}\n[Desktop Action x]\nName=Wrong\n")
AS = H + "/.local/share/flatpak/appstream/flathub/aarch64/active"


def catalogue(verified="true"):
    os.makedirs(AS, exist_ok=True)
    with gzip.open(AS + "/appstream.xml.gz", "wb") as f:
        f.write(f"""<?xml version="1.0"?><components>
<component type="desktop"><id>org.good.Maps</id><name>Maps</name><summary xml:lang="de">Orte</summary><summary>Find places</summary>
<developer id="x"><name xml:lang="de">Das Projekt</name><name>The Project &amp; Co</name></developer>
<custom><value key="flathub::verification::verified">{verified}</value><value key="flathub::verification::method">website</value>
<value key="flathub::verification::website">good.org</value></custom></component>
<component type="desktop-application"><id>org.plain.Player.desktop</id><summary>Plays</summary><developer_name>Somebody</developer_name></component>
<component type="desktop-application"><id>org.gone.Successor</id><developer_name>Another One</developer_name>
<provides><id>org.gone.Tool</id></provides><custom><value key="flathub::verification::verified">true</value></custom></component>
<component><id>org.other.Thing</id><developer_name>Big Company</developer_name><custom><value key="flathub::verification::verified">true</value></custom></component>
</components>""".encode())


env = {"PATH": B + ":/usr/bin", "HOME": H, "S": tmp + "/state", "APPS_TEST_APPLICATIONS": SYS, "APPS_TEST_SYSTEM": tmp + "/sysflatpak"}


def be(*a):
    p = subprocess.run(["bash", SRC + "/backends/apps.sh", *a], env=env, capture_output=True, text=True)
    try:
        return json.loads(p.stdout)
    except ValueError:
        return {"error": f"no JSON: {p.stdout}{p.stderr}"}


def app(r, i):
    return next((a for a in r.get("apps", []) if a["id"] == i), {})


r = be("list")
ok("error" not in r and app(r, "org.good.Maps").get("verified") is None, "without Flathub's list on the phone: not known, not 'verified'", r)
catalogue()
r = be("list")
m = app(r, "org.good.Maps")
ok((m["publisher"], m["verified"], m["by"], m["summary"]) == ("The Project & Co", True, "good.org", "Find places"), "publisher, who verified it and what it does", m)
ok(m["size"] == 25_400_000 and m["data"] >= 9000 and m["from"] == "Flathub", "sizes and where it came from", m)
ok([p["text"] for p in m["permissions"]] == ["Use the internet"], "ordinary permissions", m["permissions"])
p = app(r, "org.plain.Player")
ok(p["publisher"] == "Somebody" and p["verified"] is False, "in the list without the mark: not verified", p)
want = {"Use the microphone and the cameras, and play sound, without asking", "Play sound and use the microphone, without asking", "Use the cameras and every other device, without asking", "Read Music",
        "Read and change Downloads", "Read and change /opt/x", "Watch the keys and windows of other old-style (X11) apps", "Use the password store",
        "Ask for your location", "Talk to 1 other service: org.example.Odd", "Use the internet"}
ok({x["text"] for x in p["permissions"]} == want, "every permission in words; what is denied or 'none' isn't one", {x["text"] for x in p["permissions"]} ^ want)
ok(app(r, "org.gone.Tool")["verified"] is False and app(r, "org.gone.Tool")["publisher"] == "", "gone from Flathub: not verified, no publisher")
t = app(r, "org.other.Thing")
ok(t["verified"] is False and t["publisher"] == "" and not t["flathub"], "from another source: never Flathub's mark, even with the same id there", t)
ok([x["level"] for x in t["permissions"]] == [2, 2, 2, 1] and "discord-ipc-0" in t["permissions"][3]["text"], "whole disk, leaving the box, the compositor's socket: the widest level; its own socket isn't listed", t["permissions"])
s = app(r, "org.sys.App")
ok(s["removable"] is False and s["permissions"] is None and s["flathub"] is False, "installed for everyone: not removable; a remote of the same name elsewhere doesn't count", s)
ok(r["shared"] == 1_150_000_000 and r["store"] == {"installed": True, "verified_only": True}, "shared parts and the store's state", r)
ok([(a["id"], a["name"], a["package"], a["size"]) for a in r["system"]] == [("foot", "Foot", "foot", 1572864), ("mine", "Mine", "", 0)], "the system's apps, no hidden ones", r["system"])
c0 = os.stat(H + "/.cache/omamobile-settings/publishers.json").st_mtime_ns
be("list")
ok(os.stat(H + "/.cache/omamobile-settings/publishers.json").st_mtime_ns == c0, "the big list is read once")
catalogue("false")
ok(app(be("list"), "org.good.Maps")["verified"] is False, "a mark Flathub took back is gone at the next look")
open(AS + "/appstream.xml.gz", "wb").write(b"\x1f\x8bbroken")
ok(app(be("list"), "org.good.Maps")["verified"] is None, "a broken list: not known")
calls = lambda: open(S + "calls").read()
ok(be("open", "org.good.Maps") == {"ok": True}, "open")
for _ in range(50):
    if "launch app org.good.Maps" in calls():
        break
    __import__("time").sleep(.05)
ok(f"launch app org.good.Maps dirs={H}/.local/share/flatpak/exports/share:" in calls(), "... through the phone's launcher, flatpak's folders included")
ok("error" in be("remove", "org.sys.App", "keep") and "error" in be("remove", "org.not.There", "keep") and "uninstall" not in calls(), "what isn't the user's is not removed")
ok("error" in be("remove", "--all", "keep") and "error" in be("remove", "org.good.Maps", "both") and "error" in be("open", "--x") and "uninstall" not in calls(), "no options as names")
open(S + "stuck", "w").close()
ok("it is stuck" in be("remove", "org.good.Maps", "keep").get("error", ""), "a removal that fails says why")
os.unlink(S + "stuck")
ok(be("remove", "org.good.Maps", "keep") == {"ok": True} and "--delete-data" not in calls(), "remove, its data stays")
ok(be("remove", "org.plain.Player", "delete") == {"ok": True} and "--delete-data --app org.plain.Player" in calls(), "remove with its data")
ok(not app(be("list"), "org.good.Maps"), "gone from the list")
ok(be("clean") == {"ok": True} and "uninstall --user --noninteractive -y --unused" in calls(), "clean up touches only unused parts, the user's")
ok(be("store", "all")["store"]["verified_only"] is False and be("store", "verified")["store"]["verified_only"] is True, "the store's switch, both ways")
open(S + "stubborn", "w").close()
ok("error" in be("store", "all"), "a store that doesn't take it is an error")
open(S + "noschema", "w").close()
os.unlink(B + "/bazaar")
ok(be("list")["store"] == {"installed": False, "verified_only": None}, "no store on the phone")
os.unlink(B + "/flatpak")
if not shutil.which("flatpak", path=env["PATH"]):
    r = be("list")
    ok(r["flatpak"] is False and r["apps"] == [] and "error" not in r and len(r["system"]) == 2, "no flatpak at all: the system's apps still show", r)
shutil.rmtree(tmp)
print(f"{n - fails} of {n} passed")
sys.exit(fails > 0)
