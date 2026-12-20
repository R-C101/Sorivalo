#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/modules
app=".build/release/Rimlight.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp "Quick Start.txt" "$app/Contents/Resources/"
build_slice() {
    xcrun clang -target "$1-apple-macos14.2" -std=c11 -O3 -c Audio/Capture.c -o ".build/Capture-$1.o"
    xcrun swiftc -import-objc-header Audio/Capture.h ".build/Capture-$1.o" -O -whole-module-optimization -target "$1-apple-macos14.2" -module-cache-path .build/modules Sources/*.swift -o ".build/Rimlight-$1"
}
build_slice arm64 &
apple_pid=$!
build_slice x86_64
wait "$apple_pid"
xcrun lipo -create .build/Rimlight-arm64 .build/Rimlight-x86_64 -output "$app/Contents/MacOS/Rimlight"
.build/Rimlight-"$(uname -m)" --icon
cp .build/Launch.wav "$app/Contents/Resources/Launch.wav"
cp .build/Rimlight.icns "$app/Contents/Resources/Rimlight.icns"
# A consistent Apple signing identity lets macOS recognize local updates.
codesign --force --sign "${RIMLIGHT_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
if [ "${1:-}" = "--stage" ]; then exit 0; fi
./package.sh
