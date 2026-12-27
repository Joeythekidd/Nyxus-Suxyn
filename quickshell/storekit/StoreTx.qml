// StoreTx — the transaction dock under the page. One job runs at a time; the
// rest wait in the queue (shown, each removable). Progress is the backend's own
// "(3/12) installing …" step counter or a real percentage; when there is none
// the bar stays indeterminate — it never animates a made-up number. The live
// log opens with Details; Cancel stops what can still be stopped; when an
// install finishes, Open starts the new app.
// Copper (Theme.swaCopper / copperGlow / copperDeep) is the ACTIVE colour: it is only lit while a job runs.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

Item {
    id: tx
    property var store: null
    readonly property var s: tx.store
    readonly property bool expanded: tx.s ? tx.s.txExpanded : false
    // head HF (APP-store): a job refused before it started has no log lines; show no empty log pane
    readonly property bool hasLog: {
        var l = tx.s ? tx.s.txLog : null;
        if (!l) return false;
        return (l.count !== undefined ? l.count : l.length) > 0;
    }
    readonly property bool running: tx.s && tx.s.txCur !== null
    readonly property var job: tx.s ? tx.s.txCur : null
    readonly property var pr: tx.s ? tx.s.txProgress : ({})
    readonly property bool failed: !!tx.s && tx.s.txState === "failed"
    readonly property bool stopped: !!tx.s && tx.s.txState === "cancelled"
    readonly property real frac: {
        if (!tx.pr) return -1;
        if (tx.pr.m > 0) {
            var f = tx.pr.n / tx.pr.m;
            if (tx.pr.steps > 1) f = ((tx.pr.step - 1) + f) / tx.pr.steps;
            return Math.max(0, Math.min(1, f));
        }
        if (tx.pr.pct !== undefined && tx.pr.pct !== null) return Math.max(0, Math.min(1, tx.pr.pct / 100));
        return -1;
    }
    readonly property color tone: tx.running ? Theme.swaWeave
                                : (tx.s && tx.s.txState === "failed") ? Theme.swaDangerMi
                                : (tx.s && tx.s.txState === "done") ? Theme.swaOkMi : Theme.swaTextMuted
    implicitHeight: head.implicitHeight + 2 * Theme.s5 + (tx.expanded && tx.hasLog ? logBox.height + Theme.s4 : 0)
    Behavior on implicitHeight { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }

    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.92); SwaPool {}
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.92)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(tx.tone, tx.running ? 0.70 : 0.40)
    }
    // the copper glow along the top edge while a job runs
    Rectangle {
        visible: tx.running
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.leftMargin: Theme.r2; anchors.rightMargin: Theme.r2
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.5; color: Theme.soften(Theme.swaWeaveGlow, 0.9) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s4

        RowLayout {
            id: head
            Layout.fillWidth: true
            spacing: Theme.s5
            StoreIcon {
                size: 36
                path: tx.job ? (tx.job.icon || "") : ""
                glyph: tx.job ? (tx.job.glyph || "box") : (tx.s && tx.s.txState === "done" ? "check" : tx.s && tx.s.txState === "failed" ? "warn" : "box")
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: tx.s ? tx.s.txMsg : ""
                        color: Theme.swaText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        // a failure is a sentence that must be read whole (Q-021)
                        wrapMode: tx.failed ? Text.WordWrap : Text.NoWrap
                        maximumLineCount: (tx.failed || tx.stopped) ? 4 : 1
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: tx.running && tx.frac >= 0
                        text: Math.round(tx.frac * 100) + "%"
                        color: Theme.swaWeaveGlow
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: tx.s && tx.s.txQueue.length > 0
                        text: tx.s ? qsTr("+%1 waiting").arg(tx.s.txQueue.length) : ""
                        color: Theme.swaTextMuted
                        font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                        font.pixelSize: Theme.tLabel
                    }
                }
                // progress: determinate when the backend counts, otherwise a travelling sheen
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 4
                    visible: tx.running
                    clip: true
                    Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashDim, 0.18) }
                    Rectangle {
                        visible: tx.frac >= 0
                        height: parent.height; radius: 2
                        width: parent.width * Math.max(0.02, tx.frac)
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.mxBleed ? Theme.meterWine : Theme.swaWeaveDeep }     // T-0189: the one meter fill
                            GradientStop { position: Theme.mxBleed ? 0.65 : 0.8; color: Theme.mxBleed ? Theme.soften(Theme.meterCopper, 0.5) : Theme.swaWeave }
                            GradientStop { position: 1.0; color: Theme.mxBleed ? Theme.meterCopper : Theme.swaWeaveGlow }
                        }
                        Behavior on width { NumberAnimation { duration: Theme.durBase } }
                    }
                    Rectangle {
                        id: sheen
                        visible: tx.frac < 0
                        height: parent.height; radius: 2
                        width: parent.width * 0.28
                        color: Theme.soften(Theme.swaWeave, 0.85)
                        NumberAnimation on x {
                            running: sheen.visible && tx.visible && !!tx.s && tx.s.open      // never animates in a closed Store
                            from: -sheen.width; to: sheen.parent.width
                            duration: 1400; loops: Animation.Infinite
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: text.length > 0
                    textFormat: Text.PlainText
                    text: tx.running ? (tx.pr && tx.pr.label ? tx.pr.label : qsTr("Waiting for the package manager…"))
                                     : tx.failed && tx.s.txDetail.length ? tx.s.txDetail
                                     : (tx.s && tx.s.txLog.count ? tx.s.txLog.get(tx.s.txLog.count - 1).line : "")
                    color: tx.failed && tx.s.txDetail.length ? Theme.soften(Theme.swaDangerMi, 0.85) : Theme.swaTextMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
            }
            SetButton {
                visible: !tx.running && tx.s && tx.s.txOpen !== null && tx.s.txState === "done"
                small: true
                primary: true
                icon: "play"
                text: tx.s && tx.s.txOpen ? qsTr("Open %1").arg(tx.s.txOpen.name) : ""
                onClicked: tx.s.launch({ id: tx.s.txOpen.id, name: tx.s.txOpen.name, desktop: tx.s.txOpen.desktop })
            }
            SetButton {
                // the ONE fix a failure offers: update first, try again, clean up, review again
                visible: !tx.running && (tx.failed || tx.stopped) && tx.s.txFix.length > 0
                small: true
                primary: true
                icon: !tx.s ? "refresh" : tx.s.txFix === "upgrade" ? "dl" : tx.s.txFix === "cache" ? "disk"
                    : tx.s.txFix === "recovery" ? "history" : tx.s.txFix === "lookagain" ? "search" : tx.s.txFix === "review" ? "eye" : "refresh"
                text: tx.s ? tx.s.fixLabel(tx.s.txFix) : ""
                onClicked: tx.s.runFix()
            }
            SetButton {
                // the retry path: every failed or stopped job can be run again (beside its one fix, if any)
                visible: !tx.running && (tx.failed || tx.stopped) && tx.s.txFailedJob !== null
                         && ["retry", "lookagain", "recovery", "review"].indexOf(tx.s.txFix) < 0
                         && tx.s.txFailedJob.action !== "rollback"
                small: true
                primary: tx.s && tx.s.txFix.length === 0
                ghost: tx.s && tx.s.txFix.length > 0
                icon: "refresh"
                text: qsTr("Try again")
                onClicked: tx.s.retryTx()
            }
            SetButton {
                small: true
                ghost: true
                icon: tx.expanded ? "chevd" : "list"
                text: tx.expanded ? qsTr("Hide details") : qsTr("Details")
                onClicked: tx.s.txExpanded = !tx.s.txExpanded
            }
            SetButton {
                visible: tx.running
                small: true
                ghost: true
                icon: "x"
                text: tx.s && tx.s.txCantStop ? qsTr("Cannot stop now") : tx.s && tx.s.txCancelAsked ? qsTr("Stopping…") : qsTr("Cancel")
                enabled: tx.s && !tx.s.txCancelAsked && !tx.s.txCantStop
                onClicked: tx.s.cancelTx()
            }
            AppGhost {
                visible: !tx.running && tx.s && tx.s.txQueue.length === 0
                icon: "x"
                compact: true
                onTapped: { tx.s.txDockOpen = false; tx.s.txState = ""; tx.s.txExpanded = false; }
            }
        }

        // the queue, when there is one
        Flow {
            Layout.fillWidth: true
            visible: tx.s && tx.s.txQueue.length > 0
            spacing: Theme.s3
            Repeater {
                model: tx.s ? tx.s.txQueue : []
                delegate: Item {
                    id: qi
                    required property var modelData
                    width: qrow.implicitWidth + Theme.s5 * 2
                    height: 26
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaWashDim, 0.10); SwaPool {}
                        anchors.fill: parent; radius: Theme.rFull
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashDim, 0.10)
                        border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.6)
                    }
                    Row {
                        id: qrow
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        SetGlyph { mx: Theme.mx; name: "clock"; size: 12; color: Theme.swaTextMuted; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            renderType: Theme.textCrisp
                            text: tx.s.verbing(qi.modelData)
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        SetGlyph { mx: Theme.mx
                            name: "x"; size: 12; color: xh.hovered ? Theme.swaText : Theme.swaTextDim
                            anchors.verticalCenter: parent.verticalCenter
                            HoverHandler { id: xh; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: tx.s.unqueue(qi.modelData.id) }
                        }
                    }
                }
            }
        }

        // the live log
        Item {
            id: logBox
            Layout.fillWidth: true
            Layout.preferredHeight: 170
            visible: tx.expanded && tx.hasLog
            RoseFace {
                asWell: true
                anchors.fill: parent; radius: Theme.r1
                color: Theme.soften(Theme.swaVoid, 0.55)
                border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
            }
            ListView {
                id: lv
                anchors.fill: parent
                anchors.margins: Theme.s4
                clip: true
                model: tx.s ? tx.s.txLog : null
                boundsBehavior: Flickable.StopAtBounds
                onCountChanged: Qt.callLater(function () { lv.positionViewAtEnd(); })
                ScrollRail { flick: lv }
                delegate: Text {
                    required property string line
                    width: lv.width - Theme.s5
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: line
                    color: line.indexOf("error") >= 0 || line.indexOf("failed") >= 0 ? Theme.swaDangerMi
                         : line.indexOf("warning") >= 0 ? Theme.swaWarnMi : Theme.swaTextMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WrapAnywhere
                }
            }
            AppGhost {
                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.s3
                compact: true
                icon: "clip"
                onTapped: {
                    var out = [];
                    for (var i = 0; i < tx.s.txLog.count; i++) out.push(tx.s.txLog.get(i).line);
                    tx.s.copyText(out.join("\n"));
                }
            }
        }
    }
}
