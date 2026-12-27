// The live frequency response of Ethan's voice, low sounds left and high sounds right.
// AudioVisualizer shows it in the recorder's control row; MicrophoneSpectrum measures
// it once for every mirrored panel. — Claude Opus 5.6
import SwiftUI

/// A fine comb of columns around one centre line. Each has a white core for legibility
/// and takes its frequency's colour only as it grows, so a quiet voice is a small white
/// ripple and a full one opens into colour. Behind it, the band's own recent peak sinks
/// back in that colour, which leaves the shape of a syllable visible as it ends.
///
/// Edges stay sharp: Ethan removed blur and colour bleeding from the recorder outline.
/// The recorder's existing meter tick also lets a gesture tint fade in silence.
/// Reduce Motion omits the trail and holds a still colour. — GPT-6.3 Astra
struct LiveSpectrumView: View {
    let spectrum: SpectrumFrame
    let core: Color
    let showsAfterglow: Bool
    var waveformTint = RecorderWaveformTint()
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
        let columns = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: showsAfterglow)
        guard !columns.isEmpty else { return }
        // One resolved gradient per tint, shared by every column of that colour. It spans
        // the whole slot, so height alone decides how much colour a column reaches.
        var voice: [GraphicsContext.Shading] = []
        var glow: [GraphicsContext.Shading] = []
        let paint = waveformTint.paint(in: context.environment)
        let centre = paint?.core(core, in: context.environment) ?? core
        for (index, base) in LiveSpectrumTint.colors.enumerated() {
            let tint = paint?.mix(LiveSpectrumTint.components[index]) ?? base
            let gradient = Gradient(stops: [
                Gradient.Stop(color: tint, location: 0.20),
                Gradient.Stop(color: centre, location: 0.45),
                Gradient.Stop(color: centre, location: 0.55),
                Gradient.Stop(color: tint, location: 0.80)
            ])
            voice.append(context.resolve(GraphicsContext.Shading.linearGradient(
                gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
            )))
            glow.append(context.resolve(GraphicsContext.Shading.color(tint)))
        }
        for column in columns {
            let radius = column.live.width / 2
            if let afterglow = column.afterglow {
                context.opacity = column.afterglowOpacity
                context.fill(Path(roundedRect: afterglow, cornerRadius: radius), with: glow[column.tint])
            }
            context.opacity = column.liveOpacity
            context.fill(Path(roundedRect: column.live, cornerRadius: radius), with: voice[column.tint])
        }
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
        /// Index into `LiveSpectrumTint.colors`.
        let tint: Int
    }

    /// The finest comb that still keeps a clear black gap at every HUD size.
    static let targetPitch: CGFloat = 2
    static let maximumInk: CGFloat = 3
    static let quietOpacity = 0.26
    static let afterglowOpacity = 0.5

    /// Keeps the full voice range in view on every panel. A narrow one shows the loudest
    /// of adjacent bands and never drops one. A wide one never draws more columns than
    /// were measured. Dots mark a quiet, live input.
    static func columns(for spectrum: SpectrumFrame, in pixels: LiveSpectrumPixels,
                        showsAfterglow: Bool) -> [Column] {
        let size = pixels.bounds.size
        let density = pixels.density
        let bands = min(spectrum.levels.count, spectrum.afterglow.count)
        let room = (size.width * density.width).rounded()
        guard bands > 0, room >= 1, size.height > 0 else { return [] }

        // Ethan wanted finer detail. A 2 pt pitch leaves room for 36 columns in
        // the compact 73 pt recorder on Retina. Once all bands fit, widen their
        // spacing. Rounding the pitch up instead removed 36 columns in a single
        // step as the window grew from 540 to 541 pt. Snap each edge only once.
        // — GPT-6.3 Astra
        let pitch = max(2, (targetPitch * density.width).rounded(), room / CGFloat(bands))
        let maxInk = min(pitch.rounded(.down) - 1, (maximumInk * density.width).rounded())
        let ink = min(room, max(1, min((pitch * 0.64).rounded(), maxInk)))
        let count = max(1, min(bands, 1 + Int((room - ink) / pitch)))
        let start = max(0, (room - CGFloat(count - 1) * pitch - ink) / 2)
        let width = ink / density.width

        // Rest on whole pixel rows, so the row of dots between words is crisp and even.
        let dot = ink / density.height
        let rows = size.height * density.height
        let midY = (((rows - ink) / 2).rounded(.down) + ink / 2) / density.height
        let reach = max(dot, 2 * min(midY, size.height - midY))

        return (0..<count).map { index in
            let group = (index * bands / count)..<((index + 1) * bands / count)
            let level = peak(of: spectrum.levels, in: group)
            let recent = max(level, peak(of: spectrum.afterglow, in: group))
            let x = (start + CGFloat(index) * pitch).rounded(.down) / density.width
            func bar(_ value: CGFloat) -> CGRect {
                let height = dot + (reach - dot) * value
                return CGRect(x: x, y: midY - height / 2, width: width, height: height)
            }
            let live = bar(level)
            let past = bar(recent)
            return Column(
                live: live,
                liveOpacity: quietOpacity + (1 - quietOpacity) * Double(min(1, level * 2)),
                afterglow: showsAfterglow && past.height - live.height > 0.5 ? past : nil,
                // Fades as it sinks, so it dissolves into the dots without a last blink.
                afterglowOpacity: afterglowOpacity * Double(min(1, recent * 2.5)),
                tint: index * LiveSpectrumTint.colors.count / count
            )
        }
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
}
