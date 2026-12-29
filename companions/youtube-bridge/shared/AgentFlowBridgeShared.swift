// Shared native bridge wire types and notification envelopes; helpers and inert contract tests use this source. — GPT-6.1 Sol
import Foundation
import Darwin
import AppKit
import CoreGraphics

// H Chat owns percentage parsing. Bridge owns one actual tab observation and, at most, one bound
// Chrome API write; factor 2 means 200%, never two keypresses. No zoom settings are changed. — GPT-6.1 Sol
enum HelloChatTabZoom {
  struct Request: Codable, Equatable {
    let protocolVersion: Int
    let requestId: String
    let action: Action
    let issuedAt: Int
    let chromePID: Int32
    let chromeLaunchedAt: Double
    let inputCounters: [UInt32]
    var providerBinding: String?
    var expectedFactor: Double?
    var factor: Double?

    var isValid: Bool {
      guard protocolVersion == 1, UUID(uuidString: requestId) != nil, issuedAt >= 0,
            chromePID > 0, chromeLaunchedAt.isFinite, chromeLaunchedAt > 0, inputCounters.count == 4 else { return false }
      switch action {
      case .inspect: return providerBinding == nil && expectedFactor == nil && factor == nil
      case .set:
        guard let providerBinding, UUID(uuidString: providerBinding) != nil, let expectedFactor,
              expectedFactor.isFinite, expectedFactor > 0, let factor, factor.isFinite else { return false }
        // A bounded supported range, not an assertion that setZoom is an atomic compare-and-set. — GPT-6.1 Sol
        return (0.25 ... 5).contains(factor)
      }
    }

    func isFresh(now: Int) -> Bool { issuedAt <= now + 1000 && now <= issuedAt + maximumAge }
  }

  struct Result: Codable {
    var protocolVersion = 1
    let requestId: String
    let action: Action
    var state: State
    var reason: String
    var stage: Stage
    var attempted = false
    var confirmed = false
    var changed = false
    var capabilities: [String] = []
    var providerBinding: String?
    var providerInstanceID: String?
    var windowID: Int?
    var tabID: Int?
    var factor: Double?
    var previousFactor: Double?
    var requestedFactor: Double?
    var mode: String?
    var scope: String?
    var defaultZoomFactor: Double?
    var bindingExpiresAt: Int?

    static func refusal(_ request: Request, _ reason: String, state: State = .rejected) -> Result {
      Result(requestId: request.requestId, action: request.action, state: state, reason: reason,
             stage: request.action == .inspect ? .inspect : .prewrite)
    }
  }

  enum Action: String, Codable { case inspect, set }
  enum State: String, Codable { case ok, rejected, unavailable, uncertain }
  enum Stage: String, Codable { case inspect, prewrite, write, readback }
  static let request = Notification.Name("com.ethansk.hellochat.tabZoom.request")
  static let reply = Notification.Name("com.ethansk.hellochat.tabZoom.reply")
  static let maximumAge = 2500
  static let workerCapability = "tabZoomV1"
  static let hostCapability = "hostTabZoomV1"
  static let relayCapability = "relayTabZoomV1"

  static func decodeRequest(_ notification: Notification) -> Request? {
    guard notification.name == request,
          let json = notification.userInfo?["payload"] as? String, json.utf8.count <= 4096,
          let data = json.data(using: .utf8),
          let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    var keys: Set<String> = ["protocolVersion", "requestId", "action", "issuedAt", "chromePID", "chromeLaunchedAt", "inputCounters"]
    if raw["action"] as? String == Action.set.rawValue { keys.formUnion(["providerBinding", "expectedFactor", "factor"]) }
    guard Set(raw.keys) == keys, let decoded = try? JSONDecoder().decode(Request.self, from: data), decoded.isValid else { return nil }
    return decoded
  }

  static func post(_ result: Result) {
    guard let data = try? JSONEncoder().encode(result), let payload = String(data: data, encoding: .utf8) else { return }
    DistributedNotificationCenter.default().postNotificationName(reply, object: nil,
      userInfo: ["payload": payload], deliverImmediately: true)
  }

  static func rejectMalformed(_ raw: [String: Any]) {
    guard let requestID = raw["requestId"] as? String, UUID(uuidString: requestID) != nil,
          let action = raw["action"] as? String, action.utf8.count <= 32,
          action.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else { return }
    let value: [String: Any] = ["protocolVersion": 1, "requestId": requestID, "action": action,
      "state": "rejected", "reason": Action(rawValue: action) == nil ? "unsupported-action" : "invalid-request",
      "stage": "prewrite", "attempted": false, "confirmed": false, "changed": false, "capabilities": []]
    guard let data = try? JSONSerialization.data(withJSONObject: value), let payload = String(data: data, encoding: .utf8) else { return }
    DistributedNotificationCenter.default().postNotificationName(reply, object: nil,
      userInfo: ["payload": payload], deliverImmediately: true)
  }

  // Preserve fresh IDs until expiry instead of evicting them under a flood and admitting a replay.
  // Each layer can refuse capacity; no command is queued or retried. — GPT-6.1 Sol
  struct Requests {
    private var seen: [String: Int] = [:]
    mutating func admit(_ request: Request, now: Int) -> String? {
      seen = seen.filter { $0.value >= now }
      guard request.isValid else { return "invalid-request" }
      guard request.isFresh(now: now) else { return "stale-request" }
      let key = request.requestId.lowercased()
      guard seen[key] == nil else { return "duplicate-request" }
      guard seen.count < 64 else { return "request-capacity" }
      seen[key] = request.issuedAt + maximumAge
      return nil
    }
  }
}

// Reuse H Chat's frozen launchDate + four HID counters. API zoom emits no synthetic key, so
// there is no own-keyDown adjustment or new input listener. — GPT-6.1 Sol
enum ChromeTabZoomContext {
  struct Observation {
    let pid: Int32
    let launchedAt: Double
    let isChrome: Bool
    let frontmostPID: Int32?
    let counters: [UInt32]
  }

