#!/usr/bin/env python3
"""Weather sprites for the live wallpaper (numpy + Pillow, like make_wallpaper.py).

Writes into plasma/wallpaper/com.nexuskiwi.sepiasummit/contents/images/:
  bank1..6.png    long, flat-shaded cloud banks in four shapes (they replaced the cumulus puffs)
  stratus1..2.png long thin cloud bands for overcast skies
  rain.png        one rain streak      snow.png   one soft flake
  sun.png         the sun's disc with its tight halo (the live wallpaper places it)
  sunglow.png     the sun's wide glow, laid over the whole scene at low opacity
  trees.png       tree sprite sheet: a row per hill (layers 3, 4, 5, coloured like that hill)
                  and 16 columns: conifer A, B, A snowy, B snowy, then three deciduous trees
                  in summer, autumn, winter, spring (same branches, so the seasons blend)
  leaf.png        one falling autumn leaf
Usage: make_weather_assets.py [--seed N]
"""
import argparse, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_wallpaper import gradient_map            # the wallpaper's sepia colours

OUT = os.path.join(os.path.dirname(__file__), "..", "plasma/wallpaper/com.nexuskiwi.sepiasummit/contents/images")
LIGHT = np.array([0xf2, 0xe2, 0xc4]) / 255     # sunlit tops (near the cream text colour)
SHADE = np.array([0x8e, 0x6e, 0x52]) / 255     # undersides (between dim labels and dark base)


