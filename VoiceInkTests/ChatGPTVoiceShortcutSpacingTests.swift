import Foundation
import Testing
@testable import VoiceInkPlusPlus

// Virtual time and fake transports exercise ordering without a real Voice call. — GPT-6.1 Sol
private final class ShortcutTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 100
    func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return value }
    func advance(_ seconds: TimeInterval) { lock.lock(); value += seconds; lock.unlock() }
}

private actor ShortcutTestGap {
    private let clock: ShortcutTestClock
    private var waits: [TimeInterval] = []
    private var heldNumbers: Set<Int> = []
    private var pending: (seconds: TimeInterval, continuation: CheckedContinuation<Void, Error>)?
    init(clock: ShortcutTestClock) { self.clock = clock }
    func hold(_ number: Int) { heldNumbers.insert(number) }
    func count() -> Int { waits.count }
    func isWaiting() -> Bool { pending != nil }
    func durations() -> [TimeInterval] { waits }
    func wait(_ seconds: TimeInterval) async throws {
        try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            waits.append(seconds)
            if heldNumbers.remove(waits.count) != nil {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                    else { pending = (seconds, continuation) }
                }
            } else {
                clock.advance(seconds)
            }
        }, onCancel: { Task { await self.cancel() } })
    }
    func release() {
        guard let pending else { return }
        self.pending = nil
        clock.advance(pending.seconds)
        pending.continuation.resume()
    }
    private func cancel() {
        pending?.continuation.resume(throwing: CancellationError())
        pending = nil
    }
}

private actor ShortcutTestTransport: ChatGPTVoiceMuteTransport, ChatGPTVoiceSpeakerTransport {
    struct Post: Equatable, Sendable { let command: String; let at: TimeInterval }
    private let clock: ShortcutTestClock
    private var call: ChatGPTVoiceCall?
    private var inputRunning = true
    private var posts: [Post] = []
    private var nextSpeakerIsStart = true
    private var allowsMicrophone = true
    private var microphoneMuted = false
    private var controlsReadable = true
    init(clock: ShortcutTestClock) {
        self.clock = clock
        call = .init(applicationPID: 42, sessionID: UUID())
    }
    func snapshot() -> ChatGPTVoiceInputSnapshot? {
        .init(applicationPID: 42, isInputRunning: inputRunning,
              microphoneState: controlsReadable ? (microphoneMuted ? .muted : .listening) : nil,
              call: inputRunning ? call : nil)
    }
    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot,
                              toward target: ChatGPTVoiceMicrophoneState,
                              using authority: ChatGPTVoiceShortcutAuthority) -> Date? {
        guard allowsMicrophone, inputRunning, before.call == call, call != nil,
              controlsReadable, microphoneMuted != (target == .muted) else { return nil }
        posts.append(.init(command: target == .muted ? "mic mute" : "mic restore", at: clock.now()))
        microphoneMuted = target == .muted
        return Date()
    }
    func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) -> ChatGPTVoiceMicrophoneState? {
        return self.call == call ? (microphoneMuted ? .muted : .listening) : nil
    }
    func activeSpeakerCall() -> ChatGPTVoiceCall? { inputRunning ? call : nil }
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool) -> Date? {
        guard inputRunning, self.call == call, controlsReadable, fromMuted == !nextSpeakerIsStart else { return nil }
        posts.append(.init(command: nextSpeakerIsStart ? "speaker mute" : "speaker restore", at: clock.now()))
        nextSpeakerIsStart.toggle()
        return Date()
    }
    func recorded() -> [Post] { posts }
    func replaceCall() { call = .init(applicationPID: 42, sessionID: UUID()) }
    func endCall() { inputRunning = false; call = nil }
    func refuseMicrophone() { allowsMicrophone = false }
    func setStates(microphone: Bool, speaker: Bool, readable: Bool = true) {
        microphoneMuted = microphone; nextSpeakerIsStart = !speaker; controlsReadable = readable
    }
    func states() -> [Bool] { [microphoneMuted, !nextSpeakerIsStart] }
}

private struct ShortcutTestHarness {
    let clock: ShortcutTestClock
    let gap: ShortcutTestGap
    let transport: ShortcutTestTransport
    let coordinator: ChatGPTVoiceCaptureMuteCoordinator
    init(speakerEnabled: Bool = true) {
        let clock = ShortcutTestClock()
        let gap = ShortcutTestGap(clock: clock)
        let transport = ShortcutTestTransport(clock: clock)
        self.clock = clock
        self.gap = gap
        self.transport = transport
        coordinator = ChatGPTVoiceCaptureMuteCoordinator(
            transport: transport,
            speaker: .init(transport: transport, automaticControlEnabled: speakerEnabled),
            shortcutUptime: { clock.now() }, waitForShortcutGap: { try await gap.wait($0) })
    }
}

private func eventually(_ predicate: () async -> Bool) async -> Bool {
    // A yield count exhausted in 22ms under the hosted full suite. Give the
    // required actor work a real deadline and suspend between observations;
    // success stays immediate and virtual shortcut timing is unchanged. — GPT-6.1 Sol
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(5))
    while clock.now < deadline {
        if await predicate() { return true }
        do { try await Task.sleep(for: .milliseconds(5)) }
        catch { return false }
    }
    return await predicate()
}

struct ChatGPTVoiceShortcutSpacingTests {
    @Test func eachPreMutedControlRemainsExactlyAsItStarted() async {
        for microphone in [false, true] {
            for speaker in [false, true] {
                let h = ShortcutTestHarness()
                await h.transport.setStates(microphone: microphone, speaker: speaker)
                let lease = await h.coordinator.prepareForCapture()
                #expect(await h.transport.states() == [true, true])
                await h.coordinator.releaseCapture(lease)
                await h.coordinator.waitForPendingTransitionsForTesting()
                #expect(await h.transport.states() == [microphone, speaker])
                let posts = await h.transport.recorded().map(\.command)
                #expect(posts.filter { $0.hasPrefix("mic") }.count == (microphone ? 0 : 2))
                #expect(posts.filter { $0.hasPrefix("speaker") }.count == (speaker ? 0 : 2))
            }
        }
    }

    @Test func unreadablePanelNeverPostsEitherControl() async {
        let h = ShortcutTestHarness()
        await h.transport.setStates(microphone: false, speaker: true, readable: false)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
        #expect(await h.transport.states() == [false, true])
        #expect(await h.gap.count() == 0)
    }

    @Test func newerExternalUnmutePreventsBothInverseToggles() async {
        let h = ShortcutTestHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.transport.setStates(microphone: false, speaker: false)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(await h.transport.states() == [false, false])
    }

    @Test func readableBoundariesPostOnceWithThreeHundredMilliseconds() async throws {
        let h = ShortcutTestHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        let startGap = try #require(posts.count == 4 ? posts[1].at - posts[0].at : nil)
        let stopGap = posts[3].at - posts[2].at
        #expect(abs(startGap - 0.3) < 0.000_001)
        #expect(abs(stopGap - 0.3) < 0.000_001)
        #expect(await h.gap.count() == 2)
    }

