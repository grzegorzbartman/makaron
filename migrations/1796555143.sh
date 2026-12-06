#!/bin/bash
# Migration: Replace AeroSpace and SketchyBar with Makaron.app
# Makaron.app (menu bar item, ⌥Space panel, tiling and ⌘⇥ on native macOS Spaces) takes over. AeroSpace and
# SketchyBar stop for good (their packages stay installed), their Makaron config links go, the binaries only the
# SketchyBar plugins used are removed, and their makaron.conf variables are dropped.

set -e
error_exit() { echo -e "\033[31mERROR: Migration failed!\033[0m" >&2; exit 1; }
trap error_exit ERR

echo "Running migration: Replace AeroSpace and SketchyBar with Makaron.app"
MAKARON_PATH="${MAKARON_PATH:-$HOME/.local/share/makaron}"
CONF="$HOME/.config/makaron/makaron.conf"

# Without a Makaron.app that can run here, keep AeroSpace and SketchyBar instead of leaving no UI at all.
if [ "${MAKARON_SKIP_SYSTEM_CHECK:-0}" != 1 ] && { [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 27 ] || [ "$(uname -m)" != arm64 ]; }; then
    echo "  ⚠️  Makaron 1.0 needs macOS 27 or later on Apple Silicon; AeroSpace and SketchyBar keep running."
    echo "     Stay on the last release that uses them:"
    echo "     git -C \"$MAKARON_PATH\" reset --hard v0.17.0 && makaron-reinstall"
    exit 1
fi

source "$MAKARON_PATH/bin/makaron-ui-helpers"
stop_legacy_ui

link="$HOME/.config/sketchybar"
if [ -L "$link" ] && [[ "$(readlink "$link")" == *makaron* ]]; then
    rm -f "$link"
    echo "  ✓ Removed the ~/.config/sketchybar link"
fi
rm -rf "$HOME/.config/makaron/generated"
for example in aerospace.user.toml colors.user.sh icons.user.sh sketchybar.user.sh; do
    rm -f "$HOME/.config/makaron/$example.example"
done
for binary in memory-stats cpu-stats storage-stats has-notch screen-info audio-out help-window; do
    rm -f "$MAKARON_PATH/bin/makaron-$binary"
done

if [ -f "$CONF" ]; then
    sed -i '' -E '/^(AEROSPACE_|SKETCHYBAR_|MAKARON_LAYOUT_PROFILE=|FLOAT_ALL_LAYOUT=|BATTERY_LOW_THRESHOLD=)/d' "$CONF"
    echo "  ✓ Dropped AeroSpace and SketchyBar settings from makaron.conf"
    [ -f "$MAKARON_PATH/install/makaron-conf.sh" ] && source "$MAKARON_PATH/install/makaron-conf.sh"
fi

source "$MAKARON_PATH/install/desktop/makaron-app.sh"
if [ "$(get_ui_mode)" = "full" ]; then
    apply_macos_full_settings
    start_makaron_app || true
fi

echo "Migration completed successfully"
