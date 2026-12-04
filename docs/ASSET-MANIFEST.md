# Nyxus Suxyn — Bundled Asset Manifest

Every non-code file this repository ships, where it came from, and what licence
it is under. Written for release item 3 of `RELEASE-CHECKLIST.md`.

**Why this document exists.** `LICENSE` is MIT. MIT is a *software* licence and
says nothing useful about artwork, photographs, audio or fonts, so a repository
that ships 480 image/SVG files, 4 videos and 121 audio files under a bare MIT
file has not actually told anyone what they may do with them. Worse, it quietly
implies the project has the right to relicense all of it — which is only true
for work the project actually made.

**Method.** Assets were classified by evidence, not by assumption:

1. **Generated** — a script *in this repository* produces the file. This is the
   strongest possible provenance: the output is a deterministic function of code
   the project owns, and can be regenerated from scratch at any time.
2. **Authored** — hand-written source (SVG markup, screenshots of this build).
3. **Third-party** — everything else. Anything that could not be traced to (1)
   or (2) is listed as unresolved rather than assumed to be fine.

All 143 bundled raster images were also scanned for embedded EXIF/XMP authorship,
software and copyright tags. **Zero** carry any. That is consistent with
programmatic generation (PIL and numpy write no metadata) but it is *not* proof
of origin on its own, and it is not treated as proof below.

---

## Summary

| Group | Files | Origin | Licence |
|---|---:|---|---|
| `quickshell/audio/` | 15 | Generated — `tools/gen-system-stingers.py` | MIT |
| `sounds/nyxus/stereo/` | 106 | Generated — `sounds/nyxus/compose_nyxus.py` | MIT |
| `quickshell/floor-art/controllers/` | 15 | Generated — `tools/gen-controller-art.py` | MIT |
| `hypr/walls/` | 65 | Generated — `tools/wallgen/` from this build's own shaders | MIT |
| `ghostty/nyxus-material.png` | 1 | Generated — the nine material layers of `gtk-3.0/gtk.css` / `bleed.frag` baked once at 2560x1440 (Ghostty cannot draw gradients) | MIT |
| `tools/house/` | 1 | Authored — hand-written SVG (Neon TV fantasy garden; machine-local, not in the ISO) | MIT |
| `icons/NYXUS-Dark/` | 197 | Authored — hand-written SVG | MIT |
| `icons/NYXUS-Magma/` | 96 | Derived — MAGMA app-icon overlay from NYXUS-Dark SVG using existing Theme tokens | MIT |
| `icons/NYXUS-Aurora/` | 44 | Authored — hand-written hyprcursor SVG plus descriptors | MIT |
| `quickshell/floor-art/*.png` | 19 | Authored — flat platform name plates | MIT, see note |
| `quickshell/floor-art/door-*`, `music-doodle` | 4 | AI image generation | MIT, see note |
| `quickshell/greeter/*.png` | 5 | Authored — project marks | MIT |
| `quickshell/companion-*.png` | 4 | Project artwork, AI-assisted — see *Added 2026-12-04* | MIT, see note |
| `quickshell/st-icons/` | 96 | Authored — house icon set sources (SVG) | MIT |
| `quickshell/textures/cloud-puff.png` | 1 | Generated — tileable cloud sprite for the swirl shader | MIT |
| `boot/plymouth/nyxus-earth/`, `quickshell/greeter/earth.webp` | 99 | Generated — `boot/render-earth-frames.py`, `boot/render-earth-v6.py` from `quickshell/greeter/login-still.png` (NASA Earth texture + the Nyxus wordmark) | MIT + NASA public domain |
| `quickshell/fonts/Michroma-Regular.ttf`, `boot/fonts/Michroma-Regular.ttf` | 2 | Third-party — SIL Open Font License 1.1 | OFL-1.1 — licence text in `boot/fonts/OFL.txt` |
| `quickshell/thumbs/` | 12 | Authored — preview renders of this build's own widget faces (classic, cryo, deck, monolith, orrery, reactor; ice and magma) | MIT |
| `quickshell/textures/ocular-*`, `crystal-well` | 5 | Authored — generated/painted for this build | MIT |
| `docs/assets/`, `docs/from-msi/`, `docs/*.png` | 35 | Authored — screen captures of this build | MIT |
| `installer/calamares/branding/nyxus/*.png` | 2 | Authored — project artwork | MIT |
| `opt/nyxus/swirl-chips/` | 8 | Authored — living-paint sprite sheets for Settings | MIT |
| `quickshell/textures/earth-*`, `moon-*` | 4 | Third-party, public domain | NASA — see *Resolved* |
| `fonts/nyxus/Orbitron.ttf` | 1 | Third-party — SIL Open Font License 1.1 | OFL-1.1 — see *Fonts* |
| `fonts/nyxus/Caveat.ttf` | 1 | Third-party — SIL Open Font License 1.1 | OFL-1.1 — see *Fonts* |
| `fonts/nyxus/PermanentMarker-Regular.ttf` | 1 | Third-party — Apache License 2.0 | Apache-2.0 — see *Fonts* |

