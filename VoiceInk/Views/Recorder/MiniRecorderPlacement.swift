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

    enum Corner { case left, right }

    let objectWillChange = ObservableObjectPublisher()
    private let defaults: UserDefaults
    private let key: String?
    private(set) var screenFrame: CGRect
    private(set) var visibleFrame: CGRect
    private(set) var choice: Choice?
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
        let corner: Corner
        let pointer: CGPoint
        let start: CGRect
        let context: CGFloat
        let scale: CGFloat
    }

    func resize(_ drag: Drag, to point: CGPoint) {
        let right = drag.corner == .right
        let dx = (point.x - drag.pointer.x) * (right ? 1 : -1)
        let dy = point.y - drag.pointer.y
        let edge = right ? drag.start.minX : drag.start.maxX
        let available = right ? visibleFrame.maxX - edge : edge - visibleFrame.minX
        let maxWidth = min(visibleFrame.width - 16 * drag.scale, available)
        let outer = min(maxWidth, max(552 * drag.scale, drag.start.width + dx))
        let width = max(1, outer / drag.scale - 32)
        let height = max(2 * MiniRecorderLayoutMetrics.singleLineHeight,
                         min(drag.context + dy / drag.scale, drag.context
                             + (visibleFrame.maxY - 12 - drag.start.maxY) / drag.scale))
        let next = Choice(center: edge + (right ? outer : -outer) / 2 - screenFrame.minX,
                          bottom: drag.start.minY - screenFrame.minY,
                          width: width, contextHeight: height)
        guard next.valid, next != choice else { return }
        objectWillChange.send()
        choice = next
        panel?.applyPlacement()
    }

    func commit() {
        guard let choice, let data = try? JSONEncoder().encode(choice), let key else { return }
        defaults.set(data, forKey: key)
    }

    func reset() {
        if let key { defaults.removeObject(forKey: key) }
        objectWillChange.send()
        choice = nil
        panel?.wasDraggedByUser = false
        panel?.applyPlacement()
        panel?.notifyIfMoved()
    }
}

/// The outer NSPanel also includes the space for pending transcriptions.
/// Put the resize cursors on the live card's painted corners instead of the
/// transparent window edges. Never make the recorder key to start a drag.
struct RecorderResizeGrip: NSViewRepresentable {
    let corner: MiniRecorderPlacement.Corner
    let contextHeight: CGFloat

    func makeNSView(context: Context) -> RecorderResizeView {
        let view = RecorderResizeView()
        view.corner = corner
        view.toolTip = String(localized: "Drag to resize the recorder")
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.growArea)
        view.setAccessibilityLabel(String(localized: "Resize recorder"))
        return view
    }

    func updateNSView(_ view: RecorderResizeView, context: Context) {
        view.contextHeight = contextHeight
    }
}

final class RecorderResizeView: NSView {
    var corner = MiniRecorderPlacement.Corner.right
    var contextHeight: CGFloat = 0
    private var drag: MiniRecorderPlacement.Drag?
    private var moved = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        let cursor: NSCursor
        if #available(macOS 15, *) {
            cursor = .frameResize(position: corner == .right ? .topRight : .topLeft, directions: .all)
        } else {
            cursor = .crosshair
        }
        addCursorRect(bounds, cursor: cursor)
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel, panel.placement != nil else { return }
        drag = .init(corner: corner, pointer: panel.convertPoint(toScreen: event.locationInWindow),
                     start: panel.frame, context: contextHeight, scale: panel.hudScale)
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? MiniRecorderPanel, let drag else { return }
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
