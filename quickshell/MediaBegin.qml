pragma ComponentBehavior: Bound
// MediaBegin: a page that has nothing of its own yet, in a library that has songs (T-0275): what it is for in one line, and
// under it the newest songs, to play one or to put a heart on it.
import QtQuick

Item {
    id: bg
    property var app
    property string title: ""
    property string body: ""
    Column {
        id: say
        x: 26; y: Theme.s2
        width: parent.width - 2 * x
        spacing: Theme.s2
        Text { visible: text.length > 0; width: parent.width; textFormat: Text.PlainText; text: bg.title; color: Theme.swaW; font.family: Theme.fUiTitle; font.weight: Font.Light; font.pixelSize: Math.round(Theme.tTitle * 1.2); wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
        Text { visible: text.length > 0; width: parent.width; textFormat: Text.PlainText; text: bg.body; color: Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
        Item { visible: bg.title.length > 0; width: 1; height: Theme.s4 }
        AppCap { width: parent.width; ruled: true; label: qsTr("Newest songs") }
    }
    MediaWall {
        y: say.y + say.height + Theme.s3
        width: parent.width; height: parent.height - y
        app: bg.app
        rows: bg.app.recentRows
        from: qsTr("Recently added")
    }
}
