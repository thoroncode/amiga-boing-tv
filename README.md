# Amiga Boing for Apple TV

The classic 1984 Amiga boing ball demo, reborn as a tvOS app: a red/white
checkered sphere with the authentic tilted spin axis bounces over an SMPTE
broadcast color-bar test pattern, panning "boing" included.

Background music is an Amiga ProTracker module played by a replayer written in
Swift (`AmigaBoing/ModPlayer.swift`) — parsing, Paula-style channel mixing, and
the classic effect commands, rendered live through an `AVAudioSourceNode`.
The boing sound is synthesized at launch; there are no binary audio assets in
the app.

Everything on screen is generated in code too: the SMPTE bars and the ball
texture are drawn with CoreGraphics at startup, and the ball is a SceneKit
sphere animated by a tiny fixed-apex bounce simulation.

## Building

Open `AmigaBoing.xcodeproj` in Xcode 16 or newer and build the `AmigaBoing`
target for tvOS 17+.

The music module is **not** included in this repository (it is not mine to
redistribute). The app expects a 4-channel ProTracker module at
`AmigaBoing/ELYSIUM.MOD`; the original is "Elysium" by Jester (Volker Tripp)
of Sanity, available from The Mod Archive and Aminet. Any 4-channel `M.K.`
module dropped in at that path (and referenced in the Resources build phase)
will play.

## Structure

- `AmigaBoing/BoingSceneView.swift` — SceneKit scene, bounce physics, spin
- `AmigaBoing/ModPlayer.swift` — ProTracker MOD parser + replayer
- `AmigaBoing/BoingAudio.swift` — AVAudioEngine wiring, boing trigger
- `AmigaBoing/SynthKit.swift` — boing synthesis
- `AmigaBoing/TestPattern.swift` — SMPTE color bars
- `AmigaBoing/BallTexture.swift` — checker texture and shadow sprite
