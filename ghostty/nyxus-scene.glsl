// NYXUS terminal scene (T-0317): a collage in ASCII characters behind the text of the terminal.
//   a ringed planet with a storm on it and the shadow of its ring
//   stars, and three shooting stars that take turns
//   a faint swirl after the Nyxus swirl of the sign-in card
// The planet, ring, swirl and stars hold still (the owner, 2026-12-28); only the shooting stars move. MOTION 1.0
// below sets the planet spinning, the ring turning and the stars drifting again.
// Colours: the ramp of that swirl, wine -> crimson -> coral -> peach -> cream, on the black of the terminal.
//
// THE TEXT ALWAYS WINS. The scene is a picture laid over what the terminal has drawn: it is not text, so it is never
// selected, copied, searched or kept in the scrollback. A character of the scene is drawn only where the terminal has
// no character of its own; beside one, and in the line above and below one, it is left out or faint. So a line of
// output (the cpu / mem / up line of the header, a prompt, a table) stands on clear black, and the scene shows in the
// empty parts of the window, as if the text lay on it.
//
// WHAT IT COSTS. Ghostty draws a custom shader again and again only for the surface that has the keyboard
// (`custom-shader-animation = true`): a window without it rests (measured: 0.2 % of one core, against 11 % with it).
// A dark screen alone does not stop it while the terminal still has the keyboard (PRP-0559). nyxus-scene-still.glsl is
// the same picture without the shooting stars: nothing in it depends on the time, so with
// `custom-shader-animation = false` it is drawn only when the text changes.
//
// THE FOUR FILES ARE ONE. nyxus-scene.glsl, -still, -pinned and -still-pinned differ in the lines `#define SHOOTING`
// and `#define HEADER` alone (tests/test_t0317_terminal_scene.py holds them together). The -pinned ones also draw the
// NYXUS header in a band at the top, above the text: see THE HEADER, PINNED below.
//
// Ghostty custom shader (shadertoy form). Settings > Apps > Terminal > Scene and Header choose among the four and none
// (terminal-io.py writes `custom-shader` into ~/.config/nyxus/terminal/user.conf). The sizes below are those of the
// terminal as it ships (JetBrains Mono 12); with another size of text the scene's characters no longer stand in the
// terminal's columns, and the text still wins.

#define CELL       vec2(10.0, 21.0)  // one character of the terminal, pixels (JetBrains Mono 12 = 10 x 21)
#define HEADER     0                 // 1 = the NYXUS header stands in a band at the top, above the text (the -pinned files)
#if HEADER
#define BAND       160.0             // the band, pixels from the top
#define HTOP       16.0              // where the name and the swirl start in it
#define PAD        vec2(21.0, 164.0) // the text starts under the band: `window-padding-y = 123,<bottom>` (measured)
#else
#define PAD        vec2(21.0, 16.0)  // where the first character of the terminal starts, pixels (measured)
#endif
#define STRENGTH   0.90              // the whole scene: 0 = off, 1 = full
#define SHOOTING   1                 // 1 = the three shooting stars fly; 0 = a still picture (nyxus-scene-still.glsl)
#define MOTION     0.0               // 0 = planet, ring, swirl and stars hold still; 1 = they move
#define POSE       7.0               // the moment a still scene shows, seconds into the turn
#define SPIN_SECS  42.0              // one turn of the planet, seconds (when MOTION is not 0)
#define STAR_GATE  0.9945            // nearer to 1 = fewer stars

// the planet's axes as seen from the front: tipped 0.24 towards the viewer, rolled -0.28 (right side lower)
const vec3 EX = vec3( 0.96106, -0.27636, 0.00000);
const vec3 EY = vec3( 0.26844,  0.93352, 0.23770);
const vec3 EZ = vec3(-0.06569, -0.22844, 0.97134);
const vec3 SUN = vec3(-0.45038, 0.35030, 0.82124);   // where the light comes from: upper left, in front
const vec3 STORM = vec3(0.55149, -0.38102, 0.74200); // the eye of the storm, on the planet

