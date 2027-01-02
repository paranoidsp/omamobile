#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Tests for bin/omamobile-launch (one app per screen) against a fake hyprctl
# that records every call and answers queries from files. Every Lua string the
# helper sends is also run under a stub `hl` table when a Lua interpreter is
# there, to check it parses and passes what Hyprland 0.56 expects. Run by
# test/all; needs nothing but python3.
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "bin/omamobile-launch")
LUA = shutil.which("lua") or shutil.which("lua5.4") or shutil.which("luajit")

loader = importlib.machinery.SourceFileLoader("omamobile_launch", TOOL)
spec = importlib.util.spec_from_loader("omamobile_launch", loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)

failed = 0
tests = []


def test(fn):
    tests.append(fn)
    return fn


FAKE_HYPRCTL = r'''#!/usr/bin/python3
import json, os, sys
root = os.environ["FAKE_ROOT"]
args = sys.argv[1:]
with open(os.path.join(root, "hyprctl.log"), "a") as log:
    log.write(json.dumps(args) + "\n")
if args[:1] == ["-j"]:
    path = os.path.join(root, args[1] + ".json")
    sys.stdout.write(open(path).read() if os.path.exists(path) else "null")
    sys.exit(0)
if os.path.exists(os.path.join(root, "fail-" + args[0])):
    print("error: no such function")
    sys.exit(1)
print("ok")
'''

# Logs its name and argv, one JSON line each.
FAKE_LOGGER = r'''#!/usr/bin/python3
import json, os, sys
with open(os.path.join(os.environ["FAKE_ROOT"], "spawned.log"), "a") as log:
    log.write(json.dumps([os.path.basename(sys.argv[0])] + sys.argv[1:]) + "\n")
'''


class Sandbox:
    def __init__(self, clients=None, active_windows=0, browser=""):
        self.clients = clients or []
        self.active_windows = active_windows
        self.browser = browser

    def __enter__(self):
        self.root = tempfile.mkdtemp(prefix="omamobile-launch-test-")
        self.bin = os.path.join(self.root, "bin")
        self.apps = os.path.join(self.root, "data/applications")
        os.makedirs(self.bin)
        os.makedirs(self.apps)
        self.write_exe("hyprctl", FAKE_HYPRCTL)
        for name in ("uwsm-app", "xdg-open", "omarchy-agent-prompt"):
            self.write_exe(name, FAKE_LOGGER)
        self.write_exe("xdg-settings", "#!/bin/sh\n[ -n \"$FAKE_BROWSER\" ] && echo \"$FAKE_BROWSER\"\nexit 0\n")
        self.write_exe("xdg-mime", "#!/bin/sh\nexit 0\n")
        self.set_clients(self.clients)
        json.dump({"id": 1, "windows": self.active_windows}, open(os.path.join(self.root, "activeworkspace.json"), "w"))
        self.boost = os.path.join(self.root, "boost")
        self.env = dict(os.environ)
        self.env.update({
            "FAKE_ROOT": self.root,
            "FAKE_BROWSER": self.browser,
            "OMAMOBILE_HYPRCTL": os.path.join(self.bin, "hyprctl"),
            "PATH": self.bin + ":" + os.environ.get("PATH", "/usr/bin:/bin"),
            "XDG_DATA_HOME": os.path.join(self.root, "data"),
            "XDG_DATA_DIRS": os.path.join(self.root, "none"),
            "XDG_RUNTIME_DIR": self.root,
            "XDG_CACHE_HOME": os.path.join(self.root, "cache"),
            "XDG_STATE_HOME": os.path.join(self.root, "state"),
            "OMAMOBILE_LAUNCH_BOOST": self.boost,
            "OMAMOBILE_LAUNCH_READAHEAD": "0",   # its own test below
        })
        return self

    def __exit__(self, *exc):
        shutil.rmtree(self.root, ignore_errors=True)

    def write_exe(self, name, body):
        path = os.path.join(self.bin, name)
        with open(path, "w") as f:
            f.write(body)
        os.chmod(path, 0o755)

    def set_clients(self, clients):
        json.dump(clients, open(os.path.join(self.root, "clients.json"), "w"))

    def desktop(self, app_id, **keys):
        lines = ["[Desktop Entry]", "Type=Application", "Name=" + app_id]
        lines += ["%s=%s" % (k, v) for k, v in keys.items()]
        lines += ["", "[Desktop Action new]", "Exec=nothing-to-see"]
        with open(os.path.join(self.apps, app_id + ".desktop"), "w") as f:
            f.write("\n".join(lines) + "\n")

    def fail(self, what):
        open(os.path.join(self.root, "fail-" + what), "w").close()

    def run(self, *args):
        return subprocess.run([sys.executable, "-B", TOOL] + list(args), env=self.env, cwd=self.root,
                              capture_output=True, text=True, timeout=30)

    def calls(self):
        try:
            return [json.loads(line) for line in open(os.path.join(self.root, "hyprctl.log"))]
        except OSError:
            return []

    def actions(self):
        """The dispatch and eval calls, as (verb, lua)."""
        return [(c[0], c[1]) for c in self.calls() if c and c[0] in ("dispatch", "eval")]

    def spawned(self):
        try:
            return [json.loads(line) for line in open(os.path.join(self.root, "spawned.log"))]
        except OSError:
            return []

    def wait_spawned(self, count=1):
        for _ in range(100):
            if len(self.spawned()) >= count:
                break
            subprocess.run(["sleep", "0.05"])
        return self.spawned()