    @Test func disabledSpeakerAddsNoGapToExistingMicrophonePair() async {
        let h = ShortcutTestHarness(speakerEnabled: false)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["mic mute", "mic restore"])
        #expect(await h.gap.count() == 0)
    }

    @Test func failedMicrophonePostDoesNotInventInverseOrRetry() async {
        let h = ShortcutTestHarness()
        await h.transport.refuseMicrophone()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "speaker restore"])
    }

    @Test func cancelledStartSkipsDelayedMicrophoneAndBalancesSpeakerOnce() async throws {
        let h = ShortcutTestHarness()
        await h.gap.hold(1)
        let start = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.gap.isWaiting() })
        start.cancel()
        let lease = await start.value
        // Explicit recorder cleanup and the cancellation cleanup may both arrive.
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "speaker restore"])
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func callReplacementDuringStartGapNeverTogglesReplacement() async throws {
        let h = ShortcutTestHarness()
        await h.gap.hold(1)
        let start = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.gap.isWaiting() })
        await h.transport.replaceCall()
        await h.gap.release()
        let lease = await start.value
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute"])
    }

    @Test func callEndingDuringStopGapSkipsDelayedInverse() async throws {
        let h = ShortcutTestHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.gap.hold(2)
        await h.coordinator.releaseCapture(lease)
        try #require(await eventually { await h.gap.isWaiting() })
        await h.transport.endCall()
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore"])
    }

    @Test func supersedingStartDuringGapPostsOnlyOneMicrophoneMute() async throws {
        let h = ShortcutTestHarness()
        await h.gap.hold(1)
        let firstStart = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.gap.isWaiting() })
        let secondStart = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.coordinator.hasQueuedLocalCaptureForTesting() })
        await h.gap.release()
        let first = await firstStart.value
        let second = await secondStart.value
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        await h.coordinator.releaseCapture(first)
        await h.coordinator.releaseCapture(second)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
    }

    @Test func replacementDuringStopGapCannotReceiveOldCallsInverse() async throws {
        let h = ShortcutTestHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.gap.hold(2)
        await h.coordinator.releaseCapture(lease)
        try #require(await eventually { await h.gap.isWaiting() })
        await h.transport.replaceCall()
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore"])
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func cancelledReplacementBeforeApplyingBalancesInheritedSpeaker() async throws {
        let h = ShortcutTestHarness()
        await h.gap.hold(1)
        let firstStart = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.gap.isWaiting() })
        let replacement = Task { await h.coordinator.prepareForCapture() }
        try #require(await eventually { await h.coordinator.hasQueuedLocalCaptureForTesting() })
        replacement.cancel()
        try #require(await eventually { !(await h.coordinator.hasQueuedLocalCaptureForTesting()) })
        await h.gap.release()
        let first = await firstStart.value
        let second = await replacement.value
        await h.coordinator.releaseCapture(first)
        await h.coordinator.releaseCapture(second)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "speaker restore"])
        #expect(!(await h.coordinator.stateForTesting().captureActive))
    }

    @Test func newLocalCaptureDuringStopGapInheritsMicrophoneWithoutExtraToggle() async throws {
        let h = ShortcutTestHarness()
        let first = await h.coordinator.prepareForCapture()
        await h.gap.hold(2)
        await h.coordinator.releaseCapture(first)
        try #require(await eventually { await h.gap.isWaiting() })
        let secondStart = Task { await h.coordinator.prepareForCapture() }
        // A snapshot-free actor barrier proves the new intent was accepted before release.
        try #require(await eventually { await h.coordinator.hasQueuedLocalCaptureForTesting() })
        await h.gap.release()
        let second = await secondStart.value
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore", "speaker mute"])
        await h.coordinator.releaseCapture(first)
        await h.coordinator.releaseCapture(second)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore", "speaker mute", "speaker restore", "mic restore"])
    }

    @Test func pendingPairedAcquireDuringStopGapHoldsMicrophoneUntilFinalOwnerEnds() async throws {
        let h = ShortcutTestHarness()
        let local = await h.coordinator.prepareForCapture()
        await h.gap.hold(2)
        await h.coordinator.releaseCapture(local)
        try #require(await eventually { await h.gap.isWaiting() })
        let source = "11111111-1111-4111-8111-111111111111"
        let session = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
        let acquire = Task { await h.coordinator.handlePairedRequest(.init(
            operation: .acquire, source: source, sequence: 1, session: session)) }
        try #require(await eventually { await h.coordinator.pendingPairedOwnerCountForTesting() == 1 })
        await h.gap.release()
        _ = await acquire.value
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore"])
        _ = await h.coordinator.handlePairedRequest(.init(
            operation: .release, source: source, sequence: 2, session: session))
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
    }
}

struct ChatGPTVoiceMicrophoneStateReadingTests {
    @Test func boundedReaderDefaultsOnAndPreservesExplicitOptOut() throws {
        let name = "VoiceMicrophoneReaderTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ChatGPTVoiceMicrophoneStateReading.isEnabled(in: defaults))
        #expect(!ChatGPTVoiceMicrophoneStateReading.automaticExposureEnabled)
        defaults.set(true, forKey: ChatGPTVoiceMicrophoneStateReading.preferenceKey)
        #expect(ChatGPTVoiceMicrophoneStateReading.isEnabled(in: defaults))
        defaults.set(false, forKey: ChatGPTVoiceMicrophoneStateReading.preferenceKey)
        #expect(!ChatGPTVoiceMicrophoneStateReading.isEnabled(in: defaults))
    }

    @Test func disabledProductionReaderReturnsBeforeAnyUIReadOrReadbackWait() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let transport = try String(contentsOf: root.appendingPathComponent(
            "VoiceInk/Services/ChatGPTVoiceCaptureMuteCoordinator.swift"), encoding: .utf8)
        let preparation = try String(contentsOf: root.appendingPathComponent(
            "VoiceInk/Services/ChatGPTVoiceAccessibilityPreparation.swift"), encoding: .utf8)
        #expect(transport.contains("static func microphoneState(applicationPID: pid_t) -> ChatGPTVoiceMicrophoneState? {\n        guard ChatGPTVoiceMicrophoneStateReading.isEnabled() else { return nil }"))
        #expect(transport.contains("func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceMicrophoneState? {\n        guard ChatGPTVoiceMicrophoneStateReading.isEnabled() else { return nil }"))
        let start = try #require(preparation.range(of: "func startForApplication()"))
        let observer = try #require(preparation.range(of: "NSWorkspace.shared.notificationCenter"))
        let prefix = preparation[start.lowerBound..<observer.lowerBound]
        #expect(prefix.contains("guard ChatGPTVoiceMicrophoneStateReading.isEnabled() else"))
        #expect(prefix.contains("guard ChatGPTVoiceMicrophoneStateReading.automaticExposureEnabled else"))
        #expect(transport.contains("accessibilityLabel: String"))
    }
}

