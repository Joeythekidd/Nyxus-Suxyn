// NYXUS Daily Driver — Start menu, as a Swell.
//
// HORIZON §5.4: it rises out of the horizon AT THE POINT YOU TOUCHED. You
// open it from the Sigil in the bottom-left, so it grows there — flush to the
// bottom and to the left edge, rounded on the one corner that faces open
// space, with the living paint at its base continuous with the Line.
//
// ── 2026-08-05 · the Atrium ─────────────────────────────────────────────
// The 08-05 rebuild fixed the CONTENT: no dead tiles, real recents, a search
// that searches, live vitals. All of that stands and none of it is touched
// here. What it did not fix, and what the owner still calls "too plain, too
// bla", is the SHAPE of the page — photographed at full size, the fault is
// that every element on it has the same weight:
//
//   · 31 identical 54 px plates in one undifferentiated grid. Nothing is
//     more important than anything else, so the eye has nowhere to land and
//     the whole page reads as a spreadsheet of software.
//   · The masthead was a name, a dot and two glyphs on flat black. The most
//     personal surface in the system opened with no colour on it at all.
//   · Sections were divided by `Rectangle { height: 1; color: grey }` — the
//     one material §3.5 says this palette does not contain.
//
// So the page now has three tiers instead of one:
//   the Masthead   who you are, on a band of the sweep. Lock and Power.
//   the Pinned     six large tiles for the things you actually open. This is
//                  the tier that was missing, and it is why a flat grid of
//                  31 could never look designed.
//   the Grid       everything else, still normalised to one visual set.
// and the glance column on the right keeps the machine's live state.
//
// ── the rules this file still obeys ─────────────────────────────────────
// · EVERY tile launches something that SHIPS. Checked against
//   iso-builder/nyx-profile/packages.x86_64 and airootfs/usr/local/bin.
//   The preview host has extra software installed, so a dead tile looks
//   fine here and is only dead on a real boot — the trap this list fell
//   into once already (docs/SYSTEM_QUALITY_FINDINGS_2026-08-03.md P1).
// · Nothing on this surface is invented. A section with no real data hides
//   or says so; it never shows a plausible placeholder. In particular
//   PINNED is a fixed curated six, NOT a "most used" list — this build has
//   no usage tracking and a made-up frecency order would be exactly the
//   kind of plausible lie the rest of this file exists to avoid.
// · ⛔ NO POLLING while the menu is shut (the hyprlock lesson, Sys.qml).
//   Recents read once per open. Vitals are bound to `Bus.launcherOpen`.
// · No hex literals — Theme.qml owns colour (Theme.qml rule 1).
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import "StartCalc.js" as StartCalc

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    // Held OnDemand. Binding Exclusive to launcherOpen remapped the
    // layer — nested grim of nyxus-launcher was wallpaper only.
    // forceActiveFocus on open still runs.
    // See Bar.qml: the blur floor only matches ^(nyxus.*)$.
    WlrLayershell.namespace: "nyxus-launcher"
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: !Prefs.arcadeMode

    // The real login name — the same call the Flyout's user card uses, so
    // the two surfaces cannot disagree about who is logged in.
    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"
    // The account picture lives at ~/.face — the same file Settings ▸ Account
    // writes and AccountsService reads, so the tile here, the greeter and the
    // Account page can never disagree about your photo.
    readonly property string homeDir: Quickshell.env("HOME") || ("/home/" + userName)

    // 2026-08-19 · owner palette map: ice rest/hover/Settings;
    // magma = power. Violet is notifications (Toasts / flyout), not here.
    readonly property color iceInteractive: Theme.stateLayer[0]
    readonly property color icePrimary:     Theme.stateLayer[5]
    readonly property color iceHairline:    Theme.lookSeam
    readonly property color magmaInteractive: Theme.paintLayers.magma[0]

    // ── the apps ─────────────────────────────────────────────────────────
    // `cat` drives the chips. Keep it to the five that exist; a category
    // with two things in it is a worse answer than no category.
    //
    // 2026-08-09: cut to the real 18-app nyxus_*.py roster the owner
    // confirmed, plus the handful of non-nyxus / OS-integration tiles that
    // were never part of that trim (Web Browser, Mail, Music, Video,
    // Account, the two @flyout: routes). Doctor retired into Settings.
    // Reminders/Clock/Tour were nyxus-prefixed apps outside the confirmed
    // 18 and are cut with them — this table must never list a tile the
    // build does not ship (see the rule two comments up).
    //
    // ⚠ THIS ARRAY IS HARDCODED AND NOTHING SCANS .desktop FILES. So the
    // Start Menu roster and the freedesktop roster are two separate lists
    // that must be changed TOGETHER — WIP-459. Gate 13q13 checks this array
    // against the same ROSTER set it checks usr/share/applications against,
    // but only for tiles whose exec begins with "nyxus-". Video is the
    // packaged-mpv extra (WIP-460 / TRK-3071): exec is `nyxus-video` so the
    // tile opens a window; 13q13 treats that wrapper as mpv, not a roster
    // Nyxus app (no AppSpec, no Settings sub-section). A bare `mpv` tile
    // prints usage and exits 0 — 13q13 now fails that.
    //
    // 2026-08-12, WIP-490 — THE OWNER APPROVED A ROSTER REDUCTION from 20
    // visible entries to roughly 12. Four tiles were FOLDED, meaning the
    // launcher entry is gone and the capability is not: Backup and Updater
    // (Settings' Backup and Updates pages own them, and each page's Tools
    // group has an "Open NYXUS <app>" row that execs the binary), Wallpaper
    // Studio (Settings' picker, and the desktop right-click "Change
    // wallpaper…" at Bar.qml:1599 which also execs the binary), and
    // Clipboard (SidePanel.qml's CLIPBOARD section is the summon surface,
    // Settings' Clipboard page the configuration). Weather was proposed for
    // the same treatment and DELIBERATELY KEPT — the desktop and lock
    // widgets are read-only views of nyxus-lock-weather's two-string cache
    // and Settings has no weather page, so the app is the only forecast on
    // the build. Reasoning in full in nyxus-weather.desktop's header.
    // TRK-4143 — the roster literal. Read `allApps` instead; it is this list
    // with unavailable entries removed. Splitting the two gives one place
    // where a tile can be withheld, so pins, search, categories and the
    // Daily/Classic rosters can never disagree about whether an app exists.
    readonly property var appRoster: [
        { name: qsTr("Files"),          icon: "nyxus-files"        ,      exec: "@files",                 cat: "apps"   },
        { name: qsTr("Web Browser"),    icon: "chromium",                 exec: "chromium",               cat: "apps"   },
        { name: qsTr("Mail"),           icon: "thunderbird",              exec: "thunderbird",            cat: "apps"   },
        // nyxus-notes, NOT nyxus-notepad. WIP-450 made nyxus-notes.desktop
        // the visible "Notes" and hid/renamed Notepad, but this array was
        // not moved with it — so the Start Menu tile called Notes went on
        // opening the 817-line editor that WIP-450 retired, while the
        // freedesktop layer opened the SPEC §2 workstation. Two rosters,
        // one name, two different apps: the exact WIP-459 hazard.
        { name: qsTr("Notes"),          icon: "nyxus-notes"            ,  exec: "@notes",                 cat: "apps"   },
        { name: qsTr("Calendar"),       icon: "nyxus-calendar" ,          exec: "@calendar",              cat: "apps"   },
        { name: qsTr("Weather"),        icon: "nyxus-weather"     ,       exec: "@weather",               cat: "apps"   },
        { name: qsTr("Store"),          icon: "nyxus-store"            ,  exec: "@store",                 cat: "apps"   },
        // TRK-3756/3757, 2026-09-06 -- the owner's two built apps ("i built a
        // couple apps i need to make sure those have app icons and that
        // they are real apps"). Both were sitting on his machine with no
        // .desktop, no icon and no roster tile -- invisible to Start and to
        // 13q37's roster check either way. Added here AND to 13q13's ROSTER
        // in verify-profile.sh, the same two-place addition WIP-306 (Media)
        // and WIP-461 (Help) made -- a tile here with no roster entry fails
        // 13q13 as "extra"; a roster entry with no tile here fails 13q37.
        //
        // THEY SIT HERE, INSIDE THE apps GROUP, AND NOT AT THE END OF THE
        // ARRAY. Appended after the tools group on 2026-09-07 they were
        // present, correct, and drew in the grid's LAST row -- below the
        // fold of a 240px-floored Flickable, so the first thing the owner
        // saw after the deploy was a Start menu that still did not show
        // his apps. Order in this array IS the visible order; a tile the
        // user has to scroll to find has not been added as far as he is
        // concerned.
        { name: qsTr("Helm"),           icon: "nyxus-helm",               exec: "nyxus-helm",             cat: "apps"   },
        { name: qsTr("House"),          icon: "nyxus-house",              exec: "nyxus-house",            cat: "apps", keys: "helm tvs lights govee roku vizio house lamp strip" },
        { name: qsTr("Cards"),          icon: "nyxus-cards",              exec: "@cards",                 cat: "apps", keys: "pokemon tcg binder collection psa slab one piece cards" },
        { name: qsTr("Gen Studio"),     icon: "nyxus-gen-studio",         exec: "nyxus-gen-studio",       cat: "apps"   },
        { name: qsTr("Bambu Studio"),   icon: "applications-engineering", exec: root.homeDir + "/Applications/BambuStudio.AppImage", cat: "apps", keys: "bambu lab 3d printer slicer p1p" },
        { name: qsTr("Games on TV"),    icon: "input-gaming",             exec: root.homeDir + "/.local/bin/nyxus-games-tv", cat: "apps", keys: "batocera emulationstation retroarch arcade games tv vizio" },
        { name: qsTr("Neon Abyss on TV"), icon: "video-display",           exec: root.homeDir + "/.local/bin/nyxus-neon-tv", cat: "apps", keys: "neon light show lights tv visualizer vizio trippy" },
        { name: qsTr("Commands"),       icon: "utilities-terminal",       exec: root.homeDir + "/.local/bin/nyxus-commands", cat: "apps", keys: "cheat sheet help tv board msi commands" },
        { name: qsTr("Pi Zero"),        icon: "network-server",           exec: root.homeDir + "/.local/bin/nyxus-pi-ui", cat: "apps", keys: "raspberry pi adguard tailscale" },
        { name: qsTr("Board on TV"),    icon: "video-display",            exec: root.homeDir + "/.local/bin/nyxus-tv-board", cat: "apps", keys: "live board todo tv vizio" },
        // Security lab: local web apps, each a Chromium app window over a
        // 127.0.0.1 backend the launcher starts on demand (launch-lib.sh in
        // ~/.local/share/nyxus-apps). Absolute exec paths, like the TV tiles.
        { name: qsTr("GSL"),            icon: "nyxus-gsl",                exec: root.homeDir + "/.local/bin/nyxus-gsl", cat: "apps", keys: "security lab tools scan pentest audit" },
        { name: qsTr("AI Cyber Defense Trainer"), icon: "nyxus-trainer",  exec: root.homeDir + "/.local/bin/nyxus-trainer", cat: "apps", keys: "security cyber defense soc blue team mitre ai missions" },
        { name: qsTr("RedForge"),       icon: "nyxus-redforge",           exec: root.homeDir + "/.local/bin/nyxus-redforge", cat: "apps", keys: "security defensive training missions scan lab tutor" },
        { name: qsTr("Forge"),          icon: "nyxus-forge",              exec: root.homeDir + "/.local/bin/nyxus-forge", cat: "apps", keys: "security threat research honeypot cowrie ollama intel" },
        { name: qsTr("CIPHER"),         icon: "nyxus-cipher",             exec: root.homeDir + "/.local/bin/nyxus-cipher", cat: "apps", keys: "security password hash hashcat john wordlist crack" },

        // ONE player: nyxus-media (WIP-306 / TRK-931). Audacious is still
        // packaged (PKG-5, replaceable) but is not a Start tile — two tiles
        // (Media vs Music) is why the owner thought there was no player.
        // 13q13 pins the visible nyxus name as "Media"; do not rename here
        // without migrating that roster.
        { name: qsTr("Media"),          icon: "nyxus-media"      ,        exec: "nyxus-media",             cat: "media"  },
        { name: qsTr("Mix"),            icon: "mixxx",                    exec: "nyxus-mix", req: "mixxx", cat: "media", keys: "mixxx dj mix crossfade cue hook deck beat record" },
        { name: qsTr("Drums"),          icon: "org.hydrogenmusic.Hydrogen", exec: "hydrogen",             cat: "media", keys: "hydrogen drums 808 kick hat snare beat" },
        { name: qsTr("Bass"),           icon: "surge-xt",                 exec: "nyxus-bass", req: "/usr/bin/Surge XT", cat: "media", keys: "surge synth 808 bass sub" },
        { name: qsTr("Studio"),         icon: "ardour",                   exec: "ardour9",                cat: "media", keys: "ardour daw mashup arrange bounce" },
        { name: qsTr("Video"),          icon: "mpv",                      exec: "nyxus-video", req: "mpv", cat: "media"  },
        { name: qsTr("Viewer"),         icon: "nyxus-viewer"   ,          exec: "@viewer",                cat: "media"  },
        { name: qsTr("Reader"),         icon: "nyxus-reader"   ,          exec: "@reader",                cat: "media"  },
        { name: qsTr("Screenshot"),     icon: "nyxus-screenshot"     ,    exec: "@screenshot",            cat: "media"  },
        // Wallpaper Studio folded 2026-08-12 (WIP-490) — Settings' picker
        // and the desktop right-click menu both exec the binary.

        { name: qsTr("Settings"),       icon: "nyxus-settings"    ,       exec: "@settings",              cat: "system" },
        // WIP-461/WIP-703 — Help. It shipped 2026-08-15 with 23 topics and a
        // `NoDisplay=false` .desktop, and 13q13's ROSTER already carried it,
        // and it appeared in NONE of this array's tiles — because that gate
        // only checks this list for nyxus apps OUTSIDE the roster and has no
        // check in the other direction. So the one app in the build whose
        // entire purpose is to be FINDABLE was reachable only from Settings ▸
        // Apps and Open-With. The owner approved this one addition, and this
        // wave has exactly one grant: do not add a second tile here.
        //
        // Gate 13q37 adds the missing direction — every nyxus app in 13q13's
        // ROSTER must have a tile here — so the next app cannot land the same
        // way this one did.
        { name: qsTr("Help"),           icon: "nyxus-help",               exec: "@help",                  cat: "system" },
        // TRK-3752 — Brain, the local assistant, commissioned by the owner
        // on 2026-09-06: "i was suppose to have an AI that knew my system
        // and i could ask it whatever with a chat box". Every piece of it
        // already existed on his machine (Ollama, three pulled models, and
        // ~/nyxus-brain-corpus) and none of it was reachable, so the tile
        // is the deliverable as much as the window is — the same reasoning
        // the Help row above records.
        //
        // `system`, not `tools`: it answers about THIS machine, so it sits
        // with Settings and Hardware rather than with the calculator. Its
        // accent is coral for exactly that reason — see APP_ACCENTS.
        { name: qsTr("Brain"),          icon: "nyxus-brain",              exec: "@brain",                 cat: "system", needs: "brain", keys: "ai assistant chat ask question llm ollama" },
        { name: qsTr("Hardware"),       icon: "nyxus-control",                      exec: "@hardware",              cat: "system" },
        // WIP-463 / GAP-945: gnome-disk-utility. Arch extra desktop id is
        // org.gnome.DiskUtility.desktop (Exec=gnome-disks). The GNOME extra
        // entries (image mounter/writer + that desktop) are NoDisplay'd in
        // customize_airootfs — this tile is the findable path.
        { name: qsTr("Disks"),          icon: "drive-harddisk",           exec: "gnome-disks",            cat: "system" },
        // WIP-495: Clock returns to the Start Menu. It is the only alarm,
        // timer, stopwatch and world clock on the build; the bar clock and
        // the desktop widget only print the time and cannot wake you up.
        { name: qsTr("Clock"),          icon: "nyxus-clock",                    exec: "@clockapp",              cat: "tools"  },
        { name: qsTr("System Monitor"), icon: "nyxus-sysmon-gtk"        , exec: "@sysmon",                cat: "system" },
        // Updater and Backup folded 2026-08-12 (WIP-490) — Settings ▸
        // Updates and Settings ▸ Backup own them, and each page's Tools
        // group opens the app by binary.
        // Account was cut 2026-08-10: it is a nyxus-prefixed app outside the
        // confirmed 18, the same reason Clock/Reminders/Tour went. Settings
        // owns the account page, and nyxus-account.desktop is NoDisplay now,
        // so leaving the tile here would have been the only surface in the
        // build still offering it.
        { name: "Bluetooth",      icon: "bluetooth",                exec: "@settings:bluetooth",      cat: "system" },
        { name: "Wi-Fi",          icon: "network-wireless",         exec: "@settings:network",         cat: "system" },

        // Ghostty is the Terminal (owner 2026-08-20). Super+Return, this
        // tile, the dock pin, and nyxus-terminal.desktop all exec ghostty.
        // Do not point this at nyxus_terminal.py.
        // Visible name stays "Terminal". keys exist because Start search
        // used to match only `name`, so typing "ghostty" found nothing.
        { name: qsTr("Terminal"),       icon: "nyxus-terminal"    ,       exec: "ghostty",                 cat: "tools", keys: "ghostty tty pty com.mitchellh.ghostty" },
        { name: qsTr("Calculator"),     icon: "nyxus-calculator"      ,   exec: "@calculator",            cat: "tools"  },
        { name: qsTr("Archive"),        icon: "nyxus-archive"    ,        exec: "@archive",               cat: "tools"  }
        // Clipboard folded 2026-08-12 (WIP-490) — a history you summon.
        // SidePanel.qml's CLIPBOARD section is the surface; Settings ▸
        // Clipboard is the configuration and can still open the picker.

    ]

    // TRK-4143 — the roster everything else reads. An entry may declare
    // `needs: "<capability>"`; if that capability is absent on this machine
    // the tile is not in the list at all, so it cannot be clicked, searched,
    // pinned or counted. Entries with no `needs` are always present, which
    // is all of them but Brain.
    //
    // Filtering here rather than at each call site is deliberate: the roster
    // is read by pinnedApps, rosterApps, filteredApps and the "N apps" count,
    // and a tile that is hidden in one and live in another is worse than one
    // that is simply live. See Bus.brainAvailable for why Brain is gated.
    readonly property var allApps: {
        var out = [];
        var missing = root.missingExecs;
        for (var i = 0; i < root.appRoster.length; i++) {
            var a = root.appRoster[i];
            if (a.needs === "brain" && !Bus.brainAvailable)
                continue;
            if (missing[root.execBinary(a.exec)] === true)
                continue;
            // 2026-11-27: `req` names the program a wrapper really needs (nyxus-mix ends
            // in `exec mixxx`), so a tile whose wrapper exists but whose program does not hides too.
            if (a.req && missing[a.req] === true)
                continue;
            out.push(a);
        }
        return out;
    }

    // ── ALL APPS (2026-11-20, start-menu fix) ─────────────────────────────
    // Every installed freedesktop app, straight from Quickshell's
    // DesktopEntries (/usr/share/applications, ~/.local/share/applications,
    // flatpak exports). It is a BINDING on DesktopEntries.applications.values
    // and root.allApps, so it is built once and rebuilt only when either of
    // those changes. No timer, no Process, no polling.
    //   · NoDisplay entries are skipped (Hidden ones are never listed by
    //     Quickshell at all).
    //   · De-duplicated against the curated roster by name, icon, desktop id
    //     and launch binary, and against each other by name, so Files does
    //     not appear as a roster tile AND as nyxus-files.desktop.
    //   · exec is "@desk:<desktop id>"; launch() resolves it and calls the
    //     entry's execute(). pinExec is a plain command for "Pin to bar".
    function entryBinary(e) {
        var c = e && e.command && e.command.length ? String(e.command[0]) : "";
        var i = c.lastIndexOf("/");
        return (i >= 0 ? c.substring(i + 1) : c).toLowerCase();
    }
    readonly property var desktopApps: {
        var vals = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        var curated = root.allApps;
        var seen = {};
        for (var i = 0; i < root.appRoster.length; i++) {
            var r = root.appRoster[i];
            seen["n:" + String(r.name).toLowerCase()] = true;
            seen["i:" + String(r.icon).toLowerCase()] = true;
            var b = root.execBinary(r.exec);
            if (b.length) seen["b:" + b.split("/").pop().toLowerCase()] = true;
            if (String(r.exec).charAt(0) === "@")
                seen["b:nyxus-" + String(r.exec).substring(1)] = true;
        }
        var out = [];
        for (var k = 0; k < vals.length; k++) {
            var e = vals[k];
            if (!e || e.noDisplay || !e.name)
                continue;
            var nm = String(e.name);
            var id = String(e.id || "");
            var bin = root.entryBinary(e);
            var idl = id.toLowerCase().replace(/\.desktop$/, "");
            if (seen["n:" + nm.toLowerCase()] || seen["i:" + String(e.icon).toLowerCase()]
                    || seen["i:" + idl] || (bin.length && seen["b:" + bin]))
                continue;
            seen["n:" + nm.toLowerCase()] = true;
            var kw = (e.keywords || []).join(" ");
            var argv = [];
            var cmd = e.command || [];
            for (var c = 0; c < cmd.length; c++)
                argv.push(root.shq(cmd[c]));
            out.push({
                name: nm,
                icon: e.icon || "application-x-executable",
                exec: "@desk:" + id,
                pinExec: argv.join(" "),
                cat: "allapps",
                kind: "desk",
                keys: [e.genericName || "", kw, bin, idl].join(" ")
            });
        }
        out.sort(function (a, b) { return a.name.localeCompare(b.name); });
        return out;
    }
    // Curated roster + every other installed app, A-Z. This is the ALL APPS
    // tab. Roster entries win the de-duplication above, so nothing repeats.
    readonly property var everyApp: {
        var out = root.allApps.concat(root.desktopApps);
        out.sort(function (a, b) { return String(a.name).localeCompare(String(b.name)); });
        return out;
    }

    // ── hide apps whose program is not on this machine (QA 2026-11-20) ──
    // The roster is shared between machines and fresh installs, and it names
    // programs that only one machine has (absolute /home/<user>/… paths,
    // optional studio apps). On a machine without them the tile launched
    // nothing and said nothing. Every non-"@" exec's first word is checked
    // once at load and again each time the menu opens (one `sh`, no poll):
    // an absolute path must be executable, a bare name must be on PATH.
    property var missingExecs: ({})
    function execBinary(exec) {
        var e = String(exec || "").trim();
        if (!e.length || e.charAt(0) === "@")
            return "";
        return e.split(/\s+/)[0];
    }
    function probeExecs() {
        var bins = [];
        for (var i = 0; i < root.appRoster.length; i++) {
            var b = root.execBinary(root.appRoster[i].exec);
            if (b.length && bins.indexOf(b) < 0)
                bins.push(b);
            var rq = String(root.appRoster[i].req || "");
            if (rq.length && bins.indexOf(rq) < 0)
                bins.push(rq);
        }
        if (!bins.length)
            return;
        execProbe.command = ["sh", "-c",
            "for e in \"$@\"; do case \"$e\" in "
            + "/*) [ -x \"$e\" ] || echo \"$e\";; "
            + "*) command -v \"$e\" >/dev/null 2>&1 || echo \"$e\";; "
            + "esac; done", "probe"].concat(bins);
        execProbe.running = false;
        execProbe.running = true;
    }
    Process {
        id: execProbe
        stdout: StdioCollector {
            onStreamFinished: {
                var m = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; i++)
                    if (lines[i].length)
                        m[lines[i]] = true;
                if (JSON.stringify(m) !== JSON.stringify(root.missingExecs))
                    root.missingExecs = m;
            }
        }
    }
    Component.onCompleted: root.probeExecs()
    // 2026-11-27: and again whenever the installed-app list changes (install / remove)
    onDesktopAppsChanged: root.probeExecs()

    // The six that get the big tiles. A curated constant, not a ranking:
    // see the header — there is no usage data in this build and inventing an
    // order would be the same class of defect as the invented "Recommended"
    // list that P2 removed. Matched against `allApps` so a tile here can
    // never point at something the grid does not also ship.
    //
    // TRK-1578, 2026-08-22 (I18N): the match is on `exec`, NOT on `name`.
    // `name` is now a qsTr() string, so under any translation the old
    // name-match found NOTHING — the pin deck would have come up empty and
    // every pinned app would have appeared twice in the roster, in every
    // language but English, with no error anywhere. `exec` is the identity
    // the shell already launches by and no translator can move it.
    function tileCore(exec) {
        var s = String(exec || "");
        if (s.indexOf("notes") >= 0) return Theme.plumGlow;
        if (s.indexOf("calculator") >= 0) return Theme.plum;
        if (s.indexOf("@media") >= 0 || s.indexOf("nyxus-media") >= 0) return Theme.tealGlow;
        if (s.indexOf("nyxus-mix") >= 0 || s.indexOf("mixxx") >= 0) return Theme.tealGlow;
        if (s.indexOf("hydrogen") >= 0 || s.indexOf("nyxus-bass") >= 0 || s.indexOf("ardour") >= 0)
            return Theme.plumGlow;
        if (s.indexOf("weather") >= 0) return Theme.azureGlow;
        if (s.indexOf("store") >= 0) return Theme.tokenAccentPrimary;
        if (s.indexOf("brain") >= 0) return Theme.plum;
        if (s.indexOf("files") >= 0) return Theme.goldGlow;
        if (s.indexOf("calendar") >= 0) return Theme.tokenAccentPrimary;
        if (s.indexOf("settings") >= 0) return Theme.azureGlow;
        if (s.indexOf("chromium") >= 0) return Theme.azure;
        if (s.indexOf("thunderbird") >= 0) return Theme.plumGlow;
        if (s.indexOf("ghostty") >= 0) return Theme.tokenAccentHairline;
        if (s.indexOf("helm") >= 0) return Theme.plum;
        if (s.indexOf("nyxus-cards") >= 0) return Theme.goldGlow;
        if (s.indexOf("gen-studio") >= 0) return Theme.plumGlow;
        if (s.indexOf("hardware") >= 0 || s.indexOf("control") >= 0)
            return Theme.goldGlow;
        if (s.indexOf("sysmon") >= 0) return Theme.tokenAccentPrimary;
        if (s.indexOf("clock") >= 0) return Theme.tokenAccentPeak;
        if (s.indexOf("viewer") >= 0) return Theme.azureGlow;
        if (s.indexOf("video") >= 0 || s.indexOf("mpv") >= 0) return Theme.tealGlow;
        return Theme.plumGlow;
    }
    function tilePip(exec) {
        var s = String(exec || "");
        return s.indexOf("calculator") >= 0 || s.indexOf("notes") >= 0;
    }

    // r2: the six pins were written into this file. They are a setting now
    // (start_pins: the command of each pin, in order); the same six are the default.
    readonly property int pinCap: 12
    readonly property var pinDefault: [
        "@files", "chromium", "thunderbird", "@settings", "ghostty",
        "@store"
    ]
    readonly property var pinnedExecs: {
        var v = SettingsStore.doc ? SettingsStore.doc.start_pins : undefined;
        return (v && v.length !== undefined) ? v : root.pinDefault;
    }
    function isStartPinned(app) {
        if (!app) return false;
        var p = root.pinnedExecs;
        return p.indexOf(app.exec) >= 0 || (!!app.pinExec && p.indexOf(app.pinExec) >= 0);
    }
    function startPin(app) {
        if (!app || root.isStartPinned(app) || root.pinnedExecs.length >= root.pinCap) return;
        var a = Array.prototype.slice.call(root.pinnedExecs, 0);
        a.push(app.exec);
        SettingsStore.setValue("start_pins", a);
    }
    function startUnpin(app) {
        if (!app) return;
        var a = [], p = root.pinnedExecs;
        for (var i = 0; i < p.length; i++)
            if (p[i] !== app.exec && p[i] !== app.pinExec) a.push(p[i]);
        SettingsStore.setValue("start_pins", a);
    }
    function startPinMove(app, d) {
        var a = Array.prototype.slice.call(root.pinnedExecs, 0);
        var i = a.indexOf(app.exec);
        if (i < 0 && app.pinExec) i = a.indexOf(app.pinExec);
        var j = i + d;
        if (i < 0 || j < 0 || j >= a.length) return;
        var t = a[i]; a[i] = a[j]; a[j] = t;
        SettingsStore.setValue("start_pins", a);
    }
    readonly property var pinnedApps: {
        var out = [];
        // r2: any app can be pinned, not only the built-in ones
        var pool = root.everyApp;
        for (var i = 0; i < root.pinnedExecs.length && out.length < root.pinCap; i++)
            for (var j = 0; j < pool.length; j++)
                if (pool[j].exec === root.pinnedExecs[i] || pool[j].pinExec === root.pinnedExecs[i]) {
                    out.push(pool[j]);
                    break;
                }
        return out;
    }
    // Idle list = everything that is not already a PINNED tile, so Files
    // does not appear twice. Search still hits the full table. Category
    // chips hide the pin deck, so those views include pinned names again.
    readonly property var rosterApps: {
        var pin = {};
        for (var i = 0; i < root.pinnedExecs.length; i++)
            pin[root.pinnedExecs[i]] = true;
        if (root.searching)
            return root.resultRows;   // r2: ranked and grouped; Enter takes row 0
        if (root.activeCat === "allapps")
            return root.everyApp;
        var out = [];
        for (var j = 0; j < root.allApps.length; j++) {
            var a = root.allApps[j];
            if (pin[a.exec] && root.activeCat === "all")
                continue;
            if (root.activeCat === "all" || a.cat === root.activeCat)
                out.push(a);
        }
        return out;
    }

    // `glyph` is Daily's vertical rail; Classic's chips render the label and
    // ignore it. One model for both, so the two styles cannot disagree about
    // what the categories are.
    readonly property var categories: [
        { key: "all",    label: qsTr("FAVORITES"), glyph: "\uf005" },
        { key: "apps",   label: qsTr("APPS"),   glyph: "\uf108" },
        { key: "media",  label: qsTr("MEDIA"),  glyph: "\uf001" },
        { key: "system", label: qsTr("SYSTEM"), glyph: "\uf013" },
        { key: "tools",  label: qsTr("TOOLS"),  glyph: "\uf0ad" },
        { key: "allapps", label: qsTr("ALL APPS"), glyph: "\uf00a" }
    ]
    property string activeCat: "all"

    // ── the style switch (WIP-199) ───────────────────────────────────────
    // Settings ▸ Appearance ▸ Start Menu writes `launcher_style`; this is
    // the branch WIP-188's honest toast promised would come. "daily" is the
    // shipped default. "classic" keeps the Atrium below exactly as it was.
    // "orbit" has no QML port yet, so it renders as Daily — the nearest
    // implemented style, stated here rather than silently downgraded to the
    // one the user just chose to leave.
    readonly property bool daily: Prefs.launcherStyle !== "classic"

    function catLabel(k) {
        for (var i = 0; i < categories.length; i++)
            if (categories[i].key === k) return categories[i].label;
        return "APPS";
    }
    // The greeting names the time of day the way a person would say it.
    readonly property string dayPart: {
        var h = clock.date.getHours();
        if (h < 5)  return "Late night";
        if (h < 12) return "Morning";
        if (h < 17) return "Afternoon";
        if (h < 21) return "Evening";
        return "Night";
    }
    // One line, rotated through the hour so it is not always "Welcome back".
    readonly property string helloLine: {
        var n = root.userName;
        var h = clock.date.getHours();
        var i = Math.floor(clock.date.getMinutes() / 20) % 3;
        var pool;
        if (h < 5)
            pool = [qsTr("Still up, %1").arg(n),
                    qsTr("Late night, %1").arg(n),
                    qsTr("Quiet hours, %1").arg(n)];
        else if (h < 12)
            pool = [qsTr("Good morning, %1").arg(n),
                    qsTr("Morning, %1").arg(n),
                    qsTr("Welcome back, %1").arg(n)];
        else if (h < 17)
            pool = [qsTr("Good afternoon, %1").arg(n),
                    qsTr("Afternoon, %1").arg(n),
                    qsTr("Welcome back, %1").arg(n)];
        else if (h < 21)
            pool = [qsTr("Good evening, %1").arg(n),
                    qsTr("Evening, %1").arg(n),
                    qsTr("Welcome back, %1").arg(n)];
        else
            pool = [qsTr("Good night, %1").arg(n),
                    qsTr("Night, %1").arg(n),
                    qsTr("Welcome back, %1").arg(n)];
        return pool[i];
    }

    // A ring gauge for Daily's vitals rail: full-circle hairline track, the
    // value as an arc of its tone, the number in the middle. Drawn, not a
    // font glyph — Vitals.qml's rule, for Vitals.qml's reason.
    component RingGauge: ColumnLayout {
        id: gauge
        property real value: 0            // 0..1
        property color tone: root.icePrimary
        property string label: ""
        property string readout: ""
        spacing: Theme.s2

        Item {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 54
            Layout.preferredHeight: 54

            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Theme.soften(Theme.text, 0.08)
                    strokeWidth: 4
                    fillColor: "transparent"
                    PathAngleArc { centerX: 27; centerY: 27; radiusX: 23; radiusY: 23; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath {
                    strokeColor: gauge.tone
                    strokeWidth: 4
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: 27; centerY: 27; radiusX: 23; radiusY: 23
                        startAngle: -90
                        sweepAngle: 360 * Math.min(1, Math.max(0, gauge.value))
                        Behavior on sweepAngle {
                            NumberAnimation {
                                duration: Theme.durBase
                                easing.type: Easing.Bezier
                                easing.bezierCurve: Theme.curveMove
                            }
                        }
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                text: gauge.readout
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Font.Medium
            }
        }
            Text {
            renderType: Theme.textCrisp
            Layout.alignment: Qt.AlignHCenter
            text: gauge.label
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.letterSpacing: Theme.trackMicro
        }
    }

    // Start SYSTEM rail: CPU / GPU / RAM / NET / FANS, each gated on
    // Sys.has* so a desktop without fans (or a VM without a util GPU)
    // does not draw empty junk. Ice fill; magma only at warn.
    component SystemMeters: ColumnLayout {
        id: meters
        property bool compact: false
        spacing: compact ? Theme.s3 : Theme.s5
        Layout.fillWidth: true

        MeterRow {
            Layout.fillWidth: true
            label: meters.compact ? qsTr("CPU load") : qsTr("Processor")
            value: Sys.cpuPercent / 100
            readout: Sys.cpuPercent + "%"
            warn: Sys.cpuPercent >= 75
            hot: Sys.cpuPercent >= 90
        }
        MeterRow {
            Layout.fillWidth: true
            visible: Sys.hasGpu
            label: meters.compact ? qsTr("GPU load") : qsTr("Graphics")
            value: Sys.gpuPercent / 100
            readout: Sys.gpuText
            warn: Sys.gpuPercent >= 75
            hot: Sys.gpuPercent >= 90
        }
        TempMeters { Layout.fillWidth: true; compact: meters.compact }
        MeterRow {
            Layout.fillWidth: true
            label: meters.compact ? qsTr("RAM used") : qsTr("Memory")
            value: Sys.memPercent / 100
            readout: Sys.memText || (Sys.memPercent + "%")
            warn: Sys.memPercent >= 75
            hot: Sys.memPercent >= 90
        }
        MeterRow {
            Layout.fillWidth: true
            visible: Sys.hasNet
            label: meters.compact ? qsTr("NET") : qsTr("Network")
            value: Sys.netPercent / 100
            readout: Sys.netText
        }
        MeterRow {
            Layout.fillWidth: true
            visible: Sys.cpuFanRpm > 0
            label: qsTr("CPU fan")
            value: Sys.fanBar(Sys.cpuFanRpm)
            readout: Sys.cpuFanRpm + " rpm"
            warn: Sys.fanNear(Sys.cpuFanRpm)
            hot: Sys.fanLimit(Sys.cpuFanRpm)
        }
        MeterRow {
            Layout.fillWidth: true
            visible: Sys.gpuFanRpm > 0
            label: qsTr("GPU fan")
            value: Sys.fanBar(Sys.gpuFanRpm)
            readout: Sys.gpuFanRpm + " rpm"
            warn: Sys.fanNear(Sys.gpuFanRpm)
            hot: Sys.fanLimit(Sys.gpuFanRpm)
        }
        MeterRow {
            Layout.fillWidth: true
            visible: Sys.hasBattery
            label: meters.compact ? (Sys.batteryChargingNow ? qsTr("CHG") : qsTr("BAT")) : qsTr("Battery")
            value: Sys.batteryPercent / 100
            // Battery is the one meter here whose scale is INVERTED:
            // 95% is good, 8% is the emergency. Banding by magnitude
            // would paint a full battery magma, so the load bands are
            // off and the `hot` predicate below owns the colour.
            banded: false
            readout: Sys.batteryPercent + "%" + (Sys.batteryChargingNow ? qsTr(" chg")
                     : Sys.batteryFull ? qsTr(" full")
                     : Sys.batteryCharging ? qsTr(" AC") : "")
            warn: !Sys.batteryCharging && Sys.batteryPercent <= 20
            hot: !Sys.batteryCharging && Sys.batteryPercent <= 10
        }
    }

    // Same TogglePill as the flyout. Quiet is gone. Shared Sys-backed
    // pills: Wi-Fi, Bluetooth, Do Not Disturb, Mute. Settings is Start-only
    // (the flyout has its own footer). Airplane / Night Light / Keep Awake
    // stay flyout-only — Night Light and Keep Awake are local process state
    // in SidePanel and must not desync with a second copy here.
    // Start-only control chip. Same widget glass as the app tiles: Pane +
    // swell + GlassEdge body 0. Plum stain / hairline for on+hover; magma
    // only on power. Not a circle and not an ice cabochon — those ate the
    // suite's square icon language.
    function holdCaption(t, item, key) {
        // PanelWindow.contentItem is not a QQuickItem here (TypeError on
        // mapToItem). gemCap lives on `card`, so map into the card.
        if (!item || !card)
            return;
        var p = item.mapToItem(card, item.width / 2, 0);
        gemCap.hold(t, p.x, key, p.y);
    }
    function releaseCaption(key) {
        if (gemCap.owner === key)
            gemCap.release();
    }

    // Inline chip = WidgetChip's face (Widgets.qml): panelMid + swellGround
    // + GlassEdge body 0 / wash 0 + glacier[4] 1 px seam. No extra crown.
    // Density is the swell, never GlassEdge.body (WIP-259).
    component GlassChip: Pane {
        id: gchip
        elevation: 1
        bloomAtRest: false
        radius: Theme.r2
        fill: Theme.panelMid
        property real edging: 0.70
        readonly property real seamA: gchip.focusLevel > 0.3 ? 0.85 : 0.45

        CutRect {
            anchors.fill: parent
            radius: gchip.radius
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        GlassEdge {
            anchors.fill: parent
            radiusTL: gchip.radius; radiusTR: gchip.radius
            radiusBR: gchip.radius; radiusBL: gchip.radius
            body: 0
            wash: 0
            edging: gchip.edging
        }
        CutRect {
            anchors.fill: parent
            radius: gchip.radius
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.lookSeam, gchip.seamA)
            Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
        }
    }

    component CrystalChip: Item {
        id: chip
        property string glyph: ""
        property string label: ""
        property bool on: false
        property bool danger: false
        property bool floatName: false
        property int gemPx: 52
        signal tapped()

        implicitWidth: chip.label.length ? Math.max(chip.gemPx + 8, 56) : chip.gemPx
        implicitHeight: chip.label.length ? chip.gemPx + 22 : chip.gemPx
        Layout.fillWidth: true
        Layout.minimumWidth: chip.gemPx
        Layout.minimumHeight: implicitHeight

        readonly property bool hot: chipHov.hovered || chip.on
        readonly property color seam: chip.danger && chipHov.hovered
                                      ? root.magmaInteractive
                                      : (chip.hot ? Theme.plumGlow : root.iceHairline)
        property real lookX: 0
        property real lookY: 0
        HoverHandler {
            id: chipHov
            cursorShape: Qt.PointingHandCursor
            onHoveredChanged: {
                if (!chip.floatName || chip.label.length === 0)
                    return;
                if (hovered)
                    root.holdCaption(chip.label, cab, "chip:" + chip.label);
                else
                    root.releaseCaption("chip:" + chip.label);
            }
        }
        TapHandler { onTapped: chip.tapped() }
        Behavior on lookX { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint } }
        Behavior on lookY { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint } }

        Item {
            id: cab
            width: chip.gemPx
            height: chip.gemPx
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            scale: chipHov.hovered ? 1.06 : 1.0
            Behavior on scale {
                NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
            }

            HoverHandler {
                onPointChanged: {
                    if (!hovered || cab.width < 1)
                        return;
                    chip.lookX = (point.position.x / cab.width) * 2 - 1;
                    chip.lookY = (point.position.y / cab.height) * 2 - 1;
                }
                onHoveredChanged: {
                    if (!hovered) {
                        chip.lookX = 0;
                        chip.lookY = 0;
                    }
                }
            }
            CrystalGem {
                anchors.fill: parent
                hot: chipHov.hovered
                on: chip.on
                danger: chip.danger && chipHov.hovered
                tint: chip.seam
                lookX: chip.lookX
                lookY: chip.lookY
            }
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                text: chip.glyph
                font.family: Theme.fIcon
                font.pixelSize: Theme.tLabel
                color: chip.danger && chipHov.hovered ? root.magmaInteractive
                     : (chip.hot ? Theme.text : Theme.textMuted)
            }
        }
        Text {
            renderType: Theme.textCrisp
            visible: chip.label.length > 0 && !chip.floatName
            anchors.top: cab.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            text: chip.label
            color: chip.hot ? Theme.text : Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            clip: true
        }
    }

    component QuickToggles: GridLayout {
        columns: 2
        rowSpacing: Theme.s4
        columnSpacing: Theme.s3
        Layout.fillWidth: true

        CrystalChip {
            glyph: "\uf1eb"
            label: Sys.wifiOn ? (Sys.wifiName || qsTr("Wi-Fi")) : qsTr("Wi-Fi")
            on: Sys.wifiOn
            onTapped: Bus.openFlyoutAt("wifi")
        }
        CrystalChip {
            glyph: "\uf294"
            label: qsTr("Bluetooth")
            on: Sys.btOn
            onTapped: Bus.openFlyoutAt("bluetooth")
        }
        CrystalChip {
            glyph: "\uf0f3"
            label: qsTr("Quiet")
            on: Sys.dnd
            onTapped: Sys.dnd = !Sys.dnd
        }
        CrystalChip {
            glyph: Sys.muted ? "\uf6a9" : "\uf028"
            label: Sys.muted ? qsTr("Muted") : qsTr("Sound")
            on: !Sys.muted
            onTapped: Sys.toggleMute()
        }
        CrystalChip {
            Layout.columnSpan: 2
            glyph: "\uf013"
            label: qsTr("Settings")
            on: false
            onTapped: root.openQmlSettings("")
        }
    }

    // ── search ───────────────────────────────────────────────────────────
    // Owner 2026-08-19: the placeholder said apps, files AND settings, and
    // only the app-table names were searched — a lie. Hits are:
    //   apps     substring on `allApps` name + exec + optional keys
    //            (08-20: "ghostty" must hit the Terminal tile; Name= is
    //            Terminal, Exec=ghostty, desktop id com.mitchellh.ghostty)
    //   settings SettingsCatalog.search (title / keywords / blurb / key),
    //            QML Settings via `@settings:<key>`, never PATH
    //   files    Places + recents already on this surface, by name
    // Two-character floor on settings so a lone "a" does not dump 40 pages.
    // Cap of 8 settings hits: Start is not a second Settings sidebar.
    // Enter still hands an unmatched query to nyxus-launcher / rofi / wofi.
    property string query: ""
    readonly property bool searching: root.query.trim() !== ""

    // ══ r2 2026-11-27 · search answers, ranks and groups ═════════════════════
    // A sum or a unit question typed in the box is answered in place (StartCalc.js:
    // plain arithmetic, nothing leaves the machine). Enter copies the result.
    readonly property var answer: (root.daily && root.searching) ? StartCalc.answer(root.query) : null
    property bool answerCopied: false
    function copyAnswer() {
        if (!root.answer) return;
        Quickshell.execDetached(["wl-copy", "--", String(root.answer.copy)]);
        root.answerCopied = true;
    }
    // The matches, best first inside three groups (apps, settings, files). A name that
    // STARTS with what was typed beats a word inside the name, which beats a match on a
    // keyword. `head` marks the first row of a group so the list can label it.
    readonly property var resultRows: {
        if (!root.searching) return [];
        var q = root.query.trim().toLowerCase();
        var src = root.filteredApps;
        var buckets = { apps: [], settings: [], files: [] };
        for (var i = 0; i < src.length; i++) {
            var a = src[i];
            var name = String(a.name || "").toLowerCase();
            var sc = name.indexOf(q) === 0 ? 0
                   : ((" " + name).indexOf(" " + q) >= 0 ? 1 : (name.indexOf(q) >= 0 ? 2 : 3));
            // matched only through an internal "@settings:…" command word: not a match a
            // person would recognise ("set" used to list Bluetooth and Wi-Fi for that reason)
            if (sc === 3 && a.kind !== "desk" && a.kind !== "settings" && a.kind !== "file"
                    && String(a.exec || "").charAt(0) === "@"
                    && String(a.keys || "").toLowerCase().indexOf(q) < 0)
                continue;
            var g = a.kind === "settings" ? "settings" : (a.kind === "file" ? "files" : "apps");
            buckets[g].push({ sc: sc, i: i, a: a });
        }
        var out = [], order = ["apps", "settings", "files"];
        for (var b = 0; b < order.length; b++) {
            var arr = buckets[order[b]];
            arr.sort(function (x, y) { return (x.sc - y.sc) || (x.i - y.i); });
            for (var k = 0; k < arr.length; k++) {
                var r = arr[k].a;
                out.push({ name: r.name, icon: r.icon, exec: r.exec, pinExec: r.pinExec, cat: r.cat,
                           kind: r.kind, glyph: r.glyph, keys: r.keys, group: order[b], head: k === 0 });
            }
        }
        return out;
    }
    function rowTag(r) {
        if (!r) return "";
        if (r.kind === "settings") return qsTr("SETTING");
        if (r.kind === "file") return String(r.icon) === "text-x-generic" ? qsTr("FILE") : qsTr("FOLDER");
        return qsTr("APP");
    }
    function groupLabel(g) {
        return g === "settings" ? qsTr("SETTINGS") : (g === "files" ? qsTr("FILES & FOLDERS") : qsTr("APPS"));
    }

    // ══ r2 · ALL APPS is an A to Z list ══════════════════════════════════════
    // Two columns that read DOWN (A at the top left, the alphabet continues in the second
    // column), the letter beside the first app of each letter, and a strip to jump by.
    readonly property bool alphaMode: root.daily && root.activeCat === "allapps" && !root.searching
    readonly property int alphaRows: Math.max(1, Math.ceil(root.rosterApps.length / 2))
    function alphaLetter(a) {
        var c = String((a && a.name) || "").trim().charAt(0).toUpperCase();
        return (c >= "A" && c <= "Z") ? c : "#";
    }
    function alphaFirst(i) {
        var arr = root.rosterApps;
        return i === 0 || (i < arr.length && root.alphaLetter(arr[i]) !== root.alphaLetter(arr[i - 1]));
    }
    readonly property var alphaHas: {
        var m = {};
        if (root.alphaMode)
            for (var i = 0; i < root.rosterApps.length; i++)
                m[root.alphaLetter(root.rosterApps[i])] = true;
        return m;
    }
    function alphaJump(letter) {
        var arr = root.rosterApps;
        for (var i = 0; i < arr.length; i++) {
            if (root.alphaLetter(arr[i]) !== letter) continue;
            var it = alphaRep.itemAt(i);
            if (it)
                dAlphaScroll.contentY = Math.max(0, Math.min(it.y, dAlphaScroll.contentHeight - dAlphaScroll.height));
            return;
        }
    }

    // ══ KEYBOARD CURSOR (Start menu) ═════════════════════════════════════
    // Typing always goes to the search box (it keeps focus). The arrows move
    // a visible highlight through the pinned tiles, the app tiles and the
    // search results; Enter launches the highlighted one (and with no
    // highlight, the first match as before); Tab hops between sections;
    // Escape clears the search first and closes second.
    property string kbSec: ""        // "pins" | "apps" | "list" | ""
    property int kbIdx: -1
    function kbIs(sec, i) {
        return Bus.launcherOpen && root.kbSec === sec && root.kbIdx === i;
    }
    function kbReset() {
        root.kbSec = "";
        root.kbIdx = -1;
    }
    function kbCols(sec) { return sec === "pins" ? 6 : (sec === "apps" ? (root.alphaMode ? 2 : 4) : 1); }
    function kbCount(sec) {
        return sec === "pins" ? root.pinnedApps.length
             : (sec === "apps" || sec === "list") ? root.rosterApps.length : 0;
    }
    // Sections that exist right now and are not empty, in screen order.
    function kbSections() {
        var all = root.searching ? ["list"]
                : (root.activeCat === "all" ? ["pins", "apps"] : ["apps"]);
        var out = [];
        for (var i = 0; i < all.length; i++)
            if (root.kbCount(all[i]) > 0)
                out.push(all[i]);
        return out;
    }
    function kbApp() {
        if (root.kbIdx < 0)
            return null;
        var arr = root.kbSec === "pins" ? root.pinnedApps : root.rosterApps;
        return (root.kbIdx < arr.length) ? arr[root.kbIdx] : null;
    }
    function kbItem() {
        var rep = root.kbSec === "pins" ? pinRep
                : (root.kbSec === "apps" ? (root.alphaMode ? alphaRep : appRep) : listRep);
        return rep.itemAt(root.kbIdx);
    }
    function kbReveal() {
        if (root.kbSec === "pins" || root.kbIdx < 0)
            return;
        var it = root.kbItem();
        var fl = root.kbSec === "apps" ? (root.alphaMode ? dAlphaScroll : dGridScroll) : dListScroll;
        if (!it || !fl)
            return;
        if (it.y < fl.contentY)
            fl.contentY = Math.max(0, it.y - Theme.s3);
        else if (it.y + it.height > fl.contentY + fl.height)
            fl.contentY = Math.max(0, it.y + it.height - fl.height + Theme.s3);
    }
    function kbGo(sec, idx) {
        root.kbSec = sec;
        root.kbIdx = idx;
        root.kbReveal();
    }
    function kbMove(dx, dy) {
        var secs = root.kbSections();
        if (secs.length === 0)
            return;
        if (root.kbSec === "" || root.kbIdx < 0) {
            if (dy > 0)
                root.kbGo(secs[0], 0);
            return;
        }
        // r2: the A to Z list reads down its columns, so Up/Down step by one and
        // Left/Right hop a whole column.
        if (root.alphaMode && root.kbSec === "apps") {
            var an = root.kbCount("apps"), ai = root.kbIdx, ar = root.alphaRows;
            if (dy > 0) {
                if (ai + 1 < an) root.kbGo("apps", ai + 1);
            } else if (dy < 0) {
                if (ai > 0) root.kbGo("apps", ai - 1); else root.kbReset();
            } else if (dx !== 0) {
                var aj = ai + dx * ar;
                if (aj >= 0 && aj < an) root.kbGo("apps", aj);
                else if (dx > 0 && ai < ar) root.kbGo("apps", an - 1);
            }
            return;
        }
        var cols = root.kbCols(root.kbSec);
        var n = root.kbCount(root.kbSec);
        var i = root.kbIdx;
        if (dx !== 0) {
            root.kbGo(root.kbSec, Math.max(0, Math.min(n - 1, i + dx)));
            return;
        }
        var si = secs.indexOf(root.kbSec);
        var col = i % cols;
        if (dy > 0) {
            if (i + cols < n) {
                root.kbGo(root.kbSec, i + cols);
            } else if (Math.floor(i / cols) < Math.floor((n - 1) / cols)) {
                root.kbGo(root.kbSec, n - 1);              // short last row
            } else if (si >= 0 && si < secs.length - 1) {
                var nx = secs[si + 1];
                root.kbGo(nx, Math.min(col, root.kbCount(nx) - 1));
            }
        } else if (dy < 0) {
            if (i - cols >= 0) {
                root.kbGo(root.kbSec, i - cols);
            } else if (si > 0) {
                var pv = secs[si - 1];
                var pc = root.kbCols(pv);
                var pn = root.kbCount(pv);
                var lastRow = Math.floor((pn - 1) / pc) * pc;
                root.kbGo(pv, Math.min(lastRow + col, pn - 1));
            } else {
                root.kbReset();                            // back to the box
            }
        }
    }
    function kbTab(dir) {
        var secs = root.kbSections();
        if (secs.length === 0)
            return;
        var si = secs.indexOf(root.kbSec);
        var ni = si < 0 ? (dir > 0 ? 0 : secs.length - 1)
                        : (si + dir + secs.length) % secs.length;
        root.kbGo(secs[ni], 0);
    }
    function kbActivate() {
        var a = root.kbApp();
        if (a)
            root.launch(a.exec);
    }
    function kbContext() {
        var a = root.kbApp();
        var it = root.kbItem();
        if (!a || !it)
            return;
        root.openContextFor(it, a, Qt.point(it.width / 2, it.height / 2));
    }
    // Escape: clear the search first, close second.
    function escapeStep() {
        if (root.query !== "" || dSearch.text !== "" || search.text !== "") {
            root.query = "";
            dSearch.text = "";
            search.text = "";
            root.kbReset();
            return;
        }
        if (root.kbIdx >= 0) {
            root.kbReset();
            return;
        }
        Bus.launcherOpen = false;
    }
    // Returns true when the key was ours.
    function kbKey(e) {
        var k = e.key;
        var has = root.kbSec !== "" && root.kbIdx >= 0;
        if (k === Qt.Key_Escape) { root.escapeStep(); return true; }
        if (k === Qt.Key_Down)   { root.kbMove(0, 1);  return true; }
        if (k === Qt.Key_Up)     { root.kbMove(0, -1); return true; }
        if (k === Qt.Key_Left && has)  { root.kbMove(-1, 0); return true; }
        if (k === Qt.Key_Right && has) { root.kbMove(1, 0);  return true; }
        if (k === Qt.Key_Tab)    { root.kbTab(1);  return true; }
        if (k === Qt.Key_Backtab) { root.kbTab(-1); return true; }
        if (has && (k === Qt.Key_Return || k === Qt.Key_Enter)) {
            root.kbActivate();
            return true;
        }
        if (has && k === Qt.Key_Menu) { root.kbContext(); return true; }
        return false;
    }
    // Whatever changes the lists puts the cursor back in the box.
    onQueryChanged: { root.kbReset(); root.answerCopied = false; }
    onActiveCatChanged: root.kbReset()
    function appMatchesQuery(a, q) {
        if (!q)
            return true;
        // "@desk:<id>" is plumbing, not text: keep it out of the haystack so
        // typing "desk" does not match every installed app.
        var hay = ((a.name || "") + " " + (a.kind === "desk" ? "" : (a.exec || ""))
                   + " " + (a.keys || "")).toLowerCase();
        return hay.indexOf(q) !== -1;
    }
    readonly property var filteredApps: {
        var q = root.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < root.allApps.length; i++) {
            var a = root.allApps[i];
            if (q !== "") {
                if (root.appMatchesQuery(a, q)) out.push(a);
            } else if (root.activeCat === "all" || a.cat === root.activeCat) {
                out.push(a);
            }
        }
        // Installed apps that are not in the curated roster: searched by
        // name, generic name, keywords, binary and desktop id; shown after
        // the curated hits. With no query they only show in ALL APPS.
        if (q !== "" || root.activeCat === "allapps") {
            if (q === "" && root.activeCat === "allapps") {
                out = root.everyApp.slice();
            } else {
                for (var d = 0; d < root.desktopApps.length; d++)
                    if (root.appMatchesQuery(root.desktopApps[d], q))
                        out.push(root.desktopApps[d]);
            }
        }
        if (q.length >= 2) {
            var pages = SettingsCatalog.search(root.query.trim());
            var cap = Math.min(pages.length, 8);
            for (var j = 0; j < cap; j++) {
                var p = pages[j];
                out.push({
                    name: p.title,
                    icon: "preferences-system",
                    exec: "@settings:" + p.key,
                    cat: "system",
                    kind: "settings",
                    glyph: p.glyph
                });
            }
            for (var k = 0; k < root.places.length; k++) {
                if (root.places[k].name.toLowerCase().indexOf(q) !== -1)
                    out.push({
                        name: root.places[k].name,
                        icon: root.placeIcon(root.places[k].name),
                        exec: "@file:" + root.places[k].path,
                        cat: "apps",
                        kind: "file"
                    });
            }
            for (var r = 0; r < root.recentFiles.length; r++) {
                if (root.recentFiles[r].name.toLowerCase().indexOf(q) !== -1)
                    out.push({
                        name: root.recentFiles[r].name,
                        icon: "text-x-generic",
                        exec: "@file:" + root.recentFiles[r].path,
                        cat: "apps",
                        kind: "file"
                    });
            }
        }
        return out;
    }
    readonly property string searchCountLabel: {
        var n = root.searching ? root.resultRows.length : root.filteredApps.length;
        if (root.searching)
            return n + (n === 1 ? " match" : " matches");
        return n + (n === 1 ? " app" : " apps");
    }
    // WIP-101. An app entry may name an INTERNAL surface instead of a binary,
    // as `@flyout:<section>`. Bluetooth and Wi-Fi used to launch
    // blueman-manager and nm-connection-editor — two stock GTK windows the
    // owner photographed and correctly called default — for the want of
    // anywhere else to send them. The flyout now carries both, so the Start
    // menu opens ours rather than shelling out of the build entirely.
    //
    // Checked BEFORE execDetached, so an internal name can never reach a
    // shell. `sh -c` is fine for the app list, which is a fixed table in this
    // file, but a scheme that falls through to it would be one refactor away
    // from being an injection point.
    // Raise the in-shell QML Settings window. Do NOT exec `nyxus-settings`:
    // on this host PATH finds ~/.local/bin/nyxus-settings (mtime 16:51),
    // which is NYXUS Panel Settings (`io.nyxus.settings`) — stars + orbs,
    // the other product. Owner 2026-08-19: the button opens QML Settings.
    function openQmlSettings(key) {
        Bus.launcherOpen = false;
        Bus.openSettings(key || "");
        Bus.appLaunched();
    }

    function isSettingsExec(cmd) {
        var s = String(cmd || "");
        if (s === "@settings" || s.indexOf("@settings") === 0)
            return true;
        if (s.indexOf("nyxus-settings") !== -1 || s.indexOf("nyxus_settings") !== -1)
            return true;
        if (s.indexOf("io.nyxus.settings") !== -1)
            return true;
        return false;
    }

    // Launch an app. The command is a string because the app table is data,
    // not components. `@settings` is the QML control center (see above);
    // `@flyout:` opens a SidePanel section. Everything else is argv through
    // sh -c so a .desktop Exec line still works, with the table's own rows
    // kept too dull to be an injection point.
    function launch(cmd) {
        if (cmd && cmd.indexOf("@desk:") === 0) {
            var id = cmd.substring(6);
            var de = DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id);
            Bus.launcherOpen = false;
            if (de)
                de.execute();
            Bus.appLaunched();
            return;
        }
        if (cmd && cmd.indexOf("@flyout:") === 0) {
            Bus.launcherOpen = false;
            Bus.openFlyoutAt(cmd.substring(8));
            return;
        }
        if (cmd && cmd.indexOf("@file:") === 0) {
            root.openPath(cmd.substring(6));
            return;
        }
        if (cmd && cmd.indexOf("@settings:") === 0) {
            root.openQmlSettings(cmd.substring(10));
            return;
        }
        if (root.isSettingsExec(cmd)) {
            root.openQmlSettings("");
            return;
        }
        if (cmd === "@cards" || String(cmd || "").indexOf("nyxus-cards") !== -1
                || String(cmd || "").indexOf("nyxus_cards") !== -1) {
            Bus.launcherOpen = false;
            Bus.openCards();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@notes" || String(cmd || "").indexOf("nyxus-notes") !== -1
                || String(cmd || "").indexOf("nyxus_notes") !== -1) {
            Bus.launcherOpen = false;
            Bus.openNotes();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@calculator" || String(cmd || "").indexOf("nyxus-calculator") !== -1
                || String(cmd || "").indexOf("nyxus_calculator") !== -1) {
            Bus.launcherOpen = false;
            Bus.openCalculator();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@media" || String(cmd || "").indexOf("nyxus-media") !== -1
                || String(cmd || "").indexOf("nyxus_media") !== -1) {
            Bus.launcherOpen = false;
            Bus.openMedia();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@files" || String(cmd || "").indexOf("nyxus-files") !== -1
                || String(cmd || "").indexOf("nyxus_files") !== -1) {
            Bus.launcherOpen = false;
            Quickshell.execDetached(["/usr/local/bin/nyxus", "files"]);
            Bus.appLaunched();
            return;
        }
        if (cmd === "@store" || String(cmd || "").indexOf("nyxus-store") !== -1
                || String(cmd || "").indexOf("nyxus_store") !== -1) {
            Bus.launcherOpen = false;
            Bus.openStore();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@reader" || String(cmd || "").indexOf("nyxus-reader") !== -1
                || String(cmd || "").indexOf("nyxus_reader") !== -1) {
            Bus.launcherOpen = false;
            Bus.openReader();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@calendar" || String(cmd || "").indexOf("nyxus-calendar") !== -1
                || String(cmd || "").indexOf("nyxus_calendar") !== -1) {
            Bus.launcherOpen = false;
            Bus.openCalendar();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@viewer" || String(cmd || "").indexOf("nyxus-viewer") !== -1
                || String(cmd || "").indexOf("nyxus_viewer") !== -1) {
            Bus.launcherOpen = false;
            Bus.openViewer();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@archive" || String(cmd || "").indexOf("nyxus-archive") !== -1
                || String(cmd || "").indexOf("nyxus_archive") !== -1) {
            Bus.launcherOpen = false;
            Bus.openArchive();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@weather" || String(cmd || "").indexOf("nyxus-weather") !== -1
                || String(cmd || "").indexOf("nyxus_weather") !== -1) {
            Bus.launcherOpen = false;
            Bus.openWeather();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@clockapp" || String(cmd || "").indexOf("nyxus-clock") !== -1
                || String(cmd || "").indexOf("nyxus_clock") !== -1) {
            Bus.launcherOpen = false;
            Bus.openClockApp();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@screenshot" || String(cmd || "").indexOf("nyxus-screenshot") !== -1
                || String(cmd || "").indexOf("nyxus_screenshot") !== -1) {
            Bus.launcherOpen = false;
            Bus.openScreenshot();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@help" || String(cmd || "").indexOf("nyxus-help") !== -1
                || String(cmd || "").indexOf("nyxus_help") !== -1) {
            Bus.launcherOpen = false;
            Bus.openHelp();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@brain" || String(cmd || "").indexOf("nyxus-brain") !== -1
                || String(cmd || "").indexOf("nyxus_brain") !== -1) {
            Bus.launcherOpen = false;
            Bus.openBrain();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@hardware" || String(cmd || "").indexOf("nyxus-control") !== -1
                || String(cmd || "").indexOf("nyxus_control") !== -1) {
            Bus.launcherOpen = false;
            Bus.openHardware();
            Bus.appLaunched();
            return;
        }
        if (cmd === "@sysmon" || String(cmd || "").indexOf("nyxus-sysmon") !== -1
                || String(cmd || "").indexOf("nyxus_sysmon") !== -1) {
            Bus.launcherOpen = false;
            Bus.openSysmon();
            Bus.appLaunched();
            return;
        }
        Quickshell.execDetached(["sh", "-c", cmd]);
        Bus.launcherOpen = false;
        Bus.appLaunched();
    }
    // argv directly, never `sh -c` — filenames contain spaces and quotes and
    // this must not be a shell injection point.
    function openPath(p) {
        Quickshell.execDetached(["xdg-open", p]);
        Bus.launcherOpen = false;
        Bus.appLaunched();
    }
    function actCmd(action, arg) { return ["nyxus-context-menu.sh", "act", action, arg]; }
    function filePathFromExec(exec) {
        var s = String(exec || "");
        return s.indexOf("@file:") === 0 ? s.substring(6) : "";
    }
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
    function fileContextEntries(path) {
        var rows = [
            { label: qsTr("Open"), action: function () { root.openPath(path); } },
            { label: qsTr("Open containing folder"), cmd: root.actCmd("open-folder", path) },
            { label: qsTr("Copy path"), cmd: root.actCmd("copy-path", path) }
        ];
        if (root.isArchivePath(path)) {
            rows.push({ label: qsTr("Extract here"), cmd: root.actCmd("extract-here", path) });
            rows.push({ label: qsTr("Extract to folder"), cmd: root.actCmd("extract-to", path) });
        }
        rows.push({ label: qsTr("Create archive"), cmd: root.actCmd("create-archive", path) });
        return rows;
    }
    // Folder holding an app's .desktop file (or the apps folder when the app
    // is one of the shell's own). Used by "Show in Files".
    readonly property string showInFilesScript:
        'id="$1"; for d in "$HOME/.local/share/applications" /usr/local/share/applications '
        + '/usr/share/applications /var/lib/flatpak/exports/share/applications; do '
        + '[ -f "$d/$id.desktop" ] && exec qs ipc call files at "$d"; done; '
        + 'exec qs ipc call files at /usr/share/applications'
    function appDeskId(app) {
        var x = String((app && app.exec) || "");
        if (x.indexOf("@desk:") === 0)
            return x.substring(6).replace(/\.desktop$/, "");
        return x.replace(/^@/, "").split(" ")[0];
    }
    function openAppContext(item, app, pos) {
        if (!app || !item)
            return;
        var gp = item.mapToItem(null, pos.x, pos.y);
        gp = Qt.point(Math.round(gp.x), Math.round(gp.y));   // r2 polish: whole pixels
        var pexec = app.pinExec || app.exec;
        var pinned = Tasks.isPinnedExec(pexec);
        var plain = String(app.exec || "").indexOf("@") !== 0;   // a real command line
        var rows = [
            { label: qsTr("Open"), action: function () { root.launch(app.exec); } }
        ];
        if (plain)
            rows.push({ label: qsTr("Open new window"), action: function () {
                Bus.launcherOpen = false;
                Quickshell.execDetached(["sh", "-c", app.exec]);
                Bus.appLaunched();
            } });
        rows.push({ separator: true });
        // r2: Start's own pins
        var sp = root.isStartPinned(app);
        if (sp || root.pinnedExecs.length < root.pinCap)
            rows.push({ label: sp ? qsTr("Unpin from Start") : qsTr("Pin to Start"),
                        action: function () { if (sp) root.startUnpin(app); else root.startPin(app); } });
        if (sp && root.pinnedApps.length > 1) {
            rows.push({ label: qsTr("Move left"), action: function () { root.startPinMove(app, -1); } });
            rows.push({ label: qsTr("Move right"), action: function () { root.startPinMove(app, 1); } });
        }
        rows.push({ label: pinned ? qsTr("Unpin from bar") : qsTr("Pin to bar"),
              action: function () {
                  if (pinned)
                      Tasks.unpinApp(pexec);
                  else
                      Tasks.pinApp(pexec, app.name, app.icon);
              } });
        rows.push({ label: qsTr("Add to desktop"), action: function () {
            Bus.addToDesktop(app.name, pexec, app.icon);
        } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Show in Files"), action: function () {
            Bus.launcherOpen = false;
            Quickshell.execDetached(["sh", "-c", root.showInFilesScript, "sh", root.appDeskId(app)]);
        } });
        // Only OPENS the Store (Installed list). Nothing is removed from here;
        // the Store asks before it removes anything.
        rows.push({ label: qsTr("Uninstall…"), action: function () {
            Bus.launcherOpen = false;
            Quickshell.execDetached(["qs", "ipc", "call", "store", "at", "installed"]);
        } });
        // At the pointer: this layer surface has no global x/y to add.
        Menu.openAtPointer(rows, root.screen, app.name || qsTr("App"), gp.x, gp.y);
    }
    function openContextFor(item, app, pos) {
        // r2: a Settings page is not an app. It used to get Pin to bar / Uninstall.
        if (app && app.kind === "settings") {
            var gp = item.mapToItem(null, pos.x, pos.y);
        gp = Qt.point(Math.round(gp.x), Math.round(gp.y));   // r2 polish: whole pixels
            Menu.openAtPointer([
                { label: qsTr("Open"), action: function () { root.launch(app.exec); } },
                { separator: true },
                { label: qsTr("Add to desktop"), action: function () {
                      Bus.addToDesktop(app.name, "qs ipc call nyxus settingsAt " + String(app.exec).substring(10), app.icon); } }
            ], root.screen, app.name || qsTr("Setting"), gp.x, gp.y);
            return;
        }
        if (app && app.kind === "file")
            root.openFileContext(item, root.filePathFromExec(app.exec), pos, app.name);
        else
            root.openAppContext(item, app, pos);
    }
    function openFileContext(item, path, pos, title) {
        if (!path || !item)
            return;
        var gp = item.mapToItem(null, pos.x, pos.y);
        gp = Qt.point(Math.round(gp.x), Math.round(gp.y));   // r2 polish: whole pixels
        Menu.openAtPointer(root.fileContextEntries(path), root.screen,
                           title || path, gp.x, gp.y);
    }
    // POSIX single-quoting, so a query can never become shell syntax. The
    // handoff below is the one place in this file where USER INPUT reaches a
    // `sh -c`, and the app table's own comment (see `launch`) says that is
    // exactly the thing that must not happen by accident.
    function shq(s) {
        return "'" + String(s).split("'").join("'\\''") + "'";
    }
    function acceptSearch() {
        // r2: a sum is answered by copying its result; otherwise the best match opens
        if (root.answer) {
            root.copyAnswer();
            return;
        }
        if (root.resultRows.length > 0) {
            root.launch(root.resultRows[0].exec);
            return;
        }
        if (root.filteredApps.length > 0) {
            root.launch(root.filteredApps[0].exec);
            return;
        }
        // WIP-640(a). The grid is a substring match over a FIXED table of the
        // build's own 23 apps (see `allApps`), so anything else on the machine
        // — the live ISO's "Install NYXUS · Suxyn" being the one a first-boot
        // user actually needs — can only be found by the full launcher, which
        // reads the freedesktop entries and their Keywords. That handoff
        // existed, and THREW THE TYPED QUERY AWAY: you typed "install", got
        // "0 apps", pressed Enter as the empty state told you to, and were
        // handed an empty search field to type it into again.
        //
        // The query now travels. `nyxus-launcher` takes it as a positional
        // argument (its `Launcher.run` pops argv into the search entry);
        // rofi's `-filter` and wofi's `--search` are the same idea in the two
        // fallbacks, so all three doors open on the same word.
        const q = root.shq(root.query.trim());
        root.launch("nyxus-launcher " + q
                    + " || rofi -show drun -filter " + q
                    + " || wofi --show drun --search " + q);
    }

    // ── recents · real XDG entries ───────────────────────────────────────
    // Reads ~/.local/share/recently-used.xbel, the file GTK and our own apps
    // already write. Entries whose file no longer exists are dropped, so
    // this cannot list something that is not there.
    property var recentFiles: []
    Process {
        id: recentsProc
        command: ["python3", "-c",
            "import os,sys,urllib.parse\n"
            + "import xml.etree.ElementTree as ET\n"
            + "p=os.path.expanduser('~/.local/share/recently-used.xbel')\n"
            + "try: root=ET.parse(p).getroot()\n"
            + "except Exception: sys.exit(0)\n"
            + "out=[]\n"
            + "for b in root.iter('bookmark'):\n"
            + "    h=b.get('href') or ''\n"
            + "    if not h.startswith('file://'): continue\n"
            + "    f=urllib.parse.unquote(h[7:])\n"
            + "    if not os.path.isfile(f): continue\n"
            + "    out.append((b.get('visited') or b.get('modified') or '', f))\n"
            + "out.sort(reverse=True)\n"
            + "seen=set()\n"
            + "for _,f in out:\n"
            + "    if f in seen: continue\n"
            + "    seen.add(f)\n"
            + "    print('%s\\t%s\\t%d\\t%s' % (os.path.basename(f), os.path.basename(os.path.dirname(f)), os.path.getmtime(f), f))\n"
            + "    if len(seen)>=4: break\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = this.text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i].trim()) continue;
                    var p = lines[i].split("\t");
                    if (p.length < 4) continue;
                    out.push({ name: p[0], sub: p[1] + " · " + root.ago(parseInt(p[2])), path: p[3] });
                }
                root.recentFiles = out;
            }
        }
    }
    // ── places · the folders that actually exist ─────────────────────────
    // The glance column used to end in a void whenever RECENT was empty —
    // which on a fresh machine is always, and "40% of the panel is a hole"
    // was most of what the owner meant by bla. This fills it with the one
    // thing every file manager on every platform puts in a sidebar, and it
    // is checked rather than assumed: the list is built from directories
    // that are on disk right now, so a machine without ~/Music does not get
    // a Music row that opens nothing.
    property var places: []
    Process {
        id: placesProc
        command: ["python3", "-c",
            "import os\n"
            + "want=[('Home',''),('Documents','Documents'),('Downloads','Downloads'),\n"
            + "      ('Pictures','Pictures'),('Music','Music'),('Videos','Videos')]\n"
            + "h=os.path.expanduser('~')\n"
            + "for label,sub in want:\n"
            + "    p=os.path.join(h,sub) if sub else h\n"
            + "    if os.path.isdir(p): print('%s\\t%s' % (label,p))\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = this.text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i].trim()) continue;
                    var p = lines[i].split("\t");
                    if (p.length < 2) continue;
                    out.push({ name: p[0], path: p[1] });
                }
                root.places = out;
            }
        }
    }
    // GRAMMAR 9c2: a Quick Folder is a SYSTEM item, so its icon is a ring-less
    // glyph from the one 88-glyph family that recolours with the look - not a
    // full-colour themed folder image, which follows the icon theme instead.
    // (And a full-colour icon must never be tinted: the tint shader discards
    // the source colour.)
    // GRAMMAR 9c2: a recent FILE is a system item too - ring-less glyph from
    // the one family, never a themed full-colour icon.
    function fileGlyph(n) {
        var e = (n || "").toLowerCase();
        if (/\.(png|jpe?g|gif|webp|svg|bmp|avif)$/.test(e)) return "img";
        if (/\.(mp3|flac|wav|ogg|m4a|opus)$/.test(e))       return "music";
        if (/\.(mp4|mkv|webm|mov|avi)$/.test(e))            return "cam";
        if (/\.(pdf|epub|djvu)$/.test(e))                   return "book";
        if (/\.(zip|tar|gz|xz|7z|rar|zst)$/.test(e))        return "box";
        if (/\.(sh|py|js|qml|c|h|cpp|rs|go|json|ya?ml|toml)$/.test(e)) return "code";
        return "note";
    }

    function placeGlyph(n) {
        if (n === "Home") return "home";
        if (n === "Documents") return "note";
        if (n === "Downloads") return "dl";
        if (n === "Pictures") return "img";
        if (n === "Music") return "music";
        if (n === "Videos") return "cam";
        return "folder";
    }

    function placeIcon(n) {
        if (n === "Home") return "user-home";
        if (n === "Documents") return "folder-documents";
        if (n === "Downloads") return "folder-download";
        if (n === "Pictures") return "folder-pictures";
        if (n === "Music") return "folder-music";
        if (n === "Videos") return "folder-videos";
        return "folder";
    }

    // Icon from the real filename, so the row cannot claim a type the file
    // is not. Anything unrecognised falls through to the generic document.
    function iconFor(name) {
        var n = name.toLowerCase();
        var i = n.lastIndexOf(".");
        var e = i < 0 ? "" : n.substring(i + 1);
        if (e === "pdf") return "application-pdf";
        if (["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp"].indexOf(e) !== -1) return "image-x-generic";
        if (["mp3", "flac", "ogg", "wav", "m4a", "opus"].indexOf(e) !== -1) return "audio-x-generic";
        if (["mp4", "mkv", "webm", "avi", "mov"].indexOf(e) !== -1) return "video-x-generic";
        if (["zip", "tar", "gz", "xz", "zst", "7z", "rar", "bz2"].indexOf(e) !== -1) return "package-x-generic";
        if (["odt", "doc", "docx", "rtf"].indexOf(e) !== -1) return "x-office-document";
        if (["ods", "xls", "xlsx", "csv"].indexOf(e) !== -1) return "x-office-spreadsheet";
        return "text-x-generic";
    }
    function ago(mtime) {
        var s = Math.max(0, Math.floor(Date.now() / 1000) - mtime);
        if (s < 3600) return Math.max(1, Math.floor(s / 60)) + "m ago";
        if (s < 86400) return Math.floor(s / 3600) + "h ago";
        if (s < 172800) return "Yesterday";
        return Math.floor(s / 86400) + "d ago";
    }

    // Nothing reads /proc unless somebody is looking at the numbers. The
    // Flyout owns the same property; both are plain `Bus.*Open` bindings on
    // separate surfaces that can never be open at once (Bus.toggle* closes
    // the others), so they cannot fight over it.
    Binding {
        target: Sys
        property: "vitalsActive"
        value: true
        when: Bus.launcherOpen
    }

    Connections {
        target: Bus
        function onLauncherOpenChanged() {
            if (Bus.launcherOpen) {
                root.probeExecs();
                // `search.text` as well as `root.query`. Clearing only the
                // query left the previous search STILL IN THE FIELD while the
                // model thought it was empty, so the menu reopened showing a
                // stale term over an unfiltered grid — and the next keystroke
                // appended to it. Pre-existing; caught by opening the menu on
                // a live session rather than by reading the handler.
                root.query = "";
                search.text = "";
                dSearch.text = "";
                root.kbReset();
                root.activeCat = "all";
                recentsProc.running = true;
                placesProc.running = true;
                // WIP-640(d). The avatars ask Sys whether ~/.face exists
                // rather than pointing an Image at a path that usually does
                // not; re-asking ON OPEN is what preserves the `cache:false`
                // contract these Images were written with — a photo set in
                // Settings shows the next time the menu opens.
                Sys.refreshFace();
                // HyprlandFocusGrab is active, but `focus: true` on the
                // TextInput does not become activeFocus until the grab
                // lands — nested stills showed the placeholder with no
                // caret and a 1 px rest ring, i.e. a field that does not
                // look focused. One tick later, after the grab, put the
                // caret in the field that is actually showing.
                searchFocusSoon.restart();
            }
        }
    }
    Timer {
        id: searchFocusSoon
        interval: 80
        onTriggered: {
            if (!Bus.launcherOpen)
                return;
            if (root.daily)
                dSearch.forceActiveFocus();
            else
                search.forceActiveFocus();
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Bottom-LEFT, above the horizon zone: this surface belongs to the Sigil.
    // It stops at the top of the exclusive zone rather than covering it, so
    // the clock is never hidden by anything (HORIZON §5.3).
    //
    // Owner 2026-08-19: optical air above the bar — not flush, not floating.
    // `barGap` is that gap. Bloom pad still has to hang into the window so
    // the glow is not sliced at the edge (Flyout.qml).
    readonly property int barGap: Theme.s5
    anchors { bottom: true; left: true }
    // TRK-1800: the card's left edge lines up with the Sigil, which Bar.qml
    // puts at `Theme.s7`. It used to sit hard against x=0 while the wordmark
    // it grows out of started 20 px in, so the two never agreed.
    margins {
        bottom: Theme.chromeH - Theme.bloomPad + root.barGap
        left: Theme.s7
    }

    // ── the swell may never be taller than the screen it opens on (WIP-325) ──
    // These were flat 760 / 1040. 760 is fine on the owner's 1920×1080 panel
    // and is 44px too tall on a 1280×800 one: the surface is anchored to the
    // bottom above the bar, so the excess comes off the TOP, and `hyprctl
    // layers` on the booted 08-11 ISO read `nyxus-launcher xywh: 0 -44 1064
    // 784` — the "Afternoon, nyx" greeting and the clock were drawn above the
    // top edge of the display and simply never seen.
    //
    // Nothing about it looked broken, which is why it survived: the menu is
    // full of content, so a missing header reads as a design choice. GAP-2 is
    // "hardware other than this laptop", and this is what that gap looks like
    // in practice.
    //
    // Clamp instead of shrink: on a large panel these still resolve to the
    // designed 760/1040 and nothing moves. `screenGap` keeps the swell off the
    // very top edge so it still reads as a surface rather than a full screen.
    // Daily matches the Settings hub (960×640, homeMax 720): a scannable
    // card, not a second desktop. Classic keeps the Atrium size. GAP-2
    // clamp still applies — never taller/wider than the screen minus bar.
    readonly property int screenGap: 16
    readonly property int availH: (screen ? screen.height : 800) - Theme.chromeH - root.barGap - screenGap
    readonly property int availW: (screen ? screen.width  : 1280) - screenGap
    // TRK-1808: Daily is 560, the mockup's height. It was 600, and when the
    // pinned deck went from two rows of 112 to one row of 80 that freed ~150 px
    // which simply became empty card under the last app row -- I closed a gap in
    // the grid and opened a bigger one below it. Classic keeps 760; its Atrium
    // layout fills the height it asks for.
    // TRK-3364 — Daily grows a right-hand system panel (the owner's 08-28
    // mockup: quick-settings tiles + a live machine snapshot beside the
    // deck), so its width takes the panel's 264 + one s6 gutter on top of
    // the old 760. Height is unchanged; the availW/availH clamp still rules.
    // TRK-4145 — the width test used to read `root.daily && !Theme.lookMagma`,
    // which quietly made MAGMA a 760 build with no system panel. See the note
    // at the GlassChip. A palette does not get a different Start menu.
    // r2 2026-11-27: 560 -> 664 for the daily layout. Measured at 560: the middle column
    // needs 548 px and has 522, so the recent-files row was pushed off the bottom edge and
    // never seen on the Favourites view, and the side column lost most of QUICK. 664 holds
    // two full rows of apps, the recent row and all four quick tiles. Still far inside the
    // screen (the MSI's 1080 leaves 968).
    readonly property int swellHeight: Math.min(root.daily ? 664 : 760, availH)
    readonly property int swellWidth: Math.min(
        root.daily ? 1040 : 760, availW)
    readonly property int layerW: swellWidth + Theme.bloomPad
    readonly property int layerH: swellHeight + Theme.bloomPad

    // WIP-252 never-unmaps this layer. Hyprland kept the first-map size when
    // only implicit size changed (Daily 760×600 stayed Classic 1040×760:
    // `nyxus-launcher xywh 0 224 1064 784`). An explicit `width`/`height`
    // resized it on tty1 to **784×624** (21:35, qs 527361) — then qs warned
    // `Setting width/height is deprecated. Set implicitWidth instead` on
    // every reload. Bake first-map is Daily (`Prefs.launcherStyle`), so
    // implicit IS the first size. Do not set `width`/`height` (deprecated).
    // GAP-2 clamp still applies above.
    // Hyprland keeps the first-map size if we only change implicit size, so a
    // closed Start menu stayed 1064×584 on the LEFT and ate clicks (tabs,
    // drag) after notifications. Collapse the surface when it is idle.
    implicitWidth: root.contentShown ? layerW : 1
    implicitHeight: root.contentShown ? layerH : 1

    // The swell's own untransformed rect, NOT `item: card` — see the long
    // note in Flyout.qml. `item:` maps through the item's transform list, the
    // rise is a Translate, and the resulting mask sat a full swellHeight
    // below the panel, so every click inside the Start menu fell through and
    // dismissed it instead of launching anything.
    mask: Region {
        x: card.x
        y: card.y
        // WIP-252: the window never unmaps now, so the CLOSED state must be
        // expressed here — an empty region makes the mapped window fully
        // click-through, or the invisible surface would eat every click in
        // the card's corner (the 4c3661e lesson).
        width: root.contentShown ? card.width : 0
        height: root.contentShown ? card.height : 0
    }

    // THIS WINDOW NEVER UNMAPS (WIP-252). Every crash report in the cache
    // — WIP-230's six, the 20:2x pair, the 21:0x pair, tonight's, and the
    // four my own IPC stress rig produced — dies the same way: an update
    // posted by something inside this window is delivered while the
    // backing window is being hidden/destroyed, and addToDirtyList walks
    // freed memory. WIP-245 gated the sim, WIP-249 gated the map-side
    // race, a quiesce-then-unmap linger STILL lost the race under stress
    // (4 crashes in 60 toggle cycles). The only state that has never
    // crashed, all day, under every abuse, is a window that stays mapped —
    // the Bar. So the Launcher becomes one: `visible: true`, permanently;
    // CLOSED is expressed as an empty input mask (click-through, above)
    // plus hidden content (the card, below) once the sink animation and a
    // drain beat have passed. Unmapping is the murder weapon; we took it
    // away.
    readonly property bool contentShown: Bus.launcherOpen || unmapLinger.running
    Timer { id: unmapLinger; interval: 650 }
    Connections {
        target: Bus
        function onLauncherOpenChanged() {
            if (Bus.launcherOpen) unmapLinger.stop();
            else unmapLinger.restart();
        }
    }

    HyprlandFocusGrab {
        windows: [root]
        active: Bus.launcherOpen
        onCleared: Bus.launcherOpen = false
    }
    Shortcut {
        sequence: "Escape"
        enabled: Bus.launcherOpen
        onActivated: root.escapeStep()
    }

    // ── the Swell ────────────────────────────────────────────────────────
    Pane {
        id: card
        // WIP-252: the window stays mapped forever; the CARD is what goes
        // away. Item-level visibility inside a live window is ordinary QML —
        // no scene-graph teardown, no posted-event race. The linger keeps it
        // visible through the sink animation so the fade completes on screen.
        visible: root.contentShown
        anchors { left: parent.left; bottom: parent.bottom }
        anchors.bottomMargin: Theme.bloomPad
        width: root.swellWidth
        height: root.swellHeight
        clip: true
        elevation: 2
        // TRK-3651 — widgets have no outer bloom; a 20 px ramp here was the
        // extra "layer" on Start that the chips never drew.
        bloomAtRest: false
        // The start menu is glass, at the bar's density. It was
        // `glassFillStrong` (0.66) — a black slab with a rim, which is exactly
        // what the owner photographed and rejected. `surfaceMid` is the bar's
        // own body; the GlassEdge's Glaze below supplies the depth the bar
        // gets from its gradient. Theme.qml § THE MATERIAL FORMULA.
        fill: Theme.panelMid   // TRK-1812
        // ── ALL FOUR CORNERS, ONE RADIUS (WIP-335) ──────────────────────────
        // Owner, 2026-08-11, looking at the live menu: "the corners around the
        // edges of the start menu, they look like there sharp and then round
        // both — we need to fix that."
        //
        // It was `r0` on three corners and `r3` on the top-right only, on the
        // reasoning that top-right is "the only corner that faces open space".
        // That reasoning describes a panel welded into the screen corner, and
        // this is not one: the swell floats clear of the right half of the
        // display and stands off the bar, so its bottom-right and top-left sit
        // over wallpaper too. One square corner beside one round one is what
        // reads as unfinished — the eye sees the mix, not the logic.
        //
        // The reference language the owner set for this build is a fully
        // rounded floating card, and the rest of the shell already follows it
        // (Pane, tiles, pills, toasts, flyouts). This is the last surface that
        // did not. All three layers below — body, GlassEdge rim and the
        // ReactiveEdge border — carry the same four values, or the rim traces
        // a different outline than the body it is meant to edge.
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBR: Theme.r3
        radiusBL: Theme.r3

        // TRK-3082: Start is Overlay over windows. Same sky crop as the
        // chips so the glass mixes plum the way they do. z -1 is behind
        // Pane's fill shader. Owner 20:18 left this file alone because the
        // stack already matched; the mix still needs the sky underneath.
        SkyBehind {
            z: -1
            anchors.fill: parent
            live: false                // Direction A floor mode "token": no sky crop.
            visible: false             // The COMPONENT is untouched - the bar and
                                       // widget lanes still use it. This one surface
                                       // just no longer uses it as its floor.
            paneScreenX: Theme.s7 + card.x
            paneScreenY: (root.screen ? root.screen.height : 800)
                         - (Theme.chromeH - Theme.bloomPad + root.barGap)
                         - root.implicitHeight + card.y
            screenW: root.screen ? root.screen.width : 1280
            screenH: root.screen ? root.screen.height : 800
            radius: Theme.r3
        }

        // Direction A, floor mode "token" (owner-approved option a): an opaque
        // ground of Theme.elevated at Theme.floorAlpha, NO sky crop. This is what
        // stops the wallpaper brushing through the panel. z:-1 puts it under every
        // painted layer. Widgets keep the no-floor canon; floating surfaces do not.
        SurfaceFloor { cornerRadius: Theme.r3 }


        // The rise is a TRANSFORM, not a `y` binding. `y` participates in
        // the window's implicit size, so animating it makes the surface
        // resize the window that sizes the surface — Qt calls that a binding
        // loop and re-evaluates it every frame for nothing.
        transform: Translate {
            y: Bus.launcherOpen ? 0 : root.swellHeight
            Behavior on y {
                NumberAnimation {
                    id: openAnim
                    duration: Bus.launcherOpen ? Theme.durRise : Theme.durSink
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Bus.launcherOpen ? Theme.curveRise : Theme.curveSink
                }
            }
        }
        opacity: Bus.launcherOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        // GlassEdge / MirrorEdge / the glacier[4] seam sit AFTER the living
        // paint, same as SidePanel: the paint is the body, the edge is the
        // pane. Swell ground is the next child — under the paint (WIP-265).

        // ── the living paint (see Bar.qml for the contract) ──────────────
        // THE WHOLE CARD, and it answers your hand anywhere on it.
        //
        // 2026-08-09, the owner, looking at the open menu on the live screen:
        //   "you can kind of faintly see the liquid swirls — I want to be able
        //    to see them like I do on the bottom bar, but make it so anywhere
        //    you move your mouse in the start menu the swirls activate, not
        //    just the bottom of the start menu."
        //
        // That supersedes the base-only paint this block used to hold, and the
        // reasoning it carried ("a page of labels does not want a light show
        // behind it"). It was not wrong about the risk — it was wrong about
        // where legibility comes from. A 96 px strip at opacity 0.26 under a
        // 0.52→0.80 veil is not a quiet light, it is an invisible one: the
        // owner could not see the build's own signature on its most-opened
        // surface. Legibility is now bought where HORIZON says to buy it —
        // locally, under the type, from the cards' own bodies and the
        // masthead's veil — instead of by dimming the paint to nothing.
        //
        // Brightness is the BAR's, exactly, because "like the bottom bar" is a
        // measurement and not a mood: opacity 0.85, exposure 1.45, bloom 0.80,
        // introStrength 0.55. See Bar.qml § brightness for why these three
        // move together — dye saturation, not gain, is what kills filaments.
        //
        // ── the Swell body, MOVED UNDER THE PAINT (WIP-265) ──────────
        // Identical change and identical reasoning to SidePanel.qml — see
        // the block above its swirl Loader. `GlassEdge` draws ABOVE this
        // Loader, so WIP-259's `body: 1` was darkening the living paint
        // rather than the window behind the card, which is both why the
        // Start Menu's paint went flat AND why a terminal was still legible
        // straight across the app grid. Density comes from
        // `Theme § THE SWELL GROUND`, denser than WIP-259's over-the-paint
        // numbers because underneath it is the only thing doing the job.
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }

        // ⚠ Loaded ON DEMAND — a ShaderEffectSource in a never-exposed
        // window segfaults the scene graph (see Flyout.qml).
        Loader {
            id: cardSwirl
            anchors.fill: parent
            // Owner 2026-09-10: Start was too plain vs the bar and the
            // widget chips. The 08-20 ISO lock (`active: false`) is lifted.
            // Gate on the pref AND on contentShown so the 30-layer
            // ShaderEffectSource chain tears down on close — a live solver
            // in a never-unmapped window (WIP-252) is the segfault this
            // Loader exists to prevent. contentShown holds through the
            // sink linger, then drops; the window itself stays mapped.
            active: Prefs.swirlEnabled && root.contentShown
            sourceComponent: Swirl {
                id: cardPaint
                intensity: Prefs.swirlIntensity
                // The card's own corner. Only the TR faces open space; the
                // other three sit flush to the screen edges, and the solver's
                // vignette has already faded the paint to nothing there, so
                // one radius for all four costs nothing visible.
                cornerRadius: Theme.r3
                // Fed from the Wake below, not from its own HoverHandler: the
                // paint must answer the pointer over the whole page including
                // the parts the tiles and the app list cover, and a handler
                // inside the Swirl would sit UNDER them and never see it.
                // interactive TRUE, and this is what fixes the paint
                // vanishing on its own. Swirl's `_stimulus` is
                // `interactive && hover.hovered`, so with it false the field
                // was awake ONLY for lingerMs (12 s) after the last feedAt().
                // Open the menu, rest your hand, and twelve seconds later the
                // paint had decayed to nothing -- which is exactly what the
                // owner kept reporting: "working now", then "swirls are gone
                // again in the start menu". It was never the drift the second
                // time; it was the linger running out.
                // The Swirl fills the card exactly here (unlike the bar, whose
                // paint band is smaller than its chrome zone -- the reason
                // Bar.qml passes false), so its own HoverHandler covers the
                // right area. HoverHandler is passive and does not block, so
                // every tile, row and field keeps its own hover. The Wake
                // below still feeds position; both write the same _pxCur, so
                // there is no double dye -- one stroke per frame either way.
                interactive: true
                playIntroOnLoad: true
                alwaysAlive: true
                batterySaver: false
                restOpacity: 1.0
                maxStepHz: 72
                // Exact bar recipe (BarSeam.qml). impulseRadius is a fraction
                // of THIS item's height, so the bar's 0.10 is ~17 px on a
                // 168 px strip and ~58 px on Start — that is why the first
                // port looked huge. Scale to the bar's paint height so a
                // strand is the same number of pixels here as on the bar.
                paintMode: Theme.lookMagma
                    ? "paint"
                    : Prefs.swirlMode
                ramp: PaintMood.ramp
                introStrength: 0.55
                // TRK-4146 — this was a flat `0.85`, inherited from BarSeam
                // where the swirl IS the subject: a 168 px strip with nothing
                // on top of it. Start is not that. Here it is a backdrop with
                // twenty tiles and twenty labels over it, and at 0.85 the dye
                // stopped being atmosphere and became weather -- the owner's
                // screenshot has a tan plume lying across the app grid with
                // "Gen Studio", "Media" and "Video" reading through it. A
                // backdrop that you have to read around is not a backdrop.
                // MAGMA takes the bigger cut because its dye is opaque where
                // the glacier ramp is a dark wash that never fought the text.
                opacity: Theme.lookMagma ? 0.34 : 0.72
                exposure: 0.92
                // Same TRK — 1.22 through the ember ramp's thin middle came
                // out khaki, not ember. The mid-stops are the least-used rungs
                // of the ladder, so the plume lands in the one region the
                // palette never tuned. Pushing saturation pulls it back to
                // fire; the real repair is the ramp's middle, not this knob.
                saturation: Theme.lookMagma ? 1.45 : 1.0
                sheen: Theme.lookMagma ? 0.35 : 0.18
                injectGain: Theme.lookMagma ? 0.70 : 0.38
                sweepLo: 0
                sweepHi: 1.0
                sweepGamma: Theme.lookMagma ? 1.35 : 1.0
                impulseRadius: (Theme.lookMagma ? 0.10 : 0.15)
                               * Theme.paintH / Math.max(height, Theme.paintH)
                curlAmp: Theme.lookMagma ? 0.64 : 1.55
                force: 5600
                decayRate: 0.36
                ambientAmp: 0.86
                ambientVortex: 0.90
                ambientCurrentX: 0.042
                ambientCurrentY: 0.032
                ambientEvenSweep: true
                // TRK-4146 — ambient dye is what builds the standing plume
                // between pointer strokes; trimmed under MAGMA so the cloud
                // thins instead of pooling over the grid.
                ambientDye: Theme.lookMagma ? 0.30 : 0.48
                velocityDecay: 0.12
                pointerForceMul: 1.21
                simShort: 96
                bloom: Theme.lookMagma ? 0.80 : 0.45
                audioBass: Beat.bass
                audioMid: Beat.mid
                audioHigh: Beat.high
                audioPulse: Beat.pulse
                audioKick: Beat.kick
                audioDrive: 4.5
                audioDyeKick: 1.6
                musicActive: Beat.hot
            }
        }

        // ── the Wake · the paint answers your hand anywhere on the page ──
        // The bar's Wake (Bar.qml § the Wake), lifted onto the Swell. Same
        // contract: only feed on REAL movement, because `pointChanged` also
        // fires for velocity decay and for frame callbacks, and feeding a
        // stationary pointer 60 times a second holds the solver awake forever
        // for nothing.
        //
        // A HoverHandler and not a MouseArea, and it lives on the Swell rather
        // than over the content: a HoverHandler is passive, so every tile,
        // row, scrollbar and the search field keep their clicks and their own
        // hover states. This only watches.
        property real _wakeX: -1
        property real _wakeY: -1
        // An untyped handle on the loaded Swirl, and the type matters.
        // Loader.item is declared QObject, so a direct feedAt() through it
        // trips the linter's missing-property check — the same warning class
        // as the undefined binding that shipped the unusable 2026.08.07 ISO.
        // The obvious silencer, a cast to Swirl, resolved to NULL at runtime
        // and killed the Wake outright (WIP-216). A var is untyped, so member
        // lookup is dynamic: nothing to warn about, and nothing to null.
        // A `var`, deliberately, and NOT `cardSwirl.item as Swirl`.
        // The cast was the previous attempt at silencing qmllint and it
        // returned null at runtime, which killed the Wake outright: the paint
        // still loaded and still ran its intro, but nothing fed it, so a few
        // seconds after opening the menu the field decayed and the owner
        // reported 'start menu still has no swirls'. It was not the drift
        // that time; it was this line.
        // `var` is untyped, so member lookup is dynamic — qmllint raises no
        // missing-property warning on it, and the call cannot be nulled by a
        // cast that does not resolve.
        property var paint: cardSwirl.item
        HoverHandler {
            id: cardWake
            onHoveredChanged: if (!hovered) { card._wakeX = -1; card._wakeY = -1; }
            onPointChanged: {
                if (!hovered || !Prefs.swirlEnabled || !card.paint)
                    return;
                var px = point.position.x;
                var py = point.position.y;
                if (Math.abs(px - card._wakeX) < 1.0 && Math.abs(py - card._wakeY) < 1.0)
                    return;
                card._wakeX = px;
                card._wakeY = py;
                // Straight through, both axes. The bar has to compress y into
                // 0.14–0.46 because half its paint item hangs off the bottom of
                // the screen; this one fills its card exactly, so the pointer's
                // position IS the stroke's position and the paint gathers under
                // your hand wherever it is.
                card.paint.feedAt(px / Math.max(card.width, 1),
                                  py / Math.max(card.height, 1));
            }
        }

        // The glass sits ON the paint: Lip / Sheen / Glaze from the one
        // component the bar and the widget chips use. body 0 — density is
        // the swellGround under the swirl, not a second darkener over it
        // (WIP-259 / WIP-265). wash 0 — TRK-3056, no extra crown strip.
        GlassEdge {
            anchors.fill: parent
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
            body: 0
            wash: 0
            edging: 0.85
        }

        ReactiveEdge {
            livingEdgeEnabled: false   // owner 2026-09-07: not the Start menu
            haloAtRest: false
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
        }

        MirrorEdge {
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBR: Theme.r3; radiusBL: Theme.r3
            depth: 10
            strength: 0.58
        }

        // 1 px glacier[4] — WidgetChip / SetSlab seam. CutRect so a chamfer
        // cannot leave a rounded spur on a cut card.
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.lookSeam, 0.45)
        }

        // Colour may move; legibility may not (accent.json _swirl rule 5).
        //
        // The veil that used to live here was 96 px tall and ran to 0.80 —
        // it existed to bury a paint that was already invisible. What the
        // page actually needs is the opposite shape: nothing across the body,
        // where the paint is the subject and the cards carry their own fills,
        // and a soft gather at the very base where the app-list rows are
        // unboxed type sitting directly on the paint.
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 132
            visible: Prefs.swirlEnabled
            // Same corner discipline as the card: r3 on all four corners,
            // and nothing clips to it, so a square gather would stand proud
            // of the rounded rim at both bottom corners.
            bottomLeftRadius: Theme.r3
            bottomRightRadius: Theme.r3
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.shelfNone }
                GradientStop { position: 0.55; color: Theme.soften(Theme.void_, 0.22) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.46) }
            }
        }

        // ══ THE GLASS MATERIAL (WIP-787) ═════════════════════════════════
        // Owner 2026-08-19: the thing that MOVES around the EDGES when Start
        // opens. Component `GlassMaterial`; on-switch `focused`. Already here
        // — keep. Not GlassEdge (static lip), not MirrorEdge (static fall),
        // not ReactiveEdge (music/CPU colour, still at rest), not the card
        // Swirl (fills the face). Reuse recipe: GlassMaterial.qml § USE.
        // Position is the wiring: after those four, so the rim sits ON the
        // paint and UNDER the content (WIP-265).
        GlassMaterial {
            anchors.fill: parent
            // The Start Menu holds the Hyprland focus grab whenever it is open,
            // so open IS focused for this surface. Its unfocused state is a real
            // state and not a theoretical one — it is what the card wears while
            // it sinks — and the decouple is what plays during that.
            focused: Bus.launcherOpen
            // The SAME drift offset the card's own Swirl uses (0.0), so the
            // filament is the colour of the paint it is lying on rather than a
            // second, disagreeing colour. `driftCenter` wraps, so this reads the
            // shell-wide drift at this surface's own place in it.
            driftOffset: 0.0
            // GLOBAL LAYOUT COORDINATES, per `field.coordinate_space`. The
            // window is anchored bottom-left behind the bar's exclusive zone, so
            // the card's origin is x 0 and y the screen's height less the bar,
            // the bloom pad and the card itself. Approximate to within the bloom
            // pad, which at a field scale of ~380 px is far below the marbling's
            // own feature size — but it is an approximation and not a measured
            // origin, and it is written down as one.
            paneScreenX: 0
            paneScreenY: (root.screen ? root.screen.height : 800)
                         - Theme.chromeH - root.barGap - Theme.bloomPad - root.swellHeight
            screenW: root.screen ? root.screen.width : 1280
            screenH: root.screen ? root.screen.height : 800
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
        }

        // ══ DAILY · Start is how you begin (TRK-957) ═════════════════════
        // Owner 2026-08-20: a launcher, not a cockpit. Left rail (face,
        // categories, lock, power), search first, six large pinned tiles
        // (icon on top, name only), unpinned as an icon grid. Search
        // results stay a list so PAGE/FILE captions still work. Recents
        // strip only when recentFiles.length > 0 — never Places. Classic
        // Atrium keeps the opt-in cockpit. Radii untouched (WIP-348).
        RowLayout {
            visible: root.daily
            anchors.fill: parent
            clip: true
            // TRK-1800: one frame on all four sides. The right gutter was s8
            // (24) against s6 (16) everywhere else, so the deck sat off-centre
            // in its own card. TRK-2910 keeps that symmetry and states the
            // frame ONCE for the whole shell: s6 (16) vertical, s7 (20)
            // horizontal — the `.hub{padding:16px 20px}` the settings mockup
            // already gives Settings.qml and SetPage.qml's heading. Daily
            // pays 8 px of deck width for it; Classic, below, gets 24 back.
            anchors.topMargin: Theme.s6
            // r3 (22) not s6 (16): the power chip sat in the bottom-left
            // fillet and the card's rounded clip knifed it.
            anchors.bottomMargin: Theme.r3
            anchors.leftMargin: Theme.s7
            anchors.rightMargin: Theme.s7
            spacing: Theme.s6

            // ── the rail: who you are, what you're looking at, and out ───
            ColumnLayout {
                Layout.fillHeight: true
                // TRK-1808: the column is exactly as wide as its tiles. A 54
                // column around 46 px children left 4 px of slack down each
                // side, so nothing in the rail ever lined up with anything.
                Layout.preferredWidth: 56
                Layout.bottomMargin: Theme.s3
                spacing: Theme.s3

                // The account photo → Settings ▸ Account, same contract as
                // Classic's identity tile (and the same ~/.face file).
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56

                    CrystalGem {
                        anchors.fill: parent
                        visible: dFace.status !== Image.Ready
                        hot: dAvatarHover.hovered
                        on: false
                        lookX: dAvatarHover.hovered ? 0.15 : 0
                        lookY: dAvatarHover.hovered ? -0.10 : 0
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: dFace.status === Image.Ready
                        radius: width / 2
                        color: "transparent"
                    }
                    Image {
                        id: dFace
                        anchors.fill: parent
                        // WIP-640(d): only when it is really there — see
                        // Sys.qml § the account picture.
                        source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                        sourceSize.width: 92; sourceSize.height: 92
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: dFace
                        source: dFace
                        visible: dFace.status === Image.Ready
                        maskEnabled: true
                        maskSource: dFaceMask
                    }
                    Item {
                        id: dFaceMask
                        anchors.fill: parent
                        layer.enabled: true
                        visible: false
                        Rectangle { anchors.fill: parent; radius: width / 2; color: "black" }
                    }
                    HoverHandler { id: dAvatarHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: root.openQmlSettings("account")
                    }
                }

                Item { Layout.preferredHeight: Theme.s4 }

                Repeater {
                    model: root.categories
                    delegate: CrystalChip {
                        required property var modelData
                        Layout.alignment: Qt.AlignHCenter
                        // 44, not 52: ALL APPS made it six chips, and six at 52
                        // pushed Power off the foot of the rail. 6 x 44 takes
                        // the same height the old 5 x 52 did.
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        Layout.minimumHeight: 44
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        gemPx: 44
                        glyph: modelData.glyph
                        label: modelData.label
                        floatName: true
                        on: root.activeCat === modelData.key && !root.searching
                        onTapped: {
                            root.activeCat = modelData.key;
                            root.query = "";
                            dSearch.text = "";
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Lock and power at the foot of the rail — the same two
                // reach-for-by-mouse acts Classic's masthead carries.
                Repeater {
                    model: [
                        { glyph: "\uf023", act: "lock"  },
                        { glyph: "\uf011", act: "power" }
                    ]
                    delegate: CrystalChip {
                        required property var modelData
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        Layout.minimumHeight: 52
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        gemPx: 52
                        glyph: modelData.glyph
                        label: modelData.act === "power" ? qsTr("Power") : qsTr("Lock")
                        floatName: true
                        danger: modelData.act === "power"
                        onTapped: {
                            if (modelData.act === "power") Bus.togglePower();
                            else Quickshell.execDetached(["loginctl", "lock-session"]);
                        }
                    }
                }
            }

            // ── the rail divider, TAPERED (WIP-340) ─────────────────────────
            // Owner, 2026-08-11, after the card corners went round: the menu
            // still read as "square and rounded both". The card was not the
            // problem by then — this was.
            //
            // It was a bare 1px Rectangle with `fillHeight: true` and no
            // radius, so it ran the FULL height of the content and stopped dead
            // at both ends, square, a few pixels from corners that had just
            // been rounded to r3. Every other rule in this build is the `Rail`
            // component, which tapers and fades at its ends precisely so a
            // hairline never terminates in a hard edge — this one line had
            // never been converted, and next to a round corner it is the thing
            // the eye catches.
            //
            // Same treatment, vertically: fade to nothing at both ends so it
            // resolves into the glass instead of butting into the corner, and
            // hold it off the card's radius so it cannot reach the curve at
            // all. `Rail` itself is horizontal-only, so this is its gradient
            // rather than a rewrite of a shared component other surfaces rely
            // on.
            Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.topMargin: Theme.r3
                Layout.bottomMargin: Theme.r3
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0.00; color: "transparent" }
                    GradientStop { position: 0.18; color: root.iceHairline }
                    GradientStop { position: 0.82; color: root.iceHairline }
                    GradientStop { position: 1.00; color: "transparent" }
                }
            }

            // ── the deck ─────────────────────────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: Theme.s5

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.rightMargin: Theme.s6
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: root.helloLine
                        color: Theme.text
                        font.family: Theme.fScript
                        font.pixelSize: Math.round(Theme.tDisplay * Theme.scriptScale)
                        font.letterSpacing: Theme.trackScript
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: Qt.formatDate(clock.date, "dddd · d MMMM")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                }

                // ── search first — WidgetChip glass, not a flat ice plate ──
                GlassChip {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    focusLevel: dSearch.activeFocus ? 1.0 : 0.18
                    edging: 0.70

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4

                        Text {
                            renderType: Theme.textCrisp
                            text: "\uf002"
                            font.family: Theme.fIcon
                            font.pixelSize: Theme.tCaption
                            Layout.alignment: Qt.AlignVCenter
                            color: dSearch.activeFocus ? root.iceInteractive : Theme.textDim
                        }
                        TextInput {
                            renderType: Theme.textCrisp
                            id: dSearch
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            verticalAlignment: TextInput.AlignVCenter
                            selectByMouse: true
                            selectionColor: Theme.soften(root.iceInteractive, 0.45)
                            clip: true
                            onTextChanged: root.query = text
                            onAccepted: root.acceptSearch()
                            Keys.onPressed: function (event) {
                                if (root.kbKey(event))
                                    event.accepted = true;
                            }
                            focus: root.daily
                            cursorDelegate: Rectangle {
                                width: 2
                                color: root.iceInteractive
                                SequentialAnimation on opacity {
                                    running: dSearch.activeFocus
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0; duration: Theme.durBase }
                                    NumberAnimation { to: 1; duration: Theme.durBase }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("Search applications, files and settings…")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                // Stay until they type. Hiding on focus left
                                // an empty ice box with no caret (the
                                // "doesn't look focused" still).
                                visible: dSearch.text.length === 0
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.topMargin: 2   // r2 polish: onto the typed text's baseline
                            text: root.searchCountLabel
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.letterSpacing: Theme.trackMicro
                        }
                    }
                }

                // Pinned tiles, unpinned icon grid, search list, recents strip.
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.rightMargin: Theme.s6
                            visible: !root.searching && root.activeCat === "all" && root.pinnedApps.length > 0
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("PINNED")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                            Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
                            // TRK-1808: the mockup's section head is label,
                            // then a hairline that eats the row, then the count
                            // hard right in mono. The count was missing here
                            // entirely, so the head trailed off into nothing.
                            Text {
                                renderType: Theme.textCrisp
                                Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                                text: root.pinnedApps.length
                                color: Theme.soften(Theme.textDim, 0.7)
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                        }

                        // ── TRK-2203 · THE PIN SHELF ─────────────────────
                        // The pinned six were six loose cards on the panel
                        // ground, at the same weight and the same spacing as
                        // the app grid twelve pixels below them. The head said
                        // PINNED; the tiles said nothing. Two rows of squares
                        // separated only by a hairline is not a tier, and it is
                        // a large part of why this surface reads as one
                        // undifferentiated field of icons.
                        //
                        // They sit on a PLATE now — the same containing Pane
                        // the vitals card uses (elevation 1, r2, void 0.55), so
                        // no new material is invented. The tiles inside step
                        // DOWN in weight because the plate is now carrying it:
                        // a tier is a thing you can see the edge of.
                        // TRK-3370 — a card-sized plate on the Start body
                        // wears the widgets' stack (SetSlab), not a flat
                        // soften(void_) fill.
                        // One row of six. A 3×2 of 132 px prize tiles ate the
                        // deck and left APPS a 120 px strip at the foot.
                        GlassChip {
                            id: pinTray
                            Layout.fillWidth: true
                            Layout.rightMargin: Theme.s6
                            visible: !root.searching && root.activeCat === "all" && root.pinnedApps.length > 0
                            implicitHeight: pinDeck.implicitHeight + Theme.s4 * 2
                            focusLevel: 0.22
                            edging: 0.85
                        GridLayout {
                            id: pinDeck
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Theme.s4
                            columns: 6
                            rowSpacing: Theme.s3
                            columnSpacing: Theme.s3

                            Repeater {
                                id: pinRep
                                model: root.pinnedApps
                                delegate: GlassTile {
                                    id: pinGlassTile
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 100
                                    prize: true
                                    iconName: modelData.icon
                                    label: modelData.name
                                    coreTint: root.tileCore(modelData.exec)
                                    pip: root.tilePip(modelData.exec)
                                    pipKind: "amber"
                                    onActivated: root.launch(modelData.exec)
                                    onContextRequested: function (pos) { root.openAppContext(pinGlassTile, modelData, pos); }
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: -2
                                        z: 50
                                        radius: Theme.r2
                                        color: Theme.soften(root.iceInteractive, 0.10)
                                        border.width: 2
                                        border.color: root.iceInteractive
                                        visible: root.kbIs("pins", pinGlassTile.index)
                                    }
                                }
                            }
                        }
                        }

                        // ══ the REFLECTION · the deck stands on polished glass ══
                        // Owner, 2026-08-09: "needs to look more like how the
                        // bottom bar, where the icons have that mirror look
                        // underneath them… it should look like a mirror, then
                        // whatever moves by it you see."
                        //
                        // This is Bar.qml's dock-icon recipe, unchanged in
                        // kind and moved onto the Start Menu's pinned deck:
                        // a flipped copy of the object, masked by a gradient
                        // that dies over Theme.reflectH, at Theme.reflectAlpha.
                        // One source for the whole deck rather than six —
                        // same picture, one texture instead of six.
                        //
                        // It is a LIVE ShaderEffectSource, which is the half
                        // that answers "whatever moves by it you see": the
                        // tiles it mirrors sit over the drifting paint, so the
                        // reflection carries the paint's motion too. What it
                        // honestly cannot do is mirror other WINDOWS — a
                        // layer-shell surface cannot sample what the
                        // compositor draws above it, and no amount of QML
                        // changes that.
                        Item {
                            id: pinMirrorSlot
                            // TRK-1808 / WIP-659(a) CLOSED BY REMOVAL. This
                            // reflection samples the bottom 34 px of the pin
                            // deck. That band used to be tile bottom; with the
                            // deck at one row of 80 it is now the LABEL band,
                            // so it mirrored the words "Files / Web Browser /
                            // Mail ..." upside down under the row. The 08-15 VM
                            // audit had already filed it as a "clipped phantom
                            // third row"; the height change made it unmistakable.
                            // The mockup has no reflection under the pins, so it
                            // goes rather than gets re-tuned. Invisible in a
                            // ColumnLayout also surrenders its 34 px.
                            visible: false
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            // ⚠ WIP-659(a) — WHY THE THREE INNER ITEMS ARE
                            // LIFTED BY `-lift`. The 08-15 VM audit filed this
                            // reflection as a defect: "the PINNED grid shows a
                            // clipped phantom third row — empty tile outlines
                            // under Settings/Terminal/Store". It is not a
                            // phantom row and it is not clipped; it is this
                            // mirror, which the owner asked for by name
                            // (2026-08-09, see above). What made it READ as a
                            // third row is that it did not touch the object it
                            // reflects: the ColumnLayout's own `spacing`
                            // (Theme.s4) sat between the deck and this slot,
                            // and the mirrored slice's first 4px are the empty
                            // band under each tile's Pane — twelve pixels of
                            // nothing, and then a bright tile edge, which the
                            // eye reads as the top of a NEW tile rather than
                            // the bottom of the one above. A reflection that
                            // is not in contact with its object is a picture
                            // of a different object.
                            //
                            // Nothing is resized and nothing is clipped: the
                            // three inner items draw `lift` px higher, into
                            // the layout gap they were separated by, and the
                            // sourceRect starts at the Pane's real bottom
                            // edge. The alpha, the mask depth and the owner's
                            // 1.9× strength are all untouched.
                            readonly property int lift: Theme.s4
                            // The empty band under each tile's Pane
                            // (`anchors.bottomMargin: 6` on the delegate).
                            readonly property int deckPad: 6
                            // Closed menu: nothing here renders at all. The
                            // live-gate below stops the updates; this stops
                            // the render, and between them the scene graph
                            // has nothing to walk in an unexposed window.
                            // TRK-1808 removed this slot by binding `visible: false`
                            // above; WIP-252's render gate below it then bound `visible`
                            // a SECOND time on the same object, which QML rejects outright
                            // ("Property value set multiple times") -> Launcher unavailable
                            // -> the WHOLE shell failed to load. Kept the removal, dropped
                            // the stale render gate: an invisible slot needs no render gate.

                            // ⚠ THE FLIP MUST BE BAKED INTO A LAYER (WIP-333).
                            // Owner, 2026-08-11: "the mirrored look is
                            // backwards" — and it was not mirrored at all. The
                            // Scale used to sit on the ShaderEffectSource
                            // itself, and a ShaderEffectSource that is only
                            // consumed as `source:` by MultiEffect is SAMPLED,
                            // not drawn: its own transform never runs, so the
                            // reflection was a straight copy of the tiles with
                            // the subtitles still reading right-side-up.
                            //
                            // Bar.qml has always been correct and is why the
                            // owner likes the bar's version: there the flip is
                            // on an Image INSIDE a `layer.enabled` Item, so it
                            // is baked into that layer's texture before anything
                            // samples it. Same structure here — the wrapper is
                            // the fix, not the Scale.
                            //
                            // Not `textureMirroring: NoMirroring` either, which
                            // also flips: that property exists to correct the
                            // FBO's y-axis and defaults to MirrorVertically, so
                            // using it to mean "upside down" reads as a bug to
                            // the next person and breaks if the default moves.
                            Item {
                                id: pinMirror
                                anchors.fill: parent
                                anchors.topMargin: -pinMirrorSlot.lift
                                anchors.bottomMargin: pinMirrorSlot.lift
                                visible: false
                                layer.enabled: true
                                ShaderEffectSource {
                                    anchors.fill: parent
                                    // NOT unconditionally live. A ShaderEffectSource
                                    // that keeps updating inside a window the
                                    // compositor has never exposed segfaults the
                                    // scene graph in QQuickItem::update() -- the trap
                                    // cardSwirl's Loader already documents, which I
                                    // walked into by leaving these two ungated. It
                                    // crashed the owner's shell.
                                    live: Bus.launcherOpen   // WIP-252: stop at close START
                                    hideSource: false
                                    sourceItem: pinDeck
                                    // Only the bottom slice of the deck: a
                                    // reflection shows the near edge of the object,
                                    // not the whole of it.
                                    sourceRect: Qt.rect(0,
                                        Math.max(0, pinDeck.height - 34 - pinMirrorSlot.deckPad),
                                        pinDeck.width, 34)
                                    transform: Scale { origin.y: 17; yScale: -1 }
                                }
                            }
                            Item {
                                id: pinMirrorMask
                                anchors.fill: parent
                                anchors.topMargin: -pinMirrorSlot.lift
                                anchors.bottomMargin: pinMirrorSlot.lift
                                visible: false
                                layer.enabled: true
                                Rectangle {
                                    anchors.fill: parent
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: Theme.soften(Theme.text, 1.0) }
                                        GradientStop { position: Theme.reflectH; color: Theme.soften(Theme.text, 0.0) }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.text, 0.0) }
                                    }
                                }
                            }
                            MultiEffect {
                                anchors.fill: parent
                                anchors.topMargin: -pinMirrorSlot.lift
                                anchors.bottomMargin: pinMirrorSlot.lift
                                source: pinMirror
                                maskEnabled: true
                                maskSource: pinMirrorMask
                                // Above the dock icons' own 0.30: the owner
                                // asked for this one to be MORE visible than
                                // the bar's ("the mirror needs to be more
                                // visible"), and a tile is a much larger
                                // object than a 22 px icon, so the same alpha
                                // reads as less on it.
                                opacity: Theme.reflectAlpha * 1.9
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.rightMargin: Theme.s6
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                text: root.searching ? qsTr("RESULTS")
                                    : root.activeCat === "all" ? "APPS"
                                    : root.catLabel(root.activeCat)
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                            Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
                            // TRK-1808: this count used to sit BEFORE the rail,
                            // so it hung mid-row beside the label and the head
                            // had no right end. It anchors the right now, in
                            // fNum — the label already says what is being
                            // counted, so the number carries itself.
                            Text {
                                renderType: Theme.textCrisp
                                Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                                text: root.rosterApps.length
                                color: Theme.soften(Theme.textDim, 0.7)
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                        }

                        Flickable {
                            id: dGridScroll
                            visible: !root.searching && !root.alphaMode
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 220
                            contentHeight: dAppGrid.implicitHeight
                            clip: true
                            // MultiEffect bloom on the gems draws outside the
                            // item; without a layer, Flickable.clip cannot
                            // keep a scrolled row inside the Start pane.
                            layer.enabled: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollRail { flick: dGridScroll }

                            Rectangle {
                                y: dGridScroll.contentY + dGridScroll.height - height
                                width: dGridScroll.width
                                height: 44
                                z: 5
                                visible: dGridScroll.contentHeight > dGridScroll.height + 4
                                opacity: Math.min(1, Math.max(0,
                                    (dGridScroll.contentHeight - dGridScroll.height - dGridScroll.contentY) / 40))
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: Theme.shelfNone }
                                    GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
                                }
                            }

                            GridLayout {
                                id: dAppGrid
                                width: parent.width - Theme.s6
                                columns: 4
                                rowSpacing: Theme.s5
                                columnSpacing: Theme.s5

                                Repeater {
                                    id: appRep
                                    model: root.rosterApps
                                    delegate: GlassTile {
                                        id: appGlassTile
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 108
                                        prize: false
                                        iconName: modelData.icon
                                        label: modelData.name
                                        coreTint: root.tileCore(modelData.exec)
                                        pip: root.tilePip(modelData.exec)
                                        pipKind: "amber"
                                        onActivated: root.launch(modelData.exec)
                                        onContextRequested: function (pos) { root.openAppContext(appGlassTile, modelData, pos); }
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: -2
                                        z: 50
                                        radius: Theme.r2
                                        color: Theme.soften(root.iceInteractive, 0.10)
                                        border.width: 2
                                        border.color: root.iceInteractive
                                        visible: root.kbIs("apps", appGlassTile.index)
                                    }
                                    }
                                }
                            }
                        }

                        // ── r2 · the answer ──────────────────────────────
                        // "12*7.5", "15% of 80", "5 ft in cm": answered here. Enter or a
                        // tap copies the number.
                        GlassChip {
                            visible: root.searching && root.answer !== null
                            Layout.fillWidth: true
                            Layout.rightMargin: Theme.s6
                            Layout.preferredHeight: 56
                            focusLevel: ansTap.pressed ? 1.0 : (ansHov.hovered ? 0.9 : 0.55)
                            edging: 0.85
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s6
                                anchors.rightMargin: Theme.s6
                                spacing: Theme.s6
                                Text {
                                    renderType: Theme.textCrisp
                                    text: ""
                                    font.family: Theme.fIcon
                                    font.pixelSize: Theme.tHead
                                    color: root.iceInteractive
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: root.answer ? root.answer.line : ""
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: root.answer ? root.answer.text : ""
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tTitle
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: root.answerCopied ? qsTr("COPIED") : "↵   " + qsTr("COPY")
                                    color: root.answerCopied ? Theme.ok : root.iceInteractive
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.letterSpacing: Theme.trackMicro
                                }
                            }
                            HoverHandler { id: ansHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: ansTap; onTapped: root.copyAnswer() }
                        }

                        // ── r2 · ALL APPS, A to Z ────────────────────────
                        RowLayout {
                            visible: root.alphaMode
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.rightMargin: Theme.s3
                            spacing: Theme.s3
                            Flickable {
                                id: dAlphaScroll
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentHeight: dAlphaGrid.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollRail { flick: dAlphaScroll }
                                // the same "more below" fade the tile grid has
                                Rectangle {
                                    y: dAlphaScroll.contentY + dAlphaScroll.height - height
                                    width: dAlphaScroll.width
                                    height: 44
                                    z: 5
                                    visible: dAlphaScroll.contentHeight > dAlphaScroll.height + 4
                                    opacity: Math.min(1, Math.max(0,
                                        (dAlphaScroll.contentHeight - dAlphaScroll.height - dAlphaScroll.contentY) / 40))
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: Theme.shelfNone }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
                                    }
                                }
                                GridLayout {
                                    id: dAlphaGrid
                                    width: parent.width - Theme.s6
                                    flow: GridLayout.TopToBottom
                                    rows: root.alphaRows
                                    rowSpacing: 1
                                    columnSpacing: Theme.s5
                                    Repeater {
                                        id: alphaRep
                                        model: root.alphaMode ? root.rosterApps : []
                                        delegate: Rectangle {
                                            id: aRow
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 120
                                            Layout.preferredHeight: 40
                                            radius: Theme.r1
                                            color: aRowTap.pressed ? Theme.soften(root.icePrimary, 0.22)
                                                 : (aRowHov.hovered ? Theme.soften(root.icePrimary, 0.10) : Theme.soften(Theme.void_, 0.30))
                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 2
                                                height: 20
                                                radius: 1
                                                color: root.icePrimary
                                                visible: aRowHov.hovered || root.kbIs("apps", aRow.index)
                                            }
                                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                            Rectangle {
                                                anchors.fill: parent
                                                z: 50
                                                radius: Theme.r1
                                                color: Theme.soften(root.iceInteractive, 0.10)
                                                border.width: 2
                                                border.color: root.iceInteractive
                                                visible: root.kbIs("apps", aRow.index)
                                            }
                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: Theme.s3
                                                anchors.rightMargin: Theme.s4
                                                spacing: Theme.s4
                                                Text {
                                                    renderType: Theme.textCrisp
                                                    Layout.preferredWidth: 16
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: root.alphaFirst(aRow.index) ? root.alphaLetter(aRow.modelData) : ""
                                                    color: root.iceInteractive
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tLabel
                                                    font.weight: Font.DemiBold
                                                }
                                                CrystalGem {
                                                    Layout.preferredWidth: 28
                                                    Layout.preferredHeight: 28
                                                    hot: aRowHov.hovered
                                                    iconName: aRow.modelData.icon
                                                }
                                                Text {
                                                    renderType: Theme.textCrisp
                                                    Layout.fillWidth: true
                                                    text: aRow.modelData.name
                                                    color: aRowHov.hovered ? Theme.text : Theme.textMuted
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tBody
                                                    elide: Text.ElideRight
                                                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                                }
                                            }
                                            HoverHandler { id: aRowHov; cursorShape: Qt.PointingHandCursor }
                                            TapHandler {
                                                id: aRowTap
                                                acceptedButtons: Qt.LeftButton
                                                onTapped: root.launch(aRow.modelData.exec)
                                            }
                                            TapHandler {
                                                acceptedButtons: Qt.RightButton
                                                onTapped: function (eventPoint) {
                                                    root.openContextFor(aRow, aRow.modelData, eventPoint.position);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            // the jump strip: a letter with no apps is dim and does nothing
                            Item {
                                id: alphaStrip
                                Layout.preferredWidth: 16
                                Layout.fillHeight: true
                                readonly property int step: Math.max(10, Math.min(16, Math.floor(alphaStrip.height / 27)))
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    Repeater {
                                        model: ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N",
                                                "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "#"]
                                        delegate: Item {
                                            id: aLet
                                            required property string modelData
                                            readonly property bool has: root.alphaHas[aLet.modelData] === true
                                            width: 16
                                            height: alphaStrip.step
                                            Text {
                                                renderType: Theme.textCrisp
                                                anchors.centerIn: parent
                                                text: aLet.modelData
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tMicro
                                                font.weight: Font.Medium
                                                color: !aLet.has ? Theme.soften(Theme.textDim, 0.45)
                                                     : (aLetHov.hovered ? Theme.text : root.iceInteractive)
                                            }
                                            HoverHandler {
                                                id: aLetHov
                                                enabled: aLet.has
                                                cursorShape: Qt.PointingHandCursor
                                            }
                                            // the letter under the pointer gets a small ground, so the 16 px target shows before it is pressed
                                            Rectangle {
                                                z: -1
                                                anchors.fill: parent
                                                radius: Theme.s2
                                                color: Theme.soften(root.iceInteractive, aLetTap.pressed ? 0.30 : 0.14)
                                                visible: aLet.has && (aLetHov.hovered || aLetTap.pressed)
                                            }
                                            TapHandler { id: aLetTap; enabled: aLet.has; onTapped: root.alphaJump(aLet.modelData) }
                                        }
                                    }
                                }
                            }
                        }

                        Flickable {
                            id: dListScroll
                            visible: root.searching
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: dList.implicitHeight
                            clip: true
                            layer.enabled: true
                            boundsBehavior: Flickable.StopAtBounds

                            // WIP-332: the rail. The fade below says "there is
                            // more"; it cannot say HOW MUCH more or where you
                            // are in it, which is what a scrollbar is for. Both
                            // stay — they answer different questions.
                            ScrollRail { flick: dListScroll }

                            // Same bottom fade as Classic's grid: says "more
                            // below" without a scrollbar, stops the last row
                            // being knifed by the clip.
                            Rectangle {
                                y: dListScroll.contentY + dListScroll.height - height
                                width: dListScroll.width
                                height: 44
                                z: 5
                                visible: dListScroll.contentHeight > dListScroll.height + 4
                                opacity: Math.min(1, Math.max(0,
                                    (dListScroll.contentHeight - dListScroll.height - dListScroll.contentY) / 40))
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: Theme.shelfNone }
                                    GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
                                }
                            }

                            ColumnLayout {
                                id: dList
                                width: parent.width - Theme.s6
                                spacing: 1

                                Repeater {
                                    id: listRep
                                    model: root.rosterApps
                                    delegate: ColumnLayout {
                                        id: dRowWrap
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        spacing: 0
                                        // r2 · the group's name, above its first row
                                        Item {
                                            visible: dRowWrap.modelData.head === true
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: dRowWrap.index === 0 ? 18 : 28
                                            Text {
                                                renderType: Theme.textCrisp
                                                anchors.left: parent.left
                                                anchors.leftMargin: Theme.s3
                                                anchors.bottom: parent.bottom
                                                anchors.bottomMargin: Theme.s3
                                                text: root.groupLabel(dRowWrap.modelData.group)
                                                color: Theme.textDim
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tMicro
                                                font.weight: Font.Medium
                                                font.letterSpacing: Theme.trackMicro
                                            }
                                        }
                                    Rectangle {
                                        id: dRow
                                        property var modelData: dRowWrap.modelData
                                        property int index: dRowWrap.index
                                        Rectangle {
                                            anchors.fill: parent
                                            z: 50
                                            radius: Theme.r1
                                            color: Theme.soften(root.iceInteractive, 0.10)
                                            border.width: 2
                                            border.color: root.iceInteractive
                                            visible: root.kbIs("list", dRow.index)
                                        }
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 40
                                        radius: Theme.r1
                                        // At rest this was "transparent", which
                                        // was correct while the paint was a dim
                                        // 96 px strip at the far end of the page
                                        // and this column sat on plain glass.
                                        // With the paint filling the card these
                                        // rows are unboxed type lying directly
                                        // on a moving light, and HORIZON's rule
                                        // is that legibility is bought LOCALLY,
                                        // under the type, never by dimming the
                                        // paint back to nothing. So each row now
                                        // carries the faintest body of its own —
                                        // far too little to read as a box, just
                                        // enough that a ribbon passing under the
                                        // list cannot take the words with it.
                                        color: dRowTap.pressed ? Theme.soften(root.icePrimary, 0.22)
                                             : (dRowHover.hovered ? Theme.soften(root.icePrimary, 0.10) : Theme.soften(Theme.void_, 0.30))
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 2
                                            height: 20
                                            radius: 1
                                            color: root.icePrimary
                                            visible: dRowHover.hovered || root.kbIs("list", dRow.index)
                                        }
                                        Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: Theme.s3
                                            anchors.rightMargin: Theme.s4
                                            spacing: Theme.s5

                                            CrystalGem {
                                                Layout.preferredWidth: 28
                                                Layout.preferredHeight: 28
                                                hot: dRowHover.hovered
                                                iconName: dRow.modelData.icon
                                            }
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                text: dRow.modelData.name
                                                color: dRowHover.hovered ? Theme.text : Theme.textMuted
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tBody
                                                elide: Text.ElideRight
                                                clip: true
                                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                renderType: Theme.textCrisp
                                                // r2: every row says what it is; the top row says Enter opens it
                                                Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                                                readonly property bool enterRow: dRow.index === 0 && root.kbIdx < 0
                                                                                 && root.answer === null
                                                text: (enterRow ? "\u21b5   " : "") + root.rowTag(dRow.modelData)
                                                color: enterRow ? root.iceInteractive : Theme.textDim
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tMicro
                                                font.letterSpacing: Theme.trackMicro
                                            }
                                        }
                                        HoverHandler { id: dRowHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler {
                                            id: dRowTap
                                            acceptedButtons: Qt.LeftButton
                                            onTapped: root.launch(dRow.modelData.exec)
                                        }
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: function (eventPoint) {
                                                root.openContextFor(dRow, dRow.modelData, eventPoint.position);
                                            }
                                        }
                                    }
                                    }
                                }
                            }
                        }

                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: root.searching && root.resultRows.length === 0 && root.answer === null
                            text: "Nothing matches “" + root.query.trim() + "”.  Press Enter to search everything installed."
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }

                        // ── the foot ────────────────────────────────────
                        // TRK-2302. The mockup's `.foot` is ONE 28 px row:
                        // "recents + foot share one row: the strip is no
                        // longer a lone band". It was a 32 px labelled band
                        // with the edition mark on a second line below it —
                        // two rows spending ~56 px of a 560 px card on three
                        // chips and six words. The chips ARE the label now:
                        // a row of file chips does not need to be told it is
                        // recent files.
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.rightMargin: Theme.s6
                            Layout.preferredHeight: 28
                            Layout.fillHeight: false   // r2: see apply-start.py step 10
                            spacing: Theme.s4

                            Flickable {
                                visible: !root.searching && root.recentFiles.length > 0
                                id: dRecentStrip
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                // r2 · a chip that does not fit fades out at the edge (it was cut
                                // mid-word against the edition mark)
                                Rectangle {
                                    x: dRecentStrip.contentX + dRecentStrip.width - width
                                    z: 5
                                    width: 36
                                    height: dRecentStrip.height
                                    visible: dRecentStrip.contentWidth > dRecentStrip.width + 2
                                             && dRecentStrip.contentX < dRecentStrip.contentWidth - dRecentStrip.width - 2
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Theme.shelfNone }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
                                    }
                                }
                                flickableDirection: Flickable.HorizontalFlick
                                boundsBehavior: Flickable.StopAtBounds
                                contentWidth: dRecentRow.implicitWidth
                                contentHeight: height

                                RowLayout {
                                    id: dRecentRow
                                    height: dRecentStrip.height
                                    spacing: Theme.s2

                                    Repeater {
                                        model: root.recentFiles
                                        delegate: Rectangle {
                                            id: dRecentChip
                                            required property var modelData
                                            Layout.preferredHeight: 28
                                            implicitWidth: dRecentChipRow.implicitWidth + Theme.s5
                                            radius: Theme.r1
                                            color: dRecentTap.pressed ? Theme.soften(root.icePrimary, 0.22) : (dRecentHov.hovered ? Theme.elevated : Theme.soften(Theme.void_, 0.30))
                                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                            RowLayout {
                                                id: dRecentChipRow
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: Theme.s3
                                                spacing: Theme.s3
                                                Image {
                                                    Layout.preferredWidth: 16
                                                    Layout.preferredHeight: 16
                                                    sourceSize.width: 16
                                                    sourceSize.height: 16
                                                    smooth: true
                                                    fillMode: Image.PreserveAspectFit
                                                    source: Quickshell.iconPath(root.iconFor(dRecentChip.modelData.name), "folder")
                                                }
                                                Text {
                                                    renderType: Theme.textCrisp
                                                    text: dRecentChip.modelData.name
                                                    color: Theme.text
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tCaption
                                                    elide: Text.ElideRight
                                                    clip: true
                                                    Layout.maximumWidth: 140
                                                }
                                                // r2 · how long ago it was used
                                                Text {
                                                    renderType: Theme.textCrisp
                                                    text: String(dRecentChip.modelData.sub || "").split(" \u00b7 ").pop()
                                                    color: Theme.textDim
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Theme.tMicro
                                                }
                                            }
                                            HoverHandler { id: dRecentHov; cursorShape: Qt.PointingHandCursor }
                                            TapHandler { id: dRecentTap; onTapped: root.openPath(dRecentChip.modelData.path) }
                                            // r2 · a file is a file here too: the same menu Files gives it
                                            TapHandler {
                                                acceptedButtons: Qt.RightButton
                                                onTapped: function (eventPoint) {
                                                    root.openFileContext(dRecentChip, dRecentChip.modelData.path,
                                                                         eventPoint.position, dRecentChip.modelData.name);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // `.foot .mark{margin-left:auto}` — pushed to the
                            // right of the SAME row the chips are on, not a
                            // line of its own beneath them.
                            Text {
                                renderType: Theme.textCrisp
                                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                text: qsTr("NYXUS  ·  SUXYN EDITION")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.letterSpacing: Theme.trackMicro
                            }
                        }
                    }
            }

            // ── the SYSTEM panel (TRK-3364) ──────────────────────────────
            // The 08-28 mockup's right column: the machine at a glance and
            // the quick tiles, IN Daily. Nothing here is new instrument —
            // `SystemMeters` and `QuickToggles` are the same components
            // Classic's at-a-glance panel already renders, so Daily and
            // Classic cannot drift apart, and the meters are the same
            // MeterRow the SYSTEM desktop widget language uses.
            // TRK-3370 — side column card onto the widgets' stack.
            // TRK-4145 — this read `visible: !Theme.lookMagma`, and so did
            // Classic's copy at the other site, and `swellWidth` dropped 1040
            // back to 760 to match. Nothing recorded why. Every other decision
            // in this file carries its reason, so the absence is the tell: it
            // was a hold placed while the ember palette was still landing and
            // never lifted. The cost was that MAGMA was not a reskin of ICE,
            // it was a smaller build -- switching looks silently took away the
            // machine snapshot and the four quick toggles, and the Start menu
            // shrank 280 px doing it. That is the owner's "the layers didnt
            // change everything like it should have", found in the one place
            // a palette switch was never supposed to reach: the feature set.
            // Turned on and photographed under MAGMA before trusting it -- the
            // meters take the ember ramp, the toggles take it, nothing clips.
            // Looks are looks. They do not get to remove functionality.
            GlassChip {
                visible: true
                Layout.fillHeight: true
                Layout.preferredWidth: 264
                edging: 0.85

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s5
                    spacing: Theme.s4

                    // GRAMMAR 9 rule 5 (2026-11-28): the machine meters moved OUT to the widget
                    // column, where the SYSTEM widget already shows the same figures - this panel
                    // duplicated it exactly. Nothing was removed; the function lives on in the
                    // widget column, which is the point of rule 5. Recents and Quick Folders take
                    // the space, so the DAILY style finally has them (they were Classic-only, and
                    // Daily is the style actually in use).
                    Text {
                        renderType: Theme.textCrisp
                        visible: root.recentFiles.length > 0
                        text: qsTr("RECENT")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.recentFiles.length > 0
                        spacing: Theme.s2
                        Repeater {
                            model: Math.min(5, root.recentFiles.length)
                            delegate: Rectangle {
                                id: row
                                required property int index
                                readonly property var item: root.recentFiles[row.index]
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: Theme.r1
                                color: hov.hovered ? Theme.elevated : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s4
                                    NyxIcon {
                                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                                        name: root.fileGlyph(row.item ? row.item.name : "")
                                        size: 16
                                        color: hov.hovered ? Theme.text : Theme.textMuted
                                        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: row.item ? row.item.name : ""
                                        color: hov.hovered ? Theme.text : Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                    }
                                }
                                HoverHandler { id: hov }
                                TapHandler { onTapped: { if (row.item) root.openPath(row.item.path); Bus.launcherOpen = false; } }
                            }
                        }
                    }

                    Rail {
                        Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9
                        visible: root.recentFiles.length > 0 && root.places.length > 0
                    }

                    Text {
                        renderType: Theme.textCrisp
                        visible: root.places.length > 0
                        text: qsTr("FOLDERS")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.places.length > 0
                        spacing: Theme.s2
                        Repeater {
                            model: root.places
                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: Theme.r1
                                color: hov.hovered ? Theme.elevated : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s4
                                    NyxIcon {
                                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                                        name: root.placeGlyph(row.modelData.name)
                                        size: 16
                                        color: hov.hovered ? Theme.text : Theme.textMuted
                                        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: row.modelData.name
                                        color: hov.hovered ? Theme.text : Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                    }
                                }
                                HoverHandler { id: hov }
                                TapHandler { onTapped: { root.openPath(row.modelData.path); Bus.launcherOpen = false; } }
                            }
                        }
                    }

                    Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("QUICK")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }

                    QuickToggles {}

                    Item { Layout.fillHeight: true }
                }
            }
        }

        // ══ CLASSIC · the Atrium (launcherStyle "classic") ═══════════════
        ColumnLayout {
            visible: !root.daily
            anchors.fill: parent
            // TRK-2910: the ONE frame — s6 vertical, s7 horizontal — the same
            // one Daily, the settings hub and every SetPage heading use. This
            // was s9 (32) at the sides against Daily's s6 in the same card and
            // s7 top and bottom: **1040 − 64 = 976 of content, now 1040 − 40 =
            // 1000 (+24), and 760 − 40 = 720 tall, now 728 (+8)**. The +24
            // lands in the app column below, which now fills.
            anchors.leftMargin: Theme.s7
            anchors.rightMargin: Theme.s7
            anchors.topMargin: Theme.s6
            anchors.bottomMargin: Theme.s6
            spacing: Theme.s6

            // ══ the Masthead ═════════════════════════════════════════════
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5

                // The identity tile is a BUTTON: it opens your account, the
                // way clicking your face does on Windows/macOS. Photo, display
                // name and administrator status all live one click away in
                // QML Settings ▸ Account (pending page until that subject
                // is ported). Never PATH `nyxus-settings`.
                GlassChip {
                    id: idTile
                    Layout.preferredHeight: 56
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: idTileRow.implicitWidth + Theme.s5 * 2
                    focusLevel: idTileHover.hovered ? 0.45 : 0
                    edging: 0.70

                    RowLayout {
                        id: idTileRow
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s6
                        spacing: Theme.s5

                        Item {
                            Layout.preferredWidth: 44; Layout.preferredHeight: 44
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.teal
                                // A ring on hover so the round photo reads as
                                // the clickable thing it is.
                                border.width: idTileHover.hovered ? 2 : 1
                                border.color: idTileHover.hovered
                                              ? root.iceInteractive
                                              : root.iceHairline
                                Behavior on border.width { NumberAnimation { duration: Theme.durQuick } }

                                // Fallback: the initial on glass, shown
                                // until a real ~/.face loads (and if the user
                                // never sets one).
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.centerIn: parent
                                    visible: facePic.status !== Image.Ready
                                    text: (root.userName.length > 0 ? root.userName.charAt(0) : "n").toUpperCase()
                                    color: Theme.text
                                    font.family: Theme.fUiTitle
                                    font.pixelSize: Theme.tTitle
                                    font.weight: Font.DemiBold
                                }
                            }
                            // The real account photo, cropped to fill and
                            // masked to the circle. cache:false so a picture
                            // changed in Settings shows next open, not stale.
                            Image {
                                id: facePic
                                anchors.fill: parent
                                // WIP-640(d): only when it is really there —
                                // see Sys.qml § the account picture.
                                source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                                sourceSize.width: 88; sourceSize.height: 88
                                fillMode: Image.PreserveAspectCrop
                                cache: false
                                visible: false      // drawn masked below
                            }
                            MultiEffect {
                                anchors.fill: facePic
                                source: facePic
                                visible: facePic.status === Image.Ready
                                maskEnabled: true
                                maskSource: faceMask
                            }
                            Item {
                                id: faceMask
                                anchors.fill: parent
                                layer.enabled: true
                                visible: false
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: "black"
                                }
                            }
                        }
                        ColumnLayout {
                            spacing: 2
                            Text {
                                renderType: Theme.textCrisp
                                text: root.userName
                                color: Theme.text
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.Light
                                font.letterSpacing: Theme.trackTitle
                            }
                            RowLayout {
                                spacing: Theme.s3
                                Rectangle {
                                    Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3
                                    color: Sys.wifiOn ? Theme.ok : Theme.textDim
                                    Layout.alignment: Qt.AlignVCenter
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: Sys.wifiName.toUpperCase()
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.letterSpacing: Theme.trackMicro
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 190
                                }
                                // Uptime is the one number that says "this
                                // machine has been up and fine", which is
                                // exactly what a status strip is for. Empty
                                // until the first vitals sample lands rather
                                // than showing a made-up zero.
                                Text {
                                    renderType: Theme.textCrisp
                                    visible: Sys.uptimeText.length > 0
                                    text: "·  UP " + Sys.uptimeText.toUpperCase()
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.letterSpacing: Theme.trackMicro
                                }
                            }
                        }
                    }
                    HoverHandler {
                        id: idTileHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: root.openQmlSettings("account")
                    }
                }
                Item { Layout.fillWidth: true }

                // Lock, then power. Two things you reach for by mouse and
                // should never have to hunt for.
                Repeater {
                    model: [
                        { glyph: "\uf023", act: "lock",  label: qsTr("Lock")  },
                        { glyph: "\uf011", act: "power", label: qsTr("Power") }
                    ]
                    delegate: GlassChip {
                        id: idBtn
                        required property var modelData
                        Layout.preferredWidth: 74; Layout.preferredHeight: 52
                        focusLevel: idBtnTap.pressed ? 0.70 : (idBtnHover.hovered ? 1.0 : 0.0)
                        edging: 0.70

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2
                            Text {
                                renderType: Theme.textCrisp
                                Layout.alignment: Qt.AlignHCenter
                                text: idBtn.modelData.glyph
                                font.family: Theme.fIcon
                                font.pixelSize: Theme.tBody
                                color: idBtnHover.hovered || idBtnTap.pressed
                                       ? (idBtn.modelData.act === "power" ? root.magmaInteractive : root.iceInteractive)
                                       : Theme.textMuted
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.alignment: Qt.AlignHCenter
                                text: idBtn.modelData.label
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                                color: idBtnHover.hovered ? Theme.text : Theme.textDim
                            }
                        }
                        HoverHandler { id: idBtnHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: idBtnTap
                            onTapped: {
                                if (idBtn.modelData.act === "power") {
                                    Bus.togglePower();
                                } else {
                                    // Same route as Super+L and the power
                                    // menu: loginctl → hypridle → lock-guard
                                    // → Lock.qml (Earth). Bare hyprlock is
                                    // the old screen.
                                    Quickshell.execDetached(["loginctl", "lock-session"]);
                                    Bus.launcherOpen = false;
                                }
                            }
                        }
                    }
                }
            }

            // ══ search ═══════════════════════════════════════════════════
            GlassChip {
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                focusLevel: search.activeFocus ? 1.0 : 0.0
                edging: 0.70

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s6
                    anchors.rightMargin: Theme.s6
                    spacing: Theme.s5

                    Text {
                        renderType: Theme.textCrisp
                        text: "\uf002"
                        font.family: Theme.fIcon
                        Layout.alignment: Qt.AlignVCenter
                        color: search.activeFocus ? root.iceInteractive : Theme.textMuted
                        font.pixelSize: Theme.tBody
                    }
                    TextInput {
                        id: search
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        selectionColor: Theme.soften(root.iceInteractive, 0.45)
                        clip: true
                        onTextChanged: root.query = text
                        onAccepted: root.acceptSearch()
                        // The menu is opened by pointer or Super, so nothing
                        // else claims the keyboard — take it, or the first
                        // keystroke goes nowhere. Conditional since WIP-199:
                        // two fields with `focus: true` in one scope would
                        // race, and Daily's field must win when Daily shows.
                        focus: !root.daily
                        cursorDelegate: Rectangle {
                            width: 2
                            color: root.iceInteractive
                            SequentialAnimation on opacity {
                                running: search.activeFocus
                                loops: Animation.Infinite
                                NumberAnimation { to: 0; duration: Theme.durBase }
                                NumberAnimation { to: 1; duration: Theme.durBase }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Search applications, files and settings…")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            visible: search.text.length === 0
                        }
                    }
                    // Was a decorative sliders glyph that did nothing. It is
                    // the count of what you are looking at now, which is the
                    // one fact a search field can honestly volunteer.
                    Text {
                        renderType: Theme.textCrisp
                        text: root.searchCountLabel
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                    }
                }
            }

            // ══ body · apps on the left, the machine on the right ════════
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s8

                // ── left: pinned, chips, grid ────────────────────────────
                ColumnLayout {
                    Layout.fillHeight: true
                    // TRK-2910. NEITHER column filled: 668 + s8 (24) + 284 =
                    // 976, which was exactly the old inner width, so the row
                    // happened to be full — and any change to the frame, or a
                    // screen where `swellWidth` clamps to `availW`, left the
                    // slack sitting dead at the right edge (a RowLayout hands
                    // spare width only to items that ask for it, and nothing
                    // here did). The app column asks now, so it absorbs the
                    // frame's +24 → **668 → 692** at 1040, and it is what
                    // gives way instead of the vitals pane when the card is
                    // clamped narrower than 1040.
                    Layout.fillWidth: true
                    Layout.preferredWidth: 668
                    spacing: Theme.s5

                    // ── PINNED · the tier the page was missing ───────────
                    // Six big tiles. Hidden entirely while searching, because
                    // during a search the only thing on the page that matters
                    // is the result list, and a fixed row above it is noise
                    // between you and what you asked for.
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("PINNED")
                        visible: !root.searching
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !root.searching
                        spacing: Theme.s4

                        Repeater {
                            model: root.pinnedApps
                            delegate: Item {
                                id: hero
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredHeight: 92

                                // Light under the tile, not a shadow behind
                                // it (§4.3). This is the Pool doing on a page
                                // exactly what it does under a dock icon.
                                Pool {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width
                                    height: 30
                                    tone: root.icePrimary
                                    focusRatio: 0.5
                                    strength: heroHover.hovered ? 0.85 : 0
                                }

                                GlassChip {
                                    anchors.fill: parent
                                    anchors.bottomMargin: 6
                                    focusLevel: heroHover.hovered ? 1.0 : 0.22
                                    edging: 0.85

                                    transform: Translate {
                                        y: heroHover.hovered ? -3 : 0
                                        Behavior on y {
                                            NumberAnimation {
                                                duration: Theme.durQuick
                                                easing.type: Easing.Bezier
                                                easing.bezierCurve: Theme.curveRise
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: Theme.s3

                                        Item {
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.preferredWidth: 40
                                            Layout.preferredHeight: 40
                                            CrystalGem {
                                                id: heroIcon
                                                anchors.fill: parent
                                                hot: heroHover.hovered
                                                iconName: hero.modelData.icon
                                            }
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.maximumWidth: hero.width - Theme.s5
                                            text: hero.modelData.name
                                            color: heroHover.hovered ? Theme.text : Theme.textMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            font.weight: Font.Medium
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideRight
                                            clip: true
                                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                        }
                                    }

                                    HoverHandler { id: heroHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: root.launch(hero.modelData.exec) }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: function (eventPoint) {
                                            root.openAppContext(hero, hero.modelData, eventPoint.position);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rail {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s2
                        visible: !root.searching
                        tone: 0.3
                        strength: 0.22
                        waist: 0.9
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s3

                        Repeater {
                            model: root.categories
                            delegate: Rectangle {
                                id: chip
                                required property var modelData
                                readonly property bool on: root.activeCat === chip.modelData.key
                                                           && !root.searching
                                implicitWidth: chipText.implicitWidth + Theme.s7
                                implicitHeight: 26
                                radius: Theme.rFull
                                // 2026-08-09: the active chip goes SOLID rose
                                // (THE RATION — a control in its taken state is
                                // chrome, not glass). The washed sweep2 pill
                                // read as "nothing changed" on hardware.
                                color: chip.on ? Theme.soften(root.icePrimary, 0.28)
                                     : (chipHover.hovered ? Theme.elevated : "transparent")
                                border.width: 1
                                border.color: chip.on ? root.icePrimary
                                                      : Theme.soften(Theme.text, 0.09)
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }

                                Text {
                                    renderType: Theme.textCrisp
                                    id: chipText
                                    anchors.centerIn: parent
                                    text: chip.modelData.label
                                    color: chip.on ? Theme.text : Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    font.weight: Font.Medium
                                    font.letterSpacing: Theme.trackMicro
                                }
                                HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        root.activeCat = chip.modelData.key;
                                        root.query = "";
                                        search.text = "";
                                    }
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("All apps  ›")
                            color: root.iceInteractive
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            TapHandler {
                                cursorShape: Qt.PointingHandCursor
                                onTapped: {
                                    root.activeCat = "all";
                                    root.query = "";
                                    search.text = "";
                                }
                            }
                        }
                    }

                    // ── the grid ─────────────────────────────────────────
                    // One plate per app, icon drawn like the dock: the real
                    // theme artwork at Theme.dockIcon, rasterised at the
                    // drawn size, with the packaged Reflection under it.
                    // Sweep colorization is gone — that made Start a second
                    // icon family next to the bar.
                    Flickable {
                        ScrollRail { flick: gridScroll }   // WIP-332
                        id: gridScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: grid.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        // Tells you there is more below without a scrollbar,
                        // and stops the last visible row being sliced in half
                        // by the clip — which is what the panel did before
                        // and which reads as a rendering fault rather than as
                        // "scroll for more". Fixed to the viewport, not the
                        // content, so it stays at the bottom edge while you
                        // scroll, and it goes away once you reach the end.
                        Rectangle {
                            y: gridScroll.contentY + gridScroll.height - height
                            width: gridScroll.width
                            height: 54
                            z: 5
                            visible: gridScroll.contentHeight > gridScroll.height + 4
                            opacity: Math.min(1, Math.max(0,
                                (gridScroll.contentHeight - gridScroll.height - gridScroll.contentY) / 40))
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Theme.shelfNone }
                                GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
                            }
                        }

                        GridLayout {
                            id: grid
                            width: parent.width - Theme.s6
                            columns: 7
                            rowSpacing: Theme.s5
                            columnSpacing: Theme.s2

                            Repeater {
                                model: root.filteredApps

                                delegate: Item {
                                    id: tile
                                    required property var modelData
                                    required property int index
                                    Layout.alignment: Qt.AlignHCenter
                                    // 92, not 96: the label is the widest
                                    // thing in a cell, so it — not the 56 px
                                    // plate — sets the column width, and
                                    // seven columns have to fit 668 px.
                                    Layout.preferredWidth: 92
                                    Layout.preferredHeight: (tile.modelData.kind === "settings"
                                                          || tile.modelData.kind === "file") ? 100 : 86

                                    Pool {
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width
                                        height: 22
                                        tone: root.icePrimary
                                        focusRatio: 0.6
                                        strength: appHover.hovered ? 0.7 : 0
                                    }

                                    Item {
                                        id: plate
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: appHover.hovered ? -2 : 0
                                        width: 56
                                        height: 56
                                        property real lookX: 0
                                        property real lookY: 0
                                        Behavior on y {
                                            NumberAnimation {
                                                duration: Theme.durQuick
                                                easing.type: Easing.Bezier
                                                easing.bezierCurve: Theme.curveRise
                                            }
                                        }
                                        HoverHandler {
                                            onPointChanged: {
                                                if (!hovered || plate.width < 1)
                                                    return;
                                                plate.lookX = (point.position.x / plate.width) * 2 - 1;
                                                plate.lookY = (point.position.y / plate.height) * 2 - 1;
                                            }
                                            onHoveredChanged: {
                                                if (!hovered) {
                                                    plate.lookX = 0;
                                                    plate.lookY = 0;
                                                }
                                            }
                                        }
                                        CrystalGem {
                                            anchors.fill: parent
                                            hot: appHover.hovered
                                            on: appHover.hovered
                                            tint: root.iceHairline
                                            lookX: plate.lookX
                                            lookY: plate.lookY
                                            iconName: tile.modelData.icon
                                        }
                                    }

                                    Text {
                                        renderType: Theme.textCrisp
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: plate.bottom
                                        anchors.topMargin: Theme.s3
                                        width: parent.width - Theme.s2
                                        text: tile.modelData.name
                                        color: appHover.hovered ? Theme.text : Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        clip: true
                                        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        visible: tile.modelData.kind === "settings"
                                              || tile.modelData.kind === "file"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: plate.bottom
                                        anchors.topMargin: Theme.s3 + Theme.tCaption + 2
                                        text: tile.modelData.kind === "settings" ? qsTr("PAGE")
                                            : tile.modelData.kind === "file" ? "FILE" : ""
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        font.letterSpacing: Theme.trackMicro
                                    }

                                    HoverHandler { id: appHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        acceptedButtons: Qt.LeftButton
                                        onTapped: root.launch(tile.modelData.exec)
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: function (eventPoint) {
                                            if (tile.modelData.kind === "file")
                                                root.openFileContext(tile,
                                                                     root.filePathFromExec(tile.modelData.exec),
                                                                     eventPoint.position,
                                                                     tile.modelData.name);
                                            else
                                                root.openAppContext(tile, tile.modelData, eventPoint.position);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Search that finds nothing has to say so. Without this
                    // the grid simply emptied and the page looked broken.
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        Layout.bottomMargin: Theme.s6
                        visible: root.searching && root.filteredApps.length === 0
                        text: "Nothing matches “" + root.query.trim() + "”.  Press Enter to search everything installed."
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                    }
                }

                // ── right: the machine, at a glance ──────────────────────
                // TRK-3370 — side column card onto the widgets' stack.
                // TRK-4145 — was `visible: !Theme.lookMagma` here too. Same
                // lift as Daily's; see the long note at that site.
                SetSlab {
                    visible: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 284
                    level: 1
                    cornerRadius: Theme.r2

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        spacing: Theme.s5

                        // The clock, big, because it is the thing you look
                        // at most and the panel has the room.
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                renderType: Theme.textCrisp
                                // ⚠ WAS the bare literal `"h:mm"`, which does
                                // not honour the 12/24-hour setting AT ALL and
                                // is not even 12-hour: Qt's `h` means 0-23
                                // unless an AM/PM marker shares the string, so
                                // this drew "13:47" all afternoon on a machine
                                // set to 12-hour. TRK-3728 removed nine copies
                                // of this mistake; this call site was missed
                                // because it hardcoded the format instead of
                                // branching on the pref, so a search for the
                                // branch did not find it.
                                text: Qt.formatDateTime(clock.date, Prefs.timeFmt)
                                color: Theme.text
                                // The build's one time face — same change and
                                // same reasoning as the Daily masthead clock.
                                font.family: Theme.fTech
                                font.pixelSize: Theme.tDisplay
                                font.weight: Theme.wLabel
                                font.letterSpacing: Theme.trackTech
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: Qt.formatDateTime(clock.date, "dddd d MMMM").toUpperCase()
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                        }

                        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("THIS MACHINE")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }

                        SystemMeters { compact: false }

                        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("QUICK")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }

                        // Same TogglePill as the flyout. Quiet is gone.
                        QuickToggles {}

                        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

                        // ── places ───────────────────────────────────────
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("PLACES")
                            visible: root.places.length > 0
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            visible: root.places.length > 0
                            columns: 2
                            rowSpacing: Theme.s2
                            columnSpacing: Theme.s3

                            Repeater {
                                model: root.places
                                delegate: Rectangle {
                                    id: place
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 32
                                    radius: Theme.r1
                                    color: placeHover.hovered ? Theme.elevated : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s4
                                        anchors.rightMargin: Theme.s3
                                        spacing: Theme.s4
                                        NyxIcon {
                                            // 9d SMALL tier: glyph only, no ring, no disc
                                            Layout.preferredWidth: 16; Layout.preferredHeight: 16
                                            name: root.placeGlyph(place.modelData.name)
                                            size: 16
                                            color: placeHover.hovered ? Theme.text : Theme.textMuted
                                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: place.modelData.name
                                            color: placeHover.hovered ? Theme.text : Theme.textMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            elide: Text.ElideRight
                                            clip: true
                                        }
                                    }
                                    HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: root.openPath(place.modelData.path) }
                                }
                            }
                        }

                        Rail {
                            Layout.fillWidth: true
                            visible: root.places.length > 0
                            tone: 0.85; strength: 0.20; waist: 0.9
                        }

                        // ── recents ──────────────────────────────────────
                        // Still honest: on a machine with no XDG recents
                        // this says so in one quiet line instead of hiding
                        // and leaving a hole, which is what the old panel
                        // did — and the hole was most of what "bla" meant.
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("RECENT")
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                renderType: Theme.textCrisp
                                visible: root.recentFiles.length > 0
                                text: qsTr("More  ›")
                                color: root.iceInteractive
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                TapHandler {
                                    cursorShape: Qt.PointingHandCursor
                                    onTapped: root.launch("nyxus-files")
                                }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: root.recentFiles.length === 0
                            wrapMode: Text.WordWrap
                            text: qsTr("Nothing opened yet. Files you work on will show up here.")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                        Repeater {
                            model: root.recentFiles
                            delegate: Rectangle {
                                id: rec
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: Theme.r1
                                color: recHover.hovered ? Theme.elevated : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s4
                                    spacing: Theme.s5
                                    CrystalGem {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: 28
                                        hot: recHover.hovered
                                        iconName: root.iconFor(rec.modelData.name)
                                    }
                                    ColumnLayout {
                                        spacing: 0
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: rec.modelData.name; color: Theme.text
                                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                            elide: Text.ElideRight; clip: true; Layout.fillWidth: true
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: rec.modelData.sub; color: Theme.textDim
                                            font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                            elide: Text.ElideRight; clip: true; Layout.fillWidth: true
                                        }
                                    }
                                }
                                HoverHandler { id: recHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: root.openPath(rec.modelData.path) }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // The build stamp. HANDOFF § Branding: the desktop
                        // says NYXUS; "Suxyn" is the edition name and lives
                        // in About and the build stamp only. This is one of
                        // those two places.
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("NYXUS  ·  SUXYN EDITION")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.letterSpacing: Theme.trackMicro
                        }
                    }
                }
            }
        }
    }

    // Hovered rail NAME. Same motion as the dock caption: pop in in
    // front of the stone, drift up, fade. Sibling of the card so
    // card.clip cannot bury it behind the gem.
    Text {
        renderType: Theme.textCrisp
        id: gemCap
        z: 20
        property string owner: ""
        property real anchorX: 0
        property real baseY: 0
        property real lift: 0

        function hold(t, x, key, startY) {
            text = t;
            anchorX = x;
            owner = key;
            baseY = startY;
            fly.stop();
            opacity = 0;
            lift = 0;
            // TRK-4210 · SetPageAccess promised the nameplate would hold
            // still under Reduce motion, but this animation used literal
            // durations and never read the setting. Show the label in place;
            // the tactile hover state on the gem remains the state cue.
            if (Prefs.reducedMotion) {
                opacity = 1;
                lift = 0;
            } else {
                fly.restart();
            }
        }
        function release() {
            owner = "";
            if (Prefs.reducedMotion) {
                fly.stop();
                opacity = 0;
                lift = 0;
            }
        }

        x: Math.max(Theme.s7, Math.min(root.width - width - Theme.s7, anchorX - width / 2))
        y: gemCap.baseY - gemCap.lift - height
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        font.weight: Font.DemiBold
        font.letterSpacing: Theme.trackMicro * 0.5
        color: Theme.text
        opacity: 0
        visible: root.contentShown && (fly.running || opacity > 0.01)
        elide: Text.ElideRight
        width: Math.min(implicitWidth, 180)
        style: Text.Outline
        styleColor: Theme.soften(Theme.void_, 0.78)

        SequentialAnimation {
            id: fly
            NumberAnimation {
                target: gemCap
                property: "opacity"
                from: 0
                to: 1
                duration: 110
            }
            ParallelAnimation {
                NumberAnimation {
                    target: gemCap
                    property: "lift"
                    from: 0
                    to: 36
                    duration: 1600
                    easing.type: Easing.OutCubic
                }
                SequentialAnimation {
                    PauseAnimation { duration: 280 }
                    NumberAnimation {
                        target: gemCap
                        property: "opacity"
                        to: 0
                        duration: 1320
                        easing.type: Easing.InQuad
                    }
                }
            }
        }
    }
}
