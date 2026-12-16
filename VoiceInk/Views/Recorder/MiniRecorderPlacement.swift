import AppKit
import SwiftUI
import Combine

/// Ethan's floating recorder has one copy on each display. Store only the
/// user's edits, relative to that display. The automatic transcript height,
/// extra cards and temporary screen constraints never become preferences.
/// — GPT-6.3 Astra
@MainActor
final class MiniRecorderPlacement: ObservableObject {
    struct Choice: Codable, Equatable {
        var center: CGFloat
        var bottom: CGFloat
        var width: CGFloat?
        var contextHeight: CGFloat?

        var valid: Bool {
            center.isFinite && bottom.isFinite
                && [width, contextHeight].compactMap { $0 }.allSatisfy { $0.isFinite && $0 > 0 }
        }
    }

    /// Match the painted recorder, inside the transparent window that also
    /// hosts older cards. These coordinates are in SwiftUI's top-left space.
    enum Handle: CaseIterable {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

        var leftEdge: Bool { self == .topLeft || self == .left || self == .bottomLeft }
        var rightEdge: Bool { self == .topRight || self == .right || self == .bottomRight }
        var topEdge: Bool { self == .topLeft || self == .top || self == .topRight }
        var bottomEdge: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }

        func region(in size: CGSize) -> CGRect {
            // A narrow inner rim leaves editor, scrollbar and button targets
            // alone. The host has extra room outside the top and sides only.
            let corner = min(10, size.width / 2, size.height / 2)
            let inset = min(corner, 5)
            let endX = size.width, endY = size.height
            let side = leftEdge || rightEdge
            let vertical = topEdge || bottomEdge
            let xExtent = vertical ? corner : inset
            let yExtent = side ? corner : inset
            let x = leftEdge ? -4 : rightEdge ? endX - xExtent : corner
            let y = topEdge ? -3 : bottomEdge ? endY - yExtent : corner
            return CGRect(x: x, y: y,
                          width: side ? xExtent + 4 : endX - 2 * corner,
                          height: vertical ? yExtent + (topEdge ? 3 : 0) : endY - 2 * corner)
        }

        var resizeSymbol: String {
            switch self {
            case .topLeft, .bottomRight: "arrow.up.left.and.arrow.down.right"
            case .topRight, .bottomLeft: "arrow.down.left.and.arrow.up.right"
            case .top, .bottom: "arrow.up.and.down"
            case .left, .right: "arrow.left.and.right"
            }
        }

        @available(macOS 15, *)
        var position: NSCursor.FrameResizePosition {
            switch self {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .left: .left
            case .right: .right
            case .bottomLeft: .bottomLeft
            case .bottom: .bottom
            case .bottomRight: .bottomRight
            }
        }

