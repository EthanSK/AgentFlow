import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import os

enum ChatGPTVoiceMicrophoneState: Equatable, Hashable, Sendable {
    case listening
    case muted
}

struct ChatGPTVoiceInputSnapshot: Equatable, Sendable {
    let applicationPID: pid_t
    let isInputRunning: Bool
    let microphoneState: ChatGPTVoiceMicrophoneState?
    let call: ChatGPTVoiceCall?
    let hasUncertainCallIdentity: Bool

    init(applicationPID: pid_t, isInputRunning: Bool, microphoneState: ChatGPTVoiceMicrophoneState?,
         call: ChatGPTVoiceCall?, hasUncertainCallIdentity: Bool = false) {
        self.applicationPID = applicationPID
        self.isInputRunning = isInputRunning
        self.microphoneState = microphoneState
        self.call = call
        self.hasUncertainCallIdentity = hasUncertainCallIdentity
    }
}

struct ChatGPTVoiceCaptureMuteLease: Equatable, Sendable {
    let id: UInt64

    fileprivate init(id: UInt64) { self.id = id }
}

/// What one suppression attempt observed. Local capture ignores it; a paired Mac's request
/// reports it back so the source can log what actually happened instead of claiming success.
enum ChatGPTVoiceSuppressionOutcome: String, Sendable {
    case alreadyOwned
    case noChatGPT
    case noActiveVoice
    case alreadyMuted
    case stateUnreadable
    case shortcutFailed
    case stillListening
    case mutedVerified
    case mutedUnverified
    case previousToggleUnconfirmed
    case captureSuperseded
}

enum ChatGPTVoiceRestorationOutcome: String, Sendable {
    case notOwned
    /// Another capture owner (local or paired) still needs suppression.
    case heldByOtherCapture
    case processChanged
    case voiceEnded
    case callChanged
    case userUnmuted
    case stateUnreadable
    case shortcutFailed
    case restoredVerified
    case restoredUnverified
    case previousToggleUnconfirmed
}

protocol ChatGPTVoiceMuteTransport: Sendable {
    func snapshot() async -> ChatGPTVoiceInputSnapshot?
    func captureBoundarySnapshot(readMicrophone: Bool) async -> ChatGPTVoiceInputSnapshot?
    func postMicrophoneToggle(
        from before: ChatGPTVoiceInputSnapshot,
        toward target: ChatGPTVoiceMicrophoneState,
        using authority: ChatGPTVoiceShortcutAuthority
    ) async -> Date?
    func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceMicrophoneState?
    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot, toward target: ChatGPTVoiceMicrophoneState,
                              using authority: ChatGPTVoiceShortcutAuthority, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date?
}

extension ChatGPTVoiceMuteTransport {
    func captureBoundarySnapshot(readMicrophone: Bool) async -> ChatGPTVoiceInputSnapshot? { await snapshot() }

    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot, toward target: ChatGPTVoiceMicrophoneState,
                              using authority: ChatGPTVoiceShortcutAuthority, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard permit.isValid else { return nil }
        return await postMicrophoneToggle(from: before, toward: target, using: authority)
    }
}

