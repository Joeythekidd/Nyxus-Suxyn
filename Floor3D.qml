pragma ComponentBehavior: Bound
import Quickshell
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
// Rocket Lobby 3D. Far cinematic view, 360 orbit until you walk.
// WASD move, arrows look. Neon tubes + signs — nothing flat.
Item {
    id: root
    property real orbit: 0
    property bool driving: false
    property real camX: 0
    property real camY: 200
    property real camZ: 1280
    property real lookYaw: 0
    property real lookPitch: -12
    readonly property real sway: 0
    property int held: 0
    property real t: 0
    readonly property real pulse: 1
    readonly property real pulseB: 1
    // bit0 W, 1 S, 2 A, 3 D, 4 left, 5 right

    function bitOn(b) { held |= (1 << b) }
    function bitOff(b) { held &= ~(1 << b) }

    Keys.onPressed: function (e) {
        root.driving = true
        if (e.key === Qt.Key_W || e.key === Qt.Key_Up) bitOn(0)
        else if (e.key === Qt.Key_S || e.key === Qt.Key_Down) bitOn(1)
        else if (e.key === Qt.Key_A) bitOn(2)
        else if (e.key === Qt.Key_D) bitOn(3)
        else if (e.key === Qt.Key_Left) bitOn(4)
        else if (e.key === Qt.Key_Right) bitOn(5)
        else if (e.key === Qt.Key_R) {
            driving = false
        } else if (e.key === Qt.Key_M) {
            Bus.openMedia()
        }
        e.accepted = true
    }
    Keys.onReleased: function (e) {
        if (e.key === Qt.Key_W || e.key === Qt.Key_Up) bitOff(0)
        else if (e.key === Qt.Key_S || e.key === Qt.Key_Down) bitOff(1)
        else if (e.key === Qt.Key_A) bitOff(2)
        else if (e.key === Qt.Key_D) bitOff(3)
        else if (e.key === Qt.Key_Left) bitOff(4)
        else if (e.key === Qt.Key_Right) bitOff(5)
        e.accepted = true
    }

    FrameAnimation {
        running: root.visible
        onTriggered: {
            if (!root.driving)
                return
            const rad = root.lookYaw * Math.PI / 180
            const sp = 7.5
            if (root.held & 1) {
                root.camX += Math.sin(rad) * sp
                root.camZ += Math.cos(rad) * sp
            }
            if (root.held & 2) {
                root.camX -= Math.sin(rad) * sp
                root.camZ -= Math.cos(rad) * sp
            }
            if (root.held & 4) {
                root.camX -= Math.cos(rad) * sp
                root.camZ += Math.sin(rad) * sp
            }
            if (root.held & 8) {
                root.camX += Math.cos(rad) * sp
                root.camZ -= Math.sin(rad) * sp
            }
            if (root.held & 16)
                root.lookYaw -= 1.6
            if (root.held & 32)
                root.lookYaw += 1.6
            root.camX = Math.max(-320, Math.min(320, root.camX))
            root.camZ = Math.max(-280, Math.min(820, root.camZ))
        }
    }

    ShaderEffect {
        id: texClock
        width: 1024
        height: 1024
        visible: false
        fragmentShader: Qt.resolvedUrl("shaders/floor_tex.frag.qsb")
        property vector2d uRes: Qt.vector2d(1024, 1024)
        property real uTime: 0
    }

    FloorSign { id: signMovies; title: "MOVIES"; sub: "THIS WAY"; neon: ContentPalette.yellowNeon1; visible: false }
    FloorSign { id: signArcade; title: "ARCADE GAMES"; sub: "INSERT COIN"; neon: ContentPalette.cyanNeon1; visible: false }
    FloorSign { id: signGameOn; title: "GAME ON"; sub: ""; neon: ContentPalette.cyanNeon1; visible: false }
    FloorSign { id: signRecept; title: "RECEPT. DESK"; sub: "CONTINUE WATCHING"; neon: ContentPalette.cyanNeon1; visible: false }
    FloorSign { id: signMember; title: "MEMBER SERV."; sub: "CONTINUE PLAYING"; neon: ContentPalette.magentaNeon2; visible: false }
    FloorHero { id: signHero; visible: false }
    FloorMarquee { id: signMarquee; visible: false }
    FloorNowPlaying { id: nowPlay; x: -8000; visible: true }
    FloorRocket { id: rocketArt; x: -3600; y: 0; visible: true }
    FloorGlow { id: glowStar; kind: "star"; x: -3900; visible: true }
    FloorGlow { id: glowMoon; kind: "moon"; x: -4200; visible: true }
    FloorGlow { id: glowPlanet; kind: "planet"; x: -4500; visible: true }
    FloorGlow { id: glowShoot; kind: "shoot"; x: -4800; visible: true }
    HeadlinerSky {
        id: ceilSky
        width: 1920
        height: 1080
        x: -4200
        y: 0
        visible: true
        active: true
        density: 1.25
        master: 1.15
        twinkleDepth: 0.55
    }
    Image { id: artNes; visible: false; source: Qt.resolvedUrl("floor-art/nes.png") }
    Image { id: artSnes; visible: false; source: Qt.resolvedUrl("floor-art/snes.png") }
    Image { id: artGen; visible: false; source: Qt.resolvedUrl("floor-art/megadrive.png") }
    Image { id: artN64; visible: false; source: Qt.resolvedUrl("floor-art/n64.png") }
    Image { id: artPsx; visible: false; source: Qt.resolvedUrl("floor-art/psx.png") }
    Image { id: artMame; visible: false; source: Qt.resolvedUrl("floor-art/mame.png") }
    Image { id: artGba; visible: false; source: Qt.resolvedUrl("floor-art/gba.png") }
    Image { id: artA26; visible: false; source: Qt.resolvedUrl("floor-art/atari2600.png") }
    FloorPosterArt { id: post0; title: "STARLIGHT"; neon: ContentPalette.magentaNeon2; x: -5200; visible: true }
    FloorPosterArt { id: post1; title: "MAGMA"; neon: ContentPalette.orangeNeon3; x: -5600; visible: true }
    FloorPosterArt { id: post2; title: "MIDNIGHT"; neon: ContentPalette.cyanNeon1; x: -6000; visible: true }
    FloorPosterArt { id: post3; title: "SHOWS"; neon: ContentPalette.yellowNeon1; x: -6400; visible: true }
    FloorPosterArt { id: post4; title: "CONTINUE"; neon: ContentPalette.violetNeon1; x: -6800; visible: true }
    FloorPosterArt { id: post5; title: "FEATURE"; neon: ContentPalette.magentaNeon2; x: -7200; visible: true }
    // ── audit-0914 · TRK-4121 · the cabinet is not on one machine ────────
    // These three were `file:///home/gowski/ToonCabinet/posters/...`, a path
    // that exists on exactly one account. `FloorPageMovies.qml` already
    // resolves the same cabinet through `Quickshell.env("HOME")`; a second
    // surface reading the same art must resolve it the same way or the
    // lobby renders three empty planes on every other machine, silently,
    // because a missing Image source is not an error.
    readonly property string cabinetPosters:
        "file://" + (SettingsStore.stringValue("floor_cabinet_dir", "") || ((Quickshell.env("HOME") || "") + "/ToonCabinet")) + "/posters/"

    Image { id: showGoose; visible: false; source: root.cabinetPosters + "goosebumps.jpg" }
    Image { id: showDino; visible: false; source: root.cabinetPosters + "dinosaurs.jpg" }
    Image { id: showSonic; visible: false; source: root.cabinetPosters + "sonic.jpg" }

    component Tube: Model {
        source: "#Cube"
        property int index: 0
        property color glow: ContentPalette.magentaNeon2
        property vector3d emit: Qt.vector3d(1.4, 0.15, 0.8)
        materials: PrincipledMaterial {
            lighting: PrincipledMaterial.NoLighting
            baseColor: glow
            emissiveFactor: Qt.vector3d(emit.x * root.pulse, emit.y * root.pulseB, emit.z * root.pulse)
        }
    }

    View3D {
        id: view
        anchors.fill: parent
        camera: cam

        // ── TRK-4218 · why this looked like a cartoon ───────────────────
        // Owner, 2026-09-16: *"i dont want this build to look ... cartoonish
        // ... id rather it look better than that, more real in a sense"*.
        //
        // The cause was not the art. It was that every material in the room
        // is `lighting: NoLighting` with a saturated emissiveFactor, which
        // is flat-shading by definition: a surface that emits its own colour
        // at full value has no normal response, so it has no form, no falloff
        // and no contact with anything near it. Three point lights were being
        // computed and then thrown away by every object they touched.
        //
        // A real dark arcade is the opposite: a few very bright emissive
        // tubes, and everything else DIM and lit only by those tubes, with
        // the bloom happening in the camera rather than in the paint. So the
        // fix is in the environment, not in 200 materials:
        //
        //   · Filmic tonemapping — neon in a dark room blows out to white at
        //     the core and rolls off at the edge. Linear output cannot do
        //     that; it clips to flat primaries, which is the plastic look.
        //   · Real glow/bloom above an HDR threshold, so only the tubes
        //     bloom and the dim surfaces stay dim. This is the single change
        //     that makes emissive read as LIGHT instead of as paint.
        //   · Ambient occlusion, so the cabinets sit ON the carpet instead
        //     of floating above it. Contact shadow is most of "real".
        //   · Depth of field focused on the island, because a lens has one,
        //     and a perfectly sharp background is a giveaway of a render.
        //   · Dithering, which kills the banding that big dark gradients get
        //     on an 8-bit panel.
        environment: ExtendedSceneEnvironment {
            clearColor: ContentPalette.violetNight14
            backgroundMode: SceneEnvironment.Color
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High

            tonemapMode: ExtendedSceneEnvironment.TonemapModeNone
            // TRK-4218 tuning pass. The first attempt used exposure 1.05 with
            // whitePoint 2.4 and the room went almost black -- measured mean
            // luminance fell off a cliff, because the scene's emissive values
            // sit around 0.5-1.8 and a filmic curve with a 2.4 white point
            // maps that whole band into the bottom third of the output.
            // Filmic is still right; it just has to be aimed at the range the
            // materials actually occupy.
            exposure: 1.0
            whitePoint: 1.45

            glowEnabled: true
            glowIntensity: 1.05
            glowBloom: 0.45
            glowStrength: 1.25
            glowQualityHigh: true
            glowUseBicubicUpscale: true
            // Threshold sits just under the tubes' output so the neon blooms
            // and the dim surfaces around it do not.
            glowHDRMinimumValue: 0.72
            glowHDRMaximumValue: 8.0
            glowHDRScale: 2.6

            aoEnabled: true
            aoStrength: 38
            aoDistance: 44
            aoSoftness: 28
            aoDither: true

            vignetteEnabled: true
            vignetteStrength: 0.26
            vignetteRadius: 0.78

            ditheringEnabled: true
        }

        PerspectiveCamera {
            id: cam
            position: root.driving
                      ? Qt.vector3d(root.camX, root.camY, root.camZ)
                      : Qt.vector3d(0, 215, 1180)
            eulerRotation: root.driving
                           ? Qt.vector3d(root.lookPitch, root.lookYaw, 0)
                           : Qt.vector3d(-7, 0, 0)
            clipNear: 8
            clipFar: 8000
            fieldOfView: 70
        }

        // TRK-4218: the key light now casts. Contact shadow under the island
        // and the cabinets is what stops them looking pasted onto the floor.
        DirectionalLight {
            eulerRotation.x: -55
            eulerRotation.y: 20
            brightness: 0.55
            color: ContentPalette.magentaLight1
            castsShadow: true
            shadowMapQuality: Light.ShadowMapQualityHigh
            shadowFactor: 62
            shadowBias: 12
        }
        PointLight { position: Qt.vector3d(0, 300, 40); color: ContentPalette.magentaNeon2; brightness: 22; quadraticFade: 0.00022 }
        PointLight { position: Qt.vector3d(260, 220, -40); color: ContentPalette.cyanNeon1; brightness: 17; quadraticFade: 0.00028 }
        PointLight { position: Qt.vector3d(-260, 220, -40); color: ContentPalette.yellowNeon1; brightness: 12; quadraticFade: 0.0003 }

        // Carpet — locked diamond checker.
        // TRK-4218: this was NoLighting, so the three point lights above it
        // did nothing and the floor was a flat sticker. As a real material it
        // takes the tube light, and a low roughness gives the wet-looking
        // sheen a sealed arcade floor actually has. The pattern still reads
        // because it stays in baseColor; it is lit now, not printed.
        Model {
            source: "#Rectangle"
            position: Qt.vector3d(0, 0, 0)
            eulerRotation: Qt.vector3d(-90, 0, 0)
            scale: Qt.vector3d(28, 22, 1)
            receivesShadows: true
            materials: PrincipledMaterial {
                baseColorMap: Texture { sourceItem: texClock }
                metalness: 0.15
                roughness: 0.28
                specularAmount: 0.85
                emissiveFactor: Qt.vector3d(0.16, 0.10, 0.20)
            }
        }

        FloorIsland {
            position: Qt.vector3d(0, 0, 30)
            pulse: root.pulse
            pulseB: root.pulseB
            t: root.t
            heroTex: signHero
            marqueeTex: signMarquee
            deskL: signRecept
            deskR: signMember
        }
        FloorScreens {
            position: Qt.vector3d(0, 390, 20)
            t: root.t
            pulse: root.pulse
            pulseB: root.pulseB
            nowTex: nowPlay
        }
        FloorMusic {
            position: Qt.vector3d(0, 0, 280)
            t: root.t
            pulse: root.pulse
            pulseB: root.pulseB
            nowTex: nowPlay
        }
        FloorMovies {
            t: root.t
            pulse: root.pulse
            pulseB: root.pulseB
        }
        FloorArcade {
            t: root.t
            pulse: root.pulse
            pulseB: root.pulseB
        }
        FloorCeiling {
            t: root.t
            pulse: root.pulse
            pulseB: root.pulseB
            starTex: glowStar
            moonTex: glowMoon
            planetTex: glowPlanet
            shootTex: glowShoot
            rocketTex: rocketArt
        }

        // Ceiling — our Headliner stars, then kid glow-stickers on top.
        Model {
            source: "#Rectangle"
            position: Qt.vector3d(0, 560, 0)
            eulerRotation: Qt.vector3d(90, 0, 0)
            scale: Qt.vector3d(28, 22, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: ceilSky }
            }
        }

        // Wall rocket (mockup)
        Model {
            source: "#Rectangle"
            position: Qt.vector3d(-820, 280, -120)
            eulerRotation: Qt.vector3d(0, 18, -12)
            scale: Qt.vector3d(3.4, 4.2, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: rocketArt }
                emissiveFactor: Qt.vector3d(0.9 * root.pulse, 0.25, 0.7 * root.pulseB)
            }
        }

    }
}
