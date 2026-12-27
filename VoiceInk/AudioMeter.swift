// The microphone meter shares one measured snapshot across the Mini and Notch
// panels. The spectrum and the loudness history use the existing 33 ms
// recording tick. Neither indicates that speech was recognized. — GPT-6.3 Astra
import Foundation

/// All recorder mirrors share this snapshot. The loudness history runs oldest first and
/// is always present while recording: with the spectrum on it is the trail behind the
/// live sound, and with it off it is the whole waveform. Live spectrum bars are low to
/// high. — GPT-6.3 Astra; Claude Opus 5.6
struct AudioMeter: Equatable, Sendable {
    /// Display levels in 0...1, oldest first: `MicrophoneLevelHistory.completedSliceCount`
    /// finished slices, then the slice still being captured. — Claude Opus 5.5
    let levels: [Float]
    /// How much of the newest slice has been captured, in 0...1. The waveform slides by
    /// this fraction of a bar, so its motion follows captured audio time, not a clock.
    /// — Claude Opus 5.5
    let currentSliceProgress: Double
    /// The live spectrum tick, or nil while the volume history is shown alone.
    var spectrum: SpectrumFrame? = nil
    /// The highlight or screenshot colour that showed while each of `levels` was heard, in
    /// the same order. Empty when no visible sound has one. Every mirror reads these, so
    /// they all agree on which words a gesture landed on. — Claude Opus 5.6
    var marks: [RecorderWaveformTint] = []

    /// Fresh capture, input at/below the quiet floor and microphone-off typing use this
    /// zero-level state. Silence carries no slide progress, so equal quiet ticks do not
    /// redraw every panel. Actual room noise above the floor remains visible. — GPT-6.1 Sol, GPT-6.2 Sol
    static let silent = AudioMeter(
        levels: Array(repeating: 0, count: MicrophoneLevelHistory.completedSliceCount + 1),
        currentSliceProgress: 0
    )

    /// Nothing sounds now and nothing is still travelling left.
    var isSilent: Bool { spectrum?.isResting != false && levels.allSatisfy { $0 == 0 } }
}

/// The one bounded record of recent microphone loudness that Recorder keeps for all
/// mirrored panels. Captured audio is cut into fixed slices of audio time; the trail
/// follows the mean level and standalone bars keep the peak. Memory stays at `completedSliceCount`
/// slices plus the one being filled, however long the recording runs. Main actor only
/// (Recorder's meter tick). — Claude Opus 5.5
struct MicrophoneLevelHistory: Equatable, Sendable {
    /// The widest recorder can show 16 seconds of bars or eight seconds of spectrum trail. Narrow
    /// mirrors use the recent suffix of this same fixed-size history.
    static let completedSliceCount = 160
    /// 100 ms keeps syllables (roughly 150–300 ms) visibly apart.
    /// One-tick (33 ms) slices scrolled too fast to read, and
    /// longer slices merged neighbouring words into one block. — Claude Opus 5.5
    static let sliceDuration: TimeInterval = 0.1

    enum Style: Sendable { case bars, spectrumTrail }
    private let style: Style
    private let sliceLength: TimeInterval

    init(style: Style = .bars) {
        self.style = style
        // More points per syllable in the trail. Standalone bars keep their
        // original speed and peak response. — GPT-6.3 Astra
        sliceLength = style == .spectrumTrail ? Self.sliceDuration / 2 : Self.sliceDuration
    }

    private var completedRing = Array(
        repeating: Float(0), count: MicrophoneLevelHistory.completedSliceCount
    )
    private var nextCompletedIndex = 0
    private(set) var currentLevel: Float = 0
    private(set) var currentDuration: TimeInterval = 0
    /// Each slice's gesture colour, in the same places as `completedRing`. A finished slice
    /// is never written again, which is why a later gesture can't repaint earlier speech.
    /// — Claude Opus 5.6
    private var completedMarks = Array(
        repeating: RecorderWaveformTint(), count: MicrophoneLevelHistory.completedSliceCount
    )
    private var currentMark = RecorderWaveformTint()
    /// Loudness heard so far in the current slice, times how long it lasted.
    private var currentSound: Double = 0

