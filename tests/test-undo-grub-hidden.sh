#!/usr/bin/env bash
# test-undo-grub-hidden.sh — hermetic tests for boot/install/30-undo-grub-hidden.sh.
#
# SEALED: every path lives under a temporary fake root (NYXUS_OS_ROOT) with stubbed grub-mkconfig
# and grub-script-check. Never touches real /etc, /boot, or /var. Exit 0 = PASS.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../boot/install/30-undo-grub-hidden.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/undo-grub-hidden.XXXXXX")" || exit 2
cleanup() {
  if [[ -d "$T" ]]; then
    chmod -R u+w -- "$T" || true
    rm -rf -- "$T" || true
  fi
}
trap cleanup EXIT

PASS=0
FAILN=0
ok()  { printf 'ok    %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf 'FAIL  %s\n' "$*"; FAILN=$((FAILN + 1)); }
show() { sed 's/^/      | /' "$T/out"; }

R="$T/root"
S="$T/stub"
mkdir -p -- "$S"

# ── Stub tools ──────────────────────────────────────────────────────────────────────────────────────────────────
cat > "$S/grub-mkconfig" <<'EOF'
#!/usr/bin/env bash
set -eu
R="${NYXUS_OS_ROOT:?NYXUS_OS_ROOT missing in stub grub-mkconfig}"
printf 'grub-mkconfig %s\n' "$*" >> "$R/../tool.log"
[[ "${1:-}" == "-o" && -n "${2:-}" ]] || { printf 'stub grub-mkconfig: expected -o FILE\n' >&2; exit 2; }
out="$2"
if [[ -e "$R/../grub-mkconfig-signal" ]]; then
  kill -TERM "$PPID"
  kill -TERM "$PPID"
  sleep 0.1
fi
if [[ -e "$R/../grub-mkconfig-lock-etc" ]]; then
  chmod 0555 -- "$R/etc/default"
  printf 'simulated grub-mkconfig failure with locked /etc/default\n' >&2
  exit 1
fi
if [[ -e "$R/../grub-mkconfig-fail" ]]; then
  printf 'simulated grub-mkconfig failure\n' >&2
  exit 1
fi
if [[ -e "$R/../grub-mkconfig-empty" ]]; then
  : > "$out"
  exit 0
fi
if [[ -e "$R/../grub-mkconfig-hidden" ]]; then
  printf 'set timeout_style=hidden\nset timeout=1\n' > "$out"
  exit 0
fi
set -a
# shellcheck source=/dev/null
. "$R/etc/default/grub"
set +a
{
  for s in "$R"/etc/grub.d/*; do
    [[ -f "$s" && -x "$s" ]] || continue
    printf '### BEGIN /etc/grub.d/%s ###\n' "$(basename -- "$s")"
    NYXUS_OS_ROOT="$R" "$s"
    printf '### END /etc/grub.d/%s ###\n' "$(basename -- "$s")"
  done
} > "$out.new"
mv -f -- "$out.new" "$out"
EOF

cat > "$S/grub-script-check" <<'EOF'
#!/usr/bin/env bash
set -eu
R="${NYXUS_OS_ROOT:?NYXUS_OS_ROOT missing in stub grub-script-check}"
printf 'grub-script-check %s\n' "$*" >> "$R/../tool.log"
if [[ -e "$R/../script-check-fail" ]]; then
  printf 'error: simulated grub-script-check syntax failure\n' >&2
  exit 1
fi
[[ -s "$1" ]]
EOF

chmod 0755 -- "$S/grub-mkconfig" "$S/grub-script-check"
export NYXUS_GRUB_MKCONFIG="$S/grub-mkconfig"
export NYXUS_GRUB_SCRIPT_CHECK="$S/grub-script-check"

STATE_REL="var/lib/nyxus/owner-steps/undo-grub-hidden"

seed() {
  if [[ -d "$R" ]]; then
    chmod -R u+w -- "$R" || true
  fi
  rm -rf -- "$R" "$T/tool.log" "$T/grub-mkconfig-fail" "$T/grub-mkconfig-empty" \
            "$T/grub-mkconfig-hidden" "$T/grub-mkconfig-signal" "$T/grub-mkconfig-lock-etc" \
            "$T/script-check-fail" "$T/etc.orig" "$T/poison-target"
  mkdir -p -- "$R/etc/default" "$R/etc/grub.d" "$R/boot/grub" "$R/var/lib/nyxus-boot-earth"

  cat > "$R/etc/default/grub" <<'EOF'
# Custom GRUB configuration
GRUB_DEFAULT='saved'
GRUB_DISABLE_OS_PROBER='false'
GRUB_DISABLE_SUBMENU='true'
GRUB_DISTRIBUTOR='Nyxus Suxyn'
GRUB_GFXMODE='1920x1200,auto'
GRUB_THEME='/usr/share/grub/themes/nyxus/theme.txt'
GRUB_CMDLINE_LINUX_DEFAULT="quiet vt.global_cursor_default=0 splash resume=UUID=d5927817-abcd-4321 resume_offset=4596992 loglevel=0"
#GRUB_HIDDEN_TIMEOUT=99
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=1
GRUB_HIDDEN_TIMEOUT=0
GRUB_HIDDEN_TIMEOUT_QUIET=true
EOF
  chmod 0640 -- "$R/etc/default/grub"

  # Poison grub.orig that the old buggy script blindly restored (missing resume= and GRUB_THEME).
  cat > "$R/var/lib/nyxus-boot-earth/grub.orig" <<'EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_CMDLINE_LINUX_DEFAULT="OLD_BROKEN_NO_RESUME"
EOF
  chmod 0644 -- "$R/var/lib/nyxus-boot-earth/grub.orig"

  cat > "$R/etc/grub.d/00_header" <<'EOF'
#!/usr/bin/env bash
style="${GRUB_TIMEOUT_STYLE:-menu}"
if [[ -n "${GRUB_HIDDEN_TIMEOUT:-}" && "${GRUB_HIDDEN_TIMEOUT}" != "0" ]]; then
  style="hidden"
fi
printf 'if [ x$feature_timeout_style = xy ] ; then\n'
printf '  set timeout_style=%s\n' "$style"
printf '  set timeout=%s\n' "${GRUB_TIMEOUT:-5}"
printf 'fi\n'
printf 'set theme=($root)%s\n' "${GRUB_THEME:-}"
EOF

  cat > "$R/etc/grub.d/10_linux" <<'EOF'
#!/usr/bin/env bash
printf "menuentry 'Nyxus Suxyn' --class nyxus {\n"
printf "  linux /boot/vmlinuz-linux %s\n" "${GRUB_CMDLINE_LINUX_DEFAULT:-}"
printf "}\n"
EOF

  cat > "$R/etc/grub.d/41_nyxus_text" <<'EOF'
#!/usr/bin/env bash
printf "menuentry 'Nyxus (safe, text boot)' --class nyxus {\n"
printf "  linux /boot/vmlinuz-linux loglevel=7\n"
printf "}\n"
EOF

  chmod 0755 -- "$R/etc/grub.d/00_header" "$R/etc/grub.d/10_linux" "$R/etc/grub.d/41_nyxus_text"

  cat > "$R/boot/grub/grub.cfg" <<'EOF'
# ORIGINAL grub.cfg
set timeout_style=hidden
set timeout=1
### BEGIN /etc/grub.d/41_nyxus_text ###
menuentry 'Nyxus (safe, text boot)' --class nyxus {
  linux /boot/vmlinuz-linux loglevel=7
}
### END /etc/grub.d/41_nyxus_text ###
EOF
  chmod 0600 -- "$R/boot/grub/grub.cfg"
}

fp() {
  (
    cd "$R" || exit 1
    find . -path "./$STATE_REL" -prune -o \( -type f -o -type l \) -printf '%y %m %p %l\n' | sort
    find . -path "./$STATE_REL" -prune -o -type f -print | sort | while IFS= read -r p; do
      printf 'sha %s %s\n' "$(sha256sum -- "$p" | cut -d' ' -f1)" "$p"
    done
  )
}

run_script() {
  local rc=0
  NYXUS_OS_ROOT="$R" bash "$SCRIPT" "$@" > "$T/out" 2>&1 || rc=$?
  printf '%s' "$rc"
}

# ── 1. --help, default mode, and read-only --dry-run ───────────────────────────────────────────────────────────
seed
before=$(fp)
rc=$(run_script --help)
if [[ "$rc" == "0" ]] && grep -q 'OWNER RUNS --apply BY HAND' "$T/out" && [[ "$(fp)" == "$before" && ! -e "$T/tool.log" ]]; then
  ok "--help exits 0, prints usage header, changes nothing"
else
  bad "--help failed (rc=$rc)"; show
fi

rc=$(run_script -h)
if [[ "$rc" == "0" ]] && grep -q 'Exit codes:' "$T/out"; then
  ok "-h exits 0 and prints help"
else
  bad "-h failed (rc=$rc)"; show
fi

rc=$(run_script)
if [[ "$rc" == "0" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" && ! -e "$T/tool.log" ]]; then
  ok "default (no args) runs read-only --dry-run, exits 0, touches nothing"
else
  bad "default no-arg dry-run failed (rc=$rc)"; show
fi

rc=$(run_script --dry-run)
if [[ "$rc" == "0" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" && ! -e "$T/tool.log" ]] \
   && grep -q '^-GRUB_TIMEOUT_STYLE=hidden$' "$T/out" \
   && grep -q '^+GRUB_TIMEOUT_STYLE=menu$' "$T/out" \
   && grep -q '^-GRUB_TIMEOUT=1$' "$T/out" \
   && grep -q '^+GRUB_TIMEOUT=5$' "$T/out" \
   && grep -q '^-GRUB_HIDDEN_TIMEOUT=0$' "$T/out" \
   && grep -q '^-GRUB_HIDDEN_TIMEOUT_QUIET=true$' "$T/out" \
   && grep -q '41_nyxus_text' "$T/out"; then
  ok "--dry-run prints exact surgical diff + archive plan without modifying anything"
else
  bad "--dry-run output/state mismatch (rc=$rc)"; show
fi

# ── 2. --apply surgical revert, grub.orig ignored, 41_nyxus_text archived, atomic 0600 grub.cfg ────────────────
seed
cp -a -- "$R/etc" "$T/etc.orig"
orig_grub_ino=$(stat -c '%i' -- "$R/etc/default/grub")
orig_cfg_ino=$(stat -c '%i' -- "$R/boot/grub/grub.cfg")
poison_sha=$(sha256sum -- "$R/var/lib/nyxus-boot-earth/grub.orig" | cut -d' ' -f1)

rc=$(run_script --apply)
if [[ "$rc" == "0" ]]; then
  ok "--apply exits 0"
else
  bad "--apply failed (rc=$rc)"; show
fi

g="$R/etc/default/grub"
if [[ ! -L "$g" && -f "$g" ]] \
   && [[ "$(stat -c '%i' -- "$g")" != "$orig_grub_ino" ]] \
   && [[ "$(stat -c '%a' -- "$g")" == "640" ]] \
   && ! compgen -G "$R/etc/default/.grub.undo-grub-hidden.*" >/dev/null; then
  ok "/etc/default/grub replaced atomically (new inode, mode 0640 preserved, no temp files)"
else
  bad "/etc/default/grub atomic write / mode check failed"
fi

if grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$g" \
   && grep -qx 'GRUB_TIMEOUT=5' "$g" \
   && ! grep -qE '^[[:space:]]*GRUB_HIDDEN_TIMEOUT' "$g" \
   && grep -qx '#GRUB_HIDDEN_TIMEOUT=99' "$g" \
   && grep -qxF 'GRUB_CMDLINE_LINUX_DEFAULT="quiet vt.global_cursor_default=0 splash resume=UUID=d5927817-abcd-4321 resume_offset=4596992 loglevel=0"' "$g" \
   && grep -qxF "GRUB_THEME='/usr/share/grub/themes/nyxus/theme.txt'" "$g" \
   && grep -qxF "GRUB_DEFAULT='saved'" "$g"; then
  ok "/etc/default/grub surgical keys applied; CMDLINE (resume=), THEME, DEFAULT, comments preserved"
else
  bad "/etc/default/grub contents wrong: $(cat "$g")"
fi

if ! grep -q 'OLD_BROKEN_NO_RESUME' "$g" \
   && [[ "$(sha256sum -- "$R/var/lib/nyxus-boot-earth/grub.orig" | cut -d' ' -f1)" == "$poison_sha" ]]; then
  ok "poison /var/lib/nyxus-boot-earth/grub.orig completely ignored (never restored)"
else
  bad "grub.orig was mistakenly read or altered"
fi

applied_dir=$(compgen -G "$R/$STATE_REL/applied-*" | head -n 1 || true)
if [[ -n "$applied_dir" && -d "$applied_dir" && "$(stat -c '%a' -- "$applied_dir")" == "700" ]] \
   && [[ ! -e "$R/etc/grub.d/41_nyxus_text" ]] \
   && [[ -f "$applied_dir/archived/41_nyxus_text" && "$(stat -c '%a' -- "$applied_dir/archived/41_nyxus_text")" == "644" ]] \
   && cmp -s -- "$T/etc.orig/grub.d/41_nyxus_text" "$applied_dir/archived/41_nyxus_text" \
   && [[ -f "$applied_dir/backup/etc/grub.d/41_nyxus_text" && "$(stat -c '%a' -- "$applied_dir/backup/etc/grub.d/41_nyxus_text")" == "755" ]]; then
  ok "41_nyxus_text disabled (0644) and archived byte-identically under applied-*/archived/ (0755 backup preserved)"
else
  bad "41_nyxus_text archive or backup verification failed"
fi

c="$R/boot/grub/grub.cfg"
if [[ ! -L "$c" && -f "$c" ]] \
   && [[ "$(stat -c '%i' -- "$c")" != "$orig_cfg_ino" ]] \
   && [[ "$(stat -c '%a' -- "$c")" == "600" ]] \
   && ! compgen -G "$R/boot/grub/.grub.cfg.undo-grub-hidden.*" >/dev/null \
   && grep -q 'set timeout_style=menu' "$c" \
   && grep -q 'set timeout=5' "$c" \
   && grep -q 'resume=UUID=d5927817-abcd-4321' "$c" \
   && ! grep -q 'timeout_style=hidden' "$c" \
   && ! grep -q 'Nyxus (safe, text boot)' "$c" \
   && grep -q 'grub-script-check' "$T/tool.log"; then
  ok "/boot/grub/grub.cfg regenerated, checked with grub-script-check, atomically installed 0600"
else
  bad "/boot/grub/grub.cfg verification failed"; show
fi

if grep -q '^orig	' "$applied_dir/manifest" \
   && grep -q '^new	' "$applied_dir/manifest" \
   && grep -q '^archived	644	.*	archived/41_nyxus_text$' "$applied_dir/manifest" \
   && grep -q '^applied	' "$applied_dir/manifest"; then
  ok "manifest records orig, new, archived/41_nyxus_text, and applied entries"
else
  bad "manifest incomplete: $(cat "$applied_dir/manifest")"
fi

# Idempotent second --apply
rm -f -- "$T/tool.log"
post_grub_ino=$(stat -c '%i' -- "$g")
post_cfg_ino=$(stat -c '%i' -- "$c")
rc=$(run_script --apply)
if [[ "$rc" == "0" ]] && grep -q 'already clean' "$T/out" \
   && [[ "$(stat -c '%i' -- "$g")" == "$post_grub_ino" ]] \
   && [[ "$(stat -c '%i' -- "$c")" == "$post_cfg_ino" ]] \
   && [[ ! -e "$T/tool.log" ]]; then
  ok "second --apply is idempotent (already clean, exits 0, no rewrite or tool runs)"
else
  bad "second --apply was not idempotent (rc=$rc)"; show
fi

# ── 3. GRUB_TIMEOUT preservation & edge cases + trailing-slash NYXUS_OS_ROOT ───────────────────────────────────
# 3a. Custom GRUB_TIMEOUT=10 must be preserved (only 0 or 1 becomes 5)
seed
sed -i 's/^GRUB_TIMEOUT=1$/GRUB_TIMEOUT=10/' "$R/etc/default/grub"
rc=$(run_script --apply)
if [[ "$rc" == "0" ]] && grep -qx 'GRUB_TIMEOUT=10' "$R/etc/default/grub" \
   && grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$R/etc/default/grub" \
   && grep -q 'set timeout=10' "$R/boot/grub/grub.cfg"; then
  ok "custom GRUB_TIMEOUT=10 preserved untouched while style reverted to menu"
else
  bad "custom GRUB_TIMEOUT=10 not preserved (rc=$rc)"; show
fi

# 3b. Quoted GRUB_TIMEOUT='0' with comment -> 5, commented #GRUB_TIMEOUT_STYLE=hidden preserved + menu appended
seed
cat > "$R/etc/default/grub" <<'EOF'
GRUB_DEFAULT=saved
GRUB_CMDLINE_LINUX_DEFAULT="quiet resume=UUID=keep-me"
#GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT='0'   # hidden zero timeout
export GRUB_HIDDEN_TIMEOUT_QUIET=true
EOF
rc=$(run_script --apply)
if [[ "$rc" == "0" ]] \
   && grep -qx 'GRUB_TIMEOUT=5' "$R/etc/default/grub" \
   && grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$R/etc/default/grub" \
   && grep -qx '#GRUB_TIMEOUT_STYLE=hidden' "$R/etc/default/grub" \
   && grep -qxF 'GRUB_CMDLINE_LINUX_DEFAULT="quiet resume=UUID=keep-me"' "$R/etc/default/grub" \
   && ! grep -q 'GRUB_HIDDEN_TIMEOUT' "$R/etc/default/grub"; then
  ok "quoted GRUB_TIMEOUT='0' restored to 5, commented style kept, menu appended, export hidden stripped"
else
  bad "quoted timeout / commented style edge case failed (rc=$rc)"; cat "$R/etc/default/grub"
fi

# 3c. Duplicate active keys + 41_nyxus_text already absent + trailing slash in NYXUS_OS_ROOT
seed
rm -f -- "$R/etc/grub.d/41_nyxus_text"
cat > "$R/etc/default/grub" <<'EOF'
GRUB_DEFAULT=saved
GRUB_TIMEOUT=5
GRUB_TIMEOUT="1"
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT_STYLE="hidden"
EOF
rc=0
NYXUS_OS_ROOT="$R///" bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
applied_dir=$(compgen -G "$R/$STATE_REL/applied-*" | head -n 1 || true)
if [[ "$rc" == "0" ]] \
   && [[ "$(grep -c '^GRUB_TIMEOUT=' "$R/etc/default/grub")" == "1" ]] \
   && [[ "$(grep -c '^GRUB_TIMEOUT_STYLE=' "$R/etc/default/grub")" == "1" ]] \
   && grep -qx 'GRUB_TIMEOUT=5' "$R/etc/default/grub" \
   && grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$R/etc/default/grub" \
   && [[ -n "$applied_dir" ]] && ! grep -q '//' "$applied_dir/manifest"; then
  ok "duplicate active keys deduplicated, absent 41_nyxus_text handled, trailing slashes normalized"
else
  bad "duplicate keys / trailing slash case failed (rc=$rc)"; show
fi

# 3d. Clean /etc/default/grub with present 41_nyxus_text: leaves /etc/default/grub inode untouched, archives 41_nyxus_text
seed
cat > "$R/etc/default/grub" <<'EOF'
GRUB_DEFAULT='saved'
GRUB_THEME='/usr/share/grub/themes/nyxus/theme.txt'
GRUB_CMDLINE_LINUX_DEFAULT="quiet resume=UUID=keep-inode"
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT=5
EOF
grub_ino_clean=$(stat -c '%i' -- "$R/etc/default/grub")
rc=$(run_script --apply)
if [[ "$rc" == "0" ]] \
   && [[ "$(stat -c '%i' -- "$R/etc/default/grub")" == "$grub_ino_clean" ]] \
   && [[ ! -e "$R/etc/grub.d/41_nyxus_text" ]] \
   && ! grep -q 'Nyxus (safe, text boot)' "$R/boot/grub/grub.cfg"; then
  ok "already-clean /etc/default/grub left untouched (same inode) while 41_nyxus_text archived"
else
  bad "clean grub + 41_nyxus_text case failed (rc=$rc)"; show
fi

# 3e. Unquoted GRUB_TIMEOUT=0 with GRUB_TIMEOUT_STYLE=menu -> restores GRUB_TIMEOUT=5; same-second second apply makes distinct archive
seed
sed -i 's/^GRUB_TIMEOUT_STYLE=hidden$/GRUB_TIMEOUT_STYLE=menu/; s/^GRUB_TIMEOUT=1$/GRUB_TIMEOUT=0/' "$R/etc/default/grub"
rc=$(run_script --apply)
if [[ "$rc" == "0" ]] && grep -qx 'GRUB_TIMEOUT=5' "$R/etc/default/grub" && grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$R/etc/default/grub"; then
  ok "unquoted GRUB_TIMEOUT=0 with menu style restored to GRUB_TIMEOUT=5"
else
  bad "GRUB_TIMEOUT=0 case failed (rc=$rc)"; show
fi
# Re-introduce hidden setting and apply immediately (same second): must produce 2 separate non-nested archives
sed -i 's/^GRUB_TIMEOUT_STYLE=menu$/GRUB_TIMEOUT_STYLE=hidden/' "$R/etc/default/grub"
rc2=$(run_script --apply)
arch_count=$(compgen -G "$R/$STATE_REL/applied-*" | wc -l)
if [[ "$rc2" == "0" && "$arch_count" == "2" ]] && ! compgen -G "$R/$STATE_REL/applied-*/applied-*" >/dev/null; then
  ok "consecutive same-second runs create two distinct non-nested archives"
else
  bad "same-second archive uniqueness failed (rc2=$rc2, count=$arch_count)"
fi

# ── 4. Failure auto-rollback (grub-mkconfig, grub-script-check, bad cfg, empty cfg, install fail, SIGTERM) ────
for fail_mode in grub-mkconfig-fail script-check-fail grub-mkconfig-hidden grub-mkconfig-empty; do
  seed
  before=$(fp)
  orig_cfg_ino=$(stat -c '%i' -- "$R/boot/grub/grub.cfg")
  touch -- "$T/$fail_mode"
  rc=$(run_script --apply)
  if [[ "$rc" == "4" && "$(fp)" == "$before" ]] \
     && [[ "$(stat -c '%i' -- "$R/boot/grub/grub.cfg")" == "$orig_cfg_ino" ]] \
     && [[ "$(stat -c '%a' -- "$R/etc/grub.d/41_nyxus_text")" == "755" ]] \
     && compgen -G "$R/$STATE_REL/rolled-back-*" >/dev/null; then
    ok "rollback on $fail_mode: exit 4, grub + 41_nyxus_text (0755) + grub.cfg (same inode) intact"
  else
    bad "rollback on $fail_mode failed (rc=$rc)"; show
  fi
done

# 4e. Atomic grub.cfg install failure (/boot/grub unwritable -> rollback)
if [[ "$EUID" -ne 0 ]]; then
  seed
  before=$(fp)
  orig_cfg_ino=$(stat -c '%i' -- "$R/boot/grub/grub.cfg")
  chmod 0555 -- "$R/boot/grub"
  rc=$(run_script --apply)
  chmod 0755 -- "$R/boot/grub"
  if [[ "$rc" == "4" && "$(fp)" == "$before" ]] \
     && [[ "$(stat -c '%i' -- "$R/boot/grub/grub.cfg")" == "$orig_cfg_ino" ]] \
     && ! compgen -G "$R/boot/grub/.grub.cfg.undo-grub-hidden.*" >/dev/null; then
    ok "rollback on unwritable /boot/grub install failure: exit 4, all files restored, old grub.cfg whole"
  else
    bad "rollback on /boot/grub install failure failed (rc=$rc)"; show
  fi
fi

# 4f. Signal-safe rollback (double SIGTERM during grub-mkconfig)
seed
before=$(fp)
orig_cfg_ino=$(stat -c '%i' -- "$R/boot/grub/grub.cfg")
touch -- "$T/grub-mkconfig-signal"
rc=$(run_script --apply)
if [[ "$rc" == "4" && "$(fp)" == "$before" ]] \
   && [[ "$(stat -c '%i' -- "$R/boot/grub/grub.cfg")" == "$orig_cfg_ino" ]] \
   && [[ "$(grep -c '^== ROLLBACK' "$T/out")" == "1" ]] \
   && compgen -G "$R/$STATE_REL/rolled-back-*" >/dev/null; then
  ok "double SIGTERM mid-apply: shielded single rollback, exit 4, all boot files intact"
else
  bad "SIGTERM rollback test failed (rc=$rc)"; show
fi

# 4g. Unwritable /etc/default during atomic grub write -> exit 4, zero partial temps, everything intact
if [[ "$EUID" -ne 0 ]]; then
  seed
  before=$(fp)
  chmod 0555 -- "$R/etc/default"
  rc=$(run_script --apply)
  chmod 0755 -- "$R/etc/default"
  if [[ "$rc" == "4" && "$(fp)" == "$before" ]] \
     && ! compgen -G "$R/etc/default/.grub.undo-grub-hidden.*" >/dev/null; then
    ok "rollback on unwritable /etc/default write failure: exit 4, all files intact"
  else
    bad "unwritable /etc/default rollback failed (rc=$rc)"; show
  fi

  # 4h. Incomplete rollback (/etc/default locked before rollback): still restores 41_nyxus_text, exits 5 with instructions
  seed
  touch -- "$T/grub-mkconfig-lock-etc"
  rc=$(run_script --apply)
  chmod 0755 -- "$R/etc/default"
  if [[ "$rc" == "5" ]] && grep -q 'ROLLBACK INCOMPLETE' "$T/out" \
     && [[ -f "$R/etc/grub.d/41_nyxus_text" && "$(stat -c '%a' -- "$R/etc/grub.d/41_nyxus_text")" == "755" ]]; then
    ok "incomplete rollback (locked /etc/default): still restores 41_nyxus_text (0755) and exits 5 with recovery info"
  else
    bad "incomplete rollback exit-5 test failed (rc=$rc)"; show
  fi
fi

# ── 5. Symlink & invalid file-type refusals (exit 3, zero mutations) ──────────────────────────────────────────
# 5a. /etc/default/grub symlink (live + dangling)
seed
mv -- "$R/etc/default/grub" "$T/poison-target"
ln -s -- "$T/poison-target" "$R/etc/default/grub"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]] && grep -q '/etc/default/grub is a symlink' "$T/out"; then
  ok "symlink /etc/default/grub refused (exit 3), zero mutations"
