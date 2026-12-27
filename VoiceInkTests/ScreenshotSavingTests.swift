import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

struct ScreenshotSavingTests {
    // Never exercise the real account-wide Screenshot switch in an automated test.
    private func fixture() -> ScreenshotSaving {
        ScreenshotSaving(domain: "AgentFlow.ScreenshotSavingTests.\(UUID().uuidString)")
    }

    @Test func changingTheFloatingThumbnailPreservesOtherScreenshotOptions() throws {
        let settings = fixture()
        let defaults = try #require(settings.defaults)
        defer { defaults.removePersistentDomain(forName: settings.domain) }
        defaults.set("/example/screenshots", forKey: "location")
        defaults.set("jpg", forKey: "type")
        defaults.set("clipboard", forKey: "target")
        for value in [false, true, false] {
            #expect(settings.setThumbnail(value))
            let stored = try #require(defaults.persistentDomain(forName: settings.domain))
            #expect(stored["show-thumbnail"] as? Bool == value)
            #expect(stored["location"] as? String == "/example/screenshots")
            #expect(stored["type"] as? String == "jpg")
            #expect(stored["target"] as? String == "clipboard")
        }
    }

    @MainActor @Test func dashboardTracksThumbnailAndSaveDestinationWithoutWritingOnOpen() async throws {
        let settings = fixture()
        let defaults = try #require(settings.defaults)
        defer { defaults.removePersistentDomain(forName: settings.domain) }
        let host = NSHostingView(rootView: ScreenshotSavingControl(.dashboard, preferences: settings)
            .frame(width: 460))
        // Keep one view mounted. A fresh view per step would miss broken observation.
        func showsReminder(_ expected: Bool) async -> Bool {
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            repeat {
                host.layoutSubtreeIfNeeded()
                if (host.fittingSize.height > 0) == expected { return true }
                await Task.yield()
            } while ContinuousClock.now < deadline
            return false
        }
        #expect(await showsReminder(true))
        #expect(defaults.persistentDomain(forName: settings.domain)?["show-thumbnail"] == nil)
        #expect(settings.setThumbnail(false))
        #expect(await showsReminder(false))
        defaults.set(true, forKey: "show-thumbnail")
        #expect(await showsReminder(true))
        defaults.set(false, forKey: "show-thumbnail")
        #expect(await showsReminder(false))
        defaults.set("clipboard", forKey: "target")
        #expect(await showsReminder(true))
        defaults.set("file", forKey: "target")
        #expect(await showsReminder(false))
        defaults.removeObject(forKey: "show-thumbnail")
        #expect(await showsReminder(true))
    }

    @MainActor @Test func historyWarnsAfterSetupAndReturnsTheSpaceWhenReady() async throws {
        let settings = fixture()
        let defaults = try #require(settings.defaults)
        defer { defaults.removePersistentDomain(forName: settings.domain) }
        #expect(ViewType.openingDestination() == .history)
        let host = NSHostingView(rootView: HistorySearchAndCards(
            searchText: .constant(""), busy: true, screenshotPreferences: settings
        ) { HistoryCardScrollView { Text("First recording") } }
            .frame(width: 640, height: 560))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 560)
        func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for child in view.subviews {
                if let scroll = scrollView(in: child) { return scroll }
            }
            return nil
        }
        // The outer History surface always fills the window. Measure the
        // space available for recordings inside it, including after dismissal.
        host.layoutSubtreeIfNeeded()
        let cards = try #require(scrollView(in: host))
        let withReminder = cards.bounds.height
        #expect(withReminder > 100)
        #expect(settings.setThumbnail(false))
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while cards.bounds.height <= withReminder + 90 && ContinuousClock.now < deadline {
            await Task.yield()
            host.layoutSubtreeIfNeeded()
        }
        #expect(cards.bounds.height > withReminder + 90)
    }

    @MainActor @Test func screenshotSetupFitsBothDashboardAndSettings() throws {
        let settings = fixture()
        let defaults = try #require(settings.defaults)
        defer { defaults.removePersistentDomain(forName: settings.domain) }
        for (name, placement) in [("dashboard", ScreenshotSavingControl.Placement.dashboard), ("settings", .settings)] {
            for scheme in [ColorScheme.light, .dark] {
                let view = VStack(alignment: .leading) {
                    ScreenshotSavingControl(placement, preferences: settings)
                }
                .frame(width: 440)
                .padding()
                .background(scheme == .dark ? Color(white: 0.11) : Color(white: 0.97))
                .environment(\.colorScheme, scheme)
                let host = NSHostingView(rootView: view)
                let size = host.fittingSize
                #expect(size.width <= 475 && size.height > 50 && size.height < 350)
                guard let folder = ProcessInfo.processInfo.environment["AGENTFLOW_SURF_FRAMES"] else { continue }
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                let frame = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: frame)
                let png = try #require(frame.representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("screenshot-\(name)-\(scheme == .dark ? "dark" : "light").png"), options: .atomic)
            }
        }
    }
}
