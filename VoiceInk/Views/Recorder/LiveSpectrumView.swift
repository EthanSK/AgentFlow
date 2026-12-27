// Ethan's voice as one instrument. On the right is the sound being said now, spread from
// low to high frequency. At its low end it turns into a trail of measured loudness that
// moves left. AudioVisualizer shows it in the recorder's control row; Recorder measures
// both once for every mirrored panel. — Claude Opus 5.6
import SwiftUI

/// A fine comb of columns around one centre line. Each has a white core for legibility
/// and takes its frequency's colour only as it grows, so a quiet voice is a small white
/// ripple and a full one opens into colour. Behind it, the band's own recent peak sinks
/// back in that colour, which leaves the shape of a syllable visible as it ends.
///
/// Ethan asked for the trail because “the live spectrum bit is the part that's at the
/// front”. Both halves share one comb, so nothing marks where one becomes the other.
/// The columns themselves never move. The shape of each word travels left through them,
/// which keeps every edge on a whole pixel, and it cools from white to blue as it goes.
/// — Claude Opus 5.6
///
/// A highlight or screenshot colours the sound now, then fades from it. The words said
/// meanwhile keep that colour all the way left, so he can see what he was saying at the
/// time. — Claude Opus 5.6
///
/// Edges stay sharp: Ethan removed blur and colour bleeding from the recorder outline.
/// The recorder's existing meter tick also lets a gesture tint fade in silence.
/// Reduce Motion omits the afterglow, steps the trail once per finished slice and holds
/// a still colour. — GPT-6.3 Astra; Claude Opus 5.6
struct LiveSpectrumView: View {
    let spectrum: SpectrumFrame
    let core: Color
    let showsAfterglow: Bool
    /// The colour of the sound now. The trail's own colours arrive with `past`.
    var waveformTint = RecorderWaveformTint()
    /// Nil only for a frame measured without a history. It then keeps the whole row.
    var past: RecentLoudness? = nil
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        // Reads the assigned geometry and hands nothing back to the row or transcript.
        // The Canvas itself must sit on whole pixels too: aligning only its contents
        // left a fractional layer that softened the recorder outline (LEARNINGS,
        // 2026-11-24). — Claude Opus 5.6
        GeometryReader { geometry in
            let pixels = LiveSpectrumPixels(
                localSize: geometry.size, frame: geometry.frame(in: .global), displayScale: displayScale
            )
            Canvas { context, size in
                draw(in: &context, size: size, pixels: pixels)
            }
            .frame(width: pixels.bounds.width, height: pixels.bounds.height)
            .offset(x: pixels.bounds.minX, y: pixels.bounds.minY)
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, pixels: LiveSpectrumPixels) {
        let columns = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: showsAfterglow,
                                                 past: past)
        guard !columns.isEmpty else { return }
        // One resolved gradient per tint, shared by every column of that colour. It spans
        // the whole slot, so height alone decides how much colour a column reaches.
        var voice: [GraphicsContext.Shading] = []
        var glow: [GraphicsContext.Shading] = []
        let inks = RecorderWaveformTint.Inks(in: context.environment)
        let white = RecorderContextSweep.components(of: core, in: context.environment)
        let paint = waveformTint.paint(with: inks)
        let centre = paint?.core(white) ?? core
        for (index, base) in LiveSpectrumTint.colors.enumerated() {
            let tint = paint?.mix(LiveSpectrumTint.components[index]) ?? base
            voice.append(context.resolve(Self.ink(tip: tint, centre: centre, height: size.height)))
            glow.append(context.resolve(GraphicsContext.Shading.color(tint)))
        }
        // The trail's inks resolve as its columns need them: usually six, and only a few
        // more for each gesture still on its way left.
        var trail: [TrailInk: GraphicsContext.Shading] = [:]
        for column in columns {
            let tint = column.mark ?? waveformTint
            let ink: GraphicsContext.Shading
            if column.isPast {
                let key = TrailInk(step: column.tint, tint: tint.rounded)
                if let known = trail[key] {
                    ink = known
                } else {
                    ink = context.resolve(Self.trailInk(key, white: white, inks: inks, height: size.height))
                    trail[key] = ink
                }
            } else {
                ink = voice[column.tint]
            }
            let radius = column.live.width / 2
            if let afterglow = column.afterglow {
                context.opacity = tint.lifted(column.afterglowOpacity)
                context.fill(Path(roundedRect: afterglow, cornerRadius: radius), with: glow[column.tint])
            }
            context.opacity = tint.lifted(column.liveOpacity)
            context.fill(Path(roundedRect: column.live, cornerRadius: radius), with: ink)
        }
    }

    private struct TrailInk: Hashable {
        let step: Int
        let tint: RecorderWaveformTint
    }

    /// The first unmarked ink is exactly the lowest band's, so the colour has no seam. A
    /// gesture's ink hardly cools, so those words are still easy to pick out near the edge.
    private static func trailInk(_ key: TrailInk, white: RecorderNeonSpectrum.Components,
                                 inks: RecorderWaveformTint.Inks, height: CGFloat) -> GraphicsContext.Shading {
        let base = LiveSpectrumTint.components[key.step]
        let cooled = RecorderContextSweepPaint.mix(white, base, LiveSpectrumTint.cooling(at: key.step))
        if let paint = key.tint.paint(with: inks) {
            return ink(tip: paint.mix(base), centre: paint.core(cooled), height: height)
        }
        return ink(tip: LiveSpectrumTint.colors[key.step],
                   centre: Color(.sRGB, red: cooled.red, green: cooled.green, blue: cooled.blue), height: height)
    }

    private static func ink(tip: Color, centre: Color, height: CGFloat) -> GraphicsContext.Shading {
        let gradient = Gradient(stops: [
            Gradient.Stop(color: tip, location: 0.20),
            Gradient.Stop(color: centre, location: 0.45),
            Gradient.Stop(color: centre, location: 0.55),
            Gradient.Stop(color: tip, location: 0.80)
        ])
        return .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: height))
    }
}

