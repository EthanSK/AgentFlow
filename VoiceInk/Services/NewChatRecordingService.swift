import AppKit
import Combine
import CoreFoundation
import os

/// App-lifetime IPC glue. Agentic Mouse owns app automation; Agent Flow owns the
/// selected harness and voice lifecycle. Only an explicit H Chat Send reserves a
/// private Codex queue route. No caller can supply a paste target.
@MainActor
final class NewChatRecordingService: ObservableObject {
    @Published private(set) var isCreatingChat = false
    static let requestName = Notification.Name("com.ethansk.AgentFlow.newChatRecording.v1")
    static let resultName = Notification.Name("com.ethansk.AgentFlow.newChatRecording.result.v1")
    static let launchName = Notification.Name("com.ethansk.AgenticMouse.newChat.v1")
    static let launchResultName = Notification.Name("com.ethansk.AgenticMouse.newChat.result.v1")
    static let cancelName = Notification.Name("com.ethansk.AgenticMouse.newChat.cancel.v1")

    static let pausedName = Notification.Name("com.ethansk.agentflow.recordingPaused.v1")

    // Model Bar cancels pending Codex focus on entry, even if Resume precedes
    // its next status read. No Stop, playback, text or destination data. — GPT-6.3 Astra
    static func observePause(_ states: Published<RecordingState>.Publisher,
                             post: @escaping (Notification.Name, [String: Int]) -> Void) -> AnyCancellable {
        states.removeDuplicates().dropFirst().filter { $0 == .paused }.sink { _ in
            post(pausedName, ["version": 1, "providerPid": Int(getpid())])
        }
    }

