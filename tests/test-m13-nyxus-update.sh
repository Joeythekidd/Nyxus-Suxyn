#!/usr/bin/env bash
# Ship audit M-13: bin/nyxus-update elevates the transaction through
# /usr/local/libexec/nyxus-updater-helper (never a bare pkexec pacman), end to end.
#
# Runs bin/nyxus-update as the ordinary user inside bwrap: no network, the real root
# filesystem read-only, and EVERY privileged or package tool in /usr/bin (pkexec, sudo,
# pacman, pacman-key, checkupdates, snapper, systemctl, firewall-cmd, ...) bind-mounted
# over by a recording stand-in, so even an absolute /usr/bin path reaches a stand-in.
# /usr/local/libexec is a tmpfs holding only the helper under test and a stand-in
# backup helper. The stand-in pkexec records its argv and runs the program as the same
# user; the helper runs in its test mode (pacman = a recorder in the scratch root).
#
#   bash tests/test-m13-nyxus-update.sh        exit 0 = all checks passed
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
command -v bwrap >/dev/null || { echo "SKIP: bwrap is not installed"; exit 0; }
T=$(mktemp -d "${TMPDIR:-${HOME}/.cache}/m13-upd.XXXXXX") || exit 2
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stubs" "$T/root/usr/bin" "$T/root/var/tmp" "$T/libexec" "$T/bundle"
LOG="$T/calls.log"; : >"$LOG"
FAIL=0; ok(){ echo "PASS  $*"; }; bad(){ echo "FAIL  $*"; FAIL=$((FAIL+1)); }

# a recorder for /usr/bin/<tool>: logs "<tool> args"; answers the read-only questions
cat >"$T/stubs/rec" <<EOF
#!/bin/bash
n=\${0##*/}
printf '%s' "\$n" >>"$LOG"; for a in "\$@"; do printf ' %s' "\$a" >>"$LOG"; done; printf '\n' >>"$LOG"
case "\$n \$1" in
  "checkupdates "*) printf 'linux 6.1.1-1 -> 6.1.2-1\n'; exit 0 ;;
  "pacman -Qq") exit 0 ;;              # every Nyxus package is installed: nothing to adopt
  "pacman-conf "*) exit 0 ;;
esac
case "\$n" in pkexec|sudo|run0|doas) ;; *) exit 0 ;; esac
# the stand-in pkexec: same user, same environment (the helper's test root rides along)
PKEXEC_UID=\$(id -u) exec "\$@"
EOF
chmod 755 "$T/stubs/rec"
# the helper's own pacman (inside its test root): a recorder too
cat >"$T/root/usr/bin/pacman" <<EOF
#!/bin/bash
printf 'HELPER-PACMAN' >>"$LOG"; for a in "\$@"; do printf ' %s' "\$a" >>"$LOG"; done; printf '\n' >>"$LOG"
for a in "\$@"; do case "\$a" in /*) [ -f "\$a" ] && printf 'COPY %s sig=%s\n' "\${a##*/}" "\$([ -f "\$a.sig" ] && echo yes || echo no)" >>"$LOG";; esac; done
exit 0
EOF
chmod 755 "$T/root/usr/bin/pacman"
# the helper's gpg stand-in: records the check; "--verify X.sig PKG" says good + fully trusted when X.sig exists
mkdir -p "$T/root/etc/pacman.d/gnupg"
cat >"$T/root/usr/bin/gpg" <<EOF
#!/bin/bash
echo "HELPER-GPG \$*" >>"$LOG"
for a in "\$@"; do [ "\$a" = --verify ] && v=1; done
[ -n "\$v" ] && [ -f "\${@: -2:1}" ] && { echo "[GNUPG:] VALIDSIG aa"; echo "[GNUPG:] TRUST_FULLY 0 pgp"; exit 0; }
exit 1
EOF
chmod 755 "$T/root/usr/bin/gpg"
cp "$T/stubs/rec" "$T/libexec/nyxus-backup-helper"
cp "$HERE/libexec/nyxus-updater-helper" "$T/libexec/nyxus-updater-helper"

