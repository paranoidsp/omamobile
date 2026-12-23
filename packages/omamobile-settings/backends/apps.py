#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Settings > Apps. Prints one line of JSON.

  apps.py list                      the store's state, every Flatpak app (publisher, Flathub's verification, what it
                                    may use, sizes) and the apps that came with the system
  apps.py open ID                   start one of them, as the app drawer does
  apps.py info ID                   one app's name, desktop entry and package, for appmgr.sh
  apps.py remove ID keep|delete     take a Flatpak app off; its own data stays or goes too
  apps.py clean                     remove shared parts (runtimes) no app needs any more
  apps.py store verified|all        Bazaar shows only apps with a verified publisher, or all

Who published an app and whether Flathub verified it comes from Flathub's signed catalogue on the phone, never from the
app's own files; it counts only for an app that came from Flathub's address. What it may use is flatpak's own answer,
the user's changes included. Only the user's own Flatpaks can be removed here: the rest belongs to the system.
"""
import configparser, gzip, json, os, re, shutil, subprocess, sys
import xml.etree.ElementTree as ET

FLATHUB = "https://dl.flathub.org/"
STORE = "io.github.kolunmi.Bazaar"
ID = re.compile(r"[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+)+")
HOME = os.path.expanduser("~")
DATA = os.environ.get("XDG_DATA_HOME") or HOME + "/.local/share"
CACHE = (os.environ.get("XDG_CACHE_HOME") or HOME + "/.cache") + "/omamobile-settings/publishers.json"
ROOTS = {"user": DATA + "/flatpak", "system": os.environ.get("APPS_TEST_SYSTEM", "/var/lib/flatpak")}
SYSTEM_APPS = os.environ.get("APPS_TEST_APPLICATIONS", "/usr/share/applications")
ENV = dict(os.environ, LC_ALL="C.UTF-8")


class Fail(Exception):
    pass


def run(*argv, timeout=15):
    """(exit code, stdout, stderr); a missing program or a timeout is a failed run, not a traceback."""
    try:
        p = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace",
                           timeout=timeout, env=ENV)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", f"{argv[0]} is not installed"
    except subprocess.TimeoutExpired:
        return 124, "", f"{argv[0]} did not answer in time"


def table(*argv):
    rc, out, err = run(*argv)
    if rc:
        raise Fail(f"flatpak: {(err.strip().splitlines() or ['no answer'])[-1][:200]}")
    return [line.split("\t") for line in out.splitlines() if line.strip()]


def to_bytes(text):
    m = re.fullmatch(r"([\d.,]+)\s*(bytes?|[kMGT]?B)", text.replace("\u00a0", " ").strip())
    if not m:
        return 0
    return int(float(m[1].replace(",", ".")) * {"k": 1e3, "M": 1e6, "G": 1e9, "T": 1e12}.get(m[2][0], 1))


def folder_size(path):
    total = 0
    for d, _dirs, files in os.walk(path):
        for f in files:
            try:
                total += os.lstat(os.path.join(d, f)).st_blocks * 512
            except OSError:
                pass
    return total


# ---- who made it ---------------------------------------------------------------------------------------------------
def component(c):
    """What the page needs of one <component> of Flathub's catalogue."""
    lang = "{http://www.w3.org/XML/1998/namespace}lang"

    def plain(path):
        return next((e.text.strip() for e in c.findall(path) if e.text and lang not in e.attrib), "")
    v = {e.get("key", "")[len("flathub::verification::"):]: (e.text or "").strip()
         for e in c.findall("custom/value") if e.get("key", "").startswith("flathub::verification::")}
    out = {"publisher": plain("developer/name") or plain("developer_name"), "summary": plain("summary"),
           "verified": v.get("verified") == "true"}
    if out["verified"]:
        method = v.get("method", "")
        if method == "website" and v.get("website"):
            out["by"] = v["website"]
        elif method == "login_provider" and v.get("login_name"):
            site = {"github": "GitHub", "gitlab": "GitLab", "gnome": "GNOME GitLab", "kde": "KDE GitLab"}
            out["by"] = f'{v["login_name"]} ({site.get(v.get("login_provider", ""), v.get("login_provider", ""))})'
        else:
            out["by"] = "Flathub"
    return out


