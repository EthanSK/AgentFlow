// Owns this Mac's Voice speaker change made for local or paired Agent Flow capture.
import Foundation
import SQLite3
import os

struct ChatGPTVoiceCall: Equatable, Sendable, Codable {
    let applicationPID: pid_t
    let sessionID: UUID
    var threadID: UUID? = nil
}

struct ChatGPTVoiceSpeakerObservation: Equatable, Sendable, Codable {
    let call: ChatGPTVoiceCall
    let isMuted: Bool
    let observedAt: Date
}

// Cancellation must reach the final off-actor AX-to-shortcut boundary, not
// merely the next loop iteration. A newer capture invalidates this permit before
// it can queue its own work. — GPT-6.1 Sol
final class ChatGPTVoiceResolutionPermit: @unchecked Sendable {
    private let lock = NSLock()
    private var valid = true
    func invalidate() { lock.lock(); valid = false; lock.unlock() }
    var isValid: Bool { lock.lock(); defer { lock.unlock() }; return valid }
    func performIfValid(_ action: () -> Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return valid && action()
    }
}

// Ethan (2026-11-28): "keep trying until it reaches the state which it expects ... ten
// times exponential back off". Checks start immediately, then back off from tens of
// milliseconds; recovery never delays capture startup or delivery.
// Each value is the pause before that check, measured from the end of the previous
// check, so a slow 120ms AX read cannot collapse the backoff into a burst.
// Both channels use these checks to confirm one outstanding toggle. — Claude Opus 5.5
// Ethan (2026-12-08) asked local Start/Stop to keep trying longer: retain those fast
// checks, then allow another ten one-second checks within 15s. — GPT-6.1 Sol
struct ChatGPTVoiceStateResolutionPolicy: Sendable {
    let checkDelays: [TimeInterval]
    /// Absolute ceiling from the request (Start or Stop), including queueing.
    let deadline: TimeInterval
    // Existing peers have a seven-second socket / ten-second process budget.
    // Their bounded five-second resolution must not inherit the local extension.
    static let pairedCapture = Self(
        checkDelays: [0, 0.02, 0.04, 0.08, 0.16, 0.32, 0.64, 1, 1, 1], deadline: 5)
    static let localCapture = Self(
        checkDelays: pairedCapture.checkDelays + Array(repeating: 1, count: 10), deadline: 15)
    /// Ethan's existing 300ms spacing between any two Voice shortcut commands.
    static let shortcutSpacing: TimeInterval = 0.3
}

enum ChatGPTVoiceResolutionDecision: Equatable, Sendable {
    case satisfied
    case wait
    case post
}

/// Each channel has at most one unconfirmed toggle for the exact active call.
/// A contradictory label can outlive the retry deadline even after the audio
/// changed. Keep the command outstanding across Start/Stop and paired handoffs
/// until a matching state is observed or that call is replaced.
/// Found and fixed by GPT-6.2 Sol.
struct ChatGPTVoiceToggleConfirmation: Sendable {
    private var pending: (call: ChatGPTVoiceCall, targetMuted: Bool)?

    func hasPendingToggle(for call: ChatGPTVoiceCall) -> Bool {
        pending?.call == call
    }

    mutating func decide(read: Bool?, target: Bool, call: ChatGPTVoiceCall) -> ChatGPTVoiceResolutionDecision {
        if let pending, pending.call != call { self.pending = nil }
        guard let read else { return .wait }
        if let pending {
            guard read == pending.targetMuted else { return .wait }
            self.pending = nil
        }
        return read == target ? .satisfied : .post
    }

    mutating func recordPost(muted: Bool, call: ChatGPTVoiceCall) {
        pending = (call, muted)
    }
}

enum ChatGPTVoiceSpeakerPost: Equatable, Sendable, Codable {
    case skipped
    case postedDirectly(call: ChatGPTVoiceCall, attemptedAt: Date)
    case observed(ChatGPTVoiceSpeakerObservation)
    case posted(priorStateReadable: Bool, attemptedAt: Date = .now,
                observation: ChatGPTVoiceSpeakerObservation? = nil)
}

protocol ChatGPTVoiceSpeakerTransport: Sendable {
    func activeSpeakerCall() async -> ChatGPTVoiceCall?
    // Must freshly observe fromMuted on this call before posting; nil state skips.
    // A date means the events went out. Nil means no events were dispatched.
    // Neither outcome is a readback from Codex. — GPT-6.1 Sol
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool) async -> Date?
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date?
    func speakerObservation(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceSpeakerObservation?
}

extension ChatGPTVoiceSpeakerTransport {
    func postSpeakerToggle(for call: ChatGPTVoiceCall, fromMuted: Bool, beforeDeadline: TimeInterval, permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard permit.isValid else { return nil }
        return await postSpeakerToggle(for: call, fromMuted: fromMuted)
    }
    func speakerObservation(for call: ChatGPTVoiceCall) async -> ChatGPTVoiceSpeakerObservation? { nil }
}

