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
w.kill(); sys.exit(bad>0)
