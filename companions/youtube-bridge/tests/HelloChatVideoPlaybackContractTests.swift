// Actual property-list and Codable read-only playback contract; never posts DNC. — GPT-6.1 Sol
import Foundation

@main enum HelloChatVideoPlaybackContractTests {
    static func main() throws {
        var checks = 0
        func check(_ condition: Bool, _ message: String) { precondition(condition, message); checks += 1 }
        let id = UUID().uuidString, now = BridgeNotification.now()
        let base: [AnyHashable: Any] = ["requestId": id, "action": "playbackStatus", "issuedAt": now]
        func decode(_ fields: [AnyHashable: Any]) -> HelloChatVideoNotification.Request? {
            HelloChatVideoNotification.decodeRequest(Notification(name: HelloChatVideoNotification.request, userInfo: fields))
        }
        let request = decode(base)
        check(request?.action == .playbackStatus && request?.requestId == id && request?.issuedAt == now, "Exact read envelope")
        check(request?.volumePercent == nil && request?.volumeDeltaPercent == nil && request?.seekSeconds == nil && request?.replyLeaseId == nil && request?.preserveMusicState == false, "No action arguments")
        for clock: Any in [true, -1, 1.5, "now", NSNull(), Double.nan, Double.infinity] {
            var fields = base; fields["issuedAt"] = clock
            check(decode(fields) == nil, "Malformed clock never grants playback authority")
        }
        for key in ["seekSeconds", "volumePercent", "volumeDeltaPercent", "replyLeaseId", "preserveMusicState", "unknown"] {
            var fields = base; fields[key] = false
            check(decode(fields) == nil, "Read refuses every extra argument")
        }
        var nonString = base; nonString[1] = "unknown"
        check(decode(nonString) == nil, "Non-string field is not silently dropped")
        var invalidID = base; invalidID["requestId"] = "wrong"
        check(decode(invalidID) == nil, "Invalid identity")
        check(HelloChatVideoNotification.isFresh(issuedAt: now - 2500, now: now), "Original inclusive bound")
        check(!HelloChatVideoNotification.isFresh(issuedAt: now - 2501, now: now), "Bound never extended")
        let caps = [HelloChatVideoNotification.playbackCapability, HelloChatVideoNotification.hostPlaybackCapability, HelloChatVideoNotification.relayPlaybackCapability]
        check(Set(caps).count == 3, "Independent worker, host and relay capabilities")
        for playing in [true, false] {
            var result = BridgeMessage(type: "hellochat-video-result")
            result.requestId = id; result.videoAction = "playbackStatus"; result.protocolVersion = 1
            result.confirmed = true; result.changed = false; result.playing = playing; result.paused = !playing
            result.extensionTimestamp = now; result.issuedAt = now; result.capabilities = caps
            let received = try JSONDecoder().decode(BridgeMessage.self, from: JSONEncoder().encode(result))
            check(received.playing == playing && received.paused == !playing && received.confirmed == true && received.changed == false, "Truthful no-effect state")
            check(received.extensionTimestamp == now && received.issuedAt == now && received.capabilities == caps, "Original read clock and all capability hops survive")
        }
        print("Actual read-only video playback contract: \(checks) checks passed")
    }
}
