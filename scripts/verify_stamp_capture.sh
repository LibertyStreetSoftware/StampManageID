#!/bin/bash
# Run on a Mac with Xcode installed. The optional photo regression takes the
# original Dec 9 01.28.30 screenshot, never the user's whole Downloads directory.
set -eu
if [ "$#" -gt 1 ]; then
    echo "Usage: bash $0 [path/to/two-stamp-screenshot.png]" >&2
    exit 2
fi
if [ "$#" -eq 1 ] && [[ "$1" != /* ]]; then set -- "$PWD/$1"; fi
cd "$(dirname "$0")/.."
run_dir="$(mktemp -d "${TMPDIR:-/tmp}/verify-stamp-capture.XXXXXX")"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -O -module-cache-path "${TMPDIR:-/tmp}/stamp-capture-module-cache" \
    -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" \
    StampManageID/Services/StampImageSegmenter.swift scripts/verify_stamp_capture.swift \
    -o "$run_dir/verify"
"$run_dir/verify" "$run_dir" "$@"
