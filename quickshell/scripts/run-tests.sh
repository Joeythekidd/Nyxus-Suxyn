#!/bin/bash
# run-tests.sh [--list] [--only NAME[,NAME]] [--baseline FILE] [ROOT]  -- ONE hermetic runner for every runnable test in tests/.
#
# Each test runs inside bubblewrap: read-only filesystem, no network (--unshare-net), own PID space, empty /run (no
# D-Bus, no PipeWire socket), empty /run and /mnt, a scratch HOME, env -i, and a PATH of log-only stand-ins for every radio /
# power / sound / root tool (rfkill nmcli iwctl bluetoothctl upower powerprofilesctl systemd-inhibit udisksctl systemctl
# loginctl pactl wpctl playerctl brightnessctl hyprctl pkexec firewall-cmd ...) in front of the normal system dirs.
# Nothing is written to ~/.config, the tree or any live service.
#
# Output: one line per test:  PASS | FAIL | SKIP(reason) | KNOWN-FAIL(reason) | FIXED(baseline entry no longer needed)
# Exit 0 only when every test either passed, is SKIPped with a stated reason, or is a KNOWN-FAIL listed in
# scripts/tests-baseline.txt (ratchet: a baselined test that now passes is reported FIXED and FAILS the run until its
# line is removed, so the list can only shrink). A tests/ entry that is neither in the manifest below nor a helper
# fails the run: a new test can never be silently ungated.
# A name that starts with ../ is a test the repository keeps beside the shell, for a tool in bin/ and the pages that show
# it. It runs in a checkout and fails the run if it is missing there. The live shell folder has nothing beside it, so
# there it is SKIPped, with that reason.
# Env: RUN_TESTS_TMP (scratch parent), RUN_TESTS_TIMEOUT (per test, default 300 s), RUN_TESTS_EXTRA (a manifest file
# of extra "name|mode|command" lines, used by the gate self-test to plant a failing test).
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIST=0; ONLY=""; BASE=""
while [ $# -gt 0 ]; do case "$1" in
  --list) LIST=1; shift;; --only) ONLY="$2"; shift 2;; --baseline) BASE="$2"; shift 2;; *) break;; esac; done
ROOT="$(cd "${1:-$HERE/..}" && pwd)"
[ -n "$BASE" ] || BASE="$HERE/tests-baseline.txt"
cd "$ROOT" || exit 2

