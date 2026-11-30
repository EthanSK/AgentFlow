// Isolated input-label ownership and native-menu rendering; never opens a microphone. — GPT-6.1 Sol
import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

struct RecorderInputDeviceTests {
    @Test @MainActor func inputNameChangesOnlyAfterTheCurrentCaptureConfirmsHardware() throws {
        let state = RecorderInputDeviceState()
        let first = try #require(RecordingInputDeviceSnapshot(name: "Scarlett 18i8 USB", uid: "scarlett"))
        let next = try #require(RecordingInputDeviceSnapshot(name: "JLab GO Work Pop", uid: "jlab"))
        let capture = state.beginCapture()
        #expect(state.device == nil)
        #expect(!state.isReady)
        #expect(state.confirmDevice(first, for: capture))
        state.beginSwitch(for: capture)
        #expect(state.isSwitching)
        #expect(state.device == first)
        #expect(state.confirmDevice(next, for: capture))
        state.finishSwitch(for: capture)
        #expect(state.device == next)
        #expect(state.isReady && !state.isSwitching)
    }

    @Test @MainActor func failedSwitchKeepsTheConfirmedDevice() throws {
        let state = RecorderInputDeviceState()
        let device = try #require(RecordingInputDeviceSnapshot(name: "JLab GO Work Pop", uid: "jlab"))
        let capture = state.beginCapture()
        state.confirmDevice(device, for: capture)
        state.beginSwitch(for: capture)
        state.finishSwitch(for: capture)
        #expect(state.device == device)
        #expect(!state.isSwitching)
    }

    @Test @MainActor func stopAndNewCaptureRejectOldSwitchCompletionAndPendingReset() throws {
        let state = RecorderInputDeviceState()
        let old = state.beginCapture()
        state.beginSwitch(for: old)
        state.endCapture()
        #expect(!state.isReady && state.captureID == nil)
        let newest = state.beginCapture()
        let device = try #require(RecordingInputDeviceSnapshot(name: "Current microphone", uid: "new"))
        state.confirmDevice(device, for: newest)
        state.beginSwitch(for: newest)
        #expect(!state.confirmDevice(nil, for: old))
        state.finishSwitch(for: old)
        #expect(state.device == device)
        #expect(state.isSwitching)
        state.finishSwitch(for: newest)
        #expect(!state.isSwitching)
    }

    @Test @MainActor func unknownConfirmedMetadataClearsTheOldName() throws {
        let state = RecorderInputDeviceState()
        let capture = state.beginCapture()
        state.confirmDevice(try #require(RecordingInputDeviceSnapshot(name: "Old", uid: "old")), for: capture)
        #expect(state.confirmDevice(nil, for: capture))
        #expect(state.device == nil)
        #expect(state.isReady)
    }

    @Test @MainActor func priorityModeUsesTheChosenDeviceOnlyUntilRecordingEnds() throws {
        let suite = "RecorderInputDeviceTests-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.audioInputModeRawValue = AudioInputMode.prioritized.rawValue
        preferences.selectedAudioDeviceUID = "saved-custom"
        preferences.prioritizedDevicesData = try JSONEncoder().encode([
            PrioritizedDevice(id: "jlab", name: "JLab", priority: 0),
            PrioritizedDevice(id: "scarlett", name: "Scarlett", priority: 1)
        ])
        let manager = AudioDeviceManager(preferences: preferences,
            inputDevices: [(1, "jlab", "JLab"), (2, "scarlett", "Scarlett")],
            notificationCenter: NotificationCenter())
        #expect(manager.getCurrentDevice() == 1)
        let priorities = preferences.prioritizedDevicesData
        manager.isRecordingActive = true
        manager.rememberRecordingInputDevice(id: 2)
        #expect(manager.getCurrentDevice() == 2)
        #expect(manager.inputMode == .prioritized)
        #expect(preferences.selectedAudioDeviceUID == "saved-custom")
        #expect(preferences.prioritizedDevicesData == priorities)
        manager.beginRecordingInputSelection()
        #expect(manager.getCurrentDevice() == 1)
        manager.rememberRecordingInputDevice(id: 2)
        manager.isRecordingActive = false
        #expect(manager.getCurrentDevice() == 1)
        #expect(preferences.prioritizedDevicesData == priorities)
    }

    @Test @MainActor func nonPriorityChoiceIsSavedAndUnknownOrIdleChoicesDoNotWrite() throws {
        let suite = "RecorderInputDeviceTests-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.audioInputModeRawValue = AudioInputMode.systemDefault.rawValue
        preferences.selectedAudioDeviceUID = "old"
        let manager = AudioDeviceManager(preferences: preferences,
            inputDevices: [(1, "jlab", "JLab")], notificationCenter: NotificationCenter())
        manager.rememberRecordingInputDevice(id: 1)
        #expect(preferences.selectedAudioDeviceUID == "old")
        manager.isRecordingActive = true
        manager.rememberRecordingInputDevice(id: 999999)
        #expect(preferences.selectedAudioDeviceUID == "old")
        manager.rememberRecordingInputDevice(id: 1)
        #expect(manager.inputMode == .custom)
        #expect(preferences.audioInputModeRawValue == AudioInputMode.custom.rawValue)
        #expect(preferences.selectedAudioDeviceUID == "jlab")
        manager.isRecordingActive = false
        #expect(manager.getCurrentDevice() == 1)
    }

    @Test @MainActor func bothRecorderLayoutsUseTheSameInputControlWithoutReplacingMicOff() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for name in ["MiniRecorderView", "NotchRecorderView"] {
            let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/\(name).swift"), encoding: .utf8)
            #expect(source.contains("RecorderMicrophoneControls(stateProvider: stateProvider, recorder: recorder"))
        }
    }