  static func matches(_ request: HelloChatTabZoom.Request, _ observation: Observation?) -> Bool {
    guard request.isValid, let observation else { return false }
    return observation.isChrome && observation.pid == request.chromePID &&
      observation.launchedAt == request.chromeLaunchedAt && observation.frontmostPID == request.chromePID &&
      observation.counters == request.inputCounters
  }

  static func isCurrent(_ request: HelloChatTabZoom.Request, requireChromeAncestor: Bool = false) -> Bool {
    guard let app = NSRunningApplication(processIdentifier: request.chromePID), let launched = app.launchDate,
          !app.isTerminated else { return false }
    let observed = Observation(pid: app.processIdentifier, launchedAt: launched.timeIntervalSince1970,
      isChrome: app.bundleIdentifier == "com.google.Chrome", frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
      counters: [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].map {
        CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
      })
    guard matches(request, observed) else { return false }
    return !requireChromeAncestor || hasAncestor(request.chromePID)
  }

  private static func hasAncestor(_ expected: Int32) -> Bool {
    var pid = getppid()
    for _ in 0 ..< 16 {
      if pid == expected { return true }
      guard pid > 1 else { return false }
      var info = proc_bsdinfo()
      let size = Int32(MemoryLayout<proc_bsdinfo>.size)
      guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_pid == UInt32(pid) else { return false }
      let parent = Int32(info.pbi_ppid)
      guard parent != pid else { return false }
      pid = parent
    }
    return false
  }
}

enum MediaOwner: String {
  case spotify
  case youtube
}

enum SpotifyState: String {
  case notRunning
  case paused
  case playing
  case stopped
  case unknown
}

struct BridgeMessage: Codable {
  var type: String
  // Tab zoom is a separate typed operation, never a video/music action. — GPT-6.1 Sol
  var tabZoomRequest: HelloChatTabZoom.Request?
  var tabZoomResult: HelloChatTabZoom.Result?
  var tabZoomNonce: String?
  var tabZoomAdmitted: Bool?
  var bridgeId: String?
  var tabId: Int?
  var title: String?
  var url: String?
  var playing: Bool?
  var reason: String?
  var currentTime: Double?
  var duration: Double?
  var paused: Bool?
  var resumed: Bool?
  // A directional browser seek is deliberately explicit rather than a playback toggle. `seekSeconds`
  // is negative for backwards movement; Agentic Mouse emits exactly -5 or +5.
  var jumpAheadClicked: Bool?
  var sought: Bool?
  var seekSeconds: Double?
  // Agentic Mouse emits only fixed five-percentage-point YouTube volume steps.
  var volumeAdjusted: Bool?
  var volumeDelta: Double?
  var volume: Double?
  var muted: Bool?
  // Agentic Mouse's bounded YouTube speed hold. The opaque token ties begin,
  // renew, and end to one physical press; the content script restores the
  // exact previous rate when the lease expires even if release is lost.
  var holdToken: String?
  var playbackRate: Double?
  var holdLeaseMilliseconds: Int?
  var speedHeld: Bool?
  var previousPlaybackRate: Double?
  // Present only when an explicit sticky-speed unlock must land at 1×.
  // Ordinary hold release omits it and restores the video's exact prior rate.
  var restorePlaybackRate: Double?
  // Chrome mode's held-wheel control traverses per-window activation history rather than the
  // browser's spatial tab strip. Only exact back/forward values cross the native boundary.
  var tabHistoryDirection: String?
  var tabHistoryMoved: Bool?
  // Chrome website shortcuts cross the bridge as a fixed identifier. Only the extension maps that
  // identifier to its allow-listed URL, so no caller can turn this into arbitrary navigation.
  var chromeWebsite: String?
  var chromeWebsiteOpened: Bool?
  // The most-recently-played timestamp (ms) of the tab the EXTENSION chose to pause for a dictation.
  // Echoed back in youtube-pause-result purely so a future "it paused the wrong tab" miss is
  // diagnosable from the single log file — the extension now owns the tab-selection decision.
  var lastPlayedAt: Int?
  var extensionTimestamp: Int?
  var contentTimestamp: Int?
  var lastMediaOwner: String?
  var spotifyState: String?
  var youtubeTabId: Int?
  var accessibilityTrusted: Bool?
  var mediaKeyTapInstalled: Bool?
  var mediaKeyTapError: String?
  var appRunning: Bool?
  var bridgeConnected: Bool?
  var message: String?
  var voiceInkRecordingActive: Bool?
  var voiceInkPausePending: Bool?
  var voiceInkResumePendingTabId: Int?
  var voiceInkResumeAttemptCount: Int?
  var youtubePausedForDictationTabId: Int?
  var nativeTimestamp: Int?
  // A bundled host reports its launch-time build and PID so a newer app can
  // request one exact idle reconnect after Sparkle replaces the bundle.
  var nativeHostBuild: String?
  var nativeHostProcessID: Int?
  // H Chat browser-video control. `requestId` correlates one request with its one reply; `issuedAt`
  // lets every layer reject a delayed command instead of acting on it late. `videoAction` is only
  // explicit playback, capability-gated volume, or the named Reply lifecycle; status has no media effect. — GPT-6.1 Sol
  var requestId: String?
  var videoAction: String?
  var issuedAt: Int?
  var protocolVersion: Int?
  var changed: Bool?
  var capabilities: [String]?
  var volumePercent: Int?
  var confirmed: Bool?
  // Additive H Chat relative volume: an integer percentage-point change and the bound player's level
  // read before the write. Older peers ignore both; capability tokens gate their use. — Claude Opus 5.5
  var volumeDeltaPercent: Int?
  var previousVolumePercent: Int?
  // A Reply owns a separate pause share, never an anonymous recording stop. — GPT-6.1 Sol
  var replyLeaseId: String?
  var leaseActive: Bool?
  var leaseReleased: Bool?
  var leaseConfirmed: Bool?
  var leaseExpiresAt: Int?
  // Previous co-play policy is metadata for the SAME confirmed Play, never another command.
  var preserveMusicState: Bool?
  var bridgeInstanceId: String?
  var bridgePid: Int?
  var musicResumeContext: VideoMusicResumeContext?
  var musicProviderObservation: VideoMusicProviderObservation?
  var spotifySuppression: RecordingSpotifySuppressionEvidence?
  var spotifyFingerprint: String?
  var expiresAt: Int?
  var musicRequiresRestoreRetirement: Bool?
  var musicPreparationConfirmed: Bool?
  var musicExpectedObserverInstanceId: String?
  var musicExpectedObserverPid: Int?
  var musicExpectedObservationSequence: Int?
  var musicExpectedProviderState: String?