else
  bad "symlink /etc/default/grub check failed (rc=$rc)"; show
fi

seed
rm -f -- "$R/etc/default/grub"
ln -s -- "/nonexistent/dangling/grub" "$R/etc/default/grub"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" ]] && grep -q '/etc/default/grub is a symlink' "$T/out"; then
  ok "dangling symlink /etc/default/grub refused (exit 3), zero mutations"
else
  bad "dangling symlink /etc/default/grub check failed (rc=$rc)"; show
fi

# 5b. /etc/grub.d/41_nyxus_text symlink (live + dangling)
seed
mv -- "$R/etc/grub.d/41_nyxus_text" "$T/poison-target"
ln -s -- "$T/poison-target" "$R/etc/grub.d/41_nyxus_text"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]] && grep -q '41_nyxus_text is a symlink' "$T/out"; then
  ok "symlink /etc/grub.d/41_nyxus_text refused (exit 3), zero mutations"
else
  bad "symlink 41_nyxus_text check failed (rc=$rc)"; show
fi

seed
rm -f -- "$R/etc/grub.d/41_nyxus_text"
ln -s -- "/nonexistent/dangling/41_nyxus_text" "$R/etc/grub.d/41_nyxus_text"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" ]] && grep -q '41_nyxus_text is a symlink' "$T/out"; then
  ok "dangling symlink /etc/grub.d/41_nyxus_text refused (exit 3), zero mutations"
