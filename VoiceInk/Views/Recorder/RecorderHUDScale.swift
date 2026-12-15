import AppKit
import Combine
import SwiftUI

/// One persisted size for every mirrored recorder panel. Keeping this separate
/// from recording state lets a size change redraw the HUD without starting,
/// stopping, or retargeting a session.
final class RecorderHUDScaleStore: ObservableObject {
    static let shared = RecorderHUDScaleStore()
    static let defaultScale = 0.85
    static let minimumScale = 0.5
    static let maximumScale = 1.0

    @Published private(set) var scale: Double
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "RecorderHUDScale") {
        self.defaults = defaults
        self.key = key
        scale = Self.sanitized(defaults.object(forKey: key) as? Double ?? Self.defaultScale)
    }

    func setScale(_ requested: Double) {
        let value = Self.sanitized(requested)
        guard value != scale else { return }
        scale = value
        defaults.set(value, forKey: key)
    }

    static func sanitized(_ value: Double) -> Double {
        guard value.isFinite else { return defaultScale }
        return min(maximumScale, max(minimumScale, value))
    }
}

/// `scaleEffect` shrinks only the pixels, leaving the transparent panel's old
/// click footprint. Map a full-size SwiftUI coordinate space into a genuinely
/// smaller AppKit host instead, as the Agentic Mouse HUD does.
/// Keep the actual AppKit host at that smaller size, but perform the content
/// transform inside SwiftUI: scaling an ancestor NSView's bounds rendered the
/// controls correctly while SwiftUI interpreted their clicks in unscaled space.
final class ScaledRecorderHostingView: NSView {
    private let hostingView: RecorderControlsHostingView
    private let content: AnyView
    private var renderedSize: NSSize?
    private var renderedScale: CGFloat?
    private(set) var scale: CGFloat

    init(rootView: AnyView, scale: CGFloat) {
        hostingView = RecorderControlsHostingView(rootView: rootView)
        content = rootView
        self.scale = scale
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(hostingView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func setScale(_ value: CGFloat) {
        guard value != scale else { return }
        scale = value
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let sourceSize = Self.sourceSize(for: frame.size, scale: scale)
        hostingView.frame = bounds
        guard renderedSize != bounds.size || renderedScale != scale else { return }
        renderedSize = bounds.size
        renderedScale = scale
        hostingView.rootView = AnyView(
            content
                .frame(width: sourceSize.width, height: sourceSize.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        )
    }

    static func sourceSize(for panelSize: NSSize, scale: CGFloat) -> NSSize {
        NSSize(width: panelSize.width / max(scale, 0.01),
               height: panelSize.height / max(scale, 0.01))
    }
}

/// This HUD deliberately stays nonactivating while another app owns keyboard
/// focus. NSHostingView's default first-mouse decision rejected plain SwiftUI
/// buttons under the scaled AppKit bounds (reproduced at 0.5 and 0.85). Accept
/// the owned click without activating the app; NSTextView still owns explicit
/// keyboard focus. A control click is never a background-window drag.
final class RecorderControlsHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Explicit nonactivating drag space: the hosting view must not reinterpret a
/// Stop/Mic/editor click as a window drag. Put this in blank control-bar space
/// or the read-only transcript, never over buttons or the selectable editor.
/// Transcript instances live inside the scroll document so wheel/trackpad input
/// can still reach that exact scroll view without a global mouse monitor.
struct RecorderPanelDragSurface: NSViewRepresentable {
    var resetsPlacementOnDoubleClick = false
    var onClick: (() -> Void)? = nil
    func makeNSView(context: Context) -> RecorderPanelDragView {
        let view = RecorderPanelDragView()
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: RecorderPanelDragView, context: Context) {
        view.onClick = onClick
        view.resetsPlacementOnDoubleClick = resetsPlacementOnDoubleClick
    }
}

final class RecorderPanelDragView: NSView {
    var onClick: (() -> Void)?
    var resetsPlacementOnDoubleClick = false
    private weak var firstClickPanel: MiniRecorderPanel?
    private var resetOnRelease = false
    private var pointerStart: NSPoint?
    private var windowStart: NSPoint?
    private var hasDragged = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel else { return }
        // Ethan’s “double-click the normal text area” uses AppKit’s click
        // count. The first click still works immediately. A second press
        // may become a drag, so decide on mouse-up. — GPT-6.3 Astra
        resetOnRelease = resetsPlacementOnDoubleClick && event.clickCount == 2 && firstClickPanel === panel
        firstClickPanel = nil
        pointerStart = panel.convertPoint(toScreen: event.locationInWindow)
        windowStart = panel.frame.origin
        hasDragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel,
              let pointerStart, let windowStart else { return }
        let current = panel.convertPoint(toScreen: event.locationInWindow)
        // Preserve click-to-type; tiny pointer jitter is not an intended move.
        guard hasDragged || hypot(current.x - pointerStart.x, current.y - pointerStart.y) >= 3 else { return }
        hasDragged = true
        panel.wasDraggedByUser = true
        let origin = NSPoint(x: windowStart.x + current.x - pointerStart.x,
                             y: windowStart.y + current.y - pointerStart.y)
        if let placement = panel.placement {
            placement.move(to: origin)
            panel.notifyIfMoved()
        } else {
            panel.setFrameOrigin(origin)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if hasDragged { (window as? MiniRecorderPanel)?.placement?.commit() }
        let clicked = pointerStart != nil && !hasDragged
            && bounds.contains(convert(event.locationInWindow, from: nil))
        pointerStart = nil
        windowStart = nil
        hasDragged = false
        let shouldReset = resetOnRelease
        resetOnRelease = false
        guard clicked else { return }
        if shouldReset, let placement = (window as? MiniRecorderPanel)?.placement {
            placement.reset()
        } else {
            if resetsPlacementOnDoubleClick && event.clickCount == 1 {
                firstClickPanel = window as? MiniRecorderPanel
            }
            onClick?()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if let scroll = enclosingScrollView {
            scroll.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}
