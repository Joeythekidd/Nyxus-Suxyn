#!/usr/bin/env bash
# Copy this repo's Quickshell + Hyprland chrome onto the current user.
# Makes a timestamped backup. Does not touch greetd, initramfs, or /etc.
#
# This is the DEVELOPER / STAGING helper. The supported install on Arch is the signed [nyxus] pacman
# repository (Settings > Updates, or `sudo pacman -S nyxus-tools nyxus-settings-defaults nyxus-apps nyxus-shell`).
#
#   tools/apply-shell.sh [--preflight-only] [--user-only] [--dev]
#     --preflight-only  check this machine, change nothing
#     --user-only       stage only the user-level parts; the privileged helpers (/usr/local/libexec) and
#                       polkit actions are skipped, so the greeter, the Store and updates will not work
#     --dev             allow a tree that is not a git checkout (a copy you made by hand)
# FAIL-CLOSED (T-0007): it refuses, before changing anything, when the tree is not a git checkout (unless
# --dev), when the preflight fails, or when the privileged parts need root and it cannot get it (unless
# --user-only). It never half-applies and then prints what it could not do.
#
# WHAT A PERSON SET STAYS (T-0152). On 2026-12-23 this script copied the generic screen file over a saved layout.
# Every file it brings now goes through one of three rules (keep.py below; the lists are at its top):
#   theirs   files that Settings, an app or the person writes (screens, own shortcuts and rules, tiling, sleep times,
#            terminals, Qt, GTK settings, sounds): copied when missing. One that nobody changed gets the new version.
#            Any other is left exactly as it is.
#   merge    settings text that is the build's own and still gets edited (hyprland.conf, its rules, colours): the new
#            version with the person's changes carried over; lines that one side only added are all kept. Where both
#            changed the same line the new line is used, and the person is told where the previous file is.
#   ours     programs, icons, fonts, walls, the shell: replaced. One that was changed here is set aside and named.
# "Nobody changed it" means: it is what the last run of this script brought (it writes that down). A value that an older
# version shipped is no proof, because Settings offers those values too. On the first update there is no such record
# (1.0.0 made none): then a file that is byte for byte a shipped version counts as unchanged, but not the times of
# Settings > Power: those stay as they are when they differ from the new ones.
# A file a person writes and nobody put in a list makes tests/test_t0152_keep_settings.py fail.
# The snapshot holds every file before it is changed. When a step fails, everything is put back; a file the person
# changed after this ran is never put back over. By hand, later: see RESTORE.txt in the snapshot.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAMP=$(date +%Y%m%d-%H%M%S)
BAK="$HOME/.local/share/nyxus/shell-bak-$STAMP"
[[ ! -e "$BAK" ]] || BAK="$BAK.$$"      # two runs in one second
PREFLIGHT="$ROOT/tools/preflight-shell.sh"

# Snapshot folder and what puts it back, by itself when a later step fails.
STAGED=0
# shellcheck disable=SC2329  # run by the EXIT trap
finish() {
  local rc=$?
  trap - EXIT
  set +e                                  # the terminal may be gone: a message nobody can read must not end this,
  trap '' INT TERM HUP                    # nor a second signal
  if (( rc && STAGED )); then
    printf 'apply-shell: a step failed (%s). Putting your files back:\n' "$rc" >&2
    python3 -I "$BAK/keep.py" undo "$BAK" --failed >&2 \
      || printf '  that did not finish. Your files are in %s (see RESTORE.txt there)\n' "$BAK" >&2
  fi
  exit "$rc"
}
trap finish EXIT
trap '' PIPE                              # closed output is a failed printf, so it ends in finish too
trap 'exit 130' INT; trap 'exit 143' TERM HUP

DEV=0; USER_ONLY=0
for _a in "$@"; do
  case "$_a" in
    --preflight-only) exec "$PREFLIGHT" ;;
    --dev) DEV=1 ;;
    --user-only) USER_ONLY=1 ;;
    -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'apply-shell: unknown option %s (see --help)\n' "$_a" >&2; exit 2 ;;
  esac
done
refuse() { printf 'apply-shell: REFUSED: %s\nNothing was changed.\n' "$1" >&2; exit 3; }

