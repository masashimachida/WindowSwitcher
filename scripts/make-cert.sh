#!/usr/bin/env bash
# ログインキーチェーンに自己署名のコード署名証明書を作る(初回 1 回だけ)。
# 署名が毎回同じになるので、ビルドし直してもアクセシビリティ許可が外れない。
set -euo pipefail

NAME="WindowSwitcher Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
# Homebrew の OpenSSL 3 以降が PATH の先にあると、macOS の security が読めない形式(AES + SHA-256 の MAC)で
# p12 を書き出し「MAC verification failed」になる。macOS 標準の LibreSSL を使い、形式も明示する。
OPENSSL=/usr/bin/openssl

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "証明書 \"$NAME\" は既にあります。"
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -subj "/CN=$NAME" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null

pass=$("$OPENSSL" rand -hex 16)
"$OPENSSL" pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -name "$NAME" -out "$tmp/cert.p12" -passout "pass:$pass" \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1

security import "$tmp/cert.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign

echo "証明書 \"$NAME\" を作成しました。"
