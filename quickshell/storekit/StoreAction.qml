// StoreAction — the one button an app shows, in whatever state it is in:
//   Install · Checking… · Queued (click: take it out) · Installing / Removing…
//   Update · Open (+ Uninstall when `full`)
// Everything goes through store.request(), which shows the plan and asks.
import ".."
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: act
    property var store: null
    property var app: null
    property bool full: false          // details page: Open AND Uninstall AND Update
    property bool compact: true
    property string srcOverride: ""
    property var pkgsOverride: null
    property bool installedOverride: false
    property bool useOverride: false
    spacing: Theme.s3

    readonly property string js: act.store ? act.store.jobState(act.app) : ""
    readonly property bool inst: act.useOverride ? act.installedOverride : (act.store ? act.store.isInstalled(act.app) : false)
    readonly property var upd: act.store ? act.store.updateFor(act.app) : null
    readonly property string desk: act.store && act.inst ? act.store.desktopOf(act.app) : ""
    readonly property bool working: act.js === "working"

    SetButton {
        visible: act.js === "checking"
        small: act.compact
        busy: true
        busyText: qsTr("Checking…")
        text: qsTr("Checking…")
        enabled: false
    }
    SetButton {
        visible: act.js === "queued"
        small: act.compact
        ghost: true
        icon: "clock"
        text: qsTr("Queued")
        onClicked: act.store.unqueue(act.app.id)
    }
    SetButton {
        visible: act.working
        small: act.compact
        busy: true
        busyText: act.store && act.store.txCur ? (act.store.txCur.action === "remove" ? qsTr("Uninstalling…") : act.store.txCur.action === "update" ? qsTr("Updating…") : qsTr("Installing…")) : qsTr("Working…")
        text: busyText
    }
    SetButton {
        visible: act.js === "" && act.inst && act.desk.length > 0 && (act.full || act.upd === null)
        small: act.compact
        primary: !act.upd
        icon: "play"
        text: qsTr("Open")
        onClicked: act.store.launch(act.app)
    }
    SetButton {
        visible: act.js === "" && act.inst && act.upd !== null
        small: act.compact
        primary: true
        icon: "refresh"
        text: qsTr("Update")
        onClicked: act.store.request(act.app, "update", act.upd ? act.upd.source : "")
    }
    SetButton {
        visible: act.js === "" && act.inst && (act.full || (act.desk.length === 0 && act.upd === null))
        small: act.compact
        ghost: true
        icon: "trash"
        text: qsTr("Uninstall")
        onClicked: act.store.request(act.app, "remove", act.srcOverride, act.pkgsOverride)
    }
    SetButton {
        visible: act.js === "" && !act.inst
        small: act.compact
        primary: !Theme.mxBleed || !act.compact       // one solid-white object per page: a list row's Install is a pool
        icon: "dl"
        text: qsTr("Install")
        enabled: act.store !== null
        onClicked: act.store.request(act.app, "install", act.srcOverride, act.pkgsOverride)
    }
}
