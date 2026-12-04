// Nyxus Suxyn - "<App> is not responding" (Q-033, win-anr).
//
// Hyprland notices a program that has stopped answering and starts its own stock dialog
// (`hyprland-dialog`). The wrapper nyxus-hyprland-dialog stands in for that one command: for the
// not-responding case it asks THIS surface to show the question and hands the answer back to Hyprland
// (it prints "Wait" or "Terminate", which is the whole contract); every other dialog goes to the real one.
//
//   the frozen window   dimmed in place (a veil the size of the window, with a small "Not responding" tag)
//   the question        a card over it: Wait (the safe default: Enter, Esc) / Close the app (asks twice)
//   it clears itself    when the program answers again Hyprland stops the wrapper and it tells us (anr hide)
//
//   qs ipc call anr ask <address> <name>   demo <name>   hide <address>   answer keep|close   state
// The answer travels as a file in $XDG_RUNTIME_DIR/nyxus/anr/ (answer, ack) that the wrapper watches.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: anr

    property bool open: false
    property string addr: ""
    property string app: ""
    property string outcome: ""          // "" | wait | close
    property int shown: 0                // how many times a question was shown (for state())
    property var demoRect: null          // { x, y, w, h } when there is no compositor to ask (the fence)

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nyxus/anr"
    readonly property var win: anr.addr !== "" ? WinCtl.byAddr[WinCtl.addr(anr.addr)] : null
    readonly property var rect: {
        if (anr.demoRect) return anr.demoRect;
        if (anr.win) return { x: anr.win.x, y: anr.win.y, w: anr.win.w, h: anr.win.h };
        return null;
    }
    readonly property var mon: anr.win ? WinCtl.monOfWin(anr.win) : (anr.demoRect ? { x: 0, y: 0, name: "" } : WinCtl.focusedMon())
    readonly property var scr: {
        var all = Quickshell.screens;
        if (anr.mon && anr.mon.name)
            for (var i = 0; i < all.length; i++)
                if (all[i].name === anr.mon.name) return all[i];
        return all.length ? all[0] : null;
    }

    function _write(name, text) {
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && printf %s \"$3\" > \"$1/$2\"", "sh", anr.dir, name, text]);
    }
    function show(address: string, name: string): string {
        anr.addr = String(address || "");
        anr.app = String(name || "");
        if (anr.app === "" && anr.win) anr.app = String(anr.win.title || anr.win.cls || "");
        if (anr.app === "") anr.app = qsTr("This program");
        anr.outcome = "";
        anr.open = true;
        anr.shown++;
        anr._write("ack", String(anr.shown));       // "I have it": without this the wrapper runs the stock dialog
        return "shown " + anr.app;
    }
    function hide(address: string): string {
        if (anr.open && (address === "" || WinCtl.addr(address) === WinCtl.addr(anr.addr))) {
            anr.open = false;
            anr.demoRect = null;
            return "hidden";
        }
        return "none";
    }
    function answer(kind: string): string {
        if (!anr.open) return "none";
        anr.outcome = kind === "close" ? "close" : "wait";
        anr._write("answer", anr.outcome === "close" ? "Terminate" : "Wait");
        anr.open = false;
        anr.demoRect = null;
        return anr.outcome;
    }
    function stateLine(): string {
        return (anr.open ? "open " + anr.app : "closed") + " shown=" + anr.shown + (anr.outcome !== "" ? " last=" + anr.outcome : "");
    }

    property real _p: anr.open ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: anr.open ? Theme.curveRise : Theme.curveSink } }

    // ── the veil on the frozen window ────────────────────────────────────
    LazyLoader {
        active: anr.open && anr.rect !== null && anr.scr !== null
        PanelWindow {
            id: veil
            screen: anr.scr
            anchors { top: true; left: true }
            margins {
                left: Math.max(0, Math.round(anr.rect.x - (anr.mon ? anr.mon.x : 0)))
                top: Math.max(0, Math.round(anr.rect.y - (anr.mon ? anr.mon.y : 0)))
            }
            implicitWidth: Math.max(80, Math.round(anr.rect.w))
            implicitHeight: Math.max(60, Math.round(anr.rect.h))
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "nyxus-anr-veil"
            Rectangle {
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.soften(Theme.void_, 0.46)
                opacity: anr._p
                Rectangle {
                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: Theme.s4 }
                    height: 24
                    width: tag.implicitWidth + Theme.s5 * 2
                    radius: 12
                    color: Theme.soften(Theme.void_, 0.70)
                    border.width: 1
                    border.color: Theme.soften(Theme.copper, 0.7)
                    Text {
                        id: tag
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: qsTr("Not responding")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Font.Medium
                        color: Theme.text
                    }
                }
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; cursorShape: Qt.BusyCursor; onWheel: function (w) { w.accepted = true; } }
        }
    }

    // ── the question ─────────────────────────────────────────────────────
    // (Overlay, a layer above the veil, so the card is always the one that is under the pointer)
    LazyLoader {
        active: anr.open && anr.scr !== null
        PanelWindow {
            id: dlg
            screen: anr.scr
            anchors { top: true; left: true }
            readonly property real cw: 460
            readonly property real ch: col.implicitHeight + 2 * Theme.s7
            implicitWidth: cw
            implicitHeight: ch
            margins {
                left: Math.max(0, Math.round((anr.rect ? anr.rect.x - (anr.mon ? anr.mon.x : 0) + anr.rect.w / 2 : (anr.scr ? anr.scr.width / 2 : 400)) - dlg.cw / 2))
                top: Math.max(0, Math.round((anr.rect ? anr.rect.y - (anr.mon ? anr.mon.y : 0) + anr.rect.h / 2 : (anr.scr ? anr.scr.height / 2 : 300)) - dlg.ch / 2))
            }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            WlrLayershell.namespace: "nyxus-anr"

            FocusScope {
                id: card
                focus: true
                anchors.fill: parent
                opacity: anr._p
                Accessible.role: Accessible.AlertMessage
                Accessible.name: qsTr("%1 is not responding").arg(anr.app)
                Accessible.description: qsTr("Wait for it, or close the app.")
                Keys.onEscapePressed: function (ev) { anr.answer("wait"); ev.accepted = true; }
                Keys.onReturnPressed: function (ev) { anr.answer("wait"); ev.accepted = true; }
                Keys.onEnterPressed: function (ev) { anr.answer("wait"); ev.accepted = true; }
                Component.onCompleted: card.forceActiveFocus()

                StartSlab {
                    anchors.fill: parent
                    cornerRadius: Theme.r3
                    floorOn: true
                    floorAlpha: Theme.floorAlpha
                    seam: true
                }
                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s7 }
                    spacing: Theme.s5
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        SetGlyph { Layout.alignment: Qt.AlignTop; name: "warn"; size: Theme.iconRow; color: Theme.copper }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("NOT RESPONDING")
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro * 2
                                color: Theme.copper
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: qsTr("%1 is not responding").arg(anr.app)
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.Light
                                color: Theme.text
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: qsTr("It has stopped answering. You can wait a little longer for it to recover, or close it and lose anything in it you have not saved.")
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                color: Theme.textMuted
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Item { Layout.fillWidth: true }
                        SetButton {
                            text: qsTr("Close the app")
                            danger: true
                            confirmText: qsTr("Click again to close it")
                            onClicked: anr.answer("close")
                        }
                        SetButton {
                            text: qsTr("Wait")
                            primary: true
                            onClicked: anr.answer("wait")
                        }
                    }
                }
            }
        }
    }
}
