// Nyxus Suxyn - "<App> is not responding" (Q-033, win-anr).
//
// Hyprland notices a program that has stopped answering and starts its own stock dialog
// (`hyprland-dialog`). The wrapper nyxus-hyprland-dialog stands in for that one command: for the
// not-responding case it asks THIS surface to show the question and hands the answer back to Hyprland
// (it prints "Wait" or "Terminate", which is the whole contract); every other dialog goes to the real one.
//
//   the frozen window   dimmed in place (a veil the size of the window, with a small "Not responding" tag), but
//                       only while that rectangle shows it: when another window sits on top of it, or its desktop
//                       is not on screen, there is no veil and the card offers "Show it" (WinLogic.veilFits)
//   the question        a card over it: Wait (the safe default: Enter, Esc) / Close the app (asks twice). A new card
//                       ignores every press and key for its first READY_MS: a click aimed at the card before it
//                       (whose app woke up, or was answered) never arms or confirms anything on the next one. The
//                       second ask of "Close the app" counts only CONFIRM_GAP after the press before it, so a stray
//                       double-click can at most arm it. The card asks for the keyboard ON DEMAND (Q-033d): it has
//                       the keys when the compositor gives them to it (Hyprland on map, or a click on it) and never
//                       holds them, so a click on any window, or "Show it", takes them away (an exclusive layer made
//                       Hyprland refuse every window focus while the card was up). Keys that land on the card by
//                       accident can never close the app: "Close the app" is not in the Tab path until the pointer has
//                       moved on the card, or a Tab comes before any typing; typing takes it out of the path again;
//                       and while it is focused or armed, any key but Return/Enter/Space disarms it and moves the
//                       focus back to the card, where Esc and Enter mean Wait
//   it clears itself    when the program answers again Hyprland SIGKILLs the wrapper (no signal handler runs), so
//                       the shell watches the wrapper's pid itself (pidfd, no polling) and drops that card when it goes
//   one card per app    Hyprland asks once per frozen program; each question carries its own token and answer file
//                       (answer-<token>), the cards queue and are shown one at a time, each naming its app, so "Close
//                       the app" only ever reaches the program the card names
//
//   qs ipc call anr ask <address> <name> <token> <wrapper-pid>   demo <name>   hide <token|address>
//                   answer keep|close   has <token>   state
// The answer travels as files in $XDG_RUNTIME_DIR/nyxus/anr/ (ack-<token>, answer-<token>) that the wrapper watches.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "WinLogic.js" as WL

