#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/modules
xcrun clang -target "$(uname -m)-apple-macos14.2" -std=c11 -O3 -c Audio/Capture.c -o .build/TestCapture.o
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
xcrun swiftc -D TESTING -import-objc-header Audio/Capture.h .build/TestCapture.o -target "$(uname -m)-apple-macos14.2" -module-cache-path .build/modules "${sources[@]}" Tests/*.swift -o .build/tests
.build/tests "$@"
xcrun clang -std=c11 -O3 Tests/CaptureTests.c .build/TestCapture.o -o .build/capture-tests
.build/capture-tests
