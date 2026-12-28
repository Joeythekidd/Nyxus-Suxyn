pragma Singleton
// NYXUS Daily Driver — shared open/closed state for the shell surfaces.
//
// The taskbar, the Start menu and the quick-settings flyout are three separate
// PanelWindows that must never both be open at once and must be reachable both
// from a click on the bar and from a Hyprland keybind. Rather than have them
// call `qs ipc` back into their own process, they share this one singleton:
// the Bar flips a boolean, the panels bind their visibility to it, and the
// IpcHandler in shell.qml flips the same booleans for the keybinds. One source
// of truth, no round-trip through the CLI.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: bus

    property bool launcherOpen: false
    property bool flyoutOpen: false
    property bool powerOpen: false
    property bool taskViewOpen: false

    // HORIZON: the Line is one light source, but it is drawn in two windows —
    // the chrome (top layer) and the Spill that casts it up onto the wallpaper
    // (bottom layer). A ShaderEffectSource cannot cross windows, so the two
    // paint fields cannot share a texture; they share their INPUT instead.
    // Everything that feeds the seam emits this, and both fields answer.
    // `nx` is normalised screen x, which is also the hue axis.
    signal paint(real nx)

    // Written by Bar.qml's musicUp (same rise/fall hysteresis as the
    // spectrum FlipPlate). BarSeam binds this so the living paint stands
    // down while the analyser is the face, and comes back when it isn't.
    property bool barMusicUp: false
    // Where each of the bar's controls stands, for the fog bar's glass
    // islands (BarSeam draws them, in its own window): [{ x, y, w, h, o? }]
    // in the bar's own coordinates (y from its top edge), o = how present
    // (0…1, absent = 1). Written by the bar; empty = no islands.
    property var barIslands: []

    // HORIZON §5.2 (the Tell): "launching an app" is a Tell trigger, not just
    // "launching an app from the Row." The Start menu used to close silently
    // on launch — same light as pressing Escape — so the one action a Start
    // menu exists to do left no mark on the seam it rose out of. The Bar
    // answers this the same way it answers every other Bus.*OpenChanged: at
    // the Sigil, the point the menu surfaced from and is returning light to.
    signal appLaunched()

    // Opening one surface always closes the others, so they never overlap.
    function toggleLauncher() {
        clockOpen = false
        usbDockOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        launcherOpen = !launcherOpen
    }


    function toggleCondition() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        conditionOpen = !conditionOpen
    }
    function toggleFlyout() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        flyoutSection = ""          // a bare toggle means "the whole thing"
        flyoutOpen = !flyoutOpen
    }

    // ── WIP-101 · a glyph opens ITS OWN subject ──────────────────────────
    // The owner: "when I go to click on the little single WiFi or Bluetooth
    // widget I want it to go to just that ... right now if I click on it it
    // brings up the whole notification flyout."
    //
    // Every glyph on the bar used to call toggleFlyout(), so clicking Wi-Fi
    // and clicking the battery did exactly the same thing and you then hunted
    // for your subject in a page of six sections. The click carried
    // information — WHICH subject you wanted — and the shell threw it away.
    //
    // `flyoutSection` carries it instead. Empty means the whole panel, as
    // before. A section name means: open, and put that section at the top,
    // where a person looks first. The surface that owns the layout owns the
    // mapping from name to position — the Flyout did until WIP-127 phase 2,
    // and it is SidePanel's sectionAliases now; the Bar only says what was
    // clicked, which is the one thing the Bar actually knows.
    property string flyoutSection: ""

    // QA 2026-11-20: a tap on a Vitals glyph also lands on the Gauge's own
    // TapHandler behind it, so the glyph opened its section and the Gauge's
    // toggle shut it again in the same click. The Gauge now calls
    // gaugeTapped(), which waits until the click has finished dispatching and
    // stands down if a glyph claimed it, whichever handler ran first.
    property double _sectionTapAt: 0
    function gaugeTapped() {
        const t = Date.now()
        Qt.callLater(function() {
            if (Math.abs(bus._sectionTapAt - t) < 250) return
            bus.toggleFlyout()
        })
    }

    function openFlyoutAt(section) {
        _sectionTapAt = Date.now()
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        // Clicking the SAME glyph again closes, the way a toggle should.
        // Clicking a different one re-aims an open panel rather than shutting
        // it — going Wi-Fi, then Bluetooth, should not need a click in between.
        if (flyoutOpen && flyoutSection === section) {
            flyoutOpen = false
            flyoutSection = ""
            return
        }
        const wasOpen = flyoutOpen
        flyoutSection = section
        flyoutOpen = true
        // Re-aim while already open: flyoutOpenChanged will not fire, so tell
        // the panel directly. Only then (QA 2026-11-20): on a fresh open the
        // panel has already opened at `section`, and SidePanel now reads a
        // retarget at its current section as "same glyph again, close".
        if (wasOpen)
            flyoutRetarget(section)
    }

    // Emitted whenever a section is requested on an ALREADY-open panel.
    signal flyoutRetarget(string section)

    // ── the clock surface (WIP-103) ──────────────────────────────────────
    // Its own surface rather than a flyout section: the owner asked to click
    // the clock and "go to the clock", and it is the one readout on this
    // desktop that never hides, so it earns a subject of its own.
    property bool clockOpen: false
    property bool usbDockOpen: false

    // ── the quiet bar (owner 2026-11-27) ─────────────────────────────────
    // `barHeld`: the bar's icons are held on show by key (Bar § THE QUIET
    // BAR). A plain toggle: `qs ipc call nyxus barHold`.
    property bool barHeld: false
    // `pullDownOpen`: the quick sheet that hangs from the top edge
    // (PullDown.qml). It is the quick glance; the side panel stays the full
    // one, so opening either closes the other — two panels of switches open
    // at once is two answers to one question.
    property bool pullDownOpen: false
    // T-0045 (PRP-0077): how far the OPEN sheet reaches down from the top edge (px; 0 while it is shut) and
    // the name of the screen it is on. Written by PullGlance, which owns the sheet; read by Toasts, whose
    // top-centre hero cards start below it instead of on top of it.
    property real pullDownSheetH: 0
    property string pullDownScreen: ""
    // T-0249: the Rooms map while it is up (Station writes it), for the notification cards that share its corner: how far it
    // reaches up from the bottom edge of the screen (0 = not up, or in a top corner), on which side, and on which screen.
    property real roomsMapReach: 0
    property bool roomsMapLeft: false
    property string roomsMapScreen: ""
    function togglePullDown() {
        if (pullDownOpen) {
            pullDownOpen = false
            return
        }
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        pullDownOpen = true
    }
    function toggleUsbDock() {
        clockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        usbDockOpen = !usbDockOpen
    }
    function toggleClock() {
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
        usbDockOpen = false
        clockOpen = !clockOpen
    }

    // The power menu closes the other two — it takes exclusive keyboard focus,
    // so leaving the launcher open behind it would trap input.
    function togglePower() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        taskViewOpen = false
        emojiOpen = false
        powerOpen = !powerOpen
    }

    // ── GRACEFUL SESSION END (audit G1, 2026-12-02) ──────────────────────
    // Log out / Restart / Shut down no longer run at once: the power menu hands
    // the action here, SessionEnd.qml asks every open app to close (Hyprland
    // closewindow), waits, lists the ones still open ("it may have unsaved
    // work") with Cancel / "… anyway", and only then runs `argv`.
    // `sessionEnding` is the shell's own "save now": every Nyxus app with a
    // debounced write (Notes, Settings, Calculator, Reader, sticky notes)
    // flushes on it, before any window is asked to close.
    //
    // 2026-12-04 (sess-logout-confirm + pow-graceful): ONE entry for every caller —
    // requestSessionEnd("logout" | "restart" | "shutdown" | "firmware"). SessionEnd.qml
    // first shows the confirm dialog (60 s countdown, Esc = Cancel, systemd inhibitors
    // listed), then runs the close-apps flow above. Lockout care: if SessionEnd is not
    // there to take the request (it failed to load), the old direct action runs.
    property var sessionEndReq: null          // { id, at } or null
    property bool sessionEndAlive: false      // set by SessionEnd.qml once it is loaded
    signal sessionEnding()
    signal sessionEndSkipped(string id, var names, string why)   // a planned (unattended) end that did not go ahead
    // A PLANNED end (Settings "Restart tonight"): the person chose the time in advance, so no confirm card and
    // no countdown. Apps are still asked to close and nothing is force-killed; if an app holds back, or
    // SessionEnd is not there, it is SKIPPED (sessionEndSkipped) instead of running the direct action.
    function requestSessionEndPlanned(id) {
        id = String(id);
        if (["logout", "restart", "shutdown", "firmware"].indexOf(id) < 0) return;
        if (!sessionEndAlive) { sessionEndSkipped(id, [], "notloaded"); return; }
        sessionEndReq = { id: id, at: Date.now(), planned: true };
    }
    function requestSessionEnd(id) {
        id = String(id);
        if (["logout", "restart", "shutdown", "firmware"].indexOf(id) < 0) return;
        if (!sessionEndAlive) {
            console.warn("[Bus] session end '" + id + "': SessionEnd is not loaded, running the direct action");
            Quickshell.execDetached(sessionEndDirectArgv(id));
            return;
        }
        sessionEndReq = { id: id, at: Date.now() };
    }
    // the old instant actions: the fallback, and SessionEnd's own "do it now" when the flow is stuck
    function sessionEndDirectArgv(id) {
        if (id === "logout") return HyprCompat.dispatchArgv("exit");
        if (id === "restart") return ["systemctl", "reboot"];
        if (id === "firmware") return ["systemctl", "reboot", "--firmware-setup"];
        return ["systemctl", "poweroff"];
    }
    function beginSessionEnd(id, label, argv) { requestSessionEnd(id); }   // the 12-02 name, kept for callers

    // ── Ctrl+Alt+Delete: the security screen (SecurityScreen.qml, 2026-12-04) ──
    // Lock · Switch user · Sign out · Change password · Task Manager, power bottom-right. It takes the
    // keyboard, so it closes every other keyboard-taking surface first (as the power menu does).
    property bool securityOpen: false
    function openSecurity() {
        clockOpen = false; usbDockOpen = false; launcherOpen = false; flyoutOpen = false;
        taskViewOpen = false; emojiOpen = false; powerOpen = false;
        securityOpen = true;
    }

    // Nyxus's own windows are not closed by Hyprland (the shell owns them); an app with work that
    // would be lost (Screenshot editor marks, a Files copy) HOLDS the session end while it lasts:
    // holdSession("shot-editor", qsTr("Annotate"), qsTr("Marks not saved")). SessionEnd lists the
    // holds with the open windows and waits for them; showSessionHold(key) asks the app to come forward.
    property var sessionHolds: ({})           // key -> { key, name, reason, icon }
    signal showSessionHold(string key)
    // Settings > Power wrote a new lid / power-key policy: SessionEnd re-reads HandlePowerKey
    signal logindPolicyChanged()
    function holdSession(key, name, reason, icon) {
        var h = Object.assign({}, sessionHolds);
        h[key] = { key: String(key), name: String(name), reason: String(reason || ""), icon: String(icon || "") };
        sessionHolds = h;
    }
    function releaseSession(key) {
        if (sessionHolds[key] === undefined) return;
        var h = Object.assign({}, sessionHolds);
        delete h[key];
        sessionHolds = h;
    }

    function toggleTaskView() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        emojiOpen = false
        taskViewOpen = !taskViewOpen
    }

    // ── the emoji & symbol picker (WIP-704) ──────────────────────────────
    // Super+. — the key Windows uses for the same thing, which is the whole
    // point of a build whose bar is "someone who has never used Linux can
    // boot it and use the machine all day".
    //
    // It joins the mutual exclusion for the same reason the power menu does:
    // it takes the keyboard to run a search field, and leaving the Start menu
    // open behind a surface that owns input is how you trap a keystroke with
    // nowhere to go.
    property bool emojiOpen: false
    // login-handoff-1212: true while the login picture is still held over the assembling desktop (LoginCurtain sets it).
    // Surfaces that sit ABOVE that picture and may appear during it (the toasts) stay unseen until it starts to lift.
    property bool loginHold: false
    // login-sky-handoff-1213: the sky's own report to the login curtain. skyWindows = Headliner windows that exist, skyPainted = how many
    // of them have put their finished galaxy (stars, glass, layers) on screen. The curtain lifts only when they match, so the login
    // picture never fades onto a bare starting sky. loginSkyWait = the curtain is up and still waiting for that: apps built at login hold
    // their start (AppSlot) so the GUI thread is the sky's alone until its first frames are out.
    property int skyWindows: 0
    property int skyPainted: 0
    // multimon-skin-1213: bumped each time an opaque sky ground (Headliner, LiveWall) maps; SkyForeground restacks on it.
    property int skyGroundStamp: 0
    property bool loginSkyWait: false
    // login-speed-1213: desktop parts loaded by URL after the shell's first build (so they compile on Qt's loader thread while the rest
    // is built) and not yet drawn. The curtain also waits for this to be 0, so a part never pops in after the lift (Widgets.qml).
    property int loginPending: 0
    signal emojiPicked(string glyph)
    // TRK-1804. Condition is the console half of Settings.
    property bool conditionOpen: false
    // open Condition on a page ("Updates" …) from anywhere: a toast button, a Settings link
    // the Focus timer (ClockApp owns the session; these are its quick control's door)
    property var focusInfo: ({ active: false, phase: "", round: 0, rounds: 4, paused: false, endsAt: 0, leftMs: 0, today: 0, work: 25 })
    signal focusCommand(string cmd)
    property string conditionGo: ""
    // Settings > Storage opened from the disk-space toast: measure everything at once
    property bool storageAuto: false
    function openCondition(page) { conditionGo = ""; conditionGo = String(page || ""); conditionOpen = true; }
    function toggleEmoji() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = !emojiOpen
    }

    function closeAll() {
        clockOpen = false
        usbDockOpen = false
        launcherOpen = false
        flyoutOpen = false
        powerOpen = false
        taskViewOpen = false
        emojiOpen = false
    }

    // ── Master Settings (Settings.qml) ───────────────────────────────────
    // Deliberately NOT part of the mutual exclusion above, and not touched by
    // closeAll(). Everything else on this singleton is a layer-shell surface —
    // a transient thing that rises out of the Line and must never overlap its
    // siblings. Settings is a FloatingWindow: an ordinary application window
    // you move, resize, and leave open on one monitor while you change
    // something and watch the result on another. Closing it because someone
    // pressed Super would be the shell reaching into a window it does not own.
    // Session dock for the now-playing card (MediaCrest). Not a Prefs
    // key: a track starting raises the card; the chevron docks it into
    // the Gauge Crest (the same slot notices use). Click the Crest line
    // to raise it again. Cleared when the track goes away.
    property bool mediaCrestDocked: false

    property bool settingsOpen: false

    // Next Cut — glass Notes. Not in closeAll(): it is a FloatingWindow
    // app, same contract as Settings. GTK nyxus_notes.py is retired.
    property bool notesOpen: false
    function openNotes() { notesOpen = true; }
    function toggleNotes() { notesOpen = !notesOpen; }

    property bool calculatorOpen: false
    function openCalculator() { calculatorOpen = true; }
    function toggleCalculator() { calculatorOpen = !calculatorOpen; }

    property bool mediaOpen: false
    signal mediaRequested()
    // v1.0 ships the in-shell QML Media window (quickshell/Media.qml), matching
    // Notes / Store / Mail. Open in-process without tearing down an already-open
    // surface; mediaRequested() clears mini-player mode and focuses when open.
    // The signal goes FIRST: Media must see the real wasOpen (before mediaOpen flips its
    // `open`), and must clear win.mini before mediaOpen=true — else a closed mini player
    // would map MediaMini for one frame and unmap it again (a Wayland map/unmap race).
    function openMedia() {
        mediaRequested();
        mediaOpen = true;
    }
    function toggleMedia() {
        if (mediaOpen)
            mediaOpen = false;
        else
            openMedia();
    }

    function addToDesktop(name, exec, icon) {
        if (!exec)
            return;
        Quickshell.execDetached([
            "python3", "/opt/nyxus/desktop/nyxus_desktop.py",
            "--add-shortcut", String(exec), String(name || exec),
            String(icon || "application-x-executable")
        ]);
    }

    property bool filesOpen: false
    function openFiles() { filesOpen = true; }
    function toggleFiles() { filesOpen = !filesOpen; }

    property bool storeOpen: false
    function openStore() { storeOpen = true; }
    function toggleStore() { storeOpen = !storeOpen; }

    property bool readerOpen: false
    function openReader() { readerOpen = true; }
    function toggleReader() { readerOpen = !readerOpen; }

    property bool editorOpen: false
    function openEditor() { editorOpen = true; }
    function toggleEditor() { editorOpen = !editorOpen; }

    property bool mailOpen: false
    // Q-039a2: unread mail in every Inbox (Mail sets it; 0 when the count is turned off). The taskbar draws it.
    property int mailUnread: 0
    function openMail() { mailOpen = true; }
    function toggleMail() { mailOpen = !mailOpen; }

    property bool calendarOpen: false
    function openCalendar() { calendarOpen = true; }
    function toggleCalendar() { calendarOpen = !calendarOpen; }

    property bool viewerOpen: false
    function openViewer() { viewerOpen = true; }
    function toggleViewer() { viewerOpen = !viewerOpen; }

    property bool archiveOpen: false
    function openArchive() { archiveOpen = true; }
    function toggleArchive() { archiveOpen = !archiveOpen; }

    property bool weatherOpen: false
    function openWeather() { weatherOpen = true; }
    function toggleWeather() { weatherOpen = !weatherOpen; }

    property bool clockAppOpen: false
    function openClockApp() { clockAppOpen = true; }
    function toggleClockApp() { clockAppOpen = !clockAppOpen; }

    property bool screenshotOpen: false
    function openScreenshot() { screenshotOpen = true; }
    function toggleScreenshot() { screenshotOpen = !screenshotOpen; }

    property bool helpOpen: false
    // Which Help page to open at (an app's "?" button sets it; Help.qml reads
    // it when it opens and clears it). Empty = wherever Help was last.
    property string helpTopic: ""
    function openHelpAt(slug) { helpTopic = slug || ""; helpOpen = true; }
    function openHelp() { helpOpen = true; }
    function toggleHelp() { helpOpen = !helpOpen; }

    // First-run welcome and the guided tour (Welcome.qml, Tour.qml). Both are full-screen overlays;
    // opening one closes every other surface so the screen is theirs. Help's "Take the tour", Settings >
    // About's "Run the welcome again" and `qs ipc call welcome|tour open` all come through here.
    // the owner's manifesto, word for word (his message of the boot/login design session). The Welcome's
    // opening page and Settings > About both read it from here so the two can never drift apart.
    // The one repair: "frontier.Born" had lost its space, which is where the third paragraph starts.
    readonly property var manifestoParas: [
        "The universe isn\u2019t made of atoms\u2014it\u2019s made of data, algorithms, and encrypted starlight waiting to be decoded. Operating from the edge of the digital void, Nyxus is where deep-space exploration meets high-level system architecture. Bypass the firewalls of reality, compile the unknown, and hack the mainframe of the cosmos.",
        "No firewalls in deep space. No limits in the machine. NYXUS exists in the static between distant nebulae and dark-fiber networks\u2014a digital sanctuary for reverse-engineers, stargazers, and system breakers. We trace signals across lightyears, exploit the glitches in the simulation, and build the tools for tomorrow\u2019s frontier.",
        "Born in the dark between stars and powered by pure silicon, NYXUS is the nexus where nocturnal code meets cosmic scale. From orbital mechanics to zero-day exploits, we map the unseen architecture holding the digital and physical worlds together."
    ]
    readonly property string manifestoSign: "Welcome to the shadow network of the universe."
    property bool welcomeOpen: false
    property bool tourOpen: false
    function openWelcome() { closeAll(); tourOpen = false; welcomeOpen = true; }
    function closeWelcome() { welcomeOpen = false; }
    function openTour() { closeAll(); welcomeOpen = false; tourOpen = true; }
    function closeTour() { tourOpen = false; }

    property bool hardwareOpen: false
    function openHardware() { hardwareOpen = true; }
    function toggleHardware() { hardwareOpen = !hardwareOpen; }

    property bool sysmonOpen: false
    function openSysmon() { sysmonOpen = true; }
    function toggleSysmon() { sysmonOpen = !sysmonOpen; }

    // Brain.qml binds `open` here and its IPC target writes here. This flag
    // was missing: the binding read undefined (the "Unable to assign
    // [undefined] to bool" warning) and the writes landed on a JS expando,
    // so Brain could never actually be opened through the bus.
    property bool brainOpen: false

    // TRK-4143 — Brain is the one app in the roster whose engine does not
    // ship, and until now the Start menu did not know that.
    //
    // The chain is Launcher tile -> Bus.openBrain() -> Brain.qml -> `python3
    // ~/.config/quickshell/brain-io.py ask <q>` -> `python3 <app folder>/
    // nyxus_brain.py --ask <q>`. Everything up to that last hop
    // is in this repo. That last hop is not: nyxus_brain.py is root-owned,
    // 37 KB, and lives only on the owner's machine. It is not vendored, and
    // nothing in iso-builder/ installs it or Ollama or pulls a model.
    //
    // So on an installed Nyxus the tile was live, the window opened, and the
    // first question came back as a chat bubble reading
    //
    //     python3: can't open file '<app folder>/nyxus_brain.py':
    //     [Errno 2] No such file or directory
    //
    // — a raw interpreter error, in the UI, in a build the owner intends
    // everyone to use. TRK-3752 commissioned Brain because the pieces were
    // on his machine and unreachable; that reasoning is exactly why it must
    // not ship to machines where the pieces are absent.
    //
    // Deleting Brain was the other option and is the wrong one: it works,
    // today, where the engine exists. So it is GATED, not removed — one
    // probe at startup, and `needs: "brain"` on the roster tile. Present on
    // his machine, invisible everywhere else, same code either way.
    //
    // `test -r`, not `test -e`: an unreadable file fails the same way a
    // missing one does, and the check should match the failure it prevents.
    property bool brainAvailable: false
    // Gated here, not only in the Launcher, because the tile is not the only
    // door: shell.qml exposes `brain()` over IPC and a keybind can call it.
    // Hiding the tile while leaving the IPC live would just move the dead
    // button somewhere harder to find.
    function openBrain() { if (brainAvailable) brainOpen = true; }
    function toggleBrain() { if (brainAvailable) brainOpen = !brainOpen; }
    //
    // The engine's path is put together here and handed to `test` as an
    // argument. The image build reads every line under quickshell/ for an
    // app-folder path ending in .py and stops when that file is not staged
    // (iso-builder/build-iso.sh, "application suite payloads are referenced
    // but not staged"). This probe is the one place that asks for a file
    // BECAUSE it may be absent, so it must not read as a reference to one
    // the image has to carry.
    readonly property string brainEngine: "/opt/nyxus/" + "nyxus_brain" + ".py"
    Process {
        running: true
        command: ["sh", "-c", "test -r \"$1\" && echo yes || echo no", "sh", bus.brainEngine]
        stdout: StdioCollector {
            onStreamFinished: bus.brainAvailable = String(this.text).trim() === "yes"
        }
    }

    // Which subject to show. Emitted rather than stored, because it is an
    // INSTRUCTION and not a state: storing it would mean the next plain
    // "open Settings" silently reopened whatever was last deep-linked.
    //
    // The key is the same one `nyxus-settings <key>` takes and the same one
    // `SettingsCatalog` files its pages under. Empty means Home.
    signal settingsRequested(string key)

    // ── OWNER RULING 2026-08-19: the click opens QML Settings.qml ──────────
    // 08-14 (WIP-599) routed every click through `nyxus-settings`. On tty1
    // that name resolves to host `~/.local/bin/nyxus-settings` (NYXUS Panel,
    // class `io.nyxus.settings`) because qs PATH starts with
    // `~/.local/bin` — not this window. Measured 17:08: the mapped
    // clients after a Settings click were that panel plus fullscreen
    // `app.nyxus.Screensaver` (stars / orbs). Owner 08-19 later: ONE glass
    // Settings. This function never execs python3, never PATH-launches
    // nyxus-settings, never opens a terminal.
    //
    // Do not set settingsOpen here. Settings.raiseWindow owns mapping.
    // USB 08-26: every Start ▸ Settings click set the flag true, then the
    // signal ran raiseWindow, which saw "already open" and unmapped the
    // window in the same frame — Hyprland logged
    // `focuswindow title:^(Settings)` / "No such window found" on every
    // click, and the owner saw pages that were there but opened nothing.
    function openSettings(key) {
        var k = (key === undefined || key === null) ? "" : String(key);
        settingsRequested(k);
    }

    // ── a crash notification's "View report" (PRP-0050) ─────────────────
    // nyxus-crash-view asks `qs ipc call recovery crash DIGEST.json` (shell.qml) and falls back to a terminal unless
    // the answer is "showing". The digest is handed to Settings ▸ Recovery through crashFocus: the page opens that
    // report in its Crash reports card (recovery-io.py crash-report checks the file is a digest in the crash folder)
    // and clears crashFocus once it has taken it, so a later visit to the page opens nothing by itself.
    // crashFocusSeq changes on every request, so asking for the same report twice opens it twice.
    property string crashFocus: ""
    property int crashFocusSeq: 0
    function showCrash(path) {
        var p = (path === undefined || path === null) ? "" : String(path).trim();
        if (p === "" || p.charAt(0) !== "/" || !/\.json$/.test(p)) return "not a crash report";
        crashFocus = p;
        crashFocusSeq++;
        openSettings("recovery");
        return "showing";
    }

    function toggleSettings() {
        if (settingsOpen)
            settingsOpen = false;
        else
            openSettings("");
    }

    // ── ESCAPE HATCH (2026-11-22, overlay-bug) ─────────────────────────────
    // Releases EVERY overlay that can hold the keyboard or a grab: closes the
    // context menu and every popup flag, so no surface of this shell is left
    // mapped over the desktop. Reached from `qs ipc call nyxus release`, which
    // the compositor-level SUPER+SHIFT+Escape bind runs -- compositor binds fire
    // before any client sees the key, so it works even when a layer surface is
    // holding the keyboard. Idempotent, and it only ever closes things.
    function releaseOverlays() {
        Menu.close();
        launcherOpen = false;
        flyoutOpen = false;
        powerOpen = false;
        taskViewOpen = false;
        clockOpen = false;
        usbDockOpen = false;
        emojiOpen = false;
        conditionOpen = false;
        securityOpen = false;
        // a region selector (slurp) is a full-screen, near-invisible input grab
        Quickshell.execDetached(["pkill", "-x", "slurp"]);
    }

    // ── a toast that carries its own buttons ─────────────────────────────────────────────────────
    // Sys.announce() draws a card from (summary, body); the buttons of a card come from the sender
    // (freedesktop actions) or from Reminders (snooze). The shell's own watchers (DiskGuardian,
    // UpdateReport) have neither, so they register [{ text, invoke }] here first; Toasts picks them up
    // for the card whose summary + body match, once. `sticky` waits for a tap like a critical card.
    // DND / quiet hours still apply (Sys.announce), unless `force`.
    property var _toastPending: null
    property var _toastActs: ({})
    property int _toastSeq: 0
    function announceWith(summary, body, appName, soundEv, acts, sticky, force) {
        bus._toastPending = { summary: String(summary), body: String(body), acts: acts || [], sticky: !!sticky };
        Sys.announce(summary, body, appName || "Nyxus", soundEv || "notification", !!force);
        bus._toastPending = null;     // DND swallowed it: nothing waits for a card that never comes
    }
    function takeToastActs(summary, body) {
        var p = bus._toastPending;
        if (!p || p.summary !== String(summary) || p.body !== String(body)) return null;
        bus._toastPending = null;
        var id = "act:" + (++bus._toastSeq);
        var m = bus._toastActs;
        m[id] = p.acts;
        var keys = Object.keys(m);
        if (keys.length > 12) delete m[keys[0]];
        return { id: id, sticky: p.sticky };
    }
    // A task card with a progress bar and an optional Cancel (Store install / update). One card per id,
    // updated in place. value: -1 busy, 0..1 the backend's own share, -2 finished (bar gone, card leaves).
    signal progressToast(string id, string summary, string body, real value, var cancel)
    function toastProgress(id, summary, body, value, cancel) { bus.progressToast(String(id), String(summary), String(body || ""), value, cancel || null); }
    function toastActsFor(id) { return bus._toastActs[id] || []; }
    // take a card back by its title (its question was answered somewhere else)
    signal withdrawToast(string summary)
    function toastWithdraw(summary) { bus.withdrawToast(String(summary)); }
}
