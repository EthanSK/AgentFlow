import AppKit
import SwiftUI

/// Ethan’s “enjoy the view” mode moves the live History list as a single surface.
/// Keep it mounted so returning to the window restores the exact scroll position. — GPT-6.3 Astra
struct HistoryIdleSlide: ViewModifier {
    static let preference = "SlideHistoryCardsAside"
    static let enabledByDefault = true
    static let idleSeconds = 12
    static let visibleEdge: CGFloat = 10

    @AppStorage(HistoryIdleSlide.preference) private var enabled = HistoryIdleSlide.enabledByDefault
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var interactive
    @State private var tucked = false
    let busy: Bool

    func body(content: Content) -> some View {
        let allowed = enabled && interactive && !busy && !voiceOver && !switchControl
        let aside = allowed && tucked
        GeometryReader { geometry in
            content
                .frame(width: geometry.size.width, height: geometry.size.height)
                .allowsHitTesting(!aside)
                .offset(x: aside ? Self.distance(for: geometry.size.width) : 0)
                .animation(reduceMotion ? nil : .smooth(duration: aside ? 0.65 : 0.28), value: aside)
        }
        .clipped()
        .background {
            if allowed {
                HistoryWindowActivity(tucked: $tucked)
            }
        }
        .onChange(of: allowed) { _, _ in tucked = false }
        .onDisappear { tucked = false }
    }

    static func distance(for width: CGFloat) -> CGFloat {
        max(0, width - HistoryCardLayout.horizontalInset - visibleEdge)
    }
}

/// Track the whole window, including the sidebar, even when another app is key.
/// Tracking the moving list itself would make its own animation fire an exit. — GPT-6.3 Astra
struct HistoryWindowActivity: NSViewRepresentable {
    @Binding var tucked: Bool

    func makeNSView(context: Context) -> Observer {
        let observer = Observer()
        observer.change = { if tucked != $0 { tucked = $0 } }
        return observer
    }

    func updateNSView(_ observer: Observer, context: Context) {}
    static func dismantleNSView(_ observer: Observer, coordinator: ()) { observer.detach() }

    final class Observer: NSView {
        var change: ((Bool) -> Void)?
        private weak var surface: NSView?
        private var tracking: NSTrackingArea?
        private var monitor: Any?
        private(set) var timer: Timer?
        private var hovering = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard let window, let surface = window.contentView else { return }
            self.surface = surface
            let area = NSTrackingArea(rect: .zero,
                options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect, .enabledDuringMouseDrag],
                owner: self, userInfo: nil)
            tracking = area
            surface.addTrackingArea(area)
            NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey(_:)),
                name: NSWindow.didBecomeKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .leftMouseDown,
                                                                   .rightMouseDown, .otherMouseDown]) {
                [weak self, weak window] event in
                if let window, event.window === window, let self, !self.hovering { self.interacted() }
                return event
            }
            schedule()
        }

        func detach() {
            timer?.invalidate()
            timer = nil
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
            if let tracking { surface?.removeTrackingArea(tracking) }
            surface = nil
            tracking = nil
            hovering = false
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            interacted()
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            schedule()
        }

        @objc private func windowBecameKey(_ note: Notification) {
            interacted()
        }

        private func interacted() {
            change?(false)
            schedule()
        }

        private func schedule() {
            timer?.invalidate()
            timer = nil
            guard !hovering, surface != nil else { return }
            timer = Timer.scheduledTimer(timeInterval: TimeInterval(HistoryIdleSlide.idleSeconds),
                                         target: self, selector: #selector(expired(_:)), userInfo: nil, repeats: false)
        }

        @objc private func expired(_ source: Timer) {
            guard source === timer, let window, let surface, !hovering else { return }
            timer = nil
            // A window can open under a stationary pointer, before the first entry event.
            if NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber {
                hovering = true
                return
            }
            guard surface.window === window, window.attachedSheet == nil, !window.inLiveResize else {
                schedule()
                return
            }
            change?(true)
        }
    }
}
