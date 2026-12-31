// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
// Nyxus Suxyn — NYX'S EYES IN THE BAR'S SMOKE (T-0352)
//
// While Hey Nyxus speaks, her eyes are in the bottom bar: not drawn over the smoke but made of it. This file is all
// of her that exists at run time, and it exists only while she is there. BarSeam.qml loads it by file when she is
// called (and only if `bar_nyx_eyes` is on) and unloads it when she has gone; with it unloaded the bar runs the
// passes, buffers and uniforms it always ran. See BarSeam.qml § NYX'S EYES for the host's side and docs/dev/IPC.md
// (`barseam`) for how she is driven.
//
// HOW SHE IS MADE. There is one picture of her: her eyes, and long hair running off into the bar on both sides. The
// bar's Swirl offers a guest two places in its step (Swirl.qml § A GUEST IN THE FLUID), and she is:
//   · after the velocity splat   shaders/nyx_eyes_vel.frag   the air at her eyes is eased to rest, her irises turn,
//                                                             her voice is a soft breath into her hair
//   · beside it                  shaders/nyx_eyes_map.frag   how far the bar's air has carried her picture: drawn
//                                                             back firmly at her eyes, weakly in her hair
//   · after the dye splat        shaders/nyx_eyes.frag       the smoke along her lines, read through that map, is
//                                                             eased toward the thickness the bar's display lights
// So her eyes hold still and her hair really drifts with the bar, and what holds the smoke moves with the smoke: no
// second copy of her and no torn edges (both builders met those). No patch is cleared round her.
// The last pass is the light of her voice: the same shader again (its `mode` 1), as a small item over her.
//
// HER LIFE.
//   arriving   the smoke along her lines gathers, her hair after her eyes, and her lids open
//   speaking   her lines brighten with `level` (the voice's loudness, 0..1), a syllable's onset is a soft breath
//              into her hair, she blinks and looks about
//   leaving    nothing holds the smoke and nothing draws her picture back: the bar's air carries her off at its own
//              speed. When none of her passes changes anything she hands the Swirl its own buffers back, says so
//              (Swirl.guestGone) and the host unloads this file. What is left of her in the dye is ordinary smoke.
//
// COST. Nothing here runs on a timer or a binding: `step()` runs on the Swirl's `guestStep`, once per solver step, and
// writes the few uniforms that changed. Three passes of the fluid's own size and one over her, while she is there.

import QtQuick