  init(type: String) {
    self.type = type
  }
}

// VoiceInk++ dictation IPC contract.
//
// VoiceInk++ (bundle com.ethansk.VoiceInkPlusPlus) POSTs these DistributedNotificationCenter
// notifications from its recorder lifecycle — `recordingStarted` when a dictation recording begins
// and `recordingStopped` when it ends (including cancel; at the recorder layer cancel == stop).
// The menu bar app OBSERVES them and translates them into directional pause/resume of the currently
// playing YouTube tab via the existing Chrome-extension bridge.
//
// Why this lives here (cross-app, no shared framework): DistributedNotificationCenter is a system-
// wide name bus, so the only thing both apps must agree on is the exact notification-name string.
// These constants ARE that contract. The VoiceInk++ side hardcodes the same strings in
// RecordingActivityNotifier.swift — keep the two in sync if the names ever change.
//
// Payload: none required. The menu bar app already knows which YouTube tab is playing (from the
// extension's is-playing reports), so VoiceInk++ posts with no userInfo. We deliberately do NOT
// gate on VoiceInk's own "pause media while recording" toggle here — YouTube is the menu bar app's
// concern, complementary to VoiceInk's PlaybackController (which handles Spotify/Apple Music/
// MediaRemote). YouTube tabs the MediaRemote path can't reliably pause are covered by this path.
enum VoiceInkRecordingNotification {
  static let started = Notification.Name("com.ethansk.voiceink.recordingStarted")
  static let stopped = Notification.Name("com.ethansk.voiceink.recordingStopped")
  // A genuine Primary triple-click ends recorder ownership but deliberately preserves
  // whatever playback state exists at that instant. The bridge must decrement/reset
  // its dictation state without issuing `resume-youtube` or `pause-youtube`.
  static let stoppedPreservingPlayback = Notification.Name(
    "com.ethansk.voiceink.recordingStoppedPreservingPlayback"
  )
}

// Agentic Mouse browser-control IPC contract.
//
// AgenticMouse.app posts one of these fixed DistributedNotificationCenter notifications for a
// physical YouTube scrub ratchet. The bridge owns Chrome/native-host relay and tab targeting, so
// Agentic Mouse never needs to focus Chrome or learn a tab id. The surface remains deliberately
// narrow: exactly five seconds backward or forward, never arbitrary page control.
enum AgenticMouseYouTubeNotification {
  static let playbackToggle = Notification.Name("com.ethansk.agenticmouse.youtube.click")
  static let playbackToggleCapability = "agenticMouseYouTubeToggleV1"
  static let playbackToggleRelayCapability = "relayAgenticMouseYouTubeToggleV1"

  // Ethan's Corsair6/Razer4 + wheel click uses the existing one-shot envelope.
  // Recovered from the legacy8f27e8e feature; reject stale/invalid toggles before relay.
  // Found and fixed by GPT-6.1 Sol. — GPT-6.1 Sol
  static func playbackToggleMessage(_ notification: Notification, now: Int) -> BridgeMessage? {
    guard notification.name == playbackToggle,
          notification.userInfo?["videoAction"] as? String == "togglePlayback",
          let requestId = VideoMusicWire.uuid(notification.userInfo?["requestId"]),
          let issuedAt = VideoMusicWire.integer(notification.userInfo?["issuedAt"]),
          issuedAt <= now, now - issuedAt <= 2_000 else { return nil }
    var message = BridgeMessage(type: "seek-youtube")
    message.seekSeconds = 0
    message.videoAction = "togglePlayback"
    message.requestId = requestId
    message.issuedAt = issuedAt
    return message
  }

  static let jumpAhead = Notification.Name("com.ethansk.agenticmouse.youtube.jumpAhead")
  static let seekBackwardFiveSeconds = Notification.Name(
    "com.ethansk.agenticmouse.youtube.seekBackwardFiveSeconds"
  )
  static let seekBackwardFiveSecondsValue = -5.0
  static let seekForwardFiveSeconds = Notification.Name(
    "com.ethansk.agenticmouse.youtube.seekForwardFiveSeconds"
  )
  static let seekForwardFiveSecondsValue = 5.0

  static func seekSeconds(for name: Notification.Name) -> Double? {
    switch name {
    case seekBackwardFiveSeconds: return seekBackwardFiveSecondsValue
    case seekForwardFiveSeconds: return seekForwardFiveSecondsValue
    default: return nil
    }
  }

  static let volumeDecreaseFivePercent = Notification.Name(
    "com.ethansk.agenticmouse.youtube.volumeDecreaseFivePercent"
  )
  static let volumeIncreaseFivePercent = Notification.Name(
    "com.ethansk.agenticmouse.youtube.volumeIncreaseFivePercent"
  )
  static let volumeStep = 0.05

  static func volumeDelta(for name: Notification.Name) -> Double? {
    switch name {
    case volumeDecreaseFivePercent: return -volumeStep
    case volumeIncreaseFivePercent: return volumeStep
    default: return nil
    }
  }