        @MainActor var cursor: NSCursor {
            if #available(macOS 15, *) {
                return .frameResize(position: position, directions: .all)
            }
            return leftEdge || rightEdge ? .resizeLeftRight : .resizeUpDown
        }
    }

    let objectWillChange = ObservableObjectPublisher()
    private let defaults: UserDefaults
    private let key: String?
    private(set) var screenFrame: CGRect
    private(set) var visibleFrame: CGRect
    private(set) var choice: Choice?
    // Ethan wants the next recording to start thin and grow with its text.
    // Only the session being resized should hold the full height. The saved
    // contextHeight remains the growth limit on this display. — GPT-6.3 Astra
    private(set) var resizedSessionID: UUID?
    weak var panel: MiniRecorderPanel?

    init(screenFrame: CGRect, visibleFrame: CGRect, display: String?, defaults: UserDefaults = .standard) {
        self.screenFrame = screenFrame
        self.visibleFrame = visibleFrame
        self.defaults = defaults
        key = display.map { "MiniRecorderPlacement." + $0 }
        if let key, let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(Choice.self, from: data), saved.valid {
            choice = saved
        }
    }

    static func displayKey(for screen: NSScreen) -> String? {
        guard let id = RecorderDisplayReusePolicy.displayID(for: screen),
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    func updateDisplay(frame: CGRect, visible: CGRect) {
        guard frame != screenFrame || visible != visibleFrame else { return }
        objectWillChange.send()
        screenFrame = frame
        visibleFrame = visible
    }

    func width(scale: CGFloat) -> CGFloat {
        let limit = max(1, visibleFrame.width / scale - 48)
        let requested = choice?.width.map { max(520, $0) } ?? MiniRecorderLayoutMetrics.liveTranscriptWidth
        return min(requested, limit)
    }

    func contextHeight(scale: CGFloat, controls: CGFloat, stack: CGFloat) -> CGFloat {
        let minimum = MiniRecorderLayoutMetrics.singleLineHeight * 2
        let room = (visibleFrame.maxY - screenFrame.minY - 12) / scale
            - controls - MiniRecorderLayoutMetrics.separatorHeight - stack - 12
        if let requested = choice?.contextHeight {
            return max(minimum, min(requested, room))
        }
        return min(max(minimum, room), MiniRecorderLayoutMetrics.contextHeightLimit(
            screenHeight: visibleFrame.height, scale: scale, controlsHeight: controls))
    }

    /// The mini panel grows up from its bottom edge, including with a bottom
    /// Dock. Preserve that edge during a resize and keep the full host on screen.
    func frame(scale: CGFloat, height: CGFloat) -> CGRect {
        let w = (width(scale: scale) + 32) * scale
        let h = min(height, max(1, visibleFrame.maxY - screenFrame.minY - 12))
        let center = choice.map { screenFrame.minX + $0.center } ?? visibleFrame.midX
        let bottom = choice?.bottom ?? MiniRecorderLayoutMetrics.bottomPadding
        return CGRect(x: max(visibleFrame.minX, min(center - w / 2, visibleFrame.maxX - w)),
                      y: max(screenFrame.minY, min(screenFrame.minY + bottom, visibleFrame.maxY - h)),
                      width: w, height: h)
    }

    func move(to origin: CGPoint) {
        guard let panel else { return }
        let x = min(max(visibleFrame.minX, origin.x), visibleFrame.maxX - panel.frame.width)
        let y = max(screenFrame.minY, min(origin.y, visibleFrame.maxY - panel.frame.height))
        choice = Choice(center: x + panel.frame.width / 2 - screenFrame.minX,
                        bottom: y - screenFrame.minY, width: choice?.width, contextHeight: choice?.contextHeight)
        panel.setFrameOrigin(CGPoint(x: x, y: y))
    }

    struct Drag {
        let handle: Handle
        let pointer: CGPoint
        let start: CGRect
        let context: CGFloat
        let scale: CGFloat
        let sessionID: UUID
        let originalLimit: CGFloat?
        let originalOwner: UUID?
    }

    func beginResize(handle: Handle, pointer: CGPoint, start: CGRect, context: CGFloat,
                     scale: CGFloat, sessionID: UUID) -> Drag {
        Drag(handle: handle, pointer: pointer, start: start, context: context, scale: scale,
             sessionID: sessionID, originalLimit: choice?.contextHeight, originalOwner: resizedSessionID)
    }

    func resize(_ drag: Drag, to point: CGPoint) {
        let handle = drag.handle
        let start = drag.start
        let scale = drag.scale
        var width = start.width
        var center = start.midX
        if handle.leftEdge || handle.rightEdge {
            let fixedX = handle.rightEdge ? start.minX : start.maxX
            let available = handle.rightEdge ? visibleFrame.maxX - fixedX : fixedX - visibleFrame.minX
            let maximum = min(visibleFrame.width - 16 * scale, available)
            let delta = (point.x - drag.pointer.x) * (handle.rightEdge ? 1 : -1)
            width = min(maximum, max(552 * scale, start.width + delta))
            center = fixedX + (handle.rightEdge ? width : -width) / 2
        }
        var height = drag.context
        var bottom = start.minY
        if (handle.topEdge || handle.bottomEdge) && point.y != drag.pointer.y {
            let sign: CGFloat = handle.topEdge ? 1 : -1
            let space = handle.topEdge ? visibleFrame.maxY - 12 - start.maxY : start.minY - screenFrame.minY
            let requested = drag.context + sign * (point.y - drag.pointer.y) / scale
            height = max(2 * MiniRecorderLayoutMetrics.singleLineHeight,
                         min(requested, drag.context + max(0, space) / scale))
            if handle.bottomEdge { bottom -= (height - drag.context) * scale }
        }
        // A width-only drag must never turn a short draft or a tall transcript
        // into a permanent limit. Dragging back to the starting height also
        // restores the previous limit, even on a reused panel.
        let changedHeight = height != drag.context
        let owner = changedHeight ? drag.sessionID : drag.originalOwner
        let next = Choice(center: center - screenFrame.minX, bottom: bottom - screenFrame.minY,
                          width: max(1, width / scale - 32),
                          contextHeight: changedHeight ? height : drag.originalLimit)
        guard next.valid, next != choice || owner != resizedSessionID else { return }
        objectWillChange.send()
        choice = next
        resizedSessionID = owner
        // Update the origin and the height in the same frame while pulling
        // the lower edge. The subsequent SwiftUI layout accounts for new chips.
        panel?.applyPlacement(contentHeight: start.height / scale + height - drag.context)
    }

    func commit() {
        guard let choice, let data = try? JSONEncoder().encode(choice), let key else { return }
        defaults.set(data, forKey: key)
    }

    func reset() {
        if let key { defaults.removeObject(forKey: key) }
        objectWillChange.send()
        choice = nil
        resizedSessionID = nil
        panel?.wasDraggedByUser = false
        panel?.applyPlacement()
        panel?.notifyIfMoved()
    }
}

