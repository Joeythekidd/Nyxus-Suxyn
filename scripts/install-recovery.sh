#!/usr/bin/env bash
# install-recovery.sh — Settings > Recovery: root helper + polkit action + the shell supervisor's exit record.
# Run by main:  sudo bash scripts/install-recovery.sh   (does the root part)  /  bash scripts/install-recovery.sh --user (supervisor only)
# Undo:         sudo bash scripts/install-recovery.sh --undo
# Never deletes anything it did not install; the previous supervisor is kept as .bak-recovery.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
  --user)
    dst="$HOME/.local/bin/nyxus-shell-supervisor"
    [ -f "$dst" ] && cp -n "$dst" "$dst.bak-recovery"
    install -m 755 "$HERE/bin/nyxus-shell-supervisor" "$dst"
    echo "supervisor installed to $dst (applies at next login; the running one is untouched)"
    ;;
  --undo)
    [ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
    mv -f /usr/local/libexec/nyxus-recovery-helper /usr/local/libexec/nyxus-recovery-helper.removed 2>/dev/null || true
    mv -f /usr/share/polkit-1/actions/com.nyxus.recovery.policy /usr/share/polkit-1/actions/com.nyxus.recovery.policy.removed 2>/dev/null || true
    echo "recovery helper + policy moved aside (.removed)"
    ;;
  *)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo bash $0)"; exit 1; }
    install -d -m 755 /usr/local/libexec
    install -m 755 -o root -g root "$HERE/libexec/nyxus-recovery-helper" /usr/local/libexec/nyxus-recovery-helper
    install -m 644 -o root -g root "$HERE/polkit/actions/com.nyxus.recovery.policy" /usr/share/polkit-1/actions/com.nyxus.recovery.policy
    echo "installed: /usr/local/libexec/nyxus-recovery-helper + com.nyxus.recovery.policy"
    echo "then, as the user:  bash $0 --user"
    ;;
esac
