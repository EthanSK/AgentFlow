import AppKit
import SwiftUI

/// Presentation only: retry reads and shortcut ownership remain in the capture coordinator.
/// Ethan requested a small attempt/result window on 28 November 2026. It never activates
/// Agent Flow, captures input, or performs another Voice read or command. — GPT-6.1 Sol
struct ChatGPTVoiceControlProgressUpdate: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case checking, confirmed, unconfirmed, dismissed }
    let operationID: UInt64
    let attempt: Int
    let muting: Bool
    let phase: Phase

    var title: String {
        switch phase {
        case .checking: return muting ? "Muting Voice · \(attempt)" : "Restoring Voice · \(attempt)"
        case .confirmed: return muting ? String(localized: "Voice muted") : String(localized: "Voice changes restored")
        case .unconfirmed: return String(localized: "Voice state not confirmed")
        case .dismissed: return ""
        }
    }

    var symbol: String {
        switch phase {
        case .checking: return muting ? "speaker.slash" : "speaker.wave.2"
        case .confirmed: return "checkmark.circle.fill"
        case .unconfirmed: return "questionmark.circle"
        case .dismissed: return ""
        }
    }

    var dismissalDelay: TimeInterval? {
        switch phase {
        case .confirmed: return 0.8
        case .unconfirmed: return 2
        default: return nil
        }
    }
}

/// A delayed old result or timer cannot replace/hide a newer recording's operation.
struct ChatGPTVoiceControlProgressState {
    private(set) var latest: ChatGPTVoiceControlProgressUpdate?

    mutating func accept(_ update: ChatGPTVoiceControlProgressUpdate) -> Bool {
        if let latest {
            guard update.operationID >= latest.operationID else { return false }
            if update.operationID == latest.operationID {
                guard latest.phase == .checking || (latest.phase == .dismissed && latest.attempt == 0),
                      update.attempt >= latest.attempt else { return false }
            }
        }
        latest = update
        return true
    }

    func owns(_ update: ChatGPTVoiceControlProgressUpdate) -> Bool { latest == update }
}

final class ChatGPTVoiceControlProgressPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 276, height: 48),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
    }
}

struct ChatGPTVoiceControlProgressView: View {
    let update: ChatGPTVoiceControlProgressUpdate

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: update.symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(update.phase == .unconfirmed ? Color.orange : Color.white)
                .frame(width: 20)
            Text(update.title)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(width: 276, height: 48)
        .background(.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

@MainActor
final class ChatGPTVoiceControlProgressPresenter {
    static let shared = ChatGPTVoiceControlProgressPresenter()
    private var state = ChatGPTVoiceControlProgressState()
    private(set) var panel: ChatGPTVoiceControlProgressPanel?
    private let defaults: UserDefaults
    private var dismissTask: Task<Void, Never>?
    private var preferenceObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferenceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.preferenceChanged()
            }
        }
    }

    /// Enqueue onto the UI thread without awaiting it from the retry actor. No window
    /// construction or rendering sits on capture startup or shortcut dispatch. — GPT-6.1 Sol
    nonisolated static func publish(_ update: ChatGPTVoiceControlProgressUpdate) {
        DispatchQueue.main.async { shared.receive(update) }
    }

    func receive(_ update: ChatGPTVoiceControlProgressUpdate) {
        guard state.accept(update) else { return }
        dismissTask?.cancel()
        guard update.phase != .dismissed, ChatGPTVoiceControlProgressPreference.isEnabled(in: defaults) else {
            hide()
            return
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { hide(); return }
        let panel = self.panel ?? ChatGPTVoiceControlProgressPanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: ChatGPTVoiceControlProgressView(update: update))
        // Above the recorder area, on the current screen, without becoming key or
        // changing the app/input focus. Reuse one window for all attempts and results.
        panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 138,
                                     y: screen.visibleFrame.minY + 120))
        panel.orderFrontRegardless()
        if let delay = update.dismissalDelay {
            dismissTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, self.state.owns(update) else { return }
                self.hide()
            }
        }
    }

    func preferenceChanged() {
        if !ChatGPTVoiceControlProgressPreference.isEnabled(in: defaults) { hide() }
    }

    private func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
    }
}

enum ChatGPTVoiceControlProgressPreference {
    static let key = "voiceControlProgressEnabled"
    static let defaultValue = true
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? defaultValue
    }
}

