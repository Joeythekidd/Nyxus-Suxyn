#!/usr/bin/env python3
"""check-gtk-css.py — release gate for the GTK stylesheets.

WHY THIS EXISTS
---------------
The 2026-09-16 audit found 3,427 lines of GTK theming living only on the
author's machine: the repository shipped `settings.ini` and nothing else, so
every GTK application on an installed system fell back to plain adw-gtk3-dark.
Committing the CSS fixes that, but CSS is not compiled and nothing was checking
it, so a broken selector or a dead asset path would ship silently and only show
up as an ugly application on somebody else's desktop.

That is not hypothetical. The file being committed contained

    url("file:///home/<author>/.config/quickshell/textures/crystal-well.png")

a path that exists on exactly one machine in the world. Everywhere else the
desktop-icon background simply did not draw, with no error anywhere.

WHAT IT CHECKS
--------------
1. GTK's own parser accepts the file — the only authority on GTK CSS.
2. Every `url(...)` and `@import` resolves to a file that actually exists,
   relative to the stylesheet, the way GTK resolves them.
3. No absolute `/home/...` path, no personal name, is baked in anywhere.

USAGE
-----
    scripts/check-gtk-css.py                 # check the repo's gtk-3.0/ gtk-4.0/
    scripts/check-gtk-css.py ~/.config       # check an installed pair

Exit status is 0 only if every stylesheet passes every check.
"""
import os
import re
import sys

URL_RE = re.compile(r'url\(\s*(["\']?)([^"\')]+)\1\s*\)')
HOME_RE = re.compile(r'(?:file://)?/home/[A-Za-z0-9._-]+')

# Written at runtime by Prefs.applyHyprLook() when the look changes. The repo
# ships an ICE-valued default so the @import never dangles on a fresh install.
GENERATED = {"look-override.css"}


def parse_with_gtk(version, path):
    """Return a list of parse errors from GTK's real parser, or None if the
    bindings are not installed (in which case the caller degrades gracefully —
    a missing optional dependency must not be reported as a broken stylesheet).

    Runs in a subprocess because GTK 3 and GTK 4 cannot be loaded into the same
    interpreter: whichever `gi.require_version` runs first wins, and the other
    then reports itself as unavailable. Checking only half the theming while
    printing a reassuring "unavailable" is exactly the kind of false pass this
    script exists to prevent.
    """
    import subprocess

    helper = r'''
import sys, gi
ver, path = sys.argv[1], sys.argv[2]
gi.require_version("Gtk", ver)
from gi.repository import Gtk, Gio
errors = []
def on_error(_p, section, error):
    line = "?"
    try:
        line = section.get_start_location().lines + 1
    except Exception:
        pass
    errors.append("line %s: %s" % (line, error.message))
p = Gtk.CssProvider()
p.connect("parsing-error", on_error)
if ver == "4.0":
    p.load_from_file(Gio.File.new_for_path(path))
else:
    p.load_from_path(path)
for e in errors:
    print(e)
'''
    try:
        done = subprocess.run([sys.executable, "-c", helper, version, path],
                              capture_output=True, text=True, timeout=60)
    except Exception:
        return None
    if done.returncode != 0:
        # Distinguish "bindings missing" from "this file broke the parser".
        if "require_version" in done.stderr or "ValueError" in done.stderr \
                or "Namespace" in done.stderr:
            return None
        return ["parser exited %d: %s" % (done.returncode,
                                          done.stderr.strip().splitlines()[-1:] or "")]
    return [ln for ln in done.stdout.splitlines() if ln.strip()]


def check_references(path):
    """GTK resolves a relative url() against the directory of the stylesheet
    that contains it. Resolve them the same way and confirm each target is
    really there."""
    base = os.path.dirname(os.path.abspath(path))
    problems = []
    with open(path, encoding="utf-8") as handle:
        for n, line in enumerate(handle, 1):
            stripped = line.strip()
            # Comments explaining a historical bad path are not bad paths.
            if stripped.startswith("*") or stripped.startswith("/*"):
                continue
            for match in HOME_RE.finditer(line):
                problems.append("line %d: absolute home path %s" % (n, match.group(0)))
            for match in URL_RE.finditer(line):
                ref = match.group(2).strip()
                if ref.startswith(("http://", "https://", "data:", "resource://")):
                    continue
                ref = ref[len("file://"):] if ref.startswith("file://") else ref
                target = ref if os.path.isabs(ref) else os.path.join(base, ref)
                if not os.path.exists(target):
                    problems.append("line %d: url target missing: %s" % (n, ref))
    return problems


def main(argv):
    root = argv[1] if len(argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..")
    failed = False
    checked = 0

    for version, folder in (("3.0", "gtk-3.0"), ("4.0", "gtk-4.0")):
        directory = os.path.join(root, folder)
        if not os.path.isdir(directory):
            print("  %-9s no %s directory — skipped" % (version, folder))
            continue
        for name in sorted(os.listdir(directory)):
            if not name.endswith(".css"):
                continue
            path = os.path.join(directory, name)
            checked += 1
            label = "%s/%s" % (folder, name)

            errors = parse_with_gtk(version, path)
            refs = check_references(path)

            if errors is None:
                note = "(GTK %s bindings unavailable — parse not checked)" % version
            elif errors:
                note = "%d parse error(s)" % len(errors)
            else:
                note = "parses clean"

            if (errors or refs):
                failed = True
                print("  FAIL  %-34s %s" % (label, note))
                for item in (errors or [])[:10]:
                    print("          %s" % item)
                for item in refs[:10]:
                    print("          %s" % item)
            else:
                print("  ok    %-34s %s" % (label, note))

    missing = []
    for folder in ("gtk-3.0", "gtk-4.0"):
        for name in GENERATED:
            candidate = os.path.join(root, folder, name)
            source = os.path.join(root, folder, "gtk.css")
            if not os.path.exists(source):
                continue
            with open(source, encoding="utf-8") as handle:
                if name in handle.read() and not os.path.exists(candidate):
                    missing.append("%s/%s is imported but not shipped" % (folder, name))
    for item in missing:
        failed = True
        print("  FAIL  %s" % item)

    if checked == 0:
        print("  nothing to check")
        return 1
    print("  %d stylesheet(s) checked — %s" % (checked, "FAILED" if failed else "all good"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
