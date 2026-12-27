#!/usr/bin/env bash
# Regression test for T-0018 / P1-UX1 (4 Fresh-Install Daily-Driver Bugs):
#   1. Media app v1.0 QML default, file-open IPC forwarding, desktop WMClass & Launcher @media
#   2. Pointer size slider works on fresh installs (empty cursor_theme / "System default")
#   3. Quick-Settings Project tile works on dual-monitor desktops and hides on single-monitor desktops
#   4. Touchpad natural-scroll default (false, matching hyprland.conf) & complete SetPageMouse reset keys
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test-p1-ux1.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()   { echo "PASS  $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL  $*"; FAIL=$((FAIL + 1)); }

# ── 1. Media App File-Open & v1.0 QML Default ──────────────────────────────

if bash -n "${ROOT}/bin/nyxus-media"; then
    ok "bin/nyxus-media passes bash -n"
else
    fail "bin/nyxus-media failed bash -n"
fi

if [[ -x "${ROOT}/bin/nyxus-media" ]]; then
    ok "bin/nyxus-media is executable"
else
    fail "bin/nyxus-media is not executable"
fi

MOCK_BIN="${TMP}/mock-bin"
FAKE_HOME="${TMP}/fake-home"
FAKE_REPO="${TMP}/fake-repo"
WORKDIR="${TMP}/work"
QS_LOG="${TMP}/qs.log"
ENGINE_LOG="${TMP}/engine.log"
mkdir -p "${MOCK_BIN}" "${FAKE_HOME}" "${FAKE_REPO}/engine" "${WORKDIR}/sub"

cat > "${MOCK_BIN}/qs" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
{
    printf '%s' "$#"
    for arg in "$@"; do
        printf '\t%s' "${arg}"
    done
    printf '\n'
} >> "${MOCK_QS_LOG}"
if [[ "${MOCK_QS_MODE:-ok}" == "notarget" ]]; then
    echo "Target not found."
    exit 0
elif [[ "${MOCK_QS_MODE:-ok}" == "fail" ]]; then
    echo "No running instances" >&2
    exit 1
fi
if [[ "${4:-}" == "play" ]]; then
    echo "playing"
else
    echo "media"
fi
EOF
chmod +x "${MOCK_BIN}/qs"

cat > "${MOCK_BIN}/fake-engine" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'QT_QPA_PLATFORM=%s' "${QT_QPA_PLATFORM:-}" >> "${MOCK_ENGINE_LOG}"
for arg in "$@"; do
    printf '\t%s' "${arg}" >> "${MOCK_ENGINE_LOG}"
done
printf '\n' >> "${MOCK_ENGINE_LOG}"
echo "engine-ok"
EOF
chmod +x "${MOCK_BIN}/fake-engine"

run_media() {
    : > "${QS_LOG}"
    (
        cd "${WORKDIR}"
        HOME="${FAKE_HOME}" \
        NYXUS_REPO="${FAKE_REPO}" \
        NYXUS_MEDIA_APP="${TMP}/nonexistent-engine" \
        MOCK_QS_LOG="${QS_LOG}" \
        MOCK_QS_MODE="${MOCK_QS_MODE:-ok}" \
        PATH="${MOCK_BIN}:${PATH}" \
        "${ROOT}/bin/nyxus-media" "$@"
    )
}

# 1a. Default invocation when engine/ exists without a compiled binary must NOT exit 127
out_1a="$(run_media)"
if [[ "${out_1a}" == "media" ]] && grep -qx $'4\tipc\tcall\tmedia\tengage' "${QS_LOG}"; then
    ok "nyxus-media default opens QML Media via engage even when engine/ dir exists unbuilt"
else
    fail "nyxus-media default unexpected output='${out_1a}' log='$(cat "${QS_LOG}")'"
fi

# 1b. --shell with no args
out_1b="$(run_media --shell)"
if [[ "${out_1b}" == "media" ]] && grep -qx $'4\tipc\tcall\tmedia\tengage' "${QS_LOG}"; then
    ok "nyxus-media --shell routes to engage"
else
    fail "nyxus-media --shell unexpected output='${out_1b}' log='$(cat "${QS_LOG}")'"
fi