else
  bad "dangling symlink 41_nyxus_text check failed (rc=$rc)"; show
fi

# 5c. /boot/grub/grub.cfg symlink (live + dangling)
seed
mv -- "$R/boot/grub/grub.cfg" "$T/poison-target"
ln -s -- "$T/poison-target" "$R/boot/grub/grub.cfg"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]] && grep -q '/boot/grub/grub.cfg is a symlink' "$T/out"; then
  ok "symlink /boot/grub/grub.cfg refused (exit 3), zero mutations"
else
  bad "symlink grub.cfg check failed (rc=$rc)"; show
fi

seed
rm -f -- "$R/boot/grub/grub.cfg"
ln -s -- "/nonexistent/dangling/grub.cfg" "$R/boot/grub/grub.cfg"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" ]] && grep -q '/boot/grub/grub.cfg is a symlink' "$T/out"; then
  ok "dangling symlink /boot/grub/grub.cfg refused (exit 3), zero mutations"
else
  bad "dangling symlink grub.cfg check failed (rc=$rc)"; show
fi

# 5d. Symlinked parent dir (/boot/grub -> outside dir) refused
seed
mkdir -p -- "$T/poison-target"
rm -rf -- "$R/boot/grub"
ln -s -- "$T/poison-target" "$R/boot/grub"
before=$(fp)
rc=$(run_script --apply)
if [[ "$rc" == "3" && "$(fp)" == "$before" && -z "$(ls -A "$T/poison-target")" ]] && grep -q '/boot/grub is a symlink' "$T/out"; then
  ok "symlinked /boot/grub directory refused (exit 3), target dir untouched"
