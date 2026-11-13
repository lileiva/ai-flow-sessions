#!/bin/bash
# One-time: creates a stable self-signed code signing identity so macOS keeps permissions
# (notifications, controlling Terminal/iTerm) across rebuilds. Ad-hoc signatures change
# every build, so macOS treats each `make install` as a different app.
#
# Everything lives in its own keychain (~/.claude-sessions/signing.keychain-db); your login
# keychain is not touched. macOS will ask for your password once to trust the certificate.
set -euo pipefail
NAME="Claude Sessions Local Signing"
DIR="$HOME/.claude-sessions"
KC="$DIR/signing.keychain-db"
PASS="claude-sessions"   # protects only this throwaway signing keychain

mkdir -p "$DIR"
if security find-identity -v -p codesigning "$KC" 2>/dev/null | grep -q "$NAME"; then
  echo "Ya existe y es válida: $NAME"; exit 0
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cert.cnf" <<CNF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
  -days 3650 -config "$tmp/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -out "$tmp/id.p12" \
  -passout pass:$PASS -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -out "$tmp/id.p12" -passout pass:$PASS

[ -f "$KC" ] || security create-keychain -p "$PASS" "$KC"
security unlock-keychain -p "$PASS" "$KC"
security set-keychain-settings "$KC"            # no auto-lock
security import "$tmp/id.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KC" >/dev/null

# codesign only looks at keychains in the user's search list.
current=$(security list-keychains -d user | tr -d '"' | xargs)
case " $current " in *" $KC "*) ;; *) security list-keychains -d user -s $current "$KC" ;; esac

echo "macOS te va a pedir tu contraseña para confiar en el certificado (solo para firmar código)…"
security add-trusted-cert -r trustRoot -p codeSign -k "$KC" "$tmp/cert.pem"

security find-identity -v -p codesigning "$KC"
echo "Listo. Desde ahora 'make install' firma con '$NAME'."
