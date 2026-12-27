pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// The Info panel: what the file is (name, size, kind, when), what made it (camera, lens, exposure),
// what colour it is (mode, depth, profile), where it was taken (GPS), and a histogram.
// It only SHOWS what viewer-io.py `stat` and `hist` return; rows with nothing to say are not drawn.
Item {
    id: info

    property string name: ""
    property string path: ""
    property int bytes: 0
    property int mtime: 0
    property int imgW: 0
    property int imgH: 0
    property var exif: ({})
    property var meta: ({})
    property var detail: ({})                  // stat().info: format, mode, depth, alpha, frames, dpi, icc, space
    property var hist: null                    // hist(): r g b l (64 bins), clipLow, clipHigh, mean
    property bool histable: true               // false for a clip and for a file that cannot be read: there will be none, so none is waited for
    property bool histFailed: false            // T-0229 (PRP-0443): asked for and not given: said so, in place of "Reading…"
    property string folder: ""
    property int position: 0                   // 1-based index, 0 = none
    property int count: 0

    signal copyPath()
    signal reveal()

    implicitWidth: 264

    function human(b) {
        if (!b) return "";
        if (b < 1024) return b + " B";
        if (b < 1048576) return (b / 1024).toFixed(b < 10240 ? 1 : 0) + " KiB";
        return (b / 1048576).toFixed(1) + " MiB";
    }
    function when(t) {
        if (!t) return "";
        var d = new Date(t * 1000);
        function z(n) { return n < 10 ? "0" + n : String(n); }
        return d.getFullYear() + "-" + z(d.getMonth() + 1) + "-" + z(d.getDate()) + "  " + z(d.getHours()) + ":" + z(d.getMinutes());
    }
    function exifDate(s) {
        var t = String(s || "");
        if (t.length < 10) return "";
        return t.substring(0, 10).replace(/:/g, "-") + (t.length >= 16 ? "  " + t.substring(11, 16) : "");
    }
    function gcd(a, b) { return b ? gcd(b, a % b) : a; }
    readonly property string megapixels: (info.imgW && info.imgH) ? ((info.imgW * info.imgH) / 1000000).toFixed(1) + " MP" : ""
    readonly property string aspect: {
        if (!info.imgW || !info.imgH) return "";
        var d = info.gcd(info.imgW, info.imgH);
        var w = info.imgW / d, h = info.imgH / d;
        return (w > 40 || h > 40) ? (info.imgW / info.imgH).toFixed(2) + ":1" : w + ":" + h;
    }
    readonly property string profileText: {
        var d = info.detail || {};
        if (d.icc) return d.icc;
        if (d.space) return d.space;
        return d.mode ? qsTr("None embedded · read as sRGB") : "";
    }

    // [{cap, rows:[[label, value]...]}]
    readonly property var sections: {
        var e = info.exif || {}, m = info.meta || {}, d = info.detail || {}, out = [], rows;
        function add(r, k, v) { if (v !== undefined && v !== null && String(v).length) r.push([k, String(v)]); }
        rows = [];
        add(rows, qsTr("Name"), info.name);
        add(rows, qsTr("Type"), (d.format || "") + (d.frames > 1 ? "  ·  " + qsTr("%1 frames").arg(d.frames) : ""));
        add(rows, qsTr("Size"), (info.imgW && info.imgH) ? info.imgW + " × " + info.imgH + "  ·  " + info.megapixels : "");
        add(rows, qsTr("Aspect"), info.aspect);
        add(rows, qsTr("File"), info.human(info.bytes));
        add(rows, qsTr("Resolution"), d.dpi);
        add(rows, qsTr("Modified"), info.when(info.mtime));
        out.push({ cap: qsTr("File"), rows: rows });
        rows = [];
        add(rows, qsTr("Camera"), [e.Make, e.Model].filter(function (s) { return s; }).join(" "));
        add(rows, qsTr("Lens"), e.LensModel);
        add(rows, qsTr("Taken"), info.exifDate(e.DateTimeOriginal || e.DateTime));
        add(rows, qsTr("Software"), e.Software);
        add(rows, qsTr("Artist"), m.Artist);
        add(rows, qsTr("Copyright"), m.Copyright);
        out.push({ cap: qsTr("Camera"), rows: rows });
        rows = [];
        add(rows, qsTr("Aperture"), e.FNumber ? "f/" + e.FNumber : "");
        add(rows, qsTr("Shutter"), e.ExposureTime);
        add(rows, qsTr("ISO"), e.ISOSpeedRatings);
        add(rows, qsTr("Focal length"), e.FocalLength ? e.FocalLength + (m.Focal35 ? "  ·  " + m.Focal35 + " eq." : "") : "");
        add(rows, qsTr("Exposure bias"), m.ExposureBias);
        add(rows, qsTr("Programme"), m.Program);
        add(rows, qsTr("Metering"), m.Metering);
        add(rows, qsTr("White balance"), m.WhiteBalance);
        add(rows, qsTr("Flash"), m.Flash);
        out.push({ cap: qsTr("Exposure"), rows: rows });
        rows = [];
        add(rows, qsTr("Mode"), d.mode ? d.mode + "  ·  " + qsTr("%1-bit").arg(d.depth || 8) + (d.alpha ? "  ·  " + qsTr("transparency") : "") : "");
        add(rows, qsTr("Profile"), info.profileText);
        add(rows, qsTr("Orientation"), m.Orientation);
        out.push({ cap: qsTr("Colour"), rows: rows });
        rows = [];
        add(rows, qsTr("Position"), m.Location);
        add(rows, qsTr("Altitude"), m.Altitude);
        out.push({ cap: qsTr("Location"), rows: rows });
        return out.filter(function (s) { return s.rows.length > 0; });
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        ColumnLayout {
            id: col
            width: scroll.width
            spacing: Theme.s4

            // ── histogram ──
            AppCap { visible: info.histable; Layout.fillWidth: true; label: qsTr("Histogram"); ruled: true }
            Item {
                visible: info.histable
                Layout.fillWidth: true
                Layout.preferredHeight: 84
                RoseFace {
                    asWell: true
                    anchors.fill: parent
                    radius: Theme.r1
                    color: Theme.soften(Theme.swaVoid, 0.55)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                Canvas {
                    id: cv
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    renderTarget: Canvas.Image
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    Connections {
                        target: info
                        function onHistChanged() { cv.requestPaint(); }
                    }
                    function peak(h) {
                        var m = 1, ch = ["r", "g", "b"];
                        for (var c = 0; c < 3; c++) {
                            var a = h[ch[c]] || [];
                            // the two end bins are often a spike (clipping): ignore them when scaling so the shape stays readable
                            for (var i = 1; i < a.length - 1; i++) if (a[i] > m) m = a[i];
                        }
                        return m;
                    }
                    function draw(ctx, a, m, fill, line) {
                        var w = Math.floor(width), h = Math.floor(height), n = a.length;
                        ctx.beginPath();
                        ctx.moveTo(0, h);
                        for (var i = 0; i < n; i++) {
                            var x = (i + 0.5) * w / n, y = h - Math.min(1, a[i] / m) * (h - 2);
                            ctx.lineTo(x, y);
                        }
                        ctx.lineTo(w, h);
                        ctx.closePath();
                        ctx.fillStyle = fill;
                        ctx.fill();
                        ctx.strokeStyle = line;
                        ctx.lineWidth = 1;
                        ctx.stroke();
                    }
                    property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.reset();
                        ctx.clearRect(0, 0, width, height);
                        var h = info.hist;
                        if (!h || !h.r) return;
                        var m = cv.peak(h);
                        // the three channels, each a translucent fill so where they overlap it reads as a mix
                        cv.draw(ctx, h.r, m, Theme.soften(Theme.swaDangerMi, 0.30), Theme.soften(Theme.swaDangerMi, 0.75));
                        cv.draw(ctx, h.g, m, Theme.soften(Theme.swaOkMi, 0.30), Theme.soften(Theme.swaOkMi, 0.75));
                        cv.draw(ctx, h.b, m, Theme.soften(Theme.swaTealInk, 0.30), Theme.soften(Theme.swaTealInk, 0.75));
                    }
                }
                Text {
                    visible: !info.hist || !info.hist.r
                    anchors.centerIn: parent
                    text: info.histFailed ? qsTr("Could not be read") : qsTr("Reading…")
                    color: Theme.swaTextLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
            RowLayout {
                visible: info.histable && !!(info.hist && info.hist.r)
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    text: qsTr("Mean %1%").arg(info.hist ? Math.round(info.hist.mean * 100) : 0)
                    color: Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                }
                Item { Layout.fillWidth: true }
                Text {
                    readonly property real lo: info.hist ? info.hist.clipLow : 0
                    text: qsTr("Shadows %1%").arg((lo * 100).toFixed(lo > 0 && lo < 0.001 ? 2 : 1))
                    color: lo > 0.02 ? Theme.swaWarnMi : Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                }
                Text {
                    readonly property real hi: info.hist ? info.hist.clipHigh : 0
                    text: qsTr("Lights %1%").arg((hi * 100).toFixed(hi > 0 && hi < 0.001 ? 2 : 1))
                    color: hi > 0.02 ? Theme.swaWarnMi : Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                }
            }

            // ── the facts, section by section ──
            Repeater {
                model: info.sections
                delegate: ColumnLayout {
                    id: sec
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s4; label: sec.modelData.cap; ruled: true }
                    Repeater {
                        model: sec.modelData.rows
                        delegate: RowLayout {
                            id: kv
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text {
                                Layout.preferredWidth: 92
                                Layout.alignment: Qt.AlignTop
                                text: kv.modelData[0]
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            Text {
                                Layout.fillWidth: true
                                text: kv.modelData[1]
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                wrapMode: Text.WrapAnywhere
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s5
                Layout.bottomMargin: Theme.s2
                spacing: Theme.s4
                AppGhost { Layout.fillWidth: true; icon: "copy"; mark: qsTr("Copy path"); onTapped: info.copyPath() }
                AppGhost { Layout.fillWidth: true; icon: "folder"; mark: qsTr("Reveal"); onTapped: info.reveal() }
            }
        }
    }
}
