// NyxOpen.js — ONE door for "open this file". Redesign build phase, 2026-11-28.
//
// Start's RECENT reads ~/.local/share/recently-used.xbel, the shared XDG registry. Nothing on this
// desktop wrote it: almost no GTK app is installed and no Nyxus app registered what it opened, so
// the list stayed empty while the launcher faithfully read it. nyxus-open is the fix: it registers
// the path (honouring the privacy switch, files only) and then opens it.
//
//   open(path)  the argv that opens PATH with the system default AND registers it
//   note(path)  the argv that only registers it, for an app that is already showing the file
//               (the Viewer, Reader, Archive and Notes call this from their `at`)
//
// Where it is (T-0034 / PRP-0032): /usr/local/bin on an installed system (build-iso stages repo/bin there),
// ~/.local/bin on a dev machine, else wherever PATH has it. Only ~/.local/bin was tried, so on a fresh install
// RECENT stayed empty for good. The helper lives outside this tree, so a machine without it must still open
// things: with no nyxus-open the same argv falls back to plain xdg-open, and note() does nothing.
.pragma library

var SH = 'for h in /usr/local/bin/nyxus-open "$HOME/.local/bin/nyxus-open" "$(command -v nyxus-open)"; do '
       + 'if [ -n "$h" ] && [ -x "$h" ]; then exec "$h" "$@"; fi; done; '
       + 'if [ "$1" = "--register-only" ]; then exit 0; fi; '
       + 'exec xdg-open "$1"';

function open(path) { return ["sh", "-c", SH, "nyxus-open", String(path)]; }
function note(path) { return ["sh", "-c", SH, "nyxus-open", "--register-only", String(path)]; }
