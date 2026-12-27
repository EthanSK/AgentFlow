// Proves the recorder waveform draws measured microphone loudness rather than an
// animation. Pure tests feed known energy windows through the same model Recorder uses;
// source guards pin the audio-thread and meter-tick wiring; hosted renders draw the real
// Mini and Notch cards from injected meters at every supported HUD size. No microphone,
// shortcut, media, focus or delivery action runs. Ethan reported the old waveform as
// "just like a random animation" on 2026-11-24. — Claude Opus 5.5
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
struct MicrophoneWaveformTests {
    private struct Partial {
        let hz: Double
        let amplitude: Double
        var phase = 0.0
    }

    private func mix(_ partials: [Partial], frames: Int = SpectrumSamples.capacity) -> [Int16] {
        (0..<frames).map { i in
            let time = Double(i) / SpectrumSamples.sampleRate
            var sum = 0.0
            for partial in partials {
                sum += partial.amplitude * sin(2 * Double.pi * partial.hz * time + partial.phase)
            }
            return Int16(max(-32_767, min(32_767, sum)))
        }
    }

    private func tone(_ hz: Double, amplitude: Double = 8_000,
                      frames: Int = SpectrumSamples.capacity) -> [Int16] {
        mix([Partial(hz: hz, amplitude: amplitude)], frames: frames)
    }

    /// Voiced sound: harmonics of one pitch, shaped by three broad formants.
    private var vowel: [Partial] {
        (1...40).map { harmonic in
            let hz = 125.0 * Double(harmonic)
            var gain = 0.0
            for (centre, width, strength) in [(600.0, 160.0, 1.0), (1_250.0, 200.0, 0.55), (2_600.0, 320.0, 0.3)] {
                let distance = (hz - centre) / width
                gain += strength / (1 + distance * distance)
            }
            return Partial(hz: hz, amplitude: 2_800 * gain)
        }
    }

    /// Unvoiced hiss: many unrelated high partials with fixed, scattered phases.
    private var consonant: [Partial] {
        (0..<46).map { i in
            Partial(hz: 3_500 + 83 * Double(i), amplitude: 160, phase: Double(i * i))
        }
    }

    private func levels(of samples: [Int16]) throws -> [Float] {
        let analyzer = try #require(MicrophoneSpectrum())
        let source = SpectrumSamples()
        source.offer(samples, count: samples.count)
        return try #require(analyzer.measure(source, elapsed: 0.033)).levels
    }

    private func band(_ hz: Double) -> Int {
        let position = MicrophoneSpectrum.position(ofHz: Float(hz))
        return min(MicrophoneSpectrum.bandCount - 1, max(0, Int(position * Float(MicrophoneSpectrum.bandCount))))
    }

    private func spectrumPixels(_ width: CGFloat, hudScale: CGFloat = 1, displayScale: CGFloat = 1,
                                origin: CGPoint = .zero) -> LiveSpectrumPixels {
        let size = CGSize(width: width, height: AudioVisualizerLayout.spectrumHeight)
        return LiveSpectrumPixels(
            localSize: size,
            frame: CGRect(origin: origin, size: CGSize(width: size.width * hudScale, height: size.height * hudScale)),
            displayScale: displayScale
        )
    }

    // MARK: Live spectrum

    @Test func spectrumTracksPitchAcrossCallbackSizes() throws {
        let analyzer = try #require(MicrophoneSpectrum())
        let source = SpectrumSamples()
        var last = -1
        for hz in [125.0, 250, 1_000, 3_000, 6_000] {
            let samples = tone(hz)
            for i in stride(from: 0, to: samples.count, by: 71) {
                samples.withUnsafeBufferPointer { p in
                    source.offer(p.baseAddress!.advanced(by: i), count: min(71, p.count - i))
                }
            }
            let bins = try #require(analyzer.measure(source, elapsed: 0.033)).levels
            let peak = try #require(bins.firstIndex(of: bins.max() ?? 0))
            #expect(peak > last)
            #expect(abs(peak - band(hz)) <= 2, "\(hz) Hz drawn at band \(peak), expected \(band(hz))")
            #expect(bins[peak] > 0.85)
            #expect(bins.count == MicrophoneSpectrum.bandCount && bins.allSatisfy { (0...1).contains($0) })
            #expect(analyzer.measure(source, elapsed: 0.033) == nil)
            last = peak
        }
        #expect(last > MicrophoneSpectrum.bandCount * 3 / 4)
    }

    /// The extra columns must carry extra sound. A low voice's harmonics are 90 Hz apart;
    /// each one has to stand clear of the gap after it.
    @Test func spectrumSeparatesTheHarmonicsOfALowVoice() throws {
        let bins = try levels(of: mix((1...9).map { Partial(hz: 90 * Double($0), amplitude: 1_500) }))
        for harmonic in 2...8 {
            let centre = band(90 * Double(harmonic))
            let peak = bins[(centre - 1)...(centre + 1)].max() ?? 0
            let valley = bins[band(90 * (Double(harmonic) + 0.5))]
            #expect(peak - valley > 0.2, "harmonic \(harmonic): peak \(peak) valley \(valley)")
        }
    }

    /// The longer window must not make the voice appear later: one tick of new sound is
    /// already within about 4 dB of the same sound held.
    @Test func newSoundIsNearlyFullHeightOnItsFirstTick() throws {
        let held = try levels(of: tone(1_000, amplitude: 1_000)).max() ?? 0
        let analyzer = try #require(MicrophoneSpectrum())
        let source = SpectrumSamples()
        source.offer(tone(0), count: SpectrumSamples.capacity)
        let before = try #require(analyzer.measure(source, elapsed: 0.033))
        #expect(before.isResting)
        let tick = tone(1_000, amplitude: 1_000, frames: 528)
        source.offer(tick, count: tick.count)
        let frame = try #require(analyzer.measure(source, elapsed: 0.033))
        let first = frame.levels.max() ?? 0
        #expect(held > 0.5 && held < 1)
        #expect(first > held - 0.08, "first tick \(first), held \(held)")
    }

    /// Equal decibel steps stay equal height steps for a soft or loud consonant, so the
    /// fixed high-frequency weighting is not an automatic gain.
    @Test func spectrumHeightFollowsLoudnessWithoutAutomaticGain() throws {
        var heights: [Float] = []
        for amplitude in [300.0, 600, 1_200] {
            let measured = try levels(of: tone(4_000, amplitude: amplitude))
            heights.append(measured.max() ?? 0)
        }
        #expect(heights[0] > 0 && heights[2] < 1)
        #expect(abs((heights[1] - heights[0]) - 6.02 / 50) < 0.01)
        #expect(abs((heights[2] - heights[1]) - 6.02 / 50) < 0.01)
    }