  static let doubleSpeedHoldBegan = Notification.Name(
    "com.ethansk.agenticmouse.youtube.doubleSpeedHoldBegan"
  )
  static let doubleSpeedHoldRenewed = Notification.Name(
    "com.ethansk.agenticmouse.youtube.doubleSpeedHoldRenewed"
  )
  static let doubleSpeedHoldEnded = Notification.Name(
    "com.ethansk.agenticmouse.youtube.doubleSpeedHoldEnded"
  )
  static let holdTokenKey = "holdToken"
  static let restorePlaybackRateKey = "restorePlaybackRate"
  static let doubleSpeedValue = 2.0
  static let normalSpeedValue = 1.0
  static let holdLeaseMilliseconds = 2_500
}

// Mouse explains a blocked attempt once. Only reply to a fresh, identifiable press the relay
// actually refused. Never infer failure from silence, remember commands or replay on reconnect.
// Found by author unverified. Fixed by GPT-6.3 Astra. — GPT-6.3 Astra
enum AgenticMouseYouTubeRejection {
  static let reply = Notification.Name("com.ethansk.agenticmouse.youtube.rejected")

  static func disconnected(_ notification: Notification) {
    guard let info = receipt(for: notification, now: BridgeNotification.now()) else { return }
    DistributedNotificationCenter.default().postNotificationName(reply, object: nil,
      userInfo: info, deliverImmediately: true)
  }

  static func receipt(for notification: Notification, now: Int) -> [String: Any]? {
    typealias Command = AgenticMouseYouTubeNotification
    guard notification.object == nil, let info = notification.userInfo,
          let time = info["issuedAt"] as? NSNumber, !["f", "d"].contains(String(cString: time.objCType)),
          let issuedAt = VideoMusicWire.integer(time),
          issuedAt <= now, now - issuedAt <= 2_000 else { return nil }
    let action: String
    let id: String
    switch notification.name {
    case Command.playbackToggle:
      guard info.count == 3, info["videoAction"] as? String == "togglePlayback",
            let request = VideoMusicWire.uuid(info["requestId"]) else { return nil }
      action = "togglePlayback"
      id = request
    case Command.seekForwardFiveSeconds, Command.seekBackwardFiveSeconds:
      guard info.count == 2, let request = VideoMusicWire.uuid(info["requestId"]) else { return nil }
      action = notification.name == Command.seekForwardFiveSeconds ? "seekForward" : "seekBackward"
      id = request
    case Command.doubleSpeedHoldBegan:
      guard info.count == 2, let token = VideoMusicWire.uuid(info[Command.holdTokenKey]) else { return nil }
      action = "speedBegin"
      id = token
    default: return nil
    }
    return ["protocolVersion": 1, "requestId": id, "issuedAt": issuedAt,
            "action": action, "reason": "bridgeDisconnected"]
  }
}

// Optional receipts on the existing two five-point notifications. Nil-payload Mouse versions
// retain their one-shot behavior; no status probe can accidentally become a volume step. — GPT-6.1 Sol
enum AgenticMouseYouTubeVolume {
  static let reply = Notification.Name("com.ethansk.agenticmouse.youtube.volumeResult")
  static let receiptCapability = "youtubeVolumeReceiptsV1"
  static let playerCapability = "youtubePlayerVolumeV1"
  static let maximumAge = 2_000

  struct Request {
    let requestId: String
    let issuedAt: Int
    let delta: Double
    let wantsReceipt: Bool
  }

  static func decode(_ notification: Notification, now: Int) -> Request? {
    guard let delta = AgenticMouseYouTubeNotification.volumeDelta(for: notification.name) else { return nil }
    guard let info = notification.userInfo, !info.isEmpty else {
      return Request(requestId: UUID().uuidString, issuedAt: now, delta: delta, wantsReceipt: false)
    }
    guard Set(info.keys.compactMap { $0 as? String }) == Set(["protocolVersion", "requestId", "issuedAt"]),
          info.count == 3,
          let version = info["protocolVersion"] as? NSNumber,
          CFGetTypeID(version) != CFBooleanGetTypeID(), version.doubleValue == 1,
          let rawID = info["requestId"] as? String, UUID(uuidString: rawID) != nil,
          let time = info["issuedAt"] as? NSNumber, CFGetTypeID(time) != CFBooleanGetTypeID(),
          time.doubleValue.isFinite, time.doubleValue >= 0, time.doubleValue < Double(Int.max),
          time.doubleValue.rounded() == time.doubleValue else { return nil }
    return Request(requestId: rawID, issuedAt: time.intValue, delta: delta, wantsReceipt: true)
  }

  static func post(_ request: Request, state: String, reason: String, result: BridgeMessage? = nil) {
    guard request.wantsReceipt else { return }
    var info: [String: Any] = ["protocolVersion": 1, "requestId": request.requestId,
      "issuedAt": request.issuedAt, "volumeDeltaPercent": Int((request.delta * 100).rounded()),
      "state": state, "reason": reason, "capabilities": [receiptCapability]]
    if let result {
      info["volumePercent"] = result.volumePercent
      info["muted"] = result.muted
      info["paused"] = result.paused
      if result.capabilities?.contains(playerCapability) == true {
        info["capabilities"] = [receiptCapability, playerCapability]
      }
    }
    DistributedNotificationCenter.default().postNotificationName(reply, object: nil,
      userInfo: info, deliverImmediately: true)
  }
}

enum AgenticMouseChromeTabHistoryNotification {
  static let back = Notification.Name(
    "com.ethansk.agenticmouse.chrome.tabHistoryBack"
  )
  static let forward = Notification.Name(
    "com.ethansk.agenticmouse.chrome.tabHistoryForward"
  )

  static func direction(for name: Notification.Name) -> String? {
    switch name {
      case back: return "back"
      case forward: return "forward"
      default: return nil
    }
  }
}

enum AgenticMouseChromeWebsite: String, CaseIterable {
  case youtube
  case x
  case facebook
  case github
  case linkedin
  case gemini
  case grok

  static let open = Notification.Name("com.ethansk.agenticmouse.chrome.openWebsite")
  static let websiteKey = "website"