# ---- manifest: name | mode | command (@TREE = tree root, @CERTS = test CA dir, @W = per-test scratch dir)
# mode: run = gated; rw = gated, system dirs writable by permission only (see run_one); sealed = gated with the stand-in dir as the whole PATH;  skip = not runnable here, the "command" field is the stated reason
M=(
# slowest first, so the parallel workers finish together
'../tests/test_security_shield.py|run|python3 -B ../tests/test_security_shield.py'
'../tests/test_t0305_hw_fallback.py|run|python3 -B ../tests/test_t0305_hw_fallback.py'
'test_repo_clean.py|run|python3 -I tests/test_repo_clean.py @TREE'
'test_nearby_hostile.py|run|python3 -I tests/test_nearby_hostile.py'
'test_bt_scan.py|run|python3 tests/test_bt_scan.py'
'test_files_undo.py|run|python3 tests/test_files_undo.py'
'test_nearby_io.py|run|python3 tests/test_nearby_io.py'
'test-accesskeys-r2.py|run|python3 -I tests/test-accesskeys-r2.py @TREE'
'test_bt_agent.py|run|python3 tests/test_bt_agent.py'
'test_polkit_agent_start.py|run|python3 -I tests/test_polkit_agent_start.py'
'test_store_seal.py|rw|python3 -m unittest tests.test_store_seal'
'test-accesskeys-daemon.py|run|python3 -I tests/test-accesskeys-daemon.py'
'test_font_studio.py|run|python3 tests/test_font_studio.py'
'test_wave2_apps_cleanmode.py|run|python3 -I tests/test_wave2_apps_cleanmode.py @TREE'
'test_about_model.js|run|node tests/test_about_model.js'
'test_account_presets.js|run|node tests/test_account_presets.js'
'test_away_rule.js|run|node tests/test_away_rule.js'
'test_bluetooth_glyph_alias.js|run|node tests/test_bluetooth_glyph_alias.js'
'test_bt_model.js|run|node tests/test_bt_model.js'
'test_editor_syntax.js|run|node tests/test_editor_syntax.js'
'test_health_gate.js|run|node tests/test_health_gate.js'
'test_mail_logic.js|run|node tests/test_mail_logic.js'
'test_net_logic.js|run|node tests/test_net_logic.js'
'test_notes_model.js|run|node tests/test_notes_model.js'
'test_notes_tables.js|run|node tests/test_notes_tables.js'
'test_notify_rules.js|run|node tests/test_notify_rules.js'
'test_photos_history.js|run|node tests/test_photos_history.js'
'test_settings_migration.js|run|node tests/test_settings_migration.js'
'test_vitals_model.js|run|node tests/test_vitals_model.js'
'test-accesskeys.py|run|python3 -I tests/test-accesskeys.py'
'test_apps_b.py|run|python3 tests/test_apps_b.py'
'test_apps_v2_craft.py|run|python3 tests/test_apps_v2_craft.py @TREE'
'test_browser_io.py|run|python3 -m unittest tests/test_browser_io.py'
'test_calendar_deep.py|run|python3 tests/test_calendar_deep.py @TREE'
'test_calendar_security.py|sealed|python3 tests/test_calendar_security.py @TREE @CERTS'
'test_calendar_sync.py|sealed|python3 tests/test_calendar_sync.py @TREE @CERTS'
'test_calendars.py|run|python3 tests/test_calendars.py @TREE'
'test_check_contrast.py|run|python3 -I tests/test_check_contrast.py'
'test_check_corners.py|run|python3 -I tests/test_check_corners.py'
'test_check_fields.py|run|python3 -I tests/test_check_fields.py'
'test_check_settings_index.py|run|python3 -I tests/test_check_settings_index.py'
'test_check_one_surface.py|run|python3 -I tests/test_check_one_surface.py'
'test_check_fonts.py|run|python3 -I tests/test_check_fonts.py'
'test_check_plaintext.py|run|python3 -I tests/test_check_plaintext.py'
'test_check_scale.py|run|python3 -I tests/test_check_scale.py'
'test_clipboard_visible.py|run|python3 -I tests/test_clipboard_visible.py'
'test_clip_private.py|run|python3 -I tests/test_clip_private.py'
'test_default_apps.py|run|python3 -I tests/test_default_apps.py'
'test_editor_io.py|run|python3 tests/test_editor_io.py'
'test_t0246_editor_keeps_text.py|run|python3 -I -B tests/test_t0246_editor_keeps_text.py @TREE AM'
'test_t0247_editor_answers.py|run|python3 -I -B tests/test_t0247_editor_answers.py @TREE'
'test_t0247_editor_copies.py|run|python3 -I -B tests/test_t0247_editor_copies.py @TREE'
'test_files_drives.py|run|python3 tests/test_files_drives.py'
'test_files_finish.py|run|python3 tests/test_files_finish.py'
'test_hwtier.py|run|python3 -I tests/test_hwtier.py'
'test_help_tips.py|run|python3 -I tests/test_help_tips.py'
'test_t0270_help_shown.py|run|python3 -I -B tests/test_t0270_help_shown.py @TREE'
'test_t0276_help_faults.py|run|python3 -I -B tests/test_t0276_help_faults.py @TREE'
'test_t0265_calendar_reader.py|run|python3 -B tests/test_t0265_calendar_reader.py'
'test_t0276_calendar_faults.py|run|python3 -B tests/test_t0276_calendar_faults.py'
'test_t0276_calendar_unread.py|run|python3 -B tests/test_t0276_calendar_unread.py'
'test_t0276_sizes.py|run|python3 -B tests/test_t0276_sizes.py'
'test_t0317_corner_art.py|run|python3 -B tests/test_t0317_corner_art.py'
'test_t0317_terminal_page.py|run|python3 -B tests/test_t0317_terminal_page.py'
'test_t0321_mediatone_eq.py|run|python3 -I -B tests/test_t0321_mediatone_eq.py @TREE'
'test_t0248_top_drop.py|run|python3 -B tests/test_t0248_top_drop.py'
'test_t0276_screenshot_faults.py|run|python3 -B tests/test_t0276_screenshot_faults.py'
'test_t0295_power_job_guard.py|run|python3 -B tests/test_t0295_power_job_guard.py @TREE'
'test_t0296_storage_stalls.py|run|python3 -I -B tests/test_t0296_storage_stalls.py @TREE'
'test_lock_release.py|run|python3 -I tests/test_lock_release.py'
'test_mail_io.py|run|python3 tests/test_mail_io.py'
'test_mail_io2.py|run|python3 tests/test_mail_io2.py'
'test_media_automixes.py|run|python3 tests/test_media_automixes.py @TREE'
'test_t0261_media_brain.py|run|python3 -I -B tests/test_t0261_media_brain.py @TREE'
'test_t0275_media_upgrade.py|run|python3 -I -B tests/test_t0275_media_upgrade.py @TREE'
'test_t0279_media_ends.py|run|python3 -I -B tests/test_t0279_media_ends.py @TREE'
'test_beat_one_ear.py|run|python3 -B tests/test_beat_one_ear.py @TREE'
'test_t0297_screens_off.py|run|python3 -B tests/test_t0297_screens_off.py @TREE'
'test_ee_preset_right_block.py|run|python3 -I tests/test_ee_preset_right_block.py @TREE'
'test_music_lookups_switch.py|run|python3 tests/test_music_lookups_switch.py'
'test_net_io.py|run|python3 tests/test_net_io.py'
'test_notes_io.py|run|python3 tests/test_notes_io.py @TREE'
'test_notes_media.py|run|python3 tests/test_notes_media.py @TREE'
'test_notes_recover_race.py|run|python3 tests/test_notes_recover_race.py'
'test_photos_prefs.py|run|python3 tests/test_photos_prefs.py'
'test_photos_print.py|run|python3 tests/test_photos_print.py'
'test_t0264_mail_look.py|run|python3 -B tests/test_t0264_mail_look.py'
'test_t0264_notes_look.py|run|python3 -B tests/test_t0264_notes_look.py'
'test_t0269_mail_keeps.py|run|python3 -B tests/test_t0269_mail_keeps.py'
'test_t0269_mail_sends.py|run|python3 -B tests/test_t0269_mail_sends.py'
'test_t0269_mail_window.py|run|python3 -B tests/test_t0269_mail_window.py'
'test_t0269_mail_told.py|run|python3 -B tests/test_t0269_mail_told.py'
'test_t0269_notes_keeps.py|run|python3 -B tests/test_t0269_notes_keeps.py'
'test_t0269_notes_window.py|run|python3 -B tests/test_t0269_notes_window.py'
'test_t0161_photoedit.py|run|python3 tests/test_t0161_photoedit.py'
'test_phone_organizer.py|run|python3 tests/test_phone_organizer.py'
'test_pick_close_q001f.py|run|python3 -I tests/test_pick_close_q001f.py'
'test_privacy_gates.py|run|python3 tests/test_privacy_gates.py'
'test_privacy_watch.py|run|python3 tests/test_privacy_watch.py'
'test_scrollcap.py|run|python3 tests/test_scrollcap.py'
'test_sec_minors_1211.py|run|python3 tests/test_sec_minors_1211.py'
'test_screensaver_gallery.py|run|python3 -B tests/test_screensaver_gallery.py'
'test_server_uri.py|run|python3 tests/test_server_uri.py'
'test_snapshots_io.py|run|python3 -I tests/test_snapshots_io.py'
'test_start_disks_tile.py|run|python3 tests/test_start_disks_tile.py'
'test_store_aur_sign.py|run|python3 tests/test_store_aur_sign.py'
'test_store_downgrade.py|run|python3 -I tests/test_store_downgrade.py'
'test_store_q021.py|run|python3 -m unittest tests.test_store_q021'
'test_store_finish.py|run|python3 -m unittest tests.test_store_finish'
'test_stubs_r2_1211.py|run|python3 -I tests/test_stubs_r2_1211.py @TREE'
'test_terminal_io.py|run|python3 -m unittest tests/test_terminal_io.py'
'test_updates_io.py|run|python3 tests/test_updates_io.py'
'test_weather_v2.py|run|python3 -I tests/test_weather_v2.py'
'swirl_pressure_bits.py|run|python3 tests/swirl_pressure_bits.py'
'test_fable_swirls_4k.py|run|python3 -B tests/test_fable_swirls_4k.py'
'test_fable_4k_swirl_engine.py|run|python3 -B tests/test_fable_4k_swirl_engine.py'
'test_fable_4k_sky_final.py|run|python3 -B tests/test_fable_4k_sky_final.py'
'test_planet_sky.py|run|python3 -B tests/test_planet_sky.py'
'test_fable_centerpiece_c.py|run|python3 -B tests/test_fable_centerpiece_c.py @TREE'
'test_fable_centerpiece_pim.py|run|python3 -B tests/test_fable_centerpiece_pim.py @TREE'
'test_fable_centerpiece_tools.py|run|python3 -B tests/test_fable_centerpiece_tools.py @TREE'
'test_t0145_apps_a.py|run|python3 -B tests/test_t0145_apps_a.py @TREE'
'test_t0266_shot_shown.py|run|python3 -I -B tests/test_t0266_shot_shown.py @TREE'
'test_t0144_settings_stages.py|run|python3 -B tests/test_t0144_settings_stages.py @TREE'
'test_t0146_settings_stages.py|run|python3 -B tests/test_t0146_settings_stages.py @TREE'
'test_t0146_r2.py|run|python3 -B tests/test_t0146_r2.py @TREE'
'test_t0146_r3.py|run|python3 -B tests/test_t0146_r3.py @TREE'
'test_t0166_settings_colour.py|run|python3 -B tests/test_t0166_settings_colour.py'
'test_t0175_settings_signs.py|run|python3 -B tests/test_t0175_settings_signs.py'
'test_t0246_calc_archive_shown.py|run|python3 -I -B tests/test_t0246_calc_archive_shown.py @TREE'
'test_t0179_settings_white.py|run|python3 -B tests/test_t0179_settings_white.py'
'test_files_media_polish.py|run|python3 -B tests/test_files_media_polish.py'
'test_t0147_apps_b.py|run|python3 -B tests/test_t0147_apps_b.py @TREE'
'test_t0147_r2.py|run|python3 -B tests/test_t0147_r2.py @TREE'
'test_t0256_one_widget_style.py|run|python3 -I -B tests/test_t0256_one_widget_style.py @TREE'
'test_t0259_photo_day.py|run|python3 -I -B tests/test_t0259_photo_day.py @TREE'
'test_t0229_updates_honest.py|run|python3 -I -B tests/test_t0229_updates_honest.py @TREE'
'test_t0229_firewall_honest.py|run|python3 -I -B tests/test_t0229_firewall_honest.py @TREE'
'test_t0229_storage_honest.py|run|python3 -I -B tests/test_t0229_storage_honest.py @TREE'
'test_t0239_pages_shown.py|run|python3 -I -B tests/test_t0239_pages_shown.py @TREE'
'test_t0242_pages2_shown.py|run|python3 -I -B tests/test_t0242_pages2_shown.py @TREE'
'test_t0243_pages3_shown.py|run|python3 -I -B tests/test_t0243_pages3_shown.py @TREE'
'test_t0243_repairs.py|run|python3 -I -B tests/test_t0243_repairs.py @TREE'
'test_t0244_pages4_shown.py|run|python3 -B tests/test_t0244_pages4_shown.py @TREE'
'test_t0244_pages4_truth.py|run|python3 -B tests/test_t0244_pages4_truth.py @TREE'
'test_t0229_clock_band_icon.py|run|python3 -I -B tests/test_t0229_clock_band_icon.py'
'test_t0229_bin_exact.py|run|python3 -I -B tests/test_t0229_bin_exact.py @TREE'
'test_t0229_bin_words.py|run|python3 -I -B tests/test_t0229_bin_words.py @TREE'
'test_t0229_photos_states.py|run|python3 -I -B tests/test_t0229_photos_states.py @TREE'
'test_t0252_pages5_shown.py|run|python3 -I -B tests/test_t0252_pages5_shown.py @TREE'
'test_t0252_phone_watch.py|run|python3 -I -B tests/test_t0252_phone_watch.py @TREE'
'test_t0805_phone_tiles.py|run|python3 -I -B tests/test_t0805_phone_tiles.py @TREE'
'test_t0805_photos_sections.py|run|python3 -I -B tests/test_t0805_photos_sections.py @TREE'
'test_t0812_phone_shown.py|run|python3 -I -B tests/test_t0812_phone_shown.py @TREE'
'test_t0812_photos_shown.py|run|python3 -I -B tests/test_t0812_photos_shown.py @TREE'
'test_t0826_photos_overlap.py|run|python3 -I -B tests/test_t0826_photos_overlap.py @TREE'
'test_t0257_icons_painted.py|run|python3 -I -B tests/test_t0257_icons_painted.py @TREE'
'test_t0243_repairs_clock.py|run|python3 -I -B tests/test_t0243_repairs_clock.py @TREE'
'test_t0272_settings_media.py|run|python3 -I -B tests/test_t0272_settings_media.py @TREE'
'test_t0260_drives_plan.py|run|python3 -I -B tests/test_t0260_drives_plan.py @TREE'
'test_t0246_hardware_ring.py|run|python3 -B tests/test_t0246_hardware_ring.py @TREE'
'test_t0258_media_shown.py|run|python3 -B tests/test_t0258_media_shown.py @TREE'
'test_t0279_media_window.py|run|python3 -I -B tests/test_t0279_media_window.py @TREE'
'test-a11y-installer.sh|run|bash tests/test-a11y-installer.sh @W/a11y'
'test-mono-audio.sh|skip|needs a private PipeWire daemon set (pipewire/wireplumber) and a writable runtime dir; audio tools are fenced off here'
'CalDeepTest.qml|skip|QtTest harness that hosts the real CalendarApp: needs the sealed Quickshell fence (fence/run-*.sh), a display and the fence lock'
'CalendarTest.qml|skip|QtTest harness that hosts the real CalendarApp: needs the sealed Quickshell fence, a display and the fence lock'
'CalGridTest.qml|skip|QtTest harness for CalTimeGrid: needs the sealed Quickshell fence and a display'
)
# files in tests/ that are helpers/fixtures, not tests (never run on their own)
HELPERS='t0265_room.py fake_bluez.py fake_bluez_radio.py fake_mail.py fixtures stubs'
[ -n "${RUN_TESTS_EXTRA:-}" ] && while IFS= read -r l; do [ -n "$l" ] && M+=("$l"); done < "$RUN_TESTS_EXTRA"

