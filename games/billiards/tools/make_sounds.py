"""Synthesise every billiards sound into ../audio/*.wav.

    python tools/make_sounds.py            (needs numpy + scipy)

Nothing is sampled, so there is nothing to licence. The sounds are built from
the physics of the contact rather than from tones that happen to be "clicky":

* Ball on ball. A phenolic ball is so stiff that its own ringing is up near
  20 kHz, out of hearing. What you hear is the air being shoved by two spheres
  that change speed within about 0.2 ms (the Hertz contact time). Koss and
  Alfredson's result for an accelerating sphere gives the shape of that pulse:
  a heavily damped wiggle near c / (2 pi a), about 1.9 kHz for a 57 mm ball.
  A harder hit is a SHORTER contact (time ~ speed^-1/5), so it is brighter. It
  is not higher pitched, which is why there are velocity layers here instead of
  one click played faster.
* Cue on ball. A leather tip stays in contact for 1-2 ms, so the ball barely
  clicks; the sound is the maple shaft knocking.
* Ball on cushion. Rubber holds the ball for several ms: no click at all, a soft
  thump into the rail timber.
* Pocket. Leather thud, then the ball settling against the others in the net.

The room (wood panelling, a rug, heavy curtains) is baked into each file. Web
exports play sounds as samples, which bypass Godot's bus reverb, so a room added
on the mixer would only ever be heard on the desktop.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio")
rng = np.random.default_rng(51703)

AIR = 343.0            # m/s
BALL_A = 0.0286        # m, radius of a real ball


# ------------------------------------------------------------------ tools ---
def axis(dur):
    return np.arange(int(dur * SR)) / SR


def lowpass(x, fc, order=2):
    return signal.sosfilt(signal.butter(order, fc, "low", fs=SR, output="sos"), x)


def highpass(x, fc, order=2):
    return signal.sosfilt(signal.butter(order, fc, "high", fs=SR, output="sos"), x)


def band(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, hi], "band", fs=SR, output="sos"), x)


def modes(dur, table, jitter=0.02):
    """Struck timber or metal: (Hz, decay s, level) per mode."""
    t = axis(dur)
    out = np.zeros_like(t)
    for f, d, a in table:
        f *= 1 + rng.uniform(-jitter, jitter)
        out += a * np.sin(2 * np.pi * f * t) * np.exp(-t / d)
    return out


def pulse(width_s):
    """The contact force: Hertz gives a sin^1.5 bump."""
    n = max(3, int(round(width_s * SR)))
    p = np.sin(np.pi * (np.arange(n) + 0.5) / n) ** 1.5
    return p / p.sum()


def place(out, x, at, gain=1.0):
    i = int(at * SR)
    m = min(len(x), len(out) - i)
    if m > 0:
        out[i:i + m] += x[:m] * gain


def room(x, wet=0.16, decay=0.34):
    """Panelled room: a few early bounces, then a short dark tail."""
    n = int(decay * 1.5 * SR)
    t = np.arange(n) / SR
    tail = np.random.default_rng(7).standard_normal(n) * np.exp(-t * 6.9 / decay)
    # the highs die first: cross-fade from a bright early tail to a dull late one
    k = np.exp(-t / 0.05)
    ir = lowpass(tail, 5200) * k + lowpass(tail, 1500) * (1 - k)
    ir[: int(0.006 * SR)] = 0
    ir /= np.sqrt(np.sum(ir ** 2))
    for ms, g in ((4.1, 0.30), (7.3, 0.22), (11.9, 0.17), (16.4, 0.12)):
        ir[int(ms * SR / 1000)] += g * 2.2
    wet_sig = signal.fftconvolve(x, ir)
    out = np.zeros(len(x) + n)
    out[: len(x)] += x
    out[: len(wet_sig)] += wet_sig[: len(out)] * wet
    return out


def finish(x, fout=0.04):
    x = x.copy()
    n = int(fout * SR)
    x[-n:] *= np.linspace(1, 0, n) ** 2
    # trim the silence past -66 dB
    idx = np.where(np.abs(x) > np.abs(x).max() * 5e-4)[0]
    x = x[: idx[-1] + 1]
    k = min(n, len(x) // 4)
    x[-k:] *= np.linspace(1, 0, k)
    return x


def save(name, x, peak=0.9):
    os.makedirs(OUT, exist_ok=True)
    x = np.asarray(x, float)
    x = x / (np.abs(x).max() + 1e-9) * peak
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("  %-14s %5.2fs" % (name, len(x) / SR))


# ------------------------------------------------------------ ball on ball ---
def sphere_click(contact_s, a=BALL_A):
    """Pressure from a sphere that is accelerated by one contact pulse."""
    t = axis(0.012)
    k = AIR / a
    h = np.exp(-k * t) * (np.cos(k * t) - np.sin(k * t))     # Koss & Alfredson
    x = signal.fftconvolve(h, pulse(contact_s))[: len(t)]
    return np.diff(x, prepend=0.0) * 0.55 + x * 0.45


# contact time, how much of the hit reaches the slate, and the overtone "tick"
LAYERS = {"soft": (0.00042, 0.13, 0.12), "mid": (0.00027, 0.10, 0.26), "hard": (0.00018, 0.08, 0.42)}


def ball_click(layer):
    contact, slate, tick = LAYERS[layer]
    dur = 0.12
    x = np.zeros(int(dur * SR))
    c = sphere_click(contact * rng.uniform(0.92, 1.08))
    place(x, c / np.abs(c).max(), 0.0)
    # the second ball's pulse reaches you a hair later than the first's
    place(x, c / np.abs(c).max(), rng.uniform(0.00008, 0.00017), -0.45)
    # the same pulse reflected off the slate and cloth between the balls
    place(x, lowpass(c / np.abs(c).max(), 5000), 0.00034, 0.35)
    # phenolic's dry, very short top end
    n = int(0.004 * SR)
    grit = band(rng.standard_normal(n), 4200, 11000) * np.exp(-np.arange(n) / SR / 0.0007)
    place(x, grit / np.abs(grit).max(), 0.0, tick)
    # the knock the balls pass to the slate and the frame under it
    body = modes(dur, [(410, 0.010, 1.0), (735, 0.007, 0.8), (1180, 0.005, 0.5)], 0.05)
    place(x, signal.fftconvolve(body, pulse(0.0006))[: len(body)], 0.0002, slate)
    return finish(highpass(room(x, 0.12), 260))


# -------------------------------------------------------------- cue on ball --
def cue_strike(layer):
    contact, level = {"soft": (0.0014, 0.35), "mid": (0.0010, 0.6), "hard": (0.0007, 1.0)}[layer]
    dur = 0.22
    # shaft: bending modes low down, the lengthwise mode of 1.47 m of maple at ~1.5 kHz
    shaft = modes(dur, [(212, 0.022, 0.25), (430, 0.018, 0.7), (760, 0.015, 1.3), (1120, 0.012, 1.5),
                        (1530, 0.014, 2.4), (3060, 0.007, 1.6)], 0.03)
    x = signal.fftconvolve(shaft, pulse(contact))[: len(shaft)]
    x /= np.abs(x).max()
    c = sphere_click(contact * 0.45)
    place(x, c / np.abs(c).max(), 0.0, 0.30 + 0.35 * level)
    # leather and chalk giving way
    n = int(0.02 * SR)
    chalk = band(rng.standard_normal(n), 1800, 6500) * np.exp(-np.arange(n) / SR / 0.0028)
    place(x, chalk / np.abs(chalk).max(), 0.0, 0.10 + 0.12 * level)
    return finish(room(x, 0.15))


# ------------------------------------------------------------------ cushion --
def cushion(layer):
    contact = {"soft": 0.0040, "hard": 0.0026}[layer]
    dur = 0.35
    # the rail is 25 mm of hardwood bolted to slate: short, boxy, nothing above 1 kHz
    rail = modes(dur, [(104, 0.034, 0.45), (186, 0.032, 1.0), (278, 0.026, 1.2), (430, 0.018, 1.1),
                       (660, 0.011, 0.8)], 0.05)
    x = signal.fftconvolve(rail, pulse(contact))[: len(rail)]
    x /= np.abs(x).max()
    n = int(0.05 * SR)
    cloth = band(rng.standard_normal(n), 350, 2600) * np.exp(-np.arange(n) / SR / 0.007)
    cloth *= np.clip(np.arange(n) / (0.002 * SR), 0, 1)
    place(x, cloth / np.abs(cloth).max(), 0.0, 0.30 if layer == "hard" else 0.20)
    return finish(room(x, 0.12))


# ------------------------------------------------------------------- pocket --
def pocket(k):
    dur = 0.95
    x = np.zeros(int(dur * SR))
    # into the leather
    m = 0.4
    thud = modes(m, [(128, 0.042, 0.6), (222, 0.034, 1.0), (350, 0.024, 1.0), (560, 0.014, 0.7)], 0.06)
    place(x, signal.fftconvolve(thud, pulse(0.0024))[: len(thud)] * 1.0, 0.0)
    n = int(0.09 * SR)
    slap = band(rng.standard_normal(n), 300, 1900) * np.exp(-np.arange(n) / SR / 0.016)
    place(x, slap / np.abs(slap).max(), 0.0, 0.45)
    # drops into the net and settles on whatever is already there
    at, g = rng.uniform(0.085, 0.12), 0.5
    for _ in range(int(rng.integers(3, 5))):
        c = sphere_click(0.0004)
        place(x, lowpass(c / np.abs(c).max(), 4200), at, g * 0.7)
        knock = modes(0.15, [(240, 0.022, 0.8), (520, 0.012, 0.6)], 0.08)
        place(x, signal.fftconvolve(knock, pulse(0.002))[: len(knock)], at, g)
        at += rng.uniform(0.045, 0.10)
        g *= rng.uniform(0.42, 0.6)
    n = int(0.35 * SR)
    creak = band(rng.standard_normal(n), 500, 2200) * np.hanning(n)     # netting taking the weight
    place(x, creak / np.abs(creak).max(), 0.10, 0.05)
    return finish(room(x, 0.16))


# --------------------------------------------------------------------- roll --
def periodic_noise(n, lo, hi, tilt):
    f = np.fft.rfftfreq(n, 1 / SR)
    edge = 1 / (1 + (lo / np.maximum(f, 1)) ** 4) / (1 + (f / hi) ** 6)
    mag = np.maximum(f, 1.0) ** (tilt / 2) * edge
    x = np.fft.irfft(mag * np.exp(1j * rng.uniform(0, 2 * np.pi, f.size)), n)
    return x / np.abs(x).max()


def roll_loop(dur=4.0):
    """A ball on worsted cloth: a hush with a little weight under it. No tone."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    hush = periodic_noise(n, 180, 1500, -1.1)
    weight = periodic_noise(n, 70, 260, -0.6) * 0.45
    drift = 1 + 0.10 * np.sin(2 * np.pi * t * 0.75) + 0.07 * np.sin(2 * np.pi * t * 1.75 + 1)
    return (hush + weight) * drift


