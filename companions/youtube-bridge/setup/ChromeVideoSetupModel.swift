import AppKit
import Combine
import CryptoKit
import Darwin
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

    struct BridgeApplication: Equatable, Sendable {
        let version: String?
        let build: String?
        let isRunning: Bool
        let hasValidSignature: Bool
    }

    enum Registration: Equatable, Sendable {
        case needsSetup
        case registered(URL)

        var host: URL? {
            if case let .registered(url) = self { return url }
            return nil
        }
    }

    struct ExtensionPackage: Equatable, Sendable {
        let folder: URL
        let version: String
    }

    enum PackagePreparationError: Error {
        case noTrustedBundle, occupiedDestination, unsafePackage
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
        var bridgeApplication: BridgeApplication?
        var nativeRegistration: Registration
        var chrome: ChromeState
        var chromeRunning: Bool
        var launchAgentConfigured: Bool
        var extensionPackage: ExtensionPackage?
        var extensionSourceBundle: URL? = nil

        var bridge: BridgeState {
            guard let bridgeApplication else { return .missing }
            guard bridgeApplication.hasValidSignature else { return .invalidSignature }
            guard nativeRegistration.host != nil else { return .needsRegistration }
            return bridgeApplication.isRunning ? .ready : .stopped
        }

        var package: URL? { extensionPackage?.folder }

        static let unchecked = Self(bridgeApplication: nil, nativeRegistration: .needsSetup,
                                    chrome: .unknown, chromeRunning: false,
                                    launchAgentConfigured: false, extensionPackage: nil)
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
        let host = registrations.lazy.compactMap {
            read(NativeRegistration.self, at: $0)?.verifiedHost(isExecutable: files.isExecutableFile(atPath:))
        }.first
        let nativeRegistration: Registration = host.flatMap { validSignature(at: $0) ? .registered($0) : nil } ?? .needsSetup

        let bridgeBundle = [
            applications.bridgeBundleURL,
            home.appendingPathComponent("Applications/Agent Flow Bridge.app"),
            URL(fileURLWithPath: "/Applications/Agent Flow Bridge.app")
        ].compactMap { $0 }.compactMap(Bundle.init(url:)).first { $0.bundleIdentifier == bridgeBundleID }

        let bridgeApplication = bridgeBundle.map {
            BridgeApplication(
                version: $0.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                build: $0.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                isRunning: applications.bridgeRunning &&
                    applications.bridgeBundleURL?.resolvingSymlinksInPath() == $0.bundleURL.resolvingSymlinksInPath(),
                hasValidSignature: validSignature(at: $0.bundleURL)
            )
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
        return Installation(bridgeApplication: bridgeApplication, nativeRegistration: nativeRegistration,
                            chrome: chrome, chromeRunning: applications.chromeRunning,
                            launchAgentConfigured: launchConfiguration?["Label"] as? String == bridgeBundleID &&
                                (bridgeAppPath.map { launchArguments.contains($0) } ?? false),
                            extensionPackage: extensionPackage(beside: nativeRegistration.host)
                                ?? preparedExtension(in: home),
                            extensionSourceBundle: bridgeApplication?.hasValidSignature == true
                                ? bridgeBundle.flatMap { validBundledExtension(in: $0.bundleURL) == nil
                                    ? nil : $0.bundleURL } : nil)
    }

    private static func validSignature(at url: URL) -> Bool {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: 0)
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    static func extensionPackage(beside host: URL?) -> ExtensionPackage? {
        guard let host, host.deletingLastPathComponent().lastPathComponent == "native-host" else { return nil }
        let nativeOutput = host.deletingLastPathComponent().deletingLastPathComponent()
        guard ["dist", "dist.noindex"].contains(nativeOutput.lastPathComponent) else { return nil }
        let source = nativeOutput.deletingLastPathComponent()
        // A legacy host can live in dist.noindex beside a stale Chrome package.
        // Pick the newest valid package from the known output folders. Its
        // manifest version is independent from the Mac app and proves no live connection.
        let packages = ["dist", "dist.noindex"].compactMap { output -> (ExtensionPackage, [UInt16])? in
            let folder = source.appendingPathComponent("\(output)/extension", isDirectory: true)
            guard let package = verifiedExtension(at: folder),
                  let version = extensionVersion(package.version) else { return nil }
            return (package, version)
        }
        return packages.max { $0.1.lexicographicallyPrecedes($1.1) }?.0
    }

    static func preparedExtension(in home: URL) -> ExtensionPackage? {
        let folder = stableExtensionFolder(in: home)
        guard isDirectPath(folder) else { return nil }
        return verifiedExtension(at: folder)
    }

    static func prepareBundledExtension(from bundle: URL,
                                        home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                        verifySignature: (URL) -> Bool = validSignature) throws -> ExtensionPackage {
        let files = FileManager.default
        guard Bundle(url: bundle)?.bundleIdentifier == bridgeBundleID, verifySignature(bundle),
              let source = validBundledExtension(in: bundle) else { throw PackagePreparationError.noTrustedBundle }
        let destination = stableExtensionFolder(in: home)
        let parent = destination.deletingLastPathComponent()
        guard isDirectPath(parent), isDirectPath(destination) else { throw PackagePreparationError.occupiedDestination }
        if let existing = preparedExtension(in: home) { return existing }
        guard !files.fileExists(atPath: destination.path) else { throw PackagePreparationError.occupiedDestination }
        try files.createDirectory(at: parent, withIntermediateDirectories: true)

        // Publish the complete folder in one same-volume rename. An existing
        // unpacked package can be in use by Chrome and belongs to its update flow.
        let stage = parent.appendingPathComponent(".chrome-extension-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        let candidate = stage.appendingPathComponent("ChromeExtension", isDirectory: true)
        try files.copyItem(at: source, to: candidate)
        guard let package = verifiedExtension(at: candidate), verifySignature(bundle),
              isDirectPath(parent) else { throw PackagePreparationError.unsafePackage }

        guard renamex_np(candidate.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw PackagePreparationError.occupiedDestination }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return ExtensionPackage(folder: destination, version: package.version)
    }

    private static func stableExtensionFolder(in home: URL) -> URL {
        home.resolvingSymlinksInPath()
            .appendingPathComponent("Library/Application Support/Agent Flow Bridge/ChromeExtension", isDirectory: true)
    }

    private static func isDirectPath(_ url: URL) -> Bool {
        url.standardizedFileURL.path == url.resolvingSymlinksInPath().path
    }

    private static func validBundledExtension(in bundle: URL) -> URL? {
        let folder = bundle.resolvingSymlinksInPath().appendingPathComponent("Contents/Resources/ChromeExtension",
                                                                           isDirectory: true)
        guard isDirectPath(folder), verifiedExtension(at: folder) != nil else { return nil }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        var complete = true
        guard let contents = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                                                          errorHandler: { _, _ in complete = false; return false }) else { return nil }
        for case let entry as URL in contents {
            guard let properties = try? entry.resourceValues(forKeys: keys), properties.isSymbolicLink != true,
                  properties.isDirectory == true || properties.isRegularFile == true else { return nil }
        }
        guard complete else { return nil }
        return folder
    }

    private static func verifiedExtension(at folder: URL) -> ExtensionPackage? {
        guard let manifest = read(ExtensionManifest.self, at: folder.appendingPathComponent("manifest.json")),
              manifest.matchesChromeIdentity, extensionVersion(manifest.version) != nil else { return nil }
        return ExtensionPackage(folder: folder, version: manifest.version)
    }

    private static func extensionVersion(_ value: String) -> [UInt16]? {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { field -> UInt16? in
            guard let number = UInt16(field), String(number) == field else { return nil }
            return number
        }
        guard (1...4).contains(fields.count), numbers.count == fields.count,
              numbers.contains(where: { $0 > 0 }) else { return nil }
        return numbers + Array(repeating: 0, count: 4 - numbers.count)
    }

    private static func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func prompt(for step: ChromeVideoSetupStep, package: URL?, hasBundledExtension: Bool = false) -> String {
        let purpose = step == .bridge ? "Set up the Agent Flow Bridge Mac helper and its Chrome native registration." : "Set up Agent Flow Bridge in Chrome and verify its connection to the Mac helper."
        let folder = package.map { "Agent Flow found this matching local package: \($0.path). Verify it before use." }
            ?? (hasBundledExtension
                ? "Use Copy Extension Files in Chrome Video Setup, then use the folder shown there for Load unpacked. Keep the package outside the app bundle."
                : "Find an existing compatible unpacked folder, or use Copy Extension Files in the signed Bridge app. Use a source build’s dist/extension folder only for development.")
        return """
        \(purpose)
        Read the official companion setup guide at \(manualURL.absoluteString). Inspect this Mac first. Reuse a working helper and compatible local package. For a normal Mac helper install, use the signed public ZIP from the guide. Build from source only for an explicitly requested development setup. Preserve Agent Flow recording, capture, active Voice, Chrome tabs and current playback. If a helper install or repair is needed, explain it first and coordinate with its installer owner. Use the existing installed signing identity and an idle install boundary. Do not restart the main app for extension setup.
        \(folder)
        Explain the HTTP and HTTPS website access before any browser installation. Use the supported local unpacked setup. If browser tab control cannot open Extensions, use normal Chrome controls and its folder picker. Complete the authorized installation and obtain any confirmation the tool requires at the action. Hand back only a step that needs the user. Do not change Developer mode silently, use profiles or policies to bypass the browser, submit this prompt automatically, or ask for credentials.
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
    @Published private(set) var isPreparingPackage = false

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
        guard pending == nil, scan == nil, !isPreparingPackage else { return }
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

    func prepareChromePackage() async throws {
        guard let bundle = installation.extensionSourceBundle else {
            throw ChromeVideoSetup.PackagePreparationError.noTrustedBundle
        }
        isPreparingPackage = true
        defer { isPreparingPackage = false }
        let package = try await Task.detached(priority: .utility) {
            try ChromeVideoSetup.prepareBundledExtension(from: bundle)
        }.value
        installation.extensionPackage = package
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