# 1c. Single relative file with spaces -> engage + play <abs path> as single arg
out_1c="$(run_media "My Song (Live).mp3")"
expected_1c="${WORKDIR}/My Song (Live).mp3"
line1_1c="$(sed -n '1p' "${QS_LOG}")"
line2_1c="$(sed -n '2p' "${QS_LOG}")"
if [[ "${out_1c}" == "playing" && "${line1_1c}" == $'4\tipc\tcall\tmedia\tengage' && "${line2_1c}" == $'5\tipc\tcall\tmedia\tplay\t'"${expected_1c}" ]]; then
    ok "nyxus-media forwards single relative file path with spaces via play"
else
    fail "nyxus-media single file mismatch out='${out_1c}' l1='${line1_1c}' l2='${line2_1c}'"
fi

# 1d. Multiple files + file:// URI + stream URL -> pipe-joined single arg matching Media.qml play()
out_1d="$(run_media "Track 01.mp3" "./sub/Track 02.flac" "file:///tmp/My%20Music/Song%20%251.ogg" "https://radio.example/live.opus")"
expected_1d="${WORKDIR}/Track 01.mp3|${WORKDIR}/sub/Track 02.flac|/tmp/My Music/Song %1.ogg|https://radio.example/live.opus"
line2_1d="$(sed -n '2p' "${QS_LOG}")"
if [[ "${out_1d}" == "playing" && "${line2_1d}" == $'5\tipc\tcall\tmedia\tplay\t'"${expected_1d}" ]]; then
    ok "nyxus-media joins multiple paths/URIs with '|' for Media.qml play()"
else
    fail "nyxus-media multi-file mismatch out='${out_1d}' l2='${line2_1d}' expected='${expected_1d}'"
fi

# 1e. --shell with file arg and -- separator with leading-dash filename
out_1e="$(run_media --shell -- "-leading-dash.mp3")"
expected_1e="${WORKDIR}/-leading-dash.mp3"
line2_1e="$(sed -n '2p' "${QS_LOG}")"
if [[ "${out_1e}" == "playing" && "${line2_1e}" == $'5\tipc\tcall\tmedia\tplay\t'"${expected_1e}" ]]; then
    ok "nyxus-media handles --shell and -- separator for leading-dash files"
else
    fail "nyxus-media --shell -- mismatch out='${out_1e}' l2='${line2_1e}'"
fi

# 1f. --engine opt-in: fails 127 when unbuilt, runs engine with xcb when built
rc_1f=0
err_1f="$(run_media --engine 2>&1)" || rc_1f=$?
if [[ "${rc_1f}" -eq 127 && "${err_1f}" == *"not installed"* ]]; then
    ok "nyxus-media --engine exits 127 with clear message when C++ binary is absent"
else
    fail "nyxus-media --engine absent rc=${rc_1f} err='${err_1f}'"
fi

: > "${ENGINE_LOG}"
out_1g="$(QT_QPA_PLATFORM="" HOME="${FAKE_HOME}" NYXUS_REPO="${FAKE_REPO}" NYXUS_MEDIA_APP="${MOCK_BIN}/fake-engine" MOCK_ENGINE_LOG="${ENGINE_LOG}" "${ROOT}/bin/nyxus-media" --engine "album.flac")"
if [[ "${out_1g}" == "engine-ok" ]] && grep -qx $'QT_QPA_PLATFORM=xcb\talbum.flac' "${ENGINE_LOG}"; then
    ok "nyxus-media --engine launches compiled binary with QT_QPA_PLATFORM=xcb and forwards args"
else
    fail "nyxus-media --engine present out='${out_1g}' log='$(cat "${ENGINE_LOG}")'"
fi

# 1h. --version works without compiled C++ engine
out_1h="$(run_media --version)"
if [[ "${out_1h}" == *"nyxus-media"* ]]; then
    ok "nyxus-media --version succeeds without compiled C++ binary"
else
    fail "nyxus-media --version unexpected output='${out_1h}'"
fi

# 1i. Target not found & qs failure propagate non-zero exit codes
rc_1i=0
err_1i="$(MOCK_QS_MODE=notarget run_media 2>&1)" || rc_1i=$?
if [[ "${rc_1i}" -eq 2 && "${err_1i}" == *"no 'media' target"* ]]; then
    ok "nyxus-media exits 2 when shell lacks 'media' target"
else
    fail "nyxus-media notarget rc=${rc_1i} err='${err_1i}'"
fi

rc_1j=0
err_1j="$(MOCK_QS_MODE=fail run_media 2>&1)" || rc_1j=$?
if [[ "${rc_1j}" -eq 1 && "${err_1j}" == *"No running instances"* ]]; then
    ok "nyxus-media propagates qs failure exit code cleanly"
else
    fail "nyxus-media qs fail rc=${rc_1j} err='${err_1j}'"
