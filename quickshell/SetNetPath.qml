pragma ComponentBehavior: Bound
// SetNetPath.qml - net-path-1212: the Network page's centre-piece. The way out, drawn: this computer, the router, the
// internet, joined by ONE line of light. The light runs as far as the connection really reaches and stops where it
// breaks, so the picture answers "where is the fault?" at a glance:
//   not joined to anything            the line never leaves this computer
//   joined, no way out / sign-in      the line reaches the router and stops part-way to the internet, at a hot point
//   online                            the line runs the whole way, to the one white point at the internet
// The first stretch carries the link itself: on Wi-Fi its light is as strong as the signal; by cable it is full.
// Every value is one the page already has (the active connection's details and the sign-in check): nothing is
// probed, pinged or sent anywhere by this part. Nothing here animates.
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: np
    property bool up: false            // joined to a network (Wi-Fi or cable)
    property bool wired: false
    property real quality: 0           // Wi-Fi signal 0..1
    property string linkName: ""       // the network's name
    property string rate: ""           // as the connection reports it, starting with the number ("866 Mb/s", "1200.9 MBit/s")
    property string address: ""        // this computer's address
    property string gateway: ""        // the router's address
    property var names: []             // the name servers
    property string reach: ""          // "online" | "portal" | "limited" | "" (the sign-in check has not answered, or is off)
    property bool airplane: false
    // The address and the router come from one reading. Without its answer they are not known: that is neither "no way out" nor
    // "no address" (VER-0568). What the sign-in check says still counts, it is another reading.
    property bool known: true
    property bool failed: false        // that reading came to nothing; else it is still under way

    readonly property bool unread: np.up && !np.known
    readonly property bool routed: np.up && (np.known ? np.gateway !== "" : np.reach !== "")
    readonly property bool online: np.routed && np.reach === "online"
    readonly property bool broken: np.routed && (np.reach === "portal" || np.reach === "limited")
    readonly property bool unchecked: np.routed && !np.online && !np.broken      // a way out exists; nobody has tested past it
    readonly property string verdict: np.airplane ? qsTr("Airplane mode: every radio is off")
        : !np.up ? qsTr("Not joined to a network")
        : np.unread && np.reach === "" ? (np.failed ? qsTr("Joined. The way out could not be read") : qsTr("Joined. Reading the way out…"))
        : np.unread && np.reach === "limited" ? qsTr("Joined, but nothing reaches the internet")
        : !np.routed ? qsTr("Joined, but the network gave no way out")
        : np.reach === "portal" ? qsTr("The network wants a sign-in before it lets you out")
        : np.reach === "limited" ? qsTr("The router answers, but nothing reaches the internet")
        : np.online ? qsTr("Online, all the way") : qsTr("Connected through the router")

    readonly property string notRead: np.failed ? qsTr("Not known") : qsTr("Reading…")

    // the three stations along the line, in item units
    readonly property real x1: Math.round(np.width * 0.12)
    readonly property real x2: Math.round(np.width * 0.50)
    readonly property real x3: Math.round(np.width * 0.88)
    readonly property real lineY: 40
    readonly property real box: 46      // a station's picture box

    implicitHeight: 142
    Accessible.role: Accessible.Indicator
    Accessible.name: qsTr("The way out to the internet")
    Accessible.description: np.verdict

    Canvas {
        id: cv
        anchors.fill: parent
        property bool up_: np.up; onUp_Changed: requestPaint()
        property bool wired_: np.wired; onWired_Changed: requestPaint()
        property real q_: np.quality; onQ_Changed: requestPaint()
        property bool routed_: np.routed; onRouted_Changed: requestPaint()
        property string reach_: np.reach; onReach_Changed: requestPaint()
        property bool unread_: np.unread; onUnread_Changed: requestPaint()
        property color light: Theme.mbW; onLightChanged: requestPaint()
        property color ink1: Theme.mbW; onInk1Changed: requestPaint()      // this computer, the router, the internet: white (T-0185)
        property color ink2: Theme.mbW; onInk2Changed: requestPaint()
        property color ink3: Theme.mbW; onInk3Changed: requestPaint()
        property color hotInk: Theme.lmHot; onHotInkChanged: requestPaint()
        property color trk: Theme.mbTrk; onTrkChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            if (width < 240) return;
            var W = function (a) { return MbPaint.css(cv.light, a); }, y = np.lineY, h = np.box / 2;
            var a1 = np.x1 + h + 8, b1 = np.x2 - h - 8, a2 = np.x2 + h + 8, b2 = np.x3 - h - 8;
            function track(xa, xb) { g.fillStyle = MbPaint.css(cv.trk, 1); g.fillRect(xa, y - 1, xb - xa, 2); }
            function lit(xa, xb, s0, s1) {
                var gr = g.createLinearGradient(xa, 0, xb, 0);
                gr.addColorStop(0, W(s0)); gr.addColorStop(1, W(s1));
                g.fillStyle = gr; g.fillRect(xa, y - 1, xb - xa, 2);
            }
            function point(x, hot) { g.fillStyle = hot ? MbPaint.css(cv.hotInk, 1) : W(1); g.beginPath(); g.arc(x, y, 3.5, 0, 2 * Math.PI); g.fill(); }
            // the two stretches
            track(a1, b1); track(a2, b2);
            var s = np.wired ? 1 : 0.35 + 0.65 * Math.max(0, Math.min(1, np.quality));
            if (np.up) lit(a1, b1, 0.28 * s, s);
            if (np.online) lit(a2, b2, 0.55, 1);
            else if (np.unchecked) lit(a2, b2, 0.3, 0.3);          // a way out, not tested: an even, quiet line, no claim
            else if (np.broken) {
                var stop = a2 + (b2 - a2) * 0.42, gr2 = g.createLinearGradient(a2, 0, stop, 0);
                gr2.addColorStop(0, W(0.55)); gr2.addColorStop(Theme.lmTwoTone ? Theme.lmBlendFrom : 1, W(0.9)); gr2.addColorStop(1, MbPaint.css(cv.hotInk, 1));
                g.fillStyle = gr2; g.fillRect(a2, y - 1, stop - a2, 2);
                point(stop, true);
            }
            // the stations: thin line pictures; one the light has not reached is only faint
            g.lineWidth = 1.4; g.lineCap = "round"; g.lineJoin = "round";
            function ink(on, c) { g.strokeStyle = MbPaint.css(c, on ? 0.9 : 0.32); g.fillStyle = g.strokeStyle; }
            // this computer: a screen on its base
            ink(true, cv.ink1);
            MbPaint.rrect(g, np.x1 - 15, y - 13, 30, 20, 3); g.stroke();
            g.beginPath(); g.moveTo(np.x1 - 21, y + 12); g.lineTo(np.x1 + 21, y + 12); g.stroke();
            // the router: a low box, two aerials, three lamps
            ink(np.routed, cv.ink2);
            MbPaint.rrect(g, np.x2 - 18, y - 1, 36, 13, 3); g.stroke();
            g.beginPath(); g.moveTo(np.x2 - 11, y - 1); g.lineTo(np.x2 - 14, y - 14); g.moveTo(np.x2 + 11, y - 1); g.lineTo(np.x2 + 14, y - 14); g.stroke();
            for (var i = -1; i <= 1; i++) { g.beginPath(); g.arc(np.x2 + i * 7, y + 5.5, 1.2, 0, 2 * Math.PI); g.fill(); }
            // the internet: a globe
            ink(np.online, cv.ink3);
            if (np.unchecked) { g.strokeStyle = MbPaint.css(cv.ink3, 0.55); }
            g.beginPath(); g.arc(np.x3, y, 15, 0, 2 * Math.PI); g.stroke();
            g.beginPath(); g.moveTo(np.x3 - 15, y); g.lineTo(np.x3 + 15, y); g.stroke();
            g.save(); g.translate(np.x3, y); g.scale(0.45, 1); g.beginPath(); g.arc(0, 0, 15, 0, 2 * Math.PI); g.restore(); g.stroke();
            // the one point of light: where the way out ends
            if (np.online) point(b2 + 1, false);
            else if (!np.broken && np.up && !np.unread) point(b1 + 1, false);
        }
    }

    // what each stretch is, written over it
    MbT {
        x: Math.round((np.x1 + np.x2) / 2 - width / 2); y: np.lineY - 24
        px: 10.5; tone: np.up ? 1 : 3
        text: !np.up ? (np.airplane ? qsTr("radios off") : qsTr("not joined"))
            : [np.wired ? qsTr("Cable") : qsTr("Wi-Fi"), np.wired ? "" : qsTr("%1%").arg(Math.round(np.quality * 100)), np.rate !== "" ? qsTr("%1 Mb/s").arg(Math.round(parseFloat(np.rate))) : ""].filter(function (s) { return s !== ""; }).join(" · ")
    }
    MbT {
        x: Math.round((np.x2 + np.x3) / 2 - width / 2); y: np.lineY - 24
        px: 10.5
        color: np.broken ? Theme.lmHot : np.online ? Theme.mbT1 : Theme.mbT3
        text: np.online ? qsTr("online") : np.reach === "portal" ? qsTr("sign-in needed") : np.reach === "limited" ? qsTr("no internet") : np.routed ? qsTr("not tested") : np.unread && np.failed ? qsTr("not known") : ""
    }

    // the stations, named, with their own reading under the name
    Repeater {
        model: [
            { x: np.x1, k: qsTr("This computer"), v: np.unread ? np.notRead : np.address !== "" ? np.address : (np.up ? qsTr("no address yet") : "—"), n: np.linkName },
            { x: np.x2, k: qsTr("Router"), v: np.unread ? np.notRead : np.gateway !== "" ? np.gateway : (np.up ? qsTr("no way out") : "—"), n: np.routed && !np.unread ? qsTr("the way out") : "" },
            { x: np.x3, k: qsTr("Internet"), v: np.online ? qsTr("Reached") : np.reach === "portal" ? qsTr("Behind a sign-in") : np.reach === "limited" ? qsTr("Not reached") : np.unchecked ? qsTr("Not tested") : np.unread && np.failed ? qsTr("Not known") : "—",
              n: np.names.length ? qsTr("names from %1").arg(String(np.names[0])) : "" }
        ]
        delegate: Column {
            id: st
            required property var modelData
            x: Math.round(st.modelData.x - width / 2); y: np.lineY + 30
            width: Math.min(np.width * 0.3, 220)
            spacing: Theme.s1
            MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; px: 10; tone: 3; caps: true; track: 0.12; text: st.modelData.k }
            MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle; px: 13; tone: st.modelData.v === "—" ? 3 : 0; text: st.modelData.v }
            MbT { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; px: 10; tone: 3; text: st.modelData.n; visible: text !== "" }
        }
    }
}