BINDS=()
for t in sudo pkexec run0 doas su runuser pacman pacman-key pacman-conf checkupdates paccache snapper systemctl \
         flatpak paru yay firewall-cmd rfkill nmcli bluetoothctl busctl gdbus grub-mkconfig mkinitcpio; do
  [[ -e /usr/bin/$t ]] || continue
  d=$(realpath -e "/usr/bin/$t")        # a link (run0 -> systemd-run): cover what it points at
  [[ " ${BINDS[*]-} " == *" $d "* ]] || BINDS+=(--ro-bind "$T/stubs/rec" "$d")
done

sandbox() {   # $@ = nyxus-update arguments
  bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --bind "$T" "$T" \
        --tmpfs /usr/local/libexec \
        --ro-bind "$T/libexec/nyxus-updater-helper" /usr/local/libexec/nyxus-updater-helper \
        --ro-bind "$T/libexec/nyxus-backup-helper" /usr/local/libexec/nyxus-backup-helper \
        "${BINDS[@]}" --unshare-net --unshare-ipc --die-with-parent \
        --setenv NYXUS_HELPER_TEST_ROOT "$T/root" --setenv PATH /usr/bin \
        --setenv TMPDIR "$T" \
        bash "$HERE/bin/nyxus-update" "$@" </dev/null
}

# 1. the Settings run: --yes, snapshot first
: >"$LOG"; out=$(sandbox --yes --ignore-pin --no-verify 2>&1); rc=$?
[[ $rc -eq 0 ]] && ok "update exit 0" || bad "update exit $rc: $out"
grep -qx 'pkexec /usr/local/libexec/nyxus-updater-helper upgrade --noconfirm --ignore-pin' "$LOG" \
  && ok "pkexec argv = helper upgrade --noconfirm --ignore-pin" || bad "no helper upgrade call: $(cat "$LOG")"
grep -qx 'HELPER-PACMAN -Syu --needed --noconfirm' "$LOG" \
  && ok "helper ran exactly: pacman -Syu --needed --noconfirm" || bad "helper pacman argv: $(grep HELPER "$LOG")"
grep -qE '^pkexec (/usr/bin/)?pacman' "$LOG" && bad "a bare pkexec pacman ran" || ok "no bare pkexec pacman"
grep -qE '^pacman (-S|-U|-R)' "$LOG" && bad "pacman changed something outside the helper" || ok "no direct pacman transaction"
n_pre=$(grep -c '^pkexec /usr/local/libexec/nyxus-backup-helper create pre-update-' "$LOG"); n_post=$(grep -c '^pkexec /usr/local/libexec/nyxus-backup-helper create post-update-' "$LOG")
[[ $n_pre -eq 1 && $n_post -eq 1 ]] && ok "pre/post snapshots around it" || bad "snapshots pre=$n_pre post=$n_post"
# order: pre snapshot, helper, post snapshot
order=$(grep -nE '^pkexec .*(create pre-update|updater-helper upgrade|create post-update)' "$LOG" | cut -d: -f1 | tr '\n' ' ')
[[ "$(echo $order | tr ' ' '\n' | sort -n | tr '\n' ' ')" == "$order" && $(echo $order | wc -w) -eq 3 ]] \
  && ok "order pre -> upgrade -> post" || bad "order: $order"

# 2. --ignore travels as one validated argument
: >"$LOG"; sandbox --yes --ignore-pin --no-verify --no-snapshot --ignore qt6-base,quickshell >/dev/null 2>&1
grep -qx 'pkexec /usr/local/libexec/nyxus-updater-helper upgrade --noconfirm --ignore qt6-base,quickshell --ignore-pin' "$LOG" \
  && ok "--ignore passed to the helper" || bad "--ignore: $(grep pkexec "$LOG")"
grep -qx 'HELPER-PACMAN -Syu --needed --noconfirm --ignore qt6-base,quickshell' "$LOG" \
  && ok "helper ran pacman with --ignore" || bad "helper --ignore argv: $(grep HELPER "$LOG")"

