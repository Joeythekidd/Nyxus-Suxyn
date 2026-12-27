import QtQuick
import "ShotDoc.js" as Doc
import "SetIcons.js" as SetIcons
import "PhotoEditMath.js" as M

// The Viewer's edit session: everything a person has changed about the picture on screen and not yet
// saved. One object, shared by the edit panel, the crop overlay and the preview, so they can never
// disagree. Nothing here touches a file; ViewerEdit.qml's Save sends `ops()` to viewer-io.py `edit`,
// which writes a NEW picture beside the original unless the person asked to replace it.
//
// Geometry is in the order the saved file is made: flip, turns (the Viewer's own rot / flip, kept on
// the window because they persist per picture), straighten by `angle`, crop, then the adjustments.
// `crop*` are fractions (0..1) of the STRAIGHTENED picture, so they do not depend on its pixel size.
QtObject {
    id: ed

    // ── geometry ──
    property real angle: 0                 // degrees, -45..45, positive = clockwise
    property real cropX: 0
    property real cropY: 0
    property real cropW: 1
    property real cropH: 1
    property string ratio: "free"          // free | orig | 1:1 | 4:3 | 3:2 | 16:9 | 5:4
    property bool portrait: false          // the ratio read the other way up (3:4, 9:16 ...)

    // ── adjustments, each -1..1 (0 = untouched) ──
    property real bright: 0
    property real contrast: 0
    property real sat: 0
    property real warm: 0
    property real expo: 0                  // exposure: x 2^(1.5 e), so -1..1 is -1.5..+1.5 stops
    property real hi: 0                    // highlights
    property real sh: 0                    // shadows
    property real vig: 0                   // vignette 0..1, over the crop
    property string filter: "none"         // none | vivid | fade | cool | noir | mono | sepia
    property real whites: 0                // the bright end up or down (+0.3 w v^3)
    property real blacks: 0                // the dark end up or down (+0.3 b (1-v)^3)
    property real vib: 0                   // vibrance: saturation, less the more colour there already is
    property real tint: 0                  // green (-) to magenta (+)
    // the tone curve: points a person drags, for all three channels ("m") and each one (PhotoEditMath.js). Replaced
    // whole on every change, so everything bound to it follows.
    property var curve: M.identity()
    readonly property bool curved: !M.isIdentity(ed.curve)
    readonly property var curveKnots: M.knots(ed.curve)      // what the shader and the saved file read
    // each colour by itself: eight colours (M.COLOURS), each -1..1
    property var hslH: M.zeros()           // hue turn (x 30 degrees)
    property var hslS: M.zeros()           // strength
    property var hslL: M.zeros()           // lightness
    property bool bw: false                // black and white ...
    property var bwMix: M.zeros()          // ... and how light each colour comes out in it
    // split toning: a hue (0..360) and a strength (0..1) for the shadows and for the highlights; balance -1..1
    property real splitSH: 220
    property real splitSS: 0
    property real splitHH: 40
    property real splitHS: 0
    property real splitBal: 0
    function setAt(name, i, v) { ed[name] = M.withAt(ed[name], i, v); }
    // every number the picture's light and colour depend on, as one text (the histogram counts again when it changes)
    readonly property string toneSig: JSON.stringify([ed.bright, ed.contrast, ed.sat, ed.warm, ed.expo, ed.hi, ed.sh, ed.filter, ed.whites, ed.blacks,
        ed.vib, ed.tint, ed.curveKnots, ed.hslH, ed.hslS, ed.hslL, ed.bw, ed.bwMix, ed.splitSH, ed.splitSS, ed.splitHH, ed.splitHS, ed.splitBal])
    readonly property bool hslSet: M.anySet(ed.hslH) || M.anySet(ed.hslS) || M.anySet(ed.hslL)
    readonly property bool splitSet: ed.splitSS > 0 || ed.splitHS > 0

    // ── what is looked at, not what is saved ──
    property bool clipShow: false          // burnt-out and crushed places painted on the picture
    property bool pickWb: false            // the next press on the picture names something grey
    property int colourSel: 0              // the colour the "each colour" sliders are about
    property string curveChan: "m"
    property var histo: null               // the picture as it stands now: { r, g, b, l: [64], low, high } (PhotoEditScope)

    // ── the picture itself (set by the window): the upright file's own size, in pixels ──
    property real iw: 0
    property real ih: 0
    // one "point" of markup: widths and text sizes are multiples of it, so a mark looks the same on a small
    // picture and on a 24 MP one
    readonly property real unit: Math.max(0.5, Math.max(ed.iw, ed.ih) / 1280)

    // ── the panel's sections, one open at a time: crop | light | colour | filters | markup. The stage follows it:
    //    the crop frame takes the pointer only in Crop, the markup only in Markup. `more` remembers, per section,
    //    that its second row of controls was opened (it stays open while this picture is edited).
    property string page: "crop"
    property var more: ({})
    function showMore(section) { var m = {}; for (var k in ed.more) m[k] = ed.more[k]; m[section] = true; ed.more = m; }
    readonly property bool lightChanged: ed.bright !== 0 || ed.contrast !== 0 || ed.expo !== 0 || ed.hi !== 0 || ed.sh !== 0
                                         || ed.whites !== 0 || ed.blacks !== 0 || ed.curved
    readonly property bool colourChanged: ed.sat !== 0 || ed.warm !== 0 || ed.vib !== 0 || ed.tint !== 0 || ed.hslSet || ed.bw || ed.splitSet
    // ── Detail (PhotoEditCore.detail: made by the helper, for the preview, the loupe and the saved file alike) ──
    property real sharp: 0                 // 0..1
    property real clarity: 0               // -1..1
    property real texture: 0               // -1..1
    property real dehaze: 0                // -1..1 (below 0 puts haze on)
    property real noise: 0                 // 0..1
    property real cnoise: 0                // 0..1, colour noise on top of what Noise already takes
    property real grain: 0                 // 0..1
    property real gsize: 0.3               // 0..1, how coarse the grain is
    readonly property bool detailChanged: ed.sharp !== 0 || ed.clarity !== 0 || ed.texture !== 0 || ed.dehaze !== 0 || ed.noise !== 0
                                          || ed.cnoise !== 0 || ed.grain !== 0
    function detailOps() {
        var o = {};
        var k = ["sharp", "clarity", "texture", "dehaze", "noise", "cnoise", "grain"];
        for (var i = 0; i < k.length; i++) if (ed[k[i]] !== 0) o[k[i]] = ed[k[i]];
        if (ed.grain !== 0) o.gsize = ed.gsize;
        return o;
    }
    readonly property string detailSig: JSON.stringify(ed.detailOps())
    // view state: where the 100 % loupe looks (fractions of the upright picture), and whether the helper is at work
    property real loupeX: 0.5
    property real loupeY: 0.5
    property bool detailBusy: false
    function resetDetail() { ed.sharp = 0; ed.clarity = 0; ed.texture = 0; ed.dehaze = 0; ed.noise = 0; ed.cnoise = 0; ed.grain = 0; ed.gsize = 0.3; }
    readonly property bool filtersChanged: ed.filter !== "none" || ed.vig !== 0
    // ── Crop, complete: perspective (after the straighten), and the finish (after light and colour) ──
    property real persV: 0                 // -1..1: upright lines brought together at the bottom / the top
    property real persH: 0                 // -1..1: the same sideways
    property real border: 0                // 0..1: a mat round the picture
    property real corners: 0               // 0..1: rounded corners
    property string canvas: "none"         // none | 1:1 | 4:5 | 16:9 | 9:16: a canvas of that shape round the picture
    property string fill: "#ffffff"        // what the mat and the canvas are made of: a colour, or "blur"
    property real pct: 100                 // the saved size in percent (5..200); `resize` (a long edge in px) goes first
    // ── retouch: brush strokes in the decoded picture's own pixels, laid in before everything else. One stroke is
    // one step { t: heal | clone | redeye | skin | eyes | teeth, pts: [x, y ...], r, s, src } (PhotoEditCore.retouch) ──
    property var retouch: []
    readonly property bool retouched: ed.retouch.length > 0
    property string rtTool: "heal"
    property real rtSize: 0.02          // the brush's radius, a share of the picture's long side
    property real rtFace: 0.5           // how strong the skin, eyes and teeth brushes are (natural as they come)
    property real rtClone: 1.0          // how solid the clone brush lays its copy
    property var rtSrc: []              // where the clone brush copies from (picture px); [] = not said yet
    function addRetouch(st) { ed.retouch = ed.retouch.concat([st]); }
    function clearRetouch() { ed.retouch = []; ed.rtSrc = []; }
    // a photographed page: its four corners (shares of the frame: top-left, top-right, bottom-right, bottom-left) and
    // the rectangle they are brought onto; [] = none. `quadDraft` is what the handles hold while they are placed.
    property var quad: []
    property var quadTo: []
    property bool quadEdit: false
    property var quadDraft: [0.12, 0.12, 0.88, 0.12, 0.88, 0.88, 0.12, 0.88]
    readonly property bool paged: ed.quad.length === 8 && ed.quadTo.length === 4
    function moveQuad(i, x, y) { var q = ed.quadDraft.slice(); q[2 * i] = x; q[2 * i + 1] = y; ed.quadDraft = q; }
    // the page is straightened: its corners go onto a rectangle of the page's own shape, and the crop is that rectangle
    function applyQuad(frameAspect) {
        var to = M.quadRect(ed.quadDraft, frameAspect);
        ed.persV = 0; ed.persH = 0;
        ed.quad = ed.quadDraft.slice(); ed.quadTo = to;
        ed.ratio = "free"; ed.portrait = false;
        ed.cropX = to[0]; ed.cropY = to[1]; ed.cropW = to[2]; ed.cropH = to[3];
        ed.quadEdit = false;
    }
    function clearQuad() { if (ed.paged) { ed.quad = []; ed.quadTo = []; ed.resetCrop(); } ed.quadEdit = false; }
    readonly property bool finishChanged: ed.border !== 0 || ed.corners !== 0 || ed.canvas !== "none"
    readonly property bool sizeChanged: ed.resize > 0 || ed.pct !== 100
    readonly property bool cropChanged: ed.cropped || ed.straightened || ed.persV !== 0 || ed.persH !== 0 || ed.paged || ed.finishChanged || ed.sizeChanged
    function resetFinish() { ed.border = 0; ed.corners = 0; ed.canvas = "none"; ed.fill = "#ffffff"; }
    function sectionChanged(s) {
        return s === "crop" ? ed.cropChanged : s === "light" ? ed.lightChanged : s === "colour" ? ed.colourChanged
             : s === "filters" ? ed.filtersChanged : s === "markup" ? ed.marked : s === "detail" ? ed.detailChanged : s === "retouch" ? ed.retouched : false;
    }
    // a section goes back by itself (the window's turn and mirror are its own: the Crop section's reset asks it)
    signal resetTurn()
    function resetSection(s) {
        if (s === "crop") { ed.angle = 0; ed.resetCrop(); ed.resetTurn(); ed.persV = 0; ed.persH = 0; ed.quad = []; ed.quadTo = []; ed.quadEdit = false; ed.resetFinish(); ed.resize = 0; ed.pct = 100; }
        else if (s === "light") { ed.bright = 0; ed.contrast = 0; ed.expo = 0; ed.hi = 0; ed.sh = 0; ed.whites = 0; ed.blacks = 0; ed.curve = M.identity(); }
        else if (s === "colour") ed.resetColour();
        else if (s === "filters") { ed.filter = "none"; ed.vig = 0; }
        else if (s === "detail") ed.resetDetail();
        else if (s === "markup") ed.clearMarks();
        else if (s === "retouch") ed.clearRetouch();
    }

    // ── markup: a ShotDoc document in the upright picture's own pixels, so it turns, mirrors, straightens and
    //    crops WITH the picture. `marks` is the live document (changed in place while something is dragged, with
    //    markRev bumped so the stage repaints); marksJson is its settled text, which is what undo, redo, "has
    //    anything changed" and the save read. commitMarks() settles it.
    property var marks: []
    property string marksJson: "[]"
    property int markRev: 0
    property int sel: -1
    property string markTool: "ink"        // select | ink | marker | line | arrow | rect | ellipse | text | hide | step | stamp
    property string markStamp: "check"      // the sign the Stamp tool puts down
    readonly property var stampNames: ["check", "x", "star", "heart", "warn", "info", "help", "bolt", "lock", "eye", "bell", "clock", "home", "user", "globe", "cam"]
    function stampSvg(name, colour) {
        return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + colour
             + '" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + SetIcons.glyphSvg(name, colour, 0.45) + '</svg>';
    }
    function nextStep() { return Doc.nextStep(ed.marks); }
    property color markInk: Doc.PALETTE[0].value
    property int markWidth: 1               // index into markWidths
    property int markSize: 1                // index into markSizes
    property bool markFill: false
    property bool markPlate: false
    readonly property var markWidths: [4, 7, 11, 18]
    readonly property var markSizes: [22, 34, 52, 80]
    readonly property var selItem: (ed.markRev >= 0 && ed.sel >= 0 && ed.sel < ed.marks.length) ? ed.marks[ed.sel] : null
    readonly property bool marked: ed.marksJson !== "[]"
    function commitMarks() { ed.marksJson = JSON.stringify(ed.marks); ed.markRev++; }
    function addMark(it) { ed.marks.push(it); ed.sel = Doc.isFit(it.type) ? -1 : ed.marks.length - 1; ed.commitMarks(); }
    function deleteSel() { if (ed.sel < 0) return false; ed.marks.splice(ed.sel, 1); ed.sel = -1; ed.commitMarks(); return true; }
    function duplicateSel() {
        if (!ed.selItem) return false;
        var c = Doc.clone(ed.selItem);
        Doc.moveBy(c, 14 * ed.unit, 14 * ed.unit);
        ed.marks.push(c); ed.sel = ed.marks.length - 1; ed.commitMarks();
        return true;
    }
    function backSel() {
        if (!ed.selItem || ed.sel === 0) return false;
        ed.marks.unshift(ed.marks.splice(ed.sel, 1)[0]); ed.sel = 0; ed.commitMarks();
        return true;
    }
    // line the selected mark up with the picture: h "l" | "c" | "r" | "", v "t" | "m" | "b" | ""
    function alignSel(h, v) {
        var it = ed.selItem;
        if (!it) return false;
        var b = Doc.bbox(it), pad = 24 * ed.unit, dx = 0, dy = 0;
        if (h === "l") dx = pad - b.x; else if (h === "c") dx = ed.iw / 2 - (b.x + b.w / 2); else if (h === "r") dx = ed.iw - pad - (b.x + b.w);
        if (v === "t") dy = pad - b.y; else if (v === "m") dy = ed.ih / 2 - (b.y + b.h / 2); else if (v === "b") dy = ed.ih - pad - (b.y + b.h);
        Doc.moveBy(it, dx, dy); ed.commitMarks();
        return true;
    }
    function frontSel() {
        if (!ed.selItem || ed.sel === ed.marks.length - 1) return false;
        ed.marks.push(ed.marks.splice(ed.sel, 1)[0]); ed.sel = ed.marks.length - 1; ed.commitMarks();
        return true;
    }
    function nudgeSel(dx, dy) { if (!ed.selItem) return false; Doc.moveBy(ed.selItem, dx, dy); ed.commitMarks(); return true; }
    function clearMarks() { ed.marks = []; ed.sel = -1; ed.commitMarks(); }
    // the options row shows the selected mark's own colour and width, and changing them changes that mark
    readonly property color curInk: ed.selItem && ed.selItem.color ? ed.selItem.color : ed.markInk
    function nearIdx(list, v) { var b = 0; for (var i = 1; i < list.length; i++) if (Math.abs(list[i] - v) < Math.abs(list[b] - v)) b = i; return b; }
    readonly property int curWidth: ed.selItem && ed.selItem.w !== undefined && ed.selItem.type !== "text" ? ed.nearIdx(ed.markWidths, ed.selItem.w / ed.unit) : ed.markWidth
    readonly property int curSize: ed.selItem && ed.selItem.type === "text" ? ed.nearIdx(ed.markSizes, ed.selItem.size / ed.unit) : ed.markSize
    readonly property bool curFill: ed.selItem && (ed.selItem.type === "rect" || ed.selItem.type === "ellipse") ? ed.selItem.fill === true : ed.markFill
    readonly property bool curPlate: ed.selItem && ed.selItem.type === "text" ? ed.selItem.plate === true : ed.markPlate
    // what the options are about: the selected mark's kind, else the tool in hand
    readonly property string optKind: ed.selItem ? ed.selItem.type : ed.markTool
    // Hide: blocks (each the mean of what it covers), or one solid cover
    property bool hideSolid: false
    readonly property bool hideSolidNow: ed.markRev >= 0 && ed.selItem && ed.selItem.type === "hide" ? ed.selItem.solid === true : ed.hideSolid
    function setHideSolid(v) {
        ed.hideSolid = v;
        var it = ed.selItem;
        if (it && it.type === "hide" && (it.solid === true) !== v) {
            if (v) it.solid = true; else delete it.solid;
            ed.commitMarks();
        }
    }
    function setInk(c) {
        ed.markInk = c;
        var it = ed.selItem;
        if (it && it.color !== undefined) {
            it.color = String(c);
            if (it.type === "stamp") it.svg = ed.stampSvg(it.name, it.color);
            ed.commitMarks();
        }
    }
    function setWidth(i) {
        ed.markWidth = i;
        var it = ed.selItem;
        if (!it) return;
        var w = ed.markWidths[i] * ed.unit;
        if (Doc.isFit(it.type)) {
            // fitted ink keeps its shape: every point's width by the same factor (b = the width it was drawn at)
            var f = w / (it.b || w);
            for (var j = 2; j < it.s.length; j += 3) it.s[j] = Math.round(it.s[j] * f * 10) / 10;
            it.b = w;
        } else if (it.type === "step") { it.w = w; it.r = (11 + ed.markWidths[i] * 1.6) * ed.unit; }
        else if (it.w !== undefined && it.type !== "text") it.w = w;
        else return;
        ed.commitMarks();
    }
    signal remeasure(int index)             // a text mark changed size: the stage measures it again
    function setSize(i) {
        ed.markSize = i;
        if (ed.selItem && ed.selItem.type === "text") { ed.selItem.size = Math.round(ed.markSizes[i] * ed.unit); ed.remeasure(ed.sel); ed.commitMarks(); }
    }
    function setFill(v) {
        ed.markFill = v;
        if (ed.selItem && (ed.selItem.type === "rect" || ed.selItem.type === "ellipse")) { ed.selItem.fill = v; ed.commitMarks(); }
    }
    function setPlate(v) {
        ed.markPlate = v;
        if (ed.selItem && ed.selItem.type === "text") { ed.selItem.plate = v; ed.remeasure(ed.sel); ed.commitMarks(); }
    }
    function pickMarkTool(t) { ed.markTool = t; if (t !== "select") ed.sel = -1; }

    // ── how to save ──
    property string format: "same"         // same | jpg | png | webp | tif
    property int quality: 92
    property int resize: 0                 // long edge in px, 0 = keep

    readonly property bool cropped: ed.cropW < 0.9995 || ed.cropH < 0.9995 || ed.cropX > 0.0005 || ed.cropY > 0.0005
    readonly property bool straightened: Math.abs(ed.angle) > 0.001
    readonly property bool toned: ed.lightChanged || ed.colourChanged || ed.filter !== "none"
    readonly property bool adjusted: ed.toned || ed.vig !== 0
    readonly property bool changed: ed.cropChanged || ed.adjusted || ed.marked || ed.detailChanged || ed.retouched
    // 1.0 = full strength; the shader's `filt` uniform
    readonly property real filterCode: ({ none: 0, mono: 1, sepia: 2, vivid: 3, fade: 4, cool: 5, noir: 6 })[ed.filter] || 0

    // numeric ratio (width / height) or 0 for free; `origAspect` is the straightened frame's own w / h
    function ratioValue(origAspect) {
        var r = 0;
        switch (ed.ratio) {
        case "orig": r = origAspect; break;
        case "1:1": r = 1; break;
        case "4:3": r = 4 / 3; break;
        case "3:2": r = 3 / 2; break;
        case "16:9": r = 16 / 9; break;
        case "5:4": r = 5 / 4; break;
        default: return 0;
        }
        if (ed.ratio !== "orig" && ed.ratio !== "1:1" && ed.portrait) r = 1 / r;
        return r;
    }

    // largest rectangle of aspect `r` (px w / h) that fits the straightened frame (`fa` = frame w / h),
    // centred on the current crop centre and kept inside the frame
    function fitRatio(r, fa) {
        if (r <= 0) return;
        var cx = ed.cropX + ed.cropW / 2, cy = ed.cropY + ed.cropH / 2;
        // sizes in frame fractions: w_frac * fa / h_frac = r
        var w = 1, h = fa / r;
        if (h > 1) { h = 1; w = r / fa; }
        // keep the same visual size as the existing crop where it is smaller than the frame
        var scale = Math.min(1, Math.max(0.05, Math.sqrt((ed.cropW * ed.cropH) / (w * h))));
        w *= scale; h *= scale;
        ed.cropW = w; ed.cropH = h;
        ed.cropX = Math.max(0, Math.min(1 - w, cx - w / 2));
        ed.cropY = Math.max(0, Math.min(1 - h, cy - h / 2));
    }

    function resetCrop() { ed.cropX = 0; ed.cropY = 0; ed.cropW = 1; ed.cropH = 1; ed.ratio = "free"; ed.portrait = false; }
    function resetColour() {
        ed.sat = 0; ed.warm = 0; ed.vib = 0; ed.tint = 0; ed.hslH = M.zeros(); ed.hslS = M.zeros(); ed.hslL = M.zeros();
        ed.bw = false; ed.bwMix = M.zeros(); ed.splitSH = 220; ed.splitSS = 0; ed.splitHH = 40; ed.splitHS = 0; ed.splitBal = 0; ed.pickWb = false;
    }
    function resetAdjust() {
        ed.bright = 0; ed.contrast = 0; ed.expo = 0; ed.hi = 0; ed.sh = 0; ed.vig = 0; ed.filter = "none";
        ed.whites = 0; ed.blacks = 0; ed.curve = M.identity(); ed.resetColour();
    }
    // Auto: from the picture's histogram (viewer-io.py hist: mean 0..255, clipLow / clipHigh in %), a gentle
    // exposure toward a mid mean, shadows lifted when the low end is crushed, highlights pulled when clipped
    // (hist.mean is 0..1, clipLow / clipHigh are fractions of the pixels)
    function auto(hist) {
        if (!hist || hist.mean === undefined) return false;
        var m = hist.mean;
        ed.expo = Math.max(-0.6, Math.min(0.6, Math.log(0.46 / Math.max(0.05, m)) / Math.LN2 / 1.5 * 0.7));
        ed.sh = (hist.clipLow || 0) > 0.015 ? 0.25 : 0.1;
        ed.hi = (hist.clipHigh || 0) > 0.015 ? -0.3 : -0.1;
        ed.contrast = 0.08;
        ed.sat = 0.12;
        return true;
    }
    function reset() {
        ed.angle = 0; ed.resetCrop(); ed.resetAdjust(); ed.format = "same"; ed.quality = 92; ed.resize = 0;
        ed.resetDetail(); ed.loupeX = 0.5; ed.loupeY = 0.5;
        ed.persV = 0; ed.persH = 0; ed.resetFinish(); ed.pct = 100; ed.quad = []; ed.quadTo = []; ed.quadEdit = false;
        ed.quadDraft = [0.12, 0.12, 0.88, 0.12, 0.88, 0.88, 0.12, 0.88];
        ed.marks = []; ed.marksJson = "[]"; ed.sel = -1; ed.markRev++; ed.page = "crop"; ed.more = ({});
        ed.clipShow = false; ed.pickWb = false; ed.colourSel = 0; ed.curveChan = "m";
        ed.retouch = []; ed.rtSrc = []; ed.rtTool = "heal"; ed.rtSize = 0.02; ed.rtFace = 0.5; ed.rtClone = 1.0;
    }

    // what viewer-io.py `edit` is told; `rot` / `flip` come from the window
    function ops(rot, flip) {
        var o = { flip: flip || "", rot: rot || 0, angle: ed.angle,
                  bright: ed.bright, contrast: ed.contrast, sat: ed.sat, warm: ed.warm, filter: ed.filter,
                  expo: ed.expo, hi: ed.hi, sh: ed.sh, vig: ed.vig,
                  format: ed.format, quality: ed.quality, resize: ed.resize };
        if (ed.cropped) o.crop = [ed.cropX, ed.cropY, ed.cropW, ed.cropH];
        // the rest of Light and Colour is told only where it is used: a file saved without it is made as before
        if (ed.whites !== 0) o.whites = ed.whites;
        if (ed.blacks !== 0) o.blacks = ed.blacks;
        if (ed.vib !== 0) o.vib = ed.vib;
        if (ed.tint !== 0) o.tint = ed.tint;
        if (ed.curved) o.curve = ed.curveKnots;
        if (ed.hslSet) o.hsl = { h: ed.hslH, s: ed.hslS, l: ed.hslL };
        if (ed.bw) o.bw = { mix: ed.bwMix };
        if (ed.splitSet) o.split = [ed.splitSH, ed.splitSS, ed.splitHH, ed.splitHS, ed.splitBal];
        if (ed.marked) { o.marks = JSON.parse(ed.marksJson); o.iw = ed.iw; o.ih = ed.ih; o.font = Theme.fUi; }
        var d = ed.detailOps();
        for (var k in d) o[k] = d[k];
        if (ed.persV !== 0) o.persV = ed.persV;
        if (ed.persH !== 0) o.persH = ed.persH;
        if (ed.paged) { o.quad = ed.quad; o.quadTo = ed.quadTo; }
        if (ed.finishChanged) { o.border = ed.border; o.corners = ed.corners; o.canvas = ed.canvas; o.fill = ed.fill; }
        if (ed.pct !== 100) o.pct = ed.pct;
        if (ed.retouched) o.retouch = ed.retouch;
        return o;
    }

    // ── undo / redo: the whole session as one plain object (the window adds its turn / mirror) ──
    function snapshot(rot, flip) {
        return { angle: ed.angle, cropX: ed.cropX, cropY: ed.cropY, cropW: ed.cropW, cropH: ed.cropH,
                 ratio: ed.ratio, portrait: ed.portrait, bright: ed.bright, contrast: ed.contrast, sat: ed.sat,
                 warm: ed.warm, expo: ed.expo, hi: ed.hi, sh: ed.sh, vig: ed.vig, filter: ed.filter,
                 format: ed.format, quality: ed.quality, resize: ed.resize, rot: rot || 0, flip: flip || "",
                 marks: ed.marksJson, whites: ed.whites, blacks: ed.blacks, vib: ed.vib, tint: ed.tint, curve: JSON.stringify(ed.curve),
                 hslH: ed.hslH, hslS: ed.hslS, hslL: ed.hslL, bw: ed.bw, bwMix: ed.bwMix,
                 splitSH: ed.splitSH, splitSS: ed.splitSS, splitHH: ed.splitHH, splitHS: ed.splitHS, splitBal: ed.splitBal,
                 sharp: ed.sharp, clarity: ed.clarity, texture: ed.texture, dehaze: ed.dehaze, noise: ed.noise, cnoise: ed.cnoise,
                 grain: ed.grain, gsize: ed.gsize, persV: ed.persV, persH: ed.persH, border: ed.border, corners: ed.corners,
                 canvas: ed.canvas, fill: ed.fill, pct: ed.pct, quad: JSON.stringify(ed.quad), quadTo: JSON.stringify(ed.quadTo),
                 retouch: JSON.stringify(ed.retouch) };
    }
    function restore(o) {
        var k = ["angle", "cropX", "cropY", "cropW", "cropH", "ratio", "portrait", "bright", "contrast", "sat",
                 "warm", "expo", "hi", "sh", "vig", "filter", "format", "quality", "resize", "whites", "blacks", "vib", "tint",
                 "bw", "splitSH", "splitSS", "splitHH", "splitHS", "splitBal",
                 "sharp", "clarity", "texture", "dehaze", "noise", "cnoise", "grain", "gsize",
                 "persV", "persH", "border", "corners", "canvas", "fill", "pct"];
        for (var i = 0; i < k.length; i++) if (o[k[i]] !== undefined) ed[k[i]] = o[k[i]];
        var lists = ["hslH", "hslS", "hslL", "bwMix"];
        for (var j = 0; j < lists.length; j++) {
            var a = o[lists[j]] instanceof Array && o[lists[j]].length === 8 ? o[lists[j]] : M.zeros();
            if (JSON.stringify(a) !== JSON.stringify(ed[lists[j]])) ed[lists[j]] = a.slice();
        }
        var rj = o.retouch !== undefined ? o.retouch : "[]";
        if (rj !== JSON.stringify(ed.retouch)) ed.retouch = JSON.parse(rj);
        var qd = o.quad !== undefined ? o.quad : "[]", qt = o.quadTo !== undefined ? o.quadTo : "[]";
        if (qd !== JSON.stringify(ed.quad)) ed.quad = JSON.parse(qd);
        if (qt !== JSON.stringify(ed.quadTo)) ed.quadTo = JSON.parse(qt);
        var cv = o.curve !== undefined ? o.curve : JSON.stringify(M.identity());
        if (cv !== JSON.stringify(ed.curve)) ed.curve = JSON.parse(cv);
        var m = o.marks !== undefined ? o.marks : "[]";
        if (m !== ed.marksJson) { ed.marks = JSON.parse(m); ed.marksJson = m; ed.sel = -1; ed.markRev++; }
    }
}
