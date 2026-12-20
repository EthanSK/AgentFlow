import Foundation
import CoreFoundation

/// The one chosen-harness preference. The wand transports intent, never a second
/// preferred app. Claude Code means the terminal CLI, not Claude Desktop.
enum NewChatRecordingHarness: String, CaseIterable, Sendable {
    case codex
    case claudeCode

    static let preferenceKey = "VIPPNewChatRecordingHarness"

    static func selected(in defaults: UserDefaults = .standard) -> Self? {
        guard let value = defaults.string(forKey: preferenceKey) else { return .codex }
        return Self(rawValue: value) // Unknown explicit choices must not open Codex instead.
    }
}

enum NewChatRecordingCapture: Equatable {
    case idle
    case voice(UUID)
    case unavailable
}

/// “Send Agent Flow [new chat]” chooses a destination for one fresh recording.
/// H Chat never supplies a thread ID, prompt, app path or focus instruction.
enum CodexSendIntent: Sendable { case current, newChat }

struct NewChatRecordingRequest: Equatable {
    let id: UUID
    let sentAt: TimeInterval
    // H Chat's recording command reuses this start reservation without creating a chat or
    // changing the selected harness. Status is read-only; neither form is a toggle. — Codex
    enum Action: String {
        case start, startRecording, stopRecording, recordingStatus
        case sendToCurrentCodexChat, sendToNewCodexChat

        var codexSend: CodexSendIntent? {
            switch self {
            case .sendToCurrentCodexChat: .current
            case .sendToNewCodexChat: .newChat
            default: nil
            }
        }

        var requiresDeadline: Bool {
            switch self {
            case .startRecording, .stopRecording, .sendToCurrentCodexChat, .sendToNewCodexChat: true
            case .start, .recordingStatus: false
            }
        }
    }
    var action: Action = .start
    var expiresAt: TimeInterval? = nil

    static let maximumAge: TimeInterval = 5

