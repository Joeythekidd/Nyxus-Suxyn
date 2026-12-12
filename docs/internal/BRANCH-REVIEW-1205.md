# Branch review, 2026-12-05 (read-only)

Items review-buildsource-branches and q-leftover-branches. Nothing was deleted, renamed or moved. 'archive' means: recommended to retire once the head agrees; the commits stay reachable until then. Recommendations are rule-based from the table columns; branches marked 'owner call' need a human decision about whether the work is wanted.

## Build source

Repo `~/Nyxus-Suxyn`. Base for the checks: `nyxus/main-1204` (also checked against `redesign/phase0`, `main`).

Columns: **merged** = tip is an ancestor of a base; **unique** = commits not in the base by patch (`git cherry`, so cherry-picked/landed-by-copy work counts as not unique); **age** = last commit; **wt** = branch is checked out in a worktree.

| branch | merged? | unique commits | age | wt | tip | recommendation |
|---|---|---:|---|---|---|---|
| `aw/apps-c-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 0b44d87 [Q-039c] tape test: neutral paths | archive (fully merged; keep tip as tag before any removal) |
| `aw/media-1204-engine` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 148d9fb [Q-018] comment wording | archive (fully merged; keep tip as tag before any removal) |
| `aw/privacy-src-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | b79f29e [Q-014c] D9: back up an existing nyxus-phone before install; - | archive (fully merged; keep tip as tag before any removal) |
| `feat/hypr-lua` | no | 298 | 11-20 | yes | cfe0b64 hyprland-lua: guarded require of the user's shortcuts (nyxus-u | keep (active or checked out) |
| `feat/media-app` | no | 271 | 11-14 | yes | 9ec2ae3 media WIP: C++ playback core, MPRIS server + io.nyxus.Media1 r | keep (active or checked out) |
| `feat/updates` | no | 317 | 11-20 | yes | 021d366 profile: sync nyxus-shell-supervisor with bin/ (the system-she | keep (active or checked out) |
| `fix/desktop-icon-theme-guard-1204` | no | 1 | 12-04 |  | 875cb74 desktop: icon-theme guard — never let GTK's icon theme lack im | keep (active or checked out) |
| `fix/q001-portal-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 2a07484 [Q-001] earliest-supervisor shell pick, drop unsupervised fall | archive (fully merged; keep tip as tag before any removal) |
| `fix/q006-sec-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 713700a [Q-006] account-helper: neutral path in the set-shell comment  | archive (fully merged; keep tip as tag before any removal) |
| `fix/q007-doors-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 03e2571 [Q-007] XF86Battery -> Settings Power, Super+Shift+H -> Settin | archive (fully merged; keep tip as tag before any removal) |
| `fix/q008-battery-1204` | no | 2 | 12-04 | yes | c2c5f28 [Q-008] install-q008: decide HybridSleep only when nyxus-hiber | keep (active or checked out) |
| `fix/q009-fallback-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 3f74c1f [Q-009] r2: log 'healthy again; card re-armed' when the card w | archive (fully merged; keep tip as tag before any removal) |
| `fix/q010-monitors-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 7274b24 [Q-010] r2 D1/D4: planner settles several screens in one call  | archive (fully merged; keep tip as tag before any removal) |
| `fix/q010c-monitors-1204` | no | 2 | 12-05 | yes | f572396 [Q-010c] gap fix also when the first screen has a saved line ( | keep (active or checked out) |
| `fix/q011-defaults-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 33297c1 [Q-011] leave Super+Shift+H alone (Q-007 owns it) | archive (fully merged; keep tip as tag before any removal) |
| `fix/q013-1204` | no | 2 | 12-05 | yes | 2455e6e [Q-013] live-user opt-out resolves the live home with ~nyx | keep (active or checked out) |
| `fix/q021-store-1204` | no | 6 | 12-04 | yes | b0ca7e9 [Q-021] mirror: no-Undo reason row (StoreUpdates.qml) into qui | keep (active or checked out) |
| `fix/q022-termbrowser-1204` | no | 6 | 12-04 | yes | 1d5e809 [Q-022] fix 1: install exits 0 after printing guarded root ste | keep (active or checked out) |
| `fix/q022c-1204` | no | 7 | 12-04 | yes | 34fde6d [Q-022c] launcher password-store guard is an allow-list: -swit | keep (active or checked out) |
| `fix/q023-hwcaps-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 8553271 [Q-023] root steps: install-q023-hwcaps-fn-lock.sh (both halve | archive (fully merged; keep tip as tag before any removal) |
| `fix/q031-power-1204` | no | 0 | 12-04 | yes | 84532a9 [Q-031] owner package: no personal names (published tree) | archive (every commit already landed by patch) |
| `fix/q031-power-1204b` | yes (nyxus/main-1204) | 0 | 12-04 | yes | baec51b [Q-031] r1 owner README: step 1 also patches the launcher (liv | archive (fully merged; keep tip as tag before any removal) |
| `fix/q031c-1204` | no | 4 | 12-05 | yes | a4924e2 [Q-031c] merge nyxus/main-1204 df5ebdd (Q-031b mirror) | keep (active or checked out) |
| `fix/q032-c-1204` | no | 20 | 12-05 | yes | 1d7b5db [Q-032c] Gate 1: declare upower (hard) and getent/id/busctl (b | keep (active or checked out) |
| `fix/q032-sec-1204` | no | 16 | 12-04 | yes | 7b6aed2 [Q-032] r1: mirror review-sheet whole-script coverage | keep (active or checked out) |
| `fix/q033-windows-1204` | no | 5 | 12-04 | yes | 89cf564 [Q-033] r1: apply script: unique backup dirs, undo marker insi | keep (active or checked out) |
| `fix/q033-windows-1204-r0` | no | 3 | 12-04 |  | 7a577bb [Q-033] anr IPC function is 'ask' (the CLI reads 'show' as its | keep (active or checked out) |
| `fix/q034-1204` | no | 3 | 12-04 | yes | db5fe60 [Q-034] r1 build source: undo refuses while a zone/profile sti | keep (active or checked out) |
| `fix/q034-1204-r0` | no | 2 | 12-04 |  | 88def15 [Q-034] portal owner marker: refuse pid <=1 / absurd (never si | keep (active or checked out) |
| `fix/q034-1204-r1pre` | no | 3 | 12-04 |  | f1361db [Q-034] r1 build source: undo refuses while a zone/profile sti | keep (active or checked out) |
| `fix/q034-c-1204` | no | 6 | 12-05 | yes | 8148186 [Q-034c] merge current nyxus/main-1204 (da732c3) | keep (active or checked out) |
| `fix/q035-recovery-1204` | no | 7 | 12-04 | yes | 2f19d15 [Q-035] r1: crash-view test skips (says why) when the tree's s | keep (active or checked out) |
| `fix/q036-updates-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | 58dd45d [Q-036] autoupdate comment: no personal name | archive (fully merged; keep tip as tag before any removal) |
| `fix/q037-1204` | no | 1 | 12-04 | yes | 0853766 [Q-037] hypr: Super+R and Super+Shift+D open the Nyxus Run dia | keep (active or checked out) |
| `fix/q038-1204` | no | 2 | 12-04 | yes | 8a9957a [Q-038] mirror: Sound/Allow labels, preview caption | keep (active or checked out) |
| `fix/recovery-c-1204` | no | 7 | 12-04 | yes | 0d3d57b [Q-035c] merge nyxus/main-1204 a8add68 (Q-031 power source) | keep (active or checked out) |
| `fix/release-firewall-0921` | no | 264 | 09-21 | yes | c4ba5c8 trust-watch: capture firewalld stopped diagnostics | keep (active or checked out) |
| `fix/release-greeter-0921` | no | 263 | 09-21 | yes | 281a4f8 greeter: keep installed resources readable | keep (active or checked out) |
| `fix/release-installer-0921` | no | 263 | 09-21 | yes | 2a846c6 installer: keep Calamares awake and remove live units | keep (active or checked out) |
| `fix/release-media-0921` | no | 263 | 09-21 |  | 98688ee settings: index the new pinned-app controls | finish or archive: owner call, 263 unique commits, idle 75d |
| `fix/release-monitor-0921` | no | 263 | 09-21 |  | 98688ee settings: index the new pinned-app controls | finish or archive: owner call, 263 unique commits, idle 75d |
| `fix/selfcheck-home-unbound` | no | 1 | 11-27 | yes | 80f2862 nyxus-selfcheck: do not abort when HOME is unset (root autoupd | keep (active or checked out) |
| `fix/store-c-1204` | no | 9 | 12-04 | yes | 67d677a [Q-021c] merge current trunk nyxus/main-1204 ac2ceb2 | keep (active or checked out) |
| `fix/windows-c-1204` | no | 6 | 12-05 | yes | 4543e08 Merge branch 'nyxus/main-1204' into fix/windows-c-1204 | keep (active or checked out) |
| `head/ledger-1204` | no | 5 | 12-05 | yes | fbba1de head: translator backup moved by the owner 03:23, Language fixed | keep (active or checked out) |
| `history-full-backup` | no | 364 | 11-23 |  | 2dc34f8 overlay-bug: release grab on window open/close + Super+Shift+E | keep (reference / scratch; review later) |
| `keep/bs-shell-extras-1204` | no | 8 | 12-04 |  | 01e3ba5 [Q-041a] mirror-live-shell.exclude: describe the Cards app wit | keep (active or checked out) |
| `media/phase-b` | yes (nyxus/main-1204) | 0 | 12-02 | yes | c5d6bd1 media devhooks: bench types into the real search box (debounce | archive (fully merged; keep tip as tag before any removal) |
| `media/phase-c` | yes (nyxus/main-1204) | 0 | 12-02 | yes | 466a1c0 media engine v2: volume leveling defaults to Off (his approved | archive (fully merged; keep tip as tag before any removal) |
| `public/20261202` | no | 5 | 12-02 | yes | 160f8d3 Nyxus-Suxyn: window management (Alt+Tab switcher, snap layouts | keep (active or checked out) |
| `public/sync-1204` | no | 20 | 12-05 | yes | f62cd99 [Q-042m] Shell catch-up: pixel-perfect pass, Clipboard, privac | keep (active or checked out) |
| `sec/p0-1204` | yes (nyxus/main-1204) | 0 | 12-04 | yes | cc7f294 S-10 (12-04): first-run wizard Wi-Fi password via nmcli --ask  | archive (fully merged; keep tip as tag before any removal) |
| `ship/installer-1202` | no | 5 | 12-04 | yes | ea27491 [Q-012] gate check-calamares-vars in check-all; live-user Welc | keep (active or checked out) |
| `ship/sync-20261202` | yes (nyxus/main-1204) | 0 | 12-02 | yes | 5d60380 build source: keep HIDDEN-IDLE gate in BarSpectrum (restored a | archive (fully merged; keep tip as tag before any removal) |
| `small-a/branch-review-1205` | yes (nyxus/main-1204) | 0 | 12-05 | yes | da732c3 Mirror live shell: generic device name in the BT label test | archive (fully merged; keep tip as tag before any removal) |
| `small-a/ls-q-comments-dups-1205` | no | 1 | 12-05 | yes | 90318e9 [ls-q-comments-dups] strip WIP-/TRK- ticket tags from 1204 com | keep (active or checked out) |
| `small-a/q-licences-1205` | no | 2 | 12-05 | yes | 6b3cdf5 [q-licences] drop the owner name from the audit text | keep (active or checked out) |
| `small-a/q-paths-1205` | no | 1 | 12-05 | yes | a169849 [q-paths] Shell/bin: resolve the shell tree via Quickshell.she | keep (active or checked out) |
| `small-a/q-repo-1205` | no | 1 | 12-05 | yes | ce7f432 [q-repo] PKGBUILD url: the one repo identity Joeythekidd/Nyxus | keep (active or checked out) |
| `small-b/aud-A10-1205` | no | 1 | 12-05 | yes | fe357c6 [aud-A10] Super+I opens Settings; eyedropper moves to Super+Sh | keep (active or checked out) |
| `small-d/doc-dev-1205` | no | 1 | 12-05 | yes | 225c5cf [doc-dev] docs/DEVELOPER.md: front door to building an app, IP | keep (active or checked out) |
| `small-d/doc-hig-1205` | no | 1 | 12-05 | yes | 890ce87 [doc-hig] docs/DESIGN-GUIDE.md: the one look (ice + copper), t | keep (active or checked out) |
| `small-d/doc-release-1205` | no | 1 | 12-05 | yes | 9e164a8 [doc-release] CHANGELOG.md and docs/RELEASING.md (version sche | keep (active or checked out) |
| `small-d/hw-matrix-1205` | no | 1 | 12-05 | yes | 8c62612 [hw-matrix] docs/TEST-MATRIX.md: machines by area, from record | keep (active or checked out) |
| `sync/s0416-1204` | no | 10 | 12-04 | yes | 4767139 [Q-041a] quickshell = scrubbed live d6e9742 (decision #49, LIV | keep (active or checked out) |
| `wip/pre-redesign` | yes (nyxus/main-1204) | 0 | 11-28 |  | 49439cc wip: build-source working tree as found before the Suxyn redes | archive (fully merged; keep tip as tag before any removal) |
| `worktree-meteor-shaders` | no | 173 | 09-17 | yes | 89ff53a bin: stop nyxus-record claiming a save that did not happen | keep (active or checked out) |
| `wt/assets` | no | 185 | 09-17 |  | c56cd87 assets: stop silent art and greeter drift | finish or archive: owner call, 185 unique commits, idle 78d |
| `wt/bootart` | no | 186 | 09-17 |  | 25cb07c bin: add the boot art composer that was only ever referenced | finish or archive: owner call, 186 unique commits, idle 78d |
| `wt/hardware` | no | 205 | 09-17 |  | bdb8e96 Make the theme gate cover Hardware's token rule | finish or archive: owner call, 205 unique commits, idle 78d |
| `wt/pin` | no | 185 | 09-17 | yes | f802da4 greeter: accept a PIN as an alternative to the password | keep (active or checked out) |
| `wt/shell` | no | 185 | 09-17 |  | 39f40c3 qml: stop reload leaks and stale beat resolution | finish or archive: owner call, 185 unique commits, idle 78d |
| `wt/suite` | no | 185 | 09-17 |  | dc5b251 iso-builder: stage suite and route installer wrapper | finish or archive: owner call, 185 unique commits, idle 78d |
| `wt/swirl` | no | 204 | 09-17 |  | 87b141a Show every toast the wall-clock time it arrived | finish or archive: owner call, 204 unique commits, idle 78d |
| `wt/sysmon` | no | 203 | 09-17 |  | 7d47caa Finish the System Monitor app | finish or archive: owner call, 203 unique commits, idle 78d |

Totals: 75 branches; 18 fully merged; 1 more with no unique patch; 56 carry unique work.

## Shell repo

Repo `~/.config/quickshell`. Base for the checks: `redesign/rollout`.

Columns: **merged** = tip is an ancestor of a base; **unique** = commits not in the base by patch (`git cherry`, so cherry-picked/landed-by-copy work counts as not unique); **age** = last commit; **wt** = branch is checked out in a worktree.

| branch | merged? | unique commits | age | wt | tip | recommendation |
|---|---|---:|---|---|---|---|
| `aw/a11y` | yes (redesign/rollout) | 0 | 12-02 | yes | 8d61033 Merge branch 'redesign/rollout' into aw/a11y | archive (fully merged; keep tip as tag before any removal) |
| `aw/a11y-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 788b4ff [Q-015c] Start footer buttons show the lit focus ring under th | archive (fully merged; keep tip as tag before any removal) |
| `aw/apps-a-1204` | no | 31 | 12-04 | yes | daf5a32 [Q-039a] D3 round 2: the kept text is a var (a string property | keep (active or checked out) |
| `aw/apps-a-1204-r0` | no | 26 | 12-04 |  | eb178bd [Q-039a2] Editor: a backup answer for a tab closed meanwhile n | keep (active or checked out) |
| `aw/apps-b-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 9def0e0 [Q-039b] Help: spacer also before the first heading that follo | archive (fully merged; keep tip as tag before any removal) |
| `aw/apps-c-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 0a55694 [Q-039c] master-esc-tooltips: tooltips on icon-only controls ( | archive (fully merged; keep tip as tag before any removal) |
| `aw/apps-e-1204` | yes (redesign/rollout) | 0 | 12-05 | yes | 1a099b7 [Q-039e] Clipboard: static guard test | archive (fully merged; keep tip as tag before any removal) |
| `aw/apps-f-1204` | no | 33 | 12-05 | yes | ecfbfb5 [Q-039f] D4: Undo brings back only the exact message that was  | keep (active or checked out) |
| `aw/apps1` | yes (redesign/rollout) | 0 | 12-02 | yes | 7d77003 Weather: failure kinds (offline, service, slow, location) with | archive (fully merged; keep tip as tag before any removal) |
| `aw/apps2` | yes (redesign/rollout) | 0 | 12-02 | yes | b081429 Merge branch 'aw/desk' into aw/apps2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b1` | yes (redesign/rollout) | 0 | 12-02 | yes | 0c1b52a Merge branch 'redesign/rollout' into aw/b1 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b2` | yes (redesign/rollout) | 0 | 12-02 | yes | 1854279 Merge branch 'redesign/rollout' into aw/b2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b3` | yes (redesign/rollout) | 0 | 12-02 | yes | 50c0f32 Merge branch 'redesign/rollout' into aw/b3 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b4` | yes (redesign/rollout) | 0 | 12-02 | yes | 71c2a94 Merge commit '80cb3e2' into aw/b4 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b5` | yes (redesign/rollout) | 0 | 12-02 | yes | 03ad2e2 Merge branch 'redesign/rollout' into aw/b5 | archive (fully merged; keep tip as tag before any removal) |
| `aw/b6` | yes (redesign/rollout) | 0 | 12-02 | yes | 72c1898 Osd: call the F1 card helpers through the IpcHandler id (root. | archive (fully merged; keep tip as tag before any removal) |
| `aw/b7` | yes (redesign/rollout) | 0 | 12-02 | yes | e359230 Merge branch 'redesign/rollout' into aw/b7 | archive (fully merged; keep tip as tag before any removal) |
| `aw/barcpu` | yes (redesign/rollout) | 0 | 12-02 | yes | 59cde4d Bar visualizer strength: Settings > Appearance slider (50-200% | archive (fully merged; keep tip as tag before any removal) |
| `aw/barviz` | yes (redesign/rollout) | 0 | 12-02 | yes | 83ccb2f Merge branch 'redesign/rollout' into aw/barviz | archive (fully merged; keep tip as tag before any removal) |
| `aw/battery-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 6d7904a [Q-008] fence door: batterywatch action <word> (shows each UPo | archive (fully merged; keep tip as tag before any removal) |
| `aw/battery-c-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 1503790 [Q-008c] D2 FaceKit lvBat uses BatteryWatch thresholds; D6 dro | archive (fully merged; keep tip as tag before any removal) |
| `aw/bt-1204` | yes (redesign/rollout) | 0 | 12-04 |  | 46b5521 Flyout: 'Search paused while a device connects' instead of 'Sc | archive (fully merged; keep tip as tag before any removal) |
| `aw/bt-1204b` | no | 0 | 12-04 | yes | 0660e5d [Q-004] scrub remaining personal name from comments | archive (every commit already landed by patch) |
| `aw/btpair` | yes (redesign/rollout) | 0 | 12-02 | yes | 14c2c07 Merge branch 'redesign/rollout' into aw/btpair | archive (fully merged; keep tip as tag before any removal) |
| `aw/bugs1` | yes (redesign/rollout) | 0 | 12-02 | yes | 9861331 Merge branch 'redesign/rollout' into aw/bugs1 | archive (fully merged; keep tip as tag before any removal) |
| `aw/calc` | yes (redesign/rollout) | 0 | 12-02 | yes | 0aa800f Calculator programmer: copper weave accents (base marker, word | archive (fully merged; keep tip as tag before any removal) |
| `aw/calcstore` | yes (redesign/rollout) | 0 | 12-02 | yes | e3f1abe Merge branch 'redesign/rollout' into aw/calcstore | archive (fully merged; keep tip as tag before any removal) |
| `aw/copper` | yes (redesign/rollout) | 0 | 12-02 | yes | 6a554e5 copper weave: Lock (card rule colour only) | archive (fully merged; keep tip as tag before any removal) |
| `aw/cpu-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | eb8491e [Q-002] D1: the away gate stops the rim only when the screensa | archive (fully merged; keep tip as tag before any removal) |
| `aw/crisp` | yes (redesign/rollout) | 0 | 12-02 | yes | 8ae94f5 Merge branch 'redesign/rollout' into aw/crisp | archive (fully merged; keep tip as tag before any removal) |
| `aw/defaults-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | f4547d6 [Q-011] exit-1 browser starts nothing else; Files decides 'cho | archive (fully merged; keep tip as tag before any removal) |
| `aw/defaults-b-1204` | no | 0 | 12-04 | yes | e9dd3fc [Q-011b] terminal option round-trips to the shell's own entry; | archive (every commit already landed by patch) |
| `aw/desk` | yes (redesign/rollout) | 0 | 12-02 | yes | fad4a34 Merge branch 'redesign/rollout' into aw/desk | archive (fully merged; keep tip as tag before any removal) |
| `aw/files-1204` | no | 12 | 12-04 | yes | e1f2530 [Q-017] Files: an unreadable or missing folder still names its | keep (active or checked out) |
| `aw/files-c-1204` | no | 24 | 12-05 | yes | 984a211 Merge branch 'redesign/rollout' into aw/files-c-1204 | keep (active or checked out) |
| `aw/fix1` | yes (redesign/rollout) | 0 | 12-02 | yes | adf1013 Merge branch 'redesign/rollout' into aw/fix1 | archive (fully merged; keep tip as tag before any removal) |
| `aw/fogpause-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 3412c78 [Q-002b] D2: audible no longer depends on Follow music: MPRIS  | archive (fully merged; keep tip as tag before any removal) |
| `aw/glow` | yes (redesign/rollout) | 0 | 12-02 | yes | 4d7417e Merge commit 'c5eec6d' into aw/glow | archive (fully merged; keep tip as tag before any removal) |
| `aw/greeter-set` | no | 4 | 12-02 | yes | 1b2ebac greeter fix1: tagline centred (x 260), unlock fades only the U | keep (active or checked out) |
| `aw/i18n2` | yes (redesign/rollout) | 0 | 12-02 | yes | 65e3cd5 Merge branch 'redesign/rollout' into aw/i18n2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/ideas` | yes (redesign/rollout) | 0 | 12-02 | yes | c7a5915 Merge branch 'redesign/rollout' into aw/ideas | archive (fully merged; keep tip as tag before any removal) |
| `aw/lock-moon` | yes (redesign/rollout) | 0 | 12-02 | yes | 23acfaf Lock moon: NASA 4k colour + LOLA normal map, Lommel-Seeliger s | archive (fully merged; keep tip as tag before any removal) |
| `aw/manifesto` | yes (redesign/rollout) | 0 | 12-02 | yes | 09d8f80 About manifesto: breathing room under the section label | archive (fully merged; keep tip as tag before any removal) |
| `aw/media-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | de7e112 Sound: HomePod morning briefing toggle | archive (fully merged; keep tip as tag before any removal) |
| `aw/media-plain-1204` | no | 3 | 12-05 | yes | 56b3404 [Q-039h] plain text for the bar's mirrored now-playing lines ( | keep (active or checked out) |
| `aw/mediab` | yes (redesign/rollout) | 0 | 12-02 | yes | 65e3cd5 Merge branch 'redesign/rollout' into aw/i18n2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/monitors-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | d5d24eb [Q-010] r2: settle pass retries while the last one runs (a hun | archive (fully merged; keep tip as tag before any removal) |
| `aw/monitors-c-1204` | no | 1 | 12-05 | yes | 212a86a [Q-010c] a settle pass stopped at 15 s puts its screens back i | keep (active or checked out) |
| `aw/next` | yes (redesign/rollout) | 0 | 12-02 | yes | e13c8b0 Merge commit '0aa800f9e24006d47ffcf30ba1fda38de2b288e4' into a | archive (fully merged; keep tip as tag before any removal) |
| `aw/notescal-1204` | no | 11 | 12-04 | yes | d2cbaae [Q-020] D2 kill-while-typing: the crash draft is written on ev | keep (active or checked out) |
| `aw/notescal-c-1204` | no | 15 | 12-05 | yes | 7efb187 [Q-020c] notes items: banner after restart/next count, keep-fa | keep (active or checked out) |
| `aw/p1` | yes (redesign/rollout) | 0 | 12-02 | yes | 60352c7 Merge branch 'redesign/rollout' into aw/p1 | archive (fully merged; keep tip as tag before any removal) |
| `aw/p1b` | yes (redesign/rollout) | 0 | 12-02 | yes | 9e3145d Merge branch 'redesign/rollout' into aw/p1b | archive (fully merged; keep tip as tag before any removal) |
| `aw/p2` | yes (redesign/rollout) | 0 | 12-02 | yes | 61972a9 Merge branch 'redesign/rollout' into aw/p2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/p3a` | yes (redesign/rollout) | 0 | 12-02 | yes | c7dd28d Merge branch 'redesign/rollout' into aw/p3a | archive (fully merged; keep tip as tag before any removal) |
| `aw/party` | yes (redesign/rollout) | 0 | 12-02 | yes | edec819 HomePod voice: Every hour (time, weather, emails) switch; joke | archive (fully merged; keep tip as tag before any removal) |
| `aw/photos-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | f4c62c4 [Q-019] prefs test runs with a sealed PATH (empty stub dir) | archive (fully merged; keep tip as tag before any removal) |
| `aw/photos-c-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 1cb1e09 [Q-019c] slideshow: a layer that already holds the picture rev | archive (fully merged; keep tip as tag before any removal) |
| `aw/photoscan` | yes (redesign/rollout) | 0 | 12-02 | yes | 99bf582 Photos watch: start inotifywait explicitly once the folder lis | archive (fully merged; keep tip as tag before any removal) |
| `aw/pixel-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 1e935ae [Q-042] docs: round 3 (Gate 2 findings D1 to D8, owner decisio | archive (fully merged; keep tip as tag before any removal) |
| `aw/pixel-m-1204` | yes (redesign/rollout) | 0 | 12-05 | yes | aace8d9 [Q-042m] BarKbLayout (new from Q-023): Inter type rule via The | archive (fully merged; keep tip as tag before any removal) |
| `aw/power-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 9e01d0f [Q-031] r1 Keep awake: screen-off subtitle reads 'On · right a | archive (fully merged; keep tip as tag before any removal) |
| `aw/power-b-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | a13d7da [Q-031b] screen-off re-checks inhibitors once the lock is conf | archive (fully merged; keep tip as tag before any removal) |
| `aw/privacy-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 6bbf1f1 [Q-014c] D10 gate Phone re-read on window visible; D11 shorter | archive (fully merged; keep tip as tag before any removal) |
| `aw/q034-1204` | no | 14 | 12-04 | yes | 41d6b4b [Q-034] r1 net-io: VPN script hooks stripped and said, plugin/ | keep (active or checked out) |
| `aw/q034-1204-r0` | no | 11 | 12-04 |  | a547fbc [Q-034] net-io claims portal-owner marker so the system watche | keep (active or checked out) |
| `aw/q034-1204-r1pre` | no | 14 | 12-04 |  | 803a020 [Q-034] r1 net-io: VPN script hooks stripped and said, plugin/ | keep (active or checked out) |
| `aw/q034-c-1204` | no | 23 | 12-05 | yes | 7957a4d [Q-034c] merge current redesign/rollout (5a2e402) | keep (active or checked out) |
| `aw/q037-1204` | no | 8 | 12-04 | yes | 87d46f7 [Q-037] desktop menu: short Remove desktop row with hint | keep (active or checked out) |
| `aw/q038-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | cb0a995 [Q-038] critical notifications bypass per-app block/sound-off; | archive (fully merged; keep tip as tag before any removal) |
| `aw/q043-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 2479e1a [Q-043] long-running shell children start via setpriv --pdeath | archive (fully merged; keep tip as tag before any removal) |
| `aw/recovery` | yes (redesign/rollout) | 0 | 12-02 | yes | b2a9869 Merge branch 'redesign/rollout' into aw/recovery | archive (fully merged; keep tip as tag before any removal) |
| `aw/recovery-1204` | no | 8 | 12-04 | yes | 95dea82 [Q-035] r1: mask test uses neutral paths, no literal tailnet a | keep (active or checked out) |
| `aw/recovery-c-1204` | no | 12 | 12-04 | yes | 6987a89 [Q-035c] Recovery: the reports-off line fits the row | keep (active or checked out) |
| `aw/rest` | yes (redesign/rollout) | 0 | 12-02 | yes | e1fdfc9 Copy/clipboard sites report the real result via Run; retire un | archive (fully merged; keep tip as tag before any removal) |
| `aw/sec` | yes (redesign/rollout) | 0 | 12-02 | yes | d5d6b82 Merge branch 'redesign/rollout' into aw/sec | archive (fully merged; keep tip as tag before any removal) |
| `aw/sec-1204` | no | 0 | 12-04 | yes | aff8fab [Q-006] nyxus-autotz: publish the switch to /var/lib/nyxus/aut | archive (every commit already landed by patch) |
| `aw/sec-autotz-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 8e13295 bin/nyxus-autotz (staging copy for weather-location-install.sh | archive (fully merged; keep tip as tag before any removal) |
| `aw/sec2-1204` | no | 8 | 12-04 | yes | 19a7320 [Q-032] r1: review sheet counts a script read only when every  | keep (active or checked out) |
| `aw/sec2-c-1204` | no | 10 | 12-05 | yes | 78d736c Merge branch 'redesign/rollout' into aw/sec2-c-1204 | keep (active or checked out) |
| `aw/settings-core-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 46acac3 [Q-023] SetSlider readout is as wide as its widest label (eith | archive (fully merged; keep tip as tag before any removal) |
| `aw/setup-1204` | no | 10 | 12-05 | yes | cd39cf5 [Q-013] face-set.sh: a refused monogram temp does not stay beh | keep (active or checked out) |
| `aw/split1` | yes (redesign/rollout) | 0 | 12-02 | yes | c706049 Merge branch 'redesign/rollout' into aw/split1 | archive (fully merged; keep tip as tag before any removal) |
| `aw/split2` | yes (redesign/rollout) | 0 | 12-02 | yes | f51c69e Merge branch 'redesign/rollout' into aw/split2 | archive (fully merged; keep tip as tag before any removal) |
| `aw/split3` | yes (redesign/rollout) | 0 | 12-02 | yes | 84fd124 Merge branch 'redesign/rollout' into aw/split3 | archive (fully merged; keep tip as tag before any removal) |
| `aw/store-1204` | no | 6 | 12-04 | yes | b3d1ff1 [Q-021] r1: the no-Undo reason sits on its own line under the  | keep (active or checked out) |
| `aw/store-c-1204` | no | 8 | 12-04 | yes | 4d29397 [Q-021c] merge current live redesign/rollout 0d70b4a | keep (active or checked out) |
| `aw/store2` | yes (redesign/rollout) | 0 | 12-02 | yes | 27acd8c Store polish: updates badge + daily toast, per-app Update butt | archive (fully merged; keep tip as tag before any removal) |
| `aw/taskbar-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | f8c5d98 security screen: 'Log out' (same word as the power menu + conf | archive (fully merged; keep tip as tag before any removal) |
| `aw/termbrowser-1204` | no | 4 | 12-04 | yes | 6959eb2 [Q-022] fix 1: store decided at launch (auto never persisted), | keep (active or checked out) |
| `aw/titlebar-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 377474a [Q-003] fix round 1: D1 stuck drag (cancel when window/slot go | archive (fully merged; keep tip as tag before any removal) |
| `aw/titlebar-r1-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | f30fece [Q-003c] winbar poke ipc (same path as the winpoke shortcut; f | archive (fully merged; keep tip as tag before any removal) |
| `aw/tour` | yes (redesign/rollout) | 0 | 12-02 | yes | 80cb3e2 Merge branch 'redesign/rollout' into aw/tour | archive (fully merged; keep tip as tag before any removal) |
| `aw/updates-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | dacec16 [Q-036] fix 1: -3 close order | archive (fully merged; keep tip as tag before any removal) |
| `aw/updates-b-1204` | no | 1 | 12-05 | yes | 464423e [Q-036b] planned restart only when idle 5 min and within 5 min | keep (active or checked out) |
| `aw/vizclose` | yes (redesign/rollout) | 0 | 12-02 | yes | e8ee642 FIX: Settings › Appearance failed to load since c5c9e60 (12-01 | archive (fully merged; keep tip as tag before any removal) |
| `aw/weather-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | c197977 install script + optional lock patch note | archive (fully merged; keep tip as tag before any removal) |
| `aw/widgets-away-1204` | no | 9 | 12-05 | yes | 3579707 [Q-002c] merge live redesign/rollout ed699b3 (Q-023, Q-010, Q- | keep (active or checked out) |
| `aw/windows-1204` | no | 14 | 12-04 | yes | 53e2b14 [Q-033] r1: rename field solid, the tile's caption steps aside | keep (active or checked out) |
| `aw/windows-1204-r0` | no | 10 | 12-04 |  | e76193c [Q-033] merge live redesign/rollout into aw/windows-1204 | keep (active or checked out) |
| `aw/windows-c-1204` | no | 17 | 12-05 | yes | b068620 [Q-033c] one card that starts afresh per question; the veil wi | keep (active or checked out) |
| `feat/settings-extras` | no | 21 | 11-20 | yes | 8dc9039 Settings extras (to-do S2): Drives, shortcut editor, Store ful | keep (active or checked out) |
| `feat/widget-themes` | no | 22 | 11-20 | yes | e4ef1e2 Widget themes: cache Reactor/Deck static rings and dials as la | keep (active or checked out) |
| `land/next-1205` | no | 4 | 12-05 | yes | 37023b2 Lock music card: title, artist and player name as plain text ( | keep (active or checked out) |
| `land/q002-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 1af3225 Land Q-002 shell CPU (aw/cpu-1204 eb8491e, Gate 2 PASS round 2 | archive (fully merged; keep tip as tag before any removal) |
| `land/q002b-q014c-1204` | yes (redesign/rollout) | 0 | 12-04 |  | d6e9742 Land Q-014c privacy gates (aw/privacy-1204 6bbf1f1, Gate 2 PAS | archive (fully merged; keep tip as tag before any removal) |
| `land/q004-q011b-1204` | yes (redesign/rollout) | 0 | 12-04 | yes | 69d8ca9 [Q-011b] terminal option round-trips to the shell's own entry; | archive (fully merged; keep tip as tag before any removal) |
| `land/q023-1204` | yes (redesign/rollout) | 0 | 12-05 |  | ed699b3 Land Q-019c Photos slideshow fix (aw/photos-c-1204 1cb1e09, Ga | archive (fully merged; keep tip as tag before any removal) |
| `land/q043-1204` | yes (redesign/rollout) | 0 | 12-04 |  | ea3fd29 Land Q-043 shell children die with the shell (aw/q043-1204 247 | archive (fully merged; keep tip as tag before any removal) |
| `land/q043-q031-1204` | yes (redesign/rollout) | 0 | 12-04 |  | 0d70b4a Land Q-003c title bars round 1 (aw/titlebar-r1-1204 f30fece, G | archive (fully merged; keep tip as tag before any removal) |
| `main` | no | 35 | 11-28 |  | 5069a2a widgets (the owner approved): calendar holidays + DST, weather ho | finish (unique work, not landed) |
| `mock/bar-refresh` | no | 38 | 11-29 | yes | 488b8ad mock/bar-refresh #2: top-edge dissolve in BarSeam (edgeDissolv | keep (active or checked out) |
| `mock/dropdown-live` | no | 0 | 11-29 | yes | 1c9f946 surface(dropdown): GLANCE top drop-down against LIVE tip 39419 | archive (every commit already landed by patch) |
| `mock/dropdown-workspace` | no | 0 | 11-29 | yes | 1c9f946 surface(dropdown): GLANCE top drop-down against LIVE tip 39419 | archive (every commit already landed by patch) |
| `small-b/app-vitals-readout-1205` | no | 1 | 12-05 | yes | f26e654 [app-vitals-readout] test_vitals_model.js loads BatteryLogic f | keep (active or checked out) |
| `small-b/aud-A10-1205` | no | 1 | 12-05 | yes | dc03af4 [aud-A10] Help: Super+I is Settings, colour picker is Super+Sh | keep (active or checked out) |
| `small-b/aud-B6-1205` | no | 1 | 12-05 | yes | df61555 [aud-B6] Start Disks tile opens Settings > Drives | keep (active or checked out) |
| `small-b/aud-C2-1205` | no | 1 | 12-05 | yes | f0a1147 [aud-C2] Start: Enter on a no-match query offers Run as a comm | keep (active or checked out) |
| `small-b/aud-J1-1205` | no | 1 | 12-05 | yes | dd9fa0e [aud-J1] copper accent in PullGlance/PullDown: grip hover/pres | keep (active or checked out) |
| `small-b/aud-M1-1205` | no | 1 | 12-05 | yes | 06af747 [aud-M1] copper accent in the kit menus: checked-row tick in M | keep (active or checked out) |
| `small-b/run-dialog-1205` | no | 1 | 12-05 | yes | 6d00e26 [run-dialog] Super+Shift+D is the documented Run key: shortcut | keep (active or checked out) |
| `small-c/base-1205` | yes (redesign/rollout) | 0 | 12-05 | yes | 5a2e402 Privacy: generic device name in the BT label test | archive (fully merged; keep tip as tag before any removal) |
| `tmp/q033-merge-trial` | no | 5 | 12-04 | yes | ae72e77 Trial merge: aw/windows-1204 + aw/titlebar-1204 (3 trivial con | keep (active or checked out) |
| `worktree-fine-greeter-swirl` | no | 7 | 11-16 | yes | 80337b4 Greeter: restore the handoff timer (swirl commit dropped it; S | keep (active or checked out) |

Totals: 124 branches; 77 fully merged; 5 more with no unique patch; 42 carry unique work.
