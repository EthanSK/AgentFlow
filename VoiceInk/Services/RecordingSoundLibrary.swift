import Foundation
import Combine
@preconcurrency import AVFoundation

/// Good start and Good end are live choices for linked pickers, suggestions for standalone imports. — GPT-6.3 Astra
struct RecordingClip: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let source: String
    let milliseconds: Int
    var favourite: Bool
    var goodStart: Bool
    var goodEnd: Bool
    let isNew: Bool
    var codex: Bool? = nil
    var codexSend: Bool? = nil

    var gongID: String? {
        guard id.hasPrefix("gong_") else { return nil }
        return String(id.dropFirst(5).prefix { $0 != ":" })
    }
    var gongHit: Int { id.hasSuffix(":B") ? 1 : 0 }

    /// A previous selection covered both takes. Expand it in memory without writing
    /// anything on upgrade. New choices use stable IDs, independent of names. — GPT-6.3 Astra
    static func expanded(_ id: String) -> [String] {
        guard id.hasPrefix("gong_"), !id.contains(":") else { return [id] }
        return [id + ":A", id + ":B"]
    }

    /// Ethan's “starred and have a checkbox ticked” come first, then the whole Gong Room.
    /// A star on its own stays at the bottom, even when the list reloads. — GPT-6.3 Astra
    func rank(in chosen: RecordingSoundSelection) -> Int {
        if gongID != nil { return favourite ? 1 : 2 }
        if !favourite { return 3 }
        return goodStart || goodEnd || codexSend == true || codex == true || chosen.start.contains(id) || chosen.stop.contains(id) ? 0 : 4
    }
}

struct RecordingSoundSelection: Codable, Equatable, Sendable {
    var start: Set<String> = []
    var stop: Set<String> = []
    var varyPitch = false
    var volume = 0.65

    mutating func usePicks(from clips: [RecordingClip]) {
        let starts = Set(clips.filter(\.goodStart).map(\.id))
        let stops = Set(clips.filter(\.goodEnd).map(\.id))
        if !starts.isEmpty { start = starts }
        if !stops.isEmpty { stop = stops }
    }
}

struct RecordingSoundPlan: Equatable, Sendable {
    var start: [URL]
    var stop: [URL]
    let volume: Double
    let varyPitch: Bool
    var cents: [URL: Int] = [:]
    var upper: [URL: Int] = [:]
}

/// A directory source survives atomic replacement of any individual pick file. — GPT-6.3 Astra
private final class SoundDirectoryWatch {
    private let source: DispatchSourceFileSystemObject

