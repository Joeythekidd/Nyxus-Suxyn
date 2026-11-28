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
// Ice stones, not typeface/size/rendering spreadsheet rows. Family menus stay
// SetChoice — fc-list is long, and offering icon fonts as an interface face
// gives you a window of boxes. Size stays sliders under stones.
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
        onExited: function (code) { page.track(code, qsTr("Could not apply the font change.")); }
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

    SetInstGeneric {
        label: qsTr("Type")
        status: page.family
        live: page.mono
        readouts: [
            { label: qsTr("UI"), value: page.family, unit: String(page.size) },
            { label: qsTr("Scale"), value: String(Math.round(page.textScale * 100)), unit: "%" },
            { label: qsTr("Hinting"), value: page.hinting ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Subpixel"), value: page.rgba.toUpperCase() }
        ]
    }

    // ══ TYPEFACE ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Typeface")
        tone: page.tone
        note: page.probed && page.families.length === 0
              ? "fontconfig returned no families. That normally means fc-list is "
                + "missing, not that the machine has no fonts."
              : "Applies to applications immediately. Qt applications pick it up "
                + "the next time they start."

        SetIceFace {
            kicker: qsTr("INTERFACE")
            caption: page.family
            detail: qsTr("Menus, labels and buttons across the desktop")
        }

        SetChoice {
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "ui_font_family"
            defaultValue: "Inter"
            tone: page.tone
            segmentLimit: 0
            options: page.families
            emptyText: "Inter"
        }

        SetIceFace {
            kicker: qsTr("MONOSPACE")
            caption: page.mono
            detail: qsTr("Terminals, code, and anything that lines up in columns")
        }

        SetChoice {
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "ui_font_mono"
            defaultValue: "JetBrainsMono Nerd Font"
            tone: page.tone
            segmentLimit: 0
            options: page.monoFamilies
            emptyText: "JetBrainsMono Nerd Font"
        }
    }

    // ══ SIZE ═══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Size")
        tone: page.tone
        note: qsTr("Text size and scale do the same job from two directions: size is ")
              + "the base point size, scale multiplies the shell type ramp and "
              + "the app text-scaling-factor. Move size first; Accessibility ▸ "
              + "Text size moves the same font_scale key."

        SetIceFace {
            kicker: qsTr("TEXT SIZE")
            reading: page.size + "pt"
            caption: qsTr("The base point size applications are asked to use")
            fillPct: Math.min(100, (page.size - 8) / (20 - 8) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "ui_font_size"
            tone: page.tone
            from: 8; to: 20; snap: 1; defaultValue: 11
            suffix: " pt"
        }

        SetIceFace {
            kicker: qsTr("SCALE")
            reading: Math.round(page.textScale * 100) + "%"
            caption: qsTr("Scales text and the space around it together, for readability rather than for taste")
            fillPct: Math.min(100, (page.textScale - 0.85) / (1.40 - 0.85) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            // TRK-3463: `font_scale`, at the schema's own legal range —
            // 0.8–2.0 here used to save values the migration then clamped.
            key: "font_scale"
            tone: page.tone
            from: 0.85; to: 1.40; snap: 0.05; defaultValue: 1.0
            format: function (v) { return Math.round(v * 100) + "%"; }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("PREVIEW")
            caption: qsTr("The quick brown fox jumps")
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s5
            Layout.rightMargin: Theme.s5
            text: qsTr("The quick brown fox jumps")
            color: Theme.text
            elide: Text.ElideRight
            font.family: page.family
            font.pixelSize: Math.round(page.size * 1.333 * page.textScale)
        }

        SetIceFace {
            compact: true
            kicker: qsTr("RE-APPLY")
            caption: qsTr("Writes the settings out again — useful after installing a new font")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Apply")
                glyph: ""
                tone: page.tone
                busy: applier.running
                onClicked: { fontList.running = true; page.apply(); }
            }
        }
    }

    // ══ RENDERING ══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Rendering")
        tone: page.tone
        note: qsTr("Written to ~/.config/fontconfig/fonts.conf, which applies to every ")
              + "application on the machine."

        SetIceFace {
            property string key: "font_hinting"; property bool defaultValue: true
            compact: true
            kicker: qsTr("HINTING")
            reading: page.hinting ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Snaps letter shapes to the pixel grid. Sharper on low-resolution screens, slightly less faithful to the typeface.")
            selected: page.hinting
            interactive: true
            onActivated: SettingsStore.setValue("font_hinting", !page.hinting)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                property string key: "font_rgba"; property string defaultValue: "rgb"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: "RGB"
                caption: qsTr("Almost always right")
                selected: page.rgba === "rgb"
                interactive: true
                onActivated: SettingsStore.setValue("font_rgba", "rgb")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: "BGR"
                selected: page.rgba === "bgr"
                interactive: true
                onActivated: SettingsStore.setValue("font_rgba", "bgr")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("OFF")
                caption: qsTr("No subpixel")
                selected: page.rgba === "none"
                interactive: true
                onActivated: SettingsStore.setValue("font_rgba", "none")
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
        onExited: function (code) { page.track(code, qsTr("Could not list your installed fonts.")); }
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
                    page.fontNote = qsTr("The install produced no readable answer.");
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
        onExited: function (code) { page.track(code, qsTr("Could not install that font.")); }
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
        onExited: function (code) { page.track(code, qsTr("Could not move that font to the Trash.")); }
    }

    SetCard {
        heading: qsTr("Your fonts")
        tone: page.tone
        note: qsTr("Fonts you add yourself go in ~/.local/share/fonts and are available to every app straight away. Fonts that came with the system are not listed here.")

        SetRow {
            glyph: "\uf031"
            title: qsTr("Install fonts")
            sub: qsTr("Pick .ttf or .otf files — they are copied in, the original stays where it is")
            available: page.canCache
            unavailableReason: qsTr("fontconfig (fc-cache) is not installed, so new fonts would not be picked up.")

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

        SetRow {
            visible: page.fontNote !== ""
            glyph: "\uf05a"
            title: page.fontNote
        }

        SetRow {
            visible: page.userFontsRead && page.userFonts.length === 0
            title: qsTr("You have not added any fonts yet")
        }

        Repeater {
            model: page.userFonts
            delegate: SetRow {
                id: uf
                required property var modelData
                title: uf.modelData.family + (uf.modelData.style !== "" ? " " + uf.modelData.style : "")
                sub: uf.modelData.file
                available: page.canTrash
                unavailableReason: qsTr("gio is not installed, so fonts cannot be moved to the Trash from here.")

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
}
