import CoreAudio
import SwiftUI

struct AudioSetupView: View {
    @ObservedObject private var audioDeviceManager = AudioDeviceManager.shared
    @ObservedObject private var effects = RecorderSoundEffects.shared
    @ObservedObject private var mediaController = MediaController.shared
    @ObservedObject private var playbackController = PlaybackController.shared
    // Opt-in. The requesting user's installation may enable it after validation.
    // Read once per recording when its realtime session is created.
    @AppStorage(RealtimeSilenceSleepPolicy.userDefaultsKey)
    private var sleepsGPTLiveDuringSilence = RealtimeSilenceSleepPolicy.defaultEnabled
    @AppStorage(RecordingStopDelay.preferenceKey)
    private var recordingStopDelayMilliseconds = RecordingStopDelay.defaultMilliseconds
    @AppStorage(CodexRecordingTarget.preferenceKey) private var queueToCodexChat = false
    @State private var microphoneSourceBeforePriorityOrder: MicrophoneSourceSelection = .systemDefault
    @State private var refreshIconRotation = 0.0

    var body: some View {
        AppSettingsForm(title: ViewType.audio.title) {
            Section {
                inputSettingsRows
            } header: {
                Text("Audio Input")
            }

            if usesPriorityOrder {
                Section {
                    priorityOrderRows
                } header: {
                    Text("Priority Order")
                }
            }

            Section {
                Toggle("Mute when undocked", isOn: Binding(
                    get: { effects.muteWhenUndocked },
                    set: { effects.setMuteWhenUndocked($0, docked: RecorderSoundDock.current) }
                ))
                .help("Sound effects come back when you connect power and an external display. The recorder speaker button overrides this until you dock or undock.")
                .accessibilityIdentifier("soundEffects.muteWhenUndocked")
                CustomSoundSettingsView()
                RecordingPicksToggle(library: .shared)
                RecordingSoundsRow()
            } header: {
                Text("Sound Effects")
            }

            Section {
                Toggle("Send to the Codex chat open when recording starts", isOn: $queueToCodexChat)
                    .help("Copies the prompt and queues it in the original chat. A busy chat may send it later. Turn this off to paste in the current chat instead.")

                LabeledContent("Recording Stop Delay") {
                    HStack(spacing: 6) {
                        TextField("Milliseconds", value: $recordingStopDelayMilliseconds,
                                  format: .number.grouping(.never))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                        Text("ms")
                            .foregroundStyle(.secondary)
                    }
                }
                .help("Keep recording for this long after pressing Stop. Enter 0 to stop immediately.")
                .onChange(of: recordingStopDelayMilliseconds) { _, value in
                    let clamped = RecordingStopDelay.clampedMilliseconds(value)
                    if value != clamped { recordingStopDelayMilliseconds = clamped }
                }

                Toggle("Mute Audio While Recording", isOn: $mediaController.isSystemMuteEnabled)

                Toggle("Pause Media While Recording", isOn: $playbackController.isPauseMediaEnabled)

                Toggle(
                    "Pause Spotify on MacBook Speakers",
                    isOn: $playbackController.isPauseMediaOnBuiltInSpeakersEnabled
                )
                .help("When MacBook speakers are the system output, pause the Spotify playback detected at recording start. Agent Flow resumes only the same Spotify process and track.")

                // Network-stream omission for GPT Live Transcribe only; capture and the
                // WAV keep every frame. Synthetic per-session billing probes confirmed
                // no-append gaps save billed audio time; noisy rooms may stay awake.
                Toggle("Sleep GPT Live During Silence", isOn: $sleepsGPTLiveDuringSilence)
                    .help(sleepGPTLiveHelp)

                LabeledContent("Resume Delay") {
                    resumeDelayMenu
                        .disabled(!canEditResumeDelay)
                }
                .foregroundStyle(canEditResumeDelay ? .primary : .secondary)
            } header: {
                Text("Recording Behavior")
            }
        }
        .onAppear {
            RecordingSoundLibrary.shared.reload()
            if !usesPriorityOrder {
                microphoneSourceBeforePriorityOrder = currentMicrophoneSource
            }
        }
    }