def client(address, cls, workspace=1, history=0, title="t", initial=None):
    return {"address": address, "class": cls, "initialClass": initial or cls, "title": title, "mapped": True,
            "workspace": {"id": workspace, "name": str(workspace)}, "focusHistoryID": history}


# ---------------------------------------------------------------- Lua


LUA_STUB = r'''
local calls = {}
local function record(name)
  return function(arg, rules)
    local parts = { name }
    if type(arg) == "table" then
      local keys = {}
      for k in pairs(arg) do keys[#keys + 1] = k end
      table.sort(keys)
      for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(arg[k]) end
    else
      parts[#parts + 1] = "cmd=" .. tostring(arg)
    end
    if rules ~= nil then
      for k, v in pairs(rules) do parts[#parts + 1] = "rule." .. k .. "=" .. tostring(v) end
    end
    io.write(table.concat(parts, "\t"), "\n")
    return name
  end
end
hl = {
  exec_cmd = record("exec_cmd"),
  dsp = {
    focus = record("focus"),
    window = { move = record("window.move"), fullscreen_state = record("window.fullscreen_state") },
  },
}
'''


def lua_run(verb, code):
    """What the stub saw for one dispatch (an expression) or eval (a chunk)."""
    chunk = LUA_STUB + ("local _ = " + code if verb == "dispatch" else code)
    proc = subprocess.run([LUA, "-"], input=chunk, capture_output=True, text=True, timeout=10)
    assert proc.returncode == 0, (code, proc.stderr)
    out = proc.stdout
    assert out.endswith("\n"), (code, out)
    fields = out[:-1].split("\t")
    return fields[0], dict(f.split("=", 1) for f in fields[1:])


# ---------------------------------------------------------------- pure parts


@test
def lua_strings_hold_anything():
    for text in ["plain", "a]]b", "x]=]y]==]", "ends with ]", "ends ]=", "\nleading newline", "", "q'\"$`\\"]:
        literal = mod.lua_string(text)
        if LUA:
            proc = subprocess.run([LUA, "-e", "io.write(" + literal + ")"], capture_output=True, text=True)
            assert proc.returncode == 0 and proc.stdout == text, (text, literal, proc.stdout, proc.stderr)


@test
def addresses_are_normalised():
    assert mod.norm_address("55aa01") == "0x55aa01"
    assert mod.norm_address("0x55AA01") == "0x55aa01"
    assert mod.norm_address("address:0x1f") == "0x1f"
    for bad in ("", "zz", "0x", "1f; rm", None, "0x" + "f" * 17):
        assert mod.norm_address(bad) is None, bad


