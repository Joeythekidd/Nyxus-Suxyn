// StoreDetail — everything about one app before you decide.
//   header: icon, name, summary, developer, source picker (Arch / Flathub /
//           AUR when the catalog offers more than one), the action buttons
//   stats:  version, download, on disk, what it adds, dependencies, released
//   screenshots (real AppStream images; click = full size, arrows step)
//   left:   description, what's new (AppStream release notes, the package's
//           own changelog, the verified [nyxus] channel log, Flatpak commits)
//   right:  TRUST & PERMISSIONS (who made and signed it, how it is checked, what it
//           may reach: a Flatpak's sandbox rights one by one, an AUR recipe's review
//           and local signing); the plan BEFORE installing (every extra package,
//           download, disk) or what removing frees; information; dependencies
//           (each opens its own page); optional extras (each installable);
//           what needs it
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

Flickable {
    id: dt
    property var store: null
    readonly property var s: dt.store
    readonly property var a: dt.s ? dt.s.detailApp : null
    readonly property var info: dt.s ? dt.s.detailInfo : ({})
    readonly property var as_: dt.info && dt.info.appstream ? dt.info.appstream : ({})
    readonly property var pv: dt.s ? dt.s.detailPreview : ({})
    readonly property var cl: dt.s ? dt.s.detailChangelog : ({})
    readonly property string src: dt.s ? dt.s.detailSource : "pacman"
    readonly property bool inst: dt.info && dt.info.installed !== undefined ? dt.info.installed === true : (dt.s ? dt.s.isInstalled(dt.a) : false)
    readonly property var upd: dt.s ? dt.s.updateFor(dt.a) : null
    readonly property var view: dt.a ? Object.assign({}, dt.a, { source: dt.src === "nyxus" ? "pacman" : dt.src, pkgs: dt.s.detailPkgs, repo: dt.info.repo || dt.a.repo }) : null
    readonly property var sources: {
        if (!dt.a) return [];
        var o = [{ value: dt.s.srcKind(dt.a), label: dt.s.srcLabel(dt.a) }];
        for (var i = 0; i < (dt.a.alt || []).length; i++) {
            var al = dt.a.alt[i];
            o.push({ value: al.source, label: dt.s.srcLabel({ source: al.source }) + (al.installed ? " ✓" : "") });
        }
        return o;
    }
    readonly property var desc: {
        var d = (dt.as_.description || []).slice();
        if (!d.length && dt.info.desc) d = [dt.info.desc];
        if (!d.length && dt.a && dt.a.summary) d = [dt.a.summary];
        return d;
    }
    readonly property var releases: (dt.cl && dt.cl.releases && dt.cl.releases.length) ? dt.cl.releases : (dt.as_.releases || [])

    clip: true
    contentWidth: width
    contentHeight: col.implicitHeight + Theme.s8
    boundsBehavior: Flickable.StopAtBounds
    focus: true
    Keys.onMenuPressed: dt.s.appMenu(dt.view, "detail")
    // keyboard scrolling like any document page: arrows, Page Up/Down, Space, Home/End
    function scrollBy(dy) { dt.contentY = Math.max(0, Math.min(dt.contentY + dy, Math.max(0, dt.contentHeight - dt.height))); }
    Keys.onPressed: function (e) {
        if (e.modifiers & (Qt.AltModifier | Qt.ControlModifier)) { e.accepted = false; return; }
        var k = e.key, step = 48, page = dt.height * 0.9;
        if (k === Qt.Key_Down) dt.scrollBy(step);
        else if (k === Qt.Key_Up) dt.scrollBy(-step);
        else if (k === Qt.Key_PageDown || (k === Qt.Key_Space && !(e.modifiers & Qt.ShiftModifier))) dt.scrollBy(page);
        else if (k === Qt.Key_PageUp || (k === Qt.Key_Space && (e.modifiers & Qt.ShiftModifier))) dt.scrollBy(-page);
        else if (k === Qt.Key_Home) dt.contentY = 0;
        else if (k === Qt.Key_End) dt.contentY = Math.max(0, dt.contentHeight - dt.height);
        else { e.accepted = false; return; }
        e.accepted = true;
    }
    // the page takes the keys when it opens, however it was opened (like a browser page)
    Component.onCompleted: Qt.callLater(function () { dt.forceActiveFocus(); })
    Connections {
        target: dt.s
        function onDetailAppChanged() { dt.contentY = 0; if (dt.s.detailApp) dt.forceActiveFocus(); }
    }
    // a focused control further down (Tab) is scrolled into view
    function reveal(it) {
        if (!it) return;
        var p = it.mapToItem(dt.contentItem, 0, 0);
        if (p.y < dt.contentY) dt.contentY = Math.max(0, p.y - Theme.s5);
        else if (p.y + it.height > dt.contentY + dt.height) dt.scrollBy(p.y + it.height - (dt.contentY + dt.height) + Theme.s5);
    }

    // ── trust: who stands behind it, how it is checked, what it may reach ──
    readonly property var trust: {
        if (!dt.a) return ({ rows: [], perms: [] });
        var i = dt.info, src = dt.src, rows = [];
        var signedBy = String(i.packager || "").replace(/<[^>]*>/, "").trim();
        var sigChecked = (i.validatedBy || []).indexOf("Signature") >= 0;
        if (src === "pacman" || src === "nyxus") {
            var nyx = src === "nyxus" || String(i.repo || dt.a.repo || "").toLowerCase() === "nyxus";
            rows.push({ icon: "shieldok", tone: Theme.swaOkMi, text: nyx ? qsTr("From the Nyxus channel, signed with the Nyxus key.")
                                                                : qsTr("From the official Arch Linux repositories (%1).").arg(i.repo || dt.a.repo || "extra") });
            rows.push({ icon: "key", tone: Theme.swaOkMi, text: signedBy.length ? qsTr("Signed by its packager, %1. pacman checks the signature before anything is installed.").arg(signedBy)
                                                                          : qsTr("Signed by its packager. pacman checks the signature before anything is installed.") });
            if (sigChecked) rows.push({ icon: "check", tone: Theme.swaOkMi, text: qsTr("Its signature was checked when it was installed.") });
            rows.push({ icon: "user", tone: Theme.swaTextMuted, text: qsTr("Runs with your normal user rights, like any desktop program (no sandbox).") });
        } else if (src === "flatpak" || src === "flathub") {
            var pm = i.permissions || {};
            rows.push({ icon: "shieldok", tone: Theme.swaOkMi, text: qsTr("From Flathub. Runs in its own sandbox: it only reaches what is listed below.") });
            rows.push({ icon: "key", tone: Theme.swaOkMi, text: qsTr("Flathub signs every download; flatpak checks it before installing.") });
            if (pm.known === false) rows.push({ icon: "warn", tone: Theme.swaWarnMi, text: qsTr("Its permissions could not be read just now (offline?), so they are not shown.") });
            else if (pm.items && pm.items.length === 0) rows.push({ icon: "check", tone: Theme.swaOkMi, text: qsTr("It asks for no extra permissions.") });
        } else if (src === "aur") {
            rows.push({ icon: "warn", tone: Theme.swaWarnMi, text: qsTr("Made by the community: AUR recipes (PKGBUILD) are not checked by Arch.") });
            rows.push({ icon: "eye", tone: Theme.swaAccInk, text: qsTr("You read the recipe before it builds. Only that exact recipe is built: if it changes afterwards, the build is refused.") });
            rows.push({ icon: "key", tone: Theme.swaAccInk, text: qsTr("Built on this computer and signed with this computer's own build key, so pacman accepts it.") });
            rows.push({ icon: "user", tone: Theme.swaTextMuted, text: qsTr("Runs with your normal user rights (no sandbox). Prefer the official or Flathub version when there is one.") });
            if (i.maintainer) rows.push({ icon: "user", tone: Theme.swaTextMuted, text: qsTr("Maintained by %1; %2 votes.").arg(i.maintainer).arg(i.votes || 0) });
            if (i.outOfDate === true) rows.push({ icon: "warn", tone: Theme.swaWarnMi, text: qsTr("Flagged out of date by its users.") });
        }
        return { rows: rows, perms: ((i.permissions || {}).items) || [] };
    }
    ScrollRail { flick: dt }
    Connections { target: dt.s; function onPvScrollYChanged() { if (dt.s.pvScrollY >= 0) dt.contentY = Math.min(dt.s.pvScrollY, Math.max(0, dt.contentHeight - dt.height)); } }

    function kv(label, value, link) { return { label: label, value: String(value || ""), link: link || "" }; }
    readonly property var facts: {
        if (!dt.a) return [];
        var f = [], i = dt.info;
        f.push(dt.kv(qsTr("Source"), dt.s.srcLabel(dt.view)));
        if (i.packager) f.push(dt.kv(qsTr("Packager"), String(i.packager).replace(/<[^>]*>/, "").trim()));
        if (i.maintainer) f.push(dt.kv(qsTr("Maintainer"), i.maintainer));
        if (dt.as_.developer) f.push(dt.kv(qsTr("Developer"), dt.as_.developer));
        var lic = (i.licenses && i.licenses.length) ? i.licenses.join(", ") : (dt.as_.license || "");
        if (lic) f.push(dt.kv(qsTr("Licence"), lic));
        if (i.installedVersion && i.installedVersion !== i.version) f.push(dt.kv(qsTr("Installed version"), i.installedVersion));
        if (i.installDate) f.push(dt.kv(qsTr("Installed on"), dt.s.fmtDate(i.installDate)));
        if (i.reason) f.push(dt.kv(qsTr("Installed"), i.reason === "explicit" ? qsTr("by you") : qsTr("as a dependency")));
        if (i.buildDate) f.push(dt.kv(qsTr("Built"), dt.s.fmtDate(i.buildDate)));
        if (i.lastModified) f.push(dt.kv(qsTr("Recipe changed"), dt.s.fmtDate(i.lastModified)));
        if (i.arch) f.push(dt.kv(qsTr("Architecture"), i.arch));
        if (i.runtime) f.push(dt.kv(qsTr("Runtime"), i.runtime));
        if (i.groups && i.groups.length) f.push(dt.kv(qsTr("Groups"), i.groups.join(", ")));
        if (i.provides && i.provides.length) f.push(dt.kv(qsTr("Provides"), i.provides.slice(0, 6).join(", ")));
        if (i.conflicts && i.conflicts.length) f.push(dt.kv(qsTr("Conflicts with"), i.conflicts.join(", ")));
        var home_ = dt.as_.homepage || i.url;
        if (home_) f.push(dt.kv(qsTr("Website"), home_.replace(/^https?:\/\//, "").replace(/\/$/, ""), home_));
        if (dt.as_.bugtracker) f.push(dt.kv(qsTr("Report a problem"), dt.as_.bugtracker.replace(/^https?:\/\//, ""), dt.as_.bugtracker));
        if (dt.as_.donation) f.push(dt.kv(qsTr("Donate"), dt.as_.donation.replace(/^https?:\/\//, ""), dt.as_.donation));
        return f;
    }
    readonly property var stats: {
        if (!dt.a) return [];
        var i = dt.info, st = [];
        var own = dt.s.srcKind(dt.a) === dt.src || (dt.src === "pacman" && dt.s.srcKind(dt.a) === "nyxus");
        st.push({ label: qsTr("Version"), value: String(i.version || (own ? (dt.a.version || dt.a.availVersion) : "") || "") });
        if (dt.upd) st.push({ label: qsTr("Update"), value: String(dt.upd.to || ""), level: 1 });
        if (i.downloadSize && !dt.inst) st.push({ label: qsTr("Download"), value: dt.s.fmtBytes(i.downloadSize) });
        if (i.installedSize) st.push({ label: dt.inst ? qsTr("On disk") : qsTr("Size"), value: dt.s.fmtBytes(i.installedSize) });
        if (dt.pv && dt.pv.count > 1) st.push({ label: dt.pv.action === "remove" ? qsTr("Uninstalls") : qsTr("Adds"), value: String(dt.pv.count), unit: qsTr("packages") });
        if (i.depends) st.push({ label: qsTr("Needs"), value: String(i.depends.length) });
        if (i.votes) st.push({ label: qsTr("Votes"), value: String(i.votes) });
        if (i.popularity) st.push({ label: qsTr("Popular"), value: Number(i.popularity).toFixed(2) });
        // the PACKAGE's date (AppStream release notes can trail the packaged version)
        var built = i.buildDate || i.lastModified || 0;
        if (built) st.push({ label: qsTr("Packaged"), value: Qt.formatDate(new Date(built * 1000), "d MMM yy") });
        return st;
    }

    ColumnLayout {
        id: col
        width: dt.width - Theme.s5
        spacing: Theme.s6

        // ── header ───────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s7
            StoreIcon { size: 84; path: dt.a ? dt.s.iconOf(dt.a) : ""; glyph: dt.a ? dt.s.glyphFor(dt.a) : "box"; Layout.alignment: Qt.AlignTop }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: dt.a ? (dt.as_.name || dt.a.name || dt.a.id) : ""
                    color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tDisplay; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: dt.as_.summary || (dt.a ? dt.a.summary : "") || dt.info.desc || ""
                    color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tHead
                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                RowLayout {
                    spacing: Theme.s3
                    Layout.topMargin: Theme.s2
                    StoreChip { text: dt.view ? dt.s.srcLabel(dt.view) : ""; tone: dt.view ? dt.s.srcColor(dt.view) : Theme.swaAccInk }
                    StoreChip { visible: dt.inst; text: qsTr("Installed %1").arg(dt.info.installedVersion || ""); tone: Theme.swaOkMi }
                    StoreChip { visible: dt.upd !== null; text: dt.upd ? qsTr("Update to %1").arg(dt.upd.to) : ""; tone: Theme.swaWeave; strong: true }
                    StoreChip { visible: dt.upd !== null && dt.upd.restart === true; text: qsTr("Needs a restart"); tone: Theme.swaWeave }
                    StoreChip { visible: dt.info.outOfDate === true; text: qsTr("Flagged out of date"); tone: Theme.swaWarnMi }
                    StoreChip { visible: dt.a && !!dt.a.category; text: dt.a ? (dt.a.category || "") : ""; tone: Theme.swaTextMuted }
                    Text {
                        renderType: Theme.textCrisp
                        visible: dt.s && dt.s.detailInfoLoading
                        text: qsTr("Reading package details…")
                        color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    }
                }
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s4
                StoreAction {
                    Layout.alignment: Qt.AlignRight
                    store: dt.s
                    app: dt.view
                    full: true
                    compact: false
                    srcOverride: dt.src === "nyxus" ? "pacman" : dt.src
                    pkgsOverride: dt.s ? dt.s.detailPkgs : null
                    useOverride: dt.info.installed !== undefined
                    installedOverride: dt.inst
                }
                AppSeg {
                    Layout.alignment: Qt.AlignRight
                    visible: dt.sources.length > 1
                    small: true
                    options: dt.sources
                    value: dt.src
                    onSelected: function (v) { dt.s.pickSource(v); }
                }
            }
        }

        AppStats { Layout.fillWidth: true; model: dt.stats }

        // ── screenshots ──────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: (dt.s && dt.s.detailShots.length) || (dt.s && dt.s.detailShotsLoading) ? 236 : 0
            visible: Layout.preferredHeight > 0
            ListView {
                id: shots
                anchors.fill: parent
                orientation: ListView.Horizontal
                spacing: Theme.s5
                clip: true
                model: dt.s ? dt.s.detailShots : []
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: sh
                    required property var modelData
                    required property int index
                    objectName: "sf-shot-" + index
                    height: shots.height
                    width: Math.round(height * 16 / 10)
                    RoseFace {
                        asWell: true; roseRadius: Theme.rPlate
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, 0.5)
                        border.width: Theme.hair
                        border.color: shh.hovered ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    Component.onCompleted: if (dt.s && !sh.modelData.path) dt.s.fetchShot(sh.index)
                    activeFocusOnTab: true
                    onActiveFocusChanged: if (activeFocus) { shots.positionViewAtIndex(sh.index, ListView.Contain); dt.reveal(sh); }
                    Keys.onReturnPressed: if (sh.modelData.path) dt.s.lightboxAt = sh.index
                    Keys.onEnterPressed: if (sh.modelData.path) dt.s.lightboxAt = sh.index
                    Keys.onSpacePressed: if (sh.modelData.path) dt.s.lightboxAt = sh.index
                    Keys.onRightPressed: { var n = sh.nextItemInFocusChain(true); if (n) n.forceActiveFocus(); }
                    Keys.onLeftPressed: { var n = sh.nextItemInFocusChain(false); if (n) n.forceActiveFocus(); }
                    Keys.onMenuPressed: dt.s.shotMenu(sh.index)
                    FocusRing { anchors.fill: parent; anchors.margins: -2; radius: Theme.r2 + 2; active: sh.activeFocus }      // T-0187: the one outline
                    Image {
                        id: shImg
                        anchors.fill: parent
                        anchors.margins: Theme.s2
                        source: sh.modelData.path ? "file://" + sh.modelData.path : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        sourceSize.width: 900
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durOpen } }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        width: parent.width - 2 * Theme.s5
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        visible: shImg.status !== Image.Ready
                        text: sh.modelData.failed ? qsTr("Could not load (offline?)") : qsTr("Loading…")
                        color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    HoverHandler { id: shh; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !!sh.modelData.path; onTapped: dt.s.lightboxAt = sh.index }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: dt.s.shotMenu(sh.index) }
                }
                ScrollRail { flick: shots; visible: false }
            }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                visible: dt.s && dt.s.detailShotsLoading && dt.s.detailShots.length === 0
                text: qsTr("Fetching screenshots…")
                color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
            Repeater {
                model: [-1, 1]
                delegate: Item {
                    id: sa
                    required property int modelData
                    visible: shots.contentWidth > shots.width
                    width: 32; height: 32
                    y: (shots.height - height) / 2
                    x: sa.modelData < 0 ? Theme.s3 : shots.width - width - Theme.s3
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.9); SwaPool {} anchors.fill: parent; radius: Theme.rFull; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.9); border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.6) }
                    SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "chev"; size: 14; color: Theme.swaText; rotation: sa.modelData < 0 ? 180 : 0 }
                    TapHandler { onTapped: shots.contentX = Math.max(0, Math.min(shots.contentWidth - shots.width, shots.contentX + sa.modelData * shots.width * 0.8)) }
                }
            }
        }

        // ── body ─────────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s7

            // left: about + what's new
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s4
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("About") }
                Repeater {
                    model: dt.desc
                    delegate: Text {
                        required property string modelData
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: modelData
                        color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                        wrapMode: Text.WordWrap
                        lineHeight: 1.2
                        leftPadding: modelData.indexOf("•") === 0 ? Theme.s4 : 0
                    }
                }

                // ── Ratings & reviews: only what the cached AppStream catalog carries (never fetched here) ──
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Ratings & reviews"); Layout.topMargin: Theme.s5 }
                ColumnLayout {
                    id: rr
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    readonly property var rt: dt.as_.ratings || ({})
                    readonly property bool hasStars: rt.count > 0 && rt.avg !== null && rt.avg !== undefined
                    function ageText() {
                        var l = rr.rt.ageLevel || 0;
                        return l === 0 ? qsTr("Suitable for everyone") : l === 1 ? qsTr("Ages 10 and up") : l === 2 ? qsTr("Ages 13 and up") : qsTr("Ages 18 and up");
                    }
                    function reasons() {
                        var c = dt.as_.contentRating || [], out = [];
                        var names = { "violence-cartoon": qsTr("cartoon violence"), "violence-fantasy": qsTr("fantasy violence"), "violence-realistic": qsTr("realistic violence"),
                                      "violence-bloodshed": qsTr("bloodshed"), "violence-sexual": qsTr("sexual violence"), "drugs-alcohol": qsTr("alcohol"), "drugs-narcotics": qsTr("drugs"),
                                      "drugs-tobacco": qsTr("tobacco"), "sex-nudity": qsTr("nudity"), "sex-themes": qsTr("sexual themes"), "sex-homosexuality": qsTr("sexuality"),
                                      "sex-prostitution": qsTr("prostitution"), "sex-adultery": qsTr("adultery"), "sex-appearance": qsTr("sexualised appearance"),
                                      "language-profanity": qsTr("profanity"), "language-humor": qsTr("crude humour"), "language-discrimination": qsTr("discriminatory language"),
                                      "social-chat": qsTr("online chat"), "social-info": qsTr("shares personal info"), "social-audio": qsTr("voice chat"),
                                      "social-location": qsTr("shares location"), "social-contacts": qsTr("shares contacts"), "money-purchasing": qsTr("purchases"),
                                      "money-gambling": qsTr("gambling"), "lang-profanity": qsTr("profanity") };
                        for (var i = 0; i < c.length && out.length < 5; i++) out.push(names[c[i]] || c[i]);
                        return out;
                    }
                    RowLayout {
                        visible: rr.hasStars
                        spacing: Theme.s4
                        Text { renderType: Theme.textCrisp; text: rr.hasStars ? rr.rt.avg.toFixed(1) : ""
                               color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tDisplay; font.weight: Theme.swaHeroW(Font.DemiBold) }
                        Row {
                            spacing: 2
                            Repeater {
                                model: 5
                                delegate: SetGlyph { mx: Theme.mx; required property int index; name: "star"; size: 16
                                                     color: rr.hasStars && rr.rt.avg >= index + 0.5 ? Theme.swaWeave : Theme.swaTextDim }
                            }
                        }
                        Text { renderType: Theme.textCrisp; text: qsTr("%1 ratings in the catalog").arg(rr.rt.count || 0)
                               color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
                    }
                    Repeater {
                        model: rr.rt.reviews || []
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                                   textFormat: Text.PlainText
                                   text: (modelData.summary || qsTr("Review")) + "  ·  " + (modelData.rating / 20).toFixed(1) + " / 5" + (modelData.who ? "  ·  " + modelData.who : "")
                                   color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                                   visible: modelData.text !== ""; textFormat: Text.PlainText; text: modelData.text
                                   color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: !rr.hasStars
                        wrapMode: Text.WordWrap
                        text: dt.s && dt.s.detailInfoLoading ? qsTr("Reading the catalog…")
                              : qsTr("No star ratings or reviews in this computer's catalog for this app. Nothing is fetched from the internet when you open it.")
                        color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        visible: !(dt.s && dt.s.detailInfoLoading)
                        StoreChip { visible: rr.rt.ageHas === true; text: rr.ageText(); tone: (rr.rt.ageLevel || 0) >= 2 ? Theme.swaWarnMi : Theme.swaOkMi }
                        StoreChip { visible: rr.rt.verified === true; text: rr.rt.verifiedBy ? qsTr("Verified · %1").arg(rr.rt.verifiedBy) : qsTr("Verified developer"); tone: Theme.swaAccInk }
                        StoreChip { visible: (rr.rt.releaseCount || 0) > 0; text: rr.rt.releaseCount === 1 ? qsTr("1 release listed") : qsTr("%1 releases listed").arg(rr.rt.releaseCount); tone: Theme.swaTextMuted }
                        StoreChip { visible: !!dt.as_.license; text: dt.as_.license || ""; tone: Theme.swaTextMuted }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: rr.reasons().length > 0
                        wrapMode: Text.WordWrap
                        text: qsTr("Age rating comes from: %1.").arg(rr.reasons().join(", "))
                        color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    }
                }

                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("What's new"); Layout.topMargin: Theme.s5 }
                Text {
                    renderType: Theme.textCrisp
                    visible: dt.s && dt.s.detailChangelogLoading
                    text: qsTr("Reading release notes…")
                    color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                }
                Repeater {
                    model: dt.releases.slice(0, 4)
                    delegate: ColumnLayout {
                        id: rel
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: Theme.s1
                        RowLayout {
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Version %1").arg(rel.modelData.version)
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: dt.s.fmtDate(rel.modelData.ts)
                                color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                            }
                            StoreChip { visible: rel.index === 0 && dt.upd !== null; text: qsTr("New"); tone: Theme.swaWeave }
                            StoreChip { visible: rel.modelData.type && rel.modelData.type !== "stable"; text: rel.modelData.type || ""; tone: Theme.swaWarnMi }
                        }
                        Repeater {
                            model: rel.modelData.notes.slice(0, rel.index === 0 ? 10 : 3)
                            delegate: Text {
                                required property string modelData
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: modelData
                                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                wrapMode: Text.WordWrap
                                leftPadding: modelData.indexOf("•") === 0 ? Theme.s4 : 0
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            visible: rel.modelData.notes.length === 0
                            text: qsTr("No notes published for this release.")
                            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        }
                        Item { Layout.preferredHeight: Theme.s3 }
                    }
                }
                Repeater {
                    model: (dt.cl && dt.cl.nyxus) || []
                    delegate: Text {
                        required property var modelData
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: qsTr("Nyxus channel (verified): %1").arg(modelData.summary || modelData.text || JSON.stringify(modelData))
                        color: Theme.swaPlum; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap
                    }
                }
                Repeater {
                    model: ((dt.cl && dt.cl.commits) || []).slice(0, 6)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: String(modelData.date || "").substring(0, 10)
                            color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: modelData.subject || ""
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                    }
                }
                Repeater {
                    model: ((dt.cl && dt.cl.packageLog) || []).slice(0, 12)
                    delegate: Text {
                        required property string modelData
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: modelData
                        color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: dt.s && !dt.s.detailChangelogLoading && dt.releases.length === 0 && !((dt.cl.commits || []).length) && !((dt.cl.packageLog || []).length)
                    text: qsTr("This package publishes no release notes here. Its full history is on the pages below.")
                    color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Repeater {
                        model: (dt.cl && dt.cl.links) || []
                        delegate: SetButton {
                            required property var modelData
                            small: true; ghost: true; icon: "globe"
                            text: modelData.label
                            onClicked: dt.s.openUrl(modelData.url)
                        }
                    }
                }
            }

            // right: plan, caution, information, dependencies
            ColumnLayout {
                Layout.preferredWidth: 300
                Layout.maximumWidth: 300
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s5

                // TRUST & PERMISSIONS (every source)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: trustCol.implicitHeight + Theme.s5 + (trustFrame.on ? trustFrame.inset + Theme.s4 : Theme.s5)
                    visible: dt.trust.rows.length > 0
                    SmoothRect { property color swaInk: Theme.swaFill(dt.src === "aur" ? Theme.swaWarnMi : Theme.swaVoid, dt.src === "aur" ? 0.10 : 0.34); SwaPool {} anchors.fill: parent; radius: Theme.r2
                                 color: Theme.mxBleed ? "transparent" : (dt.src === "aur" ? Theme.soften(Theme.swaWarnMi, 0.10) : Theme.soften(Theme.swaVoid, 0.34))
                                 border.width: Theme.hair
                                 border.color: Theme.mxBleed ? "transparent" : (dt.src === "aur" ? Theme.soften(Theme.swaWarnMi, 0.55) : Theme.soften(Theme.swaWashInk, Theme.aWash)) }
                    // T-0218: the Board's frame; amber for a recipe from the AUR, which nobody has vouched for
                    BoardFrame { id: trustFrame; anchors.fill: parent; pool: false; title: qsTr("Trust & permissions"); level: dt.src === "aur" ? 1 : 0 }
                    ColumnLayout {
                        id: trustCol
                        anchors.fill: parent; anchors.margins: Theme.s5; anchors.topMargin: trustFrame.on ? trustFrame.inset + Theme.s4 : Theme.s5
                        spacing: Theme.s3
                        AppCap { visible: !trustFrame.on; label: qsTr("Trust & permissions") }
                        Repeater {
                            model: dt.trust.rows
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetGlyph { name: modelData.icon; size: 13; color: modelData.tone; Layout.alignment: Qt.AlignTop; Layout.topMargin: 2 }
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: modelData.text; textFormat: Text.PlainText
                                       color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                            }
                        }
                        // a Flatpak's sandbox rights, one row each, the ones that reach outside first
                        Repeater {
                            model: dt.trust.perms.slice().sort(function (x, y) { var r = { high: 0, medium: 1, low: 2 }; return (r[x.risk] || 3) - (r[y.risk] || 3); })
                            delegate: RowLayout {
                                id: pmRow
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                readonly property color tone: modelData.risk === "high" ? Theme.swaWarnMi : modelData.risk === "medium" ? Theme.swaAccInk : Theme.swaTextDim
                                Rectangle { width: 6; height: 6; radius: 3; color: pmRow.tone; Layout.alignment: Qt.AlignVCenter }
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: pmRow.modelData.label; textFormat: Text.PlainText
                                       color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                                Text { renderType: Theme.textCrisp
                                       text: pmRow.modelData.risk === "high" ? qsTr("outside the sandbox") : pmRow.modelData.risk === "medium" ? qsTr("some of your data") : ""
                                       color: pmRow.tone; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                            }
                        }
                        SetButton { visible: dt.src === "aur"; small: true; ghost: true; icon: "globe"; text: qsTr("Read the PKGBUILD online")
                                    onClicked: dt.s.openUrl("https://aur.archlinux.org/cgit/aur.git/tree/PKGBUILD?h=" + (dt.s.detailPkgs[0] || "")) }
                    }
                }

                // the plan
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: planCol.implicitHeight + Theme.s5 + (planFrame.on ? planFrame.inset + Theme.s4 : Theme.s5)
                    visible: dt.src !== "aur" || dt.inst
                    RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.34); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                    BoardFrame { id: planFrame; anchors.fill: parent; pool: false; title: dt.pv.action === "remove" ? qsTr("Uninstalling it") : qsTr("Installing it") }
                    ColumnLayout {
                        id: planCol
                        anchors.fill: parent; anchors.margins: Theme.s5; anchors.topMargin: planFrame.on ? planFrame.inset + Theme.s4 : Theme.s5
                        spacing: Theme.s2
                        AppCap { visible: !planFrame.on; label: planFrame.title }
                        Text {
                            renderType: Theme.textCrisp; Layout.fillWidth: true
                            text: dt.s && dt.s.detailPreviewLoading ? qsTr("Working out what changes…")
                                  : dt.pv.ok === false ? (dt.pv.error || qsTr("Could not work it out."))
                                  : dt.pv.action === "remove"
                                    ? qsTr("Takes off %1 package(s) and frees %2.").arg(dt.pv.count || 0).arg(dt.s.fmtBytes(dt.pv.installed) || "0 B")
                                    : qsTr("Adds %1 package(s): %2 to download, %3 on disk.").arg(dt.pv.count || 0).arg(dt.s.fmtBytes(dt.pv.download) || "0 B").arg(dt.s.fmtBytes(dt.pv.installed) || "0 B")
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: (dt.pv.items || []).slice(0, 10)
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.name + (modelData.note ? "  (" + modelData.note + ")" : "")
                                       color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                                Text { renderType: Theme.textCrisp; text: dt.s.fmtBytes(modelData.installed)
                                       color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            visible: (dt.pv.items || []).length > 10
                            text: qsTr("…and %1 more").arg((dt.pv.items || []).length - 10)
                            color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        }
                    }
                }

                // information
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Information") }
                Repeater {
                    model: dt.facts
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text { renderType: Theme.textCrisp; Layout.preferredWidth: 104; textFormat: Text.PlainText; text: modelData.label
                               color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                        Text {
                            renderType: Theme.textCrisp; Layout.fillWidth: true
                            text: modelData.value
                            color: modelData.link ? Theme.swaAccInk : Theme.swaText
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            font.underline: modelData.link && lh.hovered
                            elide: Text.ElideRight
                            HoverHandler { id: lh; enabled: !!modelData.link; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: !!modelData.link; onTapped: dt.s.openUrl(modelData.link) }
                        }
                    }
                }

                // dependencies — each opens its own page
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Depends on (%1)").arg((dt.info.depends || []).length); visible: (dt.info.depends || []).length > 0 }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    visible: (dt.info.depends || []).length > 0
                    Repeater {
                        model: (dt.info.depends || []).slice(0, 24)
                        delegate: Item {
                            id: dep
                            required property string modelData
                            readonly property string pkg: dep.modelData.split(/[<>=:]/)[0]
                            width: dl.implicitWidth + Theme.s5; height: 20
                            RoseFace { bare: Theme.mxBleed; SwaPlate {} roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: dh.hovered; anchors.fill: parent; radius: Theme.rFull; color: Theme.soften(Theme.swaTextDim, dh.hovered ? 0.22 : 0.10) }
                            Text { id: dl; anchors.centerIn: parent; renderType: Theme.textCrisp; text: dep.modelData
                                   color: dt.s.installedIndex[dep.pkg] ? Theme.swaText : Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
                            HoverHandler { id: dh; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap1; onTapped: dt.s.openDetail({ id: dep.pkg, name: dep.pkg, pkgs: [dep.pkg], source: "pacman", summary: "" }) }
                        }
                    }
                }

                // optional extras — each installable on its own
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Optional extras"); visible: (dt.info.optdepends || []).length > 0 }
                Repeater {
                    model: (dt.info.optdepends || []).slice(0, 10)
                    delegate: RowLayout {
                        id: od
                        required property var modelData
                        readonly property string pkg: od.modelData.name.split(/[<>=:]/)[0]
                        readonly property bool have: !!dt.s.installedIndex[od.pkg]
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        SetGlyph { mx: Theme.mx; name: od.have ? "check" : "plus"; size: 12; color: od.have ? Theme.swaOkMi : Theme.swaTextDim }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: od.pkg; color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: od.modelData.why; color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                        }
                        AppGhost {
                            visible: !od.have && dt.src !== "flatpak"
                            compact: true
                            icon: "dl"
                            onTapped: dt.s.request({ id: od.pkg, name: od.pkg, pkgs: [od.pkg], source: "pacman" }, "install")
                        }
                    }
                }

                // what needs it
                AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Needed by (%1)").arg((dt.info.requiredBy || []).length); visible: (dt.info.requiredBy || []).length > 0 }
                Text {
                    renderType: Theme.textCrisp; Layout.fillWidth: true
                    visible: (dt.info.requiredBy || []).length > 0
                    text: (dt.info.requiredBy || []).slice(0, 16).join(", ") + ((dt.info.requiredBy || []).length > 16 ? " …" : "")
                    color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
                }
            }
        }
    }
}
