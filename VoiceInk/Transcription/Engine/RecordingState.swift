import Foundation

enum RecordingState: Equatable {
    case idle
    case starting
    case recording
    // The recording session still owns the open WAV/streaming session, but AUHAL
    // capture is stopped. Keeping this distinct from `.idle` prevents a pause from
    // becoming a new recording or a destination-route transition.
    case paused
    case transcribing
    case enhancing
    case busy

    var isRecordingOrPaused: Bool {
        self == .recording || self == .paused
    }

    var isProcessing: Bool {
        self == .transcribing || self == .enhancing
    }
}

/// Ethan's "one shared session" uses the engine's existing Start ID. Only a
/// committed voice start can accept Stop. A still-undecided double-click or a
/// typing reservation is not a recording. Keep the first Stop across the audio
/// handshake and reject late commands for an earlier recording. — Codex
struct RecordingStopControl {
    enum Decision: Equatable { case refused, alreadyRequested, waitForAudio, finish }

    private var startID: UUID?
    private var startedAt: TimeInterval = 0
    private var hasRequestedStop = false
    private(set) var lastStopAt: TimeInterval?

    mutating func begin(_ id: UUID, at time: TimeInterval) {
        guard startID != id else { return }
        startID = id
        startedAt = time
        hasRequestedStop = false
    }

    func owns(_ id: UUID) -> Bool { startID == id }
    func isStopping(_ id: UUID) -> Bool { owns(id) && hasRequestedStop }

    mutating func request(_ id: UUID, sentAt: TimeInterval, ready: Bool) -> Decision {
        guard owns(id), sentAt >= startedAt else { return .refused }
        guard !hasRequestedStop else { return .alreadyRequested }
        hasRequestedStop = true
        lastStopAt = sentAt
        return ready ? .finish : .waitForAudio
    }

    mutating func end(_ id: UUID) {
        guard owns(id) else { return }
        startID = nil
        hasRequestedStop = false
    }
}
