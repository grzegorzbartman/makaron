#!/bin/bash
# install/makaron-conf.sh: template regeneration keeps user values

CONF="$HOME/.config/makaron/makaron.conf"

# shellcheck source=/dev/null
source "$REPO/install/makaron-conf.sh"
cmp -s "$CONF" "$REPO/templates/makaron.conf.default" && pass "fresh install copies the template" || fail "fresh conf differs from template"

cat > "$CONF" <<'EOF'
CPU_ALERT_THRESHOLD=70
MY_CUSTOM_VAR=hello
EOF
# shellcheck source=/dev/null
source "$REPO/install/makaron-conf.sh"
assert_contains "$CONF" "CPU_ALERT_THRESHOLD=70" "user value wins"
assert_not_contains "$CONF" "CPU_ALERT_THRESHOLD=80" "template default replaced"
assert_contains "$CONF" "MAKARON_CHANNEL=stable" "new template variables added"
assert_contains "$CONF" "# User-defined settings (not managed by Makaron)" "unknown vars get a section"
assert_contains "$CONF" "MY_CUSTOM_VAR=hello" "unknown user var kept"
assert_eq "$(grep -c '^CPU_ALERT_THRESHOLD=' "$CONF")" "1" "no duplicate keys"

cp "$CONF" "$HOME/conf.before"
# shellcheck source=/dev/null
source "$REPO/install/makaron-conf.sh"
cmp -s "$CONF" "$HOME/conf.before" && pass "regeneration is idempotent" || fail "second run changed the file"
