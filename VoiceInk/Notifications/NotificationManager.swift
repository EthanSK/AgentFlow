import SwiftUI
import AppKit

/// A dismissed/replaced notification must never run an old action or close its
/// successor. In particular, Try again can synchronously present another error.
struct NotificationPresentationIdentity {
    private(set) var current: UUID?

    mutating func begin() -> UUID {
        let id = UUID()
        current = id
        return id
    }

    mutating func consume(_ id: UUID) -> Bool {
        guard current == id else { return false }
        current = nil
        return true
    }
}

@MainActor
protocol NotificationRecorderPlacementProviding: AnyObject {
    func notificationBottomReservedHeight(on screen: NSScreen) -> CGFloat?
    func movedRecorderFrame(on screen: NSScreen) -> NSRect?
}

extension NotificationRecorderPlacementProviding {
    func movedRecorderFrame(on screen: NSScreen) -> NSRect? { nil }
}

class NotificationManager {
    static let shared = NotificationManager()

    private var notificationWindow: NSPanel?
    private var showingError = false
    private var lastStartHint: (message: String, time: TimeInterval)?
    private var countdown: NotificationCountdown?
    private var presentationIdentity = NotificationPresentationIdentity()
    private weak var recorderPlacementProvider: NotificationRecorderPlacementProviding?

    init() {}

    @MainActor
    func setRecorderPlacementProvider(
        _ provider: NotificationRecorderPlacementProviding
    ) {
        recorderPlacementProvider = provider
    }

    @MainActor
    func isNotificationWindow(_ window: NSWindow) -> Bool {
        notificationWindow === window
    }

    /// Keep an existing warning above the growing/shrinking recorder on its
    /// original screen, without replaying its fade, sound or dismissal timer.
    /// Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol. — GPT-6.1 Sol
    @MainActor
    func recorderLayoutDidChange(on screen: NSScreen) {
        guard let window = notificationWindow, window.isVisible,
              window.screen == screen else { return }
        _ = positionWindow(window, on: screen)
    }

    /// A rejected Wand start must not displace an existing error or play a cue.
    @MainActor
    func showWandStartupHint() {
        guard notificationWindow == nil else { return }
        showBlockedStartHint(String(localized: "Move your mouse, then press the Wand again to record."))
    }

    @MainActor
    func showBlockedStartHint(_ message: String) {
        let now = ProcessInfo.processInfo.systemUptime
        guard notificationWindow == nil || !showingError,
              lastStartHint?.message != message || now - (lastStartHint?.time ?? 0) >= 5 else { return }
        lastStartHint = (message, now)
        showNotification(title: message, type: .info, playSound: false)
    }