    var completedLevels: [Float] { oldestFirst(completedRing) }

    private func oldestFirst<Value>(_ ring: [Value]) -> [Value] {
        var values: [Value] = []
        values.reserveCapacity(Self.completedSliceCount + 1)
        values.append(contentsOf: ring[nextCompletedIndex...])
        values.append(contentsOf: ring[..<nextCompletedIndex])
        return values
    }

    /// Adds one measured window in capture order. Returns false when the window holds no
    /// audio, because no buffer arrived since the last tick (a stalled device or a closing
    /// capture). The caller then keeps the previous frame instead of inventing motion.
    /// — Claude Opus 5.5
    ///
    /// `end` is when the window's last sound was captured. Working back from it colours
    /// each part by its own time, so even a late read leaves the words before a gesture
    /// alone. — Claude Opus 5.6
    @discardableResult
    mutating func append(_ window: MicrophoneLevelWindow, endingAt end: Date = .distantPast,
                         pulses: RecorderWaveformPulses = RecorderWaveformPulses()) -> Bool {
        guard window.duration.isFinite, window.duration > 0 else { return false }
        let level = MicrophoneLevelScale.displayLevel(forDecibels: window.rmsDecibels)
        // A long window (the first read after a slow hardware start, or a busy main
        // thread) spans several slices. Its single measured level fills each of them:
        // detail finer than the window was never measured, so none is invented. Anything
        // older than one full history would scroll away anyway, which also bounds this
        // loop for an arbitrarily long window. — Claude Opus 5.5
        // Keep the fractional slice phase when discarding old full slices after a
        // coalesced read. Simply clamping the duration loses real captured-audio time.
        // Found and fixed by GPT-6.1 Sol.
        let retainedDuration = sliceLength * Double(Self.completedSliceCount + 1)
        var remaining = min(window.duration, retainedDuration
            + window.duration.truncatingRemainder(dividingBy: sliceLength))
        while remaining > Self.durationTolerance {
            let used = min(remaining, sliceLength - currentDuration)
            switch style {
            case .bars:
                currentLevel = max(currentLevel, level)
            case .spectrumTrail:
                // A tick can overlap two slices. Weight the part that belongs to
                // each so a tiny overlap doesn't repeat an entire peak. — GPT-6.3 Astra
                let weight = Float(used / (currentDuration + used))
                currentLevel += (level - currentLevel) * weight
            }
            currentDuration += used
            remaining -= used
            // Colour belongs to sound. Weighting it by loudness means a screenshot taken
            // just after a word, or in silence, marks nothing. — Claude Opus 5.6
            let sound = Double(level) * used
            if sound > 0 {
                currentSound += sound
                let heardAt = end.addingTimeInterval(-remaining - used / 2)
                currentMark = currentMark.blended(with: pulses.tint(at: heardAt), share: sound / currentSound)
            }
            if currentDuration >= sliceLength - Self.durationTolerance {
                completedRing[nextCompletedIndex] = currentLevel
                completedMarks[nextCompletedIndex] = currentMark
                nextCompletedIndex = (nextCompletedIndex + 1) % Self.completedSliceCount
                currentLevel = 0
                currentDuration = 0
                currentMark = RecorderWaveformTint()
                currentSound = 0
            }
        }
        return true
    }

    /// The snapshot every panel draws. — Claude Opus 5.5
    var meter: AudioMeter {
        guard currentLevel > 0 || completedRing.contains(where: { $0 > 0 }) else { return .silent }
        var levels = completedLevels
        levels.append(currentLevel)
        var marks: [RecorderWaveformTint] = []
        if currentMark.amount > 0 || completedMarks.contains(where: { $0.amount > 0 }) {
            marks = oldestFirst(completedMarks)
            marks.append(currentMark)
        }
        return AudioMeter(
            levels: levels,
            currentSliceProgress: min(1, max(0, currentDuration / sliceLength)),
            marks: marks
        )
    }

