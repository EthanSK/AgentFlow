// Ethan: "Maybe we just have the magic wand fire when it's recording. … Reuse whatever
// the current setting is in Magic Wand. And when I change it, it'll obviously change
// because it's by reference." Wand Receiver owns the fire and every choice about how it
// looks. Agent Flow owns one switch and the truth about its microphone. — Claude Opus 5.6
import AppKit
import Combine
import Foundation

/// Off until someone asks for it. Nothing about how the fire looks is stored here.
enum WandRecordingFirePreference {
    static let key = "wandRecordingFireEnabled"
    static let defaultValue = false
}

/// Where Wand Receiver comes from. Each page opens in the browser after a click.
enum WandReceiverApp {
    static let bundleID = "com.ethansk.wand-receiver"
    static let agenticSystem = URL(string: "https://ethansk.github.io/agentic-system/#app/wand")!
    static let receiverDownload = URL(string: "https://github.com/EthanSK/magic-wand/releases/latest")!
}

/// Tells Wand Receiver when the microphone is really on, and Settings why there is no fire.
///
/// `RecordingActivityNotifier` can't do this. Its public names pause browser playback and
/// Spotify, and deliberately stay quiet across a microphone pause. Never add an edge there.
///
/// Every message carries the whole state, so a lost one is repaired by the next. The
/// Receiver may ask again while a recording lasts, and it watches this process, so a quit
/// or a crash needs no goodbye. Other apps in this login session can read these messages.
/// Never add audio, levels, words, IDs or app names. While the switch is off the
/// microphone is always reported as off. — Claude Opus 5.6
@MainActor
final class WandRecordingFire: ObservableObject {
    static let shared = WandRecordingFire()

    nonisolated static let state = Notification.Name("com.ethansk.agentflow.recordingFire.v1")
    nonisolated static let receiverState = Notification.Name("com.ethansk.wand-receiver.recordingFire.v1")

    /// What Settings can explain. The last four are the Receiver's own words.
    enum Receiver: Equatable {
        case checking, missing, closed, outdated
        case ready, trailOff, fireOff, paused
    }
    @Published private(set) var receiver = Receiver.checking
    enum Look: String, CaseIterable { case electric, fire, nature }
    @Published private(set) var canPreview = false
    @Published private(set) var look: Look?
    // People can try custom trails while describing them. The Receiver owns
    // the on-by-default setting. A second click always returns to Auto.
    func choose(_ next: Look) {
        guard canPreview && enabled && capturing else { return }
        look = look == next ? nil : next
        post()
    }
    private func clearLook() {
        if look != nil { look = nil }
        if canPreview { canPreview = false }
    }

    private let defaults: UserDefaults
    private let send: (Notification) -> Void
    private let isRunning: () -> Bool
    private let location: () -> URL?
    private let isReceiver: (pid_t) -> Bool
    private let patience: () async -> Void
    private var observer: NSObjectProtocol?
    private var waiting: Task<Void, Never>?
    private var announced = WandRecordingFirePreference.defaultValue
    private var capturing = false

    init(defaults: UserDefaults = .standard,
         send: @escaping (Notification) -> Void = { note in
             DistributedNotificationCenter.default().postNotificationName(
                 note.name, object: nil, userInfo: note.userInfo, deliverImmediately: true)
         },
         isRunning: @escaping () -> Bool = {
             NSRunningApplication.runningApplications(withBundleIdentifier: WandReceiverApp.bundleID)
                 .contains { !$0.isTerminated }
         },
         location: @escaping () -> URL? = {
             NSWorkspace.shared.urlForApplication(withBundleIdentifier: WandReceiverApp.bundleID)
         },
         isReceiver: @escaping (pid_t) -> Bool = {
             NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == WandReceiverApp.bundleID
         },
         patience: @escaping () async -> Void = { try? await Task.sleep(for: .seconds(3)) }) {
        self.defaults = defaults
        self.send = send
        self.isRunning = isRunning
        self.location = location
        self.isReceiver = isReceiver
        self.patience = patience
    }

    private var enabled: Bool {
        defaults.object(forKey: WandRecordingFirePreference.key) as? Bool ?? WandRecordingFirePreference.defaultValue
    }

    /// Called once at launch, before any recording. Never opens or prompts for the Receiver.
    func start(center: NotificationCenter = DistributedNotificationCenter.default()) {
        guard observer == nil else { return }
        observer = center.addObserver(forName: Self.receiverState, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.receive(note) }
        }
        announced = enabled
        if announced { post() }
    }

    /// The switch, or a settings import, changed the saved choice. It applies to a
    /// recording already in progress.
    func preferenceChanged() {
        guard announced != enabled else { return }
        announced = enabled
        if !announced { clearLook() }
        post(asking:announced && capturing)
    }

    /// A real edge from `CoreAudioRecorder`, in hardware order.
    func captureChanged(_ capturing: Bool) {
        guard self.capturing != capturing else { return }
        self.capturing = capturing
        clearLook()
        if enabled { post(asking:capturing) }
    }

    private func post(asking: Bool = false) {
        var info: [String:Any] = ["version":1, "pid":Int(ProcessInfo.processInfo.processIdentifier),
                                  "enabled":enabled, "capturing":enabled && capturing, "asks":asking]
        if enabled && capturing, let look { info["appearance"] = look.rawValue }
        send(Notification(name: Self.state, object:nil, userInfo:info))
    }

    func receive(_ note: Notification) {
        guard let info = note.userInfo, info["version"] as? Int == 1,
              let number = info["pid"] as? Int, let pid = pid_t(exactly: number), isReceiver(pid),
              let status = info["status"] as? String else { return }
        // Answer even when the switch is off. A Receiver that missed that is still showing fire.
        // An answer never asks, so two apps can't keep each other talking.
        let ready = enabled && capturing && status == "ready" && info["trailPreview"] as? Bool == true
        if ready != canPreview { canPreview = ready }
        if !ready && look != nil { look = nil }
        if info["asks"] as? Bool == true { post() }
        waiting?.cancel()
        waiting = nil
        switch status {
        case "trailOff": show(.trailOff)
        case "fireOff": show(.fireOff)
        case "paused": show(.paused)
        default: show(.ready)
        }
    }

    /// Settings only: one question and one bounded wait. An earlier Wand Receiver can't
    /// answer, which is how it is recognised. A recording never waits for any of this.
    func check() {
        waiting?.cancel()
        waiting = nil
        guard enabled else { show(.checking); return }
        guard isRunning() else {
            show(location() == nil ? .missing : .closed)
            return
        }
        if receiver == .missing || receiver == .closed { show(.checking) }
        waiting = Task { [weak self, patience] in
            await patience()
            guard !Task.isCancelled else { return }
            self?.show(.outdated)
        }
        post(asking: true)
    }

    private func show(_ next: Receiver) {
        if receiver != next { receiver = next }
    }

    /// After a click only.
    func openReceiver() {
        guard let url = location() else { check(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
