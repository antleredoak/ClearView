# SPDX-License-Identifier: MIT
"""Draws ClearView's images from scratch (no game art, no other work).

  Media/ClearView.tga   the icon: addon list, minimap button, settings window
                        (64 x 64, uncompressed 32-bit TGA, bottom-left origin, BGRA)

The icon, "Window in the Mist", is painted in the style of the game's own icons: a brass window, cleared through
swirling mist, onto a moonlit vale (clouds, stars, a moon and its path on a lake between dark ridges). Dark at the
edges, with the bevelled edge the game's icons have. It is drawn at 1024 px and scaled down.

Everything random comes from fixed seeds, so the file is reproduced byte for byte with the versions pinned in
tests/requirements.txt.

Usage:  python3 make_textures.py [--check] [--png <file>]
          writes Media/ClearView.tga next to this tests folder;
          --check compares instead of writing (exit 1 if the shipped file differs);
          --png also writes the 512 px logo (docs/logo.png: README, GitHub, CurseForge)
"""
import argparse, sys, pathlib
import numpy as np
from PIL import Image, ImageFilter

S = 1024  # drawing size
HERE = pathlib.Path(__file__).resolve().parent
MEDIA = HERE.parent / "Media"

Y, X = np.mgrid[0:S, 0:S].astype(np.float32)
X = (X + 0.5) / S
Y = (Y + 0.5) / S

# ---------------------------------------------------------------- painting helpers


def rgb(c):
    return np.array(c[:3], dtype=np.float32) / 255.0


def aa(d):
    return np.clip(d * S + 0.5, 0, 1)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def noise(scale, seed):
    """Value noise: a random grid scale x scale, smoothly enlarged."""
    rng = np.random.default_rng(seed)
    small = (rng.random((scale, scale)) * 255).astype(np.uint8)
    return np.asarray(Image.fromarray(small, "L").resize((S, S), Image.BICUBIC), dtype=np.float32) / 255.0


def fbm(seed, base=4, octaves=5, persistence=0.55):
    total, amp, norm = np.zeros((S, S), np.float32), 1.0, 0.0
    for i in range(octaves):
        total += amp * noise(base * (2 ** i), seed + i)
        norm += amp
        amp *= persistence
    return total / norm


def sample(img, x, y):
    """Bilinear sample of a 2D array at normalized coordinates."""
    h, w = img.shape
    fx = np.clip(x * w - 0.5, 0, w - 1.001)
    fy = np.clip(y * h - 0.5, 0, h - 1.001)
    x0, y0 = fx.astype(int), fy.astype(int)
    tx, ty = fx - x0, fy - y0
    a = img[y0, x0] * (1 - tx) + img[y0, x0 + 1] * tx
    b = img[y0 + 1, x0] * (1 - tx) + img[y0 + 1, x0 + 1] * tx
    return a * (1 - ty) + b * ty


def warped(seed, strength=0.12, base=3):
    """Swirling smoke: noise looked up through noise."""
    n1, n2 = fbm(seed, base), fbm(seed + 50, base)
    f = fbm(seed + 100, base + 1)
    return sample(f, X + (n1 - 0.5) * strength * 2, Y + (n2 - 0.5) * strength * 2)


def lerp_color(stops, t):
    out = np.zeros(t.shape + (3,), np.float32)
    ts = [s[0] for s in stops]
    for ch in range(3):
        out[..., ch] = np.interp(t, ts, [s[1][ch] / 255 for s in stops])
    return out


def over(base, color, m, alpha=1.0):
    a = np.clip(m * alpha, 0, 1)[..., None]
    col = color if isinstance(color, np.ndarray) else rgb(color)
    base[:] = base * (1 - a) + col * a
    return base


def add(base, color, m, alpha=1.0):
    col = color if isinstance(color, np.ndarray) else rgb(color)
    base[:] = np.clip(base + col * np.clip(m * alpha, 0, 1)[..., None], 0, 1)
    return base


def circle(cx, cy, r):
    return aa(r - np.sqrt((X - cx) ** 2 + (Y - cy) ** 2))


def dist(cx, cy):
    return np.sqrt((X - cx) ** 2 + (Y - cy) ** 2)


def glow(cx, cy, r, power=2.0):
    return np.clip(1 - dist(cx, cy) / r, 0, 1) ** power


def blur(m, r):
    img = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(r * S))
    return np.asarray(img, dtype=np.float32) / 255


def vignette(img, strength=0.75, inner=0.42):
    d = np.maximum(np.abs(X - 0.5), np.abs(Y - 0.5)) * 0.55 + dist(0.5, 0.5) * 0.45
    v = smooth(inner, 0.72, d)
    img[:] = img * (1 - strength * v[..., None])


def frame_edge(img):
    """The dark bevelled edge many of the game's icons have painted in."""
    e = np.minimum(np.minimum(X, 1 - X), np.minimum(Y, 1 - Y))
    img[:] = img * (1 - 0.55 * smooth(0.035, 0.0, e)[..., None])
    hi = smooth(0.03, 0.012, e) * smooth(0.0, 0.012, e) * np.clip((1.2 - X - Y), 0, 1)
    add(img, (255, 240, 210), hi, 0.10)


def finish(img, seed=1):
    # a painted look: soft brush-like streaks of light and shade, and contrast
    streaks = sample(fbm(seed + 500, 6, 4), X * 0.6 + Y * 0.25, Y * 1.8)
    img[:] = np.clip(img * (0.92 + 0.16 * streaks[..., None]), 0, 1)
    img[:] = np.clip((img - 0.5) * 1.08 + 0.5, 0, 1)
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGB")


