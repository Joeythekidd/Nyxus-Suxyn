pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import "ShotDoc.js" as Doc

// The markup of the Photos editor AS PART OF THE PICTURE: hidden areas, ink, shapes, text. It sits inside the
// picture's own item (so it turns, mirrors and straightens with it, and the light and colour of the edit fall on
// it exactly as they do in the saved file) and only paints: the pointer, the handles and the text caret are
// PhotoEditMarkup.qml, above it and never in the file. Order, bottom to top, the same as PhotoEditCore.py marks():
// hidden areas, then ink and shapes in the order they were made, then text.
Item {
    id: ink

    required property var ed                 // ViewerEditState
    property real k: 1                       // screen pixels per picture pixel
    property Item pic: null                  // the picture's Image (what a hidden area is made from)
    property var draft: null                 // the mark being drawn
    property int draftRev: 0
    property int hideIdx: -1                 // a text mark being retyped is not drawn twice
    readonly property real dpr: Theme.dpr

    // which marks are hidden areas / text (indexes into ed.marks)
    readonly property var hides: {
        var o = [];
        if (ink.ed.markRev >= 0) for (var i = 0; i < ink.ed.marks.length; i++) if (ink.ed.marks[i].type === "hide") o.push(i);
        if (ink.draftRev >= 0 && ink.draft && ink.draft.type === "hide") o.push(-1);
        return o;
    }
    readonly property var stamps: {
        var o = [];
        if (ink.ed.markRev >= 0) for (var i = 0; i < ink.ed.marks.length; i++) if (ink.ed.marks[i].type === "stamp") o.push(i);
        return o;
    }
    readonly property var texts: {
        var o = [];
        if (ink.ed.markRev >= 0) for (var i = 0; i < ink.ed.marks.length; i++) if (ink.ed.marks[i].type === "text" && i !== ink.hideIdx) o.push(i);
        return o;
    }
    // a hidden area's blocks: as large as its short side (over a line of text: as high as the text), never finer
    // than 10 points nor coarser than 64
    function blockOf(g) {
        return Math.max(10 * ink.ed.unit, Math.min(64 * ink.ed.unit, Math.min(Math.abs(g.x2 - g.x1), Math.abs(g.y2 - g.y1))));
    }

    Repeater {
        model: ink.hides
        delegate: ShaderEffect {
            id: hd
            required property int modelData
            readonly property var g: (ink.ed.markRev >= 0 && ink.draftRev >= 0)
                                     ? (hd.modelData < 0 ? ink.draft : ink.ed.marks[hd.modelData]) : null
            visible: hd.g !== null && hd.g !== undefined && ink.pic !== null
            x: hd.g ? Math.min(hd.g.x1, hd.g.x2) * ink.k : 0
            y: hd.g ? Math.min(hd.g.y1, hd.g.y2) * ink.k : 0
            width: hd.g ? Math.abs(hd.g.x2 - hd.g.x1) * ink.k : 0
            height: hd.g ? Math.abs(hd.g.y2 - hd.g.y1) * ink.k : 0
            rotation: hd.g && hd.g.rot ? hd.g.rot * 180 / Math.PI : 0
            property var source: ink.pic
            property point c: hd.g ? Qt.point((hd.g.x1 + hd.g.x2) / 2, (hd.g.y1 + hd.g.y2) / 2) : Qt.point(0, 0)
            property point sz: hd.g ? Qt.point(Math.abs(hd.g.x2 - hd.g.x1), Math.abs(hd.g.y2 - hd.g.y1)) : Qt.point(1, 1)
            property point img: Qt.point(Math.max(1, ink.ed.iw), Math.max(1, ink.ed.ih))
            property real ang: hd.g && hd.g.rot ? hd.g.rot : 0
            property real block: hd.g ? ink.blockOf(hd.g) : 16
            fragmentShader: Qt.resolvedUrl("shaders/photoedit_hide.frag.qsb")
            Rectangle { anchors.fill: parent; visible: !!(hd.g && hd.g.solid); color: "#000000" }      // "Solid": one flat cover
        }
    }

    // ink and shapes: one canvas for what is settled, one for the mark under the hand (so drawing never repaints
    // the whole document)
    Canvas {
        id: done
        anchors.fill: parent
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * ink.dpr)), Math.max(1, Math.ceil(height * ink.dpr)))
        onPaint: {
            var ctx = getContext("2d");
            ctx.setTransform(1, 0, 0, 1, 0, 0);
            ctx.clearRect(0, 0, canvasSize.width, canvasSize.height);
            ctx.scale(ink.k * ink.dpr, ink.k * ink.dpr);
            var m = ink.ed.marks;
            for (var i = 0; i < m.length; i++) if (Doc.isInk(m[i].type)) Doc.paint(ctx, m[i], Theme.fUi);
        }
        onCanvasSizeChanged: requestPaint()
        Connections {
            target: ink.ed
            function onMarkRevChanged() { done.requestPaint(); }
        }
        Connections {
            target: ink
            function onKChanged() { done.requestPaint(); }
        }
    }
    Canvas {
        id: live
        anchors.fill: parent
        visible: ink.draft !== null && Doc.isInk(ink.draft.type)
        canvasSize: done.canvasSize
        onPaint: {
            var ctx = getContext("2d");
            ctx.setTransform(1, 0, 0, 1, 0, 0);
            ctx.clearRect(0, 0, canvasSize.width, canvasSize.height);
            if (!ink.draft || !Doc.isInk(ink.draft.type)) return;
            ctx.scale(ink.k * ink.dpr, ink.k * ink.dpr);
            Doc.paint(ctx, ink.draft, Theme.fUi);
        }
        Connections {
            target: ink
            function onDraftRevChanged() { live.requestPaint(); }
            function onDraftChanged() { live.requestPaint(); }
        }
    }

    // stamps: the house's own signs, drawn from the same SVG the saved file is made from
    Repeater {
        model: ink.stamps
        delegate: Image {
            id: st
            required property int modelData
            readonly property var g: ink.ed.markRev >= 0 ? ink.ed.marks[st.modelData] : null
            visible: st.g !== null && st.g !== undefined
            x: st.g ? Math.min(st.g.x1, st.g.x2) * ink.k : 0
            y: st.g ? Math.min(st.g.y1, st.g.y2) * ink.k : 0
            width: st.g ? Math.abs(st.g.x2 - st.g.x1) * ink.k : 0
            height: st.g ? Math.abs(st.g.y2 - st.g.y1) * ink.k : 0
            rotation: st.g && st.g.rot ? st.g.rot * 180 / Math.PI : 0
            source: st.g && st.g.svg ? "data:image/svg+xml;utf8," + encodeURIComponent(st.g.svg) : ""
            sourceSize: Qt.size(Math.max(16, Math.ceil(width * ink.dpr)), Math.max(16, Math.ceil(height * ink.dpr)))
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
    }

    // text: real text at the picture's own size, scaled with the picture (so it is laid out exactly as it is saved)
    Repeater {
        model: ink.texts
        delegate: PhotoEditText {
            required property int modelData
            g: ink.ed.markRev >= 0 ? ink.ed.marks[modelData] : null
            k: ink.k
        }
    }
}
