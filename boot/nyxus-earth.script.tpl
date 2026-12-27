# Nyxus Earth v6 - Plymouth script theme.  Black/silver Earth over the starlight-headliner sky.
# Scene is native 1920x1200 (scaled only when the screen differs).  ZERO status text; NYXUS + the tagline are
# part of the picture and are on screen from the very first drawn frame (never faded in, never faded out).
# bg.png        = true-black sky with the static headliner stars baked in (the 1148 dimmer ones).
# stars (below) = the 520 brightest headliner stars as 1-px sprites that twinkle on the same 3.6 s loop as the Earth.
# strips/sNNN   = the Earth band (graphite planet, transparent above the limb), 90 frames, loop frame 89 -> 0 is seamless.
# rim.png       = static silver atmosphere line.  Frame 0 == grub-splash.jpg.  Plymouth ticks at 50 Hz: 2 ticks/frame = 25 fps.
NFRAMES = 90;
LOOP    = 180;
BAND_Y  = 1000;
RIM_Y   = 820;
WM_W    = 900;
WM_Y    = 290;
TG_W    = 1400;
TG_Y    = 434;
TWO_PI  = 6.283185307;
# the one shooting star of the boot: tick 60..90 (1.2-1.8 s), down-right at 31 degrees over the empty upper-left sky
MET_X = 70; MET_Y = 150; MET_DX = 0.857; MET_DY = 0.515; MET_TRAVEL = 560; MET_T0 = 60; MET_N = 30;
MET_HX = 188; MET_HY = 116;                  # head pixel inside meteor.png

sw = Window.GetWidth();
sh = Window.GetHeight();
sc = Math.Max(sw / 1920, sh / 1200);
ox = (sw - 1920 * sc) / 2;
oy = (sh - 1200 * sc) / 2;

Window.SetBackgroundTopColor(0, 0, 0);
Window.SetBackgroundBottomColor(0, 0, 0);

bg_img = Image("bg.png");
if (sc != 1) bg_img = bg_img.Scale(1920 * sc, 1200 * sc);
bg = Sprite(bg_img);
bg.SetPosition(ox, oy, 0);

# ---- twinkling stars: one 1-px sprite each, opacity = headliner brightness x twinkle(angle)
sx = []; sy = []; sb = []; sp1 = []; sp2 = []; sk1 = []; sk2 = [];
#STARS#

fun star_op(i, ang) {
    local.a = 0.5 + 0.5 * Math.Sin(sp1[i] + sk1[i] * ang);
    local.b = 0.5 + 0.5 * Math.Sin(sp2[i] + sk2[i] * ang);
    return sb[i] * (1 - 0.45 * (0.65 * local.a + 0.35 * local.b));
}
star_img = Image("star-px.png");
stars = [];
for (i = 0; i < NSTAR; i++) {
    stars[i] = Sprite(star_img);
    stars[i].SetPosition(ox + sx[i] * sc, oy + sy[i] * sc, 1);
    stars[i].SetOpacity(star_op(i, 0));
}

meteor_img = Image("meteor.png");
if (sc != 1) meteor_img = meteor_img.Scale(meteor_img.GetWidth() * sc, meteor_img.GetHeight() * sc);
meteor = Sprite(meteor_img);
meteor.SetZ(1.5);
meteor.SetOpacity(0);

band = Sprite();
band.SetPosition(ox, oy + BAND_Y * sc, 2);

rim_img = Image("rim.png");
if (sc != 1) rim_img = rim_img.Scale(1920 * sc, rim_img.GetHeight() * sc);
rim = Sprite(rim_img);
rim.SetPosition(ox, oy + RIM_Y * sc, 3);

wm_img = Image("wordmark.png");
if (sc != 1) wm_img = wm_img.Scale(WM_W * sc, wm_img.GetHeight() * sc);
wm = Sprite(wm_img);
wm.SetPosition(ox + (1920 - WM_W) / 2 * sc, oy + WM_Y * sc, 5);

