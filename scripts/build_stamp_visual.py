"""Build StampVisual.idx, StampAppearance.idx and StampSurcharge.idx from StampManage's Images/<CountryID>/<Scott>.jpg.

On macOS with Xcode, from the project root:
    python3 scripts/build_stamp_visual.py /path/to/Images --output StampManageID/Resources/StampVisual.idx

Rebuild after replacing cerveau.db. The database hash protects against stale
row numbers. The fixed centering vector is shared with the app via the index.
To change the projection or image transform, update the index format version
and both readers. The companion stores two edge counts and one ink byte
per entry. Its header binds those measurements to the visual index.
The sparse surcharge file contains ink measurements for competing surcharges.
Use --surcharges-only to refresh it against an existing visual index.
The original catalog pictures stay outside the app.
"""
import argparse
import concurrent.futures
import hashlib
import os
import re
from pathlib import Path
import sqlite3
import struct
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
APP = HERE.parent / "StampManageID"
CENTER = HERE / "stamp-visual-center.f32"
# Mislabeled scans. Replacements under those same names are eligible.
EXCLUDE = {
    "43/7.jpg": "d36a2d9f5c86e8e363e8e94c4f75f7e9c0005094249d3721a78d9d1afdc442cf",
    "43/15.jpg": "8f1d80a9feac470aa160590c22aa4c35adb84996189ece9662e3eacc29e94e1b",
    "850/96.jpg": "3a0259ed24e9afe2cf002b9d6eb350e8422154d15a7ea4c578d62eed20cdcf83",
    "890/1586.jpg": "34629d3e6e40b0d9a15769191fca57659ee3251fad6e80ebea69dc1b06e091b6",
}


def images(root, database):
    rows = {}
    db = sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)
    try:
        for key, country, number in db.execute(
            "SELECT rowid,CountryID,ScottNum FROM Varieties WHERE ScottNum IS NOT NULL ORDER BY rowid"
        ):
            if number.strip():
                rows.setdefault(country, {}).setdefault(number.strip().upper(), key)
    finally:
        db.close()
    seen = set()
    for folder in sorted(root.iterdir()):
        if not folder.name.isdigit() or not folder.is_dir():
            continue
        country = rows.get(int(folder.name))
        if not country:
            continue
        for image in sorted(folder.iterdir()):
            if image.name.startswith(".") or image.suffix.lower() != ".jpg" or image.stem.lower().endswith("_thumb"):
                continue
            key = country.get(image.stem.strip().upper())
            if not key or key in seen:
                continue
            relative = image.relative_to(root).as_posix()
            bad = EXCLUDE.get(relative.lower())
            if bad and hashlib.sha256(image.read_bytes()).hexdigest() == bad:
                continue
            seen.add(key)
            yield f"{key}\t{relative}"


def assemble(db_hash, files, output, expected):
    records = {}
    for file in files:
        for key, bits in struct.iter_unpack("<I131s", file.read_bytes()):
            if key in records:
                raise ValueError(f"Duplicate row {key}")
            records[key] = bits
    keys = sorted(records)
    payload = bytearray(CENTER.read_bytes())
    if len(payload) != 3072 or not keys or len(keys) != expected:
        raise ValueError("Invalid projection center or incomplete index")
    payload.extend(struct.pack(f"<{len(keys)}I", *keys))
    appearance = bytearray()
    for key in keys:
        payload.extend(records[key][:128])
        appearance.extend(records[key][128:])
    header = struct.pack("<8sII32s32s", b"SMVIS001", 2, len(keys), db_hash, hashlib.sha256(payload).digest())
    name = "StampAppearance.idx" if output.name == "StampVisual.idx" else output.stem + "-appearance.idx"
    details = output.with_name(name)
    companion = b"SMAPP001" + header[48:80] + hashlib.sha256(appearance).digest()
    write_index(output, header, payload)
    write_index(details, companion, appearance)


def write_index(output, header, payload):
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        temp.write(header)
        temp.write(payload)
    os.replace(temp.name, output)
    print(f"Wrote {output} ({output.stat().st_size:,} bytes)")