Item {
    id: eyes

    // ── the host sets these ─────────────────────────────────────────────────────────────────────────────────────
    property Swirl swirl: null         // the bar's Swirl; this item fills it
    property bool speaking: false      // she is speaking (or about to)
    property real level: 0             // her voice's loudness now, 0..1
    property real previewSecs: 0       // a preview: she speaks this long in a cadence of her own, from each change
    property int previewN: 0           // of `previewN` (0 seconds ends one)
    property real cx: width * 0.5      // the point between her eyes, px in the Swirl
    property real cy: height * 0.5
    property real size: 1.5            // px per design px (wing tip to wing tip she is 158 design px, 40 high)

    // ── how she behaves (seconds, shares) ───────────────────────────────────────────────────────────────────────
    property real formSecs: 1.9        // gathering out of the smoke
    property real letGoSecs: 1.1       // her hold on the smoke, down to nothing
    property real flowFallSecs: 1.4    // the still air at her eyes giving way to the bar's flow again
    property real lingerSecs: 0.8      // a pause in her speech shorter than this does not send her away
    property real holdRate: 22.0       // per second: how firmly the smoke along her eyes' lines is held
    property real clearRate: 8.0       // per second: how fast the inside of her eyes is thinned
    property real hairRate: 30.0       // per second: how firmly the smoke along her hair is held
    property real hairLight: 1.0       // her hair's strength, as a share of her lids'
    property real flowRate: 4.5        // per second: how fast the air at her eyes comes to rest
    property real pullEyes: 20.0       // per second: her picture drawn back into place at her eyes
    property real pullHair: 7.0        // per second: the same in her hair (it drifts)
    property real swirlIn: 0.01         // design px: the swirl her picture starts as
    property real irisTurn: 14         // px per second on screen: the turning in her irises
    property real breath: 190          // px per second per unit of loudness gained in a second
    property real uneven: 1.0          // 0..1: how much her lines' weight and hold wander, as smoke's do
    property real restLight: 0.45      // her light with no voice, as a share of the loudest
    property real lineLight: 0.42      // light at full voice, shares of full white, before the paint's opacity
    property real irisLight: 0.50

    // ── her place in the Swirl's step (Swirl.qml § A GUEST IN THE FLUID) ────────────────────────────────────────
    // Taken when she is given a Swirl, handed back the moment she has gone and again if this file is unloaded first.
    onSwirlChanged: if (swirl) { swirl.guestVelOut = velBuf; swirl.guestDyeOut = dyeBuf; }
    function _handBack() {
        if (!swirl) return;
        if (swirl.guestVelOut === velBuf) swirl.guestVelOut = null;
        if (swirl.guestDyeOut === dyeBuf) swirl.guestDyeOut = null;
    }
    Component.onDestruction: _handBack()
    Connections {
        target: eyes.swirl
        function onGuestStep(dt) { eyes.step(dt); }
    }

    // ── her state (written by step, read by the host's `state`) ─────────────────────────────────────────────────
    property real form: 0              // 0 not here .. 1 fully formed
    property real flow: 0              // how still the air at her eyes is held, 0..1
    property real voice: 0             // `level`, followed with a fast rise and a slower fall
    property real lids: 0
    property real light: 0
    property bool leaving: false
    property int steps: 0
    property real _linger: 0
    property real _turn: 0
    property real _t: 0
    property real _blinkAt: 2.6
    property real _blink: -1           // seconds into a blink, < 0 none
    property real _gx: 0
    property real _gy: 0
    property real _lookAt: 1.8
    property real _lx: 0
    property real _ly: 0
    property real _prevoice: 0
    property real _puff: 0
    property real _pull: 0
    property bool _sentGone: false
    property int _mapStart: 2

    // a preview's own voice (BarSeam.nyxPreview): seconds left, and a cadence made here
    property real previewLeft: 0
    property real _pt: 0
    // Either may arrive first (the host's two bindings are not ordered), so both start it over.
    function _previewSync() { eyes.previewLeft = Math.max(0, eyes.previewSecs); eyes._pt = 0; }
    onPreviewNChanged: _previewSync()
    onPreviewSecsChanged: _previewSync()
    function _rnd(i) { const x = Math.sin(i * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); }
    // Speech-like loudness: syllables of uneven length and weight, in phrases with a breath between them.
    function _cadence(t) {
        const ph = t / 2.9, pi = Math.floor(ph), pf = ph - pi;
        const span = 0.62 + 0.26 * _rnd(pi + 9.0);                       // the share of a phrase that is spoken
        if (pf > span) return 0;
        const edge = Math.min(1, pf / 0.05) * Math.min(1, (span - pf) / 0.10);
        const sy = t * (4.1 + 1.3 * _rnd(pi + 3.0)), si = Math.floor(sy), sf = sy - si;
        const w = 0.42 + 0.58 * _rnd(si * 1.7 + pi * 13.0);
        const a = Math.pow(Math.sin(Math.PI * Math.min(1, sf * 1.25)), 0.8);
        return Math.max(0, Math.min(1, edge * (0.16 + 0.84 * w * a)));
    }

    function _smooth(x) { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x); }
    function _share(rate, dt) { return 1 - Math.exp(-Math.max(0, rate) * dt); }

    // One solver step. `dt` is real seconds since the last one (not the fluid's slowed time).
    function step(dt) {
        const sw = eyes.swirl;
        if (!sw || !(dt > 0)) return;
        dt = Math.min(dt, 0.05);
        eyes.steps++;
        eyes._t += dt;

        let say = eyes.speaking, loud = eyes.level;
        if (eyes.previewLeft > 0) {
            eyes._pt += dt; eyes.previewLeft = Math.max(0, eyes.previewLeft - dt);
            say = true; loud = eyes._cadence(eyes._pt);
        }

        // here, or leaving
        if (say) eyes._linger = eyes.lingerSecs;
        else if (eyes._linger > 0) eyes._linger -= dt;
        const stay = say || eyes._linger > 0;
        if (stay !== !eyes.leaving) eyes.leaving = !stay;
        if (stay) {
            if (eyes._sentGone) { eyes._sentGone = false; sw.guestVelOut = velBuf; sw.guestDyeOut = dyeBuf; }   // called back before she was unloaded
            if (eyes.form <= 0) eyes._mapStart = 2;                         // her picture starts as a swirl (two steps: the map reads itself)
            eyes.form = Math.min(1, eyes.form + dt / Math.max(0.05, eyes.formSecs));
        }
        else eyes.form = Math.max(0, eyes.form - dt / Math.max(0.05, eyes.letGoSecs));
        const f = eyes._smooth(eyes.form);
        // the still air at her eyes comes before her lines do, and goes after them
        const flowWant = stay ? eyes._smooth(eyes.form * 2.5) : 0;
        eyes.flow += (flowWant - eyes.flow) * (flowWant > eyes.flow ? eyes._share(6, dt) : eyes._share(2.3 / Math.max(0.05, eyes.flowFallSecs), dt));

        // her voice: up fast, down slower
        const lv = say ? Math.max(0, Math.min(1, loud)) : 0;
        eyes.voice += (lv - eyes.voice) * eyes._share(lv > eyes.voice ? 26 : 9, dt);
        const rise = Math.max(0, (eyes.voice - eyes._prevoice) / dt);
        eyes._prevoice = eyes.voice;
        eyes._puff += (rise - eyes._puff) * eyes._share(18, dt);

        // lids: open as she forms, and blink
        if (eyes._blink < 0 && stay && eyes._t >= eyes._blinkAt) eyes._blink = 0;
        let shut = 0;
        if (eyes._blink >= 0) {
            eyes._blink += dt;
            const b = eyes._blink;
            shut = b < 0.075 ? b / 0.075 : Math.max(0, 1 - (b - 0.075) / 0.19);
            if (b >= 0.265) { eyes._blink = -1; eyes._blinkAt = eyes._t + 2.4 + 3.6 * Math.random(); }
        }
        eyes.lids = eyes._smooth((eyes.form - 0.18) / 0.72) * (1 - 0.93 * eyes._smooth(shut));

        // where she looks: a new place now and then, reached quickly, with a slow drift under it
        if (eyes._t >= eyes._lookAt) {
            eyes._lookAt = eyes._t + 1.4 + 2.8 * Math.random();
            eyes._lx = (Math.random() * 2 - 1) * 0.55; eyes._ly = (Math.random() * 2 - 1) * 0.30;
        }
        const gs = eyes._share(11, dt);
        eyes._gx += (eyes._lx + 0.10 * Math.sin(eyes._t * 0.53) - eyes._gx) * gs;
        eyes._gy += (eyes._ly + 0.06 * Math.sin(eyes._t * 0.37 + 1.3) - eyes._gy) * gs;
        eyes._turn += dt * (0.30 + 0.85 * eyes.voice);

        // her light: the voice, over a little of her own
        const lightWant = stay ? f * (eyes.restLight + (1 - eyes.restLight) * eyes.voice) : 0;
        eyes.light += (lightWant - eyes.light) * eyes._share(lightWant > eyes.light ? 30 : (stay ? 10 : 5), dt);

        // ── the uniforms ──
        const pose = Qt.vector4d(eyes.size, eyes.lids, eyes._gx, eyes._gy);
        const cells = sw.width > 0 ? velFx.width / sw.width : 0.5;           // grid cells per px
        // px a second on screen -> cells a second of the fluid's own (slowed) time, for eyes of this size
        const perSec = cells * eyes.size / 1.5 / Math.max(0.05, sw.timeScale);
        velFx.pose = pose; dyeFx.pose = pose; glowFx.pose = pose; mapFx.pose = pose;
        velFx.air = Qt.vector4d(eyes._share(eyes.flowRate, dt) * eyes.flow, eyes.irisTurn * perSec * (0.6 + 0.8 * eyes.voice),
                                eyes.breath * cells * eyes._puff * f * dt, 0);
        // the map: drawn back while she stays, left to the air once she goes
        const pull = stay ? f : Math.max(0, eyes._pull - dt * 1.15);
        eyes._pull = pull;
        mapFx.flow = Qt.vector4d(dt * sw.timeScale, eyes._share(eyes.pullEyes, dt) * pull, eyes._share(eyes.pullHair, dt) * pull,
                                 eyes._mapStart > 0 ? eyes.swirlIn : 0);
        if (eyes._mapStart > 0) eyes._mapStart--;
        mapBuf.scheduleUpdate();
        const brow = eyes._smooth((eyes.form - 0.35) / 0.65);
        dyeFx.hold = Qt.vector4d(eyes._share(eyes.holdRate, dt) * f * f, eyes._share(eyes.clearRate, dt) * f * f, eyes._turn, brow);
        glowFx.hold = Qt.vector4d(0, 0, eyes._turn, brow);
        const life = Qt.vector4d(eyes._t, eyes.uneven * f, 0, 0);
        dyeFx.life = life; glowFx.life = life;
        const hair = Qt.vector4d(eyes._share(eyes.hairRate, dt) * f * f, eyes._smooth((eyes.form - 0.15) / 0.85), 0, eyes.hairLight);
        dyeFx.hair = hair; glowFx.hair = Qt.vector4d(0, hair.y, 0, eyes.hairLight);
        glowFx.voice = Qt.vector4d(eyes.light, eyes.lineLight, eyes.irisLight, 0);

        if (!stay && !eyes._sentGone && eyes.form <= 0 && eyes.flow < 0.02 && eyes.light < 0.004) {
            eyes._sentGone = true;
            eyes._handBack();                 // from this step on the bar runs its own passes and nothing else
            sw.guestGone();
        }
    }
    // What her drawing is held to: the bar's own display values, read from the Swirl so that she is always drawn in
    // whatever the bar's smoke is drawn in.
    readonly property bool _banded: swirl !== null && swirl.shadowFilament > 0 && swirl._shadowGlow > 0
    readonly property vector4d _map: !swirl ? Qt.vector4d(0.5, 0.55, 1.55, 0)
        : _banded ? Qt.vector4d(swirl.shadowFilamentT, swirl.shadowFilamentW, swirl.shadowNorm, 0)
                  : Qt.vector4d(0.9, 0, swirl.shadowNorm > 0 ? swirl.shadowNorm : 1.55, 0)
    readonly property vector4d _geo: Qt.vector4d(Math.max(width, 1), Math.max(height, 1), cx, cy)
    function _lum1(c) { const l = Math.max(0.299 * c.r + 0.587 * c.g + 0.114 * c.b, 1e-4); return Qt.vector4d(c.r / l, c.g / l, c.b / l, 1); }

    // ── the air round her (the fluid's velocity grid) ───────────────────────────────────────────────────────────
    ShaderEffect {
        id: velFx
        width: eyes.swirl ? eyes.swirl._simW : 4; height: eyes.swirl ? eyes.swirl._simH : 4
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/nyx_eyes_vel.frag.qsb")
        property variant uVelocity: eyes.swirl ? eyes.swirl.guestVelIn : null
        property vector4d geo: eyes._geo
        // written by step, never bound
        property vector4d pose: Qt.vector4d(1.5, 0, 0, 0)
        property vector4d air: Qt.vector4d(0, 0, 0, 0)
    }
    ShaderEffectSource {
        id: velBuf
        sourceItem: velFx; hideSource: true
        live: eyes.swirl !== null && eyes.swirl._clockOn && eyes.swirl._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(velFx.width, velFx.height)
        format: ShaderEffectSource.RGBA16F
    }

    // ── how far the air has carried her picture (it reads its own last result) ──────────────────────────────────
    ShaderEffect {
        id: mapFx
        width: velFx.width; height: velFx.height
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/nyx_eyes_map.frag.qsb")
        property variant uVelocity: velBuf
        property variant uMap: mapBuf
        property vector4d geo: eyes._geo
        property vector4d texel: Qt.vector4d(1 / Math.max(width, 1), 1 / Math.max(height, 1), 0, 0)
        // written by step, never bound
        property vector4d pose: Qt.vector4d(1.5, 0, 0, 0)
        property vector4d flow: Qt.vector4d(0, 0, 0, 1)
    }
    ShaderEffectSource {
        id: mapBuf
        sourceItem: mapFx; hideSource: true; live: false; recursive: true
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(mapFx.width, mapFx.height)
        format: ShaderEffectSource.RGBA16F
    }

    // ── her drawing, in the dye ─────────────────────────────────────────────────────────────────────────────────
    ShaderEffect {
        id: dyeFx
        width: eyes.swirl ? eyes.swirl._dyeW : 4; height: eyes.swirl ? eyes.swirl._dyeH : 4
        blending: false
        fragmentShader: Qt.resolvedUrl("shaders/nyx_eyes.frag.qsb")
        property variant uSource: eyes.swirl ? eyes.swirl.guestDyeIn : null
        property variant uMean: eyes.swirl ? eyes.swirl.guestDyeShown : null
        property real mode: 0
        property vector4d rect: Qt.vector4d(0, 0, 1, 1)
        property vector4d geo: eyes._geo
        property vector4d map: eyes._map
        property vector4d tone: eyes.swirl ? Qt.vector4d(eyes._lum1(eyes.swirl.ramp[3]).x, eyes._lum1(eyes.swirl.ramp[3]).y,
                                                         eyes._lum1(eyes.swirl.ramp[3]).z, 1.0)
                                           : Qt.vector4d(1, 1, 1, 1)
        // written by step, never bound
        property vector4d pose: Qt.vector4d(1.5, 0, 0, 0)
        property vector4d hold: Qt.vector4d(0, 0, 0, 0)
        property vector4d life: Qt.vector4d(0, 0, 1, 0)
        property vector4d hair: Qt.vector4d(0, 0, 1, 0)
        property variant uMap: mapBuf
        // the light's (mode 1), not read here
        property vector4d voice: Qt.vector4d(0, 0, 0, 0)
        property vector4d cLine: Qt.vector4d(0, 0, 0, 0)
        property vector4d cLoud: Qt.vector4d(0, 0, 0, 0)
        property vector4d cIris: Qt.vector4d(0, 0, 0, 0)
    }
    ShaderEffectSource {
        id: dyeBuf
        sourceItem: dyeFx; hideSource: true
        live: eyes.swirl !== null && eyes.swirl._clockOn && eyes.swirl._stepNow
        smooth: true; wrapMode: ShaderEffectSource.ClampToEdge
        textureSize: Qt.size(dyeFx.width, dyeFx.height)
        format: ShaderEffectSource.RGBA16F
    }

    // ── the light of her voice: over her face only ──────────────────────────────────────────────────────────────
    ShaderEffect {
        id: glowFx
        readonly property real halfW: Math.ceil(300 * eyes.size)
        readonly property real halfH: Math.ceil(52 * eyes.size)
        x: Math.max(0, Math.round(eyes.cx - halfW)); y: Math.max(0, Math.round(eyes.cy - 5 * eyes.size - halfH))
        width: Math.max(1, Math.min(eyes.width, Math.round(eyes.cx + halfW)) - x)
        height: Math.max(1, Math.min(eyes.height, Math.round(eyes.cy - 5 * eyes.size + halfH)) - y)
        visible: eyes.light > 0
        fragmentShader: Qt.resolvedUrl("shaders/nyx_eyes.frag.qsb")
        property variant uSource: eyes.swirl ? eyes.swirl.guestDyeShown : null
        property variant uMean: eyes.swirl ? eyes.swirl.guestDyeShown : null
        property real mode: 1
        property vector4d rect: Qt.vector4d(x / Math.max(eyes.width, 1), y / Math.max(eyes.height, 1),
                                            width / Math.max(eyes.width, 1), height / Math.max(eyes.height, 1))
        property vector4d geo: eyes._geo
        property vector4d map: eyes._map
        property vector4d cLine: eyes.swirl ? Qt.vector4d(eyes.swirl.contourColor2.r, eyes.swirl.contourColor2.g, eyes.swirl.contourColor2.b, 1)
                                            : Qt.vector4d(1, 0.21, 0.64, 1)
        property vector4d tone: Qt.vector4d(1, 1, 1, 1)      // the dye pass's (mode 0), not read here
        property vector4d hair: Qt.vector4d(0, 0, 1, 0)
        property variant uMap: mapBuf
        // only the smoke's own colour, a little lighter where she is loud and in her irises: never white, never pink
        property vector4d cLoud: Qt.vector4d(cLine.x + (1 - cLine.x) * 0.22, cLine.y + (1 - cLine.y) * 0.22, cLine.z + (1 - cLine.z) * 0.22, 1)
        property vector4d cIris: Qt.vector4d(cLine.x + (1 - cLine.x) * 0.30, cLine.y + (1 - cLine.y) * 0.30, cLine.z + (1 - cLine.z) * 0.30, 1)
        // written by step, never bound
        property vector4d pose: Qt.vector4d(1.5, 0, 0, 0)
        property vector4d hold: Qt.vector4d(0, 0, 0, 0)
        property vector4d life: Qt.vector4d(0, 0, 1, 0)
        property vector4d voice: Qt.vector4d(0, 0, 0, 0)
    }
}
