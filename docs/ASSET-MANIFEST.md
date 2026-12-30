# Nyxus Suxyn — Bundled Asset Manifest

Every non-code file this repository ships, where it came from, and what licence
it is under.

**Why this document exists.** `LICENSE` is the GNU General Public License,
version 3 or later (`GPL-3.0-or-later`; it was MIT until 2026-12-20, and copies
released before then keep the terms they were released under). A *software*
licence says little that is useful about artwork, photographs, audio or fonts,
so a repository that holds 914 image/SVG files, 9 videos and 106 audio files
(counted 2026-12-23, `archive/` included, alias links left out) under a bare
licence file has not actually told anyone what they may do with them. Worse, it quietly
implies the project has the right to relicense all of it — which is only true
for work the project actually made.

**Method.** Assets were classified by evidence, not by assumption:

1. **Generated** — a script *in this repository* produces the file. This is the
   strongest possible provenance: the output is a deterministic function of code
   the project owns, and can be regenerated from scratch at any time.
2. **Authored** — hand-written source (SVG markup, screenshots of this build).
3. **Third-party** — everything else. Anything that could not be traced to (1)
   or (2) is listed as unresolved rather than assumed to be fine.

All 286 raster images were also scanned, last on 2026-12-22, for embedded
authorship, software and copyright tags. **Two** carry one:
`quickshell/textures/moon-color-4k.jpg` names Adobe Photoshop and NASA's own file
(`lroc_color_16bit_srgb_8k`), which agrees with `NOTICE-moon.txt` beside it, and
`docs/from-msi/layer-magma.png` names the screen-capture program that took it.
Seven wallpapers hold their dates and nothing else. No tags on the rest is
consistent with programmatic generation (PIL and numpy write no metadata) but it
is *not* proof of origin on its own, and it is not treated as proof below.

---

## Summary

