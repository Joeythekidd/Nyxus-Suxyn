#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════
# build-homebase.sh — the PRIVATE "home-base" live stick
#
# A Nyxus live image that, with no one at the keyboard:
#   - joins the home Wi-Fi (NetworkManager profile injected here),
#   - starts sshd, key-only, root allowed by key (keys injected here),
#   - announces its address on the owner's ntfy channel and over mDNS,
#   - never sleeps (lid and idle ignored),
#   - carries nyxus-server-install, the scripted minimal-Arch-server install.
#
# NOTHING SECRET IS IN THE REPO. The secrets come from a private directory
# (mode 700, outside the repo) that holds exactly:
#     wifi.nmconnection   a NetworkManager keyfile (mode 600)
#     authorized_keys     the public keys allowed in as root
#     ntfy-topic          the nyxus-ping topic (optional)
# Make it with prepare-secrets.sh on the machine that has them. The image
# is written to <private>/out, never to iso-builder/out, and the public
# build (build-iso.sh with no NYXUS_OVERLAY) is unaffected.
#
#   sudo iso-builder/homebase/build-homebase.sh /path/to/private-dir
# ════════════════════════════════════════════════════════════════════
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
PRIV="${1:?usage: build-homebase.sh <private-dir>}"
PRIV="$(readlink -f "${PRIV}")"
die() { echo "build-homebase: $*" >&2; exit 1; }
[[ $(id -u) -eq 0 ]] || die "run as root"
case "${PRIV}/" in "${REPO}"/*) die "the private dir must be outside the repo" ;; esac
[[ "$(stat -c %a "${PRIV}")" == 700 ]] || die "${PRIV} must be mode 700"
[[ -s "${PRIV}/wifi.nmconnection" ]] || die "missing ${PRIV}/wifi.nmconnection"
[[ "$(stat -c %a "${PRIV}/wifi.nmconnection")" == 600 ]] || die "wifi.nmconnection must be mode 600"
[[ -s "${PRIV}/authorized_keys" ]] || die "missing ${PRIV}/authorized_keys"
grep -q 'PRIVATE KEY' "${PRIV}/authorized_keys" && die "authorized_keys holds a PRIVATE key"
grep -qE '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-|sk-)' "${PRIV}/authorized_keys" || die "authorized_keys has no public key"

OV="${PRIV}/overlay"
rm -rf "${OV}"
install -d -m700 "${OV}"
cp -a "${HERE}/overlay/." "${OV}/"
install -D -m755 "${HERE}/nyxus-server-install" "${OV}/usr/local/sbin/nyxus-server-install"
install -d -m700 "${OV}/root" "${OV}/root/.ssh" "${OV}/etc/nyxus-homebase"
install -m600 "${PRIV}/authorized_keys" "${OV}/root/.ssh/authorized_keys"
install -m600 "${PRIV}/wifi.nmconnection" "${OV}/etc/nyxus-homebase/wifi.nmconnection"
if [[ -s "${PRIV}/ntfy-topic" ]]; then
    install -m600 "${PRIV}/ntfy-topic" "${OV}/etc/nyxus-homebase/ntfy-topic"
fi

install -d -m700 "${PRIV}/out"
NYXUS_OVERLAY="${OV}" NYXUS_OUTDIR="${PRIV}/out" WORKDIR="${WORKDIR:-/var/tmp/suxyn-iso-homebase}" \
    "${REPO}/iso-builder/build-iso.sh"
rm -rf "${WORKDIR:-/var/tmp/suxyn-iso-homebase}"

cd "${PRIV}/out"
iso="$(ls -t nyxus-suxyn-*-x86_64.iso | grep -v homebase | head -1)"
new="${iso/nyxus-suxyn-/nyxus-suxyn-homebase-}"
mv -f "${iso}" "${new}"
for ext in sha256 b2 buildinfo sig; do [[ -f "${iso}.${ext}" ]] && mv -f "${iso}.${ext}" "${new}.${ext}"; done
sha256sum "${new}" > "${new}.sha256"
chmod 600 "${new}" "${new}".*
echo "build-homebase: ${PRIV}/out/${new}"
cat "${new}.sha256"
