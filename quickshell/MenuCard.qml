pragma ComponentBehavior: Bound
// Nyxus Suxyn — MenuCard: ONE context-menu card (redesign build phase, 2026-11-28).
//
// Ported from the approved mockup `.preview-home/shell/FxMenuPanel.qml` (+ `FxRow { badge: false }`),
// spec render `shots/FxMenu-magma.png`, icon tier `shots/StMenuIcons.png` (LAYOUT_GRAMMAR 9d):
//   * one card, wMenu wide, on the canonical floating glass (StartSlab, r3, floor on);
//   * a header naming what was clicked: an optional 28 px app icon + the name in small caps,
//     then a hairline;
//   * rows gramRowCompact (36) high: a 16 px ring-less glyph, the label, and on the right a
//     chevron (submenu), a hint, or the row's second action (trail);
//   * one tint for the row under the pointer AND the keyboard's row (they are the same row:
//     hovering moves the keyboard there), r2, hairline border;
//   * hairline separators.
// GRAMMAR 9c: rows that cannot act are not shown, separators repaired (MenuModel.tidy).
//
// WHAT THIS FILE IS NOT: a window. ContextMenu.qml (the layer-shell PanelWindow) owns the
// surface, the pointer position, flip/clamp of the first card, dismissal, the keyboard focus
// and what a chosen entry DOES (`invoke`). This card only draws, tracks the current row and
// turns keys and clicks into three signals. That split is what lets the same file render in the
// sandboxed preview harness with a mock host.
//
// SUBMENUS (INTERACTION_GAPS 14): a row with `items` (or `submenu`) shows a chevron and opens a
// second MenuCard beside itself — after a short hover, on click, or on Right / Enter / Space.
// Left or Esc in the submenu closes it and gives the keyboard back to its row. The second card is
// this same file, created by URL in `subLayer` (the host's full-surface layer; see the note at the
// end of the file), so a third level works the same way. Its placement (beside the row, flipped
// to the left when there is no room, clamped top and bottom) is computed here from `hostX/hostY`
// (where this card sits in the host's coordinates) and `boundsW/boundsFloor`.
//
// KEYS (host calls handleKey from its Keys handler): Up/Down (wrap), Home/End, Enter/Return/Space
// (activate; on a submenu row: open it and enter it), Right (open + enter a submenu), Left (leave
// a submenu), Esc (leave a submenu; at the top level ask the host to close), Delete (the row's
// trail action), and type-to-find: letters move to the next row whose label starts with what
// was typed (a pause of findResetMs starts a new search).
//
// CONFIRM (popups-safety 2026-11-28): a row - or a row's trail - for which MenuModel.needsConfirm()
// is true arms on its first press ("Confirm: <label>") and acts on a second, SEPARATE press:
// MenuModel.confirmStep refuses a press inside the double-click interval, the host passes
// event.isAutoRepeat so a held key never confirms, 4 s or moving the selection disarms.
import QtQuick
import QtQuick.Effects
import Quickshell
import "MenuModel.js" as M
import "SetIcons.js" as SetIcons

