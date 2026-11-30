// Executes the real native wire and relay against injected applications, clock and notification
// transport. No DNC registration, Spotify read, browser or media operation. — GPT-6.1 Sol
import Foundation

@main enum VideoMusicResumeContractTests {
  static func main() throws {
    var checks = 0
    func check(_ value: Bool, _ text: String) { precondition(value, text); checks += 1 }
    let id = UUID().uuidString, observer = UUID().uuidString, fingerprint = String(repeating: "a", count: 64)
    let fixture = MusicRelayFixture()
    let first = fixture.status()
    check(!first.contains(VideoMusicWire.capability), "Do not advertise before ownership synchronization")
    check(fixture.status().contains(VideoMusicWire.capability), "Actual worker+host+AF proof enables capability")
    check(fixture.afStatusRequests == 1, "No provider/AF timer or status-loop polling")
    check(fixture.seedRequests == 1, "Verified new support asks for the missing initial observation")
    fixture.now += 10_000
    check(fixture.status().contains(VideoMusicWire.capability), "Same live process capability remains valid")
    check(fixture.afStatusRequests == 1, "Ordinary status reuses exact process-lifetime support")
    check(fixture.seedRequests == 1, "Ordinary status never starts a recurring provider reader")

    func request(_ value: Any?, action: String = "play", time: Any = 10_000) -> HelloChatVideoNotification.Request? {
      var info: [String: Any] = ["requestId": id, "action": action, "issuedAt": time]
      if let value { info["preserveMusicState"] = value }
      if action == "setVolume" { info["volumePercent"] = 50 }
      return HelloChatVideoNotification.decodeRequest(Notification(name: HelloChatVideoNotification.request, userInfo: info))
    }
    check(request(nil)?.preserveMusicState == false, "Legacy Play defaults off")
    check(request(false)?.preserveMusicState == false, "Explicit off stays off")
    check(request(true)?.preserveMusicState == true, "Actual Boolean Play option")
    for bad: Any in [1, 0, "true", NSNull(), 1.5] { check(request(bad) == nil, "Non-Boolean option rejected") }
    for action in ["status", "pause", "setVolume"] { check(request(true, action: action) == nil, "Flag only belongs to Play") }
    for bad: Any in [true, -1, 1.5, Double.infinity, 9_007_199_254_740_992.0] {
      check(request(true, time: bad) == nil, "Music Play needs exact safe issue time")
    }
    var observation: [AnyHashable: Any] = ["protocolVersion": 1, "bridgeInstanceId": fixture.relay.instanceID,
      "observerInstanceId": observer.lowercased(), "observerPid": 30, "observationSequence": 0,
      "observedAt": 10_000, "state": "playing", "spotifyFingerprint": fingerprint]
    check(VideoMusicWire.provider(observation, bridgeInstance: fixture.relay.instanceID)?.observerInstanceId == observer,
      "Observer UUID normalized")
    for (key, bad) in [("protocolVersion", true as Any), ("observerPid", Int64(Int32.max) + 1),
      ("observationSequence", 1.5), ("observedAt", -1), ("state", "unrecognized"),
      ("requestId", "invalid"), ("spotifyFingerprint", String(repeating: "A", count: 64))] {
      var copy = observation; copy[key] = bad
      check(VideoMusicWire.provider(copy, bridgeInstance: fixture.relay.instanceID) == nil, "Malformed provider envelope rejected")
    }
    observation["bridgeInstanceId"] = UUID().uuidString
    check(VideoMusicWire.provider(observation, bridgeInstance: fixture.relay.instanceID) == nil, "Wrong bridge instance rejected")

    let play = fixture.play()
    fixture.prepare(play)
    check(fixture.afRetireRequests == 1, "One directional restore retirement after exact fresh snapshot")
    check(fixture.sent.last?.musicPreparationConfirmed == true, "Exact retirement acknowledgement confirmed")
    fixture.prepare(play)
    check(fixture.afRetireRequests == 1, "Duplicate metadata prepare cannot retire again")
    var reply = BridgeMessage(type: "hellochat-video-result")
    reply.requestId = play; reply.videoAction = "play"
    reply.musicResumeContext = VideoMusicResumeContext(version: 1, videoContextId: UUID().uuidString,
      contextId: UUID().uuidString, policy: "pauseCurrentMusic", spotifyFingerprint: fingerprint,
      observationEpoch: 1, observedAt: 9_000, validUntil: fixture.now + 2_500)
    check(fixture.relay.context(from: reply)?.policy == "pauseCurrentMusic", "Same confirmed Play consumes exact prepared proof")
    check(fixture.relay.context(from: reply) == nil, "A duplicate result cannot reuse preparation")
    let encoded = try JSONEncoder().encode(reply)
    check(try JSONDecoder().decode(BridgeMessage.self, from: encoded).musicResumeContext == reply.musicResumeContext,
      "Nested context survives both actual Codable hops")

    for mismatch in ["sequence", "observer", "state", "fingerprint", "unconfirmedAF"] {
      let value = MusicRelayFixture(); _ = value.status(); _ = value.status()
      value.mismatch = mismatch
      let play = value.play(); value.prepare(play)
      check(value.sent.last?.musicPreparationConfirmed == false, "Changed or unconfirmed preparation refused")
      check(value.afRetireRequests == (mismatch == "unconfirmedAF" ? 1 : 0), "Fresh mismatch does not retire restoration")
    }
    let off = MusicRelayFixture(); _ = off.status(); _ = off.status()
    let offID = off.play(enabled: false); off.prepare(offID)
    check(off.snapshotRequests == 0 && off.afRetireRequests == 0, "Disabled Play never requests a Play snapshot or retires AF ownership")
    let expired = MusicRelayFixture(); _ = expired.status(); _ = expired.status()
    let old = expired.play(); expired.now += 2_501; expired.prepare(old)
    check(expired.snapshotRequests == 0 && expired.afRetireRequests == 0, "Original expired Play never creates a new window")
    let superseded = MusicRelayFixture(); _ = superseded.status(); _ = superseded.status()
    let obsolete = superseded.play(); _ = superseded.play(); superseded.prepare(obsolete)
    check(superseded.snapshotRequests == 0, "Newer Play retires the old preparation")
    let unavailable = MusicRelayFixture(); unavailable.supportsAF = false
    check(!unavailable.status().contains(VideoMusicWire.capability), "Older AF process cannot become supported from worker token")
    check(unavailable.seedRequests == 0, "No seed is sent while actual AF support is unconfirmed")
    let recovered = MusicRelayFixture(); recovered.supportsAF = false
    check(!recovered.status().contains(VideoMusicWire.capability), "Lost initial reply stays unconfirmed")
    _ = recovered.status()
    check(recovered.afStatusRequests == 1, "Only one capability request may be in flight")
    recovered.now += 2_501; recovered.supportsAF = true
    _ = recovered.status()
    check(recovered.afStatusRequests == 2, "A later ordinary status retries the expired request")
    check(recovered.status().contains(VideoMusicWire.capability), "Recovered exact process support is advertised")
    check(recovered.afStatusRequests == 2, "Successful recovery resumes process-lifetime caching")
    check(recovered.seedRequests == 1, "A recovered binding seeds only after support is confirmed")
    let incomplete = MusicRelayFixture()
    check(!incomplete.relay.capabilities([VideoMusicWire.capability], issuedAt: incomplete.now, workerID: id)!.contains(VideoMusicWire.capability),
      "Older native host cannot advertise end-to-end support")
    let replaced = MusicRelayFixture(); _ = replaced.status(); _ = replaced.status()
    replaced.launch = Date(timeIntervalSince1970: 2)
    check(!replaced.relay.canAdvertise, "Reused PID with a different launch is a different AF owner")
    let beforeEnd = replaced.sent.count
    replaced.afRunning = false; _ = replaced.status()
    check(replaced.sent.dropFirst(beforeEnd).first?.spotifySuppression?.phase == "ownerEnded",
      "Process end invalidates old recording evidence before any fresh seed")
    let reconnected = MusicRelayFixture(); _ = reconnected.status(); _ = reconnected.status()
    _ = reconnected.relay.capabilities([VideoMusicWire.capability, VideoMusicWire.hostCapability],
      issuedAt: reconnected.now, workerID: UUID().uuidString)
    check(reconnected.seedRequests == 2, "A genuinely new worker binding gets its own initial observation")
    print("Actual video/music native contract and relay: \(checks) checks passed")
  }
}

