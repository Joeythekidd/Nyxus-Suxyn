# Building, running and checking Nyxus

This page is for people who change Nyxus: how the tree is laid out, how the
shell runs, how to check a change before it goes anywhere, and how to test it
without touching a live desktop. For writing an app see `APP-GUIDE.md`, for
the command surface `IPC.md`, for shipping `PACKAGING.md`. The product
rules are in `docs/design/NYXUS-DESIGN-GUIDE.md`, the install-level
dependencies in `DEPENDENCIES.md`, the day-to-day source workflow in
`MAINTAINING.md`.

## 1. How the repository is laid out

| Path | What lives there |
|---|---|
| `quickshell/` | The shell, written in QML for Quickshell (`qs`): bar, launcher, lock screen, flyout, widgets, Settings, and every in-shell app. About 500 files: `*.qml`, JS helpers (`Calc*.js`, `MenuModel.js`), `*-io.py` helper processes, `shaders/` (GLSL fragment sources plus compiled `.qsb`), `i18n/`, `appkit/` (shared app kit pieces), `qmldir` (the type manifest). |
| `quickshell/Theme.qml` | Singleton holding every colour, size, duration and radius. Everything reads it. |
| `quickshell/Prefs.qml`, `SettingsStore.qml`, `SettingsSchema.js` | Reading and writing `~/.config/nyxus/settings.json`. |
| `bin/` | The `nyxus-*` command-line tools and launchers (about 230). Many are thin wrappers that call `qs ipc call ...`. |
| `opt/nyxus/` | Python programs and helpers installed to `/opt/nyxus` (account, agenda, installer pieces, others). |
| `hypr/` | Hyprland configuration (`hyprland.conf`, `conf.d/`, `hypridle.conf`, lock config, scripts). |
| `libexec/`, `polkit/`, `systemd/`, `skel/`, `security/` | Privileged helpers, polkit rules and actions, system and user units, default per-user config, security assets. |
| `fonts/`, `icons/`, `sounds/`, `docs/assets/`, `quickshell/*.png` | Shipped assets (see `docs/LICENSES-AUDIT.md`). |
| `engine/` | The native (C++/CMake) engine pieces. |
| `iso-builder/` | The ISO profile and baker (`build-iso.sh`, `packages.x86_64`, `required-commands.txt`). |
| `packaging/` | PKGBUILDs for the `[nyxus]` pacman repository. |
| `installer/`, `boot/` | Calamares installer content, boot themes. |
| `tools/` | Maintainer tools: `nyxus-harvest`, `apply-shell.sh`, `nyxus-release`, `nyxus-bake`, preflight. |
| `scripts/` | Checks and generators (`check-all.sh`, `check-deps.py`, `check_qml.py`, `build-shaders.sh`, `gen-ipc-doc.py`). |
| `tests/` | `qs-loadtest.sh` (headless load test), Python tests. |
| `machines/` | Per-machine files that must never ship in the ISO. |
| `REDESIGN/` | Design grammar, checklists and briefs from the redesign. |

## 2. How the shell runs

- Quickshell loads `quickshell/shell.qml` from `~/.config/quickshell/`
  (`/usr/share/nyxus/shell/` when installed from packages). The process is
  `qs`; one process hosts the bar, lock, launcher, widgets, Settings, and the
  in-shell apps (`Calculator {}`, `Files {}`, `Notes {}`, ... are all
  declared in `shell.qml`).
- Quickshell **watches the config directory and hot-reloads** on file
  changes. That is convenient and dangerous: never edit files in the live
  tree by hand. Work in a copy (a checkout) and apply deliberately.
- A new QML *type* (a new inline component or a new `Foo.qml` that is first
  referenced) is not picked up by the incremental reload and shows up as
  "X is not a type". Do a full shell restart (`nyxus-shell-restart`) for those.
- The shell talks to helpers two ways: `Process {}` objects that run a
  command or a `*-io.py` helper and read its output, and `IpcHandler {}`
  blocks that let scripts call into the shell (`qs ipc call <target> <fn>`,
  see `IPC.md`).
- Settings live in `~/.config/nyxus/settings.json` (user) and are read by
  `Prefs`. Writers go through `SettingsStore` so no key is ever lost.
- Standalone apps (the clipboard, for one) can also run as their own
  process: `qs -n -d -p path/to/Clipboard.qml` (the `nyxus-clipboard`
  launcher resolves the file for you).

### Running a change without disturbing the desktop

```sh
# 1. a scratch copy of the tree you are changing
git worktree add ../nyxus-wt some-branch        # or just a checkout

# 2. cold-load it headless (no window on any screen)
tests/qs-loadtest.sh                             # see its header for options

# 3. or run one file in its own qs, if you are on a dev machine
qs -n -p quickshell/Clipboard.qml
```