// The characters, darkest to brightest:   . : - = + * x % # @   (5 x 7 dots each, packed in two numbers)
const ivec2 GLYPH[11] = ivec2[11](
  ivec2(0, 0), ivec2(0, 396), ivec2(12672, 12672), ivec2(31, 0), ivec2(992, 31744), ivec2(4255, 4224),
  ivec2(4782, 21632), ivec2(554, 4433), ivec2(845892, 8563), ivec2(338922, 32074), ivec2(476917, 24078));

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float hash31(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.zyx + 31.32);
  return fract((p.x + p.y) * p.z);
}

float noise3(vec3 x) {
  vec3 i = floor(x), f = fract(x);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x),
                 mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x),
                 mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
  float a = 0.5, s = 0.0;
  for (int i = 0; i < 3; i++) { s += a * noise3(p); p = p * 2.03 + 7.1; a *= 0.5; }
  return s / 0.875;
}

// wine -> crimson -> coral -> peach -> cream
vec3 ramp(float v) {
  const vec3 c0 = vec3(0.46, 0.10, 0.30), c1 = vec3(0.66, 0.14, 0.39), c2 = vec3(0.96, 0.32, 0.38),
             c3 = vec3(1.00, 0.56, 0.44), c4 = vec3(1.00, 0.85, 0.75);
  v = clamp(v, 0.0, 1.0) * 4.0;
  if (v < 1.0) return mix(c0, c1, v);
  if (v < 2.0) return mix(c1, c2, v - 1.0);
  if (v < 3.0) return mix(c2, c3, v - 2.0);
  return mix(c3, c4, v - 3.0);
}

// one dot of a character: g = which character, ip = the dot (0..4, 0..6)
float dotOf(int g, ivec2 ip) {
  if (ip.x < 0 || ip.x > 4 || ip.y < 0 || ip.y > 6) return 0.0;
  ivec2 gl = GLYPH[g];
  int row = ip.y < 4 ? (gl.x >> (15 - 5 * ip.y)) : (gl.y >> (10 - 5 * (ip.y - 4)));
  return float((row >> (4 - ip.x)) & 1);
}

// the character g at the place f (0..1, 0..1) of its cell, with soft edges
float glyph(int g, vec2 f) {
  vec2 gp = vec2((f.x - 0.15) / 0.70 * 5.0, (f.y - 0.20) / 0.58 * 7.0) - 0.5;
  ivec2 i = ivec2(floor(gp));
  vec2 fr = fract(gp);
  float a = mix(mix(dotOf(g, i), dotOf(g, i + ivec2(1, 0)), fr.x),
                mix(dotOf(g, i + ivec2(0, 1)), dotOf(g, i + ivec2(1, 1)), fr.x), fr.y);
  return smoothstep(0.30, 0.62, a);
}

// how much ring there is at the distance r from the planet's middle (in planet radii)
float ringDensity(float r) {
  float c = smoothstep(1.28, 1.34, r) * (1.0 - smoothstep(1.48, 1.52, r)) * 0.34;
  float b = smoothstep(1.50, 1.54, r) * (1.0 - smoothstep(1.86, 1.90, r)) * 0.95;
  float a = smoothstep(1.97, 2.01, r) * (1.0 - smoothstep(2.10, 2.16, r)) * 0.64;
  return a + b + c;
}

// the ring at the place q (planet radii from the planet's middle, up is up): x = how bright, y = in front of the ball?
vec2 ringAt(vec2 q, float t) {
  float tz = -(q.x * EY.x + q.y * EY.y) / EY.z;          // where this line of sight meets the plane of the equator
  vec3 P = vec3(q, tz);
  vec2 pb = vec2(dot(P, EX), dot(P, EZ));
  float rr = length(pb), dens = ringDensity(rr);
  if (dens <= 0.0) return vec2(0.0, tz);
  float grain = 0.80 + 0.20 * sin(atan(pb.x, pb.y) * 6.0 - t * 0.85 + rr * 11.0);
  float dp = dot(P, SUN);
  float lit = (dp < 0.0 && length(P - SUN * dp) < 1.0) ? 0.22 : 1.0;      // the planet's shadow on the ring
  return vec2(dens * grain * lit * 0.50, tz);
}

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

