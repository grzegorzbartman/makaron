#!/bin/bash
# bin/makaron-help --print-html renders the shortcuts that Makaron.app lists with `keys`

STUB="$HOME/Makaron"
cat > "$STUB" <<'STUB_EOF'
#!/bin/bash
[ "$1" = keys ] || exit 2
printf 'Desktops\t⌥ 1–0\tSwitch to desktop 1–10\n'
printf 'Apps\t⌥ ↩\tNew terminal window\n'
printf 'Tiled desktops\t⌃ ⌥ ← → ↑ ↓\tFocus neighbor window\n'
printf 'Move & Zoom\t⌃ ⌥ C\tCenter <Half>\n'
STUB_EOF
chmod +x "$STUB"
HTML="$HOME/help.html"
MAKARON_APP_BIN="$STUB" "$REPO/bin/makaron-help" --print-html > "$HTML"

assert_contains "$HTML" "<html" "outputs an HTML document"
assert_contains "$HTML" "New terminal window" "app shortcut described"
assert_contains "$HTML" "<kbd>⌥</kbd><kbd>1–0</kbd>" "one chip per key"
assert_contains "$HTML" "<kbd>⌃</kbd><kbd>⌥</kbd><kbd>←</kbd>" "modifiers and arrows as chips"
assert_contains "$HTML" "Center &lt;Half&gt;" "descriptions are escaped"
assert_contains "$HTML" "Move &amp; Zoom" "Move & Zoom section"
assert_not_contains "$HTML" "Service mode" "no AeroSpace service mode"

MAKARON_APP_BIN=/nonexistent MAKARON_PATH="$HOME/none" "$REPO/bin/makaron-help" --print-html > "$HTML"
assert_contains "$HTML" "not installed" "missing app is explained"