printf 'The supported install is the signed [nyxus] repository:\n'
printf '  sudo pacman -S nyxus-tools nyxus-settings-defaults nyxus-apps nyxus-shell   (or Settings > Updates)\n'
printf 'This helper copies THIS tree onto the current user, for development and staging.\n\n'

if (( ! DEV )); then
  _top="$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$_top" && "$(cd "$_top" && pwd -P)" == "$(cd "$ROOT" && pwd -P)" ]] \
    || refuse "$ROOT is not a git checkout (a copy cannot say what it is). Use the [nyxus] repository, or --dev."
fi
command -v python3 >/dev/null 2>&1 || refuse "python3 is missing (the shell needs it too)."
NEED_ROOT=0; [[ -d "$ROOT/libexec" || -d "$ROOT/polkit/actions" ]] && NEED_ROOT=1
if (( NEED_ROOT && ! USER_ONLY )) && [[ "${EUID:-$(id -u)}" -ne 0 ]] && ! sudo -n true 2>/dev/null; then
  refuse "the privileged helpers (/usr/local/libexec) and polkit actions need root, and sudo needs a password.
  Run \`sudo -v\` first and try again, or pass --user-only to stage only the user-level parts
  (then the greeter cannot authenticate, the Store cannot install and updates will not run)."
fi

printf 'Nyxus Suxyn · apply shell\n'
printf '  from  %s\n' "$ROOT"
printf '  bak   %s\n' "$BAK"

"$PREFLIGHT"

# ── EVERYTHING IN THE HOME FOLDER ─────────────────────────────────────────
# The shell, hypr, the 4K walls (T-0121), the tools (TRK-4131), icons (TRK-4132), sounds, fonts, GTK and the other
# config folders (item 2), and KDE Connect's hidden autostart entry (Q-014). What it does with a file that is there
# already is at the top of this script.
mkdir -p "$BAK"
cat > "$BAK/keep.py" <<'KEEP_PY'
"""keep.py: the part of tools/apply-shell.sh that writes into a home folder (T-0152). It writes this file into each
snapshot, so that the snapshot can be put back without the source folder.
  keep.py stage ROOT HOME BAK    bring ROOT's files into HOME; what it replaces goes to BAK first
  keep.py undo BAK [--failed]    put back what that run replaced, except what was changed since
"""
import hashlib, json, os, shutil, stat, subprocess, sys, tempfile
from collections import Counter
from fnmatch import fnmatch
from pathlib import Path

# Written by Settings, an app or the person. Each with its writer: tests/test_t0152_keep_settings.py has the table.
THEIRS = """
hypr/nyxus-monitors.conf hypr/hyprlock-accent.conf hypr/conf.d/nyxus-user-rules.conf hypr/conf.d/nyxus-user-binds.conf
hypr/conf.d/nyxus-machine.conf hypr/conf.d/nyxus-freeform.conf gtk-?.0/settings.ini gtk-?.0/look-override.css
qt?ct/qt?ct.conf ghostty/config kitty/kitty.conf alacritty/alacritty.toml btop/btop.conf cava/config
swaync/config.json sounds/nyxus/*
""".split()
# Text whose two sets of changes can be put together line by line. Everything else is a program or a picture.
MERGE = "*.conf *.css *.rasi *.qss *.theme dunst/dunstrc wlogout/layout".split()
CONFIGS = "gtk-3.0 gtk-4.0 ghostty rofi wlogout dunst swaync alacritty kitty cava btop qt5ct qt6ct".split()
SKIP = ("__pycache__", "*.pyc", "*.qmlc")
HOLE = b"@NYXUS_HOME@"                  # dunst, qt5ct and qt6ct take no ~ and no $HOME: the path is filled in here
BEGIN, END = b"NYXUS-IDLE-MANAGED:BEGIN", b"NYXUS-IDLE-MANAGED:END"   # Settings > Power writes between these two
MARK = 60                               # how long git's conflict marks are here: no settings file has such a line
MONITORS = "hypr/nyxus-monitors.conf"
IMAGE_MONITORS = "iso-builder/profile/airootfs/etc/skel/.config/" + MONITORS
FIRST_SCALE = "iso-builder/profile/airootfs/usr/local/bin/nyxus-first-scale"
PHONE = (b"[Desktop Entry]\nType=Application\nName=KDE Connect\nHidden=true\n")
STATE = ".local/state/nyxus/apply-shell"        # what the last run brought: shipped.json, and base/ for merging


def git_id(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def read(path):
    """A file's bytes, a link's target, None when there is nothing."""
    try:
        return os.fsencode(os.readlink(path)) if path.is_symlink() else path.read_bytes()
    except FileNotFoundError:
        return None


def files(top):
    for d, dirs, names in os.walk(top):
        links = [n for n in dirs if os.path.islink(os.path.join(d, n))]
        dirs[:] = sorted(n for n in dirs if n not in links and n != "__pycache__")
        for n in sorted(names + links):
            if not any(fnmatch(n, s) for s in SKIP):
                yield Path(d, n)


def put(path, data, mode, link=False):
    """The whole file or none of it; a link in its place is replaced, never written through."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".nyxus-apply.")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            if ".config" in path.parts:
                os.fsync(f.fileno())
        if link:
            os.unlink(tmp)
            os.symlink(os.fsdecode(data), tmp)
        else:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.lexists(tmp):
            os.unlink(tmp)
        raise


class Shipped:
    """Which bytes Nyxus itself ever put at a path: this checkout's history, and what the last run wrote down."""

    def __init__(self, root, state):
        self.root, self.state, self.ids, self.last = root, state, {}, {}
        try:
            self.last = dict(json.loads((state / "shipped.json").read_text()))
        except (OSError, ValueError, TypeError):
            pass
        for path, i in self.last.items():
            self.ids.setdefault(path, set()).add(i)
        self.known = bool(self.ids)             # is an unknown file somebody's work, or only older than what we can see?
        top = self.git("rev-parse", "--show-toplevel")
        if top and os.path.realpath(os.fsdecode(top.strip())) == os.path.realpath(root):
            raw = self.git("log", "--format=", "--raw", "--no-abbrev", "--no-renames", "-m", "-z") or b""
            part = raw.split(b"\0")
            for head, path in zip(part[::2], part[1::2]):
                old = head.split()
                self.ids.setdefault(os.fsdecode(path), set()).update(x.decode() for x in old[2:4])
            self.known = self.known or self.git("rev-parse", "--is-shallow-repository") == b"false\n"

    def git(self, *args):
        try:
            r = subprocess.run(["git", "-C", str(self.root), *args], capture_output=True)
        except FileNotFoundError:
            return None
        return r.stdout if r.returncode == 0 else None

    def has(self, repo, data):
        return git_id(data) in self.ids.get(repo, ())

    def untouched(self, repo, data, new):
        """Nobody changed it: it is what the last run brought. Without a record of that: a version Nyxus shipped, but
        not with other times for Settings > Power than the new ones, because somebody may have chosen those."""
        if repo in self.last:
            return git_id(data) == self.last[repo]
        m, n = block(data), block(new)
        return self.has(repo, data) and not (m and n and m[1] != n[1])

    def brought(self, repo):
        """What the last run brought, or None when there is no record of it."""
        return read(self.state / "base" / repo) if repo in self.last else None

    def versions(self, repo, new):
        """What a changed file may have started from: what the last run brought, else any shipped version. In a clone
        without its history, the new version is no answer: with it as the start, everything an old file lacks would
        pass for the person's wish."""
        last = self.brought(repo)
        if last is not None:
            return [last]
        found = []
        for i in self.ids.get(repo, ()):
            data = None if set(i) == {"0"} else self.git("cat-file", "blob", i)
            if data is not None and (self.known or data != new):
                found.append(data)
        return found


def block(data):
    """(before, the part Settings writes, after), or None when it is not there exactly once."""
    lines = data.splitlines(keepends=True)
    b, e = ([i for i, ln in enumerate(lines) if m in ln] for m in (BEGIN, END))
    if len(b) != 1 or len(e) != 1 or b[0] > e[0]:
        return None
    return b"".join(lines[:b[0]]), b"".join(lines[b[0]:e[0] + 1]), b"".join(lines[e[0] + 1:])


def both(mine, base, new):
    """One place that both sides changed. When the person only added lines there, theirs and the new ones; else None."""
    if mine[:len(base)] != base or any(BEGIN in ln for ln in mine):
        return None
    add = mine[len(base):]
    if not base:
        for a, b in ((add, new), (new, add)):                   # one side has all of the other's lines already
            if any(a[i:i + len(b)] == b for i in range(len(a) - len(b) + 1)):
                return a
        if any(ln.lstrip().startswith(b"permission") for ln in new):
            return add + new                                    # the first permission rule that matches wins
    return new + add                                            # everywhere else in these files the last line wins


def join(text):
    """git's merge with its conflicts settled: (the text, how many of the person's changes are not in it)."""
    out, lost, part = [], 0, None
    for ln in text.splitlines(keepends=True):
        mark = ln[:MARK] if ln[MARK:].rstrip() in (b"", b" mine", b" base", b" new") else b""
        if part is None and mark == b"<" * MARK:
            part = [[]]
        elif part and mark in (b"|" * MARK, b"=" * MARK) and len(part) < 3:
            part.append([])
        elif part and mark == b">" * MARK:
            got = both(*part)
            out += part[2] if got is None else got
            lost, part = lost + (got is None), None
        else:
            (out if part is None else part[-1]).append(ln)
    return b"".join(out), lost


def merge(mine, new, versions, last=None):
    """(the new version with this person's changes in it, how many of them could not be kept); None: no idea.
    last: what the last run brought, when that is known."""
    def far(v):
        a, b = Counter(mine.splitlines()), Counter(v.splitlines())
        return sum(((a - b) + (b - a)).values())

    m, n, own = block(mine), block(new), None
    if m and n:                 # the times from Settings are one thing: all of them stay, or none was ever set
        own = None if m[1] == (last and block(last) or n)[1] else m[1]
        level = lambda v: (lambda b: b[0] + n[1] + b[2] if b else v)(block(v))
        mine, versions = level(mine), [level(v) for v in versions]
    if versions:
        base = min(versions, key=far)
        with tempfile.TemporaryDirectory() as d:
            for name, data in (("mine", mine), ("base", base), ("new", new)):
                Path(d, name).write_bytes(data)
            try:
                r = subprocess.run(["git", "merge-file", "-p", "--diff3", "--marker-size=%d" % MARK, "-L", "mine", "-L", "base",
                                    "-L", "new", "mine", "base", "new"], cwd=d, capture_output=True)
            except FileNotFoundError:
                return None
        if not 0 <= r.returncode < 128:
            return None
        out, lost = join(r.stdout)
    elif own:
        out, lost = new, 1
    else:
        return None
    if own:
        a, _, z = block(out) or block(new)
        lost += not block(out)
        out = a + own + z
    return out, lost


def wanted(root):
    """Every file for a home: (its path in the repo, its place in the home, rule, bytes, mode, is it a link)."""
    def row(src, dest, rule=None, mode=None):
        repo = src.relative_to(root).as_posix()
        if rule is None:
            rule = ("theirs" if any(fnmatch(repo, p) for p in THEIRS)
                    else "merge" if any(fnmatch(repo, p) for p in MERGE) and not src.is_symlink() else "ours")
        return repo, dest, rule, read(src), mode or (0o755 if os.access(src, os.X_OK) else 0o644), src.is_symlink()

    hypr = root / "hypr"
    for f in sorted([*hypr.glob("*"), *hypr.glob("conf.d/*")]):
        if f.is_file():
            yield row(f, ".config/" + f.relative_to(root).as_posix())
    if (hypr / "scripts").is_dir():                             # lock screen + Settings call ~/.config/hypr/scripts/*
        for f in files(hypr / "scripts"):
            yield row(f, ".config/" + f.relative_to(root).as_posix(), "ours")
    for f in sorted(hypr.glob("walls/nyxus-*-4k.png")):         # only this set; other pictures there are the person's
        yield row(f, ".config/" + f.relative_to(root).as_posix(), "ours")
    for f in sorted((root / "bin").glob("*")):
        if f.is_file():
            yield row(f, ".local/bin/" + f.name, "ours", 0o755)
    if (root / FIRST_SCALE).is_file():                          # the screen file starts it at the first sign-in
        yield row(root / FIRST_SCALE, ".local/bin/nyxus-first-scale", "ours", 0o755)
    for top, dest in (("icons", ".local/share/icons"), ("sounds/nyxus", ".local/share/sounds/nyxus"),
                      ("fonts/nyxus", ".local/share/fonts/nyxus")):
        for f in files(root / top):
            if f.name != "compose_nyxus.py":                    # it makes the sounds; nobody needs it to hear them
                yield row(f, dest + "/" + f.relative_to(root / top).as_posix(), None if top == "sounds/nyxus" else "ours")
    for c in CONFIGS:
        for f in (files(root / c) if not c.startswith("gtk") else sorted((root / c).glob("*"))):
            if f.is_file() or f.is_symlink():
                yield row(f, ".config/" + f.relative_to(root).as_posix())
    # Phone link is a choice (Q-014): kdeconnectd ships a system autostart entry that would run at every sign-in,
    # whatever the switch says. This one overrides it; the shell starts the daemon when the switch is on.
    yield "", ".config/autostart/org.kde.kdeconnect.daemon.desktop", "missing", PHONE, 0o644, False


def place(bak, dest):
    """Where the snapshot has a file: .config/hypr/x as hypr/x, anything else below home/."""
    return bak / (dest[len(".config/"):] if dest.startswith(".config/") else "home/" + dest)


def some(names):
    return ", ".join(names[:12]) + (" and %d more" % (len(names) - 12) if len(names) > 12 else "")


def stage(root, home, bak):
    state = home / STATE
    shipped = Shipped(root, state)
    todo, record, bases = [], {}, {}
    kept, merged, partly, aside = [], [], [], []
    for repo, dest, rule, new, mode, link in wanted(root):
        target = home / dest
        if repo:
            record[repo] = git_id(new)
        if rule == "merge":
            bases[repo] = new
        hole = not link and HOLE in new
        fill = (lambda d: d.replace(HOLE, os.fsencode(str(home)))) if hole else (lambda d: d)
        if target.is_dir() and not target.is_symlink():
            raise SystemExit("apply-shell: %s is a folder, and a file belongs there" % target)
        old = read(target)
        write = fill(new)
        same_kind = target.is_symlink() == link
        if old is not None and not (old == write and same_kind):
            if rule == "missing":
                continue
            plain = old.replace(os.fsencode(str(home)), HOLE) if hole else old
            untouched = same_kind and (shipped.has(repo, plain) if rule == "ours" else shipped.untouched(repo, plain, new)
                                       or repo == MONITORS and repo not in shipped.last and shipped.has(IMAGE_MONITORS, plain))
            if repo.endswith("/look-override.css") and not old:
                untouched = True                                # GTK reads it as broken when it is empty
            if not untouched and rule == "theirs":
                kept.append(dest)
                continue
            if not untouched and rule == "merge" and same_kind:
                got = merge(plain, new, shipped.versions(repo, new), shipped.brought(repo))
                if got:
                    write = fill(got[0])
                    if write != old:
                        (partly if got[1] else merged).append(dest)
                else:
                    aside.append(dest)
            elif not untouched:
                aside.append(dest)
        if old == write and same_kind:
            if not link and stat.S_IMODE(target.stat().st_mode) & 0o111 != mode & 0o111:
                target.chmod(mode)
            continue
        todo.append((dest, old, write, mode, link))

    # Everything that will change is in the snapshot, and the list of it too, before the first change.
    rows = []
    for dest, old, write, _, link in todo:
        if old is not None:
            place(bak, dest).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(home / dest, place(bak, dest), follow_symlinks=False)
        rows.append([dest, None if old is None else git_id(old), git_id(write)])
    shell, new_shell = home / ".config/quickshell", home / (".config/.nyxus-quickshell-" + bak.name)
    mine = []
    if (root / "quickshell").is_dir():
        for f in files(root / "quickshell"):
            record[f.relative_to(root).as_posix()] = git_id(read(f))
        if shell.is_dir() and shipped.known:
            for f in files(shell):
                repo = "quickshell/" + f.relative_to(shell).as_posix()
                i = git_id(read(f))
                if i != record.get(repo) and i not in shipped.ids.get(repo, ()):
                    mine.append(repo[len("quickshell/"):])
        shutil.copytree(root / "quickshell", new_shell, symlinks=True)
    (bak / "changed.json").write_text(json.dumps({"home": str(home), "files": rows, "shell": new_shell.is_dir(),
                                                    "state": state.exists()}))

    for dest, _, write, mode, link in todo:
        put(home / dest, write, mode, link)
    if new_shell.is_dir():
        if os.path.lexists(shell):
            os.replace(shell, str(new_shell) + ".old")
        os.replace(new_shell, shell)
        if os.path.lexists(str(new_shell) + ".old"):
            shutil.move(str(new_shell) + ".old", bak / "quickshell")
    next_state = home / (STATE + ".new")
    shutil.rmtree(next_state, ignore_errors=True)
    for repo, data in bases.items():
        put(next_state / "base" / repo, data, 0o644)
    put(next_state / "shipped.json", json.dumps(record).encode(), 0o644)
    if state.exists():
        shutil.move(state, bak / "state")
    os.replace(next_state, state)

    print("  home  %d file(s) new or renewed" % len(todo) + (", and the shell" if (root / "quickshell").is_dir() else ""))
    if kept:
        print("  keep  yours, left as they are: " + some(kept))
    if merged:
        print("  keep  renewed, with your changes in them: " + some(merged))
    if partly:
        print("  note  renewed, but some lines you changed are different in this version too, and the new ones are used:\n"
              "        %s\n        your previous files are in %s" % (some(partly), bak))
    if aside:
        print("  note  replaced, and not a version this script knows: %s\n        your previous files are in %s" % (some(aside), bak))
    if mine:
        print("  note  the shell's folder is replaced as a whole. Not from Nyxus in the old one: %s\n"
              "        it is in %s" % (some(mine), bak / "quickshell"))


def undo(bak, failed):
    plan = bak / "changed.json"
    if not plan.exists():                                       # it stopped while the snapshot was being made
        for d in bak.parents[3].glob(".config/.nyxus-quickshell-" + bak.name):
            shutil.rmtree(d)
        print("  back  nothing to put back")
        return
    todo = json.loads(plan.read_text())
    home, left = Path(todo["home"]), []
    for folder in {(home / dest).parent for dest, _, _ in todo["files"]}:
        for half in folder.glob(".nyxus-apply.*"):              # stopped in the middle of writing this one
            half.unlink()
    for dest, old, new in reversed(todo["files"]):
        target, saved = home / dest, place(bak, dest)
        now = read(target)
        if (None if now is None else git_id(now)) != new:
            if (None if now is None else git_id(now)) != old:
                left.append(dest)
            continue
        if old is None:
            target.unlink()
        elif old != new and os.path.lexists(saved):
            shutil.copy2(saved, str(target) + ".nyxus-undo", follow_symlinks=False)
            os.replace(str(target) + ".nyxus-undo", target)
    shell, tmp = home / ".config/quickshell", home / (".config/.nyxus-quickshell-" + bak.name)
    before = next((p for p in (Path(str(tmp) + ".old"), bak / "quickshell") if os.path.lexists(p)), None)
    if todo["shell"]:
        if not tmp.exists() and os.path.lexists(shell):         # the new one had taken its place
            shutil.rmtree(shell) if failed else shutil.move(shell, bak / "quickshell.undone")
        if before:
            shutil.move(before, shell)
        shutil.rmtree(tmp, ignore_errors=True)
    shutil.rmtree(home / (STATE + ".new"), ignore_errors=True)
    if (bak / "state").exists():
        shutil.rmtree(home / STATE, ignore_errors=True)
        shutil.move(bak / "state", home / STATE)
    elif todo.get("state") is False:                            # there was no record before; this run's is not true any more
        shutil.rmtree(home / STATE, ignore_errors=True)
    plan.rename(bak / "changed.json.undone")
    print("  back  everything is as it was before" + (", except what was changed since: " + some(left) if left else ""))


if __name__ == "__main__":
    if sys.argv[1] == "stage":
        stage(*map(Path, sys.argv[2:5]))
    else:
        undo(Path(sys.argv[2]), "--failed" in sys.argv)
KEEP_PY
KEEP="$BAK/keep.py"
cat > "$BAK/RESTORE.txt" <<EOF
Nyxus Suxyn rollback snapshot
Created: $(date -Is)

This folder has every file that was replaced, as it was before. Put all of it back with:
  python3 -I ${KEEP@Q} undo ${BAK@Q}
What you changed after the update (your screens, for example) stays as you have it now.
EOF
STAGED=1
python3 -I "$BAK/keep.py" stage "$ROOT" "$HOME" "$BAK"
printf '  snap  what was replaced is in %s\n' "$BAK"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) printf '  warn  ~/.local/bin is not on your PATH — add it or the shell cannot find its tools\n' >&2 ;;
esac

# ── THE PRIVILEGED HELPERS ───────────────────────────────────────────────
# Eleven helpers belong at /usr/local/libexec: greeter authentication, the
# Store's package installs, updates, the pre-update snapshot, the system
# sound default, the welcome screen's security toggles, plus accounts,
# login configuration, parental controls, USB watching and Widevine. The
# shell calls them by absolute path because they are the privilege boundary.
#
# They were never staged by anything — they simply existed on the author's
# disk, so nothing noticed. Everywhere else the Store could not install and
# the Quickshell greeter could not check a password.
#
# This script is deliberately root-free (see the icons note below), so this
# is the one place it asks. If it cannot elevate it prints the exact command
# rather than failing silently, which is the whole family of bugs this audit
# was about.
if (( USER_ONLY )); then
  printf '  lib   privileged helpers skipped (--user-only): the greeter, the Store and updates will not work\n' >&2
elif [[ -d "$ROOT/libexec" ]]; then
  _lx=/usr/local/libexec
  _n=$(find "$ROOT/libexec" -maxdepth 1 -type f | wc -l)
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    install -d "$_lx"; install -m755 "$ROOT/libexec"/* "$_lx/"
    printf '  lib   installed %s privileged helpers to %s\n' "$_n" "$_lx"
  elif sudo -n true 2>/dev/null; then
    sudo install -d "$_lx"; sudo install -m755 "$ROOT/libexec"/* "$_lx/"
    printf '  lib   installed %s privileged helpers to %s (via sudo)\n' "$_n" "$_lx"
  else
    printf '  lib   %s privileged helpers NOT installed — they need root.\n' "$_n" >&2
    printf '        Without them the greeter cannot authenticate, the Store\n' >&2
    printf '        cannot install, and updates will not run. Run:\n\n' >&2
    printf '          sudo install -d %s\n' "$_lx" >&2
    printf '          sudo install -m755 %s/libexec/* %s/\n\n' "$ROOT" "$_lx" >&2
  fi
fi

# ── THE POLKIT ACTIONS ────────────────────────────────────── WIP-631 ──
# A libexec helper is only half of the privilege boundary. The other half
# is the polkit action that authorises it: pkexec matches on the annotated
# `org.freedesktop.policykit.exec.path`, so a helper with no action is a
# helper nobody can invoke.
#
# All seventeen com.nyxus.* actions existed only on the author's disk. On
# any other machine Settings' account, firewall, backup, update, sound,
# parental, USB and Widevine controls had no action to match, and the live
# ISO's Install button had none either.
if (( USER_ONLY )); then
  printf '  pk    polkit actions skipped (--user-only)\n' >&2
elif [[ -d "$ROOT/polkit/actions" ]]; then
  _pk=/usr/share/polkit-1/actions
  _pn=$(find "$ROOT/polkit/actions" -maxdepth 1 -name '*.policy' | wc -l)
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    install -d "$_pk"; install -m644 "$ROOT/polkit/actions"/*.policy "$_pk/"
    printf '  pk    installed %s polkit actions to %s\n' "$_pn" "$_pk"
  elif sudo -n true 2>/dev/null; then
    sudo install -d "$_pk"; sudo install -m644 "$ROOT/polkit/actions"/*.policy "$_pk/"
    printf '  pk    installed %s polkit actions to %s (via sudo)\n' "$_pn" "$_pk"
  else
    printf '  pk    %s polkit actions NOT installed — they need root.\n' "$_pn" >&2
    printf '        Without them every privileged Settings control is refused\n' >&2
    printf '        or asks for a root password it should not need. Run:\n\n' >&2
    printf '          sudo install -m644 %s/polkit/actions/*.policy %s/\n\n' "$ROOT" "$_pk" >&2
  fi
fi

# ── THE ICON THEME ────────────────────────────────────────── TRK-4132 ──
# The dock tile is a live shader, but the GLYPH etched into its face is
# an SVG pulled from the icon theme by Quickshell.iconPath(). 51 of those
# glyphs are Nyxus's own and exist in no other theme.
#
# NYXUS-Dark was referenced by gtk-3.0/settings.ini, gtk-4.0/settings.ini
# and the firstboot icon-cache hook — and shipped by none of them. It
# lived in /usr/share/icons on the build machine only. Everywhere else
# every Nyxus app fell back to application-x-executable.
#
# Installed per-user so no root is needed; ~/.local/share/icons wins over
# /usr/share/icons in the XDG lookup order.
if [[ -d "$ROOT/icons" ]] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
  for theme in "$HOME/.local/share/icons"/*/; do
    [[ -f "$theme/index.theme" ]] && \
      gtk-update-icon-cache -q -f -t "$theme" 2>/dev/null || true
  done
fi

# nyxus-4k is the default icon theme (T-0121). Best-effort: no gsettings, no session bus or no schema is
# not a failed install. Only when the theme really landed, and only over a default: an icon theme somebody chose
# stays, and so does Magma's, which belongs to that look. The old name goes into the rollback notes.
if [[ -f "$HOME/.local/share/icons/nyxus-4k/index.theme" ]] && command -v gsettings >/dev/null 2>&1; then
  _old_icons="$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || true)"
  case "$_old_icons" in
    "'nyxus-4k'") ;;
    ''|"''"|"'Adwaita'"|"'hicolor'"|"'NYXUS-Dark'"|"'NYXUS-Rose'")
      if gsettings set org.gnome.desktop.interface icon-theme nyxus-4k 2>/dev/null; then
        printf '  icon  icon-theme set to nyxus-4k\n'
        [[ -z "$_old_icons" ]] \
          || printf '  gsettings set org.gnome.desktop.interface icon-theme %s\n' "$_old_icons" >> "$BAK/RESTORE.txt"
      else
        printf '  warn  could not set the icon-theme with gsettings\n' >&2
      fi ;;
    *) printf '  keep  your icon theme %s\n' "$_old_icons" ;;
  esac
fi
# ── SOUND THEME ───────────────────────────────────────────────────────────
# Same finding as the icons above, one layer further out. bin/nyxus-sound.sh
# resolves in this order:
#     1) ~/.local/share/sounds/nyxus/<event>.oga     (user override)
#     2) /usr/share/sounds/nyxus/<event>.oga         (system theme)
#     3) canberra-gtk-play -i <event>                (freedesktop fallback)
# and index.theme carries Inherits=freedesktop, so a missing theme never
# errors -- the desktop just plays stock sounds. Nothing in the repo installed
# it anywhere, on any path.
#
# The sounds are in the home folder (tier 1) because this script needs no root for that. The ISO stages tier 2.
if [[ -d "$ROOT/fonts/nyxus" ]] && command -v fc-cache >/dev/null 2>&1; then
  fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
fi

# ── THE ACCENT ────────────────────────────────────────────────────────────
# The new files come in the shipped colours. nyxus-apply-accent puts the person's own accent into them, as Settings
# does; with the shipped one ("galaxy"), or when no settings file was renewed, there is nothing to do.
_accent="$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1])).get("active", ""))' \
  "$HOME/.config/nyxus/accent.json" 2>/dev/null || true)"
if [[ -n "$_accent" && "$_accent" != galaxy ]] && grep -q '"\.config/' "$BAK/changed.json" && [[ -x "$ROOT/bin/nyxus-apply-accent" ]]; then
  if "$ROOT/bin/nyxus-apply-accent" "$_accent" >/dev/null; then printf '  keep  your accent colours (%s)\n' "$_accent"
  else printf '  warn  could not put your accent colours (%s) into the new files; choose them again in Settings\n' "$_accent" >&2; fi
fi

STAGED=0                                  # all of it is done: a closed terminal takes nothing back from here on
printf 'done. reload:  qs ipc call nyxus reload\n'
printf 'undo:          python3 -I %q undo %q\n' "$BAK/keep.py" "$BAK"