fi

# 1k. Desktop file & Launcher.qml checks
python3 - "${ROOT}" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
desktop = (root / "applications" / "nyxus-media.desktop").read_text(encoding="utf-8")
assert re.search(r"^Exec=nyxus-media %F$", desktop, re.M), "nyxus-media.desktop must keep Exec=nyxus-media %F"
assert re.search(r"^StartupWMClass=org\.quickshell$", desktop, re.M), "nyxus-media.desktop must set StartupWMClass=org.quickshell"

launcher = (root / "quickshell" / "Launcher.qml").read_text(encoding="utf-8")
m_roster = re.search(r'name:\s*qsTr\("Media"\)[^\n]*exec:\s*"([^"]+)"', launcher)
assert m_roster and m_roster.group(1) == "@media", f"Launcher shippedRoster Media exec must be @media, got {m_roster}"
m_pins = re.search(r'readonly property var pinDefault:\s*\[([^\]]+)\]', launcher, re.S)
assert m_pins and '"@media"' in m_pins.group(1) and '"nyxus-media"' not in m_pins.group(1), "Launcher pinDefault must use @media"

media_qml = (root / "quickshell" / "Media.qml").read_text(encoding="utf-8")
assert 'function play(paths: string): string { win.playPaths(paths.split("|")' in media_qml, "Media.qml play() IPC contract changed"
print("PASS  nyxus-media.desktop and Launcher.qml match v1.0 QML Media contract")
PY

# 1l. Bus.qml openMedia/toggleMedia + Media.qml _raiseFull behavioral test (no close-reopen flash / no execDetached)
node - "${ROOT}/quickshell/Bus.qml" "${ROOT}/quickshell/Media.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const busSrc = fs.readFileSync(process.argv[2], "utf8");
const mediaSrc = fs.readFileSync(process.argv[3], "utf8");

assert(/signal\s+mediaRequested\(\)/.test(busSrc), "Bus.qml must declare signal mediaRequested()");
const openMatch = busSrc.match(/function openMedia\(\)\s*\{([\s\S]*?)\n    \}/);
const toggleMatch = busSrc.match(/function toggleMedia\(\)\s*\{([\s\S]*?)\n    \}/);
assert(openMatch && toggleMatch, "Bus.qml must define openMedia() and toggleMedia()");
assert(!openMatch[1].includes("execDetached"), "Bus.openMedia() must not execDetached nyxus-media");
assert(!openMatch[1].includes("mediaOpen = false"), "Bus.openMedia() must not set mediaOpen = false");

const raiseMatch = mediaSrc.match(/function _raiseFull\(\)\s*\{([\s\S]*?)\n    \}/);
assert(raiseMatch, "Media.qml must define _raiseFull()");
assert(/function onMediaRequested\(\)/.test(mediaSrc), "Media.qml must handle Bus.mediaRequested");

const omcMatch = mediaSrc.match(/function onMediaOpenChanged\(\)\s*\{([^\n]*)\}/);
assert(omcMatch, "Media.qml must handle Bus.mediaOpenChanged (clear win.mini when Media is closed)");

// Execute the real extracted Bus + Media bodies together, with the QML bindings modelled REACTIVELY:
//   Media.qml:41      win.open      = Bus.mediaOpen && !win.mini
//   AppWindow.qml:257 win.visible   = win.open
//   MediaMini.qml:23  miniWin.open  = win.mini && Bus.mediaOpen
//   Media.qml:89      win.keepAlive = win.mini || … (the rest is false here)
// Every write to Bus.mediaOpen / win.mini re-evaluates miniWin.open and records each change, so a one-frame
// map+unmap of the mini player shows up as a `true` in miniTransitions.
const dispatches = [];
const miniTransitions = [];
let miniWas = false;
function settle() { const now = win.mini && Bus.mediaOpen; if (now !== miniWas) { miniTransitions.push(now); miniWas = now; } }
const Bus = {
    _open: false,
    openEvents: [],
    get mediaOpen() { return this._open; },
    set mediaOpen(v) {
        this.openEvents.push(v);
        const changed = v !== this._open;
        this._open = v;
        settle();
        if (changed) win.onMediaOpenChanged();   // Media.qml Connections { target: Bus }
    },
    mediaRequested() { win._raiseFull(); },
};
const win = {
    _mini: false,
    get mini() { return this._mini; },
    set mini(v) { this._mini = v; settle(); },
    hyprAddress: "0xabc123",
    get open() { return Bus.mediaOpen && !this.mini; },
    get visible() { return this.open; },
    get keepAlive() { return this.mini; },
};
const HyprCompat = { dispatch: (cmd) => dispatches.push(cmd) };
Bus.openMedia = new Function("Bus", `with (Bus) { ${openMatch[1]} }`).bind(null, Bus);
Bus.toggleMedia = new Function("Bus", `with (Bus) { ${toggleMatch[1]} }`).bind(null, Bus);
win._raiseFull = new Function("win", "Bus", "HyprCompat", raiseMatch[1]).bind(null, win, Bus, HyprCompat);
win.onMediaOpenChanged = new Function("win", "Bus", omcMatch[1]).bind(null, win, Bus);
function reset(open, mini) { Bus._open = open; win._mini = mini; miniWas = mini && open; Bus.openEvents = []; dispatches.length = 0; miniTransitions.length = 0; }

