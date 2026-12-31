#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""The levels of our alarm sounds (sounds/make-alarm.py): the speaker gets nothing from them that the ringtone doesn't give it
already, each is where it belongs in pitch and loudness, repeats without a click, and starts soft. Needs ffmpeg and numpy; without them it is skipped."""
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


for name in sorted(p.name for p in SOUNDS.glob("*.oga")):
    path = SOUNDS / name
    loud = ffmpeg(path, "ebur128=peak=sample+true")
    summary = loud[loud.rindex("Summary:"):]
    assert max(map(float, re.findall(r"Peak:\s+(-?[\d.]+) dBFS", summary))) <= PEAK, (name, summary)
    assert number(r"I:\s+(-?[\d.]+) LUFS", summary) <= LOUDNESS, (name, summary)
    assert number(r"mean_volume: (-?[\d.]+) dB", ffmpeg(path, "highpass=f=700,volumedetect")) <= AVERAGE + 0.1, name
# name: the band in Hz that most of it lies in, its least loudness, the longest gap in it in s
WANT = {"alarm": (1000, 4000, -8, 0.25), "full": (500, 900, -8, 0.25), "bell": (500, 1000, -7.8, 0.25), "soft": (500, 900, -14, 0.25)}
assert {p.stem for p in SOUNDS.glob("*.oga")} == {n + e for n in WANT for e in ("", "-rise")}
for name, (low, high, least, gap) in WANT.items():
    full = samples(SOUNDS / (name + ".oga"))
    assert number(r"I:\s+(-?[\d.]+) LUFS", ffmpeg(SOUNDS / (name + ".oga"), "ebur128")) >= least, (name, "too quiet")
    power = np.abs(np.fft.rfft(full[:, 0])) ** 2
    hz = np.fft.rfftfreq(len(full), 1 / 48000)
    assert power[(hz >= low) & (hz <= high)].sum() > 0.6 * power.sum(), (name, "not mostly %d to %d Hz" % (low, high))
    assert power[hz < 450].sum() < 0.05 * power.sum(), (name, "bass the small speaker can't play")
    twice = np.concatenate((full, full))[:, 0]      # as it is played: again and again
    seam = np.abs(np.diff(twice[len(full) - 3:len(full) + 3])).max()
    assert seam < 1.5 * np.abs(np.diff(full[:, 0])).max(), (name, "a click where it starts again")
    quiet = np.abs(twice) < 0.01
    runs = np.diff(np.flatnonzero(np.diff(np.concatenate(([0], quiet.astype(int), [0]))))).tolist()[::2]
    assert max(runs, default=0) < gap * 48000, (name, "a gap of %.2f s" % (max(runs) / 48000))
    rise = samples(SOUNDS / (name + "-rise.oga"))
    assert len(rise) == 480000, (name, len(rise))
    # against the same place in the full sound: a bell is louder at its stroke than after it
    loop = np.resize(full, rise.shape)
    db = [10 * np.log10(np.mean(rise[i * 48000:(i + 1) * 48000] ** 2) / np.mean(loop[i * 48000:(i + 1) * 48000] ** 2)) for i in range(10)]
    assert all(b > a for a, b in zip(db, db[1:])) and -16 < db[0] < -11 and -2 < db[-1] < 0.5, (name, db)
print("ok - alarm sounds: within the ringtone's levels, each in its band, no click or long gap, full level after 10 s")
