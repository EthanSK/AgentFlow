import AppKit
import Combine
import CryptoKit
import Foundation
import Security

enum ChromeVideoSetupStep: String, Identifiable {
    case bridge
    case chrome

    var id: Self { self }
    var title: String { self == .bridge ? "Set Up Agent Flow Bridge" : "Set Up Chrome Extension" }
}

enum ChromeVideoSetup {
    static let extensionID = "kjcofljkanbdomkahdicnibojcoagmjl"
    static let hostName = "com.ethan.youtube_spotify_media_key"
    static let bridgeBundleID = "com.ethan.youtubeSpotifyMediaKey"
    static let repository = "https://github.com/EthanSK/AgentFlow"
    static let manualURL = URL(string: repository + "/tree/main/companions/youtube-bridge#install")!

    enum BridgeState: Equatable {
        case missing, stopped, invalidSignature, needsRegistration, ready
    }

    enum ChromeState: Equatable {
        case chromeMissing, extensionMissing, extensionDisabled, savedEntry, unknown
    }

    enum Connection: Equatable {
        case checking, connected, disconnected, incompatible, noReply

        static func reply(_ fields: [AnyHashable: Any], requestID: UUID) -> Self? {
            guard let rawID = fields["requestId"] as? String, UUID(uuidString: rawID) == requestID,
                  fields["action"] as? String == "status" else { return nil }
            switch fields["state"] as? String {
            case "available": return fields["protocolVersion"] as? Int == 1 ? .connected : .incompatible
            case "unavailable": return .disconnected
            default: return nil
            }
        }
    }

    struct Installation: Equatable, Sendable {
        var bridge: BridgeState
        var chrome: ChromeState
        var chromeRunning: Bool
        var launchAgentConfigured: Bool
        var package: URL?

        static let unchecked = Self(bridge: .missing, chrome: .unknown, chromeRunning: false, launchAgentConfigured: false, package: nil)
    }

    struct NativeRegistration: Decodable {
        var name: String
        var path: String
        var type: String
        var allowed_origins: [String]

        func verifiedHost(isExecutable: (String) -> Bool) -> URL? {
            guard name == hostName, type == "stdio", path.hasPrefix("/"),
                  allowed_origins.contains("chrome-extension://\(extensionID)/"),
                  isExecutable(path) else { return nil }
            return URL(fileURLWithPath: path).standardizedFileURL
        }
    }

    struct ExtensionManifest: Decodable {
        var manifest_version: Int
        var version: String
        var key: String
        var permissions: [String]

        var matchesChromeIdentity: Bool {
            guard manifest_version == 3, permissions.contains("nativeMessaging"),
                  let data = Data(base64Encoded: key) else { return false }
            let letters = Array("abcdefghijklmnop")
            let id = SHA256.hash(data: data).prefix(16).reduce(into: "") { output, byte in
                output.append(letters[Int(byte >> 4)])
                output.append(letters[Int(byte & 15)])
            }
            return id == extensionID
        }
    }

    struct ProfileSelection: Decodable {
        var profile: Profile

        struct Profile: Decodable {
            var last_used: String?
            var last_active_profiles: [String]?
        }

        var unambiguousDirectory: String? {
            let active = Set(profile.last_active_profiles ?? [])
            guard active.count <= 1, let name = active.first ?? profile.last_used,
                  name == "Default" || name.range(of: #"^Profile [0-9]+$"#, options: .regularExpression) != nil else { return nil }
            return name
        }
    }

    struct ExtensionPreferences: Decodable {
        private enum RootKey: String, CodingKey { case extensions }
        private enum ExtensionKey: String, CodingKey { case settings }
        private struct EntryKey: CodingKey {
            let stringValue: String
            let intValue: Int? = nil

            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }

            static let entry = Self(stringValue: extensionID)
            static let state = Self(stringValue: "state")
            static let disableReasons = Self(stringValue: "disable_reasons")
        }

        let entryDisabled: Bool?

        init(from decoder: Decoder) throws {
            let root = try decoder.container(keyedBy: RootKey.self)
            guard root.contains(.extensions) else { entryDisabled = nil; return }
            let extensions = try root.nestedContainer(keyedBy: ExtensionKey.self, forKey: .extensions)
            guard extensions.contains(.settings) else { entryDisabled = nil; return }
            let settings = try extensions.nestedContainer(keyedBy: EntryKey.self, forKey: .settings)
            guard settings.contains(.entry) else { entryDisabled = nil; return }
            let entry = try settings.nestedContainer(keyedBy: EntryKey.self, forKey: .entry)
            let state = try? entry.decode(Int.self, forKey: .state)
            let disabledReasons = try? entry.decode([Int].self, forKey: .disableReasons)
            let legacyReasons = try? entry.decode(Int.self, forKey: .disableReasons)
            entryDisabled = state == 0 || !(disabledReasons ?? []).isEmpty || (legacyReasons ?? 0) != 0
        }
    }

