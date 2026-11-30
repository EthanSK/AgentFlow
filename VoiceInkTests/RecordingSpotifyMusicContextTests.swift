// Exercises recording-owned restore supersession with fake players and actor gates only.
// No Spotify, browser, DNC, microphone or media command is used. — GPT-6.1 Sol
import CoreAudio
import Foundation
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized) @MainActor
struct RecordingSpotifyMusicContextTests {
    private let fingerprint = String(repeating: "a", count: 64)

    @Test func explicitVideoIntentRetiresOnlyOwnedSameSourceRestore() async {
        let media = MusicContextMediaFake()
        let controller = makeController(media)
        let lease = controller.beginRecordingPause()
        await controller.pauseMedia(for: lease)
        let now = RecordingSpotifyMusicContextBridge.now()
        #expect(await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now + 1, expiresAt: now + 2_500))
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        #expect(media.pauseCalls == 1)
        #expect(media.playCalls == 0)
    }

    @Test func unrelatedFingerprintKeepsItsNormalRestoration() async {
        let media = MusicContextMediaFake()
        let controller = makeController(media)
        let lease = controller.beginRecordingPause()
        await controller.pauseMedia(for: lease)
        let now = RecordingSpotifyMusicContextBridge.now()
        #expect(await controller.supersedeSpotifyRestore(fingerprint: String(repeating: "b", count: 64),
            issuedAt: now + 1, expiresAt: now + 2_500))
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        #expect(media.playCalls == 1)
        await media.releasePlay.open()
    }

    @Test func acquisitionAlreadyInFlightCannotReattachTheRetiredRestore() async {
        let media = MusicContextMediaFake()
        media.holdPause = true
        let retiring = MusicContextGate()
        let controller = makeController(media, evidence: { phase, _, _ in
            if phase == "retiring" { Task { await retiring.open() } }
        })
        let lease = controller.beginRecordingPause()
        let pausing = Task { await controller.pauseMedia(for: lease) }
        await media.pauseEntered.wait()
        let now = RecordingSpotifyMusicContextBridge.now()
        let superseding = Task { await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now + 1, expiresAt: now + 2_500) }
        // Observe entry into the actual supersession before releasing acquisition.
        await retiring.wait()
        await media.releasePause.open()
        await pausing.value
        #expect(await superseding.value)
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        #expect(media.playCalls == 0)
    }

    @Test func admittedResumeMustSettleBeforeKnownPolicyCanReturn() async {
        let media = MusicContextMediaFake()
        media.holdPlay = true
        let retiring = MusicContextGate()
        let controller = makeController(media, evidence: { phase, _, _ in
            if phase == "retiring" { Task { await retiring.open() } }
        })
        let lease = controller.beginRecordingPause()
        await controller.pauseMedia(for: lease)
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        let now = RecordingSpotifyMusicContextBridge.now()
        var returned = false
        let superseding = Task {
            let confirmed = await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
                issuedAt: now + 1, expiresAt: now + 2_500)
            returned = true
            return confirmed
        }
        await retiring.wait()
        #expect(!returned)
        await media.releasePlay.open()
        #expect(await superseding.value)
        #expect(media.playCalls == 1)
    }

    @Test func newerCaptureInvalidatesAnOlderPlayRequest() async {
        let media = MusicContextMediaFake()
        let controller = makeController(media)
        let now = RecordingSpotifyMusicContextBridge.now()
        let lease = controller.beginRecordingPause()
        #expect(!(await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now - 1, expiresAt: now + 2_499)))
        await controller.pauseMedia(for: lease)
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        #expect(media.playCalls == 1)
    }

    @Test func expiredAndMalformedRequestsDoNotRevokeOwnership() async {
        let media = MusicContextMediaFake()
        let controller = makeController(media)
        let lease = controller.beginRecordingPause()
        await controller.pauseMedia(for: lease)
        let now = RecordingSpotifyMusicContextBridge.now()
        #expect(!(await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now - 3_000, expiresAt: now - 500)))
        #expect(!(await controller.supersedeSpotifyRestore(fingerprint: "unknown",
            issuedAt: now + 1, expiresAt: now + 2_500)))
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        #expect(media.playCalls == 1)
    }

    @Test func unknownProcessLifetimeNeverClaimsRestoreSupersession() async {
        let media = MusicContextMediaFake()
        let controller = makeController(media, fingerprint: { _ in nil })
        let lease = controller.beginRecordingPause()
        await controller.pauseMedia(for: lease)
        let now = RecordingSpotifyMusicContextBridge.now()
        #expect(!(await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now + 1, expiresAt: now + 2_500)))
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        #expect(media.playCalls == 1)
    }

    @Test func captureBeginningDuringSettlementKeepsItsOwnNewRestore() async {
        let media = MusicContextMediaFake()
        media.holdPause = true
        let retiring = MusicContextGate()
        let controller = makeController(media, evidence: { phase, _, _ in
            if phase == "retiring" { Task { await retiring.open() } }
        })
        let older = controller.beginRecordingPause()
        let pause = Task { await controller.pauseMedia(for: older) }
        await media.pauseEntered.wait()
        let now = RecordingSpotifyMusicContextBridge.now()
        let supersede = Task { await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now + 1, expiresAt: now + 2_500) }
        await retiring.wait()
        let newer = controller.beginRecordingPause()
        media.holdPause = false
        await media.releasePause.open()
        await pause.value
        #expect(!(await supersede.value))
        await controller.pauseMedia(for: newer)
        controller.finishRecordingPause(older, playbackDisposition: .restoreOwnedPlayback)
        #expect(media.playCalls == 0)
        controller.finishRecordingPause(newer, playbackDisposition: .restoreOwnedPlayback)
        await media.playEntered.wait()
        #expect(media.pauseCalls == 2)
        #expect(media.playCalls == 1)
    }

    @Test func boundedSettlementDeadlineReturnsWithoutReplayingACommand() async {
        let media = MusicContextMediaFake()
        media.holdPause = true
        let controller = makeController(media)
        let lease = controller.beginRecordingPause()
        let pause = Task { await controller.pauseMedia(for: lease) }
        await media.pauseEntered.wait()
        let now = RecordingSpotifyMusicContextBridge.now()
        #expect(!(await controller.supersedeSpotifyRestore(fingerprint: fingerprint,
            issuedAt: now + 1, expiresAt: now + 50)))
        // The request returned while the existing fake command was still held.
        // Release that original operation so no child task survives the test.
        await media.releasePause.open()
        await pause.value
        controller.finishRecordingPause(lease, playbackDisposition: .restoreOwnedPlayback)
        #expect(media.pauseCalls == 1)
        #expect(media.playCalls == 0)
    }

    @Test func unrelatedControllerCannotReplaceApplicationMusicOwner() {
        let existing = RecordingSpotifyMusicContextBridge.shared.controller
        let fake = MusicContextMediaFake()
        let incidental = PlaybackController(scriptableMediaControl: fake,
            outputSnapshotProvider: { nil }, audioResumptionDelayProvider: { 0 },
            initialPauseMediaEnabled: false, initialBuiltInSpeakerPauseEnabled: false,
            persistsSettings: true, musicEvidenceSink: { _, _, _ in })
        #expect(RecordingSpotifyMusicContextBridge.shared.controller === existing)
        withExtendedLifetime(incidental) {}
    }

    @Test func metadataBoundaryRejectsBoolFractionAndUnsafeInteger() {
        #expect(RecordingSpotifyMusicContextBridge.integer(true) == nil)
        #expect(RecordingSpotifyMusicContextBridge.integer(1.5) == nil)
        #expect(RecordingSpotifyMusicContextBridge.integer(-1) == nil)
        #expect(RecordingSpotifyMusicContextBridge.integer(9_007_199_254_740_992.0) == nil)
        #expect(RecordingSpotifyMusicContextBridge.integer(1) == 1)
        #expect(RecordingSpotifyMusicContextBridge.uuid("not-a-uuid") == nil)
        #expect(!RecordingSpotifyMusicContextBridge.isFingerprint(String(repeating: "A", count: 64)))
    }

    private func makeController(_ media: MusicContextMediaFake,
                                fingerprint: ((ScriptableMediaSource) -> String?)? = nil,
                                evidence: ((String, UUID?, String?) -> Void)? = nil) -> PlaybackController {
        PlaybackController(scriptableMediaControl: media,
            outputSnapshotProvider: { DefaultOutputDeviceSnapshot(deviceID: 1, uid: "BuiltInSpeakerDevice",
                transportType: kAudioDeviceTransportTypeBuiltIn) },
            audioResumptionDelayProvider: { 0 }, initialPauseMediaEnabled: false,
            initialBuiltInSpeakerPauseEnabled: true, persistsSettings: false,
            spotifyFingerprintProvider: fingerprint ?? { _ in self.fingerprint }, musicEvidenceSink: evidence)
    }
}