Item {
    id: card

    // ── what to show ───────────────────────────────────────────────────────
    readonly property bool bleed: Theme.mxBleed   // 12-11 BLACK FROM THE GLASS (sw-shell-1211): rows are pools, white is the only light
    property var entries: []
    property string title: ""
    property string titleIcon: ""          // an app icon name (theme), shown 28 px beside the title
    property int level: 0                  // 0 = the menu, 1+ = a submenu

    // ── where it is (host coordinates), for placing submenus ─────────────
    property real hostX: 0
    property real hostY: 0
    property real boundsW: 1920
    property real boundsFloor: 1080        // lowest y a card may reach
    property real edgeGap: Theme.s2         // never closer than this to a screen edge
    property real maxHeight: 0             // 0 = as tall as the rows; else rows scroll

    // ── state ──────────────────────────────────────────────────────────────
    readonly property var rows: M.tidy(card.entries)
    property int currentIndex: -1
    property int subIndex: -1             // the row whose submenu is open
    property bool subFocus: false         // the keyboard is in the open submenu
    readonly property var sub: card._sub      // the open submenu card (a MenuCard) or null
    property string typed: ""

    // ── what it asks for ───────────────────────────────────────────────────
    signal picked(var entry)                // a row that acts was chosen (any level)
    signal trailPicked(var entry)           // a row's second action (the x) was chosen
    signal dismissRequested()               // Esc at the top level
    signal pointerEntered()                 // used by a parent card

    // ── geometry (all from the model, so the host can place the card before it lays out) ──
    readonly property int padE: Theme.s4                 // card inner padding (mockup x/y s4)
    // T-0218: under the black glass a menu is a closer list (the drawing the owner chose, 2026-12-24): the rows stand 32
    // high and nearly touch, the name of what was clicked stands in the Board's line, and so do the names of groups
    readonly property int gap: card.bleed ? Theme.s1 : Theme.s2          // between rows (grammar: list rows s2)
    readonly property int rowH: card.bleed ? Theme.s9 : Theme.gramRowCompact     // 36
    readonly property int headH: card.bleed ? Theme.gramRowCompact : Theme.gramRowBase       // 44, the header line
    function sepH(e) { return !card.bleed ? 1 : M.isGroup(e) ? Theme.s8 : Theme.s4 + 1; }
    readonly property int glyphPx: 16                    // grammar 9d small tier (<= 20: ring-less)
    readonly property int headIconPx: 28                 // UNTOKENED: the mockup's header app icon (FxMenuPanel)
    // UNTOKENED alphas, taken from the approved mockup so the port matches its render; LAYOUT_GRAMMAR
    // 6c has no rung for either (nearest: aWash .10 / aRim .22, and aRim .22 / aHover .35). Raised in
    // the report rather than silently rounded.
    readonly property real aRowTint: 0.16                // FxRow hover fill on Theme.accent
    readonly property real aMenuRule: 0.30               // FxMenuPanel separator on lookSeam
    // Behaviour timings (not visual tokens): hover-to-open delay and the type-to-find pause.
    readonly property int subDelay: Theme.durBase        // 260 ms
    readonly property int findResetMs: 900

    readonly property bool hasHead: card.title.length > 0
    readonly property int headBlock: !card.hasHead ? 0 : card.headH + card.gap + (card.bleed ? 0 : 1 + card.gap)      // the line is in the name's own row
    readonly property int rowsH: {
        let h = 0;
        const r = card.rows;
        for (let i = 0; i < r.length; i++)
            h += (M.isSep(r[i]) ? card.sepH(r[i]) : card.rowH) + (i > 0 ? card.gap : 0);
        return h;
    }
    readonly property int fullHeight: 2 * card.padE + card.headBlock + card.rowsH
    // A leading glyph column exists when any row has a glyph or a tick, so labels line up.
    readonly property bool hasLead: {
        const r = card.rows;
        for (let i = 0; i < r.length; i++)
            if (!M.isSep(r[i]) && ((r[i].icon && String(r[i].icon).length > 0) || r[i].check !== undefined))
                return true;
        return false;
    }

    width: Theme.wMenu
    implicitHeight: card.maxHeight > 0 ? Math.min(card.fullHeight, card.maxHeight) : card.fullHeight
    height: implicitHeight

    // ── the house glyphs, small tier ─────────────────────────────────────
    // The ring-less drawings approved in the menu icon study (StMenuIcons, "NEW") exist as files
    // st-icons/<name>-sm.svg; every other name is a NyxIcon glyph (NyxIcons.js, 88 glyphs).
    readonly property var drawnSmall: ["accessibility", "airplane-mode", "applications-all", "computer-laptop",
        "dialog-password-symbolic", "document-open-symbolic", "document-open-with-symbolic", "edit-paste-symbolic",
        "folder-documents-symbolic", "folder-download-symbolic", "folder-pictures-symbolic", "folder-projects-symbolic",
        "go-home", "list-add-symbolic", "network-vpn", "network-wired-disconnected", "network-wireless-encrypted",
        "network-wireless", "nyxus-netusage", "preferences-system-bluetooth", "system-file-manager-symbolic",
        "system-lock-screen", "user-desktop-symbolic", "user-home-symbolic", "utilities-terminal-symbolic",
        "view-pin-symbolic", "view-refresh", "weather-clear-night"]

    // ── API the host calls ─────────────────────────────────────────────────
    function reset() {
        card.closeSubmenu();
        card.currentIndex = -1;
        card.typed = "";
        findT.stop();
        hoverT.stop();
        fl.contentY = 0;
    }
    function selectable(i) {
        return i >= 0 && i < card.rows.length && !M.isSep(card.rows[i]);
    }
    function move(dir) {
        const n = card.rows.length;
        if (n === 0)
            return;
        let i = card.currentIndex;
        if (i < 0)
            i = dir > 0 ? -1 : n;
        for (let k = 0; k < n; k++) {
            i = ((i + dir) % n + n) % n;
            if (card.selectable(i)) {
                card.setCurrent(i);
                return;
            }
        }
    }
    function jump(dir) {
        const n = card.rows.length;
        let i = dir > 0 ? 0 : n - 1;
        while (i >= 0 && i < n) {
            if (card.selectable(i)) {
                card.setCurrent(i);
                return;
            }
            i += dir;
        }
    }
    function setCurrent(i) {
        card.currentIndex = i;
        card.ensureVisible(i);
    }
    // Activate a row: a submenu row opens (and the keyboard goes in when `byKey`); any other row
    // is picked. One path for pointer and keyboard.
    function activateRow(i, byKey) {
        if (!card.selectable(i))
            return;
        const e = card.rows[i];
        card.currentIndex = i;
        if (M.hasKids(e)) {
            card.openSubmenu(i, byKey);
            return;
        }
        // a row that destroys asks first: the first press arms it, a second, SEPARATE press acts
        // (MenuModel.confirmStep: one double-click or a burst never acts)
        if (M.needsConfirm(e) && !card.confirmPress(i, false))
            return;
        card.disarm();
        card.picked(e);
    }
    // ── the armed row (popups-safety): which row waits for its second press, and since when ──
    property int armedIndex: -1
    property bool armedTrail: false          // the row's second action (the x) is what is armed
    property real armedAt: 0                 // time of the last press on the armed row (ms)
    onCurrentIndexChanged: if (card.armedIndex !== card.currentIndex) card.disarm()
    Timer { id: armT; interval: M.confirmMs(); onTriggered: card.disarm() }
    // T-0218: how much of that wait is left, for the line under the armed row (it stands whole under Reduce motion)
    property real armLeft: 1
    NumberAnimation { id: armRun; target: card; property: "armLeft"; from: 1; to: 0; duration: M.confirmMs() }
    function disarm() {
        armT.stop();
        armRun.stop();
        card.armLeft = 1;
        card.armedIndex = -1;
        card.armedTrail = false;
        card.armedAt = 0;
    }
    function armedKey() {
        return card.armedIndex < 0 ? "" : (card.armedTrail ? "t" : "r") + card.armedIndex;
    }
    // One press on row i (or its trail) that needs confirming. True = act now; false = it is armed
    // (first press) or the press came too soon after the previous one (refused, still armed).
    function confirmPress(i, trail) {
        const r = M.confirmStep(card.armedKey(), card.armedAt, (trail ? "t" : "r") + i, Date.now(), M.dblMs(Qt.styleHints));
        if (r.verdict === "act") {
            card.disarm();
            return true;
        }
        card.armedIndex = i;
        card.armedTrail = !!trail;
        card.armedAt = r.at;
        armT.restart();
        if (card.bleed && !Theme.stillMotion)
            armRun.restart();
        return false;
    }
    function activateCurrent() { card.activateRow(card.currentIndex, true); }
    function openSubmenu(i, focusFirst) {
        hoverT.stop();
        if (!card.selectable(i) || !M.hasKids(card.rows[i]))
            return;
        if (card.subIndex !== i || !card._sub) {
            card._dropSub();                 // a fresh card per open
            card.subIndex = -1;
            const s = card._makeSub(i);
            if (!s)
                return;
            card._sub = s;
            card.subIndex = i;
            card.placeSub();
        }
        card.subFocus = !!focusFirst;
        if (focusFirst && card.sub)
            card.sub.jump(1);
    }
    function closeSubmenu() {
        card._dropSub();
        card.subIndex = -1;
        card.subFocus = false;
    }
    // The row's second action (the x), from the Delete key or a click on the x. It goes through the
    // SAME confirm as a row (popups-safety): a trail flagged danger / confirm (MenuModel.needsConfirm
    // on the trail object) arms first. The task list's "Close" trails close a window - not dangerous
    // by the rule - so they stay one press; nothing can be added later that skips the question.
    function runTrail(i) {
        if (!card.selectable(i) || !card.rows[i].trail)
            return false;
        const e = card.rows[i];
        card.currentIndex = i;
        if (M.needsConfirm(e.trail) && !card.confirmPress(i, true))
            return true;
        card.disarm();
        card.trailPicked(e);
        return true;
    }
    function typeFind(ch) {
        const again = findT.running;
        const next = again ? card.typed + ch : ch;
        findT.restart();
        // a fresh search starts AFTER the current row, so the same letter steps through matches;
        // a longer prefix keeps the current row if it still matches
        let i = M.findPrefix(card.rows, next, again ? card.currentIndex - 1 : card.currentIndex);
        if (i < 0 && again && next.split("").every(c => c === next[0]))
            i = M.findPrefix(card.rows, next[0], card.currentIndex);   // "ooo" cycles the o rows
        card.typed = next;
        if (i >= 0)
            card.setCurrent(i);
        return i;
    }
    // Returns true when the key was used. A submenu returns false for Left / Esc so its parent
    // closes it.
    // `autoRepeat`: the host passes event.isAutoRepeat. A held key's repeats never activate, arm,
    // confirm or run a trail (a held Enter must not answer its own question); they are swallowed.
    function handleKey(key, text, modifiers, autoRepeat) {
        if (card.sub && card.subFocus) {
            if (card.sub.handleKey(key, text, modifiers, autoRepeat))
                return true;
            if (key === Qt.Key_Left || key === Qt.Key_Escape) {
                card.closeSubmenu();
                return true;
            }
            return true;
        }
        if (autoRepeat === true && (key === Qt.Key_Return || key === Qt.Key_Enter
                                    || key === Qt.Key_Space || key === Qt.Key_Delete))
            return true;
        switch (key) {
        case Qt.Key_Down: card.move(1); return true;
        case Qt.Key_Up: card.move(-1); return true;
        case Qt.Key_Home: card.jump(1); return true;
        case Qt.Key_End: card.jump(-1); return true;
        case Qt.Key_PageDown: card.jump(-1); return true;
        case Qt.Key_PageUp: card.jump(1); return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            card.activateCurrent();
            return true;
        case Qt.Key_Space:
            // a space INSIDE a label being typed ("open w") extends the search; otherwise Space
            // activates, even right after a letter ("r", Space runs Rename)
            if (findT.running && card.typed.length > 0
                    && M.findPrefix(card.rows, card.typed + " ", card.currentIndex - 1) >= 0) {
                card.typeFind(" ");
                return true;
            }
            card.activateCurrent();
            return true;
        case Qt.Key_Right:
            if (card.selectable(card.currentIndex) && M.hasKids(card.rows[card.currentIndex]))
                card.openSubmenu(card.currentIndex, true);
            return true;
        case Qt.Key_Left:
            return card.level === 0;
        case Qt.Key_Escape:
            if (card.level > 0)
                return false;
            card.dismissRequested();
            return true;
        case Qt.Key_Delete:
            card.runTrail(card.currentIndex);
            return true;
        }
        const t = String(text || "");
        if (t.length === 1 && t >= " " && !(modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            card.typeFind(t.toLowerCase());
            return true;
        }
        return false;
    }

    // ── pointer (called by the row delegates) ────────────────────────────
    function hoverRow(i) {
        if (!card.selectable(i))
            return;
        card.currentIndex = i;
        card.subFocus = false;
        const wantsSub = M.hasKids(card.rows[i]);
        if (wantsSub && card.subIndex !== i) {
            hoverT.target = i;
            hoverT.restart();
        } else if (!wantsSub && card.subIndex >= 0) {
            hoverT.target = -1;
            hoverT.restart();
        } else {
            hoverT.stop();
        }
    }
    // `onTrail`: the click landed on the row's second action (the x), not on the row
    function clickRow(i, onTrail) {
        if (!card.selectable(i))
            return;
        const e = card.rows[i];
        if (onTrail && e.trail) {
            card.runTrail(i);
            return;
        }
        card.activateRow(i, false);
    }

    // ── items for tests and for the host ─────────────────────────────────
    function rowItem(i) { return rowRep.itemAt(i); }
    function rowTop(i) {
        const it = rowRep.itemAt(i);
        return it ? it.mapToItem(card, 0, 0).y : 0;
    }
    function ensureVisible(i) {
        const it = rowRep.itemAt(i);
        if (!it || fl.height <= 0 || fl.contentHeight <= fl.height)
            return;
        if (it.y < fl.contentY)
            fl.contentY = it.y;
        else if (it.y + it.height > fl.contentY + fl.height)
            fl.contentY = it.y + it.height - fl.height;
    }

    Timer {
        id: hoverT
        property int target: -1
        interval: card.subDelay
        onTriggered: {
            if (target >= 0)
                card.openSubmenu(target, false);
            else
                card.closeSubmenu();
        }
    }
    Timer { id: findT; interval: card.findResetMs }

    onEntriesChanged: card.reset()

    // ══ the glass ═══════════════════════════════════════════════════════════
    StartSlab {
        anchors.fill: parent
        cornerRadius: Theme.r3
        floorOn: true
        floorAlpha: Theme.floorAlpha   // floating: 0.95 (owner 2026-11-28)
    }
    // Swallow presses on the card so the host's dismiss area behind it never fires first.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => { mouse.accepted = true; }
    }
    HoverHandler {
        onHoveredChanged: if (hovered) card.pointerEntered()
    }

    // ══ header: what was clicked ════════════════════════════════════════════
    // Direction A floor mode "token": the one shared floor at
    Item {
        id: head
        visible: card.hasHead
        x: card.padE; y: card.padE
        width: card.width - 2 * card.padE
        height: card.headH
        Image {
            id: headIcon
            visible: card.titleIcon.length > 0 && status === Image.Ready
            x: Theme.s6
            y: Math.round((head.height - card.headIconPx) / 2)
            width: card.headIconPx; height: card.headIconPx
            source: card.titleIcon.length > 0 ? LookIcons.path(card.titleIcon) : ""
            sourceSize: Qt.size(Math.round(card.headIconPx * Theme.dpr), Math.round(card.headIconPx * Theme.dpr))
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
        Text { textFormat: Text.PlainText;
            id: headName
            x: headIcon.visible ? headIcon.x + headIcon.width + Theme.s4 : Theme.s6
            width: card.bleed ? Math.min(Math.ceil(implicitWidth), head.width - x - Theme.s6) : head.width - x - Theme.s6
            y: Math.round((head.height - height) / 2)
            text: card.title
            // T-0218: what was clicked has a name of its own (a file, an app, a song), so under the black glass it is written
            // as it is spelled; the names of groups are the ones in capitals
            color: card.bleed ? Theme.mbW : Theme.swBody
            font.family: Theme.fUi
            font.pixelSize: card.bleed ? Theme.tBody : Theme.tLabel
            font.weight: Font.DemiBold
            // the approved render's tracking (FxLabel 1.4 = Theme.trackMicro), not trackLabel 1.6
            font.letterSpacing: card.bleed ? 0 : Theme.trackMicro
            font.capitalization: card.bleed ? Font.MixedCase : Font.AllUppercase
            lineHeightMode: Text.FixedHeight
            lineHeight: Theme.lhLabel
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        BoardRule { x: headName.x + headName.width; width: Math.max(0, head.width - x - Theme.s6); y: Math.round((head.height - height) / 2) }
    }
    Rectangle {
        visible: card.hasHead && !card.bleed
        x: card.padE + Theme.s4
        y: card.padE + card.headH + card.gap
        width: card.width - 2 * card.padE - 2 * Theme.s4
        height: 1
        color: Theme.soften(Theme.seamInk, card.aMenuRule)
    }

    // ══ rows ════════════════════════════════════════════════════════════════
    Flickable {
        id: fl
        x: card.padE
        y: card.padE + card.headBlock
        width: card.width - 2 * card.padE
        height: card.height - y - card.padE
        contentWidth: width
        contentHeight: card.rowsH
        clip: contentHeight > height + 1
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        ScrollRail { flick: fl }
        Column {
            id: col
            width: fl.width
            spacing: card.gap
            Repeater {
                id: rowRep
                model: card.rows
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property var e: row.modelData
                    readonly property bool sep: M.isSep(row.e)
                    readonly property bool danger: !row.sep && M.isDanger(row.e)   // any truthy flag
                    readonly property bool opens: !row.sep && M.hasKids(row.e)
                    readonly property bool hot: !row.sep && (card.currentIndex === row.index || card.subIndex === row.index)
                    readonly property bool armed: !row.sep && card.armedIndex === row.index
                    // T-0218: a row that waits for its second press is a live state, and says so in the danger colour
                    readonly property color ink: card.bleed ? (row.armed ? Theme.lmBad : Theme.mbW) : row.danger ? Theme.dangerMi : Theme.swText
                    width: col.width
                    height: row.sep ? card.sepH(row.e) : card.rowH

                    Accessible.role: row.sep ? Accessible.Separator : Accessible.MenuItem
                    Accessible.name: M.labelOf(row.e)

                    // a separator: the mockup's hairline, inset s4
                    Rectangle {
                        visible: row.sep && !card.bleed
                        x: Theme.s4; width: row.width - 2 * Theme.s4; height: 1
                        color: Theme.soften(Theme.seamInk, card.aMenuRule)
                    }
                    // T-0218: under the black glass it is the Board's line, after the group's name when it has one
                    Loader {
                        active: row.sep && card.bleed
                        x: Theme.s6; width: row.width - 2 * Theme.s6; height: row.height
                        sourceComponent: Item {
                            MbT { id: groupT; visible: text !== ""; text: M.labelOf(row.e); px: 10; tone: 2; track: 0.13; caps: true; font.weight: Font.DemiBold
                                width: Math.min(Math.ceil(implicitWidth), parent.width); elide: Text.ElideRight; y: Math.round((parent.height - height) / 2) }
                            BoardRule { x: groupT.visible ? groupT.width : -Theme.s3; width: parent.width - x; y: Math.round((parent.height - height) / 2) }
                        }
                    }

                    // the hover / keyboard tint
                    MbPool { visible: card.bleed && !row.sep; anchors.fill: parent; kind: "none"; radius: Theme.r2; hover: row.hot; strength: rfTap1.pressed ? 1 : 0.88; wear: false; feather: rfTap1.pressed ? Theme.swRowPress : Theme.mbRow }
                    Loader { active: Theme.rose && !row.sep && row.danger && !card.bleed; anchors.fill: parent; sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rIn; heat: true
                        body: false; spill: 0; rimRest: 0; hot: row.hot; litHover: 0.34 } }
                    RoseFace {
                        bare: card.bleed
                        asRow: true; pressed: rfTap1.pressed; hot: row.hot && !row.danger; edgeInk: row.hot && !row.danger ? Theme.soften(Theme.weave, 0.65) : "transparent"
                        visible: !row.sep
                        anchors.fill: parent
                        radius: Theme.r2
                        antialiasing: true
                        color: row.hot && !card.bleed ? Theme.soften(row.danger ? Theme.dangerMi : Theme.accInk, card.aRowTint) : "transparent"
                        border.width: row.hot && !card.bleed ? 1 : 0
                        border.color: row.danger ? Theme.soften(Theme.seamInk, Theme.aBorder) : Theme.soften(Theme.weave, 0.65)     // copper weave: hovered / keyboard row edge (danger stays red)
                        Behavior on color {
                            ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove }
                        }
                    }

                    // the leading glyph: a tick for a checked row, else the row's icon
                    Item {
                        id: lead
                        visible: !row.sep && card.hasLead
                        x: Theme.s6
                        y: Math.round((row.height - card.glyphPx) / 2)
                        width: card.glyphPx; height: card.glyphPx
                        readonly property string name: row.sep ? ""
                            : (row.e.check === true ? "check"
                               : (row.e.check === false ? "" : String(row.e.icon || "")))
                        readonly property bool drawn: card.drawnSmall.indexOf(lead.name) >= 0
                        // T-0171: a row that names a thing (an app, a place, a device, a kind of file) may say so with `art`, the
                        // theme's name for it or the picture's address; it then wears that picture. A verb has no `art` and stays
                        // a quiet mark. A ticked row, a danger row and a row that is off keep their mark.
                        readonly property string art: row.sep || row.danger || row.e.check !== undefined || row.e.enabled === false ? "" : String(row.e.art || "")
                        readonly property bool pictured: leadArt.drawn
                        LookIcons.Art {
                            id: leadArt
                            visible: leadArt.drawn
                            anchors.centerIn: parent
                            size: card.glyphPx + 2; bare: true
                            name: /^(file:|\/)/.test(lead.art) ? "" : lead.art
                            source: /^file:/.test(lead.art) ? lead.art : /^\//.test(lead.art) ? "file://" + lead.art : ""
                        }
                        Image {
                            visible: lead.drawn && !lead.pictured
                            anchors.fill: parent
                            // the hand-drawn small glyph, its ink and accents taken from Theme (owner
                            // 2026-11-28: no literal icon colour); a danger row draws it all in its ink
                            source: !lead.drawn ? ""
                                  : row.danger ? SetIcons.smArtUrl(lead.name, row.ink, row.ink, row.ink, row.ink, row.ink)
                                  : card.bleed ? SetIcons.smArtUrl(lead.name, Theme.mbW, Theme.mbW, Theme.mbW, Theme.mbW, Theme.mbW) : SetIcons.smArtUrl(lead.name, Theme.swBase, Theme.tealInk, Theme.okMi, Theme.dangerMi, Theme.warnMi)
                            sourceSize: Qt.size(card.glyphPx, card.glyphPx)
                            fillMode: Image.PreserveAspectFit
                            smooth: true; mipmap: true
                        }
                        // A glyph the drawn set does not have comes from the 88-glyph set, as an SVG at
                        // the drawn set's stroke weight (SetIcons.glyphSmUrl), so every row of a menu is
                        // ONE rendering. It was NyxIcon's pixel-snapped painter: crisp 1 px lines beside
                        // the drawn glyphs' soft 1.4 px, two weights in one menu (the verifier's round-3 FAIL).
                        Image {
                            visible: !lead.drawn && lead.name.length > 0 && !lead.pictured
                            anchors.fill: parent
                            source: (!lead.drawn && lead.name.length > 0) ? SetIcons.glyphSmUrl(lead.name, card.bleed ? String(row.ink) : row.danger ? String(row.ink) : String(Theme.swBase)) : ""
                            sourceSize: Qt.size(card.glyphPx, card.glyphPx)
                            fillMode: Image.PreserveAspectFit
                            smooth: true; mipmap: true
                        }
                    }

                    Text { textFormat: Text.PlainText;
                        id: rowText
                        visible: !row.sep
                        x: card.hasLead ? Theme.s6 + card.glyphPx + Theme.s4 : Theme.s6
                        width: Math.max(0, trailBox.x - x - Theme.s4)
                        y: Math.round((row.height - height) / 2)
                        // armed: the row asks "Confirm: <label>"; an armed trail names the trail's own action
                        text: (card.armedIndex !== row.index) ? M.labelOf(row.e)
                              : qsTr("Confirm: %1").arg((card.armedTrail && row.e.trail && row.e.trail.tip)
                                                         ? String(row.e.trail.tip) : M.labelOf(row.e))
                        color: row.ink
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        lineHeightMode: Text.FixedHeight
                        lineHeight: Theme.lhBody
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }

                    // T-0218, black glass: a row that destroys carries the same small red point as a button that does; once it is
                    // armed the time left for the second press runs out under its words
                    MbDot { visible: card.bleed && row.danger && !row.armed; tone: "bad"
                        x: rowText.x + Math.min(rowText.width, Math.ceil(rowText.implicitWidth)) + Theme.s1; y: rowText.y + 1 }
                    Rectangle { visible: card.bleed && row.armed; x: rowText.x; y: row.height - Theme.s3; height: 2; radius: 1; antialiasing: true; color: Theme.lmBad
                        width: Math.min(rowText.width, Math.ceil(rowText.implicitWidth)) * card.armLeft }

                    // right-hand slot: chevron (submenu) | trail (second action) | hint
                    Item {
                        id: trailBox
                        visible: !row.sep
                        readonly property bool hasTrail: !row.sep && !!row.e.trail && !row.opens
                        readonly property string hint: (!row.sep && row.e.hint) ? String(row.e.hint) : ""
                        width: row.opens ? card.glyphPx
                               : trailBox.hasTrail ? Theme.s8
                               : hintText.visible ? hintText.implicitWidth : 0
                        height: row.height
                        x: row.width - width - (row.opens ? Theme.s4 : trailBox.hasTrail ? Theme.s2 : Theme.s6)
                        Image {
                            visible: row.opens
                            width: card.glyphPx; height: card.glyphPx
                            y: Math.round((row.height - card.glyphPx) / 2)
                            source: row.opens ? SetIcons.glyphSmUrl("chev", String(card.bleed ? Theme.mbT2 : Theme.swBody)) : ""
                            sourceSize: Qt.size(card.glyphPx, card.glyphPx)
                            smooth: true; mipmap: true
                        }
                        SmoothRect {
                            visible: trailBox.hasTrail
                            width: Theme.s8; height: Theme.s8
                            y: Math.round((row.height - height) / 2)
                            radius: Theme.r1
                            antialiasing: true
                            color: card.bleed ? (trailHov.hovered ? Theme.mbK0 : "transparent") : (trailHov.hovered || (card.armedTrail && card.armedIndex === row.index))
                                   ? Theme.soften(Theme.dangerMi, Theme.aRim) : "transparent"
                            NyxIcon {
                                anchors.centerIn: parent
                                name: "x"
                                size: Theme.s5
                                color: card.bleed ? (trailHov.hovered ? Theme.mbW : Theme.mbT2) : trailHov.hovered ? Theme.swText : Theme.swBody
                            }
                            HoverHandler { id: trailHov }
                        }
                        Text { textFormat: Text.PlainText;
                            id: hintText
                            visible: !row.opens && !trailBox.hasTrail && trailBox.hint.length > 0
                            y: Math.round((row.height - height) / 2)
                            text: trailBox.hint
                            color: card.bleed ? Theme.mbT3 : Theme.swBody
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            lineHeightMode: Text.FixedHeight
                            lineHeight: Theme.lhLabel
                            renderType: Theme.textCrisp
                        }
                    }

                    MouseArea {
                        id: rfTap1
                        enabled: !row.sep
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        onEntered: card.hoverRow(row.index)
                        onPositionChanged: if (card.currentIndex !== row.index) card.hoverRow(row.index)
                        onClicked: mouse => card.clickRow(row.index, trailBox.hasTrail && mouse.x >= trailBox.x - Theme.s2)
                    }
                }
            }
        }
    }

    // ══ the submenu: this same file, beside its row ═════════════════════════
    // Created in `subLayer` (the host's full-surface layer), NOT inside this card: Qt Quick does
    // not deliver pointer events to a child that lies outside its parent's bounds (measured in the
    // harness: a submenu loaded as a child of the card rendered correctly and never saw a hover or
    // a click). As a sibling in the layer it gets the pointer like the card does.
    property Item subLayer: card.parent      // must share the host's coordinates (hostX/hostY)
    property var _sub: null
    property var _subComp: null
    function _makeSub(i) {
        const layer = card.subLayer || card.parent;
        if (!card._subComp)
            card._subComp = Qt.createComponent(Qt.resolvedUrl("MenuCard.qml"));
        if (card._subComp.status !== Component.Ready) {
            console.warn("[MenuCard] submenu component:", card._subComp.errorString());
            return null;
        }
        const s = card._subComp.createObject(layer, {
            level: card.level + 1,
            subLayer: layer,
            boundsW: card.boundsW,
            boundsFloor: card.boundsFloor,
            edgeGap: card.edgeGap,
            maxHeight: Math.max(card.rowH, card.boundsFloor - 2 * card.edgeGap),
            z: card.z + 1
        });
        if (!s)
            return null;
        s.picked.connect(function (entry) { card.picked(entry); });
        s.trailPicked.connect(function (entry) { card.trailPicked(entry); });
        s.pointerEntered.connect(function () {
            hoverT.stop();
            if (card.subIndex >= 0)
                card.currentIndex = card.subIndex;
            card.subFocus = true;
        });
        s.fullHeightChanged.connect(function () { card.placeSub(); });
        s.entries = card.rows[i].items;
        return s;
    }
    function _dropSub() {
        const s = card._sub;
        card._sub = null;
        if (s) {
            s.closeSubmenu();
            s.destroy();
        }
    }
    Component.onDestruction: card._dropSub()

    function placeSub() {
        const s = card.sub;
        if (!s || card.subIndex < 0)
            return;
        // beside the row: right of the card, the two rims sharing one pixel (so the cards read as
        // sitting side by side and the pointer still never crosses a gap), or left of it when the
        // right side has no room. It overlapped by s2, which put one rim on top of the other.
        const w = s.width;
        let sx = card.width - 1;
        if (card.hostX + sx + w > card.boundsW - card.edgeGap)
            sx = 1 - w;
        // the submenu's first row level with its parent row, then clamped to the screen
        let sy = card.rowTop(card.subIndex) - s.padE;
        const top = card.edgeGap - card.hostY;
        const bottom = card.boundsFloor - card.hostY - s.height;
        sy = Math.max(top, Math.min(sy, bottom));
        // `subLayer` shares the host's coordinates (ContextMenu: the surface; the harness: the
        // stage), so host coordinates place the card directly — and an open/close scale animation
        // on the first card cannot skew where its submenu lands.
        s.hostX = card.hostX + Math.round(sx);
        s.hostY = card.hostY + Math.round(sy);
        s.x = s.hostX;
        s.y = s.hostY;
    }
}
