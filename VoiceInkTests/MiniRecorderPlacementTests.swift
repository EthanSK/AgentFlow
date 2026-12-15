import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
@MainActor
struct MiniRecorderPlacementTests {
    private let screen = CGRect(x: -1600, y: -260, width: 1600, height: 1000)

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
        session.resize(.init(handle: .topRight, pointer: .zero, start: restored,
                             context: 91, scale: defaultScale), to: CGPoint(x: 120, y: 85))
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

    @Test func recorderCornerPreservesOppositeEdgeAndProtectsTheControlBar() {
        for scale in [CGFloat(0.5), 0.85, 1] {
            let state = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
            let start = state.frame(scale: scale, height: 170 * scale)
            state.resize(.init(handle: .topLeft, pointer: .zero, start: start, context: 116, scale: scale),
                         to: CGPoint(x: 4000, y: -500))
            let smaller = state.frame(scale: scale, height: 120 * scale)
            #expect(abs(smaller.maxX - start.maxX) < 0.01)
            #expect(state.width(scale: scale) >= 520)
            #expect(state.contextHeight(scale: scale, controls: 40, stack: 46)
                >= MiniRecorderLayoutMetrics.singleLineHeight * 2)
            state.resize(.init(handle: .topRight, pointer: .zero, start: smaller, context: 100, scale: scale),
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
                placement.resize(.init(handle: handle, pointer: .zero, start: start, context: 240, scale: scale),
                                 to: CGPoint(x: 36 * scale, y: 28 * scale))
                let choice = try #require(placement.choice)
                let frame = placement.frame(scale: scale, height: (60 + (try #require(choice.contextHeight))) * scale)
                let left = [Handle.topLeft, .left, .bottomLeft].contains(handle)
                let right = [Handle.topRight, .right, .bottomRight].contains(handle)
                let top = [Handle.topLeft, .top, .topRight].contains(handle)
                let bottom = [Handle.bottomLeft, .bottom, .bottomRight].contains(handle)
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

    @Test func backgroundRecorderShowsOneDirectionalHandleOnlyDuringHover() throws {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 460, height: 110),
                            styleMask: [.nonactivatingPanel], backing: .buffered, defer: true)
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 460, height: 110))
        panel.contentView = host
        for handle in MiniRecorderPlacement.Handle.allCases {
            let grip = RecorderResizeView(handle: handle)
            grip.frame = handle.region(in: host.bounds.size)
            host.addSubview(grip)
            let tracks = grip.trackingAreas.filter { $0.owner === grip }
            #expect(tracks.contains { $0.options.isSuperset(of: [.activeAlways, .mouseEnteredAndExited, .mouseMoved]) })
            #expect(tracks.contains { $0.options.isSuperset(of: [.activeInActiveApp, .cursorUpdate]) })
            func hints() -> [RecorderResizeHint] { host.subviews.compactMap { $0 as? RecorderResizeHint } }
            #expect(hints().isEmpty)
            for point in [CGPoint.zero, CGPoint(x: 320, y: 60), CGPoint(x: 460, y: 110)] {
                grip.updateHint(at: point, applicationActive: false)
                let hint = try #require(hints().first)
                #expect(hints().count == 1)
                #expect(host.bounds.contains(hint.frame))
                #expect(hint.image != nil)
                #expect(hint.hitTest(CGPoint(x: hint.frame.midX, y: hint.frame.midY)) == nil)
            }
            grip.updateHint(at: .zero, applicationActive: true)
            #expect(hints().isEmpty)
            grip.updateHint(at: .zero, applicationActive: false)
            grip.removeFromSuperview()
            #expect(hints().isEmpty)
        }
    }

    @Test func bottomResizeStopsAtPhysicalScreenEdge() {
        let state = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
        let start = CGRect(x: -1300, y: screen.minY + 80, width: 770, height: 280)
        state.resize(.init(handle: .bottom, pointer: .zero, start: start, context: 220, scale: 1),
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
