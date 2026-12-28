#!/usr/bin/env python3
"""T-0100, audit pack 6: A12, A13, F5, E8, C12. The shipped files are RUN here, not only looked at.

  A12  "Previous versions" (bin/nyxus-context-menu.sh): when snapper refuses, fails, hangs or its folder is closed, that is what
       the person reads. "No previous versions" is only said after every snapshot was really looked at.
  A13  Calendar write-back (quickshell/nyxus_calendars.py): what a server's event says and the calendar cannot show (organizer,
       the guests' answers, complex repeat rules, exceptions, unknown fields) is still there after an edit.
  F5   Alarms and timers (quickshell/Sys.qml, with the real Reminders.qml): shown and ringing under Do Not Disturb, Quiet Hours
       and with the interface sounds off, with a real alarm sound, until they are answered.
  E8   The text editor (quickshell/Editor.qml): a key does no work that grows with the file; very long files open as a preview
       that nothing can save over the file.
  C12  The failing-disk message (bin/nyxus-smart-toast): smartd is never held up, everybody gets it, and it says what to do.
  Lint: bash -n, Qt 6 qmllint, scripts/check-personal.py on what this pack touches.

Sealed: every program a shipped line calls is a stand-in in a scratch folder that is the whole PATH; the calendar server is a
local one with its own certificate. Nothing here reaches the session, the bus, the speakers or the network.

    python3 tests/test_audit_pack_wave1_6.py            exit 0 = PASS
"""
import importlib.util
import json
import os
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
QS = ROOT / "quickshell"
QT6 = pathlib.Path("/usr/lib/qt6/bin")               # /usr/bin/qmllint and qmltestrunner are Qt 5's on Arch
BASH = "/usr/bin/bash"
TOOLS = ["awk", "basename", "bash", "cat", "chmod", "cp", "cut", "date", "dirname", "env", "grep", "id", "ln", "ls", "mkdir", "mktemp", "mv", "printf",
         "readlink", "realpath", "rm", "sed", "seq", "sh", "sleep", "sort", "stat", "tail", "tee", "timeout", "touch", "tr", "true", "wc"]


def wait_for(cond, secs=8.0):
    end = time.monotonic() + secs
    while time.monotonic() < end:
        if cond():
            return True
        time.sleep(0.02)
    return bool(cond())


class Box(unittest.TestCase):
    """A scratch folder; `bin` in it holds the stand-ins and links to a few plain tools, and is the whole PATH."""

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0100-"))
        self.addCleanup(self.clean)
        self.bin = self.t / "bin"
        self.bin.mkdir()
        for tool in TOOLS:
            os.symlink(shutil.which(tool, path="/usr/bin:/bin"), self.bin / tool)
        self.env = {"PATH": str(self.bin), "HOME": str(self.t / "home"), "XDG_RUNTIME_DIR": str(self.t / "none"), "W": str(self.t), "LANG": "C.UTF-8"}
        (self.t / "home").mkdir()

    def clean(self):
        subprocess.run(["/usr/bin/chmod", "-R", "u+rwX", str(self.t)], check=False)
        shutil.rmtree(self.t, ignore_errors=True)

    def stub(self, name, body):
        p = self.bin / name
        if p.is_symlink() or p.exists():
            p.unlink()
        p.write_text("#!/usr/bin/bash\n" + body + "\n")
        p.chmod(0o755)

    def got(self, name):
        p = self.t / name
        return p.read_text() if p.exists() else ""


# ══ A12 ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════
class A12_PreviousVersions(Box):
    """`nyxus-context-menu.sh act prev-versions FILE` with a stand-in snapper, as the menu row starts it."""

    ROW = "%s | single |  | Mon 21 Dec 2026 10:00:0%s PM | root | number | timeline | "

    def setUp(self):
        super().setUp()
        self.sub = self.t / "data"
        self.file = self.sub / "docs" / "letter.txt"
        self.file.parent.mkdir(parents=True)
        self.file.write_text("today\n")
        self.stub("notify-send", 'printf "%s\\n" "$*" >> "$W/said"')
        self.stub("rofi", 'cat > "$W/rows.$(ls "$W" | grep -c "^rows")"; [ -s "$W/pick" ] || exit 1; cat "$W/pick"')
        self.stub("qs", 'echo "$*" >> "$W/qs"')
        self.stub("hyprctl", "exit 1")
        self.stub("snapper", 'echo "$*" >> "$W/asked"\ncase "$*" in *list-configs*) . "$W/configs" ;; *) . "$W/list" ;; esac')
        self.answer("configs", 'echo "root,/"; echo "data,%s"' % self.sub)

    def answer(self, what, body):
        (self.t / what).write_text(body + "\n")

    def snapshots(self, *nums, having=()):
        self.answer("list", "echo ' # | Type | Pre # | Date | User | Cleanup | Description | Userdata'; echo '---+---'; echo '0  | single |  |  | root |  | current |'\n"
                    + "\n".join("echo '%s'" % (self.ROW % (n, n)) for n in nums))
        for n in nums:
            d = self.sub / ".snapshots" / str(n) / "snapshot" / "docs"
            d.mkdir(parents=True)
            if n in having:
                (d / "letter.txt").write_text("version %d\n" % n)

    def ask(self, target=None):
        (self.t / "said").unlink(missing_ok=True)
        r = subprocess.run([BASH, str(ROOT / "bin/nyxus-context-menu.sh"), "act", "prev-versions", str(target or self.file)], env=self.env, cwd=self.t,
                           capture_output=True, text=True, timeout=40)
        time.sleep(0.05)
        return r.returncode, self.got("said")

    def test_a_refusal_is_said_as_a_refusal(self):
        """Snapper's own words for an account that is not in ALLOW_USERS. Some versions say them and still exit 0."""
        for code, stream in ((1, ">&2"), (0, ">&2"), (0, "")):
            self.answer("list", 'echo "No permissions." %s; exit %d' % (stream, code))
            rc, said = self.ask()
            self.assertEqual(rc, 0)
            self.assertNotIn("No previous versions", said)
            self.assertIn("Could not check for previous versions", said)
            self.assertIn("This account is not allowed to read the snapshots (Snapper: No permissions).", said)
            self.assertIn("letter.txt may still have earlier versions. Settings ▸ Recovery can look for them", said)

    def test_any_other_error_is_quoted(self):
        for body, words in (('echo "Unknown config." >&2; exit 1', "Snapper could not list the snapshots: Unknown config."),
                            ('echo "Failure (org.freedesktop.DBus.Error.ServiceUnknown)." >&2; exit 1', "Failure (org.freedesktop.DBus.Error.ServiceUnknown)."),
                            ("exit 7", "Snapper stopped with error 7.")):
            self.answer("list", body)
            rc, said = self.ask()
            self.assertIn(words, said)
            self.assertNotIn("No previous versions", said)
        self.answer("configs", 'echo "Failure (dbus)." >&2; exit 1')
        rc, said = self.ask()
        self.assertIn("Snapper could not say which folders have snapshots: Failure (dbus).", said)
        self.assertNotIn("No snapshot covers", said)

    def test_a_snapper_that_never_answers_is_given_up(self):
        self.stub("timeout", '[ "$1" = 20 ] || exit 99; shift; exec /usr/bin/timeout 0.3 "$@"')
        self.answer("list", "exec sleep 30")
        rc, said = self.ask()
        self.assertIn("Snapper did not answer within 20 seconds.", said)

    @unittest.skipIf(os.getuid() == 0, "root may enter every folder")
    def test_a_closed_snapshot_folder_is_not_an_empty_one(self):
        """snapper lists them, but .snapshots belongs to root alone, so `-e` is false for every version there is."""
        self.snapshots(1, 2, having=(1, 2))
        (self.sub / ".snapshots").chmod(0)
        rc, said = self.ask()
        self.assertIn("This account is not allowed to open 2 of the 2 snapshots in %s/.snapshots." % self.sub, said)
        self.assertNotIn("No previous versions", said)
        (self.sub / ".snapshots").chmod(0o755)
        (self.sub / ".snapshots/2/snapshot").chmod(0o600)                  # one of them only: what can be seen is offered
        rc, said = self.ask()
        self.assertEqual(said, "")
        self.assertEqual([l.split()[0] for l in self.got("rows.1").splitlines()], ["1"])

    def test_none_is_only_said_when_every_snapshot_was_looked_at(self):
        self.snapshots(1, 2, 3)
        self.assertIn("No previous versions of letter.txt: it is in none of the 3 snapshots.", self.ask()[1])
        self.answer("list", "true")
        self.assertIn("No previous versions of letter.txt: there are no snapshots yet.", self.ask()[1])
        self.answer("configs", 'echo "other,/somewhere/else"')
        self.assertIn("No snapshot covers this file.", self.ask()[1])

    def test_the_configs_come_from_snapper(self):
        """The nearest folder wins, "/" covers the rest, and nothing is read from /etc/snapper/configs (root's alone by default,
        and a copy left there was taken for a config)."""
        self.snapshots(1, having=(1,))
        self.ask()
        self.assertIn("-c data list", self.got("asked"))
        self.answer("configs", 'echo "data2,%s/dat"; echo "root,/"' % self.t)       # .../dat is not above .../data
        self.ask()
        self.assertIn("-c root list", self.got("asked"))
        self.assertNotIn("data2", self.got("asked"))
        code = "\n".join(l.split("#")[0] for l in (ROOT / "bin/nyxus-context-menu.sh").read_text().splitlines())
        self.assertNotIn("/etc/snapper/configs", code)

    def test_the_versions_are_offered_and_come_back_beside_the_file(self):
        self.snapshots(4, 5, 6, having=(4, 6))
        (self.t / "pick").write_text(" 4  whatever\n")
        rc, said = self.ask()
        self.assertEqual([l.split()[0] for l in self.got("rows.0").splitlines()], ["4", "6"])
        self.assertIn("Restored to letter.txt.restored-4", said)
        self.assertEqual((self.file.read_text(), (self.file.parent / "letter.txt.restored-4").read_text()), ("today\n", "version 4\n"))

    def test_a_failed_restore_says_why(self):
        self.snapshots(4, having=(4,))
        (self.t / "pick").write_text(" 4  whatever\n")
        self.stub("cp", 'echo "cp: cannot create regular file: No space left on device" >&2; exit 1')
        self.assertIn("Restore failed: No space left on device", self.ask()[1])

    def test_the_offer_opens_recovery(self):
        self.answer("list", 'echo "No permissions." >&2; exit 1')
        self.ask()
        self.assertIn("Look in Settings ▸ Recovery…", self.got("rows.0"))
        self.assertEqual(self.got("qs"), "", "nothing opens by itself")
        (self.t / "pick").write_text(" Look in Settings ▸ Recovery…\n")
        self.ask()
        self.assertTrue(wait_for(lambda: self.got("qs")))
        self.assertEqual(self.got("qs"), "ipc call qmlsettings at recovery\n")


