# ════════════════════════════════════════════════════════════════════
# nyxus-app-guard.sh — sourced by the /opt/nyxus app wrappers
#
# WHY THIS EXISTS
#   bin/ installs wholesale into every user's ~/.local/bin, so the thin
#   wrappers (nyxus-notepad, nyxus-doctor, nyxus-launcher, …) ship to
#   everyone. The Python payloads they exec live in /opt/nyxus, which is
#   NOT in this repository and is not staged by tools/apply-shell.sh or
#   by the ISO builder. On any machine that is not the author's, those
#   wrappers therefore land on a file that is not there and the user is
#   shown the raw interpreter error:
#
#       python3: can't open file '/opt/nyxus/nyxus_notepad.py':
#       [Errno 2] No such file or directory
#
#   That reads like a broken install. It is actually a component that was
#   never shipped, and the difference matters: there is nothing the user
#   can repair. Say so, once, in the product's own voice.
#
#   This does not make the apps work — only shipping /opt/nyxus does. It
#   makes their absence legible.
#
# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ════════════════════════════════════════════════════════════════════

# nyxus_require_app <payload-path> <friendly name>
# Returns cleanly when the payload is present; otherwise explains and exits 127
# (the shell's "command not found", which is what this effectively is).
nyxus_require_app() {
  local payload="${1:-}" name="${2:-This NYXUS app}"
  [[ -f "${payload}" ]] && return 0

  printf '%s is not available on this system.\n\n' "${name}" >&2
  printf '  It needs:  %s\n\n' "${payload}" >&2
  printf 'That file is part of the NYXUS application suite, which is not\n' >&2
  printf 'included in this installation — the desktop, its shell and its\n' >&2
  printf 'tooling are all present, but the bundled apps are distributed\n' >&2
  printf 'separately. This is not a fault in your install and there is\n' >&2
  printf 'nothing to repair.\n\n' >&2
  printf 'Everything else keeps working. Settings, the launcher, the panel\n' >&2
  printf 'and all %s tooling commands are unaffected.\n' 'nyxus-*' >&2

  if [[ -n "${NYXUS_APP_DIR:-}" ]]; then
    printf '\nNYXUS_APP_DIR is set to %s — if the suite is installed\n' "${NYXUS_APP_DIR}" >&2
    printf 'somewhere else, point that variable at it.\n' >&2
  fi
  exit 127
}
