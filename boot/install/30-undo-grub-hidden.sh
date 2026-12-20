#!/usr/bin/env bash
# 30-undo-grub-hidden.sh — safely undo hidden-GRUB settings without clobbering /etc/default/grub or deleting files.
#
# OWNER RUNS --apply BY HAND (Rule 7). Default mode is read-only --dry-run.
#
#   bash boot/install/30-undo-grub-hidden.sh --dry-run    (default) read-only pre-flight + planned diff
#   sudo bash boot/install/30-undo-grub-hidden.sh --apply  apply surgical revert + atomic grub.cfg regen
#   bash boot/install/30-undo-grub-hidden.sh --help       show this help
#
# What --apply changes (every touched file is backed up first; NOTHING is ever deleted):
#   /etc/default/grub          Surgical key-only update (NEVER overwrites with grub.orig):
#                                - sets GRUB_TIMEOUT_STYLE=menu
#                                - removes active GRUB_HIDDEN_TIMEOUT* keys
#                                - restores GRUB_TIMEOUT=5 ONLY if currently 0 or 1 (preserves custom values)
#                                - preserves GRUB_CMDLINE_LINUX_DEFAULT (resume=/resume_offset=), GRUB_THEME,
#                                  GRUB_DEFAULT, comments, and all other keys verbatim
#                              Written atomically via same-dir mktemp + mode/ownership preserve + mv -fT.
#   /etc/grub.d/41_nyxus_text  If present, backed up, disabled (chmod 0644), and archived under
#                              /var/lib/nyxus/owner-steps/undo-grub-hidden/ (NEVER rm -f).
#   /boot/grub/grub.cfg        Regenerated into a staging file with grub-mkconfig, validated with
#                              grub-script-check + content checks, and atomically installed (0600, mv -fT).
#
# Auto-rollback: traps ERR, INT, TERM, HUP during --apply. On any failure or signal, rollback shields
# INT/TERM/HUP (trap '' INT TERM HUP) with set +e, moves any partial temp files into the archive, and
# atomically restores every modified file (bytes + mode).
#
# Exit codes:
#   0  done / already clean / --dry-run OK / --help
#   2  CLI usage error (zero mutations)
#   3  refused pre-flight or precondition failure (zero mutations)
#   4  --apply failed after starting mutations and cleanly rolled back
#   5  --apply failed and rollback was incomplete (manual recovery steps printed)
#
# Fake-root test hooks (tests/test-undo-grub-hidden.sh):
#   NYXUS_OS_ROOT=<dir>  prefixes every OS path (trailing slashes normalized; '/' treated as real root).
#   When NYXUS_OS_ROOT is set, NYXUS_GRUB_MKCONFIG and NYXUS_GRUB_SCRIPT_CHECK MUST both be set for
#   --apply (and NYXUS_GRUB_MKCONFIG must not resolve to the real system binary) so tests never reach /boot.
set -euo pipefail

USAGE="usage: $0 [--dry-run | --apply | --help]"

say()    { printf '%s\n' "$*"; }
ok()     { printf '  ok    %s\n' "$*"; }
warn()   { printf '  WARN  %s\n' "$*"; }
bad()    { printf '  FAIL  %s\n' "$*"; }
now()    { date '+%Y-%m-%d %I:%M:%S %p %Z'; }
stamp()  { date '+%Y%m%d-%H%M%S'; }
refuse() { say "refused: $*"; say "nothing changed"; exit 3; }

sha() {
  local out
  out=$(sha256sum -- "$1") || return 1
  printf '%s' "${out%% *}"
}

fresh() {
  local base="$1" ts p c n=1
  ts=$(stamp) || return 1
  p="${base}-${ts}.$$"
  c="$p"
  while [[ -e "$c" || -L "$c" ]]; do
    n=$((n + 1))
    c="${p}.${n}"
  done
  printf '%s' "$c"
}

# ── Strict CLI parsing (runs before any env/root/filesystem checks) ─────────────────────────────────────────────
MODE=""
if (( $# == 0 )); then
  MODE="dry-run"
elif (( $# > 1 )); then
  say "$USAGE"
  say "error: exactly one mode argument is allowed (got $# arguments)"
  exit 2
else
  case "$1" in
    --dry-run) MODE="dry-run" ;;
    --apply)   MODE="apply" ;;
    -h|--help) MODE="help" ;;
    *)
      say "$USAGE"
      say "error: unknown or empty argument: '$1'"
      exit 2
      ;;
  esac
fi

if [[ "$MODE" == "help" ]]; then
  sed -n '2,37p' "${BASH_SOURCE[0]}"
  exit 0
fi

# ── Fake-root normalization & validation ────────────────────────────────────────────────────────────────────────
RAW_ROOT="${NYXUS_OS_ROOT:-}"
R="$RAW_ROOT"
while [[ "$R" == */ ]]; do
  R="${R%/}"
