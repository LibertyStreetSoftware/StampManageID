from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parent

JOBS = [
    (
        Path("/Users/pauldembowski/Downloads/s-l960.jpg"),
        ROOT / "s-l960-chroma.png",
        ROOT / "s-l960-transparent.png",
        [(8, 13, 219, 219), (229, 14, 431, 215)],
    ),
    (
        Path("/Users/pauldembowski/Downloads/s-l1600-79.jpg"),
        ROOT / "s-l1600-79-chroma.png",
        ROOT / "s-l1600-79-transparent.png",
        [(51, 52, 1127, 1138)],
    ),
    (
        Path("/Users/pauldembowski/Downloads/s-l1600-77.jpg"),
        ROOT / "s-l1600-77-chroma.png",
        ROOT / "s-l1600-77-transparent.png",
        [(50, 50, 1119, 1137)],
    ),
]


for original_path, _chroma_path, output_path, ellipses in JOBS:
    original = Image.open(original_path).convert("RGBA")

    # Coins are circular opaque objects. Draw their measured physical rims at
    # 4x resolution, then downsample for a clean antialiased edge. This removes
    # scanner shadows while preserving the original JPEG pixels inside each rim.
    scale = 4
    alpha = Image.new("L", (original.width * scale, original.height * scale), 0)
    draw = ImageDraw.Draw(alpha)
    for left, top, right, bottom in ellipses:
        draw.ellipse(
            (left * scale, top * scale, right * scale, bottom * scale),
            fill=255,
        )
    alpha = alpha.resize(original.size, Image.Resampling.LANCZOS)

    original.putalpha(alpha)
    original.save(output_path, "PNG", optimize=True)
    print(f"Wrote {output_path} ({original.width}x{original.height})")