@test
def matchers_read_the_desktop_entry():
    classes, web_app = mod.matchers("org.gnome.Nautilus", {"Exec": "nautilus --new-window %U", "StartupWMClass": "Nautilus"})
    assert {"org.gnome.nautilus", "nautilus"} <= classes and web_app is None, classes
    classes, _ = mod.matchers("chromium", {"Exec": "/usr/bin/chromium %U"})
    assert classes == {"chromium"}, classes
    _, web_app = mod.matchers("WhatsApp", {"Exec": "omarchy-launch-webapp https://web.whatsapp.com/"})
    assert web_app == "web.whatsapp.com__", web_app
    classes, _ = mod.matchers("Docker", {"Exec": "xdg-terminal-exec --app-id=TUI.tile -e omarchy-launch-docker-tui"})
    assert classes == {"docker"}, classes
    classes, _ = mod.matchers("btop", {"Exec": "omarchy-launch-tui --app-id=org.omarchy.btop btop"})
    assert "org.omarchy.btop" in classes, classes
    classes, _ = mod.matchers("org.telegram.desktop", {"Exec": "env QT_QPA_PLATFORM=wayland Telegram -- %u"})
    assert "desktop" not in classes and "telegram" in classes and "org.telegram.desktop" in classes, classes
    classes, _ = mod.matchers("x", {"Exec": "flatpak run --branch=stable org.example.App"})
    assert "org.example.app" in classes, classes


@test
def web_apps_match_their_own_window_only():
    wa = client("0x1", "chrome-web.whatsapp.com__-Default")
    browser = client("0x2", "chromium")
    assert mod.find_window([wa, browser], set(), "web.whatsapp.com__") is wa
    assert mod.find_window([wa, browser], {"chromium"}, None) is browser
    assert mod.find_window([wa], {"chromium"}, None) is None


@test
def web_apps_on_one_host_are_told_apart_by_path():
    # The windows' classes as Chromium names them (#1750).
    cases = {
        "http://localhost:8766/": "chrome-localhost__-Default",
        "http://localhost:8765/wake": "chrome-localhost__wake-Default",
        "http://localhost:8765/wake-up?tab=1#now": "chrome-localhost__wake-up-Default",
        "http://127.0.0.1:2283": "chrome-127.0.0.1__-Default",
        "https://maps.google.com": "chrome-maps.google.com__-Default",
        "https://discord.com/channels/@me": "chrome-discord.com__channels_@me-Default",
        "https://X.com/Home": "chromium-x.com__Home-Profile_1",
        "https://example.org/a/": "brave-example.org__a_-Default",
        "https://example.org/a": "brave-example.org__a-Default",
        "https://example.org/a b": "chrome-example.org__a%20b-Default",
        # Browsers whose own name has a dash.
        "https://app.hey.com": "brave-origin-app.hey.com__-Default",
        "https://teams.example.org": "microsoft-edge-teams.example.org__-Default",
    }
    windows = {url: client(hex(i + 1), cls) for i, (url, cls) in enumerate(cases.items())}
    for url, window in windows.items():
        classes, web_app = mod.matchers("app", {"Exec": 'omarchy-launch-webapp "%s"' % url})
        assert mod.find_window(list(windows.values()), classes, web_app) is window, (url, web_app)
        others = [w for w in windows.values() if w is not window]
        assert mod.find_window(others, classes, web_app) is None, (url, web_app)
    assert mod.web_app_name("not a url") is None


# ---------------------------------------------------------------- app


@test
def an_open_app_is_focused_not_started_again():
    windows = [client("0xa1", "Nautilus", workspace=2, history=3), client("0xa2", "Nautilus", workspace=4, history=1),
               client("0xb", "chromium", workspace=1, history=0)]
    with Sandbox(windows, active_windows=1) as s:
        s.desktop("org.gnome.Nautilus", Exec="nautilus --new-window", StartupWMClass="org.gnome.Nautilus")
        out = s.run("app", "org.gnome.Nautilus.desktop")
        assert out.returncode == 0, out.stderr
        assert s.actions() == [("dispatch", 'hl.dsp.focus({ window = "address:0xa2" })')], s.actions()
        assert s.spawned() == []


@test
def agent_shortcut_matches_and_focuses_the_most_recent_agent_session():
    # Use the shipped entry so its StartupWMClass and Terminal setting are
    # part of this contract. A widget-building session uses the same class.
    windows = [client("0xa1", "org.omarchy.agent", workspace=2, history=3),
               client("0xa2", "org.omarchy.agent", workspace=4, history=0, title="Widget builder"),
               client("0xb", "foot", workspace=1, history=1)]
    with Sandbox(windows, active_windows=1) as s:
        shutil.copyfile(os.path.join(os.path.dirname(HERE), "applications/omamobile-agent.desktop"),
                        os.path.join(s.apps, "omamobile-agent.desktop"))
        out = s.run("match", "omamobile-agent")
        assert out.returncode == 0 and out.stdout.strip() == "0xa2 org.omarchy.agent", (out.stdout, out.stderr)
        assert s.actions() == [] and s.spawned() == []
        out = s.run("app", "omamobile-agent")
        assert out.returncode == 0, out.stderr
        assert s.actions() == [("dispatch", 'hl.dsp.focus({ window = "address:0xa2" })')], s.actions()
        assert s.spawned() == []


