import AppKit
import Combine
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized) struct RecorderTranscriptionModelTests {
    @MainActor @Test func importedEmailCannotRestoreAmbientContext() throws {
        let email = try #require(StarterModeCatalog.templates.first { $0.kind == .email })
        let original = StarterModeFactory.makeConfig(from: email, provider: .openAI,
            modelName: nil, installedApps: [])
        #expect(original.isAIEnhancementEnabled && original.selectedPrompt == PromptTemplates.emailPromptId.uuidString)
        let encoder = JSONEncoder()
        var legacy = try #require(JSONSerialization.jsonObject(with: encoder.encode(original)) as? [String: Any])
        let retired = ["useClipboardContext", "useSelectedTextContext", "useScreenCapture"]
        for flag in retired {
            #expect(legacy[flag] == nil)
            legacy[flag] = true
        }
        let restored = try JSONDecoder().decode(ModeConfig.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(restored.isAIEnhancementEnabled && restored.selectedPrompt == original.selectedPrompt)
        #expect(restored.id == original.id)
        let saved = try #require(JSONSerialization.jsonObject(with: encoder.encode(restored)) as? [String: Any])
        for flag in retired { #expect(saved[flag] == nil) }
    }

    private let first = CloudModel(name: "fixture-old", displayName: "Original speech model", description: "Offline fixture",
        provider: .custom, speed: 1, accuracy: 1, isMultilingual: true, supportsStreaming: true,
        supportedLanguages: ["en": "English", "fr": "French"])
    private let next = CloudModel(name: "fixture-next", displayName: "Next speech model", description: "Offline fixture",
        provider: .custom, speed: 1, accuracy: 1, isMultilingual: false, supportedLanguages: ["en": "English"])

    @MainActor private final class StalledSpeech: TranscriptionSession {
        var audio: URL?
        var waiting: CheckedContinuation<String, Error>?
        var cancelled = false
        func prepare(configuration: TranscriptionRuntimeConfiguration) async throws -> ((Data) -> Void)? { nil }
        func transcribe(audioURL: URL) async throws -> String {
            audio = audioURL
            return try await withCheckedThrowingContinuation { waiting = $0 }
        }
        // Model a provider that ignores cancellation and replies much later.
        func cancel() { cancelled = true }
    }

    private func speech(_ model: any TranscriptionModel) -> TranscriptionRuntimeConfiguration {
        .init(mode: nil, model: model, language: "en", isRealtimeEnabled: false,
              requestContext: .init(language: "en", prompt: nil))
    }

    @MainActor @Test func retranscribeDoesNotWaitForTheRetiredServerOrAcceptItsLateResult() async throws {
        let url = URL(fileURLWithPath: "/fixture-original.wav")
        let old = StalledSpeech()
        var calls: [String] = []
        let attempts = RecordingTranscriptionAttempts(audioURL: url, configuration: speech(first),
            original: old, isCurrent: { true }, didChange: {}, fileRequest: { audio, choice in
                #expect(audio == url)
                calls.append(choice.model.name)
                return "replacement"
            })
        let pipeline = Task { @MainActor in try await attempts.result() }
        for _ in 0..<100 where old.waiting == nil { await Task.yield() }
        defer { old.waiting?.resume(returning: "retired"); old.waiting = nil; attempts.cancel() }
        let late = try #require(old.waiting)
        #expect(old.audio == url)
        #expect(!attempts.replace(with: speech(first), expectedGeneration: 0))
        #expect(attempts.replace(with: speech(next), expectedGeneration: 0))
        #expect(old.cancelled)
        #expect(!attempts.replace(with: speech(first), expectedGeneration: 0))
        for _ in 0..<100 where attempts.isOpen { await Task.yield() }
        #expect(!attempts.isOpen)
        late.resume(returning: "stale words")
        old.waiting = nil
        let value = try await pipeline.value
        #expect(value == "replacement")
        #expect(calls == [next.name])
        #expect(attempts.configuration.model.name == next.name)
        #expect(!attempts.replace(with: speech(first), expectedGeneration: 1))
    }

    @MainActor @Test func queuedRetranscriptionUsesOneFileRequestAndRejectsStaleCards() async throws {
        var current = false
        let old = StalledSpeech()
        var calls = 0
        let attempts = RecordingTranscriptionAttempts(audioURL: URL(fileURLWithPath: "/queued.wav"),
            configuration: speech(first), original: old, isCurrent: { current }, didChange: {},
            fileRequest: { _, choice in calls += 1; return choice.model.name })
        #expect(!attempts.replace(with: speech(next), expectedGeneration: 0))
        current = true
        #expect(attempts.replace(with: speech(next), expectedGeneration: 0))
        #expect(old.cancelled && calls == 0)
        let value = try await attempts.result()
        #expect(value == next.name && calls == 1)
        #expect(old.audio == nil)
        await #expect(throws: CancellationError.self) { try await attempts.result() }
    }

    @MainActor @Test func cancelDuringReplacementDiscardsEvenAnUncooperativeReply() async throws {
        let stalled = StalledSpeech()
        let attempts = RecordingTranscriptionAttempts(audioURL: URL(fileURLWithPath: "/pending.wav"),
            configuration: speech(first), original: nil, isCurrent: { true }, didChange: {},
            fileRequest: { url, _ in try await stalled.transcribe(audioURL: url) })
        #expect(attempts.replace(with: speech(next), expectedGeneration: 0))
        let pipeline = Task { @MainActor in try await attempts.result() }
        for _ in 0..<100 where stalled.waiting == nil { await Task.yield() }
        attempts.cancel()
        #expect(!attempts.isOpen)
        try #require(stalled.waiting).resume(returning: "retired")
        stalled.waiting = nil
        await #expect(throws: CancellationError.self) { try await pipeline.value }
        #expect(!attempts.replace(with: speech(first), expectedGeneration: 1))
    }

    @MainActor @Test func cancelledRetranscriptionNeverStartsOrReopens() async {
        let attempts = RecordingTranscriptionAttempts(audioURL: URL(fileURLWithPath: "/cancelled.wav"),
            configuration: speech(first), original: nil, isCurrent: { true }, didChange: {},
            fileRequest: { _, _ in Issue.record("cancelled card submitted audio"); return "" })
        attempts.cancel()
        #expect(!attempts.replace(with: speech(next), expectedGeneration: 0))
        await #expect(throws: CancellationError.self) { try await attempts.result() }
    }

    @MainActor @Test func retryUsesGlobalChoiceAndKeepsOriginalRecordingContext() async throws {
        try await fixture { modes, models in
            let captured = ModeConfig(name: "Recorded", isAIEnhancementEnabled: false,
                                      selectedTranscriptionModelName: first.name)
            modes.activeConfiguration = ModeConfig(name: "Other", isAIEnhancementEnabled: false)
            #expect(models.selectTranscriptionModel(named: next.name))
            @MainActor func retry(_ mode: ModeConfig?) -> TranscriptionRuntimeConfiguration? {
                ModeRuntimeResolver.retranscriptionConfiguration(
                    selectedName: next.name, recordingMode: mode, modelManager: models)
            }
            let replacement = try #require(retry(captured))
            #expect(replacement.model.name == next.name)
            #expect(replacement.mode?.id == captured.id)
            #expect(retry(nil)?.mode == nil)
            #expect(models.selectTranscriptionModel(named: first.name))
            #expect(retry(captured) == nil)
            #expect(models.selectTranscriptionModel(named: next.name))
            models.allAvailableModels = [first]
            #expect(retry(captured) == nil)
        }
    }

    @MainActor private func fixture(_ body: @MainActor (ModeManager, TranscriptionModelManager) async throws -> Void) async rethrows {
        let modes = ModeManager.shared
        let savedModes = modes.configurations, savedActive = modes.activeConfiguration
        let keys = ["modeConfigurationsV2", "activeConfigurationId", "CurrentTranscriptionModel", "SelectedLanguage"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let whisper = WhisperModelManager(modelsDirectory: directory)
        let fluid = FluidAudioModelManager()
        let models = TranscriptionModelManager(whisperModelManager: whisper, fluidAudioModelManager: fluid)
        models.allAvailableModels = [first, next]
        models.currentTranscriptionModel = first
        modes.configurations = []; modes.activeConfiguration = nil
        defer {
            modes.configurations = savedModes; modes.activeConfiguration = savedActive
            for (key, value) in zip(keys, saved) {
                if let value { UserDefaults.standard.set(value, forKey: key) }
                else { UserDefaults.standard.removeObject(forKey: key) }
            }
            try? FileManager.default.removeItem(at: directory)
        }
        try await body(modes, models)
    }

    @MainActor @Test func globalChoiceAcrossAppsLeavesModesAndRecordingFrozen() async throws {
        try await fixture { modes, models in
            let app = ModeConfig(name: "App", isAIEnhancementEnabled: true,
                selectedTranscriptionModelName: next.name, selectedLanguage: "fr",
                isTextFormattingEnabled: true, autoSendKey: .commandEnter)
            let other = ModeConfig(name: "Default", isAIEnhancementEnabled: false,
                                   selectedTranscriptionModelName: first.name, isDefault: true)
            let disabled = ModeConfig(name: "Disabled", isAIEnhancementEnabled: false,
                                      selectedTranscriptionModelName: first.name, isEnabled: false)
            @MainActor func resolve(_ mode: ModeConfig?, frozen: (any TranscriptionModel)? = nil)
                -> TranscriptionRuntimeConfiguration? {
                ModeRuntimeResolver.transcriptionConfiguration(mode: mode,
                    transcriptionModelManager: models, recordingModel: frozen)
            }
            #expect(resolve(nil)?.model.name == first.name)
            modes.configurations = [app, other, disabled]
            modes.saveConfigurations()
            let data = try #require(UserDefaults.standard.data(forKey: "modeConfigurationsV2"))
            let started = try #require(resolve(app))
            #expect(started.model.name == first.name)
            #expect(started.language == "fr")
            modes.activeConfiguration = other
            #expect(models.selectTranscriptionModel(named: next.name))
            for mode in [app, other, disabled] {
                #expect(resolve(mode)?.model.name == next.name)
            }
            #expect(resolve(nil)?.model.name == next.name)
            #expect(resolve(app)?.language == "en")
            #expect(resolve(other, frozen: started.model)?.model.name == first.name)
            #expect(started.model.name == first.name)
            #expect(started.language == "fr")
            #expect(UserDefaults.standard.data(forKey: "modeConfigurationsV2") == data)
            #expect(TranscriptionModelManager.savedModelName == next.name)
        }
    }

    @MainActor @Test func globalChoiceSurvivesModeEditAndRelaunch() async throws {
        try await fixture { modes, models in
            let app = AppConfig(bundleIdentifier: "test.browser", appName: "Browser")
            let browser = ModeConfig(name: "Browser", appConfigs: [app], isAIEnhancementEnabled: false,
                                     selectedTranscriptionModelName: first.name, selectedLanguage: "fr")
            modes.configurations = [browser]
            var editor = ModeConfigDraft(mode: .edit(browser), modeManager: modes)
            editor.name = "My browser"
            #expect(models.selectTranscriptionModel(named: next.name))
            modes.updateConfiguration(editor.makeConfig(mode: .edit(browser)))
            let data = try #require(UserDefaults.standard.data(forKey: "modeConfigurationsV2"))
            modes.configurations = try JSONDecoder().decode([ModeConfig].self, from: data)
            let restored = try #require(modes.getConfigurationForApp(app.bundleIdentifier))
            #expect(restored.name == "My browser")
            #expect(restored.selectedLanguage == "fr")
            models.currentTranscriptionModel = nil
            models.loadCurrentTranscriptionModel()
            let runtime = ModeRuntimeResolver.transcriptionConfiguration(mode: restored, transcriptionModelManager: models)
            #expect(runtime?.model.name == next.name)
            #expect(!models.selectTranscriptionModel(named: "gone"))
            #expect(TranscriptionModelManager.savedModelName == next.name)
            #expect(models.selectTranscriptionModel(named: first.name))
            #expect(TranscriptionModelManager.savedModelName == first.name)
        }
    }

    // Speech must not go to a provider just because its key exists. The fixture models use
    // the custom provider, which counts as leaving this Mac. — Claude Opus 5.6
    @MainActor @Test func missingChoiceFallsBackOnlyToAModelOnThisMac() async throws {
        try await fixture { modes, models in
            let apple = try #require(TranscriptionModelRegistry.models.first { $0.provider == .nativeApple })
            #expect(models.modelForNextRecording(in: [first, next, apple])?.name == first.name)
            models.currentTranscriptionModel = nil
            #expect(!models.isCurrentModelUsable)
            #expect(models.modelForNextRecording(in: [first, next]) == nil)
            #expect(models.modelForNextRecording(in: [first, apple, next])?.name == apple.name)
            let mode = ModeConfig(name: "Any", isAIEnhancementEnabled: false)
            #expect(ModeRuntimeResolver.transcriptionConfiguration(
                mode: mode, transcriptionModelManager: models) == nil)
            // An unavailable choice stays saved. The stand-in never replaces it.
            models.currentTranscriptionModel = next
            UserDefaults.standard.set(next.name, forKey: "CurrentTranscriptionModel")
            #expect(models.modelForNextRecording(in: [first, apple])?.name == apple.name)
            #expect(TranscriptionModelManager.savedModelName == next.name)
        }
    }

    @MainActor @Test func catalogRecommendedSectionRendersForNewAndReturningUsers() async throws {
        try await fixture { _, models in
            let options = RecommendedVoiceModel.all
            let live = try #require(options.first?.model)
            for scenario in ["new", "returning", "missing", "ready"] {
                switch scenario {
                case "returning": models.currentTranscriptionModel = first
                case "new": models.currentTranscriptionModel = nil
                default: models.currentTranscriptionModel = live
                }
                // 552 points is what the smallest catalog window leaves for its cards.
                for width in [552, 700] {
                    let view = RecommendedModelsSection(onManageKey: { _ in }, onShowLocal: {},
                                                        hasKey: { _ in scenario == "ready" })
                        .environmentObject(models)
                        .frame(width: CGFloat(width))
                    try render(AnyView(view), name: "recommended-\(scenario)-\(width)")
                }
            }
        }
    }

    // The fixture has none of the real cloud models, so this never looks in Keychain.
    @MainActor @Test func voiceModelStepFitsTheSmallestSetupWindow() async throws {
        try await fixture { _, models in
            let suite = "voice-step-" + UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let coordinator = OnboardingCoordinator(defaults: defaults)
            for current in [nil, first.name] as [String?] {
                let options = coordinator.voiceModelOptions(currentModelName: current)
                for selected in options {
                    let screen = OnboardingModelScreen(
                        contentMaxWidth: 560, options: options, selectedName: selected,
                        offlineModel: coordinator.offlineModel, isDownloading: false, downloadStatus: nil,
                        onSelect: { _ in }, onDownload: { _ in }, onBack: {}, onContinue: {})
                        .environmentObject(models)
                        .frame(width: 820)
                    #expect(NSHostingView(rootView: screen).fittingSize.height <= 680)
                    try render(AnyView(screen), name: "setup-model-\(options.count)-\(selected)")
                }
            }
        }
    }

    @MainActor @Test func onlyLegacyDefaultCanSeedAMissingGlobalOnce() throws {
        let suite = "model-migration-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let browser = ModeConfig(name: "Browser", isAIEnhancementEnabled: false,
                                 selectedTranscriptionModelName: first.name)
        let fallback = ModeConfig(name: "Default", isAIEnhancementEnabled: false,
                                  selectedTranscriptionModelName: next.name, isDefault: true)
        let key = "CurrentTranscriptionModel"
        defaults.set("user-pick", forKey: key)
        TranscriptionModelManager.migrateLegacySelection(defaults: defaults, modes: [browser, fallback])
        #expect(defaults.string(forKey: key) == "user-pick")
        defaults.removePersistentDomain(forName: suite)
        TranscriptionModelManager.migrateLegacySelection(defaults: defaults, modes: [browser, fallback])
        #expect(defaults.string(forKey: key) == next.name)
        defaults.removeObject(forKey: key)
        TranscriptionModelManager.migrateLegacySelection(defaults: defaults, modes: [browser, fallback])
        #expect(defaults.string(forKey: key) == nil)
        defaults.removePersistentDomain(forName: suite)
        TranscriptionModelManager.migrateLegacySelection(defaults: defaults, modes: [browser])
        #expect(defaults.string(forKey: key) == nil)
    }

    @MainActor @Test func companyAssetsAndBothRecorderLayoutsRenderWithThirdIcon() async throws {
        try await fixture { modes, models in
            let mode = ModeConfig(name: "Fixture", isAIEnhancementEnabled: false, selectedTranscriptionModelName: first.name)
            modes.configurations = [mode]; modes.activeConfiguration = mode
            let openAI = try #require(TranscriptionModelRegistry.models.first { $0.provider == .openAI })
            let session = RecordingSession(phase: .recording)
            session.transcriptionConfiguration = .init(mode: mode, model: openAI, language: "en",
                isRealtimeEnabled: true, requestContext: .init(language: "en", prompt: nil))
            let recorder = Recorder(), assistant = AssistantSession()
            session.showsRealtimeTranscriptHUD = true
            for state: RecordingState in [.starting, .recording, .paused, .transcribing] {
                session.liveRecordingState = state
                for notch in [false, true] {
                    let card: AnyView
                    if notch {
                        card = AnyView(NotchRecorderView(stateProvider: session, recorder: recorder,
                            assistantSession: assistant, transcriptionModelManager: models,
                            notchWidth: 180, notchHeight: 32, liveTranscriptHeight: 56,
                            onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in }).frame(width: 1100, height: 100))
                    } else {
                        card = AnyView(MiniRecorderView(stateProvider: session, liveTranscriptHeight: 56,
                            recorder: recorder, assistantSession: assistant, transcriptionModelManager: models,
                            onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                    }
                    try render(card, name: "model-icon-\(notch ? "notch" : "mini")-\(state)")
                }
            }
            for key in ["openai", "gemini", "deepgram", "elevenlabs", "groq"] {
                let descriptor = ProviderDescriptor(displayName: key, providerKey: key, aiProvider: nil, cloudProvider: nil)
                let asset = try #require(descriptor.brandAssetName)
                #expect(NSImage(named: asset) != nil)
            }
        }
    }

    @Test func preferredSpeechChoicesLeadBothPickersWithoutChangingRegistryFallbackOrder() throws {
        let registry = TranscriptionModelRegistry.models
        let original = registry.map(\.name)
        let ordered = TranscriptionModelRegistry.modelsForSelection(registry)
        let preferred = ["gpt-live-transcribe", "gemini-transcribe-live-1-smart",
            "gemini-transcribe-live-1-verbatim"]
        #expect(Array(ordered.prefix(preferred.count).map(\.name)) == preferred)
        #expect(ordered.dropFirst(preferred.count).map(\.name) == registry.filter {
            $0.provider != .gemini && !preferred.contains($0.name)
        }.map(\.name))
        let live = try #require(ordered.first)
        #expect(live.selectionLabel == "GPT Live Transcribe (no version listed)")
        #expect(live.displayName == "GPT Live Transcribe")
        #expect(ordered.first { $0.provider == .nativeApple }?.selectionLabel == "Apple Speech")
        let retired = ["gemini-2.5-pro", "gemini-2.5-flash", "gemini-transcribe-1-smart", "gemini-transcribe-1-verbatim",
                       "gemini-3.1-pro-preview", "gemini-3-flash-preview"]
        for name in retired {
            let saved = try #require(registry.first { $0.name == name })
            #expect(!saved.supportsStreaming)
            let legacy = TranscriptionModelRegistry.modelsForSelection(registry, currentName: name)
            #expect(legacy.filter { retired.contains($0.name) }.map(\.name) == [name])
        }
        #expect(TranscriptionModelRegistry.models.map(\.name) == original)
        #expect(TranscriptionModelRegistry.modelsForSelection([]).isEmpty)
    }

    @MainActor @Test func globalSelectionKeepsDedicatedGeminiEnglishHint() async throws {
        try await fixture { _, models in
            let mode = ModeConfig(name: "English", isAIEnhancementEnabled: false, selectedLanguage: "en")
            let gemini = try #require(GeminiProvider().models.first { $0.name == GeminiTranscribeConfiguration.smartLiveChoice })
            let dedicated = ModeRuntimeResolver.transcriptionConfiguration(
                mode: mode, transcriptionModelManager: models, recordingModel: gemini)
            #expect(dedicated?.language == "en-GB")
            #expect(dedicated?.isRealtimeEnabled == true)
            let old = try #require(GeminiProvider.supportedModels.first { $0.name == "gemini-2.5-flash" })
            let generic = ModeRuntimeResolver.transcriptionConfiguration(
                mode: mode, transcriptionModelManager: models, recordingModel: old)
            #expect(generic?.language == "auto")
            #expect(generic?.isRealtimeEnabled == false)
        }
    }

    @MainActor @Test(arguments: [false, true]) func clickOpensTheAvailableModelMenuBeforeSettingsHasBeenOpened(preferredSpeech: Bool) async throws {
        try await fixture { modes, models in
            let catalog = (OpenAIProvider().models + GeminiProvider().models).map { model in
                CloudModel(name: model.name, displayName: model.selectionLabel, description: "Offline fixture",
                    provider: .custom, speed: 1, accuracy: 1, isMultilingual: true,
                    supportsStreaming: model.supportsStreaming, supportedLanguages: model.supportedLanguages)
            }
            let gpt = try #require(catalog.first)
            let next = preferredSpeech ? gpt : self.next
            if preferredSpeech {
                // Real labels, no key or audio. Shuffling also exercises grouping.
                models.allAvailableModels = [first] + Array(catalog.reversed())
            }
            let mode = ModeConfig(name: "Fixture", isAIEnhancementEnabled: false, selectedTranscriptionModelName: first.name)
            modes.configurations = [mode]; modes.activeConfiguration = mode
            let before = Set(NSApp.windows.map(ObjectIdentifier.init))
            let panel = NSPanel(contentRect: NSRect(x: 300, y: 300, width: 40, height: 40),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let pending = RecordingTranscriptionAttempts(audioURL: URL(fileURLWithPath: "/panel.wav"),
                configuration: speech(first), original: nil, isCurrent: { true }, didChange: {},
                fileRequest: { _, _ in Issue.record("model selection submitted audio"); return "" })
            panel.contentView = NSHostingView(rootView: RecorderTranscriptionModelButton(modelManager: models,
                recordingModel: first, buttonSize: 22, attempts: preferredSpeech ? pending : nil)
                .frame(width: 40, height: 40))
            panel.orderFrontRegardless()
            defer {
                NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) }.forEach { $0.orderOut(nil) }
                panel.close()
            }
            panel.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            // A visible window can still be animating in. Only click the chooser
            // after AppKit finishes presenting it, including on a cold first open.
            var shown: NSWindow?
            let observer = NotificationCenter.default.publisher(for: NSPopover.didShowNotification).sink { note in
                guard let window = (note.object as? NSPopover)?.contentViewController?.view.window,
                      window !== panel, !before.contains(ObjectIdentifier(window)) else { return }
                shown = window
            }
            defer { observer.cancel() }
            @MainActor func click(_ window: NSWindow, _ point: NSPoint, number: Int) throws {
                // As in the recorder controls fixture, give AppKit one press
                // and a distinct release, including inside a tracking loop.
                let time = ProcessInfo.processInfo.systemUptime
                let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                    modifierFlags: [], timestamp: time, windowNumber: window.windowNumber,
                    context: nil, eventNumber: number * 2, clickCount: 1, pressure: 1))
                let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: point,
                    modifierFlags: [], timestamp: time + 0.05, windowNumber: window.windowNumber,
                    context: nil, eventNumber: number * 2 + 1, clickCount: 1, pressure: 0))
                NSApp.postEvent(up, atStart: false)
                NSApp.sendEvent(down)
            }
            try click(panel, NSPoint(x: 20, y: 20), number: 1)
            try await waitForCompletion { shown?.isVisible == true }
            let popup = try #require(shown)
            let content = try #require(popup.contentView)
            content.layoutSubtreeIfNeeded()
            let bitmap = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(preferredSpeech
                ? "model-picker-preferred.png" : "model-picker-open.png")
            try png.write(to: path, options: .atomic)
            print("MODEL_PICKER_FIXTURE=\(path.path)")
            #expect(modes.getConfiguration(with: mode.id) == mode)
            // GPT leads the grouped catalog. The two custom rows keep their
            // original order, so the new choice is second in that fixture.
            // These events go only to this disposable window, never the OS cursor.
            #expect(content.bounds.width >= 300 && content.bounds.height >= 190)
            let other = ModeConfig(name: "Later focus", isAIEnhancementEnabled: false)
            modes.configurations.append(other); modes.activeConfiguration = other
            // Measure from the visible list, independent of the header and popover arrow.
            @MainActor func modelList(in view: NSView) -> NSScrollView? {
                if let list = view as? NSScrollView { return list }
                for child in view.subviews {
                    if let list = modelList(in: child) { return list }
                }
                return nil
            }
            // Let the popover finish its initial layout, including the clip view.
            await Task.yield()
            popup.displayIfNeeded()
            let list = try #require(modelList(in: content))
            let viewport = list.contentView.convert(list.contentView.bounds, to: nil)
            let rowHeight = viewport.height / CGFloat(min(8, models.usableModels.count))
            let row = NSPoint(x: viewport.midX, y: viewport.maxY - rowHeight * (preferredSpeech ? 0.5 : 1.5))
            try #require(viewport.contains(row))
            let parent = try #require(list.superview)
            let listHit = try #require(list.hitTest(parent.convert(row, from: nil)))
            try #require(listHit === list || listHit.isDescendant(of: list))
            try click(popup, row, number: 2)
            var selectionError: Error?
            do {
                try await waitForCompletion {
                    models.currentTranscriptionModel?.name == next.name &&
                        TranscriptionModelManager.savedModelName == next.name
                }
            } catch {
                // Keep both screenshots on a failed run as well.
                selectionError = error
            }
            #expect(popup.isVisible)
            // The chooser stays open to explain that this recording is unchanged.
            content.layoutSubtreeIfNeeded()
            let savedBitmap = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: savedBitmap)
            let savedPNG = try #require(savedBitmap.representation(using: .png, properties: [:]))
            let savedPath = FileManager.default.temporaryDirectory.appendingPathComponent(preferredSpeech
                ? "model-picker-timing-preferred.png" : "model-picker-timing.png")
            try savedPNG.write(to: savedPath, options: .atomic)
            #expect(pending.revision == 0)
            if let output = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] {
                let folder = URL(fileURLWithPath: output, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try png.write(to: folder.appendingPathComponent(path.lastPathComponent), options: .atomic)
                try savedPNG.write(to: folder.appendingPathComponent(preferredSpeech
                    ? "retranscribe.png" : savedPath.lastPathComponent), options: .atomic)
            }
            if let selectionError { throw selectionError }
            if preferredSpeech {
                // Click the footer on the same popup. The queued card has no
                // running pipeline, so this must only replace its pending choice.
                let point = content.convert(NSPoint(x: 120,
                    y: content.isFlipped ? content.bounds.height - 34 : 34), to: nil)
                try click(popup, point, number: 3)
                try await waitForCompletion { pending.revision == 1 }
                #expect(pending.revision == 1)
                #expect(pending.configuration.model.name == next.name)
            }
            print("MODEL_PICKER_TIMING_FIXTURE=\(savedPath.path)")
            #expect(modes.getConfiguration(with: other.id) == other && modes.activeConfiguration == other)
            #expect(modes.getConfiguration(with: mode.id)?.selectedTranscriptionModelName == first.name)
            #expect(models.currentTranscriptionModel?.name == next.name)
            #expect(TranscriptionModelManager.savedModelName == next.name)
        }
    }

    @MainActor private func render(_ view: AnyView, name: String) throws {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        let size = host.fittingSize
        #expect(size.width > 0 && size.height > 0)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let directory = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"]
            .map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent(name + ".png")
        try png.write(to: path, options: .atomic)
        print("MODEL_ICON_FIXTURE=\(path.path)")
    }
}
