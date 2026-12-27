# Font Studio

Choose the fonts of the desktop and how sharply they are drawn, for the screen you actually sit in front of.

- **In Settings:** Personalization, **Fonts & text size**
- **In a terminal:** `nyxus-fonts`

Both do the same thing and write the same files. Neither needs a password.

## The four sharpness presets

| Preset | Made for | What it does | Hinting | Subpixels | Colour filter |
|---|---|---|---|---|---|
| **4K Retina Crisp** (`retina4k`) | 4K monitors and other screens with very small pixels | Letters keep their true shape, in clean black and white | slight | off | not used |
| **32-Inch TV High-Contrast** (`tv32`) | A TV, or a large 1080p screen | Every stroke sits on whole pixels: solid, bright, readable from further away | full | off | not used |
| **Balanced Default** (`balanced`) | An ordinary monitor or laptop | Uses the three colour stripes in every pixel for finer edges | slight | RGB | normal |
| **Smooth Apple-Style** (`smooth`) | People who like the way a Mac draws text | Soft and even; letters are never bent to fit the pixels | none | RGB | light |

The page draws a real sample for each preset on your own computer, once at its real size and once four times
larger. Pick the one that looks best to you: it is your eye that counts, not the name.

It also reads the size of each connected screen and marks the preset that suits it:

- 160 dots per inch or more, or a 4K picture on a normal monitor: **4K Retina Crisp**
- 30 inches or larger with fewer than 110 dots per inch: **32" TV Sharp**
- anything else: **Balanced**

### The words

- **Hinting** pulls letters onto the pixel grid. *Slight* only lines up their height. *Full* also moves the
  strokes, which looks sharp on big pixels and stiff on small ones. *Medium* looks the same as Full while subpixels
  are on, and nearly the same as Slight while they are off.
- **Subpixel antialiasing** uses the red, green and blue stripes inside each pixel as three small pixels. It makes
  edges finer on an ordinary monitor. On a TV, a rotated screen or many OLED panels the stripes are arranged
  differently, and you see coloured edges instead: turn it off there.
- **Colour filter** evens out the colour that subpixels leave at the edges. It does nothing while they are off.

## Tips for a 4K screen

1. Choose **4K Retina Crisp**. Pixels this small need no colour tricks, and slight hinting keeps lines of text even.
2. If text is too small, raise **Text size** before **Scale**. 11 to 13 points is comfortable on a 27-inch 4K monitor.
   Scale does what a DPI setting does elsewhere: 100% is 96 dpi, 125% is 120 dpi. The page shows the number.
3. Set the screen's own scale in Settings, Display to 1.5 or 2. A whole number (2) is always the sharpest, because
   nothing has to be resized.
4. Good fonts here: Inter, Adwaita Sans, Roboto. For code: JetBrains Mono, Adwaita Mono.

## Tips for a 32-inch TV

1. Choose **32" TV Sharp**.
2. On the TV itself, switch the input to **PC** or **Game** mode, set **Sharpness** to 0 (on some brands the neutral
   value is 50), and turn **Overscan** off, also called *Just Scan*, *Screen Fit* or *1:1*. A TV that sharpens or
   resizes the picture spoils text before any font setting can help.
3. If the menu offers it, choose **4:4:4** or **Full** colour for the HDMI input. With 4:2:0, coloured text smears.
4. Use 12 to 14 points: you sit further away than from a monitor.
5. Good fonts here: Inter, Noto Sans, Liberation Sans. Avoid thin weights.

## What follows what

| | Font and size | Sharpness |
|---|---|---|
| The desktop shell (bar, menus, Settings) | at once | after **Restart shell**, on the same page |
| GTK apps | at once | most at once, some when you start them again |
| Qt apps | when you start them again | when you start them again |
| Terminals, browsers and others that ask for a font by name | set in the app itself | when you start them again |

- With **Balanced**, the shell keeps its own crisp-text rule if you have one. With any other preset it follows the
  hinting, but it never uses subpixels: its text fades and slides, and coloured edges shimmer when text moves.
- The **Display** font is used by apps that ask for a display font (`fantasy` or `Nyxus Display`). The clocks on the
  bar and the lock screen have a face of their own and do not change with it.
- Any program can ask for your chosen fonts by role: `Nyxus UI`, `Nyxus Mono` and `Nyxus Display`.

## In a terminal

```sh
nyxus-fonts list                       # installed fonts by job, curated fonts, ready-made pairings
nyxus-fonts status                     # what is in use now, and what suits each screen
nyxus-fonts preview --all --out DIR    # one PNG for each preset; changes nothing
nyxus-fonts apply --preset tv32        # a preset; fonts and size stay as they are
nyxus-fonts apply --ui "Noto Sans" --mono "JetBrains Mono" --display "Inter Display"
nyxus-fonts apply --hinting slight --subpixel none --size 12 --dry-run
nyxus-fonts reset                      # back to the defaults
```

Every command takes `--json`.

| Choice | Values |
|---|---|
| `--preset` | `retina4k`, `tv32`, `balanced`, `smooth` |
| `--ui`, `--mono`, `--display` | an installed font family; `--mono` must be a fixed-width one |
| `--hinting` | `none`, `slight`, `medium`, `full` (or `hintslight`, `hintmedium`, `hintfull`) |
| `--subpixel` | `rgb`, `bgr`, `none` |
| `--lcdfilter` | `default`, `light` |
| `--size` | 8 to 20 points |
| `--scale` | 0.85 to 1.4 |

A flag beats the preset, and whatever you do not name keeps its present value.

`apply` and `reset` change two files and nothing else. Add **`--apps`** to tell GTK and Qt programs as well, which is
what the Settings page does. If you use the command without the page, the page notices and asks which of the two you
want to keep.

**Exit codes:** 0 done, 1 it could not be done, 2 the choice is not valid and nothing was written.

## The files, and how to go back

| File | What it is |
|---|---|
| `~/.config/fontconfig/conf.d/65-nyxus-fonts.conf` | the rules every program reads |
| `~/.config/nyxus/fonts.json` | the same choice, for the Settings page |

- Each font name is checked against the installed fonts, and the finished file is read back as XML before it is saved.
- Both files are swapped in whole. If the second cannot be saved, the first is put back.
- The version before is kept beside each one as `.bak`.
- **Reset to Nyxus defaults** on the page, or `nyxus-fonts reset`, puts both files aside as `.bak`. To undo even that:

  ```sh
  cd ~/.config && mv fontconfig/conf.d/65-nyxus-fonts.conf.bak fontconfig/conf.d/65-nyxus-fonts.conf
  mv nyxus/fonts.json.bak nyxus/fonts.json
  ```

- Your own `~/.config/fontconfig/fonts.conf` is read and never written to. There is one exception, and only on reset:
  a `fonts.conf` that an older version of the Settings page made, with fonts other than the defaults, is put aside as
  `.bak` so that the old choice does not come back.

## Adding fonts

- **Settings, Fonts & text size, Install fonts** takes `.ttf`, `.otf`, `.ttc` and `.otc` files.
- `nyxus-fonts list` shows the curated fonts you do not have yet and the package each one is in. The tool never
  installs anything itself.
- Icon fonts, colour emoji, bitmap fonts and fonts without English letters are left out of the lists, because a
  window set in one of them would be unreadable. They keep working where they are needed.

## If a change does not show

1. Close the program and open it again.
2. Run `nyxus-fonts status`. If another font rule on this computer is stronger than yours, it says which value
   programs get instead.
3. A program may have a font of its own in its settings. That always wins.
