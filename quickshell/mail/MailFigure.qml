// The one large reading of a place in Mail: a thin figure with its small word beside it (T-0264).
import ".."
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: fig
    property string value: ""
    property string word: ""
    property string sub: ""
    property real size: Theme.tJumbo
    spacing: Theme.s4
    Accessible.role: Accessible.StaticText
    Accessible.name: fig.value + " " + fig.word + (fig.sub.length ? ", " + fig.sub : "")
    MailText {
        id: num
        text: fig.value
        color: Theme.swaTextValue
        font.family: Theme.swaNum
        font.pixelSize: fig.size
        font.weight: Theme.swaHeroW(Font.DemiBold)
        elide: Text.ElideNone
        Layout.preferredHeight: Math.round(fig.size * 0.96)
        verticalAlignment: Text.AlignVCenter
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: Theme.s1
        MailText { Layout.fillWidth: true; text: fig.word; color: Theme.swaTextValue; font.pixelSize: fig.size >= Theme.tJumbo ? Theme.tHead : Theme.tBody }
        MailText { Layout.fillWidth: true; visible: fig.sub.length > 0; text: fig.sub; wrapMode: Text.WordWrap; maximumLineCount: 2 }
    }
}