/// Owns recording-scoped changes to ChatGPT Voice's microphone and speakers.
///
/// This is intentionally driven by `Recorder`'s real hardware-capture boundaries rather than by
/// transcription jobs or `RecordingActivityNotifier`: a finished recording may keep transcribing
/// after the microphone belongs to a newer session, while the notifier is reserved for the proven
/// YouTube playback bridge. The coordinator never mutates Accessibility, changes global input
/// state, activates ChatGPT, or moves the pointer.
///
/// Core Audio shows whether ChatGPT is using an input stream, including when its Voice
/// microphone is muted. Ethan's 28 November request requires a readable state
/// before either control can change; unknown never authorizes a blind toggle.
/// Exact call boundaries reject a replacement call in the same process. A posted
/// shortcut remains an attempt, and UI state cannot attribute an unobserved
/// external mute/unmute/mute sequence to its owner. — GPT-6.1 Sol
/// Accessibility is never used to activate ChatGPT, set focus, press the control, or move the
/// pointer; the only mutation remains the user-configured keyboard command. VoiceInk++ deliberately
/// does not poll that tree while recording—the rejected polling experiment caused lag. The only
/// repeated reads are the bounded background checks at a capture Start or Stop (at most
/// twenty within fifteen seconds locally, or ten within five seconds for a paired
/// request, cancelled by the next boundary). Ethan extended local recovery on
/// 2026-12-08 so temporarily unreadable controls have longer to return.
///
/// Paired Macs: a capture on another explicitly configured Mac is one more *owner* of the same
/// suppression, never a second mechanism. Suppression is attempted when any owner begins (and
/// is a no-op while already owned), and restoration runs only when the last owner ends, so a
/// paired release can never unmute ChatGPT under this Mac's own live capture and vice versa.
/// Paired ordering, duplicates and expiry are decided by `PairedVoiceMuteLedger` before any
/// transition is queued. This Mac's own capture boundaries are forwarded to its configured
/// recipients through `pairedFanOut`; requests received from other Macs are never forwarded,
/// so two Macs configured for each other cannot loop.
///
/// Local capture still requires the exact accepted `F20` binding, while a paired owner on an
/// opted-in Mac uses that Mac's own validated binding for the same command. Ownership remembers
/// which one posted the mute, so the inverse pairs it whichever owner happens to finish last.
actor ChatGPTVoiceCaptureMuteCoordinator {
    static let shared: ChatGPTVoiceCaptureMuteCoordinator = {
        let transport = SystemChatGPTVoiceMuteTransport()
        return ChatGPTVoiceCaptureMuteCoordinator(
            transport: transport,
            pairedFanOut: PairedVoiceMuteBroadcaster.shared,
            localPairedSourceID: PairedVoiceMuteBroadcaster.shared.sourceID,
            pairedActivity: .shared,
            // Both local and paired recordings use the same state-checked speaker control.
            speaker: ChatGPTVoiceCaptureSpeaker(transport: transport, automaticControlEnabled: true),
            events: CodexVoiceCaptureEventSender.shared,
            backgroundStateResolution: true,
            progress: { ChatGPTVoiceControlProgressPresenter.publish($0) }
        )
    }()

    private let transport: any ChatGPTVoiceMuteTransport
    private let pairedFanOut: (any PairedVoiceMuteFanOut)?
    private let localPairedSourceID: String?
    private let pairedLeaseTimer: any PairedVoiceMuteLeaseTimer
    private let pairedActivity: PairedVoiceMuteActivity?
    private let speaker: ChatGPTVoiceCaptureSpeaker?
    private let events: (any CodexVoiceCaptureEventSending)?
    private let shortcutUptime: @Sendable () -> TimeInterval
    private let waitForShortcutGap: @Sendable (TimeInterval) async throws -> Void
    private var lastSpeakerShortcutUptime: TimeInterval?
    private var captureEvents: [UInt64: CodexVoiceCaptureContext] = [:]
    private let logger = Logger(
        subsystem: "com.ethansk.VoiceInkPlusPlus",
        category: "ChatGPTVoiceCaptureMute"
    )

    private var nextLeaseID: UInt64 = 0
    private var microphoneAttemptedAt: Date?
    private var requestedLease: ChatGPTVoiceCaptureMuteLease?
    private var appliedLease: ChatGPTVoiceCaptureMuteLease?
    /// Paired-Mac owners admitted by the ledger, applied in the same transition order.
    private var appliedPairedOwners: Set<PairedVoiceMuteOwner> = []
    private var pairedLedger = PairedVoiceMuteLedger()
    private var pairedExpiries: [String: PairedVoiceMuteScheduledTimer] = [:]
    private var ownedMicrophoneMute: (call: ChatGPTVoiceCall, authority: ChatGPTVoiceShortcutAuthority)?
    private var transitionTail: Task<Void, Never> = Task {}
    private let backgroundStateResolution: Bool
    private let progress: @Sendable (ChatGPTVoiceControlProgressUpdate) -> Void
    private var nextProgressOperationID: UInt64 = 0
    /// The newest local request's queued loop and its final-dispatch permit.
    private var localTransition: Task<Void, Never>?
    private var localResolutionPermit: ChatGPTVoiceResolutionPermit?
    private var pairedStart: Task<ResolutionResult?, Never>?
    private var pairedStartPermit: ChatGPTVoiceResolutionPermit?
    /// A new owner can arrive while either Stop is off-actor checking the call.
    /// Invalidate this before enqueueing work so the old inverse cannot be posted.
    private var restorationPermit: ChatGPTVoiceResolutionPermit?
    private var microphoneToggleConfirmation = ChatGPTVoiceToggleConfirmation()
    /// Any Voice shortcut post (either channel, local or paired) for 300ms spacing.
    private var lastShortcutPostUptime: TimeInterval?
    /// Real hardware times that arrive before background resolution identifies the call.
    private var pendingLifecycle: [UInt64: PendingCaptureLifecycle] = [:]

    private struct PendingCaptureLifecycle {
        var startedAt: Date?
        var stop: (at: Date, reason: String)?
    }

    private struct ResolutionRequest: Sendable {
        let progressOperationID: UInt64?
        let muted: Bool
        let microphoneAuthority: ChatGPTVoiceShortcutAuthority
        let joinsLocalHold: Bool
        let permit: ChatGPTVoiceResolutionPermit
        let policy: ChatGPTVoiceStateResolutionPolicy
        let requestedAt: TimeInterval
    }

    private struct ResolutionResult: Sendable {
        var call: ChatGPTVoiceCall?
        var suppression: ChatGPTVoiceSuppressionOutcome = .captureSuperseded
        var restoration: ChatGPTVoiceRestorationOutcome = .notOwned
        var speakerPost: ChatGPTVoiceSpeakerPost?
        var speakerConfirmed: Bool?
    }

    init(
        transport: any ChatGPTVoiceMuteTransport,
        pairedFanOut: (any PairedVoiceMuteFanOut)? = nil,
        localPairedSourceID: String? = nil,
        pairedLeaseTimer: any PairedVoiceMuteLeaseTimer = TaskPairedVoiceMuteLeaseTimer(),
        pairedActivity: PairedVoiceMuteActivity? = nil,
        speaker: ChatGPTVoiceCaptureSpeaker? = nil,
        events: (any CodexVoiceCaptureEventSending)? = nil,
        backgroundStateResolution: Bool = false,
        progress: @escaping @Sendable (ChatGPTVoiceControlProgressUpdate) -> Void = { _ in },
        shortcutUptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        waitForShortcutGap: @escaping @Sendable (TimeInterval) async throws -> Void = {
            try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
        }
    ) {
        self.transport = transport
        self.pairedFanOut = pairedFanOut
        self.localPairedSourceID = localPairedSourceID?.lowercased()
        self.pairedLeaseTimer = pairedLeaseTimer
        self.pairedActivity = pairedActivity
        self.speaker = speaker
        self.events = events
        self.backgroundStateResolution = backgroundStateResolution
        self.progress = progress
        self.shortcutUptime = shortcutUptime
        self.waitForShortcutGap = waitForShortcutGap
    }

    /// Local production resolution is queued independently from capture hardware.
    /// Ethan's 2026-11-28 bounded-retry request supersedes the old blocking preflight:
    /// the checks must never hold dictation, Stop, UI or paste for their bounded
    /// recovery window, so this returns before the first read. The non-background
    /// composition remains for one-step fixtures. — Claude Opus 5.5
    func prepareForCapture() async -> ChatGPTVoiceCaptureMuteLease {
        nextLeaseID &+= 1
        let lease = ChatGPTVoiceCaptureMuteLease(id: nextLeaseID)
        requestedLease = lease
        // Paired Macs get their request in parallel with this Mac's own preflight. The call
        // only records ordered intent and spawns bounded background SSH work; it never waits on
        // the network, so an asleep or unreachable recipient cannot delay the start sound or
        // AUHAL. Typing-only sessions never reach this method, so they mute nothing anywhere.
        if backgroundStateResolution {
            restorationPermit?.invalidate()
            if events != nil { pendingLifecycle[lease.id] = PendingCaptureLifecycle() }
            queueLocalResolution(lease, muted: true, activity: nil)
            pairedFanOut?.captureBegan(localLeaseID: lease.id)
            return lease
        }

        pairedFanOut?.captureBegan(localLeaseID: lease.id)
        let previous = transitionTail
        let transition = Task { [weak self] in
            await previous.value
            guard !Task.isCancelled else { return }
            await self?.beginCapture(lease)
        }
        transitionTail = transition
        await withTaskCancellationHandler(operation: {
            await transition.value
        }, onCancel: {
            transition.cancel()
            Task { await self.releaseCapture(lease) }
        })
        return lease
    }

    /// End only the exact capture generation that acquired the lease. Recorder operations can
    /// interleave across an audio-queue await; a late stop from generation A must never restore
    /// ChatGPT while a newer generation B owns the microphone.
    func releaseCapture(_ lease: ChatGPTVoiceCaptureMuteLease, keepPairedUntilHardwareStops: Bool = false) async {
        guard requestedLease == lease else {
            logger.debug("Ignored stale ChatGPT Voice capture release lease=\(lease.id, privacy: .public)")
            pendingLifecycle.removeValue(forKey: lease.id)
            await finishCaptureEvent(lease, microphone: .heldByOtherCapture, speakerPost: nil)
            return
        }
        requestedLease = nil
        // Only the exact current lease reaches paired Macs. A stale release from an older
        // capture generation must not end the newer capture's remote suppression either.
        if backgroundStateResolution {
            // The cooperative-quit guard covers the bounded restore loop.
            queueLocalResolution(lease, muted: false, activity: pairedActivity?.beginOperation())
            if !keepPairedUntilHardwareStops { pairedFanOut?.captureEnded(localLeaseID: lease.id) }
            return
        }
        if !keepPairedUntilHardwareStops { pairedFanOut?.captureEnded(localLeaseID: lease.id) }

        // Recorder Stop can finish before this queued restoration. Keep a cooperative
        // quit from dropping the speaker restore while the existing queue settles.
        let speakerRestoration = speaker == nil ? nil : pairedActivity?.beginOperation()
        let activity = pairedActivity
        let previous = transitionTail
        transitionTail = Task { [weak self] in
            defer {
                if let speakerRestoration { activity?.finishOperation(speakerRestoration) }
            }
            await previous.value
            guard !Task.isCancelled else { return }
            await self?.endCapture(lease)
        }
    }

    /// Applies one request from a paired Mac's capture and reports what this Mac observed.
    ///
    /// The ledger decision and the queued transition are created in one actor turn, so the
    /// transition order always equals the ledger's sequence order even when several SSH
    /// deliveries race. Only `acquire` can post the mute shortcut; `renew` touches neither
    /// ChatGPT nor Accessibility, preserving the no-polling rule during long recordings.
    func handlePairedRequest(_ request: PairedVoiceMuteRequest) async -> PairedVoiceMuteResponse {
        if let localPairedSourceID, request.source == localPairedSourceID {
            // An Agent Bridge alias that resolves back to this Mac. This Mac's own capture
            // already owns suppression locally; a second owner would only delay restoration.
            return PairedVoiceMuteResponse(status: .rejected, detail: "loopback")
        }
        let operation = pairedActivity?.beginOperation()
        guard pairedActivity == nil || operation != nil else {
            return PairedVoiceMuteResponse(status: .rejected, detail: "shuttingDown")
        }
        defer {
            if let operation {
                pairedActivity?.finishOperation(operation,
                    remoteCaptureActive: !pairedLedger.activeOwners.isEmpty)
            }
        }
        let pairedHoldWasActive = !pairedLedger.activeOwners.isEmpty
        let decision = pairedLedger.apply(request, now: ProcessInfo.processInfo.systemUptime)
        switch decision {
        case .stale:
            logger.debug("Ignored a paired Voice mute request that was not newer than its source's last request")
            return PairedVoiceMuteResponse(status: .stale)
        case .unknownSession:
            return PairedVoiceMuteResponse(status: .unknownSession)
        case .capacityExceeded:
            logger.error("Rejected a paired Voice mute request because too many paired sources are tracked")
            return PairedVoiceMuteResponse(status: .rejected, detail: "capacity")
        case .renewed(let owner, let lease):
            schedulePairedExpiry(owner: owner, lease: lease)
            return PairedVoiceMuteResponse(status: .renewed)
        case .acquired(let owner, let replaced, let lease):
            schedulePairedExpiry(owner: owner, lease: lease)
            if backgroundStateResolution {
                restorationPermit?.invalidate()
                // An overlapping capture joins the hold. It must not re-mute a
                // channel the user has changed during the existing paired hold.
                guard !pairedHoldWasActive else {
                    return .init(status: .acquired, detail: "heldByOtherCapture")
                }
                let resolution = makePairedResolution(muted: true, joinsLocalHold: requestedLease != nil)
                pairedStartPermit = resolution.permit
                let transition = enqueuePairedTransition { await $0.resolveStart(resolution) }
                pairedStart = transition
                if resolution.joinsLocalHold {
                    // `acquired` admits the lease; it does not confirm either mute.
                    // Keep the serialized join and its permit, but do not make an
                    // existing peer wait behind the longer local recovery loop.
                    // The active ledger retains the cooperative-quit hold.
                    return pairedReply(.acquired, request: request,
                        microphone: "joiningLocalHold", speakerConfirmed: nil)
                }
                let result = await transition.value
                return pairedReply(.acquired, request: request, microphone: result?.suppression.rawValue,
                                   speakerConfirmed: result?.speakerConfirmed)
            }
            let transition = enqueuePairedTransition { coordinator in
                await coordinator.beginPairedCapture(owner, replacing: replaced)
            }
            let outcome = await transition.value
            logger.notice("Paired capture acquired seq=\(request.sequence, privacy: .public) session=\(String(request.session.prefix(8)), privacy: .public) outcome=\(outcome?.rawValue ?? "unavailable", privacy: .public)")
            return PairedVoiceMuteResponse(status: .acquired, detail: outcome?.rawValue)
        case .released(let owner):
            cancelPairedExpiry(source: owner.source)
            if backgroundStateResolution {
                let result = await finishPairedHold()
                return pairedReply(.released, request: request, microphone: result.restoration.rawValue,
                                   speakerConfirmed: result.speakerConfirmed)
            }
            let transition = enqueuePairedTransition { coordinator in
                await coordinator.endPairedCapture(owner)
            }
            let outcome = await transition.value
            logger.notice("Paired capture released seq=\(request.sequence, privacy: .public) session=\(String(request.session.prefix(8)), privacy: .public) outcome=\(outcome?.rawValue ?? "unavailable", privacy: .public)")
            return PairedVoiceMuteResponse(status: .released, detail: outcome?.rawValue)
        }
    }

    private func pairedReply(_ status: PairedVoiceMuteResponse.Status, request: PairedVoiceMuteRequest,
                             microphone: String?, speakerConfirmed: Bool?) -> PairedVoiceMuteResponse {
        let speaker = speakerConfirmed.map { $0 ? "confirmed" : "unconfirmed" } ?? "notReported"
        logger.notice("Paired capture \(status.rawValue, privacy: .public) seq=\(request.sequence, privacy: .public) session=\(String(request.session.prefix(8)), privacy: .public) mic=\(microphone ?? "none", privacy: .public) speaker=\(speaker, privacy: .public)")
        return .init(status: status, detail: microphone, speakerConfirmed: speakerConfirmed)
    }

    /// Reports only successful hardware capture, including first enable and resume. — GPT-6.1 Sol
    func captureStarted(_ lease: ChatGPTVoiceCaptureMuteLease, at date: Date) async {
        guard var context = captureEvents[lease.id], context.startedAt == nil else {
            // Background resolution identifies the call after hardware starts. Keep
            // the real start until that exact lease's first loop finishes.
            if captureEvents[lease.id] == nil, var pending = pendingLifecycle[lease.id],
               pending.startedAt == nil {
                pending.startedAt = date
                pendingLifecycle[lease.id] = pending
            }
            return
        }
        context.startedAt = date
        captureEvents[lease.id] = context
        await events?.record(CodexVoiceCaptureEvent(id: context.id, phase: "started", call: context.call,
            startedAt: date, occurredAt: date, microphoneResult: context.microphoneResult.rawValue,
            microphoneAttemptedAt: context.microphoneAttemptedAt, checkedAt: context.checkedAt,
            speakerPost: context.speakerPost))
        await flushStoppedCaptureEvent(lease)
    }

    /// Removes a preflight that never produced usable hardware capture. — GPT-6.1 Sol
    func captureAborted(_ lease: ChatGPTVoiceCaptureMuteLease, endPairedCapture: Bool = false) {
        if endPairedCapture { pairedFanOut?.captureEnded(localLeaseID: lease.id) }
        captureEvents.removeValue(forKey: lease.id)
        // A still-running loop then finds no pending lifecycle and creates no event.
        pendingLifecycle.removeValue(forKey: lease.id)
    }

    /// Joins the real hardware end to the owned restore even when Voice restored
    /// during the capture tail. Paired Macs remain suppressed until this boundary.
    /// Found and fixed by GPT-6.2 Sol.
    func captureStopped(_ lease: ChatGPTVoiceCaptureMuteLease, at date: Date, reason: String,
                        endPairedCapture: Bool = false) async {
        if endPairedCapture { pairedFanOut?.captureEnded(localLeaseID: lease.id) }
        if captureEvents[lease.id] == nil, pendingLifecycle[lease.id] != nil {
            pendingLifecycle[lease.id]?.stop = (date, reason)
            return
        }
        captureEvents[lease.id]?.stoppedAt = date
        captureEvents[lease.id]?.stopReason = reason
        await flushStoppedCaptureEvent(lease)
    }

    private func finishCaptureEvent(_ lease: ChatGPTVoiceCaptureMuteLease,
                                    microphone: ChatGPTVoiceRestorationOutcome,
                                    speakerPost: ChatGPTVoiceSpeakerPost?) async {
        guard var context = captureEvents[lease.id] else { return }
        context.restoration = (microphone, microphone == .heldByOtherCapture ? nil : microphoneAttemptedAt,
                               Date(), speakerPost)
        captureEvents[lease.id] = context
        // Stop's hardware continuation may reach the actor before Start's continuation.
        // Keep the real end until that exact start arrives; failed hardware explicitly aborts it.
        await flushStoppedCaptureEvent(lease)
    }

    private func flushStoppedCaptureEvent(_ lease: ChatGPTVoiceCaptureMuteLease) async {
        guard let context = captureEvents[lease.id], let startedAt = context.startedAt,
              let stoppedAt = context.stoppedAt, let restoration = context.restoration else { return }
        captureEvents.removeValue(forKey: lease.id)
        await events?.record(CodexVoiceCaptureEvent(id: context.id, phase: context.stopReason, call: context.call,
            startedAt: startedAt, occurredAt: stoppedAt, microphoneResult: restoration.microphone.rawValue,
            microphoneAttemptedAt: restoration.attemptedAt,
            checkedAt: restoration.checkedAt, speakerPost: restoration.speakerPost))
    }

    func waitForPendingTransitionsForTesting() async {
        let tail = transitionTail
        await tail.value
    }

    func stateForTesting() -> (captureActive: Bool, ownedMutedApplicationPID: pid_t?) {
        (appliedLease != nil, ownedMicrophoneMute?.call.applicationPID)
    }

    func pairedOwnerCountForTesting() -> Int {
        appliedPairedOwners.count
    }

    func pendingPairedOwnerCountForTesting() -> Int { pairedLedger.activeOwners.count }

    func hasQueuedLocalCaptureForTesting() -> Bool {
        requestedLease != nil && requestedLease != appliedLease
    }

    private func enqueuePairedTransition<Result: Sendable>(
        _ body: @escaping @Sendable (ChatGPTVoiceCaptureMuteCoordinator) async -> Result
    ) -> Task<Result?, Never> {
        let previous = transitionTail
        let transition = Task { [weak self] () -> Result? in
            await previous.value
            guard let self else { return nil }
            return await body(self)
        }
        transitionTail = Task { _ = await transition.value }
        return transition
    }

    private func schedulePairedExpiry(
        owner: PairedVoiceMuteOwner,
        lease: PairedVoiceMuteLedger.Lease
    ) {
        pairedExpiries.removeValue(forKey: owner.source)?.cancel()
        let source = owner.source
        let generation = lease.generation
        pairedExpiries[source] = pairedLeaseTimer.schedule(
            after: TimeInterval(lease.seconds)
        ) { [weak self] in
            await self?.expirePairedLease(source: source, generation: generation)
        }
    }

    private func cancelPairedExpiry(source: String) {
        pairedExpiries.removeValue(forKey: source)?.cancel()
    }

    /// A source that slept, lost its network or crashed stops renewing. Ending its ownership
    /// here uses the ordinary restoration path, including the exact-call and
    /// readable-user-state checks.
    private func expirePairedLease(source: String, generation: UInt64) async {
        let operation = pairedActivity?.beginOperation()
        guard pairedActivity == nil || operation != nil else { return }
        defer {
            if let operation {
                pairedActivity?.finishOperation(operation,
                    remoteCaptureActive: !pairedLedger.activeOwners.isEmpty)
            }
        }
        guard let owner = pairedLedger.expire(source: source, generation: generation) else {
            return
        }
        pairedExpiries.removeValue(forKey: source)
        logger.notice("A paired Mac's capture lease expired without a release; ending its suppression ownership")
        if backgroundStateResolution {
            _ = await finishPairedHold()
            return
        }
        let transition = enqueuePairedTransition { coordinator in
            await coordinator.endPairedCapture(owner)
        }
        _ = await transition.value
    }

    private func makePairedResolution(muted: Bool, joinsLocalHold: Bool = false) -> ResolutionRequest {
        ResolutionRequest(progressOperationID: nil, muted: muted,
            microphoneAuthority: .deviceConfiguredBinding, joinsLocalHold: joinsLocalHold,
            permit: ChatGPTVoiceResolutionPermit(),
            policy: .pairedCapture,
            requestedAt: shortcutUptime())
    }

    private func finishPairedHold() async -> ResolutionResult {
        guard pairedLedger.activeOwners.isEmpty else {
            return ResolutionResult(restoration: .heldByOtherCapture)
        }
        pairedStartPermit?.invalidate()
        pairedStart?.cancel()
        pairedStart = nil
        pairedStartPermit = nil
        guard requestedLease == nil else {
            return ResolutionResult(restoration: .heldByOtherCapture)
        }
        let resolution = makePairedResolution(muted: false)
        restorationPermit?.invalidate()
        restorationPermit = resolution.permit
        let transition = enqueuePairedTransition { await $0.resolveStop(resolution) }
        return await transition.value ?? ResolutionResult(restoration: .heldByOtherCapture)
    }

    private func beginCapture(_ lease: ChatGPTVoiceCaptureMuteLease) async {
        appliedLease = lease
        // Keep the microphone snapshot before either toggle so a repaint
        // cannot turn an already-muted mic into the unknown-state fallback.
        let before = await transport.snapshot()
        guard requestedLease == lease, !Task.isCancelled else { return }
        let speakerPost = await speaker?.silenceForCapture()
        recordSpeakerShortcut(speakerPost)
        let microphone = await suppressChatGPTVoiceIfNeeded(
            using: .acceptedLocalBinding, before: before, intent: .local(lease))
        if events != nil, let call = before?.call {
            captureEvents[lease.id] = CodexVoiceCaptureContext(call: call,
                microphoneResult: microphone, microphoneAttemptedAt: microphoneAttemptedAt,
                checkedAt: Date(), speakerPost: speakerPost)
        }
    }

    private func endCapture(_ lease: ChatGPTVoiceCaptureMuteLease) async {
        // A replacement cancelled before applying can still inherit the older
        // speaker toggle. The final unrequested lease settles it; an outstanding
        // newer request must keep its silence. Found and fixed by GPT-6.1 Sol.
        guard appliedLease == lease || (requestedLease == nil && appliedLease != nil) else { return }
        appliedLease = nil
        // Preserve a readable manual mic-unmute before the speaker action can
        // repaint Voice. This is one fresh microphone snapshot,
        // never cached state for a later capture/call. Paired owners still own
        // only the microphone and keep the same last-owner restoration rule.
        let before = appliedPairedOwners.isEmpty && ownedMicrophoneMute != nil
            ? await transport.snapshot() : nil
        let speakerPost = requestedLease == nil ? await speaker?.restoreAfterCapture() : nil
        recordSpeakerShortcut(speakerPost)
        // A queued local capture inherits silence. Paired capture owns only the
        // existing microphone path, so it cannot keep the local speaker silenced.
        if !appliedPairedOwners.isEmpty {
            // A paired Mac is still capturing speech that ChatGPT here must not hear.
            logger.notice("Local capture ended while a paired Mac still needs ChatGPT Voice suppression; restoration deferred to the last owner")
            await finishCaptureEvent(lease, microphone: .heldByOtherCapture, speakerPost: speakerPost)
        } else {
            let restored = await restoreChatGPTVoiceIfOwned(current: before)
            await finishCaptureEvent(lease, microphone: restored, speakerPost: speakerPost)
        }
    }

    // MARK: Background desired-state resolution (local and paired capture)
    //
    // One serialized bounded loop services both channels for each authorized
    // hold boundary. Per check: one fresh microphone snapshot (taken before any speaker
    // repaint can hide a manual change), then speaker, then microphone, keeping the
    // existing speaker-before-microphone order and 300ms between any two commands.
    // Unknown reads retry. An opposite label after dispatch never proves the
    // shortcut missed, so only a matching state or replacement call allows
    // another post. The loop ends on observed state, a newer hold boundary
    // or its local/paired deadline. No polling or replay survives it. Reads cannot prove
    // who caused an unseen external change, and this is not atomic ownership.
    // — Claude Opus 5.5

    private func queueLocalResolution(_ lease: ChatGPTVoiceCaptureMuteLease, muted: Bool, activity: UUID?) {
        // Only the newest local request has authority. Invalidating the old permit
        // reaches its final off-actor dispatch after the AX read, not just its next
        // loop step; a dispatch already inside the permit lock finishes first and its
        // ownership is retained for the request below to settle.
        localResolutionPermit?.invalidate()
        localTransition?.cancel()
        nextProgressOperationID &+= 1
        let operationID = nextProgressOperationID
        let request = ResolutionRequest(progressOperationID: operationID, muted: muted,
            microphoneAuthority: .acceptedLocalBinding, joinsLocalHold: false,
            permit: ChatGPTVoiceResolutionPermit(),
            policy: .localCapture,
            requestedAt: shortcutUptime())
        if !muted {
            if pairedSuppressionIsPending {
                // The last paired release will own restoration, even if that
                // release is received before this local Stop runs.
                request.permit.invalidate()
            } else {
                restorationPermit?.invalidate()
                restorationPermit = request.permit
            }
        }
        // Retire the old display immediately; rendering is fire-and-forget and never
        // changes retry deadlines, Voice reads, capture or delivery. — GPT-6.1 Sol
        reportProgress(request, attempt: 0, phase: .dismissed)
        localResolutionPermit = request.permit
        logger.notice("Voice capture queued lease=\(lease.id, privacy: .public) operation=\(operationID, privacy: .public) muting=\(muted, privacy: .public) uptime=\(request.requestedAt, privacy: .public)")
        let previous = transitionTail
        let activityOwner = pairedActivity
        let transition = Task { [weak self] in
            defer { if let activity { activityOwner?.finishOperation(activity) } }
            await previous.value
            // Always enter the actor, even when cancelled, so lifecycle metadata for
            // this exact lease is consumed or finished rather than leaked.
            await self?.runLocalResolution(request, lease: lease)
        }
        transitionTail = transition
        localTransition = transition
    }

    private func runLocalResolution(_ request: ResolutionRequest, lease: ChatGPTVoiceCaptureMuteLease) async {
        defer {
            let elapsedMilliseconds = Int((shortcutUptime() - request.requestedAt) * 1_000)
            logger.notice("Voice capture resolution lease=\(lease.id, privacy: .public) muting=\(request.muted, privacy: .public) elapsedMs=\(elapsedMilliseconds, privacy: .public)")
        }
        if request.muted {
            var result = ResolutionResult()
            if !isSuperseded(request) {
                appliedLease = lease
                result = await resolveStart(request)
            }
            await completeLocalStart(lease, result)
        } else {
            // Even when a paired start supersedes this inverse, the local hardware
            // lease has ended. Its queued successor will set its own applied lease.
            appliedLease = nil
            guard !isSuperseded(request) else {
                await finishCaptureEvent(lease, microphone: .heldByOtherCapture, speakerPost: nil)
                return
            }
            let result = await resolveStop(request)
            await finishCaptureEvent(lease, microphone: result.restoration, speakerPost: result.speakerPost)
        }
    }

    private func resolveStart(_ request: ResolutionRequest) async -> ResolutionResult {
        var result = ResolutionResult()
        var microphoneOutcome: ChatGPTVoiceSuppressionOutcome?
        var microphoneDone = false
        var speakerDone = !(speaker?.automaticControlIsEnabled ?? false)
        var microphonePosted = false, microphoneRefused = false, microphoneReadable = false
        var speakerPosted = false
        var microphoneConfirmed = false
        var speakerConfirmed = speakerDone
        var progressPresented = false
        var bound: ChatGPTVoiceCall?
        var checks = 0
        microphoneAttemptedAt = nil
        checking: for delay in request.policy.checkDelays {
            guard !(microphoneDone && speakerDone), await waitBeforeCheck(delay, request) else { break }
            checks += 1
            let freshSnapshot = await transport.captureBoundarySnapshot(readMicrophone: !microphoneDone)
            guard isActive(request) else { break }
            guard let snapshot = freshSnapshot else {
                // No uniquely identified ChatGPT app: nothing exists to silence.
                microphoneOutcome = .noChatGPT
                microphoneDone = true
                speakerDone = true
                break
            }
            // The recording boundary identifies the unique Voice call even while
            // Core Audio reports no running input. Only a readable control may act.
            if bound == nil { bound = snapshot.call }
            guard let call = bound else {
                // Voice can be active with its input paused. An uncertain identity
                // uses the existing bounded checks and still cannot authorize a mute.
                if snapshot.isInputRunning || snapshot.hasUncertainCallIdentity { continue }
                microphoneOutcome = .noActiveVoice
                microphoneDone = true
                speakerDone = true
                break
            }
            result.call = call
            // An unreadable transition can reveal this call later. A positively
            // ended or replaced call closes this recording's mute opportunity.
            if snapshot.call != call, snapshot.call != nil || !snapshot.hasUncertainCallIdentity {
                if !microphonePosted { microphoneOutcome = .noActiveVoice }
                break
            }
            reportProgress(request, attempt: checks, phase: .checking)
            progressPresented = true

            if !speakerDone, let speaker {
                if let current = snapshot.call, current != call {
                    speakerDone = true // Never follow a replacement call.
                } else if snapshot.call == call {
                    let step = await speaker.decideResolution(muted: true, call: call,
                        preservingOwnedState: request.joinsLocalHold)
                    guard isActive(request) else { break }
                    switch step.decision {
                    case .satisfied:
                        speakerDone = true
                        speakerConfirmed = step.observation?.call == call && step.observation?.isMuted == true
                        if !speakerPosted, let observation = step.observation { result.speakerPost = .observed(observation) }
                    case .wait:
                        break
                    case .post:
                        guard await waitForShortcutSpacing(request) else { break checking }
                        if let attemptedAt = await speaker.postResolution(muted: true, call: call,
                            deadline: deadline(request), permit: request.permit) {
                            noteShortcutPosted(speaker: true, request: request, attemptedAt: attemptedAt)
                            speakerPosted = true
                            result.speakerPost = .postedDirectly(call: call, attemptedAt: attemptedAt)
                        }
                    }
                }
            }

            guard !microphoneDone else { continue }
            guard let microphoneCall = snapshot.call else { continue }
            guard microphoneCall == call else {
                microphoneOutcome = .noActiveVoice
                microphoneDone = true
                continue
            }
            if let owned = ownedMicrophoneMute, owned.call != call { ownedMicrophoneMute = nil }
            if request.joinsLocalHold, ownedMicrophoneMute?.call == call {
                // The paired capture inherits the local channel lease. A manual
                // unmute during that lease is not a fresh mute opportunity.
                microphoneDone = true
                switch snapshot.microphoneState {
                case .muted: microphoneOutcome = .alreadyOwned
                case .listening: microphoneOutcome = .stillListening
                case nil: microphoneOutcome = .stateUnreadable
                }
                continue
            }
            if snapshot.microphoneState != nil { microphoneReadable = true }
            switch microphoneToggleConfirmation.decide(read: snapshot.microphoneState.map { $0 == .muted },
                                                    target: true, call: call) {
            case .satisfied:
                microphoneDone = true
                microphoneConfirmed = true
                // A readable mute that this Mac never posted or inherited belongs to
                // Ethan or H Chat: leave it unowned so Stop never unmutes it.
                microphoneOutcome = ownedMicrophoneMute?.call == call
                    ? (microphonePosted ? .mutedVerified : .alreadyOwned) : .alreadyMuted
            case .wait:
                break
            case .post:
                guard await waitForShortcutSpacing(request) else { break checking }
                let authority = ownedMicrophoneMute?.authority ?? request.microphoneAuthority
                if let attemptedAt = await transport.postMicrophoneToggle(from: snapshot, toward: .muted,
                    using: authority, beforeDeadline: deadline(request), permit: request.permit) {
                    // Retained even if cancellation arrived during the real dispatch.
                    ownedMicrophoneMute = (call, authority)
                    microphoneToggleConfirmation.recordPost(muted: true, call: call)
                    noteShortcutPosted(speaker: false, request: request, attemptedAt: attemptedAt)
                    microphoneAttemptedAt = attemptedAt
                    microphonePosted = true
                } else {
                    microphoneRefused = true
                }
            }
        }
        if let microphoneOutcome { result.suppression = microphoneOutcome }
        else if microphonePosted { result.suppression = .mutedUnverified }
        else if isSuperseded(request) { result.suppression = .captureSuperseded }
        else if let call = result.call, microphoneToggleConfirmation.hasPendingToggle(for: call) {
            result.suppression = .previousToggleUnconfirmed
        }
        else if microphoneRefused { result.suppression = .shortcutFailed }
        else { result.suppression = microphoneReadable ? .stillListening : .stateUnreadable }
        if speaker?.automaticControlIsEnabled == true, result.call != nil {
            result.speakerConfirmed = speakerConfirmed
        }
        if progressPresented {
            reportProgress(request, attempt: checks, phase: isSuperseded(request) ? .dismissed
                : (microphoneConfirmed && speakerConfirmed ? .confirmed : .unconfirmed))
        }
        logger.notice("Voice Start resolution checks=\(checks, privacy: .public) mic=\(result.suppression.rawValue, privacy: .public) speakerConfirmed=\(speakerConfirmed, privacy: .public) superseded=\(self.isSuperseded(request), privacy: .public)")
        return result
    }

    private func resolveStop(_ request: ResolutionRequest) async -> ResolutionResult {
        guard !isSuperseded(request) else { return ResolutionResult(restoration: .heldByOtherCapture) }
        var result = ResolutionResult()
        // Restore only channels this Mac's captures actually changed, on that exact call.
        let owned = ownedMicrophoneMute
        let speakerCall = await speaker?.ownedCallForResolution()
        var microphoneOutcome: ChatGPTVoiceRestorationOutcome? = owned == nil ? .notOwned : nil
        var speakerDone = speakerCall == nil
        var microphonePosted = false, microphoneRefused = false, speakerPosted = false
        var microphoneConfirmed = owned == nil
        var speakerConfirmed = speakerDone
        var progressPresented = false
        var unresolvedMicrophone = ChatGPTVoiceRestorationOutcome.stateUnreadable
        var checks = 0
        result.call = owned?.call ?? speakerCall
        microphoneAttemptedAt = nil
        checking: for delay in request.policy.checkDelays {
            // Ethan's start/stop check includes recordings that posted no mute.
            // That Stop gets one read-only check and no restore authority.
            guard checks == 0 || microphoneOutcome == nil || !speakerDone,
                  await waitBeforeCheck(delay, request) else { break }
            checks += 1
            if result.call != nil {
                reportProgress(request, attempt: checks, phase: .checking)
                progressPresented = true
            }
            var freshSnapshot: ChatGPTVoiceInputSnapshot?
            if checks == 1 || microphoneOutcome == nil || !speakerDone {
                freshSnapshot = await transport.captureBoundarySnapshot(
                    readMicrophone: checks == 1 || microphoneOutcome == nil)
                guard isActive(request) else { break }
            }

            if checks == 1, speakerDone, let call = freshSnapshot?.call {
                await speaker?.checkUnownedState(for: call)
                guard isActive(request) else { break }
            }
            if !speakerDone, let speaker, let speakerCall {
                let active = freshSnapshot?.call
                if let active, active != speakerCall {
                    await speaker.relinquishResolution(for: speakerCall)
                    speakerDone = true
                } else if active == speakerCall {
                    let step = await speaker.decideResolution(muted: false, call: speakerCall)
                    guard isActive(request) else { break }
                    switch step.decision {
                    case .satisfied:
                        speakerDone = true
                        speakerConfirmed = step.observation?.call == speakerCall && step.observation?.isMuted == false
                        if !speakerPosted, let observation = step.observation { result.speakerPost = .observed(observation) }
                    case .wait:
                        break
                    case .post:
                        guard await waitForShortcutSpacing(request) else { break checking }
                        if let attemptedAt = await speaker.postResolution(muted: false, call: speakerCall,
                            deadline: deadline(request), permit: request.permit) {
                            noteShortcutPosted(speaker: true, request: request, attemptedAt: attemptedAt)
                            speakerPosted = true
                            result.speakerPost = .postedDirectly(call: speakerCall, attemptedAt: attemptedAt)
                        }
                    }
                }
            }

            guard microphoneOutcome == nil, let owned else { continue }
            guard let snapshot = freshSnapshot else { unresolvedMicrophone = .stateUnreadable; continue }
            guard snapshot.applicationPID == owned.call.applicationPID else {
                ownedMicrophoneMute = nil
                microphoneOutcome = .processChanged
                continue
            }
            guard let current = snapshot.call else {
                // An unreadable identity cannot prove that Ethan's call ended or changed.
                if snapshot.hasUncertainCallIdentity {
                    unresolvedMicrophone = .stateUnreadable
                } else {
                    unresolvedMicrophone = snapshot.isInputRunning ? .callChanged : .voiceEnded
                }
                continue
            }
            guard current == owned.call else {
                // A proven replacement call never receives the old call's inverse.
                ownedMicrophoneMute = nil
                microphoneOutcome = .callChanged
                continue
            }
            unresolvedMicrophone = .stateUnreadable
            switch microphoneToggleConfirmation.decide(read: snapshot.microphoneState.map { $0 == .muted },
                                                    target: false, call: owned.call) {
            case .satisfied:
                // A known listening state wins: our restore landed, or Ethan/H Chat
                // already unmuted it. Either way no inverse is sent.
                ownedMicrophoneMute = nil
                microphoneConfirmed = true
                microphoneOutcome = microphonePosted ? .restoredVerified : .userUnmuted
            case .wait:
                break
            case .post:
                guard await waitForShortcutSpacing(request) else { break checking }
                if let attemptedAt = await transport.postMicrophoneToggle(from: snapshot, toward: .listening,
                    using: owned.authority, beforeDeadline: deadline(request), permit: request.permit) {
                    // Ownership stays until a fresh listening read confirms it, so a
                    // newer capture that cancels this loop can still settle the post.
                    microphoneToggleConfirmation.recordPost(muted: false, call: owned.call)
                    noteShortcutPosted(speaker: false, request: request, attemptedAt: attemptedAt)
                    microphoneAttemptedAt = attemptedAt
                    microphonePosted = true
                } else {
                    microphoneRefused = true
                }
            }
        }
        let superseded = isSuperseded(request)
        if microphoneOutcome == nil {
            if superseded {
                // The newer local or paired capture inherits the outstanding mute.
                microphoneOutcome = .heldByOtherCapture
            } else {
                // This request's ceiling ends restoration; no later capture replays it.
                ownedMicrophoneMute = nil
                if microphonePosted { microphoneOutcome = .restoredUnverified }
                else if let owned, microphoneToggleConfirmation.hasPendingToggle(for: owned.call) {
                    microphoneOutcome = .previousToggleUnconfirmed
                } else {
                    microphoneOutcome = microphoneRefused ? .shortcutFailed : unresolvedMicrophone
                }
            }
        }
        if !speakerDone, !superseded, let speakerCall { await speaker?.relinquishResolution(for: speakerCall) }
        result.restoration = microphoneOutcome ?? .stateUnreadable
        if speakerCall != nil { result.speakerConfirmed = speakerConfirmed }
        if progressPresented {
            reportProgress(request, attempt: checks, phase: superseded ? .dismissed
                : (microphoneConfirmed && speakerConfirmed ? .confirmed : .unconfirmed))
        }
        logger.notice("Voice Stop resolution checks=\(checks, privacy: .public) mic=\(result.restoration.rawValue, privacy: .public) speakerConfirmed=\(speakerConfirmed, privacy: .public) superseded=\(superseded, privacy: .public)")
        return result
    }

    /// Consumes this lease's early hardware times exactly once, whatever the outcome.
    private func completeLocalStart(_ lease: ChatGPTVoiceCaptureMuteLease, _ result: ResolutionResult) async {
        guard let pending = pendingLifecycle.removeValue(forKey: lease.id),
              events != nil, let call = result.call else { return }
        captureEvents[lease.id] = CodexVoiceCaptureContext(call: call,
            microphoneResult: result.suppression, microphoneAttemptedAt: microphoneAttemptedAt,
            checkedAt: Date(), speakerPost: result.speakerPost)
        if let stop = pending.stop { await captureStopped(lease, at: stop.at, reason: stop.reason) }
        if let startedAt = pending.startedAt { await captureStarted(lease, at: startedAt) }
    }

    private func deadline(_ request: ResolutionRequest) -> TimeInterval {
        request.requestedAt + request.policy.deadline
    }

    private func reportProgress(_ request: ResolutionRequest, attempt: Int,
                                phase: ChatGPTVoiceControlProgressUpdate.Phase) {
        guard let operationID = request.progressOperationID else { return }
        progress(.init(operationID: operationID, attempt: attempt,
                       muting: request.muted, phase: phase))
    }

    private func isSuperseded(_ request: ResolutionRequest) -> Bool {
        !request.permit.isValid || Task.isCancelled
    }

    private func isActive(_ request: ResolutionRequest) -> Bool {
        !isSuperseded(request) && shortcutUptime() < deadline(request)
    }

    private func waitBeforeCheck(_ delay: TimeInterval, _ request: ResolutionRequest) async -> Bool {
        guard isActive(request) else { return false }
        if delay > 0 {
            // A check that would begin after the ceiling is not started.
            guard shortcutUptime() + delay < deadline(request) else { return false }
            do { try await waitForShortcutGap(delay) } catch { return false }
        }
        return isActive(request)
    }

    private func waitForShortcutSpacing(_ request: ResolutionRequest) async -> Bool {
        if let last = lastShortcutPostUptime {
            let remaining = ChatGPTVoiceStateResolutionPolicy.shortcutSpacing - (shortcutUptime() - last)
            if remaining > 0.000_001 {
                do { try await waitForShortcutGap(remaining) } catch { return false }
            }
        }
        return isActive(request)
    }

    private func noteShortcutPosted(speaker: Bool, request: ResolutionRequest? = nil, attemptedAt: Date? = nil) {
        let now = shortcutUptime()
        lastShortcutPostUptime = now
        if speaker { lastSpeakerShortcutUptime = now }
        if let operation = request?.progressOperationID, let attemptedAt {
            let channel = speaker ? "speaker" : "microphone"
            logger.notice("Voice capture posted operation=\(operation, privacy: .public) channel=\(channel, privacy: .public) dispatchUnixTime=\(attemptedAt.timeIntervalSince1970, privacy: .public) receiptUptime=\(now, privacy: .public)")
        }
    }

    private var pairedSuppressionIsPending: Bool {
        !appliedPairedOwners.isEmpty || !pairedLedger.activeOwners.isEmpty
    }

    private func beginPairedCapture(
        _ owner: PairedVoiceMuteOwner,
        replacing replaced: PairedVoiceMuteOwner?
    ) async -> ChatGPTVoiceSuppressionOutcome {
        // A newer capture from the same source replaces its older session in one step, so the
        // owner set never passes through empty and no restore/re-mute pair is issued.
        if let replaced {
            appliedPairedOwners.remove(replaced)
        }
        appliedPairedOwners.insert(owner)
        return await suppressChatGPTVoiceIfNeeded(using: .deviceConfiguredBinding, intent: .paired(owner))
    }

    private func endPairedCapture(
        _ owner: PairedVoiceMuteOwner
    ) async -> ChatGPTVoiceRestorationOutcome {
        guard appliedPairedOwners.remove(owner) != nil else { return .notOwned }
        guard appliedLease == nil, appliedPairedOwners.isEmpty else {
            logger.notice("A paired Mac's capture ended while another capture still needs ChatGPT Voice suppression")
            return .heldByOtherCapture
        }
        return await restoreChatGPTVoiceIfOwned()
    }

    private func suppressChatGPTVoiceIfNeeded(
        using authority: ChatGPTVoiceShortcutAuthority,
        intent: SuppressionIntent
    ) async -> ChatGPTVoiceSuppressionOutcome {
        let before = await transport.snapshot()
        return await suppressChatGPTVoiceIfNeeded(using: authority, before: before, intent: intent)
    }

    private func suppressChatGPTVoiceIfNeeded(
        using authority: ChatGPTVoiceShortcutAuthority,
        before: ChatGPTVoiceInputSnapshot?,
        intent: SuppressionIntent
    ) async -> ChatGPTVoiceSuppressionOutcome {
        microphoneAttemptedAt = nil
        guard suppressionIsStillWanted(intent), !Task.isCancelled else { return .captureSuperseded }
        guard let before else {
            logger.debug("Capture began without one resolvable ChatGPT application; listener suppression is a no-op")
            return .noChatGPT
        }
        guard before.isInputRunning, let call = before.call else {
            logger.notice("No uniquely identified active ChatGPT Voice call; microphone shortcut skipped pid=\(before.applicationPID, privacy: .public)")
            return .noActiveVoice
        }
        if ownedMicrophoneMute?.call == call { return .alreadyOwned }
        ownedMicrophoneMute = nil
        guard before.microphoneState != .muted else {
            // A readable muted control belongs to the user; never invert it at recording start.
            logger.debug("Capture began while ChatGPT Voice was already muted; microphone toggle was not posted pid=\(before.applicationPID, privacy: .public)")
            return .alreadyMuted
        }
        guard before.microphoneState == .listening else {
            logger.notice("Voice microphone state unreadable; no recording-owned toggle posted")
            return .stateUnreadable
        }
        guard await allowMicrophoneAfterSpeaker(toward: .muted),
              suppressionIsStillWanted(intent) else {
            logger.notice("Microphone shortcut skipped: capture changed while waiting for the speaker shortcut gap")
            return .captureSuperseded
        }
        guard let attemptedAt = await transport.postMicrophoneToggle(from: before, toward: .muted, using: authority) else {
            logger.notice("ChatGPT Voice microphone mute was not posted pid=\(before.applicationPID, privacy: .public)")
            return .shortcutFailed
        }
        microphoneAttemptedAt = attemptedAt
        noteShortcutPosted(speaker: false)
        let postState: ChatGPTVoiceMicrophoneState?
        if before.microphoneState == .listening {
            postState = await transport.microphoneStateAfterToggle(for: call)
        } else {
            postState = nil
        }
        // Codex may repaint late. A listening readback is not proof the post
        // failed; remember the attempt, then require a fresh muted state at Stop.
        // No readback can justify another toggle. Found and fixed by GPT-6.1 Sol.

        // This lease owns an attempt from a readable listening state. Stop must
        // observe the same call muted before pairing it; unknown never restores.
        ownedMicrophoneMute = (call, authority)
        if postState == .muted {
            logger.notice("VoiceInk++ verified and owns ChatGPT Voice microphone suppression pid=\(before.applicationPID, privacy: .public)")
            return .mutedVerified
        } else {
            logger.notice("VoiceInk++ owns one paired ChatGPT Voice microphone shortcut lease without readable post-state pid=\(before.applicationPID, privacy: .public)")
            return .mutedUnverified
        }
    }

    private func restoreChatGPTVoiceIfOwned() async -> ChatGPTVoiceRestorationOutcome {
        guard ownedMicrophoneMute != nil else { return .notOwned }
        let current = await transport.snapshot()
        return await restoreChatGPTVoiceIfOwned(current: current)
    }

    private func restoreChatGPTVoiceIfOwned(
        current: ChatGPTVoiceInputSnapshot?
    ) async -> ChatGPTVoiceRestorationOutcome {
        microphoneAttemptedAt = nil
        guard let owned = ownedMicrophoneMute else { return .notOwned }
        guard !suppressionIsPending else { return .heldByOtherCapture }
        let ownedPID = owned.call.applicationPID
        guard let current,
              current.applicationPID == ownedPID else {
            ownedMicrophoneMute = nil
            logger.notice("ChatGPT process changed or exited; stale microphone-suppression ownership was discarded pid=\(ownedPID, privacy: .public)")
            return .processChanged
        }
        guard current.isInputRunning else {
            ownedMicrophoneMute = nil
            logger.notice("ChatGPT input stream ended; microphone restoration skipped pid=\(ownedPID, privacy: .public)")
            return .voiceEnded
        }
        guard current.call == owned.call else {
            ownedMicrophoneMute = nil
            logger.notice("ChatGPT Voice call changed or could not be identified; microphone restoration skipped pid=\(ownedPID, privacy: .public)")
            return .callChanged
        }
        switch current.microphoneState {
        case .listening:
            ownedMicrophoneMute = nil
            logger.notice("ChatGPT Voice microphone was visibly unmuted; restoration ownership was relinquished pid=\(ownedPID, privacy: .public)")
            return .userUnmuted
        case .muted:
            break
        case nil:
            ownedMicrophoneMute = nil
            logger.notice("Voice microphone restoration skipped: current state unreadable; ownership ended without an inverse")
            return .stateUnreadable
        }
        guard await allowMicrophoneAfterSpeaker(toward: .listening) else { return .shortcutFailed }
        // A new local or paired capture can arrive during the gap. Transfer the
        // existing microphone ownership instead of unmuting beneath that capture.
        // Found and fixed by GPT-6.1 Sol.
        guard !suppressionIsPending else { return .heldByOtherCapture }
        // A refused post must not leave ownership for a later recording to inherit.
        ownedMicrophoneMute = nil
        // Not the authority of whichever owner finished last: on a Mac without the local binding,
        // a local capture that joined a paired mute must still be able to undo that mute.
        guard let attemptedAt = await transport.postMicrophoneToggle(from: current, toward: .listening, using: owned.authority) else {
            logger.notice("ChatGPT Voice microphone restore was not posted pid=\(ownedPID, privacy: .public)")
            return .shortcutFailed
        }

        microphoneAttemptedAt = attemptedAt
        noteShortcutPosted(speaker: false)
        let restored: Bool
        if current.microphoneState == .muted {
            restored = await transport.microphoneStateAfterToggle(for: owned.call) == .listening
        } else {
            restored = false
        }
        if restored {
            logger.notice("VoiceInk++ verified ChatGPT Voice microphone restoration pid=\(ownedPID, privacy: .public)")
            return .restoredVerified
        } else {
            // The Voice session may have ended while muted. One targeted toggle was already sent;
            // never retry an unverified toggle because a late first action could invert the state.
            logger.notice("Owned ChatGPT Voice restoration was not observable; ownership ended without retry pid=\(ownedPID, privacy: .public)")
            return .restoredUnverified
        }
    }

    private enum SuppressionIntent {
        case local(ChatGPTVoiceCaptureMuteLease)
        case paired(PairedVoiceMuteOwner)
    }

    private func suppressionIsStillWanted(_ intent: SuppressionIntent) -> Bool {
        switch intent {
        case .local(let lease): return requestedLease == lease && appliedLease == lease
        case .paired(let owner):
            return appliedPairedOwners.contains(owner) && pairedLedger.activeOwners.contains(owner)
        }
    }

    private var suppressionIsPending: Bool {
        requestedLease != nil || appliedLease != nil || !appliedPairedOwners.isEmpty || !pairedLedger.activeOwners.isEmpty
    }

    private func recordSpeakerShortcut(_ post: ChatGPTVoiceSpeakerPost?) {
        if case .postedDirectly? = post { noteShortcutPosted(speaker: true) }
    }

    /// Ethan requested 300ms between commands, not inside a chord's down/up pair.
    /// The serialized transition shares this clock with pending paired owners. — GPT-6.1 Sol
    private func allowMicrophoneAfterSpeaker(toward target: ChatGPTVoiceMicrophoneState) async -> Bool {
        guard !Task.isCancelled else { return false }
        if let posted = lastSpeakerShortcutUptime {
            let remaining = max(0, 0.3 - (shortcutUptime() - posted))
            if remaining > 0 {
                let started = shortcutUptime()
                do { try await waitForShortcutGap(remaining) }
                catch {
                    logger.notice("Voice shortcut gap cancelled; no second command posted")
                    return false
                }
                logger.notice("Voice shortcut gap target=\(String(describing: target), privacy: .public) requestedMs=\(remaining * 1000, privacy: .public) waitedMs=\((self.shortcutUptime() - started) * 1000, privacy: .public)")
            }
        }
        return !Task.isCancelled
    }
}