# ---------------------------------------------------------------- the icon


def mist_window():
    img = np.zeros((S, S, 3), np.float32)
    mist = warped(21, 0.18, 3)
    img[:] = lerp_color([(0, (18, 26, 40)), (0.45, (60, 78, 100)), (0.75, (130, 150, 170)), (1, (210, 220, 230))], mist)
    cx, cy, R = 0.5, 0.5, 0.345
    # the view: a moonlit vale
    view = np.zeros_like(img)
    view[:] = lerp_color([(0, (10, 20, 60)), (0.45, (40, 70, 140)), (0.62, (120, 150, 200)), (0.66, (250, 200, 140)), (1, (60, 50, 90))], np.clip((Y - (cy - R)) / (2 * R), 0, 1))
    clouds = warped(25, 0.12, 4)
    over(view, (150, 170, 220), smooth(0.55, 0.85, clouds) * np.clip((0.62 - Y) * 4, 0, 1), 0.45)
    rng = np.random.default_rng(3)
    for _ in range(18):
        sx, sy = rng.uniform(cx - R, cx + R), rng.uniform(cy - R, cy - 0.02)
        add(view, (255, 255, 255), glow(sx, sy, rng.uniform(0.004, 0.009), 1.2), 0.9)
    add(view, (255, 240, 200), glow(0.60, 0.36, 0.18, 2.2), 0.65)
    over(view, (255, 248, 225), circle(0.60, 0.36, 0.05))
    xs = (np.arange(S) + 0.5) / S
    def ridge(base, amp, seed, col_top, col_bot, y_lo, y_hi):
        n = np.asarray(Image.fromarray((np.random.default_rng(seed).random((1, 9)) * 255).astype(np.uint8), "L").resize((S, 1), Image.BICUBIC), np.float32)[0] / 255
        line = base - amp * n
        m = aa(Y - line[None, :])
        over(view, lerp_color([(0, col_top), (1, col_bot)], np.clip((Y - y_lo) / (y_hi - y_lo), 0, 1)), m)
    ridge(0.60, 0.10, 3, (70, 80, 130), (40, 45, 90), 0.45, 0.66)
    over(view, lerp_color([(0, (90, 110, 170)), (1, (20, 25, 60))], np.clip((Y - 0.64) / 0.2, 0, 1)), aa(Y - 0.64))
    path = np.clip(1 - np.abs(X - 0.60) / (0.03 + (Y - 0.64) * 0.25), 0, 1) * aa(Y - 0.645)
    add(view, (255, 230, 180), path, 0.5)
    ridge(0.76, 0.16, 8, (24, 26, 56), (10, 10, 26), 0.55, 0.8)
    inside = circle(cx, cy, R)
    over(img, view, inside)
    # the ring: bronze and gold, lit from the top left, with rune notches
    d = dist(cx, cy)
    ring = aa(0.036 - np.abs(d - (R + 0.022)))
    light = np.clip(0.5 - ((X - cx) + (Y - cy)) / (2 * (R + 0.02)) * 0.9, 0, 1)
    groove = smooth(0.006, 0.0, np.abs(np.abs(d - (R + 0.022)) - 0.018))
    metal = lerp_color([(0, (50, 28, 10)), (0.45, (160, 100, 36)), (0.75, (235, 190, 100)), (1, (255, 245, 200))], np.clip(light * 0.95 - groove * 0.35, 0, 1))
    add(img, (0, 0, 0), np.zeros((S, S)), 0)
    over(img, (5, 5, 10), blur(aa(0.045 - np.abs(d - (R + 0.025))), 0.02), 0.6)
    over(img, metal, ring)
    ang = np.arctan2(Y - cy, X - cx)
    notch = (np.abs(((ang / (2 * np.pi)) * 12) % 1 - 0.5) < 0.06) * aa(0.012 - np.abs(d - (R + 0.02)))
    over(img, (50, 28, 8), notch, 0.85)
    # mist drifting over the edge of the view
    edge_mist = smooth(R - 0.07, R + 0.02, d) * inside * mist
    over(img, (200, 210, 225), edge_mist, 0.45)
    vignette(img, 0.8)
    frame_edge(img)
    return finish(img, 21)


def tga(img):
    """Uncompressed 32-bit TGA, bottom-left origin, BGRA."""
    w, h = img.size
    header = bytes([0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, w & 255, w >> 8, h & 255, h >> 8, 32, 8])
    px_ = np.asarray(img.convert("RGBA"), dtype=np.uint8)[::-1]  # bottom row first
    bgra = px_[..., [2, 1, 0, 3]]
    return header + bgra.tobytes()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--check", action="store_true")
    p.add_argument("--png")
    a = p.parse_args()
    logo = mist_window().resize((512, 512), Image.LANCZOS)
    data = tga(logo.resize((64, 64), Image.LANCZOS))
    target = MEDIA / "ClearView.tga"
    if a.check:
        same = target.exists() and target.read_bytes() == data
        print(("same: " if same else "DIFFERENT: ") + str(target))
        sys.exit(0 if same else 1)
    MEDIA.mkdir(exist_ok=True)
    target.write_bytes(data)
    print("wrote", target, len(data), "bytes")
    if a.png:
        logo.save(a.png)
        print("wrote", a.png)


if __name__ == "__main__":
    main()
