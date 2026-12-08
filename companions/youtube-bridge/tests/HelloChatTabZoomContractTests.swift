// Inert tab-zoom wire/proof tests. No notifications, Chrome query, input or API write is performed. — GPT-6.1 Sol
import Foundation

@main
struct HelloChatTabZoomContractTests {
  static func main() throws {
    var count = 0
    func check(_ condition: Bool, _ label: String) {
      precondition(condition, label); count += 1
    }
    let original = HelloChatTabZoom.Request(protocolVersion: 1, requestId: UUID().uuidString, action: .inspect,
      issuedAt: 10000, chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4])
    let payload = try JSONEncoder().encode(original)
    func decode(_ data: Data) -> HelloChatTabZoom.Request? {
      HelloChatTabZoom.decodeRequest(Notification(name: HelloChatTabZoom.request,
        userInfo: ["payload": String(decoding: data, as: UTF8.self)]))
    }
    check(decode(payload) == original, "real DNC JSON shape roundtrips")
    var raw = try JSONSerialization.jsonObject(with: payload) as! [String: Any]
    for (key, value) in [("repeat", 2 as Any), ("inputCounters", [1, 2, 3] as Any), ("inputCounters", [true, 2, 3, 4] as Any),
                         ("chromePID", -1 as Any), ("protocolVersion", 2 as Any), ("factor", 2 as Any)] {
      var changed = raw; changed[key] = value
      check(decode(try JSONSerialization.data(withJSONObject: changed)) == nil, "reject malformed \(key)")
    }
    raw["inputCounters"] = [UInt64(UInt32.max) + 1, 2, 3, 4]
    check(decode(try JSONSerialization.data(withJSONObject: raw)) == nil, "counters never truncate")
    check(original.isFresh(now: 12500), "original deadline inclusive")
    check(!original.isFresh(now: 12501), "old request rejected")
    check(!original.isFresh(now: 8999), "far-future request rejected")
    var set = HelloChatTabZoom.Request(protocolVersion: 1, requestId: UUID().uuidString, action: .set,
      issuedAt: 10000, chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4],
      providerBinding: UUID().uuidString, expectedFactor: 1.25, factor: 1.5)
    check(set.isValid, "scale factors, not percentages or key counts")
    for factor in [0, 0.1, 6, Double.infinity] { set.factor = factor; check(!set.isValid, "bounded factor \(factor)") }
    var registry = HelloChatTabZoom.Requests()
    check(registry.admit(original, now: 10000) == nil, "first request admitted")
    var duplicate = original
    duplicate = HelloChatTabZoom.Request(protocolVersion: 1, requestId: original.requestId.lowercased(), action: .inspect,
      issuedAt: original.issuedAt, chromePID: original.chromePID, chromeLaunchedAt: original.chromeLaunchedAt, inputCounters: original.inputCounters)
    check(registry.admit(duplicate, now: 10000) == "duplicate-request", "case-varied replay refused")
    for _ in 1 ..< 64 {
      let request = HelloChatTabZoom.Request(protocolVersion: 1, requestId: UUID().uuidString, action: .inspect,
        issuedAt: 10000, chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4])
      check(registry.admit(request, now: 10000) == nil, "bounded admission")
    }
    var next = original
    next = HelloChatTabZoom.Request(protocolVersion: 1, requestId: UUID().uuidString, action: .inspect,
      issuedAt: 10000, chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4])
    check(registry.admit(next, now: 10000) == "request-capacity", "no fresh-ID eviction")
    check(registry.admit(next, now: 12501) == "stale-request", "expiry never replays old request")
    let observation = ChromeTabZoomContext.Observation(pid: 123, launchedAt: 1234.5, isChrome: true, frontmostPID: 123, counters: [1, 2, 3, 4])
    check(ChromeTabZoomContext.matches(original, observation), "exact caller proof")
    for changed in [ChromeTabZoomContext.Observation(pid: 124, launchedAt: 1234.5, isChrome: true, frontmostPID: 123, counters: [1, 2, 3, 4]),
      .init(pid: 123, launchedAt: 1235, isChrome: true, frontmostPID: 123, counters: [1, 2, 3, 4]),
      .init(pid: 123, launchedAt: 1234.5, isChrome: false, frontmostPID: 123, counters: [1, 2, 3, 4]),
      .init(pid: 123, launchedAt: 1234.5, isChrome: true, frontmostPID: 125, counters: [1, 2, 3, 4]),
      .init(pid: 123, launchedAt: 1234.5, isChrome: true, frontmostPID: 123, counters: [2, 2, 3, 4])] {
      check(!ChromeTabZoomContext.matches(original, changed), "changed caller proof rejected")
    }
    check(!ChromeTabZoomContext.matches(original, nil), "unknown proof rejected")
    var message = BridgeMessage(type: "hellochat-tab-zoom-request"); message.tabZoomRequest = original
    check(try JSONDecoder().decode(BridgeMessage.self, from: JSONEncoder().encode(message)).tabZoomRequest == original, "actual framed bridge type carries proof")
    let refusal = HelloChatTabZoom.Result.refusal(original, "native-context-changed")
    check(!refusal.attempted && !refusal.confirmed && refusal.state == .rejected, "prewrite refusal has no attempted effect")
    print("tab zoom native contract: \(count) checks passed")
  }
}
