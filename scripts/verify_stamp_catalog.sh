#!/bin/bash
# Offline regression checks against the shipping catalog, using Xcode and the sample artwork.
set -eu
cd "$(dirname "$0")/.."
run_dir="$(mktemp -d "${TMPDIR:-/tmp}/verify-stamp-catalog.XXXXXX")"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -O -module-cache-path "${TMPDIR:-/tmp}/stamp-catalog-module-cache" \
    -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" \
    StampManageID/Models/{StampRecord,StampIdentification,StampIdentification+Display}.swift \
    StampManageID/Services/{ImageStorage,CurrencyValueService,StampCatalog,StampFingerprint,StampVisualMatcher}.swift \
    scripts/verify_stamp_catalog.swift -o "$run_dir/verify"
ln -s "$PWD/StampManageID/Resources/cerveau.db" "$run_dir/cerveau.db"
"$run_dir/verify" "StampManageID/Resources/Assets.xcassets"

# Optional second pass. Point STAMP_CATALOG_IMAGES at the numbered country folders.
if [[ -n "${STAMP_CATALOG_IMAGES:-}" ]]; then
    for name in StampVisual StampAppearance StampSurcharge; do
        ln -s "$PWD/StampManageID/Resources/$name.idx" "$run_dir/$name.idx"
    done
    "$run_dir/verify" "StampManageID/Resources/Assets.xcassets" "$STAMP_CATALOG_IMAGES"
fi