    /// Absorbs floating-point drift when 33 ms windows are summed into slices.
    /// — Claude Opus 5.5
    private static let durationTolerance: TimeInterval = 1e-9
}

/// Maps measured loudness to bar height, linearly in decibels, which is how hearing
/// judges loudness. Equal decibel steps give equal height steps. The scale is fixed on
/// purpose: an automatic gain or adaptive noise floor would draw the same voice at
/// different heights from moment to moment and could lift room noise into lively bars.
/// The old waveform's `pow(0.7)` boost over a −60 dBFS floor is what made quiet rooms
/// look busy. — Claude Opus 5.5
enum MicrophoneLevelScale {
    /// Quiet rooms usually measure −60 to −55 dBFS RMS at a sensible input gain, so they
    /// draw flat. Real but faint sound above this, such as a fan or typing, draws small.
    /// — Claude Opus 5.5
    static let silenceFloorDecibels: Float = -54
    /// Loud close speech. Louder input, including clipping, stays at full height.
    /// — Claude Opus 5.5
    static let fullScaleDecibels: Float = -12

    /// 0 at or below the silence floor, 1 at or above full scale. — Claude Opus 5.5
    static func displayLevel(forDecibels decibels: Float) -> Float {
        guard !decibels.isNaN else { return 0 }
        let fraction = (decibels - silenceFloorDecibels) / (fullScaleDecibels - silenceFloorDecibels)
        return min(1, max(0, fraction))
    }
}

/// Everything the microphone captured between two meter reads, as one energy
/// measurement. — Claude Opus 5.5
struct MicrophoneLevelWindow: Equatable, Sendable {
    /// Seconds of captured audio covered. Zero when no buffer arrived. — Claude Opus 5.5
    let duration: TimeInterval
    /// RMS over every captured frame in the window, in dBFS. — Claude Opus 5.5
    let rmsDecibels: Float

    static let empty = MicrophoneLevelWindow(
        duration: 0,
        rmsDecibels: MicrophoneLevelAccumulator.silenceDecibels
    )
}

/// Sums captured energy on the audio thread until the meter tick drains it.
///
/// Found by Ethan. Fixed by Claude Opus 5.5. The old meter kept only the newest buffer's
/// level. A 33 ms tick therefore saw about one 10 ms buffer in three and could miss a short
/// syllable completely. This holds three scalars under CoreAudioRecorder's existing
/// `meterLock`: no allocation, logging or dispatch on the real-time thread. — Claude Opus 5.5
struct MicrophoneLevelAccumulator: Sendable {
    /// Matches CoreAudioRecorder's reset meter value. — Claude Opus 5.5
    static let silenceDecibels: Float = -160

    private(set) var squareSum: Double = 0
    private(set) var frameCount = 0
    private(set) var duration: TimeInterval = 0

    /// Adds one captured buffer's summed squared samples, measured from the same dominant
    /// channel CoreAudioRecorder writes to the WAV. A malformed buffer adds neither energy
    /// nor time. — Claude Opus 5.5
    mutating func addBuffer(squareSum bufferSquareSum: Double, frameCount bufferFrameCount: Int, sampleRate: Double) {
        guard bufferFrameCount > 0, sampleRate.isFinite, sampleRate > 0,
              bufferSquareSum.isFinite, bufferSquareSum >= 0 else { return }
        let bufferDuration = Double(bufferFrameCount) / sampleRate
        guard bufferDuration.isFinite, bufferDuration > 0 else { return }
        squareSum += bufferSquareSum
        frameCount += bufferFrameCount
        duration += bufferDuration
    }

    /// Energy-weighted RMS over every added frame. Uses the same −120 dBFS digital-silence
    /// limit as CoreAudioRecorder's per-buffer meter. — Claude Opus 5.5
    var window: MicrophoneLevelWindow {
        guard frameCount > 0 else { return .empty }
        let rms = (squareSum / Double(frameCount)).squareRoot()
        return MicrophoneLevelWindow(
            duration: duration,
            rmsDecibels: Float(20 * log10(max(rms, 0.000001)))
        )
    }
}
