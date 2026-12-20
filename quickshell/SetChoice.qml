pragma ComponentBehavior: Bound
// Nyxus Suxyn — a settings CHOICE. One value out of a known set.
//
// Two renderings of the same control, chosen by how many options there are,
// because the right shape for three is not the right shape for thirty:
//
//   SEGMENTED   up to `segmentLimit` options, all visible at once. Every
//               choice is on screen and one click away, and you can see what
//               the alternatives ARE without opening anything. This is right
//               for "Flat / Adaptive", "Fill / Fit / Stretch", "12 / 24 hour".
//
//   MENU        more than that, or long labels. A button showing the current
//               value, which opens a list. Right for cursor themes, printers,
//               time zones — sets that are long, or that the system discovers
//               at runtime and we cannot lay out in advance.
//
// The menu is parented to the WINDOW's content item, not to the row. A popup
// that is a child of a row inside a `Flickable` is clipped by the Flickable
// and scrolls away underneath the thing that opened it. `Window.window` is how
// a QML item reaches its own window without anyone passing it down.
//
// `options` is a list of `{ value, label }` — and optionally `sub` for a
// second line, which is what makes a printer list ("HP LaserJet · Ready ·
// USB") readable. Plain strings are accepted too and become their own labels.
import QtQuick
import QtQuick.Layouts