| Group | Files | Origin | Licence |
|---|---:|---|---|
| `sounds/nyxus/stereo/` | 106 | Generated — `sounds/nyxus/compose_nyxus.py` | GPL-3.0-or-later |
| `hypr/walls/` | 36 | Generated — 21 by `tools/wallgen/` from this build's own shaders (5 of the wallpaper set, 16 system art: sign-in wall, boot art still, greeter layer halves, helper tiles); 15 are the 4K family (12 at 3840x2400, 3 companions at 1920x1200) — see *The 4K wallpapers*. 17 of the 36 are the wallpaper set (`quickshell/wallpaper-set.list`) | GPL-3.0-or-later |
| `archive/wallpapers-1219/` | 44 | Generated, same origin — in `hypr/walls/` until 2026-12-19 (T-0052); archived, not shipped in the picker; `RESTORE.md` beside them | GPL-3.0-or-later |
| `archive/screensavers-1224/` | 3 | Authored — pictures of three screensavers of this build, drawn by their own shaders; in `docs/assets/` until 2026-12-24 (T-0199); archived with the shaders, not shown; `RESTORE.md` beside them | GPL-3.0-or-later |
| `ghostty/nyxus-material-black.png` | 1 | Generated — made for this project after the older picture below, on a pitch black ground and without its teal, 2560x1440 (Ghostty cannot draw gradients) | GPL-3.0-or-later |
| `archive/terminal-1224/` | 1 | Generated — `nyxus-material.png`: the nine material layers of `gtk-3.0/gtk.css` / `bleed.frag` baked once at 2560x1440; in `ghostty/` until 2026-12-24 (T-0210); archived, not shipped; `RESTORE.md` beside it | GPL-3.0-or-later |
| `tools/house/` | 1 | Authored — hand-written SVG (Neon TV fantasy garden; machine-local, not in the ISO) | GPL-3.0-or-later |
| `icons/NYXUS-Dark/` | 198 | Authored — hand-written SVG | GPL-3.0-or-later |
| `icons/NYXUS-Magma/` | 96 | Derived — MAGMA app-icon overlay from NYXUS-Dark SVG using existing Theme tokens | GPL-3.0-or-later |
| `icons/NYXUS-Aurora/` | 116 | Authored — 44 files of hand-written hyprcursor SVG plus descriptors, and the same cursors in the older XCursor format (`cursors/`: 13 files and 59 links) | GPL-3.0-or-later |
| `icons/nyxus-4k/` | 384 | Authored — hand-written SVG: the Nyxus 4K icon theme (151 colour icons, 72 symbolic twins, 161 alias links; `docs/ICONS-4K.md`) | GPL-3.0-or-later |
| `quickshell/greeter/*.png` | 8 | Authored — project marks, the NYXUS wordmark and tagline, and two stills of the login scene | GPL-3.0-or-later |
| `quickshell/*.png` | 5 | Authored — project marks and renders | GPL-3.0-or-later |
| `archive/alien-1224/` | 6 | Authored — two fields of the old mark and the four `companion-*` pictures, in `quickshell/` until 2026-12-24 (T-0207); archived, not shipped; `RESTORE.md` beside them. The four are not settled: see *Authored assets* | GPL-3.0-or-later |
| `quickshell/art-plate.svg` | 1 | Authored — the app plate of the Nyxus 4K theme on its own: the tile under the pictures Settings draws (T-0184) | GPL-3.0-or-later |
| `quickshell/textures/ocular-tile-*`, `crystal-well` | 3 | Authored — generated/painted for this build | GPL-3.0-or-later |
| `docs/assets/`, `docs/from-msi/` | 102 | Authored — pictures and recordings of this build (the web page's 53 pictures, 20 clips, five films with their stills, and share picture, taken in a sealed demo session; the craft pages' 14 pictures; 3 MAGMA captures from the author's other machine) | GPL-3.0-or-later |
| `docs/assets/shot-science-*.jpg` | 5 | Authored — five close-up captures for the front page's "Real science" section (`earth`, `glass`, `media`, `moon`, `stars`), taken in a sealed demo session (2026-12-30) | LicenseRef-Nyxus-Artwork, all rights reserved |
| `installer/calamares/branding/nyxus/*.png` | 2 | Authored — project artwork | GPL-3.0-or-later |
| `quickshell/textures/earth-*`, `moon-*` | 6 | Third-party, public domain | NASA — see *Resolved* |
| `fonts/nyxus/Orbitron.ttf` | 1 | Third-party — SIL Open Font License 1.1 | OFL-1.1 — see *Fonts* |
| `docs/fonts/*.woff2` | 3 | Third-party — SIL Open Font License 1.1; the fonts of the web page, cut down to the characters it uses; the licence texts are beside them | OFL-1.1 — see `ASSET-LICENCES.md`, section B |
| `docs/live/earth*.webp` | 4 | Third-party — NASA Blue Marble and Black Marble (public domain) and a cloud composite from NASA GIBS (GOES of NOAA/NASA, Himawari of the Japan Meteorological Agency; free to use, source named), for the web page's Earth | NASA — see `ASSET-LICENCES.md`, section B |
| `docs/live/*` (the rest) | 12 | Generated — own pictures of the running system for the touchable desktop of the web page | GPL-3.0-or-later |
| `docs/built/layers.jpg` | 1 | Generated — own picture of the glass and its layers, for the page "How it's built" | GPL-3.0-or-later |
| `docs/built/clip-msi-crash.{jpg,mp4}` | 2 | Authored — a real-speed screen recording and still of desktop shell crash recovery on a real laptop (2026-12-28), for the page "How it's built" | LicenseRef-Nyxus-Artwork, all rights reserved |
| `docs/built/msi-benchmark.jpg` | 1 | Authored — a still from the maintainer's own screen recording of the benchmark on a real MSI laptop (2026-12-28), for the page "How it's built" | LicenseRef-Nyxus-Artwork, all rights reserved |
| `docs/built/test-*.jpg` | 5 | Authored — five details from the last picture of the same recording, for the page "How it's built" | LicenseRef-Nyxus-Artwork, all rights reserved |
| `docs/news/*.jpg` | 3 | Authored — three stills from the film of the show page (the terminal, a wallpaper, the equalizer), taken in a sealed demo session | GPL-3.0-or-later |
| `docs/history/show-page-2026-12/assets/*` | 1 | Generated — an earlier clip of the web page (Clock's slider), a recording of this build in a demo session; put aside with a note and a restore script | GPL-3.0-or-later |
| `fonts/nyxus/Caveat.ttf` | 1 | Third-party — SIL Open Font License 1.1 | OFL-1.1 — see *Fonts* |
| `fonts/nyxus/PermanentMarker-Regular.ttf` | 1 | Third-party — Apache License 2.0 | Apache-2.0 — see *Fonts* |
| `boot/plymouth/nyxus-earth/` | 98 | Generated — `boot/render-earth-v6.py`; proven by running it again — see *Traced on 2026-12-19* | GPL-3.0-or-later |
| `quickshell/greeter/earth.webp` | 1 | Generated — the same script with `--greeter` | GPL-3.0-or-later |
| `boot/fonts/Michroma-Regular.ttf`, `quickshell/fonts/Michroma-Regular.ttf` | 2 | Third-party — SIL Open Font License 1.1; one file, two copies; `OFL.txt` beside each | OFL-1.1 — see *Traced on 2026-12-19* |
| `archive/icons-unused-1219/share-icons/nyxus-editor.svg` | 1 | Authored — a byte-for-byte copy of `icons/NYXUS-Dark/scalable/apps/accessories-text-editor.svg`; used by nothing, archived | GPL-3.0-or-later |
| **Unresolved** (7 rules) | 103 | **Not traced** — 5 files in use, 98 used by nothing — see *Unresolved* | **unknown** |

The three character fonts and Michroma are bundled under their own licences. Package-managed
runtime faces are listed in *Runtime dependencies* below.

Two groups that used to be in this table left the tree on 2026-12-18 (T-0017): the 15 sounds of
`quickshell/audio/` (their generator, `tools/gen-system-stingers.py`, is still here) and the 12
preview pictures of `quickshell/thumbs/`. `scripts/check-assets.py` still has a rule for the second.

Shader sources and compiled programs are not in this table. Where they come from is in
[`ASSET-LICENCES.md`](ASSET-LICENCES.md): shaders in section G, the pinned Hyprland build and the
licence of each package in section J. The cava shaders are also described at the end of this page.

---

## Generated assets

These are outputs of scripts committed to this repository. Delete them and they
can be rebuilt byte-for-byte. Provenance is therefore not a matter of memory.

| Output | Generator | Notes |
|---|---|---|
| `sounds/nyxus/stereo/*.wav`, `*.oga` (106) | `sounds/nyxus/compose_nyxus.py` | The "ice bell" theme: near-harmonic partials 1, 2.004, 3.012, 4.028, 5.05, 6.09 plus an octave-below hum, synthesised in numpy; `ffmpeg` writes the `.oga` siblings that libcanberra prefers. |
| `hypr/walls/suxyn-*.png` and the other non-4K-family files (21), `archive/wallpapers-1219/*.png` (44) | `tools/wallgen/` | Renders of **this build's own shaders** — `magma.frag`, `gem_crystal.frag`, `headliner.frag` — pressed onto geometry by `spherepress.py` / `plates.py` and composited by `recipes.py`. The source material is GLSL in this repository. |

### The 4K wallpapers (15 files)

These are generated too, but **their scene harnesses are not committed to this repository**, so unlike the table
above they cannot be rebuilt from the tree alone. The harnesses are kept by the owner outside it. What is recorded
here is what the build notes written with them say: every scene is procedural code (GLSL and Python) rendered off
screen in a sealed, offline session, with star fields from this build's own `headliner.frag`; nothing was
downloaded, and no photograph or stock art was used.

| Files in `hypr/walls/` | Family | Made under |
|---|---|---|
| `nyxus-signature-4k.png`, `nyxus-signature-1920x1200.png`, `nyxus-twin-moons-4k.png`, `nyxus-velvet-nebula-4k.png`, `nyxus-horizon-crescent-4k.png` | Signature (eclipse ring, twin moons, velvet nebula, horizon crescent) | T-0053 |
| `nyxus-pillars-4k.png`, `nyxus-pillars-1920x1200.png`, `nyxus-black-hole-4k.png`, `nyxus-spiral-galaxy-4k.png`, `nyxus-supernova-veil-4k.png` | Pillars (pillars of creation, black hole horizon, spiral galaxy, supernova veil) | TK-0282 |
| `nyxus-cosmos-v2-4k.png`, `nyxus-cosmos-v2-1920x1200.png`, `nyxus-banded-giant-4k.png`, `nyxus-glass-bridge-4k.png`, `nyxus-ringed-eclipse-4k.png` | Cosmos v2 (meteor shower, banded giant close-up, infinite glass bridge, ringed eclipse) | TK-0305 |

### Recoloured for the 2.0 look (T-0190, 2026-12-24)

Owner decision: the pictures that ship take the colours of the 2.0 look — black first, then the dark
wine (112,24,72) and the glass's faint plum, red level with or ahead of blue, no violet. 28 of the 36
files in `hypr/walls/` were recoloured from their own pixels by `tools/recolour-walls.py` (one table of
fixed values for each picture, no randomness, a fixed dither): violet, lilac and magenta-blue went to
wine and plum and were held darker; teal and blue went to wine where they were a large area and to
neutral white or grey where they were a rim, a band or ice; white stars, pale rims and warm light
(orange, gold, copper) were kept. Names, sizes and the PNG format are unchanged, and a layered picture's
three files (`NAME`, `NAME-bg`, `NAME-fg`) got the same values. Origin and licence are unchanged: each
file is still this build's own generated picture, now passed through this build's own script.

The 8 left as they were: `nyxus-black-hole-4k`, `nyxus-pillars-4k`, `nyxus-pillars-1920x1200`,
`nyxus-spiral-galaxy-4k`, `nyxus-supernova-veil-4k` (white and grey on black) and `suxyn-magma-world`
with its `-bg` and `-fg` (the Magma look, red and orange). The originals of the 28 are not stored a
second time: git holds them in commit `0d1ee307`, and `archive/wallpapers-violet-1224/RESTORE.md` says
how to put them back. `tests/test_t0190_no_violet.py` holds the result (no shipped picture is more than
1% violet).

## Authored assets

| Asset | Evidence |
|---|---|
| `icons/NYXUS-Dark/` (198 SVG) | Hand-written SVG markup: no Inkscape/Illustrator/sodipodi metadata, no editor cruft, uniform gradient-and-disc house style with `role="img"` and `aria-label` written by hand. 51 of these glyphs are for Nyxus's own applications and exist in no other icon theme. |
| `icons/NYXUS-Magma/` (96 SVG) | TRK-4212 overlay, not a second full icon set: app-launcher SVGs are recoloured from NYXUS-Dark with existing MAGMA Theme tokens, while neutral actions/places/status inherit from NYXUS-Dark/Papirus/Adwaita. |
| `icons/NYXUS-Aurora/` (29 SVG + 13 `meta.hl` + `manifest.hl` + `index.theme`; and `cursors/`) | The **cursor** theme, not an icon theme — hyprcursor shape sources with their size/hotspot descriptors, including the 12-frame `wait` and 6-frame `progress` animations. Recovered from this machine's installed tree during the 2026-09 audit: `hyprland.conf` names it via `XCURSOR_THEME`, `HYPRCURSOR_THEME` and `hyprctl setcursor`, and both `gtk settings.ini` files set `gtk-cursor-theme-name`, but it shipped in no install path. Because it declares `Inherits=Adwaita`, its absence never raised an error — every cursor silently became a stock Adwaita one. `cursors/` holds the same set for programs that read only XCursor files; it was added on 2026-12-02, and the tool that wrote it is not recorded. |
| `icons/nyxus-4k/` (223 SVG, 161 alias links, `index.theme`) | The Nyxus 4K icon theme (T-0094, 2026-12-22). Every glyph was drawn for it: the markup is paths and gradients only, with no editor metadata, bitmap, text or link, which `tests/test_nyxus_4k_icons.py` holds. One mark in it is not this project's: `bluetooth-active`, `bluetooth-disabled` and their two symbolic twins draw the Bluetooth rune, a trademark of Bluetooth SIG, Inc., as the usual sign for that function (owner's call, 2026-12-22). The outline is this theme's own geometry, not a traced or copied file. `docs/ICONS-4K.md` describes the set. |
| `docs/assets/shot-*.jpg` (52), `clip-*.mp4` (19), `film-*` (6), `social-cover.png` (1) | The show page's pictures and clips and its share picture: screenshots and screen recordings of this desktop, taken in a sealed demo session by `docs/dev/take-pictures.py` (T-0221, 2026-12-24; the sign-in, the lock screen, the curtain and the start-up clip are from T-0048, 2026-12-19). |
| `docs/readme/moving-settings.webp` (1) | The moving picture at the top of README.md: made from the Settings clip in `docs/assets/`, a recording of this desktop in the same sealed demo session (T-0174, 2026-12-24). |
| `docs/assets/craft-wall-*.jpg` (12) | Small copies (960x600) of the twelve 3840x2400 wallpapers in `hypr/walls/`, for the gallery in `docs/craft/living-sky-and-4k.html` (T-0113, 2026-12-22). Their origin is that of the wallpapers: see *The 4K wallpapers*. |
| `docs/assets/craft-black-glass.jpg`, `craft-star-zoom.png` (2) | The other pictures of the four craft pages: this build's own desktop sky and glass (T-0113, 2026-12-22). |
| `docs/from-msi/*.png` (3) | MAGMA screenshots captured on the author's other machine. |
| `quickshell/textures/ocular-tile-*.png`, `crystal-well.png`, `archive/alien-1224/ocular-*.png` (2) | Made for this build; the `-sdf` files are signed-distance fields, of a rounded tile and (archived) of the old mark. |
| `quickshell/greeter/*.png` (8) | The project marks — `nyxus-logo-mark`, `nyxus-mark-eyes`, `nyxus-mark-sdf`, `sigil-mark-alien` —, `nyxus-wordmark` and `nyxus-tagline`, which `boot/render-earth-v6.py --greeter` writes from the Michroma font, and two captures of this build's own login scene: `login-still.png` (1920×1080) and `stars-earth-still.png` (1920×1200). |
| `quickshell/*.png` (5) — `sigil-mark`, `sigil-mark.moon-was`, `sigil-moon`, `lock-still`, `star-glow` | Project artwork and renders. |
| `archive/alien-1224/companion-*.png` (4) | Project artwork, not shipped. **Not settled:** the four pictures are one character drawn from four sides, and what the original was drawn with is not recorded (`ASSET-LICENCES.md`, section A). |
| `quickshell/art-plate.svg` | The three tile parts of `icons/nyxus-4k/scalable/apps/nyxus-settings.svg` (shadow, glass, rim) and their gradients, copied part for part with no glyph on them (T-0184, 2026-12-24; the theme's new tile since T-0185). `tests/test_t0184_settings_family.py` holds the file to that icon. Paths and gradients only. |
| `installer/calamares/branding/nyxus/logo.png`, `welcome.png` | Project artwork. |

Apart from the four `companion-*` pictures, all of the above are the project's own work and are covered by `LICENSE` (GPL-3.0-or-later).

## Artwork made with an image generator

None is in the tree any more. The four Floor pictures that were listed here (three Floor hub doors and
`music-doodle.jpg`) left with the rest of `quickshell/floor-art/` in T-0041 (2026-12-18); they are kept in
the owner's archive `archive-clean3-20261218`. The note below records how they were made.

These were produced with an image generator for this project — 832 × 1248 is a
standard SDXL portrait resolution, and the content is bespoke to the Floor's
neon-arcade look rather than anything that exists elsewhere.

They are listed separately from hand-authored work because the legal position is
genuinely different, and pretending otherwise would be the sort of quiet
overclaim this document exists to prevent:

- Under current US Copyright Office guidance, **purely machine-generated output
  is not itself copyrightable**. The project can grant permission to use these
  files, which is what the licence does, but it cannot claim an exclusive right it was
  never granted in the first place.
- They contain no recognisable third-party character, logo or trademark. The
  maze motif on the Games door is a generic stylised grid, not a reproduction of
  any particular game's artwork.

Shipping them is fine. Claiming they are hand-drawn would not be.

---

## Runtime dependencies — referenced, not bundled

These are named by configuration and resolved from the user's system at runtime.
Nothing here is redistributed by this repository, so their licences bind the
packages, not this project. They must nevertheless be *installed*, which is why
they appear in `iso-builder/packages.x86_64`.

| Name | Referenced by | Relationship |
|---|---|---|
| JetBrainsMono Nerd Font | `quickshell/Theme.qml`, `ghostty/config` | Font package. Not bundled. |
| Inter / Inter Display | `quickshell/Theme.qml` | Font package. Not bundled. |
| Adwaita Sans / Adwaita Mono | `gtk-3.0/settings.ini`, `gtk-4.0/settings.ini` | Font package. Not bundled. |
| Papirus-Dark, Adwaita, hicolor | `icons/NYXUS-Dark/index.theme`, `icons/NYXUS-Magma/index.theme`, `icons/NYXUS-Aurora/index.theme` → `Inherits=` | Icon- and cursor-theme **inheritance** is a runtime lookup chain. No Papirus or Adwaita file is copied into this repository; the themes merely fall back to them for glyphs they do not define. |

---

## Resolved

Both open questions were settled by the owner on **2026-09-16**.

### 1. Planet and moon textures (4 files) ✅ public domain

```
quickshell/textures/earth-day.jpg     4096 × 2048   equirectangular
quickshell/textures/earth-night.jpg   4096 × 2048   equirectangular
quickshell/textures/moon-color.jpg    2048 × 1024   equirectangular
quickshell/textures/moon-height.jpg   2048 × 1024   equirectangular, greyscale
```

`quickshell/LockEarth.qml` loads the two Earth files. `quickshell/LockMoon.qml` loads two newer
files instead, so the two Moon files above are kept but not loaded:

```
quickshell/textures/moon-color-4k.jpg    4096 × 2048   NASA "CGI Moon Kit"
quickshell/textures/moon-normal-4k.jpg   4096 × 2048   made from the same kit's elevation map
```

`NOTICE-earth.txt` and `NOTICE-moon.txt`, in the same folder, name the sources and give the credit.

The question was whether these came from **NASA Visible Earth / Blue Marble**
(US Government work, public domain, attribution customary but not required) or
from **Solar System Scope** (**CC BY 4.0**, attribution *required*). The two are
visually indistinguishable once resized, the files carry no metadata, and no
generator in this repository produces them — so it could only be answered by the
person who downloaded them.

**Owner: public domain — NASA.** No credit line is legally required and none is
added to the UI. They are recorded here as third-party public-domain work rather
than as Nyxus-authored, because that distinction is the honest one and because
the next person to ask deserves a written answer instead of another
investigation.

### 2. Design reference images (55 files) ✅ removed

`docs/floor-refs/01-arcade-aisle-squiggle-ceiling.png` … `41-neon-bust.jpg`,
plus 14 saved under generated `image-<uuid>` names.

Mood-board references for the Floor/Arcade hub: retro mall interiors, arcade
ceilings, neon, carpet patterns. Typical dimensions were 499 × 375 and 415 × 739
— web thumbnail sizes, not capture or render sizes — with no metadata. They were
almost certainly photographs collected from the internet while designing the
Floor. Nothing shipped them and no code referenced them, but a public repository
redistributes them all the same, and photographs are somebody's copyright.

The Floor look notes (`docs/FLOOR-LOOK.md`, archived in T-0041) already made the rule explicit — *"copyrighted photos stay
references … we do not ship Cinemarcade / Regal / Cinemark / Pizza Hut art"* —
and the same rule applies to the references themselves.

**Owner: remove them.** Done: 55 files, 25 MB, deleted from the working tree and
kept locally at `~/Pictures/nyxus-floor-refs/`. `docs/FLOOR-LOOK.md` (archived in T-0041) carried
the numbered list of names, which is the part that was actually the project's
own — the text of that page already described the look in words.

> **They remain in git history.** Removing them from the tip stops the
> repository *presenting* them; it does not purge them from past commits. A
> history rewrite would do that, at the cost of invalidating every existing
> clone and commit hash. Worth doing before the first public clone exists, and
> not worth doing unilaterally — flagged, not performed.

---

## Traced on 2026-12-19

The gate at the end of this page was not run by anything for a while, and 204 files arrived that no
rule covered. The owner was asked where they came from, was not sure,
and wanted to keep only the current ones. So each file was traced instead of
assumed: the commit that added it, any script that writes it, its embedded metadata, and a comparison
with the open icon and font sets installed on the build machine (70,187 SVG files and 2,567 font files,
by sha256 and by exact path data). A row below says only what that trace proved.

### Proven

| Asset | Proof |
|---|---|
| `boot/plymouth/nyxus-earth/` (98: `bg.png`, `strips/s000…s089.png`, `rim.png`, `wordmark.png`, `tagline.png`, `dot.png`, `star-px.png`, `meteor.png`, `grub-splash.jpg`) and `quickshell/greeter/earth.webp` | **Generated** by `boot/render-earth-v6.py`. The script was run again outside the repository on inputs taken out of git, and all 98 theme images and `earth.webp` came out **byte-identical** to the tracked files (numpy 2.5.5, Pillow 13.0.0, OpenCV 5.1.0). Its inputs: `quickshell/greeter/login-still.png` (the Earth band; a capture of this build's login scene, which shows the NASA texture of *Resolved* 1), the Michroma font below (the wordmark and tagline), and nothing else — `bg`, `rim`, `dot`, `star-px` and `meteor` are computed. `grub-splash.jpg` is written by the script and opened by nothing in the tree today. |
| `boot/fonts/Michroma-Regular.ttf`, `quickshell/fonts/Michroma-Regular.ttf` | **Third-party, SIL OFL 1.1.** The two files are identical (sha256 `b6230116…098f87`). Read from the font's own `name` table: ID 0 "Copyright 2011 The Michroma Project Authors (https://github.com/googlefonts/Michroma-font)", ID 13 "This Font Software is licensed under the SIL Open Font License, Version 1.1. This license is available with a FAQ at: https://scripts.sil.org/OFL", ID 7 "Michroma is a trademark of Vernon Adams." The licence text is tracked beside each copy (`boot/fonts/OFL.txt`, `quickshell/fonts/OFL.txt`); it names no Reserved Font Name. The file is not modified. Not checked: that it is byte-identical to the upstream release (no download was made). |
| `archive/icons-unused-1219/share-icons/nyxus-editor.svg` | A byte-for-byte copy (sha256 `1acbace0…`) of `icons/NYXUS-Dark/scalable/apps/accessories-text-editor.svg`, which *Authored assets* covers. |

`archive/wallpapers-1219/` needed no trace: these are files this page already covered, moved with
`git mv` on 2026-12-19, and their rules now follow them.

## Unresolved

**103 files whose origin nobody has shown.** No script in any commit writes them, no commit message
says how they were made, they carry no metadata, and no installed open set holds the same bytes or the
same path data. That is not proof that they are the project's own work, and it is not proof that they
are not: a redrawn or rescaled copy of an open icon would pass an exact comparison. They are listed
as `UNRESOLVED` in `scripts/check-assets.py`; the gate passes, counts them in its last line, and they
**still have to be settled**: replace the file with one made by a script in this tree, or keep it out
of the published tree.

### In use (5 files)

| File | Used by | What is known |
|---|---|---|
| `quickshell/textures/cloud-puff.png` | `quickshell/Swirl.qml` (the paint's cloud layer) | 512 × 512 RGB. `quickshell/shaders/swirl_view.frag` says `tools/mk-puff.py` made it; that script is in no commit. First seen 2026-11-30. Looks like computed noise. |
| `quickshell/textures/matte-grain.png` | `quickshell/MatteWell.qml` | 128 × 128 RGBA. First seen 2026-12-07. No generator in any commit. Looks like computed noise. |
| `quickshell/textures/mbwear-noise.png`, and its copy `quickshell/greeter/greetbleed/textures/mbwear-noise.png` | `quickshell/MbPool.qml`; the login screen's kit | 256 × 256 greyscale; `quickshell/shaders/mbwear.frag` calls it "the pre-baked fractal noise". First seen 2026-12-11. No generator in any commit. |
| One icon in `personal/icons/` | `personal/install.sh` (the owner's own overlay, not on the image) | A former member of the icon theme this page lists as authored on its style. |

The three textures are the cheap ones to settle: each is a small noise field, and a short script in
`tools/` that writes an equivalent one would make them *Generated*.

### Used by nothing (98 files)

| File | Where it is now | What is known |
|---|---|---|
| The 96 Settings disc drawings (`st-icons`) | `archive/icons-unused-1219/st-icons/` | Machine-written SVG, first seen 2026-11-28. The program that wrote them (`work/icons/` on the build machine) is in no commit. Settings has drawn every disc from `quickshell/SetDiscArt.js` since 2026-11-28 and opens none of these files; 63 of them are still the drawing `SetDiscArt.js` carries. |
| The Mail app's icon | `archive/icons-unused-1219/share-icons/nyxus-mail.svg` | Added 2026-12-04 ("Mail icon in the house icon style"). Nothing installs it. |
| Its second colouring in `personal/icons/` | in place (the owner's overlay folder) | A recolour of the icon above. `personal/install.sh` copies only the dark one. |

The archived ones were moved with `git mv` and can be put back (`archive/icons-unused-1219/RESTORE.md`).

---

## Checking this document

`scripts/check-assets.py` fails if a bundled asset is not accounted for here, so
a new image cannot be added without a decision being recorded about it.
`scripts/check-all.sh` runs it on every check (since T-0050; before that nothing
ran it, which is how 281 files came to be uncovered).

## Fonts — the three character faces

`quickshell/Theme.qml` describes these as "the build's accent voices" and says
they "ship in the profile at `usr/share/fonts/nyxus/`". Until the 2026-09 audit
that sentence was false: **no font file was tracked anywhere in this
repository**, and the ISO package list covers JetBrains Mono, FiraCode, Inter,
Noto and Font Awesome but none of these three. Because `Theme.qml` resolves
every family through `fam([...])` fallback chains, the absence never raised an
error — the wordmark simply stopped being a wordmark and fell through to Inter
Display. That is the same silent-substitution failure as the icon theme, the
cursor theme and the sound theme, in a fourth place.

No Arch package provides any of the three, and `pacman -Qo` reports no owner
for the installed copies, so they cannot be pulled in as dependencies. They are
vendored here instead.

**Licences were read out of each font's own `name` table (IDs 0, 13 and 14),
not inferred from the filename.** Verbatim:

| File | Copyright (name ID 0) | Licence (name ID 13) | URL (name ID 14) |
|---|---|---|---|
| `Orbitron.ttf` | Copyright 2018 The Orbitron Project Authors (`https://github.com/theleagueof/orbitron`), with Reserved Font Name | SIL Open Font License, Version 1.1 | `http://scripts.sil.org/OFL` |
| `Caveat.ttf` | Copyright 2014 The Caveat Project Authors (`https://github.com/googlefonts/caveat`) | SIL Open Font License, Version 1.1 | `http://scripts.sil.org/OFL` |
| `PermanentMarker-Regular.ttf` | Copyright (c) 2010 by Font Diner, Inc. All rights reserved. | Apache License, Version 2.0 | `http://www.apache.org/licenses/LICENSE-2.0` |

Both licences permit redistribution as part of a larger work. Orbitron carries a
**Reserved Font Name**, which prohibits shipping a *modified* version under the
name "Orbitron"; the files here are byte-identical to the installed copies and
are not modified, so the reservation is satisfied by leaving them alone. If a
future change needs to subset or restyle Orbitron, it must be renamed first.

## Cava shaders — third-party GLSL

`cava/shaders/` holds nine GLSL files driving the audio visualiser. None of
them originate in this project: they are the files of cava's own release 1.0.0
(`karlstav/cava`, folder `output/shaders/`), and each one is byte-identical to
it (checked 2026-12-21). cava is MIT, (c) 2015 Karl Stavestrand, and its notice
is in `LICENSE`. They are text rather than binary, so `check-assets.py` does not
cover them; this section is their record.

### With an author of their own, MIT

Four files carry machine-readable SPDX headers naming their author:

| File | Licence | Author |
|---|---|---|
| `orion_circle.frag` | MIT | rezky_nightky |
| `orion_circle_rotate.frag` | MIT | rezky_nightky |
| `orion_saturn_core.frag` | MIT | rezky_nightky |
| `orion_saturn_subring.frag` | MIT | rezky_nightky |

The author's contact address appears in those headers because SPDX
attribution is how MIT credit is expressed. It belongs to the shader's
author, not to anyone on this project, and must stay.

### Without a header, MIT through cava

The remaining five carry no licence header of their own, so cava's licence is
the one that applies:

`bar_spectrum.frag`, `northern_lights.frag`, `pass_through.vert`,
`spectrogram.frag`, `winamp_line_style_spectrum.frag`

A sixth, `eye_of_phi.frag`, was in this folder until 2026-12-20 (T-0060). Its
line 3 says:

    // this shader was stolen from shadertoy user ChunderFPV

That comment is upstream's, not this project's: the file is byte-identical to
the one in cava 1.0.0. Shadertoy's default terms are CC BY-NC-SA, which is not
compatible with unrestricted redistribution, and the file carries no other
grant. So it no longer ships: it is kept, unchanged, in
`archive/hold-licences/cava-shaders/` (a folder the image build and the
packages do not read), with a note beside it on how to bring it back if its
author's terms are ever confirmed. The sentence is recorded here rather than
quietly dropped, because dropping it would not change where the shader came
from — it would only make the question harder to ask later.
