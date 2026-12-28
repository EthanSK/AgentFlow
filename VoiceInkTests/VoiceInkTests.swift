//
//  VoiceInkTests.swift
//  VoiceInkTests
//
//  Created by Prakash Joshi on 15/10/2024.
//

import Testing
import AppKit
import Carbon.HIToolbox
import CoreAudio
import CoreGraphics
import IOKit.hidsystem
import Darwin
import Foundation
import ImageIO
import ApplicationServices
import SQLite3
@testable import VoiceInkPlusPlus

private actor TranscriptionQueueTestGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let continuations = waiters
        waiters.removeAll()
        for continuation in continuations {
            continuation.resume()
        }
    }
}

private struct ScriptableMediaTransportSnapshot: Sendable {
    let observations: Int
    let sendAttempts: Int
    let crossedCommands: Int
}

/// Deterministic command boundary for the exact-media race tests. The fake models
/// only transport ordering; PID/source policy remains in the production controller.
private actor ScriptableMediaTransportFake: ScriptableMediaTransport {
    private var scriptedObservations: [ScriptableMediaPlaybackObservation]
    private var scriptedDispatches: [ScriptableMediaCommandDispatch]
    private let observationWaitGates: [Int: TranscriptionQueueTestGate]
    private let observationEnteredSignals: [Int: TranscriptionQueueTestGate]
    private let sendWaitGates: [Int: TranscriptionQueueTestGate]
    private let sendEnteredSignals: [Int: TranscriptionQueueTestGate]
    private var observationCount = 0
    private var sendAttemptCount = 0
    private var crossedCommandCount = 0

    init(
        observations: [ScriptableMediaPlaybackObservation],
        dispatches: [ScriptableMediaCommandDispatch] = [],
        observationWaitGates: [Int: TranscriptionQueueTestGate] = [:],
        observationEnteredSignals: [Int: TranscriptionQueueTestGate] = [:],
        sendWaitGates: [Int: TranscriptionQueueTestGate] = [:],
        sendEnteredSignals: [Int: TranscriptionQueueTestGate] = [:]
    ) {
        scriptedObservations = observations
        scriptedDispatches = dispatches
        self.observationWaitGates = observationWaitGates
        self.observationEnteredSignals = observationEnteredSignals
        self.sendWaitGates = sendWaitGates
        self.sendEnteredSignals = sendEnteredSignals
    }

    func observe(
        _ target: ScriptableMediaTarget,
        deadline: ContinuousClock.Instant
    ) async -> ScriptableMediaPlaybackObservation {
        observationCount += 1
        let index = observationCount
        await observationEnteredSignals[index]?.open()
        await observationWaitGates[index]?.wait()
        guard ContinuousClock.now < deadline else { return .unavailable }
        guard !scriptedObservations.isEmpty else { return .unavailable }
        return scriptedObservations.removeFirst()
    }

    func sendIfCurrent(
        _ command: ScriptableMediaFixedCommand,
        source: ScriptableMediaSource,
        target: ScriptableMediaTarget,
        deadline: ContinuousClock.Instant,
        cancellation: MediaCommandCancellation
    ) async -> ScriptableMediaCommandDispatch {
        sendAttemptCount += 1
        let index = sendAttemptCount
        await sendEnteredSignals[index]?.open()
        await sendWaitGates[index]?.wait()
        guard !cancellation.isCancelled() else {
            return .notSent(.cancelledBeforeDispatch)
        }
        guard ContinuousClock.now < deadline else {
            return .notSent(.deadlineExpired)
        }
        guard !scriptedDispatches.isEmpty else {
            return .notSent(.unreadableBeforeDispatch)
        }
        let result = scriptedDispatches.removeFirst()
        if result == .crossedIrreversibleBoundary {
            guard cancellation.claimDispatch() else {
                return .notSent(.cancelledBeforeDispatch)
            }
            crossedCommandCount += 1
        }
        return result
    }

    func snapshot() -> ScriptableMediaTransportSnapshot {
        ScriptableMediaTransportSnapshot(
            observations: observationCount,
            sendAttempts: sendAttemptCount,
            crossedCommands: crossedCommandCount
        )
    }
}

@MainActor
private final class ScriptableMediaControlFake: ScriptableMediaControlling {
    let source: ScriptableMediaSource
    var pauseResults: [ScriptableMediaPauseResult]
    var observationResult: ScriptableMediaPlaybackObservation
    var playResult: ScriptableMediaPlayResult
    var playCrossesBoundaryBeforeGate: Bool
    var playWaitGate: TranscriptionQueueTestGate?
    var playEnteredSignal: TranscriptionQueueTestGate?
    private(set) var pauseCalls = 0
    private(set) var playCalls = 0
    private(set) var crossedPlayCommands = 0
    private(set) var pauseDeadlines: [ContinuousClock.Instant] = []
    var runningApps: Set<ScriptableMediaApp>

    init(
        source: ScriptableMediaSource,
        pauseResults: [ScriptableMediaPauseResult],
        observationResult: ScriptableMediaPlaybackObservation? = nil,
        playResult: ScriptableMediaPlayResult = .played,
        playCrossesBoundaryBeforeGate: Bool = true,
        playWaitGate: TranscriptionQueueTestGate? = nil,
        playEnteredSignal: TranscriptionQueueTestGate? = nil,
        runningApps: Set<ScriptableMediaApp>? = nil
    ) {
        self.source = source
        self.pauseResults = pauseResults
        self.observationResult = observationResult ?? .paused(source)
        self.playResult = playResult
        self.playCrossesBoundaryBeforeGate = playCrossesBoundaryBeforeGate
        self.playWaitGate = playWaitGate
        self.playEnteredSignal = playEnteredSignal
        self.runningApps = runningApps ?? [source.app]
    }

    func makeStartupDeadline() -> ContinuousClock.Instant {
        ContinuousClock.now.advanced(by: .milliseconds(800))
    }

    func isRunning(_ app: ScriptableMediaApp) -> Bool {
        runningApps.contains(app)
    }

    func pauseIfPlaying(
        _ app: ScriptableMediaApp,
        deadline: ContinuousClock.Instant
    ) async -> ScriptableMediaPauseResult {
        pauseCalls += 1
        pauseDeadlines.append(deadline)
        guard !pauseResults.isEmpty else { return .notPlaying }
        return pauseResults.removeFirst()
    }

    func playIfPaused(
        _ source: ScriptableMediaSource
    ) async -> ScriptableMediaPlayResult {
        playCalls += 1
        await playEnteredSignal?.open()
        if playCrossesBoundaryBeforeGate {
            crossedPlayCommands += 1
        }
        await playWaitGate?.wait()
        if !playCrossesBoundaryBeforeGate, Task.isCancelled {
            return .stillPaused
        }
        if !playCrossesBoundaryBeforeGate {
            crossedPlayCommands += 1
        }
        return playResult
    }

    func observation(
        for app: ScriptableMediaApp
    ) async -> ScriptableMediaPlaybackObservation {
        observationResult
    }
}

@MainActor
private final class TranscriptionQueueTestState {
    var currentIdentities = Set<TranscriptionJobIdentity>()
    var registry = TranscriptionJobRegistry()
    var events: [String] = []
}

@MainActor
private final class PrimaryShortcutHandlerTestState {
    var recordingState: RecordingState
    var isRecorderVisible: Bool
    var toggleDestinations: [RecordingPasteDestination] = []
    var completionDispositions: [RecordingCompletionDisposition] = []
    var autoSendDispositions: [RecordingAutoSendDisposition] = []
    var pauseCallCount = 0

    init(
        recordingState: RecordingState,
        isRecorderVisible: Bool
    ) {
        self.recordingState = recordingState
        self.isRecorderVisible = isRecorderVisible
    }

    func toggle(destination: RecordingPasteDestination) {
        toggleDestinations.append(destination)
        switch recordingState {
        case .idle:
            // Match the real async start boundary: the first accepted Primary
            // chord makes the HUD/session visible while capture is `.starting`.
            recordingState = .starting
            isRecorderVisible = true
        case .starting:
            // RecorderUIManager treats a second toggle in `.starting` as an
            // accidental-start cancellation. The coalescer must prevent this.
            recordingState = .idle
            isRecorderVisible = false
        default:
            break
        }
    }

    func setCompletionDisposition(_ disposition: RecordingCompletionDisposition) {
        completionDispositions.append(disposition)
    }

    func setAutoSendDisposition(_ disposition: RecordingAutoSendDisposition) {
        autoSendDispositions.append(disposition)
    }
}

struct RecordingLetterShortcutTests {
    @Test @MainActor func primaryLetterChordPersistsThroughTheExistingShortcutStore() throws {
        let action = ShortcutAction.mode(UUID())
        defer { ShortcutStore.removeShortcutStorage(for: action) }
        let requested = Shortcut.key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: [.control, .option, .shift])
        #expect(ShortcutValidator.validationError(for: requested, action: action) == nil)
        ShortcutStore.setShortcut(requested, for: action)
        let saved = try #require(UserDefaults.standard.data(forKey: action.userDefaultsKey))
        let reloaded = try JSONDecoder().decode(Shortcut.self, from: saved)
        #expect(reloaded == requested)
        #expect(ShortcutStore.shortcut(for: action) == requested)
        #expect(RecordingShortcutManager.recordingShortcutRegistrationDescription(reloaded) == "key:3:917504")
        ShortcutStore.setShortcut(nil, for: action)
        #expect(UserDefaults.standard.data(forKey: action.userDefaultsKey) == nil)
        #expect(ShortcutStore.persistenceState(for: action) == .cleared)
        #expect(RecordingShortcutManager.recordingShortcutRegistrationDescription(ShortcutStore.shortcut(for: action)) == "unbound")
    }

    @Test @MainActor func letterPrimaryDoesNotTreatUnboundModifiersAsRecording() async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var downs: [ShortcutAction] = []
        var ups: [ShortcutAction] = []
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: [.control, .option, .shift])],
            onKeyDown: { action, _ in downs.append(action) },
            onKeyUp: { action, _ in ups.append(action) }, installSystemEventTap: false
        ))
        for modifiers: NSEvent.ModifierFlags in [[.control], [.control, .option], [.control, .option, .shift], [], [.command], [.command, .option], [.command, .option, .shift], []] {
            let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: !modifiers.isEmpty))
            event.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
            #expect(!monitor.handleCGEvent(type: .flagsChanged, event: event))
        }
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(downs.isEmpty && ups.isEmpty)
    }

    @Test(arguments: [false, true]) @MainActor func primaryLetterChordDispatchesOnePressDespiteRepeatsAndReleaseOrder(releaseModifiersFirst: Bool) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var downs: [ShortcutAction] = []
        var ups: [ShortcutAction] = []
        let flags: NSEvent.ModifierFlags = [.control, .option, .shift]
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags)],
            onKeyDown: { action, _ in downs.append(action) },
            onKeyUp: { action, _ in ups.append(action) }, installSystemEventTap: false
        ))
        func event(_ type: CGEventType, key: Int, modifiers: NSEvent.ModifierFlags) throws -> Bool {
            let value = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp))
            value.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
            return monitor.handleCGEvent(type: type, event: value)
        }
        #expect(try event(.keyDown, key: kVK_ANSI_F, modifiers: flags))
        for _ in 0..<3 { #expect(try event(.keyDown, key: kVK_ANSI_F, modifiers: flags)) }
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(downs == [.primaryRecording] && ups.isEmpty)
        if releaseModifiersFirst {
            #expect(try event(.flagsChanged, key: kVK_Shift, modifiers: [.control, .option]))
        }
        _ = try event(.keyUp, key: kVK_ANSI_F, modifiers: releaseModifiersFirst ? [] : flags)
        #expect(!monitor.handleCGEvent(type: .keyUp, event: try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_F), keyDown: false))))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(downs == [.primaryRecording] && ups == [.primaryRecording])
    }

    @Test @MainActor func letterPrimaryPreservesTheConfiguredSecondaryToggleAlias() async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var downs: [ShortcutAction] = []
        var ups: [ShortcutAction] = []
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: [.control, .option, .shift]),
                        .secondaryRecording: .modifierOnly(keyCode: nil, modifierFlags: [.command, .option, .shift])],
            deferredModifierToggleActions: [.secondaryRecording],
            onKeyDown: { action, _ in downs.append(action) },
            onKeyUp: { action, _ in ups.append(action) }, installSystemEventTap: false
        ))
        for (key, rawFlags) in [(kVK_Command, UInt(0x100008)), (kVK_Option, UInt(0x180028)), (kVK_Shift, UInt(0x1a002a)), (kVK_Shift, UInt(0x180028)), (kVK_Option, UInt(0x100008)), (kVK_Command, UInt(0))] {
            let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: rawFlags != 0))
            event.flags = CGEventFlags(rawValue: UInt64(rawFlags))
            _ = monitor.handleCGEvent(type: .flagsChanged, event: event)
        }
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(downs == [.primaryRecording] && ups == [.primaryRecording])
    }

}

struct VoiceInkTests {
    @Test @MainActor func agenticMouseMediaNextBypassesRecorderWithoutChangingPhysicalPressOwnership() throws {
        let mousePID: pid_t = 4201
        var routeRequests = 0
        let monitor = ShortcutMonitor(sourceApplicationBundleID: {
            $0 == mousePID ? "com.ethan.agentic-mouse" : nil
        })
        defer { monitor.stop() }
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .modifierOnly(keyCode: nil, modifierFlags: [.control, .option])],
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in },
            onNextTrackKeyDown: { routeRequests += 1; return true },
            installSystemEventTap: false
        ))

        func event(_ state: Int, sourcePID: pid_t) throws -> CGEvent {
            let native = try #require(NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                data1: (Int(NX_KEYTYPE_NEXT) << 16) | (state << 8), data2: -1
            ))
            let event = try #require(native.cgEvent)
            event.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(sourcePID))
            return event
        }
        let type = try #require(CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue)))
        // An ordinary physical Next still owns its complete press while the HUD is visible.
        #expect(monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYDOWN), sourcePID: 0)))
        #expect(routeRequests == 1)
        // Explicit media wheel/click cycles pass through even inside that physical press.
        for _ in 0..<3 {
            #expect(!monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYDOWN), sourcePID: mousePID)))
            #expect(!monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYUP), sourcePID: mousePID)))
        }
        #expect(routeRequests == 1)
        #expect(monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYDOWN), sourcePID: 0)))
        #expect(routeRequests == 1) // Physical repeat, not another latch request.
        #expect(monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYUP), sourcePID: 0)))
        #expect(!monitor.handleCGEvent(type: type, event: try event(Int(NX_KEYUP), sourcePID: 0)))
    }

    @Test @MainActor func unknownMediaEmittersKeepVisibleRecorderNextOwnership() throws {
        for bundle in [nil, "com.example.other", "com.ethan.agentic-mouse-other"] as [String?] {
            var routeRequests = 0
            let monitor = ShortcutMonitor(sourceApplicationBundleID: { _ in bundle })
            defer { monitor.stop() }
            monitor.start(
                shortcuts: [.primaryRecording: .modifierOnly(keyCode: nil, modifierFlags: [.control, .option])],
                onKeyDown: { _, _ in }, onKeyUp: { _, _ in },
                onNextTrackKeyDown: { routeRequests += 1; return true }, installSystemEventTap: false
            )
            let type = try #require(CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue)))
            for state in [Int(NX_KEYDOWN), Int(NX_KEYUP)] {
                let native = try #require(NSEvent.otherEvent(
                    with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                    data1: (Int(NX_KEYTYPE_NEXT) << 16) | (state << 8), data2: -1
                ))
                let event = try #require(native.cgEvent)
                event.setIntegerValueField(.eventSourceUnixProcessID, value: 4202)
                #expect(monitor.handleCGEvent(type: type, event: event))
            }
            #expect(routeRequests == 1)
        }
    }

    @Test func dashboardResourcesUseForkOwnedDestinations() throws {
        let expected: [(URL, String, String)] = [
            (AgentFlowResourceURLs.website, "ethansk.github.io", "/AgentFlow"),
            (AgentFlowResourceURLs.setupGuide, "github.com", "/EthanSK/AgentFlow/blob/main/SETUP.md"),
            (AgentFlowResourceURLs.ethanSetup, "ethansk.github.io", "/ethan-setup"),
            (AgentFlowResourceURLs.agenticMouse, "ethansk.github.io", "/agentic-mouse"),
            (AgentFlowResourceURLs.repository, "github.com", "/EthanSK/AgentFlow"),
        ]
        for (url, host, path) in expected {
            #expect(url.scheme == "https")
            #expect(url.host == host)
            #expect(url.path == path)
        }

        // A fork issue must not be sent to upstream's support address or
        // silently prefill the user's system information into a public report.
        let resources = try repositorySource("VoiceInk/Views/Dashboard/HelpAndResourcesSection.swift")
        #expect(!resources.contains("EmailSupport.openSupportEmail"))
        let dashboard = try repositorySource("VoiceInk/Views/Dashboard/DashboardContent.swift")
        // Both Dashboard layouts must still show the fork-owned links and
        // route Chrome setup through the same window action.
        let resourcesSection = "HelpAndResourcesSection(onOpenChromeSetup: openChromeVideoSetup)"
        #expect(dashboard.components(separatedBy: resourcesSection).count == 3)
        #expect(resources.contains("action: onOpenChromeSetup"))
    }

    @Test func replacedNotificationCannotDismissOrRunItsSuccessor() {
        var identity = NotificationPresentationIdentity()
        let failed = identity.begin()
        let firstConsumed = identity.consume(failed)
        #expect(firstConsumed)
        let retryFailed = identity.begin()
        let oldConsumed = identity.consume(failed)
        #expect(!oldConsumed) // Old view onClose and old timer.
        #expect(identity.current == retryFailed)
        let retryConsumed = identity.consume(retryFailed)
        #expect(retryConsumed)
        let duplicateConsumed = identity.consume(retryFailed)
        #expect(!duplicateConsumed) // Double-click is one-shot.
        let replaced = identity.begin()
        let current = identity.begin()
        let replacedConsumed = identity.consume(replaced)
        #expect(!replacedConsumed)
        #expect(identity.current == current)
    }

    @Test @MainActor func transcriptionRetryRejectsDeliveredCanceledAndNoPasteResults() {
        for status in [nil, TranscriptionStatus.pending.rawValue,
                       TranscriptionStatus.completed.rawValue, TranscriptionStatus.failed.rawValue,
                       TranscriptionStatus.canceled.rawValue, TranscriptionStatus.canceledWithResult.rawValue] {
            for canceled in [false, true] {
                for completion in [RecordingCompletionDisposition.normalDelivery, .clipboardOnly] {
                    for followUp in [false, true] {
                        #expect(FailedTranscriptionRetry.isEligible(
                            status: status, canceled: canceled,
                            completion: completion, isAssistantFollowUp: followUp
                        ) == (status == TranscriptionStatus.failed.rawValue && !canceled
                              && completion == .normalDelivery && !followUp))
                    }
                }
            }
        }
    }

    @Test @MainActor func transcriptionRetryUsesCurrentRequestAndKeepsEachDestinationRoute() throws {
        let model = CloudModel(name: "retry-fixture", displayName: "Retry fixture",
                               description: "Offline test only", provider: .gemini,
                               speed: 1, accuracy: 1, isMultilingual: true,
                               supportsStreaming: true, supportedLanguages: ["en": "English"])
        let mode = ModeConfig(name: "Original Next Mode", isAIEnhancementEnabled: false, outputMode: .paste, autoSendKey: .enter)
        let configuration = TranscriptionRuntimeConfiguration(
            mode: mode, model: model, language: "en", isRealtimeEnabled: true,
            requestContext: TranscriptionRequestContext(language: "en", prompt: "frozen vocabulary")
        )
        let selectedModel = CloudModel(name: "new-selected-model", displayName: "Current model",
            description: "Offline test only", provider: .openAI, speed: 1, accuracy: 1,
            isMultilingual: true, supportsStreaming: true, supportedLanguages: ["en": "English"])
        let currentMode = ModeConfig(name: "Current Mode", isAIEnhancementEnabled: false,
            outputMode: .paste, autoSendKey: .none)
        let currentConfiguration = TranscriptionRuntimeConfiguration(
            mode: currentMode, model: selectedModel, language: "en", isRealtimeEnabled: true,
            requestContext: TranscriptionRequestContext(language: "en", prompt: "current request")
        )
        for route in [RecordingPasteDestination.primaryCurrentInput, .recordingStart, .focusedDuringTranscription] {
            let originalURL = URL(fileURLWithPath: "/private/tmp/original-\(UUID()).wav")
            let retryURL = URL(fileURLWithPath: "/private/tmp/retry-\(UUID()).wav")
            let original = RecordingSession(phase: .transcribing)
            original.audioURL = originalURL
            original.transcriptionConfiguration = configuration
            original.pasteTarget = RecordingPasteTarget(destination: route, focusedInput: nil, mode: mode)
            original.skipPostProcessing = true
            original.autoSendDisposition = .suppressOnce
            let record = Transcription(text: "failure", duration: 9,
                                       audioFileURL: originalURL.absoluteString,
                                       realtimeDraftText: "retained HUD words",
                                       preservesOriginalAudioForRecovery: true,
                                       transcriptionStatus: .failed)
            let retry = try #require(FailedTranscriptionRetry(generation: 7, session: original, transcription: record))
            original.clearContext()
            original.pasteTarget = RecordingPasteTarget(destination: .primaryCurrentInput, focusedInput: nil)
            #expect(retry.claim(currentGeneration: 7))
            #expect(!retry.claim(currentGeneration: 7))
            let session = retry.makeSession(audioURL: retryURL, using: currentConfiguration)
            #expect(session.id != original.id)
            #expect(session.phase == .transcribing)
            #expect(session.liveRecordingState == .transcribing)
            #expect(session.audioURL == retryURL)
            #expect(session.transcriptionConfiguration?.model.id == selectedModel.id)
            #expect(session.transcriptionConfiguration?.model.id != model.id)
            #expect(session.transcriptionConfiguration?.requestContext.openAITranscriptionPrompt == "current request")
            #expect(session.transcriptionConfiguration?.mode == currentMode)
            #expect(session.pasteTarget.destination == route)
            #expect(session.pasteTarget.mode == (route == .primaryCurrentInput ? nil : mode))
            #expect(session.recordingStartFocusedInput == nil)
            #expect(session.transcriptionSession == nil)
            #expect(session.recoverablePartialTranscript == "retained HUD words")
            #expect(session.skipPostProcessing && session.autoSendDisposition == .suppressOnce)
            #expect(record.audioFileURL == originalURL.absoluteString)
            #expect(record.transcriptionStatus == TranscriptionStatus.failed.rawValue)
            #expect(record.preservesOriginalAudioForRecovery)
            var registry = TranscriptionJobRegistry()
            let originalIdentity = registry.register(recordingSessionID: original.id, transcriptionID: record.id, audioURL: originalURL)
            let retryIdentity = registry.register(recordingSessionID: session.id, transcriptionID: UUID(), audioURL: retryURL)
            #expect(originalIdentity != nil)
            #expect(retryIdentity != nil)
            let stale = try #require(FailedTranscriptionRetry(generation: 7, session: original, transcription: record))
            #expect(!stale.claim(currentGeneration: 8))
            #expect(!stale.claim(currentGeneration: 7))
        }
    }

    @Test @MainActor func mixedFailureRetryRetainsContextButNeverPastesOrSubmitsAgain() throws {
        let session = RecordingSession(phase: .recording)
        session.liveRecordingState = .recording
        session.audioURL = URL(fileURLWithPath: "/tmp/mixed-retry.wav")
        session.transcriptionConfiguration = .init(mode: nil,
            model: NativeAppleModel(name: "unused", displayName: "unused", description: "test",
                isMultilingualModel: false, supportedLanguages: [:]), language: "en",
            isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil))
        session.updateTypedInput("Already pasted keyboard words")
        session.phase = .transcribing
        let record = Transcription(text: "typed", duration: 1,
            audioFileURL: session.audioURL?.absoluteString, transcriptionStatus: .failed)
        let retry = try #require(FailedTranscriptionRetry(generation: 1, session: session, transcription: record))
        let restored = retry.makeSession(audioURL: URL(fileURLWithPath: "/tmp/retry-copy.wav"),
            using: try #require(session.transcriptionConfiguration))
        #expect(restored.completionDisposition == .clipboardOnly)
        #expect(restored.autoSendDisposition == .suppressOnce)
        #expect(restored.liveSelectionReferencesForDelivery.contains { $0.isTypedText })
    }

    @Test func retryUsesRetiredFailureAndNormalQueueWithoutStartingCapture() throws {
        let engine = try repositorySource("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let retryStart = try #require(engine.range(of: "    private func retryFailedTranscription("))
        let retryEnd = try #require(engine.range(of: "    /// Resolve whether this normal Primary paste", range: retryStart.upperBound..<engine.endIndex))
        let retry = engine[retryStart.lowerBound..<retryEnd.lowerBound]
        let modelSnapshot = try #require(retry.range(of: "ModeRuntimeResolver.transcriptionConfiguration("))
        let claim = try #require(retry.range(of: "retry.claim(currentGeneration:"))
        let fileCopy = try #require(retry.range(of: "Task.detached(priority: .userInitiated)"))
        #expect(modelSnapshot.lowerBound < claim.lowerBound)
        #expect(modelSnapshot.lowerBound < fileCopy.lowerBound)
        #expect(retry.contains("retry.makeSession(audioURL: retryAudioURL, using: configuration)"))
        #expect(retry.contains("transcriptionConfiguration: configuration"))
        #expect(!retry.contains("retry.configuration"))
        #expect(retry.contains("retry.claim(currentGeneration:"))
        #expect(retry.contains("Task.detached(priority: .userInitiated)"))
        #expect(retry.contains("try retryOriginalStillExists(retry)"))
        #expect(retry.contains("try modelContext.save()"))
        #expect(retry.contains("preservesOriginalAudioForRecovery: false"))
        #expect(retry.contains("enqueueTranscription(for: session, transcription: transcription)"))
        #expect(!retry.contains("toggleRecord("))
        #expect(!retry.contains("startRecording("))
        #expect(!retry.contains("captureFocusedInput"))
        #expect(!retry.contains("playStartSound"))
        #expect(!retry.contains("AudioTranscriptionService"))
        let pipelineRun = try #require(engine.range(of: "let failureNotice = await self.runPipeline(for: job,"))
        let retired = try #require(engine.range(of: "self.transcriptionJobRegistry.remove(identity)", range: pipelineRun.upperBound..<engine.endIndex))
        let presented = try #require(engine.range(of: "self.showTranscriptionFailure(failureNotice)"))
        #expect(retired.lowerBound < presented.lowerBound)
        #expect(engine.contains("identity.generation == self.transcriptionJobRegistry.generation"))
        #expect(engine.contains("let shouldPresentFailure = jobIsCurrent() && !jobShouldCancel()"))
        let notification = try repositorySource("VoiceInk/Notifications/NotificationManager.swift")
        #expect(notification.contains("preservesErrorCopyAction"))
        #expect(notification.contains("presentationID: presentationID) == true"))
        #expect(notification.contains(".nonactivatingPanel"))
    }

    @Test func appNapProtectionRemainsLifetimeOwnedWithoutKeepingMacAwake() throws {
        let guardSource = try repositorySource("VoiceInk/Services/AppNapGuard.swift")
        let app = try repositorySource("VoiceInk/VoiceInk.swift")
        #expect(guardSource.contains(".userInitiatedAllowingIdleSystemSleep"))
        #expect(guardSource.contains("private var activityToken: NSObjectProtocol?"))
        #expect(guardSource.contains("endActivity(activityToken)"))
        #expect(app.contains("_ = AppNapGuard.shared"))
    }


    @Test func liveSelectionReferencePreservesFullTextAndKeepsPreviewCompact() throws {
        let source = String(repeating: "a", count: 250)
            + "MIDDLE_WITHIN_LIMIT_MUST_SURVIVE"
            + String(repeating: "z", count: 8_000)
        let reference = try #require(LiveSelectionReference(source))
        let message = LiveSelectionReference.interleaving(
            [reference.anchored(after: "Please check")],
            with: "Please check this section."
        )

        #expect(!reference.omittedMiddle)
        #expect(!reference.truncated)
        #expect(reference.characterCount == source.count)
        #expect(message.hasPrefix("Please check\n\n<codex_selection index=\"1\""))
        #expect(message.hasSuffix("</codex_selection>\n\nthis section."))
        #expect(message.contains("middle_omitted=\"false\""))
        #expect(message.contains("truncated=\"false\""))
        #expect(message.contains("<text>\(source)</text>"))
        #expect(message.contains("MIDDLE_WITHIN_LIMIT_MUST_SURVIVE"))
        #expect(!message.contains("<start>"))
        #expect(!message.contains("<end>"))
        #expect(reference.preview.count < source.count)
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())
        #expect(LiveSelectionReference.interleaving([reference], with: "")
                .contains("<codex_selection index=\"1\""))
    }

    @Test func liveSelectionReferencePreservesLongMultilineTextAcrossApps() throws {
        let source = "  first\n\n\tthird\nfourth\nfifth\nSIXTH_MUST_SURVIVE\n"
            + String(repeating: "    selected code line\n", count: 200) + "  "
        let reference = try #require(LiveSelectionReference(source))
        let message = LiveSelectionReference.interleaving(
            [reference.scopedToApplication(name: "TextEdit", bundleID: "com.apple.TextEdit")],
            with: "Read this"
        )
        #expect(reference.characterCount == source.count)
        #expect(!reference.truncated)
        #expect(message.contains("truncated=\"false\""))
        #expect(message.contains("<text>\(source)</text>"))
        #expect(message.contains("SIXTH_MUST_SURVIVE"))
        #expect(reference.preview.count < 110)
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())
        let exactlyAtCap = try #require(LiveSelectionReference(String(repeating: "😀", count: 8_000)))
        #expect(!exactlyAtCap.truncated)
        let overCap = try #require(LiveSelectionReference(String(repeating: "😀", count: 8_001)))
        #expect(!overCap.truncated)
        #expect(overCap.characterCount == 8_001)
    }

    @Test func liveSelectionXMLQuotesSelectedTextAndKeepsOrder() throws {
        let first = try #require(LiveSelectionReference("alpha\u{0000} & <selection> \"quoted\" 'text'"))
        let second = try #require(LiveSelectionReference("second passage"))
        let message = LiveSelectionReference.interleaving(
            [first.anchored(after: "Compare"), second.anchored(after: "Compare these")],
            with: "Compare these sections."
        )
        let parts = message.components(separatedBy: "\n\n")

        #expect(parts.count == 5)
        #expect(parts[0] == "Compare")
        #expect(parts[1].contains("<codex_selection index=\"1\""))
        #expect(parts[1].contains("<text>alpha &amp; &lt;selection&gt; \"quoted\" 'text'</text>"))
        #expect(parts[2] == "these")
        #expect(parts[3].contains("<codex_selection index=\"2\""))
        #expect(parts[3].contains("<text>second passage</text>"))
        #expect(parts[4] == "sections.")
        #expect(XMLParser(data: Data(parts[1].utf8)).parse())
        #expect(XMLParser(data: Data(parts[3].utf8)).parse())
    }

    @Test func boundedSelectionPreservesInternalWhitespaceAndEscapesXML() throws {
        let selected = "  \nFirst line & <tag>\n\n  indented second line\n  "
        let reference = try #require(LiveSelectionReference(selected))
        let message = LiveSelectionReference.interleaving([reference], with: "Read this")
        #expect(reference.characterCount == selected.count)
        #expect(!reference.truncated)
        #expect(message.contains(
            "<text>  \nFirst line &amp; &lt;tag&gt;\n\n  indented second line\n  </text>"
        ))
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())
    }

    @Test func liveSelectionXMLLabelsOnlyAProvenCodexTask() throws {
        let threadID = "019f5cec-30d7-7d53-a564-2f73ed8e0784"
        let selected = try #require(LiveSelectionReference("relevant line"))
        let labeled = selected.scopedToCodexThread(
            id: threadID,
            title: "First chat & <second> \"task\""
        )
        let xml = LiveSelectionReference.interleaving([labeled], with: "Compare this")
        #expect(xml.contains("task_id=\"\(threadID)\""))
        #expect(xml.contains("task_title=\"First chat &amp; &lt;second&gt; &quot;task&quot;\""))
        #expect(XMLParser(data: Data("<root>\(xml)</root>".utf8)).parse())

        let unknown = LiveSelectionReference.interleaving(
            [selected.scopedToCodexThread(id: "not-a-task", title: "Wrong chat")],
            with: "Compare this"
        )
        #expect(!unknown.contains("task_id="))
        #expect(!unknown.contains("Wrong chat"))
    }

    @Test func liveSelectionFromAnotherAppCarriesOnlyAppIdentity() throws {
        let selected = try #require(LiveSelectionReference("Look at <this> & that"))
        let reference = selected
            .scopedToCodexThread(
                id: "019f5cec-30d7-7d53-a564-2f73ed8e0784",
                title: "Unrelated task"
            )
            .scopedToApplication(name: "Example & Editor", bundleID: "com.example.Editor")
        let message = LiveSelectionReference.interleaving(
            [reference.anchored(after: "Compare")],
            with: "Compare this"
        )

        #expect(message.contains("<app_selection index=\"1\" source=\"Example &amp; Editor\""))
        #expect(message.contains("bundle_id=\"com.example.Editor\""))
        #expect(message.contains("<text>Look at &lt;this&gt; &amp; that</text>"))
        #expect(message.contains("</app_selection>"))
        #expect(!message.contains("codex_selection"))
        #expect(!message.contains("task_id="))
        #expect(!message.contains("Unrelated task"))
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())
        #expect(LiveSelectionReference.previewParts(
            [reference], with: ""
        ) == [.selection("Example & Editor — “Look at <this> & that”")])

        let noBundle = LiveSelectionReference.interleaving(
            [selected.scopedToApplication(name: nil, bundleID: "bad bundle id")],
            with: "Compare"
        )
        #expect(noBundle.contains("source=\"Application\""))
        #expect(!noBundle.contains("bundle_id="))
    }

    @Test func chromeSelectionIncludesOnlyProvenBoundedDOMContext() throws {
        let raw = #"{"selectedText":"Share & Save","url":"https://www.youtube.com/watch?v=AbC_123-xyZ&token=secret#private","title":"Useful video","elementTag":"button","elementRole":"button","elementLabel":"Save & share"}"#
        let context = try #require(ChromeSelectionContextReader.parse(raw))
        let selected = try #require(LiveSelectionReference(context.selectedText))
        let message = LiveSelectionReference.interleaving(
            [selected.scopedToApplication(name: "Google Chrome", bundleID: "com.google.Chrome")
                .scopedToChrome(context)],
            with: "Look here"
        )
        #expect(message.contains("page_url=\"https://www.youtube.com/watch?v=AbC_123-xyZ\""))
        #expect(message.contains("page_title=\"Useful video\""))
        #expect(message.contains("element_tag=\"button\" element_role=\"button\""))
        #expect(message.contains("element_label=\"Save &amp; share\""))
        #expect(!message.contains("secret"))
        #expect(!message.contains("private"))
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())

        let unrelated = LiveSelectionReference.interleaving(
            [selected.scopedToApplication(name: "TextEdit", bundleID: "com.apple.TextEdit")
                .scopedToChrome(context)], with: "Look here"
        )
        #expect(!unrelated.contains("page_url="))
        #expect(ChromeSelectionContextReader.parse(
            #"{"selectedText":"text","url":"file:///private/a","title":"secret"}"#
        ) == nil)
    }

    @Test func codexSelectionTitleIsReadOnlyAndExactIDScoped() throws {
        let threadID = "019f5cec-30d7-7d53-a564-2f73ed8e0784"
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceink-codex-title-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: databaseURL) }
        var database: OpaquePointer?
        #expect(sqlite3_open(databaseURL.path, &database) == SQLITE_OK)
        defer { if let database { sqlite3_close(database) } }
        let fixture = """
            CREATE TABLE threads (id TEXT PRIMARY KEY, name TEXT, title TEXT NOT NULL);
            INSERT INTO threads VALUES ('\(threadID)', 'First chat & <second>', 'Old title');
            """
        #expect(sqlite3_exec(database, fixture, nil, nil, nil) == SQLITE_OK)
        #expect(CodexSelectionThreadTitleReader.title(
            for: threadID, databaseURL: databaseURL
        ) == "First chat & <second>")
        #expect(CodexSelectionThreadTitleReader.title(
            for: "019f5cec-30d7-7d53-a564-2f73ed8e0785", databaseURL: databaseURL
        ) == nil)
        #expect(CodexSelectionThreadTitleReader.title(
            for: "not-a-task", databaseURL: databaseURL
        ) == nil)
    }

    @Test @MainActor func liveSelectionBelongsOnlyToItsRecording() throws {
        let first = RecordingSession()
        let second = RecordingSession()
        let reference = try #require(LiveSelectionReference("One selected phrase"))

        first.partialTranscript = "Words spoken before selection"
        first.recordLiveSelection(reference)
        #expect(first.liveSelectionReferences == [
            reference.anchored(after: "Words spoken before selection")
        ])
        #expect(second.liveSelectionReferences.isEmpty)

        first.phase = .transcribing
        first.recordLiveSelection(reference)
        #expect(first.liveSelectionReferences.count == 1)
        #expect(second.liveSelectionReferences.isEmpty)
    }

    @Test @MainActor func repeatedHighlightsWithoutSpeechPreserveReadingTrail() throws {
        let session = RecordingSession()
        let first = try #require(LiveSelectionReference("first highlight"))
        let second = try #require(LiveSelectionReference("second highlight"))
        let third = try #require(LiveSelectionReference("third highlight"))
        let screenshot = try #require(LiveSelectionReference(
            screenshotURL: URL(fileURLWithPath: "/Users/test/Screenshots/example.png")
        ))

        session.partialTranscript = "Look"
        session.recordLiveSelection(first)
        session.recordLiveSelection(second)
        #expect(session.liveSelectionReferences == [
            first.anchored(after: "Look"), second.anchored(after: "Look")
        ])

        session.recordLiveSelection(screenshot)
        session.recordLiveSelection(third)
        #expect(session.liveSelectionReferences == [
            first.anchored(after: "Look"), second.anchored(after: "Look"),
            screenshot.anchored(after: "Look"), third.anchored(after: "Look")
        ])
        #expect(LiveSelectionReference.previewParts(
            session.liveSelectionReferences, with: "Look"
        ) == [
            .speech("Look"), .selection("“first highlight”"),
            .selection("“second highlight”"), .screenshot("example.png"),
            .selection("“third highlight”")
        ])

        let message = LiveSelectionReference.interleaving(
            session.liveSelectionReferences, with: "Look"
        )
        #expect(message.range(of: "first highlight")!.lowerBound
                < message.range(of: "second highlight")!.lowerBound)
        #expect(message.range(of: "second highlight")!.lowerBound
                < message.range(of: "<local_screenshot")!.lowerBound)
        #expect(message.range(of: "<local_screenshot")!.lowerBound
                < message.range(of: "third highlight")!.lowerBound)
        #expect(message.contains("<codex_selection index=\"3\""))

        session.partialTranscript = "Look again"
        session.recordLiveSelection(first)
        #expect(session.liveSelectionReferences.last == first.anchored(after: "Look again"))
        #expect(session.liveSelectionReferences.count == 5)
    }

    @Test @MainActor func liveSelectionNeedsASelectionGesture() {
        let point = NSPoint(x: 10, y: 10)
        #expect(!LiveSelectionCapture.isSelectionGesture(
            from: point, to: NSPoint(x: 11, y: 10), clickCount: 1
        ))
        #expect(LiveSelectionCapture.isSelectionGesture(
            from: point, to: NSPoint(x: 30, y: 10), clickCount: 1
        ))
        #expect(LiveSelectionCapture.isSelectionGesture(
            from: point, to: point, clickCount: 2
        ))
        #expect(LiveSelectionCapture.hasStableSource(expectedPID: 77, currentPID: 77))
        #expect(!LiveSelectionCapture.hasStableSource(expectedPID: 77, currentPID: 78))
        #expect(!LiveSelectionCapture.hasStableSource(expectedPID: nil, currentPID: 77))
    }

    @Test func selectedTextPreviewInterleavesEveryHighlightWithLiveSpeech() throws {
        let first = try #require(LiveSelectionReference("first highlight"))
        let second = try #require(LiveSelectionReference("second highlight"))
        let references = [
            first.anchored(after: "Hello"),
            second.anchored(after: "Hello I am")
        ]
        #expect(LiveSelectionReference.previewParts(
            references, with: "Hello I am talking now"
        ) == [
            .speech("Hello"), .selection("“first highlight”"),
            .speech("I am"), .selection("“second highlight”"),
            .speech("talking now")
        ])
        // Equal-anchor gestures stay separate in the HUD as a reading trail.
        #expect(LiveSelectionReference.previewParts(
            [first.anchored(after: "Hello"), second.anchored(after: "Hello")],
            with: "Hello again"
        ) == [
            .speech("Hello"), .selection("“first highlight”"),
            .selection("“second highlight”"), .speech("again")
        ])
        #expect(LiveSelectionReference.previewParts(references, with: "") == [
            .selection("“first highlight”"), .selection("“second highlight”")
        ])
        #expect(MiniRecorderLayoutMetrics.liveTranscriptHeight == 56)

        let components = try repositorySource("VoiceInk/Views/Recorder/RecorderComponents.swift")
        let mini = try repositorySource("VoiceInk/Views/Recorder/MiniRecorderView.swift")
        let notch = try repositorySource("VoiceInk/Views/Recorder/NotchRecorderView.swift")
        // Rendering and scroll updates must observe the same cached chronological
        // preview, not independently rebuild it for every meter-driven redraw.
        #expect(components.contains("let parts = cachedPreviewParts ?? LiveSelectionReference.previewParts"))
        #expect(components.contains(".onChange(of: parts)"))
        #expect(!components.contains("if let selectionPreview"))
        for source in [mini, notch] {
            // The active typed run has its own editable field; sealed prose and
            // source references remain in the same chronological preview.
            #expect(source.contains("selectionReferences: stateProvider.liveContextPreviewReferences"))
            #expect(source.contains("cachedPreviewParts: stateProvider.liveContextPreviewParts"))
            #expect(source.contains("get: { stateProvider.typedInput }"))
            #expect(!source.contains("speech + \"\\n\" + selection"))
        }
    }

    @Test @MainActor func silentHighlightsProduceReferenceOnlyXMLInCaptureOrder() throws {
        let session = RecordingSession()
        let first = try #require(LiveSelectionReference("first thing read"))
        let second = try #require(LiveSelectionReference("second thing read"))
        let screenshot = try #require(LiveSelectionReference(
            screenshotURL: URL(fileURLWithPath: "/Users/test/Screenshots/reading.png")
        ))
        session.recordLiveSelection(first)
        session.recordLiveSelection(second)
        session.recordLiveSelection(screenshot)

        #expect(LiveSelectionReference.previewParts(
            session.liveSelectionReferences, with: ""
        ) == [
            .selection("“first thing read”"),
            .selection("“second thing read”"), .screenshot("reading.png")
        ])
        let message = LiveSelectionReference.interleaving(
            session.liveSelectionReferences, with: ""
        )
        #expect(message.contains("<codex_selection index=\"1\""))
        #expect(message.contains("<codex_selection index=\"2\""))
        #expect(message.range(of: "first thing read")!.lowerBound
                < message.range(of: "second thing read")!.lowerBound)
        #expect(message.range(of: "second thing read")!.lowerBound
                < message.range(of: "<local_screenshot")!.lowerBound)
        #expect(XMLParser(data: Data("<root>\(message)</root>".utf8)).parse())
        #expect(LiveSelectionReference.interleaving(
            session.liveSelectionReferences, with: " \n "
        ) == message)
    }

    @Test @MainActor func savedScreenshotPathJoinsSpeechAndSelectionsInCaptureOrder() throws {
        let selection = try #require(LiveSelectionReference("the line before the screenshot"))
        let screenshot = try #require(LiveSelectionReference(
            screenshotURL: URL(fileURLWithPath: "/Users/test/Screenshots/Screenshot & <one>.png")
        ))
        let references = [
            selection.anchored(after: "Look"),
            screenshot.anchored(after: "Look at this")
        ]
        #expect(LiveSelectionReference.previewParts(
            references, with: "Look at this now"
        ) == [
            .speech("Look"), .selection("“the line before the screenshot”"),
            .speech("at this"), .screenshot("Screenshot & <one>.png"),
            .speech("now")
        ])
        let message = LiveSelectionReference.interleaving(
            references, with: "Look at this now"
        )
        #expect(message.contains("<local_screenshot path=\"/Users/test/Screenshots/Screenshot &amp; &lt;one&gt;.png\"/>"))
        #expect(message.range(of: "<codex_selection")!.lowerBound
                < message.range(of: "<local_screenshot")!.lowerBound)
        let screenshotFirst = LiveSelectionReference.interleaving(
            [screenshot.anchored(after: "Look"), selection.anchored(after: "Look at this")],
            with: "Look at this now"
        )
        #expect(screenshotFirst.contains("<codex_selection index=\"1\""))
        #expect(XMLParser(data: Data(
            "<root>\(message)</root>".utf8
        )).parse())
        #expect(LiveSelectionReference(screenshotURL: URL(string: "https://example.com/a.png")!) == nil)
        let trueMarker = try PropertyListSerialization.data(
            fromPropertyList: true, format: .binary, options: 0
        )
        let falseMarker = try PropertyListSerialization.data(
            fromPropertyList: false, format: .binary, options: 0
        )
        #expect(LiveSelectionCapture.isScreenshotMarker(trueMarker))
        #expect(!LiveSelectionCapture.isScreenshotMarker(falseMarker))
    }

    @Test @MainActor func onlyFreshNativeScreenshotsEnterLiveContext() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceink-screenshot-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date()
        let screenshot = directory.appendingPathComponent("Screenshot test.png")
        try Data([0x89, 0x50, 0x4e, 0x47]).write(to: screenshot)
        #expect(!LiveSelectionCapture.isNativeScreenshot(screenshot, since: start))
        let marker = try PropertyListSerialization.data(
            fromPropertyList: true, format: .binary, options: 0
        )
        let attribute = "com.apple.metadata:kMDItemIsScreenCapture"
        let result = marker.withUnsafeBytes { bytes in
            screenshot.path.withCString { path in
                attribute.withCString { name in
                    setxattr(path, name, bytes.baseAddress, marker.count, 0, 0)
                }
            }
        }
        #expect(result == 0)
        #expect(LiveSelectionCapture.isNativeScreenshot(screenshot, since: start))
        #expect(!LiveSelectionCapture.isNativeScreenshot(
            screenshot, since: Date().addingTimeInterval(10)
        ))
        // Measure from the file's actual timestamp, not how long this test took
        // to write it. The inclusive five-second window is anchored to shortcut
        // activation even when capture attaches after the start handshake.
        let created = try #require(screenshot.resourceValues(forKeys: [.creationDateKey]).creationDate)
        for age in [1.0, 3.0, 4.9, 5.0] {
            #expect(LiveSelectionCapture.findNativeScreenshots(
                in: directory, activatedAt: created.addingTimeInterval(age)
            ).map(\.0.lastPathComponent) == [screenshot.lastPathComponent])
        }
        #expect(LiveSelectionCapture.findNativeScreenshots(
            in: directory, activatedAt: created.addingTimeInterval(5.01)
        ).isEmpty)
        let ordinaryImage = directory.appendingPathComponent("Screenshot not-native.png")
        try Data([0x89, 0x50, 0x4e, 0x47]).write(to: ordinaryImage)
        #expect(!LiveSelectionCapture.findNativeScreenshots(
            in: directory, activatedAt: Date()
        ).map(\.0.lastPathComponent).contains(ordinaryImage.lastPathComponent))
    }

    @Test @MainActor func nativeScreenshotEXIFWorksWithoutSpotlightOrExtendedAttributes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceink-screenshot-exif-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: 1, height: 1,
            bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())

        // Real Screenshot files on the bedside Mac carry this embedded marker
        // without kMDItemIsScreenCapture. Fixtures contain no private screen pixels.
        for (type, ext) in [("public.png", "png"), ("public.jpeg", "jpg")] {
            for (name, comment, accepted) in [
                ("native", "Screenshot", true),
                ("Screenshot ordinary", "A screenshot of a holiday", false),
                ("Screenshot unmarked", "", false)
            ] {
                let file = directory.appendingPathComponent("\(name).\(ext)")
                let destination = try #require(CGImageDestinationCreateWithURL(
                    file as CFURL, type as CFString, 1, nil))
                let properties = [kCGImagePropertyExifDictionary:
                    [kCGImagePropertyExifUserComment: comment]] as CFDictionary
                CGImageDestinationAddImage(destination, image, properties)
                #expect(CGImageDestinationFinalize(destination))
                let created = try #require(file.resourceValues(forKeys: [.creationDateKey]).creationDate)
                #expect(LiveSelectionCapture.isNativeScreenshot(file, since: created) == accepted)
                #expect(!LiveSelectionCapture.isNativeScreenshot(file, since: created.addingTimeInterval(10)))
                let captured = LiveSelectionCapture.findNativeScreenshots(
                    in: directory, activatedAt: created.addingTimeInterval(4.9))
                #expect(captured.contains(where: { $0.0 == file }) == accepted)
            }
        }
    }

    @Test func recorderContextGrowsBeforeItsScreenBound() throws {
        #expect(MiniRecorderLayoutMetrics.liveTranscriptWidth == 1100)
        #expect(MiniRecorderLayoutMetrics.liveTranscriptFontSize == 18)
        #expect(MiniRecorderLayoutMetrics.notchTranscriptSideExpansion == 360)
        let short = MiniRecorderLayoutMetrics.transcriptHeight(
            parts: [.speech("Hello")],
            width: MiniRecorderLayoutMetrics.liveTranscriptWidth,
            maxHeight: 700
        )
        let long = MiniRecorderLayoutMetrics.transcriptHeight(
            parts: [.speech(String(repeating: "a sentence with several words. ", count: 80))],
            width: MiniRecorderLayoutMetrics.liveTranscriptWidth,
            maxHeight: 700
        )
        #expect(short == MiniRecorderLayoutMetrics.liveTranscriptHeight)
        #expect(long > short)
        #expect(long <= 700)
        #expect(MiniRecorderLayoutMetrics.notificationBottomReservedHeight(
            showsAssistant: false,
            showsRealtimeTranscript: true,
            sessionCount: 1,
            realtimeTranscriptHeight: long
        ) == long + 1 + 40)
        let stacks = try repositorySource("VoiceInk/Views/Recorder/RecorderStackView.swift")
        #expect(stacks.contains(".onReceive((baseSession?.objectWillChange ?? ObservableObjectPublisher()).receive(on: RunLoop.main))"))
        #expect(stacks.contains(".onReceive((pillSession?.objectWillChange ?? ObservableObjectPublisher()).receive(on: RunLoop.main))"))
        #expect(stacks.components(separatedBy: "let _ = layoutTick").count == 3)
        #expect(stacks.contains("RecorderPanelHeightSync("))
        let components = try repositorySource("VoiceInk/Views/Recorder/RecorderComponents.swift")
        // Screenshot color now acknowledges live recognition; preserve its
        // normal purple/pink style without requiring it before provider words.
        #expect(components.contains(".foregroundColor(dimsContextUntilSpeechArrives ? waitingContext : RecorderContextColor.screenshot.opacity(0.95))"))
        #expect(components.contains(".font(.system(size: MiniRecorderLayoutMetrics.liveTranscriptFontSize))"))
    }

    @Test @MainActor func recorderHeightDoesNotJumpAtFormerCharacterCutoff() {
        let base = String(repeating: "a sentence with several words. ", count: 100)
        let before = String(base.prefix(3_000))
        let after = before + "x"
        #expect(before.count == 3_000)
        for width: CGFloat in [688, 960] {
            for cap: CGFloat in [1_100, 1_450] {
                let speechBefore = MiniRecorderLayoutMetrics.transcriptHeight(
                    parts: [.speech(before)], width: width, maxHeight: cap
                )
                let speechAfter = MiniRecorderLayoutMetrics.transcriptHeight(
                    parts: [.speech(after)], width: width, maxHeight: cap
                )
                let typingBefore = MiniRecorderLayoutMetrics.typingHeight(
                    text: before, width: width, maxHeight: cap
                )
                let typingAfter = MiniRecorderLayoutMetrics.typingHeight(
                    text: after, width: width, maxHeight: cap
                )
                #expect(abs(speechAfter - speechBefore) < 40)
                #expect(abs(typingAfter - typingBefore) < 40)
                #expect(speechAfter <= cap)
                #expect(typingAfter <= cap)
                #expect(speechAfter < 1_450)
            }
        }
        let saturated = String(repeating: "this is a much longer dictation. ", count: 4_000)
        #expect(MiniRecorderLayoutMetrics.transcriptHeight(
            parts: [.speech(saturated)], width: 688, maxHeight: 1_450
        ) >= 1_400)
        #expect(MiniRecorderLayoutMetrics.typingHeight(
            text: saturated, width: 688, maxHeight: 1_450
        ) >= 1_400)
    }

    @Test func recorderHUDSizePersistsAndScalesTheWholeHost() throws {
        let suite = "VoiceInkHUDScaleTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RecorderHUDScaleStore(defaults: defaults)
        #expect(store.scale == 0.85)
        store.setScale(0.7)
        #expect(RecorderHUDScaleStore(defaults: defaults).scale == 0.7)
        store.setScale(0.1)
        #expect(store.scale == RecorderHUDScaleStore.minimumScale)
        store.setScale(2)
        #expect(store.scale == RecorderHUDScaleStore.maximumScale)
        store.setScale(.nan)
        #expect(store.scale == RecorderHUDScaleStore.defaultScale)

        let reserved = MiniRecorderLayoutMetrics.notificationBottomReservedHeight(
            showsAssistant: false,
            showsRealtimeTranscript: true,
            sessionCount: 2,
            realtimeTranscriptHeight: 200,
            scale: 0.5
        )
        let expectedReserved: CGFloat = (200 + 1 + 40 + 46) * 0.5
        #expect(reserved == expectedReserved)
        let mini = MiniRecorderPanel.calculateWindowMetrics(for: nil, scale: 0.5)
        let notch = NotchRecorderPanel.calculateWindowMetrics(for: nil, scale: 0.5)
        #expect(mini.width == 566 && mini.height == 215)
        #expect(notch.frame.width == 140 && notch.frame.height == 12)
        let sourceSize = ScaledRecorderHostingView.sourceSize(for: mini.size, scale: 0.5)
        #expect(sourceSize.width == 1132 && sourceSize.height == 430)
    }

    @Test @MainActor func abandonedShortcutCaptureRestoresItsPreviousBinding() {
        let action = ShortcutAction.mode(UUID())
        let originalShortcut = Shortcut.key(
            keyCode: UInt16(kVK_ANSI_R),
            modifierFlags: [.command, .shift]
        )
        ShortcutStore.restorePersistenceState(.stored(originalShortcut), for: action)
        defer { ShortcutStore.removeShortcutStorage(for: action) }

        let recorder = ShortcutRecorderModel()
        recorder.start(
            action: action,
            onCapture: { _ in },
            onStoredShortcutChanged: {}
        )

        #expect(ShortcutStore.shortcut(for: action) == nil)
        recorder.cancel()
        #expect(ShortcutStore.shortcut(for: action) == originalShortcut)
    }

    @Test @MainActor func completedShortcutCaptureCommitsOnlyTheReplacement() throws {
        let action = ShortcutAction.mode(UUID())
        let originalShortcut = Shortcut.key(
            keyCode: UInt16(kVK_F12),
            modifierFlags: [.control, .shift]
        )
        ShortcutStore.restorePersistenceState(.stored(originalShortcut), for: action)
        defer { ShortcutStore.removeShortcutStorage(for: action) }

        let replacement = try #require(
            [kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
                .map { Shortcut.key(keyCode: UInt16($0), modifierFlags: []) }
                .first { ShortcutValidator.validationError(for: $0, action: action) == nil }
        )
        let recorder = ShortcutRecorderModel()
        recorder.start(
            action: action,
            onCapture: { _ in },
            onStoredShortcutChanged: {}
        )
        recorder.finish(with: replacement)

        #expect(ShortcutStore.shortcut(for: action) == replacement)
        recorder.cancel()
        #expect(ShortcutStore.shortcut(for: action) == replacement)
    }

    @Test @MainActor func abandonedShortcutCapturePreservesUnsetState() {
        let action = ShortcutAction.mode(UUID())
        ShortcutStore.removeShortcutStorage(for: action)
        defer { ShortcutStore.removeShortcutStorage(for: action) }

        let recorder = ShortcutRecorderModel()
        recorder.start(
            action: action,
            onCapture: { _ in },
            onStoredShortcutChanged: {}
        )
        recorder.cancel()

        #expect(ShortcutStore.persistenceState(for: action) == .unset)
    }

    @Test @MainActor func abandonedShortcutCaptureDoesNotOverwriteANewerBinding() {
        let action = ShortcutAction.mode(UUID())
        let originalShortcut = Shortcut.key(keyCode: UInt16(kVK_F18), modifierFlags: [])
        let replacementShortcut = Shortcut.key(keyCode: UInt16(kVK_F19), modifierFlags: [])
        ShortcutStore.restorePersistenceState(.stored(originalShortcut), for: action)
        defer { ShortcutStore.removeShortcutStorage(for: action) }

        let recorder = ShortcutRecorderModel()
        recorder.start(
            action: action,
            onCapture: { _ in },
            onStoredShortcutChanged: {}
        )
        ShortcutStore.restorePersistenceState(.stored(replacementShortcut), for: action)
        recorder.cancel()

        #expect(ShortcutStore.shortcut(for: action) == replacementShortcut)
    }

    @Test @MainActor func shortcutCaptureDeinitRestoresItsPreviousBinding() {
        let action = ShortcutAction.mode(UUID())
        let originalShortcut = Shortcut.key(keyCode: UInt16(kVK_F17), modifierFlags: [])
        ShortcutStore.restorePersistenceState(.stored(originalShortcut), for: action)
        defer { ShortcutStore.removeShortcutStorage(for: action) }

        var recorder: ShortcutRecorderModel? = ShortcutRecorderModel()
        recorder?.start(
            action: action,
            onCapture: { _ in },
            onStoredShortcutChanged: {}
        )
        #expect(ShortcutStore.persistenceState(for: action) == .cleared)

        recorder = nil
        #expect(ShortcutStore.shortcut(for: action) == originalShortcut)
    }

    @Test func cancelShortcutBackupDistinguishesUnboundFromLegacyAbsence() throws {
        let customShortcut = Shortcut.key(
            keyCode: UInt16(kVK_ANSI_X),
            modifierFlags: [.control, .option]
        )
        let legacyEscapeShortcut = Shortcut.key(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: []
        )
        let decodedDefault = try JSONDecoder().decode(
            GeneralBackup.self,
            from: Data(#"{"cancelRecorderShortcutUsesDefault":true}"#.utf8)
        )

        #expect(
            BackupImporter.cancelRecorderShortcutPersistenceState(
                usesDefault: decodedDefault.cancelRecorderShortcutUsesDefault,
                shortcut: decodedDefault.cancelRecorderShortcut
            ) == .cleared
        )
        #expect(
            BackupImporter.cancelRecorderShortcutPersistenceState(
                usesDefault: false,
                shortcut: ShortcutBackup(customShortcut)
            ) == .stored(customShortcut)
        )
        #expect(
            BackupImporter.cancelRecorderShortcutPersistenceState(
                usesDefault: false,
                shortcut: ShortcutBackup(legacyEscapeShortcut)
            ) == .cleared
        )
        #expect(
            BackupImporter.cancelRecorderShortcutPersistenceState(
                usesDefault: nil,
                shortcut: nil
            ) == nil
        )
    }

    @Test func bareEscapeNeverBecomesARecorderPanelShortcut() {
        let bareEscape = Shortcut.key(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: []
        )

        let unboundShortcuts = RecorderPanelShortcutPolicy.shortcuts(
            explicitCancelShortcut: nil,
            canUseModeShortcuts: false
        )
        #expect(unboundShortcuts.isEmpty)

        let legacyEscapeShortcuts = RecorderPanelShortcutPolicy.shortcuts(
            explicitCancelShortcut: bareEscape,
            canUseModeShortcuts: true
        )
        #expect(legacyEscapeShortcuts[.cancelRecorder] == nil)
        #expect(!legacyEscapeShortcuts.values.contains { $0.isUnmodifiedEscape })
        #expect(legacyEscapeShortcuts.count == 10)
    }

    @Test func explicitNonEscapeCancelShortcutRemainsAvailable() {
        let customShortcut = Shortcut.key(
            keyCode: UInt16(kVK_ANSI_X),
            modifierFlags: [.control, .option]
        )
        let shortcuts = RecorderPanelShortcutPolicy.shortcuts(
            explicitCancelShortcut: customShortcut,
            canUseModeShortcuts: false
        )

        #expect(shortcuts == [.cancelRecorder: customShortcut])
    }

    @Test func legacyStoredEscapeCancelBindingIsRuntimeUnbound() {
        let action = ShortcutAction.cancelRecorder
        let originalState = ShortcutStore.persistenceState(for: action)
        let legacyEscape = Shortcut.key(
            keyCode: UInt16(kVK_Escape),
            modifierFlags: []
        )
        defer {
            ShortcutStore.restorePersistenceState(originalState, for: action)
        }

        ShortcutStore.restorePersistenceState(.stored(legacyEscape), for: action)

        #expect(ShortcutStore.rawShortcut(for: action) == legacyEscape)
        #expect(ShortcutStore.shortcut(for: action) == nil)
    }

    @Test func recorderWindowsReuseStableDisplaySetAndRebuildOnChange() {
        let displays = [1, 2, 3].map {
            RecorderDisplayReusePolicy.ScreenIdentity(value: "display:\($0)")
        }
        #expect(RecorderDisplayReusePolicy.shouldReuse(
            existingDisplayIDs: displays,
            currentDisplayIDs: displays
        ))
        #expect(!RecorderDisplayReusePolicy.shouldReuse(
            existingDisplayIDs: [],
            currentDisplayIDs: displays
        ))
        #expect(!RecorderDisplayReusePolicy.shouldReuse(
            existingDisplayIDs: displays,
            currentDisplayIDs: [displays[0], displays[2]]
        ))
        #expect(!RecorderDisplayReusePolicy.shouldReuse(
            existingDisplayIDs: displays,
            currentDisplayIDs: [displays[1], displays[0], displays[2]]
        ))
        #expect(RecorderDisplayReusePolicy.windowSetPlan(
            existingDisplayIDs: displays,
            currentDisplayIDs: []
        ) == .keepExisting)
        #expect(RecorderDisplayReusePolicy.windowSetPlan(
            existingDisplayIDs: displays,
            currentDisplayIDs: displays
        ) == .reuse)
        #expect(RecorderDisplayReusePolicy.windowSetPlan(
            existingDisplayIDs: displays,
            currentDisplayIDs: [displays[0], displays[2]]
        ) == .rebuild)

        let missingNumberFallback = RecorderDisplayReusePolicy.screenIdentity(
            displayID: nil,
            fallbackIndex: 1,
            frame: NSRect(x: 1_440, y: 0, width: 1_920, height: 1_080),
            backingScaleFactor: 2
        )
        #expect(missingNumberFallback.value.hasPrefix("fallback:1:"))
        #expect(missingNumberFallback != displays[1])
    }

    @Test func recorderPanelShowFailsClosedWhenNoDisplaysMaterialize() {
        #expect(!RecorderPanelPresentationPolicy.isComplete(
            expectedScreenCount: 0,
            materializedPanelCount: 0,
            visibleOnScreenPanelCount: 0
        ))
        #expect(!RecorderPanelPresentationPolicy.isComplete(
            expectedScreenCount: 2,
            materializedPanelCount: 0,
            visibleOnScreenPanelCount: 0
        ))
    }

    @Test func recorderHUDRecoversHiddenApplicationWithoutActivation() throws {
        #expect(RecorderPanelApplicationVisibilityPolicy.shouldRecoverHiddenApplication(
            applicationIsHidden: true
        ))
        #expect(!RecorderPanelApplicationVisibilityPolicy.shouldRecoverHiddenApplication(
            applicationIsHidden: false
        ))

        let panelSource = try repositorySource(
            "VoiceInk/Views/Recorder/MiniWindowManager.swift"
        )
        let helperStart = try #require(panelSource.range(
            of: "    static func prepareForHUDPresentation() -> Bool {"
        ))
        let helperEnd = try #require(panelSource.range(
            of: "\n}\n\nstruct RecorderPanelPresentationReport",
            range: helperStart.upperBound..<panelSource.endIndex
        ))
        let helper = panelSource[helperStart.lowerBound..<helperEnd.lowerBound]
        let mask = try #require(helper.range(
            of: "maskedWindows.forEach { $0.window.alphaValue = 0 }"
        ))
        let unhide = try #require(helper.range(
            of: "NSApp.unhideWithoutActivation()",
            range: mask.upperBound..<helper.endIndex
        ))
        let orderOut = try #require(helper.range(
            of: "maskedWindows.forEach { $0.window.orderOut(nil) }",
            range: unhide.upperBound..<helper.endIndex
        ))
        let restoreAlpha = try #require(helper.range(
            of: "maskedWindows.forEach { $0.window.alphaValue = $0.originalAlpha }",
            range: orderOut.upperBound..<helper.endIndex
        ))
        #expect(mask.lowerBound < unhide.lowerBound)
        #expect(unhide.lowerBound < orderOut.lowerBound)
        #expect(orderOut.lowerBound < restoreAlpha.lowerBound)
        #expect(helper.contains("!NotificationManager.shared.isNotificationWindow(window)"))
        #expect(!helper.contains("activate("))
        #expect(!helper.contains("makeKey"))
        #expect(!helper.contains("orderFrontRegardless"))

        let managerSource = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        let showStart = try #require(managerSource.range(
            of: "    private func showRecorderPanel("
        ))
        let firstReport = try #require(managerSource.range(
            of: "        let firstReport: RecorderPanelPresentationReport",
            range: showStart.upperBound..<managerSource.endIndex
        ))
        let preparation = try #require(managerSource.range(
            of: "RecorderPanelApplicationVisibility.prepareForHUDPresentation()",
            range: showStart.upperBound..<firstReport.lowerBound
        ))
        #expect(preparation.lowerBound < firstReport.lowerBound)
    }

    @Test func recorderPanelVisibilityClaimRequiresEveryMirroredWindowOnScreen() {
        #expect(!RecorderPanelPresentationPolicy.isComplete(
            expectedScreenCount: 2,
            materializedPanelCount: 2,
            visibleOnScreenPanelCount: 1
        ))
        #expect(RecorderPanelPresentationPolicy.isComplete(
            expectedScreenCount: 2,
            materializedPanelCount: 2,
            visibleOnScreenPanelCount: 2
        ))

        let partial = RecorderPanelPresentationReport(
            expectedScreenCount: 2,
            materializedPanelCount: 2,
            visibleOnScreenPanelCount: 1
        )
        #expect(partial.hasVisiblePanel)
        #expect(!partial.isComplete)

        #expect(RecorderPanelPresentationIssueLevel.none.shouldReport(.incomplete))
        #expect(RecorderPanelPresentationIssueLevel.incomplete.shouldReport(.failure))
        #expect(!RecorderPanelPresentationIssueLevel.failure.shouldReport(.incomplete))
        #expect(!RecorderPanelPresentationIssueLevel.failure.shouldReport(.failure))
    }

    @Test func recorderDisplayEventsRemirrorOnlyWhileLogicallyVisible() throws {
        #expect(RecorderPanelPresentationPolicy.shouldRemirror(isLogicallyVisible: true))
        #expect(!RecorderPanelPresentationPolicy.shouldRemirror(isLogicallyVisible: false))

        let source = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        #expect(source.contains("NSApplication.didChangeScreenParametersNotification"))
        #expect(source.contains("NSWorkspace.didWakeNotification"))
        #expect(source.contains("NSWorkspace.screensDidWakeNotification"))
        #expect(source.contains("NSWorkspace.sessionDidBecomeActiveNotification"))
        #expect(!source.contains("NSWorkspace.activeSpaceDidChangeNotification"))
        #expect(source.contains("queue: .main"))
        #expect(source.contains("Task { @MainActor in"))

        let handlerStart = try #require(source.range(
            of: "    private func handleRecorderDisplayEnvironmentChange"
        ))
        let handlerEnd = try #require(source.range(
            of: "    @objc public func handleToggleRecorderPanelNotification",
            range: handlerStart.upperBound..<source.endIndex
        ))
        let handler = source[handlerStart.lowerBound..<handlerEnd.lowerBound]
        #expect(handler.contains("isLogicallyVisible: isRecorderPanelVisible"))
        #expect(handler.contains("showRecorderPanel(reason: notification.name.rawValue)"))
    }

    @Test func openAILiveTranscribeUsesAccuracyContextAndStructuredHints() throws {
        let realtimeURL = OpenAITranscriptionConfiguration.realtimeWebSocketURL
        let queryItems = URLComponents(url: realtimeURL, resolvingAgainstBaseURL: false)?.queryItems
        #expect(queryItems == [URLQueryItem(name: "intent", value: "transcription")])
        #expect(realtimeURL.absoluteString.contains("gpt-live-transcribe") == false)

        let update = OpenAITranscriptionConfiguration.realtimeSessionUpdate(
            language: "en",
            prompt: "Technical dictation about macOS applications.",
            customVocabulary: ["VoiceInk", "VoiceInk++", "Codex", "codex", "bad<term>", "line\nbreak"]
        )
        let session = try #require(update["session"] as? [String: Any])
        #expect(session["type"] as? String == "transcription")
        let audio = try #require(session["audio"] as? [String: Any])
        let input = try #require(audio["input"] as? [String: Any])
        let format = try #require(input["format"] as? [String: Any])
        let transcription = try #require(input["transcription"] as? [String: Any])

        #expect(format["type"] as? String == "audio/pcm")
        #expect(format["rate"] as? Int == 24_000)
        #expect(input["turn_detection"] is NSNull)
        #expect(transcription["model"] as? String == "gpt-live-transcribe")
        #expect(transcription["delay"] as? String == "xhigh")
        #expect(transcription["prompt"] as? String == "Technical dictation about macOS applications.")
        #expect(transcription["languages"] as? [String] == ["en"])
        #expect(transcription["keywords"] as? [String] == ["VoiceInk", "VoiceInk++", "Codex"])

        let fields = OpenAITranscriptionConfiguration.completedAudioFields(
            language: "en",
            prompt: "Technical dictation about macOS applications.",
            customVocabulary: ["VoiceInk", "VoiceInk++", "Codex"]
        )
        #expect(fields.contains { $0.name == "model" && $0.value == "gpt-transcribe" })
        #expect(fields.contains { $0.name == "languages[]" && $0.value == "en" })
        #expect(fields.filter { $0.name == "keywords[]" }.map(\.value) == ["VoiceInk", "VoiceInk++", "Codex"])
        #expect(!fields.contains { $0.name == "language" })
    }

    @Test func openAIRealtimeResamplingIsStableAcrossAudioChunks() {
        let samples = (0..<320).map { index in
            Int16(clamping: (index * 173) - 20_000)
        }
        var source = Data()
        for sample in samples {
            var littleEndian = sample.littleEndian
            withUnsafeBytes(of: &littleEndian) { source.append(contentsOf: $0) }
        }

        var singlePass = OpenAIRealtimePCMResampler()
        var expected = singlePass.convert(source)
        expected.append(singlePass.flush())

        var chunked = OpenAIRealtimePCMResampler()
        var actual = Data()
        for range in [0..<137, 137..<401, 401..<source.count] {
            actual.append(chunked.convert(source.subdata(in: range)))
        }
        actual.append(chunked.flush())

        #expect(actual == expected)
        #expect(actual.count == 480 * MemoryLayout<Int16>.size)
    }

    @Test func openAIEmptyCompletionPreservesOnlyItsSameItemDelta() {
        var accumulator = OpenAITranscriptAccumulator()
        #expect(accumulator.append(delta: "recover ", itemID: "item-a") == "recover ")
        #expect(accumulator.append(delta: "this", itemID: "item-a") == "recover this")
        #expect(accumulator.append(delta: "other text", itemID: "item-b") == "other text")

        let recovered = accumulator.complete(
            itemID: "item-a",
            completedTranscript: ""
        )
        #expect(recovered.text == "recover this")
        #expect(recovered.source == .sameItemDelta)
        #expect(recovered.privacySafeLogMetadata == "source=sameItemDelta chars=12")
        #expect(!recovered.privacySafeLogMetadata.contains("recover this"))

        let other = accumulator.complete(
            itemID: "item-b",
            completedTranscript: "   \n"
        )
        #expect(other.text == "other text")
        #expect(other.source == .sameItemDelta)
    }

    @Test func openAINonemptyCompletionRemainsAuthoritativeAndItemsNeverMix() {
        var accumulator = OpenAITranscriptAccumulator()
        _ = accumulator.append(delta: "draft-a", itemID: "item-a")
        _ = accumulator.append(delta: "draft-b", itemID: "item-b")

        let first = accumulator.complete(
            itemID: "item-a",
            completedTranscript: "final-a"
        )
        #expect(first == .init(text: "final-a", source: .completed))

        let missing = accumulator.complete(
            itemID: "item-c",
            completedTranscript: nil
        )
        #expect(missing == .init(text: "", source: .empty))

        let second = accumulator.complete(
            itemID: "item-b",
            completedTranscript: nil
        )
        #expect(second == .init(text: "draft-b", source: .sameItemDelta))
    }

    @Test func recorderPanelLifecycleKeepsStartReservationsVisible() {
        #expect(RecorderPanelLifecyclePolicy.shouldKeepVisible(
            sessionCount: 0,
            hasPendingStart: true,
            hasCaptureOwner: false,
            assistantVisible: false
        ))
        #expect(RecorderPanelLifecyclePolicy.shouldKeepVisible(
            sessionCount: 0,
            hasPendingStart: false,
            hasCaptureOwner: true,
            assistantVisible: false
        ))
        #expect(!RecorderPanelLifecyclePolicy.shouldKeepVisible(
            sessionCount: 0,
            hasPendingStart: false,
            hasCaptureOwner: false,
            assistantVisible: false
        ))
        #expect(RecorderPanelLifecyclePolicy.idleToggleAction(
            sessionCount: 0,
            hasPendingStart: true,
            hasCaptureOwner: false
        ) == .preservePendingStart)
        #expect(RecorderPanelLifecyclePolicy.idleToggleAction(
            sessionCount: 1,
            hasPendingStart: false,
            hasCaptureOwner: false
        ) == .startRecording)
        #expect(RecorderPanelLifecyclePolicy.idleToggleAction(
            sessionCount: 0,
            hasPendingStart: false,
            hasCaptureOwner: false
        ) == .dismiss)

        #expect(RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort(
            startTokenIsCurrent: true,
            sessionStillOwnsMic: true,
            panelIsVisible: false,
            canceled: false
        ))
        #expect(!RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort(
            startTokenIsCurrent: false,
            sessionStillOwnsMic: false,
            panelIsVisible: true,
            canceled: false
        ))
        #expect(!RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort(
            startTokenIsCurrent: true,
            sessionStillOwnsMic: true,
            panelIsVisible: false,
            canceled: true
        ))
    }

    @Test func recorderPanelWiresLiveReservationAndCaptureOwnershipIntoVisibility() throws {
        let managerSource = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        let dismissStart = try #require(managerSource.range(
            of: "    func dismissRecorderPanel() async {"
        ))
        let dismissEnd = try #require(managerSource.range(
            of: "    // Force-hide the panel regardless of in-flight sessions.",
            range: dismissStart.upperBound..<managerSource.endIndex
        ))
        let dismissBody = managerSource[
            dismissStart.lowerBound..<dismissEnd.lowerBound
        ]
        #expect(dismissBody.contains(
            "let hasPendingStart = engine.hasPendingRecordingStart"
        ))
        #expect(dismissBody.contains(
            "let hasCaptureOwner = engine.hasActiveCaptureOwner"
        ))
        #expect(dismissBody.contains("hasPendingStart: hasPendingStart"))
        #expect(dismissBody.contains("hasCaptureOwner: hasCaptureOwner"))

        let engineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
        )
        let lifecycleStart = try #require(engineSource.range(
            of: "    var hasPendingRecordingStart: Bool {"
        ))
        let lifecycleEnd = try #require(engineSource.range(
            of: "    let recorder = Recorder()",
            range: lifecycleStart.upperBound..<engineSource.endIndex
        ))
        let lifecycleBody = engineSource[
            lifecycleStart.lowerBound..<lifecycleEnd.lowerBound
        ]
        #expect(lifecycleBody.contains("recordingStartReservation.pendingID != nil"))
        #expect(lifecycleBody.contains("activeRecordingDeliveryBarrier.isDeliveryBlocked"))
    }

    @Test func recorderPanelVisibilityIsPublishedOnlyAfterVerifiedPresentation() throws {
        let source = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        #expect(source.contains(
            "@Published private(set) var isRecorderPanelVisible = false"
        ))

        let toggleStart = try #require(source.range(
            of: "    func toggleRecorderPanel("
        ))
        let toggleEnd = try #require(source.range(
            of: "    /// Genuine Primary double-click:",
            range: toggleStart.upperBound..<source.endIndex
        ))
        let toggleBody = source[toggleStart.lowerBound..<toggleEnd.lowerBound]
        let presentationGuard = try #require(toggleBody.range(
            of: "guard showRecorderPanel("
        ))
        let visibleClaim = try #require(toggleBody.range(
            of: "isRecorderPanelVisible = true",
            range: presentationGuard.upperBound..<toggleBody.endIndex
        ))
        let presentationGuardBody = toggleBody[
            presentationGuard.lowerBound..<visibleClaim.lowerBound
        ]
        #expect(presentationGuardBody.contains("reason: \"recording start\""))
        #expect(presentationGuardBody.contains("rearmFailureNotification: true"))
        // Presentation now resolves a reservation even when the caller did not
        // supply one. Failure must release that exact resolved token, not only
        // the optional incoming token, and success must forward the same value.
        #expect(toggleBody.contains("guard let id = reservedStartRequestID ?? engine.reserveRecordingStart()"))
        #expect(toggleBody.contains("startRequestID = id"))
        #expect(presentationGuardBody.contains(
            "if let startRequestID { engine.cancelRecordingStartReservation(startRequestID) }"
        ))
        #expect(toggleBody[visibleClaim.upperBound...].contains("reservedStartRequestID: startRequestID"))
        #expect(presentationGuardBody.contains("return"))
        #expect(presentationGuard.lowerBound < visibleClaim.lowerBound)

        let showStart = try #require(source.range(
            of: "    private func showRecorderPanel("
        ))
        let showEnd = try #require(source.range(
            of: "    private func recordSuccessfulPresentation(",
            range: showStart.upperBound..<source.endIndex
        ))
        let showBody = source[showStart.lowerBound..<showEnd.lowerBound]
        let partialBranch = try #require(showBody.range(
            of: "if retryReport.hasVisiblePanel"
        ))
        let totalFailure = try #require(showBody.range(
            of: "vippLog.fault(\"recorder HUD: presentation failed",
            range: partialBranch.upperBound..<showBody.endIndex
        ))
        let partialBody = showBody[partialBranch.lowerBound..<totalFailure.lowerBound]
        #expect(partialBody.contains("reportIncompleteRecorderPresentationIfNeeded()"))
        #expect(partialBody.contains("return true"))
    }

    @Test func recorderPanelStyleRebuildCannotResurrectAfterDismiss() throws {
        let source = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        let rebuildStart = try #require(source.range(
            of: "    private func rebuildVisiblePanel(previousStyle: RecorderPanelStyle) -> Bool {"
        ))
        let rebuildEnd = try #require(source.range(
            of: "    // MARK: - Recorder Panel Management",
            range: rebuildStart.upperBound..<source.endIndex
        ))
        let rebuildBody = source[rebuildStart.lowerBound..<rebuildEnd.lowerBound]

        #expect(rebuildBody.contains("let shouldRemainVisible = isRecorderPanelVisible"))
        #expect(rebuildBody.contains("guard shouldRemainVisible else"))
        let replacement = try #require(rebuildBody.range(
            of: "if showRecorderPanel(reason: \"recorder style changed\")"
        ))
        let oldStyleDestruction = try #require(rebuildBody.range(
            of: "destroyWindowManager(for: previousStyle)",
            range: replacement.upperBound..<rebuildBody.endIndex
        ))
        let failedReplacementCleanup = try #require(rebuildBody.range(
            of: "destroyWindowManager(for: recorderPanelStyle)",
            range: oldStyleDestruction.upperBound..<rebuildBody.endIndex
        ))
        #expect(replacement.lowerBound < oldStyleDestruction.lowerBound)
        #expect(oldStyleDestruction.lowerBound < failedReplacementCleanup.lowerBound)
        #expect(!rebuildBody.contains("Task.sleep"))
        #expect(!rebuildBody.contains("Task {"))

        #expect(source.contains("if !rebuildVisiblePanel(previousStyle: oldValue)"))
        #expect(source.contains("recorderPanelStyle = oldValue"))
    }

    @Test func launchResetCompletesBeforeAnyShortcutStartsRecording() throws {
        let source = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        let toggleStart = try #require(source.range(
            of: "    func toggleRecorderPanel("
        ))
        let toggleEnd = try #require(source.range(
            of: "        vippLog.notice(\"toggleRecorderPanel: enter",
            range: toggleStart.upperBound..<source.endIndex
        ))
        let prefix = source[toggleStart.lowerBound..<toggleEnd.lowerBound]
        let reset = try #require(prefix.range(of: "await resetOnLaunch()"))
        let engine = try #require(prefix.range(
            of: "guard let engine = engine else { return }",
            range: reset.upperBound..<prefix.endIndex
        ))
        #expect(reset.lowerBound < engine.lowerBound)
        #expect(source.contains("case .running:"))
        #expect(source.contains("launchResetWaiters.append(continuation)"))
    }

    @Test func missingAudioDeviceRequestsExplicitStopInsteadOfToggle() throws {
        let source = try repositorySource(
            "VoiceInk/Services/AudioDeviceManager.swift"
        )
        let failureStart = try #require(source.range(
            of: "self.logger.error(\"No audio input devices available!\")"
        ))
        let failureEnd = try #require(source.range(
            of: "                    }\n                }\n                return",
            range: failureStart.upperBound..<source.endIndex
        ))
        let failureBody = source[failureStart.lowerBound..<failureEnd.lowerBound]
        #expect(failureBody.contains("name: .stopRecorderForAudioDeviceLoss"))
        #expect(!failureBody.contains("name: .toggleRecorderPanel"))

        let managerSource = try repositorySource(
            "VoiceInk/Transcription/Engine/RecorderUIManager.swift"
        )
        let handlerStart = try #require(managerSource.range(
            of: "    @objc public func handleStopRecorderForAudioDeviceLossNotification()"
        ))
        let handler = managerSource[handlerStart.lowerBound..<managerSource.endIndex]
        #expect(handler.contains("case .recording, .paused:"))
        #expect(handler.contains("stopPasteDestination: .primaryCurrentInput"))
        #expect(handler.contains("case .idle, .transcribing, .enhancing, .busy:"))
    }

    @Test func notificationPositioningFailsSafelyWhenAppKitReportsNoScreens() throws {
        let source = try repositorySource(
            "VoiceInk/Notifications/NotificationManager.swift"
        )
        #expect(source.contains("panel.orderFrontRegardless()"))
        #expect(!source.contains("panel.makeKeyAndOrderFront"))

        let positioningStart = try #require(source.range(
            of: "    private func positionWindow(_ window: NSWindow, on screen: NSScreen? = nil) -> Bool {"
        ))
        let positioning = source[positioningStart.lowerBound..<source.endIndex]
        #expect(positioning.contains("?? NSScreen.screens.first else"))
        #expect(positioning.contains("return false"))
        #expect(!positioning.contains("NSScreen.screens[0]"))
        #expect(source.contains("guard positionWindow(panel) else { return }"))
    }

    @Test func openAIProviderRegistersLiveTranscribeAsStreamingOnly() {
        let provider = OpenAIProvider()
        #expect(provider.providerKey == "OpenAI")
        #expect(provider.isStreamingOnly)
        #expect(provider.models.count == 1)
        #expect(provider.models.first?.name == "gpt-live-transcribe")
        #expect(provider.models.first?.supportsStreaming == true)
        #expect(
            CloudProviderRegistry.provider(for: .openAI)?.models.contains {
                $0.name == "gpt-live-transcribe"
            } == true
        )
    }

    @Test func assemblyAIUniversal35StreamingUsesMaxAccuracyAndContext() throws {
        let url = try #require(
            AssemblyAIStreamingConnectionConfiguration.connectionURL(
                modelName: AssemblyAIStreamingConnectionConfiguration.universal35ProModelName,
                language: "en",
                prompt: "Technical software dictation.",
                customVocabulary: ["VoiceInk++", "Codex", "codex", "   "]
            )
        )
        let queryItems = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: queryItems.compactMap { item in
            item.value.map { (item.name, $0) }
        })

        #expect(query["speech_model"] == "universal-3-5-pro")
        #expect(query["mode"] == "max_accuracy")
        #expect(query["language_codes"] == #"["en"]"#)
        #expect(query["prompt"] == "Technical software dictation.")
        #expect(query["keyterms_prompt"] == #"["VoiceInk++","Codex"]"#)
        #expect(query["language_code"] == nil)
        #expect(query["format_turns"] == nil)
    }

    @Test func assemblyAIUniversal35ReplacesLegacyModelNames() {
        #expect(
            StreamingKeysMigration.assemblyAI35ModelMappings["universal-3-pro"]
                == "universal-3-5-pro"
        )
        #expect(
            StreamingKeysMigration.assemblyAI35ModelMappings["u3-rt-pro"]
                == "universal-3-5-pro"
        )

        let provider = AssemblyAIProvider()
        #expect(provider.models.contains { model in
            model.name == "universal-3-5-pro"
                && model.displayName == "Universal-3.5 Pro"
                && model.supportsStreaming
        })
        #expect(!provider.models.contains { $0.name == "universal-3-pro" })
    }

    @Test func configuredCatalogListsEveryModelFromConnectedProviders() {
        let models = CustomProviderManagementView.configuredCloudModels(
            providers: [
                AssemblyAIProvider(),
                SonioxProvider(),
                DeepgramProvider()
            ],
            configuredProviderKeys: ["AssemblyAI", "Soniox"],
            selectedModelNames: ["universal-3-5-pro"]
        )

        #expect(models.first?.name == "universal-3-5-pro")
        #expect(Set(models.map(\.name)) == [
            "universal-3-5-pro",
            "universal-streaming",
            "stt-async-v5"
        ])
        #expect(!models.contains { $0.provider == .deepgram })
    }

    @Test func primaryModifierChordSuppressesOnlyTheCompletedPress() {
        let shortcut = Shortcut.modifierOnly(
            keyCode: nil,
            modifierFlags: [.shift, .control, .option]
        )

        let partialShift = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Shift),
            modifierFlags: [.shift]
        )
        #expect(partialShift == .init(
            isDown: false,
            suppressDownstream: false,
            dispatchKeyDown: false,
            dispatchKeyUp: false
        ))

        let partialControl = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Control),
            modifierFlags: [.shift, .control]
        )
        #expect(partialControl == .init(
            isDown: false,
            suppressDownstream: false,
            dispatchKeyDown: false,
            dispatchKeyUp: false
        ))

        let completedPress = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Option),
            modifierFlags: [.shift, .control, .option]
        )
        #expect(completedPress == .init(
            isDown: true,
            suppressDownstream: true,
            dispatchKeyDown: true,
            dispatchKeyUp: false
        ))

        let completedRepeat = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: true,
            keyCode: UInt16(kVK_Option),
            modifierFlags: [.shift, .control, .option]
        )
        #expect(completedRepeat == .init(
            isDown: true,
            suppressDownstream: true,
            dispatchKeyDown: false,
            dispatchKeyUp: false
        ))

        let firstRelease = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: true,
            keyCode: UInt16(kVK_Option),
            modifierFlags: [.shift, .control]
        )
        #expect(firstRelease == .init(
            isDown: false,
            suppressDownstream: false,
            dispatchKeyDown: false,
            dispatchKeyUp: true
        ))

        let remainingRelease = ShortcutMonitor.modifierOnlySequenceTransition(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Control),
            modifierFlags: [.shift]
        )
        #expect(remainingRelease == .init(
            isDown: false,
            suppressDownstream: false,
            dispatchKeyDown: false,
            dispatchKeyUp: false
        ))
    }

    @Test func primaryModifierChordExposesOnlyForwardedPartialProgressForCapture() {
        let shortcut = Shortcut.modifierOnly(
            keyCode: nil,
            modifierFlags: [.shift, .control, .option]
        )

        #expect(ShortcutMonitor.isPartialModifierOnlySequence(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Shift),
            modifierFlags: [.shift]
        ))
        #expect(ShortcutMonitor.isPartialModifierOnlySequence(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Control),
            modifierFlags: [.shift, .control]
        ))
        #expect(!ShortcutMonitor.isPartialModifierOnlySequence(
            shortcut: shortcut,
            wasDown: false,
            keyCode: UInt16(kVK_Option),
            modifierFlags: [.shift, .control, .option]
        ))
        #expect(!ShortcutMonitor.isPartialModifierOnlySequence(
            shortcut: shortcut,
            wasDown: true,
            keyCode: UInt16(kVK_Control),
            modifierFlags: [.shift, .control]
        ))
    }

    @Test func openAINoCaretRecordingStartCaptureIsPassiveAndPinned() throws {
        let source = try repositorySource(
            "VoiceInk/Modes/FocusLockService.swift"
        )
        let start = try #require(source.range(
            of: "    private func captureAuditedOpenAIComposerAtRecordingStart("
        ))
        let end = try #require(source.range(
            of: "    func captureFocusedInput(allowApplicationFallback:",
            range: start.upperBound..<source.endIndex
        ))
        let body = String(source[start.lowerBound..<end.lowerBound])

        #expect(body.contains(
            "matchesAuditedOpenAIRetainedPreparationBuild"
        ))
        #expect(body.contains("candidates.count == 1"))
        #expect(body.contains("reason=auditedBuildMismatch"))
        #expect(body.contains("reason=frontmostMismatch"))
        #expect(body.contains("reason=initialFocusUnreadable"))
        #expect(body.contains("reason=initialFocusMismatch"))
        #expect(body.contains("reason=focusedWindowUnreadable"))
        #expect(body.contains("reason=focusedWindowFrameUnreadable"))
        #expect(body.contains("reason=candidateCount"))
        #expect(body.contains("reason=revalidationFailed"))
        #expect(body.contains("currentFocusMatches"))
        #expect(body.contains("exactStructureMatches"))
        #expect(!body.contains("AXUIElementSetAttributeValue("))
        #expect(!body.contains("kAXFocusedAttribute"))
        #expect(!body.contains(".activate("))
        #expect(!body.contains("kAXFocusedWindowAttribute as CFString"))
        #expect(!body.contains("kAXFocusedUIElementAttribute as CFString"))
    }

    @Test func primaryModifierProgressCarriesEventTimeIntoPassiveCapture() throws {
        let source = try repositorySource(
            "VoiceInk/Shortcuts/RecordingShortcutManager.swift"
        )
        #expect(source.contains(
            "onModifierOnlySequenceProgress: { [weak self] action, eventTime in"
        ))
        #expect(source.contains(
            ".stageRecordingStartInputBeforeShortcutCompletion(\n                            eventTime: eventTime"
        ))
    }

    @Test func primaryDoublePressDefersClipboardFinish() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )

        let firstDecision = coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10
        )
        #expect(firstDecision == .deferNormalStop(generation: 1))
        #expect(coordinator.hasPendingNormalStop)

        let secondDecision = coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10.3
        )
        #expect(secondDecision == .deferClipboardFinish(generation: 2))
        #expect(!coordinator.hasPendingNormalStop)
        #expect(coordinator.hasPendingClipboardFinish)
    }

    @Test func primaryIdleDoublePressCancelsOnlyThePendingStart() {
        var coordinator = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45
        )

        #expect(coordinator.registerPress(eventTime: 10) == .deferStart(
            generation: 1
        ))
        #expect(coordinator.hasPendingStart)
        #expect(coordinator.registerPress(eventTime: 10.25) == .cancelPendingStart)
        #expect(!coordinator.hasPendingStart)
        let canceledStartCommitted = coordinator.consumeDeferredStart(generation: 1)
        #expect(!canceledStartCommitted)

        // A bounce/third click in the already canceled burst cannot become a new
        // recording. Once the bounded window expires, one fresh press can start.
        #expect(coordinator.registerPress(
            eventTime: 10.4
        ) == .ignoreCompletedDoublePress)
        #expect(coordinator.registerPress(eventTime: 10.8) == .deferStart(
            generation: 2
        ))
    }

    @Test func primaryIdleSinglePressCommitsExactlyOnce() {
        var coordinator = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45
        )
        #expect(coordinator.registerPress(eventTime: 20) == .deferStart(
            generation: 1
        ))
        let firstCommitAccepted = coordinator.consumeDeferredStart(generation: 1)
        #expect(firstCommitAccepted)
        let duplicateCommitAccepted = coordinator.consumeDeferredStart(generation: 1)
        #expect(!duplicateCommitAccepted)

        var delayedMainActor = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45
        )
        #expect(delayedMainActor.registerPress(
            eventTime: 30
        ) == .deferStart(generation: 1))
        #expect(delayedMainActor.registerPress(
            eventTime: 30.6
        ) == .performOverdueStart)
    }

    @Test func pendingTranscriptionQuadrupleContinuesOnlyAfterBoundDouble() {
        var coordinator = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45,
            multiPressContinuationInterval: 0.8
        )
        #expect(coordinator.registerPress(
            eventTime: 40
        ) == .deferStart(generation: 1))
        let pendingSecond = coordinator.registerPress(eventTime: 40.2)
        #expect(pendingSecond == .cancelPendingStart)
        let didArmPending = coordinator.armPendingCompletionContinuation()
        #expect(didArmPending)
        #expect(coordinator.registerPress(
            eventTime: 40.5
        ) == .continuePendingCompletionGesture(generation: 1))
        #expect(coordinator.registerPress(
            eventTime: 40.8
        ) == .finishPendingCompletionWithoutAutoSend(generation: 1))
        #expect(coordinator.registerPress(
            eventTime: 40.9
        ) == .ignoreCompletedQuadruplePress)

        // No pending transcription means the same idle pair keeps its historical
        // meaning; click three is only a consumed bounce, never a new idle gesture.
        var ordinaryIdle = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45,
            multiPressContinuationInterval: 0.8
        )
        #expect(ordinaryIdle.registerPress(
            eventTime: 50
        ) == .deferStart(generation: 1))
        let ordinarySecond = ordinaryIdle.registerPress(eventTime: 50.2)
        #expect(ordinarySecond == .cancelPendingStart)
        // The handler deliberately does not arm this continuation when it did not
        // capture an eligible pending session at click one.
        #expect(ordinaryIdle.registerPress(
            eventTime: 50.3
        ) == .ignoreCompletedDoublePress)
    }

    @Test func genuinePrimaryTriplePressPauses() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )

        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10
        ) == .deferNormalStop(generation: 1))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10.2
        ) == .deferClipboardFinish(generation: 2))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10.4
        ) == .togglePause)

        // Click three pauses immediately, but retains one full-system continuation
        // window so click four can finish this exact session without auto-send.
        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 10.45
        ) == .finishWithoutAutoSend)
        #expect(!coordinator.hasPendingPausedResume)

        // A fifth press in the same consumed burst cannot start/resume anything.
        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 10.5
        ) == .ignoreCompletedGesture)
    }

    @Test func primaryTripleWithoutFourthRemainsPausedAndLaterPressIsFresh() {
        var coordinator = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 20
        ) == .deferNormalStop(generation: 1))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 20.2
        ) == .deferClipboardFinish(generation: 2))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 20.4
        ) == .togglePause)
        #expect(coordinator.hasPendingNoAutoSendFinish)
        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 21.21
        ) == .deferPausedResume(generation: 3))
    }

    @Test func separatePrimaryDoublePressesNeverBecomePause() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )

        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 20
        ) == .deferNormalStop(generation: 1))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 20.2
        ) == .deferClipboardFinish(generation: 2))
        let firstClipboardFinishCommitted = coordinator.consumeDeferredClipboardFinish(
            generation: 2
        )
        #expect(firstClipboardFinishCommitted)

        // The completed double-click ended its recording. A later recording gets
        // a fresh gesture and cannot inherit the prior pair as click one/two.
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 21
        ) == .deferNormalStop(generation: 3))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 21.2
        ) == .deferClipboardFinish(generation: 4))
    }

    @Test func canceledTranscriptionRecoveryPrefersFinishedTextThenHUDPartial() {
        #expect(TranscriptionCancellationRecovery.resolve([
            "  finished provider text  ",
            "older HUD partial"
        ]) == .recover("finished provider text"))
        #expect(TranscriptionCancellationRecovery.resolve([
            nil,
            "  HUD partial survives  "
        ]) == .recover("HUD partial survives"))
        #expect(TranscriptionCancellationRecovery.resolve([
            nil,
            "  \n "
        ]) == .noResult)
    }

    @Test func canceledTranscriptionStatusDistinguishesRetainedAndEmptyResults() {
        let retained = Transcription(
            text: "",
            duration: 0,
            realtimeDraftText: "  HUD draft  "
        )
        retained.markAsCanceledTranscription(
            preservingRecoveredText: "recover me"
        )
        #expect(retained.text == "recover me")
        #expect(retained.transcriptionStatus ==
            TranscriptionStatus.canceledWithResult.rawValue)
        #expect(retained.recoverableRealtimeDraftText == "HUD draft")

        let empty = Transcription(text: "", duration: 0)
        empty.markAsCanceledTranscription()
        #expect(empty.text == Transcription.canceledTranscriptionText)
        #expect(empty.transcriptionStatus == TranscriptionStatus.canceled.rawValue)
    }

    @Test func realtimeDraftProvidesHistoryRecoveryUntilFinalTextExists() {
        let draft = Transcription(
            text: "",
            duration: 4.2,
            audioFileURL: URL(fileURLWithPath: "/tmp/recoverable.wav").absoluteString,
            realtimeDraftText: "  words already visible in the HUD  ",
            preservesOriginalAudioForRecovery: true,
            transcriptionStatus: .recoverableDraft
        )

        #expect(draft.recoverableRealtimeDraftText == "words already visible in the HUD")
        #expect(draft.historyDisplayText == "words already visible in the HUD")
        #expect(draft.transcriptionStatus == TranscriptionStatus.recoverableDraft.rawValue)
        #expect(draft.audioFileURL?.hasSuffix("recoverable.wav") == true)
        #expect(draft.preservesOriginalAudioForRecovery)

        draft.text = "provider-final text"
        draft.transcriptionStatus = TranscriptionStatus.completed.rawValue
        #expect(draft.historyDisplayText == "provider-final text")
        #expect(draft.recoverableRealtimeDraftText == "words already visible in the HUD")
    }

    @Test func stoppedRecordingPersistsRealtimeDraftBeforePipelineEnqueue() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        let snapshot = try #require(source.range(
            of: "let stoppedReferences = active.liveSelectionReferencesForDelivery"
        ))
        let enqueue = try #require(source.range(
            of: "enqueueTranscription(for: active, transcription: transcription)",
            range: snapshot.upperBound..<source.endIndex
        ))
        let stopBody = source[snapshot.lowerBound..<enqueue.upperBound]

        // Keyboard prose and source context are part of the recovery draft too;
        // a speech-only snapshot would silently lose them on failure or exit.
        #expect(stopBody.contains("let stoppedTranscript = active.partialTranscript"))
        #expect(stopBody.contains("stoppedReferences, with: stoppedTranscript, includeTiming: true"))
        #expect(stopBody.contains("includeTiming: true"))

        let worker = try #require(stopBody.range(of: "let recoveryDraft = Task.detached(priority: .userInitiated)"))
        let joined = try #require(stopBody.range(of: "active.recoverablePartialTranscript = await recoveryDraft.value"))
        let saved = try #require(stopBody.range(of: "try modelContext.save()"))
        #expect(worker.lowerBound < joined.lowerBound && joined.lowerBound < saved.lowerBound)

        #expect(stopBody.contains(
            "realtimeDraftText: active.recoverablePartialTranscript"
        ))
        #expect(stopBody.contains(
            "preservesOriginalAudioForRecovery: completionDisposition == .clipboardOnly"
        ))
        #expect(stopBody.contains(".recoverableDraft"))
        #expect(stopBody.contains("try modelContext.save()"))

        let cancelSnapshot = try #require(source.range(
            of: "session.recoverablePartialTranscript = LiveSelectionReference.interleaving("
        ))
        let canceledPersistence = try #require(source.range(
            of: "await finishCanceledRecording(session)",
            range: cancelSnapshot.upperBound..<source.endIndex
        ))
        #expect(cancelSnapshot.lowerBound < canceledPersistence.lowerBound)
        #expect(source[cancelSnapshot.lowerBound..<canceledPersistence.lowerBound].contains(
            "session.liveSelectionReferencesForDelivery, with: session.partialTranscript"
        ))
        #expect(source[cancelSnapshot.lowerBound..<canceledPersistence.lowerBound].contains("includeTiming: true"))
    }

    @Test func clipboardOnlyCompletionReturnsBeforeAnyPasteTargetResolution() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
            ),
            encoding: .utf8
        )
        let clipboardBranch = try #require(source.range(
            of: "        func finishClipboardOnlyCompletion()"
        ))
        let pasteTargetResolution = try #require(source.range(
            of: "        let pasteTargetForDelivery = await resolvePasteTarget()",
            range: clipboardBranch.upperBound..<source.endIndex
        ))
        let clipboardBody = source[
            clipboardBranch.lowerBound..<pasteTargetResolution.lowerBound
        ]

        #expect(clipboardBody.contains("copyCompletedText(clipboardText)"))
        #expect(source.contains("copyCompletedText: @escaping (String) -> Bool = ClipboardManager.copyToClipboard"))
        #expect(!clipboardBody.contains("outputConfiguration()"))
        #expect(!clipboardBody.contains("acquireDeliveryLease"))
        #expect(clipboardBody.contains("paste=false autoSend=false"))
        #expect(!clipboardBody.contains("delivery.deliver"))
        #expect(!clipboardBody.contains("resolvePasteTarget"))
        #expect(clipboardBody.contains(
            "if completionDispositionNow == .clipboardOnly || pendingTypingClipboardOnly() {"
        ))
        #expect(clipboardBody.contains("finishClipboardOnlyCompletion()"))
        #expect(clipboardBody.contains("return\n        }"))

        // `.respond` enhancement begins earlier than final delivery. Clipboard-only
        // must suppress it there so the copied result remains the transcription.
        #expect(source.contains(
            "completionDispositionNow == .clipboardOnly &&\n" +
            "                    outputForThisDelivery.outputMode == .respond"
        ))
        #expect(source.contains(
            "if (hasCapturedAudio || shouldRespondInRecorder),\n" +
            "                   !textForAI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,\n" +
            "                   !skipPostProcessingNow,\n" +
            "                   !suppressesModeResponse,"
        ))
    }

    @Test func doubleClickFinishRestoresOwnedPlaybackAndUsesNoCancelPath() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shortcutSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Shortcuts/RecordingShortcutManager.swift"
            ),
            encoding: .utf8
        )
        let finishStart = try #require(shortcutSource.range(
            of: "    private func finishPrimaryRecordingToClipboard(modeId: UUID?) async {"
        ))
        // Bound this assertion to the method itself. A neighbouring shortcut
        // may legitimately use normal paste without changing clipboard finish.
        let finishEnd = try #require(shortcutSource.range(
            of: "\n    }\n",
            range: finishStart.upperBound..<shortcutSource.endIndex
        ))
        let finishBody = shortcutSource[
            finishStart.lowerBound..<finishEnd.lowerBound
        ]
        #expect(finishBody.contains("finishRecordingToClipboard(modeId)"))
        #expect(!finishBody.contains("cancelRecording"))
        #expect(!finishBody.contains("toggleRecorderPanel"))

        let engineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        let engineFinishStart = try #require(engineSource.range(
            of: "    func finishActiveRecordingToClipboard(modeId: UUID? = nil) async -> Bool {"
        ))
        let toggleStart = try #require(engineSource.range(
            of: "        return await toggleRecord(",
            range: engineFinishStart.upperBound..<engineSource.endIndex
        ))
        let engineFinishEnd = try #require(engineSource.range(
            of: "\n    }",
            range: toggleStart.upperBound..<engineSource.endIndex
        ))
        let engineFinishBody = engineSource[toggleStart.lowerBound..<engineFinishEnd.lowerBound]
        #expect(engineFinishBody.contains("stopPlaybackDisposition: .restoreOwnedPlayback"))
        #expect(!engineFinishBody.contains("stopPlaybackDisposition: .preserveCurrentPlayback"))

        let noAutoFinishStart = try #require(engineSource.range(
            of: "    func finishActiveRecordingWithoutAutoSend(modeId: UUID? = nil) async -> Bool {"
        ))
        let noAutoToggleStart = try #require(engineSource.range(
            of: "        return await toggleRecord(",
            range: noAutoFinishStart.upperBound..<engineSource.endIndex
        ))
        let noAutoFinishEnd = try #require(engineSource.range(
            of: "\n    }",
            range: noAutoToggleStart.upperBound..<engineSource.endIndex
        ))
        let noAutoFinishBody = engineSource[
            noAutoToggleStart.lowerBound..<noAutoFinishEnd.lowerBound
        ]
        #expect(noAutoFinishBody.contains(
            "stopPasteDestination: .primaryCurrentInput"
        ))
        #expect(noAutoFinishBody.contains(
            "completionDisposition: .normalDelivery"
        ))
        #expect(noAutoFinishBody.contains(
            "autoSendDisposition: .suppressOnce"
        ))
        #expect(noAutoFinishBody.contains(
            "stopPlaybackDisposition: .restoreOwnedPlayback"
        ))

        let recorderSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent("VoiceInk/Recorder.swift"),
            encoding: .utf8
        )
        let stopStart = try #require(recorderSource.range(
            of: "    func stopRecording(\n"
        ))
        let helperStart = try #require(recorderSource.range(
            of: "    private func muteSystemAudio()",
            range: stopStart.upperBound..<recorderSource.endIndex
        ))
        let stopBody = recorderSource[stopStart.lowerBound..<helperStart.lowerBound]
        let join = try #require(stopBody.range(
            of: "await pendingMediaPause?.value"
        ))
        let finish = try #require(stopBody.range(
            of: "playbackController.finishRecordingPause(",
            range: join.upperBound..<stopBody.endIndex
        ))
        let restoringNotifier = try #require(stopBody.range(of:
            "recordingActivity.finishVideoPause(for: videoPlaybackCaptureOwner, disposition: playbackDisposition)"
        ))
        #expect(restoringNotifier.lowerBound < join.lowerBound)
        #expect(join.lowerBound < finish.lowerBound)
    }

    @Test func primarySecondPressWindowCapsSlowSystemPreference() {
        #expect(
            PrimaryRecordingPressCoordinator.secondPressInterval(
                systemDoubleClickInterval: 0.8
            ) == 0.45
        )
        #expect(
            PrimaryRecordingPressCoordinator.secondPressInterval(
                systemDoubleClickInterval: 0.3
            ) == 0.3
        )
        #expect(
            PrimaryRecordingPressCoordinator.triplePressContinuationInterval(
                systemDoubleClickInterval: 0.8
            ) == 0.8
        )
    }

    @Test func thirdPrimaryPressUsesSystemIntervalWithoutDelayingNormalStop() {
        var coordinator = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )

        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10
        ) == .deferNormalStop(generation: 1))
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10.3
        ) == .deferClipboardFinish(generation: 2))
        // 0.6s after click two would have failed under the old 0.45s reuse,
        // but is one genuine Pause continuation under Ethan's 0.8s setting.
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 10.9
        ) == .togglePause)

        var slowFirstPair = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )
        #expect(slowFirstPair.registerPress(
            recordingState: .recording,
            eventTime: 20
        ) == .deferNormalStop(generation: 1))
        #expect(slowFirstPair.registerPress(
            recordingState: .recording,
            eventTime: 20.6
        ) == .performOverdueNormalStop)

        var separateGesture = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )
        #expect(separateGesture.registerPress(
            recordingState: .recording,
            eventTime: 30
        ) == .deferNormalStop(generation: 1))
        #expect(separateGesture.registerPress(
            recordingState: .recording,
            eventTime: 30.2
        ) == .deferClipboardFinish(generation: 2))
        let separateClipboardFinishCommitted = separateGesture.consumeDeferredClipboardFinish(
            generation: 2
        )
        #expect(separateClipboardFinishCommitted)
        #expect(separateGesture.registerPress(
            recordingState: .recording,
            eventTime: 31.01
        ) == .deferNormalStop(generation: 3))
    }

    @Test func errorNotificationClearsExpandedRealtimeMiniRecorder() {
        let reservedHeight = MiniRecorderLayoutMetrics.notificationBottomReservedHeight(
            showsAssistant: false,
            showsRealtimeTranscript: true,
            sessionCount: 1
        )
        let recorderTop = reservedHeight
        let origin = NotificationManager.notificationOrigin(
            screenRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            notificationSize: NSSize(width: 500, height: 44),
            bottomReservedHeight: reservedHeight
        )

        #expect(reservedHeight == 97)
        #expect(origin.y == recorderTop + 16)
    }

    @Test func errorNotificationAlsoClearsStackedMiniRecorderCards() {
        let reservedHeight = MiniRecorderLayoutMetrics.notificationBottomReservedHeight(
            showsAssistant: false,
            showsRealtimeTranscript: true,
            sessionCount: 3
        )
        #expect(reservedHeight == 189)
    }

    @MainActor @Test func clipboardOnlySelectionRendersAsRedNoPasteHUDState() throws {
        let stateProviderSource = try repositorySource(
            "VoiceInk/Views/Recorder/RecorderStateProvider.swift"
        )
        let sessionSource = try repositorySource(
            "VoiceInk/Transcription/Engine/RecordingSession.swift"
        )
        let componentsSource = try repositorySource(
            "VoiceInk/Views/Recorder/RecorderComponents.swift"
        )
        let miniSource = try repositorySource(
            "VoiceInk/Views/Recorder/MiniRecorderView.swift"
        )
        let notchSource = try repositorySource(
            "VoiceInk/Views/Recorder/NotchRecorderView.swift"
        )

        #expect(stateProviderSource.contains(
            "var completionDisposition: RecordingCompletionDisposition { get }"
        ))
        #expect(sessionSource.contains(
            "@Published var completionDisposition: RecordingCompletionDisposition = .normalDelivery"
        ))
        #expect(componentsSource.contains(
            "if completionDisposition == .clipboardOnly {"
        ))
        #expect(componentsSource.contains("ClipboardOnlyLabel()"))
        #expect(RecorderNoPasteFeedback.Reason.clipboardOnly.title == String(localized: "Won’t paste"))
        #expect(miniSource.contains(
            "completionDisposition: stateProvider.completionDisposition"
        ))
        #expect(notchSource.contains(
            "completionDisposition: stateProvider.completionDisposition"
        ))
    }

    @Test func clipboardOnlyCompletionUsesOnlyTheRecorderHUDForFeedback() throws {
        let pipelineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
        )
        let branchStart = try #require(pipelineSource.range(
            of: "func finishClipboardOnlyCompletion()"
        ))
        let branchRemainder = pipelineSource[branchStart.lowerBound...]
        let branchEnd = try #require(branchRemainder.range(
            of: "let pasteTargetForDelivery"
        ))
        let clipboardOnlyBranch = branchRemainder[..<branchEnd.lowerBound]

        #expect(clipboardOnlyBranch.contains(
            "copyCompletedText(clipboardText)"
        ))
        #expect(clipboardOnlyBranch.contains(
            "SoundManager.shared.playWontPasteSound(for: audioURL, hasCapturedAudio: hasCapturedAudio)"
        ))
        #expect(!clipboardOnlyBranch.contains(
            "NotificationManager.shared.showNotification"
        ))
        #expect(!clipboardOnlyBranch.contains("playStopSound"))
        #expect(!clipboardOnlyBranch.contains("playEscSound"))
    }

    @Test func primarySinglePressWhilePausedDefersResumeForDoubleClickDecision() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )

        let decision = coordinator.registerPress(
            recordingState: .paused,
            eventTime: 20
        )
        #expect(decision == .deferPausedResume(generation: 1))
        #expect(coordinator.hasPendingPausedResume)
        let firstConsumption = coordinator.consumeDeferredPausedResume(generation: 1)
        let duplicateConsumption = coordinator.consumeDeferredPausedResume(generation: 1)
        #expect(firstConsumption)
        #expect(!duplicateConsumption)
        #expect(!coordinator.hasPendingNormalStop)
        #expect(!coordinator.hasPendingClipboardFinish)
    }

    @Test func primaryDoublePressWhilePausedWaitsForPossibleTripleResume() {
        var coordinator = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )

        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 30
        ) == .deferPausedResume(generation: 1))
        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 30.2
        ) == .deferClipboardFinish(generation: 2))
        #expect(!coordinator.hasPendingPausedResume)
        #expect(!coordinator.hasPendingNormalStop)
        #expect(coordinator.hasPendingClipboardFinish)

        // A deliberate third press reverses the temporary Won't paste choice.
        #expect(coordinator.registerPress(
            recordingState: .paused,
            eventTime: 30.7
        ) == .togglePause)
        #expect(!coordinator.hasPendingClipboardFinish)
        let canceledClipboardFinish = coordinator.consumeDeferredClipboardFinish(generation: 2)
        #expect(!canceledClipboardFinish)
        #expect(coordinator.registerPress(
            recordingState: .recording,
            eventTime: 30.75
        ) == .ignoreCompletedGesture)

        var doubleOnly = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )
        #expect(doubleOnly.registerPress(recordingState: .paused, eventTime: 40)
            == .deferPausedResume(generation: 1))
        #expect(doubleOnly.registerPress(recordingState: .paused, eventTime: 40.2)
            == .deferClipboardFinish(generation: 2))
        let committedClipboardFinish = doubleOnly.consumeDeferredClipboardFinish(generation: 2)
        let repeatedClipboardFinish = doubleOnly.consumeDeferredClipboardFinish(generation: 2)
        #expect(committedClipboardFinish)
        #expect(!repeatedClipboardFinish)

        var overdue = PrimaryRecordingPressCoordinator(
            normalStopDecisionInterval: 0.45,
            triplePressContinuationInterval: 0.8
        )
        #expect(overdue.registerPress(recordingState: .paused, eventTime: 50)
            == .deferPausedResume(generation: 1))
        #expect(overdue.registerPress(recordingState: .paused, eventTime: 50.2)
            == .deferClipboardFinish(generation: 2))
        #expect(overdue.registerPress(recordingState: .paused, eventTime: 51.01)
            == .performOverdueClipboardFinish)
    }

    @Test func primarySinglePressCommitsExactlyOneDeferredStop() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )
        let decision = coordinator.registerPress(
            recordingState: .recording,
            eventTime: 30
        )
        let generation: Int
        switch decision {
        case .deferNormalStop(let value):
            generation = value
        default:
            Issue.record("Expected a deferred Primary normal stop")
            return
        }

        let firstConsumption = coordinator.consumeDeferredStop(
            generation: generation
        )
        let secondConsumption = coordinator.consumeDeferredStop(
            generation: generation
        )
        #expect(firstConsumption)
        #expect(!secondConsumption)
        #expect(!coordinator.hasPendingNormalStop)
    }

    @Test func alternateStopCanCancelPendingPrimaryDecision() {
        var coordinator = PrimaryRecordingPressCoordinator(
            doublePressInterval: 0.5
        )
        let decision = coordinator.registerPress(
            recordingState: .recording,
            eventTime: 40
        )
        let generation: Int
        switch decision {
        case .deferNormalStop(let value):
            generation = value
        default:
            Issue.record("Expected a deferred Primary normal stop")
            return
        }

        coordinator.cancelPendingStop()
        #expect(!coordinator.hasPendingNormalStop)
        let consumedAfterCancellation = coordinator.consumeDeferredStop(
            generation: generation
        )
        #expect(!consumedAfterCancellation)
    }

    @MainActor
    @Test func rapidSecondPrimaryToggleBypassesOnlyLegacyCooldown() {
        #expect(!RecordingShortcutModeHandler.shouldApplyShortcutPressCooldown(
            action: .primaryRecording,
            mode: .toggle
        ))
        #expect(RecordingShortcutModeHandler.shouldApplyShortcutPressCooldown(
            action: .secondaryRecording,
            mode: .toggle
        ))
        #expect(RecordingShortcutModeHandler.shouldApplyShortcutPressCooldown(
            action: .primaryRecording,
            mode: .pushToTalk
        ))
    }

    @Test func pairedRazerDPIChordsCoalesceIntoOnePrimaryActivation() {
        var coalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)

        let acceptedFirst = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 10
        )
        let coalescedSecond = coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 10.012
        )

        #expect(acceptedFirst)
        #expect(coalescedSecond)
    }

    @Test func independentPrimaryControlsAndDeliberateDoublePressRemainAccepted() {
        var coalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)

        let acceptedFirst = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 20
        )
        // F21 alone, F22 alone, Corsair F19, and an ordinary same-button double
        // all arrive as this identical chord. A human-scale second activation
        // must continue into the existing clipboard/triple-pause coordinator.
        let acceptedDeliberateSecond = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 20.2
        )

        #expect(acceptedFirst)
        #expect(acceptedDeliberateSecond)
    }

    @Test func duplicatePrimaryChordDoesNotReanchorTheSuppressionWindow() {
        var coalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)

        let acceptedFirst = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 30
        )
        let coalescedDuplicate = coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 30.08
        )
        // Relative to the rejected duplicate this is only 50 ms later. Relative
        // to the last accepted press it is 130 ms later and must be accepted.
        let acceptedAfterOriginalWindow = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 30.13
        )

        #expect(acceptedFirst)
        #expect(coalescedDuplicate)
        #expect(acceptedAfterOriginalWindow)
    }

    @Test func duplicatePrimaryChordWindowCannotConsumePauseDecisionWindow() {
        let ordinaryWindow = PrimaryRecordingPressCoordinator
            .duplicatePrimaryChordInterval(normalStopDecisionInterval: 0.45)
        let fasterSystemWindow = PrimaryRecordingPressCoordinator
            .duplicatePrimaryChordInterval(normalStopDecisionInterval: 0.18)

        #expect(ordinaryWindow == 0.09)
        #expect(ordinaryWindow < 0.45 / 3 + 0.000_001)
        #expect(fasterSystemWindow == 0.06)
        #expect(fasterSystemWindow < 0.18)
    }

    @Test func duplicatePrimaryChordFilterIgnoresOtherActionsAndResetsCleanly() {
        var coalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)

        let acceptedFirst = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 40
        )
        let ignoredSecondary = !coalescer.shouldCoalesce(
            action: .secondaryRecording,
            mode: .toggle,
            eventTime: 40.01
        )
        let ignoredPushToTalk = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .pushToTalk,
            eventTime: 40.02
        )

        coalescer.reset()
        let acceptedAfterReset = !coalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: 40.03
        )

        #expect(acceptedFirst)
        #expect(ignoredSecondary)
        #expect(ignoredPushToTalk)
        #expect(acceptedAfterReset)
    }

    @Test func duplicateChordCannotCancelStartingOrTurnOneStopIntoPause() {
        var idleCoalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)
        var idleCoordinator = PrimaryIdleStartPressCoordinator(
            startDecisionInterval: 0.45
        )
        var idleDecisions: [PrimaryIdleStartPressCoordinator.Decision] = []
        for eventTime in [50.0, 50.012] where !idleCoalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: eventTime
        ) {
            idleDecisions.append(idleCoordinator.registerPress(eventTime: eventTime))
        }
        #expect(idleDecisions == [.deferStart(generation: 1)])

        var recordingCoalescer = PrimaryShortcutDuplicateChordCoalescer(interval: 0.09)
        var recordingCoordinator = PrimaryRecordingPressCoordinator(doublePressInterval: 0.45)
        var recordingDecisions: [PrimaryRecordingPressCoordinator.Decision] = []
        for eventTime in [60.0, 60.012] where !recordingCoalescer.shouldCoalesce(
            action: .primaryRecording,
            mode: .toggle,
            eventTime: eventTime
        ) {
            recordingDecisions.append(recordingCoordinator.registerPress(
                recordingState: .recording,
                eventTime: eventTime
            ))
        }
        #expect(recordingDecisions == [.deferNormalStop(generation: 1)])
    }

    @MainActor
    @Test func duplicatePrimaryChordCannotCancelImmediateHandlerStart() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: false
        )
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            cancelRecording: {},
            primaryDoublePressInterval: 0.45,
            primaryStartDebounceInterval: 0.02,
            primaryTriplePressInterval: 0.8,
            primaryDuplicateChordInterval: 0.09
        )

        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 70,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 70.001,
            mode: .toggle
        )
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 70.012,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 70.013,
            mode: .toggle
        )
        try? await Task.sleep(nanoseconds: 40_000_000)

        #expect(state.toggleDestinations == [.primaryCurrentInput])
        #expect(state.recordingState == .starting)
        #expect(state.isRecorderVisible)

        // A later independent F19/F21/F22 chord remains a normal Primary
        // activation; only the mechanically simultaneous duplicate is filtered.
        state.recordingState = .idle
        state.isRecorderVisible = false
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 70.2,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 70.201,
            mode: .toggle
        )
        try? await Task.sleep(nanoseconds: 40_000_000)
        #expect(state.toggleDestinations == [
            .primaryCurrentInput,
            .primaryCurrentInput,
        ])
        #expect(state.recordingState == .starting)
        handler.reset()
    }

    @MainActor
    @Test func pendingPrimaryDoublePressReleasesReservationWithoutStarting() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: false
        )
        let requestID = UUID()
        var reserved: [UUID] = []
        var canceled: [UUID] = []
        var committed: [UUID] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            pendingClipboardOnlySessionID: { requestID },
            cancelRecording: {},
            reserveRecordingStart: {
                reserved.append(requestID)
                return requestID
            },
            cancelRecordingStartReservation: { id in
                canceled.append(id)
            },
            startReservedRecording: { id, _ in
                committed.append(id)
                state.toggle(destination: .primaryCurrentInput)
            },
            primaryDoublePressInterval: 0.45,
            primaryStartDebounceInterval: 0.05,
            primaryTriplePressInterval: 0.8,
            primaryDuplicateChordInterval: 0.005
        )

        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 90,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 90.001,
            mode: .toggle
        )
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 90.03,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 90.031,
            mode: .toggle
        )
        try? await Task.sleep(nanoseconds: 80_000_000)

        #expect(reserved == [requestID])
        #expect(canceled == [requestID])
        #expect(committed.isEmpty)
        #expect(state.recordingState == .idle)
        #expect(!state.isRecorderVisible)
        handler.reset()
    }

    @MainActor
    @Test(arguments: [false, true]) func transcribingPrimaryDoubleClickSelectsFirstClicksResultWithoutStarting(replaceResult: Bool) async {
        let state = PrimaryShortcutHandlerTestState(recordingState: .idle, isRecorderVisible: true)
        let session = RecordingSession(phase: .transcribing)
        let original = UUID()
        var current = original
        var selected: [UUID] = []
        var canceledReservations = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in state.toggle(destination: destination) },
            pendingClipboardOnlySessionID: { current },
            selectPendingClipboardOnlyCompletion: { id in
                selected.append(id)
                return id == current && session.selectPendingClipboardOnlyCompletion()
            },
            cancelRecording: { Issue.record("Won't paste must not cancel the provider") },
            cancelRecordingStartReservation: { _ in canceledReservations += 1 },
            primaryStartDebounceInterval: 0.05,
            primaryDuplicateChordInterval: 0.005
        )
        await handler.handleKeyDown(action: .primaryRecording, eventTime: 90, mode: .toggle)
        await handler.handleKeyUp(action: .primaryRecording, eventTime: 90.001, mode: .toggle)
        if replaceResult { current = UUID() } // If the first result finishes, the gesture must not silently select another card.
        await handler.handleKeyDown(action: .primaryRecording, eventTime: 90.03, mode: .toggle)
        await handler.handleKeyUp(action: .primaryRecording, eventTime: 90.031, mode: .toggle)
        try? await Task.sleep(nanoseconds: 80_000_000)
        #expect(selected == [original])
        #expect(session.completionDisposition == (replaceResult ? .normalDelivery : .clipboardOnly))
        #expect(canceledReservations == 1)
        #expect(state.toggleDestinations.isEmpty)
        handler.reset()
    }

    @MainActor
    @Test func transcribingPrimaryQuadruplePastesWithoutAutoSendAndConsumesFifth() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: true
        )
        let session = RecordingSession(phase: .transcribing)
        var canceledReservations = 0
        var startedRecordings = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                startedRecordings += 1
                state.toggle(destination: destination)
            },
            pendingClipboardOnlySessionID: { session.id },
            applyPendingPrimaryCompletionGesture: { id, action in
                id == session.id && session.applyPendingPrimaryCompletionGesture(action)
            },
            cancelRecording: {
                Issue.record("Pending quadruple must not cancel the provider")
            },
            cancelRecordingStartReservation: { _ in
                canceledReservations += 1
            },
            primaryDoublePressInterval: 0.05,
            primaryStartDebounceInterval: 0.05,
            primaryTriplePressInterval: 0.1,
            primaryDuplicateChordInterval: 0.005
        )

        for eventTime in [110.0, 110.02, 110.04, 110.06, 110.07] {
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: eventTime,
                mode: .toggle
            )
            await handler.handleKeyUp(
                action: .primaryRecording,
                eventTime: eventTime + 0.001,
                mode: .toggle
            )
        }

        let frozen = await session.freezeCompletionPolicy()
        #expect(frozen == RecordingCompletionPolicy(
            completionDisposition: .normalDelivery,
            autoSendDisposition: .suppressOnce
        ))
        #expect(canceledReservations == 1)
        #expect(startedRecordings == 0)
        #expect(state.recordingState == .idle)
        handler.reset()
    }

    @MainActor
    @Test func pendingTranscriptionClipboardSelectionFreezesBeforeModeEffects() {
        let session = RecordingSession(phase: .transcribing)
        #expect(session.selectPendingClipboardOnlyCompletion())
        #expect(session.completionDisposition == .clipboardOnly)
        #expect(!session.shouldCancel)
        #expect(session.freezeCompletionDisposition() == .clipboardOnly)
        #expect(!session.selectPendingClipboardOnlyCompletion())

        let completedProvider = RecordingSession(phase: .delivering)
        #expect(completedProvider.freezeCompletionDisposition() == .normalDelivery)
        #expect(!completedProvider.selectPendingClipboardOnlyCompletion())
        #expect(completedProvider.completionDisposition == .normalDelivery)

        let canceled = RecordingSession(phase: .transcribing)
        canceled.shouldCancel = true
        #expect(!canceled.selectPendingClipboardOnlyCompletion())
        #expect(!RecordingSession().selectPendingClipboardOnlyCompletion())
    }

    @MainActor
    @Test func pendingTranscriptionQuadrupleAtomicallyPastesWithoutAutoSend() async {
        let session = RecordingSession(phase: .transcribing)
        #expect(session.applyPendingPrimaryCompletionGesture(
            .begin(decisionInterval: 1)
        ))
        #expect(session.applyPendingPrimaryCompletionGesture(
            .selectClipboardOnly(continuationInterval: 1)
        ))
        #expect(session.completionDisposition == .clipboardOnly)
        #expect(session.autoSendDisposition == .configured)
        #expect(session.applyPendingPrimaryCompletionGesture(
            .continueTowardNoAutoSend(continuationInterval: 1)
        ))
        #expect(session.applyPendingPrimaryCompletionGesture(
            .deliverWithoutAutoSend
        ))

        let frozen = await session.freezeCompletionPolicy()
        #expect(frozen == RecordingCompletionPolicy(
            completionDisposition: .normalDelivery,
            autoSendDisposition: .suppressOnce
        ))
        #expect(!session.selectPendingClipboardOnlyCompletion())

        // A fresh session starts from configured auto-send; suppression is never global.
        let nextSession = RecordingSession(phase: .transcribing)
        let nextPolicy = await nextSession.freezeCompletionPolicy()
        #expect(nextPolicy == .normal)
    }

    @MainActor
    @Test func pendingTranscriptionDoubleFreezesClipboardOnlyAfterBoundedHold() async {
        let session = RecordingSession(phase: .transcribing)
        #expect(session.applyPendingPrimaryCompletionGesture(
            .begin(decisionInterval: 0.01)
        ))
        #expect(session.applyPendingPrimaryCompletionGesture(
            .selectClipboardOnly(continuationInterval: 0.01)
        ))
        let frozen = await session.freezeCompletionPolicy()
        #expect(frozen == RecordingCompletionPolicy(
            completionDisposition: .clipboardOnly,
            autoSendDisposition: .configured
        ))
    }

    @MainActor
    @Test func pendingCompletionGestureGateEndsOnTeardownOrCancel() async {
        let tornDown = RecordingSession(phase: .transcribing)
        #expect(tornDown.applyPendingPrimaryCompletionGesture(
            .begin(decisionInterval: 10)
        ))
        tornDown.clearContext()
        let tornDownPolicy = await tornDown.freezeCompletionPolicy()
        #expect(tornDownPolicy == .normal)

        let canceled = RecordingSession(phase: .transcribing)
        #expect(canceled.applyPendingPrimaryCompletionGesture(
            .begin(decisionInterval: 10)
        ))
        canceled.shouldCancel = true
        #expect(!canceled.applyPendingPrimaryCompletionGesture(
            .deliverWithoutAutoSend
        ))
        let canceledPolicy = await canceled.freezeCompletionPolicy()
        #expect(canceledPolicy == .normal)
    }

    @Test func transcriptionCompletionPolicyResolvesAfterProviderSuccessOrFailure() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"), encoding: .utf8)
        let wait = try #require(source.range(of: "text = try await session.transcribe(audioURL: audioURL)"))
        let freeze = try #require(source.range(of: "let completionPolicyNow = await completionPolicy()"))
        let formatting = try #require(source.range(of: "let formattingConfiguration = resolveFormattingConfiguration()"))
        #expect(wait.lowerBound < freeze.lowerBound)
        #expect(freeze.lowerBound < formatting.lowerBound)
        let failure = try #require(source.range(of: "let completionPolicyNow = await completionPolicy()", range: freeze.upperBound..<source.endIndex))
        let suppression = try #require(source.range(of: "shouldSuppressFailureNotification: shouldCancel()"))
        #expect(failure.lowerBound < suppression.lowerBound)
        #expect(source.contains("transcription.preservesOriginalAudioForRecovery || completionDispositionNow == .clipboardOnly"))
        #expect(source.contains("autoSendDispositionNow = completionPolicyNow.autoSendDisposition"))
        let failureSuppression = try #require(source.range(
            of: "shouldSuppressFailureNotification: shouldCancel()"
        ))
        let failureCandidates = try #require(source.range(
            of: "textCandidates:",
            range: failureSuppression.upperBound..<source.endIndex
        ))
        let failurePolicyBody = source[
            failureSuppression.lowerBound..<failureCandidates.lowerBound
        ]
        #expect(failurePolicyBody.contains(
            "completionDispositionNow == .clipboardOnly"
        ))
        #expect(!failurePolicyBody.contains("autoSendDispositionNow"))
    }

    @MainActor
    @Test(arguments: [0.0, 0.25, 0.8])
    func pendingPrimaryReservationUsesOriginalStartDeadline(reservationSeconds: Double) async throws {
        let state = PrimaryShortcutHandlerTestState(recordingState: .idle, isRecorderVisible: false)
        let requestID = UUID()
        let pressTime = ContinuousClock.now
        var clockTime = pressTime
        var observedDeadline: ContinuousClock.Instant?
        var decisionContinuation: CheckedContinuation<Void, Never>?
        var committed: [UUID] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in state.toggle(destination: destination) },
            pendingClipboardOnlySessionID: { requestID },
            cancelRecording: {},
            reserveRecordingStart: {
                // Advance the injected clock without a flaky wall-clock assertion.
                // Even work longer than the debounce must not create a new window.
                clockTime = clockTime.advanced(by: .seconds(reservationSeconds))
                return requestID
            },
            startReservedRecording: { id, _ in
                committed.append(id)
                state.toggle(destination: .primaryCurrentInput)
            },
            primaryStartDebounceInterval: 0.45,
            primaryStartDecisionClock: { clockTime },
            waitForPrimaryStartDecision: { deadline in
                observedDeadline = deadline
                await withCheckedContinuation { decisionContinuation = $0 }
            }
        )

        await handler.handleKeyDown(action: .primaryRecording, eventTime: 100, mode: .toggle)
        for _ in 0..<100 where decisionContinuation == nil { await Task.yield() }
        let continuation = try #require(decisionContinuation)

        #expect(observedDeadline == pressTime.advanced(by: .seconds(0.45)))
        #expect(committed.isEmpty)
        #expect(state.recordingState == .idle)
        #expect(!state.isRecorderVisible)

        continuation.resume()
        for _ in 0..<100 where committed.isEmpty { await Task.yield() }
        #expect(committed == [requestID])
        #expect(state.recordingState == .starting)
        handler.reset()
    }

    @MainActor
    @Test(arguments: [false, true]) func primaryStartWaitsOnlyForPendingTranscriptionDecision(hasPendingTranscription: Bool) async throws {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: hasPendingTranscription
        )
        let requestID = UUID()
        var reserved: [UUID] = []
        var committed: [UUID] = []
        var decisionContinuation: CheckedContinuation<Void, Never>?
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            pendingClipboardOnlySessionID: { hasPendingTranscription ? UUID() : nil },
            selectPendingClipboardOnlyCompletion: { _ in
                Issue.record("A single press must leave the pending transcription's delivery unchanged")
                return false
            },
            cancelRecording: {},
            reserveRecordingStart: {
                reserved.append(requestID)
                return requestID
            },
            startReservedRecording: { id, _ in
                committed.append(id)
                state.toggle(destination: .primaryCurrentInput)
            },
            primaryDoublePressInterval: 0.45,
            primaryStartDebounceInterval: 0.02,
            primaryTriplePressInterval: 0.8,
            primaryDuplicateChordInterval: 0.005,
            waitForPrimaryStartDecision: { _ in
                await withCheckedContinuation { decisionContinuation = $0 }
            }
        )

        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 100,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 100.001,
            mode: .toggle
        )
        #expect(reserved == [requestID])
        #expect(committed == (hasPendingTranscription ? [] : [requestID]))
        #expect(state.recordingState == (hasPendingTranscription ? .idle : .starting))

        if hasPendingTranscription {
            for _ in 0..<400 where decisionContinuation == nil {
                try await Task.sleep(for: .milliseconds(5))
            }
            let decision = try #require(decisionContinuation)
            decision.resume()
            for _ in 0..<400 where committed.isEmpty {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        #expect(committed == [requestID])
        #expect(state.recordingState == .starting)
        #expect(state.isRecorderVisible)
        handler.reset()
    }

    @MainActor
    @Test(arguments: [false, true])
    func idlePrimaryStartsWithoutSchedulingDecisionSleep(isRecorderVisible: Bool) async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: isRecorderVisible
        )
        let requestID = UUID()
        var reserved = false
        var committed: [UUID] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in state.toggle(destination: destination) },
            pendingClipboardOnlySessionID: { nil },
            cancelRecording: {},
            reserveRecordingStart: {
                reserved = true
                return requestID
            },
            startReservedRecording: { id, _ in
                #expect(reserved)
                committed.append(id)
                state.toggle(destination: .primaryCurrentInput)
            },
            waitForPrimaryStartDecision: { _ in
                Issue.record("No pending result means no start-decision timer, even if a stale HUD is visible")
            }
        )

        await handler.handleKeyDown(action: .primaryRecording, eventTime: 105, mode: .toggle)
        // No sleep/yield is needed: the first accepted press commits synchronously
        // after reservation, without becoming a recording-time stop click.
        #expect(committed == [requestID])
        #expect(state.recordingState == .starting)
        #expect(state.isRecorderVisible)
        handler.reset()
    }

    @MainActor
    @Test func idleSecondPressCannotBeLostWhileFirstReservationAwaits() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .idle,
            isRecorderVisible: false
        )
        let requestID = UUID()
        var reservationContinuation: CheckedContinuation<UUID?, Never>?
        var canceled: [UUID] = []
        var committed: [UUID] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            cancelRecording: {},
            reserveRecordingStart: {
                await withCheckedContinuation { continuation in
                    reservationContinuation = continuation
                }
            },
            cancelRecordingStartReservation: { id in
                canceled.append(id)
            },
            startReservedRecording: { id, _ in
                committed.append(id)
                state.toggle(destination: .primaryCurrentInput)
            },
            primaryDoublePressInterval: 0.45,
            primaryStartDebounceInterval: 0.05,
            primaryTriplePressInterval: 0.8,
            primaryDuplicateChordInterval: 0.005
        )

        let firstPress = Task { @MainActor in
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: 110,
                mode: .toggle
            )
        }
        while reservationContinuation == nil {
            await Task.yield()
        }
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 110.001,
            mode: .toggle
        )
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 110.03,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 110.031,
            mode: .toggle
        )

        reservationContinuation?.resume(returning: requestID)
        reservationContinuation = nil
        await firstPress.value
        try? await Task.sleep(nanoseconds: 80_000_000)

        #expect(canceled == [requestID])
        #expect(committed.isEmpty)
        #expect(state.recordingState == .idle)
        #expect(!state.isRecorderVisible)
        handler.reset()
    }

    @MainActor
    @Test func duplicatePrimaryChordCannotBecomeClipboardFinishInHandler() async throws {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .recording,
            isRecorderVisible: true
        )
        var finishCallCount = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            toggleRecordingPause: {
                state.pauseCallCount += 1
                state.recordingState = .paused
                return true
            },
            setActiveRecordingCompletionDisposition: { disposition in
                state.setCompletionDisposition(disposition)
            },
            finishRecordingToClipboard: { _ in
                finishCallCount += 1
                state.recordingState = .idle
                state.isRecorderVisible = false
                return true
            },
            cancelRecording: {},
            primaryDoublePressInterval: 0.45,
            primaryTriplePressInterval: 0.05,
            primaryDuplicateChordInterval: 0.09
        )

        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 80,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 80.001,
            mode: .toggle
        )
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 80.012,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 80.013,
            mode: .toggle
        )
        #expect(state.pauseCallCount == 0)
        #expect(finishCallCount == 0)
        #expect(state.toggleDestinations.isEmpty)

        // The duplicate never re-anchors the interval, so a deliberate second
        // press 200 ms after click one still reaches the accepted double-click
        // route. Its clipboard finish remains deferred for a possible third click.
        await handler.handleKeyDown(
            action: .primaryRecording,
            eventTime: 80.2,
            mode: .toggle
        )
        await handler.handleKeyUp(
            action: .primaryRecording,
            eventTime: 80.201,
            mode: .toggle
        )
        #expect(state.pauseCallCount == 0)
        #expect(finishCallCount == 0)
        #expect(state.completionDispositions == [.clipboardOnly])
        try await waitForCompletion { finishCallCount == 1 && state.recordingState == .idle }
        #expect(finishCallCount == 1)
        #expect(state.recordingState == .idle)
        handler.reset()
    }

    @MainActor
    @Test func primaryQuadrupleClickPausesThenFinishesWithoutAutoSend() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .recording,
            isRecorderVisible: true
        )
        var finishCallCount = 0
        var noAutoSendFinishCallCount = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            toggleRecordingPause: {
                state.pauseCallCount += 1
                state.recordingState = state.recordingState == .paused ? .recording : .paused
                return true
            },
            setActiveRecordingCompletionDisposition: { disposition in
                state.setCompletionDisposition(disposition)
            },
            setActiveRecordingAutoSendDisposition: { disposition in
                state.setAutoSendDisposition(disposition)
            },
            finishRecordingToClipboard: { _ in
                finishCallCount += 1
                return true
            },
            finishRecordingWithoutAutoSend: { _ in
                noAutoSendFinishCallCount += 1
                state.recordingState = .idle
                return true
            },
            cancelRecording: {},
            primaryDoublePressInterval: 0.03,
            primaryTriplePressInterval: 0.08,
            primaryDuplicateChordInterval: 0.005
        )

        for eventTime in [90.0, 90.01, 90.02] {
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: eventTime,
                mode: .toggle
            )
            await handler.handleKeyUp(
                action: .primaryRecording,
                eventTime: eventTime + 0.001,
                mode: .toggle
            )
        }

        #expect(state.pauseCallCount == 1)
        #expect(finishCallCount == 0)
        #expect(state.recordingState == .paused)
        #expect(state.completionDispositions == [.clipboardOnly, .normalDelivery])

        for eventTime in [90.03, 90.04] {
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: eventTime,
                mode: .toggle
            )
            await handler.handleKeyUp(
                action: .primaryRecording,
                eventTime: eventTime + 0.001,
                mode: .toggle
            )
        }

        #expect(state.pauseCallCount == 1)
        #expect(finishCallCount == 0)
        #expect(noAutoSendFinishCallCount == 1)
        #expect(state.recordingState == .idle)
        #expect(state.completionDispositions == [
            .clipboardOnly,
            .normalDelivery,
            .normalDelivery,
        ])
        #expect(state.autoSendDispositions == [
            .configured,
            .configured,
            .configured,
            .suppressOnce,
        ])
        handler.reset()
    }

    @MainActor
    @Test func pausedPrimaryDoubleClickSelectsWontPasteWithoutResuming() async throws {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .paused,
            isRecorderVisible: true
        )
        var finishCallCount = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            toggleRecordingPause: {
                state.pauseCallCount += 1
                state.recordingState = .recording
                return true
            },
            setActiveRecordingCompletionDisposition: { disposition in
                state.setCompletionDisposition(disposition)
            },
            finishRecordingToClipboard: { _ in
                finishCallCount += 1
                return true
            },
            cancelRecording: {},
            primaryDoublePressInterval: 0.05,
            primaryTriplePressInterval: 0.1,
            primaryDuplicateChordInterval: 0.005
        )

        for eventTime in [100.0, 100.02] {
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: eventTime,
                mode: .toggle
            )
            await handler.handleKeyUp(
                action: .primaryRecording,
                eventTime: eventTime + 0.001,
                mode: .toggle
            )
        }

        #expect(finishCallCount == 0)
        #expect(state.pauseCallCount == 0)
        #expect(state.toggleDestinations.isEmpty)
        #expect(state.completionDispositions == [.clipboardOnly])
        try await waitForCompletion { finishCallCount == 1 }
        #expect(finishCallCount == 1)
        handler.reset()
    }

    @MainActor
    @Test func pausedPrimaryTripleClickResumesWithoutFinishingOrPasting() async {
        let state = PrimaryShortcutHandlerTestState(
            recordingState: .paused,
            isRecorderVisible: true
        )
        var finishCallCount = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true },
            isRecorderVisible: { state.isRecorderVisible },
            recordingState: { state.recordingState },
            toggleRecorderPanel: { _, destination in
                state.toggle(destination: destination)
            },
            toggleRecordingPause: {
                state.pauseCallCount += 1
                state.recordingState = .recording
                return true
            },
            setActiveRecordingCompletionDisposition: { disposition in
                state.setCompletionDisposition(disposition)
            },
            finishRecordingToClipboard: { _ in
                finishCallCount += 1
                return true
            },
            cancelRecording: {},
            primaryDoublePressInterval: 0.05,
            primaryTriplePressInterval: 0.1,
            primaryDuplicateChordInterval: 0.005
        )

        for eventTime in [110.0, 110.02, 110.06] {
            await handler.handleKeyDown(
                action: .primaryRecording,
                eventTime: eventTime,
                mode: .toggle
            )
            await handler.handleKeyUp(
                action: .primaryRecording,
                eventTime: eventTime + 0.001,
                mode: .toggle
            )
        }

        #expect(state.recordingState == .recording)
        #expect(state.pauseCallCount == 1)
        #expect(finishCallCount == 0)
        #expect(state.toggleDestinations.isEmpty)
        #expect(state.completionDispositions == [.clipboardOnly, .normalDelivery])
        try? await Task.sleep(nanoseconds: 130_000_000)
        #expect(finishCallCount == 0)
        handler.reset()
    }

    @Test func pausedCoreAudioRejectsEveryInputBuffer() {
        #expect(CoreAudioRecorder.shouldProcessInputBuffer(
            isRecording: true,
            isPaused: false
        ))
        #expect(!CoreAudioRecorder.shouldProcessInputBuffer(
            isRecording: true,
            isPaused: true
        ))
        #expect(!CoreAudioRecorder.shouldProcessInputBuffer(
            isRecording: false,
            isPaused: false
        ))
    }

    @Test func audioRouteRoundTripInvalidatesIdenticalPreparedFormat() {
        var streamFormat = AudioStreamBasicDescription()
        streamFormat.mSampleRate = 48_000
        let format = PreparedAudioInputFormat(
            streamFormat: streamFormat,
            nominalSampleRate: 48_000
        )
        #expect(PreparedAudioInputFormat.canReuse(
            prepared: format, current: format, preparedGeneration: 3, currentGeneration: 3
        ))
        // Output left and returned; the input ID/rate comparison alone still matches.
        #expect(!PreparedAudioInputFormat.canReuse(
            prepared: format, current: format, preparedGeneration: 3, currentGeneration: 5
        ))
        // A change that arrives during setup must survive that setup's completion.
        #expect(!PreparedAudioInputFormat.canReuse(
            prepared: format, current: format, preparedGeneration: 5, currentGeneration: 6
        ))
    }

    @Test func captureConfirmationRequiresPCMNotAUHALStartSuccess() {
        let confirmation = AudioCaptureStartConfirmation()
        #expect(!confirmation.waitForAudio(timeout: .now()))
        confirmation.noteAudio(frameCount: 0)
        #expect(!confirmation.waitForAudio(timeout: .now()))
        // Silent PCM still counts: there is deliberately no speech/volume threshold.
        confirmation.noteAudio(frameCount: 160)
        #expect(confirmation.waitForAudio(timeout: .now()))
    }

    @Test func captureConfirmationDoesNotReusePreviousRecordingSignal() {
        let confirmation = AudioCaptureStartConfirmation()
        confirmation.noteAudio(frameCount: 160)
        confirmation.noteAudio(frameCount: 160)
        confirmation.reset()
        #expect(!confirmation.waitForAudio(timeout: .now()))
        confirmation.noteAudio(frameCount: 160)
        #expect(confirmation.waitForAudio(timeout: .now()))
        confirmation.reset()
        #expect(!confirmation.waitForAudio(timeout: .now()))
    }

    @Test func captureConfirmationWakesOnFirstAudioCallback() {
        let confirmation = AudioCaptureStartConfirmation()
        DispatchQueue.global().async { confirmation.noteAudio(frameCount: 160) }
        #expect(confirmation.waitForAudio(timeout: .now() + 1))
    }

    @Test func audioRouteObserverCoversDefaultsAndBalancesExactListener() throws {
        #expect(Set(AudioHardwareRouteObserver.selectors) == Set([
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice,
            kAudioHardwarePropertyDevices
        ]))
        let source = try repositorySource("VoiceInk/Services/AudioDeviceConfiguration.swift")
        #expect(source.contains("AudioObjectAddPropertyListenerBlock("))
        #expect(source.contains("AudioObjectRemovePropertyListenerBlock("))
        #expect(source.components(separatedBy: "&address, .main, listener").count == 3)
        #expect(!source.contains("AudioObjectSetPropertyData("))
    }

    @Test func routeRefreshIsStickyIdleOnlyAndDoesNotDelayStart() throws {
        let source = try repositorySource("VoiceInk/Recorder.swift")
        let refreshStart = try #require(source.range(of: "    private func scheduleCaptureRefresh("))
        let refreshEnd = try #require(source.range(
            of: "    private func schedulePrepareForCurrentDevice(",
            range: refreshStart.upperBound..<source.endIndex
        ))
        let body = String(source[refreshStart.lowerBound..<refreshEnd.lowerBound])
        let invalidate = try #require(body.range(of: "recorder?.invalidatePreparedCapture()"))
        let wait = try #require(body.range(of: "Task.sleep("))
        let activeGuard = try #require(body.range(of: "guard !self.deviceManager.isRecordingActive else"))
        let prepare = try #require(body.range(of: "self.schedulePrepareForCurrentDevice(reason: reason)"))
        #expect(invalidate.lowerBound < wait.lowerBound)
        #expect(activeGuard.lowerBound < prepare.lowerBound)
        #expect(!body.contains("stopRecording()"))
        #expect(!body.contains("teardown()"))
        let start = try #require(source.range(of: "    func startRecording(toOutputFile"))
        let active = try #require(source.range(
            of: "deviceManager.beginRecordingInputSelection()", range: start.upperBound..<source.endIndex
        ))
        #expect(source[start.lowerBound..<active.lowerBound].contains("captureRefreshTask?.cancel()"))
        let manager = try repositorySource("VoiceInk/Services/AudioDeviceManager.swift")
        let selection = try #require(manager.range(of: "    func beginRecordingInputSelection()"))
        let next = try #require(manager.range(of: "    func selectInputMode(", range: selection.upperBound..<manager.endIndex))
        let selectionBody = manager[selection.lowerBound..<next.lowerBound]
        #expect(selectionBody.contains("isRecordingActive = true"))
        #expect(!selectionBody.contains("Task.sleep("))
    }

    @Test func emptyCaptureFailsLocallyBeforeReportingSuccessfulStart() throws {
        let source = try repositorySource("VoiceInk/CoreAudioRecorder.swift")
        let start = try #require(source.range(of: "    func startRecording(toOutputFile"))
        let end = try #require(source.range(of: "    func pauseRecording()", range: start.upperBound..<source.endIndex))
        let body = String(source[start.lowerBound..<end.lowerBound])
        #expect(body.contains("captureStartConfirmation.reset()"))
        #expect(body.contains("guard captureStartConfirmation.waitForAudio() else"))
        #expect(body.contains("throw CoreAudioRecorderError.noAudioReceived"))
        let cleanup = try #require(body.range(of: "} catch {"))
        let catchBody = String(body[cleanup.upperBound...])
        let stop = try #require(catchBody.range(of: "stopRecording()"))
        let dispose = try #require(catchBody.range(of: "teardownPreparedAudioUnit()"))
        #expect(stop.lowerBound < dispose.lowerBound)
        #expect(CoreAudioRecorderError.noAudioReceived.errorDescription?.contains("microphone") == true)
    }

    @Test func sameDeviceSampleRateChangeInvalidatesPreparedAUHAL() {
        let fortyEightKilohertz = AudioStreamBasicDescription(
            mSampleRate: 48_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var fortyFourPointOneKilohertz = fortyEightKilohertz
        fortyFourPointOneKilohertz.mSampleRate = 44_100

        let prepared = PreparedAudioInputFormat(
            streamFormat: fortyEightKilohertz,
            nominalSampleRate: 48_000
        )
        let unchanged = PreparedAudioInputFormat(
            streamFormat: fortyEightKilohertz,
            nominalSampleRate: 48_000
        )
        let changedStream = PreparedAudioInputFormat(
            streamFormat: fortyFourPointOneKilohertz,
            nominalSampleRate: 44_100
        )
        let changedNominalRate = PreparedAudioInputFormat(
            streamFormat: fortyEightKilohertz,
            nominalSampleRate: 44_100
        )

        #expect(PreparedAudioInputFormat.canReuse(prepared: prepared, current: unchanged))
        #expect(!PreparedAudioInputFormat.canReuse(prepared: prepared, current: changedStream))
        #expect(!PreparedAudioInputFormat.canReuse(prepared: prepared, current: changedNominalRate))
        #expect(!PreparedAudioInputFormat.canReuse(prepared: prepared, current: nil))
    }

    @Test func formatChangeObserverNeverWritesDeviceRateOrRebuildsActiveCapture() throws {
        let recorderSource = try repositorySource("VoiceInk/Recorder.swift")
        let coreAudioSource = try repositorySource("VoiceInk/CoreAudioRecorder.swift")

        #expect(coreAudioSource.contains("AudioUnitAddPropertyListener("))
        #expect(coreAudioSource.contains("kAudioUnitProperty_StreamFormat"))
        #expect(coreAudioSource.contains("kAudioDevicePropertyNominalSampleRate"))
        #expect(!coreAudioSource.contains("AudioObjectSetPropertyData("))

        let callbackStart = try #require(recorderSource.range(
            of: "    private func makeCoreAudioRecorder() -> CoreAudioRecorder {"
        ))
        let callbackEnd = try #require(recorderSource.range(
            of: "    private func handleDeviceSwitchRequired(",
            range: callbackStart.upperBound..<recorderSource.endIndex
        ))
        let callbackBody = recorderSource[callbackStart.lowerBound..<callbackEnd.lowerBound]
        #expect(callbackBody.contains("guard !self.deviceManager.isRecordingActive else"))
        #expect(callbackBody.contains("reprepare deferred until stop"))
        #expect(!callbackBody.contains("teardown()"))
        #expect(!callbackBody.contains("stopRecording()"))

        let hardwareStop = try #require(recorderSource.range(
            of: "                currentRecorder?.stopRecording()"
        ))
        let deferredRefresh = try #require(recorderSource.range(
            of: "currentRecorder.hasInvalidatedPreparedInputFormat",
            range: hardwareStop.upperBound..<recorderSource.endIndex
        ))
        #expect(hardwareStop.lowerBound < deferredRefresh.lowerBound)
    }

    @Test func capturePauseResumeNeverControlsPlaybackOrYouTubeHelper() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent("VoiceInk/Recorder.swift"),
            encoding: .utf8
        )
        let pauseStart = try #require(source.range(
            of: "    func pauseRecording() async throws {"
        ))
        let resumeStart = try #require(source.range(
            of: "    func resumeRecording() async throws {",
            range: pauseStart.upperBound..<source.endIndex
        ))
        let stopStart = try #require(source.range(
            of: "    func stopRecording(\n",
            range: resumeStart.upperBound..<source.endIndex
        ))
        let pauseBody = source[pauseStart.lowerBound..<resumeStart.lowerBound]
        let resumeBody = source[resumeStart.lowerBound..<stopStart.lowerBound]
        let startBody = source[source.startIndex..<pauseStart.lowerBound]
        let stopBody = source[stopStart.lowerBound..<source.endIndex]
        let pauseSuccessStart = try #require(pauseBody.range(
            of: "        resetAudioMeter()"
        ))
        let pauseSuccessBody = pauseBody[pauseSuccessStart.lowerBound..<pauseBody.endIndex]

        // Pausing may lift VoiceInk++'s system-output mute so Ethan can hear media
        // he starts himself. Resuming may restore that mute. Neither transition
        // owns playback or the external YouTube-helper recording lifecycle. A
        // failed hardware pause may reassert the initial recording suppression,
        // so the no-pauseMedia guard begins only after pause succeeds.
        #expect(pauseBody.contains("mediaController.unmuteSystemAudio()"))
        #expect(resumeBody.contains("muteSystemAudio()"))
        #expect(!pauseBody.contains("playbackController."))
        #expect(!resumeBody.contains("playbackController."))
        #expect(!pauseSuccessBody.contains("pauseMedia(for:"))
        #expect(!resumeBody.contains("pauseMedia(for:"))
        #expect(pauseBody.contains("pendingMediaPause?.cancel()"))
        #expect(pauseBody.contains("await pendingMediaPause?.value"))
        #expect(!pauseBody.contains("recordingActivity."))
        #expect(!resumeBody.contains("recordingActivity."))

        // Normal recording start/final stop remain the sole paired boundaries.
        #expect(startBody.contains("beginRecordingPause()"))
        #expect(startBody.contains("if mediaPauseLease.requestsPause"))
        #expect(startBody.contains("pauseMedia(for: mediaPauseLease)"))
        #expect(startBody.contains("recordingActivity.beginVideoPause(for: videoPlaybackOwner)"))
        let mediaReservation = try #require(startBody.range(
            of: "let mediaPauseLease = playbackController.beginRecordingPause()"
        ))
        let chatGPTPreflight = try #require(startBody.range(
            of: "ChatGPTVoiceCaptureMuteCoordinator.shared.prepareForCapture()"
        ))
        let startupMediaJoin = try #require(startBody.range(
            of: "RecordingCaptureStartupSequencer.run("
        ))
        let hardwareStart = try #require(startBody.range(
            of: "coreAudioRecorder.startRecording("
        ))
        #expect(chatGPTPreflight.lowerBound < mediaReservation.lowerBound)
        #expect(mediaReservation.lowerBound < hardwareStart.lowerBound)
        #expect(startupMediaJoin.lowerBound < hardwareStart.lowerBound)
        #expect(stopBody.contains("playbackController.finishRecordingPause("))
        #expect(stopBody.contains("recordingActivity.finishVideoPause(for: videoPlaybackCaptureOwner"))
    }

    @Test @MainActor func recorderDoesNotOpenAUHALBeforePlaybackPauseCompletes() async throws {
        let mediaPauseEntered = TranscriptionQueueTestGate()
        let allowMediaPauseToFinish = TranscriptionQueueTestGate()
        var events: [String] = []

        let startup = Task { @MainActor in
            try await RecordingCaptureStartupSequencer.run(
                waitForMediaPause: {
                    await mediaPauseEntered.open()
                    await allowMediaPauseToFinish.wait()
                },
                mediaSettled: {
                    events.append("media-settled")
                },
                startHardware: {
                    events.append("hardware-start")
                }
            )
        }

        await mediaPauseEntered.wait()
        #expect(events.isEmpty)

        await allowMediaPauseToFinish.open()
        try await startup.value
        #expect(events == ["media-settled", "hardware-start"])
    }

    @Test func builtInSpeakerPausePolicyUsesStableCoreAudioIdentity() {
        let builtIn = DefaultOutputDeviceSnapshot(
            deviceID: 116,
            uid: "BuiltInSpeakerDevice",
            transportType: kAudioDeviceTransportTypeBuiltIn
        )
        let spoofedUSB = DefaultOutputDeviceSnapshot(
            deviceID: 200,
            uid: "BuiltInSpeakerDevice",
            transportType: kAudioDeviceTransportTypeUSB
        )
        let otherBuiltIn = DefaultOutputDeviceSnapshot(
            deviceID: 201,
            uid: "BuiltInMicrophoneDevice",
            transportType: kAudioDeviceTransportTypeBuiltIn
        )

        #expect(RecordingMediaPausePolicy.scope(
            alwaysPauseEnabled: false,
            pauseOnBuiltInSpeakersEnabled: true,
            outputSnapshot: builtIn
        ) == .spotifyOnly)
        #expect(RecordingMediaPausePolicy.scope(
            alwaysPauseEnabled: false,
            pauseOnBuiltInSpeakersEnabled: true,
            outputSnapshot: spoofedUSB
        ) == .none)
        #expect(RecordingMediaPausePolicy.scope(
            alwaysPauseEnabled: false,
            pauseOnBuiltInSpeakersEnabled: true,
            outputSnapshot: otherBuiltIn
        ) == .none)
        #expect(RecordingMediaPausePolicy.scope(
            alwaysPauseEnabled: true,
            pauseOnBuiltInSpeakersEnabled: false,
            outputSnapshot: spoofedUSB
        ) == .allPublishedMedia)
    }

    @Test func scriptableMediaIdentityAcceptsRealSpotifyURIsWithoutScriptInjection() {
        #expect(ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "spotify:track:4uLU6hMCjMI75M1A2tKUQC",
            for: .spotify
        ))
        #expect(ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "spotify:episode:512ojhOuo1ktJprKbVcKyQ",
            for: .spotify
        ))
        #expect(!ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "spotify:track:\" & play & \"",
            for: .spotify
        ))
        #expect(!ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "spotify:track:line\nbreak",
            for: .spotify
        ))
        #expect(ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "A1B2C3D4E5F60718",
            for: .appleMusic
        ))
        #expect(!ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(
            "spotify:track:4uLU6hMCjMI75M1A2tKUQC",
            for: .appleMusic
        ))
    }

    private func scriptableMediaSource(pid: pid_t) -> ScriptableMediaSource {
        ScriptableMediaSource(
            app: .spotify,
            processIdentifier: pid,
            trackIdentifier: "spotify:track:4uLU6hMCjMI75M1A2tKUQC"
        )
    }

    private func scriptableMediaTarget(pid: pid_t) -> ScriptableMediaTarget {
        ScriptableMediaTarget(
            app: .spotify,
            processIdentifier: pid,
            executableURL: URL(
                fileURLWithPath: "/Applications/Spotify.app/Contents/MacOS/Spotify"
            )
        )
    }

    @MainActor
    private func builtInSpeakerPlaybackController(
        mediaControl: ScriptableMediaControlFake
    ) -> PlaybackController {
        PlaybackController(
            scriptableMediaControl: mediaControl,
            outputSnapshotProvider: {
                DefaultOutputDeviceSnapshot(
                    deviceID: 1,
                    uid: "BuiltInSpeakerDevice",
                    transportType: kAudioDeviceTransportTypeBuiltIn
                )
            },
            audioResumptionDelayProvider: { 0 },
            initialPauseMediaEnabled: false,
            initialBuiltInSpeakerPauseEnabled: true,
            persistsSettings: false
        )
    }

    @Test func builtInScopeProbesOnlySpotifyWhileAllMediaKeepsBothApps() {
        #expect(RecordingMediaPausePolicy.scriptableProbeOrder(
            for: .spotifyOnly,
            nowPlayingBundle: "com.google.Chrome"
        ) == [.spotify])
        #expect(RecordingMediaPausePolicy.scriptableProbeOrder(
            for: .spotifyOnly,
            nowPlayingBundle: "com.apple.Music"
        ) == [.spotify])
        #expect(RecordingMediaPausePolicy.scriptableProbeOrder(
            for: .allPublishedMedia,
            nowPlayingBundle: "com.apple.Music"
        ) == [.appleMusic, .spotify])
        #expect(RecordingMediaPausePolicy.scriptableProbeOrder(
            for: .allPublishedMedia,
            nowPlayingBundle: "com.spotify.client"
        ) == [.spotify, .appleMusic])
        #expect(RecordingMediaPausePolicy.scriptableProbeOrder(
            for: .none,
            nowPlayingBundle: "com.spotify.client"
        ).isEmpty)
    }

    @Test func builtInSpeakerMediaUsesBoundedVerifiedScriptCommands() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let scriptSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/AppleScriptMediaControl.swift"
            ),
            encoding: .utf8
        )
        let playbackSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/PlaybackController.swift"
            ),
            encoding: .utf8
        )

        #expect(scriptSource.contains("NSAppleEventDescriptor(\n            processIdentifier:"))
        #expect(scriptSource.contains("options: [.waitForReply, .neverInteract, .dontRecord]"))
        #expect(scriptSource.contains("postCommandReserve: TimeInterval = 0.30"))
        #expect(scriptSource.contains("startupBudget = Duration.milliseconds(800)"))
        #expect(scriptSource.contains("MediaCommandCancellation"))
        #expect(scriptSource.contains("processIdentifier: pid_t"))
        #expect(!scriptSource.contains("NSAppleScript("))
        #expect(!scriptSource.contains("BoundedAppleScriptRunner"))
        #expect(playbackSource.contains("case spotifyOnly"))
        #expect(playbackSource.contains("guard scope.allowsGenericMediaRemote,"))
        #expect(playbackSource.contains("let startupDeadline = scriptableMediaControl.makeStartupDeadline()"))
        #expect(playbackSource.contains("_ = ownedPausedMedia.activateRecording(lease)"))
        #expect(playbackSource.contains("reconcileIndeterminateScriptableSourceBeforeCapture()"))
        #expect(!playbackSource.contains("NX_KEYTYPE_PLAY"))
    }

    @Test @MainActor func prePauseEvidenceReusesTheRequiredPlayerRead() async {
        let source = scriptableMediaSource(pid: 101)
        let target = scriptableMediaTarget(pid: 101)
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source), .paused(source)],
            dispatches: [.crossedIrreversibleBoundary]
        )
        let controller = PIDAddressedScriptableMediaController(transport: transport,
            targetResolver: { _ in target })
        var evidence: [ScriptableMediaSource] = []
        let result = await controller.pauseIfPlaying(.spotify,
            deadline: .now.advanced(by: .seconds(2)), cancellation: MediaCommandCancellation(),
            beforePause: { evidence.append($0) })
        let snapshot = await transport.snapshot()
        #expect(result == .paused(source))
        #expect(evidence == [source])
        #expect(snapshot.observations == 2)
        #expect(snapshot.crossedCommands == 1)
    }

    @Test @MainActor func prePauseEvidenceTracksAChangedCandidateWithoutAnotherRead() async {
        let original = scriptableMediaSource(pid: 101)
        let replacement = ScriptableMediaSource(app: .spotify, processIdentifier: 101,
            trackIdentifier: "spotify:track:syntheticReplacement")
        let target = scriptableMediaTarget(pid: 101)
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(original), .playing(replacement), .paused(replacement)],
            dispatches: [.notSent(.sourceChangedBeforeDispatch), .crossedIrreversibleBoundary]
        )
        let controller = PIDAddressedScriptableMediaController(transport: transport,
            targetResolver: { _ in target })
        var evidence: [ScriptableMediaSource] = []
        let result = await controller.pauseIfPlaying(.spotify,
            deadline: .now.advanced(by: .seconds(2)), cancellation: MediaCommandCancellation(),
            beforePause: { evidence.append($0) })
        let snapshot = await transport.snapshot()
        #expect(result == .paused(replacement))
        #expect(evidence == [original, replacement])
        #expect(snapshot.observations == 3)
        #expect(snapshot.crossedCommands == 1)
    }

    @Test @MainActor func sourceChangeBeforePauseGetsOneFreshDecision() async {
        let source = ScriptableMediaSource(
            app: .spotify,
            processIdentifier: 101,
            trackIdentifier: "spotify:track:4uLU6hMCjMI75M1A2tKUQC"
        )
        let replacement = ScriptableMediaSource(
            app: .spotify,
            processIdentifier: 101,
            trackIdentifier: "spotify:track:512ojhOuo1ktJprKbVcKyQ"
        )
        let target = scriptableMediaTarget(pid: 101)
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source), .playing(replacement), .paused(replacement)],
            dispatches: [
                .notSent(.sourceChangedBeforeDispatch),
                .crossedIrreversibleBoundary
            ]
        )
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in target }
        )

        let result = await controller.pauseIfPlaying(
            .spotify,
            deadline: ContinuousClock.now.advanced(by: .seconds(2)),
            cancellation: MediaCommandCancellation()
        )
        let snapshot = await transport.snapshot()

        #expect(result == .paused(replacement))
        #expect(snapshot.observations == 3)
        #expect(snapshot.sendAttempts == 2)
        #expect(snapshot.crossedCommands == 1)
    }

    @Test @MainActor func cancellationBeforePauseDispatchSendsNothing() async {
        let source = scriptableMediaSource(pid: 101)
        let target = scriptableMediaTarget(pid: 101)
        let sendEntered = TranscriptionQueueTestGate()
        let allowSend = TranscriptionQueueTestGate()
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source)],
            dispatches: [.crossedIrreversibleBoundary],
            sendWaitGates: [1: allowSend],
            sendEnteredSignals: [1: sendEntered]
        )
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in target }
        )
        let cancellation = MediaCommandCancellation()
        let task = Task { @MainActor in
            await controller.pauseIfPlaying(
                .spotify,
                deadline: ContinuousClock.now.advanced(by: .seconds(2)),
                cancellation: cancellation
            )
        }

        await sendEntered.wait()
        cancellation.cancel()
        await allowSend.open()
        let result = await task.value
        let snapshot = await transport.snapshot()

        #expect(result == .notPlaying)
        #expect(snapshot.sendAttempts == 1)
        #expect(snapshot.crossedCommands == 0)
    }

    @Test @MainActor func cancellationAfterPauseDispatchStillFinishesVerification() async {
        let source = scriptableMediaSource(pid: 101)
        let target = scriptableMediaTarget(pid: 101)
        let postReadEntered = TranscriptionQueueTestGate()
        let allowPostRead = TranscriptionQueueTestGate()
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source), .paused(source)],
            dispatches: [.crossedIrreversibleBoundary],
            observationWaitGates: [2: allowPostRead],
            observationEnteredSignals: [2: postReadEntered]
        )
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in target }
        )
        let cancellation = MediaCommandCancellation()
        let task = Task { @MainActor in
            await controller.pauseIfPlaying(
                .spotify,
                deadline: ContinuousClock.now.advanced(by: .seconds(2)),
                cancellation: cancellation
            )
        }

        await postReadEntered.wait()
        cancellation.cancel()
        await allowPostRead.open()
        let result = await task.value
        let snapshot = await transport.snapshot()

        #expect(result == .paused(source))
        #expect(snapshot.crossedCommands == 1)
        #expect(snapshot.observations == 2)
    }

    @Test func cancellationAndDispatchClaimAreAtomic() {
        let cancellationWon = MediaCommandCancellation()
        cancellationWon.cancel()
        #expect(cancellationWon.isCancelled())
        #expect(!cancellationWon.claimDispatch())

        let dispatchWon = MediaCommandCancellation()
        #expect(dispatchWon.claimDispatch())
        dispatchWon.cancel()
        #expect(!dispatchWon.isCancelled())
        #expect(!dispatchWon.claimDispatch())
    }

    @Test @MainActor func processReplacementBeforePauseDispatchFailsClosed() async {
        let source = scriptableMediaSource(pid: 101)
        let originalTarget = scriptableMediaTarget(pid: 101)
        let replacementTarget = scriptableMediaTarget(pid: 202)
        let readEntered = TranscriptionQueueTestGate()
        let allowRead = TranscriptionQueueTestGate()
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source)],
            observationWaitGates: [1: allowRead],
            observationEnteredSignals: [1: readEntered]
        )
        var resolvedTarget = originalTarget
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in resolvedTarget }
        )
        let task = Task { @MainActor in
            await controller.pauseIfPlaying(
                .spotify,
                deadline: ContinuousClock.now.advanced(by: .seconds(2)),
                cancellation: MediaCommandCancellation()
            )
        }

        await readEntered.wait()
        resolvedTarget = replacementTarget
        await allowRead.open()
        let result = await task.value
        let snapshot = await transport.snapshot()

        #expect(result == .notPlaying)
        #expect(snapshot.sendAttempts == 0)
    }

    @Test @MainActor func exhaustedWholeOperationDeadlineNeverDispatches() async {
        let source = scriptableMediaSource(pid: 101)
        let target = scriptableMediaTarget(pid: 101)
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(source)],
            dispatches: [.crossedIrreversibleBoundary]
        )
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in target }
        )

        let result = await controller.pauseIfPlaying(
            .spotify,
            deadline: ContinuousClock.now.advanced(by: .milliseconds(-1)),
            cancellation: MediaCommandCancellation()
        )
        let snapshot = await transport.snapshot()

        #expect(result == .notPlaying)
        #expect(snapshot.sendAttempts == 0)
        #expect(snapshot.crossedCommands == 0)
    }

    @Test @MainActor func lostPauseAndPlayReceiptsRemainIndeterminateWithoutRetry() async {
        let source = scriptableMediaSource(pid: 101)
        let target = scriptableMediaTarget(pid: 101)
        let pauseTransport = ScriptableMediaTransportFake(
            observations: [.playing(source), .unavailable],
            dispatches: [.crossedIrreversibleBoundary]
        )
        let pauseController = PIDAddressedScriptableMediaController(
            transport: pauseTransport,
            targetResolver: { _ in target }
        )
        let pauseResult = await pauseController.pauseIfPlaying(
            .spotify,
            deadline: ContinuousClock.now.advanced(by: .seconds(2)),
            cancellation: MediaCommandCancellation()
        )
        let pauseSnapshot = await pauseTransport.snapshot()

        let playTransport = ScriptableMediaTransportFake(
            observations: [.unavailable],
            dispatches: [.crossedIrreversibleBoundary]
        )
        let playController = PIDAddressedScriptableMediaController(
            transport: playTransport,
            targetResolver: { _ in target }
        )
        let playResult = await playController.playIfPaused(
            source,
            deadline: ContinuousClock.now.advanced(by: .seconds(2)),
            cancellation: MediaCommandCancellation()
        )
        let playSnapshot = await playTransport.snapshot()

        #expect(pauseResult == .indeterminate(source))
        #expect(playResult == .indeterminate)
        #expect(pauseSnapshot.crossedCommands == 1)
        #expect(playSnapshot.crossedCommands == 1)
        #expect(pauseSnapshot.sendAttempts == 1)
        #expect(playSnapshot.sendAttempts == 1)
    }

    @Test @MainActor func postDispatchTrackChangeRetainsTheActuallyPausedSource() async {
        let original = scriptableMediaSource(pid: 101)
        let replacement = ScriptableMediaSource(
            app: .spotify,
            processIdentifier: 101,
            trackIdentifier: "spotify:track:512ojhOuo1ktJprKbVcKyQ"
        )
        let target = scriptableMediaTarget(pid: 101)
        let transport = ScriptableMediaTransportFake(
            observations: [.playing(original), .paused(replacement)],
            dispatches: [.crossedIrreversibleBoundary]
        )
        let controller = PIDAddressedScriptableMediaController(
            transport: transport,
            targetResolver: { _ in target }
        )

        let result = await controller.pauseIfPlaying(
            .spotify,
            deadline: ContinuousClock.now.advanced(by: .seconds(2)),
            cancellation: MediaCommandCancellation()
        )
        let snapshot = await transport.snapshot()

        #expect(result == .indeterminate(replacement))
        #expect(snapshot.sendAttempts == 1)
        #expect(snapshot.crossedCommands == 1)
        #expect(snapshot.observations == 2)
    }

    @Test @MainActor func successorBeforePlayDispatchInheritsExistingPause() async {
        let source = scriptableMediaSource(pid: 101)
        let playEntered = TranscriptionQueueTestGate()
        let allowPlay = TranscriptionQueueTestGate()
        let mediaControl = ScriptableMediaControlFake(
            source: source,
            pauseResults: [.paused(source)],
            playCrossesBoundaryBeforeGate: false,
            playWaitGate: allowPlay,
            playEnteredSignal: playEntered
        )
        let controller = builtInSpeakerPlaybackController(mediaControl: mediaControl)

        let first = controller.beginRecordingPause()
        await controller.pauseMedia(for: first)
        controller.finishRecordingPause(
            first,
            playbackDisposition: .restoreOwnedPlayback
        )
        await playEntered.wait()

        // The successor cancels Play before its irreversible boundary, joins that
        // exact operation, and inherits the still-paused source without a toggle.
        let successor = controller.beginRecordingPause()
        let successorPause = Task { @MainActor in
            await controller.pauseMedia(for: successor)
        }
        await Task.yield()
        await allowPlay.open()
        await successorPause.value

        #expect(mediaControl.pauseCalls == 1)
        #expect(mediaControl.playCalls == 1)
        #expect(mediaControl.crossedPlayCommands == 0)

        controller.finishRecordingPause(
            successor,
            playbackDisposition: .preserveCurrentPlayback
        )
    }

    @Test @MainActor func successorAfterPlayDispatchWaitsThenPausesAgain() async {
        let source = scriptableMediaSource(pid: 101)
        let playEntered = TranscriptionQueueTestGate()
        let allowPlay = TranscriptionQueueTestGate()
        let mediaControl = ScriptableMediaControlFake(
            source: source,
            pauseResults: [.paused(source), .paused(source)],
            playCrossesBoundaryBeforeGate: true,
            playWaitGate: allowPlay,
            playEnteredSignal: playEntered
        )
        let controller = builtInSpeakerPlaybackController(mediaControl: mediaControl)

        let first = controller.beginRecordingPause()
        await controller.pauseMedia(for: first)
        controller.finishRecordingPause(
            first,
            playbackDisposition: .restoreOwnedPlayback
        )
        await playEntered.wait()

        // Cancellation cannot undo a Play that already crossed its command
        // boundary. The successor must await verification and issue one fresh Pause.
        let successor = controller.beginRecordingPause()
        let successorPause = Task { @MainActor in
            await controller.pauseMedia(for: successor)
        }
        await Task.yield()
        await allowPlay.open()
        await successorPause.value

        #expect(mediaControl.pauseCalls == 2)
        #expect(mediaControl.playCalls == 1)
        #expect(mediaControl.crossedPlayCommands == 1)

        controller.finishRecordingPause(
            successor,
            playbackDisposition: .preserveCurrentPlayback
        )
    }

    @Test @MainActor func twoSuccessorsJoinOnePlayAndIssueOnlyOneFreshPause() async {
        let source = scriptableMediaSource(pid: 101)
        let playEntered = TranscriptionQueueTestGate()
        let allowPlay = TranscriptionQueueTestGate()
        let mediaControl = ScriptableMediaControlFake(
            source: source,
            pauseResults: [.paused(source), .paused(source)],
            playCrossesBoundaryBeforeGate: true,
            playWaitGate: allowPlay,
            playEnteredSignal: playEntered
        )
        let controller = builtInSpeakerPlaybackController(mediaControl: mediaControl)

        let first = controller.beginRecordingPause()
        await controller.pauseMedia(for: first)
        controller.finishRecordingPause(
            first,
            playbackDisposition: .restoreOwnedPlayback
        )
        await playEntered.wait()

        // Both successors see and join the same still-published Play operation.
        // Their complete pause paths are serialized, so only the first successor
        // can observe an unowned source and emit the one necessary fresh Pause.
        let second = controller.beginRecordingPause()
        let third = controller.beginRecordingPause()
        let secondPause = Task { @MainActor in
            await controller.pauseMedia(for: second)
        }
        await Task.yield()
        let thirdPause = Task { @MainActor in
            await controller.pauseMedia(for: third)
        }
        await Task.yield()
        await allowPlay.open()
        await secondPause.value
        await thirdPause.value

        #expect(mediaControl.pauseCalls == 2)
        #expect(mediaControl.playCalls == 1)
        #expect(mediaControl.crossedPlayCommands == 1)

        controller.finishRecordingPause(
            second,
            playbackDisposition: .restoreOwnedPlayback
        )
        controller.finishRecordingPause(
            third,
            playbackDisposition: .preserveCurrentPlayback
        )
    }

    @Test @MainActor func spotifyOnlySuccessorWaitsForBroadMusicResumeThenPausesSpotify() async {
        let music = ScriptableMediaSource(
            app: .appleMusic,
            processIdentifier: 101,
            trackIdentifier: "A1B2C3D4E5F60718"
        )
        let spotify = scriptableMediaSource(pid: 202)
        let playEntered = TranscriptionQueueTestGate()
        let allowPlay = TranscriptionQueueTestGate()
        let mediaControl = ScriptableMediaControlFake(
            source: music,
            pauseResults: [.paused(music), .paused(spotify)],
            playResult: .stillPaused,
            playCrossesBoundaryBeforeGate: false,
            playWaitGate: allowPlay,
            playEnteredSignal: playEntered,
            runningApps: [.appleMusic]
        )
        let controller = PlaybackController(
            scriptableMediaControl: mediaControl,
            outputSnapshotProvider: {
                DefaultOutputDeviceSnapshot(
                    deviceID: 1,
                    uid: "BuiltInSpeakerDevice",
                    transportType: kAudioDeviceTransportTypeBuiltIn
                )
            },
            audioResumptionDelayProvider: { 0 },
            initialPauseMediaEnabled: true,
            initialBuiltInSpeakerPauseEnabled: true,
            persistsSettings: false
        )

        let broad = controller.beginRecordingPause()
        #expect(broad.scope == .allPublishedMedia)
        await controller.pauseMedia(for: broad)
        controller.finishRecordingPause(
            broad,
            playbackDisposition: .restoreOwnedPlayback
        )
        await playEntered.wait()

        // The new recording narrows the setting while Music's owned resume is still
        // pending. Even when that Play returns with Music still paused, it must not
        // inherit Music as though that protected Spotify or suppress the fresh probe.
        controller.isPauseMediaEnabled = false
        mediaControl.runningApps = [.spotify]
        let successor = controller.beginRecordingPause()
        #expect(successor.scope == .spotifyOnly)
        let successorPause = Task { @MainActor in
            await controller.pauseMedia(for: successor)
        }
        await Task.yield()
        await allowPlay.open()
        await successorPause.value

        #expect(mediaControl.playCalls == 1)
        #expect(mediaControl.crossedPlayCommands == 1)
        #expect(mediaControl.pauseCalls == 2)

        controller.finishRecordingPause(
            successor,
            playbackDisposition: .preserveCurrentPlayback
        )
    }

    @Test @MainActor func wholeStartupDeadlineIsSharedAcrossBroadProbes() async {
        let source = scriptableMediaSource(pid: 101)
        let mediaControl = ScriptableMediaControlFake(
            source: source,
            pauseResults: [.notPlaying, .notPlaying],
            runningApps: [.spotify, .appleMusic]
        )
        let controller = PlaybackController(
            scriptableMediaControl: mediaControl,
            outputSnapshotProvider: { nil },
            audioResumptionDelayProvider: { 0 },
            initialPauseMediaEnabled: true,
            initialBuiltInSpeakerPauseEnabled: true,
            persistsSettings: false
        )

        let lease = controller.beginRecordingPause()
        #expect(lease.scope == .allPublishedMedia)
        await controller.pauseMedia(for: lease)

        #expect(mediaControl.pauseCalls == 2)
        #expect(mediaControl.pauseDeadlines.count == 2)
        #expect(mediaControl.pauseDeadlines[0] == mediaControl.pauseDeadlines[1])

        controller.finishRecordingPause(
            lease,
            playbackDisposition: .preserveCurrentPlayback
        )
    }

    @Test func spotifyOnlySuccessorDoesNotInheritBroadMusicPause() {
        #expect(!RecordingMediaPausePolicy.canTransfer(
            .scriptable(.appleMusic),
            to: .spotifyOnly
        ))
    }

    @Test func spotifyOnlySuccessorDoesNotInheritBroadMediaRemotePause() {
        #expect(!RecordingMediaPausePolicy.canTransfer(
            .mediaRemote,
            to: .spotifyOnly
        ))
    }

    @Test func spotifyOnlySuccessorStillInheritsExactSpotifyPause() {
        #expect(RecordingMediaPausePolicy.canTransfer(
            .scriptable(.spotify),
            to: .spotifyOnly
        ))
    }

    @Test func canceledReservedPauseLeaseCannotCreateAResume() {
        var ownership = RecordingMediaPauseOwnership<String>()
        let lease = RecordingMediaPauseLease(
            id: UUID(),
            scope: .spotifyOnly
        )
        let activation = ownership.activateRecording(lease)
        #expect(activation.needsPauseAttempt)
        let finish = ownership.finishRecording(
            lease,
            preserveCurrentPlayback: true
        )
        #expect(finish == .none)
        #expect(ownership.pausedSource == nil)
        #expect(ownership.activePauseLeaseCount == 0)
    }

    @Test func successorPausesAgainWhenPredecessorResumeAlreadyCompleted() throws {
        var ownership = RecordingMediaPauseOwnership<String>()
        let first = ownership.beginRecording(scope: .spotifyOnly)
        let recordedFirstSource = ownership.recordPausedSource(
            "spotify",
            for: first.lease
        )
        #expect(recordedFirstSource)
        let finish = ownership.finishRecording(
            first.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume(let request) = finish else {
            Issue.record("Expected the predecessor to earn a resume")
            return
        }
        ownership.completeResume(request)

        let successor = ownership.beginRecording(scope: .spotifyOnly)
        #expect(successor.needsPauseAttempt)
        #expect(ownership.pausedSource == nil)
    }

    @Test func lostPlayReceiptForcesActiveSuccessorToMakeFreshPauseDecision() {
        var ownership = RecordingMediaPauseOwnership<String>()
        let first = ownership.beginRecording(scope: .spotifyOnly)
        let recordedFirstSource = ownership.recordPausedSource(
            "spotify-track",
            for: first.lease
        )
        #expect(recordedFirstSource)
        let finish = ownership.finishRecording(
            first.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume = finish else {
            Issue.record("Expected the first recording to earn a resume")
            return
        }

        let successor = ownership.beginRecording(scope: .spotifyOnly)
        #expect(!successor.needsPauseAttempt)
        let clearedFirstSource = ownership.clearPausedSource(
            ifEqual: "spotify-track"
        )
        #expect(clearedFirstSource)
        let reactivation = ownership.activateRecording(successor.lease)
        #expect(reactivation.needsPauseAttempt)
        #expect(ownership.canAttemptPause(for: successor.lease))
    }

    @Test func rapidBuiltInRecordingTransfersOwnedPauseWithoutIntermediateResume() throws {
        var ownership = RecordingMediaPauseOwnership<String>()
        let first = ownership.beginRecording(
            scope: .spotifyOnly,
            leaseID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        )
        #expect(first.needsPauseAttempt)
        #expect(first.cancelsPendingResume)
        let recordedFirstSource = ownership.recordPausedSource(
            "spotify",
            for: first.lease
        )
        #expect(recordedFirstSource)

        let firstFinish = ownership.finishRecording(
            first.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume(let firstResume) = firstFinish else {
            Issue.record("Expected the first recording to earn a resume")
            return
        }
        #expect(ownership.shouldPerformResume(firstResume))

        let second = ownership.beginRecording(
            scope: .spotifyOnly,
            leaseID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        )
        #expect(second.cancelsPendingResume)
        #expect(!second.needsPauseAttempt)
        #expect(!ownership.shouldPerformResume(firstResume))
        let recordedDuplicateSource = ownership.recordPausedSource(
            "spotify",
            for: second.lease
        )
        #expect(!recordedDuplicateSource)

        let secondFinish = ownership.finishRecording(
            second.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume(let finalResume) = secondFinish else {
            Issue.record("Expected the successor to inherit one final resume")
            return
        }
        #expect(ownership.shouldPerformResume(finalResume))
        ownership.completeResume(finalResume)
        #expect(ownership.pausedSource == nil)
    }

    @Test func externalOutputSuccessorDoesNotCancelPriorOwnedResume() throws {
        var ownership = RecordingMediaPauseOwnership<String>()
        let first = ownership.beginRecording(scope: .spotifyOnly)
        let recordedFirstSource = ownership.recordPausedSource(
            "spotify",
            for: first.lease
        )
        #expect(recordedFirstSource)
        let finish = ownership.finishRecording(
            first.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume(let request) = finish else {
            Issue.record("Expected an owned resume")
            return
        }

        let externalSuccessor = ownership.beginRecording(scope: .none)
        #expect(!externalSuccessor.cancelsPendingResume)
        #expect(!externalSuccessor.needsPauseAttempt)
        #expect(ownership.shouldPerformResume(request))
        ownership.completeResume(request)
        #expect(ownership.pausedSource == nil)
    }

    @Test func overlappingPauseLeasesRestoreOnlyAfterTheLastRecordingStops() throws {
        var ownership = RecordingMediaPauseOwnership<String>()
        let first = ownership.beginRecording(scope: .spotifyOnly)
        let recordedFirstSource = ownership.recordPausedSource(
            "spotify",
            for: first.lease
        )
        #expect(recordedFirstSource)
        let second = ownership.beginRecording(scope: .spotifyOnly)
        #expect(!second.needsPauseAttempt)
        #expect(ownership.activePauseLeaseCount == 2)

        let firstFinish = ownership.finishRecording(
            first.lease,
            preserveCurrentPlayback: false
        )
        #expect(firstFinish == .keepPaused)
        #expect(ownership.activePauseLeaseCount == 1)
        #expect(ownership.pausedSource == "spotify")

        let finish = ownership.finishRecording(
            second.lease,
            preserveCurrentPlayback: false
        )
        guard case .resume(let request) = finish else {
            Issue.record("Expected one resume after the final lease")
            return
        }
        #expect(ownership.shouldPerformResume(request))
    }

    @Test func doubleClickAbandonsOnlyItsLeaseWithoutAResumeRequest() {
        var ownership = RecordingMediaPauseOwnership<String>()
        let recording = ownership.beginRecording(scope: .spotifyOnly)
        let recordedSource = ownership.recordPausedSource(
            "spotify",
            for: recording.lease
        )
        #expect(recordedSource)

        let finish = ownership.finishRecording(
            recording.lease,
            preserveCurrentPlayback: true
        )
        #expect(finish == .abandon)
        #expect(ownership.pausedSource == nil)
        #expect(ownership.activePauseLeaseCount == 0)
    }

    @Test func recorderSeparatesPlaybackRestorationFromSystemUnmuteTask() throws {
        let source = try repositorySource("VoiceInk/Recorder.swift")
        let stop = try #require(source.range(of: "    func stopRecording(\n"))
        let finishCall = try #require(source.range(
            of: "playbackController.finishRecordingPause(",
            range: stop.upperBound..<source.endIndex
        ))
        let restorationTask = try #require(source.range(
            of: "audioRestorationTask = Task {",
            range: finishCall.upperBound..<source.endIndex
        ))
        let captureStopped = try #require(source.range(
            of: "if shouldFinishCaptureActivity {",
            range: restorationTask.upperBound..<source.endIndex
        ))
        let taskBody = source[restorationTask.lowerBound..<captureStopped.lowerBound]

        #expect(finishCall.lowerBound < restorationTask.lowerBound)
        #expect(taskBody.contains("mediaController.unmuteSystemAudio()"))
        #expect(!taskBody.contains("playbackController."))
        #expect(!taskBody.contains("resumeMedia"))
        #expect(!taskBody.contains("recordingActivity."))
    }

    @Test func recorderClosesOrPausesHardwareBeforeJoiningBestEffortMedia() throws {
        let source = try repositorySource("VoiceInk/Recorder.swift")

        let pauseStart = try #require(source.range(
            of: "    func pauseRecording() async throws {"
        ))
        let resumeStart = try #require(source.range(
            of: "    func resumeRecording() async throws {",
            range: pauseStart.upperBound..<source.endIndex
        ))
        let pauseBody = source[pauseStart.lowerBound..<resumeStart.lowerBound]
        let hardwarePause = try #require(pauseBody.range(
            of: "try currentRecorder.pauseRecording()"
        ))
        let joinedPause = try #require(pauseBody.range(
            of: "await pendingMediaPause?.value",
            range: hardwarePause.upperBound..<pauseBody.endIndex
        ))
        #expect(hardwarePause.lowerBound < joinedPause.lowerBound)
        #expect(!pauseBody[..<hardwarePause.lowerBound].contains(
            "await pendingMediaPause?.value"
        ))

        let stopStart = try #require(source.range(
            of: "    func stopRecording(\n"
        ))
        let helperStart = try #require(source.range(
            of: "    private func muteSystemAudio()",
            range: stopStart.upperBound..<source.endIndex
        ))
        let stopBody = source[stopStart.lowerBound..<helperStart.lowerBound]
        let hardwareStop = try #require(stopBody.range(
            of: "currentRecorder?.stopRecording()"
        ))
        let joinedStop = try #require(stopBody.range(
            of: "await pendingMediaPause?.value",
            range: hardwareStop.upperBound..<stopBody.endIndex
        ))
        #expect(hardwareStop.lowerBound < joinedStop.lowerBound)
        #expect(!stopBody[..<hardwareStop.lowerBound].contains(
            "await pendingMediaPause?.value"
        ))
    }

    @Test func nextTrackCancelsDeferredPrimaryStopBeforeItsOwnRoute() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Shortcuts/RecordingShortcutManager.swift"
            ),
            encoding: .utf8
        )
        let nextStart = try #require(source.range(
            of: "            onNextTrackKeyDown:"
        ))
        let nextCallbackEnd = try #require(source.range(
            of: "            onPrimaryTypingFocus:",
            range: nextStart.upperBound..<source.endIndex
        ))
        let nextBody = source[nextStart.lowerBound..<nextCallbackEnd.lowerBound]
        let cancellation = try #require(nextBody.range(
            of: "cancelPendingPrimaryDecisions()"
        ))
        let recordingStartRoute = try #require(nextBody.range(
            of: "stopPasteDestination: .recordingStart"
        ))

        #expect(cancellation.lowerBound < recordingStartRoute.lowerBound)

        let deferredStart = try #require(source.range(
            of: "    private func schedulePrimaryNormalStop("
        ))
        let deferredEnd = try #require(source.range(
            of: "    func cancelPendingPrimaryDecisions()",
            range: deferredStart.upperBound..<source.endIndex
        ))
        let deferredBody = source[
            deferredStart.lowerBound..<deferredEnd.lowerBound
        ]
        #expect(deferredBody.contains(
            "toggleRecorderPanel(modeId, .primaryCurrentInput)"
        ))
        #expect(!deferredBody.contains(".recordingStart"))
        #expect(!deferredBody.contains(".focusedDuringTranscription"))
    }

    @Test func recordingStartReservationRejectsDuplicatePendingStarts() {
        var reservation = RecordingStartReservation()
        let first = UUID()
        let second = UUID()

        #expect(reservation.reserve(id: first) == first)
        #expect(reservation.reserve(id: second) == nil)
        let consumedWrongReservation = reservation.consume(second)
        #expect(!consumedWrongReservation)
        let consumedFirstReservation = reservation.consume(first)
        #expect(consumedFirstReservation)
        #expect(reservation.reserve(id: second) == second)

        reservation.invalidate()
        #expect(reservation.pendingID == nil)
    }

    @MainActor
    @Test func activeRecordingBarrierDefersOlderDeliveryThroughReservationAndCapture() async {
        let barrier = ActiveRecordingDeliveryBarrier()
        let reservationID = UUID()
        let recordingSessionID = UUID()
        let deliveryID = UUID()
        let state = TranscriptionQueueTestState()

        barrier.beginCapture(owner: reservationID)
        let waiter = Task { @MainActor in
            let acquired = await barrier.acquireDelivery(
                owner: deliveryID
            ) { true }
            state.events.append("acquired:\(acquired)")
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)

        // Turning the pending start into the actual session is atomic: it must not
        // create an unblocked instant in which the older result can paste.
        barrier.transferCapture(from: reservationID, to: recordingSessionID)
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)
        #expect(barrier.activeCaptureOwners == [recordingSessionID])

        barrier.endCapture(owner: recordingSessionID)
        await waiter.value
        #expect(state.events == ["acquired:true"])
        #expect(!barrier.isDeliveryBlocked)
        #expect(barrier.activeDeliveryOwners == [deliveryID])
        barrier.releaseDelivery(owner: deliveryID)
    }

    @MainActor
    @Test func primaryPasteLeaseCrossesActiveCaptureWhileExclusiveWorkStillWaits() async {
        let barrier = ActiveRecordingDeliveryBarrier()
        let activeRecordingID = UUID()
        let primaryDeliveryID = UUID()
        let exactDeliveryID = UUID()
        let state = TranscriptionQueueTestState()

        barrier.beginCapture(owner: activeRecordingID)
        let primaryAcquired = await barrier.acquireDelivery(
            owner: primaryDeliveryID,
            policy: .primaryPasteDuringCapture
        ) { true }
        #expect(primaryAcquired)
        #expect(barrier.activeCaptureOwners == [activeRecordingID])
        #expect(barrier.activeDeliveryOwners == [primaryDeliveryID])

        let exactWaiter = Task { @MainActor in
            let acquired = await barrier.acquireDelivery(
                owner: exactDeliveryID,
                policy: .exclusive
            ) { true }
            state.events.append("exact:\(acquired)")
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)

        barrier.releaseDelivery(owner: primaryDeliveryID)
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)

        barrier.endCapture(owner: activeRecordingID)
        await exactWaiter.value
        #expect(state.events == ["exact:true"])
        barrier.releaseDelivery(owner: exactDeliveryID)
    }

    @MainActor
    @Test func foregroundPasteboardLeaseRejectsStaleAndCrossSessionPayloads() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(
            "VoiceInkTests.foregroundPasteboardLease.\(UUID().uuidString)"
        ))
        defer { pasteboard.clearContents() }
        pasteboard.clearContents()
        pasteboard.setString("pre-existing clipboard", forType: .string)

        let first = try #require(CursorPaster.preparePasteboardLease(
            "first transcript",
            transient: false,
            sessionID: "lease-a",
            on: pasteboard
        ))
        #expect(first.isOwned(on: pasteboard))
        #expect(pasteboard.string(forType: ClipboardManager.pasteSessionType) == "lease-a")
        #expect(!(pasteboard.types ?? []).contains(NSPasteboard.PasteboardType(
            "org.nspasteboard.TransientType"
        )))

        pasteboard.clearContents()
        pasteboard.setString("pre-existing clipboard", forType: .string)
        #expect(!first.isOwned(on: pasteboard))

        let second = try #require(CursorPaster.preparePasteboardLease(
            "second transcript",
            transient: true,
            sessionID: "lease-b",
            on: pasteboard
        ))
        #expect(second.isOwned(on: pasteboard))
        #expect(!first.isOwned(on: pasteboard))
        #expect((pasteboard.types ?? []).contains(NSPasteboard.PasteboardType(
            "org.nspasteboard.TransientType"
        )))

        // Even a same-text rewrite is a different pasteboard generation and must not
        // let an older restore task overwrite the newer owner's clipboard.
        pasteboard.clearContents()
        pasteboard.setString("second transcript", forType: .string)
        #expect(!second.isOwned(on: pasteboard))
    }

    @MainActor
    @Test func foregroundPasteTransactionsAcquireInFIFOOrder() async {
        let coordinator = ForegroundPasteTransactionCoordinator()
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()
        var acquired: [String] = []

        await coordinator.acquire(firstID)
        let second = Task { @MainActor in
            await coordinator.acquire(secondID)
            acquired.append("second")
        }
        for _ in 0..<20 {
            if coordinator.waitingCount == 1 { break }
            await Task.yield()
        }
        #expect(coordinator.waitingCount == 1)
        let third = Task { @MainActor in
            await coordinator.acquire(thirdID)
            acquired.append("third")
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(acquired.isEmpty)
        #expect(coordinator.waitingCount == 2)

        coordinator.release(firstID)
        await second.value
        #expect(acquired == ["second"])
        #expect(coordinator.activeLeaseID == secondID)

        coordinator.release(secondID)
        await third.value
        #expect(acquired == ["second", "third"])
        #expect(coordinator.activeLeaseID == thirdID)
        coordinator.release(thirdID)
        #expect(coordinator.activeLeaseID == nil)
    }

    @Test func foregroundPasteChecksExactLeaseBeforeEveryIrreversibleKeyBoundary() throws {
        let source = try repositorySource("VoiceInk/Paste/CursorPaster.swift")
        let sequence = try repositorySource("VoiceInk/Paste/ForegroundKeyboardSequence.swift")
        let commandLease = try #require(sequence.range(of: "ownsClipboard(\"beforeCommandDown\")"))
        let commandDown = try #require(sequence.range(of: "emit(cmdDown)"))
        let vLease = try #require(sequence.range(of: "ownsClipboard(\"beforeVDown\")"))
        let vDown = try #require(sequence.range(of: "emit(vDown)"))
        #expect(commandLease.lowerBound < commandDown.lowerBound)
        #expect(commandDown.lowerBound < vLease.lowerBound)
        #expect(vLease.lowerBound < vDown.lowerBound)
        #expect(sequence.contains("emit(cmdUp)"))
        #expect(source.contains("ForegroundKeyboardSequence.commandV(canPost: canPost, ownsClipboard:"))
        #expect(source.contains("logPasteboardOwnership(lease, on: pasteboard, boundary: boundary)"))

        let transactionStart = try #require(source.range(
            of: "    private static func performPasteSession("
        ))
        let transactionEnd = try #require(source.range(
            of: "    static func preparePasteboardLease("
        ))
        let transactionBody = String(source[
            transactionStart.lowerBound..<transactionEnd.lowerBound
        ])
        #expect(transactionBody.contains("foregroundPasteCoordinator.acquire"))
        #expect(transactionBody.contains("foregroundPasteCoordinator.release"))
        #expect(transactionBody.contains("maximumClipboardLeaseAttempts"))
        #expect(transactionBody.contains("sessionID: sessionID"))
    }

    @Test func enhancementHasNoAmbientReadOnStartOrRetry() throws {
        let paths = ["Transcription/Engine/VoiceInkEngine", "Transcription/Engine/RecordingSession",
            "Transcription/Engine/TranscriptionPipeline", "Services/AIEnhancement/AIEnhancementService",
            "Services/ScreenCaptureService", "Modes/ModeRuntimeConfiguration", "Modes/ModeConfig",
            "Modes/ModeConfigFormView", "Modes/StarterModeTemplate", "Modes/StarterModeFactory",
            "Models/AIPrompts", "Models/PromptTemplates"]
        let production = try paths.map { try repositorySource("VoiceInk/" + $0 + ".swift") }.joined()
        for token in ["RecordingContextCaptureService", "RecordingContextSnapshot", "retryContextSnapshot",
                      "SelectedTextService", "captureAndExtractText", "contextAwarenessRow",
                      "useClipboardContext", "useSelectedTextContext", "useScreenCapture", "lastCapturedClipboard",
                      "CURRENTLY_SELECTED_TEXT", "CLIPBOARD_CONTEXT", "CURRENT_WINDOW_CONTEXT"] {
            #expect(!production.contains(token), "Ambient source still connected: \(token)")
        }
        let service = try repositorySource("VoiceInk/Services/AIEnhancement/AIEnhancementService.swift")
        #expect(!service.contains("NSPasteboard") && !service.contains("AXUIElement"))
        #expect(service.contains("prompt.finalPromptText + customVocabularySection"))
        #expect(production.contains("referencesForEditedSpeech()"))
    }

    @Test func liveTraceAllowsOnlyPrivacySafePasteboardLeaseMetadata() throws {
        let source = try repositorySource(
            ".agents/skills/learnings/scripts/live-delivery-trace.sh"
        )
        #expect(source.contains("Foreground pasteboard transaction"))
        #expect(source.contains("Foreground pasteboard lease"))
        #expect(!source.contains("expectedText"))
    }

    @MainActor
    @Test func deliveryLeaseMakesANewerCaptureHandshakeWaitWithoutLosingItsReservation() async {
        let barrier = ActiveRecordingDeliveryBarrier()
        let deliveryID = UUID()
        let reservationID = UUID()
        let state = TranscriptionQueueTestState()

        let deliveryAcquired = await barrier.acquireDelivery(owner: deliveryID) { true }
        #expect(deliveryAcquired)
        barrier.beginCapture(owner: reservationID)
        #expect(barrier.hasCaptureWaitingBehindDelivery)
        let startWaiter = Task { @MainActor in
            let canStart = await barrier.waitUntilCaptureMayStart { true }
            state.events.append("start:\(canStart)")
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)
        #expect(barrier.activeCaptureOwners == [reservationID])
        #expect(barrier.activeDeliveryOwners == [deliveryID])

        barrier.releaseDelivery(owner: deliveryID)
        await startWaiter.value
        #expect(state.events == ["start:true"])
        #expect(barrier.activeCaptureOwners == [reservationID])
        #expect(!barrier.hasCaptureWaitingBehindDelivery)
        barrier.endCapture(owner: reservationID)
    }

    @MainActor
    @Test func canceledOlderJobCanLeaveBarrierWithoutEndingNewerRecording() async {
        let barrier = ActiveRecordingDeliveryBarrier()
        let activeRecordingID = UUID()
        let state = TranscriptionQueueTestState()
        var shouldContinueWaiting = true

        barrier.beginCapture(owner: activeRecordingID)
        let waiter = Task { @MainActor in
            let acquired = await barrier.acquireDelivery(
                owner: UUID()
            ) {
                shouldContinueWaiting
            }
            state.events.append("canceled:\(acquired)")
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(state.events.isEmpty)

        shouldContinueWaiting = false
        barrier.notifyStateChange()
        await waiter.value
        #expect(state.events == ["canceled:false"])
        #expect(barrier.isDeliveryBlocked)
        #expect(barrier.activeCaptureOwners == [activeRecordingID])

        barrier.endCapture(owner: activeRecordingID)
    }

    @MainActor
    @Test func resetWakesADeferredDeliveryAndInvalidatesItsRealJobPredicate() async throws {
        let barrier = ActiveRecordingDeliveryBarrier()
        var registry = TranscriptionJobRegistry()
        let activeRecordingID = UUID()
        let registeredIdentity = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/deferred-reset.wav")
        )
        let identity = try #require(registeredIdentity)

        barrier.beginCapture(owner: activeRecordingID)
        let waiter = Task { @MainActor in
            await barrier.acquireDelivery(owner: identity.transcriptionID) {
                registry.contains(identity)
            }
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(barrier.isDeliveryBlocked)

        registry.invalidateAll()
        barrier.reset()

        let acquiredAfterReset = await waiter.value
        #expect(acquiredAfterReset == false)
        #expect(barrier.activeCaptureOwners.isEmpty)
        #expect(barrier.activeDeliveryOwners.isEmpty)
    }

    @MainActor
    @Test func resetCancelsADeferredStartReservationWithoutStartingCapture() async throws {
        let barrier = ActiveRecordingDeliveryBarrier()
        var reservation = RecordingStartReservation()
        let reservedRequestID = reservation.reserve()
        let requestID = try #require(reservedRequestID)
        let deliveryID = UUID()
        var isResetting = false

        let deliveryAcquired = await barrier.acquireDelivery(
            owner: deliveryID
        ) { true }
        #expect(deliveryAcquired)
        barrier.beginCapture(owner: requestID)
        let waiter = Task { @MainActor in
            await barrier.waitUntilCaptureMayStart {
                reservation.pendingID == requestID && !isResetting
            }
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(barrier.isCaptureStartBlocked)

        isResetting = true
        reservation.invalidate()
        barrier.reset()

        let startedAfterReset = await waiter.value
        #expect(startedAfterReset == false)
        #expect(reservation.pendingID == nil)
        #expect(barrier.activeCaptureOwners.isEmpty)
        #expect(barrier.activeDeliveryOwners.isEmpty)
    }

    @MainActor
    @Test func captureTransferFailsClosedWithoutItsReservationOwner() {
        let barrier = ActiveRecordingDeliveryBarrier()
        let unrelatedOwner = UUID()
        let missingReservation = UUID()
        let sessionID = UUID()

        barrier.beginCapture(owner: unrelatedOwner)

        #expect(!barrier.transferCapture(
            from: missingReservation,
            to: sessionID
        ))
        #expect(barrier.activeCaptureOwners == [unrelatedOwner])
        #expect(!barrier.activeCaptureOwners.contains(sessionID))
    }

    @Test func primaryNextAndMidStartCancellationShareCaptureReleaseContract() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let engineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        let shortcutSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Shortcuts/RecordingShortcutManager.swift"
            ),
            encoding: .utf8
        )

        let midStartCancel = try #require(engineSource.range(
            of: "if let active = activeRecordingSession, active.liveRecordingState == .starting"
        ))
        let commonStop = try #require(engineSource.range(
            of: "if let active = activeRecordingSession {",
            range: midStartCancel.upperBound..<engineSource.endIndex
        ))
        let commonRelease = try #require(engineSource.range(
            of: "activeRecordingDeliveryBarrier.endCapture(owner: active.id)",
            range: commonStop.upperBound..<engineSource.endIndex
        ))
        let commonQueueDrain = try #require(engineSource.range(
            of: "reportUnresolvedPrimaryAutoSendIfQueueDrained()",
            range: commonRelease.upperBound..<engineSource.endIndex
        ))
        let routeSwitch = try #require(engineSource.range(
            of: "switch stopPasteDestination",
            range: commonQueueDrain.upperBound..<engineSource.endIndex
        ))
        let enqueue = try #require(engineSource.range(
            of: "enqueueTranscription(for: active, transcription: transcription)",
            range: routeSwitch.upperBound..<engineSource.endIndex
        ))
        let startBranch = try #require(engineSource.range(
            of: "// ── START branch",
            range: enqueue.upperBound..<engineSource.endIndex
        ))
        let cancelRecordingCase = try #require(engineSource.range(
            of: "case .recording:",
            range: startBranch.upperBound..<engineSource.endIndex
        ))
        let delegatedRelease = try #require(engineSource.range(
            of: "activeRecordingDeliveryBarrier.endCapture(owner: session.id)",
            range: cancelRecordingCase.upperBound..<engineSource.endIndex
        ))

        #expect(commonStop.lowerBound < commonRelease.lowerBound)
        #expect(commonRelease.lowerBound < commonQueueDrain.lowerBound)
        #expect(commonQueueDrain.lowerBound < routeSwitch.lowerBound)
        #expect(routeSwitch.lowerBound < enqueue.lowerBound)
        #expect(enqueue.lowerBound < startBranch.lowerBound)
        #expect(cancelRecordingCase.lowerBound < delegatedRelease.lowerBound)
        #expect(shortcutSource.contains(
            "stopPasteDestination: .recordingStart"
        ))
    }

    @Test func normalDeliveryLeaseBeginsAfterTargetFreezeAndBeforeSideEffects() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
            ),
            encoding: .utf8
        )
        let clipboardOnly = try #require(source.range(
            of: "if completionDispositionNow == .clipboardOnly"
        ))
        let pasteTarget = try #require(source.range(
            of: "let pasteTargetForDelivery = await resolvePasteTarget()",
            range: clipboardOnly.upperBound..<source.endIndex
        ))
        let leasePolicy = try #require(source.range(
            of: "let deliveryLeasePolicy: TranscriptionDeliveryLeasePolicy =",
            range: pasteTarget.upperBound..<source.endIndex
        ))
        let lease = try #require(source.range(
            of: "guard await acquireDeliveryLease(deliveryLeasePolicy)",
            range: leasePolicy.upperBound..<source.endIndex
        ))
        let delivery = try #require(source.range(
            of: "await delivery.deliver(",
            range: lease.upperBound..<source.endIndex
        ))
        let guardedBody = source[leasePolicy.lowerBound..<delivery.lowerBound]

        #expect(clipboardOnly.lowerBound < pasteTarget.lowerBound)
        #expect(pasteTarget.lowerBound < leasePolicy.lowerBound)
        #expect(leasePolicy.lowerBound < lease.lowerBound)
        #expect(lease.lowerBound < delivery.lowerBound)
        #expect(guardedBody.contains("defer { releaseDeliveryLease() }"))
        #expect(guardedBody.contains("if shouldCancel()"))
        #expect(guardedBody.contains("guard isDeliveryAuthorized()"))
        #expect(guardedBody.contains(".primaryPasteDuringCapture"))
        #expect(guardedBody.contains("pasteTargetForDelivery.destination == .primaryCurrentInput"))
        #expect(guardedBody.contains("outputForPasteTarget.outputMode == .paste"))
    }

    @Test func transcriptionJobRegistryBindsUniqueSessionTranscriptionAndAudio() throws {
        var registry = TranscriptionJobRegistry()
        let sessionA = UUID()
        let transcriptionA = UUID()
        let audioA = URL(fileURLWithPath: "/tmp/session-a.wav")
        let registeredA = registry.register(
            recordingSessionID: sessionA,
            transcriptionID: transcriptionA,
            audioURL: audioA
        )
        let identityA = try #require(registeredA)

        #expect(identityA.enqueueSequence == 1)
        #expect(registry.contains(identityA))
        let duplicateSession = registry.register(
            recordingSessionID: sessionA,
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/other.wav")
        )
        #expect(duplicateSession == nil)
        let duplicateTranscription = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: transcriptionA,
            audioURL: URL(fileURLWithPath: "/tmp/other.wav")
        )
        #expect(duplicateTranscription == nil)
        let duplicateAudio = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: audioA
        )
        #expect(duplicateAudio == nil)

        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-b.wav")
        )
        let identityB = try #require(registeredB)
        #expect(identityB.enqueueSequence == 2)
        #expect(identityB.recordingSessionID != identityA.recordingSessionID)
        #expect(identityB.transcriptionID != identityA.transcriptionID)
        #expect(identityB.audioURL != identityA.audioURL)
    }

    @Test func transcriptionJobRegistryResetInvalidatesOnlyOldGeneration() throws {
        var registry = TranscriptionJobRegistry()
        let registeredA = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-a.wav")
        )
        let identityA = try #require(registeredA)

        registry.invalidateAll()
        #expect(!registry.contains(identityA))

        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-b.wav")
        )
        let identityB = try #require(registeredB)
        #expect(identityB.generation == identityA.generation + 1)
        #expect(identityB.enqueueSequence == identityA.enqueueSequence + 1)
        #expect(registry.contains(identityB))
    }

    @Test func transcriptionJobRegistryReturnsEveryNewerIdentityInFIFOOrder() throws {
        var registry = TranscriptionJobRegistry()
        var identities: [TranscriptionJobIdentity] = []
        for index in 0..<3 {
            let registered = registry.register(
                recordingSessionID: UUID(),
                transcriptionID: UUID(),
                audioURL: URL(fileURLWithPath: "/tmp/primary-queue-\(index).wav")
            )
            identities.append(try #require(registered))
        }

        #expect(registry.newerIdentities(after: identities[0]) == [
            identities[1], identities[2],
        ])
        registry.remove(identities[1])
        #expect(registry.newerIdentities(after: identities[0]) == [
            identities[2],
        ])

        registry.invalidateAll()
        #expect(registry.newerIdentities(after: identities[0]).isEmpty)
        #expect(registry.newerIdentities(after: TranscriptionJobIdentity(
            generation: 999,
            enqueueSequence: 999,
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/not-registered.wav")
        )).isEmpty)
    }

    @Test func twoQueuedPrimaryPastesGiveAutoSendOnlyToTheTail() {
        let first = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 2,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )
        let tail = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: []
        )

        #expect(first.originalKey == .enter)
        #expect(first.effectiveKey == .none)
        #expect(first.isSuppressed)
        #expect(first.queuedTailSequence == 2)
        #expect(first.consecutiveSuccessorCount == 1)
        #expect(tail.effectiveKey == .enter)
        #expect(!tail.isSuppressed)
    }

    @Test func aPendingRecordingStartSuppressesTheOlderPrimaryReturn() {
        let resolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [],
            newerRecordingStartPending: true
        )

        #expect(resolution.originalKey == .enter)
        #expect(resolution.effectiveKey == .none)
        #expect(resolution.isQueuedSuppression)
        #expect(resolution.suppressionReason == .pendingRecordingStart)
        #expect(resolution.queuedTailSequence == nil)
        #expect(resolution.consecutiveSuccessorCount == 0)
    }

    @MainActor
    @Test func anyActiveCaptureOwnerCountsAsContinuationIntentAtReturnBoundary() async {
        let barrier = ActiveRecordingDeliveryBarrier()
        let newerStartID = UUID()
        let trackerSequence: UInt64 = 41
        var tracker = PrimaryQueuedAutoSendTracker()

        barrier.beginCapture(owner: newerStartID)

        let resolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [],
            // Match the production expression exactly. An already-started newer
            // capture is just as much continuation intent as a reservation waiting
            // behind a short older paste lease.
            newerRecordingStartPending: barrier.isDeliveryBlocked
        )
        tracker.observeSuccessfulPrimaryPaste(
            sequence: trackerSequence,
            resolution: resolution
        )

        #expect(resolution.suppressionReason == .pendingRecordingStart)
        #expect(tracker.suppressedSequences == [trackerSequence])
        #expect(tracker.takeUnresolvedIfQueueDrained(
            hasOutstandingSuccessor: barrier.isDeliveryBlocked
        ).isEmpty)

        barrier.endCapture(owner: newerStartID)
    }

    @MainActor
    @Test func serialQueueDrainsTwentyFourRegisteredJobsAfterOneRecordedFailure() async throws {
        let barrier = ActiveRecordingDeliveryBarrier()
        let state = TranscriptionQueueTestState()
        let queue = SerialTranscriptionJobQueue()
        let cycleCount = 24
        let failedIndex = 9

        for index in 0..<cycleCount {
            let cycleIndex = index
            let reservationID = UUID()
            let recordingSessionID = UUID()
            barrier.beginCapture(owner: reservationID)
            #expect(barrier.transferCapture(
                from: reservationID,
                to: recordingSessionID
            ))
            barrier.endCapture(owner: recordingSessionID)

            let registered = state.registry.register(
                recordingSessionID: recordingSessionID,
                transcriptionID: UUID(),
                audioURL: URL(fileURLWithPath: "/tmp/repeated-primary-\(index).wav")
            )
            let identity = try #require(registered)
            state.currentIdentities.insert(identity)
            queue.enqueue(
                identity,
                isCurrent: { state.currentIdentities.contains($0) },
                onDiscard: { discarded in
                    state.events.append("discard:\(discarded.enqueueSequence)")
                },
                operation: { running in
                    let acquired = await barrier.acquireDelivery(
                        owner: running.transcriptionID,
                        policy: .primaryPasteDuringCapture
                    ) { state.currentIdentities.contains(running) }
                    #expect(acquired)
                    defer {
                        barrier.releaseDelivery(owner: running.transcriptionID)
                        state.currentIdentities.remove(running)
                        state.registry.remove(running)
                    }
                    state.events.append(
                        cycleIndex == failedIndex
                            ? "failed:\(cycleIndex)"
                            : "delivered:\(cycleIndex)"
                    )
                }
            )
        }

        await queue.waitUntilIdle()
        #expect(state.events.count == cycleCount)
        #expect(state.events[failedIndex] == "failed:\(failedIndex)")
        #expect(state.events[(failedIndex + 1)...].first == "delivered:\(failedIndex + 1)")
        #expect(!state.events.contains(where: { $0.hasPrefix("discard:") }))
        #expect(state.registry.isEmpty)
        #expect(state.currentIdentities.isEmpty)
        #expect(barrier.activeCaptureOwners.isEmpty)
        #expect(barrier.activeDeliveryOwners.isEmpty)
    }

    @Test func startTransferFailureReleasesReservationAndPanelLossIsObservable() throws {
        let engineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
        )
        let transferStart = try #require(engineSource.range(
            of: "guard activeRecordingDeliveryBarrier.transferCapture("
        ))
        let transferEnd = try #require(engineSource.range(
            of: "        // Born .recording",
            range: transferStart.upperBound..<engineSource.endIndex
        ))
        let transferFailure = engineSource[
            transferStart.lowerBound..<transferEnd.lowerBound
        ]
        #expect(transferFailure.contains(
            "activeRecordingDeliveryBarrier.endCapture(owner: startRequestID)"
        ))
        #expect(transferFailure.contains(
            "capture ownership transfer refused"
        ))

        let abortStart = try #require(engineSource.range(
            of: "if RecorderPanelLifecyclePolicy.shouldReportUnexpectedStartupAbort("
        ))
        let abortEnd = try #require(engineSource.range(
            of: "            session.liveRecordingState = .recording",
            range: abortStart.upperBound..<engineSource.endIndex
        ))
        let abortBody = engineSource[
            abortStart.lowerBound..<abortEnd.lowerBound
        ]
        let repair = try #require(abortBody.range(of: "self.recorderUIManager?.restoreRecordingPanel()"))
        let recheck = try #require(abortBody.range(of: "guard session.startID == startID, self.activeRecordingSession === session"))
        let retain = try #require(abortBody.range(of: "await self.cancelSession(session)"))
        #expect(repair.lowerBound < recheck.lowerBound && recheck.lowerBound < retain.lowerBound)
        #expect(abortBody.contains("vippLog.fault"))
        #expect(!abortBody.contains("discardUnusableRecordingAndJournal"))
        let manager = try repositorySource("VoiceInk/Transcription/Engine/RecorderUIManager.swift")
        #expect(manager.contains("Recording stopped before startup completed"))
    }

    @Test func openAICompletedResponseSeparatesEmptyTextFromMalformedPayload() throws {
        for text in ["", " \n ", "Recognized speech"] {
            let data = try JSONSerialization.data(withJSONObject: ["text": text])
            #expect(try OpenAICompletedAudioTranscriber.decodeCompletedResponse(data) == text)
        }
        for malformed in ["{}", "{\"text\":null}", "{\"text\":42}", "{\"error\":{\"message\":\"failure\"}}", "invalid JSON"] {
            #expect(throws: DecodingError.self) {
                try OpenAICompletedAudioTranscriber.decodeCompletedResponse(Data(malformed.utf8))
            }
        }
    }

    @Test func providerFailureRecoveryDistinguishesSilentExitAudioAndHUDText() {
        #expect(TranscriptionFailureRecoveryDisposition.resolve(
            shouldSuppressFailureNotification: true,
            textCandidates: ["already visible"]
        ) == .silentNoDeliveryFailure)
        #expect(TranscriptionFailureRecoveryDisposition.resolve(
            shouldSuppressFailureNotification: false,
            textCandidates: [nil, "  "]
        ) == .retainAudioOnly)
        #expect(TranscriptionFailureRecoveryDisposition.resolve(
            shouldSuppressFailureNotification: false,
            textCandidates: [nil, "  recover these words  "]
        ) == .retainAudioAndText("recover these words"))
    }

    @Test func providerFailureWarningIsSilentForCancelAndClipboardOnly() throws {
        let pipelineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
        )

        #expect(pipelineSource.contains(
            "shouldSuppressFailureNotification: shouldCancel()\n" +
            "                    || completionDispositionNow == .clipboardOnly"
        ))
    }

    @Test func openAIRecoveryTelemetryIsAllowlistedWithoutTranscriptContents() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                ".agents/skills/learnings/scripts/live-delivery-trace.sh"
            ),
            encoding: .utf8
        )
        #expect(script.contains("category == \"OpenAIStreamingProvider\""))
        #expect(script.contains("OpenAI completion recovered same-item delta"))
    }

    @Test func threeQueuedPrimaryPastesGiveAutoSendOnlyToTheNewestTail() {
        let first = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .commandEnter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 2,
                    isEligiblePrimaryPaste: true
                ),
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 3,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )
        let second = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .shiftEnter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 3,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )
        let third = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .commandEnter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: []
        )

        #expect(first.effectiveKey == .none)
        #expect(first.queuedTailSequence == 3)
        #expect(first.consecutiveSuccessorCount == 2)
        #expect(second.effectiveKey == .none)
        #expect(second.queuedTailSequence == 3)
        #expect(third.effectiveKey == .commandEnter)
    }

    @Test func registryAndPolicyProduceFIFOAutoSendSequenceForABC() throws {
        var registry = TranscriptionJobRegistry()
        var identities: [TranscriptionJobIdentity] = []
        for index in 0..<3 {
            let registered = registry.register(
                recordingSessionID: UUID(),
                transcriptionID: UUID(),
                audioURL: URL(fileURLWithPath: "/tmp/queue-integration-\(index).wav")
            )
            identities.append(try #require(registered))
        }

        var effectiveKeys: [AutoSendKey] = []
        for identity in identities {
            let successors = registry.newerIdentities(after: identity).map {
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: $0.enqueueSequence,
                    isEligiblePrimaryPaste: true
                )
            }
            effectiveKeys.append(PrimaryQueuedAutoSendPolicy.resolve(
                originalKey: .enter,
                currentIsEligiblePrimaryPaste: true,
                newerCandidates: successors
            ).effectiveKey)
            registry.remove(identity)
        }

        #expect(effectiveKeys == [.none, .none, .enter])
        #expect(registry.isEmpty)
    }

    @Test func manyRepeatedPrimaryCyclesGiveExactlyOneAutoSendToTheTail() throws {
        var registry = TranscriptionJobRegistry()
        var identities: [TranscriptionJobIdentity] = []
        for index in 0..<32 {
            let registered = registry.register(
                recordingSessionID: UUID(),
                transcriptionID: UUID(),
                audioURL: URL(fileURLWithPath: "/tmp/primary-cohort-\(index).wav")
            )
            identities.append(try #require(registered))
        }

        var issuedSequences: [UInt64] = []
        for identity in identities {
            let successors = registry.newerIdentities(after: identity).map {
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: $0.enqueueSequence,
                    isEligiblePrimaryPaste: true
                )
            }
            let resolution = PrimaryQueuedAutoSendPolicy.resolve(
                originalKey: .enter,
                currentIsEligiblePrimaryPaste: true,
                newerCandidates: successors
            )
            if resolution.effectiveKey == .enter {
                issuedSequences.append(identity.enqueueSequence)
            }
            registry.remove(identity)
        }

        let tail = try #require(identities.last)
        #expect(issuedSequences == [tail.enqueueSequence])
        #expect(registry.isEmpty)
    }

    @Test func queuedPrimaryPolicyPreservesSingleAndDisabledAutoSend() {
        let single = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .shiftEnter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: []
        )
        let disabled = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .none,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 2,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )

        #expect(single == .unchanged(.shiftEnter))
        #expect(disabled.originalKey == .none)
        #expect(disabled.effectiveKey == .none)
        #expect(!disabled.isSuppressed)
        #expect(disabled.queuedTailSequence == 2)
        #expect(disabled.consecutiveSuccessorCount == 1)
    }

    @Test func unrelatedOrCanceledSuccessorBreaksPrimaryAutoSendCohort() {
        let exactNextOrCanceledSuccessor = PrimaryQueuedAutoSendCandidate(
            enqueueSequence: 2,
            isEligiblePrimaryPaste: false
        )
        let laterPrimary = PrimaryQueuedAutoSendCandidate(
            enqueueSequence: 3,
            isEligiblePrimaryPaste: true
        )
        let resolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [exactNextOrCanceledSuccessor, laterPrimary],
            newerRecordingStartPending: true
        )

        // Never skip across a Next route, cancellation, failed/reset lineage,
        // clipboard-only exit, raw mode, response, command, or assistant flow.
        #expect(resolution == .unchanged(.enter))
    }

    @Test func ineligibleCurrentDeliveryCanNeverSuppressItsAutoSend() {
        let resolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .commandEnter,
            currentIsEligiblePrimaryPaste: false,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 2,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )

        #expect(resolution == .unchanged(.commandEnter))
    }

    @Test func queuedPrimaryTrackerClearsWhenALaterPrimaryAutoSendActuallyPosts() {
        var tracker = PrimaryQueuedAutoSendTracker()
        let firstResolution = PrimaryQueuedAutoSendPolicy.resolve(
            originalKey: .enter,
            currentIsEligiblePrimaryPaste: true,
            newerCandidates: [
                PrimaryQueuedAutoSendCandidate(
                    enqueueSequence: 2,
                    isEligiblePrimaryPaste: true
                ),
            ]
        )
        tracker.observeSuccessfulPrimaryPaste(
            sequence: 1,
            resolution: firstResolution
        )
        #expect(tracker.suppressedSequences == [1])
        #expect(tracker.expectedTailSequence == 2)

        // Sequence 2 may cancel or retarget and never reach Primary. If a later
        // Primary sequence 3 successfully posts Return, it is the only evidence that
        // the outstanding queue cohort received a real submission action.
        tracker.observePrimaryAutoSendIssued(sequence: 3)
        #expect(tracker.suppressedSequences.isEmpty)
        #expect(tracker.expectedTailSequence == nil)
    }

    @Test func cancellationDuringPrimaryPasteSettlementSuppressesReturn() {
        let resolution = PrimaryQueuedAutoSendResolution.canceledCurrent(.enter)

        #expect(resolution.originalKey == .enter)
        #expect(resolution.effectiveKey == .none)
        #expect(resolution.isSuppressed)
        #expect(!resolution.isQueuedSuppression)
        #expect(resolution.suppressionReason == .currentCanceled)
        #expect(resolution.queuedTailSequence == nil)
    }

    @Test func queuedPrimaryTrackerSurfacesOrphanOnlyAfterRegistryDrains() {
        var tracker = PrimaryQueuedAutoSendTracker()
        tracker.observeSuccessfulPrimaryPaste(
            sequence: 10,
            resolution: PrimaryQueuedAutoSendResolution(
                originalKey: .commandEnter,
                effectiveKey: .none,
                queuedTailSequence: 12,
                consecutiveSuccessorCount: 2,
                suppressionReason: .queuedSuccessor
            )
        )

        #expect(tracker.takeUnresolvedIfQueueDrained(
            hasOutstandingSuccessor: true
        ).isEmpty)
        #expect(tracker.takeUnresolvedIfQueueDrained(
            hasOutstandingSuccessor: false
        ) == [10])
        #expect(tracker.takeUnresolvedIfQueueDrained(
            hasOutstandingSuccessor: false
        ).isEmpty)
    }

    @Test func primaryQueuePolicyResolvesAtTheLastPrimaryReturnBoundaryOnly() throws {
        let pipelineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
        )
        let deliverySource = try repositorySource(
            "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
        )
        let engineSource = try repositorySource(
            "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
        )
        let lease = try #require(pipelineSource.range(
            of: "guard await acquireDeliveryLease(deliveryLeasePolicy)"
        ))
        let threadedResolver = try #require(pipelineSource.range(
            of: "resolveQueuedPrimaryAutoSend: { key in",
            range: lease.upperBound..<pipelineSource.endIndex
        ))
        let deliver = try #require(pipelineSource.range(
            of: "await delivery.deliver(",
            range: lease.upperBound..<pipelineSource.endIndex
        ))

        #expect(lease.lowerBound < deliver.lowerBound)
        #expect(deliver.lowerBound < threadedResolver.lowerBound)

        let primaryStart = try #require(deliverySource.range(
            of: "    private func deliverPrimaryToCurrentSystemInput("
        ))
        let exactStart = try #require(deliverySource.range(
            of: "    private func deliverToBackgroundExactInput(",
            range: primaryStart.upperBound..<deliverySource.endIndex
        ))
        let primaryBody = deliverySource[
            primaryStart.lowerBound..<exactStart.lowerBound
        ]
        let pastePosted = try #require(primaryBody.range(
            of: "await CursorPaster.pasteAtCursorAndWaitUntilPosted(pastedText)"
        ))
        let queuePolicy = try #require(primaryBody.range(
            of: "let queuedAutoSend = resolveQueuedAutoSend(autoSendKey)",
            range: pastePosted.upperBound..<primaryBody.endIndex
        ))
        let returnPost = try #require(primaryBody.range(
            of: "CursorPaster.performAutoSend(",
            range: queuePolicy.upperBound..<primaryBody.endIndex
        ))
        #expect(pastePosted.lowerBound < queuePolicy.lowerBound)
        let settle = try #require(primaryBody.range(of: "Self.primaryCurrentInputSettleNanoseconds"))
        #expect(pastePosted.lowerBound < settle.lowerBound && settle.lowerBound < queuePolicy.lowerBound)
        #expect(queuePolicy.lowerBound < returnPost.lowerBound)
        #expect(primaryBody.contains(
            "auto-send deferred because a newer recording exists"
        ))
        #expect(primaryBody.contains(
            "auto-send skipped because this session was canceled"
        ))
        let issuedCallback = try #require(primaryBody.range(
            of: "onQueuedAutoSendIssued()",
            range: returnPost.upperBound..<primaryBody.endIndex
        ))
        #expect(returnPost.lowerBound < issuedCallback.lowerBound)

        let exactBody = deliverySource[
            exactStart.lowerBound..<deliverySource.endIndex
        ]
        #expect(!exactBody.contains("resolveQueuedAutoSend"))
        #expect(!exactBody.contains("queued Primary tail"))
        #expect(engineSource.contains(
            "session.pasteTarget.destination == .primaryCurrentInput"
        ))
        #expect(engineSource.contains(
            "session.completionDisposition == .normalDelivery"
        ))
        #expect(engineSource.contains("!session.skipPostProcessing"))
        #expect(engineSource.contains("!session.useCase.isAssistantFollowUp"))
        #expect(engineSource.contains(
            ").outputMode == .paste"
        ))
        #expect(engineSource.contains(
            "return .canceledCurrent(originalKey)"
        ))
        #expect(engineSource.contains(
            "newerRecordingStartPending: activeRecordingDeliveryBarrier"
        ))
        #expect(engineSource.contains(
            ".isDeliveryBlocked"
        ))

        let warningStart = try #require(engineSource.range(
            of: "    private func reportUnresolvedPrimaryAutoSendIfQueueDrained()"
        ))
        let dispatchStart = try #require(engineSource.range(
            of: "    // MARK: - Pipeline Dispatch",
            range: warningStart.upperBound..<engineSource.endIndex
        ))
        let warningBody = engineSource[
            warningStart.lowerBound..<dispatchStart.lowerBound
        ]
        #expect(warningBody.contains("compensatingReturn=false"))
        #expect(warningBody.contains("type: .warning"))
        #expect(warningBody.contains(
            "activeRecordingDeliveryBarrier.isDeliveryBlocked"
        ))
        #expect(!warningBody.contains("performAutoSend"))
        #expect(!warningBody.contains("CGEvent"))

        let queueRemoval = try #require(engineSource.range(
            of: "self.transcriptionJobRegistry.remove(identity)"
        ))
        let drainReport = try #require(engineSource.range(
            of: "self.reportUnresolvedPrimaryAutoSendIfQueueDrained()",
            range: queueRemoval.upperBound..<engineSource.endIndex
        ))
        #expect(queueRemoval.lowerBound < drainReport.lowerBound)
    }

    @MainActor
    @Test func serialQueueKeepsInjectedResultsBoundToFIFOJobIdentity() async throws {
        var registry = TranscriptionJobRegistry()
        let registeredA = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-a.wav")
        )
        let identityA = try #require(registeredA)
        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-b.wav")
        )
        let identityB = try #require(registeredB)
        let injectedResults = [
            identityA.transcriptionID: "result-a",
            identityB.transcriptionID: "result-b",
        ]
        let state = TranscriptionQueueTestState()
        state.currentIdentities = [identityA, identityB]
        let queue = SerialTranscriptionJobQueue()

        for identity in [identityA, identityB] {
            queue.enqueue(
                identity,
                isCurrent: { state.currentIdentities.contains($0) },
                onDiscard: { discarded in
                    state.events.append("discard:\(discarded.audioURL.lastPathComponent)")
                },
                operation: { running in
                    let result = injectedResults[running.transcriptionID] ?? "missing"
                    state.events.append("\(running.audioURL.lastPathComponent):\(result)")
                }
            )
        }

        await queue.waitUntilIdle()
        #expect(state.events == [
            "session-a.wav:result-a",
            "session-b.wav:result-b",
        ])
    }

    @MainActor
    @Test func eagerStreamingFinalsMayFinishInReverseButDeliverInRecordingOrder() async throws {
        var registry = TranscriptionJobRegistry()
        let registeredA = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/rapid-a.wav")
        )
        let identityA = try #require(registeredA)
        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/rapid-b.wav")
        )
        let identityB = try #require(registeredB)
        let finalizerA = TranscriptionFinalizationTask()
        let finalizerB = TranscriptionFinalizationTask()
        let gateA = TranscriptionQueueTestGate()
        let gateB = TranscriptionQueueTestGate()
        let state = TranscriptionQueueTestState()
        state.currentIdentities = [identityA, identityB]

        #expect(finalizerA.begin(audioURL: identityA.audioURL) { _ in
            state.events.append("provider-start:a")
            await gateA.wait()
            state.events.append("provider-finish:a")
            return "result-a"
        })
        #expect(finalizerB.begin(audioURL: identityB.audioURL) { _ in
            state.events.append("provider-start:b")
            await gateB.wait()
            state.events.append("provider-finish:b")
            return "result-b"
        })

        while state.events.filter({ $0.hasPrefix("provider-start:") }).count < 2 {
            await Task.yield()
        }

        let queue = SerialTranscriptionJobQueue()
        queue.enqueue(
            identityA,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { _ in Issue.record("A must remain current") },
            operation: { running in
                let result = try? await finalizerA.value(
                    audioURL: running.audioURL,
                    operation: { _ in
                        Issue.record("A finalization must not run twice")
                        return "duplicate-a"
                    }
                )
                state.events.append("deliver:a:\(result ?? "error")")
            }
        )
        queue.enqueue(
            identityB,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { _ in Issue.record("B must remain current") },
            operation: { running in
                let result = try? await finalizerB.value(
                    audioURL: running.audioURL,
                    operation: { _ in
                        Issue.record("B finalization must not run twice")
                        return "duplicate-b"
                    }
                )
                state.events.append("deliver:b:\(result ?? "error")")
            }
        )

        // B can finish its provider work while A is still finalizing, but FIFO
        // delivery must not paste B first or bind B's text to A's identity.
        await gateB.open()
        for _ in 0..<20 {
            await Task.yield()
        }
        #expect(state.events.contains("provider-finish:b"))
        #expect(!state.events.contains(where: { $0.hasPrefix("deliver:") }))

        await gateA.open()
        await queue.waitUntilIdle()
        #expect(state.events.filter({ $0.hasPrefix("deliver:") }) == [
            "deliver:a:result-a",
            "deliver:b:result-b",
        ])
    }

    @MainActor
    @Test func streamingFinalizationIsOneShotAndRejectsAnotherAudioFile() async throws {
        let finalizer = TranscriptionFinalizationTask()
        let audioA = URL(fileURLWithPath: "/tmp/one-shot-a.wav")
        let audioB = URL(fileURLWithPath: "/tmp/one-shot-b.wav")
        var operationCount = 0

        #expect(finalizer.begin(audioURL: audioA) { _ in
            operationCount += 1
            return "result-a"
        })
        #expect(!finalizer.begin(audioURL: audioA) { _ in
            operationCount += 1
            return "duplicate"
        })
        #expect(try await finalizer.value(
            audioURL: audioA,
            operation: { _ in "duplicate" }
        ) == "result-a")
        #expect(operationCount == 1)

        do {
            _ = try await finalizer.value(
                audioURL: audioB,
                operation: { _ in "wrong-audio" }
            )
            Issue.record("A finalizer must never accept B's audio URL")
        } catch let error as TranscriptionFinalizationTask.FinalizationError {
            #expect(error == .audioIdentityMismatch(
                expected: audioA.lastPathComponent,
                received: audioB.lastPathComponent
            ))
        } catch {
            Issue.record("Unexpected finalization error: \(error)")
        }
    }

    @MainActor
    @Test func cancelingOneEagerFinalizationCannotProduceItsResult() async throws {
        let finalizer = TranscriptionFinalizationTask()
        let audioURL = URL(fileURLWithPath: "/tmp/canceled-final.wav")
        let gate = TranscriptionQueueTestGate()
        let state = TranscriptionQueueTestState()

        #expect(finalizer.begin(audioURL: audioURL) { _ in
            state.events.append("started")
            await gate.wait()
            try Task.checkCancellation()
            return "must-not-deliver"
        })
        while state.events.isEmpty {
            await Task.yield()
        }

        finalizer.cancel()
        await gate.open()
        do {
            _ = try await finalizer.value(
                audioURL: audioURL,
                operation: { _ in "duplicate" }
            )
            Issue.record("Canceled finalization unexpectedly returned text")
        } catch is CancellationError {
            // Expected: cancellation of this session must stay local to its task.
        } catch {
            Issue.record("Unexpected cancellation error: \(error)")
        }
    }

    @Test func assemblyAIStopFinalizationStartsBeforeItsSerialDeliveryTurn() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let engineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        let sessionSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionSession.swift"
            ),
            encoding: .utf8
        )

        let eagerStart = try #require(engineSource.range(
            of: "job.transcriptionSession?.beginFinalization(audioURL: audioURL, hasCapturedContext: hasCapturedContext)"
        ))
        let serialEnqueue = try #require(engineSource.range(
            of: "transcriptionJobQueue.enqueue(",
            range: eagerStart.upperBound..<engineSource.endIndex
        ))
        #expect(eagerStart.lowerBound < serialEnqueue.lowerBound)
        #expect(sessionSource.contains(
            "eagerlyFinalizesAfterStop = model.provider == .assemblyAI || model.provider == .openAI"
        ))

        let startupWait = try #require(sessionSource.range(
            of: "await startupTask.value"
        ))
        let providerCommit = try #require(sessionSource.range(
            of: "streamingService.stopAndGetFinalText()",
            range: startupWait.upperBound..<sessionSource.endIndex
        ))
        #expect(startupWait.lowerBound < providerCommit.lowerBound)
    }

    @MainActor
    @Test func resetCannotResumeAWaitingJobOrAuthorizeRunningJobDelivery() async throws {
        var registry = TranscriptionJobRegistry()
        let registeredA = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-a.wav")
        )
        let identityA = try #require(registeredA)
        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-b.wav")
        )
        let identityB = try #require(registeredB)
        let state = TranscriptionQueueTestState()
        state.currentIdentities = [identityA, identityB]
        let gate = TranscriptionQueueTestGate()
        let queue = SerialTranscriptionJobQueue()

        queue.enqueue(
            identityA,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { discarded in
                state.events.append("discard:\(discarded.audioURL.lastPathComponent)")
            },
            operation: { running in
                state.events.append("start:\(running.audioURL.lastPathComponent)")
                await gate.wait()
                if !Task.isCancelled, state.currentIdentities.contains(running) {
                    state.events.append("deliver:\(running.audioURL.lastPathComponent)")
                }
            }
        )
        queue.enqueue(
            identityB,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { discarded in
                state.events.append("discard:\(discarded.audioURL.lastPathComponent)")
            },
            operation: { running in
                state.events.append("deliver:\(running.audioURL.lastPathComponent)")
            }
        )

        while state.events.isEmpty {
            await Task.yield()
        }
        state.currentIdentities.removeAll()
        let canceledTasks = queue.cancelAll()
        await gate.open()
        for task in canceledTasks {
            await task.value
        }

        #expect(state.events.contains("start:session-a.wav"))
        #expect(!state.events.contains("deliver:session-a.wav"))
        #expect(!state.events.contains("deliver:session-b.wav"))
    }

    @MainActor
    @Test func newGenerationWaitsForCanceledRunningJobToUnwind() async throws {
        var registry = TranscriptionJobRegistry()
        let registeredA = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-a.wav")
        )
        let identityA = try #require(registeredA)
        let state = TranscriptionQueueTestState()
        state.currentIdentities = [identityA]
        let gate = TranscriptionQueueTestGate()
        let queue = SerialTranscriptionJobQueue()

        queue.enqueue(
            identityA,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { discarded in
                state.events.append("discard:\(discarded.audioURL.lastPathComponent)")
            },
            operation: { running in
                state.events.append("start:\(running.audioURL.lastPathComponent)")
                await gate.wait()
                state.events.append("unwind:\(running.audioURL.lastPathComponent)")
            }
        )

        while state.events.isEmpty {
            await Task.yield()
        }

        registry.invalidateAll()
        state.currentIdentities.removeAll()
        _ = queue.cancelAll()

        let registeredB = registry.register(
            recordingSessionID: UUID(),
            transcriptionID: UUID(),
            audioURL: URL(fileURLWithPath: "/tmp/session-b.wav")
        )
        let identityB = try #require(registeredB)
        state.currentIdentities.insert(identityB)
        queue.enqueue(
            identityB,
            isCurrent: { state.currentIdentities.contains($0) },
            onDiscard: { discarded in
                state.events.append("discard:\(discarded.audioURL.lastPathComponent)")
            },
            operation: { running in
                state.events.append("start:\(running.audioURL.lastPathComponent)")
            }
        )

        // B must remain behind the reset barrier while canceled A is still unwinding.
        for _ in 0..<20 {
            await Task.yield()
        }
        #expect(state.events == ["start:session-a.wav"])

        await gate.open()
        await queue.waitUntilIdle()
        #expect(state.events == [
            "start:session-a.wav",
            "unwind:session-a.wav",
            "start:session-b.wav",
        ])
    }

    @Test func transcriptionLineageDigestDistinguishesResultsWithoutContainingText() {
        let first = TranscriptionLineageDigest.make("first private transcript")
        let second = TranscriptionLineageDigest.make("second private transcript")

        #expect(first.count == 16)
        #expect(second.count == 16)
        #expect(first != second)
        #expect(!first.contains("first"))
        #expect(!second.contains("second"))
    }

    @Test func sharedTranscriptionResourcesCannotCrossLiveSessionBoundaries() {
        #expect(SharedTranscriptionResourcePolicy.allowsSpeculativePreload(liveSessionCount: 1))
        #expect(!SharedTranscriptionResourcePolicy.allowsSpeculativePreload(liveSessionCount: 2))

        #expect(SharedTranscriptionResourcePolicy.allowsCleanup(
            liveSessionCount: 0,
            retiringOwnerIsCurrent: true
        ))
        #expect(!SharedTranscriptionResourcePolicy.allowsCleanup(
            liveSessionCount: 1,
            retiringOwnerIsCurrent: true
        ))
        #expect(!SharedTranscriptionResourcePolicy.allowsCleanup(
            liveSessionCount: 0,
            retiringOwnerIsCurrent: false
        ))
    }

    @Test func recorderVersionKeepsMarketingAndBuildOnOneLine() {
        let presentation = RecorderVersionPresentation(
            marketingVersion: "2.0",
            buildNumber: "236"
        )

        #expect(presentation.text == "v2.0.236")
        #expect(presentation.accessibilityLabel == "Agent Flow version 2.0, build 236")
    }

    @MainActor
    @Test func primaryCurrentInputStructurallyRejectsExactDeliveryState() {
        let accidentalDestinationMode = ModeConfig(
            name: "Must be discarded",
            isAIEnhancementEnabled: false,
            outputMode: .paste,
            autoSendKey: .enter
        )
        let primary = RecordingPasteTarget(
            destination: .primaryCurrentInput,
            focusedInput: nil,
            mode: accidentalDestinationMode
        )

        #expect(RecordingPasteDestination.primaryCurrentInput.usesBaseCurrentInputDelivery)
        #expect(!RecordingPasteDestination.primaryCurrentInput.usesAppSpecificExactDelivery)
        #expect(RecordingPasteDestination.recordingStart.usesAppSpecificExactDelivery)
        #expect(RecordingPasteDestination.focusedDuringTranscription.usesAppSpecificExactDelivery)
        #expect(primary.focusedInput == nil)
        #expect(primary.mode == nil)
        #expect(primary.resolvedAutoSendKey(currentInputKey: .commandEnter) == AutoSendKey.commandEnter)

        let latched = RecordingPasteTarget(
            destination: .focusedDuringTranscription,
            focusedInput: nil,
            mode: accidentalDestinationMode
        )
        #expect(latched.mode == accidentalDestinationMode)
        #expect(latched.resolvedAutoSendKey(currentInputKey: .shiftEnter) == AutoSendKey.enter)
    }

    @MainActor
    @Test func backgroundAutoSendSeparatesUnreadableFromReadableNoOp() {
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: nil
        ) == .unreadable)
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: "latched transcript"
        ) == .unchanged)
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: ""
        ) == .verifiedCleared)
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: "latched transcript\n"
        ) == .modifiedWithoutSubmit)
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: "Ask for follow-up changes",
            currentPlaceholder: "Ask for follow-up changes"
        ) == .verifiedCleared)
        #expect(TranscriptionDelivery.classifyBackgroundAutoSendVerification(
            previousText: "latched transcript",
            currentText: "unrelated reset status",
            currentPlaceholder: nil
        ) == .unreadable)

        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "latched transcript",
            currentText: nil,
            currentPlaceholder: "Ask for follow-up changes"
        ) == .unreadable)
        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "latched transcript",
            currentText: "latched transcript\n",
            currentPlaceholder: "Ask for follow-up changes"
        ) == .modifiedWithoutSubmit)
        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "latched transcript",
            currentText: "Ask for follow-up changes",
            currentPlaceholder: "Ask for follow-up changes"
        ) == .verifiedCleared)
        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "Ask for follow-up changes",
            currentText: "Ask for follow-up changes",
            currentPlaceholder: "Ask for follow-up changes"
        ) == .unchanged)
        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "latched transcript",
            currentText: "latched transcript\nnew draft",
            currentPlaceholder: "Ask for follow-up changes"
        ) == .modifiedWithoutSubmit)
        #expect(TranscriptionDelivery.classifyForegroundOpenAIAutoSendVerification(
            previousText: "latched transcript",
            currentText: "unrelated reset status",
            currentPlaceholder: nil
        ) == .unreadable)

        #expect(TranscriptionDelivery.backgroundAutoSendUserFeedback(
            verification: .unreadable
        ) == .none)
        #expect(TranscriptionDelivery.backgroundAutoSendUserFeedback(
            verification: .verifiedCleared
        ) == .none)
        #expect(TranscriptionDelivery.backgroundAutoSendUserFeedback(
            verification: .unchanged
        ) == .unchangedComposerError)
        #expect(TranscriptionDelivery.backgroundAutoSendUserFeedback(
            verification: .modifiedWithoutSubmit
        ) == .modifiedWithoutSubmitError)

        #expect(TranscriptionDelivery.autoSendOutcome(
            verification: .verifiedCleared
        ) == .verified)
        #expect(TranscriptionDelivery.autoSendOutcome(
            verification: .unreadable
        ) == .indeterminate)
        #expect(TranscriptionDelivery.autoSendOutcome(
            verification: .unchanged
        ) == .failed)
        #expect(TranscriptionDelivery.autoSendOutcome(
            verification: .modifiedWithoutSubmit
        ) == .failed)

        #expect(TranscriptionDelivery.shouldRetryForegroundOpenAIReturn(
            originalDispatch: .commandNotPosted,
            hasUnchangedExactDraft: true
        ))
        #expect(!TranscriptionDelivery.shouldRetryForegroundOpenAIReturn(
            originalDispatch: .commandNotPosted,
            hasUnchangedExactDraft: false
        ))
        #expect(!TranscriptionDelivery.shouldRetryForegroundOpenAIReturn(
            originalDispatch: .commandPosted,
            hasUnchangedExactDraft: true
        ))
        #expect(!TranscriptionDelivery.shouldRetryForegroundOpenAIReturn(
            originalDispatch: .dispatchUnconfirmed,
            hasUnchangedExactDraft: true
        ))
        #expect(!TranscriptionDelivery.shouldRetryForegroundOpenAIReturn(
            originalDispatch: .actionGuardRefused,
            hasUnchangedExactDraft: true
        ))
        for observation in [TranscriptionDelivery.BackgroundAutoSendVerification.verifiedCleared,
                            .unchanged, .modifiedWithoutSubmit, .unreadable] {
            #expect(TranscriptionDelivery.backgroundAutoSendOutcome(
                verification: observation, bundleIdentifier: "com.openai.codex"
            ) == .indeterminate)
        }
        #expect(TranscriptionDelivery.backgroundAutoSendOutcome(
            verification: .verifiedCleared, bundleIdentifier: "ru.keepcoder.Telegram"
        ) == .verified)
    }

    @MainActor
    @Test func backgroundFocusSnapshotRestoresFalseAndOmitsUnreadableValues() {
        typealias Slot = FocusLockService.BackgroundFocusBooleanSlot
        let snapshot = FocusLockService.BackgroundFocusBooleanSnapshot { slot in
            switch slot {
            case .targetWindowMain: false
            case .targetWindowFocused: false
            case .targetElementFocused: true
            case .previousWindowMain: true
            case .previousWindowFocused: true
            case .previousElementFocused: nil
            }
        }
        var restored: [Slot: Bool] = [:]

        #expect(snapshot.restore { slot, value in
            restored[slot] = value
            return true
        })
        #expect(restored[.targetWindowMain] == false)
        #expect(restored[.targetWindowFocused] == false)
        #expect(restored[.targetElementFocused] == true)
        #expect(restored[.previousWindowMain] == true)
        #expect(restored[.previousWindowFocused] == true)
        #expect(restored[.previousElementFocused] == nil)
        #expect(snapshot.matches { restored[$0] })
        #expect(!snapshot.containsAll([.previousElementFocused]))
        #expect(snapshot.missing(from: [.targetWindowMain, .previousElementFocused]) == [
            .previousElementFocused
        ])

        var restorationOrder: [Slot] = []
        #expect(snapshot.restore { slot, _ in
            restorationOrder.append(slot)
            return true
        })
        #expect(restorationOrder == [
            .targetWindowMain,
            .targetWindowFocused,
            .targetElementFocused,
            .previousWindowMain,
            .previousWindowFocused
        ])

        var attempted: [Slot] = []
        #expect(!snapshot.restore { slot, _ in
            attempted.append(slot)
            return slot != .targetWindowFocused
        })
        #expect(attempted.contains(.previousWindowFocused))
    }

    @MainActor
    @Test func telegramRetainedInputRequiresReadableMatchingChatAndInternalFocus() {
        let captured = [
            "VoiceInk Telegram disposable context anchor",
            "Saved Messages stable disposable context"
        ]
        #expect(FocusLockService.isTelegram(
            bundleIdentifier: "ru.keepcoder.Telegram"
        ))
        #expect(!FocusLockService.isTelegram(
            bundleIdentifier: "com.openai.codex"
        ))
        #expect(FocusLockService.telegramRetainedInputAllowed(
            capturedContextAnchors: captured,
            currentContextAnchors: captured,
            internalFocusMatches: true,
            structureMatches: true
        ))
        #expect(!FocusLockService.telegramRetainedInputAllowed(
            capturedContextAnchors: captured,
            currentContextAnchors: [],
            internalFocusMatches: true,
            structureMatches: true
        ))
        #expect(!FocusLockService.telegramRetainedInputAllowed(
            capturedContextAnchors: captured,
            currentContextAnchors: ["Different disposable chat"],
            internalFocusMatches: true,
            structureMatches: true
        ))
        #expect(!FocusLockService.telegramRetainedInputAllowed(
            capturedContextAnchors: captured,
            currentContextAnchors: captured,
            internalFocusMatches: false,
            structureMatches: true
        ))
        #expect(!FocusLockService.telegramRetainedInputAllowed(
            capturedContextAnchors: captured,
            currentContextAnchors: captured,
            internalFocusMatches: true,
            structureMatches: false
        ))
    }

    @MainActor
    @Test func telegramParentlessComposerRequiresOneEnclosingWindow() {
        let composer = CGRect(x: 120, y: 740, width: 540, height: 52)
        #expect(FocusLockService.uniqueContainingWindowIndex(
            elementFrame: composer,
            windowFrames: [
                CGRect(x: 900, y: 50, width: 60, height: 20),
                CGRect(x: 80, y: 100, width: 650, height: 760)
            ]
        ) == 1)
        #expect(FocusLockService.uniqueContainingWindowIndex(
            elementFrame: composer,
            windowFrames: [
                CGRect(x: 80, y: 100, width: 650, height: 760),
                CGRect(x: 100, y: 700, width: 600, height: 100)
            ]
        ) == nil)
        #expect(FocusLockService.uniqueContainingWindowIndex(
            elementFrame: composer,
            windowFrames: [nil, CGRect(x: 0, y: 0, width: 40, height: 40)]
        ) == nil)
    }

    @MainActor
    @Test func nextTrackNeverPassesThroughWhileRecorderPanelIsVisible() {
        #expect(RecordingShortcutManager
            .shouldConsumeNextTrackWithoutEligibleRoute(
                isRecorderPanelVisible: true
            ))
        #expect(!RecordingShortcutManager
            .shouldConsumeNextTrackWithoutEligibleRoute(
                isRecorderPanelVisible: false
            ))
    }

    @Test func telegramVisualIdentityPinsTupleCropAndStableDigest() {
        let tuple = TelegramWindowVisualIdentity.ApplicationTuple(
            applicationBundleName: "Telegram.app",
            bundleIdentifier: "ru.keepcoder.Telegram",
            shortVersion: "12.9",
            build: "282526"
        )
        #expect(TelegramWindowVisualIdentityService.isAudited(tuple))
        #expect(TelegramWindowVisualIdentityService.pixelCropRect(
            imageWidth: 407,
            imageHeight: 997
        ) == CGRect(x: 48, y: 34, width: 262, height: 66))
        #expect(TelegramWindowVisualIdentityService.pixelStableChatIdentityRect(
            imageWidth: 262,
            imageHeight: 66
        ) == CGRect(x: 141, y: 22, width: 116, height: 35))

        let stable = TelegramWindowVisualIdentityService.HeaderDigestSample(
            width: 407,
            height: 997,
            digest: Data([1, 2, 3, 4]),
            stableChatIdentityDigest: Data([5, 6, 7, 8])
        )
        let identity = TelegramWindowVisualIdentityService.stableIdentity(
            applicationTuple: tuple,
            processIdentifier: 737,
            windowID: 244,
            first: stable,
            second: stable
        )
        #expect(identity?.windowID == 244)
        #expect(identity?.headerDigest == stable.digest)
        #expect(identity?.stableChatIdentityDigest == stable.stableChatIdentityDigest)

        // Dynamic status pixels may change while the exact avatar/title row remains
        // identical. This is the Telegram v2.0.245 false-rejection regression.
        #expect(TelegramWindowVisualIdentityService.stableIdentity(
            applicationTuple: tuple,
            processIdentifier: 737,
            windowID: 244,
            first: stable,
            second: .init(
                width: 407,
                height: 997,
                digest: Data([9, 9, 9, 9]),
                stableChatIdentityDigest: stable.stableChatIdentityDigest
            )
        ) != nil)

        #expect(TelegramWindowVisualIdentityService.stableIdentity(
            applicationTuple: tuple,
            processIdentifier: 737,
            windowID: 244,
            first: stable,
            second: .init(
                width: 407,
                height: 997,
                digest: Data([9, 9, 9, 9]),
                stableChatIdentityDigest: Data([8, 7, 6, 5])
            )
        ) == nil)
        #expect(!TelegramWindowVisualIdentityService.isAudited(.init(
            applicationBundleName: "Telegram.app",
            bundleIdentifier: "ru.keepcoder.Telegram",
            shortVersion: "12.10",
            build: "282527"
        )))
    }

    @MainActor
    @Test func telegramAccessibilityInsertionFallbackIsOneShot() async {
        var accessibilityAttempts = 0
        var unicodeAttempts = 0
        var accessibilityErrors: [Int32] = []

        let fallbackSucceeded = await TranscriptionDelivery
            .executeAccessibilityFirstBackgroundInsertion(
                allowsTargetedUnicodeFallback: true,
                attemptAccessibility: {
                    accessibilityAttempts += 1
                    return .unavailable
                },
                fullBoundaryMatches: { true },
                targetedUnicode: { boundary in
                    unicodeAttempts += 1
                    return boundary()
                }
            )
        #expect(fallbackSucceeded)
        #expect(accessibilityAttempts == 1)
        #expect(unicodeAttempts == 1)

        let setterErrorWasNotRetried = await TranscriptionDelivery
            .executeAccessibilityFirstBackgroundInsertion(
                allowsTargetedUnicodeFallback: true,
                attemptAccessibility: {
                    accessibilityAttempts += 1
                    return .failed(AXError.cannotComplete.rawValue)
                },
                fullBoundaryMatches: { true },
                onAccessibilityError: { accessibilityErrors.append($0) },
                targetedUnicode: { _ in
                    unicodeAttempts += 1
                    return true
                }
            )
        #expect(setterErrorWasNotRetried)
        #expect(accessibilityAttempts == 2)
        #expect(unicodeAttempts == 1)
        #expect(accessibilityErrors == [AXError.cannotComplete.rawValue])

        let directExactInputFailedClosed = await TranscriptionDelivery
            .executeAccessibilityFirstBackgroundInsertion(
                allowsTargetedUnicodeFallback: false,
                attemptAccessibility: { .unavailable },
                fullBoundaryMatches: { true },
                targetedUnicode: { _ in
                    unicodeAttempts += 1
                    return true
                }
            )
        #expect(!directExactInputFailedClosed)
        #expect(unicodeAttempts == 1)
    }

    @MainActor
    @Test func telegramIsAChatComposerButNeverAnOpenAIReturnRetry() {
        #expect(TranscriptionDelivery.isChatComposer(
            bundleIdentifier: "ru.keepcoder.Telegram"
        ))
        #expect(TranscriptionDelivery.isChatComposer(
            bundleIdentifier: "com.openai.codex"
        ))
        #expect(!TranscriptionDelivery.isChatComposer(
            bundleIdentifier: "com.apple.Terminal"
        ))
        #expect(TranscriptionDelivery.foregroundAutoSendMethod(
            bundleIdentifier: "ru.keepcoder.Telegram",
            autoSendKey: .enter
        ) == .cgEvent)
    }

    @Test func telegramRetainedSessionNeverWritesAXFocusPointers() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Modes/FocusLockService.swift"
            ),
            encoding: .utf8
        )
        let prepareStart = try #require(source.range(
            of: "    private func prepareRetainedTelegramBackgroundDelivery("
        ))
        let prepareEnd = try #require(source.range(
            of: "    static func runBackgroundPreparationWithOwnedFailureCleanup(",
            range: prepareStart.upperBound..<source.endIndex
        ))
        let prepareBody = source[
            prepareStart.lowerBound..<prepareEnd.lowerBound
        ]
        #expect(prepareBody.contains("CursorPaster.beginTargetedInputSession"))
        #expect(prepareBody.contains("telegramDeliveryBoundaryMatches"))
        #expect(!prepareBody.contains("AXUIElementSetAttributeValue"))

        let finishStart = try #require(source.range(
            of: "    private func finishRetainedTelegramBackgroundDelivery("
        ))
        let finishEnd = try #require(source.range(
            of: "    func finishBackgroundDelivery(",
            range: finishStart.upperBound..<source.endIndex
        ))
        let finishBody = source[
            finishStart.lowerBound..<finishEnd.lowerBound
        ]
        #expect(finishBody.contains("CursorPaster.endTargetedInputSession"))
        #expect(!finishBody.contains("AXUIElementSetAttributeValue"))
    }

    @MainActor
    @Test func backgroundFocusPreservesExplicitlyAbsentPriorEditor() {
        #expect(FocusLockService.priorFocusedElementReadIsRestorable(.value))
        #expect(FocusLockService.priorFocusedElementReadIsRestorable(.absent))
        #expect(!FocusLockService.priorFocusedElementReadIsRestorable(.failed))

        #expect(FocusLockService.absentPriorFocusedElementRestorationMatches(
            restoredAvailability: .absent,
            restoredElementMatchesTarget: false,
            restoredTargetFocused: nil,
            expectedTargetFocused: false
        ))
        #expect(FocusLockService.absentPriorFocusedElementRestorationMatches(
            restoredAvailability: .value,
            restoredElementMatchesTarget: true,
            restoredTargetFocused: false,
            expectedTargetFocused: false
        ))
        #expect(!FocusLockService.absentPriorFocusedElementRestorationMatches(
            restoredAvailability: .value,
            restoredElementMatchesTarget: false,
            restoredTargetFocused: false,
            expectedTargetFocused: false
        ))
        #expect(!FocusLockService.absentPriorFocusedElementRestorationMatches(
            restoredAvailability: .value,
            restoredElementMatchesTarget: true,
            restoredTargetFocused: true,
            expectedTargetFocused: false
        ))
        #expect(!FocusLockService.absentPriorFocusedElementRestorationMatches(
            restoredAvailability: .failed,
            restoredElementMatchesTarget: false,
            restoredTargetFocused: nil,
            expectedTargetFocused: false
        ))
    }

    @Test func exactNextDeliveryToleratesTransientSystemFocusReadUnavailability() {
        #expect(FocusLockService.systemFocusReadRetryAttempts == 9)
        #expect(
            FocusLockService.systemFocusReadRetryIntervalNanoseconds
                * UInt64(FocusLockService.systemFocusReadRetryAttempts - 1)
                == 200_000_000
        )
    }

    @Test func cooperativeQuitIsBlockedWhileAnySessionIsInFlight() {
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: true))
        #expect(!AppDelegate.shouldBlockTermination(hasInFlightSessions: false))
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: false, hasPairedVoiceWork: true))
    }

    @MainActor
    @Test func backgroundFocusSessionLifecycleIsOneShotAndOwnsPartialCleanup() {
        var lifecycle = FocusLockService.BackgroundFocusSessionLifecycle()
        var beginCount = 0
        var endCount = 0

        #expect(lifecycle.canBegin)
        let began = lifecycle.begin {
            beginCount += 1
            return true
        }
        #expect(began)
        #expect(beginCount == 1)
        #expect(!lifecycle.canBegin)
        let beganAgain = lifecycle.begin {
            beginCount += 1
            return true
        }
        #expect(!beganAgain)
        #expect(beginCount == 1)
        #expect(lifecycle.requiresTeardown)
        let scheduledRetry = lifecycle.markTeardownRetryScheduled()
        #expect(scheduledRetry)
        #expect(lifecycle.state == .teardownRetryScheduled)
        let scheduledRetryAgain = lifecycle.markTeardownRetryScheduled()
        #expect(!scheduledRetryAgain)
        let finished = lifecycle.finish { endCount += 1 }
        #expect(finished)
        #expect(endCount == 1)
        #expect(lifecycle.state == .finished)
        let finishedAgain = lifecycle.finish { endCount += 1 }
        #expect(!finishedAgain)
        #expect(endCount == 1)

        var beginFailed = FocusLockService.BackgroundFocusSessionLifecycle()
        let failedToBegin = beginFailed.begin {
            beginCount += 1
            return false
        }
        #expect(!failedToBegin)
        #expect(beginFailed.state == .ready)
        let finishedWithoutBegin = beginFailed.finish { endCount += 1 }
        #expect(!finishedWithoutBegin)
        #expect(endCount == 1)

        var waived = FocusLockService.BackgroundFocusSessionLifecycle()
        let beganWaivedSession = waived.begin { true }
        #expect(beganWaivedSession)
        let waivedSession = waived.waiveTeardown()
        #expect(waivedSession)
        #expect(waived.state == .teardownWaived)
        let finishedWaivedSession = waived.finish { endCount += 1 }
        #expect(!finishedWaivedSession)
        #expect(endCount == 1)

        var waivedAfterRetry = FocusLockService.BackgroundFocusSessionLifecycle()
        let beganRetryWaiver = waivedAfterRetry.begin { true }
        #expect(beganRetryWaiver)
        let scheduledRetryBeforeWaiver = waivedAfterRetry.markTeardownRetryScheduled()
        #expect(scheduledRetryBeforeWaiver)
        let waivedRetry = waivedAfterRetry.waiveTeardown()
        #expect(waivedRetry)
        #expect(waivedAfterRetry.state == .teardownWaived)
        let finishedRetryWaiver = waivedAfterRetry.finish { endCount += 1 }
        #expect(!finishedRetryWaiver)
        #expect(endCount == 1)
    }

    @MainActor
    @Test func backgroundTeardownDecisionCoversEveryTerminalBoundary() {
        typealias Decision = FocusLockService.BackgroundTeardownDecision
        typealias Boundary = FocusLockService.BackgroundTeardownBoundaryStatus

        #expect(FocusLockService.backgroundTeardownDecision(
            boundary: .safe,
            restorationIncomplete: false,
            retryCount: 0
        ) == Decision.restoreNow)
        #expect(FocusLockService.backgroundTeardownDecision(
            boundary: .safe,
            restorationIncomplete: false,
            retryCount: 1
        ) == Decision.restoreNow)
        #expect(FocusLockService.backgroundTeardownDecision(
            boundary: .safe,
            restorationIncomplete: true,
            retryCount: 0
        ) == Decision.retryFullRestoration)
        #expect(FocusLockService.backgroundTeardownDecision(
            boundary: .safe,
            restorationIncomplete: true,
            retryCount: 1
        ) == Decision.finishPartialAndEnd)

        for unavailable in [Boundary.frontmostUnavailable, .systemFocusUnavailable] {
            #expect(FocusLockService.backgroundTeardownDecision(
                boundary: unavailable,
                restorationIncomplete: false,
                retryCount: 0
            ) == Decision.retryFullRestoration)
            #expect(FocusLockService.backgroundTeardownDecision(
                boundary: unavailable,
                restorationIncomplete: false,
                retryCount: 1
            ) == Decision.waiveWithoutMutation)
            #expect(FocusLockService.backgroundTeardownDecision(
                boundary: unavailable,
                restorationIncomplete: true,
                retryCount: 1
            ) == Decision.waiveWithoutMutation)
        }

        for terminal in [Boundary.targetOwnsSystemFocus, .targetTerminated] {
            #expect(FocusLockService.backgroundTeardownDecision(
                boundary: terminal,
                restorationIncomplete: true,
                retryCount: 0
            ) == Decision.waiveWithoutMutation)
        }

        let takeover = FocusLockService.preservedBackgroundTeardownBoundary(
            current: .safe,
            observed: .targetOwnsSystemFocus
        )
        #expect(takeover == .targetOwnsSystemFocus)
        #expect(FocusLockService.preservedBackgroundTeardownBoundary(
            current: takeover,
            observed: .frontmostUnavailable
        ) == .targetOwnsSystemFocus)
        #expect(FocusLockService.preservedBackgroundTeardownBoundary(
            current: takeover,
            observed: .safe
        ) == .targetOwnsSystemFocus)
    }

    @MainActor
    @Test func failedBackgroundFocusPreparationBehaviorallyInvokesOwnedCleanup() async {
        var cleanupCount = 0
        let failed = await FocusLockService.runBackgroundPreparationWithOwnedFailureCleanup(
            prepare: { false },
            cleanup: { cleanupCount += 1 }
        )
        #expect(!failed)
        #expect(cleanupCount == 1)

        let succeeded = await FocusLockService.runBackgroundPreparationWithOwnedFailureCleanup(
            prepare: { true },
            cleanup: { cleanupCount += 1 }
        )
        #expect(succeeded)
        #expect(cleanupCount == 1)

        var lifecycle = FocusLockService.BackgroundFocusSessionLifecycle()
        var beginCount = 0
        var endCount = 0
        let failedAfterBegin = await FocusLockService.runBackgroundPreparationWithOwnedFailureCleanup(
            prepare: {
                let began = lifecycle.begin {
                    beginCount += 1
                    return true
                }
                #expect(began)
                return false
            },
            cleanup: {
                let finished = lifecycle.finish { endCount += 1 }
                #expect(finished)
            }
        )
        #expect(!failedAfterBegin)
        #expect(beginCount == 1)
        #expect(endCount == 1)
        #expect(lifecycle.state == .finished)
        let finishedAgain = lifecycle.finish { endCount += 1 }
        #expect(!finishedAgain)
        #expect(endCount == 1)
    }

    @MainActor
    @Test func unlabelledOpenAISendExceptionIsPinnedToExactAppAndBuildTuples() {
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "Codex.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.707.72221",
            build: "5307",
            chromium: "150.0.7871.115"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.31925",
            build: "5551",
            chromium: "150.0.7871.124"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.52143",
            build: "5591",
            chromium: "150.0.7871.124"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.70719",
            build: "5650",
            chromium: "150.0.7871.124"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.30844",
            build: "5813",
            chromium: "150.0.7871.128"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.31836",
            build: "5828",
            chromium: "150.0.7871.128"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6119",
            chromium: "150.0.7871.182"
        ))
        #expect(FocusLockService.isAuditedOpenAIRetainedPreparationBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6119",
            chromium: "150.0.7871.182"
        ))
        #expect(FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.730.61639",
            build: "6234",
            chromium: "151.0.7922.71"
        ))
        #expect(FocusLockService.isAuditedOpenAIRetainedPreparationBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.730.61639",
            build: "6234",
            chromium: "151.0.7922.71"
        ))
        #expect(!FocusLockService.isAuditedOpenAIRetainedPreparationBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6120",
            chromium: "150.0.7871.182"
        ))
        #expect(!FocusLockService.isAuditedOpenAIRetainedPreparationBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6119",
            chromium: "150.0.7871.183"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.707.72221",
            build: "5307",
            chromium: "150.0.7871.115"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "Codex.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.31925",
            build: "5551",
            chromium: "150.0.7871.124"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "Codex.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.707.72222",
            build: "5308",
            chromium: "150.0.7871.115"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.31925",
            build: "5551",
            chromium: nil
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.52143",
            build: "5592",
            chromium: "150.0.7871.124"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.715.70719",
            build: "5651",
            chromium: "150.0.7871.124"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.30844",
            build: "5814",
            chromium: "150.0.7871.128"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.30844",
            build: "5813",
            chromium: "150.0.7871.129"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.31836",
            build: "5829",
            chromium: "150.0.7871.128"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.721.31836",
            build: "5828",
            chromium: "150.0.7871.129"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6120",
            chromium: "150.0.7871.182"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.727.51351",
            build: "6119",
            chromium: "150.0.7871.183"
        ))
        #expect(!FocusLockService.isAuditedOpenAIRetainedPreparationBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.730.61639",
            build: "6235",
            chromium: "151.0.7922.71"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.codex",
            shortVersion: "26.730.61639",
            build: "6234",
            chromium: "151.0.7922.72"
        ))
        #expect(!FocusLockService.isAuditedOpenAISubmitBuild(
            applicationBundleName: "ChatGPT.app",
            bundleIdentifier: "com.openai.chat",
            shortVersion: "26.715.31925",
            build: "5551",
            chromium: "150.0.7871.124"
        ))

    }

    @Test func chatGPTRetainedSessionNeverWritesAXFocusPointers() throws {
        let source = try repositorySource(
            "VoiceInk/Modes/FocusLockService.swift"
        )
        let prepareStart = try #require(source.range(
            of: "    private func prepareRetainedOpenAIBackgroundDelivery("
        ))
        let prepareEnd = try #require(source.range(
            of: "    /// Telegram retains a valid editor wrapper",
            range: prepareStart.upperBound..<source.endIndex
        ))
        let prepareBody = source[
            prepareStart.lowerBound..<prepareEnd.lowerBound
        ]

        #expect(prepareBody.contains(
            "matchesAuditedOpenAIRetainedPreparationBuild"
        ))
        #expect(prepareBody.contains("CursorPaster.beginTargetedInputSession"))
        #expect(prepareBody.contains("resolvedExactElement"))
        #expect(prepareBody.contains("internalWindow"))
        #expect(prepareBody.contains("internalElement"))
        #expect(!prepareBody.contains("AXUIElementSetAttributeValue"))

        let finishStart = try #require(source.range(
            of: "    private func finishRetainedNonMutatingBackgroundDelivery("
        ))
        let finishEnd = try #require(source.range(
            of: "    func finishBackgroundDelivery(",
            range: finishStart.upperBound..<source.endIndex
        ))
        let finishBody = source[
            finishStart.lowerBound..<finishEnd.lowerBound
        ]
        #expect(finishBody.contains("CursorPaster.endTargetedInputSession"))
        #expect(!finishBody.contains("AXUIElementSetAttributeValue"))
    }

    @Test func targetedOpenAISendClickIsFailClosedAndOneShot() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let delivery = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let backgroundStart = try #require(delivery.range(
            of: "    private func performBackgroundAutoSend("
        ))
        let backgroundEnd = try #require(delivery.range(
            of: "    private func waitForBackgroundInsertion(",
            range: backgroundStart.upperBound..<delivery.endIndex
        ))
        let backgroundRoute = delivery[
            backgroundStart.lowerBound..<backgroundEnd.lowerBound
        ]
        #expect(backgroundRoute.contains("case .targetedClick:"))
        #expect(backgroundRoute.contains("skyLightTargetedSendClick"))
        #expect(backgroundRoute.contains("semanticAXPress"))
        #expect(backgroundRoute.contains("telegramTargetedHIDReturn"))
        #expect(backgroundRoute.contains("performTargetedTelegramHIDReturn"))
        #expect(backgroundRoute.contains(
            "revalidateTelegramVisualIdentityIfRequired"
        ))
        #expect(!backgroundRoute.contains("authenticatedSkyLightReturn"))
        #expect(!backgroundRoute.contains("performAuthenticatedTargetedReturn"))
        #expect(!backgroundRoute.contains("CursorPaster.performAutoSend"))

        let bridge = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Paste/SkyLightTargetedMouseEventPost.swift"
            ),
            encoding: .utf8
        )
        #expect(bridge.contains("SLEventPostToPid"))
        #expect(bridge.contains("SLEventSetIntegerValueField"))
        #expect(bridge.contains("CGEventSetWindowLocation"))
        #expect(bridge.contains("_AXUIElementGetWindow"))
        #expect(bridge.contains("clock_gettime_nsec_np(CLOCK_UPTIME_RAW)"))
        #expect(!bridge.contains("SLEventSetAuthenticationMessage"))
        #expect(!bridge.contains("event.postToPid("))
        #expect(!bridge.contains("event.post(tap:"))

        let paster = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Paste/CursorPaster.swift"
            ),
            encoding: .utf8
        )
        let primitiveStart = try #require(paster.range(
            of: "    static func performTargetedOpenAISendClick("
        ))
        let primitiveEnd = try #require(paster.range(
            of: "    @MainActor\n    private static func makeOtherEvent(",
            range: primitiveStart.upperBound..<paster.endIndex
        ))
        let primitive = paster[
            primitiveStart.lowerBound..<primitiveEnd.lowerBound
        ]
        let lastPreparation = try #require(primitive.range(
            of: "targetUp,\n                targetPID: targetPID"
        ))
        let firstPost = try #require(primitive.range(
            of: "postPreparedEvent(\n            move"
        ))
        #expect(lastPreparation.lowerBound < firstPost.lowerBound)
        #expect(primitive.contains("postPreparedEvent(\n                primerDown"))
        #expect(primitive.contains("postPreparedEvent(\n            primerUp"))
        #expect(primitive.contains("postPreparedEvent(\n            targetDown"))
        #expect(primitive.contains("postPreparedEvent(\n            targetUp"))
        #expect(!primitive.contains("performAutoSend("))
        #expect(!primitive.contains("AXUIElementPerformAction"))
        #expect(!primitive.contains("postToPid("))
        #expect(!primitive.contains("post(tap:"))
    }

    @Test func targetedTelegramHIDReturnMatchesProvenPublicSequence() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paster = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Paste/CursorPaster.swift"
            ),
            encoding: .utf8
        )
        let primitiveStart = try #require(paster.range(
            of: "    static func performTargetedTelegramHIDReturn("
        ))
        let primitiveEnd = try #require(paster.range(
            of: "    // MARK: - Auto Send Keys",
            range: primitiveStart.upperBound..<paster.endIndex
        ))
        let primitive = paster[
            primitiveStart.lowerBound..<primitiveEnd.lowerBound
        ]

        #expect(primitive.contains(
            "CGEventSource(stateID: .hidSystemState)"
        ))
        #expect(primitive.contains("modifiersBegan.type = .flagsChanged"))
        #expect(primitive.contains("keyDown.postToPid(targetPID)"))
        #expect(primitive.contains("keyUp.postToPid(targetPID)"))
        #expect(primitive.contains("modifiersEnded.type = .flagsChanged"))
        #expect(primitive.contains(
            "CGEventSource.flagsState(.combinedSessionState)"
        ))
        #expect(primitive.contains("modifiersEnded.postToPid(targetPID)"))
        #expect(primitive.contains("mach_absolute_time()"))
        #expect(primitive.contains("guard canPost() else"))
        #expect(!primitive.contains("post(tap:"))
        #expect(!primitive.contains("await wait"))
        #expect(!primitive.contains("SLEvent"))
        #expect(!primitive.contains("beginTargetedInputSession"))
    }

    @MainActor
    @Test func semanticSendFinalGateRejectsStopAndUnauditedUnlabelledButtons() {
        var actionCount = 0
        func attempt(
            label: String?,
            allowsAuditedUnlabelledSend: Bool,
            labelWasReadable: Bool = true
        ) -> FocusLockService.NearbySubmitButtonResult {
            FocusLockService.performProvenSemanticSend(
                isUnambiguous: true,
                pidMatches: true,
                windowMatches: true,
                geometryMatches: true,
                roleMatches: true,
                enabled: true,
                label: label,
                labelWasReadable: labelWasReadable,
                allowsAuditedUnlabelledSend: allowsAuditedUnlabelledSend,
                hasPressAction: true,
                boundaryMatches: true,
                action: {
                    actionCount += 1
                    return 0
                }
            )
        }

        #expect(attempt(label: "Stop", allowsAuditedUnlabelledSend: true) == .unavailable)
        #expect(attempt(label: nil, allowsAuditedUnlabelledSend: false) == .unavailable)
        #expect(attempt(
            label: nil,
            allowsAuditedUnlabelledSend: true,
            labelWasReadable: false
        ) == .unavailable)
        #expect(actionCount == 0)
        #expect(attempt(label: "Send", allowsAuditedUnlabelledSend: false) == .pressed)
        #expect(actionCount == 1)
        #expect(attempt(label: nil, allowsAuditedUnlabelledSend: true) == .pressed)
        #expect(actionCount == 2)
    }

    @MainActor
    @Test func CodexTraversalMergesNavigationVisibleAndOrdinaryChildren() {
        #expect(FocusLockService.mergedTraversalChildren(
            visible: [1],
            ordinary: [2],
            navigationOrder: [3],
            areEquivalent: { $0 == $1 }
        ) == [3, 1, 2])
        #expect(FocusLockService.mergedTraversalChildren(
            visible: [],
            ordinary: [2],
            navigationOrder: [3, 2],
            areEquivalent: { $0 == $1 }
        ) == [3, 2])
        #expect(FocusLockService.mergedTraversalChildren(
            visible: [2, 3],
            ordinary: [1, 3],
            navigationOrder: [3, 2],
            areEquivalent: { $0 == $1 }
        ) == [3, 2, 1])
    }

    @MainActor
    @Test func semanticSendGeometryRejectsRemoteButtons() {
        let editor = CGRect(x: 100, y: 100, width: 600, height: 100)
        #expect(FocusLockService.semanticSendGeometryMatches(
            editorFrame: editor,
            candidateFrame: CGRect(x: 650, y: 150, width: 32, height: 32)
        ))
        #expect(!FocusLockService.semanticSendGeometryMatches(
            editorFrame: editor,
            candidateFrame: CGRect(x: 1_500, y: 900, width: 32, height: 32)
        ))
    }

    @MainActor
    @Test func deferredForegroundAutoSendNeverReactivatesAnExactInput() {
        #expect(TranscriptionDelivery.deferredForegroundAutoSendRoute(
            hasExactInput: true,
            exactInputOwnsKeyboardFocus: true
        ) == .foregroundExactInput)
        #expect(TranscriptionDelivery.deferredForegroundAutoSendRoute(
            hasExactInput: true,
            exactInputOwnsKeyboardFocus: false
        ) == .nonActivatingExactInput)
        #expect(TranscriptionDelivery.deferredForegroundAutoSendRoute(
            hasExactInput: false,
            exactInputOwnsKeyboardFocus: false
        ) == .failClosed)
    }

    @Test func foregroundDeliveryRemainsAwaitedInsideSerializedPipeline() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let pasteStart = try #require(source.range(of: "    private func paste("))
        let backgroundStart = try #require(source.range(
            of: "    private func deliverToBackgroundExactInput(",
            range: pasteStart.upperBound..<source.endIndex
        ))
        let pasteBody = source[pasteStart.lowerBound..<backgroundStart.lowerBound]

        #expect(pasteBody.contains("let pasteResult = await pasteTask.value"))
        #expect(pasteBody.contains("defer { FocusLockService.shared.clearLock() }"))
        #expect(!pasteBody.contains("waitForForegroundInsertion"))
        #expect(!pasteBody.contains("Task { @MainActor in"))
    }

    @Test func realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let draftWriter = repositoryRoot.appendingPathComponent(
            "VoiceInk/Transcription/Engine/RealtimeInputDraftSession.swift"
        )
        #expect(!FileManager.default.fileExists(atPath: draftWriter.path))

        let engineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        #expect(engineSource.contains("session.partialTranscript = partial"))
        #expect(!engineSource.contains("realtimeInputDraft"))
        let partialCallbackStart = try #require(engineSource.range(
            of: "onPartialTranscript: {"
        ))
        let partialCallbackEnd = try #require(engineSource.range(
            of: "session.transcriptionSession = streamingSession",
            range: partialCallbackStart.upperBound..<engineSource.endIndex
        ))
        let partialCallback = String(
            engineSource[partialCallbackStart.lowerBound..<partialCallbackEnd.lowerBound]
        )
        #expect(!partialCallback.contains("delivery.deliver"))
        #expect(!partialCallback.contains("CursorPaster"))
        #expect(!partialCallback.contains("FocusLockService"))
        #expect(!partialCallback.contains("AXSelectedText"))

        let miniRecorderSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Views/Recorder/MiniRecorderView.swift"
            ),
            encoding: .utf8
        )
        let notchRecorderSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Views/Recorder/NotchRecorderView.swift"
            ),
            encoding: .utf8
        )
        #expect(miniRecorderSource.contains(
            "stateProvider.showsLiveContext"
        ))
        #expect(notchRecorderSource.contains(
            "stateProvider.showsLiveContext"
        ))
        // Visibility and height now share this gate so stopped cards do not
        // measure hidden text. Realtime still opens the HUD before any partial.
        let providerSource = try String(contentsOf: repositoryRoot.appendingPathComponent(
            "VoiceInk/Views/Recorder/RecorderStateProvider.swift"), encoding: .utf8)
        #expect(providerSource.contains("var showsLiveContext: Bool"))
        #expect(providerSource.contains("showsRealtimeTranscriptHUD || canTypeInHUD"))
        #expect(miniRecorderSource.contains("text: stateProvider.partialTranscript"))
        #expect(notchRecorderSource.contains("text: stateProvider.partialTranscript"))

        let deliverySource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        #expect(!deliverySource.contains("realtimeInputDraft"))

        let pipelineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
            ),
            encoding: .utf8
        )
        #expect(pipelineSource.components(
            separatedBy: "await delivery.deliver("
        ).count - 1 == 1)
        #expect(pipelineSource.contains(
            "text: usesCompactPrompt ? compactPromptText : finalText"
        ))
    }

    @Test func emptyRealtimeFinalFallsBackInsteadOfDeliveringBlankText() {
        #expect(StreamingFinalTextDisposition.resolve("") == .useBatchFallback)
        #expect(StreamingFinalTextDisposition.resolve(" \n\t") == .useBatchFallback)
        #expect(StreamingFinalTextDisposition.resolve("finished words") == .deliver("finished words"))
        #expect(
            StreamingFinalTextDisposition.resolve(
                "finished but incomplete words",
                audioWasComplete: false
            ) == .useBatchFallback
        )
    }

    @Test func primaryDeliveryUsesOnlyBaseVoiceInkSystemFocusedCommands() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let deliverySource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let primaryStart = try #require(deliverySource.range(
            of: "    private func deliverPrimaryToCurrentSystemInput("
        ))
        let pasteStart = try #require(deliverySource.range(of: "    private func paste("))
        let backgroundStart = try #require(deliverySource.range(
            of: "    private func deliverToBackgroundExactInput(",
            range: primaryStart.upperBound..<deliverySource.endIndex
        ))
        let pasteBody = deliverySource[pasteStart.lowerBound..<primaryStart.lowerBound]
        #expect(pasteBody.contains("if target.destination.usesBaseCurrentInputDelivery"))
        #expect(pasteBody.contains("await deliverPrimaryToCurrentSystemInput("))
        #expect(pasteBody.contains("target.destination.usesAppSpecificExactDelivery"))
        let primaryRoute = try #require(pasteBody.range(
            of: "if target.destination.usesBaseCurrentInputDelivery"
        ))
        let exactRoute = try #require(pasteBody.range(
            of: "target.destination.usesAppSpecificExactDelivery"
        ))
        #expect(primaryRoute.lowerBound < exactRoute.lowerBound)

        let primaryBody = deliverySource[
            primaryStart.lowerBound..<backgroundStart.lowerBound
        ]

        #expect(primaryBody.contains("await CursorPaster.pasteAtCursorAndWaitUntilPosted(pastedText)"))
        #expect(!primaryBody.contains("CursorPaster.startPasteAtCursor"))
        #expect(primaryBody.contains("Self.primaryCurrentInputSettleNanoseconds"))
        #expect(!primaryBody.contains("NSWorkspace"))
        #expect(primaryBody.contains("method: .cgEvent"))
        #expect(primaryBody.contains(
            "primary current-input HID auto-send issued=true"
        ))
        #expect(primaryBody.contains("return=posted verification=unavailable"))
        #expect(primaryBody.contains("return=guardRefused"))
        #expect(primaryBody.contains("return=notPosted"))
        #expect(primaryBody.contains("verification=notRequired"))
        #expect(!primaryBody.contains("method: .systemEvents"))
        #expect(!primaryBody.contains("System Events auto-send"))
        #expect(!primaryBody.contains("focusedInput"))
        #expect(!primaryBody.contains("foregroundAutoSendMethod"))
        #expect(!primaryBody.contains("await performAutoSend("))
        #expect(!primaryBody.contains("prepareBackgroundDelivery"))
        #expect(!primaryBody.contains("deliverToBackgroundExactInput"))
        #expect(!primaryBody.contains("verifyAndRetry"))
        #expect(!primaryBody.contains("telegramTargetedHIDReturn"))
        #expect(!primaryBody.contains("pressNearbySubmitButton"))
        #expect(!primaryBody.contains("foregroundOpenAIVerificationContext"))
        #expect(deliverySource.contains("primaryCurrentInputSettleNanoseconds: UInt64 = 500_000_000"))
        // The rejected fast/slow experiment must not leave a recipient reader,
        // retry, or pipeline proof behind the ordinary current-input route.
        #expect(primaryBody.components(separatedBy: "CursorPaster.performAutoSend(").count == 2)
        #expect(primaryBody.components(separatedBy: "Task.sleep(").count == 2)
        for forbidden in ["PrimarySendReceipt", "PrimarySendPasteProof", "PrimarySendAttemptPolicy",
                          "primarySendPasteProof", "AXUIElementCopyAttributeValue"] {
            #expect(!primaryBody.contains(forbidden))
            if forbidden != "AXUIElementCopyAttributeValue" {
                #expect(!deliverySource.contains(forbidden))
            }
        }

        let engineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/VoiceInkEngine.swift"
            ),
            encoding: .utf8
        )
        let primaryStopStart = try #require(engineSource.range(
            of: "            case .primaryCurrentInput:"
        ))
        let secondChanceStart = try #require(engineSource.range(
            of: "            case .focusedDuringTranscription:",
            range: primaryStopStart.upperBound..<engineSource.endIndex
        ))
        let primaryStopBody = engineSource[
            primaryStopStart.lowerBound..<secondChanceStart.lowerBound
        ]
        #expect(primaryStopBody.contains("focusedInput: nil"))
        #expect(!primaryStopBody.contains("captureFocusedInput"))
        #expect(!primaryStopBody.contains("modeSnapshot"))
        #expect(!primaryStopBody.contains("prepareBackgroundDelivery"))

        let pipelineSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"
            ),
            encoding: .utf8
        )
        #expect(pipelineSource.contains(
            "pasteTargetForDelivery.resolvedAutoSendKey("
        ))
    }

    @MainActor
    @Test func exactForegroundAutoSendUsesSurfaceSpecificHandlingAndBoundsHIDRetry() throws {
        #expect(TranscriptionDelivery.foregroundAutoSendMethod(
            bundleIdentifier: "com.openai.codex",
            autoSendKey: .enter
        ) == .systemEvents)
        #expect(TranscriptionDelivery.foregroundAutoSendMethod(
            bundleIdentifier: "com.openai.chat",
            autoSendKey: .enter
        ) == .systemEvents)
        #expect(TranscriptionDelivery.foregroundAutoSendMethod(
            bundleIdentifier: "ru.keepcoder.Telegram",
            autoSendKey: .enter
        ) == .cgEvent)
        #expect(TranscriptionDelivery.foregroundAutoSendMethod(
            bundleIdentifier: "com.openai.codex",
            autoSendKey: .shiftEnter
        ) == .cgEvent)

        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let autoSendStart = try #require(source.range(
            of: "    private func performAutoSend("
        ))
        let feedbackStart = try #require(source.range(
            of: "    private func showAutoSendFailure(",
            range: autoSendStart.upperBound..<source.endIndex
        ))
        let autoSendBody = source[autoSendStart.lowerBound..<feedbackStart.lowerBound]

        #expect(autoSendBody.contains("foregroundAutoSendMethod"))
        #expect(autoSendBody.contains("method: sendMethod"))
        #expect(autoSendBody.contains("verification=pending"))
        #expect(autoSendBody.contains("retryUnpostedForegroundOpenAIReturn"))
        #expect(autoSendBody.contains("case .commandPosted, .dispatchUnconfirmed:"))
        #expect(autoSendBody.contains("canPost: hasOriginalDraft"))
        #expect(autoSendBody.contains("snapshot.text == context.textBeforeSubmit"))
        #expect(autoSendBody.contains("Self.foregroundInputEventCounters() == context.inputCounters"))
        #expect(autoSendBody.contains("outcome=indeterminate"))
        #expect(!autoSendBody.contains("frontmostApplication"))
        #expect(autoSendBody.contains("case .actionGuardRefused:"))
        #expect(autoSendBody.contains("return .needsNonActivatingExactInput"))
        #expect(autoSendBody.contains("foregroundOpenAIVerificationContext"))
        #expect(!autoSendBody.contains("pressNearbySubmitButton"))
        #expect(!autoSendBody.contains("performAuthenticatedTargetedReturn"))
        #expect(autoSendBody.contains("method: .cgEvent"))
    }

    @Test func autoSendFailureWarningStaysVisibleButSilent() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let deliverySource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let failureStart = try #require(deliverySource.range(
            of: "    private func showAutoSendFailure("
        ))
        let nextFunction = try #require(deliverySource.range(
            of: "    private func handleMissingPasteTarget(",
            range: failureStart.upperBound..<deliverySource.endIndex
        ))
        let failureBody = deliverySource[
            failureStart.lowerBound..<nextFunction.lowerBound
        ]

        #expect(failureBody.contains("type: .error"))
        #expect(failureBody.contains("playSound: false"))

        let notificationSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Notifications/NotificationManager.swift"
            ),
            encoding: .utf8
        )
        #expect(notificationSource.contains("playSound: Bool = true"))
        #expect(notificationSource.contains("if type == .error && playSound"))
    }

    @MainActor
    @Test func secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt() async {
        let session = RecordingSession()
        let destinationMode = ModeConfig(
            name: "Codex destination",
            isAIEnhancementEnabled: true,
            isTextFormattingEnabled: true,
            outputMode: .paste,
            autoSendKey: .enter
        )
        let retargeted = RecordingPasteTarget(
            destination: .focusedDuringTranscription,
            focusedInput: nil,
            mode: destinationMode
        )

        #expect(session.retargetPaste(to: retargeted))
        let acceptedPulse = session.iconActionPulse
        #expect(acceptedPulse?.icon == .lockedDestination)
        #expect(session.lockedDestinationIconActionPulseID == acceptedPulse?.id)
        #expect(session.currentFocusIconActionPulseID == nil)
        let resolvedTarget = await session.resolvePasteTargetForDelivery()
        #expect(resolvedTarget.destination == .focusedDuringTranscription)
        #expect(resolvedTarget.autoSendKey == .enter)
        #expect(resolvedTarget.mode == destinationMode)
        #expect(resolvedTarget.mode?.isAIEnhancementEnabled == true)
        #expect(resolvedTarget.mode?.isTextFormattingEnabled == true)
        #expect(!session.retargetPaste(to: RecordingPasteTarget(destination: .recordingStart, focusedInput: nil)))
        #expect(session.pasteTarget.destination == .focusedDuringTranscription)
        #expect(session.iconActionPulse == acceptedPulse)
    }

    @MainActor
    @Test func terminalAutomationIdentityRequiresExactWindowAndTTYPair() {
        let capturedContents =
            "stable Claude Code output line long enough\n$ ready\n"
        let encodedCapture =
            "8123\n/dev/ttys004\n2\n\(capturedContents.count)\n"
            + capturedContents + "\n"
        #expect(
            FocusLockService.terminalCaptureScriptResult(encodedCapture)
                == FocusLockService.TerminalCaptureScriptResult(
                    windowID: 8123,
                    sessionIdentity: "/dev/ttys004",
                    siblingSessionCount: 2,
                    contents: capturedContents
                )
        )
        #expect(FocusLockService.terminalCaptureScriptResult(
            "not-a-window\n/dev/ttys004\n2\n\(capturedContents.count)\n"
                + capturedContents
        ) == nil)
        #expect(FocusLockService.terminalCaptureScriptResult(
            "8123\n/dev/ttys004\n0\n\(capturedContents.count)\n"
                + capturedContents
        ) == nil)

        let anchors = FocusLockService.terminalContentAnchors(
            """
            stable Claude Code output line long enough
            another distinctive terminal line for identity
            """
        )
        #expect(FocusLockService.terminalDecisionFingerprintMatches(
            captured: anchors,
            native: anchors
                + ["new terminal output line after the recording began"],
            siblingSessionCount: 2
        ))
        #expect(!FocusLockService.terminalDecisionFingerprintMatches(
            captured: anchors,
            native: ["different terminal session content entirely"],
            siblingSessionCount: 2
        ))
        #expect(FocusLockService.terminalDecisionFingerprintMatches(
            captured: [],
            native: [],
            siblingSessionCount: 1
        ))
        #expect(!FocusLockService.terminalDecisionFingerprintMatches(
            captured: [],
            native: [],
            siblingSessionCount: 2
        ))

        let before = "$ ready "
        let after = "$ ready become jarvis\n"
        let encodedDelivery =
            "8123\n/dev/ttys004\n\(before.count)\n\(after.count)\n"
            + before + after + "\n"
        #expect(
            FocusLockService.terminalNativeScriptResult(encodedDelivery)
                == FocusLockService.TerminalNativeScriptResult(
                    windowID: 8123,
                    sessionIdentity: "/dev/ttys004",
                    previousContents: before,
                    currentContents: after
                )
        )
        #expect(FocusLockService.terminalNativeScriptResult(
            "8124\n/dev/ttys999\n4\n9999\nshort"
        ) == nil)
    }

    @MainActor
    @Test func nativeTerminalDeliveryRequiresNewTextAndPromptTransition() {
        #expect(TranscriptionDelivery.classifyNativeTerminalDelivery(
            from: "$ ready ",
            to: "$ ready become jarvis\nresponse",
            insertedText: "become jarvis"
        ) == .verified)
        #expect(TranscriptionDelivery.classifyNativeTerminalDelivery(
            from: "$ ready ",
            to: "$ ready become jarvis",
            insertedText: "become jarvis"
        ) == .modifiedWithoutSubmit)
        #expect(TranscriptionDelivery.classifyNativeTerminalDelivery(
            from: "$ ready ",
            to: "$ ready ",
            insertedText: "become jarvis"
        ) == .unchanged)
        #expect(TranscriptionDelivery.classifyNativeTerminalDelivery(
            from: "old become jarvis\n$ ready ",
            to: "repainted Claude TUI without a shared buffer boundary",
            insertedText: "become jarvis"
        ) == .unreadable)
        #expect(FocusLockService.terminalTextIsSafeForSingleNativeOperation(
            "become jarvis"
        ))
        #expect(!FocusLockService.terminalTextIsSafeForSingleNativeOperation(
            "first command\nsecond command"
        ))
    }

    @MainActor
    @Test func terminalAppleScriptTransportIsAtomicBoundedAndNextOnly() throws {
        let plain = FocusLockService.appleScriptLiteral("plain")
        let controls = FocusLockService.appleScriptLiteral("a\nb\r\tc")
        let quotesAndSlash = FocusLockService.appleScriptLiteral(
            "say \"hi\" \\ now"
        )
        #expect(plain == "\"plain\"")
        #expect(
            controls
                == "\"a\" & (ASCII character 10) & \"b\" & (ASCII character 13) & (ASCII character 9) & \"c\""
        )
        #expect(quotesAndSlash == "\"say \\\"hi\\\" \\\\ now\"")

        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let focusSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Modes/FocusLockService.swift"
            ),
            encoding: .utf8
        )
        let nativeStart = try #require(focusSource.range(
            of: "    func performTerminalTextDelivery("
        ))
        let nativeEnd = try #require(focusSource.range(
            of: "    func backgroundDeliveryBoundaryMatches(",
            range: nativeStart.upperBound..<focusSource.endIndex
        ))
        let nativeBody = focusSource[
            nativeStart.lowerBound..<nativeEnd.lowerBound
        ]
        #expect(nativeBody.components(separatedBy: "do script").count - 1 == 1)
        #expect(nativeBody.contains("autoSendKey == .enter"))
        #expect(nativeBody.contains("terminalAutomationTarget"))
        #expect(!nativeBody.contains("typeTextIntoPreparedTargetedProcess"))
        #expect(!nativeBody.contains("performAutoSend"))

        let deliverySource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Transcription/Engine/TranscriptionDelivery.swift"
            ),
            encoding: .utf8
        )
        let exactStart = try #require(deliverySource.range(
            of: "    private func deliverToBackgroundExactInput("
        ))
        let exactEnd = try #require(deliverySource.range(
            of: "    private func deliverToNativeTerminalSession(",
            range: exactStart.upperBound..<deliverySource.endIndex
        ))
        let exactPrefix = deliverySource[
            exactStart.lowerBound..<exactEnd.lowerBound
        ]
        let terminalBranch = try #require(exactPrefix.range(
            of: "requiresNativeTerminalSessionBinding"
        ))
        let genericRead = try #require(exactPrefix.range(
            of: "backgroundInputText("
        ))
        #expect(terminalBranch.lowerBound < genericRead.lowerBound)

        let primaryStart = try #require(deliverySource.range(
            of: "    private func deliverPrimaryToCurrentSystemInput("
        ))
        let primaryEnd = try #require(deliverySource.range(
            of: "    private func deliverToBackgroundExactInput(",
            range: primaryStart.upperBound..<deliverySource.endIndex
        ))
        let primaryBody = deliverySource[
            primaryStart.lowerBound..<primaryEnd.lowerBound
        ]
        #expect(!primaryBody.contains("Terminal"))
        #expect(!primaryBody.contains("AppleScript"))
        #expect(!primaryBody.contains("terminalNativeAtomic"))

        let runnerSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Services/BoundedAppleScriptRunner.swift"
            ),
            encoding: .utf8
        )
        #expect(runnerSource.contains("process.arguments = [\"-\"]"))
        #expect(runnerSource.contains("SIGKILL"))
        #expect(!runnerSource.contains("do shell script"))
    }

    @Test func boundedAppleScriptErrorsNeverExposeTerminalDiagnostics() {
        let secret = "SyntheticPrivateTranscriptAndTTY"
        let error = BoundedAppleScriptError.redactedNonZeroExit(
            status: 17,
            untrustedStderr: "Terminal rejected \(secret)"
        )
        #expect(error.localizedDescription == "osascript exited with status 17")
        #expect(!error.localizedDescription.contains(secret))
    }

    @Test func boundedAppleScriptRunnerKillsTimedOutHelper() async {
        let startedAt = ProcessInfo.processInfo.systemUptime
        do {
            _ = try await BoundedAppleScriptRunner.run(
                source: "delay 5",
                timeout: 0.1
            )
            Issue.record("Expected the delayed AppleScript helper to time out")
        } catch let error as BoundedAppleScriptError {
            guard case .timeout(let seconds) = error else {
                Issue.record("Unexpected bounded AppleScript error: \(error)")
                return
            }
            #expect(seconds == 0.1)
        } catch {
            Issue.record("Unexpected AppleScript runner error: \(error)")
        }

        #expect(ProcessInfo.processInfo.systemUptime - startedAt < 2.0)
    }

    @Test func appleScriptPasteUsesTheBoundedOffMainRunner() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paster = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Paste/CursorPaster.swift"
            ),
            encoding: .utf8
        )
        let start = try #require(paster.range(
            of: "    private static func pasteUsingAppleScript() async -> Bool {"
        ))
        let end = try #require(paster.range(
            of: "    // MARK: - CGEvent paste",
            range: start.upperBound..<paster.endIndex
        ))
        let body = paster[start.lowerBound..<end.lowerBound]

        #expect(body.contains("BoundedAppleScriptRunner.run("))
        #expect(body.contains("timeout: appleScriptPasteTimeout"))
        #expect(!body.contains("executeAndReturnError"))
        #expect(!body.contains("NSAppleScript"))
    }

    @Test func systemEventsAutoSendUsesOneBoundedOffMainAttempt() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paster = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "VoiceInk/Paste/CursorPaster.swift"
            ),
            encoding: .utf8
        )
        let start = try #require(paster.range(
            of: "    private static func issueAutoSendUsingSystemEvents("
        ))
        let end = try #require(paster.range(
            of: "    @MainActor\n    private static func issueAutoSendUsingCGEvent(",
            range: start.upperBound..<paster.endIndex
        ))
        let body = paster[start.lowerBound..<end.lowerBound]

        #expect(body.contains(") async -> AutoSendResult"))
        #expect(body.contains("BoundedAppleScriptRunner.run("))
        #expect(body.contains("timeout: systemEventsAutoSendTimeout"))
        #expect(body.contains("retry=false"))
        #expect(body.contains("return .dispatchUnconfirmed"))
        #expect(String(body).components(
            separatedBy: "BoundedAppleScriptRunner.run("
        ).count == 2)
        #expect(!body.contains("executeAndReturnError"))
        #expect(!body.contains("NSAppleScript"))
        #expect(!body.contains("issueAutoSendUsingCGEvent"))
    }

    @MainActor
    @Test func recorderIconPulseMapsPrimaryAndNextRoutesToSeparateIcons() {
        let session = RecordingSession()

        session.signalDestinationAction(.primaryCurrentInput)
        let primaryPulse = session.iconActionPulse
        #expect(primaryPulse?.icon == .currentFocus)
        #expect(session.currentFocusIconActionPulseID == primaryPulse?.id)
        #expect(session.lockedDestinationIconActionPulseID == nil)

        session.signalDestinationAction(.recordingStart)
        let nextPulse = session.iconActionPulse
        #expect(nextPulse?.icon == .lockedDestination)
        #expect(nextPulse?.id != primaryPulse?.id)
        #expect(session.currentFocusIconActionPulseID == nil)
        #expect(session.lockedDestinationIconActionPulseID == nextPulse?.id)
    }

    @MainActor
    @Test func neutralPasteTargetModeDoesNotFallBackToCurrentMode() {
        let formatting = ModeRuntimeResolver.pasteTargetTranscriptionFormattingConfiguration(
            mode: nil
        )
        let output = ModeRuntimeResolver.pasteTargetOutputConfiguration(mode: nil)

        #expect(formatting.mode == nil)
        #expect(output.mode == nil)
        #expect(output.outputMode == .paste)
        #expect(output.autoSendKey == .none)
        #expect(output.customCommand == nil)
    }

    @MainActor
    @Test func explicitTriggerWordModeOverridesDestinationWithoutReadingGlobalMode() {
        let session = RecordingSession()
        let destinationMode = ModeConfig(
            name: "Destination",
            isAIEnhancementEnabled: false,
            autoSendKey: .enter
        )
        let triggerMode = ModeConfig(
            name: "Explicit trigger",
            isAIEnhancementEnabled: true,
            outputMode: .respond
        )

        #expect(session.retargetPaste(to: RecordingPasteTarget(
            destination: .focusedDuringTranscription,
            focusedInput: nil,
            mode: destinationMode
        )))
        session.applyTriggerWordModeOverride(triggerMode)

        #expect(session.postProcessingMode == triggerMode)
        #expect(session.pasteTarget.autoSendKey == .enter)
    }

    @MainActor
    @Test func postProcessingModeFollowsTriggerThenPrimaryCurrentThenNextDestination() {
        let currentMode = ModeConfig(
            name: "Current",
            isAIEnhancementEnabled: false
        )
        let destinationMode = ModeConfig(
            name: "Destination",
            isAIEnhancementEnabled: false
        )
        let triggerMode = ModeConfig(
            name: "Trigger",
            isAIEnhancementEnabled: false
        )

        #expect(RecordingSession.resolvePostProcessingMode(
            triggerWordModeOverride: nil,
            destination: .primaryCurrentInput,
            currentMode: currentMode,
            destinationMode: destinationMode
        ) == currentMode)

        for destination in [
            RecordingPasteDestination.recordingStart,
            .focusedDuringTranscription
        ] {
            #expect(RecordingSession.resolvePostProcessingMode(
                triggerWordModeOverride: nil,
                destination: destination,
                currentMode: currentMode,
                destinationMode: destinationMode
            ) == destinationMode)
            #expect(RecordingSession.resolvePostProcessingMode(
                triggerWordModeOverride: triggerMode,
                destination: destination,
                currentMode: currentMode,
                destinationMode: destinationMode
            ) == triggerMode)
        }

        #expect(RecordingSession.resolvePostProcessingMode(
            triggerWordModeOverride: triggerMode,
            destination: .primaryCurrentInput,
            currentMode: currentMode,
            destinationMode: destinationMode
        ) == triggerMode)
    }

    @MainActor
    @Test func contextAnchorScanSkipsGeometryAndValuesForNonTextControls() {
        var frameReads: [Int] = []
        var valueReads: [Int] = []
        let anchors = FocusLockService.collectContextAnchors(
            elements: Array(0..<100),
            region: CGRect(x: 0, y: 0, width: 100, height: 100),
            isExcluded: { $0 == 99 },
            role: { $0 >= 95 ? kAXStaticTextRole : kAXGroupRole },
            relativeFrame: { index in
                frameReads.append(index)
                return CGRect(x: index == 98 ? 200 : 0, y: 0, width: 10, height: 10)
            },
            value: { index in
                valueReads.append(index)
                return "Stable document context for element \(index)"
            }
        )
        #expect(frameReads == [95, 96, 97, 98])
        #expect(valueReads == [95, 96, 97])
        #expect(anchors.count == 3)
    }

    @MainActor
    @Test func contextAnchorScanPreservesOriginalFullTreeFingerprint() {
        struct Node {
            let role: String?
            let frame: CGRect?
            let value: String?
            var excluded = false
        }
        let region = CGRect(x: 0, y: 0, width: 100, height: 100)
        var nodes = (0..<40).map { index in
            Node(
                role: [kAXStaticTextRole, kAXTextAreaRole, kAXTextFieldRole][index % 3],
                frame: CGRect(x: 0, y: 0, width: 10, height: 10),
                value: "Document \(index)  anchor\n" + String(repeating: "x", count: index + 25)
            )
        }
        nodes += [
            nodes[10],
            Node(role: kAXStaticTextRole, frame: nil,
                 value: "Unreadable geometry retains the original semantic anchor"),
            Node(role: kAXStaticTextRole, frame: region.offsetBy(dx: 200, dy: 0),
                 value: "Outside the captured content region must remain excluded"),
            Node(role: kAXButtonRole, frame: region,
                 value: "A button must never become a document text anchor"),
            Node(role: kAXTextAreaRole, frame: region,
                 value: "The captured composer itself must remain excluded", excluded: true),
            Node(role: kAXTextFieldRole, frame: region, value: "Do anything"),
            Node(role: kAXTextFieldRole, frame: region, value: "Ask for follow-up changes"),
            Node(role: nil, frame: region, value: "Unknown role is not a semantic anchor"),
            Node(role: kAXStaticTextRole, frame: region, value: nil),
            Node(role: kAXStaticTextRole, frame: region,
                 value: "Long anchor " + String(repeating: "z", count: 300))
        ]

        // Frozen pre-optimization selector: scan every node, filter by region first,
        // normalize/deduplicate, and keep the longest 16. Do not bless a faster scan
        // that narrows the tree or weakens the independently matched task identity.
        var original: [String] = []
        var seen = Set<String>()
        for node in nodes {
            if node.excluded { continue }
            if let frame = node.frame, !region.intersects(frame) { continue }
            guard [kAXStaticTextRole, kAXTextAreaRole, kAXTextFieldRole].contains(node.role ?? ""),
                  let rawValue = node.value else { continue }
            let normalized = rawValue.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard normalized.count >= 20,
                  normalized != "Ask for follow-up changes",
                  normalized != "Do anything" else { continue }
            let anchor = String(normalized.prefix(180))
            if seen.insert(anchor).inserted { original.append(anchor) }
        }
        original = Array(original.sorted { $0.count > $1.count }.prefix(16))
        let optimized = FocusLockService.collectContextAnchors(
            elements: nodes, region: region, isExcluded: { $0.excluded },
            role: { $0.role }, relativeFrame: { $0.frame }, value: { $0.value }
        )
        #expect(optimized == original)
        #expect(optimized.count == 16)
        #expect(optimized.first?.count == 180)
    }

    @MainActor
    @Test func contextAnchorScanWithoutRegionNeverReadsGeometry() {
        var frameReads = 0
        let anchors = FocusLockService.collectContextAnchors(
            elements: [0, 1], region: nil, isExcluded: { _ in false },
            role: { _ in kAXStaticTextRole },
            relativeFrame: { _ in frameReads += 1; return nil },
            value: { _ in "One stable duplicate document anchor" }
        )
        #expect(frameReads == 0)
        #expect(anchors == ["One stable duplicate document anchor"])
    }

    @Test func contextAnchorGeometryReusesOnlyTheCurrentScanWindowFrame() throws {
        let source = try repositorySource("VoiceInk/Modes/FocusLockService.swift")
        let scan = try #require(source.range(of: "    private func contextAnchors("))
        let region = try #require(source.range(of: "    private func contentRegion("))
        let scanBody = String(source[scan.lowerBound..<region.lowerBound])
        #expect(scanBody.contains("let elements = contextAnchorNodes(in: window)"))
        #expect(scanBody.contains("let windowFrame = region == nil ? nil : frame(of: window)"))
        #expect(scanBody.contains("self.relativeFrame(of: $0.element, in: window, windowFrame: windowFrame)"))
        #expect(!scanBody.contains("cachedContext"))
        let owningWindow = try #require(source.range(of: "    private func owningWindow("))
        let regionBody = String(source[region.lowerBound..<owningWindow.lowerBound])
        #expect(regionBody.contains("windowFrame: windowFrame"))
        #expect(source.contains("let windowFrame = windowFrame ?? frame(of: window)"))
    }

    @Test func startupTimingTelemetryDoesNotChangeShortcutDecisionClocks() throws {
        let monitor = try repositorySource("VoiceInk/Shortcuts/ShortcutMonitor.swift")
        #expect(monitor.contains("let receivedAt = ProcessInfo.processInfo.systemUptime"))
        #expect(monitor.contains("eventTime: receivedAt"))
        #expect(monitor.contains("if !primaryWasDown, shortcuts[.primaryRecording]?.isDown == true"))
        #expect(!monitor.contains("eventTime: Double(event.timestamp)"))
        let manager = try repositorySource("VoiceInk/Shortcuts/RecordingShortcutManager.swift")
        #expect(manager.contains("ProcessInfo.processInfo.systemUptime - eventTime"))
    }

    @MainActor
    @Test func exactInputContextFingerprintFailsClosedAcrossDifferentDocuments() {
        let captured = ["unique original task prompt", "stable original response"]

        #expect(FocusLockService.contextFingerprintMatches(
            captured: captured,
            current: ["stable original response", "unique original task prompt", "new reply"]
        ))
        #expect(!FocusLockService.contextFingerprintMatches(
            captured: captured,
            current: ["unique original task prompt", "different task response"]
        ))
        #expect(!FocusLockService.contextFingerprintMatches(
            captured: captured,
            current: []
        ))
    }

    @Test func dailyUpdateChecksUseSignedSparkleAndTheAllSessionQuitBoundary() throws {
        let defaults = try repositorySource("VoiceInk/AppDefaults.swift")
        let source = try repositorySource("VoiceInk/VoiceInk.swift")
        let delegate = try repositorySource("VoiceInk/AppDelegate.swift")
        let plist = try repositorySource("VoiceInk/Info.plist")
        #expect(defaults.contains("\"VIPPDailyUpdateChecksEnabled\": true"))
        #expect(AgentFlowUpdatePolicy.automaticCheckInterval == 86_400)
        #expect(source.contains("SPUStandardUpdaterController"))
        #expect(source.contains("appDelegate?.installUpdateWhenIdle(installHandler)"))
        #expect(delegate.contains("deferredUpdate.waitForIdle(changes: terminationActivityChanges)"))
        #expect(delegate.contains("if updateRelaunchRequested { return .terminateCancel }"))
        #expect(plist.contains("https://github.com/EthanSK/AgentFlow/releases/latest/download/appcast.xml"))
        #expect(!plist.contains("Beingpax/VoiceInk"))
        let metadata = try #require(PropertyListSerialization.propertyList(
            from: Data(plist.utf8), options: [], format: nil) as? [String: Any])
        let publicKey = try #require(metadata["SUPublicEDKey"] as? String)
        #expect(Data(base64Encoded: publicKey)?.count == 32)
    }

    @Test func menuBarLaunchAtLoginStatusIsLazyAndNotQueriedDuringViewConstruction() throws {
        let menuBarSource = try repositorySource("VoiceInk/Views/MenuBarView.swift")

        // `LaunchAtLogin.isEnabled` synchronously asks ServiceManagement for the main app's
        // status. SwiftUI may construct the menu view during unrelated recorder updates, so the
        // query belongs behind the menu's real appearance boundary, never in a State initializer.
        #expect(!menuBarSource.contains(
            "@State private var launchAtLoginEnabled = LaunchAtLogin.isEnabled"
        ))
        #expect(menuBarSource.contains(
            "@State private var launchAtLoginEnabled = false"
        ))
        #expect(menuBarSource.contains(".onAppear {"))
        #expect(menuBarSource.contains(
            "launchAtLoginEnabled = LaunchAtLogin.isEnabled"
        ))
    }

    @Test func dailyUpdateNotificationDeduplicatesOwnReleasesAgainstInstalledBuild() {
        #expect(AgentFlowUpdatePolicy.installedReleaseTag(version: "2.0", build: "398") == "v2.0.398")
        #expect(AgentFlowUpdatePolicy.installedReleaseTag(version: nil, build: "398") == nil)
        #expect(AgentFlowUpdatePolicy.installedReleaseTag(version: "2.0", build: "bad") == nil)
        #expect(AgentFlowUpdatePolicy.isNewerRelease(
            "v2.0.399",
            than: "v2.0.398"
        ))
        #expect(AgentFlowUpdatePolicy.isNewerRelease(
            "V2.1",
            than: "2.0.398"
        ))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease(
            "v2.0.398",
            than: "2.0.398"
        ))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease(
            "v2.0.366",
            than: "v2.0.398"
        ))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease("v2.0.399-beta", than: "v2.0.398"))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease("v2..399", than: "v2.0.398"))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease("v2.0.399", than: "unknown"))
        #expect(!AgentFlowUpdatePolicy.isNewerRelease("v2.0.9999999999999999999999999", than: "v2.0.398"))
        #expect(AgentFlowUpdatePolicy.shouldNotify(
            releaseTag: "v2.0.399",
            installedTag: "v2.0.398",
            lastNotifiedTag: nil,
            checksEnabled: true
        ))
        #expect(!AgentFlowUpdatePolicy.shouldNotify(
            releaseTag: "v2.0.399",
            installedTag: "v2.0.398",
            lastNotifiedTag: "v2.0.399",
            checksEnabled: true
        ))
        #expect(!AgentFlowUpdatePolicy.shouldNotify(
            releaseTag: "v2.0.399",
            installedTag: "v2.0.398",
            lastNotifiedTag: nil,
            checksEnabled: false
        ))
        #expect(!AgentFlowUpdatePolicy.shouldNotify(
            releaseTag: "v2.0.366", installedTag: "v2.0.398", lastNotifiedTag: nil, checksEnabled: true
        ))
    }

    @Test func agentFlowUpdateRejectsForeignDraftPrereleaseAndMalformedReleaseLinks() throws {
        let ownURL = try #require(URL(string: "https://github.com/EthanSK/AgentFlow/releases/tag/v2.0.399"))
        let release = AgentFlowRelease(tagName: "v2.0.399", name: "Agent Flow v2.0.399",
                                       htmlURL: ownURL, draft: false, prerelease: false)
        #expect(AgentFlowUpdatePolicy.isPublishedOwnRelease(release))
        #expect(!AgentFlowUpdatePolicy.isPublishedOwnRelease(
            AgentFlowRelease(tagName: release.tagName, name: nil, htmlURL: ownURL, draft: true, prerelease: false)
        ))
        #expect(!AgentFlowUpdatePolicy.isPublishedOwnRelease(
            AgentFlowRelease(tagName: release.tagName, name: nil, htmlURL: ownURL, draft: false, prerelease: true)
        ))
        for value in [
            "https://github.com/Beingpax/VoiceInk/releases/tag/v2.0.399",
            "https://github.com/EthanSK/AgentFlow/releases/tag/v2.0.398",
            "http://github.com/EthanSK/AgentFlow/releases/tag/v2.0.399",
            "https://github.com.evil.example/EthanSK/AgentFlow/releases/tag/v2.0.399",
            "https://github.com/EthanSK/AgentFlow/releases/tag/v2.0.399?redirect=evil",
            "https://user@github.com/EthanSK/AgentFlow/releases/tag/v2.0.399"
        ] {
            #expect(!AgentFlowUpdatePolicy.isOwnReleaseURL(try #require(URL(string: value)), tag: release.tagName))
        }
        let data = Data(#"{"tag_name":"v2.0.399","name":"Agent Flow v2.0.399","html_url":"https://github.com/EthanSK/AgentFlow/releases/tag/v2.0.399","draft":false,"prerelease":false}"#.utf8)
        #expect(try JSONDecoder().decode(AgentFlowRelease.self, from: data) == release)
        let content = AgentFlowUpdateNotificationDelegate.content(for: release)
        #expect(content.title == "There’s an Agent Flow update")
        #expect(content.body == "v2.0.399 is available. Open the release to download it.")
        #expect(content.userInfo["agentFlowReleaseURL"] as? String == ownURL.absoluteString)
    }

    @Test func mainWindowFirstRunPlacementUsesTopRightOfChosenScreen() {
        let frame = WindowManager.topRightFrame(
            windowFrame: NSRect(x: 0, y: 0, width: 400, height: 300),
            visibleFrame: NSRect(x: 100, y: 200, width: 1_200, height: 800)
        )

        #expect(frame == NSRect(x: 876, y: 676, width: 400, height: 300))
    }

    @Test func mainWindowPlacementPersistsWithOneStableFrameName() throws {
        let source = try repositorySource("VoiceInk/WindowManager.swift")

        #expect(source.contains(
            "UserDefaults.standard.string(forKey: Self.mainWindowFrameDefaultsKey)"
        ))
        #expect(source.contains(
            "window.frameDescriptor"
        ))
        #expect(source.contains("window.setFrame(from: savedFrame)"))
        #expect(source.contains("func windowDidMove"))
        #expect(source.contains("func windowDidResize"))
        #expect(source.contains("func windowDidChangeScreen"))
        #expect(!source.contains("setFrameAutosaveName"))
        #expect(!source.contains("saveFrame(usingName:"))
        #expect(!source.contains("window.center()"))
    }

    private func repositorySource(_ relativePath: String) throws -> String {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: repositoryRoot.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

}

@MainActor
struct ShortcutTapRecoveryTests {
    enum TapLoss: CaseIterable {
        case invalidPort, timeout, userInput

        func recover(_ monitor: ShortcutMonitor) throws {
            switch self {
            case .invalidPort:
                // The monitor started in offline mode, so its port is genuinely nil.
                monitor.ensureEventTapHealthy(reason: "offline fixture")
            case .timeout, .userInput:
                let event = try #require(CGEvent(source: nil))
                let type: CGEventType = self == .timeout ? .tapDisabledByTimeout : .tapDisabledByUserInput
                #expect(!monitor.handleCGEvent(type: type, event: event))
            }
        }
    }

    private let flags: NSEvent.ModifierFlags = [.control, .option, .shift]

    private func route(_ monitor: ShortcutMonitor, _ type: CGEventType, key: Int,
                       flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) throws -> Bool {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp))
        event.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeatKey ? 1 : 0)
        return monitor.handleCGEvent(type: type, event: event)
    }

    private func drainCallbacks() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    @Test(arguments: [false, true])
    func replacingMonitorDiscardsRetiredQueuedEdges(oldDownDelivered: Bool) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var retired: [Bool] = []
        var current: [Bool] = []
        let bindings: [ShortcutAction: Shortcut] = [
            .primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags)
        ]
        #expect(monitor.start(shortcuts: bindings,
                              onKeyDown: { _, _ in retired.append(true) },
                              onKeyUp: { _, _ in retired.append(false) }, installSystemEventTap: false))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags))
        if oldDownDelivered {
            await drainCallbacks()
            #expect(try route(monitor, .keyUp, key: kVK_ANSI_F))
        }
        monitor.stop()
        #expect(monitor.start(shortcuts: bindings,
                              onKeyDown: { _, _ in current.append(true) },
                              onKeyUp: { _, _ in current.append(false) }, installSystemEventTap: false))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags))
        await drainCallbacks()
        #expect(retired == (oldDownDelivered ? [true] : []))
        #expect(current == [true])
        #expect(try route(monitor, .keyUp, key: kVK_ANSI_F))
        await drainCallbacks()
        #expect(current == [true, false])
    }

    @Test func repeatingUtilityLetterCancelsDeferredSecondaryWithoutRunningEitherAction() async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        let secondaryFlags: NSEvent.ModifierFlags = [.command, .option, .shift]
        var actions: [ShortcutAction] = []
        #expect(monitor.start(
            shortcuts: [.secondaryRecording: .modifierOnly(keyCode: nil, modifierFlags: secondaryFlags),
                        .openHistoryWindow: .key(keyCode: UInt16(kVK_ANSI_H), modifierFlags: secondaryFlags)],
            deferredModifierToggleActions: [.secondaryRecording],
            onKeyDown: { action, _ in actions.append(action) }, onKeyUp: { action, _ in actions.append(action) },
            installSystemEventTap: false
        ))
        for (key, raw) in [(kVK_Command, UInt(0x100008)), (kVK_Option, UInt(0x180028))] {
            _ = try route(monitor, .flagsChanged, key: key, flags: .init(rawValue: raw))
        }
        let fullChord = NSEvent.ModifierFlags(rawValue: 0x1a002a)
        #expect(try route(monitor, .flagsChanged, key: kVK_Shift, flags: fullChord))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_H, flags: fullChord, repeatKey: true))
        for (key, raw) in [(kVK_Shift, UInt(0x180028)), (kVK_Option, UInt(0x100008)), (kVK_Command, UInt(0))] {
            _ = try route(monitor, .flagsChanged, key: key, flags: .init(rawValue: raw))
        }
        #expect(!(try route(monitor, .keyUp, key: kVK_ANSI_H)))
        await drainCallbacks()
        #expect(actions.isEmpty)
    }

    @Test(arguments: TapLoss.allCases, [false, true])
    func recoveryPreservesQueuedRecordingPressAndBalancesOnce(loss: TapLoss, realUpAlreadyQueued: Bool) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var edges: [Bool] = []
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags)],
            onKeyDown: { _, _ in edges.append(true) }, onKeyUp: { _, _ in edges.append(false) },
            installSystemEventTap: false
        ))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags))
        if realUpAlreadyQueued {
            #expect(try route(monitor, .keyUp, key: kVK_ANSI_F))
        }
        try loss.recover(monitor)
        try loss.recover(monitor)
        await drainCallbacks()
        #expect(edges == [true, false])
    }

    @Test(arguments: TapLoss.allCases)
    func heldRecordingChordRecoversOnce(loss: TapLoss) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var edges: [Bool] = []
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags)],
            onKeyDown: { _, _ in edges.append(true) }, onKeyUp: { _, _ in edges.append(false) },
            installSystemEventTap: false
        ))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags))
        await drainCallbacks()
        #expect(edges == [true])
        try loss.recover(monitor)
        try loss.recover(monitor)
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags, repeatKey: true))
        #expect(!(try route(monitor, .keyDown, key: kVK_ANSI_J, flags: flags)))
        #expect(!(try route(monitor, .keyUp, key: kVK_ANSI_F)))
        await drainCallbacks()
        #expect(edges == [true, false])

        #expect(try route(monitor, .keyDown, key: kVK_ANSI_F, flags: flags))
        #expect(try route(monitor, .keyUp, key: kVK_ANSI_F))
        await drainCallbacks()
        #expect(edges == [true, false, true, false])
    }

    @Test(arguments: TapLoss.allCases)
    func lostUtilityReleaseNeverRunsUtility(loss: TapLoss) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var releases: [ShortcutAction] = []
        #expect(monitor.start(
            shortcuts: [.openHistoryWindow: .key(keyCode: UInt16(kVK_ANSI_H), modifierFlags: flags)],
            onKeyDown: { _, _ in }, onKeyUp: { action, _ in releases.append(action) },
            installSystemEventTap: false
        ))
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_H, flags: flags))
        try loss.recover(monitor)
        #expect(!(try route(monitor, .keyUp, key: kVK_ANSI_H)))
        await drainCallbacks()
        #expect(releases.isEmpty)
        #expect(try route(monitor, .keyDown, key: kVK_ANSI_H, flags: flags))
        #expect(try route(monitor, .keyUp, key: kVK_ANSI_H))
        await drainCallbacks()
        #expect(releases == [.openHistoryWindow])
    }

    @Test(arguments: TapLoss.allCases, [false, true])
    func physicalNextConsultsCurrentOwnerAfterLostRelease(loss: TapLoss, oldReleaseArrives: Bool) throws {
        let mousePID: pid_t = 4201
        let monitor = ShortcutMonitor(sourceApplicationBundleID: { $0 == mousePID ? "com.ethan.agentic-mouse" : nil })
        defer { monitor.stop() }
        var requests = 0
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags)],
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in },
            onNextTrackKeyDown: { requests += 1; return requests == 1 }, installSystemEventTap: false
        ))
        func mediaEvent(_ state: Int, sourcePID: pid_t = 0) throws -> Bool {
            let native = try #require(NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                data1: (Int(NX_KEYTYPE_NEXT) << 16) | (state << 8), data2: -1
            ))
            let event = try #require(native.cgEvent)
            event.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(sourcePID))
            let type = try #require(CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue)))
            return monitor.handleCGEvent(type: type, event: event)
        }
        #expect(try mediaEvent(Int(NX_KEYDOWN)))
        try loss.recover(monitor)
        try loss.recover(monitor)
        #expect(!(try mediaEvent(Int(NX_KEYDOWN), sourcePID: mousePID)))
        #expect(!(try mediaEvent(Int(NX_KEYUP), sourcePID: mousePID)))
        if oldReleaseArrives {
            #expect(try mediaEvent(Int(NX_KEYUP)))
            #expect(!(try mediaEvent(Int(NX_KEYUP))))
        }
        #expect(!(try mediaEvent(Int(NX_KEYDOWN))))
        #expect(!(try mediaEvent(Int(NX_KEYUP))))
        #expect(requests == 2)
    }

    @Test(arguments: TapLoss.allCases)
    func interruptedDeferredSecondaryDoesNotStartRecording(loss: TapLoss) async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var edges: [ShortcutAction] = []
        #expect(monitor.start(
            shortcuts: [.primaryRecording: .key(keyCode: UInt16(kVK_ANSI_F), modifierFlags: flags),
                        .secondaryRecording: .modifierOnly(keyCode: nil, modifierFlags: [.command, .option, .shift])],
            deferredModifierToggleActions: [.secondaryRecording],
            onKeyDown: { action, _ in edges.append(action) }, onKeyUp: { action, _ in edges.append(action) },
            installSystemEventTap: false
        ))
        let down = [(kVK_Command, UInt(0x100008)), (kVK_Option, UInt(0x180028)), (kVK_Shift, UInt(0x1a002a))]
        let up = [(kVK_Shift, UInt(0x180028)), (kVK_Option, UInt(0x100008)), (kVK_Command, UInt(0))]
        func send(_ sequence: [(Int, UInt)]) throws {
            for (key, rawFlags) in sequence {
                _ = try route(monitor, .flagsChanged, key: key, flags: .init(rawValue: rawFlags))
            }
        }
        try send(down)
        try loss.recover(monitor)
        try send(up)
        await drainCallbacks()
        #expect(edges.isEmpty)
        try send(down + up)
        await drainCallbacks()
        #expect(edges == [.primaryRecording, .primaryRecording])
    }
}