    @Test func silenceSettlesSmoothlyToAnExactRowOfDots() throws {
        let analyzer = try #require(MicrophoneSpectrum())
        let source = SpectrumSamples()
        let voiced = mix(vowel)
        source.offer(voiced, count: voiced.count)
        var frame = try #require(analyzer.measure(source, elapsed: 0.033))
        #expect(!frame.isResting)
        var ticks = 0
        var voiceSettledAt: Int?
        while !frame.isResting && ticks < 30 {
            source.offer(tone(0), count: SpectrumSamples.capacity)
            let next = try #require(analyzer.measure(source, elapsed: 0.033))
            ticks += 1
            #expect(zip(next.levels, frame.levels).allSatisfy { $0 <= $1 }, "tick \(ticks)")
            #expect(zip(next.afterglow, frame.afterglow).allSatisfy { $0 <= $1 }, "tick \(ticks)")
            if voiceSettledAt == nil, next.levels.allSatisfy({ $0 == 0 }) { voiceSettledAt = ticks }
            frame = next
        }
        // Falls rather than vanishing on the first quiet tick, then really stops.
        let voiceTicks = try #require(voiceSettledAt)
        #expect(voiceTicks >= 3 && voiceTicks <= 7, "voice settled after \(voiceTicks) ticks")
        #expect(ticks > voiceTicks && ticks <= 12, "row settled after \(ticks) ticks")
        #expect(frame.isResting)
        // Equal quiet frames are what lets Recorder skip redrawing every mirror.
        source.offer(tone(0), count: SpectrumSamples.capacity)
        let stillQuiet = try #require(analyzer.measure(source, elapsed: 0.033))
        #expect(stillQuiet == frame)
        #expect(AudioMeter(levels: [], currentSliceProgress: 0, spectrum: frame).isSilent)

        let dots = LiveSpectrumLayout.columns(for: frame, in: spectrumPixels(320), showsAfterglow: true)
        #expect(dots.count > 100)
        #expect(dots.allSatisfy {
            $0.live.height == $0.live.width && $0.liveOpacity < 0.3 && $0.afterglow == nil
        })
    }

    @Test func aLateTickFallsAsFarAsSeveralPunctualOnes() throws {
        func fall(_ ticks: [TimeInterval]) throws -> SpectrumFrame {
            let analyzer = try #require(MicrophoneSpectrum())
            let source = SpectrumSamples()
            let voiced = mix(vowel)
            source.offer(voiced, count: voiced.count)
            var frame = try #require(analyzer.measure(source, elapsed: 0.033))
            for tick in ticks {
                source.offer(tone(0), count: SpectrumSamples.capacity)
                frame = try #require(analyzer.measure(source, elapsed: tick))
            }
            return frame
        }
        let punctual = try fall([0.033, 0.033, 0.033])
        let late = try fall([0.099])
        #expect(!late.isResting)
        // One smallest visible level, in case a band stops exactly at the threshold.
        #expect(zip(punctual.levels, late.levels).allSatisfy { abs($0 - $1) < 0.011 })
        #expect(zip(punctual.afterglow, late.afterglow).allSatisfy { abs($0 - $1) < 0.011 })
    }

    @Test func afterglowIsOnlyTheVoicesOwnRecentPeak() throws {
        let analyzer = try #require(MicrophoneSpectrum())
        let source = SpectrumSamples()
        var loudest = zeros(MicrophoneSpectrum.bandCount)
        var lingered = false
        for samples in [mix(vowel), mix(consonant), tone(0), tone(300, amplitude: 2_000), tone(0), tone(0)] {
            let heard = try levels(of: samples)
            loudest = zip(loudest, heard).map { max($0, $1) }
            source.offer(samples, count: samples.count)
            let frame = try #require(analyzer.measure(source, elapsed: 0.033))
            #expect(zip(frame.afterglow, frame.levels).allSatisfy { $0 >= $1 })
            #expect(zip(frame.afterglow, loudest).allSatisfy { $0 <= $1 + 0.0001 })
            if zip(frame.afterglow, frame.levels).contains(where: { $0 - $1 > 0.1 }) { lingered = true }
        }
        #expect(lingered)
    }

    @Test func spectrumColumnsSitOnWholePixelsWithClearGapsAtEveryHUDSize() {
        let full = [Float](repeating: 1, count: MicrophoneSpectrum.bandCount)
        let spectrum = SpectrumFrame(levels: full, afterglow: full)
        for display: CGFloat in [1, 2] {
            for hudScale: CGFloat in [0.5, 0.85, 1] {
                for width: CGFloat in [73, 215, 613, 860] {
                    let origin = CGPoint(x: 0.3, y: 0.7)
                    let pixels = spectrumPixels(width, hudScale: hudScale, displayScale: display, origin: origin)
                    let columns = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: true)
                    let label = "\(width) pt at \(hudScale), display \(display)x"
                    func screenPixel(_ x: CGFloat) -> CGFloat {
                        let slotX = pixels.bounds.minX + x
                        return (origin.x + slotX * hudScale) * display
                    }
                    let left = columns.map { screenPixel($0.live.minX) }
                    let right = columns.map { screenPixel($0.live.maxX) }
                    #expect((left + right).allSatisfy { abs($0 - $0.rounded()) < 1e-6 }, "\(label)")
                    #expect(zip(right, left.dropFirst()).allSatisfy { $1 - $0 > 0.999 }, "\(label)")
                    let slotEnd = (origin.x + width * hudScale) * display
                    #expect((left.first ?? -1) >= origin.x * display - 0.01, "\(label)")
                    #expect((right.last ?? .infinity) <= slotEnd + 0.01, "\(label)")
                    #expect(columns.count <= MicrophoneSpectrum.bandCount, "\(label)")
                    // The previous row had one bar per 3.6 points and stopped at 80.
                    if hudScale >= 0.85 { #expect(columns.count > min(80, Int((width + 1) / 3.6)), "\(label)") }
                }
            }
        }
    }

    @Test func wideningTheRecorderNeverDropsFrequencyDetail() {
        for display: CGFloat in [1, 2] {
            var previous = 0
            for width: CGFloat in [73, 240, 432, 433, 540, 541, 613, 648, 649, 860] {
                let pixels = spectrumPixels(width, displayScale: display)
                let columns = LiveSpectrumLayout.columns(for: .resting, in: pixels, showsAfterglow: true)
                #expect(columns.count >= max(previous, 36))
                if width >= 432 { #expect(columns.count == MicrophoneSpectrum.bandCount) }
                previous = columns.count
            }
        }
    }

    @Test func spectrumTintsStayLegibleAndClearOfWarningColours() {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        #expect(LiveSpectrumTint.components.count > 8)
        for tint in LiveSpectrumTint.components {
            let luminance = 0.2126 * linear(tint.red) + 0.7152 * linear(tint.green) + 0.0722 * linear(tint.blue)
            #expect((luminance + 0.05) / 0.05 > 4.5, "\(tint)")
            // Red, amber and yellow belong to Stop, Won't paste and Pause.
            #expect(max(tint.green, tint.blue) > tint.red + 0.15, "\(tint)")
        }
    }

    @Test func spectrumRetainsOnlyLatestAudioAndClearsOnPause() throws {
        let source = SpectrumSamples()
        var output = [Int16](repeating: -1, count: SpectrumSamples.capacity)
        let data = (0..<2037).map { Int16($0) }
        source.offer(data, count: data.count)
        let firstRead = source.take(into: &output)
        #expect(firstRead)
        #expect(output == Array(data.suffix(output.count)))
        source.offer(data, count: 7)
        let wrappedRead = source.take(into: &output)
        #expect(wrappedRead)
        #expect(output == Array(data.suffix(output.count - 7) + data.prefix(7)))
        source.reset()
        let afterReset = source.take(into: &output)
        #expect(!afterReset)
        source.offer(data, count: 7)
        let shortRead = source.take(into: &output)
        #expect(shortRead)
        #expect(output.dropLast(7).allSatisfy { $0 == 0 })
        #expect(output.suffix(7).elementsEqual(data.prefix(7)))
        let core = try self.source("VoiceInk/CoreAudioRecorder.swift")
        #expect(core.contains("spectrumSamples.reset()"))
        #expect(core.contains("spectrumSamples.offer(outputBuffer, count: Int(outputFrameCount))"))
        #expect(!core.contains("vDSP_fft"))
    }

    @Test func spectrumIsOnByDefaultAndHistoryRemainsSelectable() throws {
        let name = "SpectrumTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(SpectrumPreference.enabled(in: defaults))
        defaults.set(false, forKey: SpectrumPreference.key)
        #expect(!SpectrumPreference.enabled(in: defaults))
        defaults.set(true, forKey: SpectrumPreference.key)
        #expect(SpectrumPreference.enabled(in: defaults))
        let rising = (1...MicrophoneSpectrum.bandCount).map { Float($0) / Float(MicrophoneSpectrum.bandCount) }
        let spectrum = SpectrumFrame(levels: rising.map { $0 / 2 }, afterglow: rising)
        for width: CGFloat in [1, 73, 215, 580] {
            let pixels = spectrumPixels(width)
            let columns = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: true)
            #expect(!columns.isEmpty && columns.allSatisfy { $0.live.minX >= 0 && $0.live.maxX <= width })
            // The highest band is never dropped, however narrow the panel.
            #expect((columns.last?.afterglow?.height ?? 0) > 26)
            // Reduce Motion keeps the measured voice and drops only what lingers.
            let still = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: false)
            #expect(still.map(\.live) == columns.map(\.live))
            #expect(still.allSatisfy { $0.afterglow == nil })
        }
        #expect(LiveSpectrumLayout.columns(for: spectrum, in: spectrumPixels(0), showsAfterglow: true).isEmpty)
    }

    // MARK: The sound now and its trail

    /// What Recorder publishes on each tick with the spectrum on.
    private func joined(_ history: MicrophoneLevelHistory, _ frame: SpectrumFrame = .resting) -> AudioMeter {
        var meter = history.meter
        meter.spectrum = frame
        return meter
    }

    /// What AudioVisualizer draws from that meter.
    private func instrument(_ meter: AudioMeter, _ pixels: LiveSpectrumPixels,
                            slides: Bool = true) throws -> [LiveSpectrumLayout.Column] {
        let spectrum = try #require(meter.spectrum)
        let past = RecentLoudness(meter, slidesWithCapturedAudio: slides)
        return LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: slides, past: past)
    }

    /// Full-scale sound that lasted 0.2 s and ended this long ago.
    private func word(endedAgo seconds: TimeInterval) -> MicrophoneLevelHistory {
        var history = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&history, -12, seconds: 0.2)
        feed(&history, -70, seconds: seconds)
        return history
    }

    /// Where the sound in the trail sits, weighted by how tall it stands above a dot.
    private func centreOfTrail(_ columns: [LiveSpectrumLayout.Column]) throws -> CGFloat {
        var total: CGFloat = 0
        var moment: CGFloat = 0
        for column in columns where column.isPast {
            let height: CGFloat = column.live.height - column.live.width
            total += height
            moment += height * column.live.midX
        }
        try #require(total > 1)
        return moment / total
    }

    @Test func trailWeightsPartialTicksWithoutChangingStandalonePeaks() {
        var trail = MicrophoneLevelHistory(style: .spectrumTrail)
        var bars = MicrophoneLevelHistory()
        for tick in [window(-70, seconds: 0.04), window(-12, seconds: 0.03), window(-70, seconds: 0.03)] {
            trail.append(tick)
            bars.append(tick)
        }
        let pair = Array(trail.completedLevels.suffix(2))
        #expect(abs(pair[0] - 0.2) < 1e-6 && abs(pair[1] - 0.4) < 1e-6)
        #expect(bars.completedLevels.last == 1)
        #expect(trail.meter.currentSliceProgress == 0 && bars.meter.currentSliceProgress == 0)
        trail.append(window(-70, seconds: 8.05))
        #expect(trail.meter == .silent)
    }

    @Test func soundNowAndItsTrailShareOneCombWithoutASeam() throws {
        let full = [Float](repeating: 1, count: MicrophoneSpectrum.bandCount)
        var history = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&history, -12, seconds: 17)
        let meter = joined(history, SpectrumFrame(levels: full, afterglow: full))
        for display: CGFloat in [1, 2] {
            for hudScale: CGFloat in [0.5, 0.85, 1] {
                for width: CGFloat in [73, 110, 215, 613, 860, 1_100] {
                    let origin = CGPoint(x: 0.3, y: 0.7)
                    let pixels = spectrumPixels(width, hudScale: hudScale, displayScale: display, origin: origin)
                    let columns = try instrument(meter, pixels)
                    let label = "\(width) pt at \(hudScale), display \(display)x"
                    let now = columns.filter { !$0.isPast }
                    let past = columns.filter { $0.isPast }
                    let join = try #require(now.first?.live.minX)
                    #expect(past.allSatisfy { $0.live.maxX < join }, "\(label)")
                    // Enough of both, even in the compact slot at the smallest HUD size.
                    #expect(now.count >= (hudScale < 0.85 ? 12 : 20), "\(label): \(now.count) live")
                    #expect(Double(now.count) >= 0.39 * Double(columns.count), "\(label)")
                    #expect(Double(past.count) >= 0.3 * Double(columns.count), "\(label)")

                    func screenPixel(_ x: CGFloat) -> CGFloat {
                        let slotX = pixels.bounds.minX + x
                        return (origin.x + slotX * hudScale) * display
                    }
                    let left = columns.map { screenPixel($0.live.minX) }
                    let right = columns.map { screenPixel($0.live.maxX) }
                    #expect((left + right).allSatisfy { abs($0 - $0.rounded()) < 1e-6 }, "\(label)")
                    #expect(zip(right, left.dropFirst()).allSatisfy { $1 - $0 > 0.999 }, "\(label)")
                    // Equal spacing across the join as well as on both sides of it.
                    let steps = zip(left, left.dropFirst()).map { $1 - $0 }
                    #expect((steps.max() ?? 0) - (steps.min() ?? 0) < 1.001, "\(label)")
                    let slotEnd = (origin.x + width * hudScale) * display
                    #expect((left.first ?? -1) >= origin.x * display - 0.01, "\(label)")
                    #expect((right.last ?? .infinity) <= slotEnd + 0.01, "\(label)")
                    // The trail starts in the lowest band's own colour.
                    #expect(past.last?.tint == 0 && now.first?.tint == 0, "\(label)")
                }
            }
        }
    }

    @Test func wideningTheJoinedRowNeverDropsDetailFromEitherSide() throws {
        var history = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&history, -12, seconds: 17)
        for display: CGFloat in [1, 2] {
            var previousNow = 22
            var previousPast = 0
            for width: CGFloat in [73, 110, 240, 540, 541, 860, 1_034, 1_035, 1_036, 1_100] {
                let columns = try instrument(joined(history), spectrumPixels(width, displayScale: display))
                let now = columns.filter { !$0.isPast }.count
                // The oldest column may fade below what is worth drawing, hence one spare.
                let past = columns.count - now
                #expect(now >= previousNow, "\(width) pt, display \(display)x")
                #expect(past >= previousPast - 1, "\(width) pt, display \(display)x")
                previousNow = now
                previousPast = past
            }
            #expect(previousNow == MicrophoneSpectrum.bandCount)
        }
    }

    /// A 33 ms tick moves the trail just under two points until the full history fits.
    @Test func trailMovesLeftOnlyAsFastAsSoundIsCaptured() throws {
        for width: CGFloat in [73, 240, 720] {
            let pixels = spectrumPixels(width, displayScale: 2)
            var history = word(endedAgo: 0.1)
            var position = try centreOfTrail(instrument(joined(history), pixels))
            for tick in 1...2 {
                history.append(window(-70, seconds: 0.033))
                let next = try centreOfTrail(instrument(joined(history), pixels))
                #expect(abs(position - next - 1.98) < 0.15, "\(width) pt tick \(tick): moved \(position - next)")
                position = next
            }
            // No captured audio, no motion: neither time nor redrawing moves it.
            let before = try instrument(joined(history), pixels)
            let accepted = history.append(.empty)
            let after = try instrument(joined(history), pixels)
            #expect(!accepted)
            #expect(before == after)
        }
    }

    @Test func reduceMotionStepsTheTrailOncePerSlice() throws {
        let pixels = spectrumPixels(240, displayScale: 2)
        var history = word(endedAgo: 0.3)
        history.append(window(-70, seconds: 0.0165))
        let first = try instrument(joined(history), pixels, slides: false)
        history.append(window(-70, seconds: 0.0165))
        let held = try instrument(joined(history), pixels, slides: false)
        #expect(first == held)
        history.append(window(-70, seconds: 0.0335))
        let stepped = try instrument(joined(history), pixels, slides: false)
        let travel = try centreOfTrail(held) - centreOfTrail(stepped)
        #expect(abs(travel - LiveSpectrumLayout.pointsPerSlice) < 0.15, "stepped \(travel) pt")
    }

    @Test func firstSoundRisesAtTheJoinOnItsFirstTick() throws {
        let pixels = spectrumPixels(73, displayScale: 2)
        let quiet = try instrument(joined(MicrophoneLevelHistory(style: .spectrumTrail)), pixels).filter { $0.isPast }
        var history = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&history, -70, seconds: 1)
        history.append(window(-20, seconds: 0.033))
        let columns = try instrument(joined(history), pixels)
        let past = columns.filter { $0.isPast }
        #expect((past.last?.live.height ?? 0) > 14)
        // The sound enters from the join. Nothing older has changed.
        #expect(past.count == quiet.count)
        #expect(Array(past.dropLast(2)) == Array(quiet.dropLast(2)))
        // The first tick of a new slice must not blink the front of the trail to zero.
        feed(&history, -20, seconds: 0.067)
        #expect(history.meter.currentSliceProgress == 0)
        let boundary = try instrument(joined(history), pixels).last { $0.isPast }
        #expect((boundary?.live.height ?? 0) > 14)
    }

    @Test func silenceIsDotsNowAndABlankPast() throws {
        let silent = joined(MicrophoneLevelHistory(style: .spectrumTrail))
        #expect(silent.isSilent)
        #expect(!joined(word(endedAgo: 1)).isSilent)
        // Equal quiet ticks still let Recorder skip redrawing every mirror.
        var quiet = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&quiet, -70, seconds: 3.07)
        #expect(joined(quiet) == silent)

        for width: CGFloat in [73, 240, 860] {
            let columns = try instrument(silent, spectrumPixels(width, displayScale: 2))
            let now = columns.filter { !$0.isPast }
            let past = columns.filter { $0.isPast }
            #expect(columns.allSatisfy { $0.live.height == $0.live.width && $0.afterglow == nil })
            #expect(now.allSatisfy { $0.liveOpacity == LiveSpectrumLayout.quietOpacity })
            // The dots dissolve across the join instead of stopping at an edge.
            #expect(past.count >= 3)
            #expect(past.allSatisfy { $0.liveOpacity < LiveSpectrumLayout.quietOpacity })
            #expect(zip(past, past.dropFirst()).allSatisfy { $0.liveOpacity < $1.liveOpacity })
            let join = try #require(now.first?.live.minX)
            let oldest = try #require(past.first?.live.minX)
            #expect(join - oldest <= LiveSpectrumLayout.restReach + 2)
        }

        // Two words 0.6 s apart stay two shapes with black between them.
        var speech = word(endedAgo: 0.6)
        feed(&speech, -12, seconds: 0.2)
        feed(&speech, -70, seconds: 0.8)
        let columns = try instrument(joined(speech), spectrumPixels(860, displayScale: 2))
        let join = try #require(columns.first { !$0.isPast }?.live.minX)
        let words = columns.filter { $0.isPast && join - $0.live.midX > LiveSpectrumLayout.restReach + 2 }
            .map { $0.live.midX }
        let gaps = zip(words, words.dropFirst()).map { $1 - $0 }
        #expect(gaps.filter { $0 > 16 }.count == 1, "gaps \(gaps)")
    }

    /// The trail may lean on the few columns beside it, but it never hides, lowers or
    /// recolours a measured frequency.
    @Test func trailLeavesTheMeasuredSpectrumIntact() throws {
        let rising = (1...MicrophoneSpectrum.bandCount).map { Float($0) / Float(MicrophoneSpectrum.bandCount) }
        let frame = SpectrumFrame(levels: rising.map { $0 / 2 }, afterglow: rising)
        var loud = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&loud, -12, seconds: 1)
        for width: CGFloat in [73, 240, 860] {
            let pixels = spectrumPixels(width, displayScale: 2)
            let alone = try instrument(joined(MicrophoneLevelHistory(style: .spectrumTrail), frame), pixels).filter { !$0.isPast }
            let beside = try instrument(joined(loud, frame), pixels).filter { !$0.isPast }
            #expect(alone.count == beside.count)
            #expect(zip(alone, beside).allSatisfy {
                $1.live.height >= $0.live.height && $1.tint == $0.tint && $1.live.minX == $0.live.minX
            })
            let untouched = alone.count * 16 / 100 + 1
            #expect(Array(alone.dropFirst(untouched)) == Array(beside.dropFirst(untouched)), "\(width) pt")
            // Without a low voice in the spectrum the join still climbs to the trail.
            #expect((beside.first?.live.height ?? 0) > 20)
            // The highest band and its recent peak are both still there.
            #expect((beside.last?.afterglow?.height ?? 0) > 26)
        }
    }

    @Test func joinedRowStaysInsideAnySlotAndIgnoresMalformedInput() throws {
        let full = [Float](repeating: 1, count: MicrophoneSpectrum.bandCount)
        let frame = SpectrumFrame(levels: full, afterglow: full)
        let levels: [Float] = [.nan, .infinity, -3, 7, 0.5]
        for progress: Double in [.nan, -.infinity, -1, 0, 0.5, 9] {
            let meter = AudioMeter(levels: levels, currentSliceProgress: progress, spectrum: frame)
            for width: CGFloat in [0, 1, 7, 29, 31, 44, 73] {
                for slides in [false, true] {
                    let columns = try instrument(meter, spectrumPixels(width), slides: slides)
                    let label = "\(width) pt, progress \(progress)"
                    #expect(columns.isEmpty == (width == 0), "\(label)")
                    #expect(columns.allSatisfy { $0.live.minX >= 0 && $0.live.maxX <= width + 0.001 }, "\(label)")
                    #expect(columns.allSatisfy {
                        $0.live.minY >= -0.001 && $0.live.maxY <= AudioVisualizerLayout.spectrumHeight + 0.001
                    }, "\(label)")
                    #expect(columns.allSatisfy { (0...1).contains($0.liveOpacity) }, "\(label)")
                    // A slot too narrow for both keeps the sound now.
                    if width < 30 { #expect(columns.allSatisfy { !$0.isPast }, "\(label)") }
                }
            }
        }
        // A frame measured without a history keeps the whole row.
        let isolated = AudioMeter(levels: [], currentSliceProgress: 0, spectrum: frame)
        let whole = try instrument(isolated, spectrumPixels(240))
        #expect(whole.allSatisfy { !$0.isPast })
        #expect(whole == LiveSpectrumLayout.columns(for: frame, in: spectrumPixels(240), showsAfterglow: true))
    }

    // MARK: Measured sound → history

    @Test func barsFollowTheOrderSoundWasCaptured() {
        var history = MicrophoneLevelHistory()
        feed(&history, -70, seconds: 0.5)
        feed(&history, -24, seconds: 0.3)
        feed(&history, -70, seconds: 0.4)
        feed(&history, -15, seconds: 0.2)
        let speech = MicrophoneLevelScale.displayLevel(forDecibels: -24)
        let loud = MicrophoneLevelScale.displayLevel(forDecibels: -15)
        let meter = history.meter
        // Oldest first: untouched starting slices, then each 100 ms of captured audio
        // exactly where and as loud as it happened. The slice still filling is empty.
        var expected = zeros(MicrophoneLevelHistory.completedSliceCount - 14)
        expected += zeros(5)
        expected += Array(repeating: speech, count: 3)
        expected += zeros(4)
        expected += Array(repeating: loud, count: 2)
        expected += [0]
        #expect(meter.levels == expected)
        #expect(meter.currentSliceProgress == 0)
        #expect(loud > speech && speech > 0)
    }

    @Test func silenceStaysFlatAndPublishesNothingNew() {
        var history = MicrophoneLevelHistory()
        #expect(history.meter == .silent)
        // A quiet room and a muted interface both read as silence, however long.
        feed(&history, -70, seconds: 2)
        feed(&history, MicrophoneLevelAccumulator.silenceDecibels, seconds: 1)
        #expect(history.meter == .silent)
        #expect(history.meter.isSilent)
        // Consecutive silent ticks compare equal, so Recorder skips republishing and the
        // mirrored panels draw nothing new while Ethan is quiet.
        let before = history.meter
        let appended = history.append(window(-65, seconds: 0.033))
        #expect(appended)
        #expect(history.meter == before)
    }

    @Test func sameSteadyInputGivesSameBarHeights() {
        var history = MicrophoneLevelHistory()
        // 33 ms reads straddle slice boundaries, as the real tick does.
        feed(&history, -30, seconds: 3.01, readEvery: 0.033)
        let level = MicrophoneLevelScale.displayLevel(forDecibels: -30)
        #expect(Array(history.meter.levels.suffix(16)) == Array(repeating: level, count: 16))
        // The old clock-driven ripple gave a steady tone fifteen different heights.
        let heights = Set(AudioVisualizerLayout.bars(for: history.meter, slidesWithCapturedAudio: true)
            .map(\.frame.height))
        #expect(heights.count == 1)
    }

    @Test func speechShowsOnTheFirstTickAfterStart() throws {
        var history = MicrophoneLevelHistory()
        let appended = history.append(window(-20, seconds: 0.033))
        #expect(appended)
        let meter = history.meter
        #expect(meter.levels.last == MicrophoneLevelScale.displayLevel(forDecibels: -20))
        #expect(abs(meter.currentSliceProgress - 0.33) < 1e-9)
        // The slice still being captured is already drawn at the right edge.
        let firstSound = AudioVisualizerLayout.bars(for: meter, width: 543, slidesWithCapturedAudio: true)
        #expect(firstSound.count == 1)
        let newest = try #require(firstSound.last)
        #expect(newest.frame.height > AudioVisualizerLayout.minimumBarHeight)
        #expect(abs(newest.frame.maxX - (543 - 0.33 * AudioVisualizerLayout.barPitch)) < 1e-9)
    }

    @Test func shortUtteranceScrollsAwayLeavingExactSilence() {
        var history = MicrophoneLevelHistory()
        feed(&history, -70, seconds: 1)
        feed(&history, -20, seconds: 0.15)
        // The second speech slice ends after 50 ms of quiet. Then one less
        // than the full history of quiet pushes out only the first speech slice.
        let span = Double(MicrophoneLevelHistory.completedSliceCount - 1) * MicrophoneLevelHistory.sliceDuration
        feed(&history, -70, seconds: 0.05 + span)
        #expect(!history.meter.isSilent)
        #expect(history.completedLevels.first == MicrophoneLevelScale.displayLevel(forDecibels: -20))
        feed(&history, -70, seconds: 0.1)
        #expect(history.meter == .silent)
    }

    @Test func slideDistanceFollowsCapturedAudioTimeNotTicks() {
        var history = MicrophoneLevelHistory()
        history.append(window(-20, seconds: 0.03))
        #expect(abs(history.meter.currentSliceProgress - 0.3) < 1e-9)
        history.append(window(-20, seconds: 0.03))
        #expect(abs(history.meter.currentSliceProgress - 0.6) < 1e-9)
        // One read that crosses a boundary finishes that slice and starts the next.
        history.append(window(-20, seconds: 0.05))
        #expect(abs(history.meter.currentSliceProgress - 0.1) < 1e-9)
        #expect(history.completedLevels.last == MicrophoneLevelScale.displayLevel(forDecibels: -20))
    }

    @Test func noCapturedAudioMeansNoMotion() {
        var history = MicrophoneLevelHistory()
        feed(&history, -20, seconds: 0.25)
        let before = history
        // A stalled device or closing capture delivers no frames: hold the last frame.
        let rejected: [MicrophoneLevelWindow] = [
            .empty,
            MicrophoneLevelWindow(duration: .nan, rmsDecibels: -20),
            MicrophoneLevelWindow(duration: -1, rmsDecibels: -20),
            MicrophoneLevelWindow(duration: .infinity, rmsDecibels: -20)
        ]
        for window in rejected {
            let appended = history.append(window)
            #expect(!appended)
        }
        #expect(history == before)
    }

    @Test func historyMemoryIsFixedHoweverLongTheRecording() {
        var history = MicrophoneLevelHistory()
        // One hour of 100 ms reads.
        for index in 0..<36_000 {
            history.append(window(index.isMultiple(of: 7) ? -20 : -70, seconds: 0.1))
        }
        #expect(history.completedLevels.count == MicrophoneLevelHistory.completedSliceCount)
        #expect(history.meter.levels.count == MicrophoneLevelHistory.completedSliceCount + 1)
        // One hour-long read (a stall) still touches only one history's worth of slices.
        history.append(window(-20, seconds: 3_600))
        let level = MicrophoneLevelScale.displayLevel(forDecibels: -20)
        #expect(history.completedLevels == Array(repeating: level, count: MicrophoneLevelHistory.completedSliceCount))
        #expect(history.meter.levels.count == MicrophoneLevelHistory.completedSliceCount + 1)
    }

    @Test func aCoalescedReadKeepsTheCapturedFractionalSlicePhase() {
        var history = MicrophoneLevelHistory()
        history.append(window(-20, seconds: 0.037))
        history.append(window(-20, seconds: 3_600.041))
        #expect(abs(history.meter.currentSliceProgress - 0.78) < 1e-7)
        #expect(history.completedLevels.count == MicrophoneLevelHistory.completedSliceCount)
    }

    // MARK: Loudness scale and audio-thread accumulation

    @Test func scaleIsLinearInDecibelsWithAFlatQuietFloor() {
        let scale = MicrophoneLevelScale.self
        #expect(scale.displayLevel(forDecibels: MicrophoneLevelAccumulator.silenceDecibels) == 0)
        #expect(scale.displayLevel(forDecibels: -58) == 0) // a typical quiet room
        #expect(scale.displayLevel(forDecibels: scale.silenceFloorDecibels) == 0)
        #expect(scale.displayLevel(forDecibels: scale.fullScaleDecibels) == 1)
        #expect(scale.displayLevel(forDecibels: 0) == 1)
        #expect(scale.displayLevel(forDecibels: .nan) == 0)
        #expect(scale.displayLevel(forDecibels: .infinity) == 1)
        let midpoint = (scale.silenceFloorDecibels + scale.fullScaleDecibels) / 2
        #expect(abs(scale.displayLevel(forDecibels: midpoint) - 0.5) < 1e-5)
        // Stronger input always draws stronger, in equal steps: no hidden boost curve.
        var previous: Float = -1
        var steps: [Float] = []
        for decibels in stride(from: scale.silenceFloorDecibels + 6, through: scale.fullScaleDecibels, by: 6) {
            let level = scale.displayLevel(forDecibels: decibels)
            #expect(level > previous)
            if previous >= 0 { steps.append(level - previous) }
            previous = level
        }
        #expect((steps.max() ?? 0) - (steps.min() ?? 0) < 1e-5)
    }

    @Test func accumulatorMeasuresEveryCapturedBufferNotOnlyTheLatest() {
        var accumulator = MicrophoneLevelAccumulator()
        #expect(accumulator.window == .empty)
        // 10 ms of a 0.1-amplitude signal, then 10 ms of digital silence. The old meter kept
        // only the newest buffer, so this tick would have read as silence.
        accumulator.addBuffer(squareSum: 480 * 0.01, frameCount: 480, sampleRate: 48_000)
        accumulator.addBuffer(squareSum: 0, frameCount: 480, sampleRate: 48_000)
        let window = accumulator.window
        #expect(abs(window.duration - 0.02) < 1e-12)
        // Energy-weighted RMS: sqrt(4.8 / 960) ≈ 0.0707, or −23.01 dBFS.
        #expect(abs(window.rmsDecibels - -23.0103) < 0.01)
        // A device switch can change the callback rate mid-window; time stays exact.
        accumulator.addBuffer(squareSum: 0, frameCount: 441, sampleRate: 44_100)
        #expect(abs(accumulator.window.duration - 0.03) < 1e-12)
        // Malformed buffers add neither energy nor time.
        let valid = accumulator.window
        accumulator.addBuffer(squareSum: .nan, frameCount: 480, sampleRate: 48_000)
        accumulator.addBuffer(squareSum: -1, frameCount: 480, sampleRate: 48_000)
        accumulator.addBuffer(squareSum: 1, frameCount: 0, sampleRate: 48_000)
        accumulator.addBuffer(squareSum: 1, frameCount: 480, sampleRate: 0)
        accumulator.addBuffer(squareSum: 1, frameCount: 480, sampleRate: .infinity)
        accumulator.addBuffer(squareSum: 1, frameCount: 480, sampleRate: .leastNonzeroMagnitude)
        #expect(accumulator.window == valid)
    }

    @Test func levelWindowReplayKeepsTimeAndRelativeHeights() throws {
        let reference = try replayReference()
        var history = MicrophoneLevelHistory()
        var minimum: Float = 1
        var maximum: Float = 0
        for (index, sample) in reference.samples.enumerated() {
            let end = index + 1 < reference.samples.count ? reference.samples[index + 1].at : reference.seconds
            let duration = end - sample.at
            #expect(duration > 0 && duration.isFinite)
            history.append(window(sample.rmsDb, seconds: duration))
            let expected = MicrophoneLevelScale.displayLevel(forDecibels: sample.rmsDb)
            minimum = min(minimum, expected)
            maximum = max(maximum, expected)
            // A read can finish a slice. Its sound must remain in the current or
            // immediately preceding slot, never disappear at that boundary. — GPT-6.1 Sol
            #expect((history.meter.levels.suffix(2).max() ?? 0) + 1e-6 >= expected)
            #expect(history.meter.levels.count == MicrophoneLevelHistory.completedSliceCount + 1)
            #expect(history.meter.levels.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
        }
        #expect(maximum - minimum > 0.3)
        let phase = reference.seconds.truncatingRemainder(dividingBy: MicrophoneLevelHistory.sliceDuration)
            / MicrophoneLevelHistory.sliceDuration
        let error = abs(history.meter.currentSliceProgress - phase)
        #expect(min(error, abs(error - 1)) < 1e-5)
        if ProcessInfo.processInfo.environment["VIPP_WAVEFORM_REPLAY_FILE"] != nil {
            print("Measured input envelope replay passed: \(reference.samples.count) windows, \(reference.seconds) seconds")
        }
    }

    // MARK: Drawing

    @Test func drawingDependsOnlyOnTheMeasuredMeter() async throws {
        let meter = AudioMeter(levels: (0...15).map { Float($0 % 4) / 3 }, currentSliceProgress: 0.4)
        let first = AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: true)
        // The old ripple advanced about one radian every 125 ms of wall-clock time.
        try await Task.sleep(for: .milliseconds(150))
        #expect(AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: true) == first)
    }

    @Test func louderSlicesDrawTallerBrighterBarsAndSilenceStaysBlank() throws {
        for width in [CGFloat(73), 543, 1100] {
            for slides in [false, true] {
                #expect(AudioVisualizerLayout.bars(for: .silent, width: width, slidesWithCapturedAudio: slides).isEmpty)
            }
        }

        var previous: AudioVisualizerLayout.Bar?
        for level: Float in [0.001, 0.25, 0.5, 1] {
            let meter = AudioMeter(levels: Array(repeating: level, count: 16), currentSliceProgress: 0)
            let newest = try #require(AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: true).last)
            if let previous {
                #expect(newest.frame.height > previous.frame.height)
                #expect(newest.opacity > previous.opacity)
            }
            previous = newest
        }
        #expect(previous?.frame.height == AudioVisualizerLayout.height)
    }

    @Test func newestSoundIsOnTheRightAndOldestOnTheLeft() {
        let newestOnly = AudioVisualizerLayout.bars(for: meter(loudAges: [0]), slidesWithCapturedAudio: false)
        #expect(newestOnly.last?.frame.height == AudioVisualizerLayout.height)
        #expect(newestOnly.count == 1)
        // Age 14 is the oldest slice still on screen when bars do not slide.
        let oldestOnly = AudioVisualizerLayout.bars(for: meter(loudAges: [14]), slidesWithCapturedAudio: false)
        #expect(oldestOnly.first?.frame.height == AudioVisualizerLayout.height)
        #expect(oldestOnly.first?.frame.minX == 0)
        // Every bar stays in the unchanged 73 × 28 pt slot, centred vertically.
        #expect(AudioVisualizerLayout.width == 73 && AudioVisualizerLayout.height == 28)
        for bar in newestOnly + oldestOnly {
            #expect(bar.frame.minY >= 0 && bar.frame.maxY <= AudioVisualizerLayout.height)
            #expect(abs(bar.frame.midY - AudioVisualizerLayout.height / 2) < 1e-9)
            #expect(bar.frame.maxX > 0 && bar.frame.minX < AudioVisualizerLayout.width)
        }
    }

    @Test func reduceMotionStepsWholeBarsInsteadOfSliding() {
        let pitch = AudioVisualizerLayout.barPitch
        let meter = AudioMeter(levels: (0...15).map { Float($0) / 15 }, currentSliceProgress: 0.6)
        let stepped = AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: false)
        let sliding = AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: true)
        for bar in stepped {
            let slot = bar.frame.minX / pitch
            #expect(abs(slot - slot.rounded()) < 1e-9)
        }
        let edge = AudioVisualizerLayout.width - AudioVisualizerLayout.barWidth
        #expect(stepped.last?.frame.minX == edge)
        #expect(abs((sliding.last?.frame.minX ?? 0) - (edge - 0.6 * pitch)) < 1e-9)
        // The same slices keep the same heights either way; only position differs.
        #expect(stepped.last?.frame.height == sliding.last?.frame.height)
    }

    @Test func widerWaveformShowsMoreMeasuredSlicesAtTheSameBarWidth() throws {
        let meter = meter(loudAges: [0, 80])
        let compact = AudioVisualizerLayout.bars(for: meter, slidesWithCapturedAudio: false)
        let wide = AudioVisualizerLayout.bars(for: meter, width: 613, slidesWithCapturedAudio: false)
        let veryWide = AudioVisualizerLayout.bars(for: meter, width: 1_100, slidesWithCapturedAudio: false)
        #expect(compact.filter { $0.frame.height == AudioVisualizerLayout.height }.count == 1)
        let peaks = wide.filter { $0.frame.height == AudioVisualizerLayout.height }
        #expect(peaks.count == 2)
        #expect(try #require(peaks.first).frame.minX == 210)
        #expect(try #require(peaks.last).frame.maxX == 613)
        #expect(wide.allSatisfy { $0.frame.width == AudioVisualizerLayout.barWidth })
        #expect(wide.count == 2)
        #expect(veryWide.count == 2)
        #expect(veryWide.last?.frame.maxX == 1_100)
        #expect(AudioVisualizerLayout.bars(for: meter, width: 0, slidesWithCapturedAudio: true).isEmpty)
    }

    // MARK: Production wiring

    @Test func waveformCodeHasNoClockRandomnessOrRipple() throws {
        let file = try source("VoiceInk/Views/Recorder/AudioVisualizerView.swift")
        let start = try #require(file.range(of: "struct AudioVisualizer: View {"))
        let end = try #require(file.range(of: "// MARK: - Processing Status Display", range: start.upperBound..<file.endIndex))
        let code = file[start.lowerBound..<end.lowerBound]
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        for forbidden in ["sin(", "cos(", "pow(", "Date(", "TimelineView", "timeIntervalSince",
                          "random", "withAnimation", ".animation(", "Timer", "phases"] {
            #expect(!code.contains(forbidden), "AudioVisualizer must not use \(forbidden)")
        }
        #expect(code.contains("AudioVisualizerLayout.bars("))
        #expect(code.contains("width: size.width"))
        #expect(!code.contains("GeometryReader"))
        #expect(code.contains("reduceMotionForPreview ?? systemReduceMotion"))
        // The live view gets the same published history, not a copy it keeps itself.
        #expect(code.contains("past: RecentLoudness(audioMeter, slidesWithCapturedAudio: slidesWithCapturedAudio)"))

        // The spectrum may read its final pixel position, as the outline does, but it
        // owns no clock or state and sends no geometry back to the recorder.
        let spectrum = try source("VoiceInk/Views/Recorder/LiveSpectrumView.swift")
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        for forbidden in ["sin(", "cos(", "pow(", "Date(", "TimelineView", "random", "withAnimation",
                          ".animation(", "Timer", "@State", "@Published", "PreferenceKey", "onGeometryChange",
                          "onAppear", ".task", ".blur(", ".shadow("] {
            #expect(!spectrum.contains(forbidden), "LiveSpectrumView must not use \(forbidden)")
        }
        #expect(spectrum.contains("LiveSpectrumLayout.columns(for: spectrum"))
    }

    @Test func meterTickDrainsCapturedEnergyIntoOneBoundedHistory() throws {
        let recorder = try source("VoiceInk/Recorder.swift")
        let tick = try body(of: "    private func updateAudioMeter() {", in: recorder, until: "    // MARK: - Cleanup")
        #expect(tick.contains("recorder.drainMeterWindow()"))
        // The tick that measures a sound also gives it the gesture colour showing then.
        #expect(tick.contains("guard levelHistory.append(window, endingAt: waveformFrameDate, pulses: waveformPulses) else { return }"))
        #expect(tick.contains("if meter != audioMeter"))
        #expect(!tick.contains("averagePower") && !tick.contains("* 0.6"))
        // With the spectrum on, the same tick publishes the history as well. It used to
        // send empty levels, which left the live sound with no past to turn into.
        #expect(!tick.contains("levels: []"))
        #expect(tick.contains("meter.spectrum = frame ?? audioMeter.spectrum ?? SpectrumFrame.resting"))
        let heard = try #require(tick.range(of: "levelHistory.append(window,"))
        let published = try #require(tick.range(of: "var meter = levelHistory.meter"))
        let measured = try #require(tick.range(of: "spectrum.measure(recorder.spectrumSamples"))
        #expect(heard.lowerBound < published.lowerBound && published.lowerBound < measured.lowerBound)
        // One authoritative history: its declaration plus the reset, nothing per panel.
        #expect(recorder.components(separatedBy: "MicrophoneLevelHistory()").count - 1 == 2)

        let timer = try body(of: "    private func startAudioMeterTimer() {", in: recorder,
                             until: "    private func stopAudioMeter() {")
        let reset = try #require(timer.range(of: "resetAudioMeter()"))
        let resume = try #require(timer.range(of: "timer.resume()"))
        #expect(reset.lowerBound < resume.lowerBound)
        #expect(timer.contains("repeating: .milliseconds(33)"))
        #expect(timer.contains("levelHistory = MicrophoneLevelHistory(style: .spectrumTrail)"))
        let stopOldClock = try #require(timer.range(of: "stopAudioMeter()"))
        #expect(stopOldClock.lowerBound < reset.lowerBound)
        let resetBody = try body(of: "    private func resetAudioMeter() {", in: recorder,
                             until: "    private func scheduleCaptureRefresh(")
        let successorGuard = try #require(resetBody.range(of: "guard audioMeterUpdateTimer == nil else { return }"))
        let historyClear = try #require(resetBody.range(of: "levelHistory = MicrophoneLevelHistory()"))
        #expect(successorGuard.lowerBound < historyClear.lowerBound)
        // Pause, Stop and a new recording also forget the gesture, so it can't colour theirs.
        let stopBody = try body(of: "    private func stopAudioMeter() {", in: recorder,
                                until: "    private func resetAudioMeter() {")
        #expect(stopBody.contains("waveformPulses = RecorderWaveformPulses()"))

        // Pause closes the waveform before the hardware gate and clears it after; paused
        // audio is neither drawn nor joined to the resumed run.
        let pause = try body(of: "    func pauseRecording() async throws {", in: recorder,
                             until: "    func resumeRecording() async throws {")
        let stopMeter = try #require(pause.range(of: "stopAudioMeter()"))
        let hardwarePause = try #require(pause.range(of: "try currentRecorder.pauseRecording()"))
        let clear = try #require(pause.range(of: "resetAudioMeter()"))
        #expect(stopMeter.lowerBound < hardwarePause.lowerBound && hardwarePause.lowerBound < clear.lowerBound)

        // Microphone-off typing never starts the meter, so its waveform stays blank.
        let typingStart = try body(of: "        if initiallyPaused {", in: recorder,
                                   until: "        // Bind History metadata")
        #expect(typingStart.contains("return nil"))
        #expect(!typingStart.contains("startAudioMeterTimer()"))
        #expect(typingStart.contains("stopAudioMeter()") && typingStart.contains("resetAudioMeter()"))
    }

    @Test func audioThreadOnlyAddsScalarsUnderTheExistingMeterLock() throws {
        let core = try source("VoiceInk/CoreAudioRecorder.swift")
        let meters = try body(of: "    private func calculateMeters(", in: core,
                              until: "    private func convertAndWriteToFile(")
        let lock = try #require(meters.range(of: "meterLock.lock()"))
        let add = try #require(meters.range(of: "pendingMeterEnergy.addBuffer("))
        let unlock = try #require(meters.range(of: "meterLock.unlock()"))
        #expect(lock.lowerBound < add.lowerBound && add.lowerBound < unlock.lowerBound)
        for forbidden in ["DispatchQueue", "logger.", "Task", "NotificationCenter", ".append(", "print("] {
            #expect(!meters.contains(forbidden), "The real-time callback must not use \(forbidden)")
        }
        let reset = try body(of: "    private func resetMeters() {", in: core, until: "    // MARK: - Input Callback")
        #expect(reset.contains("pendingMeterEnergy = MicrophoneLevelAccumulator()"))
        // Only the main-queue tick drains it.
        #expect(try source("VoiceInk/Recorder.swift").components(separatedBy: ".drainMeterWindow()").count - 1 == 1)
    }

    @Test func mirroredPanelsShareTheOneObservedMeter() throws {
        let components = try source("VoiceInk/Views/Recorder/RecorderComponents.swift")
        #expect(components.components(separatedBy: "AudioVisualizer(audioMeter: recorder.audioMeter").count - 1 == 1)
        // Every mirror reports the gesture, including its end, to that one shared history.
        #expect(components.contains("recorder.showWaveformPulse(waveformPulse, reducedMotion: reduceMotion)"))
        for file in ["MiniRecorderView.swift", "NotchRecorderView.swift", "RecorderStackView.swift"] {
            let card = try source("VoiceInk/Views/Recorder/" + file)
            // Cards pass the recorder through; only RecorderStatusDisplay observes it.
            #expect(!card.contains("@ObservedObject var recorder"), "\(file)")
            #expect(!card.contains("audioMeter"), "\(file)")
        }
    }

    @Test @MainActor func waveformTintFadesBetweenAcceptedEventsAndBack() throws {
        let start = Date(timeIntervalSinceReferenceDate: 200)
        typealias Pulse = RecorderContextAcceptancePulse
        let selection = Pulse(kind: .selection, at: start)
        func tint(_ event: Pulse?, _ seconds: Double, still: Bool = false) -> RecorderWaveformTint {
            .at(start.addingTimeInterval(seconds), pulse: event, reducedMotion: still)
        }
        let normal = RecorderWaveformTint()
        #expect(tint(nil, 0.1) == normal)
        #expect(tint(selection, -0.01, still: true) == normal)
        #expect(tint(selection, 0) == normal)
        let env = EnvironmentValues()
        let half = try #require(tint(selection, 0.09).paint(in: env))
        #expect(abs(half.amount - 0.5) < 0.00001)
        let peak = try #require(tint(selection, 0.4).paint(in: env))
        #expect(peak.amount == 1)
        #expect(peak.ink == RecorderContextSweep.components(of: RecorderContextColor.selection, in: env))
        let out = try #require(tint(selection, 0.95).paint(in: env))
        #expect(abs(out.amount - 0.5) < 0.00001)
        #expect(tint(selection, RecorderWaveformTint.duration) == normal)
        #expect(tint(selection, 0, still: true) == tint(selection, 0.4))
        #expect(tint(selection, RecorderContextSweep.stillDuration, still: true) == normal)
        var current = selection
        for i in 1...200 {
            let elapsed = Double(i) * 0.04
            let next = Pulse(kind: i.isMultiple(of: 2) ? .screenshot : .selection,
                             at: start.addingTimeInterval(elapsed)).replacing(current)
            #expect(tint(next, elapsed) == tint(current, elapsed))
            current = next
        }
        let end = try #require(tint(current, 8.2).paint(in: env))
        #expect(end.ink == RecorderContextSweep.components(of: RecorderContextColor.screenshot, in: env))
        #expect(tint(current, 10) == normal)
        let cancelled = Pulse(kind: .noPaste, at: start)
        let red = try #require(tint(cancelled, 0.3).paint(in: env))
        #expect(red.ink == RecorderContextSweep.components(of: RecorderContextColor.noPaste, in: env))
    }

    @Test @MainActor func waveformTintChangesOnlyInkOnBothMeters() throws {
        let origin = Date(timeIntervalSinceReferenceDate: 22)
        let selection = RecorderContextAcceptancePulse(kind: .selection, at: origin)
        let screenshot = RecorderContextAcceptancePulse(kind: .screenshot, at: origin.addingTimeInterval(0.4))
            .replacing(selection)
        let analyser = try #require(MicrophoneSpectrum())
        let samples = SpectrumSamples()
        let pcm = mix(vowel + consonant)
        samples.offer(pcm, count: pcm.count)
        let frame = try #require(analyser.measure(samples, elapsed: 0.033))
        let speech = AudioMeter(levels: [], currentSliceProgress: 0, spectrum: frame)
        let quiet = AudioMeter(levels: [], currentSliceProgress: 0, spectrum: .resting)
        let history = meter(loudAges: [0, 2, 4, 8])
        // The shipping row: speech with its trail, a trail behind silence, and full rest.
        var spoken = MicrophoneLevelHistory(style: .spectrumTrail)
        feed(&spoken, -18, seconds: 0.4)
        feed(&spoken, -70, seconds: 0.2)
        feed(&spoken, -24, seconds: 0.53)
        let joinedVoice = joined(spoken, frame)
        feed(&spoken, -70, seconds: 0.5)
        let joinedTrail = joined(spoken)
        let joinedRest = joined(MicrophoneLevelHistory(style: .spectrumTrail))
        for scale: CGFloat in [1, 2] {
            for reduced in [false, true] {
                for (label, meter) in [("voice", speech), ("history", history), ("dots", quiet),
                                       ("joined voice", joinedVoice), ("joined trail", joinedTrail),
                                       ("joined rest", joinedRest)] {
                    let size = CGSize(width: 240, height: MiniRecorderLayoutMetrics.controlBarHeight)
                    func draw(_ seconds: Double, _ name: String) throws -> NSBitmapImageRep {
                        let tint = RecorderWaveformTint.at(origin.addingTimeInterval(seconds),
                            pulse: seconds < 0.4 ? selection : screenshot, reducedMotion: reduced)
                        if name == "normal" || name == "final" {
                            #expect(tint == RecorderWaveformTint())
                            #expect(tint.paint(in: EnvironmentValues()) == nil)
                        }
                        // The spectrum takes the colour of now. The original bars show only
                        // sound already heard, so their colour arrives with each slice.
                        var shown = meter
                        if label == "history" {
                            shown.marks = Array(repeating: tint, count: meter.levels.count)
                        }
                        let root = AudioVisualizer(audioMeter: shown, color: .white, isActive: true,
                            fillsAvailableWidth: true, reduceMotionForPreview: reduced, tint: tint)
                            .frame(width: size.width, height: size.height)
                        let renderer = ImageRenderer(content: root.environment(\.displayScale, scale))
                        renderer.scale = scale
                        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                        if scale == 2, !reduced, label == "joined voice",
                           let directory = ProcessInfo.processInfo.environment["VIPP_WAVEFORM_SNAPSHOT_DIR"] {
                            let data = try #require(image.representation(using: .png, properties: [:]))
                            // This can be the first render in a clean release job.
                            let folder = URL(fileURLWithPath: directory, isDirectory: true)
                            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                            try data.write(to: folder.appendingPathComponent("waveform-tint-\(name).png"))
                        }
                        return image
                    }
                    let normal = try draw(-1, "normal")
                    let blue = try draw(0.3, "selection")
                    let purple = try draw(0.8, "screenshot")
                    let final = try draw(2, "final")
                    let delta = changedRegion(blue, purple, hostSize: size, minimumDifference: 0.08)
                    #expect(delta.count > 0, "\(label) \(scale) \(reduced)")
                    // The same untinted gradient rendered twice differed by one
                    // red step even on opaque pixels. For 3/255 alpha one step
                    // becomes 85 in straight RGB. Compare the light visible on
                    // the black card, keeping coverage and tint expiry exact.
                    // Found and fixed by GPT-6.3 Astra. A gesture may now brighten ink,
                    // but only where the untinted row already had some. — Claude Opus 5.6
                    var biggestStep = 0
                    var alphaChange = 0
                    for y in 0..<normal.pixelsHigh {
                        for x in 0..<normal.pixelsWide {
                            guard let first = normal.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                                  let last = final.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                                Issue.record("Missing waveform pixel")
                                return
                            }
                            let a = first.alphaComponent
                            if a != last.alphaComponent { alphaChange += 1 }
                            for tinted in [blue, purple] {
                                let glow = tinted.colorAt(x: x, y: y)?.alphaComponent ?? 0
                                if glow + 0.005 < a || (a < 0.01 && glow > 0.05) { alphaChange += 1 }
                            }
                            let difference = max(abs(first.redComponent - last.redComponent),
                                                 abs(first.greenComponent - last.greenComponent),
                                                 abs(first.blueComponent - last.blueComponent))
                            biggestStep = max(biggestStep, Int((255 * a * difference).rounded()))
                        }
                    }
                    #expect(alphaChange == 0)
                    #expect(biggestStep <= 2)
                }
            }
        }
    }

    // MARK: Gesture colours stay with their words

    @Test @MainActor func speechKeepsTheColourThatShowedWhileItWasSaid() throws {
        let env = EnvironmentValues()
        let none = RecorderWaveformTint()
        let end = MicrophoneLevelHistory.completedSliceCount
        for style: MicrophoneLevelHistory.Style in [.spectrumTrail, .bars] {
            let perSecond = style == .spectrumTrail ? 20 : 10
            var timeline = GestureTimeline(style)
            timeline.hear(-20, seconds: 1)
            #expect(timeline.history.meter.marks.isEmpty)

            timeline.gesture(.selection)
            timeline.hear(-20, seconds: 2)
            #expect(timeline.tint == none)
            let highlighted = timeline.history.meter
            #expect(highlighted.marks.count == highlighted.levels.count)
            // Words from before the highlight, or after its colour faded, have none.
            #expect(highlighted.marks[..<(end - 2 * perSecond)].allSatisfy { $0 == none })
            let during = Array(highlighted.marks[(end - 2 * perSecond)..<end])
            #expect(during.suffix(perSecond * 7 / 10).allSatisfy { $0 == none })
            #expect(during.filter { $0.amount == 1 }.count >= perSecond * 4 / 10)
            let blue = try #require(during[perSecond * 4 / 10].paint(in: env))
            #expect(blue.ink == RecorderContextSweep.components(of: RecorderContextColor.selection, in: env))

            // A later screenshot colours its own words and leaves the earlier ones exactly alone.
            timeline.gesture(.screenshot)
            timeline.hear(-20, seconds: 1)
            let both = timeline.history.meter.marks
            #expect(Array(both[(end - 3 * perSecond)..<(end - perSecond)]) == during)
            let purple = try #require(both[end - perSecond * 6 / 10].paint(in: env))
            #expect(purple.ink == RecorderContextSweep.components(of: RecorderContextColor.screenshot, in: env))
        }
    }

    /// A busy main thread can deliver two seconds of sound in one read. Each part still
    /// takes the colour of its own moment.
    @Test @MainActor func oneLateReadSplitsItsSoundAtEachGesture() throws {
        let env = EnvironmentValues()
        let none = RecorderWaveformTint()
        let blue = RecorderContextSweep.components(of: RecorderContextColor.selection, in: env)
        let purple = RecorderContextSweep.components(of: RecorderContextColor.screenshot, in: env)
        let start = Date(timeIntervalSinceReferenceDate: 900)
        let selection = RecorderContextAcceptancePulse(kind: .selection, at: start)
        let screenshot = RecorderContextAcceptancePulse(kind: .screenshot, at: start.addingTimeInterval(0.5))
            .replacing(selection)
        var pulses = RecorderWaveformPulses()
        pulses.show(selection, reducedMotion: false)
        // Three mirrored panels report each gesture.
        for _ in 0..<3 { pulses.show(screenshot, reducedMotion: false) }
        var history = MicrophoneLevelHistory(style: .spectrumTrail)
        history.append(window(-20, seconds: 2), endingAt: start.addingTimeInterval(1), pulses: pulses)
        let marks = history.meter.marks
        let end = MicrophoneLevelHistory.completedSliceCount
        #expect(marks[..<(end - 20)].allSatisfy { $0 == none })
        #expect(marks[end - 14].paint(in: env)?.ink == blue)
        #expect(marks[end - 4].paint(in: env)?.ink == purple)
        // Taking the gesture back stops it colouring anything else.
        pulses.show(nil, reducedMotion: false)
        #expect(pulses.tint(at: start.addingTimeInterval(0.8)) == none)

        // Gestures four times a second, for longer than the history: fixed size, and the
        // last two still show their own colours.
        var busy = GestureTimeline()
        for index in 0..<100 {
            busy.gesture(index.isMultiple(of: 2) ? .selection : .screenshot)
            busy.hear(-20, seconds: 0.25)
        }
        let recent = busy.history.meter.marks
        #expect(recent.count == end + 1)
        #expect(recent.allSatisfy { (0...1).contains($0.amount) })
        #expect(recent[end - 6].paint(in: env)?.ink == blue)
        #expect(recent[end - 1].paint(in: env)?.ink == purple)
    }

    @Test func aGestureInSilenceNeverColoursTheWordBeforeIt() throws {
        var quiet = GestureTimeline()
        quiet.gesture(.screenshot)
        quiet.hear(-70, seconds: 0.4)
        #expect(quiet.tint.amount == 1)
        // Silence has nothing to mark, so it stays the same frame on every mirror.
        #expect(joined(quiet.history) == joined(MicrophoneLevelHistory(style: .spectrumTrail)))

        // The word ends part-way through a slice that the gesture then shares.
        var spoken = GestureTimeline()
        spoken.hear(-12, seconds: 0.53)
        spoken.gesture(.selection)
        spoken.hear(-70, seconds: 0.3)
        #expect(spoken.tint.amount == 1)
        #expect(spoken.history.meter.marks.isEmpty)
        let past = try instrument(joined(spoken.history), spectrumPixels(240, displayScale: 2)).filter { $0.isPast }
        #expect(past.contains { $0.mark == RecorderWaveformTint() })
        #expect(past.allSatisfy { ($0.mark?.amount ?? 0) == 0 })
        // The dots beside the live sound belong to it, so they follow its colour instead.
        #expect(past.last?.mark == nil)

        // The next word is coloured up to its edge, and the older one still isn't.
        spoken.hear(-12, seconds: 0.2)
        spoken.hear(-70, seconds: 0.2)
        let words = try instrument(joined(spoken.history), spectrumPixels(240, displayScale: 2))
            .filter { $0.isPast && $0.mark != nil }
        let firstColoured = try #require(words.firstIndex { ($0.mark?.amount ?? 0) > 0 })
        #expect(firstColoured > 0)
        #expect(words[firstColoured...].allSatisfy { ($0.mark?.amount ?? 0) > 0.6 })
    }

    @Test func gestureColourTravelsLeftWithItsWords() throws {
        let pixels = spectrumPixels(540, displayScale: 2)
        let pointsPerSecond = LiveSpectrumLayout.pointsPerSlice * 20
        for reduced in [false, true] {
            var timeline = GestureTimeline(reducedMotion: reduced)
            func columns() throws -> [LiveSpectrumLayout.Column] {
                try instrument(joined(timeline.history), pixels, slides: !reduced)
            }
            timeline.hear(-16, seconds: 1.5)
            timeline.gesture(.selection)
            timeline.hear(-16, seconds: 0.4)
            // The trail starts in the live sound's colour, so the join has no seam.
            let entering = try columns().last { $0.isPast }
            #expect(timeline.tint.amount == 1 && entering?.mark == timeline.tint)

            timeline.hear(-16, seconds: 1.6)
            #expect(timeline.tint == RecorderWaveformTint())
            let left = try columns()
            let join = try #require(left.first { !$0.isPast }?.live.minX)
            let faded: CGFloat = reduced ? 1.35 : 0.65
            var strong: [CGFloat] = []
            for column in left where column.isPast {
                let age: CGFloat = (join - column.live.midX) / pointsPerSecond
                let amount: Double = column.mark?.amount ?? 0
                let label = "\(age) s ago, Reduce Motion \(reduced): \(amount)"
                // Two seconds on, the sound now and everything before the gesture are normal.
                if age > 2.05 || age < faded { #expect(amount == 0, "\(label)") }
                if age > 1.45 && age < 1.75 { #expect(amount == 1, "\(label)") }
                if amount == 1 { strong.append(column.live.midX) }
            }
            #expect(strong.count > 8)

            timeline.hear(-16, seconds: 0.5)
            var later: [CGFloat] = []
            for column in try columns() where column.isPast && column.mark?.amount == 1 {
                later.append(column.live.midX)
            }
            #expect(!later.isEmpty)
            func mean(_ values: [CGFloat]) -> CGFloat {
                var total: CGFloat = 0
                for value in values { total += value }
                return total / CGFloat(max(1, values.count))
            }
            let travel: CGFloat = mean(strong) - mean(later)
            let halfASecond: CGFloat = pointsPerSecond / 2
            #expect(abs(travel - halfASecond) < 2.1, "moved \(travel) pt")
        }
    }

    /// Ethan wants to notice the colour “from the corner of my eye”.
    @Test @MainActor func gestureInkIsStrongerButPaintsNothingInSilence() throws {
        let start = Date(timeIntervalSinceReferenceDate: 70)
        let white = RecorderNeonSpectrum.Components(red: 1, green: 1, blue: 1)
        for kind: RecorderContextAcceptancePulse.Kind in [.selection, .screenshot] {
            let tint = RecorderWaveformTint.at(start.addingTimeInterval(0.3),
                pulse: RecorderContextAcceptancePulse(kind: kind, at: start), reducedMotion: false)
            #expect(tint.lifted(0) == 0 && tint.lifted(1) == 1)
            #expect(tint.lifted(LiveSpectrumLayout.quietOpacity) > 0.4)
            var previous = 0.0
            for opacity in stride(from: 0.05, through: 0.95, by: 0.05) {
                #expect(tint.lifted(opacity) > max(previous, opacity))
                #expect(RecorderWaveformTint().lifted(opacity) == opacity)
                previous = tint.lifted(opacity)
            }
            for scheme in [ColorScheme.light, .dark] {
                var env = EnvironmentValues()
                env.colorScheme = scheme
                let paint = try #require(tint.paint(in: env))
                // The centre is nearly all gesture colour. It used to keep a quarter white.
                let centre = RecorderContextSweep.components(of: paint.core(white), in: env)
                let leftover = RecorderContextSweep.squaredDistance(centre, paint.ink)
                #expect(leftover < 0.01 * RecorderContextSweep.squaredDistance(white, paint.ink), "\(kind) \(scheme)")
            }
        }
    }

    /// The shipping drawing through a highlight and then a screenshot, in ordinary phrases.
    /// With VIPP_WAVEFORM_SNAPSHOT_DIR set it saves every step for a look by eye.
    @Test @MainActor func renderedGestureColourStaysOnItsWordsAsTheyMoveLeft() throws {
        let analyser = try #require(MicrophoneSpectrum())
        let samples = SpectrumSamples()
        let pcm = mix(vowel)
        samples.offer(pcm, count: pcm.count)
        let voice = try #require(analyser.measure(samples, elapsed: 0.033))
        let rows: [(name: String, width: CGFloat, style: MicrophoneLevelHistory.Style)] = [
            ("trail", 480, .spectrumTrail), ("compact", 73, .spectrumTrail), ("bars", 480, .bars)
        ]
        for row in rows {
            let hasSpectrum = row.style == .spectrumTrail
            let size = CGSize(width: row.width, height: MiniRecorderLayoutMetrics.controlBarHeight)
            let speed: CGFloat = hasSpectrum ? 60 : 50
            for scale: CGFloat in [1, 2] {
                let resting = try instrument(joined(MicrophoneLevelHistory(style: .spectrumTrail)),
                                             spectrumPixels(row.width, displayScale: scale))
                let join = try #require(resting.first { !$0.isPast }?.live.minX)
                // Where a sound starts moving left.
                let edge: CGFloat = hasSpectrum ? join : row.width
                /// Where a sound from this long ago is drawn.
                func place(secondsAgo: CGFloat) -> CGFloat { edge - secondsAgo * speed }
                // Room for one bar, or one slice easing into the next.
                let slack: CGFloat = 6
                for reduced in [false, true] {
                    let label = "\(row.name), display \(scale)x, Reduce Motion \(reduced)"
                    func draw(_ timeline: GestureTimeline, coloured: Bool,
                              saving step: String? = nil) throws -> NSBitmapImageRep {
                        var meter = timeline.history.meter
                        if hasSpectrum { meter.spectrum = voice }
                        if !coloured { meter.marks = [] }
                        let root = AudioVisualizer(audioMeter: meter, color: .white, isActive: true,
                                                   fillsAvailableWidth: true, reduceMotionForPreview: reduced,
                                                   tint: coloured ? timeline.tint : RecorderWaveformTint())
                            .frame(width: size.width, height: size.height).background(Color.black)
                        let renderer = ImageRenderer(content: root.environment(\.displayScale, scale)
                            .environment(\.colorScheme, .dark))
                        renderer.scale = scale
                        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                        if let step, scale == 2,
                           let directory = ProcessInfo.processInfo.environment["VIPP_WAVEFORM_SNAPSHOT_DIR"] {
                            let folder = URL(fileURLWithPath: directory, isDirectory: true)
                            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                            let data = try #require(image.representation(using: .png, properties: [:]))
                            try data.write(to: folder.appendingPathComponent(
                                "gesture-\(row.name)-\(reduced ? "still" : "moving")-\(step).png"))
                        }
                        return image
                    }
                    /// Everything a gesture changed, compared with the same sound unmarked.
                    /// Below the usual threshold, because the trail is fainter near its end.
                    func colour(_ timeline: GestureTimeline, _ step: String) throws -> PixelRegion {
                        changedRegion(try draw(timeline, coloured: false),
                                      try draw(timeline, coloured: true, saving: step),
                                      hostSize: size, minimumDifference: 0.15)
                    }

                    var timeline = GestureTimeline(row.style, reducedMotion: reduced)
                    timeline.talk(phrases: 3)
                    // A gesture in the pause after these words lights only the sound now.
                    var pausing = timeline
                    pausing.gesture(.screenshot)
                    pausing.hear(-70, seconds: 0.3)
                    let live = try colour(pausing, "0-pause")
                    if hasSpectrum {
                        #expect(live.count > 0 && live.maxX > join, "\(label)")
                        #expect(live.minX >= join - LiveSpectrumLayout.restReach - 1, "\(label): \(live)")
                    } else {
                        #expect(live.count == 0, "\(label): \(live)")
                    }

                    timeline.gesture(.selection)
                    timeline.talk(phrases: 1)
                    let during = try colour(timeline, "1-during")
                    #expect(during.count > 0 && during.minX < edge, "\(label): \(during)")
                    #expect(during.minX >= place(secondsAgo: 0.5) - slack, "\(label): \(during)")
                    if hasSpectrum { #expect(during.maxX > join, "\(label)") }

                    timeline.talk(phrases: 3)
                    let left = try colour(timeline, "2-left")
                    if row.name == "compact" {
                        // This slot shows under half a second, so the words have already gone.
                        #expect(left.count == 0, "\(label): \(left)")
                        continue
                    }
                    #expect(left.count > 0, "\(label)")
                    #expect(left.minX >= place(secondsAgo: 2) - slack, "\(label): \(left)")
                    #expect(left.maxX <= place(secondsAgo: 0.7) + slack, "\(label): \(left)")
                    timeline.talk(phrases: 1)
                    let further = try colour(timeline, "3-further")
                    let travel: CGFloat = left.minX - further.minX
                    #expect(abs(travel - speed / 2) < 4.5, "\(label): moved \(travel) pt")

                    // Both colours stay visible, each on its own words.
                    timeline.gesture(.screenshot)
                    timeline.talk(phrases: 2)
                    let both = try colour(timeline, "4-both")
                    #expect(both.minX < place(secondsAgo: 2.5), "\(label): \(both)")
                    #expect(both.maxX > place(secondsAgo: 1), "\(label): \(both)")
                }
            }
        }
    }

    // MARK: Native renders

    @Test @MainActor func visualizerLeavesSilenceBlankAndDrawsFullBarsForLoudSound() async throws {
        let size = CGSize(width: AudioVisualizerLayout.width, height: AudioVisualizerLayout.height)
        let loud = meter(loudAges: Set(0...15))
        func render(_ meter: AudioMeter, isActive: Bool = true,
                    reduceMotion: Bool = true) async throws -> NSBitmapImageRep {
            let root = AudioVisualizer(audioMeter: meter, color: .white, isActive: isActive,
                                       reduceMotionForPreview: reduceMotion)
                .frame(width: size.width, height: size.height)
                .background(Color.black)
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: root)
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap
        }

        let silentImage = try await render(.silent)
        let loudImage = try await render(loud)
        let silent = paintedExtent(silentImage, pointHeight: size.height)
        let full = paintedExtent(loudImage, pointHeight: size.height)
        // Quiet startup paints no bars; loud sound still fills the slot.
        #expect(silent.count == 0)
        #expect(full.maxY - full.minY >= 26, "loud rows \(full.minY)...\(full.maxY)")
        #expect(full.count > 0)
        // An inactive waveform ignores the meter entirely.
        let inactive = try await render(loud, isActive: false)
        #expect(changedRegion(silentImage, inactive, hostSize: size).count == 0)

        // Sliding moves the newest bar left by the captured fraction of its slice; Reduce
        // Motion keeps it on the right-hand slot.
        let partial = AudioMeter(levels: zeros(15) + [1], currentSliceProgress: 0.6)
        let stepped = paintedExtent(try await render(partial, reduceMotion: true), pointHeight: size.height)
        let slid = paintedExtent(try await render(partial, reduceMotion: false), pointHeight: size.height)
        let shift = stepped.maxX - slid.maxX
        #expect(shift > 2 && shift < 4, "slide shift \(shift) pt")
    }

    @Test @MainActor func miniAndNotchCardsDrawInjectedMeterNewestOnTheRightAtEveryScale() async throws {
        // The Recording Outline flows with the wall clock. A private suite turns it off so
        // the only pixels that can differ between renders belong to the waveform.
        let suiteName = "AgentFlowTests.Waveform.\(UUID().uuidString)"
        let outlineOff = try #require(UserDefaults(suiteName: suiteName))
        outlineOff.set(false, forKey: RecorderCaptureOutlinePreference.preferenceKey)
        defer { outlineOff.removePersistentDomain(forName: suiteName) }
        // Both real cards also draw the focused app's icon on the far right. A
        // different frontmost app between two frames of silence would look like
        // sound outside the meter. Keep that input fixed in this test process
        // without activating any app or excluding pixels. — GPT-6.3 Astra
        let focus = ActiveWindowService.shared
        let previousApp = focus.currentApplication
        let fixtureApp = NSRunningApplication.current
        defer { focus.currentApplication = previousApp }
        focus.currentApplication = fixtureApp
        let recorder = WaveformFixtureRecorder()
        let assistant = AssistantSession()
        let state = WaveformCardState()
        let input = try #require(RecordingInputDeviceSnapshot(name: "Scarlett 18i8 USB", uid: "fixture-input"))
        #expect(recorder.inputDeviceState.confirmDevice(input, for: recorder.inputDeviceState.beginCapture()))

        for style in ["mini", "mini-wide", "notch"] {
            let isNotch = style == "notch"
            let isWide = style == "mini-wide"
            let scales: [CGFloat] = isWide ? [1] : [0.5, 0.85, 1]
            state.showsRealtimeTranscriptHUD = isWide
            for scale in scales {
                let sourceSize = CGSize(
                    width: isNotch ? MiniRecorderLayoutMetrics.liveTranscriptWidth : isWide ? 950 : 640,
                    height: 160
                )
                let size = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
                let card: AnyView = !isNotch
                    ? AnyView(MiniRecorderView(stateProvider: state,
                        liveTranscriptHeight: 56, liveTranscriptWidth: sourceSize.width, recorder: recorder,
                        assistantSession: assistant, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                    : AnyView(NotchRecorderView(stateProvider: state, recorder: recorder,
                        assistantSession: assistant, notchWidth: 180, notchHeight: 32,
                        liveTranscriptHeight: 56, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                var motionSetting: Bool?
                let host = ScaledRecorderHostingView(rootView: AnyView(card
                    .background(WaveformMotionSetting { motionSetting = $0 })
                    .frame(width: sourceSize.width, height: sourceSize.height)
                    .defaultAppStorage(outlineOff)), scale: scale)
                panel.contentView = host
                panel.orderFrontRegardless()
                defer { panel.orderOut(nil); panel.close() }
                // Let the Notch's expand spring and the first layout settle before the
                // baseline, so later differences can only come from the meter.
                recorder.audioMeter = .silent
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(700))

                // One host is reused across meters, as the real mirrored panels are, so
                // this also proves the card follows Recorder's published meter.
                func render(_ name: String, _ meter: AudioMeter) async throws -> NSBitmapImageRep {
                    recorder.audioMeter = meter
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(250))
                    // The workspace observer can publish a new icon during the
                    // suspension above. Reset before synchronous layout and capture.
                    if focus.currentApplication != fixtureApp {
                        focus.currentApplication = fixtureApp
                    }
                    host.layoutSubtreeIfNeeded()
                    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    // Compare the same lossless pixels that the diagnostic saves, with
                    // independent storage across later host redraws. — GPT-6.1 Sol
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    if let directory = ProcessInfo.processInfo.environment["VIPP_WAVEFORM_SNAPSHOT_DIR"] {
                        let folder = URL(fileURLWithPath: directory, isDirectory: true)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        try data.write(to: folder.appendingPathComponent("\(style)-\(scale)-\(name).png"))
                    }
                    return try #require(NSBitmapImageRep(data: data))
                }

                let silent = try await render("silent", .silent)
                let loud = try await render("loud", meter(loudAges: Set(0...MicrophoneLevelHistory.completedSliceCount)))
                let newest = try await render("newest", meter(loudAges: [0, 1, 2, 3]))
                let earlier = try await render("earlier", meter(loudAges: [6, 7, 8]))
                let spectrum = try #require(MicrophoneSpectrum())
                let samples = SpectrumSamples()
                func live(_ partials: [Partial], ticks: Int = 1) throws -> AudioMeter {
                    let pcm = mix(partials)
                    var frame: SpectrumFrame?
                    for _ in 0..<ticks {
                        samples.offer(pcm, count: pcm.count)
                        frame = spectrum.measure(samples, elapsed: 0.033)
                    }
                    return AudioMeter(levels: [], currentSliceProgress: 0, spectrum: try #require(frame))
                }
                let quietDots = try await render("spectrum-quiet", live([], ticks: 14))
                let sample = try live(vowel)
                let voiced = try await render("spectrum-vowel", sample)
                // Hold the same sound on the real Mini and Notch cards. This
                // uses each host's actual motion preference with the outline off.
                let t = Date(timeIntervalSinceReferenceDate: 50)
                recorder.frameDate = t.addingTimeInterval(0.3)
                let highlight = RecorderContextAcceptancePulse(kind: .selection, at: t)
                state.contextAcceptancePulse = highlight
                let blue = try await render("highlight", sample)
                state.contextAcceptancePulse = RecorderContextAcceptancePulse(
                    kind: .screenshot, at: t.addingTimeInterval(0.35)).replacing(highlight)
                recorder.frameDate = t.addingTimeInterval(0.65)
                let purple = try await render("screenshot", sample)
                recorder.frameDate = t.addingTimeInterval(2)
                let restored = try await render("restored", sample)
                #expect(changedRegion(voiced, blue, hostSize: size, minimumDifference: 0.1).count > 0)
                #expect(changedRegion(blue, purple, hostSize: size, minimumDifference: 0.1).count > 0)
                #expect(changedRegion(voiced, restored, hostSize: size).count == 0)
                state.contextAcceptancePulse = nil
                let decay = try live([], ticks: 2)
                let fading = try await render("spectrum-afterglow", decay)
                let reduced = try #require(motionSetting)
                print("Waveform card \(style) \(scale) Reduce Motion: \(reduced)")
                let liveOnly = try removingAfterglow(from: decay)
                let withoutTrail = try await render("spectrum-live-only", liveOnly)
                let settled = try await render("spectrum-settled", live([], ticks: 14))
                let hiss = try await render("spectrum-consonant", live(consonant))
                let slot = changedRegion(silent, quietDots, hostSize: size).scaled(by: 1 / scale)
                let response = changedRegion(quietDots, voiced, hostSize: size).scaled(by: 1 / scale)
                #expect(response.count > 0 && response.height > 10)
                #expect(response.height <= AudioVisualizerLayout.spectrumHeight + 2)
                // Loud columns open into colour, which sinks back towards the same dots.
                let sinking = changedRegion(quietDots, fading, hostSize: size).scaled(by: 1 / scale)
                #expect(tintedPixels(quietDots, voiced) > 0)
                // The system setting belongs to this host. When motion is reduced the
                // live voice must still fall, but earlier peaks must leave no trace.
                // Requiring a trail unconditionally failed on hosted macOS. — GPT-6.3 Astra
                let trail = changedRegion(withoutTrail, fading, hostSize: size)
                if reduced {
                    #expect(trail.count == 0, "\(style) \(scale)")
                } else {
                    #expect(trail.count > 0 && tintedPixels(quietDots, fading) > 0, "\(style) \(scale)")
                }
                #expect(sinking.count > 0 && sinking.height < response.height, "\(style) \(scale)")
                #expect(changedRegion(quietDots, settled, hostSize: size).count == 0, "\(style) \(scale)")
                // A hiss lights the right of the row; the body of a voice reaches the left.
                let high = changedRegion(quietDots, hiss, hostSize: size).scaled(by: 1 / scale)
                #expect(high.count > 0 && high.minX > slot.midX, "\(style) \(scale)")
                #expect(response.minX < slot.midX, "\(style) \(scale)")
                let silentAgain = try await render("silent-again", .silent)
                // Optional private envelope data is transported only for this finite
                // native diagnostic. Public CI uses the synthetic cases above; no
                // recording content or private input trace enters the repository.
                // — GPT-6.1 Sol
                if ProcessInfo.processInfo.environment["VIPP_WAVEFORM_REPLAY_FILE"] != nil {
                    let reference = try replayReference()
                    let indices = Set([reference.samples.count / 4, reference.samples.count / 2,
                                       reference.samples.count * 3 / 4, reference.samples.count - 1])
                    var replay = MicrophoneLevelHistory()
                    for (index, sample) in reference.samples.enumerated() {
                        let end = index + 1 < reference.samples.count ? reference.samples[index + 1].at : reference.seconds
                        replay.append(window(sample.rmsDb, seconds: end - sample.at))
                        if indices.contains(index) { _ = try await render("reference-\(index)", replay.meter) }
                    }
                }
                let label = "\(style) scale=\(scale)"

                // After loud sound, silence redraws exactly the original quiet card: no
                // leftover bars, and nothing else on the card moved between renders.
                let residual = changedRegion(silent, silentAgain, hostSize: size)
                #expect(residual.count == 0, "\(label) after silence: \(residual)")

                // Measure in recorder points, before the HUD scale.
                let everything = changedRegion(silent, loud, hostSize: size).scaled(by: 1 / scale)
                // Use the tall bright bars to locate the sound at fractional scales.
                // Whole-card containment keeps the standard comparison threshold.
                // — GPT-6.1 Sol, GPT-6.2 Sol
                let recent = changedRegion(silent, newest, hostSize: size, minimumDifference: 0.5).scaled(by: 1 / scale)
                let past = changedRegion(silent, earlier, hostSize: size, minimumDifference: 0.5).scaled(by: 1 / scale)
                #expect(everything.count > 0 && recent.count > 0 && past.count > 0, "\(label)")
                // A voice change paints across the spare row without reaching the
                // side controls or the transcript. Check each panel in recorder points.
                let minimumSpan: CGFloat = isNotch ? 250 : isWide ? 510 : 65
                let maximumSpan: CGFloat = isNotch ? 325 : isWide ? 690 : 245
                #expect(everything.width >= minimumSpan, "\(label) width \(everything.width)")
                #expect(everything.width <= maximumSpan, "\(label) width \(everything.width)")
                #expect(everything.height <= AudioVisualizerLayout.height + 2, "\(label) height \(everything.height)")
                #expect(everything.height >= 18, "\(label) height \(everything.height)")
                // Newest sound sits at the right edge; sound from 0.6–0.9 s ago sits left of it.
                #expect(recent.minX > everything.midX, "\(label) recent \(recent.minX) mid \(everything.midX)")
                #expect(abs(recent.maxX - everything.maxX) <= 2, "\(label)")
                #expect(past.maxX < recent.minX, "\(label) past \(past.maxX) recent \(recent.minX)")

                // What ships: the voice now on the right, its measured loudness carrying on
                // to the left, both inside the same slot of the real card.
                var spoken = MicrophoneLevelHistory(style: .spectrumTrail)
                feed(&spoken, -14, seconds: 16.5)
                let vowelFrame = try #require(sample.spectrum)
                let together = try await render("joined-voice", joined(spoken, vowelFrame))
                let row = changedRegion(silent, together, hostSize: size).scaled(by: 1 / scale)
                #expect(row.minX >= everything.minX - 3 && row.maxX <= everything.maxX + 2, "\(label) joined \(row), loud \(everything)")
                #expect(row.width >= everything.width * 0.85, "\(label) joined width \(row.width)")
                #expect(row.height <= AudioVisualizerLayout.spectrumHeight + 2, "\(label) height \(row.height)")
                // The same words with and without a highlight, after its live colour has
                // gone. Only the trail differs, on the real card at every size.
                var highlighted = GestureTimeline()
                highlighted.hear(-14, seconds: 1)
                highlighted.gesture(.selection)
                highlighted.hear(-14, seconds: 0.9)
                let marked = joined(highlighted.history, vowelFrame)
                var unmarked = marked
                unmarked.marks = []
                let plainWords = try await render("joined-words", unmarked)
                let blueWords = try await render("joined-highlighted-words", marked)
                let patch = changedRegion(plainWords, blueWords, hostSize: size, minimumDifference: 0.2)
                    .scaled(by: 1 / scale)
                #expect(patch.count > 0, "\(label)")
                #expect(patch.maxX < everything.maxX - LiveSpectrumLayout.nowBase, "\(label) patch \(patch)")
                // Once he stops, the spectrum rests and only the trail is still visible.
                let atRest = try await render("joined-rest", joined(MicrophoneLevelHistory(style: .spectrumTrail)))
                feed(&spoken, -70, seconds: 0.3)
                let afterwards = try await render("joined-trail", joined(spoken))
                let leaving = changedRegion(atRest, afterwards, hostSize: size).scaled(by: 1 / scale)
                #expect(leaving.count > 0 && leaving.minX < everything.midX, "\(label)")
                #expect(leaving.maxX < everything.maxX - LiveSpectrumLayout.nowBase, "\(label)")
            }
        }
        recorder.audioMeter = .silent
    }

    /// Draws the shipping view. A finished word crosses the trail while the sound now,
    /// resting beside it, does not change by a pixel.
    @Test @MainActor func renderedWordMovesLeftBehindTheSoundNow() throws {
        for width: CGFloat in [73, 240] {
            for scale: CGFloat in [1, 2] {
                // Give the view the real 40 pt control row. A tight frame here would
                // clip taller bars and hide whether the surrounding gap was used.
                let size = CGSize(width: width, height: MiniRecorderLayoutMetrics.controlBarHeight)
                let resting = joined(MicrophoneLevelHistory(style: .spectrumTrail))
                let columns = try instrument(resting, spectrumPixels(width, displayScale: scale))
                let join = try #require(columns.first { !$0.isPast }?.live.minX)
                for reduced in [false, true] {
                    func draw(_ meter: AudioMeter) throws -> NSBitmapImageRep {
                        let root = AudioVisualizer(audioMeter: meter, color: .white, isActive: true,
                                                   fillsAvailableWidth: true, reduceMotionForPreview: reduced)
                            .frame(width: size.width, height: size.height).background(Color.black)
                        let renderer = ImageRenderer(content: root.environment(\.displayScale, scale))
                        renderer.scale = scale
                        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                    }
                    let label = "\(width) pt, display \(scale)x, Reduce Motion \(reduced)"
                    let rest = try draw(resting)
                    let early = changedRegion(rest, try draw(joined(word(endedAgo: 0.1))), hostSize: size)
                    let later = changedRegion(rest, try draw(joined(word(endedAgo: 0.25))), hostSize: size)
                    #expect(early.count > 0 && later.count > 0, "\(label)")
                    #expect(early.maxX < join && later.maxX < join, "\(label)")
                    // 0.15 s of captured quiet is 9 pt of travel. The fading edge trims a little.
                    let travel = early.midX - later.midX
                    #expect(travel > 5 && travel < 11, "\(label): \(travel) pt")
                    #expect(early.height > 29 && early.height <= size.height - 5, "\(label): \(early.height) pt tall")
                }
            }
        }
    }

    private func removingAfterglow(from meter: AudioMeter) throws -> AudioMeter {
        let levels = try #require(meter.spectrum?.levels)
        var result = meter
        result.spectrum = SpectrumFrame(levels: levels, afterglow: levels)
        return result
    }

    /// Always exercise both branches with the same measured vowel, including on
    /// Macs where the user's accessibility setting hides every trail. — GPT-6.3 Astra
    @Test @MainActor func spectrumAfterglowObeysReduceMotionInBothRenderedModes() throws {
        let spectrum = try #require(MicrophoneSpectrum())
        let samples = SpectrumSamples()
        func measure(_ partials: [Partial]) throws -> AudioMeter {
            let pcm = mix(partials)
            samples.offer(pcm, count: pcm.count)
            let frame = try #require(spectrum.measure(samples, elapsed: 0.033))
            return AudioMeter(levels: [], currentSliceProgress: 0, spectrum: frame)
        }
        let quiet = try measure([])
        let voiced = try measure(vowel)
        _ = try measure([])
        let fading = try measure([])
        let liveOnly = try removingAfterglow(from: fading)
        let size = CGSize(width: 73, height: AudioVisualizerLayout.spectrumHeight)
        for scale: CGFloat in [1, 2] {
            for reduced in [false, true] {
                func draw(_ meter: AudioMeter) throws -> NSBitmapImageRep {
                    let root = AudioVisualizer(audioMeter: meter, color: .white, isActive: true,
                                               fillsAvailableWidth: true, reduceMotionForPreview: reduced)
                        .frame(width: size.width, height: size.height).background(Color.black)
                    let renderer = ImageRenderer(content: root.environment(\.displayScale, scale))
                    renderer.scale = scale
                    return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                }
                let dots = try draw(quiet)
                let voice = try draw(voiced)
                let decay = try draw(fading)
                let clear = try draw(liveOnly)
                #expect(tintedPixels(dots, voice) > 0)
                #expect(changedRegion(dots, decay, hostSize: size).count > 0)
                let trail = changedRegion(clear, decay, hostSize: size)
                if reduced {
                    #expect(trail.count == 0)
                } else {
                    #expect(trail.count > 0 && tintedPixels(dots, decay) > 0)
                }
            }
        }
    }

    /// Counts the lit runs across a real scaled render. A column that lands between
    /// pixels fills its gap and merges with its neighbour, which geometry alone cannot show.
    @Test @MainActor func everySpectrumColumnIsSeparateInTheScaledRender() async throws {
        let full = [Float](repeating: 1, count: MicrophoneSpectrum.bandCount)
        let spectrum = SpectrumFrame(levels: full, afterglow: full)
        let meter = AudioMeter(levels: [], currentSliceProgress: 0, spectrum: spectrum)
        for scale: CGFloat in [0.5, 0.85, 1] {
            let sourceSize = CGSize(width: 240, height: MiniRecorderLayoutMetrics.controlBarHeight)
            let size = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
            let root = AudioVisualizer(audioMeter: meter, color: .white, isActive: true,
                                       fillsAvailableWidth: true, reduceMotionForPreview: true)
                .frame(width: sourceSize.width, height: sourceSize.height)
                .background(Color.black)
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let host = ScaledRecorderHostingView(rootView: AnyView(root), scale: scale)
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)

            let slotTop = (sourceSize.height - AudioVisualizerLayout.spectrumHeight) / 2 * scale
            let pixels = spectrumPixels(sourceSize.width, hudScale: scale,
                                        displayScale: CGFloat(bitmap.pixelsWide) / size.width,
                                        origin: CGPoint(x: 0, y: slotTop))
            let expected = LiveSpectrumLayout.columns(for: spectrum, in: pixels, showsAfterglow: false).count
            var runs = 0
            var wasLit = false
            for x in 0..<bitmap.pixelsWide {
                let color = try #require(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
                let isLit = color.greenComponent > 0.5
                if isLit && !wasLit { runs += 1 }
                wasLit = isLit
            }
            #expect(expected > 50 && runs == expected, "scale \(scale): \(runs) of \(expected) columns")
        }
    }

    @Test @MainActor func pixelExtentResolvesAOnePixelEdgeAtFractionalHUDScale() throws {
        func image(sound: Bool = false, edge: UInt8 = 38) throws -> NSBitmapImageRep {
            let pixels: [UInt8] = (0..<24).flatMap { pixel in
                let x = pixel % 8
                let level: UInt8 = sound ? (x < 4 ? 255 : (x == 4 ? edge : 0)) : 0
                return [level, level, level, 255]
            }
            let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let image = try #require(CGImage(width: 8, height: 3, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: 32, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            return NSBitmapImageRep(cgImage: image)
        }
        let quiet = try image()
        let background = try #require(quiet.colorAt(x: 4, y: 1)?.usingColorSpace(.sRGB))
        var calibrated: NSBitmapImageRep?
        // Choose the edge between the observer's two contrast thresholds after
        // native colour conversion; raw byte gamma is not this geometry test.
        for byte in UInt8(1)...UInt8(254) {
            let candidate = try image(sound: true, edge: byte)
            let color = try #require(candidate.colorAt(x: 4, y: 1)?.usingColorSpace(.sRGB))
            let difference = abs(color.redComponent - background.redComponent)
                + abs(color.greenComponent - background.greenComponent)
                + abs(color.blueComponent - background.blueComponent)
            if difference > 0.35 && difference < 0.45 { calibrated = candidate; break }
        }
        let sound = try #require(calibrated)
        // The two brightness thresholds differ by exactly one backing pixel. A
        // stride of two misses the bright edge at x=3 and falsely doubles it.
        // This is the CI fixture's observation, not waveform or app tuning. — GPT-6.1 Sol
        let size = CGSize(width: 8, height: 3)
        let all = changedRegion(quiet, sound, hostSize: size).scaled(by: 1 / 0.85)
        let bright = changedRegion(quiet, sound, hostSize: size, minimumDifference: 0.5).scaled(by: 1 / 0.85)
        #expect(abs(all.maxX - bright.maxX - 1 / 0.85) < 1e-9)
        #expect(abs(all.maxX - bright.maxX) <= 2)
    }

    // MARK: Helpers

    /// Uses an optional measured, content-free envelope for the private Mini replay;
    /// ordinary public tests exercise the same path with explicit synthetic levels.
    /// The supplied file is bounded and never copied into a public fixture. — GPT-6.1 Sol
    private func replayReference() throws -> WaveformReplayReference {
        if let file = ProcessInfo.processInfo.environment["VIPP_WAVEFORM_REPLAY_FILE"] {
            let url = URL(fileURLWithPath: file)
            let attributes = try FileManager.default.attributesOfItem(atPath: file)
            let bytes = try #require((attributes[.size] as? NSNumber)?.intValue)
            #expect(bytes > 0 && bytes < 512_000)
            let reference = try JSONDecoder().decode(WaveformReplayReference.self, from: Data(contentsOf: url))
            #expect(reference.samples.count > 3 && reference.samples.count < 10_000)
            return reference
        }
        let samples: [WaveformReplayReference.Sample] = (0..<80).map { index in
            let phase = index % 20
            let decibels: Float = phase < 8 ? -70 : (phase < 14 ? -34 : -15)
            return WaveformReplayReference.Sample(at: Double(index) * 0.03, rmsDb: decibels)
        }
        return WaveformReplayReference(seconds: 2.4, samples: samples)
    }


    private func window(_ decibels: Float, seconds: TimeInterval) -> MicrophoneLevelWindow {
        MicrophoneLevelWindow(duration: seconds, rmsDecibels: decibels)
    }

    /// Feeds steady sound in meter-tick-sized reads. — Claude Opus 5.5
    private func feed(_ history: inout MicrophoneLevelHistory, _ decibels: Float,
                      seconds: TimeInterval, readEvery read: TimeInterval = 0.05) {
        var remaining = seconds
        while remaining > 1e-9 {
            let step = min(read, remaining)
            history.append(window(decibels, seconds: step))
            remaining -= step
        }
    }

    private func zeros(_ count: Int) -> [Float] {
        Array(repeating: 0, count: count)
    }

    /// A meter where the listed ages (0 = the slice still being captured) are at full
    /// level and every other slice is silent. — Claude Opus 5.5
    private func meter(loudAges: Set<Int>) -> AudioMeter {
        let count = MicrophoneLevelHistory.completedSliceCount + 1
        return AudioMeter(
            levels: (0..<count).map { loudAges.contains(count - 1 - $0) ? 1 : 0 },
            currentSliceProgress: 0
        )
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func body(of start: String, in file: String, until end: String) throws -> String {
        let startRange = try #require(file.range(of: start))
        let endRange = try #require(file.range(of: end, range: startRange.upperBound..<file.endIndex))
        return String(file[startRange.lowerBound..<endRange.lowerBound])
    }

    /// Bounding box, in host points, of pixels that differ between two renders. Each
    /// Sample every backing pixel: a two-pixel stride becomes 2.35 recorder points
    /// at 0.85 HUD scale on a 1x CI display and cannot resolve a two-point bound.
    /// Keep the original geometry assertions; improve the observation instead.
    /// Found and fixed by GPT-6.1 Sol.
    private func changedRegion(_ first: NSBitmapImageRep, _ second: NSBitmapImageRep,
                               hostSize: CGSize, minimumDifference: CGFloat = 0.3) -> PixelRegion {
        var region = PixelRegion()
        let scaleX = CGFloat(first.pixelsWide) / hostSize.width
        let scaleY = CGFloat(first.pixelsHigh) / hostSize.height
        for y in 0..<min(first.pixelsHigh, second.pixelsHigh) {
            for x in 0..<min(first.pixelsWide, second.pixelsWide) {
                guard let a = first.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      let b = second.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let difference = abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                    + abs(a.blueComponent - b.blueComponent) + abs(a.alphaComponent - b.alphaComponent)
                if difference > minimumDifference {
                    region.include(x: CGFloat(x) / scaleX, y: CGFloat(y) / scaleY)
                }
            }
        }
        return region
    }

    /// Changed pixels that are visibly coloured rather than a shade of white.
    private func tintedPixels(_ first: NSBitmapImageRep, _ second: NSBitmapImageRep) -> Int {
        var count = 0
        for y in 0..<min(first.pixelsHigh, second.pixelsHigh) {
            for x in 0..<min(first.pixelsWide, second.pixelsWide) {
                guard let a = first.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      let b = second.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let channels = [b.redComponent, b.greenComponent, b.blueComponent]
                let difference = abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                    + abs(a.blueComponent - b.blueComponent)
                if difference > 0.3, (channels.max() ?? 0) - (channels.min() ?? 0) > 0.2 { count += 1 }
            }
        }
        return count
    }

    /// Bounding box, in points, of visibly bright pixels on a black background.
    /// — Claude Opus 5.5
    private func paintedExtent(_ bitmap: NSBitmapImageRep, pointHeight: CGFloat) -> PixelRegion {
        var region = PixelRegion()
        let scale = CGFloat(bitmap.pixelsHigh) / pointHeight
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      max(color.redComponent, color.greenComponent, color.blueComponent) > 0.1 else { continue }
                region.include(x: CGFloat(x) / scale, y: CGFloat(y) / scale)
            }
        }
        return region
    }
}

private struct PixelRegion {
    var minX = CGFloat.infinity
    var maxX = -CGFloat.infinity
    var minY = CGFloat.infinity
    var maxY = -CGFloat.infinity
    var count = 0

    var width: CGFloat { count == 0 ? 0 : maxX - minX }
    var height: CGFloat { count == 0 ? 0 : maxY - minY }
    var midX: CGFloat { (minX + maxX) / 2 }

    mutating func include(x: CGFloat, y: CGFloat) {
        minX = min(minX, x)
        maxX = max(maxX, x)
        minY = min(minY, y)
        maxY = max(maxY, y)
        count += 1
    }

    func scaled(by factor: CGFloat) -> PixelRegion {
        var result = self
        result.minX *= factor
        result.maxX *= factor
        result.minY *= factor
        result.maxY *= factor
        return result
    }
}

/// Recorder's meter tick on a clock the test holds: sound arrives in small reads, and each
/// gesture reaches the meter just as a panel reports it. — Claude Opus 5.6
private struct GestureTimeline {
    private(set) var history: MicrophoneLevelHistory
    private var now = Date(timeIntervalSinceReferenceDate: 900)
    private var pulses = RecorderWaveformPulses()
    private var latest: RecorderContextAcceptancePulse?
    private let reducedMotion: Bool

    init(_ style: MicrophoneLevelHistory.Style = .spectrumTrail, reducedMotion: Bool = false) {
        history = MicrophoneLevelHistory(style: style)
        self.reducedMotion = reducedMotion
    }

    /// The colour of the sound now.
    var tint: RecorderWaveformTint { pulses.tint(at: now) }

    mutating func gesture(_ kind: RecorderContextAcceptancePulse.Kind) {
        let pulse = RecorderContextAcceptancePulse(kind: kind, at: now).replacing(latest)
        latest = pulse
        pulses.show(pulse, reducedMotion: reducedMotion)
    }

    mutating func hear(_ decibels: Float, seconds: TimeInterval) {
        var remaining = seconds
        while remaining > 1e-9 {
            let step = min(0.05, remaining)
            now += step
            remaining -= step
            history.append(MicrophoneLevelWindow(duration: step, rmsDecibels: decibels),
                           endingAt: now, pulses: pulses)
        }
    }

    /// Half a second each: three syllables, then a breath.
    mutating func talk(phrases: Int) {
        for _ in 0..<phrases {
            hear(-16, seconds: 0.15)
            hear(-26, seconds: 0.1)
            hear(-18, seconds: 0.15)
            hear(-70, seconds: 0.1)
        }
    }
}

private struct WaveformMotionSetting: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let report: (Bool) -> Void
    var body: some View {
        Color.clear.onAppear { report(reduced) }.onChange(of: reduced) { _, value in report(value) }
    }
}

@MainActor private final class WaveformFixtureRecorder: Recorder {
    var frameDate = Date(timeIntervalSinceReferenceDate: 50)
    override var waveformFrameDate: Date { frameDate }
}

/// A compact recording card with no transcript or editor. — GPT-6.3 Astra
@MainActor private final class WaveformCardState: ObservableObject, RecorderStateProvider {
    @Published var recordingState = RecordingState.recording
    @Published var showsRealtimeTranscriptHUD = false
    @Published var contextAcceptancePulse: RecorderContextAcceptancePulse?
    let partialTranscript = ""
    var skipPostProcessing = false
    let pasteDestinationIndicatorTarget: FocusLockService.Target? = nil
    let iconActionPulse: RecorderIconActionPulse? = nil
}

/// Numeric input levels only; no audio or dictated words. — GPT-6.1 Sol
private struct WaveformReplayReference: Decodable {
    struct Sample: Decodable {
        let at: TimeInterval
        let rmsDb: Float
    }
    let seconds: TimeInterval
    let samples: [Sample]
}
