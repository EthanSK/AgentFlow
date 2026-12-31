// Native window fixtures exercise real History actions, zoom and bounded layout
// with synthetic data only. Run on the Mini through Xcode's canonical test action.
import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
struct MainWindowPresentationTests {
    @MainActor @Test func recordingPicksSwitchChangesPlaybackWithoutClearingSelections() throws {
        let suite = "RecordingPicksSwitch." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = CustomSoundManager(defaults: defaults, changes: NotificationCenter())
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, recordingSounds: manager) {}
        let selection = RecordingSoundSelection(start: ["first"], stop: ["second"])
        #expect(library.apply(selection))
        let host = NSHostingView(rootView: SoundRoleSwitch(library: library, use: .start, saveFailed: .constant(false))
            .frame(width: 100, height: 50))
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 100, height: 50),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        window.makeKey()
        defer { window.orderOut(nil); window.close() }
        settle(host)
        for enabled in [false, true] {
            try click(window, windowPoint: NSPoint(x: 50, y: 25))
            settle(host)
            #expect(library.startEnabled == enabled)
            #expect(library.stopEnabled && library.selection == selection)
            let saved = defaults.string(forKey: CustomSoundManager.SoundType.start.selectionKey)
            #expect(saved == (enabled ? "builtIn" : "none"))
        }
    }

    @MainActor @Test func recordingSoundsUseTheAppAppearanceAndKeepBothSelections() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "RecordingSoundsViewTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set(false, forKey: GongRoomExtension.enabledKey)
        let room = GongRoomExtension(defaults: defaults, home: folder, soundsChanged: {})
        let names = ["Hollow block", "Coconut", "Damp hide", "Low water drum", "Birch tom",
                     "Canvas tap", "Palm on fabric", "Muted tabla", "Bongo thumb", "Shore break"]
        let clips = try names.enumerated().map { index, name in
            let id = "effect-\(index)"
            // The appearance test never requests playback or touches the real sound library.
            try Data(count: 44).write(to: folder.appending(path: id + ".wav"))
            return RecordingClip(id: id, name: name, source: "Percussion", milliseconds: 88 + index * 51,
                                 favourite: index == 0, goodStart: index < 3, goodEnd: (3...5).contains(index),
                                 isNew: false)
        }
        try JSONEncoder().encode(clips).write(to: folder.appending(path: "library.json"))
        let catalogue = GongRoomLibrary(folder: folder, sounds: folder.appending(path: "sounds"))
        try FileManager.default.createDirectory(at: catalogue.sounds, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "send_sound.py"))
        let assets = folder.appending(path: "assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let gong: [String: Any] = ["id": "A", "name": "Bell Across the Valley", "cents": 10,
                                   "maker": "Codex", "subtitle": "Bell",
                                   "strikes": [["file": "first", "duration": 4.1],
                                               ["file": "second", "duration": 3.6]]]
        try JSONSerialization.data(withJSONObject: ["volume": 0.35, "tracks": [gong]])
            .write(to: assets.appending(path: "rotation.json"))
        try JSONEncoder().encode(["A"]).write(to: assets.appending(path: "stars.json"))
        let manager = CustomSoundManager(defaults: defaults, changes: NotificationCenter())
        let library = RecordingSoundLibrary(folder: folder, defaults: defaults, recordingSounds: manager,
                                            gongSource: { catalogue }, notify: {})
        #expect(library.clips.contains { $0.gongID == "A" && $0.codexSend == true })
        var selection = RecordingSoundSelection()
        selection.usePicks(from: clips)
        #expect(library.apply(selection))
        try Data("1\n".utf8).write(to: folder.appending(path: ".shared-picks-v1"))
        let marks = Dictionary(uniqueKeysWithValues: clips.map { clip in
            (clip.id, clip.goodStart ? ["start"] : clip.goodEnd ? ["end"] : [])
        })
        try JSONEncoder().encode(marks).write(to: folder.appending(path: "ratings.json"))
        library.reload()
        #expect(library.sharedPicks && library.selection == selection)
        for scheme in [ColorScheme.light, .dark] {
            try library.setSendEnabled(scheme == .dark)
            library.useStartPicks = scheme == .light
            library.useStopPicks = scheme == .light
            let view = HStack(spacing: 0) {
                AppSidebar(navigation: PageNavigation(initial: .extensions))
                RecordingSoundsView(library: library, gongRoom: room)
            }
            .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight)
            .background(SurfScene(selection: .extensions))
            .environment(\.colorScheme, scheme)
            try withWindow(view) { window in
                let host = try #require(window.contentView)
                #expect(library.chosenCount(.start) == 3 && library.chosenCount(.stop) == 3)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                #expect(bitmap.pixelsWide > bitmap.pixelsHigh)
                if let output = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] {
                    let directory = URL(fileURLWithPath: output)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    try data.write(to: directory.appendingPathComponent("sound-effects-\(scheme).png"))
                }
            }
            #expect(library.selection == selection)
        }
    }

    @MainActor @Test func sidebarKeepsFrequentToolsFirstAndAudioNavigationCompatible() throws {
        #expect(ViewType.sidebarItems == [
            .history, .vocabulary, .models, .audio, .dashboard, .extensions, .transcribeAudio, .modes, .settings
        ])
        #expect(ViewType.audio.title == LocalizedStringKey("Audio Settings"))
        #expect(ViewType.destination(named: "Audio") == .audio)

        guard let directory = ProcessInfo.processInfo.environment["VIPP_TEST_HISTORY_LAZY_SNAPSHOTS"] else { return }
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            let view = AppSidebar(navigation: PageNavigation(initial: .audio))
                .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight,
                       alignment: .leading)
                .background(SurfScene(selection: .audio))
                .environment(\.colorScheme, scheme)
            try withWindow(view) { window in
                let host = try #require(window.contentView)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let data = try #require(bitmap.representation(using: .png, properties: [:]))
                try data.write(to: folder.appendingPathComponent("sidebar-\(scheme).png"))
            }
        }
    }

    @MainActor @Test func sidebarLeavesTheWaterUntintedBesideTheButtons() throws {
        for scheme in [ColorScheme.light, .dark] {
            let view = AppSidebar(navigation: PageNavigation(initial: .history))
                .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight,
                       alignment: .leading)
                .background(Color(red: 0.15, green: 0.67, blue: 0.91))
                .environment(\.colorScheme, scheme)
            try withWindow(view) { window in
                let host = try #require(window.contentView)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                // Compare the empty gutter with the same water outside the list.
                // Sample both ends of the former gradient at any display scale. — GPT-6.3 Astra
                for y in [3, 5, 7].map({ bitmap.pixelsHigh * $0 / 10 }) {
                    let gutter = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 200, y: y)?.usingColorSpace(.sRGB))
                    let water = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
                    #expect(water.blueComponent - water.redComponent > 0.5)
                    #expect(abs(gutter.redComponent - water.redComponent) < 0.02)
                    #expect(abs(gutter.greenComponent - water.greenComponent) < 0.02)
                    #expect(abs(gutter.blueComponent - water.blueComponent) < 0.02)
                }
            }
        }
    }

    @Test func startupPlacementNeedsThreeDisplaysAndOnePhysicalLaptopScreen() {
        let laptop = MainWindowDisplay(visibleFrame: NSRect(x: -1728, y: 0, width: 1728, height: 1050), isBuiltIn: true)
        let external = MainWindowDisplay(visibleFrame: NSRect(x: 0, y: 0, width: 3440, height: 1400), isBuiltIn: false)
        #expect(WindowManager.startupLaptopFrame(displays: [laptop]) == nil)
        #expect(WindowManager.startupLaptopFrame(displays: [external, laptop]) == nil)
        #expect(WindowManager.startupLaptopFrame(displays: [external, external, laptop]) == laptop.visibleFrame)
        #expect(WindowManager.startupLaptopFrame(displays: [external, external, external]) == nil)
        #expect(WindowManager.startupLaptopFrame(displays: [laptop, external, laptop]) == nil)
    }

    @Test func laptopPlacementCentersWithinUsableScreenAndPreservesMinimumSize() {
        let visible = NSRect(x: -1728, y: -200, width: 1728, height: 1050)
        let large = WindowManager.borderedFrame(windowFrame: NSRect(x: 2000, y: 500, width: 1400, height: 1000),
            minimumSize: NSSize(width: 855, height: 689), visibleFrame: visible)
        #expect(abs(large.width - 921.6) < 0.01)
        #expect(large.height == 689)
        #expect(large.midX == visible.midX && large.midY == visible.midY)
        #expect(visible.contains(large))
        let small = WindowManager.borderedFrame(windowFrame: NSRect(x: 0, y: 0, width: 400, height: 300),
            minimumSize: NSSize(width: 300, height: 200), visibleFrame: visible)
        #expect(small.size == NSSize(width: 400, height: 300))
    }

    @Test func mainAppDefaultIsActualSizeWithoutChangingRecorderScale() {
        #expect(MainWindowLayout.defaultZoom == 1)
        #expect(MainWindowLayout.minimumSize == CGSize(width: 950, height: 730))
        #expect(RecorderHUDScaleStore.defaultScale == 0.85)
    }

    @MainActor @Test func mainWindowZoomPersistsClampsAndResetsIndependently() throws {
        let suite = "MainWindowZoomTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(0.8, forKey: "RecorderHUDScale")
        let store = MainWindowZoomStore(defaults: defaults)
        #expect(store.scale == 1)
        store.apply(.zoomIn)
        #expect(store.percentage == 110)
        #expect(MainWindowZoomStore(defaults: defaults).scale == 1.1)
        store.apply(.zoomOut)
        #expect(store.scale == 1)
        store.setScale(100)
        #expect(store.scale == 1.5 && !store.canZoomIn)
        store.setScale(-1)
        #expect(store.scale == 0.75 && !store.canZoomOut)
        store.apply(.actualSize)
        #expect(store.scale == 1)
        store.setScale(.nan)
        #expect(store.scale == 1)
        #expect(defaults.double(forKey: "RecorderHUDScale") == 0.8)
        #expect(MainWindowLayout.minimumSize(at: 0.8) == CGSize(width: 760, height: 584))
    }

    @MainActor @Test func mainWindowZoomShortcutsRequireMainWindowAndCommand() throws {
        func event(_ text: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 24))
        }
        for text in ["+", "="] {
            #expect(MainWindowZoomAction.from(try event(text, .command), mainWindowIsKey: true) == .zoomIn)
            #expect(MainWindowZoomAction.from(try event(text, [.command, .shift]), mainWindowIsKey: true) == .zoomIn)
        }
        #expect(MainWindowZoomAction.from(try event("-", .command), mainWindowIsKey: true) == .zoomOut)
        #expect(MainWindowZoomAction.from(try event("0", .command), mainWindowIsKey: true) == .actualSize)
        for flags: NSEvent.ModifierFlags in [[], .shift, .option, [.command, .option], [.command, .control]] {
            #expect(MainWindowZoomAction.from(try event("=", flags), mainWindowIsKey: true) == nil)
        }
        #expect(MainWindowZoomAction.from(try event("=", .command), mainWindowIsKey: false) == nil)
    }

    @MainActor @Test func backAndForwardRememberVisitsAndDiscardOnlyTheAbandonedBranch() {
        let pages = PageNavigation()
        let otherWindow = PageNavigation(initial: .settings)
        #expect(pages.current == .history)
        pages.goForward()
        pages.goBack()
        #expect(pages.backDestination == nil && pages.forwardDestination == nil)
        let visits = ViewType.sidebarItems + [.history, .modes]
        for page in visits { pages.visit(page) }
        for page in visits.dropLast().reversed() {
            pages.goBack()
            #expect(pages.current == page)
            pages.visit(page) // Reselecting the current page preserves Forward.
        }
        #expect(pages.backDestination == nil)
        for page in visits.dropFirst() {
            pages.goForward()
            #expect(pages.current == page)
        }
        pages.goBack()
        pages.visit(.audio)
        pages.goForward()
        #expect(pages.current == .audio)
        #expect(pages.forwardDestination == nil && pages.backDestination == .history)
        #expect(otherWindow.current == .settings && otherWindow.backDestination == nil)
    }

    @MainActor @Test func auxiliaryButtonsShareThePageHistoryWithoutTakingMiddleClick() {
        let pages = PageNavigation()
        #expect(!pages.handleMouseButton(3))
        pages.visit(.vocabulary)
        #expect(!pages.handleMouseButton(4))
        #expect(!pages.handleMouseButton(2))
        #expect(!pages.handleMouseButton(5))
        #expect(pages.current == .vocabulary)
        #expect(pages.handleMouseButton(3))
        #expect(pages.current == .history)
        #expect(pages.handleMouseButton(4))
        #expect(pages.current == .vocabulary)
        pages.goBack()
        pages.visit(.settings)
        #expect(!pages.handleMouseButton(4))
        #expect(pages.current == .settings)
    }

    @MainActor @Test func pageHeaderButtonsAndShortcutsNavigateTheSameSidebarAtEveryZoom() throws {
        let suite = "PageNavigation-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MainWindowZoomStore(defaults: defaults)
        for scale in [0.75, 1.0, 1.5] {
            store.setScale(scale)
            let pages = PageNavigation()
            let size = MainWindowLayout.minimumSize(at: scale)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: size),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: AppSidebar(navigation: pages)
                .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight,
                       alignment: .topLeading)
                .modifier(MainWindowZoom(store: store)))
            window.contentView = host
            window.orderFrontRegardless()
            window.makeKey()
            defer { window.orderOut(nil); window.close() }
            settle(host)
            @MainActor func press(_ x: CGFloat, _ y: CGFloat) throws {
                try click(window, windowPoint: NSPoint(x: x * scale, y: size.height - y * scale))
            }
            @MainActor func command(_ text: String, code: UInt16) throws {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: text,
                    charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
                #expect(window.performKeyEquivalent(with: event))
                settle(host)
            }
            try press(60, 74) // Back is disabled on first opening.
            #expect(pages.current == .history)
            // Exercise the actual row hit targets, including the pages moved lower down.
            for (index, page) in ViewType.sidebarItems.dropLast().enumerated().dropFirst() {
                try press(80, 117 + CGFloat(index) * 44)
                #expect(pages.current == page)
            }
            #expect(pages.current == .modes)
            try press(60, 74)
            #expect(pages.current == .transcribeAudio)
            try press(160, 74)
            #expect(pages.current == .modes)
            try command("[", code: 33)
            #expect(pages.current == .transcribeAudio)
            try command("]", code: 30)
            #expect(pages.current == .modes)
            try press(60, 74)
            try press(80, 469) // Settings is the next row after Modes.
            try press(160, 74)
            #expect(pages.current == .settings && pages.forwardDestination == nil)
        }
    }

    // Use the real preview hierarchy with a synthetic page. The shortcut must
    // not take a click from Settings or dismiss the page being edited. — GPT-6.3 Astra
    private struct PreviewFixture: View {
        @State private var preview = false
        let navigation: PageNavigation
        let changed: (Bool) -> Void

        var body: some View {
            SurfPages(navigation: navigation, showingSurf: $preview,
                      detailContent: Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity))
                .onChange(of: preview) { _, value in changed(value) }
                .environment(\.colorScheme, .dark)
        }
    }

    @MainActor @Test func onlyDoubleClickingEmptySidebarPreviewsAndCloseRestoresTheSamePage() throws {
        let pages = PageNavigation()
        var previews: [Bool] = []
        let fixture = PreviewFixture(navigation: pages) { previews.append($0) }
        try withWindow(fixture) { window in
            let host = try #require(window.contentView)
            let zoom = MainWindowLayout.defaultZoom
            @MainActor func press(_ x: CGFloat, _ y: CGFloat, count: Int = 1) throws {
                let point = NSPoint(x: x * zoom, y: MainWindowLayout.minimumSize.height - y * zoom)
                try click(window, windowPoint: point, count: count)
            }
            try press(80, 469) // Settings, directly after Modes
            try press(80, 469, count: 2)
            #expect(pages.current == .settings && previews.isEmpty)
            try press(340, 690)
            try press(340, 690, count: 2)
            #expect(previews.isEmpty)
            try press(80, 697) // former Settings position
            #expect(pages.current == .settings && previews.isEmpty)
            try press(80, 697, count: 2)
            settle(host)
            #expect(previews == [true])
            try saveHistoryLayoutSnapshot(host, suffix: "surf-preview")
            try press(194, 30) // existing Close preview button
            settle(host)
            #expect(previews == [true, false] && pages.current == .settings)
            try saveHistoryLayoutSnapshot(host, suffix: "surf-restored")
            try press(80, 117)
            #expect(pages.current == .history)
            try press(154, 528)
            try press(154, 528, count: 2)
            settle(host)
            #expect(previews == [true, false, true] && pages.current == .history)
            try press(194, 30)
            settle(host)
            #expect(previews == [true, false, true, false] && pages.current == .history)
        }
    }

    @MainActor @Test func mainWindowZoomPreservesClickTargetsAtSmallAndLargeScales() throws {
        let suite = "MainWindowZoomClicks-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MainWindowZoomStore(defaults: defaults)
        for scale in [0.75, 1.0, 1.2, 1.5] {
            store.setScale(scale)
            var clicks = 0
            let size = MainWindowLayout.minimumSize(at: scale)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: size),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView:
                Button("Zoom test") { clicks += 1 }
                    .frame(width: 160, height: 40)
                    .position(x: 200, y: 80)
                    .frame(width: MainWindowLayout.logicalWidth,
                           height: MainWindowLayout.logicalMinimumHeight, alignment: .topLeading)
                    .modifier(MainWindowZoom(store: store)))
            window.contentView = host
            window.orderFrontRegardless()
            window.makeKey()
            defer { window.orderOut(nil); window.close() }
            settle(host)
            #expect(host.bounds.size == host.frame.size)
            try click(window, windowPoint: NSPoint(x: 200 * scale,
                y: (MainWindowLayout.logicalMinimumHeight - 80) * scale))
            #expect(clicks == 1)
        }
    }

    @MainActor @Test func mainWindowZoomResizesAfterSwiftUILayoutUpdates() throws {
        let suite = "MainWindowZoomResize-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MainWindowZoomStore(defaults: defaults)
        let manager = WindowManager(zoomStore: store)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100),
            size: MainWindowLayout.minimumSize), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Color.gray.modifier(MainWindowZoom(store: store)))
        window.contentView = host
        manager.registerMainWindow(window)
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.close() }
        settle(host)
        for scale in [1.2, 0.8, 1.0] {
            store.setScale(scale)
            settle(host)
            #expect(abs(window.contentRect(forFrameRect: window.frame).width - 950 * scale) < 1)
            #expect(abs(host.frame.width - 950 * scale) < 1)
            #expect(host.bounds.size == host.frame.size)
        }
    }

    @MainActor @Test func collapsedHistoryCopyWorksAtEnlargedSizeWithoutExpanding() async throws {
        let canonical = "Opening words\n<app_selection source=\"test\"><text>"
            + String(repeating: "Do not lose any of this full context. ", count: 1000)
            + "</text></app_selection>\nFinal words"
        let styled = LiveSelectionStyledMath.coloredXML(canonical, color: LiveSelectionStyledMath.selectionColor)
        let rows = [
            Transcription(text: canonical, duration: 0, enhancedText: "Short enhanced preview"),
            Transcription(text: "Opening words\n\nFinal words", duration: 0, realtimeDraftText: canonical,
                          transcriptionStatus: .completed),
            Transcription(text: "", duration: 0, realtimeDraftText: canonical,
                          transcriptionStatus: .recoveredAfterInterruption),
            Transcription(text: styled, duration: 0)
        ]
        let pasteboard = NSPasteboard.general
        let savedItems = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        defer {
            pasteboard.clearContents()
            let restored = savedItems.map { values in
                let item = NSPasteboardItem()
                values.forEach { item.setData($0.1, forType: $0.0) }
                return item
            }
            pasteboard.writeObjects(restored)
        }
        for (rowIndex, row) in rows.enumerated() {
            var expanded = 0
            var checked = 0
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100),
                size: MainWindowLayout.minimumSize), styleMask: [.titled, .resizable],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView:
                HistoryCardRow(transcription: row, isExpanded: false, isChecked: false,
                    onToggleExpand: { expanded += 1 }, onToggleCheck: { checked += 1 },
                    onShowInfo: {})
                    .frame(width: MainWindowLayout.logicalWidth,
                           height: MainWindowLayout.logicalMinimumHeight, alignment: .topLeading)
                    .modifier(MainWindowZoom())
            )
            window.contentView = host
            window.orderFrontRegardless()
            window.makeKey()
            defer { window.orderOut(nil); window.close() }
            // Give the mounted SwiftUI controls their real main-actor turn before
            // the first click. The former nested run-loop wait did not yield the
            // test task; keep its existing150ms setup budget. — GPT-6.1 Sol
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            #expect(host.frame.size == MainWindowLayout.minimumSize)
            #expect(host.bounds.size == host.frame.size)

            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let path = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AgentFlow-HistoryHeader-fixture.png")
                try bitmap.representation(using: .png, properties: [:])?
                    .write(to: path)
                print("History header fixture: \(path.path)")
            }

            // Real mouse events at the scaled Copy control, not its action or
            // AXPress. It must work before expansion, including a recovered draft.
            // Seed synthetic text so a missed click cannot print the worker's
            // existing clipboard in a failed expectation. Compare only a Boolean;
            // a concurrent clipboard change must not leak private text either.
            // Exact payload checks remain mandatory. — GPT-6.1 Sol
            pasteboard.clearContents()
            #expect(pasteboard.setString("Synthetic Copy fixture pending", forType: .string))
            let beforeCopy = pasteboard.changeCount
            try click(window, logicalPoint: NSPoint(x: 730, y: 14))
            print("HistoryCopyFixture row=\(rowIndex) appActive=\(NSApp.isActive) keyWindow=\(window.isKeyWindow) clipboardChanged=\(pasteboard.changeCount != beforeCopy)")
            let plainMatches = pasteboard.string(forType: .string) == "Opening words\n\nFinal words"
            #expect(plainMatches, "Plain Copy payload mismatch in synthetic row \(rowIndex)")
            #expect(expanded == 0 && checked == 0)
            let savedSource = row.historyDisplayText
            try click(window, logicalPoint: NSPoint(x: 850, y: 14))
            expectClipboard(HistoryContextPresentation.message(for: row).text)
            expectClipboard(canonical)
            #expect(expanded == 0 && checked == 0)
            #expect(row.historyDisplayText == savedSource)

            // Optional native fixture artifact for a visual check, using only
            // synthetic test content and never a user's saved History.
            if row.text == styled,
               let path = ProcessInfo.processInfo.environment["VIPP_TEST_HISTORY_COPY_SNAPSHOT"],
               let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: path))
            }

            // The independent entry opener still receives clicks under zoom.
            try click(window, logicalPoint: NSPoint(x: 300, y: 20))
            #expect(expanded == 1 && checked == 0)
        }

        var selected = 0, checked = 0
        let row = Transcription(text: styled, duration: 0)
        try withWindow(TranscriptionListItem(transcription: row, isSelected: false, isChecked: false,
            onSelect: { selected += 1 }, onToggleCheck: { checked += 1 })) { window in
            try click(window, logicalPoint: NSPoint(x: 892, y: 24))
            expectClipboard("Opening words\n\nFinal words")
            try click(window, logicalPoint: NSPoint(x: 926, y: 24))
            expectClipboard(canonical)
            #expect(selected == 0 && checked == 0)
        }
    }

    @MainActor @Test func historyFailureBadgeFollowsTheSavedOutcomeEvenWithADraft() throws {
        let row = Transcription(text: "Failed is a word in this transcript.", duration: 4,
                                realtimeDraftText: "A saved draft")
        for status: TranscriptionStatus? in [.completed, .failed, .pending, .recoverableDraft,
                                             .recoveredAfterInterruption, .canceled, .canceledWithResult, nil] {
            row.transcriptionStatus = status?.rawValue
            let renderer = ImageRenderer(content: HistoryEntryHeading(transcription: row)
                .frame(width: 240, height: 32, alignment: .leading)
                .background(.white).environment(\.colorScheme, .light))
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            var red = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if color.redComponent > 0.55 && color.greenComponent < 0.3 && color.blueComponent < 0.4 {
                        red += 1
                    }
                }
            }
            #expect((red > 60) == (status == .failed))
        }
    }

    @MainActor @Test func historyCardsKeepFailureVisibleAcrossLayouts() throws {
        let success = Transcription(text: "Meet me by the steps just before high tide.", duration: 6,
                                    transcriptionStatus: .completed)
        let failure = Transcription(text: "Transcription failed. The service was unavailable.", duration: 10,
                                    transcriptionStatus: .failed)
        let retained = Transcription(text: "Transcription failed. The request timed out.", duration: 18,
                                     realtimeDraftText: "We can try the sheltered side of the bay.",
                                     transcriptionStatus: .failed)
        for scheme in [ColorScheme.dark, .light] {
            let view = HStack(alignment: .top, spacing: 12) {
                VStack {
                    TranscriptionListItem(transcription: failure, isSelected: true, isChecked: false,
                                          onSelect: {}, onToggleCheck: {})
                    TranscriptionListItem(transcription: success, isSelected: false, isChecked: true,
                                          onSelect: {}, onToggleCheck: {})
                }
                .frame(width: 284)
                .background(AppTheme.Surface.window)
                VStack(spacing: 12) {
                    ForEach([success, failure, retained], id: \.id) { row in
                        HistoryCardRow(transcription: row, isExpanded: row.id == retained.id,
                                       isChecked: false, onToggleExpand: {}, onToggleCheck: {}, onShowInfo: {})
                            .historyCardSurface()
                    }
                }
            }
            .padding(16)
            .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight,
                   alignment: .top)
            .background(SurfScene(selection: .history))
            .environment(\.colorScheme, scheme)
            try withWindow(view) { window in
                let host = try #require(window.contentView)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                #expect(bitmap.pixelsWide >= 950)
                if let directory = ProcessInfo.processInfo.environment["VIPP_TEST_HISTORY_LAZY_SNAPSHOTS"] {
                    let destination = URL(fileURLWithPath: directory)
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    let data = try #require(bitmap.representation(using: .png, properties: [:]))
                    try data.write(to: destination.appendingPathComponent("history-cards-\(scheme).png"))
                }
            }
        }
    }

    @MainActor @Test func historyRetryIsTopLevelAndDoesNotExpandOrCheckTheRow() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try Data([0]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let row = Transcription(text: "Transcription Failed", duration: 0,
                                audioFileURL: url.absoluteString, transcriptionStatus: .failed)
        var retries = 0, expanded = 0, checked = 0
        try withWindow(HistoryCardRow(transcription: row, isExpanded: false, isChecked: false,
            onToggleExpand: { expanded += 1 }, onToggleCheck: { checked += 1 },
            onShowInfo: {}, onRetry: { retries += 1 })) { window in
            try click(window, logicalPoint: NSPoint(x: 690, y: 14))
            #expect(retries == 1 && expanded == 0 && checked == 0)
        }
    }

    @MainActor @Test func expandedHistoryShowsTheFlowMessageAndOnlyRawWordsBelow() throws {
        let xml = "<speech start_at=\"123\" end_at=\"456\">\n\nMy complete request.\n\n</speech>\n"
            + "<app_selection source=\"Example\"><text>Selected context stays here.</text></app_selection>"
        let row = Transcription(text: "My complete request.", duration: 0,
            realtimeDraftText: xml, transcriptionStatus: .completed)
        let before = row.realtimeDraftText
        for expanded in [false, true] {
            try withWindow(HistoryCardRow(transcription: row, isExpanded: expanded, isChecked: false,
                onToggleExpand: {}, onToggleCheck: {}, onShowInfo: {})) { window in
                let host = try #require(window.contentView)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let path = FileManager.default.temporaryDirectory.appendingPathComponent(
                    "AgentFlow-447-History-\(expanded ? "expanded" : "collapsed").png")
                try #require(bitmap.representation(using: .png, properties: [:])).write(to: path)
                print("Flow History fixture: \(path.path)")
            }
        }
        #expect(row.text == "My complete request." && row.realtimeDraftText == before)
    }

    @MainActor @Test func historyRetryRejectsMissingAudioAndDuplicateInFlightRequests() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let row = Transcription(text: "Retained draft", duration: 0, audioFileURL: url.absoluteString)
        var retries = 0
        try withWindow(HistoryAudioRetryButton(transcription: row, actionOverride: { retries += 1 })) { window in
            try click(window, logicalPoint: NSPoint(x: 14, y: 14))
            #expect(retries == 0)
        }
        try Data([0]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = HistoryAudioRetryState.shared
        #expect(state.begin(row.id))
        #expect(!state.begin(row.id))
        defer { state.finish(row.id) }
        try withWindow(HistoryAudioRetryButton(transcription: row, actionOverride: { retries += 1 })) { window in
            try click(window, logicalPoint: NSPoint(x: 14, y: 14))
            #expect(retries == 0)
        }
        state.finish(row.id)
        #expect(state.begin(row.id))
        state.finish(row.id)
        #expect(row.text == "Retained draft")
    }

    @MainActor @Test func historyRetryBlocksCooperativeQuitUntilItFinishes() {
        let state = HistoryAudioRetryState.shared
        let id = UUID()
        #expect(state.begin(id))
        defer { state.finish(id) }
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: false,
            hasHistoryRetries: !state.activeIDs.isEmpty))
        state.finish(id)
        #expect(!AppDelegate.shouldBlockTermination(hasInFlightSessions: false,
            hasHistoryRetries: !state.activeIDs.isEmpty))
        #expect(AppDelegate.shouldBlockTermination(hasInFlightSessions: true, hasHistoryRetries: false))
    }

    @MainActor @Test func historyTucksSearchWithCardsAndReturnsAtTheSameScrollPosition() throws {
        let suite = "HistorySlideTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = (1...18).map { Transcription(text: "Surf report \($0). The swell is building at the point.", duration: 6) }
        let scene = HStack(spacing: 0) {
            AppSidebar(navigation: PageNavigation(initial: .history))
            HistorySearchAndCards(searchText: .constant(""), busy: false) {
                HistoryCardScrollView {
                    ForEach(rows) { row in
                        HistoryCardRow(transcription: row, isExpanded: false, isChecked: false,
                                       onToggleExpand: {}, onToggleCheck: {}, onShowInfo: {})
                            .historyCardSurface()
                    }
                }
            }
        }
        .frame(width: 950, height: 730)
        .background(SurfScene(selection: .history))
        .environment(\.colorScheme, .dark)
        .defaultAppStorage(defaults)
        let win = NSWindow(contentRect: NSRect(x: -4000, y: -3000, width: 950, height: 730),
                           styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: scene)
        win.isReleasedWhenClosed = false
        win.contentView = host
        win.orderFrontRegardless()
        defer { win.orderOut(nil); win.close() }
        settle(host)
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let match = view as? T, (match as? NSTextField)?.isEditable != false { return match }
            for child in view.subviews {
                if let match = find(type, in: child) { return match }
            }
            return nil
        }
        let observer = try #require(find(HistoryWindowActivity.Observer.self, in: host))
        let area = try #require(host.trackingAreas.first { ($0.owner as? NSView) === observer })
        #expect(area.options.contains(.activeAlways) && area.options.contains(.inVisibleRect))
        #expect(observer.hitTest(.zero) == nil)
        let scroll = try #require(find(NSScrollView.self, in: host))
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: 250))
        scroll.reflectScrolledClipView(clip)
        settle(host)
        let start = clip.bounds.origin.y
        #expect(start > 0)
        try saveHistoryLayoutSnapshot(host, suffix: "visible")
        let original = scroll.convert(scroll.bounds, to: host)
        let search = try #require(find(NSTextField.self, in: host))
        let searchStart = search.convert(search.bounds, to: host)
        #expect(search.isEditable && searchStart.width > 100)
        let timer = try #require(observer.timer)
        #expect(timer.isValid && timer.fireDate.timeIntervalSinceNow <= Double(HistoryIdleSlide.idleSeconds))
        timer.fire()
        settle(host)
        try saveHistoryLayoutSnapshot(host, suffix: "sliding")
        RunLoop.current.run(until: Date().addingTimeInterval(0.75))
        settle(host)
        try saveHistoryLayoutSnapshot(host, suffix: "aside")
        let aside = scroll.convert(scroll.bounds, to: host)
        #expect(abs(aside.minX - original.minX - HistoryIdleSlide.distance(for: original.width)) < 1)
        let searchAside = search.convert(search.bounds, to: host)
        #expect(abs((searchAside.minX - searchStart.minX) - (aside.minX - original.minX)) < 1)
        #expect(clip.bounds.origin.y == start)
        let entry = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: NSPoint(x: 15, y: 50),
            modifierFlags: [], timestamp: 0, windowNumber: win.windowNumber, context: nil,
            eventNumber: 1, trackingNumber: 0, userData: nil))
        observer.mouseEntered(with: entry)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        settle(host)
        #expect(observer.timer == nil)
        #expect(abs(scroll.convert(scroll.bounds, to: host).minX - original.minX) < 1)
        #expect(clip.bounds.origin.y == start)
        #expect(abs(search.convert(search.bounds, to: host).minX - searchStart.minX) < 1)
        try saveHistoryLayoutSnapshot(host, suffix: "returned")
        observer.mouseExited(with: entry)
        let pending = try #require(observer.timer)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: win)
        #expect(!pending.isValid && observer.timer?.isValid == true)
        defaults.set(false, forKey: HistoryIdleSlide.preference)
        settle(host)
        #expect(observer.timer == nil)
        #expect(!host.trackingAreas.contains(area))
    }

    @MainActor @Test func historySlideReservesOneEdgeAndExcludesBusyLists() throws {
        for width in [CGFloat(380), 730, 1400] {
            #expect(width - HistoryIdleSlide.distance(for: width) - HistoryCardLayout.horizontalInset
                == HistoryIdleSlide.visibleEdge)
        }
        #expect(HistoryIdleSlide.distance(for: 5) == 0)
        try withWindow(HistorySearchAndCards(searchText: .constant("waves"), busy: false) {
            Text("Filtered")
        }) { window in
            let host = try #require(window.contentView)
            #expect(!host.trackingAreas.contains { $0.owner is HistoryWindowActivity.Observer })
        }
        try withWindow(Text("Active selection").modifier(HistoryIdleSlide(busy: true))) { window in
            let host = try #require(window.contentView)
            #expect(!host.trackingAreas.contains { $0.owner is HistoryWindowActivity.Observer })
        }
    }

    @MainActor @Test func historyCardScrollingBuildsOnlyNearbyCompleteMessages() throws {
        let payload = String(repeating: "Complete selected context and all of its words. ", count: 120)
        let records = (0..<20).map { index in
            Transcription(text: "<typed_text>Authored row \(index)</typed_text>"
                + "<app_selection><text>\(payload)</text></app_selection>", duration: 0)
        }
        let visits = HistoryLayoutVisits()
        var scrollToLast: (() -> Void)?
        let lastID = try #require(records.last?.id)
        let content = ScrollViewReader { proxy in
            HistoryCardScrollView {
                ForEach(records) { record in
                    HistoryLayoutProbeRow(record: record, visits: visits)
                        .id(record.id)
                }
            }
            .onAppear { scrollToLast = { proxy.scrollTo(lastID, anchor: .bottom) } }
        }
        .background(AppTheme.Surface.window)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 760, height: 600),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: content)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.close() }
        settle(host)
        let initialCount = visits.ids.count
        print("History lazy layout: \(initialCount) of \(records.count) complete cards built initially")
        #expect(initialCount > 0 && initialCount < records.count / 2)
        #expect(!visits.ids.contains(lastID))
        try saveHistoryLayoutSnapshot(host, suffix: "top")

        // Offscreen rows are deferred, not dropped or replaced with a truncated
        // display/copy payload. Scrolling must build the real last full card.
        let scroll = try #require(scrollToLast)
        scroll()
        settle(host)
        #expect(visits.ids.contains(lastID))
        try saveHistoryLayoutSnapshot(host, suffix: "bottom")
        for record in records {
            let message = HistoryContextPresentation.message(for: record)
            #expect(message.displayText == record.text)
            #expect(message.text.contains(payload))
        }
    }

    @MainActor private func saveHistoryLayoutSnapshot(_ host: NSView, suffix: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["VIPP_TEST_HISTORY_LAZY_SNAPSHOTS"],
              let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let url = URL(fileURLWithPath: directory)
            .appendingPathComponent("history483-\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    @MainActor @Test func exitDraftAndRecoveredCodexCopyStayAtTheTopAndPreserveCompleteXML() throws {
        let xml = "<speech start_at=\"123\" end_at=\"456\">\n"
            + String(repeating: "Every retained word and attribute. ", count: 1000)
            + "\n</speech>\n<local_screenshot path=\"/private/test.png\"/>"
        let pasteboard = NSPasteboard.general
        let savedItems = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        defer {
            pasteboard.clearContents()
            pasteboard.writeObjects(savedItems.map { values in
                let item = NSPasteboardItem()
                values.forEach { item.setData($0.1, forType: $0.0) }
                return item
            })
        }
        try withWindow(HistoryDraftHeader(title: "Live draft at exit", text: xml,
                                          copyIdentifier: "test-draft-copy")) { window in
            try click(window, logicalPoint: NSPoint(x: 750, y: 14))
            expectClipboard(String(repeating: "Every retained word and attribute. ", count: 1000))
            try click(window, logicalPoint: NSPoint(x: 870, y: 14))
            expectClipboard(HistoryContextPresentation.copyText(xml, format: .formatted))
        }
        pasteboard.clearContents()
        try withWindow(HistoryRecoveredCodexView(text: xml)) { window in
            try click(window, logicalPoint: NSPoint(x: 750, y: 14))
            expectClipboard(String(repeating: "Every retained word and attribute. ", count: 1000))
            try click(window, logicalPoint: NSPoint(x: 870, y: 14))
            expectClipboard(HistoryContextPresentation.copyText(xml, format: .formatted))
        }
    }

    @MainActor private func withWindow<Content: View>(_ content: Content,
        action: (NSWindow) throws -> Void) rethrows {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100),
            size: MainWindowLayout.minimumSize), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: content
            .frame(width: MainWindowLayout.logicalWidth, height: MainWindowLayout.logicalMinimumHeight,
                   alignment: .topLeading)
            .modifier(MainWindowZoom()))
        window.contentView = host
        window.orderFrontRegardless()
        window.makeKey()
        defer { window.orderOut(nil); window.close() }
        settle(host)
        try action(window)
    }

    // A failed UI click must not include the worker's unrelated clipboard in logs.
    // Preserve the exact payload assertion without interpolating its value. — GPT-6.1 Sol
    @MainActor private func expectClipboard(_ expected: String) {
        let matches = NSPasteboard.general.string(forType: .string) == expected
        #expect(matches, "Clipboard did not contain the synthetic expected payload")
    }

    @MainActor @Test func settingsAndAudioKeepTheFormClearOfTheSidebar() throws {
        guard let directory = ProcessInfo.processInfo.environment["VIPP_TEST_HISTORY_LAZY_SNAPSHOTS"] else { return }
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (page, scheme, name) in [(ViewType.settings, ColorScheme.dark, "settings"),
                                     (.settings, .light, "settings-light"),
                                     (.audio, .dark, "audio")] {
            let view = SurfPages(navigation: PageNavigation(initial: page), showingSurf: .constant(false),
                detailContent: AppSettingsForm(title: page.title) {
                    Section {
                        Toggle("Speak only when docked", isOn: .constant(true))
                        Toggle("Quiet hours", isOn: .constant(false))
                    }
                    Section("Surf background") {
                        Toggle("Follow my sleep schedule", isOn: .constant(true))
                    }
                }
            ).environment(\.colorScheme, scheme)
            try withWindow(view) { window in
                let host = try #require(window.contentView)
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let data = try #require(bitmap.representation(using: .png, properties: [:]))
                try data.write(to: folder.appendingPathComponent("inset-\(name).png"))
            }
        }
    }

    @MainActor @Test func settingsAndAudioScrollBelowTheirTitle() throws {
        let view = AppSettingsForm(title: ViewType.settings.title) {
            ForEach(0..<50) { number in
                Text("Sample row \(number)")
            }
        }
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 730, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        settle(host)
        func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for child in view.subviews {
                if let scroll = scrollView(in: child) { return scroll }
            }
            return nil
        }
        let list = try #require(scrollView(in: host))
        let clip = list.contentView
        let start = clip.bounds.origin.y
        clip.scroll(to: NSPoint(x: 0, y: start + 300))
        list.reflectScrolledClipView(clip)
        settle(host)
        #expect(clip.bounds.origin.y > start)
        let rows = clip.convert(clip.bounds, to: host)
        let listBounds = list.convert(list.bounds, to: host)
        #expect(listBounds.minX >= 20)
        #expect(listBounds.maxX <= host.bounds.maxX + 1)
        #expect(listBounds.width >= 690)
        let headerHeight = host.isFlipped ? rows.minY : host.bounds.maxY - rows.maxY
        #expect(headerHeight >= 70)
    }

    @MainActor private func settle(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        host.layoutSubtreeIfNeeded()
    }

    @MainActor private func click(_ window: NSWindow, logicalPoint: NSPoint) throws {
        let scale = MainWindowLayout.defaultZoom
        let point = NSPoint(x: logicalPoint.x * scale,
                            y: MainWindowLayout.minimumSize.height - logicalPoint.y * scale)
        try click(window, windowPoint: point)
    }

    @MainActor private func click(_ window: NSWindow, windowPoint point: NSPoint, count: Int = 1) throws {
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: count, pressure: type == .leftMouseDown ? 1 : 0))
        }
        // Dispatch one balanced click through AppKit's queue. Sending mouse-up
        // again after a control's tracking loop consumed the queued release left
        // SwiftUI gesture recognizers stuck on macOS 27.2 in the full suite.
        // Keep real pointer delivery and every copy/content assertion intact.
        NSApp.postEvent(try event(.leftMouseDown), atStart: false)
        NSApp.postEvent(try event(.leftMouseUp), atStart: false)
        let deadline = Date().addingTimeInterval(0.1)
        while let queued = NSApp.nextEvent(matching: .any, until: deadline,
                                           inMode: .default, dequeue: true) {
            NSApp.sendEvent(queued)
        }
    }
}

@MainActor private final class HistoryLayoutVisits {
    var ids = Set<UUID>()
}

private struct HistoryLayoutProbeRow: View {
    let record: Transcription
    let visits: HistoryLayoutVisits

    var body: some View {
        let _ = visits.ids.insert(record.id)
        HistoryCardRow(transcription: record, isExpanded: false, isChecked: false,
            onToggleExpand: {}, onToggleCheck: {}, onShowInfo: {})
            .historyCardSurface()
    }
}
