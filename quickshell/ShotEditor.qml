pragma ComponentBehavior: Bound
// Nyxus Suxyn — ANNOTATE. The Screenshot app's editor: draw, highlight, line, arrow, rectangle, ellipse,
// numbered steps, text, blur, pixelate, crop; select / move / resize / recolour / delete; undo + redo;
// zoom; save a copy, copy to the clipboard, pin to the screen, open in the Viewer.
//
// HOW IT IS BUILT. The document is an array of plain objects (ShotDoc.js) with a snapshot undo stack. What
// you see is what is saved: the picture, the redactions (blur / pixelate — real pixels of the base picture,
// not a black box you could peel off), the ink canvas and the text items sit in ONE item (`doc`), clipped to
// the crop, and `cropClip.grabToImage` writes exactly that. Selection handles, the crop frame and the text
// caret live in `overlay`, a sibling above it, so they are never in the file.
//
// COLOUR. The interface (bars, swatch rings, handles, the well) is Theme tokens and follows the look; the ink
// (ShotDoc.PALETTE) and the picture are content and do not.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import "ShotDoc.js" as Doc
import "NyxOpen.js" as NyxOpen

AppWindow {
    id: ed

    titleText: qsTr("Annotate")
    subtitleText: ed.path.length ? (ed.fileName + "  ·  " + ed.iw + " × " + ed.ih) : ""
    iconName: "nyxus-screenshot"
    sizeKey: "nyxus-screenshot-editor"
    escCloses: false
    open: ed.shown
    onDismissed: ed.requestClose()
    implicitWidth: 1080
    implicitHeight: 720
    minimumSize: Qt.size(900, 600)

    // ── what is open ────────────────────────────────────────────────
    property bool shown: false
    property string path: ""
    readonly property string fileName: ed.path.replace(/^.*\//, "")
    property int iw: 0
    property int ih: 0
    property string note: ""

    signal saved(string path)
    signal pinRequested(string path)
    signal viewerRequested(string path)
    signal revealRequested(string path)

    function io() { return Quickshell.shellPath("screenshot-io.py"); }
    function tmpPath(tag) { return (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nyxus-shot-" + tag + ".png"; }

    function load(p) {
        ed.resetDoc();
        ed.path = p;
        ed.outPath = "";
        ed.note = "";
        ed.tool = "pen";
        ed.shown = true;
        Qt.callLater(function () { keys.forceActiveFocus(); });
    }
    function closeNow() {
        ed.shown = false;
        ed.path = "";
        ed.askDiscard = false;
        ed.resetDoc();
    }
    function requestClose() {
        if (ed.textEditing) ed.finishText();
        if (ed.dirty) ed.askDiscard = true;
        else ed.closeNow();
    }

    // ── log out / restart / shut down (SessionEnd.qml, 2026-12-04) ──────
    // The shell's own windows are not closed by Hyprland, so unsaved marks HOLD the session end
    // (listed as "Annotate · Marks not saved") and the editor asks its own "Close without saving?"
    // the moment the end begins — the same question its ✕ asks. Save a copy / Discard releases it.
    readonly property bool _holdsSession: ed.shown && ed.dirty
    on_HoldsSessionChanged: {
        if (ed._holdsSession) Bus.holdSession("shot-editor", qsTr("Annotate"), qsTr("Marks not saved"), "nyxus-screenshot");
        else Bus.releaseSession("shot-editor");
    }
    Component.onDestruction: Bus.releaseSession("shot-editor")
    Connections {
        target: Bus
        function onSessionEnding() { if (ed.shown && ed.dirty) { ed.requestClose(); ed.raiseForSession(); } }
        function onShowSessionHold(key) { if (key === "shot-editor") ed.raiseForSession(); }
    }
    function raiseForSession() {
        if (ed.hyprAddress !== "") HyprCompat.dispatch("focuswindow address:" + ed.hyprAddress);
    }

    // ── the document ────────────────────────────────────────────────
    property var items: []
    property var crop: null                // {x,y,w,h} in picture pixels, null = the whole picture
    property var undoStack: []
    property var redoStack: []
    property int rev: 0                    // bumps on every change: delegates + canvas read it
    property var inkIdx: []
    property var redIdx: []
    property var textIdx: []
    property bool dirty: false
    property string outPath: ""
    property bool askDiscard: false

    // ── the tool ────────────────────────────────────────────────────
    property string tool: "pen"
    property color ink: Doc.PALETTE[0].value
    property int widthIdx: 1
    property int sizeIdx: 1
    property int blurIdx: 1
    property int pixIdx: 1
    property bool fillOn: false
    property int sel: -1
    property var draft: null
    property int draftRev: 0
    property var cropDraft: null
    property var ocrDraft: null          // the region being dragged for "Copy text"
    property string hint: ""

    // sizes scale with the picture so a stroke is as visible on a 4K shot as on a 1280 one
    readonly property real sc: Math.max(1, Math.min(ed.iw, ed.ih * 16 / 9) / 1280)
    readonly property var widths: [3, 5, 8, 13]
    readonly property var textSizes: [16, 24, 36, 54]
    readonly property var blurAmts: [22, 38, 56]
    readonly property var pixSizes: [8, 14, 24]

    readonly property var selItem: (ed.rev >= 0 && ed.sel >= 0 && ed.sel < ed.items.length) ? ed.items[ed.sel] : null
    readonly property bool changed: ed.items.length > 0 || ed.crop !== null
    readonly property bool canUndo: ed.undoStack.length > 0
    readonly property bool canRedo: ed.redoStack.length > 0

    function resetDoc() {
        ed.items = []; ed.crop = null; ed.undoStack = []; ed.redoStack = [];
        ed.sel = -1; ed.draft = null; ed.cropDraft = null; ed.dirty = false;
        ed.textEditing = false; ed.rebuild();
    }
    function rebuild() {
        var a = [], b = [], c = [];
        for (var i = 0; i < ed.items.length; i++) {
            var t = ed.items[i].type;
            if (t === "text") c.push(i);
            else if (t === "blur" || t === "pixel") b.push(i);
            else a.push(i);
        }
        ed.inkIdx = a; ed.redIdx = b; ed.textIdx = c;
        ed.rev++;
    }
    function snapshot() { return JSON.stringify({ items: ed.items, crop: ed.crop }); }
    function pushUndo() {
        var u = ed.undoStack.slice(); u.push(ed.snapshot());
        if (u.length > 80) u.shift();
        ed.undoStack = u; ed.redoStack = [];
    }
    function dropUndo() { var u = ed.undoStack.slice(); u.pop(); ed.undoStack = u; }
    // a snapshot that will not parse is dropped (it is already off its stack): returns false, the picture is untouched
    function restore(s) {
        var d;
        try { d = JSON.parse(s); } catch (e) { d = null; }
        if (!d || !Array.isArray(d.items)) return false;
        ed.items = d.items; ed.crop = d.crop; ed.sel = -1; ed.draft = null;
        ed.rebuild();
        return true;
    }
    function undo() {
        if (ed.textEditing) ed.finishText();
        if (!ed.canUndo) return;
        var r = ed.redoStack.slice(); r.push(ed.snapshot()); ed.redoStack = r;
        var u = ed.undoStack.slice(); var s = u.pop(); ed.undoStack = u;
        if (!ed.restore(s)) { var r2 = ed.redoStack.slice(); r2.pop(); ed.redoStack = r2; return; }
        ed.dirty = true;
    }
    function redo() {
        if (!ed.canRedo) return;
        var u = ed.undoStack.slice(); u.push(ed.snapshot()); ed.undoStack = u;
        var r = ed.redoStack.slice(); var s = r.pop(); ed.redoStack = r;
        if (!ed.restore(s)) { var u2 = ed.undoStack.slice(); u2.pop(); ed.undoStack = u2; return; }
        ed.dirty = true;
    }
    function addItem(it) {
        ed.pushUndo();
        var a = ed.items.slice(); a.push(it); ed.items = a;
        ed.dirty = true; ed.rebuild();
        return a.length - 1;
    }
    function deleteSel() {
        if (!ed.selItem) return;
        ed.pushUndo();
        var a = ed.items.slice(); a.splice(ed.sel, 1); ed.items = a;
        ed.sel = -1; ed.dirty = true; ed.rebuild();
    }
    function duplicateSel() {
        if (!ed.selItem) return;
        var c = Doc.clone(ed.selItem);
        Doc.moveBy(c, 18 * ed.sc, 18 * ed.sc);
        if (c.type === "step") c.n = Doc.nextStep(ed.items);
        ed.sel = ed.addItem(c);
    }
    function toFront() {
        if (!ed.selItem) return;
        ed.pushUndo();
        var a = ed.items.slice(); var it = a.splice(ed.sel, 1)[0]; a.push(it); ed.items = a;
        ed.sel = a.length - 1; ed.dirty = true; ed.rebuild();
    }
    function clearAll() {
        if (ed.items.length === 0) return;
        ed.pushUndo(); ed.items = []; ed.sel = -1; ed.dirty = true; ed.rebuild();
    }
    // a copy of one annotation's geometry for the delegates; `r` is only there to make the binding depend on rev
    function geo(i, r) {
        var it = ed.items[i];
        if (!it) return null;
        var b = Doc.bbox(it);
        return { type: it.type, x: b.x, y: b.y, w: b.w, h: b.h, amount: it.amount || 0, color: it.color || "#fff",
                 text: it.text || "", size: it.size || 0, bg: it.bg === true };
    }

    // ── current values shown by the option row (the selection's own when something is selected) ──
    readonly property color curColor: ed.selItem && ed.selItem.color ? ed.selItem.color : ed.ink
    function nearIdx(list, v) {
        var best = 0, d = 1e9;
        for (var i = 0; i < list.length; i++) { var k = Math.abs(list[i] * ed.sc - v); if (k < d) { d = k; best = i; } }
        return best;
    }
    readonly property int curWidthIdx: ed.selItem && ed.selItem.w !== undefined && ed.selItem.type !== "text" ? ed.nearIdx(ed.widths, ed.selItem.w) : ed.widthIdx
    readonly property int curSizeIdx: ed.selItem && ed.selItem.type === "text" ? ed.nearIdx(ed.textSizes, ed.selItem.size) : ed.sizeIdx
    readonly property bool curFill: ed.selItem && (ed.selItem.type === "rect" || ed.selItem.type === "ellipse") ? ed.selItem.fill === true
                                  : ed.selItem && ed.selItem.type === "text" ? ed.selItem.bg === true : ed.fillOn
    readonly property string optTool: ed.selItem && ed.tool === "select" ? ed.selItem.type : ed.tool
    function setColor(c) {
        ed.ink = c;
        if (ed.selItem && ed.selItem.type !== "blur" && ed.selItem.type !== "pixel") {
            ed.pushUndo(); ed.items[ed.sel].color = c; ed.dirty = true; ed.rev++;
        }
    }
    function setWidthIdx(i) {
        ed.widthIdx = i;
        var s = ed.selItem;
        if (s && s.w !== undefined && s.type !== "text") { ed.pushUndo(); s.w = ed.widths[i] * ed.sc; ed.dirty = true; ed.rev++; }
    }
    function setSizeIdx(i) {
        ed.sizeIdx = i;
        var s = ed.selItem;
        if (s && s.type === "text") { ed.pushUndo(); s.size = ed.textSizes[i] * ed.sc; ed.remeasure(ed.sel); ed.dirty = true; ed.rev++; }
    }
    function setFill(v) {
        ed.fillOn = v;
        var s = ed.selItem;
        if (s && (s.type === "rect" || s.type === "ellipse")) { ed.pushUndo(); s.fill = v; ed.dirty = true; ed.rev++; }
        else if (s && s.type === "text") { ed.pushUndo(); s.bg = v; ed.remeasure(ed.sel); ed.dirty = true; ed.rev++; }
    }
    function setBlurIdx(i) {
        ed.blurIdx = i;
        var s = ed.selItem;
        if (s && s.type === "blur") { ed.pushUndo(); s.amount = ed.blurAmts[i] * ed.sc; ed.dirty = true; ed.rev++; }
    }
    function setPixIdx(i) {
        ed.pixIdx = i;
        var s = ed.selItem;
        if (s && s.type === "pixel") { ed.pushUndo(); s.amount = ed.pixSizes[i] * ed.sc; ed.dirty = true; ed.rev++; }
    }
    function remeasure(i) {
        var s = ed.items[i];
        if (!s || s.type !== "text") return;
        meas.font.pixelSize = s.size; meas.text = s.text;
        var px = s.bg ? s.size * 0.45 : 0, py = s.bg ? s.size * 0.25 : 0;
        s.w = meas.contentWidth + 2 * px; s.h = meas.contentHeight + 2 * py;
    }
    function pickTool(t) {
        if (ed.textEditing) ed.finishText();
        if (ed.tool === "crop" && t !== "crop") ed.applyCrop();
        ed.tool = t; ed.draft = null;
        if (t !== "select") ed.sel = -1;
        if (t === "crop") ed.cropDraft = ed.crop ? Doc.clone(ed.crop) : { x: 0, y: 0, w: ed.iw, h: ed.ih };
        keys.forceActiveFocus();
    }

    // ── the view ────────────────────────────────────────────────────
    readonly property var eff: (ed.tool === "crop" || ed.crop === null) ? ({ x: 0, y: 0, w: ed.iw, h: ed.ih }) : ed.crop
    readonly property real cx: ed.eff.x
    readonly property real cy: ed.eff.y
    readonly property real vw: Math.max(1, ed.eff.w)
    readonly property real vh: Math.max(1, ed.eff.h)
    property string zoomMode: "fit"
    property real userZoom: 1
    readonly property real wellPad: Theme.s8
    readonly property real fitZoom: Math.max(0.05, Math.min(1, (fl.width - 2 * ed.wellPad) / ed.vw, (fl.height - 2 * ed.wellPad) / ed.vh))
    readonly property real zoom: ed.zoomMode === "fit" ? ed.fitZoom : ed.zoomMode === "actual" ? 1 : ed.userZoom
    function zoomBy(f) {
        var z = Math.max(0.1, Math.min(6, ed.zoom * f));
        ed.userZoom = z; ed.zoomMode = "custom";
    }
    readonly property real px1: 1 / ed.zoom        // one screen pixel, in picture pixels

    // ── text editing ────────────────────────────────────────────────
    property bool textEditing: false
    property int editIdx: -1               // -1 = a new one
    property real editX: 0
    property real editY: 0
    function beginText(x, y, idx) {
        ed.editIdx = idx;
        if (idx >= 0) {
            var s = ed.items[idx];
            ed.editX = s.x; ed.editY = s.y;
            tedit.text = s.text; tedit.font.pixelSize = s.size; ed.editBg = s.bg === true; ed.editColor = s.color;
            ed.editSize = s.size;
        } else {
            ed.editX = x; ed.editY = y;
            ed.editSize = ed.textSizes[ed.sizeIdx] * ed.sc; ed.editBg = ed.fillOn; ed.editColor = ed.ink;
            tedit.text = "";
        }
        ed.textEditing = true;
        Qt.callLater(function () { tedit.forceActiveFocus(); });
    }
    property real editSize: 24
    property bool editBg: false
    property color editColor: "#ffffff"
    function finishText() {
        if (!ed.textEditing) return;
        ed.textEditing = false;
        var t = String(tedit.text).replace(/\s+$/, "");
        if (ed.editIdx >= 0) {
            if (t.length === 0) { ed.sel = ed.editIdx; ed.deleteSel(); }
            else if (t !== ed.items[ed.editIdx].text) {
                ed.pushUndo(); var s = ed.items[ed.editIdx]; s.text = t; ed.remeasure(ed.editIdx); ed.dirty = true; ed.rev++;
            }
        } else if (t.length > 0) {
            var it = { type: "text", x: ed.editX, y: ed.editY, text: t, size: ed.editSize, color: String(ed.editColor), bg: ed.editBg, w: 10, h: 10 };
            var i = ed.addItem(it);
            ed.remeasure(i); ed.rev++;
            ed.sel = i; ed.tool = "select";
        }
        keys.forceActiveFocus();
    }
    function cancelText() { ed.textEditing = false; keys.forceActiveFocus(); }
    Text {
        id: meas
        visible: false
        font.family: Theme.fUi
        font.weight: Font.Medium
        renderType: Text.QtRendering
    }

    // ── crop ────────────────────────────────────────────────────────
    function applyCrop() {
        var d = ed.cropDraft;
        ed.cropDraft = null;
        if (!d) return;
        var full = d.x <= 0 && d.y <= 0 && d.w >= ed.iw && d.h >= ed.ih;
        var same = ed.crop && d.x === ed.crop.x && d.y === ed.crop.y && d.w === ed.crop.w && d.h === ed.crop.h;
        if (same || (full && ed.crop === null)) return;
        ed.pushUndo();
        ed.crop = full ? null : { x: Math.round(d.x), y: Math.round(d.y), w: Math.round(d.w), h: Math.round(d.h) };
        ed.dirty = true; ed.rev++;
    }
    function resetCrop() {
        if (ed.crop === null) return;
        ed.pushUndo(); ed.crop = null; ed.cropDraft = null;
        if (ed.tool === "crop") ed.cropDraft = { x: 0, y: 0, w: ed.iw, h: ed.ih };
        ed.dirty = true; ed.rev++;
    }

    // ── pointer: one state machine for every tool ───────────────────
    property string drag: ""               // "" | "draw" | "move" | "handle" | "crop-new" | "crop-move" | "crop-h"
    property real dx0: 0
    property real dy0: 0
    property string dragHandleId: ""
    property bool moved: false
    property string hoverHandle: ""

    function cropHandleAt(x, y) {
        var d = ed.cropDraft; if (!d) return "";
        var t = 14 * ed.px1;
        var xs = [{ k: "w", v: d.x }, { k: "e", v: d.x + d.w }], ys = [{ k: "n", v: d.y }, { k: "s", v: d.y + d.h }];
        var hx = "", hy = "";
        if (y >= d.y - t && y <= d.y + d.h + t) for (var i = 0; i < 2; i++) if (Math.abs(x - xs[i].v) <= t) hx = xs[i].k;
        if (x >= d.x - t && x <= d.x + d.w + t) for (var j = 0; j < 2; j++) if (Math.abs(y - ys[j].v) <= t) hy = ys[j].k;
        return hy + hx;
    }
    function selHandleAt(x, y) {
        var s = ed.selItem; if (!s) return "";
        var hs = Doc.handles(s), t = 9 * ed.px1;
        for (var i = hs.length - 1; i >= 0; i--) if (Math.abs(x - hs[i].x) <= t && Math.abs(y - hs[i].y) <= t) return hs[i].id;
        return "";
    }
    function clampX(x) { return Math.max(0, Math.min(ed.iw, x)); }
    function clampY(y) { return Math.max(0, Math.min(ed.ih, y)); }

    function pressAt(vx, vy, shift) {
        keys.forceActiveFocus();
        if (ed.textEditing) ed.finishText();
        var x = ed.clampX(vx + ed.cx), y = ed.clampY(vy + ed.cy);
        ed.dx0 = x; ed.dy0 = y; ed.moved = false;
        var t = ed.tool;
        if (t === "select") {
            var h = ed.selHandleAt(x, y);
            if (h !== "") { ed.pushUndo(); ed.drag = "handle"; ed.dragHandleId = h; return; }
            var i = Doc.topHit(ed.items, x, y, 6 * ed.px1);
            ed.sel = i;
            if (i >= 0) { ed.pushUndo(); ed.drag = "move"; } else ed.drag = "";
        } else if (t === "pen" || t === "hl") {
            ed.drag = "draw";
            ed.draft = { type: t, pts: [x, y], color: String(ed.ink), w: ed.widths[ed.widthIdx] * ed.sc };
            ed.draftRev++;
        } else if (t === "line" || t === "arrow" || t === "rect" || t === "ellipse") {
            ed.drag = "draw";
            ed.draft = { type: t, x1: x, y1: y, x2: x, y2: y, color: String(ed.ink), w: ed.widths[ed.widthIdx] * ed.sc, fill: ed.fillOn };
            ed.draftRev++;
        } else if (t === "blur" || t === "pixel") {
            ed.drag = "draw";
            ed.draft = { type: t, x1: x, y1: y, x2: x, y2: y,
                         amount: (t === "blur" ? ed.blurAmts[ed.blurIdx] : ed.pixSizes[ed.pixIdx]) * ed.sc };
            ed.draftRev++;
        } else if (t === "step") {
            ed.drag = "";
            var n = Doc.nextStep(ed.items);
            ed.sel = ed.addItem({ type: "step", x: x, y: y, n: n, color: String(ed.ink), w: ed.widths[ed.widthIdx] * ed.sc });
            ed.tool = "select";
        } else if (t === "text") {
            ed.drag = "";
            var k = Doc.topHit(ed.items, x, y, 4 * ed.px1);
            if (k >= 0 && ed.items[k].type === "text") { ed.sel = k; ed.beginText(0, 0, k); }
            else ed.beginText(x, y, -1);
        } else if (t === "ocr") {
            ed.drag = "ocr-new"; ed.ocrDraft = { x: x, y: y, w: 0, h: 0 };
        } else if (t === "crop") {
            var ch = ed.cropHandleAt(x, y);
            if (ch !== "") { ed.drag = "crop-h"; ed.dragHandleId = ch; }
            else if (ed.cropDraft && x >= ed.cropDraft.x && x <= ed.cropDraft.x + ed.cropDraft.w
                     && y >= ed.cropDraft.y && y <= ed.cropDraft.y + ed.cropDraft.h
                     && !(ed.cropDraft.w >= ed.iw && ed.cropDraft.h >= ed.ih)) ed.drag = "crop-move";
            else { ed.drag = "crop-new"; ed.cropDraft = { x: x, y: y, w: 0, h: 0 }; }
        }
    }

    function moveTo(vx, vy, shift) {
        var x = ed.clampX(vx + ed.cx), y = ed.clampY(vy + ed.cy);
        if (ed.drag === "") {
            // hover feedback only
            if (ed.tool === "select") ed.hoverHandle = ed.selHandleAt(x, y);
            else if (ed.tool === "crop") ed.hoverHandle = ed.cropHandleAt(x, y);
            else ed.hoverHandle = "";
            return;
        }
        if (Math.abs(x - ed.dx0) + Math.abs(y - ed.dy0) > 2 * ed.px1) ed.moved = true;
        var d = ed.draft;
        if (ed.drag === "draw" && d) {
            if (Doc.isFree(d.type)) {
                var n = d.pts.length;
                if (Math.hypot(x - d.pts[n - 2], y - d.pts[n - 1]) > 1.2 * ed.px1) d.pts.push(x, y);
            } else {
                var ex = x, ey = y;
                if (shift && Doc.isLine(d.type)) { var c = Doc.constrainLine(d.x1, d.y1, x, y); ex = c.x; ey = c.y; }
                else if (shift && Doc.isBox(d.type)) { var q = Doc.constrainBox(d.x1, d.y1, x, y); ex = q.x; ey = q.y; }
                d.x2 = ed.clampX(ex); d.y2 = ed.clampY(ey);
            }
            ed.draftRev++;
        } else if (ed.drag === "move" && ed.selItem) {
            Doc.moveBy(ed.selItem, x - ed.dx0, y - ed.dy0);
            ed.dx0 = x; ed.dy0 = y; ed.dirty = true; ed.rev++;
        } else if (ed.drag === "handle" && ed.selItem) {
            var hx = x, hy = y, s = ed.selItem;
            if (shift && Doc.isLine(s.type)) {
                var o = ed.dragHandleId === "p1" ? { x: s.x2, y: s.y2 } : { x: s.x1, y: s.y1 };
                var cc = Doc.constrainLine(o.x, o.y, x, y); hx = cc.x; hy = cc.y;
            }
            Doc.dragHandle(s, ed.dragHandleId, hx, hy);
            ed.dirty = true; ed.rev++;
        } else if (ed.drag === "ocr-new" && ed.ocrDraft) {
            ed.ocrDraft = { x: Math.min(ed.dx0, x), y: Math.min(ed.dy0, y), w: Math.abs(x - ed.dx0), h: Math.abs(y - ed.dy0) };
        } else if (ed.drag === "crop-new" && ed.cropDraft) {
            var cd = ed.cropDraft;
            cd.x = Math.min(ed.dx0, x); cd.y = Math.min(ed.dy0, y); cd.w = Math.abs(x - ed.dx0); cd.h = Math.abs(y - ed.dy0);
            ed.cropDraft = { x: cd.x, y: cd.y, w: cd.w, h: cd.h };
        } else if (ed.drag === "crop-move" && ed.cropDraft) {
            var m = ed.cropDraft, ddx = vx + ed.cx - ed.dx0, ddy = vy + ed.cy - ed.dy0;
            var nx = Math.max(0, Math.min(ed.iw - m.w, m.x + ddx)), ny = Math.max(0, Math.min(ed.ih - m.h, m.y + ddy));
            ed.cropDraft = { x: nx, y: ny, w: m.w, h: m.h };
            ed.dx0 = vx + ed.cx; ed.dy0 = vy + ed.cy;
        } else if (ed.drag === "crop-h" && ed.cropDraft) {
            var r = ed.cropDraft, x1 = r.x, y1 = r.y, x2 = r.x + r.w, y2 = r.y + r.h, id = ed.dragHandleId;
            if (id.indexOf("w") >= 0) x1 = Math.min(x, x2 - 8);
            if (id.indexOf("e") >= 0) x2 = Math.max(x, x1 + 8);
            if (id.indexOf("n") >= 0) y1 = Math.min(y, y2 - 8);
            if (id.indexOf("s") >= 0) y2 = Math.max(y, y1 + 8);
            ed.cropDraft = { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
        }
    }

    function releaseAt() {
        var d = ed.draft;
        if (ed.drag === "ocr-new") {
            var o = ed.ocrDraft;
            ed.ocrDraft = null; ed.drag = "";
            if (o && o.w >= 8 * ed.px1 && o.h >= 8 * ed.px1) ed.copyText(o);
            else ed.note = qsTr("Drag a box around the words you want.");
            return;
        }
        if (ed.drag === "draw" && d) {
            ed.draft = null;
            var ok = Doc.isFree(d.type) ? (d.pts.length > 2 || ed.moved)
                   : Math.hypot(d.x2 - d.x1, d.y2 - d.y1) > 5 * ed.px1;
            if (Doc.isFree(d.type) && d.pts.length === 2) { d.pts.push(d.pts[0] + 0.01, d.pts[1]); ok = true; }
            if (ok) {
                Doc.normalize(d);
                var i = ed.addItem(d);
                if (d.type === "blur" || d.type === "pixel") { ed.sel = i; }
            }
            ed.draftRev++;
        } else if ((ed.drag === "move" || ed.drag === "handle") && !ed.moved) {
            ed.dropUndo();
        } else if (ed.drag === "handle" || ed.drag === "move") {
            if (ed.selItem) Doc.normalize(ed.selItem);
            ed.rev++;
        }
        ed.drag = "";
    }

    // ── export: save / copy / pin ───────────────────────────────────
    property var exportCb: null
    property string exportPath: ""
    function renderTo(p, cb) {
        if (ed.textEditing) ed.finishText();
        if (ed.tool === "crop") { ed.applyCrop(); ed.tool = "select"; }
        ed.sel = -1;
        ed.exportCb = cb; ed.exportPath = p;
        ink.requestPaint();
        exportKick.restart();
    }
    Timer {
        id: exportKick
        interval: 140
        onTriggered: {
            var p = ed.exportPath, cb = ed.exportCb;
            if (p === "") return;
            ed.exportPath = "";
            cropClip.grabToImage(function (res) {
                var ok = false;
                try { ok = res.saveToFile(p); } catch (e) { ok = false; }
                if (cb) cb(ok);
            }, Qt.size(ed.vw / Theme.dpr, ed.vh / Theme.dpr));   // grabToImage multiplies by the window's pixel ratio: ask for the picture's own size
        }
    }

    Py { id: pyNext }
    Py { id: pyCopy }
    Py { id: pyMisc }
    component Py: Process {
        id: py
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: "no answer" }; }
                if (py.done) py.done(j);
            }
        }
        function call(args, cb) {
            py.done = cb;
            py.command = ["python3", ed.io()].concat(args);
            py.running = false;
            py.running = true;
        }
    }

    function save(asCopy) {
        if (!ed.changed) { ed.note = qsTr("Nothing to save yet. Draw something first."); return; }
        var go = function (p) {
            ed.renderTo(p, function (ok) {
                if (ok) { ed.outPath = p; ed.dirty = false; ed.note = qsTr("Saved %1").arg(p.replace(/^.*\//, "")); ed.saved(p); }
                else ed.note = qsTr("Could not write the picture.");
            });
        };
        if (ed.outPath !== "" && !asCopy) go(ed.outPath);
        else pyNext.call(["nextname", ed.path], function (j) { if (j.ok) go(j.path); else ed.note = j.error || qsTr("Could not name the picture."); });
    }
    // the file to hand on: the original when nothing was drawn, else a fresh render
    function withFile(tag, cb) {
        if (!ed.changed) { cb(ed.path); return; }
        var p = ed.tmpPath(tag + "-" + Date.now());
        ed.renderTo(p, function (ok) { if (ok) cb(p); else ed.note = qsTr("Could not render the picture."); });
    }
    function copyImage() {
        ed.withFile("copy", function (p) {
            pyCopy.call(["copy", p], function (j) { ed.note = j.ok ? qsTr("Copied to the clipboard") : (j.error || qsTr("Copy failed")); });
        });
    }
    function copyPath() {
        var p = ed.outPath !== "" ? ed.outPath : ed.path;
        pyMisc.call(["copytext", p], function (j) { ed.note = j.ok ? qsTr("Path copied") : (j.error || qsTr("Copy failed")); });
    }
    // "Copy text from picture": the original picture, optionally one region of it (the sheet reads it off the UI thread)
    function copyText(r) {
        var reg = "";
        if (r) reg = Math.round(r.x) + "," + Math.round(r.y) + " " + Math.round(r.w) + "x" + Math.round(r.h);
        else if (ed.crop) reg = Math.round(ed.crop.x) + "," + Math.round(ed.crop.y) + " " + Math.round(ed.crop.w) + "x" + Math.round(ed.crop.h);
        ocr.open(ed.path, reg);
    }
    function pinImage() { ed.withFile("pin", function (p) { ed.pinRequested(p); ed.note = qsTr("Pinned to the screen"); }); }
    function shareImage() {
        ed.withFile("share", function (p) {
            pyMisc.call(["share", p], function (j) { ed.note = j.ok ? qsTr("Copied to %1").arg(j.dir) : (j.error || qsTr("Share failed")); });
        });
    }
    function viewImage() {
        if (ed.changed && ed.outPath === "") { ed.note = qsTr("Save a copy first, then open it in the Viewer."); return; }
        ed.viewerRequested(ed.changed ? ed.outPath : ed.path);
    }

    function moreEntries() {
        var rows = [];
        rows.push({ label: qsTr("Save as a new copy"), icon: "dl", hint: "Ctrl+Shift+S", action: function () { ed.save(true); } });
        rows.push({ label: qsTr("Copy text from the picture"), icon: "shot-ocr", hint: "Ctrl+E", action: function () { ed.copyText(null); } });
        rows.push({ label: qsTr("Copy path"), icon: "clip", action: function () { ed.copyPath(); } });
        rows.push({ label: qsTr("Share to the quick-share folder"), icon: "share", action: function () { ed.shareImage(); } });
        rows.push({ label: qsTr("Open in Viewer"), icon: "img", action: function () { ed.viewImage(); } });
        rows.push({ label: qsTr("Show in Files"), icon: "folder", action: function () { ed.revealRequested(ed.outPath !== "" ? ed.outPath : ed.path); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Reset crop"), icon: "shot-crop", action: function () { ed.resetCrop(); } });
        rows.push({ label: qsTr("Clear all annotations"), icon: "trash", danger: true, confirm: true, why: "clears-the-drawing",
                    action: function () { ed.clearAll(); } });
        return rows;
    }
    function contextEntries() {
        var rows = [];
        if (ed.selItem) {
            rows.push({ label: qsTr("Duplicate"), icon: "layers", action: function () { ed.duplicateSel(); } });
            rows.push({ label: qsTr("Bring to front"), icon: "shot-front", action: function () { ed.toFront(); } });
            rows.push({ label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "undo-restores", action: function () { ed.deleteSel(); } });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Undo"), icon: "undo", hint: "Ctrl+Z", action: function () { ed.undo(); } });
        rows.push({ label: qsTr("Redo"), icon: "shot-redo", hint: "Ctrl+Shift+Z", action: function () { ed.redo(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Copy to clipboard"), icon: "copy", hint: "Ctrl+C", action: function () { ed.copyImage(); } });
        rows.push({ label: qsTr("Copy text from the picture"), icon: "shot-ocr", hint: "Ctrl+E", action: function () { ed.copyText(null); } });
        rows.push({ label: qsTr("Pin to screen"), icon: "shot-pin", action: function () { ed.pinImage(); } });
        return rows;
    }

    // ── keys ────────────────────────────────────────────────────────
    function onKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0, shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
        var k = ev.key;
        if (ctrl) {
            if (k === Qt.Key_Z) { if (shift) ed.redo(); else ed.undo(); return true; }
            if (k === Qt.Key_Y) { ed.redo(); return true; }
            if (k === Qt.Key_S) { ed.save(shift); return true; }
            if (k === Qt.Key_C) { ed.copyImage(); return true; }
            if (k === Qt.Key_D) { ed.duplicateSel(); return true; }
            if (k === Qt.Key_E) { ed.copyText(null); return true; }
            if (k === Qt.Key_0) { ed.zoomMode = "fit"; return true; }
            if (k === Qt.Key_1) { ed.zoomMode = "actual"; return true; }
            if (k === Qt.Key_Plus || k === Qt.Key_Equal) { ed.zoomBy(1.25); return true; }
            if (k === Qt.Key_Minus) { ed.zoomBy(0.8); return true; }
            return false;
        }
        if (k === Qt.Key_Escape) {
            if (ed.tool === "crop" && ed.cropDraft) { ed.cropDraft = ed.crop ? Doc.clone(ed.crop) : { x: 0, y: 0, w: ed.iw, h: ed.ih }; ed.tool = "select"; ed.cropDraft = null; }
            else if (ed.sel >= 0) ed.sel = -1;
            else if (ed.tool !== "select") ed.pickTool("select");
            else ed.requestClose();
            return true;
        }
        if (k === Qt.Key_Delete || k === Qt.Key_Backspace) { ed.deleteSel(); return true; }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ed.tool === "crop") { ed.applyCrop(); ed.pickTool("select"); return true; }
        var map = {}; map[Qt.Key_V] = "select"; map[Qt.Key_P] = "pen"; map[Qt.Key_H] = "hl"; map[Qt.Key_L] = "line";
        map[Qt.Key_A] = "arrow"; map[Qt.Key_R] = "rect"; map[Qt.Key_O] = "ellipse"; map[Qt.Key_N] = "step";
        map[Qt.Key_T] = "text"; map[Qt.Key_B] = "blur"; map[Qt.Key_X] = "pixel"; map[Qt.Key_C] = "crop"; map[Qt.Key_E] = "ocr";
        if (map[k] !== undefined) { ed.pickTool(map[k]); return true; }
        if (k === Qt.Key_BracketLeft) { ed.setWidthIdx(Math.max(0, ed.curWidthIdx - 1)); return true; }
        if (k === Qt.Key_BracketRight) { ed.setWidthIdx(Math.min(3, ed.curWidthIdx + 1)); return true; }
        if (k >= Qt.Key_1 && k <= Qt.Key_9 && k - Qt.Key_1 < Doc.PALETTE.length) { ed.setColor(Doc.PALETTE[k - Qt.Key_1].value); return true; }
        if (k === Qt.Key_0) { ed.setColor(Doc.PALETTE[9].value); return true; }
        if (k === Qt.Key_F) { ed.zoomMode = ed.zoomMode === "fit" ? "actual" : "fit"; return true; }
        return false;
    }

    readonly property var toolHints: ({
        "select": qsTr("Select — click a mark to move it, drag a handle to resize, Del removes it"),
        "pen": qsTr("Pen — drag to draw freehand"),
        "hl": qsTr("Highlighter — drag over text to mark it"),
        "line": qsTr("Line — drag; hold Shift for 15° steps"),
        "arrow": qsTr("Arrow — drag from the tail to the point; hold Shift for 15° steps"),
        "rect": qsTr("Rectangle — drag; hold Shift for a square"),
        "ellipse": qsTr("Ellipse — drag; hold Shift for a circle"),
        "step": qsTr("Step number — click to drop 1, 2, 3…"),
        "text": qsTr("Text — click, type, Enter to place (Shift+Enter for a new line)"),
        "blur": qsTr("Blur — drag over what to hide"),
        "pixel": qsTr("Pixelate — drag over what to hide"),
        "ocr": qsTr("Copy text — drag a box around the words to read them (Ctrl+E reads the whole picture)"),
        "crop": qsTr("Crop — drag a frame, then Enter or Apply")
    })

    // ══════════════════════════════════════════════════════════════
    // LAYOUT
    // ══════════════════════════════════════════════════════════════
    component ToolBtn: RoseFace { bare: Theme.mxBleed; SwaPlate {}
        small: true; hot: tbHov.hovered; pressed: tbTap.pressed; rimRest: 0
        id: tb
        property string glyph: ""
        property string tip: ""
        property string tool: ""
        
        property bool off: false
        signal tapped()
        implicitWidth: 34
        implicitHeight: Theme.instBtnH
        width: implicitWidth
        height: implicitHeight
        radius: Theme.r1
        opacity: tb.off ? 0.4 : 1
        color: tb.on ? Theme.soften(Theme.swaAccFill, 0.30)
             : Theme.soften(Theme.swaTextLabel, tbTap.pressed ? Theme.aFocus : tbHov.hovered ? Theme.aRim : 0)
        border.width: Theme.hair
        border.color: tb.on ? Theme.soften(Theme.swaAccFill, 0.9) : "transparent"
        SetGlyph { mx: Theme.mx
            anchors.centerIn: parent
            name: tb.glyph
            size: 16
            color: tb.on || tbHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
        }
        HoverHandler {
            id: tbHov
            enabled: !tb.off
            cursorShape: Qt.PointingHandCursor
            onHoveredChanged: ed.hint = hovered ? tb.tip : ""
        }
        TapHandler { id: tbTap; enabled: !tb.off; onTapped: tb.tapped() }
    }

    component Undoes: RowLayout {
        spacing: Theme.s2
        ToolBtn { glyph: "undo"; tip: qsTr("Undo   Ctrl+Z"); off: !ed.canUndo; onTapped: ed.undo() }
        ToolBtn { glyph: "shot-redo"; tip: qsTr("Redo   Ctrl+Shift+Z"); off: !ed.canRedo; onTapped: ed.redo() }
    }

    component Swatch: Item {
        id: sw
        property string value: "#ffffff"
        property bool on: false
        signal picked()
        implicitWidth: 24
        implicitHeight: 24
        width: 24
        height: 24
        Rectangle {
            anchors.centerIn: parent
            width: 16; height: 16; radius: 8
            color: sw.value
            border.width: Theme.hair
            border.color: Theme.mxBleed && Qt.color(sw.value).hslLightness > 0.2 ? "transparent" : Theme.soften(Theme.swaTextValue, 0.35)      // black ink on black glass needs its edge
        }
        Rectangle {
            anchors.centerIn: parent
            visible: sw.on || swHov.hovered
            width: 22; height: 22; radius: 11
            color: "transparent"
            border.width: sw.on ? 2 : Theme.hair
            border.color: sw.on ? Theme.swaAccInk : Theme.soften(Theme.swaTextValue, 0.5)
        }
        HoverHandler { id: swHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sw.picked() }
    }

    // a blurred or pixelated patch of the BASE picture, in document coordinates
    component Redact: Item {
        id: rd
        property var g: null
        property Item baseItem: null
        readonly property bool isBlur: rd.g !== null && rd.g.type === "blur"
        readonly property real amt: rd.g ? Math.max(4, rd.g.amount) : 8
        visible: rd.g !== null && rd.g.w > 1 && rd.g.h > 1
        x: rd.g ? rd.g.x : 0
        y: rd.g ? rd.g.y : 0
        width: rd.g ? rd.g.w : 0
        height: rd.g ? rd.g.h : 0
        clip: true

        Item {
            id: bh
            // The blur runs on a SMALLER copy of the picture (k times fewer pixels), then is scaled back up, so a
            // modest MultiEffect radius becomes a radius of ~k x 16 picture pixels: text under it is
            // unreadable, not merely soft.
            readonly property real k: Math.max(1, rd.amt / 14)
            readonly property real pad: rd.amt * 1.6
            visible: rd.isBlur
            x: -bh.pad
            y: -bh.pad
            width: rd.width + 2 * bh.pad
            height: rd.height + 2 * bh.pad
            Item {
                id: imgHost
                visible: false
                width: bh.width
                height: bh.height
                Image {
                    x: -(rd.x - bh.pad)
                    y: -(rd.y - bh.pad)
                    source: rd.baseItem ? rd.baseItem.source : ""
                    asynchronous: false
                    smooth: true
                    mipmap: true
                }
            }
            ShaderEffectSource {
                id: shrunk
                visible: false
                width: bh.width
                height: bh.height
                sourceItem: imgHost
                smooth: true
                textureSize: Qt.size(Math.max(2, Math.round(bh.width / bh.k)), Math.max(2, Math.round(bh.height / bh.k)))
            }
            MultiEffect {
                anchors.fill: parent
                source: shrunk
                visible: rd.isBlur && rd.visible
                blurEnabled: true
                blur: Math.min(1, rd.amt / 56)
                blurMax: 64
                autoPaddingEnabled: false
            }
        }
        ShaderEffectSource {
            visible: !rd.isBlur
            anchors.fill: parent
            sourceItem: rd.baseItem
            sourceRect: Qt.rect(rd.x, rd.y, Math.max(1, rd.width), Math.max(1, rd.height))
            textureSize: Qt.size(Math.max(1, Math.ceil(rd.width / rd.amt)), Math.max(1, Math.ceil(rd.height / rd.amt)))
            smooth: false
            live: true
        }
    }

    component TextMark: Item {
        id: tm
        property var g: null
        readonly property real padX: tm.g && tm.g.bg ? tm.g.size * 0.45 : 0
        readonly property real padY: tm.g && tm.g.bg ? tm.g.size * 0.25 : 0
        visible: tm.g !== null
        x: tm.g ? tm.g.x : 0
        y: tm.g ? tm.g.y : 0
        width: tm.g ? tm.g.w : 0
        height: tm.g ? tm.g.h : 0
        Rectangle {
            visible: tm.g !== null && tm.g.bg
            anchors.fill: parent
            radius: tm.g ? tm.g.size * 0.28 : 0
            color: tm.g ? tm.g.color : "transparent"
        }
        Text {
            x: tm.padX
            y: tm.padY
            textFormat: Text.PlainText
            text: tm.g ? tm.g.text : ""
            font.family: Theme.fUi
            font.weight: Font.Medium
            font.pixelSize: tm.g ? tm.g.size : 12
            color: tm.g ? (tm.g.bg ? Doc.contrast(tm.g.color) : tm.g.color) : "transparent"
            style: tm.g && tm.g.bg ? Text.Normal : Text.Outline
            styleColor: tm.g ? Doc.contrast(tm.g.color) : "transparent"
            renderType: Text.QtRendering
        }
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { if (ed.onKey(ev)) ev.accepted = true; }

        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s4

            // ── the toolbar: tools | history | actions ──────────────────
            AppBar {
                id: bar1
                readonly property bool compact: ed.width < 1000
                // T-0276: where the tools and the actions fill the row, undo and redo stand in the row under it (they lay over Crop and Copy text)
                readonly property bool full: ed.width < 1070

                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "shot-select"; tip: qsTr("Select   V"); on: ed.tool === "select"; onTapped: ed.pickTool("select") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "pen"; tip: ed.toolHints.pen + "   P"; on: ed.tool === "pen"; onTapped: ed.pickTool("pen") }
                    ToolBtn { glyph: "shot-highlight"; tip: ed.toolHints.hl + "   H"; on: ed.tool === "hl"; onTapped: ed.pickTool("hl") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "shot-line"; tip: ed.toolHints.line + "   L"; on: ed.tool === "line"; onTapped: ed.pickTool("line") }
                    ToolBtn { glyph: "shot-arrow"; tip: ed.toolHints.arrow + "   A"; on: ed.tool === "arrow"; onTapped: ed.pickTool("arrow") }
                    ToolBtn { glyph: "shot-rect"; tip: ed.toolHints.rect + "   R"; on: ed.tool === "rect"; onTapped: ed.pickTool("rect") }
                    ToolBtn { glyph: "shot-ellipse"; tip: ed.toolHints.ellipse + "   O"; on: ed.tool === "ellipse"; onTapped: ed.pickTool("ellipse") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "shot-step"; tip: ed.toolHints.step + "   N"; on: ed.tool === "step"; onTapped: ed.pickTool("step") }
                    ToolBtn { glyph: "type"; tip: ed.toolHints.text + "   T"; on: ed.tool === "text"; onTapped: ed.pickTool("text") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "drop"; tip: ed.toolHints.blur + "   B"; on: ed.tool === "blur"; onTapped: ed.pickTool("blur") }
                    ToolBtn { glyph: "grid"; tip: ed.toolHints.pixel + "   X"; on: ed.tool === "pixel"; onTapped: ed.pickTool("pixel") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "shot-crop"; tip: ed.toolHints.crop + "   C"; on: ed.tool === "crop"; onTapped: ed.pickTool("crop") }
                }
                AppDiv {}
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "shot-ocr"; tip: ed.toolHints.ocr + "   E"; on: ed.tool === "ocr"; onTapped: ed.pickTool("ocr") }
                }

                trailing: [
                    Undoes { visible: !bar1.full },
                    AppDiv { visible: !bar1.full },
                    RowLayout {
                        spacing: Theme.s2
                        ToolBtn { glyph: "copy"; tip: qsTr("Copy to clipboard   Ctrl+C"); visible: bar1.compact; onTapped: ed.copyImage() }
                        AppGhost { visible: !bar1.compact; text: qsTr("Copy"); icon: "copy"; ghost: true; onClicked: ed.copyImage() }
                        ToolBtn { glyph: "shot-ocr"; objectName: "ocrWhole"; tip: qsTr("Copy text from the whole picture   Ctrl+E"); onTapped: ed.copyText(null) }
                        ToolBtn { glyph: "shot-pin"; tip: qsTr("Pin to the screen"); onTapped: ed.pinImage() }
                        ToolBtn { glyph: "more"; tip: qsTr("More: save a copy, share, open in Viewer"); onTapped: Menu.openAtPointer(ed.moreEntries(), null, qsTr("Picture"), 0, 0) }
                    },
                    AppGhost {
                        text: bar1.compact ? "" : qsTr("Save")
                        icon: "dl"
                        primary: true
                        enabled: ed.changed
                        onClicked: ed.save(false)
                    }
                ]
            }

            // ── the option row: what the current tool or selection can set ──
            AppBar {
                minH: 48
                trailing: Undoes { visible: bar1.full }

                RowLayout {
                    id: colourRow
                    spacing: Theme.s1
                    visible: ed.optTool !== "crop" && ed.optTool !== "blur" && ed.optTool !== "pixel"
                    Repeater {
                        model: Doc.PALETTE
                        delegate: Swatch {
                            required property var modelData
                            value: modelData.value
                            on: String(ed.curColor).toLowerCase() === modelData.value.toLowerCase()
                            onPicked: ed.setColor(modelData.value)
                        }
                    }
                }
                AppDiv { visible: colourRow.visible }

                AppSeg {
                    visible: ["pen", "hl", "line", "arrow", "rect", "ellipse", "step"].indexOf(ed.optTool) >= 0
                    small: false
                    options: [{ value: 0, label: "S" }, { value: 1, label: "M" }, { value: 2, label: "L" }, { value: 3, label: "XL" }]
                    value: ed.curWidthIdx
                    onSelected: function (v) { ed.setWidthIdx(v); }
                }
                AppSeg {
                    visible: ed.optTool === "text"
                    options: [{ value: 0, label: "S" }, { value: 1, label: "M" }, { value: 2, label: "L" }, { value: 3, label: "XL" }]
                    value: ed.curSizeIdx
                    onSelected: function (v) { ed.setSizeIdx(v); }
                }
                AppSeg {
                    visible: ed.optTool === "blur"
                    options: [{ value: 0, label: qsTr("Soft") }, { value: 1, label: qsTr("Medium") }, { value: 2, label: qsTr("Strong") }]
                    value: ed.selItem && ed.selItem.type === "blur" ? ed.nearIdx(ed.blurAmts, ed.selItem.amount) : ed.blurIdx
                    onSelected: function (v) { ed.setBlurIdx(v); }
                }
                AppSeg {
                    visible: ed.optTool === "pixel"
                    options: [{ value: 0, label: qsTr("Fine") }, { value: 1, label: qsTr("Medium") }, { value: 2, label: qsTr("Coarse") }]
                    value: ed.selItem && ed.selItem.type === "pixel" ? ed.nearIdx(ed.pixSizes, ed.selItem.amount) : ed.pixIdx
                    onSelected: function (v) { ed.setPixIdx(v); }
                }
                AppSeg {
                    visible: ed.optTool === "rect" || ed.optTool === "ellipse" || ed.optTool === "text"
                    options: [{ value: false, label: ed.optTool === "text" ? qsTr("Plain") : qsTr("Outline") },
                              { value: true, label: ed.optTool === "text" ? qsTr("Label") : qsTr("Filled") }]
                    value: ed.curFill
                    onSelected: function (v) { ed.setFill(v); }
                }
                Text {
                    visible: ed.optTool === "blur" || ed.optTool === "pixel"
                    text: qsTr("Redactions use the picture's own pixels, so they cannot be peeled off.")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
                RowLayout {
                    visible: ed.optTool === "crop"
                    spacing: Theme.s4
                    Text {
                        text: ed.cropDraft ? qsTr("%1 × %2 px").arg(Math.round(ed.cropDraft.w)).arg(Math.round(ed.cropDraft.h)) : ""
                        color: Theme.swaTextValue
                        font.family: Theme.swaNum
                        font.pixelSize: Theme.tLabel
                        font.features: ({ "tnum": 1 })
                        renderType: Theme.textCrisp
                    }
                    AppGhost { text: qsTr("Apply"); icon: "check"; primary: true; onClicked: { ed.applyCrop(); ed.pickTool("select"); } }
                    AppGhost { text: qsTr("Reset"); ghost: true; onClicked: ed.resetCrop() }
                }
                RowLayout {
                    visible: ed.selItem !== null && ed.tool === "select"
                    spacing: Theme.s2
                    ToolBtn { glyph: "layers"; tip: qsTr("Duplicate   Ctrl+D"); onTapped: ed.duplicateSel() }
                    ToolBtn { glyph: "shot-front"; tip: qsTr("Bring to front"); onTapped: ed.toFront() }
                    ToolBtn { glyph: "trash"; tip: qsTr("Delete   Del"); onTapped: ed.deleteSel() }
                }

            }

            RowLayout {
              Layout.fillWidth: true
              Layout.fillHeight: true
              spacing: Theme.s4
            // ── the well ────────────────────────────────────────────────
            RoseFace {
                asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
                id: well
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.r2
                color: Theme.swaVoid
                border.width: Theme.hair
                border.color: Theme.soften(Theme.swaSeamInk, Theme.aRule)
                clip: true

                Flickable {
                    id: fl
                    anchors.fill: parent
                    anchors.margins: Theme.hair
                    clip: true
                    contentWidth: Math.max(width, Math.round(ed.vw * ed.zoom) + 2 * ed.wellPad)
                    contentHeight: Math.max(height, Math.round(ed.vh * ed.zoom) + 2 * ed.wellPad)
                    boundsBehavior: Flickable.StopAtBounds

                    Item {
                        width: fl.contentWidth
                        height: fl.contentHeight

                        Item {
                            id: frame
                            width: Math.round(ed.vw * ed.zoom)
                            height: Math.round(ed.vh * ed.zoom)
                            x: Math.round((parent.width - width) / 2)
                            y: Math.round((parent.height - height) / 2)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -Theme.hair
                                color: "transparent"
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.18)
                            }

                            Item {
                                id: view
                                width: ed.vw
                                height: ed.vh
                                scale: ed.zoom
                                transformOrigin: Item.TopLeft

                                // what is exported
                                Item {
                                    id: cropClip
                                    width: ed.vw
                                    height: ed.vh
                                    clip: true

                                    Item {
                                        id: doc
                                        x: -ed.cx
                                        y: -ed.cy
                                        width: ed.iw
                                        height: ed.ih

                                        Image {
                                            id: base
                                            anchors.fill: parent
                                            source: ed.path.length ? "file://" + ed.path : ""
                                            asynchronous: false
                                            mipmap: true
                                            smooth: true
                                            cache: false
                                            onStatusChanged: if (status === Image.Ready) { ed.iw = implicitWidth; ed.ih = implicitHeight; } else if (status === Image.Error) { ed.iw = 0; ed.ih = 0; }
                                        }
                                        Repeater {
                                            model: ed.redIdx
                                            delegate: Redact {
                                                id: rdd
                                                required property int modelData
                                                baseItem: base
                                                g: ed.geo(rdd.modelData, ed.rev)
                                            }
                                        }
                                        Redact { id: draftRedact; baseItem: base; g: ed.draft && (ed.draft.type === "blur" || ed.draft.type === "pixel") ? ed.draftGeo(ed.draftRev) : null }
                                        Canvas {
                                            id: ink
                                            anchors.fill: parent
                                            canvasSize: Qt.size(Math.max(1, ed.iw), Math.max(1, ed.ih))
                                            renderTarget: Canvas.Image
                                            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
                                            onPaint: {
                                                var ctx = getContext("2d");
                                                var list = [];
                                                for (var i = 0; i < ed.inkIdx.length; i++) list.push(ed.items[ed.inkIdx[i]]);
                                                Doc.paintAll(ctx, list, ed.draft, Math.max(1, ed.iw), Math.max(1, ed.ih), Theme.fUi);
                                            }
                                            Connections {
                                                target: ed
                                                function onRevChanged() { ink.requestPaint(); }
                                                function onDraftRevChanged() { ink.requestPaint(); }
                                                function onIwChanged() { ink.requestPaint(); }
                                            }
                                        }
                                        Repeater {
                                            model: ed.textIdx
                                            delegate: TextMark {
                                                id: tmk
                                                required property int modelData
                                                g: ed.textGeo(tmk.modelData, ed.rev)
                                                visible: g !== null && !(ed.textEditing && ed.editIdx === tmk.modelData)
                                            }
                                        }
                                    }
                                }

                                // never exported: selection, crop frame, caret
                                Item {
                                    id: overlay
                                    x: -ed.cx
                                    y: -ed.cy
                                    width: ed.iw
                                    height: ed.ih

                                    // selection outline + handles
                                    Item {
                                        id: selBox
                                        readonly property var b: ed.selItem && ed.rev >= 0 ? Doc.bbox(ed.selItem) : null
                                        visible: b !== null && ed.tool === "select" && !ed.textEditing
                                        x: b ? b.x : 0
                                        y: b ? b.y : 0
                                        width: b ? b.w : 0
                                        height: b ? b.h : 0
                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: -2 * ed.px1
                                            color: "transparent"
                                            border.width: ed.px1
                                            border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaAccInk) : Theme.swaAccInk
                                        }
                                    }
                                    Repeater {
                                        model: ed.selItem && ed.tool === "select" && ed.rev >= 0 ? Doc.handles(ed.selItem) : []
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: 9 * ed.px1
                                            height: 9 * ed.px1
                                            x: modelData.x - width / 2
                                            y: modelData.y - height / 2
                                            color: Theme.swaTextValue
                                            border.width: ed.px1
                                            border.color: Theme.mxBleed ? "transparent" : Theme.swaAccInk
                                        }
                                    }

                                    // crop
                                    Item {
                                        id: cropUi
                                        visible: ed.tool === "crop" && ed.cropDraft !== null
                                        anchors.fill: parent
                                        readonly property var d: ed.cropDraft ? ed.cropDraft : ({ x: 0, y: 0, w: 0, h: 0 })
                                        Rectangle { x: 0; y: 0; width: parent.width; height: cropUi.d.y; color: Theme.soften(Theme.swaVoid, 0.62) }
                                        Rectangle { x: 0; y: cropUi.d.y + cropUi.d.h; width: parent.width; height: Math.max(0, parent.height - y); color: Theme.soften(Theme.swaVoid, 0.62) }
                                        Rectangle { x: 0; y: cropUi.d.y; width: cropUi.d.x; height: cropUi.d.h; color: Theme.soften(Theme.swaVoid, 0.62) }
                                        Rectangle { x: cropUi.d.x + cropUi.d.w; y: cropUi.d.y; width: Math.max(0, parent.width - x); height: cropUi.d.h; color: Theme.soften(Theme.swaVoid, 0.62) }
                                        Rectangle {
                                            x: cropUi.d.x; y: cropUi.d.y; width: cropUi.d.w; height: cropUi.d.h
                                            color: "transparent"
                                            border.width: ed.px1
                                            border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaTextValue) : Theme.swaTextValue
                                        }
                                        // rule of thirds
                                        Repeater {
                                            model: 4
                                            delegate: Rectangle {
                                                required property int index
                                                readonly property bool vert: index < 2
                                                x: vert ? cropUi.d.x + cropUi.d.w * (index + 1) / 3 : cropUi.d.x
                                                y: vert ? cropUi.d.y : cropUi.d.y + cropUi.d.h * (index - 1) / 3
                                                width: vert ? ed.px1 : cropUi.d.w
                                                height: vert ? cropUi.d.h : ed.px1
                                                color: Theme.soften(Theme.swaTextValue, 0.35)
                                            }
                                        }
                                        Repeater {
                                            model: [[0, 0], [0.5, 0], [1, 0], [1, 0.5], [1, 1], [0.5, 1], [0, 1], [0, 0.5]]
                                            delegate: Rectangle {
                                                required property var modelData
                                                width: 10 * ed.px1
                                                height: 10 * ed.px1
                                                x: cropUi.d.x + cropUi.d.w * modelData[0] - width / 2
                                                y: cropUi.d.y + cropUi.d.h * modelData[1] - height / 2
                                                color: Theme.swaTextValue
                                                border.width: ed.px1
                                                border.color: Theme.mxBleed ? "transparent" : Theme.swaAccInk
                                            }
                                        }
                                    }

                                    // copy-text region
                                    Rectangle {
                                        visible: ed.ocrDraft !== null
                                        x: ed.ocrDraft ? ed.ocrDraft.x : 0; y: ed.ocrDraft ? ed.ocrDraft.y : 0
                                        width: ed.ocrDraft ? ed.ocrDraft.w : 0; height: ed.ocrDraft ? ed.ocrDraft.h : 0
                                        color: Theme.soften(Theme.swaWeave, 0.14)
                                        border.width: 2 * ed.px1
                                        border.color: Theme.mxBleed ? "transparent" : Theme.swaWeave
                                    }

                                    // caret box + editor
                                    Rectangle {
                                        visible: ed.textEditing
                                        x: ed.editX
                                        y: ed.editY
                                        width: Math.max(tedit.contentWidth, ed.editSize * 2) + 2 * tpadX
                                        height: tedit.contentHeight + 2 * tpadY
                                        readonly property real tpadX: ed.editBg ? ed.editSize * 0.45 : 0
                                        readonly property real tpadY: ed.editBg ? ed.editSize * 0.25 : 0
                                        radius: ed.editBg ? ed.editSize * 0.28 : 0
                                        color: ed.editBg ? ed.editColor : "transparent"
                                        border.width: ed.px1
                                        border.color: Theme.mxBleed ? "transparent" : Theme.swaAccInk
                                        TextEdit {
                                            id: tedit
                                            x: parent.tpadX
                                            y: parent.tpadY
                                            width: Math.max(contentWidth + 4, ed.editSize * 2)
                                            font.family: Theme.fUi
                                            font.weight: Font.Medium
                                            font.pixelSize: ed.editSize
                                            color: ed.editBg ? Doc.contrast(ed.editColor) : ed.editColor
                                            selectionColor: Theme.swaAccInk
                                            renderType: Text.QtRendering
                                            wrapMode: TextEdit.NoWrap
                                            Keys.onPressed: function (ev) {
                                                if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !(ev.modifiers & Qt.ShiftModifier)) {
                                                    ed.finishText(); ev.accepted = true;
                                                } else if (ev.key === Qt.Key_Escape) {
                                                    ed.cancelText(); ev.accepted = true;
                                                }
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: pointer
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: {
                                        if (ed.tool === "select") {
                                            var h = ed.hoverHandle;
                                            return h === "" ? Qt.ArrowCursor : h === "n" || h === "s" ? Qt.SizeVerCursor : h === "e" || h === "w" ? Qt.SizeHorCursor
                                                 : h === "nw" || h === "se" ? Qt.SizeFDiagCursor : h === "ne" || h === "sw" ? Qt.SizeBDiagCursor : Qt.CrossCursor;
                                        }
                                        if (ed.tool === "text") return Qt.IBeamCursor;
                                        if (ed.tool === "crop") {
                                            var c = ed.hoverHandle;
                                            return c === "n" || c === "s" ? Qt.SizeVerCursor : c === "e" || c === "w" ? Qt.SizeHorCursor
                                                 : c === "nw" || c === "se" ? Qt.SizeFDiagCursor : c === "ne" || c === "sw" ? Qt.SizeBDiagCursor : Qt.CrossCursor;
                                        }
                                        return Qt.CrossCursor;
                                    }
                                    onPressed: function (m) {
                                        if (m.button === Qt.RightButton) {
                                            var i = Doc.topHit(ed.items, m.x + ed.cx, m.y + ed.cy, 6 * ed.px1);
                                            if (i >= 0) ed.sel = i;
                                            Menu.openAtPointer(ed.contextEntries(), null, qsTr("Annotate"), 0, 0);
                                            return;
                                        }
                                        ed.pressAt(m.x, m.y, (m.modifiers & Qt.ShiftModifier) !== 0);
                                    }
                                    onPositionChanged: function (m) { ed.moveTo(m.x, m.y, (m.modifiers & Qt.ShiftModifier) !== 0); }
                                    onReleased: function (m) { if (m.button === Qt.LeftButton) ed.releaseAt(); }
                                    onDoubleClicked: function (m) {
                                        if (ed.tool !== "select") return;
                                        var i = Doc.topHit(ed.items, m.x + ed.cx, m.y + ed.cy, 4 * ed.px1);
                                        if (i >= 0 && ed.items[i].type === "text") { ed.sel = i; ed.tool = "text"; ed.beginText(0, 0, i); }
                                    }
                                }
                            }
                        }
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        acceptedModifiers: Qt.ControlModifier
                        property real acc: 0      // touchpad: one zoom step per wheel notch (120)
                        onWheel: function (e) { acc += e.angleDelta.y; if (Math.abs(acc) < 120) return; var up = acc > 0; acc = 0; ed.zoomBy(up ? 1.12 : 1 / 1.12); }
                    }
                }
                ScrollRail {
                    flick: fl
                    visible: fl.contentHeight > fl.height + 1
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                }

                BoardFrame { visible: !Theme.highContrast; anchors.fill: parent; pool: false }      // T-0218: the picture's place is a card of the Board (High contrast draws the well's own edge)
                SetEmpty {
                    visible: ed.iw === 0
                    anchors.fill: parent
                    error: base.status === Image.Error
                    icon: "img"
                    title: base.status === Image.Error ? qsTr("This picture cannot be shown") : qsTr("Nothing to annotate")
                    text: base.status === Image.Error ? qsTr("It is not there any more, or it cannot be read.") : qsTr("Pick a shot in Screenshot, or press Annotate.")
                }
            }

              // T-0266: the picture's facts and its marks
              Loader {
                active: ed.width >= 980
                visible: active
                Layout.fillHeight: true
                Layout.preferredWidth: Math.round(Math.max(232, Math.min(320, ed.width * 0.2)))
                sourceComponent: ShotEditSide {
                    doc: ed
                    there: base.status === Image.Ready && ed.iw > 0
                    seen: Qt.rect(ed.cx + Math.max(0, (fl.contentX - frame.x) / ed.zoom), ed.cy + Math.max(0, (fl.contentY - frame.y) / ed.zoom), Math.min(ed.vw, fl.width / ed.zoom), Math.min(ed.vh, fl.height / ed.zoom))
                }
              }
            }

            // ── the foot ────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.instBtnH
                spacing: Theme.s5
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: ed.note !== "" && ed.hint === "" ? ed.note : (ed.hint !== "" ? ed.hint : (ed.toolHints[ed.tool] || ""))
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Text {
                    text: (ed.crop ? qsTr("Crop %1 × %2").arg(ed.crop.w).arg(ed.crop.h) + "   ·   " : "")
                          + (ed.items.length === 1 ? qsTr("1 mark") : qsTr("%1 marks").arg(ed.items.length)) + "   ·   " + Math.round(ed.zoom * 100) + "%"
                    color: Theme.swaTextLabel
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tLabel
                    font.features: ({ "tnum": 1 })
                    renderType: Theme.textCrisp
                }
                RowLayout {
                    spacing: Theme.s2
                    ToolBtn { glyph: "minus"; tip: qsTr("Zoom out   Ctrl+−"); onTapped: ed.zoomBy(0.8) }
                    AppSeg {
                        options: [{ value: "fit", label: qsTr("Fit") }, { value: "actual", label: "100%" }]
                        value: ed.zoomMode === "custom" ? "" : ed.zoomMode
                        onSelected: function (v) { ed.zoomMode = v; }
                    }
                    ToolBtn { glyph: "plus"; tip: qsTr("Zoom in   Ctrl++"); onTapped: ed.zoomBy(1.25) }
                }
            }
        }

        OcrSheet { id: ocr; onClosed: keys.forceActiveFocus() }
        AppSheet {
            shown: ed.askDiscard
            title: qsTr("Close without saving?")
            body: qsTr("This picture has marks that are not saved.")
            primaryText: qsTr("Save a copy")
            secondaryText: qsTr("Discard")
            secondaryDanger: true
            onPrimary: { ed.askDiscard = false; ed.save(false); }
            onSecondary: ed.closeNow()
            onCancelled: ed.askDiscard = false
            onClosed: keys.forceActiveFocus()
        }
    }

    function draftGeo(r) {
        var d = ed.draft;
        if (!d) return null;
        var b = Doc.bbox(d);
        return { type: d.type, x: b.x, y: b.y, w: b.w, h: b.h, amount: d.amount || 0 };
    }
    function textGeo(i, r) {
        var it = ed.items[i];
        if (!it) return null;
        return { x: it.x, y: it.y, w: it.w, h: it.h, text: it.text, size: it.size, color: it.color, bg: it.bg === true };
    }
}