final class SystemChatGPTVoiceMuteTransport: ChatGPTVoiceMuteTransport, ChatGPTVoiceSpeakerTransport, @unchecked Sendable {
    static let applicationPath = "/Applications/ChatGPT.app"
    // Ethan's unqualified "mute" means microphone input; "mute speaker" means
    // Voice output. Both commands use the same shortcut sender, never AXPress.
    static let shortcutCommand = "realtimeVoice.toggleMicrophoneMute"
    static let shortcutAccelerator = "Command+Control+Option+Shift+F20"
    static let speakerShortcutCommand = "realtimeVoice.toggleOutputMute"
    private static let shortcutPostLock = NSLock()
    private static let controlReadLogger = Logger(
        subsystem: "com.ethansk.VoiceInkPlusPlus", category: "ChatGPTVoiceControlReader"
    )

    private let logger = Logger(
        subsystem: "com.ethansk.VoiceInkPlusPlus",
        category: "ChatGPTVoiceMuteTransport"
    )

    func snapshot() async -> ChatGPTVoiceInputSnapshot? {
        await Task.detached(priority: .utility) {
            Self.readSnapshot()
        }.value
    }

    func captureBoundarySnapshot(readMicrophone: Bool) async -> ChatGPTVoiceInputSnapshot? {
        await Task.detached(priority: .userInitiated) {
            Self.readSnapshot(forCaptureBoundary: true, readMicrophone: readMicrophone)
        }.value
    }

