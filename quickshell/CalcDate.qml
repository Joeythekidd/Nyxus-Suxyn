pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "CalcDate.js" as CD

// CalcDate — the Calculator's Date mode (audit S2): the difference between two dates, or a date plus / minus
// years, months and days. Day, month and year are typed in numeric fields (Tab walks them); Today fills a row.
Item {
    id: cd
    property string sub: "diff"                       // diff | add
    property int fy: new Date().getFullYear(); property int fm: new Date().getMonth() + 1; property int fd: new Date().getDate()
    property int ty: new Date().getFullYear(); property int tm: new Date().getMonth() + 1; property int td: new Date().getDate()
    property int ay: 0; property int am: 0; property int ad: 0
    property int dir: 1                               // 1 add, -1 subtract
    readonly property bool fromOk: CD.valid(cd.fy, cd.fm, cd.fd)
    readonly property bool toOk: CD.valid(cd.ty, cd.tm, cd.td)
    readonly property var df: cd.fromOk && cd.toOk ? CD.diff(cd.fy, cd.fm, cd.fd, cd.ty, cd.tm, cd.td) : null
    readonly property var sum: cd.fromOk ? CD.add(cd.fy, cd.fm, cd.fd, cd.dir, cd.ay, cd.am, cd.ad) : null
    readonly property var today: new Date()
    function longDate(dt) { return Qt.formatDate(dt, "dddd, d MMMM yyyy"); }
    function setToday(which) {
        var t = new Date();
        if (which === "from") { cd.fy = t.getFullYear(); cd.fm = t.getMonth() + 1; cd.fd = t.getDate(); }
        else { cd.ty = t.getFullYear(); cd.tm = t.getMonth() + 1; cd.td = t.getDate(); }
    }
    function swap() {
        var y = cd.fy, m = cd.fm, d = cd.fd;
        cd.fy = cd.ty; cd.fm = cd.tm; cd.fd = cd.td; cd.ty = y; cd.tm = m; cd.td = d;
    }
    function num(t, lo, hi, cur) { var n = parseInt(t); return (isNaN(n) || n < lo || n > hi) ? cur : n; }
    function state() {
        return JSON.stringify({ sub: cd.sub, from: [cd.fy, cd.fm, cd.fd], to: [cd.ty, cd.tm, cd.td], add: [cd.dir, cd.ay, cd.am, cd.ad],
                                result: cd.sub === "diff" ? (cd.df ? CD.words(cd.df) + " | " + cd.df.total + " days | " + cd.df.business + " weekdays" : "invalid")
                                                          : (cd.sum ? cd.longDate(cd.sum.date) : "invalid") });
    }

    // one row of three fields: day / month / year
    component DateRow: RowLayout {
        id: row
        property string caption: ""
        property int dd: 1; property int mm: 1; property int yy: 2000
        property bool ok: true
        signal changed(int d, int m, int y)
        signal today()
        Layout.fillWidth: true
        spacing: Theme.s3
        Text { Layout.preferredWidth: 48; textFormat: Text.PlainText; text: row.caption; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
        SetField { Layout.fillWidth: true; Layout.preferredWidth: 40; numeric: true; maximumLength: 2; placeholder: qsTr("DD"); invalid: !row.ok
            text: String(row.dd); onEdited: function (t) { row.changed(cd.num(t, 1, 31, row.dd), row.mm, row.yy); } }
        SetField { Layout.fillWidth: true; Layout.preferredWidth: 40; numeric: true; maximumLength: 2; placeholder: qsTr("MM"); invalid: !row.ok
            text: String(row.mm); onEdited: function (t) { row.changed(row.dd, cd.num(t, 1, 12, row.mm), row.yy); } }
        SetField { Layout.fillWidth: true; Layout.preferredWidth: 56; numeric: true; maximumLength: 4; placeholder: qsTr("YYYY"); invalid: !row.ok
            text: String(row.yy); onEdited: function (t) { row.changed(row.dd, row.mm, cd.num(t, 1, 9999, row.yy)); } }
        SetButton { text: qsTr("Today"); small: true; ghost: true; onClicked: row.today() }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s5
        AppSeg {
            Layout.alignment: Qt.AlignHCenter
            options: [{ value: "diff", label: qsTr("Difference") }, { value: "add", label: qsTr("Add or subtract") }]
            value: cd.sub
            onSelected: function (v) { cd.sub = v; }
        }
        DateRow {
            caption: cd.sub === "diff" ? qsTr("From") : qsTr("Date")
            dd: cd.fd; mm: cd.fm; yy: cd.fy; ok: cd.fromOk
            onChanged: function (d, m, y) { cd.fd = d; cd.fm = m; cd.fy = y; }
            onToday: cd.setToday("from")
        }
        DateRow {
            visible: cd.sub === "diff"
            caption: qsTr("To")
            dd: cd.td; mm: cd.tm; yy: cd.ty; ok: cd.toOk
            onChanged: function (d, m, y) { cd.td = d; cd.tm = m; cd.ty = y; }
            onToday: cd.setToday("to")
        }
        RowLayout {
            visible: cd.sub === "diff"
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            SetButton { text: qsTr("Swap dates"); small: true; ghost: true; onClicked: cd.swap() }
        }
        // add / subtract
        RowLayout {
            visible: cd.sub === "add"
            Layout.fillWidth: true
            spacing: Theme.s3
            AppSeg {
                small: true
                options: [{ value: 1, label: qsTr("Add") }, { value: -1, label: qsTr("Subtract") }]
                value: cd.dir
                onSelected: function (v) { cd.dir = v; }
            }
            Item { Layout.fillWidth: true }
        }
        RowLayout {
            visible: cd.sub === "add"
            Layout.fillWidth: true
            spacing: Theme.s3
            Text { text: qsTr("Years"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            SetField { Layout.fillWidth: true; Layout.preferredWidth: 40; numeric: true; maximumLength: 3; text: String(cd.ay); onEdited: function (t) { cd.ay = cd.num(t, 0, 999, 0); } }
            Text { text: qsTr("Months"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            SetField { Layout.fillWidth: true; Layout.preferredWidth: 40; numeric: true; maximumLength: 4; text: String(cd.am); onEdited: function (t) { cd.am = cd.num(t, 0, 9999, 0); } }
            Text { text: qsTr("Days"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            SetField { Layout.fillWidth: true; Layout.preferredWidth: 48; numeric: true; maximumLength: 6; text: String(cd.ad); onEdited: function (t) { cd.ad = cd.num(t, 0, 999999, 0); } }
        }
        // the answer
        Item { Layout.preferredHeight: Theme.s2 }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            renderType: Theme.textCrisp
            font.family: Theme.fUi; font.pixelSize: Theme.tHead + 4; font.weight: Font.DemiBold
            color: (cd.sub === "diff" ? cd.df : cd.sum) ? Theme.swaTextValue : Theme.swaDangerMi
            textFormat: Text.PlainText
            text: cd.sub === "diff" ? (cd.df ? (cd.df.total === 0 ? qsTr("The same day") : CD.words(cd.df)) : qsTr("Check the dates"))
                                    : (cd.sum ? cd.longDate(cd.sum.date) : qsTr("Check the date"))
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            renderType: Theme.textCrisp
            color: Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
            visible: cd.sub === "diff" ? cd.df !== null : cd.sum !== null
            textFormat: Text.PlainText
            text: cd.sub === "diff" && cd.df
                  ? qsTr("%1 in total · %2 weeks %3 · %4 weekdays").arg(CD.plural(cd.df.total, "day", "days")).arg(cd.df.weeks).arg(CD.plural(cd.df.weekDays, "day", "days")).arg(cd.df.business)
                    + (cd.df.backwards ? qsTr("  ·  the first date is later") : "")
                  : (cd.sum ? (function () {
                        var n = CD.daysBetween(new Date(cd.today.getFullYear(), cd.today.getMonth(), cd.today.getDate(), 12), cd.sum.date);
                        return n === 0 ? qsTr("That is today") : (n > 0 ? qsTr("%1 from today").arg(CD.plural(n, "day", "days")) : qsTr("%1 ago").arg(CD.plural(-n, "day", "days")));
                    })() : "")
        }
        Item { Layout.fillHeight: true }
    }
}
