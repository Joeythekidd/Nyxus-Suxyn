pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// The Photos slideshow: full screen on true black (content colour), one picture dissolving into the next,
// with a slow Ken Burns drift, a plain dissolve or a slide; every 3 / 5 / 8 / 12 s; in order or shuffled;
// round again or stop at the end. The controls float at the foot while the pointer moves.
// Keys: Space pause, ← → step, Esc stop, S shuffle, T the transition.
Item {
    id: show

    required property var lib
    property var paths: []
    property int index: 0
    property bool running: false
    property bool paused: false
    property int every: 5
    property string transition: "kenburns"     // kenburns | dissolve | slide
    property bool shuffle: false
    property bool loop: true
    signal finished(string lastPath)

    readonly property var stills: show.paths.filter(function (p) { return !/\.(mp4|mov|m4v|mkv|webm|avi|3gp)$/i.test(p); })
    property var order: []
    property int at: 0
    property bool front: true                 // which of the two layers is on top
    property bool idle: false
    readonly property string shownPath: a.onTop ? a.path : (b.onTop ? b.path : "")     // the picture actually on screen

    function start(paths, from) {
        show.paths = paths || [];
        var st = show.stills;
        if (!st.length) return false;
        var o = [];
        for (var i = 0; i < st.length; i++) o.push(i);
        if (show.shuffle) for (var k = o.length - 1; k > 0; k--) { var j = Math.floor(Math.random() * (k + 1)); var t = o[k]; o[k] = o[j]; o[j] = t; }
        show.order = o;
        var first = Math.max(0, st.indexOf(show.paths[from] || ""));
        show.at = show.shuffle ? 0 : first;
        show.paused = false;
        show.running = true;
        a.onTop = false; b.onTop = false; show.front = false;     // the first picture goes into `a`, which must be hidden
        show.dir = 1;
        show.idle = false;
        show.load(true);
        idleTimer.restart();
        show.forceActiveFocus();
        return true;
    }
    function stop() {
        var cur = show.stills[show.order[show.at]] || "";
        show.running = false;
        tick.stop();
        show.finished(cur);
    }
    property int dir: 1                       // the way the show last moved (a skipped picture keeps going that way)
    signal skipped(int left)                  // an unreadable picture left the show; `left` = how many remain
    function step(d) {
        var n = show.order.length;
        if (!n) return;
        show.dir = d < 0 ? -1 : 1;
        var nx = show.at + d;
        if (nx >= n) { if (!show.loop) { show.stop(); return; } nx = 0; }
        if (nx < 0) nx = n - 1;
        show.at = nx;
        show.load(false);
    }
    // the next picture goes into the hidden layer; it crossfades in once it is decoded
    function load(first) {
        var p = show.stills[show.order[show.at]];
        if (!p) return;
        var layer = first ? a : (show.front ? b : a);
        show.lib.call(["prep", p], function (j) {
            if (!show.running) return;
            if (!(j && j.ok && j.src)) { show.drop(p, first); return; }
            layer.put(p, "file://" + encodeURI(j.src).replace(/#/g, "%23").replace(/\?/g, "%3F"));
        });
        if (show.order.length > 1) {
            var nn = show.stills[show.order[(show.at + 1) % show.order.length]];
            if (nn) show.lib.call(["prep", nn], function () { });        // warm the cache for the next one
        }
    }
    // a picture that cannot be read leaves the show (no black slide); the next one in the same direction comes
    function drop(p, first) {
        var k = show.stills.indexOf(p);
        if (k < 0 || show.order[show.at] !== k) return;
        var o = show.order.slice();
        o.splice(show.at, 1);
        show.order = o;
        show.skipped(o.length);
        if (!o.length) { show.stop(); return; }
        if (show.dir < 0) show.at = show.at - 1 < 0 ? o.length - 1 : show.at - 1;
        else if (show.at >= o.length) { if (!show.loop && !first) { show.at = o.length - 1; show.stop(); return; } show.at = 0; }
        show.load(first);
    }
    function cycleTransition() {
        var t = ["kenburns", "dissolve", "slide"];
        show.transition = t[(t.indexOf(show.transition) + 1) % t.length];
    }
    function poke() { show.idle = false; idleTimer.restart(); }

    visible: show.running
    focus: show.running
    clip: true
    Rectangle { anchors.fill: parent; color: Theme.swaVoid }       // true black, content colour

    PhotosShowLayer { id: a; anchors.fill: parent; transition: show.transition; every: show.every; onReady: show.reveal(a); onFailed: show.drop(a.path, false) }
    PhotosShowLayer { id: b; anchors.fill: parent; transition: show.transition; every: show.every; onReady: show.reveal(b); onFailed: show.drop(b.path, false) }
    function reveal(layer) {
        if (layer === a) { a.onTop = true; b.onTop = false; show.front = true; }
        else { b.onTop = true; a.onTop = false; show.front = false; }
        layer.begin();
        if (!show.paused) tick.restart();
    }
    Timer {
        id: tick
        interval: show.every * 1000
        onTriggered: if (show.running && !show.paused) show.step(1)
    }
    Timer { id: idleTimer; interval: 2200; onTriggered: show.idle = true }

    MouseArea {
        z: 5
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: show.idle ? Qt.BlankCursor : Qt.ArrowCursor
        onPositionChanged: show.poke()
        onClicked: { show.paused = !show.paused; if (!show.paused) tick.restart(); show.poke(); }
        onDoubleClicked: show.stop()
        onWheel: function (w) { show.step(w.angleDelta.y > 0 ? -1 : 1); show.poke(); }
    }

    // ── the controls ──
    PhotosGlass {
        z: 10
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s7
        opacity: show.idle && !show.paused ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        width: crow.implicitWidth + 2 * Theme.s4
        height: 52
        RowLayout {
            id: crow
            anchors.centerIn: parent
            spacing: Theme.s1
            PhotosBtn { icon: "prev"; tip: qsTr("Previous (←)"); onTapped: { show.step(-1); show.poke(); } }
            PhotosBtn { icon: show.paused ? "play" : "pause"; tip: show.paused ? qsTr("Play (Space)") : qsTr("Pause (Space)"); onTapped: { show.paused = !show.paused; if (!show.paused) tick.restart(); } }
            PhotosBtn { icon: "next"; tip: qsTr("Next (→)"); onTapped: { show.step(1); show.poke(); } }
            Text {
                Layout.leftMargin: Theme.s3
                Layout.rightMargin: Theme.s3
                textFormat: Text.PlainText
                text: (show.at + 1) + " / " + show.order.length
                color: Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            AppDiv {}
            PhotosBtn {
                mark: show.every + " s"
                size: 34
                tip: qsTr("How long each picture stays")
                onTapped: { var s = [3, 5, 8, 12]; show.every = s[(s.indexOf(show.every) + 1) % s.length]; tick.restart(); }
            }
            PhotosBtn {
                mark: show.transition === "kenburns" ? qsTr("Ken Burns") : show.transition === "dissolve" ? qsTr("Dissolve") : qsTr("Slide")
                size: 34
                tip: qsTr("Transition (T)")
                onTapped: show.cycleTransition()
            }
            PhotosBtn { icon: "swap"; size: 34; on: show.shuffle; tip: qsTr("Shuffle (S)"); onTapped: { show.shuffle = !show.shuffle; show.start(show.paths, show.paths.indexOf(show.stills[show.order[show.at]])); } }
            PhotosBtn { icon: "refresh"; size: 34; on: show.loop; tip: show.loop ? qsTr("Repeat is on") : qsTr("Repeat"); onTapped: show.loop = !show.loop }
            AppDiv {}
            PhotosBtn { icon: "x"; tip: qsTr("End the slideshow (Esc)"); onTapped: show.stop() }
        }
    }
    // the picture's name, top left, with the controls
    Text {
        z: 10
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: Theme.s6
        opacity: show.idle && !show.paused ? 0 : 0.85
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        textFormat: Text.PlainText
        text: String(show.stills[show.order[show.at]] || "").split("/").pop()
        color: Theme.swaTextValue
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        style: Text.Outline
        styleColor: Theme.soften(Theme.swaVoid, 0.6)
        renderType: Theme.textCrisp
    }

    // every key of the show; Viewer.onKey sends here too while the show runs, so focus cannot lose them
    function key(k, mods) {
        if (!show.running) return false;
        show.poke();
        switch (k) {
        case Qt.Key_Escape: show.stop(); return true;
        case Qt.Key_Space: show.paused = !show.paused; if (!show.paused) tick.restart(); return true;
        case Qt.Key_Left: show.step(-1); return true;
        case Qt.Key_Right: show.step(1); return true;
        case Qt.Key_S: show.shuffle = !show.shuffle; return true;
        case Qt.Key_T: show.cycleTransition(); return true;
        }
        return true;                       // nothing else reaches the window under a full-screen show
    }
    Keys.onPressed: function (e) { e.accepted = show.key(e.key, e.modifiers); }
}
