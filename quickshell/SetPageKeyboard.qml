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
    // what is typed now, with the installer's keyboard as the default (HyprApply)
    readonly property string currentLayout: HyprApply.kbLayout
    // Of the variants this page offers, the ones this layout has. One the installer set up ("neo") is added, by the name
    // the database gives it, or nothing could show or remove it.
    function variantsHere(offered) {
        const now = HyprApply.kbVariant;
        const out = offered.filter(function (o) { return o.value === "" || HyprApply.variantFor(page.currentLayout, o.value) !== ""; });
        if (now !== "" && !out.some(function (o) { return o.value === now; })) {
            const it = HyprApply.kbVariants.find(function (e) { return e.variant === now && e.layout === page.currentLayout; });
            out.push({ value: now, label: it ? it.name : now });
        }
        return out;
    }
    // Another layout without the stored variant: the choice goes too, or it would be back with the old layout.
    Connections {
        target: HyprApply
        function onKbLayoutChanged() { Qt.callLater(page.dropVariant); }
    }
    function dropVariant() {
        const v = SettingsStore.stringValue("kb_variant", "");
        if (v !== "" && HyprApply.kbVariant !== v)
            SettingsStore.setValue("kb_variant", HyprApply.kbVariant);
    }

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
                var cur = page.currentLayout;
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

    Component.onCompleted: { layoutNamesProc.running = true; boardsProc.running = true; }

    ownStage: true

    // ══ THE HELD KEY (T-0146): what the page opens on ════════════════════════════════════════════
    // Two seconds of one key held down, drawn to scale with the two sliders below: the press, the wait (Repeat delay),
    // then one stroke for every letter that follows (Repeat rate). Move a slider and the strokes move. It is a drawing
    // of the numbers the page holds; nothing is typed and nothing runs on a clock.
    // The keyboards are the ones the kernel lists (/proc/bus/input/devices: a thing with keys and lock lights), read
    // when the page opens and when it is shown again.
    readonly property var codes: page.currentLayout.split(",").map(function (c) { return c.trim(); }).filter(function (c) { return c !== ""; })
    readonly property int delayMs: Math.round(SettingsStore.numberValue("kb_repeat_delay", 600))
    readonly property int ratePerS: Math.round(SettingsStore.numberValue("kb_repeat_rate", 25))
    readonly property int spanMs: 2000
    readonly property int lettersInSpan: 1 + Math.max(0, Math.floor((page.spanMs - page.delayMs) * page.ratePerS / 1000))
    readonly property bool badLayout: page.codes.some(function (c) { return page.uncompilableLayouts.indexOf(c) !== -1; })
    property var boards: []            // [{ name, bus: "built" | "usb" | "bt" | "" }]
    property bool boardsRead: false
    Process {
        id: boardsProc
        running: false
        command: ["sh", "-c", 'f=/proc/bus/input/devices; [ -r "$f" ] || exit 0; '
          + 'awk \'BEGIN { RS = ""; FS = "\\n" } /Handlers=[^\\n]*kbd/ && /Handlers=[^\\n]*leds/ { n = ""; b = ""; '
          + 'for (i = 1; i <= NF; i++) { if ($i ~ /^N: Name=/) { n = $i; sub(/^N: Name="/, "", n); sub(/"$/, "", n) } if ($i ~ /^I: Bus=/) b = substr($i, 8, 4) } '
          + 'if (n != "" && !(n in seen)) { seen[n] = 1; print b "\\t" n } }\' "$f"']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], L = String(this.text).split("\n");
                for (let i = 0; i < L.length && out.length < 6; i++) {
                    const t = L[i].indexOf("\t");
                    if (t < 0) continue;
                    const b = L[i].slice(0, t);
                    out.push({ name: L[i].slice(t + 1), bus: b === "0011" ? "built" : b === "0003" ? "usb" : b === "0005" ? "bt" : "" });
                }
                page.boards = out;
                page.boardsRead = true;
            }
        }
    }
    function busWord(b) { return b === "built" ? qsTr("Built in") : b === "usb" ? "USB" : b === "bt" ? "Bluetooth" : qsTr("Keyboard"); }
    onReshown: boardsProc.running = true
    // a name somebody else wrote, cut to what a pill can hold (the page's own rows show it whole)
    function brief(s) { s = String(s || ""); return s.length > 34 ? s.slice(0, 33) + "\u2026" : s; }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Keyboard")
            tone: page.badLayout ? "bad" : page.boardsRead && page.boards.length === 0 ? "warn" : "ok"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    // what is wrong comes first: a layout nothing can type on, then a computer with no keyboard
                    kicker: page.badLayout || (page.boardsRead && page.boards.length === 0) ? "" : page.codes.length > 1 ? qsTr("Layouts") : qsTr("Layout")
                    title: page.badLayout ? qsTr("This layout cannot be typed on")
                         : page.boardsRead && page.boards.length === 0 ? qsTr("No keyboard found")
                         : page.codes.length > 0 ? page.layoutName(page.codes[0]) : qsTr("Keyboard")
                    sub: page.badLayout ? qsTr("No key map exists for “custom”. Pick another layout below.")
                       : page.boardsRead && page.boards.length === 0 ? qsTr("Plug one in, or pair one on Bluetooth")
                       : page.codes.length > 1 ? qsTr("And %1 · switch on Language & region").arg(page.codes.slice(1).map(function (c) { return page.layoutName(c); }).join(", "))
                       : qsTr("The one layout you type with")
                }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: String(page.delayMs); unit: "ms"; caption: qsTr("Repeat after") }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: String(page.ratePerS); unit: qsTr("a second"); caption: qsTr("Then") }
            }
            // the two seconds
            Item {
                id: held
                Layout.fillWidth: true
                implicitHeight: 84
                readonly property real run: Math.max(0, held.width - keycap.width - Theme.s6)
                readonly property real x0: keycap.width + Theme.s6
                function xAt(ms) { return Math.round(held.x0 + held.run * ms / page.spanMs); }
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("A key held for two seconds types %1 letters").arg(page.lettersInSpan)
                SetHero.Plate {
                    id: keycap
                    width: 52; height: 52
                    y: 4
                    lift: 2
                    lit: stage.lit
                    radius: Theme.r2
                    Text {
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        text: "A"
                        color: Theme.swText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.Light
                    }
                }
                // the time line, the wait drawn as a quiet bed and the strokes as light
                Rectangle { x: held.x0; y: 55; width: held.run; height: 1; color: Theme.soften(Theme.swaPlumLit, 0.30) }
                Rectangle {
                    x: held.xAt(0) + 3; y: 12
                    width: Math.max(0, held.xAt(page.delayMs) - held.xAt(0) - 6); height: 43
                    color: Theme.mbA(0.035)
                }
                Rectangle { x: held.xAt(0); y: 8; width: 2; height: 47; color: Theme.swaW }
                Repeater {
                    model: page.lettersInSpan - 1
                    Rectangle {
                        required property int index
                        x: held.xAt(page.delayMs + index * 1000 / page.ratePerS)
                        y: 24
                        width: page.ratePerS > 40 ? 1 : 2
                        height: 31
                        color: Theme.soften(Theme.swaOkMi, 0.9)
                    }
                }
                SetHero.Tag { x: held.xAt(0) + Theme.s3; y: 14; text: qsTr("Wait"); visible: held.xAt(page.delayMs) - held.xAt(0) > implicitWidth + Theme.s5 }
                SetHero.Tag { x: held.xAt(0); y: 62; text: qsTr("Press") }
                SetHero.Tag { x: Math.min(held.xAt(page.delayMs), held.width - implicitWidth - Theme.s9); y: 62; text: qsTr("Repeats"); ink: Theme.swaOkMi; visible: held.xAt(page.delayMs) - held.xAt(0) > Theme.s10 }
                SetHero.Tag { anchors.right: parent.right; y: 62; text: "2 s" }
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Held two seconds"); value: qsTr("%1 letters").arg(page.lettersInSpan); go: function () { page.reveal(repeatCard); } }
                    SetHero.Pill { label: qsTr("Layouts"); value: page.codes.length + " \u00b7 " + qsTr("up to four"); go: function () { page.reveal(layoutCard); } }
                    SetHero.Pill { label: qsTr("Number Lock"); value: SettingsStore.boolValue("kb_numlock", false) ? qsTr("On") : qsTr("Off"); go: function () { page.reveal(loginCard); } }
                    Repeater {
                        model: page.boards
                        SetHero.Pill { required property var modelData; label: page.busWord(modelData.bus); value: page.brief(modelData.name); tone: "ok" }
                    }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the keyboard itself, in its own colour
                    SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "input-keyboard"; name: qsTr("Keyboard"); visible: stage.wide }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Shortcuts"); icon: "kb"; onClicked: Bus.openSettings("shortcuts") }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Language & region"); icon: "globe"; onClicked: Bus.openSettings("language") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Layout")
        icon: "kb"
        status: qsTr("Active")
        // the layout by name ("English (US)"); several layouts are named one after the other
        live: page.currentLayout.split(",").map(function (c) { return page.layoutName(c.trim()); }).join(" · ")
        readouts: [
            { label: qsTr("Delay"), value: String(SettingsStore.numberValue("kb_repeat_delay", 600)), unit: "ms" },
            { label: qsTr("Rate"), value: String(SettingsStore.numberValue("kb_repeat_rate", 25)), unit: "/s" },
            { label: qsTr("Layouts"), value: String(page.currentLayout.split(",").length) }
        ]
    }

    // ══ LAYOUT ═════════════════════════════════════════════════════════
    SetCard {
        id: layoutCard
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
            available: page.currentLayout.indexOf(",") === -1
            unavailableReason: qsTr("Several layouts are set · change them in Language & region")

            SetChoice {
                key: "kb_layout"
                defaultValue: HyprApply.kbDefaultLayout
                tone: page.tone
                options: page.layouts
                segmentLimit: 0     // always a menu: this list is hundreds long
                emptyText: page.layoutName(page.currentLayout)
            }
        }

        SetRow {
            icon: "kb"
            title: qsTr("Variant")
            sub: qsTr("Leave on Standard unless you want Dvorak, Colemak or International")

            SetChoice {
                key: "kb_variant"
                defaultValue: HyprApply.kbDefaultVariant
                tone: page.tone
                segmentLimit: 0
                options: page.variantsHere([
                    { value: "",        label: qsTr("Standard") },
                    { value: "intl",    label: qsTr("International") },
                    { value: "dvorak",  label: qsTr("Dvorak") },
                    { value: "colemak", label: qsTr("Colemak") }
                ])
            }
        }
    }

    // ══ REPEAT ═════════════════════════════════════════════════════════
    SetCard {
        id: repeatCard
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
        id: loginCard
        heading: qsTr("At login")
        tone: page.tone
        note: qsTr("The sign-in screen has its own number lock. This one is for the desktop after you are in.")

        SetRow {
            icon: "kb"       // the number pad (it wore the padlock, from "Lock")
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
