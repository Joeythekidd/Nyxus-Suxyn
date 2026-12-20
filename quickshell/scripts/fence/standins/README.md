# scripts/fence/standins: stand-ins for tools the sealed test session blocks on purpose

The sealed test session (the "fence") stubs every tool that could make a sound or reach a real system service
(mpv, busctl, pactl, nmcli, ...). That is deliberate and stays. These files are NOT a way around it: each one is a
stand-in that does nothing real, so a page can be judged with believable state. Put the two programs first on the
fence's PATH (before the harness's own stub directory) and start the fake service on the fence's private bus.

| file | stands in for | what it does | what it never does |
|---|---|---|---|
| `mpv` | the music player | keeps a play queue and a clock, answers mpv's JSON IPC on `--input-ipc-server` (the properties and commands `media-io.py` uses) | opens a sound device, decodes or plays anything |
| `busctl` | `busctl` | answers two read-only calls, `UPower EnumerateDevices` and `UPower.Device GetHistory`, from the private bus `unix:path=/run/fx/sysbus` (hard-coded), printed like `busctl --json=short`; passes every other request on to the harness stub | talks to the real system bus, runs the real `busctl` (a `/usr` path is never executed) |
| `fake_upower.py` | the power service | one laptop battery on the PRIVATE bus only (it refuses any other address): the properties Quickshell's UPower service reads, plus a made-up but believable charge history for `GetHistory` | registers on a real bus |
| `mk-music.sh` | a music folder | makes three made-up tone files with tags under `~/Music/Night Bench` inside the fence (ffmpeg, `-nostdin`) | touches a real library |

Use:

    fake_upower.py unix:path=/run/fx/sysbus <percent> <state 1=charging 2=discharging 4=full> <seconds left> &
    NYXUS_MEDIA_AO=null NYXUS_MEDIA_NO_MPRIS=1 qs ...          # the Media backend also asks mpv for no sound output

Proofs that used them: the Media deck's seek line and volume by real pointer (media-deck-1212), the Power page's
"battery's day" curve (power-day-1212). A pass with a stand-in shows the shell's own logic and drawing, not the
real tool's behaviour: say so in the report.