// Actual coordinator/speaker actors with virtual time. No real AX, audio, keys,
// browser or Voice call is accessed. Each post is a real *toggle* of native state,
// so an unwanted second press visibly undoes the first; the label can lag that
// native state, as Codex's Voice controls do. — Claude Opus 5.5
private actor BackgroundResolutionTransport: ChatGPTVoiceMuteTransport, ChatGPTVoiceSpeakerTransport {
    struct Post: Sendable { let command: String; let at: TimeInterval; let call: ChatGPTVoiceCall }
    private struct Channel {
        var muted = false
        var previous = false
        var changedAt = -TimeInterval.infinity
        var ignoredPosts = 0
        var refusedPosts = 0
        var attempts = 0
        var pendingEffectTimes: [TimeInterval] = []
        var unknownReads = 0
        var reads = 0
        func label(now: TimeInterval, lag: TimeInterval) -> Bool { now - changedAt < lag ? previous : muted }
        mutating func toggle(at now: TimeInterval) { previous = muted; muted.toggle(); changedAt = now }
        mutating func set(_ value: Bool) {
            muted = value; previous = value; changedAt = -.infinity
            pendingEffectTimes.removeAll()
        }
        mutating func applyDueEffects(at now: TimeInterval) {
            while let next = pendingEffectTimes.first, next <= now {
                toggle(at: next)
                pendingEffectTimes.removeFirst()
            }
        }
        mutating func acceptPostedToggle(at now: TimeInterval, lag: TimeInterval) {
            if ignoredPosts > 0 { ignoredPosts -= 1; return }
            if lag == 0 { toggle(at: now) }
            else { pendingEffectTimes.append(now + lag) }
        }
        mutating func canPost() -> Bool {
            attempts += 1
            if refusedPosts == 0 { return true }
            refusedPosts -= 1
            return false
        }
    }
    let clock: ShortcutTestClock
    let originalCall = ChatGPTVoiceCall(applicationPID: 42, sessionID: UUID())
    private var call: ChatGPTVoiceCall?
    private var reportsRunningInput = true
    private var unknownCallReadsRemaining = 0
    private var boundaryReads = 0
    private var microphone = Channel()
    private var speaker = Channel()
    private var labelLag: TimeInterval = 0
    private var deliveryLag: TimeInterval = 0
    private var readDuration: TimeInterval = 0
    private var controlsUnavailableUntil: TimeInterval?
    private var posts: [Post] = []
    private var holdRead = false
    private var blockedRead: CheckedContinuation<Void, Never>?
    private var holdMicPostReturn = false
    private var heldMicPost: CheckedContinuation<Void, Never>?

    init(clock: ShortcutTestClock) { self.clock = clock; call = originalCall }
    func configure(microphone: Bool = false, speaker: Bool = false, unknownMic: Int = 0,
                   unknownSpeaker: Int = 0, ignoredMicPosts: Int = 0, ignoredSpeakerPosts: Int = 0,
                   labelLag: TimeInterval = 0, readDuration: TimeInterval = 0) {
        self.microphone.set(microphone); self.speaker.set(speaker)
        self.microphone.unknownReads = unknownMic; self.speaker.unknownReads = unknownSpeaker
        self.microphone.ignoredPosts = ignoredMicPosts; self.speaker.ignoredPosts = ignoredSpeakerPosts
        self.labelLag = labelLag; self.readDuration = readDuration
    }
    func setCommandBehavior(labelLag: TimeInterval = 0, deliveryLag: TimeInterval = 0,
                            ignored: Int = 0, refused: Int = 0) {
        self.labelLag = labelLag
        self.deliveryLag = deliveryLag
        microphone.ignoredPosts = ignored
        speaker.ignoredPosts = ignored
        microphone.refusedPosts = refused
        speaker.refusedPosts = refused
    }

    private func read(_ channel: inout Channel) -> Bool? {
        channel.applyDueEffects(at: clock.now())
        channel.reads += 1
        if let controlsUnavailableUntil, clock.now() < controlsUnavailableUntil { return nil }
        if channel.unknownReads > 0 { channel.unknownReads -= 1; return nil }
        return channel.label(now: clock.now(), lag: labelLag)
    }
    func snapshot() async -> ChatGPTVoiceInputSnapshot? {
        await captureBoundarySnapshot(readMicrophone: true)
    }
    func captureBoundarySnapshot(readMicrophone: Bool) async -> ChatGPTVoiceInputSnapshot? {
        boundaryReads += 1
        if holdRead {
            holdRead = false
            await withCheckedContinuation { blockedRead = $0 }
        }
        clock.advance(readDuration)
        if unknownCallReadsRemaining > 0 {
            unknownCallReadsRemaining -= 1
            return .init(applicationPID: 42, isInputRunning: reportsRunningInput, microphoneState: nil,
                         call: nil, hasUncertainCallIdentity: true)
        }
        let state = readMicrophone && call != nil ? read(&microphone) : nil
        return .init(applicationPID: 42, isInputRunning: call != nil && reportsRunningInput,
                     microphoneState: state.map { $0 ? .muted : .listening }, call: call)
    }
    func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) -> ChatGPTVoiceMicrophoneState? { nil }
    func activeSpeakerCall() -> ChatGPTVoiceCall? { call }
    func speakerObservation(for call: ChatGPTVoiceCall) -> ChatGPTVoiceSpeakerObservation? {
        guard self.call == call, let muted = read(&speaker) else { return nil }
        return .init(call: call, isMuted: muted, observedAt: Date(timeIntervalSince1970: clock.now()))
    }
    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot,
        toward target: ChatGPTVoiceMicrophoneState, using authority: ChatGPTVoiceShortcutAuthority) -> Date? { nil }
    // Mirrors the production boundary: same call, deadline, a label that still
    // needs the change, then the permit-guarded dispatch.
    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot,
        toward target: ChatGPTVoiceMicrophoneState, using authority: ChatGPTVoiceShortcutAuthority,
        beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard let call, before.call == call, clock.now() < beforeDeadline,
              microphone.label(now: clock.now(), lag: labelLag) != (target == .muted),
              permit.performIfValid({ true }), microphone.canPost() else { return nil }
        posts.append(.init(command: target == .muted ? "mic mute" : "mic restore", at: clock.now(), call: call))
        microphone.acceptPostedToggle(at: clock.now(), lag: deliveryLag)
        let attemptedAt = Date(timeIntervalSince1970: clock.now())
        if holdMicPostReturn {
            // The key events are already out; cancellation may now arrive before
            // the coordinator learns about them.
            holdMicPostReturn = false
            await withCheckedContinuation { heldMicPost = $0 }
        }
        return attemptedAt
    }
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool) -> Date? { nil }
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool,
        beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) -> Date? {
        guard self.call == call, clock.now() < beforeDeadline,
              speaker.label(now: clock.now(), lag: labelLag) == fromMuted,
              permit.performIfValid({ true }), speaker.canPost() else { return nil }
        posts.append(.init(command: fromMuted ? "speaker restore" : "speaker mute", at: clock.now(), call: call))
        speaker.acceptPostedToggle(at: clock.now(), lag: deliveryLag)
        return Date(timeIntervalSince1970: clock.now())
    }
    func recorded() -> [Post] { posts }
    func reads() -> [Int] { [microphone.reads, speaker.reads] }
    func boundaryReadCount() -> Int { boundaryReads }
    func reportRunningInput(_ running: Bool) { reportsRunningInput = running }
    func reportUnknownCallForReads(_ count: Int) { unknownCallReadsRemaining = count }
    func endCall() { call = nil }
    /// Actual native state, independent of any lagging label.
    func states() -> [Bool] {
        microphone.applyDueEffects(at: clock.now())
        speaker.applyDueEffects(at: clock.now())
        return [microphone.muted, speaker.muted]
    }
    func dispatchAttempts() -> [Int] { [microphone.attempts, speaker.attempts] }
    func setUnknown(microphone: Int, speaker: Int) {
        self.microphone.unknownReads = microphone; self.speaker.unknownReads = speaker
    }
    func hideControls(until time: TimeInterval) { controlsUnavailableUntil = time }
    func manualSet(microphone: Bool, speaker: Bool) { self.microphone.set(microphone); self.speaker.set(speaker) }
    func replaceCall() { call = .init(applicationPID: 42, sessionID: UUID()) }
    func holdNextRead() { holdRead = true }
    func isReadBlocked() -> Bool { blockedRead != nil }
    func releaseRead() { holdRead = false; blockedRead?.resume(); blockedRead = nil }
    func holdNextMicPostReturn() { holdMicPostReturn = true }
    func isMicPostHeld() -> Bool { heldMicPost != nil }
    func releaseMicPost() { heldMicPost?.resume(); heldMicPost = nil }
}

