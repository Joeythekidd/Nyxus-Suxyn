pragma ComponentBehavior: Bound
// SetSecuritySetup.qml - security-home-1212: the protection walk-through. One protection per step, in plain words:
// what it is for, what on does, what off means, how it stands now, and the choice. The last step lists what would
// change and asks once. It changes nothing by itself: the page gets the choices in `finished` and does the work,
// with the same password prompt its own switches use.
//
// It never offers to start the endpoint protection engine: that step is a report only (the owner starts it himself).
//
//   steps   [{ id, glyph, title, why, kind: "switch" | "pick" | "info",
//              now (bool, switch), rec (bool, switch), optional (bool), onLine, offLine,       // switch
//              options [{ value, label, more }], def,                                           // pick
//              lines [text], link, linkText }]                                                // info
//   busy / problem   the page's apply is running / what it answered when it failed
import QtQuick
import QtQuick.Layouts

Item {
    id: su
    property var steps: []
    property int at: 0
    property bool busy: false
    property string problem: ""
    property var picks: ({})
    signal finished(var picks)
    signal closed()
    signal linked(string key)

    readonly property int total: su.steps.length + 1                 // the steps and the summary
    readonly property bool onSummary: su.at >= su.steps.length
    readonly property var step: su.onSummary ? null : su.steps[su.at]

    function reset() {
        var p = {};
        for (var i = 0; i < su.steps.length; ++i) {
            var s = su.steps[i];
            if (s.kind === "switch") p[s.id] = (s.optional === true) ? s.now === true : (s.rec !== false);
            else if (s.kind === "pick") p[s.id] = s.def;
        }
        su.picks = p;
        su.at = 0;
    }
    function choose(id, v) {
        var p = {};
        for (var k in su.picks) p[k] = su.picks[k];
        p[id] = v;
        su.picks = p;
    }
    // what would change: [{ title, from, to, off }]
    readonly property var changes: {
        var out = [];
        for (var i = 0; i < su.steps.length; ++i) {
            var s = su.steps[i];
            if (s.kind === "switch" && su.picks[s.id] !== undefined && su.picks[s.id] !== (s.now === true))
                out.push({ title: s.title, from: s.now === true ? qsTr("On") : qsTr("Off"),
                           to: su.picks[s.id] ? qsTr("On") : qsTr("Off"), off: !su.picks[s.id] });
            else if (s.kind === "pick" && su.picks[s.id] !== undefined && String(su.picks[s.id]) !== "later") {
                var lab = "";
                for (var j = 0; j < s.options.length; ++j)
                    if (String(s.options[j].value) === String(su.picks[s.id])) lab = String(s.options[j].label);
                out.push({ title: s.title, from: "", to: lab, off: false });
            }
        }
        return out;
    }
    property int bodyH: 228
    readonly property bool asksPassword: su.changes.some(function (c) { return String(c.from) !== ""; })
    readonly property bool turnsOff: su.changes.some(function (c) { return c.off; })

    Component.onCompleted: su.reset()
    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.s5
    Keys.onEscapePressed: su.closed()

    ColumnLayout {
        id: col
        x: Theme.s6; y: Theme.s5
        width: su.width - 2 * Theme.s6
        spacing: Theme.s5

        // where you are
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            MbT { px: 11; tone: 2; track: 0.14; caps: true
                  text: su.onSummary ? qsTr("Last step") : qsTr("Step %1 of %2").arg(su.at + 1).arg(su.total) }
            Row {
                spacing: 4
                Layout.alignment: Qt.AlignVCenter
                Repeater {
                    model: su.total
                    Rectangle {
                        required property int index
                        width: index === su.at ? 22 : 10; height: 3; radius: 1.5; antialiasing: true
                        color: index === su.at ? Theme.lmA(0.92) : Theme.mbA(index < su.at ? 0.55 : 0.16)
                        Behavior on width { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durHover } }
                    }
                }
            }
            Item { Layout.fillWidth: true }
            SetButton { small: true; ghost: true; text: qsTr("Close"); enabled: !su.busy; onClicked: su.closed() }
        }

        // one step
        RowLayout {
            visible: !su.onSummary
            Layout.fillWidth: true
            Layout.minimumHeight: su.bodyH             // every step the same height: Back and Next never move
            spacing: Theme.s6
            SetDisc { Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 44; Layout.preferredHeight: 44; size: 44
                      glyph: su.step ? String(su.step.glyph || "shield") : "shield" }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s3
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    MbT { px: 20; tone: 0; text: su.step ? String(su.step.title) : "" }
                    MbT { visible: su.step !== null && su.step.optional === true; px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("Optional") }
                    Item { Layout.fillWidth: true }
                }
                MbT { Layout.fillWidth: true; Layout.maximumWidth: 640; px: 13; tone: 1; wrapMode: Text.WordWrap
                      text: su.step ? String(su.step.why || "") : "" }

                // a switch step: on and off in plain words, and how it stands now
                ColumnLayout {
                    visible: su.step !== null && su.step.kind === "switch"
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s4
                    RowLayout {
                        spacing: Theme.s4
                        MbDot { hollow: !(su.step && su.step.now === true); tone: su.step && su.step.now === true ? "live" : "plain"; Layout.alignment: Qt.AlignVCenter }
                        MbT { px: 12; tone: 1; text: su.step && su.step.now === true ? qsTr("It is on now") : qsTr("It is off now") }
                    }
                    Row {
                        spacing: Theme.s4
                        Repeater {
                            model: su.step !== null && su.step.kind === "switch"
                                   ? [ { v: true, label: qsTr("On"), sub: String(su.step.onLine || "") },
                                       { v: false, label: qsTr("Off"), sub: String(su.step.offLine || "") } ] : []
                            Item {
                                id: opt
                                required property var modelData
                                readonly property bool chosen: su.step !== null && su.picks[su.step.id] === opt.modelData.v
                                readonly property bool rec: su.step !== null && su.step.optional !== true && su.step.rec === opt.modelData.v
                                width: Math.max(220, Math.min(300, Math.floor((col.width - 44 - Theme.s6 - Theme.s4) / 2)))
                                height: 84
                                MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: oh.hovered && !opt.chosen }
                                Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                            border.width: 1; border.color: Theme.mbA(opt.chosen ? 0.30 : 0.10) }
                                MbMark { on: opt.chosen; under: true }
                                ColumnLayout {
                                    x: Theme.s5; width: parent.width - 2 * Theme.s5; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: Theme.s4
                                        MbT { px: 14; tone: opt.chosen ? 0 : 1; font.weight: Font.DemiBold; text: String(opt.modelData.label) }
                                        MbT { visible: opt.rec; px: 10; tone: 2; track: 0.14; caps: true; text: qsTr("Recommended") }
                                        Item { Layout.fillWidth: true }
                                    }
                                    MbT { Layout.fillWidth: true; px: 11.5; tone: opt.chosen ? 1 : 2; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                          text: String(opt.modelData.sub) }
                                }
                                HoverHandler { id: oh; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: su.choose(su.step.id, opt.modelData.v) }
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: String(opt.modelData.label) + ", " + String(opt.modelData.sub)
                                Accessible.checkable: true
                                Accessible.checked: opt.chosen
                                Accessible.onPressAction: su.choose(su.step.id, opt.modelData.v)
                            }
                        }
                    }
                }

                // a pick step: a short list of what to do
                Column {
                    visible: su.step !== null && su.step.kind === "pick"
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s3
                    Repeater {
                        model: su.step !== null && su.step.kind === "pick" ? su.step.options : []
                        Item {
                            id: pk
                            required property var modelData
                            readonly property bool chosen: su.step !== null && String(su.picks[su.step.id]) === String(pk.modelData.value)
                            width: Math.min(620, col.width - 44 - Theme.s6)
                            height: 52
                            MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: ph.hovered && !pk.chosen }
                            Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                        border.width: 1; border.color: Theme.mbA(pk.chosen ? 0.30 : 0.10) }
                            MbMark { on: pk.chosen }
                            ColumnLayout {
                                x: Theme.s6; width: parent.width - 2 * Theme.s6; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                MbT { Layout.fillWidth: true; px: 13; tone: pk.chosen ? 0 : 1; font.weight: Font.DemiBold; text: String(pk.modelData.label); elide: Text.ElideRight }
                                MbT { visible: text !== ""; Layout.fillWidth: true; px: 11.5; tone: 2; text: String(pk.modelData.more || ""); elide: Text.ElideRight }
                            }
                            HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: su.choose(su.step.id, pk.modelData.value) }
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: String(pk.modelData.label)
                            Accessible.checkable: true
                            Accessible.checked: pk.chosen
                            Accessible.onPressAction: su.choose(su.step.id, pk.modelData.value)
                        }
                    }
                }

                // an info step: what is true, and where it is changed
                ColumnLayout {
                    visible: su.step !== null && su.step.kind === "info"
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s3
                    Repeater {
                        model: su.step !== null && su.step.kind === "info" ? (su.step.lines || []) : []
                        RowLayout {
                            id: il
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            MbDot { hollow: true; tone: "plain"; Layout.alignment: Qt.AlignTop; Layout.topMargin: 5 }
                            MbT { Layout.fillWidth: true; Layout.maximumWidth: 620; px: 12.5; tone: 1; wrapMode: Text.WordWrap; text: String(il.modelData) }
                        }
                    }
                    SetButton {
                        visible: su.step !== null && String(su.step.link || "") !== ""
                        Layout.topMargin: Theme.s3
                        small: true; text: su.step ? String(su.step.linkText || "") : ""
                        onClicked: su.linked(String(su.step.link))
                    }
                }
            }
        }

        // the summary: what would change, asked once
        RowLayout {
            visible: su.onSummary
            Layout.fillWidth: true
            Layout.minimumHeight: su.bodyH
            spacing: Theme.s6
            SetDisc { Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 44; Layout.preferredHeight: 44; size: 44; glyph: "check" }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s3
                MbT { px: 20; tone: 0; text: su.changes.length === 0 ? qsTr("Nothing needs to change") : qsTr("Here is what will change") }
                MbT { Layout.fillWidth: true; Layout.maximumWidth: 640; px: 13; tone: 1; wrapMode: Text.WordWrap
                      text: su.changes.length === 0 ? qsTr("Your choices match how this computer is set already.")
                          : su.asksPassword ? qsTr("Nothing has been changed yet. Protection changes ask for your password once.")
                          : qsTr("Nothing has been changed yet. This needs no password.") }
                Repeater {
                    model: su.changes
                    RowLayout {
                        id: ch
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: Theme.s4
                        MbDot { tone: ch.modelData.off ? "hot" : "live"; Layout.alignment: Qt.AlignVCenter }
                        MbT { px: 13; tone: 0; font.weight: Font.DemiBold; text: String(ch.modelData.title) }
                        MbT { px: 12.5; tone: 1
                              text: String(ch.modelData.from) !== "" ? qsTr("%1 to %2").arg(ch.modelData.from).arg(ch.modelData.to) : String(ch.modelData.to) }
                        Item { Layout.fillWidth: true }
                    }
                }
                RowLayout {
                    visible: su.problem !== ""
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s4
                    MbDot { tone: "bad"; Layout.alignment: Qt.AlignVCenter }
                    MbT { Layout.fillWidth: true; px: 12.5; tone: 0; wrapMode: Text.WordWrap; text: su.problem }
                }
            }
        }

        // back and on
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.s3
            spacing: Theme.s4
            SetButton { text: qsTr("Back"); ghost: true; enabled: su.at > 0 && !su.busy; opacity: su.at > 0 ? 1 : 0.4; onClicked: su.at = Math.max(0, su.at - 1) }
            Item { Layout.fillWidth: true }
            SetButton { visible: !su.onSummary; text: qsTr("Next"); primary: true; onClicked: su.at = Math.min(su.steps.length, su.at + 1) }
            SetButton {
                visible: su.onSummary
                primary: !su.turnsOff
                danger: su.turnsOff
                confirmText: qsTr("Click again · this turns a protection off")
                text: su.changes.length === 0 ? qsTr("Finish") : qsTr("Apply")
                busy: su.busy; busyText: qsTr("Applying…")
                onClicked: su.finished(su.picks)
            }
        }
    }
}