else
  bad "symlinked /boot/grub check failed (rc=$rc)"; show
fi

# 5e. Missing /etc/default/grub refused on --dry-run and --apply
seed
rm -f -- "$R/etc/default/grub"
rc=$(run_script --dry-run)
if [[ "$rc" == "3" ]] && grep -q '/etc/default/grub is missing' "$T/out"; then
  ok "missing /etc/default/grub refused cleanly (exit 3)"
else
  bad "missing /etc/default/grub failed (rc=$rc)"; show
fi

# ── 6. Fake-root tool override refusal & non-root real --apply refusal ────────────────────────────────────────
seed
before=$(fp)
rc=0
NYXUS_OS_ROOT="$R" env -u NYXUS_GRUB_MKCONFIG bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]]; then
  ok "fake-root --apply without NYXUS_GRUB_MKCONFIG refused (exit 3), zero mutations"
else
  bad "missing NYXUS_GRUB_MKCONFIG override failed (rc=$rc)"; show
fi

rc=0
NYXUS_OS_ROOT="$R" env -u NYXUS_GRUB_SCRIPT_CHECK bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]]; then
  ok "fake-root --apply without NYXUS_GRUB_SCRIPT_CHECK refused (exit 3), zero mutations"
else
  bad "missing NYXUS_GRUB_SCRIPT_CHECK override failed (rc=$rc)"; show
