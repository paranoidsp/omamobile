#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""make-alarm.py: writes our own alarm sounds beside this file, NAME.oga and NAME-rise.oga (numpy and ffmpeg). All of them are
computed here, nothing is recorded or taken from elsewhere.

  alarm  "Beeps": four short beeps a second, two pitches in turn, most of it between 1 and 4 kHz where a phone's speaker is strong
  full   "Warm": a rising figure of round notes from 587 to 880 Hz, most of it between 500 and 1000 Hz: fuller, less piercing
  bell   "Bell": a struck bell, twice every 1.25 s, that rings on into the next stroke
  soft   "Soft": slow round notes that swell, about 6 dB softer than the others

NAME-rise.oga starts 15 dB softer and reaches the full level over 10 s; NAME.oga is that full level, and is repeated.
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


def around(length, notes):
    """Notes (start in s, samples) laid into a loop of that length in s: what rings past the end goes on at its start."""
    loop = np.zeros(round(length * RATE))
    for at, wave in notes:
        i = (round(at * RATE) + np.arange(len(wave))) % len(loop)
        np.add.at(loop, i, wave)
    return loop


def note(f, length, parts, attack, decay):
    """f with its overtones (multiple, level, how much faster it dies away)."""
    t = np.arange(round(length * RATE)) / RATE
    wave = sum(a * np.exp(-t * d / decay) * np.sin(2 * np.pi * f * n * t) for n, a, d in parts)
    wave *= np.minimum(1, t / attack) ** 2 * np.minimum(1, (length - t) / 0.03)
    return wave


def level(loop, drive, peak):
    """Rounds the tops off (more with more drive) and sets the highest one."""
    loop = np.tanh(drive * loop / np.abs(loop).max())
    return loop / np.abs(loop).max() * peak


def warm():
    parts = ((1, 1.0, 1), (1.003, 0.5, 1), (2, 0.6, 1.5), (3, 0.32, 2), (4, 0.15, 3))
    tune = ((0, 587.3), (0.2, 740.0), (0.4, 880.0), (0.6, 740.0), (1.0, 587.3), (1.2, 740.0), (1.4, 880.0), (1.6, 880.0))
    return around(2, [(at, note(f, 0.42, parts, 0.012, 0.3)) for at, f in tune])


def bell():
    # the partials of a church bell around its strike note: hum, prime, tierce, quint, nominal, and above
    parts = ((0.5, 0.08, 0.6), (1, 1.0, 1), (1.19, 0.6, 1.2), (1.5, 0.35, 1.4), (2, 0.95, 1.3), (2.74, 0.45, 1.8), (3, 0.4, 1.8), (4.07, 0.3, 2.5))
    return around(2.5, [(at, note(659.3, 2.4, parts, 0.003, 0.7) * a) for at, a in ((0, 1), (0.4, 0.8), (1.25, 1), (1.65, 0.8))])


def soft():
    parts = ((1, 1.0, 1), (1.004, 0.6, 1), (2, 0.25, 1.5), (3, 0.06, 2))
    return around(5, [(at, note(f, 2.2, parts, 0.35, 0.9)) for at, f in ((0, 523.3), (0.8, 659.3), (1.6, 784.0), (2.5, 587.3), (3.3, 784.0), (4.1, 659.3))])


def both(name, loop):
    n = 10 * RATE
    rise = np.resize(loop, n) * 10 ** (-15 * (1 - np.arange(n) / n) / 20)
    write(name + ".oga", np.tile(loop, max(1, round(4 * RATE / len(loop)))))
    write(name + "-rise.oga", rise)


both("alarm", second() * FULL)
both("full", level(warm(), 2.1, 0.66))
both("bell", level(bell(), 4.3, 0.577))
both("soft", level(soft(), 1.0, 0.50))
