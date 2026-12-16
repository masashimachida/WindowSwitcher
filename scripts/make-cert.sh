#!/usr/bin/env bash
# ログインキーチェーンに自己署名のコード署名証明書を作る(初回 1 回だけ)。
# 署名が毎回同じになるので、ビルドし直してもアクセシビリティ許可が外れない。
set -euo pipefail

NAME="WindowSwitcher Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "証明書 \"$NAME\" は既にあります。"
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -subj "/CN=$NAME" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null

pass=$(openssl rand -hex 16)
openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -name "$NAME" -out "$tmp/cert.p12" -passout "pass:$pass"

security import "$tmp/cert.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign

echo "証明書 \"$NAME\" を作成しました。"