# ══ A13 ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════
def ics(*lines, before=()):
    return "\r\n".join(["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Somebody//Else//EN", *before, *lines, "END:VCALENDAR", ""])


NY = ["BEGIN:VTIMEZONE", "TZID:America/New_York", "X-LIC-LOCATION:America/New_York", "BEGIN:STANDARD", "DTSTART:19701101T020000",
      "RRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU", "TZOFFSETFROM:-0400", "TZOFFSETTO:-0500", "TZNAME:EST", "END:STANDARD", "END:VTIMEZONE"]
OUTLOOK_ZONE = ["BEGIN:VTIMEZONE", "TZID:Eastern Standard Time", "BEGIN:STANDARD", "DTSTART:16010101T020000", "TZOFFSETFROM:-0400", "TZOFFSETTO:-0500",
                "RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=1SU;BYMONTH=11", "END:STANDARD", "END:VTIMEZONE"]
ANA = 'ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED;CN="Ana: Lee";X-NUM-GUESTS=0:mailto:ana@example.org'
BEN = "ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=OPT-PARTICIPANT;PARTSTAT=DECLINED;CN=Ben;X-RESPONSE-COMMENT=away:mailto:ben@example.org"
GOOGLE = ics("BEGIN:VEVENT", "DTSTART;TZID=America/New_York:20270105T100000", "DTEND;TZID=America/New_York:20270105T110000",
             "RRULE:FREQ=MONTHLY;UNTIL=20271231T045959Z;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1", "RDATE;TZID=America/New_York:20270220T100000",
             "EXDATE;TZID=America/New_York:20270226T100000", "DTSTAMP:20261201T000000Z", "ORGANIZER;CN=Olga:mailto:olga@example.org", "UID:g1@google.com",
             ANA, BEN, "CREATED:20261201T000000Z", "DESCRIPTION:Numbers\\, please", "LAST-MODIFIED:20261201T000000Z", "LOCATION:Room 4", "SEQUENCE:3",
             "STATUS:TENTATIVE", "SUMMARY:Month end", "TRANSP:TRANSPARENT", "X-GOOGLE-CONFERENCE:https://meet.example.org/abc-defg-hij",
             "BEGIN:VALARM", "ACTION:EMAIL", "ATTENDEE:mailto:ana@example.org", "SUMMARY:Alarm", "DESCRIPTION:x", "TRIGGER:-P0DT0H30M0S", "END:VALARM", "END:VEVENT",
             before=["CALSCALE:GREGORIAN", "X-WR-TIMEZONE:America/New_York", *NY])
APPLE = ics("BEGIN:VEVENT", "CREATED:20261201T000000Z", "UID:APPLE-1", "DTSTART:20270106T150000Z", "DURATION:PT45M", "SUMMARY:Coffee", "LOCATION:Cafe Luna\\nMain St",
            'X-APPLE-STRUCTURED-LOCATION;VALUE=URI;X-TITLE="Cafe Luna":geo:40.1,-70.2', "GEO:40.1;-70.2", "X-APPLE-TRAVEL-DURATION;VALUE=DURATION:PT15M", "SEQUENCE:0", "DTSTAMP:20261201T000000Z",
            "BEGIN:VALARM", "X-WR-ALARMUID:A1", "UID:A1", "TRIGGER:-PT15M", "ACTION:AUDIO", "ATTACH;VALUE=URI:Chord", "END:VALARM",
            "BEGIN:VALARM", "UID:A2", "TRIGGER;VALUE=DATE-TIME:19760401T005545Z", "ACTION:NONE", "END:VALARM", "END:VEVENT")
OUTLOOK = ics("BEGIN:VEVENT", "ORGANIZER;CN=Me:MAILTO:me@example.org", ANA, "DESCRIPTION;LANGUAGE=en-US:Agenda", "UID:040000008200E00074", "RRULE:FREQ=WEEKLY;UNTIL=20270331T140000Z;INTERVAL=1;BYDAY=WE;WKST=SU",
              "EXDATE;TZID=Eastern Standard Time:20270113T090000,20270120T090000", "SUMMARY;LANGUAGE=en-US:Standup", "DTSTART;TZID=Eastern Standard Time:20270106T090000",
              "DTEND;TZID=Eastern Standard Time:20270106T093000", "CLASS:PRIVATE", "PRIORITY:5", "CATEGORIES:Work,Blue category", "SEQUENCE:7", "X-MICROSOFT-CDO-BUSYSTATUS:OOF",
              "X-ALT-DESC;FMTTYPE=text/html:<b>Agenda</b>", "END:VEVENT",
              "BEGIN:VEVENT", "ORGANIZER;CN=Me:MAILTO:me@example.org", ANA, "UID:040000008200E00074", "RECURRENCE-ID;TZID=Eastern Standard Time:20270127T090000", "SUMMARY:Standup (late)",
              "DTSTART;TZID=Eastern Standard Time:20270127T110000", "DTEND;TZID=Eastern Standard Time:20270127T113000", "SEQUENCE:8", "X-MICROSOFT-CDO-BUSYSTATUS:BUSY", "END:VEVENT",
              before=["METHOD:PUBLISH", *OUTLOOK_ZONE])