// Case 1: Closed -> openMedia() opens cleanly without focuswindow
reset(false, false);
Bus.openMedia();
assert.strictEqual(Bus.mediaOpen, true);
assert.strictEqual(win.mini, false);
assert.strictEqual(win.visible, true);
assert.strictEqual(dispatches.length, 0);
assert.deepStrictEqual(miniTransitions, [], "opening Media must never map the mini player");

// Case 2 (c): Already open & visible -> openMedia() focuses, never closes
reset(true, false);
assert.strictEqual(win.visible, true);
Bus.openMedia();
assert(!Bus.openEvents.includes(false), "openMedia() must never close an already-open Media window");
assert.strictEqual(Bus.mediaOpen, true);
assert.deepStrictEqual(dispatches, ["focuswindow address:0xabc123"]);

// Case 3 (b): CLOSED with win.mini === true -> openMedia() never maps MediaMini, never focuses a stale address
reset(false, true);
Bus.openMedia();
assert.deepStrictEqual(miniTransitions, [], "closed+mini: openMedia() flipped miniWin.open (one-frame map/unmap race)");
assert.strictEqual(dispatches.length, 0, "closed+mini: openMedia() must not focuswindow (the window was not open)");
assert.strictEqual(win.mini, false);
assert.strictEqual(Bus.mediaOpen, true);
assert.strictEqual(win.visible, true);

// Case 4: Mini-player active -> openMedia() restores the full window without closing mediaOpen
reset(true, true);
Bus.openMedia();
assert.strictEqual(win.mini, false);
assert.strictEqual(Bus.mediaOpen, true);
assert(!Bus.openEvents.includes(false));
assert.strictEqual(dispatches.length, 0);
assert.deepStrictEqual(miniTransitions, [false], "mini -> full: the mini player unmaps once");

// Case 5 (a): Mini-player active -> Bus.toggleMedia() closes AND leaves mini mode (keepAlive released)
reset(true, true);
Bus.toggleMedia();
assert.strictEqual(Bus.mediaOpen, false);
assert.strictEqual(win.mini, false, "toggleMedia() while mini must clear win.mini");
assert.strictEqual(win.keepAlive, false, "toggleMedia() while mini must release keepAlive");
// …and the next open is the full window, not the mini player
miniTransitions.length = 0;
Bus.openMedia();
assert.strictEqual(win.visible, true);
assert.deepStrictEqual(miniTransitions, []);

// Case 6: toggleMedia() closes when open, re-opens when closed
reset(true, false);
Bus.toggleMedia();
assert.strictEqual(Bus.mediaOpen, false);
Bus.toggleMedia();
assert.strictEqual(Bus.mediaOpen, true);

console.log("PASS  Bus.qml openMedia/toggleMedia and Media.qml _raiseFull work cleanly in-process");
JS

# ── 2. Pointer Size Slider No-Op on Fresh Installs ─────────────────────────

python3 - "${ROOT}" "${TMP}" <<'PY'
import os, pathlib, re, stat, subprocess, sys

root = pathlib.Path(sys.argv[1])
tmp = pathlib.Path(sys.argv[2])

assert (root / "icons" / "NYXUS-Aurora" / "index.theme").is_file(), "Shipped fallback cursor theme icons/NYXUS-Aurora/index.theme missing"

