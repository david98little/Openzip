"""Build the Apple-blue macOS icon set from the author's original OZ artwork."""

from pathlib import Path
import subprocess

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Assets"
MASTER = ASSETS / "oz-icon-master.png"
GLYPH_BOX = (158, 360, 866, 660)
INK_RED = 9
BLUE_TOP = (43, 154, 255)
BLUE_BOTTOM = (0, 112, 235)


def glyph_coverage(master: Image.Image) -> Image.Image:
    """Recover the antialiased ink coverage of the original near-black wordmark."""
    crop = master.crop(GLYPH_BOX).convert("RGB")
    coverage = []
    for r, _, _ in crop.get_flattened_data():
        value = max(0.0, min(1.0, (255 - r) / (255 - INK_RED)))
        coverage.append(round(value * 255))
    image = Image.new("L", crop.size)
    image.putdata(coverage)
    return image


def recolor_icon(master: Image.Image) -> Image.Image:
    artwork = master.copy().convert("RGBA")
    mask = glyph_coverage(master)
    pixels = artwork.load()
    x0, y0, x1, y1 = GLYPH_BOX
    width, height = x1 - x0, y1 - y0
    for y in range(y0, y1):
        for x in range(x0, x1):
            coverage = mask.getpixel((x - x0, y - y0)) / 255
            if coverage == 0:
                continue
            t = 0.72 * (y - y0) / (height - 1) + 0.28 * (x - x0) / (width - 1)
            blue = [round(BLUE_TOP[i] + (BLUE_BOTTOM[i] - BLUE_TOP[i]) * t) for i in range(3)]
            pixels[x, y] = tuple(round(255 * (1 - coverage) + blue[i] * coverage) for i in range(3)) + (255,)
    return artwork


CANVAS = 1024
STANDARD_BODY = 824


def normalize_to_macos_icon_grid(artwork: Image.Image) -> Image.Image:
    """Match the 824 px solid-icon footprint used by standard macOS app icons."""
    solid = artwork.getchannel("A").point(lambda value: 255 if value >= 250 else 0).getbbox()
    if solid is None:
        raise SystemExit("图标母版缺少不透明主体")
    left, top, right, bottom = solid
    body = max(right - left, bottom - top)
    scaled_size = round(CANVAS * STANDARD_BODY / body)
    scaled = artwork.resize((scaled_size, scaled_size), Image.Resampling.LANCZOS)
    scaled_solid = scaled.getchannel("A").point(lambda value: 255 if value >= 250 else 0).getbbox()
    if scaled_solid is None:
        raise SystemExit("图标缩放后缺少不透明主体")
    sx0, sy0, sx1, sy1 = scaled_solid
    offset = (
        round((CANVAS - (sx1 - sx0)) / 2 - sx0),
        round((CANVAS - (sy1 - sy0)) / 2 - sy0),
    )
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.alpha_composite(scaled, offset)
    return canvas


def save_icon_set() -> None:
    artwork = normalize_to_macos_icon_grid(recolor_icon(Image.open(MASTER).convert("RGBA")))
    artwork.save(ASSETS / "AppIcon-1024.png")
    iconset = ASSETS / "AppIcon.iconset"
    iconset.mkdir(exist_ok=True)
    sizes = [
        (16, "icon_16x16.png"),
        (32, "icon_16x16@2x.png"),
        (32, "icon_32x32.png"),
        (64, "icon_32x32@2x.png"),
        (128, "icon_128x128.png"),
        (256, "icon_128x128@2x.png"),
        (256, "icon_256x256.png"),
        (512, "icon_256x256@2x.png"),
        (512, "icon_512x512.png"),
        (1024, "icon_512x512@2x.png"),
    ]
    for pixels, name in sizes:
        artwork.resize((pixels, pixels), Image.Resampling.LANCZOS).save(iconset / name)
    subprocess.run(
        ["/usr/bin/iconutil", "-c", "icns", str(iconset), "-o", str(ASSETS / "OpenzipIcon.icns")],
        check=True,
    )
    print("已生成 Apple 蓝 OZ 图标与 OpenzipIcon.icns（标准 824 px 实体栅格）")


def main() -> None:
    master = Image.open(MASTER).convert("RGBA")
    if master.size != (1024, 1024):
        raise SystemExit(f"图标母版必须是 1024×1024，当前为 {master.size}")
    save_icon_set()


if __name__ == "__main__":
    main()
