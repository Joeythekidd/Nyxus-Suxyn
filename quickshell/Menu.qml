// Nyxus Suxyn — the context menu's state, and nothing else.
//
// WHY THIS IS SEPARATE FROM ContextMenu.qml.
//
// The surface has to live somewhere in the scene graph; the *request* to open
// a menu comes from anywhere — the bar, the launcher, an app. A singleton for
// the state means a caller writes `Menu.openAt(x, y, items)` and never needs a
// reference to the surface, an id path, or a parent chain.
//
// It is deliberately NOT folded into Bus.qml, which is where every other
// cross-surface signal in this shell lives, for one practical reason: Bus is
// touched by nearly every piece of shell work, and a menu is a self-contained
// subsystem with its own vocabulary. Keeping it here means the two never
// collide in a merge, and Bus stays a list of toggles rather than growing an
// entry-model schema.
//
// ── THE ENTRY MODEL ───────────────────────────────────────────────────────
//
// An entry is a plain JS object. No component, no delegate, no type — because
// the callers are a QML bar, and (later) a shell script through IPC, and the
// only thing both can produce is data.
//
//   { label: "Copy",  icon: "clip", action: function () { ... } }
//   { label: "Mute",  check: true,     action: ... }   // shows a tick
//   { separator: true }
//   { label: "Output device", items: [ ...more entries... ] }  // submenu (`submenu:` also accepted)
//   { label: "Delete", danger: true,   action: ... }   // danger colour, destructive
//   { label: "Paste",  enabled: false }                // NOT SHOWN
//   { label: "Close",  trail: { glyph: "✕", action: ... } }  // a per-row second action
//   { label: "Rename", hint: "F2", ... }               // muted trailing hint
// `icon` is a 16 px ring-less glyph name: one of the drawn small-tier glyphs
// (st-icons/<name>-sm.svg) or a NyxIcon name. MenuModel.js holds the model.
//
// 2026-11-28 · OWNER RULING, LAYOUT_GRAMMAR 9c "no disabled rows": "Hide
// actions that aren't available; actions that are available must work." So
// `enabled: false` now means the row is NOT SHOWN (it used to be drawn grey),
// separators are repaired around what is removed (never first, last or
// doubled), and a menu with nothing left in it does not open at all.
//
// The header: `label` names what was clicked; the optional `icon` argument of
// openAt / openAtPointer (an app icon name) is drawn beside it.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "MenuModel.js" as MenuModel

