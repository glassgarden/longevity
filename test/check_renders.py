# usage: check_renders.py <dir>: asserts on the NRT renders made by run_tests.sh (see render.scd).
# Each wav is L, R, and the left input (the dry source). Transfer functions are measured on the
# noise renders (cross-spectrum / input spectrum, 1..4 s) and compared with the knob laws, which
# are copied here a third time (Engine_Longevity.sc, lib/longevity_engine.lua): keep them in step.
import sys, math, numpy as np, soundfile as sf
D = sys.argv[1]
SR = 48000
fails = 0

def check(what, ok):
    global fails
    print(('OK   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1

def load(n):
    x, sr = sf.read(f'{D}/{n}.wav')
    assert sr == SR
    assert not np.isnan(x).any(), n + ': NaN'
    return x

def H(n, ch=0):
    """|H| in dB at the FFT bins, output channel ch against the left input"""
    a = load(n)[SR:4 * SR]
    i, o = a[:, 2], a[:, ch]
    m = 8192; w = np.hanning(m); sxy = 0; sxx = 0
    for s in range(0, len(i) - m, m // 2):
        X = np.fft.rfft(i[s:s + m] * w); Y = np.fft.rfft(o[s:s + m] * w)
        sxy = sxy + Y * np.conj(X); sxx = sxx + (X * np.conj(X)).real
    f = np.fft.rfftfreq(m, 1 / SR)
    h = 20 * np.log10(np.abs(sxy / sxx) + 1e-12)
    return lambda hz: float(np.interp(hz, f, h))

# the knob laws
def freq_hz(k): return 8 * 750 ** math.sqrt(k)
def damping(k, hz=1000):
    g = min(800 / (2 * math.pi * hz), 0.15)
    return 2 * max(0, 1 - k / 0.8) ** (math.log(0.2) / math.log(0.375)) - g * max(0, (k - 0.8) / 0.2)
def gain_w(k): return 0.4 * ((2 * k) ** 2 if k < 0.5 else 10 ** ((k - 0.5) * 36 / 20))
def tilt_ab(k): return min(1, 2 * (1 - k)) ** 2, min(1, 2 * k) ** 2
def model_db(f, fc, q, gain, tilt):
    om = math.tan(math.pi * f / SR) / math.tan(math.pi * fc / SR)
    a, b = tilt_ab(tilt); w = gain_w(gain); d = damping(q, fc)
    num = complex(a - b * om * om, w * om); den = complex(1 - om * om, d * om)
    return 20 * math.log10(abs(num / den) + 1e-12)

def rms(n, t0, t1, ch=slice(0, 2)):
    x = load(n)
    return np.sqrt((x[int(t0 * SR):int(t1 * SR), ch] ** 2).mean(0))

def corr(n, t0, t1):
    s = load(n)[int(t0 * SR):int(t1 * SR)]
    return np.corrcoef(s[:, 0], s[:, 1])[0, 1]

def pitch(n, t0, t1):
    s = load(n)[int(t0 * SR):int(t1 * SR), 0]
    m = np.abs(np.fft.rfft(s * np.hanning(len(s)), 8 * len(s)))
    return np.fft.rfftfreq(8 * len(s), 1 / SR)[m.argmax()]

FC = freq_hz(0.532)
check(f"FREQ 0.532 is 1 kHz ({FC:.1f} Hz); 2 o'clock is 2 kHz ({freq_hz(0.7):.0f} Hz)", abs(FC - 1000) < 2 and abs(freq_hz(0.7) - 2000) < 60)

# the measured responses against the model, at the spec sheet's six example settings and a few more
SETTINGS = {  # name: q, gain, tilt
    'flat': (0.5, 0.5, 0.5), 'spec1': (0, 0, 0), 'spec2': (0.5, 0, 0.8), 'spec3': (0.5, 0, 0),
    'spec4': (0, 0, 0.5), 'spec5': (0.72, 0.5, 0), 'spec6': (0.58, 0.2, 0.4), 'boost': (0.5, 1, 0.5),
    'hp': (0.35, 0, 1),
}
PROBE = [30, 100, 300, 600, 900, 1000, 1100, 1500, 3000, 6000, 12000]
for n, (q, g, t) in SETTINGS.items():
    h = H(n)
    err = max(abs(h(f) - model_db(f, FC, q, g, t)) for f in PROBE if model_db(f, FC, q, g, t) > -40)
    check(f"{n}: measured response matches the knob laws (worst {err:.2f} dB)", err < 0.75)

h = H('flat')
check(f"all at noon is flat: {min(h(f) for f in PROBE):+.2f}..{max(h(f) for f in PROBE):+.2f} dB",
      max(abs(h(f)) for f in PROBE) < 0.3)
h = H('spec2')
check(f"spec 2 (tilt 3 o'clock): lows {h(100) - h(10000):+.1f} dB under the highs (sheet: about -15)", -19 < h(100) - h(10000) < -12)
h = H('spec4')
check(f"spec 4 (GAIN CCW): a notch at FREQ, {h(1000):.0f} dB", h(1000) < -30 and h(100) > -1 and h(10000) > -1)
h = H('spec5')
check(f"spec 5 (Q 0.72): a {h(1000):+.1f} dB peak, then 6 dB/oct ({h(10000) - h(5000):+.1f} dB 5k -> 10k)",
      h(1000) > 22 and -9 < h(10000) - h(5000) < -4)
h = H('spec3')
# (an octave below Nyquist the bilinear low pass is steeper still: its zero is at 24 kHz)
check(f"spec 3 (GAIN CCW, TILT CCW): a low pass at 12 dB/oct ({h(6000) - h(3000):+.1f} dB 3k -> 6k)", -13.5 < h(6000) - h(3000) < -10.5)
h = H('boost')
check(f"GAIN CW at Q noon: {h(1000):+.1f} dB at FREQ", 17.4 < h(1000) < 18.6)
h, hr = H('flat'), H('pad')
check(f"pad input stage: {hr(1000) - h(1000):+.2f} dB", abs(hr(1000) - h(1000) + 6) < 0.3)

# self-oscillation: from silence, at FREQ, steady, V/oct
for n, want in (('sings', FC), ('sings_lo', freq_hz(0.25))):
    p = pitch(n, 2, 4); r = rms(n, 2, 4)[0]
    env = [rms(n, t, t + 0.1)[0] for t in np.arange(1.5, 3.9, 0.1)]
    check(f"{n}: sings on its own at {p:.1f} Hz (FREQ {want:.1f}), rms {r:.3f}, steady {min(env) / max(env):.3f}",
          abs(p / want - 1) < 0.005 and r > 0.1 and min(env) / max(env) > 0.97)
p1, p2 = pitch('voct', 1, 2), pitch('voct', 2.5, 4)
check(f"v/oct: +1 V doubles the pitch, {p1:.1f} -> {p2:.1f} Hz ({p2 / p1:.4f})", abs(p2 / p1 - 2) < 0.01)
check(f"singing with GAIN CCW falls into its own notch: rms {rms('sings_notch', 1, 4)[0]:.5f}", rms('sings_notch', 1, 4)[0] < 1e-3)
x = load('loud')
check(f"loud input at Q 0.79, GAIN CW: peak {np.abs(x[:, :2]).max():.2f} under the zener's 1.25", np.abs(x[:, :2]).max() <= 1.25)

# routing, bypass, hiss
check(f"mono: identical sides (corr {corr('mono', 1, 4):.4f})", corr('mono', 1, 4) > 0.9999)
r = rms('stereo', 1, 4)
check(f"stereo: a left input stays left (rms {r.round(4)})", r[1] < 1e-4 and r[0] > 0.01)
r = rms('mw', 1, 4)
check(f"mono > stereo with spread: both sides, not identical (rms {r.round(4)}, corr {corr('mw', 1, 4):.3f})",
      r[1] > 0.5 * r[0] and corr('mw', 1, 4) < 0.999)
x = load('byp'); s = x[int(2.5 * SR):4 * SR]
check(f"true bypass: the singing stops, the output is the input (max diff {np.abs(s[:, 0] - s[:, 2]).max():.5f})",
      np.abs(s[:, 0] - s[:, 2]).max() < 1e-3)
hi, lo = rms('hiss', 1, 4)[0], rms('hiss_lo', 1, 4)[0]
check(f"hiss past 2 kHz: {20 * np.log10(hi):.0f} dBFS at 6 kHz, {20 * np.log10(lo + 1e-9):.0f} dBFS at 1 kHz", hi > 3e-4 and lo < 1e-4)

print('RENDER CHECKS ' + ('PASSED' if fails == 0 else f'FAILED: {fails}'))
sys.exit(1 if fails else 0)