# 3. offline bundle: private copies with their .sig
printf '\x28\xb5\x2f\xfd%0600d' 0 >"$T/bundle/nyxus-shell-2-1-any.pkg.tar.zst"
printf 'SIG' >"$T/bundle/nyxus-shell-2-1-any.pkg.tar.zst.sig"
: >"$LOG"; out=$(sandbox --yes --ignore-pin --no-verify --no-snapshot --from "$T/bundle" 2>&1); rc=$?
[[ $rc -eq 0 ]] && ok "bundle exit 0" || bad "bundle exit $rc: $out"
grep -qx "pkexec /usr/local/libexec/nyxus-updater-helper install-bundle --noconfirm $T/bundle/nyxus-shell-2-1-any.pkg.tar.zst" "$LOG" \
  && ok "pkexec argv = helper install-bundle --noconfirm <abs file>" || bad "bundle pkexec: $(grep pkexec "$LOG")"
grep -qE "^HELPER-PACMAN -U --noconfirm $T/root/var/tmp/nyxus-bundle-[^ ]+/000-nyxus-shell-2-1-any.pkg.tar.zst$" "$LOG" \
  && ok "helper ran pacman -U on its private copy" || bad "bundle helper argv: $(grep HELPER "$LOG")"
grep -qE "^HELPER-GPG --homedir $T/root/etc/pacman.d/gnupg .*--status-fd 1 --verify $T/root/var/tmp/nyxus-bundle-[^ ]+/000-nyxus-shell-2-1-any.pkg.tar.zst.sig $T/root/var/tmp/nyxus-bundle-[^ ]+/000-nyxus-shell-2-1-any.pkg.tar.zst$" "$LOG" \
  && ok "helper checked the .sig against the pacman keyring (gpg status: valid + trusted) before pacman -U" || bad "gpg: $(grep HELPER-GPG "$LOG")"
grep -qx 'COPY 000-nyxus-shell-2-1-any.pkg.tar.zst sig=yes' "$LOG" && ok ".sig beside the copy" || bad "sig: $(grep COPY "$LOG")"

# 4. helper missing: refused before any snapshot or password
: >"$LOG"
out=$(bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --bind "$T" "$T" --tmpfs /usr/local/libexec \
        --ro-bind "$T/libexec/nyxus-backup-helper" /usr/local/libexec/nyxus-backup-helper \
        "${BINDS[@]}" --unshare-net --unshare-ipc --die-with-parent --setenv PATH /usr/bin --setenv TMPDIR "$T" \
        bash "$HERE/bin/nyxus-update" --yes --ignore-pin --no-verify </dev/null 2>&1); rc=$?
[[ $rc -eq 1 ]] && grep -q 'Nothing was changed' <<<"$out" && ok "no helper -> exit 1, 'Nothing was changed'" || bad "no helper: rc=$rc $out"
grep -qE '^pkexec|nyxus-backup-helper create' "$LOG" && bad "something elevated without the helper: $(cat "$LOG")" || ok "no pkexec, no snapshot without the helper"

# 5. the helper of the 1.0 images beside this updater (T-0138, VER-0327 2): it refuses arguments it does not know
if git -C "$HERE" show 65741de1:libexec/nyxus-updater-helper >"$T/libexec/nyxus-updater-helper" 2>"$T/git.err"; then
  chmod 755 "$T/libexec/nyxus-updater-helper"
  : >"$LOG"; out=$(sandbox --yes --ignore-pin --no-verify --no-snapshot 2>&1); rc=$?
  [[ $rc -eq 0 ]] && grep -qx 'HELPER-PACMAN -Syu --needed --noconfirm' "$LOG" && ok "the 1.0 helper takes what this updater asks" || bad "1.0 helper: rc=$rc $out"
else echo "SKIP  the 1.0 helper: needs the commit history"; fi

echo "---"; [[ $FAIL -eq 0 ]] && { echo "test-m13-nyxus-update: ALL PASS"; exit 0; } || { echo "test-m13-nyxus-update: $FAIL FAILED"; exit 1; }
