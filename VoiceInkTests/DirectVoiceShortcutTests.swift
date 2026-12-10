import Foundation
import Testing
@testable import VoiceInkPlusPlus

private final class DirectVoiceClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: TimeInterval = 0
    func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return time }
    func advance(_ amount: TimeInterval) { lock.lock(); time += amount; lock.unlock() }
}

private actor DirectVoiceEvents: CodexVoiceCaptureEventSending {
    var events: [CodexVoiceCaptureEvent] = []
    func record(_ event: CodexVoiceCaptureEvent) { events.append(event) }
    func recorded() -> [CodexVoiceCaptureEvent] { events }
}

/// No system event, Voice UI or audio device is accessed by these tests.
private actor DirectVoiceTransport: ChatGPTVoiceMuteTransport, ChatGPTVoiceSpeakerTransport {
    var call: ChatGPTVoiceCall?
    let priorState: ChatGPTVoiceMicrophoneState?
    var posts: [String] = []
    var attempts: [String] = []
    var uiReads = 0
    var rejectsPosts = false
    var uncertainReads = 0
    var nativeReads = 0
    private var holdCommittedStart = false
    private var startContinuation: CheckedContinuation<Void, Never>?

    init(priorState: ChatGPTVoiceMicrophoneState? = nil) {
        self.priorState = priorState
        call = .init(applicationPID: 42, sessionID: UUID())
    }
    func snapshot() -> ChatGPTVoiceInputSnapshot? {
        .init(applicationPID: 42, isInputRunning: false,
              microphoneState: priorState, call: call)
    }
    func captureBoundarySnapshot(readMicrophone: Bool) -> ChatGPTVoiceInputSnapshot? {
        nativeReads += 1
        if readMicrophone { uiReads += 1 }
        if uncertainReads > 0 {
            uncertainReads -= 1
            return .init(applicationPID: 42, isInputRunning: false,
                         microphoneState: nil, call: nil, hasUncertainCallIdentity: true)
        }
        return snapshot()
    }
    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot,
                              toward target: ChatGPTVoiceMicrophoneState,
                              using authority: ChatGPTVoiceShortcutAuthority) async -> Date? {
        let action = target == .muted ? "mic-start" : "mic-stop"
        attempts.append(action)
        guard !rejectsPosts, before.call == call else { return nil }
        let committedAt = Date()
        posts.append(action)
        if target == .muted, holdCommittedStart {
            await withCheckedContinuation { startContinuation = $0 }
        }
        return committedAt
    }
    func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) -> ChatGPTVoiceMicrophoneState? {
        uiReads += 1
        return nil
    }
    func activeSpeakerCall() -> ChatGPTVoiceCall? { call }
    func speakerObservation(for call: ChatGPTVoiceCall) -> ChatGPTVoiceSpeakerObservation? {
        uiReads += 1
        return nil
    }
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool) -> Date? {
        let action = fromMuted ? "speaker-stop" : "speaker-start"
        attempts.append(action)
        guard !rejectsPosts, call == self.call else { return nil }
        posts.append(action)
        return Date()
    }
    func replaceCall() { call = .init(applicationPID: 42, sessionID: UUID()) }
    func endCall() { call = nil }
    func refusePosts() { rejectsPosts = true }
    func makeNativeReadsUncertain(_ count: Int) { uncertainReads = count }
    func nativeReadCount() -> Int { nativeReads }
    func blockCommittedStart() { holdCommittedStart = true }
    func committedStartIsWaiting() -> Bool { startContinuation != nil }
    func letCommittedStartReturn() {
        holdCommittedStart = false
        startContinuation?.resume()
        startContinuation = nil
    }
    func evidence() -> (posts: [String], attempts: [String], uiReads: Int) {
        (posts, attempts, uiReads)
    }
}

@Suite(.serialized)
struct DirectVoiceShortcutTests {
    private func coordinator(_ transport: DirectVoiceTransport,
                             clock: DirectVoiceClock = DirectVoiceClock(),
                             events: DirectVoiceEvents? = nil,
                             returnsBeforeDispatch: Bool = true) -> ChatGPTVoiceCaptureMuteCoordinator {
        return ChatGPTVoiceCaptureMuteCoordinator(transport: transport,
            speaker: ChatGPTVoiceCaptureSpeaker(transport: transport),
            events: events,
            backgroundStateResolution: returnsBeforeDispatch,
            shortcutUptime: { clock.now() },
            waitForShortcutGap: { clock.advance($0) })
    }

