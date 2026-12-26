"""Build the monochrome menu bar template icons from the author's original OZ wordmark.

The normal icon is the bare wordmark; the active icon wraps it in an inverted
pill so the status item clearly reacts while a Finder drag hovers over it.
Both PNGs carry only coverage in the alpha channel and are loaded with
`isTemplate = true`, so macOS tints them white or black to match the menu bar.
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "Assets" / "oz-icon-master.png"
OUT = ROOT / "Sources" / "ArchiveDesk" / "Resources"

GLYPH_BOX = (140, 340, 890, 690)
INK_RED = 9

CANVAS_POINTS = (36, 24)
PIXELS_PER_POINT = 16
GLYPH_WIDTH_POINTS = 28.0
ACTIVE_PILL_POINTS = (34.0, 21.0)
ACTIVE_RADIUS_POINTS = 6.5
ACTIVE_GLYPH_WIDTH_POINTS = 23.0


def glyph_alpha() -> Image.Image:
    """Recover clean antialiased coverage of the original near-black wordmark."""
    crop = Image.open(MASTER).convert("RGB").crop(GLYPH_BOX)
    red = np.array(crop)[:, :, 0].astype(float)
    coverage = np.clip((255.0 - red) / (255.0 - INK_RED), 0.0, 1.0)
    # The original art has a soft drop shadow; drop its faint coverage while
    # keeping the antialiased glyph edges.
    coverage = np.clip((coverage - 0.55) / (1.0 - 0.55), 0.0, 1.0)
    alpha = Image.fromarray((coverage * 255).astype("uint8"), "L")
    bbox = alpha.point(lambda value: 255 if value > 8 else 0).getbbox()
    if bbox is None:
        raise SystemExit("图标母版缺少 OZ 字标")
    return alpha.crop(bbox)


def scaled_glyph(source: Image.Image, width_px: int) -> Image.Image:
    height_px = round(source.height * width_px / source.width)
    return source.resize((width_px, height_px), Image.Resampling.LANCZOS)


def canvas_alpha() -> Image.Image:
    width, height = CANVAS_POINTS
    return Image.new("L", (width * PIXELS_PER_POINT, height * PIXELS_PER_POINT), 0)


def save_template(mask: Image.Image, name: str) -> None:
    rgba = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    rgba.putalpha(mask)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / name
    rgba.save(path, optimize=True)
    print(f"已生成 {path.relative_to(ROOT)}（{mask.width}×{mask.height} px，模板图）")


def normal_icon(glyph: Image.Image) -> Image.Image:
    mask = canvas_alpha()
    width_px = round(GLYPH_WIDTH_POINTS * PIXELS_PER_POINT)
    scaled = scaled_glyph(glyph, width_px)
    offset = ((mask.width - scaled.width) // 2, (mask.height - scaled.height) // 2)
    mask.paste(scaled, offset)
    return mask


def active_icon(glyph: Image.Image) -> Image.Image:
    supersample = 8
    width_px = CANVAS_POINTS[0] * PIXELS_PER_POINT
    height_px = CANVAS_POINTS[1] * PIXELS_PER_POINT
    big = Image.new("L", (width_px * supersample, height_px * supersample), 0)
    pill_w = round(ACTIVE_PILL_POINTS[0] * PIXELS_PER_POINT) * supersample
    pill_h = round(ACTIVE_PILL_POINTS[1] * PIXELS_PER_POINT) * supersample
    left = (big.width - pill_w) // 2
    top = (big.height - pill_h) // 2
    ImageDraw.Draw(big).rounded_rectangle(
        [left, top, left + pill_w - 1, top + pill_h - 1],
        radius=round(ACTIVE_RADIUS_POINTS * PIXELS_PER_POINT * supersample),
        fill=255,
    )
    mask = big.resize((width_px, height_px), Image.Resampling.LANCZOS)

    cutout = scaled_glyph(glyph, round(ACTIVE_GLYPH_WIDTH_POINTS * PIXELS_PER_POINT))
    x = (width_px - cutout.width) // 2
    y = (height_px - cutout.height) // 2
    mask.paste(0, (x, y), cutout)
    return mask


def main() -> None:
    glyph = glyph_alpha()
    save_template(normal_icon(glyph), "MenuBarIcon.png")
    save_template(active_icon(glyph), "MenuBarIcon-Active.png")


if __name__ == "__main__":
    main()
