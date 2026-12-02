import Foundation
import Darwin

enum BridgeHostRegistration {
  static let hostName = "com.ethan.youtube_spotify_media_key"
  static let origin = "chrome-extension://kjcofljkanbdomkahdicnibojcoagmjl/"

  // Chrome registration points inside the signed app so later app updates replace both executables.
  // Existing extension identity and additional permitted origins are preserved during migration.
  static func migrate(bundle: URL = Bundle.main.bundleURL,
                      home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> Bool {
    let files = FileManager.default
    let installedPaths = [home.appendingPathComponent("Applications/Agent Flow Bridge.app").standardizedFileURL,
                          URL(fileURLWithPath: "/Applications/Agent Flow Bridge.app")]
    guard installedPaths.contains(bundle.standardizedFileURL),
          bundle.resolvingSymlinksInPath().standardizedFileURL == bundle.standardizedFileURL else { return false }
    let binary = bundle.appendingPathComponent("Contents/Helpers/AgentFlowBridgeHost")
    guard binary.resolvingSymlinksInPath().standardizedFileURL == binary.standardizedFileURL,
          files.isExecutableFile(atPath: binary.path) else { return false }
    let directory = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
    var cursor = directory
    while cursor.path != home.path {
      if let attributes = try? files.attributesOfItem(atPath: cursor.path),
         attributes[.type] as? FileAttributeType == .typeSymbolicLink {
        throw CocoaError(.fileWriteInvalidFileName)
      }
      let parent = cursor.deletingLastPathComponent()
      guard parent.path != cursor.path else { throw CocoaError(.fileWriteInvalidFileName) }
      cursor = parent
    }
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let lockPath = directory.appendingPathComponent(".agent-flow-bridge-registration.lock").path
    let descriptor = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
    guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    defer { close(descriptor) }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileLocking) }
    defer { flock(descriptor, LOCK_UN) }

    let path = directory.appendingPathComponent(hostName + ".json")
    var manifest: [String: Any] = ["name": hostName, "description": "Agent Flow Bridge native host",
                                    "type": "stdio", "allowed_origins": [origin]]
    if let attributes = try? files.attributesOfItem(atPath: path.path) {
      guard attributes[.type] as? FileAttributeType == .typeRegular,
            (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
            let old = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any],
            old["name"] as? String == hostName, old["type"] as? String == "stdio",
            let origins = old["allowed_origins"] as? [String], origins.contains(origin) else {
        throw CocoaError(.fileWriteNoPermission)
      }
      manifest = old
      if old["path"] as? String == binary.path { return true }
    }
    manifest["path"] = binary.path
    let encoded = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    // Foundation writes a complete sibling temporary file then replaces the manifest atomically.
    // Failure leaves the previous registration intact, and a later launch retries the migration.
    try encoded.write(to: path, options: .atomic)
    return try Data(contentsOf: path) == encoded
  }
}