/// The measured loudness that the trail shows, read by age: 0 is the sound now, and 1 is
/// one 50 ms slice ago. Each slice keeps its own measured level at its centre and eases
/// to its neighbour, so a word keeps its shape as it passes from column to column.
/// Nothing is drawn louder than it was, and only newly captured audio moves it.
/// — Claude Opus 5.6
struct RecentLoudness {
    /// Oldest first, exactly as `AudioMeter` carries them.
    private let levels: [Float]
    private let marks: [RecorderWaveformTint]
    private let newest: Int
    /// How much of the newest slice has been captured, which is how far the past has moved.
    private let captured: CGFloat

    init?(_ meter: AudioMeter, slidesWithCapturedAudio: Bool) {
        guard !meter.levels.isEmpty else { return nil }
        // A slice that has captured nothing yet is not a silence. Counting it dropped the
        // front of the trail to zero for one tick, at slice boundaries.
        let progress = meter.currentSliceProgress
        let hasOpenSlice = progress.isFinite && progress > 0
        levels = meter.levels
        marks = meter.marks
        newest = meter.levels.count - (hasOpenSlice ? 1 : 2)
        // Reduce Motion gives every slice its full width, so the trail holds still until
        // the next slice begins.
        captured = hasOpenSlice && slidesWithCapturedAudio ? CGFloat(min(1, progress)) : 1
    }

    func level(at age: CGFloat) -> CGFloat { sound(at: age).level }

    /// The loudness at an age and the gesture colour it was heard in. Between two slices
    /// each brings its colour in proportion to its sound, so silence beside a word never
    /// changes that word's colour. — Claude Opus 5.6
    func sound(at age: CGFloat) -> (level: CGFloat, mark: RecorderWaveformTint) {
        let (first, share) = slices(at: age)
        let near = level(ofSlice: first)
        let far = level(ofSlice: first + 1)
        let loudness = near + (far - near) * share
        guard !marks.isEmpty, loudness > 0 else { return (loudness, RecorderWaveformTint()) }
        let older = Double(far * share / loudness)
        return (loudness, mark(ofSlice: first).blended(with: mark(ofSlice: first + 1), share: older))
    }

