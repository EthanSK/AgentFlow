// Shared recorder controls and appearance for every mirrored Mini/Notch HUD.
import SwiftUI
import AppKit

enum RecorderPanelAppearance {
    // Ethan forgets when capture is paused: use the whole surface as the signal,
    // with a dark orange that keeps white text and the Resume control readable.
    static let pausedBackground = Color(red: 0.60, green: 0.25, blue: 0)
}

// MARK: - App Version

/// Ethan's "version number text ... on one line": product version and unique
/// build stay together immediately before Stop, for example `v2.0.546`.
struct RecorderVersionPresentation: Equatable {
    let text: String
    let accessibilityLabel: String

    init(marketingVersion: String?, buildNumber: String?) {
        let marketing = marketingVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = buildNumber?.trimmingCharacters(in: .whitespacesAndNewlines)

        switch (marketing, build) {
        case let (marketing?, build?) where !marketing.isEmpty && !build.isEmpty:
            text = "v\(marketing).\(build)"
            accessibilityLabel = "Agent Flow version \(marketing), build \(build)"
        case let (marketing?, _) where !marketing.isEmpty:
            text = "v\(marketing)"
            accessibilityLabel = "Agent Flow version \(marketing)"
        case let (_, build?) where !build.isEmpty:
            text = "v?.\(build)"
            accessibilityLabel = "Agent Flow build \(build)"
        default:
            text = "v?"
            accessibilityLabel = "Agent Flow version unavailable"
        }
    }
}

/// The build increments for every installed release; keep the whole identifier
/// in one unwrapped label in both recorder layouts.
struct RecorderVersionLabel: View {
    private static let marketingVersion = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String
    private static let buildNumber = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleVersion"
    ) as? String

    private static let presentation = RecorderVersionPresentation(
        marketingVersion: marketingVersion,
        buildNumber: buildNumber
    )

    var body: some View {
        Text(Self.presentation.text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(LinearGradient(colors: [.white, AppTheme.Surf.foam],
                                            startPoint: .leading, endPoint: .trailing))
            .lineLimit(1)
            .multilineTextAlignment(.center)
            .frame(minWidth: 28, alignment: .center)
            // Reserve the full one-line identifier, not a 28pt frame that lets
            // the text paint underneath Stop in the compact recorder.
            .fixedSize(horizontal: true, vertical: true)
            .help(Self.presentation.accessibilityLabel)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(Self.presentation.accessibilityLabel))
    }
}

// MARK: - Icon Toggle Button

struct RecorderToggleButton: View {
    let isEnabled: Bool
    let icon: String
    let disabled: Bool
    let action: () -> Void

    init(isEnabled: Bool, icon: String, disabled: Bool = false, action: @escaping () -> Void) {
        self.isEnabled = isEnabled
        self.icon = icon
        self.disabled = disabled
        self.action = action
    }

    private var isEmoji: Bool {
        !icon.contains(".") && !icon.contains("-") && icon.unicodeScalars.contains { !$0.isASCII }
    }

    var body: some View {
        Button(action: action) {
            Group {
                if isEmoji {
                    Text(icon).font(.system(size: 14))
                } else {
                    Image(systemName: icon).font(.system(size: 13))
                }
            }
            .foregroundColor(disabled ? .white.opacity(0.3) : (isEnabled ? .white : .white.opacity(0.6)))
        }
        .buttonStyle(SurfActionStyle())
        .disabled(disabled)
    }
}

// MARK: - Record Button

struct RecorderRecordButton: View {
    let recordingState: RecordingState
    let action: () -> Void
    var finishRequested = false
    var canStopDuringStartup = false

    private var visualState: VisualState {
        if finishRequested && recordingState.isRecordingOrPaused { return .finishing }
        switch recordingState {
        case .idle, .starting, .busy:
            return .ready
        case .recording, .paused:
            return .recording
        case .transcribing, .enhancing:
            return .processing
        }
    }

    private var isDisabled: Bool {
        if finishRequested { return true }
        switch recordingState {
        case .idle, .recording, .paused:
            return false
        case .starting:
            return !canStopDuringStartup
        case .transcribing, .enhancing, .busy:
            return true
        }
    }

    var body: some View {
        Button(action: action) {
            buttonFace
        }
        .buttonStyle(SurfActionStyle())
        .disabled(isDisabled)
        .help(accessibilityLabel)
        .accessibilityLabel(Text(accessibilityLabel))
    }

