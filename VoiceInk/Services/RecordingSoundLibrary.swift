import Foundation
import Combine
@preconcurrency import AVFoundation

/// Imported stars and “Good start” / “Good end” are suggestions. Only the picker
/// changes what plays. A library refresh must never undo manual Start or Stop edits.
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

    var gongID: String? { id.hasPrefix("gong_") ? String(id.dropFirst(5)) : nil }

    /// Ethan's “starred and have a checkbox ticked” come first, then the whole Gong Room.
    /// A star on its own stays at the bottom, even when the list reloads. — GPT-6.3 Astra
    func rank(in chosen: RecordingSoundSelection) -> Int {
        if gongID != nil { return favourite ? 1 : 2 }
        if !favourite { return 3 }
        return goodStart || goodEnd || codex == true || chosen.start.contains(id) || chosen.stop.contains(id) ? 0 : 4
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
    let start: [URL]
    let stop: [URL]
    let volume: Double
    let varyPitch: Bool
    var alternate: [URL: URL] = [:]
    var cents: [URL: Int] = [:]
}

@MainActor
final class RecordingSoundLibrary: ObservableObject {
    static let shared = RecordingSoundLibrary(gongSource: { GongRoomExtension.shared.library })
    private let gongSource: () -> GongRoomLibrary?
    private var paths: [String: URL] = [:]
    private var alternate: [URL: URL] = [:]
    private var cents: [URL: Int] = [:]
    private var room: GongRoomLibrary?
    private var baseClips: [RecordingClip] = []
    private var lastPreview: [URL: URL] = [:]
    @Published private(set) var comparison: (id: String, strike: GongPreviewStrike)?
    @Published var previewFailed = false
    private var comparisonID: UUID?
    private static let key = "AgentFlowRecordingSoundSelection"
    private let defaults: UserDefaults
    private let folder: URL
    private let notify: () -> Void
    @Published private(set) var clips: [RecordingClip] = []
    @Published private(set) var selection = RecordingSoundSelection()
    @Published private(set) var issue: String?

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "AgentFlow/Recording Sounds"),
         defaults: UserDefaults = .standard,
         gongSource: @escaping () -> GongRoomLibrary? = { nil },
         notify: @escaping () -> Void = {
             NotificationCenter.default.post(name: Notification.Name("CustomSoundsChanged"), object: nil)
         }) {
        self.gongSource = gongSource
        self.folder = folder
        self.defaults = defaults
        self.notify = notify
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(RecordingSoundSelection.self, from: data),
           (0...1).contains(saved.volume) {
            selection = saved
        }
        loadCatalog()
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
        guard FileManager.default.fileExists(atPath: ratingsFile.path) else { return [:] }
        return try JSONDecoder().decode([String: Set<String>].self, from: Data(contentsOf: ratingsFile))
    }

    /// Keep both gong takes under one namespaced ID. “N01” already names a short cue.
    /// Never send a ten-second strike through the three-second user WAV importer. — GPT-6.3 Astra
    private func loadCatalog() {
        paths = [:]
        alternate = [:]
        cents = [:]
        var combined = loadShortSounds()
        room = gongSource()
        if let room, let all = try? room.selection(all: true), let chosen = try? room.selection() {
            let shared = Set(chosen.gongs.map(\.id))
            for gong in all.gongs {
                let id = "gong_" + gong.id
                let first = room.sound(for: gong.strikes[0])
                let second = room.sound(for: gong.strikes[1])
                paths[id] = first
                alternate[first] = second
                cents[first] = gong.cents
                let source = ["Gong Room", gong.maker, gong.subtitle].compactMap { $0 }.joined(separator: " · ")
                let duration = min(60, max(0, gong.strikes[0].duration ?? 0))
                combined.append(RecordingClip(id: id, name: gong.name, source: source,
                    milliseconds: Int(duration * 1000), favourite: chosen.hasStars && shared.contains(gong.id),
                    goodStart: false, goodEnd: false, isNew: false,
                    codexSend: chosen.hasStars && shared.contains(gong.id)))
            }
        }
        do {
            let labels = try ratings()
            for index in combined.indices {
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
        guard let id = clip.gongID, let room else { throw CocoaError(.fileNoSuchFile) }
        try editRating(clip) { tags in
            if on { tags.remove("unstarred") }
            if !tags.contains("unstarred") && (on || clip.codexSend == true) { tags.insert("star") }
            try room.setStar(id, to: on)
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

    private func editRating(_ clip: RecordingClip, change: (inout Set<String>) throws -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.appending(path: ".ratings.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileWriteUnknown) }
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
        reload()
    }

    func refreshRoomIfNeeded() {
        if room != gongSource() { loadCatalog() }
    }

    func reload() {
        let old = plan
        loadCatalog()
        if old != plan { notify() }
    }

    var plan: RecordingSoundPlan {
        RecordingSoundPlan(start: clips.filter { selection.start.contains($0.id) }.map(file),
                           stop: clips.filter { selection.stop.contains($0.id) }.map(file),
                           volume: selection.volume, varyPitch: selection.varyPitch,
                           alternate: alternate, cents: cents)
    }

    func apply(_ value: RecordingSoundSelection) -> Bool {
        guard (0...1).contains(value.volume),
              let data = try? JSONEncoder().encode(value) else { return false }
        defaults.set(data, forKey: Self.key)
        guard defaults.data(forKey: Self.key) == data else { return false }
        selection = value
        sortClips()
        notify()
        return true
    }

    func preview(_ clip: RecordingClip) {
        guard clips.contains(clip) else { return }
        stopComparison()
        let first = file(clip)
        let url = lastPreview[first] == first ? (alternate[first] ?? first) : first
        lastPreview[first] = url
        SoundManager.shared.previewRecordingSound(url, selection: selection, gongCents: cents[first])
    }

    /// “Play all variations on each row” compares the two original strikes. Leave the
    /// next single preview and the recording and send rotations alone. — GPT-6.3 Astra
    func compare(_ clip: RecordingClip) {
        if comparison?.id == clip.id { stopComparison(); return }
        let first = file(clip)
        guard clips.contains(clip), let second = alternate[first], let limit = cents[first] else { return }
        let token = UUID()
        comparisonID = token
        comparison = (clip.id, .first)
        SoundManager.shared.compareStrikes(first, second, volume: selection.volume, cents: limit) { [weak self] event in
            guard let self, self.comparisonID == token else { return }
            switch event {
            case .second: self.comparison = (clip.id, .second)
            case .finished, .failed:
                self.comparisonID = nil
                self.comparison = nil
                if event == .failed { self.previewFailed = true }
            }
        }
    }

    func stopComparison() {
        guard comparisonID != nil else { return }
        comparisonID = nil
        comparison = nil
        SoundManager.shared.stopSoundPreview()
    }
}

enum GongPreviewStrike { case first, second }
enum GongPreviewEvent: Sendable { case second, finished, failed }

/// Only touched on the existing playback queue. Prepare one player for each
/// role ahead of time so a microphone start never waits for disk or decoding.
final class RecordingSoundPlayer: NSObject, AVAudioPlayerDelegate {
    private struct Hit {
        let url: URL
        let take: URL
        let player: AVAudioPlayer
        let length: SoundLength?
    }
    private var startLength: SoundLength?
    private var lastTake: [URL: URL] = [:]
    private var plan: RecordingSoundPlan?
    private var loaded: [Bool: Hit] = [:]
    private var last: [Bool: URL] = [:]
    // Stop follows the previous transcription. It can arrive just after Start
    // for the next recording. Give each its own voice, bounded to one per role.
    private var playing: [Bool: AVAudioPlayer] = [:]
    private var preview: AVAudioPlayer?
    private var nextPreview: AVAudioPlayer?
    private var onComparison: ((GongPreviewEvent) -> Void)?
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
            var takes = [url]
            if let other = plan.alternate[url] {
                takes.append(other)
                if lastTake[url] == url || (lastTake[url] == nil && Bool.random()) { takes.reverse() }
            }
            for take in takes {
                let length = start ? startLength : nil
                if let player = load(take, volume: plan.volume, varyPitch: plan.varyPitch, gongCents: plan.cents[url],
                                     start: start, length: length) {
                    loaded[start] = Hit(url: url, take: take, player: player, length: length)
                    return
                }
            }
        }
    }

    private func load(_ url: URL, volume: Double, varyPitch: Bool, gongCents: Int?,
                      start: Bool = false, length: SoundLength? = nil) -> AVAudioPlayer? {
        let shape = gongCents == nil ? SoundShaper.Shape.cue : .gong(most: start ? GongRoomPlayer.startLimit : .infinity)
        let shaped = length.flatMap { try? SoundShaper.wav(from: url, as: shape, for: $0) }
        guard let wav = shaped ?? (try? Data(contentsOf: url)) else { return nil }
        let cents = Int.random(in: 2...(gongCents ?? 25)) * (Bool.random() ? 1 : -1)
        let audio = varyPitch ? GongTuning.retuned(wav, cents: cents) ?? wav : wav
        guard let player = try? AVAudioPlayer(data: audio), player.duration <= (gongCents == nil ? 3.1 : 30) else { return nil }
        player.volume = Float(volume)
        player.prepareToPlay()
        return player
    }

    func audition(_ url: URL, selection: RecordingSoundSelection, gongCents: Int?) {
        stopPreview()
        preview = load(url, volume: selection.volume, varyPitch: selection.varyPitch, gongCents: gongCents)
        if let preview { _ = ring(preview) }
    }

    func compare(_ first: URL, _ second: URL, volume: Double, cents: Int,
                 change: @escaping (GongPreviewEvent) -> Void) {
        stopPreview()
        guard let a = load(first, volume: volume, varyPitch: false, gongCents: cents),
              let b = load(second, volume: volume, varyPitch: false, gongCents: cents) else {
            change(.failed)
            return
        }
        onComparison = change
        nextPreview = b
        preview = a
        a.delegate = self
        if !ring(a) { stopPreview(.failed) }
    }

    func stopPreview(_ event: GongPreviewEvent = .finished) {
        preview?.delegate = nil
        preview?.stop()
        preview = nil
        nextPreview = nil
        let notify = onComparison
        onComparison = nil
        notify?(event)
    }

    /// Wait for the actual end of A. A late callback from a stopped or replaced
    /// preview must never start B over another sound. — GPT-6.3 Astra
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        queue.async { [weak self] in
            guard let self, self.preview === player, self.onComparison != nil else { return }
            guard flag else { self.stopPreview(.failed); return }
            guard let next = self.nextPreview else { self.stopPreview(); return }
            player.delegate = nil
            self.nextPreview = nil
            self.preview = next
            next.delegate = self
            guard self.ring(next) else { self.stopPreview(.failed); return }
            self.onComparison?(.second)
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    enum Outcome { case unselected, silent, accepted, unavailable }

    func playingDuration(start: Bool) -> TimeInterval? { playing[start]?.duration }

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
           let fitted = load(hit.take, volume: plan.volume, varyPitch: plan.varyPitch, gongCents: plan.cents[hit.url],
                             start: start, length: length) {
            player = fitted
        }
        guard ring(player) else { return .unavailable }
        playing.updateValue(player, forKey: start)?.stop()
        last[start] = hit.url
        lastTake[hit.url] = hit.take
        // Let short effects finish. Fade a long gong under the next cue
        // instead of letting its tail carry through the next dictation.
        if let other = playing[!start], other.duration > 3.1, other.isPlaying {
            other.setVolume(0, fadeDuration: 0.25)
            queue.asyncAfter(deadline: .now() + 0.27) { [weak other] in other?.stop() }
        }
        if start && plan.alternate[hit.url] != nil && GongRoomPlayer.needsStartFade(player, length: length) {
            queue.asyncAfter(deadline: .now() + GongRoomPlayer.startRing) { [weak self, weak player] in
                guard let self, let player, self.playing[start] === player, player.isPlaying else { return }
                player.setVolume(0, fadeDuration: GongRoomPlayer.startFade)
                self.queue.asyncAfter(deadline: .now() + GongRoomPlayer.startFade) { [weak player] in player?.stop() }
            }
        }
        return .accepted
    }
}
