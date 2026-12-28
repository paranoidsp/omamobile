#!/usr/bin/env python3
"""The dock daemon sleeps until Hyprland speaks, and wakes by itself only to end a change's settling time."""
import os
import runpy
import socket

here = os.path.dirname(os.path.abspath(__file__))
dock = runpy.run_path(os.path.join(here, "../bin/omamobile-sm8150-dock"), run_name="dock")
g = dock["daemon"].__globals__
now, waits, applied = [100.0], [], []


class Hyprland:
    says = [b"activewindow>>x\n", b"monitoradded>>DP-1\n", socket.timeout, b""]

    def settimeout(self, t):
        waits.append(t)

    def recv(self, n):
        what = self.says.pop(0)
        if what is socket.timeout:
            now[0] += waits[-1] + 0.01
            raise what()
        return what


class Clock:
    time = staticmethod(lambda: now[0])


screens = iter([["DSI-1"], ["DSI-1", "DP-1"]])
g.update(sock=Hyprland, time=Clock, conf=lambda: {"debounce": 2}, monitors=lambda: next(screens),
         current=lambda: "phone", want=lambda names, c: "desktop" if len(names) > 1 else "phone", apply=applied.append)
assert dock["daemon"]() == 1
assert waits[:2] == [None, None], "with nothing pending it waits for Hyprland alone: %s" % waits
assert 1.9 < waits[2] <= 2.0, "then for the settling time: %s" % waits
assert waits[3] is None and applied == ["desktop"], (waits, applied)
print("ok: dock waits")
