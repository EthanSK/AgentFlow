import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized) struct RecorderTranscriptionModelTests {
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

    @MainActor @Test func retriedChoiceStaysWithTheOpenedModeAndNeverSubstitutesAnUnavailableModel() async throws {
        try await fixture { modes, models in
            let captured = ModeConfig(name: "First", isAIEnhancementEnabled: false,
                                      selectedTranscriptionModelName: next.name)
            let other = ModeConfig(name: "Other", isAIEnhancementEnabled: false,
                                   selectedTranscriptionModelName: first.name)
            modes.configurations = [captured, other]
            modes.activeConfiguration = other
            @MainActor func resolve() -> String? {
                ModeRuntimeResolver.retranscriptionConfiguration(
                    selectedName: next.name, modeID: captured.id, modelManager: models)?.model.name
            }
            #expect(resolve() == next.name)
            models.allAvailableModels = [first]
            #expect(resolve() == nil)
            models.allAvailableModels = [first, next]
            modes.configurations = [other]
            #expect(resolve() == nil)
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

    @MainActor @Test func choiceChangesOnlyCapturedModeSpeechSettingsAndKeepsRecordingFrozen() async throws {
        try await fixture { modes, models in
            let original = ModeConfig(name: "Captured Mode", triggerWords: ["special"], isAIEnhancementEnabled: true,
                selectedPrompt: UUID().uuidString, selectedTranscriptionModelName: first.name,
                isRealtimeTranscriptionEnabled: true, selectedLanguage: "fr", useClipboardContext: true,
                useSelectedTextContext: false, useScreenCapture: true, isTextFormattingEnabled: true,
                selectedAIProvider: "OpenAI", selectedAIModel: "kept", autoSendKey: .commandEnter,
                isStyledContextEnabled: true)
            let other = ModeConfig(name: "Later focus", isAIEnhancementEnabled: false)
            modes.configurations = [original, other]
            modes.activeConfiguration = original
            #expect(modes.selectTranscriptionModel(named: first.name, forModeID: original.id, modelManager: models))
            #expect(modes.getConfiguration(with: original.id) == original)
            modes.activeConfiguration = other
            let session = RecordingSession(phase: .recording)
            session.transcriptionConfiguration = .init(mode: original, model: first, language: "fr",
                isRealtimeEnabled: true, requestContext: .init(language: "fr", prompt: "frozen guidance"))
            let provider: any RecorderStateProvider = session
            let applied = modes.selectTranscriptionModel(named: next.name, forModeID: original.id, modelManager: models)
            #expect(applied)
            var expected = original
            expected.selectedTranscriptionModelName = next.name
            expected.isRealtimeTranscriptionEnabled = false
            expected.selectedLanguage = "en"
            #expect(modes.getConfiguration(with: original.id) == expected)
            #expect(modes.getConfiguration(with: other.id) == other && modes.activeConfiguration == other)
            #expect(models.currentTranscriptionModel?.name == first.name)
            #expect(provider.recorderTranscriptionModel?.name == first.name)
            #expect(session.transcriptionConfiguration?.language == "fr")
            #expect(session.transcriptionConfiguration?.requestContext.prompt == "frozen guidance")
            let saved = try #require(UserDefaults.standard.data(forKey: "modeConfigurationsV2"))
            // ModeConfig equality compares only IDs. Check the settings that must survive launch.
            let decoded = try JSONDecoder().decode([ModeConfig].self, from: saved)
            let restored = try #require(decoded.first)
            #expect(restored.id == expected.id)
            #expect(restored.selectedTranscriptionModelName == expected.selectedTranscriptionModelName)
            #expect(restored.isRealtimeTranscriptionEnabled == expected.isRealtimeTranscriptionEnabled)
            #expect(restored.selectedLanguage == expected.selectedLanguage)
            #expect(restored.autoSendKey == original.autoSendKey)
            #expect(restored.selectedAIModel == original.selectedAIModel)
        }
    }

    @MainActor @Test(arguments: [false, true])
    func savedRecorderChoiceSurvivesOlderSettingsAndModeReload(refreshBeforeSave: Bool) async throws {
        try await fixture { modes, models in
            let app = AppConfig(bundleIdentifier: "test.browser", appName: "Browser")
            let browser = ModeConfig(name: "Browser", appConfigs: [app], isAIEnhancementEnabled: false,
                                     selectedTranscriptionModelName: first.name, selectedLanguage: "fr")
            let other = ModeConfig(name: "Default", isAIEnhancementEnabled: false,
                                   selectedTranscriptionModelName: first.name, isDefault: true)
            modes.configurations = [browser, other]
            modes.setActiveConfiguration(browser)
            var editor = ModeConfigDraft(mode: .edit(browser), modeManager: modes)
            editor.name = "My browser"
            modes.setActiveConfiguration(other)
            #expect(modes.selectTranscriptionModel(named: next.name, forModeID: browser.id, modelManager: models))
            let picked = try #require(modes.getConfiguration(with: browser.id))
            if refreshBeforeSave {
                editor.refreshSavedTranscriptionSelection()
                #expect(editor.selectedTranscriptionModelName == next.name)
            }
            let edited = editor.makeConfig(mode: .edit(browser))
            modes.updateConfiguration(edited)

            let data = try #require(UserDefaults.standard.data(forKey: "modeConfigurationsV2"))
            modes.configurations = try JSONDecoder().decode([ModeConfig].self, from: data)
            let restored = try #require(modes.getConfigurationForApp(app.bundleIdentifier))
            #expect(restored.name == "My browser")
            #expect(restored.selectedTranscriptionModelName == next.name)
            #expect(restored.selectedLanguage == picked.selectedLanguage)
            #expect(restored.isRealtimeTranscriptionEnabled == picked.isRealtimeTranscriptionEnabled)
            #expect(modes.currentEffectiveConfiguration?.selectedTranscriptionModelName == first.name)
            #expect(models.currentTranscriptionModel?.name == first.name)
            #expect(ModeRuntimeResolver.transcriptionConfiguration(mode: restored,
                transcriptionModelManager: models)?.model.name == next.name)
        }
    }

    @MainActor @Test func laterExplicitModelEditsStillWinAndOtherModesStaySeparate() async throws {
        try await fixture { modes, models in
            let a = ModeConfig(name: "A", isAIEnhancementEnabled: false, selectedTranscriptionModelName: first.name)
            let b = ModeConfig(name: "B", isAIEnhancementEnabled: false, selectedTranscriptionModelName: first.name)
            modes.configurations = [a, b]
            var editor = ModeConfigDraft(mode: .edit(a), modeManager: modes)
            #expect(modes.selectTranscriptionModel(named: next.name, forModeID: b.id, modelManager: models))
            editor.refreshSavedTranscriptionSelection()
            #expect(editor.selectedTranscriptionModelName == first.name)
            #expect(modes.selectTranscriptionModel(named: next.name, forModeID: a.id, modelManager: models))
            editor.refreshSavedTranscriptionSelection()
            #expect(editor.selectedTranscriptionModelName == next.name)
            editor.selectTranscriptionModel(first)
            modes.updateConfiguration(editor.makeConfig(mode: .edit(a)))
            let data = try #require(UserDefaults.standard.data(forKey: "modeConfigurationsV2"))
            let restored = try JSONDecoder().decode([ModeConfig].self, from: data)
            #expect(restored.first { $0.id == a.id }?.selectedTranscriptionModelName == first.name)
            #expect(restored.first { $0.id == b.id }?.selectedTranscriptionModelName == next.name)
        }
    }

    @MainActor @Test func deletedDisabledOrUnavailableChoicesDoNotChangeDefaults() async {
        await fixture { modes, models in
            var disabled = ModeConfig(name: "Disabled", isAIEnhancementEnabled: false)
            disabled.isEnabled = false
            modes.configurations = [disabled]
            #expect(!modes.selectTranscriptionModel(named: next.name, forModeID: UUID(), modelManager: models))
            #expect(!modes.selectTranscriptionModel(named: next.name, forModeID: disabled.id, modelManager: models))
            #expect(!modes.selectTranscriptionModel(named: "removed", forModeID: nil, modelManager: models))
            #expect(models.currentTranscriptionModel?.name == first.name)
            modes.configurations = []
            #expect(modes.selectTranscriptionModel(named: next.name, forModeID: nil, modelManager: models))
            #expect(models.currentTranscriptionModel?.name == next.name)
            #expect(ModeRuntimeResolver.transcriptionConfiguration(transcriptionModelManager: models)?.model.name == next.name)
        }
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
        let preferred = ["gemini-transcribe-live-1-smart", "gpt-live-transcribe",
            "gemini-transcribe-live-1-verbatim", "gemini-transcribe-1-smart", "gemini-transcribe-1-verbatim"]
        #expect(Array(ordered.prefix(5).map(\.name)) == preferred)
        #expect(ordered.dropFirst(5).map(\.name) == original.filter { !preferred.contains($0) })
        #expect(TranscriptionModelRegistry.models.map(\.name) == original)
        #expect(TranscriptionModelRegistry.modelsForSelection([]).isEmpty)
    }

    @MainActor @Test func sharedQuickAndFullModeSelectionKeepsDedicatedGeminiEnglishHint() async throws {
        try await fixture { modes, _ in
            let mode = ModeConfig(name: "English", isAIEnhancementEnabled: false, selectedLanguage: "en")
            var draft = ModeConfigDraft(mode: .edit(mode), modeManager: modes)
            let gemini = try #require(GeminiProvider().models.first { $0.name == GeminiTranscribeConfiguration.smartLiveChoice })
            draft.selectTranscriptionModel(gemini)
            #expect(draft.selectedLanguage == "en-GB")
            #expect(draft.isRealtimeTranscriptionEnabled)
            let old = try #require(GeminiProvider().models.first { $0.name == "gemini-2.5-flash" })
            draft.selectTranscriptionModel(old)
            #expect(draft.selectedLanguage == "auto")
            #expect(!draft.isRealtimeTranscriptionEnabled)
        }
    }

    @MainActor @Test(arguments: [false, true]) func clickOpensTheAvailableModelMenuBeforeSettingsHasBeenOpened(preferredSpeech: Bool) async throws {
        try await fixture { modes, models in
            let next = preferredSpeech
                ? CloudModel(name: "gpt-live-transcribe", displayName: "GPT Live Transcribe", description: "Offline fixture",
                    provider: .custom, speed: 1, accuracy: 1, isMultilingual: true, supportsStreaming: true,
                    supportedLanguages: ["en": "English"])
                : self.next
            if preferredSpeech {
                let smart = CloudModel(name: GeminiTranscribeConfiguration.smartLiveChoice,
                    displayName: "Gemini Transcribe Live 1 (Smart)", description: "Offline fixture",
                    provider: .custom, speed: 1, accuracy: 1, isMultilingual: true, supportsStreaming: true,
                    supportedLanguages: ["en-GB": "English (UK)"])
                // Connected-provider availability is separate from ordering. These
                // offline rows exercise the real first popover and click without
                // needing a secret or altering a machine's Keychain.
                models.allAvailableModels = [first, next, smart]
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
            @MainActor func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 20, y: 20), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            }
            // One queued release per press. Run the window loop once instead
            // of sending AppKit the same release a second time.
            let up = try event(.leftMouseUp)
            NSApp.postEvent(up, atStart: false)
            NSApp.sendEvent(try event(.leftMouseDown))
            try await Task.sleep(for: .milliseconds(200))
            let popup = try #require(NSApp.windows.first {
                $0 !== panel && !before.contains(ObjectIdentifier($0)) && $0.isVisible
            })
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
            // Click the second row in this fixed two-model native fixture, using
            // the rendered 326x213 popover verified alongside this regression.
            // These events go only to this disposable window, never the OS cursor.
            #expect(content.bounds.width >= 300 && content.bounds.height >= 190)
            let other = ModeConfig(name: "Later focus", isAIEnhancementEnabled: false)
            modes.configurations.append(other); modes.activeConfiguration = other
            var point = content.convert(NSPoint(x: 120,
                y: content.isFlipped ? 142 : content.bounds.height - 142), to: nil)
            @MainActor func rowEvent(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber,
                    context: nil, eventNumber: 2, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            }
            let rowUp = try rowEvent(.leftMouseUp)
            NSApp.postEvent(rowUp, atStart: false)
            NSApp.sendEvent(try rowEvent(.leftMouseDown))
            try await Task.sleep(for: .milliseconds(100))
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
            if preferredSpeech, let output = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] {
                let folder = URL(fileURLWithPath: output, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try savedPNG.write(to: folder.appendingPathComponent("retranscribe.png"), options: .atomic)
            }
            if preferredSpeech {
                // Click the footer on the same popup. The queued card has no
                // running pipeline, so this must only replace its pending choice.
                point = content.convert(NSPoint(x: 120,
                    y: content.isFlipped ? content.bounds.height - 34 : 34), to: nil)
                let retryUp = try rowEvent(.leftMouseUp)
                NSApp.postEvent(retryUp, atStart: false)
                NSApp.sendEvent(try rowEvent(.leftMouseDown))
                try await Task.sleep(for: .milliseconds(150))
                #expect(pending.revision == 1)
                #expect(pending.configuration.model.name == next.name)
            }
            print("MODEL_PICKER_TIMING_FIXTURE=\(savedPath.path)")
            #expect(modes.getConfiguration(with: other.id) == other && modes.activeConfiguration == other)
            #expect(modes.getConfiguration(with: mode.id)?.selectedTranscriptionModelName == next.name)
            #expect(models.currentTranscriptionModel?.name == first.name)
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
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".png")
        try png.write(to: path, options: .atomic)
        print("MODEL_ICON_FIXTURE=\(path.path)")
    }
}
