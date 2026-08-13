from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SCENE = Path("/Users/pauldembowski/.codex/generated_images/019ff6c2-8f74-7aa3-a339-0b1a4032b0e2/exec-3ff3fffb-f0ed-4526-8e58-19a543bd1554.png")
PHONE_SOURCE = Path("/Users/pauldembowski/Downloads/Screenshot 2026-08-13 at 10.21.29 AM.png")
OUTPUT = ROOT / "whats-hidden-stamp-albums-6.9.png"
STAMP_SOURCES = [
    ROOT / "sources/312.jpg",
    ROOT / "sources/2397c.jpg",
    ROOT / "sources/s-l1600-3.jpg",
    ROOT / "sources/49.jpg",
]

WIDTH, HEIGHT = 1320, 2868


def perspective_coefficients(destination, source):
    matrix = []
    values = []
    for (dx, dy), (sx, sy) in zip(destination, source):
        matrix.append([dx, dy, 1, 0, 0, 0, -sx * dx, -sx * dy])
        matrix.append([0, 0, 0, dx, dy, 1, -sy * dx, -sy * dy])
        values.extend([sx, sy])
    return np.linalg.solve(np.asarray(matrix), np.asarray(values))


def stamp_layer(path, size, angle, opacity):
    stamp = Image.open(path).convert("RGBA")
    stamp.thumbnail(size, Image.Resampling.LANCZOS)
    stamp = stamp.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)

    # Warm and desaturate the supplied stamp so it feels printed into the backdrop.
    warm = Image.new("RGBA", stamp.size, (173, 124, 69, 255))
    stamp = Image.blend(stamp, warm, 0.34)
    alpha = stamp.getchannel("A").point(lambda value: int(value * opacity))
    stamp.putalpha(alpha)
    return stamp


def main():
    scene = Image.open(SCENE).convert("RGB")
    canvas = scene.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS).convert("RGBA")

    # Build a quiet, low-opacity stamp collage in the previously empty upper area.
    collage = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    placements = [
        (STAMP_SOURCES[0], (720, 420), -9, 0.23, (-90, 28)),
        (STAMP_SOURCES[1], (440, 500), 11, 0.19, (910, -52)),
        (STAMP_SOURCES[2], (335, 455), -4, 0.25, (780, 305)),
        (STAMP_SOURCES[3], (250, 330), 7, 0.28, (98, 372)),
    ]
    for path, size, angle, opacity, position in placements:
        stamp = stamp_layer(path, size, angle, opacity)
        collage.alpha_composite(stamp, position)
    canvas = Image.alpha_composite(canvas, collage)

    # Keep the headline readable without losing the newly visible stamp texture.
    shade = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shade_draw = ImageDraw.Draw(shade)
    for y in range(0, 650):
        alpha = max(0, int(58 * (1 - y / 650)))
        shade_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, shade)

    # Transplant the complete, already-correct phone from the supplied onboarding image.
    # The screen, bezel, reflections, and perspective remain one preserved source object.
    phone_source_full = Image.open(PHONE_SOURCE).convert("RGBA")
    crop_box = (650, 585, 1040, 1330)
    phone_source = phone_source_full.crop(crop_box)
    source_phone = [(71, 9), (377, 28), (320, 731), (9, 699)]
    destination_phone = [(803, 1439), (1137, 1465), (1082, 2041), (793, 2012)]
    phone_coeffs = perspective_coefficients(destination_phone, source_phone)

    phone_mask = Image.new("L", phone_source.size, 0)
    mask_draw = ImageDraw.Draw(phone_mask)
    # Trace the phone's real silhouette; the inset control points exclude the
    # library and face pixels that sit inside its loose bounding quadrilateral.
    phone_outline = [
        (94, 9), (349, 23), (375, 43), (377, 73),
        (323, 686), (307, 722), (278, 731), (46, 707),
        (18, 691), (9, 659), (66, 58), (76, 25),
    ]
    mask_draw.polygon(phone_outline, fill=255)
    phone_mask = phone_mask.filter(ImageFilter.GaussianBlur(0.7))
    phone_source.putalpha(phone_mask)

    warped_phone = phone_source.transform(
        (WIDTH, HEIGHT),
        Image.Transform.PERSPECTIVE,
        phone_coeffs,
        resample=Image.Resampling.BICUBIC,
        fillcolor=(0, 0, 0, 0),
    )
    canvas = Image.alpha_composite(canvas, warped_phone)

    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Black.ttf", 128)
    headline = "What's Hidden\nIn Your Stamp\nAlbums?"
    left, top = 72, 150

    # A restrained shadow keeps the exact headline crisp over the photographic scene.
    draw.multiline_text(
        (left + 4, top + 6),
        headline,
        font=font,
        fill=(0, 0, 0, 220),
        spacing=12,
        align="left",
    )
    draw.multiline_text(
        (left, top),
        headline,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=12,
        align="left",
    )

    canvas.convert("RGB").save(OUTPUT, "PNG", optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
