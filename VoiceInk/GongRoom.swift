import Foundation

/// An installed Gong Room, read without running any of its scripts.
///
/// Ethan asked for “a random gong for start and stop”. The Gong Room skill already
/// owns the catalogue, the stars and the unpacked sounds, so Agent Flow reads them
/// directly. A second list of stars would drift from the shared choices,
/// so the two pickers share one file lock. — Claude Opus 5.6
struct GongRoomLibrary: Equatable, Sendable {
    /// The skill folder, with `rotation.json` and `stars.json` in `assets`. — Claude Opus 5.6
    let folder: URL
    /// The WAVs that Gong Room's `room.py` unpacks for Codex sends. — Claude Opus 5.6
    let sounds: URL

    /// The offline pack contains audio, but cannot start a Codex hook. — GPT-6.3 Astra
    var hasSendIntegration: Bool {
        let hook = sounds.deletingLastPathComponent().appending(path: "send_sound.py")
        return FileManager.default.isReadableFile(atPath: hook.path)
    }

    /// One gong with two variations, so the same strike never repeats. — Claude Opus 5.6
    struct Gong: Decodable, Equatable, Sendable {
        struct Hit: Decodable, Equatable, Sendable {
            let file: String
            let duration: Double?
            let upCents: Int?
        }
        let subtitle: String?
        let maker: String?

        let id: String
        let name: String
        /// How far the pitch may drift each way, in hundredths of a semitone. — Claude Opus 5.6
        let cents: Int
        let strikes: [Hit]

        fileprivate var isPlayable: Bool {
            (2...30).contains(cents) && strikes.count == 2
                && strikes.allSatisfy { !$0.file.isEmpty && !$0.file.contains("/") }
        }
    }

    struct Selection: Equatable, Sendable {
        let gongs: [Gong]
        let total: Int
        let volume: Float
        /// False until the first star, when Gong Room plays its starting set. — Claude Opus 5.6
        let hasStars: Bool
        let sendKeys: Set<String>
    }

    /// Reads the current stars every time, so starring a gong changes the next
    /// recording without a restart. An empty list means Ethan cleared every star
    /// and wants silence. A missing list means he hasn't picked any yet. These
    /// match Gong Room's own send hook. — Claude Opus 5.6
    func selection(all: Bool = false) throws -> Selection {
        let assets = folder.appending(path: "assets")
        let catalogue = try JSONDecoder().decode(
            Catalogue.self, from: Data(contentsOf: assets.appending(path: "rotation.json")))
        guard catalogue.volume > 0, catalogue.volume <= 1, !catalogue.tracks.isEmpty,
              Set(catalogue.tracks.map(\.id)).count == catalogue.tracks.count,
              catalogue.tracks.allSatisfy(\.isPlayable) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let stars = try Self.stars(in: assets)
        let keys = Set(stars ?? catalogue.defaults ?? catalogue.tracks.map(\.id))
        var gongs = catalogue.tracks
        if !all {
            gongs = gongs.compactMap { gong in
                if keys.contains(gong.id) { return gong }
                let hits = gong.strikes.indices.filter { keys.contains(Self.key(gong.id, hit: $0)) }
                guard let hit = hits.first else { return nil }
                if hits.count == 2 { return gong }
                // A legacy random-gong preview must never substitute a deselected strike.
                return Gong(subtitle: gong.subtitle, maker: gong.maker, id: gong.id, name: gong.name,
                            cents: gong.cents, strikes: [gong.strikes[hit], gong.strikes[hit]])
            }
        }
        return Selection(gongs: gongs, total: catalogue.tracks.count,
                         volume: catalogue.volume, hasStars: stars != nil, sendKeys: keys)
    }

    /// Bare IDs still mean both recordings. The first edit to one splits only that pair.
    /// Agent Flow and the Codex hook both read this same selection. — GPT-6.3 Astra
    static func key(_ gong: String, hit: Int) -> String { gong + (hit == 0 ? ":A" : ":B") }