#if HEADER
// ---- THE HEADER, PINNED (T-0317) -----------------------------------------------------------------------------------
// The swirl, the name and the line of bin/nyxus-terminal-header, drawn here in a band at the top of the window. Ghostty's
// `window-padding-y = 123,<bottom>` starts the text under the band, so nothing ever scrolls into it, nothing in it can be
// selected or copied, and scrollback is what it was. The three tables are that script's own characters, one number each
// (tests/test_t0317_terminal_scene.py reads the script and fails when they differ):
//   LET  the name, 6 lines of 44: 0 nothing, 1 a full block, 2 ║, 3 ═, 4 ╗, 5 ╔, 6 ╝, 7 ╚
//   SWM  the swirl, 5 lines of 18 Braille characters: the eight dots of each as bits
//   SWC  the colour of each of them, red green blue 0..255
const int LET[264] = int[264](
  1,1,1,4,0,0,0,1,1,4,1,1,4,0,0,0,1,1,4,1,1,4,0,0,1,1,4,1,1,4,0,0,0,1,1,4,1,1,1,1,1,1,1,4,
  1,1,1,1,4,0,0,1,1,2,7,1,1,4,0,1,1,5,6,7,1,1,4,1,1,5,6,1,1,2,0,0,0,1,1,2,1,1,5,3,3,3,3,6,
  1,1,5,1,1,4,0,1,1,2,0,7,1,1,1,1,5,6,0,0,7,1,1,1,5,6,0,1,1,2,0,0,0,1,1,2,1,1,1,1,1,1,1,4,
  1,1,2,7,1,1,4,1,1,2,0,0,7,1,1,5,6,0,0,0,1,1,5,1,1,4,0,1,1,2,0,0,0,1,1,2,7,3,3,3,3,1,1,2,
  1,1,2,0,7,1,1,1,1,2,0,0,0,1,1,2,0,0,0,1,1,5,6,0,1,1,4,7,1,1,1,1,1,1,5,6,1,1,1,1,1,1,1,2,
  7,3,6,0,0,7,3,3,3,6,0,0,0,7,3,6,0,0,0,7,3,6,0,0,7,3,6,0,7,3,3,3,3,3,6,0,7,3,3,3,3,3,3,6);
const int SWM[90] = int[90](
  0,0,128,224,244,118,62,63,63,63,63,55,182,230,196,64,0,0,
  0,244,31,11,65,0,0,0,192,192,192,192,192,8,25,59,230,0,
  252,3,0,222,0,160,94,139,225,212,50,36,204,9,19,164,24,231,
  71,0,0,25,166,200,83,24,50,150,227,6,184,71,0,0,0,184,
  0,0,0,0,0,8,9,201,201,201,100,22,11,0,0,0,0,0);