def rack():
    """Fifteen balls gathered and squared up in the triangle."""
    dur = 1.5
    x = np.zeros(int(dur * SR))
    for _ in range(26):
        at = rng.beta(1.6, 2.2) * 1.0
        c = sphere_click(0.00034 * rng.uniform(0.9, 1.3))
        place(x, c / np.abs(c).max(), at, rng.uniform(0.12, 0.6) * (1 - 0.5 * at))
    n = int(0.9 * SR)
    slide = band(rng.standard_normal(n), 250, 1400) * np.hanning(n)
    place(x, slide / np.abs(slide).max(), 0.05, 0.12)
    frame = modes(0.3, [(310, 0.022, 1.0), (610, 0.015, 0.6), (980, 0.009, 0.3)])
    place(x, signal.fftconvolve(frame, pulse(0.0012))[: len(frame)], 1.12, 0.5)
    return finish(room(x, 0.16))


def ball_set():
    """The cue ball put down on the cloth."""
    x = np.zeros(int(0.2 * SR))
    tap = modes(0.2, [(170, 0.018, 0.7), (380, 0.012, 1.0), (760, 0.007, 0.8)])
    place(x, signal.fftconvolve(tap, pulse(0.0012))[: len(tap)], 0.0)
    return finish(room(x, 0.12))


