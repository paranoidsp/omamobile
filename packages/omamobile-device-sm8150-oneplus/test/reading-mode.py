#!/usr/bin/env python3
"""The logic of reading-mode with made-up commands and a made-up /sys: touches nothing of the phone. Run: python3 test/reading-mode.py"""
import json, os, subprocess, tempfile, unittest

HERE = os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "reading")
# One made-up program under every name. The phone is a JSON file; every changing call is written down.
FAKE = r'''#!/usr/bin/python3 -I
import json, os, sys
W, S = os.environ["FAKE_WORLD"], os.environ["XDG_STATE_HOME"] + "/omamobile"
w = json.load(open(W)); a = sys.argv[1:]; n = os.path.basename(sys.argv[0]); rc = 0
def log(): w["log"].append(" ".join([n] + a))
def sv(): return json.load(open(S + "/saver.json"))
def put(v): json.dump(v, open(S + "/saver.json", "w"))
if n in w["broken"]: sys.exit(1)
if n == "omamobile-saver":
    s = sv()
    if a == ["status"]: print(json.dumps({"on": s.get("on", False)}))
    elif a == ["on"]:
        log(); put({"on": True, "by": "hand", "before": {"profile": w["profile"]}}); w["profile"] = "power-saver"
    elif a == ["off"]:
        log(); w["profile"] = s["before"].get("profile", w["profile"]); put({"on": False, "before": {}, "declined": True, "weak_declined": True})
elif n == "powerprofilesctl":
    if a == ["get"]: print(w["profile"])
    else: log(); w["profile"] = a[1]
elif n == "brightnessctl":
    if "set" in a:
        log(); v = a[-1]; w["light"] = int(v[:-1]) * 1023 // 100 if v.endswith("%") else int(v)
    else: print("x,backlight,%d,%d%%,1023" % (w["light"], round(w["light"] * 100 / 1023)))
elif n == "hyprctl":
    if a[0] == "eval": log(); w["blur"] = "enabled = true" in a[1]; print("ok")
    else: print(json.dumps({"bool": w["blur"]}))
elif n == "systemctl":
    a = [x for x in a if not x.startswith("--")]
    if a[0] == "is-enabled":
        yes = w["recover"] if "recover" in a[1] else w["voice_enabled"]
        print("enabled" if yes else "disabled"); rc = 0 if yes else 1
    elif a[0] == "is-active": print("active" if w["units"].get(a[1]) else "inactive"); rc = 0 if w["units"].get(a[1]) else 3
    else: log(); w["units"][a[1]] = a[0] == "start"
elif n == "rfkill":
    if a[0] == "-rn": print("\n".join("%s %s" % x for x in w["rfkill"].items()))
    else: log(); w["rfkill"][a[1]] = a[0] + "ed"
elif n == "nmcli":
    if len(a) == 2: print(w["wwan"])
    else: log(); w["wwan"] = {"on": "enabled", "off": "disabled"}[a[2]]
elif n == "tile":
    log(); f = S + "/airplane-restore"      # as the real one: mobile always on again, both radios when none was noted
    if w["call"] and a[1] == "on": rc = 1
    elif a[1] == "on":
        open(f, "w").write("\n".join(k for k, v in w["rfkill"].items() if v == "unblocked")); w["wwan"] = "disabled"
        w["rfkill"] = {k: "blocked" for k in w["rfkill"]}
    else:
        for k in open(f).read().split() or ["wlan", "bluetooth"]: w["rfkill"][k] = "unblocked"
        os.unlink(f); w["wwan"] = "enabled"
json.dump(w, open(W, "w")); sys.exit(rc)
'''


