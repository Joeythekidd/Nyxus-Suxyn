// Nyxus Suxyn — the polkit agent's own process (acc-polkit, 2026-12-05).
//
//   qs -p <shell dir>/polkit-agent.qml      (started and watched by scripts/nyxus-polkit-agent-start)
//
// A second, small Quickshell instance that loads only the password prompt (PolkitSheet, standalone)
// from this same shell directory, so it shares the Theme, the glass and the controls, but not the main
// shell's event loop: a busy, frozen or restarting shell can never swallow an admin request. If this
// process stops answering, the launcher ends it and starts the stock hyprpolkitagent.
// The file name is lower-case on purpose: the main shell's type scan ignores it.
import Quickshell

ShellRoot {
    settings.watchFiles: false
    PolkitSheet { standalone: true }
}
