// Relays the narrow Agent Flow/Chrome wire protocol; scripts/build.sh builds this native messaging host. — GPT-6.1 Sol
import Foundation

private final class NativeBridgeController { // Previously YoutubeSpotifyMediaKeyNativeHost.swift; this is the Agent Flow Bridge Host.
  private let bridgeId = UUID().uuidString
  private let input = FileHandle.standardInput
  private let output = FileHandle.standardOutput
  private let outputLock = NSLock()
  private let launchBuild: String? = {
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app", let bundle = Bundle(url: app),
          bundle.bundleIdentifier == "com.ethan.youtubeSpotifyMediaKey" else { return nil }
    return bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
  }()
  private var heartbeatTimer: Timer?
  private var statusFallbackTimer: Timer?
  private var logPruneTimer: Timer?
  private var lastForwardedStatusAt = Date.distantPast
  private var tabZoomRequests = HelloChatTabZoom.Requests()
  private var pendingTabZoom: [String: HelloChatTabZoom.Request] = [:]

  func run() {
    // Tag every line this binary writes as native-host (the extension's funnelled lines still carry
    // their own [ext:...] sub-tag inside the message). Also prune the shared log to the 30-day window
    // once at startup so a long-idle machine trims stale lines the moment the bridge comes up.
    logComponent = "native-host"
    pruneLog()
    startLogPruning()
    observeMenuBarApp()
    startInputReader()
    startHeartbeat()
    postBridgeMessage(type: "bridge-ready")
    RunLoop.current.run()
  }

  // Daily self-prune of the shared log. The native host is the always-on process and receives the
  // high-volume extension funnel, so it owns the scheduled prune; log() also prunes opportunistically
  // by write-count so growth is bounded between these daily ticks.
  private func startLogPruning() {
    logPruneTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { _ in
      pruneLog()
    }
  }

  private func observeMenuBarApp() {
    DistributedNotificationCenter.default().addObserver(
      self,
      selector: #selector(handleAppNotification(_:)),
      name: BridgeNotification.appToBridge,
      object: nil,
    )
  }

  private func startInputReader() {
    Thread.detachNewThread { [weak self] in
      self?.readLoop()
    }
  }

