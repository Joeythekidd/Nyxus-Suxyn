// PhoneTrustSheet.qml — phone-hub-1211, mockup frames 2C + 2D: "Trust this iPhone?".
// Both sides have to agree, so the sheet has two halves: what trusting allows on THIS computer, and the phone's
// own "Trust This Computer?" alert with the three steps (unlock, tap Trust, passcode), the live step lit. The
// footer is the answer as it happens (waiting -> trusted / not trusted on the phone / locked), in the same spot.
// Trust is remembered per phone by the helper (~/.config/nyxus/phones.json); Android file transfer has no alert, so
// there trusting is Nyxus's own choice to remember it.
import QtQuick
import QtQuick.Layouts

PhoneSheet {
    id: ts
    property string udid: PhoneHub.trustUdid
    readonly property bool android: PhoneHub.kindOf(ts.udid) === "android"
    readonly property string st: PhoneHub.trustState
    readonly property var dev: { PhoneHub.seq; return PhoneHub.deviceFor(ts.udid); }
    // which step the phone is on: 1 unlock, 2 tap Trust, 3 passcode, 4 done
    readonly property int step: ts.st === "trusted" ? 4 : ts.st === "locked" ? 1 : (ts.st === "pending" || ts.st === "asking") ? 2 : 0
    cardW: 880
    glyph: "shieldok"
    title: ts.android ? qsTr("Trust %1?").arg(PhoneHub.nameOf(ts.udid)) : qsTr("Trust this iPhone?")
    sub: ts.android ? qsTr("Nyxus remembers it, so it can import its photos and browse its files next time.")
                    : qsTr("Both sides have to agree: you here, and you on the phone.")
    Keys.onEscapePressed: function (ev) { ts.closeRequested(); ev.accepted = true; }
    onCloseRequested: { PhoneHub.cancelTrust(); PhoneHub.trustUdid = ""; }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s6
        // ── 1 · on this computer ──
        PhoneTile {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: Math.max(leftCol.implicitHeight, rightCol.implicitHeight) + 2 * Theme.s6
            radius: Theme.r2
            ColumnLayout {
                id: leftCol
                anchors.fill: parent; anchors.margins: Theme.s6
                spacing: Theme.s5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    PhoneWell { Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                        PhoneT { anchors.centerIn: parent; px: 11; tone: 1; text: "1"; font.weight: Font.DemiBold } }
                    PhoneLabel { text: qsTr("On this computer"); head: true }
                    Item { Layout.fillWidth: true }
                }
                Repeater {
                    model: (ts.android ? [] : [{ g: "refresh", h: qsTr("Back it up"), t: qsTr("A full local backup, resumable if the cable comes out") }]).concat([
                        { g: "img", h: ts.android ? qsTr("Import photos and videos") : qsTr("Import photos, videos and messages"),
                          t: qsTr("Sorted by kind and date into your vault, every copy md5-checked") },
                        { g: "folder", h: qsTr("Browse its files"), t: qsTr("Read-only. Copy out, never in, never delete") }])
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        NyxIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; name: modelData.g; size: 15; color: Theme.phT2 }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            PhoneT { Layout.fillWidth: true; px: 13; tone: 1; text: modelData.h; elide: Text.ElideRight }
                            PhoneT { Layout.fillWidth: true; px: 11; tone: 2; text: modelData.t; wrapMode: Text.WordWrap; lineHeightMode: Text.ProportionalHeight; lineHeight: 1.15 }
                        }
                    }
                }
                PhoneWell {
                    Layout.fillWidth: true
                    Layout.preferredHeight: noteT.implicitHeight + 2 * Theme.s5
                    radius: Theme.r1
                    NyxIcon { x: Theme.s5; y: Theme.s5 + 1; name: "shield"; size: 14; color: Theme.phLight }
                    PhoneT {
                        id: noteT
                        x: Theme.s5 + 24; y: Theme.s5
                        width: parent.width - x - Theme.s5
                        px: 11; tone: 2; wrapMode: Text.WordWrap
                        lineHeightMode: Text.ProportionalHeight; lineHeight: 1.15
                        text: qsTr("Nothing leaves this computer and nothing on the phone is ever deleted. You can forget this phone any time in Settings ▸ Phone.")
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
        // ── 2 · on your iPhone ──
        PhoneTile {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: Math.max(leftCol.implicitHeight, rightCol.implicitHeight) + 2 * Theme.s6
            radius: Theme.r2
            ColumnLayout {
                id: rightCol
                anchors.fill: parent; anchors.margins: Theme.s6
                spacing: Theme.s5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    PhoneWell { Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                        PhoneT { anchors.centerIn: parent; px: 11; tone: 1; text: "2"; font.weight: Font.DemiBold } }
                    PhoneLabel { text: ts.android ? qsTr("On your phone") : qsTr("On your iPhone"); head: true }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s7
                    PhoneArt {
                        Layout.preferredWidth: 118; Layout.preferredHeight: 236
                        alert: !ts.android && ts.step === 2
                        android: ts.android
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: Theme.s5
                        Repeater {
                            model: ts.android ? [] : [{ n: 1, a: "", b: qsTr("Unlock"), c: qsTr("your iPhone") },
                                                      { n: 2, a: "", b: qsTr("Tap Trust"), c: qsTr("in the alert") },
                                                      { n: 3, a: qsTr("Enter your"), b: qsTr("passcode"), c: "" }]
                            delegate: RowLayout {
                                id: stp
                                required property var modelData
                                // `ts` can already be gone while this row is still being torn down with the sheet
                                // (one "Cannot read property 'step' of undefined" per close, seen 12-12): read it guarded
                                readonly property int at: ts ? ts.step : 0
                                readonly property bool done: stp.at > stp.modelData.n
                                readonly property bool now: stp.at === stp.modelData.n
                                Layout.fillWidth: true
                                spacing: Theme.s5
                                Item {
                                    Layout.preferredWidth: 22; Layout.preferredHeight: 22
                                    PhoneWell { anchors.fill: parent; radius: 11; visible: !stp.now }
                                    Rectangle { anchors.fill: parent; radius: 11; visible: stp.now; color: Theme.phLight; antialiasing: true }
                                    NyxIcon { anchors.centerIn: parent; visible: stp.done; name: "check"; size: 12; color: Theme.phT1 }
                                    PhoneT { anchors.centerIn: parent; visible: !stp.done; px: 11; text: String(stp.modelData.n); font.weight: Font.DemiBold
                                          color: stp.now ? Theme.phDeep : Theme.phT2 }
                                }
                                PhoneT { visible: stp.modelData.a !== ""; px: 13; tone: stp.done || stp.now ? 1 : 2; text: stp.modelData.a }
                                PhoneT { px: 13; tone: stp.done || stp.now ? 1 : 2; text: stp.modelData.b; font.weight: Font.DemiBold; color: stp.now ? Theme.phT1 : (stp.done ? Theme.phT1 : Theme.phT2) }
                                PhoneT { visible: stp.modelData.c !== ""; px: 13; tone: stp.done || stp.now ? 1 : 2; text: stp.modelData.c }
                                Item { Layout.fillWidth: true }
                            }
                        }
                        PhoneT {
                            visible: ts.android
                            Layout.fillWidth: true
                            px: 12; tone: 1; wrapMode: Text.WordWrap; lineHeightMode: Text.ProportionalHeight; lineHeight: 1.2
                            text: ts.dev && ts.dev.pair === "charge-only"
                                  ? qsTr("It's set to charge only. Tap the USB notification on the phone and pick File transfer, then trust it here.")
                                  : qsTr("Nothing to tap: file transfer is already on. USB debugging is only needed for battery and storage readings.")
                        }
                        PhoneT {
                            Layout.fillWidth: true
                            px: 11; tone: 3; wrapMode: Text.WordWrap; lineHeightMode: Text.ProportionalHeight; lineHeight: 1.2
                            text: ts.android ? qsTr("Nyxus never asks the phone to change anything.")
                                             : qsTr("No alert? Unplug and plug back in with the phone unlocked.")
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // ── the answer, as it happens (2D) ──
    footerLead: [
        PhoneLamp { visible: ts.st !== "" ; Layout.alignment: Qt.AlignVCenter; hot: ts.st === "refused" || ts.st === "locked" || ts.st === "error" || ts.st === "gone"
                 quiet: ts.st === "refused" ? 1 : 0 },
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            PhoneT {
                Layout.fillWidth: true; px: 13; tone: 1; font.weight: Font.DemiBold; elide: Text.ElideRight
                text: ts.st === "trusted" ? qsTr("Trusted")
                      : ts.st === "refused" ? qsTr("Not trusted on the phone")
                      : ts.st === "locked" ? qsTr("Locked with a passcode")
                      : ts.st === "timeout" ? qsTr("No answer from the phone")
                      : ts.st === "gone" ? qsTr("The phone was unplugged")
                      : ts.st === "error" ? qsTr("Couldn't ask the phone")
                      : (ts.st === "asking" || ts.st === "pending") ? (ts.android ? qsTr("Remembering…") : qsTr("Waiting for your iPhone. Tap Trust on its screen."))
                      : qsTr("Ready when you are")
            }
            PhoneT {
                Layout.fillWidth: true; px: 11; tone: 2; wrapMode: Text.WordWrap
                visible: text !== ""
                text: ts.st === "trusted" ? qsTr("%1 is remembered. Next time it connects straight away.").arg(PhoneHub.nameOf(ts.udid))
                      : ts.st === "refused" ? qsTr("The phone said Don't Trust, so nothing was shared. Nyxus won't ask again until you plug it in again.")
                      : ts.st === "locked" ? qsTr("Unlock the iPhone first. The Trust alert only shows on an unlocked phone.")
                      : ts.st === "timeout" ? qsTr("Nothing was shared. Try again with the phone unlocked.")
                      : ts.st === "gone" ? qsTr("Plug it back in, then trust it from the toast or this page.")
                      : ts.st === "error" ? (PhoneHub.trustNote !== "" ? PhoneHub.trustNote : qsTr("The phone helper didn't answer."))
                      : (ts.st === "asking" || ts.st === "pending") ? qsTr("Nyxus is waiting, live. It stops asking after 2 minutes.")
                      : (ts.android ? qsTr("Trust remembers it on this computer only.") : qsTr("Trust shows the alert on the phone."))
            }
        }
    ]
    footer: [
        SetButton {
            visible: ts.st === "" || ts.st === "timeout" || ts.st === "gone" || ts.st === "error" || ts.st === "trusted" || ts.st === "refused" || ts.st === "locked"
            text: ts.st === "trusted" || ts.st === "refused" || ts.st === "locked" || ts.st === "gone" ? qsTr("Close") : qsTr("Not now")
            ghost: true
            onClicked: { if (ts.st === "" ) PhoneHub.notNowFor(ts.udid); ts.closeRequested(); }
        },
        SetButton {
            visible: ts.st === "asking" || ts.st === "pending"
            text: qsTr("Stop asking")
            ghost: true
            onClicked: PhoneHub.cancelTrust()
        },
        SetButton {
            visible: ts.st === "trusted" && !ts.android
            text: qsTr("Open")
            onClicked: { PhoneHub.pageUdid = ts.udid; ts.closeRequested(); }
        },
        SetButton {
            visible: ts.st === "trusted"
            text: ts.android ? qsTr("Import photos") : qsTr("Back up now")
            icon: ts.android ? "" : "refresh"
            primary: true
            onClicked: { var u = ts.udid; ts.closeRequested(); if (ts.android) PhoneHub.openPage(u); else PhoneHub.backup(u); }
        },
        SetButton {
            visible: ts.st === "" || ts.st === "timeout" || ts.st === "error" || ts.st === "refused" || ts.st === "locked"
            enabled: PhoneHub.onCable(ts.udid)
            text: ts.st === "locked" ? qsTr("I've unlocked it") : (ts.st === "refused" || ts.st === "timeout" || ts.st === "error") ? qsTr("Try again") : qsTr("Trust")
            primary: true
            onClicked: PhoneHub.trust(ts.udid)
        }
    ]
}
