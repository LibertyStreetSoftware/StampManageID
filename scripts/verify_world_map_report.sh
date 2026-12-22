#!/bin/bash
# Run the production iOS report renderer on a Mac with Xcode, offline.
set -eu
cd "$(dirname "$0")/.."
run_dir="$(mktemp -d "${TMPDIR:-/tmp}/verify-world-map-report.XXXXXX")"
ln -s "$PWD/StampManageID/Resources/world_countries.json" "$run_dir/world_countries.json"
ln -s "$PWD/StampManageID/Resources/HistoricalFlags" "$run_dir/HistoricalFlags"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -module-cache-path "${TMPDIR:-/tmp}/world-map-report-module-cache" \
    -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" \
    StampManageID/Models/{StampRecord,StampIdentification,StampIdentification+Display}.swift \
    StampManageID/Services/{CurrencyValueService,WorldMapCatalog,WorldMapReport}.swift \
    StampManageID/Utilities/Theme.swift scripts/verify_world_map_report.swift -o "$run_dir/verify"
"$run_dir/verify"
