// Ethan's “frequency spectrum” for the live recorder. One short window of the
// same mono samples as the WAV, shared by all panels. — GPT-6.3 Astra
// Finer voice detail, finite release and measured afterglow by Claude Opus 5.6.
import Accelerate
import Foundation

enum SpectrumPreference {
    static let key = "ShowLiveFrequencySpectrum"
    static let enabledByDefault = true

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? enabledByDefault
    }
}

/// The audio callback copies at most 64 ms of already converted mono PCM. It
/// never waits for the display, allocates storage, or runs a transform. Missing
/// a display frame must never delay a recording. — GPT-6.3 Astra
final class SpectrumSamples {
    static let sampleRate = 16_000.0
    /// 64 ms separates the harmonics of a low voice, which 32 ms blurred together.
    /// An ordinary callback is shorter than this, so it copies no more than before.
    /// — Claude Opus 5.6
    static let capacity = 1_024
    private let lock = NSLock()
    private var ring = [Int16](repeating: 0, count: capacity)
    private var end = 0
    private var fresh = false

    func offer(_ input: UnsafePointer<Int16>, count: Int) {
        guard count > 0, lock.try() else { return }
        defer { lock.unlock() }
        let n = min(count, Self.capacity)
        let first = min(n, Self.capacity - end)
        let source = input.advanced(by: count - n)
        ring.withUnsafeMutableBufferPointer { storage in
            guard let start = storage.baseAddress else { return }
            start.advanced(by: end).update(from: source, count: first)
            if first < n { start.update(from: source.advanced(by: first), count: n - first) }
        }
        end = (end + n) % Self.capacity
        fresh = true
    }

    func take(into output: inout [Int16]) -> Bool {
        guard output.count == Self.capacity else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard fresh else { return false }
        fresh = false
        // The ring is zeroed before capture. A short first read is left padded.
        let split = Self.capacity - end
        ring.withUnsafeBufferPointer { storage in
            output.withUnsafeMutableBufferPointer { result in
                guard let src = storage.baseAddress, let dst = result.baseAddress else { return }
                dst.update(from: src.advanced(by: end), count: split)
                if end > 0 { dst.advanced(by: split).update(from: src, count: end) }
            }
        }
        return true
    }

    func reset() {
        lock.lock()
        ring.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        end = 0
        fresh = false
        lock.unlock()
    }
}

/// One measured tick, low to high voice frequencies, in display levels 0...1.
/// Every mirrored panel draws this same frame. — Claude Opus 5.6
struct SpectrumFrame: Equatable, Sendable {
    /// The sound in each band now. It rises at once and falls to an exact zero.
    var levels: [Float]
    /// The recent peak of the same band, falling more slowly. It is never below
    /// `levels` and never above a level the microphone reached, so the soft shape
    /// behind the voice is measured sound and not decoration.
    var afterglow: [Float]

    static let resting = SpectrumFrame(
        levels: [Float](repeating: 0, count: MicrophoneSpectrum.bandCount),
        afterglow: [Float](repeating: 0, count: MicrophoneSpectrum.bandCount)
    )

    var isResting: Bool {
        levels.allSatisfy { $0 == 0 } && afterglow.allSatisfy { $0 == 0 }
    }
}

/// How a level falls after its sound stops: an exponential plus a constant slope.
/// The exponential alone creeps for a long time near zero, which kept the row
/// twitching between words. The slope makes it land. This is the exact solution
/// for the captured time, so a late tick falls as far as several punctual ones.
/// — Claude Opus 5.6
private struct SpectrumRelease {
    private static let slopePerSecond: Float = 1
    private let keep: Float
    private let drop: Float

    init(seconds: Float, timeConstant: Float) {
        keep = exp(-seconds / timeConstant)
        drop = Self.slopePerSecond * timeConstant * (1 - keep)
    }

    func callAsFunction(_ level: Float) -> Float {
        let next = level * keep - drop
        return next < MicrophoneSpectrum.smallestLevel ? 0 : next
    }
}

/// Called once per existing 33 ms meter tick, outside the capture lock. Neighbouring
/// bands share bin power so a changing pitch moves continuously across the row. The
/// scale is fixed: no automatic gain, clock or invented movement.
/// — GPT-6.3 Astra; Claude Opus 5.6
final class MicrophoneSpectrum {
    /// Enough for a separate column across the expanded card at the default HUD size.
    static let bandCount = 216
    /// The row holds voice only: below the lowest speaking pitch is rumble, and the
    /// 16 kHz capture has little above the hiss of an “s”.
    static let voiceRange: ClosedRange<Float> = 75...7_500
    fileprivate static let smallestLevel: Float = 0.01

    /// Expands the lower, closely spaced voice harmonics.
    private static let pitchBend: Float = 430
    private static let floorDecibels: Float = -66
    private static let rangeDecibels: Float = 50
    private static let power: vDSP_Length = 11
    private static let size = 1 << Int(power)
    /// The quiet check keeps listening to the newest 32 ms only, so neither the first
    /// syllable nor the following silence waits for the longer window.
    private static let gateLength = SpectrumSamples.capacity / 2