class A13_CalendarWriteBack(Box):
    """The real calendar-io.py, as the window calls it, against the local CalDAV server of quickshell/tests/fixtures."""

    @classmethod
    def setUpClass(cls):
        cls.certs = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0100-ca-"))
        cls.addClassCleanup(shutil.rmtree, cls.certs, True)
        if not shutil.which("openssl"):
            raise unittest.SkipTest("openssl is not installed")
        subprocess.run(["sh", str(QS / "tests/fixtures/mkcert.sh"), str(cls.certs)], check=True, capture_output=True)
        spec = importlib.util.spec_from_file_location("nyx_caldav_fixture", QS / "tests/fixtures/caldav_fixture.py")
        cls.fx = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.fx)

    def setUp(self):
        super().setUp()
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        self.srv = self.t / "srv"
        self.servers = self.fx.serve(str(self.srv), port, str(self.certs / "server.pem"), str(self.certs / "server.key"), 0, "me@example.org", "pw")
        self.addCleanup(self.close)
        self.base = "https://127.0.0.1:%d" % port
        shutil.copy(QS / "tests/stubs/secret-tool", self.bin / "secret-tool")
        self.env.update(SSL_CERT_FILE=str(self.certs / "ca.pem"), TZ="America/New_York", PYTHONDONTWRITEBYTECODE="1")

    def close(self):
        for s in self.servers:
            s.shutdown()
            s.server_close()

    def run_py(self, script, *args, stdin=None):
        r = subprocess.run([sys.executable, str(QS / script), *args], env=self.env, cwd=self.t, input=stdin, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.stderr, "")
        return json.loads(r.stdout)

    def io(self, op, *args):
        return self.run_py("calendar-io.py", op, *(a if isinstance(a, str) else json.dumps(a) for a in args))

    def account(self, text):
        self.file = self.srv / "cal/work/e.ics"
        self.file.write_bytes(text.encode())
        r = self.run_py("nyxus_accounts.py", "add", stdin=json.dumps({"server": self.base + "/", "user": "me@example.org", "password": "pw",
                                                                    "calendars": [{"url": self.base + "/cal/u/work/", "name": "Work"}]}))
        self.assertTrue(r["ok"], r)
        self.cid = next(c["id"] for c in self.io("calendars")["calendars"] if c.get("sub"))

    def events(self):
        """What the calendar holds of the server's events."""
        return json.loads(next((self.t / "home").rglob(self.cid + ".json")).read_text())["items"]

    def one(self, day=""):
        return next(i for i in self.events() if (i.get("occOf") or "") == day)

    def save(self, _id=None, **change):
        r = self.io("save", {"id": _id or self.one()["id"], "scope": "all", **change})
        self.assertTrue(r.get("ok"), r)
        return r

    def lines(self):
        raw = self.file.read_bytes().decode()
        if "PRODID:-//Nyxus" in raw:                                       # written here, not the fixture as it was put there
            self.assertTrue(all(len(ln.encode()) <= 75 for ln in raw.split("\r\n")), "folded")
        return raw.replace("\r\n ", "").split("\r\n")

    def differs(self, text):
        """(gone, new) lines against `text`, without the stamps."""
        old, new = text.split("\r\n"), self.lines()
        plain = lambda a, b: [x for x in a if x not in b and not x.startswith(("DTSTAMP", "LAST-MODIFIED", "PRODID"))]      # noqa: E731
        return plain(old, new), plain(new, old)

    def editor(self, it):
        """What the event window sends when Save is pressed (CalendarApp.edPayload): every field, changed or not."""
        end = it.get("end") or it["due"]
        return dict(title=it["title"], date=it["due"][:10], endDate=end[:10], start=it["due"][11:16], end=end[11:16], allDay=it["all_day"], category=it["category"], calendar=it["calendar"],
                    repeat=it["repeat"], alerts=it.get("alerts") or ([it["remind"]] if it["remind"] >= 0 else []), interval=it.get("interval", 1), weekdays=it.get("weekdays", []),
                    monthNth=it.get("monthNth", 0), count=it.get("count", 0), until=it.get("until", ""), tz=it.get("tz", ""), location=it["location"], notes=it["notes"], invitees=it.get("invitees", []))

    def test_google_a_new_title_changes_the_title(self):
        self.account(GOOGLE)
        self.save(**{**self.editor(self.one()), "title": "Month end, moved"})
        self.assertEqual(self.differs(GOOGLE), (["SUMMARY:Month end"], ["SUMMARY:Month end\\, moved"]), "somebody else organizes it: SEQUENCE is theirs")
        self.assertNotIn("DTSTAMP:20261201T000000Z", self.lines())

    def test_a_save_without_a_change_sends_the_same_event(self):
        for text in (GOOGLE, APPLE, OUTLOOK):
            with self.subTest(text[90:140]):
                shutil.rmtree(self.t / "home")
                (self.t / "home").mkdir()
                self.account(text)
                self.io("save", {"id": self.one()["id"], "scope": "all", **self.editor(self.one())})
                gone, new = self.differs(text)
                self.assertEqual(([x for x in gone if x != "METHOD:PUBLISH"], new), ([], []), "a stored event has no METHOD (RFC 4791 §4.1)")

    def test_google_another_time(self):
        self.account(GOOGLE)
        self.save(start="13:00", end="14:30")
        gone, new = self.differs(GOOGLE)
        self.assertEqual(sorted(x.split(":")[0].split(";")[0] for x in new), ["DTEND", "DTSTART", "EXDATE", "RRULE"], "and nothing else")
        self.assertIn("DTSTART;TZID=America/New_York:20270105T130000", new)
        self.assertIn("DTEND;TZID=America/New_York:20270105T143000", new)
        self.assertIn("RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1;UNTIL=20271231T045959Z", new, "the rule keeps its meaning, the end its day")
        self.assertIn("EXDATE;TZID=America/New_York:20270226T130000", new, "the skipped day is still skipped")
        for line in (ANA, BEN, "ORGANIZER;CN=Olga:mailto:olga@example.org", "RDATE;TZID=America/New_York:20270220T100000"):
            self.assertIn(line, self.lines())

    def test_on_the_15th_moves_with_its_start(self):
        text = ics("BEGIN:VEVENT", "UID:m1", "DTSTAMP:20261201T000000Z", "DTSTART;VALUE=DATE:20270115", "DTEND;VALUE=DATE:20270116", "RRULE:FREQ=MONTHLY;BYMONTHDAY=15;WKST=SU", "SUMMARY:Rent", "END:VEVENT")
        self.account(text)
        self.save(occ="2027-02-15", date="2027-02-16")
        gone, new = self.differs(text)
        self.assertEqual(sorted(new), ["DTEND;VALUE=DATE:20270117", "DTSTART;VALUE=DATE:20270116", "RRULE:FREQ=MONTHLY;BYMONTHDAY=16;WKST=SU", "SEQUENCE:1"])

    def test_a_rule_that_is_changed_here_is_replaced(self):
        self.account(GOOGLE)
        self.save(repeat="weekly", weekdays=[1], until="2027-06-30", monthNth=0)
        self.assertEqual([ln for ln in self.lines() if ln.startswith("RRULE") and "WEEKLY" in ln], ["RRULE:FREQ=WEEKLY;BYDAY=TU;UNTIL=20270701T035959Z"], "RFC 5545: UNTIL in UTC")
        self.save(repeat="none")
        left = "\n".join(self.lines()).split("BEGIN:VEVENT")[1]
        for name in ("RRULE", "RDATE", "EXDATE"):
            self.assertNotIn("\n" + name, left)
        self.assertIn(ANA, left)

    def test_the_guests(self):
        self.account(GOOGLE)
        guests = [g for g in self.one()["invitees"] if g["email"] != "ben@example.org"]
        self.assertEqual(len(guests), 1)
        self.save(invitees=guests + [{"name": "Cid", "email": "cid@example.org"}])
        self.assertEqual(self.differs(GOOGLE), ([BEN], ['ATTENDEE;CN="Cid";ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:cid@example.org']))

    def test_skipping_a_day_and_taking_it_back(self):
        self.account(GOOGLE)
        r = self.io("delete", self.one()["id"], "one", "2027-03-31")
        self.assertTrue(r["ok"], r)
        self.assertEqual(self.differs(GOOGLE), ([], ["EXDATE;TZID=America/New_York:20270331T100000"]))
        self.assertTrue(self.io("restore", r["undo"])["ok"])
        self.assertEqual(self.differs(GOOGLE), ([], []))

    def test_one_day_of_a_series_keeps_organizer_and_answers(self):
        self.account(GOOGLE)
        self.save(scope="one", occ="2027-03-31", date="2027-04-01", start="15:00", end="16:00", title="Month end (late)")
        gone, new = self.differs(GOOGLE)
        self.assertEqual(gone, [])
        day = "\n".join(self.lines()).split("BEGIN:VEVENT")[2]
        for line in ("RECURRENCE-ID;TZID=America/New_York:20270331T100000", "DTSTART;TZID=America/New_York:20270401T150000", "DTEND;TZID=America/New_York:20270401T160000",
                     "SUMMARY:Month end (late)", "UID:g1@google.com", "ORGANIZER;CN=Olga:mailto:olga@example.org", ANA, BEN, "X-GOOGLE-CONFERENCE:https://meet.example.org/abc-defg-hij"):
            self.assertIn("\n" + line + "\n", day)
        for name in ("RRULE", "RDATE", "EXDATE"):
            self.assertNotIn("\n" + name, day)
        self.io("sub-refresh", self.cid)
        self.assertEqual(self.one("2027-03-31")["due"], "2027-04-01T15:00")

    def test_apple_times_in_utc_and_a_duration(self):
        self.account(APPLE)
        self.assertEqual(self.one()["due"], "2027-01-06T10:00")
        self.save(start="11:00", end="11:45")
        self.assertEqual(self.differs(APPLE), (["DTSTART:20270106T150000Z", "SEQUENCE:0"], ["DTSTART:20270106T160000Z", "SEQUENCE:1"]), "nobody organizes it: a new version is ours to number")
        self.save(end="12:30")
        self.assertIn("DTEND:20270106T173000Z", self.lines())
        self.assertNotIn("DURATION:PT45M", self.lines())

    def test_apple_place_and_alerts(self):
        self.account(APPLE)
        self.save(location="Library")
        text = "\n".join(self.lines())
        self.assertIn("LOCATION:Library", text)
        for stale in ("X-APPLE-STRUCTURED-LOCATION", "GEO:"):
            self.assertNotIn(stale, text, "the map position of the old place")
        self.assertIn("X-APPLE-TRAVEL-DURATION;VALUE=DURATION:PT15M", text)
        self.save(alerts=[15, 60])
        text = "\n".join(self.lines())
        self.assertIn("ATTACH;VALUE=URI:Chord", text, "the one that stays, stays as it was")
        self.assertIn("TRIGGER:-PT1H", text)
        self.save(alerts=[])
        text = "\n".join(self.lines())
        self.assertEqual(text.count("BEGIN:VALARM"), 1)
        self.assertIn("TRIGGER;VALUE=DATE-TIME:19760401T005545Z", text, "one this calendar cannot show")

    def test_outlook_zone_name_exceptions_and_notes(self):
        self.account(OUTLOOK)
        self.save(notes="New agenda")
        gone, new = self.differs(OUTLOOK)
        self.assertEqual(sorted(gone), sorted(["METHOD:PUBLISH", "DESCRIPTION;LANGUAGE=en-US:Agenda", "SEQUENCE:7", "X-ALT-DESC;FMTTYPE=text/html:<b>Agenda</b>"]))
        self.assertEqual(sorted(new), ["DESCRIPTION:New agenda"], "SEQUENCE is 8 now, as in the other one")
        self.assertEqual([ln for ln in self.lines() if ln.startswith("TZID:")], ["TZID:Eastern Standard Time"], "and no second description of the zone")

    def test_outlook_the_series_starts_later(self):
        self.account(OUTLOOK)
        self.save(start="10:00", end="10:30")
        text = "\n".join(self.lines())
        self.assertIn("DTSTART;TZID=Eastern Standard Time:20270106T100000", text)
        self.assertIn("EXDATE;TZID=Eastern Standard Time:20270113T100000,20270120T100000\n", text)
        self.assertIn("RECURRENCE-ID;TZID=Eastern Standard Time:20270127T100000", text)
        self.assertIn("DTSTART;TZID=Eastern Standard Time:20270127T110000", text, "the changed day itself has not moved")
        self.assertIn("WKST=SU", text)

    def test_outlook_dropping_the_changed_day_skips_it(self):
        self.account(OUTLOOK)
        r = self.io("delete", self.one("2027-01-27")["id"], "all")
        self.assertTrue(r["ok"], r)
        text = "\n".join(self.lines())
        self.assertEqual(text.count("BEGIN:VEVENT"), 1)
        self.assertIn("EXDATE;TZID=Eastern Standard Time:20270127T090000", text)

    def test_the_category_shown_here_and_the_others(self):
        self.account(OUTLOOK)
        self.save(category="Personal")
        self.assertIn("CATEGORIES:Personal,Blue category", self.lines())

    def test_a_new_event_and_a_new_zone(self):
        self.account(GOOGLE)
        r = self.io("save", {"title": "Tokyo call", "date": "2027-02-01", "start": "09:00", "end": "10:00", "tz": "Asia/Tokyo", "calendar": self.cid})
        self.assertTrue(r["ok"], r)
        new = next(p for p in (self.srv / "cal/work").glob("*.ics") if p != self.file).read_text()
        self.assertIn("TZID:Asia/Tokyo", new)
        self.save(_id=self.one()["id"], tz="Europe/Berlin", start="16:00", end="17:00")
        text = "\n".join(self.lines())
        self.assertIn("DTSTART;TZID=Europe/Berlin:20270105T160000", text)
        self.assertIn("TZID:Europe/Berlin\nBEGIN", text)

    def test_nothing_is_written_without_the_servers_copy(self):
        self.account(GOOGLE)
        real = self.fx.H.do_GET
        self.addCleanup(setattr, self.fx.H, "do_GET", real)
        for answer, words in ((lambda h: h._send(500, "", "text/plain"), "The server answered 500."), (lambda h: h._send(200, "<html>", "text/html"), "could not be read, so nothing was changed")):
            self.fx.H.do_GET = answer
            r = self.io("save", {"id": self.one()["id"], "title": "x", "scope": "all"})
            self.assertFalse(r["ok"])
            self.assertIn(words, r["error"])
            self.assertEqual(self.file.read_bytes().decode(), GOOGLE)
            self.assertEqual(self.one()["title"], "Month end")

    def test_a_change_made_elsewhere_still_wins(self):
        self.account(GOOGLE)
        self.file.write_bytes(GOOGLE.replace("Month end", "Changed on the phone").encode())
        r = self.io("save", {"id": self.one()["id"], "title": "x", "scope": "all"})
        self.assertIn("changed on the server", r["error"])
        self.assertIn("SUMMARY:Changed on the phone", self.lines())