    /// The slice at an age, and how far the next older one has eased in.
    private func slices(at age: CGFloat) -> (first: Int, share: CGFloat) {
        let newestCentre = captured / 2
        guard age.isFinite, age > newestCentre else { return (0, 0) }
        let nextCentre = captured + 0.5
        if age < nextCentre {
            return (0, LiveSpectrumLayout.eased((age - newestCentre) / (nextCentre - newestCentre)))
        }
        let older = min(age - nextCentre, CGFloat(levels.count))
        let whole = older.rounded(.down)
        return (Int(whole) + 1, LiveSpectrumLayout.eased(older - whole))
    }

    private func level(ofSlice age: Int) -> CGFloat {
        let index = newest - age
        guard levels.indices.contains(index), levels[index].isFinite else { return 0 }
        return CGFloat(min(1, max(0, levels[index])))
    }

    private func mark(ofSlice age: Int) -> RecorderWaveformTint {
        let index = newest - age
        return marks.indices.contains(index) ? marks[index] : RecorderWaveformTint()
    }
}

/// The part of the slot that covers whole display pixels after HUD scaling. Horizontal
/// and vertical density differ because the Notch also squeezes this row to the menu bar.
/// — Claude Opus 5.6
struct LiveSpectrumPixels: Equatable {
    /// Display pixels per recorder point.
    let density: CGSize
    /// In recorder points, relative to the assigned slot.
    let bounds: CGRect

    init(localSize: CGSize, frame: CGRect, displayScale: CGFloat) {
        func fit(_ length: CGFloat, from start: CGFloat, to end: CGFloat)
            -> (density: CGFloat, origin: CGFloat, length: CGFloat) {
            let density = length > 0 ? (end - start) * displayScale / length : 0
            guard density.isFinite, density > 0 else { return (1, 0, 0) }
            // The tolerance keeps an edge already on a pixel from losing one to rounding.
            let first = (start * displayScale - 0.001).rounded(.up)
            let last = (end * displayScale + 0.001).rounded(.down)
            return (density, (first - start * displayScale) / density, max(0, last - first) / density)
        }
        let x = fit(localSize.width, from: frame.minX, to: frame.maxX)
        let y = fit(localSize.height, from: frame.minY, to: frame.maxY)
        density = CGSize(width: x.density, height: y.density)
        bounds = CGRect(x: x.origin, y: y.origin, width: x.length, height: y.length)
    }
}

/// Column geometry as a pure function of the measured frame and its pixels, so tests can
/// prove that nothing else moves the drawing. — Claude Opus 5.6
enum LiveSpectrumLayout {
    struct Column: Equatable {
        let live: CGRect
        let liveOpacity: Double
        /// Present only while the recent peak stands visibly clear of the voice.
        let afterglow: CGRect?
        let afterglowOpacity: Double
        /// Index into `LiveSpectrumTint.colors`. In the trail it is a cooling step.
        let tint: Int
        /// True for recent loudness, false for a frequency in the sound now.
        let isPast: Bool
        /// The gesture colour this past sound was heard in, which may be none. Nil where a
        /// column shows the input now: the live bands and the dots that lead into them.
        var mark: RecorderWaveformTint? = nil
    }

    /// The finest comb that still keeps a clear black gap at every HUD size.
    static let targetPitch: CGFloat = 2
    static let maximumInk: CGFloat = 3
    static let quietOpacity = 0.26
    static let afterglowOpacity = 0.5

