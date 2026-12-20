pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Keyboard.   MODULE 3.
//
// Backend: Hyprland `input:kb_*` and `input:repeat_*` through `HyprApply.qml`;
// the layout list comes from `localectl list-x11-keymap-layouts`, which is the
// xkeyboard-config database every Wayland compositor resolves names against.
//
// One row per setting. The layout and variant menus stay SetChoice (the
// layout list is hundreds long). Repeat rate and delay stay sliders. The
// test field stays a field: repeat rate and delay mean nothing until you
// hold a key down.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Keyboard")
    blurb: qsTr("Layout, how keys repeat when held, and what the keyboard does at sign-in.")

    property var layouts: []
    // xkb code -> its name in the xkeyboard-config database ("us" -> "English (US)"), read the same
    // way the Language & region page reads it, so both pages name a layout alike (this one showed
    // the raw code "us" where Language says "English (US)")
    property var layoutNames: ({})
    function layoutName(c) { var k = String(c || ""); return page.layoutNames[k] || k; }
    readonly property string currentLayout: SettingsStore.stringValue("kb_layout", "us")

    // Layout names that the xkeyboard-config DATABASE advertises but that no
    // XKB implementation can actually compile. `localectl
    // list-x11-keymap-layouts` reads /usr/share/X11/xkb/rules/base.lst, and
    // base.lst carries the line
    //     custom          A user-defined custom Layout
    // as a placeholder for people who hand-write their own symbols file.
    // xkeyboard-config ships NO /usr/share/X11/xkb/symbols/custom, so the
    // include never resolves:
    //     $ xkbcli compile-keymap --layout custom
    //     xkbcommon: ERROR: [XKB-661] Couldn't process include statement for 'custom'
    //     xkbcommon: ERROR: [XKB-822] Failed to compile keymap
    // (`--layout us` compiles fine, so this is the layout and not the tool.)
    //
    // That is the same failure the 2026-08-17 boot audit recorded from
    // systemd-localed — `Cannot compile XKB keymap … layout='custom'`, after
    // which localed leaves X11 Layout unset. This dropdown was handing the
    // user a guaranteed-broken choice, and picking a layout you cannot type on
    // is the one setting on this page you cannot undo with the keyboard.
    //
    // Filtered here rather than "fixed" by writing `us` somewhere: `custom` is
    // not this project's intent, it is an upstream placeholder leaking into a
    // user-facing list. Anyone genuinely authoring a custom symbols file is
    // editing XKB by hand and is not reaching for this menu.
    readonly property var uncompilableLayouts: ["custom"]

    Process {
        id: layoutList
        running: false
        command: ["sh", "-c",
            'if command -v localectl >/dev/null 2>&1; then '
          + 'localectl list-x11-keymap-layouts 2>/dev/null; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var seen = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i].trim();
                    if (l === "" || seen[l])
                        continue;
                    if (page.uncompilableLayouts.indexOf(l) !== -1)
                        continue;
                    seen[l] = true;
                    out.push({ value: l, label: page.layoutName(l) });
                }
                // A machine without localectl still has to be able to state
                // its layout, so the current one is always in the list even if
                // the database could not be read — unless it is one of the
                // names that cannot compile, which must not be re-offered here
                // just because it is the value already stored.
                var cur = SettingsStore.stringValue("kb_layout", "us");
                if (!seen[cur] && page.uncompilableLayouts.indexOf(cur) === -1)
                    out.unshift({ value: cur, label: page.layoutName(cur) });
                page.layouts = out;
            }
        }
    }

    // names first, then the list (the list's labels are the names)
    Process {
        id: layoutNamesProc
        running: false
        command: ["sh", "-c",
            'f=/usr/share/X11/xkb/rules/base.lst; [ -r "$f" ] || exit 0; '
          + 'awk \'/^! layout/{f=1;next} /^!/{f=0} f && NF>1 { c=$1; $1=""; sub(/^ +/,""); print c "\\t" $0 }\' "$f"']
        stdout: StdioCollector {
            onStreamFinished: {
                var names = {};
                var lines = String(this.text).split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const t = lines[i].indexOf("\t");
                    if (t > 0)
                        names[lines[i].slice(0, t)] = lines[i].slice(t + 1);
                }
                page.layoutNames = names;
            }
        }
        onExited: layoutList.running = true
    }

    Component.onCompleted: layoutNamesProc.running = true

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        readonly property var codes: page.currentLayout.split(",").map(function (c) { return c.trim(); }).filter(function (c) { return c !== ""; })
        heroTitle: codes.length > 0 ? page.layoutName(codes[0]) : qsTr("Keyboard")
        heroSub: codes.length > 1 ? qsTr("And %1 · switch with the language key").arg(codes.slice(1).map(function (c) { return page.layoutName(c); }).join(", ")) : qsTr("The one layout you type with")
        heroReads: [
            { label: qsTr("Repeat after"), value: String(SettingsStore.numberValue("kb_repeat_delay", 600)), unit: "ms", frac: Math.min(1, SettingsStore.numberValue("kb_repeat_delay", 600) / 1000), note: qsTr("holding a key down") },
            { label: qsTr("Then"), value: String(SettingsStore.numberValue("kb_repeat_rate", 25)), unit: qsTr("a second"), frac: Math.min(1, SettingsStore.numberValue("kb_repeat_rate", 25) / 60), note: qsTr("letters while held") },
            { label: qsTr("Layouts"), value: String(codes.length), pips: 4, pipsOn: Math.min(4, codes.length), note: qsTr("up to four") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Shortcuts"); icon: "kb"; onClicked: Bus.openSettings("shortcuts") }
            SetButton { text: qsTr("Language & region"); icon: "globe"; onClicked: Bus.openSettings("language") }
        } }
        label: qsTr("Layout")
        icon: "kb"
        status: qsTr("Active")
        // the layout by name ("English (US)"); several layouts are named one after the other
        live: page.currentLayout.split(",").map(function (c) { return page.layoutName(c.trim()); }).join(" · ")
        readouts: [
            { label: qsTr("Delay"), value: String(SettingsStore.numberValue("kb_repeat_delay", 600)), unit: "ms" },
            { label: qsTr("Rate"), value: String(SettingsStore.numberValue("kb_repeat_rate", 25)), unit: "/s" },
            { label: qsTr("Layouts"), value: String(SettingsStore.stringValue("kb_layout", "us").split(",").length) }
        ]
    }

    // ══ LAYOUT ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Layout")
        tone: page.tone
        note: qsTr("Changing this takes effect straight away. If you pick a layout you "
                   + "cannot type on, the keys to get back here are still where they "
                   + "were on your old layout.")

        SetRow {
            icon: "kb"
            title: qsTr("Layout")
            sub: qsTr("The layout every app uses")
            // TRK-4300: Language & region can hold several layouts in this
            // same key ("us,de"). A single-layout menu here would silently
            // replace that list with one entry, so it steps aside instead.
            available: SettingsStore.stringValue("kb_layout", "us").indexOf(",") === -1
            unavailableReason: qsTr("Several layouts are set · change them in Language & region")

            SetChoice {
                key: "kb_layout"
                defaultValue: "us"
                tone: page.tone
                options: page.layouts
                segmentLimit: 0     // always a menu: this list is hundreds long
                emptyText: page.layoutName("us")
            }
        }

        SetRow {
            icon: "kb"
            title: qsTr("Variant")
            sub: qsTr("Leave on Standard unless you want Dvorak, Colemak or International")

            SetChoice {
                key: "kb_variant"
                defaultValue: ""
                tone: page.tone
                segmentLimit: 0
                options: [
                    { value: "",        label: qsTr("Standard") },
                    { value: "intl",    label: qsTr("International") },
                    { value: "dvorak",  label: qsTr("Dvorak") },
                    { value: "colemak", label: qsTr("Colemak") }
                ]
            }
        }
    }

    // ══ REPEAT ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Repeat")
        tone: page.tone

        SetRow {
            icon: "clock"
            title: qsTr("Repeat delay")
            sub: qsTr("How long a key is held before it starts repeating")

            SetSlider {
                key: "kb_repeat_delay"
                tone: page.tone
                from: 150; to: 1200; snap: 25; defaultValue: 600
                suffix: " ms"
            }
        }

        SetRow {
            icon: "gauge"      // how fast (it wore the lightning bolt, from "rate")
            title: qsTr("Repeat rate")
            sub: qsTr("Characters per second once it starts")

            SetSlider {
                key: "kb_repeat_rate"
                tone: page.tone
                from: 5; to: 60; snap: 1; defaultValue: 25
                suffix: "/s"
            }
        }

        // The test field. A plain TextInput on the build's own glass — the
        // shell carries no QtQuick.Controls and one import of it here would
        // pull a second widget style into a build whose whole premise is one
        // material.
        SetRow {
            icon: "kb"         // typing (it took the Bluetooth glyph, the page's fallback)
            title: qsTr("Try it")
            sub: qsTr("Hold a key down to test the settings above")

            Loader { active: !Theme.mxBleed; visible: active
                sourceComponent: SeptPane {
                    implicitWidth: 200
                    implicitHeight: 28
                    elevation: 1
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, Theme.gDeep)
                    focusLevel: tester.activeFocus ? 1.0 : 0.0

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: Theme.mxBleed ? (tester.activeFocus ? 1.5 : 0) : Theme.hair
                        border.color: Theme.mxBleed ? Theme.mbW : tester.activeFocus
                                      ? (Theme.rose ? Theme.ringInk : Theme.litLook[0])
                                      : Theme.soften(Theme.washInk, Theme.gVeil)
                        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
                    }

                    // field-rest-ok: old-look else-branch only (visible: !Theme.mxBleed, hairline already drawn above); the live look shows the SetField below
                    TextInput {
                        renderType: Theme.textCrisp
                        id: tester
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s4
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        selectByMouse: true
                        clip: true

                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            visible: tester.text === "" && !tester.activeFocus
                            text: qsTr("Hold a key…")
                            color: Theme.swLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                        }
                    }
                } }
            Loader { active: Theme.mxBleed; visible: active; sourceComponent: SetField { implicitWidth: 200; placeholder: qsTr("Hold a key…") } }
        }
    }

    // ══ AT LOGIN ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("At login")
        tone: page.tone
        note: qsTr("The sign-in screen has its own number lock. This one is for the desktop after you are in.")

        SetRow {
            icon: "calc"       // the number pad (it wore the padlock, from "Lock")
            title: qsTr("Number Lock")
            sub: qsTr("Turns the numeric keypad on when the desktop starts")
            SetSwitch { key: "kb_numlock"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "type"
            title: qsTr("Insert emoji into the app")
            sub: qsTr("Super+. types it where you were. Off: it only copies")
            SetSwitch { key: "emoji_insert"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            title: qsTr("Keyboard shortcuts")
            sub: qsTr("Start, lock, screenshots and Rooms")
            navigates: true
            onActivated: Bus.openSettings("shortcuts")
        }
    }

    SetResetRow {
        what: qsTr("Keyboard")
        keys: ["kb_layout", "kb_variant", "kb_repeat_delay", "kb_repeat_rate", "kb_numlock", "emoji_insert"]
    }
}