    private let setup: FFTSetup
    private let window: [Float]
    private let scale: Float
    /// Band edges in transform bins, where bin i covers i..<i + 1.
    private let edges: [Float]
    private let lift: [Float]
    private var pcm = [Int16](repeating: 0, count: SpectrumSamples.capacity)
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var bins = [Float](repeating: 0, count: size / 2)
    private var measured = [Float](repeating: 0, count: bandCount)
    private var frame = SpectrumFrame.resting

    init?() {
        guard let setup = vDSP_create_fftsetup(Self.power, FFTRadix(kFFTRadix2)) else { return nil }
        self.setup = setup

        // A long rise and a short fall. The peak stays 16 ms behind the newest sample,
        // exactly where the former symmetric 32 ms window had it, while the long rise
        // gives about twice the frequency detail. A symmetric 64 ms window would have
        // bought that detail by reacting later. — Claude Opus 5.6
        let count = SpectrumSamples.capacity
        let fall = count / 4
        let rise = count - fall
        let window: [Float] = (0..<count).map { i in
            let part = i < rise ? Float(i) / Float(rise) : Float(count - i) / Float(fall)
            return 0.5 - 0.5 * cos(Float.pi * part)
        }
        self.window = window
        // One-sided power, accounting for the window's own energy.
        var windowEnergy: Float = 0
        vDSP_svesq(window, 1, &windowEnergy, vDSP_Length(count))
        scale = 2 / (Float(Self.size) * windowEnergy * 32_768 * 32_768)

        let binHz = Float(SpectrumSamples.sampleRate) / Float(Self.size)
        edges = (0...Self.bandCount).map { band in
            Self.hz(at: Float(band) / Float(Self.bandCount)) / binHz + 0.5
        }
        // Speech loses energy steadily towards high frequencies, which left consonants
        // almost flat. A fixed 3 dB per octave is the usual analyser weighting. It is
        // the same for every sound, so louder still always draws taller.
        lift = (0..<Self.bandCount).map { band in
            let centre = Self.hz(at: (Float(band) + 0.5) / Float(Self.bandCount))
            return 3 * max(0, log2(centre / 400))
        }
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// Where a frequency sits across the row: 0 at the left edge, 1 at the right.
    static func position(ofHz hz: Float) -> Float {
        let low = log1p(voiceRange.lowerBound / pitchBend)
        let high = log1p(voiceRange.upperBound / pitchBend)
        return (log1p(hz / pitchBend) - low) / (high - low)
    }

    private static func hz(at position: Float) -> Float {
        let low = log1p(voiceRange.lowerBound / pitchBend)
        let high = log1p(voiceRange.upperBound / pitchBend)
        return pitchBend * expm1(low + position * (high - low))
    }

    func measure(_ source: SpectrumSamples, elapsed: TimeInterval) -> SpectrumFrame? {
        guard source.take(into: &pcm) else { return nil }
        let hasSound = analyse()
        // Once settled, silence is a stable row of dots. Equal frames are not
        // republished, so nothing redraws between words.
        if !hasSound, frame.isResting { return frame }
        // The voice drops within 0.2 s of its sound ending and the afterglow within
        // 0.4 s: long enough to see a syllable's shape, gone before the next phrase.
        let seconds = Float(max(0, elapsed))
        let fall = SpectrumRelease(seconds: seconds, timeConstant: 0.075)
        let fade = SpectrumRelease(seconds: seconds, timeConstant: 0.2)
        for band in 0..<Self.bandCount {
            let level = hasSound ? measured[band] : 0
            frame.levels[band] = max(level, fall(frame.levels[band]))
            frame.afterglow[band] = max(level, fade(frame.afterglow[band]))
        }
        return frame
    }

    /// Measures the newest window into `measured`. Returns false for a quiet input.
    private func analyse() -> Bool {
        real.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        imaginary.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        vDSP_vflt16(pcm, 1, &real, 1, vDSP_Length(pcm.count))
        var rms: Float = 0
        let gateStart = pcm.count - Self.gateLength
        real.withUnsafeBufferPointer { samples in
            vDSP_rmsqv(samples.baseAddress! + gateStart, 1, &rms, vDSP_Length(Self.gateLength))
        }
        guard rms > 32_768 * pow(10, MicrophoneLevelScale.silenceFloorDecibels / 20) else { return false }

        real.withUnsafeMutableBufferPointer { re in
            vDSP_vmul(re.baseAddress!, 1, window, 1, re.baseAddress!, 1, vDSP_Length(window.count))
            imaginary.withUnsafeMutableBufferPointer { im in
                bins.withUnsafeMutableBufferPointer { power in
                    var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                    vDSP_fft_zip(setup, &split, 1, Self.power, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, power.baseAddress!, 1, vDSP_Length(power.count))
                }
            }
        }
        for band in 0..<Self.bandCount {
            let lower = edges[band]
            let upper = edges[band + 1]
            var total: Float = 0
            var bin = Int(lower)
            while Float(bin) < upper {
                let overlap = min(upper, Float(bin + 1)) - max(lower, Float(bin))
                total += bins[bin] * overlap
                bin += 1
            }
            let decibels = 10 * log10(max(total * scale, 1e-12)) + lift[band]
            let level = min(1, max(0, (decibels - Self.floorDecibels) / Self.rangeDecibels))
            measured[band] = level < Self.smallestLevel ? 0 : level
        }
        return true
    }
}
