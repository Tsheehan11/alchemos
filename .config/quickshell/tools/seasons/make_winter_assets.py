"""Make WINTER's generated assets (python3 -I make_winter_assets.py): the ambient flake tiles
(seasons/winter/assets/flakes-*.png, 512 px, seamless) and the soft snowfall sound
(seasons/winter/sounds/snow-soft.wav). Standard library only; the same files every run."""
import math
import random
import struct
import wave
import zlib
from pathlib import Path

PACK = Path(__file__).resolve().parents[2] / "seasons" / "winter"


def png(path, w, h, px):
    raw = b"".join(b"\x00" + bytes(px[y * w * 4:(y + 1) * w * 4]) for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)

    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def tile(name, n, r0, r1, a0, a1, seed):
    W = 512
    rnd = random.Random(seed)
    px = bytearray(W * W * 4)
    for _ in range(n):
        cx, cy, r, a = rnd.uniform(0, W), rnd.uniform(0, W), rnd.uniform(r0, r1), rnd.uniform(a0, a1)
        R = int(r + 2)
        for dy in range(-R, R + 1):
            for dx in range(-R, R + 1):
                d = math.hypot(dx + (cx % 1) - 0.5, dy + (cy % 1) - 0.5)
                v = max(0.0, min(1.0, (r + 0.6 - d) / 1.2)) * a
                if v <= 0:
                    continue
                x, y = (int(cx) + dx) % W, (int(cy) + dy) % W
                i = (y * W + x) * 4
                na = 1 - (1 - px[i + 3] / 255) * (1 - v)
                px[i:i + 3] = b"\xff\xff\xff"
                px[i + 3] = int(na * 255 + 0.5)
    png(PACK / "assets" / name, W, W, px)


def sound():
    # 1.4 s of soft, low-passed noise with a slow swell and fade: a quiet whoosh of snow
    rate, n = 44100, int(44100 * 1.4)
    rnd = random.Random(7)
    out, lp1, lp2 = [], 0.0, 0.0
    for i in range(n):
        t = i / n
        env = math.sin(math.pi * min(1.0, t * 1.6)) ** 2 if t < 0.62 else math.exp(-(t - 0.31) * 6)
        lp1 += (rnd.uniform(-1, 1) - lp1) * 0.06
        lp2 += (lp1 - lp2) * 0.08
        out.append(int(max(-1.0, min(1.0, lp2 * 4.0 * env)) * 9000))
    with wave.open(str(PACK / "sounds" / "snow-soft.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(struct.pack("<" + "h" * n, *out))


if __name__ == "__main__":
    (PACK / "assets").mkdir(parents=True, exist_ok=True)
    (PACK / "sounds").mkdir(parents=True, exist_ok=True)
    tile("flakes-far.png", 70, 0.7, 1.1, 0.35, 0.6, 1)
    tile("flakes-mid.png", 38, 1.1, 1.7, 0.5, 0.8, 2)
    tile("flakes-near.png", 14, 1.8, 2.8, 0.55, 0.85, 3)
    sound()
    print("winter assets written to", PACK)
