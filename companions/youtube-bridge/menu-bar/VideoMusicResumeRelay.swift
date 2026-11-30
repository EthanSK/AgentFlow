// Relays passive provider evidence and exact recording-restore retirement for Play video.
// H Chat remains the sole Spotify reader/writer; no player, browser or audio control here. — GPT-6.1 Sol
import AppKit
import Foundation

final class VideoMusicResumeRelay {
  let instanceID = UUID().uuidString
  private let send: (BridgeMessage) -> Void
  private let center: DistributedNotificationCenter
  struct ApplicationFacts: Equatable {
    let pid: Int
    let launch: Date?
    let executable: URL?
  }
  private let applications: (String) -> [ApplicationFacts]
  private let clock: () -> Int
  private let post: (Notification.Name, [String: Any]) -> Void
  private var observers: [NSObjectProtocol] = []
  private var workerSupportsMusic = false
  private var afStatus: (pid: Int, instance: String, launch: Date, executable: URL)?
  private var workerID: String?
  private var statusAttemptedForProcess: String?
  private var ownershipSynchronized = false
  private var seededBinding: String?
  private struct PendingAF {
    let pid: Int
    let expiresAt: Int
    let action: String
    let fingerprint: String?
    let complete: (Bool) -> Void
  }
  private var pendingAF: [String: PendingAF] = [:]
  private struct PendingSnapshot {
    let issuedAt: Int
    let expiresAt: Int
    let complete: (VideoMusicProviderObservation?) -> Void
  }
  private var pendingSnapshots: [String: PendingSnapshot] = [:]
  private var playRequests: [String: Int] = [:]
  private var preparedFingerprints: [String: String] = [:]
  private var preparing = Set<String>()

  init(center: DistributedNotificationCenter = .default(),
       applications: @escaping (String) -> [ApplicationFacts] = { bundle in
         NSRunningApplication.runningApplications(withBundleIdentifier: bundle).filter { !$0.isTerminated }.map {
           ApplicationFacts(pid: Int($0.processIdentifier), launch: $0.launchDate, executable: $0.executableURL)
         }
       }, clock: @escaping () -> Int = BridgeNotification.now,
       post: ((Notification.Name, [String: Any]) -> Void)? = nil,
       send: @escaping (BridgeMessage) -> Void) {
    self.center = center
    self.applications = applications
    self.clock = clock
    self.post = post ?? { name, info in
      center.postNotificationName(name, object: nil, userInfo: info, deliverImmediately: true)
    }
    self.send = send
  }

  func start() {
    guard observers.isEmpty else { return }
    observers.append(center.addObserver(forName: VideoMusicWire.providerEvent, object: nil,
      queue: .main) { [weak self] in self?.provider($0.userInfo) })
    observers.append(center.addObserver(forName: VideoMusicWire.suppressionEvent, object: nil,
      queue: .main) { [weak self] in self?.suppression($0.userInfo) })
    observers.append(center.addObserver(forName: VideoMusicWire.suppressionReply, object: nil,
      queue: .main) { [weak self] in self?.agentFlowReply($0.userInfo) })
  }

  func record(_ request: HelloChatVideoNotification.Request) {
    prune()
    if request.action == .play || request.action == .pause {
      playRequests.removeAll(); preparedFingerprints.removeAll()
    }
    if request.action == .play, request.preserveMusicState, canAdvertise {
      playRequests[request.requestId] = request.issuedAt
    }
  }

