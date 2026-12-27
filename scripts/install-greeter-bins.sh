#!/usr/bin/env bash
# install-greeter-bins.sh — put the greeter's launchers into /usr/local/bin.
#
# WHY THIS EXISTS
# ---------------
# scripts/install-greeter.sh composes the greeter's QML into
# /usr/share/nyxus-greeter and deliberately refuses to touch /usr/local/bin,
# so that running it can never change which greeter greetd launches. That is
# the right call — but it left the launchers themselves with no install path
# at all. They were only ever updated by hand, which is how the hardcoded
# username in them survived long enough to become release blocker #1.
#
# This is the missing half: it installs exactly the programs of the sign-in and of its
# hand-over to the desktop, and nothing else. It does NOT edit /etc/greetd/config.toml,
# so it cannot change which greeter runs at the next boot.
#
#   sudo bash scripts/install-greeter-bins.sh            # install
#   bash scripts/install-greeter-bins.sh --check         # compare, no writes
#
# SAFETY
# ------
# This touches the login path. Every replaced file is backed up alongside
# itself first, and --check tells you what would change before anything does.
# If a boot ever goes wrong afterwards, the rescue hatch is unchanged:
#
#   sudo touch /etc/nyxus/no-qs-greeter
#
# which makes the chain skip the Quickshell greeter entirely.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/../bin" && pwd)"
DEST="${NYXUS_BIN_DEST:-/usr/local/bin}"

# The sign-in, and only the sign-in. Kept as an explicit list
# rather than a glob so this can never quietly become "reinstall everything".
BINS=(
    nyxus-greet-users
    nyxus-greeter
    nyxus-hold-picture
    nyxus-session-start
    nyxus-login-bridge
)

mode="${1:---install}"
info() { printf '  %s\n' "$*"; }
die()  { printf 'install-greeter-bins: %s\n' "$*" >&2; exit 1; }

for b in "${BINS[@]}"; do
    [ -f "$SRC/$b" ] || die "$SRC/$b is missing — refusing to install a partial chain"
done

case "$mode" in
--check)
    rc=0
    for b in "${BINS[@]}"; do
        if [ ! -e "$DEST/$b" ]; then
            info "MISSING: $b (not installed)"
            rc=1
        elif ! cmp -s "$SRC/$b" "$DEST/$b"; then
            info "DRIFT:   $b"
            rc=1
        else
            info "ok:      $b"
        fi
    done
    [ "$rc" -eq 0 ] && info "greeter launchers match the repo"
    exit "$rc"
    ;;
--install)
    [ -w "$DEST" ] || die "$DEST is not writable — run with sudo"
    stamp="$(date +%Y%m%d-%H%M%S)"
    for b in "${BINS[@]}"; do
        if [ -e "$DEST/$b" ] && ! cmp -s "$SRC/$b" "$DEST/$b"; then
            cp -a "$DEST/$b" "$DEST/$b.bak-$stamp"
            info "backed up $b -> $b.bak-$stamp"
        fi
        install -m755 "$SRC/$b" "$DEST/$b"
        info "installed $b"
    done
    info "done — /etc/greetd/config.toml untouched, next boot unchanged"
    ;;
*)
    die "usage: $(basename "$0") [--install|--check]"
    ;;
esac
