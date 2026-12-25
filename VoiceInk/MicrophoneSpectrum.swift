// Ethan's “frequency spectrum” for the live recorder. One short window of the
// same mono samples as the WAV, shared by all panels. — GPT-6.3 Astra
import Accelerate
import Foundation

enum SpectrumPreference {
    static let key = "ShowLiveFrequencySpectrum"
    static let enabledByDefault = true

    static func enabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? enabledByDefault
    }
}

/// The audio callback copies at most 32 ms of already converted mono PCM. It
/// never waits for the display, allocates storage, or runs a transform. Missing
/// a display frame must never delay a recording. — GPT-6.3 Astra
final class SpectrumSamples {
    static let sampleRate = 16_000.0
    static let capacity = 512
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

/// Called once per existing 33 ms meter tick, outside the capture lock. A Hann
/// window limits leakage. Neighbouring bands share bin power so a changing
/// pitch moves continuously across the row. No automatic gain or time animation.
final class MicrophoneSpectrum {
    static let bandCount = 80
    private static let power: vDSP_Length = 10
    private static let size = 1 << Int(power)
    private let setup: FFTSetup
    private let window: [Float]
    private let positions: [Float]
    private var pcm = [Int16](repeating: 0, count: SpectrumSamples.capacity)
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var previous = [Float](repeating: 0, count: bandCount)

    init?() {
        guard let setup = vDSP_create_fftsetup(Self.power, FFTRadix(kFFTRadix2)) else { return nil }
        self.setup = setup
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                             count: SpectrumSamples.capacity, isHalfWindow: false)
        // Expand the lower, closely spaced voice harmonics. The capture sink is 16 kHz.
        let nyquist = Float(SpectrumSamples.sampleRate / 2)
        positions = (0..<(Self.size / 2)).map { i in
            let hz = Float(i) * nyquist / Float(Self.size / 2)
            return Float(Self.bandCount - 1) * log1p(hz / 430) / log1p(nyquist / 430)
        }
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func measure(_ source: SpectrumSamples, elapsed: TimeInterval) -> [Float]? {
        guard source.take(into: &pcm) else { return nil }
        // Silence is a stable row of dots. Don't keep animating between words.
        real.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        imaginary.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        vDSP_vflt16(pcm, 1, &real, 1, vDSP_Length(pcm.count))
        var rms: Float = 0
        vDSP_rmsqv(real, 1, &rms, vDSP_Length(pcm.count))
        guard rms > 32768 * pow(10, MicrophoneLevelScale.silenceFloorDecibels / 20) else {
            previous = [Float](repeating: 0, count: Self.bandCount)
            return previous
        }
        real.withUnsafeMutableBufferPointer { re in
            vDSP_vmul(re.baseAddress!, 1, window, 1, re.baseAddress!, 1, vDSP_Length(window.count))
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, Self.power, FFTDirection(FFT_FORWARD))
            }
        }
        var energy = [Float](repeating: 0, count: Self.bandCount)
        // One-sided power, accounting for the Hann window's mean square (3/8).
        let scale = 2 / (Float(Self.size * pcm.count) * 0.375 * 32768 * 32768)
        for i in 2..<positions.count {
            let power = (real[i] * real[i] + imaginary[i] * imaginary[i]) * scale
            let lower = Int(positions[i])
            let mix = positions[i] - Float(lower)
            energy[lower] += power * (1 - mix)
            energy[min(lower + 1, Self.bandCount - 1)] += power * mix
        }
        let decay = exp(-Float(elapsed) / 0.065)
        for i in energy.indices {
            let db = 10 * log10(max(energy[i], 1e-12))
            let level = min(1, max(0, (db + 66) / 50))
            let eased = max(level, previous[i] * decay)
            previous[i] = eased < 0.01 ? 0 : eased
        }
        return previous
    }
}