const ivec3 SWC[90] = ivec3[90](
  ivec3(0,0,0),ivec3(0,0,0),ivec3(203,62,91),ivec3(229,86,98),ivec3(249,119,108),ivec3(255,150,118),
  ivec3(255,187,143),ivec3(255,222,182),ivec3(255,250,223),ivec3(255,250,223),ivec3(255,222,182),ivec3(255,187,143),
  ivec3(255,150,118),ivec3(249,119,108),ivec3(229,86,98),ivec3(203,62,91),ivec3(0,0,0),ivec3(0,0,0),
  ivec3(0,0,0),ivec3(186,50,97),ivec3(205,61,95),ivec3(223,78,96),ivec3(204,73,98),ivec3(0,0,0),
  ivec3(0,0,0),ivec3(0,0,0),ivec3(225,81,86),ivec3(220,76,86),ivec3(212,70,86),ivec3(204,63,89),
  ivec3(199,55,93),ivec3(238,106,101),ivec3(223,78,96),ivec3(205,61,94),ivec3(186,50,97),ivec3(0,0,0),
  ivec3(163,38,97),ivec3(176,45,96),ivec3(0,0,0),ivec3(195,53,93),ivec3(0,0,0),ivec3(251,118,91),
  ivec3(251,118,94),ivec3(248,128,104),ivec3(250,188,150),ivec3(255,205,159),ivec3(255,147,110),ivec3(255,136,104),
  ivec3(242,104,92),ivec3(196,52,96),ivec3(191,47,97),ivec3(175,40,95),ivec3(176,45,95),ivec3(162,38,96),
  ivec3(155,35,95),ivec3(0,0,0),ivec3(0,0,0),ivec3(219,70,92),ivec3(231,82,87),ivec3(243,106,91),
  ivec3(252,148,112),ivec3(255,229,180),ivec3(255,235,186),ivec3(255,209,165),ivec3(255,185,142),ivec3(255,168,124),
  ivec3(244,101,84),ivec3(242,92,86),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(155,35,95),
  ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(232,85,85),
  ivec3(238,92,82),ivec3(208,71,89),ivec3(215,78,92),ivec3(219,84,96),ivec3(193,50,95),ivec3(209,62,93),
  ivec3(221,72,91),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0),ivec3(0,0,0));
// Did the terminal write anything in the band? In a window opened with the header pinned it can not: the text starts under
// it. But a window can have this scene WITHOUT that room, and then its first lines stand here: Ghostty gives a new padding
// to new windows only, so one that was open before the header was pinned gets the scene alone when it reads its settings
// again (any other change in Settings, or its own key for it), and one started with a padding of its own never has the
// room. No header is drawn there: a name laid around the characters of a line leaves nobody able to read it.
// Every pixel of the header asks the same places, so it is there whole or not at all: every fourth row, and in it every
// fourth pixel of the first columns, where lines begin, and wider apart to the right. A prompt of one sign is found, and so
// is any line of a few words. A full stop alone in the window, or one short line in the middle of it, may not be: mainImage
// keeps the header three characters away from those. texelFetch and one way out per row are what make this cheap (measured:
// texture() with a way out at every look cost five times as much on a small graphics chip). The last 3 pixels of the band
// are left out, for a tall sign of the first line under it.
float seenAt(int x, int y, ivec2 r) { return luma(texelFetch(iChannel0, ivec2(min(x, r.x - 1), max(r.y - 1 - y, 0)), 0).rgb); }
bool textInBand(ivec2 r) {
  for (int n = 0; n < 39; n++) {
    int y = 2 + 4 * n;
    float m = 0.0;
    for (int i = 0; i < 15; i++) m = max(m, seenAt(2 + n % 4 + 4 * i, y, r));
    for (int i = 0; i < 22; i++) m = max(m, seenAt(62 + n * 18 % 41 + 41 * i, y, r));
    if (m > 0.04) return true;
  }
  return false;
}
float hV(vec2 l, float xc, float ya, float yb) { return (abs(l.x - xc) < 0.75 && l.y >= ya && l.y <= yb) ? 1.0 : 0.0; }
float hH(vec2 l, float yc, float xa, float xb) { return (abs(l.y - yc) < 0.75 && l.x >= xa && l.x <= xb) ? 1.0 : 0.0; }
// q: pixels from the top left. -> colour (as on screen, not yet linear) and how much of it
vec4 header(vec2 q, vec2 res) {
  vec2 g = (q - vec2(PAD.x, HTOP)) / CELL;
  vec2 c = floor(g), l = fract(g) * CELL;
  // the name, from the script's column 23, in a window of 70 columns or more (there the script prints the numbers under it)
  if (res.x >= 2.0 * PAD.x + 70.0 * CELL.x && c.y >= 0.0 && c.y < 6.0 && c.x >= 23.0 && c.x < 67.0) {
    int k = LET[int(c.y) * 44 + int(c.x) - 23];
    float v = 0.0;
    if (k == 1) v = 1.0;
    else if (k == 2) v = hV(l, 3.5, 0.0, 21.0) + hV(l, 6.5, 0.0, 21.0);
    else if (k == 3) v = hH(l, 9.0, 0.0, 10.0) + hH(l, 12.0, 0.0, 10.0);
    else if (k == 4) v = hH(l, 9.0, 0.0, 6.5) + hV(l, 6.5, 9.0, 21.0) + hH(l, 12.0, 0.0, 3.5) + hV(l, 3.5, 12.0, 21.0);
    else if (k == 5) v = hH(l, 9.0, 3.5, 10.0) + hV(l, 3.5, 9.0, 21.0) + hH(l, 12.0, 6.5, 10.0) + hV(l, 6.5, 12.0, 21.0);
    else if (k == 6) v = hH(l, 12.0, 0.0, 6.5) + hV(l, 6.5, 0.0, 12.0) + hH(l, 9.0, 0.0, 3.5) + hV(l, 3.5, 0.0, 9.0);
    else if (k == 7) v = hH(l, 12.0, 3.5, 10.0) + hV(l, 3.5, 0.0, 12.0) + hH(l, 9.0, 6.5, 10.0) + hV(l, 6.5, 0.0, 9.0);
    return vec4(vec3(0.953, 0.933, 0.949), min(v, 1.0));
  }
  // the swirl, from column 2: a narrow window or split keeps it and loses the name
  if (res.x >= 2.0 * PAD.x + 24.0 * CELL.x && c.y >= 0.0 && c.y < 5.0 && c.x >= 2.0 && c.x < 20.0) {
    int i = int(c.y) * 18 + int(c.x) - 2;
    float col = step(5.0, l.x), row = clamp(floor((l.y - 0.75) / 4.9), 0.0, 3.0);
    int bit = row < 3.0 ? int(row) + int(col) * 3 : 6 + int(col);          // Braille: dots 1 2 3 / 4 5 6, then 7 / 8
    vec2 d = l - vec2(2.9 + 4.2 * col, 3.2 + 4.9 * row);
    float on = ((SWM[i] >> bit) & 1) == 1 ? 1.0 - smoothstep(0.9, 1.5, length(d)) : 0.0;
    return vec4(vec3(SWC[i]) / 255.0, on);
  }
  // the line under them: the wine part as wide as the script's, then the dark one
  float dy = abs(q.y - (BAND - 9.0)), x1 = res.x - PAD.x;
  if (q.x >= PAD.x && q.x < min(PAD.x + 68.0 * CELL.x, x1) && dy < 1.5) return vec4(0.439, 0.094, 0.282, 1.0);
  if (q.x >= PAD.x && q.x < min(PAD.x + 91.0 * CELL.x, x1) && dy < 0.5) return vec4(0.173, 0.102, 0.141, 1.0);
  return vec4(0.0);
}
#endif

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
  vec2 res = iResolution.xy;
  vec4 term = texture(iChannel0, fragCoord / res);