The three character fonts are bundled under their own licences. Package-managed
runtime faces are listed in *Runtime dependencies* below.

---

## Generated assets

These are outputs of scripts committed to this repository. Delete them and they
can be rebuilt byte-for-byte. Provenance is therefore not a matter of memory.

| Output | Generator | Notes |
|---|---|---|
| `quickshell/audio/*.wav` (15) | `tools/gen-system-stingers.py` | Additive synthesis in numpy. No samples are used — every waveform is computed. |
| `sounds/nyxus/stereo/*.wav`, `*.oga` (106) | `sounds/nyxus/compose_nyxus.py` | The "ice bell" theme: near-harmonic partials 1, 2.004, 3.012, 4.028, 5.05, 6.09 plus an octave-below hum, synthesised in numpy; `ffmpeg` writes the `.oga` siblings that libcanberra prefers. |
| `quickshell/floor-art/controllers/*.svg` (15) | `tools/gen-controller-art.py` | SVG emitted as text by the script. |
| `hypr/walls/*.png` (65) | `tools/wallgen/` | Renders of **this build's own shaders** — `magma.frag`, `gem_crystal.frag`, `headliner.frag` — pressed onto geometry by `spherepress.py` / `plates.py` and composited by `recipes.py`. The source material is GLSL in this repository. |

## Authored assets

| Asset | Evidence |
|---|---|
| `icons/NYXUS-Dark/` (197 SVG) | Hand-written SVG markup: no Inkscape/Illustrator/sodipodi metadata, no editor cruft, uniform gradient-and-disc house style with `role="img"` and `aria-label` written by hand. 51 of these glyphs are for Nyxus's own applications and exist in no other icon theme. |
| `icons/NYXUS-Magma/` (96 SVG) | TRK-4212 overlay, not a second full icon set: app-launcher SVGs are recoloured from NYXUS-Dark with existing MAGMA Theme tokens, while neutral actions/places/status inherit from NYXUS-Dark/Papirus/Adwaita. |
| `icons/NYXUS-Aurora/` (29 SVG + 13 `meta.hl` + `manifest.hl` + `index.theme`) | The **cursor** theme, not an icon theme — hyprcursor shape sources with their size/hotspot descriptors, including the 12-frame `wait` and 6-frame `progress` animations. Recovered from this machine's installed tree during the 2026-09 audit: `hyprland.conf` names it via `XCURSOR_THEME`, `HYPRCURSOR_THEME` and `hyprctl setcursor`, and both `gtk settings.ini` files set `gtk-cursor-theme-name`, but it shipped in no install path. Because it declares `Inherits=Adwaita`, its absence never raised an error — every cursor silently became a stock Adwaita one. |
| `quickshell/floor-art/*.png` (19) | Flat rounded rectangles carrying a platform's name set in a generic sans face — `GENESIS`, `MAME`, `ATARI 2600`. These are **not** the platform holders' logos; no trademarked mark, wordmark styling or colourway is reproduced. They identify a system nominatively, in the way a file manager labels a folder. |
| `docs/assets/*.jpg`, `*.webm` (30) | Screenshots and screen recordings of this desktop. |
| `docs/from-msi/*.png` (3) | MAGMA screenshots captured on the author's other machine. |
| `docs/ice-vs-magma.png`, `docs/swirl-preview.png` | Screen captures of this build. |
| `quickshell/textures/ocular-*.png`, `crystal-well.png` | Made for this build; `ocular-sdf` is a signed-distance field generated for the mark. |
| `quickshell/greeter/*.png` (5) | The greeter overlay's copies of the project marks — `nyxus-logo-mark`, `nyxus-mark-eyes`, `nyxus-mark-sdf`, `sigil-mark-alien` — plus `login-still.png`, a 1920×1080 capture of this build's own login scene. |
| `opt/nyxus/swirl-chips/` (8 PNG) | Living-paint preview sheets (`chip-*` 1344×560, `strip-*` 700×2556, glacier/magma/rose/violet). `opt/nyxus/nyxus_swirl_preview.py` plays them in Settings; it names `design/render-swirl-chips.sh` as the baker, but that script is not in this repository, so they cannot be classed as generated. No EXIF. First-party swirl, not third-party art. |
| `quickshell/*.png` — `nyxus-logo-mark`, `nyxus-mark-*`, `sigil-*`, `companion-*` | Project artwork and renders. |
| `installer/calamares/branding/nyxus/logo.png`, `welcome.png` | Project artwork. |

All of the above are the project's own work and are covered by `LICENSE` (MIT).

## AI-generated artwork

| Asset | Size | Used by |
|---|---|---|
| `quickshell/floor-art/door-games.jpg` | 832 × 1248 | Floor hub — Games door |
| `quickshell/floor-art/door-movies.jpg` | 832 × 1248 | Floor hub — Movies door |
| `quickshell/floor-art/door-music.jpg` | 832 × 1248 | Floor hub — Music door |
| `quickshell/floor-art/music-doodle.jpg` | 1280 × 720 | Media app backdrop |