# ══ C12 ═══════════════════════════════════════════════════════════════════════════════════════════════════════════════
HANG = "trap '' TERM\nexec sleep 25"                                      # does not answer, and ignores a polite end


class C12_SmartToast(Box):
    LONGEST = 2.0                                                          # what smartd may be held up for

    def setUp(self):
        super().setUp()
        self.run_dir = self.t / "run"
        self.state = self.t / "state"
        whose = 'dir="${DBUS_SESSION_BUS_ADDRESS#unix:path=}"; dir="${dir%/bus}"; uid="${dir##*/}"; W="${dir%/run/*}"\n'
        self.stub("busctl", whose + 'echo busctl >> "$W/called"; . "$W/bus.$uid"')
        self.stub("notify-send", whose + 'export -p > "$W/env.$uid"; printf "%s\\0" "$@" > "$W/said.$uid"; echo x >> "$W/times.$uid"; . "$W/daemon"')
        self.stub("logger", 'echo "$*" >> "$W/journal"; . "$W/log"')
        self.stub("setpriv", 'echo "$*" >> "$W/setpriv"; while [ "$1" != -- ]; do shift; done; shift; exec "$@"')
        for old in ("sudo", "loginctl", "runuser"):
            self.stub(old, 'echo %s >> "$W/called"' % old)
        self.stub("id", "echo ${ME:-0}")
        for f in ("dev/sda", "proc/mounts"):                                   # the drive is there, whatever this computer has
            (self.t / "sys" / f).parent.mkdir(parents=True)
            (self.t / "sys" / f).touch()
        for name, body in (("daemon", "exit 0"), ("log", "exit 0")):
            (self.t / name).write_text(body)

    def user(self, uid, bus="echo b true"):
        d = self.run_dir / str(uid)
        d.mkdir(parents=True)
        s = socket.socket(socket.AF_UNIX)
        s.bind(str(d / "bus"))
        self.addCleanup(s.close)
        (self.t / ("bus.%d" % uid)).write_text(bus)

    def left(self):
        """Processes the script started that are still there."""
        mark, out = ("NYXUS_TOAST_RUN=%s" % self.run_dir).encode(), []
        for pid in filter(str.isdigit, os.listdir("/proc")):
            try:
                if mark in pathlib.Path("/proc/%s/environ" % pid).read_bytes() or str(self.run_dir).encode() in pathlib.Path("/proc/%s/environ" % pid).read_bytes():
                    if pathlib.Path("/proc/%s/stat" % pid).read_text().rsplit(")", 1)[1].split()[0] != "Z":
                        out.append(int(pid))
            except OSError:
                pass
        return out

    def warn(self, patience="0", me="0", **smartd):
        """As smartd runs it: it waits for the end of the script AND until everybody has closed its output."""
        given = {"SMARTD_MESSAGE": "Device: /dev/sda [SAT], 8 Currently unreadable (pending) sectors", "SMARTD_DEVICE": "/dev/sda",
                 "SMARTD_DEVICESTRING": "/dev/sda [SAT]", "SMARTD_DEVICEINFO": "ACME Disk 9000, S/N:SECRET123, WWN:0-000000-000000000, FW:1.0, 2.00 TB",
                 "SMARTD_FAILTYPE": "CurrentPendingSector", **smartd}
        env = dict(self.env, NYXUS_TOAST_RUN=str(self.run_dir), NYXUS_SMART_STATE=str(self.state), NYXUS_SMART_PATIENCE=patience, NYXUS_SMART_SYS=str(self.t / "sys"), ME=me, ROOTS_OWN="secret", **given)
        for attempt in range(3):                                          # a busy machine can be late once; a script that hangs is late every time
            began = time.monotonic()
            r = subprocess.run([BASH, str(ROOT / "bin/nyxus-smart-toast")], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
            held = time.monotonic() - began
            if held <= self.LONGEST or held > 4:
                break
        self.assertEqual((r.returncode, r.stdout), (0, b""), "smartd logs any output as a fault")
        self.assertLessEqual(held, self.LONGEST, "smartd was held up")

    def said(self, uid):
        return self.got("said.%d" % uid).split("\0")[:-1]

    def test_it_says_what_is_wrong_and_what_to_do(self):
        self.user(61001)
        self.warn()
        args = self.said(61001)
        self.assertEqual(args[:-2], ["-a", "NYXUS", "-u", "critical", "-t", "0", "-i", "drive-harddisk", "--"], "critical, and it stays")
        title, body = args[-2:]
        self.assertEqual(title, "A disk may be about to fail: back up now")
        self.assertTrue(body.startswith("ACME Disk 9000 · /dev/sda [SAT]\nCopy the files you cannot lose to another drive now, and replace this disk soon."), body)
        self.assertIn("open Disks, choose this disk, then ⋮ ▸ SMART Data & Self-Tests", body)
        self.assertIn("smartd: Device: /dev/sda [SAT], 8 Currently unreadable (pending) sectors", body)
        self.assertNotIn("SECRET123", body)
        self.assertNotIn("Storage", body, "the health check there cannot read the disk: it runs without the rights")

    def test_the_advice_fits_the_trouble(self):
        self.user(61001)
        for kind, title, words in (("Temperature", "A disk is too hot", "let the computer cool down"),
                                   ("FailedOpenDevice", "A disk stopped answering health checks", "check the disk's cable or slot"),
                                   ("FailedReadSmartData", "A disk stopped answering health checks", "Copy the files you cannot lose"),
                                   ("Health", "A disk may be about to fail: back up now", "replace this disk soon")):
            self.warn(SMARTD_FAILTYPE=kind)
            self.assertEqual(self.said(61001)[-2], title, kind)
            self.assertIn(words, self.said(61001)[-1])

    def test_a_test_does_not_cry_wolf(self):
        self.user(61001)
        self.warn(SMARTD_FAILTYPE="EmailTest", SMARTD_MESSAGE="TEST EMAIL from smartd for device: /dev/sda")
        args = self.said(61001)
        self.assertEqual((args[3], args[-2]), ("normal", "Disk warnings work"))
        self.assertIn("This is only a test.", args[-1])
        self.assertFalse((self.state / "smart-warning.json").exists(), "no failing disk is noted down")

    def test_the_record_comes_first_and_is_readable(self):
        nasty = 'Device: "x\\y" 100%s <b>\t& more'
        self.warn(SMARTD_MESSAGE=nasty)                                    # nobody is logged in
        self.assertIn("-t nyxus-smart -p daemon.crit -- CurrentPendingSector: /dev/sda [SAT]: " + nasty, self.got("journal"))
        self.assertTrue(wait_for(lambda: "no desktop could be told" in self.got("journal")))
        f = self.state / "smart-warning.json"
        self.assertEqual({k: v for k, v in json.loads(f.read_text()).items() if k != "when"},
                         {"device": "/dev/sda [SAT]", "failtype": "CurrentPendingSector", "message": nasty.replace("\t", " ")})
        self.assertEqual(f.stat().st_mode & 0o777, 0o600, "it names the machine's hardware")
        self.assertEqual(os.listdir(self.state), ["smart-warning.json"])

    def test_nothing_that_hangs_holds_smartd_up(self):
        for what, bus, daemon, log in (("the bus", HANG, "exit 0", "exit 0"), ("the desktop", "echo b true", HANG, "exit 0"), ("the journal", "echo b true", "exit 0", HANG)):
            with self.subTest(what):
                shutil.rmtree(self.run_dir, ignore_errors=True)
                self.user(61001, bus)
                (self.t / "daemon").write_text(daemon)
                (self.t / "log").write_text(log)
                self.warn()
                self.assertTrue(wait_for(lambda: not self.left(), 8), "left behind: %s" % self.left())

    def test_no_single_question_takes_more_than_two_seconds(self):
        code = (ROOT / "bin/nyxus-smart-toast").read_text()
        limits = re.findall(r"^\s*timeout -k ([\d.]+) ([\d.]+) ", code, re.M)
        self.assertEqual(len(limits), 2)
        for kill, limit in limits:
            self.assertLessEqual(float(kill) + float(limit), 2.0)
        for line in (re.sub(r"(^|\s)#.*", "", l) for l in code.splitlines()):
            if re.search(r"\b(busctl|notify-send)\b", line):
                self.assertIn("as_user", line, "every question goes through the one with the limit")

    def test_one_hanging_desktop_does_not_cost_the_others_the_warning(self):
        self.user(61001, HANG)
        self.user(61002)
        self.user(61003)
        self.warn()
        self.assertTrue(wait_for(lambda: self.said(61002) and self.said(61003), 3))
        self.assertEqual(self.said(61001), [])
        gid = (self.run_dir / "61002").stat().st_gid
        self.assertIn("--reuid 61002 --regid %d --clear-groups --" % gid, self.got("setpriv"), "root steps down to the owner of each bus")
        self.assertEqual(set(self.got("called").split()), {"busctl"}, "neither sudo nor logind")
        env = self.got("env.61002")
        self.assertIn("unix:path=%s/61002/bus" % self.run_dir, env)
        self.assertNotIn("ROOTS_OWN", env, "root's environment stays with root")

    def test_nothing_is_started_for_a_desktop_without_a_daemon(self):
        self.user(61001, "echo b false")
        self.warn()
        self.assertEqual(self.said(61001), [])

    def test_run_by_hand_it_only_tells_yourself(self):
        self.user(61001)
        self.user(61002)
        self.warn(me="61002")
        self.assertEqual((self.said(61001), bool(self.said(61002)), self.got("setpriv")), ([], True, ""))

    def test_a_late_answer_is_not_a_second_message(self):
        self.user(61001)
        (self.t / "daemon").write_text("exec sleep 25")
        self.warn(patience="6")
        self.assertTrue(wait_for(lambda: not self.left(), 5))
        self.assertEqual(self.got("times.61001"), "x\n")

    def test_a_warning_from_before_the_login_is_shown_after_it(self):
        """smartd checks first while the machine is still starting, and repeats a warning a day later at the earliest."""
        self.stub("sleep", '[ "$1" = 5 ] && set -- 0.2; exec /usr/bin/sleep "$@"')
        self.warn(patience="20")
        self.assertTrue(self.left(), "it goes on alone")
        self.user(61001, "echo b false")                                    # the bus is there before the shell
        time.sleep(0.5)
        self.assertEqual(self.said(61001), [])
        (self.t / "bus.61001").write_text("echo b true")
        self.assertTrue(wait_for(lambda: self.said(61001), 5))
        self.assertTrue(wait_for(lambda: not self.left(), 3), "and then it is over")
        self.assertEqual(self.got("times.61001"), "x\n")

    def test_waiting_for_a_login_ends(self):
        self.stub("sleep", '[ "$1" = 5 ] && set -- 0.2; exec /usr/bin/sleep "$@"')
        self.warn(patience="2")
        self.assertTrue(wait_for(lambda: not self.left(), 6))
        self.assertIn("no desktop could be told", self.got("journal"))


# ══ the Qt 6 engine: F5 and E8 ════════════════════════════════════════════════════════════════════════════════════════
def lock_power():
    """The stand-ins for the Quickshell modules, as audit pack 3 made them for the same Sys.qml."""
    spec = importlib.util.spec_from_file_location("nyx_lock_power", ROOT / "tests/test_audit_pack_lock_power.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def engine(case, modules, singles, files, copies, test):
    """Run one QML test file next to the shell files in `copies` ({name: text}) and the stand-ins. → (exit code, {test: PASS/FAIL}, output)"""
    runner = QT6 / "qmltestrunner"
    if not runner.exists():
        raise unittest.SkipTest("Qt 6 qmltestrunner is not installed")
    t = pathlib.Path(tempfile.mkdtemp(prefix="nyx-t0100-qml-"))
    case.addCleanup(shutil.rmtree, t, True)
    for mod, types in modules.items():
        d = t / "imports" / mod.replace(".", "/")
        d.mkdir(parents=True, exist_ok=True)
        qmldir = ["module " + mod]
        for name, body in types.items():
            single, name = name.startswith("singleton "), name.split()[-1]
            (d / (name + ".qml")).write_text(("pragma Singleton\n" if single else "") + "import QtQuick\n" + ("" if name == "Quickshell" else "import Quickshell\n") + body + "\n")
            qmldir.append("%s%s 1.0 %s.qml" % ("singleton " if single else "", name, name))
        (d / "qmldir").write_text("\n".join(qmldir) + "\n")
    shell = t / "shell"
    (shell / "appkit").mkdir(parents=True)
    (shell / "appkit/Nothing.qml").write_text("import QtQuick\nItem { }\n")
    # T-0147: the apps' shared kit lives in files/ (a thing's own colour). Just enough of it to stand in: no picture is read here.
    (shell / "files").mkdir()
    (shell / "files/OwnKit.qml").write_text("""import QtQuick
Item {
    component Own: Item { property string source; property Image picture: null; property color rest: "#ffffff"; property color tint: rest; property bool known: false }
    component Light: Item { property color tone: "#ffffff"; property real level: 0 }
    component Mark: Item { property string icon; property string name; property string glyph; property int size: 44; property real reach: 2; property real glow: 0
                           readonly property color tint: "#ffffff"; readonly property bool known: false; readonly property bool drawn: false }
    component Share: Item { property var parts: []; property real thick: 4 }
    component Hairline: Item { property bool lit; property bool pressed; property real inset }
    component Plate: Item { property bool lit; property bool pressed; property real depth; property real radius }
}
""")
    for name, body in singles.items():
        (shell / (name + ".qml")).write_text("pragma Singleton\nimport QtQuick\n" + body + "\n")
    for name, body in {**files, **copies}.items():
        (shell / name).write_text(body, encoding="utf-8")
    alone = [n[:-4] for n, body in copies.items() if n.endswith(".qml") and body.startswith("pragma Singleton")]
    (shell / "qmldir").write_text("".join("singleton %s 1.0 %s.qml\n" % (n, n) for n in [*singles, *alone])
                                  + "".join("%s 1.0 %s\n" % (n[:-4], n) for n in {**files, **copies} if n.endswith(".qml") and n[:-4] not in alone))
    (t / "tests").mkdir()
    (t / "tests/tst_it.qml").write_text(test)
    env = {"PATH": "/nonexistent", "HOME": str(t), "XDG_RUNTIME_DIR": str(t), "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software", "QML_DISABLE_DISK_CACHE": "1", "LANG": "C.UTF-8"}
    r = subprocess.run([str(runner), "-import", str(t / "imports"), "-input", str(t / "tests")], env=env, capture_output=True, text=True, timeout=120)
    out = r.stdout + r.stderr
    return r.returncode, {m.group(2): m.group(1) for m in re.finditer(r"(?m)^(PASS|FAIL!)\s+: qmltestrunner::(\w+::\w+(?:\([^)]*\))?)", out)}, out


# ══ F5 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
F5_TESTS = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    SignalSpy { id: shown; target: Sys; signalName: "notified" }
    function rings() { return Quickshell.procs.filter(function (p) { return p.command[3] === "alarm-sound"; }); }
    function rung() { return rings().some(function (p) { return p.running; }); }
    function chimes() { return Quickshell.calls.filter(function (c) { return c[0] === "nyxus-sound"; }); }
    // what Reminders does when one is due, without waiting for the minute
    function fire(id, kind, sound) { Reminders._fire({ id: id, kind: kind, text: "Tea", sound: sound || "", ts: Date.now(), recur: "none" }); }

    TestCase {
        name: "F5"
        function init() {
            Reminders.items = []; Reminders.ringing = []; Sys.stopAlarm();
            SettingsStore.store = {}; Sys.dnd = false; Sys.autoDnd = false; Prefs.uiSounds = true; Prefs.uiSoundNotify = true;
            Quickshell.procs = []; Quickshell.calls = []; shown.clear();
        }
        function test_1_nothing_holds_it_back_data() {
            var out = [];
            ["alarm", "timer"].forEach(function (k) { ["open", "do not disturb", "quiet hours", "fullscreen", "sounds off", "all of them"].forEach(function (h) { out.push({ tag: k + ", " + h, kind: k, hold: h }); }); });
            return out;
        }
        function test_1_nothing_holds_it_back(d) {
            var all = d.hold === "all of them";
            if (all || d.hold === "do not disturb") Sys.dnd = true;
            if (all || d.hold === "quiet hours") SettingsStore.setValue("notifications", { quiet_hours: true, quiet_from: "00:00", quiet_to: "23:59", alarms_always: false });
            if (all || d.hold === "fullscreen") Sys.autoDnd = true;
            if (all || d.hold === "sounds off") { Prefs.uiSounds = false; Prefs.uiSoundVolume = 0; }
            compare(Sys.holdToasts, d.hold !== "open" && d.hold !== "sounds off");
            fire("a1", d.kind);
            compare(shown.count, 1, "the card"); compare(shown.signalArguments[0][0], d.kind === "alarm" ? "Alarm" : "Timer");
            verify(rung(), "the sound"); compare(rings().length, 1);
            compare(rings()[0].command[4], "alarm-clock-elapsed", "a real alarm sound");
            compare(chimes().length, 0, "not through the interface sounds, which can be off");
            if (all) { wait(1700); verify(rung(), "until it is answered"); }
        }
        function test_2_the_real_way_on_the_minute() {
            Sys.dnd = true; Prefs.uiSounds = false;
            Reminders.startTimer(1, "Tea");
            tryVerify(function () { return rung(); }, 4000); compare(shown.count, 1); compare(shown.signalArguments[0][1], "Tea");
            Reminders.dismissRinging(); verify(!rung());
        }
        function test_3_every_answer_ends_it_data() { return [{ tag: "dismiss" }, { tag: "snooze" }, { tag: "delete" }, { tag: "dismiss all" }]; }
        function test_3_every_answer_ends_it(d) {
            var it = Reminders.add(Date.now() + 3600000, "Up", "alarm", "daily", {}), id = it.id;
            Reminders._fire(it); verify(rung());
            if (d.tag === "dismiss") Reminders.dismiss(id); else if (d.tag === "snooze") Reminders.snooze(id, 5); else if (d.tag === "delete") Reminders.remove(id); else Reminders.dismissRinging();
            verify(!rung()); compare(Sys.alarmRinging, false);
        }
        function test_4_two_at_once() {
            fire("a1", "alarm"); fire("t1", "timer"); compare(rings().length, 1, "one sound at a time");
            Reminders.dismiss("a1"); verify(rung(), "the other one still rings"); Reminders.dismiss("t1"); verify(!rung());
        }
        function test_5_the_sound_that_was_picked_data() { return [{ tag: "bell", want: "bell" }, { tag: "ui-arrive", want: "ui-arrive" }, { tag: "alert", want: "alarm-clock-elapsed" }, { tag: "../../x", want: "alarm-clock-elapsed" }]; }
        function test_5_the_sound_that_was_picked(d) { fire("a1", "alarm", d.tag); compare(rings()[0].command[4], d.want); }
        function test_6_a_reminder_is_no_alarm() {
            fire("r1", "reminder"); compare(shown.count, 1); compare(chimes().length, 1); verify(!rung());
            Sys.dnd = true; fire("r2", "reminder"); fire("e2", "event"); compare(shown.count, 1, "held, as before"); compare(chimes().length, 1); verify(!rung());
        }
        function test_7_a_focus_timer_stays_silent() { fire("f1", "timer", "_silent"); compare(shown.count, 0); verify(!rung()); }
        function test_8_one_that_cannot_be_answered_does_not_go_on() { Sys.announce("x", "", "", "alert", false, true); verify(rung()); wait(1800); verify(!rung()); }
        function test_9_no_sound_came_out() {
            fire("a1", "alarm"); var p = rings()[0]; p.running = false; p.exited(4, 0);
            tryVerify(function () { return p.running; }, 4500, "it tries again");
            Reminders.dismiss("a1"); p.exited(0, 0); wait(3300); verify(!p.running, "not after the answer");
        }
        function test_zz_the_command() { fire("a1", "alarm", "bell"); console.log("COMMAND " + JSON.stringify(rings()[0].command)); }
    }
}
"""


class F5_Alarms(Box):
    def qml(self, change=lambda s: s, test=F5_TESTS):
        lp = lock_power()
        sys_qml = change((QS / "Sys.qml").read_text(encoding="utf-8"))
        copies = {"Sys.qml": sys_qml, "Reminders.qml": (QS / "Reminders.qml").read_text(encoding="utf-8")}
        copies.update({js: (QS / js).read_text(encoding="utf-8") for js in ("HealthGate.js", "BtModel.js", "NotifyRules.js")})
        prefs = lp.SIBLINGS["Prefs"].replace("QtObject {", 'QtObject { property string timeFmt: "HH:mm";', 1)
        return engine(self, lp.MODULES, {**lp.SIBLINGS, "Prefs": prefs}, {}, copies, test)

    def command(self):
        rc, res, out = self.qml(test=F5_TESTS.replace("function test_", "function skip_").replace("function skip_zz", "function test_zz"))
        self.assertIn("COMMAND ", out, out[-3000:])
        return json.loads(out.split("COMMAND ", 1)[1].split("\n")[0])

    def test_as_shipped(self):
        rc, res, out = self.qml()
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-5000:])
        self.assertEqual(sum(k.startswith("F5::test_1_") for k in res), 12, res)
        self.assertNotIn("TypeError", out)
        self.assertNotIn("ReferenceError", out)

    def test_the_old_line_fails(self):
        def old(s):
            self.assertEqual(s.count("if (isAlarm === true) {"), 1)
            return s.replace("if (isAlarm === true) {", "if (false) {")
        rc, res, out = self.qml(old, F5_TESTS.replace("wait(1700); ", ""))
        failed = {k for k, v in res.items() if v == "FAIL!"}
        for hold in ("do not disturb", "quiet hours", "fullscreen", "sounds off"):
            self.assertIn("F5::test_1_nothing_holds_it_back(alarm, %s)" % hold, failed, out[-2000:])

    def test_it_ends_by_itself_after_a_while(self):
        quick = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"
Item { TestCase { name: "T"
    function test_it() {
        Reminders._fire({ id: "a1", kind: "alarm", text: "Up", sound: "", ts: Date.now(), recur: "none" });
        wait(1000); compare(Sys.alarmRinging, true);
        tryCompare(Sys, "alarmRinging", false, 2500); compare(Reminders.ringing.length, 1, "the card is still there to answer");
    }
} }
"""
        def sooner(s):
            self.assertEqual(s.count("alarmRingMs: 600000"), 1, "ten minutes")
            return s.replace("alarmRingMs: 600000", "alarmRingMs: 2000")
        rc, res, out = self.qml(sooner, quick)
        self.assertEqual((rc, res.get("T::test_it()")), (0, "PASS"), out[-3000:])

    # ── the ringing itself: the command from the shell above, run with stand-ins for the players ──
    def ring(self, command, *sounds, home_sounds=()):
        """Start it with folders of our own instead of the system's. → Popen"""
        dirs = [self.t / "own", self.t / "nyxus", self.t / "fdo"]
        for d in dirs:
            d.mkdir(exist_ok=True)
        for name in sounds:
            (dirs[1] / name).write_text("x")
        for name in home_sounds:
            (dirs[0] / name).write_text("x")
        self.assertEqual((command[:2], command[3], command[6:]), (["sh", "-c"], "alarm-sound", ["/usr/share/sounds/nyxus/stereo", "/usr/share/sounds/freedesktop/stereo"]))
        self.assertTrue(command[5].endswith("/.local/share/sounds/nyxus/stereo"), "the person's own sounds first")
        p = subprocess.Popen(command[:5] + [str(d) for d in dirs], env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.addCleanup(p.stdout.close)
        self.addCleanup(lambda: p.poll() is None and (p.kill(), p.wait()))
        return p

    def test_the_sound(self):
        command = self.command()
        for player in ("paplay", "pw-play", "canberra-gtk-play"):
            self.stub(player, 'echo "%s $*" >> "$W/played"; echo $$ > "$W/pid"; exec sleep 0.05' % player)
        self.stub("sleep", '[ "$1" = 0.5 ] && set -- 0.02; exec /usr/bin/sleep "$@"')

        def played():
            return self.got("played").splitlines()
        # again and again, louder each time, up to full volume and no further
        p = self.ring(command, "bell.wav", "alarm-clock-elapsed.wav")
        self.assertTrue(wait_for(lambda: len(played()) >= 8))
        p.terminate()
        p.wait(3)
        volumes = [int(re.search(r"--volume=(\d+)", l).group(1)) for l in played()]
        self.assertEqual(volumes[:7], [29491, 36700, 43909, 51118, 58327, 65536, 65536])
        self.assertTrue(all(l.startswith("paplay ") and l.endswith(" %s/nyxus/bell.wav" % self.t) for l in played()), played()[0])
        self.assertIn("media.role=alarm", played()[0])
        # the picked sound is not installed: a real alarm sound, not silence
        (self.t / "played").unlink()
        (self.t / "nyxus/bell.wav").unlink()
        p = self.ring(command, "alarm-clock-elapsed.wav")
        self.assertTrue(wait_for(lambda: len(played()) >= 2))
        p.terminate()
        self.assertTrue(played()[0].endswith("/nyxus/alarm-clock-elapsed.wav"))
        # answered: quiet at once, in the middle of the sound
        self.stub("paplay", 'echo $$ > "$W/pid"; exec sleep 20')
        (self.t / "pid").unlink()
        p = self.ring(command)
        self.assertTrue(wait_for(lambda: self.got("pid").strip()))
        p.terminate()
        self.assertEqual(p.wait(2), 0)
        self.assertTrue(wait_for(lambda: not os.path.exists("/proc/" + self.got("pid").strip()), 2), "the player went on")

    def test_a_player_that_does_not_work_is_not_the_end(self):
        command = self.command()
        self.stub("sleep", '[ "$1" = 0.5 ] && set -- 0.02; exec /usr/bin/sleep "$@"')
        self.stub("paplay", 'echo "paplay" >> "$W/played"; exit 1')
        self.stub("pw-play", 'echo "pw-play $*" >> "$W/played"; exec sleep 0.05')
        p = self.ring(command, "bell.wav")
        self.assertTrue(wait_for(lambda: self.got("played").count("pw-play") >= 7))
        p.terminate()
        lines = self.got("played").splitlines()
        self.assertEqual(lines[:2], ["paplay"] * 2)
        self.assertEqual([re.search(r"--volume=(\S+)", l).group(1) for l in lines[2:8]], ["0.56", "0.67", "0.78", "0.89", "1.00", "1.00"])
        self.stub("pw-play", "exit 1")
        self.assertEqual(self.ring(command).wait(5), 4, "nothing works: the shell hears about it and tries again")

    def test_it_does_not_outlive_the_shell(self):
        command = self.command()
        self.stub("sleep", '[ "$1" = 0.5 ] && set -- 0.02; exec /usr/bin/sleep "$@"')
        self.stub("paplay", 'echo x >> "$W/played"; exec sleep 0.05')
        (self.t / "nyxus").mkdir()
        (self.t / "nyxus/bell.wav").write_text("x")
        (self.t / "command").write_text(json.dumps(command[:5] + [str(self.t / "nyxus")]))
        shell = subprocess.Popen([sys.executable, "-c", "import json,subprocess,sys,time; p = subprocess.Popen(json.load(open(sys.argv[1]))); print(p.pid, flush=True); time.sleep(60)",
                                  str(self.t / "command")], env=self.env, stdout=subprocess.PIPE, text=True)
        self.addCleanup(shell.stdout.close)
        pid = int(shell.stdout.readline())
        self.assertTrue(wait_for(lambda: self.got("played")))
        shell.kill()
        shell.wait()
        self.assertTrue(wait_for(lambda: not os.path.exists("/proc/%d" % pid), 4), "still ringing with nobody there to stop it")


# ══ E8 ════════════════════════════════════════════════════════════════════════════════════════════════════════════════
E8_SINGLES = {
    "Bus": "QtObject { property bool editorOpen: true }",
    "Prefs": 'QtObject { property string timeFmt: "HH:mm" }',
    "Menu": "QtObject { property var rows: []; function openAtPointer(r) { rows = r; } }",
    "LookIcons": 'QtObject { function own(n) { return ""; } function path(n) { return ""; } function entryName(e) { return "text-x-generic"; } }',
}
E8_PARTS = {      # the pieces of the window around the text: just enough of each to stand in
    "AppWindow": "Item { property string titleText; property string iconName; property bool escCloses; property string subtitleText; property bool open; property size minimumSize; signal dismissed() }",
    "AppBar": "RowLayout { property list<QtObject> trailing }",
    "AppGhost": "Item { property string icon; property string mark; property bool on; property bool compact; signal tapped() }",
    "AppDiv": "Item { }", "AppCap": "Item { property string label; property bool ruled: false; property bool ruleFade: true }",
    # T-0218: the Board's frame and a meter, as parts that draw nothing (mxBleed is false here)
    "BoardFrame": "Item { property string title; property string note; property bool lit: false; property int level: 0; property bool pool: true; property bool on: false; property bool headed: false; property int inset: 0 }",
    "MbBar": "Item { property real value; property bool meter: false; property real trackH }",
    "AppRow": "Item { property string icon; property string title; property string sub; property bool elideMiddle; property bool last; signal tapped(); signal contextRequested() }",
    "KitTip": "Item { property var mx; property bool hovered; property string text; property string kbd; property string side }",
    "SetField": "Item { property string placeholder; property bool invalid; property bool numeric; property alias text: inp.text; property alias inputItem: inp; signal edited(string t); signal accepted(); function focusField() { inp.forceActiveFocus(); } TextInput { id: inp } }",
    "SetButton": "Item { property string text; property bool primary; signal clicked() }",
    "HoverWash": "Item { property var rose; property real radius; property bool hovered; property bool pressed }",
    "FocusRing": "Item { property real radius; property bool active }",
    "ScrollRail": "Item { property var flick }",
    "RoseFace": "Rectangle { property bool plain; property bool asWell; property real roseRadius; property real poolA; property color edgeInk }",
    "SwaPool": "Item { property bool worn; property bool sheet }",
    "EmptyArt": "Item { property string name }", "NyxIcon": "Item { property string name; property int size; property color color }",
    "PrintSheet": "Item { property var opened: []; signal printed(string msg); function open(o) { opened = opened.concat([o]); } }",
    "AskSheet": "Item { property bool shown; function show(o, cb) { shown = true; } function pick(id) { } }",
}
E8_TESTS = r"""import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    id: root
    width: 1000; height: 700
    property var disk: ({}); property var ops: []; property int seed: 7
    Editor { id: ed; anchors.fill: parent }
    TextEdit { id: board; visible: false }

    // editor-io.py, as far as the editor asks it
    function answer(p) {
        var a = p.command.slice(2), r = { ok: true, recent: [], files: {} };
        if (a[0] === "open") { var t = disk[a[1]]; r = { ok: true, path: a[1], name: a[1].split("/").pop(), text: t, encoding: "utf-8", bom: false, eol: "lf", mixedEol: false, mtime: 1, size: t.length, writable: true,
                                                        lines: t.split("\n").length, large: t.length > 1500000 }; }
        else if (a[0] === "save") { disk[a[1]] = p.got; r = { ok: true, path: a[1], name: a[1].split("/").pop(), mtime: 2 }; }
        else if (a[0] === "session") r = { ok: true, session: {} };
        ops = ops.concat([{ op: a[0], arg: a[1], input: p.got }]);
        p.stdout.text = JSON.stringify(r); p.stdout.streamFinished(); p.running = false; p.exited(0, 0);
    }
    Connections { target: Quickshell; function onBegan(p) { if (p.command[0] === "python3") Qt.callLater(function () { root.answer(p); }); } }     // a function of its own for each: callLater runs the same one only once, and the editor has two helpers
    function did(op) { return ops.filter(function (o) { return o.op === op; }); }
    function rnd(n) { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; }
    function lines(n, at) { var o = []; for (var i = 0; i < n; i++) o.push(at === undefined ? "    let value_" + i + " = compute(alpha, [beta, " + i + "]); // note" : at); return o.join("\n"); }

    TestCase {
        id: tc
        name: "E8"; when: windowShown
        function initTestCase() { tryCompare(ed, "started", true); wait(50); ops = []; }
        function load(name, text) {
            disk["/d/" + name] = text; ed.openPath("/d/" + name);
            tryVerify(function () { return ed.cur && ed.cur.path === "/d/" + name && ed.cur.above.length > 0 && ed.cur.visible; }, 9000);
            ed.cur.takeFocus(); wait(0); ops = [];
            return ed.cur;
        }
        // every line start, against the text itself
        function inStep(p, what) {
            var t = p.text(), k = 0;
            for (var i = -1; ; k++) { if (p.startOf(k) !== i + 1) fail(what + ": line " + (k + 1) + " starts at " + p.startOf(k) + ", not " + (i + 1)); i = t.indexOf("\n", i + 1); if (i < 0) break; }
            compare(p.lineCount, k + 1, what); compare(p.textLen, t.length, what);
        }
        // the lines on screen with their colours, once all of them are worked out (that is done 8 ms at a time)
        function coloured(p) { for (var i = 0; i < 500 && p.statesTo < p.rows[p.rows.length - 1].n - 1; i++) p.updateRows(); return p.rows.map(function (r) { return r.n + " " + r.html; }).join("\n"); }
        function fresh(p) { p.resetStates(); p.updateRows(); return coloured(p); }

        function test_1_lines_and_colours_follow_every_change() {
            var p = load("a.js", lines(300)), KEYS = [
                ["a letter", function () { keyClick("e"); }], ["a letter", function () { keyClick("k"); }], ["Enter", function () { keyClick(Qt.Key_Return); }], ["Backspace", function () { keyClick(Qt.Key_Backspace); }],
                ["Delete", function () { keyClick(Qt.Key_Delete); }], ["Ctrl+Backspace", function () { keyClick(Qt.Key_Backspace, Qt.ControlModifier); }], ["Ctrl+Delete", function () { keyClick(Qt.Key_Delete, Qt.ControlModifier); }],
                ["paste", function () { board.text = ["one", "two\nthree\n", "\n\n/* open", "*/ close\n", lines(40)][rnd(5)]; board.selectAll(); board.copy(); keyClick(Qt.Key_V, Qt.ControlModifier); }],
                ["cut", function () { keyClick(Qt.Key_X, Qt.ControlModifier); }], ["undo", function () { keyClick(Qt.Key_Z, Qt.ControlModifier); }], ["undo", function () { p.undo(); }],
                ["redo", function () { keyClick(Qt.Key_Z, Qt.ControlModifier | Qt.ShiftModifier); }], ["redo", function () { keyClick(Qt.Key_Y, Qt.ControlModifier); }], ["duplicate", function () { keyClick(Qt.Key_D, Qt.ControlModifier); }],
                ["delete line", function () { keyClick(Qt.Key_K, Qt.ControlModifier | Qt.ShiftModifier); }], ["move up", function () { keyClick(Qt.Key_Up, Qt.AltModifier); }], ["move down", function () { keyClick(Qt.Key_Down, Qt.AltModifier); }],
                ["copy down", function () { keyClick(Qt.Key_Down, Qt.AltModifier | Qt.ShiftModifier); }], ["comment", function () { keyClick(Qt.Key_Slash, Qt.ControlModifier); }], ["Tab", function () { keyClick(Qt.Key_Tab); }],
                ["Shift+Tab", function () { keyClick(Qt.Key_Backtab, Qt.ShiftModifier); }], ["(", function () { keyClick("("); }], ["\"", function () { keyClick("\""); }], ["CRLF from elsewhere", function () { p.insertAtCaret("x\r\ny\rz"); }],
                ["upper case", function () { p.rewrite("upper"); }], ["trim", function () { p.rewrite("trim"); }] ];
            for (var n = 0; n < 420; n++) {
                var len = p.textLength(), at = rnd(len + 1), w = rnd(10);
                if (w < 3) p.selectRange(at, at);                                            // somewhere else
                else if (w < 6) p.selectRange(at, Math.min(len, at + [3, 40, 700][rnd(3)]));  // … with a selection
                var k = KEYS[rnd(KEYS.length)], what = "step " + n + ", " + k[0];
                k[1](); inStep(p, what);
                if (n % 10 === 0) { var now = coloured(p); compare(now, fresh(p), "colours after " + what); }
            }
            verify(p.dirty);
        }
        function test_c_a_comment_opened_and_typed_in() {
            // the line starts below the screen still belong to the text before the comment when the next letter is typed in it
            var p = load("m.js", lines(400)); p.gotoLine(390, 1); wait(50); coloured(p); p.gotoLine(3, 1); wait(50);
            p.insertAtCaret("/* "); p.gotoLine(8, 1); keyClick("a"); keyClick("b"); p.gotoLine(385, 1); wait(50);
            var now = coloured(p); compare(now, fresh(p), "far below an opened comment");
            p.gotoLine(12, 1); keyClick("*"); keyClick("/"); p.gotoLine(385, 1); wait(50);
            now = coloured(p); compare(now, fresh(p), "… and closed again");
        }
        function test_2_a_key_reads_no_more_than_it_needs() {
            // One number far below is made wrong: a key that looked at the whole text would put it right.
            var p = load("b.js", lines(24000)); compare(p.lineCount, 24000); compare(p.peek, false); verify(p.textLength() > 1300000 && p.textLength() < 1500000, p.textLength());
            p.gotoLine(12000, 5); keyClick("a"); inStep(p, "before");
            var was = p.below[3]; p.below[3] = was + 1;
            ["b", " ", "("].forEach(function (c) { keyClick(c); }); keyClick(Qt.Key_Return); keyClick(Qt.Key_Backspace); keyClick(Qt.Key_Backspace); keyClick(Qt.Key_Left); keyClick(Qt.Key_Delete); keyClick(Qt.Key_Tab);
            compare(p.below[3], was + 1, "the whole text was read for a key");
            ignoreWarning(/line numbers were out of step/);
            tryVerify(function () { return p.below.length === 0; }, 6000, "the check in the pause puts it right"); inStep(p, "after the pause");
        }
        function test_3_a_key_costs_the_same_in_a_long_file() {
            function cost(p) { var best = 1e9; p.gotoLine(12, 5); keyClick("a"); for (var i = 0; i < 12; i++) { var t0 = Date.now(); for (var j = 0; j < 5; j++) p.onEdited(); best = Math.min(best, (Date.now() - t0) / 5); } return best; }
            var small = cost(load("c1.js", lines(100))), long = cost(load("c2.js", lines(24000)));
            console.log("COST per key: " + small + " ms in 100 lines, " + long + " ms in 24000");
            verify(long <= small * 1.5 + 1, "a key costs " + long + " ms in 24000 lines and " + small + " ms in 100");
        }
        function test_4_the_words_are_counted_in_slices() {
            var words = 230000, o = []; for (var i = 0; i < words; i++) o.push("w" + i % 7 + (i % 11 ? "" : "\n") + (i % 5 ? "" : "\u2003")); var p = load("d.txt", o.join(" "));
            tryCompare(p, "wordCount", o.join(" ").match(/\S+/g).length, 9000);
            p.passAt = 0; p.passLine = 0; p.passWords = 0; p.passInWord = false; var t0 = Date.now(); p.passStep(); var took = Date.now() - t0;
            verify(p.passAt > 0 && p.passAt < p.textLength(), "one slice did all of it: " + p.passAt);
            p.takeFocus(); keyClick("x"); compare(p.passAt, -1, "a key stops it"); keyClick(" ");
            tryCompare(p, "wordCount", o.join(" ").match(/\S+/g).length + 1, 9000);
        }
        function test_5_dirty() {
            var p = load("e.txt", "abc\ndef\n"); compare(p.dirty, false);
            keyClick("x"); compare(p.dirty, true, "at once"); keyClick(Qt.Key_Backspace); compare(p.dirty, true); tryCompare(p, "dirty", false, 2000, "back to the saved text");
            keyClick(Qt.Key_Delete); keyClick("z"); wait(500); compare(p.text(), "zbc\ndef\n"); compare(p.dirty, true, "as long as before, but not the same");
            tryVerify(function () { return did("backup").length > 0; }); compare(did("backup")[0].input.length, 8); compare(did("backup")[did("backup").length - 1].input, "zbc\ndef\n", "the crash copy is the whole text");
            p.save(false, null); tryCompare(p, "dirty", false); compare(disk["/d/e.txt"], "zbc\ndef\n");
        }
        function test_6_the_crash_copy_does_not_wait_for_a_pause() {
            var p = load("f.txt", "abc\n"), t0 = Date.now(); while (Date.now() - t0 < 1600) { keyClick("a"); wait(40); }
            verify(did("backup").length >= 1, "typed without a pause for 1.6 s and nothing was kept");
        }
        function test_7_a_very_long_file_is_a_preview_data() {
            return [{ tag: "3.2 MB", text: lines(55000).substring(0, 3200000) }, { tag: "60000 short lines", text: lines(60000, "ab c") }, { tag: "one line of 150000", text: lines(1500, "{\"key\": 1}, ").replace(/\n/g, "").substring(0, 150000) + lines(12000, "{\"key\": 1}, ").replace(/\n/g, "") }];
        }
        function test_7_a_very_long_file_is_a_preview(d) {
            var name = "g" + d.text.length + ".txt", p = load(name, d.text), before = d.text;
            compare(p.peek, true); compare(p.readOnly, true); compare(p.shownBanner, "peek"); verify(p.textLength() <= 400001 && p.textLength() > 0, p.textLength()); compare(d.text.indexOf(p.text()), 0, "its first part");
            keyClick("x"); keyClick(Qt.Key_Return); p.insertAtCaret("y"); p.deleteLines(); p.convertIndent(true); compare(d.text.indexOf(p.text()), 0, "nothing can be typed into a part");
            // nothing may write the part over the file, or print or keep it as if it were the file
            var answers = [];
            ed.saveCur(false); ed.saveCur(true); ed.saveAll(); p.save(false, function (ok) { answers.push(ok); }); p.writeTo("/d/" + name, true, function (ok) { answers.push(ok); }); p.backupNow(true); ed.printCur();
            ed.eolRows()[1].action(); ed.encRows()[2].action(); wait(100);
            compare(answers, [false, false]); compare(did("save").length + did("pick").length + did("backup").length, 0); compare(disk["/d/" + name] === before, true); compare(p.dirty, false); compare([p.eol, p.enc], ["lf", "utf-8"]);
            verify(ed.notice.indexOf("only the first part") > 0, ed.notice);
            // all of it, on request
            p.openAll(); tryCompare(p, "peek", false, 9000); compare(p.text() === before, true); compare(p.readOnly, false); inStep(p, "all of it"); compare(p.large, d.tag !== "60000 short lines");
            p.selectRange(0, 0); p.takeFocus(); keyClick("Q"); compare(p.text() === "Q" + before, true); compare(p.dirty, true); compare(JSON.parse(ed.sessionBlob()).tabs.filter(function (t) { return t.path === "/d/" + name; })[0].all, true);
            p.save(false, null); tryCompare(p, "dirty", false, 9000); compare(disk["/d/" + name] === "Q" + before, true);
        }
        function test_8_an_ordinary_file_is_no_preview() { var p = load("h.js", lines(20000)); compare(p.peek, false); compare(p.large, false); compare(p.highlighting, true); compare(p.shownBanner, ""); }
        function test_9_brackets() {
            var gap = lines(150), p = load("i.js", "f(" + gap + ")\n[x\n"), end = p.text().indexOf(")\n[x");
            verify(gap.length > 8192);
            p.selectRange(2, 2); p.paintBrackets(); compare(p.bracketRects.map(function (r) { return r.bad; }), [false, false], "forwards");
            p.selectRange(end + 1, end + 1); p.paintBrackets(); compare(p.bracketRects.map(function (r) { return r.bad; }), [false, false], "backwards"); 
            var o = p.text().indexOf("["), c = p.text().indexOf("]"); p.selectRange(o + 1, o + 1); p.paintBrackets(); compare(p.bracketRects.length, 2); verify(p.bracketRects[1].x > p.bracketRects[0].x); compare(p.part(c, c + 1), "]");
            p.selectRange(end + 3, end + 3); p.paintBrackets(); compare(p.bracketRects.map(function (r) { return r.bad; }), [true], "nothing closes it");
        }
        function test_a_column_with_tabs() { var p = load("j.txt", "\tab\tc"); [[0, 1], [1, 5], [2, 6], [3, 7], [4, 9], [5, 10]].forEach(function (x) { p.selectRange(x[0], x[0]); compare(p.lineCol(), "Ln 1, Col " + x[1]); }); }
        function test_b_growing_into_a_long_file() {
            var p = load("k.js", lines(200)); compare(p.highlighting, true); p.insertAtCaret(lines(27000)); compare(p.large, true); compare(p.highlighting, false); compare(p.shownBanner, "large"); inStep(p, "grown");
            var q = load("l.js", "x\n"); q.insertAtCaret(new Array(25001).join("y")); compare(q.highlighting, false, "one line of 25000");
        }
    }
}
"""


class E8_Editor(unittest.TestCase):
    def qml(self, only="", change=lambda s: s):
        """The test functions whose name begins with one of `only`."""
        lp, source = lock_power(), change((QS / "Editor.qml").read_text(encoding="utf-8"))
        modules = {k: dict(v) for k, v in lp.MODULES.items() if k in ("Quickshell", "Quickshell.Io")}
        modules["Quickshell"]["singleton Quickshell"] = 'QtObject { signal began(var p); function env(n) { return ""; } function shellPath(p) { return p; } function execDetached(c) { } }'
        modules["Quickshell.Io"]["Process"] = """QtObject { property bool running: false; property var command: []; property bool stdinEnabled: false; property var stdout: null; property var stderr: null; property string got: ""
            signal started(); signal exited(int exitCode, int exitStatus); function write(s) { got += s; } function signal(n) { }
            onRunningChanged: if (running) { got = ""; started(); Quickshell.began(this); } }"""
        # every token the editor reads from Theme, with a value of the right kind
        tokens = []
        for n in sorted(set(re.findall(r"\bTheme\.(\w+)", source))):
            if n in ("px", "soften", "typePx", "swaSeam"):
                tokens.append("function %s(v) { return %s; }" % (n, "Math.round(v)" if n in ("px", "typePx") else '"#888888"' if n == "swaSeam" else "v"))
            elif n in ("mx", "mxBleed", "rose"):
                tokens.append("property bool %s: false" % n)
            elif n == "swaLitLook":
                tokens.append('property var swaLitLook: ["#111111", "#222222", "#333333", "#444444", "#555555"]')
            elif n == "swaTnum":
                tokens.append("property var swaTnum: ({})")
            elif n in ("fNum", "fUi", "fUiTitle", "swaNum"):
                tokens.append('property string %s: "%s"' % (n, "monospace" if n == "fNum" else "sans-serif"))
            elif n.startswith("swa"):
                tokens.append('property color %s: "#888888"' % n)
            else:
                tokens.append("property real %s: %s" % (n, {"aHover": 0.1, "aWash": 0.1, "durQuick": 0, "hair": 1, "textCrisp": 0}.get(n, 8 if n[0] in "sr" else 13)))
        singles = {**E8_SINGLES, "Theme": "QtObject { %s }" % "\n".join(tokens)}
        files = {n + ".qml": "import QtQuick\nimport QtQuick.Layouts\n" + body + "\n" for n, body in E8_PARTS.items()}
        copies = {"Editor.qml": source, "EditorSyntax.js": (QS / "EditorSyntax.js").read_text(encoding="utf-8"), "NyxOpen.js": (QS / "NyxOpen.js").read_text(encoding="utf-8")}
        keep = tuple(only.split())
        test = re.sub(r"function test_(\w)", lambda m: m.group(0) if m.group(1) in keep else "function skip_" + m.group(1), E8_TESTS)
        return engine(self, modules, singles, files, copies, test)

    def passes(self, only, count):
        rc, res, out = self.qml(only)
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-5000:])
        self.assertEqual(sum(bool(re.match(r"E8::test_", k)) for k in res), count, res)
        for bad in ("TypeError", "ReferenceError", "Unable to assign", "Binding loop"):
            self.assertNotIn(bad, out)
        return out

    def test_lines_and_colours_follow_every_change(self):
        self.passes("1 9 a b c", 5)

    def test_a_key_does_not_read_the_file(self):
        self.passes("2 3", 2)

    def test_the_pause_and_the_crash_copy(self):
        self.passes("4 5 6", 3)

    def test_a_very_long_file(self):
        self.passes("7 8", 4)

    def test_what_a_key_runs_never_asks_for_the_whole_text(self):
        """Every function a key goes through, from onEdited and from the caret: none of them has edit.text or text() in it."""
        src = (QS / "Editor.qml").read_text(encoding="utf-8")
        src = src[src.index("    component DocPane: Item {"):]
        funcs = {m.group(1): m.start() for m in re.finditer(r"\n        function (\w+)\(", src)}

        def body(name):
            i = src.index("{", funcs[name])
            depth, j = 0, i
            while True:
                depth += {"{": 1, "}": -1}.get(src[j], 0)
                if depth == 0:
                    return re.sub(r"//.*", "", src[i:j + 1])
                j += 1
        seen, todo = set(), ["onEdited", "moved", "editKey", "paintBrackets", "updateRows", "lineCol", "put", "cutOut", "insertAtCaret", "newline"]
        # only in a pause, for one command on the whole selection, or once when a check fails
        rare = {"rebuildLines", "undo", "redo", "resetStates", "toggleComment", "duplicateLines", "deleteLines", "moveLines", "indentLines", "mapLines", "replaceRange"}
        while todo:
            f = todo.pop()
            if f in seen or f in rare or f not in funcs:
                continue
            seen.add(f)
            b = body(f)
            self.assertIsNone(re.search(r"\bedit\.text\b|\bpane\.text\(\)", b), f)
            todo += re.findall(r"\bpane\.(\w+)\(", b)
        self.assertGreaterEqual(seen, {"follow", "relined", "lineOf", "startOf", "backupSoon", "countSoon", "syncTab", "stateAt", "lineText", "part", "charAt"})


# ══ Lint ══════════════════════════════════════════════════════════════════════════════════════════════════════════════
class Lint(unittest.TestCase):
    SHELL = ["bin/nyxus-context-menu.sh", "bin/nyxus-smart-toast"]
    QML = ["quickshell/Editor.qml", "quickshell/Sys.qml"]

    def test_bash(self):
        for f in self.SHELL:
            r = subprocess.run([BASH, "-n", str(ROOT / f)], capture_output=True, text=True)
            self.assertEqual((r.returncode, r.stderr), (0, ""), f)

    def test_qmllint(self):
        lint = QT6 / "qmllint"
        if not lint.exists():
            self.skipTest("Qt 6 qmllint is not installed")
        for f in self.QML:
            r = subprocess.run([str(lint), str(ROOT / f)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr[-2000:])
            self.assertNotRegex(r.stdout + r.stderr, r"(?m)^Error:|syntax error")

    def test_python(self):
        for f in ("quickshell/nyxus_calendars.py", "tests/test_audit_pack_wave1_6.py"):
            compile((ROOT / f).read_text(encoding="utf-8"), f, "exec")


if __name__ == "__main__":
    unittest.main(verbosity=2)
