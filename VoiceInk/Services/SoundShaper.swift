import Accelerate
@preconcurrency import AVFoundation

/// Gives a start or stop sound the length its recording calls for.
///
/// Gongs stop early with a fade. Short sounds play quicker or slower at the same pitch,
/// because cutting a two-note chime would lose its second note. — Claude Opus 5.6
enum SoundShaper {
    enum Shape: Equatable, Sendable { case gong(most: TimeInterval), cue }

    /// A new WAV, or nil when the sound already fits. — Claude Opus 5.6
    static func wav(from url: URL, as shape: Shape, for length: SoundLength) throws -> Data? {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate, natural = Double(file.length) / rate
        guard rate > 0, natural > 0, natural <= 60 else { return nil }
        switch shape {
        case .gong(let most):
            guard let (seconds, fade) = length.gong(natural: natural, most: most) else { return nil }
            var sound = try samples(in: file, count: Int(seconds * rate))
            fadeOut(&sound, over: Int(fade * rate))
            return pcm16(sound, rate: rate)
        case .cue:
            let factor = length.cue(natural: natural) / natural
            // Too small a change to hear.
            guard abs(factor - 1) > 0.02 else { return nil }
            return pcm16(resized(try samples(in: file, count: Int(file.length)), rate: rate, by: factor), rate: rate)
        }
    }

    private static func samples(in file: AVAudioFile, count: Int) throws -> [[Float]] {
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                       frameCapacity: AVAudioFrameCount(count)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer, frameCount: AVAudioFrameCount(count))
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return (0..<Int(file.processingFormat.channelCount)).map {
            Array(UnsafeBufferPointer(start: data[$0], count: Int(buffer.frameLength)))
        }
    }

    /// The smooth curve Gong Room uses for Codex sends, so neither end of it clicks.
    static func fadeOut(_ sound: inout [[Float]], over frames: Int) {
        let count = sound[0].count, length = min(max(1, frames), count)
        let curve = (0..<length).map { step in
            let left = Float(length - step) / Float(length)
            return left * left * (3 - 2 * left)
        }
        for channel in sound.indices {
            sound[channel].replaceSubrange((count - length)..., with: vDSP.multiply(sound[channel][(count - length)...], curve))
        }
    }

    /// Copies the original samples and now and then steps back or forward to a matching
    /// part of the wave, which keeps the pitch. It never repeats or skips an attack,
    /// because a doubled click sounds broken. — Claude Opus 5.6
    static func resized(_ sound: [[Float]], rate: Double, by factor: Double) -> [[Float]] {
        // Match the wave in the loudest channel. Adding them together could cancel out a wide
        // stereo sound and leave nothing to match.
        guard let guide = sound.max(by: { vDSP.sumOfSquares($0) < vDSP.sumOfSquares($1) }) else { return sound }
        let count = guide.count
        // Chosen by comparing the spectrum, attacks and length of 130 short cues with their
        // originals. Shorter blends sounded rougher and longer ones changed the length less.
        let blend = Int(rate * 0.014), reach = Int(rate * 0.012)
        guard factor > 0, factor != 1, blend >= 8, count > 4 * blend else { return sound }
        let attackFrames = sound.flatMap { Self.attacks(in: $0, block: blend / 2) }.sorted()

        var output = sound.map { _ in [Float]() }
        var from = 0
        while from < count {
            let made = output[0].count
            let ideal = Int(Double(made) / factor)
            let behind = from - ideal
            if abs(behind) > reach, from + 2 * blend < count {
                // Going past the ideal place leaves a longer run of untouched samples before
                // the next splice.
                let bounds = Self.clear(from, blend, attackFrames, count)
                let lower, upper: Int
                if behind > 0 {
                    lower = max(ideal - reach, from - 5 * reach / 2, bounds.lowerBound)
                    upper = min(lower + 3 * reach / 2, from - reach / 2)
                } else {
                    upper = min(ideal + reach, from + 5 * reach / 2, bounds.upperBound)
                    lower = max(upper - 3 * reach / 2, from + reach / 2)
                }
                if lower < upper, let to = bestMatch(for: from, in: lower...upper, guide, blend) {
                    for channel in sound.indices {
                        for step in 0..<blend {
                            let part = Float(step) / Float(blend), weight = part * part * (3 - 2 * part)
                            output[channel].append(sound[channel][from + step] * (1 - weight)
                                                   + sound[channel][to + step] * weight)
                        }
                    }
                    from = to + blend
                    continue
                }
            }
            let end = min(count, from + blend / 2)
            for channel in sound.indices { output[channel] += sound[channel][from..<end] }
            from = end
        }
        return output
    }

    /// Where the sound suddenly gets louder.
    private static func attacks(in channel: [Float], block: Int) -> [Int] {
        let levels = stride(from: 0, to: channel.count, by: block).map {
            vDSP.rootMeanSquare(channel[$0..<min($0 + block, channel.count)])
        }
        let floor = (levels.max() ?? 0) * 0.05
        return levels.indices.filter { $0 > 0 && levels[$0] > floor && levels[$0] > 1.6 * levels[$0 - 1] }.map { $0 * block }
    }

    /// The places a splice at `from` can go without playing an attack twice or missing one.
    private static func clear(_ from: Int, _ blend: Int, _ attacks: [Int], _ count: Int) -> ClosedRange<Int> {
        let earlier = attacks.last { $0 <= from + blend } ?? 0
        let later = attacks.first { $0 > from + blend } ?? count
        return min(earlier + blend / 2, from)...max(from, min(later, count) - 2 * blend)
    }

    private static func bestMatch(for from: Int, in range: ClosedRange<Int>, _ guide: [Float], _ blend: Int) -> Int? {
        guard range.lowerBound >= 0, range.upperBound + blend <= guide.count, range.count > blend / 4 else { return nil }
        let target = guide[from..<from + blend]
        let scores = vDSP.correlate(guide[range.lowerBound..<range.upperBound + blend], withKernel: target)
        var best: (at: Int, score: Float)?
        for (offset, score) in scores.enumerated() {
            let at = range.lowerBound + offset
            let energy = vDSP.sumOfSquares(guide[at..<at + blend])
            let match = score / (energy + 1e-9).squareRoot()
            if best == nil || match > best!.score { best = (at, match) }
        }
        return best?.at
    }

    private static func pcm16(_ sound: [[Float]], rate: Double) -> Data {
        let channels = sound.count, bytes = sound[0].count * channels * 2
        var wav = Data(capacity: 44 + bytes)
        func add(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        add(UInt32(36 + bytes))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(channels))
        add(UInt32(rate))
        add(UInt32(rate) * UInt32(channels * 2))
        add(UInt16(channels * 2))
        add(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        add(UInt32(bytes))
        // Convert each channel at once. Appending a sample at a time was the slowest step.
        var mixed = [Int16](repeating: 0, count: sound[0].count * channels)
        for (index, channel) in sound.enumerated() {
            let whole = vDSP.floatingPointToInteger(vDSP.multiply(32767, vDSP.clip(channel, to: -1...1)),
                                                    integerType: Int16.self, rounding: .towardNearestInteger)
            for frame in whole.indices { mixed[frame * channels + index] = whole[frame].littleEndian }
        }
        mixed.withUnsafeBytes { wav.append(contentsOf: $0) }
        return wav
    }
}
