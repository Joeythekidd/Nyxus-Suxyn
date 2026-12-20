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
// screen shader through bin/nyxus-shader, using published daltonization
// correction matrices and a severity blend so partial CVD is not forced to
// the full correction.
//
// ISO ice: named Theme tokens only, no hex. No restructure of any host.
import Quickshell
import Quickshell.Io
import QtQuick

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
    property string appsNote: ""
    property string filterNote: ""

    // One sh, one pass, tab-separated facts. pgrep -x is exact-name; the
    // zoom is hyprctl's own JSON so no jq is needed here.
    Process {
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
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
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
                        var z = 1.0;
                        try {
                            var j = JSON.parse(v);
                            if (j && typeof j["float"] === "number")
                                z = j["float"];
                        } catch (e) {
                            z = 1.0;
                        }
                        page.zoom = z > 0 ? z : 1.0;
                    }
                }
                page.probed = true;
                if (page.colourAfterProbe) {
                    page.colourAfterProbe = false;
                    page.applyColourVision();
                }
            }
        }
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        probe.running = true;
        SettingsCatalog.probeAccessKeys();
    }

    Component.onCompleted: { probe.running = true; SettingsCatalog.probeAccessKeys(); }

    // Re-probe a beat after an action (a daemon needs a moment to appear
    // in pgrep), and slowly while the page is up — someone may start orca
    // from a keybind or close squeekboard from its own button.
    Timer {
        id: reprobe
        interval: 1200
        repeat: false
        onTriggered: if (!probe.running) probe.running = true
    }
    Timer {
        interval: 4000
        repeat: true
        running: page.visible
        onTriggered: if (!probe.running) probe.running = true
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
    //   3. Orca itself, started/stopped.
    // The shell can only join the bus at its own next start, so `shellExposed` (the env the
    // running qs actually has) tells the row whether a restart is still owed.
    readonly property bool shellExposed: Quickshell.env("QT_LINUX_ACCESSIBILITY_ALWAYS_ON") === "1"
    function setOrca(on) {
        page.run(["sh", "-c",
            'flag="${XDG_CONFIG_HOME:-$HOME/.config}/nyxus/screen-reader-on"; '
          + 'if [ "$1" = on ]; then '
          + '  mkdir -p "$(dirname "$flag")" && : > "$flag" || echo "Could not record the screen-reader setting" >&2; '
          + '  if command -v gsettings >/dev/null 2>&1; then gsettings set org.gnome.desktop.interface toolkit-accessibility true || echo "gsettings did not accept the change" >&2; fi; '
          + '  pgrep -x orca >/dev/null 2>&1 || setsid -f orca --replace >/dev/null 2>&1 </dev/null; '
          + 'else '
          + '  pkill -x orca 2>/dev/null || true; '
          + '  rm -f "$flag"; '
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
        onExited: function (code) { page.appsNote = code === 0 ? "" : qsTr("Apps were not told · gsettings did not answer"); }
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
            'command -v gsettings >/dev/null 2>&1 || exit 0; '
          + 'rc=0; '
          + 'gsettings set org.gnome.desktop.interface enable-animations "$1" 2>/dev/null || rc=1; '
          + 'gsettings set org.gnome.desktop.interface text-scaling-factor "$2" 2>/dev/null || rc=1; '
          + 'gsettings set org.gnome.desktop.a11y.interface high-contrast "$3" 2>/dev/null || rc=1; '
          + 'exit $rc',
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
                    page.filterNote = m.split("\n")[0];
            }
        }
        onRunningChanged: {
            if (!shaderApply.running && shaderApply.pending) {
                shaderApply.pending = false;
                page.applyColourVision();
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.filterNote === "")
                page.filterNote = qsTr("Could not apply the colour filter");
            else if (code === 0)
                page.filterNote = "";
        }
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
        shaderApply.command = ["nyxus-shader", "colorblind",
                               page.colourVision, String(page.colourVisionSeverity)];
        shaderApply.running = true;
    }

    // Mono audio: `apply` reads mono_audio from the store file and turns the PipeWire down-mix on or off.
    Process {
        id: monoApply
        running: false
        command: ["nyxus-mono-audio", "apply"]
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
            if (want.mono) {
                monoApply.running = false;
                monoApply.running = true;
            }
            if (want.colour)
                page.applyColourVision();
        }
    }

    // ── OVERVIEW ─────────────────────────────────────────────────────────
    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "access"
        heroTitle: page.aidsOn === 0 ? qsTr("No aids are on") : page.aidsOn === 1 ? qsTr("1 aid is on") : qsTr("%1 aids are on").arg(page.aidsOn)
        heroSub: qsTr("Every change is live, on every page and in every app that follows the desktop")
        heroReads: [
            { label: qsTr("Text"), value: String(Math.round(page.textScale * 100)), unit: "%", frac: Math.min(1, page.textScale / 2), note: page.textScale === 1 ? qsTr("the standard size") : page.textScale > 1 ? qsTr("larger than standard") : qsTr("smaller than standard") },
            { label: qsTr("Motion"), value: page.reduced ? qsTr("Still") : qsTr("Full"), note: page.reduced ? qsTr("things appear at once") : qsTr("things glide and fade") },
            { label: qsTr("Contrast"), value: page.contrast ? qsTr("High") : qsTr("Normal"), note: page.contrast ? qsTr("every edge is drawn") : qsTr("the desktop's own") },
            { label: qsTr("Colour"), value: page.colourVision === "off" ? qsTr("Off") : page.colourVision.charAt(0).toUpperCase() + page.colourVision.slice(1), note: page.colourVision === "off" ? qsTr("no filter") : qsTr("filter on the whole screen") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Fonts"); icon: "type"; onClicked: Bus.openSettings("fonts") }
            SetButton { text: qsTr("Pointer"); icon: "cur"; onClicked: Bus.openSettings("cursor") }
            SetButton { text: qsTr("Keyboard"); icon: "kb"; onClicked: Bus.openSettings("keyboard") }
        } }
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
        heading: qsTr("Motion")
        tone: page.tone
        note: qsTr("Reduce motion keeps Start and the flyout still, fades toasts instead of "
                   + "sliding them, stops the screensaver twinkling and turns off the pointer "
                   + "trail. Pressed controls still show a clear change. Apps that follow the "
                   + "system animation setting follow too.")

        SetRow {
            icon: "wind"
            title: qsTr("Reduce motion")
            sub: page.appsNote !== "" ? page.appsNote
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
        heading: qsTr("Text")
        tone: page.tone
        note: qsTr("Applies to GTK apps and to the desktop itself. "
                   + "The Scale setting on the Fonts page changes the same value.")

        SetRow {
            icon: "type"
            title: qsTr("Text size")
            sub: qsTr("Make text bigger in apps and Settings")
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
        heading: qsTr("Contrast")
        tone: page.tone
        note: qsTr("Apps that support high contrast switch over, and the desktop "
                   + "gains contrast too (brighter hairlines, a thicker keyboard focus ring). "
                   + "Both looks keep their accent colours.")

        SetRow {
            icon: "sun"
            title: qsTr("High contrast")
            sub: page.contrast ? qsTr("On · apps that support it switch over")
                               : qsTr("Off · the usual contrast")
            SetSwitch { key: "high_contrast"; defaultValue: false; tone: page.tone }
        }
    }

    // ── COLOUR VISION ───────────────────────────────────────────────────
    SetCard {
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
        heading: qsTr("Assistive tools")
        tone: page.tone
        note: qsTr("These are the tools this machine actually has. Orca reads the "
                   + "screen aloud; squeekboard appears when a text field is selected.")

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
                enabled: !act.running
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
                enabled: !act.running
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
        heading: qsTr("Magnifier")
        tone: page.tone
        visible: page.lensHere
        note: qsTr("Zoom follows the pointer. You can also use Super+Alt+scroll, "
                   + "Super+Alt+= and Super+Alt+-; Super+Alt+middle-click resets it.")

        SetRow {
            icon: "zoom"
            title: qsTr("Zoom")
            sub: page.lastAct === "lens" && page.lastNote !== "" ? page.lastNote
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
        heading: qsTr("Audio")
        tone: page.tone
        SetRow {
            icon: "sound"
            title: qsTr("Mono audio")
            sub: page.monoOn ? qsTr("On · left and right are mixed so both ears hear everything")
                             : qsTr("Off · stereo sound")
            SetSwitch { key: "mono_audio"; defaultValue: false; tone: page.tone }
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
