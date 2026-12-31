# Lighter shell: what the desktop costs at rest, and why

Measured 2026-12-27 on a test laptop (i7-12700H, 20 threads; the Intel graphics draw, the RTX 3060 idles; 1920x1080 at 144 Hz), shell files
identical to ship `8768ac5a`. Nothing in the shell was changed: these runs only switch existing settings, one at a time, and
put `settings.json` back byte for byte.

**In one line: the bar's fog is about 70 % of the cost of an idle desktop, and part of that goes to redrawing frames that have not changed.**

## Numbers

Screen on, no window open, desktop not in its five-minute rest. "Total" is the whole computer. "Shell" and "Hyprland" are percent
of **one** core. "Graphics" is milliseconds of graphics work per second by the shell. One reading of 7 s each, except "everything on" (three).

| Setting | Total | Shell | Hyprland | Graphics |
|---|---|---|---|---|
| Everything on | 3.4 to 3.5 % | 54 to 56 | 23 to 25 | 440 to 550 |
| Star sky off | 3.6 % | 55 | 25 | 445 |
| **Bar fog off** | **1.4 %** | **17** | **8** | **55** |
| Fog and sky off | 1.0 % | 8 | 3 | 6 |
| Calmer fog (`bar_fog_idle_hz` 48) | 3.4 % | 49 | 24 | 428 |
| Quality: balanced | 3.2 % | 48 | 24 | 352 |
| Quality: light | 3.0 % | 44 | 24 | 267 |
| Screen at 60 Hz | see note | 41 | 12 | 517 |
| Screen at 60 Hz, balanced | 2.4 % | 38 | 13 | 435 |

- Note: the 60 Hz total (3.8 %) was spoiled by another program starting many processes during that reading.
- "Everything on" swings by 100 ms of graphics work between readings, so small differences in that column mean nothing.
- After five minutes without input the desktop rests by itself: about 0.9 to 1.4 % in total. With the fog
  off as well it was 0.8 %.
- The 3 to 5 % seen on this computer matches: about 3.4 % for the desktop, more with an app open.

## What was found

1. **Fog: unchanged frames are drawn again.** At 144 Hz the fog moves on every second frame; on the others `Swirl.qml` `_vsFrame()` asks
   for a new frame only to keep its clock going, and Hyprland composes the screen again. The quality settings barely help for the
   same reason: still 144 frames a second. Locked file, so a proposal: **PRP-0529**. The saving is **not measured**; 60 Hz is only a hint.
2. **Laptops with Intel and NVIDIA are taken for NVIDIA**, so the lighter step for built-in graphics is never used: **PRP-0530**.
3. **The Hardware app reads everything every 2 s while open:** 22 to 38 % of one core in helper programs. By the code this goes on
   while it is minimised; that case was not measured. Proposal: **PRP-0531**.
4. **Memory:** shell 812 MB, 742 MB after asking it to release idle apps; lock screen 83 MB, password-prompt helper 131 MB.

A small thing seen during the Twin runs: when the shell fails with exit status 255, its card says "ended on signal 127", which is
not a real signal. Proposal: **PRP-0532**.

## Not done

- No `Bar*.qml` was changed, not even for a test, so there is no patch to hand over. The cause sits in `Swirl.qml`, which is locked.
- Power use, battery life and how even the motion looks were not measured.
- One computer only. A computer without any graphics chip was not tested in normal use (the Twin runs draw that way, but were not
  measured at rest).

## Tools (`tools/msi-bench/`)

| File | What it does |
|---|---|
| `measure.py` | One reading, without changing anything; also notes whether the reading was quiet |
| `ab.py` | Changes one setting at a time and puts it back; stops when the desktop is resting; refuses a computer not marked as a bench |
| `table.py` | Prints readings as a table and marks spoiled and resting ones |
| `keep-awake.py` | Keeps the bench's screen on for some hours |