private actor BackgroundEventSender: CodexVoiceCaptureEventSending {
    private var events: [CodexVoiceCaptureEvent] = []
    func record(_ event: CodexVoiceCaptureEvent) { events.append(event) }
    func recorded() -> [CodexVoiceCaptureEvent] { events }
}

private actor BackgroundLeaseArrival {
    private var value = false
    func arrived() { value = true }
    func hasArrived() -> Bool { value }
}

private actor BackgroundPairedReply {
    private var response: PairedVoiceMuteResponse?
    func store(_ response: PairedVoiceMuteResponse) { self.response = response }
    func hasArrived() -> Bool { response != nil }
}

private struct BackgroundResolutionHarness {
    let clock = ShortcutTestClock()
    let gap: ShortcutTestGap
    let transport: BackgroundResolutionTransport
    let coordinator: ChatGPTVoiceCaptureMuteCoordinator
    init(speakerEnabled: Bool = true, events: BackgroundEventSender? = nil,
         pairedActivity: PairedVoiceMuteActivity? = nil,
         progress: @escaping @Sendable (ChatGPTVoiceControlProgressUpdate) -> Void = { _ in }) {
        let clock = self.clock
        gap = ShortcutTestGap(clock: clock)
        transport = BackgroundResolutionTransport(clock: clock)
        let gap = self.gap
        coordinator = ChatGPTVoiceCaptureMuteCoordinator(transport: transport,
            pairedActivity: pairedActivity,
            speaker: .init(transport: transport, automaticControlEnabled: speakerEnabled),
            events: events,
            backgroundStateResolution: true,
            progress: progress,
            shortcutUptime: { clock.now() }, waitForShortcutGap: { try await gap.wait($0) })
    }
}

private final class BackgroundProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [ChatGPTVoiceControlProgressUpdate] = []
    func receive(_ update: ChatGPTVoiceControlProgressUpdate) {
        lock.lock(); defer { lock.unlock() }; updates.append(update)
    }
    func recorded() -> [ChatGPTVoiceControlProgressUpdate] {
        lock.lock(); defer { lock.unlock() }; return updates
    }
}

struct ChatGPTVoiceBackgroundResolutionTests {
    @Test func progressShowsActualAttemptsAndOnlyConfirmedSuccess() async throws {
        let recorder = BackgroundProgressRecorder()
        let h = BackgroundResolutionHarness(progress: { recorder.receive($0) })
        await h.transport.configure(unknownMic: 2, unknownSpeaker: 2)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let updates = recorder.recorded().filter { $0.phase != .dismissed }
        #expect(updates.first?.attempt == 1)
        let checks = updates.filter { $0.phase == .checking }
        try #require(!checks.isEmpty)
        #expect(checks.map(\.attempt) == Array(1...checks.count))
        #expect(updates.last?.phase == .confirmed)
        let allMuting = updates.allSatisfy { $0.muting }
        #expect(allMuting)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        let restored = try #require(recorder.recorded().last)
        #expect(restored.phase == .confirmed && !restored.muting)
        let muted = try #require(updates.last)
        #expect(restored.operationID > muted.operationID)
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
    }

    @Test func unreadableProgressEndsUnconfirmedWithoutInventedSuccessOrPosts() async {
        let recorder = BackgroundProgressRecorder()
        let h = BackgroundResolutionHarness(progress: { recorder.receive($0) })
        await h.transport.configure(unknownMic: 100, unknownSpeaker: 100)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let updates = recorder.recorded()
        #expect(updates.last?.phase == .unconfirmed)
        #expect(updates.last?.attempt == 20)
        #expect(!updates.contains { $0.phase == .confirmed })
        #expect(await h.transport.recorded().isEmpty)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(recorder.recorded().last?.phase == .dismissed)
    }

    @Test func uncertainCallWithPausedInputIsRetriedAndRestoredForTheSameCall() async {
        let h = BackgroundResolutionHarness()
        await h.transport.reportRunningInput(false)
        await h.transport.reportUnknownCallForReads(2)

        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute"])
        #expect(posts.allSatisfy { $0.call == h.transport.originalCall })
        #expect(await h.transport.states() == [true, true])

        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
    }

    @Test func unresolvedCallWithPausedInputNeverPostsAndKnownAbsenceStopsImmediately() async {
        let uncertain = BackgroundResolutionHarness()
        await uncertain.transport.reportRunningInput(false)
        let limit = ChatGPTVoiceStateResolutionPolicy.localCapture.checkDelays.count
        await uncertain.transport.reportUnknownCallForReads(limit)
        let uncertainLease = await uncertain.coordinator.prepareForCapture()
        await uncertain.coordinator.waitForPendingTransitionsForTesting()
        #expect(await uncertain.transport.boundaryReadCount() == limit)
        #expect(await uncertain.transport.recorded().isEmpty)

        let absent = BackgroundResolutionHarness()
        await absent.transport.endCall()
        let absentLease = await absent.coordinator.prepareForCapture()
        await absent.coordinator.waitForPendingTransitionsForTesting()
        #expect(await absent.transport.boundaryReadCount() == 1)
        #expect(await absent.transport.recorded().isEmpty)

        await uncertain.transport.endCall()
        await uncertain.coordinator.releaseCapture(uncertainLease)
        await absent.coordinator.releaseCapture(absentLease)
        await uncertain.coordinator.waitForPendingTransitionsForTesting()
        await absent.coordinator.waitForPendingTransitionsForTesting()
        #expect(await uncertain.transport.recorded().isEmpty)
        #expect(await absent.transport.recorded().isEmpty)
    }

