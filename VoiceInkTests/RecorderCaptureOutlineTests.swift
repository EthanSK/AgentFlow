// Proves the Recording Outline's live-capture gate, saved-switch default, even
// colour sampling and rendered neon edge with synthetic sessions only. Nothing here
// starts microphone capture, playback, shortcuts or Primary/Next delivery. — Claude Opus 5.5
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
struct RecorderCaptureOutlineTests {
    @Test func olderBackupsOmitOutlineChoiceAndDisabledChoiceRoundTrips() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(GeneralBackup.self, from: Data("{}".utf8))
        #expect(old.recorderCaptureOutlineEnabled == nil)
        #expect(old.recorderOutlineCrazyModeEnabled == nil)
        #expect(old.recorderOutlineLoadingCrazyModeEnabled == nil)
        let previous = try decoder.decode(GeneralBackup.self,
            from: Data(#"{"recorderOutlineCrazyModeEnabled":false}"#.utf8))
        #expect(previous.recorderOutlineCrazyModeEnabled == false)
        #expect(previous.recorderOutlineLoadingCrazyModeEnabled == nil)
        let disabled = try decoder.decode(GeneralBackup.self,
            from: Data("{\"recorderCaptureOutlineEnabled\":false,\"recorderOutlineCrazyModeEnabled\":false,\"recorderOutlineLoadingCrazyModeEnabled\":true}".utf8))
        let restored = try decoder.decode(GeneralBackup.self, from: JSONEncoder().encode(disabled))
        #expect(restored.recorderCaptureOutlineEnabled == false)
        #expect(restored.recorderOutlineCrazyModeEnabled == false)
        #expect(restored.recorderOutlineLoadingCrazyModeEnabled == true)
    }

    // Formerly outlineFollowsLiveCaptureAndProcessingButNotPauseOrTyping:
    // Ethan now explicitly wants the same outline while typing. — GPT-6.1 Sol
    @Test @MainActor func outlineFollowsLiveCaptureTypingAndProcessingButNotPause() {
        let session = RecordingSession()
        #expect(session.showsRecordingActivityOutline)

        session.liveRecordingState = .starting
        #expect(!session.showsRecordingActivityOutline)
        session.liveRecordingState = .recording

        // Microphone-off typing keeps the recording state but captures no audio.
        session.microphoneOff = true
        #expect(session.canTypeInHUD)
        #expect(session.showsRecordingActivityOutline)
        session.updateTypedInput("first actual edit")
        #expect(session.showsRecordingActivityOutline)
        session.liveRecordingState = .starting
        #expect(session.showsRecordingActivityOutline)
        session.liveRecordingState = .recording
        session.microphoneOff = false

        // Won't paste is a delivery choice; capture continues through its gesture
        // decision window and real stop tail, so the recording signal stays honest.
        session.completionDisposition = .clipboardOnly
        #expect(session.showsRecordingActivityOutline)
        session.completionDisposition = .normalDelivery

        for state in [RecordingState.paused, .idle, .busy] {
            session.liveRecordingState = state
            #expect(!session.showsRecordingActivityOutline, "\(state)")
        }
        for state in [RecordingState.transcribing, .enhancing] {
            session.liveRecordingState = state
            #expect(session.showsRecordingActivityOutline, "\(state)")
        }
        session.liveRecordingState = .recording
        #expect(session.showsRecordingActivityOutline)
    }

    @Test @MainActor func emptyTypingShowsOutlineBeforeFirstEditAndAcrossRuns() {
        let session = RecordingSession()
        session.microphoneOff = true
        session.liveRecordingState = .starting
        #expect(session.canTypeInHUD)
        #expect(session.showsRecordingActivityOutline)
        #expect(session.typedInput.isEmpty)
        #expect(session.outlineActivity?.speed(at: Date()) == RecorderOutlineActivity.idleSpeed)
        session.updateTypedInput("ready before the border")
        #expect(session.typedInput == "ready before the border")
        #expect(session.showsRecordingActivityOutline)
        session.endTypingRun()
        #expect(session.typedInput.isEmpty)
        #expect(session.showsRecordingActivityOutline)
        session.liveRecordingState = .paused
        #expect(!session.showsRecordingActivityOutline)
        session.liveRecordingState = .recording
        #expect(session.canTypeInHUD)
        #expect(session.showsRecordingActivityOutline)
        session.updateTypedInput("resume")
        #expect(session.showsRecordingActivityOutline)
        session.acknowledgeCaptureFinish()
        #expect(session.showsRecordingActivityOutline)
        session.liveRecordingState = .transcribing
        #expect(session.showsRecordingActivityOutline)
    }

    @Test func introductionGrowsOnceWithoutChangingTheFlowClock() {
        let style = RecorderCaptureOutlineStyle.self
        #expect(style.introductionFraction(elapsed: -1) == 0)
        #expect(style.introductionFraction(elapsed: 0) == 0)
        #expect(style.introductionFraction(elapsed: style.introductionDuration / 2) == 0.5)
        #expect(style.introductionFraction(elapsed: style.introductionDuration) == 1)
        #expect(style.introductionFraction(elapsed: 100) == 1)
        #expect(style.frameInterval == 1.0 / 30.0)
    }

    @Test(arguments: [false, true]) @MainActor
    func nativeIntroductionDrawsAroundBothShapesAndReducedMotionSkipsIt(reduced: Bool) async throws {
        let size = CGSize(width: 500, height: 80)
        let started = Date(timeIntervalSinceReferenceDate: 12_345.125)
        let reference = try #require(LiveSelectionReference("first context"))
        for notch in [false, true] {
            func root(_ progress: Double, acknowledging: Bool = false) -> some View {
                let date = started.addingTimeInterval(progress * RecorderCaptureOutlineStyle.introductionDuration)
                let pulse = acknowledging
                    ? RecorderContextAcceptancePulse(accepting: reference, at: date.addingTimeInterval(-0.2)) : nil
                let outline: AnyView = notch
                    ? AnyView(RecorderCaptureOutline(shape: NotchShape(topCornerRadius: 8, bottomCornerRadius: 16),
                        omitsTopEdge: true, acceptancePulse: pulse,
                        reduceMotionForPreview: reduced, frameDateForPreview: date,
                        introductionStartedAtForPreview: started))
                    : AnyView(RecorderCaptureOutline(shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                        acceptancePulse: pulse,
                        reduceMotionForPreview: reduced, frameDateForPreview: date,
                        introductionStartedAtForPreview: started))
                return outline.background(.black).frame(width: size.width, height: size.height)
            }
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: root(0))
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.close() }
            var counts: [Int] = []
            // Context must preserve the same growing entrance at first mount,
            // as Ethan explicitly requested. — GPT-6.1 Sol
            let frames = [(0.0, false), (0.5, false), (1.0, false)]
                + (reduced ? [] : [(0.0, true), (0.5, true)])
            for (progress, acknowledging) in frames {
                host.rootView = root(progress, acknowledging: acknowledging)
                try await Task.sleep(for: .milliseconds(500))
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                var coloured = 0
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        guard let rgb = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                        if channels.max()! - channels.min()! > 0.25 && rgb.alphaComponent > 0.5 { coloured += 1 }
                    }
                }
                counts.append(coloured)
                let middle = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
                #expect(max(middle.redComponent, middle.greenComponent, middle.blueComponent) < 0.02)
                if let directory = ProcessInfo.processInfo.environment["VIPP_OUTLINE_SNAPSHOT_DIR"] {
                    let url = URL(fileURLWithPath: directory, isDirectory: true)
                        .appendingPathComponent("intro-\(notch ? "notch" : "mini")-\(reduced ? "still" : "moving")-\(progress)\(acknowledging ? "-context" : "").png")
                    let image = try #require(bitmap.representation(using: .png, properties: [:]))
                    try image.write(to: url)
                }
            }
            #expect(counts[2] > 300, "notch=\(notch) reduced=\(reduced) counts=\(counts)")
            if reduced {
                #expect(counts[0] == counts[1] && counts[1] == counts[2])
            } else {
                #expect(counts[0] == 0)
                #expect(counts[1] > counts[2] / 4 && counts[1] < counts[2] * 3 / 4,
                    "notch=\(notch) counts=\(counts)")
                #expect(counts[3] == 0)
                #expect(counts[4] > counts[2] / 4 && counts[4] < counts[2] * 3 / 4,
                    "First context keeps the growing entrance: notch=\(notch) counts=\(counts)")
            }
        }
    }

    @Test @MainActor func acceptedStopHidesEditorWithoutEndingAudioOrSealingItsFinalWords() {
        let session = RecordingSession()
        session.partialTranscript = "before stop"
        session.updateTypedInput("typed ending")
        #expect(session.showsLiveContext)
        session.acknowledgeCaptureFinish()
        #expect(!session.showsLiveContext)
        #expect(session.phase == .recording)
        #expect(session.recordingState == .recording) // The real tail keeps the waveform.
        #expect(!session.microphoneOff)
        #expect(session.canTypeInHUD) // Annotation capture still accepts the final words.
        session.partialTranscript = "before stop and final words"
        #expect(session.typedInput == "typed ending")
        #expect(session.showsRecordingActivityOutline)
        session.phase = .transcribing
        session.liveRecordingState = .transcribing
        #expect(!session.showsLiveContext)
        #expect(session.showsRecordingActivityOutline)
        let next = RecordingSession()
        #expect(!next.captureFinishRequested && next.showsLiveContext)
    }

    @Test @MainActor func traceSpreadsColourEvenlyAndFlowsClockwiseOnEveryCardShape() {
        let cases: [(String, Path, CGPoint)] = [
            ("compact mini", RoundedRectangle(cornerRadius: 20, style: .continuous)
                .path(in: CGRect(x: 0, y: 0, width: 324, height: 40)), CGPoint(x: 162, y: 20)),
            ("expanded mini", RoundedRectangle(cornerRadius: 14, style: .continuous)
                .path(in: CGRect(x: 0, y: 0, width: 1100, height: 260)), CGPoint(x: 550, y: 130)),
            ("active notch", NotchShape(topCornerRadius: 8, bottomCornerRadius: 16)
                .path(in: CGRect(x: 0, y: 0, width: 660, height: 38)), CGPoint(x: 330, y: 19)),
            ("live-text notch", NotchShape(topCornerRadius: 12, bottomCornerRadius: 22)
                .path(in: CGRect(x: 0, y: 0, width: 1100, height: 95)), CGPoint(x: 550, y: 47.5))
        ]
        let step = 1 / Double(RecorderCaptureOutlineTrace.sampleCount)
        for (name, path, center) in cases {
            let samples = RecorderCaptureOutlineTrace.trace(path, around: center)
            #expect(samples.count == RecorderCaptureOutlineTrace.sampleCount + 2, "\(name)")
            guard let first = samples.first, let last = samples.last else { continue }
            // Matching seam stops close the conic gradient without a visible break.
            #expect(first.angularLocation == 0 && last.angularLocation == 1, "\(name)")
            #expect(first.clockwiseFraction == last.clockwiseFraction, "\(name)")
            // Sorted by angle, neighbours are exactly one equal-length step apart
            // and advance clockwise, so colour is even along long and short edges.
            let interior = Array(samples.dropFirst().dropLast())
            for (earlier, later) in zip(interior, interior.dropFirst()) {
                #expect(earlier.angularLocation <= later.angularLocation, "\(name)")
                let advance = RecorderCaptureOutlineTrace.wrapped(
                    later.clockwiseFraction - earlier.clockwiseFraction
                )
                #expect(abs(advance - step) < 1e-9, "\(name)")
            }
        }
    }

    // Former neonSpectrumIsCyclicVividAndKeepsItsHueInTheHotCore: the hot core
    // was removed at Ethan's request; the single border keeps the same spectrum. — GPT-6.1 Sol
    @Test func rainbowSpectrumRemainsVividAndCyclic() {
        func channels(_ value: RecorderNeonSpectrum.Components) -> [Double] {
            [value.red, value.green, value.blue]
        }
        for index in 0..<420 {
            let position = Double(index) / 420
            let tube = channels(RecorderNeonSpectrum.components(at: position))
            let nextLap = channels(RecorderNeonSpectrum.components(at: position + 1))
            #expect(zip(tube, nextLap).allSatisfy { abs($0 - $1) < 1e-9 })
            let tubeChroma = tube.max()! - tube.min()!
            #expect(tubeChroma > 0.5, "position \(position)")
            #expect(tube.max()! > 0.85, "position \(position)")

        }
    }

    @Test @MainActor func floatingRecorderKeepsADarkTranslucentBackingInBothSizes() {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        for expanded in [false, true] {
            let backing = MiniRecorderGlass(shape: shape, expanded: expanded)
            let shade = backing.shade
            // A half-black wash turns grey on white. Heavy tint obscures symbols.
            #expect(shade.top >= 0.80)
            #expect(shade.bottom >= shade.top)
            #expect(shade.bottom <= 0.83)
            // Keep the centre free from diffusion, even in the expanded editor.
            for width: CGFloat in [240, 432, 900] {
                let bounds = CGRect(x: 0, y: 0, width: width, height: expanded ? 240 : 62)
                let edge = backing.glassEdge.path(in: bounds)
                #expect(edge.contains(CGPoint(x: 3, y: bounds.midY)))
                #expect(edge.contains(CGPoint(x: bounds.midX, y: 3)))
                #expect(!edge.contains(CGPoint(x: 0, y: 0)))
                #expect(!edge.contains(CGPoint(x: bounds.midX, y: bounds.midY)))
                #expect(!edge.contains(CGPoint(x: 12, y: bounds.midY)))
                #expect(!edge.contains(CGPoint(x: bounds.midX, y: bounds.maxY - 12)))
            }
            let pause = MiniRecorderGlass(shape: shape, paused: true, expanded: expanded).shade
            #expect(pause.top == 0.82 && pause.bottom == pause.top)
        }
    }

    @Test @MainActor func miniAndNotchLightEmptyTypingAndCaptureOnlyWhenEnabled() async throws {
        // Private suites keep this independent of the installed app's real choice.
        let suitePrefix = "AgentFlowTests.RecordingOutline.\(UUID().uuidString)"
        let unsetDefaults = try #require(UserDefaults(suiteName: suitePrefix + ".unset"))
        let disabledDefaults = try #require(UserDefaults(suiteName: suitePrefix + ".off"))
        disabledDefaults.set(false, forKey: RecorderCaptureOutlinePreference.preferenceKey)
        defer {
            unsetDefaults.removePersistentDomain(forName: suitePrefix + ".unset")
            disabledDefaults.removePersistentDomain(forName: suitePrefix + ".off")
        }
        let recorder = Recorder()
        let assistant = AssistantSession()
        let inset = RecorderCaptureOutlineStyle.tubeInset
        let transcriptHeight: CGFloat = 56
        // A new session can type in the HUD, so both styles render their expanded
        // live-context card. Mini fills the 640pt host up from its bottom edge. The
        // Notch pill spans the 1,100pt host down from its top edge: 32pt notch, 6pt
        // row bonus, the transcript and its 1pt divider, with 12pt top flares.
        let notchPillHeight: CGFloat = 32 + 6 + transcriptHeight + 1
        let notchFlare: CGFloat = 12

        for style in ["mini", "notch"] {
            for (defaults, switchOn) in [(unsetDefaults, true), (disabledDefaults, false)] {
                let session = RecordingSession()
                let hostSize = CGSize(
                    width: style == "mini" ? 640 : MiniRecorderLayoutMetrics.liveTranscriptWidth,
                    height: 200
                )
                let card: AnyView = style == "mini"
                    ? AnyView(MiniRecorderView(stateProvider: session,
                        liveTranscriptHeight: transcriptHeight, liveTranscriptWidth: 640, recorder: recorder,
                        assistantSession: assistant, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                    : AnyView(NotchRecorderView(stateProvider: session, recorder: recorder,
                        assistantSession: assistant, notchWidth: 180, notchHeight: 32,
                        liveTranscriptHeight: transcriptHeight, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                let panel = NSPanel(contentRect: NSRect(origin: .zero, size: hostSize),
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                let host = NSHostingView(rootView: card
                    .frame(width: hostSize.width, height: hostSize.height)
                    .defaultAppStorage(defaults))
                panel.contentView = host
                panel.orderFrontRegardless()
                defer { panel.orderOut(nil); panel.close() }

                // Reuse one host across transitions, as the real mirrored panels do.
                let scenarios: [(String, RecordingState, Bool, RecordingCompletionDisposition)] = [
                    ("typing", .recording, true, .normalDelivery),
                    ("recording", .recording, false, .normalDelivery),
                    ("wont-paste", .recording, false, .clipboardOnly),
                    ("paused", .paused, false, .normalDelivery),
                    ("resumed", .recording, false, .normalDelivery)
                ]
                for (name, state, microphoneOff, disposition) in scenarios {
                    session.microphoneOff = microphoneOff
                    session.completionDisposition = disposition
                    session.liveRecordingState = state
                    if microphoneOff {
                        #expect(session.typedInput.isEmpty)
                        #expect(session.outlineActivity?.speed(at: Date()) == RecorderOutlineActivity.idleSpeed)
                    }
                    host.layoutSubtreeIfNeeded()
                    // Let the real native card finish laying out before reading pixels.
                    try await Task.sleep(for: .milliseconds(500))
                    host.layoutSubtreeIfNeeded()
                    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    if let directory = ProcessInfo.processInfo.environment["VIPP_OUTLINE_SNAPSHOT_DIR"] {
                        let folder = URL(fileURLWithPath: directory, isDirectory: true)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        let image = try #require(bitmap.representation(using: .png, properties: [:]))
                        try image.write(to: folder.appendingPathComponent(
                            "\(style)-\(switchOn ? "on" : "off")-\(name).png"))
                    }

                    // Each band lies on the tube's centre line, clear of every
                    // control, transcript line and corner curve.
                    var edge = EdgeBandReading()
                    var topOfNotch = EdgeBandReading()
                    if style == "mini" {
                        let bottom = hostSize.height - inset
                        edge.read(bitmap, hostSize: hostSize,
                                  x: 40...600, y: (bottom - 0.7)...(bottom + 0.7))
                        edge.read(bitmap, hostSize: hostSize,
                                  x: (inset - 0.4)...(inset + 0.6),
                                  y: (hostSize.height - 60)...(hostSize.height - 30))
                    } else {
                        let bottom = notchPillHeight - inset
                        edge.read(bitmap, hostSize: hostSize,
                                  x: 60...(hostSize.width - 60), y: (bottom - 0.7)...(bottom + 0.7))
                        let side = notchFlare + inset
                        edge.read(bitmap, hostSize: hostSize,
                                  x: (side - 0.4)...(side + 0.6), y: 42...68)
                        topOfNotch.read(bitmap, hostSize: hostSize, x: 300...800, y: 0.2...1.4)
                    }
                    let label = "\(style) switch=\(switchOn) \(name)"
                    // The floating card uses clear glass with a dark translucent
                    // shading. An empty sample must still fail for either layout.
                    let coverage = style == "mini" ? edge.coveredFraction : edge.opaqueFraction
                    #expect(edge.sampled > 0 && coverage > 0.9, "\(label)")

                    let lit = switchOn && (name == "recording" || name == "typing" || name == "resumed" || name == "wont-paste")
                    if lit {
                        #expect(edge.saturatedFraction > 0.6, "\(label): \(edge.saturatedFraction)")
                        if name == "wont-paste" {
                            // Explicit no-paste now paints red, rather than promising
                            // ordinary rainbow activity. Full fill/hold/exit is checked
                            // separately at controlled native frame times. — GPT-6.1 Sol
                            #expect(edge.hueBuckets.contains(0), "\(label): \(edge.hueBuckets)")
                        } else {
                            #expect(edge.hueBuckets.count >= 2, "\(label): \(edge.hueBuckets)")
                        }
                        if style == "notch" {
                            // The sharp U leaves the bezel edge unpainted.
                            #expect(topOfNotch.opaqueFraction > 0.9, "\(label)")
                            #expect(topOfNotch.saturatedFraction < 0.1, "\(label): \(topOfNotch.saturatedFraction)")
                        }
                    } else if name == "paused" {
                        // Only the existing dark orange Pause surface, never the rainbow.
                        #expect(edge.saturatedFraction > 0.6, "\(label): \(edge.saturatedFraction)")
                        #expect(edge.hueBuckets.count <= 1, "\(label): \(edge.hueBuckets)")
                    } else {
                        #expect(edge.saturatedFraction < 0.05, "\(label): \(edge.saturatedFraction)")
                    }
                }
            }
        }
    }

    @Test func bothStylesShareOneGateBeneathContentAndSettingsUsesTheSameKey() throws {
        for name in ["MiniRecorderView", "NotchRecorderView"] {
            let card = try source("VoiceInk/Views/Recorder/\(name).swift")
            #expect(card.contains("@AppStorage(RecorderCaptureOutlinePreference.preferenceKey)"))
            #expect(card.contains("captureOutlineEnabled && stateProvider.showsRecordingActivityOutline"))
            // Chained before the fill and the clip: above the card colour, beneath
            // every control and transcript line, and inside the card's silhouette.
            let outline = try #require(card.range(of: "RecorderCaptureOutline(shape:"))
            let fill = try #require(card.range(of: name == "MiniRecorderView"
                ? "MiniRecorderGlass(shape: cardShape" : "RecorderPanelAppearance.pausedBackground"))
            let clip = try #require(card.range(of: ".clipShape("))
            #expect(outline.lowerBound < fill.lowerBound && fill.lowerBound < clip.lowerBound)
        }
        let outline = try source("VoiceInk/Views/Recorder/RecorderCaptureOutline.swift")
        #expect(outline.contains(".allowsHitTesting(false)"))
        #expect(outline.contains("paused: reduceMotion"))
        let settings = try source("VoiceInk/Views/Settings/SettingsView.swift")
        #expect(settings.contains("@AppStorage(RecorderCaptureOutlinePreference.preferenceKey)"))
        #expect(settings.contains("Toggle(\"Recording Outline\""))
    }

    // A provider without a processing timestamp keeps the historical2x fallback;
    // real sessions use the accelerating path tested separately below.
    @Test func processingFlowRunsAnticlockwiseAtTwiceRecordingSpeed() throws {
        let date = Date(timeIntervalSinceReferenceDate: 12_345.125)
        let next = date.addingTimeInterval(0.25)
        let recording = RecorderCaptureOutlineTrace.wrapped(
            RecorderCaptureOutlineStyle.flowPhase(at: next) - RecorderCaptureOutlineStyle.flowPhase(at: date))
        let processing = RecorderCaptureOutlineTrace.wrapped(
            RecorderCaptureOutlineStyle.flowPhase(at: next, isProcessing: true)
                - RecorderCaptureOutlineStyle.flowPhase(at: date, isProcessing: true))
        #expect(abs(recording - 0.05) < 0.000_000_001)
        #expect(abs(processing + 2 * recording) < 0.000_000_001)
        #expect(RecorderCaptureOutlineStyle.frameInterval == 1.0 / 30.0)
        for file in ["MiniRecorderView.swift", "NotchRecorderView.swift"] {
            let card = try source("VoiceInk/Views/Recorder/" + file)
            #expect(card.contains("isProcessing: stateProvider.noPasteOutlineMotion?.isProcessing"))
            #expect(card.contains("?? stateProvider.recordingState.isProcessing"))
        }
    }

    @Test func processingFlowAcceleratesWithoutASpeedCapOrAnExtraDrawClock() {
        let style = RecorderCaptureOutlineStyle.self
        let started = Date(timeIntervalSinceReferenceDate: 12_345.125)
        #expect(style.processingSpeed(elapsed: 0) == 2)
        #expect(style.processingSpeed(elapsed: 2) == 8)
        #expect(style.processingSpeed(elapsed: 4) == 26)
        #expect(style.processingSpeed(elapsed: 20) > 600)
        #expect(style.processingSpeed(elapsed: 60) > 5_000)
        #expect(style.processingSpeed(elapsed: 3_600) > 19_000_000)
        #expect(style.processingTravel(elapsed: -1) == 0)
        #expect(style.flowPhase(at: started, isProcessing: true, processingStartedAt: started)
            == style.flowPhase(at: started))
        var previousGain = 0.0
        for elapsed in [0.0, 1, 2, 4, 8, 12, 60, 3_600, 86_400] {
            let gain = style.processingSpeed(elapsed: elapsed + 1) - style.processingSpeed(elapsed: elapsed)
            #expect(gain > previousGain)
            previousGain = gain
            let phase = style.flowPhase(at: started.addingTimeInterval(elapsed), isProcessing: true, processingStartedAt: started)
            #expect(phase.isFinite && abs(phase) < 1)
        }
        for elapsed in [0.0, 1, 2, 4, 8] {
            let date = started.addingTimeInterval(elapsed)
            let interval = 0.0001
            let delta = RecorderCaptureOutlineTrace.wrapped(
                style.flowPhase(at: date.addingTimeInterval(interval), isProcessing: true, processingStartedAt: started)
                    - style.flowPhase(at: date, isProcessing: true, processingStartedAt: started))
            let rate = -delta * style.lapDuration / interval
            #expect(abs(rate - style.processingSpeed(elapsed: elapsed)) < 0.002)
        }
        #expect(style.frameInterval == 1.0 / 30.0)
    }

    @Test func cappedProcessingKeepsItsDirectionAndLimitsCarriedSpeed() {
        let style = RecorderCaptureOutlineStyle.self
        let start = Date(timeIntervalSinceReferenceDate: 12_345.125)
        var charged = RecorderOutlineActivity(at: start.addingTimeInterval(-60))
        for index in 0..<600 {
            charged.addText(units: 4, at: start.addingTimeInterval(-60 + Double(index) / 10))
        }
        #expect(charged.speed(at: start) > style.maximumCappedSpeed)
        for activity: RecorderOutlineActivity? in [nil, charged] {
            func phase(_ elapsed: TimeInterval, crazyModeEnabled: Bool) -> Double {
                style.flowPhase(at: start.addingTimeInterval(elapsed), isProcessing: true,
                    processingStartedAt: start, activity: activity, crazyModeEnabled: crazyModeEnabled,
                    loadingCrazyModeEnabled: crazyModeEnabled)
            }
            #expect(phase(0, crazyModeEnabled: false)
                == style.flowPhase(at: start, activity: activity, crazyModeEnabled: false))
            let interval = 0.001
            for elapsed in [0.0, 1, 2, 60, 3_600, 86_400] {
                let travel = -RecorderCaptureOutlineTrace.wrapped(
                    phase(elapsed + interval, crazyModeEnabled: false) - phase(elapsed, crazyModeEnabled: false))
                let speed = travel * style.lapDuration / interval
                let expected = activity == nil
                    ? min(style.maximumCappedSpeed, style.processingSpeed(elapsed: elapsed))
                    : style.maximumCappedSpeed
                #expect(abs(speed - expected) < 0.005)
            }
            // From rest the original curve still fits below the cap at two seconds.
            if activity == nil {
                #expect(abs(phase(2, crazyModeEnabled: false) - phase(2, crazyModeEnabled: true)) < 1e-8)
            }
            let quarterLap = RecorderCaptureOutlineTrace.wrapped(
                phase(3.125, crazyModeEnabled: false) - phase(3, crazyModeEnabled: false))
            #expect(abs(quarterLap + 0.25) < 1e-8)
            #expect(phase(3, crazyModeEnabled: false) != phase(3, crazyModeEnabled: true))
        }
    }

    @Test func loadingAndRecordingModesShareTheBoundaryButHaveIndependentSpeeds() {
        let style = RecorderCaptureOutlineStyle.self
        let stop = Date(timeIntervalSinceReferenceDate: 12_345.125)
        var charged = RecorderOutlineActivity(at: stop.addingTimeInterval(-60))
        for index in 0..<600 {
            charged.addText(units: 4, at: stop.addingTimeInterval(-60 + Double(index) / 10))
        }
        #expect(RecorderOutlineCrazyModePreference.loadingDefault)
        #expect(charged.speed(at: stop) > style.maximumCappedSpeed)
        for recording in [false, true] {
            let visibleSpeed = recording ? charged.speed(at: stop) : style.maximumCappedSpeed
            for loading in [false, true] {
                func phase(_ elapsed: Double, processing: Bool = true) -> Double {
                    style.flowPhase(at: stop.addingTimeInterval(elapsed), isProcessing: processing,
                        processingStartedAt: stop, activity: charged, crazyModeEnabled: recording,
                        loadingCrazyModeEnabled: loading)
                }
                #expect(phase(0) == phase(0, processing: false))
                #expect(phase(0, processing: false) == charged.phase(at: stop, crazyModeEnabled: recording))
                let dt = 0.00001
                for seconds in [0.0, 1, 4, 8, 30, 60] {
                    let travel = -RecorderCaptureOutlineTrace.wrapped(phase(seconds + dt) - phase(seconds))
                    let actual = travel * style.lapDuration / dt
                    let expected = loading ? visibleSpeed + style.processingAccelerationGain * seconds * seconds
                        : style.maximumCappedSpeed
                    #expect(abs(actual - expected) < 0.01)
                }
            }
        }
    }

    @Test @MainActor func nativeCrazyModeCheckboxChangesTheMountedOutlineAndPersists() async throws {
        try await checkModeCheckbox(loading: false)
    }

    @Test @MainActor func nativeLoadingCrazyModeChangesOnlyLoadingAndPersists() async throws {
        try await checkModeCheckbox(loading: true)
    }

    @MainActor private func checkModeCheckbox(loading: Bool) async throws {
        let suite = "AgentFlowTests.crazy-mode.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = loading ? RecorderOutlineCrazyModePreference.loadingKey : RecorderOutlineCrazyModePreference.key
        let other = loading ? RecorderOutlineCrazyModePreference.key : RecorderOutlineCrazyModePreference.loadingKey
        defaults.set(false, forKey: other)
        let start = Date(timeIntervalSinceReferenceDate: 12_345.125)
        let date = start.addingTimeInterval(4.2)
        var activity = RecorderOutlineActivity(at: start)
        for index in 0..<42 {
            activity.addText(units: 12, at: start.addingTimeInterval(Double(index) / 10))
        }
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 500, height: 114))
        let root = VStack(alignment: .leading, spacing: 12) {
            Group {
                if loading {
                    RecorderOutlineLoadingCrazyModeCheckbox()
                } else {
                    RecorderOutlineCrazyModeCheckbox()
                }
            }
                .frame(height: 18, alignment: .leading)
            RecorderCaptureOutline(shape: RoundedRectangle(cornerRadius: 16),
                isProcessing: loading, processingStartedAt: loading ? start : nil,
                activity: loading ? nil : activity,
                reduceMotionForPreview: false, frameDateForPreview: date)
                .background(.black)
                .frame(height: 60)
        }
        .padding(12)
        .frame(width: 500, height: 114)
        .defaultAppStorage(defaults)
        let host = ScaledRecorderHostingView(rootView: AnyView(root), scale: 1)
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil); panel.close() }
        host.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(150))

        func image(of rect: NSRect? = nil) throws -> Data {
            host.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            let region = rect ?? host.bounds
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: region))
            host.cacheDisplay(in: region, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }

        func clickCheckbox() async throws {
            let timestamp = ProcessInfo.processInfo.systemUptime
            let point = NSPoint(x: 19, y: 93)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                modifierFlags: [], timestamp: timestamp, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: point,
                modifierFlags: [], timestamp: timestamp + 0.05, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
            // Dispatch to this fixture window only, using the existing recorder
            // mouse-test pattern. No system event or physical input. — GPT-6.2 Sol
            NSApp.postEvent(up, atStart: false)
            NSApp.sendEvent(down)
            try await Task.sleep(for: .milliseconds(100))
        }

        let outline = NSRect(x: 12, y: host.isFlipped ? 42 : 12, width: 476, height: 60)
        let onOutline = try image(of: outline)
        let onImage = try image()
        try await clickCheckbox()
        #expect(defaults.object(forKey: key) as? Bool == false)
        #expect(UserDefaults(suiteName: suite)?.object(forKey: key) as? Bool == false)
        let offImage = try image()
        #expect(onImage != offImage)
        #expect(try image(of: outline) != onOutline)
        try await clickCheckbox()
        #expect(defaults.object(forKey: key) as? Bool == true)
        #expect(try image(of: outline) == onOutline)
        #expect(defaults.object(forKey: other) as? Bool == false)
        let prefix = loading ? "loading-" : ""
        if let directory = ProcessInfo.processInfo.environment["VIPP_CRAZY_MODE_SNAPSHOT_DIR"] {
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try onImage.write(to: folder.appendingPathComponent(prefix + "crazy-mode-on.png"))
            try offImage.write(to: folder.appendingPathComponent(prefix + "crazy-mode-off.png"))
        }
    }

    @Test @MainActor func processingClockBelongsToTheSessionAndDoesNotStartDuringStopTail() throws {
        let session = RecordingSession()
        let provider: any RecorderStateProvider = session
        session.acknowledgeCaptureFinish()
        #expect(provider.outlineProcessingStartedAt == nil && session.liveRecordingState == .recording)
        session.liveRecordingState = .transcribing
        let start = try #require(provider.outlineProcessingStartedAt)
        session.liveRecordingState = .enhancing
        #expect(provider.outlineProcessingStartedAt == start)
        let other = RecordingSession()
        #expect(other.outlineProcessingStartedAt == nil)
        session.liveRecordingState = .idle
        #expect(provider.outlineProcessingStartedAt == nil)
        for file in ["MiniRecorderView.swift", "NotchRecorderView.swift"] {
            let card = try source("VoiceInk/Views/Recorder/" + file)
            #expect(card.contains("processingStartedAt: stateProvider.noPasteOutlineMotion?.processingStartedAt"))
            #expect(card.contains("?? stateProvider.outlineProcessingStartedAt"))
        }
    }

    @Test(arguments: [false, true], [false, true]) @MainActor
    func coloursActuallyMoveAndReduceMotionHoldsThemStill(processing: Bool, charged: Bool) async throws {
        // Render only the decorative leaf. No capture, session, meter, media or
        // focus-sensitive recorder action is involved. — GPT-6.1 Sol
        let size = CGSize(width: 500, height: 80)
        for reduced in [false, true] {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            let started = Date(timeIntervalSinceReferenceDate: 12_345.125)
            let firstFrame = started.addingTimeInterval(8)
            // Pixel checks use known distinct phases rather than assuming two
            // wall-clock samples of an intentionally extreme speed must differ.
            // The separate derivative/clock tests still require uncapped growth.
            let frameDates = [firstFrame, firstFrame.addingTimeInterval(processing ? 0.01 : 0.75)]
            var activity = RecorderOutlineActivity(at: started)
            activity.addText(units: 32, at: firstFrame)
            let root = { (date: Date) in
                RecorderCaptureOutline(shape: shape, isProcessing: processing,
                    processingStartedAt: processing ? started : nil,
                    activity: charged ? activity : nil,
                    reduceMotionForPreview: reduced, frameDateForPreview: date)
                    .frame(width: size.width, height: size.height)
                    .background(Color.black)
                    .clipShape(shape)
            }
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: root(firstFrame))
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.close() }

            var frames: [NSBitmapImageRep] = []
            for frame in 0..<2 {
                host.rootView = root(frameDates[frame])
                try await Task.sleep(for: .milliseconds(550))
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                frames.append(bitmap)
                // Ethan asked for no gradient into the black interior. The old
                // blurred bloom painted these pixels; the thin border must not.
                let sx = CGFloat(bitmap.pixelsWide) / size.width
                let sy = CGFloat(bitmap.pixelsHigh) / size.height
                for x in stride(from: CGFloat(30), through: 470, by: 10) {
                    for y in [CGFloat(3), 5, 7] {
                        let c = try #require(bitmap.colorAt(x: Int(x * sx), y: Int(y * sy))?.usingColorSpace(.sRGB))
                        #expect(max(c.redComponent, c.greenComponent, c.blueComponent) < 0.015)
                    }
                }
                if let directory = ProcessInfo.processInfo.environment["VIPP_OUTLINE_SNAPSHOT_DIR"] {
                    let folder = URL(fileURLWithPath: directory, isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    try data.write(to: folder.appendingPathComponent("\(processing ? "processing" : "recording")-\(charged ? "charged" : "baseline")-\(reduced ? "reduced-motion" : "flow")-frame-\(frame).png"))
                }
            }
            var changed = 0
            for y in stride(from: 0, to: frames[0].pixelsHigh, by: 2) {
                for x in stride(from: 0, to: frames[0].pixelsWide, by: 2) {
                    let a = try #require(frames[0].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    let b = try #require(frames[1].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    let difference = abs(a.redComponent - b.redComponent)
                        + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
                    if difference > 0.12 { changed += 1 }
                }
            }
            if reduced {
                #expect(changed < 8, "Reduce Motion=true, changed sampled pixels=\(changed)")
            } else {
                #expect(changed > 100, "Reduce Motion=false, changed sampled pixels=\(changed)")
            }
        }
    }

    // A context pulse starts with zero strength: its first native frame must be
    // pixel-identical to the charged/live or reverse-loading rainbow beneath it.
    // This catches using the mask's old phase for the whole border. — GPT-6.1 Sol
    @Test(arguments: [false, true]) @MainActor
    func startingContextPulseDoesNotJumpTheChargedRainbow(processing: Bool) async throws {
        let size = CGSize(width: 500, height: 80)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let started = Date(timeIntervalSinceReferenceDate: 12_345.125)
        let date = started.addingTimeInterval(8)
        var activity = RecorderOutlineActivity(at: started)
        activity.addText(units: 32, at: started)
        let reference = try #require(LiveSelectionReference("selected"))
        let pulse = try #require(RecorderContextAcceptancePulse(accepting: reference, at: date))
        let root = { (pulse: RecorderContextAcceptancePulse?) in
            RecorderCaptureOutline(shape: shape, acceptancePulse: pulse,
                isProcessing: processing, processingStartedAt: processing ? started : nil,
                activity: activity, reduceMotionForPreview: false, frameDateForPreview: date)
                .frame(width: size.width, height: size.height).background(Color.black).clipShape(shape)
        }
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: root(nil))
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil); panel.close() }
        var frames: [NSBitmapImageRep] = []
        for value in [nil, pulse] {
            host.rootView = root(value)
            try await Task.sleep(for: .milliseconds(550))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            frames.append(bitmap)
        }
        var changed = 0
        for y in stride(from: 0, to: frames[0].pixelsHigh, by: 2) {
            for x in stride(from: 0, to: frames[0].pixelsWide, by: 2) {
                let a = try #require(frames[0].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                let b = try #require(frames[1].colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                if abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                    + abs(a.blueComponent - b.blueComponent) > 0.03 { changed += 1 }
            }
        }
        #expect(changed < 8, "processing=\(processing), zero-strength pulse changed pixels=\(changed)")
    }

    @Test @MainActor func compactExpandedAndFinishingPanelAppearance() async throws {
        // The regular session owns a typing editor from start. This presentation-
        // only fixture also exercises batch/compact layouts without that editor.
        let state = OutlineAppearanceState()
        let recorder = Recorder()
        let assistant = AssistantSession()
        for style in ["mini", "notch"] {
            for (name, expanded, phase, finishing) in [
                ("compact", false, RecordingState.recording, false),
                ("expanded", true, .recording, false),
                ("stop-tail", true, .recording, true),
                ("finishing", false, .transcribing, true),
                ("enhancing", false, .enhancing, true)
            ] {
                state.showsRealtimeTranscriptHUD = expanded
                state.recordingState = phase
                state.captureFinishRequested = finishing
                let width = style == "mini" ? 640 : MiniRecorderLayoutMetrics.liveTranscriptWidth
                let card: AnyView = style == "mini"
                    ? AnyView(MiniRecorderView(stateProvider: state,
                        liveTranscriptHeight: 180, liveTranscriptWidth: 640, recorder: recorder,
                        assistantSession: assistant, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                    : AnyView(NotchRecorderView(stateProvider: state, recorder: recorder,
                        assistantSession: assistant, notchWidth: 180, notchHeight: 32,
                        liveTranscriptHeight: 180, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 300),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                let host = NSHostingView(rootView: card.frame(width: width, height: 300))
                panel.contentView = host
                panel.orderFrontRegardless()
                defer { panel.orderOut(nil); panel.close() }
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(500))
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                #expect(bitmap.pixelsWide >= Int(width))
                // The same full transcript must no longer occupy the large card
                // after Stop, although its real audio state still says recording.
                let probeY: CGFloat = style == "mini" ? 150 : 100
                let probe = try #require(bitmap.colorAt(
                    x: Int(CGFloat(bitmap.pixelsWide) / 2),
                    y: Int(probeY * CGFloat(bitmap.pixelsHigh) / 300)))
                #expect((probe.alphaComponent > 0.5) == (expanded && !finishing), "\(style) \(name)")
                if let directory = ProcessInfo.processInfo.environment["VIPP_OUTLINE_SNAPSHOT_DIR"] {
                    let folder = URL(fileURLWithPath: directory, isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    try data.write(to: folder.appendingPathComponent("\(style)-\(name)-appearance.png"))
                }
            }
        }
    }

    @Test func outlineFitsWholePixelsOnStandardAndRetinaDisplays() {
        for display: CGFloat in [1, 2] {
            for hudScale: CGFloat in [0.5, 0.85, 1] {
                let size = CGSize(width: 640, height: 101)
                let frame = CGRect(x: 0.3, y: 0.7, width: size.width * hudScale, height: size.height * hudScale)
                let pixels = RecorderCaptureOutlinePixels(localSize: size, frame: frame, displayScale: display)
                let density = display * hudScale
                #expect(abs(pixels.width * density - (pixels.width * density).rounded()) < 1e-9)
                let path = pixels.aligned(Rectangle().path(in: CGRect(origin: .zero, size: pixels.bounds.size).insetBy(
                    dx: pixels.width / 2, dy: pixels.width / 2)))
                let physical = path.boundingRect.applying(CGAffineTransform(scaleX: density, y: density))
                    .offsetBy(dx: (frame.minX + pixels.bounds.minX * hudScale) * display,
                              dy: (frame.minY + pixels.bounds.minY * hudScale) * display)
                let half = pixels.width * density / 2
                for edge in [physical.minX - half, physical.minY - half,
                             physical.maxX + half, physical.maxY + half] {
                    #expect(abs(edge - edge.rounded()) < 0.0001)
                }
                #expect(physical.minX - half >= frame.minX * display - 1e-9)
                #expect(physical.maxX + half <= frame.maxX * display + 1e-9)
            }
        }
    }

    @Test @MainActor func scaledOutlinePaintsEveryStraightEdgeEvenly() async throws {
        for scale: CGFloat in [0.5, 0.85, 1] {
            for style in ["mini", "notch"] {
                let sourceSize = CGSize(width: 640, height: 101)
                let size = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
                let outline: AnyView = style == "mini"
                    ? AnyView(RecorderCaptureOutline(shape: RoundedRectangle(cornerRadius: 14),
                        reduceMotionForPreview: true))
                    : AnyView(RecorderCaptureOutline(shape: NotchShape(topCornerRadius: 12, bottomCornerRadius: 22),
                        omitsTopEdge: true, reduceMotionForPreview: true))
                let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                let host = ScaledRecorderHostingView(rootView: AnyView(outline
                    .frame(width: sourceSize.width - 0.6, height: sourceSize.height - 0.6)
                    .padding(0.3)), scale: scale)
                panel.contentView = host
                panel.orderFrontRegardless()
                defer { panel.orderOut(nil); panel.close() }
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(250))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let sx = CGFloat(bitmap.pixelsWide) / size.width
                let sy = CGFloat(bitmap.pixelsHigh) / size.height
                func alpha(x: Int, y: Int) -> CGFloat {
                    bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
                }
                let middleX = bitmap.pixelsWide / 2
                let middleY = bitmap.pixelsHigh / 2
                let sideInset = Int((style == "notch" ? 12 : 0) * scale * sx)
                let band = max(4, Int(4 * sx))
                let left = (sideInset..<(sideInset + band)).map { alpha(x: $0, y: middleY) }.max() ?? 0
                let right = ((bitmap.pixelsWide - sideInset - band)..<(bitmap.pixelsWide - sideInset))
                    .map { alpha(x: $0, y: middleY) }.max() ?? 0
                let bottom = ((bitmap.pixelsHigh - Int(4 * sy))..<bitmap.pixelsHigh)
                    .map { alpha(x: middleX, y: $0) }.max() ?? 0
                let top = (0..<Int(4 * sy)).map { alpha(x: middleX, y: $0) }.max() ?? 0
                let edges = style == "mini" ? [left, right, top, bottom] : [left, right, bottom]
                // The fractional host can resample every edge to the same 85% alpha.
                // Compare coverage across orientations, independently of hue; the
                // reported defect was strong horizontal rows and faint side columns.
                // Found by Ethan. Fixed by GPT-6.1 Sol.
                #expect((edges.min() ?? 0) > 0.8, "\(style) scale=\(scale) edges=\(edges)")
                #expect((edges.max() ?? 0) - (edges.min() ?? 0) < 0.02,
                        "\(style) scale=\(scale) edges=\(edges)")
                if style == "notch" { #expect(top < 0.01, "Top must stay open at scale=\(scale): \(top)") }
                if let directory = ProcessInfo.processInfo.environment["VIPP_OUTLINE_SNAPSHOT_DIR"] {
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(
                        "\(style)-scaled-\(scale).png"))
                }
            }
        }
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
}

