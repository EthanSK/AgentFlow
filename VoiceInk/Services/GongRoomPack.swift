import Foundation
import CryptoKit
import Zip

/// “It sets it up and installs it if you don't have it installed.” The signed app
/// carries the public sound data, never anyone's stars or a Codex hook. Existing
/// Gong Room installs keep their own catalogue and stars. — GPT-6.3 Astra
struct GongRoomPack: Sendable {
    let resources: URL
    let root: URL

    init(home: URL, resources: URL) {
        self.resources = resources
        root = home.appending(path: "Library/Application Support/AgentFlow/Gong Room")
    }

    private struct Manifest: Decodable {
        struct Pack: Decodable { let file: String }
        let packs: [Pack]
    }

    /// No user-provided archive or script runs during setup. Installation runs off
    /// the recording queue and publishes a complete directory in one move. The last
    /// working version and the user's editable stars stay outside staging. — GPT-6.3 Astra
    func install() throws -> GongRoomLibrary {
        let fm = FileManager.default
        let data = try Data(contentsOf: resources.appending(path: "GongRoom.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let version = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let catalogue = try Data(contentsOf: resources.appending(path: "GongRoomCatalogue.json"))
        let assets = root.appending(path: "assets")
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        let rotation = assets.appending(path: "rotation.json")
        if (try? Data(contentsOf: rotation)) != catalogue {
            try catalogue.write(to: rotation, options: .atomic)
        }
        let library = GongRoomLibrary(folder: root, sounds: root.appending(path: version))
        let all = try library.selection(all: true).gongs.flatMap(\.strikes)
        if !all.allSatisfy({ fm.isReadableFile(atPath: library.sound(for: $0).path) }) {
            let staging = root.appending(path: UUID().uuidString)
            try fm.createDirectory(at: staging, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: staging) }
            for archive in manifest.packs {
                guard archive.file.hasPrefix("GongRoom-"), archive.file.hasSuffix(".zip"),
                      !archive.file.contains("/") else { throw CocoaError(.fileReadCorruptFile) }
                let url = resources.appending(path: archive.file)
                try Zip.unzipFile(url, destination: staging, overwrite: true, password: nil)
            }
            guard all.allSatisfy({ fm.isReadableFile(atPath: staging.appending(path: $0.file + ".wav").path) })
            else { throw CocoaError(.fileReadCorruptFile) }
            if fm.fileExists(atPath: library.sounds.path) {
                _ = try fm.replaceItemAt(library.sounds, withItemAt: staging)
            } else {
                try fm.moveItem(at: staging, to: library.sounds)
            }
        }
        return library
    }
}
