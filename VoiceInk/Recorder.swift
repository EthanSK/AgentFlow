// Coordinates microphone capture, pause/resume and recording-owned media work.
// The HUD reads one bounded audio meter; delivery stays with VoiceInkEngine. — GPT-6.1 Sol
import Foundation
import AVFoundation
import CoreAudio
import os
import AppKit

enum RecordingStopPlaybackDisposition: Equatable {
    case restoreOwnedPlayback
    case preserveCurrentPlayback
}

/// Raise only the short hardware interactions the user is waiting for. Keep the
/// same serial queue and its idle preparation priority: promotion must not race a
/// previous stop, bypass playback/microphone guards, or make maintenance realtime.
/// QoS is a scheduling request, not a zero-latency or foreground-focus guarantee.
enum RecorderWorkPriority {
    static let idleHardware = DispatchQoS.userInitiated
    static let captureInteraction = DispatchQoS.userInteractive
    static let interactionFlags: DispatchWorkItemFlags = .enforceQoS
}

/// Keeps the recording-start safety boundary executable rather than relying only
/// on source ordering. AUHAL must not open until the recording's bounded media
/// pause/join has settled; the start sound marks that boundary for the user.
@MainActor
enum RecordingCaptureStartupSequencer {
    static func run(
        waitForMediaPause: () async -> Void,
        mediaSettled: () -> Void,
        startHardware: () async throws -> Void
    ) async rethrows {
        await waitForMediaPause()
        mediaSettled()
        try await startHardware()
    }
}