    static func decode(object: Any?, userInfo: [AnyHashable: Any]?) -> Self? {
        guard let value = object as? String, value.utf8.count == 36,
              let id = UUID(uuidString: value), let fields = userInfo,
              let version = fields["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(), version == 1,
              let rawAction = fields["action"] as? String, let action = Action(rawValue: rawAction),
              let timestamp = fields["sentAt"] as? NSNumber,
              CFGetTypeID(timestamp) != CFBooleanGetTypeID(),
              timestamp.doubleValue.isFinite else { return nil }
        let keys = action.requiresDeadline ? ["version", "action", "sentAt", "expiresAt"] : ["version", "action", "sentAt"]
        guard Set(fields.keys) == Set(keys.map(AnyHashable.init)) else { return nil }
        var expiresAt: TimeInterval?
        if action.requiresDeadline {
            guard let n = fields["expiresAt"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue.isFinite, n.doubleValue > timestamp.doubleValue,
                  n.doubleValue - timestamp.doubleValue <= Self.maximumAge else { return nil }
            expiresAt = n.doubleValue
        }
        return Self(id: id, sentAt: timestamp.doubleValue, action: action, expiresAt: expiresAt)
    }

    func isFresh(at now: TimeInterval) -> Bool {
        guard now.isFinite, sentAt.isFinite, now - sentAt >= -1, now - sentAt <= Self.maximumAge else { return false }
        if action.requiresDeadline {
            guard let expiresAt, expiresAt.isFinite, expiresAt > sentAt,
                  expiresAt - sentAt <= Self.maximumAge, now < expiresAt else { return false }
        }
        return true
    }
}

struct NewChatRecordingStatus: Equatable {
    enum Phase: String { case creating, ready, failed }
    enum Reason: String {
        case none, stale, locked, busy, invalidHarness, overloaded
        case launcherFailed, timedOut, captureChanged, captureFailed, canceled
    }
    let id: UUID
    let target: NewChatRecordingHarness?
    let phase: Phase
    let reason: Reason
    var action: NewChatRecordingRequest.Action = .start

    // Preserve the old Double Top response exactly. Only the explicitly typed recording-only
    // wire advertises state/capability fields; an orchestration receipt isn't audio proof. — Codex
    func replyFields(providerPID: Int32, recording: Bool, starting: Bool, stopping: Bool = false,
                     paused: Bool = false) -> [String: Any] {
        var fields: [String: Any] = ["version": 1, "phase": phase.rawValue, "reason": reason.rawValue]
        if let target { fields["target"] = target.rawValue }
        if action != .start {
            fields["action"] = action.rawValue
            if action == .recordingStatus || action.codexSend != nil {
                fields["recordingCodexSendProtocol"] = 1
            }
            fields["recordingStartOnlyProtocol"] = 1
            fields["providerPid"] = Int(providerPID)
            fields["recordingStopProtocol"] = 1
            fields["recording"] = !stopping && recording
            fields["starting"] = !stopping && !recording && starting
            fields["stopping"] = stopping
            if action == .recordingStatus { fields["paused"] = paused }
        }
        return fields
    }
}

/// "Double Top" is start-only orchestration, not another recording toggle or
/// delivery route. In particular the first Top may already own live audio. Adopt
/// that same start identity; never stop/restart it to create a chat. Completion
/// still uses Primary/Next's existing policy, including later manual focus changes.
@MainActor
final class NewChatRecordingCoordinator {
    typealias Launch = (UUID, NewChatRecordingHarness, @escaping (Bool) -> Void) -> Void
    typealias Start = (
        _ reservation: UUID?,
        _ isCurrent: @escaping @MainActor () -> Bool,
        _ didReserve: @escaping @MainActor (UUID) -> Void
    ) async -> Bool

    private struct Entry {
        var status: NewChatRecordingStatus
        let acceptedAt: TimeInterval
    }
    private struct Operation {
        let id: UUID
        let target: NewChatRecordingHarness?
        let expiresAt: TimeInterval?
        let sentAt: TimeInterval
        var capture: NewChatRecordingCapture
        var startingCapture = false
    }

    private let selectedHarness: () -> NewChatRecordingHarness?
    private let capture: () -> NewChatRecordingCapture
    private let inputAllowed: () -> Bool
    private let launch: Launch
    private let cancelLaunch: (UUID) -> Void
    private let reserveCodexSend: (CodexSendIntent, TimeInterval) -> UUID?
    private let ownsCodexSend: () -> Bool
    private let reserveIfReady: () -> UUID?
    private let start: Start
    private let stop: (UUID, TimeInterval) -> Bool
    private let hasRequestedStop: () -> Bool
    private let lastStopAt: () -> TimeInterval?
    private var latestStopCommand: TimeInterval?
    private let publish: (NewChatRecordingStatus) -> Void
    private let now: () -> TimeInterval
    private let timeoutNanoseconds: UInt64
    private var entries: [UUID: Entry] = [:]
    private var operation: Operation?
    private var timeoutTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    static let maximumEntries = 128
    static let retention: TimeInterval = 60
    var isCreatingChat: Bool { operation != nil }

    init(
        selectedHarness: @escaping () -> NewChatRecordingHarness?,
        capture: @escaping () -> NewChatRecordingCapture,
        inputAllowed: @escaping () -> Bool,
        launch: @escaping Launch,
        cancelLaunch: @escaping (UUID) -> Void,
        reserveIfReady: @escaping () -> UUID?,
        reserveCodexSend: @escaping (CodexSendIntent, TimeInterval) -> UUID? = { _, _ in nil },
        ownsCodexSend: @escaping () -> Bool = { false },
        start: @escaping Start,
        stop: @escaping (UUID, TimeInterval) -> Bool,
        hasRequestedStop: @escaping () -> Bool,
        lastStopAt: @escaping () -> TimeInterval?,
        publish: @escaping (NewChatRecordingStatus) -> Void,
        now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 },
        timeoutNanoseconds: UInt64 = 10_000_000_000
    ) {
        self.selectedHarness = selectedHarness
        self.capture = capture
        self.inputAllowed = inputAllowed
        self.launch = launch
        self.cancelLaunch = cancelLaunch
        self.reserveIfReady = reserveIfReady
        self.reserveCodexSend = reserveCodexSend
        self.ownsCodexSend = ownsCodexSend
        self.start = start
        self.stop = stop
        self.hasRequestedStop = hasRequestedStop
        self.lastStopAt = lastStopAt
        self.publish = publish
        self.now = now
        self.timeoutNanoseconds = timeoutNanoseconds
    }

    func receive(_ request: NewChatRecordingRequest) {
        // A retry only replays status. Retain tombstones beyond the wire freshness
        // window and never evict a fresh entry to admit an unbounded request flood.
        let time = now()
        entries = entries.filter { time - $0.value.acceptedAt <= Self.retention }
        if let existing = entries[request.id] { publish(existing.status); return }
        guard request.isFresh(at: time) else { reject(request.id, .stale, action: request.action); return }
        if request.action == .recordingStatus {
            publish(.init(id: request.id, target: nil, phase: .ready, reason: .none, action: request.action))
            return // Capability/state read: no reservation, launcher, microphone or dedup eviction.
        }
        guard entries.count < Self.maximumEntries else { reject(request.id, .overloaded, action: request.action); return }
        guard inputAllowed() else { rememberFailure(request.id, .locked, at: time, action: request.action); return }
        if request.action == .stopRecording {
            receiveStop(request, at: time)
            return
        }
        let boundSend = request.action.codexSend != nil
        if request.action == .start && ownsCodexSend() {
            rememberFailure(request.id, .busy, at: time, action: request.action)
            return
        }
        if request.action == .startRecording || boundSend {
            // A delayed Start from the preceding capture must not reopen the mic after Stop.
            if request.sentAt <= max(latestStopCommand ?? -.infinity, lastStopAt() ?? -.infinity) {
                rememberFailure(request.id, .stale, at: time, action: request.action)
                return
            }
            guard !hasRequestedStop() else {
                rememberFailure(request.id, .busy, at: time, action: request.action)
                return
            }
            if boundSend && (capture() != .idle || ownsCodexSend()) {
                rememberFailure(request.id, .busy, at: time, action: request.action)
                return
            }
            if !boundSend, case .voice = capture() {
                acknowledge(request, at: time) // Adopt even while the first Start is presenting.
                return
            }
        }
        guard operation == nil else { rememberFailure(request.id, .busy, at: time, action: request.action); return }
        let target = request.action == .start ? selectedHarness() : nil
        guard request.action != .start || target != nil else {
            rememberFailure(request.id, .invalidHarness, at: time, action: request.action); return
        }
        let state = capture()
        guard state != .unavailable else { rememberFailure(request.id, .busy, at: time, action: request.action); return }

        let status = NewChatRecordingStatus(id: request.id, target: target, phase: .creating, reason: .none, action: request.action)
        entries[request.id] = Entry(status: status, acceptedAt: time)
        operation = Operation(id: request.id, target: target, expiresAt: request.expiresAt, sentAt: request.sentAt, capture: state)
        // Record ownership before either callback: injectable/native launchers may
        // complete synchronously. A second request cannot create a second chat.
        publish(status)
        timeoutTask = Task { [weak self, timeoutNanoseconds] in
            do { try await Task.sleep(nanoseconds: timeoutNanoseconds) }
            catch { return }
            self?.fail(request.id, reason: .timedOut)
        }
        if let target {
            launch(request.id, target) { [weak self] success in
                self?.launcherCompleted(request.id, success: success)
            }
        } else {
            launcherCompleted(request.id, success: true) // Recording only: no chat/focus action.
        }
    }

    private func acknowledge(_ request: NewChatRecordingRequest, at time: TimeInterval) {
        let status = NewChatRecordingStatus(id: request.id, target: nil, phase: .ready,
                                            reason: .none, action: request.action)
        entries[request.id] = Entry(status: status, acceptedAt: time)
        publish(status)
    }

    // Ethan's explicit Stop always finishes the current voice owner, including a
    // mouse/keyboard Start. Never synthesize a toggle or create a chat on idle.
    private func receiveStop(_ request: NewChatRecordingRequest, at time: TimeInterval) {
        switch capture() {
        case .unavailable:
            rememberFailure(request.id, .busy, at: time, action: request.action)
            return
        case .idle:
            if let pending = operation, pending.capture == .idle {
                // Only launch cleanup / a chat ACK can still precede reservation.
                // There is no audio to finish until an owner exists.
                guard request.sentAt >= pending.sentAt else {
                    rememberFailure(request.id, .stale, at: time, action: request.action)
                    return
                }
                fail(pending.id, reason: .canceled)
            }
        case .voice(let id):
            guard stop(id, request.sentAt) else {
                rememberFailure(request.id, .captureChanged, at: time, action: request.action)
                return
            }
        }
        latestStopCommand = max(latestStopCommand ?? -.infinity, request.sentAt)
        acknowledge(request, at: time)
    }

    /// Called after actual capture/session changes and lock/sleep notifications.
    /// No polling, clipboard inspection or foreground-app traversal is involved.
    func captureDidChange() {
        guard let current = operation else { return }
        guard inputAllowed() else { fail(current.id, reason: .locked); return }
        guard capture() == current.capture else { fail(current.id, reason: .captureChanged); return }
    }

    func cancel() {
        if let current = operation { fail(current.id, reason: .canceled) }
    }

    private func launcherCompleted(_ id: UUID, success: Bool) {
        guard let current = operation, current.id == id else { return }
        guard !current.startingCapture else { return }
        guard success else { fail(id, reason: .launcherFailed); return }
        guard current.expiresAt.map({ now() < $0 }) ?? true else { fail(id, reason: .stale); return }
        guard inputAllowed(), capture() == current.capture else {
            fail(id, reason: .captureChanged); return
        }
        switch current.capture {
        case .voice:
            finish(id) // The first Top already started; do not toggle it again.
        case .idle:
            // A duplicate native ACK must not start two asynchronous reservations.
            operation?.startingCapture = true
            // Make the same owner visible synchronously to the next physical
            // button, menu or voice command before yielding for presentation.
            let reservation: UUID?
            if let intent = entries[id]?.status.action.codexSend {
                // A nil reservation normally defers an ordinary Start until launch reset.
                // Never let an unresolved destination fall through to that path.
                guard let expiry = current.expiresAt, let owner = reserveCodexSend(intent, expiry) else {
                    fail(id, reason: .captureFailed)
                    return
                }
                reservation = owner
            } else {
                reservation = reserveIfReady()
            }
            if let reservation { operation?.capture = .voice(reservation) }
            startTask = Task { [weak self] in
                guard let self else { return }
                let started = await self.start(reservation, { [weak self] in
                    guard let self, let current = self.operation else { return false }
                    return current.id == id && self.inputAllowed() && self.capture() == current.capture
                        && (current.expiresAt.map { self.now() < $0 } ?? true)
                }, { [weak self] startID in
                    guard self?.operation?.id == id else { return }
                    self?.operation?.capture = .voice(startID)
                })
                guard self.operation?.id == id else { return }
                if started, self.inputAllowed(), self.capture() == self.operation?.capture {
                    self.finish(id)
                } else { self.fail(id, reason: .captureFailed) }
            }
        case .unavailable:
            fail(id, reason: .captureChanged)
        }
    }

    private func finish(_ id: UUID) {
        guard let current = operation, current.id == id else { return }
        let status = NewChatRecordingStatus(id: id, target: current.target, phase: .ready, reason: .none, action: entries[id]?.status.action ?? .start)
        entries[id]?.status = status
        operation = nil
        timeoutTask?.cancel(); timeoutTask = nil
        startTask = nil
        publish(status)
    }

    private func fail(_ id: UUID, reason: NewChatRecordingStatus.Reason) {
        guard let current = operation, current.id == id else { return }
        let status = NewChatRecordingStatus(id: id, target: current.target, phase: .failed, reason: reason, action: entries[id]?.status.action ?? .start)
        entries[id]?.status = status
        operation = nil // A late ACK can never restart capture or re-focus a chat.
        timeoutTask?.cancel(); timeoutTask = nil
        startTask?.cancel(); startTask = nil
        if current.target != nil { cancelLaunch(id) }
        publish(status)
    }

    private func rememberFailure(_ id: UUID, _ reason: NewChatRecordingStatus.Reason, at time: TimeInterval, action: NewChatRecordingRequest.Action = .start) {
        let status = NewChatRecordingStatus(id: id, target: nil, phase: .failed, reason: reason, action: action)
        entries[id] = Entry(status: status, acceptedAt: time)
        publish(status)
    }

    private func reject(_ id: UUID, _ reason: NewChatRecordingStatus.Reason, action: NewChatRecordingRequest.Action = .start) {
        publish(NewChatRecordingStatus(id: id, target: nil, phase: .failed, reason: reason, action: action))
    }
}