    /// The sound now gets this many points plus a share of the row. It holds about two
    /// thirds of the compact 73 pt slot, where detail is scarce, and eases towards 40% as
    /// the row widens. A slot too narrow for both belongs to the sound now.
    static let nowBase: CGFloat = 18
    static let nowShare: CGFloat = 0.4
    /// 60 pt per second, stretching only when all eight seconds fit.
    static let pointsPerSlice: CGFloat = 3
    /// Taper quiet speech more than loud peaks so words stay distinct as
    /// they trail away from the live bands. — GPT-6.3 Astra
    private static func trailHeight(_ amplitude: CGFloat) -> CGFloat {
        amplitude * (0.5 + 0.5 * amplitude)
    }
    /// How far each side reaches across the join, at most. Narrow rows use a share.
    static let restReach: CGFloat = 24
    static let bendReach: CGFloat = 12
    /// Fainter than this shows nothing on black, so it is not drawn.
    static let faintestOpacity = 0.01

    /// Keeps the full voice range in view on every panel. A narrow one shows the loudest
    /// of adjacent bands and never drops one. A wide one never draws more columns than
    /// were measured. Dots mark a quiet, live input.
    ///
    /// With `past`, the spectrum moves to the right of the same comb and the measured
    /// loudness continues it to the left, oldest first. — Claude Opus 5.6
    static func columns(for spectrum: SpectrumFrame, in pixels: LiveSpectrumPixels,
                        showsAfterglow: Bool, past: RecentLoudness? = nil) -> [Column] {
        let size = pixels.bounds.size
        let density = pixels.density
        let bands = min(spectrum.levels.count, spectrum.afterglow.count)
        let room = (size.width * density.width).rounded()
        guard bands > 0, room >= 1, size.height > 0 else { return [] }
        let share: CGFloat = (nowBase * density.width + nowShare * room).rounded()
        let nowRoom = past == nil ? room : min(room, share)

        // Ethan wanted finer detail. A 2 pt pitch leaves room for 36 columns in
        // the compact 73 pt recorder on Retina. Once all bands fit, widen their
        // spacing. Rounding the pitch up instead removed 36 columns in a single
        // step as the window grew from 540 to 541 pt. Snap each edge only once.
        // — GPT-6.3 Astra
        let pitch = max(2, (targetPitch * density.width).rounded(), nowRoom / CGFloat(bands))
        let maxInk = min(pitch.rounded(.down) - 1, (maximumInk * density.width).rounded())
        let ink = min(room, max(1, min((pitch * 0.64).rounded(), maxInk)))
        let count = max(1, min(bands, 1 + Int((nowRoom - ink) / pitch)))
        let pastCount = past == nil ? 0 : max(0, 1 + Int((room - ink) / pitch) - count)
        let start = max(0, (room - CGFloat(pastCount + count - 1) * pitch - ink) / 2)
        let width = ink / density.width
        let step = pitch / density.width

        // Rest on whole pixel rows, so the row of dots between words is crisp and even.
        let dot = ink / density.height
        let rows = size.height * density.height
        let midY = (((rows - ink) / 2).rounded(.down) + ink / 2) / density.height
        let reach = max(dot, 2 * min(midY, size.height - midY))
        func bar(_ value: CGFloat, at position: Int) -> CGRect {
            let x = (start + CGFloat(position) * pitch).rounded(.down) / density.width
            let height = dot + (reach - dot) * value
            return CGRect(x: x, y: midY - height / 2, width: width, height: height)
        }

        var columns: [Column] = []
        columns.reserveCapacity(pastCount + count)
        var loudness: CGFloat = 0
        if let past, pastCount > 0 {
            loudness = trailHeight(past.level(at: 0))
            let length = CGFloat(pastCount) * step
            let rest = min(restReach, length * 0.36)
            let sliceWidth = max(pointsPerSlice, length / CGFloat(MicrophoneLevelHistory.completedSliceCount))
            for position in 0..<pastCount {
                let distance: CGFloat = (CGFloat(pastCount - position) - 0.5) * step
                let age: CGFloat = distance / length
                let heard = past.sound(at: distance / sliceWidth)
                let amplitude = heard.level
                let level = trailHeight(amplitude) * (1 - age * age * 0.28)
                // The live input's dots dissolve over the join. Beyond it silence draws
                // nothing: Ethan asked for quiet history to be blank, and the black
                // between words is also what makes their movement plain.
                let dots: Double = quietOpacity * Double(1 - eased(distance / rest))
                let sound: Double = dots + (1 - dots) * Double(min(1, amplitude * 2))
                // The oldest sound has faded to nothing by the time it reaches the edge.
                let presence: CGFloat = 1 - age
                let opacity: Double = sound * Double(presence)
                guard opacity >= faintestOpacity else { continue }
                columns.append(Column(
                    live: bar(level, at: position),
                    liveOpacity: opacity,
                    afterglow: nil,
                    afterglowOpacity: 0,
                    tint: min(LiveSpectrumTint.coolingSteps - 1, Int(age * CGFloat(LiveSpectrumTint.coolingSteps))),
                    isPast: true,
                    mark: amplitude > 0 ? heard.mark : nil
                ))
            }
        }

        let bend = min(bendReach, CGFloat(count) * step * 0.15)
        for index in 0..<count {
            let group = (index * bands / count)..<((index + 1) * bands / count)
            // The lowest few columns lean up towards the loudness beside them, so a high
            // voice or a hiss, which leaves those bands empty, still runs into its trail
            // instead of stopping at a notch. A band is never drawn below its own level.
            let lean: CGFloat = 1 - eased((CGFloat(index) + 0.5) * step / bend)
            let level = max(peak(of: spectrum.levels, in: group), loudness * lean)
            let recent = max(level, peak(of: spectrum.afterglow, in: group))
            let live = bar(level, at: pastCount + index)
            let peakBar = bar(recent, at: pastCount + index)
            columns.append(Column(
                live: live,
                liveOpacity: quietOpacity + (1 - quietOpacity) * Double(min(1, level * 2)),
                afterglow: showsAfterglow && peakBar.height - live.height > 0.5 ? peakBar : nil,
                // Fades as it sinks, so it dissolves into the dots without a last blink.
                afterglowOpacity: afterglowOpacity * Double(min(1, recent * 2.5)),
                tint: index * LiveSpectrumTint.colors.count / count,
                isPast: false
            ))
        }
        return columns
    }

