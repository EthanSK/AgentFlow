import Foundation
import SwiftUI
import AppKit
import os

enum RecorderPanelStyle: String, CaseIterable, Identifiable {
    case notch
    case mini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .notch:
            return String(localized: "Notch")
        case .mini:
            return String(localized: "Mini")
        }
    }

    static var stored: RecorderPanelStyle {
        let rawValue = UserDefaults.standard.string(forKey: "RecorderType") ?? RecorderPanelStyle.mini.rawValue
        return RecorderPanelStyle(rawValue: rawValue) ?? .mini
    }
}

@MainActor
protocol RecorderPanelPresenting: AnyObject {
    func showTranscriptionRetryPanel()
    func restoreRecordingPanel() -> Bool
    var isRecorderPanelVisible: Bool { get }
    func flushStartupPresentation(requestID: UUID) async
    func dismissRecorderPanel() async
}

enum RecorderPanelLifecyclePolicy {
    enum IdleToggleAction: Equatable {
        case preservePendingStart
        case startRecording
        case dismiss
    }

    static func shouldKeepVisible(
        sessionCount: Int,
        hasPendingStart: Bool,
        hasCaptureOwner: Bool,
        assistantVisible: Bool,
        hasOutlineFeedback: Bool = false
    ) -> Bool {
        sessionCount > 0 || hasPendingStart || hasCaptureOwner || assistantVisible || hasOutlineFeedback
    }

    static func idleToggleAction(
        sessionCount: Int,
        hasPendingStart: Bool,
        hasCaptureOwner: Bool,
        hasOutlineFeedback: Bool = false
    ) -> IdleToggleAction {
        // A synchronous reservation owns the next recording before its session card
        // exists. Treating that gap as truly idle can hide the panel and make the
        // recorder's post-start visibility guard discard the new recording.
        if hasPendingStart || hasCaptureOwner {
            return .preservePendingStart
        }
        return sessionCount > 0 || hasOutlineFeedback ? .startRecording : .dismiss
    }

    /// Only a live start that still owns the microphone and loses its recorder panel
    /// is an app fault. A user cancel or an overlapping normal stop legitimately
    /// invalidates the start token and owns teardown on its own path.
    static func shouldReportUnexpectedStartupAbort(
        startTokenIsCurrent: Bool,
        sessionStillOwnsMic: Bool,
        panelIsVisible: Bool,
        canceled: Bool
    ) -> Bool {
        startTokenIsCurrent && sessionStillOwnsMic && !panelIsVisible && !canceled
    }

    /// A recorder-start failure may stop the shared Recorder, discard the WAV/journal,
    /// remove the session and dismiss the HUD only while that exact start still owns its
    /// session. Cancel, an overlapping normal stop and reset replace the start token or
    /// remove the session first and own their own teardown and History retention.
    static func startFailureOwnsCaptureTeardown(
        startTokenIsCurrent: Bool,
        sessionIsRegistered: Bool,
        sessionStillOwnsMic: Bool
    ) -> Bool {
        startTokenIsCurrent && sessionIsRegistered && sessionStillOwnsMic
    }
}

/// Presentation only: an accepted Start is not a microphone owner or a fake session.
/// In particular, reserving during the pending-result double-click decision must
/// never show this shell or change Primary/Next routing.
struct RecorderStartupPresentation: Equatable {
    private(set) var requestID: UUID?
    private(set) var handoffID: UUID?
    private var activationUptime: TimeInterval?
    private var reportedFirstDraw = false

    init() {}

    mutating func commit(_ id: UUID, activationUptime: TimeInterval) {
        guard requestID != id else { return }
        requestID = id
        handoffID = nil
        self.activationUptime = activationUptime
        reportedFirstDraw = false
    }

    mutating func clear(_ id: UUID) {
        guard requestID == id || handoffID == id else { return }
        self = Self()
    }

    mutating func handoff(_ id: UUID) {
        guard requestID == id else { return }
        requestID = nil
        handoffID = id
    }

    mutating func firstDraw(_ id: UUID, uptime: TimeInterval) -> Int? {
        guard requestID == id || handoffID == id,
              !reportedFirstDraw, let activationUptime,
              uptime.isFinite, uptime >= activationUptime else { return nil }
        reportedFirstDraw = true
        return Int(min((uptime - activationUptime) * 1_000, Double(Int32.max)))
    }

    func shouldShow(sessionCount: Int, assistantVisible: Bool) -> Bool {
        requestID != nil && sessionCount == 0 && !assistantVisible
    }

    func isHandingOff(to startID: UUID?) -> Bool {
        guard let handoffID, let startID else { return false }
        return handoffID == startID
    }
}

enum RecorderPanelPresentationIssueLevel: Int {
    case none
    case incomplete
    case failure

    /// A display episode may escalate from partial mirroring to total loss, but a
    /// later lower-severity observation must not add noise after the stronger warning.
    func shouldReport(_ candidate: Self) -> Bool {
        candidate.rawValue > rawValue
    }
}