  func capabilities(_ source: [String]?, issuedAt: Int, workerID: String?) -> [String]? {
    prune()
    if self.workerID != workerID {
      self.workerID = workerID
      ownershipSynchronized = false
      statusAttemptedForProcess = nil
      seededBinding = nil
    }
    guard var caps = source else { workerSupportsMusic = false; return nil }
    workerSupportsMusic = caps.contains(VideoMusicWire.capability) && caps.contains(VideoMusicWire.hostCapability)
    caps.removeAll { $0 == VideoMusicWire.capability || $0 == VideoMusicWire.hostCapability }
    if canAdvertise { caps.append(VideoMusicWire.capability) }
    // Uses the existing status request as the event-driven reconnect boundary.
    // An older AF process never replies, so its capabilities remain absent.
    let currentAF = applications("com.ethansk.VoiceInkPlusPlus")
    if currentAF.isEmpty, let previous = afStatus {
      var message = BridgeMessage(type: "video-music-recording-evidence")
      message.spotifySuppression = RecordingSpotifySuppressionEvidence(agentFlowInstanceId: previous.instance,
        agentFlowPid: previous.pid, eventSequence: 0, observedAt: clock(), phase: "ownerEnded",
        leaseId: nil, spotifyFingerprint: nil, suppressionActive: false)
      afStatus = nil
      ownershipSynchronized = false
      statusAttemptedForProcess = nil
      emit(message)
    }
    if workerSupportsMusic, currentAF.count == 1,
      let app = currentAF.first, let launch = app.launch {
      let process = "\(app.pid):\(launch.timeIntervalSince1970)"
      if statusAttemptedForProcess != process {
        statusAttemptedForProcess = process
        requestAgentFlow(action: "status", fingerprint: nil, issuedAt: issuedAt) { [weak self] confirmed in
          // A lost startup reply is not a permanent incompatibility result. The
          // next existing status event may retry after this bounded request ends.
          guard let self, !confirmed, self.statusAttemptedForProcess == process else { return }
          self.statusAttemptedForProcess = nil
        }
      }
    }
    seedIfEligible()
    return caps
  }

  // H Chat may have booted while the old bridge lacked this capability. Ask for
  // one initial observation only after the actual worker/AF binding is usable;
  // the caller still verifies fresh status, its setting and native permission.
  private func seedIfEligible() {
    guard canAdvertise, let workerID, pendingSnapshots.count < 8 else { return }
    let binding = workerID + ":" + (afStatus?.instance ?? "no-agent-flow")
    guard seededBinding != binding else { return }
    seededBinding = binding
    requestSnapshot(issuedAt: clock(), playID: nil) { _ in }
  }

  var canAdvertise: Bool {
    guard workerSupportsMusic else { return false }
    let apps = applications("com.ethansk.VoiceInkPlusPlus")
    if apps.isEmpty { return true }
    guard apps.count == 1, let status = afStatus else { return false }
    return ownershipSynchronized && apps[0].pid == status.pid &&
      apps[0].launch == status.launch && apps[0].executable == status.executable
  }

  func context(from message: BridgeMessage) -> VideoMusicResumeContext? {
    prune()
    guard canAdvertise, message.videoAction == "play", let id = message.requestId,
      let issuedAt = playRequests.removeValue(forKey: id), let value = message.musicResumeContext,
      value.version == 1, VideoMusicWire.uuid(value.videoContextId) != nil,
      VideoMusicWire.uuid(value.contextId) != nil, value.observationEpoch >= 0,
      value.observedAt >= 0, value.validUntil > clock(),
      value.validUntil <= issuedAt + 2_500,
      ["allowCurrentMusic", "pauseCurrentMusic", "unknown"].contains(value.policy)
    else { return nil }
    if value.policy != "unknown" {
      guard let fingerprint = VideoMusicWire.fingerprint(value.spotifyFingerprint),
        preparedFingerprints.removeValue(forKey: id) == fingerprint else { return nil }
    }
    return value
  }

  func prepare(_ message: BridgeMessage) {
    prune()
    guard canAdvertise, let id = message.requestId, let issuedAt = playRequests[id],
      message.issuedAt == issuedAt, clock() < issuedAt + 2_500,
      let fingerprint = VideoMusicWire.fingerprint(message.spotifyFingerprint),
      let retire = message.musicRequiresRestoreRetirement,
      let observer = message.musicExpectedObserverInstanceId.flatMap(VideoMusicWire.uuid),
      let observerPid = message.musicExpectedObserverPid, observerPid > 0,
      let sequence = message.musicExpectedObservationSequence, sequence >= 0,
      let state = message.musicExpectedProviderState, ["playing", "paused", "stopped"].contains(state)
    else { return }
    guard preparing.insert(id).inserted else { return }
    requestSnapshot(issuedAt: issuedAt, playID: id) { [weak self] observation in
      guard let self else { return }
      guard let observation, observation.spotifyFingerprint == fingerprint,
        observation.observerInstanceId == observer, observation.observerPid == observerPid,
        observation.observationSequence == sequence, observation.state == state,
        self.playRequests[id] == issuedAt, clock() < issuedAt + 2_500 else {
        self.finishPreparation(id, issuedAt: issuedAt, observation: observation, confirmed: false)
        return
      }
      if retire {
        self.requestAgentFlow(action: "supersedeRestore", fingerprint: fingerprint, issuedAt: issuedAt) { confirmed in
          self.finishPreparation(id, issuedAt: issuedAt, observation: observation, confirmed: confirmed)
        }
      } else {
        self.finishPreparation(id, issuedAt: issuedAt, observation: observation, confirmed: true)
      }
    }
  }

