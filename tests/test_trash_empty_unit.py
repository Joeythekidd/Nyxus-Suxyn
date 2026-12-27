"""files-trash: the weekly clean-up unit is age-limited and Trash-only, and its engine does exactly that in a temp HOME.

Sealed: the engine is run with an empty-ish PATH (only the python in use), HOME and XDG_DATA_HOME inside a temp dir,
so it can never see the real Trash. No systemctl, sudo or gio anywhere."""
import os, pathlib, subprocess, sys, tempfile
from datetime import datetime, timedelta

ROOT = pathlib.Path(__file__).resolve().parent.parent
UNIT = (ROOT / "systemd/user/nyxus-trash-empty.service").read_text()
TIMER = (ROOT / "systemd/user/nyxus-trash-empty.timer").read_text()
TIDY = ROOT / "bin/nyxus-trash-tidy"
FMT = "%Y-%m-%dT%H:%M:%S"


def test_unit_is_age_limited_and_home_trash_only():
    exec_lines = [l for l in UNIT.splitlines() if l.startswith("ExecStart=")]
    assert len(exec_lines) == 1 and "nyxus-trash-tidy --days 7" in exec_lines[0], exec_lines
    assert "gio" not in "".join(exec_lines) and "--empty" not in "".join(exec_lines)
    assert "ConditionPathExists=%h/.local/share/Trash/info" in UNIT


def test_timer_is_opt_in_weekly():
    assert "OnCalendar=weekly" in TIMER and "Persistent=true" in TIMER
    assert "WantedBy=timers.target" in TIMER


def _item(trash, name, days_ago, content="x", date=True):
    (trash / "files").mkdir(parents=True, exist_ok=True)
    (trash / "info").mkdir(parents=True, exist_ok=True)
    (trash / "files" / name).write_text(content)
    when = (datetime.now() - timedelta(days=days_ago)).strftime(FMT)
    body = "[Trash Info]\nPath=/somewhere/%s\n" % name + ("DeletionDate=%s\n" % when if date else "")
    (trash / "info" / (name + ".trashinfo")).write_text(body)


def test_engine_in_a_temp_home():
    with tempfile.TemporaryDirectory(prefix="trash-empty-test-") as td:
        home = pathlib.Path(td)
        trash = home / ".local/share/Trash"
        keep_outside = home / "Documents"
        keep_outside.mkdir()
        (keep_outside / "precious.txt").write_text("keep")
        _item(trash, "old.txt", 30)                       # older than 7 days: goes
        _item(trash, "week-plus.txt", 8)                  # goes
        _item(trash, "recent.txt", 2)                     # kept: deleted two days ago
        _item(trash, "today.txt", 0)                      # kept
        _item(trash, "nodate.txt", 40, date=False)        # no readable date: kept
        _item(trash, "future.txt", -3)                    # DeletionDate in the future: kept
        # an ancient trashed SYMLINK to a folder outside the Trash: unlinked as a link, target untouched
        _item(trash, "link-to-docs", 60)
        (trash / "files" / "link-to-docs").unlink()
        os.symlink(str(keep_outside), str(trash / "files" / "link-to-docs"))
        # an orphan info file with no file beside it: left alone
        (trash / "info" / "orphan.trashinfo").write_text("[Trash Info]\nDeletionDate=2001-01-01T00:00:00\n")
        env = {"PATH": "/nonexistent-sealed", "HOME": str(home), "XDG_DATA_HOME": str(home / ".local/share"),
               "XDG_CONFIG_HOME": str(home / ".config")}
        r = subprocess.run([sys.executable, str(TIDY), "--days", "7", "--quiet"], env=env, capture_output=True, text=True, timeout=60)
        assert r.returncode == 0, r.stderr
        files = sorted(p.name for p in (trash / "files").iterdir())
        assert files == ["future.txt", "nodate.txt", "recent.txt", "today.txt"], files
        assert (keep_outside / "precious.txt").read_text() == "keep", "a trashed symlink's target was touched"
        assert not (trash / "info" / "old.txt.trashinfo").exists()
        assert (trash / "info" / "orphan.trashinfo").exists()
        # dry run touches nothing
        r2 = subprocess.run([sys.executable, str(TIDY), "--days", "7", "--dry-run"], env=env, capture_output=True, text=True, timeout=60)
        assert r2.returncode == 0 and sorted(p.name for p in (trash / "files").iterdir()) == files


if __name__ == "__main__":
    test_unit_is_age_limited_and_home_trash_only(); test_timer_is_opt_in_weekly(); test_engine_in_a_temp_home(); print("ok")
