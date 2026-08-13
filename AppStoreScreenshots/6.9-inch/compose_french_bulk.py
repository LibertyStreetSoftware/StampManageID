from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "sources/french-collection"
OUTPUT = ROOT / "identifiez-plusieurs-timbres-6.9-fr.png"
WIDTH, HEIGHT = 1320, 2868
HEADER_HEIGHT = 690

STAMP_SOURCES = [
    SOURCES / "s-l1600-4.jpg",
    SOURCES / "airmail-1918.png",
    SOURCES / "3.jpg",
    SOURCES / "49.jpg",
    SOURCES / "312.jpg",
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
    canvas = Image.new("RGBA", (WIDTH, HEIGHT), (12, 14, 17, 255))

    # Cool charcoal-to-blue backdrop echoes the application's header color.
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
        (STAMP_SOURCES[0], (390, 475), -11, 0.43, (-65, 32)),
        (STAMP_SOURCES[1], (440, 280), 7, 0.42, (900, 45)),
        (STAMP_SOURCES[2], (390, 250), -5, 0.43, (485, 22)),
        (STAMP_SOURCES[3], (205, 245), 9, 0.50, (1050, 365)),
        (STAMP_SOURCES[4], (520, 330), 3, 0.39, (560, 350)),
    ]
    for path, size, angle, opacity, position in placements:
        collage.alpha_composite(stamp_layer(path, size, angle, opacity), position)
    canvas = Image.alpha_composite(canvas, collage)

    # A light veil under the title preserves contrast without hiding the stamps.
    veil = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    veil_draw = ImageDraw.Draw(veil)
    for y in range(HEADER_HEIGHT):
        alpha = round(50 + 32 * (y / HEADER_HEIGHT))
        veil_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, veil)

    headline = "Identifiez\nPlusieurs Timbres\nÀ La Fois"
    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 124
    )
    draw = ImageDraw.Draw(canvas)
    position = (62, 112)
    draw.multiline_text(
        (position[0] + 6, position[1] + 8),
        headline,
        font=font,
        fill=(0, 0, 0, 235),
        spacing=8,
    )
    draw.multiline_text(
        position,
        headline,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=8,
    )

    # Clean, straight-on iPhone mockup with the exact supplied French UI.
    phone_width = 1000
    phone_height = 2168
    phone_x = (WIDTH - phone_width) // 2
    phone_y = 590
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle(
        (phone_x - 25, phone_y + 28, phone_x + phone_width + 25, phone_y + phone_height + 58),
        radius=145,
        fill=(0, 0, 0, 150),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    canvas = Image.alpha_composite(canvas, shadow)

    frame = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    frame_draw = ImageDraw.Draw(frame)
    frame_draw.rounded_rectangle(
        (phone_x, phone_y, phone_x + phone_width, phone_y + phone_height),
        radius=128,
        fill=(5, 5, 6, 255),
        outline=(94, 98, 102, 255),
        width=6,
    )
    frame_draw.rounded_rectangle(
        (phone_x + 20, phone_y + 20, phone_x + phone_width - 20, phone_y + phone_height - 20),
        radius=110,
        outline=(31, 32, 34, 255),
        width=8,
    )
    canvas = Image.alpha_composite(canvas, frame)

    inset = 34
    screen_size = (phone_width - inset * 2, phone_height - inset * 2)
    screen = Image.open(SOURCES / "bulk-screen.png").convert("RGBA")
    screen = rounded_screen(screen, screen_size, 92)
    canvas.alpha_composite(screen, (phone_x + inset, phone_y + inset))

    # Add a subtle earpiece/island treatment without obscuring the supplied status bar.
    hardware = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    hardware_draw = ImageDraw.Draw(hardware)
    hardware_draw.rounded_rectangle(
        (WIDTH // 2 - 110, phone_y + 42, WIDTH // 2 + 110, phone_y + 92),
        radius=26,
        fill=(0, 0, 0, 245),
    )
    canvas = Image.alpha_composite(canvas, hardware)

    canvas.convert("RGB").save(OUTPUT, "PNG", optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
