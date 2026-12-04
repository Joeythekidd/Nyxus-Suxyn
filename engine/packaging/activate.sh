#!/usr/bin/env bash
# Make an installed Nyxus Media build the one that runs, keeping the one
# before it as `previous` for a one-step rollback (activate.sh --undo).
#
#   activate.sh <build-id>   point ~/.local/opt/nyxus-media/current at it
#   activate.sh --undo       point current back at previous
#   activate.sh --status     show current / previous / installed builds
#   activate.sh --dbus-activation on|off
#                            link (or unlink) current's MPRIS D-Bus service file
#                            into ~/.local/share/dbus-1/services. Off by default:
#                            with it on, anything calling the player's MPRIS
#                            name starts the player if it is closed.
#
# Switching to a new build first takes a sqlite .backup of library.db (library.db.bak-<date>-q018);
# --undo prints the restore command. Override the path with NYXUS_MEDIA_DB (tests).
# Only the two symlinks change. Builds are never removed. A running player
# keeps the build it started with until it is closed and opened again.
set -euo pipefail
ROOT="${NYXUS_MEDIA_ROOT:-${HOME}/.local/opt/nyxus-media}"
DB="${NYXUS_MEDIA_DB:-${HOME}/.local/share/nyxus/media/library.db}"
# Consistent copy of the library before a build that migrates it runs for the first time.
# The data (genres, covers) is not rolled back by switching binaries, so keep a way back.
backup_db() {
    [[ -f "$DB" ]] || { echo "no library.db yet; nothing to back up"; return 0; }
    command -v sqlite3 >/dev/null || { echo "sqlite3 not found: cannot back up library.db" >&2; return 1; }
    local dst="$DB.bak-$(date +%Y%m%d-%H%M%S)-q018"
    sqlite3 "$DB" ".backup '$dst'" || { echo "library.db backup FAILED; not switching" >&2; return 1; }
    [[ "$(sqlite3 "$dst" 'PRAGMA integrity_check')" == ok ]] || { echo "backup failed integrity check; not switching" >&2; return 1; }
    echo "library.db backed up -> $dst"
    echo "  restore (only if the new build damaged data, with the player CLOSED):"
    echo "    cp '$dst' '$DB' && rm -f '$DB-wal' '$DB-shm'"
}
cur() { readlink "$ROOT/current" 2>/dev/null || true; }
prev() { readlink "$ROOT/previous" 2>/dev/null || true; }
case "${1:-}" in
    --status|"")
        echo "current : $(cur)"; echo "previous: $(prev)"
        echo "installed:"; ls -1 "$ROOT" 2>/dev/null | grep -v -e '^current$' -e '^previous$' | sed 's/^/  /'
        exit 0 ;;
    --dbus-activation)
        svc="org.mpris.MediaPlayer2.nyxus_media.service"
        dst="${HOME}/.local/share/dbus-1/services/$svc"
        if [[ "${2:-}" == on ]]; then
            mkdir -p "$(dirname "$dst")"
            [[ -e "$dst" && ! -L "$dst" ]] && { echo "$dst exists and is not ours; left alone" >&2; exit 1; }
            ln -sfn "$ROOT/current/share/dbus-1/services/$svc" "$dst"; echo "linked $dst"
        elif [[ "${2:-}" == off ]]; then
            if [[ -L "$dst" ]]; then
                mkdir -p "${HOME}/.nyxus/archive"
                mv "$dst" "${HOME}/.nyxus/archive/$svc.link-$(date +%Y%m%d-%H%M%S)"; echo "unlinked (moved to ~/.nyxus/archive)"
            else echo "not linked"; fi
        else echo "usage: activate.sh --dbus-activation on|off" >&2; exit 2; fi
        exit 0 ;;
    --undo)
        p="$(prev)"; [[ -n "$p" && -x "$ROOT/$p/bin/nyxus-media-app" ]] || { echo "no previous build to go back to" >&2; exit 1; }
        c="$(cur)"
        latest="$(ls -1t "$DB".bak-*-q018 2>/dev/null | head -1 || true)"
        if [[ -n "$latest" ]]; then
            echo "A library.db backup from before the new build exists: $latest"
            echo "  Binary rollback does not undo data changes. To restore the data too (player CLOSED):"
            echo "    cp '$latest' '$DB' && rm -f '$DB-wal' '$DB-shm'"
        fi
        ln -sfn "$p" "$ROOT/current"
        [[ -n "$c" ]] && ln -sfn "$c" "$ROOT/previous"
        echo "current -> $p (previous -> ${c:-none})" ;;
    *)
        id="$1"
        [[ -x "$ROOT/$id/bin/nyxus-media-app" ]] || { echo "not installed: $ROOT/$id" >&2; exit 1; }
        c="$(cur)"
        [[ "$c" == "$id" ]] && { echo "already current: $id"; exit 0; }
        backup_db
        [[ -n "$c" ]] && ln -sfn "$c" "$ROOT/previous"
        ln -sfn "$id" "$ROOT/current"
        echo "current -> $id (previous -> ${c:-none})" ;;
esac
"$ROOT/current/bin/nyxus-media-app" --version