    @Test(arguments: [false, true])
    func uncertainCallAtPairedStopReportsUnreadableWithoutRestoring(runningInput: Bool) async {
        let h = BackgroundResolutionHarness()
        let source = UUID().uuidString
        let session = UUID().uuidString
        await h.transport.reportRunningInput(false)
        await h.transport.reportUnknownCallForReads(2)
        let acquire = await h.coordinator.handlePairedRequest(.init(
            operation: .acquire, source: source, sequence: 1, session: session))
        #expect(acquire.detail == ChatGPTVoiceSuppressionOutcome.mutedVerified.rawValue)
        #expect(acquire.speakerConfirmed == true)

        await h.transport.reportRunningInput(runningInput)
        await h.transport.reportUnknownCallForReads(ChatGPTVoiceStateResolutionPolicy.pairedCapture.checkDelays.count)
        let release = await h.coordinator.handlePairedRequest(.init(
            operation: .release, source: source, sequence: 2, session: session))
        #expect(release.detail == ChatGPTVoiceRestorationOutcome.stateUnreadable.rawValue)
        #expect(release.speakerConfirmed == false)
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
    }

    @Test func unreadableThenReadableGetsFastEarlyChecksWithoutBlindPosts() async throws {
        let h = BackgroundResolutionHarness(speakerEnabled: false)
        await h.transport.configure(unknownMic: 2)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["mic mute"])
        #expect(try #require(posts.first).at - 100 < 0.1)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["mic mute", "mic restore"])
    }

    @Test func confirmedStateStopsFurtherPressesAndReads() async {
        let h = BackgroundResolutionHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute"])
        #expect(posts.count == 2 && abs(posts[1].at - posts[0].at - 0.3) < 0.000_001)
        // One confirming read per channel after the posts, then the loop ends.
        #expect(await h.transport.reads() == [2, 2])
        #expect(h.clock.now() - 100 < 0.5)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func localStartCanReachBothControlsAfterTheOldFiveSecondLimit() async {
        let h = BackgroundResolutionHarness()
        await h.transport.hideControls(until: 106)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute"])
        #expect(posts.allSatisfy { $0.at >= 106 && $0.at < 115 })
        #expect(await h.transport.states() == [true, true])
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.states() == [false, false])
    }

    @Test func ownedStopCanRestoreBothControlsAfterTheOldFiveSecondLimit() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(lease, at: Date(timeIntervalSince1970: 100))
        await h.coordinator.waitForPendingTransitionsForTesting()
        let stoppedAt = h.clock.now()
        await h.transport.hideControls(until: stoppedAt + 6)
        await h.coordinator.captureStopped(lease, at: Date(timeIntervalSince1970: stoppedAt), reason: "stopped")
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(posts.suffix(2).allSatisfy { $0.at >= stoppedAt + 6 && $0.at < stoppedAt + 15 })
        #expect(await h.transport.states() == [false, false])
        #expect(try #require(await events.recorded().last).microphoneResult == "restoredVerified")
    }

    @Test(arguments: [false, true])
    func commandOrLabelDelayedBeyondFiveSecondsNeverRepeatsAToggle(delayedCommand: Bool) async {
        let progress = BackgroundProgressRecorder()
        let h = BackgroundResolutionHarness(progress: { progress.receive($0) })
        await h.transport.setCommandBehavior(labelLag: delayedCommand ? 0 : 6.2,
                                             deliveryLag: delayedCommand ? 6.2 : 0)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(await h.transport.states() == [true, true])
        #expect(progress.recorded().last?.phase == .confirmed)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
        #expect(progress.recorded().last?.phase == .confirmed)
    }

    @Test func pairedJoinAcknowledgesOwnershipBeforeTheBlockedLocalStartFinishes() async {
        let activity = PairedVoiceMuteActivity()
        let h = BackgroundResolutionHarness(pairedActivity: activity)
        await h.transport.holdNextRead()
        let lease = await h.coordinator.prepareForCapture()
        #expect(await eventually { await h.transport.isReadBlocked() })
        let source = UUID().uuidString, session = UUID().uuidString
        let receipt = BackgroundPairedReply()
        let join = Task {
            let response = await h.coordinator.handlePairedRequest(.init(
                operation: .acquire, source: source, sequence: 1, session: session))
            await receipt.store(response)
            return response
        }
        #expect(await eventually { await receipt.hasArrived() })
        #expect(await h.coordinator.pendingPairedOwnerCountForTesting() == 1)
        #expect(activity.hasWork)
        #expect(!activity.closeIfIdle())
        #expect(await h.transport.recorded().isEmpty)
        // Local Stop cannot restore underneath the admitted remote hold. Always
        // release the blocked read, including on the old implementation's failure.
        await h.coordinator.releaseCapture(lease)
        await h.transport.releaseRead()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let response = await join.value
        #expect(response.status == .acquired)
        #expect(response.detail == "joiningLocalHold")
        #expect(response.speakerConfirmed == nil)
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(activity.hasWork)
        let release = await h.coordinator.handlePairedRequest(.init(
            operation: .release, source: source, sequence: 2, session: session))
        #expect(release.status == .released)
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
        #expect(!activity.hasWork)
        #expect(await h.coordinator.pendingPairedOwnerCountForTesting() == 0)
    }

    @Test func pairedReleaseBeforeLocalStopCancelsTheQueuedJoinWithoutAnyToggle() async {
        let activity = PairedVoiceMuteActivity()
        let h = BackgroundResolutionHarness(pairedActivity: activity)
        await h.transport.holdNextRead()
        let lease = await h.coordinator.prepareForCapture()
        #expect(await eventually { await h.transport.isReadBlocked() })
        let source = UUID().uuidString, session = UUID().uuidString
        let acquired = BackgroundPairedReply(), released = BackgroundPairedReply()
        let join = Task {
            let response = await h.coordinator.handlePairedRequest(.init(
                operation: .acquire, source: source, sequence: 1, session: session))
            await acquired.store(response)
            return response
        }
        #expect(await eventually { await acquired.hasArrived() })
        let release = Task {
            let response = await h.coordinator.handlePairedRequest(.init(
                operation: .release, source: source, sequence: 2, session: session))
            await released.store(response)
            return response
        }
        #expect(await eventually { await released.hasArrived() })
        #expect(await h.coordinator.pendingPairedOwnerCountForTesting() == 0)
        await h.coordinator.releaseCapture(lease)
        await h.transport.releaseRead()
        _ = await join.value
        let response = await release.value
        #expect(response.status == .released && response.detail == "heldByOtherCapture")
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
        #expect(!activity.hasWork)
    }

    @Test func pairedUnknownControlsKeepTheOriginalFiveSecondBudget() async {
        let h = BackgroundResolutionHarness()
        await h.transport.configure(unknownMic: 100, unknownSpeaker: 100)
        let source = UUID().uuidString, session = UUID().uuidString
        let response = await h.coordinator.handlePairedRequest(.init(
            operation: .acquire, source: source, sequence: 1, session: session))
        #expect(response.status == .acquired && response.detail == "stateUnreadable")
        #expect(await h.transport.reads() == [10, 10])
        #expect(h.clock.now() - 100 <= 5)
        #expect(await h.transport.recorded().isEmpty)
        _ = await h.coordinator.handlePairedRequest(.init(
            operation: .release, source: source, sequence: 2, session: session))
        #expect(await h.coordinator.pendingPairedOwnerCountForTesting() == 0)
    }

    @Test func stopDuringExtendedStartBackoffCancelsEveryLaterMute() async {
        let h = BackgroundResolutionHarness()
        await h.transport.hideControls(until: 114)
        await h.gap.hold(11)
        let lease = await h.coordinator.prepareForCapture()
        #expect(await eventually { await h.gap.isWaiting() })
        #expect(h.clock.now() - 100 > 5)
        await h.coordinator.releaseCapture(lease)
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.transport.hideControls(until: 0)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
        #expect(await h.transport.states() == [false, false])
    }

    @Test func aDefinitiveRefusalBeforeDispatchCanRetryOnStartAndStop() async {
        let h = BackgroundResolutionHarness()
        await h.transport.setCommandBehavior(refused: 1)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(await h.transport.dispatchAttempts() == [2, 2])
        #expect(await h.transport.states() == [true, true])

        await h.transport.setCommandBehavior(refused: 1)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.dispatchAttempts() == [4, 4])
        #expect(await h.transport.states() == [false, false])
    }

    @Test(arguments: [false, true])
    func slowNativeCommandOrLabelNeverReceivesASecondToggleOnStartOrStop(delayedCommand: Bool) async {
        let h = BackgroundResolutionHarness()
        // Either the command itself or the visible label can lag the old retry threshold.
        await h.transport.setCommandBehavior(labelLag: delayedCommand ? 0 : 2.2,
                                             deliveryLag: delayedCommand ? 2.2 : 0)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(await h.transport.states() == [true, true])
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
    }

    @Test func fastSuccessorWaitsForTheEarlierRestoreReadback() async throws {
        let h = BackgroundResolutionHarness()
        let first = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()

        // Delay the new restore command without making the already-confirmed
        // start label retroactively stale.
        await h.transport.setCommandBehavior(deliveryLag: 2.2)
        await h.transport.holdNextMicPostReturn()
        await h.coordinator.releaseCapture(first)
        try #require(await eventually { await h.transport.isMicPostHeld() })
        // The restore effects have already been queued. Only those commands
        // are slow in this scenario, so the next mute tests readback ordering.
        await h.transport.setCommandBehavior()
        let second = await h.coordinator.prepareForCapture()
        await h.transport.releaseMicPost()
        await h.coordinator.waitForPendingTransitionsForTesting()

        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) ==
                ["speaker mute", "mic mute", "speaker restore", "mic restore", "speaker mute", "mic mute"])
        let restore = try #require(posts.first { $0.command == "mic restore" })
        let renewedMute = try #require(posts.last { $0.command == "mic mute" })
        #expect(renewedMute.at - restore.at >= 2.2 - 0.000_001)
        #expect(await h.transport.states() == [true, true])
        await h.coordinator.releaseCapture(second)
        await h.coordinator.waitForPendingTransitionsForTesting()
    }

    @Test func stopWaitsForTheSameCallPanelAndRestoresOnceWhenTheControlsReturn() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(lease, at: Date(timeIntervalSince1970: 100))
        await h.coordinator.waitForPendingTransitionsForTesting()

        // Both controls are unavailable, while the call and its native mute
        // state are still present. Waking the existing retry watches readback only.
        await h.transport.setUnknown(microphone: 100, speaker: 100)
        let checksBeforeStop = await h.transport.boundaryReadCount()
        let secondStopWait = await h.gap.count() + 2
        await h.gap.hold(secondStopWait)
        await h.coordinator.captureStopped(lease, at: Date(timeIntervalSince1970: 101), reason: "stopped")
        await h.coordinator.releaseCapture(lease)
        let paused = await eventually { await h.gap.isWaiting() }
        #expect(paused)
        #expect(await h.transport.boundaryReadCount() == checksBeforeStop + 2)
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])

        await h.transport.setUnknown(microphone: 0, speaker: 0)
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let commands = await h.transport.recorded()
        #expect(commands.map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(commands.allSatisfy { $0.call == h.transport.originalCall })
        #expect(await h.transport.states() == [false, false])
        #expect(try #require(await events.recorded().last).microphoneResult == "restoredVerified")
    }

    @Test func unreadableStopExpiresWithoutAReplayAndTheNextNewlyOwnedCaptureCanRestore() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(lease, at: Date(timeIntervalSince1970: 100))
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.transport.setUnknown(microphone: 100, speaker: 100)
        await h.coordinator.captureStopped(lease, at: Date(timeIntervalSince1970: 101), reason: "stopped")
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(try #require(await events.recorded().last).microphoneResult == "stateUnreadable")

        // Later readable controls do not resurrect expired ownership. Model
        // the known unmuted state that allowed the next recording's own mutes.
        await h.transport.setUnknown(microphone: 0, speaker: 0)
        await h.transport.manualSet(microphone: false, speaker: false)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().count == 2)

        let next = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(next, at: Date(timeIntervalSince1970: 108))
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.captureStopped(next, at: Date(timeIntervalSince1970: 109), reason: "stopped")
        await h.coordinator.releaseCapture(next)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) ==
                ["speaker mute", "mic mute", "speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
        #expect(try #require(await events.recorded().last).microphoneResult == "restoredVerified")
    }

    @Test func aGenuinelyMissedRestoreIsUnverifiedAndDoesNotPostAgainOnThatCall() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(lease, at: Date(timeIntervalSince1970: 100))
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.transport.setCommandBehavior(ignored: 1)
        await h.coordinator.captureStopped(lease, at: Date(timeIntervalSince1970: 101), reason: "stopped")
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [true, true])
        #expect(try #require(await events.recorded().last).microphoneResult == "restoredUnverified")

        let successor = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.releaseCapture(successor)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().count == 4)
    }

    @Test func cancellationDuringARealPostKeepsOwnershipForTheQueuedStop() async throws {
        let h = BackgroundResolutionHarness(speakerEnabled: false)
        await h.transport.holdNextMicPostReturn()
        let lease = await h.coordinator.prepareForCapture()
        try #require(await eventually { await h.transport.isMicPostHeld() })
        // Stop arrives while the dispatched shortcut has not yet reported back.
        await h.coordinator.releaseCapture(lease)
        await h.transport.releaseMicPost()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["mic mute", "mic restore"])
        #expect(await h.transport.states() == [false, false])
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func aPendingToggleSurvivesContradictoryAndOutOfOrderBoundaryReads() {
        let call = ChatGPTVoiceCall(applicationPID: 42, sessionID: UUID())
        var confirmation = ChatGPTVoiceToggleConfirmation()
        #expect(confirmation.decide(read: false, target: true, call: call) == .post)
        confirmation.recordPost(muted: true, call: call)
        for read in [false, nil, false, false] {
            #expect(confirmation.decide(read: read, target: true, call: call) == .wait)
            #expect(confirmation.decide(read: read, target: false, call: call) == .wait)
        }
        #expect(confirmation.decide(read: true, target: false, call: call) == .post)
        confirmation.recordPost(muted: false, call: call)
        #expect(confirmation.decide(read: true, target: true, call: call) == .wait)
        #expect(confirmation.decide(read: false, target: true, call: call) == .post)

        confirmation.recordPost(muted: true, call: call)
        let replacement = ChatGPTVoiceCall(applicationPID: 42, sessionID: UUID())
        #expect(confirmation.decide(read: false, target: true, call: replacement) == .post)
        #expect(!confirmation.hasPendingToggle(for: call))
    }

    @Test func earlyHardwareTimesSurviveBackgroundIdentityAndAbortLeavesNoEvent() async throws {
        for aborted in [false, true] {
            let events = BackgroundEventSender()
            let h = BackgroundResolutionHarness(speakerEnabled: false, events: events)
            await h.transport.configure(unknownMic: 5)
            await h.gap.hold(1)
            let lease = await h.coordinator.prepareForCapture()
            try #require(await eventually { await h.gap.isWaiting() })
            await h.coordinator.captureStarted(lease, at: Date(timeIntervalSince1970: 1))
            if aborted { await h.coordinator.captureAborted(lease) }
            await h.coordinator.captureStopped(lease, at: Date(timeIntervalSince1970: 2), reason: "stopped")
            await h.coordinator.releaseCapture(lease)
            await h.coordinator.waitForPendingTransitionsForTesting()
            let recorded = await events.recorded()
            if aborted {
                #expect(recorded.isEmpty)
            } else {
                #expect(recorded.map(\.phase) == ["started", "stopped"])
                #expect(recorded.map(\.occurredAt) == [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2)])
                let original = await h.transport.originalCall
                #expect(recorded.allSatisfy { $0.call == original })
            }
            #expect(await h.transport.recorded().isEmpty)
        }
    }

    @Test func preMutedChannelsAndLaterManualUnmuteStayUntouched() async {
        for mic in [false, true] {
            for speaker in [false, true] {
                let h = BackgroundResolutionHarness()
                await h.transport.configure(microphone: mic, speaker: speaker)
                let lease = await h.coordinator.prepareForCapture()
                await h.coordinator.waitForPendingTransitionsForTesting()
                await h.coordinator.releaseCapture(lease)
                await h.coordinator.waitForPendingTransitionsForTesting()
                #expect(await h.transport.states() == [mic, speaker])
                let commands = await h.transport.recorded().map(\.command)
                #expect(commands.filter { $0.hasPrefix("mic") }.count == (mic ? 0 : 2))
                #expect(commands.filter { $0.hasPrefix("speaker") }.count == (speaker ? 0 : 2))
            }
        }
        let h = BackgroundResolutionHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        // A known manual unmute during capture wins at the owned Stop.
        await h.transport.manualSet(microphone: false, speaker: false)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
    }

    @Test func preMutedStopReadsBothControlsOnceWithoutTakingOwnership() async {
        let h = BackgroundResolutionHarness()
        await h.transport.configure(microphone: true, speaker: true)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.reads() == [1, 1])

        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.reads() == [2, 2])
        #expect(await h.transport.recorded().isEmpty)
        #expect(await h.transport.states() == [true, true])
    }

    @Test func stoppedInputDoesNotHideTheSameActiveVoiceCall() async {
        let h = BackgroundResolutionHarness()
        await h.transport.reportRunningInput(false)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])

        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
        #expect(await h.transport.states() == [false, false])
    }

    @Test func noVoiceCallDoesOneBoundaryProbeWithoutReadingControls() async {
        let h = BackgroundResolutionHarness()
        await h.transport.endCall()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.boundaryReadCount() == 2)
        #expect(await h.transport.reads() == [0, 0])
        #expect(await h.transport.recorded().isEmpty)
    }

    @Test func unknownLocalStateIsBoundedToTwentyChecksAndNeverPosts() async {
        let h = BackgroundResolutionHarness()
        await h.transport.configure(unknownMic: 100, unknownSpeaker: 100)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.reads() == [20, 20])
        #expect(await h.transport.recorded().isEmpty)
        #expect(h.clock.now() - 100 <= 15)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func capturePreparationReturnsDuringABlockedReadAndStopCancelsIt() async throws {
        let h = BackgroundResolutionHarness()
        await h.transport.holdNextRead()
        let arrival = BackgroundLeaseArrival()
        let start = Task {
            let lease = await h.coordinator.prepareForCapture()
            await arrival.arrived()
            return lease
        }
        let returnedBeforeRead = await eventually { await arrival.hasArrived() }
        #expect(returnedBeforeRead)
        let blocked = await eventually { await h.transport.isReadBlocked() }
        #expect(blocked)
        let lease = await start.value
        await h.coordinator.releaseCapture(lease)
        await h.transport.releaseRead()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
    }

    @Test func immediateDestinationClickWithTemporarilyUnreadableControlsCanStillMute() async throws {
        let h = BackgroundResolutionHarness()
        await h.transport.holdNextRead()
        let lease = await h.coordinator.prepareForCapture()
        try #require(await eventually { await h.transport.isReadBlocked() })

        // Model Ethan clicking the destination just after Start. The call stays
        // active, but its controls are unreadable during the focus transition.
        // This fixture does not claim that Codex changes focus this way. — GPT-6.2 Sol
        await h.transport.setUnknown(microphone: 1, speaker: 1)
        #expect(await h.transport.recorded().isEmpty)
        await h.transport.releaseRead()
        await h.coordinator.waitForPendingTransitionsForTesting()

        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == ["speaker mute", "mic mute"])
        #expect(posts.allSatisfy { $0.call == h.transport.originalCall })
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command)
            == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
    }

    @Test(arguments: ["same", "replacement", "ended", "stop"])
    func switchingAppsBeforeFloatingControlsAppearUsesOnlyTheActiveRecordingAndCall(change: String) async throws {
        let h = BackgroundResolutionHarness()
        await h.transport.reportRunningInput(false)
        await h.transport.reportUnknownCallForReads(1)
        await h.transport.configure(unknownMic: 1, unknownSpeaker: 1)
        await h.gap.hold(2)
        let lease = await h.coordinator.prepareForCapture()
        try #require(await eventually { await h.gap.isWaiting() })
        #expect(await h.transport.boundaryReadCount() == 2)
        #expect(await h.transport.recorded().isEmpty)

        switch change {
        case "replacement": await h.transport.replaceCall()
        case "ended": await h.transport.endCall()
        case "stop": await h.coordinator.releaseCapture(lease)
        default: break
        }
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()

        let posts = await h.transport.recorded()
        #expect(posts.map(\.command) == (change == "same" ? ["speaker mute", "mic mute"] : []))
        #expect(posts.allSatisfy { $0.call == h.transport.originalCall })
        if change != "stop" { await h.coordinator.releaseCapture(lease) }
        await h.coordinator.waitForPendingTransitionsForTesting()
        let expected = change == "same" ? ["speaker mute", "mic mute", "speaker restore", "mic restore"] : []
        #expect(await h.transport.recorded().map(\.command) == expected)
    }

    @Test func aGenuinelyMissedMuteStaysUnverifiedAcrossAnImmediateStartUntilTheCallChanges() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let maximumChecks = ChatGPTVoiceStateResolutionPolicy.localCapture.checkDelays.count
        // One active call and readable controls throughout. The native effects
        // can still fail despite a successful local post, even with no focus change.
        await h.transport.configure(ignoredMicPosts: maximumChecks, ignoredSpeakerPosts: maximumChecks)
        let cold = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(cold, at: Date(timeIntervalSince1970: 100))
        await h.coordinator.waitForPendingTransitionsForTesting()
        let coldPosts = await h.transport.recorded()
        let coldEvents = await events.recorded()
        #expect(coldPosts.contains { $0.command == "mic mute" })
        #expect(coldPosts.contains { $0.command == "speaker mute" })
        #expect(await h.transport.states() == [false, false])
        #expect(try #require(coldEvents.first).microphoneResult == "mutedUnverified")

        await h.coordinator.releaseCapture(cold, keepPairedUntilHardwareStops: true)
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.captureStopped(cold, at: Date(timeIntervalSince1970: 106),
                                          reason: "stopped", endPairedCapture: true)
        #expect(await h.transport.recorded().count == coldPosts.count)

        await h.transport.configure()
        let immediate = await h.coordinator.prepareForCapture()
        await h.coordinator.captureStarted(immediate, at: Date(timeIntervalSince1970: 107))
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().count == coldPosts.count)
        #expect(try #require(await events.recorded().last).microphoneResult == "previousToggleUnconfirmed")
        await h.coordinator.releaseCapture(immediate)
        await h.coordinator.waitForPendingTransitionsForTesting()

        await h.transport.replaceCall()
        let newCall = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        let freshPosts = await h.transport.recorded().dropFirst(coldPosts.count)
        #expect(freshPosts.map(\.command) == ["speaker mute", "mic mute"])
        #expect(freshPosts.allSatisfy { $0.call != h.transport.originalCall })
        #expect(await h.transport.states() == [true, true])
        await h.coordinator.releaseCapture(newCall)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.states() == [false, false])
    }

    @Test func earlyVoiceRestoreStillReportsTheLaterHardwareEndExactlyOnce() async throws {
        let events = BackgroundEventSender()
        let h = BackgroundResolutionHarness(events: events)
        let lease = await h.coordinator.prepareForCapture()
        let firstPCM = Date(timeIntervalSince1970: 100)
        await h.coordinator.captureStarted(lease, at: firstPCM)
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.coordinator.releaseCapture(lease, keepPairedUntilHardwareStops: true)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.states() == [false, false])
        #expect(await events.recorded().map(\.phase) == ["started"])

        let cutoff = Date(timeIntervalSince1970: 101)
        await h.coordinator.captureStopped(lease, at: cutoff, reason: "stopped", endPairedCapture: true)
        let recorded = await events.recorded()
        #expect(recorded.map(\.phase) == ["started", "stopped"])
        #expect(recorded.map(\.occurredAt) == [firstPCM, cutoff])
        #expect(try #require(recorded.last).microphoneResult == "restoredVerified")
    }

    @Test func replacementCallDuringRecoveryNeverReceivesTheOldInverse() async throws {
        let h = BackgroundResolutionHarness()
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.transport.setUnknown(microphone: 100, speaker: 100)
        let count = await h.gap.count()
        await h.gap.hold(count + 1)
        await h.coordinator.releaseCapture(lease)
        try #require(await eventually { await h.gap.isWaiting() })
        await h.transport.replaceCall()
        await h.gap.release()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        #expect(await h.coordinator.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func newCaptureDuringRestoreBackoffInheritsOwnedMute() async throws {
        let h = BackgroundResolutionHarness()
        let first = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        await h.transport.setUnknown(microphone: 100, speaker: 100)
        let count = await h.gap.count()
        await h.gap.hold(count + 1)
        await h.coordinator.releaseCapture(first)
        try #require(await eventually { await h.gap.isWaiting() })
        // The held Stop loop is not reading; make the newer Start's reads known first.
        await h.transport.setUnknown(microphone: 0, speaker: 0)
        let second = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute"])
        await h.coordinator.releaseCapture(second)
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().map(\.command) == ["speaker mute", "mic mute", "speaker restore", "mic restore"])
    }

    @Test func readsThatCrossDeadlineCannotPostAndPermitCancellationIsFinal() async {
        let h = BackgroundResolutionHarness()
        await h.transport.configure(readDuration: 16)
        let lease = await h.coordinator.prepareForCapture()
        await h.coordinator.waitForPendingTransitionsForTesting()
        #expect(await h.transport.recorded().isEmpty)
        #expect(await h.transport.reads().first == 1)
        await h.coordinator.releaseCapture(lease)
        await h.coordinator.waitForPendingTransitionsForTesting()
        let permit = ChatGPTVoiceResolutionPermit()
        permit.invalidate()
        var invoked = false
        #expect(!permit.performIfValid { invoked = true; return true })
        #expect(!invoked)
    }

    @Test func productionEnablesBackgroundChecksWithoutExposureOrBlindDispatch() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "VoiceInk/Services/ChatGPTVoiceCaptureMuteCoordinator.swift"), encoding: .utf8)
        #expect(source.contains("backgroundStateResolution: true"))
        #expect(source.components(separatedBy: "guard permit.performIfValid({").count == 3)
        #expect(source.contains("currentState != target"))
        #expect(source.contains("channel: .speaker).isMuted == fromMuted"))
        let policy = ChatGPTVoiceStateResolutionPolicy.localCapture
        let paired = ChatGPTVoiceStateResolutionPolicy.pairedCapture
        let delays = policy.checkDelays
        #expect(delays.count == 20)
        #expect(delays.first == 0)
        #expect(zip(delays, delays.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(delays.reduce(0, +) < policy.deadline)
        #expect(policy.deadline == 15)
        #expect(paired.deadline == 5 && paired.checkDelays.count == 10)
        #expect(Array(delays.prefix(10)) == paired.checkDelays)
        #expect(ChatGPTVoiceStateResolutionPolicy.shortcutSpacing == 0.3)
        #expect(!ChatGPTVoiceMicrophoneStateReading.automaticExposureEnabled)
    }
}
