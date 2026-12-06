import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── THE SHEET ────────────────────────────────────────────────────
Item {
    id: sheetLayer
    required property var win
    property alias cnPassField: stConnect.cnPassField
    property alias cnUserField: stConnect.cnUserField
    anchors.fill: parent
    visible: win.sheet.length > 0
    onVisibleChanged: if (visible && (win.sheet === "prompt" || win.sheet === "compress")) {
        promptInput.text = win.sheetSeed;
        promptInput.forceActiveFocus();
        var dot = win.sheetAction === "rename" ? win.sheetSeed.lastIndexOf(".") : -1;
        promptInput.select(0, dot > 0 ? dot : win.sheetSeed.length);
    }
    Rectangle { anchors.fill: parent; radius: Theme.r1; color: Theme.soften(Theme.void_, 0.58) }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: win.closeSheet()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, win.sheet === "props" || win.sheet === "batch" || win.sheet === "keys" ? 600 : 470)
        height: Math.min(parent.height - 48, sheetCol.implicitHeight + 2 * Theme.s7)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = false; } }
        Flickable {
            anchors.fill: parent
            anchors.margins: Theme.s7
            clip: true
            contentWidth: width
            contentHeight: sheetCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: sheetCol
            width: parent.width
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetGlyph {
                    name: ({ "props": "info", "apps": "apps", "clash": "copy", "xclash": "box", "compress": "box",
                             "batch": "pen", "keys": "kb", "confirm": "trash", "prompt": win.sheetAction === "mkdir" ? "folder"
                             : (win.sheetAction === "connect" ? "globe" : "pen") })[win.sheet] || "info"
                    size: 32
                    color: win.sheet === "confirm" ? Theme.danger : Theme.accent
                }
                Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: win.sheetTitle
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    elide: Text.ElideMiddle
                    renderType: Theme.textCrisp
                }
            }

            // name prompt (new / rename / relabel / connect) and the compress name
            SmoothRect {
                visible: win.sheet === "prompt" || win.sheet === "compress"
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: Theme.r2
                color: Theme.soften(Theme.void_, 0.6)
                border.width: Theme.hair
                border.color: win.sheetErr.length ? Theme.soften(Theme.danger, 0.9)
                              : Theme.soften(promptInput.activeFocus ? Theme.accent : Theme.lookSeam, promptInput.activeFocus ? 0.85 : 0.5)
                TextInput {
                    id: promptInput
                    onTextEdited: win.sheetErr = ""
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    selectionColor: Theme.soften(Theme.accent, 0.45)
                    selectedTextColor: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                    clip: true
                    selectByMouse: true
                    Keys.onReturnPressed: win.sheet === "compress" ? win.submitCompress(promptInput.text) : win.submitPrompt(promptInput.text)
                    Keys.onEnterPressed: win.sheet === "compress" ? win.submitCompress(promptInput.text) : win.submitPrompt(promptInput.text)
                    Keys.onEscapePressed: win.closeSheet()
                    KeyNavigation.tab: win.sheetAction === "connect" ? stConnect.cnUserField.inputItem : null
                }
            }
            // why this name was refused (taken, not allowed, no permission): the sheet stays open to fix it
            RowLayout {
                visible: win.sheet === "prompt" && win.sheetErr.length > 0
                Layout.fillWidth: true
                spacing: Theme.s3
                SetGlyph { name: "info"; size: 14; color: Theme.danger }
                Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: win.sheetErr
                    color: Theme.danger
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
            }
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "prompt" && win.sheetAction === "connect"
                Layout.fillWidth: true
                text: qsTr("smb://nas/photos, sftp://pi@raspberrypi/home/pi, ftp://host or davs://host/path. Leave the name and password empty to try the server without signing in; if it asks, the sign-in fields below are used.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "prompt" && win.sheetAction === "selmatch"
                Layout.fillWidth: true
                text: qsTr("* is any text and ? one character, e.g. *.jpg or photo ?.png. Several patterns: separate them with commas. Upper and lower case are the same.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            // what the server asked for, then the sign-in fields
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnNote.length > 0
                Layout.fillWidth: true
                text: win.cnNote
                color: Theme.warn
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            // >> ConnectFields: files/FiConnectFields.qml
            FiConnectFields { id: stConnect; win: sheetLayer.win; promptInput: promptInput }
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnErr.length > 0
                Layout.fillWidth: true
                text: win.cnErr
                color: Theme.danger
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }
            // an unknown server key (SSH): shown in the server's words, with its own choices
            ColumnLayout {
                visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnQuestion.length > 0
                Layout.fillWidth: true
                spacing: Theme.s4
                Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: win.cnQuestion; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Repeater {
                        model: win.cnChoices
                        SetButton { required property string modelData; required property int index; text: modelData; small: true
                            onClicked: win.connectServer(promptInput.text, index) }
                    }
                }
            }
            RowLayout {
                visible: win.sheet === "compress"
                Layout.fillWidth: true
                spacing: Theme.s4
                AppCap { label: qsTr("Format") }
                AppSeg {
                    options: win.formats.map(function (f) { return { "value": f, "label": f }; })
                    value: win.sheetData.fmt
                    onSelected: function (v) { win.batchSet("fmt", v); }
                }
            }
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "compress"
                Layout.fillWidth: true
                text: qsTr("Made next to the first item. An existing archive is never replaced — a free name is picked.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }

            // confirm (delete for good / empty trash)
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "confirm"
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: {
                    if (win.sheetAction === "delperm") {
                        var dn = win.sheetData.count || 0;
                        return (dn === 1 ? qsTr("“%1”").arg(win.sheetData.name) : qsTr("These %1 items").arg(dn))
                               + qsTr(" will be deleted for good, not moved to the Trash. This cannot be undone.");
                    }
                    var n = win.sheetData.count || 0;
                    return (n === 1 ? qsTr("The 1 item in the Trash") : (n > 1 ? qsTr("All %1 items in the Trash").arg(n) : qsTr("Everything in the Trash")))
                           + qsTr(" will be deleted for good. This cannot be undone.");
                }
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
            }

            // >> SheetProps: files/FiSheetProps.qml
            FiSheetProps { id: stProps; win: sheetLayer.win }

            // >> SheetApps: files/FiSheetApps.qml
            FiSheetApps { id: stApps; win: sheetLayer.win; sheetCol: sheetCol }

            // >> SheetClash: files/FiSheetClash.qml
            FiSheetClash { id: stClash; win: sheetLayer.win }

            // extract clash
            Text {
                textFormat: Text.PlainText
                visible: win.sheet === "xclash"
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("%1 of the files in “%2” already exist here (%3). Keep both renames the new ones; Skip leaves the existing ones and adds the rest. Nothing is overwritten.")
                      .arg(win.sheetData.count || 0).arg(win.baseName(win.sheetData.archive || "")).arg((win.sheetData.names || []).slice(0, 4).join(", "))
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
            }

            // >> SheetBatch: files/FiSheetBatch.qml
            FiSheetBatch { id: stBatch; win: sheetLayer.win; sheetCol: sheetCol }

            // >> SheetKeys: files/FiSheetKeys.qml
            FiSheetKeys { id: stKeys; win: sheetLayer.win }

            // buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Item { Layout.fillWidth: true }
                SetButton {
                    visible: win.sheet === "apps" && !win.sheetData.all
                    enabled: !win.sheetData.loading
                    text: qsTr("Other application…")
                    onClicked: win.openWithAll()
                }
                SetButton {
                    text: win.sheet === "props" || win.sheet === "apps" || win.sheet === "keys" ? qsTr("Close") : qsTr("Cancel")
                    onClicked: win.closeSheet()
                }
                SetButton { visible: win.sheet === "clash"; text: qsTr("Skip"); onClicked: win.answerClash("skip") }
                SetButton { visible: win.sheet === "clash"; text: qsTr("Replace"); onClicked: win.answerClash("replace") }
                SetButton { visible: win.sheet === "clash"; text: qsTr("Keep both"); primary: true; onClicked: win.answerClash("both") }
                SetButton { visible: win.sheet === "xclash"; text: qsTr("Skip existing"); onClicked: win.answerXclash("skip") }
                SetButton { visible: win.sheet === "xclash"; text: qsTr("Keep both"); primary: true; onClicked: win.answerXclash("both") }
                SetButton {
                    visible: win.sheet === "prompt"
                    primary: true
                    text: win.sheetAction === "rename" || win.sheetAction === "relabel" ? qsTr("Rename")
                          : win.sheetAction === "selmatch" ? qsTr("Select")
                          : (win.sheetAction === "connect" ? qsTr("Connect") : qsTr("Create"))
                    onClicked: win.submitPrompt(promptInput.text)
                    busy: win.sheetAction === "connect" && win.cnBusy
                    busyText: qsTr("Connecting…")
                }
                SetButton { visible: win.sheet === "compress"; primary: true; text: qsTr("Compress"); onClicked: win.submitCompress(promptInput.text) }
                SetButton {
                    visible: win.sheet === "batch"
                    primary: true
                    enabled: win.sheet === "batch" && win.batchProblems(win.sheetData) === 0
                    text: qsTr("Rename %1").arg((win.sheetData.paths || []).length)
                    onClicked: win.submitBatch()
                }
                SetButton {
                    visible: win.sheet === "confirm"
                    danger: true
                    text: win.sheetAction === "delperm" ? qsTr("Delete permanently") : qsTr("Empty Trash")
                    confirmText: win.sheetAction === "delperm"
                                 ? qsTr("Click again to delete %1").arg((win.sheetData.count || 0) === 1 ? qsTr("it") : qsTr("all"))
                                 : qsTr("Click again to empty")
                    onClicked: {
                        var act = win.sheetAction, dd = win.sheetData;
                        win.closeSheet();
                        if (act === "delperm") win.delPerm(dd.paths || []);
                        else win.emptyTrash();
                    }
                }
            }
        }
        }
    }
}
