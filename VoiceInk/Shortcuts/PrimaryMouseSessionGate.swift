import AppKit

/// A bare AppKit tool can own the keyboard without an Info.plist. Only a
/// positively identified foreground process may KEEP existing input proof.
/// Missing workspace data must never get the same treatment as a real tool.
enum PrimaryMouseForeground: Equatable {
    case desktop, bareTool, protectedOrUnknown

    init(bundle: String?, activeBareTool: Bool = false) {
        switch bundle {
        case "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.ScreenSaver", "":
            self = .protectedOrUnknown
        case nil:
            self = activeBareTool ? .bareTool : .protectedOrUnknown
        default:
            self = .desktop
        }
    }

    // NSRunningApplication can report the executable itself as the bundle
    // URL of a standalone tool. An enclosing app bundle remains distinct.
    static func isStandalone(executable: URL?, bundleURL: URL?, policy: NSApplication.ActivationPolicy) -> Bool {
        // An accessory tool can become active from its window without a Dock icon.
        guard policy == .regular || policy == .accessory else { return false }
        guard let executable, executable.isFileURL, !executable.hasDirectoryPath else { return false }
        return bundleURL == nil || bundleURL?.standardizedFileURL == executable.standardizedFileURL
    }

    @MainActor static func classify(_ app: NSRunningApplication?) -> Self {
        guard let app else { return .protectedOrUnknown }
        if let bundle = app.bundleIdentifier { return Self(bundle: bundle) }
        return Self(bundle: nil, activeBareTool:
            app.processIdentifier > 1 && app.isActive && !app.isTerminated &&
            app == NSWorkspace.shared.frontmostApplication &&
            isStandalone(executable: app.executableURL, bundleURL: app.bundleURL, policy: app.activationPolicy))
    }
}

/// Native input readiness is independent of Karabiner's unlocked-session lease.
/// NSWorkspace has no public synchronous lock query; launch/wake therefore need
/// ordinary session input, never receipt of a socket command, as positive proof.
struct PrimaryMouseSessionReadiness {
    private(set) var isReady = false
    private(set) var explicitlyResigned = false
    private(set) var sleeping = false

    mutating func resign() { explicitlyResigned = true; isReady = false }
    mutating func becomeActive() { explicitlyResigned = false; isReady = false }
    mutating func sleep() { sleeping = true; isReady = false }
    mutating func wake() { sleeping = false; isReady = false }
    mutating func block() { isReady = false }
    mutating func activate(_ foreground: PrimaryMouseForeground) {
        if foreground == .protectedOrUnknown { block() }
    }
    mutating func ordinaryInput(frontmost: PrimaryMouseForeground) {
        guard !explicitlyResigned, !sleeping, frontmost == .desktop else { return }
        isReady = true
    }

    /// One reason for this idle down, regardless of which Primary device sent
    /// it. A hint can neither establish desktop proof nor replay the action.
    func startHint(frontmost: PrimaryMouseForeground, toggle: Bool, source: PrimaryMouseCommand.Source) -> String? {
        guard !explicitlyResigned, !sleeping, frontmost != .protectedOrUnknown else { return nil }
        if !toggle {
            return source == .wand
                ? String(localized: "Set the primary recording shortcut to Toggle to use the Wand.")
                : String(localized: "Set the primary recording shortcut to Toggle to use the mouse button.")
        }
        if !isReady {
            guard frontmost == .desktop else {
                return String(localized: "Agent Flow is waiting for input. Switch to another app, move your mouse, then press again.")
            }
            return source == .wand
                ? String(localized: "Move your mouse, then press the Wand again to record.")
                : String(localized: "Move your mouse, then press the recording button again.")
        }
        return source == .wand
            ? String(localized: "Wand recording is unavailable. Try the keyboard shortcut.")
            : String(localized: "Mouse recording is unavailable. Try the keyboard shortcut.")
    }
}

@MainActor
final class PrimaryMouseSessionGate {
    static let shared = PrimaryMouseSessionGate()
    private(set) var readiness = PrimaryMouseSessionReadiness()
    var onChange: ((Bool) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var globalInputMonitor: Any?
    private var localInputMonitor: Any?

    func startObserving() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated { self?.receive(note) }
            })
        }
        armOrdinaryInputProof()
    }

    private func receive(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.sessionDidResignActiveNotification: readiness.resign()
        case NSWorkspace.sessionDidBecomeActiveNotification: readiness.becomeActive()
        case NSWorkspace.willSleepNotification: readiness.sleep()
        case NSWorkspace.didWakeNotification: readiness.wake()
        case NSWorkspace.didActivateApplicationNotification:
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            readiness.activate(.classify(app))
            if readiness.isReady { return }
        default: return
        }
        // Even a repeated closed-state notification invalidates queued commands.
        onChange?(false)
        removeInputMonitors()
        if !readiness.explicitlyResigned, !readiness.sleeping { armOrdinaryInputProof() }
    }

    private func armOrdinaryInputProof() {
        guard globalInputMonitor == nil, !readiness.isReady else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel, .keyDown, .flagsChanged
        ]
        globalInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated { self?.observeOrdinaryInput() }
        }
        localInputMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.observeOrdinaryInput() }
            return event // This observer never swallows or rewrites another input.
        }
    }

    private func observeOrdinaryInput() {
        readiness.ordinaryInput(frontmost: .classify(NSWorkspace.shared.frontmostApplication))
        guard readiness.isReady else { return }
        removeInputMonitors()
        onChange?(true)
    }

    private func removeInputMonitors() {
        if let globalInputMonitor { NSEvent.removeMonitor(globalInputMonitor) }
        if let localInputMonitor { NSEvent.removeMonitor(localInputMonitor) }
        globalInputMonitor = nil
        localInputMonitor = nil
    }
}