def catalogue(path, ids):
    """{id: component()} for ids. The file is 40 MB unpacked, so what was found is kept until it or the ids change."""
    try:
        st = os.stat(path)
    except OSError:
        return None
    key = [path, st.st_mtime_ns, st.st_size, sorted(ids)]
    try:
        with open(CACHE) as f:
            kept = json.load(f)
        if kept["key"] == key:
            return kept["apps"]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    try:
        with gzip.open(path) as f:
            xml = f.read()
    except (OSError, EOFError):
        return None
    apps = {}
    for i in ids:
        for name in (i, i + ".desktop"):
            at = -1
            while i not in apps and (at := xml.find(b"<id>" + name.encode() + b"</id>", at + 1)) >= 0:
                start, end = xml.rfind(b"<component", 0, at), xml.find(b"</component>", at)
                try:
                    c = ET.fromstring(xml[start:end + len(b"</component>")])
                except ET.ParseError:
                    continue
                if c.findtext("id") == name:        # its own name, not one inside another app's <provides>
                    apps[i] = component(c)
    try:
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        with open(CACHE + ".new", "w") as f:
            json.dump({"key": key, "apps": apps}, f)
        os.replace(CACHE + ".new", CACHE)
    except OSError:
        pass
    return apps


# ---- what it may use -----------------------------------------------------------------------------------------------
FOLDERS = {"xdg-download": "Downloads", "xdg-documents": "Documents", "xdg-pictures": "Pictures", "xdg-music": "Music",
           "xdg-videos": "Videos", "xdg-desktop": "Desktop", "xdg-public-share": "Public", "xdg-templates": "Templates"}
HARMLESS = re.compile(r"org\.(freedesktop\.(Notifications|ScreenSaver|portal\..*|DBus)|kde\.StatusNotifierWatcher|"
                      r"mpris\.MediaPlayer2\..*|gnome\.(SessionManager|ScreenSaver|Mutter\.IdleMonitor|SettingsDaemon\.MediaKeys)|"
                      r"gtk\.vfs(\..*)?|a11y\..*)|com\.canonical\.AppMenu\.Registrar")


def permissions(text, app):
    """[(level, words)], the widest first. 2: as good as no box at all; 1: worth knowing; 0: ordinary."""
    ini = configparser.RawConfigParser(strict=False, delimiters=("=",), interpolation=None)
    ini.optionxform = str
    ini.read_string(text)

    def words(key):
        return {w for w in ini.get("Context", key, fallback="").split(";") if w and not w.startswith("!")}
    out = []
    sockets, devices = words("sockets"), words("devices")
    session = {k: v for k, v in (ini.items("Session Bus Policy") if ini.has_section("Session Bus Policy") else []) if v in ("talk", "own")}
    system = {k: v for k, v in (ini.items("System Bus Policy") if ini.has_section("System Bus Policy") else []) if v in ("talk", "own")}
    wide = [k for k in session if re.match(r"(org\.freedesktop\.(Flatpak|systemd1|impl\.portal\.PermissionStore)|org\.freedesktop|org|\*)(\.\*)?$", k)]
    if wide or "session-bus" in sockets:
        out.append((2, "Start programs outside its box, so it can do anything you can"))
    if "system-bus" in sockets:
        out.append((2, "Talk to every system service"))
    folders = {}
    for f in words("filesystems"):
        path, _, mode = f.partition(":")
        if mode not in ("ro", "rw", "create"):
            path, mode = f, "rw"
        folders[path.rstrip("/") or "/"] = "Read" if mode == "ro" else "Read and change"
    named, others = {}, set()
    for path, verb in folders.items():
        if path in ("host", "/"):
            out.append((2, f"{verb} all your files and the system's"))
        elif path in ("home", "~", HOME):
            out.append((2 if verb != "Read" else 1, f"{verb} all your files"))
        elif re.match(r"(xdg-config|~/\.config|xdg-data|~/\.local/share)(/flatpak.*)?$", path) or path.startswith("/var/lib/flatpak"):
            out.append((2 if verb != "Read" else 1, f"{verb} other apps' settings and data"))
        elif path in ("host-os", "host-etc", "host-root"):
            out.append((1, "Read the system's own files"))
        elif path.split("/")[0] in FOLDERS:
            named.setdefault(verb, []).append(FOLDERS[path.split("/")[0]] + ("/" + path.split("/", 1)[1] if "/" in path else ""))
        elif path == "xdg-run" or re.match(r"xdg-run/(bus|hypr|systemd|podman|docker\.sock)(/|$)", path):
            out.append((2, "Control the desktop or start programs outside its box, so it can do anything you can"))
        elif re.match(r"xdg-run/pipewire-", path):
            out.append((1, "Use the microphone and the cameras, and play sound, without asking"))
        elif path.startswith("xdg-run/"):
            if not re.match(rf"xdg-run/(app/{re.escape(app)}(/|$)|gvfsd?(/|$)|speech-dispatcher(/|$))", path):
                out.append((1, f"Talk to other programs of the session ({path[8:]})"))
        elif not re.match(rf"(~|{re.escape(HOME)})/\.var/app/{re.escape(app)}(/|$)", path):
            others.add((verb, path))
    out += [(1, f"{v} {', '.join(sorted(n))}") for v, n in named.items()]
    out += [(1, f"{v} {p}") for v, p in sorted(others)]
    if "pulseaudio" in sockets:
        out.append((1, "Play sound and use the microphone, without asking"))
    if "all" in devices:
        out.append((1, "Use the cameras and every other device, without asking"))
    else:
        out += [(1, w) for d, w in (("usb", "Use USB devices"), ("input", "Read keyboards, touch and game controllers")) if d in devices]
    if "x11" in sockets and "fallback-x11" not in sockets:
        out.append((1, "Watch the keys and windows of other old-style (X11) apps"))
    if sockets & {"ssh-auth", "gpg-agent", "pcsc"}:
        out.append((1, "Use your SSH, GPG or smart card keys"))
    if any(k.startswith("org.freedesktop.secrets") for k in session):
        out.append((1, "Use the password store"))
    if any(k.startswith("org.freedesktop.GeoClue2") for k in system):
        out.append((1, "Ask for your location"))
    rest = [k for k in session if k not in wide and not HARMLESS.fullmatch(k) and not k.startswith(("org.freedesktop.secrets", app))]
    rest += [k for k in system if not k.startswith("org.freedesktop.GeoClue2")]
    if rest:
        out.append((1, f"Talk to {len(rest)} other service{'s' if len(rest) > 1 else ''}: {', '.join(sorted(rest)[:4])}{', ...' if len(rest) > 4 else ''}"))
    if "network" in words("shared"):
        out.append((0, "Use the internet"))
    return sorted(set(out), key=lambda p: (-p[0], p[1]))