hypr = (root / "quickshell" / "HyprApply.qml").read_text(encoding="utf-8")
assert "effectiveCursorTheme" in hypr, "HyprApply.qml missing effectiveCursorTheme"
assert '"NYXUS-Aurora"' in hypr, "HyprApply.qml must fall back to shipped NYXUS-Aurora"
m_apply = re.search(r"function _applyCursor\(\)\s*\{(.*?)\n    \}", hypr, re.S)
assert m_apply, "_applyCursor() not found"
body = m_apply.group(1)
assert 'cursorTheme === ""' not in body, "_applyCursor() must NOT bail out on empty cursorTheme"
assert "setcursor " in body and "effectiveCursorTheme" in body, "_applyCursor() must call setcursor with effectiveCursorTheme"

cursor_qml = (root / "quickshell" / "SetPageCursor.qml").read_text(encoding="utf-8")
m_gtk = re.search(r"function applyGtk\(\)\s*\{(.*?)\n    \}", cursor_qml, re.S)
assert m_gtk, "applyGtk() not found in SetPageCursor.qml"
gtk_body = m_gtk.group(1)
assert 'page.theme === ""' not in gtk_body.split("gtkApply.command")[0].split("var effTheme")[0], \
    "applyGtk() must NOT early-return when page.theme is empty"
assert "cursor-size" in gtk_body, "applyGtk() must set cursor-size"

# Extract and actually execute the sh -c payload from SetPageCursor.qml against a mock gsettings
m_sh = re.search(r'gtkApply\.command\s*=\s*\["sh",\s*"-c",\s*(.*?),\s*"sh",', gtk_body, re.S)
assert m_sh, "Could not locate gsettings shell command in SetPageCursor.qml"
sh_script = "".join(re.findall(r"'([^']*)'", m_sh.group(1)))
assert "gsettings set org.gnome.desktop.interface cursor-size" in sh_script

gs_bin = tmp / "gs-bin"
gs_bin.mkdir(exist_ok=True)
gs_log = tmp / "gsettings.log"
gs_mock = gs_bin / "gsettings"
gs_mock.write_text("#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> \"$MOCK_GS_LOG\"\n", encoding="utf-8")
gs_mock.chmod(gs_mock.stat().st_mode | stat.S_IXUSR)

env = dict(os.environ)
env["PATH"] = f"{gs_bin}:{env['PATH']}"
env["MOCK_GS_LOG"] = str(gs_log)

# Case A: resolved theme + size 48
gs_log.write_text("", encoding="utf-8")
r = subprocess.run(["sh", "-c", sh_script, "sh", "NYXUS-Aurora", "48"], env=env, check=True)
lines = gs_log.read_text(encoding="utf-8").splitlines()
assert "set org.gnome.desktop.interface cursor-theme NYXUS-Aurora" in lines, lines
assert "set org.gnome.desktop.interface cursor-size 48" in lines, lines

# Case B: empty theme still sets cursor-size 48
gs_log.write_text("", encoding="utf-8")
r = subprocess.run(["sh", "-c", sh_script, "sh", "", "48"], env=env, check=True)
lines = gs_log.read_text(encoding="utf-8").splitlines()
assert not any("cursor-theme" in ln for ln in lines), lines
assert "set org.gnome.desktop.interface cursor-size 48" in lines, lines

print("PASS  HyprApply.qml and SetPageCursor.qml apply cursor size when cursor_theme is default")
PY

# ── 3. Quick-Settings Project Tile on Desktop PCs ──────────────────────────

node - "${ROOT}/quickshell/SidePanel.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const src = fs.readFileSync(process.argv[2], "utf8");

// Extract actual projProbe onStreamFinished body, projectTo(mode) body, and tilesShown project check
const probeMatch = src.match(/id:\s*projProbe[\s\S]*?onStreamFinished:\s*\{([\s\S]*?)\n            \}/);
assert(probeMatch, "Could not locate projProbe onStreamFinished in SidePanel.qml");
const projToMatch = src.match(/function projectTo\(mode\)\s*\{([\s\S]*?)\n    \}/);
assert(projToMatch, "Could not locate projectTo(mode) in SidePanel.qml");
const tileCheckMatch = src.match(/if\s*\(k === "project" && ([^\n]+)\)\s*continue;/);
assert(tileCheckMatch, "Could not locate project tile visibility guard in SidePanel.qml");
assert(tileCheckMatch[1].includes('root.intName === ""') && tileCheckMatch[1].includes('root.extName === ""'),
    `project tile visibility guard must check both intName and extName: ${tileCheckMatch[1]}`);

const runProbe = new Function("root", "Quickshell", "HyprCompat", "text",
    `const ctx = { text }; (function() { ${probeMatch[1]} }).call(ctx);`);