    func postMicrophoneToggle(
        from before: ChatGPTVoiceInputSnapshot,
        toward target: ChatGPTVoiceMicrophoneState,
        using authority: ChatGPTVoiceShortcutAuthority
    ) async -> Date? {
        await postMicrophoneToggle(from: before, toward: target, using: authority, beforeDeadline: .infinity, permit: ChatGPTVoiceResolutionPermit())
    }

    func postMicrophoneToggle(from before: ChatGPTVoiceInputSnapshot, toward target: ChatGPTVoiceMicrophoneState,
                              using authority: ChatGPTVoiceShortcutAuthority, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        // Capture cancellation before hopping off-actor; the parent validates its
        // generation immediately before this call and after each read. — GPT-6.1 Sol
        guard !Task.isCancelled else { return nil }
        return await Task.detached(priority: .userInitiated) { [logger] in
            // Resolved for every post, so a binding edited since the mute is never answered
            // with a chord ChatGPT no longer maps to this command.
            guard let call = before.call, let shortcut = Self.shortcut(for: authority) else {
                logger.error("ChatGPT Voice microphone shortcut is missing or changed; refusing targeted input")
                return nil
            }
            // A manual/H Chat change during the speaker gap takes precedence.
            // Unknown cannot authorize the toggle. — GPT-6.1 Sol
            guard let currentState = Self.microphoneState(applicationPID: call.applicationPID),
                  currentState != target else {
                logger.notice("ChatGPT Voice microphone state unknown or already matches; shortcut skipped")
                return nil
            }
            // Refresh call identity at the event boundary. A new call can reuse
            // the same PID while the earlier Accessibility read is in flight.
            guard let application = Self.expectedApplication(),
                  application.processIdentifier == call.applicationPID,
                  Self.voiceCall(for: application) == call
            else {
                logger.notice("ChatGPT Voice call changed before microphone shortcut dispatch")
                return nil
            }
            guard permit.isValid, ProcessInfo.processInfo.systemUptime < beforeDeadline else { return nil }
            let attemptedAt = Date()
            guard permit.performIfValid({
                ProcessInfo.processInfo.systemUptime < beforeDeadline &&
                Self.postTargetedShortcut(shortcut, applicationPID: call.applicationPID)
            }) else {
                logger.error("Could not post the targeted ChatGPT Voice microphone shortcut pid=\(call.applicationPID, privacy: .public)")
                return nil
            }
            logger.notice("Posted one ChatGPT Voice microphone shortcut toward \(String(describing: target), privacy: .public) pid=\(call.applicationPID, privacy: .public) call=\(call.sessionID.uuidString, privacy: .public)")
            return attemptedAt
        }.value
    }

