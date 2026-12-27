# scripts/fence: test tools for the sealed test session

The sealed test session (the "fence") runs the shell on a headless sway. Hyprland is never started there.

- `hypremu.py`: a small stand-in for Hyprland's two IPC sockets, answered from sway, so the shell's window code
  (WinCtl, WinDeco, the title bars of WinBars) runs in the fence. It copies one thing from the real compositor on
  purpose: `focuswindow` moves the pointer to the middle of the window it focused, unless `cursor:no_warps` is on.
  Start it before the shell (`SWAYSOCK` set), and start the shell with `HYPRLAND_INSTANCE_SIGNATURE` set to the
  same name. `hyprctl hypremu` (any request named `hypremu`) answers its counters.
- `fence-client.py`: a bare test window with no title bar of its own.

These files are kept in the repository because the first emulator (2026-12-04) lived in scratch and was lost.
It is a stand-in, not the compositor: a pass here shows the shell's own logic, by real pointer events.

## wb-harness: the title-bar tests (winbar-jump-1212)
- `act-jump.txt`: two bare windows; press on the bar of the one NOT in front (small move, release), a real drag of an
  inactive and of the active window, double-click maximise and restore, the maximise and close buttons.
- `act-safety.txt`: the option `cursor:no_warps` must never stay on (a reset lost once: `/run/fx/dropoff`), a compositor
  that ignores the keyword (`/run/fx/ignorekw`: the drag re-base guard, `jumpsCaught`), a drag afterwards, a right-click.
- `pre-hypremu.sh` / `run-wb.sh`: how the fence starts hypremu for one run and switches it off again afterwards.