# ---- the lists -----------------------------------------------------------------------------------------------------
def flatpaks():
    """The installed apps and the total of the shared parts."""
    rows = table("flatpak", "list", "--app", "--columns=application,name,version,size,origin,installation,arch,description")
    # what a remote's name means depends on the installation it is in
    flathub = {("user" if "user" in r[2].split(",") else "system", r[0])
               for r in table("flatpak", "remotes", "--columns=name,url,options") if len(r) > 2 and r[1].startswith(FLATHUB)}
    apps, wanted = [], {}
    for r in rows:
        r += [""] * (8 - len(r))
        i, name, version, size, origin, where, arch, about = r[:8]
        if not ID.fullmatch(i):
            continue
        ours = (where, origin) in flathub
        apps.append({"id": i, "name": name or i, "version": version, "size": to_bytes(size), "summary": about,
                     "data": folder_size(f"{HOME}/.var/app/{i}"), "from": "Flathub" if ours else origin,
                     "flathub": ours, "removable": where == "user", "publisher": "", "verified": None})
        if ours and where in ROOTS:
            wanted.setdefault(f"{ROOTS[where]}/appstream/{origin}/{arch}/active/appstream.xml.gz", set()).add(i)
    known = {}
    for path, ids in wanted.items():
        found = catalogue(path, ids)
        if found is not None:
            # in the catalogue without the mark, or gone from it: not verified. No catalogue at all: not known.
            known.update({i: found.get(i, {"verified": False}) for i in ids})
    for a in apps:
        k = known.get(a["id"]) if a["flathub"] else None
        if k:
            a.update({x: k[x] for x in ("publisher", "verified", "by", "summary") if k.get(x) not in (None, "")})
        elif not a["flathub"]:
            a["verified"] = False
        rc, out, _err = run("flatpak", "info", "--user" if a["removable"] else "--system", "--show-permissions", a["id"])
        a["permissions"] = [{"level": n, "text": t} for n, t in permissions(out, a["id"])] if rc == 0 else None
    apps.sort(key=lambda a: a["name"].casefold())
    parts = table("flatpak", "list", "--runtime", "--all", "--columns=application,size,installation")
    return apps, sum(to_bytes(p[1]) for p in parts if len(p) > 1)


def entry(path):
    """The [Desktop Entry] keys of a .desktop file that the drawer would show, else None."""
    d, inside = {}, False
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if line.startswith("["):
                    inside = line == "[Desktop Entry]"
                elif inside and "=" in line:
                    k, v = line.split("=", 1)
                    d.setdefault(k.strip(), v.strip())
    except OSError:
        return None
    hidden = any(d.get(k, "").lower() == "true" for k in ("NoDisplay", "Hidden"))
    return None if hidden or d.get("Type") != "Application" or not d.get("Name") else d


