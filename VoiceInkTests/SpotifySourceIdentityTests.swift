// Interoperability and lifetime guards use only synthetic facts; never contact Spotify. — GPT-6.1 Sol
import Foundation
import Testing
@testable import VoiceInkPlusPlus

struct SpotifySourceIdentityTests {
    @Test func portableGoldenVectorsMatchTheNativeEncoder() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: root.appendingPathComponent(
            "companions/youtube-bridge/protocol/spotify-identity-v1.json"))
        let value = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let vectors = try #require(value["goldenVectors"] as? [[String: Any]])
        #expect(vectors.count == 4)
        for vector in vectors {
            let facts = try #require(vector["facts"] as? [String: Any])
            let pid = try #require(facts["pid"] as? Int32)
            let launch = try #require(facts["launchUnixMicroseconds"] as? UInt64)
            let track = try #require(facts["trackIdentifier"] as? String)
            #expect(SpotifySourceIdentity.fingerprint(processIdentifier: pid,
                launchUnixMicroseconds: launch, trackIdentifier: track) == vector["fingerprint"] as? String)
        }
    }

    @Test func missingAndUnboundedFactsNeverAcquireAnIdentity() {
        let track = "spotify:track:0123456789ABCDEFGHIJKL"
        #expect(SpotifySourceIdentity.fingerprint(processIdentifier: 0,
            launchUnixMicroseconds: 1, trackIdentifier: track) == nil)
        #expect(SpotifySourceIdentity.fingerprint(processIdentifier: -1,
            launchUnixMicroseconds: 1, trackIdentifier: track) == nil)
        #expect(SpotifySourceIdentity.fingerprint(processIdentifier: 1,
            launchUnixMicroseconds: 0, trackIdentifier: track) == nil)
        #expect(SpotifySourceIdentity.fingerprint(processIdentifier: 1,
            launchUnixMicroseconds: SpotifySourceIdentity.maximumSafeInteger + 1, trackIdentifier: track) == nil)
        for invalid in ["", "other:track:x", "spotify:track:has space", "spotify:" + String(repeating: "a", count: 256)] {
            #expect(SpotifySourceIdentity.fingerprint(processIdentifier: 1,
                launchUnixMicroseconds: 1, trackIdentifier: invalid) == nil)
        }
    }

    @Test @MainActor func changedLifetimeOrUnavailableProcessInvalidatesTheSource() {
        let source = ScriptableMediaSource(app: .spotify, processIdentifier: 4242,
            trackIdentifier: "spotify:track:0123456789ABCDEFGHIJKL")
        let first = SpotifyRunningApplicationFacts(processIdentifier: 4242,
            bundleIdentifier: "com.spotify.client", executableURL: URL(fileURLWithPath: "/fixture/Spotify"),
            launchUnixMicroseconds: 1)
        let replacement = SpotifyRunningApplicationFacts(processIdentifier: 4242,
            bundleIdentifier: "com.spotify.client", executableURL: first.executableURL,
            launchUnixMicroseconds: 2)
        var reads = 0
        #expect(SpotifySourceIdentity.current(for: source, factsProvider: { _ in
            reads += 1
            return reads == 1 ? first : replacement
        }) == nil)
        #expect(SpotifySourceIdentity.current(for: source, factsProvider: { _ in nil }) == nil)
        #expect(SpotifySourceIdentity.current(for: source, factsProvider: { _ in first }) != nil)
    }
}