    private var buttonFace: some View {
        ZStack {
            Circle()
                .fill(colors.surface)
                .overlay(
                    Circle()
                        .strokeBorder(colors.border, lineWidth: 0.6)
                )

            stateMark
        }
        .frame(width: 21, height: 21)
        // Keep the small painted button, but let Stop accept a near-edge click.
        // The full target participates in layout so it cannot overlap Cancel.
        // This addresses reproduced edge misses, not a proven main-thread stall.
        // Found and fixed by GPT-6.1 Sol.
        .padding(5)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.16), value: visualState)
    }

    private var colors: StateColors {
        switch visualState {
        case .ready:
            return StateColors(
                surface: Color(red: 0.30, green: 0.30, blue: 0.32),
                border: Color(red: 0.42, green: 0.42, blue: 0.44),
                mark: Color(red: 0.78, green: 0.78, blue: 0.80)
            )
        case .recording:
            let red = AppTheme.Status.error
            return StateColors(
                surface: red.opacity(0.92),
                border: red.opacity(0.98),
                mark: .white
            )
        case .processing, .finishing:
            return StateColors(
                surface: Color.white.opacity(0.13),
                border: Color.white.opacity(0.18),
                mark: Color.white.opacity(0.86)
            )
        }
    }

    @ViewBuilder
    private var stateMark: some View {
        switch visualState {
        case .ready, .recording, .finishing:
            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                .fill(colors.mark)
                .frame(width: 8, height: 8)
        case .processing:
            ProcessingIndicator(color: colors.mark)
        }
    }

    private var accessibilityLabel: String {
        switch recordingState {
        case .idle:
            return String(localized: "Start recording")
        case .starting where !canStopDuringStartup:
            return String(localized: "Starting recording")
        case .starting, .recording:
            return String(localized: "Stop recording")
        case .paused:
            return String(localized: "Stop paused recording")
        case .transcribing:
            return String(localized: "Transcribing recording")
        case .enhancing:
            return String(localized: "Enhancing recording")
        case .busy:
            return String(localized: "Recorder unavailable")
        }
    }

    private enum VisualState: Equatable {
        case ready
        case recording
        // Neutral disabled Stop acknowledges the request without putting a loading
        // icon beside the still-live waveform during the real microphone tail.
        case finishing
        case processing
    }

    private struct StateColors {
        let surface: Color
        let border: Color
        let mark: Color
    }
}

// MARK: - Close Button

struct RecorderCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.13))
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                    )

                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.86))
            }
            .frame(width: 21, height: 21)
            .contentShape(Circle())
        }
        .buttonStyle(SurfActionStyle())
        .help("Close")
    }
}

// MARK: - Stop Without Delivery Button
//
// VIPP (cancel-recording feature): a dedicated red "X" button that lives RIGHT NEXT
// TO the record/stop control in every recorder panel. Ethan wants a one-tap way to
// EXIT a recording (or an in-flight transcription) WITHOUT delivering/pasting any
// text — distinct from the normal Stop control, which finishes + transcribes + pastes.
// Captured audio and any realtime HUD draft are retained in History; deletion is a
// separate explicit action there.
//
// WHY a separate component (not the grey RecorderCloseButton):
//   - RecorderCloseButton is grey + only shown for the assistant-idle "close" affordance.
//     Reusing it would visually conflate "stop without delivery" with "dismiss the
//     assistant panel". This button is RED so it reads unambiguously as a destructive
//     abort, and it's always adjacent to Stop while a recording/transcription is live.
//
// WIRING: the tap calls the `action` closure, which the panels route to
// RecorderUIManager.cancelRecorderCard(id:) → VoiceInkEngine.cancelSession(id:). That path:
//   • stops/poisons any in-flight delivery so it is never pasted while retaining a
//     completed result or realtime HUD draft in History,
//   • stops audio capture via recorder.stopRecording(), which is the SAME stop path
//     normal Stop uses and therefore finishes the recording-scoped Spotify/Music
//     pause lease + unmutes system audio,
//   • persists the partial transcript + recorded file, returns state to .idle,
//   • then dismisses the recorder panel.
// It is idempotent/safe if pressed when nothing is active (the engine's .idle/.busy
// branch just resets state).
struct RecorderCancelButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    // Subtle red-tinted fill so the control is clearly an abort, but
                    // not as loud as the solid-red recording indicator on the Stop button.
                    .fill(AppTheme.Status.error.opacity(0.20))
                    .overlay(
                        Circle()
                            .strokeBorder(AppTheme.Status.error.opacity(0.55), lineWidth: 0.6)
                    )

                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(AppTheme.Status.error)
            }
            // Match the 21pt hit-target sizing of the record/close buttons so it lines
            // up cleanly beside Stop in both the mini bar and the notch pill.
            .frame(width: 21, height: 21)
            .contentShape(Circle())
        }
        .buttonStyle(SurfActionStyle())
        .help("Stop and save draft (no paste)")
        .accessibilityLabel(Text("Stop and save recording draft"))
    }
}

// MARK: - Processing Indicator

struct ProcessingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var running = false
    let color: Color

    var body: some View {
        Circle()
            .trim(from: 0.1, to: 0.9)
            .stroke(color, lineWidth: 1.5)
            .frame(width: 12, height: 12)
            .rotationEffect(.degrees(running ? 360 : 0))
            .animation(running ? .linear(duration: 1).repeatForever(autoreverses: false) : nil, value: running)
            .onChange(of: reduceMotion, initial: true) { _, reduced in running = !reduced }
    }
}

// MARK: - Progress Dot Animation

/// A single travelling highlight instead of dots that all blink off together.
/// This sits under the processing label, separate from the live waveform. — GPT-6.3 Astra
struct ProgressAnimation: View {
    let color: Color
    let animationSpeed: Double

