import AVFoundation

/// Audio engine: plays the bundled Amiga module (ELYSIUM.MOD by Jester) via a
/// ProTracker replayer feeding an AVAudioSourceNode, plus a synthesized boing
/// triggered on wall/floor hits.
final class BoingAudio {
    private let engine = AVAudioEngine()
    private let boingPlayer = AVAudioPlayerNode()
    private var sourceNode: AVAudioSourceNode?
    private var modPlayer: ModPlayer?
    private let queue = DispatchQueue(label: "boing.audio")
    private var boingBuffer: AVAudioPCMBuffer?
    private var ready = false
    private var lastBoing: TimeInterval = 0

    init() {
        queue.async { [self] in
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback)
                try session.setActive(true)

                guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2) else {
                    NSLog("BoingAudio: could not create format")
                    return
                }

                if let url = Bundle.main.url(forResource: "ELYSIUM", withExtension: "MOD"),
                   let data = try? Data(contentsOf: url),
                   let mod = ModFile(data: data) {
                    let player = ModPlayer(module: mod, sampleRate: format.sampleRate)
                    modPlayer = player
                    let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
                        guard buffers.count >= 2,
                              let lRaw = buffers[0].mData, let rRaw = buffers[1].mData else {
                            return noErr
                        }
                        player.render(left: lRaw.assumingMemoryBound(to: Float.self),
                                      right: rRaw.assumingMemoryBound(to: Float.self),
                                      frames: Int(frameCount))
                        return noErr
                    }
                    engine.attach(node)
                    engine.connect(node, to: engine.mainMixerNode, format: format)
                    sourceNode = node
                    NSLog("BoingAudio: loaded MOD '%@' (%d patterns, %d positions)",
                          mod.title, mod.patterns.count, mod.songLength)
                } else {
                    NSLog("BoingAudio: ELYSIUM.MOD missing or unparseable")
                }

                engine.attach(boingPlayer)
                engine.connect(boingPlayer, to: engine.mainMixerNode, format: format)
                boingBuffer = SynthKit.makeBoing(format: format)

                try engine.start()
                boingPlayer.volume = 1.0
                ready = true
                NSLog("BoingAudio: engine running")
            } catch {
                NSLog("BoingAudio: setup failed: \(error)")
            }
        }
    }

    /// Called from the SceneKit render thread; pan follows the ball (-1...1).
    func playBoing(pan: Float) {
        queue.async { [self] in
            guard ready, let buffer = boingBuffer else { return }
            let now = CACurrentMediaTime()
            guard now - lastBoing > 0.06 else { return }
            lastBoing = now
            boingPlayer.pan = max(-0.8, min(0.8, pan * 0.8))
            boingPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
            boingPlayer.play()
        }
    }
}
