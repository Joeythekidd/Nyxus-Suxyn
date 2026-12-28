// Nyxus Suxyn — the context menu surface. One menu, every surface.
//
// WIP-126. The owner asked for right-click to mean something everywhere:
// "right click on the bottom bar that will bring up something for all that;
// right click the background that would be like create new file etc; just like
// if you right click on an image you can save… I want this thing straight
// flawless with all the works."
//
// ── WHY THIS IS QML AND NOT THE ROFI SCRIPT ───────────────────────────────
//
// `nyxus-context-menu.sh` exists and works, and it stays — see the end of this
// note. But it cannot serve the bar. The bar is a QML surface, and asking it to
// spawn a subprocess to draw a menu *about its own clock* means a second
// process, a second toolkit, a second palette and a round-trip, every time you
// right-click your own taskbar. It would also never match: rofi themed to look
// like Nyxus Glass still is not Nyxus Glass, and the owner's word was
// "flawless".
//
// So the rule from docs/PLAN_CONTEXT_MENUS.md §4 applies — BOTH halves ship,
// and the cheap one is the safety net, exactly as Frame.qml keeps Hyprland's
// own border underneath the living paint. This surface is what you see when
// the shell is running. The script remains the fallback for when it is not,
// and remains the thing shell scripts and GTK apps can call.
//
// ── WHAT MAKES A CONTEXT MENU DIFFERENT FROM A PANEL ──────────────────────
//
// It belongs AT THE POINTER, and it must never leave the screen. That sounds
// obvious and it is exactly what the rofi version got wrong for months: rofi
// centres its window, so the desktop menu read as "its own separate window"
// rather than as a menu belonging to the click that summoned it (the owner
// said so on 2026-08-06). Clamping is not polish either — right-click near the
// bottom-right corner without it and half the entries are off-screen.
//
// Because this is a bar-anchored build, the menu FLIPS rather than merely
// clamping: a click near the bottom opens upward from the pointer, the way
// every taskbar menu on every platform does. Clamping alone would put the
// menu's top-left at the pointer and then shove it up, which slides it out
// from under the cursor.
//
// ── WIP-557 · AND WHY THE DESKTOP'S RIGHT-CLICK NOW COMES IN HERE ──────
//
// The note above says the script "stays" and "remains the fallback for when
// the shell is not running". That was the intent. It is not what shipped.
// Nothing ever asked this surface for a DESKTOP menu: `Menu.openAt` had
// exactly one caller in the entire shell — Bar.qml — so the QML menu served
// the shelf and nothing else. The desktop layer (nyxus_desktop.py) went
// straight to `nyxus-context-menu.sh`, which draws rofi. The "fallback" was
// the only path, which is why the owner kept reporting the same thing: "the
// right mouse click remember the odd one that didnt belong and wasnt themed
// or whatever thats still there."
//
// Measured, not assumed — from his own live session, 2026-08-12:
//
//   07:03:26,164 INFO click button=3 at (125, 432) icon_hit=False
//   07:03:26,167 INFO menu spawned: …/nyxus-context-menu.sh main (pid 94315)
//
// So the desktop asks THIS surface first, over IPC, and reaches the script
// only when it gets no answer — which is what "fallback" was always supposed
// to mean, and is the same pre-flight shape `nyxus-lock-guard` uses against
// the `lock` target.
//
// The IpcHandler lives in this file and not in shell.qml for two reasons: the
// menu's entry point belongs with the menu, and shell.qml already
// instantiates this component, so routing the desktop here costs no edit in a
// file another agent may be holding.
// ── 2026-11-28 · THE REDESIGN (Direction A, approved FxMenu render) ─────────
//
// The card is no longer drawn here. MenuCard.qml is the card — header, rows,
// separators, chevrons, the hover/keyboard tint, submenus, and the key logic
// as functions — ported from the approved mockup (FxMenuPanel / FxRow) onto
// the canonical floating glass (StartSlab, r3, floor 0.90). This file keeps
// what only a window can do: be the layer surface, find where the menu goes
// (at the pointer, flipped, clamped), give the card the keyboard, dismiss on
// a click outside, and DO what a chosen entry says (`invoke`). The split is
// what lets the card render and be tested in the sandboxed preview harness,
// where a layer-shell PanelWindow cannot run.
//
// What changed in behaviour, all owner rulings or INTERACTION_GAPS §14:
//   * `enabled: false` rows are NOT SHOWN (LAYOUT_GRAMMAR 9c) and separators
//     are repaired; a menu with nothing left does not open (Menu.qml).
//   * Submenus are real: `items: […]` opens a second card beside the row
//     (hover, click, Right/Enter/Space); Left/Esc close it. "Sort icons" is
//     now one, instead of a second menu replacing the first.
//   * Left/Right and type-to-find work; Up/Down/Home/End/Enter/Space/Esc and
//     Delete (a row's second action) work as before.
//   * Hover and keyboard focus are ONE tint on ONE row (hovering moves the
//     keyboard there, as before), not the old field + 2 px bar + ring. The
//     B2-c contrast notes that justified the old three-part cue (glacier field
//     1.14:1, left bar, focus ring) are in git history; the approved render
//     replaced that cue with the row tint + hairline border.
//   * Danger rows are Theme.swDanger (label and glyph), as SetButton's danger.
//   * The header can carry the clicked thing's app icon (Menu.titleIcon).
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import "MenuModel.js" as MenuModel

