#!/usr/bin/env python3
"""T-0152: no install and no update takes away what a person set. About a minute.

  the list     TABLE: every file that ships into a home AND is written by Settings, a tool, an app or the person, with
               who writes it. A program that names a shipped file and is not in the lists below makes this red: say
               there what it does, and give the file its rule in tools/apply-shell.sh when it writes it.
  the routes   apply-shell, update-shell, nyxus-get, the packages with the real pacman, the first sign-in from the
               image's skeleton, nyxus-recover, nyxus-backup restore, and apply-shell failing in the middle: each run
               for real on a scratch home in which every listed file holds something recognisable.
Stand-ins: sudo, pacman's network, the compositor, gsettings. Nothing outside the scratch folder is written.
NYXUS_T0152_REPO=DIR looks at another checkout (the base must be red on the screen file).
"""
import concurrent.futures, hashlib, itertools, json, os, pty, re, shutil, signal, subprocess, sys, tempfile, time, traceback
from pathlib import Path

REPO = Path(os.environ.get("NYXUS_T0152_REPO") or Path(__file__).resolve().parent.parent).resolve()
ROOTFS = REPO / "iso-builder/profile/airootfs"
WORK = Path(tempfile.mkdtemp(prefix="t0152-", dir=os.environ.get("TMPDIR")))
STUB, TREE, NEXT, SKEL = WORK / "stub", WORK / "tree", WORK / "next", WORK / "skel"
SPARSE = ("/tools/", "/bin/", "/hypr/", "!/hypr/walls/", "/hypr/walls/nyxus-black-hole-4k.png",
          *("/%s/" % d for d in "gtk-3.0 gtk-4.0 ghostty rofi wlogout dunst swaync alacritty kitty cava btop qt5ct qt6ct sounds fonts libexec polkit".split()),
          "/icons/nyxus-4k/index.theme", "/quickshell/*.qml", "/quickshell/qmldir", "/iso-builder/profile/airootfs/")
MARK = "mine-0152"
V1 = {"hypr/hypridle.conf": "12220cd1", "hypr/hyprland.conf": "c44f4569"}     # what 1.0.0 shipped (git blobs)
HOME0, HOLES = os.fsencode(str(WORK / "h-fresh")), ("qt5ct/qt5ct.conf", "qt6ct/qt6ct.conf", "dunst/dunstrc")
bad = []

# ── the list ──────────────────────────────────────────────────────────────────────────────────────────────────
# file below ~/.config: (rule, who writes it).  keep = byte for byte; merge = the person's lines are in the new one
ACCENT = "bin/nyxus-apply-accent"
TABLE = {
    "hypr/nyxus-monitors.conf": ("keep", "bin/nyxus-monitor-save (Settings > Display) nyxus-first-scale"),
    "hypr/conf.d/nyxus-user-binds.conf": ("keep", "quickshell/settings-io.py (Settings > Keyboard shortcuts)"),
    "hypr/conf.d/nyxus-user-rules.conf": ("keep", "the person; it says so at its top"),
    "hypr/conf.d/nyxus-machine.conf": ("keep", "nyxus-install-keymap (the installer), the person"),
    "hypr/conf.d/nyxus-freeform.conf": ("keep", "bin/nyxus-freeform (Super+Alt+T, Settings)"),
    "hypr/hyprlock-accent.conf": ("keep", ACCENT),
    "hypr/hypridle.conf": ("merge", "quickshell/SetPagePower.qml (its block), the person"),
    "hypr/hyprland.conf": ("merge", ACCENT + " quickshell/scripts/install-a11y-input.sh bin/nyxus-voice-install, the person"),
    "hypr/hyprlock.conf": ("merge", ACCENT),
    **{"hypr/conf.d/nyxus-hyprland-%s.conf" % n: ("merge", ACCENT) for n in "general opacity blur fog layerblur flair".split()},
    **{"gtk-%s.0/settings.ini" % v: ("keep", "quickshell/Prefs.qml bin/nyxus-account opt/nyxus/nyxus_account.py") for v in "34"},
    **{"gtk-%s.0/look-override.css" % v: ("keep", "quickshell/Prefs.qml") for v in "34"},
    **{"gtk-%s.0/gtk.css" % v: ("merge", ACCENT) for v in "34"},
    **{"qt%sct/qt%sct.conf" % (v, v): ("keep", "bin/nyxus-fonts bin/nyxus-qt-look bin/nyxus-deleak-home, qt%sct" % v) for v in "56"},
    **{"qt%sct/colors/nyxus-galaxy.conf" % v: ("merge", ACCENT) for v in "56"},
    "ghostty/config": ("keep", "the person"),
    "kitty/kitty.conf": ("keep", ACCENT + ", the person"),
    "alacritty/alacritty.toml": ("keep", ACCENT + ", the person"),
    "btop/btop.conf": ("keep", "btop, each time it is closed"),
    "btop/themes/nyxus-galaxy.theme": ("merge", ACCENT),
    "cava/config": ("keep", ACCENT + ", the person"),
    "swaync/config.json": ("keep", "the person"),
    "swaync/style.css": ("merge", ACCENT),
    "dunst/dunstrc": ("merge", ACCENT + " bin/nyxus-deleak-home"),
    "wlogout/style.css": ("merge", ACCENT),
    **{"rofi/%s.rasi" % n: ("merge", ACCENT) for n in "config launcher nyxus power startmenu".split()},
    "autostart/org.kde.kdeconnect.daemon.desktop": ("keep", "quickshell/settings-io.py quickshell/sysmon-io.py (Settings > Startup)"),
}
# Only the image's skeleton and nyxus-settings-defaults bring these; no route may touch them in a home that has them.
SKEL_ONLY = {
    "accent.json": ACCENT + " bin/nyxus-accent-from-wallpaper bin/nyxus-account", "app-prefs.json": "opt/nyxus/nyxus_appkit.py",
    "bar-cava.conf": "the person", "cava-beat.conf": "the person", "desktop.toml": "opt/nyxus/desktop/nyxus_desktop.py",
    "hardware-profiles.json": "quickshell/hardware-io.py", "hotkeys.toml": "the person", "pulse-cava.conf": "the person",
    "pulse.conf": "the person", "sound.conf": "bin/nyxus-account opt/nyxus/nyxus_account.py",
    "system_profiles.json": "quickshell/hardware-io.py", "voice.conf": "bin/nyxus-voice", "wallfx.conf": "bin/nyxus-wall-fx",
    "nyxus-palette.css": "nobody", "nyxus_palette.py": "nobody",
}
# Programs that name a shipped file and never write one in a home (they read, start, source or only mention it).
READS = """
bin/compose-boot-art.py bin/nyxus-backup bin/nyxus-beatd bin/nyxus-gamemode bin/nyxus-hypr-launch bin/nyxus-kde-look
bin/nyxus-gen-backdrop bin/nyxus-monitor-plan bin/nyxus-permguard bin/nyxus-phone-organizer bin/nyxus-portal-watch
bin/nyxus-postinstall bin/nyxus-pulsed bin/nyxus-quiet-hours bin/nyxus-recover bin/nyxus-restic-backup bin/nyxus-selfcheck
bin/nyxus-session-start bin/nyxus-set-wallpaper bin/nyxus-shell-fallback bin/nyxus-shield bin/nyxus-shieldd bin/nyxus-sound-forge
bin/nyxus-sound.sh bin/nyxus-trash-tidy bin/nyxus-update bin/nyxus-usbwatch-event bin/nyxus-voiced ghostty/config
ghostty/nyxus-ghostty-theme hypr/conf.d/nyxus-hyprland-flair.conf hypr/hypridle.conf hypr/hyprland.conf hypr/hyprlock.conf
hypr/nyxus-palette.css hypr/scripts/nyxus-pulse.sh libexec/nyxus-updater-helper opt/hyprland-0.56.2/README
opt/nyxus/nyxus_agenda.py opt/nyxus/nyxus_app_specs.py opt/nyxus/nyxus_backup.py opt/nyxus/nyxus_battery.py
opt/nyxus/nyxus_chrome.py opt/nyxus/nyxus_clipboard.py opt/nyxus/nyxus_crashd.py opt/nyxus/nyxus_doctor_drift.py
opt/nyxus/nyxus_field.py opt/nyxus/nyxus_netusage.py opt/nyxus/nyxus_palette.py opt/nyxus/nyxus_reminders.py
opt/nyxus/nyxus_screensaver.py opt/nyxus/nyxus_settings_kit.py opt/nyxus/nyxus_updater.py opt/nyxus/nyxus_usb_watch.py
quickshell/Bar.qml quickshell/SetPageAccess.qml quickshell/SetPageAppearance.qml quickshell/SetPageLayerLab.qml
quickshell/SetPageMouse.qml quickshell/SetPagePermissions.qml quickshell/SetPageStation.qml quickshell/SetPageStorage.qml
quickshell/archive-io.py quickshell/clip-io.py quickshell/files-io.py quickshell/nyxus_agenda.py quickshell/nyxus_help_content.py
quickshell/photos-io.py quickshell/recovery-io.py quickshell/screenshot-io.py quickshell/terminal-io.py quickshell/scripts/nyxus-polkit-agent-start
quickshell/sysmon/SmStartup.qml quickshell/updates-io.py quickshell/winbar-probe.py quickshell/Welcome.qml quickshell/firstrun-io.py
rofi/apps-launcher.sh rofi/cheatsheet.sh rofi/nyxus-palette.css rofi/power.sh
quickshell/scripts/check-fonts.py
""".split()
ALSO_READS = {"opt/nyxus/desktop/nyxus_desktop.py": "gtk.css", "quickshell/settings-io.py": "hyprland.conf",
              "quickshell/sysmon-io.py": "hyprland.conf", "opt/nyxus/nyxus_appkit.py": "accent.json"}     # they write another one
