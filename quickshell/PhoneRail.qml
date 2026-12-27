// PhoneRail.qml — phone-hub-1211, mockup frame 1A: the phone page's device rail, Finder-sidebar style.
// Cable phones first, then the wireless KDE Connect phones the page already lists, then remembered phones that are
// not here now, then "Add a phone". The picked row is a raised plate; a row says what the phone is doing now.
// Keyboard: Up / Down move the pick, the rail is one Tab stop (as a list is in Windows / macOS).
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: rail
    property var kdeDevices: []            // SetPagePhone's KDE Connect list (empty while Phone link is off)
    property bool kdeOn: false
    property bool kdeFailed: false      // the last read of the list failed
    property bool kdeUnread: false      // no answer yet
    property string picked: ""             // "usb:<udid>" | "kde:<id>"
    signal pick(string key)
    readonly property int tick: PhoneHub.seq
    readonly property var cable: { rail.tick; return PhoneHub.devices; }
    readonly property var away: {
        rail.tick;
        var out = [], r = PhoneHub.remembered;
        for (var k in r) if (!PhoneHub.onCable(k)) out.push({ udid: k, info: r[k] });
        out.sort(function (a, b) { return String(b.info.last_seen || "").localeCompare(String(a.info.last_seen || "")); });
        return out;
    }
    readonly property var keys: {
        var k = [];
        for (var i = 0; i < rail.cable.length; i++) k.push("usb:" + rail.cable[i].udid);
        for (var j = 0; j < rail.kdeDevices.length; j++) k.push("kde:" + rail.kdeDevices[j].id);
        for (var m = 0; m < rail.away.length; m++) k.push("usb:" + rail.away[m].udid);
        return k;
    }
    implicitWidth: 176
    implicitHeight: col.implicitHeight
    activeFocusOnTab: true
    Keys.onUpPressed: rail._step(-1)
    Keys.onDownPressed: rail._step(1)
    function _step(d) {
        var i = rail.keys.indexOf(rail.picked);
        var n = Math.max(0, Math.min(rail.keys.length - 1, i + d));
        if (rail.keys.length > 0) rail.pick(rail.keys[n]);
    }
    FocusRing { anchors.fill: parent; anchors.margins: -Theme.s2; active: rail.activeFocus }

    ColumnLayout {
        id: col
        width: rail.width
        spacing: Theme.s2

        PhoneLabel { ruled: true; Layout.fillWidth: true; Layout.topMargin: Theme.s2; Layout.bottomMargin: Theme.s3; text: qsTr("On the cable") }
        Repeater {
            model: rail.cable
            delegate: PhoneRailRow {
                required property var modelData
                key: "usb:" + modelData.udid
                on: rail.picked === key
                onChosen: { rail.forceActiveFocus(); rail.pick(key); }
                title: PhoneHub.nameOf(modelData.udid)
                android: modelData.kind === "android"
                lamp: 0
                sub: {
                    PhoneHub.seq;
                    var j = PhoneHub.jobFor(modelData.udid);
                    if (j && j.state === "running") return qsTr("Backing up · %1%").arg(Number(j.percent || 0));
                    if (modelData.remembered && modelData.pair === "locked") return qsTr("Locked · unlock it");
                    if (!(modelData.trusted && modelData.remembered)) return modelData.pair === "charge-only" ? qsTr("Charging only") : qsTr("Not trusted yet");
                    return qsTr("Connected") + (modelData.battery !== null && modelData.battery !== undefined ? " · " + modelData.battery + "%" : "");
                }
            }
        }
        PhoneT {
            visible: rail.cable.length === 0
            Layout.fillWidth: true; Layout.leftMargin: Theme.s4; Layout.bottomMargin: Theme.s2
            px: 11; tone: 3; wrapMode: Text.WordWrap
            text: PhoneHub.helperMissing ? qsTr("The phone helper isn't installed yet.") : qsTr("Nothing plugged in.")
        }

        PhoneLabel { ruled: true; Layout.fillWidth: true; Layout.topMargin: Theme.s6; Layout.bottomMargin: Theme.s3; text: qsTr("Wireless · KDE Connect") }
        Repeater {
            model: rail.kdeDevices
            delegate: PhoneRailRow {
                required property var modelData
                key: "kde:" + modelData.id
                on: rail.picked === key
                onChosen: { rail.forceActiveFocus(); rail.pick(key); }
                title: String(modelData.name || modelData.id || qsTr("Phone"))
                lamp: modelData.reachable ? 1 : 2
                sub: modelData.pairRequestedByPeer ? qsTr("Asks to pair") : modelData.paired ? (modelData.reachable ? qsTr("Paired · in reach") : qsTr("Paired · not in sight"))
                     : modelData.reachable ? qsTr("Not paired") : qsTr("Not in sight")
            }
        }
        PhoneT {
            visible: rail.kdeDevices.length === 0
            Layout.fillWidth: true; Layout.leftMargin: Theme.s4; Layout.bottomMargin: Theme.s2
            px: 11; tone: 3; wrapMode: Text.WordWrap
            // a list that was not read, or not yet, is not an empty one
            text: !rail.kdeOn ? qsTr("Phone link is off.") : rail.kdeFailed ? qsTr("The phone list could not be read")
                : rail.kdeUnread ? qsTr("Looking for phones") : qsTr("No phone in sight.")
        }

        PhoneLabel { visible: rail.away.length > 0; ruled: true; Layout.fillWidth: true; Layout.topMargin: Theme.s6; Layout.bottomMargin: Theme.s3; text: qsTr("Remembered") }
        Repeater {
            model: rail.away
            delegate: PhoneRailRow {
                required property var modelData
                key: "usb:" + modelData.udid
                on: rail.picked === key
                onChosen: { rail.forceActiveFocus(); rail.pick(key); }
                title: PhoneHub.nameOf(modelData.udid)
                android: modelData.info.kind === "android"
                lamp: 2
                sub: modelData.info.last_backup && modelData.info.last_backup.at
                     ? qsTr("Backed up %1").arg(Qt.formatDate(new Date(modelData.info.last_backup.at), "MMM yyyy"))
                     : modelData.info.last_seen ? qsTr("Seen %1").arg(PhoneHub.ago(modelData.info.last_seen)) : qsTr("Never backed up")
            }
        }

        // add a phone: what to do, not a button that does nothing
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.s4
            Layout.leftMargin: Theme.s4
            spacing: Theme.s5
            NyxIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; name: "plus"; size: 14; color: Theme.phT2 }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                PhoneT { px: 12; tone: 1; text: qsTr("Add a phone") }
                PhoneT { Layout.fillWidth: true; px: 11; tone: 3; wrapMode: Text.WordWrap; text: qsTr("Plug it in, or pair over Wi-Fi with KDE Connect") }
            }
        }

        Rectangle { Layout.fillWidth: true; Layout.topMargin: Theme.s7; Layout.preferredHeight: 1; color: Theme.mxA(Theme.phInk, 0.06) }
        PhoneT {
            Layout.fillWidth: true; Layout.topMargin: Theme.s4
            px: 11; tone: 3; wrapMode: Text.WordWrap
            lineHeightMode: Text.ProportionalHeight; lineHeight: 1.2
            text: qsTr("Local only. Backups and imports stay on this computer and your vault. Nyxus never deletes anything from a phone.")
        }
    }
}
