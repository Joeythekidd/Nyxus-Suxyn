// Nyxus Suxyn — SetRow: THE ONE repeating pattern of Settings (redesign build phase, 2026-11-28).
//
// Ported from the approved preview's StRow (.preview-home/shell/StRow.qml; renders
// StSettingsHome / StSettingsDisplay / StSettingsNetwork). A row is its OWN card:
//
//     [ disc ]  Title                                   [ value ] [ chip ] [ control ] [ › ]
//               one caption line (or more, when it has more to say)
//               ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬  (an optional hairline meter)
//
// 44 high with a title only, 56 with a caption, taller only when the caption wraps or the control
// needs it. Status, quick actions, rooms, controls, networks: all this, and nothing else is a card.
//
// WHAT CHANGED from the row this replaces: it used to be a strip inside a shared card, divided
// from its neighbours by hairlines, with a ring-less 20 px glyph, a Font Awesome character on an
// etched plate, or (452 rows of 598) no icon at all. The page files did not change to get here:
// `glyph`, `icon`, `title`, `sub`, `valueText`, `navigates`, `available`, `unavailableReason`,
// the default control slot and `activated()` all mean what they meant. What a row shows for an
// icon is decided in SetIcons.js.
//
// NEW, all optional:
//   disc       a drawn disc by name, when the house glyph is not the right picture
//   chip / chipTone   a status pill on the right ("On", "Connected", "12")
//   meter      0..1 draws a hairline meter under the text (Storage)
//   lead       a custom leading item instead of the disc (the account picture)
//   chevron    false hides the arrow on a row that still navigates
//
// NO DISABLED ROWS (grammar 9c, owner ruling 2026-11-28: "hide actions that aren't available"):
// a row that is not available is not shown. Warmth and When appear when Night light is turned on;
// the manual-proxy fields when the proxy is set to manual. `unavailableReason` is kept as a
// property because the pages set it, but nothing is drawn greyed with a reason any more.
import QtQuick
import QtQuick.Layouts
import Quickshell
import "SetIcons.js" as SetIcons
import "LayoutAudit.js" as LayoutAudit