fi

if [[ -x /usr/bin/grub-mkconfig ]]; then
  rc=0
  NYXUS_OS_ROOT="$R" NYXUS_GRUB_MKCONFIG=/usr/bin/grub-mkconfig bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
  if [[ "$rc" == "3" && "$(fp)" == "$before" && ! -e "$R/$STATE_REL" ]]; then
    ok "fake-root --apply with real /usr/bin/grub-mkconfig refused (exit 3), zero mutations"
  else
    bad "real /usr/bin/grub-mkconfig guard failed (rc=$rc)"; show
  fi
fi

if [[ "$EUID" -ne 0 ]]; then
  rc=0
  env -u NYXUS_OS_ROOT bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
  if [[ "$rc" == "3" ]] && grep -q 'needs root' "$T/out"; then
    ok "non-root real --apply refused (exit 3, needs root)"
  else
    bad "non-root real --apply check failed (rc=$rc)"; show
  fi

  rc=0
  NYXUS_OS_ROOT="/" bash "$SCRIPT" --apply > "$T/out" 2>&1 || rc=$?
  if [[ "$rc" == "3" ]] && grep -q 'needs root' "$T/out"; then
    ok "non-root --apply with NYXUS_OS_ROOT=/ still refused (exit 3, cannot bypass root check)"
  else
    bad "NYXUS_OS_ROOT=/ root-check bypass test failed (rc=$rc)"; show
  fi