    func activeSpeakerCall() async -> ChatGPTVoiceCall? {
        await Task.detached(priority: .userInitiated) {
            Self.expectedApplication().flatMap { Self.voiceCall(for: $0) }
        }.value
    }

    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool) async -> Date? {
        await postSpeakerToggle(for: call, fromMuted: fromMuted, beforeDeadline: .infinity, permit: ChatGPTVoiceResolutionPermit())
    }

    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard !Task.isCancelled else { return nil }
        return await Task.detached(priority: .userInitiated) { [logger] () -> Date? in
            // The state-preserving hold supersedes direct blind pairing. Check
            // the expected state and exact call immediately before one shortcut;
            // there is no external atomic setter or acknowledgement. — GPT-6.1 Sol
            guard let shortcut = await Self.configuredSpeakerShortcut(),
                  let application = Self.expectedApplication(),
                  Self.voiceCall(for: application) == call,
                  Self.readVoiceControls(applicationPID: call.applicationPID, channel: .speaker).isMuted == fromMuted,
                  Self.voiceCall(for: application) == call
            else {
                logger.notice("Codex Voice speaker shortcut skipped: binding unavailable or call no longer matches")
                return nil
            }
            guard permit.isValid, ProcessInfo.processInfo.systemUptime < beforeDeadline else { return nil }
            let attemptedAt = Date()
            guard permit.performIfValid({
                ProcessInfo.processInfo.systemUptime < beforeDeadline &&
                Self.postTargetedShortcut(shortcut, applicationPID: call.applicationPID)
            }) else {
                logger.error("Could not post the targeted Codex Voice speaker shortcut pid=\(call.applicationPID, privacy: .public)")
                return nil
            }
            return attemptedAt
        }.value
    }

    /// Reuses the existing bounded reader; observes only this same call and posts nothing. — GPT-6.1 Sol
    func speakerObservation(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceSpeakerObservation? {
        await Task.detached(priority: .utility) { () -> ChatGPTVoiceSpeakerObservation? in
            guard let application = Self.expectedApplication(), application.processIdentifier == call.applicationPID,
                  Self.voiceCall(for: application) == call else { return nil }
            let read = Self.readVoiceControls(applicationPID: call.applicationPID, channel: .speaker)
            let observedAt = Date()
            guard Self.voiceCall(for: application) == call, let muted = read.isMuted else { return nil }
            return ChatGPTVoiceSpeakerObservation(call: call, isMuted: muted, observedAt: observedAt)
        }.value
    }

    private static func configuredSpeakerShortcut() async -> ChatGPTVoiceShortcut? {
        guard case .resolved(let configured) = speakerShortcutResolution() else { return nil }
        let shortcut = await MainActor.run {
            configured.resolvingCharacterKey(using: ChatGPTVoiceShortcut.currentLayoutCharacters())
        }
        guard shortcut.matchesLayout(producedCharacters: producedCharacters(for: shortcut)) else { return nil }
        return shortcut
    }

    static func speakerShortcutResolution() -> ChatGPTVoiceShortcutResolution {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/keybindings.json")
        return ChatGPTVoiceShortcut.resolve(
            keybindings: try? Data(contentsOf: url), command: speakerShortcutCommand
        )
    }

    private static func voiceCall(for application: NSRunningApplication) -> ChatGPTVoiceCall? {
        resolveVoiceCall(for: application).call
    }

    private static func resolveVoiceCall(for application: NSRunningApplication)
        -> (call: ChatGPTVoiceCall?, hasUncertainCallIdentity: Bool) {
        guard !application.isTerminated, let launchedAt = application.launchDate
        else { return (nil, true) }

        switch ChatGPTVoiceSessionBoundaryReader.activeCall(since: launchedAt) {
        case let .active(identity):
            let call = ChatGPTVoiceCall(applicationPID: application.processIdentifier, sessionID: identity.sessionID,
                                       threadID: UUID(uuidString: identity.threadID))
            return (call, false)
        case .none:
            return (nil, false)
        case .unknown:
            return (nil, true)
        }
    }

    private static func postTargetedShortcut(
        _ shortcut: ChatGPTVoiceShortcut,
        applicationPID: pid_t
    ) -> Bool {
        guard isExpectedChatGPTApplicationPID(applicationPID),
              AXIsProcessTrusted(),
              let source = CGEventSource(stateID: .privateState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: shortcut.virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: shortcut.virtualKey, keyDown: false)
        else { return false }

        // A recording may need both channels. Keep each down/up pair together
        // even when their read-only preflights finish at the same time.
        shortcutPostLock.lock()
        defer { shortcutPostLock.unlock() }
        keyDown.flags = shortcut.flags
        keyUp.flags = shortcut.flags
        keyDown.timestamp = shortcutEventTimestamp()
        keyDown.postToPid(applicationPID)
        keyUp.timestamp = shortcutEventTimestamp()
        keyUp.postToPid(applicationPID)
        return true
    }

    static func shortcutEventTimestamp() -> CGEventTimestamp {
        // CGEventTimestamp uses nanoseconds since startup. Raw Mach ticks use
        // a CPU-specific scale and made these events appear older on Apple silicon.
        // Match the established timestamp source in SkyLightTargetedMouseEventPost.
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    func microphoneStateAfterToggle(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceMicrophoneState? {
        guard ChatGPTVoiceMicrophoneStateReading.isEnabled() else { return nil }
        // Native shortcut posting has no applied-state acknowledgement, and Codex
        // can repaint late. Do not delay capture or mistake a stale label for it.
        // Stop performs its own fresh same-call check. — GPT-6.1 Sol
        return nil
    }

    static func readSnapshot(forCaptureBoundary: Bool = false, readMicrophone: Bool = true) -> ChatGPTVoiceInputSnapshot? {
        guard let application = expectedApplication() else { return nil }
        let processObjects = coreAudioProcessObjects()
        let inputIsRunning = processObjects.contains { processObject in
            guard let pid = processPID(for: processObject),
                  let executablePath = executablePath(for: pid),
                  belongsToChatGPTApplication(executablePath) else {
                return false
            }
            return uint32Property(
                kAudioProcessPropertyIsRunningInput,
                object: processObject
            ) == 1
        }
        // Bind the AX read to the call observed before it begins. The sender
        // checks this same call again before pressing the shortcut.
        // A recording boundary, local or paired, can still identify Voice
        // while its input is paused. Ordinary input probes still require it to run.
        let identity = inputIsRunning || forCaptureBoundary
            ? resolveVoiceCall(for: application)
            : (call: nil, hasUncertainCallIdentity: false)
        return ChatGPTVoiceInputSnapshot(
            applicationPID: application.processIdentifier,
            isInputRunning: inputIsRunning,
            microphoneState: identity.call != nil && readMicrophone
                ? microphoneState(applicationPID: application.processIdentifier)
                : nil,
            call: identity.call,
            hasUncertainCallIdentity: identity.hasUncertainCallIdentity
        )
    }

    // Shared with the one-time exposure preparation so it cannot introduce a
    // broader app/PID allowlist than the actual Voice shortcut transport.
    static func expectedApplication() -> NSRunningApplication? {
        let matchingApps = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.openai.codex"
        ).filter { app in
            guard !app.isTerminated,
                  let bundleURL = app.bundleURL else { return false }
            return normalizedPath(bundleURL.path) == normalizedPath(applicationPath)
        }
        guard matchingApps.count == 1,
              let application = matchingApps.first,
              isExpectedChatGPTApplicationPID(application.processIdentifier) else {
            return nil
        }
        return application
    }

    /// Reads only the current accessible label of ChatGPT Voice's microphone button. The previous
    /// listener experiment failed because `AXPress` could report success without changing state and
    /// its pointer fallback stole Ethan's mouse. This bounded traversal performs no AX action or
    /// attribute write; it exists solely to make the proven keyboard-command lease reversible.
    static func microphoneState(applicationPID: pid_t) -> ChatGPTVoiceMicrophoneState? {
        guard ChatGPTVoiceMicrophoneStateReading.isEnabled() else { return nil }
        return readVoiceControls(applicationPID: applicationPID, channel: .microphone)
            .isMuted.map { $0 ? .muted : .listening }
    }

    private static func readVoiceControls(
        applicationPID: pid_t, channel: ChatGPTVoiceControlChannel
    ) -> ChatGPTVoiceControlRead {
        guard AXIsProcessTrusted(),
              isExpectedChatGPTApplicationPID(applicationPID) else {
            return .init()
        }
        // Keep the existing 120ms work budget. Timeouts also apply to each IPC
        // read, so a slow child cannot strand this background preflight. This
        // requests no enhanced UI mode, activation, focus change or input.
        // The separately approved one-time exposure request runs at app launch
        // or activation, never inside this capture/restore read.
        let started = ContinuousClock.now
        let deadline = started.advanced(by: .milliseconds(120))
        var prepareRefused = false
        func milliseconds(since start: ContinuousClock.Instant) -> Int {
            let elapsed = start.duration(to: .now).components
            return Int(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
        }
        func hasTime() -> Bool { ContinuousClock.now < deadline }
        func prepare(_ element: AXUIElement, cap: Double = 0.04) -> Bool {
            let remaining = ContinuousClock.now.duration(to: deadline).components
            let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
            guard seconds > 0 else { prepareRefused = true; return false }
            AXUIElementSetMessagingTimeout(element, Float(min(cap, seconds)))
            return true
        }
        let application = AXUIElementCreateApplication(applicationPID)
        guard prepare(application) else { return .init(truncated: true) }
        let windowReadStarted = ContinuousClock.now
        var windowValue: CFTypeRef?
        let windowStatus = AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &windowValue)
        let windows = windowStatus == .success ? windowValue as? [AXUIElement] : nil
        let windowReadMilliseconds = milliseconds(since: windowReadStarted)
        var rootRoles: [ChatGPTVoiceAXNode: String] = [:]
        let windowRoots: [AXUIElement]
        if windowStatus == .cannotComplete {
            // A timed-out AXWindows read is unknown. Traversing that same
            // unresponsive app root burned this recording's restore window.
            windowRoots = []
        } else {
            windowRoots = windows.flatMap { $0.isEmpty ? nil : $0 } ?? [application]
        }
        let roots = ChatGPTVoiceControlReader.prioritizingDialogs(
            windowRoots.map(ChatGPTVoiceAXNode.init),
            subrole: { node in
                guard prepare(node.element) else { return nil }
                var raw: CFArray?
                let status = AXUIElementCopyMultipleAttributeValues(node.element,
                    [kAXRoleAttribute, kAXSubroleAttribute] as CFArray,
                    AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
                guard status == .success, let values = raw as? [Any], values.count == 2 else { return nil }
                if let role = values[0] as? String { rootRoles[node] = role }
                return values[1] as? String
            })
        var result = ChatGPTVoiceControlReader.read(
            roots: roots,
            channel: channel,
            role: { node in
                if let role = rootRoles[node] { return role }
                return prepare(node.element) ? stringAttribute(kAXRoleAttribute, from: node.element) : nil
            },
            buttonAttributes: { node in
                guard prepare(node.element) else { return nil }
                var value: CFArray?
                let status = AXUIElementCopyMultipleAttributeValues(node.element,
                    ChatGPTVoiceButtonAttributes.names as CFArray,
                    AXCopyMultipleAttributeOptions(rawValue: 0), &value)
                // Same native batching pattern as FocusLockService. Keep the
                // 120ms deadline and fresh per-call checks; do not extend the
                // window, retain stale state or retry a refused speaker toggle.
                return ChatGPTVoiceButtonAttributes.decode(
                    status == .success ? value as? [Any] : nil,
                    fallback: {
                        guard prepare(node.element) else { return nil }
                        let role = stringAttribute(kAXRoleAttribute, from: node.element)
                        guard ChatGPTVoiceControlReader.isSupportedControlRole(role),
                              prepare(node.element) else { return nil }
                        let enabled = boolAttribute(kAXEnabledAttribute, from: node.element)
                        var labels: [String] = []
                        for attribute in ChatGPTVoiceButtonAttributes.names.dropFirst(2) {
                            guard prepare(node.element) else { return nil }
                            if let label = stringAttribute(attribute, from: node.element) { labels.append(label) }
                        }
                        return .init(role: role, enabled: enabled, labels: labels)
                    })
            },
            children: { node in
                guard prepare(node.element) else { return [] }
                let names = ["AXChildrenInNavigationOrder", kAXVisibleChildrenAttribute, kAXChildrenAttribute]
                var raw: CFArray?
                let status = AXUIElementCopyMultipleAttributeValues(node.element,
                    names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
                let groups: [[AXUIElement]]
                if status == .success, let values = raw as? [Any], values.count == names.count {
                    // One structural snapshot replaces three sequential IPCs.
                    // Per-attribute AX errors stay unknown; only a malformed or
                    // failed whole batch uses the original bounded accessors.
                    groups = values.map { $0 as? [AXUIElement] ?? [] }
                } else {
                    var fallback: [[AXUIElement]] = []
                    for name in names {
                        guard prepare(node.element) else { break }
                        fallback.append(elementArrayAttribute(name, from: node.element))
                    }
                    groups = fallback
                }
                var seen = Set<ChatGPTVoiceAXNode>()
                var merged: [ChatGPTVoiceAXNode] = []
                for group in groups {
                    for child in group.map(ChatGPTVoiceAXNode.init)
                        where seen.insert(child).inserted { merged.append(child) }
                }
                return merged
            },
            buttonSearch: { node in
                guard prepare(node.element, cap: 0.12) else { return nil }
                let limit = 1000
                let predicate: [String: Any] = ["AXSearchKey": "AXButtonSearchKey", "AXResultsLimit": limit,
                    "AXDirection": "AXDirectionNext", "AXVisibleOnly": false]
                var value: CFTypeRef?
                let status = AXUIElementCopyParameterizedAttributeValue(node.element,
                    "AXUIElementsForSearchPredicate" as CFString, predicate as CFDictionary, &value)
                guard status == .success, let buttons = value as? [AXUIElement] else { return nil }
                return .init(buttons: buttons.map(ChatGPTVoiceAXNode.init), complete: buttons.count < limit)
            },
            canContinue: hasTime
        )
        // A readable control passed the reader's final deadline check. Crossing
        // the clock boundary while preparing telemetry cannot turn that success
        // into a claimed truncated read.
        let expired = result.isMuted == nil && (prepareRefused || !hasTime())
        result.truncated = result.truncated || expired || windowStatus == .cannotComplete
        let channelName: String
        switch channel { case .microphone: channelName = "microphone"; case .speaker: channelName = "speaker" }
        // Counts, statuses and timings distinguish AXWindows failure from a
        // truncated walk. Never log window titles, controls or chat contents.
        controlReadLogger.notice("Voice control timing: channel=\(channelName, privacy: .public) elapsedMs=\(milliseconds(since: started), privacy: .public) windowReadMs=\(windowReadMilliseconds, privacy: .public) windowStatus=\(windowStatus.rawValue, privacy: .public) windows=\(windows?.count ?? 0, privacy: .public) windowsReadable=\(windows != nil, privacy: .public) nodes=\(result.visitedCount, privacy: .public) nativeSearches=\(result.nativeSearchCount, privacy: .public) deadlineExpired=\(expired, privacy: .public) truncated=\(result.truncated, privacy: .public)")
        return result
    }

    static func speakerMuteState(accessibilityLabel: String) -> Bool? {
        switch accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        // Codex's main chat calls output "speakers"; its floating Voice panel
        // calls the same channel "voice chat". Never match Start/Stop/Toggle here.
        case "mute speakers", "mute voice chat": return false
        case "unmute speakers", "unmute voice chat": return true
        default: return nil
        }
    }

    static func microphoneState(
        accessibilityLabel: String
    ) -> ChatGPTVoiceMicrophoneState? {
        let normalized = accessibilityLabel
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "mute microphone", "turn off microphone":
            return .listening
        case "unmute microphone", "turn on microphone":
            return .muted
        default:
            return nil
        }
    }

    private static func elementArrayAttribute(
        _ attribute: String,
        from element: AXUIElement
    ) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success,
        let elements = value as? [AXUIElement] else {
            return []
        }
        return elements
    }

    private static func stringAttribute(
        _ attribute: String,
        from element: AXUIElement
    ) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success else {
            return nil
        }
        return value as? String
    }

    private static func boolAttribute(
        _ attribute: String,
        from element: AXUIElement
    ) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success,
        let number = value as? NSNumber else {
            return nil
        }
        return number.boolValue
    }

    static func belongsToChatGPTApplication(_ executablePath: String) -> Bool {
        let normalizedExecutable = normalizedPath(executablePath)
        let normalizedApplication = normalizedPath(applicationPath)
        return normalizedExecutable == normalizedApplication
            || normalizedExecutable.hasPrefix(normalizedApplication + "/Contents/")
    }

    static func hasExpectedShortcutBinding(
        at url: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/keybindings.json")
    ) -> Bool {
        struct Binding: Decodable {
            let command: String
            let key: String?
        }

        guard let data = try? Data(contentsOf: url),
              let bindings = try? JSONDecoder().decode([Binding].self, from: data) else {
            return false
        }
        return bindings.contains {
            $0.command == shortcutCommand && $0.key == shortcutAccelerator
        }
    }

    /// The chord this Mac's own configuration binds to the real microphone command, for paired
    /// requests and the readiness probe. It reads configuration and builds an unposted event;
    /// it never writes `keybindings.json`, because that file is the user's choice to keep.
    static func deviceShortcutResolution(
        at url: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/keybindings.json")
    ) -> ChatGPTVoiceShortcutResolution {
        let resolution = ChatGPTVoiceShortcut.resolve(
            keybindings: try? Data(contentsOf: url),
            command: shortcutCommand
        )
        guard case .resolved(let shortcut) = resolution,
              !shortcut.matchesLayout(producedCharacters: producedCharacters(for: shortcut)) else {
            return resolution
        }
        return .unsupported
    }

    private static func shortcut(
        for authority: ChatGPTVoiceShortcutAuthority
    ) -> ChatGPTVoiceShortcut? {
        switch authority {
        case .acceptedLocalBinding:
            return hasExpectedShortcutBinding() ? .acceptedLocal : nil
        case .deviceConfiguredBinding:
            guard case .resolved(let shortcut) = deviceShortcutResolution() else { return nil }
            return shortcut
        }
    }

    /// What the current layout types on this chord's key. Reading a never-posted event avoids
    /// the Text Input Source APIs, which are not safe away from the main thread.
    private static func producedCharacters(for shortcut: ChatGPTVoiceShortcut) -> String? {
        guard shortcut.layoutCharacter != nil,
              let source = CGEventSource(stateID: .privateState),
              let probe = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: shortcut.virtualKey,
                  keyDown: true
              ) else {
            return nil
        }
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        probe.keyboardGetUnicodeString(
            maxStringLength: units.count,
            actualStringLength: &length,
            unicodeString: &units
        )
        return length > 0 ? String(utf16CodeUnits: units, count: length) : nil
    }

    private static func isExpectedChatGPTApplicationPID(_ pid: pid_t) -> Bool {
        guard let path = executablePath(for: pid) else { return false }
        return normalizedPath(path) == normalizedPath(
            applicationPath + "/Contents/MacOS/ChatGPT"
        )
    }

    private static func coreAudioProcessObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        ) == noErr,
        size > 0 else {
            return []
        }

        var processObjects = Array(
            repeating: AudioObjectID(kAudioObjectUnknown),
            count: Int(size) / MemoryLayout<AudioObjectID>.size
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &processObjects
        ) == noErr else {
            return []
        }
        return processObjects
    }

    private static func processPID(for processObject: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(
            processObject,
            &address,
            0,
            nil,
            &size,
            &pid
        ) == noErr,
        pid > 0 else {
            return nil
        }
        return pid
    }

    private static func uint32Property(
        _ selector: AudioObjectPropertySelector,
        object: AudioObjectID
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(
            object,
            &address,
            0,
            nil,
            &size,
            &value
        ) == noErr else {
            return nil
        }
        return value
    }

    private static func executablePath(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4_096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func normalizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardized.path
    }
}
