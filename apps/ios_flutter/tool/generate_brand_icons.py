"""Generate TokenPulse brand icons from the 1024x1024 Obsidian Neon master artwork.

Usage (from the repo root):
    python apps/ios_flutter/tool/generate_brand_icons.py

Requires Pillow and numpy. Source:
    apps/ios_flutter/tool/logo_master.png  (1024x1024 full-bleed Obsidian Neon prism-pulse artwork)

Outputs:
    web/favicon.png, web/icons/Icon-{192,512}.png (squircle rounded, transparent corners),
    web/icons/Icon-maskable-{192,512}.png (full bleed), web/icons/apple-touch-icon-180.png,
    ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png (all 19 opaque RGB sizes),
    windows/runner/resources/app_icon.ico (multi-size squircle ICO, also used by Inno Setup),
    tool/brand_icon_preview.png, docs/images/logo.png, docs/images/logo-icon.png,
    and docs/images/logo-showcase.png.
"""
from __future__ import annotations

import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
APP = HERE.parent
REPO_ROOT = APP.parent.parent
WEB = APP / 'web'
ICONS = WEB / 'icons'
IOS_SET = APP / 'ios' / 'Runner' / 'Assets.xcassets' / 'AppIcon.appiconset'
WIN_ICO = APP / 'windows' / 'runner' / 'resources' / 'app_icon.ico'
DOCS_IMAGES = REPO_ROOT / 'docs' / 'images'
MASTER_PATH = HERE / 'logo_master.png'

MASTER_SIZE = 1024


def load_master() -> Image.Image:
    if not MASTER_PATH.is_file():
        raise FileNotFoundError(f'Missing master icon artwork: {MASTER_PATH}')
    img = Image.open(MASTER_PATH).convert('RGB')
    if img.size != (MASTER_SIZE, MASTER_SIZE):
        img = img.resize((MASTER_SIZE, MASTER_SIZE), Image.LANCZOS)
    return img.convert('RGBA')


def squircle_mask(size: int, exponent: float = 4.6) -> Image.Image:
    """Continuous Apple-style superellipse mask (supersampled for crisp edges)."""
    ss = 4 if size <= 256 else 2
    s = size * ss
    coords = np.linspace(-1.0, 1.0, s, dtype=np.float32)
    yy, xx = np.meshgrid(coords, coords, indexing='ij')
    dist = (np.abs(xx) ** exponent + np.abs(yy) ** exponent) ** (1.0 / exponent)
    # Soft 1-pixel anti-aliased transition at radius = 1.0.
    aa = 1.8 / s
    alpha = np.clip((1.0 - dist) / aa + 0.5, 0.0, 1.0)
    mask_hi = Image.fromarray((alpha * 255.0).astype(np.uint8), mode='L')
    return mask_hi.resize((size, size), Image.LANCZOS)


def rounded_icon(
    master: Image.Image,
    size: int,
    *,
    sharpen: bool = False,
    add_glass_rim: bool = True,
) -> Image.Image:
    img = master.resize((size, size), Image.LANCZOS).convert('RGBA')
    if sharpen:
        img = img.filter(ImageFilter.UnsharpMask(radius=0.8, percent=90, threshold=2))

    mask = squircle_mask(size)

    if add_glass_rim and size >= 64:
        # Razor-thin translucent glass hairline so dark obsidian icons stay defined on dark surfaces.
        rim_px = max(1, int(round(size * 0.0045)))
        inner_size = max(1, size - rim_px * 2)
        inset = (size - inner_size) // 2
        inner_mask = Image.new('L', (size, size), 0)
        inner_mask.paste(squircle_mask(inner_size), (inset, inset))
        outer_arr = np.asarray(mask, dtype=np.float32) / 255.0
        inner_arr = np.asarray(inner_mask, dtype=np.float32) / 255.0
        border = np.clip(outer_arr - inner_arr, 0.0, 1.0)

        yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / max(1, size - 1)
        # Top-left cool lavender/white sheen transitioning to bottom-right neon pink whisper.
        t = np.clip(xx * 0.55 + yy * 0.45, 0.0, 1.0)
        r = 248.0 * (1 - t) + 255.0 * t
        g = 236.0 * (1 - t) + 110.0 * t
        b = 255.0 * (1 - t) + 184.0 * t
        a = border * (62.0 * (1 - t) + 86.0 * t)
        rim_arr = np.stack([r, g, b, a], axis=-1).clip(0, 255).astype(np.uint8)
        rim = Image.fromarray(rim_arr, mode='RGBA')
        img = Image.alpha_composite(img, rim)

    img.putalpha(mask)
    return img


