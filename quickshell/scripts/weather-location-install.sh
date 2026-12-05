#!/bin/sh
# Run as root (sudo sh this). Installs the shared location helper + the patched nyxus-autotz.
# Backs up what it replaces (no deletes). Weather itself needs NO system change (nyxus-weather.desktop makes
# GeoClue accept it, proven by a live fix); the geoclue drop-in below is belt-and-braces for machines
# without that .desktop file.
set -eu
SRC="$(cd "$(dirname "$0")/.." && pwd)"
TS=$(date +%Y%m%d-%H%M%S)
install -d -m 755 /usr/local/lib/nyxus /var/lib/nyxus
[ -f /usr/local/lib/nyxus/nyxus_location.py ] && cp -a /usr/local/lib/nyxus/nyxus_location.py /usr/local/lib/nyxus/nyxus_location.py.bak-$TS
install -m 644 "$SRC/nyxus_location.py" /usr/local/lib/nyxus/nyxus_location.py
cp -a /usr/local/bin/nyxus-autotz /usr/local/bin/nyxus-autotz.bak-$TS
install -m 755 "$SRC/bin/nyxus-autotz" /usr/local/bin/nyxus-autotz
if [ ! -f /etc/geoclue/conf.d/51-nyxus-weather.conf ]; then
cat > /etc/geoclue/conf.d/51-nyxus-weather.conf <<'EOC'
[nyxus-weather]
allowed=true
system=true
users=
EOC
fi
echo "installed. test:  nyxus-autotz resolve   (and as user: python3 /usr/local/lib/nyxus/nyxus_location.py)"
