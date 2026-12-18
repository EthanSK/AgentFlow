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

    @Test func newSetupUsesGPTLiveWhenOwnOpenAIKeyIsPresent() {
        #expect(StarterModeFactory.recommendedTranscriptionModelName(hasOpenAIKey: true)
                == OpenAITranscriptionConfiguration.liveModelName)
    }

    @Test func newSetupKeepsLocalFallbackWithoutOpenAIKey() {
        #expect(StarterModeFactory.recommendedTranscriptionModelName(hasOpenAIKey: false)
                == "parakeet-tdt-0.6b-v3")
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
