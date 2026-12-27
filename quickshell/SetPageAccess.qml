pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Ease of Access ▸ Accessibility (TRK-1220 / CS-1061).
//
// The escape hatch for a shell of springs and swirls. Every control goes
// through SettingsStore the way Feel does; Prefs.qml only reads.
//
//   reduced_motion  the shell key Theme, Toasts, Screensaver and
//                   PointerTrail read. The same flip also writes gsettings
//                   enable-animations for GTK apps, which is what the GTK
//                   Settings "Reduce motion (apps)" switch has always done —
//                   one switch, both worlds.
//   font_scale      NOT a new key. GTK Settings ▸ Accessibility has written
//                   this (0.85–1.40) and applied gsettings
//                   text-scaling-factor since before the glass existed. A
//                   `text_scale` twin would be a second spelling of one
//                   fact (WIP-108). Three stops here: 1.0 / 1.15 / 1.3.
//   high_contrast   reaches libadwaita apps through
//                   org.gnome.desktop.a11y.interface high-contrast (via the
//                   gtk settings portal) and the shell through Theme.qml's
//                   derived contrast layer — TRK-4210.
//
// Assistive tools are SYSTEM facts, so their switches are driven, not
// key-bound: orca / squeekboard are probed with pgrep and started detached
// (setsid -f) so leaving this page cannot take them down. The ISO packages
// orca + speech-dispatcher + at-spi2-core and squeekboard (packages.x86_64
// — squeekboard REPLACES wvkbd, which is AUR-only and would kill pacstrap).
// A dev checkout may have neither; the rows then say so instead of offering
// a Launch that cannot work.
//
// Magnifier: the compositor zoom `cursor:zoom_factor`, driven by the skel's
// own ~/.config/hypr/scripts/nyxus-lens.sh (also Super+Alt+scroll / = / -).
// No third-party magnifier exists in the repos this image is built from.
//
// Colour vision: no Theme token is changed. The setting writes a Hyprland
// screen shader through bin/nyxus-shader, which works out what the chosen kind
// of colour blindness loses and moves it into colours that eye still sees
// (daltonization), with a severity blend so partial CVD is not forced to the
// full correction.
//
// ISO ice: named Theme tokens only, no hex. No restructure of any host.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Accessibility")
    blurb: qsTr("Motion, text size, contrast, and the assistive tools on this machine.")

    readonly property bool reduced: SettingsStore.boolValue("reduced_motion", false)
    readonly property bool lessClear: SettingsStore.boolValue("reduced_transparency", false)
    readonly property real textScale: SettingsStore.numberValue("font_scale", 1.0)
    readonly property bool contrast: SettingsStore.boolValue("high_contrast", false)
    readonly property bool stickyOn: SettingsStore.boolValue("sticky_keys", false)
    readonly property bool slowOn: SettingsStore.boolValue("slow_keys", false)
    readonly property bool bounceOn: SettingsStore.boolValue("bounce_keys", false)
    readonly property bool monoOn: SettingsStore.boolValue("mono_audio", false)
    // F-D3-08 (T-0049): the three key switches are offered only where the key filter's service is installed
    // (SettingsCatalog.accessKeysInstalled says how that is read, and hides the same rows from search). No
    // image carries the service in v1.0, and there the card below is not shown at all.
    readonly property bool keysOffered: SettingsCatalog.accessKeysInstalled
    // The key filter (nyxus-accesskeys) starts at sign-in; until it runs, an "On" row says so instead of promising an effect.
    readonly property string keysWait: page.keysDaemon ? "" : qsTr(" · starts at your next sign-in")
    readonly property int slowMs: Math.round(SettingsStore.numberValue("slow_keys_ms", 300))
    readonly property int bounceMs: Math.round(SettingsStore.numberValue("bounce_keys_ms", 500))
    readonly property string colourVisionRaw: SettingsStore.stringValue("colour_vision_filter", "off")
    readonly property string colourVision: (colourVisionRaw === "protanopia"
                                            || colourVisionRaw === "deuteranopia"
                                            || colourVisionRaw === "tritanopia")
                                           ? colourVisionRaw : "off"
    readonly property real colourVisionSeverity: Math.max(0, Math.min(1, SettingsStore.numberValue("colour_vision_severity", 0.70)))

    readonly property int activeAids: (page.reduced ? 1 : 0) + (page.contrast ? 1 : 0)
        + (page.textScale > 1.001 ? 1 : 0) + (page.colourVision !== "off" ? 1 : 0)

    // the same count with Reduce transparency in it, so the hero never says 1 while two switches stand on (settings-hub-1211)
    readonly property int aidsOn: page.activeAids + (Theme.mxBleed && SettingsStore.boolValue("reduced_transparency", false) ? 1 : 0)

    // ── what the probe found ─────────────────────────────────────────────
    property bool probed: false
    property bool probeFailed: false     // the probe brought no whole answer: which tools are here is unknown, not "none"
    property bool toolsKnown: false      // answered since the page was shown: the tool switches wait for it
    property bool zoomRead: false        // the zoom is a reading, not the 1.00 it starts from
    property string orcaBin: ""
    property bool orcaRunning: false
    property string oskBin: ""
    property bool oskRunning: false
    property bool lensHere: false
    property bool shaderHere: false
    property real zoom: 1.0
    property bool gsettingsHere: false
    property bool keysDaemon: false
    property string lastNote: ""
    // which control the last action came from, so its result is said in THAT row's caption
    // (it was a title-only notice row of its own: audit P12)
    property string lastAct: ""
    property int appsCode: 0             // how the last word to the apps ended (applyApps): 0 = they were told
    // the note belongs to the row whose own setting did not get through (1 motion, 2 text size, 4 contrast)
    function appsNote(bit) {
        return page.appsCode === 0 ? ""
             : page.appsCode === 3 ? qsTr("Apps were not told · gsettings is not installed")
             : page.appsCode < 16 || ((page.appsCode - 16) & bit) !== 0 ? qsTr("Apps were not told · gsettings did not answer") : "";
    }
    property string filterNote: ""

    // T-0244 · an answer counts only when it was asked for since the page was shown (the rule of Firewall and Updates).
    // fresh() ends a run still under way, whose answer is not used, and asks anew. After `readLimit` the question has
    // failed, whether its tool ever ends or not. `answered` comes once per question; code 0 is a tool that ended well.
    property int readLimit: 15000
    component Reading: Process {
        id: rd
        property bool waiting: false
        property bool _again: false
        property int _code: -1
        property string _out: ""
        signal answered(int code, string text)
        function fresh() {
            rd.waiting = true;
            rd._limit.restart();
            if (rd.running) { rd._again = true; rd.running = false; }
            else rd.running = true;
        }
        property Timer _limit: Timer {
            interval: page.readLimit
            onTriggered: {
                rd.waiting = false; rd._again = false;
                if (rd.running) rd.signal(9);
                rd.answered(-2, "");
            }
        }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) return;
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            if (!rd.waiting) return;
            rd.waiting = false;
            rd._limit.stop();
            rd.answered(c, t);
        }
    }

    // One sh, one pass, tab-separated facts. pgrep -x is exact-name; the
    // zoom is hyprctl's own JSON so no jq is needed here.
    Reading {
        id: probe
        running: false
        command: ["sh", "-c",
            'o=$(command -v orca 2>/dev/null || true); '
          + 'k=$(command -v squeekboard 2>/dev/null || true); '
          + 'printf "orca\\t%s\\n" "$o"; '
          + 'pgrep -x orca >/dev/null 2>&1 && printf "orca_run\\t1\\n" || printf "orca_run\\t0\\n"; '
          + 'printf "osk\\t%s\\n" "$k"; '
          + 'pgrep -x squeekboard >/dev/null 2>&1 && printf "osk_run\\t1\\n" || printf "osk_run\\t0\\n"; '
          + '[ -x "$HOME/.config/hypr/scripts/nyxus-lens.sh" ] && printf "lens\\t1\\n" || printf "lens\\t0\\n"; '
          + 'command -v nyxus-shader >/dev/null 2>&1 && printf "shader\\t1\\n" || printf "shader\\t0\\n"; '
          + 'command -v gsettings >/dev/null 2>&1 && printf "gs\\t1\\n" || printf "gs\\t0\\n"; '
          // the key filter runs as the system service (its pid in /run/nyxus-accesskeys-d, another user, so
          // kill -0 cannot be used; /proc/PID existing is enough) or, in development, in the session
          // (service mode also needs the session side alive: /run/nyxus-accesskeys/want written < 30 s ago)
          + 'k=0; if p=$(cat /run/nyxus-accesskeys-d/pid 2>/dev/null) && [ -n "$p" ]; then '
          + '  w=/run/nyxus-accesskeys/want; m=$(stat -c %Y "$w" 2>/dev/null || echo 0); '
          + '  [ -d "/proc/$p" ] && [ -f "$w" ] && [ $(( $(date +%s) - m )) -lt 30 ] && k=1; '
          + 'else p=$(cat "${XDG_RUNTIME_DIR:-/nonexistent}/nyxus-accesskeys.pid" 2>/dev/null); '
          + '  [ -n "$p" ] && [ -d "/proc/$p" ] && k=1; fi; printf "keys\\t%s\\n" "$k"; '
          + 'z=$(hyprctl getoption cursor:zoom_factor -j 2>/dev/null | tr -d "\\n" || true); '
          + 'printf "zoom\\t%s\\n" "$z"']
        onAnswered: function (code, text) {
            var lines = (code === 0 ? text : "").split("\n");
            // `zoom` is the last line the script writes: without it the answer is cut short, or none at all
            if (!lines.some(function (l) { return l.indexOf("zoom\t") === 0; })) { page.probeLost(); return; }
            for (var i = 0; i < lines.length; ++i) {
                var f = lines[i].split("\t");
                var k = (f[0] || "").trim();
                var v = (f.length > 1 ? f.slice(1).join("\t") : "").trim();
                if (k === "orca")          page.orcaBin = v;
                else if (k === "orca_run") page.orcaRunning = v === "1";
                else if (k === "osk")      page.oskBin = v;
                else if (k === "osk_run")  page.oskRunning = v === "1";
                else if (k === "lens")     page.lensHere = v === "1";
                else if (k === "shader")   page.shaderHere = v === "1";
                else if (k === "gs")       page.gsettingsHere = v === "1";
                else if (k === "keys")     page.keysDaemon = v === "1";
                else if (k === "zoom") {
                    var z = 0;
                    try {
                        var j = JSON.parse(v);
                        if (j && typeof j["float"] === "number")
                            z = j["float"];
                    } catch (e) {
                        z = 0;
                    }
                    page.zoomRead = z > 0;
                    page.zoom = z > 0 ? z : 1.0;
                }
            }
            page.probeFailed = false;
            page.toolsKnown = true;
            page.probed = true;
            if (page.colourAfterProbe) {
                page.colourAfterProbe = false;
                page.applyColourVision();
            }
        }
    }
    // (the four-second timer asks again, and a colour change made meanwhile waits for the good answer)
    function probeLost() {
        page.probed = false; page.probeFailed = true; page.toolsKnown = false;
        page.orcaBin = ""; page.orcaRunning = false; page.oskBin = ""; page.oskRunning = false;
        page.lensHere = false; page.shaderHere = false; page.keysDaemon = false; page.zoomRead = false; page.zoom = 1.0;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        // what an earlier action had to say is over; what is on now is read again
        if (!act.running) { page.lastNote = ""; page.lastAct = ""; }
        if (!shaderApply.running) page.filterNote = "";
        if (!monoApply.running) page.monoNote = "";
        page.monoLive = "";
        page.readMono();
        page.toolsKnown = false;
        probe.fresh();
        SettingsCatalog.probeAccessKeys();
    }

    Component.onCompleted: {
        page.colourWas = { mode: page.colourVision, severity: page.colourVisionSeverity };
        page.readMono();
        probe.fresh();
        SettingsCatalog.probeAccessKeys();
    }

    // Re-probe a beat after an action (a daemon needs a moment to appear
    // in pgrep), and slowly while the page is up — someone may start orca
    // from a keybind or close squeekboard from its own button.
    Timer {
        id: reprobe
        interval: 1200
        repeat: false
        onTriggered: if (!probe.waiting) probe.fresh()
    }
    Timer {
        interval: 4000
        repeat: true
        running: page.visible
        onTriggered: if (!probe.waiting) probe.fresh()
    }

    // ── actions — one Process, one command at a time ─────────────────────
    // `onRunningChanged`, not `onExited`: Quickshell's `exited` carries a
    // QProcess::ExitStatus the QML type system cannot compile a handler
    // for, and every handler of it is a qmllint warning (SettingsStore.qml
    // records the same choice). Diagnosis comes from stderr.
    Process {
        id: act
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.lastNote = m.split("\n")[0];
            }
        }
        onRunningChanged: if (!act.running) reprobe.restart()
        onExited: function (code) {
            if (code !== 0 && page.lastNote === "")
                page.lastNote = qsTr("Could not apply that change");
        }
    }

    function run(cmd, what) {
        if (act.running)
            return;
        page.lastNote = "";
        page.lastAct = what || "";
        act.command = cmd;
        act.running = true;
    }

    // Screen reader. `setsid -f` double-forks so orca outlives this page
    // and this process. The switch does the WHOLE job (a11y-wiring 2026-12-02):
    //   1. gsettings toolkit-accessibility — what at-spi-bus-launcher reads to raise
    //      org.a11y.Status.IsEnabled (GTK apps and Orca itself);
    //   2. the flag file ~/.config/nyxus/screen-reader-on — read by the shell supervisor
    //      (nyxus-shell-supervisor) at EVERY shell start, which then exports
    //      QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 so Quickshell builds its accessibility tree and
    //      shows up on the AT-SPI bus. The flag file is the fallback when gsettings is missing;
    //   3. Orca itself, started/stopped;
    //   4. the sign-in entry ~/.config/autostart/nyxus-screen-reader.desktop (F10, T-0097). Orca used to be
    //      gone after every sign-out: its own entry in /etc/xdg/autostart is for GNOME, MATE, Unity and
    //      Cinnamon, so `dex` (hyprland.conf) passes over it here. Ours starts Orca only while the flag file
    //      of step 2 is there, so the flag stays the one truth: whatever takes it away (this switch,
    //      scripts/nyxus-screen-reader) also ends the start at sign-in.
    // The shell can only join the bus at its own next start, so `shellExposed` (the env the
    // running qs actually has) tells the row whether a restart is still owed.
    readonly property bool shellExposed: Quickshell.env("QT_LINUX_ACCESSIBILITY_ALWAYS_ON") === "1"
    function setOrca(on) {
        page.run(["sh", "-c",
            'conf="${XDG_CONFIG_HOME:-$HOME/.config}"; flag="$conf/nyxus/screen-reader-on"; '
          + 'entry="$conf/autostart/nyxus-screen-reader.desktop"; '
          + 'if [ "$1" = on ]; then '
          + '  mkdir -p "$(dirname "$flag")" && : > "$flag" || echo "Could not record the screen-reader setting" >&2; '
          + '  if command -v gsettings >/dev/null 2>&1; then gsettings set org.gnome.desktop.interface toolkit-accessibility true || echo "gsettings did not accept the change" >&2; fi; '
          // `Path` is where the command starts, so the flag is named without a quoted home folder in `Exec`
          + '  { mkdir -p "$conf/autostart" && printf "%s\\n" "[Desktop Entry]" "Type=Application" "Name=Screen reader" '
          + '      "Comment=Starts Orca when you sign in, while the screen reader is on in Settings" '
          + '      "Icon=preferences-desktop-accessibility" "Path=$conf" '
          + '      "Exec=sh -c \\"test -e nyxus/screen-reader-on && exec orca --replace\\"" "OnlyShowIn=Hyprland;" '
          + '      > "$entry.new" && mv -f "$entry.new" "$entry"; } 2>/dev/null '
          + '    || echo "The screen reader could not be set to start at sign-in" >&2; '
          + '  pgrep -x orca >/dev/null 2>&1 || setsid -f orca --replace >/dev/null 2>&1 </dev/null; '
          + 'else '
          + '  pkill -x orca 2>/dev/null || true; '
          + '  rm -f "$flag" "$entry"; '
          + '  if command -v gsettings >/dev/null 2>&1; then gsettings set org.gnome.desktop.interface toolkit-accessibility false || echo "gsettings did not accept the change" >&2; fi; '
          + 'fi', "sh", on ? "on" : "off"], "orca");
    }

    // On-screen keyboard. squeekboard rises on its own when a text field
    // takes focus (input-method-v2); "Show now" forces it up over its
    // sm.puri.OSK0 D-Bus name so the first tap has something to tap.
    function setOsk(on) {
        page.run(["sh", "-c",
            'if [ "$1" = on ]; then '
          + '  pgrep -x squeekboard >/dev/null 2>&1 || setsid -f squeekboard >/dev/null 2>&1 </dev/null; '
          + 'else '
          + '  pkill -x squeekboard 2>/dev/null || true; '
          + 'fi', "sh", on ? "on" : "off"], "osk");
    }
    function showOsk() {
        page.run(["busctl", "--user", "call", "sm.puri.OSK0", "/sm/puri/OSK0",
                  "sm.puri.OSK0", "SetVisible", "b", "true"], "osk");
    }

    // Magnifier: the skel script, by its skel path. Same file the keybinds
    // call, so this page and Super+Alt+scroll cannot disagree.
    function lens(verb) {
        page.run(["sh", "-c", 'exec "$HOME/.config/hypr/scripts/nyxus-lens.sh" "$1"',
                  "sh", verb], "lens");
    }

    // ── apps follow the shell keys ───────────────────────────────────────
    // gsettings is the path GTK / libadwaita apps read (directly, or via
    // the gtk settings portal). Missing gsettings is a clean no-op, not an
    // error — a fresh ISO without gsettings-desktop-schemas (TRK-1204)
    // still gets the shell half of every switch.
    Process {
        id: gsApply
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Accessibility: " + m);
            }
        }
        onRunningChanged: {
            if (!gsApply.running && applyAgain.pending) {
                applyAgain.pending = false;
                page.applyApps();
            }
        }
        onExited: function (code) {
            page.appsCode = code;
        }
    }
    Timer {
        id: applyAgain
        property bool pending: false
        interval: Theme.durBase
        repeat: false
        onTriggered: page.applyApps()
    }

    function applyApps() {
        if (gsApply.running) {
            applyAgain.pending = true;
            return;
        }
        gsApply.command = ["sh", "-c",
            // T-0244: a missing gsettings used to exit 0 — apps silently not following
            'command -v gsettings >/dev/null 2>&1 || exit 3; '
          + 'rc=0; '
          + 'gsettings set org.gnome.desktop.interface enable-animations "$1" 2>/dev/null || rc=$((rc + 1)); '
          + 'gsettings set org.gnome.desktop.interface text-scaling-factor "$2" 2>/dev/null || rc=$((rc + 2)); '
          + 'gsettings set org.gnome.desktop.a11y.interface high-contrast "$3" 2>/dev/null || rc=$((rc + 4)); '
          + '[ $rc -eq 0 ] || exit $((16 + rc))',      // 16 and the ones that failed (appsNote)
            "sh",
            page.reduced ? "false" : "true",
            String(page.textScale),
            page.contrast ? "true" : "false"];
        gsApply.running = true;
    }

    // A screen shader affects the owner's live displays, so it is driven only
    // by an explicit settings commit. Tests use nyxus-shader's generation mode
    // instead of this path.
    Process {
        id: shaderApply
        property bool pending: false
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    shaderApply.said = m.split("\n")[0];
            }
        }
        property string said: ""
        property var asked: null
        onRunningChanged: {
            if (!shaderApply.running && shaderApply.pending) {
                shaderApply.pending = false;
                page.applyColourVision();
            }
        }
        onExited: function (code) {
            if (code === 0) {
                page.filterNote = "";
                page.colourWas = shaderApply.asked;
                return;
            }
            page.filterNote = shaderApply.said !== "" ? qsTr("The colour filter was not changed: %1").arg(shaderApply.said)
                                                       : qsTr("Could not apply the colour filter");
            // the screen did not change, so the setting goes back to what the screen shows (unless it was moved again)
            if (!shaderApply.pending && page.colourIs(shaderApply.asked) && !page.colourIs(page.colourWas)) {
                page.colourPutBack = page.colourWas;
                SettingsStore.setValues({ colour_vision_filter: page.colourWas.mode, colour_vision_severity: page.colourWas.severity });
            }
        }
    }
    property var colourWas: null           // the filter the screen has, as far as this page knows
    property var colourPutBack: null       // set by a put-back: its own commit has nothing to apply
    function colourIs(c) {
        return c !== null && c.mode === page.colourVision && Math.abs(c.severity - page.colourVisionSeverity) < 0.0001;
    }

    // a commit that lands before the first probe has answered is held, not dropped: the probe
    // decides whether nyxus-shader is there, and applies it then
    property bool colourAfterProbe: false
    function applyColourVision() {
        if (!page.probed) {
            page.colourAfterProbe = true;
            return;
        }
        if (!page.shaderHere)
            return;
        if (shaderApply.running) {
            shaderApply.pending = true;
            return;
        }
        page.colourPutBack = null;
        shaderApply.said = "";
        shaderApply.asked = { mode: page.colourVision, severity: page.colourVisionSeverity };
        shaderApply.command = ["nyxus-shader", "colorblind",
                               page.colourVision, String(page.colourVisionSeverity)];
        shaderApply.running = true;
    }

    // Mono audio: `apply` reads mono_audio from the store file and turns the PipeWire down-mix on or off.
    // T-0244: it reports real failures (no PipeWire, no sink); saying nothing while the row
    // claimed "left and right are mixed" was a lie. Its last word shows in the Audio row.
    property string monoNote: ""
    // what the sound does right now, as the tool says it: "on", "off", "unknown" (it gave no answer), "" (not asked yet).
    // The stored switch is a wish: the hero said "Mono audio On" over stereo sound.
    property string monoLive: ""
    property var monoPutBack: null         // the value a failed run put back: its own commit has nothing to apply
    function readMono() { if (page.monoOn && !monoApply.running) monoRead.fresh(); }
    Reading {
        id: monoRead
        running: false
        command: ["env", "nyxus-mono-audio", "status"]
        onAnswered: function (code, text) {
            var t = code === 0 ? text.trim() : "";
            if (!monoApply.running) page.monoLive = t === "on" || t === "off" ? t : "unknown";
        }
    }
    Process {
        id: monoApply
        running: false
        command: ["env", "nyxus-mono-audio", "apply"]
        property bool again: false         // switched once more while it ran: it is let finish, then run again
        property bool asked: false
        onRunningChanged: if (!monoApply.running && monoApply.again) { monoApply.again = false; monoApply.running = true; }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") monoApply.said = m.split("\n")[0];
            }
        }
        property string said: ""
        onStarted: { monoApply.said = ""; monoApply.asked = page.monoOn; page.monoPutBack = null; }
        onExited: function (code) {
            page.monoLive = code === 0 ? (monoApply.asked ? "on" : "off") : "unknown";
            page.monoNote = code === 0 ? ""
                : code === 127 ? qsTr("Mono audio was not applied · its tool is not installed")
                : monoApply.said !== "" ? qsTr("Mono audio was not applied: %1").arg(monoApply.said)
                : qsTr("Mono audio was not applied (error %1)").arg(code);
            // nothing changed in the sound, so the switch goes back (unless it was flipped again meanwhile)
            if (code !== 0 && !monoApply.again && page.monoOn === monoApply.asked) {
                page.monoPutBack = !monoApply.asked;
                SettingsStore.setValue("mono_audio", !monoApply.asked);
            }
        }
    }

    // One commit can carry many keys: "Reset Accessibility" clears all of them in one
    // clearValues() call. Every key is looked at and each applier runs at most once.
    // (P1-A11y1: this used to `return` at the FIRST match, and the reset list starts with
    // sticky_keys … mono_audio, so a reset re-ran mono audio and stopped there: GTK apps
    // kept high contrast / large text and the colour filter stayed on the screen.)
    function appliersFor(keys) {
        var want = { apps: false, mono: false, colour: false };
        for (var i = 0; i < (keys ? keys.length : 0); ++i) {
            var k = String(keys[i]);
            if (k === "reduced_motion" || k === "font_scale" || k === "high_contrast")
                want.apps = true;
            else if (k === "mono_audio")
                want.mono = true;
            else if (k === "colour_vision_filter" || k === "colour_vision_severity")
                want.colour = true;
        }
        return want;
    }

    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            var want = page.appliersFor(keys);
            if (want.apps)
                page.applyApps();
            if (want.mono && page.monoPutBack !== page.monoOn) {
                // a running helper is let finish: stopping it half way counted as a failure
                if (monoApply.running) monoApply.again = true;
                else monoApply.running = true;
            }
            if (want.colour && !page.colourIs(page.colourPutBack))
                page.applyColourVision();
        }
    }

    // ── OVERVIEW ─────────────────────────────────────────────────────────
    ownStage: true

    // ══ THE READING PLATE (T-0144): what the page opens on ═══════════════════════════════════════
    // A specimen of the desktop's own lettering, at the size it is set to right now, over a rule with the three sizes
    // this page offers and a knob where it stands. Beside it the board: one pill for every aid, lit while that aid is
    // on, and each one takes you to the place it is set. Every pill reads what the page already knows (the stored
    // switches, and what its own probe found running); an aid that is off and has no quiet state to tell is not listed.
    readonly property string colourWord: page.colourVision === "off" ? qsTr("Off") : page.colourVision.charAt(0).toUpperCase() + page.colourVision.slice(1)
    readonly property string monoWord: monoApply.running ? qsTr("Applying…") : page.monoLive === "on" ? qsTr("On") : page.monoLive === "off" ? qsTr("Not applied")
                                     : page.monoLive === "" ? qsTr("Checking…") : qsTr("not known")
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Accessibility")
            tone: page.aidsOn > 0 ? "ok" : "dim"
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 2 : 1
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                // the specimen
                SetHero.Plate {
                    id: specimen
                    Layout.alignment: Qt.AlignTop
                    // the plate grows with the text it shows, so its three stop names never meet
                    implicitWidth: stage.wide ? Math.min(Math.round(232 * Math.max(1, Theme.typeScale)), Math.round(stage.width * 0.42)) : stage.width - 2 * stage.pad
                    implicitHeight: specimenCol.implicitHeight + 2 * Theme.s6
                    lift: 2
                    lit: stage.lit
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("Text size") + ": " + Math.round(page.textScale * 100) + "%"
                    ColumnLayout {
                        id: specimenCol
                        x: Theme.s6
                        y: Theme.s6
                        width: parent.width - 2 * Theme.s6
                        spacing: Theme.s4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text {
                                id: specimenAa
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: "Aa"
                                color: Theme.swText
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.typePx(46)
                                font.weight: Font.Light
                                Behavior on font.pixelSize { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                            }
                            Item { Layout.fillWidth: true }
                            SetHero.Figure {
                                Layout.alignment: Qt.AlignBottom
                                px: Theme.tTitle
                                value: String(Math.round(page.textScale * 100))
                                unit: "%"
                            }
                        }
                        // the three sizes this page offers, and where the text stands (other pages can set it between)
                        Item {
                            id: stops
                            Layout.fillWidth: true
                            implicitHeight: Theme.s8 + Theme.s4
                            readonly property real lo: 0.85
                            readonly property real hi: 1.40
                            function at(v) { return Math.max(0, Math.min(1, (v - stops.lo) / (stops.hi - stops.lo))); }
                            SetHero.Meter { width: parent.width; value: stops.at(page.textScale); knob: true; tone: page.textScale > 1.001 ? "ok" : "" }
                            // the names stand in order under the track (first at its start, last at its end): at a large
                            // text size the three stops are closer than their names are wide
                            RowLayout {
                                y: Theme.s6
                                width: parent.width
                                spacing: Theme.s2
                                Repeater {
                                    model: [{ v: 1.0, t: qsTr("Default") }, { v: 1.15, t: qsTr("Large") }, { v: 1.3, t: qsTr("Larger") }]
                                    delegate: SetHero.Tag {
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        horizontalAlignment: index === 0 ? Text.AlignLeft : index === 2 ? Text.AlignRight : Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: modelData.t
                                        on: Math.abs(page.textScale - modelData.v) < 0.01
                                    }
                                }
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    SetHero.Words {
                        tone: stage.tone
                        title: page.aidsOn === 0 ? qsTr("No aids are on") : page.aidsOn === 1 ? qsTr("1 aid is on") : qsTr("%1 aids are on").arg(page.aidsOn)
                        sub: qsTr("Every change is live, on every page and in every app that follows the desktop")
                    }
                    // the board
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        SetHero.Pill { label: qsTr("Text"); value: Math.round(page.textScale * 100) + "%"; tone: "ok"; hollow: !(page.textScale > 1.001); go: function () { page.reveal(textCard); } }
                        SetHero.Pill { label: qsTr("Motion"); value: page.reduced ? qsTr("Still") : qsTr("Full"); tone: "ok"; hollow: !page.reduced; go: function () { page.reveal(motionCard); } }
                        SetHero.Pill { visible: page.lessClear; label: qsTr("Reduce transparency"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(motionCard); } }
                        SetHero.Pill { label: qsTr("Contrast"); value: page.contrast ? qsTr("High") : qsTr("Normal"); tone: "ok"; hollow: !page.contrast; go: function () { page.reveal(contrastCard); } }
                        SetHero.Pill { label: qsTr("Colour"); value: page.colourWord; tone: "ok"; hollow: page.colourVision === "off"; go: function () { page.reveal(colourCard); } }
                        SetHero.Pill { visible: page.orcaRunning; label: qsTr("Screen reader"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(toolsCard); } }
                        SetHero.Pill { visible: page.oskRunning; label: qsTr("On-screen keyboard"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(toolsCard); } }
                        SetHero.Pill { visible: page.zoom > 1.01; label: qsTr("Zoom"); value: page.zoom.toFixed(2) + "×"; tone: "ok"; go: function () { page.reveal(lensCard); } }
                        SetHero.Pill { visible: page.keysOffered && page.stickyOn; label: qsTr("Sticky keys"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(keysCard); } }
                        SetHero.Pill { visible: page.keysOffered && page.slowOn; label: qsTr("Slow keys"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(keysCard); } }
                        SetHero.Pill { visible: page.keysOffered && page.bounceOn; label: qsTr("Bounce keys"); value: qsTr("On"); tone: "ok"; go: function () { page.reveal(keysCard); } }
                        SetHero.Pill { visible: page.monoOn; label: qsTr("Mono audio"); value: page.monoWord; tone: page.monoLive === "on" ? "ok" : page.monoLive === "off" ? "warn" : ""; go: function () { page.reveal(audioCard); } }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        SetButton { text: qsTr("Fonts"); icon: "type"; onClicked: Bus.openSettings("fonts") }
                        SetButton { text: qsTr("Pointer"); icon: "cur"; onClicked: Bus.openSettings("cursor") }
                        SetButton { text: qsTr("Keyboard"); icon: "kb"; onClicked: Bus.openSettings("keyboard") }
                    }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Aids")
        icon: "access"
        status: page.aidsOn > 0 ? qsTr("%1 active").arg(page.aidsOn) : qsTr("None active")
        level: page.aidsOn > 0 ? 0 : -1
        live: qsTr("settings")
        readouts: [
            { label: qsTr("Text scale"), value: String(Math.round(page.textScale * 100)), unit: "%" },
            { label: qsTr("Motion"), value: page.reduced ? qsTr("Reduced") : qsTr("Full") },
            { label: qsTr("Contrast"), value: page.contrast ? qsTr("High") : qsTr("Normal") },
            { label: qsTr("Colour"), value: page.colourVision === "off" ? qsTr("Off") : page.colourVision.charAt(0).toUpperCase() + page.colourVision.slice(1) }
        ]
    }

    // ── MOTION ───────────────────────────────────────────────────────────
    SetCard {
        id: motionCard
        heading: qsTr("Motion")
        tone: page.tone
        note: qsTr("Reduce motion keeps Start and the flyout still, shows toasts at once "
                   + "instead of sliding them, stops the screensaver twinkling and turns off the pointer "
                   + "trail. Pressed controls still show a clear change. Apps that follow the "
                   + "system animation setting follow too.")

        SetRow {
            icon: "wind"
            title: qsTr("Reduce motion")
            sub: page.appsNote(1) !== "" ? page.appsNote(1)
                 : page.reduced ? qsTr("On · the desktop holds still")
                 : qsTr("Off · animations play as usual")
            SetSwitch { key: "reduced_motion"; defaultValue: false; tone: page.tone }
        }

        // polish-1207: the second switch the owner approved on 12-04 (decisions #43) and that was never built.
        // Opt-in, default off, so the shipped look does not move.
        SetRow {
            icon: "layers"
            title: qsTr("Reduce transparency")
            sub: page.lessClear ? qsTr("On · panels are solid, the layers stay")
                                : qsTr("Off · panels let the wallpaper through")
            SetSwitch { key: "reduced_transparency"; defaultValue: false; tone: page.tone }
        }
    }

    // ── TEXT ─────────────────────────────────────────────────────────────
    SetCard {
        id: textCard
        heading: qsTr("Text")
        tone: page.tone
        note: qsTr("Applies to GTK apps and to the desktop itself. "
                   + "The Scale setting on the Fonts page changes the same value.")

        SetRow {
            icon: "type"
            title: qsTr("Text size")
            sub: page.appsNote(2) !== "" ? page.appsNote(2) : qsTr("Make text bigger in apps and Settings")
            SetChoice {
                key: "font_scale"
                defaultValue: 1.0
                tone: page.tone
                options: [
                    { value: 1.0,  label: qsTr("Default") },
                    { value: 1.15, label: qsTr("Large") },
                    { value: 1.3,  label: qsTr("Larger") }
                ]
            }
        }
    }

    // ── CONTRAST ─────────────────────────────────────────────────────────
    SetCard {
        id: contrastCard
        heading: qsTr("Contrast")
        tone: page.tone
        note: qsTr("Apps that support high contrast switch over, and the desktop "
                   + "gains contrast too (brighter hairlines, a thicker keyboard focus ring).")

        SetRow {
            icon: "sun"
            title: qsTr("High contrast")
            sub: page.appsNote(4) !== "" ? page.appsNote(4)
                 : page.contrast ? qsTr("On · apps that support it switch over")
                               : qsTr("Off · the usual contrast")
            SetSwitch { key: "high_contrast"; defaultValue: false; tone: page.tone }
        }
    }

    // ── COLOUR VISION ───────────────────────────────────────────────────
    SetCard {
        id: colourCard
        heading: qsTr("Colour vision")
        tone: page.tone
        note: qsTr("A screen filter corrects colours for protanopia, deuteranopia or "
                   + "tritanopia. Strength blends from no correction to full correction, "
                   + "so partial colour blindness is not over-corrected.")

        SetRow {
            icon: "eye"
            title: qsTr("Colour filter")
            sub: page.filterNote !== "" ? page.filterNote
                 : page.colourVision === "off"
                 ? qsTr("Off · the screen colours are not changed")
                 : qsTr("On · the whole screen is corrected")
            available: page.shaderHere
            unavailableReason: page.probed ? qsTr("Colour filters need the nyxus-shader tool, which is missing")
                                           : qsTr("Looking…")
            SetChoice {
                key: "colour_vision_filter"
                defaultValue: "off"
                tone: page.tone
                segmentLimit: 4
                options: [
                    { value: "off", label: qsTr("Off") },
                    { value: "protanopia", label: qsTr("Protanopia") },
                    { value: "deuteranopia", label: qsTr("Deuteranopia") },
                    { value: "tritanopia", label: qsTr("Tritanopia") }
                ]
            }
        }

        SetRow {
            icon: "gauge"
            title: qsTr("Strength")
            sub: qsTr("Raise it until colours look right, no further")
            available: page.shaderHere && page.colourVision !== "off"
            unavailableReason: page.probed ? qsTr("Colour filters need the nyxus-shader tool, which is missing")
                                           : qsTr("Looking…")
            SetSlider {
                key: "colour_vision_severity"
                defaultValue: 0.70
                from: 0.0
                to: 1.0
                snap: 0.05
                live: false
                tone: page.tone
                suffix: "%"
                format: function (v) { return String(Math.round(v * 100)); }
            }
        }
    }

    // ── ASSISTIVE TOOLS ──────────────────────────────────────────────────
    // "Show keyboard now" is a row (it was a bare button under the rows) and an action's result is
    // the caption of the row it came from (it was a title-only row of its own).
    SetCard {
        id: toolsCard
        heading: qsTr("Assistive tools")
        tone: page.tone
        note: qsTr("These are the tools this machine actually has. Orca reads the "
                   + "screen aloud; squeekboard appears when a text field is selected.")

        // without this the section was simply empty, which reads as "nothing is installed"
        SetRow {
            visible: page.probeFailed
            icon: "warn"
            title: qsTr("The tools could not be checked")
            sub: qsTr("Which ones are here and running is unknown · this page keeps asking")
        }

        SetRow {
            icon: "sound-high"
            title: qsTr("Screen reader")
            sub: page.lastAct === "orca" && page.lastNote !== "" ? page.lastNote
                 : page.orcaRunning ? (page.shellExposed ? qsTr("Orca is reading the screen aloud")
                                                          : qsTr("Orca is on · the desktop itself joins after the shell restarts"))
                 : qsTr("Orca is installed but switched off")
            available: page.orcaBin !== ""
            unavailableReason: page.probed ? qsTr("The Orca screen reader is not installed")
                                           : qsTr("Looking…")
            SetSwitch {
                checked: page.orcaRunning
                pending: act.running && page.lastAct === "orca"
                enabled: !act.running && page.toolsKnown
                tone: page.tone
                onToggled: function (v) { page.setOrca(v); }
            }
        }

        SetRow {
            icon: "kb"
            title: qsTr("On-screen keyboard")
            sub: page.lastAct === "osk" && page.lastNote !== "" ? page.lastNote
                 : page.oskRunning ? qsTr("On · appears when you tap a text field")
                 : qsTr("Installed but switched off")
            available: page.oskBin !== ""
            unavailableReason: page.probed ? qsTr("The squeekboard on-screen keyboard is not installed")
                                           : qsTr("Looking…")
            SetSwitch {
                checked: page.oskRunning
                pending: act.running && page.lastAct === "osk"
                enabled: !act.running && page.toolsKnown
                tone: page.tone
                onToggled: function (v) { page.setOsk(v); }
            }
        }

        SetRow {
            icon: "kb"
            title: qsTr("Show the keyboard now")
            sub: qsTr("Brings it up before you tap a text field")
            available: page.oskRunning
            SetButton {
                text: qsTr("Show")
                tone: page.tone
                busy: act.running && page.lastAct === "osk"
                onClicked: page.showOsk()
            }
        }
    }

    // ── MAGNIFIER ────────────────────────────────────────────────────────
    // Shown only when the magnifier exists (an empty Magnifier section still took its share of the
    // column's spacing: the ~70 px gap the audit found under On-screen keyboard). Zoom in and Zoom
    // out are one stepper, the row's one control; Reset is a row of its own, shown only while
    // zoomed in (the three were bare buttons under a title-only row).
    SetCard {
        id: lensCard
        heading: qsTr("Magnifier")
        tone: page.tone
        visible: page.lensHere
        note: qsTr("Zoom follows the pointer. You can also use Super+Alt+scroll, "
                   + "Super+Alt+= and Super+Alt+-; Super+Alt+middle-click resets it.")

        SetRow {
            icon: "zoom"
            title: qsTr("Zoom")
            sub: page.lastAct === "lens" && page.lastNote !== "" ? page.lastNote
                 : !page.zoomRead ? qsTr("The zoom now could not be read · Super+Alt+scroll zooms too")
                 : qsTr("%1× now · Super+Alt+scroll zooms too").arg(page.zoom.toFixed(2))
            available: page.lensHere
            unavailableReason: page.probed ? qsTr("The screen magnifier is not available on this desktop")
                                           : qsTr("Looking…")
            Row {
                spacing: Theme.s2
                SetButton {
                    text: qsTr("−")
                    tone: page.tone
                    small: true
                    Accessible.name: qsTr("Zoom out")
                    onClicked: page.lens("out")
                }
                SetButton {
                    text: qsTr("+")
                    tone: page.tone
                    small: true
                    Accessible.name: qsTr("Zoom in")
                    onClicked: page.lens("in")
                }
            }
        }

        SetRow {
            icon: "undo"
            title: qsTr("Reset zoom")
            sub: qsTr("Back to the normal size")
            available: page.lensHere && page.zoom > 1.001
            SetButton {
                text: qsTr("Reset")
                second: true
                tone: page.tone
                onClicked: page.lens("reset")
            }
        }
    }

    // ── KEYBOARD ONLY ────────────────────────────────────────────────────
    // A short title and the keys in the caption (audit M: three title-only rows of long
    // sentences, the third cut off mid-word, with a refresh glyph).
    SetCard {
        heading: qsTr("Keyboard only")
        tone: page.tone
        note: qsTr("Every control in Settings is reachable without a pointer.")

        SetRow {
            icon: "kb"
            title: qsTr("Move between controls")
            sub: qsTr("Tab and Shift+Tab · Space or Enter presses · arrows move a slider")
        }
        SetRow {
            icon: "apps"
            title: qsTr("Start, Task view and a terminal")
            sub: qsTr("Super+Space · Super+Tab · Super+Return")
        }
        SetRow {
            icon: "lock"
            title: qsTr("Lock, power and workspaces")
            sub: qsTr("Super+Ctrl+Alt+L · Super+Shift+E · Super+1 to 9")
        }
    }

    // ── KEYBOARD AIDS + MONO (m-42) ──────────────────────────────────────
    // Hyprland has no AccessX layer, so the three key switches are done by the key filter
    // nyxus-accesskeys (scripts/nyxus_accesskeys.py), which reads these same keys from the store.
    SetCard {
        id: keysCard
        objectName: "keyboardAidsCard"
        heading: qsTr("Keyboard aids")
        tone: page.tone
        visible: page.keysOffered       // F-D3-08: only where the service these three need is installed

        SetRow {
            icon: "kb"
            title: qsTr("Sticky keys")
            sub: page.stickyOn ? qsTr("On · tap a modifier once and it waits for the next key; tap twice to lock") + page.keysWait
                               : qsTr("Off · hold modifier keys while pressing the other key")
            SetSwitch { key: "sticky_keys"; defaultValue: false; tone: page.tone }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Slow keys")
            sub: page.slowOn ? qsTr("On · a key must be held for %1 ms to count").arg(page.slowMs) + page.keysWait
                             : qsTr("Off · every touch of a key counts")
            SetSwitch { key: "slow_keys"; defaultValue: false; tone: page.tone }
        }
        SetRow {
            icon: "kb"
            available: page.slowOn
            title: qsTr("Slow keys delay")
            sub: qsTr("How long a key is held before it counts")
            SetSlider {
                key: "slow_keys_ms"; defaultValue: 300; from: 100; to: 2000; snap: 50; live: false; tone: page.tone
                format: function (v) { return Math.round(v) + " ms"; }
            }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Bounce keys")
            sub: page.bounceOn ? qsTr("On · pressing the same key again within %1 ms is ignored").arg(page.bounceMs) + page.keysWait
                               : qsTr("Off · quick repeat presses all count")
            SetSwitch { key: "bounce_keys"; defaultValue: false; tone: page.tone }
        }
        SetRow {
            icon: "kb"
            available: page.bounceOn
            title: qsTr("Bounce keys delay")
            sub: qsTr("How soon after letting go the same key may be pressed again")
            SetSlider {
                key: "bounce_keys_ms"; defaultValue: 500; from: 100; to: 2000; snap: 50; live: false; tone: page.tone
                format: function (v) { return Math.round(v) + " ms"; }
            }
        }
    }

    SetCard {
        id: audioCard
        heading: qsTr("Audio")
        tone: page.tone
        SetRow {
            icon: "sound"
            title: qsTr("Mono audio")
            sub: page.monoNote !== "" ? page.monoNote
               : !page.monoOn ? qsTr("Off · stereo sound")
               : page.monoLive === "" ? page.monoWord
               : page.monoLive === "off" ? qsTr("Switched on, but the sound is still stereo")
               : page.monoLive === "unknown" ? qsTr("Switched on · whether the sound is mixed now could not be read")
               : qsTr("On · left and right are mixed so both ears hear everything")
            chip: page.monoNote !== "" || (page.monoOn && page.monoLive === "off" && !monoApply.running) ? qsTr("Not applied") : ""
            chipTone: "warn"
            SetSwitch { key: "mono_audio"; defaultValue: false; tone: page.tone; pending: monoApply.running }
        }
    }

    // ── ALSO ON THIS MACHINE ─────────────────────────────────────────────
    // Pointer size lives on the Mouse pointer page (one key, cursor_size);
    // this row is the door to it so nobody has to know that. The other two
    // rows are what a person searches for here ("sticky keys", "mono
    // audio"). They are real gaps (fix-settings, 2026-11-27):
    //   · Sticky / slow / bounce keys need the compositor: Hyprland 0.56.2
    //     (and 0.57) has no AccessX layer (hyprctl descriptions lists none).
    //   · Mono audio needs a PipeWire down-mix sink in front of the speakers
    //     and would sit beside the EasyEffects Deep Bass chain, which must
    //     not change; it has to be built and heard by the owner first.
    // Grammar 9c hides a row that cannot act, so those two are not drawn; they
    // stay here so the search words keep landing on this page.
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        // Phase 10: one plain line says what is missing (the rows themselves stay hidden: grammar 9c, no
        // disabled rows). Shake-to-find is real now and lives on the Mouse pointer page.

        SetRow {
            icon: "cur"
            title: qsTr("Pointer size and shake to find")
            sub: qsTr("A bigger arrow, and a pointer that grows when you shake the mouse")
            navigates: true
            onActivated: Bus.openSettings("cursor")
        }
        SetRow {
            icon: "type"
            title: qsTr("Fonts & text size")
            sub: qsTr("The typeface and its exact size")
            navigates: true
            onActivated: Bus.openSettings("fonts")
        }
    }

    SetResetRow {
        what: qsTr("Accessibility")
        // every switch this page draws (reduced_transparency is the Motion card's second switch and
        // was left out, so a reset kept solid panels on)
        keys: ["sticky_keys", "slow_keys", "slow_keys_ms", "bounce_keys", "bounce_keys_ms", "mono_audio", "reduced_motion",
               "reduced_transparency", "font_scale", "high_contrast",
               "colour_vision_filter", "colour_vision_severity"]
    }
}