const runProjectTo = new Function("root", "Quickshell", "HyprCompat", "projRecheck", "mode", projToMatch[1]);
const tileVisible = new Function("root", `return !(${tileCheckMatch[1]});`);

function harness(monitors, healing = false) {
    const cmds = [];
    const root = { intName: "", extName: "", projMode: "pc", projLast: "", projHealing: healing };
    const Quickshell = { execDetached: (cmd) => cmds.push(cmd) };
    const HyprCompat = { batchCommand: (b) => ["hyprctl", "--batch", b] };
    const projRecheck = { restart: () => {} };
    runProbe(root, Quickshell, HyprCompat, JSON.stringify(monitors));
    return { root, cmds, projectTo: (m) => runProjectTo(root, Quickshell, HyprCompat, projRecheck, m) };
}

// 3a. Single-monitor desktop PC -> both "" and tile hidden
{
    const h = harness([{ name: "DP-1", disabled: false, mirrorOf: "none" }]);
    assert.strictEqual(h.root.intName, "");
    assert.strictEqual(h.root.extName, "");
    assert.strictEqual(h.root.projMode, "pc");
    assert.strictEqual(tileVisible(h.root), false);
    h.projectTo("extend");
    assert.strictEqual(h.cmds.length, 0);
}

// 3b. Dual-monitor desktop PC (extend, pc, second, duplicate)
{
    const h = harness([
        { name: "DP-1", disabled: false, mirrorOf: "none" },
        { name: "DP-2", disabled: false, mirrorOf: "none" },
    ]);
    assert.strictEqual(h.root.intName, "DP-1");
    assert.strictEqual(h.root.extName, "DP-2");
    assert.strictEqual(h.root.projMode, "extend");
    assert.strictEqual(tileVisible(h.root), true);

    h.projectTo("pc");
    assert.strictEqual(h.root.projLast, "keyword monitor DP-1,preferred,auto,1 ; keyword monitor DP-2,disable");
    h.projectTo("duplicate");
    assert.strictEqual(h.root.projLast, "keyword monitor DP-1,preferred,auto,1 ; keyword monitor DP-2,preferred,auto,1,mirror,DP-1");
    h.projectTo("extend");
    assert.strictEqual(h.root.projLast, "keyword monitor DP-1,preferred,auto,1 ; keyword monitor DP-2,preferred,auto,1");
    h.projectTo("second");
    assert.strictEqual(h.root.projLast, "keyword monitor DP-2,preferred,auto,1 ; keyword monitor DP-1,disable");
}

{
    const h = harness([
        { name: "DP-1", disabled: false, mirrorOf: "none" },
        { name: "DP-2", disabled: true, mirrorOf: "none" },
    ]);
    assert.strictEqual(h.root.projMode, "pc");
    assert.strictEqual(tileVisible(h.root), true);
}

{
    const h = harness([
        { name: "DP-1", disabled: true, mirrorOf: "none" },
        { name: "DP-2", disabled: false, mirrorOf: "none" },
    ]);
    assert.strictEqual(h.root.projMode, "second");
    assert.strictEqual(tileVisible(h.root), true);
}

{
    const h = harness([
        { name: "DP-1", disabled: false, mirrorOf: "none" },
        { name: "DP-2", disabled: false, mirrorOf: "DP-1" },
    ]);
    assert.strictEqual(h.root.projMode, "duplicate");
    assert.strictEqual(tileVisible(h.root), true);
}

// 3c. Single-monitor laptop -> intName="eDP-1", extName="", tile hidden
{
    const h = harness([{ name: "eDP-1", disabled: false, mirrorOf: "none" }]);
    assert.strictEqual(h.root.intName, "eDP-1");
    assert.strictEqual(h.root.extName, "");
    assert.strictEqual(tileVisible(h.root), false);
}

// 3d. Laptop + external monitor -> intName="eDP-1", extName="HDMI-A-1", tile shown
{
    const h = harness([
        { name: "HDMI-A-1", disabled: false, mirrorOf: "none" },
        { name: "eDP-1", disabled: false, mirrorOf: "none" },
    ]);
    assert.strictEqual(h.root.intName, "eDP-1");
    assert.strictEqual(h.root.extName, "HDMI-A-1");
    assert.strictEqual(h.root.projMode, "extend");
    assert.strictEqual(tileVisible(h.root), true);
    h.projectTo("second");
    assert.strictEqual(h.root.projLast, "keyword monitor HDMI-A-1,preferred,auto,1 ; keyword monitor eDP-1,disable");
}

