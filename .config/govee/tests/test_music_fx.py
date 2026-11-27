#!/usr/bin/env python3
"""Music effects (MusicFX + the music styles) in alchemos-govee, offline: no strip, no cava, no network.

A synthetic song at 30 cava frames / s: a quiet verse with kicks and hi-hats, a loud drop at 10 s, 3 s of silence,
a 1 s cava stall, NaN / out-of-range bars, then music again. Checks: every frame is 15 finite colours in 0-255;
ripples never closer than 0.18 s or more than 3 alive; no more than ~5.5 brightness flashes a second; a surge on the
drop and never two within 6 s; heat higher in the drop than the verse; silence and stalls spawn nothing and leave
the base frame untouched; reset clears everything; accent colours that would vanish are swapped; spectrum style is
the bars only; pulse and reactive frames stay valid; feed + render from two threads don't crash.
Run: python3 tests/test_music_fx.py   (exit 1 on any failure)"""
import importlib.machinery
import importlib.util
import math
import os
import random
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
os.environ["ALCHEMOS_GOVEE_DIR"] = tempfile.mkdtemp()        # never touch the live config
os.environ.setdefault("XDG_RUNTIME_DIR", tempfile.mkdtemp())
loader = importlib.machinery.SourceFileLoader("govee", str(HERE.parent / "alchemos-govee.py"))
spec = importlib.util.spec_from_loader("govee", loader)
G = importlib.util.module_from_spec(spec)
loader.exec_module(G)

FAILS = []
N, FPS = 15, 30
P, A = (0, 220, 255), (255, 138, 0)       # STARK-style cyan + orange


def check(name, ok, detail=""):
    if not ok:
        FAILS.append(name)
        print(f"FAIL {name} {detail}")


def song(seed=1):
    """(t, bars) at 30 fps for 32 s. None bars = a stall (no frame)."""
    rnd = random.Random(seed)
    out = []
    for f in range(32 * FPS):
        t = f / FPS
        if 25.0 <= t < 26.0:                  # cava stalled
            continue
        if 20.0 <= t < 23.0:                  # silence
            out.append((t, [0.0] * N))
            continue
        loud = 1.0 if 10.0 <= t < 20.0 or t >= 26.0 else 0.35
        beat = (t * 2) % 1.0                  # 120 bpm
        kick = max(0.0, 1 - beat * 6)
        hat = max(0.0, 1 - ((t * 4 + 0.5) % 1.0) * 8)
        bars = []
        for i in range(N):
            pos = i / (N - 1)
            v = 0.15 + 0.1 * rnd.random()
            v += kick * (1 - pos) ** 2 * 0.9
            v += hat * pos ** 3 * 0.8
            bars.append(v * loud)
        if 27.0 <= t < 27.2:                  # junk frames
            bars[3], bars[7] = float("nan"), 4.0
        out.append((t, bars))
    return out