def system_apps():
    """The apps of the phone's own packages, for the list only: they are updated and removed with the system."""
    files = {}
    try:
        names = sorted(os.listdir(SYSTEM_APPS))
    except OSError:
        names = []
    for n in names:
        e = entry(f"{SYSTEM_APPS}/{n}") if n.endswith(".desktop") else None
        if e and shutil.which((e.get("TryExec") or "true")):
            files[f"{SYSTEM_APPS}/{n}"] = e
    if not files:
        return []
    owner = {}
    for line in run("pacman", "-Qo", *files)[1].splitlines():
        m = re.fullmatch(r"(.+) is owned by (\S+) (\S+)", line)
        if m:
            owner[m[1]] = (m[2], m[3])
    size = {}
    if owner:
        name = ""
        for line in run("pacman", "-Qi", *sorted({o[0] for o in owner.values()}))[1].splitlines():
            k, _, v = line.partition(" : ")
            if k.strip() == "Name":
                name = v.strip()
            elif k.strip() == "Installed Size":
                n, unit = v.split()
                size[name] = int(float(n) * {"B": 1, "KiB": 2**10, "MiB": 2**20, "GiB": 2**30}.get(unit, 1))
    out = []
    for f, e in files.items():
        pkg, version = owner.get(f, ("", ""))
        out.append({"id": os.path.basename(f)[:-8], "name": e["Name"], "summary": e.get("Comment", ""), "package": pkg,
                    "version": version, "size": size.get(pkg, 0)})
    return sorted(out, key=lambda a: a["name"].casefold())


def store():
    rc, out, _err = run("gsettings", "get", STORE, "show-only-verified")
    return {"installed": bool(shutil.which("bazaar")), "verified_only": out.strip() == "true" if rc == 0 else None}


def listing():
    ans = {"store": store(), "flatpak": bool(shutil.which("flatpak")), "apps": [], "shared": 0, "system": system_apps()}
    if ans["flatpak"]:
        try:
            ans["apps"], ans["shared"] = flatpaks()
        except Fail as e:
            ans["error"] = str(e)
    return ans


def info(i):
    """The packages' own entry, else a Flatpak's."""
    for folder in [SYSTEM_APPS] + [r + "/exports/share/applications" for r in ROOTS.values()]:
        path = f"{folder}/{i}.desktop"
        e = entry(path)
        if e:
            pkg = run("pacman", "-Qqo", "--", path)[1].strip() if folder == SYSTEM_APPS else ""
            return {"id": i, "name": e["Name"], "path": path, "package": pkg}
    raise Fail("no such app")


# ---- changes -------------------------------------------------------------------------------------------------------
def mine():
    return {r[0] for r in table("flatpak", "list", "--app", "--user", "--columns=application")}


def main(a):
    if a == ["list"]:
        return listing()
    if len(a) == 2 and a[0] == "info" and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]*", a[1]):
        return info(a[1])
    if len(a) == 2 and a[0] == "open" and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]*", a[1]):
        # a desktop that started before flatpak was installed doesn't look in flatpak's folders yet
        dirs = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
        dirs = [d for d in (r + "/exports/share" for r in ROOTS.values()) if d not in dirs] + dirs
        # not waited for: it ends when the window is there
        try:
            subprocess.Popen(["omamobile-launch", "app", a[1]], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True, env=dict(os.environ, XDG_DATA_DIRS=":".join(dirs)))
        except OSError:
            raise Fail("the phone's launcher is not installed")
        return {"ok": True}
    if len(a) == 3 and a[0] == "remove" and ID.fullmatch(a[1]) and a[2] in ("keep", "delete"):
        if a[1] not in mine():
            raise Fail("that app is not one of yours, so it is not removed here")
        rc, _out, err = run("flatpak", "uninstall", "--user", "--noninteractive", "-y",
                            *(["--delete-data"] if a[2] == "delete" else []), "--app", a[1], timeout=100)
        if a[1] in mine():
            raise Fail(f"it could not be removed: {(err.strip().splitlines() or ['no reason given'])[-1][:200]}")
        return {"ok": True}
    if a == ["clean"]:
        rc, _out, err = run("flatpak", "uninstall", "--user", "--noninteractive", "-y", "--unused", timeout=100)
        if rc:
            raise Fail(f"shared parts: {(err.strip().splitlines() or ['no reason given'])[-1][:200]}")
        return {"ok": True}
    if len(a) == 2 and a[0] == "store" and a[1] in ("verified", "all"):
        want = a[1] == "verified"
        run("gsettings", "set", STORE, "show-only-verified", "true" if want else "false")
        if store()["verified_only"] is not want:
            raise Fail("the store did not take that setting")
        return {"ok": True, "store": store()}
    raise Fail("usage: list | open ID | info ID | remove ID keep|delete | clean | store verified|all")


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1:])))
    except Fail as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(2)
