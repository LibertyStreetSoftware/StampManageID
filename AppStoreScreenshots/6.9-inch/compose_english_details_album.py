from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
SOURCES = ROOT / "sources/english-batch"
OUTPUT = ROOT / "detailed-stamp-info-6.9-en.png"
WIDTH, HEIGHT = 1320, 2868
HEADER_HEIGHT = 760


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


def main():
    album = Image.open(SOURCES / "stamp-album.png").convert("RGBA")
    album = cover(album, (WIDTH, HEIGHT))
    album = ImageEnhance.Color(album).enhance(0.78)
    album = ImageEnhance.Contrast(album).enhance(0.92)
    canvas = album

    # Global tint keeps the colorful album visible while supporting the white UI.
    tint = Image.new("RGBA", canvas.size, (5, 11, 15, 108))
    canvas = Image.alpha_composite(canvas, tint)

    # Stronger header veil keeps the long ivory title dominant.
    veil = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    veil_draw = ImageDraw.Draw(veil)
    for y in range(HEADER_HEIGHT):
        alpha = round(120 - 18 * (y / HEADER_HEIGHT))
        veil_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, veil)

    headline = "Detailed Info About\nEach Stamp -\nEstimated Value,\nRarity & More"
    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 96
    )
    draw = ImageDraw.Draw(canvas)
    position = (140, 72)
    draw.multiline_text(
        (position[0] + 7, position[1] + 9),
        headline,
        font=font,
        fill=(0, 0, 0, 235),
        spacing=9,
    )
    draw.multiline_text(
        position,
        headline,
        font=font,
        fill=(255, 244, 210, 255),
        spacing=9,
    )

    # Clean, straight-on iPhone mockup with the exact supplied English UI.
    # Widen the device so the source screen fits without cropping its left edge.
    # The resulting viewport closely matches the supplied screenshot's aspect ratio.
    phone_width = 1040
    phone_height = 2160
    phone_x = (WIDTH - phone_width) // 2
    phone_y = 655

    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle(
        (
            phone_x - 26,
            phone_y + 30,
            phone_x + phone_width + 26,
            phone_y + phone_height + 60,
        ),
        radius=148,
        fill=(0, 0, 0, 170),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    canvas = Image.alpha_composite(canvas, shadow)

    frame = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    frame_draw = ImageDraw.Draw(frame)
    frame_draw.rounded_rectangle(
        (phone_x, phone_y, phone_x + phone_width, phone_y + phone_height),
        radius=130,
        fill=(5, 5, 6, 255),
        outline=(101, 104, 109, 255),
        width=7,
    )
    frame_draw.rounded_rectangle(
        (
            phone_x + 20,
            phone_y + 20,
            phone_x + phone_width - 20,
            phone_y + phone_height - 20,
        ),
        radius=110,
        outline=(30, 31, 34, 255),
        width=8,
    )
    canvas = Image.alpha_composite(canvas, frame)

    inset = 34
    screen_size = (phone_width - inset * 2, phone_height - inset * 2)
    screen = Image.open(SOURCES / "details-screen.png").convert("RGBA")
    screen = rounded_screen(screen, screen_size, 92)
    canvas.alpha_composite(screen, (phone_x + inset, phone_y + inset))

    hardware = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    hardware_draw = ImageDraw.Draw(hardware)
    hardware_draw.rounded_rectangle(
        (WIDTH // 2 - 112, phone_y + 43, WIDTH // 2 + 112, phone_y + 94),
        radius=27,
        fill=(0, 0, 0, 246),
    )
    canvas = Image.alpha_composite(canvas, hardware)

    canvas.convert("RGB").save(OUTPUT, "PNG", optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
