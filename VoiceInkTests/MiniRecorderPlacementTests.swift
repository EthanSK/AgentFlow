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
        session.resize(.init(corner: .right, pointer: .zero, start: restored,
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
            state.resize(.init(corner: .left, pointer: .zero, start: start, context: 116, scale: scale),
                         to: CGPoint(x: 4000, y: -500))
            let smaller = state.frame(scale: scale, height: 120 * scale)
            #expect(abs(smaller.maxX - start.maxX) < 0.01)
            #expect(state.width(scale: scale) >= 520)
            #expect(state.contextHeight(scale: scale, controls: 40, stack: 46)
                >= MiniRecorderLayoutMetrics.singleLineHeight * 2)
            state.resize(.init(corner: .right, pointer: .zero, start: smaller, context: 100, scale: scale),
                         to: CGPoint(x: 3000, y: 3000))
            let final = state.frame(scale: scale, height: 4000)
            #expect(abs(final.minX - smaller.minX) < 0.01)
            #expect(screen.contains(final))
            let height = state.contextHeight(scale: scale, controls: 70, stack: 184)
            #expect((height + 70 + 1 + 184 + 12) * scale <= screen.height - 11.99)
        }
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
