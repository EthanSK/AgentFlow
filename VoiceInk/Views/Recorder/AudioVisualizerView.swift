// Draws the live spectrum or microphone history and the recorder's idle/processing indicators in one
// stable control-row slot. Active bars use measured audio, not a clock. — GPT-6.1 Sol
import SwiftUI

/// Ethan’s live spectrum changes in place as he speaks. The optional scrolling
/// waveform keeps the original measured 100 ms slices. Neither uses a separate
/// clock, decorative ripple or random motion. — GPT-6.3 Astra
struct AudioVisualizer: View {
    let audioMeter: AudioMeter
    let color: Color
    let isActive: Bool
    let fillsAvailableWidth: Bool
    /// Lets hosted renders exercise the Reduce Motion branch without changing the user's
    /// system setting, as RecorderCaptureOutline does. Real panels leave it nil.
    /// — Claude Opus 5.5
    let reduceMotionForPreview: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    init(
        audioMeter: AudioMeter, color: Color, isActive: Bool,
        fillsAvailableWidth: Bool = false, reduceMotionForPreview: Bool? = nil
    ) {
        self.audioMeter = audioMeter
        self.color = color
        self.isActive = isActive
        self.fillsAvailableWidth = fillsAvailableWidth
        self.reduceMotionForPreview = reduceMotionForPreview
    }

    var body: some View {
        // Recorder publishes at most one meter per 33 ms tick, observed only by this small
        // status subtree. Never give the waveform its own timeline or animation clock: an
        // independent 60 Hz waveform clock plus broad card invalidation caused verified
        // recorder lag (LEARNINGS, 2026-07-31). One Canvas also replaces fifteen bar views
        // that were re-diffed on every tick of every mirrored panel. — Claude Opus 5.5
        let slidesWithCapturedAudio = !(reduceMotionForPreview ?? systemReduceMotion)
        Canvas { context, size in
            // Canvas already has the size assigned by the control row. Avoid
            // publishing geometry back into the recorder or its transcript.
            let bars = AudioVisualizerLayout.bars(
                for: isActive ? audioMeter : .silent, width: size.width,
                slidesWithCapturedAudio: slidesWithCapturedAudio
            )
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            for bar in bars {
                context.fill(
                    Path(roundedRect: bar.frame, cornerRadius: bar.frame.width / 2),
                    with: .color(color.opacity(bar.opacity))
                )
            }
        }
        .frame(width: fillsAvailableWidth ? nil : AudioVisualizerLayout.width, height: AudioVisualizerLayout.height)
        .frame(maxWidth: fillsAvailableWidth ? .infinity : nil)
        .accessibilityHidden(true)
    }
}

/// Bar geometry for `AudioVisualizer`. It is a pure function so tests can prove the
/// drawing depends only on the measured meter and the width the row already gave it.
/// Extra width shows older slices, keeping 3 pt bars and at least 2 pt spacing.
enum AudioVisualizerLayout {
    struct Bar: Equatable {
        let frame: CGRect
        let opacity: Double
    }

    /// Bars ordered left to right, oldest first. The newest bar is the slice still being
    /// captured. It sits at the right edge so new sound shows on the next tick, and it
    /// grows as louder audio arrives inside its slice. While sliding, the whole strip
    /// moves left by the captured fraction of that slice, so finishing a slice continues
    /// the motion instead of jumping. Reduce Motion keeps every bar on a whole slot and
    /// steps once per finished slice. — Claude Opus 5.5
    static func bars(
        for meter: AudioMeter, width: CGFloat = AudioVisualizerLayout.width, slidesWithCapturedAudio: Bool
    ) -> [Bar] {
        guard width.isFinite, width > 0 else { return [] }
        if let levels = meter.spectrum { return spectrumBars(levels, width: width) }
        let historyLimit = MicrophoneLevelHistory.completedSliceCount
        // Keep the render bounded even if a future layout offers a very wide slot.
        let pitch = max(barPitch, (width + barSpacing) / CGFloat(historyLimit))
        let visibleCount = min(historyLimit, Int(ceil(width / pitch)))
        let inkWidth = min(barWidth, width)
        let slide = slidesWithCapturedAudio ? CGFloat(unitInterval(meter.currentSliceProgress)) : 0

        var bars: [Bar] = []
        bars.reserveCapacity(visibleCount + 1)
        for age in (0...visibleCount).reversed() {
            let index = meter.levels.count - 1 - age
            guard index >= 0 else { continue }
            let level = CGFloat(unitInterval(Double(meter.levels[index])))
            // Ethan asked for empty sound before the first sound to be blank. Silent
            // slices take up time so earlier speech still moves, but they draw no ink.
            guard level > 0 else { continue }
            let x = width - inkWidth - (CGFloat(age) + slide) * pitch
            // Older slices have slid fully past the left edge.
            guard x + inkWidth > 0 else { continue }
            let barHeight = minimumBarHeight + level * (height - minimumBarHeight)
            // Faint measured sound stays dim. The oldest bars fade into the left edge.
            let loudness = quietOpacity + (loudOpacity - quietOpacity) * Double(level)
            let pastFade = min(1, max(minimumPastFade, Double((x + barWidth / 2) / pastFadeWidth)))
            bars.append(Bar(
                frame: CGRect(x: x, y: (height - barHeight) / 2, width: inkWidth, height: barHeight),
                opacity: loudness * pastFade
            ))
        }
        return bars
    }

