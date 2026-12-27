import QtQuick

// Retouch on the stage: over the picture, in its own turned and mirrored space (as Markup's hand is). A stroke is
// taken in the picture's own pixels and becomes one step of ed.retouch; the editor's helper lays it into the
// picture with the function that makes the saved file (PhotoEditCore.retouch), so both are the same pixels.
//   Spot, Skin, Eyes, Teeth   brush over the place          Red eye   one press on the eye
//   Clone                     Alt and a press (or the first press) says where to copy from, then brush
Item {
    id: rt
    required property var ed
    property real k: 1                 // stage px for one picture px
    property real picW: 0
    property real picH: 0
    readonly property real radius: Math.max(1, rt.ed.rtSize * Math.max(rt.picW, rt.picH))      // picture px
    property var pts: []               // the stroke under the hand (picture px)
    property bool drawing: false
    property real mx: -1
    property real my: -1
    readonly property bool needsSource: rt.ed.rtTool === "clone" && rt.ed.rtSrc.length !== 2
    signal wantKeys()

    function add(x, y) {
        var p = rt.pts, n = p.length;
        var dx = x - p[n - 2], dy = y - p[n - 1], step = Math.max(1.5, rt.radius / 4);
        if (dx * dx + dy * dy < step * step) return;
        rt.pts = p.concat([x, y]);
    }
    function commit() {
        var tool = rt.ed.rtTool, p = [];
        for (let i = 0; i < rt.pts.length; i++) p.push(Math.round(rt.pts[i] * 10) / 10);
        if (tool === "redeye") p = p.slice(0, 2);
        var st = { t: tool, pts: p, r: Math.round(rt.radius * 10) / 10 };
        if (tool === "clone") { st.s = rt.ed.rtClone; st.src = rt.ed.rtSrc.slice(); }
        else if (tool === "skin" || tool === "eyes" || tool === "teeth") st.s = rt.ed.rtFace;
        rt.drawing = false;
        rt.pts = [];
        if (p.length < 2) return;
        if (rt.picW > 0 && rt.picH > 0) { rt.ed.loupeX = p[p.length - 2] / rt.picW; rt.ed.loupeY = p[p.length - 1] / rt.picH; }
        rt.ed.addRetouch(st);
    }
    onPtsChanged: trail.requestPaint()

    // the stroke while it is drawn
    Canvas {
        id: trail
        anchors.fill: parent
        visible: rt.drawing
        opacity: 0.38
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var p = rt.pts;
            if (p.length < 2) return;
            ctx.strokeStyle = "#ffffff";
            ctx.fillStyle = "#ffffff";
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.lineWidth = 2 * rt.radius * rt.k;
            ctx.beginPath();
            ctx.arc(p[0] * rt.k, p[1] * rt.k, rt.radius * rt.k, 0, 2 * Math.PI);
            ctx.fill();
            if (p.length > 2 && rt.ed.rtTool !== "redeye") {
                ctx.beginPath();
                ctx.moveTo(p[0] * rt.k, p[1] * rt.k);
                for (let i = 2; i < p.length; i += 2) ctx.lineTo(p[i] * rt.k, p[i + 1] * rt.k);
                ctx.stroke();
            }
        }
    }
    // where the clone brush copies from: a ring with a cross; it goes along with the hand while a stroke is drawn
    Item {
        id: src
        visible: rt.ed.rtTool === "clone" && rt.ed.rtSrc.length === 2
        readonly property real ox: rt.drawing && rt.pts.length >= 2 ? rt.mx / rt.k - rt.pts[0] : 0
        readonly property real oy: rt.drawing && rt.pts.length >= 2 ? rt.my / rt.k - rt.pts[1] : 0
        x: visible ? (rt.ed.rtSrc[0] + src.ox) * rt.k : 0
        y: visible ? (rt.ed.rtSrc[1] + src.oy) * rt.k : 0
        Rectangle { x: -width / 2; y: -height / 2; width: Math.max(12, 2 * rt.radius * rt.k); height: width; radius: width / 2; color: "transparent"; border.width: 1.5; border.color: "#ffffff"
            Rectangle { anchors.fill: parent; anchors.margins: 1.5; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.6) } }
        Rectangle { x: -6; y: -0.75; width: 12; height: 1.5; color: "#ffffff" }
        Rectangle { x: -0.75; y: -6; width: 1.5; height: 12; color: "#ffffff" }
    }
    // the brush: a ring of its own size under the pointer
    Rectangle {
        visible: rt.mx >= 0 && hand.containsMouse
        x: rt.mx - width / 2
        y: rt.my - height / 2
        width: Math.max(6, 2 * rt.radius * rt.k)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1.5
        border.color: rt.needsSource ? Theme.swaAccInk : "#ffffff"
        Rectangle { anchors.fill: parent; anchors.margins: 1.5; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.6) }
    }
    MouseArea {
        id: hand
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.CrossCursor
        onPositionChanged: function (m) {
            rt.mx = m.x; rt.my = m.y;
            if (pressed && rt.drawing) rt.add(m.x / rt.k, m.y / rt.k);
        }
        onPressed: function (m) {
            rt.wantKeys();
            rt.mx = m.x; rt.my = m.y;
            var x = m.x / rt.k, y = m.y / rt.k;
            if (rt.ed.rtTool === "clone" && ((m.modifiers & Qt.AltModifier) || rt.needsSource)) { rt.ed.rtSrc = [Math.round(x), Math.round(y)]; return; }
            rt.pts = [x, y];
            rt.drawing = true;
        }
        onReleased: if (rt.drawing) rt.commit()
        onCanceled: { rt.drawing = false; rt.pts = []; }
    }
}
