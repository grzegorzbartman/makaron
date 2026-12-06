#!/bin/bash
# Makaron.app needs exactly one permission: Accessibility (Device Control and Data Access).
# Fail if code that would make macOS ask for screen recording, camera or microphone sneaks in.
set -euo pipefail
cd "$(dirname "$0")"

forbidden='ScreenCaptureKit|SCScreenshot|SCStream|SCShareableContent|CGWindowListCreateImage|CGSHWCaptureWindowList|screencapture|AVFoundation|AVCaptureDevice|AVAudio|CoreAudio'
if grep -nE "$forbidden" src/*.swift build.sh; then
    echo "Forbidden capture API found (Makaron.app must not need Screen Recording, camera or microphone)." >&2
    exit 1
fi
if grep -n 'UsageDescription' Info.plist; then
    echo "Info.plist must not declare any NS…UsageDescription." >&2
    exit 1
fi
echo "permissions guard: ok"