@test
def a_new_app_gets_an_empty_workspace_through_an_exec_rule():
    with Sandbox([client("0xb", "chromium")], active_windows=1) as s:
        s.desktop("org.gnome.Nautilus", Exec="nautilus", DBusActivatable="true")
        out = s.run("app", "org.gnome.Nautilus")
        assert out.returncode == 0, out.stderr
        acts = s.actions()
        assert acts[0] == ("dispatch", 'hl.dsp.focus({ workspace = "empty" })'), acts
        assert acts[1][0] == "eval" and len(acts) == 2, acts
        assert acts[1][1].startswith("hl.exec_cmd(") and acts[1][1].endswith(', { workspace = "empty" })'), acts
        assert "exec env -- " in acts[1][1] and "uwsm-app -a org.gnome.Nautilus -- gtk-launch org.gnome.Nautilus.desktop" in acts[1][1], acts
        dirs = s.env.get("XDG_DATA_DIRS")
        assert dirs and "XDG_DATA_DIRS=" + dirs + " uwsm-app" in acts[1][1], acts   # gtk-launch looks where we looked
        if LUA:
            name, args = lua_run("eval", acts[1][1])
            assert name == "exec_cmd" and args["rule.workspace"] == "empty", args
            # The command Hyprland's sh -c would run starts Omarchy's launch path.
            subprocess.run(["sh", "-c", args["cmd"]], env=s.env, check=True)
            assert s.wait_spawned() == [["uwsm-app", "-a", "org.gnome.Nautilus", "--", "gtk-launch", "org.gnome.Nautilus.desktop"]], s.spawned()


@test
def only_a_plain_entry_skips_gtk_launch():
    """gtk-launch costs 130 ms on the phone; what it alone knows still goes through it."""
    direct = {
        "true": ["true"], "true %U": ["true"], 'env A=1 true --title "two words" %u': ["env", "A=1", "true", "--title", "two words"],
        "true run @@u %U @@": ["true", "run", "@@u", "@@"],
    }
    for line, words in direct.items():
        with Sandbox([]) as s:
            s.fail("eval")
            s.desktop("org.example.App", Exec=line, StartupNotify="true")
            assert s.run("app", "org.example.App").returncode == 0
            assert s.wait_spawned() == [["uwsm-app", "-a", "org.example.App", "--"] + words], (line, s.spawned())
    other = [dict(Exec="true", Terminal="true"), dict(Exec="true", DBusActivatable="true"), dict(Exec="true", Path="/tmp"),
             dict(Exec="true --name %c"), dict(Exec="true %i"), dict(Exec="true 100%%"), dict(Exec='sh -c "echo \\\\$HOME"'), dict(Exec="sh -c 'true'"),
             dict(Exec='true "open'), dict(Exec="no-such-program-here"), dict(Exec="true", TryExec="no-such-program-here"), dict(Exec=""), dict()]
    for keys in other:
        with Sandbox([]) as s:
            s.fail("eval")
            s.desktop("org.example.App", **keys)
            assert s.run("app", "--new", "org.example.App").returncode == 0
            assert s.wait_spawned() == [["uwsm-app", "-a", "org.example.App", "--", "gtk-launch", "org.example.App.desktop"]], (keys, s.spawned())


@test
def ids_ending_in_desktop_keep_their_suffix():
    with Sandbox([]) as s:
        s.desktop("org.telegram.desktop", Exec="Telegram -- %u")
        assert s.run("app", "org.telegram.desktop").returncode == 0
        (verb, lua), = s.actions()
        assert "gtk-launch org.telegram.desktop.desktop" in lua, lua


@test
def from_an_empty_workspace_there_is_no_switch_first():
    with Sandbox([], active_windows=0) as s:
        assert s.run("app", "foo").returncode == 0
        assert [a[0] for a in s.actions()] == ["eval"], s.actions()


