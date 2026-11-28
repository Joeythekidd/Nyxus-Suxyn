// NyxOpen.js — ONE door for "open this file". Redesign build phase, 2026-11-28.
//
// Start's RECENT reads ~/.local/share/recently-used.xbel, the shared XDG registry. Nothing on this
// desktop wrote it: almost no GTK app is installed and no Nyxus app registered what it opened, so
// the list stayed empty while the launcher faithfully read it. ~/.local/bin/nyxus-open is the fix:
// it registers the path (honouring the privacy switch, files only) and then opens it.
//
//   open(path)  the argv that opens PATH with the system default AND registers it
//   note(path)  the argv that only registers it, for an app that is already showing the file
//               (the Viewer, Reader, Archive and Notes call this from their `at`)
//
// The helper lives outside this tree, so a machine without it must still open things: with no
// nyxus-open the same argv falls back to plain xdg-open, and note() does nothing.
.pragma library

var SH = 'h="$HOME/.local/bin/nyxus-open"; '
       + 'if [ -x "$h" ]; then exec "$h" "$@"; fi; '
       + 'if [ "$1" = "--register-only" ]; then exit 0; fi; '
       + 'exec xdg-open "$1"';

function open(path) { return ["sh", "-c", SH, "nyxus-open", String(path)]; }
function note(path) { return ["sh", "-c", SH, "nyxus-open", "--register-only", String(path)]; }