def save_square(master: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    resized = master.resize((size, size), Image.LANCZOS).convert('RGB')
    if size <= 64:
        resized = resized.filter(ImageFilter.UnsharpMask(radius=0.7, percent=70, threshold=2))
    resized.save(path, 'PNG', optimize=True)


def save_windows_ico(master: Image.Image, path: Path) -> None:
    """Save a crisp multi-resolution Windows ICO with rounded squircle silhouette."""
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [
        rounded_icon(master, s, sharpen=(s <= 48), add_glass_rim=(s >= 48))
        for s in sizes
    ]
    # Pillow appends sub-images via append_images on the largest base frame.
    largest = frames[-1]
    largest.save(
        path,
        format='ICO',
        sizes=[(s, s) for s in sizes],
        append_images=frames[:-1],
    )


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    win_fonts = Path(r'C:\Windows\Fonts')
    linux_fonts = [
        Path('/usr/share/fonts/truetype/dejavu'),
        Path('/usr/share/fonts/opentype/noto'),
    ]
    for name in candidates:
        p = win_fonts / name
        if p.is_file():
            return ImageFont.truetype(str(p), size=size)
        for root in linux_fonts:
            cand = root / name
            if cand.is_file():
                return ImageFont.truetype(str(cand), size=size)
    return ImageFont.load_default()


def build_showcase(master: Image.Image, out_path: Path) -> None:
    """Render an Obsidian Neon brand identity & multi-platform icon showcase banner."""
    W, H = 1440, 560
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    xn = xx / (W - 1)
    yn = yy / (H - 1)

    # Obsidian Neon canvas gradient (#050509 -> #0C0812 -> #050408)
    c0 = np.array([5, 5, 9], dtype=np.float32)
    c1 = np.array([12, 8, 18], dtype=np.float32)
    c2 = np.array([6, 4, 10], dtype=np.float32)
    t1 = np.clip(xn * 0.5 + yn * 0.5, 0.0, 1.0)[..., None]
    bg = c0 * (1 - t1) + c1 * t1
    t2 = np.clip((xn - 0.5) * 1.4, 0.0, 1.0)[..., None]
    bg = bg * (1 - t2) + c2 * t2

    def radial(cx: float, cy: float, sx: float, sy: float) -> np.ndarray:
        return np.exp(-(((xn - cx) / sx) ** 2 + ((yn - cy) / sy) ** 2) * 0.5)[..., None]

    # Ambient liuli glows behind the hero icon and far right
    bg += radial(0.21, 0.52, 0.20, 0.44) * np.array([255, 46, 147], dtype=np.float32) * 0.24
    bg += radial(0.14, 0.22, 0.18, 0.36) * np.array([108, 75, 216], dtype=np.float32) * 0.18
    bg += radial(0.88, 0.85, 0.22, 0.45) * np.array([255, 110, 184], dtype=np.float32) * 0.12

    canvas = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), mode='RGB').convert('RGBA')

    # Subtle outer obsidian glass card border
    overlay = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    od.rounded_rectangle((22, 22, W - 23, H - 23), radius=34, fill=(14, 10, 21, 130), outline=(255, 255, 255, 36), width=2)
    # Soft pink-violet glow panel behind hero icon
    hero_glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hero_glow)
    hd.ellipse((116, 104, 464, 452), fill=(255, 46, 147, 72))
    hd.ellipse((96, 86, 360, 350), fill=(108, 75, 216, 52))
    hero_glow = hero_glow.filter(ImageFilter.GaussianBlur(radius=46))
    canvas = Image.alpha_composite(canvas, hero_glow)
    canvas = Image.alpha_composite(canvas, overlay)

    # Paste hero 272x272 squircle icon with soft drop shadow
    hero_size = 272
    hero_x, hero_y = 148, (H - hero_size) // 2
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle((hero_x + 4, hero_y + 18, hero_x + hero_size - 4, hero_y + hero_size + 14), radius=60, fill=(0, 0, 0, 175))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=22))
    canvas = Image.alpha_composite(canvas, shadow)

    hero_icon = rounded_icon(master, hero_size, add_glass_rim=True)
    canvas.alpha_composite(hero_icon, (hero_x, hero_y))

    # Right side UI shapes drawn on an alpha-composited glass layer
    ui_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ud = ImageDraw.Draw(ui_layer)
    rx = 486
    f_badge = load_font(['consolab.ttf', 'segoeuib.ttf'], 15)
    f_title = load_font(['segoeuib.ttf', 'msyhbd.ttc'], 58)
    f_sub = load_font(['msyh.ttc', 'segoeui.ttf'], 22)
    f_label = load_font(['msyh.ttc', 'segoeui.ttf'], 16)
    f_mono = load_font(['consola.ttf', 'segoeui.ttf'], 15)

    # Pill tag: BRAND ICON · OBSIDIAN NEON (subtle translucent rose glass)
    pill_box = (rx, 84, rx + 300, 118)
    ud.rounded_rectangle(pill_box, radius=17, fill=(255, 46, 147, 34), outline=(255, 110, 184, 110), width=1)
    ud.ellipse((rx + 14, 96, rx + 24, 106), fill=(255, 46, 147, 255))
    ud.text((rx + 34, 93), 'BRAND ICON · OBSIDIAN NEON', font=f_badge, fill=(255, 196, 226, 255))

    # Title: TokenPulse
    t1_text = 'Token'
    t2_text = 'Pulse'
    ud.text((rx, 134), t1_text, font=f_title, fill=(248, 241, 245, 255))
    t1_w = ud.textbbox((0, 0), t1_text, font=f_title)[2]
    ud.text((rx + t1_w, 134), t2_text, font=f_title, fill=(255, 46, 147, 255))

    # Subtitle
    ud.text(
        (rx, 212),
        '黑曜琉璃六棱 Token 晶匣 × 荧光粉实时脉冲波 · 全端原生图标体系',
        font=f_sub,
        fill=(185, 172, 181, 255),
    )

    # Obsidian Neon palette swatches
    swatches = [
        ('#050509', (5, 5, 9)),
        ('#0C0812', (12, 8, 18)),
        ('#6C4BD8', (108, 75, 216)),
        ('#FF2E93', (255, 46, 147)),
        ('#FF6EB8', (255, 110, 184)),
        ('#FFC59E', (255, 197, 158)),
    ]
    sx = rx
    sy = 262
    for hex_code, rgb in swatches:
        ud.rounded_rectangle((sx, sy, sx + 128, sy + 32), radius=10, fill=(22, 16, 30, 195), outline=(255, 255, 255, 38), width=1)
        ud.rounded_rectangle((sx + 8, sy + 7, sx + 26, sy + 25), radius=5, fill=(*rgb, 255), outline=(255, 255, 255, 72), width=1)
        ud.text((sx + 34, sy + 8), hex_code, font=f_mono, fill=(216, 204, 213, 255))
        sx += 140

    # Divider hairline
    ud.line((rx, 326, W - 72, 326), fill=(248, 241, 245, 34), width=1)

    # Multi-platform actual rendered icon strip
    targets = [
        ('iOS AppIcon', '1024 px · Squircle', 84, rounded_icon(master, 84, add_glass_rim=True)),
        ('Windows .ico', '16–256 px · Setup', 76, rounded_icon(master, 76, add_glass_rim=True)),
        ('Web PWA', '512 px · Maskable', 70, master.resize((70, 70), Image.LANCZOS).convert('RGBA')),
        ('Favicon', '64 px · Tab Icon', 48, rounded_icon(master, 48, sharpen=True, add_glass_rim=False)),
    ]
    cx = rx
    card_w = 198
    card_h = 152
    card_y = 352
    icon_placements: list[tuple[Image.Image, int, int, bool, int]] = []
    for idx, (title, spec, px, icon_img) in enumerate(targets):
        bx0 = cx + idx * (card_w + 18)
        bx1 = bx0 + card_w
        by0 = card_y
        by1 = card_y + card_h
        ud.rounded_rectangle((bx0, by0, bx1, by1), radius=20, fill=(14, 10, 21, 175), outline=(255, 255, 255, 36), width=1)

        ix = bx0 + (card_w - px) // 2
        iy = by0 + 14 + (84 - px) // 2
        icon_placements.append((icon_img, ix, iy, title == 'Web PWA', px))

        tw = ud.textbbox((0, 0), title, font=f_label)[2]
        sw = ud.textbbox((0, 0), spec, font=f_mono)[2]
        ud.text((bx0 + (card_w - tw) // 2, by0 + 106), title, font=f_label, fill=(244, 236, 241, 255))
        ud.text((bx0 + (card_w - sw) // 2, by0 + 127), spec, font=f_mono, fill=(154, 138, 150, 255))

    canvas = Image.alpha_composite(canvas, ui_layer)
    for icon_img, ix, iy, is_square, px in icon_placements:
        canvas.alpha_composite(icon_img, (ix, iy))
        if is_square:
            rim_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
            ImageDraw.Draw(rim_layer).rectangle((ix, iy, ix + px - 1, iy + px - 1), outline=(255, 255, 255, 58), width=1)
            canvas = Image.alpha_composite(canvas, rim_layer)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert('RGB').save(out_path, 'PNG', optimize=True)


def main() -> None:
    ICONS.mkdir(parents=True, exist_ok=True)
    DOCS_IMAGES.mkdir(parents=True, exist_ok=True)
    master = load_master()

    # Web favicon + PWA icons (rounded "any" icons keep transparent corners).
    rounded_icon(master, 64, sharpen=True, add_glass_rim=True).save(WEB / 'favicon.png', 'PNG', optimize=True)
    rounded_icon(master, 192, add_glass_rim=True).save(ICONS / 'Icon-192.png', 'PNG', optimize=True)
    rounded_icon(master, 512, add_glass_rim=True).save(ICONS / 'Icon-512.png', 'PNG', optimize=True)
    # Maskable + iOS touch icons stay full bleed so platforms can apply their own mask.
    save_square(master, ICONS / 'Icon-maskable-192.png', 192)
    save_square(master, ICONS / 'Icon-maskable-512.png', 512)
    save_square(master, ICONS / 'apple-touch-icon-180.png', 180)

    # iOS AppIcon set — opaque RGB, all 19 exact pixel sizes from Contents.json.
    ios_sizes = {20: (1, 2, 3), 29: (1, 2, 3), 40: (1, 2, 3), 60: (2, 3), 76: (1, 2)}
    for base, scales in ios_sizes.items():
        for scale in scales:
            px = int(round(base * scale))
            save_square(master, IOS_SET / f'Icon-App-{base}x{base}@{scale}x.png', px)
    save_square(master, IOS_SET / 'Icon-App-83.5x83.5@2x.png', 167)
    save_square(master, IOS_SET / 'Icon-App-1024x1024@1x.png', 1024)

    # Windows launcher + Inno Setup icon (.ico with multiple crisp squircle sizes).
    if WIN_ICO.parent.is_dir():
        save_windows_ico(master, WIN_ICO)

    # Docs & preview assets.
    save_square(master, DOCS_IMAGES / 'logo.png', 1024)
    rounded_icon(master, 512, add_glass_rim=True).save(DOCS_IMAGES / 'logo-icon.png', 'PNG', optimize=True)
    rounded_icon(master, 512, add_glass_rim=True).save(HERE / 'brand_icon_preview.png', 'PNG', optimize=True)
    build_showcase(master, DOCS_IMAGES / 'logo-showcase.png')
    print('TokenPulse brand icons and showcase generated from logo_master.png.')


if __name__ == '__main__':
    main()