    private weak var engine: VoiceInkEngine?
    private weak var recorderUI: RecorderUIManager?
    private let center: DistributedNotificationCenter
    private let vippLog = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "RecordingControl")
    private var distributedObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var replies: [UUID: (Bool) -> Void] = [:]

    private lazy var coordinator = NewChatRecordingCoordinator(
        selectedHarness: { NewChatRecordingHarness.selected() },
        capture: { [weak self] in self?.engine?.newChatRecordingCapture ?? .unavailable },
        inputAllowed: { PrimaryMouseSessionGate.shared.readiness.isReady },
        launch: { [weak self] id, target, completion in
            self?.requestLaunch(id: id, target: target, completion: completion)
        },
        cancelLaunch: { [weak self] id in self?.cancelLaunch(id: id) },
        reserveIfReady: { [weak self] in
            guard let self, self.recorderUI?.hasCompletedLaunchReset == true,
                  self.engine?.newChatRecordingCapture == .idle else { return nil }
            return self.engine?.reserveRecordingStart(committedVoice: true)
        },
        reserveCodexSend: { [weak self] intent, expiry in
            guard let self, self.recorderUI?.hasCompletedLaunchReset == true else { return nil }
            return self.engine?.reserveCodexSend(intent, expiresAt: expiry)
        },
        ownsCodexSend: { [weak self] in self?.engine?.ownsCodexSend == true },
        start: { [weak self] reservation, isCurrent, didReserve in
            guard let self, let engine = self.engine, let recorderUI = self.recorderUI else { return false }
            await recorderUI.resetOnLaunch()
            guard !Task.isCancelled, isCurrent() else {
                if let reservation { engine.cancelRecordingStartReservation(reservation) }
                return false
            }
            let startID: UUID
            if let reservation {
                guard engine.newChatRecordingCapture == .voice(reservation) else { return false }
                startID = reservation
            } else {
                guard engine.newChatRecordingCapture == .idle,
                      let id = engine.reserveRecordingStart(committedVoice: true) else { return false }
                startID = id
                didReserve(id)
            }
            // The reserved overload is deliberately start-only. A concurrent
            // ordinary Primary can never turn this delayed request into Stop.
            await recorderUI.toggleRecorderPanel(reservedStartRequestID: startID)
            return engine.newChatRecordingCapture == .voice(startID)
        },
        stop: { [weak self] id, sentAt in
            self?.engine?.requestVoiceStop(startID: id, sentAt: sentAt) ?? false
        },
        hasRequestedStop: { [weak self] in self?.engine?.hasRequestedRecordingStop == true },
        lastStopAt: { [weak self] in self?.engine?.lastRecordingStopAt },
        publish: { [weak self] status in self?.publish(status) }
    )

    init(
        engine: VoiceInkEngine,
        recorderUI: RecorderUIManager,
        center: DistributedNotificationCenter = .default()
    ) {
        self.engine = engine
        self.recorderUI = recorderUI
        self.center = center
        distributedObservers.append(center.addObserver(
            forName: Self.requestName, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let request = NewChatRecordingRequest.decode(object: note.object, userInfo: note.userInfo) else { return }
                self?.coordinator.receive(request)
            }
        })
        distributedObservers.append(center.addObserver(
            forName: Self.launchResultName, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated { self?.receiveLaunchResult(note) }
        })

        Self.observePause(engine.$recordingState) { name, fields in
            center.postNotificationName(name, object: nil, userInfo: fields, deliverImmediately: true)
        }.store(in: &subscriptions)

        // @Published emits before assignment. Read the actual post-change engine
        // on the next main-loop turn; no timer or per-frame AX scan is needed.
        engine.$recordingState.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.coordinator.captureDidChange() }
            .store(in: &subscriptions)
        engine.$sessions.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.coordinator.captureDidChange() }
            .store(in: &subscriptions)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.coordinator.cancel() }
            })
        }
    }

    deinit {
        for observer in distributedObservers { center.removeObserver(observer) }
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    private func requestLaunch(id: UUID, target: NewChatRecordingHarness, completion: @escaping (Bool) -> Void) {
        replies[id] = completion
        center.postNotificationName(Self.launchName, object: id.uuidString, userInfo: [
            "version": 1, "target": target.rawValue, "sentAt": Date().timeIntervalSince1970
        ], deliverImmediately: true)
    }

    private func receiveLaunchResult(_ note: Notification) {
        guard let object = note.object as? String, object.utf8.count == 36,
              let id = UUID(uuidString: object), let fields = note.userInfo,
              let version = fields["version"] as? NSNumber,
              CFGetTypeID(version) != CFBooleanGetTypeID(), version == 1,
              let status = fields["status"] as? String,
              status == "ready" || status == "failed",
              let reply = replies.removeValue(forKey: id) else { return }
        reply(status == "ready")
    }

    private func cancelLaunch(id: UUID) {
        replies.removeValue(forKey: id)
        center.postNotificationName(Self.cancelName, object: id.uuidString, userInfo: ["version": 1], deliverImmediately: true)
    }

    private func publish(_ status: NewChatRecordingStatus) {
        // A rejected concurrent request must not clear the real operation's quit
        // veto. This describes the coordinator, not the last emitted status.
        isCreatingChat = coordinator.isCreatingChat
        let state = engine?.recordingControlState
        let stopping = engine?.hasRequestedRecordingStop == true
        let hasVoice: Bool
        if case .voice = engine?.newChatRecordingCapture { hasVoice = true } else { hasVoice = false }
        let fields = status.replyFields(providerPID: getpid(),
            recording: hasVoice && state == .recording,
            starting: hasVoice && state == .starting, stopping: stopping,
            // Paused sessions have microphoneOff set and no voice capture lease.
            // Mic-off typing by itself must never count as Pause. — GPT-6.3 Astra
            paused: engine?.activeRecordingSession?.liveRecordingState == .paused)
        if status.action != .recordingStatus {
            // Lifecycle only. Never include prompt, app, clipboard or microphone contents.
            vippLog.notice("Recording control action=\(status.action.rawValue, privacy: .public) phase=\(status.phase.rawValue, privacy: .public) reason=\(status.reason.rawValue, privacy: .public) stopping=\(stopping, privacy: .public)")
        }
        center.postNotificationName(Self.resultName, object: status.id.uuidString, userInfo: fields, deliverImmediately: true)
    }
}
