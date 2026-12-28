pragma ComponentBehavior: Bound
// ShotOpt — one option: its name, a word about it, and its control beside it or (`under`) below it
// Several of them share the height their panel has, up to `most` each, so a panel is full to its foot.
import QtQuick
import QtQuick.Layouts

Item {
    id: opt
    property string name: ""
    property string sub: ""
    property bool under: false
    property bool last: false
    property bool stretch: true           // false: it keeps its own height, in a page that scrolls
    property int most: 76
    default property alias control: optCtl.data
    Layout.fillWidth: true
    Layout.fillHeight: true
    implicitHeight: opt.under ? optWords.implicitHeight + Theme.s3 + 32 + 2 * Theme.s4 : Math.max(44, optWords.implicitHeight + 2 * Theme.s4)
    Layout.minimumHeight: implicitHeight
    Layout.maximumHeight: opt.stretch ? Math.max(implicitHeight, opt.under ? implicitHeight + 24 : opt.most) : implicitHeight
    Column {
        id: optWords
        y: opt.under ? Math.round((opt.height - height - Theme.s3 - 32) / 2) : Math.round((opt.height - height) / 2)
        width: opt.under ? opt.width : opt.width - optCtl.width - Theme.s5
        spacing: Theme.s1
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: opt.name; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium; renderType: Theme.textCrisp }
        Text { visible: text !== ""; width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: opt.sub; color: Theme.swaTextMuted; font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
    }
    Item {
        id: optCtl
        width: opt.under ? opt.width : childrenRect.width
        height: opt.under ? 32 : childrenRect.height
        x: opt.width - width
        y: opt.under ? optWords.y + optWords.height + Theme.s3 : Math.round((opt.height - height) / 2)
    }
    Rectangle { visible: !opt.last; y: parent.height - height; width: parent.width; height: Theme.hair; color: Theme.soften(Theme.wineLine, 0.45) }
}
