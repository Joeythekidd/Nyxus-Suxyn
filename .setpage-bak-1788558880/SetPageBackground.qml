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
//   listing       $NYXUS_WALLS, wallpaper.conf's directory, then
//                 ~/.config/hypr/walls, ~/.local/share/backgrounds/nyxus,
//                 and /usr/share/backgrounds/nyxus LAST (host leftover
//                 NYXUS set on tty1). Names from the first manifest.tsv.
//
// The 8 swirl-bar stills from 2026-08-19 are the gallery. Everything else
// in the rotation is one menu, not a second wall of cards — that dump is
// what the hub was not allowed to become.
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
    blurb: qsTr("The picture on the desktop. Pick one, see it.")

    readonly property color iceFocus: Theme.paintLayers.glacier[0]
    readonly property color iceHover: Theme.paintLayers.glacier[5]

    property var featured: []
    property var moreWalls: []
    property string currentSlug: ""
    property string currentPath: ""
    // TRK-3502 · the same records as `moreWalls`, keyed by slug for the
    // "Also shipped" picker. Kept as its own binding rather than mapped inline
    // so the grid above and the list below cannot drift apart.
    readonly property var moreChoices: page.moreWalls.map(function (r) {
        return { value: r.slug, label: r.label };
    })
    property string lastError: ""
    property bool probed: false

    readonly property string skyMode: SettingsStore.stringValue("sky_mode", "headliner")
    // TRK-3426 (moved with the cards): the 3D window only maps when the sky
    // is Voyage; the flat Starlight overlay lives on any non-Headliner,
    // non-wallpaper sky while Voyage is off (SETX TRK-3121).
    readonly property bool voyageOn: SettingsStore.boolValue("voyage_enabled", true)
    readonly property bool voyageLive: page.skyMode === "voyage"
    readonly property bool starlightOverlayLive: page.skyMode !== "headliner"
                                                 && page.skyMode !== "wallpaper"
                                                 && !page.voyageOn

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
            // TRK-3501 · THE PICKER IS THE ROTATION LIST, not a constant.
            // This used to hard-code eight "featured" slugs picked on
            // 2026-08-19. WALLPURGE (2026-08-20) then retired twelve stills
            // from the lineup — and FOUR of them were in that constant
            // (magma-dusk, magma-world, triad-horizon, aurora-cross), so
            // Settings went on TOP-BILLING art the owner had explicitly
            // withdrawn, under a list whose own header says "Do not
            // uncomment". The wizard (nyxus_welcome.py:_selectable_wallpaper_
            // slugs) and Wallpaper Studio both gate on wall-rotation.list and
            // therefore showed the correct set; only this page disagreed,
            // which is exactly the "wallpapers were wrong in settings" report.
            //
            // Read the same file they read, in the same way: strip comments,
            // and if it is unreadable degrade to showing everything rather
            // than nothing (the wizard's own rule — a missing list must not
            // empty the picker). Featured is simply the first eight ACTIVE
            // slugs, so the owner's curation order in that file is the
            // running order here, and retiring a still in one place retires
            // it everywhere.
            'rot="$HOME/.config/nyxus/wall-rotation.list"; '
          + 'active=""; '
          + 'if [ -r "$rot" ]; then '
          + '  while IFS= read -r ln; do '
          + '    ln=${ln%%#*}; '
          // NOT `tr -d " \\t\\r"`. In a JS string `\\t` is a REAL TAB and `\\r` a
          // REAL CR, so the shell would receive `tr -d " <tab>r"` and delete
          // every literal letter r — `suxyn-glacier-altitude` arrives as
          // `suxyn-glacie-altitude` and matches nothing. That is the same
          // JS-escape-vs-shell trap as TRK-3452/3453, caught this time by
          // docs/proof/wallpaper-picker-0831/ before it shipped. `[:space:]`
          // is a POSIX class with no backslash in it, so it cannot be
          // re-broken by a future edit.
          + '    ln=$(printf "%s" "$ln" | tr -d "[:space:]"); '
          + '    [ -n "$ln" ] && active="$active $ln"; '
          + '  done < "$rot"; '
          + 'fi; '
          + 'confdir=""; hero=""; '
          + 'cf="$HOME/.config/nyxus/wallpaper.conf"; '
          + 'if [ -r "$cf" ]; then '
          + '  while IFS= read -r ln; do '
          + '    case "$ln" in '
          // TRK-3452 (root cause, found while proving the fix): `\"` in a JS
          // string is just `"`, so the shell received ${path#"} — an
          // UNBALANCED quote. The whole script died at parse time ("unexpected
          // EOF"), so this Process emitted nothing: featured AND more were
          // always empty. `\\"` hands the shell \" — strip one literal quote.
          + '      WALLPAPER_PATH=*) path=${ln#WALLPAPER_PATH=}; path=${path#\\"}; path=${path%\\"}; confdir=$(dirname "$path") ;; '
          // TRK-3504 · the hero slug, from the same file, in the same pass.
          // The WALLPAPER_PATH= arm is listed FIRST and case arms are tried in
          // order, so this cannot swallow WALLPAPER_PATH=.
          + '      WALLPAPER=*) hero=${ln#WALLPAPER=}; hero=${hero#\\"}; hero=${hero%\\"} ;; '
          + '    esac; '
          + '  done < "$cf"; '
          + 'fi; '
          // TRK-3504 · the HERO leads, exactly as the wizard's FEATURED_WALLS
          // does. wallpaper.conf's WALLPAPER is the shipped default under an
          // explicit owner ruling ("default wallpaper should be the
          // starlight", 2026-08-22, TRK-1751 / gate 13ua). It sits twelfth in
          // rotation order, so "first eight of the list" would have left the
          // build's own default wallpaper out of Settings' featured row
          // altogether while the wizard led with it — the two surfaces still
          // disagreeing, just less badly than before. Hero first, then
          // rotation order, no duplicate.
          // ORDER MATTERS: this runs AFTER wallpaper.conf is read, because
          // `hero` comes from that file. Built before it, `hero` is empty and
          // the featured row silently loses its lead tile — which is exactly
          // how the first cut of this went in.
          + 'feat=""; nf=0; '
          + '[ -n "$hero" ] && { feat="$hero"; nf=1; }; '
          + 'for s in $active; do '
          + '  [ "$nf" -ge 8 ] && break; '
          + '  [ "$s" = "$hero" ] && continue; '
          + '  feat="$feat $s"; nf=$((nf+1)); '
          + 'done; '
          + 'dirs=""; '
          + '[ -n "$NYXUS_WALLS" ] && [ -d "$NYXUS_WALLS" ] && dirs="$NYXUS_WALLS"; '
          + '[ -n "$confdir" ] && [ -d "$confdir" ] && dirs="$dirs $confdir"; '
          + 'dirs="$dirs $HOME/.config/hypr/walls $HOME/.local/share/backgrounds/nyxus /usr/share/backgrounds/nyxus"; '
          + 'manifest=""; '
          + 'for d in $dirs; do '
          + '  [ -f "$d/manifest.tsv" ] && { manifest="$d/manifest.tsv"; break; }; '
          + 'done; '
          // TRK-3453: the awk program was in shell DOUBLE quotes, so the
          // shell expanded $1/$2 (name_of's own args) before awk ever ran —
          // the program reached awk as `<slug>==s {print ; exit}` and never
          // printed a name; every tile fell back to its slug. Single quotes
          // hand $1/$2 to awk intact.
          + 'name_of() { '
          + '  local s="$1"; '
          + '  if [ -n "$manifest" ]; then '
          + '    awk -F"\\t" -v s="$s" \'$1==s {print $2; exit}\' "$manifest"; '
          + '  fi; '
          + '}; '
          + 'find_one() { '
          + '  local s="$1"; '
          + '  for d in $dirs; do '
          + '    [ -f "$d/$s.png" ] && [ -r "$d/$s.png" ] && { printf "%s" "$d/$s.png"; return 0; }; '
          + '    [ -f "$d/$s.jpg" ] && [ -r "$d/$s.jpg" ] && { printf "%s" "$d/$s.jpg"; return 0; }; '
          + '  done; '
          + '  return 1; '
          + '}; '
          + 'for s in $feat; do '
          + '  p=$(find_one "$s") || continue; '
          + '  n=$(name_of "$s"); '
          + '  [ -n "$n" ] || n="$s"; '
          + '  printf "F\\t%s\\t%s\\t%s\\n" "$s" "$n" "$p"; '
          + 'done; '
          + 'if [ -n "$manifest" ]; then '
          // TRK-3452: this was IFS="\\t" — the shell does not interpret \t,
          // so IFS was the two characters backslash and "t" and every
          // manifest line split at each letter t (slug=[suxyn-] …). moreWalls
          // stayed empty and the "More from this build" card hid itself on
          // every machine. "\t" below is a JS escape: the command string
          // carries a REAL tab byte, which is what IFS needs.
          + '  while IFS="\t" read -r slug disp; do '
          + '    [ -n "$slug" ] || continue; '
          + '    case " $feat " in *" $slug "*) continue ;; esac; '
          + '    case "$slug" in '
          + '      nyxus-login-wall|nyxus-frost-tile-*|nyxus-rose-tile*|nyxus-desktop-hero) continue ;; '
          + '    esac; '
          // TRK-3501 · and the same gate on the grid below Featured. Without
          // this the retired stills simply moved from "Featured" into "More
          // from this build" — still offered, just lower down. An empty
          // `active` means the list was unreadable, which degrades to the old
          // show-everything behaviour rather than to an empty page.
          + '    if [ -n "$active" ]; then '
          + '      case " $active " in *" $slug "*) ;; *) continue ;; esac; '
          + '    fi; '
          + '    p=$(find_one "$slug") || continue; '
          + '    [ -n "$disp" ] || disp="$slug"; '
          + '    printf "M\\t%s\\t%s\\t%s\\n" "$slug" "$disp" "$p"; '
          + '  done < "$manifest"; '
          + 'fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var feat = [];
                var more = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f.length < 4)
                        continue;
                    var rec = { slug: f[1], label: f[2], path: f[3],
                                value: f[3] };
                    if (f[0] === "F")
                        feat.push(rec);
                    else if (f[0] === "M")
                        // TRK-3620 · push the WHOLE record, exactly as the
                        // featured row does. TRK-3502 pushed a reshaped object
                        // — `{value, label, sub}` — while the two consumers it
                        // had just been rewritten for both read `.slug`:
                        // `moreChoices` maps `r.slug` and `onChosen` compares
                        // `moreWalls[i].slug === v`. Neither field existed on
                        // the reshaped object, so every one of the 12 entries
                        // carried `value: undefined`; SetChoice's no-match
                        // fallback (SetChoice.qml:81) then rendered the button
                        // label as the literal string "undefined", and picking
                        // anything matched the FIRST row's `undefined ===
                        // undefined` and called applyPath(undefined) which
                        // returns immediately. Twelve of the twenty rotation
                        // wallpapers were unselectable. `rec` already carries
                        // slug/label/path/value — there was never a reason to
                        // rebuild it.
                        more.push(rec);
                }
                page.featured = feat;
                page.moreWalls = more;
                page.probed = true;
            }
        }
    }

    Process {
        id: applyProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m.indexOf("applied:") === 0) {
                    var p = m.slice(8).trim();
                    if (p === "") {
                        page.lastError = "setter reported applied with an empty path";
                        return;
                    }
                    page.lastError = "";
                    page.readCurrent();
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.lastError = m;
            }
        }
    }

    function applyPath(path, slug) {
        if (applyProc.running || !path)
            return;
        page.currentSlug = slug || "";
        page.currentPath = path;
        SettingsStore.setValue("sky_mode", "wallpaper");
        SettingsStore.flush();
        applyProc.command = ["sh", "-c",
            'p="$1"; '
          + '[ -n "$p" ] || { echo "empty path — refusing" >&2; exit 2; }; '
          + '[ -f "$p" ] && [ -r "$p" ] || { echo "cannot read $p" >&2; exit 1; }; '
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
            "sh", path];
        applyProc.running = true;
    }

    SetCard {
        heading: qsTr("What you see")
        tone: page.tone
        note: page.lastError !== ""
              ? page.lastError
              : (page.skyMode !== "wallpaper"
                 ? "A live sky is sitting on top of the picture. Picking a "
                   + "still hands the desktop back to the wallpaper."
                 : "This is the still on the desktop.")

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("STARLIGHT")
                caption: qsTr("Shipped ground")
                selected: page.skyMode === "headliner"
                interactive: true
                onActivated: SettingsStore.setValue("sky_mode", "headliner")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("PICTURE")
                caption: qsTr("The still you pick below")
                selected: page.skyMode === "wallpaper"
                interactive: true
                onActivated: SettingsStore.setValue("sky_mode", "wallpaper")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("VOYAGE")
                caption: qsTr("The 3D sky")
                selected: page.skyMode === "voyage"
                interactive: true
                onActivated: SettingsStore.setValue("sky_mode", "voyage")
            }
        }

        SetIceFace {
            kicker: qsTr("ON THE DESKTOP")
            reading: page.currentSlug !== "" ? page.currentSlug : "—"
            caption: page.currentPath !== "" ? page.currentPath : qsTr("Nothing applied yet")
            detail: page.lastError
        }
    }

    SetCard {
        heading: qsTr("New stills")
        tone: page.tone
        note: page.probed && page.featured.length === 0
              ? "The eight 08-19 stills are not on this machine yet."
              : "The eight swirl-bar stills. Click one to put it on the desktop."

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
                    Layout.fillWidth: true
                    Layout.preferredHeight: 108

                    readonly property bool on: page.currentSlug === card.modelData.slug
                                               || page.currentPath === card.modelData.path

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.void_, 0.55)
                        border.width: 1
                        border.color: hov.hovered && !card.on ? page.iceHover
                                      : Theme.paintLayers.glacier[4]
                    }

                    // Selected ring — 1 px, ice, local opacity breathe.
                    // Theme.durSettle / durRise. Not a full-surface veil.
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: "transparent"
                        border.width: 1
                        border.color: page.iceFocus
                        visible: card.on
                        opacity: 0.85
                        SequentialAnimation on opacity {
                            running: card.on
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

                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.s3
                        text: card.modelData.label
                        color: card.on ? page.iceFocus : Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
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
        heading: qsTr("More from this build")
        tone: page.tone
        visible: page.moreWalls.length > 0
        note: qsTr("The rest of the rotation, as a list — not another grid.")

        SetRow {
            glyph: ""
            title: qsTr("Also shipped")
            sub: page.moreWalls.length + " other pictures"

            // TRK-3502 · this picker is keyed on the SLUG, not the path.
            // It used to bind `value: page.currentPath`, and the wallpaper in
            // use is normally one of the eight FEATURED stills — which are, by
            // construction, the ones this list excludes. So nothing matched,
            // and SetChoice's no-match fallback (SetChoice.qml:81) renders
            // `String(value)` — the raw `/usr/share/backgrounds/nyxus/....png`.
            // That is both wrong to read and wide enough to matter: the menu
            // button sizes itself from its own label (SetChoice.qml:84,212)
            // with no ceiling, so the control grew across the row and drew on
            // top of the "N other pictures" line beside it. Slugs are short and
            // are what every other surface on this page shows, so the label is
            // right and the row cannot be blown out by a long value.
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.currentSlug
                options: page.moreChoices
                emptyText: qsTr("None found")
                onChosen: function (v) {
                    for (var i = 0; i < page.moreWalls.length; ++i)
                        if (page.moreWalls[i].slug === v) {
                            page.applyPath(page.moreWalls[i].path, v);
                            return;
                        }
                }
            }
        }
    }

    // ══ THE PAINTED DESKTOP ════════════════════════════════════════════
    // TRK-3426: moved here from SetPageDisplay — every control below gates
    // on THIS page's sky picker, and the stills these effects paint over
    // are chosen here. TRK-3121 — `shell.qml` reads livewall_* and
    // voyage_*. Starlight.qml reads starlight_* only while that overlay is
    // the live sky. (`swirl_music` stayed on Appearance — one owner per
    // key; its row here duplicated FOLLOW MUSIC.)
    SetCard {
        heading: qsTr("Living desktop")
        tone: page.tone
        note: qsTr("These paint the desktop behind your windows. Each one costs GPU ")
              + "time while it is on, which is why they are individually "
              + "switchable rather than one “effects” toggle. Living wallpaper "
              + "ships off."

        SetRow {
            glyph: ""
            title: qsTr("Living wallpaper")
            sub: qsTr("Ships off. Your picture, stirred by the pointer, only when you turn it on.")
            SetSwitch { key: "livewall_enabled"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            glyph: ""
            // TRK-3510: was "How much the pointer stirs it", which elided to
            // "How much the poin…" at the shipped 960 px window width.
            title: qsTr("Stir strength")
            sub: qsTr("How much the pointer stirs the picture.")
            available: SettingsStore.boolValue("livewall_enabled", false)
            unavailableReason: qsTr("Living wallpaper is off")
            SetSlider {
                key: "livewall_strength"
                width: 250
                tone: page.tone
                from: 0; to: 2; snap: 0.1; defaultValue: 1.0
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }


        SetRow {
            glyph: ""
            title: qsTr("Starlight")
            sub: qsTr("The fibre-optic overlay. Background Headliner is a different sky.")
            available: page.starlightOverlayLive
            unavailableReason: qsTr("Turn Voyage off and pick a Starlight-hosting sky above")
            SetSwitch { key: "starlight_enabled"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("Star density")
            available: page.starlightOverlayLive && SettingsStore.boolValue("starlight_enabled", true)
            unavailableReason: page.starlightOverlayLive
                               ? qsTr("Starlight is off")
                               : qsTr("Turn Voyage off and pick a Starlight-hosting sky above")
            SetSlider {
                key: "starlight_density"
                width: 250
                tone: page.tone
                from: 0.2; to: 2.0; snap: 0.1; defaultValue: 1.0
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Shooting stars")
            available: page.starlightOverlayLive && SettingsStore.boolValue("starlight_enabled", true)
            unavailableReason: page.starlightOverlayLive
                               ? qsTr("Starlight is off")
                               : qsTr("Turn Voyage off and pick a Starlight-hosting sky above")
            SetSwitch { key: "starlight_shooting"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            glyph: ""
            title: qsTr("Nebula")
            available: page.starlightOverlayLive && SettingsStore.boolValue("starlight_enabled", true)
            unavailableReason: page.starlightOverlayLive
                               ? qsTr("Starlight is off")
                               : qsTr("Turn Voyage off and pick a Starlight-hosting sky above")
            SetSwitch { key: "starlight_nebula"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("The deep-space view")
        tone: page.tone
        note: qsTr("The 3D sky and the flat Starlight overlay are alternatives, never ")
              + "both. Background must be Voyage for this to map a window. "
              + "Headliner (the shipped sky) is a different surface."

        SetRow {
            glyph: ""
            title: qsTr("Voyage — the 3D sky")
            sub: qsTr("Maps the 3D window. Headliner is the shipped sky.")
            available: page.voyageLive
            unavailableReason: qsTr("Pick Voyage above first. Headliner does not host this window.")
            SetSwitch {
                visible: page.voyageLive
                key: "voyage_enabled"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            glyph: ""
            // TRK-3510: was "How far it tilts with the pointer", which elided
            // to "How far it ti…" at the shipped 960 px window width. The
            // sentence it was trying to be already lives in `sub`.
            title: qsTr("Tilt range")
            sub: qsTr("The parallax as you move the mouse. Zero holds the view still.")
            available: page.voyageLive && SettingsStore.boolValue("voyage_enabled", true)
            unavailableReason: page.voyageLive ? qsTr("The 3D sky is off")
                                               : qsTr("Pick Voyage above first")

            SetSlider {
                visible: page.voyageLive
                key: "voyage_tracking"
                width: 250
                tone: page.tone
                from: 0; to: 2.0; snap: 0.05; defaultValue: 0
                format: function (v) {
                    return v < 0.01 ? "Still" : Math.round(v * 100) + "%";
                }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Drift speed")
            available: page.voyageLive && SettingsStore.boolValue("voyage_enabled", true)
            unavailableReason: page.voyageLive ? qsTr("The 3D sky is off")
                                               : qsTr("Pick Voyage above first")
            SetSlider {
                visible: page.voyageLive
                key: "voyage_speed"
                width: 250
                tone: page.tone
                from: 0; to: 2.0; snap: 0.05; defaultValue: 1.0
                format: function (v) {
                    return v < 0.01 ? "Stopped" : Math.round(v * 100) + "%";
                }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Pause on battery")
            sub: qsTr("Stops the sky animating when you are unplugged, which is most of ")
                 + "what it costs"
            available: page.voyageLive && SettingsStore.boolValue("voyage_enabled", true)
            unavailableReason: page.voyageLive ? qsTr("The 3D sky is off")
                                               : qsTr("Pick Voyage above first")
            SetSwitch {
                visible: page.voyageLive
                key: "voyage_battery_pause"
                defaultValue: true
                tone: page.tone
            }
        }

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
        keys: ["sky_mode",
               "livewall_enabled", "livewall_strength",
               "starlight_enabled", "starlight_density",
               "starlight_shooting", "starlight_nebula",
               "voyage_enabled", "voyage_tracking",
               "voyage_speed", "voyage_battery_pause"]
    }
}