@test
def terminals_and_new_always_start_a_window():
    windows = [client("0x1", "foot"), client("0x2", "org.gnome.Nautilus")]
    with Sandbox(windows) as s:
        s.desktop("foot", Exec="foot", Categories="System;TerminalEmulator;")
        s.desktop("org.gnome.Nautilus", Exec="nautilus")
        assert s.run("app", "foot").returncode == 0
        assert s.run("app", "--new", "org.gnome.Nautilus").returncode == 0
        evals = [a for a in s.actions() if a[0] == "eval"]
        assert len(evals) == 2 and "uwsm-app -a foot -- " in evals[0][1], s.actions()
        assert not any("focus({ window" in a[1] for a in s.actions()), s.actions()


@test
def an_android_app_starts_while_android_itself_is_open():
    windows = [client("0x1", "Waydroid"), client("0x2", "waydroid.org.example.books")]
    with Sandbox(windows) as s:
        for app in ("dice", "books"):
            s.desktop("waydroid.org.example." + app, Exec="waydroid app launch org.example." + app)
        assert s.run("app", "waydroid.org.example.dice").returncode == 0
        assert not any("focus({ window" in a[1] for a in s.actions()) and "example.dice" in s.actions()[-1][1], s.actions()
        assert s.run("app", "waydroid.org.example.books").returncode == 0
        assert "address:0x2" in s.actions()[-1][1], s.actions()


@test
def without_hyprland_the_app_still_starts():
    with Sandbox([]) as s:
        s.fail("eval")
        out = s.run("app", "foo")
        assert out.returncode == 0, out.stderr
        assert s.wait_spawned() == [["uwsm-app", "-a", "foo", "--", "gtk-launch", "foo.desktop"]], s.spawned()


@test
def bad_arguments_are_refused():
    with Sandbox([]) as s:
        assert s.run().returncode == 2
        assert s.run("app").returncode == 2
        assert s.run("cmd", "--").returncode == 2
        assert s.run("show-with", "nothex", "0x1").returncode == 2
        assert s.actions() == []


# ---------------------------------------------------------------- cmd and url


NASTY = 'moon; $(touch "$FAKE_ROOT/pwned") `id` "q" \'s\' & | > x\nline two ]] ]=] -- --inline'


@test
def commands_keep_their_argv_directory_and_path():
    with Sandbox([]) as s:
        workdir = os.path.join(s.root, "work dir")
        os.makedirs(workdir)
        proc = subprocess.run([sys.executable, "-B", TOOL, "cmd", "--", "omarchy-agent-prompt", NASTY],
                              env=s.env, cwd=workdir, capture_output=True, text=True)
        assert proc.returncode == 0, proc.stderr
        (verb, lua), = s.actions()
        assert verb == "eval", s.actions()
        if LUA:
            name, args = lua_run("eval", lua)
            assert name == "exec_cmd" and args["rule.workspace"] == "empty", args
            # Run it the way Hyprland would: sh -c, from elsewhere, with a bare PATH.
            env = {"FAKE_ROOT": s.root, "PATH": "/usr/bin:/bin"}
            subprocess.run(["sh", "-c", args["cmd"]], env=env, cwd="/", check=True)
            # ...and through uwsm-app, so the command gets a scope of its own as an app does
            assert s.wait_spawned() == [["uwsm-app", "--", "omarchy-agent-prompt", NASTY]], s.spawned()
            assert not os.path.exists(os.path.join(s.root, "pwned"))
            assert "cd -- " in args["cmd"] and "work dir" in args["cmd"], args


@test
def a_command_gets_a_scope_unless_it_brings_one_or_uwsm_is_missing():
    # A bare command (a widget's host.launch, a terminal) used to run in the compositor's own cgroup.
    def lua_command(s, *argv, env=None):
        before = len(s.actions())
        proc = subprocess.run([sys.executable, "-B", TOOL, "cmd", "--", *argv], env=env or s.env, capture_output=True, text=True)
        assert proc.returncode == 0, proc.stderr
        (verb, lua), = s.actions()[before:]
        return lua
    with Sandbox([]) as s:
        assert "uwsm-app -- tessera --mobile" in lua_command(s, "tessera", "--mobile")
        # already scoped: not wrapped a second time
        for own in (["uwsm-app", "--", "gtk-launch", "tessera.desktop"], ["uwsm", "app", "--", "foot"],
                    ["systemd-run", "--user", "--scope", "foot"], ["/usr/bin/uwsm-app", "--", "foot"]):
            lua = lua_command(s, *own)
            assert "uwsm-app -- " + own[0] not in lua and lua.count("uwsm-app") <= 1, lua
        # no uwsm-app on PATH (not an Omarchy session): the command as it was
        os.remove(os.path.join(s.bin, "uwsm-app"))
        bare = dict(s.env, PATH=s.bin)
        lua = lua_command(s, "tessera", env=bare)
        assert "uwsm-app" not in lua and "tessera" in lua, lua


