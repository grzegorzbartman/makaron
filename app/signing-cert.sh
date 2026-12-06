#!/bin/bash
# macOS ties the Accessibility grant to the app's signature. Ad-hoc signatures change on every build,
# so every update would ask for the permission again. A stable local certificate keeps it.
set -euo pipefail

NAME="makaron local signing"
if grep -F "\"$NAME\"" >/dev/null < <(security find-identity -p codesigning); then
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/cfg" <<EOF
[req]
distinguished_name=dn
prompt=no
x509_extensions=ext
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
EOF

throwaway_p12_password=$(uuidgen)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/cfg" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$NAME" \
    -out "$work/id.p12" -passout "pass:$throwaway_p12_password"
security import "$work/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$throwaway_p12_password" -T /usr/bin/codesign

echo "Created \"$NAME\" in your login keychain."
echo "On the first build macOS may ask whether codesign may use it: choose \"Always Allow\"."
