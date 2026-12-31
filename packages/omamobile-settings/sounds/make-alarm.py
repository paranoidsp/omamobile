#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""make-alarm.py: writes our own alarm sound, alarm-rise.oga and alarm.oga, beside this file (numpy and ffmpeg).

Four short beeps a second, two pitches in turn, most of it between 1 and 4 kHz where a phone's speaker is strong.
alarm-rise.oga starts 15 dB softer and reaches the full level over 10 s; alarm.oga is that full level, and is repeated.
test/alarm-sound.py holds the levels to what the ringtone gives the speaker today.
"""
import pathlib
import subprocess

import numpy as np

RATE = 48000
FULL = 0.454                    # sets the level; test/alarm-sound.py measures the result
ON, OFF, REST = 0.18, 0.03, 0.16
NOTES = (1047.0, 1397.0)        # C6 and F6; their overtones lie between 2 and 4 kHz


def beep(f):
    t = np.arange(round(ON * RATE)) / RATE
    wave = sum(a * np.sin(2 * np.pi * f * n * t) for n, a in ((1, 1.0), (2, 0.35), (3, 0.12)))
    edge = round(0.006 * RATE)
    shape = np.ones(len(t))
    shape[:edge] = (1 - np.cos(np.pi * np.arange(edge) / edge)) / 2
    shape[-edge:] = shape[:edge][::-1]
    return wave * shape


def second():
    """One second: low, high, low, high, then a short rest."""
    gap = np.zeros(round(OFF * RATE))
    s = np.concatenate([x for i in range(4) for x in (beep(NOTES[i % 2]), gap)] + [np.zeros(round(REST * RATE))])
    assert len(s) == RATE
    return s


def write(name, mono):
    stereo = np.repeat(mono.astype("<f4")[:, None], 2, axis=1)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-", "-c:a", "libvorbis",
                    "-q:a", "4", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
                    str(pathlib.Path(__file__).with_name(name))], input=stereo.tobytes(), check=True)


full = np.tile(second(), 4) * FULL
rise = np.tile(second(), 10) * FULL
rise *= 10 ** (-15 * (1 - np.arange(len(rise)) / len(rise)) / 20)
write("alarm.oga", full)
write("alarm-rise.oga", rise)