    var body: some View {
        ProcessingDots(color: color, interval: animationSpeed)
            .frame(width: 23, height: 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ProcessingDots: NSViewRepresentable {
    let color: Color
    let interval: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> ProcessingDotsView { ProcessingDotsView() }

    func updateNSView(_ view: ProcessingDotsView, context: Context) {
        view.configure(tint: NSColor(color).cgColor, interval: reduceMotion ? nil : interval)
    }
}

/// Reuse the same visibility rules as the surf scene. A still row remains
/// legible when the panel is mirrored or Reduce Motion is enabled. — GPT-6.3 Astra
@MainActor final class ProcessingDotsView: SurfMotionView {
    private let dots = (0..<5).map { _ in CALayer() }
    private var interval: Double?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for (index, dot) in dots.enumerated() {
            dot.frame = CGRect(x: index * 5, y: 0, width: 3, height: 3)
            dot.cornerRadius = 1.5
            dot.opacity = 0.76
            layer?.addSublayer(dot)
        }
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(tint: CGColor, interval: Double?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for dot in dots { dot.backgroundColor = tint }
        CATransaction.commit()
        if self.interval != interval {
            stopMotion()
            self.interval = interval
        }
        updateMotion()
    }

    override func stopMotion() {
        for dot in dots { dot.removeAnimation(forKey: "progress") }
    }

    override func updateMotion() {
        guard let interval, isVisibleForMotion else { stopMotion(); return }
        guard dots[0].animation(forKey: "progress") == nil else { return }
        let now = CACurrentMediaTime()
        for (index, dot) in dots.enumerated() {
            let sweep = CAKeyframeAnimation(keyPath: "opacity")
            sweep.values = [0.32, 1, 0.66, 0.32, 0.32]
            sweep.keyTimes = [0, 0.21, 0.38, 0.64, 1]
            sweep.duration = interval * Double(dots.count + 2)
            sweep.beginTime = dot.convertTime(now, from: nil) - sweep.duration + Double(index) * interval
            sweep.repeatCount = .infinity
            dot.add(sweep, forKey: "progress")
        }
    }
}

// MARK: - Mode Button

struct RecorderModeButton: View {
    @ObservedObject private var modeManager = ModeManager.shared
    let buttonSize: CGFloat
    let padding: EdgeInsets

    @State private var isPopoverPresented = false
    @State private var isHoveringButton: Bool = false
    @State private var isHoveringPopover: Bool = false
    @State private var dismissWorkItem: DispatchWorkItem?

    init(buttonSize: CGFloat = 28, padding: EdgeInsets = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 7)) {
        self.buttonSize = buttonSize
        self.padding = padding
    }

    var body: some View {
        RecorderToggleButton(
            isEnabled: !modeManager.enabledConfigurations.isEmpty,
            icon: modeManager.enabledConfigurations.isEmpty ? "square.grid.2x2" : (modeManager.currentEffectiveConfiguration?.icon.value ?? "square.grid.2x2"),
            disabled: modeManager.enabledConfigurations.isEmpty
        ) {
            isPopoverPresented.toggle()
        }
        .frame(width: buttonSize)
        .padding(padding)
        .onHover {
            isHoveringButton = $0
            syncPopoverVisibility()
        }
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            ModePopover()
                .onHover {
                    isHoveringPopover = $0
                    syncPopoverVisibility()
                }
        }
    }

    private func syncPopoverVisibility() {
        if isHoveringButton || isHoveringPopover {
            dismissWorkItem?.cancel()
            dismissWorkItem = nil
            isPopoverPresented = true
        } else {
            dismissWorkItem?.cancel()
            let work = DispatchWorkItem { [isPopoverPresentedBinding = $isPopoverPresented] in
                isPopoverPresentedBinding.wrappedValue = false
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
    }
}

// MARK: - Live Transcript View

struct LiveTranscriptView: View {
    let text: String
    var potentialTTSActive = false
    var dimsContextUntilSpeechArrives = false
    let selectionReferences: [LiveSelectionReference]
    var cachedPreviewParts: [LiveSelectionReference.PreviewPart]? = nil
    let height: CGFloat
    var cachedEditorHeight: CGFloat? = nil
    var typedInput: Binding<String>? = nil
    var onEndTyping: () -> Void = {}
    var onSubmitTyping: (() -> Void)? = nil
    var onFinishTypingWithoutPasting: (() -> Void)? = nil
    var typingFocus: RecorderTypingFocus? = nil
    var typingUndo: RecorderTypingUndoController? = nil
    var width: CGFloat = MiniRecorderLayoutMetrics.liveTranscriptWidth
    var dragsWindow = false
    // Absence means no explicit click-to-type request. A random default token
    // could look like a new request when SwiftUI reused the previous editor.
    @State private var typingFocusRequest: UUID? = nil

    private var editorHeight: CGFloat {
        guard let typedInput else { return 0 }
        if let cachedEditorHeight { return cachedEditorHeight }
        // Reserve one preview line, matching contextHeight's typing envelope;
        // reserving the older 56pt minimum here would cap a long editor short of
        // the height the panel was sized for.
        return MiniRecorderLayoutMetrics.typingHeight(
            text: typedInput.wrappedValue, width: width,
            maxHeight: height - MiniRecorderLayoutMetrics.singleLineHeight
        )
    }

    private func previewText(_ parts: [LiveSelectionReference.PreviewPart]) -> Text {
        let amber = Color(red: 251.0/255, green: 191.0/255, blue: 36.0/255)
        // Keep waiting context readable but achromatic for peripheral feedback.
        // Only recolor the bounded display, never rewrite/crop its source refs.
        let waitingContext = Color.white.opacity(0.45)
        guard !parts.isEmpty else {
            return potentialTTSActive ? Text("Potential ignore").foregroundColor(amber) : Text("…")
        }
        let hasAnnotatedWords = parts.contains {
            if case .potentialTTS = $0 { return true }
            return false
        }
        // Playback feedback must appear before the next provider callback. The
        // historical amber phrase remains after playback, but the live prefix
        // disappears as soon as the bounded playback/tail ends.
        let prefix = potentialTTSActive && !hasAnnotatedWords
            ? Text("Potential ignore · ").foregroundColor(amber) : Text("")
        return parts.enumerated().reduce(prefix) { result, entry in
            let part: Text
            switch entry.element {
            case .speech(let speech):
                part = Text(speech)
            case .potentialTTS(let speech):
                part = Text("Potential ignore: " + speech)
                    .foregroundColor(amber)
            case .selection(let preview):
                // RecorderContextColor mirrors this cyan and the screenshot purple
                // below for the Recording Outline's acceptance lap. — Claude Opus 5.5
                part = Text("\(String(localized: "Selected Text")): \(preview)")
                    .foregroundColor(dimsContextUntilSpeechArrives ? waitingContext : RecorderContextColor.selection.opacity(0.8))
            case .screenshot(let filename):
                part = Text("\(String(localized: "Screenshot")): \(filename)")
                    .foregroundColor(dimsContextUntilSpeechArrives ? waitingContext : RecorderContextColor.screenshot.opacity(0.95))
            }
            return result + (entry.offset == 0 ? Text("") : Text("  ")) + part
        }
    }

    var body: some View {
        // One snapshot per body evaluation: both Text construction and scrolling
        // use the same ordered parts. Rebuilding it four times per partial crowded
        // the main thread and delayed the independently observed audio meter.
        let parts = cachedPreviewParts ?? LiveSelectionReference.previewParts(selectionReferences, with: text)
        // Both frames use one TextKit measurement, including long typed runs.
        // Found and fixed by GPT-6.1 Sol.
        let editorHeight = self.editorHeight
        VStack(spacing: 0) {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // One chronological stream keeps each highlight between the
                // speech before and after it. The old pinned latest-selection
                // strip lost earlier highlights and made new ones jump to top.
                previewText(parts)
                    .font(.system(size: MiniRecorderLayoutMetrics.liveTranscriptFontSize))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    // Keep the entire draggable transcript active after the
                    // user stretches a short preview. Its editable line and
                    // control bar remain separate. — GPT-6.3 Astra
                    .frame(minHeight: dragsWindow ? max(0, height - editorHeight) : nil, alignment: .topLeading)
                    .overlay {
                        if dragsWindow {
                            // The read-only preview is a drag handle, not the
                            // editable NSTextView below. Keep this INSIDE the
                            // scroll document so wheel input still scrolls it.
                            RecorderPanelDragSurface(resetsPlacementOnDoubleClick: true, onClick: {
                                if typedInput != nil { typingFocusRequest = UUID() }
                            })
                        }
                    }
                    .id("bottom")
            }
            .frame(height: max(0, height - editorHeight))
            .contentShape(Rectangle())
            .onTapGesture {
                if typedInput != nil { typingFocusRequest = UUID() }
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: height > 120 ? 0.06 : 0.18),
                        .init(color: .black, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: parts) {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        if let typedInput {
            ZStack(alignment: .topLeading) {
                if typedInput.wrappedValue.isEmpty {
                    Text("Click to type")
                        .font(.system(size: MiniRecorderLayoutMetrics.liveTranscriptFontSize))
                        .foregroundColor(.white.opacity(0.35))
                        .padding(.horizontal, 17)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                }
                RecorderTypedInput(text: typedInput, focusRequest: typingFocusRequest,
                                   onEndEditing: onEndTyping, typingFocus: typingFocus,
                                   typingUndo: typingUndo,
                                   onSubmit: onSubmitTyping,
                                   onFinishWithoutPasting: onFinishTypingWithoutPasting)
            }
            // The removed Unfocus control used a reserved gutter. The editor
            // now owns that width; measurement must use the same full width.
            .frame(height: editorHeight)
        }
        }
        .transaction { $0.disablesAnimations = true }
    }
}

/// Pause the same capture, not microphone-off typing, finalization, or playback.
/// Wait for the engine's real state change before presenting Play; every mirrored
/// HUD observes that one session and disables the control during the transition.
struct RecorderPauseButton<S: RecorderStateProvider & ObservableObject>: View {
    @ObservedObject var stateProvider: S
    var symbolName: String { stateProvider.recordingState == .paused ? "play.fill" : "pause.fill" }
    var actionTitle: String {
        stateProvider.recordingState == .paused
            ? String(localized: "Resume recording") : String(localized: "Pause recording")
    }
    var body: some View {
        Button(action: stateProvider.togglePause) {
            Image(systemName: symbolName)
                .font(.system(size: 12))
                .foregroundStyle(stateProvider.recordingState == .paused ? .white : .white.opacity(0.75))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(SurfActionStyle())
        .disabled(stateProvider.microphoneTransitionPending || !stateProvider.recordingState.isRecordingOrPaused)
        .help(actionTitle)
        .accessibilityLabel(actionTitle)
        .accessibilityIdentifier("recorder-pause-resume")
    }
}

/// Capture control, not a finish action or a global system microphone mute.
struct RecorderMicrophoneButton<S: RecorderStateProvider & ObservableObject>: View {
    @ObservedObject var stateProvider: S
    var body: some View {
        Button(action: stateProvider.toggleMicrophone) {
            Image(systemName: stateProvider.microphoneOff ? "mic.slash.fill" : "mic.fill")
                .font(.system(size: 12))
                .foregroundStyle(stateProvider.microphoneOff ? .orange : .white.opacity(0.75))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(SurfActionStyle())
        .disabled(stateProvider.microphoneTransitionPending || stateProvider.recordingState == .starting)
        .help(stateProvider.microphoneOff ? String(localized: "Turn microphone on") : String(localized: "Turn microphone off"))
        .accessibilityLabel(stateProvider.microphoneOff ? String(localized: "Turn microphone on") : String(localized: "Turn microphone off"))
    }
}

/// Keep the speaker separate from microphone capture and input selection.
/// All mirrored bars observe the same switch. — GPT-6.3 Astra
struct RecorderSoundEffectsButton: View {
    @ObservedObject var effects: RecorderSoundEffects = .shared

    var body: some View {
        let action = effects.muted ? String(localized: "Turn sound effects on") : String(localized: "Turn sound effects off")
        Button {
            do {
                try effects.toggle()
            } catch {
                NotificationManager.shared.showNotification(
                    title: String(localized: "Couldn’t save sound effects setting"), type: .error, playSound: false)
            }
        } label: {
            Image(systemName: effects.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 12))
                .foregroundStyle(effects.muted ? .orange : .white.opacity(0.75))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(SurfActionStyle())
        .help(action)
        .accessibilityLabel(action)
        .accessibilityHint("Includes the Codex send gong")
        .accessibilityIdentifier("recorder-sound-effects")
    }
}

// MARK: - Recording Input

/// Keep the existing microphone-off button separate from input selection. Only
/// confirmed recorder metadata labels the active device; opening this native menu
/// uses the standard menu instead of custom keyboard-focus handling. — GPT-6.1 Sol
struct RecorderMicrophoneControls<S: RecorderStateProvider & ObservableObject>: View {
    @ObservedObject var stateProvider: S
    let recorder: Recorder
    @ObservedObject var input: RecorderInputDeviceState
    @ObservedObject private var devices = AudioDeviceManager.shared
    var inputNameWidth: CGFloat

    init(stateProvider: S, recorder: Recorder, inputNameWidth: CGFloat = 144) {
        self.stateProvider = stateProvider
        self.recorder = recorder
        self.input = recorder.inputDeviceState
        self.inputNameWidth = inputNameWidth
    }

    var body: some View {
        let selectionCaptureID = input.captureID
        HStack(spacing: 2) {
            if stateProvider.canTypeInHUD {
                RecorderMicrophoneButton(stateProvider: stateProvider)
            } else {
                Image(systemName: "mic.fill")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            RecorderMicrophoneInputMenu(
                selectedDevice: input.device,
                devices: devices.availableDevices.compactMap {
                    RecordingInputDeviceSnapshot(name: $0.name, uid: $0.uid)
                },
                selectedSource: devices.recordingInputSource,
                systemDefaultDeviceName: devices.getSystemDefaultDeviceName(),
                labelWidth: max(24, inputNameWidth - 26),
                disabled: input.isSwitching || stateProvider.microphoneTransitionPending
                    || stateProvider.recordingState == .starting
            ) { source in
                Task { @MainActor in
                    guard stateProvider.recordingState.isRecordingOrPaused,
                          !stateProvider.captureFinishRequested,
                          !stateProvider.microphoneTransitionPending else { return }
                    await recorder.selectInputDevice(source, for: selectionCaptureID)
                }
            }
            RecorderSoundEffectsButton()
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Device names are supplied by the existing input list. The label changes only
/// after AUHAL accepts the choice, never optimistically on a menu click. — GPT-6.1 Sol
struct RecorderMicrophoneInputMenu: View {
    let selectedDevice: RecordingInputDeviceSnapshot?
    let devices: [RecordingInputDeviceSnapshot]
    var selectedSource: MicrophoneSourceSelection? = nil
    var systemDefaultDeviceName: String? = nil
    var labelWidth: CGFloat = 144
    var disabled = false
    let onSelect: (MicrophoneSourceSelection) -> Void

    var body: some View {
        MicrophoneSourceMenu(selection: selectedSource ?? selectedDevice.map { .device($0.uid) },
            devices: devices, systemDefaultDeviceName: systemDefaultDeviceName,
            label: selectedDevice?.name ?? String(localized: "Microphone"), onSelect: onSelect)
        .menuStyle(.borderlessButton)
        // The recorder is black in either system appearance. Native Menu labels
        // inherited Aqua's dark ink despite foregroundStyle, hiding the input
        // name. Keep this control dark without changing the app/system theme.
        // Found and fixed by GPT-6.1 Sol.
        .environment(\.colorScheme, .dark)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.8))
        .frame(width: labelWidth, height: 24, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(disabled)
        .accessibilityIdentifier("recorder-microphone-input")
    }
}

// MARK: - Current App + Paste Destination

/// A short, deliberate confirmation effect for destination actions. The app icon
/// fades up, lands with two restrained beats, then leaves no persistent decoration.
/// Scale is disabled under Reduce Motion while the useful light confirmation remains.
private struct RecorderIconActionPulseModifier: ViewModifier {
    let trigger: UUID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glowStrength: CGFloat = 0
    @State private var iconScale: CGFloat = 1
    @State private var iconOpacity: Double = 1
    @State private var pulseTask: Task<Void, Never>?

    private let neon = Color(red: 0.20, green: 0.91, blue: 1.00)

    func body(content: Content) -> some View {
        content
            .opacity(iconOpacity)
            .scaleEffect(iconScale)
            .background {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(neon.opacity(0.22 * Double(glowStrength)))
                    .scaleEffect(1 + (0.52 * glowStrength))
                    .blur(radius: 5)
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .stroke(
                        neon.opacity(0.95 * Double(glowStrength)),
                        lineWidth: 0.7 + glowStrength
                    )
                    .scaleEffect(1 + (0.24 * glowStrength))
                    .shadow(
                        color: neon.opacity(0.90 * Double(glowStrength)),
                        radius: 2 + (6 * glowStrength)
                    )
                    .shadow(
                        color: Color.blue.opacity(0.56 * Double(glowStrength)),
                        radius: 5 + (7 * glowStrength)
                    )
                    .allowsHitTesting(false)
            }
            .onChange(of: trigger) {
                guard trigger != nil else { return }
                startPulse()
            }
            .onDisappear {
                pulseTask?.cancel()
                pulseTask = nil
            }
    }

    private func startPulse() {
        pulseTask?.cancel()
        let shouldReduceMotion = reduceMotion

        var resetTransaction = Transaction()
        resetTransaction.disablesAnimations = true
        withTransaction(resetTransaction) {
            glowStrength = 0
            iconScale = shouldReduceMotion ? 1 : 0.82
            iconOpacity = shouldReduceMotion ? 0.68 : 0.42
        }

        pulseTask = Task { @MainActor in
            withAnimation(.easeOut(duration: 0.16)) {
                glowStrength = shouldReduceMotion ? 0.76 : 1
                iconScale = shouldReduceMotion ? 1 : 1.12
                iconOpacity = 1
            }

            do { try await Task.sleep(nanoseconds: 170_000_000) } catch { return }

            if shouldReduceMotion {
                withAnimation(.easeOut(duration: 0.42)) {
                    glowStrength = 0
                }
                return
            }

            withAnimation(.easeInOut(duration: 0.18)) {
                glowStrength = 0.44
                iconScale = 0.96
            }

            do { try await Task.sleep(nanoseconds: 190_000_000) } catch { return }

            withAnimation(.easeOut(duration: 0.16)) {
                glowStrength = 0.82
                iconScale = 1.07
            }

            do { try await Task.sleep(nanoseconds: 170_000_000) } catch { return }

            withAnimation(.easeOut(duration: 0.42)) {
                glowStrength = 0
                iconScale = 1
                iconOpacity = 1
            }
        }
    }
}

private extension View {
    func recorderIconActionPulse(trigger: UUID?) -> some View {
        modifier(RecorderIconActionPulseModifier(trigger: trigger))
    }
}

struct CurrentFocusApplicationIndicator: View {
    @ObservedObject private var activeWindowService = ActiveWindowService.shared
    let actionPulseID: UUID?
    private let iconSize: CGFloat = 20

    init(actionPulseID: UUID? = nil) {
        self.actionPulseID = actionPulseID
    }

    private var application: NSRunningApplication? {
        if let currentApplication = activeWindowService.currentApplication,
           !currentApplication.isTerminated {
            return currentApplication
        }

        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication,
              frontmostApplication.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return nil
        }
        return frontmostApplication
    }

    private var helpText: String {
        if let application {
            return "Currently focused: \(application.localizedName ?? application.bundleIdentifier ?? String(localized: "Unknown app"))"
        }
        return String(localized: "Currently focused app unavailable")
    }

    var body: some View {
        Group {
            if let application, let applicationIcon = application.icon {
                Image(nsImage: applicationIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: iconSize, height: iconSize)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
            }
        }
        .frame(width: iconSize, height: iconSize)
        .recorderIconActionPulse(trigger: actionPulseID)
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

struct PasteDestinationIndicator: View {
    enum Context: Equatable {
        case nextTrackStop
        case pendingPaste
    }

    let target: FocusLockService.Target?
    let context: Context
    let actionPulseID: UUID?
    private let iconSize: CGFloat = 20

    init(
        target: FocusLockService.Target?,
        context: Context,
        actionPulseID: UUID? = nil
    ) {
        self.target = target
        self.context = context
        self.actionPulseID = actionPulseID
    }

    private var helpText: String {
        guard let target else {
            return context == .nextTrackStop
                ? String(localized: "Next Track has no recording-start input — focus an editable input before starting")
                : String(localized: "Pending transcription has no valid paste input")
        }
        switch context {
        case .nextTrackStop:
            return "Next Track → \(target.displayInfo.applicationName) — \(target.displayInfo.inputName)"
        case .pendingPaste:
            return "Pending paste → \(target.displayInfo.applicationName) — \(target.displayInfo.inputName)"
        }
    }

    var body: some View {
        Group {
            if let target, let applicationIcon = target.displayInfo.applicationIcon {
                Image(nsImage: applicationIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
            } else if target != nil {
                Image(systemName: "app.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: iconSize, height: iconSize)
                    .background(Color.white.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.Status.warningStrong)
                    .frame(width: iconSize, height: iconSize)
                    .background(AppTheme.Status.warningStrong.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
            }
        }
        .frame(width: iconSize, height: iconSize)
        .recorderIconActionPulse(trigger: actionPulseID)
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }
}

// MARK: - Recorder Status Display

struct RecorderStatusDisplay: View {
    let currentState: RecordingState
    let completionDisposition: RecordingCompletionDisposition
    @ObservedObject var recorder: Recorder
    let menuBarHeight: CGFloat?
    let realtimeStreamSleeping: Bool
    let waveformPulse: RecorderContextAcceptancePulse?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fillsWaveformWidth: Bool

    init(
        currentState: RecordingState,
        completionDisposition: RecordingCompletionDisposition,
        recorder: Recorder,
        menuBarHeight: CGFloat? = nil,
        realtimeStreamSleeping: Bool = false,
        waveformPulse: RecorderContextAcceptancePulse? = nil,
        fillsWaveformWidth: Bool = false
    ) {
        self.currentState = currentState
        self.completionDisposition = completionDisposition
        self.recorder = recorder
        self.menuBarHeight = menuBarHeight
        self.realtimeStreamSleeping = realtimeStreamSleeping
        self.waveformPulse = waveformPulse
        self.fillsWaveformWidth = fillsWaveformWidth
    }

    var body: some View {
        Group {
            if let progress = ProcessingStatusDisplay(state: currentState, disposition: completionDisposition) {
                progress.transition(.opacity)
            } else if completionDisposition == .clipboardOnly {
                // A provisional double press can still become Pause before Stop.
                ClipboardOnlyLabel().transition(.opacity)
            } else if currentState == .recording {
                // Observe the 30 Hz audio meter only in this tiny waveform subtree.
                // The parent recorder cards include streaming text, icons, controls,
                // and layout animations and must not all redraw for every meter tick.
                AudioVisualizer(audioMeter: recorder.audioMeter, color: .white, isActive: true,
                                fillsAvailableWidth: fillsWaveformWidth,
                                tint: RecorderWaveformTint.at(recorder.waveformFrameDate,
                                                             pulse: waveformPulse, reducedMotion: reduceMotion))
                    .onChange(of: waveformPulse?.id, initial: true) {
                        recorder.showWaveformPulse(waveformPulse, reducedMotion: reduceMotion)
                    }
                    .scaleEffect(y: menuBarHeight != nil ? min(1.0, (menuBarHeight! - 8) / 25) : 1.0, anchor: .center)
                    // The waveform keeps moving while GPT Live sleeps because capture
                    // continues. An overlay (not extra width) marks the resting network
                    // stream without shifting the mirrored panels' layout or adding
                    // routine status text above the waveform.
                    .overlay(alignment: .bottomTrailing) {
                        if realtimeStreamSleeping {
                            RealtimeStreamSleepingBadge()
                                .transition(.opacity)
                        }
                    }
                    .transition(.opacity)
            } else if currentState == .paused {
                // Pause is visible without adding routine status text above the
                // waveform. The amber symbol appears on every mirrored recorder.
                Image(systemName: "pause.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.Status.warningStrong)
                    .frame(width: 40, height: 20)
                    .transition(.opacity)
            } else {
                // Reserve the idle slot without suggesting that it contains sound.
                Color.clear
                    .frame(width: AudioVisualizerLayout.width, height: AudioVisualizerLayout.minimumBarHeight)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        // A finish press swaps waveform for loading on this update; keep the
        // spinner's own rotation, but do not fade the acknowledgement in late.
        .animation(currentState.isProcessing ? nil : .easeInOut(duration: 0.2), value: currentState)
        .animation(.easeInOut(duration: 0.15), value: completionDisposition)
        .animation(.easeInOut(duration: 0.2), value: realtimeStreamSleeping)
    }
}

/// Marks that GPT Live is not receiving audio during clearly quiet recording. Opacity
/// is the only animation, so Reduce Motion needs no separate variant. The same text is
/// the tooltip and the VoiceOver label; it states that capture continues so the symbol
/// is never mistaken for Pause or microphone-off.
struct RealtimeStreamSleepingBadge: View {
    static var helpText: String {
        String(localized: "GPT Live sleeping. Recording continues.")
    }

    var body: some View {
        Image(systemName: "moon.zzz.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white.opacity(0.85))
            .padding(2)
            .background(Circle().fill(Color.black.opacity(0.85)))
            .help(Self.helpText)
            .accessibilityLabel(Text(Self.helpText))
    }
}

// MARK: - Assistant Response Panel

struct AssistantPanelView: View {
    @ObservedObject var session: AssistantSession
    let liveFollowUpText: String
    let onSend: (String) -> Void
    var height: CGFloat = MiniRecorderLayoutMetrics.assistantPanelHeight

    @State private var draftMessage = ""
    @FocusState private var isFollowUpFieldFocused: Bool

    private let horizontalPadding: CGFloat = 20
    private let followUpTextColor = Color.white.opacity(0.9)

    private var statusText: String? {
        switch session.phase {
        case .responding, .sendingFollowUp:
            return String(localized: "Thinking")
        case .failed(let message):
            return message
        case .inactive, .ready:
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            messageList
            followUpRow
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 10)
        .frame(height: height)
        .onAppear(perform: focusFollowUpFieldIfAvailable)
        .onChange(of: session.phase) {
            focusFollowUpFieldIfAvailable()
        }
    }

    private var fullConversationText: String {
        session.messages.map { msg in
            let prefix = msg.role == .user ? "You" : "Assistant"
            return "\(prefix): \(msg.content)"
        }.joined(separator: "\n\n")
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(session.messages) { message in
                        AssistantMessageBubble(message: message)
                            .id(message.id)
                    }

                    if let statusText {
                        Text(statusText)
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.62))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("status")
                    }
                }
                .padding(.vertical, 2)
                .overlay(alignment: .topLeading) {
                    if !session.messages.isEmpty {
                        CopyIconButton(textToCopy: fullConversationText)
                            .scaleEffect(0.72)
                    }
                }
            }
            .onChange(of: session.messages.count) {
                scrollToBottom(proxy)
            }
            .onChange(of: session.phase) {
                scrollToBottom(proxy)
            }
        }
    }

    private var followUpRow: some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                if shouldShowLiveFollowUpText {
                    Text(liveFollowUpText)
                        .font(.system(size: 12))
                        .foregroundStyle(followUpTextColor)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .allowsHitTesting(false)
                }

                TextField("", text: $draftMessage)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(followUpTextColor)
                    .tint(followUpTextColor)
                    .disabled(!session.canSendFollowUp)
                    .focused($isFollowUpFieldFocused)
                    .onSubmit(sendDraftMessage)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Button(action: sendDraftMessage) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(canSendDraft ? .black : .white.opacity(0.35))
                    .frame(width: 24, height: 24)
                    .background(canSendDraft ? Color.white.opacity(0.88) : Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(SurfActionStyle())
            .disabled(!canSendDraft)
            .help("Send follow up")
        }
    }

    private var shouldShowLiveFollowUpText: Bool {
        draftMessage.isEmpty &&
            !liveFollowUpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSendDraft: Bool {
        session.canSendFollowUp &&
            !draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraftMessage() {
        let trimmed = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.canSendFollowUp, !trimmed.isEmpty else { return }
        draftMessage = ""
        onSend(trimmed)
        focusFollowUpFieldIfAvailable()
    }

    private func focusFollowUpFieldIfAvailable() {
        guard session.canSendFollowUp else { return }
        DispatchQueue.main.async {
            isFollowUpFieldFocused = true
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.18)) {
                if let last = session.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                } else {
                    proxy.scrollTo("status", anchor: .bottom)
                }
            }
        }
    }
}

private struct AssistantMessageBubble: View {
    let message: AssistantDisplayMessage

    private var isUser: Bool {
        message.role == .user
    }

    var body: some View {
        HStack {
            if isUser {
                Spacer(minLength: 36)
            }

            MarkdownContentView(
                message.content,
                fontSize: 12,
                foregroundColor: .white.opacity(isUser ? 0.92 : 0.86),
                alignment: .leading
            )
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(isUser ? Color.white.opacity(0.16) : Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if !isUser {
                        CopyIconButton(textToCopy: message.content)
                            .scaleEffect(0.72)
                            .padding(0)
                    }
                }
                .help(isUser ? message.content : "")

            if !isUser {
                Spacer(minLength: 36)
            }
        }
    }
}
