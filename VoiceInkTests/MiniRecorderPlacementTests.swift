import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
@MainActor
struct MiniRecorderPlacementTests {
    private let screen = CGRect(x: -1600, y: -260, width: 1600, height: 1000)

    @Test func writingBarIsTemporaryAndLimitedToItsDisplayAndOwner() throws {
        let top: CGFloat = 1080
        let bar = CGRect(x: screen.midX - 402, y: screen.minY + 16, width: 804, height: 150)
        func entry(_ rect: CGRect, pid: pid_t = 9, level: NSWindow.Level = .floating,
                   alpha: Double = 1) -> LiveSelectionWindow {
            let box = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
            return LiveSelectionWindow(ownerPID: pid, bounds: box, alpha: alpha, layer: level.rawValue)
        }
        let other = CGRect(x: 0, y: 0, width: 1920, height: top)
        let ignored = [entry(screen), entry(bar, pid: 10), entry(bar, level: .normal),
                       entry(bar, alpha: 0), entry(bar.offsetBy(dx: 1600, dy: 260))]
        #expect(MiniRecorderPlacement.writingBar(windows: ignored, receiver: 9,
                                                screen: screen, desktopTop: top) == nil)
        #expect(MiniRecorderPlacement.writingBar(windows: [entry(bar)], receiver: 9,
                                                screen: other, desktopTop: top) == nil)
        let found = MiniRecorderPlacement.writingBar(windows: ignored + [entry(bar)],
            receiver: 9, screen: screen, desktopTop: top)
        #expect(found == bar)

        let layout = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
        let panel = MiniRecorderPanel(contentRect: layout.frame(scale: 1, height: 120))
        defer { panel.close() }
        panel.placement = layout
        layout.panel = panel
        let original = panel.frame
        #expect(original.intersects(bar))
        layout.avoidWritingBar(found)
        #expect(panel.frame.minY > bar.maxY && layout.choice == nil)
        #expect(panel.frame.width == original.width && panel.frame.midX == original.midX)
        for factor: CGFloat in [0.5, 0.85, 1] {
            for height: CGFloat in [120, 300, 1200] {
                let visible = layout.frame(scale: factor, height: height)
                #expect(screen.contains(visible) && !visible.intersects(bar))
            }
        }
        let resize = layout.beginResize(handle: .right, pointer: .zero, start: panel.frame,
                                        context: 90, scale: 1, sessionID: UUID())
        layout.resize(resize, to: CGPoint(x: -40, y: 0))
        #expect(layout.choice?.bottom == 0)
        layout.avoidWritingBar(nil)
        #expect(panel.frame.minY == original.minY && panel.frame.width == original.width - 40)
        layout.move(to: CGPoint(x: original.minX, y: bar.maxY + 80))
        let saved = panel.frame
        layout.avoidWritingBar(bar)
        #expect(panel.frame == saved)
        layout.avoidWritingBar(nil)
        #expect(panel.frame == saved)
    }

    @Test func recorderRemembersEachDisplayAndResetRestoresAutomaticSizing() throws {
        let suite = "RecorderGeometry." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let defaultScale = CGFloat(RecorderHUDScaleStore.defaultScale)
        func layout(_ id: String) -> MiniRecorderPlacement {
            MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: id, defaults: defaults)
        }
        let display = layout("left")
        let initial = display.frame(scale: defaultScale, height: 144)
        let panel = MiniRecorderPanel(contentRect: initial)
        defer { panel.close() }
        panel.placement = display
        display.panel = panel
        let moved = CGPoint(x: screen.minX + 42, y: screen.minY + 155)
        display.move(to: moved)
        display.commit()
        let session = layout("left")
        #expect(session.choice?.width == nil && session.choice?.contextHeight == nil)
        let restored = session.frame(scale: defaultScale, height: 144)
        #expect(abs(restored.minX - moved.x) < 1 && restored.minY == moved.y)
        session.resize(session.beginResize(handle: .topRight, pointer: .zero, start: restored,
            context: 91, scale: defaultScale, sessionID: UUID()), to: CGPoint(x: 120, y: 85))
        session.commit()
        let next = layout("left")
        let larger = next.frame(scale: defaultScale, height: 229)
        #expect(abs(larger.minX - moved.x) < 1 && larger.minY == moved.y)
        #expect(abs(larger.width - restored.width - 120) < 0.01)
        #expect(next.contextHeight(scale: defaultScale, controls: 40, stack: 0) == 191)
        #expect(layout("other").choice == nil)
        next.updateDisplay(frame: CGRect(x: 0, y: 0, width: 760, height: 550),
                           visible: CGRect(x: 0, y: 30, width: 760, height: 490))
        let clamped = next.frame(scale: defaultScale, height: 440)
        #expect(clamped.minX >= 0 && clamped.maxX <= 760 && clamped.maxY <= 520)
        #expect(layout("left").frame(scale: defaultScale, height: 229) == larger)
        next.reset()
        #expect(layout("left").choice == nil)
        #expect(layout("left").frame(scale: defaultScale, height: 144) == initial)
    }

    @Test func restoredHeightLimitsGrowthInsteadOfFillingAnEmptyRecording() throws {
        let suite = "RecorderGeometry." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func layout() -> MiniRecorderPlacement {
            MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: "left", defaults: defaults)
        }
        let first = RecordingSession(phase: .recording)
        let next = RecordingSession(phase: .recording)
        first.liveRecordingState = .recording
        next.liveRecordingState = .recording
        defer { first.phase = .done; next.phase = .done; first.clearContext(); next.clearContext() }
        let panel = layout()
        let initial = panel.frame(scale: 1, height: 140)
        let line = MiniRecorderLayoutMetrics.singleLineHeight
        let drag = panel.beginResize(handle: .topRight, pointer: .zero, start: initial,
                                     context: 2 * line, scale: 1, sessionID: first.id)
        panel.resize(drag, to: CGPoint(x: 60, y: 180))
        panel.commit()
        let saved = try #require(panel.choice)
        let limit = try #require(saved.contextHeight)
        let restored = layout()
        #expect(restored.choice == saved)
        #expect(restored.frame(scale: 1, height: 140) == panel.frame(scale: 1, height: 140))

        func height(_ placement: MiniRecorderPlacement, _ session: RecordingSession) -> CGFloat {
            MiniRecorderStackView.transcriptHeight(for: session, placement: placement,
                width: placement.width(scale: 1),
                limit: placement.contextHeight(scale: 1, controls: 40, stack: 0))
        }
        #expect(height(panel, first) == limit)
        for placement in [panel, restored] {
            #expect(height(placement, next) == 2 * line)
            next.partialTranscript = "A wave\nAnother wave\nA third wave"
            let growing = height(placement, next)
            #expect(growing > 2 * line && growing < limit)
            next.updateTypedInput(String(repeating: "Surf\n", count: 30))
            #expect(height(placement, next) == limit)
            next.updateTypedInput("")
            next.partialTranscript = ""
            #expect(height(placement, next) == 2 * line)
            #expect(placement.choice == saved)
        }
        panel.reset()
        #expect(height(panel, first) == 2 * line)
        #expect(layout().choice == nil)
    }

    @Test func widthDragPreservesAutomaticHeightAndThePreviousVerticalLimit() {
        let panel = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
        let first = UUID()
        let start = panel.frame(scale: 1, height: 280)
        let side = panel.beginResize(handle: .right, pointer: .zero, start: start,
                                     context: 220, scale: 1, sessionID: first)
        panel.resize(side, to: CGPoint(x: 36, y: 100))
        #expect(panel.choice?.contextHeight == nil)
        let top = panel.beginResize(handle: .top, pointer: .zero, start: start,
                                    context: 220, scale: 1, sessionID: first)
        panel.resize(top, to: CGPoint(x: 0, y: 54))
        let corner = panel.beginResize(handle: .topLeft, pointer: .zero, start: start,
                                       context: 86, scale: 1, sessionID: UUID())
        panel.resize(corner, to: CGPoint(x: 50, y: 20))
        #expect(panel.choice?.contextHeight == 106)
        panel.resize(corner, to: CGPoint(x: 80, y: 0))
        #expect(panel.choice?.contextHeight == 274)
        #expect(panel.resizedSessionID == first)
    }

    @Test func recorderCornerPreservesOppositeEdgeAndProtectsTheControlBar() {
        for scale in [CGFloat(0.5), 0.85, 1] {
            let state = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
            let start = state.frame(scale: scale, height: 170 * scale)
            state.resize(state.beginResize(handle: .topLeft, pointer: .zero, start: start,
                context: 116, scale: scale, sessionID: UUID()),
                         to: CGPoint(x: 4000, y: -500))
            let smaller = state.frame(scale: scale, height: 120 * scale)
            #expect(abs(smaller.maxX - start.maxX) < 0.01)
            #expect(state.width(scale: scale) >= 520)
            #expect(state.contextHeight(scale: scale, controls: 40, stack: 46)
                >= MiniRecorderLayoutMetrics.singleLineHeight * 2)
            state.resize(state.beginResize(handle: .topRight, pointer: .zero, start: smaller,
                context: 100, scale: scale, sessionID: UUID()),
                         to: CGPoint(x: 3000, y: 3000))
            let final = state.frame(scale: scale, height: 4000)
            #expect(abs(final.minX - smaller.minX) < 0.01)
            #expect(screen.contains(final))
            let height = state.contextHeight(scale: scale, controls: 70, stack: 184)
            #expect((height + 70 + 1 + 184 + 12) * scale <= screen.height - 11.99)
        }
    }

    @Test func resizeEdgesAndCornersAnchorTheOppositeSide() throws {
        typealias Handle = MiniRecorderPlacement.Handle
        for scale in [CGFloat(0.5), 0.85, 1] {
            let start = CGRect(x: -1300, y: 0, width: 800 * scale, height: 300 * scale)
            for handle in Handle.allCases {
                let placement = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
                placement.resize(placement.beginResize(handle: handle, pointer: .zero, start: start,
                    context: 240, scale: scale, sessionID: UUID()),
                                 to: CGPoint(x: 36 * scale, y: 28 * scale))
                let choice = try #require(placement.choice)
                let frame = placement.frame(scale: scale, height: (60 + (choice.contextHeight ?? 240)) * scale)
                let left = [Handle.topLeft, .left, .bottomLeft].contains(handle)
                let right = [Handle.topRight, .right, .bottomRight].contains(handle)
                let top = [Handle.topLeft, .top, .topRight].contains(handle)
                let bottom = [Handle.bottomLeft, .bottom, .bottomRight].contains(handle)
                #expect((choice.contextHeight != nil) == (top || bottom))
                #expect(abs(frame.minX - start.minX - (left ? 36 * scale : 0)) < 0.01)
                #expect(abs(frame.maxX - start.maxX - (right ? 36 * scale : 0)) < 0.01)
                #expect(abs(frame.minY - start.minY - (bottom ? 28 * scale : 0)) < 0.01)
                #expect(abs(frame.maxY - start.maxY - (top ? 28 * scale : 0)) < 0.01)
            }
        }
    }

    @Test func resizeRegionsLeaveRecorderControlsAndTypingUsable() {
        typealias Handle = MiniRecorderPlacement.Handle
        for size in [CGSize(width: 520, height: 116), CGSize(width: 1100, height: 360)] {
            let regions = Handle.allCases.map { $0.region(in: size) }
            let xs = [CGFloat(0), size.width / 2, size.width - 1]
            let ys = [CGFloat(0), size.height / 2, size.height - 1]
            for x in xs {
                for y in ys {
                    let count = regions.filter { $0.contains(CGPoint(x: x, y: y)) }.count
                    #expect(count == (x == xs[1] && y == ys[1] ? 0 : 1))
                }
            }
            let controls = CGRect(x: 10, y: size.height - 34, width: size.width - 22, height: 28)
            let editor = CGRect(x: 16, y: 6, width: size.width - 32, height: size.height - 52)
            for region in regions {
                #expect(region.intersection(controls).isEmpty)
                #expect(region.intersection(editor).isEmpty)
            }
        }
    }

    @Test func recorderUsesOnlyNativeResizeCursorsAtEveryEdgeAndCorner() throws {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 460, height: 110),
                            styleMask: [.nonactivatingPanel], backing: .buffered, defer: true)
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 460, height: 110))
        panel.contentView = host
        let previous = NSCursor.current
        defer { previous.set() }
        for handle in MiniRecorderPlacement.Handle.allCases {
            let grip = RecorderResizeView(handle: handle)
            grip.frame = handle.region(in: host.bounds.size)
            host.addSubview(grip)
            let tracks = grip.trackingAreas.filter { $0.owner === grip }
            #expect(tracks.contains { $0.options.isSuperset(of: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect]) })
            #expect(tracks.contains { $0.options.isSuperset(of: [.activeInActiveApp, .cursorUpdate]) })
            let event = try #require(NSEvent.enterExitEvent(with: .mouseEntered,
                location: CGPoint(x: grip.frame.midX, y: grip.frame.midY), modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
            grip.mouseEntered(with: event)
            // This checks the app's own cursor request. The displayed pointer
            // belongs to macOS and is checked separately in a live window.
            let expected = handle.cursor
            #expect(NSCursor.current.hotSpot == expected.hotSpot)
            #expect(NSCursor.current.image.tiffRepresentation == expected.image.tiffRepresentation)
            #expect(host.subviews.count == 1 && grip.subviews.isEmpty)
            let textCursor = NSCursor.iBeam
            textCursor.set()
            grip.removeFromSuperview()
            #expect(NSCursor.current === textCursor)
            #expect(host.subviews.isEmpty)
        }
    }

    @Test func bottomResizeStopsAtPhysicalScreenEdge() {
        let state = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
        let start = CGRect(x: -1300, y: screen.minY + 80, width: 770, height: 280)
        state.resize(state.beginResize(handle: .bottom, pointer: .zero, start: start,
            context: 220, scale: 1, sessionID: UUID()),
                     to: CGPoint(x: -900, y: -3000))
        #expect(state.choice?.contextHeight == 300)
        #expect(state.choice?.bottom == 0)
        #expect(state.frame(scale: 1, height: 360).maxY == start.maxY)
    }

    @Test func pinnedRecorderEditorRemeasuresAfterTypingAndClearing() {
        let session = RecordingSession(phase: .recording)
        session.liveRecordingState = .recording
        defer { session.phase = .done; session.clearContext() }
        let line = MiniRecorderLayoutMetrics.singleLineHeight
        let limit = 6 * line
        for draft in ["Short", String(repeating: "Surf the face of the wave. ", count: 60), ""] {
            session.updateTypedInput(draft)
            for width in [CGFloat(525), 780, 525] {
                let measured = session.liveContextEditorHeight(width: width, contextHeight: limit)
                #expect(measured == MiniRecorderLayoutMetrics.typingHeight(
                    text: draft, width: width, maxHeight: limit - line))
            }
        }
    }

    @Test func recorderWarningsClearMovedPanelEvenAtMenuBar() {
        let size = CGSize(width: 320, height: 92)
        let above = NotificationManager.notificationOrigin(screenRect: screen, notificationSize: size,
            bottomReservedHeight: 380, recorderBottomY: screen.minY + 180)
        #expect(above.y > screen.minY + 380)
        let high = screen.maxY - 250
        let below = NotificationManager.notificationOrigin(screenRect: screen, notificationSize: size,
            bottomReservedHeight: screen.height - 12, recorderBottomY: high)
        #expect(below.y + size.height < high)
    }
}