    @MainActor
    func showNotification(
        title: String,
        type: AppNotificationView.NotificationType,
        duration: TimeInterval = 3.0,
        playSound: Bool = true,
        onTap: (() -> Void)? = nil,
        actionButton: (label: String, action: () -> Void)? = nil,
        preservesErrorCopyAction: Bool = false,
        copyText: String? = nil,
        dismissesAutomatically: Bool = true
    ) {
        countdown?.invalidate()
        countdown = nil

        if let existingWindow = notificationWindow {
            existingWindow.close()
            notificationWindow = nil
        }
        let presentationID = presentationIdentity.begin()
        
        // Errors remain audible by default. Callers may suppress only the sound when
        // a warning is intentionally advisory while preserving the visible evidence.
        if type == .error && playSound {
            SoundManager.shared.playEscSound()
        }

        // Errors are diagnostic evidence, not momentary success feedback. Leave them
        // visible long enough to select and copy, and provide a one-click fallback for
        // nonactivating panels where the user's current app may still own Command-C.
        let effectiveDuration = type == .error ? max(duration, 12.0) : duration
        let countdown = NotificationCountdown(duration: effectiveDuration) { [weak self] in
            self?.dismissNotification(presentationID: presentationID)
        }
        let copyAction = Self.makeCopyAction(title: title, copyText: copyText)
        let effectiveActionButton: (label: String, action: () -> Void)?
        if let actionButton {
            effectiveActionButton = actionButton
        } else if type == .error {
            effectiveActionButton = copyAction
        } else {
            effectiveActionButton = nil
        }
        
        let notificationView = AppNotificationView(
            title: title,
            type: type,
            duration: effectiveDuration,
            onClose: { [weak self] in
                Task { @MainActor in
                    self?.dismissNotification(presentationID: presentationID)
                }
            },
            onTap: onTap.map { action in
                { [weak self] in
                    guard self?.dismissNotification(presentationID: presentationID) == true else { return }
                    action()
                }
            },
            actionButton: effectiveActionButton.map { button in
                (label: button.label, action: { [weak self] in
                    guard self?.dismissNotification(presentationID: presentationID) == true else { return }
                    button.action()
                })
            },
            secondaryActionButton: type == .error && actionButton != nil && preservesErrorCopyAction
                ? (label: copyAction.label, action: { [weak self] in
                    guard self?.presentationIdentity.current == presentationID else { return }
                    copyAction.action()
                })
                : nil,
            copyText: copyText,
            dismissesAutomatically: dismissesAutomatically,
            countdown: countdown
        )
        let hostingController = NSHostingController(rootView: notificationView)
        let size = hostingController.view.fittingSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        panel.contentView = hostingController.view
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level.mainMenu
        panel.backgroundColor = NSColor.clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        
        // Display teardown/wake can briefly leave AppKit with no NSScreen. Error
        // reporting must never crash precisely while diagnosing that state. The caller
        // keeps the report armed so a later presentation attempt can show the message.
        guard positionWindow(panel) else { return }
        panel.alphaValue = 0
        // This is deliberately a nonactivating diagnostic surface. Making the panel
        // key is both unnecessary and rejected by AppKit; order it above other apps
        // without changing Ethan's keyboard focus.
        panel.orderFrontRegardless()
        
        showingError = type == .error
        self.notificationWindow = panel
        self.countdown = countdown
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        })
        
        // Deferred quit is user-driven: its button must survive a long session.
        // Ordinary notifications retain the existing bounded auto-dismiss timer.
        if dismissesAutomatically {
            countdown.start()
        }
    }

    /// Capture the failed session's complete payload, not a later mutable History
    /// selection or the diagnostic title. Explicit Copy is a user clipboard write,
    /// so any pending automatic restore must lose its old pasteboard lease.
    @MainActor
    static func makeCopyAction(
        title: String, copyText: String?, on pasteboard: NSPasteboard = .general
    ) -> (label: String, action: () -> Void) {
        let contents = copyText ?? title
        return (String(localized: "Copy"), {
            _ = ClipboardManager.setClipboard(contents, on: pasteboard)
        })
    }

    @MainActor
    private func positionWindow(_ window: NSWindow, on screen: NSScreen? = nil) -> Bool {
        guard let activeScreen = screen ?? NSApp.keyWindow?.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first else {
            return false
        }
        let screenRect = activeScreen.visibleFrame
        let notificationRect = window.frame

        // When the mini recorder is visible, clear its real rendered envelope—not
        // the old fixed 34pt estimate. Realtime text and stacked recordings make
        // that envelope taller. If no mini recorder owns the bottom edge, retain
        // the historical ordinary-notification position.
        let defaultBottomReservedHeight: CGFloat = 24 + 34
        let moved = recorderPlacementProvider?.movedRecorderFrame(on: activeScreen)
        let bottomReservedHeight = moved.map { $0.maxY - screenRect.minY }
            ?? recorderPlacementProvider?.notificationBottomReservedHeight(on: activeScreen)
            ?? defaultBottomReservedHeight

        window.setFrameOrigin(
            Self.notificationOrigin(
                screenRect: screenRect,
                notificationSize: notificationRect.size,
                bottomReservedHeight: bottomReservedHeight,
                recorderBottomY: moved?.minY
            )
        )
        return true
    }

    static func notificationOrigin(
        screenRect: NSRect,
        notificationSize: NSSize,
        bottomReservedHeight: CGFloat,
        recorderBottomY: CGFloat? = nil
    ) -> NSPoint {
        let spacing: CGFloat = 16
        let x = screenRect.midX - (notificationSize.width / 2)
        let proposedY = screenRect.minY + bottomReservedHeight + spacing
        let maximumY = screenRect.maxY - notificationSize.height - spacing
        // Keep the controls reachable after a drag to the menu bar.
        if proposedY > maximumY, let recorderBottomY,
           recorderBottomY - notificationSize.height - spacing >= screenRect.minY {
            return NSPoint(x: x, y: recorderBottomY - notificationSize.height - spacing)
        }
        let y = max(screenRect.minY + spacing, min(proposedY, maximumY))
        return NSPoint(x: x, y: y)
    }

    @MainActor
    func dismissNotification() {
        guard let id = presentationIdentity.current else { return }
        dismissNotification(presentationID: id)
    }

    @MainActor
    @discardableResult
    private func dismissNotification(presentationID: UUID) -> Bool {
        guard presentationIdentity.consume(presentationID) else { return false }
        guard let window = notificationWindow else { return true }
        
        notificationWindow = nil
        
        countdown?.invalidate()
        countdown = nil
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0
        }, completionHandler: {
            window.close()

        })
        return true
    }
}

