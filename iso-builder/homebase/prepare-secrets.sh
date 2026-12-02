#!/usr/bin/env bash
# prepare-secrets.sh — build the private dir build-homebase.sh reads.
#
#   iso-builder/homebase/prepare-secrets.sh <private-dir> <nm-connection-name> <pubkey>...
#
# Reads SSID and PSK from an existing NetworkManager connection on THIS
# machine (needs sudo to read /etc/NetworkManager/system-connections) and
# writes a fresh, minimal keyfile: no UUID, MAC, interface or channel pins,
# so it works on any machine's Wi-Fi card. The PSK is never printed.
# Copies the given PUBLIC keys and the nyxus-ping ntfy topic if present.
set -euo pipefail
PRIV="${1:?private dir}"; CONN="${2:?NetworkManager connection name}"; shift 2
(( $# )) || { echo "give at least one public key file" >&2; exit 1; }
umask 077
install -d -m700 "${PRIV}"
src="/etc/NetworkManager/system-connections/${CONN}.nmconnection"
ssid="$(sudo -n sed -n 's/^ssid=//p' "${src}" | head -1)"
psk="$(sudo -n sed -n 's/^psk=//p' "${src}" | head -1)"
[[ -n "${ssid}" && -n "${psk}" ]] || { echo "could not read ssid/psk from ${src}" >&2; exit 1; }
uuid="$(cat /proc/sys/kernel/random/uuid)"
cat > "${PRIV}/wifi.nmconnection" <<EOF
[connection]
id=home-wifi
uuid=${uuid}
type=wifi
autoconnect=true
autoconnect-priority=100

[wifi]
mode=infrastructure
ssid=${ssid}

[wifi-security]
key-mgmt=wpa-psk
psk=${psk}

[ipv4]
method=auto

[ipv6]
method=auto
addr-gen-mode=stable-privacy
EOF
unset psk
chmod 600 "${PRIV}/wifi.nmconnection"
: > "${PRIV}/authorized_keys"
for k in "$@"; do
    grep -q 'PRIVATE KEY' "$k" && { echo "$k is a PRIVATE key" >&2; exit 1; }
    cat "$k" >> "${PRIV}/authorized_keys"
done
chmod 600 "${PRIV}/authorized_keys"
t="${HOME}/.nyxus/agent-channel/topic"
[[ -s "$t" ]] && install -m600 "$t" "${PRIV}/ntfy-topic"
echo "private dir ready: ${PRIV} (wifi '${ssid}', $(grep -c . "${PRIV}/authorized_keys") key(s)$([[ -s ${PRIV}/ntfy-topic ]] && echo ', ntfy topic'))"
