# Proposal: ship the Nyxus desktop as a package, with per-machine overrides

Status: **proposal only, nothing implemented** (to-do item 14, 2026-11-20).
Nothing here changes either machine until the owner approves it. It must then be
tested on the MSI first (`qs -p` scratch, nested Hyprland), and the
Alienware is migrated last.

## 1. Where things stand

* `nyxus-shell` (on the `[nyxus]` channel, 140.20261120 on the MSI) already
  installs the shell to `/usr/share/nyxus/quickshell`, with
  `/etc/xdg/quickshell` pointing at it. Quickshell looks in
  `$XDG_CONFIG_HOME` before `/etc/xdg`. Any account that has
  `~/.config/quickshell/shell.qml` therefore runs its **own copy**, and
  updates never reach it. `nyxus-shell-mode` switches between "own" and
  "system".
* Both of the owner's machines are in "own" mode. `tools/apply-shell.sh`
  copies the repo onto them, and every desktop fix has to be harvested and
  then re-applied by hand on each machine.
* The machines differ in ways that today live **inside the code**:
  * `readonly property bool livingWallpaper` in `shell.qml`: true on the
    Alienware, false on the MSI.
  * `pinnedExecs` (the launcher tiles) is a hard-coded array in
    `Launcher.qml`.
  * Widget positions are partly constants in QML.
  * The Alienware's `~/.config/quickshell` holds personal-only files that
    the repo does not have: `Cards.qml`, `CardDetailModal.qml`, `cards/`,
    `AdviceBadge.qml`, `DynamicArtBackground.qml` and others. `diff -rq`
    against the repo shows 66 entries.
* Hyprland reads `~/.config/hypr/hyprland.conf`, which is a full copy, with
  the machine-specific `nyxus-monitors.conf` sourced into it. On the MSI the
  0.57 session reads `~/.config/hypr/lua/init.lua`. GTK reads
  `~/.config/gtk-{3,4}.0/gtk.css`, which is also a full copy.
* `shell.qml` sets `settings.watchFiles: false` (commit 0278b18). When qs
  hot-reloads while the screen is locked, the WlSessionLock is torn down
  (Alienware, 03:41).

A copy that never changes is safe but receives no updates. A plain switch to
"system" mode would lose every machine tweak, and it brings a hidden hazard:
**pacman replaces files under a running qs**. QML loads many components
lazily (Loaders, the lock screen when you lock), so a running shell can
mix old and new files. This proposal fixes that hazard too.

## 2. Design summary

```
/usr/share/nyxus/desktop/            package nyxus-desktop (pacman-owned, read-only)
  quickshell/                        the shell (today's nyxus-shell content)
  hypr/  nyxus-base.conf, conf.d/, lua/   compositor config, both sessions
  gtk-3.0/nyxus.css  gtk-4.0/nyxus.css
  defaults/machine.json              default values for every machine knob
  VERSION
/var/lib/nyxus/desktop/gen/<ver>/    immutable copy of each installed release
                                     (pacman hook, btrfs reflink, cheap)
~/.config/nyxus/desktop/             THE USER LAYER (never touched by pacman)
  machine.json                       data overrides: livingWallpaper, tiles, positions …
  override/quickshell/<file>         whole-file replacements or additions
  override/hypr/user.conf            sourced last by the base config
  override/gtk-4.0/user.css …        imported after nyxus.css
  override.lock                      sha256 of the base file each override replaced
~/.local/state/nyxus/desktop/
  gen-<ver>-<hash>/                  composed tree = generation + overrides (symlink farm)
  current -> gen-…                   what this session runs
  next    -> gen-…                   staged; promoted at the next session start
~/.config/quickshell -> ~/.local/state/nyxus/desktop/current/quickshell
```

### 2.1 Two kinds of override