/// Ethan's "at edges and corners" resize. An AppKit resizable window would
/// track the transparent stack boundary above the live card. Use native cursor
/// regions on the card itself, including when the recorder isn't key.
struct RecorderResizeBorder: View {
    let contextHeight: CGFloat
    let sessionID: UUID

    var body: some View {
        GeometryReader { geometry in
            ForEach(MiniRecorderPlacement.Handle.allCases, id: \.self) { handle in
                let region = handle.region(in: geometry.size)
                RecorderResizeGrip(handle: handle, contextHeight: contextHeight, sessionID: sessionID)
                    .frame(width: region.width, height: region.height)
                    .position(x: region.midX, y: region.midY)
            }
        }
    }
}

private struct RecorderResizeGrip: NSViewRepresentable {
    let handle: MiniRecorderPlacement.Handle
    let contextHeight: CGFloat
    let sessionID: UUID

    func makeNSView(context: Context) -> RecorderResizeView {
        RecorderResizeView(handle: handle)
    }

    func updateNSView(_ view: RecorderResizeView, context: Context) {
        view.contextHeight = contextHeight
        view.sessionID = sessionID
    }
}

/// Ethan's hover-only resize handle. When the recorder floats over another
/// app, that app can still own the system pointer even after NSCursor.set().
/// Show the direction on the recorder itself without activating either window.
/// Keep the glyph at native size even at 50% HUD scale. — GPT-6.3 Astra
final class RecorderResizeHint: NSImageView {
    static let radius: CGFloat = 10

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(handle: MiniRecorderPlacement.Handle) {
        let diameter = Self.radius * 2
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        setAccessibilityElement(false)
        image = NSImage(systemSymbolName: handle.resizeSymbol, accessibilityDescription: nil)
        symbolConfiguration = .init(pointSize: 11, weight: .bold)
        contentTintColor = .white
        wantsLayer = true
        layer?.cornerRadius = Self.radius
        layer?.backgroundColor = NSColor(srgbRed: 0.02, green: 0.10, blue: 0.16, alpha: 0.97).cgColor
        layer?.borderColor = NSColor(srgbRed: 0.35, green: 0.91, blue: 1, alpha: 1).cgColor
        layer?.borderWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

final class RecorderResizeView: NSView {
    let handle: MiniRecorderPlacement.Handle

    init(handle: MiniRecorderPlacement.Handle) {
        self.handle = handle
        super.init(frame: .zero)
        // Install during construction. A newly hosted edge can be visible
        // before AppKit calls updateTrackingAreas. inVisibleRect follows every
        // layout change. activeAlways supports enter/exit on non-key panels.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [
            .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect
        ], owner: self, userInfo: nil))
        // AppKit does not deliver cursorUpdate with activeAlways. Register it
        // separately so the hosting view cannot reset the active resize cursor.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [
            .cursorUpdate, .activeInActiveApp, .inVisibleRect
        ], owner: self, userInfo: nil))
        // A keyboard app switch can hand off the pointer while it is stationary.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(activationChanged(_:)),
                                                   name: name, object: NSApp)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.growArea)
        setAccessibilityLabel(String(localized: "Resize recorder"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var contextHeight: CGFloat = 0
    var sessionID: UUID?
    private var drag: MiniRecorderPlacement.Drag?
    private var moved = false
    private var hoverCursor: NSCursor?
    private var hint: RecorderResizeHint?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: handle.cursor)
    }

    @objc private func activationChanged(_ note: Notification) {
        guard hoverCursor != nil, let window, window.isVisible else { return }
        let point = window.mouseLocationOutsideOfEventStream
        guard visibleRect.contains(convert(point, from: nil)) else {
            releaseCursor()
            return
        }
        updateHint(at: point, applicationActive: note.name == NSApplication.didBecomeActiveNotification)
    }

    override func cursorUpdate(with event: NSEvent) {
        showCursor()
    }

    private func showCursor() {
        let cursor = hoverCursor ?? handle.cursor
        hoverCursor = cursor
        cursor.set()
    }

    override func mouseEntered(with event: NSEvent) {
        showCursor()
        updateHint(at: event.locationInWindow, applicationActive: NSApp.isActive)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHint(at: event.locationInWindow, applicationActive: NSApp.isActive)
    }

    func updateHint(at point: CGPoint, applicationActive: Bool) {
        guard !applicationActive, drag == nil, let host = window?.contentView else {
            removeHint()
            return
        }
        // The card can have an older item above it. Anchor to this grip in
        // the host's coordinate space, not to the outer window or the screen.
        let grip = convert(bounds, to: host)
        let radius = RecorderResizeHint.radius
        let pointer = host.convert(point, from: nil)
        // Put the handle in the rim, clear of the arrow tip and the lower
        // buttons. The hover alone must never intercept a click on Reset.
        let side = handle.leftEdge || handle.rightEdge
        var x = pointer.x - 19
        var y = min(grip.maxY, pointer.y + 19)
        if handle.leftEdge { x = grip.minX + 3 }
        if handle.rightEdge { x = grip.maxX - 3 }
        if handle.topEdge { y = grip.maxY - (side ? 29 : 3) }
        if handle.bottomEdge { y = grip.minY + (side ? 24 : radius + 1) }
        let badge = hint ?? RecorderResizeHint(handle: handle)
        func origin(_ middle: CGFloat, limit: CGFloat) -> CGFloat {
            max(1, min(round(middle - radius), limit - 2 * radius - 1))
        }
        badge.setFrameOrigin(CGPoint(x: origin(x, limit: host.bounds.width),
                                     y: origin(y, limit: host.bounds.height)))
        if hint == nil {
            host.addSubview(badge)
            hint = badge
        }
    }

    private func removeHint() {
        hint?.removeFromSuperview()
        hint = nil
    }

    override func mouseExited(with event: NSEvent) {
        releaseCursor()
    }

    override func viewDidHide() {
        releaseCursor()
        super.viewDidHide()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { releaseCursor() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func releaseCursor() {
        removeHint()
        // The typing view may already own the I-beam. Only clear our own cursor.
        if let hoverCursor, NSCursor.current === hoverCursor { NSCursor.arrow.set() }
        hoverCursor = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel, let placement = panel.placement, let sessionID else { return }
        removeHint()
        drag = placement.beginResize(handle: handle, pointer: panel.convertPoint(toScreen: event.locationInWindow),
                                     start: panel.frame, context: contextHeight, scale: panel.hudScale,
                                     sessionID: sessionID)
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel, let drag, drag.sessionID == sessionID else { return }
        let point = panel.convertPoint(toScreen: event.locationInWindow)
        guard moved || hypot(point.x - drag.pointer.x, point.y - drag.pointer.y) >= 3 else { return }
        moved = true
        panel.placement?.resize(drag, to: point)
    }

    override func mouseUp(with event: NSEvent) {
        if moved { (window as? MiniRecorderPanel)?.placement?.commit() }
        drag = nil
        moved = false
    }
}
