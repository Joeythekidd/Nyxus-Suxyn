pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Keyboard.   MODULE 3.
//
// Backend: Hyprland `input:kb_*` and `input:repeat_*` through `HyprApply.qml`;
// the layout list comes from `localectl list-x11-keymap-layouts`, which is the
// xkeyboard-config database every Wayland compositor resolves names against.
//
// Ice stones, not layout/repeat/login spreadsheet rows. The layout menu stays
// a SetChoice — that list is hundreds long. Repeat sliders stay sliders, under
// stones that show the live numbers. The test field stays a field: repeat rate
// and delay mean nothing until you hold a key down.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Keyboard")
    blurb: qsTr("Layout, how keys repeat when held, and what the keyboard does at login.")

    property var layouts: []

    readonly property string layout: SettingsStore.stringValue("kb_layout", "us")
    readonly property string variant: SettingsStore.stringValue("kb_variant", "")
    readonly property int delayMs: Math.round(SettingsStore.numberValue("kb_repeat_delay", 600))
    readonly property int ratePs: Math.round(SettingsStore.numberValue("kb_repeat_rate", 25))
    readonly property bool numlock: SettingsStore.boolValue("kb_numlock", false)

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
                    out.push({ value: l, label: l });
                }
                // A machine without localectl still has to be able to state
                // its layout, so the current one is always in the list even if
                // the database could not be read — unless it is one of the
                // names that cannot compile, which must not be re-offered here
                // just because it is the value already stored.
                var cur = SettingsStore.stringValue("kb_layout", "us");
                if (!seen[cur] && page.uncompilableLayouts.indexOf(cur) === -1)
                    out.unshift({ value: cur, label: cur });
                page.layouts = out;
            }
        }
    }

    Component.onCompleted: layoutList.running = true

    // ══ LAYOUT ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Layout")
        tone: page.tone
        note: qsTr("Changing this takes effect immediately. If you pick a layout you ")
              + "cannot type on, the keys to get back here are still where they "
              + "were on your old layout."

        SetIceFace {
            kicker: qsTr("LAYOUT")
            reading: page.layout === "" ? "us" : page.layout
            caption: qsTr("The XKB layout Hyprland hands to every application")
        }

        SetChoice {
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "kb_layout"
            defaultValue: "us"
            tone: page.tone
            options: page.layouts
            segmentLimit: 0     // always a menu: this list is hundreds long
            emptyText: "us"
        }

        SetIceFace {
            compact: true
            kicker: qsTr("VARIANT")
            reading: page.variant === "" ? qsTr("STD") : page.variant.toUpperCase()
            caption: qsTr("Leave Standard unless you want Dvorak, Colemak, or International")
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                property string key: "kb_variant"; property string defaultValue: ""
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("STANDARD")
                caption: qsTr("The usual version of the layout above")
                selected: page.variant === ""
                interactive: true
                onActivated: SettingsStore.setValue("kb_variant", "")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: "INTL"
                caption: qsTr("International")
                selected: page.variant === "intl"
                interactive: true
                onActivated: SettingsStore.setValue("kb_variant", "intl")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: "DVORAK"
                selected: page.variant === "dvorak"
                interactive: true
                onActivated: SettingsStore.setValue("kb_variant", "dvorak")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: "COLEMAK"
                selected: page.variant === "colemak"
                interactive: true
                onActivated: SettingsStore.setValue("kb_variant", "colemak")
            }
        }
    }

    // ══ REPEAT ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Repeat")
        tone: page.tone

        SetIceFace {
            kicker: qsTr("WAIT")
            reading: page.delayMs + "ms"
            caption: qsTr("How long a key must be held before it starts repeating")
            fillPct: Math.min(100, (page.delayMs - 150) / (1200 - 150) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "kb_repeat_delay"
            tone: page.tone
            from: 150; to: 1200; snap: 25; defaultValue: 600
            suffix: " ms"
        }

        SetIceFace {
            kicker: qsTr("SPEED")
            reading: page.ratePs + "/s"
            caption: qsTr("Characters per second once it starts")
            fillPct: Math.min(100, (page.ratePs - 5) / (60 - 5) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "kb_repeat_rate"
            tone: page.tone
            from: 5; to: 60; snap: 1; defaultValue: 25
            suffix: "/s"
        }

        // The test field. A plain TextInput on the build's own glass — the
        // shell carries no QtQuick.Controls and one import of it here would
        // pull a second widget style into a build whose whole premise is one
        // material.
        SetIceFace {
            compact: true
            kicker: qsTr("TRY IT")
            caption: qsTr("Hold a key down here — the two settings above are already live")
        }

        Pane {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.preferredHeight: 28
            elevation: 1
            radius: Theme.r1
            fill: Theme.soften(Theme.void_, 0.50)
            focusLevel: tester.activeFocus ? 1.0 : 0.0

            Rectangle {
                anchors.fill: parent
                radius: Theme.r1
                color: "transparent"
                border.width: 1
                border.color: tester.activeFocus
                              ? Theme.paintLayers.glacier[0]
                              : Theme.soften(Theme.text, 0.14)
                Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
            }

            TextInput {
                id: tester
                anchors.fill: parent
                anchors.leftMargin: Theme.s4
                anchors.rightMargin: Theme.s4
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                selectByMouse: true
                clip: true

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: tester.text === "" && !tester.activeFocus
                    text: qsTr("Hold a key…")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }
            }
        }
    }

    // ══ AT LOGIN ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("At login")
        tone: page.tone
        note: qsTr("The login screen has its own numlock. This one is for the desktop after you are in — there is no Login screen page in glass Settings.")

        SetIceFace {
            property string key: "kb_numlock"; property bool defaultValue: false
            kicker: qsTr("NUMBER LOCK")
            reading: page.numlock ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Turns the numeric keypad on when the desktop starts")
            selected: page.numlock
            interactive: true
            onActivated: SettingsStore.setValue("kb_numlock", !page.numlock)
        }

        SetRow {
            title: qsTr("Keyboard shortcuts")
            sub: qsTr("Search Start, lock, screenshot, rooms")
            navigates: true
            onActivated: Bus.openSettings("shortcuts")
        }
    }
}