fi

# ── 7. Strict CLI argument validation (exit 2, zero mutations) ────────────────────────────────────────────────
seed
before=$(fp)
cli_ok=1
check_cli_exit2() {
  local label="$1"
  shift
  local c_rc=0
  NYXUS_OS_ROOT="$R" bash "$SCRIPT" "$@" > "$T/out" 2>&1 || c_rc=$?
  if [[ "$c_rc" != "2" ]]; then
    bad "CLI '$label' returned $c_rc (expected 2)"; show
    cli_ok=0
  fi
}

check_cli_exit2 "--apply --dry-run" --apply --dry-run
check_cli_exit2 "--dry-run --apply" --dry-run --apply
check_cli_exit2 "--help --apply" --help --apply
check_cli_exit2 "--apply --help" --apply --help
check_cli_exit2 "--apply --apply" --apply --apply
check_cli_exit2 "empty string arg" ""
check_cli_exit2 "--apply empty string" --apply ""
check_cli_exit2 "--bogus" --bogus
check_cli_exit2 "--undo" --undo

if (( cli_ok )) && [[ "$(fp)" == "$before" && ! -e "$R/$STATE_REL" && ! -e "$T/tool.log" ]]; then
  ok "all conflicting/multi/unknown/empty CLI args exit 2 with zero mutations"