@MainActor private final class OutlineAppearanceState: ObservableObject, RecorderStateProvider {
    @Published var recordingState = RecordingState.recording
    @Published var captureFinishRequested = false
    @Published var showsRealtimeTranscriptHUD = false
    let partialTranscript = "The flowing rainbow stays around the panel while the transcript grows.\nControls and text remain clear inside the neon edge."
    var skipPostProcessing = false
    let pasteDestinationIndicatorTarget: FocusLockService.Target? = nil
    let iconActionPulse: RecorderIconActionPulse? = nil
}

/// Counts opaque and vivid pixels plus their hue sextants inside a thin band of a
/// rendered recorder card, so tests can tell the rainbow tube from black glass and
/// from the single-hue Pause surface. — Claude Opus 5.5
private struct EdgeBandReading {
    var sampled = 0
    var covered = 0
    var opaque = 0
    var saturated = 0
    var hueBuckets = Set<Int>()

    var coveredFraction: Double {
        sampled == 0 ? 0 : Double(covered) / Double(sampled)
    }

    var opaqueFraction: Double {
        sampled == 0 ? 0 : Double(opaque) / Double(sampled)
    }

    var saturatedFraction: Double {
        sampled == 0 ? 0 : Double(saturated) / Double(sampled)
    }

    /// Reads every backing-pixel row whose centre lies in `y` (points, top-left
    /// origin), stepping two pixels across `x`. — Claude Opus 5.5
    mutating func read(
        _ bitmap: NSBitmapImageRep, hostSize: CGSize,
        x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>
    ) {
        let scaleX = CGFloat(bitmap.pixelsWide) / hostSize.width
        let scaleY = CGFloat(bitmap.pixelsHigh) / hostSize.height
        let firstRow = max(0, Int((y.lowerBound * scaleY - 0.5).rounded(.up)))
        let lastRow = min(bitmap.pixelsHigh - 1, Int((y.upperBound * scaleY - 0.5).rounded(.down)))
        let firstColumn = max(0, Int(x.lowerBound * scaleX))
        let lastColumn = min(bitmap.pixelsWide - 1, Int(x.upperBound * scaleX))
        guard firstRow <= lastRow, firstColumn <= lastColumn else { return }
        for row in firstRow...lastRow {
            for column in stride(from: firstColumn, through: lastColumn, by: 2) {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { continue }
                sampled += 1
                if color.alphaComponent >= 0.80 { covered += 1 }
                if color.alphaComponent > 0.9 { opaque += 1 }
                let red = Double(color.redComponent)
                let green = Double(color.greenComponent)
                let blue = Double(color.blueComponent)
                let brightest = max(red, green, blue)
                let chroma = brightest - min(red, green, blue)
                guard chroma > 0.2, brightest > 0.35 else { continue }
                saturated += 1
                var sextant: Double
                if brightest == red {
                    sextant = (green - blue) / chroma
                } else if brightest == green {
                    sextant = (blue - red) / chroma + 2
                } else {
                    sextant = (red - green) / chroma + 4
                }
                if sextant < 0 { sextant += 6 }
                hueBuckets.insert(Int(sextant) % 6)
            }
        }
    }
}
