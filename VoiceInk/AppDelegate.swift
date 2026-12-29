import Cocoa
import SwiftUI
import UniformTypeIdentifiers
import Combine
import SwiftData

/// A rejected quit remains a quit request. Wait for actual work-state changes,
/// then retry ordinary termination so its fresh all-session guard runs again.
/// No microphone action, forced exit, or repeating readiness poll belongs here.
@MainActor
final class DeferredTerminationCoordinator {
    private let isBlocked: () -> Bool
    private let retry: () -> Void
    private var observation: AnyCancellable?
    private var checkScheduled = false
    private var generation = 0

    init(isBlocked: @escaping () -> Bool, retry: @escaping () -> Void) {
        self.isBlocked = isBlocked
        self.retry = retry
    }

    func waitForIdle(changes: AnyPublisher<Void, Never>) {
        guard observation == nil else { return }
        observation = changes.sink { [weak self] in self?.scheduleCheck() }
        scheduleCheck()
    }

    func cancel() {
        generation += 1
        observation = nil
        checkScheduled = false
    }

    private func scheduleCheck() {
        guard !checkScheduled else { return }
        checkScheduled = true
        let currentGeneration = generation
        // @Published emits before assignment. Defer the read until after the
        // entire MainActor transition, including reservation -> session handoff.
        DispatchQueue.main.async { [weak self] in
            guard let self, currentGeneration == self.generation else { return }
            self.checkScheduled = false
            guard self.observation != nil, !self.isBlocked() else { return }
            self.cancel()
            self.retry()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    weak var menuBarManager: MenuBarManager?
    weak var voiceInkEngine: VoiceInkEngine?
    weak var newChatRecordingService: NewChatRecordingService?
    #if LOCAL_BUILD
    var vocabularySyncContext: ModelContext?
    #endif
    @MainActor private lazy var deferredTermination = DeferredTerminationCoordinator(
        isBlocked: { [weak self] in self?.terminationIsBlocked ?? true },
        retry: { NSApp.terminate(nil) }
    )

    private var updateReadinessObserver: NSObjectProtocol?
    private var updateReadinessChanges: AnyCancellable?
    private static let readinessRequest = Notification.Name("com.ethansk.AgentFlow.updateReadiness.request.v1")
    private static let readinessReply = Notification.Name("com.ethansk.AgentFlow.updateReadiness.reply.v1")
    private static let readinessChanged = Notification.Name("com.ethansk.AgentFlow.updateReadiness.changed.v1")

    private var pendingUpdateInstallation: (() -> Void)?
    private var updateRelaunchRequested = false
    @MainActor private lazy var deferredUpdate = DeferredTerminationCoordinator(
        isBlocked: { [weak self] in self?.terminationIsBlocked ?? true },
        retry: { [weak self] in
            guard let self, let install = self.pendingUpdateInstallation else { return }
            self.pendingUpdateInstallation = nil
            self.updateRelaunchRequested = true
            install()
        }
    )

    @MainActor func installUpdateWhenIdle(_ install: @escaping () -> Void) {
        pendingUpdateInstallation = install
        deferredUpdate.waitForIdle(changes: terminationActivityChanges)
    }

    @MainActor func cancelPendingUpdateInstallation() {
        pendingUpdateInstallation = nil
        updateRelaunchRequested = false
        deferredUpdate.cancel()
    }

    @MainActor private var terminationActivityChanges: AnyPublisher<Void, Never> {
        var changes = [HistoryAudioRetryState.shared.$activeIDs.map { _ in () }.eraseToAnyPublisher(),
                       PairedVoiceMuteActivity.shared.changes]
        if let voiceInkEngine { changes.append(voiceInkEngine.terminationActivityChanges) }
        if let newChatRecordingService {
            changes.append(newChatRecordingService.$isCreatingChat.map { _ in () }.eraseToAnyPublisher())
        }
        return Publishers.MergeMany(changes).eraseToAnyPublisher()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Inactive launches can receive sessionDidResignActive before did-finish.
        // Subscribe early; a socket command is never evidence of an unlocked Mac.
        PrimaryMouseSessionGate.shared.startObserving()
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarManager?.applyActivationPolicy()
        // Include inactive providers, even when the recorder has not yet opened.
        _ = KeychainService.shared
        // Prepare the first recording cue before the user reaches for Record. — GPT-6.3 Astra
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            SurfRoutineStore.shared.start()
            GongRoomExtension.shared.setupIfNeeded()
            RecorderSoundDock.shared.start()
            _ = SoundManager.shared
            // Before any recording, so Wand Receiver already knows the switch.
            WandRecordingFire.shared.start()
        }
        // Remember selection gestures from launch, not from recording start, so a
        // highlight made just before or during recorder start-up is not missed.
        // It records only pointer edges; text is read only during a recording.
        SelectionGestureWatcher.shared.start()
        // Paired Macs reach this Mac's ChatGPT Voice suppression only through its own capture
        // coordinator. Binding is unconditional and cheap; every acquire is refused unless
        // this Mac opted in, and no request can do more than the existing mute ownership.
        PairedVoiceMuteReceiver.shared.startForApplication()
        #if LOCAL_BUILD
        if let vocabularySyncContext, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            VocabularySyncService.shared.start(context: vocabularySyncContext)
        }
        #endif
        // Metadata-only binding; PlaybackController remains lazy until its normal
        // recording/settings owner needs it. No player read or launch at startup.
        RecordingSpotifyMusicContextBridge.shared.startForApplication()
        // Prepare configured Codex Voice controls before the next recording,
        // without placing Electron's tree construction on the capture path.
        // Codex recording controls dispatch configured shortcuts directly; no AX exposure preflight.
        // Read-only update readiness is separate from speech-admission grants:
        // checking for an update must never consume permission to speak or stop audio.
        let center = DistributedNotificationCenter.default()
        updateReadinessObserver = center.addObserver(forName: Self.readinessRequest,
            object: nil, queue: .main) { [weak self] notification in
                guard let request = notification.object as? String,
                      UUID(uuidString: request) != nil else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let payload: [String: Any] = ["schema": 1, "requestID": request,
                        "appPID": ProcessInfo.processInfo.processIdentifier,
                        "ready": !self.terminationIsBlocked]
                    guard let data = try? JSONSerialization.data(withJSONObject: payload),
                          let text = String(data: data, encoding: .utf8) else { return }
                    center.postNotificationName(Self.readinessReply, object: text,
                        userInfo: nil, deliverImmediately: true)
                }
            }
        updateReadinessChanges = terminationActivityChanges.sink { _ in
            // @Published reports before assignment. The notification merely asks
            // clients to take a fresh request/response snapshot after this transition.
            DispatchQueue.main.async {
                center.postNotificationName(Self.readinessChanged, object: nil,
                    userInfo: nil, deliverImmediately: true)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let menuBarManager = menuBarManager, !menuBarManager.isMenuBarOnly {
            if WindowManager.shared.showMainWindow() != nil {
                return false
            }
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    static func shouldBlockTermination(
        hasInFlightSessions: Bool,
        hasHistoryRetries: Bool = false,
        hasPendingRecordingStart: Bool = false,
        hasPairedVoiceWork: Bool = false
    ) -> Bool {
        hasInFlightSessions || hasHistoryRetries || hasPendingRecordingStart || hasPairedVoiceWork
    }

    @MainActor
    static func makeTerminationRetryAction(retry: @escaping () -> Void) -> (label: String, action: () -> Void) {
        (String(localized: "I've finished"), retry)
    }

    @MainActor private var terminationIsBlocked: Bool {
        let hasInFlightSessions = voiceInkEngine?.sessions.isEmpty == false
        // An accepted Primary/typing start owns its reservation, startup bar and
        // Next-only input before its session card exists, and may still be waiting on
        // exact-input capture, an older delivery or model cleanup. A cooperative quit
        // (including a release swap) in that window must wait like a live recording.
        // New-chat creation is an unfinished voice-start intent even before audio
        // is reserved. Do not replace the app while its native launcher can still
        // create/focus that input; the bounded operation must finish or cancel first.
        let hasPendingRecordingStart = voiceInkEngine?.hasPendingRecordingStart == true
            || newChatRecordingService?.isCreatingChat == true
        return Self.shouldBlockTermination(
            hasInFlightSessions: hasInFlightSessions,
            hasHistoryRetries: !HistoryAudioRetryState.shared.activeIDs.isEmpty,
            hasPendingRecordingStart: hasPendingRecordingStart,
            hasPairedVoiceWork: PairedVoiceMuteActivity.shared.hasWork
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Close background admission atomically with the final paired-idle check. Otherwise a
        // receiver could post a mute between this main-thread check and actual process exit.
        guard terminationIsBlocked || !PairedVoiceMuteActivity.shared.closeIfIdle() else {
            deferredTermination.cancel()
            // Only an accepted updater exit explains the offline interval. A
            // downloaded update, a postponed install or a veto cannot do so.
            if updateRelaunchRequested {
                DistributedNotificationCenter.default().postNotificationName(
                    .init("com.ethansk.AgentFlow.updateExit.v1"), object: String(ProcessInfo.processInfo.processIdentifier),
                    userInfo: ["sentAt": Date().timeIntervalSince1970], deliverImmediately: true)
            }
            return .terminateNow
        }

        // A new recording can start after Sparkle's idle callback. Veto that
        // race without leaving an ordinary deferred Quit armed after update abort.
        if updateRelaunchRequested { return .terminateCancel }

        // Ethan's "I've finished" is an optional immediate check. Finishing the
        // final session/retry/start now triggers that same guarded quit itself.
        deferredTermination.waitForIdle(changes: terminationActivityChanges)

        // A normal quit/release swap must never discard live microphone audio or an
        // in-flight transcription, including file-only History retries which do not
        // own a recorder session. Returning terminateCancel keeps the external
        // installer waiting until this app actually exits. Force-kill/crash recovery is a
        // separate boundary; this guard protects every cooperative app replacement.
        NotificationManager.shared.showNotification(
            title: String(localized: "Agent Flow is still recording or transcribing — finish or cancel it before quitting"),
            type: .error,
            duration: 12,
            // Ethan's "I've finished" retries the normal quit, not Stop/Cancel.
            // The same live all-session veto runs again if capture/start/delivery
            // is still active. A guarded installer waits for process exit and owns
            // replacement/relaunch; this button never starts an independent updater.
            actionButton: Self.makeTerminationRetryAction { sender.terminate(nil) },
            dismissesAutomatically: false
        )
        return .terminateCancel
    }

    // Stash URL when app cold-starts to avoid spawning a new window/tab
    var pendingOpenFileURL: URL?
    
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { SupportedMedia.isSupported(url: $0) }) else {
            return
        }
        
        NSApplication.shared.activate(ignoringOtherApps: true)
        
        if WindowManager.shared.currentMainWindow() == nil {
            // Cold start: do NOT create a window here to avoid extra window/tab.
            // Defer to SwiftUI’s WindowGroup-created ContentView and let it process this later.
            pendingOpenFileURL = url
        } else {
            // Running: focus current window and route in-place to Transcribe Audio
            menuBarManager?.focusMainWindow()
            NotificationCenter.default.post(name: .navigateToDestination, object: nil, userInfo: ["destination": "Transcribe Audio"])
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .openFileForTranscription, object: nil, userInfo: ["url": url])
            }
        }
    }
}