@MainActor
class RecorderUIManager: ObservableObject, RecorderPanelPresenting, NotificationRecorderPlacementProviding {
    @Published var recorderPanelStyle: RecorderPanelStyle = .stored {
        didSet {
            guard oldValue != recorderPanelStyle else { return }
            guard !isRestoringRecorderPanelStyle else { return }
            if !rebuildVisiblePanel(previousStyle: oldValue) {
                // A style preference is not allowed to replace a proven visible HUD
                // with a phantom one. Keep the old presentation and preference until
                // the requested style can materialize on a later explicit attempt.
                isRestoringRecorderPanelStyle = true
                recorderPanelStyle = oldValue
                isRestoringRecorderPanelStyle = false
            }
            UserDefaults.standard.set(recorderPanelStyle.rawValue, forKey: "RecorderType")
        }
    }

    var recorderType: String {
        get { recorderPanelStyle.rawValue }
        set { recorderPanelStyle = RecorderPanelStyle(rawValue: newValue) ?? .mini }
    }

    // This is both UI truth and the ownership boundary for recorder-only shortcuts
    // such as Next Track and Escape. Set it only after at least one materialized,
    // ordered panel intersects its screen. Incomplete mirroring warns and is repaired
    // by display events; zero real panels must never accompany an optimistic `true`.
    @Published private(set) var isRecorderPanelVisible = false

    private var notchWindowManager: NotchWindowManager?
    private var miniWindowManager: MiniWindowManager?

    private weak var engine: VoiceInkEngine?
    private var recorder: Recorder?
    private var reportedRecorderPresentationIssue: RecorderPanelPresentationIssueLevel = .none
    private var isRestoringRecorderPanelStyle = false
    private var displayEnvironmentObservers: [NSObjectProtocol] = []
    private var panelDismissalID: UUID?

    private enum LaunchResetState {
        case pending
        case running
        case complete
    }