// 3e. Unplug healing on both laptop and desktop when remaining display is disabled
{
    const hLap = harness([{ name: "eDP-1", disabled: true, mirrorOf: "none" }], true);
    assert.strictEqual(hLap.cmds.length, 1);
    assert.strictEqual(hLap.cmds[0][2], "keyword monitor eDP-1,preferred,auto,1");

    const hDesk = harness([{ name: "DP-1", disabled: true, mirrorOf: "none" }], true);
    assert.strictEqual(hDesk.cmds.length, 1);
    assert.strictEqual(hDesk.cmds[0][2], "keyword monitor DP-1,preferred,auto,1");
    assert.strictEqual(tileVisible(hDesk.root), false);
}

// 3f. Non-array JSON payloads ("null", "{}") do not throw and hide tile
{
    const root = { intName: "x", extName: "y", projMode: "extend", projLast: "", projHealing: false };
    const Quickshell = { execDetached: () => {} };
    const HyprCompat = { batchCommand: (b) => b };
    for (const bad of ["null", "{}"]) {
        runProbe(root, Quickshell, HyprCompat, bad);
        assert.strictEqual(root.intName, "");
        assert.strictEqual(root.extName, "");
        assert.strictEqual(root.projMode, "pc");
        assert.strictEqual(tileVisible(root), false);
    }
}

console.log("PASS  SidePanel.qml Project tile works across laptop and desktop topologies");
JS

# ── 4. Touchpad Natural-Scroll Default & Complete Reset ────────────────────

python3 - "${ROOT}" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])

hypr_conf = (root / "hypr" / "hyprland.conf").read_text(encoding="utf-8")
assert re.search(r"natural_scroll\s*=\s*false", hypr_conf), "hyprland.conf expected natural_scroll = false"

hypr_apply = (root / "quickshell" / "HyprApply.qml").read_text(encoding="utf-8")
assert re.search(r'tpNatural:\s*SettingsStore\.boolValue\("touchpad_natural_scroll",\s*false\)', hypr_apply), \
    "HyprApply.qml tpNatural default must be false"

mouse_qml = (root / "quickshell" / "SetPageMouse.qml").read_text(encoding="utf-8")
m_nat = re.search(r'key:\s*"touchpad_natural_scroll"\s*\n\s*defaultValue:\s*(true|false)', mouse_qml)
assert m_nat and m_nat.group(1) == "false", f"SetPageMouse.qml touchpad_natural_scroll defaultValue must be false, got {m_nat}"

# Parse every setting key owned by SetPageMouse.qml controls and verify SetResetRow includes all of them
control_keys = set(re.findall(r'key:\s*"((?:mouse|touchpad)_[^"]+)"', mouse_qml))
control_keys.update(re.findall(r'SettingsStore\.setValue\("((?:mouse|touchpad)_[^"]+)"', mouse_qml))

m_reset = re.search(r'SetResetRow\s*\{[^}]*keys:\s*\[([^\]]+)\]', mouse_qml, re.S)
assert m_reset, "SetResetRow not found in SetPageMouse.qml"
reset_keys = set(re.findall(r'"([^"]+)"', m_reset.group(1)))

required_10 = {
    "touchpad_clickfinger",
    "touchpad_tap_map",
    "touchpad_tap_drag",
    "touchpad_drag_lock",
    "touchpad_drag_3fg",
    "touchpad_middle_emulation",
    "touchpad_swipe_invert",
    "touchpad_swipe_distance",
    "touchpad_swipe_forever",
    "touchpad_swipe_create_new",
}
missing_10 = required_10 - reset_keys
assert not missing_10, f"SetResetRow missing required touchpad/gesture keys: {sorted(missing_10)}"

missing_any = control_keys - reset_keys
assert not missing_any, f"SetResetRow missing SetPageMouse control keys: {sorted(missing_any)}"

print(f"PASS  Touchpad default is false and SetResetRow covers all {len(reset_keys)} Mouse & touchpad keys")
PY

# 4b. HyprApply.qml live optional-key Reset behavioral test (zero-touch boot -> set -> reset restores defaults -> quiet again)
node - "${ROOT}/quickshell/HyprApply.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const src = fs.readFileSync(process.argv[2], "utf8");
const batchMatch = src.match(/function _batch\(\)\s*\{([\s\S]*?)\n    \}/);
assert(batchMatch, "Could not locate _batch() in HyprApply.qml");
assert(/property var _optSent:\s*\(\{\}\)/.test(src), "HyprApply.qml must declare _optSent");