def build_surcharges(database, root, output, work, tool):
    visual = output.read_bytes()
    n = struct.unpack_from("<I", visual, 12)[0]
    if (visual[:8] != b"SMVIS001" or len(visual) != 3152 + 132 * n
            or hashlib.sha256(database.read_bytes()).digest() != visual[16:48]
            or hashlib.sha256(visual[80:]).digest() != visual[48:80]):
        raise ValueError("Rebuild the visual index before generating surcharge measurements")
    keys = {key: i for i, key in enumerate(struct.unpack_from(f"<{n}I", visual, 3152))}
    groups = {}
    db = sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)
    try:
        for key, country, number, face in db.execute(
                "SELECT rowid,CountryID,ScottNum,VarietyDenomination FROM Varieties "
                "WHERE VarietyDenomination LIKE '%on%' ORDER BY rowid"):
            if not (number and re.fullmatch(r"[0-9]+", number)):
                continue
            value = "".join(face.lower().split())
            if re.fullmatch(r"[0-9][^+]*on[0-9][^+]*", value):
                groups.setdefault((country, value), []).append((key, f"{country}/{number}.jpg"))
    finally:
        db.close()
    # Only two-way comparisons with both original photos can qualify.
    lines = [f"{key}\t{file}" for rows in groups.values()
             if len(rows) == 2 and all(k in keys for k, _ in rows) for key, file in rows]
    listing, raw = work / "surcharges.txt", work / "surcharges.bin"
    listing.write_text("\n".join(lines), encoding="utf-8")
    subprocess.run([tool, root, "--surcharges", listing, raw], check=True)
    measurements = {}
    for key, fingerprint, value in struct.iter_unpack("<I64s51s", raw.read_bytes()):
        offset = 3152 + 4 * n + 128 * keys[key] + 64
        if visual[offset:offset + 64] != fingerprint:
            raise ValueError(f"Reference photo changed for row {key}, rebuild the visual index")
        measurements[key] = value
    paired = {}
    for rows in groups.values():
        if len(rows) == 2 and all(k in measurements for k, _ in rows):
            a, b = (k for k, _ in rows)
            if measurements[a][0] == measurements[b][0]:
                paired[a], paired[b] = measurements[a], measurements[b]
    data = b"".join(struct.pack("<I", k) + paired[k] for k in sorted(paired))
    name = "StampSurcharge.idx" if output.name == "StampVisual.idx" else output.stem + "-surcharge.idx"
    header = b"SMSUR001" + visual[48:80] + hashlib.sha256(data).digest()
    write_index(output.with_name(name), header, data)


def build(args, work):
    database = args.database.resolve()
    root = args.images.resolve()
    if args.output.suffix != ".idx" or args.jobs < 1:
        raise ValueError("Specify an .idx output file and at least one job")
    db_hash = hashlib.sha256(database.read_bytes()).digest()
    tool = work / "fingerprints"
    subprocess.run(["xcrun", "swiftc", "-O", "-module-cache-path", work / "cache",
                    APP / "Services/StampFingerprint.swift", HERE / "BuildStampVisual.swift", "-o", tool],
                   check=True)
    if args.surcharges_only:
        build_surcharges(database, root, args.output, work, tool)
        return
    manifest = list(images(root, database))
    if not manifest:
        raise ValueError("No catalog files matched. Point the command at the Images folder.")
    print(f"{len(manifest):,} linked pictures", flush=True)
    def process(start):
        listing = work / f"{start}.txt"
        output = work / f"{start}.bin"
        listing.write_text("\n".join(manifest[start:start + 3000]), encoding="utf-8")
        subprocess.run([tool, root, CENTER, listing, output], check=True, stdout=subprocess.DEVNULL)
        return output

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        files, skipped = [], []
        for file in pool.map(process, range(0, len(manifest), 3000)):
            files.append(file)
            skipped.extend(file.with_suffix(".bin.failed").read_text(encoding="utf-8").splitlines())
            print(f"{min(len(files)*3000, len(manifest)):,} processed", flush=True)
    for line in skipped:
        print("Skipped", line)
    if hashlib.sha256(database.read_bytes()).digest() != db_hash or len(skipped) > len(manifest) * 0.01:
        raise ValueError("Database changed or too many scans failed, keeping the previous index")
    assemble(db_hash, files, args.output, len(manifest) - len(skipped))
    build_surcharges(database, root, args.output, work, tool)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("images", type=Path)
    parser.add_argument("--database", type=Path, default=APP / "Resources/cerveau.db")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--surcharges-only", action="store_true")
    parser.add_argument("--jobs", type=int, default=4)
    with tempfile.TemporaryDirectory() as tmp:
        build(parser.parse_args(), Path(tmp))
