// TokenDump - HARNESS ONLY (lane 1). Prints the instrument tokens as exact strings, for comparison
// with Lane 5's request table (both looks).
import QtQuick
Item {
    width: 200; height: 100
    readonly property var names: ["instShelf", "instSeam", "instWarn", "instHotRung", "instGold", "instPipHot", "instHot", "instEdgeTop",
        "instEdgeSide", "instEdgeBot", "instLip", "instHi", "instSheen", "instLine", "instLineSoft", "instPipOff", "instLit", "instGlow",
        "instScroll", "instScrollHot", "instFocus", "instMuted", "instDim", "instFaint"]
    Timer { interval: 800; running: true; onTriggered: {
        for (var i = 0; i < names.length; i++) { var c = Theme[names[i]];
            console.log("PV-TOK " + names[i] + " " + String(c) + " rgba(" + [c.r, c.g, c.b, c.a].map(function (v) { return v.toFixed(3); }).join(",") + ")"); }
        console.log("PV-TOK lookLayer4 " + Theme.lookLayer[4] + " lookLayer5 " + Theme.lookLayer[5] + " textMuted " + Theme.textMuted + " textDim " + Theme.textDim);
    } }
}
