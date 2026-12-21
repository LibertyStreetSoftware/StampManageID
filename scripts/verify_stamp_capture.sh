#!/bin/bash
# Run on a Mac with Xcode installed. Optional inputs: the two-stamp
# screenshot (Dec 9, 01.28.30), Review Stamp screenshot (Dec 20, 10.21.30),
# and square camera guide (Dec 20, 20.01.29).
# Set STAMP_ALBUM_PHOTO to also run the original IMG_6806.HEIC album regression.
# Set STAMP_TILTED_PHOTO to check the original IMG_6807.HEIC against the single-stamp auto-frame.
set -eu
if [[ -n "${STAMP_TILTED_PHOTO:-}" && "$STAMP_TILTED_PHOTO" != /* ]]; then
    export STAMP_TILTED_PHOTO="$PWD/$STAMP_TILTED_PHOTO"
fi
if [[ -n "${STAMP_ALBUM_PHOTO:-}" && "$STAMP_ALBUM_PHOTO" != /* ]]; then
    export STAMP_ALBUM_PHOTO="$PWD/$STAMP_ALBUM_PHOTO"
fi
if [ "$#" -gt 3 ]; then
    echo "Usage: bash $0 [path/to/two-stamp-screenshot.png [path/to/review-screenshot.png [path/to/guide-screenshot.png]]]" >&2
    exit 2
fi
samples=()
for file in "$@"; do
    if [[ "$file" = /* ]]; then samples+=("$file"); else samples+=("$PWD/$file"); fi
done
cd "$(dirname "$0")/.."
run_dir="$(mktemp -d "${TMPDIR:-/tmp}/verify-stamp-capture.XXXXXX")"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -O -module-cache-path "${TMPDIR:-/tmp}/stamp-capture-module-cache" \
    -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" \
    StampManageID/Services/StampImageSegmenter.swift StampManageID/Services/StampCaptureCheck.swift \
    StampManageID/Services/StampImageEditor.swift StampManageID/Services/StampCenteringAnalyzer.swift \
    StampManageID/Services/ImageStorage.swift scripts/verify_stamp_capture.swift \
    -o "$run_dir/verify"
"$run_dir/verify" "$run_dir" ${samples[@]+"${samples[@]}"}
