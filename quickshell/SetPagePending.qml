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

    SetInstGeneric {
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
