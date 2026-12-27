import AppKit
import Combine
import SwiftUI

/// The switch, and what is missing when it is on. Setting up Wand Receiver is offered here
/// and nowhere else: no window, notice or sound may interrupt a recording to suggest it.
/// Wand Receiver is looked up only while this page is on screen. — Claude Opus 5.6
struct WandRecordingFireSettings: View {
    @AppStorage(WandRecordingFirePreference.key)
    private var enabled = WandRecordingFirePreference.defaultValue
    @ObservedObject private var fire = WandRecordingFire.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let receiverChanges = NSWorkspace.shared.notificationCenter
        .publisher(for: NSWorkspace.didLaunchApplicationNotification)
        .merge(with: NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification))
        .filter { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            return app?.bundleIdentifier == WandReceiverApp.bundleID
        }

    var body: some View {
        Toggle("Magic Wand fire when recording", isOn: $enabled)
            .onChange(of: enabled) {
                fire.preferenceChanged()
                fire.check()
            }
            .onAppear { fire.check() }
            .onReceive(Self.receiverChanges) { _ in fire.check() }
            // Coming back from the browser or from Wand Receiver.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                fire.check()
            }
        Text("The fire stays at your pointer while the microphone is on. It works without a Wand and uses your Magic Trail settings in Wand Receiver.")
            .settingsDescription()
        if enabled { setup }
    }

    @ViewBuilder
    private var setup: some View {
        switch fire.receiver {
        case .checking:
            EmptyView()
        case .ready:
            if reduceMotion {
                Text("Reduce Motion is on, so the fire is hidden.").settingsDescription()
            }
        case .missing:
            row("Set up Wand Receiver to see the fire.") {
                Link("Agentic System", destination: WandReceiverApp.agenticSystem)
                Link("Get Wand Receiver", destination: WandReceiverApp.receiverDownload)
            }
        case .closed:
            row("Wand Receiver is closed.") { openButton }
        case .outdated:
            row("Update Wand Receiver to see the fire.") {
                Link("Get Wand Receiver", destination: WandReceiverApp.receiverDownload)
                openButton
            }
        case .trailOff:
            row("Turn on Show trail in Wand Receiver to see the fire.") { openButton }
        case .fireOff:
            row("The recording effect is off under Magic Trail in Wand Receiver.") { openButton }
        case .paused:
            row("Wand actions are paused, so the fire is hidden.") { openButton }
        }
    }

    private var openButton: some View {
        Button("Open Wand Receiver") { fire.openReceiver() }
    }

    private func row<Actions: View>(_ text: LocalizedStringKey,
                                    @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 10) {
            Text(text).settingsDescription()
            Spacer()
            actions()
        }
    }
}
