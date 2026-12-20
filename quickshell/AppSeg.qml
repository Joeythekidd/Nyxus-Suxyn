import QtQuick

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppSeg — a SEGMENTED CHOICE for an app toolbar: Month / Week / Day / Agenda,
// Fit / 1:1, and every other "pick exactly one of these" an app had built out
// of a run of look-alike buttons.
//
// WHAT IT REPLACES. Viewer's toolbar is seventeen buttons in one Flow and
// Calendar's is ten, and every one of them — step back, pick a view, toggle a
// panel, delete the file — is the same pill at the same size with the same
// weight. The reader has nothing to group by, so the row reads as a wall. The
// shell never does that: Settings puts a one-of-N choice in a segmented
// control (SetChoice's `segRow`) and leaves buttons for things that HAPPEN.
//
// The paint here is SetChoice's segment paint, token for token, so a view
// switcher in Calendar and a choice on a Settings page are the same control:
//   chosen   ground accent @ 0.30 · edge accent @ 0.90 · label DemiBold
//   rest     ground textDim @ 0.08 · edge lookSeam @ 0.60
//   hover    ground textDim @ aRim · edge lookSeam @ aFocus
//   type     Theme.fNum / Theme.tLabel
//   focus    a 2 px Theme.tokenAccentInteractive @ aFocus ring around the run
//
//   AppSeg { options: [{ value: "month", label: qsTr("Month") }, ...]
//            value: win.view; onSelected: win.view = v }
FocusScope {
    id: seg

    property var options: []
    property var value: undefined
    property bool small: false
    property bool tight: false            // six or more segments in a narrow window: 8 px a side instead of 12
    signal selected(var v)

    readonly property int segH: seg.small ? Theme.instBtnHSm : Theme.instBtnH
    activeFocusOnTab: true
    // B7: the focused control reads as the chosen option ("Month, radio button, checked, 1 of 4"); each chip is
    // a radio button of its own for a reader that walks the children.
    readonly property int _idx: { var o = seg.options || []; for (var k = 0; k < o.length; k++) if (o[k].value === seg.value) return k; return -1; }
    Accessible.role: Accessible.RadioButton
    Accessible.name: seg._idx >= 0 ? String(seg.options[seg._idx].label) : ""
    Accessible.description: seg._idx >= 0 ? qsTr("%1 of %2").arg(seg._idx + 1).arg(seg.options.length) : ""
    Accessible.checkable: true
    Accessible.checked: seg._idx >= 0
    Accessible.focusable: true

    implicitWidth: row.implicitWidth
    implicitHeight: seg.segH

    function _step(d) {
        var o = seg.options || [];
        if (o.length === 0) return;
        var i = 0;
        for (var k = 0; k < o.length; k++) if (o[k].value === seg.value) i = k;
        var n = (i + d + o.length) % o.length;
        seg.selected(o[n].value);
    }
    Keys.onLeftPressed: seg._step(-1)
    Keys.onRightPressed: seg._step(1)

    // Midnight Ink .seg: the track is a small well, the chosen segment a raised tile with a thin ice underline
    MatteWell { mx: Theme.mx; visible: Theme.rose; x: -3; y: row.y - 3; width: row.width + 6; height: row.height + 6; radius: Theme.r1 + 3; grain: false }
    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s2
        height: seg.segH

        Repeater {
            model: seg.options
            delegate: RoseFace {
                id: chip
                required property var modelData
                on: chip.modelData.value === seg.value
                asRow: Theme.rose; rowMarker: false; roseRadius: Theme.r1
                hot: chip.lit; pressed: chipTap.pressed; small: true
                readonly property bool lit: chipHov.hovered || chipTap.pressed
                width: 2 * Math.ceil((chipText.implicitWidth
                                      + (seg.tight ? 8 : seg.small ? Theme.s5 : Theme.s6) * 2 - 4) / 2)
                height: row.height
                radius: Theme.r1
                // 12-11 THREE BLACKS: the chosen segment is the RAISED black with the cream rim; the rest sit clear on the
                // Deep track and take Raised under the pointer
                color: Theme.threeBlacks ? (chip.on || chip.lit ? Theme.tbRaisedTop : "transparent")
                     : chip.on ? Theme.soften(Theme.accent, 0.30)
                               : Theme.soften(Theme.swLabel, chip.lit ? Theme.aRim : 0.08)
                border.width: Theme.mxBleed ? 0 : 1
                border.color: Theme.threeBlacks ? (chip.on ? Theme.tbOnFlat : chip.lit ? Theme.tbEdgeRaised : "transparent") : chip.on ? Theme.soften(Theme.weave, 0.8)     // copper weave: the chosen segment's edge
                                      : Theme.soften(Theme.uiSeam, chip.lit ? Theme.aFocus : 0.6)
                Text {
                    id: chipText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: chip.modelData.label
                    color: Theme.mxBleed ? (chip.on ? Theme.mbW : chip.lit ? Theme.mbT1 : Theme.mbT2) : !Theme.rose ? Theme.textValue : chip.on ? Theme.roseWhite : chip.lit ? Theme.textValue : Theme.textSoft
                    style: Theme.rose && chip.on ? Text.Raised : Text.Normal
                    styleColor: Theme.roseShadowInk
                    font.family: Theme.mxBleed ? Theme.fUi : Theme.fNum
                    font.pixelSize: Theme.tLabel
                    font.weight: Theme.rose ? Font.Medium : chip.on ? Font.DemiBold : Font.Normal     // ROSE: one weight, nothing shifts
                    renderType: Theme.textCrisp
                }
                Rectangle { visible: Theme.rose && chip.on && !Theme.threeBlacks && !Theme.mxBleed; x: 8; y: parent.height - 4; width: parent.width - 16; height: 2; radius: 1; color: Theme.accentIceDim }
                SwaMark { on: chip.on; side: "top"; inset: seg.tight ? 2 : 4 }      // bleed: the chosen word is white and carries the point
                Accessible.role: Accessible.RadioButton
                Accessible.name: chip.modelData.label
                Accessible.checkable: true
                Accessible.checked: chip.on
                Accessible.onPressAction: seg.selected(chip.modelData.value)
                // 12-11 CRYSTAL OVER (owner ref: the dark glass menu): the chosen segment is a crystal pill - the Raised
                // black under clear glass with the cream on-rim - in its Deep track
                Loader { active: !Theme.mxBleed && Theme.threeBlacks && Theme.litRims && chip.on && !(Theme.rose && Theme.crystalCover && Theme.crystalCoverSeg); visible: active; anchors.fill: parent
                    sourceComponent: LitRim { mx: Theme.mx; radius: chip.radius; on: true } }
                Loader { active: !Theme.mxBleed && Theme.rose && Theme.threeBlacks && Theme.crystalCover && Theme.crystalCoverSeg && chip.on; visible: active; anchors.fill: parent
                    sourceComponent: CrystalCover { mx: Theme.mx; radius: chip.radius; on: true; sweepDepth: 0.25; sweepX: 0.06 } }
                HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: chipTap; onTapped: seg.selected(chip.modelData.value) }
            }
        }
    }

    RoseRing {
        shown: seg.activeFocus
        anchors.fill: row
        gap: 3; ringRadius: Theme.r1 + 3
        today: Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave
    }
}
