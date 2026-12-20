pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Fonts & text size.   MODULE 2.
//
// ── the backend, and why there are three of them ────────────────────────
// A desktop font setting has to reach three different worlds or the machine
// ends up in two typefaces:
//
//   GTK apps      `gsettings set org.gnome.desktop.interface font-name`
//                 (Files, Settings-classic, Thunderbird, Chromium's menus)
//   Qt apps       `~/.config/qt6ct/qt6ct.conf` / `qt5ct`, read at app start
//   rendering     `~/.config/fontconfig/fonts.conf` — hinting, antialiasing
//                 and subpixel order apply to *everything*, including both
//                 of the above
//
// All three are written here, from one choice. `gsettings` persists into dconf
// immediately and running GTK apps follow within a frame; Qt apps pick it up
// the next time they start, which is a Qt fact rather than a bug here, and the
// page says so rather than pretending otherwise.
//
// TRK-4210: until 2026-09-16 this page had to admit that "the shell's own type
// is still Theme.qml". That was the bug: Theme hardcoded the same families and
// pixel ladder no matter what this page saved. Theme now resolves
// ui_font_family/ui_font_mono and scales its ladder from ui_font_size ×
// font_scale, so this window and the rest of the shell are one of the three
// worlds above instead of the exception to them.
//
// Redesign 2026-11-28 (Direction A): one column of SetRows, each with ONE trailing
// control in the row: the family menus (SetChoice — fc-list is long, and offering
// icon fonts as an interface face gives you a window of boxes), the size sliders,
// the hinting switch and the subpixel choice. The old stones with a second control
// under each are gone; every key and every writer is unchanged.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Fonts & text size")
    blurb: qsTr("The typeface the desktop uses, how big it is, and how it is rendered.")

    property var families: []
    property var monoFamilies: []
    property bool probed: false

    Process {
        id: fontList
        running: false
        command: ["sh", "-c",
            'if command -v fc-list >/dev/null 2>&1; then '
          + '  fc-list : family 2>/dev/null; '
          + '  printf "\\037\\n"; '
          + '  fc-list :spacing=100 family 2>/dev/null; '
          + 'fi']

        stdout: StdioCollector {
            onStreamFinished: {
                var parts = String(this.text).split("");
                page.families = page._parse(parts[0] || "");
                page.monoFamilies = page._parse(parts[1] || "");
                page.probed = true;
            }
        }
    }

    function _parse(blob) {
        var seen = {};
        var out = [];
        var lines = blob.split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var name = lines[i].split(",")[0].trim();
            if (name === "" || seen[name])
                continue;
            if (/awesome|emoji|symbols|icons|glyph|webdings|wingdings/i.test(name))
                continue;
            seen[name] = true;
            out.push({ value: name, label: name });
        }
        out.sort(function (a, b) { return a.label.localeCompare(b.label); });
        return out;
    }

    Component.onCompleted: { fontList.running = true; userFontProc.running = true; }

    Process {
        id: applier
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Fonts: " + m);
            }
        }
        // a failure is said in the row it came from (it was amber text floating above the first
        // section, outside every row: audit P6)
        onExited: function (code) { page.applyNote = code === 0 ? "" : qsTr("Could not apply the font change"); }
    }

    readonly property string family: SettingsStore.stringValue("ui_font_family", "Inter")
    readonly property int    size:   SettingsStore.numberValue("ui_font_size", 11)
    readonly property string mono:   SettingsStore.stringValue("ui_font_mono", "JetBrainsMono Nerd Font")
    // TRK-3463: this was `ui_font_scale` — a SECOND spelling of `font_scale`,
    // the exact WIP-108 defect the Accessibility header documents. Both pages
    // wrote gsettings text-scaling-factor from their own key, so the last
    // page visited silently overwrote the other's scale and each then
    // reported a number the screen was not using. One key now, the one
    // Prefs.textScale and the schema (0.85–1.40, "outside that the type
    // blows up or vanishes") already own.
    readonly property real   textScale: SettingsStore.numberValue("font_scale", 1.0)
    readonly property bool   hinting: SettingsStore.boolValue("font_hinting", true)
    readonly property string rgba:   SettingsStore.stringValue("font_rgba", "rgb")

    function apply() {
        if (applier.running)
            return;
        applier.command = ["sh", "-c",
            "            fam=\"$1\"; sz=\"$2\"; mono=\"$3\"; scale=\"$4\"; hint=\"$5\"; rgba=\"$6\"; rc=0\n"
          + "\n"
          + "            if command -v gsettings >/dev/null 2>&1; then\n"
          + "              iface=org.gnome.desktop.interface\n"
          + "              gsettings set $iface font-name \"$fam $sz\"            2>/dev/null || rc=1\n"
          + "              gsettings set $iface document-font-name \"$fam $sz\"   2>/dev/null || rc=1\n"
          + "              gsettings set $iface monospace-font-name \"$mono $sz\" 2>/dev/null || rc=1\n"
          + "              gsettings set $iface text-scaling-factor \"$scale\"    2>/dev/null || rc=1\n"
          + "              if [ \"$hint\" = \"true\" ]; then\n"
          + "                gsettings set $iface font-hinting slight 2>/dev/null || true\n"
          + "              else\n"
          + "                gsettings set $iface font-hinting none   2>/dev/null || true\n"
          + "              fi\n"
          + "              # ── audit-0908 · TRK-3974 ────────────────────────────────\n"
          + "              # This line was \"font-antialiasing rgba\", hardcoded, five lines\n"
          + "              # below a $hint branch that IS written correctly. The fontconfig\n"
          + "              # half below has always honoured the choice\n"
          + "              # (<const>$rgba</const>), so picking \"Off\" turned subpixel off\n"
          + "              # for Qt and fontconfig apps and left every GTK app on subpixel\n"
          + "              # RGB — the page showed one answer and the screen showed two.\n"
          + "              #\n"
          + "              # GTK splits what fontconfig keeps in one key: WHETHER subpixel\n"
          + "              # rendering is used (font-antialiasing) and WHICH ORDER the\n"
          + "              # stripes are in (font-rgba-order). So \"off\" is grayscale, NOT\n"
          + "              # \"none\" — \"none\" is no antialiasing at all, which is a\n"
          + "              # different setting this page does not offer and nobody asked\n"
          + "              # for. rgb and bgr are both subpixel and differ only in order.\n"
          + "              # GNOME 48+ `font-rendering=automatic` forces grayscale on\n"
          + "              # Wayland and ignores rgba. Manual is what lets subpixel land.\n"
          + "              gsettings set $iface font-rendering manual 2>/dev/null || true\n"
          + "              case \"$rgba\" in\n"
          + "                bgr)  gsettings set $iface font-antialiasing rgba      2>/dev/null || true\n"
          + "                      gsettings set $iface font-rgba-order  bgr        2>/dev/null || true ;;\n"
          + "                none) gsettings set $iface font-antialiasing grayscale 2>/dev/null || true ;;\n"
          + "                *)    gsettings set $iface font-antialiasing rgba      2>/dev/null || true\n"
          + "                      gsettings set $iface font-rgba-order  rgb        2>/dev/null || true ;;\n"
          + "              esac\n"
          + "            fi\n"
          + "\n"
          + "            # Qt, read at application start. qt6ct and qt5ct keep the same key.\n"
          + "            for d in \"$HOME/.config/qt6ct\" \"$HOME/.config/qt5ct\"; do\n"
          + "              [ -d \"$d\" ] || continue\n"
          + "              f=\"$d/$(basename \"$d\").conf\"\n"
          + "              [ -f \"$f\" ] || continue\n"
          + "              tmp=\"$f.nyxus.$$\"\n"
          + "              # TRK-3454: the old program was \"/^general=/ {next} {print}\n"
          + "              # END { }\" — it DELETED the general= line and wrote nothing in\n"
          + "              # its place, so \"applies to Qt apps on next start\" was false and\n"
          + "              # every Apply stripped the user's Qt font config a little more.\n"
          + "              # This one drops the old line, writes the fresh value under the\n"
          + "              # [Fonts] header, and appends the section if the file lacks one.\n"
          + "              awk -v val=\"$fam,$sz,-1,5,50,0,0,0,0,0,Regular\" '\n"
          + "                /^general=/ { next }\n"
          + "                { print }\n"
          + "                /^\\\\[Fonts\\\\]/ { infonts=1; print \"general=\\\\\"\" val \"\\\\\"\" }\n"
          + "                END { if (!infonts) { print \"[Fonts]\"; print \"general=\\\\\"\" val \"\\\\\"\" } }\n"
          + "              ' \"$f\" > \"$tmp\" 2>/dev/null && mv \"$tmp\" \"$f\"\n"
          + "            done\n"
          + "\n"
          + "            # Rendering, for everything at once.\n"
          + "            mkdir -p \"$HOME/.config/fontconfig\"\n"
          + "            cat > \"$HOME/.config/fontconfig/fonts.conf\" <<EOF\n"
          + "<?xml version=\"1.0\"?>\n"
          + "<!DOCTYPE fontconfig SYSTEM \"fonts.dtd\">\n"
          + "<!-- Written by NYXUS Settings. Edit it there, not here. -->\n"
          + "<fontconfig>\n"
          + "  <match target=\"font\">\n"
          + "    <edit name=\"antialias\" mode=\"assign\"><bool>true</bool></edit>\n"
          + "    <edit name=\"hinting\" mode=\"assign\"><bool>$hint</bool></edit>\n"
          + "    <edit name=\"hintstyle\" mode=\"assign\"><const>hintslight</const></edit>\n"
          + "    <edit name=\"rgba\" mode=\"assign\"><const>$rgba</const></edit>\n"
          + "    <edit name=\"lcdfilter\" mode=\"assign\"><const>lcddefault</const></edit>\n"
          + "    <edit name=\"embeddedbitmap\" mode=\"assign\"><bool>false</bool></edit>\n"
          + "  </match>\n"
          + "  <match target=\"pattern\">\n"
          + "    <edit name=\"dpi\" mode=\"assign\"><double>96</double></edit>\n"
          + "  </match>\n"
          + "  <alias binding=\"same\">\n"
          + "    <family>JetBrains Mono</family>\n"
          + "    <prefer><family>JetBrainsMono Nerd Font</family></prefer>\n"
          + "  </alias>\n"
          + "  <alias><family>sans-serif</family><prefer><family>$fam</family></prefer></alias>\n"
          + "  <alias><family>monospace</family><prefer><family>$mono</family></prefer></alias>\n"
          + "</fontconfig>\n"
          + "EOF\n"
          + "[ $? -eq 0 ] || rc=1\n"
          + "exit $rc\n",
           "sh", page.family, String(page.size), page.mono,
           page.textScale.toFixed(2), page.hinting ? "true" : "false", page.rgba];
        applier.running = true;
    }

    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            for (var i = 0; i < keys.length; ++i)
                if (String(keys[i]).indexOf("font") === 0
                        || String(keys[i]).indexOf("ui_font") === 0) {
                    page.apply();
                    return;
                }
        }
    }

    // ══ OVERVIEW ═══════════════════════════════════════════════════════
    // Redesign 2026-11-28 (audit fonts H1): the summary row's title was the MONOSPACE family and
    // its chip the interface family ("JetBrainsMono Nerd Font" beside a green "Inter"), two answers
    // to one question. It now names the interface face and size in the title, the rest in the
    // caption, and carries no chip (a family name is a value, not a status).
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "type"; artState: ({ face: page.family, v: Math.min(1, Theme.typeScale / 2) })
            title: page.family
            status: page.probed ? qsTr("%1 pt").arg(page.size) : qsTr("Reading"); statusTone: page.probed ? "ok" : "dim"
            sub: qsTr("The face of the desktop. Code and terminals are set in %1.").arg(page.mono)
            live: ColumnLayout { Layout.fillWidth: true; spacing: 2
                Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: qsTr("The quick brown fox jumps over the lazy dog"); color: Theme.mbW; font.family: page.family; font.pixelSize: Theme.typePx(20); elide: Text.ElideRight; renderType: Theme.textCrisp }
                Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: "0123456789  {}[]()  il1I O0  => != "; color: Theme.mbT2; font.family: page.mono; font.pixelSize: Theme.typePx(13); elide: Text.ElideRight; renderType: Theme.textCrisp } }
            reads: [
                { label: qsTr("Installed"), value: page.probed ? String(page.families.length) : "", note: qsTr("%1 of them for code").arg(page.monoFamilies.length) },
                { label: qsTr("Scale"), value: String(Math.round(Theme.typeScale * 100)), unit: "%", frac: Math.min(1, Theme.typeScale / 2), note: qsTr("everywhere at once") },
                { label: qsTr("Yours"), value: page.userFontsRead ? String(page.userFonts.length) : "", note: page.userFontsFailed ? qsTr("not readable") : page.userFontsRead ? qsTr("added by you") : qsTr("Reading…") } ]
            SetButton { text: qsTr("Accessibility"); icon: "access"; onClicked: Bus.openSettings("access") }
            SetButton { text: qsTr("Appearance"); icon: "brush"; onClicked: Bus.openSettings("appearance") }
        }
    }
    // ══ settings-centrepieces-1212 · the specimen, and choosing a face by eye ══
    property string faceKind: "ui"          // which face the tiles choose: "ui" (interface) | "mono" (code)
    SetCard {
        visible: Theme.mxBleed
        heading: qsTr("Specimen"); bare: true
        SetTypeSpecimen {
            family: page.family; mono: page.mono
            basePx: Math.round(page.size * 1.333 * page.textScale)
        }
    }
    SetCard {
        visible: Theme.mxBleed && page.probed && page.families.length > 0
        heading: qsTr("Choose by eye"); bare: true
        SetChoice {
            Layout.leftMargin: Theme.s6
            options: [ { value: "ui", label: qsTr("Interface") }, { value: "mono", label: qsTr("Code") } ]
            defaultValue: "ui"
            onChosen: function (v) { page.faceKind = String(v); }
        }
        SetFacePick {
            key: page.faceKind === "mono" ? "ui_font_mono" : "ui_font_family"
            defaultValue: page.faceKind === "mono" ? "JetBrainsMono Nerd Font" : "Inter"
            options: page.faceKind === "mono" ? page.monoFamilies : page.families
            sample: page.faceKind === "mono" ? "0O 1lI {} => !=" : "Aa Bb Cc 0123"
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Type")
            tone: page.tone

            SetRow {
                icon: "type"
                minH: 70
                title: qsTr("%1 · %2 pt").arg(page.family).arg(page.size)
                sub: qsTr("Monospace %1 · scale %2%").arg(page.mono).arg(Math.round(page.textScale * 100))
            }
        } }

    // ══ TYPEFACE ═══════════════════════════════════════════════════════
    // Each family is ONE row with its picker in the row (audit fonts H2: the pickers sat under
    // the rows, outside them).
    SetCard {
        heading: qsTr("Typeface")
        tone: page.tone
        note: page.probed && page.families.length === 0
              ? qsTr("No fonts were listed. That usually means the font list tool is "
                     + "missing, not that the computer has no fonts.")
              : qsTr("Applies to apps straight away. Some apps pick it up "
                     + "the next time they start.")

        SetRow {
            icon: "type"
            title: qsTr("Interface")
            sub: qsTr("Menus, labels and buttons")

            SetChoice {
                key: "ui_font_family"
                defaultValue: "Inter"
                tone: page.tone
                segmentLimit: 0
                options: page.families
                emptyText: page.family
            }
        }

        SetRow {
            icon: "term"
            title: qsTr("Monospace")
            sub: qsTr("Terminals and code")

            SetChoice {
                key: "ui_font_mono"
                defaultValue: "JetBrainsMono Nerd Font"
                tone: page.tone
                segmentLimit: 0
                options: page.monoFamilies
                emptyText: page.mono
            }
        }
    }

    // ══ SIZE ═══════════════════════════════════════════════════════════
    // One row per value, its slider in the row (audit fonts H3: each value was a row with a
    // bar and a number AND a second free slider with the number again under it).
    SetCard {
        heading: qsTr("Size")
        tone: page.tone
        note: qsTr("Text size and scale do the same job from two directions: size is "
                   + "the basic point size, and scale enlarges text on the desktop and in apps. "
                   + "Change size first. Text size in Accessibility changes the same scale.")

        SetRow {
            icon: "type"
            title: qsTr("Text size")
            sub: qsTr("The basic size apps are asked to use")

            SetSlider {
                key: "ui_font_size"
                tone: page.tone
                from: 8; to: 20; snap: 1; defaultValue: 11
                suffix: " pt"
            }
        }

        SetRow {
            icon: "zoom"
            title: qsTr("Scale")
            sub: qsTr("Enlarges text and the space around it")

            SetSlider {
                // TRK-3463: `font_scale`, at the schema's own legal range —
                // 0.8–2.0 here used to save values the migration then clamped.
                key: "font_scale"
                tone: page.tone
                from: 0.85; to: 1.40; snap: 0.05; defaultValue: 1.0
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        // The sample is the row's own trailing item (audit fonts H4: it floated under the row),
        // drawn in the chosen family at the chosen size and scale.
        SetRow {
            icon: "eye"
            title: qsTr("Preview")
            sub: qsTr("%1 at %2 pt").arg(page.family).arg(page.size)

            Text {
                renderType: Theme.textCrisp
                width: Math.min(implicitWidth, 300)
                text: qsTr("The quick brown fox")
                color: Theme.swText
                elide: Text.ElideRight
                font.family: page.family
                font.pixelSize: Math.round(page.size * 1.333 * page.textScale)
            }
        }

        // "Apply" was a bare button under a "Re-apply" row (audit fonts H4); it is that row's control.
        SetRow {
            icon: "refresh"
            title: qsTr("Apply again")
            sub: page.applyNote !== "" ? page.applyNote : qsTr("Useful after installing a new font")

            SetButton {
                text: qsTr("Apply")
                tone: page.tone
                busy: applier.running
                onClicked: { fontList.running = true; page.apply(); }
            }
        }
    }

    // ══ RENDERING ══════════════════════════════════════════════════════
    // Two rows, one control each (audit fonts H5 / M: three half-width mini-rows side by side with
    // an ember stripe for the chosen one, and Hinting's state as plain "On" text).
    SetCard {
        heading: qsTr("Rendering")
        tone: page.tone
        note: qsTr("These settings apply to every app on this computer.")

        SetRow {
            icon: "grid"
            title: qsTr("Hinting")
            sub: qsTr("Snaps letters to the pixel grid · sharper on low-resolution screens")

            SetSwitch {
                key: "font_hinting"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "layers"
            title: qsTr("Subpixel order")
            sub: page.rgba === "bgr" ? qsTr("For screens with the colour stripes reversed")
                 : page.rgba === "none" ? qsTr("Off · no colour fringing")
                 : qsTr("Right for almost every screen")

            SetChoice {
                key: "font_rgba"
                defaultValue: "rgb"
                tone: page.tone
                options: [
                    { value: "rgb",  label: qsTr("RGB") },
                    { value: "bgr",  label: qsTr("BGR") },
                    { value: "none", label: qsTr("Off") }
                ]
            }
        }
    }

    // ══ TRK-4300 · INSTALL AND REMOVE FONTS ══════════════════════════════
    // "Install fonts" opens the shell's own file chooser (Files in pick mode,
    // the same `qs ipc call files pick` route nyxus-portal-filechooser uses),
    // copies the chosen .ttf/.otf/.ttc/.otc into ~/.local/share/fonts, runs
    // `fc-cache -f`, and then checks `fc-list` really lists each file before
    // saying so. Remove moves the file to the Trash with `gio trash` — never
    // rm — so a mistake is one Restore away. Only fonts in the user's own
    // font folders are listed; system fonts belong to their packages.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property var userFonts: []
    property bool userFontsRead: false
    property bool canTrash: true
    property bool canCache: true
    property string fontNote: ""
    property string trashing: ""
    property string applyNote: ""
    property bool userFontsFailed: false

    Process {
        id: userFontProc
        running: false
        command: ["python3", page.io, "fonts-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.userFontsRead = true;
                page.userFonts = v && v.fonts ? v.fonts : [];
                page.canTrash = !!(v && v.gio);
                page.canCache = !!(v && v.fcCache && v.fcScan);
            }
        }
        onExited: function (code) { page.userFontsFailed = code !== 0; }
    }

    Process {
        id: installProc
        running: false
        command: ["python3", page.io, "fonts-pick-install"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.fontNote = qsTr("The install gave no readable answer.");
                } else if (v.cancelled) {
                    page.fontNote = "";
                } else {
                    var ins = v.installed || [], sk = v.skipped || [];
                    var parts = [];
                    if (ins.length)
                        parts.push(qsTr("Installed %1").arg(ins.map(function (f) { return f.family; }).join(", ")));
                    if (sk.length)
                        parts.push(qsTr("skipped %1").arg(sk.map(function (f) { return f.file + " (" + f.why + ")"; }).join(", ")));
                    if (!ins.length && !sk.length && v.error)
                        parts.push(String(v.error));
                    else if (v.error)
                        parts.push(String(v.error));
                    page.fontNote = parts.join(" · ");
                }
            }
        }
        onRunningChanged: {
            if (!installProc.running) {
                userFontProc.running = true;
                fontList.running = true;
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.fontNote === "")
                page.fontNote = qsTr("Could not install that font");
        }
    }

    Process {
        id: trashProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.fontNote = v && v.ok ? qsTr("%1 moved to the Trash.").arg(String(v.file))
                              : qsTr("Not removed: %1").arg(v ? String(v.error || "") : "");
            }
        }
        onRunningChanged: {
            if (!trashProc.running) {
                page.trashing = "";
                userFontProc.running = true;
                fontList.running = true;
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.fontNote === "")
                page.fontNote = qsTr("Could not move that font to the Trash");
        }
    }

    SetCard {
        heading: qsTr("Your fonts")
        tone: page.tone
        note: qsTr("Fonts you add yourself are available to every app straight away. Fonts that came with the system are not listed here.")

        // the result of an install or a removal is this row's caption (it was a title-only notice
        // row of its own: audit P12)
        SetRow {
            icon: "dl"
            title: qsTr("Install fonts")
            sub: page.fontNote !== "" ? page.fontNote
                                      : qsTr("Pick .ttf or .otf files · the originals are left where they are")
            available: page.canCache
            unavailableReason: qsTr("Needs the fontconfig package to pick up new fonts, which is missing")

            SetButton {
                text: qsTr("Choose files…")
                primary: true
                tone: page.tone
                busy: installProc.running
                busyText: qsTr("Waiting for your choice…")
                enabled: !installProc.running
                onClicked: { page.fontNote = ""; installProc.running = true; }
            }
        }

        // The list could not be read: said here, in the list's own place (it was amber text above
        // the first section, and this section went on to say "You have not added any fonts yet",
        // which the page could not know).
        SetRow {
            visible: page.userFontsFailed
            icon: "warn"
            title: qsTr("Your fonts could not be listed")
            sub: qsTr("The font list helper did not answer")
        }

        SetRow {
            visible: page.userFontsRead && !page.userFontsFailed && page.userFonts.length === 0
            icon: "type"
            title: qsTr("No fonts added yet")
            sub: qsTr("Fonts you install appear here")
        }

        Repeater {
            model: page.userFonts
            delegate: SetRow {
                id: uf
                required property var modelData
                icon: "type"
                title: uf.modelData.family + (uf.modelData.style !== "" ? " " + uf.modelData.style : "")
                sub: uf.modelData.file
                available: page.canTrash
                unavailableReason: qsTr("Needs the gio tool to move fonts to the Trash, which is missing")

                SetButton {
                    text: qsTr("Remove")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Move to Trash")
                    busy: page.trashing === uf.modelData.path
                    enabled: !trashProc.running
                    onClicked: {
                        page.trashing = uf.modelData.path;
                        trashProc.command = ["python3", page.io, "fonts-trash", uf.modelData.path];
                        trashProc.running = true;
                    }
                }
            }
        }
    }

    // The families, size, scale and rendering also live in gsettings, qt6ct and fontconfig, so a reset writes those
    // files again from the defaults (onCommitted above does the same when the change is saved).
    SetResetRow {
        what: qsTr("Fonts")
        keys: ["ui_font_family", "ui_font_mono", "ui_font_size", "font_scale", "font_hinting", "font_rgba"]
        onCleared: page.apply()
    }
}