    init?(_ folder: URL, changed: @escaping @MainActor @Sendable () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { Task { @MainActor in changed() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit { source.cancel() }
}

/// Use the picker’s existing same-origin endpoint and reject redirects. — GPT-6.3 Astra
private final class SoundMatchingRequest: NSObject, URLSessionTaskDelegate {
    static func save(_ amount: Int) async throws {
        let origin = "http://127.0.0.1:49969"
        guard let url = URL(string: origin + "/api/match") else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["amount": amount])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request, delegate: SoundMatchingRequest())
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              try JSONDecoder().decode([String: Int].self, from: data)["amount"] == amount
        else { throw URLError(.badServerResponse) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class RecordingSoundLibrary: ObservableObject {
    static let shared = RecordingSoundLibrary(gongSource: { GongRoomExtension.shared.library })
    private let gongSource: () -> GongRoomLibrary?
    private var paths: [String: URL] = [:]
    private var cents: [URL: Int] = [:]
    private var upper: [URL: Int] = [:]
    private var room: GongRoomLibrary?
    private var watches: [SoundDirectoryWatch] = []
    private var observedPaths: [URL] = []
    private var versions: [UInt64] = []
    private var rendered: Data?
    @Published private(set) var matchGongPitch = true
    @Published private(set) var preparingPitch = false
    @Published private(set) var pitchIncomplete = false
    private var pitchJob: Task<Void, Never>?
    private var pitchRequest: PitchRequest?
    private struct PitchRequest: Equatable {
        let directory: URL
        let originals: [URL]
        let amount: Int
        let receipt: Data?
        let sourceVersions: [UInt64]
    }
    private let writeMatch: (Int) async throws -> Void
    @Published private(set) var sharedPicks = false
    @Published private(set) var matching = 100
    @Published private(set) var pendingMatch: Int?
    private var matchWriter: Task<Bool, Never>?
    private var baseClips: [RecordingClip] = []
    @Published private(set) var previewingID: String?
    @Published var previewFailed = false
    private var previewToken: UUID?
    private static let key = "AgentFlowRecordingSoundSelection"
    private static let legacyPicksKey = "AgentFlowUsePicksAndGongs"
    private static let startKey = "AgentFlowUseStartPicks"
    private static let stopKey = "AgentFlowUseStopPicks"

    // Audio Settings already owns None, built-in and custom. Switching a role off
    // must never erase its list or change what the other two roles play. — GPT-6.3 Astra
    private let recordingSounds: CustomSoundManager
    var startEnabled: Bool {
        get { recordingSounds.isSoundEnabled(for: .start) }
        set { recordingSounds.setEnabled(newValue, for: .start) }
    }
    var stopEnabled: Bool {
        get { recordingSounds.isSoundEnabled(for: .stop) }
        set { recordingSounds.setEnabled(newValue, for: .stop) }
    }
    @Published var useStartPicks: Bool {
        didSet {
            if useStartPicks != oldValue { defaults.set(useStartPicks, forKey: Self.startKey); notify() }
        }
    }
    @Published var useStopPicks: Bool {
        didSet {
            if useStopPicks != oldValue { defaults.set(useStopPicks, forKey: Self.stopKey); notify() }
        }
    }
    @Published private(set) var sendEnabled = false
    @Published private(set) var sendAvailable = false
    private var sendFile: URL? { room?.sounds.appending(path: ".send-mode.json") }
    private var soundsObserver: AnyCancellable?

    /// The hook checks this same file on the next message even if both apps are closed.
    /// Only legacy "follow" reads the old shared choice. Never enable a corrupt mode. — GPT-6.3 Astra
    private func readSendMode() {
        guard let url = sendFile else { sendEnabled = false; return }
        do {
            let info = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            guard info.isSymbolicLink == false, info.isRegularFile == true,
                  (1...64).contains(info.fileSize ?? 0) else { throw CocoaError(.fileReadCorruptFile) }
            let mode = try JSONDecoder().decode(String.self, from: Data(contentsOf: url))
            switch mode {
            case "on": sendEnabled = true
            case "off": sendEnabled = false
            case "follow": sendEnabled = defaults.object(forKey: Self.legacyPicksKey) as? Bool ?? true
            default: sendEnabled = false
            }
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            sendEnabled = defaults.object(forKey: Self.legacyPicksKey) as? Bool ?? true
        } catch { sendEnabled = false }
    }

    func setSendEnabled(_ enabled: Bool) throws {
        guard sendAvailable, let url = sendFile else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(enabled ? "on" : "off").write(to: url, options: .atomic)
        readSendMode()
        guard sendEnabled == enabled else { throw CocoaError(.fileWriteUnknown) }
    }

    private let defaults: UserDefaults
    private let folder: URL
    private let notify: () -> Void
    @Published private(set) var clips: [RecordingClip] = []
    @Published private(set) var selection = RecordingSoundSelection()
    @Published private(set) var issue: String?

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "AgentFlow/Recording Sounds"),
         defaults: UserDefaults = .standard,
         recordingSounds: CustomSoundManager = .shared,
         writeMatch: @escaping (Int) async throws -> Void = SoundMatchingRequest.save,
         gongSource: @escaping () -> GongRoomLibrary? = { nil },
         notify: @escaping () -> Void = {
             NotificationCenter.default.post(name: Notification.Name("CustomSoundsChanged"), object: nil)
         }) {
        self.recordingSounds = recordingSounds
        self.writeMatch = writeMatch
        self.gongSource = gongSource
        self.folder = folder
        self.defaults = defaults
        self.notify = notify
        let legacy = defaults.object(forKey: Self.legacyPicksKey) as? Bool ?? true
        useStartPicks = defaults.object(forKey: Self.startKey) as? Bool ?? legacy
        useStopPicks = defaults.object(forKey: Self.stopKey) as? Bool ?? legacy
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(RecordingSoundSelection.self, from: data),
           (0...1).contains(saved.volume) {
            selection = saved
            selection.start = Set(saved.start.flatMap(RecordingClip.expanded))
            selection.stop = Set(saved.stop.flatMap(RecordingClip.expanded))
        }
        soundsObserver = recordingSounds.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        loadCatalog()
    }

    /// Only a local picker paired with this library opts in. Imported labels on
    /// other Macs remain suggestions until someone chooses Use My Picks. — GPT-6.3 Astra
    private func connectPicker() {
        guard !sharedPicks,
              (try? Data(contentsOf: folder.appending(path: ".shared-picks-v1"))) == Data("1\n".utf8)
        else { return }
        sharedPicks = true
    }

    private var pitchFile: URL? { room?.sounds.appending(path: ".send-pitch.json") }
    private var matchFile: URL? { room?.sounds.appending(path: ".match.json") }
    private var renderedFile: URL { folder.appending(path: ".matched.json") }

    private func sharedSelection(_ labels: [String: Set<String>]) throws -> RecordingSoundSelection {
        var result = selection
        result.start = Set(labels.compactMap { $0.value.contains("start") ? $0.key : nil })
        result.stop = Set(labels.compactMap { $0.value.contains("end") ? $0.key : nil })
        if let pitchFile {
            result.varyPitch = false
            if FileManager.default.fileExists(atPath: pitchFile.path) {
                let info = try pitchFile.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey])
                guard info.isSymbolicLink == false, (1...64).contains(info.fileSize ?? 0) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                result.varyPitch = (try? JSONDecoder().decode(Bool.self, from: Data(contentsOf: pitchFile))) ?? false
            }
        }
        return result
    }

