#!/usr/bin/env python3
"""Generates app/assets/sounds/week_complete.wav: the soft two-note chime
played when a week's habit grid completes. Pure synthesis (no samples), so
the asset has no licence questions. Run again only to change the sound."""
import math, struct, wave, pathlib

RATE = 22050
LENGTH = 1.3          # seconds
PEAK = 0.25           # about -12 dBFS: quiet next to system sounds
NOTES = [(880.0, 0.00), (1318.51, 0.13)]   # A5 then E6, a soft fifth
PARTIALS = [(1.0, 1.0), (2.0, 0.25), (3.01, 0.08)]  # bell-ish overtones

out = pathlib.Path(__file__).resolve().parent.parent / 'app/assets/sounds/week_complete.wav'
n = int(RATE * LENGTH)
samples = [0.0] * n
for freq, start in NOTES:
    s0 = int(start * RATE)
    for i in range(s0, n):
        t = (i - s0) / RATE
        attack = min(1.0, t / 0.008)            # 8 ms fade-in, no click
        env = attack * math.exp(-t / 0.32)
        samples[i] += env * sum(a * math.sin(2 * math.pi * freq * p * t) for p, a in PARTIALS)
# Fade the tail to exact silence.
for i in range(n - int(0.05 * RATE), n):
    samples[i] *= (n - i) / (0.05 * RATE)
scale = PEAK / max(abs(s) for s in samples)
with wave.open(str(out), 'wb') as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(b''.join(struct.pack('<h', int(s * scale * 32767)) for s in samples))
print(out, n, 'samples')
