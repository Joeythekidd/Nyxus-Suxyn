#!/usr/bin/env python3
"""The in-OS Help sends people to the page that really has each sky, screensaver and lock control."""
import re
import sys
from pathlib import Path

QS = Path(__file__).resolve().parent.parent / "quickshell"
sys.path.insert(0, str(QS))
import nyxus_help_content as book  # noqa: E402

FAILS = []


def check(cond, name):
    print(("ok    " if cond else "FAIL  ") + name)
    if not cond:
        FAILS.append(name)


def page(name):
    text = (QS / f"SetPage{name}.qml").read_text(encoding="utf-8")
    return re.sub(r"//[^\n]*", "", text)


def flat(slug):
    return " ".join(book.BY_SLUG[slug].body.split())


everything = " ".join(" ".join(t.body.split()) for t in book.BY_SLUG.values())
wall_slug = next(s for s, t in book.BY_SLUG.items() if "## Picking a picture" in t.body)
wall, lock = flat(wall_slug), flat("lock-screen")

check("lava planet" not in everything.lower().replace("*", ""), "Help no longer names the Lava planet")
check(not re.search(r"Appearance\*\*, in \*Desktop sky", everything), "Help does not send the desktop sky to Appearance")
check("**Desktop sky** card on the same page" in wall
      and all(f"**{n}**" in wall and f'qsTr("{n}")' in page("Wallpaper") for n in ("Starlight", "Picture", "Layers"))
      and 'qsTr("Desktop sky")' in page("Wallpaper"),
      "Desktop sky: its three choices are on the Wallpaper page, and Help says so")
check("**Screensaver** card on the same page" in wall and 'qsTr("Start after")' in page("Wallpaper"),
      "the screensaver is described with the Wallpaper page")
check("**Screensaver style** card under it" in wall and 'qsTr("Screensaver style")' in page("Wallpaper")
      and 'qsTr("Screensaver style")' not in page("Screenlock"),
      "the screensaver's style is chosen on Wallpaper, and Help says so")
check(not re.search(r"style is chosen on[^.]*Lock screen", everything), "no topic sends the style to Lock screen")
check(not re.search(r"Keep awake\*\* (has|sets)[^.]*[Ss]creensaver", everything),
      "no topic says Keep awake sets the screensaver")
for slug, body in (("lock-screen", lock), ("the look topic", everything)):
    check(re.search(r"screensaver[^.]*Settings ▸ \*\*Wallpaper\*\*|Screensaver\*\* card", body),
          f"{slug}: the screensaver is set on Wallpaper")
check("Auto lock" not in everything, "no topic names a switch called Auto lock")
for label in ("Lock automatically", "Lock after"):
    check(f"**{label}**" in lock and f'qsTr("{label}")' in page("Idle"),
          f"Keep awake's page has {label}, and Help uses that name")

print("PASS" if not FAILS else f"{len(FAILS)} FAILED")
sys.exit(1 if FAILS else 0)