IMAGE_ONLY = "iso-builder/profile/airootfs/"      # the image's own programs, except the three in TABLE


def ok(cond, msg, got=""):
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else "\n         got: " + str(got)[-1500:]), flush=True)
    if not cond:
        bad.append(msg)


def sh(*cmd, home=None, env=None, cwd=None, rc=0, **kw):
    e = {"PATH": "%s:/usr/bin" % STUB, "LC_ALL": "C.UTF-8", "TMPDIR": str(WORK), "HOME": str(home or WORK / "nohome"),
         "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t.invalid", "GIT_COMMITTER_NAME": "t",
         "GIT_COMMITTER_EMAIL": "t@t.invalid", "XDG_RUNTIME_DIR": str(WORK / "run"), **(env or {})}
    r = subprocess.run([str(c) for c in cmd], env=e, cwd=cwd or WORK, capture_output=True, text=True, errors="replace", **kw)
    if rc is not None and r.returncode != rc:
        raise AssertionError("%s: exit %s\n%s" % (" ".join(map(str, cmd))[:200], r.returncode, (r.stdout + r.stderr)[-1500:]))
    return r


def script(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(0o755)


def tree_of(home, skip=("/.local/share/nyxus/shell-bak-", "/.local/state/nyxus/apply-shell", "/.cache/")):
    out = {}
    for d, _, names in os.walk(home):
        for n in names:
            p = os.path.join(d, n)
            if not any(s in p for s in skip):
                out[os.path.relpath(p, home)] = os.readlink(p) if os.path.islink(p) else hashlib.sha1(open(p, "rb").read()).hexdigest()
    return out


def changed(before, home):
    now = tree_of(home)
    return sorted(k for k in before.keys() | now.keys() if before.get(k) != now.get(k))


def note(path):
    """A line this kind of file takes as a comment."""
    if path.suffix in (".css", ".rasi", ".qss"):
        return "/* %s */\n" % MARK
    return "# %s\n" % MARK


# ── the person ────────────────────────────────────────────────────────────────────────────────────────────────
SCREENS = [dict(id=0, name="eDP-1", description="Maker Panel 1", width=1920, height=1200, refreshRate=165.0, x=0, y=0, scale=1.0,
                physicalWidth=344, physicalHeight=215, transform=0, disabled=False, mirrorOf="none"),
           dict(id=1, name="HDMI-A-1", description="Maker Desk 2", width=2560, height=1440, refreshRate=144.0, x=1920, y=0, scale=1.0,
                physicalWidth=597, physicalHeight=336, transform=0, disabled=False, mirrorOf="none")]


def screens(which):
    f = WORK / ("screens-%s.json" % hashlib.sha1(json.dumps(which).encode()).hexdigest()[:8])
    f.write_text(json.dumps(which))
    return {"SCREENS": str(f)}


def settle(home, accent=False):
    """Everything in TABLE and SKEL_ONLY gets something of the person's, by the real tool where one runs without a shell."""
    c = home / ".config"
    for f in SKEL_ONLY:
        if not (c / "nyxus" / f).exists():
            (c / "nyxus").mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / "skel/nyxus" / f, c / "nyxus" / f)
    if accent:
        sh("bash", REPO / "bin/nyxus-apply-accent", "urban-neon", home=home)
    sh("python3", REPO / "bin/nyxus-monitor-save", home=home, env=screens(SCREENS))
    sh("bash", REPO / "bin/nyxus-freeform", "off", home=home)
    idle = c / "hypr/hypridle.conf"
    a, b = idle.read_text().split("# ── NYXUS-IDLE-MANAGED:BEGIN", 1)
    idle.write_text(a + "# ── NYXUS-IDLE-MANAGED:BEGIN" + b.replace("timeout    = 600", "timeout    = 4321"))
    with open(c / "hypr/hyprland.conf", "a") as f:
        f.write("\nsource = ~/.config/hypr/conf.d/nyxus-a11y-input.conf\n")
    for rel in TABLE:
        p = c / rel
        if rel not in ("hypr/nyxus-monitors.conf", "hypr/conf.d/nyxus-freeform.conf"):
            p.write_text(p.read_text() + note(p))
    for f in SKEL_ONLY:
        p = c / "nyxus" / f
        p.write_text(p.read_text() + ("\n" if p.suffix == ".json" else note(p)))
    (c / "nyxus/settings.json").write_text('{"look_set": "ice", "kb_layout": "de"}\n')
    for rel in (".config/hypr/walls/mine.png", ".config/kitty/mine.conf", ".config/hypr/conf.d/nyxus-a11y-input.conf",
                ".local/share/sounds/nyxus/login.oga", ".local/bin/my-tool", ".config/systemd/user/mine.service",
                ".local/share/applications/mine.desktop", ".config/mimeapps.list", ".local/share/icons/Mine/index.theme"):
        (home / rel).parent.mkdir(parents=True, exist_ok=True)
        (home / rel).write_text(MARK)
    return {rel: (c / rel).read_bytes() for rel in TABLE}


