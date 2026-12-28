// MailTrend: how many messages came, day by day (or week by week), as the thin line with its point of light at now, and the
// words for both ends (T-0264). The counts are the messages' own dates.
import ".."
import QtQuick

Item {
    id: tr
    property var counts: []
    property string from: ""
    property string to: ""
    implicitHeight: 72
    readonly property int most: { var m = 0; for (var i = 0; i < tr.counts.length; i++) m = Math.max(m, tr.counts[i]); return m; }
    SetSpark {
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: a.top
        anchors.bottomMargin: Theme.s2
        anchors.rightMargin: top_.implicitWidth + Theme.s3
        values: tr.counts; lo: 0; hi: Math.max(1, tr.most)
    }
    MailText { id: top_; anchors.right: parent.right; anchors.top: parent.top; text: tr.most > 0 ? String(tr.most) : ""; color: Theme.swaTextLabel; font.pixelSize: Theme.tMicro }
    MailText { id: a; anchors.left: parent.left; anchors.bottom: parent.bottom; text: tr.from; color: Theme.swaTextLabel; font.pixelSize: Theme.tCaption }
    MailText { anchors.right: parent.right; anchors.bottom: parent.bottom; text: tr.to; color: Theme.swaTextLabel; font.pixelSize: Theme.tCaption }
}