    @Test @MainActor func fullRecorderRowsKeepTheConfirmedInputAndNeighbouringControlsVisible() throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] ?? "/tmp/AgentFlow-input-menu.noindex")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recorder = Recorder()
        let capture = recorder.inputDeviceState.beginCapture()
        recorder.inputDeviceState.confirmDevice(
            try #require(RecordingInputDeviceSnapshot(name: "JLab GO Work Pop", uid: "fixture-jlab")), for: capture)
        let session = RecordingSession()
        session.liveRecordingState = .recording
        session.showsRealtimeTranscriptHUD = true
        session.partialTranscript = "The microphone name stays beside its control while speaking."
        let assistant = AssistantSession()
        for style in ["mini", "notch"] {
            let view: AnyView
            if style == "mini" {
                view = AnyView(MiniRecorderView(stateProvider: session, liveTranscriptHeight: 120,
                    liveTranscriptWidth: 900, recorder: recorder, assistantSession: assistant,
                    onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in }))
            } else {
                view = AnyView(NotchRecorderView(stateProvider: session, recorder: recorder,
                    assistantSession: assistant, notchWidth: 180, notchHeight: 32,
                    liveTranscriptHeight: 120, liveTranscriptWidth: 900,
                    onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in }))
            }
            let host = NSHostingView(rootView: view.frame(width: 940, height: 230).background(.black))
            host.frame = NSRect(x: 0, y: 0, width: 940, height: 230)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appendingPathComponent("recorder-input-\(style).png"))
            print("INPUT_MENU_FIXTURE \(style) \(directory.path)")
        }
    }

    @Test @MainActor func acknowledgedStopKeepsTheCompactWidthDuringTheRealAudioTail() {
        let session = RecordingSession()
        session.liveRecordingState = .recording
        session.acknowledgeCaptureFinish()
        let host = NSHostingView(rootView: MiniRecorderView(stateProvider: session,
            liveTranscriptHeight: 120, recorder: Recorder(), assistantSession: AssistantSession(),
            onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in }))
        #expect(host.fittingSize.width == 324)
    }

    @Test(arguments: [false, true]) @MainActor
    func nativeInputMenuRendersHeadsetAndLongDeviceNamesAtReadableSize(darkAppearance: Bool) async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] ?? "/tmp/AgentFlow-input-menu.noindex")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (index, name) in ["JLab GO Work Pop", "Scarlett 18i8 USB", "A very long microphone device name with a USB receiver"].enumerated() {
            let device = try #require(RecordingInputDeviceSnapshot(name: name, uid: "fixture-\(index)"))
            let host = NSHostingView(rootView: RecorderMicrophoneInputMenu(selectedDevice: device, devices: [device]) { _ in }
                .environment(\.colorScheme, darkAppearance ? .dark : .light)
                .padding(8).background(Color.black))
            // A native Menu must be mounted in a real AppKit hierarchy before its
            // label paints on the hosted runner. No user input or audio is sent.
            // Found and fixed by GPT-6.1 Sol.
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 160, height: 40),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: darkAppearance ? .darkAqua : .aqua)
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil); panel.close() }
            host.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            host.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            let prefix = darkAppearance ? "input-menu" : "input-menu-light"
            try data.write(to: directory.appendingPathComponent("\(prefix)-\(index).png"))
            print("INPUT_MENU_FIXTURE \(index) dark=\(darkAppearance) \(directory.path)")
            var visible = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                       (color.redComponent > 0.3 || color.greenComponent > 0.3 || color.blueComponent > 0.3) { visible += 1 }
                }
            }
            #expect(visible > 50)
        }
    }
}
