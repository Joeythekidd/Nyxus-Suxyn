// Nyxus Suxyn — PowerCard: the power menu's card (lane 4, 2026-11-28). No approved picture exists; it is
// built from the written rules: floating glass (StartSlab + the toast's lip and rule), r3, s6 padding,
// rows of 52 with a 32 glyph plate (the flyout's row language), accent/danger hover tint, UI face.
// Every action is a row. Lock and Sleep act at once; Log out / Restart / Shut down ask INLINE: the row
// turns into the question with a Cancel and the action button (Enter confirms, Esc cancels).
// Keys: Up/Down/Tab/Home/End move, Enter/Space does, Esc cancels a question first, closes second.
pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: pc
    property var actions: []
    property bool shown: false
    property int kb: 0
    property int pending: -1
    signal run(var action)
    signal closeRequested()

    readonly property string symDir: "file:///usr/share/icons/Papirus/16x16/symbolic/"
    readonly property var symMap: ({
        "lock": "actions/system-lock-screen-symbolic", "sleep": "actions/system-suspend-symbolic",
        "hibernate": "actions/system-hibernate-symbolic", "logout": "actions/system-log-out-symbolic",
        "restart": "actions/system-reboot-symbolic", "shutdown": "actions/system-shutdown-symbolic" })

    width: Theme.wMenu + 100
    height: col.implicitHeight + 2 * Theme.s6
    opacity: shown ? 1 : 0
    focus: shown
    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
    onShownChanged: { kb = 0; pending = -1; }

    function activate(i) {
        if (i < 0 || i >= actions.length) return;
        var a = actions[i];
        if (a.confirm && pending !== i) { pending = i; kb = i; return; }
        pending = -1;
        pc.run(a);
    }
    function step(d) {
        var n = actions.length; if (n === 0) return;
        kb = (kb + d + n) % n;
        if (pending >= 0 && pending !== kb) pending = -1;
    }
    Keys.onEscapePressed: { if (pending >= 0) pending = -1; else pc.closeRequested(); }
    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onTabPressed: step(1)
    Keys.onBacktabPressed: step(-1)
    Keys.onReturnPressed: activate(kb)
    Keys.onEnterPressed: activate(kb)
    Keys.onSpacePressed: activate(kb)
    Keys.onPressed: function (e) {
        if (e.key === Qt.Key_Home) { kb = 0; pending = -1; e.accepted = true; }
        else if (e.key === Qt.Key_End) { kb = actions.length - 1; pending = -1; e.accepted = true; }
    }

    StartSlab { anchors.fill: parent; anchors.margins: 1; cornerRadius: Theme.r3; floorOn: true; seam: true }
    GlassEdgeFine {
        anchors.fill: parent
        radiusTL: Theme.r3; radiusTR: Theme.r3; radiusBR: Theme.r3; radiusBL: Theme.r3
        edging: 0.22; body: 0; wash: 0; glaze: 0; bleed: 0
    }
    SmoothRect { anchors.fill: parent; radius: Theme.r3; color: "transparent"; border.width: 1
        border.color: Theme.soften(Theme.lookLayer[5], 0.72) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // clicks on the card do not close

    Column {
        id: col
        x: Theme.s6; y: Theme.s6; width: parent.width - 2 * Theme.s6
        spacing: Theme.s2
        Text { text: qsTr("Power"); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold; renderType: Theme.textCrisp; bottomPadding: Theme.s3 }
        Repeater {
            model: pc.actions
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool asking: pc.pending === row.index
                readonly property bool hot: pc.kb === row.index || rHov.hovered
                readonly property bool risky: row.modelData.confirm === true
                width: col.width; height: 52
                SmoothRect {
                    anchors.fill: parent; radius: Theme.r2
                    color: row.asking ? Theme.soften(Theme.danger, 0.16)
                           : (row.hot ? Theme.soften(row.risky ? Theme.danger : Theme.accent, 0.16) : "transparent")
                    border.width: row.hot || row.asking ? 1 : 0
                    border.color: row.asking ? Theme.soften(Theme.danger, 0.45) : Theme.soften(Theme.lookSeam, 0.5)
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }
                HoverHandler { id: rHov; cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: if (hovered) { pc.kb = row.index; if (pc.pending >= 0 && pc.pending !== row.index) pc.pending = -1; } }
                TapHandler { enabled: !row.asking; onTapped: pc.activate(row.index) }
                SmoothRect {
                    x: Theme.s4; y: 10; width: 32; height: 32; radius: Theme.r1
                    color: row.asking ? Theme.soften(Theme.danger, 0.30) : Theme.soften(Theme.accent, 0.20)
                    border.width: 1; border.color: Theme.soften(Theme.lookSeam, 0.5)
                    Image { id: gIm; anchors.centerIn: parent; width: 16; height: 16; visible: false
                        source: pc.symDir + (pc.symMap[row.modelData.icon] || "") + ".svg"
                        sourceSize: Qt.size(32, 32); fillMode: Image.PreserveAspectFit }
                    ShaderEffect { anchors.centerIn: parent; width: 16; height: 16
                        property variant src: gIm
                        property color tint: row.asking || (row.risky && row.hot) ? Theme.danger : Theme.text
                        fragmentShader: Qt.resolvedUrl("shaders/icontint.frag.qsb") }
                }
                Column {
                    x: Theme.s4 + 32 + Theme.s4; y: Math.round((row.height - height) / 2)
                    width: row.width - x - (row.asking ? 188 : Theme.s6)
                    Text { width: parent.width; elide: Text.ElideRight; renderType: Theme.textCrisp
                        text: row.asking ? qsTr("%1 now?").arg(row.modelData.label) : row.modelData.label
                        color: row.asking ? Theme.danger : Theme.text
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody; lineHeightMode: Text.FixedHeight; lineHeight: 20 }
                    Text { width: parent.width; elide: Text.ElideRight; renderType: Theme.textCrisp
                        text: row.asking ? qsTr("Unsaved work will be lost") : row.modelData.sub
                        color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        lineHeightMode: Text.FixedHeight; lineHeight: 14 }
                }
                Row {
                    visible: row.asking; spacing: Theme.s2
                    x: row.width - width - Theme.s4; y: Math.round((row.height - height) / 2)
                    SetButton { text: qsTr("Cancel"); small: true; ghost: true; onClicked: pc.pending = -1 }
                    SetButton { text: row.modelData.label; small: true; primary: true
                        onClicked: pc.activate(row.index) }
                }
            }
        }
        Text { text: pc.pending >= 0 ? qsTr("Esc cancels") : qsTr("Esc closes"); color: Theme.textDim
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp; topPadding: Theme.s3 }
    }
}
