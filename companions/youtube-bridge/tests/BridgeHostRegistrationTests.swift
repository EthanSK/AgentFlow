import Foundation
import Darwin

@main
struct BridgeHostRegistrationTests {
  static func main() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("bridge-registration-\(UUID().uuidString)")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    var count = 0
    for mode in ["first", "migration", "repeat", "malformed", "symbolic-link", "locked"] {
      let home = root.appendingPathComponent(mode)
      let bundle = home.appendingPathComponent("Applications/Agent Flow Bridge.app")
      let host = bundle.appendingPathComponent("Contents/Helpers/AgentFlowBridgeHost")
      try files.createDirectory(at: host.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("fixture".utf8).write(to: host)
      try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: host.path)
      let directory = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
      try files.createDirectory(at: directory, withIntermediateDirectories: true)
      let manifest = directory.appendingPathComponent(BridgeHostRegistration.hostName + ".json")
      var old: [String: Any] = ["name": BridgeHostRegistration.hostName, "type": "stdio",
                               "path": "/previous/host", "description": "existing description",
                               "allowed_origins": [BridgeHostRegistration.origin, "chrome-extension://other/"]]
      if mode == "repeat" { old["path"] = host.path }
      if mode != "first" {
        try JSONSerialization.data(withJSONObject: old, options: .sortedKeys).write(to: manifest)
      }
      if mode == "malformed" { try Data("invalid JSON".utf8).write(to: manifest) }
      if mode == "symbolic-link" {
        try files.removeItem(at: manifest)
        try files.createSymbolicLink(at: manifest, withDestinationURL: root.appendingPathComponent("foreign"))
      }
      let lock = open(directory.appendingPathComponent(".agent-flow-bridge-registration.lock").path,
                      O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
      defer { close(lock) }
      if mode == "locked" { precondition(flock(lock, LOCK_EX | LOCK_NB) == 0) }
      let before = try? Data(contentsOf: manifest)
      do {
        let result = try BridgeHostRegistration.migrate(bundle: bundle, home: home)
        precondition(!["malformed", "symbolic-link", "locked"].contains(mode))
        precondition(result)
        let current = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as! [String: Any]
        precondition(current["path"] as? String == host.path)
        precondition(current["name"] as? String == BridgeHostRegistration.hostName)
        if mode != "first" {
          precondition(current["description"] as? String == old["description"] as? String)
          precondition(current["allowed_origins"] as? [String] == old["allowed_origins"] as? [String])
        }
        if mode == "repeat" { precondition((try? Data(contentsOf: manifest)) == before) }
      } catch {
        precondition(["malformed", "symbolic-link", "locked"].contains(mode))
        precondition((try? Data(contentsOf: manifest)) == before)
      }
      if mode == "locked" { flock(lock, LOCK_UN) }
      count += 1
    }
    let missing = try BridgeHostRegistration.migrate(bundle: root.appendingPathComponent("missing.app"), home: root)
    precondition(!missing)
    print("PASS \(count + 1) native registration cases")
  }
}