@test
def links_go_to_the_running_browser():
    with Sandbox([client("0xc1", "chrome-x.com__-Default"), client("0xc2", "chromium", history=2)],
                 active_windows=1, browser="chromium.desktop") as s:
        s.desktop("chromium", Exec="/usr/bin/chromium %U")
        assert s.run("url", "https://example.com/a?b=c").returncode == 0
        assert s.actions() == [("dispatch", 'hl.dsp.focus({ window = "address:0xc2" })')], s.actions()
        assert s.wait_spawned() == [["xdg-open", "https://example.com/a?b=c"]], s.spawned()


@test
def links_start_the_browser_on_its_own_screen():
    with Sandbox([client("0x9", "foot")], active_windows=1, browser="chromium.desktop") as s:
        s.desktop("chromium", Exec="/usr/bin/chromium %U")
        assert s.run("url", "https://example.com").returncode == 0
        acts = s.actions()
        assert acts[0][1] == 'hl.dsp.focus({ workspace = "empty" })', acts
        assert acts[1][0] == "eval" and "xdg-open https://example.com" in acts[1][1], acts


# ---------------------------------------------------------------- the switcher's actions


@test
def show_with_moves_by_address_and_tiles_both():
    windows = [client("0xa", "foot", workspace=1), client("0xb", "chromium", workspace=3)]
    with Sandbox(windows) as s:
        out = s.run("show-with", "a", "0xB")
        assert out.returncode == 0, out.stderr
        assert s.actions() == [
            ("dispatch", 'hl.dsp.window.move({ window = "address:0xa", workspace = [[3]] })'),
            ("dispatch", 'hl.dsp.focus({ window = "address:0xb" })'),
            ("dispatch", "hl.dsp.window.fullscreen_state({ internal = 0, client = 0 })"),
            ("dispatch", 'hl.dsp.focus({ window = "address:0xa" })'),
            ("dispatch", "hl.dsp.window.fullscreen_state({ internal = 0, client = 0 })"),
        ], s.actions()
        if LUA:
            name, args = lua_run("dispatch", s.actions()[0][1])
            assert name == "window.move" and args == {"window": "address:0xa", "workspace": "3"}, args
            name, args = lua_run("dispatch", s.actions()[2][1])
            assert name == "window.fullscreen_state" and args == {"internal": "0", "client": "0"}, args


@test
def show_with_an_unknown_window_does_nothing():
    with Sandbox([client("0xa", "foot")]) as s:
        assert s.run("show-with", "0xa", "0xdead").returncode == 1
        assert s.actions() == []


@test
def own_screen_moves_to_an_empty_workspace_and_maximizes_both():
    windows = [client("0xa", "foot", workspace=2), client("0xb", "chromium", workspace=2)]
    with Sandbox(windows) as s:
        assert s.run("own-screen", "0xa").returncode == 0
        assert s.actions() == [
            ("dispatch", 'hl.dsp.focus({ window = "address:0xb" })'),
            ("dispatch", "hl.dsp.window.fullscreen_state({ internal = 1, client = 0 })"),
            ("dispatch", 'hl.dsp.window.move({ window = "address:0xa", workspace = "empty" })'),
            ("dispatch", 'hl.dsp.focus({ window = "address:0xa" })'),
            ("dispatch", "hl.dsp.window.fullscreen_state({ internal = 1, client = 0 })"),
        ], s.actions()
        if LUA:
            for verb, lua in s.actions():
                lua_run(verb, lua)


@test
def own_screen_for_a_window_already_alone_only_focuses_it():
    with Sandbox([client("0xa", "foot", workspace=2), client("0xb", "x", workspace=5)]) as s:
        assert s.run("own-screen", "0xa").returncode == 0
        assert s.actions() == [("dispatch", 'hl.dsp.focus({ window = "address:0xa" })')], s.actions()