    static func chromeState(profile: ProfileSelection?, preferences: [ExtensionPreferences?]) -> ChromeState {
        guard profile?.unambiguousDirectory != nil else { return .unknown }
        let entries = preferences.compactMap { $0?.entryDisabled }
        if entries.contains(true) { return .extensionDisabled }
        if !entries.isEmpty { return .savedEntry }
        return preferences.count == 2 && preferences.allSatisfy { $0 != nil } ? .extensionMissing : .unknown
    }

    struct Applications: Sendable {
        var bridgeBundleURL: URL?
        var bridgeRunning: Bool
        var chromeInstalled: Bool
        var chromeRunning: Bool

        @MainActor static func current() -> Self {
            let bridge = NSRunningApplication.runningApplications(withBundleIdentifier: bridgeBundleID).first { !$0.isTerminated }
            return Self(bridgeBundleURL: bridge?.bundleURL, bridgeRunning: bridge != nil,
                        chromeInstalled: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") != nil,
                        chromeRunning: NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").contains { !$0.isTerminated })
        }
    }

    static func inspect(_ applications: Applications) -> Installation {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let chromeRoot = home.appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
        let manifest = "NativeMessagingHosts/\(hostName).json"
        let registrations = [
            chromeRoot.appendingPathComponent(manifest),
            URL(fileURLWithPath: "/Library/Google/Chrome/\(manifest)")
        ]
        let host = registrations.lazy.compactMap { read(NativeRegistration.self, at: $0)?.verifiedHost(isExecutable: files.isExecutableFile(atPath:)) }.first

        let bridgeBundle = [
            applications.bridgeBundleURL,
            home.appendingPathComponent("Applications/Agent Flow Bridge.app"),
            URL(fileURLWithPath: "/Applications/Agent Flow Bridge.app")
        ].compactMap { $0 }.compactMap(Bundle.init(url:)).first { $0.bundleIdentifier == bridgeBundleID }

        let bridge: BridgeState
        if let bridgeBundle {
            if !validSignature(at: bridgeBundle.bundleURL) { bridge = .invalidSignature }
            else if host == nil || !(host.map { validSignature(at: $0) } ?? false) { bridge = .needsRegistration }
            else { bridge = applications.bridgeRunning ? .ready : .stopped }
        } else {
            bridge = .missing
        }

        let chrome: ChromeState
        if !applications.chromeInstalled {
            chrome = .chromeMissing
        } else {
            let profile = read(ProfileSelection.self, at: chromeRoot.appendingPathComponent("Local State"))
            let preferences = profile?.unambiguousDirectory.map { name in
                ["Preferences", "Secure Preferences"].map { filename in
                    read(ExtensionPreferences.self, at: chromeRoot.appendingPathComponent(name).appendingPathComponent(filename))
                }
            } ?? []
            chrome = chromeState(profile: profile, preferences: preferences)
        }

        let launchAgent = home.appendingPathComponent("Library/LaunchAgents/\(bridgeBundleID).plist")
        let launchConfiguration = (try? Data(contentsOf: launchAgent)).flatMap {
            (try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil)) as? [String: Any]
        }
        let bridgeAppPath = bridgeBundle?.bundleURL.path
        let launchArguments = launchConfiguration?["ProgramArguments"] as? [String] ?? []
        return Installation(bridge: bridge, chrome: chrome, chromeRunning: applications.chromeRunning,
                            launchAgentConfigured: launchConfiguration?["Label"] as? String == bridgeBundleID &&
                                (bridgeAppPath.map { launchArguments.contains($0) } ?? false),
                            package: package(host: host, bridgeVersion: bridgeBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String))
    }

    private static func validSignature(at url: URL) -> Bool {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: 0)
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    static func package(host: URL?, bridgeVersion: String?) -> URL? {
        guard let host, let bridgeVersion, host.deletingLastPathComponent().lastPathComponent == "native-host" else { return nil }
        let nativeOutput = host.deletingLastPathComponent().deletingLastPathComponent()
        guard ["dist", "dist.noindex"].contains(nativeOutput.lastPathComponent) else { return nil }
        let source = nativeOutput.deletingLastPathComponent()
        // Older local installs can keep the live host in dist.noindex and the matching Chrome package in dist.
        let folders = [nativeOutput, source.appendingPathComponent("dist"), source.appendingPathComponent("dist.noindex")]
        return folders.lazy.map { $0.appendingPathComponent("extension", isDirectory: true) }.first { folder in
            guard let value = read(ExtensionManifest.self, at: folder.appendingPathComponent("manifest.json")) else { return false }
            return value.version == bridgeVersion && value.matchesChromeIdentity
        }
    }

