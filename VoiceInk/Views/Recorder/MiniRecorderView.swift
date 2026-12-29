// Bottom-anchored recorder card; every monitor observes the same live session.
import SwiftUI

/// Ethan wants to make out symbols behind the black floating recorder.
/// Full-panel glass diffuses even large glyphs. Leave the centre transparent
/// under the black tint and keep the glass just inside the rainbow.
struct MiniRecorderGlass: View {
    let shape: RoundedRectangle
    var paused = false
    var expanded = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var glassEdge: some Shape {
        shape.subtracting(shape.inset(by: 5))
    }

    var shade: (top: Double, bottom: Double) {
        if paused { return (0.82, 0.82) }
        return (0.81, expanded ? 0.82 : 0.81)
    }

    var body: some View {
        let ink = paused ? RecorderPanelAppearance.pausedBackground : Color.black
        ZStack {
            if reduceTransparency || contrast == .increased {
                ink
            } else {
                if #available(macOS 26.0, *) {
                    if paused {
                        Color.clear.glassEffect(.clear, in: shape)
                    } else {
                        Color.clear.glassEffect(.clear, in: glassEdge)
                    }
                } else if paused {
                    shape.fill(.ultraThinMaterial)
                } else {
                    glassEdge.fill(.ultraThinMaterial)
                }
                LinearGradient(colors: [ink.opacity(shade.top), ink.opacity(shade.bottom)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MiniRecorderView<S: RecorderStateProvider & ObservableObject>: View {
    @ObservedObject var stateProvider: S
    let liveTranscriptHeight: CGFloat
    var liveTranscriptWidth: CGFloat = MiniRecorderLayoutMetrics.liveTranscriptWidth
    var maximumContextHeight: CGFloat = MiniRecorderLayoutMetrics.assistantPanelHeight
    var placement: (layout: MiniRecorderPlacement, sessionID: UUID)? = nil
    let recorder: Recorder
    @ObservedObject var assistantSession: AssistantSession
    var transcriptionModelManager: TranscriptionModelManager? = nil
    let onRecordButtonTapped: () -> Void
    let onCloseTapped: () -> Void
    // Exit ("X"): stop without paste, save captured audio/HUD draft in History, and
    // resume paused media. Permanent deletion is a separate History action.
    let onCancelTapped: () -> Void
    let onAssistantFollowUp: (String) -> Void

    // Settings -> Interface -> Recording Outline. A missing value means on, and an
    // explicit false stays off; see RecorderCaptureOutlinePreference. — Claude Opus 5.5
    @AppStorage(RecorderCaptureOutlinePreference.preferenceKey)
    private var captureOutlineEnabled = RecorderCaptureOutlinePreference.defaultValue

    // MARK: - Layout Constants

    private var compactWidth: CGFloat { transcriptionModelManager == nil ? 228 : 256 }
    private var expandedWidth: CGFloat { liveTranscriptWidth }
    private var assistantWidth: CGFloat { min(liveTranscriptWidth, MiniRecorderLayoutMetrics.assistantPanelWidth) }
    private let compactCornerRadius: CGFloat = 20
    private let expandedCornerRadius: CGFloat = 14

    // One silhouette for the clip and the Recording Outline, so the neon tube
    // follows every compact/expanded corner and width change exactly. — Claude Opus 5.5
    private var cardShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: hasLiveTranscript || hasAssistantResponse ? expandedCornerRadius : compactCornerRadius,
            style: .continuous
        )
    }

    private var chatBanner: RecorderChatBannerLayout? {
        stateProvider.codexBanner.map { RecorderChatBannerLayout($0, availableWidth: hasAssistantResponse ? assistantWidth : liveTranscriptWidth) }
    }

    private var capsuleWidth: CGFloat {
        if hasAssistantResponse { return assistantWidth }
        if hasLiveTranscript { return expandedWidth }
        if let chatBanner {
            return max(chatBanner.cardWidth, stateProvider.recordingState.isProcessing
                ? MiniRecorderLayoutMetrics.processingCardWidth : 0)
        }
        if stateProvider.recordingState.isProcessing { return MiniRecorderLayoutMetrics.processingCardWidth }
        // Leave room for Pause/Play and the current app. Ethan removed the secondary
        // app icon because its unused destination warning was mostly visual noise.
        if stateProvider.recordingState.isRecordingOrPaused {
            return stateProvider.captureFinishRequested ? 324 : 480
        }
        return stateProvider.recordingState == .starting ? compactWidth + 26 : compactWidth
    }

    // Realtime mode owns this panel immediately. LiveTranscriptView renders the
    // empty-state ellipsis, which never becomes speech or final delivery text.
    private var hasLiveTranscript: Bool {
        stateProvider.showsLiveContext
    }

    private var hasAssistantResponse: Bool {
        stateProvider.showsAssistantContext(isVisible: assistantSession.isVisible)
    }

    private var shouldShowCloseButton: Bool {
        hasAssistantResponse &&
            stateProvider.recordingState == .idle &&
            !assistantSession.isBusy
    }

    // The cancel ("X") button is reachable whenever there is something to abort:
    // while RECORDING (save a local draft) AND while a transcription is IN-FLIGHT
    // (.transcribing/.enhancing — stop delivery before it pastes) and during the
    // brief .starting handshake. Hidden at .idle/.busy where there's nothing to
    // cancel (the assistant close-button affordance covers idle dismissal instead).
    private var shouldShowCancelButton: Bool {
        switch stateProvider.recordingState {
        case .starting, .recording, .paused, .transcribing, .enhancing:
            return true
        case .idle, .busy:
            return false
        }
    }

    private var liveAssistantFollowUpText: String {
        guard stateProvider.recordingState.isRecordingOrPaused else { return "" }
        return stateProvider.partialTranscript
    }

    private var controlBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                // Every shipped build increments CFBundleVersion. Keeping this
                // immediately left of Stop makes the running release obvious.
                RecorderVersionLabel()

                Group {
                    if shouldShowCloseButton {
                        RecorderCloseButton(action: onCloseTapped)
                    } else {
                        RecorderRecordButton(
                            recordingState: stateProvider.recordingState,
                            action: onRecordButtonTapped,
                            finishRequested: stateProvider.captureFinishRequested,
                            canStopDuringStartup: !stateProvider.microphoneOff
                        )
                    }
                }

                // Cancel ("X") sits immediately to the RIGHT of the Stop/record control
                // so an abort is one glance + one tap away from Stop. Only shown while a
                // recording or in-flight transcription is cancellable (see
                // shouldShowCancelButton); collapses out otherwise so idle bars are unchanged.
                if shouldShowCancelButton {
                    RecorderCancelButton(action: onCancelTapped)
                        .transition(.opacity)

                    if stateProvider.recordingState.isRecordingOrPaused && !stateProvider.captureFinishRequested {
                        RecorderPauseButton(stateProvider: stateProvider)
                    }
                    if (stateProvider.canTypeInHUD || stateProvider.recordingState.isRecordingOrPaused)
                        && !stateProvider.captureFinishRequested {
                        RecorderMicrophoneControls(stateProvider: stateProvider, recorder: recorder)
                    }
                }
            }
            .padding(.leading, 10)
            .animation(.easeInOut(duration: 0.2), value: shouldShowCancelButton)

            if !stateProvider.showsLiveWaveform {
                controlBarSpacer
            }

            HStack(spacing: 6) {
                RecorderStatusDisplay(
                    currentState: stateProvider.recordingState,
                    completionDisposition: stateProvider.completionDisposition,
                    recorder: recorder,
                    realtimeStreamSleeping: stateProvider.showsRealtimeStreamSleepingBadge,
                    waveformPulse: stateProvider.contextAcceptancePulse,
                    fillsWaveformWidth: stateProvider.showsLiveWaveform
                )
                .background(RecorderPanelDragSurface())
                // As tall as the control bar and centred on it, so the words sit in the
                // strip above the waveform on the left, clear of its sleeping badge. An
                // overlay takes no space, so nothing beside it moves. — Claude Opus 5.6
                .overlay(alignment: .leading) {
                    if let placement, stateProvider.showsLiveWaveform, !stateProvider.captureFinishRequested {
                        ScreenshotTakenLabel(sessionID: placement.sessionID)
                            .frame(height: MiniRecorderLayoutMetrics.controlBarHeight, alignment: .topLeading)
                    }
                }
                if let chatBanner, !chatBanner.separateRow {
                    RecorderChatBanner(layout: chatBanner)
                }
            }
            .padding(.horizontal, stateProvider.showsLiveWaveform ? 8 : 0)

            if !stateProvider.showsLiveWaveform {
                controlBarSpacer
            }

            // Ethan's "cloud icon" is the current Mode chooser. It moved from
            // beside the waveform to the right controls; the middle stays status-only.
            HStack(spacing: 6) {
                if stateProvider.recordingState == .recording && !stateProvider.captureFinishRequested {
                    TrailLooks()
                }
                if let transcriptionModelManager {
                    RecorderTranscriptionModelButton(modelManager: transcriptionModelManager,
                        recordingModel: stateProvider.recorderTranscriptionModel, buttonSize: 22,
                        attempts: stateProvider.transcriptionAttempts)
                        .id(ObjectIdentifier(stateProvider))
                }
                RecorderModeButton(buttonSize: 22, padding: EdgeInsets())
                if hasLiveTranscript, let placement {
                    Button {
                        placement.layout.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 26, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SurfActionStyle())
                    .help("Reset the recorder’s size and position on this display")
                    .accessibilityLabel("Reset recorder size and position")
                    .accessibilityIdentifier("reset-recorder-frame")
                }
                // Current focus is not a saved Next target.
                CurrentFocusApplicationIndicator(
                    actionPulseID: stateProvider.currentFocusIconActionPulseID
                )
            }
            .padding(.trailing, 12)
        }
        .frame(height: chatBanner.flatMap { $0.separateRow ? nil : $0.height } ?? MiniRecorderLayoutMetrics.controlBarHeight)
    }