    private var launchResetState: LaunchResetState = .pending
    var hasCompletedLaunchReset: Bool { launchResetState == .complete }
    private var launchResetWaiters: [CheckedContinuation<Void, Never>] = []

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "RecorderUIManager")

    // VIPPDebug: dedicated unified-log channel for the records→transcribe→paste→hide
    // path so the fork's "transcribing briefly then bar hides, nothing pasted" bug is
    // observable. Filter with:
    //   log stream --predicate 'subsystem == "com.ethansk.VoiceInkPlusPlus" && category == "VIPPDebug"'
    private let vippLog = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "VIPPDebug")

    init() {}

    /// Call after VoiceInkEngine is created to break the circular init dependency.
    func configure(engine: VoiceInkEngine, recorder: Recorder) {
        self.engine = engine
        self.recorder = recorder
        NotificationManager.shared.setRecorderPlacementProvider(self)
        setupNotifications()
        setupDisplayEnvironmentNotifications()
    }

    func movedRecorderFrame(on screen: NSScreen) -> NSRect? {
        guard isRecorderPanelVisible, recorderPanelStyle == .mini else { return nil }
        return miniWindowManager?.adjustedFrame(on: screen)
    }

    /// Returns the full bottom reservation occupied by the visible mini recorder
    /// on every mirrored display. NotificationManager uses this at presentation
    /// time so errors sit above realtime text and stacked cards instead of
    /// overlapping them. The notch style occupies the top edge and needs no
    /// bottom reservation.
    func notificationBottomReservedHeight(on screen: NSScreen) -> CGFloat? {
        guard isRecorderPanelVisible,
              recorderPanelStyle == .mini,
              let engine else {
            return nil
        }

        let baseSession = engine.activeRecordingSession ?? engine.sessions.last
        let showsAssistant = baseSession?.showsAssistantContext(isVisible: engine.assistantSession.isVisible)
            ?? engine.assistantSession.isVisible
        let showsStartup = engine.startupPresentation.shouldShow(
            sessionCount: engine.sessions.count, assistantVisible: showsAssistant
        )
        let hasFeedback = engine.noPasteOutlineFeedback != nil
        guard showsAssistant || baseSession != nil || showsStartup || hasFeedback else { return nil }

        let showsRealtimeTranscript = baseSession?.showsLiveContext == true

        let scale = CGFloat(RecorderHUDScaleStore.shared.scale)
        let width = MiniRecorderLayoutMetrics.contextWidth(screenWidth: screen.visibleFrame.width, scale: scale)
        let cardWidth = showsAssistant ? min(width, MiniRecorderLayoutMetrics.assistantPanelWidth) : width
        let controlsHeight = baseSession?.codexBanner.map { RecorderChatBannerLayout($0, availableWidth: cardWidth).height }
            ?? MiniRecorderLayoutMetrics.controlBarHeight
        let contextLimit = MiniRecorderLayoutMetrics.contextHeightLimit(
            screenHeight: screen.visibleFrame.height, scale: scale, controlsHeight: controlsHeight)
        var extraStackHeight = engine.sessions.filter { $0.id != baseSession?.id }.reduce(CGFloat.zero) {
            $0 + RecorderChatBannerLayout.chipExtraHeight($1.codexBanner, availableWidth: width)
        }
        let feedbackIsBase = hasFeedback && baseSession == nil && !showsAssistant
        if hasFeedback && !feedbackIsBase { extraStackHeight += MiniRecorderLayoutMetrics.stackedCardSpacing }
        let transcriptHeight: CGFloat
        if let baseSession, showsRealtimeTranscript {
            transcriptHeight = baseSession.liveContextHeight(width: width, maxHeight: contextLimit)
        } else {
            transcriptHeight = MiniRecorderLayoutMetrics.liveTranscriptHeight
        }

        return MiniRecorderLayoutMetrics.notificationBottomReservedHeight(
            showsAssistant: showsAssistant,
            showsRealtimeTranscript: showsRealtimeTranscript,
            sessionCount: engine.sessions.count + (feedbackIsBase ? 1 : 0),
            realtimeTranscriptHeight: transcriptHeight,
            assistantHeight: min(MiniRecorderLayoutMetrics.assistantPanelHeight, contextLimit),
            controlsHeight: controlsHeight,
            extraStackHeight: extraStackHeight,
            scale: scale,
            screenBottomInset: screen.visibleFrame.minY - screen.frame.minY
        )
    }

    // MARK: - Recorder Panel Management

    /// Saved-audio retries own a transcription card, not the microphone lifecycle.
    /// Do not call toggleRecord, play a start sound, or notify the media bridge.
    func showTranscriptionRetryPanel() {
        if showRecorderPanel(reason: "saved audio retry") {
            isRecorderPanelVisible = true
        }
    }

    @discardableResult
    private func showRecorderPanel(
        reason: String,
        rearmFailureNotification: Bool = false
    ) -> Bool {
        panelDismissalID = nil
        if rearmFailureNotification {
            // Every explicit Primary start deserves visible feedback if it cannot
            // begin; deduplication is only for repeated system repair events.
            reportedRecorderPresentationIssue = .none
        }
        guard let engine = engine, let recorder = recorder else {
            logger.fault("Recorder HUD presentation failed before dependencies were configured")
            reportRecorderPresentationFailureIfNeeded()
            return false
        }

        // A globally hidden application owns no WindowServer-visible panels even when
        // every NSPanel is materialized at correct screen geometry. Recover only that
        // AppKit state, without activation, before judging physical HUD visibility.
        // The helper keeps all unrelated VoiceInk++ windows ordered out.
        if RecorderPanelApplicationVisibility.prepareForHUDPresentation() {
            vippLog.info("recorder HUD: recovered hidden application without activation")
        }

        let firstReport: RecorderPanelPresentationReport
        switch recorderPanelStyle {
        case .notch:
            if notchWindowManager == nil {
                notchWindowManager = NotchWindowManager(
                    engine: engine,
                    recorder: recorder,
                    assistantSession: engine.assistantSession,
                    onRecordButtonTapped: { [weak self] in
                        Task { @MainActor in
                            await self?.toggleRecorderPanel()
                        }
                    },
                    onCloseTapped: { [weak self] in
                        Task { @MainActor in
                            await self?.dismissRecorderPanel()
                        }
                    },
                    // Only the assistant-only placeholder has no card ID.
                    // It cannot own a recording that appeared since rendering.
                    onCancelTapped: { [weak self] in
                        Task { @MainActor in await self?.dismissRecorderPanel() }
                    },
                    onAssistantFollowUp: { [weak engine] text in
                        Task { @MainActor in
                            await engine?.sendAssistantFollowUp(text)
                        }
                    },
                    onCancelSession: { [weak self] id in
                        Task { @MainActor in await self?.cancelRecorderCard(id: id) }
                    }
                )
            }
            firstReport = notchWindowManager?.show()
                ?? RecorderPanelPresentationReport(
                    expectedScreenCount: NSScreen.screens.count,
                    materializedPanelCount: 0,
                    visibleOnScreenPanelCount: 0
                )
        case .mini:
            if miniWindowManager == nil {
                miniWindowManager = MiniWindowManager(
                    engine: engine,
                    recorder: recorder,
                    assistantSession: engine.assistantSession,
                    onRecordButtonTapped: { [weak self] in
                        Task { @MainActor in
                            await self?.toggleRecorderPanel()
                        }
                    },
                    onCloseTapped: { [weak self] in
                        Task { @MainActor in
                            await self?.dismissRecorderPanel()
                        }
                    },
                    // Only the assistant-only placeholder has no card ID.
                    // It cannot own a recording that appeared since rendering.
                    onCancelTapped: { [weak self] in
                        Task { @MainActor in await self?.dismissRecorderPanel() }
                    },
                    onAssistantFollowUp: { [weak engine] text in
                        Task { @MainActor in
                            await engine?.sendAssistantFollowUp(text)
                        }
                    },
                    onCancelSession: { [weak self] id in
                        Task { @MainActor in await self?.cancelRecorderCard(id: id) }
                    }
                )
            }
            firstReport = miniWindowManager?.show()
                ?? RecorderPanelPresentationReport(
                    expectedScreenCount: NSScreen.screens.count,
                    materializedPanelCount: 0,
                    visibleOnScreenPanelCount: 0
                )
        }

        if firstReport.isComplete {
            recordSuccessfulPresentation(firstReport, reason: reason, attempt: 1)
            return true
        }

        // A second synchronous order/re-read repairs stale geometry and transiently
        // hidden reusable panels without inventing a timing delay. Initial recording
        // still requires at least one verified on-screen panel; incomplete mirroring is
        // visible and repairable rather than allowed to erase the primary function.
        let retryReport: RecorderPanelPresentationReport
        switch recorderPanelStyle {
        case .notch:
            retryReport = notchWindowManager?.show() ?? firstReport
        case .mini:
            retryReport = miniWindowManager?.show() ?? firstReport
        }

        if retryReport.isComplete {
            recordSuccessfulPresentation(retryReport, reason: reason, attempt: 2)
            return true
        }

        if retryReport.hasVisiblePanel {
            vippLog.error("recorder HUD: partial presentation reason=\(reason, privacy: .public) style=\(self.recorderPanelStyle.rawValue, privacy: .public) expected=\(retryReport.expectedScreenCount, privacy: .public) materialized=\(retryReport.materializedPanelCount, privacy: .public) visibleOnScreen=\(retryReport.visibleOnScreenPanelCount, privacy: .public)")
            reportIncompleteRecorderPresentationIfNeeded()
            return true
        }

        vippLog.fault("recorder HUD: presentation failed reason=\(reason, privacy: .public) style=\(self.recorderPanelStyle.rawValue, privacy: .public) expected=\(retryReport.expectedScreenCount, privacy: .public) materialized=\(retryReport.materializedPanelCount, privacy: .public) visibleOnScreen=\(retryReport.visibleOnScreenPanelCount, privacy: .public)")
        if !isRecorderPanelVisible {
            // A failed initial attempt may have materialized only some displays. None
            // may linger because the recording is intentionally not starting and the
            // visible-bar shortcut ownership flag remains false.
            hideRecorderPanel()
        }
        reportRecorderPresentationFailureIfNeeded()
        return false
    }

    private func recordSuccessfulPresentation(
        _ report: RecorderPanelPresentationReport,
        reason: String,
        attempt: Int
    ) {
        reportedRecorderPresentationIssue = .none
        vippLog.info("recorder HUD: presentation verified reason=\(reason, privacy: .public) style=\(self.recorderPanelStyle.rawValue, privacy: .public) attempt=\(attempt, privacy: .public) screens=\(report.expectedScreenCount, privacy: .public)")
    }

    private func reportRecorderPresentationFailureIfNeeded() {
        guard NSApp.keyWindow?.screen != nil
                || NSScreen.main != nil
                || NSScreen.screens.first != nil else {
            // Keep the report re-armed. The next display event can present it once a
            // screen exists; the privacy-safe fault log above remains authoritative.
            return
        }
        guard reportedRecorderPresentationIssue.shouldReport(.failure) else { return }
        reportedRecorderPresentationIssue = .failure
        let title: String
        if isRecorderPanelVisible {
            title = String(localized: "Recorder controls could not be restored. Agent Flow kept the current recorder state.")
        } else if engine?.activeRecordingSession != nil {
            title = String(localized: "Recording stopped before startup completed. Check History for the audio.")
        } else {
            title = String(localized: "Recorder controls could not be shown. Recording did not start.")
        }
        NotificationManager.shared.showNotification(
            title: title,
            type: .error,
            playSound: false
        )
    }

    private func reportIncompleteRecorderPresentationIfNeeded() {
        guard NSApp.keyWindow?.screen != nil
                || NSScreen.main != nil
                || NSScreen.screens.first != nil else { return }
        guard reportedRecorderPresentationIssue.shouldReport(.incomplete) else { return }
        reportedRecorderPresentationIssue = .incomplete
        NotificationManager.shared.showNotification(
            title: String(localized: "Recorder controls are visible on only some displays. Agent Flow will retry when the display environment changes."),
            type: .error,
            playSound: false
        )
    }

    private func hideRecorderPanel(animated: Bool = false, completion: @escaping @MainActor () -> Void = {}) {
        switch recorderPanelStyle {
        case .notch:
            if let notchWindowManager { notchWindowManager.hide(animated: animated, completion: completion) }
            else { completion() }
        case .mini:
            if let miniWindowManager { miniWindowManager.hide(animated: animated, completion: completion) }
            else { completion() }
        }
    }

    @discardableResult
    private func rebuildVisiblePanel(previousStyle: RecorderPanelStyle) -> Bool {
        // A finished, fading bar has no content to rebuild in the new style.
        // Finish its decoration instead of reviving an empty recorder. — GPT-6.1 Sol
        if panelDismissalID != nil {
            panelDismissalID = nil
            isRecorderPanelVisible = false
            destroyWindowManager(for: previousStyle)
            return true
        }
        // A hidden style can discard its stale manager immediately. For a visible HUD,
        // materialize and verify the replacement first; only then remove the proven old
        // panels. This makes a failed style preference transactional instead of leaving
        // Next/Escape ownership attached to zero physical windows.
        let shouldRemainVisible = isRecorderPanelVisible
        guard shouldRemainVisible else {
            destroyWindowManager(for: previousStyle)
            return true
        }

        if showRecorderPanel(reason: "recorder style changed") {
            destroyWindowManager(for: previousStyle)
            return true
        }

        destroyWindowManager(for: recorderPanelStyle)
        return false
    }

    private func destroyWindowManager(for style: RecorderPanelStyle) {
        switch style {
        case .notch:
            notchWindowManager?.destroyWindow()
            notchWindowManager = nil
        case .mini:
            miniWindowManager?.destroyWindow()
            miniWindowManager = nil
        }
    }

    // MARK: - Recorder Panel Management

    /// Join the one launch-cleanup boundary before Primary begins its idle debounce
    /// reservation. Shortcut monitoring can become live slightly earlier; reserving
    /// directly in the engine would let that reset invalidate the token and turn the
    /// first post-launch single press into a silent no-op.
    func reserveRecordingStartAfterLaunchReset(microphoneOff: Bool = false) async -> UUID? {
        await resetOnLaunch()
        return engine?.reserveRecordingStart(microphoneOff: microphoneOff)
    }

    /// Give the shell one main-run-loop presentation opportunity before Mode,
    /// journal and audio setup. This is not a click-decision timer or readiness
    /// signal; the exact reservation is checked again after this suspension.
    func flushStartupPresentation(requestID: UUID) async {
        guard let engine,
              engine.startupPresentation.requestID == requestID,
              engine.startupPresentation.shouldShow(
                sessionCount: engine.sessions.count,
                assistantVisible: engine.assistantSession.isVisible
              ) else { return }
        // Reserved hardware/typing Starts bypass the idle-card decision below.
        // Cancel the old fade at this common accepted-Start boundary too, before
        // the first suspension or microphone setup. Found and fixed by GPT-6.1 Sol.
        if panelDismissalID != nil,
           !showRecorderPanel(reason: "reserved recording restart during completion fade") {
            engine.cancelRecordingStartReservation(requestID)
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { [weak self] in
                defer { continuation.resume() }
                guard let self,
                      self.engine?.startupPresentation.requestID == requestID,
                      self.isRecorderPanelVisible else { return }
                switch self.recorderPanelStyle {
                case .mini: self.miniWindowManager?.displayIfNeeded()
                case .notch: self.notchWindowManager?.displayIfNeeded()
                }
            }
        }
    }

    func toggleRecorderPanel(
        modeId: UUID? = nil,
        stopPasteDestination: RecordingPasteDestination = .primaryCurrentInput,
        reservedStartRequestID: UUID? = nil
    ) async {
        // The shortcut monitor can become live while launch cleanup is still draining.
        // Join that one reset instead of letting an unstructured launch task erase a
        // first recording that has already reserved or opened the microphone.
        await resetOnLaunch()
        guard let engine = engine else { return }

        // Keep the user-action receipt in the OS's bounded log history: transient
        // info messages could not establish whether a reported Stop reached here.
        // This confirms handler entry, not microphone closure. — GPT-6.1 Sol
        vippLog.notice("toggleRecorderPanel: enter panelVisible=\(self.isRecorderPanelVisible, privacy: .public) state=\(String(describing: engine.recordingState), privacy: .public) modeId=\(modeId?.uuidString ?? "nil", privacy: .public)")

        if reservedStartRequestID == nil, engine.recordingControlState == .starting,
           case .voice(let id) = engine.newChatRecordingCapture {
            engine.requestVoiceStop(startID: id, sentAt: Date().timeIntervalSince1970)
            return
        }

        if let reservedStartRequestID,
           engine.recordingState != .idle {
            // This token came from an idle-only debounce. A different route won the
            // microphone while the timer yielded, so release the token and leave that
            // session untouched; never reinterpret a stale Start as Stop/Cancel.
            engine.cancelRecordingStartReservation(reservedStartRequestID)
            return
        }

        if let reservedStartRequestID,
           !engine.canCommitRecordingStartReservation(reservedStartRequestID) {
            // A reset can invalidate the token without materializing a session.
            // Reject it before showing a panel so a stale debounce completion can
            // never leave an idle recorder bar behind.
            engine.cancelRecordingStartReservation(reservedStartRequestID)
            return
        }

        if isRecorderPanelVisible {
            switch engine.recordingState {
            case .recording, .paused:
                await engine.toggleRecord(
                    modeId: modeId,
                    stopPasteDestination: stopPasteDestination
                )
            case .starting:
                // Keyboard-only startup has no voice to preserve.
                vippLog.info("toggleRecorderPanel: .starting → cancelRecording")
                await cancelRecording()
            case .transcribing, .enhancing:
                // ═══════════════════════════════════════════════════════════════
                // MULTI-SESSION TRANSITION (2026-06-28, record-while-transcribing).
                //
                // OLD BEHAVIOUR (the 2026-06-20 guard, preserved below for history):
                //   A toggle press while state == .transcribing/.enhancing was IGNORED.
                //   That guard existed because the stop AWAITED the whole pipeline INLINE
                //   on the MainActor; a stray re-entrant toggle during that await would
                //   fall into cancelRecording(), poison the active pipeline id, and throw
                //   away an already-returned 200 (the "transcribing blinks then nothing
                //   pasted / BrokenPipe" regression). So we ignored re-entrant toggles to
                //   protect the in-flight pipeline.
                //
                // WHY THE GUARD IS NOW OBSOLETE:
                //   Transcription no longer runs inline-awaited on the MainActor. STOP now
                //   ENQUEUES the pipeline on the engine's SERIAL transcription queue (a
                //   detached Task chain) and returns immediately. The MainActor is NOT held
                //   during transcription, so the re-entrancy hazard that motivated the guard
                //   is GONE. A toggle press during a background transcription is SAFE.
                //
                // NEW BEHAVIOUR:
                //   Crucially, this branch is only reached if engine.recordingState is
                //   .transcribing/.enhancing — and in the new engine the DERIVED
                //   recordingState reflects the ACTIVE recording session only, falling back
                //   to .idle when nothing is recording. So once a session stops and goes to
                //   the background, recordingState reads .idle and a toggle takes the .idle
                //   branch below to START A NEW SESSION (the whole point of the feature).
                //   This .transcribing/.enhancing branch therefore now only fires in the
                //   narrow window where a session's OWN live state is transcribing AND it's
                //   still the active recording session (effectively never, post-stop). We
                //   handle it by STARTING A NEW SESSION rather than ignoring — record-while-
                //   transcribing is explicitly desired and now race-free.
                // ═══════════════════════════════════════════════════════════════
                vippLog.info("toggleRecorderPanel: toggle during \(String(describing: engine.recordingState), privacy: .public) → START NEW SESSION (record-while-transcribing; serial-queue makes this safe)")
                await engine.toggleRecord(modeId: modeId)
            case .idle:
                // .idle now also covers "a previous session is transcribing in the
                // background but none is actively recording" (derived state falls back to
                // .idle so the record shortcut stays usable). If there are in-flight
                // sessions OR the user is starting fresh, a toggle here STARTS a new
                // recording — UNLESS the assistant is awaiting a follow-up, which takes
                // precedence as before.
                if let reservedStartRequestID {
                    // The idle-only Primary debounce already owns this exact start
                    // token and its FIFO delivery barrier. Commit it once instead of
                    // letting the generic pending-start guard mistake it for a
                    // duplicate press and preserve it forever.
                    await engine.toggleRecord(
                        modeId: modeId,
                        isAssistantFollowUp: engine.assistantSession.canSendFollowUp,
                        reservedStartRequestID: reservedStartRequestID
                    )
                } else if engine.assistantSession.canSendFollowUp {
                    await engine.toggleRecord(
                        modeId: modeId,
                        isAssistantFollowUp: true
                    )
                } else {
                    switch RecorderPanelLifecyclePolicy.idleToggleAction(
                        sessionCount: engine.sessions.count,
                        hasPendingStart: engine.hasPendingRecordingStart,
                        hasCaptureOwner: engine.hasActiveCaptureOwner,
                        hasOutlineFeedback: engine.noPasteOutlineFeedback != nil || panelDismissalID != nil
                    ) {
                    case .preservePendingStart:
                        // The first press is already progressing through permission,
                        // resource cleanup, or a delivery lease. A second press cannot
                        // stop audio that has not started yet, but it must never hide the
                        // bar and thereby destroy the reserved recording.
                        vippLog.info("toggleRecorderPanel: idle press ignored while recording start owns reservation/capture; preserving bar")
                    case .startRecording:
                        // A completion fade still owns Next but must not hide a new
                        // recording. Cancel it before capture, without awaiting it.
                        // Found and fixed by GPT-6.1 Sol.
                        if panelDismissalID != nil,
                           !showRecorderPanel(reason: "recording restart during completion fade") { return }
                        // Background transcription(s) in flight → start ANOTHER recording.
                        await engine.toggleRecord(modeId: modeId)
                    case .dismiss:
                        await dismissRecorderPanel()
                    }
                }
            case .busy:
                await dismissRecorderPanel()
            }
        } else {
            // Reserve before showing a nonactivating shell: the passive Next-only
            // input and selection timestamp must still describe command time.
            // Failed presentation releases only this exact request, not an old job.
            let startRequestID: UUID?
            if engine.activeRecordingSession == nil {
                guard let id = reservedStartRequestID ?? engine.reserveRecordingStart() else { return }
                guard engine.commitRecordingStartPresentation(id) else {
                    engine.cancelRecordingStartReservation(id)
                    return
                }
                startRequestID = id
            } else {
                // A temporarily lost panel can coexist with a real capture.
                // Restore its controls, then retain the existing stop/cancel path;
                // never assert a new idle reservation over that microphone owner.
                startRequestID = nil
            }
            guard showRecorderPanel(
                reason: "recording start",
                rearmFailureNotification: true
            ) else {
                if let startRequestID { engine.cancelRecordingStartReservation(startRequestID) }
                return
            }
            isRecorderPanelVisible = true
            await engine.toggleRecord(
                modeId: modeId,
                reservedStartRequestID: startRequestID
            )
        }
    }

    /// Genuine Primary double-click: finish the active recording through the
    /// normal transcription pipeline, but select the session's clipboard-only
    /// completion disposition. This never routes through cancel, paste, Return,
    /// or app-specific exact delivery.
    @discardableResult
    func finishRecordingToClipboard(modeId: UUID? = nil) async -> Bool {
        guard let engine,
              isRecorderPanelVisible,
              engine.recordingState.isRecordingOrPaused else {
            return false
        }
        vippLog.notice("finishRecordingToClipboard: genuine Primary double-click")
        return await engine.finishActiveRecordingToClipboard(modeId: modeId)
    }

    /// Genuine Primary quadruple-click: finish through normal Primary paste while
    /// suppressing only this result's configured Return/Enter.
    @discardableResult
    func finishRecordingWithoutAutoSend(modeId: UUID? = nil) async -> Bool {
        guard let engine,
              isRecorderPanelVisible,
              engine.recordingState.isRecordingOrPaused else {
            return false
        }
        vippLog.notice("finishRecordingWithoutAutoSend: genuine Primary quadruple-click")
        return await engine.finishActiveRecordingWithoutAutoSend(modeId: modeId)
    }

    func restoreRecordingPanel() -> Bool {
        guard showRecorderPanel(reason: "recover live recording") else { return false }
        isRecorderPanelVisible = true
        return true
    }

    var recorderCancelTargetID: UUID? {
        isRecorderPanelVisible ? engine?.recorderCancelTargetID : nil
    }

    // The X belongs to the card that was tapped. Never resolve it again
    // against a newer live recording when the main actor resumes.
    func cancelRecorderCard(id: UUID) async {
        await engine?.cancelSession(id: id)
        await dismissRecorderPanel()
    }

    // Shortcuts owns the failure dialog. A successful notification post never
    // proved that the microphone opened. Keep refusal synchronous with the
    // attempt, including during launch, and never queue a toggle for later.
    enum ShortcutRefusal: LocalizedError, Equatable {
        case launching, starting, recording, paused, busy

        var errorDescription: String? {
            switch self {
            case .launching: return String(localized: "Agent Flow is opening. Try again when it’s ready.")
            case .starting: return String(localized: "Agent Flow is already starting a recording.")
            case .recording: return String(localized: "Agent Flow is already recording.")
            case .paused: return String(localized: "Resume or stop the paused recording first.")
            case .busy: return String(localized: "The recorder is busy. Try again when it’s free.")
            }
        }

        static func check(ready: Bool, state: RecordingState, capture: NewChatRecordingCapture,
                          toggle: Bool, followUp: Bool) -> Self? {
            guard ready else { return .launching }
            switch state {
            case .starting: return toggle ? nil : .starting
            case .recording: return toggle ? nil : .recording
            case .paused: return toggle ? nil : .paused
            case .idle: return capture == .idle || (toggle && followUp) ? nil : .busy
            case .transcribing, .enhancing, .busy: return .busy
            }
        }
    }

    func requestShortcutRecording(toggle: Bool) async throws {
        try Task.checkCancellation()
        guard let engine else { throw ShortcutRefusal.launching }
        if let refusal = ShortcutRefusal.check(
            ready: hasCompletedLaunchReset, state: engine.recordingControlState,
            capture: engine.newChatRecordingCapture, toggle: toggle,
            followUp: engine.assistantSession.canSendFollowUp
        ) { throw refusal }
        if toggle {
            // Preserve Toggle’s stop, cancel, follow-up and background-job handling.
            await toggleRecorderPanel()
            return
        }
        // Directional Start must never toggle a different session.
        guard let id = engine.reserveRecordingStart(committedVoice: true) else {
            throw ShortcutRefusal.busy
        }
        await toggleRecorderPanel(reservedStartRequestID: id)
    }

    func stopRecordingFromIntent() {
        guard let engine, case .voice(let id) = engine.newChatRecordingCapture else { return }
        engine.requestVoiceStop(startID: id, sentAt: Date().timeIntervalSince1970)
    }

    func cancelRecordingFromIntent() async {
        guard let engine else { return }
        if let session = engine.activeRecordingSession {
            await cancelRecorderCard(id: session.id)
        } else if let id = engine.primaryMouseCaptureStartID {
            engine.cancelRecordingStartReservation(id)
            await dismissRecorderPanel()
        }
    }

    func dismissRecorderPanel() async {
        guard let engine = engine else { return }

        // ── MULTI-SESSION VISIBILITY GUARD (2026-06-28) ──
        // The pipeline + delivery paths call dismiss when an individual job finishes. In the
        // multi-session world the panel must STAY VISIBLE while ANY session is still in flight
        // (recording or transcribing) OR the assistant is showing a response — otherwise a
        // finishing background job would yank the bar out from under a still-active recording.
        // We only actually hide when there's genuinely nothing left to show.
        let hasSessions = !engine.sessions.isEmpty
        let hasPendingStart = engine.hasPendingRecordingStart
        let hasCaptureOwner = engine.hasActiveCaptureOwner
        let assistantVisible = engine.assistantSession.isVisible
        if RecorderPanelLifecyclePolicy.shouldKeepVisible(
            sessionCount: engine.sessions.count,
            hasPendingStart: hasPendingStart,
            hasCaptureOwner: hasCaptureOwner,
            assistantVisible: assistantVisible,
            hasOutlineFeedback: engine.noPasteOutlineFeedback != nil
        ) {
            vippLog.info("dismissRecorderPanel: SUPPRESSED — sessions=\(engine.sessions.count, privacy: .public) pendingStart=\(hasPendingStart, privacy: .public) captureOwner=\(hasCaptureOwner, privacy: .public) assistantVisible=\(assistantVisible, privacy: .public) (keep bar visible)")
            return
        }

        // VIPPDebug: this is the recorder-bar HIDE site. Logging state here tells us
        // WHY the bar vanished. With the guard above, by here there are no sessions and
        // no assistant, so this is a clean post-delivery dismiss.
        vippLog.info("dismissRecorderPanel: HIDE bar (state=\(String(describing: engine.recordingState), privacy: .public))")

        // Ethan's completion fade is presentation only: no sleep before paste,
        // no retained recording, and no old completion may hide a newer Start.
        // Keep Next owned until the last visible pixels disappear. — GPT-6.1 Sol
        guard panelDismissalID == nil else { return }
        let dismissalID = UUID()
        panelDismissalID = dismissalID
        engine.assistantSession.reset()
        hideRecorderPanel(animated: true) { [weak self] in
            guard let self, self.panelDismissalID == dismissalID else { return }
            self.panelDismissalID = nil
            self.isRecorderPanelVisible = false
        }
    }

    // Force-hide the panel regardless of in-flight sessions. Used by the explicit
    // cancel/reset paths which have already torn the sessions down (or want to).
    private func forceDismissRecorderPanel() async {
        guard let engine = engine else { return }
        vippLog.info("forceDismissRecorderPanel: HIDE bar unconditionally (state=\(String(describing: engine.recordingState), privacy: .public))")
        panelDismissalID = nil
        isRecorderPanelVisible = false
        hideRecorderPanel()
        engine.assistantSession.reset()
    }

    func resetOnLaunch() async {
        switch launchResetState {
        case .complete:
            return
        case .running:
            await withCheckedContinuation { continuation in
                launchResetWaiters.append(continuation)
            }
            return
        case .pending:
            launchResetState = .running
        }

        guard let engine = engine else {
            launchResetState = .pending
            let waiters = launchResetWaiters
            launchResetWaiters.removeAll()
            waiters.forEach { $0.resume() }
            return
        }
        logger.notice("Resetting recording state on launch")
        await engine.resetRecordingSession()
        // resetRecordingSession() empties `sessions`, so the guarded dismiss would hide
        // anyway, but force-hide to be unambiguous on launch.
        await forceDismissRecorderPanel()
        launchResetState = .complete
        let waiters = launchResetWaiters
        launchResetWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    func cancelRecording() async {
        guard let engine = engine else { return }
        // VIPPDebug: explicit cancel site. After Fix above, this should ONLY fire for a
        // genuine user cancel (Esc / close button) or pre-transcription states — NOT
        // from a stray toggle during .transcribing. If you see this while state is
        // .transcribing/.enhancing on a NORMAL dictation, an unintended caller leaked in.
        vippLog.info("cancelRecording: CANCEL requested (state=\(String(describing: engine.recordingState), privacy: .public))")
        await engine.cancelRecording()
        await dismissRecorderPanel()
    }

    // MARK: - Notification Handling

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleToggleRecorderPanelNotification),
            name: .toggleRecorderPanel,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStopRecorderForAudioDeviceLossNotification),
            name: .stopRecorderForAudioDeviceLoss,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDismissRecorderPanelNotification),
            name: .dismissRecorderPanel,
            object: nil
        )
    }

    private func setupDisplayEnvironmentNotifications() {
        observeDisplayEnvironmentNotification(
            center: .default,
            name: NSApplication.didChangeScreenParametersNotification
        )

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ] {
            observeDisplayEnvironmentNotification(
                center: workspaceCenter,
                name: name
            )
        }
    }

    private func observeDisplayEnvironmentNotification(
        center: NotificationCenter,
        name: Notification.Name
    ) {
        let observer = center.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            // NSWorkspace delivery is not expressed as actor isolation in its API.
            // Queue on the main run loop and make the MainActor hop explicit so Swift 6
            // cannot enter AppKit window code through an off-actor selector thunk.
            Task { @MainActor in
                self?.handleRecorderDisplayEnvironmentChange(notification)
            }
        }
        displayEnvironmentObservers.append(observer)
    }

    private func handleRecorderDisplayEnvironmentChange(_ notification: Notification) {
        guard panelDismissalID == nil else { return }
        guard RecorderPanelPresentationPolicy.shouldRemirror(
            isLogicallyVisible: isRecorderPanelVisible
        ) else { return }

        // Physical display state is authoritative while the HUD owns recorder
        // controls. Re-run the idempotent nonactivating presentation on every relevant
        // system event so a wake, unplug, or rearrangement cannot require a second
        // recording to repair the black bar.
        _ = showRecorderPanel(reason: notification.name.rawValue)
    }

    @objc public func handleToggleRecorderPanelNotification() {
        Task {
            do { try await requestShortcutRecording(toggle: true) }
            catch let reason as ShortcutRefusal {
                NotificationManager.shared.showBlockedStartHint(reason.localizedDescription)
            } catch { /* Cancelled before dispatch. */ }
        }
    }

    @objc public func handleDismissRecorderPanelNotification() {
        // Hide is presentation-only, just like a completed paste. The
        // existing visibility guard protects pending, live and paused work.
        Task { @MainActor in await dismissRecorderPanel() }
    }

    @objc public func handleStopRecorderForAudioDeviceLossNotification() {
        guard let session = engine?.activeRecordingSession else { return }
        let startID = session.startID
        Task { @MainActor in
            guard let engine, engine.activeRecordingSession === session,
                  session.startID == startID, !session.shouldCancel else { return }
            switch engine.recordingState {
            case .recording, .paused:
                // Preserve the old device-loss contract: finish the captured audio as
                // a normal Primary current-input result, but never let a delayed event
                // toggle from idle into an unintended new recording.
                await engine.toggleRecord(
                    stopPasteDestination: .primaryCurrentInput
                )
            case .starting:
                // No stable capture exists to finalize yet; safely retain/cancel any
                // partial startup state rather than waiting forever for a vanished mic.
                await cancelRecorderCard(id: session.id)
            case .idle, .transcribing, .enhancing, .busy:
                vippLog.info("audio device loss: explicit stop ignored because no live capture owns the microphone")
            }
        }
    }
}