PanelWindow {
    id: root

    // `Menu.open` is the request; the fade animation keeps the surface alive
    // through the close so it does not vanish mid-fade.
    //
    // This read `fade.running`, and `fade` was the id of a Behavior. A Behavior
    // has no `running` property, so the whole expression evaluated to UNDEFINED
    // whenever `Menu.open` was false -- and an undefined binding does not
    // assign, so `visible` kept its default of true. The result shipped in
    // 2026.08.07: a full-screen, Overlay-layer, keyboard-Exclusive surface at
    // opacity 0, permanently mapped over everything. It ate every click and
    // every keystroke on the desktop while being completely invisible; only
    // compositor-level keybinds still worked, because Hyprland handles those
    // before any client sees them. qmllint had the answer all along --
    // "Member \"running\" not found on type \"Behavior\"" -- which is why
    // audit.sh now fails on missing-property rather than only counting
    // unresolved types.
    //
    // 2026-11-22 (overlay-bug): the fade-out linger is now a BOUNDED Timer, not
    // `fadeAnim.running`. A Qt Quick animation on Wayland is stepped by frame
    // callbacks; if the compositor withholds them from this surface (workspace
    // switch, a window opening over it) the animation can hang "running" and
    // this full-screen Overlay surface stays mapped for as long as it hangs.
    // The timer always ends, so the surface always unmaps.
    visible: Menu.open || lingerT.running
    Timer {
        id: lingerT
        interval: Theme.durQuick + 80
    }
    Connections {
        target: Menu
        function onOpenChanged() { if (!Menu.open) lingerT.restart(); }
        // Re-layout on a fresh open rather than mutating the open one.
        function onNonceChanged() { card.reset(); }
    }
    // A menu belongs to the moment it was opened in. If a window opens or
    // closes, or the workspace / monitor changes, the thing it was pointing at
    // may be gone: release the keyboard and the screen instead of waiting for a
    // click on a surface the user cannot see the reason for.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!Menu.open)
                return;
            const n = event.name;
            if (n === "openwindow" || n === "closewindow" || n === "workspace"
                    || n === "workspacev2" || n === "focusedmon"
                    || n === "movewindow" || n === "movewindowv2")
                Menu.close();
        }
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive, so Escape closes it and so the click that dismisses it cannot
    // also land on whatever is underneath. A menu that closes AND activates
    // the thing behind it is the single most annoying bug in this class.
    //
    // Only while it is actually open, though. Belt and braces after the above:
    // if this surface is ever mapped when it should not be, it must not also be
    // holding the keyboard hostage.
    WlrLayershell.keyboardFocus: Menu.open ? WlrKeyboardFocus.Exclusive
                                           : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-menu"

    // And it must not eat input either. SidePanel carries the same guard with
    // the same reasoning: an invisible surface with a full-screen input region
    // is indistinguishable from a broken desktop.
    mask: Region {
        width: Menu.open ? root.width : 0
        height: Menu.open ? root.height : 0
    }

    // ── geometry ─────────────────────────────────────────────────────
    // The card's height comes from the MODEL (MenuCard.fullHeight is computed
    // from the tidied entries, not from a laid-out column), because the
    // position has to be known BEFORE the first frame — a menu that lays out
    // at 0,0 and then jumps to the pointer is visible as a flicker.
    readonly property int menuW: Theme.wMenu
    readonly property int edgeGap: Theme.s2
    readonly property int bodyH: card.height

    // Anchor in this surface's coordinates. The surface spans one screen, and
    // Menu carries which screen the click was on.
    readonly property real ax: Menu.anchorX
    readonly property real ay: Menu.anchorY

    // Flip, then clamp. Order matters: flipping decides which corner of the
    // menu sits at the pointer, clamping then keeps that choice on-screen.
    // Owner 2026-08-19: bar-anchored menus keep Theme.s5 of air above chromeH
    // so they do not sit flush on the bar. Desktop clicks (well above the
    // zone) are unchanged.
    readonly property int floorY: root.height - Theme.chromeH - Theme.s5
    readonly property bool flipUp: root.ay + root.bodyH > root.floorY
    readonly property bool flipLeft: root.ax + root.menuW > root.width - root.edgeGap

    readonly property real px: Math.max(root.edgeGap, Math.min(
        root.flipLeft ? root.ax - root.menuW : root.ax,
        root.width - root.menuW - root.edgeGap))
    readonly property real py: Math.max(root.edgeGap, Math.min(
        root.flipUp ? root.ay - root.bodyH : root.ay,
        root.floorY - root.bodyH))

    // ── dismissal ────────────────────────────────────────────────────
    // Anywhere outside the cards. Accepts every button: right-clicking the
    // desktop while a menu is open should close this one, not stack a second.
    // PRP-0491: accept the press so the closing click is swallowed, and close
    // on release/cancel so the input mask stays mapped until the button is up
    // (dropping the mask mid-press lost the release and ate the next click).
    MouseArea {
        id: dismissArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: function (mouse) { mouse.accepted = true; }
        onReleased: Menu.close()
        onCanceled: Menu.close()
    }

    // ── keyboard ─────────────────────────────────────────────────────
    // Every key goes to the card (MenuCard.handleKey): Up/Down, Home/End,
    // Enter/Return/Space, Right/Left (submenus), Esc, Delete (the row's second
    // action) and letters (type-to-find). The card routes them to an open
    // submenu itself.
    //
    // `Menu.open` gates `focus` as well as the layershell's keyboardFocus, so
    // the closing fade cannot swallow a keystroke meant for the desktop.
    //
    // ⚠ Keys has NO `onHomePressed` / `onEndPressed` — assigning one took the
    // whole shell down once (see git history). One generic onPressed avoids
    // the trap entirely.
    Item {
        anchors.fill: parent
        focus: Menu.open
        Keys.onPressed: function (event) {
            // isAutoRepeat: a held Enter / Space / Delete must not confirm what its first press armed
            event.accepted = card.handleKey(event.key, event.text, event.modifiers, event.isAutoRepeat);
        }
    }

    // ONE implementation, two front ends — the pointer and the keyboard both
    // reach it through the card's `picked` signal. Writing the close-then-
    // dispatch sequence twice is how the two paths drift, and this repo has
    // shipped that fault before.
    // PATH `nyxus-settings` is NYXUS Panel on this host (`~/.local/bin`,
    // class `io.nyxus.settings`, stars + orbs). Bar.qml still ships
    // `cmd: ["nyxus-settings", …]` (BQ; not edited). Catch it here so every
    // QML menu — Start is already QML, the shelf was not — raises
    // Settings.qml instead of exec'ing the other product.
    function isNyxusSettingsCmd(cmd) {
        if (typeof cmd === "string") {
            if (cmd === "nyxus-settings" || cmd === "@settings") return true;
            return cmd.indexOf("nyxus-settings") !== -1
                || cmd.indexOf("nyxus_settings") !== -1
                || cmd.indexOf("io.nyxus.settings") !== -1;
        }
        if (!cmd || !cmd.length) return false;
        var bin = String(cmd[0]);
        return bin === "nyxus-settings" || bin === "@settings"
            || bin.indexOf("nyxus-settings") !== -1
            || bin.indexOf("nyxus_settings") !== -1
            || bin.indexOf("io.nyxus.settings") !== -1;
    }
    function settingsKeyFromCmd(cmd) {
        if (typeof cmd === "string" || !cmd || cmd.length < 2)
            return "";
        return String(cmd[1]);
    }

    function invoke(entry) {
        if (MenuModel.hasKids(entry))
            return;                      // a submenu row opens its card; the card handles that
        // Close FIRST. An action that opens a window wants the menu already
        // gone, and an action that throws must not leave the menu stuck open
        // over the desktop.
        Menu.close();
        if (typeof entry.action === "function")
            entry.action();
        else if (entry.cmd) {
            if (root.isNyxusSettingsCmd(entry.cmd))
                Bus.openSettings(root.settingsKeyFromCmd(entry.cmd));
            else
                Quickshell.execDetached(entry.cmd);
        }
    }
    // A per-row second action (the x that closes one window in the bar's
    // window list): close, then run it — never the row's own action.
    function runTrail(entry) {
        if (!entry || !entry.trail || typeof entry.trail.action !== "function")
            return;
        Menu.close();
        entry.trail.action();
    }

    // ── the menu: the card and every submenu card ────────────────────
    // `menuLayer` is the submenus' parent (MenuCard.subLayer): a submenu lies
    // outside its parent card, and Qt Quick does not deliver the pointer to a
    // child outside its parent's bounds, so the cards are siblings here. Its
    // coordinates ARE the surface's, which is what MenuCard's hostX/hostY
    // placement assumes. The fade lives on the layer so submenus fade with it.
    Item {
        id: menuLayer
        anchors.fill: parent
        opacity: Menu.open ? 1 : 0
        Behavior on opacity {
            // The id belongs on the ANIMATION, not the Behavior: a Behavior has
            // no `running` property. See the note on `visible`.
            NumberAnimation {
                id: fadeAnim
                duration: Theme.openMs(Menu.open)
                easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(Menu.open)
            }
        }

        MenuCard {
            id: card
            x: root.px
            y: root.py
            entries: Menu.items
            title: Menu.title
            titleIcon: Menu.titleIcon
            hostX: root.px
            hostY: root.py
            boundsW: root.width
            boundsFloor: root.floorY
            edgeGap: root.edgeGap
            maxHeight: root.floorY - 2 * root.edgeGap
            subLayer: menuLayer
            onPicked: entry => root.invoke(entry)
            onTrailPicked: entry => root.runTrail(entry)
            onDismissRequested: Menu.close()

            // Grows out of the corner the pointer is at, so the menu reads as
            // coming FROM the click rather than appearing near it.
            transform: Scale {
                origin.x: root.flipLeft ? card.width : 0
                origin.y: root.flipUp ? card.height : 0
                xScale: Menu.open ? 1 : 0.94
                yScale: Menu.open ? 1 : 0.94
                Behavior on xScale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                Behavior on yScale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
            }
        }
    }

    // ══ WIP-557 · THE DESKTOP'S RIGHT-CLICK ═════════════════════
    //
    // The actions are NOT reimplemented here. Every one of them that is more
    // than "launch this program" is dispatched to `nyxus-context-menu.sh act
    // …`, a mode that draws nothing at all. One implementation of "make a
    // uniquely-named New Folder", one of "poke the desktop's IPC socket", two
    // front ends. Rewriting them in JS would be a second answer to the same
    // question, and this repo has shipped that fault five times.
    //
    // 2026-11-28: every row carries a 16 px ring-less glyph (`icon`): the drawn
    // small-tier glyph where the approved menu icon study has one
    // (st-icons/<name>-sm.svg), otherwise a NyxIcon name. Rows doing different
    // things get different glyphs (LAYOUT_GRAMMAR 9c rule 4).
    readonly property string ctxScript: "nyxus-context-menu.sh"

    // ── Phase 10: the desktop's clipboard, through files-io.py (the Files app's own engine) ──
    // Copy puts text/uri-list on the clipboard, Cut puts x-special/gnome-copied-files "cut" (what every file
    // manager reads as a move). Paste is a copy, or for a cut a VERIFIED move (rename on one drive, copy ->
    // verify -> remove across drives), never overwriting ("name (2)"), one Ctrl+Z step in Files; a cut that
    // finished empties the clipboard. It used to go through the desktop program's --paste, which the MSI's
    // installed desktop does not have, so Paste there did nothing.
    readonly property string filesIo: Quickshell.shellPath("files-io.py")
    readonly property string desktopDir: (Quickshell.env("XDG_DESKTOP_DIR") || (Quickshell.env("HOME") + "/Desktop"))
    function clipCmd(op, path) { return ["python3", root.filesIo, "clipset", op, path]; }
    function pasteToDesktop() {
        pasteProc.running = false;
        pasteProc.command = ["sh", "-c", 'mkdir -p "$1" && exec python3 "$2" pasteto "$1"', "sh", root.desktopDir, root.filesIo];
        pasteProc.running = true;
    }
    Process {
        id: pasteProc
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).trim().split("\n"), r = null;
                for (var i = lines.length - 1; i >= 0 && !r; i--) {
                    try { var j = JSON.parse(lines[i]); if (j.done) r = j; } catch (e) { }
                }
                if (!r) return;
                var n = (r.made || []).length;
                Quickshell.execDetached(["notify-send", "-a", "Desktop",
                    r.ok ? (r.op === "move" ? qsTr("Moved to the desktop") : qsTr("Pasted to the desktop")) : qsTr("Paste"),
                    r.ok ? (n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(n)) + (r.summary ? " — " + r.summary : "") : (r.summary || r.error || qsTr("Nothing was pasted"))]);
                Quickshell.execDetached(root.actCmd("refresh"));
            }
        }
    }

    function actCmd(action, arg) {
        return arg === undefined ? [root.ctxScript, "act", action]
                                 : [root.ctxScript, "act", action, arg];
    }

    // Sort is a real submenu now (it used to be a second menu that replaced
    // the first at the same anchor, because submenus did not exist).
    function sortEntries() {
        return [
            { label: qsTr("By name"),          icon: "type",   cmd: root.actCmd("sort", "name") },
            { label: qsTr("By kind"),          icon: "filter", cmd: root.actCmd("sort", "kind") },
            { label: qsTr("By date modified"), icon: "cal",    cmd: root.actCmd("sort", "mtime") },
            { label: qsTr("By size"),          icon: "zoom",   cmd: root.actCmd("sort", "size") },
            { separator: true },
            { label: qsTr("Snap to grid"),     icon: "applications-all",   cmd: root.actCmd("sort", "grid") },
            { label: qsTr("Auto-arrange"),     icon: "bolt",   cmd: root.actCmd("sort", "auto") }
        ];
    }

    // New ▸ (audit K2): a folder and a few ready documents. Each is made on the desktop under a free name
    // ("Name", "Name (2)" ...), never over an existing file, then the desktop is refreshed.
    function newDoc(name, ext, body) {
        Quickshell.execDetached(["python3", "-c",
            "import os,sys,subprocess\nd=os.path.expanduser('~/Desktop');os.makedirs(d,exist_ok=True)\n"
            + "n,e,b=sys.argv[1:4];p=os.path.join(d,n+e);k=1\n"
            + "while os.path.exists(p):\n k+=1;p=os.path.join(d,'%s (%d)%s'%(n,k,e))\n"
            + "open(p,'w').write(b)\nsubprocess.run([sys.argv[4],'act','refresh'])",
            name, ext, body, root.ctxScript]);
    }
    function newEntries() {
        return [
            { label: qsTr("Folder"),            icon: "folder", art: "folder", cmd: root.actCmd("new-folder") },
            { separator: true, label: qsTr("Documents") },
            { label: qsTr("Text document"),     icon: "note",   art: "text-plain", cmd: root.actCmd("new-text-file") },
            { label: qsTr("Markdown note"),     icon: "note",   art: "text-plain", action: function () { root.newDoc(qsTr("New note"), ".md", "# " + qsTr("Untitled") + "\n\n"); } },
            { label: qsTr("Spreadsheet (CSV)"), icon: "grid",   art: "x-office-spreadsheet", action: function () { root.newDoc(qsTr("New spreadsheet"), ".csv", ",,\n"); } },
            { label: qsTr("Shell script"),      icon: "code",   art: "application-x-shellscript", action: function () { root.newDoc(qsTr("New script"), ".sh", "#!/bin/sh\n\n"); } }
        ];
    }

    // ── the desktop layer's view state (read when the menu opens), and the way to command it ──
    readonly property string deskStatePath: Quickshell.env("HOME") + "/.config/nyxus/desktop-icons.json"
    readonly property string deskUndoPath: Quickshell.env("HOME") + "/.local/state/nyxus/desktop-undo.json"
    FileView { id: stateFile; path: root.deskStatePath; blockLoading: true; printErrors: false }
    FileView { id: undoFile;  path: root.deskUndoPath;  blockLoading: true; printErrors: false }
    function readJson(fv, fallback) {
        try { fv.reload(); var t = fv.text(); return t ? JSON.parse(t) : fallback; } catch (e) { return fallback; }
    }
    function deskSend(line) {
        Quickshell.execDetached(["python3", "-c",
            "import socket,os,sys\ns=socket.socket(socket.AF_UNIX);s.settimeout(2)\n"
            + "s.connect(os.path.join(os.environ.get('XDG_RUNTIME_DIR','/tmp'),'nyxus-desktop.sock'))\n"
            + "s.sendall((sys.argv[1]+'\\n').encode());s.recv(64)", line]);
    }
    function undoText() {
        var j = root.readJson(undoFile, []);
        return (j && j.length > 0 && j[j.length - 1].label) ? String(j[j.length - 1].label) : "";
    }
    function mark(on) { return on ? "check" : ""; }
    function viewEntries(st) {
        var sz = st.icon_size || "medium";
        return [
            { label: qsTr("Icon size"), icon: "zoom", items: [
                { label: qsTr("Small icons"),  icon: root.mark(sz === "small"),  action: function () { root.deskSend("VIEW icon_size small"); } },
                { label: qsTr("Medium icons"), icon: root.mark(sz === "medium"), action: function () { root.deskSend("VIEW icon_size medium"); } },
                { label: qsTr("Large icons"),  icon: root.mark(sz === "large"),  action: function () { root.deskSend("VIEW icon_size large"); } } ] },
            { separator: true },
            { label: qsTr("Auto-arrange icons"), icon: root.mark(st.auto_arrange === true), action: function () { root.deskSend("VIEW auto_arrange toggle"); } },
            { label: qsTr("Align icons to grid"), icon: "applications-all", enabled: st.auto_arrange !== true && st.hide_icons !== true,
              action: function () { root.deskSend("VIEW align"); } },
            { label: qsTr("Snap icons to grid"), icon: root.mark(st.snap_to_grid === true), action: function () { root.deskSend("VIEW snap_to_grid toggle"); } },
            { separator: true },
            { label: qsTr("Show desktop icons"), icon: root.mark(st.hide_icons !== true), action: function () { root.deskSend("VIEW hide_icons toggle"); } }
        ];
    }
    function sortByEntries(st) {
        var m = st.sort || "name";
        return [
            { label: qsTr("Name"),          icon: root.mark(m === "name"),  action: function () { root.deskSend("VIEW sort name"); } },
            { label: qsTr("Type"),          icon: root.mark(m === "kind"),  action: function () { root.deskSend("VIEW sort kind"); } },
            { label: qsTr("Date modified"), icon: root.mark(m === "mtime"), action: function () { root.deskSend("VIEW sort mtime"); } },
            { label: qsTr("Size"),          icon: root.mark(m === "size"),  action: function () { root.deskSend("VIEW sort size"); } }
        ];
    }

    function desktopEntries() {
        var st = root.readJson(stateFile, {});
        var undoLabel = root.undoText();
        return [
            { label: qsTr("New"), icon: "plus", items: root.newEntries() },
            // Paste whatever files are on the clipboard (Files' Copy/Cut, or the icon
            // menu's "Copy file") onto the desktop. Never overwrites: "name (2)".
            { label: qsTr("Paste"),             icon: "edit-paste-symbolic", hint: "Ctrl+V", action: function () { root.pasteToDesktop(); } },
            { label: qsTr("Add app to desktop…"), icon: "list-add-symbolic", action: function () {
                Bus.launcherOpen = true;
            } },
            { separator: true, label: qsTr("Places") },
            { label: qsTr("Open in terminal"),  icon: "utilities-terminal-symbolic",  art: "nyxus-terminal", cmd: root.actCmd("open-terminal") },
            { label: qsTr("Open Files"),        icon: "home", art: "nyxus-files", cmd: root.actCmd("open-files") },
            { label: qsTr("Recents"),           icon: "clock", cmd: root.actCmd("recents") },
            { label: qsTr("Eject USB"),         icon: "usb",   cmd: root.actCmd("usb") },
            { separator: true, label: qsTr("Desktop") },
            { label: qsTr("Change wallpaper…"), icon: "img",   action: function () { Bus.openSettings("wallpaper"); } },
            // QML Settings — do not exec `nyxus-settings`. On this host PATH
            // finds ~/.local/bin/nyxus-settings (NYXUS Panel, stars + orbs).
            // Bus.openSettings is the one choke point (WIP-599 / TRK-923).
            { label: qsTr("Personalize…"), icon: "brush", action: function () {
                Bus.openSettings("appearance");
            } },
            { label: qsTr("Display settings"), icon: "display", action: function () {
                Bus.openSettings("display");
            } },
            // 2026-12-02: View / Sort by / Refresh / Undo, as on Windows and macOS. They talk to the desktop layer
            // over its socket (VIEW ... / UNDO); the state is desktop-icons.json, the undo steps desktop-undo.json.
            { label: qsTr("View"), icon: "grid", items: root.viewEntries(st) },
            { label: qsTr("Sort by"), icon: "list", items: root.sortByEntries(st) },
            { label: qsTr("Refresh"), icon: "view-refresh", hint: "F5", action: function () { root.deskSend("VIEW refresh"); } },
            { label: undoLabel !== "" ? undoLabel : qsTr("Undo"), icon: "prev", hint: "Ctrl+Z", enabled: undoLabel !== "",
              action: function () { root.deskSend("UNDO"); } },
            { separator: true, label: qsTr("System") },
            { label: qsTr("System info"), icon: "computer-laptop", action: function () {
                Bus.openSettings("about");
            } },
            // WIP-114: never lock an account with no password. The guard is
            // the single choke point for every lock route in this build.
            { label: qsTr("Lock screen"),       icon: "system-lock-screen", cmd: ["nyxus-lock-guard"] },
            { label: qsTr("Power…"), icon: "power", action: function () { Bus.togglePower(); } }
        ];
    }

    function iconTitle(path) {
        var s = String(path || "");
        var n = s.lastIndexOf("/");
        return n < 0 ? s : s.slice(n + 1);
    }

    // The header names what was clicked. A desktop launcher (`*.desktop`) is
    // named by its file stem — "nyxus-reddit", as the approved render shows —
    // and carries its app's icon when the launcher's id is an installed app
    // (exact id only: a guessed icon is a wrong icon).
    function headTitle(path) {
        return root.iconTitle(path).replace(/\.desktop$/, "");
    }
    function headIcon(path) {
        var s = String(path || "");
        if (!/\.desktop$/.test(s))
            return "";
        var de = DesktopEntries.byId(root.headTitle(s));
        return (de && de.icon) ? String(de.icon) : "";
    }

    // An app's icon starts the app; xdg-open would show the launcher as text (T-0160).
    function isLauncher(path) { return /\.desktop$/.test(String(path || "")); }
    function startLine(openLine) { return String(openLine).replace(/^xdg-open /, "nyxus-desktop --open "); }

    function isArchivePath(path) {
        var s = String(path || "").toLowerCase();
        var suffixes = [".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2",
                        ".tbz2", ".tar.xz", ".txz", ".tar.zst", ".tzst",
                        ".7z", ".rar", ".gz", ".bz2", ".xz", ".zst"];
        for (var i = 0; i < suffixes.length; i++)
            if (s.length >= suffixes[i].length
                    && s.substring(s.length - suffixes[i].length) === suffixes[i])
                return true;
        return false;
    }

    // TRK-1510 · per-icon right-click. Rows match nyxus-context-menu.sh
    // `_icon_menu` and dispatch through `act`, so Open with / Rename / Delete
    // keep the script's pickers instead of a second implementation. "Set as
    // wallpaper" lives HERE, not in desktopEntries — that split is what
    // 13q38 now computes (it used to forbid the string anywhere in this file
    // because this file had no per-file mode).
    // 2026-11-28: grouped by separators as the approved render groups the
    // first seven rows (open · pin/add | folder · terminal · root | …).
    function iconEntries(path, isImage) {
        var rows = [
            { label: qsTr("Open"),                   icon: "document-open-symbolic",      cmd: root.actCmd("open", path) },
            { label: qsTr("Open with…"),             icon: "document-open-with-symbolic", cmd: root.actCmd("open-with", path) },
            { label: qsTr("Pin to bar"), icon: "view-pin-symbolic", action: function () {
                if (root.isLauncher(path))
                    Tasks.pinApp(root.startLine(Tasks.openLine(path)), root.headTitle(path), root.headIcon(path) || "application-x-executable");
                else
                    Tasks.pinApp(Tasks.openLine(path), root.iconTitle(path), "folder");
            } },
            { label: qsTr("Add to desktop"), icon: "list-add-symbolic", action: function () {
                if (root.isLauncher(path))
                    Bus.addToDesktop(Tasks.oneLine(root.headTitle(path)), root.startLine(Tasks.openEntry(path)), root.headIcon(path) || "application-x-executable");
                else
                    Bus.addToDesktop(Tasks.oneLine(root.iconTitle(path)), Tasks.openEntry(path), "folder");
            } },
            { separator: true, label: qsTr("Location") },
            { label: qsTr("Open containing folder"), icon: "system-file-manager-symbolic", art: "folder", cmd: root.actCmd("open-folder", path) },
            { label: qsTr("Open in terminal"),       icon: "utilities-terminal-symbolic",  art: "nyxus-terminal", cmd: root.actCmd("open-terminal", path) },
            { label: qsTr("Open as root"),           icon: "dialog-password-symbolic",     cmd: root.actCmd("open-root", path) },
            { separator: true, label: qsTr("This item") },
            { label: qsTr("Cut"),              icon: "cut",   hint: "Ctrl+X", cmd: root.clipCmd("cut", path) },
            { label: qsTr("Copy"),             icon: "copy",  hint: "Ctrl+C", cmd: root.clipCmd("copy", path) },
            { label: qsTr("Copy path"),              icon: "code",  cmd: root.actCmd("copy-path", path) },
            { label: qsTr("Previous versions"),      icon: "log",   cmd: root.actCmd("prev-versions", path) }
        ];
        if (isImage)
            rows.push({ label: qsTr("Set as wallpaper"), icon: "star", cmd: root.actCmd("wallpaper", path) });
        rows.push({ separator: true, label: qsTr("Archives") });
        if (root.isArchivePath(path)) {
            rows.push({ label: qsTr("Extract here"),      icon: "dl",  cmd: root.actCmd("extract-here", path) });
            rows.push({ label: qsTr("Extract to folder"), icon: "box", cmd: root.actCmd("extract-to", path) });
        }
        rows.push({ label: qsTr("Create archive"), icon: "layers", cmd: root.actCmd("create-archive", path) });
        rows.push(
            { separator: true },
            { label: qsTr("Rename…"),            icon: "pen",    cmd: root.actCmd("rename", path) },
            { label: qsTr("Scan with Hemera"),   icon: "shield", cmd: root.actCmd("scan", path) },
            { separator: true },
            { label: qsTr("Move to Trash"),      icon: "trash",  cmd: root.actCmd("trash", path) },
            { label: qsTr("Delete permanently"), icon: "x", danger: true, confirm: true,
              cmd: root.actCmd("delete", path) },
            { separator: true },
            { label: qsTr("Properties"),         icon: "info",   cmd: root.actCmd("properties", path) }
        );
        return rows;
    }

    IpcHandler {
        target: "menu"

        // ⚠ EVERY function returns a STRING, for the reason shell.qml records
        // against the `lock` target: `qs ipc call` prints "Target not found."
        // and still exits 0, so a caller cannot use the exit status to tell
        // "the shell drew the menu" from "there is no shell". nyxus_desktop.py
        // matches the OUTPUT, and falls back to the rofi script on anything
        // else — including this handler never having been reached.
        function ready(): string { return "ready"; }

        // ── scripting doors (redesign build phase): close a menu, read what is showing, and send
        // it a key by name, so the surface can be driven and checked without injecting input into
        // the session. They change nothing the pointer and keyboard could not.
        function close(): string { Menu.close(); return "closed"; }
        function state(): string {
            var rows = card.rows || [], names = [];
            for (var i = 0; i < rows.length; i++)
                names.push(rows[i].separator ? "|" : String(rows[i].label) + ((rows[i].items || rows[i].submenu) ? " >" : ""));
            var sub = card.sub ? (card.sub.rows || []).map(function (r) { return r.separator ? "|" : String(r.label); }) : [];
            return JSON.stringify({ open: Menu.open, title: Menu.title, icon: Menu.titleIcon,
                                    x: Math.round(card.x), y: Math.round(card.y), w: Math.round(card.width), h: Math.round(card.height),
                                    current: card.currentIndex >= 0 && rows[card.currentIndex] ? String(rows[card.currentIndex].label) : "",
                                    rows: names, sub: sub, subAt: card.sub ? [Math.round(card.sub.x), Math.round(card.sub.y)] : [] });
        }
        function key(name: string): string {
            var map = { "Down": Qt.Key_Down, "Up": Qt.Key_Up, "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Home": Qt.Key_Home,
                        "End": Qt.Key_End, "Escape": Qt.Key_Escape, "Enter": Qt.Key_Return, "Space": Qt.Key_Space };
            if (!Menu.open) return "no menu";
            // this door goes through the same confirm as a key press: two calls in a row inside the
            // double-click interval do not confirm a danger row (MenuModel.confirmStep)
            if (map[name] !== undefined) return card.handleKey(map[name], "", 0) ? "handled" : "ignored";
            if (name.length === 1) return card.handleKey(0, name, 0) ? "handled" : "ignored";
            return "unknown key";
        }

        // x/y are SCREEN coordinates. The desktop layer spans the whole
        // output at the BOTTOM layer with no margins, so its surface-local
        // click coordinates are already screen coordinates — the mapToGlobal
        // trap Bar.qml documents (WIP-135) does not apply here.
        function desktop(x: int, y: int): string {
            Menu.openAt(x, y, root.desktopEntries(), null, "Desktop");
            return "opened";
        }

        // TRK-1510 · icon(x, y, path, kind). kind is "image" or anything
        // else; "image" is the only value that shows Set as wallpaper
        // (GAP-937: a row that always appears and works on one file in ten
        // teaches people it is broken).
        function icon(x: int, y: int, path: string, kind: string): string {
            var p = String(path || "");
            if (!p.length)
                return "missing";
            Menu.openAt(x, y, root.iconEntries(p, kind === "image"),
                        null, root.headTitle(p), root.headIcon(p));
            return "opened";
        }
    }
}
