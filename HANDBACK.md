# LANE 4 HANDBACK

## Job 1: the flyout (FlyCard.qml)
Commit: see git log "lane 4: flyout".
Found by reading every section (not covered by the earlier gate):
- Battery chip in the header was a dead picture. Now a button (pointer, Tab, Enter/Space, hover ring) that scrolls to the POWER section (power mode, drives).
- Wi-Fi had no way to join a hidden network. Added "Join a hidden network" in the opened list: name + password fields, Join/Cancel, Enter/Esc, error text from nmcli. Uses its own `nmcli device wifi connect <ssid> hidden yes [password]` Process inside FlyCard because Sys.wifiJoin (Sys.qml, not mine) runs the connect without `hidden yes`, which cannot reach an unlisted SSID. CHANGE REQUEST for Sys.qml (optional, cleaner): add a `hidden` kind to _wifiRequest that appends `hidden yes`, so busy/cancel state is shared.
- Sound list had outputs, headphones and per-app volume but no inputs. Added "Record from" (microphones, check mark on the default, tap sets Pipewire.preferredDefaultAudioSource). Read straight from Pipewire in FlyCard (Sys exposes only sinks).
- Already fine, verified by reading code and by the existing 33-check FlyTest (all 33 PASS on this branch, magma): Wi-Fi list/join with password/disconnect/forget (two-step confirm), Bluetooth list/connect, clipboard, capture modes, notifications Clear all and DND switch, Restart/Shut down double press, power button -> Bus.togglePower, Left/Right/End keys.
- Calendar: there is no calendar section in the flyout (the approved FxFlyout has none; the route "calendar" goes to Bus.openCalendar). Not added.
Tests: pv/FlyTest2.qml (6 checks, all PASS, both looks render); scenes FlyLive PV_VIEW=network PV_KBSEC=network shot at shots/FlyLive-magma.png.
Glyphs: FlyCard.symMap loads ~60 Papirus 16px symbolic files by path (wifi arcs, bluetooth, bell/dnd, night, volume x4, mic, airplane, eye, vpn, brightness, media prev/next/stop/record, speaker, headphones, card, mouse, keyboard, phone, computer, gamepad, image, camera, window, fullscreen, picker, lock, moon (sleep), reboot, battery, drive, 3 power profiles, check, pan-down) plus NYXUS-Dark play/pause/paste/chevron/shutdown. Replacement: NyxIcon house glyphs of the same names once Lane 1 hands back the shared component; the new Record-from rows reuse "mic"/"check" so they switch with the rest.
NOT TESTED in the fence: real Wi-Fi join / hidden join (stub nmcli only), real Pipewire inputs (no daemon in the fence: list stays empty, logged "Failed to connect pipewire context"), real Bluetooth, keyboard focus on the real layer, edge hover.
DECIDED FOR YOU: battery chip leads to POWER (not a popup); hidden-network form is inline.

## Job 3a: dialogs (commit 2704a06)
- FOUND: the "smaller buttons in the three-button dialog" = appkit/AskSheet.qml set `small: true` on every button (32 px tall in SetButton small), AppSheet used the normal size. Both now normal. Measured in pv/DlgTest.qml: every button in 2-, 3- and 4-button dialogs of both sheets is one height (32) (note: the Theme small/normal button heights are equal here; the width/type differed).
- FOUND: AppSheet used a RowLayout, so Cancel + three actions could run out of the 440 card: now a right-to-left Flow (wraps). Order shown: Cancel, tertiary, secondary, primary at right.
- FOUND: AskSheet warn text used Theme.paintLayers.magma[0] (a Magma colour even on Glacier): now Theme.warn.
- AppSheet, AskSheet, ToastCard, OsdCard, PowerMenu, AppWindow now use GlassEdgeFine (the shared GlassEdge is loaded by the bar/lock). Not visually re-compared against StToastProbe after the swap: re-gate toast/OSD.
- Tests: pv/DlgTest.qml 8/8 PASS (ice+magma render). Stand-in DiagnosticBus lacks logButton (harness warning only).
- Not tested: text field in AskSheet (it has none), real apps sheets.