def fbm(rng, w, h, cell, octaves=5):
    """Smooth value noise in 0..1, built by upscaling random grids."""
    out = np.zeros((h, w))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        c = max(1, cell >> o)
        g = rng.random((h // c + 2, w // c + 2))
        im = Image.fromarray((g * 255).astype(np.uint8)).resize((w + 2 * c, h + 2 * c), Image.BICUBIC)
        out += amp * (np.asarray(im, float)[c:c + h, c:c + w] / 255)
        total += amp
        amp *= 0.5
    return out / total


def cumulus(rng, w=1000, h=460):
    ys, xs = np.mgrid[0:h, 0:w].astype(float)
    dens = np.zeros((h, w))
    base = h * 0.74                                       # flat-ish bottom
    for _ in range(rng.integers(8, 13)):                  # stacked puffs, biggest in the middle
        cx = rng.normal(w / 2, w * 0.15)
        r = rng.uniform(0.09, 0.17) * w * (1 - 1.2 * abs(cx - w / 2) / w)
        cy = base - r * rng.uniform(0.3, 0.9)
        dens += np.exp(-(((xs - cx) / (r * 1.25)) ** 2 + ((ys - cy) / (r * 0.75)) ** 2) * 1.4)
    dens *= np.clip((base + h * 0.05 - ys) / (h * 0.14), 0, 1)   # soft flat base
    dens = dens * (0.85 + 0.3 * fbm(rng, w, h, 96, octaves=4))
    alpha = 0.85 * np.clip((dens - 0.3) * 1.3, 0, 1) ** 1.4
    # light from the upper left (like the sun in the wallpaper): edges facing it are brighter
    up_left = np.roll(dens, (14, 14), (0, 1))             # density of the up-left neighbour
    lit = np.clip(0.6 + 0.8 * (dens - up_left) + 0.35 * (1 - ys / base), 0, 1)
    return to_rgba(lit, alpha, blur=5)


def stretched_fbm(rng, w, h, cell, sx, octaves=5):
    """fbm stretched sideways by sx, so shapes lie flat like the ridges."""
    n = fbm(rng, max(8, w // sx), h, max(2, cell // sx), octaves)
    return np.asarray(Image.fromarray((n * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), float) / 255


def cloudbank(rng, w=2400, h=720):
    """A long, low cloud bank in the wallpaper's flat painted style: soft vapour with a flat base and
    a ragged top made from sideways-stretched noise (no round puffs), lit from the upper left like
    the mountains and greyer underneath. Each bank draws its own shape: a long thin layer, a broad
    low heap, a bank with two humps, or a wispy one with a second layer above."""
    ys, xs = np.mgrid[0:h, 0:w].astype(float)
    t = xs[0] / w
    kind = rng.integers(0, 4)
    tall = (0.28, 0.52, 0.42, 0.3)[kind] * rng.uniform(0.85, 1.15)      # share of h the bank stands up
    base = h * rng.uniform(0.7, 0.85)
    env = np.zeros(w)
    for _ in range((1, 1, 2, 1)[kind] + int(rng.integers(0, 2))):
        env = np.maximum(env, rng.uniform(0.55, 1.0) * np.exp(-((t - rng.uniform(0.25, 0.75)) / rng.uniform(0.15, 0.32)) ** 2))
    env = np.maximum(env, rng.uniform(0.2, 0.4) * np.exp(-((t - 0.5) / rng.uniform(0.3, 0.45)) ** 2))   # trailing layer
    env *= np.clip(np.minimum(t, 1 - t) / 0.1, 0, 1)

    def layer(base, env, tall, rough):
        top = base - env * h * tall
        edge = stretched_fbm(rng, w, h, 200, int(rng.integers(3, 6)), octaves=3)
        fine = stretched_fbm(rng, w, h, 120, 4, octaves=2)
        inside = (base - ys) / np.maximum(base - top, 1)[None, :]
        d = np.clip(1.25 - inside + (edge - 0.5) * rough + (fine - 0.5) * 0.1, 0, 1)
        ragged = base + (fbm(rng, w, 2, 48, octaves=4)[0] - 0.5) * h * 0.04
        d *= np.clip((ragged[None, :] - ys) / (h * 0.04), 0, 1)
        return d * np.clip(env[None, :] * 4, 0, 1), inside, fine

    dens, inside, fine = layer(base, env, tall, rng.uniform(0.7, 1.1))
    if kind == 3:                                                       # thin higher layer
        env2 = env * rng.uniform(0.5, 0.8) * np.roll(np.ones(w), 0)
        d2, _, _ = layer(base - h * rng.uniform(0.25, 0.35), np.roll(env2, int(rng.integers(-w // 5, w // 5))), 0.1, 1.2)
        dens = np.maximum(dens, d2 * 0.7)
    alpha = rng.uniform(0.6, 0.75) * np.clip((dens - 0.12) / 0.45, 0, 1) ** 1.2
    # shading: muted, close to the sky; a little lighter at the top and on up-left facing edges
    soft = np.asarray(Image.fromarray((dens * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(28)), float) / 255
    face = soft - np.roll(soft, (24, 40), (0, 1))
    lit = np.clip(0.3 + 0.35 * np.clip(inside, 0, 1) + 0.6 * face + 0.04 * (fine - 0.5)
                  - 0.15 * np.clip((ys - (base - h * 0.08)) / (h * 0.08), 0, 1), 0, 1)
    return to_rgba(lit, alpha, blur=6)


def stratus(rng, w=2400, h=260):
    ys, xs = np.mgrid[0:h, 0:w].astype(float)
    n = fbm(rng, w, h, 128)
    stretch = np.asarray(Image.fromarray((fbm(rng, w // 8, h, 32) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), float) / 255
    band = np.exp(-((ys - h / 2 - (n - 0.5) * h * 0.5) / (h * 0.22)) ** 2)
    alpha = np.clip((band * (0.4 + stretch) - 0.35) * 1.4, 0, 1)
    alpha *= np.clip(np.minimum(xs, w - xs) / (w * 0.15), 0, 1)   # fade the ends
    lit = np.clip(0.75 - 0.4 * (ys / h) + 0.15 * n, 0, 1)
    return to_rgba(lit, alpha, blur=3)


def to_rgba(lit, alpha, blur):
    rgb = SHADE[None, None, :] * (1 - lit[..., None]) + LIGHT[None, None, :] * lit[..., None]
    im = Image.fromarray((np.dstack([rgb, alpha]) * 255).astype(np.uint8), "RGBA")
    return im.filter(ImageFilter.GaussianBlur(blur))


def rain():
    """A thin, faint streak in a square image: Qt draws every particle as a square, so a
    tall narrow image would be stretched into a blob."""
    s = 64
    ys = np.linspace(0, 1, s)[:, None]
    xs = np.arange(s) - (s - 1) / 2
    a = (ys ** 1.2) * np.exp(-(xs / 0.7) ** 2)[None, :] * (ys > 0.1)
    return Image.fromarray((np.dstack([np.ones((s, s, 3)), a]) * 255).astype(np.uint8), "RGBA")


def snow():
    s = 24
    ys, xs = np.mgrid[0:s, 0:s] - (s - 1) / 2
    a = np.clip(1 - np.sqrt(xs ** 2 + ys ** 2) / (s / 2), 0, 1) ** 1.6
    return Image.fromarray((np.dstack([np.ones((s, s, 3)), a]) * 255).astype(np.uint8), "RGBA")


def sun(s=1024, reach=0.45):
    """The old painted sun (make_wallpaper.py --painted-sun) as a sprite: s px = 2 * reach world
    units. The paint lifted the sky by 0.22 * exp(-(d/0.16)^2) on top of ~0.75, so the core blew out
    to cream with no hard disc; alpha here is that lift relative to the headroom left (0.25)."""
    ys, xs = (np.mgrid[0:s, 0:s] - (s - 1) / 2) * (2 * reach / s)
    d = np.sqrt(xs ** 2 + ys ** 2)
    lift = 0.22 * np.exp(-(d / 0.16) ** 2) + 0.05 * np.clip(1 - (d - 0.055) / 0.02, 0, 1)
    a = (1 - np.exp(-lift / 0.07)) * np.clip((reach - d) / 0.08, 0, 1)      # soft knee, no plateau ring
    lum = 0.95 + 0.05 * np.clip(1 - d / 0.07, 0, 1)
    rgb = gradient_map(lum) / 255
    return Image.fromarray((np.dstack([rgb, a]) * 255).astype(np.uint8), "RGBA")


def sunglow(s=512):
    """The wide part of the painted sun's light (radius 0.6 world, plus the 0.5 'god ray' wash)."""
    ys, xs = (np.mgrid[0:s, 0:s] - (s - 1) / 2) * (3.0 / s)                # 1.5 world units across
    d = np.sqrt(xs ** 2 + ys ** 2)
    a = np.clip(1.0 * np.exp(-(d / 0.6) ** 2) * np.clip((1.5 - d) / 0.3, 0, 1), 0, 1)
    a = np.clip(a + np.random.default_rng(5).normal(0, 1.2 / 255, a.shape), 0, 1)   # dither: no rings
    rgb = gradient_map(np.full(d.shape, 0.95)) / 255
    return Image.fromarray((np.dstack([rgb, a]) * 255).astype(np.uint8), "RGBA")


CELL, SS = 128, 3                       # sprite cell size, supersampling
# per hill: (trunk/foliage luminance, snow luminance); a little darker than the hill itself
TREE_TONES = {3: (0.33, 0.62), 4: (0.19, 0.60), 5: (0.085, 0.56)}


def conifer(rng, snowy, tone, snow_tone):
    C = CELL * SS
    ys, xs = np.mgrid[0:C, 0:C].astype(float)
    cx, base, h = C / 2, C - 2 * SS, C * 0.94
    t = (base - ys) / h                                         # 0 at the base .. 1 at the tip
    tiers = rng.integers(5, 8)
    frac = (t * tiers) % 1                                      # 0 at the bottom of each tier
    rag = 1 + 0.16 * (fbm(rng, C, C, 6 * SS, octaves=3) - 0.5)
    width = np.clip(1 - t, 0, 1) ** 0.85 * C * 0.23 * (0.7 + 0.3 * (1 - frac)) * rag
    foliage = (np.abs(xs - cx) < width) & (t > 0.06) & (t < 1)
    trunk = (np.abs(xs - cx) < C * 0.02) & (t >= 0) & (t <= 0.1)
    a = (foliage | trunk).astype(float)
    lum = tone + 0.05 * np.clip((cx - xs) / (C * 0.2), -1, 1) - 0.03 * (1 - frac) ** 3
    if snowy:
        lay = foliage & (frac > 0.05) & (frac < 0.38) & (fbm(rng, C, C, 3 * SS, octaves=2) > 0.42)
        lum = np.where(lay | (foliage & (t > 0.9)), snow_tone - 0.06 * (xs > cx), lum)
    return lum, a


def deciduous(rng, tone, snow_tone):
    """Returns the four seasons of one tree (summer, autumn, winter, spring) as (lum, alpha)."""
    C = CELL * SS
    cx, base, h = C / 2, C - 2 * SS, C * 0.92
    wood = Image.new("L", (C, C), 0)
    d = ImageDraw.Draw(wood)
    tips = []

    def branch(x, y, ang, length, width, depth):
        x2, y2 = x + np.sin(ang) * length, y - np.cos(ang) * length
        d.line([(x, y), (x2, y2)], fill=255, width=max(1, int(width)))
        if depth == 0 or length < 2 * SS:
            tips.append((x2, y2))
            return
        for k in range(2 if depth > 1 else 3):
            spread = rng.uniform(0.3, 0.6) * (1 if k % 2 else -1)
            branch(x2, y2, ang * 0.6 + spread, length * rng.uniform(0.6, 0.7), width * 0.65, depth - 1)

    trunk = h * rng.uniform(0.32, 0.4)
    d.line([(cx, base), (cx, base - trunk * 0.5)], fill=255, width=int(C * 0.045))
    branch(cx, base - trunk * 0.5, rng.normal(0, 0.05), trunk * 0.55, C * 0.04, 5)
    ys, xs = np.mgrid[0:C, 0:C].astype(float)
    crown_y, rx, ry = base - h * 0.64, h * rng.uniform(0.27, 0.34), h * 0.32
    dens = np.exp(-(((xs - cx) / rx) ** 2 + ((ys - crown_y) / ry) ** 2) * 1.4)
    for tx, ty in tips:
        dens += 0.3 * np.exp(-(((xs - tx) ** 2 + (ys - ty) ** 2) / (C * 0.04) ** 2))
    dens *= 0.8 + 0.4 * fbm(rng, C, C, 8 * SS, octaves=3)
    # keep the crown well inside its cell: a soft rounded envelope
    env = ((xs - cx) / (C * 0.46)) ** 2 + ((ys - (crown_y + h * 0.02)) / (h * 0.42)) ** 2
    dens *= np.clip((1 - env) * 4, 0, 1)
    wood = wood.copy()
    wmask = np.asarray(wood, float) * np.clip((1 - env) * 6, 0, 1) ** 0.3
    wood = Image.fromarray(np.where(ys > crown_y, np.asarray(wood, float), wmask).astype(np.uint8))
    holes = fbm(rng, C, C, 5 * SS, octaves=2)
    specks = rng.random((C, C))
    w = np.asarray(wood, float) / 255
    lit = 0.05 * np.clip((cx - xs) / rx, -1, 1) + 0.04 * np.clip((crown_y - ys) / ry, -1, 1)
    out = []
    for season in ("summer", "autumn", "winter", "spring"):
        leaves = {"summer": dens > 0.55, "autumn": (dens > 0.58) & (holes > 0.3),
                  "winter": np.zeros_like(dens, bool), "spring": dens > 0.6}[season]
        shade = {"summer": 0.0, "autumn": 0.09, "winter": 0.0, "spring": 0.035}[season]
        lum = np.where(leaves, tone + shade + lit, tone - 0.02)
        if season == "spring":                      # pale blossom flecks
            lum = np.where(leaves & (specks < 0.025), tone + 0.25, lum)
        out.append((lum, np.maximum(w, leaves.astype(float))))
    return out


def trees(rng):
    cols = 16
    sheet = Image.new("RGBA", (CELL * cols, CELL * 3))
    for row, layer in enumerate((3, 4, 5)):
        tone, snow_tone = TREE_TONES[layer]
        sprites = []
        for k in range(2):                                      # conifers, then snowy twins
            seed = int(rng.integers(1 << 30))
            sprites.append((seed, False))
        sprites += [(s, True) for s, _ in sprites]
        cells = [conifer(np.random.default_rng(s), snowy, tone, snow_tone) for s, snowy in sprites]
        for k in range(3):
            cells += deciduous(np.random.default_rng(int(rng.integers(1 << 30))), tone, snow_tone)
        for col, (lum, a) in enumerate(cells):
            rgb = gradient_map(lum)
            im = Image.fromarray(np.dstack([rgb, a * 255]).astype(np.uint8), "RGBA")
            im = im.resize((CELL, CELL), Image.LANCZOS)
            sheet.paste(im, (col * CELL, row * CELL))
    return sheet


def leaf(s=32):
    ys, xs = np.mgrid[0:s, 0:s] - (s - 1) / 2
    u, v = (xs + ys) / np.sqrt(2), (xs - ys) / np.sqrt(2)          # diagonal leaf
    a = np.clip(1 - (u / (s * 0.42)) ** 2 - (v / (s * 0.17)) ** 2, 0, 1) ** 0.5
    lum = 0.42 + 0.08 * np.clip(-v / (s * 0.17), -1, 1) - 0.1 * (np.abs(v) < 0.8)   # midrib
    rgb = gradient_map(lum)
    return Image.fromarray(np.dstack([rgb, a * 255]).astype(np.uint8), "RGBA")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1942)
    a = ap.parse_args()
    rng = np.random.default_rng(a.seed + 300)
    os.makedirs(OUT, exist_ok=True)
    for i in range(1, 6):
        cumulus(rng)                 # no longer drawn, but still run so the stratus bands keep their shapes
    bank_rng = np.random.default_rng(a.seed + 500)     # own stream: the other sprites stay the same
    for i in range(1, 7):
        cloudbank(bank_rng).save(os.path.join(OUT, f"bank{i}.png"), optimize=True)
    for i in range(1, 3):
        stratus(rng).save(os.path.join(OUT, f"stratus{i}.png"), optimize=True)
    rain().save(os.path.join(OUT, "rain.png"))
    snow().save(os.path.join(OUT, "snow.png"))
    sun().save(os.path.join(OUT, "sun.png"), optimize=True)
    sunglow().save(os.path.join(OUT, "sunglow.png"), optimize=True)
    trees(np.random.default_rng(a.seed + 400)).save(os.path.join(OUT, "trees.png"), optimize=True)
    leaf().save(os.path.join(OUT, "leaf.png"), optimize=True)
    print("wrote", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