#if HEADER
  vec2 hq = vec2(fragCoord.x, res.y - fragCoord.y);
  if (hq.y < BAND) {
    // The text wins here too: where the terminal wrote anything in the band there is no header at all (textInBand).
    vec4 h = header(hq, res);
    if (h.a <= 0.0 || textInBand(ivec2(res))) { fragColor = term; return; }
    // and a sign so small that it was not found: nothing of the header within three characters of it, or a line above or below
    float lit = luma(term.rgb);
    for (int j = -6; j <= 6; j++)
      for (int i = -5; i <= 5; i++) {
        vec2 at = hq + vec2(float(i) * 6.0 + float(j & 1) * 3.0, float(j) * 4.0);
        if (at.y < BAND) lit = max(lit, luma(texture(iChannel0, vec2(at.x, res.y - at.y) / res).rgb));
      }
    fragColor = vec4(term.rgb + pow(h.rgb, vec3(2.2)) * h.a * (1.0 - smoothstep(0.012, 0.05, lit)), term.a);
    return;
  }
#endif
#if SHOOTING
  float t = iTime;                             // the clock of the shooting stars
  float ts = POSE + t * MOTION;                // the clock of everything else
#else
  float ts = POSE;                             // the still picture does not name the time at all
#endif

  // the character grid of the terminal, counted from the top left (Ghostty counts pixels from the bottom: measured)
  vec2 p = vec2(fragCoord.x, res.y - fragCoord.y) - PAD;
  vec2 cell = floor(p / CELL);
  vec2 f = fract(p / CELL);
  vec2 cc = (cell + 0.5) * CELL + PAD;        // the middle of this character, pixels from the top left
  float m = min(res.x, res.y * 1.25);         // the measure everything is sized by

  float level = 0.0;                           // 0..1: which character, and how bright
  vec3 tint = vec3(0.0);
  int pick = -1;                               // a character chosen by name (the stars), else by the level

  // ---- stars: two sheets that drift at different paces --------------------------------------------------------
  for (int k = 0; k < 2; k++) {
    float pace = k == 0 ? 0.11 : 0.27;
    vec2 sc = cell + vec2(floor(ts * pace) + 37.0 * float(k), 13.0 * float(k));
    float h = hash21(sc);
    if (h > STAR_GATE) {
      float big = fract(h * 173.3);
      float tw = 0.5 + 0.5 * sin(ts * (0.5 + 2.2 * fract(h * 91.7)) + h * 400.0);
      float sl = 0.08 + (0.14 + 0.40 * big * big) * (0.35 + 0.65 * tw);
      if (sl > level) {
        level = sl; tint = mix(vec3(0.80, 0.72, 0.82), vec3(1.0, 0.86, 0.78), big);
        pick = big > 0.90 ? 6 : (big > 0.70 ? 5 : 1);                       // * + .
      }
    }
  }

  // ---- the swirl: a small galaxy in the upper right, after the Nyxus mark ----------------------------------
  {
    vec2 g = (cc - vec2(res.x - 0.13 * m, 0.21 * m)) / (0.22 * m);
    g.y = -g.y;
    g = vec2(g.x * 0.8776 + g.y * 0.4794, -g.x * 0.4794 + g.y * 0.8776);   // turned by 0.5
    g.y /= 0.55;                                                           // seen at a slant
    float r = length(g), th = atan(g.y, g.x);
    float arms = 0.5 + 0.5 * cos(2.0 * (th + 2.4 * log(r + 0.04)) + ts * 0.16);
    float gl = exp(-r * r * 2.6) * (0.10 + 0.66 * arms * arms) + 0.60 * exp(-r * r * 38.0);
    gl *= 0.62 + 0.55 * hash21(cell + 5.0);
    gl *= 0.72;
    if (gl > level && gl > 0.09) { level = gl; tint = ramp(0.10 + gl * 1.25); pick = -1; }
  }

  // ---- three shooting stars that take turns: each has its own pace, length and time between two flights ------