  static func decode(_ notification: Notification) -> Self? {
    guard notification.name == open,
          let rawValue = notification.userInfo?[websiteKey] as? String
    else { return nil }
    return Self(rawValue: rawValue)
  }
}

// H Chat browser-video IPC contract.
//
// H Chat posts `request` with a UUID request id, a fixed action and its issue time (ms since 1970).
// The menu bar app relays a request only while the Chrome bridge heartbeat is fresh; otherwise it
// replies `unavailable` at once. The extension answers status without touching any tab, and answers
// each pause/play once. Replies echo the request id; H Chat ignores ids it is not waiting for, so a
// delayed or duplicate reply cannot replay playback. Nothing here can start a Codex Voice call.
// H Chat's VideoBridge.swift hardcodes the same strings — keep the two in sync.
enum HelloChatVideoNotification {
  static let request = Notification.Name("com.ethansk.hellochat.video.request")
  static let reply = Notification.Name("com.ethansk.hellochat.video.reply")
  static let requestIdKey = "requestId"
  static let actionKey = "action"
  static let issuedAtKey = "issuedAt"
  static let stateKey = "state"
  static let changedKey = "changed"
  static let reasonKey = "reason"
  static let protocolVersionKey = "protocolVersion"
  static let protocolVersion = 1
  // A command older than this is dropped rather than relayed. The extension re-checks the same
  // bound when its serial queue finally runs the command.
  static let maximumRequestAgeMilliseconds = 2_500
  // Both native hops advertise their ability to carry the delta and previous player level.
  // H Chat requires the extension and the final relay to agree before sending adjustVolume. — GPT-6.1 Sol
  static let hostRelativeVolumeCapability = "hostYouTubeRelativeVolume"
  static let relayRelativeVolumeCapability = "relayYouTubeRelativeVolume"
  static let relativeVolumeRange = -100 ... 100
  static let playbackCapability = "videoPlaybackStateV1"
  static let hostPlaybackCapability = "hostVideoPlaybackStateV1"
  static let relayPlaybackCapability = "relayVideoPlaybackStateV1"


  enum Action: String, CaseIterable {
    case status, playbackStatus
    case replyHoldAcquire, replyHoldRenew, replyHoldRelease

    var isReplyHold: Bool {
      self == .replyHoldAcquire || self == .replyHoldRenew || self == .replyHoldRelease
    }
    case pause
    case play
    case setVolume, adjustVolume
    // H Chat probes and rewinds use the same typed end-to-end contract. — GPT-6.1 Sol
    case rewindStatus, seekStatus, rewindFive, rewindTen, rewind
  }