    func sound(for hit: Gong.Hit) -> URL {
        sounds.appending(path: hit.file + ".wav")
    }

    /// Keep the switch beside the shared bank, or above the versioned WAV
    /// folder for the offline pack so a pack update preserves the choice.
    var pitchSetting: URL {
        let parent = sounds.deletingLastPathComponent()
        let root = parent.standardizedFileURL.path == folder.standardizedFileURL.path ? folder : sounds
        return root.appending(path: ".match-gong-pitch.json")
    }

    func playbackURL(for hit: Gong.Hit, matching: Bool? = nil) -> URL {
        let original = sound(for: hit)
        guard matching ?? GongPitch.readSetting(pitchSetting) else { return original }
        return GongPitch.bundled?.playback(original) ?? original
    }

    /// Looks in the folder someone chose, then where Codex, shared agent skills and
    /// Claude Code keep theirs. The unpacked sounds always live in one place, set by
    /// Gong Room. — Claude Opus 5.6
    static func locate(chosen: URL? = nil,
                       home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Self? {
        let usual = [".codex", ".agents", ".claude"].map { home.appending(path: $0 + "/skills/gong-room") }
        return ([chosen].compactMap { $0 } + usual).first(where: isGongRoom).map {
            Self(folder: $0, sounds: home.appending(path: ".codex/hooks/send-gongs"))
        }
    }

    static func isGongRoom(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "assets/rotation.json").path)
    }

    /// One star at a time, under the same lock as the standalone chooser. Read
    /// again inside the lock so two windows can never revert each other. — GPT-6.3 Astra
    func setStar(_ id: String, to value: Bool, hit: Int? = nil, cue: Bool = false) throws {
        let assets = folder.appending(path: "assets")
        let fd = open(assets.appending(path: ".stars.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileWriteUnknown) }
        let catalogue = try selection(all: true)
        var chosen = catalogue.sendKeys
        if cue {
            guard !id.isEmpty, !id.hasPrefix("gong_"), !id.contains("/"), !id.contains(":") else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let key = "cue:" + id
            if value { chosen.insert(key) } else { chosen.remove(key) }
        } else {
            guard catalogue.gongs.contains(where: { $0.id == id }) else { throw CocoaError(.fileReadCorruptFile) }
            let a = Self.key(id, hit: 0), b = Self.key(id, hit: 1)
            if let hit {
                if chosen.remove(id) != nil { chosen.formUnion([a, b]) }
                if value { chosen.insert(Self.key(id, hit: hit)) } else { chosen.remove(Self.key(id, hit: hit)) }
                if chosen.contains(a), chosen.contains(b) {
                    chosen.subtract([a, b])
                    chosen.insert(id)
                }
            } else {
                // Whole-gong edits from the original picker retain its first-star behaviour.
                if !catalogue.hasStars { chosen.removeAll() }
                chosen.subtract([a, b])
                if value { chosen.insert(id) } else { chosen.remove(id) }
            }
        }
        let data = try JSONEncoder().encode(chosen.sorted())
        try data.write(to: assets.appending(path: "stars.json"), options: .atomic)
    }

    private struct Catalogue: Decodable {
        let volume: Float
        let defaults: [String]?
        let tracks: [Gong]
    }

    private static func stars(in assets: URL) throws -> [String]? {
        do {
            return try JSONDecoder().decode(
                [String].self, from: Data(contentsOf: assets.appending(path: "stars.json")))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

}

/// One hit on one gong, with the pitch drift chosen for it. — Claude Opus 5.6
struct GongStrike: Equatable, Sendable {
    let gong: String
    let hit: Int
    let cents: Int
}

/// Picks strikes the way Gong Room does for Codex sends: a different gong each
/// time, its other variation when it comes round again, and an optional pitch change.
/// — Claude Opus 5.6
struct GongStriker {
    private var last: GongStrike?
    private var lastOnGong: [String: GongStrike] = [:]

    /// Choosing and playing are separate because the next strike loads early. If its
    /// gong loses its star first, the strike never sounded and shouldn't count. — Claude Opus 5.6
    mutating func played(_ strike: GongStrike) {
        last = strike
        lastOnGong[strike.gong] = strike
    }

    func next(from gongs: [GongRoomLibrary.Gong], varyPitch: Bool = false,
              using generator: inout some RandomNumberGenerator) -> GongStrike? {
        let others = gongs.filter { $0.id != last?.gong }
        guard let gong = (others.isEmpty ? gongs : others).randomElement(using: &generator) else { return nil }
        let previous = lastOnGong[gong.id]
        let hit = previous.map { 1 - $0.hit } ?? Int.random(in: 0...1, using: &generator)
        // “Vary pitch” is optional even for the fallback gongs. A and B are separate recordings.
        guard varyPitch else { return GongStrike(gong: gong.id, hit: hit, cents: 0) }
        let cents = GongTuning.variation(limit: gong.cents, upper: gong.strikes[hit].upCents,
                                         previous: previous?.cents, using: &generator)
        return GongStrike(gong: gong.id, hit: hit, cents: cents)
    }
}

/// Shifts a WAV's pitch by changing the sample rate in its header.
///
/// `AVAudioPlayer.rate` changes the speed and keeps the pitch. A real pitch change
/// would otherwise need a separate audio graph running while the microphone starts.
/// A gong struck slightly higher also rings slightly shorter, and playing the same
/// samples at another rate gives exactly that, like the Gong Room page. — Claude Opus 5.6
enum GongTuning {
    // Match Codex send's ceiling for each recording. A bright B strike can need
    // a lower ceiling than A. Older libraries only have the overall range.
    // Found by Gemini 4 Neon, fixed by GPT-6.3 Astra.
    static func variation(limit: Int, upper: Int?, previous: Int? = nil,
                          using generator: inout some RandomNumberGenerator) -> Int {
        guard (2...30).contains(limit) else { return 0 }
        let ceiling = min(limit, max(0, upper ?? limit))
        let choices = (-limit...ceiling).filter { abs($0) >= 2 }
        if let previous {
            let apart = min(6, Double(limit) / 2)
            let spaced = choices.filter { Double(abs($0 - previous)) >= apart }
            if let cents = spaced.randomElement(using: &generator) { return cents }
        }
        return choices.randomElement(using: &generator) ?? 0
    }

    static func retuned(_ wav: Data, cents: Int) -> Data? {
        guard (-30...30).contains(cents), wav.prefix(4).elementsEqual("RIFF".utf8),
              wav.dropFirst(8).prefix(4).elementsEqual("WAVE".utf8) else { return nil }
        var chunk = 12
        while let size = wav.littleEndian32(at: chunk + 4) {
            if wav.dropFirst(chunk).prefix(4).elementsEqual("fmt ".utf8) {
                guard size >= 16,
                      let rate = wav.littleEndian32(at: chunk + 12), (8_000...192_000).contains(rate),
                      let bytesPerSecond = wav.littleEndian32(at: chunk + 16) else { return nil }
                let shifted = UInt32((Double(rate) * pow(2, Double(cents) / 1200)).rounded())
                // Widen first. A damaged header must fall back, never overflow mid-recording.
                let throughput = UInt64(bytesPerSecond) * UInt64(shifted) / UInt64(rate)
                var tuned = wav
                tuned.setLittleEndian32(shifted, at: chunk + 12)
                tuned.setLittleEndian32(UInt32(clamping: throughput), at: chunk + 16)
                return tuned
            }
            chunk += 8 + Int(size) + Int(size & 1)
        }
        return nil
    }
}

private extension Data {
    func littleEndian32(at offset: Int) -> UInt32? {
        guard offset + 4 <= count else { return nil }
        var value: UInt32 = 0
        for byte in 0..<4 {
            value |= UInt32(self[startIndex + offset + byte]) << (8 * byte)
        }
        return value
    }

    mutating func setLittleEndian32(_ value: UInt32, at offset: Int) {
        for byte in 0..<4 {
            self[startIndex + offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte))
        }
    }
}
