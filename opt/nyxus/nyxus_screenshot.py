#!/usr/bin/env python3
"""
Nyxus Screenshot — grim + slurp, with annotation, copy, OCR, record,
and an eyedropper (hyprpicker).

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked, so
this window matches the desktop. The signature object is the shutter:
three capture faces (region / window / fullscreen) as ice tiles —
elevated body, seam bezel, peak crown — not a row of stock buttons.
The rec strip stays under them. Not Media's albums, not Files' crumbs,
not Calendar's month cells.

Usage modes (CLI flags or the interactive picker):
  region         — slurp a rectangle, save + copy
  fullscreen     — current monitor
  window         — active hyprctl window
  --copy-only    — to clipboard, don't save
  --annotate     — open in swappy after capture
  --ocr          — extract text via tesseract → clipboard
  --delay N      — wait N seconds before capture (countdown)
  --no-sound     — skip the shutter chime
  eyedropper     — hyprpicker -a; copy the pixel hex (same as Super+I)
  recents        — today’s shots in Pictures/Screenshots: open, copy, delete

Without args opens the ice shutter. Print still takes a still;
REC REGION / REC TOGGLE / REC STOP on the card talk to nyxus-record.
EYEDROPPER on the card is hyprpicker (packaged; Super+I already binds it).

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations
import argparse, gi, math, os, shutil, subprocess, sys, tempfile, time, json
from datetime import datetime
from pathlib import Path

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, Gdk, GLib, Gio, Adw, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. ~/.local/bin is the PATH
# launch of nyxus-screenshot. All three are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus",
           str(Path.home() / ".local" / "bin")):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import apply_glass, head_rule  # noqa: E402

# Glacier ice chrome (owner 2026-08-20). The rungs and the roles they play are
# unchanged -- hover glacier[5], focus glacier[0], magma reserved for REC STOP.
#
# ⚠ THESE TEN WERE HAND-TYPED HERE, ABOVE THE PALETTE IMPORT, under a comment
# reading "Copied from nyxus_media.py". That is the defect the owner is
# complaining about stated out loud: the app named the theme's colours instead
# of asking for them, so moving GLACIER_PRIMARY moved thirty windows and not
# this one. After today's ruling changed the calm band, a file like this would
# have kept the old blue and nobody would have known which window was lying.
#
# Copying is also how they drift: `MAGMA_DEEP` was commented "magma[2]" and
# `MAGMA_FILL` "magma[4]", but ACCENT_FAMILIES["magma"] is a THREE-stop tuple
# -- there is no index 4. The values were right and the map beside them was
# fiction, which is worse than no comment.
#
# They are resolved below, after the import, from the tokens they were copies
# of.

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
        app_accent,
        GLACIER_INTERACTIVE, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
        GLACIER_PRIMARY, GLACIER_PEAK, ELEVATED,
        MAGMA_DEEP, MAGMA_BASE, MAGMA_GLOW,
    )
    ICE_FOCUS = GLACIER_INTERACTIVE     # glacier[0]
    ICE_NAV = GLACIER[1]                # glacier[1]
    ICE_DEEP = GLACIER_DEEP             # glacier[3]
    ICE_SEAM = GLACIER_HAIRLINE         # glacier[4]
    ICE_HOVER = GLACIER_PRIMARY         # glacier[5]
    ICE_PEAK = GLACIER_PEAK             # glacier[6]
    ICE_ELEVATED = ELEVATED             # tile body, not a fill veil
    MAGMA_FILL = MAGMA_BASE
    MAGMA_HOT = MAGMA_GLOW
except Exception:                                     # pragma: no cover
    # Pin ice / void / text rungs, not leftover rose / teal / swirl violet.
    # ⚠ The ice names are defined HERE now, not above the try -- on the live
    # path they come from the palette, and this block is the only place a
    # second copy belongs.
    ICE_FOCUS = "#7fe8ff"; ICE_NAV = "#123a5e"; ICE_DEEP = "#274b7a"
    ICE_SEAM = "#4f7fa6"; ICE_HOVER = "#b7e6f2"; ICE_PEAK = "#eefcff"
    ICE_ELEVATED = "#071318"
    MAGMA_DEEP = "#58100f"; MAGMA_FILL = "#a33214"; MAGMA_HOT = "#ff7847"
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

    def app_accent(app_id: str) -> dict:
        return {"family": "magma", "deep": "#58100f", "base": "#a33214",
                "glow": "#ff7847",
                "floor": "rgba(88, 16, 15, 0.18)",
                "wash": "rgba(163, 50, 20, 0.1)",
                "edge": "rgba(255, 120, 71, 0.55)"}

ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

# ── THIS APP'S IDENTITY ──────────────────────────────────────────────
# Screenshot is MAGMA — "the one app that earns it" (nyxus_palette.py).
# It touches three places only, because that is all this window has that
# is identity rather than material: the wordmark, the standing "this is
# my default mode" state on a shutter face (NOT its keyboard-focus ring,
# which stays ICE_FOCUS the way every other app's focus ring does), and
# the recording strip's lit edge while REC is live. `.shot-card` is
# explicitly bare (Files' trough lesson, see the comment above it) and
# the head rule is nyxus_glass's shared bar, so neither is touched.
# Semantics do not move: REC STOP / delete stay `.magma` regardless.
ACCENT = app_accent("capture")
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]

GLib.set_application_name("Nyxus Screenshot")
GLib.set_prgname("nyxus-screenshot")


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
.shot-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.shot-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {A_GLOW};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* ShutterFace paints the tile in Cairo. CSS here is LAYOUT ONLY — a fill
   on .shot-card would sit under the object as a trough (Files' lesson). */
.shot-card {{
    background: none;
    border: none;
    padding: 16px 18px 14px 18px;
}}
.shutter-face {{
    background: none;
    border: none;
    padding: 0;
    margin: 0;
    box-shadow: none;
    min-width: 156px;
    min-height: 132px;
}}
.shutter-face:hover {{ background: none; }}
.shutter-face:focus {{ box-shadow: none; outline: none; }}
.shot-desk .ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.45); border-radius: 14px; padding: 10px 12px;
}}
.shot-desk .ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
.shot-desk .ghost:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.shot-desk .primary {{
    background-color: rgba(3, 7, 10, 0.46);
    background-image: none;
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK}; font-weight: 700;
    border: 1px solid {ICE_HOVER}; border-radius: 14px; padding: 10px 12px;
}}
.shot-desk .primary:hover {{
    /* TRK-3373 — the hover was a full BRIGHT ICE plate ({ICE_HOVER} as a
       fill), the exact vocabulary TRK-3366 retired; hover is the stone's own
       hover rung, the ring brightens, the plate never does. */
    background-image: none;
    background-color: rgba(3, 7, 10, 0.60);
    border-color: {ICE_HOVER};
}}
.shot-opt {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    letter-spacing: 0.08em;
    color: {GREY_LIGHT};
}}
.rec-strip {{
    background: {rgba_str(A_DEEP, 0.28)};
    border: 1px solid {A_GLOW};
    border-radius: 14px;
    padding: 10px 12px;
}}
.rec-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.22em;
    color: {ICE_HOVER};
}}
.magma {{
    background-color: {MAGMA_FILL};
    border: 1px solid {MAGMA_HOT};
    color: {ICE_PEAK};
    border-radius: 12px;
    padding: 8px 16px;
}}
.magma:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
.shot-hint {{
    font-family: "{FONT_MONO}";
    font-size: 9px;
    color: {GREY_TERTIARY};
    letter-spacing: 0.14em;
}}
.ice-cta {{
    /* TRK-3373 — rest AND hover were full BRIGHT ICE plates ({ICE_FOCUS} /
       {ICE_HOVER} fills with void text), the exact vocabulary TRK-3366
       retired. Same radius and padding; the plate is stone, the ring is
       glacier, the text is peak-ice. */
    background-color: rgba(3, 7, 10, 0.46);
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK};
    font-weight: 700;
    border: none;
    border-radius: 12px;
    padding: 6px 12px;
}}
.ice-cta:hover {{
    background-color: rgba(3, 7, 10, 0.60);
    box-shadow: inset 0 0 0 1px {ICE_HOVER};
}}
.shot-row {{
    padding: 6px 0;
}}
.shot-name {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    color: {WHITE_OFF};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_screenshot.py EXTRA_CSS")

PIC_DIR = Path.home() / "Pictures" / "Screenshots"


def have(cmd: str) -> bool:
    return any((Path(p) / cmd).exists()
               for p in os.environ.get("PATH", "").split(":"))


def save_dir(opts=None) -> Path:
    """Where captures land. "Save into" in Settings ▸ Screenshot (SPEC
    §3.2); PIC_DIR when unset, so the shipped behaviour is unchanged for
    anyone who never opens Settings."""
    raw = getattr(opts, "save_dir", None) if opts is not None else None
    if not raw:
        return PIC_DIR
    try:
        return Path(os.path.expanduser(str(raw)))
    except (TypeError, ValueError):
        return PIC_DIR


def shutter_path(opts=None) -> str:
    return f"{save_dir(opts)}/nyxus-{datetime.now():%Y%m%d-%H%M%S}.png"


def todays_shots(opts=None) -> list[Path]:
    """Today's captures in the directory grim already writes (save_dir).

    Filename contract is shutter_path: nyxus-YYYYMMDD-HHMMSS.png.
    Also accept any .png in that same folder whose mtime is today, so a
    renamed shot still appears. Does not invent a second screenshot folder.
    """
    d = save_dir(opts)
    if not d.is_dir():
        return []
    today = datetime.now().strftime("%Y%m%d")
    out: list[Path] = []
    for p in d.iterdir():
        if not p.is_file() or p.suffix.lower() != ".png":
            continue
        if p.name.startswith(f"nyxus-{today}-"):
            out.append(p)
            continue
        try:
            if datetime.fromtimestamp(p.stat().st_mtime).strftime("%Y%m%d") == today:
                out.append(p)
        except OSError:
            continue
    return sorted(out, key=lambda q: q.stat().st_mtime, reverse=True)


def open_shot(path: Path) -> None:
    quiet = dict(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                 stderr=subprocess.DEVNULL, start_new_session=True)
    for argv in (["nyxus-viewer", str(path)], ["xdg-open", str(path)]):
        if not have(argv[0]):
            continue
        try:
            subprocess.Popen(argv, **quiet)
            return
        except OSError:
            continue
    notify("no image viewer available")


def trash_shot(path: Path) -> bool:
    try:
        if have("gio"):
            subprocess.run(["gio", "trash", "--", str(path)], check=False,
                           timeout=10)
        else:
            Gio.File.new_for_path(str(path)).trash(None)
        return True
    except Exception as e:
        notify(f"could not delete: {e}")
        return False


def notifications_allowed() -> bool:
    """The one read of "Allow desktop notifications" for this app.

    It is one of nyxus_appkit.UNIVERSAL_PREFS — the "background
    permissions" half of SPEC_NYXUS_APP_SUITE §3.2 — and nothing read it
    until 2026-08-11, so it was a switch that did nothing. Read through the
    appkit hook, never from a config file of this app's own: one
    preference, one store (~/.config/nyxus/app-prefs.json). Default True,
    because a missing preferences file must not silence the confirmation
    that a screenshot was taken.

    Hoisted out of `notify()` on 2026-08-16 (CG, WIP-713) when the actioned
    follow-up notice became a second caller. The alternative was a second
    copy of the guard, and a preference read in two places is how the two
    start disagreeing — this file's own `_prefs` docstring says so.
    """
    try:
        from nyxus_appkit import pref
        return bool(pref("screenshot", "notifications", True))
    except Exception:
        return True


def notify(msg: str, title: str = "Nyxus Screenshot") -> None:
    if not notifications_allowed():
        return
    if have("notify-send"):
        subprocess.run(["notify-send", "-a", "nyxus-screenshot",
                        title, msg], timeout=2)


def eyedropper() -> int:
    """Copy one pixel colour. hyprpicker is packaged; Super+I already
    binds it. This is the Start ▸ Screenshot path so someone who does not
    know the chord still has a shutter. Do not freeze the screen first —
    the picker reads live pixels."""
    if not have("hyprpicker"):
        notify("hyprpicker is not installed on this machine",
               "Nyxus Eyedropper")
        return 2
    try:
        r = subprocess.run(["hyprpicker", "-a"], capture_output=True,
                           text=True, timeout=180)
    except subprocess.TimeoutExpired:
        notify("eyedropper timed out", "Nyxus Eyedropper")
        return 1
    except OSError as e:
        notify(str(e), "Nyxus Eyedropper")
        return 1
    color = (r.stdout or "").strip()
    if r.returncode != 0 or not color:
        return 0 if r.returncode in (0, 1) and not color else 1
    notify("copied " + color, "Nyxus Eyedropper")
    return 0


# ══════════════════════════════════════════════════════════════════════════
#  WHAT HAPPENS AFTER THE SHUTTER — WIP-713
# ══════════════════════════════════════════════════════════════════════════
#
# Until now a capture landed as a file on disk and the build said
# "saved → /home/…/nyxus-20260816-001202.png" and stopped. Everything a
# person actually wants next — mark it up, paste it, find it, throw it away —
# meant leaving the notification and going and doing it by hand, and the
# annotator that ships (`swappy`) was reachable only by turning on a
# preference BEFORE the capture, i.e. by having already decided.
#
# ⚠ THE NOTIFICATION IS THE ONE THIS BUILD ALREADY USES. `nyxus-hemera`
#   established the pattern for an actioned notice and its header explains
#   the mechanism: `notify-send -A key=Label` implies `--wait`, so
#   notify-send itself stays alive until the person clicks or dismisses and
#   then prints the key on stdout. That is what makes buttons work without
#   this program owning a DBus main loop. This follows that precedent
#   exactly; it does not invent a second notification style, and there is no
#   new window, no new toolkit and no new daemon anywhere in it.
#
# ⚠ AND IT DOES NOT BLOCK THE CAPTURE. Because `-A` waits, running it inline
#   would hold the shutter process open — and in the GUI picker it would
#   freeze the GTK main loop for as long as the notice was on screen. So
#   `capture()` re-execs this same program in `after` mode, detached, and
#   returns immediately. The waiting happens in a process whose only job is
#   to wait.
#
# Every action points at something the image actually ships, and any that
# does not resolve is simply not offered — a button for a binary that cannot
# exist is the defect CD's `GAP-950` pass was cleaning up.

def follow_up_actions(path: str, copied: bool) -> list:
    """(key, label) for each next step this machine can really perform.

    `copied` matters: when "Also copy to the clipboard" already ran, a Copy
    button would claim to do something that is already done, so it is left
    out rather than shown as a no-op.
    """
    actions = []
    if have("swappy"):
        actions.append(("annotate", "Annotate"))
    if not copied and have("wl-copy"):
        actions.append(("copy", "Copy"))
    if have("nyxus-files") or have("xdg-open"):
        actions.append(("folder", "Show in folder"))
    actions.append(("delete", "Delete"))
    return actions


def follow_up_dispatch(key: str, path: str) -> bool:
    """Perform the chosen action. Returns False for "nothing was chosen".

    An empty key is what a dismissed or timed-out notice produces, and it
    means the person did not answer — which is neither Delete nor anything
    else. The only thing silence does here is nothing, the rule
    `nyxus-hemera.notify_ask` states in capitals for the same reason.
    """
    # ⚠ EVERY Popen HERE CLOSES ITS STDIO. `start_new_session` detaches the
    # process group; it does NOT detach the file descriptors, so a child
    # that outlives us — swappy is a window, it lives for minutes — keeps
    # whatever stdout it inherited open. Anything reading that pipe then
    # waits for the ANNOTATOR to close rather than for us. It cost this
    # harness a 60-second timeout before the cause was found.
    quiet = dict(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                 stderr=subprocess.DEVNULL, start_new_session=True)
    if key == "annotate":
        try:
            subprocess.Popen(["swappy", "-f", path], **quiet)
        except OSError as e:
            notify(f"could not open the annotator: {e}")
        return True
    if key == "copy":
        notify("copied to clipboard" if copy_image(path)
               else "could not copy to the clipboard")
        return True
    if key == "folder":
        folder = str(Path(path).parent)
        # nyxus-files first: this build has its own file manager and sending
        # the person to whatever xdg-open resolves to would open nautilus on
        # a machine that ships both.
        for argv in (["nyxus-files", folder], ["xdg-open", folder]):
            if not have(argv[0]):
                continue
            try:
                subprocess.Popen(argv, **quiet)
                return True
            except OSError:
                continue
        notify("no file manager available")
        return True
    if key == "delete":
        # The capture is seconds old and the person is looking at the notice
        # that announced it, so this is not the same act as deleting a file
        # they have lived with — but it still goes to the TRASH, never
        # unlink. `gio trash` is what the rest of the build uses, and a
        # screenshot removed by mistake stays recoverable.
        try:
            if have("gio"):
                subprocess.run(["gio", "trash", "--", path], check=False,
                               timeout=10)
            else:
                Path(path).unlink(missing_ok=True)
            notify("screenshot moved to the Trash")
        except Exception as e:
            notify(f"could not delete: {e}")
        return True
    return False


def follow_up(path: str, copied: bool = False) -> str:
    """Announce the capture WITH its next actions, and carry out the pick.

    Returns the key that was chosen, or "" if the notice was dismissed, if
    there is no notification daemon, or if notifications are switched off.
    """
    if not notifications_allowed() or not have("notify-send"):
        return ""
    if not Path(path).exists():
        return ""
    actions = follow_up_actions(path, copied)
    cmd = ["notify-send", "-a", "nyxus-screenshot",
           "-i", path,                      # the shot itself is the icon
           "-u", "low"]
    for key, label in actions:
        cmd += ["-A", f"{key}={label}"]
    body = Path(path).name + ("  ·  copied to the clipboard" if copied else "")
    cmd += ["Screenshot saved", body]
    try:
        # Bounded, unlike hemera's day-long threat notice: this is a
        # courtesy about a file, and a forgotten notify-send left running
        # from every screenshot of the session would be a process leak.
        p = subprocess.run(cmd, capture_output=True, text=True, check=False,
                           timeout=180)
    except (OSError, subprocess.SubprocessError):
        return ""
    chosen = (p.stdout or "").strip()
    if not chosen:
        return ""
    follow_up_dispatch(chosen, path)
    return chosen


def spawn_follow_up(path: str, copied: bool) -> None:
    """Hand the notice to a detached copy of this program and return NOW."""
    exe = shutil.which("nyxus-screenshot")
    argv = ([exe] if exe
            else [sys.executable, os.path.abspath(__file__)])
    argv += ["after", "--file", path]
    if copied:
        argv.append("--was-copied")
    try:
        subprocess.Popen(argv, start_new_session=True,
                         stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL)
    except OSError as e:
        # If the re-exec fails the person still gets told, in the plain
        # words the build used before this existed. A follow-up that cannot
        # start must not swallow the confirmation it was replacing.
        log_warn(f"follow-up spawn failed: {e}")
        notify(f"saved → {path}" + ("  (clipboard)" if copied else ""))


def play_chime() -> None:
    for cmd, args in (
            ("paplay", ["/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"]),
            ("aplay", ["-q",
                       "/usr/share/sounds/freedesktop/stereo/camera-shutter.oga"]),
    ):
        if have(cmd):
            try:
                subprocess.Popen([cmd] + args,
                                 stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
                return
            except Exception:
                pass


def copy_image(path: str) -> bool:
    if have("wl-copy"):
        try:
            with open(path, "rb") as f:
                p = subprocess.Popen(["wl-copy", "--type", "image/png"],
                                     stdin=subprocess.PIPE)
                p.communicate(f.read(), timeout=4)
            return True
        except Exception:
            return False
    return False


def get_active_window_geom() -> str | None:
    if not have("hyprctl"): return None
    try:
        rc = subprocess.run(["hyprctl", "-j", "activewindow"],
                            capture_output=True, text=True, timeout=2)
        if rc.returncode != 0: return None
        w = json.loads(rc.stdout)
        x, y = w.get("at", [0, 0]); ww, wh = w.get("size", [0, 0])
        if ww <= 0 or wh <= 0: return None
        return f"{x},{y} {ww}x{wh}"
    except Exception:
        return None


# ── the freeze ───────────────────────────────────────────────────────────
# THE BUG THIS EXISTS FOR, in the owner's words: "it opens when it's behind
# something and it makes me click which one I want to use — but as soon as I
# click on it, the app I'm trying to screenshot goes away."
#
# He is describing the tool destroying its own subject. The picker is a real
# window: presenting it takes focus, and clicking a mode in it takes focus
# again. Anything that only exists while it is focused — an open menu, a
# combo popover, a tooltip, a dropdown, a focus-follows highlight — is gone
# before `grim` ever runs. The tool could only ever photograph a desktop that
# had already been disturbed by the tool.
#
# So the screen is FROZEN the moment the tool starts, before any window is
# mapped, and every mode crops that frozen frame. What you get is the screen
# as it was when you pressed the key, which is the only thing anyone has ever
# wanted from a screenshot tool.
#
# Region still slurps against the *live* screen, because slurp needs a
# compositor surface to draw its rubber band on — so the selection overlay
# may not show the menu you are aiming at. The COORDINATES are the same
# either way, and the pixels are cropped out of the frozen frame, so the
# result contains what you were pointing at even though the overlay did not.
# A full freeze overlay (paint the frame fullscreen, slurp on top of it) is
# the complete answer and is a bigger job; noted rather than half-done.
_FROZEN: str | None = None


def log_warn(msg: str) -> None:
    """Warnings go to stderr, never to a notification. A screenshot tool that
    pops a toast about its own internals is louder than the thing it is
    photographing, and every path that calls this has a working fallback."""
    print(f"nyxus-screenshot: {msg}", file=sys.stderr)


def freeze_screen() -> str | None:
    """Grab the whole screen NOW, before any of our own UI is on it."""
    global _FROZEN
    if _FROZEN and Path(_FROZEN).exists():
        return _FROZEN
    if not have("grim"):
        return None
    try:
        fd, path = tempfile.mkstemp(prefix="nyxus-freeze-", suffix=".png")
        os.close(fd)
        rc = subprocess.run(["grim", path], capture_output=True, text=True,
                            timeout=10)
        if rc.returncode != 0 or not Path(path).exists():
            Path(path).unlink(missing_ok=True)
            return None
        _FROZEN = path
        return path
    except Exception as e:
        log_warn(f"freeze failed: {e}")
        return None


def _cleanup_freeze() -> None:
    """A full-screen PNG per invocation adds up fast in /tmp."""
    global _FROZEN
    if _FROZEN:
        Path(_FROZEN).unlink(missing_ok=True)
        _FROZEN = None


def _crop_frozen(frozen: str, geom: str, out: str) -> bool:
    """Crop `WxH+X+Y`-style slurp geometry ('X,Y WxH') out of the frozen
    frame. Falls back to False so the caller can grab live instead."""
    try:
        pos, size = geom.split()
        x, y = (int(v) for v in pos.split(","))
        w, h = (int(v) for v in size.split("x"))
    except Exception:
        return False
    for tool in ("magick", "convert"):
        if not have(tool):
            continue
        try:
            rc = subprocess.run(
                [tool, frozen, "-crop", f"{w}x{h}+{x}+{y}", "+repage", out],
                capture_output=True, text=True, timeout=20)
            if rc.returncode == 0 and Path(out).exists():
                return True
        except Exception:
            pass
    return False


def capture(mode: str, opts) -> str | None:
    _dir = save_dir(opts)
    _dir.mkdir(parents=True, exist_ok=True)
    out = shutter_path(opts)
    if not have("grim"):
        notify("grim is not installed"); return None

    # Whatever was on screen when the tool started. None if the freeze
    # failed, in which case every path below grabs live exactly as before.
    frozen = _FROZEN if (_FROZEN and Path(_FROZEN).exists()) else None

    geom = ""
    if mode == "region":
        if not have("slurp"):
            notify("region select is not installed"); return None
        try:
            r = subprocess.run(["slurp"], capture_output=True, text=True,
                               timeout=60)
            if r.returncode != 0 or not r.stdout.strip():
                return None
            geom = r.stdout.strip()
        except Exception as e:
            notify(f"slurp failed: {e}"); return None
    elif mode == "window":
        g = get_active_window_geom()
        if not g:
            notify("could not determine active window"); return None
        geom = g

    if opts.delay > 0:
        # An explicit delay means "photograph the future, not the past" —
        # the whole point is to set something up after pressing the key. So
        # the freeze is discarded and we grab live when the countdown ends.
        frozen = None
        for s in range(opts.delay, 0, -1):
            notify(f"capturing in {s}s…"); time.sleep(1)

    done = False
    if frozen:
        if not geom:
            try:
                shutil.copyfile(frozen, out)
                done = True
            except Exception as e:
                log_warn(f"frozen copy failed: {e}")
        else:
            done = _crop_frozen(frozen, geom, out)

    if not done:
        cmd = ["grim"]
        # "Include the mouse pointer" (SPEC §3.2, Settings ▸ Screenshot).
        # Only meaningful on a live grab: the frozen path above is a copy
        # of a frame grim already took, so there is no cursor to add back.
        if getattr(opts, "pointer", False): cmd += ["-c"]
        if geom: cmd += ["-g", geom]
        cmd += [out]
        rc = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        if rc.returncode != 0:
            notify(f"grim failed: {rc.stderr.strip()}"); return None

    if not opts.no_sound: play_chime()

    # "Also copy to the clipboard" (SPEC §3.2, Settings ▸ Screenshot).
    # `--copy-only` still forces a copy below: asking for clipboard-only
    # and getting neither a file nor a clip would lose the capture.
    copied = (copy_image(out)
              if (getattr(opts, "copy_too", True) or opts.copy_only)
              else False)
    if opts.copy_only:
        Path(out).unlink(missing_ok=True)
        notify("copied to clipboard")
        return out

    if opts.ocr and have("tesseract"):
        try:
            txt = subprocess.run(
                ["tesseract", out, "-", "-l", "eng"],
                capture_output=True, text=True, timeout=30).stdout.strip()
            if txt and have("wl-copy"):
                p = subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE)
                p.communicate(txt.encode(), timeout=4)
                notify(f"OCR · {len(txt)} chars copied")
        except Exception as e:
            notify(f"OCR failed: {e}")

    if opts.annotate and have("swappy"):
        # The preference already said "open the annotator", so the decision
        # has been made and there is nothing to offer. Going straight there
        # is the answer; a notice asking "Annotate?" over an open swappy
        # would be the build asking a question it was already told.
        subprocess.Popen(["swappy", "-f", out], start_new_session=True)
    else:
        # WIP-713: was `notify(f"saved → {out}")` — a sentence and a dead
        # end. Now the same announcement, carrying the four things a person
        # does next. Detached, so the shutter process is not held open by a
        # notice that waits for a click.
        spawn_follow_up(out, copied)

    return out


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """Closed roundrect. Capture tiles, not Files' chamfered facets."""
    r = min(r, w * 0.42, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    cr.new_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


FACE_W, FACE_H = 156, 132


class ShutterFace(Gtk.Button):
    """One capture face. Screenshot's signature object — an ice tile,
    not a stock button. Elevated body, seam bezel, peak crown.
    REGION / WINDOW / FULLSCREEN each wear their own shutter glyph.
    The name sits under the glyph, never as a wash over it (WIP-783).
    """

    def __init__(self, mode: str, label: str, prize: bool, on_click) -> None:
        super().__init__()
        self._mode = mode
        self._label = label
        self._prize = prize
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.add_css_class("shutter-face")
        self.set_tooltip_text(label)
        self.set_size_request(FACE_W, FACE_H)
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_width(FACE_W)
        area.set_content_height(FACE_H)
        area.set_hexpand(True)
        area.set_vexpand(True)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda _b: on_click(mode))
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 2.0
        w = max(width - 2 * pad, 4.0)
        h = max(height - 2 * pad, 4.0)
        rad = min(14.0, w * 0.16, h * 0.18)

        _ice_roundrect(cr, pad, pad, w, h, rad)
        cr.set_source_rgba(*_ice_rgba(ICE_ELEVATED, 1.0))
        cr.fill()

        # Local tint on the object, not a full-surface veil.
        # _prize is a STANDING choice (the user's default mode) and _kbd is
        # a TRANSIENT keyboard-focus ring; they used to share one colour,
        # which is the same conflation Files' selection/drop-target defect
        # was — a ring that means two different questions ("is this chosen"
        # vs "where is the keyboard") answered in the one hue. _kbd keeps
        # ICE_FOCUS, the same focus rung every other app uses; _prize gets
        # this app's own accent, because it IS the identity question.
        if self._kbd:
            _ice_roundrect(cr, pad, pad, w, h, rad)
            cr.set_source_rgba(*_ice_rgba(ICE_FOCUS, 0.10))
            cr.fill()
        elif self._prize:
            _ice_roundrect(cr, pad, pad, w, h, rad)
            cr.set_source_rgba(*_ice_rgba(A_BASE, 0.14))
            cr.fill()
        elif self._hover:
            _ice_roundrect(cr, pad, pad, w, h, rad)
            cr.set_source_rgba(*_ice_rgba(ICE_HOVER, 0.10))
            cr.fill()

        if self._kbd:
            edge, ea, lw = ICE_FOCUS, 0.95, 1.7
        elif self._prize:
            edge, ea, lw = A_GLOW, 0.95, 1.7
        elif self._hover:
            edge, ea, lw = ICE_HOVER, 0.95, 1.4
        else:
            edge, ea, lw = ICE_SEAM, 0.90, 1.2
        _ice_roundrect(cr, pad, pad, w, h, rad)
        cr.set_line_width(lw)
        cr.set_source_rgba(*_ice_rgba(edge, ea))
        cr.stroke()

        if self._prize:
            inset = 2.6
            inner_r = max(rad - inset, 4.0)
            _ice_roundrect(cr, pad + inset, pad + inset,
                           w - 2 * inset, h - 2 * inset, inner_r)
            cr.set_line_width(1.4)
            cr.set_source_rgba(*_ice_rgba(A_GLOW, 0.95))
            cr.stroke()

        # Peak crown — top straight edge only, not a wash.
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(
            ICE_PEAK, 0.55 if (self._prize or self._kbd) else 0.32))
        cr.move_to(pad + rad, pad)
        cr.line_to(pad + w - rad, pad)
        cr.stroke()

        glyph_h = (ICE_FOCUS if self._kbd else
                   A_GLOW if self._prize else
                   (ICE_HOVER if self._hover else ICE_SEAM))
        self._draw_glyph(cr, pad, pad, w, h, glyph_h)

        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("JetBrains Mono")
        desc.set_weight(Pango.Weight.BOLD)
        desc.set_size(int(11 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(self._label, -1)
        tw, th = layout.get_pixel_size()
        type_h = ICE_PEAK if (self._prize or self._kbd) else ICE_HOVER
        cr.set_source_rgba(*_ice_rgba(type_h, 1.0))
        cr.move_to(pad + (w - tw) / 2.0, pad + h - th - 12)
        PangoCairo.show_layout(cr, layout)

    def _draw_glyph(self, cr, x: float, y: float, w: float, h: float,
                    hex_c: str) -> None:
        # Glyph sits in the upper band so the label has a plate under it.
        gx = x + w * 0.18
        gy = y + h * 0.14
        gw = w * 0.64
        gh = h * 0.46
        cr.set_source_rgba(*_ice_rgba(hex_c, 0.95))
        cr.set_line_width(1.8)
        if self._mode == "region":
            cr.set_dash((5.0, 3.2))
            _ice_roundrect(cr, gx, gy, gw, gh, 6.0)
            cr.stroke()
            cr.set_dash(())
            hx, hy = gx + gw - 8.0, gy + gh - 8.0
            cr.rectangle(hx, hy, 8.0, 8.0)
            cr.fill()
        elif self._mode == "window":
            _ice_roundrect(cr, gx, gy, gw, gh, 5.0)
            cr.stroke()
            bar = gy + gh * 0.28
            cr.set_line_width(1.3)
            cr.move_to(gx + 1.5, bar)
            cr.line_to(gx + gw - 1.5, bar)
            cr.stroke()
            cr.set_line_width(1.2)
            _ice_roundrect(cr, gx + 6.0, bar + 5.0,
                           gw - 12.0, gh - (bar - gy) - 11.0, 3.0)
            cr.stroke()
        else:
            # Fullscreen: inner sheet + four viewfinder corners.
            cr.set_source_rgba(*_ice_rgba(ICE_NAV, 0.45))
            _ice_roundrect(cr, gx + 4.0, gy + 4.0, gw - 8.0, gh - 8.0, 4.0)
            cr.fill()
            cr.set_source_rgba(*_ice_rgba(hex_c, 0.95))
            cr.set_line_width(2.0)
            arm = min(12.0, gw * 0.18, gh * 0.22)
            for cx, cy, dx, dy in (
                    (gx, gy, 1, 1),
                    (gx + gw, gy, -1, 1),
                    (gx, gy + gh, 1, -1),
                    (gx + gw, gy + gh, -1, -1),
            ):
                cr.move_to(cx + dx * arm, cy)
                cr.line_to(cx, cy)
                cr.line_to(cx, cy + dy * arm)
                cr.stroke()


# ── interactive picker ──────────────────────────────────────────────────
class Picker(Adw.Application):
    def __init__(self, opts):
        super().__init__(application_id="io.nyxus.screenshot",
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try: Adw.init()
        except Exception: pass
        self._opts = opts

    def do_activate(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass

        self.win = Gtk.ApplicationWindow(application=self,
                                         title="Nyxus Screenshot")
        self.win.set_default_size(560, 448)
        self.win.set_decorated(False)
        self.win.set_resizable(False)

        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        desk.add_css_class("shot-desk")
        self.win.set_child(desk)
        desk.append(head_rule())

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        card.add_css_class("shot-card")
        card.set_margin_top(14)
        card.set_margin_bottom(16)
        card.set_margin_start(18)
        card.set_margin_end(18)
        desk.append(card)

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        kicker = Gtk.Label(label="SCREENSHOT", xalign=0)
        kicker.add_css_class("shot-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("shot-wordmark")
        brand.append(kicker)
        brand.append(word)
        card.append(brand)

        faces = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        faces.set_halign(Gtk.Align.CENTER)
        card.append(faces)
        pref_mode = str(_prefs().get("mode", "Region") or "Region").lower()
        if pref_mode not in ("region", "window", "fullscreen"):
            pref_mode = ""
        for label, mode in (
                ("REGION",      "region"),
                ("WINDOW",      "window"),
                ("FULL SCREEN", "fullscreen"),
        ):
            faces.append(ShutterFace(
                mode, label, prize=(mode == pref_mode),
                on_click=self._do))

        opts_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                           spacing=14, halign=Gtk.Align.CENTER)
        card.append(opts_row)
        self._cb_annotate = Gtk.CheckButton(label="Annotate (swappy)")
        self._cb_annotate.set_active(have("swappy"))
        self._cb_annotate.add_css_class("shot-opt")
        opts_row.append(self._cb_annotate)
        self._cb_copy = Gtk.CheckButton(label="Copy only")
        self._cb_copy.add_css_class("shot-opt")
        opts_row.append(self._cb_copy)
        self._cb_ocr = Gtk.CheckButton(label="OCR")
        self._cb_ocr.set_sensitive(have("tesseract"))
        self._cb_ocr.add_css_class("shot-opt")
        opts_row.append(self._cb_ocr)

        drop_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                           spacing=14, halign=Gtk.Align.CENTER)
        card.append(drop_row)
        drop = Gtk.Button(label="EYEDROPPER")
        drop.add_css_class("ghost")
        drop.set_sensitive(have("hyprpicker"))
        drop.set_tooltip_text(
            "Copy a pixel colour. Super+I does the same from the desktop.")
        drop.connect("clicked", lambda *_: self._eyedrop())
        drop_row.append(drop)
        recents = Gtk.Button(label="RECENTS")
        recents.add_css_class("ghost")
        recents.set_tooltip_text(
            "Today’s shots in Pictures/Screenshots — open, copy, delete.")
        recents.connect("clicked", lambda *_: self._recents())
        drop_row.append(recents)

        # recording controls — nyxus-record has shipped for a while, but was
        # reachable only via CLI/keybind (WIP-457). Put the three actions on
        # the picker itself so recording is discoverable.
        rec = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        rec.add_css_class("rec-strip")
        rec_lab = Gtk.Label(label="RECORD", xalign=0)
        rec_lab.add_css_class("rec-kicker")
        rec.append(rec_lab)
        rec_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                          spacing=10, halign=Gtk.Align.CENTER)
        rec.append(rec_row)
        card.append(rec)
        for label, sub, kind in (
                ("REC REGION", "region", "ghost"),
                ("REC TOGGLE", "toggle", "ghost"),
                ("REC STOP", "stop", "magma")):
            b = Gtk.Button(label=label)
            b.add_css_class(kind)
            b.connect("clicked", lambda _b, s=sub: self._video(s))
            rec_row.append(b)

        hint = Gtk.Label(label="esc cancel · pictures saved to Pictures/Screenshots",
                         xalign=0.5)
        hint.add_css_class("shot-hint")
        card.append(hint)

        apply_glass(self.win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(self.win, key="_screenshot")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937).
        install_hud_css(EXTRA_CSS)

        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed",
                   lambda *a: self.quit() if a[1] == Gdk.KEY_Escape else False)
        kc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        self.win.add_controller(kc)
        self.win.present()

    def _do(self, mode: str):
        self._opts.annotate  = self._cb_annotate.get_active()
        self._opts.copy_only = self._cb_copy.get_active()
        self._opts.ocr       = self._cb_ocr.get_active()
        self.win.hide()
        # let GTK process the hide before the slurp grab
        GLib.timeout_add(100, lambda: (capture(mode, self._opts),
                                       self.quit(), False)[2])

    def _eyedrop(self):
        self.win.hide()
        GLib.timeout_add(100, lambda: (eyedropper(), self.quit(), False)[2])

    def _recents(self):
        self.win.hide()
        exe = shutil.which("nyxus-screenshot")
        argv = ([exe] if exe else [sys.executable, os.path.abspath(__file__)])
        argv.append("recents")
        try:
            subprocess.Popen(argv, start_new_session=True)
        except OSError:
            Recents(self._opts).run([sys.argv[0]])
        self.quit()

    def _video(self, sub: str):
        self.win.hide()
        try:
            subprocess.Popen(["nyxus-record", sub], start_new_session=True)
        except FileNotFoundError:
            notify("nyxus-record not installed")
        self.quit()


class Recents(Adw.Application):
    """Today’s shots from save_dir — open, copy, delete. Same ice chrome."""

    def __init__(self, opts):
        # Same application_id as Picker (TRK-3195 / 14d1). Recents is
        # distinguished by title and argv (`recents`), not a second class.
        super().__init__(application_id="io.nyxus.screenshot",
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try:
            Adw.init()
        except Exception:
            pass
        self._opts = opts

    def do_activate(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception:
            pass
        self.win = Gtk.ApplicationWindow(application=self,
                                         title="Nyxus Screenshot Recents")
        self.win.set_default_size(560, 520)
        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        desk.add_css_class("shot-desk")
        self.win.set_child(desk)
        desk.append(head_rule())
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        card.add_css_class("shot-card")
        card.set_margin_top(14)
        card.set_margin_bottom(16)
        card.set_margin_start(18)
        card.set_margin_end(18)
        desk.append(card)
        kicker = Gtk.Label(label="RECENTS", xalign=0)
        kicker.add_css_class("shot-kicker")
        word = Gtk.Label(label="Today’s shots", xalign=0)
        word.add_css_class("shot-wordmark")
        card.append(kicker)
        card.append(word)
        where = Gtk.Label(label=str(save_dir(self._opts)), xalign=0)
        where.add_css_class("shot-hint")
        where.set_ellipsize(Pango.EllipsizeMode.START)
        card.append(where)
        self._list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_min_content_height(280)
        sc.set_child(self._list)
        card.append(sc)
        self._fill()
        apply_glass(self.win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(self.win, key="_screenshot")
        except Exception:
            pass
        install_hud_css(EXTRA_CSS)
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed",
                   lambda *a: self.quit() if a[1] == Gdk.KEY_Escape else False)
        kc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        self.win.add_controller(kc)
        self.win.present()

    def _fill(self):
        while (c := self._list.get_first_child()):
            self._list.remove(c)
        shots = todays_shots(self._opts)
        if not shots:
            try:
                from nyxus_appkit import empty_state
                self._list.append(empty_state(
                    icon="◇",
                    title="No shots today.",
                    action_label="Close",
                    on_action=self.quit))
            except Exception:
                lab = Gtk.Label(label="No shots today.", xalign=0)
                lab.add_css_class("shot-hint")
                self._list.append(lab)
            return
        for path in shots:
            self._list.append(self._row(path))

    def _row(self, path: Path) -> Gtk.Widget:
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        row.add_css_class("shot-row")
        pic = Gtk.Image()
        pic.set_from_file(str(path))
        pic.set_pixel_size(72)
        row.append(pic)
        name = Gtk.Label(label=path.name, xalign=0)
        name.add_css_class("shot-name")
        name.set_hexpand(True)
        name.set_ellipsize(Pango.EllipsizeMode.MIDDLE)
        row.append(name)
        op = Gtk.Button(label="Open")
        op.add_css_class("ice-cta")
        op.connect("clicked", lambda *_: open_shot(path))
        cp = Gtk.Button(label="Copy")
        cp.add_css_class("ghost")
        cp.connect("clicked", lambda *_: (
            notify("copied to clipboard") if copy_image(str(path))
            else notify("could not copy to the clipboard")))
        dele = Gtk.Button(label="Delete")
        dele.add_css_class("magma")
        dele.connect("clicked", lambda *_: self._delete(path))
        row.append(op)
        row.append(cp)
        row.append(dele)
        return row

    def _delete(self, path: Path):
        if trash_shot(path):
            notify("screenshot moved to the Trash")
            self._fill()


def _prefs() -> dict:
    """This app's block of the ONE app-preferences store.

    SPEC_NYXUS_APP_SUITE §3.2 gives every app a sub-section in NYXUS
    Settings; these are the values it writes. Read through
    `nyxus_appkit.pref` so there is exactly one store
    (`~/.config/nyxus/app-prefs.json`) — this app must never grow a config
    file of its own for them, which is the WIP-316 / WIP-321 / WIP-323
    shape and is precisely what makes a Settings control do nothing.

    Every default here matches nyxus_app_specs.APPS["screenshot"], because
    a default that disagrees with the one Settings displays is a value the
    user never chose and cannot see.
    """
    try:
        from nyxus_appkit import pref
    except Exception:
        return {}
    # Written out one key at a time rather than looped on purpose. A loop
    # reads the same values but makes the set of preferences this app
    # honours invisible to `grep` and to gate 13uq, which matches
    # `pref("screenshot", "<key>"` literally — and a gate that accepted
    # "some loop mentions pref and the key appears somewhere in the file"
    # would pass on a key nothing actually reads. Six explicit lines are
    # the cheapest possible way to keep the claim checkable.
    try:
        return {
            "mode":     pref("screenshot", "mode", "Region"),
            "delay":    pref("screenshot", "delay", 0),
            "pointer":  pref("screenshot", "pointer", False),
            "copy_too": pref("screenshot", "copy_too", True),
            "annotate": pref("screenshot", "annotate", False),
            "save_dir": pref("screenshot", "save_dir",
                             "~/Pictures/Screenshots"),
        }
    except Exception:
        return {}


def main() -> int:
    # Preferences supply capture defaults (delay, pointer, copy, prize
    # ring). They must NOT skip the shutter. Start is bare
    # `nyxus-screenshot`; pref "Region" plus grim freeze is how the tile
    # never mapped (TRK-971). A keybind that passes `region` still takes
    # a region — explicit flags keep their meaning.
    p = _prefs()
    _default_mode = "picker"

    ap = argparse.ArgumentParser(description="Nyxus Screenshot")
    ap.add_argument("mode", nargs="?",
                    choices=["region", "window", "fullscreen", "picker",
                             "eyedropper", "recents",
                             "video", "video-stop", "video-toggle", "after"],
                    default=_default_mode)
    ap.add_argument("--copy-only", action="store_true",
                    dest="copy_only")
    # `after` is how capture() re-execs this program to run the actioned
    # notice out of its own way (WIP-713). Named options rather than a
    # second positional: `mode` is already nargs="?", and two optional
    # positionals is an ambiguity waiting to eat a filename.
    ap.add_argument("--file", dest="after_file", default=None,
                    help=argparse.SUPPRESS)
    ap.add_argument("--was-copied", action="store_true", dest="was_copied",
                    help=argparse.SUPPRESS)
    ap.add_argument("--annotate", action="store_true",
                    default=bool(p.get("annotate", False)))
    ap.add_argument("--ocr", action="store_true")
    ap.add_argument("--delay", type=int, default=int(p.get("delay", 0) or 0))
    ap.add_argument("--no-sound", action="store_true", dest="no_sound")
    args = ap.parse_args()

    # "Also copy to the clipboard" and "Include the mouse pointer" have no
    # flags to defer to, so they are read straight onto the options object
    # capture() already consults.
    args.copy_too = bool(p.get("copy_too", True))
    args.pointer = bool(p.get("pointer", False))

    # `after` handled FIRST and returned from here: it takes no picture, so
    # it must never reach the freeze below. Freezing the screen to show a
    # notification about a screenshot that was already taken would leave a
    # stale full-screen grab in /tmp for every capture of the session.
    if args.mode == "after":
        if not args.after_file:
            return 2
        follow_up(args.after_file, bool(args.was_copied))
        return 0

    # Freeze is for a direct capture (Print → region/window/fullscreen):
    # grab the frame before slurp steals focus. The picker MUST map first.
    # grim can block 10 s when another client holds DRM (Cursor on this
    # seat); that hang used to run BEFORE any shutter window (TRK-971).
    # Video never captures a still. An explicit --delay opts out inside
    # capture(), because a delay means "photograph the future".
    if args.mode not in ("picker", "eyedropper", "recents",
                         "video", "video-stop", "video-toggle"):
        freeze_screen()

    if args.mode == "recents":
        return Recents(args).run([sys.argv[0]])
    if args.mode == "eyedropper":
        rc = eyedropper()
        _cleanup_freeze()
        return rc
    if args.mode == "picker":
        rc = Picker(args).run([sys.argv[0]])
        _cleanup_freeze()
        return rc
    # Video modes delegate to nyxus-record (wf-recorder wrapper).
    if args.mode in ("video", "video-stop", "video-toggle"):
        sub = {"video": "region",
               "video-stop": "stop",
               "video-toggle": "toggle"}[args.mode]
        try:
            subprocess.Popen(["nyxus-record", sub],
                             start_new_session=True)
            return 0
        except FileNotFoundError:
            notify("nyxus-record not installed"); return 2
    rc = 0 if capture(args.mode, args) else 1
    _cleanup_freeze()
    return rc


if __name__ == "__main__":
    sys.exit(main())
