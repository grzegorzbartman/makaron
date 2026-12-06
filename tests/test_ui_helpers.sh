#!/bin/bash
# bin/makaron-ui-helpers under `set -e`, the way makaron-update and the migration call it

LEGACY="$HOME/legacy.out"
for state in missing stub; do
    rm -f "$HOME/.aerospace.toml"
    [ "$state" = stub ] && printf 'start-at-login = false\n' > "$HOME/.aerospace.toml"
    ( set -e; source "$REPO/bin/makaron-ui-helpers"; stop_legacy_ui; echo "finished" ) > "$LEGACY" 2>&1
    assert_contains "$LEGACY" "finished" "stop_legacy_ui survives set -e with ~/.aerospace.toml $state"
done