def luma(c):
    return (0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255


def run_fx(seed=1):
    fx = G.MusicFX(N, seed=seed)
    base = [G.scale(P, 0.5)] * N
    frames, ripple_times, surge_times, heat = [], [], [], {}
    for t, bars in song(seed):
        nr, ns = len(fx.ripples), len(fx.surges)
        before = (fx.last_ripple, fx.last_surge)
        fx.feed(bars, t)
        if fx.last_ripple != before[0]:
            ripple_times.append(t)
        if fx.last_surge != before[1]:
            surge_times.append(t)
        f = fx.render(base, P, A, t)
        frames.append((t, f))
        heat[round(t, 2)] = fx.heat
        check("ripples ≤ 3", len(fx.ripples) <= 3, f"{len(fx.ripples)} at {t:.2f}")
    return fx, frames, ripple_times, surge_times, heat


fx, frames, ripples, surges, heat = run_fx()

# 1. every frame valid
bad = [t for t, f in frames if len(f) != N or any(not (0 <= x <= 255) or x != x for c in f for x in c)]
check("frames valid", not bad, f"first bad at {bad[:1]}")

# 2. ripple spacing
gaps = [b - a for a, b in zip(ripples, ripples[1:])]
check("ripples spawned", len(ripples) > 20, f"only {len(ripples)}")
check("ripple gap ≥ 0.18 s", not gaps or min(gaps) >= 0.18 - 1e-9, f"min {min(gaps) if gaps else None}")

# 3. strobe guard: rises of whole-strip brightness > 0.15 in one frame, per second
avg = [(t, sum(luma(c) for c in f) / N) for t, f in frames]
rises = [t for (t0, a0), (t, a) in zip(avg, avg[1:]) if a - a0 > 0.15]
worst = max((sum(1 for r in rises if s <= r < s + 1) for s in range(32)), default=0)
check("≤ 5.5 big flashes / s", worst <= 5, f"worst second had {worst}")

seg_worst = 0
for i in range(N):
    lum = [(t, luma(f[i])) for t, f in frames]
    up = [t for (t0, a0), (t, a) in zip(lum, lum[1:]) if a - a0 > 0.25]
    seg_worst = max([seg_worst] + [sum(1 for r in up if s <= r < s + 1) for s in range(32)])
check("≤ 6 big jumps / s on any segment", seg_worst <= 6, f"worst {seg_worst}")
sparks = 0
fxs = G.MusicFX(N, seed=1)
for t, bars in song(1):
    ls = fxs.last_spark
    fxs.feed(bars, t)
    sparks += fxs.last_spark != ls
check("hi-hats spark", sparks > 20, f"only {sparks}")

# 4. surges: at least one on the drop, never two within 6 s, none in the quiet verse's first 4 s (warm-up)
check("surge on the drop", any(10.0 <= s < 12.0 for s in surges), f"surges {surges}")
check("surges ≥ 6 s apart", all(b - a >= 6.0 for a, b in zip(surges, surges[1:])), f"surges {surges}")
check("no surge in warm-up", all(s >= 4.0 for s in surges), f"surges {surges}")

# 5. heat: louder in the drop than the verse
verse = sum(v for t, v in heat.items() if 5 <= t < 10) / sum(1 for t in heat if 5 <= t < 10)
drop = sum(v for t, v in heat.items() if 10.5 <= t < 14) / sum(1 for t in heat if 10.5 <= t < 14)
check("heat rises in the drop", drop > verse + 0.1, f"verse {verse:.2f} drop {drop:.2f}")
check("heat bounded", all(0 <= v <= 1 for v in heat.values()))

# 6. silence: nothing new spawns; after the effects' lifetimes the base passes through unchanged
check("no ripple in silence", not any(20.2 <= r < 23.0 for r in ripples), f"{[r for r in ripples if 20 <= r < 23]}")
quiet = [f for t, f in frames if 21.5 <= t < 23.0]
base = [G.scale(P, 0.5)] * N
diff = max(abs(x - y) for f in quiet for c, b in zip(f, base) for x, y in zip(c, b))
check("silence leaves the base (heat fades)", diff < 12, f"max channel diff {diff:.1f}")

# 7. stall: the first frame after the stall spawns nothing
check("no spawn right after a stall", not any(26.0 <= r < 26.04 for r in ripples))

# 8. reset clears everything
fx.reset()
check("reset", not fx.live() and fx.render(base, P, A, 40.0) == [tuple(float(x) for x in c) for c in base])

# 9. accent colours that would vanish
check("near-black accent → primary-based", math.dist(G.fx_accent(P, (10, 10, 10)), P) >= 70)
check("accent ≈ primary → whitened", math.dist(G.fx_accent(P, (5, 215, 250)), P) >= 70)
check("normal accent kept", G.fx_accent(P, A) == A)

# 10. strength 0 = base untouched even mid-ripple
fx2 = G.MusicFX(N, seed=3)
for t, bars in song(3)[:400]:
    fx2.feed(bars, t)
mid = song(3)[399][0]
check("strength 0 = no effect", fx2.render(base, P, A, mid, strength=0.0) == [tuple(float(x) for x in c) for c in base])


# 11. the daemon's styles, on a Daemon shell (no strip, no network)
class FakeStrip:
    stream = True


def shell(style, n=N):
    d = object.__new__(G.Daemon)
    d.cfg = dict(G.DEFAULTS, music_style=style)
    d.theme = {"primary": "#00dcff", "accent": "#ff8a00"}
    d.nseg, d.strip = n, FakeStrip()
    d.level = d.flash = 0.0
    d.bars, d.seg_lvl, d.last_frame = [], [0.0] * n, time.monotonic()
    d.fx = G.MusicFX(n, seed=5)
    return d


now0 = time.monotonic()
for style in G.MUSIC_STYLES:
    d = shell(style)
    for k, (t, bars) in enumerate(song(5)[300:420]):
        d.bars, d.last_frame, d.level, d.flash = bars, time.monotonic(), min(1.0, sum(bars[:3]) / 3), 0.5 * (k % 15 == 0)
        d.fx.feed(bars, now0 + t)
        f = d.spectrum()
        ok = len(f) == N and all(0 <= x <= 255 and x == x for c in f for x in c)
        if not ok:
            break
    check(f"style {style} frames valid", ok)

d = shell("spectrum")
d.bars, d.last_frame = song(5)[330][1], time.monotonic()
d.fx.ripples = [(time.monotonic(), 1.0)]           # a live ripple must not show in spectrum style
lv = list(d.seg_lvl)
a = d.spectrum()
d.seg_lvl = lv
check("spectrum style = bars only", a == d.bars_frame(*G.theme_colors(d.theme, d.cfg)))
check("bad style falls back", shell("disco").music_style() == "reactive")

# 12. two threads: cava feeding at 30 fps while the loop renders at 30 fps
fx3, errs, stop = G.MusicFX(N), [], threading.Event()
data = song(7)


def feeder():
    try:
        i = 0
        while not stop.is_set():
            fx3.feed(data[i % len(data)][1], time.monotonic())
            i += 1
            time.sleep(0.002)
    except Exception as e:                   # noqa: BLE001
        errs.append(e)


th = threading.Thread(target=feeder)
th.start()
t_end = time.monotonic() + 1.0
try:
    while time.monotonic() < t_end:
        fx3.render(base, P, A, time.monotonic())
except Exception as e:                       # noqa: BLE001
    errs.append(e)
stop.set()
th.join()
check("threads", not errs, repr(errs[:1]))

if FAILS:
    print(f"FAILED {len(FAILS)}")
    sys.exit(1)
print("all music fx checks passed")