    private var controlBarSpacer: some View {
        Spacer(minLength: 0)
            .frame(maxHeight: .infinity)
            .background(RecorderPanelDragSurface())
    }

    private var transcriptSection: some View {
        VStack(spacing: 0) {
            if hasLiveTranscript {
                LiveTranscriptView(
                    text: stateProvider.partialTranscript,
                    potentialTTSActive: stateProvider.potentialTTSActive,
                    dimsContextUntilSpeechArrives: stateProvider.dimsContextUntilSpeechArrives,
                    selectionReferences: stateProvider.liveContextPreviewReferences,
                    cachedPreviewParts: stateProvider.liveContextPreviewParts,
                    height: liveTranscriptHeight,
                    cachedEditorHeight: stateProvider.liveContextEditorHeight(
                        width: liveTranscriptWidth, contextHeight: liveTranscriptHeight),
                    typedInput: stateProvider.canTypeInHUD ? Binding(
                        get: { stateProvider.typedInput },
                        set: { stateProvider.updateTypedInput($0) }
                    ) : nil,
                    onEndTyping: { stateProvider.endTypingRun() },
                    onSubmitTyping: { stateProvider.submitTypedInput() },
                    onFinishTypingWithoutPasting: { stateProvider.finishTypedInputWithoutPasting() },
                    typingFocus: stateProvider.typingFocusController,
                    typingUndo: stateProvider.typingUndoController,
                    width: liveTranscriptWidth,
                    dragsWindow: true
                )
                Divider().background(AppTheme.Surf.foam.opacity(0.35))
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if hasAssistantResponse {
                AssistantPanelView(
                    session: assistantSession,
                    liveFollowUpText: liveAssistantFollowUpText,
                    onSend: onAssistantFollowUp,
                    height: min(MiniRecorderLayoutMetrics.assistantPanelHeight, maximumContextHeight)
                )
                Divider().background(AppTheme.Surf.foam.opacity(0.35))
            } else {
                transcriptSection
            }
            if let chatBanner, chatBanner.separateRow {
                RecorderChatBanner(layout: chatBanner)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
            }
            controlBar
        }
        .frame(width: capsuleWidth)
        // Recording/processing activity. Chained before the fill, it sits above the card
        // colour but beneath every control, transcript line and drag surface, and the
        // clip below bounds it. It never marks a saved or Next destination. Removal is
        // instant for Pause; Stop retains it through the tail and transcription.
        // An accepted highlight/screenshot fills it with its transcript colour, holds,
        // then returns the rainbow; the same switch removes that too. — Claude Opus 5.5
        .background {
            if captureOutlineEnabled && stateProvider.showsRecordingActivityOutline {
                RecorderCaptureOutline(shape: cardShape,
                                       acceptancePulse: stateProvider.contextAcceptancePulse,
                                       isProcessing: stateProvider.noPasteOutlineMotion?.isProcessing
                                        ?? stateProvider.recordingState.isProcessing,
                                       processingStartedAt: stateProvider.noPasteOutlineMotion?.processingStartedAt
                                        ?? stateProvider.outlineProcessingStartedAt,
                                       activity: stateProvider.noPasteOutlineMotion?.activity
                                        ?? stateProvider.outlineActivity)
                    .transition(.identity)
            }
        }
        .background {
            MiniRecorderGlass(shape: cardShape, paused: stateProvider.recordingState == .paused,
                              expanded: hasLiveTranscript && liveTranscriptHeight > 100)
        }
        .clipShape(cardShape)
        .overlay {
            if let placement, hasLiveTranscript, !hasAssistantResponse {
                RecorderResizeBorder(contextHeight: liveTranscriptHeight, sessionID: placement.sessionID)
            }
        }
        // Finish must visibly acknowledge the first press, not first shrink the
        // editor and cross-fade its loading indicator over another 300 ms.
        .animation(stateProvider.captureFinishRequested || stateProvider.recordingState.isProcessing ? nil : .easeInOut(duration: 0.3), value: hasLiveTranscript)
        .animation(.easeInOut(duration: 0.3), value: hasAssistantResponse)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// Ethan: "a little status bar text on top of the waveform on the left of agent flow ...
/// Saying screenshot taken". The caller shows it only once a circled screenshot has joined
/// this recording, and clears it on Pause and Stop. Every display's recorder reads this one
/// event, and it names its recording, so a late one can't appear over the next.
/// — Claude Opus 5.6
@MainActor
final class CirclingAcknowledgement: ObservableObject {
    static let shared = CirclingAcknowledgement()

    struct Event: Equatable {
        let id = UUID()
        let sessionID: UUID
    }
    @Published private(set) var event: Event?
    private var expiry: Task<Void, Never>?

    func show(sessionID: UUID) {
        expiry?.cancel()
        let next = Event(sessionID: sessionID)
        event = next
        // One sleep for each event. An older one can never take down a newer one.
        expiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled, let self, self.event?.id == next.id else { return }
            self.event = nil
        }
    }

    func clear() {
        expiry?.cancel()
        expiry = nil
        if event != nil { event = nil }
    }
}

/// Observes the event itself, so showing it never redraws the recorder around it.
private struct ScreenshotTakenLabel: View {
    let sessionID: UUID
    @ObservedObject private var acknowledgement = CirclingAcknowledgement.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let event = acknowledgement.event, event.sessionID == sessionID {
                Text("Screenshot taken")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    // Loud speech can reach this high. Keep the words readable over it.
                    .background(Color.black.opacity(0.6), in: Capsule())
                    .padding(.top, 2)
                    // A second screenshot fades in afresh, so it reads as a new one.
                    .id(event.id)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: acknowledgement.event)
        .allowsHitTesting(false)
    }
}

// A visual override for this recording, independent of dictation Mode.
private struct TrailLooks: View {
    @ObservedObject private var fire = WandRecordingFire.shared
    private func option(_ look: WandRecordingFire.Look, _ title:String, _ icon:String, _ colour:Color) -> some View {
        let selected = fire.look == look
        return Button { fire.choose(look) } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight:.semibold))
                .foregroundStyle(selected ? .black : colour)
                .frame(width:22, height:24)
                .background(selected ? colour : Color.clear, in: RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfActionStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("trail-preview-" + look.rawValue)
        .help(selected ? "Go back to the automatic trail" : "Preview " + title + " for this recording. Click again for Auto.")
    }
    var body: some View {
        if fire.canPreview {
            HStack(spacing: 1) {
                option(.electric, "electricity", "bolt.fill", .cyan)
                option(.fire, "fire", "flame.fill", .orange)
                option(.nature, "nature", "leaf.fill", .green)
            }
            .fixedSize()
        }
    }
}