@MainActor
class Recorder: NSObject, ObservableObject {
    private var recorder: CoreAudioRecorder?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "Recorder")
    private let deviceManager = AudioDeviceManager.shared
    private var deviceSwitchObserver: NSObjectProtocol?
    private var audioDeviceChangedObserver: NSObjectProtocol?
    private var audioHardwareRouteObserver: AudioHardwareRouteObserver?
    private var captureRefreshTask: Task<Void, Never>?
    // Re-prepares the AUHAL after a system wake. See setupWakeObserver for the why.
    private var wakeObserver: NSObjectProtocol?
    private var isReconfiguring = false
    let inputDeviceState = RecorderInputDeviceState()
    private let mediaController = MediaController.shared
    private let playbackController = PlaybackController.shared
    @Published var audioMeter = AudioMeter.silent
    let wandLevelRelay = WandRecordingLevelRelay()
    /// The single authoritative recent-sound history that every mirrored Mini/Notch
    /// waveform draws from, via `audioMeter`. Fixed size whatever the recording length.
    /// — Claude Opus 5.5
    private var levelHistory = MicrophoneLevelHistory()
    private var spectrum: MicrophoneSpectrum?
    // The waveform only needs a gesture's colour and time, never the highlight or
    // screenshot. All mirrors share the existing 33 ms meter tick. — GPT-6.3 Astra
    private var waveformRefreshEnd: Date?
    private var waveformPulses = RecorderWaveformPulses()

    /// The colour and its final redraw share one time source. Native panel
    /// tests can hold it still while the view finishes layout. — GPT-6.3 Astra
    var waveformFrameDate: Date { .now }

    /// Lets the meter tick colour the sound it is measuring, so those words keep the colour
    /// as they move left, and keeps silence redrawing until the live colour has faded.
    /// This never changes what is recorded or sent. — GPT-6.3 Astra; Claude Opus 5.6
    func showWaveformPulse(_ pulse: RecorderContextAcceptancePulse?, reducedMotion: Bool) {
        waveformPulses.show(pulse, reducedMotion: reducedMotion)
        guard let pulse else { return }
        let end = pulse.startedAt.addingTimeInterval(RecorderWaveformTint.duration)
        guard end > waveformFrameDate, end > (waveformRefreshEnd ?? .distantPast) else { return }
        waveformRefreshEnd = end
    }

    private var audioMeterUpdateTimer: DispatchSourceTimer?
    /// Idle preparation stays below UI work; Start/first enable/Resume explicitly
    /// request interactive scheduling on this same FIFO hardware queue.
    private let audioSetupQueue = DispatchQueue(label: "com.prakashjoshipax.voiceink.audioSetup", qos: RecorderWorkPriority.idleHardware)
    private var audioMuteTask: Task<Void, Never>?
    private var mediaPauseTask: Task<Void, Never>?
    private var audioRestorationTask: Task<Void, Never>?
    private var recordingMediaPauseLease: RecordingMediaPauseLease?
    private final class VoiceMuteCapture {
        let preparation: Task<ChatGPTVoiceCaptureMuteLease?, Never>
        var restoration: Task<Void, Never>?

        init(preparation: Task<ChatGPTVoiceCaptureMuteLease?, Never>) {
            self.preparation = preparation
        }
    }

    private var voiceMuteCapture: VoiceMuteCapture?
    private var latestVoiceRestoration: Task<Void, Never>?
    let recordingActivity = RecordingActivityNotifier()
    private var videoPlaybackCaptureOwner: UUID?
    private var captureActivityStarted = false
    private var keyboardStartAwaitingCapture: URL?

    /// Audio chunk callback for streaming. Can be updated while recording;
    /// changes are forwarded to the live CoreAudioRecorder.
    private var audioChunkGeneration: UInt64 = 0
    private var activeHardwareStopCount = 0
    var onAudioChunk: ((_ data: Data) -> Void)? {
        didSet {
            audioChunkGeneration &+= 1
            // A rapid recording B can reserve its callback while recording A is still
            // stopping on the hardware queue. Do not route A's final PCM into B; B's
            // queued start installs its own captured callback at the exact AUHAL boundary.
            if activeHardwareStopCount == 0 {
                recorder?.onAudioChunk = onAudioChunk
            }
        }
    }
    
    enum RecorderError: Error {
        case couldNotStartRecording
    }
    
    override init() {
        super.init()
        setupDeviceSwitchObserver()
        setupAudioDeviceChangedObserver()
        audioHardwareRouteObserver = AudioHardwareRouteObserver { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scheduleCaptureRefresh(reason: "system-audio-route-changed")
                // Only a source explicitly following System Default may switch
                // a healthy open capture after a default-input route change.
                // Output-only changes still leave the chosen microphone alone.
                self.deviceManager.objectWillChange.send()
                await self.followSystemDefaultRecordingInput()
            }
        }
        setupWakeObserver()
        schedulePrepareForCurrentDevice(reason: "init")
    }

    /// Re-prepare the capture hardware after the Mac wakes from sleep.
    ///
    /// ── WHY (clipped-start-of-speech half of the idle-miss bug) ───────────────────
    /// The AUHAL is prepared once at init (and on device changes) but NOT after a wake.
    /// After a long idle period / system sleep the input device can go cold or its AUHAL
    /// state can be torn down, so the FIRST recording cold-starts the unit and the first
    /// few hundred ms of speech are lost (there is no pre-roll ring buffer). Ethan's
    /// report: "there's no buffer — it just misses the start." Re-preparing on wake keeps
    /// the unit warm so the first post-wake press captures from the very first word.
    private func setupWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Don't disturb an in-progress recording; prepare() also early-returns if
                // recording, and scheduleCaptureRefresh defers hardware work until capture stops.
                self.scheduleCaptureRefresh(reason: "wake")
            }
        }
    }

    private func setupDeviceSwitchObserver() {
        deviceSwitchObserver = NotificationCenter.default.addObserver(
            forName: .audioDeviceSwitchRequired,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task {
                guard let self else { return }
                if await self.handleDeviceSwitchRequired(notification) {
                    await self.followSystemDefaultRecordingInput()
                }
            }
        }
    }

    private func setupAudioDeviceChangedObserver() {
        audioDeviceChangedObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("AudioDeviceChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scheduleCaptureRefresh(reason: "device-changed")
            }
        }
    }

    private func makeCoreAudioRecorder() -> CoreAudioRecorder {
        CoreAudioRecorder(onPreparedInputFormatChanged: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scheduleCaptureRefresh(reason: "input-format-changed", invalidate: false)
                guard !self.deviceManager.isRecordingActive else {
                    // A format notification is advisory during capture. Tearing down AUHAL here
                    // would truncate the open WAV and realtime stream; stopRecording performs the
                    // deferred rebuild immediately after it closes that recording's input gate.
                    self.logger.notice("Selected-device input format changed during capture; reprepare deferred until stop")
                    return
                }
            }
        }, onCaptureChanged: { capturing in
            CircleMicrophone.shared.changed(capturing)
            // First in, first out: pause and resume can't swap places on the way.
            DispatchQueue.main.async { WandRecordingFire.shared.captureChanged(capturing) }
        })
    }

    /// The HUD's input selector uses the existing serial, file-preserving hardware
    /// switch. The confirmed choice is temporary for this capture; an old switch
    /// completion cannot select a microphone for a newer recording.
    func selectInputDevice(_ source: MicrophoneSourceSelection, for captureID: UUID?) async {
        guard let captureID, inputDeviceState.captureID == captureID,
              inputDeviceState.isReady, !isReconfiguring,
              let device = deviceManager.resolveRecordingInput(source) else { return }
        // Choosing System Default can change the intent without changing hardware.
        // Keep the current WAV/stream intact when that microphone is already open.
        let switched: Bool
        if inputDeviceState.device?.uid == device.uid {
            switched = true
        } else {
            switched = await handleDeviceSwitchRequired(Notification(
                name: .audioDeviceSwitchRequired, object: nil,
                userInfo: ["newDeviceID": device.id, "expectedDeviceUID": device.uid]
            ))
        }
        guard switched, inputDeviceState.captureID == captureID else { return }
        deviceManager.confirmRecordingInputSelection(source, deviceID: device.id)
        logger.notice("Recording input choice confirmed scope=current-capture followsSystemDefault=\(source == .systemDefault, privacy: .public) deviceID=\(device.id, privacy: .public)")
        // A new default may arrive during the serial hardware switch. Reconcile
        // that actual route change after confirmation, without a timer or polling.
        await followSystemDefaultRecordingInput()
    }

    private func followSystemDefaultRecordingInput() async {
        guard deviceManager.isRecordingActive, !isReconfiguring,
              deviceManager.recordingInputSource == .systemDefault,
              let captureID = inputDeviceState.captureID, inputDeviceState.isReady,
              let target = deviceManager.resolveRecordingInput(.systemDefault),
              inputDeviceState.device?.uid != target.uid else { return }
        await selectInputDevice(.systemDefault, for: captureID)
    }

    @discardableResult
    private func handleDeviceSwitchRequired(_ notification: Notification) async -> Bool {
        guard !isReconfiguring else { return false }
        guard let recorder = recorder else { return false }
        guard let userInfo = notification.userInfo,
              let newDeviceID = userInfo["newDeviceID"] as? AudioDeviceID else {
            logger.error("Device switch notification missing newDeviceID")
            return false
        }
        let captureID = inputDeviceState.captureID
        let expectedDeviceUID = userInfo["expectedDeviceUID"] as? String

        // Prevent concurrent device switches and handleDeviceChange() interference
        isReconfiguring = true
        inputDeviceState.beginSwitch(for: captureID)
        defer {
            isReconfiguring = false
            inputDeviceState.finishSwitch(for: captureID)
        }

        logger.notice("🎙️ Device switch required: switching to device \(newDeviceID, privacy: .public)")

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                audioSetupQueue.async {
                    do {
                        try recorder.switchDevice(to: newDeviceID, expectedUID: expectedDeviceUID)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            guard inputDeviceState.confirmDevice(
                deviceManager.recordingInputDeviceSnapshot(for: newDeviceID), for: captureID
            ) else { return false }
            deviceManager.confirmRecordingDevice(id: newDeviceID)

            // Notify user about the switch
            if let deviceName = deviceManager.availableDevices.first(where: { $0.id == newDeviceID })?.name {
                await MainActor.run {
                    NotificationManager.shared.showNotification(
                        title: String(format: String(localized: "Switched to: %@"), deviceName),
                        type: .info
                    )
                }
            }

            logger.notice("🎙️ Successfully switched recording to device \(newDeviceID, privacy: .public)")
            return true
        } catch {
            logger.error("❌ Failed to switch device: \(error, privacy: .public)")

            // A hardware reconfiguration failure still takes the existing safe stop;
            // the pre-write UID rejection below leaves the old input untouched. — GPT-6.1 Sol
            if captureID != nil, inputDeviceState.captureID == captureID {
                if expectedDeviceUID != nil,
                   let deviceError = error as? CoreAudioRecorderError,
                   case .deviceNotAvailable = deviceError {
                    // This UID guard runs before any hardware write. An expired menu
                    // choice must not stop the microphone that is still working.
                    // — GPT-6.1 Sol
                    NotificationManager.shared.showNotification(title: error.localizedDescription, type: .error)
                } else {
                    await handleRecordingError(error)
                }
            }
            return false
        }
    }

    // Ethan's “first thing” at Start queues only Voice work. Journal, media,
    // HUD and AUHAL remain independent of Voice discovery and readback.
    // Found and fixed by GPT-6.2 Sol.
    func beginVoiceMuteCapture() {
        let previousRestoration = latestVoiceRestoration
        let acceptedUptime = ProcessInfo.processInfo.systemUptime
        let preparation = Task<ChatGPTVoiceCaptureMuteLease?, Never>.detached(priority: .userInitiated) { [logger] in
            // Order lease reservations, never await the previous AX restore.
            await previousRestoration?.value
            guard !Task.isCancelled else { return nil }
            let lease = await ChatGPTVoiceCaptureMuteCoordinator.shared.prepareForCapture()
            logger.notice("Voice capture Start acceptedUptime=\(acceptedUptime, privacy: .public) lease=\(lease.id, privacy: .public)")
            return lease
        }
        voiceMuteCapture = VoiceMuteCapture(preparation: preparation)
    }

    // Ethan wants to talk to Voice on Stop. The existing real microphone tail
    // still writes PCM, while this exact capture relinquishes its Voice lease.
    // Found and fixed by GPT-6.2 Sol.
    func requestVoiceRestoration() {
        guard let capture = voiceMuteCapture, capture.restoration == nil else { return }
        let acceptedUptime = ProcessInfo.processInfo.systemUptime
        capture.preparation.cancel()
        let restoration = Task.detached(priority: .userInitiated) { [logger, preparation = capture.preparation] in
            guard let lease = await preparation.value else { return }
            await ChatGPTVoiceCaptureMuteCoordinator.shared.releaseCapture(lease, keepPairedUntilHardwareStops: true)
            logger.notice("Voice capture Stop acceptedUptime=\(acceptedUptime, privacy: .public) lease=\(lease.id, privacy: .public)")
        }
        capture.restoration = restoration
        latestVoiceRestoration = restoration
    }

    func startRecording(toOutputFile url: URL, initiallyPaused: Bool = false,
                        startRequestID: UUID
    ) async throws -> RecordingInputDeviceSnapshot? {
        videoPlaybackCaptureOwner = startRequestID
        let inputSelectionCaptureID = inputDeviceState.beginCapture()
        // The idle refresh delay coalesces hardware notifications, never a user's Start press.
        // Invalidation already reached CoreAudioRecorder, so prepare() below rebuilds immediately
        // if Start beats the warm-refresh timer.
        captureRefreshTask?.cancel()
        captureRefreshTask = nil
        let currentDeviceID = deviceManager.beginRecordingInputSelection()

        if initiallyPaused {
            stopAudioMeter()
            resetAudioMeter()
            let core = recorder ?? makeCoreAudioRecorder()
            recorder = core
            let deviceID = currentDeviceID
            let callback = onAudioChunk
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                audioSetupQueue.async(qos: RecorderWorkPriority.captureInteraction, flags: RecorderWorkPriority.interactionFlags) {
                    do {
                        core.onAudioChunk = callback
                        try core.startRecording(toOutputFile: url, deviceID: deviceID, initiallyPaused: true)
                        continuation.resume()
                    } catch { continuation.resume(throwing: error) }
                }
            }
            keyboardStartAwaitingCapture = url
            inputDeviceState.confirmDevice(deviceManager.recordingInputDeviceSnapshot(for: deviceID),
                for: inputSelectionCaptureID)
            // No chime, output mute, media lease or YouTube notification before
            // explicit microphone enable. A typed finish must not resume media.
            return nil
        }

        // Bind History metadata to the same numeric device ID passed to AUHAL. Never read the
        // system default again after startup: it may change while this recording transcribes.
        let inputDeviceSnapshot = deviceManager.recordingInputDeviceSnapshot(for: currentDeviceID)
        let lastDeviceID = UserDefaults.standard.string(forKey: "lastUsedMicrophoneDeviceID")
        if String(currentDeviceID) != lastDeviceID {
            if let deviceName = deviceManager.availableDevices.first(where: { $0.id == currentDeviceID })?.name {
                NotificationManager.shared.showNotification(
                    title: String(format: String(localized: "Using: %@"), deviceName),
                    type: .info
                )
            }
        }
        UserDefaults.standard.set(String(currentDeviceID), forKey: "lastUsedMicrophoneDeviceID")

        let deviceID = currentDeviceID

        audioRestorationTask?.cancel()
        audioRestorationTask = nil
        audioMeterUpdateTimer?.cancel()
        muteSystemAudio()

        let coreAudioRecorder = recorder ?? makeCoreAudioRecorder()
        let callbackForThisStart = onAudioChunk
        recorder = coreAudioRecorder

        // Reserve playback ownership at the synchronous start-intent boundary,
        // before waiting for ChatGPT mute or AUHAL. A rapid recording B must be
        // able to cancel/transfer A's earned resume before media starts playing
        // into B's microphone. The bounded pause task runs concurrently and the
        // catch path below settles it through the same stop/finish lease path.
        let mediaPauseLease = playbackController.beginRecordingPause()
        recordingMediaPauseLease = mediaPauseLease
        if mediaPauseLease.requestsPause {
            pauseMedia(for: mediaPauseLease)
        }
        let startupMediaPauseTask = mediaPauseTask

        do {
            let voiceCapture = voiceMuteCapture

            // The media task began concurrently with the listener preflight, but
            // it must settle before AUHAL opens. In the common external-output
            // case it is an immediate no-op. On built-in speakers this prevents
            // Spotify bleed at the start of the WAV; for rapid recordings
            // it also joins any predecessor Play and re-pauses before capture.
            try await RecordingCaptureStartupSequencer.run(
                waitForMediaPause: {
                    await startupMediaPauseTask?.value
                },
                mediaSettled: {
                    SoundManager.shared.playStartSound(for: url)
                },
                startHardware: {
                    // Offload hardware start to avoid shortcut lag.
                    let startedAt: Date
                    do {
                        startedAt = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Date, Error>) in
                            audioSetupQueue.async(qos: RecorderWorkPriority.captureInteraction, flags: RecorderWorkPriority.interactionFlags) {
                                do {
                                    // Install this recording's callback only after every prior queued
                                    // stop has closed its input gate. MainActor assignment earlier can
                                    // otherwise send the old recording's tail into the new session.
                                    coreAudioRecorder.onAudioChunk = callbackForThisStart
                                    try coreAudioRecorder.startRecording(toOutputFile: url, deviceID: deviceID)
                                    continuation.resume(returning: Date())
                                } catch {
                                    continuation.resume(throwing: error)
                                }
                            }
                        }
                    } catch {
                        if let muteLease = await voiceCapture?.preparation.value {
                            await ChatGPTVoiceCaptureMuteCoordinator.shared.captureAborted(muteLease, endPairedCapture: true)
                        }
                        throw error
                    }
                    if let muteLease = await voiceCapture?.preparation.value {
                        logger.notice("Voice capture PCM file=\(url.lastPathComponent, privacy: .public) lease=\(muteLease.id, privacy: .public)")
                        await ChatGPTVoiceCaptureMuteCoordinator.shared.captureStarted(muteLease, at: startedAt)
                    }
                }
            )

            startAudioMeterTimer()
            captureActivityStarted = true
            recordingActivity.captureStarted()
            inputDeviceState.confirmDevice(inputDeviceSnapshot, for: inputSelectionCaptureID)
            if let inputDeviceSnapshot {
                logger.notice("Recording input captured name=\(inputDeviceSnapshot.name, privacy: .public) uid=\(inputDeviceSnapshot.uid, privacy: .public) file=\(url.lastPathComponent, privacy: .public)")
            } else {
                logger.warning("Recording started without resolvable input-device metadata deviceID=\(deviceID, privacy: .public) file=\(url.lastPathComponent, privacy: .public)")
            }
            return inputDeviceSnapshot
        } catch {
            logger.error("Failed to start recording deviceID=\(deviceID, privacy: .public) file=\(url.lastPathComponent, privacy: .public) error=\(error, privacy: .public)")
            // VoiceInkEngine is the sole caller and owns the session's failure
            // teardown. It revalidates the start token and current microphone
            // owner before stopping shared capture. An unconditional second stop
            // here could arrive after A was canceled and B opened its own WAV.
            // CoreAudioRecorder already closes its unusable local hardware on
            // failure; leave media/HUD/History cleanup to the owning engine start.
            throw error
        }
    }

    /// Explicit first microphone enable for a keyboard-started session. Only this
    /// first capture owns a new media episode; ordinary resume remains untouched.
    func enableMicrophoneCapture() async throws {
        guard let url = keyboardStartAwaitingCapture else { try await resumeRecording(); return }
        beginVoiceMuteCapture()
        let videoPlaybackOwner = videoPlaybackCaptureOwner
        if let videoPlaybackOwner { recordingActivity.beginVideoPause(for: videoPlaybackOwner) }
        let lease = playbackController.beginRecordingPause()
        recordingMediaPauseLease = lease
        if lease.requestsPause { pauseMedia(for: lease) }
        await mediaPauseTask?.value
        do {
            try await resumeRecording()
        } catch {
            if let videoPlaybackOwner { recordingActivity.finishVideoPause(for: videoPlaybackOwner) }
            recordingMediaPauseLease = nil
            playbackController.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
            throw error
        }
        keyboardStartAwaitingCapture = nil
        captureActivityStarted = true
        SoundManager.shared.playStartSound(for: url)
        recordingActivity.captureStarted()
    }

    /// Temporarily releases the microphone while preserving this recording's open
    /// WAV and realtime transcription session.
    ///
    /// Playback deliberately remains untouched. Recording start and final stop own
    /// one media/YouTube-helper pause-resume episode; capture pause/resume must not
    /// manufacture extra lifecycle edges that start or stop media Ethan controls.
    /// We still lift VoiceInk++'s optional system-output mute while capture is paused.
    func pauseRecording() async throws {
        guard let currentRecorder = recorder else {
            throw CoreAudioRecorderError.audioUnitNotInitialized
        }
        audioMuteTask?.cancel()
        audioMuteTask = nil
        let pendingMediaPause = mediaPauseTask
        mediaPauseTask = nil
        pendingMediaPause?.cancel()
        stopAudioMeter()

        let voiceCapture = voiceMuteCapture
        let stoppedAt: Date
        do {
            stoppedAt = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Date, Error>) in
                audioSetupQueue.async {
                    do {
                        try currentRecorder.pauseRecording()
                        continuation.resume(returning: Date())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch {
            // The microphone pause failed, so capture is still live. Settle the
            // canceled best-effort command before reserving a replacement; this
            // keeps exact media ownership ordered without ever putting it ahead
            // of the attempted hardware boundary.
            await pendingMediaPause?.value
            // Capture is still live when the hardware pause fails, so restore the
            // meter and leave media suppression paired with the active recording.
            startAudioMeterTimer()
            muteSystemAudio()
            if let recordingMediaPauseLease {
                pauseMedia(for: recordingMediaPauseLease)
            }
            throw error
        }

        // Pause can fail, so relinquish Voice at successful hardware pause.
        if voiceMuteCapture === voiceCapture {
            requestVoiceRestoration()
            voiceMuteCapture = nil
        }
        if let muteLease = await voiceCapture?.preparation.value {
            await ChatGPTVoiceCaptureMuteCoordinator.shared.captureStopped(
                muteLease, at: stoppedAt, reason: "paused", endPairedCapture: true
            )
        }

        // Join any media command that crossed its irreversible boundary.
        await pendingMediaPause?.value
        resetAudioMeter()
        audioRestorationTask?.cancel()
        audioRestorationTask = Task {
            guard !Task.isCancelled else { return }
            await mediaController.unmuteSystemAudio()
        }
        logger.info("Recording capture paused; WAV/realtime session remain open and playback is unchanged")
    }

    /// Continues capture into the same WAV/realtime session without changing media
    /// playback or notifying the YouTube helper. The optional output mute is restored
    /// so manually controlled playback is not recorded through the microphone.
    func resumeRecording() async throws {
        audioRestorationTask?.cancel()
        audioRestorationTask = nil

        if voiceMuteCapture == nil, recorder != nil { beginVoiceMuteCapture() }
        let voiceCapture = voiceMuteCapture
        let startedAt: Date
        do {
            guard let currentRecorder = recorder else {
                throw CoreAudioRecorderError.audioUnitNotInitialized
            }
            startedAt = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Date, Error>) in
                audioSetupQueue.async(qos: RecorderWorkPriority.captureInteraction, flags: RecorderWorkPriority.interactionFlags) {
                    do {
                        try currentRecorder.resumeRecording()
                        continuation.resume(returning: Date())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch {
            if voiceMuteCapture === voiceCapture {
                requestVoiceRestoration()
                voiceMuteCapture = nil
            }
            if let muteLease = await voiceCapture?.preparation.value {
                await ChatGPTVoiceCaptureMuteCoordinator.shared.captureAborted(muteLease, endPairedCapture: true)
            }
            throw error
        }

        if let muteLease = await voiceCapture?.preparation.value {
            await ChatGPTVoiceCaptureMuteCoordinator.shared.captureStarted(muteLease, at: startedAt)
        }
        startAudioMeterTimer()
        muteSystemAudio()
        logger.info("Recording capture resumed into the existing WAV/realtime session; playback is unchanged")
    }

    func stopRecording(
        playbackDisposition: RecordingStopPlaybackDisposition = .restoreOwnedPlayback
    ) async {
        // Normal Stop queued this at acceptance. Cancel, errors and teardown
        // can still reach the hardware path without that boundary.
        let voiceCapture = voiceMuteCapture
        requestVoiceRestoration()
        voiceMuteCapture = nil
        // An accepted Stop has already released the browser. Errors and other
        // teardown paths can still own the pause. Only finish this capture's ID
        // so an old hardware stop cannot resume a newer reservation's video.
        if let videoPlaybackCaptureOwner {
            recordingActivity.finishVideoPause(for: videoPlaybackCaptureOwner, disposition: playbackDisposition)
        }
        videoPlaybackCaptureOwner = nil
        inputDeviceState.endCapture()
        audioMuteTask?.cancel()
        audioMuteTask = nil
        let pendingMediaPause = mediaPauseTask
        mediaPauseTask = nil
        pendingMediaPause?.cancel()
        stopAudioMeter()
        let mediaPauseLease = recordingMediaPauseLease
        recordingMediaPauseLease = nil
        let shouldFinishCaptureActivity = captureActivityStarted
        captureActivityStarted = false
        keyboardStartAwaitingCapture = nil

        // Capture current recorder to stop it on the serial hardware queue.
        let currentRecorder = self.recorder
        let hardwareLogger = logger
        let callbackGenerationAtStop = audioChunkGeneration
        activeHardwareStopCount += 1

        let stoppedAt = await withCheckedContinuation { continuation in
            audioSetupQueue.async {
                currentRecorder?.stopRecording()
                let stoppedAt = Date()
                if let currentRecorder,
                   currentRecorder.hasInvalidatedPreparedInputFormat,
                   currentRecorder.currentDevice != 0 {
                    // The active recording is fully closed before rebuilding. Keeping this on the
                    // serial hardware queue also prevents a rapid successor start from overtaking
                    // the refresh and inheriting the stale same-device format.
                    do {
                        try currentRecorder.prepare(deviceID: currentRecorder.currentDevice)
                        hardwareLogger.notice("Reprepared selected input after deferred format change deviceID=\(currentRecorder.currentDevice, privacy: .public)")
                    } catch {
                        hardwareLogger.warning("Deferred selected-input format reprepare failed deviceID=\(currentRecorder.currentDevice, privacy: .public) error=\(error, privacy: .public)")
                    }
                }
                currentRecorder?.onAudioChunk = nil
                continuation.resume(returning: stoppedAt)
            }
        }

        // Clear only after AUHAL's input gate is closed, so every final PCM buffer written
        // to the WAV also reaches realtime. A rapid newer recording can set its callback
        // while this MainActor method awaits the hardware queue; the generation check keeps
        // this older stop from clearing that new owner.
        if audioChunkGeneration == callbackGenerationAtStop {
            onAudioChunk = nil
        }
        activeHardwareStopCount = max(0, activeHardwareStopCount - 1)
        if activeHardwareStopCount == 0 {
            recorder?.onAudioChunk = onAudioChunk
        }

        // The actual PCM end still belongs to the finished capture, even if Voice
        // restoration already finished during its tail.
        if let muteLease = await voiceCapture?.preparation.value {
            await ChatGPTVoiceCaptureMuteCoordinator.shared.captureStopped(
                muteLease, at: stoppedAt, reason: "stopped", endPairedCapture: true
            )
        }

        // AUHAL is closed before this await. The controller checks cancellation
        // before an untouched media command, but completes bounded verification
        // after an irreversible command has begun. Joining here prevents a late
        // unowned pause without extending capture or letting a rapid successor
        // enqueue its start ahead of this recording's stop.
        await pendingMediaPause?.value

        resetAudioMeter()

        // Playback owns its own recording-scoped lease and delayed resume. Never
        // hide that work inside audioRestorationTask: a rapid recording must cancel
        // only a pending system-output unmute, while a built-in-speaker successor
        // transfers the paused source and an external-output successor lets it play.
        playbackController.finishRecordingPause(
            mediaPauseLease,
            playbackDisposition: playbackDisposition
        )

        audioRestorationTask?.cancel()
        if shouldFinishCaptureActivity || mediaPauseLease != nil || voiceCapture != nil {
            audioRestorationTask = Task {
                guard !Task.isCancelled else { return }
                await mediaController.unmuteSystemAudio()
            }
        }

        if shouldFinishCaptureActivity {
            recordingActivity.captureStopped(disposition: playbackDisposition)
        }

        // An older stop must leave a successor's temporary microphone choice alone.
        if inputDeviceState.captureID == nil { deviceManager.isRecordingActive = false }
        if captureRefreshTask != nil {
            scheduleCaptureRefresh(reason: "deferred-audio-route-change", invalidate: false)
        }
    }

    private func muteSystemAudio() {
        audioMuteTask?.cancel()
        audioMuteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            _ = await self.mediaController.muteSystemAudio()
        }
    }

    private func pauseMedia(for lease: RecordingMediaPauseLease) {
        mediaPauseTask?.cancel()
        mediaPauseTask = Task { [weak self] in
            guard let self else { return }
            // Do not return merely because this task was canceled: the controller
            // must first join any predecessor resume and activate this lease. It
            // checks cancellation immediately before issuing a new pause command.
            await self.playbackController.pauseMedia(for: lease)
        }
    }

    private func handleRecordingError(_ error: Error) async {
        logger.error("❌ Recording error occurred: \(error, privacy: .public)")

        // Stop the recording
        await stopRecording()

        // Notify the user about the recording failure
        await MainActor.run {
            NotificationManager.shared.showNotification(
                title: String(format: String(localized: "Recording Failed: %@"), error.localizedDescription),
                type: .error
            )
        }
    }

    private func startAudioMeterTimer() {
        stopAudioMeter()
        // Each capture run (start, resume, or a failed pause that keeps capturing) begins
        // with an empty history, so the bars never join sound across a pause gap or show a
        // previous recording whose stop is still finishing. Audio captured since the
        // hardware started stays in CoreAudioRecorder's accumulator and reaches the first
        // tick. — Claude Opus 5.5
        resetAudioMeter()
        if SpectrumPreference.enabled(), let analyzer = MicrophoneSpectrum() {
            spectrum = analyzer
            levelHistory = MicrophoneLevelHistory(style: .spectrumTrail)
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Thirty reads per second keep the newest bar within one display frame of the
        // voice and keep three mirrored SwiftUI panels from consuming a main-thread update
        // every 17 ms. This tick is the waveform's only update cadence. It does not set
        // the scroll speed: that comes from how much audio each read actually captured.
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            self?.updateAudioMeter()
        }
        timer.resume()
        audioMeterUpdateTimer = timer
    }

    private func stopAudioMeter() {
        audioMeterUpdateTimer?.cancel()
        audioMeterUpdateTimer = nil
        waveformRefreshEnd = nil
        waveformPulses = RecorderWaveformPulses()
    }

    private func resetAudioMeter() {
        // A's stop/pause can finish its media await after B has started its meter.
        // An active timer owns B's display; A must not erase its measured history.
        // startAudioMeterTimer first clears the old timer, so its own reset still runs.
        // Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
        guard audioMeterUpdateTimer == nil else { return }
        levelHistory = MicrophoneLevelHistory()
        spectrum = nil
        audioMeter = .silent
    }

    private func scheduleCaptureRefresh(reason: String, invalidate: Bool = true) {
        if invalidate {
            recorder?.invalidatePreparedCapture()
        }
        captureRefreshTask?.cancel()
        captureRefreshTask = Task { @MainActor [weak self] in
            // Device removal, output fallback and stream-format callbacks arrive in a burst.
            // Prepare only after that burst settles, but keep invalidation immediate and sticky.
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            guard !self.deviceManager.isRecordingActive else {
                // Keep the task marker until stop reschedules it. Never stop/rebuild a healthy
                // active or paused capture just because the output route changed.
                self.logger.notice("Audio route refresh deferred until capture stops reason=\(reason, privacy: .public)")
                return
            }
            self.captureRefreshTask = nil
            self.schedulePrepareForCurrentDevice(reason: reason)
        }
    }

    private func schedulePrepareForCurrentDevice(reason: String) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return
        }

        let deviceID = deviceManager.getCurrentDevice()
        guard deviceID != 0 else {
            let currentRecorder = recorder
            audioSetupQueue.async {
                guard currentRecorder?.isCurrentlyRecording != true else { return }
                currentRecorder?.teardown()
            }
            return
        }

        let coreAudioRecorder = recorder ?? makeCoreAudioRecorder()
        coreAudioRecorder.onAudioChunk = onAudioChunk
        recorder = coreAudioRecorder

        audioSetupQueue.async { [logger] in
            do {
                try coreAudioRecorder.prepare(deviceID: deviceID)
                logger.notice("Recorder capture prepared reason=\(reason, privacy: .public) deviceID=\(deviceID, privacy: .public)")
            } catch {
                logger.warning("Recorder prepare failed reason=\(reason, privacy: .public) deviceID=\(deviceID, privacy: .public) error=\(error, privacy: .public)")
            }
        }
    }

    /// Moves everything captured since the previous tick into the shared history and
    /// publishes what the waveform should draw.
    ///
    /// Both halves of the recorder's waveform come from this one tick: the loudness history
    /// that moves left and, unless it is turned off, the spectrum of the sound now. With
    /// it off the meter is exactly the original history. — GPT-6.3 Astra; Claude Opus 5.6
    private func updateAudioMeter() {
        // Equal frames and missing buffers normally publish nothing. During a
        // short colour fade, refresh the status row through the first untinted
        // tick too. Never manufacture a different sound level or run a second timer.
        var published = false
        defer {
            if let until = waveformRefreshEnd {
                if waveformFrameDate >= until { waveformRefreshEnd = nil }
                if !published { objectWillChange.send() }
            }
        }
        guard let recorder = recorder else { return }

        // Sample on the display queue itself: a dispatch timer coalesces missed ticks, so
        // old waveform frames cannot pile up behind transcript layout. A coalesced tick is
        // not lost audio either: the drained window simply covers the longer span.
        let window = recorder.drainMeterWindow()
        wandLevelRelay.observe(window)
        // No buffer arrived: keep the last frame rather than move without sound.
        guard levelHistory.append(window, endingAt: waveformFrameDate, pulses: waveformPulses) else { return }
        var meter = levelHistory.meter
        if let spectrum {
            // The callback counts a buffer's loudness before it offers the samples, and it
            // skips the offer rather than wait. A tick can land between the two: hold the
            // last spectrum so captured time still moves the trail. A run's first tick has
            // none, and without a frame the panels would show the spectrum-off waveform.
            // — Claude Opus 5.6
            let frame = spectrum.measure(recorder.spectrumSamples, elapsed: window.duration)
            meter.spectrum = frame ?? audioMeter.spectrum ?? SpectrumFrame.resting
        }
        // Silence after silence would redraw identical pixels on every mirrored panel.
        // — Claude Opus 5.5
        if meter != audioMeter {
            published = true
            audioMeter = meter
        }
    }
    
    // MARK: - Cleanup

    deinit {
        captureRefreshTask?.cancel()
        audioMuteTask?.cancel()
        mediaPauseTask?.cancel()
        audioMeterUpdateTimer?.cancel()
        audioRestorationTask?.cancel()
        if let observer = deviceSwitchObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = audioDeviceChangedObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        recorder?.teardown()
    }
}

/// Device-only HUD state is separate from the recorder's high-frequency meter.
/// A switch keeps the previous confirmed name until hardware succeeds, and its
/// capture token prevents a delayed completion from relabelling a newer card.
/// This owns no audio, media, Voice mute, or delivery action. — GPT-6.1 Sol
@MainActor
final class RecorderInputDeviceState: ObservableObject {
    @Published private(set) var device: RecordingInputDeviceSnapshot?
    @Published private(set) var isSwitching = false
    private(set) var captureID: UUID?
    private(set) var isReady = false

    @discardableResult
    func beginCapture() -> UUID {
        let id = UUID()
        captureID = id
        device = nil
        isReady = false
        isSwitching = false
        return id
    }

    @discardableResult
    func confirmDevice(_ device: RecordingInputDeviceSnapshot?, for id: UUID?) -> Bool {
        guard let id, captureID == id else { return false }
        self.device = device
        isReady = true
        return true
    }

    func beginSwitch(for id: UUID?) {
        guard let id, captureID == id else { return }
        isSwitching = true
    }

    func finishSwitch(for id: UUID?) {
        guard let id, captureID == id else { return }
        isSwitching = false
    }

    func endCapture() {
        captureID = nil
        isReady = false
        isSwitching = false
    }
}
