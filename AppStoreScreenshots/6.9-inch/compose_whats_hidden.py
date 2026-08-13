from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent
CLEAN_SCENE = Path(
    "/Users/pauldembowski/.codex/generated_images/019ff6c2-8f74-7aa3-a339-0b1a4032b0e2/exec-e8564cfd-b1b7-4099-9ec1-65cdd8ce4897.png"
)
OUTPUT = ROOT / "whats-hidden-stamp-albums-6.9.png"
OUTPUT_FRENCH = ROOT / "que-cachent-vos-albums-de-timbres-6.9-fr.png"
WIDTH, HEIGHT = 1320, 2868
HEADER_HEIGHT = 670

STAMP_SOURCES = [
    ROOT / "sources/s-l1600-4.jpg",
    ROOT / "sources/2397c.jpg",
    ROOT / "sources/312.jpg",
    ROOT / "sources/49.jpg",
    ROOT / "sources/1142.jpg",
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
    stamp = ImageEnhance.Color(stamp).enhance(0.58)
    warm = Image.new("RGBA", stamp.size, (171, 119, 66, 255))
    stamp = Image.blend(stamp, warm, 0.24)
    alpha = stamp.getchannel("A").point(lambda value: int(value * opacity))
    stamp.putalpha(alpha)
    return stamp


def main():
    clean = Image.open(CLEAN_SCENE).convert("RGBA")

    # Remove the excess regenerated desk at the bottom while preserving the
    # original collector and intact held phone as one photographic subject.
    subject_crop = clean.crop((0, 0, clean.width, 1420))
    subject = cover(subject_crop, (WIDTH, HEIGHT - HEADER_HEIGHT))
    subject = ImageEnhance.Brightness(subject).enhance(1.09)
    subject = ImageEnhance.Contrast(subject).enhance(1.02)

    canvas = Image.new("RGBA", (WIDTH, HEIGHT), (15, 12, 9, 255))
    canvas.alpha_composite(subject, (0, HEADER_HEIGHT))

    # Blend the header into the library without introducing a hard band.
    library_strip = subject.crop((0, 0, WIDTH, 330)).resize(
        (WIDTH, HEADER_HEIGHT), Image.Resampling.LANCZOS
    )
    library_strip = library_strip.filter(ImageFilter.GaussianBlur(10))
    library_strip = ImageEnhance.Brightness(library_strip).enhance(0.74)
    canvas.alpha_composite(library_strip, (0, 0))

    collage = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    placements = [
        (STAMP_SOURCES[0], (380, 470), -10, 0.39, (-70, 36)),
        (STAMP_SOURCES[1], (325, 405), 10, 0.32, (995, -20)),
        (STAMP_SOURCES[2], (470, 335), -4, 0.31, (420, 10)),
        (STAMP_SOURCES[3], (185, 220), 9, 0.43, (1005, 355)),
        (STAMP_SOURCES[4], (370, 265), 6, 0.36, (690, 360)),
    ]
    for path, size, angle, opacity, position in placements:
        collage.alpha_composite(stamp_layer(path, size, angle, opacity), position)
    canvas = Image.alpha_composite(canvas, collage)

    shade = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shade_draw = ImageDraw.Draw(shade)
    for y in range(0, HEADER_HEIGHT):
        distance = abs(y - HEADER_HEIGHT * 0.45) / (HEADER_HEIGHT * 0.55)
        alpha = int(56 + min(1, distance) * 24)
        shade_draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))
    canvas = Image.alpha_composite(canvas, shade)

    # Feather the title-zone/library join so it reads as one continuous scene.
    transition_top = HEADER_HEIGHT - 46
    transition_height = 112
    transition = canvas.crop(
        (0, transition_top, WIDTH, transition_top + transition_height)
    ).filter(ImageFilter.GaussianBlur(12))
    transition_mask = Image.new("L", (WIDTH, transition_height), 0)
    mask_draw = ImageDraw.Draw(transition_mask)
    midpoint = transition_height / 2
    for y in range(transition_height):
        alpha = int(150 * (1 - abs(y - midpoint) / midpoint))
        mask_draw.line((0, y, WIDTH, y), fill=max(0, alpha))
    canvas.paste(transition, (0, transition_top), transition_mask)

    title_layer = canvas.copy()
    font = ImageFont.truetype(
        "/System/Library/Fonts/Supplemental/Arial Black.ttf", 128
    )

    exports = [
        (OUTPUT, "What's Hidden\nIn Your Stamp\nAlbums?", (60, 70)),
        (OUTPUT_FRENCH, "Que cachent\nvos albums de\ntimbres ?", (60, 70)),
    ]
    for output, headline, position in exports:
        localized = title_layer.copy()
        draw = ImageDraw.Draw(localized)
        draw.multiline_text(
            (position[0] + 5, position[1] + 7),
            headline,
            font=font,
            fill=(0, 0, 0, 230),
            spacing=7,
        )
        draw.multiline_text(
            position,
            headline,
            font=font,
            fill=(255, 244, 210, 255),
            spacing=7,
        )
        localized.convert("RGB").save(output, "PNG", optimize=True)
        print(output)


if __name__ == "__main__":
    main()
