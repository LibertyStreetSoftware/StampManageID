from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "sources"
OUTPUT = ROOT / "gagnez-du-temps-identifiez-plusieurs-timbres-13-inch-ipad-fr.png"
WIDTH, HEIGHT = 2064, 2752
HEADER_HEIGHT = 740
HEADLINE = "Gagnez Du Temps En\nIdentifiant Plusieurs\nTimbres À La Fois"

STAMP_SOURCES = [
    SOURCES / "background-s-l1600-4.jpg",
    SOURCES / "background-3.jpg",
    SOURCES / "background-312.jpg",
    SOURCES / "background-1142.jpg",
    SOURCES / "background-2397c.jpg",
    SOURCES / "background-49.jpg",
    SOURCES / "background-airmail-1918.png",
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


def rounded_screen(screen, size, radius):
    screen = cover(screen, size)
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=255
    )
    screen.putalpha(mask)
    return screen


def stamp_layer(path, size, angle, opacity):
    stamp = Image.open(path).convert("RGBA")
    stamp.thumbnail(size, Image.Resampling.LANCZOS)
    stamp = stamp.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    stamp = ImageEnhance.Color(stamp).enhance(0.66)
    warm = Image.new("RGBA", stamp.size, (157, 113, 72, 255))
    stamp = Image.blend(stamp, warm, 0.18)
    stamp.putalpha(stamp.getchannel("A").point(lambda value: int(value * opacity)))
    return stamp


def main():
    # Match the established dark navy French screenshot treatment.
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

    # Use only the seven stamp images supplied by the user.
    collage = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    placements = [
        # Left-side column, partially tucked behind the iPad frame.
        (STAMP_SOURCES[0], (450, 560), -8, 0.54, (-90, 650)),
        (STAMP_SOURCES[1], (450, 320), 6, 0.54, (-125, 1230)),
        (STAMP_SOURCES[6], (490, 340), -5, 0.54, (-110, 1800)),
        # Right-side column, staggered to balance the left.
        (STAMP_SOURCES[2], (520, 350), 5, 0.52, (1740, 700)),
        (STAMP_SOURCES[4], (390, 480), -6, 0.54, (1770, 1210)),
        (STAMP_SOURCES[5], (290, 330), 8, 0.58, (1810, 1810)),
        (STAMP_SOURCES[3], (500, 330), -4, 0.54, (1730, 2230)),
    ]
    for path, size, angle, opacity, position in placements:
        collage.alpha_composite(stamp_layer(path, size, angle, opacity), position)
    canvas = Image.alpha_composite(canvas, collage)

    veil = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    veil_draw = ImageDraw.Draw(veil)
    for y in range(HEADER_HEIGHT):
        alpha = round(54 + 30 * (y / HEADER_HEIGHT))
        veil_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, veil)

    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 122
    )
    draw = ImageDraw.Draw(canvas)
    spacing = 12
    bounds = draw.multiline_textbbox(
        (0, 0), HEADLINE, font=font, spacing=spacing, align="center"
    )
    text_width = bounds[2] - bounds[0]
    position = ((WIDTH - text_width) / 2 - bounds[0], 84)
    draw.multiline_text(
        (position[0] + 7, position[1] + 9),
        HEADLINE,
        font=font,
        fill=(0, 0, 0, 235),
        spacing=spacing,
        align="center",
    )
    draw.multiline_text(
        position,
        HEADLINE,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=spacing,
        align="center",
    )

    # Straight-on iPad mini mockup, matching the previous French 13-inch export.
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
    screen = Image.open(
        SOURCES / "bulk-identification-ipad-fr-2026-08-13.png"
    ).convert("RGBA")
    screen = rounded_screen(screen, screen_size, 78)
    canvas.alpha_composite(screen, (tablet_x + inset, tablet_y + inset))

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
