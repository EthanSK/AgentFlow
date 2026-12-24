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
    let favourite: Bool
    let goodStart: Bool
    let goodEnd: Bool
    let isNew: Bool
}

struct RecordingSoundSelection: Codable, Equatable, Sendable {
    var start: Set<String> = []
    var stop: Set<String> = []
    var varyPitch = true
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
}

@MainActor
final class RecordingSoundLibrary: ObservableObject {
    static let shared = RecordingSoundLibrary()
    private static let key = "AgentFlowRecordingSoundSelection"
    private let defaults: UserDefaults
    private let folder: URL
    private let notify: () -> Void
    @Published private(set) var clips: [RecordingClip] = []
    @Published private(set) var selection = RecordingSoundSelection()
    @Published private(set) var issue: String?

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "AgentFlow/Recording Sounds"),
         defaults: UserDefaults = .standard,
         notify: @escaping () -> Void = {
             NotificationCenter.default.post(name: Notification.Name("CustomSoundsChanged"), object: nil)
         }) {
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
        folder.appendingPathComponent(clip.id + ".wav")
    }

    private func loadCatalog() {
        let catalog = folder.appendingPathComponent("library.json")
        guard FileManager.default.fileExists(atPath: catalog.path) else {
            clips = []
            issue = nil
            return
        }
        do {
            let data = try Data(contentsOf: catalog)
            let all = try JSONDecoder().decode([RecordingClip].self, from: data)
            var seen = Set<String>()
            let available = all.filter { clip in
                guard !clip.id.isEmpty, clip.id.utf8.count <= 96,
                      clip.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                          || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                      (1...3000).contains(clip.milliseconds),
                      seen.insert(clip.id).inserted else { return false }
                let values = try? file(clip).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                return values?.isRegularFile == true && values?.isSymbolicLink == false
                    && (44...4_194_304).contains(values?.fileSize ?? 0)
            }
            clips = available.sorted { $0.favourite && !$1.favourite }
            issue = available.count == all.count ? nil : String(localized: "Some sounds are missing or unreadable.")
        } catch {
            clips = []
            issue = String(localized: "Couldn’t read your sound library.")
        }
    }

    func reload() {
        let old = plan
        loadCatalog()
        if old != plan { notify() }
    }

    var plan: RecordingSoundPlan {
        RecordingSoundPlan(start: clips.filter { selection.start.contains($0.id) }.map(file),
                           stop: clips.filter { selection.stop.contains($0.id) }.map(file),
                           volume: selection.volume, varyPitch: selection.varyPitch)
    }

    func apply(_ value: RecordingSoundSelection) -> Bool {
        guard (0...1).contains(value.volume),
              let data = try? JSONEncoder().encode(value) else { return false }
        defaults.set(data, forKey: Self.key)
        guard defaults.data(forKey: Self.key) == data else { return false }
        selection = value
        notify()
        return true
    }

    func preview(_ clip: RecordingClip) {
        guard clips.contains(clip) else { return }
        SoundManager.shared.previewRecordingSound(file(clip), selection: selection)
    }
}

/// Only touched on the existing playback queue. Prepare one player for each
/// role ahead of time so a microphone start never waits for disk or decoding.
final class RecordingSoundPlayer {
    private struct Hit {
        let url: URL
        let player: AVAudioPlayer
    }
    private var plan: RecordingSoundPlan?
    private var loaded: [Bool: Hit] = [:]
    private var last: [Bool: URL] = [:]
    private var playing: AVAudioPlayer?
    private var preview: AVAudioPlayer?
    private let ring: (AVAudioPlayer) -> Bool

    init(ring: @escaping (AVAudioPlayer) -> Bool) { self.ring = ring }

    func prepare(_ next: RecordingSoundPlan?) {
        plan = next
        loaded.removeAll()
        for start in [true, false] { prepareNext(start: start) }
    }

    private func prepareNext(start: Bool) {
        guard let plan, plan.volume > 0 else { return }
        let urls = start ? plan.start : plan.stop
        let previous = last[start]
        // Always try a new sound before repeating, even if one file is damaged.
        for url in urls.shuffled().sorted(by: { $0 != previous && $1 == previous }) {
            if let player = load(url, volume: plan.volume, varyPitch: plan.varyPitch) {
                loaded[start] = Hit(url: url, player: player)
                return
            }
        }
    }

    private func load(_ url: URL, volume: Double, varyPitch: Bool) -> AVAudioPlayer? {
        guard let wav = try? Data(contentsOf: url) else { return nil }
        let cents = Int.random(in: 3...25) * (Bool.random() ? 1 : -1)
        let audio = varyPitch ? GongTuning.retuned(wav, cents: cents) ?? wav : wav
        guard let player = try? AVAudioPlayer(data: audio), player.duration <= 3.1 else { return nil }
        player.volume = Float(volume)
        player.prepareToPlay()
        return player
    }

    func audition(_ url: URL, selection: RecordingSoundSelection) {
        preview?.stop()
        preview = load(url, volume: selection.volume, varyPitch: selection.varyPitch)
        if let preview { _ = ring(preview) }
    }

    func play(start: Bool) -> Bool {
        guard let plan, !(start ? plan.start : plan.stop).isEmpty else { return false }
        if plan.volume == 0 { return true }
        guard let hit = loaded.removeValue(forKey: start) else { return false }
        preview?.stop()
        playing?.stop()
        let played = ring(hit.player)
        if played {
            playing = hit.player
            last[start] = hit.url
        }
        prepareNext(start: start)
        return played
    }
}
