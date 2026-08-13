from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "sources"
OUTPUT = ROOT / "generez-rapports-graphiques-13-inch-ipad-fr.png"
WIDTH, HEIGHT = 2064, 2752
HEADER_HEIGHT = 720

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


def rounded_screen(screen, size, radius):
    screen = cover(screen, size)
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=255
    )
    screen.putalpha(mask)
    return screen


def main():
    # Cool charcoal-to-blue background matches the other French App Store exports.
    canvas = Image.new("RGBA", (WIDTH, HEIGHT), (12, 14, 17, 255))
    background = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    background_draw = ImageDraw.Draw(background)
    for y in range(HEIGHT):
        progress = y / HEIGHT
        red = round(22 - 9 * progress)
        green = round(45 - 29 * progress)
        blue = round(59 - 38 * progress)
        background_draw.line((0, y, WIDTH, y), fill=(red, green, blue, 255))
    canvas = Image.alpha_composite(canvas, background)

    collage = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    placements = [
        (STAMP_SOURCES[0], (500, 610), -9, 0.40, (-70, 14)),
        (STAMP_SOURCES[1], (650, 405), 2, 0.35, (650, -30)),
        (STAMP_SOURCES[2], (530, 600), 8, 0.40, (1580, -20)),
        (STAMP_SOURCES[3], (590, 365), -5, 0.38, (1030, 390)),
        (STAMP_SOURCES[4], (250, 300), 8, 0.46, (1640, 415)),
    ]
    for path, size, angle, opacity, position in placements:
        collage.alpha_composite(stamp_layer(path, size, angle, opacity), position)
    canvas = Image.alpha_composite(canvas, collage)

    veil = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    veil_draw = ImageDraw.Draw(veil)
    for y in range(HEADER_HEIGHT):
        alpha = round(58 + 28 * (y / HEADER_HEIGHT))
        veil_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, veil)

    headline = "Générez Des Rapports\nEt Des Graphiques Pour\nDocumenter Votre Collection"
    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 118
    )
    draw = ImageDraw.Draw(canvas)
    position = (74, 92)
    draw.multiline_text(
        (position[0] + 7, position[1] + 9),
        headline,
        font=font,
        fill=(0, 0, 0, 235),
        spacing=14,
    )
    draw.multiline_text(
        position,
        headline,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=14,
    )

    # Large clean, straight-on iPad mini mockup with the exact supplied French UI.
    tablet_width = 1480
    tablet_height = 2130
    tablet_x = (WIDTH - tablet_width) // 2
    tablet_y = 595

    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle(
        (
            tablet_x - 36,
            tablet_y + 34,
            tablet_x + tablet_width + 36,
            tablet_y + tablet_height + 66,
        ),
        radius=145,
        fill=(0, 0, 0, 170),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(32))
    canvas = Image.alpha_composite(canvas, shadow)

    frame = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    frame_draw = ImageDraw.Draw(frame)
    frame_draw.rounded_rectangle(
        (tablet_x, tablet_y, tablet_x + tablet_width, tablet_y + tablet_height),
        radius=118,
        fill=(5, 5, 6, 255),
        outline=(105, 109, 114, 255),
        width=8,
    )
    frame_draw.rounded_rectangle(
        (
            tablet_x + 24,
            tablet_y + 24,
            tablet_x + tablet_width - 24,
            tablet_y + tablet_height - 24,
        ),
        radius=98,
        outline=(29, 31, 34, 255),
        width=8,
    )
    canvas = Image.alpha_composite(canvas, frame)

    inset = 40
    screen_size = (tablet_width - inset * 2, tablet_height - inset * 2)
    screen = Image.open(SOURCES / "reports-charts-ipad-fr.png").convert("RGBA")
    screen = rounded_screen(screen, screen_size, 78)
    canvas.alpha_composite(screen, (tablet_x + inset, tablet_y + inset))

    # A subtle centered camera dot makes the device read as iPad mini hardware.
    hardware = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    hardware_draw = ImageDraw.Draw(hardware)
    hardware_draw.ellipse(
        (WIDTH // 2 - 7, tablet_y + 18, WIDTH // 2 + 7, tablet_y + 32),
        fill=(28, 31, 34, 255),
    )
    canvas = Image.alpha_composite(canvas, hardware)

    canvas.convert("RGB").save(OUTPUT, "PNG", optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
