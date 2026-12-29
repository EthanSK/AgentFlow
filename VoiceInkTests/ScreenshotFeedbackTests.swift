import Darwin
import Foundation
import Testing
@testable import VoiceInkPlusPlus

struct ScreenshotFeedbackTests {
    @Test @MainActor func barMuteSuppressesTheAppShutterEvenWhenEnabled() {
        var shots = 0
        ScreenshotFeedback.playIfNeeded(.silentWand, muted: true, preference: { _ in true }) { shots += 1 }
        #expect(shots == 0)
    }


    // No sound device, live folder, or actual preferences are used in these tests.
    @Test @MainActor func fillsOnlySilentCapturesAndRespectsTheAgentFlowSwitch() {
        func count(_ source: ScreenshotFeedback.Source, enabled: Bool? = nil,
                   effects: Bool? = nil, volume: Double? = nil) -> Int {
            let settings: [String: Any?] = [
                ScreenshotFeedback.preferenceKey: enabled,
                "com.apple.sound.uiaudio.enabled": effects,
                "com.apple.sound.beep.volume": volume
            ]
            var shots = 0
            ScreenshotFeedback.playIfNeeded(source, preference: { settings[$0] ?? nil }) { shots += 1 }
            return shots
        }
        #expect(count(.macOS) == 0)
        #expect(count(.macOS, effects: true, volume: 0.6) == 0)
        #expect(count(.macOS, effects: false, volume: 0.6) == 1)
        #expect(count(.macOS, effects: true, volume: 0) == 1)
        #expect(count(.macOS, effects: false, volume: 0) == 1)
        #expect(count(.silentWand, effects: true, volume: 0.6) == 1)
        #expect(count(.silentWand, enabled: true) == 1)
        #expect(count(.silentWand, enabled: false) == 0)
        #expect(count(.macOS, enabled: false, effects: false) == 0)
    }

    @Test func onlyNewWatchedFilesCarryAShutterThroughAcceptance() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Synthetic.png")
        try Data().write(to: file)
        let created = try #require(file.resourceValues(forKeys: [.creationDateKey]).creationDate)
        func mark(_ attribute: String, _ data: Data) throws {
            let result = data.withUnsafeBytes { bytes in
                setxattr(file.path, attribute, bytes.baseAddress, bytes.count, 0, 0)
            }
            try #require(result == 0)
        }
        func pending(_ at: Date, seen: Set<String> = []) -> [(URL, Date, ScreenshotFeedback.Source?)] {
            LiveSelectionCapture.pendingScreenshots(in: directory, activatedAt: at, seen: seen)
        }

        let wand = "com.ethansk.wand.manualScreenshot"
        try mark(wand, Data("1".utf8))
        #expect(pending(created).isEmpty) // The Wand marker alone never authorizes capture.
        try mark("com.apple.metadata:kMDItemIsScreenCapture",
                 PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0))
        let fresh = try #require(pending(created).first)
        #expect(fresh.2 == .silentWand)
        let reference = try #require(LiveSelectionReference(screenshotURL: fresh.0, feedback: fresh.2))
        #expect(reference.timed(at: created).screenshotFeedback == .silentWand)
        #expect(pending(created, seen: [file.lastPathComponent]).isEmpty)
        let lookback = try #require(pending(created.addingTimeInterval(2)).first)
        #expect(lookback.2 == nil)
        #expect(pending(created.addingTimeInterval(6)).isEmpty)
        let direct = try #require(LiveSelectionReference(screenshotURL: file))
        #expect(direct.screenshotFeedback == nil)
        try mark(wand, Data("0".utf8))
        #expect(pending(created).first?.2 == .macOS)
        try mark(wand, Data("11".utf8))
        #expect(pending(created).first?.2 == .macOS)
        #expect(removexattr(file.path, wand, 0) == 0)
        #expect(pending(created).first?.2 == .macOS)
    }
}
