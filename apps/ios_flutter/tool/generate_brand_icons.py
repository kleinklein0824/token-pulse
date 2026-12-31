"""Generate TokenPulse brand icons (Obsidian Neon: black glass + fluorescent pink pulse).

Usage (from the repo root):
    python apps/ios_flutter/tool/generate_brand_icons.py

Requires Pillow and numpy. Outputs:
    web/favicon.png, web/icons/Icon-{192,512}.png (rounded, transparent corners),
    web/icons/Icon-maskable-{192,512}.png (full bleed), web/icons/apple-touch-icon-180.png,
    ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png (opaque RGB),
    and windows/runner/resources/app_icon.ico when present.
"""
from __future__ import annotations

import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.normpath(os.path.join(HERE, '..'))
WEB = os.path.join(APP, 'web')
ICONS = os.path.join(WEB, 'icons')
IOS_SET = os.path.join(APP, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
WIN_ICO = os.path.join(APP, 'windows', 'runner', 'resources', 'app_icon.ico')

MASTER_SIZE = 1024
# Pulse trace geometry in normalised coordinates (matches the in-app PulseTrace motif).
TRACE = [(0.14, 0.56), (0.30, 0.56), (0.39, 0.36), (0.50, 0.76), (0.61, 0.27), (0.72, 0.56), (0.86, 0.56)]


def rgb(hex_color: str) -> np.ndarray:
    value = hex_color.lstrip('#')
    return np.array([int(value[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def stroke_mask(size: int, points: list[tuple[float, float]], width: float) -> Image.Image:
    mask = Image.new('L', (size, size), 0)
    draw = ImageDraw.Draw(mask)
    scaled = [(x * size, y * size) for x, y in points]
    w = max(1, int(round(width)))
    draw.line(scaled, fill=255, width=w, joint='curve')
    r = w / 2.0
    for x, y in scaled:
        draw.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return mask


def build_master() -> Image.Image:
    w = MASTER_SIZE
    yy, xx = np.mgrid[0:w, 0:w].astype(np.float32) / (w - 1)

    # Obsidian glass base: near-black top-left, plum glow towards bottom-right.
    top = rgb('#050509')
    mid = rgb('#0C0812')
    deep = rgb('#1E0A1B')
    t = np.clip(xx * 0.42 + yy * 0.58, 0.0, 1.0)
    first = smoothstep(0.0, 0.55, t)[..., None]
    second = smoothstep(0.52, 1.0, t)[..., None]
    arr = top * (1 - first) + mid * first
    arr = arr * (1 - second) + deep * second

    # Soft neon magenta glow from the lower right, cool violet haze top-left.
    def radial(cx: float, cy: float, sigma: float) -> np.ndarray:
        d2 = (xx - cx) ** 2 + (yy - cy) ** 2
        return np.exp(-d2 / (2.0 * sigma * sigma))

    arr += radial(0.78, 0.80, 0.34)[..., None] * rgb('#FF2E93') * 0.30
    arr += radial(0.16, 0.14, 0.30)[..., None] * rgb('#6C4BD8') * 0.18

    # Subtle vignette to keep the tile feeling like a glass slab.
    radius = np.sqrt((xx - 0.5) ** 2 + (yy - 0.5) ** 2) / 0.7071
    arr *= (1.0 - 0.30 * smoothstep(0.45, 1.0, radius))[..., None]
    arr = np.clip(arr, 0, 255).astype(np.float32)

    # Supersampled stroke masks for crisp, rounded caps and joints.
    ss = 2
    s = w * ss
    core = stroke_mask(s, TRACE, 0.088 * s)
    wide = stroke_mask(s, TRACE, 0.105 * s)

    def down(mask: Image.Image, blur_frac: float = 0.0) -> np.ndarray:
        if blur_frac > 0:
            mask = mask.filter(ImageFilter.GaussianBlur(radius=blur_frac * s))
        return np.asarray(mask.resize((w, w), Image.LANCZOS), dtype=np.float32) / 255.0

    # Outer halo (wide, deep magenta) + tight halo (bright pink).
    halo_wide = down(wide, 0.055)
    halo_tight = down(core, 0.020)
    arr = arr * (1 - halo_wide[..., None] * 0.42) + rgb('#C2186C') * (halo_wide[..., None] * 0.42)
    arr = arr * (1 - halo_tight[..., None] * 0.62) + rgb('#FF3D9E') * (halo_tight[..., None] * 0.62)

    # Crisp neon tube with a left-to-right pink gradient.
    line = down(core)
    stops = [0.10, 0.42, 0.72, 0.90]
    colors = [rgb('#FF2E93'), rgb('#FF56AE'), rgb('#FF8AC6'), rgb('#FFD3EA')]
    grad = np.zeros((w, w, 3), dtype=np.float32)
    for c in range(3):
        grad[..., c] = np.interp(xx, stops, [float(col[c]) for col in colors])
    arr = arr * (1 - line[..., None]) + grad * line[..., None]

    # Thin glass highlight along the upper edge of the tube.
    shifted = [(x, y - 0.014) for x, y in TRACE]
    shine = down(stroke_mask(s, shifted, 0.020 * s), 0.004)
    arr = arr * (1 - shine[..., None] * 0.55) + np.array([255, 240, 248], dtype=np.float32) * (shine[..., None] * 0.55)

    # Tiny warm spark at the trailing end of the pulse.
    cx, cy = 0.86 * w, 0.56 * w
    spark = np.exp(-(((xx - 0.86) ** 2 + (yy - 0.56) ** 2) / (2 * 0.055 ** 2)))
    arr = arr * (1 - spark[..., None] * 0.45) + rgb('#FFC59E') * (spark[..., None] * 0.45)

    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode='RGB').convert('RGBA')


def rounded_icon(master: Image.Image, size: int, radius_frac: float = 0.22) -> Image.Image:
    img = master.resize((size, size), Image.LANCZOS).convert('RGBA')
    ss = 4
    big = Image.new('L', (size * ss, size * ss), 0)
    d = ImageDraw.Draw(big)
    r = size * ss * radius_frac
    d.rounded_rectangle((0, 0, size * ss - 1, size * ss - 1), radius=r, fill=255)
    alpha = big.resize((size, size), Image.LANCZOS)
    img.putalpha(alpha)
    return img


def save_square(master: Image.Image, path: str, size: int) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    master.resize((size, size), Image.LANCZOS).convert('RGB').save(path, 'PNG', optimize=True)


def main() -> None:
    os.makedirs(ICONS, exist_ok=True)
    master = build_master()

    # Web favicon + PWA icons (rounded "any" icons keep transparent corners).
    rounded_icon(master, 64, 0.24).save(os.path.join(WEB, 'favicon.png'), 'PNG', optimize=True)
    rounded_icon(master, 192).save(os.path.join(ICONS, 'Icon-192.png'), 'PNG', optimize=True)
    rounded_icon(master, 512).save(os.path.join(ICONS, 'Icon-512.png'), 'PNG', optimize=True)
    # Maskable + iOS touch icons stay full bleed so platforms can apply their own mask.
    save_square(master, os.path.join(ICONS, 'Icon-maskable-192.png'), 192)
    save_square(master, os.path.join(ICONS, 'Icon-maskable-512.png'), 512)
    save_square(master, os.path.join(ICONS, 'apple-touch-icon-180.png'), 180)

    # iOS AppIcon set — opaque RGB, exact pixel sizes from Contents.json.
    iphone_sizes = {20: (2, 3), 29: (1, 2, 3), 40: (1, 2, 3), 60: (2, 3), 76: (1, 2)}
    for base, scales in iphone_sizes.items():
        for scale in scales:
            px = int(round(base * scale))
            save_square(master, os.path.join(IOS_SET, f'Icon-App-{base}x{base}@{scale}x.png'), px)
    save_square(master, os.path.join(IOS_SET, 'Icon-App-83.5x83.5@2x.png'), 167)
    save_square(master, os.path.join(IOS_SET, 'Icon-App-1024x1024@1x.png'), 1024)

    # Windows launcher icon (.ico with multiple sizes built from the master).
    if os.path.isdir(os.path.dirname(WIN_ICO)):
        ico = master.resize((256, 256), Image.LANCZOS).convert('RGBA')
        ico.save(WIN_ICO, format='ICO', sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

    # Master preview (not referenced by the app) saved into the tool folder for docs.
    master.resize((512, 512), Image.LANCZOS).convert('RGB').save(os.path.join(HERE, 'brand_icon_preview.png'), 'PNG', optimize=True)
    print('TokenPulse brand icons generated.')


if __name__ == '__main__':
    main()