1. **Data overrides (preferred).** The per-machine constants become keys
   that are read at run time. Their defaults are in
   `defaults/machine.json`, and the user's `machine.json` overrides them,
   one key at a time:
   ```json
   { "livingWallpaper": false,
     "launcher": { "pinnedExecs": ["@files","chromium","@settings","ghostty"] },
     "widgets":  { "clock": { "x": 40, "y": 60 } } }
   ```
   This needs one small change in the shell. A `MachineProfile.qml`
   singleton reads the two JSON files once at start, with no file watching.
   `livingWallpaper`, `pinnedExecs` and the hard-coded positions read from
   it. Positions the user drags can keep going to `settings.json` as they
   do today. Data overrides do not drift: when the base file changes, the
   machine keeps only its values.
2. **File overrides (escape hatch).** These are for code that exists only
   on one machine (the Alienware's card binder) or for a local patch.
   `override/quickshell/Cards.qml` is **added** to the composed tree.
   `override/quickshell/Bar.qml` **replaces** the base `Bar.qml`. Each
   replacement records the sha256 of the base file it shadowed in
   `override.lock`. When an update changes that base file, the composer
   flags the override as **stale**: it keeps the user's file, but Settings
   ▸ Updates and `nyxus-desktop status` say "Bar.qml is overridden and the
   base changed in 141. Review it." Overrides are therefore visible and
   never silent.

### 2.2 The composer: `nyxus-desktop` (in nyxus-tools)

* `nyxus-desktop compose`: builds `gen-<ver>-<hash>` from the newest
  generation plus the user layer, as symlinks into the immutable
  generation copy and the override files. It then lints the result:
  * `shell.qml` exists and contains `settings.watchFiles: false`;
  * `qs` parses it (`qs -p <tree> --check`, or a headless start with a
    timeout);
  * no override shadows a file whose name is reserved (the lock-screen
    files are refused unless the call passes `--allow-lock`).

  On success it points `next` at the new tree. It **never touches
  `current`**.
* `nyxus-desktop promote`: runs from `nyxus-session-start` /
  `nyxus-session-start-lua` **before** Hyprland and qs start, so nothing is
  running yet. It moves `current` to `next` atomically (rename of a
  symlink) and keeps the old target as `previous`.
* `nyxus-desktop status | diff | rollback [gen] | use-own`. `rollback`
  points `next` at `previous`, or at any kept generation, for the next
  login. `use-own` is the old full-copy mode (see §5).
* A pacman hook (`PostTransaction`, `Target = nyxus-desktop`) does three
  things: it copies the new release into `/var/lib/nyxus/desktop/gen/<ver>`
  with `cp --reflink=auto`; it composes `next` for every user that has
  `~/.config/nyxus/desktop` (run with `runuser`, compose only); and it
  drops a "desktop update ready, applies at next login" flag for Settings
  and the phone ping. **It never restarts qs and never reloads Hyprland.**

### 2.3 How qs loads it

There are no Quickshell changes and no new flags. `~/.config/quickshell` is a
symlink to `…/current/quickshell`, so these all resolve exactly as they do
today:
* `nyxus-shell-supervisor qs` (hyprland.conf `exec-once`);
* every `qs ipc call nyxus …` bind;
* the greeter's own `qs -p`, which stays separate.

The symlink target changes only at session start, so a mid-session crash
restart by the supervisor gets the same generation back.

*Must be verified first:* whether Quickshell computes the instance/IPC id
from the canonical (resolved) path. If it does, a stable `current` link
that is promoted only while nothing is running keeps IPC consistent. The
check: `qs -p` scratch on the MSI, run `qs ipc call` through the link,
re-point the link, and check again.

### 2.4 Hyprland and GTK

* The user's `~/.config/hypr/hyprland.conf` becomes three lines:
  ```
  source = ~/.local/state/nyxus/desktop/current/hypr/nyxus-base.conf
  source = ~/.config/hypr/nyxus-monitors.conf
  source = ~/.config/nyxus/desktop/override/hypr/user.conf
  ```
  For the 0.57 Lua session, `init.lua` does the same:
  `package.path` gets `current/hypr/lua/?.lua` added, then
  `require("nyxus.base")`, then a `pcall(dofile, …/override/hypr/user.lua)`.
  Hyprland watches sourced files. They sit inside an immutable generation
  that only changes at login, so an update can never trigger a
  config-reload mid-session. The base still sets
  `misc:disable_autoreload = true` as a second safety.
* GTK: the user's `gtk.css` keeps its user rules, but its first line
  becomes `@import url("file://$HOME/.local/state/nyxus/desktop/current/gtk-4.0/nyxus.css");`
  (gtk-3.0 gets the same). The generated `nyxus-palette.css` (the accent)
  stays a user file, as it is now.
* Both looks (magma/glacier) live in the base. The look choice is user
  data and stays in `settings.json`.

## 3. The "never hot-reload while locked" rule

The rule is held in four places:
1. **Base:** `settings.watchFiles: false` stays in `shell.qml`. The
   composer **refuses** a tree whose `shell.qml`, base or override, lacks
   it.
2. **Immutability:** the running session reads only `current`, which points
   at an immutable generation plus override files. pacman writes only
   `/usr/share/nyxus/desktop` and new `gen/<ver>` directories, never the
   tree in use. Neither a file-watch reload nor a lazily loaded component
   can see a half-updated tree.
3. **Promotion only at session start.** `promote` runs in the session
   launcher before qs exists. No tool restarts qs to "apply" an update.
4. **An optional "apply now" button** in Settings, for an unlocked session
   only. It checks `loginctl show-session $XDG_SESSION_ID -p LockedHint`
   and the lock state of qs itself, and does nothing while the screen is
   locked. Agents never use it: they must not restart qs (the standing
   rule).

## 4. Migration of the two machines

Order: the **MSI first**, the Alienware only after the MSI has run on it
for some days **and** with the owner's OK (the Alienware is hands-off today).

**Step 0. Inventory (read-only, both machines).** Diff each machine's
`~/.config/quickshell`, `~/.config/hypr` and `gtk-*` against the package
version it is closest to. Sort every difference into one of four bins:
* (a) already upstream: drop it;
* (b) a machine constant: move it to `machine.json`;
* (c) personal code: move it to `override/` as an addition;
* (d) an unharvested local fix: harvest it into the repo **first**, so
  it becomes base.

The Alienware's 66 entries are mostly (c) and (d) (the card binder, the
`.pre-restart` / `.new-*` scratch copies, unharvested fixes). Step 0
produces `machines/<m>/desktop-overrides/`, kept in Nyxus-Suxyn so the
user layer is backed up and reviewable.

