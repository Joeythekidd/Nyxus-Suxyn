# WIP-/TRK- tags removed from shipping-code comments (2026-12-05)

Item ls-q-comments-dups. Only the tag was removed from each comment (the explanation, i.e. the WHY, stayed in the code). Each row: file:line, the original comment line.
Ticket text lives in the git history and the ledger.

| file:line | original comment |
|---|---|
| `bin/compose-boot-art.py:185` | `#  THE LEADING '+' ON EVERY COMPONENT BLOCK IS LOAD-BEARING (WIP-85).` |
| `bin/nyxus:127` | `# TRK-1230: 'nyxus status' is a script, not a module. Resolved through PATH` |
| `bin/nyxus:136` | `# TRK-1282: 'nyxus update' is THE updater (checkupdates → snapshot → pacman` |
| `bin/nyxus:146` | `# CS-1053 / TRK-1312: 'nyxus rollback' = the updater's way back (undo the` |
| `bin/nyxus:155` | `# CS-1053 / TRK-1310: 'nyxus selfcheck' runs the post-update self-check` |
| `bin/nyxus-apply-accent:119` | `# TRK-2993: do not mkdir ~/.config/eww or write _nyxus_accent.scss.` |
| `bin/nyxus-apply-accent:343` | `# TRK-2993: skip compile-eww-css.sh — eww is not the shell.` |
| `bin/nyxus-banner:27` | `# ── STICKY MECHANISM (TRK-2998 / TRK-3065 / TRK-3548) ────────────────────` |
| `bin/nyxus-banner:311` | `# TRK-3727 · WHAT A RESIZE NEEDS, WHICH IS NEITHER OF THE OTHER TWO.` |
| `bin/nyxus-beat:12` | `# ── REMEMBERING (TRK-4134) ──────────────────────────────────────────` |
| `bin/nyxus-beat:34` | `# TRK-4174, 2026-09-15 — the pidfile is not the whole truth.` |
| `bin/nyxus-beat-engine:138` | `# TRK-3661: a PipeWire sink input stays OPEN while a player is merely` |
| `bin/nyxus-beat-engine:206` | `# ── THE FULL-WIDTH SPECTRUM (TRK-3697) ───────────────────────────────` |
| `bin/nyxus-beat-engine:550` | `# ── THE FLOW · TRK-3715 ──────────────────────────────────` |
| `bin/nyxus-beatd:121` | `# TRK-4134 · pick up a theme flip.` |
| `bin/nyxus-brain:4` | `# TRK-4143 — the engine is not part of Nyxus. build-iso.sh installs all of` |
| `bin/nyxus-brightness:36` | `# NEVER silently retargets a different node (TRK-980 / TRK-1530).` |
| `bin/nyxus-context-menu.sh:19` | `# ── WIP-557 · THIS FILE IS THE FALLBACK, NOT THE DESKTOP'S MENU ──────────` |
| `bin/nyxus-context-menu.sh:155` | `# its fallback is Ghostty ONLY (TRK-953 / TRK-3001: never kitty). Skip leftover` |
| `bin/nyxus-context-menu.sh:401` | `# WIP-654 · "Scan with Hemera" — the right-click half of the scan suite.` |
| `bin/nyxus-context-menu.sh:426` | `# ⚠ WHICH MENU, 2026-08-22 (TRK-1510): the DESKTOP ICON surface now has a` |
| `bin/nyxus-context-menu.sh:431` | `# pre-flight ('nyxus_files.py:_spawn_icon_menu', TRK-1513).` |
| `bin/nyxus-context-menu.sh:455` | `# TRK-1510 · icon rows that used to live only inside '_icon_menu'. The QML` |
| `bin/nyxus-context-menu.sh:785` | `# WIP-114: never lock an account with no password -- the guard checks` |
| `bin/nyxus-crash-report:2` | `# NYXUS crash-report launcher (TRK-1232). build-iso.sh installs the payload at` |
| `bin/nyxus-default-app:27` | `"terminal": [["ghostty"]],          # Ghostty is THE terminal (TRK-953 / TRK-3001): never kitty/foot` |
| `bin/nyxus-desktop:20` | `# the process BEFORE GTK opens its Wayland connection (WIP-174). Without it the` |
| `bin/nyxus-dynamic-wallpaper.sh:81` | `# ruling, WIP-208 — the rose hero is retired from the default arc), the` |
| `bin/nyxus-fde-check:18` | `# gets in. Nothing is inferred from what the installer intended (TRK-1373).` |
| `bin/nyxus-fde-wire:11` | `#     byte-identical to what it was before FDE existed (TRK-1370).` |
| `bin/nyxus-focusmode:32` | `# TRK-2993: no 'eww update' — Quickshell reads the state file if it cares.` |
| `bin/nyxus-focusmode:44` | `# TRK-2993: no 'eww update'.` |
| `bin/nyxus-gamemode:41` | `# TRK-2993: no 'eww update'.` |
| `bin/nyxus-gamemode:62` | `# TRK-2993: no 'eww update'.` |
| `bin/nyxus-get:7` | `# It does not curl a payload into bash (WIP-769).` |
| `bin/nyxus-hibernate:462` | `# 0 · live USB / archiso (TRK-2995). First so reason() wins with the` |
| `bin/nyxus-hibernate:545` | `#     (SUP ruling on TRK-1305: no silent impossibility). The live rungs above` |
| `bin/nyxus-hibernate:684` | `# ── live ISO detector (TRK-2995) — words, not a hidden tile ─────────────` |
| `bin/nyxus-house:2` | `# nyxus-house — THE ROOMS: walk your workspaces as a 2-D GRID (TRK-1700).` |
| `bin/nyxus-hwcaps:600` | `# ── TRK-3745 · the thermal one ───────────────────────────────────` |
| `bin/nyxus-hwcaps:819` | `# TRK-3745 — refuse a bad fan value HERE, before the pkexec re-exec below.` |
| `bin/nyxus-hwdetect:42` | `# touches the line 10-nyxus-plymouth.conf owns (plymouth after kms, WIP-618)` |
| `bin/nyxus-install-live:3` | `# nyxus-install-live — the live ISO's one-click route into Calamares (WIP-631)` |
| `bin/nyxus-install-live:14` | `# are the receipt (docs/proof/vm-audit-2026-08-13-rel3/, WIP-631).` |
| `bin/nyxus-install-live:108` | `# install→boot→unlock in a VM on BOTH firmware paths ON THIS SHA (TRK-1375).` |
| `bin/nyxus-install-live:146` | `# WIP-588: a cancelled or failed install leaves /tmp/calamares-root-* mounted.` |
| `bin/nyxus-locale-fallback:25` | `# audit.sh forces UTF-8 for the same reason (WIP-65). A missing locale does` |
| `bin/nyxus-measure-boot:3` | `#  measure-boot.sh / nyxus-measure-boot — boot-time collector  (TRK-1271)` |
| `bin/nyxus-pdf-thumbnailer:7` | `# ── WHY THIS EXISTS AT ALL (WIP-710) ────────────────────────────────────────` |
| `bin/nyxus-postinstall:40` | `# NVIDIA hybrid stack (TRK-1347 / TRK-1450 — same dkms flavour as` |
| `bin/nyxus-postinstall:218` | `# ── 4c. THE HEMERA BASELINE — install-time default-on (WIP-653) ─────────` |
| `bin/nyxus-recover:197` | `# 2026-08-22 (TRK-1361), and nothing here reaches for them.` |
| `bin/nyxus-refresh-boot-art.sh:44` | `# load-bearing (WIP-85). Missing '+' drops GRUB to the text menu.` |
| `bin/nyxus-remove-live-user:3` | `# NYXUS · remove the live 'nyx' account from an INSTALLED system (WIP-615)` |
| `bin/nyxus-screensaver:9` | `# WIP-122: this header used to describe "the urban-alien wallpaper hero (clock` |
| `bin/nyxus-selfcheck:6` | `# WHAT THIS IS. nyxus-verify-installed (TRK-1282) answers "are the pieces` |
| `bin/nyxus-selfcheck:140` | `# ── --notify: the next-session surfacing (TRK-1315) ───────────────────────` |
| `bin/nyxus-selfcheck:339` | `# 5 · the shell supervisor is shipped AND wired (WIP-632)` |
| `bin/nyxus-sentry:2` | `# NYXUS Sentry launcher (TRK-3802).` |
| `bin/nyxus-sentry:8` | `# Same choice as nyxus-brain (TRK-3752) and nyxus-help (WIP-461).` |
| `bin/nyxus-session-start:141` | `# ── Settings portal colour-scheme (CS-1057 / TRK-1211, 2026-08-22) ──────────` |
| `bin/nyxus-session-start:160` | `# (TRK-1460). A schema too old to have the key just refuses the set.` |
| `bin/nyxus-session-start:204` | `# ── TRK-4231 · publish the look so the NEXT login screen matches the desktop ─` |
| `bin/nyxus-session-start:225` | `# ── GPU env, derived from nyxus-gpu-probe (WIP-149, TRK-1348) ───────────────` |
| `bin/nyxus-session-start:244` | `#     LIBVA (TRK-1348).` |
| `bin/nyxus-session-start:300` | `: # AMD+NVIDIA: mesa VA-API; PRIME offload already exported (TRK-1348).` |
| `bin/nyxus-session-start:313` | `# ── OOM RANKING: raise the session, so the shell can sit below it (WIP-632) ──` |
| `bin/nyxus-set-grub-default-kage:15` | `#  ── REWRITTEN 2026-08-14 (WIP-618): NO grubenv, EVER. ──────────────────────` |
| `bin/nyxus-set-wallpaper:29` | `# TRK-3621 · flags are SCANNED, not positional. '--no-accent' used to be read` |
| `bin/nyxus-set-wallpaper:117` | `# paint the wrong output, or skip start and then fail query (TRK-2986).` |
| `bin/nyxus-set-wallpaper:131` | `# 'awww img' — first session frame stays the greeter still (TRK-2986).` |
| `bin/nyxus-set-wallpaper.sh:3` | `# nyxus-set-wallpaper.sh <name-or-path>   ·   rev 2026-08-19 (WIP-839)` |
| `bin/nyxus-shell-supervisor:2` | `# NYXUS — the desktop shell supervisor (WIP-632)` |
| `bin/nyxus-shell-supervisor:103` | `# ── the session guard (WIP-642) ──────────────────────────────────────────────` |
| `bin/nyxus-smart-toast:11` | `# nothing pushes (WIP-529).` |
| `bin/nyxus-sound:37` | `# The glass family is nine events (TRK-1050 / TRK-1064): press/release/knock` |
| `bin/nyxus-sound:423` | `# Missing WAVs fail silent — do not print "unknown command" (TRK-986).` |
| `bin/nyxus-supernova:105` | `# TRK-2993: eww is retired. Do not spawn 'eww update' zombies.` |
| `bin/nyxus-tape:1747` | `t.settle_art(now)            # TRK-3859 — a later, better look` |
| `bin/nyxus-trust-watch:73` | `# ⚠ THE DOCTOR CLAUSE IS GONE, AND IT WAS BROKEN THE WHOLE TIME (TRK-3804).` |
| `bin/nyxus-trust-watch:86` | `# filling. 'nyxus-sentry' (TRK-3802) now owns doctor-derived alerting — it` |
| `bin/nyxus-update:21` | `#                              transaction is bounded too (CS-1053, TRK-1312)` |
| `bin/nyxus-update:35` | `#                  build's ONE undochange engine (WIP-730) — via` |
| `bin/nyxus-update:71` | `# configured in /etc/pacman.conf (TRK-1281); until the owner hosts it, this` |
| `bin/nyxus-update:383` | `# one undochange path this build has (WIP-730). Refusals come back with` |
| `bin/nyxus-usbguard-helper:57` | `# TRK-3684 · 'systemctl is-active' on an inactive unit PRINTS "inactive" and` |
| `bin/nyxus-wallpaper-autostart:22` | `# identity (WIP-198, WIP-132), so a foreign last resort re-acquires the` |
| `bin/nyxus-wallpaper-autostart:52` | `# ── TRK-3253 · THE FIRST-LOGIN BACKGROUND SWITCH ────────────────────────────` |
| `bin/nyxus-wallpaper-autostart:129` | `# TRK-3621: only the user's OWN wallpaper is allowed to be remembered here.` |
| `bin/nyxus-watch:6` | `# forbids (WIP-500). Owner 2026-08-20: Chromium only; do not launch Firefox.` |
| `bin/nyxus-welcome-note:2` | `# Welcome-note launcher RETIRED (WIP-36). Stamp marker and exit.` |
| `btop/themes/nyxus-galaxy.theme:2` | `#  NYXUS · btop · ROSE · rev 2026-08-17 (WIP-757)` |
| `cava/config:245` | `# rev 2026-08-17 (WIP-757) · theme/accent.json _gradient.sweep, bottom-up,` |
| `cava/config:255` | `# (WIP-240) and this file was not moved with it. It survived every bake` |
| `ghostty/config:7` | `# TRK-4219: this file remains the ICE fallback so a first boot has a working` |
| `ghostty/config:15` | `# plate on the selection. WITHDRAWN 2026-08-22 (TRK-1460): the owner rejected` |
| `ghostty/config:75` | `# the bake's own pair, restored 2026-08-22 (TRK-1460). 'ls' paints directories` |
| `gtk-3.0/gtk.css:55` | `/* WIP-470: was a flat rgba(3, 7, 10, 0.66). The Start menu's two ramps are` |
| `gtk-3.0/gtk.css:60` | `* ── 0 · THE OPAQUE FLOOR · Theme.elevated #071318 (TRK-3372) ──────────` |
| `gtk-3.0/gtk.css:65` | `* had — 'shell/SetSlab.qml' (TRK-3310) measures 10.6% backdrop` |
| `gtk-3.0/gtk.css:121` | `/* ── 1 · THE PAINT · Theme.panelMid, alpha 0.34 (TRK-3372) ────────── *` |
| `gtk-3.0/gtk.css:255` | `/* ── 0 · THE OPAQUE FLOOR and 4 · THE SEAM (TRK-3372) ─────────────────── *` |
| `gtk-3.0/gtk.css:382` | `/* WIP-520, 2026-08-12: the widgets' weight. Same token (#891955 =` |
| `gtk-3.0/gtk.css:483` | `/* TRK-3685 -- THE TROUGH IS A CUT SLOT, NOT A COLOURED STRIPE.` |
| `gtk-3.0/gtk.css:519` | `/* ══ CONTROLS — toggles, checks, radios, tabs (WIP-341) ══════════════════════` |
| `gtk-3.0/gtk.css:722` | `/* ⚠ TRK-3372 — THESE TWO 'background-color' LINES WERE THE LIVE FLOOR, and` |
| `gtk-3.0/gtk.css:768` | `/* TRK-3003 — ice well, not a flat hole. Crown glacier[6], lip glacier[0],` |
| `gtk-3.0/gtk.css:833` | `* 87da09fe bake palette untouched (TRK-1460). ON (':checked') is the bake's` |
| `gtk-3.0/gtk.css:858` | `/* TRK-3000 — Adwaita / first-party primary is glacier ice, never rose.` |
| `gtk-3.0/gtk.css:859` | `* TRK-3366 — and it is the STONE, not a plate: dark derived ground` |
| `gtk-3.0/gtk.css:943` | `/* TRK-3000 — 'headerbar button' is more specific than 'button.primary'.` |
| `gtk-3.0/gtk.css:993` | `* (TRK-3372) — it was the flat rgba(7, 19, 24, 0.96) too. Its layers 1-3 come` |
| `gtk-3.0/gtk.css:1030` | `* ⚠ WAS rgba(255,255,255,0.07) UNTIL 2026-08-17 (WIP-845) -- a banned white` |
| `gtk-3.0/gtk.css:1082` | `/* ══ FOCUS — THE FIFTH STATE (2026-08-17, WIP-845) ═════════════════════════` |
| `gtk-3.0/gtk.css:1177` | `/* ── 0 · THE OPAQUE FLOOR · Theme.elevated (TRK-3372) ─────────────────── *` |
| `gtk-3.0/gtk.css:1179` | `* as TWO layers, and that description predates 'SetSlab.qml' (TRK-3310),` |
| `gtk-3.0/gtk.css:1183` | `/* ── 3 · THE GLASS EDGE · GlassEdge.qml at 'body: 0' (TRK-3372) ───── *` |
| `gtk-3.0/gtk.css:1282` | `/* ══ END THE WIDGET MATERIAL · TRK-3270 ══════════════════════════════════ */` |
| `gtk-3.0/gtk.css:1400` | `/* TRK-4211 — Prefs.applyHyprLook used to generate this for GTK4 only, so GTK3` |
| `gtk-3.0/look-override.css:7` | `* TRK-4211: GTK4 had this generated file and GTK3 did not, so gtk-3.0/gtk.css` |
| `gtk-4.0/gtk.css:25` | `*     Swell are one slab". SUPERSEDED 2026-08-12 (WIP-470): the claim was` |
| `gtk-4.0/gtk.css:94` | `* ⚠ NOT 'swellTop/swellMid/swellFoot' (0.68/0.76/0.82, WIP-259). Those are` |
| `gtk-4.0/gtk.css:113` | `/* WIP-520: damped to the widgets' weight, and kept in step with the` |
| `gtk-4.0/gtk.css:126` | `/* WIP-520: damped, in step with --sidebar-border-color below (gate 13us). */` |
| `gtk-4.0/gtk.css:132` | `/* WIP-520: the secondary sidebar's divider is the same long vertical line as` |
| `gtk-4.0/gtk.css:240` | `/* ⚠ WIP-520 — THESE TWO WERE NEVER DEFINED, and that is why the sidebar` |
| `gtk-4.0/gtk.css:268` | `* gate-visible half stayed green (WIP-420).` |
| `gtk-4.0/gtk.css:330` | `/* ── 0 · THE OPAQUE FLOOR · Theme.elevated #071318 (TRK-3372) ─────────── *` |
| `gtk-4.0/gtk.css:337` | `* defect, not a theoretical one: 'shell/SetSlab.qml' (TRK-3310) computes` |
| `gtk-4.0/gtk.css:407` | `* NOT swellTop/Mid/Foot (0.68/0.76/0.82, WIP-259): superseded, read by` |
| `gtk-4.0/gtk.css:414` | `/* ── 1 · THE PAINT · Theme.panelMid, alpha 0.34 (TRK-3372) ────────── *` |
| `gtk-4.0/gtk.css:466` | `/* ── LAYERS 3, 2 AND 1 · the canonical stack (TRK-3372) ───────────────── *` |
| `gtk-4.0/gtk.css:558` | `/* ── 0 · THE OPAQUE FLOOR and 4 · THE SEAM (TRK-3372) ─────────────────── *` |
| `gtk-4.0/gtk.css:756` | `* WIP-520, 2026-08-12: at the WIDGETS' weight. Same hex, same token; only` |
| `gtk-4.0/gtk.css:887` | `/* WIP-520: the widgets' weight -- this ran 762 px down the window at` |
| `gtk-4.0/gtk.css:917` | `/* TRK-3685 -- THE TROUGH IS A CUT SLOT, NOT A COLOURED STRIPE. It was` |
| `gtk-4.0/gtk.css:957` | `/* ══ CONTROLS — toggles, checks, radios, tabs (WIP-341) ══════════════════════` |
| `gtk-4.0/gtk.css:1002` | `/* SOFT PRESS (TRK-1048): pill dents while the finger is down. */` |
| `gtk-4.0/gtk.css:1172` | `/* ⚠ TRK-3372 — THESE TWO 'background-color' LINES WERE THE LIVE FLOOR, and` |
| `gtk-4.0/gtk.css:1227` | `/* TRK-3003 — ice well, not a flat hole. Crown glacier[6], lip glacier[0],` |
| `gtk-4.0/gtk.css:1298` | `* 87da09fe bake palette untouched (TRK-1460). ON (':checked') is the bake's` |
| `gtk-4.0/gtk.css:1324` | `/* TRK-3000 — Adwaita / first-party primary is glacier ice, never rose.` |
| `gtk-4.0/gtk.css:1325` | `* TRK-3366 — and it is the STONE, not a plate: dark derived ground` |
| `gtk-4.0/gtk.css:1414` | `/* TRK-3000 — 'headerbar button' is more specific than 'button.primary'.` |
| `gtk-4.0/gtk.css:1509` | `* ⚠ THIS WAS rgba(255,255,255,0.07) UNTIL 2026-08-17 (WIP-845), AND THAT WAS` |
| `gtk-4.0/gtk.css:1541` | `/* gold_glow #d8a464 — a point of light, never a gold fill (TRK-3000). */` |
| `gtk-4.0/gtk.css:1568` | `/* ══ FOCUS-VISIBLE — THE FIFTH STATE (2026-08-17, WIP-845) ═════════════════` |
| `gtk-4.0/gtk.css:1697` | `/* ── 0 · THE OPAQUE FLOOR · Theme.elevated (TRK-3372) ─────────────────── *` |
| `gtk-4.0/gtk.css:1700` | `* (TRK-3310) added the floor and made it five. Without it a card passes` |
| `gtk-4.0/gtk.css:1704` | `/* ── 3 · THE GLASS EDGE · GlassEdge.qml at 'body: 0' (TRK-3372) ───── *` |
| `gtk-4.0/gtk.css:1806` | `/* ══ END THE WIDGET MATERIAL · TRK-3270 ══════════════════════════════════ */` |
| `hypr/conf.d/nyxus-cometfire.conf:89` | `# ── WIP-531 · 2026-08-12 — THE HOT PINK COMES OUT OF THE WINDOW RIM ──────` |
| `hypr/conf.d/nyxus-cometfire.conf:131` | `# ── WIP-777 · 2026-08-17 — THE RING CLEARS THE 3:1 STATE FLOOR ──────────` |
| `hypr/conf.d/nyxus-cometfire.conf:175` | `# ── CLASSIFIED, 2026-08-17 (WIP-777): THIS IS A SEAM, NOT STATE ─────────` |
| `hypr/conf.d/nyxus-hyprland-blur.conf:13` | `#  r6 · 2026-08-06 — RE-TUNED FOR A DARK WALLPAPER (WIP-87).` |
| `hypr/conf.d/nyxus-hyprland-general.conf:5` | `#  r3 · 2026.08.07 — rose sweep at glass intensity (WIP-134).` |
| `hypr/conf.d/nyxus-hyprland-general.conf:38` | `# ── WIP-531 · 2026-08-12 — THE HOT PINK COMES OUT OF THE WINDOW RIM ──────` |
| `hypr/conf.d/nyxus-hyprland-general.conf:77` | `# ── WIP-777 · 2026-08-17 — THE RING CLEARS THE 3:1 STATE FLOOR ──────────` |
| `hypr/conf.d/nyxus-hyprland-general.conf:98` | `# the reason changed on 2026-08-17 (WIP-777) and the old reason is no longer` |
| `hypr/conf.d/nyxus-hyprland-layerblur.conf:22` | `#  ── HE MADE THAT CALL · 2026-08-10 (WIP-259) ───────────────────────` |
| `hypr/conf.d/nyxus-hyprland-opacity.conf:53` | `# -- Mail / browsers / office: opaque so body text stays readable (TRK-2996) --` |
| `hypr/conf.d/nyxus-hyprland-rules.conf:57` | `# TRK-3584 · SIZE BY TITLE, NOT BY CLASS — and 960 was starving the grid.` |
| `hypr/conf.d/nyxus-hyprland-rules.conf:252` | `# ── First-boot WIZARD — a different window from the note above (WIP-325) ─────` |
| `hypr/conf.d/nyxus-hyprland-rules.conf:287` | `# first idle after present() (TRK-3251).` |
| `hypr/conf.d/nyxus-hyprland-rules.conf:309` | `# ── TRK-3718 · 0.56.2 IGNORES THE CLIENT'S FULLSCREEN REQUEST ───────────────` |
| `hypr/conf.d/nyxus-hyprland-rules.conf:400` | `#  tall against a rule of 780 for weeks (WIP-339):` |
| `hypr/conf.d/nyxus-services.conf:75` | `# ── Input method (WIP-118) ──────────────────────────────────────────────────` |
| `hypr/conf.d/nyxus-services.conf:137` | `# WIP-34: the ONLY nyxus-desktop autostart (hyprland.conf must not duplicate this).` |
| `hypr/hypridle.conf:60` | `# WIP-114: guarded. The lock authenticates through PAM, and pam_unix` |
| `hypr/hyprland.conf:158` | `# 2026-08-05 (WIP-59): a config that reads one way in git and another` |
| `hypr/hyprland.conf:215` | `# Desktop layer: started once from conf.d/nyxus-services.conf (WIP-34).` |
| `hypr/hyprland.conf:286` | `# WIP-36: $mod SHIFT N force-launched the alien lore terminal. Removed with its` |
| `hypr/hyprland.conf:300` | `# ── Welcome Transmission — REMOVED 2026-08-05 (WIP-36); re-removed after` |
| `hypr/hyprland.conf:321` | `env = QT_QPA_PLATFORMTHEME,qt6ct   # WIP-342: the Qt6 plugin registers ONLY the qt6ct key (libqt6ct.so) — qt5ct sent every Qt6 app looking for a plugin that is not there, and they all fell back UNTHEMED. Kvantum is the cross-Qt5/Qt6 answer; see WIP-343.` |
| `hypr/hyprland.conf:322` | `# Input method (WIP-118). Mirrors /etc/environment.d/95-nyxus-input.conf,` |
| `hypr/hyprland.conf:393` | `# ── WIP-531 · 2026-08-12 — THE HOT PINK COMES OUT OF THE WINDOW RIM ──────` |
| `hypr/hyprland.conf:419` | `# ⚠ THIS DECLARATION LOSES, AND IT IS THE FALLBACK RING (WIP-351).` |
| `hypr/hyprland.conf:432` | `# ── WIP-777 · 2026-08-17 — THE RING CLEARS THE 3:1 STATE FLOOR ──────────` |
| `hypr/hyprland.conf:528` | `# TRK-3375 — GLACIER GLOW (native, new in Hyprland 0.55). The focused` |
| `hypr/hyprland.conf:652` | `# Super+E → the roster's OWN Files app (WIP-662). This chain used to try` |
| `hypr/hyprland.conf:717` | `# TRK-1804 — Condition: what the machine is doing, and what needs you.` |
| `hypr/hyprland.conf:789` | `# TRK-4220 · 'video-toggle' was never a mode. screenshot-io.py dispatches` |
| `hypr/hyprland.conf:931` | `# TRK-3495 · the named-workspace station binds are GONE, not disabled.` |
| `hypr/hyprland.conf:1107` | `# ── Chromium / Electron / mail / browser opacity (TRK-2996) ─────────────` |
| `hypr/hyprland.conf:1163` | `# TRK-1806 — window rules you set from the Lintel. USER-OWNED: the Lintel` |
| `hypr/hyprland.conf:1195` | `# THE STATION (TRK-1240) — walk between workspaces like rooms of a wheel:` |
| `hypr/scripts/nyxus-galaxy-pulse.sh:17` | `# WIP-327: the first stop was #891654, the border hex the 08-09 unification` |
| `hypr/scripts/nyxus-pulse.sh:22` | `# Runtime state policy (WIP-544): short-lived daemon state belongs under` |
| `installer/calamares/branding/nyxus/branding.desc:36` | `# ⚠ THE VERSION IS NOT WRITTEN HERE. IT IS STAMPED AT BAKE. (TRK-3687)` |
| `installer/calamares/branding/nyxus/branding.desc:116` | `# that morning's PERIWINKLE + GLACIER ruling. WITHDRAWN 2026-08-22 (TRK-1460):` |
| `installer/calamares/branding/nyxus/show.qml:120` | `// TRK-3687: the date is NOT typed here. '@ISO_DATE@' is` |
| `installer/calamares/branding/nyxus/stylesheet.qss:41` | `*         No blur. WIP-61: a Qt window has no compositor behind it, so this` |
| `installer/calamares/branding/nyxus/stylesheet.qss:64` | `* ONE NOTE FOR WHOEVER WIDENS 13q11 TO '.qss', WHICH IS OWED (WIP-745): the` |
| `installer/calamares/branding/nyxus/stylesheet.qss:334` | `* WIP-586, AND THE PREVIOUS REVISION'S COMMENT HERE WAS WRONG. It claimed this` |
| `iso-builder/packages.x86_64:131` | `# Settings portal colour-scheme (CS-1057 / TRK-1211, 2026-08-22). The gtk` |
| `iso-builder/packages.x86_64:277` | `# ── NYXUS Studio's deps, packaged so first login does NOT pip (WIP-322) ──` |
| `iso-builder/packages.x86_64:314` | `# ── input methods (WIP-118) ───────────────────────────────────────` |
| `iso-builder/packages.x86_64:335` | `# ── WIP-124 · the long tail ───────────────────────────────────────` |
| `iso-builder/packages.x86_64:416` | `# The lesson, which is the same one as WIP-117: "is the name present?" is not` |
| `iso-builder/packages.x86_64:528` | `# only for nyxus-bd-router (NYXUS backdoor, WIP-324). USB 08-26 SYS` |
| `iso-builder/packages.x86_64:550` | `# lib32-giflib — REMOVED 2026-08-17 (WIP-768). Arch DROPPED it from multilib.` |
| `iso-builder/packages.x86_64:630` | `# ── Kvantum (WIP-343) ──────────────────────────────────────────────` |
| `iso-builder/packages.x86_64:769` | `# surface (WIP-463). Uses the udisks2 daemon already running, no extra` |
| `iso-builder/packages.x86_64:779` | `# WIP-505: network discovery backends — gvfs-wsdd for WS-Discovery (Windows` |
| `iso-builder/packages.x86_64:831` | `# On-demand virus scanning — the engine behind Hemera Scan (WIP-654).` |
| `iso-builder/packages.x86_64:850` | `# TRK-3658 · timeshift comes from [extra], NOT from the AUR.` |
| `iso-builder/packages.x86_64:861` | `# TRK-3658 · ananicy-cpp comes from [extra] too, for the same reason.` |
| `iso-builder/packages.x86_64:929` | `# and it is the helper FOR this stack — retired 2026-08-22 with it, TRK-1257). Store shelf: Recommended lists Steam; virt-manager is a` |
| `iso-builder/packages.x86_64:952` | `# serve any game the Store installs. nyxus-protonup retired 2026-08-22 (TRK-1257).` |
| `iso-builder/profile/airootfs/etc/calamares/modules/displaymanager.conf:5` | `#  rev 2026-08-10 — WIP-253` |
| `iso-builder/profile/airootfs/etc/calamares/modules/fstab.conf:7` | `# ── crypttab options are ARCH's, not Debian's (TRK-1370) ───────────────────` |
| `iso-builder/profile/airootfs/etc/calamares/modules/locale.conf:2` | `# ── the default timezone lives HERE, not in a timezone.conf (WIP-318) ───────` |
| `iso-builder/profile/airootfs/etc/calamares/modules/partition.conf:37` | `# ── The "Encrypt system" checkbox is OFF, by the owner's ruling (WIP-585) ───` |
| `iso-builder/profile/airootfs/etc/calamares/modules/partition.conf:68` | `# ── LUKS2, decided with the wiring (TRK-1370) ───────────────────────────────` |
| `iso-builder/profile/airootfs/etc/calamares/modules/partition.conf:106` | `# ── ONE swap style, not two (WIP-318) ──────────────────────────────────────` |
| `iso-builder/profile/airootfs/etc/calamares/modules/services-systemd.conf:5` | `#  rev 2026-08-10 — WIP-253: this file named 'sddm', a display manager` |
| `iso-builder/profile/airootfs/etc/calamares/modules/users.conf:39` | `# greeter can read which look to wear (TRK-4231). The live user is placed in` |
| `iso-builder/profile/airootfs/etc/nyxus-firstboot.d/03-hardware-initramfs.sh:49` | `#     is still present on live (Calamares removes it on the target, WIP-253),` |
| `iso-builder/profile/airootfs/etc/pam.d/greetd:16` | `#  KEYRING AT LOGIN (CS-1056 / TRK-1210, 2026-08-22). The two pam_gnome_keyring` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-fde-check:18` | `# gets in. Nothing is inferred from what the installer intended (TRK-1373).` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-fde-wire:11` | `#     byte-identical to what it was before FDE existed (TRK-1370).` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hibernate:462` | `# 0 · live USB / archiso (TRK-2995). First so reason() wins with the` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hibernate:545` | `#     (SUP ruling on TRK-1305: no silent impossibility). The live rungs above` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hibernate:684` | `# ── live ISO detector (TRK-2995) — words, not a hidden tile ─────────────` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hwcaps:532` | `# ── TRK-3745 · the thermal one ───────────────────────────────────` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hwcaps:735` | `# TRK-3745 — refuse a bad fan value HERE, before the pkexec re-exec below.` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-hwdetect:42` | `# touches the line 10-nyxus-plymouth.conf owns (plymouth after kms, WIP-618)` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:141` | `# ── Settings portal colour-scheme (CS-1057 / TRK-1211, 2026-08-22) ──────────` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:160` | `# (TRK-1460). A schema too old to have the key just refuses the set.` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:204` | `# ── TRK-4231 · publish the look so the NEXT login screen matches the desktop ─` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:225` | `# ── GPU env, derived from nyxus-gpu-probe (WIP-149, TRK-1348) ───────────────` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:244` | `#     LIBVA (TRK-1348).` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:300` | `: # AMD+NVIDIA: mesa VA-API; PRIME offload already exported (TRK-1348).` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-session-start:313` | `# ── OOM RANKING: raise the session, so the shell can sit below it (WIP-632) ──` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-shell-supervisor:2` | `# NYXUS — the desktop shell supervisor (WIP-632)` |
| `iso-builder/profile/airootfs/usr/local/bin/nyxus-shell-supervisor:103` | `# ── the session guard (WIP-642) ──────────────────────────────────────────────` |
| `iso-builder/profile/pacman.conf:52` | `# ── [nyxus] — the NYXUS Suxyn package channel (TRK-1281) ──────────────────` |
| `kitty/kitty-welcome.conf:6` | `#  ⚠ THIRD COPY OF THE TERMINAL PALETTE (WIP-755). kitty.conf and` |
| `kitty/kitty-welcome.conf:9` | `#  accent.json _terminal (WIP-243) and the blue+yellow contrast fix` |
| `kitty/kitty-welcome.conf:62` | `# alacritty's [colors.selection] (WIP-768).` |
| `kitty/kitty.conf:143` | `# void on this bed is 1.74:1 and the text floor is 4.5:1 (WIP-768).` |
| `libexec/nyxus-update-helper:10` | `#  CS-1053 / TRK-1081, rows TRK-1312/TRK-1313. THE DESIGN RULING HONOURED` |
| `libexec/nyxus-widevine-helper:11` | `# loads). Baking the CDM onto the ISO is redistribution (WIP-500). This is` |
| `machines/alienware/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf:6` | `# order is fixed (integrated GPU before nvidia_*, TRK-1205) and why this` |
| `machines/msi/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf:6` | `# order is fixed (integrated GPU before nvidia_*, TRK-1205) and why this` |
| `opt/nyxus/desktop/nyxus_desktop.py:98` | `# ── WIP-557 · ASK THE SHELL FIRST ─────────────────────────────────────────` |
| `opt/nyxus/desktop/nyxus_desktop.py:247` | `# ── WIP-783 · WHY 'bg_color = "transparent"' NEVER ONCE TOOK EFFECT ───────` |
| `opt/nyxus/desktop/nyxus_desktop.py:433` | `# Gtk.MessageDialog as the only UI (TRK-3188).` |
| `opt/nyxus/desktop/nyxus_desktop.py:1194` | `# so the click is a silent no-op — WIP-660). chmod +x is necessary` |
| `opt/nyxus/desktop/nyxus_desktop.py:1236` | `# no-op for Install Nyxus Suxyn (WIP-660). Unpack, then shlex.` |
| `opt/nyxus/desktop/nyxus_desktop.py:1527` | `# WIP-783 — before any content exists, so there is never a frame of` |
| `opt/nyxus/desktop/nyxus_desktop.py:1758` | `# WIP-39: right-click produced nothing on a booted image and there was` |
| `opt/nyxus/desktop/nyxus_desktop.py:2331` | `# TRK-1510: same pre-flight as bare-desktop right-click. The shell` |
| `opt/nyxus/desktop/nyxus_desktop.py:2333` | `# fallback when it does not answer (WIP-126). Pickers for Open with /` |
| `opt/nyxus/nyxus_account.py:212` | `# ⚠ 2026-08-28, TRK-3273 — like nyxus_backup.py, this app wore nothing` |
| `opt/nyxus/nyxus_account.py:217` | `# ⚠ 2026-09-07, TRK-3874 — AND IT WORE NO IDENTITY AT ALL. TRK-3273 put the` |
| `opt/nyxus/nyxus_account.py:556` | `# ⚠ TRK-3875 — WHEN DID THIS LAST WORK? The app kept no record at` |
| `opt/nyxus/nyxus_account.py:816` | `# ── TRK-3876 · the connection test ─────────────────────────────────` |
| `opt/nyxus/nyxus_app_specs.py:219` | `# trash_retention wired 2026-08-16 (CG, WIP-712). Read in TWO` |
| `opt/nyxus/nyxus_app_specs.py:282` | `# WIP-494: title must equal the .desktop Name= or gate 13uq fails.` |
| `opt/nyxus/nyxus_app_specs.py:439` | `# TRK-3765 — 'live_sky' IS live, and it is this app's first. The` |
| `opt/nyxus/nyxus_app_specs.py:529` | `# WIP-501: default_format wired 2026-08-14 (AY)` |
| `opt/nyxus/nyxus_appkit.py:1272` | `# NEW INVENTION. 'nyxus_media.py''s 'WallBackdrop' (TRK-3823) draws a` |
| `opt/nyxus/nyxus_backup.py:407` | `# ⚠ 2026-08-28, TRK-3273 — THIS APP WORE NOTHING SHARED.` |
| `opt/nyxus/nyxus_backup.py:557` | `* the complete layer list, so nothing is dropped by varying it (TRK-3372).` |
| `opt/nyxus/nyxus_battery.py:529` | `# put something ON the stack without deleting a layer of it (TRK-3372), so the` |
| `opt/nyxus/nyxus_brain.py:402` | `# ⚠ THE THREAD IS SHOWN, NOT ASSUMED (TRK-3801). The resolver is` |
| `opt/nyxus/nyxus_brain.py:488` | `# ⚠ THE WAY OUT OF A THREAD (TRK-3801). The follow-up resolver errs` |
| `opt/nyxus/nyxus_brain.py:838` | `# ⚠ THE SEAM BETWEEN THE TWO HALVES (TRK-3802). A Sentry alert's` |
| `opt/nyxus/nyxus_brain.py:863` | `# Same order Media (TRK-937), Files (TRK-939) and Help settled on.` |
| `opt/nyxus/nyxus_brain_core.py:1346` | `# ── round 2 (TRK-3805) ──────────────────────────────────────────────` |
| `opt/nyxus/nyxus_brain_core.py:1389` | `# ── round 2 (TRK-3805) ──────────────────────────────────────────────` |
| `opt/nyxus/nyxus_brain_core.py:2132` | `# ── TRK-3801: resolve the turn against the thread FIRST ─────────` |
| `opt/nyxus/nyxus_chrome.py:428` | `*  THE BODY OF EVERY SURFACE IS TWO RAMPS, NOT A NUMBER (WIP-470):         *` |
| `opt/nyxus/nyxus_chrome.py:472` | `/* ── CHROME IS SOLID AND IT IS ROSE (unified 2026-08-12, WIP-420) ────────── *` |
| `opt/nyxus/nyxus_chrome.py:507` | `/* WIP-520: damped to the widgets' weight, and kept in step with the` |
| `opt/nyxus/nyxus_chrome.py:509` | `* name must never disagree (gate 13us, WIP-420). */` |
| `opt/nyxus/nyxus_chrome.py:518` | `/* WIP-520: damped, in step with --sidebar-border-color below (gate 13us). */` |
| `opt/nyxus/nyxus_chrome.py:524` | `/* WIP-520: same long vertical line, same damped weight. */` |
| `opt/nyxus/nyxus_chrome.py:540` | `/* WIP-470: was a flat rgba(3, 7, 10, 0.66). A named colour cannot hold a` |
| `opt/nyxus/nyxus_chrome.py:619` | `/* TRK-3000 — libadwaita accent trio is glacier ice, never rose/plum as a` |
| `opt/nyxus/nyxus_chrome.py:723` | `* (TRK-3310) measured what its absence costs: 10.6% of whatever is` |
| `opt/nyxus/nyxus_chrome.py:773` | `* NOT swellTop/Mid/Foot (0.68/0.76/0.82, WIP-259): superseded, read` |
| `opt/nyxus/nyxus_chrome.py:935` | `/* TRK-3145 — first-party only. install_chrome adds .nyxus-app.` |
| `opt/nyxus/nyxus_chrome.py:964` | `/* TRK-3000 — 'headerbar button' is more specific than 'button.primary'.` |
| `opt/nyxus/nyxus_chrome.py:1036` | `* ⚠ 2026-08-28, TRK-3270 — THIS IS THE WIDGET'S FACE NOW, AND IT IS TWO` |
| `opt/nyxus/nyxus_chrome.py:1078` | `/* ── 0 · THE OPAQUE FLOOR · Theme.elevated (TRK-3372) ──────────────── *` |
| `opt/nyxus/nyxus_chrome.py:1081` | `* 'SetSlab.qml' (TRK-3310), which added the floor and made it five. */` |
| `opt/nyxus/nyxus_chrome.py:1301` | `* that the edit had landed (WIP-520). Keep BOTH spellings: the un-hyphenated` |
| `opt/nyxus/nyxus_chrome.py:1326` | `* ⚠ WIP-520 — at the WIDGETS' weight, for the reason spelled out on the` |
| `opt/nyxus/nyxus_chrome.py:1382` | `/* TRK-3003 — ice well: crown glacier[6], lip glacier[0], seam glacier[4]. */` |
| `opt/nyxus/nyxus_chrome.py:1467` | `* 2026-08-22 revert to the 87da09fe bake palette untouched (TRK-1460).` |
| `opt/nyxus/nyxus_chrome.py:1590` | `/* WIP-470: these were hand-tuned flats at 0.92 / 0.96 with a white-at-18%` |
| `opt/nyxus/nyxus_chrome.py:1814` | `*  GALAXY GLASS CONTROLS (2026-08-08, WIP-139) — the owner's "frosted +` |
| `opt/nyxus/nyxus_chrome.py:1923` | `/* The 6px halo is gone (WIP-629): the skel sheets carry no checked` |
| `opt/nyxus/nyxus_chrome.py:1980` | `/* TRK-3000 — Adwaita / first-party primary is glacier ice, never rose.` |
| `opt/nyxus/nyxus_chrome.py:1981` | `* TRK-3366 — and it is the STONE, not a plate: dark derived ground` |
| `opt/nyxus/nyxus_chrome.py:2100` | `/* gold_glow #d8a464 — a point of light, never a gold fill (TRK-3000). */` |
| `opt/nyxus/nyxus_chrome.py:2126` | `/* ── THE CARD SECTION HEADER (TRK-3272) ─────────────────────────────────── *` |
| `opt/nyxus/nyxus_chrome.py:2289` | `# Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.` |
| `opt/nyxus/nyxus_chrome.py:2320` | `# Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.` |
| `opt/nyxus/nyxus_chrome.py:2804` | `# Owner 2026-08-25 / TRK-3069: prior-build leftover. Off means off.` |
| `opt/nyxus/nyxus_clipboard.py:484` | `/* THE KIND FILTER (TRK-3852). A segmented control is a STANDING CHOICE --` |
| `opt/nyxus/nyxus_clipboard.py:780` | `# ── THE KIND FILTER (TRK-3852) ───────────────────────────────` |
| `opt/nyxus/nyxus_doctor.py:806` | `# ── the drift half (TRK-3569) ──────────────────────────────────────` |
| `opt/nyxus/nyxus_doctor.py:816` | `# ── the settings half (TRK-3596) ────────────────────────────────────` |
| `opt/nyxus/nyxus_drop.py:553` | `/* ── A DISABLED CONTROL LOOKED EXACTLY LIKE A LIVE ONE · TRK-3936 ──────` |
| `opt/nyxus/nyxus_drop.py:563` | `* pending it (reported to the material lane, TRK-3936).` |
| `opt/nyxus/nyxus_glass.py:47` | `# ── THE WIDGET MATERIAL (TRK-3270) ────────────────────────────────` |
| `opt/nyxus/nyxus_glass.py:68` | `# ── THE GLASS EDGE, layer 3 of the canonical five (TRK-3372) ──────` |
| `opt/nyxus/nyxus_glass.py:240` | `# By NAME since TRK-3270: these three were typed as literals here and in five` |
| `opt/nyxus/nyxus_glass.py:586` | `* ⚠ 2026-08-28 (TRK-3271): this was the five-stop 'SWEEP_UI' -- azure,` |
| `opt/nyxus/nyxus_glass.py:632` | `* ⚠ TRK-3372: this used to restate the layer list by hand -- wash, ramp,` |
| `opt/nyxus/nyxus_launcher.py:186` | `# That is not hypothetical (WIP-451). install-nyxus.desktop carries` |
| `opt/nyxus/nyxus_launcher.py:806` | `/* TRK-3409 — this well predated the material and broke three rules at` |
| `opt/nyxus/nyxus_netusage.py:374` | `# put something ON the stack without deleting a layer of it (TRK-3372), so the` |
| `opt/nyxus/nyxus_notepad.py:159` | `/* ⚠ 2026-08-28, TRK-3275 — THE BODY IS TWO LAYERS, NOT ONE FILL.` |
| `opt/nyxus/nyxus_palette.py:57` | `# ── THE GLOW RUNGS (WIP-309) ───────────────────────────────────────────────` |
| `opt/nyxus/nyxus_palette.py:104` | `# ⚠ THIS BLOCK REPLACED A SINGLE FOUR-ALPHA LADDER on 2026-08-17 (WIP-845).` |
| `opt/nyxus/nyxus_palette.py:214` | `# ── THE WIDGET MATERIAL (2026-08-28, TRK-3270) ──────────────────────────────` |
| `opt/nyxus/nyxus_palette.py:270` | `# ══ THE GLASS EDGE, TRANSCRIBED (TRK-3372) ══════════════════════════════════` |
| `opt/nyxus/nyxus_palette.py:867` | `# The two edge ladders, exported 2026-08-17 (WIP-845) so a sheet that` |
| `opt/nyxus/nyxus_palette.py:914` | `# The widget material (TRK-3270) -- the two layers, the ladder it is` |
| `opt/nyxus/nyxus_palette.py:1068` | `# TRK-3752, 2026-09-06 — NYXUS Brain, the local assistant.` |
| `opt/nyxus/nyxus_parental.py:157` | `* layer stack and leaves a flat slab (TRK-2982). */` |
| `opt/nyxus/nyxus_powermenu.py:149` | `# Media learned this on TRK-937. Do not paint the window widget (WIP-470):` |
| `opt/nyxus/nyxus_screensaver.py:94` | `# ── WIP-122 · this build's material, not the forked build's brand ─────────` |
| `opt/nyxus/nyxus_screensaver.py:361` | `# 'screensaver pops and vanishes' fault the owner already reported (WIP-157):` |
| `opt/nyxus/nyxus_settings_kit.py:120` | `# ── the widget face (TRK-3371) ──────────────────────────────────────────` |
| `opt/nyxus/nyxus_settings_kit.py:383` | `/* ══ THE SETTINGS DETAIL PASS (TRK-3927) ════════════════════════════` |
| `opt/nyxus/nyxus_settings_kit.py:786` | `# two rings on one card is the double-divider defect (WIP-520)` |
| `opt/nyxus/nyxus_stickies.py:1319` | `/* ⚠ 2026-08-28, TRK-3275 — THE BODY IS TWO LAYERS, NOT ONE FILL.` |
| `opt/nyxus/nyxus_swirl_preview.py:61` | `# ── the four ruled layers (WIP-619) ──────────────────────────────────────` |
| `opt/nyxus/nyxus_sysmon_gtk.py:59` | `# ── DEPTH — TRK-3749 / TRK-3750 ─────────────────────────────────` |
| `opt/nyxus/nyxus_sysmon_gtk.py:67` | `# ⚠ RULE 4 (TRK-3750) — COLOUR MEANS SOMETHING. A card at 11% and a card at` |
| `opt/nyxus/nyxus_sysmon_gtk.py:108` | `# ⚠ RULE 6 (TRK-3750) — PAIRED OPPOSITES ARE NOT THE SAME COLOUR. Owner,` |
| `opt/nyxus/nyxus_sysmon_gtk.py:131` | `#             not to copy the recipe (TRK-3275/TRK-3371).` |
| `opt/nyxus/nyxus_sysmon_gtk.py:931` | `# Ice instrument — Sysmon's one signature object (TRK-950 / TRK-958)` |
| `opt/nyxus/nyxus_sysmon_gtk.py:1247` | `/* ⚠ RULE 0 (TRK-3749) — THE FOUR HERO CARDS WEAR THE WIDGET FACE.` |
| `opt/nyxus/nyxus_sysmon_gtk.py:1448` | `# scrollbar allocation (TA: height −19, TRK-974).` |
| `opt/nyxus/nyxus_sysmon_gtk.py:1667` | `# TRK-3760 — the owner's SECOND reference image, and this is the card` |
| `opt/nyxus/nyxus_updater.py:59` | `# TRK-3872 — the "last checked" record. Cache, not config: it is derived` |
| `opt/nyxus/nyxus_updater.py:253` | `# ── TRK-3873 · WHAT AM I ABOUT TO DOWNLOAD? ─────────────────────────────────` |
| `opt/nyxus/nyxus_updater.py:466` | `# ⚠ 2026-09-07, TRK-3871 — THIS APP WORE THE WRONG FAMILY'S COLOUR.` |
| `opt/nyxus/nyxus_updater.py:713` | `/* THE STONE (accent.json _stone_2026_08_28, TRK-3366): dark derived` |
| `opt/nyxus/nyxus_updater.py:870` | `# ⚠ THE BLANK-WINDOW BUG, fixed here. TRK-3870: this used to call` |
| `opt/nyxus/nyxus_wallpaper_studio.py:44` | `# ── WIP-650 — the named-card gallery, from the ONE Settings kit ──────────` |
| `opt/nyxus/nyxus_wallpaper_studio.py:70` | `# Host /usr/share/backgrounds/nyxus is often the leftover NYXUS set (TRK-915).` |
| `opt/nyxus/nyxus_wallpaper_studio.py:75` | `# WIP-566 — WALLS_ROOT ships system art that is NOT a user-selectable` |
| `opt/nyxus/nyxus_wallpaper_studio.py:123` | `# WIP-555 — the shell's settings.json, NOT this app's own wallpaper.json.` |
| `opt/nyxus/nyxus_wallpaper_studio.py:514` | `# WIP-650: the kit's own sheet (PRIORITY_USER + 3, every selector` |
| `opt/nyxus/nyxus_wallpaper_studio.py:606` | `# WIP-650: the kit's ONE grid (homogeneous, GRID_GAP, no FlowBox` |
| `opt/nyxus/nyxus_wallpaper_studio.py:671` | `# WIP-555 — REACH. A shader sky (shell.qml's 'voyageSky') sits on` |
| `opt/nyxus/nyxus_wallpaper_studio.py:833` | `# WIP-650: numbered named cards — bold display name from` |
| `opt/nyxus/nyxus_wallpaper_studio.py:1023` | `# WIP-555 — Apply is the whole point of this window; make sure it` |
| `opt/nyxus/nyxus_welcome.py:31` | `#  (TRK-3067 / TRK-3048 / TRK-3056). VOID undercoat so wallpaper cannot` |
| `opt/nyxus/nyxus_welcome.py:32` | `#  read through (WIP-581). No 6+3 ice-white Crown/Lip/Sheen. Everyday` |
| `opt/nyxus/nyxus_welcome.py:33` | `#  ON/focus/selected is still glacier[5] / glacier[3] (TRK-1460). Small` |
| `opt/nyxus/nyxus_welcome.py:249` | `# THE THREE ON-STATE ROLES, on the bake's ladder (2026-08-22, TRK-1460).` |
| `opt/nyxus/nyxus_welcome.py:261` | `# accent.json — never a handwritten teal, never a fill (TRK-3067).` |
| `opt/nyxus/nyxus_welcome.py:287` | `# Featured stills the wizard offers as a first-run preview (TRK-2984).` |
| `opt/nyxus/nyxus_welcome.py:472` | `# so ON and hover are the same rung here (TRK-1460). Do not mix magma or` |
| `opt/nyxus/nyxus_welcome.py:477` | `* (WIP-581). TRK-3067: this is Start's dark glass, not the TRK-2982 ice` |
| `opt/nyxus/nyxus_welcome.py:480` | `* a flat void slab (TRK-2982). One 2px glacier[4] hairline is GlassEdge` |
| `opt/nyxus/nyxus_welcome.py:805` | `/* ── translation table (WIP-677) ───────────────────────────────────` |
| `opt/nyxus/nyxus_welcome.py:1106` | `# 2026-11-20). Same rule as helper_call (TRK-3068): never raise a prompt` |
| `opt/nyxus/nyxus_welcome.py:1226` | `# the nested harness (TRK-2983 / TRK-2985).` |
| `opt/nyxus/nyxus_welcome.py:1355` | `# Hello face — Welcome's one signature object (TRK-929 / TRK-958 / TRK-3067)` |
| `opt/nyxus/nyxus_welcome.py:1584` | `# when the helper cannot run (TRK-3068). clock_24h is what the` |
| `opt/nyxus/nyxus_welcome.py:1648` | `# WIP-649: escape-aware split — a colon INSIDE an SSID is` |
| `opt/nyxus/nyxus_welcome.py:1704` | `# (TRK-2985): is-active dropped, _reclaim_focus present()/fullscreen()` |
| `opt/nyxus/nyxus_welcome.py:1906` | `# Hero is wallpaper.conf (TRK-1751 / TRK-2984), not retired magma-dusk.` |
| `opt/nyxus/nyxus_welcome.py:2120` | `# 1) Wallpaper — same setter Settings uses (full path, WIP-839).` |
| `opt/nyxus/nyxus_welcome.py:2124` | `# Same as Settings ▸ Background apply (WIP-555): a sky sits` |
| `opt/nyxus/nyxus_welcome.py:2252` | `# TRK-3564 — the third swirl setting. It already shipped (Settings ▸` |
| `opt/nyxus/nyxus_welcome.py:2291` | `# ── NO BAR IS DRAWN HERE (TRK-3563) ────────────────────────────` |
| `opt/nyxus/nyxus_welcome.py:2386` | `# TRK-3564: the same read-back-from-the-widget shape as the paint` |
| `opt/nyxus/nyxus_welcome.py:2836` | `# WIP-653: write only DEVIATIONS from the installed baseline.` |
| `opt/nyxus/nyxus_welcome.py:3403` | `# Return / KP_Enter advances when the page is ready (TRK-2983).` |
| `opt/nyxus/nyxus_welcome.py:3431` | `# ── WIP-327 — focus-reclaim watchdog ────────────────────────────` |
| `opt/nyxus/nyxus_welcome.py:3598` | `# over VOID, not a HUD override (TRK-2982).` |
| `opt/nyxus/nyxus_welcome.py:3664` | `# inside commit, so the pre-check would still advance (TRK-2985).` |
| `opt/nyxus/nyxus_welcome.py:3709` | `# TRK-3251: ask for real fullscreen ONCE, after the toplevel is` |
| `qt5ct/qss/nyxus-galaxy.qss:6` | `*  the qt5ct/qt6ct colour scheme (WIP-350) — Qt and GTK now agree on the` |
| `qt5ct/qss/nyxus-galaxy.qss:23` | `*  can read. Kvantum stays owed and is honest about being owed (WIP-343).` |
| `qt5ct/qss/nyxus-galaxy.qss:96` | `/* TRK-3685: r4 was "half of 8, fully rounded" — a capsule. The grip is a` |
| `qt5ct/qss/nyxus-magma.qss:8` | `*  the qt5ct/qt6ct colour scheme (WIP-350) — Qt and GTK now agree on the` |
| `qt5ct/qss/nyxus-magma.qss:25` | `*  can read. Kvantum stays owed and is honest about being owed (WIP-343).` |
| `qt5ct/qss/nyxus-magma.qss:98` | `/* TRK-3685: r4 was "half of 8, fully rounded" — a capsule. The grip is a` |
| `qt6ct/qss/nyxus-galaxy.qss:6` | `*  the qt5ct/qt6ct colour scheme (WIP-350) — Qt and GTK now agree on the` |
| `qt6ct/qss/nyxus-galaxy.qss:23` | `*  can read. Kvantum stays owed and is honest about being owed (WIP-343).` |
| `qt6ct/qss/nyxus-galaxy.qss:96` | `/* TRK-3685: r4 was "half of 8, fully rounded" — a capsule. The grip is a` |
| `qt6ct/qss/nyxus-magma.qss:8` | `*  the qt5ct/qt6ct colour scheme (WIP-350) — Qt and GTK now agree on the` |
| `qt6ct/qss/nyxus-magma.qss:25` | `*  can read. Kvantum stays owed and is honest about being owed (WIP-343).` |
| `qt6ct/qss/nyxus-magma.qss:98` | `/* TRK-3685: r4 was "half of 8, fully rounded" — a capsule. The grip is a` |
| `quickshell/ArcadeLibrary.qml:4` | `// Pulled out of ArcadeWheel.qml when the rack layout arrived (TRK-4219). Two` |
| `quickshell/ArcadeLibrary.qml:63` | `// TRK-4218: the per-machine neon above stays the owner's Blast brief, but` |
| `quickshell/ArcadeRack.qml:36` | `// TRK-4218: shell.log/checklist found the arcade room frozen in ICE` |
| `quickshell/Bar.qml:141` | `// TRK-4125 — s4 (8) -> 6. The bar bottom is the screen bottom, so every` |
| `quickshell/Bar.qml:251` | `// ══ THE FLIP · TRK-3698 ═════════════════════════════════════════════` |
| `quickshell/Bar.qml:279` | `// TRK-3711 — and 'Prefs.barSpectrum' is FIRST in the AND on purpose:` |
| `quickshell/Bar.qml:286` | `// ══ THE HYSTERESIS · TRK-3714 ═══════════════════════════════════════` |
| `quickshell/Bar.qml:374` | `// TRK-3085 · Owner 00:39: move on. Opaque Line + black wash was a` |
| `quickshell/Bar.qml:464` | `// ── the paint's ground (WIP-265) ─────────────────────────────────` |
| `quickshell/Bar.qml:492` | `// z 2 so icons still take the click. Not a veil (WIP-783).` |
| `quickshell/Bar.qml:501` | `// ⚠ TRK-3814 — THE PAINT IS NOT SUPPRESSED HERE, AND THE REASON IS` |
| `quickshell/Bar.qml:512` | `// 'visible: false' since TRK-3085: the comment below says it — the` |
| `quickshell/Bar.qml:544` | `// TRK-3085 · Owner 00:44: paint draws on BarSeam (under this glass).` |
| `quickshell/Bar.qml:552` | `// THE HORIZON NEVER SLEEPS (WIP-265). With 'interactive: false' the` |
| `quickshell/Bar.qml:559` | `// TRK-3086 · Owner F1 23:16: bar swirls aren't there. Look-seat` |
| `quickshell/Bar.qml:711` | `// 0.90 -> 1.20 (WIP-265): the bar is 'interactive: false', so its` |
| `quickshell/Bar.qml:813` | `// TRK-3813 — stays flat, because the CHROME stays flat. Its own comment` |
| `quickshell/Bar.qml:1034` | `// TRK-3813 — stays flat for the reason its own comment gives: a pool is` |
| `quickshell/Bar.qml:1240` | `// ══ FRONT FACE · plate 3 of 3 — THE CHROME (TRK-3698) ═══════════` |
| `quickshell/Bar.qml:1248` | `// ══ TRK-3813 · THE CHROME DOES NOT TURN AWAY ANY MORE ══════════════` |
| `quickshell/Bar.qml:1438` | `// TRK-3557 — s7 -> s9. The left half of the bar was looser than the right:` |
| `quickshell/Bar.qml:1503` | `// TRK-4215 — still that rule, still horizontal position; only` |
| `quickshell/Bar.qml:1578` | `// ── TRK-4125 · ONE CONTACT LINE FOR THE WHOLE BAR ──` |
| `quickshell/Bar.qml:1690` | `// ── TRK-4124 · the fall is the STONE, not the file ──` |
| `quickshell/Bar.qml:2804` | `// TRK-3370 — the dial plate wears the widgets' CURRENT stack` |
| `quickshell/Bar.qml:2903` | `// (TRK-968). sweep0 '#0aa2d6' is leftover teal, not a button.` |
| `quickshell/Bar.qml:3004` | `// ══ TRK-3778 · THE z IS BACK AT zChrome, AND WHY IT SHOULD BE ═══════` |
| `quickshell/Bar.qml:3037` | `// ⚠ TRK-3813 · AND NOW IT IS zPaint AFTER ALL — FOR A THIRD REASON ══` |
| `quickshell/Bar.qml:3102` | `//  RIGHT-CLICK · WIP-126` |
| `quickshell/Bar.qml:3209` | `// TRK-3435 — shipped-first PATH through 'env', so argv never crosses a` |
| `quickshell/Bar.qml:3315` | `// ── TRK-3817 · THE TAPE ─────────────────────────────` |
| `quickshell/Bar.qml:3459` | `// (WIP-135). The bar is anchored left+right+bottom with no margins,` |
| `quickshell/BarSeam.qml:3` | `// TRK-3085 · Owner 00:44: keep the glass (stars through the Shelf) AND` |
| `quickshell/BarSeam.qml:219` | `// TRK-4214: shell.log's BarSeam loops pointed at the shell.qml delegate` |
| `quickshell/BarSeam.qml:230` | `// TRK-3485 — true restores the opaque floor, i.e. the pre-08-30 bar.` |
| `quickshell/BarSeam.qml:255` | `// TRK-3488 — the in-window sky the sheet refracts.` |
| `quickshell/BarSeam.qml:258` | `// ── TRK-3703 · THE POWER MENU IS THE REFERENCE NOW · owner 2026-09-01 ──` |
| `quickshell/BarSeam.qml:301` | `// TRK-3704b · TRUE, and it is the owner's ruling after seeing both on his` |
| `quickshell/BarSeam.qml:319` | `// ── TRK-4177 · THE START MENU IS THE REFERENCE NOW · owner request ────` |
| `quickshell/BarSeam.qml:351` | `// stack, TRK-3372). So the plate under the paint is now that stack,` |
| `quickshell/BarSeam.qml:377` | `// ── TRK-3485 · THE FLOOR COMES OFF · owner 2026-08-30 ────────────────` |
| `quickshell/BarSeam.qml:445` | `// ── TRK-3488 · THE SKY, IN THE WINDOW, SO IT CAN BE BENT ─────────────` |
| `quickshell/BarSeam.qml:628` | `// TRK-3417 — 1.0, the widgets' own value, not 0.55.` |
| `quickshell/BarSeam.qml:897` | `// ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────` |
| `quickshell/BarSeam.qml:937` | `// TRK-3488 — the tint comes down. At 0.38 it was a broad glacier` |
| `quickshell/BarSeam.qml:970` | `// TRK-3488 — the sheet bends the real starfield behind it, with the` |
| `quickshell/BarSeam.qml:974` | `// does not read" (TRK-3482) was measured when there was NOTHING` |
| `quickshell/BarSeam.qml:1056` | `// ⚠ TRK-3498 — WAS 0 (follow the panel, i.e. 144 Hz here). TRK-3473` |
| `quickshell/BarSeam.qml:1075` | `// TRK-3703 — gated. Off the pin, this follows 'Prefs.swirlMode'` |
| `quickshell/BarSeam.qml:1085` | `// ── TRK-3478 · owner 2026-08-30, looking at the deployed bar ─────` |
| `quickshell/BarSeam.qml:1128` | `// ── TRK-3496 · THE BEAT HAS TO BE SEEN, NOT COMPUTED ─────────────` |
| `quickshell/BarSeam.qml:1141` | `// TRK-3703 — gated. -1 is 'Swirl''s own "use the ladder" sentinel,` |
| `quickshell/BarSeam.qml:1149` | `// TRK-3703 — 1.35 is 'Swirl''s default and therefore what the power` |
| `quickshell/BarSeam.qml:1154` | `// TRK-3703 — the power menu runs 0.62 (TRK-3669, the value the owner` |
| `quickshell/BarSeam.qml:1202` | `// ── TRK-3395 · THE DISPLAY STAGE, NOT THE RAMP · owner 2026-08-28 ──` |
| `quickshell/BarSeam.qml:1241` | `// ── TRK-3703 · THE DISPLAY STAGE, PORTED ────────────────` |
| `quickshell/BarSeam.qml:1308` | `// ── TRK-3396 · THE TOP EDGE FADES · owner 2026-08-28 ────────────` |
| `quickshell/BarSeam.qml:1358` | `// TRK-3484 — the stirrers sweep at constant speed instead of` |
| `quickshell/BarSeam.qml:1362` | `// ── TRK-3493 · owner 2026-08-31: "different motion ... like swirls" ──` |
| `quickshell/BarSeam.qml:1407` | `shadowFlowLine: 38 * (1.0 + 1.45 * Beat.kick)        // TRK-3466: the thin glow filament riding` |
| `quickshell/BarSeam.qml:1409` | `// ── TRK-3476 · the SECOND contour · owner 2026-08-30 ────────────` |
| `quickshell/BarSeam.qml:1475` | `// TRK-3478 — the wash on paint-free ground, down from TRK-3475's` |
| `quickshell/BarSeam.qml:1491` | `// ── TRK-3494 · owner 2026-08-31 ──────────────────────────────────` |
| `quickshell/BarSeam.qml:1507` | `// ── TRK-3495 · the bar becomes a liquid spectrum ─────────────────` |
| `quickshell/BarSeam.qml:1535` | `// ── TRK-3497 · owner 2026-08-31 ──────────────────────────────────` |
| `quickshell/BarSpectrum.qml:121` | `// ── TRK-4206 · THE JITTER, FOUND AND HELD ──────────────────────────────` |
| `quickshell/BarSpectrum.qml:157` | `// ── TRK-4209 · IT MUST WORK AT HIS LISTENING VOLUME ────────────────────` |
| `quickshell/BarSpectrum.qml:197` | `// ── TRK-4209 · AUTO-GAIN ────────────────────────────────` |
| `quickshell/BarSpectrum.qml:226` | `// TRK-4210: this is the jitter. The owner described it as the meter` |
| `quickshell/BarSpectrum.qml:274` | `// ── TRK-4209 · COLUMN PITCH, SOLVED OFF THE OWNER'S REFERENCE ──────` |
| `quickshell/BarSpectrum.qml:294` | `// ── TRK-4212 · BACK TO HAIRLINES, FOR THE SOUNDWAVE ────────────────` |
| `quickshell/BarSpectrum.qml:473` | `// ── TRK-4209 · THE RELEASE. "it flash to quick when its going to the` |
| `quickshell/BarSpectrum.qml:494` | `// TRK-4211: 0.14 -> 0.075. Measured on the live bar after 4209 shipped:` |
| `quickshell/BarSpectrum.qml:505` | `// ── TRK-4211 · THE METER IS LOGARITHMIC NOW ────────────────────────` |
| `quickshell/BarSpectrum.qml:714` | `// off the ramp is invented (rule 8; periwinkle stays out, TRK-1750).` |
| `quickshell/BarSpectrum.qml:808` | `//                                      TRK-3741, deleted TRK-3810` |
| `quickshell/BarSpectrum.qml:863` | `// ── TRK-4202 · THE GAP NARROWED, 0.26 → 0.18 ────────────────────` |
| `quickshell/BarSpectrum.qml:893` | `// TRK-4212: 0.08 -> 0.34. The block look wanted columns` |
| `quickshell/BarSpectrum.qml:912` | `// ── the LED cell and the reflection · TRK-3778 ──────────────────` |
| `quickshell/BarSpectrum.qml:921` | `// TRK-4212: x is 0, not Theme.spectrumCellPx. Zero is the sentinel` |
| `quickshell/BarSpectrum.qml:962` | `//                                      TRK-3741, made denser TRK-3811` |
| `quickshell/BarSpectrum.qml:976` | `// into a scratcher (TRK-3810) costs the notes nothing and they needed no` |
| `quickshell/BarSpectrum.qml:1459` | `// Words keep a copy under the phrase (TRK-3828). Notes only` |
| `quickshell/BatteryWatch.qml:94` | `// TRK-3190: one door. Critical still force-breaks Quiet (GAP-933).` |
| `quickshell/Beat.qml:33` | `// ── TRK-3495 · the FULL visual spectrum ─────────────────────────────` |
| `quickshell/Beat.qml:49` | `// ── TRK-3697 · THE SPECTRUM, for a graph rather than a caricature ──` |
| `quickshell/Beat.qml:132` | `// TRK-4176, 2026-09-15. Was 0.038 (~420 ms to zero) and the rim did not` |
| `quickshell/Beat.qml:587` | `// TRK-3661: measured, with the room silent and the player paused, the` |
| `quickshell/BorderPulse.qml:48` | `// ── WIP-777 · 2026-08-17 — THE FLOOR, AND A DRIFT THIS EXPOSED ─────────` |
| `quickshell/BorderPulse.qml:103` | `// ══ TRK-4173 · the look-aware rim · 2026-09-15 ════════════════════════` |
| `quickshell/BorderPulse.qml:155` | `// ── STRIKE COLOUR · why magma goes WHITE-HOT · TRK-4176 ──────────────` |
| `quickshell/BorderPulse.qml:212` | `// TRK-4176: 120 ms cannot render a beat. After the decay fix a strike` |
| `quickshell/BorderPulse.qml:510` | `// TRK-4176: the beat terms were k*0.55 on range and k*1.30 on alpha.` |
| `quickshell/BorderPulse.qml:532` | `// WIP-779: this line forced 3 while 'nyxus-hyprland-general.conf'` |
| `quickshell/BorderPulse.qml:553` | `// TRK-4175, 2026-09-15: 1 px went too far the other way. The` |
| `quickshell/Bus.qml:82` | `// ── WIP-101 · a glyph opens ITS OWN subject ──────────────────────────` |
| `quickshell/Bus.qml:144` | `// ── the clock surface (WIP-103) ──────────────────────────────────────` |
| `quickshell/Bus.qml:291` | `// ── the emoji & symbol picker (WIP-704) ──────────────────────────────` |
| `quickshell/Bus.qml:459` | `// TRK-4143 — Brain is the one app in the roster whose engine does not` |
| `quickshell/Bus.qml:511` | `// 08-14 (WIP-599) routed every click through 'nyxus-settings'. On tty1` |
| `quickshell/CellSpark.qml:6` | `// (TRK-3275/TRK-3371) is the recorded cost of letting a material exist in two` |
| `quickshell/Condition.qml:466` | `// reasoning AppCard's meter carries (TRK-4149).` |
| `quickshell/ContextMenu.qml:40` | `// ── WIP-557 · AND WHY THE DESKTOP'S RIGHT-CLICK NOW COMES IN HERE ──────` |
| `quickshell/ContextMenu.qml:343` | `// ══ WIP-557 · THE DESKTOP'S RIGHT-CLICK ═════════════════════` |
| `quickshell/ContextMenu.qml:496` | `// Bus.openSettings is the one choke point (WIP-599 / TRK-923).` |
| `quickshell/ContextMenu.qml:514` | `// WIP-114: never lock an account with no password. The guard is` |
| `quickshell/ContextMenu.qml:554` | `// TRK-1510 · per-icon right-click. Rows match nyxus-context-menu.sh` |
| `quickshell/ContextMenu.qml:644` | `// trap Bar.qml documents (WIP-135) does not apply here.` |
| `quickshell/ContextMenu.qml:650` | `// TRK-1510 · icon(x, y, path, kind). kind is "image" or anything` |
| `quickshell/CrystalGem.qml:92` | `// TRK-4148 — the resting arm of this was 'Theme.magmaEmber', one` |
| `quickshell/EmojiPicker.qml:1` | `// Nyxus Suxyn — the emoji & symbol picker. WIP-704 · GAP-B7 · GAP-923.` |
| `quickshell/EmojiPicker.qml:107` | `// Ice chrome (TRK-968 / WIP-704). Sweep0 '#0aa2d6' is banned as a fill.` |
| `quickshell/EmojiPicker.qml:283` | `// TRK-3651 — no outer glow at rest; see Pane.qml. The bloomPad margin` |
| `quickshell/EmojiPicker.qml:286` | `// TRK-3370 — the widgets' stack: opaque elevated floor as the Pane's` |
| `quickshell/EmojiPicker.qml:313` | `// TRK-3653 - floating popup pane, same class as ContextMenu.` |
| `quickshell/EmojiPicker.qml:326` | `// TRK-3649 - no resting outer halo. This pane floats over the` |
| `quickshell/EmojiPicker.qml:338` | `// ── 4 · THE SEAM (TRK-3372) ─────────────────────────────────` |
| `quickshell/Floor.qml:11` | `// TRK-4150 — was 'onTv \|\| Prefs.arcadeMode', which meant any screen whose` |
| `quickshell/Floor3D.qml:133` | `// ── audit-0914 · TRK-4121 · the cabinet is not on one machine ────────` |
| `quickshell/Floor3D.qml:164` | `// ── TRK-4218 · why this looked like a cartoon ───────────────────` |
| `quickshell/Floor3D.qml:247` | `// TRK-4218: the key light now casts. Contact shadow under the island` |
| `quickshell/Floor3D.qml:264` | `// TRK-4218: this was NoLighting, so the three point lights above it` |
| `quickshell/FloorCeiling.qml:17` | `// ── TRK-4217 · the ceiling the owner actually asked for ─────────────` |
| `quickshell/FloorHub.qml:16` | `// TRK-4216 — the doors carry a second line now. 'ink' is unchanged and` |
| `quickshell/FloorHub.qml:153` | `// ══ TRK-4216 · the hub was three words in a row ════════════════` |
| `quickshell/Frame.qml:209` | `// ── keeping the geometry true (WIP-117) ──────────────────────────` |
| `quickshell/GlassEdge.qml:67` | `// ── THE BODY · the second thickness (WIP-259) ────────────────────────` |
| `quickshell/GlassEdge.qml:143` | `// WIP-265 — the ground tokens, not the old § THE SWELL BODY ones.` |
| `quickshell/GlassEdge.qml:219` | `// ⚠ TRK-3541 — ONE ShaderEffect, not two Rectangles, and the reason is the` |
| `quickshell/GlassEdgeFine.qml:79` | `// ── THE BODY · the second thickness (WIP-259) ────────────────────────` |
| `quickshell/GlassEdgeFine.qml:166` | `// WIP-265 — the ground tokens, not the old § THE SWELL BODY ones.` |
| `quickshell/GlassEdgeFine.qml:243` | `// ⚠ TRK-3541 — ONE ShaderEffect, not two Rectangles, and the reason is the` |
| `quickshell/GlassMaterial.qml:613` | `// paint the bite outside a rounded corner (WIP-335).` |
| `quickshell/GlassMaterial.qml:666` | `// by the 1 px seam Rectangle below. No ctx.fill. Radii untouched (WIP-348).` |
| `quickshell/GlassTile.qml:106` | `// TRK-4144 — the pip was floating in space beside the icon.` |
| `quickshell/HardwareCaps.qml:59` | `// TRK-3435 — shipped-first PATH, composed in QML and applied through` |
| `quickshell/Headliner.qml:71` | `// TRK-3605 · THE SKY LIVES ON 'Background', NOT 'Bottom'.` |
| `quickshell/Headliner.qml:217` | `// ── TRK-3491 · owner 2026-08-30: "intensify the stars even more" ──` |
| `quickshell/HyprApply.qml:98` | `// TRK-3455: 'display_vrr' was a write-only key — SetPageDisplay applied` |
| `quickshell/Launcher.qml:107` | `// packaged-mpv extra (WIP-460 / TRK-3071): exec is 'nyxus-video' so the` |
| `quickshell/Launcher.qml:112` | `// 2026-08-12, WIP-490 — THE OWNER APPROVED A ROSTER REDUCTION from 20` |
| `quickshell/Launcher.qml:125` | `// TRK-4143 — the roster literal. Read 'allApps' instead; it is this list` |
| `quickshell/Launcher.qml:165` | `// ONE player: nyxus-media (WIP-306 / TRK-931). Audacious is still` |
| `quickshell/Launcher.qml:179` | `// Wallpaper Studio folded 2026-08-12 (WIP-490) — Settings' picker` |
| `quickshell/Launcher.qml:183` | `// WIP-461/WIP-703 — Help. It shipped 2026-08-15 with 23 topics and a` |
| `quickshell/Launcher.qml:197` | `// TRK-3752 — Brain, the local assistant, commissioned by the owner` |
| `quickshell/Launcher.qml:213` | `// WIP-495: Clock returns to the Start Menu. It is the only alarm,` |
| `quickshell/Launcher.qml:218` | `// Updater and Backup folded 2026-08-12 (WIP-490) — Settings ▸` |
| `quickshell/Launcher.qml:238` | `// Clipboard folded 2026-08-12 (WIP-490) — a history you summon.` |
| `quickshell/Launcher.qml:295` | `// TRK-4143 — the roster everything else reads. An entry may declare` |
| `quickshell/Launcher.qml:471` | `// TRK-1578, 2026-08-22 (I18N): the match is on 'exec', NOT on 'name'.` |
| `quickshell/Launcher.qml:629` | `// ── the style switch (WIP-199) ───────────────────────────────────────` |
| `quickshell/Launcher.qml:2191` | `// TRK-1800: the card's left edge lines up with the Sigil, which Bar.qml` |
| `quickshell/Launcher.qml:2199` | `// ── the swell may never be taller than the screen it opens on (WIP-325) ──` |
| `quickshell/Launcher.qml:2221` | `// TRK-1808: Daily is 560, the mockup's height. It was 600, and when the` |
| `quickshell/Launcher.qml:2226` | `// TRK-3364 — Daily grows a right-hand system panel (the owner's 08-28` |
| `quickshell/Launcher.qml:2230` | `// TRK-4145 — the width test used to read 'root.daily && !Theme.lookMagma',` |
| `quickshell/Launcher.qml:2278` | `// WIP-252: the window never unmaps now, so the CLOSED state must be` |
| `quickshell/Launcher.qml:2286` | `// THIS WINDOW NEVER UNMAPS (WIP-252). Every crash report in the cache` |
| `quickshell/Launcher.qml:2391` | `// TRK-4210 · SetPageAccess promised the nameplate would hold` |
| `quickshell/LinkWatch.qml:26` | `// ── TRK-4135 · the wire ──────────────────────────────────────────` |
| `quickshell/LinkWatch.qml:78` | `// TRK-4135 — the wire. Same three-part shape as Bluetooth above: a` |
| `quickshell/LinkWatch.qml:346` | `// TRK-4135 — a cable bounces: NetworkManager takes a device down,` |
| `quickshell/LiveWall.qml:57` | `// His picture, at the path an INSTALLED system has it. TRK-3493: this` |
| `quickshell/MediaCrest.qml:12` | `// ── 2026-08-22, TRK-2600: the card used to VANISH while audio played ─────` |
| `quickshell/MediaCrest.qml:134` | `// TRK-3435 — shipped-first PATH through 'env', so argv never crosses a` |
| `quickshell/MediaCrest.qml:224` | `// TRK-3082: same sky-under-glass as Clock / WidgetChip. This card` |
| `quickshell/MediaCrest.qml:266` | `// TRK-4196: was three hardcoded COLD rgba literals, the only` |
| `quickshell/MediaCrest.qml:282` | `// (WIP-259 / WIP-265). Edging matches Clock / WidgetChip.` |
| `quickshell/MediaCrest.qml:295` | `// ── 4 · THE SEAM (TRK-3372) ─────────────────────────────────────` |
| `quickshell/MediaCrest.qml:469` | `// he already had the bar lamp (TRK-3830). Two things were` |
| `quickshell/MediaCrest.qml:488` | `// own file AND its heartbeat (TRK-3829): a tape killed by an` |
| `quickshell/MediaCrest.qml:659` | `// TRK-3979 — reconnected. This read 'MediaSource.lyricNote',` |
| `quickshell/MediaSource.qml:437` | `// A PANEL needs three more, and only a panel uses them (TRK-3980):` |
| `quickshell/MediaSource.qml:677` | `src.lyricWhy = "looking";            // TRK-3980, a string only` |
| `quickshell/MediaSource.qml:696` | `// TRK-3435 — shipped-first PATH through 'env', so argv never` |
| `quickshell/MediaSource.qml:715` | `// that draws an empty box for that is the bug (TRK-3980).` |
| `quickshell/MediaSource.qml:747` | `src.lyricWhy = "unreadable";     // TRK-3980, a string only` |
| `quickshell/MeterRow.qml:9` | `// TRK-1808: this was a ROW -- label \| track \| readout -- so two fixed text` |
| `quickshell/MirrorEdge.qml:89` | `// ⚠ TRK-3543 — this WAS four axis-aligned Rectangles (top, bottom, left,` |
| `quickshell/MirrorEdgeFine.qml:112` | `// ⚠ TRK-3543 — this WAS four axis-aligned Rectangles (top, bottom, left,` |
| `quickshell/MonthCalendar.qml:68` | `// the day and whoever embedded it decides. WIP-108: one store, many views.` |
| `quickshell/MonthCalendar.qml:84` | `// ── TRK-2902 · THE GRID IS AS MANY ROWS AS THE MONTH HAS ────────────` |
| `quickshell/MonthCalendar.qml:283` | `// TRK-3057 — teal catch, not glacier[6] ice.` |
| `quickshell/Osd.qml:126` | `// TRK-2912: the window is the card plus its bloom, not a second fixed box` |
| `quickshell/Osd.qml:338` | `// TRK-1321: 'probe'/'get' come from the ONE helper (TRK-980) so this` |
| `quickshell/PaintMood.qml:22` | `//  1. WIP-648 — DYE IS INJECTED PER UNIT TIME, NEVER PER FRAME OR PER EVENT.` |
| `quickshell/PaintMood.qml:154` | `//     but they STOP it ('Swirl._saving', WIP-339). A colour that also said` |
| `quickshell/Pane.qml:34` | `// ── THE OUTER BLOOM AT REST (TRK-3651) ───────────────────────────` |
| `quickshell/Pane.qml:92` | `// ── the rim as a STATE CUE (TRK-3546) ────────────────────────────` |
| `quickshell/Pane.qml:211` | `// SwirlChip.qml's inner Pane at load (TRK-3083) and the whole` |
| `quickshell/PaneFine.qml:46` | `// ── THE OUTER BLOOM AT REST (TRK-3651) ───────────────────────────` |
| `quickshell/PaneFine.qml:104` | `// ── the rim as a STATE CUE (TRK-3546) ────────────────────────────` |
| `quickshell/PaneFine.qml:223` | `// SwirlChip.qml's inner Pane at load (TRK-3083) and the whole` |
| `quickshell/Perf.qml:31` | `// nyxus-smoke-probe (TRK-1270) and the Health page (TRK-1233, CR) do.` |
| `quickshell/PointerTrail.qml:12` | `// TRK-1221: reduced motion = no trail. The Overlay stays mapped but paints` |
| `quickshell/PowerMenu.qml:129` | `// TRK-1301 / TRK-1600, superseded 2026-11-28 by the owner's "no disabled` |
| `quickshell/PowerMenu.qml:224` | `// -- hibernate availability (TRK-1301) ----------------------------` |
| `quickshell/PowerMenu.qml:440` | `// ── TRK-3720 · MATCH THE BOTTOM BAR ──────────────────────` |
| `quickshell/PowerMenu.qml:464` | `// TRK-4177 · false now, owner request. The reference moved` |
| `quickshell/PowerMenu.qml:491` | `// TRK-3669 · 1.75 -> 1.15. The owner's note on the first ice` |
| `quickshell/PowerMenu.qml:502` | `// TRK-3669 · 0.9 -> 0.62. Exposure fixed the STRUCTURE (the` |
| `quickshell/PowerMenu.qml:643` | `// TRK-3370 — the widgets' stack (opaque elevated floor as` |
| `quickshell/PowerMenu.qml:686` | `// TRK-3629 · quieted with the Start menu and the side panel.` |
| `quickshell/PowerMenu.qml:696` | `// Deliberately NO body (WIP-259). These five tiles are` |
| `quickshell/Prefs.qml:31` | `// TRK-3711 · the bar's music visualiser. Its OWN key, on the owner's` |
| `quickshell/Prefs.qml:45` | `// TRK-3812 · SYNCED LYRICS, and the ONLY thing in this shell that can put` |
| `quickshell/Prefs.qml:56` | `// TRK-3817 · the tape. See the adapter block below for why armed-ness is` |
| `quickshell/Prefs.qml:83` | `// TRK-4231 · NYXUS_LOOK is the GREETER lane and nothing else sets it.` |
| `quickshell/Prefs.qml:127` | `// TRK-4212 · a second full 197-SVG icon set would be guesswork and churn.` |
| `quickshell/Prefs.qml:209` | `// (TRK-3070): Settings and the wizard no longer offer it; default` |
| `quickshell/Prefs.qml:219` | `// ── interface sounds (TRK-3005 / TRK-1087) ──────────────────────────` |
| `quickshell/Prefs.qml:230` | `// TRK-1087 — per-event mute. Off means Sys.playSound returns.` |
| `quickshell/Prefs.qml:321` | `// ⚠ TRK-3744 — THE UNSET SCENE IS THEME-DEPENDENT, AND IT HAS TO BE` |
| `quickshell/Prefs.qml:366` | `// WIP-700 — does the paint say anything about the MACHINE? Warmer as the` |
| `quickshell/Prefs.qml:372` | `// forever ships switched off" instinct (WIP-132), and the exception is` |
| `quickshell/Prefs.qml:385` | `// ── WIP-880 · which MATERIAL the paint is made of ────────────────────` |
| `quickshell/Prefs.qml:414` | `// Settings ▸ Appearance ▸ Living paint writes this (WIP-881).` |
| `quickshell/Prefs.qml:446` | `// ── starlight (Starlight.qml; the RR headliner — WIP-204) ──────────` |
| `quickshell/Prefs.qml:468` | `// ── TRK-3728 · THE ONE TIME FORMAT, BECAUSE "h:mm" IS NOT 12-HOUR ──────` |
| `quickshell/Prefs.qml:541` | `// > Accessibility key (0.85-1.40, one fact one spelling, WIP-108), held to` |
| `quickshell/Prefs.qml:549` | `// TRK-4210 · Settings ▸ Fonts had been telling GTK/Qt/fontconfig only.` |
| `quickshell/Prefs.qml:569` | `// Master on. TRK-2994: Clock / Vitals / Sticky / Calendar / Weather` |
| `quickshell/Prefs.qml:762` | `// LIVE since WIP-199: Launcher.qml branches on this. "daily" is the` |
| `quickshell/Prefs.qml:768` | `// TRK-4150 — gate for THE FLOOR, the ten-foot browser that claims an` |
| `quickshell/Prefs.qml:807` | `// ── desktop ground source (WIP-555) ─────────────────────────────────` |
| `quickshell/Prefs.qml:873` | `// why a 'url' here would make the empty branch unreachable (TRK-3607).` |
| `quickshell/Prefs.qml:958` | `// TRK-3812 — synced lyrics. FALSE is the shipped consent; see` |
| `quickshell/Prefs.qml:961` | `// TRK-4217 · 'swirl_layer' is NOT declared here any more, and that` |
| `quickshell/Prefs.qml:992` | `// Retired (TRK-3070): always off for users. Key kept so` |
| `quickshell/Prefs.qml:997` | `// ── TRK-3817 · THE TAPE's OPTIONS ────────────────────────────` |
| `quickshell/Prefs.qml:1023` | `// TRK-3005 — shell UI sounds, not media sink volume.` |
| `quickshell/Prefs.qml:1030` | `// TRK-4133 — left \| center \| right. See Prefs.osdPosition.` |
| `quickshell/Prefs.qml:1032` | `// TRK-1700 — THE ROOMS ship ON: this is the owner's headline ask` |
| `quickshell/Prefs.qml:1077` | `// unexplained lock crash (TRK-2948). Samplers are now always` |
| `quickshell/Prefs.qml:1117` | `// shell in different states (TRK-3744).` |
| `quickshell/Prefs.qml:1126` | `// WIP-880 — "paint" is the shipped material and the default does` |
| `quickshell/Prefs.qml:1182` | `// TRK-3231: the note is the third card of the RIGHT column now` |
| `quickshell/Prefs.qml:1221` | `// TRK-4150 — THE FLOOR is opt-in and ships OFF.` |
| `quickshell/Prefs.qml:1247` | `// ground (WIP-874). "voyage" is the 3D sky pick. "wallpaper"` |
| `quickshell/Prefs.qml:1251` | `// TRK-3646 — the layered wall's PAIR, named by its shared prefix:` |
| `quickshell/Prefs.qml:1257` | `// TRK-4165 — THE NEAR PLATE, AS ITS OWN WORD.` |
| `quickshell/ReactiveEdge.qml:59` | `// TRK-3649 · Does the OUTER halo draw when nothing is happening?` |
| `quickshell/ReactiveEdge.qml:83` | `// WIP-249: QWindow.visible is show(), not a mapped surface. Settle` |
| `quickshell/ReactiveEdge.qml:127` | `// (WIP-230). The smoothed pulse+energy blend is a loudness wash — it` |
| `quickshell/RecordHud.qml:37` | `// TRK-3370 — the widgets' stack: opaque elevated floor as the Pane` |
| `quickshell/RecordHud.qml:58` | `// TRK-3653 - small transient HUD - the chip rung, not the pane rung.` |
| `quickshell/RecordHud.qml:68` | `// TRK-3370: body 0 — the slab stack above already carries the` |
| `quickshell/RecordHud.qml:84` | `// ── 4 · THE SEAM (TRK-3372) ─────────────────────────────────` |
| `quickshell/Reflection.qml:72` | `// ══ "A LITTLE MORE MIRROR" ═════════════════════════ TRK-3828 · 09-07 ══` |
| `quickshell/Reflection.qml:124` | `// ══ MIRRORING A LIVE ITEM ══════════════════════════ TRK-4124 · 09-14 ══` |
| `quickshell/ReminderFace.qml:88` | `// TRK-3370 — the ground is the widgets' own stack (SetSlab: floor +` |
| `quickshell/Reminders.qml:55` | `// wants the time zone to be changeable (WIP-103), which would then` |
| `quickshell/RoomGrid.qml:2` | `// Nyxus Suxyn — THE ROOMS: the grid, drawn once (TRK-1701).` |
| `quickshell/Rooms.qml:2` | `// Nyxus Suxyn — THE ROOMS: the one source of truth (TRK-1700).` |
| `quickshell/Rooms.qml:99` | `// how many windows sit in a room. 'lastIpcObject' does not stream (WIP-117),` |
| `quickshell/Screensaver.qml:216` | `// TRK-4210 · 'power.lock_secs' had a Prefs property and no consumer once` |
| `quickshell/Screensaver.qml:525` | `// TRK-1221: reduced motion holds the sky still — the` |
| `quickshell/ScrollRail.qml:25` | `//  ── TRK-3685 · 2026-09-01 · THE RAIL DID NOT EXIST UNTIL YOU TOUCHED IT ────` |
| `quickshell/ScrollRail.qml:185` | `// TRK-3685 · the grip sits INSIDE the slot, the way SetSwitch's knob sits` |
| `quickshell/ScrollRail.qml:262` | `// TRK-3685 — present at rest, which is the whole change. A dark well plus a` |
| `quickshell/SetAvatar.qml:1` | `// Nyxus Suxyn — the account picture (TRK-4300). The real ~/.face when there` |
| `quickshell/SetButton.qml:43` | `// ── TRK-3645 · THE PAGE NEEDS A PRIMARY ─────────────────────────────` |
| `quickshell/SetButton.qml:128` | `// TRK-3060 — 5 px sheen only: glacier peak toward swirl teal glow.` |
| `quickshell/SetButton.qml:142` | `// TRK-3645 — primary paints only when nothing louder is happening.` |
| `quickshell/SetChoice.qml:45` | `// TRK-3060 — 5 px sheen only: glacier peak toward swirl teal glow.` |
| `quickshell/SetChoice.qml:161` | `// ── TRK-3730 · THE SEGMENTED FORM COULD BE FOCUSED BUT NOT OPERATED ──` |
| `quickshell/SetChoice.qml:195` | `// ── TRK-3645 · THE OUTER FRAME IS GONE ──────────────────────────────` |
| `quickshell/SetChoice.qml:280` | `// TRK-3029 — closed chip was the same empty plate SetButton was:` |
| `quickshell/SetChoice.qml:284` | `// StateEdge, popover crown (TRK-3012), delegates, createObject` |
| `quickshell/SetHubDock.qml:15` | `// ══ IT IS A DRAWER, NOT A LAYER SURFACE (TRK-3224) ═════════════════════════` |
| `quickshell/SetHubDock.qml:40` | `// happened are recorded in 'CHECKLIST.md' (TRK-3219, TRK-3220) rather than` |
| `quickshell/SetHubDock.qml:314` | `// TRK-3223 — the one opaque Settings material. A drawer that slides over` |
| `quickshell/SetHubDock.qml:395` | `// TRK-3431: fUi — Inter Display is` |
| `quickshell/SetHubDock.qml:458` | `// TRK-3461: navigateOnTap stays off (a slab TapHandler fires` |
| `quickshell/SetHubDock.qml:620` | `// TRK-3461: the dead 'onActivated: dock.goto("apps")' is` |
| `quickshell/SetHubDock.qml:965` | `// TRK-3223 — the same opaque material every other Settings surface` |
| `quickshell/SetKeycap.qml:1` | `// Nyxus Suxyn — a keycap / tag pill (TRK-4300): "Ctrl F" in the Settings` |
| `quickshell/SetLink.qml:1` | `// Nyxus Suxyn — an inline text link (TRK-4300): "Manage your account ›",` |
| `quickshell/SetNotifyFlyout.qml:9` | `// ══ IT IS A DRAWER, NOT A LAYER SURFACE (TRK-3224) ═════════════════════════` |
| `quickshell/SetNotifyFlyout.qml:18` | `// Owner ruling TRK-1811 — **one section at a time, the rail is the switcher**` |
| `quickshell/SetNotifyFlyout.qml:81` | `// TRK-3223 — the one opaque Settings material. A drawer that slides over` |
| `quickshell/SetNotifyFlyout.qml:110` | `// TRK-3431: fUi — a 13px strip label is body type, not a` |
| `quickshell/SetNotifyFlyout.qml:197` | `// TRK-3423: 'notify_sound' had zero readers — one key.` |
| `quickshell/SetNotifyFlyout.qml:420` | `// TRK-3223 — the one opaque material, same as every other card.` |
| `quickshell/SetPage.qml:14` | `// ══ TRK-4300 · ONE READABLE COLUMN (owner 2026-11-20, mockup approved) ══` |
| `quickshell/SetPageAbout.qml:241` | `// ── rename (TRK-4300) ───────────────────────────────────────────────` |
| `quickshell/SetPageAbout.qml:296` | `// ── export diagnostics (TRK-4300) ───────────────────────────────────` |
| `quickshell/SetPageAbout.qml:654` | `// TRK-1233: the door to the doctor. About is a report; Health is the` |
| `quickshell/SetPageAbout.qml:681` | `// ══ RENAME (TRK-4300) ══════════════════════════════════════════════` |
| `quickshell/SetPageAbout.qml:737` | `// ══ DIAGNOSTICS (TRK-4300) ═════════════════════════════════════════` |
| `quickshell/SetPageAccess.qml:16` | `//                   fact (WIP-108). Three stops here: 1.0 / 1.15 / 1.3.` |
| `quickshell/SetPageAccess.qml:235` | `// error — a fresh ISO without gsettings-desktop-schemas (TRK-1204)` |
| `quickshell/SetPageAccount.qml:4` | `// need a terminal for (TRK-4300): change password, account picture, other` |
| `quickshell/SetPageAccount.qml:20` | `// TRK-3435: shipped-first PATH, composed in QML and applied via 'env'` |
| `quickshell/SetPageAccount.qml:62` | `// ── TRK-4300 · password, picture, other users ───────────────────────` |
| `quickshell/SetPageAccount.qml:228` | `// ── TRK-4300 · chpasswd ─────────────────────────────────────────────` |
| `quickshell/SetPageAccount.qml:276` | `// ── TRK-4300 · other users ──────────────────────────────────────────` |
| `quickshell/SetPageAccount.qml:453` | `// ── TRK-4300 · account picture → ~/.face ────────────────────────────` |
| `quickshell/SetPageAccount.qml:637` | `// TRK-3435: pkexec resolves the program through the CALLER's PATH,` |
| `quickshell/SetPageAppearance.qml:31` | `// TRK-3711 · default MUST match Prefs.qml's adapter (true), the standing` |
| `quickshell/SetPageAppearance.qml:36` | `// TRK-3812 · SYNCED LYRICS. Default MUST match Prefs.qml's adapter` |
| `quickshell/SetPageAppearance.qml:62` | `// TRK-3492 · PAINT STRENGTH. 'swirl_intensity' is read by nine surfaces` |
| `quickshell/SetPageAppearance.qml:99` | `// TRK-4219: Ghostty is not QML and cannot bind to Prefs.lookSet. The` |
| `quickshell/SetPageAppearance.qml:141` | `// TRK-3812 · the lyrics helper probe. One shot, when the page opens, and` |
| `quickshell/SetPageAppearance.qml:466` | `// ── TRK-4161 · the swirl colour, which does nothing under MAGMA ───` |
| `quickshell/SetPageAppearance.qml:558` | `// TRK-4165 — THE NEAR PLATE SWITCH. Only shown under MAGMA,` |
| `quickshell/SetPageAppearance.qml:663` | `// TRK-3711 · THE MUSIC VISUALISER. Owner 2026-09-01, having seen it:` |
| `quickshell/SetPageAppearance.qml:724` | `// TRK-3812 · SYNCED LYRICS — the one control in this build that lets` |
| `quickshell/SetPageAppearance.qml:764` | `// TRK-4170 — the only control over how much of ITSELF this window says.` |
| `quickshell/SetPageAppearance.qml:795` | `// TRK-3424/TRK-3425: the sky and the Start style used to have FULL` |
| `quickshell/SetPageAppearance.qml:827` | `// TRK-1261 — every key this page writes, and ONLY this page's keys:` |
| `quickshell/SetPageApps.qml:42` | `// ── TRK-4300 · a role is a FAMILY of types, not one ─────────────────` |
| `quickshell/SetPageBackground.qml:10` | `//                 (WIP-555). Picking a picture is asking to SEE it.` |
| `quickshell/SetPageBackground.qml:93` | `// TRK-3502 · the same records as 'moreWalls', keyed by slug for the` |
| `quickshell/SetPageBackground.qml:375` | `// TRK-4165 — THE NEAR PLATE SWITCH.` |
| `quickshell/SetPageBackground.qml:482` | `// ══ TRK-4214 · the tile is a WELL, not a 66th card face ══` |
| `quickshell/SetPageBackground.qml:501` | `// material's RULE instead of its layers — opaque (TRK-3310),` |
| `quickshell/SetPageBackground.qml:550` | `// TRK-2913: two off-scale literals for what is a` |
| `quickshell/SetPageBackground.qml:573` | `// TRK-4214 — the index chip follows the face: opaque,` |
| `quickshell/SetPageBackground.qml:643` | `// TRK-1261 — the one settings.json key this page writes (the wallpaper itself is wallpaper.conf, not this file).` |
| `quickshell/SetPageBackground.qml:646` | `// TRK-3426: the moved cards' keys, with sky_mode. 13r81 holds this` |
| `quickshell/SetPageBackup.qml:28` | `// TRK-4300: the readable /.snapshots list first; snapper is the fallback` |
| `quickshell/SetPageBackup.qml:40` | `// ── TRK-3745 · one parser, two callers ──────────────────────────────` |
| `quickshell/SetPageBackup.qml:57` | `// ── audit-0908 · TRK-3963 · CLI text is not UI copy ─────────────────` |
| `quickshell/SetPageBackup.qml:185` | `// TRK-4300: bounded like HardwareCaps — a dismissed prompt no longer` |
| `quickshell/SetPageBackup.qml:202` | `// ══ TRK-4300 · RESTORE FROM A SNAPSHOT, WITHOUT A TERMINAL ═══════════` |
| `quickshell/SetPageBackup.qml:747` | `// ══ TRK-1353 / TRK-1601 · the OFF-DISK half ═══════════════════════════` |
| `quickshell/SetPageBackup.qml:829` | `// ── TRK-3435 · SHIPPED-FIRST RESOLUTION, the whole batch ─────────────` |
| `quickshell/SetPageBackup.qml:876` | `// TRK-4300 · "Choose the backup drive" — labelled filesystems that are` |
| `quickshell/SetPageBackup.qml:1016` | `bkAddProc.command = ["env", page.execPath,   // TRK-3435 — argv, no shell` |
| `quickshell/SetPageBackup.qml:1466` | `// last result CHANGE WITHOUT YOU and are Condition's (TRK-1609).` |
| `quickshell/SetPageBackup.qml:1480` | `// TRK-4300: the schedule is a real switch now, and its sub line is the` |
| `quickshell/SetPageBluetooth.qml:382` | `// ── TRK-2935 · DISCONNECT IS A DANGER CASE ──────────` |
| `quickshell/SetPageCompositor.qml:297` | `// TRK-1261 — the page's Reset button clears exactly the keys it owns, and` |
| `quickshell/SetPageDatetime.qml:5` | `// TRK-3203 — automatic zone is nyxus-autotz (opt-in, pkexec). NTP is` |
| `quickshell/SetPageDatetime.qml:7` | `// TRK-4300 — the SYSTEM time zone is now pickable here (timedatectl` |
| `quickshell/SetPageDatetime.qml:20` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageDatetime.qml:41` | `// TRK-4300 · system time zone.` |
| `quickshell/SetPageDatetime.qml:156` | `command: ["env", page.rootPath,   // TRK-3435 — pkexec resolves via caller PATH` |
| `quickshell/SetPageDatetime.qml:508` | `// ── audit-0908 · TRK-3969 ───────────────────────────────────────────` |
| `quickshell/SetPageDisplay.qml:9` | `//                             helper is the ONE writer (TRK-980): it picks` |
| `quickshell/SetPageDisplay.qml:40` | `// TRK-3121 — living wallpaper and Voyage are OUR settings, not Hyprland's.` |
| `quickshell/SetPageDisplay.qml:53` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageDisplay.qml:99` | `// TRK-3426: skyMode/voyageOn/voyageLive/starlightOverlayLive moved to` |
| `quickshell/SetPageDisplay.qml:1043` | `// TRK-980: the row says so when there is no backlight, instead` |
| `quickshell/SetPageDisplay.qml:1234` | `// ── the ten-foot screen (TRK-4151) ──────────────────────────────` |
| `quickshell/SetPageDisplay.qml:1288` | `// TRK-3511 · a MENU, not four segments. SetChoice renders` |
| `quickshell/SetPageDisplay.qml:1338` | `// TRK-3455: no onChosen and no local Process any more. The` |
| `quickshell/SetPageDisplay.qml:1678` | `// ── backlight (TRK-980) ─────────────────────────────────────────────` |
| `quickshell/SetPageDisplay.qml:1698` | `// TRK-3460: the probe's third field is the CURRENT` |
| `quickshell/SetPageDisplay.qml:1748` | `// command it ran (TRK-3966). Leaving an unused Process behind would be a` |
| `quickshell/SetPageDisplay.qml:1758` | `// reject high==low — either way the screen stays cold (WIP-685).` |
| `quickshell/SetPageDisplay.qml:1767` | `// ── audit-0908 · TRK-3966 · this used to BE the backend ─────────────` |
| `quickshell/SetPageDisplay.qml:1784` | `// TRK-3426: the "Living desktop" and "deep-space view" cards moved to` |
| `quickshell/SetPageDisplay.qml:1834` | `// ── audit-0908 · TRK-3967 ───────────────────────────────────────────` |
| `quickshell/SetPageDisplay.qml:1846` | `//     commit (TRK-3455 / TRK-3966). Nothing needed here.` |
| `quickshell/SetPageDock.qml:97` | `// TRK-3424 — this page OWNS 'launcher_style' now (the Appearance copy` |
| `quickshell/SetPageFirewall.qml:36` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageFirewall.qml:409` | `// TRK-3427: turning the firewall OFF carries the two-tap danger ladder; turning it on is one` |
| `quickshell/SetPageFonts.qml:20` | `// TRK-4210: until 2026-09-16 this page had to admit that "the shell's own type` |
| `quickshell/SetPageFonts.qml:104` | `// TRK-3463: this was 'ui_font_scale' — a SECOND spelling of 'font_scale',` |
| `quickshell/SetPageFonts.qml:347` | `// TRK-3463: 'font_scale', at the schema's own legal range —` |
| `quickshell/SetPageFonts.qml:429` | `// ══ TRK-4300 · INSTALL AND REMOVE FONTS ══════════════════════════════` |
| `quickshell/SetPageHardware.qml:241` | `// TRK-3745: both halves of this line were reading fields that did` |
| `quickshell/SetPageHardware.qml:386` | `// ── TRK-3745 / TRK-3962 · THE DANGEROUS ONE ────────────────────` |
| `quickshell/SetPageHardware.qml:518` | `// TRK-3745: 'kbdLeds[0].percent' was never emitted either.` |
| `quickshell/SetPageHardware.qml:584` | `// TRK-3745: the helper's field is 'capacity', not 'percent'.` |
| `quickshell/SetPageHardware.qml:614` | `// TRK-3745: was 'b.end_threshold.value' — the helper emits` |
| `quickshell/SetPageHealth.qml:2` | `// Nyxus Suxyn — Settings ▸ System ▸ Health (TRK-1233).` |
| `quickshell/SetPageHealth.qml:218` | `// TRK-3435: shipped-first (ruling: SetPageBackup.qml).` |
| `quickshell/SetPageIdle.qml:4` | `// saver_on, saver_secs, lock_secs and (Q-031) display_secs / display_secs_battery. TRK-4210: the old comment named a` |
| `quickshell/SetPageIdle.qml:48` | `// TRK-4210 · 0 IS A REAL ANSWER, NOT AN OUT-OF-RANGE ONE.` |
| `quickshell/SetPageIdle.qml:279` | `// TRK-1261 — this page writes the nested 'power' object; the object is the setting.` |
| `quickshell/SetPageKeyboard.qml:138` | `// TRK-4300: Language & region can hold several layouts in this` |
| `quickshell/SetPageLayerLab.qml:14` | `// ── TRK-4161 · which card reads as WORN ─────────────────────────────` |
| `quickshell/SetPageLayerLab.qml:32` | `// TRK-4219: Layer Lab is the other look_set writer. Keep Ghostty's` |
| `quickshell/SetPageLayerLab.qml:46` | `// does the opposite and reads Theme.paintRamp (TRK-4161).` |
| `quickshell/SetPageLayerLab.qml:55` | `// ── TRK-4161 · wearing a dye has to actually put it on ──────────────` |
| `quickshell/SetPageNetwork.qml:7` | `// agent (TRK-3114) — unknown SSIDs join from this page.` |
| `quickshell/SetPageNetwork.qml:8` | `// TRK-4300: airplane mode, VPN import/remove, connection details, IP/DNS/` |
| `quickshell/SetPageNetwork.qml:21` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageNotifications.qml:9` | `// TRK-3180: Quiet persists as 'notify_dnd' through Sys.dnd (flyout, Start,` |
| `quickshell/SetPageNotifications.qml:36` | `// TRK-4133 — where the volume/brightness OSD pins. See Prefs.osdPosition.` |
| `quickshell/SetPageNotifications.qml:42` | `// TRK-3664 — the redesigned toast's own dials. Clamped the same way` |
| `quickshell/SetPageNotifications.qml:51` | `// ── TRK-4300 · quiet hours ─────────────────────────────────────────` |
| `quickshell/SetPageNotifications.qml:413` | `// ── TRK-4133 · where the volume/brightness card lands ───────────` |
| `quickshell/SetPageNotifications.qml:449` | `// TRK-3664: the card now SHOWS this. A hairline along its bottom` |
| `quickshell/SetPageNotifications.qml:463` | `// ── TRK-3664 · the stack cap ────────────────────────────────────` |
| `quickshell/SetPageNotifications.qml:504` | `// TRK-3423: this used to also write 'notify_sound' — a key with` |
| `quickshell/SetPageNotifications.qml:513` | `// TRK-3664 — these three describe the card itself. They are here rather` |
| `quickshell/SetPageNotifications.qml:548` | `// The toast honours 'reduced_motion' (TRK-3664): no slide-in, no` |
| `quickshell/SetPageNotifications.qml:569` | `// TRK-3423: 'usb_notify' is OWNED by the USB page now — it has the` |
| `quickshell/SetPageNotifications.qml:594` | `// ── TRK-4135 · the wire ────────────────────────────────────────` |
| `quickshell/SetPageNotifications.qml:682` | `// TRK-1261 / TRK-3135 — keys this page WRITES. notify_dnd is written` |
| `quickshell/SetPageNotifications.qml:684` | `// it sat on this Reset row. usb_notify stays on the USB page (TRK-3423).` |
| `quickshell/SetPageNotifications.qml:688` | `// TRK-3423: 'notify_sound' (reader-less twin, no longer written) and` |
| `quickshell/SetPageNotifications.qml:695` | `"osd_position", "notifications"]   // TRK-4300: quiet-hours block` |
| `quickshell/SetPagePower.qml:10` | `// TRK-4300 · no-terminal pass. Three things that used to need a shell:` |
| `quickshell/SetPagePower.qml:49` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPagePrinters.qml:59` | `// ── audit-0908 · TRK-3975 · read the printer, not the store ─────────` |
| `quickshell/SetPagePrinters.qml:308` | `// TRK-3975: read the queue back after every action. 'lpoptions'` |
| `quickshell/SetPagePrinters.qml:625` | `// one printer's settings over another printer's name (TRK-3975).` |
| `quickshell/SetPagePrinters.qml:635` | `// (TRK-3975), and the row says so.` |
| `quickshell/SetPagePrivacy.qml:612` | `// TRK-3812 · a POINTER, never a second writer. One key, one control,` |
| `quickshell/SetPageReset.qml:144` | `// ── audit-0908 · TRK-3965 ───────────────────────────────────────` |
| `quickshell/SetPageScreenshare.qml:2` | `// Nyxus Suxyn — Settings ▸ Privacy ▸ Screen Sharing (TRK-4243).` |
| `quickshell/SetPageScreenshare.qml:35` | `// TRK-4300: the absolute /usr/local/bin path failed outright on a machine` |
| `quickshell/SetPageScreenshare.qml:37` | `// Same PATH-with-preference idiom as SetPageDisplay (TRK-3435): the` |
| `quickshell/SetPageSecboot.qml:32` | `// TRK-3451: these were 'echo efi\t1' — the shell strips the backslash` |
| `quickshell/SetPageSecurity.qml:8` | `// there is no glass enrol UI (TRK-3129 / TRK-3117). Lock now is` |
| `quickshell/SetPageSecurity.qml:29` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageSecurity.qml:113` | `// TRK-3435: pkexec resolves the program through the caller's PATH.` |
| `quickshell/SetPageSessions.qml:2` | `// Nyxus Suxyn — Settings ▸ System ▸ Session Layouts (TRK-4242).` |
| `quickshell/SetPageSessions.qml:38` | `// TRK-4300: the absolute /usr/local/bin path failed outright on a machine` |
| `quickshell/SetPageSessions.qml:40` | `// Same PATH-with-preference idiom as SetPageDisplay (TRK-3435): the` |
| `quickshell/SetPageSound.qml:56` | `// TRK-3435 — shipped-first PATH through 'env', so argv never crosses a` |
| `quickshell/SetPageSound.qml:687` | `// ══ TRK-3821 · THE TAPE ═══════════════════════════════════════════════` |
| `quickshell/SetPageSound.qml:853` | `// ══ TRK-3821 · the tape's plumbing ════════════════════════════════════` |
| `quickshell/SetPageSound.qml:952` | `// ── audit-0908 · TRK-3968 ───────────────────────────────────────────` |
| `quickshell/SetPageStation.qml:2` | `// Nyxus Suxyn — Settings ▸ System ▸ Rooms (TRK-1703).` |
| `quickshell/SetPageStation.qml:405` | `// ── TRK-2935 · "BACK TO MAIN" DISCARDS A CHOICE ─────────────` |
| `quickshell/SetPageStation.qml:483` | `// ── audit-0908 · TRK-3970 ───────────────────────────────────────────` |
| `quickshell/SetPageStorage.qml:7` | `// TRK-4300: "Free up space" (cleanups with sizes shown first) and an` |
| `quickshell/SetPageStorage.qml:32` | `// TRK-3435: shipped-first PATH via 'env', never a shell. Ruling:` |
| `quickshell/SetPageStorage.qml:96` | `// ══ TRK-4300 · FREE UP SPACE + WHAT IS USING SPACE ═══════════════════` |
| `quickshell/SetPageUpdates.qml:60` | `// TRK-3419: 'updates_interval' deleted — nothing ever wrote it, nothing` |
| `quickshell/SetPageUpdates.qml:185` | `// ONE updater (TRK-1282): 'nyxus-update --check' prints checkupdates` |
| `quickshell/SetPageUpdates.qml:270` | `// ONE updater (TRK-1282): snapshot → pkexec pacman -Syu → self-check` |
| `quickshell/SetPageUpdates.qml:658` | `// ══ TRK-4300 · UPDATE HISTORY + UNDO THE LAST CHANGE ══════════════════` |
| `quickshell/SetPageUpdates.qml:1081` | `//  had no control. The owner ruling it carried (TRK-1602 → TRK-1608: the self-check verdict is a` |
| `quickshell/SetPageUpdates.qml:1095` | `// TRK-3430: 16 was off the r-ladder. The flat 'elevated' ground` |
| `quickshell/SetPageUsb.qml:169` | `// TRK-3423 — this page owns the three usb_* keys (the Notifications copy` |
| `quickshell/SetPageWidgets.qml:8` | `// (WIP-699); this page is how you hide the ones you do not use.` |
| `quickshell/SetSlab.qml:34` | `//                                   (WIP-259) and it stays off.` |
| `quickshell/SetSlab.qml:64` | `// ══ ONE WINDOW (TRK-3260) ══════════════════════════════════════════════════` |
| `quickshell/SetSlab.qml:88` | `// ── THE FLOOR'S RUNG · TRK-3745 ──────────────────────────────────────` |
| `quickshell/SetSlab.qml:173` | `// this build's history once already (WIP-259).` |
| `quickshell/SetSlider.qml:81` | `// TRK-3462: '_commit' used to do 'sld.value = q', and a JS assignment` |
| `quickshell/Settings.qml:149` | `// ══ THE DRAWERS (TRK-3224) ══════════════════════════════════════════` |
| `quickshell/Settings.qml:169` | `// TRK-4300: keep the results that are real answers. Cross-link keywords` |
| `quickshell/Settings.qml:251` | `# TRK-4300 · Home's "This device" card. Same one Process.` |
| `quickshell/Settings.qml:466` | `// ── audit-0908 · TRK-3964 · the dispatch that raced the compositor ──` |
| `quickshell/SettingsCatalog.qml:16` | `// ══ TRK-4300 · THE OS-STYLE MAP (owner 2026-11-20, mockup approved) ══` |
| `quickshell/SettingsCatalog.qml:100` | `// TRK-2300 -- THE CONSOLE, split out of the hub. Owner ruling 2026-08-22,` |
| `quickshell/SettingsCatalog.qml:110` | `// thing is the launcher-honesty defect (TRK-1608), and so is one that` |
| `quickshell/SettingsCatalog.qml:121` | `// TRK-3426: the living-desktop words moved to 'wallpaper' with the` |
| `quickshell/SettingsCatalog.qml:222` | `// TRK-1608: 'self check', 'verdict', 'roll back this update'` |
| `quickshell/SettingsCatalog.qml:263` | `// TRK-1261 — resets settings.json only (one page's keys, or all of` |
| `quickshell/SettingsCatalog.qml:273` | `// TRK-1703 — THE ROOMS. Keys are read from the Hyprland shard and` |
| `quickshell/SettingsCatalog.qml:356` | `// TRK-3693 — THE HARDWARE PAGE. Owner's question, 2026-09-01:` |
| `quickshell/SettingsCatalog.qml:364` | `// launcher-honesty defect (TRK-1608) in its worst form here,` |
| `quickshell/SettingsCatalog.qml:400` | `// that CONTAINS the thing (TRK-1608).` |
| `quickshell/SettingsCatalog.qml:419` | `// TRK-3424: this page owns 'launcher_style' now, so the` |
| `quickshell/SettingsCatalog.qml:448` | `// TRK-1601: the off-disk half. These are the words a person` |
| `quickshell/SettingsCatalog.qml:521` | `// TRK-4300 — "no terminal ever" (owner 2026-11-20): language, formats` |
| `quickshell/SettingsCatalog.qml:529` | `// TRK-4300 — startup apps had no page; ~/.config/autostart by hand` |
| `quickshell/SettingsCatalog.qml:536` | `// TRK-4300 — services and logs, so 'systemctl' and 'journalctl' are` |
| `quickshell/SettingsCatalog.qml:547` | `// TRK-4300 — the catalogue-gap fallback, given a seat under` |
| `quickshell/SettingsCatalog.qml:590` | `// TRK-4300: in the category's 'sections' order, then any page the` |
| `quickshell/SettingsCatalog.qml:653` | `// TRK-3567 -- the best CONTROL on one page for one term, or null.` |
| `quickshell/SettingsCatalog.qml:674` | `// TRK-4300: a term must start a WORD to score as a real hit —` |
| `quickshell/SettingsCatalog.qml:730` | `// TRK-4300: a whole keyword ("volume", "snapshot") is the` |
| `quickshell/SettingsCatalog.qml:737` | `// this is the whole of TRK-3567: "music" and "beat"` |
| `quickshell/SettingsCatalog.qml:781` | `// TRK-2300 -- what the hub actually holds, as against every page that` |
| `quickshell/SettingsStore.qml:37` | `// ── the schema (TRK-1260) ────────────────────────────────────────────────` |
| `quickshell/SettingsStore.qml:48` | `// ── reset (TRK-1261) ────────────────────────────────────────────────────` |
| `quickshell/SettingsStore.qml:209` | `// Several keys, one removal, one write — a page's Reset row (TRK-1261).` |
| `quickshell/SettingsStore.qml:234` | `// Everything back to the shipped defaults (TRK-1261). Backup FIRST, from` |
| `quickshell/SettingsStore.qml:498` | `// ── migrate (TRK-1260) ───────────────────────────────` |
| `quickshell/SidePanel.qml:117` | `// 4 px grid the panel's own geometry uses (TRK-1801). Rows were 34 (and one 46, one 30).` |
| `quickshell/SidePanel.qml:474` | `// ── BRIGHTNESS · ONE WRITER, TWO SLIDERS (TRK-2403) ──────────────` |
| `quickshell/SidePanel.qml:499` | `// TRK-980: 'nyxus-brightness' picks the backlight-class device` |
| `quickshell/SidePanel.qml:608` | `// Glass Settings via Bus.openSettings (emit-only, TRK-3090). Never exec PATH 'nyxus-settings'.` |
| `quickshell/SkyForeground.qml:91` | `// TRK-4172 — THE KEEP-OUT IS GONE, AND WHY ────────────────────────────` |
| `quickshell/SliderRow.qml:32` | `// TRK-2407 — the mockup's '.srow .ic' is a fixed 20 px column that never` |
| `quickshell/Starlight.qml:25` | `// TRK-3605 · THE SKY LIVES ON 'Background', NOT 'Bottom'.` |
| `quickshell/Starlight.qml:113` | `// RR Bespoke painted galaxy, in the theme's measured stops — WIP-206)` |
| `quickshell/Starlight.qml:136` | `// is icy white with warm points as the exception (WIP-205).` |
| `quickshell/Starlight3D.qml:107` | `// TRK-3605 · THE SKY LIVES ON 'Background', NOT 'Bottom'.` |
| `quickshell/Starlight3D.qml:149` | `// 'lastIpcObject' does not stream (WIP-117), so it is refreshed off` |
| `quickshell/Starlight3D.qml:251` | `// WIP-553 — the owner's approved dark-glass ground, read live off` |
| `quickshell/StartSlab.qml:64` | `//                                   (WIP-259) and it stays off.` |
| `quickshell/StartSlab.qml:94` | `// ══ ONE WINDOW (TRK-3260) ══════════════════════════════════════════════════` |
| `quickshell/StartSlab.qml:118` | `// ── THE FLOOR'S RUNG · TRK-3745 ──────────────────────────────────────` |
| `quickshell/StartSlab.qml:227` | `// this build's history once already (WIP-259).` |
| `quickshell/StateEdge.qml:139` | `// TRK-1784: was glacier[3] #274b7a, measured 2.13:1 on the plate — under` |
| `quickshell/Station.qml:2` | `// Nyxus Suxyn — THE ROOMS HUD (TRK-1702): the little map, the arrival` |
| `quickshell/Station.qml:56` | `// TRK-4214: shell.log counted 96 loops on 'PanelWindow.visible' here.` |
| `quickshell/Station.qml:144` | `// TRK-3370 — the ground and seam come from SetSlab below (the` |
| `quickshell/Swirl.qml:162` | `// ── TRK-3478 · the glow, as a DIAL rather than a rung ────────────────` |
| `quickshell/Swirl.qml:191` | `// TRK-3466 — the flowing glow-line inside shadow paint, 8-bit levels.` |
| `quickshell/Swirl.qml:194` | `// ── TRK-3476 · the SECOND contour · owner 2026-08-30 ─────────────────` |
| `quickshell/Swirl.qml:214` | `// ── TRK-3478 · the halo floor ────────────────────────────────────────` |
| `quickshell/Swirl.qml:223` | `// ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────────` |
| `quickshell/Swirl.qml:252` | `// ── TRK-3488 · refraction ────────────────────────────────────────────` |
| `quickshell/Swirl.qml:262` | `// WIP-338 — how much DYE the ambient stirrers lay down as they move. This` |
| `quickshell/Swirl.qml:268` | `// ── TRK-3484 · EVEN SWEEP · owner 2026-08-30 ─────────────────────────` |
| `quickshell/Swirl.qml:281` | `// ── TRK-3493 · VORTEX INJECTION · owner 2026-08-31 ───────────────────` |
| `quickshell/Swirl.qml:303` | `// ── TRK-3494 · DRIVE IT TO THE MUSIC · owner 2026-08-31 ──────────────` |
| `quickshell/Swirl.qml:321` | `// ── TRK-3495 · A SPECTRUM MADE OF LIQUID · owner 2026-08-31 ──────────` |
| `quickshell/Swirl.qml:339` | `// ── TRK-3497 · colour on the contours, only while music plays ────────` |
| `quickshell/Swirl.qml:367` | `// TRK-3474 — the pointer's own strength dial. 'force' is shared by the` |
| `quickshell/Swirl.qml:866` | `// TRK-2937: never 0, never negative, never non-finite. '_fit' turns this` |
| `quickshell/Swirl.qml:933` | `// THE WINDOW GATE (WIP-245). 'visible' on an ITEM does not follow the` |
| `quickshell/Swirl.qml:967` | `// ── never sleeps (WIP-265) ───────────────────────────────────────` |
| `quickshell/Swirl.qml:995` | `// ── ON BATTERY, THE PAINT STOPS DRIFTING (WIP-339) ──────────────────────` |
| `quickshell/Swirl.qml:1022` | `// ── THE QUALITY LADDER (WIP-768) ────────────────────────────────────────` |
| `quickshell/Swirl.qml:1149` | `// ── WIP-700 · the mapped-surface census PaintMood's timer hangs off ──` |
| `quickshell/Swirl.qml:1242` | `if (_winVisible) settle.restart();   // WIP-249: arm the expose gate` |
| `quickshell/Swirl.qml:1243` | `_moodSync();                         // WIP-700: claim only if running` |
| `quickshell/Swirl.qml:1411` | `// window gate above (WIP-245). Everything a frame splats is decided` |
| `quickshell/Swirl.qml:1604` | `// Motion mode gate (WIP-621): in interactive mode the field has no` |
| `quickshell/Swirl.qml:1613` | `// TRK-3494 — the AC term is what the music moves; 'audioDrive' scales` |
| `quickshell/Swirl.qml:1621` | `// TRK-3484 — (2/pi)*asin(sin(t)) is the triangle wave: same` |
| `quickshell/Swirl.qml:1631` | `// ── AMBIENT MUST CARRY DYE (WIP-338) ────────────────────────` |
| `quickshell/Swirl.qml:1654` | `// TRK-3493 — the injected velocity. 'vx,vy' is the stroke's` |
| `quickshell/Swirl.qml:1674` | `// TRK-3495 — the spectrum term. Sampled at the` |
| `quickshell/Swirl.qml:2095` | `// Disabled while the window is unmapped (WIP-245): a 1.5 s` |
| `quickshell/Swirl.qml:2156` | `// ── WIP-700 · the scan swell ────────────────────────────────────` |
| `quickshell/Swirl.qml:2210` | `// WIP-880 — x = 0 is the shipped paint and the shader's own default;` |
| `quickshell/Swirl.qml:2224` | `// TRK-3476 — x = 0 is OFF and is the default on every surface, so` |
| `quickshell/SwirlChip.qml:26` | `// TRK-2999: that "cheap because square" paragraph was the lag. '_fit'` |
| `quickshell/SwirlChip.qml:70` | `// Owner 2026-08-25 10:18 (TRK-3061): latch at 1.0 so ON does not read` |
| `quickshell/SwirlChip.qml:74` | `// is 0.62 in '_want', not 1.0. Dark between folds (WIP-218).` |
| `quickshell/SwirlChip.qml:118` | `// ── TRK-3362 · ONE GATE, and it is two switches ─────────────────────` |
| `quickshell/SwirlChip.qml:138` | `// ── TRK-3361 · CONTROL PAINT MOVES SLOWER, and the reason is geometry ──` |
| `quickshell/SwirlChip.qml:153` | `// step rate makes the same motion CHOPPY rather than slower — TRK-3074` |
| `quickshell/SwirlChip.qml:211` | `// TRK-2999 · LAG. 'alwaysAlive' on every chip × N hosts is N full` |
| `quickshell/SwirlChip.qml:221` | `// Dye size stays medium (160/1536) — TRK-3002: pixel-fit dye was` |
| `quickshell/SwirlChip.qml:223` | `// said they do not run smooth (TRK-3074). The SOLVER cost is sim` |
| `quickshell/SwirlChip.qml:231` | `// TRK-3077 — do not wait 400 ms with t<0 (blank slots). The bar` |
| `quickshell/SwirlChip.qml:238` | `// TRK-2989 · THE 2-SECOND DEATH WAS LINGER, NOT A MISSING RULING.` |
| `quickshell/SwirlChip.qml:272` | `// Sim stays chip-sized (lag, TRK-2999). Dye does NOT: pixel dyeCap` |
| `quickshell/SwirlChip.qml:275` | `// so a 0-wide first frame cannot hand _fit a 0 short-side (TRK-2937).` |
| `quickshell/SwirlChip.qml:286` | `// TRK-3074 · THE BAR'S DENSITY PASS, AT CHIP SCALE.` |
| `quickshell/SwirlChip.qml:297` | `// TRK-3361 · both motion terms scale together, so 'speed' changes how` |
| `quickshell/SwirlChip.qml:436` | `// used to be intro-only. TRK-3077: latch also drops once so ON chips` |
| `quickshell/Sys.qml:89` | `// ── THE BOUND on the tracked list (WIP-661) ──────────────────────────` |
| `quickshell/Sys.qml:193` | `// ══ PER-APP NOTIFICATION RULES (TRK-3217) ══════════════════════════` |
| `quickshell/Sys.qml:425` | `// not the record. Same rule as Sys.announce (TRK-3193).` |
| `quickshell/Sys.qml:431` | `// TRK-3217 — an app the user has switched off does not interrupt.` |
| `quickshell/Sys.qml:534` | `// TRK-1087 — Prefs mute only. Does not write .disabled files.` |
| `quickshell/Sys.qml:954` | `// ── disk + network, for the vitals rail (WIP-334) ────────────────────` |
| `quickshell/Sys.qml:1293` | `// ── disk (WIP-334) ──────────────────────────────────────` |
| `quickshell/Sys.qml:1317` | `// ── network (WIP-334) ───────────────────────────────────` |
| `quickshell/TapeState.qml:41` | `// TRK-3829, and this is the difference between an indicator and a` |
| `quickshell/TaskFace.qml:51` | `// TRK-3370 — the ground is the widgets' own stack (SetSlab: floor +` |
| `quickshell/TaskView.qml:387` | `// TRK-3651 — no outer glow at rest; see Pane.qml.` |
| `quickshell/TaskView.qml:389` | `// TRK-3370 — the widgets' stack, hand-carried because of the mixed` |
| `quickshell/TaskView.qml:431` | `// TRK-3653 - page-scale floating pane, SidePanel's rung.` |
| `quickshell/TaskView.qml:439` | `// TRK-3370: body 0 — the slab stack above already carries the` |
| `quickshell/TaskView.qml:447` | `// TRK-3649 - no resting outer halo. This pane floats over the` |
| `quickshell/TaskView.qml:465` | `// ── 4 · THE SEAM (TRK-3372) ─────────────────────────────────` |
| `quickshell/Tasks.qml:37` | `// ONE player: nyxus-media (TRK-931). key is "media" so the` |
| `quickshell/Tasks.qml:521` | `// first (lastIpcObject does not stream, WIP-117), IPC snapshot second,` |
| `quickshell/Tasks.qml:568` | `// focused client is mapped but visible:0 under layers (TRK-972).` |
| `quickshell/Theme.qml:63` | `// TRK-4210 · an override layer, not a palette rewrite. The ruled look` |
| `quickshell/Theme.qml:87` | `// TRK-4193 · THE EMBER STATE LAYER, and why it had to exist.` |
| `quickshell/Theme.qml:175` | `// TRK-4147 — the MAGMA column of this table used to hand back #ff7847 for` |
| `quickshell/Theme.qml:196` | `// ── TRK-4190 · the eight slots that were on the wrong side of red ────` |
| `quickshell/Theme.qml:212` | `// TRK-4191 · the primary accent was still wearing the OLD ladder.` |
| `quickshell/Theme.qml:243` | `// ── TRK-4205 · why MAGMA keeps drifting gold, and why it must ───────` |
| `quickshell/Theme.qml:329` | `// TRK-4147 — was #f7a83b, the same value 'tealGlow' and 'goldGlow' both` |
| `quickshell/Theme.qml:337` | `// ── TRK-4213 · THE NEBULA PALETTE, WHICH WAS NEVER ACTUALLY DEFINED ──` |
| `quickshell/Theme.qml:387` | `// TRK-4147 — gold answering #ff7847 meant the gold family was not gold at` |
| `quickshell/Theme.qml:450` | `// (TRK-914). Purple stops are one hue (H≈261) at rising Y.` |
| `quickshell/Theme.qml:570` | `// Behavior (TRK-2501). Endpoints and duration are unchanged; only` |
| `quickshell/Theme.qml:595` | `// ══ THE COLOR LAYERS (WIP-619) · one identity, many colours ═════════` |
| `quickshell/Theme.qml:612` | `// ⚠ SOURCE OF TRUTH MOVED, 2026-08-17 (WIP-744).` |
| `quickshell/Theme.qml:636` | `// ── TRK-4138 · why stop 6 is not #ffb080 any more ────────────────` |
| `quickshell/Theme.qml:659` | `// ── TRK-4190 · the planet's own ladder, by owner override ────────` |
| `quickshell/Theme.qml:745` | `// ── THE ANALYSER'S COLOUR — TRK-3717 ────────────────────────────────` |
| `quickshell/Theme.qml:801` | `// TRK-4194: the air was "#FAF6FF", a near-white ICE. Under the owner's` |
| `quickshell/Theme.qml:804` | `// TRK-4202: was #58100f, contrast 1.36 against the bar's deepest` |
| `quickshell/Theme.qml:820` | `// ── THE FREQUENCY RAMP — TRK-3778 ───────────────────────────────────` |
| `quickshell/Theme.qml:854` | `// purple", TRK-1750). So a full 200° sweep cannot be built from his` |
| `quickshell/Theme.qml:886` | `// rejected colour everywhere else in this build (TRK-1750). The analyser` |
| `quickshell/Theme.qml:909` | `// ⚠ THE LOW FOUR ARE LIFTED CLEAR OF THE GROUND ─── owner, TRK-4202 ──` |
| `quickshell/Theme.qml:950` | `// ── TRK-4205 · THE HUE ARC WIDENED — "bad ass to the core" ──────────` |
| `quickshell/Theme.qml:979` | `// ── TRK-4206 · THE BASS VIOLET IS OUT. IT WAS NEVER OURS TO ADD ────` |
| `quickshell/Theme.qml:1037` | `// TRK-4205 — the same widening, in ICE's own vocabulary. ICE is` |
| `quickshell/Theme.qml:1046` | `// ── TRK-4206 · IT SAID PLUM AND IT SHIPPED INDIGO ───────────────────` |
| `quickshell/Theme.qml:1099` | `// TRK-4202: 0.70 → 0.80. The vertical half of the legibility fix; see` |
| `quickshell/Theme.qml:1160` | `// TRK-3380: repointed at 'paintRamp'. It used to name 'paintLayers.glacier'` |
| `quickshell/Theme.qml:1163` | `// host binds it today (SwirlChip defaults to PaintMood.ramp, TRK-2999), so` |
| `quickshell/Theme.qml:1169` | `// ── TRK-960 · one ice hue + one purple hue (owner 11:24) ────────────` |
| `quickshell/Theme.qml:1239` | `// ── TRK-4161 · the same ladder, for things that must not follow ─────` |
| `quickshell/Theme.qml:1275` | `// ── TRK-3380 · GLACIER + PLUM, the owner's ruling 2026-08-28 ────────` |
| `quickshell/Theme.qml:1321` | `// ── TRK-3397 · THE PURPLE JOINS THE PLUM · owner 2026-08-28 ─────────` |
| `quickshell/Theme.qml:1467` | `// ══ THE EMBER ANCHOR (WIP-700) · what "warmer" means, once ══════════` |
| `quickshell/Theme.qml:1502` | `// ══ THE SWIRL QUALITY LADDER (WIP-768) ══════════════════════════════` |
| `quickshell/Theme.qml:1801` | `// ── KEY ACCENT · WITHDRAWN 2026-08-22 (TRK-1463) ────────────────────` |
| `quickshell/Theme.qml:1826` | `// ONE GROUND STACK, 2026-08-09 (WIP-239). These three were the pre-rose` |
| `quickshell/Theme.qml:1879` | `// ── TRK-4206 · THE CRUST SITS ON THE PLANET'S HUE ──────────────────` |
| `quickshell/Theme.qml:1902` | `// ══ THE TYPE CARRIED ICE INTO MAGMA ══════════════════ TRK-4154 · 09-15 ══` |
| `quickshell/Theme.qml:1978` | `// ══ THE SUCCESS FAMILY (TRK-2930) · the build's fourth colour ═══════` |
| `quickshell/Theme.qml:2058` | `// ── TRK-4192 · the brown was the WALLPAPER, not the paint ──────────` |
| `quickshell/Theme.qml:2118` | `// TRK-4196 · THE PANE WASH, and why both of his screenshots were right.` |
| `quickshell/Theme.qml:2241` | `// Added 2026-08-10 (WIP-265), and it exists because of a backdrop, not` |
| `quickshell/Theme.qml:2268` | `// darkening moved UNDER the living paint (WIP-265), it stopped sharing` |
| `quickshell/Theme.qml:2279` | `// ══ THE GROUND WAS THE LEVER, NOT THE LADDER ═════════ TRK-4177 · 09-15 ══` |
| `quickshell/Theme.qml:2339` | `// ── TRK-4198 · THE SECOND VOICE: cooled basalt ──────────────────────` |
| `quickshell/Theme.qml:2423` | `// ── TRK-1812 · the PANEL glass, darker than the shelf ────────────────` |
| `quickshell/Theme.qml:2435` | `// ── TRK-4197 · the widget chips join the same object ────────────────` |
| `quickshell/Theme.qml:2485` | `// ── TRK-1784 · tokenAccentGround — the SELECTED ground ───────────────` |
| `quickshell/Theme.qml:2548` | `// ── TRK-4213 · 'accent', the name three call sites already use ──────` |
| `quickshell/Theme.qml:3127` | `// TRK-4210 · Fonts used to stop at GTK/Qt/fontconfig. The shell now` |
| `quickshell/Theme.qml:3428` | `// ── the rim as a STATE CUE · dispersion gain (TRK-3546) ──────────` |
| `quickshell/Theme.qml:3539` | `// TRK-3557 — 54 -> 48. The SLOT tightens; 'dockIcon' stays 30 on purpose.` |
| `quickshell/Theme.qml:3664` | `// ══ TRK-4215 · THE EMBER LANE WALK, for runs that are too short ══════` |
| `quickshell/Toasts.qml:3` | `// ══ TRK-3664 · the redesign the owner asked for, 2026-09-01 ════════════════` |
| `quickshell/Toasts.qml:61` | `// elevated body, a glacier seam, no translucent veil (WIP-783). That still` |
| `quickshell/Toasts.qml:62` | `// holds and 'SetSlab' (TRK-3370) is what supplies it: opaque 'Theme.elevated'` |
| `quickshell/Toasts.qml:66` | `// MEASURED DEFECT, fixed here (TRK-3665). The card was carrying FOUR rims:` |
| `quickshell/TogglePill.qml:48` | `// TRK-2401 · the 2026-08-22 mockup draws '.tpill' at h56 / r14, two lines` |
| `quickshell/TogglePill.qml:59` | `// TRK-3045 — 4 px sheen only: glacier peak toward swirl teal glow.` |
| `quickshell/TogglePill.qml:80` | `// TRK-3022 — OFF was void@0.50, same dark plate as every idle` |
| `quickshell/TogglePill.qml:178` | `// makes it a scrim rather than a veil (WIP-783): it is bounded by the` |
| `quickshell/TogglePill.qml:201` | `// TRK-2989: a full-strength wash over a frozen field is why` |
| `quickshell/TogglePill.qml:214` | `// TRK-3022 — cut ice chip. 1px crowns failed the Calendar lesson.` |
| `quickshell/TogglePill.qml:219` | `// ── TRK-3685 · THREE CONTROLS COMPUTED THIS BAND, ONE HARD-CODED IT ──` |
| `quickshell/TogglePill.qml:250` | `// ── TRK-4141 · THE BROW WAS LIT WHETHER OR NOT ANYTHING WAS ON ──` |
| `quickshell/TogglePill.qml:310` | `// TRK-2407 — the mockup is explicit: '.tpill .ic{flex:0 0 auto}'.` |
| `quickshell/TogglePill.qml:314` | `// the mockup's 12 (TRK-2401) and "Do Not Disturb" stopped fitting` |
| `quickshell/TogglePill.qml:340` | `font.pixelSize: Theme.tLabel      // TRK-2401 — mockup '.tt' 12` |
| `quickshell/TogglePill.qml:352` | `font.pixelSize: Theme.tCaption    // TRK-2401 — mockup '.ss' 10` |
| `quickshell/UpdateWatch.qml:18` | `// TRK-3215 — WHEN it was last checked, not just how many. The same file` |
| `quickshell/UpdateWatch.qml:23` | `// TRK-3538 — every branch here is a fragment meant to follow a` |
| `quickshell/UsbDock.qml:2` | `// Nyxus Suxyn — removable drives from the bar (TRK-3192).` |
| `quickshell/UsbWatch.qml:261` | `// TRK-3191: one door. Quiet/DND is Sys.announce's job.` |
| `quickshell/Vitals.qml:375` | `// ══ WHY PRESENCE IS NOT 'visible' ════════════════════ TRK-4152 · 09-15 ══` |
| `quickshell/Vitals.qml:479` | `// above (TRK-4152) — this one appears and disappears with the charge, so` |
| `quickshell/Vitals.qml:483` | `// TRK-4214: shell.log still caught two loops on 'width' because a Text's` |
| `quickshell/brain-io.py:12` | `# TRK-4143 — the engine is not part of Nyxus. It is installed separately and` |
| `quickshell/hardware/HwMeterRow.qml:10` | `// reasoning AppCard's meter carries (TRK-4149).` |
| `quickshell/nyxus-beat-engine:138` | `# TRK-3661: a PipeWire sink input stays OPEN while a player is merely` |
| `quickshell/nyxus-beat-engine:206` | `# ── THE FULL-WIDTH SPECTRUM (TRK-3697) ───────────────────────────────` |
| `quickshell/nyxus-beat-engine:550` | `# ── THE FLOW · TRK-3715 ──────────────────────────────────` |
| `quickshell/nyxus-beat-tap.sh:179` | `# ── TRK-4206 · THIS LINE WAS TAPPING THE MICROPHONE ────────────────────` |
| `quickshell/qmldir:28` | `# TRK-3818 — the tape's armed-ness. Its own file, not a Prefs key, so the` |
| `quickshell/qmldir:59` | `# WIP-700 — what the living paint knows about the machine (load → warmth, a` |
| `quickshell/qmldir:62` | `# WIP-704 — the emoji table. Data only; EmojiPicker.qml is the surface.` |
| `quickshell/qmldir:108` | `# TRK-2605 — the media icon family. 16-grid geometry, 1.4 stroke, 'color'` |
| `quickshell/qmldir:114` | `# TRK-4221 · the media app's art surface and its visualiser. MediaArt draws` |
| `quickshell/qmldir:155` | `# TRK-3082 — overlay popups crop this under the glass so they mix like` |
| `quickshell/qmldir:205` | `# audit-0914 · TRK-4122 — 'TapeLamp 1.0 TapeLamp.qml' stood here with no` |
| `quickshell/qmldir:218` | `# audit-0914 · TRK-4123 — MagmaSlab.qml shipped in the tree, compiled` |
| `quickshell/qmldir:228` | `# WIP-787 — the glass material as a SURFACE (filament + focus sweep + decouple),` |
| `quickshell/qmldir:249` | `# TRK-1261 — the Reset row every writing page ends with.` |
| `quickshell/qmldir:299` | `# TRK-1261 — Settings ▸ System ▸ Reset (schema state, dry run, reset all).` |
| `quickshell/qmldir:301` | `# TRK-1273 — timing-budget watchdog (stall / sampled frame / timed ipc → perf.log).` |
| `quickshell/qmldir:304` | `# TRK-3310 — the one Settings material: an OPAQUE Theme.elevated floor under` |
| `quickshell/qmldir:311` | `# TRK-3313 — the Settings utility hub: a DRAWER inside the Settings window` |
| `quickshell/qmldir:315` | `# TRK-3314 — the Settings notifications drawer, inside the same window` |
| `quickshell/qmldir.new:26` | `# TRK-3818 — the tape's armed-ness. Its own file, not a Prefs key, so the` |
| `quickshell/qmldir.new:47` | `# WIP-700 — what the living paint knows about the machine (load → warmth, a` |
| `quickshell/qmldir.new:50` | `# WIP-704 — the emoji table. Data only; EmojiPicker.qml is the surface.` |
| `quickshell/qmldir.new:88` | `# TRK-2605 — the media icon family. 16-grid geometry, 1.4 stroke, 'color'` |
| `quickshell/qmldir.new:92` | `# TRK-4221 · the media app's art surface and its visualiser. MediaArt draws` |
| `quickshell/qmldir.new:132` | `# TRK-3082 — overlay popups crop this under the glass so they mix like` |
| `quickshell/qmldir.new:182` | `# audit-0914 · TRK-4122 — 'TapeLamp 1.0 TapeLamp.qml' stood here with no` |
| `quickshell/qmldir.new:195` | `# audit-0914 · TRK-4123 — MagmaSlab.qml shipped in the tree, compiled` |
| `quickshell/qmldir.new:205` | `# WIP-787 — the glass material as a SURFACE (filament + focus sweep + decouple),` |
| `quickshell/qmldir.new:226` | `# TRK-1261 — the Reset row every writing page ends with.` |
| `quickshell/qmldir.new:273` | `# TRK-1261 — Settings ▸ System ▸ Reset (schema state, dry run, reset all).` |
| `quickshell/qmldir.new:275` | `# TRK-1273 — timing-budget watchdog (stall / sampled frame / timed ipc → perf.log).` |
| `quickshell/qmldir.new:278` | `# TRK-3310 — the one Settings material: an OPAQUE Theme.elevated floor under` |
| `quickshell/qmldir.new:281` | `# TRK-3313 — the Settings utility hub: a DRAWER inside the Settings window` |
| `quickshell/qmldir.new:285` | `# TRK-3314 — the Settings notifications drawer, inside the same window` |
| `quickshell/shaders/hardened_magma.frag:142` | `// ══ TRK-4215 · THE CRUST CARRIES THE TINT NOW ════════════════════════` |
| `quickshell/shaders/hardened_magma.frag:215` | `// TRK-4215 — same ratio, same gain, the tile's own hue.` |
| `quickshell/shaders/hardened_magma.frag:226` | `// TRK-4215 — the brightest warm value on the tile, so it is also the` |
| `quickshell/shaders/hardened_magma.frag:284` | `// TRK-4148 — the top rung was the literal vec3(1.00, 0.56, 0.28), and` |
| `quickshell/shaders/headliner.frag:147` | `// ── TRK-3490 · STRATA · owner 2026-08-30 ────────────────────────────────` |
| `quickshell/shaders/headliner.frag:257` | `// TRK-3490 — FIVE strata, not three. Two more pitches (a fine far field` |
| `quickshell/shaders/lip.frag:22` | `// This was not carelessness. TRK-932: a 3 px Lip cannot carry a 22 px radius` |
| `quickshell/shaders/magma.frag:280` | `// TRK-4163 · the probe used to read 'ridge(srcP * 1.15 + drift` |
| `quickshell/shaders/mkwebgl.py:43` | `// WIP-553 — Theme.surfaceTop/Mid/Deep and Theme.glassBorder, snapshotted as` |
| `quickshell/shaders/spectrum_view.frag:72` | `//                                              TRK-3741, removed TRK-3809` |
| `quickshell/shaders/spectrum_view.frag:217` | `// A floor comes off FIRST (TRK-3722): the bottom 0.14 of the range is` |
| `quickshell/shaders/spectrum_view.frag:239` | `// with the rest of the chaos terms (TRK-3722) — an accent, not a wave` |
| `quickshell/shaders/spectrum_view.frag:290` | `// ── TRK-4212 · CONTINUOUS MODE ─────────────────────────────────────` |
| `quickshell/shaders/spectrum_view.frag:349` | `* (1.0 - solid);   // TRK-4212: a waveform has no cap cell` |
| `quickshell/shaders/spectrum_view.frag:350` | `// ── TRK-4209c · THE CAP STOPPED BLEACHING THE FIELD ─────────────────` |
| `quickshell/shaders/spectrum_view.frag:374` | `* (1.0 - solid);   // TRK-4212: no floating marker on a wave` |
| `quickshell/shaders/spectrum_view.frag:375` | `// ── TRK-4207 · THE PEAK MARKER CARRIES ITS OWN FREQUENCY'S HUE ──────` |
| `quickshell/shaders/spectrum_view.frag:394` | `// TRK-4209b: 0.42 -> 0.12. Measured on a live capture at the owner's own` |
| `quickshell/shaders/spectrum_view.frag:400` | `// TRK-4209d: no white in the marker AT ALL. Measured after 4209b/c the` |
| `quickshell/shaders/spectrum_view.frag:414` | `// ── TRK-4202 · 0.30 → 0.46, THE THIRD AND LAST LEGIBILITY TERM ──────` |
| `quickshell/shaders/spectrum_view.frag:446` | `// ── TRK-4211 · THE BEAT MOVES THE WAVE, IT DOES NOT FLASH THE LAMP ──` |
| `quickshell/shaders/spectrum_view.frag:477` | `// ══ THE AXIS GATE · TRK-3816 ═══════════════════════════════════════` |
| `quickshell/shaders/spectrum_view.frag:556` | `// TRK-4211: was '0.5 + 0.5 * kick' — the spine halved and` |
| `quickshell/shaders/spectrum_view.frag:562` | `// ── TRK-4209 · THE NEON WAVEFORM IS RETIRED. THE METER COMES BACK ───` |
| `quickshell/shaders/spectrum_view.frag:590` | `// built and measured for at TRK-4202/TRK-3778 — the gap and ink ratios` |
| `quickshell/shaders/starlight3d.frag:73` | `// WIP-553 — the owner's approved dark-glass ground, carried in from` |
| `quickshell/shaders/starlight3d.frag:1427` | `// ── WIP-553: wear the owner's approved dark-glass material ───────────` |
| `quickshell/shaders/swirl_view.frag:17` | `// ── WIP-880 · the BLACK SHADOW treatment (owner pick, 2026-08-18) ────────` |
| `quickshell/shaders/swirl_view.frag:82` | `// ── TRK-3476 · THE SECOND CONTOUR ────────────────────────────────────` |
| `quickshell/shaders/swirl_view.frag:89` | `// ── TRK-3481 · LIQUID GLASS ──────────────────────────────────────────` |
| `quickshell/shaders/swirl_view.frag:99` | `// ── TRK-3497 · COLOUR, BUT ONLY THE CONTOURS, AND ONLY ON MUSIC ──────` |
| `quickshell/shaders/swirl_view.frag:103` | `// ── TRK-3488 · REFRACTION THROUGH THE STARFIELD ──────────────────────` |
| `quickshell/shaders/swirl_view.frag:376` | `// drops additive pixels on a transparent surface (TRK-3085).` |
| `quickshell/shaders/swirl_view.frag:829` | `// FOLDS. swirl_view's own lesson (TRK-3476), learned on the black` |
| `quickshell/shaders/swirl_view.frag:1242` | `// ── WIP-880 · black shadow. Everything above ran; none of it is shown.` |
| `quickshell/shaders/swirl_view.frag:1243` | `// ── TRK-3481 · LIQUID GLASS · owner 2026-08-30 ───────────────────────` |
| `quickshell/shaders/swirl_view.frag:1328` | `// ── TRK-3488 · THE SHEET BENDS THE STARS ─────────────────────────` |
| `quickshell/shaders/swirl_view.frag:1392` | `// TRK-3497 — the contour light is accumulated SEPARATELY from the` |
| `quickshell/shaders/swirl_view.frag:1401` | `// ── TRK-3476 · THE SECOND CONTOUR · owner 2026-08-30 ─────────────` |
| `quickshell/shaders/swirl_view.frag:1452` | `// TRK-3475: floor 0.10 -> 0.88. At 0.10 the ground collapsed to a` |
| `quickshell/shaders/swirl_view.frag:1459` | `// ── TRK-3478 · THE FLOOR IS THE BACKGROUND · owner 2026-08-30 ──` |
| `quickshell/shell.qml:56` | `// TRK-3121 — Display ▸ Voyage writes 'voyage_enabled'. Hardcoding true` |
| `quickshell/shell.qml:63` | `// ── WIP-555: REACH — a way OFF whichever sky, back to the wallpaper ──` |
| `quickshell/shell.qml:86` | `// ── THE LAYERED WALL (owner commission, 2026-09-01 · TRK-3646) ───────` |
| `quickshell/shell.qml:111` | `// TRK-4165: '&& Prefs.nearPlate' is new. Without it this expression never` |
| `quickshell/shell.qml:121` | `// TRK-4214: BarSeam's HDMI/arcade/swirl gate used to live inside` |
| `quickshell/shell.qml:150` | `// TRK-3121 — Display ▸ Living wallpaper. Ships OFF (same as this` |
| `quickshell/shell.qml:238` | `// STARLIGHT (WIP-204) — the RR headliner, per screen: a bottom-layer` |
| `quickshell/shell.qml:272` | `// THE LAYERED WALL · the NEAR half, per screen (TRK-3646).` |
| `quickshell/shell.qml:317` | `// TRK-3085 · Owner 00:44: swirls under the glass, not in the same` |
| `quickshell/shell.qml:392` | `// ── AND THE LAYERED WALL'S FAR HALF RIDES THE SAME SURFACE (TRK-3646) ─` |
| `quickshell/shell.qml:463` | `// TRK-3646: in layered mode the far half is the '-bg' plate and` |
| `quickshell/shell.qml:546` | `// wallpaper and corrected two real bugs in it (WIP-13); agent G masked its` |
| `quickshell/shell.qml:661` | `// hyprctl loop in PointerCursor stays stopped. Not a veil (WIP-783).` |
| `quickshell/shell.qml:696` | `// The Rail (WIP-127). One instance: a single edge-docked surface like the` |
| `quickshell/shell.qml:700` | `// The context menu (WIP-126). One instance, not per-screen: only one menu` |
| `quickshell/shell.qml:786` | `// TRK-1273 — the timing-budget watchdog ('shell/Perf.qml'): stalls,` |
| `quickshell/shell.qml:793` | `// TRK-1270 — 'qs ipc call nyxus ping' → 'pong'. The smoke probe's` |
| `quickshell/shell.qml:808` | `// TRK-2400 — 'qs ipc call nyxus flyoutAt sound'. The flyout shows ONE` |
| `quickshell/shell.qml:816` | `// TRK-2987 — 'qs ipc call nyxus flyoutGeom'. 'win' is the mapped` |
| `quickshell/shell.qml:853` | `// WIP-704 — Super+. 'qs ipc call nyxus emoji'. Same 'Bus.toggle*'` |
| `quickshell/start/StCard.qml:19` | `// WIP-252: the window stays mapped forever; the CARD is what goes` |
| `quickshell/start/StCard.qml:31` | `// TRK-3651 — widgets have no outer bloom; a 20 px ramp here was the` |
| `quickshell/start/StCard.qml:40` | `// ── ALL FOUR CORNERS, ONE RADIUS (WIP-335) ──────────────────────────` |
| `quickshell/start/StCard.qml:64` | `// TRK-3082: Start is Overlay over windows. Same sky crop as the` |
| `quickshell/start/StCard.qml:111` | `// pane. Swell ground is the next child — under the paint (WIP-265).` |
| `quickshell/start/StCard.qml:137` | `// ── the Swell body, MOVED UNDER THE PAINT (WIP-265) ──────────` |
| `quickshell/start/StCard.qml:163` | `// in a never-unmapped window (WIP-252) is the segfault this` |
| `quickshell/start/StCard.qml:211` | `// TRK-4146 — this was a flat '0.85', inherited from BarSeam` |
| `quickshell/start/StCard.qml:244` | `// TRK-4146 — ambient dye is what builds the standing plume` |
| `quickshell/start/StCard.qml:281` | `// and killed the Wake outright (WIP-216). A var is untyped, so member` |
| `quickshell/start/StCard.qml:319` | `// (WIP-259 / WIP-265). wash 0 — TRK-3056, no extra crown strip.` |
| `quickshell/start/StCard.qml:381` | `// ══ THE GLASS MATERIAL (WIP-787) ═════════════════════════════════` |
| `quickshell/start/StCard.qml:388` | `// paint and UNDER the content (WIP-265).` |
| `quickshell/start/StCard.qml:424` | `// TRK-2910: the ONE frame — s6 vertical, s7 horizontal — the same` |
| `quickshell/start/StGlassChip.qml:14` | `// Density is the swell, never GlassEdge.body (WIP-259).` |
| `quickshell/start/StMachine.qml:13` | `// TRK-3370 — side column card onto the widgets' stack.` |
| `quickshell/start/StMachine.qml:14` | `// TRK-4145 — was 'visible: !Theme.lookMagma' here too. Same` |
| `quickshell/store-io.py:64` | `# The ONE system updater (TRK-1282): snapshot -> pacman -Syu (incl. the signed` |
| `rofi/apps-launcher.sh:11` | `# 2026-08-10: brought onto the owner's confirmed 18-app roster (WIP-188), so` |
| `rofi/apps-launcher.sh:15` | `#   "Doctor"      — removed. Folded into Settings (WIP-189), and` |
| `scripts/check-theme-switch.py:339` | `# TRK-4219, reconciled by the supervisor. This check originally grepped` |
| `skel/nyxus/nyxus_palette.py:57` | `# ── THE GLOW RUNGS (WIP-309) ───────────────────────────────────────────────` |
| `skel/nyxus/nyxus_palette.py:104` | `# ⚠ THIS BLOCK REPLACED A SINGLE FOUR-ALPHA LADDER on 2026-08-17 (WIP-845).` |
| `skel/nyxus/nyxus_palette.py:214` | `# ── THE WIDGET MATERIAL (2026-08-28, TRK-3270) ──────────────────────────────` |
| `skel/nyxus/nyxus_palette.py:270` | `# ══ THE GLASS EDGE, TRANSCRIBED (TRK-3372) ══════════════════════════════════` |
| `skel/nyxus/nyxus_palette.py:867` | `# The two edge ladders, exported 2026-08-17 (WIP-845) so a sheet that` |
| `skel/nyxus/nyxus_palette.py:914` | `# The widget material (TRK-3270) -- the two layers, the ladder it is` |
| `skel/nyxus/nyxus_palette.py:1068` | `# TRK-3752, 2026-09-06 — NYXUS Brain, the local assistant.` |
| `swaync/style.css:84` | `/* ── TRK-3371 · THE WIDGET FACE ──────────────────────────────────────────` |
| `swaync/style.css:99` | `* sheen, glaze, bleed. TRK-3372 — this sheet had the paint and the` |
| `swaync/style.css:153` | `* sheen, glaze, bleed. TRK-3372 — this sheet had the paint and the` |
| `swaync/style.css:245` | `* sheen, glaze, bleed. TRK-3372 — this sheet had the paint and the` |
| `swaync/style.css:303` | `* sheen, glaze, bleed. TRK-3372 — this sheet had the paint and the` |
| `systemd/user/nyxus-hemera-defs.service:4` | `# The owner ruled on 2026-08-15 (WIP-665): the definition download is` |
| `systemd/user/nyxus-portal-watch.service:51` | `# night light (WIP-681) need more than a target swap and this does not.` |
| `systemd/user/nyxus-trash-tidy.service:21` | `# stop meaning anything — this build's signature defect (WIP-501).` |
| `tools/wallgen/recipes.py:20` | `# (TRK-4163): drips fall along +y in screen space, and wrapped onto a` |
| `wlogout/style.css:30` | `/* Each tile is a small pane of NYXUS GLASS (2026-08-05, WIP-57). It was a` |
| `wlogout/style.css:41` | `/* ── 0 · THE OPAQUE FLOOR · Theme.elevated (TRK-3372) ──────────────── *` |
| `wlogout/style.css:137` | `* field"). TRK-3372: this tinted the BODY, rgba(24, 9, 16, 0.88), which is` |
