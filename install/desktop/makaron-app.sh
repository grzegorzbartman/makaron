#!/bin/bash
# Makaron.app (app/): the top bar, tiling, and ⌘⇥ on native macOS Spaces, plus the small Swift helpers in src/.
# Sourced by install/mandatory.sh, makaron-update, and the migration that replaced AeroSpace and SketchyBar.

MAKARON_PATH="${MAKARON_PATH:-$HOME/.local/share/makaron}"
MAKARON_APP="${MAKARON_APP:-$HOME/Applications/Makaron.app}"
MAKARON_APP_LABEL="io.github.grzegorzbartman.makaron"
MAKARON_APP_PLIST="$HOME/Library/LaunchAgents/$MAKARON_APP_LABEL.plist"
MAKARON_APP_BUILD_STATE="$HOME/.local/state/makaron/app-build"

for _helper in dock menubar help_window; do
    _source="$MAKARON_PATH/src/$_helper.swift"
    _binary="$MAKARON_PATH/bin/makaron-${_helper//_/-}"
    [ -f "$_source" ] || continue
    [ -x "$_binary" ] && [ "$_binary" -nt "$_source" ] && continue
    echo "Compiling $_helper..."
    swiftc -O -o "$_binary" "$_source" 2>/dev/null || echo "Warning: failed to compile $_helper.swift"
done
unset _helper _source _binary

# The tree hash of app/ at the installed build; a rebuild is needed only when it changes.
_makaron_app_source_id() {
    git -C "$MAKARON_PATH" rev-parse HEAD:app 2>/dev/null || echo "dirty-$(date +%s)"
}

install_makaron_app() {
    if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 27 ] || [ "$(uname -m)" != arm64 ]; then
        echo "⚠️  Makaron.app needs macOS 27 or later on Apple Silicon, skipping it"
        return 1
    fi
    local source_id
    source_id="$(_makaron_app_source_id)"
    if [ -x "$MAKARON_APP/Contents/MacOS/Makaron" ] && [ "$(cat "$MAKARON_APP_BUILD_STATE" 2>/dev/null)" = "$source_id" ] \
        && [ -z "$(git -C "$MAKARON_PATH" status --porcelain -- app 2>/dev/null)" ]; then
        echo "Makaron.app is up to date"
        return 0
    fi

    [ "${MAKARON_ADHOC:-0}" = 1 ] || bash "$MAKARON_PATH/app/signing-cert.sh" ||
        echo "Warning: no signing certificate, Accessibility must be granted again after every update"
    echo "Building Makaron.app..."
    if ! bash "$MAKARON_PATH/app/build.sh"; then
        echo "❌ Failed to build Makaron.app"
        return 1
    fi

    local built="$MAKARON_PATH/app/build/Makaron.app" old_req new_req was_running=false
    launchctl print "gui/$(id -u)/$MAKARON_APP_LABEL" >/dev/null 2>&1 && was_running=true
    launchctl bootout "gui/$(id -u)/$MAKARON_APP_LABEL" 2>/dev/null || true
    pkill -x Makaron 2>/dev/null || true
    # macOS ties Accessibility to the signature. After a change the old switch in Settings stays on but no
    # longer applies, so reset Makaron's own entry and let macOS ask again for this build.
    old_req=$(codesign -dr - "$MAKARON_APP" 2>/dev/null | grep designated || true)
    new_req=$(codesign -dr - "$built" 2>/dev/null | grep designated || true)
    [ "$old_req" != "$new_req" ] && { tccutil reset Accessibility "$MAKARON_APP_LABEL" >/dev/null 2>&1 || true; }
    mkdir -p "$(dirname "$MAKARON_APP")" "$(dirname "$MAKARON_APP_PLIST")" "$(dirname "$MAKARON_APP_BUILD_STATE")"
    rm -rf "$MAKARON_APP"
    cp -R "$built" "$MAKARON_APP"
    echo "$source_id" > "$MAKARON_APP_BUILD_STATE"

    # Started by makaron-ui-full; restarted after a crash, not after "Quit Makaron".
    cat > "$MAKARON_APP_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$MAKARON_APP_LABEL</string>
    <key>ProgramArguments</key><array><string>$MAKARON_APP/Contents/MacOS/Makaron</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
EOF
    if [ "$was_running" = true ]; then
        launchctl bootstrap "gui/$(id -u)" "$MAKARON_APP_PLIST" 2>/dev/null || true
    fi
    echo "✓ Makaron.app installed ($MAKARON_APP)"
}

install_makaron_app || true
