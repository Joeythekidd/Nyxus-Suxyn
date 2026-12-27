import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// properties
ColumnLayout {
    id: fiRoot
    required property var win
    visible: win.sheet === "props"
    Layout.fillWidth: true
    spacing: Theme.s3
    AppCap { Layout.fillWidth: true; ruled: true; label: win.sheetData.multi ? qsTr("Selection") : qsTr("General") }
    Repeater {
        model: {
            var d = win.sheetData || {};
            if (d.loading) return [[qsTr("Size"), qsTr("Measuring…")]];
            if (d.ok === false) return [[qsTr("Problem"), d.error || ""]];
            if (d.multi) {
                var ks = d.kinds || {}, parts = [];
                for (var k in ks) parts.push(ks[k] + " " + (k === "folder" ? qsTr("folders") : k));
                return [[qsTr("Items"), qsTr("%1 files, %2 folders").arg(d.files).arg(d.folders)],
                        [qsTr("Total size"), d.sizeText || ""], [qsTr("Location"), d.where || ""],
                        [qsTr("Kinds"), parts.join(", ")]];
            }
            var rows = [[qsTr("Name"), d.name || ""], [qsTr("Type"), d.mime || ""],
                        [qsTr("Size"), (d.sizeText || "") + (d.dir ? "  ·  " + qsTr("%1 items").arg(d.items || 0) : "")],
                        [qsTr("Location"), win.tildify(win.parentOf(d.path || "/"))]];
            if (d.link) rows.push([qsTr("Link to"), d.link + (d.broken ? "  ·  " + qsTr("the target is missing") : "")]);
            if (d.opener) rows.push([qsTr("Opens with"), d.opener]);
            rows.push([qsTr("Modified"), d.modified || ""]);
            rows.push([qsTr("Accessed"), d.accessed || ""]);
            rows.push([qsTr("Changed"), d.changed || ""]);
            rows.push([qsTr("Owner"), (d.owner || "") + " : " + (d.group || "")]);
            return rows;
        }
        delegate: RowLayout {
            id: prow
            required property var modelData
            Layout.fillWidth: true
            spacing: Theme.s5
            Text {
                Layout.preferredWidth: 104
                textFormat: Text.PlainText
                text: prow.modelData[0]
                color: Theme.swaTextLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: prow.modelData[1]
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
        }
    }
    // permissions editor: owner / group / others x read / write / run
    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.mxBleed ? Theme.s4 : 0; ruled: true
             visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link; label: qsTr("Permissions") }
    GridLayout {
        visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link
        Layout.fillWidth: true
        columns: 4
        columnSpacing: Theme.s6
        rowSpacing: Theme.s1
        Repeater {
            model: [[qsTr("Owner"), 6], [qsTr("Group"), 3], [qsTr("Others"), 0]]
            delegate: Item {
                id: permRow
                required property var modelData
                Layout.columnSpan: 4
                Layout.fillWidth: true
                implicitHeight: 28
                RowLayout {
                    anchors.fill: parent
                    spacing: Theme.s6
                    Text {
                        Layout.preferredWidth: 104
                        textFormat: Text.PlainText
                        text: permRow.modelData[0]
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    FiCheck {
                        label: qsTr("Read")
                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 4) !== 0
                        onToggled: win.togglePerm(4 << permRow.modelData[1])
                    }
                    FiCheck {
                        label: qsTr("Write")
                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 2) !== 0
                        onToggled: win.togglePerm(2 << permRow.modelData[1])
                    }
                    FiCheck {
                        label: win.sheetData.dir ? qsTr("Open") : qsTr("Run")
                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 1) !== 0
                        onToggled: win.togglePerm(1 << permRow.modelData[1])
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
    RowLayout {
        visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link
        Layout.fillWidth: true
        spacing: Theme.s4
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: (win.sheetData.mode || "") + "   " + ((win.sheetData.perm || 0) | 0).toString(8).padStart(3, "0")
                  + (win.sheetData.perm !== win.sheetData.permOrig ? "   " + qsTr("(not applied yet)") : "")
            color: win.sheetData.perm !== win.sheetData.permOrig ? Theme.swaAccInk : Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
        SetButton {
            small: true
            text: qsTr("Apply permissions")
            primary: true
            visible: win.sheetData.perm !== win.sheetData.permOrig
            onClicked: win.applyPerm()
        }
    }
    // checksums, on demand
    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.mxBleed ? Theme.s4 : 0; ruled: true
             visible: !win.sheetData.multi && !win.sheetData.dir && !win.sheetData.loading && win.sheetData.ok !== false; label: qsTr("Checksum") }
    RowLayout {
        visible: !win.sheetData.multi && !win.sheetData.dir && !win.sheetData.loading && win.sheetData.ok !== false
        Layout.fillWidth: true
        spacing: Theme.s3
        SetButton { small: true; text: "MD5"; onClicked: win.checksum("md5") }
        SetButton { small: true; text: "SHA-256"; onClicked: win.checksum("sha256") }
        TextEdit {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            readOnly: true
            selectByMouse: true
            text: win.sheetData.summing ? qsTr("Reading the whole file…") : (win.sheetData.sum || "")
            color: Theme.swaTextSoft
            selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tMicro
            wrapMode: TextEdit.WrapAnywhere
        }
    }
}
