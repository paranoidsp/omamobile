#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""The two notification sounds of the "omamobile" sound theme, synthesized here (our own, no third-party samples):
two or three short bell notes, high enough for the small speaker (the freedesktop ones peak at -15 dBFS around 460 Hz
and can't be heard, mobile-os#161). Peak about -3 dBFS, below the ringtone's loudness, so earphones get nothing louder
than they already do when the phone rings.

  sounds/make-sounds.py      rewrites sounds/omamobile/stereo/*.oga (needs ffmpeg)
"""
import array, math, os, subprocess

RATE = 48000
PEAK = 10 ** (-3.6 / 20)
# (start s, Hz, level)
SOUNDS = {
    "message": [(0.0, 1046.5, 0.8), (0.11, 1568.0, 1.0)],                               # C6 G6
    "message-new-instant": [(0.0, 1318.5, 0.8), (0.10, 1760.0, 0.9), (0.22, 1568.0, 1.0)],  # E6 A6 G6
}


def render(notes, tail=0.45, tau=0.16):
    n = int(RATE * (notes[-1][0] + tail))
    out = [0.0] * n
    for start, freq, level in notes:
        first = int(RATE * start)
        for i in range(first, n):
            t = (i - first) / RATE
            env = min(1.0, t / 0.004) * math.exp(-t / tau)
            w = 2 * math.pi * freq * t
            out[i] += level * env * (math.sin(w) + 0.35 * math.sin(2 * w) + 0.12 * math.sin(3 * w))
    fade = int(RATE * 0.02)
    for i in range(fade):
        out[n - 1 - i] *= i / fade
    top = max(abs(v) for v in out)
    return array.array("h", (round(v / top * PEAK * 32767) for v in out))


if __name__ == "__main__":
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "omamobile", "stereo")
    for name, notes in SOUNDS.items():
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
                        "-c:a", "libvorbis", "-q:a", "5", "-bitexact", "-fflags", "+bitexact",
                       
                        os.path.join(here, name + ".oga")], input=render(notes).tobytes(), check=True)