These were produced with an image generator for this project — 832 × 1248 is a
standard SDXL portrait resolution, and the content is bespoke to the Floor's
neon-arcade look rather than anything that exists elsewhere.

They are listed separately from hand-authored work because the legal position is
genuinely different, and pretending otherwise would be the sort of quiet
overclaim this document exists to prevent:

- Under current US Copyright Office guidance, **purely machine-generated output
  is not itself copyrightable**. The project can grant permission to use these
  files, which is what MIT does, but it cannot claim an exclusive right it was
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

Used by `quickshell/LockEarth.qml:158,163,219` and `quickshell/LockMoon.qml:204,209`.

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

`docs/FLOOR-LOOK.md` already made the rule explicit — *"copyrighted photos stay
references … we do not ship Cinemarcade / Regal / Cinemark / Pizza Hut art"* —
and the same rule applies to the references themselves.

**Owner: remove them.** Done: 55 files, 25 MB, deleted from the working tree and
kept locally at `~/Pictures/nyxus-floor-refs/`. `docs/FLOOR-LOOK.md` now carries
the numbered list of names, which is the part that was actually the project's
own — the text of that page already described the look in words.

> **They remain in git history.** Removing them from the tip stops the
> repository *presenting* them; it does not purge them from past commits. A
> history rewrite would do that, at the cost of invalidating every existing
> clone and commit hash. Worth doing before the first public clone exists, and
> not worth doing unilaterally — flagged, not performed.

---

## Added 2026-12-04 (licence audit)

These shipped earlier without a line of their own. Where the origin cannot be
proved from files in this tree, that is said plainly.

| Asset | What it is, and what is known |
|---|---|
| `quickshell/companion-back.png`, `-front.png`, `-side.png`, `-threequarter.png` | The Companion alien turnaround (`quickshell/Companion.qml`). The comments in that file say it was drawn as a 2D turnaround and that a 3D model (Meshy-generated `nyxus_alien.glb`) was made from it. The tool that produced the original art is not recorded in this tree, so treat these four as **AI-assisted**: the same legal position as the door art above (MIT is a permission, not a claim of exclusive authorship; the generator's own terms of use apply to the account that made them). They show an original character, no third-party mark. |
| `quickshell/st-icons/*.svg` (96) | The "St" icon set used by menus and Start (`ContextMenu.qml`, `MenuCard.qml`: `st-icons/<name>-sm.svg`). Machine-written SVG (a transform wrapper and numeric stroke widths per file) used as source for the hand-drawn house glyph set (`NyxIcons.js`, `SetIcons.js`, `SetDiscArt.js`). First-party; no third-party icon files are copied (no Papirus or Adwaita content). |
| `quickshell/textures/cloud-puff.png` | 512x512 tileable height and wisp sprite read by `quickshell/shaders/swirl_view.frag`. Made by a small script named in that shader's comment (`mk-puff.py`), which is not in this repository, so it cannot be re-generated from the tree; it contains no third-party imagery. |
| `boot/plymouth/nyxus-earth/` (98 PNG/JPG), `quickshell/greeter/earth.webp` | Boot and login Earth animation frames rendered by `boot/render-earth-frames.py` and `boot/render-earth-v6.py` from `quickshell/greeter/login-still.png`, which carries the NASA Earth texture (public domain, see *Resolved*) plus the Nyxus wordmark. Derived work: first-party plus public domain. |
| `quickshell/textures/moon-color-4k.jpg`, `moon-normal-4k.jpg` | NASA SVS CGI Moon Kit, public domain; source and credit in `quickshell/textures/NOTICE-moon.txt`. |
| `quickshell/fonts/Michroma-Regular.ttf`, `boot/fonts/Michroma-Regular.ttf` | Copyright 2011 The Michroma Project Authors, SIL OFL 1.1 (read from the font's own `name` table, IDs 0/13/14; text in `boot/fonts/OFL.txt`). Byte-identical copies. |

## Checking this document

`scripts/check-assets.py` fails if a bundled asset is not accounted for here, so
a new image cannot be added without a decision being recorded about it.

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

`cava/shaders/` holds ten GLSL files driving the audio visualiser. None of
them originate in this project, and until now none were recorded here. They
are text rather than binary, so `check-assets.py` never covered them; that is
why the gap survived. Nothing here is a defect in the code — it is a
provenance record, which is the thing a public repository actually needs.

### Attributed, MIT — safe to redistribute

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

### Unattributed, from cava upstream

The remaining five carry no licence header of their own. Their filenames are
cava's (`karlstav/cava`, MIT), and the Arch `cava` package ships no shaders
at all, so these came from the upstream source tree rather than from a
package:

`bar_spectrum.frag`, `northern_lights.frag`, `pass_through.vert`,
`spectrogram.frag`, `winamp_line_style_spectrum.frag`

A sixth shader that came with them, `eye_of_phi.frag`, said at line 3
"this shader was stolen from shadertoy user ChunderFPV". Shadertoy's default
terms are CC BY-NC-SA, which is not compatible with this repository's licence,
so the file was removed from the tree on 2026-12-04 (nothing referenced it).
The five above are ordinary cava shaders under that project's MIT licence.
