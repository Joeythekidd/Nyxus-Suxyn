pragma ComponentBehavior: Bound
import QtQuick

// Counts the picture AS IT STANDS NOW in the Photos editor, for the histogram (PhotoEditScope.qml) and the curve that
// lies over it. A small copy of the picture goes through the very effect the stage shows it with (PhotoEditTone), its
// pixels are counted, and the counts are kept on the session (ed.histo). Nothing is asked of a helper program and no
// clock runs: a count is taken when a number of the edit changes.
//
// IT BELONGS TO THE WINDOW, NEVER TO A PANEL OR ANYTHING ELSE A LOADER MAKES. A picture taken with grabToImage() from
// QML is a child of the item it is taken of, and the render thread draws into it, with nothing holding it, until it is
// done. An item destroyed in between takes the grab with it under the render thread's hands, and Photos crashed: saving
// puts the edit back to nothing (one more count is asked for) and closes the panel in the same moment.
Item {
    id: count
    required property var ed
    property url source
    property bool active: false              // counted only while somebody looks at it
    width: 1; height: 1
    clip: true
    opacity: 0                               // drawn for the count alone, never on the screen
    enabled: false

    // every number the picture's light and colour depend on, as one text: when it changes, count again
    readonly property string sig: count.active ? count.ed.toneSig : ""
    property bool busy: false
    property bool stale: false
    property var held: null                  // the grab, kept until its pixels are counted
    property int counts: 0                   // how many were taken (for the tests)
    onSigChanged: count.ask()
    function ask() {
        if (!count.active || small.status !== Image.Ready || rig.width < 2 || rig.height < 2) return;
        if (count.busy) { count.stale = true; return; }
        count.busy = true;
        count.stale = false;
        if (!rig.grabToImage(function (res) { count.held = res; shot.source = res.url; })) count.busy = false;
    }
    // a count is over, with numbers or without
    function over(h) {
        if (h && count.active) { count.ed.histo = h; count.counts++; }
        count.held = null;
        count.busy = false;
        if (count.stale) { count.stale = false; count.ask(); }
    }

    Item {
        id: rig
        width: small.status === Image.Ready ? small.implicitWidth : 0
        height: small.status === Image.Ready ? small.implicitHeight : 0
        Image {
            id: small
            visible: false
            source: count.source
            sourceSize: Qt.size(192, 192)
            asynchronous: true
            autoTransform: true
            onStatusChanged: if (status === Image.Ready) Qt.callLater(count.ask)
        }
        PhotoEditTone { anchors.fill: parent; ed: count.ed; source: small }
    }
    Image {
        id: shot
        cache: false
        onStatusChanged: {
            if (status === Image.Ready) reader.requestPaint();
            else if (status === Image.Error) count.over(null);
        }
    }
    Canvas {
        id: reader
        width: 192; height: 192
        onPaint: {
            if (shot.status !== Image.Ready || !count.busy) return;
            var w = Math.min(192, Math.round(shot.implicitWidth)), h = Math.min(192, Math.round(shot.implicitHeight));
            if (w < 2 || h < 2) { count.over(null); return; }
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, 192, 192);
            ctx.drawImage(shot, 0, 0, w, h);
            var d = ctx.getImageData(0, 0, w, h).data, n = w * h;
            var r = [], g = [], b = [], l = [], i;
            for (i = 0; i < 64; i++) { r.push(0); g.push(0); b.push(0); l.push(0); }
            var low = 0, high = 0, sum = 0;
            for (i = 0; i < n * 4; i += 4) {
                var R = d[i], G = d[i + 1], B = d[i + 2];
                r[R >> 2]++; g[G >> 2]++; b[B >> 2]++;
                var y = (R * 77 + G * 150 + B * 29) >> 8;
                l[y >> 2]++; sum += y;
                var mx = R > G ? (R > B ? R : B) : (G > B ? G : B);
                if (mx >= 254) high++;
                else if (mx <= 5 && R * G * B === 0) low++;
            }
            count.over({ r: r, g: g, b: b, l: l, low: low / n, high: high / n, mean: sum / n / 255 });
        }
    }
}
