import AppKit
import Testing
@testable import VoiceInkPlusPlus

/// Codex highlights must never take a screenshot, including after an upgrade
/// from a version that remembered a request for pictures.
@MainActor
struct CodexSelectionImageTests {
    @Test func codexCannotUseTheTelegramFallbackEvenWithEmptyText() {
        let gesture = LiveSelectionGesture(mouseDown: CGPoint(x: 100, y: 100),
            mouseUp: CGPoint(x: 300, y: 140), displays: [CGRect(x: 0, y: 0, width: 800, height: 600)])
        var result = LiveSelectionResolution()
        result.emptyHitTests = gesture.hitTestPoints.count
        for prior in [true, false] {
            #expect(!TelegramSelectionImageCapture.mayCapture(enabled: true,
                sourceBundleID: "com.openai.codex", precedesSpeech: prior, gesture: gesture, resolution: result))
        }
        #expect(TelegramSelectionImageCapture.mayCapture(enabled: true,
            sourceBundleID: TelegramSelectionImageCapture.bundleID, precedesSpeech: false,
            gesture: gesture, resolution: result))
    }

    @Test func codexHighlightHasNoScreenCaptureOrPreferencePath() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("VoiceInk/" + path), encoding: .utf8)
        }
        let selection = try source("Services/LiveSelectionCapture.swift")
        let session = try source("Transcription/Engine/RecordingSession.swift")
        let settings = try source("Views/Settings/SettingsView.swift")
        let reader = try source("Services/LiveSelectionTextReader.swift")
        let production = [selection, session, settings, reader].joined()
        for token in ["VIPPCodexHighlightImagesEnabled", "Codex highlight images",
                      "CodexSelectionImage", "codexSelectionImageURL", "attachLiveSelectionImage",
                      "codex-highlight", "SCScreenshotManager", "CGWindowListCreateImage"] {
            #expect(!production.contains(token), "Unexpected capture path: \(token)")
        }
        #expect(selection.contains("self.onCapture(captured.timed(at: selectedAt)"))
        #expect(selection.contains("Self.selectionCapturedNotification"))
        #expect(selection.contains("outcome = \"selection-unavailable\""))
        #expect(selection.contains("else if TelegramSelectionImageCapture.mayCapture("))
        #expect(selection.contains("sourceBundleID: bundleID, precedesSpeech: precedesSpeech"))
        #expect(selection.components(separatedBy: "ImageCapture.capture(").count == 2)
    }

    @Test func formattedSelectionAndManualScreenshotStaySeparate() throws {
        let text = try #require(LiveSelectionReference("x plus")).anchored(after: "before")
        let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/manual.png")))
            .anchored(after: "before")
        let styled = LiveSelectionReference.interleaving([text, shot], with: "before after", presentation: .styledMath)
        let decoded = HistoryContextPresentation.document(styled).plainText
        let events = AgentFlowPromptViewer.events(decoded)
        #expect(events.filter { $0.tag == "codex_selection" }.count == 1)
        #expect(events.filter { $0.tag == "local_screenshot" }.count == 1)
        #expect(!events.contains { $0.tag == "app_selection_image" })
        #expect(decoded.contains("x plus"))
    }

    private func image() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8,
            bytesPerRow: 128 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 64))
        context.setFillColor(NSColor.cyan.cgColor)
        context.fill(CGRect(x: 32, y: 16, width: 64, height: 32))
        return try #require(context.makeImage())
    }

    @Test func previouslySavedCodexImageStillOpensInHistory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try TelegramSelectionImageCapture.save(image(), directory: root)
        let text = try #require(LiveSelectionReference("x plus")).anchored(after: "before")
        let base = LiveSelectionReference.interleaving([text], with: "before after", includeTiming: true)
        let tag = #"<app_selection_image index="2" source="Codex" bundle_id="com.openai.codex" path="\#(file.path)" scope="gesture_area" exact_selection="false"/>"#
        let timeline = base.replacingOccurrences(of: "</codex_selection>", with: "</codex_selection>\n\n" + tag)
        #expect(HistoryContextPresentation.hasFlowMarkers(timeline))
        #expect(HistoryContextPresentation.copyText(timeline, format: .plain) == "before\n\nafter")
        #expect(HistoryContextPresentation.copyText(timeline, format: .formatted) == timeline)
        let html = AgentFlowPromptViewer.html(timeline)
        #expect(html.contains("<h2>Selection image</h2>"))
        #expect(html.contains("<span class=\"app\">Codex</span>"))
        #expect(html.contains("Highlighted area; nearby text may be included."))
        #expect(html.components(separatedBy: "<img ").count == 2)
        #expect(!html.contains("Preview unavailable"))
    }
}