Scope {
    id: anr

    // the questions, oldest first: { token, addr, app, pid, t }. The card shows asks[0]; the rest wait their turn.
    property var asks: []
    readonly property var cur: anr.asks.length > 0 ? anr.asks[0] : null
    readonly property bool open: anr.cur !== null
    readonly property string addr: anr.cur ? anr.cur.addr : ""
    readonly property string app: anr.cur ? anr.cur.app : ""
    readonly property string token: anr.cur ? anr.cur.token : ""
    property string outcome: ""          // "" | wait | close | woke  (the last question's end)
    property int shown: 0                // how many questions were taken (for state())
    property int woke: 0                 // how many cleared themselves because the program answered again
    property var demoRect: null          // { x, y, w, h } when there is no compositor to ask (the fence)
    property int _seq: 0
    property bool keys: false            // the card on screen has the keyboard (Esc/Enter reach it); for state()
    property bool armed: false           // "Close the app" is armed (waiting for its second ask); for state()
    property bool reach: false           // "Close the app" is in the Tab path (pointer on the card / a clean Tab); for state()
    readonly property int readyMs: 1000  // READY_MS: a new card takes no press or key before this (R2-1)
    // "Close the app" confirms only on a press this long after the one before: longer than the system's double-click
    // time (Qt default 400 ms, some set 500), so no double-click ever arms AND confirms (Q-033c-fix defect 1)
    readonly property int confirmGapMs: Math.max(500, Qt.styleHints.mouseDoubleClickInterval + 100)

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nyxus/anr"
    readonly property var win: anr.addr !== "" ? WinCtl.byAddr[WinCtl.addr(anr.addr)] : null
    readonly property var rect: {
        if (anr.demoRect && anr.addr === "") return anr.demoRect;
        if (anr.win) return { x: anr.win.x, y: anr.win.y, w: anr.win.w, h: anr.win.h };
        return null;
    }
    // the veil only where the frozen window really shows (a demo has its own rectangle and nothing over it)
    readonly property bool veilOk: anr.addr === "" ? anr.demoRect !== null : WL.veilFits(anr.win, WinCtl.wins, anr.mon)
    readonly property var mon: anr.win ? WinCtl.monOfWin(anr.win) : (anr.demoRect ? { x: 0, y: 0, name: "" } : WinCtl.focusedMon())
    readonly property var scr: {
        var all = Quickshell.screens;
        if (anr.mon && anr.mon.name)
            for (var i = 0; i < all.length; i++)
                if (all[i].name === anr.mon.name) return all[i];
        return all.length ? all[0] : null;
    }

    // a token is ours to use in a file name only if it is plain: letters, digits, dash (the wrapper makes hex)
    function _cleanTok(t) { var s = String(t || ""); return /^[A-Za-z0-9-]{1,64}$/.test(s) ? s : ""; }
    function _write(name, text) {
        // written aside and moved in, so the wrapper never reads half a word
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && printf %s \"$3\" > \"$1/.$2\" && mv -f \"$1/.$2\" \"$1/$2\"",
                                 "sh", anr.dir, name, text]);
    }
    function _find(key) {
        var k = String(key || "");
        for (var i = 0; i < anr.asks.length; i++)
            if (anr.asks[i].token === k) return i;
        if (k !== "")
            for (i = 0; i < anr.asks.length; i++)
                if (anr.asks[i].addr !== "" && WinCtl.addr(anr.asks[i].addr) === WinCtl.addr(k)) return i;
        return -1;
    }
    function _drop(i) {
        if (i < 0 || i >= anr.asks.length) return;
        var a = anr.asks.slice();
        a.splice(i, 1);
        anr.asks = a;
        if (a.length === 0) anr.demoRect = null;
    }
    function show(address: string, name: string, token: string, pid: int): string {
        var tok = anr._cleanTok(token);
        if (tok === "") return "refused";
        if (anr._find(tok) >= 0) return "already " + tok;
        var a = String(address || "");
        var nm = String(name || "");
        var w = a !== "" ? WinCtl.byAddr[WinCtl.addr(a)] : null;
        if (nm === "" && w) nm = String(w.title || w.cls || "");
        if (nm === "") nm = qsTr("This program");
        anr.asks = anr.asks.concat([{ token: tok, addr: a, app: nm, pid: pid > 1 ? pid : 0, t: Date.now() }]);
        anr.outcome = "";
        anr.shown++;
        anr._write("ack-" + tok, String(anr.shown));    // "I have it" (queued counts): without this the wrapper runs the stock dialog
        if (pid > 1)
            watchC.createObject(anr, { tok: tok, command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", "-c", anr.watchPy, String(pid)] }).running = true;
        return (anr.asks.length > 1 ? "queued " : "shown ") + nm;
    }
    function demo(name: string): string {
        anr.demoRect = { x: 160, y: 120, w: 720, h: 420 };
        anr._seq++;
        return anr.show("", name, "demo-" + anr._seq, 0);
    }
    // the program answered again (the wrapper says so, or its pid is gone): that card goes, the next one shows
    function hide(key: string): string {
        var i = key === "" ? 0 : anr._find(key);
        if (i < 0 || !anr.open) return "none";
        anr._drop(i);
        return "hidden";
    }
    function _gone(tok) {
        var i = anr._find(tok);
        if (i < 0) return;                  // answered already: the wrapper printed it and ended
        anr._drop(i);
        anr.outcome = "woke";
        anr.woke++;
        // the wrapper was SIGKILLed and could not tidy up: its two hand-over files go with its card
        Quickshell.execDetached(["rm", "-f", "--", anr.dir + "/ack-" + tok, anr.dir + "/answer-" + tok]);
    }
    function answer(kind: string): string {
        if (!anr.open) return "none";
        var c = anr.cur;
        anr.outcome = kind === "close" ? "close" : "wait";
        anr._write("answer-" + c.token, anr.outcome === "close" ? "Terminate" : "Wait");
        anr._drop(0);
        return anr.outcome + " " + c.app;
    }
    function has(token: string): string { return anr._find(anr._cleanTok(token)) >= 0 && anr._cleanTok(token) !== "" ? "yes" : "no"; }
    function stateLine(): string {
        return (anr.open ? "open " + anr.app : "closed") + " queued=" + Math.max(0, anr.asks.length - 1) + " shown=" + anr.shown
               + " woke=" + anr.woke + (anr.outcome !== "" ? " last=" + anr.outcome : "") + (anr.open ? " keys=" + (anr.keys ? "yes" : "no") + " armed=" + (anr.armed ? "yes" : "no") + " reach=" + (anr.reach ? "yes" : "no") : "");
    }

    // Waits on the wrapper's pid with a pidfd (no polling) and ends when it does: Hyprland SIGKILLs the wrapper the
    // moment the program answers again. A pid that is gone already, or now belongs to something that is not the
    // dialog (reused), counts as gone. Read-only. setpriv --pdeathsig: the kernel ends the watcher with the shell (Q-043).
    readonly property string watchPy: "import os,select,sys\n"
        + "p=int(sys.argv[1])\n"
        + "try:\n fd=os.pidfd_open(p)\nexcept OSError:\n sys.exit(0)\n"
        + "try:\n c=open('/proc/%d/cmdline'%p,'rb').read()\nexcept OSError:\n sys.exit(0)\n"
        + "if b'dialog' not in c:\n sys.exit(0)\n"
        + "q=select.poll()\nq.register(fd,select.POLLIN)\nq.poll()\n"
    Component {
        id: watchC
        Process {
            id: wp
            property string tok: ""
            onExited: { anr._gone(wp.tok); wp.destroy(100); }
        }
    }

    property real _p: anr.open ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: anr.open ? Theme.curveRise : Theme.curveSink } }

    // ── the veil on the frozen window ────────────────────────────────────
    // The veil window stays up as long as there is a question, and only its look and its input come and go with
    // veilOk: a layer window appearing while the card has the keyboard made the compositor take the keyboard from
    // the card (Esc/Enter did nothing on the next card, fence q033c-esc7). Not shown, it is clear and lets every
    // click through (an empty input mask).
    LazyLoader {
        active: anr.open && anr.scr !== null
        PanelWindow {
            id: veil
            readonly property bool shows: anr.veilOk && anr.rect !== null
            // the rectangle can go null for a moment while the card moves to the next question (the loader is then
            // on its way out): read it through a fallback so no binding touches null
            readonly property var r: anr.rect || ({ x: 0, y: 0, w: 80, h: 60 })
            screen: anr.scr
            anchors { top: true; left: true }
            margins {
                left: Math.max(0, Math.round(veil.r.x - (anr.mon ? anr.mon.x : 0)))
                top: Math.max(0, Math.round(veil.r.y - (anr.mon ? anr.mon.y : 0)))
            }
            implicitWidth: Math.max(80, Math.round(veil.r.w))
            implicitHeight: Math.max(60, Math.round(veil.r.h))
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "nyxus-anr-veil"
            mask: Region { item: veil.shows ? veilFill : null }
            Rectangle {
                id: veilFill
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.soften(Theme.void_, 0.46)
                opacity: veil.shows ? anr._p : 0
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
            MouseArea { anchors.fill: parent; enabled: veil.shows; acceptedButtons: Qt.AllButtons; cursorShape: Qt.BusyCursor; onWheel: function (w) { w.accepted = true; } }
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
            property real colH: 160              // the card's column height (set by the card below)
            readonly property real ch: dlg.colH + 2 * Theme.s7
            implicitWidth: cw
            implicitHeight: ch
            margins {
                left: Math.max(0, Math.round((anr.rect ? anr.rect.x - (anr.mon ? anr.mon.x : 0) + anr.rect.w / 2 : (anr.scr ? anr.scr.width / 2 : 400)) - dlg.cw / 2))
                top: Math.max(0, Math.round((anr.rect ? anr.rect.y - (anr.mon ? anr.mon.y : 0) + anr.rect.h / 2 : (anr.scr ? anr.scr.height / 2 : 300)) - dlg.ch / 2))
            }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            // ON DEMAND, never exclusive (Q-033d): an exclusive layer makes Hyprland refuse focus to every window
            // while it is up ("Refusing a keyboard focus to a window because of an exclusive ls"), so "Show it" could
            // not activate the frozen window, no click gave any window the keyboard, and typing meant for another
            // window landed on the card. On demand, the compositor gives the card the keys when it maps (Hyprland)
            // or is clicked, and takes them back on a click anywhere else. Esc/Enter = Wait whenever it has them.
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            WlrLayershell.namespace: "nyxus-anr"

            // ONE card that moves on from question to question. Every change of question starts it afresh: "Close the
            // app" disarmed, and for readyMs it takes no press or key at all, not even the first click of "Close the
            // app" that only arms it (R2-1): a click or key aimed at the question before (its app woke up, or it was
            // just answered) never reaches the next app's card. The catcher below swallows the presses.
            // (One card rather than a new one per question: swapping the card item made the compositor take the
            // keyboard away from the card, so Esc/Enter did nothing on the next card, fence q033c-esc*.)
            FocusScope {
              id: card
              visible: anr.token !== ""
              property bool ready: false
              property double bornAt: Date.now()
              // "Close the app" is in the Tab path only once the user is plainly choosing on THIS card: the pointer
              // moved on it, or a Tab came before any typing. A typed key (letters, digits, arrows...) takes it out
              // again, so keys meant for another window never walk onto it (Q-033d, r2 defect 1).
              property bool reach: false
              property bool typed: false
              // the card's own focus spot (no button): forceActiveFocus on the FocusScope itself would hand the focus
              // back to the child that had it last, which could be "Close the app" (fence vq033d-d2c C2f)
              function home() { homeKey.forceActiveFocus(); }
              Item { id: homeKey; focus: true; width: 0; height: 0 }
              function pick(kind) { if (card.ready && Date.now() - card.bornAt >= anr.readyMs) anr.answer(kind); }
              function fresh() {
                  closeBtn._armed = false;
                  closeBtn._lastPress = 0;
                  card.reach = false;
                  card.typed = false;
                  card.ready = false;
                  card.bornAt = Date.now();
                  readyT.restart();
                  card.home();
              }
              Timer {
                  id: readyT
                  interval: anr.readyMs
                  running: true
                  onTriggered: { card.ready = true; card.home(); }
              }
              Connections {
                  target: anr
                  function onTokenChanged() { if (anr.token !== "") card.fresh(); }
              }
              focus: true
              // keys= in state() is the COMPOSITOR's keyboard (the window is active) and the card's own focus
              readonly property bool hasKeys: card.activeFocus && card.Window.active
              onHasKeysChanged: anr.keys = card.hasKeys
              readonly property bool closeArmed: closeBtn._armed
              onCloseArmedChanged: anr.armed = card.closeArmed
              onReachChanged: anr.reach = card.reach
              width: dlg.width
              height: dlg.height
              opacity: anr._p
              Accessible.role: Accessible.AlertMessage
              Accessible.name: qsTr("%1 is not responding").arg(anr.app)
              Accessible.description: qsTr("Wait for it, or close the app.")
              Keys.onEscapePressed: function (ev) { if (card.ready) anr.answer("wait"); ev.accepted = true; }
              Keys.onReturnPressed: function (ev) { if (card.ready) anr.answer("wait"); ev.accepted = true; }
              Keys.onEnterPressed: function (ev) { if (card.ready) anr.answer("wait"); ev.accepted = true; }
              Keys.onPressed: function (ev) { card.guard(ev); }
              function guard(ev) {
                  if (!card.ready) { ev.accepted = true; return; }   // Tab, Space: nothing yet
                  var k = ev.key;
                  var confirmKey = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space;
                  var nav = k === Qt.Key_Tab || k === Qt.Key_Backtab;
                  var mod = k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_Meta
                            || k === Qt.Key_AltGr || k === Qt.Key_Super_L || k === Qt.Key_Super_R;
                  // "Close the app" armed: only its own confirming key (Return/Enter/Space on it) may follow. Any
                  // other key, Tab and Shift included, is not an answer: it disarms and the focus leaves Close for the
                  // card itself (where Return/Enter = Wait), so no key typed in between can walk on to a close.
                  if (closeBtn._armed && !confirmKey) {
                      closeBtn._armed = false;
                      if (!nav && !mod) { card.typed = true; card.reach = false; }
                      card.home();
                      ev.accepted = true;
                      return;
                  }
                  // HF1 (Gate 2 r3): a Tab alone is NOT a choice (Hyprland hands the card the keys on map, and stray
                  // shell typing like Tab, Return, Return must never reach Close). Close joins the Tab path only after
                  // the pointer moves on the card or its body is clicked.
                  if (nav) return;
                  if (mod || confirmKey) return;
                  // typing (letters, digits, arrows...) is not choosing: Close leaves the Tab path, and the focus too
                  card.typed = true;
                  card.reach = false;
                  if (closeBtn.activeFocus) card.home();
              }
              // the pointer MOVING on the card (or a click on its body) is the user looking at it: "Close the app"
              // joins the Tab path. Only real movement counts: Qt re-sends a hover at the same spot whenever the
              // card repaints (a focus ring, the next question), and a pointer that just rests where the card came
              // up must not undo "typing took Close out of the path".
              HoverHandler {
                  id: cardHover
                  property point last: Qt.point(-1e6, -1e6)
                  onPointChanged: {
                      var p = cardHover.point.scenePosition;
                      var moved = Math.abs(p.x - cardHover.last.x) > 2 || Math.abs(p.y - cardHover.last.y) > 2;
                      cardHover.last = p;
                      if (moved && cardHover.hovered && card.ready) { card.reach = true; card.typed = false; }
                  }
              }
              TapHandler { onTapped: if (card.ready) { card.reach = true; card.typed = false; } }
              Binding { target: dlg; property: "colH"; value: col.implicitHeight }
              Component.onCompleted: { card.home(); anr.keys = card.hasKeys; }
              Component.onDestruction: { anr.keys = false; anr.armed = false; anr.reach = false; }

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
                          // more frozen apps wait their turn: said on the label line, so the card keeps its size and
                          // the button row has room for "Show it"
                          RowLayout {
                              Layout.fillWidth: true
                              spacing: Theme.s4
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
                                  horizontalAlignment: Text.AlignRight
                                  text: anr.asks.length === 2 ? qsTr("1 more app waiting")
                                        : anr.asks.length > 2 ? qsTr("%1 more apps waiting").arg(anr.asks.length - 1) : ""
                                  font.family: Theme.fUi
                                  font.pixelSize: Theme.tCaption
                                  color: Theme.copper
                                  elide: Text.ElideRight
                              }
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
                      // the frozen window is out of sight (another window on top of it, or another desktop): bring
                      // it forward so the user sees which app this is before choosing
                      SetButton {
                          visible: !anr.veilOk && anr.win !== null
                          text: qsTr("Show it")
                          onClicked: if (card.ready) WinCtl.focus(anr.addr)
                      }
                      SetButton {
                          id: closeBtn
                          text: qsTr("Close the app")
                          danger: true
                          confirmText: qsTr("Click again to close it")
                          confirmGapMs: anr.confirmGapMs
                          activeFocusOnTab: closeBtn.enabled && card.reach
                          // keys on Close go through the card's guard FIRST: a focused item's own Tab navigation runs
                          // before its parents see the key, so an armed Close must disarm here (Return/Enter/Space
                          // are SetButton's own handlers and never reach this)
                          Keys.onPressed: function (ev) { card.guard(ev); }
                          onClicked: card.pick("close")
                      }
                      SetButton {
                          text: qsTr("Wait")
                          primary: true
                          onClicked: card.pick("wait")
                      }
                  }
              }
              // swallows every press while the card is new (above the buttons; hover still reaches them)
              MouseArea {
                  anchors.fill: parent
                  z: 10
                  enabled: !card.ready
                  acceptedButtons: Qt.AllButtons
                  onWheel: function (w) { w.accepted = true; }
              }
            }
        }
    }
}
