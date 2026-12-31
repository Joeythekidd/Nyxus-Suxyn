# Nyxus Twin: stage 0 proof

The idea: before an update reaches the real system, start a throwaway copy of that system, offline, and look whether it still
reaches the desktop. Stage 0 asks one thing only: **does a copy of Nyxus Suxyn reach its desktop with no graphics card, and
what does that cost?** There is no update in it yet, and nothing here ships to anyone.

**Result (2026-12-27, test laptop): yes, in every healthy run.** No stop limit was reached.

| Limit set beforehand | Measured |
|---|---|
| The desktop comes up without a real graphics card | Yes, drawn by the processor (llvmpipe) |
| One try stays under about 15 minutes | Copy 11 to 17 s, start and checks 48 to 53 s, removal 11 to 13 s |
| No more than 4 GB of memory | Highest reading 3.6 GB with a 3 GB machine, 2.3 GB with a 2 GB machine |

Bench: a gaming laptop (i7-12700H, 7.6 GB memory), 6 processor threads given to the test machine, no root, nothing installed.

## The five starts

| Run | Answer | Bar visible in the pictures | Whole run | Highest memory | Processor time |
|---|---|---|---|---|---|
| Desktop, 3 GB | desktop reached | between 30 and 40 s | 51 s | 3446 MB | 213 s |
| Desktop again, 3 GB | desktop reached | between 29 and 32 s | 53 s | 3257 MB | 216 s |
| Desktop, 2 GB | desktop reached | between 24 and 27 s | 48 s | 2269 MB | 214 s |
| Shell file spoiled on purpose, 3 GB | **desktop NOT reached** | never | 79 s | 3590 MB | 110 s |
| Sign-in screen, 3 GB | sign-in screen started | - | 34 s | 2399 MB | 107 s |

- "Highest memory" is everything the run used, file cache included. With 2 GB Nyxus itself warned that memory was tight, so 3 GB is
  the sensible size.
- The first run used an earlier version of the harness (pictures 10 s apart, no answer line); its marks and its picture show the desktop.
- The spoiled run matters most: a test that cannot say no is worth nothing. Nyxus showed its own "The desktop shell stopped" card.
- The compositor lists the bar several seconds before it can be seen, so "the program started" is not "the desktop is there".

## How it works

`tools/twin-proof/twin_proof.py` has four steps: `unpack`, `copy`, `boot`, `clean`.

1. **Copy.** `/usr`, `/etc`, `/opt` and the needed part of `/var/lib` (15 GB) are copied as Btrfs reflinks, which share their blocks
   with the original. Extra space: about 750 MB. `/home` is never copied.
2. **Take secrets out.** What an ordinary user cannot read (password hashes, saved Wi-Fi, SSH host keys, VPN keys) never gets in: 107
   entries. Machine identity, the owner's account, remaining key folders and Bluetooth pairings are removed. The run stops and
   removes the copy if something on the must-not list is left.
3. **Start.** QEMU starts the running kernel with the copy as a **read-only** disk (virtiofs), **no network card**, no USB and no
   clipboard. Everything the test system writes goes to its own memory and is gone afterwards.
4. **Look.** A small checker inside reports how far it got; the harness takes a picture every few seconds.
5. **Clean.** Only a folder with this program's own mark is removed, never through a link.

The answers are "reached", "NOT reached" and "could not test". It never says "safe".

## What this does not show

- **No update was applied.** That is stage 1.
- **One kind of fault was tried** (a spoiled shell file). A shell that starts but looks wrong would still count as reached.
- **Not covered by a machine like this:** the real graphics driver, Wi-Fi, sound hardware, sleep, and the owner's own settings.
- **The start of the computer itself is skipped:** boot menu, start image and disk unlocking are not used, because the kernel is
  started directly. An update that breaks those would not be noticed.
- **Printing failed inside the copy** (`cups`). The cause is the copy: an ordinary user cannot read `/usr/bin/cupsd`.
- Measured on one fast laptop. A computer with 4 GB of memory has no room for it, and a slow processor will take longer.

## Recommendation: go on to stage 1

1. Make the copy with a Btrfs snapshot through a small root helper. Then nothing is unreadable, and printing can be tested too.
2. Run the update inside the copy, then start it. Start the copy once before the update as well: only what is *new* counts.
3. Use the start image the update made, so a missing kernel or a broken start image is caught.
4. Compare pictures as well as the checker's list.
5. Run it only with enough free memory, on mains power, with nobody at the computer; otherwise answer "could not test".

## Run it again

```
twin_proof.py unpack      # QEMU and virtiofsd packages must be in ~/t0233-bench/vm/pkgs
twin_proof.py copy
systemd-run --user --scope -p MemoryMax=4600M -p MemorySwapMax=0 python3 twin_proof.py boot --tag desktop
systemd-run --user --scope -p MemoryMax=4600M -p MemorySwapMax=0 python3 twin_proof.py boot --tag broken --break shell
twin_proof.py clean
```