def survived(home, was, before, route, build_owned=False):
    """Every value of settle() is still there; build_owned: the route also renews what is the build's own."""
    c = home / ".config"
    lost = [r for r, (rule, _) in TABLE.items() if rule == "keep" and (c / r).read_bytes() != was[r].replace(HOME0, os.fsencode(str(home)))]
    ok("hypr/nyxus-monitors.conf" not in lost, route + ": the saved screens are as they were")
    ok(not lost, route + ": every file a person or Settings writes is byte for byte the same", lost)
    lost = [r for r, (rule, _) in TABLE.items() if rule == "merge" and MARK not in (c / r).read_text()]
    ok(not lost, route + ": a renewed file has the person's lines in it", lost)
    idle, main = (c / "hypr/hypridle.conf").read_text(), (c / "hypr/hyprland.conf").read_text()
    ok(idle.count("timeout    = 4321") == 1 and idle.count("NYXUS-IDLE-MANAGED:BEGIN") == 1, route + ": the sleep times are kept")
    ok("\nsource = ~/.config/hypr/conf.d/nyxus-a11y-input.conf\n" in main, route + ": the sticky keys still start (their line in hyprland.conf)")
    mine = [k for k in changed(before, home) if k[len(".config/"):] not in TABLE]
    if build_owned:
        mine = [k for k in mine if k in before and (k.startswith(".config/nyxus/") or "mine" in k.lower() or k.endswith(("my-tool", "login.oga", "a11y-input.conf")))
                or k not in before and not k.startswith((".config/", ".local/bin/", ".local/share/"))]
    ok(not mine, route + ": nothing else of theirs changed", mine)


# ── the routes ────────────────────────────────────────────────────────────────────────────────────────────────
def apply(tree, home, *args, **kw):
    return sh("bash", tree / "tools/apply-shell.sh", *(args or ("--user-only",)), home=home, **kw)


def new_home(name, base):
    h = WORK / name
    sh("cp", "-a", "--reflink=auto", base, h)
    for f in HOLES:                                             # these hold the home folder's own path
        (h / ".config" / f).write_bytes((h / ".config" / f).read_bytes().replace(HOME0, os.fsencode(str(h))))
    return h


def the_list(fresh):
    """1. Every shipped file that a program names is in one of the lists above."""
    ship = {k[len(".config/"):] for k in tree_of(fresh) if k.startswith(".config/") and not k.startswith((".config/quickshell/", ".config/hypr/walls/"))}
    ship |= {str(p.relative_to(SKEL / ".config")) for p in (SKEL / ".config").rglob("*") if p.is_file()} - {"hypr/walls"}
    ship = {f for f in ship if not f.startswith(("quickshell/", "hypr/walls/"))}
    gone = [f for f in TABLE if f not in ship]
    ok(not gone, "every file in TABLE ships", gone)
    skel = {f[len("nyxus/"):] for f in ship if f.startswith("nyxus/")}
    ok(skel == set(SKEL_ONLY), "skel/nyxus: every file is in SKEL_ONLY with its writer", skel ^ set(SKEL_ONLY))
    text = {}
    tracked = subprocess.run(["git", "-C", str(REPO), "ls-files", "-co", "--exclude-standard", "bin", "quickshell", "opt", "libexec", "engine", "applications",
                              "iso-builder/profile/airootfs", "hypr", "rofi", "ghostty"], capture_output=True, text=True, check=True).stdout.splitlines()
    for c in tracked:
        if re.search(r"/tests/|/i18n/|archive/|etc/skel/|\.(png|qsb|svg|md|ttf|oga|jpg)$", c) or not (REPO / c).is_file():
            continue
        data = (REPO / c).read_bytes()
        if b"\0" not in data:
            text[c] = "\n".join(ln for ln in data.decode("utf-8", "replace").splitlines() if not re.match(r"\s*(#|//|\*|--)", ln))
    unknown, words = [], {}
    everything = {c: set(re.findall(r"[\w.-]+", t)) for c, t in text.items()}
    for f in sorted(ship):
        name, folder = f.split("/")[-1], f.split("/")[0]
        plain = name not in ("config", "layout", "style.css", "index.theme")
        exact = re.compile(r"(?<![\w-])" + ("" if plain else re.escape(folder) + r"\W{1,6}") + re.escape(name) + r"(?![\w-])")
        writers = TABLE[f][1] if f in TABLE else SKEL_ONLY.get(name, "") if folder == "nyxus" else ""
        for c, t in text.items():
            if (name in everything[c] or not plain) and exact.search(t):
                words[c] = True
                if c not in READS and c not in writers and not c.startswith(IMAGE_ONLY) and ALSO_READS.get(c) != name and not (c == "hypr/" + name or c == f):
                    unknown.append("%s names %s" % (c, f))
    ok(not unknown, "every program that names a shipped file is in TABLE (it writes it) or READS (it does not)", "\n              ".join(unknown[:12]))
    stale = [c for c in READS if c not in text]
    ok(not stale, "every program in READS exists", stale)


def same_version(settled, was, accent):
    h = new_home("h-same", settled)
    before = tree_of(h)
    r = apply(TREE, h)
    survived(h, was, before, "apply-shell", True)
    ok("nyxus-monitors.conf" in r.stdout and "yours, left as they are" in r.stdout, "apply-shell names what it kept", r.stdout[-800:])
    h = new_home("h-accent", accent[0])
    before = tree_of(h)
    apply(TREE, h)
    survived(h, accent[1], before, "apply-shell with another accent", True)
    apply(NEXT, h)                                              # every file is renewed now, and comes in the shipped colours
    count = lambda top: {f: (top / ".config" / f).read_text().lower().count("2ee6d6") for f in TABLE if (top / ".config" / f).is_file()}
    was_colour, is_colour = count(accent[0]), count(h)
    ok(sum(was_colour.values()) > 5 and was_colour == is_colour, "a new version: the accent somebody chose is still in every file that wears it",
       {f: (was_colour[f], is_colour[f]) for f in was_colour if was_colour[f] != is_colour[f]})
    ok(json.loads((h / ".config/nyxus/accent.json").read_text())["active"] == "urban-neon", "... and is still the chosen one")


