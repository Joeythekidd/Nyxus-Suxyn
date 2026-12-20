pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Background.   MODULE 1.
//
// ── the backend ─────────────────────────────────────────────────────────
//   still image   `nyxus-set-wallpaper` with a FULL PATH (WIP-839: the
//                 short-name shim used to print `applied:` with an empty
//                 path). Fallback `awww img` / `swww img`.
//   reach         `sky_mode=wallpaper` in settings.json — a sky is a
//                 Bottom-layer surface and wins the pixel over any still
//                 (WIP-555). Picking a picture is asking to SEE it.
//   listing       /usr/share/backgrounds/nyxus then ~/.config/hypr/walls,
//                 suxyn-*.png, dupes skipped, sorted by slug. The grid
//                 then keeps only keepSlugs. Pair probe:
//                 ~/.local/share/nyxus/walls/<slug>-{bg,fg}.png.
//
// Pictures grid is a keep-set, not the whole rotation. Other suxyn-*.png
// files stay on disk; they are hidden from this picker. Numbering is 1..N
// in keepSlugs order (stable), not the old 48-wide nl.
//
// Ships from shell/ only (`QS_SRC` → skel `.config/quickshell`). There is
// no airootfs twin of SetPage*. Do not invent one.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Background")
    blurb: qsTr("Starlight, or pick a numbered still.")

    readonly property color iceFocus: Theme.litState[0]
    // TRK-4214 removed `iceHover` with the resting tile outline it painted.
    // Hover is a rung now, not a line — see the tile face below.

    property var featured: []
    property var moreWalls: []
    property string currentSlug: ""
    property string currentPath: ""
    // Keep-set. Old grid n was `nl` after sort of suxyn-*.png in
    // /usr/share/backgrounds/nyxus then ~/.config/hypr/walls (dupes skipped).
    // New n is this array's index + 1, and stays put if a file is missing.
    //   1  suxyn-concrete-rose     was  3
    //   2  suxyn-ocular-wide       pulled-back 14 (hyprlock-eye stays on disk)
    //   3  suxyn-nebula-veil       was 27  (layered still)
    //   4  suxyn-tatra-nocturne    was 37
    //   5  suxyn-twin-moons        was 40
    //   6  suxyn-urban-astronaut   was 41
    //   7  suxyn-violet-rapture    was 42
    //   8  suxyn-voyage-galaxy     was 46
    //   9  suxyn-voyage-rings      was 47
    //  10  suxyn-fiber-headliner   RR fibre-star roof (new)
    //  11  suxyn-meteor-strike     two meteors colliding (new)
    //  12  suxyn-magma-world       MAGMA look layered still — photoreal lava world
    //                              (diffuse/bump/glow/clouds via tools/wallgen/lavaworld.py)
    //  13  suxyn-magma-forge       MAGMA  · lava world, plates + seams   (new)
    //  14  suxyn-magma-ember       MAGMA  · distant world, cooled seams  (new)
    //  15  suxyn-magma-crucible    MAGMA  · close world, hottest seams   (new)
    //  16  suxyn-plum-geode        ICE    · violet world over the veil   (new)
    //  17  suxyn-plum-cryo         ICE    · small cryo world             (new)
    //  18  suxyn-plum-halo         ICE    · large world, magenta seams   (new)
    //
    // 13-18 are generated, not photographed: `bin/nyxus-gen-wall` presses
    // magma.frag to a 2048x1024 material, grades its melt plateau down to
    // plates-with-glowing-seams, wraps that onto a lit sphere and composites
    // it over one of the two starfields this build already ships. Three wear
    // the warm ramp and three the cold one, so each look gains the same
    // number of walls and both sets are made of the same material the rest
    // of the desktop is made of. Re-runnable: the recipe table is in the
    // script, and every input is in this repo.
    readonly property var keepSlugs: [
        "suxyn-concrete-rose",
        "suxyn-ocular-wide",
        "suxyn-nebula-veil",
        "suxyn-tatra-nocturne",
        "suxyn-twin-moons",
        "suxyn-urban-astronaut",
        "suxyn-violet-rapture",
        "suxyn-voyage-galaxy",
        "suxyn-voyage-rings",
        "suxyn-fiber-headliner",
        "suxyn-meteor-strike",
        "suxyn-magma-world",
        "suxyn-magma-forge",
        "suxyn-magma-ember",
        "suxyn-magma-crucible",
        "suxyn-plum-geode",
        "suxyn-plum-cryo",
        "suxyn-plum-halo"
    ]
    // TRK-3502 · the same records as `moreWalls`, keyed by slug for the
    // "Also shipped" picker. Kept as its own binding rather than mapped inline
    // so the grid above and the list below cannot drift apart.
    readonly property var moreChoices: page.moreWalls.map(function (r) {
        return { value: r.slug, label: r.label };
    })
    property string lastError: ""
    property bool probed: false

    function prettyLabel(slug) {
        var s = String(slug).replace(/^suxyn-/, "").replace(/-/g, " ");
        return s.replace(/\b\w/g, function (c) { return c.toUpperCase(); });
    }

    LiveMark { id: applyMark; visible: false; actual: page.currentSlug !== "" ? page.currentSlug : page.currentPath }

    readonly property string skyMode: SettingsStore.stringValue("sky_mode", "headliner")
    // the human name of sky_mode (the key stays as stored)
    readonly property string skyLabel: page.skyMode === "headliner" ? qsTr("Starlight")
                                       : page.skyMode === "layered" ? qsTr("Layered picture")
                                       : page.skyMode === "voyage" ? qsTr("Voyage")
                                       : page.skyMode === "wallpaper" ? qsTr("Picture")
                                       : page.skyMode
    // TRK-3426 (moved with the cards): the 3D window only maps when the sky
    // is Voyage; the flat Starlight overlay lives on any non-Headliner,
    // non-wallpaper sky while Voyage is off (SETX TRK-3121).
    readonly property bool voyageOn: SettingsStore.boolValue("voyage_enabled", true)
    readonly property bool voyageLive: page.skyMode === "voyage"
    readonly property bool starlightOverlayLive: page.skyMode !== "headliner"
                                                 && page.skyMode !== "wallpaper"
                                                 && !page.voyageOn

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.readCurrent();
    }

    Component.onCompleted: {
        page.readCurrent();
        listWalls.running = true;
    }

    function readCurrent() {
        if (!curProc.running)
            curProc.running = true;
    }

    Process {
        id: curProc
        running: false
        command: ["sh", "-c",
            'f="$HOME/.config/nyxus/wallpaper.conf"; '
          + '[ -r "$f" ] || exit 0; '
          + 'slug=""; path=""; '
          + 'while IFS= read -r ln; do '
          + '  case "$ln" in '
          // TRK-3452 (same class as listWalls below): `\"` in a JS string is
          // just `"` — the shell got ${slug#"} , an UNBALANCED quote, and
          // this whole script died at parse time. currentSlug/currentPath
          // never populated, so ON THE DESKTOP always read "—".
          + '    WALLPAPER=*) slug=${ln#WALLPAPER=}; slug=${slug#\\"}; slug=${slug%\\"} ;; '
          + '    WALLPAPER_PATH=*) path=${ln#WALLPAPER_PATH=}; path=${path#\\"}; path=${path%\\"} ;; '
          + '  esac; '
          + 'done < "$f"; '
          + 'printf "%s\\t%s\\n" "$slug" "$path"']
        stdout: StdioCollector {
            onStreamFinished: {
                var line = String(this.text).trim();
                var tab = line.indexOf("\t");
                if (tab < 0)
                    return;
                page.currentSlug = line.slice(0, tab);
                page.currentPath = line.slice(tab + 1);
            }
        }
    }

    Process {
        id: listWalls
        running: false
        command: ["sh", "-c",
            'seen=""; '
          + 'for d in "$HOME/.local/share/nyxus/walls" "$HOME/.config/hypr/walls" /usr/share/backgrounds/nyxus; do '
          + '  [ -d "$d" ] || continue; '
          + '  for p in "$d"/suxyn-*.png; do '
          + '    [ -f "$p" ] || continue; '
          + '    b=$(basename "$p" .png); '
          + '    case "$b" in *-bg|*-fg) continue ;; esac; '
          + '    case " $seen " in *" $b "*) continue ;; esac; '
          + '    seen="$seen $b"; '
          + '    pair=""; '
          + '    lay="$HOME/.local/share/nyxus/walls/$b"; '
          + '    if [ -f "$lay-bg.png" ] && [ -f "$lay-fg.png" ]; then pair="$lay"; fi; '
          + '    printf "%s\\t%s\\t%s\\n" "$b" "$p" "$pair"; '
          + '  done; '
          + 'done | sort -k1,1']
        stdout: StdioCollector {
            onStreamFinished: {
                var bySlug = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f.length < 2 || f[0] === "")
                        continue;
                    bySlug[f[0]] = {
                        slug: f[0],
                        path: f[1],
                        layeredBase: f.length > 2 ? f[2] : ""
                    };
                }
                var feat = [];
                for (var k = 0; k < page.keepSlugs.length; ++k) {
                    var rec = bySlug[page.keepSlugs[k]];
                    if (!rec)
                        continue;
                    feat.push({
                        n: k + 1,
                        slug: rec.slug,
                        label: page.prettyLabel(rec.slug),
                        path: rec.path,
                        value: rec.path,
                        layeredBase: rec.layeredBase
                    });
                }
                page.featured = feat;
                page.moreWalls = [];
                page.probed = true;
            }
        }
    }

    Process {
        id: applyProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var text = String(this.text);
                var lines = text.split("\n");
                var applied = "";
                var layered = null;
                for (var i = 0; i < lines.length; ++i) {
                    var ln = lines[i].trim();
                    if (ln.indexOf("layered:") === 0)
                        layered = ln.slice(8).trim();
                    else if (ln.indexOf("applied:") === 0)
                        applied = ln.slice(8).trim();
                }
                if (layered !== null)
                    page.applySkyFor(layered);
                if (applied === "" && text.indexOf("applied:") >= 0) {
                    console.warn("Background: setter reported applied with an empty path");
                    page.lastError = qsTr("Could not apply the wallpaper.");
                    applyMark.fail();
                    return;
                }
                if (applied !== "") {
                    page.lastError = "";
                    page.readCurrent();
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    console.warn("Background: " + m);
                    page.lastError = qsTr("Could not apply the wallpaper.");
                    applyMark.fail();
                }
            }
        }
        onExited: function (code) {
            if (code !== 0) {
                if (!applyMark.failed)
                    applyMark.fail();
                return;
            }
            page.readCurrent();
        }
    }

    function layeredBaseFor(slug) {
        if (!slug)
            return "";
        var feat = page.featured;
        for (var i = 0; i < feat.length; i++) {
            if (feat[i].slug === slug && feat[i].layeredBase)
                return feat[i].layeredBase;
        }
        return "";
    }

    // Pair at ~/.local/share/nyxus/walls/<slug>-{bg,fg}.png → sky_mode=layered
    // and layered_wall_base=that prefix. Otherwise wallpaper, the still.
    function applySkyFor(layeredBase) {
        if (layeredBase) {
            SettingsStore.setValues({
                sky_mode: "layered",
                layered_wall_base: layeredBase
            });
        } else {
            SettingsStore.setValue("sky_mode", "wallpaper");
        }
        SettingsStore.flush();
    }

    function applyPath(path, slug) {
        if (applyProc.running || !path)
            return;
        applyMark.request(slug || path);
        page.applySkyFor(page.layeredBaseFor(slug));
        applyProc.command = ["sh", "-c",
            'p="$1"; slug="$2"; '
          + '[ -n "$p" ] || { echo "empty path — refusing" >&2; exit 2; }; '
          + '[ -f "$p" ] && [ -r "$p" ] || { echo "cannot read $p" >&2; exit 1; }; '
          + 'base="$HOME/.local/share/nyxus/walls/$slug"; '
          + 'if [ -n "$slug" ] && [ -f "$base-bg.png" ] && [ -f "$base-fg.png" ]; then '
          + '  printf "layered: %s\\n" "$base"; '
          + 'else '
          + '  printf "layered:\\n"; '
          + 'fi; '
          + 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
          + 'if command -v nyxus-set-wallpaper >/dev/null 2>&1; then '
          + '  nyxus-set-wallpaper "$p"; '
          + '  rc=$?; '
          + 'elif command -v awww >/dev/null 2>&1; then '
          + '  awww img "$p"; rc=$?; echo "applied: $p"; '
          + 'elif command -v swww >/dev/null 2>&1; then '
          + '  swww img "$p"; rc=$?; echo "applied: $p"; '
          + 'else '
          + '  echo "no wallpaper backend (nyxus-set-wallpaper / awww / swww)" >&2; '
          + '  exit 1; '
          + 'fi; '
          + 'exit $rc',
            "sh", path, slug || ""];
        applyProc.running = true;
    }

    SetInstGeneric {
        label: qsTr("Wallpaper")
        status: page.probed ? (page.skyMode === "voyage" || page.skyMode === "wallpaper" ? page.skyLabel : qsTr("Living sky")) : qsTr("Reading")
        level: page.probed ? 0 : -1
        live: page.currentSlug
        readouts: [
            { label: qsTr("Source"), value: page.skyLabel },
            { label: qsTr("Pictures"), value: page.probed ? String(page.featured.length + page.moreWalls.length) : "—" },
            { label: qsTr("Voyage"), value: page.voyageOn ? qsTr("On") : qsTr("Off") }
        ]
    }

    SetCard {
        heading: qsTr("Source")
        tone: page.tone
        note: page.lastError !== ""
              ? page.lastError
              : (page.skyMode === "headliner"
                 ? qsTr("Starlight is the live ground. A still sits under it until you pick Picture.")
                 : page.skyMode === "layered"
                   ? qsTr("This picture is split: far plate behind the chips, near veil in front of the void.")
                   : qsTr("This is the still on the desktop."))

        SetRow {
            title: qsTr("Sky")
            sub: page.skyMode === "headliner"
                 ? qsTr("Starlight — fibre stars, the one you use")
                 : page.skyMode === "layered"
                   ? qsTr("Layers — this still, cut so the chips sit in it")
                   : qsTr("Picture — the still you pick below")

            SetChoice {
                key: "sky_mode"
                defaultValue: "headliner"
                tone: page.tone
                options: [
                    { value: "headliner", label: qsTr("Starlight") },
                    { value: "wallpaper", label: qsTr("Picture") },
                    { value: "layered", label: qsTr("Layers") }
                ]
            }
        }

        // TRK-4165 — THE NEAR PLATE SWITCH.
        // Owner, this seat: "i tried toggling starlight ususaly when i did
        // that it set those ones as my background but it didnt this time."
        //
        // He was right. Under MAGMA the lava planet was pinned on by
        // `shell.qml`'s `magmaPlanet`, which never read `sky_mode`, so this
        // card's Starlight button wrote a value that was already set and
        // moved nothing on screen. `sky_mode` could not be taught to mean it
        // either, because the MAGMA look button writes `sky_mode: "headliner"`
        // itself — the planet is a NEAR plate over the LIVE fibre sky, which
        // is the design. "Magma's default" and "give me bare stars" were one
        // value, so the plate needed a word of its own.
        //
        // Only shown under MAGMA because that is the only look that mounts a
        // near plate over Starlight; on ICE the key exists, reads true and
        // does nothing, and a switch that does nothing is what this page is
        // being audited to not have.
        SetRow {
            visible: Prefs.lookSet === "magma"
            title: qsTr("Lava planet")
            sub: Prefs.nearPlate
                 ? qsTr("The world sits over the stars. Turn it off for bare Starlight.")
                 : qsTr("Off — Starlight alone, nothing in front of it.")

            SetSwitch {
                key: "magma_planet"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            title: qsTr("On the desktop")
            valueText: page.currentPath !== "" ? page.currentPath
                     : (page.currentSlug !== "" ? page.currentSlug : "—")
            sub: page.lastError !== "" ? page.lastError
                 : (page.currentSlug !== "" ? page.currentSlug : qsTr("Nothing applied yet"))

            StatusPip {

                tip: true
                color: Theme.pipInk(kind)
                Layout.alignment: Qt.AlignVCenter
                kind: applyMark.failed ? "amber" : (applyMark.pending ? "ice" : "off")
                pulse: applyMark.pending || applyMark.failed
            }
        }
    }

    SetCard {
        heading: qsTr("Pictures")
        tone: page.tone
        visible: page.skyMode === "wallpaper" || page.featured.length > 0
        note: page.probed && page.featured.length === 0
              ? qsTr("No stills on this machine.")
              : qsTr("%1 stills, numbered.")
                .arg(page.featured.length)

        GridLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.s4
            // TRK-2913. Two columns of a 16:9 still. At the settings page's
            // 664 body a card was (664 − 2×s4 − s4) / 2 = 320 wide, and the
            // picture inside it (less s1 either side and the 24 label band) is
            // **316 × 82 — 3.85:1 against the 1.78 the file actually is**, so
            // `PreserveAspectCrop` threw away the top and bottom THIRD of
            // every wallpaper: a thumbnail grid that could not show you the
            // thing you were picking. The eight stills also took FOUR rows,
            // 4×108 + 3×s4 = **456 px** of a 640 px window. Three columns:
            // card (664 − 2×s4 − 2×s4) / 3 = 210, picture **206 × 82 = 2.51:1**,
            // a third less crop, and the eight land in three rows —
            // 3×108 + 2×s4 = **340 px, 116 fewer** — with the ninth slot free
            // instead of a fourth row holding two tiles and a gap.
            columns: 3
            columnSpacing: Theme.s4
            rowSpacing: Theme.s4

            Repeater {
                model: page.featured

                delegate: Item {
                    id: card
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: 108

                    // Keyboard: Tab reaches each picture, Enter or Space picks it.
                    activeFocusOnTab: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: card.modelData.label
                    Accessible.checked: card.on
                    Keys.onReturnPressed: page.applyPath(card.modelData.path, card.modelData.slug)
                    Keys.onEnterPressed: page.applyPath(card.modelData.path, card.modelData.slug)
                    Keys.onSpacePressed: page.applyPath(card.modelData.path, card.modelData.slug)
                    Rectangle {
                        anchors.fill: parent
                        z: 5
                        radius: Theme.r2
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.rose ? Theme.ringInk : Theme.iceInk
                        visible: card.activeFocus
                    }

                    readonly property bool on: page.currentSlug === card.modelData.slug
                                               || page.currentPath === card.modelData.path
                    readonly property bool waiting: (applyMark.pending || applyMark.failed)
                                                    && applyMark.want === card.modelData.slug

                    // ══ TRK-4214 · the tile is a WELL, not a 66th card face ══
                    // Owner, 2026-09-16, on his own capture of this page: *"this
                    // part of setting please change make it look like it goes
                    // with setting more the way it is now looks like it dosent
                    // go togther with the rest of the settings page"*.
                    //
                    // MEASURED on that capture, one column straight down tile 1
                    // ("Concrete Rose", x=1225): the caption band read a flat
                    // #151210 and the card slab carrying it #1f1b19. The face
                    // was `soften(void_, 0.55)` — ALPHA — and the arithmetic
                    // confirms the screen: 0.55·#0d0b0a + 0.45·#1f1b19 =
                    // (21,18,17) = #151211. That is the exact thing `SetSlab`
                    // exists to end — its own header calls hand-rolling a card
                    // face "the failure this component was created to end" —
                    // and this page had quietly kept a recipe of its own.
                    //
                    // It cannot BECOME a `SetSlab`: the grid is a Repeater over
                    // 65 wallpapers and the slab is a four-layer stack, so 65 of
                    // them is a frame budget, not a card. So the tile takes the
                    // material's RULE instead of its layers — opaque (TRK-3310),
                    // on a rung of its own (TRK-3745, a surface must be visibly
                    // raised; here, visibly sunk). `void_` beneath the card's
                    // `elevated` is a well the picture sits down inside.
                    //   face vs card, ΔRGB   (10,9,9) → (18,16,15)
                    //   backdrop through it       45% → 0%
                    //
                    // ⚠ AND THE RESTING OUTLINE COMES OFF. It was `lookSeam`
                    // #501f1a on a #1f1b19 card — ΔR +49, the loudest edge in
                    // the region, repeated 65 times. Settings draws a seam
                    // around a CARD and outlines nothing inside one, which is
                    // why this grid read as a foreign contact sheet pasted into
                    // the page. Hover now lifts the face a rung instead of
                    // gaining a line — `Pane.qml` §4.4, "never a blue outline",
                    // the same rule `SetSlab.lifted` follows. Selection keeps
                    // its ring below: that one is state, not decoration.
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: hov.hovered && !card.on ? Theme.surface
                                                       : Theme.void_
                        Behavior on color {
                            ColorAnimation { duration: Theme.durQuick }
                        }
                    }

                    // Selected ring — 1 px, ice, local opacity breathe.
                    // Theme.durSettle / durRise. Not a full-surface veil.
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: "transparent"
                        border.width: Theme.hair
                        border.color: page.iceFocus
                        visible: card.on
                        opacity: 0.85
                        SequentialAnimation on opacity {
                            running: !Prefs.reducedMotion && card.on
                                     && card.Window.window !== null
                                     && card.Window.window.visible
                            loops: Animation.Infinite
                            NumberAnimation { to: 1.0; duration: Theme.durSettle }
                            NumberAnimation { to: 0.55; duration: Theme.durRise }
                        }
                    }

                    Image {
                        id: thumb
                        anchors.fill: parent
                        // TRK-2913: two off-scale literals for what is a
                        // hairline inset and a label band — s1 (2) and s8
                        // (24), rungs the rest of this page already uses. The
                        // band gains 2 px, which is the label's own descender
                        // room at tCaption and was the reason it sat tight
                        // against the picture.
                        anchors.margins: Theme.s1
                        anchors.bottomMargin: Theme.s8
                        source: "file://" + card.modelData.path
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 320
                        sourceSize.height: 180
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.leftMargin: Theme.s2
                        anchors.topMargin: Theme.s2
                        width: Math.max(22, numLab.implicitWidth + 10)
                        height: 18
                        radius: 4
                        // TRK-4214 — the index chip follows the face: opaque,
                        // and no line. It was `soften(void_, 0.72)` over a
                        // `lookSeam` border, so its legibility depended on
                        // whichever photo happened to sit behind it, and it
                        // repeated the outline the face just dropped.
                        color: Theme.void_
                        Text {
                            renderType: Theme.textCrisp
                            id: numLab
                            anchors.centerIn: parent
                            text: String(card.modelData.n || (card.index + 1))
                            color: Theme.swText
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tMicro
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.s3
                        textFormat: Text.PlainText
                        text: card.modelData.label
                        color: card.on ? page.iceFocus : Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }

                    StatusPip {

                        tip: true
                        color: Theme.pipInk(kind)
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: Theme.s3
                        anchors.topMargin: Theme.s3
                        kind: card.waiting ? (applyMark.failed ? "amber" : "ice") : "off"
                        pulse: card.waiting
                    }

                    HoverHandler { id: hov }
                    TapHandler {
                        onTapped: page.applyPath(card.modelData.path,
                                                 card.modelData.slug)
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Also")
        tone: page.tone

        SetRow {
            title: qsTr("Desktop widgets")
            sub: qsTr("Six chips on the wallpaper — none of them is the bar clock")
            navigates: true
            onActivated: Bus.openSettings("widgets")
        }

        SetRow {
            title: qsTr("Appearance")
            sub: qsTr("Living paint on chrome, and how Start opens")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }
    }


    // TRK-1261 — the one settings.json key this page writes (the wallpaper itself is wallpaper.conf, not this file).
    SetResetRow {
        what: qsTr("Background")
        // TRK-3426: the moved cards' keys, with sky_mode. 13r81 holds this
        // list equal to what the page writes.
        // TRK-4165 adds `magma_planet`: it is written from this card, so Reset
        // must be able to take it back or the page would offer a control it
        // could not undo.
        keys: ["sky_mode", "layered_wall_base", "magma_planet"]
    }
}
