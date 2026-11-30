// Publishes existing recording-owned Spotify evidence and retires only its exact restore;
// the browser bridge never obtains a second Spotify reader or transport. — GPT-6.1 Sol
import AppKit
import Foundation

@MainActor
final class RecordingSpotifyMusicContextBridge {
    static let shared = RecordingSpotifyMusicContextBridge()
    weak var controller: PlaybackController?
    private let instanceID = UUID().uuidString
    private var eventSequence = 0
    private var observer: NSObjectProtocol?

    func startForApplication() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.request, object: nil, queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in await self?.receive(notification.userInfo) }
        }
        // A bridge already open at app launch learns this process's current
        // ownership without a timer or a fresh player read.
        publish(phase: "ownershipSnapshot", leaseID: nil, fingerprint: nil)
    }

    func publish(phase: String, leaseID: UUID?, fingerprint: String?) {
        guard VideoMusicProtocol.producerPhases.contains(phase) else { return }
        eventSequence += 1
        var info = envelope()
        info["eventSequence"] = eventSequence
        info["phase"] = phase
        info["observedAt"] = Self.now()
        if let leaseID { info["leaseId"] = leaseID.uuidString }
        if let fingerprint { info["spotifyFingerprint"] = fingerprint }
        DistributedNotificationCenter.default().postNotificationName(
            Self.event, object: nil, userInfo: info, deliverImmediately: true)
    }

    private func receive(_ info: [AnyHashable: Any]?) async {
        guard let info, Self.integer(info["protocolVersion"]) == 1,
              let requestID = Self.uuid(info["requestId"]),
              let bridgeInstance = Self.uuid(info["bridgeInstanceId"]),
              let bridgePID = Self.integer(info["bridgePid"]),
              let pid = pid_t(exactly: bridgePID), pid > 0,
              let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
              app.bundleIdentifier == "com.ethan.youtubeSpotifyMediaKey",
              let issuedAt = Self.integer(info["issuedAt"]),
              let expiresAt = Self.integer(info["expiresAt"]),
              expiresAt > issuedAt, expiresAt - issuedAt <= 2_500,
              issuedAt <= Self.now() + 1_000, Self.now() < expiresAt,
              let action = info["action"] as? String,
              action == "status" || action == "supersedeRestore" else { return }

        var confirmed = action == "status"
        var fingerprint: String?
        if action == "supersedeRestore" {
            guard let candidate = info["spotifyFingerprint"] as? String,
                  Self.isFingerprint(candidate) else { return }
            fingerprint = candidate
            if let controller {
                confirmed = await controller.supersedeSpotifyRestore(
                    fingerprint: candidate, issuedAt: issuedAt, expiresAt: expiresAt)
            } else {
                // No initialized PlaybackController means no recording media lease
                // has existed in this process. Keep MediaRemote lazy at startup.
                confirmed = true
            }
        }
        guard Self.now() < expiresAt,
              NSRunningApplication(processIdentifier: pid) == app,
              !app.isTerminated else { return }
        reply(requestID, bridgeInstance: bridgeInstance, action: action,
              confirmed: confirmed, fingerprint: fingerprint)
    }

    private func reply(_ requestID: String, bridgeInstance: String, action: String,
                       confirmed: Bool, fingerprint: String?) {
        var info = envelope()
        info["requestId"] = requestID
        info["bridgeInstanceId"] = bridgeInstance
        info["action"] = action
        info["confirmed"] = confirmed
        if let fingerprint { info["spotifyFingerprint"] = fingerprint }
        DistributedNotificationCenter.default().postNotificationName(
            Self.reply, object: nil, userInfo: info, deliverImmediately: true)
    }

    private func envelope() -> [String: Any] {
        ["protocolVersion": 1, "agentFlowInstanceId": instanceID,
         "agentFlowPid": ProcessInfo.processInfo.processIdentifier,
         "capability": VideoMusicProtocol.recordingCapability, "eventSequence": eventSequence,
         "spotifySuppressionActive": controller?.hasSpotifyMusicSuppression ?? false]
    }

    static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue >= 0, number.doubleValue <= 9_007_199_254_740_991 else { return nil }
        return Int(exactly: number.doubleValue)
    }
    static func uuid(_ value: Any?) -> String? {
        guard let text = value as? String, text.count == 36 else { return nil }
        return UUID(uuidString: text)?.uuidString
    }
    static func isFingerprint(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func now() -> Int { Int(Date().timeIntervalSince1970 * 1_000) }
    private static let request = Notification.Name(VideoMusicProtocol.recordingRequest)
    private static let reply = Notification.Name(VideoMusicProtocol.recordingReply)
    private static let event = Notification.Name(VideoMusicProtocol.recordingEvent)
}