actor ChatGPTVoiceCaptureSpeaker {
    private let transport: any ChatGPTVoiceSpeakerTransport
    private let automaticControlEnabled: Bool
    private let logger = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "ChatGPTVoiceCaptureSpeaker")
    private var ownedCall: ChatGPTVoiceCall?
    private var toggleConfirmation = ChatGPTVoiceToggleConfirmation()

    nonisolated var automaticControlIsEnabled: Bool { automaticControlEnabled }

    init(transport: any ChatGPTVoiceSpeakerTransport, automaticControlEnabled: Bool = true) {
        self.transport = transport
        self.automaticControlEnabled = automaticControlEnabled
    }

    @discardableResult
    func silenceForCapture() async -> ChatGPTVoiceSpeakerPost {
        // The explicit off composition remains available independently of
        // microphone muting. Do not even inspect Voice speakers while off.
        guard automaticControlEnabled else { return .skipped }
        guard let call = await transport.activeSpeakerCall() else {
            return .skipped
        }
        // A rapid successor inherits the outstanding toggle on the same call.
        if ownedCall == call { return .skipped }
        ownedCall = nil
        // Ethan's 28 November state-preserving hold supersedes blind pairing:
        // an existing H Chat/manual mute and unreadable state both stay untouched.
        // The transport reads state once at dispatch, without a duplicate scan. — GPT-6.1 Sol
        guard let attemptedAt = await transport.postSpeakerToggle(for: call, fromMuted: false)
        else { return .skipped }

        ownedCall = call
        logger.notice("Posted one Codex Voice speaker toggle for capture start")
        return .postedDirectly(call: call, attemptedAt: attemptedAt)
    }

    @discardableResult
    func restoreAfterCapture() async -> ChatGPTVoiceSpeakerPost {
        guard automaticControlEnabled else { return .skipped }
        guard let call = ownedCall else { return .skipped }
        ownedCall = nil
        // A later visible unmute takes precedence. Unknown state cannot justify
        // an inverse; a posted shortcut alone never proves the audible result. — GPT-6.1 Sol
        guard let attemptedAt = await transport.postSpeakerToggle(for: call, fromMuted: true)
        else { return .skipped }

        logger.notice("Posted one Codex Voice speaker toggle for capture end")
        return .postedDirectly(call: call, attemptedAt: attemptedAt)
    }

    // MARK: Background desired-state resolution
    //
    // The coordinator owns the bounded loop, the 300ms spacing, cancellation and
    // deadline. These steps keep speaker ownership separate from the microphone:
    // one fresh same-call read with a pure decision, and one dispatch only after
    // the coordinator has decided a confirmed mismatch warrants it. — Claude Opus 5.5

    /// Stop restores only a speaker change this Mac's capture actually posted.
    func ownedCallForResolution() -> ChatGPTVoiceCall? {
        automaticControlEnabled ? ownedCall : nil
    }

    /// An unowned Stop may read the exact call, but never claims its speaker
    /// state or borrows the retry loop's authority to post an inverse.
    func checkUnownedState(for call: ChatGPTVoiceCall) async {
        guard automaticControlEnabled else { return }
        _ = await transport.speakerObservation(for: call)
    }

    func decideResolution(muted target: Bool, call: ChatGPTVoiceCall, preservingOwnedState: Bool = false) async
        -> (decision: ChatGPTVoiceResolutionDecision, observation: ChatGPTVoiceSpeakerObservation?) {
        guard automaticControlEnabled else { return (.satisfied, nil) }
        // Ownership never follows a replacement call.
        if target, let ownedCall, ownedCall != call { self.ownedCall = nil }
        if !target, ownedCall != call { return (.satisfied, nil) }
        let observed = await transport.speakerObservation(for: call)
        let read = observed?.call == call ? observed?.isMuted : nil
        if target, preservingOwnedState, ownedCall == call {
            // Another capture joining a local hold cannot overwrite a manual
            // unmute of the already-owned speaker. Its final Stop still rechecks.
            return (.satisfied, read == nil ? nil : observed)
        }
        let decision = toggleConfirmation.decide(read: read, target: target, call: call)
        // A readable unmuted speaker at Stop wins: our restore landed or Ethan/H Chat
        // already unmuted it. A pre-muted Start stays unowned and untouched.
        if decision == .satisfied, !target, ownedCall == call { ownedCall = nil }
        return (decision, read == nil ? nil : observed)
    }

    /// Direct configured shortcut, paired only with this recording's own post.
    /// Ethan explicitly removed the AX/readback prerequisite on 10 December 2026.
    func postDirectShortcut(muted: Bool, call: ChatGPTVoiceCall, deadline: TimeInterval,
                            permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard automaticControlEnabled, permit.isValid else { return nil }
        if muted, ownedCall == call { return nil }
        if !muted, ownedCall != call { return nil }
        guard let sentAt = await transport.postSpeakerToggle(for: call, fromMuted: !muted,
            beforeDeadline: deadline, permit: permit) else {
            return nil
        }
        ownedCall = muted ? call : nil
        return sentAt
    }

    func postResolution(muted target: Bool, call: ChatGPTVoiceCall, deadline: TimeInterval,
                        permit: ChatGPTVoiceResolutionPermit) async -> Date? {
        guard automaticControlEnabled, !toggleConfirmation.hasPendingToggle(for: call),
              let attemptedAt = await transport.postSpeakerToggle(
                  for: call, fromMuted: !target, beforeDeadline: deadline, permit: permit)
        else { return nil }
        // Retained even if cancellation arrived during the real dispatch, so the
        // queued Stop or a newer capture settles it instead of leaving a mute behind.
        ownedCall = call
        toggleConfirmation.recordPost(muted: target, call: call)
        logger.notice("Posted one Codex Voice speaker toggle targetMuted=\(target, privacy: .public)")
        return attemptedAt
    }

    /// Ending ownership does not clear an unconfirmed post on that same call.
    func relinquishResolution(for call: ChatGPTVoiceCall) {
        if ownedCall == call { ownedCall = nil }
    }
}

