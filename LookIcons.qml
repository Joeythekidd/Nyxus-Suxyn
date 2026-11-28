pragma Singleton
// LookIcons: where an APP icon comes from, by look (redesign build phase, 2026-11-28).
//
// Owner, 2026-11-28: "Icons must follow the active theme. The Start pinned plates... are hard-coded
// glacier blue/violet. On Magma (MSI) they must use the Magma accent tokens; on Glacier, glacier."
//
// The house app icons exist twice: NYXUS-Dark (glacier) and the NYXUS-Magma overlay (TRK-4212:
// the first-party app icons recoloured from the Magma tokens; it inherits NYXUS-Dark for the
// rest). The look already switches the GTK icon theme between the two (Prefs.applyHyprLook), but
// this shell asked `Quickshell.iconPath`, which answers from the icon theme the shell PROCESS
// started with, so the Start menu showed the glacier plates in both looks. This answers by look:
// on Magma, a name the Magma overlay draws comes from the overlay; everything else, and
// everything on Glacier, comes from the icon provider as before.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: li
    // name -> file URL, for every icon the Magma overlay draws (a user's own overlay wins)
    property var magma: ({})
    property bool listed: false
    readonly property var dirs: [Quickshell.env("HOME") + "/.local/share/icons/NYXUS-Magma/scalable/apps",
                                 "/usr/share/icons/NYXUS-Magma/scalable/apps"]
    Process {
        running: true
        command: ["sh", "-c", 'for d in "$@"; do if [ -d "$d" ]; then for f in "$d"/*.svg; do [ -e "$f" ] && echo "$f"; done; fi; done; exit 0',
                  "sh", li.dirs[0], li.dirs[1]]
        stdout: StdioCollector {
            onStreamFinished: {
                var m = {}, L = String(this.text).split("\n");
                for (var i = 0; i < L.length; i++) {
                    var p = L[i];
                    if (!p || p.length < 5) continue;
                    var n = p.substring(p.lastIndexOf("/") + 1, p.length - 4);
                    if (m[n] === undefined) m[n] = "file://" + p;
                }
                li.magma = m;
                li.listed = true;
            }
        }
    }
    function path(name) {
        var s = String(name || "");
        if (s === "") return "";
        if (s.charAt(0) === "/") return "file://" + s;
        if (s.indexOf("file://") === 0) return s;
        if (Theme.lookMagma && li.magma[s] !== undefined) return li.magma[s];
        return Quickshell.iconPath(s, true);
    }
}
