import Foundation

/// Minimal ProTracker (4-channel "M.K.") module parser.
struct ModFile {
    struct Sample {
        var name = ""
        var length = 0        // bytes
        var finetune = 0      // -8...7
        var volume = 64
        var repeatStart = 0   // bytes
        var repeatLength = 0  // bytes; > 2 means looping
        var data: [Float] = []
    }

    struct Note {
        var period = 0
        var sample = 0
        var effect = 0
        var param = 0
    }

    var title = ""
    var samples: [Sample] = []       // 31 entries, 1-based sample numbers
    var songLength = 0
    var restart = 0
    var order: [Int] = []            // 128 entries
    var patterns: [[[Note]]] = []    // [pattern][row 0..63][channel 0..3]

    init?(data: Data) {
        guard data.count > 1084 else { return nil }
        let magic = String(bytes: data[1080..<1084], encoding: .ascii) ?? ""
        guard ["M.K.", "M!K!", "FLT4", "4CHN"].contains(magic) else { return nil }

        func str(_ range: Range<Int>) -> String {
            let bytes = data[range].prefix { $0 != 0 }
            return String(bytes: bytes, encoding: .ascii) ?? ""
        }
        func word(_ offset: Int) -> Int {
            Int(data[offset]) << 8 | Int(data[offset + 1])
        }

        title = str(0..<20)

        var sampleHeaders: [Sample] = []
        for i in 0..<31 {
            let base = 20 + i * 30
            var s = Sample()
            s.name = str(base..<(base + 22))
            s.length = word(base + 22) * 2
            let ft = Int(data[base + 24] & 0x0F)
            s.finetune = ft > 7 ? ft - 16 : ft
            s.volume = min(Int(data[base + 25]), 64)
            s.repeatStart = word(base + 26) * 2
            s.repeatLength = word(base + 28) * 2
            sampleHeaders.append(s)
        }

        songLength = min(Int(data[950]), 128)
        restart = Int(data[951])
        order = data[952..<1080].map(Int.init)
        if restart >= songLength { restart = 0 }

        let patternCount = (order.prefix(128).max() ?? 0) + 1
        var offset = 1084
        guard data.count >= offset + patternCount * 1024 else { return nil }

        for _ in 0..<patternCount {
            var rows: [[Note]] = []
            for _ in 0..<64 {
                var chans: [Note] = []
                for _ in 0..<4 {
                    let b0 = Int(data[offset]), b1 = Int(data[offset + 1])
                    let b2 = Int(data[offset + 2]), b3 = Int(data[offset + 3])
                    var n = Note()
                    n.period = ((b0 & 0x0F) << 8) | b1
                    n.sample = (b0 & 0xF0) | (b2 >> 4)
                    n.effect = b2 & 0x0F
                    n.param = b3
                    chans.append(n)
                    offset += 4
                }
                rows.append(chans)
            }
            patterns.append(rows)
        }

        for i in 0..<31 {
            var s = sampleHeaders[i]
            let end = min(offset + s.length, data.count)
            if offset < end {
                s.data = data[offset..<end].map { Float(Int8(bitPattern: $0)) / 128.0 }
            }
            s.length = s.data.count
            if s.repeatStart + s.repeatLength > s.length {
                s.repeatLength = max(0, s.length - s.repeatStart)
            }
            offset += sampleHeaders[i].length
            sampleHeaders[i] = s
        }
        samples = sampleHeaders
    }
}

/// ProTracker replayer. `render` is called from the audio thread; all state is
/// touched only there. PAL Paula timing: rate = 3546894.6 / period.
final class ModPlayer {
    private struct Channel {
        var sampleIndex = 0        // 1-based; 0 = none
        var position = 0.0
        var step = 0.0
        var active = false
        var period = 0
        var targetPeriod = 0
        var portaSpeed = 0
        var volume = 0
        var effVolume = 0
        var finetune = 0
        var vibratoPos = 0
        var vibratoSpeed = 0
        var vibratoDepth = 0
        var tremoloPos = 0
        var tremoloSpeed = 0
        var tremoloDepth = 0
        var vibratoDelta = 0.0
        var arpSemitone = 0
        var sampleOffset = 0
        var loopRow = 0
        var loopCount = 0
        var delayedNote: ModFile.Note?
        var effect = 0
        var param = 0
    }