    /// Keep the full voice range in view even on the smallest Notch mirror.
    /// Group adjacent bands on narrow panels. Dots mark a quiet, live input.
    private static func spectrumBars(_ levels: [Float], width: CGFloat) -> [Bar] {
        guard !levels.isEmpty else { return [] }
        let count = max(1, Int(min(CGFloat(levels.count), (width + 1) / 3.6)))
        let pitch = width / CGFloat(count)
        let ink = min(3, pitch * 0.55)
        return (0..<count).map { i in
            let low = i * levels.count / count
            let high = (i + 1) * levels.count / count
            let value = unitInterval(Double(levels[low..<high].max() ?? 0))
            let h = ink + (height - ink) * CGFloat(value)
            return Bar(frame: CGRect(x: (CGFloat(i) + 0.5) * pitch - ink / 2,
                                     y: (height - h) / 2, width: ink, height: h),
                       opacity: 0.26 + 0.74 * min(1, value * 1.55))
        }
    }

    static let barCount = 15
    static let barWidth: CGFloat = 3
    static let barSpacing: CGFloat = 2
    /// The shortest visible bar is for faint measured sound above the display floor. — GPT-6.2 Sol
    static let minimumBarHeight: CGFloat = 4
    static let height: CGFloat = 28
    static var barPitch: CGFloat { barWidth + barSpacing }
    static var width: CGFloat { CGFloat(barCount) * barPitch - barSpacing }

    static let quietOpacity = 0.4
    static let loudOpacity = 0.95
    /// The left three slots fade into the past. — Claude Opus 5.5
    static var pastFadeWidth: CGFloat { barPitch * 3 }
    static let minimumPastFade = 0.2

    /// Clamps to 0...1 and treats a non-finite value as silence. — Claude Opus 5.5
    private static func unitInterval(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}

// MARK: - Processing Status Display

struct ProcessingStatusDisplay: View {
    enum Mode: Equatable {
        case transcribing
        case enhancing
    }

    let mode: Mode
    let showsNoPaste: Bool

    // “Won’t paste” describes delivery. The same recording can still be
    // transcribing after a new one takes the main controls. — GPT-6.3 Astra
    init?(state: RecordingState, disposition: RecordingCompletionDisposition) {
        switch state {
        case .transcribing: mode = .transcribing
        case .enhancing: mode = .enhancing
        default: return nil
        }
        showsNoPaste = disposition == .clipboardOnly
    }

    private var label: LocalizedStringKey {
        switch mode {
        case .transcribing: return "Transcribing"
        case .enhancing:    return "Enhancing"
        }
    }

    private var animationSpeed: Double {
        switch mode {
        case .transcribing: return 0.18
        case .enhancing:    return 0.22
        }
    }

    private var title: some View {
        Text(label)
            .foregroundColor(.white)
            .font(.system(size: MiniRecorderLayoutMetrics.processingFontSize, weight: .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    var body: some View {
        Group {
            if showsNoPaste {
                HStack(spacing: 6) {
                    ProcessingIndicator(color: .white.opacity(0.86))
                        .accessibilityHidden(true)
                    VStack(spacing: 0) {
                        title
                        ClipboardOnlyLabel()
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(spacing: 4) {
                    title
                    ProgressAnimation(color: .white, animationSpeed: animationSpeed)
                }
            }
        }
        .frame(height: 28) // matches AudioVisualizer maxHeight to prevent layout shift
    }
}

struct ClipboardOnlyLabel: View {
    var body: some View {
        let reason = RecorderNoPasteFeedback.Reason.clipboardOnly
        HStack(spacing: 3) {
            Image(systemName: reason.symbol).accessibilityHidden(true)
            Text(reason.title)
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(RecorderContextColor.noPaste)
        .fixedSize(horizontal: true, vertical: false)
    }
}
