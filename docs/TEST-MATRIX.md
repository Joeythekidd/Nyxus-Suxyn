# Test matrix

What has been tried on which machine, by area. Filled only from recorded evidence:
ledger rows (`LEDGER.md`, state of 2026-12-04), the release checklist
(`docs/RELEASE-CHECKLIST.md`), `docs/ISO.md`, `MAINTAINING.md` and the fence runs.
**Empty means "not tested".** A blank is not a pass.

## How to read it

- **Verified** = a ledger row marked DONE-VERIFIED. Most of these are *probe* checks
  on the live machine (the code is present, the unit is active, the IPC answers).
  They are not a full by-hand test of every case. The ledger id is given so you can read
  the evidence.
- **Partial / open** = the ledger says part is done or something is known to be wrong.
- **VM** = a QEMU virtual machine (UEFI with OVMF, or BIOS with SeaBIOS). Recorded in the
  release checklist for ISO #5 and #6 (September 2026). Nothing in this file says those
  results hold for a newer image.
- The Alienware column is the only machine the current build is developed and landed on.

## Machines

| Machine | What it is | Role in testing |
|---|---|---|
| Alienware | Ryzen 7 laptop, Radeon 780M plus NVIDIA RTX 5050 Mobile, UEFI | Primary. Everything is built and checked here. The sealed fence (headless test run) also runs here. |
| MSI | A second laptop, Intel, 20 cores | Runs Nyxus too (MAGMA look screenshots in `docs/from-msi/`). Has its own files in `machines/msi/`. Since 2026-12-04 it also hosts a second fence for behaviour-only checks (logs, layout, input), not for colour or performance. |
| IdeaPad | An older Lenovo laptop | No Nyxus Suxyn test is recorded. |
| VM | QEMU guest | ISO boot and install tests (September 2026, ISO #5 and #6). |

## Matrix

Legend: V = verified, P = partial or known problem, blank = not tested.

| Area | Alienware | MSI | IdeaPad | VM |
|---|---|---|---|---|
| Boot and installer | P: ledger `boot` 0 verified, 4 partial, 4 not started. Full-disk encryption is not started (`boot-fde`). A fallback kernel entry exists (`root-linux-lts`, V). | | | V for ISO #5/#6: UEFI boot to desktop; install ran to completion and the installed system booted to the greeter and the desktop (items 100, 119); BIOS path boots to the desktop (ISO #6, item 100). ISO #7 and later: not established. |
| Session and shell | V: `sess-start`, `sess-shell-supervise`, `sess-dbus-env`, `sess-autostart`, `sess-logout-confirm` | P: the shell loads in the MSI fence (same Quickshell and Qt versions as the Alienware, calibration run 2026-12-04) | | V: the shell reaches the desktop on ISO #6 (starfield, dock, widgets) |
| Login and lock | P: 0 verified, 3 partial, 9 not started. Lock unlocks only with PAM proof is partial (`login-lock`). | | | V: the real greeter logs in on an installed system (item 119) |
| Display | V: `disp-brightness`, `disp-project`. P: plugging in a monitor does nothing yet (`S04-15`) | | | |
| Audio | V: `aud-volume`, `aud-mic`, `aud-refresh`, `aud-eq`. Per-app mixer not started (`aud-mixer`). | | | |
| Bluetooth | V: `bt-toggle`. P: pairing new devices fails and needs a real-device test (`S04-02`). | | | |
| Network | V: `net-wifi`, `net-firewall`, `root-ssh-public`. P: captive-portal sign-in not started (`net-captive`). | | | |
| Power | V: `pow-menu`, `pow-graceful`, `pow-profiles`. Known problems: the NVIDIA GPU does not power down (`S04-06`); suspend and lid close have never been seen working (`S04-09`). | P: 45 W power cap is applied by `machines/msi/install.sh` (configured, no test result recorded here) | | |
| Input and shortcuts | V: `inp-shortcuts`, `inp-cheatsheet` | | | |
| Storage | V: `sto-usb-auto`, `root-health-checks` (SMART passed, btrfs scrub clean, 2026-12-04) | | | V: installed system shows the right disk figure (items 119, 120) |
| Backup and snapshots | V: `bak-snapshots`, `S04-01` (backup run and a byte-identical restore, 2026-12-04) | MSI is the backup target; its own backups: not tested | | |
| Updates | V: `upd-autoupdate` (timer active). The Nyxus update channel is blocked until the owner agrees. | | | |
| Security | P: 4 verified (`sec-pkexec-paths`, `sec-s2-env-policies`, `root-ssh-public`, `S04-04`), many partial or not started | | | |
| Recovery | V: `root-linux-lts`. 7 partial. | | | |
| Accounts | V: `acc-keyring`. Nyxus polkit password prompt is built but off (`S04-13`). | | | V: user created by the installer and logs in (item 119) |
| Screenshots | V: `shot-capture`, `shot-edit` | | | |
| Time and locale | V: `loc-time`, `loc-pot` | | | |
| Printing | P: 5 partial, 1 not started, 0 verified | | | |
| Accessibility | P: 7 partial, 2 not started, 0 verified | | | |
| Performance | P: known problem. The shell used about 50 to 70 percent of one CPU core and 1.6 GB of RAM when idle on 2026-12-04 (`S04-05`); a fix is being measured in the fence. | | | |
| Apps (Files, Notes, Media and the rest) | P: 11 verified, 24 partial, 11 not started | | | |

## Fence runs (headless, sealed)

The fence is a sealed test run of the shell (no real screen, no real network, stubbed
system tools). It is used by every build lane.

| Where | What it covers | What it cannot show |
|---|---|---|
| Alienware fence | load errors, layout, input by virtual pointer and keyboard, screenshots with true colour and blur, CPU numbers | real hardware: radios, suspend, GPU switching |
| MSI fence | load errors, logic, IPC, layout (about 8 s a run) | final colour, blur, CPU or performance numbers |

## What is missing

- No test of any kind is recorded on the IdeaPad for this build.
- The MSI has no recorded per-area results beyond the look screenshots and the fence calibration.
- No VM result is recorded for any image after ISO #6.
- No hardware has been tried that is not one of the owner's: no Intel-only laptop other than
  the MSI, no desktop PC, no single-display machine (`docs/ISO.md`).
- Suspend, lid close, real-device Bluetooth pairing, a second monitor and a real captive
  portal have never been seen working on any machine.

## How to add a result

1. Run the test. Keep the evidence: a ledger id, a fence run directory, or a dated note.
2. Put V or P in the cell, with the id. Never write V without evidence.
3. Say which image or commit it was run on.