  private func finishPreparation(_ id: String, issuedAt: Int,
                                 observation: VideoMusicProviderObservation?, confirmed: Bool) {
    guard playRequests[id] == issuedAt, clock() < issuedAt + 2_500 else { return }
    var result = BridgeMessage(type: "video-music-prepared")
    result.requestId = id
    result.issuedAt = issuedAt
    result.musicPreparationConfirmed = confirmed
    result.musicProviderObservation = observation
    if confirmed, let fingerprint = observation?.spotifyFingerprint { preparedFingerprints[id] = fingerprint }
    emit(result)
  }

  private func requestSnapshot(issuedAt: Int, playID: String?,
                               complete: @escaping (VideoMusicProviderObservation?) -> Void) {
    let id = UUID().uuidString
    let expiresAt = issuedAt + 2_500
    guard pendingSnapshots.count < 8, clock() < expiresAt else { complete(nil); return }
    pendingSnapshots[id] = PendingSnapshot(issuedAt: issuedAt, expiresAt: expiresAt, complete: complete)
    var fields: [String: Any] = ["protocolVersion": 1, "requestId": id, "bridgeInstanceId": instanceID,
      "bridgePid": Int(getpid()), "issuedAt": issuedAt, "expiresAt": expiresAt,
      "purpose": playID == nil ? "seed" : "play"]
    if let playID { fields["playRequestId"] = playID }
    post(VideoMusicWire.snapshotRequest, fields)
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(max(0, expiresAt - clock())) / 1_000) { [weak self] in
      self?.pendingSnapshots.removeValue(forKey: id)?.complete(nil)
    }
  }

  func provider(_ raw: [AnyHashable: Any]?) {
    guard workerSupportsMusic, let raw, let value = VideoMusicWire.provider(raw, bridgeInstance: instanceID),
      currentProcess(value.observerPid, bundle: "com.ethansk.HeyChat"),
      value.observedAt <= clock() + 1_000 else { return }
    var message = BridgeMessage(type: "video-music-provider-observation")
    message.musicProviderObservation = value
    emit(message)
    if let id = value.requestId, let pending = pendingSnapshots.removeValue(forKey: id) {
      guard clock() < pending.expiresAt, value.observedAt >= pending.issuedAt else {
        pending.complete(nil); return
      }
      pending.complete(value)
    }
  }

  func suppression(_ info: [AnyHashable: Any]?) {
    guard workerSupportsMusic, let info, VideoMusicWire.integer(info["protocolVersion"]) == 1,
      let pid = VideoMusicWire.integer(info["agentFlowPid"]),
      currentProcess(pid, bundle: "com.ethansk.VoiceInkPlusPlus"),
      let instance = VideoMusicWire.uuid(info["agentFlowInstanceId"]),
      let sequence = VideoMusicWire.integer(info["eventSequence"]),
      let time = VideoMusicWire.integer(info["observedAt"]), time <= clock() + 1_000,
      let phase = info["phase"] as? String,
      VideoMusicProtocol.producerPhases.contains(phase)
    else { return }
    let fingerprint = info["spotifyFingerprint"].flatMap(VideoMusicWire.fingerprint)
    let lease = info["leaseId"].flatMap(VideoMusicWire.uuid)
    if (info["spotifyFingerprint"] != nil && fingerprint == nil) || (info["leaseId"] != nil && lease == nil) { return }
    let active: Bool?
    if phase == "ownershipSnapshot" {
      guard let value = info["spotifySuppressionActive"] as? NSNumber,
        CFGetTypeID(value) == CFBooleanGetTypeID() else { return }
      active = value.boolValue
      rememberAgentFlow(pid: pid, instance: instance)
      ownershipSynchronized = true
    } else { active = nil }
    var message = BridgeMessage(type: "video-music-recording-evidence")
    message.spotifySuppression = RecordingSpotifySuppressionEvidence(agentFlowInstanceId: instance,
      agentFlowPid: pid, eventSequence: sequence, observedAt: time, phase: phase,
      leaseId: lease, spotifyFingerprint: fingerprint, suppressionActive: active)
    emit(message)
    if phase == "ownershipSnapshot" { seedIfEligible() }
  }

  private func requestAgentFlow(action: String, fingerprint: String?, issuedAt: Int,
                                complete: @escaping (Bool) -> Void) {
    let apps = applications("com.ethansk.VoiceInkPlusPlus")
    if apps.isEmpty { complete(true); return }
    guard apps.count == 1, clock() < issuedAt + 2_500 else { complete(false); return }
    guard pendingAF.count < 16 else { complete(false); return }
    let id = UUID().uuidString
    var info: [String: Any] = ["protocolVersion": 1, "requestId": id, "bridgeInstanceId": instanceID,
      "bridgePid": Int(getpid()), "action": action, "issuedAt": issuedAt, "expiresAt": issuedAt + 2_500]
    if let fingerprint { info["spotifyFingerprint"] = fingerprint }
    pendingAF[id] = PendingAF(pid: apps[0].pid, expiresAt: issuedAt + 2_500,
      action: action, fingerprint: fingerprint, complete: complete)
    post(VideoMusicWire.suppressionRequest, info)
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(max(0, issuedAt + 2_500 - clock())) / 1_000) { [weak self] in
      self?.pendingAF.removeValue(forKey: id)?.complete(false)
    }
  }

  func agentFlowReply(_ info: [AnyHashable: Any]?) {
    guard let info, let id = VideoMusicWire.uuid(info["requestId"]), let pending = pendingAF[id],
      VideoMusicWire.integer(info["protocolVersion"]) == 1,
      VideoMusicWire.uuid(info["bridgeInstanceId"]) == instanceID,
      VideoMusicWire.integer(info["agentFlowPid"]) == pending.pid,
      currentProcess(pending.pid, bundle: "com.ethansk.VoiceInkPlusPlus"),
      let instance = VideoMusicWire.uuid(info["agentFlowInstanceId"]),
      info["capability"] as? String == VideoMusicProtocol.recordingCapability,
      info["action"] as? String == pending.action,
      let confirmed = info["confirmed"] as? NSNumber, CFGetTypeID(confirmed) == CFBooleanGetTypeID(),
      clock() < pending.expiresAt else { return }
    if let fingerprint = pending.fingerprint,
      VideoMusicWire.fingerprint(info["spotifyFingerprint"]) != fingerprint { return }
    pendingAF.removeValue(forKey: id)
    if confirmed.boolValue {
      rememberAgentFlow(pid: pending.pid, instance: instance)
      if pending.action == "status", let sequence = VideoMusicWire.integer(info["eventSequence"]),
        let active = info["spotifySuppressionActive"] as? NSNumber, CFGetTypeID(active) == CFBooleanGetTypeID() {
        ownershipSynchronized = true
        var message = BridgeMessage(type: "video-music-recording-evidence")
        message.spotifySuppression = RecordingSpotifySuppressionEvidence(agentFlowInstanceId: instance,
          agentFlowPid: pending.pid, eventSequence: sequence, observedAt: clock(),
          phase: "ownershipSnapshot", leaseId: nil, spotifyFingerprint: nil, suppressionActive: active.boolValue)
        emit(message)
      }
    }
    pending.complete(confirmed.boolValue)
    seedIfEligible()
  }

  private func rememberAgentFlow(pid: Int, instance: String) {
    guard let app = applications("com.ethansk.VoiceInkPlusPlus").first(where: { $0.pid == pid }),
      let launch = app.launch, let executable = app.executable else { return }
    afStatus = (pid, instance, launch, executable)
  }
  private func currentProcess(_ pid: Int, bundle: String) -> Bool {
    pid_t(exactly: pid).map { $0 > 0 } == true && applications(bundle).contains { $0.pid == pid }
  }
  private func emit(_ value: BridgeMessage) {
    var message = value
    message.bridgeInstanceId = instanceID
    message.bridgePid = Int(getpid())
    send(message)
  }
  private func prune() {
    let now = clock()
    for id in pendingAF.keys.filter({ pendingAF[$0]!.expiresAt <= now }) {
      pendingAF.removeValue(forKey: id)?.complete(false)
    }
    playRequests = playRequests.filter { $0.value + 2_500 > now }
    preparedFingerprints = preparedFingerprints.filter { playRequests[$0.key] != nil }
    preparing = preparing.filter { playRequests[$0] != nil }
  }
}