#if SHOOTING
  for (int n = 0; n < 3; n++) {
    float every = n == 0 ? 11.0 : (n == 1 ? 17.0 : 23.0);                 // seconds between two flights
    float tn = t + (n == 0 ? 8.0 : (n == 1 ? 3.0 : 14.0));                // so they do not start together
    float k = floor(tn / every), ph = tn - k * every, seed = k + 31.0 * float(n);
    float life = n == 2 ? 2.0 : 1.4;                                      // the third is slower and longer
    if (ph < life) {
      vec2 from = vec2(0.25 + 0.72 * hash21(vec2(seed, 1.7)), 0.02 + 0.30 * hash21(vec2(seed, 9.2))) * res;
      vec2 dir = normalize(vec2(-0.88, 0.34 + 0.34 * hash21(vec2(seed, 4.4))));
      vec2 head = from + dir * (n == 2 ? 0.46 : 0.62) * m * ph;
      vec2 rel = cc - head;
      float along = -dot(rel, dir), across = abs(rel.x * dir.y - rel.y * dir.x);
      float len = (n == 2 ? 0.34 : (n == 1 ? 0.18 : 0.24)) * m;
      if (along >= 0.0 && along <= len && across < CELL.y * 0.52) {
        float sl = pow(1.0 - along / len, 1.6) * smoothstep(0.0, 0.15, ph) * (1.0 - smoothstep(life - 0.4, life, ph));
        if (sl > level) { level = sl; tint = ramp(0.45 + 0.55 * sl); pick = -1; }
      }
    }
  }