    private let mod: ModFile
    private let sampleRate: Double
    private let gain: Float

    private var channels = [Channel(), Channel(), Channel(), Channel()]
    private var speed = 6
    private var bpm = 125
    private var tick = 0
    private var ticksPerRow = 6
    private var row = 0
    private var orderIndex = 0
    private var samplesUntilTick = 0.0
    private var pendingJumpOrder: Int? = nil
    private var pendingBreakRow: Int? = nil
    private var pendingLoopRow: Int? = nil

    init(module: ModFile, sampleRate: Double, gain: Float = 0.55) {
        self.mod = module
        self.sampleRate = sampleRate
        self.gain = gain
    }

    private var samplesPerTick: Double { sampleRate * 2.5 / Double(bpm) }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        var frame = 0
        while frame < frames {
            if samplesUntilTick <= 0 {
                doTick()
                samplesUntilTick += samplesPerTick
            }
            let run = min(frames - frame, max(1, Int(samplesUntilTick.rounded(.up))))
            mix(left: left + frame, right: right + frame, frames: run)
            samplesUntilTick -= Double(run)
            frame += run
        }
    }

    private func mix(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        for i in 0..<frames {
            left[i] = 0
            right[i] = 0
        }
        for c in 0..<4 {
            var ch = channels[c]
            guard ch.active, ch.sampleIndex > 0 else { continue }
            let sample = mod.samples[ch.sampleIndex - 1]
            guard !sample.data.isEmpty else { continue }
            let looping = sample.repeatLength > 2
            let loopEnd = Double(sample.repeatStart + sample.repeatLength)
            let end = looping ? loopEnd : Double(sample.length)
            let vol = Float(ch.effVolume) / 64.0

            // Amiga: channels 0,3 hard left, 1,2 hard right; soften to 70/30.
            let isLeft = (c == 0 || c == 3)
            let lGain: Float = isLeft ? 0.7 : 0.3
            let rGain: Float = isLeft ? 0.3 : 0.7

            sample.data.withUnsafeBufferPointer { buf in
                for i in 0..<frames {
                    if ch.position >= end {
                        if looping {
                            ch.position = Double(sample.repeatStart) + (ch.position - loopEnd)
                                .truncatingRemainder(dividingBy: Double(sample.repeatLength))
                        } else {
                            ch.active = false
                            break
                        }
                    }
                    let idx = Int(ch.position)
                    let frac = Float(ch.position - Double(idx))
                    let s0 = buf[idx]
                    let nextIdx = idx + 1
                    let s1: Float
                    if nextIdx < Int(end) {
                        s1 = buf[nextIdx]
                    } else if looping {
                        s1 = buf[sample.repeatStart]
                    } else {
                        s1 = 0
                    }
                    let v = (s0 + (s1 - s0) * frac) * vol * gain
                    left[i] += v * lGain
                    right[i] += v * rGain
                    ch.position += ch.step
                }
            }
            channels[c] = ch
        }
    }

    // MARK: - Sequencer

    private func doTick() {
        if tick == 0 {
            processRow()
        } else {
            for c in 0..<4 { processTickEffect(channel: c) }
        }
        for c in 0..<4 { updateStep(channel: c) }
        tick += 1
        if tick >= ticksPerRow {
            tick = 0
            advanceRow()
        }
    }

    private func advanceRow() {
        ticksPerRow = speed
        if let loopRow = pendingLoopRow {
            row = loopRow
            pendingLoopRow = nil
            return
        }
        if pendingJumpOrder != nil || pendingBreakRow != nil {
            orderIndex = pendingJumpOrder ?? (orderIndex + 1)
            row = pendingBreakRow ?? 0
            pendingJumpOrder = nil
            pendingBreakRow = nil
        } else {
            row += 1
            if row >= 64 {
                row = 0
                orderIndex += 1
            }
        }
        if row >= 64 { row = 0 }
        if orderIndex >= mod.songLength {
            orderIndex = mod.restart
        }
    }

    private func currentNote(_ c: Int) -> ModFile.Note {
        let patternIndex = mod.order[orderIndex]
        guard patternIndex < mod.patterns.count else { return ModFile.Note() }
        return mod.patterns[patternIndex][row][c]
    }

    private func trigger(_ c: Int, note: ModFile.Note) {
        var ch = channels[c]
        ch.period = note.period
        ch.position = 0
        ch.vibratoPos = 0
        ch.tremoloPos = 0
        ch.active = true
        if note.effect == 0x9 {
            var offset = note.param << 8
            if offset == 0 { offset = ch.sampleOffset }
            ch.sampleOffset = offset
            ch.position = Double(offset)
            if ch.sampleIndex > 0 {
                let sample = mod.samples[ch.sampleIndex - 1]
                if offset >= sample.length { ch.position = Double(max(0, sample.length - 2)) }
            }
        }
        channels[c] = ch
    }

    private func processRow() {
        for c in 0..<4 {
            let note = currentNote(c)
            var ch = channels[c]
            ch.effect = note.effect
            ch.param = note.param
            ch.arpSemitone = 0
            ch.vibratoDelta = 0
            ch.delayedNote = nil

            if note.sample > 0 && note.sample <= 31 {
                ch.sampleIndex = note.sample
                let sample = mod.samples[note.sample - 1]
                ch.volume = sample.volume
                ch.finetune = sample.finetune
            }
            channels[c] = ch

            if note.period > 0 {
                if note.effect == 0x3 || note.effect == 0x5 {
                    channels[c].targetPeriod = note.period
                } else if note.effect == 0xE && (note.param >> 4) == 0xD && (note.param & 0x0F) > 0 {
                    channels[c].delayedNote = note
                } else {
                    trigger(c, note: note)
                }
            }

            processRowEffect(channel: c, note: note)
            channels[c].effVolume = channels[c].volume
        }
    }

    private func processRowEffect(channel c: Int, note: ModFile.Note) {
        var ch = channels[c]
        let x = note.param >> 4
        let y = note.param & 0x0F
        switch note.effect {
        case 0x3:
            if note.param > 0 { ch.portaSpeed = note.param }
        case 0x4:
            if x > 0 { ch.vibratoSpeed = x }
            if y > 0 { ch.vibratoDepth = y }
        case 0x7:
            if x > 0 { ch.tremoloSpeed = x }
            if y > 0 { ch.tremoloDepth = y }
        case 0xB:
            pendingJumpOrder = note.param
            pendingBreakRow = pendingBreakRow ?? 0
        case 0xC:
            ch.volume = min(note.param, 64)
        case 0xD:
            let target = x * 10 + y
            pendingBreakRow = target < 64 ? target : 0
        case 0xE:
            switch x {
            case 0x1: ch.period = max(113, ch.period - y)
            case 0x2: ch.period = min(856, ch.period + y)
            case 0x5: ch.finetune = y > 7 ? y - 16 : y
            case 0x6:
                if y == 0 {
                    ch.loopRow = row
                } else {
                    if ch.loopCount == 0 {
                        ch.loopCount = y
                        pendingLoopRow = ch.loopRow
                    } else {
                        ch.loopCount -= 1
                        if ch.loopCount > 0 { pendingLoopRow = ch.loopRow }
                    }
                }
            case 0xA: ch.volume = min(64, ch.volume + y)
            case 0xB: ch.volume = max(0, ch.volume - y)
            case 0xC: if y == 0 { ch.volume = 0 }
            case 0xE: ticksPerRow = speed * (y + 1)
            default: break
            }
        case 0xF:
            if note.param > 0 {
                if note.param < 32 { speed = note.param; ticksPerRow = speed } else { bpm = note.param }
            }
        default:
            break
        }
        channels[c] = ch
    }

    private func processTickEffect(channel c: Int) {
        var ch = channels[c]
        let x = ch.param >> 4
        let y = ch.param & 0x0F
        switch ch.effect {
        case 0x0:
            if ch.param > 0 {
                switch tick % 3 {
                case 1: ch.arpSemitone = x
                case 2: ch.arpSemitone = y
                default: ch.arpSemitone = 0
                }
            }
        case 0x1:
            ch.period = max(113, ch.period - ch.param)
        case 0x2:
            ch.period = min(856, ch.period + ch.param)
        case 0x3:
            tonePortamento(&ch)
        case 0x4:
            vibrato(&ch)
        case 0x5:
            tonePortamento(&ch)
            volumeSlide(&ch, x: x, y: y)
        case 0x6:
            vibrato(&ch)
            volumeSlide(&ch, x: x, y: y)
        case 0x7:
            tremolo(&ch)
        case 0xA:
            volumeSlide(&ch, x: x, y: y)
        case 0xE:
            switch x {
            case 0x9:
                if y > 0 && tick % y == 0 {
                    ch.position = 0
                    ch.active = true
                }
            case 0xC:
                if tick == y { ch.volume = 0 }
            case 0xD:
                if tick == y, let note = ch.delayedNote {
                    channels[c] = ch
                    trigger(c, note: note)
                    return
                }
            default:
                break
            }
        default:
            break
        }
        if ch.effect != 0x7 { ch.effVolume = ch.volume }
        channels[c] = ch
    }

    private func tonePortamento(_ ch: inout Channel) {
        guard ch.targetPeriod > 0 else { return }
        if ch.period < ch.targetPeriod {
            ch.period = min(ch.period + ch.portaSpeed, ch.targetPeriod)
        } else if ch.period > ch.targetPeriod {
            ch.period = max(ch.period - ch.portaSpeed, ch.targetPeriod)
        }
    }

    private func volumeSlide(_ ch: inout Channel, x: Int, y: Int) {
        if x > 0 {
            ch.volume = min(64, ch.volume + x)
        } else {
            ch.volume = max(0, ch.volume - y)
        }
    }

    private static let sineTable: [Int] = [
        0, 24, 49, 74, 97, 120, 141, 161, 180, 197, 212, 224, 235, 244, 250, 253,
        255, 253, 250, 244, 235, 224, 212, 197, 180, 161, 141, 120, 97, 74, 49, 24
    ]

    private func vibrato(_ ch: inout Channel) {
        let pos = ch.vibratoPos & 63
        let value = Self.sineTable[pos & 31] * ch.vibratoDepth / 128
        ch.vibratoDelta = Double(pos < 32 ? value : -value)
        ch.vibratoPos = (ch.vibratoPos + ch.vibratoSpeed) & 63
    }

    private func tremolo(_ ch: inout Channel) {
        let pos = ch.tremoloPos & 63
        let value = Self.sineTable[pos & 31] * ch.tremoloDepth / 64
        ch.effVolume = max(0, min(64, ch.volume + (pos < 32 ? value : -value)))
        ch.tremoloPos = (ch.tremoloPos + ch.tremoloSpeed) & 63
    }

    private func updateStep(channel c: Int) {
        var ch = channels[c]
        guard ch.period > 0 else {
            ch.step = 0
            channels[c] = ch
            return
        }
        var period = Double(ch.period) + ch.vibratoDelta
        period *= pow(2.0, -Double(ch.finetune) / 96.0)
        if ch.arpSemitone > 0 {
            period *= pow(2.0, -Double(ch.arpSemitone) / 12.0)
        }
        period = max(period, 27.0)
        let rate = 3546894.6 / period
        ch.step = rate / sampleRate
        channels[c] = ch
    }
}
