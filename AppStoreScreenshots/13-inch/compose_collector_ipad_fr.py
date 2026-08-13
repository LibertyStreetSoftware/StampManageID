from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "sources"
OUTPUT = ROOT / "que-cachent-vos-albums-de-timbres-13-inch-ipad-fr.png"
WIDTH, HEIGHT = 2064, 2752
HEADER_HEIGHT = 680

STAMP_SOURCES = [
    SOURCES / "s-l1600-4.jpg",
    SOURCES / "312.jpg",
    SOURCES / "2397c.jpg",
    SOURCES / "1142.jpg",
    SOURCES / "49.jpg",
]


def cover(image, size):
    target_width, target_height = size
    scale = max(target_width / image.width, target_height / image.height)
    resized = image.resize(
        (round(image.width * scale), round(image.height * scale)),
        Image.Resampling.LANCZOS,
    )
    left = (resized.width - target_width) // 2
    top = (resized.height - target_height) // 2
    return resized.crop((left, top, left + target_width, top + target_height))


def stamp_layer(path, size, angle, opacity):
    stamp = Image.open(path).convert("RGBA")
    stamp.thumbnail(size, Image.Resampling.LANCZOS)
    stamp = stamp.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    stamp = ImageEnhance.Color(stamp).enhance(0.66)
    warm = Image.new("RGBA", stamp.size, (157, 113, 72, 255))
    stamp = Image.blend(stamp, warm, 0.18)
    stamp.putalpha(stamp.getchannel("A").point(lambda value: int(value * opacity)))
    return stamp


def perspective_coefficients(destination, source):
    # Solve the eight coefficients used by Pillow's perspective transform.
    import numpy as np

    matrix = []
    vector = []
    for (dx, dy), (sx, sy) in zip(destination, source):
        matrix.append([dx, dy, 1, 0, 0, 0, -sx * dx, -sx * dy])
        vector.append(sx)
        matrix.append([0, 0, 0, dx, dy, 1, -sy * dx, -sy * dy])
        vector.append(sy)
    return np.linalg.solve(np.asarray(matrix), np.asarray(vector))


def place_ipad_screen(canvas):
    # Coordinates were measured against the generated 1086 x 1448 base and scaled
    # into the final 2064 x 2752 export. They follow the inside edge of the bezel.
    destination = [
        (1207, 1240),
        (1708, 1254),
        (1653, 1975),
        (1134, 1932),
    ]
    screenshot = Image.open(SOURCES / "bulk-id-ipad-fr.png").convert("RGBA")
    source = [
        (0, 0),
        (screenshot.width - 1, 0),
        (screenshot.width - 1, screenshot.height - 1),
        (0, screenshot.height - 1),
    ]
    coefficients = perspective_coefficients(destination, source)
    warped = screenshot.transform(
        (WIDTH, HEIGHT),
        Image.Transform.PERSPECTIVE,
        coefficients,
        resample=Image.Resampling.BICUBIC,
    )
    mask = Image.new("L", (WIDTH, HEIGHT), 0)
    ImageDraw.Draw(mask).polygon(destination, fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(1.2))
    warped.putalpha(mask)
    return Image.alpha_composite(canvas, warped)


def main():
    base = Image.open(SOURCES / "collector-ipad-base.png").convert("RGBA")
    canvas = cover(base, (WIDTH, HEIGHT))

    # Match the dark stamp-backed title region of the supplied iPhone campaign.
    header = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    header_draw = ImageDraw.Draw(header)
    for y in range(HEADER_HEIGHT):
        progress = y / HEADER_HEIGHT
        alpha = round(168 - 18 * progress)
        header_draw.line((0, y, WIDTH, y), fill=(4, 8, 10, alpha))
    canvas = Image.alpha_composite(canvas, header)

    collage = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    placements = [
        (STAMP_SOURCES[0], (500, 610), -9, 0.34, (-70, 14)),
        (STAMP_SOURCES[1], (650, 405), 2, 0.30, (650, -30)),
        (STAMP_SOURCES[2], (530, 600), 8, 0.34, (1580, -20)),
        (STAMP_SOURCES[3], (590, 365), -5, 0.34, (1030, 350)),
        (STAMP_SOURCES[4], (250, 300), 8, 0.42, (1640, 390)),
    ]
    for path, size, angle, opacity, position in placements:
        collage.alpha_composite(stamp_layer(path, size, angle, opacity), position)
    canvas = Image.alpha_composite(canvas, collage)

    # Preserve the exact supplied French iPad UI inside the held device.
    canvas = place_ipad_screen(canvas)

    headline = "Que cachent vos\nalbums de\ntimbres ?"
    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 178
    )
    draw = ImageDraw.Draw(canvas)
    position = (78, 82)
    draw.multiline_text(
        (position[0] + 8, position[1] + 10),
        headline,
        font=font,
        fill=(0, 0, 0, 230),
        spacing=1,
    )
    draw.multiline_text(
        position,
        headline,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=1,
    )

    canvas.convert("RGB").save(OUTPUT, "PNG", optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