let store = {};
const SettingsStore = {
    value: (k, def) => (Object.prototype.hasOwnProperty.call(store, k) ? store[k] : def),
};
const applier = {
    sensitivity: 0.0, accelProfile: "adaptive", naturalScroll: false, scrollFactor: 1.0,
    leftHanded: false, followMouse: 1,
    tpNatural: false, tpTap: true, tpDwt: true, tpScroll: 1.0,
    kbLayout: "us", kbVariant: "", kbRate: 25, kbDelay: 600, kbNumlock: false,
    vrr: "0", cursorHideTyping: false, frostOn: false, frostLuaPreset: false,
    _optSent: {},
    _b: (v) => (v ? "true" : "false"),
};
const runBatch = new Function("applier", "SettingsStore", batchMatch[1]);

const optKeywords = [
    "input:touchpad:clickfinger_behavior",
    "input:touchpad:tap_button_map",
    "input:touchpad:tap-and-drag",
    "input:touchpad:drag_lock",
    "input:touchpad:drag_3fg",
    "input:touchpad:middle_button_emulation",
    "gestures:workspace_swipe_invert",
    "gestures:workspace_swipe_distance",
    "gestures:workspace_swipe_forever",
    "gestures:workspace_swipe_create_new",
];

// Step 1: Fresh boot (store empty) -> zero optional keywords emitted
const bFresh = runBatch(applier, SettingsStore);
for (const kw of optKeywords)
    assert(!bFresh.includes(kw), `Fresh boot must not emit optional keyword ${kw}`);
assert.deepStrictEqual(applier._optSent, {});

// Step 2: User customises all 10 optional touchpad/gesture keys
store = {
    touchpad_clickfinger: true,
    touchpad_tap_map: "lmr",
    touchpad_tap_drag: false,
    touchpad_drag_lock: true,
    touchpad_drag_3fg: true,
    touchpad_middle_emulation: true,
    touchpad_swipe_invert: false,
    touchpad_swipe_distance: 450,
    touchpad_swipe_forever: true,
    touchpad_swipe_create_new: false,
};
const bSet = runBatch(applier, SettingsStore);
for (const expected of [
    "keyword input:touchpad:clickfinger_behavior true",
    "keyword input:touchpad:tap_button_map lmr",
    "keyword input:touchpad:tap-and-drag false",
    "keyword input:touchpad:drag_lock 1",
    "keyword input:touchpad:drag_3fg 1",
    "keyword input:touchpad:middle_button_emulation true",
    "keyword gestures:workspace_swipe_invert false",
    "keyword gestures:workspace_swipe_distance 450",
    "keyword gestures:workspace_swipe_forever true",
    "keyword gestures:workspace_swipe_create_new false",
]) {
    assert(bSet.includes(expected), `Set batch missing: ${expected}`);
}
assert.strictEqual(Object.keys(applier._optSent).length, 10);

// Step 3: User clicks Reset (all 10 keys cleared from SettingsStore) -> live Hyprland defaults emitted!
store = {};
const bReset = runBatch(applier, SettingsStore);
for (const expected of [
    "keyword input:touchpad:clickfinger_behavior false",
    "keyword input:touchpad:tap_button_map lrm",
    "keyword input:touchpad:tap-and-drag true",
    "keyword input:touchpad:drag_lock 0",
    "keyword input:touchpad:drag_3fg 0",
    "keyword input:touchpad:middle_button_emulation false",
    "keyword gestures:workspace_swipe_invert true",
    "keyword gestures:workspace_swipe_distance 300",
    "keyword gestures:workspace_swipe_forever false",
    "keyword gestures:workspace_swipe_create_new true",
]) {
    assert(bReset.includes(expected), `Reset batch missing default restore: ${expected}`);
}
assert.deepStrictEqual(applier._optSent, {});

// Step 4: Subsequent commit after Reset -> back to zero-touch (no optional keywords emitted)
const bAfter = runBatch(applier, SettingsStore);
for (const kw of optKeywords)
    assert(!bAfter.includes(kw), `Post-reset batch should not re-emit optional keyword ${kw}`);

console.log("PASS  HyprApply.qml restores all 10 optional touchpad/gesture defaults live on Reset");
JS

if [[ "${FAIL}" -ne 0 ]]; then
    echo "FAIL  test-p1-ux1-daily-driver: ${PASS} passed, ${FAIL} failed"
    exit 1
fi
echo "PASS  test-p1-ux1-daily-driver: all checks passed"
