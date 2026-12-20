#!/bin/bash
# Exercise the production renderer on a Mac with Xcode, using only bundled artwork.
set -eu
cd "$(dirname "$0")/.."
run_dir="$(mktemp -d "${TMPDIR:-/tmp}/verify-stamp-infographic.XXXXXX")"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -module-cache-path "${TMPDIR:-/tmp}/stamp-infographic-module-cache" \
    -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -F "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I "$sdk/System/iOSSupport/usr/include" -L "$sdk/System/iOSSupport/usr/lib" \
    StampManageID/Models/{StampRecord,StampIdentification,StampIdentification+Display}.swift \
    StampManageID/Services/{ImageStorage,CurrencyValueService,StampInfographic}.swift \
    scripts/verify_stamp_infographic.swift -o "$run_dir/verify"
"$run_dir/verify" "$run_dir"
