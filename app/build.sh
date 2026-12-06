#!/bin/bash
# Builds app/build/Makaron.app with swiftc (no Xcode project).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Makaron.app
IDENTITY="${MAKARON_SIGN_IDENTITY:-makaron local signing}"
VERSION=$(git describe --tags --always 2>/dev/null || echo dev)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp Resources/* "$APP/Contents/Resources/"
plutil -replace CFBundleShortVersionString -string "${VERSION#v}" "$APP/Contents/Info.plist"
# shellcheck disable=SC2086 # SWIFT_FLAGS is a list of flags
swiftc -O ${SWIFT_FLAGS:-} -target arm64-apple-macos27 -framework AppKit \
    -F "$(xcrun --show-sdk-path)/System/Library/PrivateFrameworks" -framework SkyLight \
    src/*.swift -o "$APP/Contents/MacOS/Makaron"

# A stable certificate keeps the Accessibility grant across rebuilds; ad-hoc loses it every time.
if grep -F "\"$IDENTITY\"" >/dev/null < <(security find-identity -p codesigning); then
    codesign --force --sign "$IDENTITY" "$APP"
else
    echo "note: no \"$IDENTITY\" certificate, signing ad-hoc (Accessibility must be re-granted after each build)"
    codesign --force --sign - "$APP"
fi
echo "built $APP"
