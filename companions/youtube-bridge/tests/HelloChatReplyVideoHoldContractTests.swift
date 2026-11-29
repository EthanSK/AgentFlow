// Decode Reply ownership/correlation through the actual native contract; no IPC or media. — GPT-6.1 Sol
import Foundation
@main enum HelloChatReplyVideoHoldContractTests {
  static func main() throws {
    var checks = 0
    func check(_ value: Bool, _ name: String) { precondition(value, name); checks += 1 }
    let request = UUID().uuidString, owner = UUID().uuidString, now = BridgeNotification.now()
    func decode(_ action: String, _ lease: Any? = nil, _ clock: Any? = nil,
                _ name: Notification.Name = HelloChatVideoNotification.request) -> HelloChatVideoNotification.Request? {
      HelloChatVideoNotification.decodeRequest(Notification(name: name, userInfo: [
        "requestId": request, "action": action, "issuedAt": clock ?? now, "replyLeaseId": lease ?? owner,
      ]))
    }
    for action in ["replyHoldAcquire", "replyHoldRenew", "replyHoldRelease"] {
      let decoded = decode(action, owner.lowercased())
      check(decoded?.replyLeaseId == owner, "Owner UUID normalization")
      check(decoded?.requestId == request && decoded?.action.rawValue == action, "Exact operation correlation")
      for bad: Any in [true, "invalid", 123, NSNull()] { check(decode(action, bad) == nil, "Invalid owner refused") }
      for bad: Any in [true, -1, 0.5, Double.nan, Double.infinity] {
        check(decode(action, owner, bad) == nil, "Invalid issue time refused")
      }
      check(decode(action, owner, now, Notification.Name("unrelated.sender")) == nil, "Wrong notification channel refused")
    }
    var value = BridgeMessage(type: "hellochat-video-result")
    value.requestId = request; value.replyLeaseId = owner; value.videoAction = "replyHoldRelease"
    value.leaseActive = false; value.leaseReleased = true; value.leaseConfirmed = true
    value.leaseExpiresAt = now + 15000; value.paused = true; value.resumed = false; value.confirmed = false
    let decoded = try JSONDecoder().decode(BridgeMessage.self, from: JSONEncoder().encode(value))
    check(decoded.requestId == request && decoded.replyLeaseId == owner, "Both identities survive Codable")
    check(decoded.leaseReleased == true && decoded.leaseActive == false && decoded.leaseConfirmed == true, "Durable ownership acknowledgement survives")
    check(decoded.confirmed == false && decoded.resumed == false, "Unverified playback is separate from acknowledged cleanup")
    check(decoded.leaseExpiresAt == now + 15000, "Exact expiry survives")
    for old in ["pause", "play", "status"] {
      check(decode(old)?.replyLeaseId == nil, "Existing command does not gain a Reply owner")
    }
    print("Actual shared Reply video lease contract: \(checks) checks passed")
  }
}