    /// The web picker atomically replaces files. Watch their parent directories,
    /// so a second edit still reaches playback with Settings closed. — GPT-6.3 Astra
    private func observePicker() {
        let assets = room?.folder.appending(path: "assets")
        let paths = [ratingsFile, pitchFile, matchFile, renderedFile, sendFile, room?.pitchSetting,
                     assets?.appending(path: "stars.json"), assets?.appending(path: "rotation.json")].compactMap { $0 }
        guard paths != observedPaths else { return }
        observedPaths = paths
        watches = Set(paths.map { $0.deletingLastPathComponent() }).compactMap { directory in
            SoundDirectoryWatch(directory) { [weak self] in self?.pickerChanged() }
        }
        versions = fileVersions()
    }

    private func fileVersions(_ files: [URL]? = nil) -> [UInt64] {
        (files ?? observedPaths).map { path in
            var info = stat()
            return lstat(path.path, &info) == 0 ? UInt64(info.st_ino) : 0
        }
    }

    private func pickerChanged() {
        let next = fileVersions()
        guard next != versions else { return }
        versions = next
        reload()
    }

    /// A completed loudness render changes samples without changing their URLs.
    /// Rebuild the preloaded players only after the writer finishes. — GPT-6.3 Astra
    private func refreshMatching() {
        guard sharedPicks, let matchFile else { return }
        let amount = (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: matchFile)))?["amount"] ?? 100
        if (0...100).contains(amount), matching != amount { matching = amount }
        if let data = try? Data(contentsOf: renderedFile),
           let receipt = try? JSONDecoder().decode(RenderReceipt.self, from: data),
           receipt.amount == matching, rendered != data {
            rendered = data
        }
    }

    private struct RenderReceipt: Decodable { let amount: Int }

    /// Match loudness already has a local renderer. Send it just the percentage,
    /// never a sound, path or recording. Confirm against the saved setting. — GPT-6.3 Astra
    func setMatching(_ amount: Int) -> Task<Bool, Never> {
        guard sharedPicks, (0...100).contains(amount) else { return Task { false } }
        // Keep the slider at the requested level during a render. A double-click
        // reset or later drag can supersede that write, even back to the old value.
        // Found by Claude Opus 5.6, fixed by GPT-6.3 Astra.
        pendingMatch = amount
        if let matchWriter { return matchWriter }
        let writer = Task<Bool, Never> { @MainActor [self] in
            defer { pendingMatch = nil; matchWriter = nil }
            while let requested = pendingMatch {
                do {
                    try await writeMatch(requested)
                    reload()
                    if requested == pendingMatch { return matching == requested }
                } catch {
                    reload()
                    if requested == pendingMatch { return false }
                }
            }
            return false
        }
        matchWriter = writer
        return writer
    }

    private func editSharedPicks(_ value: RecordingSoundSelection) throws {
        let start = selection.start.symmetricDifference(value.start)
        let end = selection.stop.symmetricDifference(value.stop)
        let changed = start.union(end)
        let pitchChanged = value.varyPitch != selection.varyPitch
        guard !changed.isEmpty || pitchChanged else { return }
        // Each UI operation changes either roles or pitch. Don't partially
        // commit a combined edit across the two independently owned files.
        guard !pitchChanged || changed.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        try withRatingsLock {
            if pitchChanged {
                guard let pitchFile else { throw CocoaError(.fileNoSuchFile) }
                try JSONEncoder().encode(value.varyPitch).write(to: pitchFile, options: .atomic)
                return
            }
            // Merge the touched roles under the web writer's lock. A delayed
            // click must not undo an edit on another row. — GPT-6.3 Astra
            var labels = try ratings()
            for id in changed {
                var tags = labels[id] ?? []
                if start.contains(id) {
                    if value.start.contains(id) { tags.insert("start") } else { tags.remove("start") }
                }
                if end.contains(id) {
                    if value.stop.contains(id) { tags.insert("end") } else { tags.remove("end") }
                }
                if (start.contains(id) && value.start.contains(id)) || (end.contains(id) && value.stop.contains(id)) {
                    tags.remove("unstarred")
                    tags.insert("star")
                } else if !tags.contains("unstarred"), id.hasPrefix("gong_") {
                    tags.insert("star")
                }
                labels[id] = tags
            }
            try JSONEncoder().encode(labels).write(to: ratingsFile, options: .atomic)
        }
    }

    private func file(_ clip: RecordingClip) -> URL {
        paths[clip.id] ?? folder.appendingPathComponent(clip.id + ".wav")
    }

    private func loadShortSounds() -> [RecordingClip] {
        let catalog = folder.appendingPathComponent("library.json")
        guard FileManager.default.fileExists(atPath: catalog.path) else {
            issue = nil
            return []
        }
        do {
            let data = try Data(contentsOf: catalog)
            let all = try JSONDecoder().decode([RecordingClip].self, from: data)
            var seen = Set<String>()
            let available = all.filter { clip in
                guard clip.gongID == nil, !clip.id.isEmpty, clip.id.utf8.count <= 96,
                      clip.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                          || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                      (1...3000).contains(clip.milliseconds),
                      seen.insert(clip.id).inserted else { return false }
                let values = try? file(clip).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                return values?.isRegularFile == true && values?.isSymbolicLink == false
                    && (44...4_194_304).contains(values?.fileSize ?? 0)
            }
            issue = available.count == all.count ? nil : String(localized: "Some sounds are missing or unreadable.")
            return available
        } catch {
            issue = String(localized: "Couldn’t read your sound library.")
            return []
        }
    }

    private var ratingsFile: URL { folder.appending(path: "ratings.json") }

    private func ratings() throws -> [String: Set<String>] {
        if !FileManager.default.fileExists(atPath: ratingsFile.path) {
            if sharedPicks { throw CocoaError(.fileNoSuchFile) }
            return [:]
        }
        guard try ratingsFile.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let saved = try JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: ratingsFile))
        var labels = saved
        for (key, tags) in saved where key.hasPrefix("gong_") && !key.contains(":") {
            labels.removeValue(forKey: key)
            for take in RecordingClip.expanded(key) where labels[take] == nil { labels[take] = tags }
        }
        return labels
    }

    func setMatchGongPitch(_ enabled: Bool) throws {
        guard let room else { throw CocoaError(.fileNoSuchFile) }
        try GongPitch.writeSetting(enabled, to: room.pitchSetting)
        if previewingID?.hasPrefix("gong_") == true { stopPreview() }
        if enabled && pitchIncomplete { pitchRequest = nil }
        reload()
    }

    /// Prepare both choices ahead of playback. An unchanged request must not
    /// requeue itself when the cache publishes, even on a read-only volume.
    private func preparePitch(_ originals: [URL], in directory: URL) {
        let request = PitchRequest(directory: directory, originals: originals, amount: matching,
                                   receipt: rendered, sourceVersions: fileVersions(originals))
        guard request != pitchRequest else { return }
        pitchRequest = request
        pitchJob?.cancel()
        pitchIncomplete = false
        guard let pitch = GongPitch.bundled else { pitchIncomplete = true; return }
        let known = originals.filter { pitch.strikes[$0.deletingPathExtension().lastPathComponent] != nil }
        pitchIncomplete = known.count != originals.count
        guard known.contains(where: { pitch.playback($0) == $0 }) else {
            preparingPitch = false
            return
        }
        preparingPitch = true
        let task = Task.detached(priority: .utility) { pitch.prepare(known, in: directory) }
        pitchJob = Task { [weak self] in
            let complete = await withTaskCancellationHandler {
                await task.value
            } onCancel: { task.cancel() }
            guard !Task.isCancelled, let self, pitchRequest == request else { return }
            preparingPitch = false
            pitchIncomplete = !complete || known.count != originals.count
            reload()
        }
    }

    /// “Separate A and B” applies to preview, favourites, Start, Stop and Codex send.
    /// Long gongs keep their own WAVs and per-take pitch limits. — GPT-6.3 Astra
    private func loadCatalog() {
        paths = [:]
        cents = [:]
        upper = [:]
        var combined = loadShortSounds()
        room = gongSource()
        connectPicker()
        observePicker()
        refreshMatching()
        sendAvailable = false
        readSendMode()
        if let room, let all = try? room.selection(all: true) {
            sendAvailable = room.hasSendIntegration
            matchGongPitch = GongPitch.readSetting(room.pitchSetting)
            preparePitch(all.gongs.flatMap(\.strikes).map { room.sound(for: $0) }, in: room.sounds)
            for index in combined.indices {
                combined[index].codexSend = all.sendKeys.contains("cue:" + combined[index].id)
            }
            for gong in all.gongs {
                let source = [gong.maker, gong.subtitle].compactMap { $0 }.joined(separator: " · ")
                for (index, strike) in gong.strikes.enumerated() {
                    let key = GongRoomLibrary.key(gong.id, hit: index)
                    let id = "gong_" + key
                    let url = room.playbackURL(for: strike, matching: matchGongPitch)
                    paths[id] = url
                    cents[url] = gong.cents
                    upper[url] = strike.upCents
                    let duration = min(60, max(0, strike.duration ?? 0))
                    let selected = all.sendKeys.contains(gong.id) || all.sendKeys.contains(key)
                    combined.append(RecordingClip(id: id, name: index == 0 ? gong.name : gong.name + " V2",
                        source: source, milliseconds: Int(duration * 1000),
                        favourite: all.hasStars && selected, goodStart: false, goodEnd: false,
                        isNew: false, codexSend: selected))
                }
            }
        }
        do {
            let labels = try ratings()
            if sharedPicks {
                let active = try sharedSelection(labels)
                if selection != active {
                    selection = active
                    // Recovery snapshot for older versions. Only the shared files
                    // decide which sounds play while paired. — GPT-6.3 Astra
                    if let data = try? JSONEncoder().encode(active) { defaults.set(data, forKey: Self.key) }
                }
            }
            for index in combined.indices {
                if sharedPicks {
                    combined[index].goodStart = false
                    combined[index].goodEnd = false
                }
                guard let marks = labels[combined[index].id] else { continue }
                if combined[index].gongID == nil {
                    combined[index].favourite = marks.contains("star")
                    combined[index].codex = marks.contains("codex")
                } else {
                    // Older gongs only stored their uses. A deliberate unstar takes precedence.
                    let used = combined[index].codexSend == true || !marks.isDisjoint(with: ["start", "end"])
                    combined[index].favourite = marks.contains("star") || (used && !marks.contains("unstarred"))
                }
                combined[index].goodStart = marks.contains("start")
                combined[index].goodEnd = marks.contains("end")
            }
        } catch { issue = String(localized: "Couldn’t read your sound labels.") }
        baseClips = combined
        sortClips()
    }

    private func sortClips() {
        let ordered = baseClips.sorted { $0.rank(in: selection) < $1.rank(in: selection) }
        if clips != ordered { clips = ordered }
    }

    /// Only “Codex send” edits the shared Gong Room rotation. Choosing any use
    /// adds a favourite. Removing a use leaves the favourite alone. — GPT-6.3 Astra
    func setSend(_ clip: RecordingClip, on: Bool) throws {
        guard let room, sendAvailable, clips.contains(where: { $0.id == clip.id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try editRating(clip) { tags in
            if on { tags.remove("unstarred") }
            if !tags.contains("unstarred") && (on || clip.codexSend == true) { tags.insert("star") }
            try room.setStar(clip.gongID ?? clip.id, to: on, hit: clip.gongHit, cue: clip.gongID == nil)
        }
    }

    func star(_ clip: RecordingClip, on: Bool) throws {
        try editRating(clip) { tags in
            if on {
                tags.insert("star")
                tags.remove("unstarred")
            } else {
                tags.remove("star")
                if clip.gongID != nil { tags.insert("unstarred") }
            }
        }
    }

    private func withRatingsLock(_ action: () throws -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.appending(path: ".ratings.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileWriteUnknown) }
        try action()
    }

    private func editRating(_ clip: RecordingClip, change: (inout Set<String>) throws -> Void) throws {
        try withRatingsLock {
            var values = try ratings()
            var tags = values[clip.id] ?? []
            if values[clip.id] == nil {
                if clip.goodStart { tags.insert("start") }
                if clip.goodEnd { tags.insert("end") }
                if clip.codex == true { tags.insert("codex") }
            }
            try change(&tags)
            values[clip.id] = tags
            try JSONEncoder().encode(values).write(to: ratingsFile, options: .atomic)
        }
        reload()
    }

    func refreshRoomIfNeeded() {
        if room != gongSource() { loadCatalog() }
    }

    func reload() {
        let old = plan
        let previousRender = rendered
        loadCatalog()
        if old != plan || previousRender != rendered { notify() }
    }

    var plan: RecordingSoundPlan {
        RecordingSoundPlan(start: clips.filter { selection.start.contains($0.id) }.map(file),
                           stop: clips.filter { selection.stop.contains($0.id) }.map(file),
                           volume: selection.volume, varyPitch: selection.varyPitch,
                           cents: cents, upper: upper)
    }

    /// Apply the two source choices independently without touching saved selections. — GPT-6.3 Astra
    var activePlan: RecordingSoundPlan {
        var result = plan
        if !useStartPicks { result.start = [] }
        if !useStopPicks { result.stop = [] }
        return result
    }

    /// Ethan wants the original Stop sound even for “Won’t paste” when using the app default.
    /// A saved list can be switched off or empty. Only the active Stop source counts.
    /// Preserve the earlier opening replay for personalised sounds. — GPT-6.3 Astra
    func playClipboardFinish(for recording: URL, hasCapturedAudio: Bool,
                             on engine: SoundPlaybackEngine, startLength: @escaping SoundLengths.Lookup) {
        guard hasCapturedAudio, stopEnabled else { return }
        if recordingSounds.isDefaultSelection(for: .stop), activePlan.stop.isEmpty {
            engine.playStopSound()
        } else if startEnabled {
            engine.playWontPasteSound(for: recording, length: startLength)
        }
    }

    func apply(_ value: RecordingSoundSelection) -> Bool {
        guard (0...1).contains(value.volume),
              let data = try? JSONEncoder().encode(value) else { return false }
        if sharedPicks {
            do { try editSharedPicks(value) }
            catch { reload(); return false }
            let previousVolume = selection.volume
            selection.volume = value.volume
            loadCatalog()
            guard let snapshot = try? JSONEncoder().encode(selection) else { return false }
            defaults.set(snapshot, forKey: Self.key)
            if defaults.data(forKey: Self.key) != snapshot {
                selection.volume = previousVolume
                notify()
                return false
            }
            notify()
            return true
        }
        defaults.set(data, forKey: Self.key)
        guard defaults.data(forKey: Self.key) == data else { return false }
        selection = value
        sortClips()
        notify()
        return true
    }

    /// Each row is a single sound. Starting another preview interrupts this one.
    /// A late delegate callback cannot clear a newer preview of the same row. — GPT-6.3 Astra
    func preview(_ clip: RecordingClip) {
        if previewingID == clip.id { stopPreview(); return }
        guard clips.contains(clip) else { return }
        let url = file(clip)
        let token = UUID()
        previewToken = token
        previewingID = clip.id
        previewFailed = false
        SoundManager.shared.previewRecordingSound(url, selection: selection, gongCents: cents[url],
                                                  upper: upper[url]) { [weak self] success in
            guard let self, self.previewToken == token else { return }
            self.previewToken = nil
            self.previewingID = nil
            self.previewFailed = !success
        }
    }

    func stopPreview() {
        guard previewToken != nil else { return }
        previewToken = nil
        previewingID = nil
        SoundManager.shared.stopSoundPreview()
    }
}

/// Only touched on the existing playback queue. Prepare one player for each
/// role ahead of time so a microphone start never waits for disk or decoding.
final class RecordingSoundPlayer: NSObject, AVAudioPlayerDelegate {
    private struct Hit {
        let url: URL
        let player: AVAudioPlayer
        let length: SoundLength?
    }
    private var startLength: SoundLength?
    private var plan: RecordingSoundPlan?
    private var loaded: [Bool: Hit] = [:]
    private var last: [Bool: URL] = [:]
    // Stop follows the previous transcription. It can arrive just after Start
    // for the next recording. Give each its own voice, bounded to one per role.
    private var playing: [Bool: AVAudioPlayer] = [:]
    private var preview: AVAudioPlayer?
    private var previewEnded: ((Bool) -> Void)?
    private let queue: DispatchQueue
    private let ring: (AVAudioPlayer) -> Bool

    init(queue: DispatchQueue = .main, ring: @escaping (AVAudioPlayer) -> Bool) {
        self.queue = queue
        self.ring = ring
    }

    func prepare(_ next: RecordingSoundPlan?, startLength: SoundLength? = nil) {
        plan = next
        self.startLength = startLength
        loaded.removeAll()
        for start in [true, false] { prepareNext(start: start) }
    }

    /// A finished recording can change how long the next start should be. Fit it now, so
    /// pressing record still plays something ready. — Claude Opus 5.6
    func prepareStart(length: SoundLength?) {
        guard length != startLength else { return }
        startLength = length
        prepareNext(start: true)
    }

    private func prepareNext(start: Bool) {
        guard let plan, plan.volume > 0 else { return }
        let urls = start ? plan.start : plan.stop
        let previous = last[start]
        // Always try a new sound before repeating, even if one file is damaged.
        for url in urls.shuffled().sorted(by: { $0 != previous && $1 == previous }) {
            let length = start ? startLength : nil
            if let player = load(url, volume: plan.volume, varyPitch: plan.varyPitch, gongCents: plan.cents[url],
                                 upper: plan.upper[url], start: start, length: length) {
                loaded[start] = Hit(url: url, player: player, length: length)
                return
            }
        }
    }

    private func load(_ url: URL, volume: Double, varyPitch: Bool, gongCents: Int?, upper: Int? = nil,
                      start: Bool = false, length: SoundLength? = nil) -> AVAudioPlayer? {
        let shape = gongCents == nil ? SoundShaper.Shape.cue : .gong(most: start ? GongRoomPlayer.startLimit : .infinity)
        let shaped = length.flatMap { try? SoundShaper.wav(from: url, as: shape, for: $0) }
        guard let wav = shaped ?? (try? Data(contentsOf: url)) else { return nil }
        var audio = wav
        if varyPitch && !(gongCents != nil && GongPitch.isMatched(url)) {
            var generator = SystemRandomNumberGenerator()
            let cents = GongTuning.variation(limit: gongCents ?? 25, upper: upper, using: &generator)
            audio = GongTuning.retuned(wav, cents: cents) ?? wav
        }
        guard let player = try? AVAudioPlayer(data: audio), player.duration <= (gongCents == nil ? 3.1 : 30) else { return nil }
        player.volume = Float(volume)
        player.prepareToPlay()
        return player
    }

    func audition(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?, upper: Int? = nil,
                  ended: @escaping (Bool) -> Void = { _ in }) {
        stopPreview()
        guard let sound = load(url, volume: selection.volume, varyPitch: selection.varyPitch,
                               gongCents: gongCents, upper: upper) else { ended(false); return }
        preview = sound
        previewEnded = ended
        sound.delegate = self
        if !ring(sound) { stopPreview(false) }
    }

    func stopPreview(_ success: Bool = true) {
        preview?.delegate = nil
        preview?.stop()
        preview = nil
        let ended = previewEnded
        previewEnded = nil
        ended?(success)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        queue.async { [weak self] in
            guard let self, self.preview === player else { return }
            self.stopPreview(flag)
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    enum Outcome { case unselected, silent, accepted, unavailable }

    private(set) var openingNeedsFade = false
    var openingPlayer: AVAudioPlayer? { playing[true] }
    func playingDuration(start: Bool) -> TimeInterval? { playing[start]?.duration }

    func fadeLongSound(start: Bool) {
        // Let short effects finish. Fade a long gong under the next cue
        // instead of letting its tail carry through the next dictation.
        if let other = playing[start], other.duration > 3.1, other.isPlaying {
            other.setVolume(0, fadeDuration: 0.25)
            queue.asyncAfter(deadline: .now() + 0.27) { [weak other] in other?.stop() }
        }
    }

    func play(start: Bool, length: SoundLength? = nil) -> Outcome {
        guard let plan, !(start ? plan.start : plan.stop).isEmpty else { return .unselected }
        if plan.volume == 0 { return .silent }
        defer { prepareNext(start: start) }
        guard let hit = loaded.removeValue(forKey: start) else { return .unavailable }
        // A stop only learns how long you spoke now. Fit the same sound, and if that fails
        // play the one already loaded. Only one of them ever reaches the speaker.
        // — Claude Opus 5.6
        var player = hit.player
        if hit.length != length,
           let fitted = load(hit.url, volume: plan.volume, varyPitch: plan.varyPitch, gongCents: plan.cents[hit.url],
                             upper: plan.upper[hit.url],
                             start: start, length: length) {
            player = fitted
        }
        guard ring(player) else { return .unavailable }
        playing.updateValue(player, forKey: start)?.stop()
        last[start] = hit.url
        fadeLongSound(start: !start)
        if start {
            openingNeedsFade = plan.cents[hit.url] != nil && GongRoomPlayer.needsStartFade(player, length: length)
        }
        if start && openingNeedsFade {
            queue.asyncAfter(deadline: .now() + GongRoomPlayer.startRing) { [weak self, weak player] in
                guard let self, let player, self.playing[start] === player, player.isPlaying else { return }
                player.setVolume(0, fadeDuration: GongRoomPlayer.startFade)
                self.queue.asyncAfter(deadline: .now() + GongRoomPlayer.startFade) { [weak player] in player?.stop() }
            }
        }
        return .accepted
    }
}
