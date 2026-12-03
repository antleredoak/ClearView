# SPDX-License-Identifier: MIT
"""Draws ClearView's images from scratch (no game art, no other work).

  Media/ClearView.tga   the icon: addon list, minimap button, settings window
                        (64 x 64, uncompressed 32-bit TGA, bottom-left origin, BGRA)

The logo, "Horizon Glyph": a white sunset symbol (a ring, the sun half risen, the
horizon and one ripple, with round ends) on a blue-to-violet gradient, in a
rounded square with continuous corners (a superellipse) and see-through corners.
It is drawn at 2048 px and scaled down, so its edges stay clean.

Usage:  python3 make_textures.py [--check] [--png <file>]
          writes Media/ClearView.tga next to this tests folder;
          --check compares instead of writing (exit 1 if the shipped file differs);
          --png also writes the 512 px logo (CurseForge avatar, GitHub)
Needs:  pip install pillow numpy (nothing random: the file is reproduced byte for
        byte; tested with Pillow 13.0, numpy 2.5)
"""
import argparse, math, sys, pathlib
import numpy as np
from PIL import Image, ImageFilter

S = 2048  # drawing size
HERE = pathlib.Path(__file__).resolve().parent
MEDIA = HERE.parent / "Media"

Y, X = np.mgrid[0:S, 0:S].astype(np.float32)
X = (X + 0.5) / S
Y = (Y + 0.5) / S

# ---------------------------------------------------------------- helpers


def rgb(c):
    return np.array(c[:3], dtype=np.float32) / 255.0


def aa(dist_px):
    """Coverage from a signed distance in pixels (positive inside): smooth edges."""
    return np.clip(dist_px + 0.5, 0, 1)


def squircle(cx=0.5, cy=0.5, half=0.5, n=5.0):
    """A rounded square with continuous corners (a superellipse)."""
    x = np.abs(X - cx) / half
    y = np.abs(Y - cy) / half
    f = (x ** n + y ** n) ** (1 / n)
    return aa((1 - f) * half * S)


def circle(cx, cy, r):
    return aa((r - np.sqrt((X - cx) ** 2 + (Y - cy) ** 2)) * S)


def ring(cx, cy, r, w):
    return aa((w / 2 - np.abs(np.sqrt((X - cx) ** 2 + (Y - cy) ** 2) - r)) * S)


def capsule(x0, x1, y, r):
    """A level line from x0 to x1 with round ends."""
    dx = np.maximum(np.maximum(x0 - X, X - x1), 0)
    return aa((r - np.sqrt(dx ** 2 + (Y - y) ** 2)) * S)


def linear(stops, angle_deg):
    """A gradient along a direction (90: top to bottom); stops: [(t, color)]."""
    a = math.radians(angle_deg)
    dx, dy = math.cos(a), math.sin(a)
    span = abs(dx) * 0.5 + abs(dy) * 0.5
    t = ((X - 0.5) * dx + (Y - 0.5) * dy + span) / (2 * span)
    out = np.zeros((S, S, 3), dtype=np.float32)
    for ch in range(3):
        out[..., ch] = np.interp(t, [s[0] for s in stops], [s[1][ch] / 255.0 for s in stops])
    return out


def radial_alpha(cx, cy, rx, ry, power):
    d = np.sqrt(((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2)
    return np.clip(1 - d, 0, 1) ** power


def blur(m, r):
    img = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(r * S))
    return np.asarray(img, dtype=np.float32) / 255


def over(base, color, m, alpha=1.0):
    """Lays a colour (or an RGB image) over base through mask m."""
    a = np.clip(m * alpha, 0, 1)[..., None]
    col = color if isinstance(color, np.ndarray) else rgb(color)
    base[..., :3] = base[..., :3] * (1 - a) + col * a
    return base

# ---------------------------------------------------------------- the logo


def horizon_glyph():
    img = np.zeros((S, S, 4), dtype=np.float32)
    img[..., :3] = linear([(0, (98, 196, 255)), (0.55, (74, 120, 248)), (1, (96, 70, 226))], 60)
    img[..., 3] = 1
    over(img, (255, 255, 255), radial_alpha(0.25, 0.10, 0.8, 0.6, 2.2), 0.22)  # light from the top left
    # the symbol: a ring; the sun half risen; a gap, the horizon; a gap, one ripple
    glyph = ring(0.5, 0.5, 0.30, 0.05)
    glyph = np.maximum(glyph, circle(0.5, 0.59, 0.115) * aa((0.59 - Y) * S))
    glyph = np.maximum(glyph, capsule(0.31, 0.69, 0.635, 0.02))
    glyph = np.maximum(glyph, capsule(0.42, 0.58, 0.705, 0.018))
    # a soft shadow under the symbol, then the symbol
    over(img, (24, 30, 120), blur(np.roll(glyph, int(0.012 * S), axis=0), 0.012), 0.30)
    over(img, (255, 255, 255), glyph, 1.0)
    img[..., 3] *= squircle()
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGBA")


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
    logo = horizon_glyph().resize((512, 512), Image.LANCZOS)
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
