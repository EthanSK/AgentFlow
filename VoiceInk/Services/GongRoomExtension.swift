import Foundation
import Combine

/// Locate the optional sound pack. Older versions saved a separate Gong Room
/// setting. Preserve an explicit opt-out from automatic setup. — GPT-6.3 Astra
@MainActor
final class GongRoomExtension: ObservableObject {
    static let shared = GongRoomExtension()
    static let enabledKey = "AgentFlowGongRoomEnabled"
    static let folderKey = "AgentFlowGongRoomFolder"

    enum Status: Equatable {
        case notInstalled
        case needsUnpacking
        case unreadable
        case ready(playing: Int, total: Int, hasStars: Bool)
    }

    @Published private(set) var enabled: Bool
    @Published private(set) var library: GongRoomLibrary?
    /// Nil until the Extensions page first looks, so it never flashes setup steps
    /// at someone who already has Gong Room. — Claude Opus 5.6
    @Published private(set) var status: Status?
    @Published private(set) var lastGong: String?
    @Published private(set) var strikes = 0

    @Published private(set) var installing = false
    private var bundled: GongRoomLibrary?
    private let defaults: UserDefaults
    private let home: URL
    private let soundsChanged: () -> Void

    init(defaults: UserDefaults = .standard,
         home: URL = FileManager.default.homeDirectoryForCurrentUser,
         soundsChanged: @escaping () -> Void = {
             NotificationCenter.default.post(name: NSNotification.Name("CustomSoundsChanged"), object: nil)
         }) {
        self.defaults = defaults
        self.home = home
        self.soundsChanged = soundsChanged
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        library = GongRoomLibrary.locate(chosen: Self.chosenFolder(in: defaults), home: home)
    }

    /// The library recordings should use, or nil for the usual sounds. — Claude Opus 5.6
    var activeLibrary: GongRoomLibrary? { enabled ? library : nil }

    var isReady: Bool {
        if case .ready = status { return true }
        return false
    }

    /// False with every star cleared, because there is nothing left to preview. — Claude Opus 5.6
    var hasGongs: Bool {
        if case .ready(let playing, _, _) = status { return playing > 0 }
        return false
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        defaults.set(value, forKey: Self.enabledKey)
        enabled = value
        if value { setupIfNeeded() }
        soundsChanged()
    }

    /// Start on by default. A saved Off always wins, including on relaunch.
    /// Never install into another app or change its hook settings. — GPT-6.3 Astra
    func setupIfNeeded() {
        refresh()
        guard enabled, !isReady, status != .unreadable, !installing,
              let resources = Bundle.main.resourceURL else { return }
        installing = true
        let pack = GongRoomPack(home: home, resources: resources)
        Task {
            let result = await Task.detached(priority: .utility) { try? pack.install() }.value
            bundled = result
            installing = false
            refresh()
        }
    }

    /// A standalone install owns its stars even if it has not unpacked its WAVs.
    /// In that case use only the sounds from the app's copy. — GPT-6.3 Astra
    func refresh() {
        let external = GongRoomLibrary.locate(chosen: Self.chosenFolder(in: defaults), home: home)
        var found = external ?? bundled
        if let external, let bundled, Self.status(of: external) == .needsUnpacking {
            found = GongRoomLibrary(folder: external.folder, sounds: bundled.sounds)
        }
        if found != library {
            library = found
            if enabled { soundsChanged() }
        }
        let current = found.map { Self.status(of: $0) } ?? .notInstalled
        if current != status { status = current }
    }

    /// A deliberate setup request may restore automatic unpacking after a legacy
    /// opt-out. Never switch on a recording or send sound here.
    /// Found by Claude Opus 5.6, fixed by GPT-6.3 Astra.
    func setUpGongs() {
        if enabled { setupIfNeeded() } else { setEnabled(true) }
    }

    /// Returns false and keeps the current folder when the choice isn't a Gong Room. — Claude Opus 5.6
    func choose(_ folder: URL) -> Bool {
        guard GongRoomLibrary.isGongRoom(folder) else { return false }
        defaults.set(folder.path, forKey: Self.folderKey)
        setUpGongs()
        return true
    }

    func struck(_ gong: String) {
        lastGong = gong
        strikes += 1
    }

    private nonisolated static func status(of library: GongRoomLibrary) -> Status {
        guard let selection = try? library.selection(),
              let catalogue = try? library.selection(all: true) else { return .unreadable }
        let unpacked = catalogue.gongs.flatMap(\.strikes).allSatisfy {
            FileManager.default.fileExists(atPath: library.sound(for: $0).path)
        }
        guard unpacked else { return .needsUnpacking }
        return .ready(playing: selection.gongs.count, total: selection.total, hasStars: selection.hasStars)
    }

    private static func chosenFolder(in defaults: UserDefaults) -> URL? {
        defaults.string(forKey: folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
