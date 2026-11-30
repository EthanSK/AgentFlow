// Opaque source identity shared with the video/music resume contract. — GPT-6.1 Sol
import AppKit
import CryptoKit
import Foundation

struct SpotifyRunningApplicationFacts: Equatable, Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String
    let executableURL: URL
    let launchUnixMicroseconds: UInt64
}

enum SpotifySourceIdentity {
    static let maximumSafeInteger: UInt64 = 9_007_199_254_740_991

    /// The portable original and synthetic byte vectors live in
    /// companions/youtube-bridge/protocol/spotify-identity-v1.json.
    /// No real track identifier may enter logs, preferences or a public receipt.
    static func fingerprint(
        processIdentifier: pid_t,
        launchUnixMicroseconds: UInt64,
        trackIdentifier: String
    ) -> String? {
        guard processIdentifier > 0,
              launchUnixMicroseconds > 0, launchUnixMicroseconds <= maximumSafeInteger,
              ScriptableMediaIdentityPolicy.isSafeTrackIdentifier(trackIdentifier, for: .spotify)
        else { return nil }
        var bytes = Data((VideoMusicProtocol.identityDomain + "\0").utf8)
        append(VideoMusicProtocol.spotifyBundleID, to: &bytes)
        append(UInt32(processIdentifier), to: &bytes)
        append(launchUnixMicroseconds, to: &bytes)
        append(trackIdentifier, to: &bytes)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor
    static func current(
        for source: ScriptableMediaSource,
        factsProvider: ((pid_t) -> SpotifyRunningApplicationFacts?)? = nil
    ) -> String? {
        guard source.app == .spotify else { return nil }
        let provider = factsProvider ?? runningFacts
        guard let before = provider(source.processIdentifier),
              before.processIdentifier == source.processIdentifier,
              before.bundleIdentifier == VideoMusicProtocol.spotifyBundleID,
              let fingerprint = fingerprint(processIdentifier: before.processIdentifier,
                  launchUnixMicroseconds: before.launchUnixMicroseconds,
                  trackIdentifier: source.trackIdentifier),
              provider(source.processIdentifier) == before else { return nil }
        return fingerprint
    }

    @MainActor
    private static func runningFacts(for pid: pid_t) -> SpotifyRunningApplicationFacts? {
        guard let application = NSRunningApplication(processIdentifier: pid),
              !application.isTerminated,
              application.bundleIdentifier == VideoMusicProtocol.spotifyBundleID,
              let executable = application.executableURL,
              let launch = application.launchDate else { return nil }
        let microseconds = floor(launch.timeIntervalSince1970 * 1_000_000)
        guard microseconds.isFinite, microseconds > 0,
              microseconds <= Double(maximumSafeInteger) else { return nil }
        return SpotifyRunningApplicationFacts(processIdentifier: pid,
            bundleIdentifier: VideoMusicProtocol.spotifyBundleID, executableURL: executable.standardizedFileURL,
            launchUnixMicroseconds: UInt64(microseconds))
    }

    private static func append(_ text: String, to data: inout Data) {
        let encoded = Data(text.utf8)
        append(UInt32(encoded.count), to: &data)
        data.append(encoded)
    }

    private static func append<T: FixedWidthInteger>(_ integer: T, to data: inout Data) {
        var encoded = integer.bigEndian
        withUnsafeBytes(of: &encoded) { data.append(contentsOf: $0) }
    }
}
