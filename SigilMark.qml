// Nyxus Suxyn — the Start mark, drawn as GLASS: a plain silhouette, an edge that glows.
//
// kind "alien": the Alienware-shaped head — wide cranium, narrow chin, two slanted eyes — as an abstract
//               silhouette. Dark glass body, a purple-to-teal glowing outline (the WE ARE NYXUS art), nothing else.
// kind "moon" : a crescent in the same language (the fallback; the old medallion stays available on disk).
//
// Colours are Theme tokens, so the Magma look reads warm with no second copy. The art is vector (SVG data URL)
// and is rendered at the size it is drawn, then glowed with two MultiEffect blurs of its OWN outline layer, so
// the halo hugs the edge instead of sitting behind a box.
import QtQuick
import QtQuick.Effects

Item {
    id: mk
    property string kind: "alien"
    property bool lit: false
    property bool engaged: false
    property color cTop: Theme.plumGlow       // purple end of the edge
    property color cBot: Theme.tealGlow       // teal end of the edge
    implicitWidth: 30
    implicitHeight: 30

    function _h(c) { var s = Qt.rgba(c.r, c.g, c.b, 1).toString(); return s.length === 9 ? "#" + s.substring(3) : s; }

    readonly property string _head: "M32 4 C45 4 54 13 54 25 C54 35 47.5 42.5 42 48.5 C39.5 51.5 38 57 32 57 C26 57 24.5 51.5 22 48.5 C16.5 42.5 10 35 10 25 C10 13 19 4 32 4 Z"
    readonly property string _eyeR: "M51 17.5 C43.5 17.5 35.5 24.5 33 36 C41 38.5 49 33.5 51.6 25.5 C52.4 22.5 52.4 19.2 51 17.5 Z"
    readonly property string _eyeL: "M13 17.5 C20.5 17.5 28.5 24.5 31 36 C23 38.5 15 33.5 12.4 25.5 C11.6 22.5 11.6 19.2 13 17.5 Z"
    readonly property string _moon: "M42 6.5 A26 26 0 1 0 57.5 42 A21 21 0 1 1 42 6.5 Z"

    readonly property string _grad: "<defs><linearGradient id='g' x1='0' y1='0' x2='0.35' y2='1'>"
        + "<stop offset='0' stop-color='" + _h(cTop) + "'/><stop offset='0.55' stop-color='" + _h(Theme.mix(cTop, cBot, 0.55)) + "'/>"
        + "<stop offset='1' stop-color='" + _h(cBot) + "'/></linearGradient>"
        + "<linearGradient id='f' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='#1a1024' stop-opacity='0.92'/>"
        + "<stop offset='1' stop-color='#05040a' stop-opacity='0.96'/></linearGradient></defs>"

    function _svg(layer) {
        var shapes = mk.kind === "alien" ? [mk._head, mk._eyeR, mk._eyeL] : [mk._moon];
        var body = "";
        if (layer === "fill") {
            body = "<path d='" + shapes[0] + "' fill='url(#f)'/>";
            for (var i = 1; i < shapes.length; i++)
                body += "<path d='" + shapes[i] + "' fill='" + _h(cBot) + "' fill-opacity='0.30'/>";
        } else {
            for (var j = 0; j < shapes.length; j++)
                body += "<path d='" + shapes[j] + "' fill='none' stroke='url(#g)' stroke-width='" + (j === 0 ? 2.1 : 1.7)
                      + "' stroke-linejoin='round'/>";
        }
        return "data:image/svg+xml;utf8," + encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64' width='128' height='128'>"
                                                              + mk._grad + body + "</svg>");
    }

    Image { id: edgeImg; visible: false; anchors.fill: parent; source: mk._svg("edge"); sourceSize: Qt.size(128, 128); smooth: true; mipmap: true }

    // wide bloom, then a tight corona: the edge itself is lit, not a fog behind a box
    MultiEffect {
        z: -2; anchors.centerIn: parent; width: parent.width + 26; height: parent.height + 26
        source: edgeImg; autoPaddingEnabled: false; paddingRect: Qt.rect(13, 13, 13, 13)
        blurEnabled: true; blurMax: 26; blur: 0.9; brightness: mk.lit ? 0.75 : 0.50
        opacity: mk.engaged ? 1.0 : 0.85
        Behavior on brightness { NumberAnimation { duration: Theme.durQuick } }
    }
    MultiEffect {
        z: -1; anchors.centerIn: parent; width: parent.width + 8; height: parent.height + 8
        source: edgeImg; autoPaddingEnabled: false; paddingRect: Qt.rect(4, 4, 4, 4)
        blurEnabled: true; blurMax: 10; blur: 0.45; brightness: mk.lit ? 0.60 : 0.32
        Behavior on brightness { NumberAnimation { duration: Theme.durQuick } }
    }
    Image { z: 0; anchors.fill: parent; source: mk._svg("fill"); sourceSize: Qt.size(128, 128); smooth: true; mipmap: true }
    Image { z: 1; anchors.fill: parent; source: mk._svg("edge"); sourceSize: Qt.size(128, 128); smooth: true; mipmap: true }
}
