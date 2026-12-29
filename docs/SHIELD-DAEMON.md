# Nyxus Shield, live: `nyxus-shieldd`

`nyxus-shield` says how well this computer is protected right now. `nyxus-shieldd` is its other half: it stays, and tells
you when something **new** happens that you should know about. It has four watchers:

| Watcher | Tells you when |
|---|---|
| `ports` | a program starts to accept connections from other computers |
| `persistence` | something new can start by itself: when you sign in, with a terminal, at set times, or when a program asks for it |
| `usb` | a USB device is plugged in that has not been here before |
| `downloads` | a file arrives in Downloads that is not what it looks like, or that does something dangerous |

The first look at each one only learns what is there. After that, anything new is written to a log and shown once: what it
is, where it is, why it matters and what you can do.

This page says what it reports and how to answer, how it is built and what that costs, what it cannot tell you, and how it
starts. **From version 2.1 on it starts by itself** when you sign in ([below](#how-it-starts)).

## The rules it keeps

- **It only watches.** It never deletes, moves, quarantines, blocks or stops anything of yours. Every alert has steps, and
  you are the one who takes them.
- **It never becomes root.** It asks for no password, and as root the guardian refuses to run. The first thing every
  command does is give up the chance of becoming root later (`no_new_privs`), for itself and for whatever it starts.
- **Nothing leaves the computer.** There is no network code, no telemetry and no update check. The only sockets it opens go
  to the kernel.
- **It starts five programs and no others**, with fixed first words (`ALLOWED` in its source; anything else raises an error):
  `notify-send`, `systemctl is-active nyxus-lockdown` (is Travel Mode on?), `nyxus-shield ports --json`, and, only when you
  switch ClamAV on, `clamdscan` and `clamscan`, never with `--remove` or `--move`.
- **It never guesses.** What could not be checked is reported as "could not be checked", not as fine. "Nothing suspicious
  was found" does not mean "safe", and it says so.
- **It says when it forgot.** If its memory is gone or damaged it learns the computer again, keeps the damaged file, and
  tells you, because somebody may have done that to hide something.

The kernel holds it to the first three: see [What the kernel enforces](#what-the-kernel-enforces).

## Commands

| Command | What you get |
|---|---|
| `nyxus-shieldd --daemon` | the guardian: it watches until it is stopped. There is one per person |
| `nyxus-shieldd --once [--notify] [--json]` | one look at everything, now, without a guardian. `--notify` also shows it on the screen |
| `nyxus-shieldd --status [--json]` | does it run, what is open, what does each watcher know |
| `nyxus-shieldd --events [--limit N] [--kind KIND] [--json]` | the event log, newest last |
| `nyxus-shieldd --allow ...` | "this is mine": see [Allowing things](#allowing-things) |
| `nyxus-shieldd --ack ID\|all` | "seen": closes an alert and allows nothing |
| `nyxus-shieldd --check PATH... [--json]` | what the Downloads check says about any file or folder |
| `nyxus-shieldd --config [--json]` | the settings in use, and what is wrong with the file |

Every command also works without its dashes (`nyxus-shieldd status`). Exit codes: 0 done, whatever it found; 1 it could not
be done; 2 wrong usage; 3 a guardian is already running.

## What it reports

| Level | Means | On the screen |
|---|---|---|
| `critical` | look now | an urgent notification |
| `warning` | look at it soon | a normal one |
| `notice` | good to know | a quiet one |
| `info` | nothing to do | not shown, only written down |

### ports

Every two seconds it asks the kernel who is waiting for connections, over TCP and UDP, IPv4 and IPv6. It is the question
that `ss -tuln` asks.

| Level | A new program accepts connections from others |
|---|---|
| `critical` | and it runs from a temporary folder, `~/.cache` or Downloads, or its file was deleted after it started, or Travel Mode is on |
| `warning` | and none of that is so |
| `notice` | and none of that is so, and the firewall keeps the others out |
| `info` | on a UDP port from the range that the kernel hands out, still open after 30 seconds (calls and games do this) |

Not reported: what was there at the first look, unless it runs from one of those odd places; what only this computer or your
own Tailscale devices can reach; what `nyxus-shield ports` calls expected (the services Nyxus runs, and `listeners.allow`);
network discovery, DHCP, Tailscale's own port, and the ports a browser opens for a call.

A program is known by protocol, port and name and, unless it is the system's own program of that name, also by where its
file is. So a program in your home folder that calls itself `sshd` is not taken for the real one.

The kernel hands out ports by itself, usually 32768 to 60999, to programs that do not care which one they get. A program that
is known on one of these is known on all of them, because it gets another one every time. There are two exceptions, and each
port of theirs is reported:

- **What does as it is told:** `python3`, `node`, `bash`, `perl`, `ruby`, `php`, `lua`, `java`, `wine` and the like, and what
  passes a connection on, like `nc`, `socat` and `ssh`. Their name says nothing about the script behind it. It is the file that
  runs that counts, whatever its version, so a script cannot get around this by calling itself something else.
- **A program of yours that hides which one it is**, unless its service has a name.

### persistence

| Place | What starts from there |
|---|---|
| `~/.config/autostart/` | programs, when you sign in |
| `~/.config/systemd/user/`, `~/.config/systemd/user.control/`, `~/.local/share/systemd/user/` | services and timers, and the links that switch them on |
| `~/.local/share/dbus-1/services/` | programs that start when another one asks for them |
| `~/.bashrc`, `.bash_profile`, `.bash_login`, `.profile`, `.zshrc`, `.zprofile`, `.zshenv`, `.zlogin`, `~/.config/fish/` | whatever is in them, with every terminal or when you sign in |
| `~/.config/environment.d/` | nothing by itself, but programs get these variables when they start |
| `~/.config/hypr/`, files that end in `.conf` | the lines that run something: with the desktop, after a while without input, on the lock screen, with a touchpad gesture or with a plain key. Lines that bring in another file or a plugin count too, and so do variables that can change what is run. Colours, gaps and shortcuts (Super+T, Print, the volume keys) do not |
| `~/.config/hypr/`, files that end in `.lua` | every line but comments and shortcuts as Settings writes them, because Lua can do anything. Hyprland reads a `hyprland.lua` instead of `hyprland.conf`, so one that appears is said as that |
| `~/.config/hypr/scripts/` | the scripts that these lines call |
| `~/.local/bin/` | your own programs, whenever you call them by name |
| `/var/spool/cron/` | your own timetable (`crontab -e`), where cron is installed. The image does not have it |
| `~/.ssh/authorized_keys`, `~/.ssh/rc` | nothing by itself, but they say who can sign in to this computer, and what runs then |

The kernel says when one of these changes (inotify). Once a minute they are all compared as well, in case a message was
missed. What counts is the content (SHA-256): a file that was only touched, or changed and put back, is not news.

| Level | When |
|---|---|
| `critical` | what is new downloads code and runs it at once, unpacks hidden code and runs it, lets somebody else in, deletes everything, runs something from a temporary folder, or puts a library that is not the system's into other programs. This is reported at the very first look too |
| `warning` | any other new or changed start entry, service, shell file, timetable, key, variable or script of the desktop, or file you added to the list yourself; a program in `~/.local/bin` that has the name of a system program, or that downloads code and runs it (it runs only when you call it); a file that cannot be read to its end, or not within ten seconds, as it may have been made for that. This last one is reported at the very first look too |
| `notice` | any other new or changed program in `~/.local/bin`; a service of the system's that was switched on; something that was switched off; lines that were only taken out |
| `info` | a startup file is gone; a line that ran something was taken out of a Hyprland file |

The alert says what a start entry or a service runs, and which lines of a shell file, a timetable or a Hyprland file are new
("has 2 new lines (14, 15)").

### usb

| Level | When |
|---|---|
| `critical` | a new keyboard, mouse, other input device, network adapter or drive, **while the screen is locked or in Travel Mode** |
| `warning` | one of these at any other time; any other new device while the screen is locked or in Travel Mode |
| `notice` | any other new device |

A device is known by its vendor and product number (`046d:c52b`, `lsusb` shows them) and by what it can do. So a drive you
know that one day is a keyboard as well is reported: "A known USB device now also acts as: keyboard".

### downloads

Every file that arrives in Downloads is looked at as soon as it is complete, up to five folders deep. It is opened to be
read, and never run.

| Level | What it finds |
|---|---|
| `critical` | **not what it looks like:** `invoice.pdf.desktop`, `photo.jpg.sh`, `doc.png.exe`; a program, script or launcher that is called `.pdf`; a launcher that shows itself as `invoice.pdf`; a program whose name has hidden characters that turn part of it around; a command pushed out of sight with spaces |
| `critical` | **does harm:** a script that unpacks hidden code and runs it (`base64 -d \| sh`), lets somebody else in (a remote shell), deletes everything or wipes a disk; a launcher whose `Exec=` does any of this, or downloads code and runs it |
| `warning` | a script that downloads code and runs it (`curl … \| sh`, `wget … \| bash`, `sh -c "$(curl …)"`), also when it saves it first; one that unpacks a program from its own text, saves it and runs it; any other launcher (the alert says what opening it runs); a script with the code of a remote shell in one of its texts; a hidden file that can run; a document that is marked as a program (`+x`); a file that cannot be read to its end, or not within ten seconds: it was not checked, and may have been made for that |
| `notice` | a program (ELF, so an AppImage too); any other file that is marked as a program; a script that opens a connection by itself (`/dev/tcp`); a script so long that only the first part of it was read |

Not reported: ordinary documents, pictures, music, archives and scripts; a Windows program that says it is one (it does not
run here); what was there before the first look. A download that is still going on is left alone until it is finished. A
folder you unpacked is one alert, not one for each file.

Why is `curl … | sh` in a downloaded script only a warning? Many honest installers do it. In something that runs whenever
you sign in it is critical.

The shell code is read as a shell would read it, and never run to find out what it does. What a program gets from outside
is followed to the shell that runs it: through quotes, variables, lists, pipes, blocks and functions, through a file that it
is saved to first, and into code that is handed to another program (`watch`, `su -c`, `find -exec`, `trap`). Launchers and
systemd units have spellings of their own for a space or a letter (`\s`, `\x20`), and those are read too. We tried this on the
install scripts of 67 well-known projects. 13 of them got a warning, and rightly so; one got a notice, and 53 nothing.

**ClamAV** stays out of this until you set `"clamav": true` in the settings and it is installed. `clamdscan` is tried first:
it is quick, and needs the clamd service. Then `clamscan`, which took 7 seconds and 1 GB of memory for one small file here
(20 seconds the first time). After a scan it rests three times as long as that took, so a file that never stops changing
cannot keep the computer busy. When nothing could be scanned, `--status` says that, and why. ClamAV skips files of more than
100 MB and calls them clean; the status says how many it skipped. What ClamAV finds is `critical`. If it is a mistake,
`--allow --event` says so, for that finding in that file as it is. Allowing the download for any other reason does not.

## How it tells you

- The same thing is shown once an hour (`cooldown_minutes`). It is shown sooner only when it got worse, or when a startup
  file has yet another content, and that three times at most.
- There are never more than three notifications at once: the third then counts the rest. And there are never more than ten
  in ten minutes. Critical ones have ten of their own, so a flood of small things cannot hide a big one.
- One that cannot be shown yet, because you are just signing in, is tried again for ten minutes.
- An alert stays on the list until you answer it, or until what it is about has ended: the program stopped listening, the
  device was pulled out, the file is gone or as it was.
- **One that you cannot have seen does not just disappear.** When it came while the screen was locked it stays until you
  answer it, and says that it is over. When it could not be shown it stays until it has been.
- When it cannot save anything, because the disk is full for example, it says so, once an hour. New things are still shown,
  and each of them once.

## Allowing things

```
nyxus-shieldd allow --event 5978f3c1               exactly what this alert is about, and nothing more
nyxus-shieldd allow --port 8000                    whatever listens on port 8000
nyxus-shieldd allow --port tcp/8000:python3        only this program
nyxus-shieldd allow --port 'tcp/*:syncthing'       this program on any port
nyxus-shieldd allow --usb 046d:c52b                this model, for what it can do now
nyxus-shieldd allow --persistence ~/.bashrc        this file as it is now; its next change is reported again
nyxus-shieldd allow --persistence ~/.local/bin/mytool --always
nyxus-shieldd allow --download ~/Downloads/tool.sh
nyxus-shieldd allow --all                          everything that is open now
nyxus-shieldd allow --list
nyxus-shieldd allow --remove --port 8000           take it back
```

`--event` is the narrowest: this program from this place, this content of this file, this device for what it can do now.
`--usb` for a device that is not plugged in allows whatever it can do. `--remove` also forgets what the first look learned,
so the thing is reported like anything new. What the guardian says about itself (a mistake in the settings, a lost memory)
cannot be allowed, only closed with `--ack`. Every change of the list is an event in the log.

## Settings

`~/.config/nyxus/shield.json`. The file and everything in it is optional. The guardian reads it again when it changes, and
never writes it. These are the built-in values:

```json
{
  "notify": "notice",
  "cooldown_minutes": 60,
  "ports": {"enabled": true, "every_seconds": 2},
  "persistence": {"enabled": true, "extra": []},
  "usb": {"enabled": true},
  "downloads": {"enabled": true, "folder": "", "clamav": false},
  "allow": {"ports": [], "usb": [], "persistence": []}
}
```

| Setting | Meaning |
|---|---|
| `notify` | the least serious level that is shown on the screen: `notice`, `warning`, `critical`, or `off`. Everything is still written down |
| `cooldown_minutes` | how long the same thing stays quiet, 0 to 10080 |
| `enabled` | `false` switches that watcher off. What it has found stays on the list until you answer it |
| `ports.every_seconds` | how often the kernel is asked, 1 to 300 |
| `persistence.extra` | more files or folders to watch, like `["~/.vimrc", "~/bin"]`. Of a folder, what is in it and in the folders up to two further down |
| `downloads.folder` | empty: the desktop's own Downloads folder, whatever it is called in your language |
| `allow` | the words of `--allow`. A persistence path may have `*` in it: `"~/.config/systemd/user/syncthing*"` |

A mistake in this file never switches a watcher off. The built-in value is used instead, and you are told.

## Its files

All in `~/.local/state/nyxus/shield/`, which only you can open (0700, files 0600). The `.json` files are replaced whole or
not at all, so a program that reads one never finds half of it. The log only grows, a line at a time.

| File | What is in it |
|---|---|
| `events.jsonl` | the log: one event in each line. At 5 MB it becomes `events.jsonl.1`; three old ones are kept |
| `state.json` | what is open, the last 20 alerts, and how each watcher is doing: for other programs to read |
| `allow.json` | what you allowed with `--allow` |
| `baseline.json` | what is known: listening programs, devices, and the fingerprints of startup files |
| `lock`, `daemon.lock` | who is writing now, and which process is the guardian |
| `*.damaged`, `*.damaged.2`, … | a file that could not be read. It is set aside, never thrown away, and never written over by the next one. The alert says which it is |

An event:

```json
{
  "schema": 1,
  "id": "00e76007",
  "ts": 1797884600.0,
  "time": "2026-12-21T15:23:20-05:00",
  "kind": "persistence",
  "what": "new",
  "severity": "warning",
  "title": "Something new can start by itself",
  "text": "~/.config/autostart/helper.desktop is new. It runs “/opt/helper --quiet”.",
  "key": "persistence//home/user/.config/autostart/helper.desktop",
  "fix": [
    "Look at it: less /home/user/.config/autostart/helper.desktop",
    "If you did not add this, take it out again and find out which program did"
  ],
  "allow": "nyxus-shieldd allow --event 00e76007",
  "path": "/home/user/.config/autostart/helper.desktop",
  "source": "autostart",
  "runs": "/opt/helper --quiet",
  "lines": [],
  "fingerprint": "b4b23e04fcd7febec43160c097ee858c746cdb75258a0ae8c9d8dcad76f78156"
}
```

Everything up to `allow` is in every event. The rest depends on `kind`: a port has `port`, `proto`, `addresses`, `program`,
`exe`, `pid`, `unit` and `firewall`; a USB device has `usb_id`, `kinds`, `label`, `locked` and `travel`; a download has
`path`, `reasons` and `files`. `times` appears when the same thing happened again.

`state.json`, on a quiet day:

```json
{
  "schema": 1,
  "updated": "2026-12-21T15:24:02-05:00",
  "updated_ts": 1797884642.118,
  "headline": "Nothing new",
  "counts": {"open": 0, "critical": 0, "warning": 0, "notice": 0},
  "daemon": {
    "running": true, "pid": 1423, "since": "2026-12-21T09:02:11-05:00", "since_ts": 1797861731,
    "held": ["files", "sockets", "tcp", "udp", "signals"]
  },
  "watchers": {
    "ports": {"enabled": true, "ok": true, "note": "", "since": "2026-12-01T10:00:00-05:00", "known": 6, "open": 0},
    "persistence": {"enabled": true, "ok": true, "note": "", "since": "2026-12-01T10:00:00-05:00", "known": 48, "open": 0},
    "usb": {"enabled": true, "ok": true, "note": "", "since": "2026-12-01T10:00:00-05:00", "known": 5, "open": 0},
    "downloads": {
      "enabled": true, "ok": true, "note": "", "since": "2026-12-01T10:00:00-05:00",
      "folder": "~/Downloads", "looked": 31, "clamav": "off", "open": 0
    }
  },
  "settings_notes": [],
  "alerts": [],
  "recent": []
}
```

`alerts` and `recent` hold whole events. An open alert also has `first` (when it was first seen) and, where it applies,
`away` (it came while the screen was locked) and `over` (since when what it is about has ended). A watcher that could not
look has `"ok": false`, and `note` says why.

**For Settings and `nyxus-shield`:** `nyxus-shieldd --status --json` prints the same object, and asks at that moment whether
the guardian runs. The file alone can be out of date about that: a guardian that was killed had no time to write it down. So
a page can watch `state.json` for changes, and should ask the command when it opens. (The command adds `test_hooks`, which is
empty on a real computer.) `title`, `text` and `fix` are ready to be shown as plain text.

## How it is built

```
  a folder changed (inotify) ─┐
  a USB device came (uevent) ─┤    ┌───────────────┐  forks   ┌──────────────────────────────────┐
  2 s: who listens? ──────────┼──> │ resident half │ ───────> │ one look: read, judge, write     │
  60 s: compare everything ───┘    │ only waits    │ <─────── │ down, hand the text back, end    │
                                   └───────┬───────┘   text   └──────────────────────────────────┘
                                           │ forks            ┌──────────────────────────────────┐
                                           └────────────────> │ show it: notify-send, end        │
                                                              └──────────────────────────────────┘
```

- **The resident half only waits**, in one `poll()`. It never loads the modules for reading, hashing or JSON. That is why it
  stays small.
- **A look is a process of its own** that ends after a few hundredths of a second. So a file made to crash or hang a scanner
  cannot take the guardian down. A look that takes a minute is stopped (ClamAV: 15 minutes) and tried again later, and the
  status says "could not check" until it works. There are never more than three at once.
- **Reading and talking are kept apart.** What reads files from outside cannot talk to the desktop. What talks to the
  desktop reads nothing from outside: it is given finished text.
- **Something that never stops changing** costs a look every few seconds, not one for each change.

## What it costs

Measured on an 8-core laptop with Linux 7.3 and Python 3.14, on a desktop in use with about 600 processes and 700 startup
files.

| | |
|---|---|
| Memory while it waits | **12 to 14 MB** (RSS): the more open sockets there are, the more. About 5 MB are its own, the rest is shared with other programs. An empty Python takes 8.8 MB |
| Threads and open files | 1 and 8 |
| Processor while it waits | **0.02 to 0.03 % of one core**: it wakes up once or twice a second at most. It never spins |
| One look | 35 to 90 ms of processor time, and up to 20 MB for that moment |
| All of it together | 0.1 to 0.4 % of one core: a look follows each time a program opens a port, and some do that often |
| Disk | nothing is written while nothing happens |
| From the start until all four have looked | about 1 second |
| From the change to the alert | startup file 0.6 s, download 1.2 s, listener 1.0 to 1.3 s, USB device 1.7 to 1.8 s (measured on a made-up computer, which gets no message from the kernel) |
| The slowest 256 KB file we could make | 3 s, and 5 s on a computer that was busy with other things, in a look of its own |

It has limits, so that a full folder cannot make it slow, and it says so when one is reached. It looks at 20,000 files in
Downloads and at 5,000 startup files (the status says when there are more), and at the first 256 KB of a script (the alert
says when it is longer, and a long script in Downloads is reported for that alone). 200 folders in Downloads are watched
live; when there are more, it also looks once a minute. No file, in Downloads or among the startup files, gets more than ten
seconds: the alert says that it was not read to its end, and the others are looked at as always. When so much arrives in
Downloads that 20 seconds are not enough for it, the next look goes on with the rest.

## What the kernel enforces

Rules in the source are a promise. Landlock, which needs no root, makes the kernel keep it. Before the half that reads opens
a file from outside, it gives up these rights for good, for itself and for all it starts:

| It cannot | Since Linux |
|---|---|
| create, change, rename or delete a file, except in its own folder | 5.13 (cutting a file short: 6.2) |
| open a TCP connection, or wait for one | 6.7 |
| stop another program, or send it any signal | 6.12 |
| talk to another program over a local socket: the desktop, D-Bus, your systemd | newer. `--status` says what this kernel enforces |
| send anything over UDP | newer, as above |

- So a file that takes a scanner over can make the guardian wrong. It cannot change what is in your files, send them
  anywhere, or start something outside.
- The process that shows notifications needs the desktop, so it keeps that one right. The others it gives up as well.
- With ClamAV on, the half that reads may also write to a scratch folder and talk to clamd in `/run/clamav`.
- Two looks come first, because a program held like this is not told what others have open: who has which port, and what is
  plugged in. They ask the kernel and open no file from outside. They are held before anything is judged or written.
- `--check` may change nothing at all.
- On a kernel without Landlock the guardian still works, and `--status` says that only its own rules hold it.

Landlock does not cover a file's permissions and dates. The source has no call that changes them, but a scanner that was
taken over could do that to files of yours.

## Privacy

It keeps, for you alone: the names of programs that listen, their ports and where their files are; the numbers and labels of
USB devices; the paths of startup files, with a fingerprint of each, and of each line where the alert names lines; what start
entries run, **with passwords and keys left out**; and the names of downloads that were reported or that just arrived.

Nothing else of what is in your files is kept or shown. USB serial numbers are not even read, and neither is whom you are
connected to.

To make it forget everything, delete the folder. It learns the computer again, and says that it did.

## What it cannot tell you

1. **It is an alarm, not a lock.** It says what happened and stops nothing. A new keyboard has already typed when you read
   about it: USBGuard is what keeps one out.
2. **A program that runs as you can fool it.** It can stop the guardian, or add itself to what is known. Deleting the memory
   is noticed, a careful change is not. It is there for the many things that do not expect it.
3. **What is there at the first look counts as known**, unless it is plainly harmful. On a computer you do not trust, read
   the lists yourself: `nyxus-shield ports`, and Settings > Startup apps.
4. **ports.** A program that listens for less than two seconds can be missed. Another user's program is named by its
   service, or not at all; those without a name count as one on the ports that the kernel hands out. Outgoing connections and
   the inside of a container's own network are not watched. Scripts are not told apart: where `python3` is known or allowed on a
   port, every script is, on that port, and `allow --port 'tcp/*:python3'` allows every script on every port. On a UDP port that
   the kernel could have handed out, a script is only written down, as any program is. A language that is missing from `TOLD` in
   the source counts as an ordinary program.
5. **persistence.** It watches your own files. The system's (`/etc`, system services) need root to be changed. It does not
   follow what a startup file brings in: a program elsewhere, a sourced file, the folder of the desktop shell. Nor does it
   watch what only starts when you choose it, like a launcher in `~/.local/share/applications` that takes the place of a
   known one, or a new shortcut. Add such files to `extra`. Add-ons of a browser or an editor are not watched either.
6. **usb.** Two devices of the same model look alike. Thunderbolt, Bluetooth and memory cards in a built-in slot are not USB.
7. **downloads.** It looks for tricks, it does not know viruses (ClamAV does). A document that attacks the program that opens
   it is not recognised, and neither is a macro. An archive is looked at when you unpack it. Languages other than shell are
   only searched for a few signs, and shell code can be written so that nobody recognises it without running it. What a
   script gets with `git`, `scp` or `rsync`, takes out of an archive or installs as a package is not followed. In Downloads it
   does not look deeper than five folders, nor into `.git`, `node_modules` and `__pycache__`. A file that is saved somewhere
   else is not seen. For all of these there is `--check`.

---

## How it starts

Two files make the guardian start for every person who signs in. Both came with version 2.1.

**1. The unit, `systemd/user/nyxus-shieldd.service`:**

```ini
[Unit]
Description=Nyxus Shield guardian (new listeners, startup files, USB devices, downloads)
Documentation=file:///usr/local/bin/nyxus-shieldd
# people only: not the greeter's own session or other system accounts
ConditionUser=!@system
# the off switch, as the other Nyxus services have it
ConditionPathExists=!%h/.config/nyxus/shieldd.disabled
# not on the live medium: there is nothing to compare with
ConditionPathExists=!/run/archiso
# a computer without the program skips this, instead of failing at every sign-in
ConditionFileIsExecutable=/usr/local/bin/nyxus-shieldd

[Service]
Type=exec
ExecStart=/usr/local/bin/nyxus-shieldd --daemon
ExecReload=/usr/bin/kill -HUP $MAINPID
Restart=always
# 10 seconds at first, then longer each time, up to 10 minutes: one that cannot start must not fill the journal
RestartSec=10
RestartSteps=6
RestartMaxDelaySec=600
# 3: one is running already
RestartPreventExitStatus=3
# only the guardian is told to stop; it ends its own helpers, and writes down that it stopped
KillMode=mixed
TimeoutStopSec=15
UMask=0077
Nice=5
TasksMax=64
# the guardian needs 12 MB; clamscan, when it is switched on, needs 1 GB
MemoryMax=2G
OOMPolicy=continue
# No Protect...= or Private...= line here: in a user's service they need a user namespace, and from inside one the
# kernel does not say which program has a port. The guardian holds itself with Landlock instead.
NoNewPrivileges=true
RestrictAddressFamilies=AF_UNIX AF_NETLINK
RestrictNamespaces=true
RestrictRealtime=true
RestrictSUIDSGID=true
LockPersonality=true
SystemCallArchitectures=native
StandardOutput=null
StandardError=journal

[Install]
WantedBy=default.target
```

**2. A line in `systemd/user-preset/80-nyxus.preset`:** `enable nyxus-shieldd.service`

`iso-builder/build-iso.sh` copies `bin/` and `systemd/user/`, and enables what the preset lists.

**Do not add `ProtectSystem=`, `ProtectHome=`, `PrivateTmp=` or any other `Protect…=` or `Private…=` line.** In a user's own
service these need a user namespace, and from inside one the kernel does not say which program has a port. The guardian would
run and see less, without an error. Landlock does their work here.

| Risk | Detail |
|---|---|
| two notifications for one new USB drive | `nyxus-usb-watch` says that a drive was plugged in, the guardian that it is new. Only the first time |
| notifications while you develop | a test server on `0.0.0.0` is reported once for each port. `allow --port 'tcp/*:node'` ends that, for everything that `node` runs |
| ClamAV and memory | up to 1 GB for some seconds after each download, and only for people who switch it on |

**Recommended: yes.** To try it on one computer first, once `nyxus-shieldd` is in `/usr/local/bin`, as that person and
without root:

```
cp nyxus-shieldd.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now nyxus-shieldd
nyxus-shieldd --status
systemctl --user disable --now nyxus-shieldd       # undo
```

Before it ships, on an installed system: sign in, lock and unlock, sleep and wake, plug in a keyboard and a drive, install
updates, and read `--events` after a day of ordinary use. Anything in there that is ordinary should become expected.

## Tests

`python3 tests/test_shield_daemon.py` takes about two minutes and needs nothing but Python. It gives the tool a made-up
computer: a home, a `/proc`, a `/sys` and stand-ins for every program it may start. So it opens no window, and changes
nothing on the computer it runs on. It also runs the real guardian on that made-up computer, takes the rights away and tries
to use them, and compares the tool's idea of "reachable" with that of `nyxus-shield`.

Two variables point the tool at such a computer: `NYXUS_SHIELD_ROOT` (a folder that stands in for `/`, above `/proc` and
`/sys`) and `NYXUS_SHIELD_BIN` (the only folder programs are started from). `--status` shows when one is set. Root ignores
them.

What has been tested by hand so far: the unit above with `systemd-analyze --user verify`, the guardian under the same system
call limits, and the real `notify-send`, `clamscan` and `clamdscan` started from inside the sandbox. It has also watched a real
desktop session for a minute at a time, started from a terminal: that is where the numbers above come from. **It has not run as
a service of a real session yet.**

## Known gaps

- Settings > Security does not show the guardian's alerts yet, and `nyxus-shield` does not count whether it runs.
- What it says is in English only.
- The kernel's own "a USB device came" message was tested with made-up messages only. If one is missed, the comparison once a
  minute finds the device.