class Test(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.d = d = self.tmp.name
        self.s = d + "/state/omamobile"
        for p in ("/bin", "/state/omamobile", "/config/omamobile", "/root/proc/sys/kernel/random", "/root/sys/class/backlight/x",
                  "/root/sys/class/power_supply/qcom-battery"):
            os.makedirs(d + p)
        for n in ("omamobile-saver", "powerprofilesctl", "brightnessctl", "hyprctl", "systemctl", "rfkill", "nmcli", "tile"):
            with open(d + "/bin/" + n, "w") as f:
                f.write(FAKE)
            os.chmod(d + "/bin/" + n, 0o755)
        self.put("/root/proc/sys/kernel/random/boot_id", "one")
        self.put("/config/omamobile/autobrightness.conf", "bias=0\non=0")
        self.saver({"on": False, "before": {}})
        self.world({"log": [], "broken": [], "profile": "balanced", "light": 256, "blur": True, "recover": True, "voice_enabled": True, "call": False, "wwan": "enabled",
                    "rfkill": {"bluetooth": "blocked", "wlan": "unblocked"},
                    "units": {"voxtype.service": True, "omamobile-autobrightness.service": True}})
        # PATH holds only the made-up programs, so a forgotten one fails instead of reaching the phone
        self.env = {"HOME": d, "PATH": d + "/bin", "XDG_STATE_HOME": d + "/state", "XDG_CONFIG_HOME": d + "/config", "FAKE_WORLD": d + "/world",
                    "READING_MODE_ROOT": d + "/root", "READING_MODE_TILE": d + "/bin/tile"}

    def put(self, path, text):
        with open(self.d + path, "w") as f:
            f.write(text)

    def saver(self, v=None):
        if v is not None:
            self.put("/state/omamobile/saver.json", json.dumps(v))
        return json.load(open(self.s + "/saver.json"))

    def world(self, v=None, **change):
        if v is None:
            v = json.load(open(self.d + "/world"))
        v.update(change)
        self.put("/world", json.dumps(v))
        return {k: x for k, x in v.items() if k != "log"}

    def rm(self, *args, ok=True):
        p = subprocess.run([HERE + "/reading-mode", *args], env=self.env, capture_output=True, text=True, timeout=60)
        self.assertEqual(p.returncode == 0, ok, p.stdout + p.stderr)
        return p.stdout + p.stderr

    def state(self):
        return os.path.exists(self.s + "/reading-mode.json")

    def test_on_off_is_exact(self):
        was, s = self.world(), self.saver()
        self.rm("on", "--brightness", "15")
        now = self.world()
        self.assertEqual((now["profile"], now["blur"], now["light"], now["wwan"]), ("power-saver", False, 153, "enabled"))
        self.assertFalse(any(now["units"].values()))
        self.assertNotIn("tile", open(self.d + "/world").read())     # radios only with --offline
        self.rm("on")                                                 # twice does no harm
        self.rm("off")
        self.assertEqual((self.world(), self.saver(), self.state()), (was, s, False))

    def test_saver_on_by_level_but_profile_balanced(self):          # seen on a 7T
        s = self.saver({"on": True, "by": "level", "before": {"profile": "balanced"}})
        was = self.world()
        self.rm("on"); self.assertEqual(self.world()["profile"], "power-saver")
        self.rm("off"); self.assertEqual((self.world(), self.saver()), (was, s))

    def test_offline_any_radio_state(self):
        for rf in ({"bluetooth": "blocked", "wlan": "unblocked"}, {"bluetooth": "blocked", "wlan": "blocked"}, {"bluetooth": "unblocked", "wlan": "unblocked"}):
            for wwan in ("enabled", "disabled"):
                with self.subTest(rf=rf, wwan=wwan):
                    was = self.world(rfkill=rf, wwan=wwan)
                    self.rm("on"); self.rm("on", "--offline")
                    self.assertEqual((set(self.world()["rfkill"].values()), self.world()["wwan"]), ({"blocked"}, "disabled"))
                    self.rm("off")
                    self.assertEqual((self.world(), self.state()), (was, False))

    def test_airplane_before_stays(self):
        self.put("/state/omamobile/airplane-restore", "wlan")
        self.rm("on", "--offline"); self.rm("off")
        self.assertTrue(os.path.exists(self.s + "/airplane-restore"))

    def test_airplane_ended_by_hand(self):
        self.rm("on", "--offline")
        subprocess.run([self.d + "/bin/tile", "airplane", "off"], env=self.env, check=True)
        now = {**self.world()["rfkill"], "bluetooth": "unblocked"}; self.world(rfkill=now)      # and Bluetooth switched on
        self.assertIn('"offline": false', self.rm("status"))
        self.rm("on", "--offline"); self.assertEqual(self.world()["wwan"], "disabled")          # offline again works
        subprocess.run([self.d + "/bin/tile", "airplane", "off"], env=self.env, check=True)
        self.rm("off"); self.assertEqual((self.world()["rfkill"], self.world()["wwan"], self.state()), (now, "enabled", False))

    def test_airplane_off_in_two_tries(self):
        was = self.world(wwan="disabled")
        self.rm("on", "--offline"); self.world(broken=["nmcli"]); self.rm("off", ok=False)
        self.world(broken=[]); self.rm("off"); self.assertEqual((self.world(), self.state()), (was, False))

    def test_refused_during_a_call(self):
        was = self.world(call=True)
        self.rm("on", "--offline", ok=False)
        self.assertEqual((self.world()["wwan"], self.world()["rfkill"]), (was["wwan"], was["rfkill"]))
        self.rm("off"); self.assertEqual(self.world(), was)

    def test_changed_by_hand_stays(self):
        self.rm("on", "--brightness", "15"); self.world(light=500, profile="performance"); self.saver({"on": False, "before": {}})
        self.rm("off")
        self.assertEqual((self.world()["light"], self.world()["profile"]), (500, "performance"))

    def test_restart(self):
        was = self.world()
        self.rm("on", "--offline"); self.rm("recover"); self.assertTrue(self.state())      # same boot: stays on
        self.put("/root/proc/sys/kernel/random/boot_id", "two")
        self.rm("recover")
        self.assertEqual((self.world(), self.state()), (was, False))

    def test_voice_typing_on_demand(self):
        for enabled, running, after in ((True, True, True), (True, False, False), (False, True, False), (False, False, False)):
            for how in ("off", "recover"):
                with self.subTest(enabled=enabled, running=running, how=how):
                    self.put("/root/proc/sys/kernel/random/boot_id", "one")
                    units = {"voxtype.service": running, "omamobile-autobrightness.service": True}
                    self.world(voice_enabled=enabled, units=units)
                    self.rm("on"); self.assertFalse(self.world()["units"]["voxtype.service"])
                    self.put("/root/proc/sys/kernel/random/boot_id", "two"); self.rm(how)
                    self.assertEqual((self.world()["units"], self.state()), ({**units, "voxtype.service": after}, False))

    def test_a_part_that_fails_is_kept(self):
        was = self.world()
        self.rm("on"); self.world(broken=["hyprctl"])
        self.rm("off", ok=False); self.assertTrue(self.state()); self.rm("on", ok=False)
        self.world(broken=[]); self.rm("off")
        self.assertEqual((self.world(), self.state()), (was, False))

    def test_auto_brightness_in_use_runs_on(self):
        self.put("/config/omamobile/autobrightness.conf", "on=1")
        self.rm("on"); self.assertTrue(self.world()["units"]["omamobile-autobrightness.service"])

    def test_not_without_recover_or_saver(self):
        for change in ({"recover": False}, {"recover": True, "broken": ["omamobile-saver"]}):
            was = self.world(**change); self.rm("on", ok=False); self.assertEqual((self.world(), self.state()), (was, False))

    def battery(self, status):
        for f, v in {"power_supply/qcom-battery/status": status, "power_supply/qcom-battery/current_now": "-300000",
                     "power_supply/qcom-battery/capacity": "60", "backlight/x/bl_power": "0"}.items():
            self.put("/root/sys/class/" + f, v)

    def test_measure(self):
        was = self.world(); self.battery("Discharging")
        out = self.rm("measure", "--turns", "2", "--secs", "1", "--settle", "0")
        self.assertIn("RESULT saves 0.0 mA", out); self.assertEqual((self.world(), self.state()), (was, False))
        self.battery("Charging")
        self.assertIn("NOT VALID: the cable is in", self.rm("measure", "--secs", "1", "--settle", "0", ok=False))
        self.assertEqual(self.world(), was)


if __name__ == "__main__":
    unittest.main()
