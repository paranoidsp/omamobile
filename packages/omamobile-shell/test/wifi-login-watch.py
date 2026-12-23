#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""watch puts back what a login left off. Run: dbus-run-session -- python3 -B test/wifi-login-watch.py ."""
import sys,os,time,json,subprocess
R=sys.argv[1]
src=open(R+"/test/wifi-login-review.py").read().split("# W1:")[0]
__file__=R+"/test/wifi-login-review.py"
exec(compile(src,__file__,"exec"))
def until(f,s=15):
    e=time.time()+s
    while time.time()<e:
        if f(): return True
        time.sleep(.2)
    return False
os.environ["OMAMOBILE_WIFI_LOGIN_RETRY"]="1"
os.environ["DBUS_SYSTEM_BUS_ADDRESS"]=os.environ["DBUS_SESSION_BUS_ADDRESS"]
p=Phone("wifi","noup","noright",state={"data":"d-1","tailscale":True})
w=p.start("watch"); time.sleep(4)
check("watch runs and keeps the file while refused", w.poll() is None and p.saved()=={"data":"d-1","tailscale":True}, (w.poll(),p.saved()))
os.remove(p.d+"/noup"); os.remove(p.d+"/noright")
check("... then puts both back by itself", until(lambda: p.has("data") and p.has("names") and not p.saved()), p.saved())
os.remove(p.d+"/data")
q=p.start("open"); until(lambda:p.has("page")); q.kill(); q.wait()
os.makedirs(p.d+"/state/omamobile",exist_ok=True); json.dump({"data":"d-1"},open(p.file,"w"))
check("killed login while watch runs: comes back", until(lambda: p.has("data") and not p.saved()), p.saved())
w.kill()
# a login under way must not be undone by watch
p=Phone("wifi","data","names"); w=p.start("watch"); q=p.start("open"); until(lambda:p.has("page")); time.sleep(2)
check("watch leaves a login under way alone", not p.has("data") and p.saved().get("data")=="d-1", p.saved())
q.wait(40); check("... and all is back after it", p.has("data") and p.has("names") and not p.saved(), p.saved())
w.kill(); w.wait()
# (arwen) L1: a device that becomes ready again (airplane mode off) is a reason to try now, a refused try isn't.
# L3: mobile data turned on during a login is not a login that worked.
import dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus=dbus.SessionBus(); name=dbus.service.BusName("org.freedesktop.NetworkManager",bus)
class Dev(dbus.service.Object):
    @dbus.service.signal("org.freedesktop.NetworkManager.Device",signature="uuu")
    def StateChanged(self,new,old,reason): pass
dev=Dev(bus,"/org/freedesktop/NetworkManager/Devices/9")
def say(new,old):
    dev.StateChanged(new,old,0); GLib.MainContext.default().iteration(False); bus.flush()
os.environ["OMAMOBILE_WIFI_LOGIN_RETRY"]="600"
p=Phone("wifi","noup",state={"data":"d-1"}); w=p.start("watch"); time.sleep(3)
tries=lambda: open(p.d+"/calls").read().count("connection up")
n=tries(); say(30,120); time.sleep(3)
check("a refused try doesn't start the next one", tries()==n, (n,tries()))
os.remove(p.d+"/noup"); say(30,20)
check("airplane mode off: mobile data is tried at once", until(lambda: p.has("data") and not p.saved(),6), p.saved())
w.kill(); w.wait()
p=Phone("wifi","data","names"); q=p.start("open"); until(lambda:p.has("page")); time.sleep(.3); open(p.d+"/data","w").close(); q.wait(40)
check("mobile data turned on during a login: it doesn't say the login worked", "Mobile data is on" in p.said() and "login worked" not in p.said() and not p.saved(), p.said())
sys.exit(bad>0)
