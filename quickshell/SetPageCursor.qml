pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Mouse pointer.   MODULE 2.
//
// ── the backend ─────────────────────────────────────────────────────────
// A cursor theme has to be told to three things, and missing any one of them
// is why "my cursor changed everywhere except one window" is such a common
// complaint on Wayland:
//
//   the compositor   `hyprctl setcursor <theme> <size>` — Hyprland's own
//                    pointer, which is what you see over the desktop and over
//                    any client that does not set its own
//   the environment  `XCURSOR_THEME` / `XCURSOR_SIZE` — read by XWayland and
//                    by toolkits at start-up, so newly launched apps agree
//   GTK              `gsettings … cursor-theme` / `cursor-size`, which GTK
//                    apps re-read live
//
// The first two are `HyprApply.qml`'s job (it already owns the hyprctl batch
// and the env keywords); this page writes the store keys it watches, and does
// the gsettings half itself.
//
// "Hide while typing" is real (Phase 10): cursor:hide_on_key_press through
// HyprApply. "Find the pointer by shaking it" is real too (PointerCursor + HyprApply).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Mouse pointer")
    blurb: qsTr("How the pointer looks, how big it is, and how easy it is to find.")

    property var themes: []
    property bool probed: false

    Process {
        id: themeList
        running: false
        command: ["sh", "-c",
            'for base in "$HOME/.local/share/icons" "$HOME/.icons" '
          + '            /usr/share/icons /usr/local/share/icons; do '
          + '  [ -d "$base" ] || continue; '
          + '  for d in "$base"/*/; do '
          + '    [ -d "$d/cursors" ] || continue; '
          + '    n=$(basename "$d"); '
          + '    c=$(ls "$d/cursors" 2>/dev/null | wc -l); '
          + '    printf "%s\\t%s\\n" "$n" "$c"; '
          + '  done; '
          + 'done | sort -u; echo scan-whole']      // its last line: without it the scan was cut short, or never ran

        stdout: StdioCollector {
            onStreamFinished: {
                var seen = {};
                var out = [];
                var lines = String(this.text).split("\n");
                if (lines.indexOf("scan-whole") < 0) { page.scanLost(); return; }
                for (var i = 0; i < lines.length; ++i) {
                    if (lines[i] === "scan-whole") continue;
                    var f = lines[i].split("\t");
                    var name = (f[0] || "").trim();
                    if (name === "" || seen[name])
                        continue;
                    var count = parseInt(f[1], 10);
                    // A "cursors" directory with one or two files is a partial
                    // theme that inherits the rest; usable, but worth saying so,
                    // because it is why some pointers change and others do not.
                    seen[name] = true;
                    out.push({
                        value: name,
                        label: name,
                        sub: isNaN(count) ? ""
                             : count < 20 ? count + qsTr(" shapes · the rest come from the default")
                                          : count + qsTr(" shapes")
                    });
                }
                out.sort(function (a, b) { return a.label.localeCompare(b.label); });
                // An unset key ("") matched no option and drew a BLANK box
                // (QA 2026-11-20); "System default" is a real choice, listed.
                if (out.length > 0)
                    out.unshift({ value: "", label: qsTr("System default"), sub: "" });
                page.themes = out;
                page.probed = true;
                // only a whole scan clears a failure (the exited signal's order
                // against this one is not promised, so an answer is the only proof)
                page.scanFailed = false;
            }
        }
        // T-0244: the scan not running at all (the shell could not start) was silent
        onExited: function (code) { if (code !== 0) page.scanLost(); }
    }
    // the themes of the scan before are not offered as if they were still there; the choice made stays in the menu
    function scanLost() {
        page.themes = page.theme === "" ? [] : [{ value: "", label: qsTr("System default"), sub: "" }, { value: page.theme, label: page.theme, sub: "" }];
        page.scanFailed = true;
        page.probed = true;
    }
    property bool scanFailed: false
    // the number of INSTALLED themes: the "System default" row is a choice, not a theme on disk
    readonly property int installedThemes: Math.max(0, page.themes.length - 1)

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        themeList.running = true;
    }

    Component.onCompleted: themeList.running = true

    readonly property string theme: SettingsStore.stringValue("cursor_theme", "")
    readonly property int cursorSize: SettingsStore.numberValue("cursor_size", 24)
    property bool _gtkPending: false

    Process {
        id: gtkApply
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Cursor: " + m);
            }
        }
        onExited: function (code) {
            page.track(code, qsTr("Could not set the pointer for other apps."));
            if (page._gtkPending) {
                page._gtkPending = false;
                Qt.callLater(page.applyGtk);
            }
        }
    }

    function applyGtk() {
        if (gtkApply.running) {
            page._gtkPending = true;
            return;
        }
        page._gtkPending = false;
        var effTheme = page.theme !== "" ? page.theme : HyprApply.effectiveCursorTheme;
        gtkApply.command = ["sh", "-c",
            'command -v gsettings >/dev/null 2>&1 || exit 0; '
          + 'rc=0; '
          + 'if [ -n "$1" ]; then gsettings set org.gnome.desktop.interface cursor-theme "$1" || rc=1; fi; '
          + 'gsettings set org.gnome.desktop.interface cursor-size "$2" || rc=1; '
          + 'exit $rc',
            "sh", effTheme, String(Math.round(page.cursorSize))];
        gtkApply.running = true;
    }

    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            if (!keys || keys.length === 0) {
                page.applyGtk();
                return;
            }
            for (var i = 0; i < keys.length; ++i)
                if (String(keys[i]).indexOf("cursor_") === 0) {
                    page.applyGtk();
                    return;
                }
        }
    }

    // ══ OVERVIEW ═══════════════════════════════════════════════════════
    // Redesign 2026-11-28 (audit L): the summary row was titled "Mouse pointer" (the page's own
    // name) with a "System default" chip that repeated the theme menu below. It now names the theme
    // and the size, and carries no chip.
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "pointer"
            // T-0244: with no theme chosen the hero names the one actually drawn (the default
            // the compositor resolved), instead of a generic line
            title: page.theme !== "" ? page.theme.replace(/[-_]/g, " ")
                 : HyprApply.effectiveCursorTheme !== "" ? HyprApply.effectiveCursorTheme.replace(/[-_]/g, " ")
                 : qsTr("The system's own pointer")
            status: page.probed ? qsTr("In use") : qsTr("Reading"); statusTone: page.probed ? "ok" : "dim"
            sub: page.theme === "" && HyprApply.effectiveCursorTheme !== "" ? qsTr("The system default · on the desktop, in every window and over the bar") : qsTr("On the desktop, in every window and over the bar")
            reads: [
                { label: qsTr("Size"), value: String(page.cursorSize), unit: "px", frac: Math.min(1, page.cursorSize / 64), note: page.cursorSize === 24 ? qsTr("the standard size") : page.cursorSize > 24 ? qsTr("larger than standard") : qsTr("smaller than standard") },
                page.scanFailed ? { label: qsTr("Themes"), value: "—", note: qsTr("could not be counted") }
                : { label: qsTr("Themes"), value: page.probed ? String(page.installedThemes) : "", note: page.probed ? qsTr("installed to choose from") : qsTr("counting…") } ]
            SetButton { text: qsTr("Mouse & touchpad"); icon: "mouse"; onClicked: Bus.openSettings("mouse") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Pointer")
            tone: page.tone

            SetRow {
                icon: "cur"
                minH: 70
                title: page.theme !== "" ? page.theme : qsTr("System default pointer")
                sub: page.probed && !page.scanFailed
                     ? (page.themes.length > 2
                        ? qsTr("%1 px · %2 themes installed").arg(page.cursorSize).arg(page.themes.length - 1)
                        : page.themes.length === 2 ? qsTr("%1 px · 1 theme installed").arg(page.cursorSize)
                        : qsTr("%1 px · no other themes installed").arg(page.cursorSize))
                     : qsTr("%1 px").arg(page.cursorSize)
            }
        } }

    // ══ THEME ══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Pointer theme")
        tone: page.tone
        note: page.scanFailed
              ? qsTr("The list of installed themes could not be read, so only the current choice is shown. Your pointer is untouched.")
              : page.probed && page.themes.length === 0
              ? qsTr("No pointer themes are installed besides the built-in one. An installed theme appears in this list.")
              : qsTr("Apps that are already open keep the old pointer until they restart.")

        SetRow {
            icon: "mouse"
            title: qsTr("Theme")
            sub: qsTr("The pointer's shape and colours")

            SetChoice {
                tone: page.tone
                key: "cursor_theme"
                defaultValue: ""
                segmentLimit: 0
                options: page.themes
                emptyText: qsTr("System default")
            }
        }

        SetRow {
            icon: "zoom"
            title: qsTr("Size")
            sub: qsTr("Bigger pointers are easier to follow")

            SetSlider {
                key: "cursor_size"
                tone: page.tone
                from: 16; to: 64; snap: 4; defaultValue: 24
                suffix: " px"
            }
        }

        // A live sample, at the chosen size. Cursor themes ship an
        // `index.theme` and XCursor binaries rather than previewable images,
        // so rather than fake a picture this shows the SIZE honestly — a
        // square of exactly the pixel dimensions the pointer will occupy.
        SetRow {
            icon: "eye"
            title: qsTr("Preview")
            sub: qsTr("How big the pointer will look")

            // A pointer drawn at the chosen size. It was a plain box of that size, which the page
            // verifier read (twice) as an empty checkbox.
            Canvas {
                id: ptr
                readonly property int s: Math.max(page.cursorSize, 16)
                implicitWidth: s
                implicitHeight: s
                onSChanged: requestPaint()
                onAvailableChanged: if (available) requestPaint()
                onPaint: {
                    var g = getContext("2d"); g.reset();
                    var k = ptr.s, p = [[0.14, 0.04], [0.14, 0.84], [0.34, 0.65], [0.48, 0.96], [0.61, 0.90], [0.47, 0.60], [0.75, 0.60]];
                    g.beginPath();
                    for (var i = 0; i < p.length; i++) { if (i === 0) g.moveTo(p[i][0] * k, p[i][1] * k); else g.lineTo(p[i][0] * k, p[i][1] * k); }
                    g.closePath();
                    g.fillStyle = Theme.swText; g.fill();
                    g.lineJoin = "round"; g.lineWidth = Math.max(1, k / 20); g.strokeStyle = Qt.rgba(0, 0, 0, 0.85); g.stroke();
                }
            }
        }
    }

    // ══ FINDING IT ═════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("While you work")
        tone: page.tone

        // Phase 10: a real switch now — Hyprland's cursor:hide_on_key_press, applied by HyprApply.qml
        // (one batch with the rest of the input keywords, at login and on every change).
        SetRow {
            icon: "type"
            title: qsTr("Hide while typing")
            sub: qsTr("The pointer disappears when you type and comes back when the mouse moves")
            SetSwitch { key: "cursor_hide_typing"; defaultValue: false; tone: page.tone }
        }

        // Phase 10: real now — PointerCursor watches for a shake (it only reads where the pointer is) and
        // HyprApply draws the pointer 2.5x for a moment.
        SetRow {
            icon: "cur"
            title: qsTr("Find the pointer by shaking it")
            sub: qsTr("Shake the mouse quickly left and right and the pointer grows for a moment")
            SetSwitch { key: "cursor_shake_find"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Apply again")
            sub: qsTr("For a program that still shows the old pointer")

            SetButton {
                text: qsTr("Apply")
                tone: page.tone
                busy: gtkApply.running
                // T-0122: apply() skips a pointer it has already set, so "again" did nothing; forget it first
                onClicked: { themeList.running = true; HyprApply._lastCursor = ""; HyprApply.apply(); page.applyGtk(); }
            }
        }
    }

    SetResetRow {
        what: qsTr("Mouse pointer")
        keys: ["cursor_theme", "cursor_size", "cursor_hide_typing", "cursor_shake_find"]
    }
}