done
if [[ -n "$RAW_ROOT" && -z "$R" ]]; then
  # NYXUS_OS_ROOT was "/" or "///" -> real root
  R=""
fi
if [[ -n "$R" ]]; then
  [[ "$R" == /* ]] || refuse "NYXUS_OS_ROOT must be an absolute path (got: $RAW_ROOT)"
  [[ ! -L "$R" ]] || refuse "NYXUS_OS_ROOT must not be a symlink: $R"
  [[ -d "$R" ]] || refuse "NYXUS_OS_ROOT does not exist or is not a directory: $R"
  RESOLVED_ROOT=$(realpath -- "$R") || refuse "could not resolve NYXUS_OS_ROOT: $R"
  if [[ "$RESOLVED_ROOT" == "/" ]]; then
    R=""
  fi
fi

DEFAULT_GRUB="$R/etc/default/grub"
TEXT_ENTRY="$R/etc/grub.d/41_nyxus_text"
GRUB_CFG="$R/boot/grub/grub.cfg"
STATE_BASE="$R/var/lib/nyxus/owner-steps/undo-grub-hidden"

GRUB_MKCONFIG="${NYXUS_GRUB_MKCONFIG:-grub-mkconfig}"
GRUB_SCRIPT_CHECK="${NYXUS_GRUB_SCRIPT_CHECK:-grub-script-check}"
GRUB_MKCONFIG_BIN=""
GRUB_SCRIPT_CHECK_BIN=""

# ── Pure helpers (no filesystem side effects) ───────────────────────────────────────────────────────────────────
# Surgical filter for /etc/default/grub:
#   - removes active GRUB_HIDDEN_TIMEOUT* lines
#   - sets active GRUB_TIMEOUT_STYLE=menu (replaces last active line, drops active duplicates, or appends if absent)
#   - restores GRUB_TIMEOUT=5 ONLY if the effective active value is 0 or 1
#   - preserves every other line (GRUB_CMDLINE_LINUX_DEFAULT, resume=, GRUB_THEME, GRUB_DEFAULT, comments) verbatim
grub_filter() {
  awk '
    function parse_val(raw,    v) {
      v = raw
      sub(/^[[:space:]]+/, "", v)
      if (v ~ /^"[^"]*"([[:space:]]*(#.*)?)?$/) {
        sub(/^"/, "", v)
        sub(/"([[:space:]]*(#.*)?)?$/, "", v)
      } else if (v ~ /^'\''[^'\'']*'\''([[:space:]]*(#.*)?)?$/) {
        sub(/^'\''/, "", v)
        sub(/'\''([[:space:]]*(#.*)?)?$/, "", v)
      } else {
        sub(/[[:space:]]*#.*$/, "", v)
        sub(/[[:space:]]+$/, "", v)
      }
      return v
    }
    {
      lines[NR] = $0
      if ($0 ~ /^[[:space:]]*(export[[:space:]]+)?GRUB_HIDDEN_TIMEOUT[A-Za-z0-9_]*=/) {
        is_hidden[NR] = 1
      } else if ($0 ~ /^[[:space:]]*(export[[:space:]]+)?GRUB_TIMEOUT_STYLE=/) {
        is_style[NR] = 1
        last_style = NR
      } else if ($0 ~ /^[[:space:]]*(export[[:space:]]+)?GRUB_TIMEOUT=/) {
        is_timeout[NR] = 1
        last_timeout = NR
        val_part = $0
        sub(/^[[:space:]]*(export[[:space:]]+)?GRUB_TIMEOUT=/, "", val_part)
        eff_timeout = parse_val(val_part)
      }
    }
    END {
      restore_timeout = (last_timeout > 0 && (eff_timeout == "0" || eff_timeout == "1"))
      for (i = 1; i <= NR; i++) {
        if (is_hidden[i]) {
          continue
        }
        if (is_style[i]) {
          if (i == last_style) {
            print "GRUB_TIMEOUT_STYLE=menu"
          }
          continue
        }
        if (is_timeout[i] && restore_timeout) {
          if (i == last_timeout) {
            print "GRUB_TIMEOUT=5"
          }
          continue
        }
        print lines[i]
      }
      if (last_style == 0) {
        print "GRUB_TIMEOUT_STYLE=menu"
      }
    }
  '
}

grub_val() {
  local key="$1" file="$2"
  [[ ! -L "$file" && -f "$file" && -r "$file" ]] || return 0
  awk -v k="$key" '
    function parse_val(raw,    v) {
      v = raw
      sub(/^[[:space:]]+/, "", v)
      if (v ~ /^"[^"]*"([[:space:]]*(#.*)?)?$/) {
        sub(/^"/, "", v)
        sub(/"([[:space:]]*(#.*)?)?$/, "", v)
      } else if (v ~ /^'\''[^'\'']*'\''([[:space:]]*(#.*)?)?$/) {
        sub(/^'\''/, "", v)
        sub(/'\''([[:space:]]*(#.*)?)?$/, "", v)
      } else {
        sub(/[[:space:]]*#.*$/, "", v)
        sub(/[[:space:]]+$/, "", v)
      }
      return v
    }
    {
      if ($0 ~ ("^[[:space:]]*(export[[:space:]]+)?" k "=")) {
        val_part = $0
        sub(("^[[:space:]]*(export[[:space:]]+)?" k "="), "", val_part)
        val = parse_val(val_part)
      }
    }
    END { printf "%s", val }
  ' "$file"
}

grub_has_hidden() {
  local file="$1"
  grep -qE '^[[:space:]]*(export[[:space:]]+)?GRUB_HIDDEN_TIMEOUT[A-Za-z0-9_]*=' "$file"
}

has_text_entry_in_cfg() {
  local cfg="$1" block=""
  block=$(sed -n '/^### BEGIN \/etc\/grub\.d\/41_nyxus_text ###$/,/^### END \/etc\/grub\.d\/41_nyxus_text ###$/p' "$cfg" | grep -vE '^(###|[[:space:]]*$)' || true)
  if [[ -n "$block" ]]; then
    return 0
  fi
  if grep -qF "menuentry 'Nyxus (safe, text boot)'" "$cfg"; then
    return 0
  fi
  return 1
}

check_cfg() {
  local cfg="$1" rc=0
  if grep -qE 'timeout_style=(hidden|countdown)' "$cfg"; then
    bad "staged grub.cfg still sets timeout_style=hidden or countdown"
    rc=1
  else
    ok "staged grub.cfg: no hidden/countdown timeout_style"
  fi
  if grep -qE '^[[:space:]]*set timeout_style=menu([[:space:]]|$)' "$cfg"; then
    ok "staged grub.cfg: set timeout_style=menu present"
  else
    warn "staged grub.cfg: no explicit 'set timeout_style=menu' line (GRUB defaults to menu)"
  fi
  if has_text_entry_in_cfg "$cfg"; then
    bad "staged grub.cfg still contains 41_nyxus_text entry"
    rc=1
  else
    ok "staged grub.cfg: no 41_nyxus_text entry"
  fi
  return "$rc"
}

# ── Pre-flight (shared by --dry-run and --apply; strictly read-only) ────────────────────────────────────────────
PRE_FAIL=0

check_dir_entry() {
  local path="$1" req="$2" disp="${1#"$R"}"
  if [[ -L "$path" ]]; then
    bad "$disp is a symlink — refusing to traverse or write through it"
    PRE_FAIL=1
  elif [[ -e "$path" ]]; then
    if [[ ! -d "$path" ]]; then
      bad "$disp exists and is not a directory"
      PRE_FAIL=1
    fi
  elif [[ "$req" == "required" ]]; then
    bad "$disp directory is missing"
    PRE_FAIL=1
  fi
}

preflight() {
  local d cur_style cur_timeout mode
  PRE_FAIL=0
  say "== PRE-FLIGHT ($(now))"

  for d in "$R/etc" "$R/etc/default" "$R/boot" "$R/boot/grub"; do
    check_dir_entry "$d" required
  done
  for d in "$R/etc/grub.d" "$R/var" "$R/var/lib" "$R/var/lib/nyxus" "$R/var/lib/nyxus/owner-steps" "$STATE_BASE"; do
    check_dir_entry "$d" optional
  done

  if [[ -L "$DEFAULT_GRUB" ]]; then
    bad "/etc/default/grub is a symlink — refusing"
    PRE_FAIL=1
  elif [[ ! -e "$DEFAULT_GRUB" ]]; then
    bad "/etc/default/grub is missing"
    PRE_FAIL=1
  elif [[ ! -f "$DEFAULT_GRUB" ]]; then
    bad "/etc/default/grub is not a regular file"
    PRE_FAIL=1
  elif [[ ! -r "$DEFAULT_GRUB" ]]; then
    bad "/etc/default/grub is not readable"
    PRE_FAIL=1
  else
    ok "/etc/default/grub is a readable regular file"
    cur_style=$(grub_val GRUB_TIMEOUT_STYLE "$DEFAULT_GRUB")
    cur_timeout=$(grub_val GRUB_TIMEOUT "$DEFAULT_GRUB")
    say "        GRUB_TIMEOUT_STYLE=${cur_style:-<unset>}  GRUB_TIMEOUT=${cur_timeout:-<unset>}"
    if grub_has_hidden "$DEFAULT_GRUB"; then
      say "        GRUB_HIDDEN_TIMEOUT* active key(s) present (will be removed)"
    else
      ok "no active GRUB_HIDDEN_TIMEOUT* keys"
    fi
    if [[ "$cur_timeout" == "0" || "$cur_timeout" == "1" ]]; then
      say "        GRUB_TIMEOUT=$cur_timeout will be restored to 5"
    elif [[ -n "$cur_timeout" ]]; then
      ok "GRUB_TIMEOUT=$cur_timeout preserved (not 0 or 1)"
    fi
  fi

  if [[ -L "$TEXT_ENTRY" ]]; then
    bad "/etc/grub.d/41_nyxus_text is a symlink — refusing"
    PRE_FAIL=1
  elif [[ -e "$TEXT_ENTRY" ]]; then
    if [[ ! -f "$TEXT_ENTRY" ]]; then
      bad "/etc/grub.d/41_nyxus_text exists and is not a regular file"
      PRE_FAIL=1
    else
      if mode=$(stat -c '%a' -- "$TEXT_ENTRY"); then
        say "        /etc/grub.d/41_nyxus_text present (mode $mode): will be disabled (0644) and archived"
      else
        bad "could not stat /etc/grub.d/41_nyxus_text"
        PRE_FAIL=1
      fi
      if [[ "$MODE" == "apply" && ! -r "$TEXT_ENTRY" ]]; then
        bad "/etc/grub.d/41_nyxus_text is not readable"
        PRE_FAIL=1
      fi
    fi
  else
    ok "/etc/grub.d/41_nyxus_text not present (nothing to archive)"
  fi

  if [[ -L "$GRUB_CFG" ]]; then
    bad "/boot/grub/grub.cfg is a symlink — refusing"
    PRE_FAIL=1
  elif [[ -e "$GRUB_CFG" ]]; then
    if [[ ! -f "$GRUB_CFG" ]]; then
      bad "/boot/grub/grub.cfg exists and is not a regular file"
      PRE_FAIL=1
    elif [[ -r "$GRUB_CFG" ]]; then
      ok "/boot/grub/grub.cfg present (readable regular file)"
    elif [[ "$MODE" == "apply" ]]; then
      bad "/boot/grub/grub.cfg is not readable"
      PRE_FAIL=1
    else
      say "        /boot/grub/grub.cfg present (unreadable without root; --apply checks and backs it up)"
    fi
  else
    say "        /boot/grub/grub.cfg absent (will be created atomically with mode 0600)"
  fi

  if [[ -n "$R" && "$MODE" == "dry-run" ]]; then
    if [[ -z "${NYXUS_GRUB_MKCONFIG:-}" || -z "${NYXUS_GRUB_SCRIPT_CHECK:-}" ]]; then
      warn "NYXUS_OS_ROOT is set without both NYXUS_GRUB_MKCONFIG and NYXUS_GRUB_SCRIPT_CHECK (--apply will refuse)"
    fi
  fi
}

plan() {
  local diff_rc=0
  say ""
  say "== PLANNED CHANGES (read-only)"
  if [[ ! -L "$DEFAULT_GRUB" && -f "$DEFAULT_GRUB" && -r "$DEFAULT_GRUB" ]]; then
    if ! grub_filter < "$DEFAULT_GRUB" >/dev/null; then
      bad "grub_filter failed on /etc/default/grub"
      PRE_FAIL=1
    else
      diff -u --label /etc/default/grub --label '/etc/default/grub (after)' \
        "$DEFAULT_GRUB" <(grub_filter < "$DEFAULT_GRUB") || diff_rc=$?
      if (( diff_rc == 0 )); then
        ok "/etc/default/grub: already clean (no key edits needed)"
      elif (( diff_rc != 1 )); then
        bad "diff failed on /etc/default/grub (exit $diff_rc)"
        PRE_FAIL=1
      fi
    fi
  fi
  if [[ ! -L "$TEXT_ENTRY" && -f "$TEXT_ENTRY" ]]; then
    say "chmod 0644 /etc/grub.d/41_nyxus_text && archive to ${STATE_BASE#"$R"}/applied-<stamp>.<pid>/archived/41_nyxus_text (never deleted)"
  fi
  say "grub-mkconfig -o <staging> ; grub-script-check <staging> ; content checks ; install -T -m 0600 + mv -fT -> /boot/grub/grub.cfg"
  say "note: /var/lib/nyxus-boot-earth/grub.orig is NEVER restored (non-hidden keys are preserved)"
  say "apply: sudo bash $0 --apply"
}

# ── Apply & Rollback machinery ──────────────────────────────────────────────────────────────────────────────────
RUN_DIR=""
MANIFEST=""
GRUB_TMP=""
CFG_TMP=""
GRUB_TOUCHED=0
TEXT_TOUCHED=0
GRUB_CFG_REPLACED=0
ROLLBACK_ACTIVE=0

move_to_partial() {
  local p="$1" base dst
  [[ -n "$p" && ( -e "$p" || -L "$p" ) ]] || return 0
  mkdir -p -- "$RUN_DIR/partial" || return 1
  base=$(basename -- "$p") || return 1
  dst=$(fresh "$RUN_DIR/partial/$base") || return 1
  mv -fT -- "$p" "$dst"
}

file_matches_backup() {
  local backup="$1" target="$2" b_mode t_mode
  [[ ! -L "$target" && -f "$target" ]] || return 1
  cmp -s -- "$backup" "$target" || return 1
  b_mode=$(stat -c '%a' -- "$backup") || return 1
  t_mode=$(stat -c '%a' -- "$target") || return 1
  [[ "$b_mode" == "$t_mode" ]]
}

atomic_restore() {
  local backup_file="$1" dst="$2" dir base tmp
  dir=$(dirname -- "$dst") || return 1
  base=$(basename -- "$dst") || return 1
  tmp=$(mktemp "$dir/.${base}.undo-grub-hidden.rb.XXXXXX") || return 1
  if ! cp -a -- "$backup_file" "$tmp"; then
    move_to_partial "$tmp"
    return 1
  fi
  if ! mv -fT -- "$tmp" "$dst"; then
    move_to_partial "$tmp"
    return 1
  fi
  return 0
}

record_manifest() {
  local tag="$1" file="$2" label="${3:-${2#"$R"}}" mode sum
  mode=$(stat -c '%a' -- "$file") || return 1
  sum=$(sha "$file") || return 1
  printf '%s\t%s\t%s\t%s\n' "$tag" "$mode" "$sum" "$label" >> "$MANIFEST" || return 1
}

backup_file() {
  local file="$1" rel="$2" dst
  dst="$RUN_DIR/backup$rel"
  mkdir -p -- "$(dirname -- "$dst")" || return 1
  cp -a -- "$file" "$dst" || return 1
  record_manifest orig "$file" || return 1
}

backup_all() {
  mkdir -p -- "$STATE_BASE" || return 1
  if [[ -L "$STATE_BASE" || ! -d "$STATE_BASE" ]]; then
    return 1
  fi
  RUN_DIR=$(fresh "$STATE_BASE/run") || return 1
  mkdir -m 0700 -- "$RUN_DIR" || return 1
  mkdir -p -- "$RUN_DIR/backup" "$RUN_DIR/archived" || return 1
  MANIFEST="$RUN_DIR/manifest"
  : > "$MANIFEST" || return 1

  backup_file "$DEFAULT_GRUB" "/etc/default/grub" || return 1
  if [[ ! -L "$TEXT_ENTRY" && -f "$TEXT_ENTRY" ]]; then
    backup_file "$TEXT_ENTRY" "/etc/grub.d/41_nyxus_text" || return 1
  fi
  if [[ ! -L "$GRUB_CFG" && -f "$GRUB_CFG" ]]; then
    backup_file "$GRUB_CFG" "/boot/grub/grub.cfg" || return 1
  fi
  return 0
}

atomic_write_grub() {
  local planned="$1" dir tmp tmp_ug orig_ug
  dir=$(dirname -- "$DEFAULT_GRUB") || return 1
  tmp=$(mktemp "$dir/.grub.undo-grub-hidden.XXXXXX") || return 1
  GRUB_TMP="$tmp"
  cat -- "$planned" > "$tmp" || return 1
  if [[ "$EUID" -eq 0 ]]; then
    chown --reference="$DEFAULT_GRUB" -- "$tmp" || return 1
  else
    tmp_ug=$(stat -c '%u:%g' -- "$tmp") || return 1
    orig_ug=$(stat -c '%u:%g' -- "$DEFAULT_GRUB") || return 1
    if [[ "$tmp_ug" != "$orig_ug" ]]; then
      chown --reference="$DEFAULT_GRUB" -- "$tmp" || return 1
    fi
  fi
  chmod --reference="$DEFAULT_GRUB" -- "$tmp" || return 1
  cmp -s -- "$planned" "$tmp" || return 1
  GRUB_TOUCHED=1
  mv -fT -- "$tmp" "$DEFAULT_GRUB" || return 1
  GRUB_TMP=""
  return 0
}

install_cfg() {
  local stage="$1" dir tmp mode
  dir=$(dirname -- "$GRUB_CFG") || return 1
  tmp=$(mktemp "$dir/.grub.cfg.undo-grub-hidden.XXXXXX") || return 1
  CFG_TMP="$tmp"
  install -T -m 0600 -- "$stage" "$tmp" || return 1
  [[ ! -L "$tmp" && -f "$tmp" ]] || return 1
  mode=$(stat -c '%a' -- "$tmp") || return 1
  [[ "$mode" == "600" ]] || return 1
  GRUB_CFG_REPLACED=1
  mv -fT -- "$tmp" "$GRUB_CFG" || return 1
  CFG_TMP=""
  return 0
}

rollback() {
  # Shield against re-entrancy and signals so boot files always finish restoring.
  trap '' INT TERM HUP
  trap - ERR
  set +e
  set +E
  if (( ROLLBACK_ACTIVE )); then
    return 0
  fi
  ROLLBACK_ACTIVE=1

  local rc=0 rb_arch="" b_grub="$RUN_DIR/backup/etc/default/grub"
  local b_text="$RUN_DIR/backup/etc/grub.d/41_nyxus_text"
  local b_cfg="$RUN_DIR/backup/boot/grub/grub.cfg"

  say ""
  say "== ROLLBACK ($(now))"

  if [[ -n "$GRUB_TMP" && ( -e "$GRUB_TMP" || -L "$GRUB_TMP" ) ]]; then
    if move_to_partial "$GRUB_TMP"; then
      ok "moved partial grub temp file into archive"
    else
      bad "could not move partial temp file: $GRUB_TMP"
      rc=1
    fi
  fi
  GRUB_TMP=""
  if [[ -n "$CFG_TMP" && ( -e "$CFG_TMP" || -L "$CFG_TMP" ) ]]; then
    if move_to_partial "$CFG_TMP"; then
      ok "moved partial grub.cfg temp file into archive"
    else
      bad "could not move partial temp file: $CFG_TMP"
      rc=1
    fi
  fi
  CFG_TMP=""

  if (( GRUB_TOUCHED )) && [[ -f "$b_grub" ]]; then
    if file_matches_backup "$b_grub" "$DEFAULT_GRUB"; then
      ok "/etc/default/grub unchanged"
    elif atomic_restore "$b_grub" "$DEFAULT_GRUB"; then
      ok "restored /etc/default/grub"
    else
      bad "could not restore /etc/default/grub"
      rc=1
    fi
  fi

  if (( TEXT_TOUCHED )) && [[ -f "$b_text" ]]; then
    if file_matches_backup "$b_text" "$TEXT_ENTRY"; then
      ok "/etc/grub.d/41_nyxus_text unchanged"
    elif atomic_restore "$b_text" "$TEXT_ENTRY"; then
      ok "restored /etc/grub.d/41_nyxus_text"
    else
      bad "could not restore /etc/grub.d/41_nyxus_text"
      rc=1
    fi
  fi

  if (( GRUB_CFG_REPLACED )); then
    if [[ -f "$b_cfg" ]]; then
      if file_matches_backup "$b_cfg" "$GRUB_CFG"; then
        ok "/boot/grub/grub.cfg unchanged"
      elif atomic_restore "$b_cfg" "$GRUB_CFG"; then
        ok "restored /boot/grub/grub.cfg"
      else
        bad "could not restore /boot/grub/grub.cfg"
        rc=1
      fi
    elif [[ ! -L "$GRUB_CFG" && -f "$GRUB_CFG" ]]; then
      if move_to_partial "$GRUB_CFG"; then
        ok "moved newly created /boot/grub/grub.cfg into archive"
      else
        bad "could not move newly created /boot/grub/grub.cfg aside"
        rc=1
      fi
    fi
  fi

  if [[ -n "$RUN_DIR" && -d "$RUN_DIR" ]]; then
    rb_arch=$(fresh "$STATE_BASE/rolled-back")
    if [[ -n "$rb_arch" ]] && mv -T -- "$RUN_DIR" "$rb_arch"; then
      ok "archived rollback state in ${rb_arch#"$R"}"
    else
      bad "could not archive run dir ${RUN_DIR#"$R"}"
      rb_arch="$RUN_DIR"
      rc=1
    fi
  fi

  if (( rc == 0 )); then
    say "rolled back: every boot file is restored to its exact prior state (archive: ${rb_arch#"$R"})"
    exit 4
  fi

  say "ROLLBACK INCOMPLETE. Backups are kept in ${rb_arch#"$R"}/backup."
  say "Restore manually with cp -a from ${rb_arch#"$R"}/backup/etc/... and .../boot/grub/grub.cfg."
  exit 5
}

fail_apply() {
  bad "$*"
  rollback
}

run_grub_mkconfig() {
  local stage="$1"
  if [[ -n "$R" ]]; then
    NYXUS_OS_ROOT="$R" "$GRUB_MKCONFIG_BIN" -o "$stage"
  else
    "$GRUB_MKCONFIG_BIN" -o "$stage"
  fi
}

run_grub_script_check() {
  local stage="$1"
  if [[ -n "$R" ]]; then
    NYXUS_OS_ROOT="$R" "$GRUB_SCRIPT_CHECK_BIN" "$stage"
  else
    "$GRUB_SCRIPT_CHECK_BIN" "$stage"
  fi
}

do_apply() {
  local grub_needs_edit=0 text_present=0 cfg_needs_regen=0
  local fail_arch="" planned="" stage="" applied_arch=""
  local final_style="" final_timeout="" cfg_mode="" arch_mode=""

  [[ -n "$R" || "$EUID" -eq 0 ]] || refuse "--apply needs root: sudo bash $0 --apply"

  if [[ -n "$R" ]]; then
    [[ -n "${NYXUS_GRUB_MKCONFIG:-}" && -n "${NYXUS_GRUB_SCRIPT_CHECK:-}" ]] \
      || refuse "NYXUS_OS_ROOT is set but NYXUS_GRUB_MKCONFIG or NYXUS_GRUB_SCRIPT_CHECK is unset (refusing to touch real system tools)"
  fi

  GRUB_MKCONFIG_BIN=$(command -v -- "$GRUB_MKCONFIG") \
    || refuse "grub-mkconfig command not found: $GRUB_MKCONFIG"
  GRUB_SCRIPT_CHECK_BIN=$(command -v -- "$GRUB_SCRIPT_CHECK") \
    || refuse "grub-script-check command not found: $GRUB_SCRIPT_CHECK"
  [[ -f "$GRUB_MKCONFIG_BIN" && -x "$GRUB_MKCONFIG_BIN" ]] \
    || refuse "grub-mkconfig is not an executable file: $GRUB_MKCONFIG_BIN"
  [[ -f "$GRUB_SCRIPT_CHECK_BIN" && -x "$GRUB_SCRIPT_CHECK_BIN" ]] \
    || refuse "grub-script-check is not an executable file: $GRUB_SCRIPT_CHECK_BIN"

  if [[ -n "$R" ]]; then
    local real_mkcfg
    real_mkcfg=$(realpath -- "$GRUB_MKCONFIG_BIN") \
      || refuse "could not resolve NYXUS_GRUB_MKCONFIG: $GRUB_MKCONFIG_BIN"
    case "$real_mkcfg" in
      /usr/bin/grub-mkconfig|/usr/sbin/grub-mkconfig|/bin/grub-mkconfig|/sbin/grub-mkconfig)
        refuse "NYXUS_OS_ROOT is set but NYXUS_GRUB_MKCONFIG resolves to the real system binary ($real_mkcfg)"
        ;;
    esac
  fi

  preflight
  (( PRE_FAIL == 0 )) || refuse "pre-flight failed (see FAIL lines above)"

  # Check if the system is already completely clean before creating state dirs or touching files.
  grub_filter < "$DEFAULT_GRUB" >/dev/null || refuse "grub_filter failed on /etc/default/grub"
  if ! cmp -s -- "$DEFAULT_GRUB" <(grub_filter < "$DEFAULT_GRUB"); then
    grub_needs_edit=1
  fi
  if [[ -f "$TEXT_ENTRY" ]]; then
    text_present=1
  fi
  if [[ ! -s "$GRUB_CFG" ]]; then
    cfg_needs_regen=1
  elif grep -qE 'timeout_style=(hidden|countdown)' "$GRUB_CFG" || has_text_entry_in_cfg "$GRUB_CFG"; then
    cfg_needs_regen=1
  fi
  if (( grub_needs_edit == 0 && text_present == 0 && cfg_needs_regen == 0 )); then
    say ""
    say "already clean: /etc/default/grub has visible menu, 41_nyxus_text is absent, and /boot/grub/grub.cfg is clean — nothing to change"
    exit 0
  fi

  say ""
  say "== APPLY ($(now))"
  if ! backup_all; then
    if [[ -n "$RUN_DIR" && -d "$RUN_DIR" ]]; then
      fail_arch=$(fresh "$STATE_BASE/backup-failed" || true)
      if [[ -n "$fail_arch" ]]; then
        mv -T -- "$RUN_DIR" "$fail_arch" || warn "could not rename partial backup dir ${RUN_DIR#"$R"}"
      fi
    fi
    refuse "could not create pre-apply backup under ${STATE_BASE#"$R"}"
  fi
  ok "pre-apply backups saved in ${RUN_DIR#"$R"}/backup"

  # From this point forward, any error or signal rolls back cleanly.
  set -E
  trap '(( BASH_SUBSHELL == 0 )) && fail_apply "unexpected failure at line $LINENO"' ERR
  trap 'say "interrupted by signal"; rollback' INT TERM HUP

  planned="$RUN_DIR/grub.planned"
  grub_filter < "$DEFAULT_GRUB" > "$planned" || fail_apply "could not compute surgical /etc/default/grub update"
  if ! cmp -s -- "$DEFAULT_GRUB" "$planned"; then
    atomic_write_grub "$planned" || fail_apply "could not atomically update /etc/default/grub"
    ok "/etc/default/grub updated atomically (surgical key-only revert)"
  else
    ok "/etc/default/grub already clean (left untouched)"
  fi

  if (( text_present )); then
    TEXT_TOUCHED=1
    chmod 0644 -- "$TEXT_ENTRY" || fail_apply "could not disable (chmod 0644) /etc/grub.d/41_nyxus_text"
    mv -fT -- "$TEXT_ENTRY" "$RUN_DIR/archived/41_nyxus_text" || fail_apply "could not archive /etc/grub.d/41_nyxus_text"
    ok "/etc/grub.d/41_nyxus_text disabled (0644) and archived (not deleted)"
  fi

  stage="$RUN_DIR/grub.cfg.staged"
  say "-- grub-mkconfig"
  run_grub_mkconfig "$stage" || fail_apply "grub-mkconfig failed"
  if [[ -L "$stage" || ! -s "$stage" ]]; then
    fail_apply "grub-mkconfig did not produce a non-empty regular staging file"
  fi
  say "-- grub-script-check"
  run_grub_script_check "$stage" || fail_apply "grub-script-check rejected the staged grub.cfg"
  ok "grub-script-check passed"
  check_cfg "$stage" || fail_apply "staged grub.cfg failed content checks"

  install_cfg "$stage" || fail_apply "could not atomically install /boot/grub/grub.cfg"
  ok "installed /boot/grub/grub.cfg (0600, atomic rename)"

  # Post-install verification
  [[ ! -L "$DEFAULT_GRUB" && -f "$DEFAULT_GRUB" ]] || fail_apply "post-check: /etc/default/grub is not a regular file"
  final_style=$(grub_val GRUB_TIMEOUT_STYLE "$DEFAULT_GRUB")
  final_timeout=$(grub_val GRUB_TIMEOUT "$DEFAULT_GRUB")
  [[ "$final_style" == "menu" ]] || fail_apply "post-check: GRUB_TIMEOUT_STYLE is '$final_style', expected 'menu'"
  if grub_has_hidden "$DEFAULT_GRUB"; then
    fail_apply "post-check: active GRUB_HIDDEN_TIMEOUT* key still present"
  fi
  if [[ "$final_timeout" == "0" || "$final_timeout" == "1" ]]; then
    fail_apply "post-check: GRUB_TIMEOUT is still '$final_timeout'"
  fi
  if [[ -e "$TEXT_ENTRY" || -L "$TEXT_ENTRY" ]]; then
    fail_apply "post-check: /etc/grub.d/41_nyxus_text still exists in /etc/grub.d"
  fi
  if (( text_present )); then
    [[ ! -L "$RUN_DIR/archived/41_nyxus_text" && -f "$RUN_DIR/archived/41_nyxus_text" ]] \
      || fail_apply "post-check: archived 41_nyxus_text missing"
    arch_mode=$(stat -c '%a' -- "$RUN_DIR/archived/41_nyxus_text") || fail_apply "post-check: could not stat archived 41_nyxus_text"
    [[ "$arch_mode" == "644" ]] || fail_apply "post-check: archived 41_nyxus_text mode is $arch_mode, expected 644"
  fi
  [[ ! -L "$GRUB_CFG" && -f "$GRUB_CFG" ]] || fail_apply "post-check: /boot/grub/grub.cfg is not a regular file"
  cfg_mode=$(stat -c '%a' -- "$GRUB_CFG") || fail_apply "post-check: could not stat /boot/grub/grub.cfg"
  [[ "$cfg_mode" == "600" ]] || fail_apply "post-check: /boot/grub/grub.cfg mode is $cfg_mode, expected 600"
  cmp -s -- "$stage" "$GRUB_CFG" || fail_apply "post-check: /boot/grub/grub.cfg does not match staged file"

  record_manifest new "$DEFAULT_GRUB" || fail_apply "could not record /etc/default/grub in manifest"
  record_manifest new "$GRUB_CFG" || fail_apply "could not record /boot/grub/grub.cfg in manifest"
  if (( text_present )); then
    record_manifest archived "$RUN_DIR/archived/41_nyxus_text" "archived/41_nyxus_text" \
      || fail_apply "could not record archived 41_nyxus_text in manifest"
  fi
  printf 'applied\t%s\n' "$(now)" >> "$MANIFEST" || fail_apply "could not finalize manifest"

  # All boot files and the manifest are verified on disk. Shield the final directory rename from signals.
  trap '' INT TERM HUP
  trap - ERR
  set +E

  if applied_arch=$(fresh "$STATE_BASE/applied") && mv -T -- "$RUN_DIR" "$applied_arch"; then
    RUN_DIR="$applied_arch"
  else
    warn "applied cleanly, but could not rename state dir ${RUN_DIR#"$R"} (backups remain there)"
    applied_arch="$RUN_DIR"
  fi
  trap - INT TERM HUP

  say ""
  say "DONE ($(now)): GRUB menu is visible (GRUB_TIMEOUT_STYLE=$final_style, GRUB_TIMEOUT=${final_timeout:-<default>})."
  say "Backups and archives kept in: ${applied_arch#"$R"}"
}

case "$MODE" in
  dry-run)
    preflight
    plan
    if (( PRE_FAIL )); then
      say ""
      say "pre-flight has FAIL lines: --apply would refuse"
      exit 3
    fi
    ;;
  apply)
    do_apply
    ;;
esac
