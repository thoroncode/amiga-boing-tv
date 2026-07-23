import AVFoundation

enum SynthKit {
    /// Synthesizes the classic deep "boing": a pitch-dropping tone with a
    /// couple of harmonics and an exponential decay.
    static func makeBoing(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sr = format.sampleRate
        let duration = 0.7
        let frames = AVAudioFrameCount(duration * sr)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return nil
        }
        buffer.frameLength = frames

        let n = Int(frames)
        var phase = 0.0
        var samples = [Float](repeating: 0, count: n)
        var peak: Float = 0
        for i in 0..<n {
            let t = Double(i) / sr
            let freq = 62.0 + 96.0 * exp(-8.0 * t)
            phase += 2.0 * .pi * freq / sr
            let attack = min(t / 0.002, 1.0)
            let env = attack * exp(-4.2 * t)
            var s = sin(phase)
            s += 0.5 * exp(-6.0 * t) * sin(2.0 * phase)
            s += 0.2 * exp(-10.0 * t) * sin(3.0 * phase)
            let value = Float(env * s)
            samples[i] = value
            peak = max(peak, abs(value))
        }
        let scale: Float = peak > 0 ? 0.95 / peak : 1
        for c in 0..<Int(format.channelCount) {
            let out = buffer.floatChannelData![c]
            for i in 0..<n { out[i] = samples[i] * scale }
        }
        return buffer
    }
}
