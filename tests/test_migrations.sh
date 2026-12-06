#!/bin/bash
# Self-contained migrations: effect + idempotency in a throwaway HOME

SWIPE="$REPO/migrations/1793443471.sh"
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/.local/share/aerospace-swipe" "$HOME/.config/aerospace-swipe"
echo '<plist/>' > "$HOME/Library/LaunchAgents/com.acsandmann.swipe.plist"
printf 'AEROSPACE_GAP_SIZE=20\nAEROSPACE_SWIPE_FINGERS=4\nAEROSPACE_SWIPE_NATURAL=true\n' > "$HOME/.config/makaron/makaron.conf"

bash "$SWIPE" >/dev/null && pass "swipe cleanup runs" || fail "swipe cleanup failed"
[ ! -e "$HOME/Library/LaunchAgents/com.acsandmann.swipe.plist" ] && [ ! -e "$HOME/.local/share/aerospace-swipe" ] \
    && pass "swipe files removed" || fail "swipe files left behind"
assert_not_contains "$HOME/.config/makaron/makaron.conf" "AEROSPACE_SWIPE_" "swipe vars removed"
assert_contains "$HOME/.config/makaron/makaron.conf" "AEROSPACE_GAP_SIZE=20" "other user values kept"
bash "$SWIPE" >/dev/null && pass "swipe cleanup idempotent" || fail "second run failed"

# makaron-migrate: runs only pending migrations from MAKARON_PATH, real ANSI colors
STATE="$HOME/.local/state/makaron/migrations"
mkdir -p "$STATE"
for f in "$REPO"/migrations/*.sh; do [ "$f" = "$SWIPE" ] || touch "$STATE/$(basename "$f")"; done
OUT="$HOME/migrate.out"
/bin/bash "$REPO/bin/makaron-migrate" > "$OUT" 2>&1
assert_contains "$OUT" "Running migration (1793443471)" "makaron-migrate runs the pending migration"
[ -f "$STATE/1793443471.sh" ] && pass "pending migration marked completed" || fail "state file missing"
assert_not_contains "$OUT" '\e[' "no literal \\e escapes (bash 3.2)"
/bin/bash "$REPO/bin/makaron-migrate" > "$OUT" 2>&1
assert_not_contains "$OUT" "Running migration (" "second run has nothing pending"

# AeroSpace/SketchyBar -> Makaron.app: links, examples, binaries, and conf variables go; user values stay
SWITCH="$(ls "$REPO"/migrations/*.sh | tail -1)"
FAKE="$HOME/fake-makaron"
mkdir -p "$FAKE/bin" "$FAKE/install/desktop" "$HOME/.config/makaron/generated" "$HOME/sketchybar-config"
cat > "$FAKE/bin/makaron-ui-helpers" <<'STUB'
stop_legacy_ui() { echo "legacy stopped" >> "$HOME/calls"; }
get_ui_mode() { echo stop; }
STUB
echo 'echo "app installed" >> "$HOME/calls"' > "$FAKE/install/desktop/makaron-app.sh"
touch "$FAKE/bin/makaron-cpu-stats" "$FAKE/bin/makaron-help-window" "$HOME/.config/makaron/aerospace.user.toml.example"
ln -s "$FAKE/configs/sketchybar" "$HOME/.config/sketchybar"
printf 'AEROSPACE_GAP_SIZE=12\nSKETCHYBAR_HEIGHT=40\nMAKARON_LAYOUT_PROFILE=auto\nCPU_ALERT_THRESHOLD=70\nMAKARON_CHANNEL=edge\n' > "$HOME/.config/makaron/makaron.conf"
MAKARON_PATH="$FAKE" MAKARON_SKIP_SYSTEM_CHECK=1 bash "$SWITCH" >/dev/null && pass "switch migration runs" || fail "switch migration failed"
assert_contains "$HOME/calls" "legacy stopped" "AeroSpace and SketchyBar stopped"
assert_contains "$HOME/calls" "app installed" "Makaron.app installed"
[ ! -e "$HOME/.config/sketchybar" ] && [ ! -e "$HOME/.config/makaron/generated" ] && pass "SketchyBar link and generated config removed" || fail "links left behind"
[ ! -e "$FAKE/bin/makaron-cpu-stats" ] && [ ! -e "$HOME/.config/makaron/aerospace.user.toml.example" ] && pass "old binaries and examples removed" || fail "old files left behind"
assert_not_contains "$HOME/.config/makaron/makaron.conf" "AEROSPACE_" "AeroSpace variables dropped"
assert_not_contains "$HOME/.config/makaron/makaron.conf" "SKETCHYBAR_" "SketchyBar variables dropped"
assert_contains "$HOME/.config/makaron/makaron.conf" "CPU_ALERT_THRESHOLD=70" "user threshold kept"
assert_contains "$HOME/.config/makaron/makaron.conf" "MAKARON_CHANNEL=edge" "user channel kept"
MAKARON_PATH="$FAKE" MAKARON_SKIP_SYSTEM_CHECK=1 bash "$SWITCH" >/dev/null && pass "switch migration idempotent" || fail "second run failed"

# Dock helper: compiles makaron-dock into MAKARON_PATH, second run is a no-op
if command -v swiftc >/dev/null 2>&1; then
    DOCKM="$REPO/migrations/1795252301.sh"
    mkdir -p "$HOME/mk/src" "$HOME/mk/bin" && cp "$REPO/src/dock.swift" "$HOME/mk/src/"
    MAKARON_PATH="$HOME/mk" bash "$DOCKM" >/dev/null && pass "dock migration runs" || fail "dock migration failed"
    [ -x "$HOME/mk/bin/makaron-dock" ] && pass "makaron-dock compiled" || fail "makaron-dock missing"
    MAKARON_PATH="$HOME/mk" bash "$DOCKM" > "$HOME/dock.out" 2>&1
    assert_contains "$HOME/dock.out" "already current" "dock migration idempotent"
fi