// Saved call boundaries supplement the live Voice controls. Read only IDs and
// lifecycle events, and fail closed if the private desktop schema is absent,
// incomplete or ambiguous. Never treat the process ID alone as a call.
enum ChatGPTVoiceSessionBoundaryReader {
    static func uniqueActiveSession(
        since launchDate: Date,
        databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sqlite/codex.db")
    ) -> UUID? {
        uniqueActiveCall(since: launchDate, databaseURL: databaseURL)?.sessionID
    }

    struct Identity: Equatable, Sendable {
        let sessionID: UUID
        let threadID: String
    }

    // Ethan expects Voice to mute even if it was already running when recording began.
    // An incomplete or ambiguous read is only grounds to recheck, never to toggle.
    // — GPT-6.2 Sol
    enum Lookup: Equatable, Sendable {
        case active(Identity)
        case none
        case unknown
    }

    static func uniqueActiveCall(
        since launchDate: Date,
        databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sqlite/codex.db")
    ) -> Identity? {
        guard case let .active(identity) = activeCall(since: launchDate, databaseURL: databaseURL)
        else { return nil }
        return identity
    }

    static func activeCall(
        since launchDate: Date,
        databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sqlite/codex.db")
    ) -> Lookup {
        var database: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let database
        else {
            if let database { sqlite3_close(database) }
            return .unknown
        }
        defer { sqlite3_close(database) }

        // Wait only for an actual native database lock, never a UI/readback settle.
        // A busy store is uncertain metadata, not evidence that Voice ended.
        sqlite3_busy_timeout(database, 100)

        let query = """
            SELECT json_extract(payload_json, '$.sessionId'),
                   json_extract(payload_json, '$.type'), thread_id
            FROM thread_timeline_ledger
            WHERE host_id = 'local' AND json_valid(payload_json)
              AND json_extract(payload_json, '$.type') IN ('session-started', 'session-ended')
              AND json_extract(payload_json, '$.occurredAtMs') >= ?1
            ORDER BY thread_id, sequence
            LIMIT 2000
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK,
              let statement
        else { return .unknown }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_double(statement, 1, launchDate.timeIntervalSince1970 * 1000) == SQLITE_OK
        else { return .unknown }

        var active: [UUID: String] = [:]
        var count = 0
        while count < 2000 {
            switch sqlite3_step(statement) {
            case SQLITE_DONE:
                if active.isEmpty { return .none }
                guard active.count == 1, let match = active.first else { return .unknown }
                return .active(Identity(sessionID: match.key, threadID: match.value))
            case SQLITE_ROW:
                guard let rawID = sqlite3_column_text(statement, 0),
                      let id = UUID(uuidString: String(cString: rawID)),
                      let rawEvent = sqlite3_column_text(statement, 1),
                      let rawThreadID = sqlite3_column_text(statement, 2)
                else { return .unknown }
                switch String(cString: rawEvent) {
                case "session-started":
                    let threadID = String(cString: rawThreadID)
                    guard active[id] == nil || active[id] == threadID else { return .unknown }
                    active[id] = threadID
                case "session-ended":
                    guard active[id] == nil || active[id] == String(cString: rawThreadID) else { return .unknown }
                    active.removeValue(forKey: id)
                default: return .unknown
                }
                count += 1
            default:
                return .unknown
            }
        }
        return .unknown
    }
}
