pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Apps & defaults.   MODULE 6.
//
// Backend: `xdg-mime query default` / `xdg-mime default`. Same handlers
// the same handlers the desktop already uses. This is the glass surface
// for the handful a person actually changes (browser, photos, mail,
// files). It is not the installed-package dump — that dump is what made
// first-open feel like too much. Uninstall stays in the package manager.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Apps & defaults")
    blurb: qsTr("Which app opens the browser, photos, mail, and files.")

    property var everyday: []
    property var media: []
    property var documents: []
    property bool probed: false
    property bool lastFailed: false

    readonly property var everydayIds: ["browser", "mail", "files"]
    readonly property var mediaIds: ["photos", "video", "music"]
    readonly property var documentIds: ["pdf", "text"]

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        probe.running = true;
    }

    Component.onCompleted: probe.running = true

    // ── TRK-4300 · a role is a FAMILY of types, not one ─────────────────
    // Until 2026-11-20 each role set exactly one MIME type (Photos =
    // image/jpeg), so a PNG still opened in whatever had it before. The
    // probe and the write now live in settings-io.py next to this file:
    // `defaults-list` reports the handler of the role's primary type
    // (`xdg-mime query default`) plus how many of that app's family types
    // it already owns in mimeapps.list; `defaults-set ROLE APP` runs ONE
    // `xdg-mime default APP t1 t2 …` over every type the app declares in
    // the family (image/* for Photos, text/* minus text/html for Plain
    // text, …), then queries each type back and reports how many took.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property string lastNote: ""

    Process {
        id: probe
        running: false
        command: ["python3", page.io, "defaults-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v;
                try {
                    v = JSON.parse(String(this.text));
                } catch (e) {
                    page.lastFailed = true;
                    page.probed = true;
                    return;
                }
                if (!v.ok) {
                    page.lastFailed = true;
                    page.lastNote = String(v.error || "");
                    page.probed = true;
                    return;
                }
                var rows = v.roles || [];
                var ev = [], me = [], doc = [];
                for (var i = 0; i < rows.length; ++i) {
                    var r = rows[i];
                    if (page.everydayIds.indexOf(r.id) >= 0)
                        ev.push(r);
                    else if (page.mediaIds.indexOf(r.id) >= 0)
                        me.push(r);
                    else
                        doc.push(r);
                }
                page.everyday = ev;
                page.media = me;
                page.documents = doc;
                page.probed = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.lastFailed = true;
            }
        }
    }

    Process {
        id: setter
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.lastFailed = true;
                    page.lastNote = "";
                    return;
                }
                page.lastFailed = !v.ok;
                page.lastNote = v.ok
                    ? (v.total === 1 ? qsTr("%1 now opens this type.").arg(String(v.label))
                                     : qsTr("%1 now opens all %2 types it supports here.")
                                           .arg(String(v.label)).arg(v.total))
                    : qsTr("Only %1 of %2 types changed: %3").arg(v.verified || 0)
                          .arg(v.total || 0).arg(String(v.error || ""));
            }
        }
        onRunningChanged: {
            if (!setter.running)
                probe.running = true;
        }
    }

    // Instrument figures, all read from the probe above.
    readonly property var allRoles: page.everyday.concat(page.media, page.documents)
    readonly property int rolesSet: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i)
            if (page.allRoles[i].current && page.allRoles[i].current !== "")
                ++n;
        return n;
    }
    readonly property int rolesPartial: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.current && r.current !== "" && r.total > 1 && r.covered < r.total)
                ++n;
        }
        return n;
    }
    function roleName(id) {
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.id === id)
                return !r.current || r.current === "" ? "\u2014"
                    : (r.currentLabel && r.currentLabel !== "" ? String(r.currentLabel) : String(r.current).replace(".desktop", ""));
        }
        return "\u2014";
    }

    function setDefault(roleId, desktop) {
        if (setter.running || !desktop || !roleId)
            return;
        page.lastFailed = false;
        page.lastNote = "";
        setter.command = ["python3", page.io, "defaults-set", String(roleId), String(desktop)];
        setter.running = true;
    }

    // "Viewer · 9 of 9 image types" — who opens the role now, and how much of
    // the role it actually owns. A partial count is the cue to pick it again.
    function roleSub(r) {
        if (!r.current || r.current === "")
            return qsTr("No default set");
        var name = r.currentLabel !== "" ? r.currentLabel : r.current.replace(".desktop", "");
        if (r.total > 1)
            return qsTr("Opens with %1 · %2 of %3 types it supports").arg(name).arg(r.covered).arg(r.total);
        return qsTr("Opens with %1").arg(name);
    }

    SetInstGeneric {
        label: qsTr("Defaults")
        status: !page.probed ? qsTr("Reading") : (page.lastFailed ? qsTr("Check") : (page.rolesPartial > 0 ? qsTr("%1 partial").arg(page.rolesPartial) : qsTr("Set")))
        level: !page.probed ? -1 : (page.lastFailed ? 1 : (page.rolesPartial > 0 ? 1 : 0))
        live: qsTr("xdg-mime")
        readouts: [
            { label: qsTr("Roles"), value: page.probed ? String(page.allRoles.length) : "—" },
            { label: qsTr("Set"), value: page.probed ? String(page.rolesSet) : "—", level: page.probed && page.rolesSet < page.allRoles.length ? 1 : 0 },
            { label: qsTr("Browser"), value: page.roleName("browser") },
            { label: qsTr("Files"), value: page.roleName("files") }
        ]
    }

    SetCard {
        heading: qsTr("Everyday")
        tone: page.tone
        note: qsTr("Folders open Files — the glass file manager. Choosing an app here gives it every type of that kind it can open, not just one.")

        Repeater {
            model: page.everyday
            delegate: SetRow {
                id: ev
                required property var modelData
                title: ev.modelData.title
                sub: page.roleSub(ev.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: ev.modelData.current
                    options: ev.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(ev.modelData.id, v);
                    }
                }
            }
        }

        SetRow {
            visible: page.probed && page.everyday.length === 0
            title: qsTr("Defaults")
            sub: qsTr("Unavailable")
        }
    }

    SetCard {
        heading: qsTr("Photos & media")
        tone: page.tone
        note: qsTr("Music opens Media. Photos open Viewer — the glass gallery. The bar popup is unchanged.")

        Repeater {
            model: page.media
            delegate: SetRow {
                id: md
                required property var modelData
                title: md.modelData.title
                sub: page.roleSub(md.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: md.modelData.current
                    options: md.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(md.modelData.id, v);
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Documents")
        tone: page.tone
        note: qsTr("Plain text opens Notes. PDFs open Reader — the glass viewer.")

        Repeater {
            model: page.documents
            delegate: SetRow {
                id: dc
                required property var modelData
                title: dc.modelData.title
                sub: page.roleSub(dc.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: dc.modelData.current
                    options: dc.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(dc.modelData.id, v);
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Last change")
        tone: page.tone
        visible: page.lastNote !== "" || page.lastFailed

        SetRow {
            glyph: page.lastFailed ? "\uf071" : "\uf00c"
            title: page.lastNote !== "" ? page.lastNote
                                        : qsTr("Something went wrong updating a default.")
        }
    }

    SetCard {
        heading: qsTr("Starting with the desktop")
        tone: page.tone

        SetRow {
            glyph: "\uf135"
            title: qsTr("Startup apps")
            sub: qsTr("What opens by itself when you sign in")
            navigates: true
            onActivated: Bus.openSettings("startup")
        }
    }
}