    /// A slow start and a slow landing between 0 and 1.
    static func eased(_ fraction: CGFloat) -> CGFloat {
        CGFloat(RecorderContextSweep.smoothstep(Double(fraction)))
    }

    /// The loudest measured band, in 0...1. A NaN never compares greater, so it is silent.
    private static func peak(of values: [Float], in group: Range<Int>) -> CGFloat {
        var loudest: Float = 0
        for band in group where values[band] > loudest { loudest = values[band] }
        return CGFloat(min(1, loudest))
    }
}

/// Colour marks frequency, from violet for the body of a voice to sea-glass for its
/// hiss. It is the recorder outline's own palette, held still and limited to its cool
/// half: red, amber and yellow stay free for Stop, Won't paste and Pause. A little white
/// keeps the tips legible on black. — Claude Opus 5.6
enum LiveSpectrumTint {
    private static let steps = 16
    private static let range = 0.11...0.50
    private static let whiteness = 0.2

    static let components: [RecorderNeonSpectrum.Components] = (0..<steps).map { step in
        let fraction = Double(step) / Double(steps - 1)
        let neon = RecorderNeonSpectrum.components(
            at: range.lowerBound + (range.upperBound - range.lowerBound) * fraction
        )
        func lifted(_ channel: Double) -> Double { channel + (1 - channel) * whiteness }
        return RecorderNeonSpectrum.Components(
            red: lifted(neon.red), green: lifted(neon.green), blue: lifted(neon.blue)
        )
    }

    static let colors: [Color] = components.map {
        Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue)
    }

    /// Loudness has no frequency, so the trail does not borrow the whole palette. It
    /// leaves the join in the lowest band's violet and cools to the blue beside it.
    static let coolingSteps = 6

    /// How much of its white core the trail has lost at a step: none at the join.
    static func cooling(at step: Int) -> Double {
        0.85 * Double(step) / Double(coolingSteps - 1)
    }
}
