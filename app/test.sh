#!/bin/bash
# Tests for the Spaces model, the bar layout, the frames and the tiling tree. Builds every source except main.swift.
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build
sources=()
for file in src/*.swift; do [ "$file" = src/main.swift ] || sources+=("$file"); done
swiftc -target arm64-apple-macos27 -framework AppKit \
    -F "$(xcrun --show-sdk-path)/System/Library/PrivateFrameworks" -framework SkyLight \
    "${sources[@]}" tests/main.swift -o build/tests
build/tests