    private static func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func prompt(for step: ChromeVideoSetupStep, package: URL?) -> String {
        let purpose = step == .bridge ? "Set up the Agent Flow Bridge Mac helper and its Chrome native registration." : "Set up the local Agent Flow Chrome extension and verify its connection to the Mac helper."
        let folder = package.map { "Agent Flow found this matching local package: \($0.path). Verify it before use." }
            ?? "Find the matching unpacked folder using the native host registration and the guide. The portable installer prints its dist/extension folder."
        return """
        \(purpose)
        Read the official companion setup guide at \(manualURL.absoluteString). Inspect this Mac first. Reuse a working helper and compatible local package. Preserve Agent Flow recording, capture, active Voice, Chrome tabs and current playback. If a helper install or repair is needed, explain it first and coordinate with its installer owner. Use the existing installed signing identity and an idle install boundary. Do not restart the main app for extension setup.
        \(folder)
        Explain the HTTP and HTTPS website access before any browser installation. Use the supported local unpacked setup. I will turn on Developer mode and load the folder in my intended Chrome profile if the browser tools cannot perform the step. Do not change Developer mode silently, use profiles or policies to bypass the browser, submit this prompt automatically, or ask for credentials.
        Verify the Mac helper and native registration separately from Chrome. Use the extension popup’s Chrome bridge status and, if H Chat is available, its read-only connection check. Do not play, pause, reload a playing tab or change volume to test. Report the exact folder, both connection results and any step I still need to take.
        """
    }

    static func draftURL(prompt: String) -> URL? {
        var url = URLComponents()
        url.scheme = "codex"
        url.host = "threads"
        url.path = "/new"
        url.queryItems = [URLQueryItem(name: "prompt", value: prompt)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }
}

@MainActor
final class ChromeVideoSetupModel: NSObject, ObservableObject {
    @Published private(set) var installation: ChromeVideoSetup.Installation = .unchecked
    @Published private(set) var connection: ChromeVideoSetup.Connection = .checking
    @Published private(set) var hasChecked = false

    // Same read-only status request as H Chat VideoBridge and the companion's HelloChatVideoNotification.
    private let center = DistributedNotificationCenter.default()
    private let requestName = Notification.Name("com.ethansk.hellochat.video.request")
    private let replyName = Notification.Name("com.ethansk.hellochat.video.reply")
    private var pending: UUID?
    private var timeout: Task<Void, Never>?
    private var scan: Task<Void, Never>?
    private var negativeReply: ChromeVideoSetup.Connection?

    override init() {
        super.init()
        center.addObserver(self, selector: #selector(received(_:)), name: replyName, object: nil, suspensionBehavior: .deliverImmediately)
    }

    deinit {
        timeout?.cancel()
        scan?.cancel()
        DistributedNotificationCenter.default().removeObserver(self)
    }

    func refresh() {
        guard pending == nil, scan == nil else { return }
        connection = .checking
        let applications = ChromeVideoSetup.Applications.current()
        scan = Task { [weak self] in
            let facts = await Task.detached(priority: .utility) { ChromeVideoSetup.inspect(applications) }.value
            guard !Task.isCancelled, let self else { return }
            scan = nil
            installation = facts
            hasChecked = true
            self.checkConnection()
        }
    }

    private func checkConnection() {
        guard installation.bridge == .ready || installation.bridge == .needsRegistration else {
            connection = .noReply
            return
        }

        let requestID = UUID()
        pending = requestID
        negativeReply = nil
        connection = .checking
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self else { return }
            finish(requestID, state: negativeReply ?? .noReply)
        }
        center.postNotificationName(requestName, object: nil, userInfo: [
            "requestId": requestID.uuidString, "action": "status",
            "issuedAt": Int(Date().timeIntervalSince1970 * 1_000)
        ], deliverImmediately: true)
    }

    @objc nonisolated private func received(_ notification: Notification) {
        let id = (notification.userInfo?["requestId"] as? String).flatMap(UUID.init(uuidString:))
        guard let id, let fields = notification.userInfo, let state = ChromeVideoSetup.Connection.reply(fields, requestID: id) else { return }
        Task { @MainActor [weak self] in
            guard let self, pending == id else { return }
            // A matching fresh browser reply wins over an earlier negative from a different host.
            if state == .connected { finish(id, state: state) }
            else if negativeReply != .incompatible { negativeReply = state }
        }
    }

    private func finish(_ id: UUID, state: ChromeVideoSetup.Connection) {
        guard pending == id else { return }
        pending = nil
        timeout?.cancel()
        timeout = nil
        connection = state
    }
}