Rules of the road: test in isolation first; never inject keystrokes into the
real session; never start Hyprland for a test; the lock and login screens
are only ever restarted by the maintainer, while unlocked.

## 3. The fence (hands-on testing)

Reading QML is not proof that a drag, click or hover works. The maintainers
run the staged tree inside the **fence**: a bubblewrap sandbox on the
build machine that has its own network, IPC, PID and D-Bus namespaces, no
access to the live Wayland or PipeWire sockets, the real config mounted
read-only, and a headless `cage` compositor (the wlroots headless backend, so
no window on a real screen and no Hyprland). It is capped on memory,
`nice`d, and gated on temperature and load.

- A run takes a name, a mode (`real` or `planned`, i.e. with or without a
  planned settings file) and an **action file**: a list of steps (wait,
  screenshot, `qs ipc call ...` against the fenced shell only, and pointer
  verbs).
- The fence includes a virtual pointer (`vptr`) driven by `ptr abs X Y`,
  `ptr rel DX DY`, `ptr down`, `ptr up`, plus a virtual keyboard, so a real
  drag-and-drop or right-click can be performed and its result recorded.
- Every interaction claim (drag, click target, hover, right-click, keys)
  is proven by doing it in the fence, then looking at the capture or the
  recorded state. "The handler is in the code" is not proof.
- The harness lives in the maintainer's agent scratch area, not in this tree.
  It stages from the worktree, so you test exactly what you will commit.
- Only the **one look** (ice with copper accents) is rendered; do not render
  the retired Magma look.

`scripts/check-all.sh --fence` can run a fence cold-load as step 5 when
`P3A_FENCE_RUN` is set to the fence command.

## 4. The checks

### `scripts/check-all.sh [--fence] [ROOT]`

Local CI. Run it on a checkout of the tip **before** it is installed.
Exit 0 is clean, 1 is failures.

1. `python3 -m py_compile` on every `*.py` (bytecode goes to a temp dir,
   never into the tree).
2. `bash -n` on every shell script (`*.sh` plus files with a `sh`/`bash`
   shebang).
3. The `scripts/check-*.py` linters. Today these are gated (a failure fails
   the run): `check-deps`, `check-display-features`, `check-gtk-css`,
   `check-live-ssh`, `check-readout-labels`, `check-resolver`. The rest
   (assets, exec-bits, image-dns, part6-features, settings-index,
   sudoers-order, sysmon-app, theme-switch, agenda-sync) are listed but not
   gated because they fail on the baseline.
4. `scripts/check_qml.py`: **qmldir completeness** (a type used in a `.qml`
   file must be in `qmldir` or sit in the same directory, otherwise it
   loads as "X is not a type" at runtime) and the **IPC-hidden-function**
   scan (see `APP-GUIDE.md`).
5. With `--fence`: a cold load in the sealed fence.

It works on both the live shell tree and this build source.

### `scripts/check-deps.py [--local|--list]`

Enforces `iso-builder/required-commands.txt` in both directions: every
declared package is in `packages.x86_64`, and every third-party command the QML
spawns is declared. `--local` additionally checks that the commands resolve
on this machine. `build-iso.sh` runs it, so a new `Process` that uses an
undeclared tool stops the build. See `DEPENDENCIES.md`.

### Other gates

- `scripts/build-shaders.sh` recompiles `quickshell/shaders/*.frag` into the
  `.qsb` files the shell loads and verifies source and binary agree. Run it
  (and commit the `.qsb`) whenever you edit a `.frag`. `docs/check-assets.sh`
  and `scripts/check-assets.py` check the asset manifest.
- `tests/qs-loadtest.sh` loads the shell and then every Settings page and
  system app in a headless cage and fails on any load error ("X is not a
  type", `ReferenceError`, a page that never becomes ready, a `qs` that
  dies). `tests/qs-loadtest.apps` and `qs-loadtest-pages.qml` drive it.
- `tools/preflight-shell.sh` is run by `apply-shell.sh` before it touches a
  user's config.

## 5. Moving changes around

```
live system --tools/nyxus-harvest--> repo --tools/apply-shell.sh--> live system
                                      |
                                      +--iso-builder/build-iso.sh--> ISO
```

- `tools/nyxus-harvest` (dry run by default; `--apply` writes) pulls edits
  made on a live machine back into the repo using the allowlist
  `tools/harvest.list`. It never deletes from the repo and lists conflicts
  instead of overwriting.
- `tools/apply-shell.sh` copies the repo's Quickshell and Hyprland
  configuration onto the current user, after taking a timestamped backup in
  `~/.local/share/nyxus/shell-bak-<stamp>/` (with a `RESTORE.txt`). It does not
  touch greetd, initramfs or `/etc`.
- The repository is **local only**: no remotes, no pushing. Other machines
  pull over SSH. Commit small and often; the commit history and Btrfs
  snapshots are the undo.
- Never delete user data, records, logs or backups as a "cleanup". Ask.
