"""Procedural sound effects for Hex Front.

Writes 44.1 kHz, 16-bit stereo WAVs. Everything is synthesized from noise
and oscillators, with layered transients, bodies and tails, then run through
a small stereo reverb and a soft limiter. Re-run to regenerate:

    python3 synth.py <output_dir>
"""
import sys
import os
import wave
import numpy as np
from scipy import signal

SR = 44100
rng = np.random.default_rng(1944)


# ---------- building blocks ----------

def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def noise(dur):
    return rng.standard_normal(int(dur * SR))


def brown(dur):
    w = noise(dur)
    b = np.cumsum(w)
    b = signal.sosfilt(signal.butter(1, 20, "hp", fs=SR, output="sos"), b)
    return b / (np.max(np.abs(b)) + 1e-9)


def filt(x, kind, freq, order=4):
    sos = signal.butter(order, freq, kind, fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def env_exp(dur, decay, attack=0.002):
    t = t_axis(dur)
    a = np.clip(t / max(attack, 1e-5), 0, 1)
    return a * np.exp(-t / decay)


def adsr(dur, a, d, s, r):
    n = int(dur * SR)
    t = np.arange(n) / SR
    e = np.where(t < a, t / a, np.where(t < a + d, 1 - (1 - s) * (t - a) / d, s))
    rel_start = dur - r
    e = np.where(t > rel_start, e * np.clip((dur - t) / r, 0, 1), e)
    return e


def sweep_sine(dur, f0, f1, curve=4.0):
    t = t_axis(dur)
    f = f1 + (f0 - f1) * np.exp(-curve * t / dur)
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def pad(x, dur):
    n = int(dur * SR)
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def place(buf, x, at):
    i = max(0, int(at * SR))
    end = min(len(buf), i + len(x))
    seg = x[: end - i].copy()
    # soft fade on the end of every layer so nothing is cut off with a click
    nf = min(int(0.03 * SR), len(seg) // 5)
    if nf > 0:
        seg[-nf:] *= np.linspace(1, 0, nf) ** 2
    buf[i:end] += seg
    return buf


def saturate(x, drive=2.0):
    return np.tanh(x * drive) / np.tanh(drive)


def norm(x, peak=1.0):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def stereo(mono, width=0.0, pan=0.0):
    """Mono -> stereo with constant power pan (-1..1) and a little Haas width."""
    l = mono * np.cos((pan + 1) * np.pi / 4)
    r = mono * np.sin((pan + 1) * np.pi / 4)
    if width > 0:
        # widen only the highs, with a short decorrelating delay on the side
        # signal, so the sound stays mono-compatible (no comb cancellation)
        hi = filt(mono, "hp", 1500, 2)
        d = int(0.007 * SR)
        side = np.concatenate([np.zeros(d), hi])[: len(mono)] - hi
        l = l + side * 0.25 * width
        r = r - side * 0.25 * width
    return np.stack([l, r])


def autopan(mono, pan_curve):
    p = np.clip(pan_curve, -1, 1)
    return np.stack([mono * np.cos((p + 1) * np.pi / 4), mono * np.sin((p + 1) * np.pi / 4)])


def reverb(st, size=1.2, wet=0.25, damp=4000, predelay=0.01):
    """Convolve with a decorrelated stereo noise tail (cheap, smooth hall)."""
    n = int(size * SR)
    t = np.arange(n) / SR
    out = []
    for ch in range(2):
        ir = rng.standard_normal(n) * np.exp(-6.9 * t / size)
        ir = filt(ir, "lp", damp, 2)
        ir = np.concatenate([np.zeros(int(predelay * SR)), ir])
        ir /= np.sqrt(np.sum(ir ** 2))
        out.append(signal.fftconvolve(st[ch], ir)[: st.shape[1] + len(ir) - 1])
    wetsig = np.stack(out)
    dry = np.pad(st, ((0, 0), (0, wetsig.shape[1] - st.shape[1])))
    return dry * (1 - wet * 0.5) + wetsig * wet


def echo(st, delay, gain, count=2, damp=2500):
    out = st.copy()
    out = np.pad(out, ((0, 0), (0, int(delay * count * SR))))
    src = out.copy()
    for k in range(1, count + 1):
        d = int(delay * k * SR)
        tap = filt(src, "lp", damp / k, 2) * gain ** k
        # alternate sides for a wide outdoor slap
        side = (k % 2)
        out[side, d:] += tap[side, : out.shape[1] - d]
        out[1 - side, d:] += 0.5 * tap[1 - side, : out.shape[1] - d]
    return out


def finish(st, peak_db=-1.0, fade=0.02, trim_db=-60):
    st = filt(st, "hp", 28, 2)  # remove DC / sub-sonic rumble
    st = np.tanh(st / (np.max(np.abs(st)) + 1e-9) * 1.3) / np.tanh(1.3)
    # trim silent tail
    mag = np.max(np.abs(st), axis=0)
    thr = 10 ** (trim_db / 20)
    idx = np.where(mag > thr)[0]
    if len(idx):
        st = st[:, : idx[-1] + 1]
    n = int(fade * SR)
    if st.shape[1] > n:
        st[:, -n:] *= np.linspace(1, 0, n)
    st[:, : 32] *= np.linspace(0, 1, 32)
    return st * (10 ** (peak_db / 20)) / np.max(np.abs(st))


def write(path, st):
    data = (np.clip(st.T, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


# ---------- reusable layers ----------

def crack(dur=0.06, hp=1800, decay=0.008):
    """Sharp supersonic snap / muzzle transient."""
    return filt(noise(dur), "hp", hp) * env_exp(dur, decay, 0.0003)


def body(dur, lp, decay):
    return filt(noise(dur), "lp", lp) * env_exp(dur, decay, 0.002)


def boom(dur, f0, f1, decay):
    return sweep_sine(dur, f0, f1, 5) * env_exp(dur, decay, 0.003)


def gunshot(scale=1.0):
    """Single small-arms shot, mono, ~0.4 s."""
    d = 0.45
    x = pad(crack(0.05, 2500, 0.004), d) * 1.0
    x += pad(body(0.3, 1400, 0.035), d) * 0.9
    x += pad(boom(0.2, 180, 70, 0.03), d) * 0.5 * scale
    return saturate(x, 2.5)


def cannon(dur=1.6, low=1.0):
    x = pad(crack(0.08, 1200, 0.010), dur) * 1.0
    x += body(dur, 900, 0.12) * 1.1
    x += body(dur, 250, 0.35) * 1.2 * low
    x += boom(dur, 110, 32, 0.30) * 1.6 * low
    # rolling low rumble in the tail
    x += filt(brown(dur), "lp", 160) * adsr(dur, 0.05, 0.3, 0.25, dur - 0.4) * 0.8 * low
    x[-int(0.15 * SR):] *= np.linspace(1, 0, int(0.15 * SR))
    return saturate(x, 2.2)


def brass_note(freq, dur, bright=1.0, vib=5.5):
    """Saw-based brass with a filter that opens on the attack."""
    t = t_axis(dur)
    vibrato = 1 + 0.004 * np.sin(2 * np.pi * vib * t) * np.clip(t / 0.25, 0, 1)
    out = np.zeros_like(t)
    for detune in (-0.004, 0.0, 0.0045):
        ph = np.cumsum(freq * (1 + detune) * vibrato) / SR
        out += 2 * (ph % 1.0) - 1
    out /= 3
    # time-varying lowpass: process in blocks with a cutoff envelope
    cut_env = 600 + bright * 3800 * (1 - np.exp(-t / 0.04)) * np.exp(-t / 0.6) + bright * 1200
    block = 512
    y = np.zeros_like(out)
    zi = None
    for i in range(0, len(out), block):
        c = float(np.clip(cut_env[min(i, len(out) - 1)], 200, 16000))
        sos = signal.butter(2, c, "lp", fs=SR, output="sos")
        if zi is None:
            zi = signal.sosfilt_zi(sos) * 0
        y[i:i + block], zi = signal.sosfilt(sos, out[i:i + block], zi=zi)
    amp = adsr(dur, 0.025, 0.12, 0.75, min(0.18, dur * 0.4))
    return saturate(y * amp, 1.6)


def timpani(freq, dur=1.4, level=1.0):
    t = t_axis(dur)
    x = np.zeros_like(t)
    for ratio, a, dec in ((1.0, 1.0, 0.6), (1.5, 0.5, 0.35), (1.99, 0.3, 0.25), (2.44, 0.2, 0.18)):
        f = freq * ratio * (1 + 0.04 * np.exp(-t / 0.05))
        x += a * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / dec)
    x += body(dur, 500, 0.03) * 0.6
    return x * level * np.clip(t / 0.002, 0, 1)


def snare_roll(dur, rate=22.0, cresc=True):
    t = t_axis(dur)
    x = np.zeros_like(t)
    hits = np.arange(0, dur - 0.02, 1 / rate)
    for i, h in enumerate(hits):
        g = (0.35 + 0.65 * i / len(hits)) if cresc else 1.0
        g *= 0.8 + 0.2 * rng.random()
        hit = filt(noise(0.08), "bp", [1500, 7000], 2) * env_exp(0.08, 0.018, 0.0005)
        place(x, hit * g, h + rng.uniform(-0.003, 0.003))
    return x


def bell(freq, dur, decay=0.5):
    t = t_axis(dur)
    x = np.zeros_like(t)
    for ratio, a, dd in ((1, 1, 1.0), (2.0, 0.35, 0.6), (3.01, 0.15, 0.35), (4.17, 0.08, 0.25)):
        x += a * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t / (decay * dd))
    return x * np.clip(t / 0.002, 0, 1)


def whoosh(dur, f0, f1, q=0.5, level=1.0):
    """Band-limited noise whose centre sweeps f0->f1 (rocket / jet)."""
    n = noise(dur)
    t = t_axis(dur)
    fc = f0 * (f1 / f0) ** (t / dur)
    block = 256
    y = np.zeros_like(n)
    zi = None
    for i in range(0, len(n), block):
        c = float(fc[i])
        lo, hi = c * (1 - q / 2), min(c * (1 + q / 2), SR / 2 - 100)
        sos = signal.butter(2, [lo, hi], "bp", fs=SR, output="sos")
        if zi is None:
            zi = np.zeros((sos.shape[0], 2))
        y[i:i + block], zi = signal.sosfilt(sos, n[i:i + block], zi=zi)
    return y * level


# ---------- the sounds ----------

def s_click():
    d = 0.12
    x = pad(filt(noise(0.006), "hp", 3000) * env_exp(0.006, 0.0012, 0.0002), d) * 0.6
    t = t_axis(d)
    x += np.sin(2 * np.pi * 2400 * t) * np.exp(-t / 0.012) * 0.5
    x += np.sin(2 * np.pi * 1200 * t) * np.exp(-t / 0.02) * 0.35
    return finish(reverb(stereo(x, 0.3), 0.15, 0.05, 6000), -4)


def s_select():
    # soft two-tone radio chirp: short static tick then two bell tones
    d = 0.5
    x = pad(filt(noise(0.02), "bp", [2000, 5000]) * env_exp(0.02, 0.005), d) * 0.25
    place(x, bell(880, 0.42, 0.12) * 0.6, 0.01)
    place(x, bell(1318.5, 0.42, 0.13) * 0.55, 0.075)
    x = filt(x, "hp", 300, 2)
    return finish(reverb(stereo(x, 0.5), 0.6, 0.22, 7000), -4)


def s_move():
    d = 1.4
    t = t_axis(d)
    # engine: rev up then settle
    rpm = 38 + 22 * np.clip(t / 0.25, 0, 1) - 8 * np.clip((t - 0.3) / 0.8, 0, 1)
    ph = np.cumsum(rpm) / SR
    eng = np.zeros_like(t)
    for k, a in ((1, 1.0), (2, 0.6), (3, 0.45), (4, 0.25), (6, 0.15)):
        eng += a * np.sin(2 * np.pi * k * ph + k)
    eng *= 1 + 0.5 * np.sign(np.sin(2 * np.pi * ph * 0.5))  # piston lope
    eng = filt(saturate(eng, 2.5), "lp", 700)
    eng += filt(brown(d), "lp", 300) * 0.5
    # track clatter: metallic links at a speed that follows the engine
    clat = np.zeros_like(t)
    tt, i = 0.05, 0
    while tt < d - 0.05:
        link = filt(noise(0.03), "bp", [1200, 4500], 2) * env_exp(0.03, 0.006, 0.0005)
        link += bell(rng.uniform(900, 1600), 0.03, 0.01) * 0.3
        place(clat, link * rng.uniform(0.5, 1.0), tt)
        tt += 1 / (10 + 6 * min(tt / 0.3, 1)) * rng.uniform(0.8, 1.2)
        i += 1
    # gravel crunch
    grit = filt(noise(d), "bp", [400, 2500], 2) * (0.6 + 0.4 * np.abs(np.sin(2 * np.pi * 7 * t)))
    amp = adsr(d, 0.08, 0.2, 0.85, 0.45)
    x = (eng * 1.0 + clat * 0.55 + grit * 0.2) * amp
    st = autopan(x, -0.35 + 0.7 * t / d)
    return finish(reverb(st, 0.8, 0.15, 3000), -2)


def s_fire_armor():
    x = cannon(1.8, 1.0)
    st = stereo(x, 0.6)
    st = echo(st, 0.23, 0.3, 2, 1800)
    return finish(reverb(st, 1.8, 0.28, 2500, 0.02), -1)


def s_explosion():
    d = 2.8
    t = t_axis(d)
    x = pad(crack(0.1, 800, 0.02), d) * 0.9
    x += boom(d, 90, 24, 0.55) * 2.0
    x += body(d, 400, 0.5) * 1.4
    x += body(d, 1800, 0.12) * 0.9
    # fireball roar: lowpassed brown noise swelling then fading
    x += filt(brown(d), "lp", 600) * adsr(d, 0.06, 0.4, 0.4, 1.8) * 1.6
    # debris crackle and secondary pops
    deb = np.zeros_like(t)
    for _ in range(90):
        at = 0.05 + rng.exponential(0.45)
        if at > d - 0.1:
            continue
        g = np.exp(-at / 0.8) * rng.uniform(0.2, 1.0)
        p = filt(noise(0.02), "hp", rng.uniform(1500, 5000)) * env_exp(0.02, 0.003, 0.0002)
        place(deb, p * g, at)
    for at in (0.35, 0.62):
        place(deb, body(0.4, 700, 0.07) * 1.2, at)
    x = saturate(x, 2.4) + deb * 0.7
    st = stereo(x, 0.8)
    pan_deb = autopan(deb * 0.3, np.sin(2 * np.pi * 0.7 * t))
    st = st + pan_deb
    return finish(reverb(st, 2.4, 0.3, 2000, 0.03), -1)


def s_capture():
    # short bugle call with snare tap: G4 C5 E5 G5 (held)
    d = 1.6
    x = np.zeros(int(d * SR))
    notes = ((392.0, 0.0, 0.14), (523.25, 0.15, 0.14), (659.25, 0.30, 0.14), (783.99, 0.45, 0.9))
    for f, at, ln in notes:
        place(x, brass_note(f, ln, 1.0), at)
    place(x, snare_roll(0.45, 24), 0.0)
    x = x * 0.8
    place(x, timpani(98, 1.15, 0.7), 0.45)
    return finish(reverb(stereo(x, 0.5), 1.4, 0.3, 5000), -2)


def s_build():
    d = 1.3
    t = t_axis(d)
    x = np.zeros_like(t)
    # ratchet / wrench
    for i in range(6):
        place(x, filt(noise(0.02), "bp", [2000, 6000], 2) * env_exp(0.02, 0.004) * 0.6, 0.02 + i * 0.045)
    # hydraulic hiss
    place(x, whoosh(0.45, 3000, 1500, 1.2, 0.25) * adsr(0.45, 0.05, 0.1, 0.7, 0.2), 0.25)
    # two heavy metal clanks (inharmonic plate)
    for at, f in ((0.55, 210), (0.85, 165)):
        plate = np.zeros(int(0.6 * SR))
        tp = t_axis(0.6)
        for r, a, dd in ((1, 1, 0.25), (2.32, 0.7, 0.18), (3.74, 0.5, 0.12), (5.41, 0.4, 0.08), (7.9, 0.25, 0.05)):
            plate += a * np.sin(2 * np.pi * f * r * tp) * np.exp(-tp / dd)
        plate += body(0.6, 3000, 0.01) * 1.2
        place(x, plate * 0.7, at)
    # low thump of something set down
    place(x, boom(0.4, 120, 50, 0.08) * 0.9, 0.85)
    return finish(reverb(stereo(x, 0.4), 0.9, 0.22, 4000), -2)


def s_turn():
    # snare roll into a two-note horn call over a timpani hit
    d = 1.9
    x = np.zeros(int(d * SR))
    place(x, snare_roll(0.6, 26, True) * 0.7, 0.0)
    place(x, timpani(73.4, 1.3, 1.0), 0.6)
    place(x, brass_note(293.66, 0.22, 0.8) * 0.8, 0.6)
    place(x, brass_note(440.0, 0.9, 0.9) * 0.8, 0.82)
    place(x, brass_note(220.0, 1.1, 0.6) * 0.5, 0.6)
    return finish(reverb(stereo(x, 0.5), 1.6, 0.3, 4500), -2)


def s_victory():
    d = 4.2
    x = np.zeros(int(d * SR))
    # C major fanfare: triplet pickup, then held chord with timpani rolls
    seq = ((392.0, 0.00, 0.12), (392.0, 0.13, 0.12), (392.0, 0.26, 0.12),
           (523.25, 0.40, 0.45), (392.0, 0.88, 0.16), (523.25, 1.06, 0.16),
           (659.25, 1.24, 0.32), (783.99, 1.60, 2.2))
    for f, at, ln in seq:
        place(x, brass_note(f, ln, 1.0) * 0.8, at)
    # harmony on the final chord
    for f in (523.25, 659.25, 261.63, 130.81):
        place(x, brass_note(f, 2.2, 0.7) * 0.45, 1.60)
    place(x, timpani(65.4, 1.2, 1.0), 0.40)
    place(x, timpani(98.0, 1.2, 0.8), 1.24)
    place(x, snare_roll(0.6, 28) * 0.6, 1.0)
    place(x, timpani(65.4, 2.4, 1.2), 1.60)
    # cymbal crash on the downbeat
    cym = filt(noise(2.4), "hp", 4500) * env_exp(2.4, 0.7, 0.004)
    place(x, cym * 0.35, 1.60)
    return finish(reverb(stereo(x, 0.7), 2.2, 0.32, 5000), -1)


def s_error():
    d = 0.42
    t = t_axis(d)
    x = np.zeros_like(t)
    for at in (0.0, 0.17):
        tb = t_axis(0.13)
        tone = np.sign(np.sin(2 * np.pi * 155 * tb)) * 0.5 + np.sin(2 * np.pi * 310 * tb) * 0.3
        tone = filt(tone, "lp", 1800, 2) * adsr(0.13, 0.004, 0.02, 0.85, 0.03)
        place(x, tone, at)
    return finish(reverb(stereo(x, 0.2), 0.3, 0.12, 4000), -5)


# ----- per-role weapon sounds -----

def s_fire_infantry():
    d = 1.3
    x = np.zeros(int(d * SR))
    for i in range(4):
        place(x, gunshot() * rng.uniform(0.75, 1.0), i * 0.095 + rng.uniform(-0.008, 0.008))
    st = stereo(x, 0.5, -0.1)
    st = echo(st, 0.18, 0.28, 2, 2200)
    return finish(reverb(st, 1.3, 0.3, 3500, 0.015), -2)


def s_fire_ifv():
    # 25-30 mm autocannon: heavier thumps at ~3.5 shots/s
    d = 1.6
    x = np.zeros(int(d * SR))
    for i in range(4):
        shot = pad(crack(0.05, 1500, 0.006), 0.5) * 0.9
        shot += body(0.5, 900, 0.05) * 1.0
        shot += boom(0.5, 150, 55, 0.07) * 1.0
        place(x, saturate(shot, 2.2) * rng.uniform(0.85, 1.0), i * 0.17)
    st = stereo(x, 0.5)
    st = echo(st, 0.21, 0.25, 2, 2000)
    return finish(reverb(st, 1.5, 0.28, 3000, 0.02), -1.5)


def s_fire_artillery():
    # big howitzer: deep, long tail, distant slap-back
    d = 2.6
    x = cannon(d, 1.5)
    x += boom(d, 70, 22, 0.6) * 1.2
    st = stereo(saturate(x, 1.8), 0.7)
    st = echo(st, 0.42, 0.35, 3, 1200)
    return finish(reverb(st, 2.6, 0.3, 1800, 0.03), -1)


def s_fire_naval():
    # ship's main gun: very low, with a long rolling echo over water
    d = 2.8
    x = cannon(d, 1.7)
    x += filt(brown(d), "lp", 90) * adsr(d, 0.1, 0.6, 0.5, 1.6) * 1.0
    st = stereo(saturate(x, 1.8), 0.8)
    st = echo(st, 0.55, 0.4, 3, 900)
    return finish(reverb(st, 3.0, 0.35, 1500, 0.04), -1)


def s_fire_air_defense():
    # missile launch: ignition pop, then a rocket roar that streaks left -> right
    d = 2.2
    t = t_axis(d)
    x = pad(crack(0.06, 1000, 0.012), d) * 0.8 + pad(boom(0.4, 140, 60, 0.08), d) * 0.8
    roar = filt(noise(d), "lp", 5000) * 0.6 + whoosh(d, 900, 2600, 0.9, 1.4)
    roar_env = np.clip((t - 0.04) / 0.05, 0, 1) * np.exp(-np.clip(t - 0.4, 0, None) / 0.55)
    roar_env *= np.clip((d - t) / 0.6, 0, 1)
    roar = saturate(roar * roar_env, 1.8)
    st = stereo(x, 0.4, -0.4) + autopan(roar, -0.5 + 1.3 * np.clip(t / 1.2, 0, 1))
    return finish(reverb(st, 1.8, 0.3, 3500, 0.02), -1)


def s_fire_fixed_wing():
    # jet pass with a rotary-cannon burst ("brrt") in the middle
    d = 2.6
    t = t_axis(d)
    centre = 1.1
    prox = 1 / (1 + ((t - centre) / 0.35) ** 2)
    jet = whoosh(d, 2200, 700, 1.2, 1.0) * 0.7 + filt(noise(d), "lp", 900) * 0.5
    jet += np.sin(2 * np.pi * np.cumsum(3200 - 1200 * np.tanh((t - centre) * 4)) / SR) * 0.03
    jet = jet * prox
    gun = np.zeros_like(t)
    for i in range(int(0.45 * 65)):
        shot = filt(noise(0.03), "bp", [300, 3000], 2) * env_exp(0.03, 0.008, 0.0005)
        shot += boom(0.03, 120, 80, 0.01) * 0.6
        place(gun, shot, 0.7 + i / 65)
    gun = saturate(gun * 1.4, 2.0)
    st = autopan(jet, np.tanh((t - centre) * 2.5)) + stereo(gun, 0.4, -0.15)
    return finish(reverb(st, 1.6, 0.25, 3500, 0.02), -1)


def s_fire_rotary():
    # helicopter rotor chop with a pair of rocket launches
    d = 2.2
    t = t_axis(d)
    chop_rate = 18.0
    chop_env = 0.5 + 0.5 * np.cos(2 * np.pi * chop_rate * t) ** 8
    rotor = filt(noise(d), "lp", 600) * chop_env * 0.9
    rotor += filt(noise(d), "bp", [900, 2500], 2) * chop_env ** 3 * 0.3
    rotor *= adsr(d, 0.25, 0.1, 0.9, 0.5)
    x = rotor
    for at in (0.35, 0.6):
        rk = pad(crack(0.05, 1500, 0.008), 1.2) * 0.8
        rk += whoosh(1.2, 2000, 500, 1.0, 1.5) * env_exp(1.2, 0.3, 0.01)
        place(x, saturate(rk, 1.8), at)
    st = stereo(x, 0.6)
    return finish(reverb(st, 1.4, 0.25, 3500, 0.02), -1)


# ----- ambient loop -----

def s_ambient(dur=30.0, xfade=3.0):
    total = dur + xfade
    t = t_axis(total)
    # wind: brown noise through a slowly wandering lowpass + gusts
    wind_l, wind_r = brown(total), brown(total)
    gust = 0.55 + 0.45 * np.sin(2 * np.pi * t / 7.5) * np.sin(2 * np.pi * t / 11.3 + 1.0)
    wl = filt(wind_l, "lp", 450, 2) * gust
    wr = filt(wind_r, "lp", 450, 2) * (0.55 + 0.45 * np.sin(2 * np.pi * t / 8.7 + 2.0) * np.sin(2 * np.pi * t / 13.1))
    hiss = filt(noise(total), "bp", [1500, 4000], 2) * gust * 0.02
    st = np.stack([wl + hiss, wr + hiss]) * 0.6
    # distant battle: muffled booms and the odd far-off rattle
    far = np.zeros_like(t)
    for at in rng.uniform(1.0, total - 3.0, 9):
        b = cannon(2.4, 1.3)
        b = filt(b, "lp", 220) * rng.uniform(0.25, 0.6)
        place(far, b, at)
    for at in rng.uniform(2.0, total - 3.0, 3):
        for i in range(rng.integers(3, 7)):
            place(far, filt(gunshot(), "lp", 700) * 0.08, at + i * 0.11)
    far_st = np.stack([far * rng.uniform(0.4, 1.0), far * rng.uniform(0.4, 1.0)])
    st = st + reverb(far_st, 2.5, 0.6, 900, 0.05)[:, : st.shape[1]]
    # seamless loop: crossfade the tail into the head
    n_x = int(xfade * SR)
    n = int(dur * SR)
    out = st[:, :n].copy()
    fade_in = np.sqrt(np.linspace(0, 1, n_x))
    fade_out = np.sqrt(np.linspace(1, 0, n_x))
    out[:, :n_x] = st[:, :n_x] * fade_in + st[:, n:n + n_x] * fade_out
    out = out / np.max(np.abs(out)) * 10 ** (-3 / 20)
    return out


SOUNDS = {
    "click": s_click,
    "select": s_select,
    "move": s_move,
    "fire": s_fire_armor,
    "explosion": s_explosion,
    "capture": s_capture,
    "build": s_build,
    "turn": s_turn,
    "victory": s_victory,
    "error": s_error,
    "fire_armor": s_fire_armor,
    "fire_infantry": s_fire_infantry,
    "fire_ifv": s_fire_ifv,
    "fire_artillery": s_fire_artillery,
    "fire_naval": s_fire_naval,
    "fire_air_defense": s_fire_air_defense,
    "fire_fixed_wing": s_fire_fixed_wing,
    "fire_rotary": s_fire_rotary,
    "ambient": s_ambient,
}


if __name__ == "__main__":
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out_dir, exist_ok=True)
    only = sys.argv[2:] or list(SOUNDS)
    for name in only:
        st = SOUNDS[name]()
        write(os.path.join(out_dir, name + ".wav"), st)
        print(f"{name:18s} {st.shape[1] / SR:5.2f}s")