@test
def a_second_tap_while_the_app_starts_does_not_start_it_again():
    with Sandbox() as s:
        s.desktop("claude", Exec="claude-desktop")
        s.desktop("other", Exec="other")
        s.desktop("term", Exec="foot", Categories="TerminalEmulator;")
        launches = lambda: len([a for a in s.actions() if a[0] == "eval"])
        assert s.run("app", "claude").returncode == 0 and launches() == 1
        assert s.run("app", "claude").returncode == 0 and launches() == 1, s.actions()
        s.run("app", "other"); assert launches() == 2, "another app is not held back"
        s.run("app", "--new", "claude"); assert launches() == 3, "--new always starts one"
        s.run("app", "term"); s.run("app", "term"); assert launches() == 5, "terminals always start one"
        marker = os.path.join(s.root, "omamobile-launch", "claude")
        with open(marker) as f:
            then = float(f.read())
        for value in ("%f" % (then - mod.AGAIN_S - 60), "%f" % (then + 9999), "junk"):
            with open(marker, "w") as f:
                f.write(value)
            n = launches()
            s.run("app", "claude"); assert launches() == n + 1, value


@test
def readahead_remembers_the_pages_an_app_used():
    with tempfile.TemporaryDirectory() as d:
        proc = os.path.join(d, "proc")
        libs = sorted(p for p in (os.path.join("/usr/bin", n) for n in os.listdir("/usr/bin")) if os.path.isfile(p))
        page = mod.PAGE
        there, gone = (0x81 << 56).to_bytes(8, "little"), bytes(8)

        def process(pid, files, bits):
            """Each file is mapped from its page 5 on, one after the other in memory; bits: which of the pages are present."""
            os.makedirs(os.path.join(proc, pid), exist_ok=True)
            with open(os.path.join(proc, pid, "maps"), "w") as f, open(os.path.join(proc, pid, "pagemap"), "wb") as m:
                for i, name in enumerate(files):
                    low = i * len(bits)
                    f.write("%x-%x r-xp %08x 0:1 5     %s\n" % (low * page, (low + len(bits)) * page, 5 * page, name))
                    m.write(b"".join(there if b == "x" else gone for b in bits))
        process("10", libs[:6] + ["/home/x/private"], ".xx" + "." * 40 + "xxx" + ".." + "x")
        process("11", libs[6:12], "x")
        old = os.environ.get("XDG_CACHE_HOME")
        os.environ["XDG_CACHE_HOME"] = d
        try:
            app = "org.gnome.Nautilus"
            assert mod.remember(app, {"11"}, proc) is True   # 11 ran already
            files = mod.read_list(app)
            # from the file's page 6 two pages; after a big hole four, a hole of two read along
            assert files == {p: [(6, 2), (48, 6)] for p in libs[:6]}, files
            assert mod.size(files) == 6 * 8 * page
            assert mod.advise(files) == 6
            assert mod.advise({**files, "/etc/hostname": [(0, 1)]}) == 6
            assert mod.advise(files, budget=page) == 0
            # made again only after a week or a changed file
            path = mod.readahead_list(app)
            assert mod.fresh_list(app, files) is True and mod.fresh_list(app, {}) is False
            newer = os.path.join(d, "newer"); open(newer, "w").write("x")
            os.utime(path, (os.path.getmtime(path) - 60,) * 2)
            assert mod.fresh_list(app, {newer: [(0, 1)]}) is False
            os.utime(path, (os.path.getmtime(path) - mod.READAHEAD_KEPT_S,) * 2)
            assert mod.fresh_list(app, files) is False
            # shell 1.36's list of whole files, or junk: as if there were none
            for text in ("\n".join(libs[:6]) + "\n", libs[0] + "\t1+x\n", libs[0] + "\t-4+2\n"):
                open(path, "w").write(text)
                assert mod.read_list(app) == {}, text
            # over the limit: not written, and an older list is taken away
            old_limit, mod.READAHEAD_MAX_BYTES = mod.READAHEAD_MAX_BYTES, page
            try:
                assert mod.remember(app, {"11"}, proc) is False
                assert not os.path.exists(path)
            finally:
                mod.READAHEAD_MAX_BYTES = old_limit
            assert mod.remember("org.example.None", {"10", "11"}, proc) is False
            assert mod.readahead_app("chromium") is False
            # a short program that happens to run at that moment is not the app
            tick = os.sysconf("SC_CLK_TCK")
            open(os.path.join(proc, "uptime"), "w").write("100.00 1.0\n")
            for started, want in ((99.5, False), (97, True)):
                open(os.path.join(proc, "10", "stat"), "w").write("10 (a (b) c) S " + "0 " * 18 + "%d 0 0\n" % (started * tick))
                assert mod.remember("org.example.Short", {"11"}, proc) is want, started
        finally:
            if old is None:
                os.environ.pop("XDG_CACHE_HOME", None)
            else:
                os.environ["XDG_CACHE_HOME"] = old


