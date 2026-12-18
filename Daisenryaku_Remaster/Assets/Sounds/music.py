"""Up-tempo looping menu march, built on the instruments in synth.py."""
import numpy as np
from synth import (SR, rng, t_axis, noise, filt, adsr, saturate, brass_note,
                   timpani, snare_hit, bass_drum, reverb, stereo, env_exp)

BPM = 132
BEAT = 60 / BPM
BARS = 32
LOOP = BARS * 4 * BEAT


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def string_note(freq, dur, attack=0.06, voices=4, bright=0.6):
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for v in range(voices):
        cents = rng.uniform(-8, 8)
        vib = 1 + 0.003 * np.sin(2 * np.pi * rng.uniform(4.8, 5.8) * t + rng.uniform(0, 6))
        ph = 2 * np.pi * np.cumsum(freq * 2 ** (cents / 1200) * vib) / SR
        k = 1
        while freq * k < 7000 and k < 40:
            out += np.sin(k * ph + rng.uniform(0, 6)) * np.exp(-(k - 1) / (2 + 6 * bright)) / k ** 0.5
            k += 1
    bow = filt(noise(dur), "bp", [min(freq * 2, 8000), min(freq * 10, 16000)], 2) * 0.05
    rel = min(0.12, dur * 0.3)
    env = adsr(dur, attack, 0.1, 0.85, rel)
    return filt((out / voices + bow) * env, "lp", 5000, 2)


def place(buf, x, at, pan=0.0):
    i = max(0, int(at * SR))
    end = min(buf.shape[1], i + len(x))
    seg = x[: end - i]
    buf[0, i:end] += seg * np.cos((pan + 1) * np.pi / 4)
    buf[1, i:end] += seg * np.sin((pan + 1) * np.pi / 4)


def render():
    tail = 3.0
    total = LOOP + tail
    n = int(total * SR)
    drums = np.zeros((2, n))
    strings = np.zeros((2, n))
    brass = np.zeros((2, n))
    # D minor progression, 2 bars per chord: i  VI  III  VII | i  iv  V  V
    prog_a = [(50, [62, 65, 69]), (46, [62, 65, 70]), (53, [60, 65, 69]), (48, [60, 64, 67])]
    prog_b = [(50, [62, 65, 69]), (55, [62, 67, 70]), (45, [61, 64, 69]), (45, [61, 64, 69])]
    sections = [prog_a, prog_a, prog_b, prog_a]
    hats = filt(noise(0.05), "hp", 7000) * env_exp(0.05, 0.01, 0.0005)
    for s_i, prog in enumerate(sections):
        for c_i, (root, chord) in enumerate(prog):
            bar0 = s_i * 8 + c_i * 2
            t0 = bar0 * 4 * BEAT
            # low string ostinato: driving eighth notes on the root, octave jumps
            for e in range(16):
                f = midi(root - 12 + (12 if e % 4 == 3 else 0))
                acc = 1.0 if e % 2 == 0 else 0.7
                place(strings, string_note(f, BEAT * 0.48, 0.01, 3, 0.8) * 0.5 * acc, t0 + e * BEAT / 2, -0.3)
            # sustained chord pad
            for note in chord:
                place(strings, string_note(midi(note), 8 * BEAT, 0.25, 4, 0.3) * 0.16, t0, rng.uniform(-0.5, 0.5))
            # timpani on the downbeats
            place(drums, timpani(midi(root - 12 if root > 47 else root), 1.2, 0.8), t0, 0.1)
            place(drums, timpani(midi(root - 12 if root > 47 else root), 1.0, 0.5), t0 + 4 * BEAT, 0.1)
            for bar in range(2):
                tb = t0 + bar * 4 * BEAT
                # bass drum on 1 and 3, march snare with sixteenth pickups
                for b in (0, 2):
                    place(drums, bass_drum(0.9), tb + b * BEAT)
                for b in range(4):
                    for sx in range(4):
                        hit = (sx == 0 and b in (1, 3)) or (sx == 2) or (sx == 3 and b == 3)
                        if hit:
                            g = 0.9 if sx == 0 else 0.45
                            place(drums, snare_hit(g * rng.uniform(0.85, 1.0)), tb + b * BEAT + sx * BEAT / 4 + rng.uniform(-0.004, 0.004), 0.15)
                    place(drums, hats * 0.12, tb + b * BEAT + BEAT / 2, -0.4)
        # brass melody on the 2nd and 3rd sections
        if s_i in (1, 2):
            t_sec = s_i * 8 * 4 * BEAT
            if s_i == 1:
                mel = [(62, 0, 1.5), (65, 1.5, 0.5), (69, 2, 2), (70, 4, 1.5), (69, 5.5, 0.5), (67, 6, 2),
                       (65, 8, 1.5), (67, 9.5, 0.5), (69, 10, 3), (67, 13, 1), (65, 14, 1), (64, 15, 1),
                       (62, 16, 1.5), (65, 17.5, 0.5), (69, 18, 2), (74, 20, 2), (72, 22, 2),
                       (69, 24, 1.5), (67, 25.5, 0.5), (65, 26, 2), (64, 28, 4)]
            else:
                mel = [(69, 0, 1.5), (70, 1.5, 0.5), (69, 2, 2), (74, 4, 2), (72, 6, 2),
                       (70, 8, 1.5), (69, 9.5, 0.5), (67, 10, 2), (64, 12, 2), (61, 14, 2),
                       (69, 16, 1.5), (70, 17.5, 0.5), (72, 18, 2), (74, 20, 3), (73, 23, 1),
                       (76, 24, 4), (73, 28, 4)]
            for note, beat, length in mel:
                f = midi(note)
                x = brass_note(f, length * BEAT * 0.95, 0.85, voices=3) * 0.55
                x += brass_note(f / 2, length * BEAT * 0.95, 0.6, voices=2) * 0.25
                place(brass, x, t_sec + beat * BEAT, 0.1)
    mix = drums * 0.9 + strings * 1.0 + brass * 1.0
    mix = reverb(mix, 1.8, 0.3, 5000, 0.02)[:, :n]
    # wrap the tail past the loop point back onto the start: seamless loop
    nl = int(LOOP * SR)
    out = mix[:, :nl].copy()
    out[:, : n - nl] += mix[:, nl:]
    out = filt(out, "hp", 30, 2)
    out = np.tanh(out / np.max(np.abs(out)) * 1.4) / np.tanh(1.4)
    return out * 10 ** (-1.5 / 20)