Singleton {
    id: root

    // ── what is open ─────────────────────────────────────────────────
    property bool open: false
    property var items: []
    // Where the click happened, in screen coordinates. The surface clamps.
    property real anchorX: 0
    property real anchorY: 0
    // Which screen the click was on. A menu opening on the wrong monitor is
    // the classic multi-head bug, and it cannot be fixed after the fact
    // because the surface has already been laid out.
    property var anchorScreen: null

    // A label for the menu as a whole. Not decoration: it is what tells the
    // user WHICH thing they right-clicked, which is the entire premise —
    // "Clock" over the clock menu, a filename over a file menu.
    property string title: ""
    // An app icon name drawn beside the title (optional; "" = none).
    property string titleIcon: ""

    // Bumped on every open. The surface binds to it so that opening a second
    // menu while one is up is a fresh layout rather than a mutation of the
    // old one — the same nonce device Frame.qml uses, and for the same reason:
    // a counter a component binds to cannot fire into nothing.
    property int nonce: 0

    // ── the API ──────────────────────────────────────────────────────
    function openAt(x, y, entries, screen, label, icon) {
        // nothing that can act -> no menu (an empty card is a dead end)
        if (!entries || MenuModel.actionable(entries) === 0)
            return;
        root.items = entries;
        root.anchorX = x;
        root.anchorY = y;
        root.anchorScreen = screen || null;
        root.title = label || "";
        root.titleIcon = icon || "";
        root.nonce = root.nonce + 1;
        root.open = true;
    }

    // ── at the pointer, for windows that do not know where they are ──
    // QA 2026-11-20. A FloatingWindow (Files, Viewer, Reader) and the Start
    // menu's layer surface have no global position on Wayland: `win.x` is 0,
    // so `win.x + local` opened every one of their menus at the screen's
    // top-left. A context menu belongs at the pointer, so ask the compositor
    // where the pointer is (one `hyprctl` call per right-click, nothing
    // polls) and open there, in the coordinates of the monitor under it.
    // fbX/fbY are used only if that answer never comes back.
    // B-F4 (2026-12-02): requests QUEUE (first in, first out) instead of overwriting one slot, so two quick
    // right-clicks can no longer open the first menu with the second one's entries. The compositor is asked with
    // ONE `hyprctl --batch` call, with no `sh` in front of it.
    //
    // A surface that DOES know where it sits on its monitor (the Start menu: anchored, with margins) skips the
    // compositor altogether: it passes the click's own monitor-local coordinates and `direct = true`, and the
    // menu opens that same frame, at the click (fbX/fbY are then the click point, not a fallback).
    property var _ptrQueue: []
    property var _ptrReq: null
    function openAtPointer(entries, screen, label, fbX, fbY, icon, direct) {
        if (!entries || MenuModel.actionable(entries) === 0)
            return;
        if (direct === true) {
            root.openAt(fbX || 0, fbY || 0, entries, screen, label, icon);
            return;
        }
        root._ptrQueue.push({ entries: entries, screen: screen || null,
                              label: label || "", x: fbX || 0, y: fbY || 0,
                              icon: icon || "" });
        root._ptrNext();
    }
    function _ptrNext() {
        if (ptrProc.running || root._ptrQueue.length === 0)
            return;
        root._ptrReq = root._ptrQueue.shift();
        ptrProc.running = true;
    }
    Process {
        id: ptrProc
        command: ["hyprctl", "--batch", "j/cursorpos ; j/monitors"]
        stdout: StdioCollector {
            onStreamFinished: {
                const req = root._ptrReq;
                root._ptrReq = null;
                if (req) {
                    let x = req.x, y = req.y;
                    try {
                        const t = this.text;
                        const mx = /"x"\s*:\s*(-?[0-9.]+)/.exec(t);
                        const my = /"y"\s*:\s*(-?[0-9.]+)/.exec(t);
                        if (mx && my) {
                            x = Number(mx[1]);
                            y = Number(my[1]);
                            const i = t.indexOf("[");
                            const mons = i >= 0 ? JSON.parse(t.slice(i)) : [];
                            for (const m of mons) {
                                const sc = m.scale || 1;
                                const w = m.width / sc, h = m.height / sc;
                                if (x >= m.x && x < m.x + w && y >= m.y && y < m.y + h) {
                                    x -= m.x;
                                    y -= m.y;
                                    break;
                                }
                            }
                        }
                    } catch (e) {
                        console.warn("[Menu] pointer lookup failed:", e);
                    }
                    root.openAt(x, y, req.entries, req.screen, req.label, req.icon);
                }
                root._ptrNext();
            }
        }
        // hyprctl missing or failing: still open at the caller's fallback point, and keep the queue moving
        onExited: function (code) {
            if (code !== 0 && root._ptrReq) {
                const req = root._ptrReq;
                root._ptrReq = null;
                root.openAt(req.x, req.y, req.entries, req.screen, req.label, req.icon);
            }
            Qt.callLater(root._ptrNext);
        }
    }

    function close() {
        root.open = false;
        // The items are NOT cleared here. The close animation is still running
        // and a delegate mid-fade that suddenly has no model prints binding
        // errors and can flash empty. They are replaced on the next open,
        // which is the only moment it is safe.
    }

    // Convenience for the common shape: run a command and close.
    // PATH `nyxus-settings` is NYXUS Panel on this host (stars + orbs).
    // Raise QML Settings instead. ContextMenu.invoke is the live choke
    // (Bar menus go there); this covers the same argv if a caller uses run().
    function run(cmd) {
        var bin = (typeof cmd === "string") ? cmd : (cmd && cmd[0]);
        var s = String(bin || "");
        if (s === "@settings" || s.indexOf("nyxus-settings") !== -1
                || s.indexOf("nyxus_settings") !== -1
                || s.indexOf("io.nyxus.settings") !== -1) {
            var key = (typeof cmd === "string" || !cmd || cmd.length < 2)
                      ? "" : String(cmd[1]);
            Bus.openSettings(key);
            root.close();
            return;
        }
        Quickshell.execDetached(cmd);
        root.close();
    }
}
