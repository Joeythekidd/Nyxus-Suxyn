#!/usr/bin/env python3
"""
nyxus_app_specs — the one place every NYXUS app's preferences are declared.

SPEC_NYXUS_APP_SUITE §3 asks for two settings surfaces per app: the app's
own panel (§3.1) and a dedicated sub-section inside NYXUS Settings (§3.2).
Two surfaces over one set of preferences is exactly the shape that has
already shipped faults in this build three times — WIP-316, WIP-321 and
WIP-323 were all "this config has three copies and only one of them is
read". So the preferences are declared **once, here**, and both surfaces
read this module:

    nyxus_chrome.install_chrome  → install_appkit(settings=spec_for(key))
                                   → the app's own Ctrl+, panel
    nyxus_settings.AppSettingsPage → the Settings ▸ NYXUS Apps sub-section

Both write through `nyxus_appkit.save_prefs`, which is read-modify-write
against the single file `~/.config/nyxus/app-prefs.json`, keyed by app.
Nothing here opens a config file of its own, and nothing here should ever
grow one.

━━ THE KEY IS NOT THE APP NAME ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

`install_appkit` derives its key from `app_name.lower().replace(" ", "-")`
**only when no `state_key` is passed** — and `install_chrome` always passes
one:

    install_appkit(window, _appkit_name(window, page_key),
                   state_key=(page_key or "_home").lstrip("_"), ...)

So the real key of every app that installs chrome is its **page_key with
the leading underscore stripped**, which is why Settings is keyed `home`
and System Monitor is keyed `sysmon`. Guessing "settings" or
"system-monitor" here would write a block nothing ever reads, and the user
would change a preference that does nothing — the single most likely way
to get §3.2 wrong. `KEY` below is that string, taken from each app's own
`install_chrome` call, and gate **13uq** re-derives it from the app sources
and fails if this file and the call ever disagree.

Four roster apps do not call `install_chrome` at all (Terminal, Updater,
Backup, Wallpaper Studio), so they have no key in the tree to check
against. Their keys here are the names they would get, and 13uq holds them
to that if a call is ever added.

━━ WHAT IS AND IS NOT LIVE ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

The universal block (`nyxus_appkit.UNIVERSAL_PREFS`) is wired end to end:
autostart writes a real `~/.config/autostart` entry, start-hidden is read
by `install_chrome`, remember-geometry gates `install_appkit(geometry=)`,
and notifications gates the two notifiers a roster app actually reaches
(`nyxus_screenshot.notify`, `nyxus_agenda.notify`).

Per-app preferences are governed by each `AppSpec`'s **`live`** set, and
only live keys render — see the class docstring. Declaring a key does not
show it to anybody.

That distinction is the correction of a real mistake made in this file on
2026-08-11. The first version shipped all 97 declared per-app preferences
as visible controls on the reasoning that §3.2's scope is *exposure* and
the app-side read was somebody else's task. It was rejected in review, and
correctly: a control that reaches a user's Settings window and does
nothing is an "unmapped toggle", which SPEC's definition-of-done forbids
by name — no matter how honestly the reason is documented. Worse, eight of
them named a key the app already read from its OWN config file, so the two
would have written different stores for one preference.

So: wire the read, then mark it live. Never the other way round. Adding a
key to `live` to make a control appear is the one change in this file that
can ship a lie, and gate 13uq fails it.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

from typing import Dict, List, Optional, Tuple

# A spec is [(section_title, [(key, label, kind, default, extra), ...]), ...]
# kind is "bool" | "int" (extra = (min, max, step)) | "choice" (extra =
# [labels]) | "text" (extra = None). This is `nyxus_appkit.show_app_settings`'s
# format verbatim, on purpose: the app panel renders it without translation.
Item = Tuple[str, str, str, object, object]
Section = Tuple[str, List[Item]]
Spec = List[Section]


class AppSpec:
    """One roster app: how Settings names it, and what it can be told.

    `title` must match the app's `Name=` in
    `usr/share/applications/*.desktop` **exactly**, because that is how the
    autostart writer finds the entry to copy and how gate 13q13 already
    spells the roster. Storing Exec/Icon here instead would be a second
    copy of the launcher, which is the mistake this whole module exists to
    avoid.

    ━━ `live` — THE ONLY PREFERENCES THAT RENDER ━━━━━━━━━━━━━━━━━━━━━━━

    `live` is the set of keys whose app ACTUALLY READS them, through
    `nyxus_appkit.pref`. **Only these are shown**, in the Settings
    sub-section and in the app's own panel alike — both call `.spec`, so
    the two surfaces agree by construction rather than by discipline.

    Everything else stays DECLARED and invisible. That is deliberate: the
    declaration is the map of what still needs wiring, and deleting it
    would lose the map. But it is not shown to anybody, because a control
    a user can flip that changes nothing is precisely the "unmapped
    toggle" SPEC's definition-of-done forbids.

    Measured 2026-08-11 across all nineteen apps: of 97 declared per-app
    preferences, **0** had a reader. Eight were worse than dead — the app
    read a key of the SAME NAME from its OWN config file, so a Settings
    control would have written `app-prefs.json` while the app went on
    reading `weather.json`. One preference, two stores: the exact
    WIP-316 / WIP-321 / WIP-323 shape the header above says this module
    exists to prevent. Those eight are marked in their app's block.

    Gate 13uq holds the line in BOTH directions: a live key with no
    reader fails, and a non-live key that GAINS a reader fails asking to
    be promoted. So the debt list cannot rot — the same design that fixed
    audit.sh item 15's mirror scan the same night.
    """

    __slots__ = ("key", "title", "glyph", "blurb", "keywords", "declared",
                 "live")

    def __init__(self, key: str, title: str, glyph: str, blurb: str,
                 keywords: str, spec: Spec, live: Tuple[str, ...] = ()) -> None:
        self.key = key
        self.title = title
        self.glyph = glyph
        self.blurb = blurb
        self.keywords = keywords
        self.declared = spec
        self.live = frozenset(live)

    @property
    def spec(self) -> Spec:
        """What actually renders: the declared spec filtered to `live`.

        A section whose every item is non-live is dropped rather than
        shown empty — an empty group with a heading reads as a feature
        that failed to load.
        """
        out: Spec = []
        for section, items in self.declared:
            keep = [i for i in items if i[0] in self.live]
            if keep:
                out.append((section, keep))
        return out

    @property
    def pending(self) -> List[str]:
        """Declared-but-not-live keys, in declaration order. This is the
        per-app half of the §3.2 debt, and what 13uq checks."""
        return [i[0] for _s, items in self.declared for i in items
                if i[0] not in self.live]


# ══════════════════════════════════════════════════════════════════════
# The 19-app roster, in the order gate 13q13 pins it.
#
# Glyphs are Nerd Font code points, matching the ones already in
# nyxus_settings.GLYPHS so the sidebar stays one typeface. No colour is
# declared anywhere in this file — gate 13q11 rejects any hex literal that
# theme/accent.json does not name, and the sub-sections take their paint
# from the Settings stylesheet like every other page.
# ══════════════════════════════════════════════════════════════════════

APPS: Tuple[AppSpec, ...] = (

    AppSpec(
        "files", "Files", "",
        "Default view, hidden files, sorting and delete confirmation",
        "files,file manager,explorer,finder,folder,browse,dual pane,"
        "bookmarks,hidden,trash",
        [("Browsing", [
            ("view", "Open new tabs in", "choice", "List", ["List", "Grid"]),
            ("show_hidden", "Show hidden files", "bool", False, None),
            ("dual_pane", "Start in dual-pane mode", "bool", False, None),
            ("sort", "Sort by", "choice", "Name",
             ["Name", "Modified", "Size", "Type"]),
            ("start_path", "Open here on launch", "text", "~", None),
        ]),
         ("Safety", [
             ("confirm_trash", "Confirm before moving to Trash", "bool",
              True, None),
             # ⚠ THIS ONE DELETES THE PERSON'S FILES ON A TIMER.
             # `nyxus-trash-tidy.timer` reads this key out of the same
             # `~/.config/nyxus/app-prefs.json` every night and permanently
             # removes trashed items whose RECORDED DeletionDate is older
             # than the window. The labels ARE the contract: the tidy maps
             # them through `nyxus_files.FilesTab.TRASH_RETENTION_DAYS`, and
             # "Never" is a first-class option that switches the whole thing
             # off — not a hidden escape hatch, the first entry in the list.
             # Renaming a label here without changing that map turns the
             # setting into a no-op that still looks set.
             #
             # DEFAULT IS "Never" BY THE OWNER'S RULING, 2026-08-16
             # (`WIP-718`). 30 days is the commercial-OS norm for the
             # PERIOD, but macOS, Windows Storage Sense and GNOME all ship
             # the enablement OFF — the number is the norm, turning it on
             # is not. Nothing this build has not been told to delete gets
             # deleted. Changing this back means a machine whose owner
             # never opened Settings starts destroying their files on a
             # schedule, so it is a decision for the owner and nobody else.
             ("trash_retention", "Empty the Trash automatically", "choice",
              "Never",
              ["Never", "7 days", "30 days", "90 days", "1 year"]),
             ("show_metadata", "Show the detailed metadata pane", "bool",
              True, None),
         ])],
        # confirm_trash wired 2026-08-15 (CD). `nyxus_files.py` reads it
        # through `nyxus_appkit.pref` in `_confirm_trash_pref`, and it
        # governs the Trash move only — never the permanent delete or Empty
        # Trash, which always ask. The read came first and this line second,
        # which is the order this file's docstring makes a rule; gate 13uq
        # was what noticed it was still owed.
        #
        # trash_retention wired 2026-08-16 (CG, WIP-712). Read in TWO
        # places, and that is deliberate rather than a second copy: the app
        # reads it to SAY what the rule is on the Trash view
        # (`_trash_retention`), and `/usr/local/bin/nyxus-trash-tidy` reads
        # it to ENFORCE the rule from a systemd --user timer. Both read the
        # one store through the one key. The app cannot enforce it — a
        # window that is closed runs no schedule — and the timer cannot show
        # it, so the pair is the whole feature.
        live=("confirm_trash", "trash_retention"),
    ),

    AppSpec(
        "terminal", "Terminal", "",
        "Font size, scrollback, cursor and close confirmation",
        "terminal,console,shell,vte,tty,command line,scrollback,font,cursor",
        # ⚠ DEFAULTS MUST MATCH THE APP'S OWN FALLBACK. nyxus_terminal.py
        # reads `pref("terminal", "font_size", 11)`, so declaring 12 here
        # would show the user a default the terminal does not use — the
        # quiet half of the same divergence this module exists to stop.
        # Gate 13uq check 9 compares the two literals.
        [("Text", [
            ("font_size", "Font size", "int", 11, (8, 32, 1)),
            ("scrollback", "Scrollback lines", "int", 10000,
             (500, 100000, 500)),
        ]),
         ("Behaviour", [
             ("cursor_blink", "Blink the cursor", "bool", True, None),
             ("cursor", "Cursor shape", "choice", "Block",
              ["Block", "Beam", "Underline"]),
             ("bell", "Audible bell", "bool", False, None),
             ("confirm_close", "Confirm close while a command is running",
              "bool", True, None),
         ])],
        # Promoted out of the debt list 2026-08-12: the App-Suite agent's
        # Terminal pass wired these three reads in a separate worktree while
        # this file held the declaration, and neither branch could see the
        # other. Gate 13uq check 6 caught the disagreement the moment the
        # branches met — nobody found it by reading. `cursor`, `bell` and
        # `confirm_close` stay declared and hidden; nothing reads them yet.
        live=("font_size", "scrollback", "cursor_blink"),
    ),

    # Settings is on the roster, so §3.2's "every app" includes this app.
    # Its key is `home` and not `settings` because nyxus_settings.py calls
    # install_chrome(page_key="_home") — see the header note.
    AppSpec(
        "home", "Settings", "",
        "Where Settings opens, and how much of itself it shows",
        "settings,preferences,control panel,options,configuration,search",
        [("On open", [
            ("landing", "Open on", "choice", "Home grid",
             ["Home grid", "Last visited page"]),
            ("search_focus", "Focus the search box", "bool", True, None),
        ]),
         ("Depth", [
             ("show_advanced", "Expand Advanced on every page", "bool",
              False, None),
             ("confirm_reset", "Confirm before a page reset", "bool",
              True, None),
         ])],
    ),

    AppSpec(
        # WIP-494: title must equal the .desktop Name= or gate 13uq fails.
        "control", "Hardware", "",
        "Polling rate, landing tab, temperature unit and warning point",
        "control,hardware,fan,thermal,rgb,profile,processes,temperature,"
        "cooling,sensors",
        [("Monitoring", [
            ("poll_secs", "Poll hardware every (seconds)", "int", 2,
             (1, 60, 1)),
            ("temp_unit", "Temperature unit", "choice", "Celsius",
             ["Celsius", "Fahrenheit"]),
            ("warn_temp", "Warn above (degrees)", "int", 85, (50, 110, 1)),
        ]),
         ("Layout", [
             ("default_tab", "Open on", "choice", "Fan",
              ["Fan", "Thermal", "Profiles", "RGB", "Power", "Processes"]),
         ])],
    ),

    AppSpec(
        "sysmon", "System Monitor", "",
        "Refresh rate, landing tab, graph span and network units",
        "system monitor,sysmon,cpu,memory,ram,disk,network,processes,"
        "sensors,task manager,performance",
        [("Sampling", [
            ("refresh_secs", "Refresh every (seconds)", "int", 2, (1, 30, 1)),
            ("graph_span", "Graph history (seconds)", "int", 60,
             (30, 600, 30)),
        ]),
         ("Display", [
             ("default_tab", "Open on", "choice", "Overview",
              ["Overview", "CPU", "Memory", "Network", "Disk", "Processes",
               "Sensors", "System"]),
             ("per_core", "Show every CPU core separately", "bool", True,
              None),
             ("net_unit", "Network rate in", "choice", "byte/s",
              ["bit/s", "byte/s"]),
         ])],
    ),

    AppSpec(
        "screenshot", "Screenshot", "",
        "Default capture mode, delay, where files land and what happens next",
        "screenshot,capture,grim,slurp,region,window,annotate,ocr,delay,"
        "clipboard",
        [("Capture", [
            ("mode", "Default mode", "choice", "Region",
             ["Region", "Fullscreen", "Window"]),
            ("delay", "Delay before capture (seconds)", "int", 0, (0, 30, 1)),
            ("pointer", "Include the mouse pointer", "bool", False, None),
        ]),
         ("Afterwards", [
             ("copy_too", "Also copy to the clipboard", "bool", True, None),
             ("annotate", "Open the annotator", "bool", False, None),
             ("save_dir", "Save into", "text", "~/Pictures/Screenshots",
              None),
         ])],
        # The one app wired end to end, and the worked example of the whole
        # pattern. nyxus_screenshot.main() reads these through
        # `nyxus_appkit.pref` and uses them as argparse DEFAULTS, so an
        # explicit flag still wins — a keybind passing `region` keeps taking
        # a region whatever the preference says, or every existing bind
        # silently changes meaning. `pointer` becomes `grim -c`, `save_dir`
        # moves where captures land, `copy_too` gates the clipboard copy
        # (but never when --copy-only was asked for, which would lose the
        # capture entirely).
        live=("mode", "delay", "pointer", "copy_too", "annotate", "save_dir"),
    ),

    AppSpec(
        "clipboard", "Clipboard", "",
        "How much history to keep, image previews and what a pick does",
        "clipboard,history,cliphist,paste,copy,pin,snippet,wl-copy",
        [("Clipboard", [
            ("history", "Entries to keep", "int", 200, (10, 1000, 10)),
            ("images", "Show image previews", "bool", True, None),
            ("paste_mode", "On pick", "choice", "Paste",
             ["Paste", "Copy only"]),
            ("cmd", "Helper command", "text", "cliphist", None),
        ]),
         ("Privacy", [
             ("wipe_on_logout", "Clear history when the session ends",
              "bool", False, None),
             ("skip_passwords", "Ignore clips marked sensitive", "bool",
              True, None),
         ])],
    ),

    AppSpec(
        "calculator", "Calculator", "",
        "Precision, angle unit, digit grouping and the tape",
        "calculator,calc,maths,arithmetic,tape,precision,degrees,radians",
        [("Numbers", [
            ("precision", "Significant digits", "int", 10, (2, 15, 1)),
            ("angle", "Trigonometry in", "choice", "Radians",
             ["Radians", "Degrees"]),
            ("thousands", "Group thousands", "bool", True, None),
        ]),
         ("Tape", [
             ("tape_entries", "Lines of tape to keep", "int", 100,
              (10, 500, 10)),
             ("copy_on_equals", "Copy the answer on =", "bool", False, None),
         ])],
    ),

    AppSpec(
        "notes", "Notes", "",
        "Editing format, type size, autosave and the notebook sidebar",
        "notes,notepad,markdown,editor,notebook,syntax,highlight,spell,"
        "autosave,search",
        [("Editor", [
            ("format", "Write in", "choice", "Markdown",
             ["Markdown", "Plain text"]),
            ("font_size", "Editor font size", "int", 13, (9, 28, 1)),
            ("spellcheck", "Check spelling", "bool", True, None),
            ("syntax", "Highlight code blocks", "bool", True, None),
        ]),
         ("Workspace", [
             ("sidebar", "Show the notebook sidebar", "bool", True, None),
             ("autosave_secs", "Autosave after (seconds, 0 = on close)",
              "int", 10, (0, 120, 5)),
         ])],
    ),

    AppSpec(
        "calendar", "Calendar", "",
        "Default grid, first day of the week, clock and reminder lead time",
        "calendar,month,week,day,event,agenda,reminder,appointment,"
        "schedule,ics",
        [("Grid", [
            ("default_view", "Open on", "choice", "Month",
             ["Month", "Week", "Day"]),
            ("week_start", "Week starts on", "choice", "Monday",
             ["Monday", "Sunday"]),
            ("hours", "Clock", "choice", "24-hour",
             ["24-hour", "12-hour"]),
            ("week_numbers", "Show week numbers", "bool", False, None),
        ]),
         ("Events", [
             ("reminder_mins", "Remind me this long before (minutes)",
              "int", 15, (0, 1440, 5)),
             ("default_duration", "Default event length (minutes)", "int",
              60, (15, 480, 15)),
         ])],
    ),

    AppSpec(
        "weather", "Weather", "",
        "Units, how often to refresh, and how far ahead to forecast",
        "weather,forecast,temperature,rain,wind,open-meteo,location,"
        "metric,imperial",
        # ⚠ COLLISION. nyxus_weather.py:145 reads `units` from its OWN
        # store (~/.config/nyxus/weather.json) and line 159 draws the °F/°C
        # button from it. Rendering `units` here would write app-prefs.json
        # while Weather went on reading weather.json — one preference, two
        # stores, which is the exact fault this module exists to prevent.
        # It stays declared and non-live until whoever owns nyxus_weather.py
        # migrates that read. Do NOT mark it live to "make it appear".
        # TRK-3765 — `live_sky` IS live, and it is this app's first. The
        # note above is about `units` and still stands; it is not a
        # blanket ban on this app ever having a preference. Weather now
        # draws the real conditions inside the window (rain when it is
        # raining, snow when it is snowing — `nyxus_sky.py`), and an
        # animation the owner cannot turn off without a terminal fails
        # the settings mandate. The reader is `nyxus_weather.py`'s
        # `App.do_activate`, through `nyxus_appkit.pref("weather",
        # "live_sky", True)`, which is what gate 13uq check 7 looks for.
        [("Reading", [
            ("units", "Units", "choice", "Metric", ["Metric", "Imperial"]),
            ("forecast_days", "Days of forecast", "int", 7, (1, 14, 1)),
        ]),
         ("The window", [
             ("live_sky", "Show live conditions in the window", "bool",
              True, None),
         ]),
         ("Updating", [
             ("refresh_mins", "Refresh every (minutes)", "int", 60,
              (10, 360, 10)),
             ("location", "Location (blank uses the saved one)", "text", "",
              None),
         ])],
        live=("live_sky",),
    ),

    AppSpec(
        "clock", "Clock", "",
        "Time format, and what the alarm does when it fires",
        "clock,alarm,timer,stopwatch,world,time,snooze,zone",
        # ⚠ DECLARED, DELIBERATELY NOT LIVE — the same collision weather has,
        # and it is declared here for the same reason: WIP-495 put Clock back
        # on the roster, and 13uq then correctly refused to let a roster app
        # have no settings page at all, because Settings would have shown a
        # bare AboutPage under the app's name.
        #
        # Neither key below is live yet, and neither may be marked live until
        # nyxus_clock.py is changed to read it:
        #   • `hour_format` — nyxus_clock.py:352 hardcodes strftime("%H:%M:%S")
        #     for the big face and :356 the same for every world zone. There
        #     is no 12-hour path in the app at all, so rendering this control
        #     would give the owner a switch that moves and changes nothing.
        #   • `alarm_sound` — :382 calls notify() and nothing else; the app
        #     has no audio path.
        # Clock's own store (~/.config/nyxus/clock.json) holds zones and
        # alarms, which are DATA, not preferences, and do not belong here.
        [("Display", [
            ("hour_format", "Time format", "choice", "24-hour",
             ["24-hour", "12-hour"]),
         ]),
         ("Alarms", [
             ("alarm_sound", "Play a sound as well as notifying", "bool",
              False, None),
         ])],
    ),

    AppSpec(
        "viewer", "Viewer", "",
        "How a picture is fitted, orientation, slideshow and EXIF",
        "viewer,image,photo,picture,zoom,slideshow,exif,orientation,loupe",
        [("Picture", [
            ("fit", "Open at", "choice", "Fit to window",
             ["Fit to window", "Actual size", "Fill"]),
            ("auto_orient", "Auto-orient from EXIF", "bool", True, None),
            ("show_exif", "Show the EXIF panel", "bool", True, None),
        ]),
         ("Slideshow", [
             ("slideshow_secs", "Seconds per picture", "int", 5, (2, 60, 1)),
             ("loop", "Loop at the end of the folder", "bool", True, None),
         ])],
    ),

    AppSpec(
        "archive", "Archive", "",
        "Where extraction lands, overwrite policy and the default format",
        "archive,zip,tar,7z,rar,extract,compress,unpack,bsdtar,file roller",
        [("Extracting", [
            ("extract_to", "Extract to", "choice", "Alongside the archive",
             ["Alongside the archive", "Ask each time", "Downloads"]),
            ("always_folder", "Always create a containing folder", "bool",
             True, None),
            ("overwrite", "When a file already exists", "choice", "Ask",
             ["Ask", "Skip", "Replace"]),
        ]),
         ("Creating", [
             ("default_format", "Default format", "choice", "zip",
              ["zip", "tar.gz", "tar.xz", "tar.zst", "7z"]),
             ("follow_symlinks", "Follow symlinks when adding", "bool",
              False, None),
         ])],
        # WIP-501: default_format wired 2026-08-14 (AY)
        live=("default_format",),
    ),

    AppSpec(
        "reader", "Reader", "",
        "Page layout, zoom, render quality and resuming where you stopped",
        "reader,pdf,document,poppler,zathura,page,zoom,continuous,invert",
        [("Pages", [
            ("page_mode", "Layout", "choice", "Continuous",
             ["Continuous", "Single page", "Two-up"]),
            ("zoom", "Open at", "choice", "Fit width",
             ["Fit width", "Fit page", "Actual size"]),
            ("remember_page", "Reopen on the last page read", "bool", True,
             None),
        ]),
         ("Rendering", [
             ("render_dpi", "Render quality (DPI)", "int", 150,
              (72, 300, 6)),
             ("invert", "Invert for night reading", "bool", False, None),
         ])],
    ),

    AppSpec(
        "store", "Store", "",
        "Which backends to search, where it opens and install confirmation",
        "store,app store,packages,pacman,aur,flatpak,install,search,"
        "repositories",
        [("Sources", [
            ("include_aur", "Include the AUR", "bool", True, None),
            ("include_flatpak", "Include Flatpak", "bool", True, None),
        ]),
         ("Behaviour", [
             ("landing", "Open on", "choice", "Featured",
              ["Featured", "Installed", "Updates", "Search"]),
             ("confirm_install", "Confirm before installing", "bool", True,
              None),
         ])],
    ),

    AppSpec(
        "updater", "Updater", "",
        "When to check, which backends to include and log retention",
        "updater,update,upgrade,pacman,aur,flatpak,packages,checkupdates,log",
        [("Checking", [
            ("check_on_start", "Check when the desktop starts", "bool",
             True, None),
            ("check_hours", "Re-check every (hours, 0 = never)", "int", 24,
             (0, 168, 1)),
        ]),
         ("Scope", [
             ("include_aur", "Include AUR packages", "bool", True, None),
             ("include_flatpak", "Include Flatpak", "bool", True, None),
             ("keep_log", "Keep a transcript of every run", "bool", True,
              None),
         ])],
    ),

    AppSpec(
        "backup", "Backup", "",
        "Snapshot mode, how many to keep and restore confirmation",
        "backup,snapshot,timeshift,restore,btrfs,rsync,schedule,disk space",
        [("Snapshots", [
            ("default_type", "Snapshot mode", "choice", "rsync",
             ["rsync", "btrfs"]),
            ("keep_snapshots", "Snapshots to keep", "int", 5, (1, 50, 1)),
        ]),
         ("Safety", [
             ("confirm_restore", "Confirm before restoring", "bool", True,
              None),
             ("warn_low_space_gb", "Warn below this free space (GB)", "int",
              10, (1, 200, 1)),
         ])],
    ),

    AppSpec(
        "wallpaper-studio", "Wallpaper Studio", "",
        "Thumbnail size, transition, monitors and day-part scheduling",
        "wallpaper,studio,background,swww,transition,thumbnail,schedule,"
        "monitor,category",
        [("Browsing", [
            ("thumb_size", "Thumbnail size (pixels)", "int", 160,
             (96, 320, 16)),
            ("default_category", "Open this category (blank = all)", "text",
             "", None),
        ]),
         ("Applying", [
             ("transition", "Transition", "choice", "Fade",
              ["Fade", "None", "Wipe", "Grow"]),
             ("all_monitors", "Set on every monitor", "bool", True, None),
             ("schedule", "Rotate by day-part", "bool", False, None),
         ])],
    ),

    AppSpec(
        "media", "Media", "",
        "Library location, resume, gapless behaviour and the waveform",
        "media,music,player,audio,mpris,playlist,queue,waveform,library,"
        "replaygain,crossfade",
        [("Library", [
            ("library_path", "Music folder", "text", "~/Music", None),
            ("show_waveform", "Draw the waveform", "bool", True, None),
        ]),
         ("Playback", [
             ("resume", "Resume where playback stopped", "bool", True, None),
             ("repeat", "Repeat", "choice", "Off", ["Off", "All", "One"]),
             ("crossfade_secs", "Crossfade (seconds, 0 = off)", "int", 0,
              (0, 12, 1)),
             ("replaygain", "Apply ReplayGain", "bool", False, None),
         ])],
    ),

    # WIP-461 (APPROVED 2026-08-12) — the Help app. The build shipped with
    # no help system of any kind, which for an ask that is literally "don't
    # make them figure it out" was the largest single gap on the list.
    #
    # ⚠ THE CHOICE LIST IS TOPIC TITLES, NOT SLUGS, and it is written out
    # here rather than generated from nyxus_help_content because this
    # module must stay importable with nothing but the standard library —
    # gate 13uq imports it, and an import of the book would drag GTK's
    # dependency graph into a gate that only wants a data structure. The
    # app resolves a title it does not recognise to its first page, so a
    # renamed topic degrades to "opens at the front" rather than to an
    # empty window; the WIP-461 gate holds this list and the book to the
    # same titles so the two cannot drift silently.
    AppSpec(
        "help", "Help", "",
        "Which page Help opens on",
        "help,guide,manual,docs,documentation,how,howto,support,faq,"
        "question,stuck,tutorial,handbook",
        [("Opening", [
            ("start_topic", "Open Help at", "choice",
             "What am I looking at?",
             ["What am I looking at?",
              "What this desktop is called",
              "Opening things and moving around",
              "Keyboard shortcuts",
              "Where everything is in Settings",
              "If something breaks"]),
        ])],
        live=("start_topic",),
    ),

    # TRK-3752 (2026-09-06) — NYXUS Brain, the local assistant. Owner:
    # "i was suppose to have an AI that knew my system and i could ask it
    # whatever with a chat box".
    #
    # ⚠ THE KEY IS "brain" BECAUSE nyxus_brain.py CALLS
    # `install_chrome(win, page_key="brain")`. See this module's header:
    # the key is the page_key with any leading underscore stripped, NOT
    # the app's name, and gate 13uq re-derives it from the app source and
    # fails if these two ever disagree.
    #
    # ⚠ THE MODEL LIST IS WRITTEN OUT RATHER THAN ASKED OF OLLAMA, for the
    # same reason Help's topic list is written out rather than generated
    # from its book: 13uq imports this module, and a module that has to
    # reach a local HTTP service to be imported is a module that makes a
    # gate depend on a running daemon. `nyxus_brain_core.pick_model()`
    # already falls back to what is actually pulled, so a preference
    # naming a model this machine does not have degrades to "the best one
    # it does have" rather than to an error.
    #
    # Both preferences are LIVE — `nyxus_brain.py` reads them through
    # nyxus_appkit.pref before it builds the Brain. Declaring a key the
    # app does not read is what the `live` set exists to keep out.
    AppSpec(
        "brain", "Brain", "",
        "Which local model answers, and how much it is told",
        "ai,assistant,chat,ask,question,brain,llm,ollama,local,model,"
        "offline,private,docs,corpus",
        [("The model", [
            ("model", "Answer with", "choice", "qwen2.5:14b",
             ["qwen2.5:14b", "qwen2.5:7b", "qwen2.5vl:7b"]),
        ]),
         ("Grounding", [
             ("passages", "Documentation passages per answer", "int", 6,
              (2, 12, 1)),
         ])],
        live=("model", "passages"),
    ),
)

APPS_BY_KEY: Dict[str, AppSpec] = {a.key: a for a in APPS}
APPS_BY_TITLE: Dict[str, AppSpec] = {a.title: a for a in APPS}

#: Every roster app's preference key, in roster order. Gate 13uq checks this
#: against the 13q13 roster and against each app's own install_chrome call.
KEYS: Tuple[str, ...] = tuple(a.key for a in APPS)


def spec_for(app_key: str) -> Optional[Spec]:
    """The per-app spec for `app_key`, or None if it is not a roster app.

    `install_chrome` calls this for every window it dresses, including
    dialogs and flyouts whose page_key is not an app at all — so a miss is
    the ordinary case and must be cheap and silent, not an exception.
    """
    a = APPS_BY_KEY.get(app_key)
    return a.spec if a is not None else None


def app_for(app_key: str) -> Optional[AppSpec]:
    return APPS_BY_KEY.get(app_key)


def defaults_for(app_key: str) -> Dict[str, object]:
    """Flattened key → default for one app. Used by the Settings
    sub-section to show a real value for a preference never yet written,
    and by the reset button to put one back."""
    out: Dict[str, object] = {}
    a = APPS_BY_KEY.get(app_key)
    if a is None:
        return out
    for _section, items in a.spec:
        for key, _label, _kind, default, _extra in items:
            out[key] = default
    return out


def pending_for(app_key: str) -> List[str]:
    """Declared-but-not-live keys for one app — the §3.2 debt, and what
    gate 13uq enforces. Empty for an app that is fully wired."""
    a = APPS_BY_KEY.get(app_key)
    return list(a.pending) if a is not None else []


#: Every declared key, live or not, as {app_key: [pref_key, ...]}, and the
#: live subset. The gate reads these rather than re-parsing the source.
DECLARED = {a.key: [i[0] for _s, items in a.declared for i in items]
            for a in APPS}
LIVE = {a.key: sorted(a.live) for a in APPS}


if __name__ == "__main__":
    # Self-check: shape of every entry, and no duplicate keys anywhere.
    seen_keys = set()
    problems = []
    for a in APPS:
        if a.key in seen_keys:
            problems.append("duplicate app key: %s" % a.key)
        seen_keys.add(a.key)
        flat = set()
        for section, items in a.declared:
            for key, label, kind, default, extra in items:
                if kind not in ("bool", "int", "choice", "text"):
                    problems.append("%s/%s: bad kind %r" % (a.key, key, kind))
                if kind == "int" and (not isinstance(extra, tuple)
                                      or len(extra) != 3):
                    problems.append("%s/%s: int needs (min,max,step)"
                                    % (a.key, key))
                if kind == "choice" and (not isinstance(extra, list)
                                         or default not in extra):
                    problems.append("%s/%s: choice default not in options"
                                    % (a.key, key))
                if key in flat:
                    problems.append("%s: duplicate pref key %s" % (a.key, key))
                flat.add(key)
                if not label or not section:
                    problems.append("%s/%s: empty label or section"
                                    % (a.key, key))
    n_dec = sum(len(i) for a in APPS for _s, i in a.declared)
    n_live = sum(len(a.live) for a in APPS)
    print("nyxus_app_specs — %d apps, %d declared preferences, "
          "%d live (rendered), %d pending"
          % (len(APPS), n_dec, n_live, n_dec - n_live))
    for p in problems:
        print("PROBLEM", p)
    print("OK" if not problems else "FAILED")
