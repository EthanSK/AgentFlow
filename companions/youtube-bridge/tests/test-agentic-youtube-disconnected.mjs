// Run node tests/test-agentic-youtube-disconnected.mjs on macOS. Compile the real Mouse
// selectors against inert sinks so no system notification or player can be reached. — GPT-6.3 Astra
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const file = (name) => fs.readFileSync(path.join(root, name), 'utf8');
const menu = file('menu-bar/main.swift');
const slice = (from, to) => {
  const start = menu.indexOf(from);
  const end = menu.indexOf(to, start);
  assert(start >= 0 && end > start, from);
  return menu.slice(start, end);
};
const selectors = slice('@objc private func handleAgenticMouseClick(', 'private var mouseVolumeRequests')
  + slice('@objc private func handleAgenticMouseDoubleSpeedHoldBegan(', '// VoiceInk++ recording STARTED');
assert.doesNotMatch(selectors, /DistributedNotificationCenter|BridgeNotification\.post/);
const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'bridge-refusal-'));
try {
  const shared = file('shared/AgentFlowBridgeShared.swift')
    .replaceAll('DistributedNotificationCenter.default()', 'Sink.shared');
  assert.doesNotMatch(shared, /DistributedNotificationCenter\s*\./);
  const fixture = `
import Foundation
final class Sink {
  static let shared = Sink()
  var replies = [Notification]()
  func postNotificationName(_ name: Notification.Name, object: String?,
                            userInfo: [AnyHashable: Any]?, deliverImmediately: Bool) {
    precondition(name.rawValue == "com.ethansk.agenticmouse.youtube.rejected")
    precondition(object == nil && deliverImmediately)
    replies.append(Notification(name: name, userInfo: userInfo))
  }
}
@main final class Fixture: NSObject {
  typealias N = AgenticMouseYouTubeNotification
  var isBridgeConnected = false
  let connectedBridgeId = "fixture"
  var sent = [BridgeMessage]()
  func log(_ message: String) {}
  func sendStatus(_ status: String) {}
  func postBridgeCommand(_ message: BridgeMessage) { sent.append(message) }
  ${selectors}

  static func main() {
    let now = BridgeNotification.now()
    let id = "abcdef01-1111-4000-8000-ab0123456789"
    let request: [String: Any] = ["requestId": id, "issuedAt": now]
    let toggle = request.merging(["videoAction": "togglePlayback"]) { _, new in new }
    let hold: [String: Any] = [N.holdTokenKey: id, "issuedAt": now]
    let bridge = Fixture()
    let cases: [(Notification.Name, [String: Any], String, (Notification) -> Void)] = [
      (N.playbackToggle, toggle, "togglePlayback", bridge.handleAgenticMouseClick),
      (N.seekBackwardFiveSeconds, request, "seekBackward", bridge.handleAgenticMouseSeekFiveSeconds),
      (N.seekForwardFiveSeconds, request, "seekForward", bridge.handleAgenticMouseSeekFiveSeconds),
      (N.doubleSpeedHoldBegan, hold, "speedBegin", bridge.handleAgenticMouseDoubleSpeedHoldBegan)
    ]
    for (name, fields, action, handle) in cases {
      bridge.isBridgeConnected = false
      let note = Notification(name: name, userInfo: fields)
      let count = bridge.sent.count
      handle(note)
      precondition(bridge.sent.count == count && Sink.shared.replies.count == 1)
      let answer = Sink.shared.replies.removeFirst().userInfo!
      precondition(answer.count == 5 && answer["protocolVersion"] as? Int == 1)
      precondition(answer["requestId"] as? String == id.uppercased() && answer["issuedAt"] as? Int == now)
      precondition(answer["action"] as? String == action && answer["reason"] as? String == "bridgeDisconnected")
      precondition(AgenticMouseYouTubeRejection.receipt(for: note, now: now + 2_000) != nil)
      precondition(AgenticMouseYouTubeRejection.receipt(for: note, now: now + 2_001) == nil)
      for bad: Any in [now - 2_001, now + 60_000, true, Double(now), Int.min, Int.max, "clock"] {
        var stale = fields
        stale["issuedAt"] = bad
        handle(Notification(name: name, userInfo: stale))
      }
      handle(Notification(name: name, object: "other", userInfo: fields))
      handle(Notification(name: name, userInfo: fields.merging(["extra": true]) { _, new in new }))
      var malformed = fields
      malformed[action == "speedBegin" ? N.holdTokenKey : "requestId"] = "broken"
      handle(Notification(name: name, userInfo: malformed))
      handle(Notification(name: name))
      precondition(Sink.shared.replies.isEmpty && bridge.sent.count == count)
      bridge.isBridgeConnected = true
      handle(note)
      precondition(Sink.shared.replies.isEmpty && bridge.sent.count == count + 1)
      let command = bridge.sent.last!
      switch action {
      case "togglePlayback": precondition(command.videoAction == action && command.seekSeconds == 0)
      case "seekForward": precondition(command.seekSeconds == 5)
      case "seekBackward": precondition(command.seekSeconds == -5)
      default: precondition(command.type == "begin-youtube-speed-hold" && command.holdToken == id.uppercased())
      }
    }
    bridge.isBridgeConnected = false
    for (name, action) in [(N.doubleSpeedHoldRenewed, bridge.handleAgenticMouseDoubleSpeedHoldRenewed),
                           (N.doubleSpeedHoldEnded, bridge.handleAgenticMouseDoubleSpeedHoldEnded)] {
      action(Notification(name: name, userInfo: hold))
    }
    bridge.handleAgenticMouseClick(Notification(name: N.playbackToggle, userInfo:
      request.merging(["videoAction": "play"]) { _, new in new }))
    precondition(Sink.shared.replies.isEmpty && bridge.sent.count == 4)
    bridge.isBridgeConnected = true
    bridge.handleAgenticMouseSeekFiveSeconds(Notification(name: N.seekForwardFiveSeconds))
    bridge.handleAgenticMouseDoubleSpeedHoldBegan(Notification(name: N.doubleSpeedHoldBegan, userInfo: [N.holdTokenKey: id]))
    precondition(Sink.shared.replies.isEmpty && bridge.sent.count == 6)
    print("PASS blocked Mouse actions, clean reconnect and legacy requests")
  }
}`;
  fs.writeFileSync(path.join(sandbox, 'Shared.swift'), shared);
  fs.writeFileSync(path.join(sandbox, 'Fixture.swift'), fixture);
  const binary = path.join(sandbox, 'fixture');
  const built = spawnSync('swiftc', ['-parse-as-library', path.join(root, 'shared/GeneratedVideoMusicProtocol.swift'),
    path.join(sandbox, 'Shared.swift'), path.join(sandbox, 'Fixture.swift'), '-o', binary],
  { encoding: 'utf8', timeout: 120000 });
  assert.equal(built.status, 0, built.stderr);
  const run = spawnSync(binary, [], { encoding: 'utf8', timeout: 15000 });
  assert.equal(run.status, 0, run.stderr);
  console.log(run.stdout.trim());
} finally {
  fs.rmSync(sandbox, { recursive: true, force: true });
}
