import Foundation
import SwiftData

/// How message length sets sound length. Gong Room owns the numbers in `length.json`,
/// so Codex sends and recordings can't drift apart. — Claude Opus 5.6
struct SoundLengthPolicy: Decodable, Equatable, Sendable {
    struct Gong: Decodable, Equatable, Sendable { let shortest, share: Double }
    struct Cue: Decodable, Equatable, Sendable { let shortest, longest, limit: Double }
    struct Starting: Decodable, Equatable, Sendable { let seconds: [Double] }

    let history: Int
    let recent: Int
    let fade: Double
    let gong: Gong
    let cue: Cue
    /// General guesses for a new user. They matter less with each recording.
    let starting: Starting

    /// This file can be edited by hand. A slip in it must cost the matching, not a
    /// recording or the app. — Claude Opus 5.6
    var isUsable: Bool {
        history > 0 && recent > 0 && (0...1).contains(fade) && gong.shortest > 0 && gong.share > 0
            && (0.1...1).contains(cue.shortest) && (1...4).contains(cue.longest) && cue.limit > 0
    }
}

/// One recording's place among recent ones, from 0 for the shortest to 1 for the longest.
///
/// Ethan asked for “long messages get long gong sounds”. A place survives one enormous
/// recording. Raw seconds would let it flatten every other sound. — Claude Opus 5.6
struct SoundLength: Equatable, Sendable {
    let policy: SoundLengthPolicy
    let place: Double

    init(policy: SoundLengthPolicy, place: Double) {
        self.policy = policy
        self.place = place
    }

    init(policy: SoundLengthPolicy, seconds: Double, among recordings: [Double]) {
        let known = policy.starting.seconds + recordings.suffix(policy.history)
        let shorter = known.reduce(0.0) { $0 + ($1 < seconds ? 1 : $1 == seconds ? 0.5 : 0) }
        self.init(policy: policy, place: known.isEmpty ? 0.5 : shorter / Double(known.count))
    }

    /// Seconds to ring and how many of those fade out. A gong never plays past its own
    /// ending, so nil means it already fits. — Claude Opus 5.6
    func gong(natural: Double, most: Double = .infinity) -> (seconds: Double, fade: Double)? {
        let longest = min(natural, most)
        let shortest = min(policy.gong.shortest, policy.gong.share * natural, longest)
        guard shortest > 0 else { return nil }
        let seconds = shortest * pow(longest / shortest, place)
        let fade = min(policy.fade * seconds, natural - seconds)
        return fade > 0.02 ? (seconds, fade) : nil
    }

    /// Seconds a short sound should take. The middle of the range is close to its
    /// original length, so a typical recording sounds the way it always has. — Claude Opus 5.6
    func cue(natural: Double) -> Double {
        let shortest = policy.cue.shortest * natural
        let longest = max(natural, min(policy.cue.longest * natural, policy.cue.limit))
        guard shortest > 0 else { return natural }
        return shortest * pow(longest / shortest, place)
    }
}

/// Knows how long your recordings usually are and owns the switch for matching them.
///
/// Only each recording's number of seconds is used, from the history behind Dashboard.
/// Its word counts include attached context, so they can't stand in for what you said.
/// — Claude Opus 5.6
@MainActor
final class SoundLengths: ObservableObject {
    static let shared = SoundLengths(folder: {
        GongRoomExtension.shared.library?.folder
            ?? URL.applicationSupportDirectory.appending(path: "AgentFlow/Gong Room")
    })
    /// Runs on the playback queue, like the stars, so neither a start nor a stop waits for
    /// a file and a change made in Gong Room reaches the very next sound. — Claude Opus 5.6
    typealias Lookup = @Sendable () -> SoundLength?

    @Published private(set) var isOn = true
    private var recordings: [Double] = []
    private let folder: () -> URL
    private let bundled: URL?
    private let changed: () -> Void

    init(folder: @escaping () -> URL,
         bundled: URL? = Bundle.main.url(forResource: "GongRoomLength", withExtension: "json"),
         changed: @escaping () -> Void = {
             NotificationCenter.default.post(name: Notification.Name("CustomSoundsChanged"), object: nil)
         }) {
        self.folder = folder
        self.bundled = bundled
        self.changed = changed
        refresh()
    }

    /// Nobody knows how long a recording will be when it starts. This uses the middle of
    /// your last few, so starts follow how you've been speaking lately. — Claude Opus 5.6
    var start: Lookup {
        let files = files, recordings = recordings
        return {
            guard let policy = files.policy() else { return nil }
            let recent = recordings.suffix(policy.recent).sorted()
            guard !recent.isEmpty else { return SoundLength(policy: policy, place: 0.5) }
            return SoundLength(policy: policy, seconds: recent[recent.count / 2], among: recordings)
        }
    }

    /// Previews and failed transcriptions have no length, so they play in full. — Claude Opus 5.6
    func stop(after seconds: TimeInterval) -> Lookup {
        guard seconds > 0 else { return { nil } }
        let files = files, recordings = recordings
        return { files.policy().map { SoundLength(policy: $0, seconds: seconds, among: recordings) } }
    }

    func remember(_ seconds: TimeInterval) {
        guard seconds > 0 else { return }
        recordings.append(seconds)
    }

    /// Reads your recent recordings once at launch, away from the main thread. — Claude Opus 5.6
    func load(from container: ModelContainer) async {
        guard let limit = files.numbers()?.history else { return }
        let found = await Task.detached(priority: .utility) { () -> [Double] in
            var query = FetchDescriptor<SessionMetric>(
                predicate: #Predicate { $0.audioDuration > 0 },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
            query.fetchLimit = limit
            query.propertiesToFetch = [\.audioDuration]
            return ((try? ModelContext(container).fetch(query)) ?? []).reversed().map(\.audioDuration)
        }.value
        guard !found.isEmpty else { return }
        recordings = found
        changed()
    }

    func refresh() {
        let value = files.isOn
        if value != isOn { isOn = value }
    }

    /// False if the choice couldn't be saved. — Claude Opus 5.6
    func setOn(_ value: Bool) -> Bool {
        do {
            let choice = files.choice
            try FileManager.default.createDirectory(at: choice.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(["match": value]).write(to: choice, options: .atomic)
        } catch {
            return false
        }
        isOn = value
        changed()
        return true
    }

    private var files: Files {
        let assets = folder().appending(path: "assets")
        return Files(choice: assets.appending(path: "length-choice.json"),
                     policies: [assets.appending(path: "length.json"), bundled].compactMap { $0 })
    }

    private struct Files: Sendable {
        /// Shared with the Gong Room page and the Codex send hook, beside the stars.
        let choice: URL
        /// An installed Gong Room comes first. The app's own copy covers everyone else.
        let policies: [URL]

        var isOn: Bool {
            let saved = (try? Data(contentsOf: choice)).flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) }
            return saved?["match"] ?? true
        }

        func policy() -> SoundLengthPolicy? { isOn ? numbers() : nil }

        func numbers() -> SoundLengthPolicy? {
            policies.lazy.compactMap { try? Data(contentsOf: $0) }
                .compactMap { try? JSONDecoder().decode(SoundLengthPolicy.self, from: $0) }
                .first(where: \.isUsable)
        }
    }
}
