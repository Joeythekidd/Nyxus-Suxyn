// R4Draft - HARNESS ONLY (round 4, D/E drafts). Candidate drawings (24-grid commands, the house language) rendered
// as ring-less glyphs at the tier weight (2.19 x 2.56 on the 64 box) at 16 · 20 · 28 · 32, beside the real SetGlyph
// drawings they must differ from. Not a product file.
import QtQuick
import Quickshell
import "R4DraftData.js" as DraftData
Item {
    id: k
    width: 1600; height: 1040
    function n(v) { return Math.round(v * 100) / 100; }
    function svg(cmds) {
        var out = "";
        for (var i = 0; i < cmds.length; i++) {
            var cmd = String(cmds[i]), dim = cmd.charAt(0) === "~"; if (dim) { cmd = cmd.substring(1); out += '<g opacity="0.35">'; }
            var t = cmd.split(" "), op = t[0], a = t.slice(1), j, d;
            if (op === "P" || op === "Z") { d = ""; for (j = 0; j < a.length; j++) { var p = a[j].split(","); d += (j ? "L" : "M") + n(+p[0]) + " " + n(+p[1]); } if (op === "Z") d += "Z"; out += '<path d="' + d + '"/>'; }
            else if (op === "C") out += '<circle cx="' + a[0] + '" cy="' + a[1] + '" r="' + a[2] + '"/>';
            else if (op === "D") out += '<circle cx="' + a[0] + '" cy="' + a[1] + '" r="1.1" fill="' + Theme.textBase + '" stroke="none"/>';
            else if (op === "R") { var x = +a[0], y = +a[1], w = +a[2], h = +a[3]; out += '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (+a[4] || 0) + '"/>'; }
            else if (op === "A") { var cx = +a[0], cy = +a[1], r = +a[2], a0 = +a[3] * Math.PI / 180, a1 = +a[4] * Math.PI / 180, large = Math.abs(+a[4] - +a[3]) > 180 ? 1 : 0;
                out += '<path d="M' + n(cx + r * Math.cos(a0)) + " " + n(cy + r * Math.sin(a0)) + "A" + n(r) + " " + n(r) + " 0 " + large + " 1 " + n(cx + r * Math.cos(a1)) + " " + n(cy + r * Math.sin(a1)) + '"/>'; }
            if (dim) out += "</g>";
        }
        return "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64"><g transform="translate(32 32) scale(2.56) translate(-12 -12)" fill="none" stroke="' + Theme.textBase + '" stroke-width="2.19" stroke-linecap="round" stroke-linejoin="round">' + out + '</g></svg>');
    }
    readonly property var drafts: DraftData.DRAFTS
    readonly property var refs: ["power", "system-shutdown", "refresh", "history", "undo", "sleep", "restart", "sound", "vol-low", "vol-mid", "vol-high", "vol-muted", "speaker"]
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Column { x: 16; y: 10; spacing: 4
        Repeater { model: k.drafts
            Row { id: dr; required property var modelData; spacing: 14; height: 40
                Text { renderType: Theme.textCrisp; width: 150; text: dr.modelData[0]; color: Theme.textMuted; font.pixelSize: Theme.typePx(11); anchors.verticalCenter: parent.verticalCenter }
                Repeater { model: [16, 20, 28, 32]
                    Image { required property int modelData; anchors.verticalCenter: parent.verticalCenter; width: modelData; height: modelData
                        sourceSize: Qt.size(modelData * 2, modelData * 2); source: k.svg(dr.modelData[1]); smooth: true } } } } }
    Column { x: 800; y: 10; spacing: 4
        Repeater { model: k.refs
            Row { id: rr; required property string modelData; spacing: 14; height: 40
                Text { renderType: Theme.textCrisp; width: 150; text: "real: " + rr.modelData; color: Theme.textMuted; font.pixelSize: Theme.typePx(11); anchors.verticalCenter: parent.verticalCenter }
                Repeater { model: [16, 20, 28, 32]
                    SetGlyph { required property int modelData; anchors.verticalCenter: parent.verticalCenter; name: rr.modelData; size: modelData } } } } }
}