**Step 1. Prepare the base.** Add `MachineProfile.qml` and convert
`livingWallpaper`, `pinnedExecs` and the fixed positions. Defaults must
give the same behaviour on an ISO install; the gates prove that no
personal value is in `defaults/machine.json`. Ship `nyxus-desktop`
(composer, hook) and the `nyxus-desktop` package. `nyxus-desktop`
replaces `nyxus-shell` with `provides`/`replaces`, keeping
`/etc/xdg/quickshell` pointing at `/usr/share/nyxus/desktop/quickshell`
for accounts without a user layer.

**Step 2. MSI dry run.** `nyxus-desktop compose --dry-run` builds the tree
into a scratch path. Then:
* `qs -p <scratch>/quickshell` in a nested Hyprland checks bar, launcher,
  settings, lock screen and the living wallpaper (it must stay **off**
  there);
* a `diff` of the composed tree against today's `~/.config/quickshell`
  must show only the expected base changes.

**Step 3. MSI switch, at a logout.**
1. `snapper -c home create -d pre-packaged-desktop`;
2. `mv ~/.config/quickshell ~/.config/quickshell.own-<stamp>` (kept; the
   same convention as `nyxus-shell-mode use-system`). Do the same for
   `hyprland.conf`, `init.lua` and the `gtk.css` files (`.own-<stamp>`
   backups);
