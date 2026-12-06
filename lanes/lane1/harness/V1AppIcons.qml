// copied unchanged from the round-1 verifier (verify1-work/scenes)
// V1AppIcons - VERIFIER L1 HARNESS ONLY. SetAppIcon cases at 40 and 32 on Theme.surfaceBase and on Theme.elevated.
import QtQuick
Item {
    id: k
    width: 1600; height: 1040
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Rectangle { x: 0; y: 520; width: 1600; height: 520; color: Theme.elevated }
    readonly property var cases: [
        { i: "nyxus-files", n: "Files" }, { i: "chromium", n: "Web Browser" }, { i: "thunderbird", n: "Mail" },
        { i: "nyxus-settings", n: "Settings" }, { i: "nyxus-terminal", n: "Terminal" }, { i: "nyxus-store", n: "Store" },
        { i: "steam", n: "Steam" }, { i: "nyxus-cards", n: "Cards" }, { i: "applications-engineering", n: "Bambu Studio" },
        { i: "utilities-system-monitor", n: "Sysmon" }, { i: "nyxus-gen-studio", n: "Gen Studio" },
        { i: "zz-no-such-app-icon", n: "Zeta" }, { i: "", n: "Alpha (no icon)" }, { i: "/nonexistent/broken.svg", n: "Broken link" },
        { i: "", n: "", m: "M" }, { i: "", n: "", m: "{" } ]
    Repeater { model: k.cases.length * 2
        delegate: Item {
            readonly property var c: k.cases[index % k.cases.length]
            readonly property bool second: index >= k.cases.length
            x: 40 + (index % k.cases.length) * 96; y: second ? 600 : 80
            width: 90; height: 200
            SetAppIcon { x: 0; y: 0; icon: c.i; name: c.n; mark: c.m || ""; size: Theme.s10 }
            SetAppIcon { x: 4; y: 60; icon: c.i; name: c.n; mark: c.m || ""; size: Theme.s9 }
            SetAppIcon { x: 0; y: 110; icon: c.i; name: c.n; mark: c.m || ""; size: 64 }
            Text { renderType: Theme.textCrisp; y: 180; width: 90; text: (c.i || c.m || "-") ; color: Theme.textMuted; font.pixelSize: Theme.typePx(9); elide: Text.ElideRight }
        } }
    Timer { interval: 2000; running: true; onTriggered: {
        for (var i = 0; i < k.cases.length; i++) console.log("V1APP '" + k.cases[i].i + "' path='" + LookIcons.path(k.cases[i].i) + "'");
        console.log("V1APP plateTop " + Theme.plateTop + " plateMid " + Theme.plateMid + " plateFoot " + Theme.plateFoot + " plateEdge " + Theme.plateEdge + " look " + (Theme.lookMagma ? "magma" : "ice"));
    } }
}
