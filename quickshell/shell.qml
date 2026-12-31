//@ pragma DefaultEnv QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi
//@ pragma DefaultEnv QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=vaapi
// ↑ Q-002 / S04-06: Quickshell reads `//@ pragma` lines before the first import and sets these in its own
// environment before Qt starts (DefaultEnv = only if the session has not set them). Without them Qt Multimedia's
// FFmpeg backend probes every hardware decoder it knows, CUDA included, and the live shell then holds /dev/nvidia0,
// nvidia-uvm and libcuda for its whole life: one of the holders that keep the NVIDIA card from runtime-suspending.
// VA-API is the AMD iGPU (Mesa), which plays the shell's video previews anyway.
// NYXUS Daily Driver — Quickshell shell entry point.
//
// This is the file `qs` loads (default config, ~/.config/quickshell/shell.qml).
// It brings up the three shell surfaces the approved mockups define
// (docs/assets/daily-driver/): the bottom taskbar, the Start menu and the
// quick-settings / notification flyout. Each is its own PanelWindow; this root
// just instantiates them once and exposes the keybind IPC.
//
// Framework choice and rationale: docs/SHELL_FRAMEWORK_EVALUATION_2026-08-02.md
// (Quickshell — in Arch `extra`, hot-reloads, no AUR). Palette: Theme.qml.
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: shellRoot
    // 2026-11-20: never hot-reload on file edits. A reload tears down the
    // WlSessionLock while the screen is locked and Hyprland shows "the
    // lockscreen app died" (Alienware 03:41). Edits apply on the next qs start.
    settings.watchFiles: false

    // ── LOCK057-FIRST · the lock is ShellRoot's FIRST child, on purpose ──
    // A reload matches new objects to old ones BY POSITION among ShellRoot's
    // children. Kept first, a reload (or a deliberate `Quickshell.reload`)
    // hands a held lock to the new generation and the screen stays locked and
    // drawn. Anywhere else, one object added above it would make a reload
    // destroy the held lock: "the lockscreen app died" on screen, and this qs
    // process unable to lock again until it restarts (2026-11-20, MSI).
    // Never put anything above this line.
    //
    // proc-isolation (2026-12-05, decision #82): the lock SCREEN no longer lives in this process.
    // It is its own Quickshell instance (lock-shell.qml → Lock.qml) under `nyxus-lock-shell`, so a
    // crash of this shell cannot take the lock surface with it. What stays here is LockState: a
    // read-only mirror of the lock process's engaged marker, so `nyxLock.locked` below still
    // means what it meant. It cannot lock or unlock anything. Kept first so the reload-by-position
    // order of everything after it is unchanged.
    LockState { id: nyxLock }

    // login-handoff-1212: the login picture held over the assembling desktop, then one fade (LoginCurtain.qml).
    // SECOND on purpose. The lock stays first (above). This comes straight after it because windows reach the
    // screen in the order they are made: made last, the bar and the widgets were on screen for half a second
    // BEFORE the picture that was meant to hide them arriving (fence frames int10-curtain c01..c03). It moves every
    // child below it down by one, so the build that brings it in is started cold, never reloaded (it adds new
    // types, which already needs that).
    LoginCurtain {}


    // ── WHICH SKY ────────────────────────────────────────────────────────
    // false — STARLIGHT: the Rolls-Royce headliner, a flat field of fibre
    //         points over the wallpaper.
    // true  — STARLIGHT VOYAGE: the 3D raymarched deep-space view, drifting,
    //         with the ringed planet and its two moons (`Starlight3D.qml`).
    //         This is what ships today.
    //
    // One line, because the two are alternatives and never an addition — two
    // skies at once is two full-screen shader passes for one visible result.
    // TRUE since 2026-08-10 — the owner made the call, looking at it: "i want
    // it to just show the one the new one we just built". Turning this on also
    // turns STARLIGHT off (the two Variants below take opposite models), so
    // there is exactly one sky on screen and never two composited.
    //
    // TRK-3121 — Display ▸ Voyage writes `voyage_enabled`. Hardcoding true
    // made that switch a JSON-only placebo. Default stays true so a Voyage
    // background still instantiates this Variant; `Starlight3D.skyEnabled`
    // is what actually maps the window. Headliner (the shipped sky_mode)
    // never reaches this Variant.
    readonly property bool voyageSky: SettingsStore.boolValue("voyage_enabled", true)

    // ── WIP-555: REACH — a way OFF whichever sky, back to the wallpaper ──
    // 19 wallpapers ship and Wallpaper Studio exists to browse them, but
    // with a sky on, applying one wrote wallpaper.conf and nothing visible
    // happened: a sky sits on the Bottom layer, the wallpaper is one layer
    // further down on Background, so the sky always wins the pixel. This is
    // the escape hatch, live and reversible (`Prefs.qml` watches
    // settings.json, no shell restart) — NOT a change to the default above.
    // Settings → Wallpaper Studio and the Apply button in the dedicated app
    // are the writers; this is read-only, same contract as every other
    // `Prefs.*` consumer in this file.
    readonly property bool skyWantsWallpaper: Prefs.skyWantsWallpaper

    // ── THE STARLIGHT HEADLINER (owner commission, 2026-08-17) ──────────
    // `sky_mode: "headliner"` — the RR fibre ceiling as hard points on true
    // black. A THIRD alternative on the same one-of-N choice, so it is
    // mutually exclusive with both skies and with the wallpaper by
    // construction: the four models below are branches of one expression and
    // exactly one of them is ever non-empty. Two full-screen shaders at once
    // is two passes for one visible result, which is the reason `voyageSky`
    // was one line rather than two switches, and the reason this is one value
    // rather than a fourth boolean.
    readonly property bool skyWantsHeadliner: Prefs.skyWantsHeadliner

    // ── THE LAYERED WALL (owner commission, 2026-09-01 · TRK-3646) ───────
    // `sky_mode: "layered"` — ONE picture cut in two across the compositor's
    // real layers, so his widget chips sit INSIDE the scene:
    //
    //   Bottom       widget chips  +  `SkyForeground` (the -fg plate)
    //   Background   `LiveWall`    showing the -bg plate
    //
    // A FOURTH branch of the same one-of-N expression the three above are
    // branches of, so it is mutually exclusive with both skies and with the
    // plain wallpaper by construction — see the guards on the Starlight /
    // Starlight3D models below, which this value had to be added to or the
    // 3D sky would have come up UNDER the layered ground and paid for a
    // raymarch nobody can see.
    //
    // OFF until the owner picks it: `sky_mode` still defaults to "headliner",
    // and `layered_wall_base` still defaults to "", so this needs two
    // deliberate settings before one surface exists. Any keep-set still with
    // both ~/.local/share/nyxus/walls/<slug>-{bg,fg}.png is layered when
    // picked (SetPageBackground writes the prefix); not only nebula-veil.
    readonly property bool layeredSky: Prefs.skyWantsLayered
                                       && Prefs.layeredWallBg !== ""
    // MAGMA world: Starlight (Headliner) is the stars. The lava planet is
    // only the near plate. Never a photo of stars, never a flattened
    // composite of the two.
    //
    // TRK-4165: `&& Prefs.nearPlate` is new. Without it this expression never
    // consulted anything the user could reach, so under MAGMA the planet was
    // pinned on and Settings ▸ Background ▸ Sky ▸ Starlight was a dead
    // control — it wrote `sky_mode: "headliner"` (which was ALREADY the value
    // the MAGMA look button writes) and nothing moved. `nearPlate` defaults
    // true, so this line is behaviour-identical until the new switch is used.
    readonly property bool magmaPlanet: Prefs.lookSet === "magma"
                                        && Prefs.layeredWallFg !== ""
                                        && Prefs.nearPlate

    // TRK-4214: BarSeam's HDMI/arcade/swirl gate used to live inside
    // BarSeam.visible, after the PanelWindow had been created. The log proved
    // that loop at the delegate site (`shell.qml[244]/[246]`) because the
    // component also wrote its own HDMI snapshot from `seam.screen`. Filter the
    // model here instead: disabled and HDMI seam windows are never constructed,
    // and BarSeam no longer writes anything that visible reads.
    readonly property var barSeamScreens: {
        const out = [];
        const ss = Quickshell.screens;
        for (let i = 0; i < ss.length; i++) {
            const s = ss[i];
            if (!Prefs.isTvScreen(s))      // P1-T5: Prefs says which screen is the TV (was: any HDMI* output)
                out.push(s);
        }
        return out;
    }

    // ── THE LIVING WALLPAPER ─────────────────────────────────────────────
    // His own galaxy picture with the swirls inside the band stirred by the
    // cursor, exactly the way the taskbar's paint is — `LiveWall.qml`.
    //
    // OFF, and the empty model means nothing is INSTANTIATED rather than
    // instantiated-and-hidden: no window, no surface, no solver, and no way
    // for it to affect a running shell until this word changes. That is
    // deliberate — it was written in the same breath as the owner saying the
    // 3D sky cost him too much, so it starts costing nothing.
    //
    // TRK-3121 — Display ▸ Living wallpaper. Ships OFF (same as this
    // hardcoded false was). The switch default on that page was true, which
    // lied. Default here is false so a fresh settings.json does not turn a
    // full-screen shader on.
    // Owner 2026-09-19: no living wallpaper in the build. Shader stir and
    // mpvpaper UFO loop both stay off. Do not read livewall_enabled.
    //
    // PER-MACHINE (2026-11-24): this used to be a hard-coded true/false that
    // differed between the Alienware (ON) and the MSI (OFF), so shell.qml could
    // not be the same file on both. It now reads `living_wallpaper` from the
    // per-machine ~/.config/nyxus/settings.json (SettingsStore). Absent key =
    // false = the shipped OFF. Alienware's settings.json carries true.
    // Until the store has loaded this is false; the Headliner model below also
    // waits for `SettingsStore.loaded` so a machine with it ON never builds a
    // throwaway Headliner window during startup.
    readonly property bool livingWallpaper: SettingsStore.boolValue("living_wallpaper", false)

    // ── THE FROST, per screen ────────────────────────────────────────────
    // Every window you are not looking at, blurred so you cannot read it while
    // its shape stays legible — the owner's original ask, which
    // `nyxus-idle-glass.sh` answered with transparency instead. See
    // `Frost.qml`'s header for why this cannot be a compositor setting.
    //
    // ⚠ DECLARED BEFORE THE BAR, and that is load-bearing rather than tidy.
    // wlr-layer-shell stacks same-level surfaces in the order the client
    // creates them, and both of these live on `Top`, so a surface declared
    // later lands ABOVE one declared earlier. The bar must be above the frost:
    // it is where windows are not, but a maximised window's rect can reach the
    // bar's edge, and a frost pane over the taskbar would be the `WIP-783`
    // defect again — a surface something else quietly painted over, with
    // nothing in any file saying which of the two was on top. This says it.
    //
    // The window is not mapped at all while the setting is off (`visible` is
    // bound to it), so an unused frost costs no surface and no blur region —
    // and `HyprApply` leaves the compositor's blur pass switched off with it.
    Variants {
        model: Quickshell.screens
        Frost {
            required property var modelData
            screen: modelData
        }
    }

    // The taskbar exists for every screen the compositor reports. On a single
    // monitor this is one bar; on more it is one per screen, which is what a
    // taskbar should do.
    Variants {
        model: Quickshell.screens
        Bar {
            required property var modelData
            screen: modelData
        }
    }

    // THE FLOOR (the HDMI multiplex lobby) was taken out in T-0017 (Owner ruling 2026-12-18): it does not
    // ship in Nyxus-Suxyn OS. Its files are in git history before that commit.

    // ── the Frame · ON HOLD on the owner's instruction, 2026-08-09 ──────
    // The focused window held in a channel of the same living paint the
    // horizon seam runs. On the 08-09 hardware boot it read as "a grey
    // border with faint swirls that go around once, and it lags behind the
    // window when I move it" — the lag is WIP-117's polling (lastIpcObject
    // does not stream), and the grey channel sat OVER Hyprland's own rose
    // border so the build's real border was invisible. The owner's call:
    // "put the borders with the swirls on hold and just keep the original
    // borders from hyprland and make sure they still pulsate to music …
    // and change color based on the work load."
    //
    // `Frame.qml` and B's work in it are LEFT ON DISK, not deleted — same
    // precedent as the Spill below: reinstating it is this block back.
    // What replaces it is BorderPulse (right below): Hyprland's own
    // col.active_border, driven live from Beat + Sys.
    // Variants {
    //     model: Quickshell.screens
    //     Frame {
    //         required property var modelData
    //         screen: modelData
    //     }
    // }

    // STARLIGHT (WIP-204) — the RR headliner, per screen: a bottom-layer
    // field of fibre-optic stars lighting the wallpaper, ported from
    // design/starlight-live.html. Owner: "as real as looking at the one."
    // An empty model instantiates nothing, so exactly one of these two is ever
    // alive — no Loader, and no `visible: false` window still holding a layer
    // surface and a shader.
    // THE STARLIGHT HEADLINER (owner commission, 2026-08-17), per screen.
    //
    // ⚠ DECLARED FIRST among the ground surfaces, and that is load-bearing
    // rather than tidy. wlr-layer-shell stacks same-level surfaces in the
    // order the client creates them, so a surface declared later in this file
    // lands ABOVE one declared earlier. The desktop-icon surface
    // (`nyxus-desktop`) and the three widget chips also live on Bottom, and
    // both are meant to be over the ground, not under it. Creating this first
    // puts it at the bottom of Bottom, where a ground belongs. `WIP-783` is
    // why this is written down: a full-screen Bottom-layer surface that
    // something else quietly painted over cost 96% of the wallpaper, and
    // nothing in any file said which of the two was on top.
    Variants {
        // 2026-11-12: with the living wallpaper on, LiveWall maps AFTER this on
        // the same Background layer and covered it completely — a full-screen
        // star shader running where nobody could see it. The stars now ride on
        // the wallpaper itself (HeadlinerSky inside the LiveWall delegate
        // below), so this window is not created in that case.
        model: ((shellRoot.skyWantsHeadliner || shellRoot.magmaPlanet)
                && SettingsStore.loaded
                && !shellRoot.livingWallpaper)
               ? Quickshell.screens : []
        Headliner {
            required property var modelData
            screen: modelData
        }
    }

    // THE LAYERED WALL · the NEAR half, per screen (TRK-3646).
    //
    // ⚠ DECLARED HERE, FIRST AMONG THE `Bottom` SURFACES, and that is the
    // third of this feature's three guarantees rather than a matter of taste.
    // wlr-layer-shell stacks same-level surfaces in the order the client
    // creates them, and `BarSeam`, the `nyxus-desktop` icon surface and the
    // six widget chips are all on `Bottom` too. Creating this one first puts
    // it at the bottom of that level, under every one of them — so even if the
    // art file and the geometry cap both failed, the map order would still
    // keep it off the chips. The other two guarantees (a transparent -fg plate,
    // and a wl_surface capped at the widget board's left edge) are in
    // `SkyForeground.qml`'s header, with the measurement that made them
    // necessary: `Widgets.qml:470-495`, card contrast 178.57 -> 128.96 with a
    // sky on the chips' own level.
    Variants {
        model: (shellRoot.layeredSky || shellRoot.magmaPlanet)
               ? Quickshell.screens : []
        SkyForeground {
            required property var modelData
            screen: modelData
            artEnabled: true
            artwork: Prefs.layeredWallFg
            // TRK-4172 removed the keep-out that used to be passed here.
            // Owner, with a screenshot: "it dosent truly sit behind the
            // widgets eiter and tyou can see where it dosent clear as day".
            // He was right, and the straight vertical edge he could see was
            // the widget board's left margin — the plate was drawn as three
            // viewports with the board's rectangle punched out of it.
            //
            // The hole was put there when a sky on the CHIPS' OWN LEVEL
            // measured card contrast 178.57 -> 128.96. That reason stopped
            // being true at TRK-3605, which moved every sky surface down to
            // `WlrLayer.Background`: the cards now occlude the plate by layer
            // order instead of needing a hole cut for them. Re-measured on
            // the running desktop 2026-09-15, same widget column, hole vs no
            // hole — card interior mean 33.07 -> 39.71, std 46.63 -> 47.77,
            // peak 255 -> 252. The background under the glass rose 2.6% of
            // range and the spread the text lives in did not move.
            //
            // So the cut was buying nothing and cost the whole right half of
            // the artwork: with it gone the ringed world reads for the first
            // time instead of stopping dead at the widget margin.
        }
    }

    // TRK-3085 · Owner 00:44: swirls under the glass, not in the same
    // surface. Empty mask, no zone. The Top bar stays the glass + icons.
    //
    // This used to read "AFTER Headliner (same Bottom stack — later is
    // above)", and that is no longer how it is held: TRK-3605 moved every sky
    // surface down to `WlrLayer.Background`, so this seam sits above the sky
    // because it is on a HIGHER LAYER, not because it happens to map later.
    // The ordering it wanted is now a fact rather than a race.
    // bar-live-fix 2026-11-30: since b0b62cd this window OWNS the bar's glass body and its icon tiles
    // (Bar.qml's shelf and its own tiles stand down whenever `bar_inlay` is on and `bar_body` is not
    // "legacy" - the same test is used here). So it must exist with Living paint OFF as well: gated on
    // swirl_enabled alone, paint-off removed the seam and left the bar with no body and no app icons
    // (live grab scratch/bar-live-fix/paintoff-BEFOREFIX.png). The paint inside it already hides on
    // Prefs.swirlEnabled, and BarSeam drops its air region while paint is off.
    Variants {
        model: ((Prefs.swirlEnabled
                 || (SettingsStore.stringValue("bar_inlay", "on") !== "off"
                     && SettingsStore.stringValue("bar_body", "own") !== "legacy"))
                && !Prefs.arcadeMode) ? shellRoot.barSeamScreens : []
        BarSeam {
            required property var modelData
            screen: modelData
            locked: nyxLock.locked      // bar-fog-perf: the fog stops while the session is locked
        }
    }

    Variants {
        model: (shellRoot.skyWantsWallpaper || shellRoot.skyWantsHeadliner
                || shellRoot.layeredSky) ? []
             : (shellRoot.voyageSky ? [] : Quickshell.screens)
        Starlight {
            required property var modelData
            screen: modelData
        }
    }

    // T-0207: the alien came out of 2.0. Whoever had that mark on also has its sound theme set for every app's sounds,
    // and nothing in Settings offers either any more: put the NYXUS sounds back, once: any
    // other sound theme is someone's own choice and stays.
    Process {
        running: Prefs.alienWasOn
        command: ["env", "PATH=" + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + ":" + Quickshell.env("PATH"),
                  "sh", "-c", "case \"$(gsettings get org.gnome.desktop.sound theme-name)\" in *nyxus-alien*) exec nyxus-sound set-theme nyxus ;; esac"]
    }

    // STARLIGHT VOYAGE — the 3D sky. Same bottom layer, same never-a-click
    // surface; the difference is that this one is a volume you drift through.
    // Notes on the cursor tilt and the battery/fullscreen throttle are at the
    // top of Starlight3D.qml.
    Variants {
        model: (shellRoot.skyWantsWallpaper || shellRoot.skyWantsHeadliner
                || shellRoot.layeredSky) ? []
             : (shellRoot.voyageSky ? Quickshell.screens : [])
        Starlight3D {
            required property var modelData
            screen: modelData
            // Instantiated only when sky_mode is Voyage and the Display
            // switch is on. The type default is still false (Iris Xe cost);
            // this instance is the Settings wire. Tracking defaults 0 so
            // parallax stays off until the slider leaves Still.
            // The pause follows Sys.ambientSaving (12-18): unplugged, or the
            // power-saver profile on mains, like the other ambient surfaces.
            skyEnabled: !(SettingsStore.boolValue("voyage_battery_pause", true)
                          && Sys.ambientSaving)
            parallax: SettingsStore.numberValue("voyage_tracking", 0) > 0.01
            parallaxAmount: SettingsStore.numberValue("voyage_tracking", 0)
            driftSpeed: SettingsStore.numberValue("voyage_speed", 1.0)
        }
    }

    // ── WALLPAPER MODE: A RIGHT-CLICK ON BARE DESKTOP (T-0130) ───────────
    // With `sky_mode: "wallpaper"` and no living wallpaper, the picture is
    // drawn by the external wallpaper program, which takes no input. Headliner
    // and LiveWall, the surfaces that open the desktop menu, are not created,
    // so a right-click on bare desktop did nothing. This see-through surface is
    // there for that click only. It sits on `Background`, under the desktop
    // icons (`nyxus-desktop`, Bottom), so an icon still gets its own clicks.
    // Same coordinates and same IPC door as Headliner.qml and LiveWall.qml.
    Variants {
        model: (shellRoot.skyWantsWallpaper && SettingsStore.loaded
                && !shellRoot.livingWallpaper && !shellRoot.magmaPlanet)
               ? Quickshell.screens : []
        // qmllint disable uncreatable-type
        PanelWindow {
        // qmllint enable uncreatable-type
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            exclusiveZone: -1
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "nyxus-wallpaper-click"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            Process {
                id: wallMenu
                property real px: 0
                property real py: 0
                command: ["qs", "ipc", "call", "menu", "desktop",
                          String(Math.round(px)), String(Math.round(py))]
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => {
                    wallMenu.px = mouse.x;
                    wallMenu.py = mouse.y;
                    wallMenu.running = false;
                    wallMenu.running = true;
                }
            }
        }
    }

    // The living wallpaper, per screen. Empty model = nothing exists.
    //
    // ── AND THE LAYERED WALL'S FAR HALF RIDES THE SAME SURFACE (TRK-3646) ─
    // `sky_mode: "layered"` needs an opaque `-bg` plate on `WlrLayer.Background`.
    // This IS the shell's Background wallpaper surface — it already anchors
    // full-screen on that layer, already binds a path, already handles a
    // missing file honestly, and already costs a plain `Image` when nothing is
    // stirring. Adding a second Background surface for the layered mode would
    // have been two wallpapers on one layer with nothing in either file saying
    // which was on top, which is the `WIP-783` shape exactly. So the model
    // gains a second reason to be non-empty and the picture gains a branch.
    //
    // `interactive` follows `livingWallpaper` ALONE, not this. Stirring is the
    // one thing in this build that gives up `mask: Region {}` and claims an
    // input region (LiveWall's own "THE ONE REAL TRADE"), and a layered wall
    // has not asked for that — with the living wallpaper off, the far half is
    // a still plate with an empty mask, and the solver never wakes.
    Variants {
        model: (shellRoot.livingWallpaper
                || (shellRoot.layeredSky && !shellRoot.magmaPlanet))
             ? Quickshell.screens : []
        LiveWall {
            id: liveWall
            required property var modelData
            screen: modelData
            wallEnabled: true
            // 2026-11-28 (the owner: "my background keeps moving / shakes then stops" on the rose):
            // the cursor stir was made for galaxy skies; on any other picture it ripples the subject
            // itself. Stir only galaxy/nebula/starlight walls; every other wallpaper stays still.
            interactive: shellRoot.livingWallpaper && /galaxy|nebula|starlight/i.test(String(wallpaper))
            // THE SAME STARLIGHT AS THE MSI, ON THE GALAXY (owner, 2026-11-12:
            // "keep the same but use the same ones we built"). One
            // HeadlinerSky — the one star shader, commissioned look — drawn
            // over his wallpaper through shaders/starlight-add.frag, which
            // adds only the light so the picture underneath is unchanged.
            // Only when the sky choice is the Starlight (the default).
            HeadlinerSky {
                anchors.fill: parent
                z: 100
                visible: shellRoot.skyWantsHeadliner
                active: visible && !liveWall.coveredByViewport && !PowerState.screenCovered(liveWall.screen)
                restWhenAway: true
                twinkling: !Prefs.reducedMotion
                twinkleDepth: 0.45
                layer.enabled: visible
                layer.effect: ShaderEffect {
                    fragmentShader: Qt.resolvedUrl("shaders/starlight-add.frag.qsb")
                }
            }
            displacePx: 45.0 * SettingsStore.numberValue("livewall_strength", 1.0)
            flowGain: 70.0 * SettingsStore.numberValue("livewall_strength", 1.0)
            // TRK-3607 (LIVEBIND): bind the stirred picture to the wallpaper the
            // user actually picked. `~/.config/nyxus/wallpaper.conf`'s
            // `WALLPAPER_PATH` is the one file the rest of the live shell already
            // treats as "the current wallpaper" — `nyxus-set-wallpaper` (the
            // Background page's own backend) writes it, swaybg reads it, and
            // SkyBehind.qml already FileView-watches this exact path this exact
            // way for `sky_mode: "wallpaper"`. `theme/wallpaper.json` is a second,
            // richer format (favorites/brightness/schedule) but no live shell.qml
            // consumer reads it reactively, so it is not the source of truth here
            // — wallpaper.conf is. Empty/unreadable parse falls back to
            // LiveWall's own known-good default; a chosen-but-deleted file is
            // handled inside LiveWall.qml itself (`wallpaperBroken`).
            // NOTE: `wallUrl` below is deliberately a plain `string`, not
            // `url`. A `url`-typed QML property compared with strict `!==`
            // against a JS string literal never equals it (QUrl vs. string
            // as JS values), so `wallConf.wallUrl !== ""` was ALWAYS true —
            // the empty/missing-file branch was silently unreachable and the
            // Image got handed an empty source (rendered nothing, PanelWindow
            // black behind it) instead of falling back. Caught in this seat's
            // own caged capture: an empty-conf seed painted solid black, not
            // the fallback default. String comparison first, url coercion
            // happens for free where `wallpaper: ...` assigns into the
            // url-typed property below.
            // TRK-3646: in layered mode the far half is the `-bg` plate and
            // NOT wallpaper.conf — the two halves have to come from one pair
            // or they will not register. `shellRoot.layeredSky` already
            // requires a non-empty base, so this branch never resolves empty.
            wallpaper: shellRoot.layeredSky
                       ? Prefs.layeredWallBg
                       : (wallConf.wallUrl !== "" ? wallConf.wallUrl : fallbackWallpaper)
            FileView {
                id: wallConf
                path: (Quickshell.env("HOME") || "") + "/.config/nyxus/wallpaper.conf"
                watchChanges: true
                printErrors: false
                property string wallUrl: ""
                onFileChanged: reload()
                onLoaded: wallUrl = wallConf._toUrl(wallConf._parse(text()))
                onLoadFailed: wallUrl = ""
                function _parse(raw) {
                    var lines = String(raw).split("\n");
                    for (var i = 0; i < lines.length; i++) {
                        var ln = lines[i];
                        if (ln.indexOf("WALLPAPER_PATH=") === 0) {
                            var p = ln.substring(15);
                            if (p.charAt(0) === "\"" && p.charAt(p.length - 1) === "\"")
                                p = p.substring(1, p.length - 1);
                            return p;
                        }
                    }
                    return "";
                }
                function _toUrl(p) {
                    if (!p || p.length < 2)
                        return "";
                    if (p.indexOf("file:") === 0)
                        return p;
                    return "file://" + p;
                }
            }
        }
    }

    // The border, alive (2026-08-09). Hyprland's own rose border is the
    // border again; this non-visual singleton driver pulses its brightness
    // with the music (Beat) and shifts its colour with the workload
    // (Sys.cpuPercent). No window, no layer surface, no cost when idle.
    // BorderPulse — RE-ENABLED, TRK-4173, 2026-09-15.
    //
    // It was commented out by the audit of 2026-09-08 with this note:
    //   "drove app-window border/shadow to ice+plum on every beat; widgets
    //    have a fixed 45% glacier rim, so app windows get the same"
    //
    // The observation was correct and the fix was wrong. It painted ice and
    // plum on every beat because `write()` held inline glacier/plum hex
    // literals that no look could reach — see the TRK-4173 block in
    // BorderPulse.qml, which also explains why the three `*Stops` arrays in
    // that file are a contract declaration and not the runtime palette.
    // Turning the feature off cured the symptom and cost the owner the
    // thing he had asked for; he raised it again on 2026-09-14 as "i dont
    // see the borders glowing and pulsating to the music".
    //
    // The palette is now look-aware, so the rim pulses in gold/ember on
    // MAGMA and glacier/plum on ICE, and the resting colour agrees with the
    // one Prefs.applyHyprLook() writes for the active look.
    //
    // ⚠ Do NOT also run `nyxus-beatd`. It writes col.active_border too, it
    // is not look-aware (it carries a fixed palette including magenta
    // ae206c and yellow fffe42), and the two fight. bin/nyxus-supernova:162
    // carries the same warning. Note that `nyxus-beat off` reports
    // "beat: off" while leaving the daemon alive on a stale pidfile.
    BorderPulse {}

    // ── the Spill · REMOVED on the owner's instruction, 2026-08-05 ──────
    // HORIZON §5.35 argued this was bias lighting for an operating system —
    // the glow the Line throws up onto the wallpaper, "most of what 'how they
    // almost glow' means in practice".
    //
    // It never read that way on a screen. The owner asked "what is the point
    // of the thing above the task bar" twice, unprompted, months apart; agent
    // B measured it painting a flat milky slab over the bottom 130 px of the
    // wallpaper and corrected two real bugs in it (WIP-13); agent G masked its
    // hard cut-off edge and was told "the spill goes for now" mid-task. The
    // instruction this time was explicit: get rid of the swirls above the bar.
    //
    // `Spill.qml` and B's work in it are LEFT ON DISK, not deleted — this is
    // one line, and reinstating it is the same line back. What is gone is the
    // second `nyxus-spill` layer surface, which also means one fewer live
    // Swirl at rest: WIP-8 counted exactly two, and this was one of them.
    // Spill {}

    // The Start menu is a single, edge-docked surface, so it is not
    // per-screen — one instance, shown on the focused output by the
    // compositor.
    //
    // ── the Flyout · UNLOADED, WIP-127 phase 2 ──────────────────────────
    // Every section it held now lives in SidePanel, and SidePanel answers
    // the same Bus traffic (openFlyoutAt / toggleFlyout / flyoutOpen), so
    // every caller still works. The line is commented rather than the file
    // deleted so that reverting the migration commit restores a working
    // flyout; the FILE is removed in the commit after this one, per the
    // spec's §5 sequencing — a revert must never leave neither surface.
    // Flyout {}
    Launcher {}
    Clock {}
    UsbDock {}
    // The quick sheet at the top edge (owner 2026-11-27). Builds nothing
    // until the first pull; at rest it is one 2 px strip and no timer.
    PullGlance {}
    PowerMenu {}
    // audit G1: Log out / Restart / Shut down close apps first (the card that lists what is still open)
    SessionEnd {}
    SecurityScreen {}
    // audit B1 / acc-polkit: the Nyxus password prompt runs in its OWN process (polkit-agent.qml, started and
    // watched by scripts/nyxus-polkit-agent-start), so a busy or restarting shell never swallows an admin request.
    // audit B2: Bluetooth pairing codes / PIN / authorize (bt-agent.py behind it; setting bt_pair_agent)
    BtPair {}
    // audit F8: Wi-Fi, 802.1X and VPN passwords NetworkManager asks for (nm-agent.py behind it; setting nm_password_agent)
    NmAgent {}
    Welcome {}
    Tour {}
    TaskView {}
    // ── window management (audit batch 3, 2026-12-02) ───────────────────
    // Alt+Tab switcher, snap layouts picker, and the snap preview (one per screen; no surface until a preview
    // is up). The state and the actions live in the WinCtl singleton.
    AltTab { id: altTab }
    SnapLayouts { id: snapLayouts }
    Variants {
        model: Quickshell.screens
        SnapPreview {
            required property var modelData
            screen: modelData
        }
    }
    // ── title bars for windows that have none (2026-12-04, win-titlebar) ──
    // One surface per screen; which windows get a bar and how it stays on its window: WinDeco.qml.
    Variants {
        model: Quickshell.screens
        WinBars {
            required property var modelData
            screen: modelData
        }
    }
    Binding { target: WinDeco; property: "locked"; value: nyxLock.locked }
    // ── keys that act inside the shell (T-0120, 2026-12-22) ──────────────
    // conf.d/nyxus-window-mode.conf: `global, nyxus:<name>`. The compositor tells this process directly, so no key
    // here waits for a program to start and ask over IPC. `down` runs on the press, `up` on the release. Names are
    // shared with that file; tests/test_snap_alttab_v2.py keeps the two in step.
    readonly property var keyActions: ({
        "alttab-next":     { say: "Switch windows", down: function () { shellRoot.altStep(1, ""); } },
        "alttab-prev":     { say: "Switch windows (backwards)", down: function () { shellRoot.altStep(-1, ""); } },
        "alttab-next-app": { say: "Switch between the windows of this app", down: function () { shellRoot.altStep(1, "app"); } },
        "alttab-prev-app": { say: "Switch between the windows of this app (backwards)", down: function () { shellRoot.altStep(-1, "app"); } },
        "alttab-sticky":   { say: "Switch windows, the switcher stays open", down: function () { shellRoot.altStep(1, "sticky"); } },
        "alttab-release":  { say: "Alt was let go: go to the chosen window", up: function () { altTab.release("alt-bind"); } },
        "snap-left":  { say: "Snap to the left half", down: function () { WinCtl.key("left"); } },
        "snap-right": { say: "Snap to the right half", down: function () { WinCtl.key("right"); } },
        "snap-up":    { say: "Maximise", down: function () { WinCtl.key("up"); } },
        "snap-down":  { say: "Restore or minimise", down: function () { WinCtl.key("down"); } },
        "snap-tl":    { say: "Snap to the top-left corner", down: function () { WinCtl.key("tl"); } },
        "snap-tr":    { say: "Snap to the top-right corner", down: function () { WinCtl.key("tr"); } },
        "snap-bl":    { say: "Snap to the bottom-left corner", down: function () { WinCtl.key("bl"); } },
        "snap-br":    { say: "Snap to the bottom-right corner", down: function () { WinCtl.key("br"); } },
        "snap-layouts": { say: "Snap layouts for this window", down: function () { snapLayouts.showKey(); } },
        "window-menu":  { say: "Window menu", down: function () { WinDeco.menuForActive(); } },
        "minimise":   { say: "Minimise the window", down: function () { WinCtl.minimiseActive(); } },
        "start":      { say: "Start", down: function () { Bus.toggleLauncher(); } },
        "taskview":   { say: "Task view", down: function () { Bus.toggleTaskView(); } },
        "flyout":     { say: "Quick settings", down: function () { Bus.toggleFlyout(); } },
        "clipboard":  { say: "Clipboard history", down: function () { Bus.openFlyoutAt("clipboard"); } },
        "pulldown":   { say: "Quick Workspace", down: function () { Bus.togglePullDown(); } },
        "power":      { say: "Power menu", down: function () { Bus.togglePower(); } },
        // The left mouse button, as the compositor sees it (bindn, the click itself still reaches the window):
        // drag-to-edge snapping samples the pointer only while it is held.
        "lmb":     { say: "Left mouse button (window drag snapping)", down: function () { WinCtl.lmb(true); }, up: function () { WinCtl.lmb(false); } },
        // Super + right button (resize), so a title bar follows the resize
        "rmb":     { say: "Right mouse button (window resize tracking)", down: function () { WinCtl.rmb(true); }, up: function () { WinCtl.rmb(false); } },
        // Keys that move, resize or centre a window without Hyprland announcing it (centerwindow, resizeactive):
        // wakes the title-bar re-check for its hot window, so the bars follow with zero polling while idle.
        "winpoke": { say: "Window moved or resized by a key (title bars re-check)", down: function () { WinDeco.warm(); } }
    })
    // Snap Assist and the layouts picker hold the keyboard while they are up, and the compositor gives no window the
    // focus while a surface does that: they close before the switcher takes its first step.
    function altOpen(dir, kind) {
        snapLayouts.yieldKeys();
        return altTab.step(dir, kind);
    }
    // with the switcher switched off, Alt+Tab is the plain "next window" it was before there was one. If a surface had
    // to let the keyboard go first, the step waits until the compositor knows; steps pressed meanwhile wait with it.
    function altStep(dir, kind) {
        var held = snapLayouts.yieldKeys();
        if (shellRoot.altOpen(dir, kind) !== "off") return;
        if (!held && !altCycle.running) { WinCtl.cycle(dir); return; }
        altCycle.dirs.push(dir);
        altCycle.start();
    }
    Timer {
        id: altCycle
        property var dirs: []
        interval: 45
        onTriggered: {
            var todo = altCycle.dirs;
            altCycle.dirs = [];
            todo.forEach(function (dir) { WinCtl.cycle(dir); });
        }
    }
    // Only with Hyprland; the protocol does not exist elsewhere.
    Variants {
        model: WinCtl.haveHypr ? Object.keys(shellRoot.keyActions).map(function (n) { return { name: n, say: shellRoot.keyActions[n].say }; }) : []
        GlobalShortcut {
            id: shellKey
            property var modelData
            appid: "nyxus"
            name: shellKey.modelData.name
            description: shellKey.modelData.say
            onPressed: WinCtl.shellKey(shellKey.modelData.name, true)
            onReleased: WinCtl.shellKey(shellKey.modelData.name, false)
        }
    }
    // PRP-0293: Snap Assist and the layouts picker hold exclusive keyboard focus while open; yield it before other
    // shell keys run. Mouse buttons, winpoke and key releases leave them alone; snap-* closes Snap Assist inside
    // WinCtl.key(); alttab-* calls yieldKeys() inside altStep() so it knows whether the grab had to drop first.
    readonly property var _keepSnapKeys: ({
        "lmb": true, "rmb": true, "winpoke": true, "alttab-release": true,
        "snap-left": true, "snap-right": true, "snap-up": true, "snap-down": true,
        "snap-tl": true, "snap-tr": true, "snap-bl": true, "snap-br": true,
        "alttab-next": true, "alttab-prev": true, "alttab-next-app": true,
        "alttab-prev-app": true, "alttab-sticky": true
    })
    Connections {
        target: WinCtl
        function onShellKey(name, down) {
            var act = shellRoot.keyActions[name], run = act ? (down ? act.down : act.up) : null;
            if (!run) return;
            if (down && !shellRoot._keepSnapKeys[name]) snapLayouts.yieldKeys();
            run();
        }
    }
    // "the shell takes the keys": its process number, beside this compositor's own socket. The second line of each
    // key in nyxus-window-mode.conf reads it and stays out of the way while this process is alive.
    FileView {
        path: WinCtl.haveHypr ? Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/nyxus-keys" : ""
        preload: false
        printErrors: false
        Component.onCompleted: if (WinCtl.haveHypr) setText(String(Quickshell.processId) + "\n")
    }
    Toasts {}
    // Volume / mic / brightness OSD. Self-driving: Pipewire for volume+mic,
    // udev+brightnessctl for the backlight. No hyprland.conf edit — the keys
    // already change the values; this surface reads them. See Osd.qml.
    Osd {}

    // TRK-1700..1702 — THE ROOMS: your workspaces as a 2-D grid you walk with
    // CTRL+ALT+arrows, the little map (SUPER+ALT+M), the arrival nameplate,
    // and the carry key (SUPER+G). The fast path is `qs ipc call house …`,
    // one batched hyprctl per move.
    // DEFAULT ON (the owner's headline ask) — but the switch is real and OFF
    // costs nothing: this LazyLoader never builds the HUD, so the Rooms
    // singleton is never constructed, no map or plate window exists, and the
    // `house` IPC target is absent. The shard's binds then fall back to
    // nyxus-house, which also exits 0 with a note while the pref is off, and
    // the shard declares no workspace and no layer rule at all, so a desktop
    // with the Rooms switched off is the desktop that was there before.
    LazyLoader {
        active: Prefs.stationEnabled
        Station {}
    }
    // Pointer trail (2026-08-20). Empty model = no Overlay and the
    // hyprctl loop in PointerCursor stays stopped. Not a veil (WIP-783).
    Variants {
        model: Prefs.pointerTrailEnabled ? Quickshell.screens : []
        PointerTrail {
            required property var modelData
            screen: modelData
        }
    }

    // Now-playing card above the bar centre. Dock it and the Gauge Crest
    // holds the compact line (same slot as a notice). Off in Appearance.
    MediaCrest {}
    RecordHud {}
    PrivacyPill {}   // sec-indicators (Q-032): mic / camera / screen in use, top-right

    // The emoji & symbol picker (WIP-704 · GAP-B7 · GAP-923). One instance,
    // like the Launcher: a single edge-less overlay the compositor centres,
    // shown on the focused output.
    //
    // Declared rather than Loader-wrapped for the same reason `Settings` is:
    // a PanelWindow with `visible: false` holds no layer surface, no buffer
    // and no frames, and the picker owns NO timer — see EmojiPicker.qml's
    // header. A Loader would only move where the same object is built.
    //
    // ⚠ Deliberately NOT rofi. `rofi-emoji` is packaged and unreferenced, and
    // `WIP-557` is the row that says a second unthemed rofi surface is the
    // defect, not the fix.
    EmojiPicker {}

    // The desktop widgets (WIP-140 §4). Off by default; Prefs gates every
    // chip, so with no settings.json this is dormant — no windows mapped,
    // no timers running.
    // Widget themes: the faces' ambient motion stands down under the lock.
    Widgets { locked: nyxLock.locked }

    // The Rail (WIP-127). One instance: a single edge-docked surface like the
    // Launcher and the Flyout, shown on the focused output.
    SidePanel { id: sideRail }

    // The context menu (WIP-126). One instance, not per-screen: only one menu
    // can be open at a time by definition, and `Menu` carries which screen the
    // click came from.
    //
    // Declaration order does NOT decide what covers what here — these are
    // separate wlr-layer-shell surfaces, and the COMPOSITOR stacks them by
    // `WlrLayershell.layer`. ContextMenu is on Overlay and SidePanel on Top,
    // so the menu is above the panel no matter where either line sits in this
    // file. Written down because the QML instinct is to reorder these two and
    // expect it to change something; it would not.
    ContextMenu {}

    // Keybinds live in Hyprland and reach the running shell through this one
    // handler: `qs ipc call nyxus launcher` etc. The daily edition binds
    // Super, Super+A and Super+N to these (see build-iso.sh daily block).
    // ── MASTER SETTINGS ─────────────────────────────────────────────────
    // The control center, in the shell's own glass. One instance: a single
    // application window, not per-screen, and not a layer surface — see the
    // header of `Settings.qml` for why a control center is a FloatingWindow
    // and everything else here is not.
    //
    // Each app is in an AppSlot (perf-memory-1212): a FloatingWindow that is not visible still costs its whole object tree, and once shown it keeps its
    // scene graph, GL context and textures. 22 windows built at login were two thirds of the shell's memory. An AppSlot builds the
    // app when it is first opened and keeps it until memory is short or it has sat closed for 15 min (AppPolicy.qml); the everyday set (warm) is built at login. AppDoors answers the IPC targets meanwhile. One line each: gen-app-doors.py
    // reads them. Named by `src`, never written `App {}` (login-speed-1213): an app written inline is compiled before the first frame
    // can be drawn (1.7 s of 4 s at every start; AppSlot.qml, COMPILED LATE); by `src` it is compiled after the desktop is up.
    AppSlot { id: qmlsettingsSlot; target: "qmlsettings"; flag: "settingsOpen"; warm: true; bootMs: 16000; src: "Settings.qml" }
    AppSlot { id: conditionSlot; target: "condition"; flag: "conditionOpen"; src: "Condition.qml" }
    AppSlot { id: notesSlot; target: "notes"; flag: "notesOpen"; warm: true; bootMs: 7000; src: "Notes.qml" }
    AppSlot { id: calculatorSlot; target: "calculator"; flag: "calculatorOpen"; src: "Calculator.qml" }
    AppSlot { id: mediaSlot; target: "media"; flag: "mediaOpen"; warm: true; bootMs: 13000; src: "Media.qml" }
    AppSlot { id: filesSlot; target: "files"; flag: "filesOpen"; warm: true; bootMs: 10000; src: "Files.qml" }
    AppSlot { id: storeSlot; target: "store"; flag: "storeOpen"; src: "Store.qml" }
    AppSlot { id: readerSlot; target: "reader"; flag: "readerOpen"; src: "Reader.qml" }
    AppSlot { id: editorSlot; target: "editor"; flag: "editorOpen"; src: "Editor.qml" }
    AppSlot { id: mailSlot; target: "mail"; flag: "mailOpen"; boot: mailAccounts.text().length > 4; bootMs: 12000; src: "Mail.qml" }
    AppSlot { id: calendarSlot; target: "calendar"; flag: "calendarOpen"; warm: true; bootMs: 11500; src: "CalendarApp.qml" }
    AppSlot { id: viewerSlot; target: "viewer"; flag: "viewerOpen"; src: "Viewer.qml" }
    AppSlot { id: archiveSlot; target: "archive"; flag: "archiveOpen"; src: "Archive.qml" }
    AppSlot { id: weatherSlot; target: "weather"; flag: "weatherOpen"; src: "Weather.qml" }
    AppSlot { id: clockappSlot; target: "clockapp"; flag: "clockAppOpen"; warm: true; bootMs: 8500; src: "ClockApp.qml" }
    AppSlot { id: screenshotSlot; target: "screenshot"; flag: "screenshotOpen"; stay: true; bootMs: 4000; src: "Screenshot.qml" }
    AppSlot { id: helpSlot; target: "help"; flag: "helpOpen"; src: "Help.qml" }
    AppSlot { id: hardwareSlot; target: "hardware"; flag: "hardwareOpen"; src: "Hardware.qml" }
    AppSlot { id: sysmonSlot; target: "sysmon"; flag: "sysmonOpen"; src: "Sysmon.qml" }
    AppDoors { slots: ({ qmlsettings: qmlsettingsSlot, condition: conditionSlot, notes: notesSlot, calculator: calculatorSlot, media: mediaSlot, files: filesSlot, store: storeSlot, reader: readerSlot, editor: editorSlot, mail: mailSlot, calendar: calendarSlot, viewer: viewerSlot, archive: archiveSlot, weather: weatherSlot, clockapp: clockappSlot, screenshot: screenshotSlot, help: helpSlot, hardware: hardwareSlot, sysmon: sysmonSlot }) }
    // Mail works in the background only once there is an account (mail-io.py's list of them); without one it is never built.
    FileView { id: mailAccounts; path: (Quickshell.env("HOME") || "") + "/.config/nyxus/mail/accounts.json"; printErrors: false; blockLoading: true }
    // The focus session's buttons in the flyout and on its toasts: the session itself lives in the Clock app.
    Connections {
        target: Bus
        // Bus.openSettings(page): Settings maps its own window when it hears this; not built yet, it hears it once it is
        function onSettingsRequested(key) { if (!qmlsettingsSlot.ready) qmlsettingsSlot.run(function () { Bus.settingsRequested(key); }); }
        function onFocusCommand(cmd) { if (!clockappSlot.ready) clockappSlot.run(function () { Bus.focusCommand(cmd); }); }
    }

    // ── the two settings singletons that must be ALIVE, not merely present ──
    // A QML singleton is constructed on FIRST USE. Both of these do their work
    // whether or not anybody opens Settings, so if the only references to them
    // were inside `Settings.qml` they would come into existence the first time
    // the window opened and not a moment sooner — the USB toast would never
    // fire until you had been to the USB page, and your pointer speed would
    // not be applied at login.
    //
    // `Component.onCompleted` touching each one is what brings them up with
    // the shell. It costs nothing: HyprApply pushes one hyprctl batch, and
    // UsbWatch runs `lsblk` once and then opens a udev stream that is idle
    // until the kernel says something — and only if the user has left one of
    // its two switches on.
    //
    // BatteryWatch (GAP-933) is the third and it is the clearest case of the
    // trap: its whole job is to warn you before the machine dies, and left
    // untouched here it would not exist until somebody opened Settings ▸
    // Notifications — i.e. it would warn nobody, ever, while its switch sat
    // there defaulting ON. It owns no timer and no subprocess; touching it
    // reads two properties UPower is already publishing.
    Item {
        visible: false
        Component.onCompleted: {
            SettingsStore.enableHistory();      // "who changed that?": this shell keeps the list, no other instance does
            HyprApply.apply();
            CalSync.start();       // event alerts and subscribed calendars, window or no window
            UsbWatch.refresh();
            PhoneHub.start();      // phone-hub-1211: the cable watch (one idle helper; off with phone_hub = false)
            BatteryWatch.start();
            LinkWatch.start();
            NetWatch.start();
            NearbyShare.start();
            RecordWatch.start();
            UpdateWatch.start();
            UpdateReport.start();
            DiskGuardian.start();
            SessionRestore.start();
            // to-do S2: the user's own binds (Settings ▸ Keyboard shortcuts)
            // come back at login and after every Hyprland reload.
            UserBinds.start();
        }
    }

    LazyLoader { source: "PrinterWatch.qml"; active: true }     // T-0162: runs a helper only when a printer is set up

    // TRK-1273 — the timing-budget watchdog (`shell/Perf.qml`): stalls,
    // sampled frames and timed IPC to ~/.local/state/nyxus/perf.log. One
    // line, outside every window (the WIP-245 crash rule).
    Perf { id: perfWatch }

    IpcHandler {
        target: "nyxus"
        // TRK-1270 — `qs ipc call nyxus ping` → `pong`. The smoke probe's
        // readiness door. A STRING, not void, because `qs ipc call` exits 0
        // even when the target does not exist (see the `lock` handler).
        function ping(): string { return perfWatch.time("ping", function () { return "pong"; }); }
        // Soft reload without killing this process. `qs kill` is forbidden
        // on the look-seat (HANDOFF preview ruling). false = keep windows.
        // Never Quickshell.reload(true) from this handler: it stacks a second
        // shell tree (3 bars / 3 widget boards) instead of replacing.
        function reload(): string { Quickshell.reload(false); return "reloading"; }
        function launcher(): void { Bus.toggleLauncher(); }
        // overlay-bug escape hatch: `qs ipc call nyxus release` closes every
        // popup / menu / grab. String return: `qs ipc call` exits 0 regardless.
        function release(): string { Bus.releaseOverlays(); return "released"; }
        function condition(): void { Bus.toggleCondition(); }
        function flyout(): void { Bus.toggleFlyout(); }
        // TRK-2400 — `qs ipc call nyxus flyoutAt sound`. The flyout shows ONE
        // section at a time and the rail is the switcher, so `flyout` alone
        // could only ever open Quick: nine of the ten sections were
        // unreachable from a script and therefore unphotographable in a
        // nested-preview run. That is precisely how a surface ships without
        // anyone having looked at it. `Bus.openFlyoutAt` already exists and
        // already carries the alias map; this is the door to it.
        function flyoutAt(section: string): void { Bus.openFlyoutAt(section); }
        // TRK-2987 — `qs ipc call nyxus flyoutGeom`. `win` is the mapped
        // PanelWindow (`winH`), not the 996 exclusive-zone leftover. The
        // CARD is `panelH`. `body=MAX` means the Flickable cast missed and
        // the card clamped to `panelCap` (failure direction is the ceiling,
        // never a stub).
        function flyoutGeom(): string {
            return "win=" + sideRail.height
                 + " cap=" + sideRail.panelCap
                 + " h=" + sideRail.panelH
                 + " chrome=" + sideRail.panelChrome
                 + " body=" + (sideRail.bodyNatural > 1e6 ? "MAX" : Math.round(sideRail.bodyNatural))
                 + " key=" + sideRail.activeKey
                 + " exp=" + (sideRail.expanded ? "1" : "0");
        }
        function power(): void { Bus.togglePower(); }
        function taskview(): void { Bus.toggleTaskView(); }
        // Owner 2026-11-27. `barHold` keeps the quiet bar's icons on show
        // until it is called again, and answers with the state it left.
        function barHold(): string { Bus.barHeld = !Bus.barHeld; return Bus.barHeld ? "held" : "released"; }
        // Night Light, the same path as the flyout tile (SettingsStore.setValue ->
        // HyprApply). on | off | toggle; returns the new state. For a keybind or a test.
        function nightlight(state: string): string {
            var on = SettingsStore.boolValue("display_nightlight", false);
            var want = state === "on" ? true : state === "off" ? false : !on;
            SettingsStore.setValue("display_nightlight", want);
            return want ? "on" : "off";
        }
        // `pulldown` drops / lifts the quick sheet at the top edge (PullGlance.qml)
        // and answers with the state it left.
        function pulldown(): string { Bus.togglePullDown(); return Bus.pullDownOpen ? "open" : "closed"; }
        // The clock surface is the fifth overlay and was the only one with no
        // IPC door, so the one thing a person can only reach by CLICKING the
        // bar clock was also the one thing no nested-preview run could ever
        // photograph — which is part of why `WIP-640(c)` (it opened in the
        // wrong corner and had no month grid) survived two live walks. One
        // line, the same `Bus.toggle*` shape as its four neighbours.
        function clock(): void { Bus.toggleClock(); }
        // WIP-704 — Super+. `qs ipc call nyxus emoji`. Same `Bus.toggle*`
        // shape as its five neighbours, so the picker is reachable from a
        // keybind, from a nested-preview run and from a script without any
        // one of those being a special case.
        function emoji(): void { Bus.toggleEmoji(); }
        function closeAll(): void { Bus.closeAll(); }
        // Super+M. No title-bar minimize control. Click the Row icon to raise.
        function minimize(): void { Tasks.minimizeActive(); }

        // `qs ipc call nyxus settings` opens Home; `settingsAt <key>` opens a
        // subject. The key is the SAME one `nyxus-settings <key>` takes, which
        // is what lets the sixteen existing deep links in the shell move over
        // one at a time instead of all at once.
        function settings(): void { Bus.toggleSettings(); }
        function settingsAt(key: string): void { Bus.openSettings(key); }
        function notes(): string { Bus.openNotes(); return "notes"; }
        function calculator(): string { Bus.openCalculator(); return "calculator"; }
        function media(): string { Bus.openMedia(); return "media"; }
        function files(): string { Bus.openFiles(); return "files"; }
        function store(): string { Bus.openStore(); return "store"; }
        function reader(): string { Bus.openReader(); return "reader"; }
        function editor(): string { Bus.openEditor(); return "editor"; }
        function mail(): string { Bus.openMail(); return "mail"; }
        function calendar(): string { Bus.openCalendar(); return "calendar"; }
        function viewer(): string { Bus.openViewer(); return "viewer"; }
        function archive(): string { Bus.openArchive(); return "archive"; }
        function weather(): string { Bus.openWeather(); return "weather"; }
        function clockapp(): string { Bus.openClockApp(); return "clock"; }
        // close counterparts (the dedicated `calculator dismiss` / `clockapp dismiss` targets exist already)
        function calculatorClose(): string { Bus.calculatorOpen = false; return "hidden"; }
        function clockappClose(): string { Bus.clockAppOpen = false; return "hidden"; }
        function screenshot(): string { Bus.openScreenshot(); return "screenshot"; }
        function help(): string { Bus.openHelp(); return "help"; }
        function keys(): string { Bus.openHelpAt("@keys"); return "help: keyboard shortcuts"; }
        function hardware(): string { Bus.openHardware(); return "hardware"; }
        function sysmon(): string { Bus.openSysmon(); return "sysmon"; }
    }

    // ── THE LOCK SCREEN ──────────────────────────────────────────────────
    // The animated lock surface (`Lock.qml`) runs in its OWN process since
    // 2026-12-05 (lock-shell.qml, supervised by `nyxus-lock-shell`); this shell
    // only mirrors its state (LockState, top of ShellRoot).
    //
    // `nyxus-lock-guard` is still the single choke point for every lock route
    // (Super+L, hypridle's timer, before-sleep, the desktop menu) and still
    // refuses to lock an account with no password — the WIP-114 trap that cost
    // the owner a session. The guard PRE-FLIGHTS `ready` on the LOCK process and
    // falls back to `hyprlock` if it does not answer, so a lock process that
    // failed to load costs the eye candy and never the session.

    // ── THE SCREENSAVER (owner commission, 2026-08-17) ───────────────────
    // "set a screensaver as well that really works and then goes to login
    // after so long after that as well."
    //
    // Declared AFTER `Lock` and directly beside it because they are two stages
    // of one chain, not two features: idle → this → (further idle) → the lock
    // above. It costs nothing until it engages — with `shown` false its
    // `Variants` model is empty, so there is no window, no layer surface and no
    // shader, the same construction the four skies use.
    //
    // ⚠ IT DOES NOT LOCK, and it must not learn how. `nyxus-lock-guard` is
    // still the single choke point for every lock route, and hypridle's own
    // `lock_secs` listener is what hands over to it. See Screensaver.qml for
    // why splitting the chain across the two is the safe arrangement.
    Screensaver {
        // The one wire between the two stages. With the lock up the saver
        // stands down: it could never obscure a session-lock surface anyway,
        // but left alone it would sit underneath it stepping a 25 Hz twinkle
        // for the whole time the machine was locked, and nothing would take it
        // down — the saver hides on INPUT, and the lock arriving is not input.
        blocked: nyxLock.locked
    }

    // ── window management IPC (audit batch 3) ────────────────────────────
    // `nyxus-alttab` (the Alt+Tab binds) and `nyxus-snap-window` (Super+arrows) call these; every function
    // returns a string so the caller can tell "done" from "the shell is not answering" and fall back.
    // Recovery probe: `qs ipc call recovery state` → what the start-up crash check decided and what is open now.
    // `qs ipc call recovery crash DIGEST.json` (bin/nyxus-crash-view, a crash notification's "View report") → opens
    // Settings ▸ Recovery on that report and answers "showing"; any other answer sends nyxus-crash-view to its text
    // fallback (PRP-0050: without this door every "View report" opened a terminal). tests/test_ipc_calls_have_handlers.py
    // keeps every `qs ipc call TARGET FUNCTION` in the tree answered.
    IpcHandler {
        target: "recovery"
        function state(): string { return SessionRestore.status + " | open=" + SessionRestore.openNow().join(","); }
        function crash(path: string): string { return Bus.showCrash(path); }
    }
    IpcHandler {
        target: "alttab"
        function next(): string { return shellRoot.altOpen(1, ""); }
        function prev(): string { return shellRoot.altOpen(-1, ""); }
        function nextApp(): string { return shellRoot.altOpen(1, "app"); }
        function prevApp(): string { return shellRoot.altOpen(-1, "app"); }
        function sticky(): string { return shellRoot.altOpen(1, "sticky"); }
        // the same, stamped with the time the caller sent it (ms since the epoch): `nyxus-alttab` gives up after 0.4 s
        // and does the old blind cycle itself, so a call that was held up must not ALSO open the switcher later
        function nextAt(t: string): string { return WinCtl.fresh(t) ? shellRoot.altOpen(1, "") : "stale"; }
        function prevAt(t: string): string { return WinCtl.fresh(t) ? shellRoot.altOpen(-1, "") : "stale"; }
        function nextAppAt(t: string): string { return WinCtl.fresh(t) ? shellRoot.altOpen(1, "app") : "stale"; }
        function prevAppAt(t: string): string { return WinCtl.fresh(t) ? shellRoot.altOpen(-1, "app") : "stale"; }
        function stickyAt(t: string): string { return WinCtl.fresh(t) ? shellRoot.altOpen(1, "sticky") : "stale"; }
        function release(): string { return altTab.release(); }
        function commit(): string { return altTab.commit(); }
        function cancel(): string { return altTab.cancel(); }
        function state(): string { return altTab.stateJson(); }
    }
    IpcHandler {
        target: "winsnap"
        // left | right | up | down | tl | tr | bl | br — the Super+arrow state machine, on the active window
        function key(dir: string): string { return WinCtl.key(dir); }
        function keyAt(dir: string, t: string): string { return WinCtl.fresh(t) ? WinCtl.key(dir) : "stale"; }
        // put the active window in a zone outright: left | right | tl | tr | bl | br | max | f:fx,fy,fw,fh | none
        function zone(z: string): string {
            if (!WinCtl.haveHypr) return "no compositor";
            WinCtl.sync(function () {
                var a = WinCtl.activeAddr;
                if (!a) return;
                if (z === "none") WinCtl.unsnap(a); else WinCtl.snap(a, z);
            });
            return "ok";
        }
        function layouts(): string { return snapLayouts.showKey(); }
        function layoutsState(): string { return snapLayouts.stateJson(); }
        // the left button, for a compositor without the global-shortcut bind: 1 = down, 0 = up
        function lmb(down: string): string { WinCtl.lmb(down === "1"); return down === "1" ? "down" : "up"; }
        function preview(): string { return JSON.stringify(WinCtl.preview); }
    }
    IpcHandler {
        target: "winbar"
        function status(): string { return WinDeco.status(); }
        // every window, whether it has a Nyxus title bar, and why
        function why(): string { return WinDeco.why(); }
        // the window menu for the window you are in (Alt+Space)
        function menu(): string { return WinDeco.menuForActive(); }
        // always | never | auto for an app (its window class)
        function mode(cls: string, m: string): string {
            if (["always", "never", "auto"].indexOf(m) < 0) return "always | never | auto";
            WinDeco.setMode(cls, m);
            return cls + " = " + m;
        }
        // the master switch (the same one as Settings › Windows › Title bars): 1 = on, 0 = off
        function enable(on: string): string { SettingsStore.setValue("win_bars", on === "1"); return on === "1" ? "on" : "off"; }
        // the right button, for a compositor without the global-shortcut bind: 1 = down, 0 = up
        function rmb(down: string): string { WinCtl.rmb(down === "1"); return down === "1" ? "down" : "up"; }
        // what the winpoke global shortcut does (a key that moved or resized a window without an event); for a
        // compositor without the protocol, and for the fence
        function poke(): string { WinDeco.warm(); return "warm"; }
    }
    IpcHandler {
        target: "winctl"
        function status(): string { return WinCtl.status(); }
        function dump(): string { return WinCtl.dump(); }
        function sync(): string { WinCtl.sync(); return "syncing"; }
        function save(): string { WinCtl.flushStore(); return "saved"; }
        function forget(): string { WinCtl.forgetAll(); return "forgotten"; }
    }

    IpcHandler {
        target: "lock"

        // proc-isolation (2026-12-05): the lock screen is its own process now, and IT answers
        // ready / engage (`qs -p …/lock-shell.qml ipc call lock …`, which is what
        // nyxus-lock-guard calls). This shell keeps only `state`, mirrored from the lock
        // process's marker, because nyxus-shell-restart asks THIS instance before it restarts
        // it. `ready` is deliberately absent here: a caller that reaches this instance by
        // mistake must never be told it can lock.
        //
        // ⚠ Every function returns a STRING: `qs ipc call` exits 0 even when the target does
        // not exist ("Target not found."), so callers match the OUTPUT, never the exit code.
        function state(): string { return nyxLock.locked ? "locked" : "open"; }
        function role(): string { return "main-shell"; }
    }
}
