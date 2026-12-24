// Top-anchored recorder card; appearance follows the shared live capture state.
import SwiftUI

struct NotchRecorderView<S: RecorderStateProvider & ObservableObject>: View {
    @ObservedObject var stateProvider: S
    let recorder: Recorder
    @ObservedObject var assistantSession: AssistantSession
    var transcriptionModelManager: TranscriptionModelManager? = nil
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let liveTranscriptHeight: CGFloat
    var liveTranscriptWidth: CGFloat = MiniRecorderLayoutMetrics.liveTranscriptWidth
    var maximumContextHeight: CGFloat = MiniRecorderLayoutMetrics.assistantPanelHeight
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

    // MARK: - Display State

    private enum DisplayState: Equatable {
        case collapsed
        case active
        case liveText
        case assistant
    }

    private var displayState: DisplayState {
        if stateProvider.captureFinishRequested { return .active }
        if stateProvider.showsAssistantContext(isVisible: assistantSession.isVisible) {
            return .assistant
        }

        switch stateProvider.recordingState {
        case .starting where stateProvider.canTypeInHUD:
            return .liveText
        case .starting:
            // Keep the real starting card visible after the early black shell
            // hands off. A zero-height collapsed pill would erase acknowledgement
            // until the microphone handshake completes. Status remains static.
            return .active
        case .recording, .paused:
            // Keep the realtime panel visible before the provider's first partial so
            // a slow Wi-Fi/WebSocket handshake cannot make streaming mode look off.
            return stateProvider.showsLiveContext ? .liveText : .active
        case .transcribing, .enhancing:
            return .active
        default:
            return .collapsed
        }
    }

    // MARK: - Layout Constants

    // Pause/Play adds one 24pt control plus the row's 14pt spacing.
    private var recordingSideExpansion: CGFloat {
        stateProvider.recordingState.isRecordingOrPaused && !stateProvider.captureFinishRequested ? 390 : 240
    }
    private var transcriptSideExpansion: CGFloat { max(0, (liveTranscriptWidth - notchWidth) / 2) }
    private let assistantSideExpansion: CGFloat = 230
    private let activeHeightBonus: CGFloat = 6
    private var transcriptPanelHeight: CGFloat { liveTranscriptHeight + 1 }
    private var assistantPanelHeight: CGFloat { min(320, maximumContextHeight) }

    private var mainRowHeight: CGFloat { notchHeight + activeHeightBonus }

    // MARK: - Pill Dimensions

    private var pillWidth: CGFloat {
        switch displayState {
        case .collapsed: return notchWidth
        case .active:    return notchWidth + recordingSideExpansion * 2
        case .liveText:  return notchWidth + transcriptSideExpansion * 2
        case .assistant: return notchWidth + assistantSideExpansion * 2
        }
    }

    private var pillHeight: CGFloat {
        switch displayState {
        case .collapsed: return 0
        case .active:    return mainRowHeight
        case .liveText:  return mainRowHeight + transcriptPanelHeight
        case .assistant: return mainRowHeight + assistantPanelHeight
        }
    }

    private var sideExpansion: CGFloat {
        switch displayState {
        case .liveText:
            return transcriptSideExpansion
        case .assistant:
            return assistantSideExpansion
        case .active, .collapsed:
            return recordingSideExpansion
        }
    }

    // One silhouette for the clip and the Recording Outline, so the neon tube
    // follows every display-state corner and size spring exactly. — Claude Opus 5.5
    private var pillShape: NotchShape {
        NotchShape(
            topCornerRadius: displayState == .liveText ? 12 : 8,
            bottomCornerRadius: displayState == .liveText || displayState == .assistant ? 22 : 16
        )
    }

    private var sideEdgePadding: CGFloat {
        displayState == .liveText || displayState == .assistant ? 20 : 16
    }