    @ViewBuilder
    private var inputSettingsRows: some View {
        Picker("Microphone Mode", selection: inputRouteSelection) {
            Text("Selected Microphone").tag(InputRoute.singleMicrophone)
            Text("Priority Order").tag(InputRoute.priorityOrder)
        }
        .pickerStyle(.menu)

        if !usesPriorityOrder {
            LabeledContent("Microphone") {
                MicrophoneSourceMenu(
                    selection: currentMicrophoneSource,
                    devices: microphoneDevices,
                    systemDefaultDeviceName: audioDeviceManager.getSystemDefaultDeviceName(),
                    label: MicrophoneSourceOption.options(devices: microphoneDevices,
                        systemDefaultDeviceName: audioDeviceManager.getSystemDefaultDeviceName())
                        .first(where: { $0.id == currentMicrophoneSource })?.title ?? systemDefaultSourceTitle
                ) { microphoneSourceSelection.wrappedValue = $0 }
            }
        }

        Button {
            refreshMicrophones()
        } label: {
            Label {
                Text("Refresh Microphones")
            } icon: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(refreshIconRotation))
            }
        }
        .buttonStyle(.borderless)
        .help("Refresh Microphones")
    }

    @ViewBuilder
    private var priorityOrderRows: some View {
        if prioritizedDevicesInDisplayOrder.isEmpty {
            Text("Add microphones in the order Agent Flow should try them.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(prioritizedDevicesInDisplayOrder) { device in
                priorityDeviceRow(for: device)
            }
        }

        if !availableDevicesNotInPriorityOrder.isEmpty {
            ForEach(availableDevicesNotInPriorityOrder, id: \.uid) { device in
                availablePriorityDeviceRow(for: device)
            }
        }
    }

    private var inputRouteSelection: Binding<InputRoute> {
        Binding(
            get: { usesPriorityOrder ? .priorityOrder : .singleMicrophone },
            set: { route in
                switch route {
                case .singleMicrophone:
                    selectSingleMicrophoneMode()
                case .priorityOrder:
                    selectPriorityOrderMode()
                }
            }
        )
    }

    private var microphoneSourceSelection: Binding<MicrophoneSourceSelection> {
        Binding(
            get: { currentMicrophoneSource },
            set: { selection in
                microphoneSourceBeforePriorityOrder = selection
                selectMicrophoneSource(selection)
            }
        )
    }

    private func availablePriorityDeviceRow(for device: (id: AudioDeviceID, uid: String, name: String)) -> some View {
        Button {
            audioDeviceManager.addPrioritizedDevice(uid: device.uid, name: device.name)
        } label: {
            HStack(spacing: 8) {
                Label(device.name, systemImage: "plus.circle")
                    .lineLimit(1)

                Spacer()

                Text("Add")
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SurfActionStyle())
    }

    private func priorityDeviceRow(for prioritizedDevice: PrioritizedDevice) -> some View {
        let device = audioDeviceManager.availableDevices.first { $0.uid == prioritizedDevice.id }
        let isAvailable = device != nil
        let isActive = device.map { audioDeviceManager.getCurrentDevice() == $0.id } ?? false

        return HStack(spacing: 8) {
            Text("\(prioritizedDevice.priority + 1)")
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(prioritizedDevice.name)
                    .foregroundStyle(isAvailable ? .primary : .secondary)
                    .lineLimit(1)

                if !isAvailable {
                    Text("Unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if isActive {
                Label("Active", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }

            HStack(spacing: 4) {
                Button {
                    movePrioritizedDeviceUp(prioritizedDevice)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(prioritizedDevice.id == prioritizedDevicesInDisplayOrder.first?.id)
                .help("Move up")

                Button {
                    movePrioritizedDeviceDown(prioritizedDevice)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(prioritizedDevice.id == prioritizedDevicesInDisplayOrder.last?.id)
                .help("Move down")

                Button {
                    audioDeviceManager.removePrioritizedDevice(id: prioritizedDevice.id)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .help("Remove")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
    }

    private var currentMicrophoneSource: MicrophoneSourceSelection {
        switch audioDeviceManager.inputMode {
        case .systemDefault:
            return .systemDefault
        case .custom:
            if let selectedDeviceUID {
                return .device(selectedDeviceUID)
            }
            return .systemDefault
        case .prioritized:
            return microphoneSourceBeforePriorityOrder
        }
    }

    private func selectMicrophoneSource(_ selection: MicrophoneSourceSelection) {
        switch selection {
        case .systemDefault:
            audioDeviceManager.selectInputMode(.systemDefault)
        case .device(let uid):
            guard let device = audioDeviceManager.availableDevices.first(where: { $0.uid == uid }) else {
                audioDeviceManager.selectInputMode(.systemDefault)
                return
            }
            audioDeviceManager.selectDeviceAndSwitchToCustomMode(id: device.id)
        }
    }

    private func selectSingleMicrophoneMode() {
        selectMicrophoneSource(microphoneSourceBeforePriorityOrder)
    }

    private func selectPriorityOrderMode() {
        if !usesPriorityOrder {
            microphoneSourceBeforePriorityOrder = currentMicrophoneSource
        }
        audioDeviceManager.selectInputMode(.prioritized)
    }

    private var selectedDeviceUID: String? {
        guard let selectedDeviceID = audioDeviceManager.selectedDeviceID else { return nil }
        return audioDeviceManager.availableDevices.first { $0.id == selectedDeviceID }?.uid
    }

    private var systemDefaultSourceTitle: String {
        guard let name = audioDeviceManager.getSystemDefaultDeviceName() else {
            return String(localized: "System Default")
        }
        return String(format: String(localized: "System Default (%@)"), name)
    }

    private var microphoneDevices: [RecordingInputDeviceSnapshot] {
        audioDeviceManager.availableDevices.compactMap {
            RecordingInputDeviceSnapshot(name: $0.name, uid: $0.uid)
        }
    }

    private func refreshMicrophones() {
        withAnimation(.easeInOut(duration: 0.35)) {
            refreshIconRotation += 360
        }
        audioDeviceManager.loadAvailableDevices()
    }

    private var usesPriorityOrder: Bool {
        audioDeviceManager.inputMode == .prioritized
    }

    private var prioritizedDevicesInDisplayOrder: [PrioritizedDevice] {
        audioDeviceManager.prioritizedDevices.sorted { $0.priority < $1.priority }
    }

    private var availableDevicesNotInPriorityOrder: [(id: AudioDeviceID, uid: String, name: String)] {
        audioDeviceManager.availableDevices.filter { device in
            !audioDeviceManager.prioritizedDevices.contains { $0.id == device.uid }
        }
    }

    private var resumeDelayMenu: some View {
        Picker("Resume Delay", selection: $mediaController.audioResumptionDelay) {
            Text("0s").tag(0.0)
            Text("1s").tag(1.0)
            Text("2s").tag(2.0)
            Text("3s").tag(3.0)
            Text("4s").tag(4.0)
            Text("5s").tag(5.0)
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }

    private var sleepGPTLiveHelp: String {
        let seconds = Int(RealtimeSilenceSleepGate.Configuration.gptLiveDefault.trailingQuietSeconds)
        return String(localized: "After \(seconds) seconds without audible sound, words, typing or selections, stop streaming audio to GPT Live Transcribe. Any of these resumes it instantly. Recording keeps all audio.")
    }

    private var canEditResumeDelay: Bool {
        mediaController.isSystemMuteEnabled ||
            playbackController.isPauseMediaEnabled ||
            playbackController.isPauseMediaOnBuiltInSpeakersEnabled
    }

    private func movePrioritizedDeviceUp(_ device: PrioritizedDevice) {
        var devices = prioritizedDevicesInDisplayOrder
        guard let currentIndex = devices.firstIndex(where: { $0.id == device.id }),
              currentIndex > 0
        else { return }

        devices.swapAt(currentIndex, currentIndex - 1)
        updatePriorities(devices)
    }

    private func movePrioritizedDeviceDown(_ device: PrioritizedDevice) {
        var devices = prioritizedDevicesInDisplayOrder
        guard let currentIndex = devices.firstIndex(where: { $0.id == device.id }),
              currentIndex < devices.count - 1
        else { return }

        devices.swapAt(currentIndex, currentIndex + 1)
        updatePriorities(devices)
    }

    private func updatePriorities(_ devices: [PrioritizedDevice]) {
        let updatedDevices = devices.enumerated().map { index, device in
            PrioritizedDevice(id: device.id, name: device.name, priority: index, modelUID: device.modelUID)
        }
        audioDeviceManager.updatePriorities(devices: updatedDevices)
    }
}

struct MicrophoneSourceOption: Identifiable, Equatable {
    let id: MicrophoneSourceSelection
    let title: String

    static func options(devices: [RecordingInputDeviceSnapshot],
                        systemDefaultDeviceName: String?) -> [Self] {
        let title = systemDefaultDeviceName.map {
            String(format: String(localized: "System Default (%@)"), $0)
        } ?? String(localized: "System Default")
        return [Self(id: .systemDefault, title: title)]
            + devices.map { Self(id: .device($0.uid), title: $0.name) }
    }
}

/// One native dropdown supplies Settings and the recording HUD. Its caller owns
/// permanence: Settings saves, while the HUD confirms only a capture-local choice.
struct MicrophoneSourceMenu: View {
    let selection: MicrophoneSourceSelection?
    let devices: [RecordingInputDeviceSnapshot]
    let systemDefaultDeviceName: String?
    let label: String
    let onSelect: (MicrophoneSourceSelection) -> Void

    var body: some View {
        Menu {
            ForEach(MicrophoneSourceOption.options(devices: devices,
                    systemDefaultDeviceName: systemDefaultDeviceName)) { option in
                Button { onSelect(option.id) } label: {
                    if option.id == selection {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Text(label).lineLimit(1).truncationMode(.middle)
        }
    }
}

private enum InputRoute: Hashable {
    case singleMicrophone
    case priorityOrder
}
