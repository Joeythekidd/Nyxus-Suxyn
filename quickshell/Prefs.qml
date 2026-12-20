pragma Singleton
// Nyxus Suxyn — the shell's view of the user's settings.
//
// NYXUS Settings (the GTK control center) owns ~/.config/nyxus/settings.json
// and every setting there has real UI — nothing in this build is configured
// from a terminal. This singleton is the SHELL side of that contract: it
// watches the same file and re-reads it the moment Settings saves, so a
// toggle in the control center applies to the running shell instantly, no
// restart, no IPC.
//
// READ-ONLY by design: the settings app is the single writer. Never call
// writeAdapter() here — the adapter only declares the keys the shell cares
// about, and writing back would strip every other section's settings.
//
// Defaults below are the shipped experience for a fresh HOME where the file
// (or a key) does not exist yet.
import Quickshell
import Quickshell.Io
import "SettingsSchema.js" as Schema
import QtQuick

Singleton {
    id: prefs

    // ── living paint (Swirl.qml; Settings → Appearance → Living paint) ──
    readonly property bool swirlEnabled: adapter.swirl_enabled
    // RETIRED (T-0038). This used to read NYXUS_ARCADE from the environment and take the bar, Start, the side panel
    // and the widgets off every screen. The arcade session is gone (T-0037), so a stray variable could only leave a
    // desktop with no chrome and nothing in its place. It is a constant now, and the environment is not read.
    // It stays as a name because windows still bind `!Prefs.arcadeMode` (Bar, Launcher, SidePanel, Station, Widgets,
    // MediaCrest, PullGlance, shell): when the last of those is gone, this line goes too.
    readonly property bool arcadeMode: false
    readonly property real swirlIntensity: adapter.swirl_intensity
    readonly property bool swirlMusic: adapter.swirl_music
    // TRK-3711 · the bar's music visualiser. Its OWN key, on the owner's
    // ruling of 2026-09-01 ("yes it will need its own setting") after he saw
    // it riding `swirl_music`.
    //
    // ⚠ IT IS NOT INDEPENDENT OF `swirlMusic`, AND THE PAGE SAYS SO. The
    // spectrum arrives on `nyxus-beat-engine`'s frames, and `Beat.enabled`
    // — which starts that engine at all — is `swirlMusic`. So FOLLOW MUSIC
    // off means no engine, no frames, no spectrum, whatever this key says.
    // This key decides whether the BAR TURNS OVER; that one decides whether
    // the machine is listening. Two questions, two keys, one of them a
    // parent — which is why the control is drawn under FOLLOW MUSIC and
    // reads as unavailable when it is off, rather than lying about what it
    // controls.
    readonly property bool barSpectrum: adapter.bar_spectrum
    // TRK-3812 · SYNCED LYRICS, and the ONLY thing in this shell that can put
    // a request on the wire on its own. The name says NETWORK on purpose:
    // what the owner consents to when he flips it is that the artist, the
    // title and the length of whatever is playing are sent to lrclib.net.
    // Nothing else — no album, no identity, no history.
    //
    // ⛔ SHIPS FALSE, and the default is the consent. `nyxus-lyrics` reads
    // this same key for itself before it opens a socket, so a shell bug
    // cannot make a request the owner did not ask for.
    readonly property bool lyricsOnline: adapter.lyrics_online === true

    // TRK-3817 · the tape. See the adapter block below for why armed-ness is
    // deliberately NOT one of these.
    readonly property string tapeFormat:
        adapter.tape_format === "mp3" ? "mp3" : "flac"
    readonly property string tapeSource:
        adapter.tape_source === "output" ? "output" : "player"
    readonly property int tapeMinSeconds:
        Math.max(5, Math.min(600, adapter.tape_min_seconds))
    // Owner 2026-08-20: one dye (ice + wallpaper purple). Leftover
    // rose|magma|violet in settings.json must not keep a retired ramp on
    // screen. The JSON key still exists so old files parse; the shell
    // always wears glacier. Motion: "ambient" or "interactive". Off is
    // swirl_enabled, the master switch.
    readonly property string swirlLayer: "glacier"
    // Preview-only dye for the living paint. Not a fifth paintLayers entry.
    // glacier = house. wine / violet = look at the bar, then put it back.
    readonly property string swirlPreview: {
        var k = adapter.swirl_preview;
        if (k === "rose" || k === "magma" || k === "violet" || k === "wine")
            return k;
        return "glacier";
    }
    readonly property string swirlMotion: adapter.swirl_motion
    // Two complete looks, like light/dark. ice = house (glacier paint,
    // plum widget rims). magma = ember paint and ember widget rims.
    // NYXUS/ALIEN still owns mark, lock, sounds.
    //
    // TRK-4231 · NYXUS_LOOK is the GREETER lane and nothing else sets it.
    // The greeter is the same shell as the desktop (install-greeter.sh stages
    // quickshell/ + quickshell/greeter/), so it resolves the look through this
    // property -- but it runs as the `greeter` user, whose HOME is
    // /var/lib/greetd. The FileView below therefore pointed at a settings.json
    // that has never existed on any machine, `look_set` fell to its "ice"
    // default, and `Theme.lookMagma` was false for the entire life of the
    // process. The whole MAGMA greeter lane (GreeterChrome's ember arms,
    // Greeter's `suxyn-magma-world` wall, the TRK-4199 photo suppression) was
    // unreachable code: switch the desktop to MAGMA and the login screen still
    // came up ICE, which is the one thing a two-look build must not do.
    //
    // nyxus-greeter resolves the real look before exec'ing quickshell and
    // exports it here. Only "ice"/"magma" are honoured -- anything else falls
    // through to the stored preference, so a stray value cannot pin the look.
    // On the desktop the variable is unset and this reads exactly as before.
    readonly property string lookSet: {
        const forced = Quickshell.env("NYXUS_LOOK");
        if (forced === "magma" || forced === "ice") return forced;
        return adapter.look_set === "magma" ? "magma" : "ice";
    }

    // Window rims live in Hyprland, not Theme. Push the active layer there
    // so MAGMA does not leave ice/plum compositor chrome.
    //
    // TRK-4195. Owner: "add both of these looks system wide for this theme".
    // This function is the ONLY place in the build where a look escapes QML --
    // it is what paints Hyprland's window borders, GTK's accent and the icon
    // theme name, so every app on the machine picks the look up from here and
    // nowhere else.
    // Its MAGMA arm had drifted: it was still writing the retired gold
    // `#f7a83b` border and a `#ff7847` GTK accent, so a themed GTK app and a
    // themed Quickshell panel sitting side by side were two different oranges.
    // Both arms now carry the spec's own values -- Active Flow #ff4500 with
    // #ffa500, Cooling Rock #4a2318 on the inactive rim, Base Crust #0d0b0a
    // as the window ground. The three extra @define-colors are new: without
    // window/view/headerbar GTK apps kept a light-ish chrome under a dark
    // accent, which is the "Panel Inversion" rule broken in someone else's
    // toolkit. TRK-4211 found the same arm only wrote gtk-4.0, so GTK3 apps
    // kept the ICE accent in both looks; both gtk-3.0 and gtk-4.0 now receive
    // a generated `look-override.css`. GTK3 cannot parse libadwaita's `:root`
    // variables, so its payload is the same @define-color set without that
    // GTK4-only prelude.
    //
    // TRK-4212 · a second full 197-SVG icon set would be guesswork and churn.
    // MAGMA instead gets a look-named overlay theme that inherits NYXUS-Dark
    // and overrides the first-party Nyxus app icons with existing ember/crust
    // tokens. Setting `gtk-icon-theme-name` to NYXUS-Magma is therefore a real
    // visible change without pretending the whole inherited Papirus/Adwaita
    // world has been redrawn.
    //
    // ⚠ The ICE colours and border values are deliberately untouched.
    //
    // 2026-11-19 · Qt follows too. `nyxus-qt-look "$6"` (~/.local/bin) points
    // qt5ct/qt6ct at colors/nyxus-magma.conf + qss/nyxus-magma.qss under MAGMA
    // and back to nyxus-galaxy under ICE; before this Qt apps stayed ICE in both.
    //
    // 2026-12-06 · ROSE (decision #97). With `material_rose` on, GTK's accent, the icon theme and Qt/KDE follow the rose;
    // off = the ICE arm exactly as it was. Window borders stay glacier and $6 (the login screen's look) stays "ice":
    // only $9 says rose. Each rose part is used only if it is installed: no NYXUS-Rose icons = NYXUS-Dark, a
    // nyxus-qt-look without a rose arm (it exits 2) = ice.
    //
    // 2026-12-18 · BLACK FROM THE GLASS reaches GTK and the window edge (P1-T1). The shell's default look has been
    // black from the glass since 12-11 (Theme.mxBleed: theme_master + theme_bleed, not high contrast), but this
    // function never learned it: with the defaults it wrote the ROSE accent (pink #FFA6D0 on violet-navy #100b26,
    // a purple selection) into both look-override.css files, and a steel-blue window edge, so a GTK app opened
    // beside the shell wore a different system. `glass` below is the same condition as Theme.mxBleed (Theme reads
    // Prefs, so it is spelled out here and tests/test_p1t1_glass_palette.py holds the two together), and under it:
    //   · GTK's accent is the look's one light, white; what carries it (a suggested button, a switch that is on)
    //     is Jet with the look's words on it; a selection is the plum label tone, low (white at part strength
    //     reads grey: Theme.swaLow says the same). Every value is a Theme.swa* token, named in the test.
    //   · the window edge is what BorderPulse draws at rest under this look (the one light at the lit corner
    //     fading into Onyx; an unfocused window ends in Onyx), so the edge is right before BorderPulse's first
    //     write and when it is switched off.
    // Icons, Qt and the login screen are not touched by this arm: $3, $6 and $9 are what they were.
    // theme_bleed or theme_master off, or high contrast on = the rose / ICE arms exactly as before. MAGMA is first.
    function applyHyprLook() {
        // NYXUS_LOOK_OFF=1: a helper process that only borrows the Theme (the polkit agent) must not repaint
        // window borders, GTK, icons or Qt; the main shell never sets it (polkit-reapply 12-13)
        if (Quickshell.env("NYXUS_LOOK_OFF") === "1") return;
        const magma = prefs.lookSet === "magma";
        const rose = !magma && prefs.materialRose;
        const glass = !magma && prefs.themeMaster && prefs.themeBleed && !prefs.highContrast;
        const glassGtk3Css = "@define-color accent_color #FFFFFF;\n@define-color accent_bg_color #0E0C11;\n@define-color accent_fg_color #F3EEF2;\n@define-color theme_selected_bg_color rgba(185, 162, 182, 0.22);";
        const glassGtk4Css = ":root { --accent-color: #FFFFFF; --accent-bg-color: #0E0C11; --accent-fg-color: #F3EEF2; }\n" + glassGtk3Css;
        const glassEdge = "rgba(ffffffc2) rgba(7b2491ff) rgba(7b2491ff) rgba(4c0c5cff) 45deg";      // P1-T7: the glint, then velvet plum (BorderPulse writes the same)
        const glassEdgeOff = "rgba(0504078c) rgba(05040754) 135deg";
        const roseGtk3Css = "@define-color accent_color #FFA6D0;\n@define-color accent_bg_color #100b26;\n@define-color theme_selected_bg_color rgba(155, 77, 255, 0.42);";
        const roseGtk4Css = ":root { --accent-color: #FFA6D0; --accent-fg-color: #ffffff; }\n" + roseGtk3Css;
        const magmaGtk3Css = "@define-color accent_color #ff4500;\n@define-color accent_bg_color #0d0b0a;\n@define-color theme_selected_bg_color #4a2318;\n@define-color window_bg_color #0d0b0a;\n@define-color view_bg_color #1a1513;\n@define-color headerbar_bg_color #1a1513;";
        const iceGtk3Css = "@define-color accent_color #7fe8ff;\n@define-color accent_bg_color #040b0e;\n@define-color theme_selected_bg_color #274b7a;";
        const magmaGtk4Css = ":root { --accent-color: #ff4500; --accent-fg-color: #0d0b0a; }\n" + magmaGtk3Css;
        const iceGtk4Css = ":root { --accent-color: #7fe8ff; --accent-fg-color: #020506; }\n" + iceGtk3Css;
        const applyScript = "gtk3_css=\"$1\"; gtk4_css=\"$2\"; icon=\"$3\"; active=\"$4\"; inactive=\"$5\"; if [ \"$9\" = rose ] && [ ! -f \"$HOME/.local/share/icons/$icon/index.theme\" ] && [ ! -f \"/usr/share/icons/$icon/index.theme\" ]; then icon=NYXUS-Dark; fi; if [ \"$7\" = lua ]; then hyprctl eval \"$8\" >/dev/null 2>&1 || true; else hyprctl keyword general:col.active_border \"$active\" >/dev/null 2>&1 || true; hyprctl keyword general:col.inactive_border \"$inactive\" >/dev/null 2>&1 || true; fi; for gtk in gtk-3.0 gtk-4.0; do dir=\"$HOME/.config/$gtk\"; settings=\"$dir/settings.ini\"; mkdir -p \"$dir\"; if [ \"$gtk\" = gtk-3.0 ]; then css=\"$gtk3_css\"; else css=\"$gtk4_css\"; fi; printf '%s\\n' \"$css\" > \"$dir/look-override.css\"; if [ -f \"$settings\" ]; then awk -v icon=\"$icon\" 'BEGIN{done=0; seen=0} /^\\[Settings\\]$/{seen=1; in_s=1} /^\\[.*\\]$/{if ($0 != \"[Settings]\") in_s=0} in_s && /^gtk-icon-theme-name=/{if (!done) { print \"gtk-icon-theme-name=\" icon; done=1 } next} {print} END{if (!seen) print \"[Settings]\"; if (!done) print \"gtk-icon-theme-name=\" icon}' \"$settings\" > \"$settings.nyxus.$$\" && mv \"$settings.nyxus.$$\" \"$settings\"; else printf '[Settings]\\ngtk-icon-theme-name=%s\\n' \"$icon\" > \"$settings\"; fi; done; command -v gsettings >/dev/null 2>&1 && gsettings set org.gnome.desktop.interface icon-theme \"$icon\" 2>/dev/null || true; command -v nyxus-publish-look >/dev/null 2>&1 && nyxus-publish-look \"$6\" || true; command -v nyxus-qt-look >/dev/null 2>&1 && { nyxus-qt-look \"$9\" 2>/dev/null || nyxus-qt-look \"$6\"; } || true";
        hyprLook.command = [
            "sh", "-c",
            applyScript,
            "sh",
            magma ? magmaGtk3Css : glass ? glassGtk3Css : rose ? roseGtk3Css : iceGtk3Css,
            magma ? magmaGtk4Css : glass ? glassGtk4Css : rose ? roseGtk4Css : iceGtk4Css,
            magma ? "NYXUS-Magma" : rose ? "NYXUS-Rose" : "NYXUS-Dark",
            magma ? "rgba(ff4500ff) rgba(ffa500ff) 45deg" : glass ? glassEdge : "rgba(4f7fa6a6)",
            magma ? "rgba(4a2318a6)" : glass ? glassEdgeOff : "rgba(4f7fa673)",
            // $6 — TRK-4231. This function is already documented above as the
            // ONLY place a look escapes QML, so it is also where the GREETER
            // has to be told. Publishing here (rather than at logout) means the
            // login screen is correct even if the machine loses power with the
            // session still up.
            magma ? "magma" : "ice",
            // $7/$8 — Hyprland 0.57 has no `keyword`: on the Lua session the two
            // border colours go in as one `hyprctl eval` (HyprCompat.qml).
            HyprCompat.lua ? "lua" : "keyword",
            HyprCompat.configLua({
                "general.col.active_border": magma ? "rgba(ff4500ff) rgba(ffa500ff) 45deg" : glass ? glassEdge : "rgba(4f7fa6a6)",
                "general.col.inactive_border": magma ? "rgba(4a2318a6)" : glass ? glassEdgeOff : "rgba(4f7fa673)"
            }),
            // $9 — what GTK icons and Qt/KDE wear: rose is a material over ICE, not a look of its own
            magma ? "magma" : rose ? "rose" : "ice"
        ];
        hyprLook.running = false;
        hyprLook.running = true;
    }
    // proc-isolation (2026-12-05): the lock screen's own Quickshell instance (lock-shell.qml,
    // NYXUS_SHELL_ROLE=lock) loads Prefs too. Applying the look is the MAIN shell's job; the lock
    // instance re-running it at every start (and every restart after a crash) would rewrite the
    // GTK/Qt files and re-send the border colours to Hyprland for nothing.
    readonly property bool lookWriter: Quickshell.env("NYXUS_SHELL_ROLE") !== "lock"
    onLookSetChanged: if (prefs.lookWriter) prefs.applyHyprLook()
    onMaterialRoseChanged: if (prefs.lookWriter) prefs.applyHyprLook()
    // the three switches black from the glass hangs on (its one-step undo, and high contrast, which turns it off)
    onThemeMasterChanged: if (prefs.lookWriter) prefs.applyHyprLook()
    onThemeBleedChanged: if (prefs.lookWriter) prefs.applyHyprLook()
    onHighContrastChanged: if (prefs.lookWriter) prefs.applyHyprLook()
    Component.onCompleted: {
        prefs._shipped = prefs._noteDefaults(prefs._stored);      // the file is read later, never during construction
        if (prefs.lookWriter) prefs.applyHyprLook();
    }
    Process { id: hyprLook }

    // ── THE FROST (Frost.qml; Settings ▸ Windowing ▸ Unfocused windows) ──
    // Every window you are not looking at, blurred so its text cannot be read
    // while its shape stays legible — the owner's original ask, which
    // `nyxus-idle-glass.sh` answered with transparency instead. See
    // Frost.qml's header for why this cannot be a compositor setting and what
    // it costs.
    readonly property bool frostEnabled: adapter.frost_enabled
    // The pane's own tint over the blur, 0..1. Clamped rather than coerced
    // through the schema for the reason `lockEarthSize` gives: a schema rule
    // means bumping TABLE.current, and a hand-edited settings.json must not be
    // able to put a black sheet over every unfocused window.
    readonly property real frostStrength:
        Math.max(0, Math.min(1, adapter.frost_strength))

    // ── the control paint (SwirlChip.qml; Settings → Appearance) ────────
    // `swirlControls` scopes the paint inside toggles, switches and buttons
    // ONLY. The bar, the seam and the power menu never read it — turning it
    // off must not take the horizon with it, which is the whole point of
    // having a second switch rather than making people choose.
    readonly property bool swirlControls: adapter.swirl_controls
    // Motion scale for that paint, coerced because a hand-edited settings.json
    // must not be able to stop the field dead or launch it. 0 would freeze a
    // control mid-fold and read as the frozen-frame defect TRK-2989 was; the
    // ceiling is the bar's own rate, above which a chip is faster than the
    // surface it is quoting.
    readonly property real swirlControlSpeed:
        Schema.coerce("swirl_control_speed", adapter.swirl_control_speed)

    // Pointer trail (Overlay dots, not a veil). Retired for users
    // (TRK-3070): Settings and the wizard no longer offer it; default
    // stays false so shell.qml's Variants model stays empty. Do not
    // rename this key — PointerTrail.qml still reads it.
    // "match" follows the one dye. Retired layer names coerce to match.
    readonly property bool pointerTrailEnabled: adapter.pointer_trail_enabled
    readonly property string pointerTrailLayer: Schema.coerce("pointer_trail_layer", adapter.pointer_trail_layer)

    // Now-playing card that sits on the bar (MediaCrest.qml). Not Bar.qml.
    readonly property bool mediaBarPop: adapter.media_bar_pop

    // ── THE BAR'S LIVE STAGE (T-0030, owner-approved 2026-12-18) ────────────
    // Settings > Notifications > "Show live alerts in bottom bar" (key `bar_live_stage`, on unless switched
    // off). ON: a volume, brightness or key change, and an everyday notification, show in the middle of the
    // bottom bar where NOW PLAYING sits, then give the place back. OFF: the floating cards, exactly as before.
    //
    // The switch itself is read by the Bar (Bar.liveStageOn, through SettingsStore like every toast_* key):
    // this file must not name SettingsStore (store -> Theme -> Prefs would be a ring). What lives here is the
    // one thing the OSD, the toasts and the bars have to share: which bars can take an alert right now.
    //
    // The screens whose bar has the switch on, can be SEEN and is the one being looked at (not a television,
    // nothing fullscreen over it, the focused screen). Each Bar reports its own. Never saved.
    property var _stageScreens: ({})
    function stageSet(name, on) {
        const k = String(name || "");
        if (k === "" || (prefs._stageScreens[k] === true) === !!on)
            return;
        const next = {};
        for (const s in prefs._stageScreens)
            if (s !== k) next[s] = true;
        if (on) next[k] = true;
        prefs._stageScreens = next;
    }
    // The one question the OSD and the toasts ask before they open a card.
    readonly property bool stageLive: Object.keys(prefs._stageScreens).length > 0
    // What goes on the stage. Sent INSTEAD of opening a card; every Bar listens.
    //   stageOsd:  `level` 0..1 draws the level hairline; below 0 means the reading is words only.
    //   stageNote: an everyday notification (no buttons, not urgent).
    //   stageNoteGone: it turned out to be urgent, so it is a card now and leaves the bar.
    //   stageNoteTapped: the bar was clicked while that notification was on it.
    signal stageOsd(string label, string text, real level)
    signal stageNote(string app, string title, string body)
    signal stageNoteGone(string title)
    signal stageNoteTapped(string app, string title)
    // The URGENT notification that is waiting for its answer (T-0043, owner-approved 2026-12-18), or null.
    // A state, not an event: Toasts sets it while that notification's card is up and clears it when the
    // card is answered or closed; a Bar that comes into view meanwhile (fullscreen left) still finds it.
    // { id, app, title, body }: `id` is new for every urgent notification. Never saved.
    property var stageAlarm: null

    // ── interface sounds (TRK-3005 / TRK-1087) ──────────────────────────
    // Sys.playSound only. Hyprland `nyxus-sound login` does not read these.
    // UI fader is a second multiplier on the helper (--ui-gain), never the
    // PipeWire sink, so a YouTube tab stays loud when clicks sit at 40%.
    readonly property bool uiSounds: adapter.ui_sounds !== false
    readonly property real uiSoundVolume: {
        var v = adapter.ui_sound_volume;
        if (typeof v !== "number" || v !== v)
            return 0.40;
        return Math.max(0, Math.min(1, v));
    }
    // TRK-1087 — per-event mute. Off means Sys.playSound returns.
    // Unlock shares lock. Hyprland `nyxus-sound lock|unlock` is unchanged.
    readonly property bool uiSoundPress: adapter.ui_sound_press !== false
    readonly property bool uiSoundNotify: adapter.ui_sound_notify !== false
    readonly property bool uiSoundKnock: adapter.ui_sound_knock !== false
    readonly property bool uiSoundLock: adapter.ui_sound_lock !== false

    // ── WHERE THE OSD SITS (TRK-4133; Settings ▸ Notifications) ──────────
    // Owner, 2026-09-14: "instead of that popping up dead center could we
    // make it show at one of the far edges to the left or right on the
    // screen so its not dead center and so its not like any other system".
    //
    // Osd.qml used to carry a header line reading "like Windows, centred".
    // That was the goal in 2026-08 and it is not the goal now — centre is
    // the one placement every other desktop already uses, and it lands the
    // card straight over whatever you are looking at.
    //
    // Three positions. Centre is kept because removing a placement someone
    // may have got used to is not an improvement, but it is no longer the
    // default.
    readonly property string osdPosition: {
        const v = adapter.osd_position;
        return (v === "left" || v === "right" || v === "center") ? v : "right";
    }

    // ── THE ROOMS (TRK-1700..1703; Settings ▸ System ▸ Rooms) ──
    // Off = Rooms.qml answers the binds with "off" and nyxus-house reads the
    // same key, so the keys do nothing and no surface is built at all.
    readonly property bool stationEnabled: adapter.station_enabled
    readonly property bool stationPlate: adapter.station_plate
    // the little map: "off" never shows it, "auto" shows it as you move and
    // fades it, "pinned" leaves it up. Anything else reads as "auto".
    readonly property string stationMap: (["off", "auto", "pinned"].indexOf(adapter.station_map) >= 0)
                                         ? adapter.station_map : "auto"
    readonly property string stationMapCorner: (["bottom-right", "bottom-left", "top-right", "top-left"]
                                                .indexOf(adapter.station_map_corner) >= 0)
                                               ? adapter.station_map_corner : "bottom-right"
    // how long the map stays up after you stop moving, in ms (600..8000)
    readonly property int stationMapFade: Math.max(600, Math.min(8000, adapter.station_map_fade))

    // ── THE EARTH ON THE LOCK (owner ask, 2026-08-23) ────────────────────
    // Coerced HERE rather than in SettingsSchema.js on purpose: a schema
    // migration means bumping `TABLE.current`, and several lanes are in this
    // tree at once — two of them bumping the same integer is a merge conflict
    // in the one file that decides how everybody's settings are read. Inline
    // coercion is still an accepted pattern (see stationMap above) and it
    // needs no version at all.
    //
    // Every one of these is defensive because settings.json is a plain text
    // file a person can hand-edit: a bad `side` must not blank the lock, and a
    // hand-typed size must not put the planet through the password field.
    readonly property bool lockEarthOn: adapter.lock_earth_on
    // The ceiling is 0.95, down from 1.60. At 1.30 the globe is 1404 px across
    // on a 1080 px panel and gets cut off top and bottom — the owner:
    // "it gets cut out of the background its so big". Clamping rather than
    // migrating means a settings.json still holding 1.30 is simply pulled back
    // into range on read, with no schema version to bump.
    // ⚠ SNAPPED, not merely clamped, and the two are not the same thing.
    // Clamping alone pulled a stale 1.30 to 0.95 here while the settings page
    // snapped the same value to its nearest OFFERED size, 0.90 — so the page
    // would show one size selected and the lock would quietly draw another.
    // That is the same defect as the on/off defaults disagreeing, which cost
    // the owner two trips to his lock screen. One rule, in both places: the
    // value in force is always one of the three you can pick.
    readonly property real lockEarthSize: {
        const raw = Math.max(0.30, Math.min(0.95, adapter.lock_earth_size));
        const opts = [0.55, 0.72, 0.90];
        let best = opts[0];
        for (let i = 1; i < opts.length; i++)
            if (Math.abs(opts[i] - raw) < Math.abs(best - raw)) best = opts[i];
        return best;
    }
    readonly property string lockEarthSide: (["left", "centre", "right"]
                                             .indexOf(adapter.lock_earth_side) >= 0)
                                            ? adapter.lock_earth_side : "left"
    // The three sides as a fraction across the screen. `Lock.qml` moves the
    // clock and login to the opposite side from this, so they can never land
    // on top of the planet.
    readonly property real lockEarthCentreX: lockEarthSide === "centre" ? 0.50
                                           : lockEarthSide === "right"  ? 0.70 : 0.30
    readonly property bool lockEarthBolts: adapter.lock_earth_bolts

    // Three scenes. "ocular" arrived 2026-09-05 as an ADDITION — the owner's
    // ruling was "get both over to it and make sure the earth is saved as well
    // i diont want it delterd", and a third enum value is how the second half
    // of that is kept structurally rather than by anyone's memory: choosing the
    // constellation does not disable, hide or degrade the Earth, it simply
    // does not draw it, and "earthrise" is still one tap away in Settings.
    // ⚠ Anything added here must also be added to SetPageScreenlock's options,
    // or the setting can hold a value the UI cannot show or undo.
    // ⚠ TRK-3744 — THE UNSET SCENE IS THEME-DEPENDENT, AND IT HAS TO BE
    // COMPUTED HERE, NOT DECLARED ON THE ADAPTER.
    //
    // `lock_scene` is the one key whose "unset" answer is not a constant: on
    // the alien mark the lock opens on the Ocular, on NYXUS it opens on the
    // orbit view the owner kept ("i dont like it like that just put it back to
    // how it was" — earthrise is a pick, never the default). A JsonAdapter
    // property cannot express that, so the adapter's default is `""` — a value
    // deliberately OUTSIDE the accepted set — and the else branch below is what
    // answers for an absent key.
    //
    // Until 2026-09-06 the adapter default was `"sky"`, which IS an accepted
    // value, so this else branch could never run for a fresh install and the
    // theme rule was dead code. `SetPageScreenlock.qml` computed the theme rule
    // anyway, so on the alien mark the page showed "The Ocular" selected while
    // the lock actually drew the orbit view — the page and the shell in two
    // different states, with no error anywhere. `tests/test_t0049_d3_static.py`
    // fails on exactly that shape: a computed default on one side and an
    // already-accepted adapter default on the other. (F-D3-06, T-0049: this
    // sentence used to name "check 7" of a settings-wiring script that is
    // not in the tree, so nothing held the rule and a page default drifted
    // from the adapter's: the Accent row, F-D3-01.)
    //
    // Keep this expression and SetPageScreenlock's `sceneFallback` answering
    // the same set. The gate compares them; do not rely on this sentence.
    readonly property string lockScene: (["sky", "earthrise", "ocular"]
                                         .indexOf(adapter.lock_scene) >= 0)
                                        ? adapter.lock_scene
                                        : (markTheme === "alien" ? "ocular"
                                                                 : "sky")

    // ── THE THEME ────────────────────────────────────────────────────────
    // Both themes ship in one build; NYXUS is the default, so an unset key and
    // a settings file written before this existed both land on the neutral
    // build. Validated inline the way lockScene is.
    readonly property string markTheme: (["nyxus", "alien"]
                                         .indexOf(adapter.mark_theme) >= 0)
                                        ? adapter.mark_theme : "nyxus"

    // ── THE CHAMFER ──────────────────────────────────────────────────────
    // Cut corners instead of round, in px along each edge. 0 IS THE SHIPPED
    // LOOK AND THE DEFAULT. Panels are cut, controls stay round. Clamped
    // rather than trusted; the shaders clamp to the half-extent as well.
    readonly property int panelChamfer:
        Math.max(0, Math.min(32, adapter.panel_chamfer))
    readonly property bool lockMoonOn: adapter.lock_moon_on
    readonly property real lockMoonScale: Math.max(0.5, Math.min(2.0, adapter.lock_moon_scale))

    // WIP-700 — does the paint say anything about the MACHINE? Warmer as the
    // load average climbs, back to the layer's own colour at rest, and one
    // slow swell when a Hemera scan finishes. `PaintMood.qml` owns the
    // behaviour and its header owns the reasoning.
    //
    // Default TRUE, against this repo's usual "a feature that costs cycles
    // forever ships switched off" instinct (WIP-132), and the exception is
    // argued rather than assumed: WIP-132's rule is about COST, and the cost
    // here is one 30-second read of `/proc/loadavg` — no subprocess, no
    // wake-up of its own, and only while a paint surface is already mapped
    // and stepping its solver. It is also the owner's own headline ask, and
    // a headline feature that ships off is a feature nobody sees.
    //
    // OFF MEANS OFF: with this false, `PaintMood` runs no timer, holds no
    // file watch, and hands back `Theme.paintRamp` unchanged — the paint is
    // exactly what it was before the behaviour existed. Gate 13q37 proves
    // that by running the real singleton with the key false.
    readonly property bool swirlReactive: adapter.swirl_reactive

    // ── WIP-880 · which MATERIAL the paint is made of ────────────────────
    // Owner pick, 2026-08-18, off the thirteen-treatment variety pass
    // (docs/BRIEF_AGENT_PB_2026-08-17.md): *"black shadow to me is the
    // closest to what i already have in the look but with it being black …
    // if it were dark a little better … plus i have to see it live on my bar
    // to really see what it looks like, it may be different."*
    //
    // That last clause is why this is a KEY and not a repaint. He has picked
    // a treatment; he has NOT retired the one he has, and the standing veto
    // is *"SWIRLS DONT GET TOUCHED THEY ALWAYS STAY."* So the default below
    // is the paint that shipped yesterday, unchanged for every account, and
    // the black is one string away in either direction.
    //
    //   "paint"            the living paint, today's shipped material  ← default
    //   "shadow"           black shadow, glow 12 — a step darker than rendered
    //   "shadow-dim"       glow  9 — ≈ the study's "dim glow", verdict BLACK
    //   "shadow-darkest"   glow  6
    //   "shadow-rendered"  glow 15 — ≈ the artifact specimen he chose, kept
    //                      reachable so the darker steps have an anchor
    //
    // The glow numbers are BELOW the study's by design, not by transcription
    // error: the shader reads the dye field's mean where the study used its
    // median, which under-occludes by a measured 1.17×. `Swirl.qml` carries
    // the whole derivation and the predicted level for every rung.
    //
    // `Swirl.qml` is the authority on what each string means and falls back
    // to the shipped paint on anything it does not recognise — a typo dims
    // nothing and breaks nothing, it just leaves the bar as it was.
    //
    // Settings ▸ Appearance ▸ Living paint writes this (WIP-881).
    // paint | shadow | shadow-dim | shadow-darkest. Default paint.
    readonly property string swirlMode: adapter.swirl_mode
    // The bottom bar's swirls and the air above them (BarSeam.qml § THE
    // OPEN TOP). off | open | fog. Default off = the bar exactly as it was;
    // BarSeam treats any string it does not know as off.
    readonly property string barSwirlAir: adapter.bar_swirl_air
    // Px over which the bar's plate fades out toward its top edge while the
    // swirls' top is open (BarSeam.qml § THE EDGE MELTS). 0 = the plate as
    // it always was. Has no effect while bar_swirl_air is off.
    readonly property int barEdgeMelt: adapter.bar_edge_melt
    // The colour of the fog when the bar IS the fog (bar_swirl_air: bar):
    // plum (the bar's own, the default) | glacier.
    readonly property string barFogTone: adapter.bar_fog_tone
    // Lightning behind the bar's fog on the beat, while music plays.
    readonly property bool barFogLightning: adapter.bar_fog_lightning
    // What colour each strike is: "moon" (one pale light) · "look" (the
    // look's own colours, a different one on each beat of the bar) ·
    // "wide" (round the whole colour wheel).
    readonly property string barFogBoltColors: adapter.bar_fog_bolt_colors
    // The music view's notes, words and columns drawn INSIDE the fog bar
    // instead of over it (needs the host to hand them over: BarSeam.fogInlay).
    readonly property bool barFogInlay: adapter.bar_fog_inlay
    // Swirl speed of the living-fog bar (owner 2026-12-01: "slow the swirls down"); 1 = as designed
    readonly property real barVizStrength: Math.max(0.5, Math.min(2.0, adapter.bar_viz_strength > 0 ? Number(adapter.bar_viz_strength) : 1.35))
    readonly property real barVizSize: Math.max(0.8, Math.min(3.0, adapter.bar_viz_size > 0 ? Number(adapter.bar_viz_size) : 1.8))
    readonly property real barFogSpeed: Math.max(0.25, Math.min(1.5, Number(adapter.bar_fog_speed) || 1.0))
    // Q-002b (owner, decision #28): the bar fog holds still on its current frame after 5 min with no input
    // and no audible music (AwayWatch.away), and carries on from that frame the moment you are back. On by
    // default; Settings ▸ Appearance ▸ Living paint turns it off.
    readonly property bool barFogAwayPause: adapter.bar_fog_away_pause

    // p-1 (ship audit 12-10) · bar keys WITHOUT a Settings control, on purpose. They are read straight
    // from SettingsStore by the bar files and are hand-editable in settings.json:
    //   bar_five_layer, bar_inlay  "on"|"off"  the locked five-layer glass / inlay (design constants;
    //                              "off" exists only as a debugging bypass, never a user choice)
    //   bar_fog_tone   "alien"|"glacier"  content palette of the fog (brand art, not interface colour)
    //   bar_swirl_air  swirl flavour (BarSeam.qml, Prefs.barSwirlAir): tuning, not a preference
    //   bar_dissolve   px (0 = off, default 34): edge-dissolve depth, tuning
    //   bar_quiet      "quiet"|"always"|"music": the bar's auto-hide behaviour (Bar.qml) — the only one
    //                  that is a real preference; candidate for a control with a mockup (head's call)
    // `bar_sigil` is UNUSED: nothing reads it any more (the sigil is gone from the bar, wordmark is
    // Start). The key is left in place so existing settings.json files stay valid (no schema change).

    // ── starlight (Starlight.qml; the RR headliner — WIP-204) ──────────
    readonly property bool starlightEnabled: adapter.starlight_enabled
    readonly property real starlightDensity: adapter.starlight_density
    readonly property bool starlightShooting: adapter.starlight_shooting
    readonly property bool starlightNebula: adapter.starlight_nebula

    // ── companion (Companion.qml; the streetwear alien on the desktop) ──
    // OFF by default: a desktop pet is a taste, not a default, and the owner
    // turns it on from Settings. The 3D Godot build it replaces is in
    // companion-3d/ and is not wired to anything (see Companion.qml's header).
    readonly property bool companionEnabled: adapter.companion_enabled

    // ── clock (WIP-103; Settings → Time & Language) ────────────────────
    // The shell READS these. Settings writes them, per the single-writer rule
    // above — which is also why the clock surface offers "Time settings ›"
    // rather than a format switch of its own: two writers to one fact is the
    // drift WIP-108 exists to prevent, and it would cost the other sections
    // of settings.json on every save.
    readonly property bool clock24h: adapter.clock_24h
    readonly property bool clockShowSeconds: adapter.clock_seconds
    readonly property string clockTimeZone: adapter.clock_timezone

    // ── TRK-3728 · THE ONE TIME FORMAT, BECAUSE "h:mm" IS NOT 12-HOUR ──────
    //
    // Owner, after toggling it and watching nothing happen: "i cant even chage
    // the 24hr to 12hr format ... i dont see the time change to 12hr format or
    // seconds i did both and still nothing".
    //
    // The setting wrote correctly, Prefs read it correctly, and every clock
    // branched on it correctly. The BRANCH ITSELF was wrong. Nine sites wrote
    //
    //     Prefs.clock24h ? "HH:mm" : "h:mm"
    //
    // and Qt's `h` means 0-23 UNLESS an AM/PM marker appears in the same format
    // string. There is none, so both arms render a 24-hour clock and the only
    // thing the toggle ever changed was a leading zero. Measured with the same
    // Qt that draws these clocks (docs/proof/audit-0901/fmt-check.py):
    //
    //     23:28   HH:mm    -> 23:28
    //     23:28   h:mm     -> 23:28      <- the "12-hour" arm
    //     23:28   h:mm AP  -> 11:28 PM
    //     09:05   h:mm     -> 9:05       <- the entire observable difference
    //
    // It lives HERE and not in nine files for the reason CLAUDE.md gives: a
    // second copy of a rule is how the rules drift. This one had nine, and all
    // nine were wrong in the same way, which is what a copied rule buys you.
    // Anything that draws a wall-clock time reads `Prefs.timeFmt`.
    //
    // Not for durations or timestamps-in-logs: those want a fixed 24-hour
    // shape and must keep their own literal.
    readonly property string timeFmt: clock24h ? "HH:mm" : "h:mm AP"

    // The seconds form is spelled out rather than composed. Callers used to
    // build it as `timeFmt + ":ss"`, which was harmless while the 12-hour arm
    // was "h:mm" and becomes "h:mm AP:ss" the moment the arm is correct —
    // seconds stranded on the far side of the meridiem. The marker has to stay
    // last, so the two shapes are written out and neither is derived.
    readonly property string timeFmtSeconds: clock24h ? "HH:mm:ss" : "h:mm:ss AP"

    // The NUMERALS ONLY — no meridiem marker, ever. For the one kind of
    // surface that draws "PM" itself, as its own separate, smaller piece of
    // type: the desk clock chip (Widgets.qml `wClock`) sets the hour at
    // `tJumbo` 64 px and stacks the marker beside it at `tMicro` 9.
    //
    // ⚠ TRK-3907. That chip used to draw `timeFmt` at 64 px, which in the
    // 12-hour arm is "h:mm AP" — so it painted the marker twice, once three
    // rungs too large, and "11:28 PM" in 64 px Orbitron is ~360 px inside a
    // 276 px content box. The overrun is what put the stray "PM" and the
    // seconds on the wallpaper. A caller that wants the marker in the string
    // wants `timeFmt`; this exists so the other kind never has to strip it
    // with a local branch, which is the nine-copies defect one line up.
    //
    // WARNING: A FUNCTION, AND IT CANNOT BE A FORMAT STRING. The obvious
    // spelling is `clock24h ? "HH:mm" : "h:mm"` and it is WRONG -- measured
    // on the owner's desktop at 21:44, where it printed "21:44" beside a
    // small "PM". In Qt's date format, `h` means hour 0..23 UNLESS an AP/ap
    // marker also appears in the same string, in which case it means 1..12.
    // So deleting the marker silently re-points the hour token at the
    // 24-hour clock -- the one edit that looks like it only removes text.
    // Qt has no token for "12-hour hour, no marker", so the 12-hour arm is
    // arithmetic and the 24-hour arm stays a format string.
    function timeBare(d) {
        if (clock24h)
            return Qt.formatTime(d, "HH:mm");
        var h = d.getHours() % 12;
        if (h === 0)
            h = 12;
        var m = d.getMinutes();
        return h + ":" + (m < 10 ? "0" + m : m);
    }

    // ── desktop widgets (WIP-140 §4; Settings → Personalization
    // → Desktop widgets) ────────────────────────────────────────────────
    // Ease of Access (TRK-1220/1221; Settings > Ease of Access > Accessibility).
    // reduced_motion is the shell's motion gate. font_scale is the GTK Settings
    // > Accessibility key (0.85-1.40, one fact one spelling, WIP-108), held to
    // that range by the schema table, and Theme.qml now spends it on the shell's
    // own type ladder as well. high_contrast is both a libadwaita fact
    // (SetPageAccess writes gsettings) and a Theme override layer.
    readonly property bool reducedMotion: adapter.reduced_motion
    // ── graphics quality (other-machines-1212; Settings ▸ Display ▸ Graphics quality) ──
    // full | balanced | light: how often the moving parts are drawn, never what they look like (Theme § QUALITY
    // TIERS). `bin/nyxus-hwtier --first-boot` writes it once for a NEW account, from the graphics, processor and
    // memory it finds; nothing writes it on a computer already in use. Not set, or not one of the three = full,
    // which is the shell exactly as it was before the key existed.
    readonly property bool qualityTierSet: ["full", "balanced", "light"].indexOf(adapter.quality_tier) >= 0
    readonly property string qualityTier: qualityTierSet ? adapter.quality_tier : "full"
    readonly property real textScale: Schema.coerce("font_scale", adapter.font_scale)
    readonly property bool highContrast: adapter.high_contrast
    // reduced_transparency: the second accessibility switch the owner approved on 12-04 (decisions #43, "Reduce
    // motion + Reduce transparency as OPT-IN Settings > Accessibility switches, default look unchanged").
    // Reduce motion was already built (motionScale 0.0, 14 readers); this one never was. OFF by default, so
    // the shipped look does not move. ON, the glass fills go solid — the LAYERS stay, so the system still
    // looks like itself, it just stops showing what is behind it.
    readonly property bool reducedTransparency: adapter.reduced_transparency
    // theme-master-1211: the one light that carries every reading on the black widgets. Gold is the default; Cream is
    // the alternative (Settings > Appearance > Light). Anything else reads as gold.
    readonly property string lightTone: adapter.light_tone === "cream" ? "cream" : "gold"
    // theme-master-1211: the one flag behind the Theme Master look (Theme.mx). false = the widget column as it was before.
    readonly property bool themeMaster: adapter.theme_master
    // bleed-1211: "black from the glass" on the widget column (Theme.mxBleed), on top of the Theme Master. false = the
    // column exactly as the Theme Master drew it before this look (the one-step undo).
    readonly property bool themeBleed: adapter.theme_bleed
    // light-meaning-1212 (the owner 12-12 12:55 PM, "give meaning back to it"): under black from the glass three things get a
    // colour back (Theme.lm*): the ONE accent for on / chosen / playing, hot, and bad. false = white for all three, as before.
    readonly property bool lightMeaning: adapter.light_meaning
    // readable-dark-1212: lifted pictures, a finished OFF switch, Settings on the widget plum (Theme.rd*). false = as before.
    readonly property bool readableDark: adapter.readable_dark
    // the accent (Settings > Appearance > Accent): "ice" | "orchid" | "copper" | "white" (white = no accent). Anything else reads as white (readable-dark-1212, the owner 7:45 PM: the ice toggles did not go with the theme; white is the default).
    readonly property string accentTone: ["ice", "orchid", "copper", "white"].indexOf(adapter.accent_tone) >= 0 ? adapter.accent_tone : "white"
    // 12-11 (the owner: "not all solid, let our real glass show through in areas ... like worn out spots"): how worn the
    // black pools of the widget column are. 0 = solid (as before), 1 light, 2 medium, 3 heavy. Read live.
    readonly property int themeWear: adapter.theme_wear
    // 12-11 (the owner: "we should have built the black paint in glass"): the pools are BLACK GLASS (MbGlass: depth inside
    // the black, between Onyx and Jet). false = the flat pools as they were before, one step back.
    readonly property bool themeBlackGlass: adapter.theme_black_glass
    // richglass-1212 (the owner 12-12 "we will be switching it all to this"): the glass without its grey veil, dark rich plum.
    // false = the glass exactly as before, at once.
    readonly property bool glassRich: adapter.glass_rich
    readonly property bool glassTone: adapter.glass_tone
    readonly property bool glassWorn: adapter.glass_worn
    readonly property bool glassOneSurface: adapter.glass_one_surface
    readonly property string chosenMark: adapter.chosen_mark
    readonly property bool iconsWhite: adapter.icons_white
    // start-button-1212: what the bar's Start button carries. "mark" = the drawn mark in a square tile like the app tiles
    // (the owner 12-12: the word in a wide tile did not fit); "word" = the NYXUS wordmark tile as it was until 12-12.
    readonly property string barStart: adapter.bar_start === "word" ? "word" : "mark"
    // login-handoff-1212: hold the login picture over the desktop while it assembles, then fade once (LoginCurtain)
    readonly property bool loginCurtain: adapter.login_curtain
    // ROSE (decision #97): the rose-light material on the widget column + tray flyout (Theme.rose). Default ON;
    // false = the look before it, exactly.
    readonly property bool materialRose: adapter.material_rose

    // TRK-4210 · Settings ▸ Fonts had been telling GTK/Qt/fontconfig only.
    // Theme.qml still hardcoded Inter / JetBrains / 13 px, so the shell was the
    // most visible app that ignored the user's type choice. These are read-only
    // here for the same reason every other preference is: SettingsStore owns the
    // write, Theme owns the pixels, and Prefs only keeps the spelling singular.
    readonly property string uiFontFamily: {
        var v = String(adapter.ui_font_family || "").trim();
        return v !== "" ? v : "Inter";
    }
    readonly property string uiFontMono: {
        var v = String(adapter.ui_font_mono || "").trim();
        return v !== "" ? v : "JetBrainsMono Nerd Font";
    }
    readonly property int uiFontSize: {
        var v = Number(adapter.ui_font_size);
        if (v !== v)
            v = 11;
        return Math.max(8, Math.min(20, Math.round(v)));
    }

    // Master on. TRK-2994: Clock / Vitals / Sticky / Calendar / Weather
    // ship ON so a fresh boot shows the WIP-140 five. Now Playing is the
    // optional sixth and ships OFF — Widgets.qml also hides it with no
    // MPRIS, but an OFF default keeps the count at five, not six empty.
    // Settings owns the writes; the shell reads.
    readonly property bool widgetsEnabled: adapter.widgets_enabled
    // ── THE TOGGLE THAT DID NOT SUBSCRIBE ─────────────── TRK-4130 ──
    // Audit 2026-09-14. This was a bracket lookup, `adapter["widget_" +
    // slug]`, sitting two lines above the comment that explains why a
    // bracket lookup is wrong — the fix was made for _x, _y and _placed
    // and the on/off switch itself was left behind.
    //
    // The consequence is worse here than it was for position. Widgets.qml
    // binds `visible: widgetsEnabled && widgetOn(slug) && !arcadeMode`.
    // A non-subscribing read means the binding never re-evaluated when the
    // key changed, so toggling a widget in Settings wrote the file and
    // nothing appeared or disappeared. It looked like the switch was dead.
    // It was not — the switch worked and the view was not listening.
    //
    // It seemed to work whenever something ELSE in the same binding
    // changed and dragged a re-evaluation along with it, which is exactly
    // the kind of intermittent that makes a bug hard to pin down.
    function widgetOn(slug) {
        if (slug === "clock")      return adapter.widget_clock === true;
        if (slug === "vitals")     return adapter.widget_vitals === true;
        if (slug === "sticky")     return adapter.widget_sticky === true;
        if (slug === "calendar")   return adapter.widget_calendar === true;
        if (slug === "weather")    return adapter.widget_weather === true;
        if (slug === "nowplaying") return adapter.widget_nowplaying === true;
        return adapter["widget_" + slug] === true;
    }
    // ── WIDGET STYLE (2026-11-20 · widget-themes-20261120.html) ─────────
    // One of six faces for the desktop widgets. "classic" is the shipped
    // chips exactly as they were; the other five are the approved theme
    // families, each a set of views in faces/<style>/<slug>.qml. ORRERY is
    // the default for a fresh install; a settings.json that already carries
    // `widget_style` keeps whatever it says. Per-widget overrides are
    // `widget_style_<slug>`, where "" means "follow the style". Named reads,
    // never a bracket lookup, for the TRK-4130 reason documented above
    // widgetOn(): a bracket read does not subscribe.
    readonly property var widgetStyles: ["classic", "reactor", "deck", "cryo", "orrery", "monolith", "instrument"]
    function _styleOk(v) { return widgetStyles.indexOf(v) >= 0; }
    readonly property string widgetStyle: _styleOk(adapter.widget_style) ? adapter.widget_style : "classic"
    function widgetStyleOverride(slug) {
        var v = "";
        if (slug === "clock")         v = adapter.widget_style_clock;
        else if (slug === "vitals")   v = adapter.widget_style_vitals;
        else if (slug === "calendar") v = adapter.widget_style_calendar;
        else if (slug === "weather")  v = adapter.widget_style_weather;
        else if (slug === "sticky")   v = adapter.widget_style_sticky;
        return _styleOk(v) ? v : "";
    }
    // The face a chip wears. Now Playing has no override row of its own (the
    // mockup's chooser lists five); it follows the style.
    property bool _settingsRead: false
    function widgetStyleFor(slug) {
        if (!_settingsRead)
            return "classic";
        var o = widgetStyleOverride(slug);
        return o !== "" ? o : widgetStyle;
    }
    // Ambient motion for the themed faces (rings, fluid, orbits). Off means
    // a face redraws only when a value changes. Reduced motion wins either
    // way; Widgets.qml folds both in, plus hidden / locked.
    readonly property bool widgetMotion: adapter.widget_motion !== false
    // A themed card is 336 px in the 348 px layer where a classic chip is
    // 300, so each themed card grows 18 px each side of its classic centre,
    // and the LEFT column moves this far left so the 12 px gutter between
    // the columns survives. the owner OK'd it 2026-11-20; it is the single
    // constant, read by Widgets.qml and by widgetBoardLeft() below.
    readonly property int widgetThemeShift: 36
    readonly property int widgetThemedW: 336
    readonly property bool widgetAnyThemed: widgetStyleFor("clock") !== "classic"
        || widgetStyleFor("vitals") !== "classic" || widgetStyleFor("calendar") !== "classic"
        || widgetStyleFor("weather") !== "classic" || widgetStyleFor("sticky") !== "classic"
        || widgetStyleFor("nowplaying") !== "classic"

    // Named adapter reads (not `adapter["widget_"+slug+"_x"]`) so a QML
    // binding that calls widgetX() actually tracks the JsonAdapter. Bracket
    // lookup does not subscribe, which is why FileView could load new x
    // values and the reused PanelWindows (reload(false)) stayed put.
    function widgetX(slug) {
        if (slug === "clock")      return adapter.widget_clock_x;
        if (slug === "vitals")     return adapter.widget_vitals_x;
        if (slug === "sticky")     return adapter.widget_sticky_x;
        if (slug === "calendar")   return adapter.widget_calendar_x;
        if (slug === "weather")    return adapter.widget_weather_x;
        if (slug === "nowplaying") return adapter.widget_nowplaying_x;
        var v = adapter["widget_" + slug + "_x"];
        return v === undefined ? 64 : v;
    }
    function widgetY(slug) {
        if (slug === "clock")      return adapter.widget_clock_y;
        if (slug === "vitals")     return adapter.widget_vitals_y;
        if (slug === "sticky")     return adapter.widget_sticky_y;
        if (slug === "calendar")   return adapter.widget_calendar_y;
        if (slug === "weather")    return adapter.widget_weather_y;
        if (slug === "nowplaying") return adapter.widget_nowplaying_y;
        var v = adapter["widget_" + slug + "_y"];
        return v === undefined ? 120 : v;
    }
    function widgetPlaced(slug) {
        if (slug === "clock")      return adapter.widget_clock_placed === true;
        if (slug === "vitals")     return adapter.widget_vitals_placed === true;
        if (slug === "sticky")     return adapter.widget_sticky_placed === true;
        if (slug === "calendar")   return adapter.widget_calendar_placed === true;
        if (slug === "weather")    return adapter.widget_weather_placed === true;
        if (slug === "nowplaying") return adapter.widget_nowplaying_placed === true;
        return adapter["widget_" + slug + "_placed"] === true;
    }

    // ── WHERE THE WIDGET BOARD STARTS · one copy of the arithmetic ──────
    // TRK-3646. `Widgets.qml` has always derived the board's left edge from
    // these keys: the smallest configured X, less the group `boardShift` that
    // slides the whole two-column board back onto a narrow screen (an
    // independent per-chip clamp is forbidden there — it stacks clock and
    // calendar on the same x). `SkyForeground.qml` needs the SAME number, to
    // cap its wl_surface so it cannot reach a chip.
    //
    // So the arithmetic moved HERE and `Widgets.qml` reads it back, rather
    // than a second copy living in the new file. A second copy of a ceiling is
    // how audit item 24's seam rule nearly lost its runner: two declarations,
    // one runner, and the shipped picture failed a rule the repository already
    // knew.
    //
    // `widgetIconReserved` is Widgets.qml's ICON_RESERVED (grid_x 16 + ICON_W
    // 96 + pad 24) — the first desktop-icon column the board may not slide
    // over. The +300+48 in `widgetBoardRight` is the widest chip plus the
    // right margin, and both stay exactly the numbers Widgets.qml shipped:
    // this is a MOVE, not a retune.
    readonly property int widgetIconReserved: 136
    function widgetLeftMin() {
        return Math.min(widgetX("clock"), widgetX("vitals"),
                        widgetX("sticky"), widgetX("calendar"),
                        widgetX("weather"), widgetX("nowplaying"));
    }
    function widgetBoardRight() {
        return Math.max(widgetX("clock"), widgetX("vitals"),
                        widgetX("sticky"), widgetX("calendar"),
                        widgetX("weather"), widgetX("nowplaying")) + 300 + 48;
    }
    function widgetBoardShift(screenW) {
        var right = widgetBoardRight();
        var raw = Math.max(0, right - (screenW > 0 ? screenW : right));
        return Math.min(raw, Math.max(0, widgetLeftMin() - widgetIconReserved));
    }
    // The x of the leftmost chip CARD, after the group shift. A NEGATIVE
    // answer means "there is no widget board on this screen" — the caller must
    // read that as no keep-out at all, and `widgetsEnabled` is the only thing
    // that can say so.
    function widgetBoardLeft(screenW) {
        if (!widgetsEnabled)
            return -1;
        // A themed left column sits widgetThemeShift further left and each
        // themed card reaches (336 - 300) / 2 past its classic edge, so the
        // keep-out moves with it (SkyForeground must never reach a card).
        var themedReach = widgetAnyThemed ? widgetThemeShift + (widgetThemedW - 300) / 2 : 0;
        return widgetLeftMin() - widgetBoardShift(screenW) - themedReach;
    }
    // Card Y of the highest chip, then the bloom pad above it — that is
    // the top of the chip's wl_surface, which is the keep-out SkyForeground
    // has to clear. Heights are the painted card, not the window.
    function widgetBoardTop() {
        if (!widgetsEnabled)
            return -1;
        return Math.max(0, Math.min(
            widgetY("clock"), widgetY("vitals"), widgetY("sticky"),
            widgetY("calendar"), widgetY("weather"), widgetY("nowplaying")
        ) - Theme.bloomPad);
    }
    function widgetCardH(slug) {
        if (slug === "vitals")     return 560;
        if (slug === "clock")      return 220;
        if (slug === "calendar")   return 280;
        if (slug === "weather")    return 160;
        if (slug === "sticky")     return 300;
        if (slug === "nowplaying") return 220;
        return 280;
    }
    function widgetBoardBottom() {
        if (!widgetsEnabled)
            return -1;
        return Math.max(
            widgetY("clock")      + widgetCardH("clock"),
            widgetY("vitals")     + widgetCardH("vitals"),
            widgetY("sticky")     + widgetCardH("sticky"),
            widgetY("calendar")   + widgetCardH("calendar"),
            widgetY("weather")    + widgetCardH("weather"),
            widgetY("nowplaying") + widgetCardH("nowplaying")
        ) + Theme.bloomPad;
    }

    // ── Start Menu style (WIP-187/WIP-199; Settings → Appearance) ───────
    // LIVE since WIP-199: Launcher.qml branches on this. "daily" is the
    // shipped default (the command deck), "classic" is the Atrium fallback.
    // "orbit" still has no QML port and renders as Daily — the nearest
    // implemented style; Launcher.qml states this where it decides it.
    readonly property string launcherStyle: adapter.launcher_style

    // One handle on the stored settings for the TV answer below, so that its
    // two inputs (the named TV, "has the file been read") change together,
    // from this file's one reader.
    readonly property var _stored: adapter

    // ── P1-T5: WHICH SCREEN IS THE TELEVISION ───────────────────────────
    // The bar, its seam, Frost, the pull-down and an app window's work area
    // each used to ask "does this screen's name start with HDMI?" and hide
    // the desktop's chrome there. On the owner's desk that output is the
    // television. On anyone else's it is an ordinary second monitor, and it
    // got no taskbar. This is now the one place that question is answered.
    //
    //   tv_screen names an output        that output, and only that one
    //   otherwise                        none: every monitor is a desktop monitor
    //
    // There was a third row: `floor_enabled` ("Ten-Foot Mode") made every HDMI*
    // output the television. The media browser it made room for was archived in
    // T-0017, so all it still did was take the taskbar off an HDMI monitor. The
    // key is not read any more: a settings.json that still says
    // `floor_enabled: true` gets its taskbar back, and the one way to hold a
    // screen back is to name it.
    //
    // For the moment at start before settings.json has been read, an HDMI*
    // output is held back as it always was: chrome that arrives a frame late on
    // a second monitor is nothing, a bar and its seam built on the television
    // and then taken away again is a flash (and TRK-4214 is about not building
    // seam windows there at all).
    //
    // `tv_screen` is an output name as Hyprland gives it ("HDMI-A-1", "DP-2"),
    // chosen in Settings > Display ("This screen is a TV"). Spaces round it
    // are dropped; anything that is not text is no name; "none" (any case)
    // says outright that no screen is a television.
    //
    // It is read from this file's OWN adapter, like every other preference, so
    // the name is in place before `_settingsRead` turns true. Prefs must not
    // name the settings-store singleton: the store reads Prefs and Theme (a
    // ring), and it is a second reader of the same file to wait on.
    function _cleanName(v) { return typeof v === "string" ? v.trim() : ""; }
    readonly property string tvScreen: prefs._cleanName(prefs._stored.tv_screen)
    // The rule in the table above for one output name, and nothing else (no look at the other screens).
    function _tvByRule(n) {
        if (!prefs._settingsRead) return n.indexOf("HDMI") === 0;
        return prefs.tvScreen !== "" && prefs.tvScreen.toLowerCase() !== "none" && n === prefs.tvScreen;
    }
    // THE LAST SCREEN STANDING IS A DESKTOP SCREEN (12-18). When every connected screen is a television by the rule
    // (the lid was closed, or the desk monitor unplugged, and the TV is all that is left) none of them is: a desktop
    // with no taskbar on any screen is a machine nobody can use, and Settings > Display, where the choice is undone,
    // could not be reached either. With a desktop screen back, the television is the television again.
    function isTvName(name) {
        const n = String(name || "");
        if (n === "" || !prefs._tvByRule(n)) return false;
        const all = Quickshell.screens;
        let known = 0;                              // an entry with no name is not a screen anyone can use: it is not counted
        for (let i = 0; i < all.length; i++) {
            const s = String((all[i] && all[i].name) || "");
            if (s === "") continue;
            known++;
            if (!prefs._tvByRule(s)) return true;
        }
        return known === 0;                         // no screen known yet: the rule alone answers, as it always did
    }
    // `scr` is anything with a `name`: a ShellScreen, or a WinCtl monitor row.
    function isTvScreen(scr) { return prefs.isTvName(scr ? scr.name : ""); }
    // The desktop's own screen, for the few surfaces there is one of (the pull-down's
    // edge, the widget board): the first screen that is not the television. They were
    // pinned to `Quickshell.screens[0]`, which is the television whenever it happens to
    // enumerate first, and then they were simply gone. When every
    // screen is held back it is the first screen. null with no screen.
    readonly property var deskScreen: {
        const all = Quickshell.screens;
        for (let i = 0; i < all.length; i++)
            if (!prefs.isTvScreen(all[i])) return all[i];
        return all.length > 0 ? all[0] : null;
    }

    // ── desktop ground source (WIP-555) ─────────────────────────────────
    // shell.qml's `voyageSky` picks Starlight vs Starlight Voyage and stays
    // the owner's call, default unchanged by this. This is the escape
    // hatch on TOP of that: 19 wallpapers ship and Wallpaper Studio exists
    // to browse them, but with a sky selected they were never reachable —
    // applying one wrote wallpaper.conf and nothing on screen changed. Any
    // sky is a Bottom-layer surface; the wallpaper is Background, one layer
    // further down, so a live sky always wins the pixel regardless of what
    // wallpaper.conf names. Owner 08-20: keep Starlight. Fresh accounts
    // default to "headliner". Voyage stays a pick. Settings → Background
    // and Appearance write the key.
    readonly property bool skyWantsWallpaper: adapter.sky_mode === "wallpaper"

    // ── the Starlight Headliner (owner commission, 2026-08-17) ───────────
    // A THIRD value on the SAME key rather than a new one, and that is the
    // whole persistence story: `sky_mode` already means "which thing owns the
    // ground", the file below is already watched live, and Settings is
    // already its single writer. So the owner's "set that as my background
    // and have it live after reboots" needs no exec-once, no systemd unit and
    // no wallpaper daemon — the choice is one string in
    // ~/.config/nyxus/settings.json and the shell that reads it is already
    // autostarted (hyprland.conf: `exec-once = ... nyxus-shell-supervisor qs`).
    //
    // Mutually exclusive with both skies by construction, because shell.qml's
    // three Variants take their models from the same expression: an empty
    // model instantiates nothing, so there is never a second full-screen
    // shader alive to be composited under the first.
    //
    // Reversible in one word, live, with no restart: set it back to "voyage"
    // and the 3D sky returns; set it to "wallpaper" and the rotation's still
    // is on screen in the same frame, because nothing was ever stopped.
    readonly property bool skyWantsHeadliner: adapter.sky_mode === "headliner"

    // ── THE LAYERED WALL (owner commission, 2026-09-01) ──────────────────
    // TRK-3646. "i was hoping to do say the planet moon or astrouid in layers
    // to match the build so like there was a piece of the exact layer in the
    // background image if makes sense" — the literal reading, which is the one
    // he picked: ONE picture cut in two, the far half on `WlrLayer.Background`
    // and the near half on `WlrLayer.Bottom`, with his widget chips threaded
    // between them. `SkyForeground.qml` is the near half.
    //
    // A FOURTH value on the SAME one-of-N key, for the reason the third one
    // was: `sky_mode` already means "which thing owns the ground", the file is
    // already watched live, Settings is already its single writer, and mutual
    // exclusion is then a fact of one expression rather than four booleans
    // that can all be true at once. A layered wall and an opaque Headliner sky
    // are alternatives, not an addition — the Headliner IS the picture (its
    // own header says so) and would simply hide the far half.
    //
    // Ships OFF: the shipped default is still "headliner", so nothing changes
    // for anybody until the owner picks this by name.
    readonly property bool skyWantsLayered: adapter.sky_mode === "layered"

    // Which layered wall. A PATH PREFIX, not a filename, because the mode is
    // defined by a PAIR: `<base>-bg.png` (opaque far half) and `<base>-fg.png`
    // (alpha near half). Naming the prefix once is what stops the two halves
    // being configured out of register with each other.
    //
    // Any keep-set still can be layered. Pair files live at
    // ~/.local/share/nyxus/walls/<slug>-bg.png and -fg.png; picking that
    // picture writes this prefix (the directory plus slug) and sky_mode=layered.
    // Without both files it is sky_mode=wallpaper and the still.
    //
    // Default "" — configured-by-nobody paints nothing, so turning the mode on
    // with no art selected is an empty ground and never a black screen with a
    // mystery in it. Plain `string` throughout: see SkyForeground.qml's note on
    // why a `url` here would make the empty branch unreachable (TRK-3607).
    // A relative or non-file base returns "" rather than a half-resolved URL —
    // an unresolvable path must read as "nothing configured", not as an Image
    // error the user has to interpret.
    readonly property string layeredWallBase: adapter.layered_wall_base
    function layeredWallHalf(suffix) {
        var b = layeredWallBase;
        if (!b || b.length < 2)
            return "";
        if (b.indexOf("file://") === 0)
            return b + suffix;
        if (b.charAt(0) !== "/")
            return "";
        return "file://" + b + suffix;
    }
    readonly property string layeredWallBg: layeredWallHalf("-bg.png")
    readonly property string layeredWallFg: layeredWallHalf("-fg.png")

    // TRK-4165. Is the near plate over the ground? See the `magma_planet`
    // note in the adapter for why this is a separate key and not a reading
    // of `sky_mode`. True is what shipped.
    readonly property bool nearPlate: adapter.magma_planet

    // TRK-4170. True means every settings card shows its whole note at rest.
    // False (shipped) means each shows one sentence with the rest behind `?`.
    readonly property bool settingsHelp: adapter.settings_help

    // ── the idle chain (owner commission, 2026-08-17) ────────────────────
    // "set a screensaver as well that really works and then goes to login
    // after so long after that as well."
    //
    // These are NOT new keys. The vanished hypridle generator and the current
    // glass Settings page both speak `power.saver_on` / `power.saver_secs` /
    // `power.lock_secs`. TRK-4210 moved the acting side into Screensaver.qml:
    // the shell already reads ext-idle-notify-v1 for the saver, so it now
    // uses the same clock for the lock timeout and still hands the actual
    // lock to nyxus-lock-guard. The single-writer rule is not bent — this side
    // still only reads.
    //
    // ⚠ A NESTED JsonObject, because the file is nested. The python side
    // writes `{"power": {...}}` and has since long before this; a flat
    // `power_saver_secs` here would have been a SECOND spelling of a fact
    // that already has one, which is the drift WIP-108 exists to prevent.
    //
    // The defaults are `HYPRIDLE_DEFAULTS`', value for value, and that
    // agreement is not decorative: with no settings.json at all, the shell
    // must reach the screensaver at the same moment hypridle would have.
    readonly property bool  saverEnabled: adapter.power.saver_on !== 0
    readonly property int   saverSecs:    Math.max(15, prefs._stored.power.saver_secs)
    readonly property int   lockSecs:     adapter.power.lock_secs

    // Is the chain coherent? A lock timer at or below the saver timer means
    // the screensaver would be replaced by the lock in the same breath, or
    // never appear at all. The shell does not silently repair that (the
    // sliders belong to Settings and repairing it here would fight the
    // writer) — it reports it, and `Screensaver.qml` shows the sky anyway,
    // because a screensaver that refuses to appear is the bug we are fixing.
    readonly property bool idleChainOrdered: lockSecs <= 0 || lockSecs > saverSecs

    // ── a key that is gone means its default again (PRP-0059) ───────────
    // A Reset takes keys OUT of settings.json (SettingsStore.clearValues / resetAll). The adapter below only ever
    // assigns the keys it finds, so a key that was removed kept its old value here until the shell was restarted:
    // Settings said "reset" and the desktop did not move. So the defaults are noted once, before the first read,
    // and after each read every declared key the file does not have (or has as null, which SettingsStore.value()
    // also reads as "not set") is put back to its own.
    property var _shipped: null
    function _noteDefaults(o) {
        var out = {};
        for (var k in o) {
            if (k === "objectName" || typeof o[k] === "function") continue;
            out[k] = (o[k] !== null && typeof o[k] === "object") ? prefs._noteDefaults(o[k]) : o[k];   // `power` is a group of keys
        }
        return out;
    }
    function _restoreAbsent(o, shipped, doc) {
        for (var k in shipped) {
            var there = doc[k] !== undefined && doc[k] !== null;
            if (shipped[k] !== null && typeof shipped[k] === "object")
                prefs._restoreAbsent(o[k], shipped[k], there && typeof doc[k] === "object" ? doc[k] : {});
            else if (!there && o[k] !== shipped[k])
                o[k] = shipped[k];
        }
    }
    function _afterRead(text) {
        var doc = null;
        try { doc = JSON.parse(text); } catch (e) { }
        if (prefs._shipped && doc && typeof doc === "object" && !Array.isArray(doc))     // a damaged file changes nothing
            prefs._restoreAbsent(prefs._stored, prefs._shipped, doc);
        prefs._settingsRead = true;
    }

    FileView {
        id: settingsFile
        path: Quickshell.env("HOME") + "/.config/nyxus/settings.json"
        watchChanges: true
        onFileChanged: reload()
        // A fresh install has no settings.json until the first save; that is
        // not an error, the defaults above are the design.
        printErrors: false
        // Widget themes: until the file has been read once, the adapter is
        // all defaults, and the default style is a themed one. Without this
        // a classic desktop would build six orrery faces at startup and tear
        // them down a frame later. A missing file is a real answer too.
        onLoaded: prefs._afterRead(settingsFile.text())
        onLoadFailed: prefs._settingsRead = true

        JsonAdapter {
            id: adapter
            property bool swirl_enabled: true
            property real swirl_intensity: 1.0
            property bool swirl_music: true
            property bool bar_spectrum: true
            // TRK-3812 — synced lyrics. FALSE is the shipped consent; see
            // `lyricsOnline` above and Settings ▸ Appearance ▸ SYNCED LYRICS.
            property bool lyrics_online: false
            // TRK-4217 · `swirl_layer` is NOT declared here any more, and that
            // absence is the point. The schema's 4→5 step drops the stored key,
            // but `writeAdapter()` serialises the declared properties, so
            // leaving the declaration would have written the dead key straight
            // back into every user's settings.json on the very next save and
            // undone the retirement. (It cannot loop: the drop rule only runs
            // on the 4→5 step, so this was silent re-creation, not thrash.)
            // Nothing reads it — `Prefs.swirlLayer` above is a hard-pinned
            // literal, which is what `PointerTrail.qml` and `Theme.qml` use.
            property string swirl_preview: "glacier"
            property string swirl_motion: "ambient"
            property string look_set: "ice"
            // TRK-3361/3362/3398 · the control paint, 2026-08-28.
            //
            // OFF by default, on the owner's ruling after seeing it on his own
            // TTY1: "lets take the swirls out of the buttons and toggles."
            // It matches what the geometry already said — a 21 px switch track
            // cannot hold a filament with dark either side of it, so at that
            // size the paint reads as a smudge rather than as the bar.
            //
            // THE MACHINERY STAYS. SwirlChip, its hosts and both keys are
            // intact, so this is one switch away rather than a rebuild, and a
            // surface with room for it (a Station deck, a lock screen) can
            // still opt in. Deleting it would have thrown away the one thing
            // that makes the decision reversible.
            //
            // `swirl_control_speed` keeps its 0.55 default, so anything that
            // turns the paint back on gets the pace tuned for a control rather
            // than the bar's — see SwirlChip.qml for why those differ.
            property bool swirl_controls: false
            property real swirl_control_speed: 0.55
            // Retired (TRK-3070): always off for users. Key kept so
            // PointerTrail.qml still compiles; shell.qml skips the overlay.
            property bool pointer_trail_enabled: false
            property string pointer_trail_layer: "match"
            property bool media_bar_pop: true
            // ── TRK-3817 · THE TAPE's OPTIONS ────────────────────────────
            // ⚠ ARMED-NESS IS NOT HERE, ON PURPOSE. It lives in
            // ~/.config/nyxus/tape.json (TapeState.qml) whose single writer
            // is `nyxus-tape`, because the arm control is on the BAR and a
            // bar that wrote settings.json would break this file's own rule
            // that Settings is the single writer. Only the tape's OPTIONS —
            // which are ordinary preferences, set in Settings ▸ Sound — are
            // keys here.
            //
            // `tape_format` FLAC by default: the stream is already lossy so
            // FLAC buys no fidelity over it, but the capture happened once in
            // real time and cannot be repeated, and FLAC → MP3 is always
            // available later while MP3 → FLAC undoes nothing.
            //
            // `tape_source` "player" = the monitor of the sink the player is
            // actually feeding (resolved at arm time, not hardcoded), which on
            // a machine running EasyEffects is the clean pre-effects music and
            // nothing else. "output" = the default sink's monitor, literally
            // what left the speakers, effects and other apps included.
            property string tape_format: "flac"
            property string tape_source: "player"
            // The advert floor. Measured adverts on the owner's session were
            // 36.3 s, 42.6 s and 15.0 s; songs were 165-276 s. Nothing
            // Chromium publishes separates a LONG advert from a short song,
            // so this is the honest bound rather than a promise.
            property int tape_min_seconds: 60
            // TRK-3005 — shell UI sounds, not media sink volume.
            property bool ui_sounds: true
            property real ui_sound_volume: 0.40
            property bool ui_sound_press: true
            property bool ui_sound_notify: true
            property bool ui_sound_knock: true
            property bool ui_sound_lock: true
            // TRK-4133 — left | center | right. See Prefs.osdPosition.
            property string osd_position: "left"
            // TRK-1700 — THE ROOMS ship ON: this is the owner's headline ask
            // and a navigation feature nobody switches on is a navigation
            // feature nobody has. The toggle stays, and OFF still costs
            // nothing: shell.qml's LazyLoader never builds the HUD, the
            // Rooms singleton is never constructed, the shard declares no
            // workspace and no layer rule, and nyxus-house exits 0 with a
            // note on every dispatching verb.
            property bool station_enabled: true
            property bool station_plate: true
            property string station_map: "auto"
            property string station_map_corner: "bottom-right"

            // ── THE EARTH ON THE LOCK (owner ask, 2026-08-23) ────────────
            // ⛔ SHIPS OFF, AND THIS IS NOT TIMIDITY.
            //
            // It shipped ON for about twenty minutes on 2026-08-23. In that
            // window the owner's lock screen threw a Hyprland error and he had
            // to REBOOT to get back into his own machine. That is the exact
            // failure this build has a written rule about, in hyprlock.conf's
            // header and in nyxus-lock-guard's: "A lock screen has one job and
            // it is not decoration: it has to let the owner back in."
            //
            // The cause is not proven. Hyprland and Quickshell both log to
            // tmpfs, the reboot wiped both, and there was no coredump, so the
            // evidence went with it. The strongest suspect is in LockEarth
            // itself and is documented there: two of its four samplers are fed
            // by satellite JPEGs that can be absent, mid-refresh or failed, and
            // LiveWall.qml already records that Qt mishandles a ShaderEffect
            // whose sampler never became valid. That hazard is now fixed. It is
            // still only a suspect.
            //
            // So the default returns to the lock the owner had before, and the
            // Earth stays one switch away in Settings ▸ Lock screen, where its
            // preview is proven and costs nothing. Turn it back ON here only
            // once a lock cycle has been survived deliberately, from a session
            // with a TTY escape ready:
            //     Ctrl+Alt+F2 → log in → nyxus-lock-guard --release
            //
            // OFF costs nothing: LockEarth's `visible` goes false, its timers
            // stop, and the lock is exactly the starfield it always was.
            //
            // `lock_earth_size` is the globe's DIAMETER as a fraction of the
            // screen's short edge. He kept all three of the sizes he was shown
            // and picked the middle one.
            // Owner 08-27: Earth is the lock. 08-24 shipped false after an
            // unexplained lock crash (TRK-2948). Samplers are now always
            // backed by shipped textures. Default ON; lock-guard still
            // falls back to hyprlock if this surface fails to answer.
            property bool   lock_earth_on: true
            property real   lock_earth_size: 0.72

            // ── THE MOON (owner ask, 2026-08-24) ─────────────────────────
            // ⚠ SHIPS OFF. It was built to his ask and he then looked at it on
            // his own lock screen and ruled against it twice: "put it back to
            // how it was", and then plainly — "the moon is still on the locked
            // screen with earth so fix that". The Earth is the picture; a
            // second body beside it is clutter on a surface whose job is to
            // take a password.
            //
            // It is not deleted. Every piece of it is real and proved — the
            // ephemeris hits a known new moon and a known full moon, the phase
            // is a lit sphere rather than a drawn crescent, and it reddens by
            // computed airmass. It is one switch away in Settings for anyone
            // who wants it, and OFF it draws nothing and runs no timer.
            property bool   lock_moon_on: false
            property real   lock_moon_scale: 1.0

            // ── THE SCENE (owner ask, 2026-08-24) ────────────────────────
            // "sky"       — you are in orbit: Earth in the star field, the
            //               Moon where it really is in the sky tonight.
            // "earthrise" — you are standing ON the Moon: lunar ground across
            //               the bottom, Earth hanging above it, still turning.
            //               The owner brought four reference photographs of
            //               exactly this and said it was the one.
            // ⚠ "sky" is the shipped scene. Earthrise was built to the
            // owner's reference photographs and he looked at it on hardware
            // and said no: "i dont like it like that just put it back to how
            // it was". It stays available as a choice because it works and
            // costs nothing switched off, but the default is the orbit view he
            // kept.
            // ⚠ "" ON PURPOSE, and it must stay outside ["sky","earthrise",
            // "ocular"]. See `lockScene` above: the shipped scene depends on
            // the mark theme, so "unset" has to reach the computation there
            // rather than being answered here. An accepted value in this slot
            // makes that computation unreachable and puts the page and the
            // shell in different states (TRK-3744).
            property string lock_scene: ""
            property string mark_theme: "nyxus"
            property int panel_chamfer: 0
            property string lock_earth_side: "left"
            property bool   lock_earth_marker: true    // retired 12-12 (the location ring was removed); kept so an old settings file still reads cleanly
            property bool   lock_earth_bolts: true
            property int station_map_fade: 2200
            property bool swirl_reactive: true
            // WIP-880 — "paint" is the shipped material and the default does
            // not move. See the long note above for the other four values.
            property string swirl_mode: "paint"
            // "off" is the shipped bar and the default does not move.
            property string bar_swirl_air: "off"
            property int bar_edge_melt: 0
            property string bar_fog_tone: "alien"
            property bool bar_fog_lightning: true
            property string bar_fog_bolt_colors: "moon"
            property bool bar_fog_inlay: true
            property real bar_fog_speed: 1.0
            property bool bar_fog_away_pause: true
            property real bar_viz_strength: 1.35
            property real bar_viz_size: 1.8   // 'Visualizer size': 1 = hairline field as before; >1 = wider strokes + taller reach (the owner 12-02: 'far away, bring it in close')
            // The RR Starlight headliner over the wallpaper — ON by default:
            // the owner asked for it by name, and the layer costs one 25 fps
            // procedural pass only while enabled.
            // ── THE FROST (Frost.qml; Settings ▸ Windowing) ──────────────
            // OFF by default and that is not timidity. Turning it on turns
            // `decoration:blur:enabled` back on with it, which is a real GPU
            // pass the owner explicitly switched off on 2026-08-12 — so it
            // ships costing nothing until he asks for it. `frost_strength` is
            // the pane's own tint, NOT the blur radius: the radius is a
            // compositor global and cannot be varied per layer surface.
            property bool frost_enabled: false
            property real frost_strength: 0.5
            property bool starlight_enabled: true
            property bool companion_enabled: false
            property real starlight_density: 1.0
            property bool starlight_shooting: true
            property bool starlight_nebula: true
            // Empty timezone means "follow the system", which is what a fresh
            // install should do — not a guess at where the machine is.
            property bool clock_24h: false
            property bool clock_seconds: false
            property string clock_timezone: ""

            // desktop widgets — master switch plus one flag and a position
            // pair per chip. Positions staggered so enabling several does
            // not stack them.
            property bool widgets_enabled: true
            // TRK-1220 Ease of Access (reader above; SetPageAccess writes)
            property bool reduced_motion: false
            property string quality_tier: ""       // "" = never chosen = full
            property real font_scale: 1.0
            property bool high_contrast: false
            property bool reduced_transparency: false
            property bool material_rose: true
            // theme-master-1211: the ONE light of the black-on-black widgets (Settings > Appearance > Light): "gold" | "cream"
            property string light_tone: "gold"
            property bool theme_master: true
            property bool theme_bleed: true
            property bool light_meaning: true
            property string accent_tone: "white"
            property bool readable_dark: true
            property int theme_wear: 2
            property bool theme_black_glass: true
            property bool glass_rich: true
            // 12-12 1:10 AM (the owner: "all we were suppose to do is darken that plum color not start changing things"):
            // ONLY the darker plum glass colour (SeptGlassEdge / StartSlab body), none of glass_rich's shape changes
            property bool glass_tone: true
            // 12-12 ~2:15 AM (the owner: "we almost had it the very first time before we even changed it to become darker, that
            // plus what i said"): the ORIGINAL glass underneath, a black glass over it worn through in patches. Off = glass_tone.
            property bool glass_worn: false   // 12-12 ~2:30 AM the owner: "just keep the darker plum shade we built with how the black was originally"
            // one-surface-1212 (the owner 12-12): ONE glass surface per panel. What sits inside a panel is printed on that glass and
            // draws no surface of its own (no black slab per section, row, tile, bed or glyph disc). Undo: false = the pools as before.
            property bool glass_one_surface: true
            // one-surface-1212: how the CHOSEN item is marked. "bar" = a bar of white light on its leading edge (MbMark);
            // "point" = the 5 px white point it had before.
            property string chosen_mark: "bar"
            // one-surface-1212: draw other programs' coloured icons in white (IconWhiten). Off by default.
            property bool icons_white: false
            property string bar_start: "mark"
            property bool login_curtain: true
            property string ui_font_family: "Inter"
            property string ui_font_mono: "JetBrainsMono Nerd Font"
            property int ui_font_size: 11
            property bool widget_clock: true
            property int  widget_clock_x: 1232
            property int  widget_clock_y: 120
            property bool widget_clock_placed: false
            property bool widget_vitals: true
            property int  widget_vitals_x: 1232
            property int  widget_vitals_y: 312
            property bool widget_vitals_placed: false
            // TRK-3231: the note is the third card of the RIGHT column now
            // (Calendar → Weather → NOTE), not the third of the left one.
            // Under Clock + SYSTEM it was the card that ran into the bar,
            // and the space it moved into was empty. These are floors, not
            // positions — Widgets.qml stacks under the card above and lifts
            // the whole column clear of the chrome zone.
            property bool widget_sticky: true
            property int  widget_sticky_x: 1556
            property int  widget_sticky_y: 604
            property bool widget_sticky_placed: false
            property bool widget_calendar: true
            property int  widget_calendar_x: 1556
            property int  widget_calendar_y: 120
            property bool widget_calendar_placed: false
            property bool widget_weather: true
            property int  widget_weather_x: 1556
            property int  widget_weather_y: 456
            property bool widget_weather_placed: false
            // optional sixth: ships OFF so a no-MPRIS boot is five chips,
            // not an empty transport card (Widgets.qml also requires
            // MediaSource.present before it paints).
            property bool widget_nowplaying: false
            property int  widget_nowplaying_x: 1556
            property int  widget_nowplaying_y: 818
            property bool widget_nowplaying_placed: false
            // Widget style (2026-11-20). "orrery" is the fresh-install face;
            // "" on an override means follow widget_style.
            property string widget_style: "classic"
            property string widget_style_clock: ""
            property string widget_style_vitals: ""
            property string widget_style_calendar: ""
            property string widget_style_weather: ""
            property string widget_style_sticky: ""
            property bool widget_motion: true

            // "daily" is the shipped default since WIP-199; "classic" keeps
            // the Atrium for anyone who prefers it
            property string launcher_style: "daily"

            // P1-T5: the output that is a television ("" = none named, "none"
            // = none at all). `isTvName` above is what it decides.
            property string tv_screen: ""

            // Owner 08-20: keep Starlight. "headliner" is the shipped
            // ground (WIP-874). "voyage" is the 3D sky pick. "wallpaper"
            // hands the Bottom layer back to wallpaper.conf.
            property string sky_mode: "headliner"

            // TRK-3646 — the layered wall's PAIR, named by its shared prefix:
            // `<base>-bg.png` on Background, `<base>-fg.png` on Bottom. Empty
            // is what a fresh install has, and `sky_mode: "layered"` with this
            // empty paints nothing rather than guessing at somebody's art.
            property string layered_wall_base: ""

            // TRK-4165 — THE NEAR PLATE, AS ITS OWN WORD.
            // Owner, this seat: "i tried toggling starlight ususaly when i did
            // that it set those ones as my background but it didnt this time
            // either so i dont jkow whats up with that."
            //
            // He was right and the control was dead. Under the MAGMA look,
            // `shell.qml`'s `magmaPlanet` was `lookSet === "magma" &&
            // layeredWallFg !== ""` — it never consulted `sky_mode` at all, so
            // the lava planet was PINNED ON and the Sky choice could not turn
            // it off. Picking "Starlight" wrote `sky_mode: "headliner"` and
            // changed nothing on screen, which is the exact "a control that
            // writes a setting and does nothing" failure this build is being
            // audited for.
            //
            // The reason it could not be fixed by reading `sky_mode` is that
            // the key is OVERLOADED: the MAGMA look button in
            // SetPageAppearance.qml also writes `sky_mode: "headliner"` (the
            // planet is a NEAR plate over the LIVE stars — that is the whole
            // design, and `Prefs.skyWantsHeadliner` is what puts the fibre sky
            // under it). So "magma's default" and "the user just asked for
            // bare stars" were the SAME VALUE. No expression over `sky_mode`
            // can separate two states that are one state.
            //
            // So the near plate gets its own word. `sky_mode` keeps meaning
            // "what owns the GROUND"; this means "is there a plate over it".
            // Default true, which is byte-for-byte the behaviour that shipped
            // — nobody's desktop changes until they touch the new switch.
            property bool magma_planet: true

            // TRK-4170. How much of a settings card's note is on screen.
            //
            // Owner, looking at Settings ▸ Appearance: "i dont remember all
            // the texts under everything i thought i got rid of that and made
            // it look more professnla". He had not got rid of it — there was
            // never a switch to get rid of it with. 103 cards across the 46
            // pages carry a `note:` and every one of them rendered in full,
            // always. Appearance alone put three paragraphs on screen, one of
            // them four sentences long carrying an internal measurement date.
            //
            // The writing is not the problem and is NOT being deleted: it is
            // the only place several of these consequences are written down,
            // and `SettingsIndex.qml` searches it. The problem is that all of
            // it is on screen at rest. So a card now shows its FIRST SENTENCE
            // and keeps the rest behind a `?` next to the heading — the shape
            // every shipping settings window uses, and the reason theirs read
            // as calm and this one did not.
            //
            // False is the new default on purpose: the owner's complaint IS
            // that the full text is showing. Anyone who wants the old
            // behaviour back turns this on and every card expands at once.
            property bool settings_help: false

            // The idle chain, mirroring `nyxus_settings.py`'s
            // HYPRIDLE_DEFAULTS exactly — 5 minutes to the screensaver,
            // 10 to the lock. `saver_on` is an INT and not a bool because
            // that is what the python writes (`int(...)`), and a JSON 0
            // arriving at a QML bool is a coercion this file should not be
            // relying on to be right.
            property JsonObject power: JsonObject {
                property int saver_on:   1
                property int saver_secs: 300
                property int lock_secs:  600
            }
        }
    }
}