    @Test func cancellationAfterARealPostStillPairsItsOneInverse() async throws {
        let transport = DirectVoiceTransport()
        await transport.blockCommittedStart()
        let owner = coordinator(transport)
        let lease = await owner.prepareForCapture()
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while !(await transport.committedStartIsWaiting()), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        let waiting = await transport.committedStartIsWaiting()
        // Always release the fake continuation, including a failed assertion.
        await owner.releaseCapture(lease)
        await transport.letCommittedStartReturn()
        await owner.waitForPendingTransitionsForTesting()
        #expect(waiting)
        #expect(await transport.evidence().posts == ["mic-start", "mic-stop"])
        #expect(await transport.evidence().uiReads == 0)
        #expect(await owner.stateForTesting().ownedMutedApplicationPID == nil)
    }

    @Test func productionOwnerAndDispatchNeverReachAccessibilityReadback() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Services/ChatGPTVoiceCaptureMuteCoordinator.swift"), encoding: .utf8)
        let transportStart = try #require(source.range(of: "final class SystemChatGPTVoiceMuteTransport"))
        let start = try #require(source.range(of: "    func snapshot() async -> ChatGPTVoiceInputSnapshot? {", range: transportStart.upperBound..<source.endIndex))
        let end = try #require(source.range(of: "    /// Reuses the existing bounded reader", range: start.upperBound..<source.endIndex))
        let dispatch = source[start.lowerBound..<end.lowerBound]
        #expect(!dispatch.contains("Self.readVoiceControls("))
        #expect(!dispatch.contains("Self.microphoneState("))
        #expect(dispatch.components(separatedBy: "Self.readSnapshot(forCaptureBoundary: true, readMicrophone: false)").count == 3)
        #expect(source.contains("CGPreflightPostEventAccess()"))
        let delegate = try String(contentsOf: root.appendingPathComponent("VoiceInk/AppDelegate.swift"), encoding: .utf8)
        #expect(!delegate.contains("ChatGPTVoiceAccessibilityPreparation.shared.startForApplication()"))
    }

    @Test func awaitedCompositionUsesTheSameDirectPolicy() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport, returnsBeforeDispatch: false)
        let lease = await owner.prepareForCapture()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func pairedDuplicateRenewAndLastOwnerKeepOneDirectPair() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let source = UUID().uuidString
        let session = UUID().uuidString
        let acquire = PairedVoiceMuteRequest(operation: .acquire, source: source, sequence: 1, session: session)
        #expect(await owner.handlePairedRequest(acquire).status == .acquired)
        #expect(await owner.handlePairedRequest(acquire).status == .stale)
        #expect(await owner.handlePairedRequest(.init(operation: .renew, source: source, sequence: 2, session: session)).status == .renewed)
        let local = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        #expect(await owner.handlePairedRequest(.init(operation: .release, source: source, sequence: 3, session: session)).status == .released)
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        await owner.releaseCapture(local)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func localStopRetainsPairUntilFinalPairedRelease() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let local = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        let source = UUID().uuidString
        let session = UUID().uuidString
        #expect(await owner.handlePairedRequest(.init(operation: .acquire, source: source, sequence: 1, session: session)).status == .acquired)
        await owner.releaseCapture(local)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        #expect(await owner.handlePairedRequest(.init(operation: .release, source: source, sequence: 2, session: session)).status == .released)
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func uncertainNativeStartRecoversWithoutUIOrTimedWaiting() async {
        let transport = DirectVoiceTransport()
        await transport.makeNativeReadsUncertain(2)
        let clock = DirectVoiceClock()
        let owner = coordinator(transport, clock: clock)
        let lease = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.nativeReadCount() == 3)
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        #expect(await transport.evidence().uiReads == 0)
        #expect(abs(clock.now() - 0.3) < 0.000_001)
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
    }

    @Test func uncertainNativeStopRecoversAndRestoresExactlyOnce() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let lease = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await transport.makeNativeReadsUncertain(2)
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.nativeReadCount() == 4)
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func persistentNativeUncertaintyRetainsUnsentOwnedRestore() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let first = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await transport.makeNativeReadsUncertain(3)
        await owner.releaseCapture(first)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        #expect(await owner.stateForTesting().ownedMutedApplicationPID == 42)
        let second = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(second)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
    }

    @Test func directPairRetainsApprovedCommandSpacing() async {
        let transport = DirectVoiceTransport()
        let clock = DirectVoiceClock()
        let owner = coordinator(transport, clock: clock)
        let lease = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        #expect(abs(clock.now() - 0.9) < 0.000_001)
        #expect(await transport.evidence().posts.count == 4)
    }

    @Test func realCaptureMetadataSaysSentWithoutClaimingVerifiedState() async {
        let transport = DirectVoiceTransport()
        let events = DirectVoiceEvents()
        let owner = coordinator(transport, events: events)
        let lease = await owner.prepareForCapture()
        await owner.captureStarted(lease, at: Date())
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        await owner.captureStopped(lease, at: Date(), reason: "stopped")
        let result = await events.recorded()
        #expect(result.count == 2)
        #expect(result.allSatisfy { $0.microphoneResult == "shortcutSent" })
        #expect(result.allSatisfy { $0.microphoneAttemptedAt != nil })
        #expect(result.allSatisfy { $0.metadata.contains("speaker_control_readback_muted=\"unknown\"") })
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func directStartAndStopIgnoreUnreadableOrAlreadyMutedUI() async {
        for state: ChatGPTVoiceMicrophoneState? in [nil, .muted, .listening] {
            let transport = DirectVoiceTransport(priorState: state)
            let owner = coordinator(transport)
            let lease = await owner.prepareForCapture()
            await owner.waitForPendingTransitionsForTesting()
            await owner.releaseCapture(lease)
            await owner.waitForPendingTransitionsForTesting()
            let result = await transport.evidence()
            #expect(result.posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
            #expect(result.uiReads == 0)
        }
    }

    @Test func overlappingCapturesInheritOneShortcutPair() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let first = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        let second = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(first)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
        await owner.releaseCapture(second)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts == ["mic-start", "speaker-start", "mic-stop", "speaker-stop"])
        #expect(await transport.evidence().uiReads == 0)
    }

    @Test func duplicateStopCannotPostAnotherInverse() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let lease = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        #expect(await transport.evidence().posts.count == 4)
    }

    @Test func replacementOrEndedCallNeverReceivesOldRestore() async {
        for ended in [false, true] {
            let transport = DirectVoiceTransport()
            let owner = coordinator(transport)
            let lease = await owner.prepareForCapture()
            await owner.waitForPendingTransitionsForTesting()
            if ended { await transport.endCall() } else { await transport.replaceCall() }
            await owner.releaseCapture(lease)
            await owner.waitForPendingTransitionsForTesting()
            #expect(await transport.evidence().posts == ["mic-start", "speaker-start"])
            #expect(await transport.evidence().uiReads == 0)
        }
    }

    @Test func refusedPostGetsNoRetryAndNoUnownedRestore() async {
        let transport = DirectVoiceTransport()
        await transport.refusePosts()
        let owner = coordinator(transport)
        let lease = await owner.prepareForCapture()
        await owner.waitForPendingTransitionsForTesting()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        let result = await transport.evidence()
        #expect(result.posts.isEmpty)
        #expect(result.attempts == ["mic-start", "speaker-start"])
        #expect(result.uiReads == 0)
    }

    @Test func rapidStopPairsAnySentStartOnceWithoutUIReads() async {
        let transport = DirectVoiceTransport()
        let owner = coordinator(transport)
        let lease = await owner.prepareForCapture()
        await owner.releaseCapture(lease)
        await owner.waitForPendingTransitionsForTesting()
        let result = await transport.evidence()
        for channel in ["mic", "speaker"] {
            let starts = result.posts.filter { $0 == "\(channel)-start" }.count
            let stops = result.posts.filter { $0 == "\(channel)-stop" }.count
            #expect(starts <= 1)
            #expect(stops == starts)
        }
        #expect(result.uiReads == 0)
    }
}
