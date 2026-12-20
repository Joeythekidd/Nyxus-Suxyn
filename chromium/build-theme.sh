#!/bin/bash
# Pack chromium/theme into nyxus-theme.crx and write theme.id (Q-022).
# Chromium cannot load a THEME from the command line, so the theme is registered as an "external
# extension" (browser-io.py writes <user-data>/External Extensions/<id>.json pointing at the crx).
# The id comes from the signing key, so keep the key: NYXUS_THEME_KEY=/path/key.pem (PKCS8 PEM).
# Without it a throw-away key is made and the id CHANGES (the script says so).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
key="${NYXUS_THEME_KEY:-}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
if [ -z "$key" ]; then key="$tmp/key.pem"; openssl genrsa -out "$key" 2048 2>/dev/null; echo "NOTE: throw-away key, the theme id changes" >&2; fi
mkdir "$tmp/nyxus-theme"; cp "$here/theme/manifest.json" "$tmp/nyxus-theme/"
chromium --headless=new --no-sandbox --user-data-dir="$tmp/ud" --pack-extension="$tmp/nyxus-theme" --pack-extension-key="$key" >/dev/null 2>&1 || true
[ -s "$tmp/nyxus-theme.crx" ] || { echo "packing failed" >&2; exit 1; }
cp "$tmp/nyxus-theme.crx" "$here/theme/nyxus-theme.crx"
openssl rsa -in "$key" -pubout -outform DER 2>/dev/null | sha256sum | cut -c1-32 | tr '0-9a-f' 'a-p' | tr -d '\n' > "$here/theme/theme.id"
echo "theme id: $(cat "$here/theme/theme.id")"