    private var shouldShowCloseButton: Bool {
        displayState == .assistant &&
            stateProvider.recordingState == .idle &&
            !assistantSession.isBusy
    }

    // Cancel ("X") visibility — mirrors the mini panel: reachable while RECORDING
    // (save a local draft) and while a transcription is IN-FLIGHT (.transcribing/.enhancing,
    // stop before paste) plus the brief .starting handshake. Hidden at .idle/.busy.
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

    // MARK: - Animation

    private let expandAnimation = Animation.spring(response: 0.42, dampingFraction: 0.80)
    private let collapseAnimation = Animation.spring(response: 0.45, dampingFraction: 1.0)

    private var pillAnimation: Animation? {
        if stateProvider.captureFinishRequested || stateProvider.recordingState.isProcessing { return nil }
        return displayState == .collapsed ? collapseAnimation : expandAnimation
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { geo in
            pill.position(x: geo.size.width / 2, y: pillHeight / 2)
        }
        .animation(pillAnimation, value: displayState)
    }

    // MARK: - Pill

    private var pill: some View {
        VStack(spacing: 0) {
            mainRow
            liveTextPanel
            assistantPanel
        }
        .frame(width: pillWidth, height: pillHeight)
        // Recording/processing activity, mirroring the Mini card: above the fill, beneath
        // every control and transcript line, bounded by the clip, and never a saved
        // or Next destination marker. The pill hangs from the display's top edge, so
        // the border keeps an open top, without a line along the menu bar or a
        // fade into the black interior. — GPT-6.1 Sol
        // The accepted-context fill, hold and return run along the same open U.
        // — Claude Opus 5.5
        .background {
            if captureOutlineEnabled && stateProvider.showsRecordingActivityOutline {
                RecorderCaptureOutline(shape: pillShape, omitsTopEdge: true,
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
            if stateProvider.recordingState == .paused {
                RecorderPanelAppearance.pausedBackground
            } else if displayState == .liveText && liveTranscriptHeight > 100 {
                LinearGradient(
                    colors: [.black.opacity(0.55), .black.opacity(0.82), .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                Color.black
            }
        }
        .clipShape(pillShape)
        .background {
            if captureOutlineEnabled && stateProvider.showsRecordingActivityOutline {
                RecorderGlassRim(shape: pillShape, atNotch: true).transition(.identity)
            }
        }
    }

    // MARK: - Main Row

    private var mainRow: some View {
        ZStack {
            Color.clear

            HStack(spacing: 14) {
                // Mirrors the mini recorder: the exact running build sits
                // immediately left of the Stop control on every monitor.
                RecorderVersionLabel()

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

                // Cancel ("X") immediately to the right of the Stop/record control so an
                // abort is one tap from Stop. Only while a recording/transcription is
                // cancellable (see shouldShowCancelButton); collapses out at idle/busy so
                // the notch pill's normal layout is unchanged.
                if shouldShowCancelButton {
                    RecorderCancelButton(action: onCancelTapped)
                        .transition(.opacity)

                    if stateProvider.recordingState.isRecordingOrPaused && !stateProvider.captureFinishRequested {
                        RecorderPauseButton(stateProvider: stateProvider)
                    }
                    if (stateProvider.canTypeInHUD || stateProvider.recordingState.isRecordingOrPaused)
                        && !stateProvider.captureFinishRequested {
                        RecorderMicrophoneControls(stateProvider: stateProvider, recorder: recorder,
                            inputNameWidth: min(144, max(24, sideExpansion - 220)))
                    }
                }

                Spacer(minLength: 0)
            }
            .animation(.easeInOut(duration: 0.2), value: shouldShowCancelButton)
            .padding(.leading, sideEdgePadding)
            .frame(width: sideExpansion)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(displayState != .collapsed ? 1 : 0)
            .animation(
                displayState != .collapsed ? expandAnimation.delay(0.09) : collapseAnimation,
                value: displayState
            )

            HStack(spacing: 0) {
                if !stateProvider.showsLiveWaveform {
                    Spacer(minLength: 0)
                }
                RecorderStatusDisplay(
                    currentState: stateProvider.recordingState,
                    completionDisposition: stateProvider.completionDisposition,
                    recorder: recorder,
                    menuBarHeight: notchHeight,
                    realtimeStreamSleeping: stateProvider.showsRealtimeStreamSleepingBadge,
                    fillsWaveformWidth: stateProvider.showsLiveWaveform
                )
                .padding(.leading, stateProvider.showsLiveWaveform ? sideEdgePadding : 0)

                // Match the mini recorder: the Mode chooser is a right-side control.
                if let transcriptionModelManager {
                    RecorderTranscriptionModelButton(modelManager: transcriptionModelManager,
                        recordingModel: stateProvider.recorderTranscriptionModel, buttonSize: 20,
                        attempts: stateProvider.transcriptionAttempts)
                        .id(ObjectIdentifier(stateProvider))
                        .padding(.leading, 8)
                }
                RecorderModeButton(buttonSize: 20, padding: EdgeInsets())
                    .padding(.leading, 8)

                CurrentFocusApplicationIndicator(
                    actionPulseID: stateProvider.currentFocusIconActionPulseID
                )
                    .padding(.leading, 8)

                // Match the mini bar: Ethan no longer wants the secondary app/warning icon.
            }
            .padding(.trailing, sideEdgePadding)
            .frame(width: sideExpansion)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .opacity(displayState != .collapsed ? 1 : 0)
            .animation(
                displayState != .collapsed ? expandAnimation.delay(0.09) : collapseAnimation,
                value: displayState
            )
        }
        .frame(height: mainRowHeight)
    }

    // MARK: - Live Text Panel

    private var liveTextPanel: some View {
        VStack(spacing: 0) {
            if displayState == .liveText {
                Divider().background(AppTheme.Surf.foam.opacity(0.35))
                LiveTranscriptView(
                    text: stateProvider.partialTranscript,
                    potentialTTSActive: stateProvider.potentialTTSActive,
                    dimsContextUntilSpeechArrives: stateProvider.dimsContextUntilSpeechArrives,
                    selectionReferences: stateProvider.liveContextPreviewReferences,
                    cachedPreviewParts: stateProvider.liveContextPreviewParts,
                    height: liveTranscriptHeight,
                    cachedEditorHeight: stateProvider.liveContextEditorHeight(
                        width: notchWidth + transcriptSideExpansion * 2 - 16, contextHeight: liveTranscriptHeight),
                    typedInput: stateProvider.canTypeInHUD ? Binding(
                        get: { stateProvider.typedInput },
                        set: { stateProvider.updateTypedInput($0) }
                    ) : nil,
                    onEndTyping: { stateProvider.endTypingRun() },
                    onSubmitTyping: { stateProvider.submitTypedInput() },
                    onFinishTypingWithoutPasting: { stateProvider.finishTypedInputWithoutPasting() },
                    typingFocus: stateProvider.typingFocusController,
                    typingUndo: stateProvider.typingUndoController,
                    width: notchWidth + transcriptSideExpansion * 2 - 16
                )
                    .padding(.horizontal, 8)
            }
        }
        .frame(height: displayState == .liveText ? transcriptPanelHeight : 0)
        .clipped()
    }

    private var assistantPanel: some View {
        VStack(spacing: 0) {
            if displayState == .assistant {
                Divider().background(AppTheme.Surf.foam.opacity(0.35))
                AssistantPanelView(
                    session: assistantSession,
                    liveFollowUpText: liveAssistantFollowUpText,
                    onSend: onAssistantFollowUp,
                    height: max(0, assistantPanelHeight - 1)
                )
            }
        }
        .frame(height: displayState == .assistant ? assistantPanelHeight : 0)
        .clipped()
    }
}
