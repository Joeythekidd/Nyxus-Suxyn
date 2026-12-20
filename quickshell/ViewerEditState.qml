import QtQuick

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

    // ── how to save ──
    property string format: "same"         // same | jpg | png | webp | tif
    property int quality: 92
    property int resize: 0                 // long edge in px, 0 = keep

    readonly property bool cropped: ed.cropW < 0.9995 || ed.cropH < 0.9995 || ed.cropX > 0.0005 || ed.cropY > 0.0005
    readonly property bool straightened: Math.abs(ed.angle) > 0.001
    readonly property bool toned: ed.bright !== 0 || ed.contrast !== 0 || ed.sat !== 0 || ed.warm !== 0
                                  || ed.expo !== 0 || ed.hi !== 0 || ed.sh !== 0 || ed.filter !== "none"
    readonly property bool adjusted: ed.toned || ed.vig !== 0
    readonly property bool changed: ed.cropped || ed.straightened || ed.adjusted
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
    function resetAdjust() { ed.bright = 0; ed.contrast = 0; ed.sat = 0; ed.warm = 0; ed.expo = 0; ed.hi = 0; ed.sh = 0; ed.vig = 0; ed.filter = "none"; }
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
    function reset() { ed.angle = 0; ed.resetCrop(); ed.resetAdjust(); ed.format = "same"; ed.quality = 92; ed.resize = 0; }

    // what viewer-io.py `edit` is told; `rot` / `flip` come from the window
    function ops(rot, flip) {
        var o = { flip: flip || "", rot: rot || 0, angle: ed.angle,
                  bright: ed.bright, contrast: ed.contrast, sat: ed.sat, warm: ed.warm, filter: ed.filter,
                  expo: ed.expo, hi: ed.hi, sh: ed.sh, vig: ed.vig,
                  format: ed.format, quality: ed.quality, resize: ed.resize };
        if (ed.cropped) o.crop = [ed.cropX, ed.cropY, ed.cropW, ed.cropH];
        return o;
    }

    // ── undo / redo: the whole session as one plain object (the window adds its turn / mirror) ──
    function snapshot(rot, flip) {
        return { angle: ed.angle, cropX: ed.cropX, cropY: ed.cropY, cropW: ed.cropW, cropH: ed.cropH,
                 ratio: ed.ratio, portrait: ed.portrait, bright: ed.bright, contrast: ed.contrast, sat: ed.sat,
                 warm: ed.warm, expo: ed.expo, hi: ed.hi, sh: ed.sh, vig: ed.vig, filter: ed.filter,
                 format: ed.format, quality: ed.quality, resize: ed.resize, rot: rot || 0, flip: flip || "" };
    }
    function restore(o) {
        var k = ["angle", "cropX", "cropY", "cropW", "cropH", "ratio", "portrait", "bright", "contrast", "sat",
                 "warm", "expo", "hi", "sh", "vig", "filter", "format", "quality", "resize"];
        for (var i = 0; i < k.length; i++) if (o[k[i]] !== undefined) ed[k[i]] = o[k[i]];
    }
}