private actor MusicContextGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        guard !opened else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

@MainActor private final class MusicContextMediaFake: ScriptableMediaControlling {
    let source = ScriptableMediaSource(app: .spotify, processIdentifier: 123,
                                      trackIdentifier: "spotify:track:synthetic")
    var holdPause = false
    var holdPlay = false
    var pauseCalls = 0
    var playCalls = 0
    let pauseEntered = MusicContextGate()
    let releasePause = MusicContextGate()
    let playEntered = MusicContextGate()
    let releasePlay = MusicContextGate()
    func makeStartupDeadline() -> ContinuousClock.Instant { .now.advanced(by: .milliseconds(800)) }
    func isRunning(_ app: ScriptableMediaApp) -> Bool { app == .spotify }
    func pauseIfPlaying(_ app: ScriptableMediaApp, deadline: ContinuousClock.Instant) async -> ScriptableMediaPauseResult {
        pauseCalls += 1
        await pauseEntered.open()
        if holdPause { await releasePause.wait() }
        return .paused(source)
    }
    func pauseIfPlaying(_ app: ScriptableMediaApp, deadline: ContinuousClock.Instant,
                        beforePause: @escaping (ScriptableMediaSource) -> Void) async -> ScriptableMediaPauseResult {
        beforePause(source)
        return await pauseIfPlaying(app, deadline: deadline)
    }
    func playIfPaused(_ source: ScriptableMediaSource) async -> ScriptableMediaPlayResult {
        playCalls += 1
        await playEntered.open()
        if holdPlay { await releasePlay.wait() }
        return .played
    }
    func observation(for app: ScriptableMediaApp) async -> ScriptableMediaPlaybackObservation { .paused(source) }
}