  // Ethan: "Should never drop my commands." A recognizable rejected request
  // receives its own failure; malformed identities cannot claim another owner.
  static func rejectionIdentity(requestId: String?, action: String?) -> (requestId: String, action: String)? {
    guard let rawId = requestId, let id = UUID(uuidString: rawId)?.uuidString,
          let action, !action.isEmpty, action.utf8.count <= 64 else { return nil }
    func letter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
    let bytes = Array(action.utf8)
    guard let first = bytes.first, letter(first),
          bytes.dropFirst().allSatisfy({ letter($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
    return (id, action)
  }

  @discardableResult
  static func reject(requestId: String?, action: String?, reason: String, replyLeaseId: String?) -> Bool {
    guard let identity = rejectionIdentity(requestId: requestId, action: action) else { return false }
    postReply(requestId: identity.requestId, action: identity.action, state: .rejected,
      reason: reason, protocolVersion: protocolVersion, confirmed: false,
      replyLeaseId: replyLeaseId.flatMap { UUID(uuidString: $0)?.uuidString })
    return true
  }

  enum ReplyState: String {
    case available    // status: a compatible extension answered
    case unavailable  // the Chrome bridge is not connected
    case done         // pause/play finished; see changed + reason
    case rejected     // malformed or stale request; nothing was sent to Chrome
  }

  struct Request: Equatable {
    let requestId: String
    let action: Action
    let issuedAt: Int
    let volumePercent: Int?
    let replyLeaseId: String?
    var volumeDeltaPercent: Int? = nil
    var preserveMusicState: Bool = false
    var seekSeconds: Double? = nil
  }

  static func decodeRequest(_ notification: Notification) -> Request? {
    guard notification.name == request,
          let rawId = notification.userInfo?[requestIdKey] as? String,
          let requestId = UUID(uuidString: rawId)?.uuidString,
          let rawAction = notification.userInfo?[actionKey] as? String,
          let action = Action(rawValue: rawAction),
          let issuedAt = (notification.userInfo?[issuedAtKey] as? NSNumber)?.intValue
    else { return nil }
    var seconds: Double?
    if action == .playbackStatus || action == .rewind || action == .rewindFive || action == .rewindTen || action == .rewindStatus || action == .seekStatus {
      guard let clock = notification.userInfo?[issuedAtKey] as? NSNumber,
            CFGetTypeID(clock) != CFBooleanGetTypeID(), clock.doubleValue.isFinite,
            clock.doubleValue.rounded() == clock.doubleValue, issuedAt >= 0 else { return nil }
      if action == .rewind {
        guard let number = notification.userInfo?["seekSeconds"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
              number.doubleValue.rounded() == number.doubleValue,
              (-3600 ... -1).contains(number.doubleValue) else { return nil }
        seconds = number.doubleValue
      } else if notification.userInfo?["seekSeconds"] != nil { return nil }
    }
    if action == .playbackStatus, let fields = notification.userInfo {
      let keys = Set(fields.keys.compactMap { $0 as? String })
      guard keys.count == fields.count, keys.isSubset(of: Set([requestIdKey, actionKey, issuedAtKey])) else { return nil }
    }
    var replyLeaseId: String?
    if action.isReplyHold {
      guard let clock = notification.userInfo?[issuedAtKey] as? NSNumber,
            CFGetTypeID(clock) != CFBooleanGetTypeID(), clock.doubleValue.isFinite,
            clock.doubleValue.rounded() == clock.doubleValue, issuedAt >= 0,
            let rawLease = notification.userInfo?["replyLeaseId"] as? String,
            let lease = UUID(uuidString: rawLease)?.uuidString
      else { return nil }
      replyLeaseId = lease
    }
    let volume = notification.userInfo?["volumePercent"] as? NSNumber
    if action == .setVolume {
      guard let clock = notification.userInfo?[issuedAtKey] as? NSNumber,
            CFGetTypeID(clock) != CFBooleanGetTypeID(), clock.doubleValue.isFinite,
            clock.doubleValue.rounded() == clock.doubleValue, issuedAt >= 0,
            let volume, CFGetTypeID(volume) != CFBooleanGetTypeID(), volume.doubleValue.isFinite,
            volume.doubleValue.rounded() == volume.doubleValue, (0...100).contains(volume.doubleValue) else { return nil }
    }
    var delta: Int?
    if action == .adjustVolume {
      guard let clock = notification.userInfo?[issuedAtKey] as? NSNumber,
            CFGetTypeID(clock) != CFBooleanGetTypeID(), clock.doubleValue.isFinite,
            clock.doubleValue.rounded() == clock.doubleValue, issuedAt >= 0,
            notification.userInfo?["volumePercent"] == nil,
            let number = notification.userInfo?["volumeDeltaPercent"] as? NSNumber,
            CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
            number.doubleValue.rounded() == number.doubleValue,
            relativeVolumeRange.contains(Int(exactly: number.doubleValue) ?? .min)
      else { return nil }
      delta = number.intValue
    }
    var preserveMusic = false
    if let raw = notification.userInfo?["preserveMusicState"] {
      guard action == .play, let number = raw as? NSNumber,
        CFGetTypeID(number) == CFBooleanGetTypeID(),
        VideoMusicWire.integer(notification.userInfo?[issuedAtKey]) == issuedAt else { return nil }
      preserveMusic = number.boolValue
    }
    return Request(requestId: requestId, action: action, issuedAt: issuedAt, volumePercent: action == .setVolume ? volume?.intValue : nil, replyLeaseId: replyLeaseId, volumeDeltaPercent: delta, preserveMusicState: preserveMusic, seekSeconds: seconds)
  }

  static func isFresh(issuedAt: Int, now: Int) -> Bool {
    // Allow a little clock skew forwards; never accept an old command.
    // Reject invalid clocks before subtraction, including Int.min from malformed
    // local messages; neither a bad request nor its failure reply may crash us.
    guard issuedAt >= 0, now >= 0 else { return false }
    return now - issuedAt <= maximumRequestAgeMilliseconds && issuedAt - now <= 1_000
  }

  static func postReply(
    requestId: String,
    action: String,
    state: ReplyState,
    changed: Bool? = nil,
    reason: String? = nil,
    protocolVersion: Int? = nil,
    movedSeconds: Double? = nil,
    capabilities: [String]? = nil,
    volumePercent: Int? = nil,
    playing: Bool? = nil, paused: Bool? = nil, muted: Bool? = nil, confirmed: Bool? = nil,
    replyLeaseId: String? = nil, leaseActive: Bool? = nil, leaseReleased: Bool? = nil,
    leaseExpiresAt: Int? = nil, resumed: Bool? = nil, leaseConfirmed: Bool? = nil,
    previousVolumePercent: Int? = nil,
    bridgeInstanceId: String? = nil, bridgePid: Int? = nil,
    musicResumeContext: VideoMusicResumeContext? = nil, observedAt: Int? = nil
  ) {
    var userInfo: [String: Any] = [
      requestIdKey: requestId,
      actionKey: action,
      stateKey: state.rawValue,
    ]
    if let changed { userInfo[changedKey] = changed }
    if let reason { userInfo[reasonKey] = reason }
    if let protocolVersion { userInfo[protocolVersionKey] = protocolVersion }
    if let movedSeconds { userInfo["movedSeconds"] = movedSeconds }
    if let capabilities { userInfo["capabilities"] = capabilities }
    if let volumePercent { userInfo["volumePercent"] = volumePercent }
    if let playing { userInfo["playing"] = playing }
    if let paused { userInfo["paused"] = paused }
    if let muted { userInfo["muted"] = muted }
    if let confirmed { userInfo["confirmed"] = confirmed }
    if let observedAt { userInfo["observedAt"] = observedAt }
    if let replyLeaseId { userInfo["replyLeaseId"] = replyLeaseId }
    if let leaseActive { userInfo["leaseActive"] = leaseActive }
    if let leaseReleased { userInfo["leaseReleased"] = leaseReleased }
    if let leaseConfirmed { userInfo["leaseConfirmed"] = leaseConfirmed }
    if let leaseExpiresAt { userInfo["leaseExpiresAt"] = leaseExpiresAt }
    if let resumed { userInfo["resumed"] = resumed }
    if let previousVolumePercent { userInfo["previousVolumePercent"] = previousVolumePercent }
    if let bridgeInstanceId { userInfo["bridgeInstanceId"] = bridgeInstanceId }
    if let bridgePid { userInfo["bridgePid"] = bridgePid }
    if let context = musicResumeContext, let data = try? JSONEncoder().encode(context),
       let dictionary = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
      userInfo["musicResumeContext"] = dictionary
    }
    DistributedNotificationCenter.default().postNotificationName(
      reply,
      object: nil,
      userInfo: userInfo,
      deliverImmediately: true,
    )
  }
}

// Portable field rules live in protocol/video-music-resume-v1.json; all identities
// are opaque. Provider reads remain in H Chat's existing native owner. — GPT-6.1 Sol
struct VideoMusicResumeContext: Codable, Equatable {
  var version: Int
  var videoContextId: String
  var contextId: String
  var policy: String
  var spotifyFingerprint: String?
  var observationEpoch: Int
  var observedAt: Int
  var validUntil: Int
}

struct VideoMusicProviderObservation: Codable, Equatable {
  var protocolVersion: Int
  var bridgeInstanceId: String
  var observerInstanceId: String
  var observerPid: Int
  var observationSequence: Int
  var observedAt: Int
  var state: String
  var spotifyFingerprint: String?
  var requestId: String?
}

struct RecordingSpotifySuppressionEvidence: Codable, Equatable {
  var agentFlowInstanceId: String
  var agentFlowPid: Int
  var eventSequence: Int
  var observedAt: Int
  var phase: String
  var leaseId: String?
  var spotifyFingerprint: String?
  var suppressionActive: Bool? = nil
}

enum VideoMusicWire {
  static let capability = VideoMusicProtocol.capability
  static let hostCapability = VideoMusicProtocol.hostCapability
  static let providerEvent = Notification.Name(VideoMusicProtocol.providerEvent)
  static let snapshotRequest = Notification.Name(VideoMusicProtocol.snapshotRequest)
  static let suppressionEvent = Notification.Name(VideoMusicProtocol.recordingEvent)
  static let suppressionRequest = Notification.Name(VideoMusicProtocol.recordingRequest)
  static let suppressionReply = Notification.Name(VideoMusicProtocol.recordingReply)
  static func integer(_ value: Any?) -> Int? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
      n.doubleValue.isFinite, n.doubleValue.rounded() == n.doubleValue,
      (0...9_007_199_254_740_991.0).contains(n.doubleValue) else { return nil }
    return Int(exactly: n.doubleValue)
  }
  static func uuid(_ value: Any?) -> String? {
    guard let text = value as? String, text.count == 36 else { return nil }
    return UUID(uuidString: text)?.uuidString
  }
  static func fingerprint(_ value: Any?) -> String? {
    guard let s = value as? String, s.utf8.count == 64,
      s.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
    return s
  }
  static func provider(_ info: [AnyHashable: Any], bridgeInstance: String) -> VideoMusicProviderObservation? {
    guard integer(info["protocolVersion"]) == 1,
      uuid(info["bridgeInstanceId"]) == bridgeInstance,
      let observer = uuid(info["observerInstanceId"]), let pid = integer(info["observerPid"]),
      let nativePID = pid_t(exactly: pid), nativePID > 0,
      let sequence = integer(info["observationSequence"]), let time = integer(info["observedAt"]),
      let state = info["state"] as? String,
      ["playing", "paused", "stopped", "notRunning", "unknown"].contains(state)
    else { return nil }
    let fingerprint = info["spotifyFingerprint"].flatMap(Self.fingerprint)
    if info["spotifyFingerprint"] != nil && fingerprint == nil { return nil }
    let request = info["requestId"].flatMap(Self.uuid)
    if info["requestId"] != nil && request == nil { return nil }
    return VideoMusicProviderObservation(protocolVersion: 1, bridgeInstanceId: bridgeInstance,
      observerInstanceId: observer, observerPid: pid, observationSequence: sequence,
      observedAt: time, state: state, spotifyFingerprint: fingerprint, requestId: request)
  }
}

enum BridgeNotification { // Previously YoutubeSpotifyMediaKeyShared.swift; keep these protocol names stable for Agent Flow, Agentic Mouse and spoken reminders.
  static let bridgeToApp = Notification.Name("com.ethan.youtubeSpotifyMediaKey.bridgeToApp")
  static let appToBridge = Notification.Name("com.ethan.youtubeSpotifyMediaKey.appToBridge")
  static let payloadKey = "payload"

  static func now() -> Int {
    Int(Date().timeIntervalSince1970 * 1000)
  }

  static func post(_ message: BridgeMessage, name: Notification.Name) {
    do {
      let payload = try JSONEncoder().encode(message)

      guard let json = String(data: payload, encoding: .utf8) else {
        log("Could not encode distributed bridge payload as UTF-8.")
        return
      }

      DistributedNotificationCenter.default().postNotificationName(
        name,
        object: nil,
        userInfo: [payloadKey: json],
        deliverImmediately: true,
      )
    } catch {
      log("Could not encode distributed bridge message: \(error)")
    }
  }

  static func decode(_ notification: Notification) -> BridgeMessage? {
    guard let json = notification.userInfo?[payloadKey] as? String,
          let data = json.data(using: .utf8)
    else {
      return nil
    }

    do {
      return try JSONDecoder().decode(BridgeMessage.self, from: data)
    } catch {
      log("Could not decode distributed bridge message: \(error)")
      return nil
    }
  }
}

// -- Unified log file + self-pruning ------------------------------------------------------------
//
// WHY this shape: every layer (menu-bar app, native host, and — funnelled via the native host's
// `client-log` — the Chrome extension) writes into ONE tailable file so the whole pause/resume chain
// interleaves in a single timeline. Ethan asked for "as much debug logging as we want" WITHOUT the
// file growing unbounded, so every line is stamped with an ISO8601 timestamp up front and the file
// self-prunes to a 30-day window (see pruneLog below). The timestamp MUST be the first token on the
// line so the pruner can parse it cheaply.
//
// logComponent identifies which binary emitted the line ("app" for the menu-bar app, "native-host"
// for the bridge host). Each binary sets this once at startup. Extension lines arrive through the
// native host already carrying their own `[ext:...]` sub-tag inside the message, so component=
// native-host + that sub-tag disambiguates all three sources.
var logComponent = "app"

private let logRetentionSeconds: TimeInterval = 30 * 24 * 60 * 60 // 30 days — Ethan's requested window.
private let logURL = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Logs/youtube-spotify-media-key.log")

// ISO8601 formatter with millisecond precision, reused (creating one per line is expensive and this
// runs on the hot logging path). Fractional seconds keep sub-second ordering visible for race debugging.
private let logTimestampFormatter: ISO8601DateFormatter = {
  let formatter = ISO8601DateFormatter()
  formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  return formatter
}()

// Opportunistic-prune bookkeeping: prune every N writes so growth is bounded even between the daily
// timer ticks. Guarded by a lock because both the reader thread (native host stdin) and the main
// thread can call log().
private let logWriteLock = NSLock()
private var logWritesSincePrune = 0
private let logWritesBetweenPrunes = 4000

func log(_ message: String) {
  let timestamp = logTimestampFormatter.string(from: Date())
  let line = "\(timestamp) [\(logComponent)] \(message)\n"

  NSLog("%@", line.trimmingCharacters(in: .newlines))
  if !FileManager.default.fileExists(atPath: logURL.path) {
    FileManager.default.createFile(atPath: logURL.path, contents: nil)
  }
  if let data = line.data(using: .utf8) {
    let descriptor = Darwin.open(logURL.path, O_WRONLY | O_APPEND) // Both helper processes append here; O_APPEND prevents one seek/write pair from overwriting the other.
    if descriptor >= 0 {
      let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
      handle.write(data)
      handle.closeFile()
    }
  }
  FileHandle.standardError.write(Data(line.utf8))

  // Opportunistic prune: cheap counter, occasional rewrite. Keeps the file bounded between the daily
  // scheduled prunes (e.g. a marathon dictation session that writes tens of thousands of lines).
  logWriteLock.lock()
  logWritesSincePrune += 1
  let shouldPrune = logWritesSincePrune >= logWritesBetweenPrunes
  if shouldPrune {
    logWritesSincePrune = 0
  }
  logWriteLock.unlock()

  if shouldPrune {
    pruneLog()
  }
}

// Drop every line older than the 30-day retention window and atomically rewrite the file. Robust by
// design because this runs unattended and must NEVER corrupt the log or crash a binary:
//   - Streams one line at a time, keeps a line if its leading ISO8601 timestamp parses AND is within the
//     window. Lines with NO parseable timestamp (legacy pre-timestamp backlog, or a rare multi-line
//     entry continuation) are kept ONLY if they fall in the tail safety window — this drops the huge
//     ancient timestampless backlog on the first run while never dropping recent context.
//   - Writes to a sibling temp file then atomically renames over the original, so a crash mid-write
//     leaves the original intact.
//   - Any failure is swallowed (best-effort): a pruning error must never take down logging itself.
func pruneLog() {
  guard let input = fopen(logURL.path, "r") else { return }
  defer { fclose(input) }
  var lineBuffer: UnsafeMutablePointer<CChar>?
  var lineCapacity = 0
  defer { free(lineBuffer) }

  // Count entries without retaining their text. The final empty entry still counts, matching the
  // previous split-on-newline behavior and its existing tail safety window.
  var totalCount = 0
  var endedWithNewline = false
  while true {
    let length = getline(&lineBuffer, &lineCapacity, input)
    if length < 0 { break }
    totalCount += 1
    if let lineBuffer { endedWithNewline = lineBuffer[length - 1] == 10 }
  }
  guard ferror(input) == 0, fseek(input, 0, SEEK_SET) == 0 else { return }
  if endedWithNewline { totalCount += 1 }

  // Tail safety window for timestampless lines: keep at most this many entries from the end. This
  // collapses the old timestampless backlog while keeping recent multi-line context.
  let tailKeepWindow = 3000
  let cutoff = Date().addingTimeInterval(-logRetentionSeconds)
  let tempURL = logURL.deletingLastPathComponent()
    .appendingPathComponent("youtube-spotify-media-key.log.prune-\(UUID().uuidString)")
  guard let output = fopen(tempURL.path, "w") else { return }
  defer {
    fclose(output)
    try? FileManager.default.removeItem(at: tempURL) // A read, write or replace failure leaves the original intact; discard only this unfinished output.
  }
  var index = 0
  var changed = false
  var retainedAnyLine = false
  var lastRetainedLineEndedWithNewline = true
  while true {
    let length = getline(&lineBuffer, &lineCapacity, input)
    if length < 0 { break }
    guard let lineBuffer else { return }
    let succeeded = autoreleasepool { // Release Foundation parsing objects per line, rather than retaining a whole log's temporary allocations.
      let isEmpty = length == 1 && lineBuffer[0] == 10
      let line = String(decoding: Data(bytes: lineBuffer, count: length), as: UTF8.self) // A torn UTF-8 body must not disable retention; retained bytes are copied unchanged below.
      let keep: Bool
      if isEmpty {
        keep = false
      } else if let timestamp = parseLeadingTimestamp(line) {
        keep = timestamp >= cutoff // Precise path: drop only entries older than the existing 30-day window.
      } else {
        keep = index >= totalCount - tailKeepWindow // No parseable timestamp: retain only recent-by-position context.
      }
      if keep {
        guard fwrite(lineBuffer, 1, length, output) == length else { return false }
        retainedAnyLine = true
        lastRetainedLineEndedWithNewline = lineBuffer[length - 1] == 10
      } else {
        changed = true
      }
      return true
    }
    guard succeeded else { return }
    index += 1
  }
  guard ferror(input) == 0, changed else { return } // Keeping everything must not rewrite the file or create an unnecessary replace window.
  if retainedAnyLine && !lastRetainedLineEndedWithNewline {
    guard fputc(10, output) != EOF else { return } // A rewritten file ends with one newline, as the previous join-and-append implementation did.
  }
  guard fflush(output) == 0 else { return }
  do {
    _ = try FileManager.default.replaceItemAt(logURL, withItemAt: tempURL) // Atomic replace: readers never observe a half-written log.
  } catch {
    return // Best-effort pruning never takes down logging; the deferred cleanup removes only the failed temporary output.
  }
}

// Parse the ISO8601 timestamp that log() writes as the first whitespace-delimited token. Returns nil
// for any line that doesn't start with a parseable timestamp (handled as "timestampless" by pruneLog).
private func parseLeadingTimestamp(_ line: String) -> Date? {
  guard let spaceIndex = line.firstIndex(of: " ") else {
    return nil
  }
  let token = String(line[line.startIndex..<spaceIndex])
  guard token.contains(".") else { return nil } // Preserve the existing fractional-second timestamp requirement.
  return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(token) // This Foundation value parser avoids the per-line Objective-C formatter cost on large logs.
}
