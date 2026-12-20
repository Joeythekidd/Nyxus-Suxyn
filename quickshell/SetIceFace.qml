// Nyxus Suxyn — SetIceFace, as a row (redesign build phase, 2026-11-28).
//
// This was the etched "face" tile: a chamfered plate with a small-caps kicker, a big reading in
// the display face, a caption, a detail line and a fill bar - 111 of them across 15 Settings
// pages (every Wi-Fi network, every Bluetooth device, every drive, every status fact). The
// approved pages have ONE card pattern, the row (StRow), and their network list is rows:
// "xfinitywifi / Open · good signal ›" (StSettingsNetwork).
//
// So a face is now that row. Nothing a page wrote had to change:
//   caption  -> the row's title          kicker + detail -> its caption line
//   reading  -> the value on the right   fillPct         -> the hairline meter
//   selected -> the row is marked (accent edge)          interactive -> it can be activated
import QtQuick
import QtQuick.Layouts

SetRow {
    id: face

    property string kicker: ""
    property string reading: ""
    property color readingTint: "transparent"
    property string caption: ""
    property string detail: ""
    property real fillPct: -1
    property bool selected: false
    property bool attention: false
    property bool interactive: false
    property bool compact: false
    property bool hovered: false
    signal paintIgnite()
    signal paintWake()

    // "ETHERNET" -> "Ethernet": the kicker was set in capitals for the tile's small caps
    function _plain(s) {
        var t = String(s || "");
        if (t === "" || t !== t.toUpperCase()) return t;
        return t.charAt(0) + t.substring(1).toLowerCase();
    }

    // Which of the two is the NAME. A face was written as a small label (kicker) over a line
    // (caption). When the caption is a sentence, or a path, the label is the name and the sentence
    // is what the approved row carries as its one caption line ("Walking" / "The arrows walk the
    // grid…"). When the caption is itself a short name ("Battery health"), it stays the title.
    // Four words or more is a sentence too ("Nothing is reading your location" was standing as
    // the title over the caption "Auto zone": the page verifier, rightly, called it reversed).
    readonly property bool captionIsSentence: face.kicker !== "" && face.caption !== ""
                                              && (face.caption.length > 44 || face.caption.charAt(0) === "/"
                                                  || face.caption.trim().split(/\s+/).length >= 4)
    title: face.caption === "" ? face._plain(face.kicker)
         : face.captionIsSentence ? face._plain(face.kicker) : face.caption
    sub: {
        var bits = [];
        if (face.captionIsSentence) bits.push(face.caption);
        else if (face.caption !== "" && face.kicker !== "") bits.push(face._plain(face.kicker));
        if (face.detail !== "") bits.push(face.detail);
        return bits.join(" · ");
    }
    // A reading that is a shouted status word ("READY", "FOUND", "ON") is written in normal case,
    // like every other value on these pages; initialisms stay as they are.
    readonly property var _keep: ["UEFI", "TPM", "USB", "SSD", "HDMI", "UTC", "GMT", "VPN", "DNS", "IP", "MAC", "AUR", "CPU",
                                  "GPU", "RAM", "LUKS", "BIOS", "NVME", "AM", "PM", "OK", "ID", "D-BUS", "ICC", "PDF", "KDE", "IPC"]
    function _value(s) {
        var t = String(s || "");
        if (t === "" || t !== t.toUpperCase() || !/[A-Z]{2,}/.test(t)) return t;
        var words = t.split(" "), out = [];
        for (var i = 0; i < words.length; i++) {
            var w = words[i];
            if (face._keep.indexOf(w) >= 0 || !/^[A-Z][A-Z'-]*$/.test(w)) out.push(w);
            else out.push(i === 0 ? w.charAt(0) + w.substring(1).toLowerCase() : w.toLowerCase());
        }
        return out.join(" ");
    }
    valueText: face._value(face.reading)
    meter: face.fillPct >= 0 ? Math.max(0, Math.min(1, face.fillPct / 100)) : -1
    // the icon is chosen from what the face is about: its kicker, then its caption
    icon: ""
    readonly property string _about: face.kicker + " " + face.caption
    navigates: face.interactive
    chevron: face.interactive && !face.selected

    Accessible.role: face.interactive ? Accessible.Button : Accessible.StaticText
    Accessible.checkable: face.interactive
    Accessible.checked: face.selected
    Accessible.name: [face.kicker, face.reading, face.caption, face.detail]
                     .filter(function (s) { return s && s !== ""; }).join(" · ")

    // the chosen one of a set (the network you are on, the device that is the output)
    // The chosen one of several (an output, a style) is marked the way the approved index marks
    // its current entry: a warm wash and an accent bar on the left. Pages also set `selected` on
    // plain status rows to mean "this is on"; those are not choices and get no mark (it drew a
    // glowing outline round half the rows of some pages). `attention` drew a pulsing dot in the
    // corner; the approved rows have none.
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): the chosen one = the deepest pool + a white point
    Loader { active: Theme.mxBleed && face.selected && face.interactive; visible: active; parent: face; z: 5; anchors.fill: parent
        sourceComponent: MbPool { kind: "deep"; radius: Theme.r2; wear: false; feather: Theme.mbRow } }
    Loader { active: Theme.mxBleed && face.selected && face.interactive; visible: active; parent: face; z: 6; anchors.verticalCenter: parent.verticalCenter; x: parent.width - Theme.s6 - 5
        sourceComponent: MbDot { } }
    Loader { active: face.selected && face.interactive && !Theme.mxBleed; visible: active; parent: face; z: 5; anchors.fill: parent
        sourceComponent: SmoothRect {
            radius: Theme.r2
            color: Theme.rose ? "transparent" : Theme.soften(Theme.accent, 0.10)
            // ROSE: the chosen one is lit from below (light only: the row's glass stays its body)
            RimLight { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; radius: Theme.r2; body: false; on: true; spill: 0; ignite: false; opacity: 0.55 }
        } }
    Rectangle {
        parent: face
        z: 6
        visible: face.selected && face.interactive && !Theme.rose && !Theme.mxBleed
        x: 0; y: Theme.s5; width: 3; height: parent.height - 2 * Theme.s5; radius: 1.5
        color: Theme.accInk
    }
}