#endif

  // ---- the planet and its ring --------------------------------------------------------------------------------
  {
    float R = 0.172 * m;
    vec2 q = (cc - vec2(res.x - 0.37 * m, res.y - 0.33 * m)) / R;
    q.y = -q.y;                                                            // up is up
    float qq = dot(q, q);

    // the ring, looked at in three heights of this character
    float dq = CELL.y / (3.0 * R);
    vec2 r0 = ringAt(q, ts), r1 = ringAt(q + vec2(0.0, dq), ts), r2 = ringAt(q - vec2(0.0, dq), ts);
    float ringLevel = max(r0.x, max(r1.x, r2.x)) * (0.92 + 0.16 * hash21(cell + floor(ts * 2.0)));
    float tz = r0.y;

    if (qq < 1.0) {
      float z = sqrt(1.0 - qq);
      vec3 n = vec3(q, z);
      vec3 b = vec3(dot(n, EX), dot(n, EY), dot(n, EZ));
      float a = ts * 6.28318 / SPIN_SECS, ca = cos(a), sa = sin(a);
      vec3 s = vec3(b.x * ca - b.z * sa, b.y, b.x * sa + b.z * ca);        // the place on the turning ground

      // the storm winds the ground around its eye
      float d = acos(clamp(dot(s, STORM), -1.0, 1.0));
      float w = 2.6 * exp(-d * d / 0.045), cw = cos(w), sw = sin(w);
      vec3 g = s * cw + cross(STORM, s) * sw + STORM * dot(STORM, s) * (1.0 - cw);

      float turb = fbm(g * 2.6 + 3.7);
      float band = sin((g.y * 5.5 + (turb - 0.5) * 1.5) * 3.14159);
      float tone = 0.60 + 0.28 * band + 0.30 * (fbm(g * 6.0) - 0.5);
      tone *= 0.25 + 0.75 * smoothstep(0.02, 0.11, d);                     // the dark eye
      tone += 0.30 * exp(-pow((d - 0.17) / 0.05, 2.0));                    // and the bright wall around it

      float sun = dot(n, SUN), day = smoothstep(-0.10, 0.32, sun);
      float v = mix(0.13 + 0.10 * tone, 0.34 + 0.66 * clamp(tone, 0.0, 1.15) * (0.50 + 0.50 * max(sun, 0.0)), day);
      v += pow(1.0 - z, 4.0) * 0.22;                                       // a thin edge all round
      v += pow(1.0 - z, 2.5) * 0.50 * smoothstep(-0.15, 0.5, sun);         // the bright rim of the air

      // the shadow of the ring on the planet
      vec3 lb = vec3(dot(SUN, EX), dot(SUN, EY), dot(SUN, EZ));
      float ts = -b.y / lb.y;
      if (ts > 0.0) { vec3 hit = b + ts * lb; v *= 1.0 - 0.55 * ringDensity(length(hit.xz)); }

      level = max(v, 0.05);
      tint = ramp(level);
      pick = -1;
      if (tz > 0.0 && ringLevel > 0.20) { level = ringLevel; tint = ramp(0.16 + 1.05 * ringLevel); }   // ring in front
    } else {
      // a little air around the lit side, then the ring behind and beside the planet
      float r = sqrt(qq);
      float air = 0.34 * pow(clamp(1.0 - (r - 1.0) / 0.10, 0.0, 1.0), 2.0) * smoothstep(-0.2, 0.6, dot(q / r, SUN.xy));
      if (air > level && air > 0.09) { level = air; tint = ramp(0.55); pick = -1; }
      if (ringLevel > 0.09) { level = ringLevel; tint = ramp(0.16 + 1.05 * ringLevel); pick = -1; }
    }
  }

  // ---- draw the character -------------------------------------------------------------------------------------
  int gi = pick >= 0 ? pick : int(clamp(level, 0.0, 1.0) * 10.999);
  float ink = gi > 0 ? glyph(gi, f) : 0.0;
  if (ink <= 0.0) { fragColor = term; return; }
  vec3 art = pow(tint * ink * (0.66 + 0.34 * level), vec3(2.2));   // Ghostty mixes in linear light

  // ---- the text wins -----------------------------------------------------------------------------------------
  // Is there a character of the terminal in this cell? Look at 5 x 10 places in it (a dash is two pixels high, a
  // full stop two wide). Up to two cells left or right of a character nothing is drawn either (a star between two
  // words would read as a typing mistake, a row of signs after a word as part of the line), three cells away the
  // scene is faint, four and five cells away it is half, and so it is in the line above and the line below a
  // character: the numbers of the header and every line of output keep clear black around them.
  vec2 px = 1.0 / res, corner = cell * CELL + PAD;
  float own = 0.0, next = 0.0, far = 0.0, wide = 0.0;
  for (int j = 0; j < 10; j++) {
    float y = res.y - (corner.y + (float(j) + 0.5) * CELL.y / 10.0);    // Ghostty counts pixels from the bottom
    for (int i = 0; i < 5; i++) {
      float x = corner.x + (float(i) + 0.25 + 0.50 * float(j & 1)) * CELL.x / 5.0;
      own = max(own, luma(texture(iChannel0, vec2(x, y) * px).rgb));
    }
    float side = 0.25 + 0.50 * float(j & 1);                            // the middle of a cell, and one side of it
    next = max(next, luma(texture(iChannel0, vec2(corner.x - 0.50 * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x - side * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x + 1.50 * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x + (1.0 + side) * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x - (1.0 + side) * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x + (2.0 + side) * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x - 1.50 * CELL.x, y) * px).rgb));
    next = max(next, luma(texture(iChannel0, vec2(corner.x + 2.50 * CELL.x, y) * px).rgb));
    far = max(far, luma(texture(iChannel0, vec2(corner.x - (2.0 + side) * CELL.x, y) * px).rgb));
    far = max(far, luma(texture(iChannel0, vec2(corner.x + (3.0 + side) * CELL.x, y) * px).rgb));
    wide = max(wide, luma(texture(iChannel0, vec2(corner.x - (3.0 + side) * CELL.x, y) * px).rgb));
    wide = max(wide, luma(texture(iChannel0, vec2(corner.x + (4.0 + side) * CELL.x, y) * px).rgb));
    wide = max(wide, luma(texture(iChannel0, vec2(corner.x - (4.0 + side) * CELL.x, y) * px).rgb));
    wide = max(wide, luma(texture(iChannel0, vec2(corner.x + (5.0 + side) * CELL.x, y) * px).rgb));
    // the line above and the line below, at this column and one column to each side
    float up = res.y - (corner.y + (float(j) + 0.5) * CELL.y / 10.0 - CELL.y);
    float dn = res.y - (corner.y + (float(j) + 0.5) * CELL.y / 10.0 + CELL.y);
    for (int i = -1; i < 2; i++) {
      float x = corner.x + (float(i) + 0.25 + 0.50 * float(j & 1)) * CELL.x;
      wide = max(wide, luma(texture(iChannel0, vec2(x, up) * px).rgb));
      wide = max(wide, luma(texture(iChannel0, vec2(x, dn) * px).rgb));
    }
  }
  float free = 1.0 - smoothstep(0.012, 0.05, max(own, next));
  free *= 1.0 - 0.65 * smoothstep(0.012, 0.05, far);
  free *= 1.0 - 0.50 * smoothstep(0.012, 0.05, wide);
  free *= 1.0 - smoothstep(0.010, 0.06, luma(term.rgb));

#if SHOOTING
  art *= STRENGTH * free * smoothstep(0.0, 1.8, t);                  // a new window: the scene comes up in its first moments
#else
  art *= STRENGTH * free;                                            // nothing here may depend on the time
#endif
  fragColor = vec4(term.rgb + art, term.a);
}
