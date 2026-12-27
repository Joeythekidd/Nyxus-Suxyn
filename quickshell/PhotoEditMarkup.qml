pragma ComponentBehavior: Bound
import QtQuick
import "ShotDoc.js" as Doc

// The hand of the Photos editor's markup: it turns the pointer (and a pen, with its pressure) into marks on
// ed.marks, and shows what is NOT part of the picture: the frame and handles of the selected mark, the caret of
// the text being typed. It lies exactly over PhotoEditInk.qml, in the picture's own turned and mirrored space, so
// every position it gets is already a position on the picture (divided by k: picture pixels).
//
// One mark at a time is selected; it can be moved (drag), sized (the square handles; Shift keeps a box square and
// a line on 15 degrees), turned (the round handle; Shift = 15 degrees), recoloured and given another width (the
// panel), copied, brought to the front and deleted, until the picture is saved. Every settled gesture is one undo
// step (ed.commitMarks()).
Item {
    id: mk

    required property var ed
    required property var inkLayer           // PhotoEditInk: it paints the mark under the hand
    property real k: 1
    readonly property real px: 1 / Math.max(0.0001, mk.k)        // one screen pixel, in picture pixels
    readonly property var im: Qt.inputMethod
    property bool typing: false              // (not "is it seen": the page may be hidden before its text is taken)
    // what stands in the box is not on the picture yet: it counts as a change
    readonly property bool pending: mk.typing && tedit.text.replace(/\s+$/, "") !== (mk.editIdx >= 0 && mk.ed.marks[mk.editIdx] ? mk.ed.marks[mk.editIdx].text : "")
    signal wantKeys()                        // typing is over: the window takes the keys back

    // ── what the pointer is doing ──
    property string drag: ""                 // "" | draw | move | size | turn
    property var raw: []                     // the hand's own samples of the ink being drawn: x, y, t, pressure
    property var it0: null                   // the selected mark as it was when the drag began
    property real dx0: 0
    property real dy0: 0
    property string handleId: ""
    property bool moved: false
    property real penPressure: -1            // a pen's pressure while it is down; -1 = no pen
    property string hover: ""

    function widthNow() { return mk.ed.markWidths[mk.ed.markWidth] * mk.ed.unit; }
    function inkNow() { return String(mk.ed.markInk); }

    // the handles of the selected mark, in picture pixels (already turned): squares to size, one round to turn
    readonly property var grips: {
        var it = mk.ed.selItem, out = [];
        if (!it || mk.ed.markRev < 0 || mk.typing) return out;
        var t = it.type;
        if (Doc.isLine(t)) return [{ id: "p1", x: it.x1, y: it.y1 }, { id: "p2", x: it.x2, y: it.y2 }];
        var b = Doc.bbox(it), i, h;
        if (t === "rect" || t === "ellipse" || t === "hide" || t === "stamp") h = Doc.handles(it);
        else h = [{ id: "nw", x: b.x, y: b.y }, { id: "ne", x: b.x + b.w, y: b.y },
                  { id: "se", x: b.x + b.w, y: b.y + b.h }, { id: "sw", x: b.x, y: b.y + b.h }];
        for (i = 0; i < h.length; i++) { var p = Doc.turn(it, h[i].x, h[i].y); out.push({ id: h[i].id, x: p.x, y: p.y }); }
        var top = Doc.turn(it, b.x + b.w / 2, b.y - 26 * mk.px);
        out.push({ id: "turn", x: top.x, y: top.y });
        return out;
    }
    function gripAt(x, y) {
        var g = mk.grips, r = 9 * mk.px;
        for (var i = g.length - 1; i >= 0; i--) if (Math.abs(x - g[i].x) <= r && Math.abs(y - g[i].y) <= r) return g[i].id;
        return "";
    }
    function opposite(id) { return ({ nw: "se", ne: "sw", se: "nw", sw: "ne", n: "s", s: "n", e: "w", w: "e" })[id] || ""; }
    function cornerOf(b, id) {
        return { x: id.indexOf("w") >= 0 ? b.x : (id.indexOf("e") >= 0 ? b.x + b.w : b.x + b.w / 2),
                 y: id.indexOf("n") >= 0 ? b.y : (id.indexOf("s") >= 0 ? b.y + b.h : b.y + b.h / 2) };
    }

    // ── text ──
    property int editIdx: -1                 // the text mark being retyped, -1 = a new one
    property real editX: 0
    property real editY: 0
    property real editRot: 0
    property real editSize: 34
    property bool editPlate: false
    property color editColor: "#ffffff"
    property real editAlpha: 1               // under 1: a watermark
    // a watermark: see-through text that starts in the bottom right corner (and is a text mark like any other)
    function beginWatermark() {
        var ed = mk.ed;
        ed.pickMarkTool("text");
        mk.beginText(ed.iw * 0.62, ed.ih - (ed.markSizes[1] * 1.6 + 24) * ed.unit, -1);
        mk.editAlpha = 0.5;
        mk.editPlate = false;
        mk.editColor = "#FFFFFF";
        mk.editSize = Math.round(ed.markSizes[1] * ed.unit);
    }
    function measure(g) { meas.g = g; var r = { w: meas.textW, h: meas.textH }; meas.g = null; return r; }
    function beginText(x, y, idx) {
        if (mk.typing) mk.finishText();
        var g = idx >= 0 ? mk.ed.marks[idx] : null;
        mk.editIdx = idx;
        mk.editX = g ? g.x : x;
        mk.editY = g ? g.y : y;
        mk.editRot = g && g.rot ? g.rot : 0;
        mk.editSize = g ? g.size : Math.round(mk.ed.markSizes[mk.ed.markSize] * mk.ed.unit);
        mk.editPlate = g ? g.plate === true : mk.ed.markPlate;
        mk.editColor = g ? g.color : mk.ed.markInk;
        mk.editAlpha = g && g.a !== undefined ? g.a : 1;
        tedit.text = g ? g.text : "";
        mk.inkLayer.hideIdx = idx;
        mk.ed.sel = -1;
        mk.typing = true;
        tedit.forceActiveFocus();
        tedit.cursorPosition = tedit.text.length;
    }
    function finishText() {
        if (!mk.typing) return;
        mk.im.commit();                      // a word an input method is still putting together
        var txt = tedit.text.replace(/\s+$/, ""), idx = mk.editIdx;
        mk.typing = false;
        mk.inkLayer.hideIdx = -1;
        if (idx >= 0) {
            if (!txt.length) { mk.ed.marks.splice(idx, 1); mk.ed.sel = -1; }
            else { var g = mk.ed.marks[idx]; g.text = txt; var m = mk.measure(g); g.w = m.w; g.h = m.h; mk.ed.sel = idx; }
            mk.ed.commitMarks();
        } else if (txt.length) {
            var n = { type: "text", x: mk.editX, y: mk.editY, text: txt, size: mk.editSize, color: String(mk.editColor), plate: mk.editPlate, w: 0, h: 0 };
            var mm = mk.measure(n);
            n.w = mm.w; n.h = mm.h;
            if (mk.editAlpha < 1) {
                // a watermark sits in the bottom right corner, whatever its length
                n.a = mk.editAlpha;
                n.x = mk.ed.iw - n.w - 24 * mk.ed.unit;
                n.y = mk.ed.ih - n.h - 24 * mk.ed.unit;
            }
            mk.ed.addMark(n);
        }
        mk.wantKeys();
    }
    Connections {
        target: mk.ed
        // the panel changed a text mark's size or plate: its box is measured again
        function onRemeasure(i) { var g = mk.ed.marks[i]; if (g && g.type === "text") { var m = mk.measure(g); g.w = m.w; g.h = m.h; } }
        function onPageChanged() { if (mk.typing) mk.finishText(); mk.drag = ""; mk.inkLayer.draft = null; }
        function onMarkToolChanged() { if (mk.typing) mk.finishText(); }
    }
    PhotoEditText { id: meas; visible: false; k: 1 }

    // ── the pointer ──
    function pressAt(x, y, shift) {
        if (mk.typing) { mk.finishText(); return; }
        var ed = mk.ed, tool = ed.markTool;
        mk.moved = false;
        // a handle of the selected mark comes first, whatever tool is in hand
        var gid = mk.gripAt(x, y);
        if (gid.length) {
            mk.it0 = Doc.clone(ed.selItem);
            mk.handleId = gid;
            mk.drag = gid === "turn" ? "turn" : "size";
            mk.dx0 = x; mk.dy0 = y;
            return;
        }
        if (tool === "select" || (ed.sel >= 0 && Doc.hit(ed.selItem, x, y, 6 * mk.px))) {
            var i = (ed.sel >= 0 && Doc.hit(ed.selItem, x, y, 6 * mk.px)) ? ed.sel : Doc.topHit(ed.marks, x, y, 6 * mk.px);
            ed.sel = i;
            if (i >= 0) { mk.it0 = Doc.clone(ed.marks[i]); mk.drag = "move"; mk.dx0 = x; mk.dy0 = y; }
            return;
        }
        ed.sel = -1;
        if (tool === "text") {
            var ti = Doc.topHit(ed.marks, x, y, 4 * mk.px);
            mk.beginText(x, y, ti >= 0 && ed.marks[ti].type === "text" ? ti : -1);
            return;
        }
        mk.drag = "draw";
        mk.dx0 = x; mk.dy0 = y;
        var w = mk.widthNow(), c = mk.inkNow(), d;
        if (tool === "step") {
            ed.addMark({ type: "step", x: x, y: y, n: ed.nextStep(), color: c, w: w, r: (11 + ed.markWidths[ed.markWidth] * 1.6) * ed.unit });
            mk.drag = "";
            return;
        }
        if (tool === "stamp") {
            var half = 30 * ed.unit * (1 + ed.markWidth * 0.5);
            ed.addMark({ type: "stamp", x1: x - half, y1: y - half, x2: x + half, y2: y + half, name: ed.markStamp, color: c, svg: ed.stampSvg(ed.markStamp, c) });
            mk.drag = "";
            return;
        }
        if (Doc.isFit(tool)) {
            mk.raw = [x, y, Date.now(), mk.penPressure];
            var b = tool === "high" ? w * 3.2 : (tool === "marker" ? w * 2 : w);
            d = { type: tool, s: Doc.fitStroke(mk.raw, b, mk.px, tool), color: c, b: b };
        } else if (tool === "line" || tool === "arrow") d = { type: tool, x1: x, y1: y, x2: x, y2: y, color: c, w: w };
        else if (tool === "hide") { d = { type: "hide", x1: x, y1: y, x2: x, y2: y }; if (ed.hideSolid) d.solid = true; }
        else d = { type: tool, x1: x, y1: y, x2: x, y2: y, color: c, w: w, fill: ed.markFill };
        mk.inkLayer.draft = d;
        mk.inkLayer.draftRev++;
    }
    function moveTo(x, y, shift) {
        var ed = mk.ed, d = mk.inkLayer.draft, it, c, u;
        if (mk.drag === "draw" && d) {
            mk.moved = true;
            if (Doc.isFit(d.type)) {
                mk.raw.push(x, y, Date.now(), mk.penPressure);
                d.s = Doc.fitStroke(mk.raw, d.b, mk.px, d.type);
            } else {
                if (shift) { c = Doc.isLine(d.type) ? Doc.constrainLine(d.x1, d.y1, x, y) : Doc.constrainBox(d.x1, d.y1, x, y); x = c.x; y = c.y; }
                d.x2 = x; d.y2 = y;
            }
            mk.inkLayer.draftRev++;
        } else if (mk.drag === "move" && ed.selItem) {
            if (!mk.moved && Math.hypot(x - mk.dx0, y - mk.dy0) < 3 * mk.px) return;
            mk.moved = true;
            it = Doc.clone(mk.it0);
            Doc.moveBy(it, x - mk.dx0, y - mk.dy0);
            ed.marks[ed.sel] = it;
            ed.markRev++;
        } else if (mk.drag === "turn" && ed.selItem) {
            mk.moved = true;
            var m = Doc.turn(mk.it0, 0, 0), mid = Doc.middle(mk.it0);
            var a = Math.atan2(y - mid.y, x - mid.x) - Math.atan2(mk.dy0 - mid.y, mk.dx0 - mid.x);
            if (shift) { var whole = (mk.it0.rot || 0) + a; a = Math.round(whole / (Math.PI / 12)) * (Math.PI / 12) - (mk.it0.rot || 0); }
            it = Doc.clone(mk.it0);
            Doc.turnBy(it, mid.x, mid.y, a);
            ed.marks[ed.sel] = it;
            ed.markRev++;
        } else if (mk.drag === "size" && ed.selItem) {
            mk.moved = true;
            it = Doc.clone(mk.it0);
            var t = it.type, id = mk.handleId;
            if (Doc.isLine(t)) {
                if (shift) { c = id === "p1" ? Doc.constrainLine(it.x2, it.y2, x, y) : Doc.constrainLine(it.x1, it.y1, x, y); x = c.x; y = c.y; }
                Doc.dragHandle(it, id, x, y);
            } else {
                u = Doc.unturn(mk.it0, x, y);
                var b0 = Doc.bbox(mk.it0), fix = mk.cornerOf(b0, mk.opposite(id)), was = Doc.turn(mk.it0, fix.x, fix.y);
                if (t === "rect" || t === "ellipse" || t === "hide" || t === "stamp") {
                    Doc.normalize(it);
                    if ((shift || t === "stamp") && id.length === 2) { c = Doc.constrainBox(fix.x, fix.y, u.x, u.y); u.x = c.x; u.y = c.y; }
                    Doc.dragHandle(it, id, u.x, u.y);
                } else {
                    // ink and text keep their shape: one factor, from the corner across
                    var grab = mk.cornerOf(b0, id);
                    var f = Math.max(0.05, Math.hypot(u.x - fix.x, u.y - fix.y) / Math.max(1e-6, Math.hypot(grab.x - fix.x, grab.y - fix.y)));
                    Doc.scaleBy(it, fix.x, fix.y, f, f);
                    if (t === "text") { it.size = Math.max(6, Math.round(it.size)); var mm = mk.measure(it); it.w = mm.w; it.h = mm.h; }
                }
                // the corner across stays where it was on the picture, however the mark is turned
                var now = Doc.turn(it, fix.x, fix.y);
                Doc.moveBy(it, was.x - now.x, was.y - now.y);
            }
            ed.marks[ed.sel] = it;
            ed.markRev++;
        }
    }
    function releaseAt() {
        var ed = mk.ed, d = mk.inkLayer.draft, was = mk.drag;
        mk.drag = "";
        if (was === "draw" && d) {
            mk.inkLayer.draft = null;
            mk.inkLayer.draftRev++;
            var keep = true;
            if (Doc.isFit(d.type)) keep = d.s.length >= 3;
            else {
                var len = Math.hypot(d.x2 - d.x1, d.y2 - d.y1);
                keep = len >= 4 * mk.px;
                if (keep && Doc.isBox(d.type)) { Doc.normalize(d); keep = d.x2 - d.x1 >= 3 * mk.px && d.y2 - d.y1 >= 3 * mk.px; }
            }
            if (keep) ed.addMark(d);
            mk.raw = [];
        } else if ((was === "move" || was === "size" || was === "turn") && mk.moved) {
            if (ed.selItem && Doc.isBox(ed.selItem.type)) Doc.normalize(ed.selItem);
            ed.commitMarks();
        }
        mk.it0 = null;
    }
    function doubleAt(x, y) {
        var i = Doc.topHit(mk.ed.marks, x, y, 6 * mk.px);
        if (i >= 0 && mk.ed.marks[i].type === "text") mk.beginText(0, 0, i);
    }

    // keys the window passes on while the markup page is up; true = taken
    function key(key, mods) {
        var ed = mk.ed, ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        var step = (shift ? 10 : 1) * mk.px;
        if (ctrl) {
            if (key === Qt.Key_D) return ed.duplicateSel();
            return false;
        }
        switch (key) {
        case Qt.Key_Delete:
        case Qt.Key_Backspace: return ed.deleteSel() || true;
        case Qt.Key_Escape: if (ed.sel >= 0) { ed.sel = -1; return true; } return false;
        case Qt.Key_Left: return ed.nudgeSel(-step, 0) || true;
        case Qt.Key_Right: return ed.nudgeSel(step, 0) || true;
        case Qt.Key_Up: return ed.nudgeSel(0, -step) || true;
        case Qt.Key_Down: return ed.nudgeSel(0, step) || true;
        case Qt.Key_Return:
        case Qt.Key_Enter: if (ed.selItem && ed.selItem.type === "text") { mk.beginText(0, 0, ed.sel); } return true;
        case Qt.Key_BracketLeft: ed.setWidth(Math.max(0, ed.curWidth - 1)); return true;
        case Qt.Key_BracketRight: ed.setWidth(Math.min(ed.markWidths.length - 1, ed.curWidth + 1)); return true;
        case Qt.Key_V: ed.pickMarkTool("select"); return true;
        case Qt.Key_P: ed.pickMarkTool("ink"); return true;
        case Qt.Key_M: ed.pickMarkTool("marker"); return true;
        case Qt.Key_G: ed.pickMarkTool("high"); return true;
        case Qt.Key_N: ed.pickMarkTool("step"); return true;
        case Qt.Key_S: ed.pickMarkTool("stamp"); return true;
        case Qt.Key_L: ed.pickMarkTool("line"); return true;
        case Qt.Key_A: ed.pickMarkTool("arrow"); return true;
        case Qt.Key_R: ed.pickMarkTool("rect"); return true;
        case Qt.Key_O: ed.pickMarkTool("ellipse"); return true;
        case Qt.Key_T: ed.pickMarkTool("text"); return true;
        case Qt.Key_H: ed.pickMarkTool("hide"); return true;
        }
        return false;
    }

    // a pen: its pressure rides along with the pointer the MouseArea follows
    PointHandler {
        acceptedDevices: PointerDevice.Stylus
        acceptedPointerTypes: PointerDevice.Pen
        grabPermissions: PointerHandler.ApprovesTakeOverByAnything
        onActiveChanged: mk.penPressure = active ? Math.max(0.01, point.pressure) : -1
        onPointChanged: if (active) mk.penPressure = Math.max(0.01, point.pressure)
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: mk.drag === "move" ? Qt.ClosedHandCursor
                     : mk.hover === "turn" ? Qt.PointingHandCursor
                     : mk.hover.length ? Qt.SizeAllCursor
                     : mk.ed.markTool === "select" ? Qt.ArrowCursor
                     : mk.ed.markTool === "text" ? Qt.IBeamCursor : Qt.CrossCursor
        onPressed: function (m) { mk.pressAt(m.x * mk.px, m.y * mk.px, (m.modifiers & Qt.ShiftModifier) !== 0); }
        onPositionChanged: function (m) {
            if (pressed) mk.moveTo(m.x * mk.px, m.y * mk.px, (m.modifiers & Qt.ShiftModifier) !== 0);
            else mk.hover = mk.gripAt(m.x * mk.px, m.y * mk.px);
        }
        onReleased: mk.releaseAt()
        onCanceled: mk.releaseAt()
        onDoubleClicked: function (m) { mk.doubleAt(m.x * mk.px, m.y * mk.px); }
    }

    // ── the selected mark: its frame, turned as it is, and its handles ──
    Item {
        id: selBox
        readonly property var it: mk.ed.selItem
        readonly property var b: selBox.it && mk.ed.markRev >= 0 ? Doc.bbox(selBox.it) : null
        visible: selBox.b !== null && !mk.typing && !Doc.isLine(selBox.it.type)
        x: selBox.b ? selBox.b.x * mk.k - 3 : 0
        y: selBox.b ? selBox.b.y * mk.k - 3 : 0
        width: selBox.b ? selBox.b.w * mk.k + 6 : 0
        height: selBox.b ? selBox.b.h * mk.k + 6 : 0
        rotation: selBox.it && selBox.it.rot ? selBox.it.rot * 180 / Math.PI : 0
        // two hairlines, light on dark, so the frame reads on any picture
        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.swaVoid, 0.55); anchors.margins: -1; radius: 3 }
        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.swaAccInk; radius: 2 }
        Rectangle {
            visible: mk.grips.length > 2
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            width: 1; height: 26 - 3 - 5
            color: Theme.swaAccInk
        }
    }
    Repeater {
        model: mk.grips
        delegate: Rectangle {
            required property var modelData
            readonly property bool round: modelData.id === "turn" || modelData.id === "p1" || modelData.id === "p2"
            x: modelData.x * mk.k - width / 2
            y: modelData.y * mk.k - height / 2
            width: 11; height: 11
            radius: round ? 5.5 : 2
            rotation: !round && mk.ed.selItem && mk.ed.selItem.rot ? mk.ed.selItem.rot * 180 / Math.PI : 0
            color: mk.hover === modelData.id ? Theme.swaAccInk : Theme.swaTextValue
            border.width: 1
            border.color: Theme.soften(Theme.swaVoid, 0.7)
            antialiasing: true
        }
    }

    // ── the text being typed, where it will stand ──
    Item {
        id: editor
        visible: mk.typing
        opacity: Math.max(0.6, mk.editAlpha)
        x: mk.editX * mk.k
        y: mk.editY * mk.k
        width: (tedit.width + 2 * editor.padX) * mk.k
        height: (tedit.height + 2 * editor.padY) * mk.k
        rotation: mk.editRot * 180 / Math.PI
        readonly property real padX: mk.editPlate ? Math.round(mk.editSize * 0.45) : 0
        readonly property real padY: mk.editPlate ? Math.round(mk.editSize * 0.22) : 0
        Item {
            width: tedit.width + 2 * editor.padX
            height: tedit.height + 2 * editor.padY
            scale: mk.k
            transformOrigin: Item.TopLeft
            Rectangle {
                anchors.fill: parent
                radius: mk.editSize * 0.28
                color: mk.editPlate ? mk.editColor : "transparent"
                antialiasing: true
            }
            // a dashed-looking hairline is not needed: one quiet line under the text shows where it is
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4 / mk.k
                color: "transparent"
                radius: 3 / mk.k
                border.width: 1 / mk.k
                border.color: Theme.swaAccInk
            }
            TextEdit {
                id: tedit
                x: editor.padX
                y: editor.padY
                width: Math.max(implicitWidth, mk.editSize * 0.6)
                textFormat: TextEdit.PlainText
                font.family: Theme.fUi
                font.weight: Font.DemiBold
                font.pixelSize: Math.max(6, Math.round(mk.editSize))
                font.hintingPreference: Font.PreferNoHinting
                color: mk.editPlate ? Doc.contrast(String(mk.editColor)) : mk.editColor
                selectionColor: Theme.swaAccInk
                selectedTextColor: Theme.swaVoid
                renderType: Text.QtRendering
                cursorDelegate: Rectangle { width: Math.max(1.5, mk.editSize * 0.06); color: Theme.swaAccInk; visible: tedit.cursorVisible }
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("Text on the picture")
                Keys.onPressed: function (ev) {
                    if (ev.key === Qt.Key_Escape || ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier))) {
                        mk.finishText(); ev.accepted = true;
                    }
                }
                onActiveFocusChanged: if (!activeFocus && mk.typing) mk.finishText()
            }
        }
    }
}