else
  bad "CLI rejection check failed or mutated state"
fi

# ── 8. Static safety checks on boot/install/30-undo-grub-hidden.sh ────────────────────────────────────────────
if bash -n "$SCRIPT"; then
  ok "bash -n syntax check passes"
else
  bad "bash -n failed"
fi

if ! grep -q '2>/dev/null' "$SCRIPT"; then
  ok "zero 2>/dev/null stderr hiding in 30-undo-grub-hidden.sh"
else
  bad "found 2>/dev/null in 30-undo-grub-hidden.sh"
fi

if ! grep -E '^[[:space:]]*[^#]*\brm[[:space:]]' "$SCRIPT" >/dev/null; then
  ok "zero rm invocations in 30-undo-grub-hidden.sh (Rule 5 safe)"
else
  bad "found rm invocation in 30-undo-grub-hidden.sh"
fi

if ! grep -q '_common\.sh' "$SCRIPT" && ! grep -qE '^[[:space:]]*restore[[:space:]]+/etc/default/grub' "$SCRIPT"; then
  ok "standalone script: no _common.sh sourcing and no grub.orig restore"
else
  bad "found _common.sh or restore call in 30-undo-grub-hidden.sh"
fi

printf -- '---- %d passed, %d failed\n' "$PASS" "$FAILN"
[[ "$FAILN" -eq 0 ]]