@test
def every_launch_asks_for_full_speed_but_not_in_battery_saver():
    with Sandbox() as s:
        s.desktop("claude", Exec="claude-desktop")
        for args in (("app", "claude"), ("cmd", "--", "foot"), ("url", "https://example.org")):
            open(s.boost, "w").close()
            assert s.run(*args).returncode == 0 and open(s.boost).read() == "1\n", args
        open(s.boost, "w").close()
        s.run("match", "claude"); assert open(s.boost).read() == "", "a question is no start"
        os.makedirs(os.path.join(s.root, "state", "omamobile"), exist_ok=True)
        with open(os.path.join(s.root, "state", "omamobile", "saver.json"), "w") as f:
            f.write('{"on": true}')
        assert s.run("cmd", "--", "foot").returncode == 0 and open(s.boost).read() == "", "battery saver"
        os.remove(s.boost)
        os.remove(os.path.join(s.root, "state", "omamobile", "saver.json"))
        assert s.run("cmd", "--", "foot").returncode == 0 and not os.path.exists(s.boost), "a phone without it"


@test
def readahead_does_nothing_in_battery_saver():
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, "omamobile"))
        mem = os.path.join(d, "meminfo")
        open(mem, "w").write("MemAvailable:  2097152 kB\n")
        fake = os.path.join(d, "chromium")
        open(fake, "wb").write(b"x")
        old = os.environ.get("XDG_STATE_HOME")
        os.environ["XDG_STATE_HOME"] = d
        try:
            assert mod.saving_battery() is False
            open(os.path.join(d, "omamobile", "saver.json"), "w").write('{"on": true}')
            assert mod.saving_battery() is True
            assert mod.readahead_app("org.gnome.Nautilus", meminfo=mem) is False
            assert mod.readahead_binary("chromium", {"chromium": fake}, meminfo=mem) is False
        finally:
            if old is None:
                os.environ.pop("XDG_STATE_HOME", None)
            else:
                os.environ["XDG_STATE_HOME"] = old


@test
def readahead_guards_memory_and_env_switch():
    with tempfile.TemporaryDirectory() as d:
        fake_bin = os.path.join(d, "chromium")
        fake_mem = os.path.join(d, "meminfo")
        with open(fake_bin, "wb") as f:
            f.write(b"x" * 4096)
        with open(fake_mem, "w") as f:
            f.write("MemAvailable:  2097152 kB\n")
        assert mod.mem_available_kb(fake_mem) == 2097152
        assert mod.readahead_binary("unknown", {"chromium": fake_bin}, meminfo=fake_mem) is False
        assert mod.readahead_binary("chromium", {"chromium": os.path.join(d, "missing")}, meminfo=fake_mem) is False
        old = os.environ.get("OMAMOBILE_LAUNCH_READAHEAD")
        try:
            os.environ["OMAMOBILE_LAUNCH_READAHEAD"] = "0"
            assert mod.readahead_binary("chromium", {"chromium": fake_bin}, meminfo=fake_mem) is False
            os.environ["OMAMOBILE_LAUNCH_READAHEAD"] = "1"
            with open(fake_mem, "w") as f:
                f.write("MemAvailable:  524288 kB\n")
            assert mod.readahead_binary("chromium", {"chromium": fake_bin}, meminfo=fake_mem) is False
            with open(fake_mem, "w") as f:
                f.write("MemAvailable:  2097152 kB\n")
            assert mod.readahead_binary("chromium", {"chromium": fake_bin}, meminfo=fake_mem) is True
        finally:
            if old is None:
                os.environ.pop("OMAMOBILE_LAUNCH_READAHEAD", None)
            else:
                os.environ["OMAMOBILE_LAUNCH_READAHEAD"] = old


def main():
    global failed
    if not LUA:
        print("ok - launch: Lua checks # SKIP no lua")
    for fn in tests:
        name = fn.__name__.replace("_", " ")
        try:
            fn()
            print("ok - launch: " + name)
        except AssertionError as error:
            failed += 1
            print("not ok - launch: %s\n  %r" % (name, error), file=sys.stderr)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