/// One remaining-time budget drives both the floating error and its progress bar.
/// Ethan's "countdown doesn't go down" means hover pauses time, then resumes the
/// remainder; it must not restart a fresh twelve seconds. — GPT-6.1 Sol
struct NotificationCountdownState {
    let duration: TimeInterval
    private(set) var remaining: TimeInterval
    private(set) var isPaused = false
    private(set) var hasExpired = false
    private var lastUpdate: TimeInterval?

    init(duration: TimeInterval) {
        self.duration = max(0, duration)
        remaining = max(0, duration)
    }

    var progress: Double { duration > 0 ? remaining / duration : 0 }

    mutating func start(at now: TimeInterval) {
        guard lastUpdate == nil, !hasExpired else { return }
        lastUpdate = now
    }

    @discardableResult
    mutating func advance(to now: TimeInterval) -> Bool {
        guard let lastUpdate, !hasExpired else { return false }
        if !isPaused { remaining = max(0, remaining - max(0, now - lastUpdate)) }
        self.lastUpdate = max(now, lastUpdate)
        hasExpired = remaining == 0
        return hasExpired
    }

    mutating func setPaused(_ paused: Bool, at now: TimeInterval) {
        _ = advance(to: now)
        guard !hasExpired else { return }
        isPaused = paused
    }
}

/// Owns the sole timer for a presented notification. A replaced or closed card
/// invalidates it, so an old hover callback cannot dismiss a successor.
/// Found and fixed by GPT-6.1 Sol. — GPT-6.1 Sol
@MainActor
final class NotificationCountdown: ObservableObject {
    @Published private(set) var state: NotificationCountdownState
    private(set) var isRunning = false
    private var hasEnded = false
    private var timer: Timer?
    private let now: () -> TimeInterval
    private let schedulesTimer: Bool
    private var onExpired: (() -> Void)?

    init(duration: TimeInterval, now: @escaping () -> TimeInterval = {
        ProcessInfo.processInfo.systemUptime
    }, schedulesTimer: Bool = true, onExpired: (() -> Void)? = nil) {
        state = NotificationCountdownState(duration: duration)
        self.now = now
        self.schedulesTimer = schedulesTimer
        self.onExpired = onExpired
    }

    func start() {
        guard !isRunning, !hasEnded, !state.hasExpired else { return }
        isRunning = true
        state.start(at: now())
        if schedulesTimer {
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .default)
        }
        tick()
    }

    func setHovered(_ hovered: Bool) {
        // The panel can appear under an already-still pointer before start().
        // Retain that first hover instead of spending its budget unseen.
        // Found and fixed by GPT-6.1 Sol.
        guard !hasEnded else { return }
        state.setPaused(hovered, at: now())
        finishIfExpired()
    }

    func tick() {
        guard isRunning else { return }
        _ = state.advance(to: now())
        finishIfExpired()
    }

    func invalidate() {
        isRunning = false
        hasEnded = true
        timer?.invalidate()
        timer = nil
        onExpired = nil
    }

    private func finishIfExpired() {
        guard state.hasExpired else { return }
        let action = onExpired
        invalidate()
        action?()
    }
}
