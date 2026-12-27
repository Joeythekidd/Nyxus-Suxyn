// PhoneImportSheet.qml — phone-hub-1211, mockup frame 5A: import photos, videos and messages from the last backup.
// The organizer's plan -> apply -> verify, shown as one result. Step one only LOOKS (a plan: reads the backup, writes
// nothing into the vault) and can be stopped; step two copies what is new, md5-checks every copy and is never cut
// short (its manifest is written at the end), so it has no Stop, and says why. Nothing on the phone is touched:
// the import reads the backup on this computer.
import QtQuick
import QtQuick.Layouts

PhoneSheet {
    id: is
    property string udid: ""
    readonly property int tick: PhoneHub.seq
    readonly property var job: { is.tick; return PhoneHub.importFor(is.udid); }
    readonly property string st: is.job ? String(is.job.state || "") : ""
    readonly property string mode: is.job ? String(is.job.mode || "plan") : "plan"
    readonly property bool running: is.st === "running"
    readonly property bool planned: is.st === "done" && is.mode === "plan"
    readonly property bool applied: is.st === "done" && is.mode === "apply"
    readonly property var rem: { is.tick; return PhoneHub.rememberedFor(is.udid); }
    readonly property string err: { is.tick; return PhoneHub.errors[is.udid] || ""; }
    // the categories in the organizer's words, in the mockup's order, then anything else it found
    readonly property var cats: {
        var c = (is.job && is.job.categories) || {}, order = ["Camera", "Screenshots", "Saved-Memes", "AI-Generated", "Videos"];
        var out = [];
        for (var i = 0; i < order.length; i++) if (c[order[i]]) out.push({ key: order[i], v: c[order[i]] });
        for (var k in c) if (order.indexOf(k) < 0 && k !== "messages") out.push({ key: k, v: c[k] });
        return out;
    }
    readonly property var msgs: (is.job && is.job.categories && is.job.categories.messages) || null
    readonly property int newFiles: {
        var n = 0;
        for (var i = 0; i < is.cats.length; i++) n += Number(is.cats[i].v.files || 0);
        return n;
    }
    property real _t0: Date.now()
    property real now: Date.now()
    Timer { interval: 1000; repeat: true; running: is.shown && is.running; onTriggered: is.now = Date.now() }

    cardW: 900
    glyph: "img"
    title: is.applied ? qsTr("Imported from %1").arg(PhoneHub.nameOf(is.udid))
           : is.planned ? qsTr("Ready to import from %1").arg(PhoneHub.nameOf(is.udid))
           : is.running ? (is.mode === "apply" ? qsTr("Importing from %1").arg(PhoneHub.nameOf(is.udid)) : qsTr("Looking at %1's backup").arg(PhoneHub.nameOf(is.udid)))
           : is.st === "failed" || is.err !== "" ? qsTr("Import didn't finish")
           : is.st === "stopped" ? qsTr("Import stopped")
           : qsTr("Import photos & messages")
    sub: {
        var lb = is.rem && is.rem.last_backup;
        var from = lb && lb.at ? qsTr("from the backup taken %1").arg(PhoneHub.when(lb.at)) : qsTr("from the last backup");
        if (is.applied) return PhoneHub.when(is.job.finished) + " · " + from;
        if (is.running) return from + " · " + is.elapsed();
        return from + " · " + qsTr("into %1").arg(PhoneHub.vaultDir.replace(PhoneHub.home, "~"));
    }
    function elapsed() {
        var t = is.job && is.job.started ? new Date(is.job.started).getTime() : is._t0;
        var s = Math.max(0, Math.round((is.now - t) / 1000));
        return s < 60 ? qsTr("%1 s").arg(s) : qsTr("%1 min %2 s").arg(Math.floor(s / 60)).arg(s % 60);
    }
    function catIcon(k) {
        return k === "Camera" ? "cam" : k === "Screenshots" ? "display" : k === "Saved-Memes" ? "star"
             : k === "AI-Generated" ? "brain" : k === "Videos" ? "play" : "img";
    }
    Keys.onEscapePressed: function (ev) { is.closeRequested(); ev.accepted = true; }

    // ── working ──
    PhoneWell {
        visible: is.running
        Layout.fillWidth: true
        Layout.preferredHeight: 104
        radius: Theme.r2
        ColumnLayout {
            anchors.fill: parent; anchors.margins: Theme.s6
            spacing: Theme.s4
            RowLayout {
                spacing: Theme.s4
                PhoneLamp {}
                PhoneT { px: 13; tone: 1; font.weight: Font.DemiBold
                      text: is.mode === "apply" ? qsTr("Copying new photos, videos and messages into the vault, each copy md5-checked")
                                                : qsTr("Reading the backup and your vault: what's new, what's already there") }
            }
            PhoneT { px: 11; tone: 2; mono: true; text: qsTr("working for %1").arg(is.elapsed()) }
            PhoneT { px: 11; tone: 3
                  text: is.mode === "apply" ? qsTr("Copying always finishes its checked set (nothing is left half-done), so it has no Stop. You can close this; a toast says when it's done.")
                                            : qsTr("This only looks. Nothing is written into the vault until you press Import.") }
        }
    }

    // ── the categories (plan and result) ──
    RowLayout {
        visible: is.cats.length > 0 && !is.running
        Layout.fillWidth: true
        spacing: Theme.s4
        Repeater {
            model: is.cats.slice(0, 5)
            delegate: PhoneTile {
                id: ct
                required property var modelData
                readonly property var years: modelData.v.years || {}
                readonly property var ys: Object.keys(ct.years).sort()
                readonly property real ymax: { var m = 1; for (var i = 0; i < ct.ys.length; i++) m = Math.max(m, ct.years[ct.ys[i]]); return m; }
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: 116
                radius: Theme.r1
                RowLayout {
                    x: Theme.s5; y: Theme.s5; width: ct.width - 2 * Theme.s5
                    PhoneLabel { text: String(ct.modelData.key).replace(/-/g, " "); elide: Text.ElideRight; Layout.fillWidth: true }
                    NyxIcon { name: is.catIcon(ct.modelData.key); size: 12; color: Theme.phT2 }
                }
                PhoneDigits { x: Theme.s5; y: Theme.s5 + 20; text: PhoneHub.count(ct.modelData.v.files); pixelSize: 26; lineHeight: 30 }
                PhoneT { x: Theme.s5; y: Theme.s5 + 52; px: 10; tone: 2; mono: true
                      text: (is.applied ? "+ " : "") + qsTr("new") + " · " + PhoneHub.human(ct.modelData.v.bytes) }
                // by year: one bar per year, the light, its deep end at the root
                Row {
                    x: Theme.s5; y: ct.height - Theme.s5 - 22
                    width: ct.width - 2 * Theme.s5; height: 22
                    spacing: 2
                    Repeater {
                        model: ct.ys.slice(-9)
                        delegate: Rectangle {
                            required property var modelData
                            anchors.bottom: parent.bottom
                            width: Math.max(4, Math.floor((ct.width - 2 * Theme.s5) / Math.max(1, Math.min(9, ct.ys.length))) - 2)
                            height: Math.max(2, Math.round(22 * ct.years[modelData] / ct.ymax))
                            radius: 1
                            gradient: Gradient { GradientStop { position: 0; color: Theme.phLight } GradientStop { position: 1; color: Theme.phLight2 } }
                        }
                    }
                }
            }
        }
    }
    PhoneT {
        visible: is.cats.length > 5 && !is.running
        Layout.fillWidth: true
        Layout.topMargin: -Theme.s3
        px: 11; tone: 2; wrapMode: Text.WordWrap
        text: qsTr("Also: %1").arg(is.cats.slice(5).map(function (c) { return String(c.key).replace(/-/g, " ") + " " + PhoneHub.count(c.v.files); }).join(" · "))
    }
    PhoneT {
        visible: is.st === "done" && is.cats.length === 0
        Layout.fillWidth: true
        px: 13; tone: 1; wrapMode: Text.WordWrap
        text: qsTr("Nothing new: every photo and video in this backup is already in your vault.")
    }

    // ── where things go, and the checks ──
    RowLayout {
        visible: is.st === "done"
        Layout.fillWidth: true
        spacing: Theme.s4
        PhoneWell {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: Math.max(mapCol.implicitHeight, chkCol.implicitHeight) + 2 * Theme.s5
            radius: Theme.r1
            ColumnLayout {
                id: mapCol
                anchors.fill: parent; anchors.margins: Theme.s5
                spacing: Theme.s2
                PhoneT { Layout.fillWidth: true; px: 11; mono: true; tone: 1; wrapMode: Text.WordWrap
                      text: qsTr("Phone/Photos & Videos/") + "  " + is.cats.filter(function (c) { return c.key !== "Videos"; }).map(function (c) { return c.key; }).join(" · ") }
                PhoneT { px: 11; mono: true; tone: 2; text: "  └ " + qsTr("<category>/<year>/<year-month>/") }
                PhoneT { px: 11; mono: true; tone: 1; text: qsTr("Phone/Videos/") + "  " + qsTr("<year>/<year-month>/") }
                PhoneT { visible: !!is.msgs; Layout.fillWidth: true; wrapMode: Text.WordWrap; px: 11; mono: true; tone: 1; text: qsTr("Phone/Messages/") + "  " + qsTr("one folder per number, then one file per month") }
                PhoneT { visible: !!is.msgs; px: 11; mono: true; tone: 3
                      text: is.msgs ? qsTr("Messages: %1 month files").arg(PhoneHub.count(is.msgs.files)) : "" }
            }
        }
        PhoneWell {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: Math.max(mapCol.implicitHeight, chkCol.implicitHeight) + 2 * Theme.s5
            radius: Theme.r1
            ColumnLayout {
                id: chkCol
                anchors.fill: parent; anchors.margins: Theme.s5
                spacing: Theme.s4
                Repeater {
                    model: [
                        is.applied ? { g: "check", h: qsTr("%1 copies md5-verified").arg(PhoneHub.count(is.job.verified_ok)),
                                       t: qsTr("Checked again after writing. %1 bad.").arg(PhoneHub.count(is.job.verified_bad || 0)), hot: Number(is.job.verified_bad || 0) > 0 }
                                   : { g: "check", h: qsTr("%1 new files to copy").arg(PhoneHub.count(is.newFiles)),
                                       t: qsTr("Each copy is md5-checked after it's written."), hot: false },
                        { g: "layers", h: qsTr("%1 already in your vault").arg(PhoneHub.count(is.job ? is.job.skipped : 0)),
                          t: qsTr("Same md5 found, so skipped. No duplicates made."), hot: false },
                        { g: "shield", h: qsTr("Nothing deleted from the phone"),
                          t: qsTr("Import only reads the backup. The phone isn't touched."), hot: false }
                    ]
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        NyxIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; name: modelData.g; size: 13; color: modelData.hot ? Theme.phWarn : Theme.phLight }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            PhoneT { Layout.fillWidth: true; px: 12; tone: 1; text: modelData.h; elide: Text.ElideRight }
                            PhoneT { Layout.fillWidth: true; px: 11; tone: 2; text: modelData.t; wrapMode: Text.WordWrap }
                        }
                    }
                }
            }
        }
    }

    // ── what went wrong ──
    SetBanner {
        visible: is.st === "failed" || (is.err !== "" && !is.running)
        kind: "error"
        text: is.err !== "" ? is.err : String((is.job && (is.job.note || is.job.error)) || qsTr("The organizer stopped."))
    }
    PhoneT {
        visible: is.st === "stopped"
        Layout.fillWidth: true
        px: 13; tone: 1; wrapMode: Text.WordWrap
        text: qsTr("Stopped before anything was copied. The vault is unchanged.")
    }

    footerLead: [
        SetButton {
            visible: is.st === "done"
            text: is.applied ? qsTr("Show the full list (manifest)") : qsTr("Show the plan")
            ghost: true
            onClicked: PhoneHub.openFolder(PhoneHub.importOut(is.udid))
        },
        Item { Layout.fillWidth: true }
    ]
    footer: [
        SetButton {
            visible: is.running && is.mode === "plan"
            text: qsTr("Stop")
            onClicked: PhoneHub.cancelImport(is.udid)
        },
        SetButton {
            visible: is.planned || is.st === "failed" || is.st === "stopped" || is.err !== ""
            text: qsTr("Close")
            ghost: true
            onClicked: is.closeRequested()
        },
        SetButton {
            visible: is.running && is.mode === "apply"
            text: qsTr("Hide")
            ghost: true
            onClicked: is.closeRequested()
        },
        SetButton {
            visible: is.applied && !!is.msgs
            text: qsTr("Open Messages")
            icon: "mail"
            onClicked: PhoneHub.openFolder(PhoneHub.vaultDir + "/Phone/Messages")
        },
        SetButton {
            visible: is.applied
            text: qsTr("Open Photos")
            icon: "folder"
            onClicked: PhoneHub.openFolder(PhoneHub.vaultDir + "/Phone/Photos & Videos")
        },
        SetButton {
            visible: is.st === "failed" || is.st === "stopped" || (is.err !== "" && !is.running)
            enabled: !PhoneHub.busy()
            text: qsTr("Try again")
            onClicked: PhoneHub.importPlan(is.udid)
        },
        SetButton {
            visible: is.planned && is.newFiles + (is.msgs ? 1 : 0) > 0
            enabled: !PhoneHub.busy()
            primary: true
            icon: "dl"
            text: qsTr("Import %1 files").arg(PhoneHub.count(is.newFiles))
            onClicked: PhoneHub.importApply(is.udid)
        },
        SetButton {
            visible: is.applied
            primary: true
            text: qsTr("Done")
            onClicked: is.closeRequested()
        }
    ]
}