# ---------------------------------------------------------------- the room ---
def ambience(dur=24.0):
    """Wind at the windows, a log fire, a longcase clock. Loops exactly."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    wind = periodic_noise(n, 140, 620, -1.4)
    wind *= 0.35 + 0.65 * (0.5 + 0.5 * np.sin(2 * np.pi * t / 12 + 0.6)) ** 2
    fire = periodic_noise(n, 90, 420, -1.2) * (0.8 + 0.2 * np.sin(2 * np.pi * t * 0.5))
    x = wind * 0.34 + fire * 0.30
    for _ in range(170):                                # crackle: sparse, uneven, clustered
        at = rng.uniform(0, dur - 0.2)
        for _ in range(int(rng.integers(1, 5))):
            m = int(rng.uniform(0.002, 0.011) * SR)
            snap = band(rng.standard_normal(m + 64), 900, 7000)[64:] * np.exp(-np.arange(m) / SR / 0.0016)
            place(x, snap, at, rng.uniform(0.02, 0.13) * rng.random())
            at = min(at + rng.exponential(0.03), dur - 0.05)
    for k in range(int(dur)):                           # tick ... tock
        f = 1.0 if k % 2 else 0.86
        tick = modes(0.06, [(1750 * f, 0.004, 1.0), (2900 * f, 0.0025, 0.6), (620 * f, 0.008, 0.6)], 0)
        place(x, tick, k + 0.4, 0.030)
    return x


def replay():
    """A low swell for the slow-motion replay, with something to hear on small speakers."""
    t = axis(2.4)
    e = np.sin(np.pi * np.clip(t / 2.4, 0, 1)) ** 1.5
    x = np.sin(2 * np.pi * 55 * t) * 0.3 + np.sin(2 * np.pi * 110.4 * t) * 0.35 + np.sin(2 * np.pi * 164.6 * t) * 0.22
    air = band(rng.standard_normal(len(t)), 250, 900)
    return finish((x + air / np.abs(air).max() * 0.10) * e, 0.2)


def ui_tap():
    x = modes(0.09, [(900, 0.010, 1.0), (1850, 0.006, 0.5)], 0)
    return finish(room(signal.fftconvolve(x, pulse(0.0008))[: len(x)], 0.10))


if __name__ == "__main__":
    print("writing", os.path.normpath(OUT))
    for layer, peak in (("soft", 0.8), ("mid", 0.88), ("hard", 0.95)):
        for k in range(1, 5):
            save("click_%s_%d" % (layer, k), ball_click(layer), peak)
        for k in range(1, 3):
            save("cue_%s_%d" % (layer, k), cue_strike(layer), peak)
    for layer in ("soft", "hard"):
        for k in range(1, 4):
            save("cushion_%s_%d" % (layer, k), cushion(layer))
    for k in range(1, 4):
        save("pocket_%d" % k, pocket(k))
    save("roll_loop", roll_loop(), 0.7)
    save("rack", rack(), 0.8)
    save("ball_set", ball_set(), 0.7)
    save("ambience_loop", ambience(), 0.6)
    save("replay", replay(), 0.7)
    save("ui_tap", ui_tap(), 0.6)