def odd_homes(settled, was):
    """A clone without its history (what docs/get.sh makes) on a home this script has not seen, and settings that are links."""
    shallow = WORK / "shallow"
    sh("git", "clone", "-q", "--depth", "1", "--no-checkout", "file://%s" % NEXT, shallow)
    sh("git", "-C", shallow, "sparse-checkout", "set", "--no-cone", *SPARSE)
    sh("git", "-C", shallow, "checkout", "-q", "main")
    h = new_home("h-shallow", settled)
    shutil.rmtree(h / ".local/state/nyxus/apply-shell", ignore_errors=True)
    r = apply(shallow, h)
    c = h / ".config"
    lost = [f for f, (rule, _) in TABLE.items() if rule == "keep" and (c / f).read_bytes() != was[f].replace(HOME0, os.fsencode(str(h)))]
    ok(not lost, "a clone without history: every file of theirs is kept", lost)
    bak = next(h.glob(".local/share/nyxus/shell-bak-*"))
    lost = [f for f, (rule, _) in TABLE.items() if rule == "merge" and (MARK not in (bak / f).read_text() or "new-0152" not in (c / f).read_text())]
    ok(not lost and str(bak) in r.stdout and "hypr/hyprland.conf" in r.stdout, "... the build's own is renewed, the old file is set aside and the person is told where", lost or r.stdout[-900:])
    ok("timeout    = 4321" in (c / "hypr/hypridle.conf").read_text(), "... and the sleep times are in the new file")

    h = new_home("h-links", settled)
    dots = h / "dotfiles"
    dots.mkdir()
    for f in ("kitty/kitty.conf", "hypr/hyprland.conf", "rofi/power.sh"):
        shutil.move(h / ".config" / f, dots / f.replace("/", "-"))
        (h / ".config" / f).symlink_to(dots / f.replace("/", "-"))
    before = tree_of(dots)
    r = apply(NEXT, h)
    ok(not changed(before, dots), "links into a folder of theirs: nothing is written through them", changed(before, dots))
    ok((h / ".config/kitty/kitty.conf").is_symlink() and "hypr/hyprland.conf" in r.stdout.split("your previous files", 1)[0].split("note", 1)[-1],
       "... a file of theirs stays a link, one of the build's is replaced and named", r.stdout[-700:])


def next_version(fresh, settled, was):
    """update-shell, from a clone, to a commit that changes every file in TABLE and one tool."""
    mine = WORK / "clone"
    sh("git", "clone", "-q", "--shared", "--no-checkout", NEXT, mine)
    sh("git", "-C", mine, "sparse-checkout", "set", "--no-cone", *SPARSE)
    sh("git", "-C", mine, "reset", "-q", "--hard", "HEAD~1")
    h = new_home("h-next", settled)
    (h / ".local/bin/nyxus-beat").write_text("#!/bin/sh\n# %s\n" % MARK)          # a program of ours, changed here
    (h / ".config/quickshell/shell.qml").write_text("// %s\n" % MARK)
    plain = new_home("h-plain", fresh)
    before = tree_of(h)
    # update-shell gives apply-shell no options, so the system parts are asked for: this sudo is a stand-in that says yes
    r = sh("bash", mine / "tools/update-shell.sh", home=h, env={"SUDO_YES": "1"})
    survived(h, was, before, "update-shell", True)
    c = h / ".config"
    old = [f for f, (rule, _) in TABLE.items() if rule == "merge" and "new-0152" not in (c / f).read_text()]
    ok(not old, "update-shell: a file that is the build's own is renewed although the person changed it", old)
    ok("new-0152" in (h / ".local/bin/nyxus-freeform").read_text() and "new-0152" in (c / "quickshell/shell.qml").read_text(),
       "update-shell: programs and the shell are renewed")
    bak = next(h.glob(".local/share/nyxus/shell-bak-*"))
    ok(MARK in (bak / "home/.local/bin/nyxus-beat").read_text() if (bak / "home/.local/bin/nyxus-beat").exists() else False,
       "update-shell: a program changed here is set aside")
    ok("nyxus-beat" in r.stdout and "shell.qml" in r.stdout and str(bak) in r.stdout, "... and the person is told which and where", r.stdout[-900:])
    main = (c / "hypr/hyprland.conf").read_text()
    ok("\nbind = SUPER, F12, exec, tail-0152\n" in main and "different in this version" not in r.stdout,
       "update-shell: lines added at the end by the person and by the new version are all there", r.stdout[-900:])
    apply(mine, plain)
    ok("timeout    = 1200" in (plain / ".config/hypr/hypridle.conf").read_text(), "update: sleep times nobody set get the new default")
    old = [f for f in TABLE if (mine / f).is_file() and "new-0152" not in (plain / ".config" / f).read_text()]
    ok(not old, "update: files nobody changed all get the new version", old)

    # what the person changes after the update stays, also when the update is taken back
    keep = (c / "hypr/nyxus-monitors.conf").read_bytes() + b"# later\n"
    (c / "hypr/nyxus-monitors.conf").write_bytes(keep)
    (c / "hypr/conf.d/nyxus-hyprland-fog.conf").write_text("# later\n")
    u = sh("python3", "-I", bak / "keep.py", "undo", bak, home=h, rc=None)
    ok(u.returncode == 0 and (c / "hypr/nyxus-monitors.conf").read_bytes() == keep and (c / "hypr/conf.d/nyxus-hyprland-fog.conf").read_text() == "# later\n",
       "taking the update back leaves what was changed since", u.stdout + u.stderr)
    left = [k for k in changed(before, h) if not k.endswith(("nyxus-monitors.conf", "hyprland-fog.conf"))]
    ok(not left, "... and puts the rest back exactly", left)


