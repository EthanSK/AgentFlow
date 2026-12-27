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

    // Draw to Text has a screen-sized, click-through drawing surface and
    // a separate floating toolbar. Only the latter needs space. Work from
    // on-screen geometry: no window titles, images, handwriting or focus.
    // The Receiver owns both windows. — GPT-6.3 Astra
    static func writingBar(windows: [LiveSelectionWindow], receiver: pid_t, screen: CGRect,
                           desktopTop: CGFloat) -> CGRect? {
        for window in windows where window.ownerPID == receiver && window.alpha > 0 &&
            window.layer == NSWindow.Level.floating.rawValue {
            let box = window.bounds
            let frame = CGRect(x: box.minX, y: desktopTop - box.maxY, width: box.width, height: box.height)
            guard !frame.isEmpty, screen.contains(CGPoint(x: frame.midX, y: frame.midY)),
                  frame.width >= 3 * frame.height, frame.height < screen.height / 3,
                  frame.midY < screen.minY + screen.height / 3 else { continue }
            return frame
        }
        return nil
    }

    private(set) var writingBar: CGRect?
    var hasAdjustedFrame: Bool { choice != nil || writingBar != nil }

    func avoidWritingBar(_ bar: CGRect?) {
        guard writingBar != bar else { return }
        objectWillChange.send()
        writingBar = bar
        panel?.applyPlacement()
        panel?.notifyIfMoved()
    }

    // Keep the gap out of the user's saved position. A mirrored panel on
    // another display, or one already clear of the toolbar, stays put.
    private func floorForCard(x: CGFloat, width: CGFloat) -> CGFloat {
        guard let bar = writingBar, x < bar.maxX, x + width > bar.minX else { return screenFrame.minY }
        return bar.maxY + 10
    }

    func width(scale: CGFloat) -> CGFloat {
        let limit = max(1, visibleFrame.width / scale - 48)
        let requested = choice?.width.map { max(520, $0) } ?? MiniRecorderLayoutMetrics.liveTranscriptWidth
        return min(requested, limit)
    }

    func contextHeight(scale: CGFloat, controls: CGFloat, stack: CGFloat) -> CGFloat {
        let minimum = MiniRecorderLayoutMetrics.singleLineHeight * 2
        let room = (visibleFrame.maxY - horizontalLayout(scale: scale).floor - 12) / scale
            - controls - MiniRecorderLayoutMetrics.separatorHeight - stack - 12
        if let requested = choice?.contextHeight {
            return max(minimum, min(requested, room))
        }
        return min(max(minimum, room), MiniRecorderLayoutMetrics.contextHeightLimit(
            screenHeight: visibleFrame.height, scale: scale, controlsHeight: controls))
    }

    private func horizontalLayout(scale: CGFloat) -> (x: CGFloat, width: CGFloat, floor: CGFloat) {
        let w = (width(scale: scale) + 32) * scale
        let center = choice.map { screenFrame.minX + $0.center } ?? visibleFrame.midX
        let x = max(visibleFrame.minX, min(center - w / 2, visibleFrame.maxX - w))
        return (x, w, floorForCard(x: x, width: w))
    }

    /// The mini panel grows up from its bottom edge, including with a bottom
    /// Dock. Preserve that edge during a resize and keep the full host on screen.
    func frame(scale: CGFloat, height: CGFloat) -> CGRect {
        let layout = horizontalLayout(scale: scale)
        let h = min(height, max(1, visibleFrame.maxY - layout.floor - 12))
        let bottom = choice?.bottom ?? MiniRecorderLayoutMetrics.bottomPadding
        return CGRect(x: layout.x, y: max(layout.floor, min(screenFrame.minY + bottom, visibleFrame.maxY - h)),
                      width: layout.width, height: h)
    }

    func move(to origin: CGPoint) {
        guard let panel else { return }
        let x = min(max(visibleFrame.minX, origin.x), visibleFrame.maxX - panel.frame.width)
        let y = max(screenFrame.minY, min(origin.y, visibleFrame.maxY - panel.frame.height))
        choice = Choice(center: x + panel.frame.width / 2 - screenFrame.minX,
                        bottom: y - screenFrame.minY, width: choice?.width, contextHeight: choice?.contextHeight)
        panel.setFrameOrigin(CGPoint(x: x, y: max(y, floorForCard(x: x, width: panel.frame.width))))
    }

    struct Drag {
        let handle: Handle
        let pointer: CGPoint
        let start: CGRect
        let context: CGFloat
        let scale: CGFloat
        let sessionID: UUID
        let originalBottom: CGFloat
        let originalLimit: CGFloat?
        let originalOwner: UUID?
    }

    func beginResize(handle: Handle, pointer: CGPoint, start: CGRect, context: CGFloat,
                     scale: CGFloat, sessionID: UUID) -> Drag {
        Drag(handle: handle, pointer: pointer, start: start, context: context, scale: scale,
             sessionID: sessionID, originalBottom: choice?.bottom ?? 0,
             originalLimit: choice?.contextHeight, originalOwner: resizedSessionID)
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
        // Pulling a side or top edge while temporarily lifted changes
        // size only. A deliberate pull of the lower edge can move it.
        let savedBottom = writingBar != nil && !(handle.bottomEdge && changedHeight)
            ? drag.originalBottom : bottom - screenFrame.minY
        let next = Choice(center: center - screenFrame.minX, bottom: savedBottom,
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

final class RecorderResizeView: NSView {
    let handle: MiniRecorderPlacement.Handle

    init(handle: MiniRecorderPlacement.Handle) {
        self.handle = handle
        super.init(frame: .zero)
        // Install during construction. A newly hosted edge can be visible
        // before AppKit calls updateTrackingAreas. inVisibleRect follows every
        // layout change. activeAlways supports enter/exit on non-key panels.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [
            .mouseEnteredAndExited, .activeAlways, .inVisibleRect
        ], owner: self, userInfo: nil))
        // AppKit does not deliver cursorUpdate with activeAlways. Register it
        // separately so the hosting view cannot reset the active resize cursor.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [
            .cursorUpdate, .activeInActiveApp, .inVisibleRect
        ], owner: self, userInfo: nil))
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
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: handle.cursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        showCursor()
    }

    // Ethan wants the macOS pointer itself at every edge and corner.
    // Leave the existing app in focus and never draw a second arrow over
    // the recorder, even when macOS retains its regular pointer. — GPT-6.3 Astra
    private func showCursor() {
        let cursor = hoverCursor ?? handle.cursor
        hoverCursor = cursor
        cursor.set()
    }

    override func mouseEntered(with event: NSEvent) {
        showCursor()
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
        // The typing view may already own the I-beam. Only clear our own cursor.
        if let hoverCursor, NSCursor.current === hoverCursor { NSCursor.arrow.set() }
        hoverCursor = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel, let placement = panel.placement, let sessionID else { return }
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
