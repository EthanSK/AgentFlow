import Testing
import Foundation
@testable import VoiceInkPlusPlus

struct AgentFlowSetupTests {
    @Test func publicDisplayNameKeepsStableTechnicalIdentity() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: root.appendingPathComponent("VoiceInk/Info.plist")),
            format: nil
        ) as? [String: Any]
        let project = try String(contentsOf: root.appendingPathComponent("VoiceInk.xcodeproj/project.pbxproj"))
        #expect(info?["CFBundleName"] as? String == "Agent Flow")
        #expect(project.components(separatedBy: "INFOPLIST_KEY_CFBundleDisplayName = \"$(EXECUTABLE_NAME)\";").count == 3)
        // Check the built bundle too. A correct menu title alone can leave
        // the app icon labeled with the unspaced filename. — GPT-6.3 Astra
        let bundle = Bundle.main
        #expect(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Agent Flow")
        #expect(bundle.object(forInfoDictionaryKey: "CFBundleName") as? String == "Agent Flow")
        let label = FileManager.default.displayName(atPath: bundle.bundlePath)
        #expect(label == "Agent Flow.app" || label == "Agent Flow")
        // Xcode generates CFBundleName from PRODUCT_NAME, even with a literal source plist.
        // Keep the human title separate from the stable executable and install wrapper.
        #expect(project.components(separatedBy: "PRODUCT_NAME = \"Agent Flow\";").count == 3)
        #expect(project.components(separatedBy: "EXECUTABLE_NAME = AgentFlow;").count == 3)
        #expect(project.components(separatedBy: "WRAPPER_NAME = AgentFlow.app;").count == 3)
        // A spelling preference must not split settings, Keychain access or permissions.
        #expect(project.components(separatedBy: "PRODUCT_BUNDLE_IDENTIFIER = com.ethansk.VoiceInkPlusPlus;").count == 3)
        #expect(AgentFlowResourceURLs.website.path == "/AgentFlow")
    }

    // Every provider answer and Keychain result below is a fixture. No test here reads a
    // real key or calls a provider. — Claude Opus 5.6
    @Test func recommendedListIsOnlyGPTLiveThenGeminiSmartLive() throws {
        let picks = RecommendedVoiceModel.all
        #expect(picks.map(\.id) == ["gpt-live-transcribe", "gemini-transcribe-live-1-smart"])
        #expect(picks.map(\.provider.providerKey) == ["OpenAI", "Gemini"])
        #expect(picks.allSatisfy { $0.model.supportsStreaming })
        // The same names must stay selectable in the full registry, or Use this can't work.
        let known = Set(TranscriptionModelRegistry.models.map(\.name))
        #expect(picks.allSatisfy { known.contains($0.id) })
        #expect(known.contains(RecommendedVoiceModel.offlineModelName))
        #expect(picks.compactMap(\.descriptor.apiConsoleURL).count == 2)
        #expect(ModelFilter.opening == .recommended && ModelFilter.allCases.first == .recommended)
    }

    @Test func onlyTheModelsOwnProviderKeyMakesItReady() throws {
        let gpt = try #require(RecommendedVoiceModel.all.first)
        let gemini = try #require(RecommendedVoiceModel.all.last)
        let enhancementOnly: (String) -> Bool = { ["Groq", "Anthropic", "OpenRouter"].contains($0) }
        #expect(gpt.state(currentName: nil, hasKey: enhancementOnly) == .needsKey)
        #expect(gpt.state(currentName: gpt.id, hasKey: enhancementOnly) == .needsKey)
        let openAI: (String) -> Bool = { $0 == "OpenAI" }
        #expect(gpt.state(currentName: nil, hasKey: openAI) == .ready)
        #expect(gpt.state(currentName: gpt.id, hasKey: openAI) == .inUse)
        #expect(gemini.state(currentName: gpt.id, hasKey: openAI) == .needsKey)
    }

    @Test func keyAttentionAppearsOnlyWhenAKeyIsReallyMissing() {
        func asks(_ current: String?, _ keys: Set<String>) -> String? {
            RecommendedVoiceModel.needingAttention(currentName: current, hasKey: keys.contains)?.id
        }
        let gpt = "gpt-live-transcribe", gemini = "gemini-transcribe-live-1-smart"
        #expect(asks(nil, []) == gpt)
        #expect(asks(nil, ["Groq"]) == gpt)
        #expect(asks(nil, ["Gemini"]) == nil)
        #expect(asks(gpt, ["OpenAI"]) == nil)
        #expect(asks(gemini, ["OpenAI"]) == gemini)
        // Someone who chose offline or their own endpoint is never nagged.
        #expect(asks(RecommendedVoiceModel.offlineModelName, []) == nil)
        #expect(asks("my-custom-model", []) == nil)
    }

    @MainActor private final class KeyFixture {
        var answer: (isValid: Bool, errorMessage: String?) = (true, nil)
        var keychainAccepts = true
        var saved: [String: String] = [:]
        var holdsAnswer = false
        var waiting: CheckedContinuation<Void, Never>?

        func makeSetup() -> TranscriptionKeySetup {
            TranscriptionKeySetup(
                check: { @MainActor [self] _, _ in
                    if holdsAnswer { await withCheckedContinuation { waiting = $0 } }
                    return answer
                },
                save: { [self] key, provider in
                    guard keychainAccepts else { return false }
                    saved[provider] = key
                    return true
                }
            )
        }
    }

    @MainActor @Test func acceptedKeyIsTrimmedSavedOnceAndClearedFromTheField() async {
        let fixture = KeyFixture()
        let setup = fixture.makeSetup()
        #expect(!setup.canSubmit)
        setup.draft = "  fixture-key\n"
        let saved = await setup.submit(for: OpenAIProvider())
        #expect(saved)
        #expect(fixture.saved == ["OpenAI": "fixture-key"])
        #expect(setup.draft.isEmpty && setup.problem == nil && !setup.isChecking)
        let again = await setup.submit(for: OpenAIProvider())
        #expect(!again)
    }

    @MainActor @Test func rejectedOrUnsavedKeyIsNeverReadyAndNeverShown() async throws {
        let fixture = KeyFixture()
        let setup = fixture.makeSetup()
        fixture.answer = (false, "Incorrect API key provided: fixture-key. Partial: fixt***key.")
        setup.draft = "fixture-key"
        let rejected = await setup.submit(for: OpenAIProvider())
        #expect(!rejected && fixture.saved.isEmpty)
        let problem = try #require(setup.problem)
        #expect(problem.contains("OpenAI") && !problem.contains("fixt"))
        // Typing again clears the old error without waiting for another check.
        setup.draft = "fixture-key-2"
        #expect(setup.problem == nil)

        fixture.answer = (true, nil)
        fixture.keychainAccepts = false
        let unsaved = await setup.submit(for: OpenAIProvider())
        #expect(!unsaved && fixture.saved.isEmpty)
        #expect(setup.problem != nil && setup.draft == "fixture-key-2")
    }

    @MainActor @Test func lateAnswerAfterSwitchingModelsSavesNothing() async throws {
        let fixture = KeyFixture()
        fixture.holdsAnswer = true
        let setup = fixture.makeSetup()
        setup.draft = "openai-key"
        let old = Task { @MainActor in await setup.submit(for: OpenAIProvider()) }
        for _ in 0..<200 where fixture.waiting == nil { await Task.yield() }
        let late = try #require(fixture.waiting)
        fixture.waiting = nil
        #expect(setup.isChecking)

        // Switching cards resets the field, then a different key is typed for Gemini.
        setup.reset()
        setup.draft = "gemini-key"
        late.resume()
        let finished = await old.value
        #expect(!finished && fixture.saved.isEmpty)
        #expect(setup.draft == "gemini-key" && !setup.isChecking && setup.problem == nil)

        fixture.holdsAnswer = false
        let next = await setup.submit(for: GeminiProvider())
        #expect(next && fixture.saved == ["Gemini": "gemini-key"])
    }

    @MainActor private func withSetupDefaults(_ body: @MainActor (UserDefaults) throws -> Void) throws {
        let name = "AgentFlowSetupTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @MainActor @Test func setupStartsOnGPTLiveAndRemembersTheHighlightedChoice() throws {
        try withSetupDefaults { defaults in
            let first = OnboardingCoordinator(defaults: defaults)
            #expect(first.voiceModelOptions(currentModelName: nil) == [
                "gpt-live-transcribe", "gemini-transcribe-live-1-smart", "parakeet-tdt-0.6b-v3"
            ])
            #expect(first.highlightedVoiceModel(currentModelName: nil) == "gpt-live-transcribe")
            first.storedVoiceModel = RecommendedVoiceModel.offlineModelName

            let relaunched = OnboardingCoordinator(defaults: defaults)
            #expect(relaunched.highlightedVoiceModel(currentModelName: nil) == RecommendedVoiceModel.offlineModelName)
            relaunched.storedVoiceModel = "removed-model"
            #expect(relaunched.highlightedVoiceModel(currentModelName: nil) == "gpt-live-transcribe")

            relaunched.flow.skipOnboarding {}
            #expect(defaults.object(forKey: OnboardingStorageKeys.voiceModel) == nil)
            #expect(defaults.object(forKey: OnboardingStorageKeys.usesAIActions) == nil)
        }
    }

    @MainActor @Test func returningUserSeesTheirOwnModelFirstAndHighlighted() throws {
        try withSetupDefaults { defaults in
            let coordinator = OnboardingCoordinator(defaults: defaults)
            #expect(coordinator.voiceModelOptions(currentModelName: "ggml-large-v3").first == "ggml-large-v3")
            #expect(coordinator.highlightedVoiceModel(currentModelName: "ggml-large-v3") == "ggml-large-v3")
            #expect(coordinator.voiceModelOptions(currentModelName: "gpt-live-transcribe").count == 3)
        }
    }

    @MainActor @Test func aiActionsStayOffUntilAskedForEvenWithASavedKey() throws {
        try withSetupDefaults { defaults in
            let coordinator = OnboardingCoordinator(defaults: defaults)
            // The same OpenAI key also powers GPT Live, so its presence is not consent.
            coordinator.isSelectedAPIProviderVerified = true
            #expect(!coordinator.usesAIActions)
            #expect(coordinator.activeExperienceSteps.map(\.kind) == [.dictation])
            coordinator.usesAIActions = true
            #expect(coordinator.activeExperienceSteps.count == OnboardingExperienceCatalog.steps.count)
            #expect(OnboardingCoordinator(defaults: defaults).usesAIActions)
        }
    }

    @MainActor @Test func updatingMidSetupKeepsTheEarlierAIActionsChoice() throws {
        @MainActor func restored(stage: String, skipped: Bool) throws -> Bool {
            var result = false
            try withSetupDefaults { defaults in
                defaults.set(stage, forKey: OnboardingStorageKeys.stage)
                defaults.set(skipped, forKey: OnboardingStorageKeys.skippedAPISetup)
                result = OnboardingCoordinator(defaults: defaults).usesAIActions
            }
            return result
        }
        let finishedTheStep = try restored(stage: "experience", skipped: false)
        let skippedTheStep = try restored(stage: "experience", skipped: true)
        let notThereYet = try restored(stage: "api", skipped: false)
        #expect(finishedTheStep && !skippedTheStep && !notThereYet)
    }

    @Test func chromeSetupDistinguishesUnreadableDisabledAndMissingExtensions() throws {
        let decoder = JSONDecoder()
        let selection = try decoder.decode(ChromeVideoSetup.ProfileSelection.self, from: Data(
            #"{"profile":{"last_active_profiles":["Default"]}}"#.utf8
        ))
        let empty = try decoder.decode(ChromeVideoSetup.ExtensionPreferences.self, from: Data("{}".utf8))
        let disabled = try decoder.decode(ChromeVideoSetup.ExtensionPreferences.self, from: Data(
            #"{"extensions":{"settings":{"kjcofljkanbdomkahdicnibojcoagmjl":{"disable_reasons":[16]},"unrelated":{"disable_reasons":"other schema"}}}}"#.utf8
        ))
        let multiple = try decoder.decode(ChromeVideoSetup.ProfileSelection.self, from: Data(
            #"{"profile":{"last_active_profiles":["Default","Profile 1"]}}"#.utf8
        ))
        #expect(ChromeVideoSetup.chromeState(profile: selection, preferences: [empty, nil]) == .unknown)
        #expect(ChromeVideoSetup.chromeState(profile: selection, preferences: [empty, empty]) == .extensionMissing)
        #expect(ChromeVideoSetup.chromeState(profile: selection, preferences: [disabled, empty]) == .extensionDisabled)
        #expect(ChromeVideoSetup.chromeState(profile: multiple, preferences: [empty, empty]) == .unknown)
    }

    @Test func chromeSetupRequiresMatchingLiveVersionOneReply() {
        let request = UUID()
        let fields: [AnyHashable: Any] = ["requestId": request.uuidString, "action": "status", "state": "available", "protocolVersion": 1]
        #expect(ChromeVideoSetup.Connection.reply(fields, requestID: request) == .connected)
        #expect(ChromeVideoSetup.Connection.reply(fields, requestID: UUID()) == nil)
        #expect(ChromeVideoSetup.Connection.reply(fields.merging(["protocolVersion": 2]) { _, new in new }, requestID: request) == .incompatible)
        #expect(ChromeVideoSetup.Connection.reply(fields.merging(["action": "play"]) { _, new in new }, requestID: request) == nil)
    }

    @Test func askAgentCreatesAnEditableSetupDraftWithoutAutosend() throws {
        let package = URL(fileURLWithPath: "/Example + Test/Chrome Package", isDirectory: true)
        let prompt = ChromeVideoSetup.prompt(for: .chrome, package: package)
        let url = try #require(ChromeVideoSetup.draftURL(prompt: prompt))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "codex")
        #expect(components.host == "threads")
        #expect(components.path == "/new")
        #expect(components.queryItems == [URLQueryItem(name: "prompt", value: prompt)])
        #expect(components.percentEncodedQuery?.contains("%2B") == true)
        #expect(prompt.contains(package.path))
        #expect(prompt.contains("read-only connection check"))
    }
}