## Job 3a: dialogs (commit 2704a06)
- FOUND: the smaller buttons in the three-button dialog: appkit/AskSheet.qml set `small: true` on every button, AppSheet used the normal size. Both now the normal size. pv/DlgTest.qml measures every button of 2-, 3- and 4-button dialogs of both sheets at one height.
- FOUND: AppSheet used a RowLayout, so Cancel + three actions could run out of the 440 card. Now a right-to-left Flow (wraps). Order: Cancel, tertiary, secondary, primary at the right.
- FOUND: AskSheet warn text used Theme.paintLayers.magma[0] (a Magma colour even on Glacier). Now Theme.warn.
- AppSheet, AskSheet, ToastCard, OsdCard, PowerMenu, AppWindow now use GlassEdgeFine (shared GlassEdge is loaded by bar/lock). Not re-compared against StToastProbe after the swap: re-gate toast and OSD.
- Tests: pv/DlgTest.qml 8/8 PASS (ice + magma render). Harness stand-in DiagnosticBus lacks logButton (warning only).
- Not tested: real apps' sheets; AskSheet has no text field.

## Job 2: right-click menus (commit f0e6094)
- FOUND: danger rows acted on one press (Delete permanently, Delete from history, Forget this network). MenuModel.needsConfirm + MenuCard: first press arms (label becomes "Confirm: ..."), second acts within 4 s, moving away disarms. Exempt: labels ending in an ellipsis (own dialog), Trash, sidebar, rows with confirm:false. Close and Restart shell are not matched.
- Already fine: enabled:false rows are dropped (MenuModel.tidy); Right/Left/Enter submenu keys.
- Tests: pv/MenuTest.qml 10/10 PASS (magma). NOT tested: submenu flip near the right screen edge; the real callers (desktop, taskbar, Start pins, widgets, Settings rows): the harness Menu is a stand-in and real ContextMenu.qml was not touched.

## Job 3b: power menu (commit 1caca96, WIP)
- The old PowerMenu was the submersion ceremony (risen seam, swirl, Font Awesome tiles, paintLayers.magma colours, a DISABLED Hibernate tile). Rebuilt as PowerCard.qml (new file) inside the same PanelWindow shell (layer, exclusive keyboard, linger, hibernate probe, commands unchanged). Floating card (StartSlab + GlassEdgeFine, r3), rows with glyph plates; Lock/Sleep act at once; Log out/Restart/Shut down ask inline (red row, Cancel + action button; Enter confirms, Esc cancels); Hibernate hidden when unavailable (reason stays in Settings > Power); click outside or Esc closes.
- Tests: pv/PowerTest.qml 11/11 PASS in ice and magma. Pictures pv-lane4/shots/PowerLive*.png, PowerAsk-ice.png: I did NOT look at them (paused first); they need an eye. No approved picture exists, so this stays WIP.
- Not tested: the real PanelWindow (keyboard grab, Bus.togglePower), real hibernate probe, the shader path from the card.
- Glyphs by path (Papirus 16 symbolic): lock, suspend, hibernate, log-out, reboot, shutdown -> house glyphs of the same names.

## Not started (paused): toast/OSD behaviour tests, widget column, app chrome
- Static: no literal colours in my files except WidgetColumn.qml:267 and :558 (white at 0.08/0.07 alpha, allowed neutral tints). Disabled controls found: PowerMenu Hibernate (fixed); nothing else found by grep.
- FlyCard.symMap loads from Papirus 16 symbolic by path (symDir file:///usr/share/icons/): wifi, wifi-4..0, wifi-off, wifi-lock, bt, bt-off, dnd, bell, night, vol-muted/low/mid/high, mic, mic-off, airplane, awake (eye), vpn, bright, prev, next, speaker, headphones, card, app, mouse, keyboard, phone, computer, pad, image, camera, record, stop, window, screen, picker, lock, sleep, restart, battery, drive, profile-power-saver/balanced/performance, check, down; and from NYXUS-Dark: play, pause, paste, chev, shutdown. House glyph: NyxIcon of the same name where NyxIcons.js has it, otherwise Lane 1 draws it.
- WidgetColumn.qml symMap (line 290): weather-clear, clear-night, few-clouds, few-clouds-night, overcast, fog, showers-scattered, showers, snow, storm, windy, severe-alert, prev, next -> house weather glyphs (Lane 1) and the same prev/next.
- OsdGlyph draws its own glyphs (no path load).

## Change requests
1. Live qmldir: add `PowerCard 1.0 PowerCard.qml`.
2. Sys.qml (optional): a hidden-network join kind with `hidden yes`; an audioSources list and setSource so FlyCard need not read Pipewire itself.
3. Harness stand-in DiagnosticBus: add logButton.

## Could not test in the fence (all jobs)
Real compositor, real notifications, real Wi-Fi/Bluetooth/Pipewire devices, real pointer on the live layer, edge hover, multi-monitor, Glacier on the live shell (ice renders only).

## DECIDED FOR YOU
Confirm-before-destroy on menus is name based (list above). Power menu Hibernate is hidden, not disabled. Battery chip leads to POWER.