  private func startHeartbeat() {
    heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
      self?.postBridgeMessage(type: "bridge-heartbeat")
    }
  }

  private func readLoop() {
    while true {
      // Memory fix — one autorelease pool per Chrome message. This detached thread never returns to
      // a run loop, so without an explicit pool nothing ever drains what it autoreleases.
      // FileHandle.readData(ofLength:) returns an autoreleased NSData backed by an 8 KB pipe-read
      // buffer (even for the 4-byte header), so every message used to strand ~16 KB in MALLOC_SMALL
      // for the life of the process: an eight-day host reached a 4.3 GB footprint. Popping the pool
      // here frees both buffers once the message is decoded. The decoded BridgeMessage is a value
      // type that holds no reference to them, and the serial read → main-queue hand-off order is
      // unchanged.
      autoreleasepool {
        let header = input.readData(ofLength: 4)

        if header.isEmpty {
          postBridgeMessage(type: "bridge-disconnected")
          exit(0)
        }

        guard header.count == 4 else {
          log("Received truncated native messaging header.")
          postBridgeMessage(type: "bridge-disconnected")
          exit(1)
        }

        let messageLength = Self.nativeMessageLength(from: header)
        let messageData = input.readData(ofLength: Int(messageLength))

        guard messageData.count == Int(messageLength) else {
          log("Received truncated native messaging body.")
          postBridgeMessage(type: "bridge-disconnected")
          exit(1)
        }

        do {
          let message = try JSONDecoder().decode(BridgeMessage.self, from: messageData)

          DispatchQueue.main.async { [weak self] in
            self?.handleChromeMessage(message)
          }
        } catch {
          log("Could not decode native message: \(error)")
        }
      }
    }
  }

  private func handleChromeMessage(_ message: BridgeMessage) {
    switch message.type {
      case "hellochat-tab-zoom-admission-request":
        guard let request = message.tabZoomRequest, let nonce = message.tabZoomNonce,
              UUID(uuidString: nonce) != nil, message.bridgeId == bridgeId else { return }
        var response = BridgeMessage(type: "hellochat-tab-zoom-admission-result")
        response.bridgeId = bridgeId
        response.requestId = request.requestId
        response.tabZoomNonce = nonce
        response.tabZoomAdmitted = pendingTabZoom[request.requestId.lowercased()] == request &&
          request.isFresh(now: BridgeNotification.now()) && ChromeTabZoomContext.isCurrent(request, requireChromeAncestor: true)
        sendNativeMessage(response)

      case "hellochat-tab-zoom-result":
        guard var result = message.tabZoomResult,
              let request = pendingTabZoom.removeValue(forKey: result.requestId.lowercased()),
              result.protocolVersion == 1, result.action == request.action else { return }
        if !request.isFresh(now: BridgeNotification.now()) || !ChromeTabZoomContext.isCurrent(request, requireChromeAncestor: true) {
          result.state = result.attempted ? .uncertain : .rejected
          result.confirmed = false
          result.changed = false
          result.reason = "native-context-changed"
          result.providerBinding = nil
        }
        if result.capabilities.contains(HelloChatTabZoom.workerCapability) { result.capabilities.append(HelloChatTabZoom.hostCapability) }
        var reply = BridgeMessage(type: "hellochat-tab-zoom-result")
        reply.tabZoomResult = result
        postBridgeMessage(reply)
      case "extension-ready":
        postBridgeMessage(type: "extension-ready")
        requestMenuBarStatus()

      case "status-request":
        requestMenuBarStatus()

      case "youtube-state":
        postBridgeMessage(message)

      case "youtube-pause-result":
        // Log the raw Chrome pause outcome (paused + reason) as it crosses the bridge. This is a
        // key diagnostic line: `reason` tells us WHY a pause did/did not happen (e.g. "not-playing",
        // "no-youtube-tab-paused", "paused-2-tab(s)") which is otherwise invisible in the menu-bar
        // log. Funnels into the same file as everything else so the whole chain is one timeline.
        log("Chrome→app youtube-pause-result tab=\(message.tabId.map { String($0) } ?? "nil") lastPlayedAt=\(message.lastPlayedAt.map { String($0) } ?? "nil") paused=\(message.paused.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "youtube-resume-result":
        log("Chrome→app youtube-resume-result tab=\(message.tabId.map { String($0) } ?? "nil") resumed=\(message.resumed.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "youtube-jump-ahead-result":
        postBridgeMessage(message)

      case "youtube-seek-result":
        log("Chrome→app youtube-seek-result tab=\(message.tabId.map { String($0) } ?? "nil") sought=\(message.sought.map { String($0) } ?? "nil") seconds=\(message.seekSeconds.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "youtube-volume-result":
        log("Chrome→app youtube-volume-result tab=\(message.tabId.map { String($0) } ?? "nil") adjusted=\(message.volumeAdjusted.map { String($0) } ?? "nil") delta=\(message.volumeDelta.map { String($0) } ?? "nil") volume=\(message.volume.map { String($0) } ?? "nil") muted=\(message.muted.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "youtube-speed-hold-result":
        log("Chrome→app youtube-speed-hold-result tab=\(message.tabId.map { String($0) } ?? "nil") held=\(message.speedHeld.map { String($0) } ?? "nil") rate=\(message.playbackRate.map { String($0) } ?? "nil") previous=\(message.previousPlaybackRate.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "chrome-tab-history-result":
        log("Chrome→app chrome-tab-history-result direction=\(message.tabHistoryDirection ?? "nil") moved=\(message.tabHistoryMoved.map { String($0) } ?? "nil") tab=\(message.tabId.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "chrome-website-result":
        log("Chrome→app chrome-website-result website=\(message.chromeWebsite ?? "nil") opened=\(message.chromeWebsiteOpened.map { String($0) } ?? "nil") tab=\(message.tabId.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        postBridgeMessage(message)

      case "youtube-tab-closed":
        postBridgeMessage(message)

      // H Chat browser-video replies. The menu bar app relays them to H Chat by request id.
      case "hellochat-video-status":
        // This host decodes and forwards volumeDeltaPercent/previousVolumePercent. An older host
        // never adds the token, so H Chat never sends it a relative change. — Claude Opus 5.5
        var status = message
        if var caps = status.capabilities, caps.contains(HelloChatVideoNotification.playbackCapability),
           !caps.contains(HelloChatVideoNotification.hostPlaybackCapability) {
          caps.append(HelloChatVideoNotification.hostPlaybackCapability)
          status.capabilities = caps
        }
        if var capabilities = status.capabilities, !capabilities.contains(HelloChatVideoNotification.hostRelativeVolumeCapability) {
          capabilities.append(HelloChatVideoNotification.hostRelativeVolumeCapability)
          status.capabilities = capabilities
        }
        if var capabilities = status.capabilities, capabilities.contains(VideoMusicWire.capability),
           !capabilities.contains(VideoMusicWire.hostCapability) {
          capabilities.append(VideoMusicWire.hostCapability)
          status.capabilities = capabilities
        }
        postBridgeMessage(status)

      case "video-music-prepare":
        postBridgeMessage(message)

      case "hellochat-video-result":
        log("Chrome→app hellochat-video-result action=\(message.videoAction ?? "nil") changed=\(message.changed.map { String($0) } ?? "nil") tab=\(message.tabId.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        var result = message
        if var caps = result.capabilities, caps.contains(HelloChatVideoNotification.playbackCapability),
           !caps.contains(HelloChatVideoNotification.hostPlaybackCapability) {
          caps.append(HelloChatVideoNotification.hostPlaybackCapability)
          result.capabilities = caps
        }
        if var capabilities = result.capabilities, capabilities.contains(VideoMusicWire.capability),
           !capabilities.contains(VideoMusicWire.hostCapability) {
          capabilities.append(VideoMusicWire.hostCapability)
          result.capabilities = capabilities
        }
        postBridgeMessage(result)

      // Persistent log funnel for the Chrome extension (background.js + content-script.js). The
      // extension's own console.* logs are ephemeral (they vanish when the MV3 service worker sleeps
      // or DevTools closes), which made the extension the blind spot for the intermittent
      // "second dictation didn't pause" flake. The extension now ships every meaningful event to the
      // native host as a `client-log` message; we write it into the SAME log file the app uses
      // (~/Library/Logs/youtube-spotify-media-key.log) so app + extension events interleave with
      // timestamps in one tailable file. We deliberately do NOT forward these to the menu-bar app
      // (they're log-only, not bridge control messages).
      case "client-log":
        log("[ext:\(message.reason ?? "?")] \(message.message ?? "")")

      default:
        log("Ignoring unknown Chrome bridge message type: \(message.type)")
    }
  }

  @objc private func handleAppNotification(_ notification: Notification) {
    guard let message = BridgeNotification.decode(notification) else {
      if let payload = notification.userInfo?[BridgeNotification.payloadKey] as? String, payload.utf8.count <= 8192,
         let data = payload.data(using: .utf8), let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
         raw["bridgeId"] as? String == bridgeId, raw["type"] as? String == "hellochat-tab-zoom-request",
         let request = raw["tabZoomRequest"] as? [String: Any] { HelloChatTabZoom.rejectMalformed(request) }
      // A bad argument type can fail Codable before the typed checks below.
      // Only this exact host may decline a recognizable video request; never
      // manufacture an acknowledgement for a broadcast or another host.
      if notification.name == BridgeNotification.appToBridge,
         let json = notification.userInfo?[BridgeNotification.payloadKey] as? String,
         let data = json.data(using: .utf8),
         let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
         raw["bridgeId"] as? String == bridgeId,
         let type = raw["type"] as? String,
         type == "hellochat-video-command" || type == "hellochat-video-status-request" {
        HelloChatVideoNotification.reject(requestId: raw["requestId"] as? String,
          action: type == "hellochat-video-status-request" ? HelloChatVideoNotification.Action.status.rawValue : raw["videoAction"] as? String,
          reason: "invalid-request", replyLeaseId: raw["replyLeaseId"] as? String)
      }
      return
    }

    if let messageBridgeId = message.bridgeId, messageBridgeId != bridgeId {
      return
    }

    switch message.type {
      case "hellochat-tab-zoom-request":
        guard message.bridgeId == bridgeId, let request = message.tabZoomRequest else { return }
        let now = BridgeNotification.now()
        pendingTabZoom = pendingTabZoom.filter { $0.value.issuedAt + 5000 >= now }
        let reason = tabZoomRequests.admit(request, now: now) ??
          (pendingTabZoom.count >= 64 ? "request-capacity" :
            ChromeTabZoomContext.isCurrent(request, requireChromeAncestor: true) ? nil : "native-context-changed")
        if let reason {
          var response = BridgeMessage(type: "hellochat-tab-zoom-result")
          response.tabZoomResult = .refusal(request, reason)
          postBridgeMessage(response)
          return
        }
        pendingTabZoom[request.requestId.lowercased()] = request
        sendNativeMessage(message)
      case "host-upgrade-reconnect":
        let now = BridgeNotification.now()
        guard let launchBuild, message.bridgeId == bridgeId, message.nativeHostBuild == launchBuild,
              message.nativeHostProcessID == Int(getpid()),
              let requestID = message.requestId, UUID(uuidString: requestID) != nil,
              let issued = message.issuedAt,
              issued <= now, issued >= now - 2500 else { return }
        postBridgeMessage(type: "bridge-disconnected")
        exit(0)

      case "video-music-prepared", "video-music-provider-observation", "video-music-recording-evidence":
        sendNativeMessage(message)

      case "host-status":
        lastForwardedStatusAt = Date()
        sendNativeMessage(message)

      case "toggle-youtube":
        sendNativeMessage(message)

      // VoiceInk dictation triggers: the menu bar app emits these directional commands on
      // recording start/stop. They MUST be in this forwarding whitelist or the host silently
      // drops them (the `default: return` below). See background.js / content-script.js for the
      // "pause only if playing / resume only what we paused" contract.
      case "pause-youtube":
        log("app→Chrome pause-youtube tab=\(message.tabId.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        sendNativeMessage(message)

      case "resume-youtube":
        log("app→Chrome resume-youtube tab=\(message.tabId.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        sendNativeMessage(message)

      // Primary triple-click still has to balance the extension's dictation depth, but it must not
      // turn a video on or off. Keep this as a separate allowlisted command: mapping it to ordinary
      // resume would violate playback preservation, while omitting it would strand bridge ownership.
      case "finish-dictation-preserving-playback":
        log("app→Chrome finish-dictation-preserving-playback reason=\(message.reason ?? "")")
        sendNativeMessage(message)

      case "jump-ahead-youtube":
        sendNativeMessage(message)

      case "seek-youtube":
        // This is the fixed-width Agentic Mouse scrub command. The extension selects the YouTube target
        // using the same PiP/active/audible/recency invariants as VoiceInk pause; no Chrome focus or
        // Accessibility interaction is involved.
        log("app→Chrome seek-youtube seconds=\(message.seekSeconds.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        sendNativeMessage(message)

      case "adjust-youtube-volume":
        log("app→Chrome adjust-youtube-volume delta=\(message.volumeDelta.map { String($0) } ?? "nil") reason=\(message.reason ?? "")")
        sendNativeMessage(message)

      case "begin-youtube-speed-hold", "renew-youtube-speed-hold", "end-youtube-speed-hold":
        if message.type != "renew-youtube-speed-hold" {
          log("app→Chrome \(message.type) token=\(message.holdToken == nil ? "nil" : "present") rate=\(message.playbackRate.map { String($0) } ?? "nil") restore=\(message.restorePlaybackRate.map { String($0) } ?? "prior") leaseMs=\(message.holdLeaseMilliseconds.map { String($0) } ?? "nil")")
        }
        sendNativeMessage(message)

      case "navigate-chrome-tab-history":
        guard message.tabHistoryDirection == "back" || message.tabHistoryDirection == "forward" else {
          log("Dropped malformed Chrome tab-history direction=\(message.tabHistoryDirection ?? "nil")")
          return
        }
        log("app→Chrome tab-history direction=\(message.tabHistoryDirection ?? "nil")")
        sendNativeMessage(message)

      case "open-chrome-website":
        guard let rawWebsite = message.chromeWebsite,
              AgenticMouseChromeWebsite(rawValue: rawWebsite) != nil
        else {
          log("Dropped malformed Chrome website=\(message.chromeWebsite ?? "nil")")
          return
        }
        log("app→Chrome open website=\(rawWebsite)")
        sendNativeMessage(message)

      // H Chat's explicit browser-video control. Status is a version check only; a command is exactly
      // a fixed supported action. Named Reply actions also require their exact owner UUID. — GPT-6.1 Sol
      case "hellochat-video-status-request", "hellochat-video-command":
        let isCommand = message.type == "hellochat-video-command"
        func reject(_ reason: String) {
          HelloChatVideoNotification.reject(requestId: message.requestId,
            action: isCommand ? message.videoAction : HelloChatVideoNotification.Action.status.rawValue,
            reason: reason, replyLeaseId: message.replyLeaseId)
          log("Rejected \(message.type) action=\(message.videoAction ?? "nil") reason=\(reason)")
        }
        guard let rawId = message.requestId, UUID(uuidString: rawId) != nil,
              let issuedAt = message.issuedAt, issuedAt >= 0 else {
          reject("invalid-request")
          return
        }
        guard HelloChatVideoNotification.isFresh(issuedAt: issuedAt, now: BridgeNotification.now()) else {
          reject("stale-request")
          return
        }
        if isCommand {
          guard let rawAction = message.videoAction,
                let action = HelloChatVideoNotification.Action(rawValue: rawAction) else {
            reject("unsupported-action")
            return
          }
          // Exhaustive typed validation keeps the host and shared action contract
          // together; adding an action requires an explicit forwarding decision.
          switch action {
            case .status:
              reject("invalid-request"); return
            case .playbackStatus:
              guard message.seekSeconds == nil, message.volumePercent == nil, message.volumeDeltaPercent == nil,
                    message.replyLeaseId == nil, message.preserveMusicState == nil else { reject("invalid-request"); return }
            case .pause, .play:
              break
            case .rewindStatus, .seekStatus, .rewindFive, .rewindTen:
              guard message.seekSeconds == nil else { reject("invalid-request"); return }
            case .rewind:
              guard let seconds = message.seekSeconds, seconds.isFinite,
                    seconds.rounded() == seconds, (-3600 ... -1).contains(seconds) else {
                reject("invalid-request"); return
              }
            case .setVolume:
              guard let volume = message.volumePercent, (0 ... 100).contains(volume) else {
                reject("invalid-request"); return
              }
            case .adjustVolume:
              guard message.volumePercent == nil, let delta = message.volumeDeltaPercent,
                    HelloChatVideoNotification.relativeVolumeRange.contains(delta) else {
                reject("invalid-request"); return
              }
            case .replyHoldAcquire, .replyHoldRenew, .replyHoldRelease:
              guard let lease = message.replyLeaseId, UUID(uuidString: lease) != nil else {
                reject("invalid-request"); return
              }
          }
        } else if message.videoAction != nil {
          reject("invalid-request")
          return
        }
        if isCommand {
          log("app→Chrome hellochat-video-command action=\(message.videoAction ?? "nil")")
        }
        sendNativeMessage(message)

      default:
        // Previously this was a SILENT drop (`default: return`) — an unwhitelisted app→Chrome
        // command type would vanish with no trace, which is exactly the kind of thing that made the
        // flake hard to diagnose. Log it now so a future dropped command is visible in the file.
        log("Dropped app→bridge message type (not in forwarding whitelist): \(message.type)")
        return
    }
  }

  private func requestMenuBarStatus() {
    let requestedAt = Date()
    postBridgeMessage(type: "status-request")
    statusFallbackTimer?.invalidate()
    statusFallbackTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
      guard let self, lastForwardedStatusAt < requestedAt else {
        return
      }

      sendMenuBarMissingStatus()
    }
  }

  private func sendMenuBarMissingStatus() {
    var message = BridgeMessage(type: "host-status")
    message.bridgeId = bridgeId
    message.spotifyState = SpotifyState.unknown.rawValue
    message.accessibilityTrusted = false
    message.mediaKeyTapInstalled = false
    message.mediaKeyTapError = "Menu bar app is not running. Launch Agent Flow Bridge.app."
    message.appRunning = false
    message.bridgeConnected = true
    message.message = "menu-app-not-running"
    message.nativeTimestamp = BridgeNotification.now()
    sendNativeMessage(message)
  }

  private func postBridgeMessage(type: String) {
    var message = BridgeMessage(type: type)
    message.bridgeId = bridgeId
    message.nativeTimestamp = BridgeNotification.now()
    message.nativeHostBuild = launchBuild
    message.nativeHostProcessID = Int(getpid())
    BridgeNotification.post(message, name: BridgeNotification.bridgeToApp)
  }

  private func postBridgeMessage(_ chromeMessage: BridgeMessage) {
    var message = chromeMessage
    message.bridgeId = bridgeId
    message.nativeTimestamp = BridgeNotification.now()
    message.nativeHostBuild = launchBuild
    message.nativeHostProcessID = Int(getpid())
    BridgeNotification.post(message, name: BridgeNotification.bridgeToApp)
  }

  private func sendNativeMessage(_ message: BridgeMessage) {
    do {
      let payload = try JSONEncoder().encode(message)

      guard payload.count <= UInt32.max else {
        log("Native message is too large to send.")
        return
      }

      var length = UInt32(payload.count).littleEndian
      let header = Data(bytes: &length, count: 4)

      outputLock.lock()
      output.write(header)
      output.write(payload)
      outputLock.unlock()
    } catch {
      log("Could not encode native message: \(error)")
    }
  }

  private static func nativeMessageLength(from header: Data) -> UInt32 {
    header.enumerated().reduce(UInt32(0)) { length, byte in
      length | (UInt32(byte.element) << UInt32(byte.offset * 8))
    }
  }
}

@main
private enum NativeBridgeMain {
  static func main() {
    NativeBridgeController().run()
  }
}
