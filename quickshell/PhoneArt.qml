// PhoneArt.qml — phone-hub-1211: the phone, drawn (the hero's plinth, the trust sheet's "on your iPhone" half).
// A black body with a warm hairline rim, side keys, the island and a lock screen that shows the time. `alert` puts
// the iPhone's own "Trust This Computer?" alert on its screen (the lit Trust ring is the one light). `dim` = the
// phone is not on the cable. Theme tokens only (the three blacks, mxWarm at an alpha, the light); static, except the
// clock, which ticks once a minute and only while the art is visible.
import QtQuick

Item {
    id: art
    property bool alert: false
    property bool dim: false
    property bool android: false
    implicitWidth: 76
    implicitHeight: 150
    readonly property real r: Math.round(art.width * 0.2)
    property date now: new Date()
    Timer { interval: 30000; repeat: true; running: art.visible; onTriggered: art.now = new Date() }
    opacity: art.dim ? 0.55 : 1

    // side keys
    Rectangle { visible: !art.android; x: -2; y: art.height * 0.18; width: 2; height: art.height * 0.07; radius: 1; color: Theme.mxA(Theme.phInk, 0.18) }
    Rectangle { x: -2; y: art.height * 0.3; width: 2; height: art.height * 0.12; radius: 1; color: Theme.mxA(Theme.phInk, 0.18) }
    Rectangle { visible: !art.android; x: -2; y: art.height * 0.45; width: 2; height: art.height * 0.12; radius: 1; color: Theme.mxA(Theme.phInk, 0.18) }
    Rectangle { x: art.width; y: art.height * 0.32; width: 2; height: art.height * 0.16; radius: 1; color: Theme.mxA(Theme.phInk, 0.18) }
    // body
    Rectangle {
        anchors.fill: parent; radius: art.r; antialiasing: true
        color: Theme.phDeep
        border.width: 1.5; border.color: Theme.mxA(Theme.phInk, 0.24)
    }
    // the screen: a lock screen lit faintly from the top
    Rectangle {
        id: screen
        anchors.fill: parent; anchors.margins: Math.max(3, Math.round(art.width * 0.06))
        radius: art.r - 3; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.phBodyTop }
            GradientStop { position: 0.6; color: Theme.phBodyBot }
            GradientStop { position: 1; color: Theme.phDeep } }
        border.width: 1; border.color: Theme.mxA(Theme.mxShade, 0.8)
        // the island (iPhone) / the punch-hole (Android)
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.035)
            width: art.android ? Math.round(art.width * 0.08) : Math.round(art.width * 0.3)
            height: art.android ? width : Math.round(art.width * 0.08)
            radius: height / 2; color: Theme.mxShade
        }
        Text {
            id: dateT
            visible: !art.alert && art.height >= 120
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.14)
            textFormat: Text.PlainText
            text: Qt.formatDate(art.now, "dddd, MMMM d")
            color: Theme.mxA(Theme.phT1, 0.55)
            font.family: Theme.fUi; font.pixelSize: Math.max(5, Math.round(art.width * 0.065))
            renderType: Theme.textCrisp
        }
        Text {
            visible: !art.alert || art.height < 120
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * (art.alert ? 0.12 : 0.18))
            textFormat: Text.PlainText
            text: ((art.now.getHours() + 11) % 12 + 1) + Qt.formatTime(art.now, ":mm")      // 12-hour, as the phone shows it
            color: Theme.mxA(Theme.phT1, art.alert ? 0.4 : 0.82)
            font.family: Theme.fUiTitle; font.pixelSize: Math.round(art.width * 0.24); font.weight: Font.Light
            renderType: Theme.textCrisp
        }
        // the home bar
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: Math.round(parent.height * 0.025)
            width: Math.round(parent.width * 0.32); height: 2; radius: 1; color: Theme.mxA(Theme.phT1, 0.35) }
        // the iPhone's own alert
        Rectangle {
            visible: art.alert
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.52)
            width: Math.round(parent.width * 0.86); height: alertCol.implicitHeight + 10
            radius: 6; antialiasing: true
            color: Theme.phRaisedTop
            border.width: 1; border.color: Theme.mxA(Theme.phInk, 0.14)
            Column {
                id: alertCol
                anchors.horizontalCenter: parent.horizontalCenter
                y: 5
                width: parent.width - 8
                spacing: Theme.s1
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText; text: qsTr("Trust This Computer?")
                    color: Theme.phT1; font.family: Theme.fUi; font.pixelSize: Math.max(6, Math.round(art.width * 0.062)); font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                    text: qsTr("Your settings and data will be accessible from this computer.")
                    color: Theme.phT3; font.family: Theme.fUi; font.pixelSize: Math.max(4, Math.round(art.width * 0.042)); renderType: Theme.textCrisp }
                Rectangle {
                    width: parent.width; height: Math.round(art.width * 0.13); radius: height / 2; antialiasing: true
                    color: "transparent"; border.width: 1.5; border.color: Theme.phLight
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: qsTr("Trust"); color: Theme.phLight
                        font.family: Theme.fUi; font.pixelSize: Math.max(5, Math.round(art.width * 0.055)); font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText; text: qsTr("Don't Trust")
                    color: Theme.phT2; font.family: Theme.fUi; font.pixelSize: Math.max(5, Math.round(art.width * 0.05)); renderType: Theme.textCrisp }
            }
        }
    }
}