# ---- coverage: every tests/ entry must be in the manifest or a helper
rc=0
declare -A known
for e in "${M[@]}"; do known["${e%%|*}"]=1; done
for h in $HELPERS; do known[$h]=1; done
for f in tests/*; do b=${f#tests/}; [ -n "${known[$b]:-}" ] || { echo "FAIL  $b: in tests/ but not in scripts/run-tests.sh manifest (add it, or list it as a helper)"; rc=1; }; done
for k in "${!known[@]}"; do
  case "$k" in ../*) p="$k"; [ -d "${k%/*}" ] || continue;; *) p="tests/$k";; esac        # ../ = beside the shell, only in a checkout
  [ -e "$p" ] || [ -n "${RUN_TESTS_EXTRA:-}" ] || { echo "FAIL  manifest names $p which does not exist"; rc=1; }
done

declare -A base
if [ -f "$BASE" ]; then
  while IFS='|' read -r n why; do case "$n" in ''|'#'*) continue;; esac; base["$n"]="$why"; done < "$BASE"
fi

command -v bwrap >/dev/null || { echo "FAIL  bwrap missing: hermetic sandbox unavailable (refusing to run tests unsealed)"; exit 1; }
PARENT="${RUN_TESTS_TMP:-${TMPDIR:-$HOME/.nyxus/agent-state/scratch}}"; mkdir -p "$PARENT"
S="$(mktemp -d "$PARENT/run-tests.XXXXXX")" || exit 2
trap 'rm -rf "$S"' EXIT
TO="${RUN_TESTS_TIMEOUT:-300}"

# log-only stand-ins (agent-harness-fence): exit 127, log the call, never touch the machine
mkdir -p "$S/stub"
for t in rfkill nmcli iwctl bluetoothctl upower powerprofilesctl systemd-inhibit udisksctl systemctl loginctl pactl wpctl \
         playerctl brightnessctl hyprctl pkexec firewall-cmd busctl gdbus paccache pacman yay makepkg notify-send xdg-open; do
  printf '#!/bin/sh\necho "$0 $*" >> "${STUB_LOG:-/dev/null}"\nexit 127\n' > "$S/stub/$t"; chmod +x "$S/stub/$t"
done
# throwaway test CA for the loopback https tests (never installed anywhere)
CERTS="$S/certs"
bash "$ROOT/tests/fixtures/mkcert.sh" "$CERTS" >"$S/mkcert.out" 2>&1 || echo "note: mkcert failed ($(tail -1 "$S/mkcert.out")); https tests will fail"

JOBS="${RUN_TESTS_JOBS:-6}"
mkdir -p "$S/res"
# one test, one sealed sandbox; writes $S/res/<idx>.rc and .out
run_one() {
  local idx="$1" name="$2" mode="$3" cmd="$4" W c path
  # the per-test scratch dir is mounted at a SHORT fixed path (unix socket names are limited to 108 bytes; a few
  # tests also insist HOME contains /scratch/)
  local RW="$S/w/$idx" W="/mnt/scratch/t"; mkdir -p "$RW/home" "$RW/rt"
  c="${cmd//@TREE/$ROOT}"; c="${c//@CERTS/$CERTS}"; c="${c//@W/$W}"
  path="$S/stub:/usr/bin:/bin"
  # sealed: the stand-in dir is the WHOLE path (the test asserts /usr/bin is not on it); python is named absolutely
  if [ "$mode" = sealed ]; then path="$ROOT/tests/stubs:$S/stub"; c="${c/#python3//usr/bin/python3}"; fi
  # rw: for the one test that proves a Landlock seal answers EACCES (a read-only mount would answer EROFS and hide
  # whether the seal held): system dirs stay writable only as far as file permissions allow, the real $HOME is
  # replaced by an empty tmpfs and the tree is read-only
  local -a bwrap_base=(--ro-bind / /)
  [ "$mode" = rw ] && bwrap_base=(--bind / / --tmpfs "$HOME" --ro-bind "$ROOT" "$ROOT" --bind "$S" "$S")
  local t0; t0=$(date +%s)
  # shellcheck disable=SC2086
  timeout "$TO" bwrap "${bwrap_base[@]}" --dev /dev --proc /proc --tmpfs /run --tmpfs /mnt --bind "$RW" "$W" \
      --unshare-net --unshare-pid --unshare-ipc --unshare-uts --die-with-parent --chdir "$ROOT" \
      env -i HOME="$W/home" TMPDIR="$W" XDG_CONFIG_HOME="$W/home/.config" XDG_DATA_HOME="$W/home/.local/share" \
      XDG_CACHE_HOME="$W/home/.cache" XDG_STATE_HOME="$W/home/.local/state" XDG_RUNTIME_DIR="$W/rt" \
      PATH="$path" LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 STUB_LOG="$W/stub.log" \
      DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent \
      SSL_CERT_FILE="$CERTS/ca.pem" NYX_TEST_CERTS="$CERTS" \
      $c >"$S/res/$idx.out" 2>&1 </dev/null
  echo "$? $(( $(date +%s) - t0 ))" > "$S/res/$idx.rc"
}
idx=0; declare -a order
for e in "${M[@]}"; do
  IFS='|' read -r name mode cmd <<<"$e"
  [ -z "$ONLY" ] || [[ ",$ONLY," == *",$name,"* ]] || continue
  case "$name" in ../*) [ -d "${name%/*}" ] || { mode=skip; cmd="the repository keeps it beside the shell, and there is no ${name%/*} next to this tree"; };; esac
  idx=$((idx+1)); order[$idx]="$name|$mode|$cmd"
  if [ "$LIST" = 1 ]; then echo "$mode  $name  $cmd"; continue; fi
  [ "$mode" = skip ] && continue
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n; done
  run_one "$idx" "$name" "$mode" "$cmd" &
done
wait
[ "$LIST" = 1 ] && exit $rc

npass=0; nfail=0; nskip=0; nknown=0; nfixed=0
for i in $(seq 1 "$idx"); do
  IFS='|' read -r name mode cmd <<<"${order[$i]}"
  if [ "$mode" = skip ]; then echo "SKIP  $name: $cmd"; nskip=$((nskip+1)); continue; fi
  read -r st dt < "$S/res/$i.rc"; out="$S/res/$i.out"
  if [ "$st" -eq 77 ]; then echo "SKIP  $name: the test reported its own prerequisites missing ($(tail -1 "$out" | cut -c1-120))"; nskip=$((nskip+1)); continue; fi
  if [ "$st" -eq 0 ]; then
    if [ -n "${base[$name]:-}" ]; then echo "FIXED $name: passes now, remove it from $(basename "$BASE") (${dt}s)"; nfixed=$((nfixed+1)); rc=1
    else echo "PASS  $name (${dt}s)"; npass=$((npass+1)); fi
  else
    last=$(grep -v '^\s*$' "$out" | tail -1 | cut -c1-160)
    if [ -n "${base[$name]:-}" ]; then echo "KNOWN-FAIL $name: ${base[$name]}"; nknown=$((nknown+1))
    else echo "FAIL  $name (exit $st$([ "$st" -eq 124 ] && echo ', timed out'), ${dt}s): $last"; grep -v '^\s*$' "$out" | tail -8 | sed 's/^/        | /'; nfail=$((nfail+1)); rc=1; fi
  fi
done
echo "run-tests: pass $npass, fail $nfail, known-fail $nknown, fixed-needs-unlist $nfixed, skip $nskip"
exit $rc
