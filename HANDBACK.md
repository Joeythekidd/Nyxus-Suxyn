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
