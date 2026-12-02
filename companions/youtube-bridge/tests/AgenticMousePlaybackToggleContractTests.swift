// Exercise Mouse's exact notification and native Codable relay without posting input or notifications. — GPT-6.1 Sol
import Foundation
@main enum AgenticMousePlaybackToggleContractTests {
  static func main() throws {
    var checks = 0
    func check(_ condition: Bool, _ message: String) { precondition(condition, message); checks += 1 }
    let now = 1_796_254_000_000
    let id = "00000000-0000-4000-8000-000000000001"
    func packet(_ fields: [String: Any] = [:], name: Notification.Name = AgenticMouseYouTubeNotification.playbackToggle) -> BridgeMessage? {
      let payload: [String: Any] = ["videoAction": "togglePlayback", "requestId": id, "issuedAt": now]
      return AgenticMouseYouTubeNotification.playbackToggleMessage(Notification(name: name, userInfo: payload.merging(fields) { $1 }), now: now)
    }
    check(AgenticMouseYouTubeNotification.playbackToggle.rawValue == "com.ethansk.agenticmouse.youtube.click", "Matches shipped Mouse sender")
    let valid = packet()!
    check(valid.type == "seek-youtube" && valid.seekSeconds == 0 && valid.videoAction == "togglePlayback", "Uses existing narrow envelope without a seek")
    let decoded = try JSONDecoder().decode(BridgeMessage.self, from: JSONEncoder().encode(valid))
    check(decoded.requestId == id.uppercased() && decoded.issuedAt == now && decoded.videoAction == "togglePlayback", "Host Codable preserves all toggle fields")
    check(packet(["issuedAt": now - 2_000]) != nil, "Existing inclusive2second window")
    for clock: Any in [now - 2_001, now + 1, true, 30.5, "now", NSNull(), Double.nan, Double.infinity] {
      check(packet(["issuedAt": clock]) == nil, "Invalid or stale time refused")
    }
    for action in ["pause", "play", "restoreAndPause", "rewind"] { check(packet(["videoAction": action]) == nil, "Retired/unknown actions refused") }
    check(packet(["requestId": "invalid"]) == nil, "Invalid ID refused")
    check(packet(name: AgenticMouseYouTubeNotification.seekBackwardFiveSeconds) == nil, "Ordinary rewind cannot become a toggle")
    check(AgenticMouseYouTubeNotification.seekSeconds(for: AgenticMouseYouTubeNotification.seekBackwardFiveSeconds) == -5, "Ordinary five-second rewind unchanged")
    let menu = try String(contentsOfFile: "menu-bar/main.swift", encoding: .utf8)
    check(menu.contains("selector: #selector(handleAgenticMouseClick(_:))") && menu.contains("name: AgenticMouseYouTubeNotification.playbackToggle"), "Real native observer remains wired")
    check(menu.contains("AgenticMouseYouTubeNotification.playbackToggleMessage(notification"), "Real relay uses the tested decoder")
    print("PASS Mouse playback notification/native-host parity: \(checks) checks")
  }
}