Item {
    id: row

    readonly property bool isSetRow: true      // SetCard: this child draws its own card

    property string glyph: ""                  // legacy: a Font Awesome character (mapped, never drawn)
    property string icon: ""                   // a house glyph name (NyxIcons)
    property string disc: ""                   // a drawn disc name (st-icons / NYXUS-Dark)
    property string title: ""
    property string sub: ""
    property bool navigates: false
    property bool available: true
    property string unavailableReason: ""
    property string valueText: ""
    // A row whose value arrives later (Storage while "Checking…") keeps the value slot as wide as
    // `valueReserve` (the widest value it will show, in the value's own type), with the value set to
    // the right of it, so the caption, meter and chip beside it do not move when the value lands.
    // "" (every other row) leaves the slot exactly as wide as its value, as before.
    property string valueReserve: ""
    property string chip: ""
    property string chipTone: "dim"
    property real meter: -1
    // a fullness meter (a disk): past 60 % the fill warms to copper from the 60 % mark on
    property bool meterWarm: false
    property bool usage: false                   // T-0185: the meter says how much is used (a drive, memory): the system's one meter fill
    readonly property bool meterFull: row.meterWarm && row.meter > (row.usage ? 0.9 : 0.6)     // a usage meter is only "full" when it is really wrong
    property bool chevron: navigates          // the arrow on the right; a row can navigate without one
    property alias lead: leadSlot.data
    signal activated()
    default property alias control: controlSlot.data

    // RIGHT-CLICK (INTERACTION_GAPS §15, "right-click anywhere in pages"). Every row answers it:
    // Open (when the row goes somewhere), whatever the page adds for this row (`menuRows`, e.g.
    // Forget on a saved network), and Copy, which puts the row's words on the clipboard. Only rows
    // that can act are listed, so nothing in the menu is ever greyed out. A right-click on the
    // row's own control (a text field has its own Cut / Copy / Paste menu) is left to the control.
    property var menuRows: []
    readonly property string copyText: {
        var v = row.valueText !== "" ? row.valueText : (row.chip !== "" ? row.chip : row.fullCaption);
        return v !== "" ? row.title + ": " + v : row.title;
    }
    function contextRows() {
        var rows = [];
        if (row.navigates && row.available)
            rows.push({ label: qsTr("Open"), action: function () { row.activated(); } });
        var extra = row.menuRows || [];
        for (var i = 0; i < extra.length; i++) rows.push(extra[i]);
        if (row.copyText !== "") {
            if (rows.length > 0) rows.push({ separator: true });
            var t = row.copyText;
            rows.push({ label: qsTr("Copy"), action: function () { Quickshell.execDetached(["wl-copy", "--", t]); } });
        }
        return rows;
    }

    // The page this row sits on lends its glyph to a row that has none of its own.
    property string pageGlyph: ""
    Component.onCompleted: {
        var p = row.parent;
        while (p) {
            if (p.setPageGlyph !== undefined) { row.pageGlyph = p.setPageGlyph; break; }
            p = p.parent;
        }
    }
    // what the icon is chosen from, when the row gives no icon: its title, or `_about` if a
    // component built on this row knows better (SetIceFace: the kicker and the caption)
    readonly property string houseGlyph: SetIcons.pick(row.icon, row.glyph,
                                                       row._about !== undefined && row._about !== "" ? row._about : row.title,
                                                       row.pageGlyph)

    visible: row.available

    // HOVER AND PRESS are the one shared treatment (polish 2026-11-28): HoverWash, a soft wash and a 1 px
    // sheen over Theme.durHover, a slight dim under a press. Every row you can act on gets it: a row that
    // goes somewhere, and a row carrying a control. A row that only shows something (a status line) does
    // not. Hover used to lift the card's rim, tint it and light the chevron; that is now keyboard focus
    // alone, so a hovered row has exactly one treatment.
    readonly property bool hot: row.navigates && row.available && row.activeFocus
    readonly property bool rowHover: row.interactive && hov.hovered      // ROSE: hovering the row wakes its switch
    readonly property bool interactive: row.available && (row.navigates || controlSlot.visibleChildren.length > 0)
    // The approved captions are one plain line with no closing full stop. A caption that is a
    // single sentence drops its own; one that is several sentences keeps its punctuation.
    // " — " inside a title or caption is written with the approved separator (the em dash also
    // drew as two strokes in this face at this size).
    function _sep(t) { return String(t).replace(/\s+[—–]\s+/g, " · "); }
    // A caption written as several sentences shows its FIRST one on the row (the rest is in the
    // hover text and in Copy): one caption line means one thought, not a paragraph cut off mid-word.
    readonly property string fullCaption: row._sep(row.sub)
    readonly property string caption: {
        var s = row._sep(row.sub);
        var cut = s.search(/[.!?]\s+\S/);
        if (cut > 12) s = s.substring(0, cut);
        if (s.length > 1 && s.charAt(s.length - 1) === "." && s.charAt(s.length - 2) !== "."
                && s.slice(0, -1).indexOf(". ") < 0)
            return s.slice(0, -1);
        return s;
    }
    // 44 with a title only, 56 with a caption, 64 when a meter rides under it (the approved Storage row)
    // ... and 56 too when a neighbour in the same section has a caption (SetCard.anyCaption), so a
    // section is one even stack
    readonly property var section: row.parent                   // in a SetCard its column, which answers `anyCaption` and `framed`
    readonly property bool roomyGroup: row.section !== null && row.section.anyCaption === true
    // a page's first, summary row stands taller, as the approved first rows do (the account row and
    // the display row are 70 px)
    property int minH: 0
    readonly property int baseH: row.meter >= 0 ? 64 : ((row.caption !== "" || row.roomyGroup) ? Theme.gramRowRoomy : Theme.gramRowBase)

    implicitWidth: 480
    implicitHeight: Theme.up4(Math.max(row.baseH, row.minH,
                                       txt.implicitHeight + 2 * Theme.s4,
                                       controlSlot.implicitHeight + 2 * Theme.s4))
    // a row is laid out by a ColumnLayout (SetCard) on most pages and by a plain Column on a few
    Layout.fillWidth: true
    width: parent ? parent.width : implicitWidth
    height: implicitHeight

    // Midnight Ink: a row is no longer its own card. Inside a SetCard the SECTION is one matte well and rows are
    // separated by hairlines; a row used on its own (outside a SetCard) gets a well of its own.
    readonly property bool inCard: row.section !== null && row.section.anyCaption !== undefined
    // T-0218: in a section that wears the Board's frame (SetCard.framed) the light under the pointer and the keyboard's
    // ring stand this far inside the row. As wide as the row they covered the frame's line on both sides (and the line
    // under the last row) and spilled past it.
    readonly property int inFrame: row.inCard && row.section.framed === true ? Theme.s3 : 0
    readonly property bool lastInGroup: {
        var k = row.parent ? row.parent.children : [], seen = false;
        for (var i = k.length - 1; i >= 0; i--) {
            if (k[i] === row) return !seen;
            if (k[i] && k[i].visible && k[i].height > 0) seen = true;
        }
        return true;
    }
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a lone row is a tile pool; rows in a section are told apart by a
    // faint white fade (no hard hairline); the row under the pointer is a deep pool that spreads; chevron/caption/value
    // are plum-white tones, never grey; the meter is a white-fading bar (MbBar); focus = a 1.5 px white ring.
    readonly property bool bleed: Theme.mxBleed
    // settings-freeze-1212 (the owner 12-12, "instant"): a row builds only what it draws. Every row of every page built both looks,
    // the meter, the reserved value slot and its tooltip's glass, and hid them: 450 objects a row, 36,000 on the Network page,
    // made in one go while the whole shell stood still. Each of those parts is a Loader now, built when it is first shown.
    Loader { active: row.bleed && !row.inCard; visible: active; anchors.fill: parent
        sourceComponent: MbPool { kind: "tile"; radius: Theme.r2; feather: Theme.mbRow; wear: false } }
    MbPool { visible: row.bleed; anchors.fill: parent; anchors.margins: row.inFrame; kind: "none"; radius: Theme.r2; feather: Theme.mbRow; wear: false
        hover: row.interactive && (hov.hovered || (row.navigates && row.available && tap.pressed)); z: 0 }
    Loader { active: !row.bleed && !row.inCard; visible: active; anchors.fill: parent
        sourceComponent: MatteWell { mx: Theme.mx; radius: Theme.r2; role: "body" } }
    Rectangle {
        visible: row.bleed && row.inCard && !row.lastInGroup
        x: Theme.s6; y: row.height - 1; width: row.width - 2 * Theme.s6; height: 1
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.mbA(0) } GradientStop { position: 0.2; color: Theme.mbA(0.05) }
            GradientStop { position: 0.8; color: Theme.mbA(0.05) } GradientStop { position: 1; color: Theme.mbA(0) } }
    }
    Rectangle {
        visible: !row.bleed && row.inCard && !row.lastInGroup
        x: Theme.s6; y: row.height - 1; width: row.width - 2 * Theme.s6; height: 1
        color: Theme.matteHairline
    }
    Loader {
        active: row.hot && !row.bleed; visible: active
        anchors.fill: parent
        sourceComponent: Rectangle {
            radius: Theme.r2; antialiasing: true
            color: Theme.threeBlacks ? Theme.tbRaisedTop : Theme.soften(Theme.accFill, 0.12)
            // 12-11 three blacks: the row under the pointer = Raised. The kit: its edge is LIT (hover = the rim answers,
            // one step under ON - the cream ON rim is kept for things that are chosen)
            border.width: Theme.threeBlacks ? 1 : 0; border.color: Theme.litRims ? Theme.tbEdgeRaised : Theme.tbOnRim
            LitRim { mx: Theme.mx; visible: Theme.threeBlacks && Theme.litRims; anchors.fill: parent; radius: Theme.r2; hot: true }
        }
    }
    Loader {
        active: !row.bleed; visible: active
        anchors.fill: parent
        sourceComponent: HoverWash {
            radius: Theme.r2; rose: Theme.rose
            hovered: row.interactive && hov.hovered
            pressed: row.navigates && row.available && tap.pressed
        }
    }

    Item {
        id: ico
        x: Theme.s6; anchors.verticalCenter: parent.verticalCenter
        width: 32; height: 32
        Loader { active: leadSlot.children.length === 0; visible: active; anchors.fill: parent
            sourceComponent: SetDisc { disc: row.disc; glyph: row.houseGlyph; size: 32 }
            onLoaded: (item as SetDisc).want = Qt.binding(function() { return row.icon; }) }      // T-0166: the row's own name for its thing, asked first (a Binding here would be one more object per row)
        Item { id: leadSlot; anchors.fill: parent }
    }
    Column {
        id: txt
        x: ico.x + ico.width + Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - tail.width - Theme.s6 - Theme.s4
        spacing: Theme.s2
        Text { width: parent.width; textFormat: Text.PlainText; text: row._sep(row.title); elide: Text.ElideRight; color: row.bleed ? Theme.mbT1 : Theme.textValue
            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium; font.features: row.bleed ? ({ "tnum": 1 }) : ({})
            renderType: Theme.textCrisp }
        // ONE caption line, as approved: every row with a caption is the same height. A caption
        // too long for the line is cut with an ellipsis and shown in full when the pointer rests
        // on the row (and it is what Copy takes).
        Text { id: capText; visible: row.caption !== ""; width: parent.width; textFormat: Text.PlainText; text: row.caption
            color: row.bleed ? Theme.mbT3 : Theme.textSoft
            elide: Text.ElideRight; maximumLineCount: 1
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
        Loader { active: row.bleed && row.meter >= 0; visible: active; width: parent.width
            sourceComponent: MbBar { value: Math.max(0, Math.min(1, row.meter)); meter: row.usage; full: row.meterFull } }
        Loader { active: !row.bleed && row.meter >= 0; visible: active; width: parent.width; height: 4
            sourceComponent: Rectangle { radius: 2
            color: Theme.rose ? "transparent" : Theme.soften(Theme.swLabel, Theme.aRim)
            RoseGroove { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; fillW: Math.round(width * Math.max(0, Math.min(1, row.meter))) }
            Loader { active: !Theme.rose; visible: active; width: parent.width * Math.max(0, Math.min(1, row.meter)); height: 4
                sourceComponent: Rectangle { id: rowMeterFill;
                    radius: 2
                    readonly property bool hot: row.meterWarm && row.meter > 0.6
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.soften(Theme.accFill, 0.95) }
                        GradientStop { position: rowMeterFill.hot ? 0.6 / Math.max(0.6, row.meter) : 1; color: Theme.soften(Theme.accFill, 0.95) }
                        GradientStop { position: 1; color: rowMeterFill.hot ? Theme.weaveGlow : Theme.soften(Theme.accFill, 0.95) } } } } } }
    }
    Row {
        id: tail
        spacing: Theme.s4
        anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }
        // the value of a row that reserves no slot: exactly the element it was before valueReserve
        Text { visible: row.valueText !== "" && row.valueReserve === ""; anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: row.valueText; color: row.bleed ? Theme.mbT2 : Theme.textSoft
            width: Math.min(implicitWidth, 260); elide: Text.ElideRight
            font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        // the reserved slot (valueReserve set): a whole number of pixels wide, its value set to the right
        // of it and snapped to a whole device pixel of the row (no right-alignment inside a fractional
        // width, which is what moved the glyphs by a sub-pixel amount)
        Loader {
          id: valueSlot
          active: row.valueReserve !== ""; visible: active
          anchors.verticalCenter: parent.verticalCenter
          sourceComponent: Item {
            implicitWidth: Math.ceil(Math.min(Math.max(valueRoom.advanceWidth, reservedValue.implicitWidth), 260))
            implicitHeight: reservedValue.implicitHeight
            TextMetrics { id: valueRoom; text: row.valueReserve; font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tLabel }
            Text {
                id: reservedValue
                readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                readonly property real origin: tail.x + valueSlot.x
                x: Math.round((reservedValue.origin + valueSlot.width - reservedValue.width) * reservedValue.dpr) / reservedValue.dpr
                   - reservedValue.origin
                textFormat: Text.PlainText
                text: row.valueText; color: row.bleed ? Theme.mbT2 : Theme.textSoft
                width: Math.min(implicitWidth, valueSlot.width); elide: Text.ElideRight
                font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
            }
          }
        }
        Loader { anchors.verticalCenter: parent.verticalCenter; active: row.chip !== ""; visible: active      // off: give its room back (an emptied Loader keeps its last size)
            sourceComponent: SetChip { text: row.chip; tone: row.chipTone } }
        Item { id: controlSlot; anchors.verticalCenter: parent.verticalCenter
            width: childrenRect.width; height: childrenRect.height
            implicitWidth: childrenRect.width; implicitHeight: childrenRect.height
            enabled: row.available }
        Text { renderType: Theme.textCrisp; visible: row.navigates && row.chevron; anchors.verticalCenter: parent.verticalCenter
            text: "›"; color: row.bleed ? (row.hot ? Theme.mbW : Theme.mbT2) : row.hot ? Theme.textValue : Theme.textLabel
            font.family: Theme.fUi; font.pixelSize: Theme.tTitle }
    }

    // ALIGNMENT AND OVERFLOW, MEASURED ON WHAT IS DRAWN (owner 2026-11-28: the gate must check
    // "alignment, overflow and theme colors"; rewritten the same day because the first version was true
    // by construction: it tested this file's own anchoring formulas, so it passed all 54 pages while the
    // owner's photo showed trailing items a row low and a caption over its card). LayoutAudit.js maps
    // every visible drawn leaf of the page (painted text extents, pictures, slabs, controls) and says
    // what is wrong with THIS row RIGHT NOW, or "" when nothing is:
    //   (a) a leaf of this row drawn outside its own card; (b) a leaf of this row over another row's
    //   card (the hover tip included); (c) a trailing item (value, chip, control, chevron) not centred
    //   on this row, by what it draws; (d) something that is no row's (a heading, a summary chip, a
    //   card drawn behind a non-row child, an instrument face, a popup) over this row's card.
    // Same name and return shape as before, so Settings' `audit` door keeps working. An audit taken
    // while layoutPending() is not "" has not seen the real row (a probe still says "Checking…"):
    // take it again once it is.
    readonly property Item layoutTail: tail
    function layoutFaults() { return LayoutAudit.rowFaults(row, tail, null); }
    function layoutPending() { return LayoutAudit.pending(LayoutAudit.pageRoot(row), row).join("; "); }

    // THE CUT CAPTION, IN FULL: a tooltip, as a desktop shows one (lane 1, rounds 2 and 3).
    // - It never showed (round 1): the Timer set `shown` and onRunningChanged cleared it at once. `shown` is now
    //   cleared when the pointer leaves the row, on a press (any button), on a key the row gets, and when the
    //   row moves under the pointer (a scroll).
    // - It sits CLEAR of the row it describes (round 3, verifier F5.4: it covered its own caption): just below
    //   the row's bottom edge, or just above its top edge near the window's foot, never over the row itself.
    //   It is a popup on the window's content layer, above the rows, like a desktop tooltip; while it is open
    //   it lies over the row below (or above), and the layout check reports that as it reports any popup over
    //   a row (it has no way to be skipped); LayoutAudit.pending() says a tooltip is open, so an audit is taken
    //   with the pointer away.
    //   It opens when the pointer RESTS on the row for 650 ms (the timer restarts on every move), so after a
    //   click has closed it, it comes back only once the pointer has moved and rested again, as a desktop
    //   tooltip does (round 3: it never came back while the pointer stayed on the row).
    //   Only a MOVE counts: a press or release reports the pointer too, at the same place, and must not bring the
    //   tip back under a pointer that has not moved.
    readonly property bool _tipWanted: capText.truncated || row.fullCaption.length > row.caption.length + 1
    property point _tipAt: Qt.point(-1, -1)
    Timer { id: tipTimer; interval: 650
        onTriggered: if (hov.hovered && row._tipWanted && !tip.shown) tip.open() }
    Connections { target: hov
        function onHoveredChanged() {
            if (!hov.hovered) { tip.shown = false; tipTimer.stop(); return; }
            row._tipAt = hov.point.position;
            if (row._tipWanted) tipTimer.restart();
        }
        function onPointChanged() {
            var p = hov.point.position;
            if (Math.abs(p.x - row._tipAt.x) < 0.5 && Math.abs(p.y - row._tipAt.y) < 0.5) return;
            row._tipAt = p;
            if (hov.hovered && row._tipWanted && !tip.shown) tipTimer.restart();
        } }
    PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) { tip.shown = false; tipTimer.stop(); } }
    Timer { interval: 100; repeat: true; running: tip.shown
        onTriggered: { var p = row.mapToItem(null, 0, 0); if (Math.abs(p.x - tip.atX) > 0.5 || Math.abs(p.y - tip.atY) > 0.5) tip.shown = false; } }
    // the open tooltip: built when it opens (a pane of glass per row that nobody had asked for yet stood here)
    QtObject {
        id: tip
        property bool shown: false
        property real atX: 0
        property real atY: 0
        function open() {
            tipLoad.active = true;
            var t = tipLoad.item, host = t.parent, r = row.mapToItem(host, 0, 0);
            var px = row.mapToItem(host, hov.point.position.x, 0).x;
            t.x = Math.max(Theme.s2, Math.min(px - Theme.s6, host.width - t.width - Theme.s2));
            var below = r.y + row.height + Theme.s2;
            t.y = (below + t.height <= host.height - Theme.s2) ? below : Math.max(Theme.s2, r.y - t.height - Theme.s2);
            var s = row.mapToItem(null, 0, 0); tip.atX = s.x; tip.atY = s.y;
            tip.shown = true;
        }
    }
    Loader {
        id: tipLoad
        active: false
        sourceComponent: Item {
            readonly property bool shown: tip.shown
            readonly property Item ownerRow: row
            // a NAME only, so a test finds the tip among the window's children (the verifiers' scenes look for it);
            // LayoutAudit no longer reads it: nothing is skipped by it (round 3)
            readonly property bool auditTransient: true
            parent: row.Window.window ? row.Window.window.contentItem : row
            z: 9000
            visible: tip.shown && hov.hovered
            width: Math.min(460, Math.max(160, tipText.implicitWidth + 2 * Theme.s4))
            height: tipText.implicitHeight + 2 * Theme.s4
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; floorOn: true }
            Text { id: tipText; x: Theme.s4; y: Theme.s4; width: Math.min(implicitWidth, 460 - 2 * Theme.s4)
                textFormat: Text.PlainText
                text: row.fullCaption; wrapMode: Text.WordWrap; color: Theme.swText
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
        }
    }

    HoverHandler {
        id: hov
        enabled: row.available
        cursorShape: row.navigates ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    TapHandler {
        id: tap
        enabled: row.navigates && row.available
        // a tap on the row's own trailing control (a button, a switch) belongs to that control
        onTapped: function (point) {
            var p = controlSlot.mapFromItem(row, point.position.x, point.position.y);
            if (controlSlot.width > 0 && p.x >= 0 && p.x <= controlSlot.width && p.y >= 0 && p.y <= controlSlot.height)
                return;
            row.activated();
        }
    }
    // A right-click on a control that has its own menu (a text field: Cut / Copy / Paste) is left to
    // it; on any other control (a switch, a button, a slider, a choice) the ROW's menu opens, so the
    // right button is never a dead end on a Settings row (it was: the row stepped aside for every control).
    function _ownsMenuAt(x, y) {
        var it = row.childAt(x, y), px = x, py = y, owner = row;
        while (it) {
            if (it.ownsContextMenu === true && it.visible) return true;
            var q = owner.mapToItem(it, px, py);
            owner = it; px = q.x; py = q.y;
            it = it.childAt(px, py);
        }
        return false;
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: row.available
        onTapped: function (point) {
            if (row._ownsMenuAt(point.position.x, point.position.y))
                return;
            var rows = row.contextRows();
            if (rows.length > 0)
                Menu.openAtPointer(rows, null, "", 0, 0);
        }
    }
    // the menu key / Shift+F10 open the same menu from the keyboard (Shift+F10 was claimed here and not wired)
    function _keyMenu() { var r = row.contextRows(); if (r.length > 0) Menu.openAtPointer(r, null, "", 0, 0); }
    Keys.onMenuPressed: row._keyMenu()
    Keys.onPressed: function (e) {
        tip.shown = false; tipTimer.stop();    // a key closes the tooltip
        if (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier)) { row._keyMenu(); e.accepted = true; }
    }
    activeFocusOnTab: row.navigates && row.available
    // B7: "<title>, <caption>, <value>" for a reader; a row that only carries a control is a list item, and the
    // control inside it (switch, slider, choice) says its own state under this title
    Accessible.role: row.navigates ? Accessible.Button : Accessible.ListItem
    Accessible.name: row.sub.length > 0 ? row.title + ", " + row.sub : row.title
    Accessible.description: row.valueText.length > 0 ? row.valueText : row.chip
    Accessible.focusable: row.navigates && row.available
    Accessible.onPressAction: if (row.navigates && row.available) row.activated()
    Keys.onReturnPressed: if (row.navigates && row.available) row.activated()
    Keys.onEnterPressed:  if (row.navigates && row.available) row.activated()
    Keys.onSpacePressed:  if (row.navigates && row.available) row.activated()
    Loader {
        active: row.navigates && row.available && row.activeFocus; visible: active
        anchors.fill: parent; anchors.margins: row.inFrame
        sourceComponent: FocusRing { active: true; radius: Theme.r2 }      // T-0187: the one outline
    }
}