tg_img = Image("tagline.png");
if (sc != 1) tg_img = tg_img.Scale(TG_W * sc, tg_img.GetHeight() * sc);
tg = Sprite(tg_img);
tg.SetPosition(ox + (1920 - TG_W) / 2 * sc, oy + TG_Y * sc, 5);

still0 = Image("strips/s000.png");
if (sc != 1) still0 = still0.Scale(1920 * sc, still0.GetHeight() * sc);
still = Sprite(still0);
# frame 0 is on screen from the very first drawn frame (no fade from black): GRUB splash == this composite
band.SetImage(still0);
still.SetPosition(ox, oy + BAND_Y * sc, 2);
still.SetOpacity(0);

frame_no = 0;
tick = 0;
quitting = 0;
qt = 0;
qang = 0;

fun pad3(n) {
    if (n < 10)  return "00" + n;
    if (n < 100) return "0" + n;
    return "" + n;
}

fun refresh() {
    tick++;
    local.f = Math.Int(tick / 2) % NFRAMES;
    if (local.f != frame_no && !quitting) {
        frame_no = local.f;
        local.im = Image("strips/s" + pad3(local.f) + ".png");
        if (sc != 1) local.im = local.im.Scale(1920 * sc, local.im.GetHeight() * sc);
        band.SetImage(local.im);
    }
    if (!quitting && tick >= MET_T0 && tick <= MET_T0 + MET_N) {
        local.p = (tick - MET_T0) / MET_N;
        local.e = Math.Min(1, local.p / 0.10) * (1 - Math.Min(1, Math.Max(0, (local.p - 0.55) / 0.45)));
        meteor.SetOpacity(local.e);
        meteor.SetPosition(ox + (MET_X + MET_DX * MET_TRAVEL * local.p - MET_HX) * sc, oy + (MET_Y + MET_DY * MET_TRAVEL * local.p - MET_HY) * sc, 1.5);
    } else {
        meteor.SetOpacity(0);
    }
    if (!quitting) {
        # a quarter of the stars per tick (12.5 Hz each): cheap, and a twinkle needs no more
        local.ang = TWO_PI * (tick % LOOP) / LOOP;
        for (local.i = tick % 4; local.i < NSTAR; local.i += 4)
            stars[local.i].SetOpacity(star_op(local.i, local.ang));
    } else {
        qt++;
        local.u = qt / 14;
        if (local.u > 1) local.u = 1;
        still.SetOpacity(local.u);           # settle on frame 0 == grub-splash
        for (local.i = 0; local.i < NSTAR; local.i++)
            stars[local.i].SetOpacity(star_op(local.i, qang) * (1 - local.u) + star_op(local.i, 0) * local.u);
    }
}
Plymouth.SetRefreshFunction(refresh);

fun progress_cb(time, progress) { }
Plymouth.SetBootProgressFunction(progress_cb);

# ---- every text hook is deliberately empty ----
fun message_cb(text) { }
Plymouth.SetMessageFunction(message_cb);
fun display_normal_cb() { }
Plymouth.SetDisplayNormalFunction(display_normal_cb);
fun question_cb(prompt, entry) { }
Plymouth.SetDisplayQuestionFunction(question_cb);

# ---- disk password: glyph only (soft dots, no label); typing + Enter still reach plymouthd ----
dot_img = Image("dot.png");
if (sc != 1) dot_img = dot_img.Scale(32 * sc, 32 * sc);
dots = [];
fun password_cb(prompt, bullets) {
    if (bullets > 32) bullets = 32;
    for (i = 0; i < 32; i++) {
        if (i < bullets) {
            if (!dots[i]) { dots[i] = Sprite(dot_img); dots[i].SetZ(6); }
            dots[i].SetPosition(ox + (960 - bullets * 12 + i * 24) * sc, oy + 600 * sc);
            dots[i].SetOpacity(1);
        } else if (dots[i]) {
            dots[i].SetOpacity(0);
        }
    }
}
Plymouth.SetDisplayPasswordFunction(password_cb);

fun quit_cb() {
    qang = TWO_PI * (tick % LOOP) / LOOP;
    quitting = 1;
    bg.SetOpacity(1);
}
Plymouth.SetQuitFunction(quit_cb);