Item {
    id: choice

    property string key: ""
    property var defaultValue: ""

    property var options: []
    property int segmentLimit: 4

    property var value: choice.key !== ""
                        ? SettingsStore.value(choice.key, choice.defaultValue)
                        : choice.defaultValue

    readonly property color iceHairline: Theme.seamInk
    // Typed wrappers — paintLayers rungs are hex strings; Theme.soften
    // reads .r/.g/.b. Passing a string is the PQ 08-21 NaN-black cut.
    readonly property color markWash: Theme.litLook[3]
    // TRK-3060 — 5 px sheen only: glacier peak toward swirl teal glow.
    // Mix at the call site. Both args are already `property color`.
    readonly property color swirlPeak: Theme.mix(Theme.icePeak, Theme.tealInk, 0.30)

    property real tone: 0.35
    readonly property color markFocus: Theme.litState[0]
    // Kept so SetPage* callers (`tone: page.tone`) do not break. Paint is
    // StateEdge — never sweepAt(tone).

    // Shown in the button when the set is empty — a discovered set (printers,
    // Bluetooth devices, cursor themes) legitimately has nothing in it, and
    // "None found" is information where an empty box is a defect report.
    property string emptyText: qsTr("None found")

    signal chosen(var value)

    readonly property var _opts: {
        var out = [];
        for (var i = 0; i < choice.options.length; ++i) {
            var o = choice.options[i];
            if (typeof o === "string")
                out.push({ value: o, label: o, sub: "" });
            else
                out.push({ value: o.value, label: o.label === undefined ? String(o.value) : o.label,
                           sub: o.sub === undefined ? "" : o.sub });
        }
        return out;
    }

    // ... and only when the labels are short enough to sit side by side in a row: a zone list
    // like "docker · docker0 | libvirt · virbr-detonate … | public · default · wlan0" ran out of
    // the left side of its card. Long sets become the value pill.
    // A set of options written all in capitals ("ICE / MAGMA", "SOFT / SHIPPED / BOLD") is shown in
    // normal case, as the approved pills are ("60 Hz", "100%"). A set of short initialisms stays.
    readonly property bool _shouts: {
        var o = choice._opts, long_ = false;
        if (o.length === 0) return false;
        for (var i = 0; i < o.length; i++) {
            var l = String(o[i].label === undefined ? o[i].value : o[i].label);
            if (l !== l.toUpperCase() || !/[A-Z]/.test(l)) return false;
            if (l.replace(/[^A-Z]/g, "").length > 3) long_ = true;
        }
        return long_;
    }
    function shown(l) {
        var t = String(l);
        return choice._shouts ? t.charAt(0) + t.substring(1).toLowerCase() : t;
    }
    readonly property int _labelChars: {
        var n = 0, o = choice._opts;
        for (var i = 0; i < o.length; i++) n += String(o[i].label === undefined ? o[i].value : o[i].label).length;
        return n;
    }
    readonly property bool segmented: choice._opts.length > 0
                                      && choice._opts.length <= choice.segmentLimit
                                      && choice._labelChars <= 44

    readonly property string currentLabel: {
        for (var i = 0; i < choice._opts.length; ++i)
            if (choice._opts[i].value === choice.value)
                return choice._opts[i].label;
        // nothing chosen yet: say so, instead of a pill holding only its chevron
        if (choice._opts.length > 0 && String(choice.value) === "") return qsTr("Choose…");
        return choice._opts.length === 0 ? choice.emptyText : String(choice.value);
    }

    implicitWidth: segmented ? segRow.implicitWidth : btn.implicitWidth
    implicitHeight: Theme.instBtnH
    // an empty value pill is not a control: no Tab stop, nothing to open (verifier round 2, F5.2); it is
    // drawn as the plain text of `emptyText` (below), not as a greyed pill
    activeFocusOnTab: choice._opts.length > 0
    // B7: "<row title>, <current choice>"; the open list is a menu, each option a menu item
    Accessible.role: choice.segmented ? Accessible.RadioButton : Accessible.ComboBox
    Accessible.name: Theme.a11yLabel(choice)
    Accessible.description: choice.currentLabel
    Accessible.focusable: choice._opts.length > 0
    Accessible.checkable: choice.segmented
    Accessible.checked: choice.segmented
    opacity: choice.enabled ? 1.0 : 0.4
    // THE OPEN LIST IS OPERATED FROM THE KEYBOARD (lane 1, 2026-11-28, "no dead ends"): Space / Enter
    // opened the list, and then no key could move in it, pick from it or close it; only the pointer
    // could. Now: Up / Down move the highlight (it starts on the current value), Enter / Space pick
    // the highlighted option, Esc closes without choosing. With the list closed, Up / Down step the
    // value as a native drop-down does.
    function _activate() {
        if (choice.segmented || choice._opts.length === 0) return;
        if (menu.open && menu.hi >= 0 && menu.hi < choice._opts.length) choice.select(choice._opts[menu.hi].value);
        else menu.open ? menu.close() : menu.show();
    }
    Keys.onSpacePressed: choice._activate()
    Keys.onReturnPressed: choice._activate()
    Keys.onEnterPressed: choice._activate()
    Keys.onUpPressed: function (e) {
        if (choice.segmented) { e.accepted = false; return; }
        if (menu.open) menu.hi = Math.max(0, menu.hi - 1); else choice._step(-1);
    }
    Keys.onDownPressed: function (e) {
        if (choice.segmented) { e.accepted = false; return; }
        if (menu.open) menu.hi = Math.min(choice._opts.length - 1, menu.hi + 1); else choice._step(1);
    }
    Keys.onEscapePressed: function (e) { if (menu.open) menu.close(); else e.accepted = false; }
    // Home / End and PageUp / PageDown in the open list (verifier round 2, F5.1: they did nothing). A page
    // is what the open list shows at once less one row (it holds at most 280 px of 30 px rows), as a
    // desktop list pages.
    Keys.onPressed: function (e) {
        if (choice.segmented || !menu.open) { e.accepted = false; return; }
        var last = choice._opts.length - 1;
        var page = Math.max(1, Math.floor(((menu.instance ? menu.instance.menuHeight : 280) - 8) / 30) - 1);
        if (e.key === Qt.Key_Home) menu.hi = 0;
        else if (e.key === Qt.Key_End) menu.hi = last;
        else if (e.key === Qt.Key_PageUp) menu.hi = Math.max(0, menu.hi - page);
        else if (e.key === Qt.Key_PageDown) menu.hi = Math.min(last, menu.hi + page);
        else { e.accepted = false; return; }
        e.accepted = true;
    }
    onActiveFocusChanged: if (!choice.activeFocus && menu.open && !menu.pointerInside) menu.close()
    // ── TRK-3730 · THE SEGMENTED FORM COULD BE FOCUSED BUT NOT OPERATED ──
    // `activeFocusOnTab` is true for BOTH renderings, but only the dropdown
    // answered the keyboard (Space/Return open the menu). A segmented choice
    // took the Tab stop, showed no focus ring, and did nothing to any key —
    // a control you can land on and not use, which is worse than one you
    // cannot reach. Arrows step through the options exactly as a native
    // segmented control does; the ring is on the selected chip below.
    Keys.onLeftPressed:  if (choice.segmented) choice._step(-1)
    Keys.onRightPressed: if (choice.segmented) choice._step(1)

    // Move the selection by `dir` among the options, clamped at the ends —
    // the same walk the arrow keys make on the menu form's list.
    function _step(dir) {
        if (choice._opts.length === 0)
            return;
        var cur = -1;
        for (var i = 0; i < choice._opts.length; ++i)
            if (choice._opts[i].value === choice.value) { cur = i; break; }
        var next = cur < 0 ? (dir > 0 ? 0 : choice._opts.length - 1)
                           : Math.max(0, Math.min(choice._opts.length - 1, cur + dir));
        choice.select(choice._opts[next].value);
    }

    function select(v) {
        if (choice.key !== "")
            SettingsStore.setValue(choice.key, v);
        else
            choice.value = v;
        choice.chosen(v);
        DiagnosticBus.logChoice(choice.key, v);
        menu.close();
    }

    // ── SEGMENTED ───────────────────────────────────────────────────────
    // ── TRK-3645 · THE OUTER FRAME IS GONE ──────────────────────────────
    // It used to draw a hairline at `Theme.r1` = 8, offset -3, wrapping
    // chips that draw their own hairline at `Theme.r1 - 2` = 6.
    //
    // Concentricity across a 3 px gap requires inner = outer - gap = 5. It
    // was 6. So the two contours disagreed by exactly 1 px all the way
    // round — small, constant, and unfixable by eye, which is precisely the
    // "nested bevel" that makes a control read as a 2010 toolbar.
    //
    // Re-deriving the inner radius would make them agree. DELETING the outer
    // one means they CANNOT disagree, and leaves no arithmetic to get wrong
    // the next time somebody changes `r1`. One contour cannot contradict
    // itself. Segments are separate slabs now, 4 px apart (see `spacing`),
    // and the selected one is named by a filled ground plus one bright edge
    // — the same two-states-two-treatments rule SetIceFace uses one level up.

    // ── THE DETENT (instrument family, 2026-11-25) ──────────────────────
    // Mono-caps options in one ruled strip; each option carries a small pip
    // rule under its label and the chosen one is a lit thumb with glow. The
    // old per-chip swirl/sheen skin is gone from this form; the menu form
    // below is untouched. Keyboard: arrows step (see _step above), the ring
    // is a 2 px bright edge on the strip.
    // v2: strip 32 tall (24 small), cut 8 TL/BR, dark well; options are
    // separated by 1-hair rules; the chosen thumb is INSET by a 2-hair dark
    // ring, with a 3-hair white top highlight. Pips: 3 squares of 2 device px.
    property bool small: false
    // ── few options: the segmented chips (approved StSegment) ───────────────
    // A row of small pills; the chosen one takes the accent. It replaces the etched,
    // chamfered detent strip with its glow stack and three-pip foot.
    // 12-11 CRYSTAL OVER (owner ref: the dark glass menu): the options sit in a recessed DEEP track, as AppSeg's do, so
    // the chosen crystal pill reads as raised out of it
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): the options sit in a soft black track pool; the chosen one is the deepest
    // pool (+ white text), hover deepens and spreads, focus = a 1.5 px white ring round the track. Value pill = a deep pool.
    readonly property bool bleed: Theme.mxBleed
    Loader { active: choice.bleed && choice.segmented; visible: active; anchors { fill: segRow; margins: -3 }
        sourceComponent: MbPool { kind: "tile"; plain: false; radius: Theme.r1 + 3; wear: false
            feather: Theme.mbRow; focused: choice.activeFocus } }
    Loader { active: !choice.bleed && Theme.rose && Theme.threeBlacks && Theme.crystalCover && Theme.crystalCoverSeg && choice.segmented; visible: active; anchors { fill: segRow; margins: -3 }
        sourceComponent: MatteWell { mx: Theme.mx;  radius: Theme.r1 + 3; grain: false } }
    Row {
        id: segRow
        visible: choice.segmented
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        height: choice.small ? Theme.instBtnHSm : Theme.instBtnH

        Repeater {
            model: choice.segmented ? choice._opts : []
            delegate: RoseFace {
                id: seg
                bare: choice.bleed
                asRow: Theme.rose; rowMarker: false; roseRadius: Theme.r1
                hot: seg.lit; pressed: segTap.pressed; small: true
                required property var modelData
                required property int index
                on: modelData.value === choice.value
                readonly property bool lit: segHov.hovered || segTap.pressed
                width: 2 * Math.ceil((segText.implicitWidth + (choice.small ? Theme.s5 : Theme.s6) * 2 - 4) / 2)
                height: segRow.height
                radius: Theme.r1
                // 12-11 THREE BLACKS: the chosen segment is the RAISED black with the cream rim; the rest sit clear on the
                // Deep track and take Raised under the pointer
                color: Theme.threeBlacks ? (seg.on || seg.lit ? Theme.tbRaisedTop : "transparent")
                     : seg.on ? Theme.soften(Theme.accFill, 0.30)
                              : Theme.soften(Theme.swLabel, seg.lit ? Theme.aRim : 0.08)
                border.width: 1
                border.color: Theme.threeBlacks ? (seg.on ? Theme.tbOnFlat : seg.lit ? Theme.tbEdgeRaised : "transparent") : seg.on ? Theme.soften(Theme.weave, 0.8)     // copper weave
                                     : Theme.soften(Theme.seamInk, seg.lit ? Theme.aFocus : 0.6)
                MbPool { visible: choice.bleed; anchors.fill: parent; kind: seg.on ? "deep" : "none"; radius: Theme.r1; wear: false
                    feather: seg.on ? Theme.mbRow : Theme.mbHover; hover: seg.lit && !seg.on; z: -1 }
                // chosen = the deepest pool AND the white point (settings-hub-1211), as in the menu below
                MbMark { visible: choice.bleed; on: seg.on; under: true; pointX: Math.max(3, Math.round(segText.x / 2) - 3) }
                Rectangle { visible: !choice.bleed && Theme.rose && seg.on && !Theme.threeBlacks; x: 8; y: parent.height - 4; width: parent.width - 16; height: 2; radius: 1; color: Theme.accentIceDim }
                Text {
                    renderType: Theme.textCrisp
                    id: segText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: choice.shown(seg.modelData.label)
                    // ROSE: the weight stays the same in every state, so nothing shifts when you pick
                    color: choice.bleed ? (seg.on || seg.lit ? Theme.mbW : Theme.mbT2) : !Theme.rose ? Theme.textValue : seg.on ? Theme.roseWhite : seg.lit ? Theme.textValue : Theme.textSoft
                    style: Theme.rose && seg.on ? Text.Raised : Text.Normal
                    styleColor: Theme.roseShadowInk
                    font.family: choice.bleed ? Theme.fUi : Theme.fNum
                    font.pixelSize: Theme.tLabel
                    font.weight: Theme.rose ? Font.Medium : seg.on ? Font.DemiBold : Font.Normal
                }
                // 12-11 CRYSTAL OVER (owner ref: the dark glass menu): the chosen segment is a crystal pill - the Raised
                // black under clear glass with the cream on-rim - in its Deep track
                Loader { active: !choice.bleed && Theme.threeBlacks && Theme.litRims && seg.on && !(Theme.rose && Theme.crystalCover && Theme.crystalCoverSeg); visible: active; anchors.fill: parent
                    sourceComponent: LitRim { mx: Theme.mx; radius: seg.radius; on: true } }
                Loader { active: !choice.bleed && Theme.rose && Theme.threeBlacks && Theme.crystalCover && Theme.crystalCoverSeg && seg.on; visible: active; anchors.fill: parent
                    sourceComponent: CrystalCover { mx: Theme.mx; radius: seg.radius; on: true; sweepDepth: 0.25; sweepX: 0.06 } }
                HoverHandler { id: segHov; enabled: choice.enabled; cursorShape: Qt.PointingHandCursor }
                Accessible.role: Accessible.RadioButton
                Accessible.name: seg.modelData.label
                Accessible.checkable: true
                Accessible.checked: seg.on
                Accessible.onPressAction: choice.select(seg.modelData.value)
                TapHandler { id: segTap; enabled: choice.enabled; onTapped: choice.select(seg.modelData.value) }
            }
        }
    }
    // keyboard focus on the segmented form
    RoseRing {
        shown: choice.activeFocus && choice.segmented && !choice.bleed
        anchors.fill: segRow
        gap: 3; ringRadius: Theme.r1 + 3
        today: Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave: keyboard ring
    }

    // ── MENU BUTTON ─────────────────────────────────────────────────────
    // TRK-3029 — closed chip was the same empty plate SetButton was:
    // void_@0.50, no seam, no thickness. Same cut-glass as TRK-3023:
    // 1 px glacier[4] hairline, 5 px peak sheen, 3 px glacier[0] lip,
    // hover glacier[3]@0.18. Height stays 26. Segmented SwirlChip /
    // StateEdge, popover crown (TRK-3012), delegates, createObject
    // are not this block.
    // ── many options: the value pill with a chevron (approved StChoice) ─────
    // It replaces the 26 px glass capsule with its living-paint chip, sheen and lip.
    RoseRing {
        shown: Theme.rose && choice.activeFocus && !choice.segmented && !choice.bleed     // off: the pill draws its own ring
        anchors.fill: btn
    }
    Loader { id: btn; active: !choice.segmented; visible: active; anchors { right: parent.right; verticalCenter: parent.verticalCenter } height: choice.small ? Theme.instBtnHSm : Theme.instBtnH
        sourceComponent: RoseFace {
            bare: choice.bleed
            inkBody: choice._opts.length > 0
            rimRest: choice._opts.length > 0 ? Theme.rimRest : 0
            hot: btnHov.hovered || menu.open; pressed: btnTap.pressed; small: true
            edgeInk: choice._opts.length === 0 ? "transparent" : choice.activeFocus ? Theme.ringInk : hot ? Theme.soften(Theme.weave, 0.5) : "transparent"; edgeInkW: choice.activeFocus ? Theme.focusW : 1
            // content-fit, as the approved pill is: the chevron follows the value (no fixed width)
            implicitWidth: 2 * Math.ceil((Math.min(btnText.implicitWidth, 260) + Theme.s6 * 2 + 12) / 2)
            radius: Theme.r1
            color: choice._opts.length === 0 ? "transparent"
                 : Theme.soften(Theme.swLabel, (btnHov.hovered || btnTap.pressed || menu.open) ? Theme.aRim : Theme.aWash)
            border.width: choice._opts.length === 0 ? 0 : (choice.activeFocus ? Theme.focusW : 1)
            border.color: choice.activeFocus ? Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave
                        : (btnHov.hovered || menu.open) ? Theme.soften(Theme.weave, 0.5)
                        : Theme.soften(Theme.seamInk, Theme.aStrong)

            MbPool { visible: choice.bleed && choice._opts.length > 0; anchors.fill: parent; z: -1; kind: "deep"; radius: 10; wear: false; feather: [10, 4, 1]
                hover: btnHov.hovered || menu.open || btnTap.pressed; focused: choice.activeFocus }
            // field-rest-edge-1212: a dropdown's value box shows its shape at rest, like a text field (white hairline; the focus ring is the pool's)
            FieldRim { visible: choice.bleed && choice._opts.length > 0 && !choice.activeFocus; radius: 10; hot: btnHov.hovered || menu.open }
            Text {
                renderType: Theme.textCrisp
                id: btnText
                anchors.left: parent.left
                anchors.leftMargin: Theme.s6
                anchors.right: chev.left
                anchors.rightMargin: Theme.s2
                anchors.verticalCenter: parent.verticalCenter
                text: choice.shown(choice.currentLabel)
                color: choice.bleed ? (choice._opts.length === 0 ? Theme.mbT3 : Theme.mbW) : choice._opts.length === 0 ? Theme.textSoft : Theme.textValue
                font.family: choice.bleed ? Theme.fUi : Theme.fNum
                font.pixelSize: Theme.tBody
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                id: chev
                anchors.right: parent.right
                anchors.rightMargin: Theme.s4 + 2
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -2
                text: "⌄"
                visible: choice._opts.length > 0          // nothing to open: no chevron that promises a list
                font.family: Theme.fUi
                font.pixelSize: Theme.tHead
                color: choice.bleed ? (btnHov.hovered || menu.open || choice.activeFocus ? Theme.mbW : Theme.mbT2) : btnHov.hovered || menu.open || choice.activeFocus ? Theme.textValue : Theme.textSoft
            }
            HoverHandler {
                id: btnHov
                enabled: choice.enabled && choice._opts.length > 0
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                id: btnTap
                enabled: choice.enabled && choice._opts.length > 0
                onTapped: menu.open ? menu.close() : menu.show()
            }
        } }

    // ── the menu ────────────────────────────────────────────────────────
    // Created into the window's content item on demand and destroyed on close,
    // so a settings window with forty choice controls in it is not carrying
    // forty hidden list views. `Component` + `createObject` rather than a
    // Loader, because the parent is decided at open time.
    QtObject {
        id: menu
        property bool open: false
        property var instance: null
        property int hi: -1                 // the keyboard highlight in the open list
        property bool pointerInside: false  // a click in the list must not close it through the focus change

        function show() {
            if (menu.instance)
                menu.close();
            var host = choice.Window.window ? choice.Window.window.contentItem : null;
            if (!host) {
                console.warn("SetChoice: no window to host the menu — "
                             + "the control is not in a window yet.");
                return;
            }
            var pt = choice.mapToItem(host, 0, choice.height + 4);
            // Flip upward when there is not room below. A menu that opens off
            // the bottom of the window is a menu you cannot use.
            // A row with a second line is 42 tall, not 34: counting every row as 34 cut the last option of a short
            // two-line list (printers, screens) in half and made a three-row menu scroll. One-line lists are as before.
            var rows = 0;
            for (var k = 0; k < choice._opts.length; k++) rows += choice._opts[k].sub === "" ? 34 : 42;
            var wanted = Math.min(280, rows + 8);
            var below = host.height - pt.y;
            var y = below < wanted ? Math.max(4, pt.y - choice.height - 8 - wanted) : pt.y;
            menu.instance = menuComponent.createObject(host, {
                "x": Math.max(4, Math.min(host.width - 240 - 4, pt.x - 240 + choice.width)),
                "y": y,
                "menuWidth": 240,
                "menuHeight": wanted
            });
            menu.hi = 0;
            for (var i = 0; i < choice._opts.length; ++i)
                if (choice._opts[i].value === choice.value) { menu.hi = i; break; }
            menu.open = true;
            choice.forceActiveFocus();
        }

        function close() {
            if (menu.instance) {
                menu.instance.destroy();
                menu.instance = null;
            }
            menu.open = false;
            menu.hi = -1;
            menu.pointerInside = false;
        }
    }

    // Closing when the control leaves the scene matters: a page swap while a
    // menu is open would otherwise leave an orphan list floating in the window
    // with nothing behind it.
    Component.onDestruction: menu.close()
    onVisibleChanged: if (!visible) menu.close()

    Component {
        id: menuComponent

        Item {
            id: pop
            property int menuWidth: 240
            property int menuHeight: 200
            width: menuWidth
            height: menuHeight
            z: 9000

            // The click-away catcher, sized to the whole window and BEHIND the
            // list. Without it the only way to dismiss is to pick something,
            // which is not a choice, it is a demand.
            Item {
                parent: pop.parent
                anchors.fill: parent
                z: pop.z - 1
                TapHandler { onTapped: menu.close() }
            }

            // the list's card: the canonical floating slab (it sits over the page)
            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2
                level: 1
                floorOn: true
                ground: Theme.elevated
            }

            ListView {
                id: choiceList
                ScrollRail { flick: choiceList }
                anchors.fill: parent
                anchors.margins: 4
                clip: true
                model: choice._opts
                boundsBehavior: Flickable.StopAtBounds
                currentIndex: menu.hi
                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                HoverHandler { onHoveredChanged: menu.pointerInside = hovered }
                delegate: Item {
                    id: opt
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    height: modelData.sub === "" ? 30 : 42
                    readonly property bool on: modelData.value === choice.value

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: Theme.r1 - 2
                        color: "transparent"

                        // ROSE: a quiet row (PORT.md 3.6); the chosen one is lit
                        // Midnight Ink: a tile row; hover brightens it, the chosen option is the tile with the ice marker
                        MbPool { visible: choice.bleed; anchors.fill: parent; kind: opt.on ? "deep" : "none"; radius: Theme.r1 - 2; wear: false
                            feather: Theme.mbRow; hover: (optHov.hovered || opt.index === menu.hi) && !opt.on }
                        MbMark { visible: choice.bleed; on: opt.on; pointX: parent.width - 14 }
                        Rectangle { visible: Theme.rose && !choice.bleed; anchors.fill: parent; radius: Theme.r1 - 2; antialiasing: true; color: Theme.matteControlHover
                            opacity: opt.on ? 1 : ((optHov.hovered || opt.index === menu.hi) ? 1 : 0)
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover } } }
                        Rectangle { visible: Theme.rose && opt.on && !choice.bleed; x: 0; y: 6; width: 2; height: parent.height - 12; radius: 1; color: Theme.threeBlacks ? Theme.tbOnMark : Theme.accentIceDim }
                        StateEdge {
                            visible: !Theme.rose && !choice.bleed
                            hovered: optHov.hovered || opt.index === menu.hi
                            focusRing: false
                            pressed: optTap.pressed
                            checked: opt.on
                            controlEnabled: true
                            radius: Theme.r1 - 2
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: 0

                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            textFormat: Text.PlainText
                            text: choice.shown(opt.modelData.label)
                            color: choice.bleed ? Theme.mbW : Theme.textValue
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            font.weight: opt.on ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: opt.modelData.sub !== ""
                            textFormat: Text.PlainText
                            text: opt.modelData.sub
                            color: choice.bleed ? Theme.mbT2 : Theme.rose && opt.on ? Theme.roseWhite : Theme.textLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight
                        }
                    }

                    HoverHandler { id: optHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: optTap; onTapped: choice.select(opt.modelData.value) }
                }
            }
        }
    }
}
