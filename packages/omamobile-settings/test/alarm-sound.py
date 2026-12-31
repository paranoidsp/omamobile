#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""The levels of our alarm sound (sounds/make-alarm.py): the speaker gets nothing from it that the ringtone doesn't give it
already, it is loud enough, mostly 1 to 4 kHz, and starts soft. Needs ffmpeg and numpy; without them it is skipped."""
import pathlib
import re
import shutil
import subprocess
import sys

try:
    import numpy as np
except ImportError:
    np = None
if np is None or not shutil.which("ffmpeg"):
    print("ok - alarm sound levels # SKIP needs ffmpeg and numpy")
    sys.exit(0)

SOUNDS = pathlib.Path(__file__).resolve().parent.parent / "sounds"
# phone-incoming-call.oga (sound-theme-freedesktop): peak -2.8 dBFS, -6.8 LUFS, -11.2 dB on average above 700 Hz
PEAK, LOUDNESS, AVERAGE = -2.8, -6.8, -11.2


def ffmpeg(path, filters):
    r = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", filters, "-f", "null", "-"],
                       capture_output=True, text=True, check=True)
    return r.stderr


def samples(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2)


def number(pattern, text):
    return float(re.findall(pattern, text)[-1])


for name in ("alarm.oga", "alarm-rise.oga"):
    path = SOUNDS / name
    loud = ffmpeg(path, "ebur128=peak=sample+true")
    summary = loud[loud.rindex("Summary:"):]
    assert max(map(float, re.findall(r"Peak:\s+(-?[\d.]+) dBFS", summary))) <= PEAK, (name, summary)
    assert number(r"I:\s+(-?[\d.]+) LUFS", summary) <= LOUDNESS, (name, summary)
    assert number(r"mean_volume: (-?[\d.]+) dB", ffmpeg(path, "highpass=f=700,volumedetect")) <= AVERAGE + 0.1, name
full = samples(SOUNDS / "alarm.oga")
assert number(r"mean_volume: (-?[\d.]+) dB", ffmpeg(SOUNDS / "alarm.oga", "highpass=f=700,volumedetect")) >= AVERAGE - 1, "too quiet"
power = np.abs(np.fft.rfft(full[:, 0])) ** 2
hz = np.fft.rfftfreq(len(full), 1 / 48000)
assert power[(hz >= 1000) & (hz <= 4000)].sum() > 0.8 * power.sum(), "not mostly 1 to 4 kHz"
quiet = np.abs(full[:, 0]) < 0.01
runs = np.diff(np.flatnonzero(np.diff(np.concatenate(([0], quiet.astype(int), [0]))))).tolist()[::2]
assert max(runs) < 0.25 * 48000, "a gap of %.2f s" % (max(runs) / 48000)
rise = samples(SOUNDS / "alarm-rise.oga")
db = [10 * np.log10(np.mean(rise[i * 48000:(i + 1) * 48000] ** 2)) for i in range(len(rise) // 48000)]
assert len(db) == 10 and all(b > a for a, b in zip(db, db[1:])), db
assert 11 < 10 * np.log10(np.mean(full ** 2)) - db[0] < 16 and 10 * np.log10(np.mean(full ** 2)) - db[-1] < 2, db
print("ok - alarm sound: within the ringtone's levels, mostly 1 to 4 kHz, short gaps, full level after 10 s")