3. write the thin files and `ln -s` the `current` link;
4. log in;
5. run the checklist: lock and unlock twice, use the IPC binds, check that
   the 0.56.2 fallback session also starts.

**Step 4. Alienware**, the same steps after the OK. Its `machine.json`
must keep `livingWallpaper: true`: the living wallpaper must stay ON.

## 5. Rollback (from the lightest step to the heaviest)

| Problem | Way back | Effect |
|---|---|---|
| one override misbehaves | move it out of `override/` (or `nyxus-desktop disable-override X`), then compose | next login |
| a desktop update misbehaves | `nyxus-desktop rollback` (`next` → `previous`; the generations are kept) | next login |
| the composed tree will not start | the supervisor's fallback: when qs exits within N s three times, run `previous` once and ping the phone | immediate |
| the package or hook itself is broken | `nyxus-update --rollback` / the snap-pac pair / `pacman -U` an older `nyxus-desktop` (the repo keeps old packages) | next login |
| the whole idea | `nyxus-desktop use-own`: remove the link, move `~/.config/quickshell.own-<stamp>` back (one step, as today) | next login |

Generation retention: keep every generation, with no automatic pruning,
because of the no-delete rule. A prune command can list old ones for
the owner to approve.

## 6. Risks

1. **Lazy loading during an update** (exists today in "system" mode). This
   is fixed by immutable generations plus promotion at login (§3).
2. **IPC/instance id versus the symlink path.** This must be verified
   before any switch (§2.3). If Quickshell uses the unresolved path, it
   cannot change anyway, because `~/.config/quickshell` stays the same
   path.
3. **Override drift.** A replaced file freezes that file, and later base
   fixes in it never arrive. Mitigations: the stale-override warnings, a
   preference for data overrides, and a periodic `nyxus-desktop diff`.
4. **Shadowing by additions.** An added `Foo.qml` silently shadows a later
   upstream `Foo.qml` (implicit directory imports). The composer reports a
   name collision as a conflict and does not just pick one.
5. **Helpers that resolve their own path.** Python helpers (`*-io.py`)
   that call `os.path.realpath(__file__)` would resolve into the
   generation copy and miss overrides. Audit them and resolve siblings
   through the farm path, not the real path.
6. **Lock screen as an override target.** A broken override of the lock
   files is a lockout risk. The composer refuses it without
   `--allow-lock`, and the lint starts the lock scene headless.
7. **Disk.** About 17 MB for quickshell and about 117 MB for `hypr/walls`
   per generation. The walls should move to a separate `nyxus-walls`
   package that is not copied per generation. With btrfs reflinks a
   generation costs almost nothing until files change.
8. **Personal data in the base.** `defaults/machine.json` and the base go
   to the ISO. The existing personal-data gates must cover them, and
   machine values live only in `machines/<m>/desktop-overrides/`.
9. **Two Hyprland sessions.** The base must carry both `nyxus-base.conf`
   (0.56.2) and `lua/` (0.57). Promotion happens in both session
   launchers. If only one launcher promotes, the other session runs a
   stale `current`.
10. **The agent workflow changes.** Agents stop editing live
    `~/.config/quickshell`. They change the repo, which then ships through
    the channel, or they write an override and compose. The
    test-before-live rule still applies to composes on the Alienware.

## 7. Open questions for the owner

* Package name: a new `nyxus-desktop` (replacing `nyxus-shell`), or grow
  `nyxus-shell` to carry hypr and gtk as well?
* Generation retention: keep all (the default here), or approve a keep-N
  rule?
* Should the supervisor's automatic fallback to `previous` (§5) exist, or
  only ping?
* Should `machines/<m>/desktop-overrides/` be the canonical user layer,
  with the machine's `~/.config/nyxus/desktop` installed from it, or only
  a harvested backup?
