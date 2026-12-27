pragma ComponentBehavior: Bound
// Nyxus Suxyn — last-resort page when a catalog key has no QML file.
// Owner 2026-08-19: ONE glass Settings. This file does not launch GTK
// nyxus-settings and does not open a terminal. The catalog only lists
// pages that exist, so this Loader target should stay unreachable.
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: page.entry ? page.entry.title : qsTr("Settings")
    blurb: page.entry ? page.entry.blurb : ""

    ownStage: true

    // ══ THE EMPTY FRAME (T-0146): what the page opens on ═════════════════════════════════════════
    // A page that is not there has a face too: the frame where it would stand, hollow, with what the catalogue
    // really holds for it (its name, its key, the file it names) and the one way out.
    readonly property string wantedKey: page.entry && page.entry.key ? String(page.entry.key) : ""
    readonly property string wantedFile: page.entry && page.entry.page ? String(page.entry.page) : ""
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Missing page")
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 2 : 1
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                // where the page would stand: only its outline, and the lines it does not have
                SetHero.Plate {
                    hollow: true
                    Layout.preferredWidth: stage.wide ? 232 : -1
                    Layout.fillWidth: !stage.wide
                    Layout.preferredHeight: 136
                    Accessible.ignored: true
                    Column {
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        spacing: Theme.s5
                        SetHero.Tag { text: qsTr("Not built") }
                        Repeater {
                            model: 4
                            SetHero.Rule { required property int index; width: Math.round(parent.width * (0.9 - 0.17 * index)); half: true; strength: 0.34 - 0.06 * index }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s6
                    SetHero.Words {
                        tone: "dim"
                        kicker: qsTr("Not in this Settings")
                        title: page.entry ? String(page.entry.title) : qsTr("Settings")
                        sub: qsTr("This page has not been built yet") + " · " + qsTr("There is nothing to change here")
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        SetHero.Pill { visible: page.wantedKey !== ""; label: qsTr("Page"); value: page.wantedKey }
                        SetHero.Pill { label: qsTr("State"); value: page.wantedFile !== "" && page.wantedFile !== "SetPagePending.qml" ? page.wantedFile : qsTr("Missing"); tone: "warn"; hollow: true }
                    }
                    SetButton { text: qsTr("Back to Settings home"); icon: "home"; primary: true; onClicked: Bus.openSettings("") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Pending")
        icon: "warn"
        status: qsTr("Not built")
        level: -1
        live: qsTr("no page yet")
        readouts: [
            { label: qsTr("Page"), value: page.entry ? String(page.entry.title) : "—" },
            { label: qsTr("State"), value: qsTr("Missing") }
        ]
    }

    // BATCH 5 (2026-11-28): the one row here read "Settings home · This page is not available yet"
    // with a chevron, so the way out was labelled as the dead end (grammar 9c: a row that leads
    // somewhere says where). What is missing is said once, as a plain row with no action; the way
    // back is its own row, named for where it goes.
    SetCard {
        heading: qsTr("Not in this Settings")
        tone: page.tone
        note: qsTr("This page has not been built yet.")

        SetRow {
            icon: "doc"
            title: qsTr("This page has not been built yet")
            sub: qsTr("There is nothing to change here")
        }

        SetRow {
            icon: "home"
            title: qsTr("Back to Settings home")
            sub: qsTr("Every page that is built starts from there")
            navigates: true
            onActivated: Bus.openSettings("")
        }
    }
}