private final class MusicRelayFixture {
  var now = 10_000
  var launch = Date(timeIntervalSince1970: 1)
  var afRunning = true
  var supportsAF = true
  var mismatch: String?
  var afStatusRequests = 0, afRetireRequests = 0, snapshotRequests = 0, seedRequests = 0
  var sent: [BridgeMessage] = []
  private var issueTimes: [String: Int] = [:]
  private let observer = UUID().uuidString
  private let afInstance = UUID().uuidString
  private let worker = UUID().uuidString
  private let fingerprint = String(repeating: "a", count: 64)
  lazy var relay = VideoMusicResumeRelay(applications: { [unowned self] bundle in
    if bundle == "com.ethansk.VoiceInkPlusPlus" {
      return self.afRunning ? [.init(pid: 20, launch: self.launch, executable: URL(fileURLWithPath: "/synthetic/AgentFlow"))] : []
    }
    return bundle == "com.ethansk.HeyChat" ? [.init(pid: 30, launch: self.launch, executable: URL(fileURLWithPath: "/synthetic/HChat"))] : []
  }, clock: { [unowned self] in self.now }, post: { [unowned self] name, info in self.post(name, info) },
     send: { [unowned self] in self.sent.append($0) })
  func status() -> [String] {
    relay.capabilities([VideoMusicWire.capability, VideoMusicWire.hostCapability], issuedAt: now, workerID: worker) ?? []
  }
  func play(enabled: Bool = true) -> String {
    let id = UUID().uuidString
    issueTimes[id] = now
    let request = HelloChatVideoNotification.decodeRequest(Notification(name: HelloChatVideoNotification.request,
      userInfo: ["requestId": id, "action": "play", "issuedAt": now, "preserveMusicState": enabled]))!
    relay.record(request)
    return id
  }
  func prepare(_ id: String) {
    var message = BridgeMessage(type: "video-music-prepare")
    message.requestId = id; message.issuedAt = issueTimes[id]
    message.spotifyFingerprint = fingerprint; message.musicRequiresRestoreRetirement = true
    message.musicExpectedObserverInstanceId = observer; message.musicExpectedObserverPid = 30
    message.musicExpectedObservationSequence = 0; message.musicExpectedProviderState = "playing"
    relay.prepare(message)
  }
  private func post(_ name: Notification.Name, _ info: [String: Any]) {
    if name == VideoMusicWire.suppressionRequest {
      let status = info["action"] as? String == "status"
      if status { afStatusRequests += 1 } else { afRetireRequests += 1 }
      guard supportsAF else { return }
      var reply = info
      reply["agentFlowPid"] = 20; reply["agentFlowInstanceId"] = afInstance
      reply["capability"] = "spotifyRecordingRestoreV1"; reply["eventSequence"] = 0
      reply["spotifySuppressionActive"] = false; reply["confirmed"] = status || mismatch != "unconfirmedAF"
      relay.agentFlowReply(reply)
    } else if name == VideoMusicWire.snapshotRequest {
      if info["purpose"] as? String == "seed" { seedRequests += 1 } else { snapshotRequests += 1 }
      var reply: [AnyHashable: Any] = ["protocolVersion": 1, "bridgeInstanceId": relay.instanceID,
        "requestId": info["requestId"]!, "observerInstanceId": observer, "observerPid": 30,
        "observationSequence": 0, "observedAt": now, "state": "playing", "spotifyFingerprint": fingerprint]
      if mismatch == "sequence" { reply["observationSequence"] = 1 }
      if mismatch == "observer" { reply["observerInstanceId"] = UUID().uuidString }
      if mismatch == "state" { reply["state"] = "paused" }
      if mismatch == "fingerprint" { reply["spotifyFingerprint"] = String(repeating: "b", count: 64) }
      relay.provider(reply)
    }
  }
}
