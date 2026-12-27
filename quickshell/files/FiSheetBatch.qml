import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// batch rename
ColumnLayout {
    id: fiRoot
    required property var win
    required property var sheetCol
    visible: win.sheet === "batch"
    Layout.fillWidth: true
    spacing: Theme.s4
    AppSeg {
        options: [{ value: "replace", label: qsTr("Find & replace") }, { value: "number", label: qsTr("Numbered") },
                  { value: "case", label: qsTr("Change case") }]
        value: win.sheetData.mode
        onSelected: function (v) { win.batchSet("mode", v); }
    }
    RowLayout {
        visible: win.sheetData.mode === "replace"
        Layout.fillWidth: true
        spacing: Theme.s4
        AppField { Layout.fillWidth: true; hint: qsTr("Find"); text: win.sheetData.find || ""; onEdited: function (t) { win.batchSet("find", t); } }
        AppField { Layout.fillWidth: true; hint: qsTr("Replace with"); text: win.sheetData.repl || ""; onEdited: function (t) { win.batchSet("repl", t); } }
    }
    RowLayout {
        visible: win.sheetData.mode === "number"
        Layout.fillWidth: true
        spacing: Theme.s4
        AppField { Layout.fillWidth: true; hint: qsTr("Name"); text: win.sheetData.base || ""; onEdited: function (t) { win.batchSet("base", t); } }
        AppSeg {
            small: true
            options: [{ value: 1, label: "1" }, { value: 2, label: "01" }, { value: 3, label: "001" }]
            value: win.sheetData.pad
            onSelected: function (v) { win.batchSet("pad", v); }
        }
        FiCheck { label: qsTr("Keep extension"); checked: !!win.sheetData.keepExt; onToggled: win.batchSet("keepExt", !win.sheetData.keepExt) }
    }
    AppSeg {
        visible: win.sheetData.mode === "case"
        small: true
        options: [{ value: "lower", label: qsTr("lowercase") }, { value: "upper", label: qsTr("UPPERCASE") }, { value: "title", label: qsTr("Title Case") }]
        value: win.sheetData.caseTo
        onSelected: function (v) { win.batchSet("caseTo", v); }
    }
    AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.mxBleed ? Theme.s2 : 0; ruled: true; label: qsTr("Preview") }
    Repeater {
        model: {
            var d = win.sheetData;
            if (win.sheet !== "batch" || !d.paths) return [];
            var nn = win.batchNames(d), out = [];
            for (var i = 0; i < Math.min(8, d.paths.length); i++) out.push([win.baseName(d.paths[i]), nn[i]]);
            return out;
        }
        delegate: RowLayout {
            id: brow
            required property var modelData
            Layout.fillWidth: true
            spacing: Theme.s4
            Text {
                Layout.preferredWidth: (sheetCol.width - 40) / 2
                textFormat: Text.PlainText
                text: brow.modelData[0]
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideMiddle
                renderType: Theme.textCrisp
            }
            SetGlyph { mx: Theme.mx; name: "chev"; size: 12; color: Theme.swaTextLabel }
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: brow.modelData[1]
                color: brow.modelData[0] === brow.modelData[1] ? Theme.swaTextLabel : Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Font.Medium
                elide: Text.ElideMiddle
                renderType: Theme.textCrisp
            }
        }
    }
    Text {
        visible: win.sheet === "batch" && win.batchProblems(win.sheetData) > 0
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: qsTr("%1 new names clash or are empty — fix them first. Nothing is renamed until every name is free.").arg(win.batchProblems(win.sheetData))
        color: Theme.swaWarnMi
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
        renderType: Theme.textCrisp
    }
}