def shipped_in_v1(rel):
    """1.0.0's file, or None in a copy that has no history that old."""
    r = subprocess.run(["git", "-C", str(REPO), "cat-file", "blob", V1[rel]], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None


def sleep_times(fresh):
    """Settings > Power > While away: every value it offers, through the same version again, the next version (which has
    another default), and a first update from 1.0.0, where nothing was written down about what is the person's."""
    page = (REPO / "quickshell/SetPagePower.qml").read_text()
    offered = [[int(x) for x in re.search(r"idleOptions\((?:page\.\w+ \? )?\[([\d, ]+)\][^\n]*page\.idle%sSecs\)" % n, page).group(1).split(",")] for n in ("Dim", "Dpms", "Suspend")]
    usual = (300, 600, 0)
    ok(all(len(o) > 4 for o in offered) and 900 in offered[1] and all(u in o for u, o in zip(usual, offered)), "the values Settings > Power offers were found", offered)
    at = page.index("function hypridleManagedBlock(v) {")
    js = page[at:page.index("\n    }\n", at) + 6] + ("\nprocess.stdout.write(JSON.stringify(JSON.parse(process.argv[1]).map(v => hypridleManagedBlock({dim: v[0], dpms: v[1], suspend: v[2]}))));")
    every = list(itertools.product(*offered))
    blocks = dict(zip(every, json.loads(sh("node", "-e", js, json.dumps(every)).stdout)))
    mark, v1 = re.compile(r"# ── NYXUS-IDLE-MANAGED:BEGIN.*NYXUS-IDLE-MANAGED:END[^\n]*\n", re.S), shipped_in_v1("hypr/hypridle.conf")
    now, nxt = (TREE / "hypr/hypridle.conf").read_text(), (NEXT / "hypr/hypridle.conf").read_text()
    put = lambda text, v: mark.sub(lambda _: blocks[v], text)

    def real(v):
        h, bad_ones = new_home("h-idle-%d-%d-%d" % v, fresh), []
        f = h / ".config/hypr/hypridle.conf"
        f.write_text(put(f.read_text(), v))
        runs = [("same version", TREE, None), ("next version", NEXT, None)] + ([("from 1.0.0", TREE, v1)] if v1 else [])
        if v[1] == 900:                                         # the one an older version shipped: longer
            runs[2:2] = [("back again", TREE, None)]
            runs += [("the one after", NEXT, None)]
        for what, tree, old in runs:
            if old:
                shutil.rmtree(h / ".local/state/nyxus/apply-shell")
                f.write_text(put(old, v))
            apply(tree, h)
            if f.read_text() != put((tree / "hypr/hypridle.conf").read_text(), v):
                bad_ones.append((what, v, re.findall(r"\n\s*timeout\s*=\s*(\d+)", f.read_text())))
        shutil.rmtree(h)
        return bad_ones

    ones = sorted({tuple(x if i == n else u for i, u in enumerate(usual)) for n, o in enumerate(offered) for x in o})
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        wrong = [b for got in pool.map(real, ones) for b in got]
    ok(not wrong, "apply-shell: each of the %d values stays, 900 too: same version, next version, from 1.0.0" % len(ones), wrong)

    keep, wrong = {"__name__": "keep"}, []                       # all of them together, in the part that merges
    exec((REPO / "tools/apply-shell.sh").read_text().split("<<'KEEP_PY'\n", 1)[1].split("\nKEEP_PY\n", 1)[0], keep)
    olds = [text.encode() for text in (v1, now) if text]
    for v in every:
        for what, text, new, versions, last in [("same", now, now, [now.encode()], now.encode()), ("next", now, nxt, [now.encode()], now.encode())] + (
                [("from 1.0.0", v1, now, olds, None)] if v1 else []):
            got = keep["merge"](put(text, v).encode(), new.encode(), versions, last)
            if not got or got[1] or got[0].decode() != put(new, v):
                wrong.append((what, v))
    ok(not wrong, "all %d choices of dim, screen off and sleep are kept: same version, next version, from 1.0.0" % len(every), wrong[:8])
    if not v1:
        print("  skip   1.0.0's files are not in this copy's history")
        return
    h = new_home("h-v1", fresh)                                 # nobody can say if 900 was chosen: it stays, the rest is new
    shutil.rmtree(h / ".local/state/nyxus/apply-shell")
    f, main = h / ".config/hypr/hypridle.conf", h / ".config/hypr/hyprland.conf"
    f.write_text(v1)
    mine = "\n# sticky keys\nsource = ~/.config/hypr/conf.d/nyxus-a11y-input.conf\nbind = SUPER, F9, exec, mytool\n"
    main.write_text(shipped_in_v1("hypr/hyprland.conf") + mine)
    r = apply(TREE, h)
    old_block = mark.search(v1).group(0)
    ok(f.read_text() == mark.sub(lambda _: old_block, now), "from 1.0.0 with nothing changed: its times stay, the rest of the file is new")
    text, new = main.read_text(), (TREE / "hypr/hyprland.conf").read_text()
    ok(mine in text and text.replace(mine, "", 1) == new and "are different in this version" not in r.stdout,
       "from 1.0.0 with lines added at the end of hyprland.conf: they stay, and all of the new version is there", r.stdout[-600:])
    ok(text.rstrip().endswith(new.rstrip()[-200:]), "... and the permission line that has to be the last is the last")


def fails_half_way(settled):
    def fail(name, prepare, *args, env=None):
        h = new_home("h-fail-" + name, settled)
        after = prepare(h)
        before = tree_of(h)
        r = apply(NEXT, h, *args, rc=None, env=env)
        if after:
            after()
        ok(r.returncode != 0, "apply-shell fails when %s" % name, r.stdout[-300:])
        ok(not changed(before, h), "... and every file is as it was, the screens too", changed(before, h))
        ok(not list(h.glob(".config/.nyxus-quickshell*")), "... and no half copy is left")

    def no_writing(h):
        d = h / ".config/wlogout"
        d.chmod(0o555)
        return lambda: d.chmod(0o755)

    def folder(h):
        (h / ".config/wlogout/layout").unlink()
        (h / ".config/wlogout/layout").mkdir()
        (h / ".config/wlogout/layout/x").write_text(MARK)

    if os.geteuid():
        fail("a folder cannot be written", no_writing)
    fail("a folder stands where a file belongs", folder)
    fail("the system part fails", lambda h: None, "--dev", env={"SUDO_YES": "1", "SUDO_FAIL": "install"})

    for name in ("terminal", "pipe"):                           # the window or the reader goes away while it writes
        h = new_home("h-closed-" + name, settled)
        before = tree_of(h)
        env = {"PATH": "%s:/usr/bin" % STUB, "HOME": str(h), "LC_ALL": "C.UTF-8", "TMPDIR": str(WORK)}
        ours, theirs = pty.openpty() if name == "terminal" else os.pipe()
        p = subprocess.Popen(["setsid", "--ctty", "--wait", "bash", str(NEXT / "tools/apply-shell.sh"), "--user-only"] if name == "terminal" else
                             ["bash", str(NEXT / "tools/apply-shell.sh"), "--user-only"], stdin=theirs if name == "terminal" else subprocess.DEVNULL,
                             stdout=theirs, stderr=theirs, cwd=WORK, env=env)
        os.close(theirs)
        os.set_blocking(ours, False)
        end = time.time() + 40
        while time.time() < end and p.poll() is None and not list(h.glob(".local/share/nyxus/shell-bak-*/changed.json")):
            try:
                os.read(ours, 65536)
            except OSError:
                time.sleep(0.001)
        os.close(ours)
        rc = p.wait(60)
        end = time.time() + 20
        while time.time() < end and not list(h.glob(".local/share/nyxus/shell-bak-*/changed.json.undone")):
            time.sleep(0.02)
        ok(rc != 0 and not changed(before, h), "a closed %s in the middle: everything is put back" % name, (rc, changed(before, h)[:5]))

    h = new_home("h-it's \"$5\" `x`", settled)                   # what RESTORE.txt says works for any folder name
    shutil.rmtree(h / ".local/state/nyxus/apply-shell")
    before = tree_of(h)
    apply(NEXT, h)
    line = next(ln for ln in next(h.glob(".local/share/nyxus/shell-bak-*/RESTORE.txt")).read_text().splitlines() if "keep.py" in ln)
    r = sh("bash", "-c", line, home=h, rc=None)
    ok(r.returncode == 0 and not changed(before, h), "the command in RESTORE.txt puts everything back, in a folder with quotes and $ in its name", r.stdout + r.stderr)
    ok(not (h / ".local/state/nyxus/apply-shell").exists(), "... and the record of that run is gone with it")
    apply(NEXT, h)
    old = [f for f, (rule, _) in TABLE.items() if rule == "merge" and "new-0152" not in (h / ".config" / f).read_text()]
    ok(not old, "... so the next update renews what it has to", old)

    h = new_home("h-kill", settled)
    before, where = tree_of(h), []
    for wait in (0.0, 0.03, 0.1, 0.25):                                                  # stopped while it writes
        for b in h.glob(".local/share/nyxus/shell-bak-*"):
            shutil.rmtree(b)
        (h / ".config/rofi/power.sh").write_text("older\n")
        for f in (h / ".local/bin").glob("nyxus-*"):
            f.write_text("older\n")
        before = tree_of(h)
        p = subprocess.Popen(["bash", str(NEXT / "tools/apply-shell.sh"), "--user-only"], start_new_session=True, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, cwd=WORK, env={"PATH": "%s:/usr/bin" % STUB, "HOME": str(h), "LC_ALL": "C.UTF-8", "TMPDIR": str(WORK)})
        end = time.time() + 40
        while time.time() < end and p.poll() is None and not list(h.glob(".local/share/nyxus/shell-bak-*/changed.json")):
            time.sleep(0.002)
        time.sleep(wait)
        if p.poll() is None:
            os.killpg(p.pid, signal.SIGTERM)
        out = p.communicate(timeout=60)[0].decode("utf-8", "replace")
        where.append((p.returncode, changed(before, h) if p.returncode else []))
        ok(p.returncode == 0 or not where[-1][1], "stopped %.2f s into the writing (exit %s): everything is as it was" % (wait, p.returncode), str(where[-1][1][:5]) + out[-600:])


def nyxus_get(settled, was):
    h = new_home("h-get", settled)
    before = tree_of(h)
    sh("bash", REPO / "bin/nyxus-get", home=h)
    sh("bash", REPO / "bin/nyxus-get", home=h, cwd=h)
    ok(not changed(before, h), "nyxus-get writes nothing into a home", changed(before, h))


def box(home, *cmd, extra=(), **kw):
    """In a private view: HOME is /home/tester, /etc has only what is needed, no network, no /tmp of ours."""
    etc = WORK / "etc"
    return sh("bwrap", "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64",
              "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--tmpfs", "/run", "--bind", etc, "/etc", "--bind", home, "/home/tester",
              "--ro-bind", REPO, "/repo", "--ro-bind", STUB, "/stub", "--unshare-net", "--unshare-pid", "--die-with-parent", *extra,
              "--setenv", "HOME", "/home/tester", "--setenv", "PATH", "/stub:/repo/bin:/usr/bin", "--setenv", "XDG_RUNTIME_DIR", "/run", "--chdir", "/", *cmd, **kw)


def recover_and_restore(settled, was):
    h = new_home("h-recover", settled)
    before = tree_of(h)
    names = ("nyxus-keyring", "nyxus-tools", "nyxus-settings-defaults", "nyxus-apps", "nyxus-shell")      # installed as packages, like after an update
    for n in names:
        script(WORK / "var-recover/lib/pacman/local" / (n + "-1-1") / "desc", "x\n")
        script(WORK / "var-recover/lib/pacman/local" / (n + "-1-1") / "files", "x\n")
    script(WORK / "pacman-recover", '#!/bin/sh\ncase "$*" in "-Sl nyxus") printf "nyxus %s 1-1 [installed]\\n" ' + " ".join(names) + ' ;; -Sp*) echo file:///etc/passwd ;; -Qlpq*) echo /usr/ ;; esac\n')
    script(WORK / "sudo-runs", '#!/bin/sh\nexec "$@"\n')
    r = box(h, "bash", "/repo/bin/nyxus-recover", "reinstall", rc=None,
            extra=("--ro-bind", WORK / "sudo-runs", "/usr/bin/sudo", "--ro-bind", WORK / "pacman-recover", "/usr/bin/pacman",
                   "--tmpfs", "/usr/local", "--ro-bind", REPO / "libexec/nyxus-updater-helper", "/usr/local/libexec/nyxus-updater-helper", "--bind", WORK / "var-recover", "/var"))
    ok("Re-installing" in r.stdout and not changed(before, h), "nyxus-recover reinstall touches no home", r.stdout[-300:] + r.stderr[-300:])
    box(h, "bash", "/repo/bin/nyxus-recover", "reset-settings")
    aside = [k for k in changed(before, h) if k != ".config/nyxus/settings.json"]
    ok(len(aside) == 1 and "settings.json.bak-reset-" in aside[0] and (h / aside[0]).read_text() == '{"look_set": "ice", "kb_layout": "de"}\n',
       "nyxus-recover reset-settings takes only settings.json, on purpose, and keeps it beside", aside)

    h = new_home("h-restore", settled)
    dest = WORK / "drive"
    dest.mkdir()
    (h / ".config/nyxus/backup.json").write_text(json.dumps({"targets": {"r": {"kind": "ssh", "host": "h", "path": str(dest)}}, "sets": ["settings"], "extra_sources": []}))
    tool = REPO / "bin/nyxus-backup"
    sh("python3", tool, "run", "--set", "settings", "--json", home=h, env={"USER": "tester"}, rc=None)
    later = b"monitor = , preferred, auto, 2\n"
    (h / ".config/hypr/nyxus-monitors.conf").write_bytes(later)
    r = sh("python3", tool, "restore", "settings", "--from", "r", "--in-place", "--yes", "--json", home=h, env={"USER": "tester"}, rc=None)
    ok((h / ".config/hypr/nyxus-monitors.conf").read_bytes() == was["hypr/nyxus-monitors.conf"], "nyxus-backup restore brings back the saved screens (that is what it is for)", r.stdout + r.stderr)
    r = sh("python3", tool, "undo", "--json", home=h, env={"USER": "tester"}, rc=None)
    ok((h / ".config/hypr/nyxus-monitors.conf").read_bytes() == later, "... and undo gives back the ones from before the restore", r.stdout + r.stderr)


def first_sign_in(was_dir):
    """The image's skeleton on four kinds of screens, then a choice in Settings, then every sign-in after that."""
    first = ROOTFS / "usr/local/bin/nyxus-first-scale"
    laptop4k = dict(SCREENS[0], width=3840, height=2400, refreshRate=60.0)
    kinds = {"one 1920x1200 laptop": ([SCREENS[0]], {}), "a laptop and a second monitor": (SCREENS, {}),
             "a 4K laptop": ([laptop4k], {"desc:Maker Panel 1": 2.133333}),
             "a 4K screen that gives no size": ([dict(laptop4k, name="HDMI-A-1", physicalWidth=0, physicalHeight=0)], {})}
    for source, top in (("the image", SKEL), ("apply-shell", was_dir)):
        for n, (what, (mons, want)) in enumerate(kinds.items()):
            h = WORK / ("h-first-%s-%d" % (source[-5:], n))
            conf = h / ".config/hypr/nyxus-monitors.conf"
            conf.parent.mkdir(parents=True)
            shutil.copy(top / ".config/hypr/nyxus-monitors.conf", conf)
            starts = "exec-once = nyxus-first-scale" in conf.read_text().splitlines()
            sh("python3", "-I", first, home=h, env=screens(mons))
            got = {ln.split("=", 1)[1].split(",")[0].strip(): float(ln.split(",")[3]) for ln in conf.read_text().splitlines()
                   if ln.startswith("monitor") and not ln.split("=", 1)[1].strip().startswith(",")}
            rest = conf.read_text().splitlines()[-1]
            ok(starts and got == want and rest == "monitor = , preferred, auto, 1", "first sign-in from %s, %s: %s" % (source, what, want or "100 %"), (starts, got, rest))
            sh("python3", REPO / "bin/nyxus-monitor-save", home=h, env=screens([dict(m, scale=1.25) for m in mons]))
            kept = conf.read_bytes()
            sh("python3", "-I", first, home=h, env=screens(mons))
            ok(conf.read_bytes() == kept and b"1.25" in kept, "... and what Settings saved then is still there at the next sign-in")
    ok(os.access(was_dir / ".local/bin/nyxus-first-scale", os.X_OK), "apply-shell brings the program the screen file starts")

    h = WORK / "h-skel"
    sh("cp", "-a", SKEL, h)
    hook = "/repo/iso-builder/profile/airootfs/etc/nyxus-firstboot.d/06-config-home-paths.sh"
    root = ("--unshare-user", "--uid", "0", "--gid", "0")
    r = box(h, "bash", hook, extra=root)
    ok("@NYXUS_HOME@" not in (h / ".config/qt6ct/qt6ct.conf").read_text() and "/home/tester/" in (h / ".config/qt6ct/qt6ct.conf").read_text(), "the first start fills in the home folder", r.stdout + r.stderr)
    was = settle(h)
    (h / ".nyxus").mkdir()
    (h / ".nyxus/.bootstrapped").write_text("an older stamp\n")
    before = tree_of(h)
    box(h, "bash", hook, extra=root)
    box(h, "bash", "/repo/bin/nyxus-bootstrap", rc=None, timeout=60)
    sh("python3", "-I", first, home=h, env=screens(SCREENS))
    left = [k for k in changed(before, h) if not k.startswith(".nyxus/")]
    ok(not left, "signing in again after a new image changes nothing", left)
    apply(TREE, h)
    survived(h, was, before, "an account from the image, then apply-shell", True)


def packages(settled, was):
    """The packages that bring settings, made from this tree and installed twice by the real pacman into a scratch root."""
    need = [c for c in ("pacman", "fakeroot", "bsdtar") if not shutil.which(c)]
    if need:
        print("  skip   packages: no " + ", ".join(need))
        return
    root, src = WORK / "root", WORK / "src"
    for d in ("var/lib/pacman", "var/cache", "home"):
        (root / d).mkdir(parents=True)
    h = new_home("root/home/tester", settled)
    before = tree_of(h)
    src.mkdir()
    (src / "nyxus").symlink_to(REPO)
    skel_backup = " ".join("etc/skel/.config/nyxus/" + p.name for p in (REPO / "skel/nyxus").iterdir() if p.is_file())
    (WORK / "nohooks").mkdir()
    (WORK / "pacman.conf").write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n")

    def install(ver, edit=None):
        built = []
        for name in ("nyxus-settings-defaults", "nyxus-shell"):
            pkg = WORK / ("pkg-%s-%s" % (name, ver))
            code = ('set -e; startdir="$1"; srcdir="$2"; pkgdir="$3"; mkdir -p "$pkgdir"; source "$4"\n'
                    '[[ "$pkgname" != nyxus-settings-defaults ]] || backup+=(%s)\n(package) >&2\nprintf "%%s\\n" "${backup[@]}"\n' % skel_backup)
            backup = sh("bash", "-c", code, "_", REPO / "packaging", src, pkg, REPO / "packaging" / name / "PKGBUILD", cwd=src).stdout.split()
            out = [p.relative_to(pkg).parts[0] for p in pkg.iterdir()]
            ok(set(out) <= {"etc", "usr"}, "%s has nothing under /home" % name, out)
            if edit:
                edit(pkg)
            (pkg / ".PKGINFO").write_text("pkgname = %s\npkgver = %s-1\npkgdesc = t\nbuilddate = 1\nsize = 1\narch = any\n" % (name, ver) + "".join("backup = %s\n" % b for b in backup))
            tar = WORK / ("%s-%s-1-any.pkg.tar" % (name, ver))
            sh("bsdtar", "-cf", tar, ".PKGINFO", *sorted(p.name for p in pkg.iterdir() if p.name != ".PKGINFO"), cwd=pkg)
            built.append(tar)
        return sh("fakeroot", "pacman", "--config", WORK / "pacman.conf", "--root", root, "--dbpath", root / "var/lib/pacman", "--cachedir", root / "var/cache",
                  "--logfile", "/dev/null", "--hookdir", WORK / "nohooks", "--noconfirm", "--noscriptlet", "-Udd", *built)

    install("1")
    accent, sound = root / "etc/skel/.config/nyxus/accent.json", root / "etc/skel/.config/nyxus/sound.conf"
    accent.write_text(accent.read_text() + "\n")

    def second(pkg):
        for f in ("accent.json", "sound.conf"):
            p = pkg / "etc/skel/.config/nyxus" / f
            if p.exists():
                p.write_text(p.read_text() + "\n\n")
    mine = accent.read_bytes()
    install("2", second)
    ok(accent.read_bytes() == mine and accent.with_name("accent.json.pacnew").exists(), "pacman: a skeleton file an admin edited is kept, the new one is .pacnew beside it")
    ok(sound.read_text().endswith("\n\n"), "pacman: one nobody edited is renewed")
    ok((root / "usr/bin/nyxus-first-scale").exists(), "the packages bring nyxus-first-scale, which a new account's screen file starts")

    for name in ("nyxus-settings-defaults", "nyxus-shell"):           # the scripts pacman runs, with the scratch root as /
        code = "source /repo/packaging/%s/%s.install; " % (name, name)
        view = ("--bind", root / "etc", "/etc", "--bind", root / "var", "/var", "--unshare-user", "--uid", "0", "--gid", "0")
        r = box(h, "bash", "-c", code + "post_install", extra=view, rc=None)
        ok(r.returncode == 0, name + ": its install script runs", r.stdout + r.stderr)
        if name == "nyxus-settings-defaults":
            wants = lambda: sorted(str(p.relative_to(root / "etc")) for p in (root / "etc/systemd/user").rglob("*.wants/*"))
            on = wants()
            unit = next((Path(p).name for p in on), None)
            if unit:
                box(h, "systemctl", "--global", "disable", unit, extra=view, rc=None)
            off = wants()
            box(h, "bash", "-c", code + "post_upgrade", extra=view, rc=None)
            ok(unit and off != on and wants() == off, "a unit switched off for everybody stays off after an update", (unit, on, off, wants()))
        else:
            box(h, "bash", "-c", code + "post_upgrade", extra=view, rc=None)
    ok(not changed(before, h), "the packages change nothing in a home that is there", changed(before, h))


def prepare():
    script(STUB / "sudo", '#!/bin/bash\n[[ "${SUDO_YES:-}" ]] || exit 1\n[[ "${SUDO_FAIL:-}" && "$*" == *"${SUDO_FAIL}"* ]] && exit 7\nexit 0\n')
    script(STUB / "hyprctl", '#!/bin/bash\ncase "$*" in *monitors*) [[ "${SCREENS:-}" ]] && exec cat "$SCREENS"; echo "[]" ;; version) echo "Hyprland 0.56.2 built" ;; *) echo ok ;; esac\n')
    script(STUB / "Hyprland", '#!/bin/sh\necho "Hyprland 0.56.2 built"\n')
    script(STUB / "qs", "#!/bin/sh\necho Quickshell 0.3.2\n")
    script(STUB / "ssh", '#!/bin/sh\nwhile [ "$1" = "-o" ]; do shift 2; done\nshift\nexec sh -c "$*"\n')
    for n in ("notify-send", "gsettings", "fc-cache", "gtk-update-icon-cache", "cava", "dunstctl", "swaync-client", "pkill", "pgrep"):
        script(STUB / n, "#!/bin/sh\nexit 0\n")
    (WORK / "run").mkdir()
    (WORK / "etc").mkdir()
    (WORK / "etc/passwd").write_text("root:x:0:0::/root:/bin/bash\ntester:x:%d:%d::/home/tester:/bin/bash\n" % (max(os.getuid(), 1000), max(os.getgid(), 1000)))
    (WORK / "etc/group").write_text("root:x:0:\ntester:x:%d:\n" % max(os.getgid(), 1000))
    (WORK / "etc/pacman.conf").write_text("[options]\n[nyxus]\nServer = file:///nowhere\n")

    # The tree that is applied: this checkout with its history, without most of the pictures and the QML nobody asks about here.
    sh("git", "clone", "-q", "--shared", "--no-checkout", REPO, TREE)
    sh("git", "-C", TREE, "sparse-checkout", "set", "--no-cone", *SPARSE)
    sh("git", "-C", TREE, "checkout", "-q", "--detach", sh("git", "-C", REPO, "rev-parse", "HEAD").stdout.strip())
    sh("git", "-C", TREE, "checkout", "-q", "-B", "main")
    if sh("git", "-C", REPO, "status", "--porcelain", "-uno").stdout.strip():      # not committed yet: what is here now
        for rel in sh("git", "-C", REPO, "diff", "--name-only", "--diff-filter=AM", "HEAD").stdout.split():
            if (TREE / rel).exists():
                shutil.copy(REPO / rel, TREE / rel)
        sh("git", "-C", TREE, "commit", "--allow-empty", "-qam", "work")
    # The version after it: every file in TABLE, one tool and the shell are different.
    sh("git", "clone", "-q", "--shared", "--no-checkout", TREE, NEXT)
    sh("git", "-C", NEXT, "sparse-checkout", "set", "--no-cone", *SPARSE)
    sh("git", "-C", NEXT, "checkout", "-q", "main")
    for rel in TABLE:
        if (NEXT / rel).is_file():
            new = "/* new-0152 */\n" if rel.endswith((".css", ".rasi", ".qss")) else "# new-0152\n"
            (NEXT / rel).write_text(new + (NEXT / rel).read_text())
    idle = NEXT / "hypr/hypridle.conf"                          # another default, and new lines where people add theirs
    a, b = idle.read_text().split("# ── NYXUS-IDLE-MANAGED:BEGIN", 1)
    idle.write_text(a + "# ── NYXUS-IDLE-MANAGED:BEGIN" + b.replace("timeout    = 600", "timeout    = 1200"))
    for rel, new in (("hypr/hyprland.conf", "\nbind = SUPER, F12, exec, tail-0152\n"), ("bin/nyxus-freeform", "# new-0152\n"), ("rofi/power.sh", "# new-0152\n"), ("wlogout/layout", "\n"), ("quickshell/shell.qml", "// new-0152\n")):
        (NEXT / rel).write_text((NEXT / rel).read_text() + new)
    sh("git", "-C", NEXT, "commit", "-qam", "next")

    # The image's skeleton, by build-iso.sh's own lines.
    build = (REPO / "iso-builder/build-iso.sh").read_text()
    lines = build[build.index('if [[ -d "${REPO_ROOT}/hypr" ]]; then\n    rsync'):build.index("# F-D3-16: Settings")]
    lines = lines.replace("--exclude 'walls/live/'", "--exclude 'walls/'")
    stage = WORK / "stage"
    shutil.copytree(ROOTFS / "etc/skel", stage / "airootfs/etc/skel", symlinks=True)
    (stage / "airootfs/usr/local/bin").mkdir(parents=True)
    shutil.copy(ROOTFS / "usr/local/bin/nyxus-first-scale", stage / "airootfs/usr/local/bin")
    sh("bash", "-c", 'set -euo pipefail\ndie() { echo "DIE: $*"; exit 9; }\nlog() { :; }\n' + lines,
       env={"STAGE": str(stage), "PROFILE_SRC": str(REPO / "iso-builder/profile"), "REPO_ROOT": str(REPO)})
    os.rename(stage / "airootfs/etc/skel", SKEL)


def main():
    t0 = time.time()
    prepare()
    fresh, settled, coloured = WORK / "h-fresh", WORK / "h-settled", WORK / "h-coloured"
    fresh.mkdir()
    apply(TREE, fresh)
    ok(all((fresh / ".config" / f).is_file() for f in TABLE), "apply-shell into an empty home brings every file in TABLE", [f for f in TABLE if not (fresh / ".config" / f).is_file()])
    for h in (settled, coloured):
        sh("cp", "-a", "--reflink=auto", fresh, h)
        for old in h.glob(".local/share/nyxus/shell-bak-*"):
            shutil.rmtree(old)
    was, accent = settle(settled), (coloured, settle(coloured, accent=True))
    jobs = {"the list": (the_list, fresh), "same version": (same_version, settled, was, accent), "odd homes": (odd_homes, settled, was), "next version": (next_version, fresh, settled, was),
            "sleep times": (sleep_times, fresh),
            "failing": (fails_half_way, settled), "nyxus-get": (nyxus_get, settled, was), "recover, restore": (recover_and_restore, settled, was),
            "first sign-in": (first_sign_in, fresh), "packages": (packages, settled, was)}
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for name, job in {n: pool.submit(*j) for n, j in jobs.items()}.items():
            try:
                job.result()
            except Exception:
                ok(False, name + ": the route could not be run", traceback.format_exc())
    print("%d failed, %.0f s" % (len(bad), time.time() - t0))
    return 1 if bad else 0


if __name__ == "__main__":
    try:
        rc = main()
    finally:
        subprocess.run(["chmod", "-R", "u+w", str(WORK)])
        shutil.rmtree(WORK, ignore_errors=True)
    sys.exit(rc)
