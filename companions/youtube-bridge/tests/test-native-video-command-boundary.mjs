// Compile the production menu builder and host handler/framing, then deliver
// those exact frames to the production worker in the existing inert fixture.
// No app is started, notification posted, Chrome connected or live media used.
// — GPT-6.1 Sol
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'bridge-video-boundary-'));
const work = path.join(temporary, 'build.noindex');
fs.mkdirSync(work);
try {
  const host = fs.readFileSync(path.join(root, 'native-host/AgentFlowBridgeNativeHost.swift'), 'utf8');
  const shared = fs.readFileSync(path.join(root, 'shared/AgentFlowBridgeShared.swift'), 'utf8');
  const menu = fs.readFileSync(path.join(root, 'menu-bar/main.swift'), 'utf8');
  const mainMarker = '@main\nprivate enum NativeBridgeMain';
  assert.equal(host.split(mainMarker).length, 2, 'bind the actual host entry point');
  const builderStart = menu.indexOf('    var message = BridgeMessage(\n      type: request.action == .status');
  const handlerStart = menu.indexOf('  @objc private func handleHelloChatVideoRequest(_ notification: Notification)');
  const requestStart = menu.indexOf('    guard let request = HelloChatVideoNotification.decodeRequest(notification)', handlerStart);
  const builderEnd = menu.indexOf('    postBridgeCommand(message)', builderStart);
  assert.ok(builderStart > 0 && builderEnd > builderStart, 'bind the actual menu message builder');
  assert.ok(handlerStart > 0 && requestStart > handlerStart && requestStart < builderStart);
  const handler = menu.slice(requestStart, builderEnd);
  const logPattern = /private let logURL = [^\n]*(?:\n\s+\.[^\n]*)*/g;
  assert.equal([...shared.matchAll(logPattern)].length, 1, 'one isolated log sink');
  const clockBody = 'Int(Date().timeIntervalSince1970 * 1000)';
  assert.equal(shared.split(clockBody).length, 2, 'bind the existing native clock boundary');
  // One fixture clock spans native framing and worker execution.
  // Wall-clock scheduling must not expire valid cases while testing the original
  // production freshness checks; expired/future cases still use that same clock.
  const isolated = shared.replace(logPattern,
    'private let logURL = URL(fileURLWithPath: CommandLine.arguments[1])')
    .replace(clockBody, 'fixtureNow')
    .replaceAll('DistributedNotificationCenter.default().postNotificationName(', 'fixturePostNotification(');
  assert.equal([...shared.matchAll(/DistributedNotificationCenter\.default\(\)\.postNotificationName\(/g)].length, 6,
    'bind video, bridge, the two zoom publishers and Mouse volume and playback receipts before inert collection');
  assert.doesNotMatch(isolated, /DistributedNotificationCenter\s*\./, 'no live notification center in the shared fixture');
  fs.writeFileSync(path.join(work, 'Shared.swift'), isolated);
  fs.writeFileSync(path.join(work, 'Host.swift'), host.slice(0, host.indexOf(mainMarker)) + `
let fixtureNow = Int(CommandLine.arguments[2])!
private struct FixtureRelay {
  let instanceID = "00000000-0000-4000-8000-000000000001"
  let canAdvertise = false
  func record(_ request: HelloChatVideoNotification.Request) {}
}
func fixturePostNotification(_ name: Notification.Name, object: Any?, userInfo: [AnyHashable: Any]?, deliverImmediately: Bool) {
  let record = try! JSONSerialization.data(withJSONObject: userInfo ?? [:], options: [.sortedKeys])
  FileHandle.standardError.write(Data("FIXTURE_REPLY:".utf8))
  FileHandle.standardError.write(record)
  FileHandle.standardError.write(Data("\\n".utf8))
}
private extension NativeBridgeController {
  func fixture(_ input: [String: Any]) throws {
    guard let fields = input["request"] as? [String: Any] else { return }
    let notification = Notification(name: HelloChatVideoNotification.request, userInfo: fields)
    let isBridgeConnected = input["connected"] as? Bool ?? true
    let connectedBridgeId = bridgeId
    let musicResumeRelay = FixtureRelay()
${handler}
    var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(message)) as! [String: Any]
    if let overrides = input["overrides"] as? [String: Any] {
      for (key, value) in overrides { if value is NSNull { raw.removeValue(forKey: key) } else { raw[key] = value } }
    }
    let json = String(decoding: try JSONSerialization.data(withJSONObject: raw), as: UTF8.self)
    handleAppNotification(Notification(name: BridgeNotification.appToBridge,
      userInfo: [BridgeNotification.payloadKey: json]))
  }
}
@main private enum NativeBoundaryFixture {
  static func main() throws {
    precondition(!HelloChatVideoNotification.isFresh(issuedAt: Int.min, now: BridgeNotification.now()))
    precondition(!HelloChatVideoNotification.isFresh(issuedAt: Int.max, now: BridgeNotification.now()))
    let cases = try JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile()) as! [[String: Any]]
    let controller = NativeBridgeController()
    for value in cases { try controller.fixture(value) }
    let actions = try JSONSerialization.data(withJSONObject: HelloChatVideoNotification.Action.allCases.map(\\.rawValue))
    FileHandle.standardError.write(Data("FIXTURE_ACTIONS:".utf8))
    FileHandle.standardError.write(actions)
    FileHandle.standardError.write(Data("\\n".utf8))
  }
}
`);
  const binary = path.join(work, 'native-boundary');
  const built = spawnSync('swiftc', ['-parse-as-library',
    path.join(root, 'shared/GeneratedVideoMusicProtocol.swift'), path.join(work, 'Shared.swift'),
    path.join(work, 'Host.swift'), '-o', binary], { encoding: 'utf8', timeout: 120000 });
  assert.equal(built.status, 0, built.stderr);
  const fixtureNow = Date.now();
  const uuid = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
  const request = (n, action, extras = {}) => ({ request: {
    requestId: uuid(n), action, issuedAt: fixtureNow, ...extras,
  } });
  const cases = [request(1, 'status'), request(2, 'pause'), request(3, 'play'),
    request(4, 'setVolume', { volumePercent: 30 }),
    request(5, 'adjustVolume', { volumeDeltaPercent: -5 }),
    request(6, 'adjustVolume', { volumeDeltaPercent: 5 }),
    ...['replyHoldAcquire', 'replyHoldRenew', 'replyHoldRelease'].map((action, i) =>
      request(7 + i, action, { replyLeaseId: uuid(100) })),
    request(201, 'rewindStatus'), request(202, 'seekStatus'),
    request(203, 'rewindFive'), request(204, 'rewindTen'),
    request(205, 'rewind', { seekSeconds: -37 }), request(206, 'playbackStatus')];
  const invalid = [
    { ...request(20, 'pause'), overrides: { videoAction: 'unknown-action' } },
    { ...request(21, 'pause'), overrides: { videoAction: 'status' } },
    { ...request(22, 'adjustVolume', { volumeDeltaPercent: 5 }), overrides: { volumeDeltaPercent: 101 } },
    { ...request(23, 'adjustVolume', { volumeDeltaPercent: 5 }), overrides: { volumePercent: 40 } },
    { ...request(24, 'setVolume', { volumePercent: 50 }), overrides: { volumePercent: -1 } },
    { ...request(25, 'replyHoldAcquire', { replyLeaseId: uuid(100) }), overrides: { replyLeaseId: 'invalid' } },
    { ...request(26, 'replyHoldRenew', { replyLeaseId: uuid(100) }), overrides: { issuedAt: fixtureNow - 3000 } },
    { ...request(27, 'replyHoldRelease', { replyLeaseId: uuid(100) }), overrides: { issuedAt: fixtureNow + 3000 } },
    { ...request(28, 'pause'), overrides: { bridgeId: uuid(999) } },
    { ...request(29, 'pause'), overrides: { requestId: 'invalid' } },
  ];
  const argumentsFor = action => action === 'setVolume' ? { volumePercent: 50 }
    : action === 'adjustVolume' ? { volumeDeltaPercent: 5 }
    : action === 'rewind' ? { seekSeconds: -37 }
    : action.startsWith('replyHold') ? { replyLeaseId: uuid(100) } : {};
  let sequence = 300;
  const clocks = [...new Set(cases.map(c => c.request.action))].flatMap(action =>
    [null, fixtureNow - 3000, fixtureNow + 3000].map(issuedAt => ({
      ...request(sequence++, action, argumentsFor(action)), overrides: { issuedAt },
    })));
  const badTypes = [
    { ...request(sequence++, 'setVolume', { volumePercent: 50 }), overrides: { volumePercent: 'loud' } },
    { ...request(sequence++, 'adjustVolume', { volumeDeltaPercent: 5 }), overrides: { volumeDeltaPercent: true } },
    { ...request(sequence++, 'replyHoldRelease', { replyLeaseId: uuid(100) }), overrides: { replyLeaseId: 10 } },
    { ...request(sequence++, 'pause'), overrides: { issuedAt: 'now' } },
    ...[null, true, 'seconds', -0.5, 0, 1, -3601].map(seekSeconds =>
      ({ ...request(sequence++, 'rewind', { seekSeconds: -37 }), overrides: { seekSeconds } })),
    ...['rewindStatus', 'seekStatus', 'rewindFive', 'rewindTen'].map(action =>
      ({ ...request(sequence++, action), overrides: { seekSeconds: -5 } })),
    ...[{ seekSeconds: -5 }, { volumePercent: 50 }, { volumeDeltaPercent: 5 },
      { replyLeaseId: uuid(100) }, { preserveMusicState: false }].map(overrides =>
      ({ ...request(sequence++, 'playbackStatus'), overrides })),
  ];
  const malformedMenu = [
    request(sequence++, 'unknown-action'),
    request(sequence++, 'setVolume', { volumePercent: 101 }),
    request(sequence++, 'adjustVolume', { volumeDeltaPercent: true }),
    request(sequence++, 'replyHoldAcquire'),
    request(sequence++, 'pause', { issuedAt: fixtureNow - 3000 }),
    ...[true, -0.5, 0, 1, -3601].map(seekSeconds => request(sequence++, 'rewind', { seekSeconds })),
    request(sequence++, 'rewind'),
    request(sequence++, 'rewindFive', { seekSeconds: -5 }),
    { ...request(sequence++, 'pause'), connected: false },
  ];
  const result = spawnSync(binary, [path.join(work, 'host.log'), String(fixtureNow)], {
    input: JSON.stringify([...cases, ...invalid, ...clocks, ...badTypes, ...malformedMenu]), timeout: 10000,
  });
  assert.equal(result.status, 0, result.stderr.toString());
  const messages = [];
  let data = result.stdout;
  while (data.length) {
    assert.ok(data.length >= 4, 'complete native header');
    const bytes = data.readUInt32LE(0);
    assert.ok(data.length >= bytes + 4, 'complete native body');
    messages.push(JSON.parse(data.subarray(4, bytes + 4).toString()));
    data = data.subarray(bytes + 4);
  }
  assert.deepEqual(messages.map(m => m.requestId), cases.map(c => c.request.requestId),
    'every supported menu action survives the actual native host, invalid envelopes do not');
  assert.deepEqual(messages.map(m => m.videoAction ?? 'status'), cases.map(c => c.request.action));
  const diagnostics = result.stderr.toString().split('\n');
  const coveredActions = JSON.parse(diagnostics.find(line => line.startsWith('FIXTURE_ACTIONS:')).slice('FIXTURE_ACTIONS:'.length));
  assert.deepEqual(new Set(cases.map(c => c.request.action)), new Set(coveredActions), 'every typed action has boundary coverage');
  const rejected = diagnostics.filter(line => line.startsWith('FIXTURE_REPLY:')).map(line => JSON.parse(line.slice('FIXTURE_REPLY:'.length)));
  assert.deepEqual(rejected.map(r => r.requestId), [...invalid.slice(0, 8), ...clocks, ...badTypes, ...malformedMenu].map(c => c.request.requestId),
    'recognizable rejected requests get one correlated reply; foreign owner/invalid UUID cannot claim one');
  assert.ok(rejected.slice(0, 8 + clocks.length).every(r => r.state === 'rejected' && r.confirmed === false && r.leaseReleased !== true));
  assert.equal(rejected[0].reason, 'unsupported-action');
  assert.ok(rejected.slice(6, 8).every(r => r.reason === 'stale-request'));
  assert.deepEqual(rejected.slice(8, 8 + clocks.length).map(r => r.reason),
    clocks.map(c => c.overrides.issuedAt === null ? 'invalid-request' : 'stale-request'));
  assert.ok(rejected.slice(8 + clocks.length, 8 + clocks.length + badTypes.length).every(r => r.reason === 'invalid-request'));
  assert.deepEqual(rejected.slice(-malformedMenu.length).map(r => r.reason),
    ['unsupported-action', 'invalid-request', 'invalid-request', 'invalid-request', 'stale-request',
      ...Array(7).fill('invalid-request'), 'chrome-bridge-disconnected']);
  assert.equal(rejected.at(-1).state, 'unavailable');

  // Reuse the existing inert video/volume worker fixture before its scenario
  // statements; the production worker and its Chrome contract stay unchanged.
  const fixtureFile = path.join(root, 'tests/test-hellochat-youtube-volume-background.mjs');
  const fixtureText = fs.readFileSync(fixtureFile, 'utf8');
  const marker = '\nconst f=fixture();';
  assert.equal(fixtureText.split(marker).length, 2, 'bind existing worker fixture factory');
  const factory = fixtureText.slice(0, fixtureText.indexOf(marker))
    .replace(/^import .*;\n/gm, '')
    .replaceAll('import.meta.url', JSON.stringify(new URL(`file://${fixtureFile}`).href));
  const { fixture, tab } = new Function('assert', 'fs', 'vm', `${factory}\nreturn {fixture,tab};`)(assert, fs, vm);
  const f = fixture([tab(7, { active: true, playing: true, paused: false, audible: true })]);
  f.run(`Date.now = () => ${fixtureNow}`);
  const volumeSend = f.chrome.tabs.sendMessage;
  const volumeScript = f.chrome.scripting.executeScript;
  let playing = true;
  let playbackReads = 0;
  f.chrome.scripting.executeScript = async request => {
    if (request.func?.toString().includes("querySelectorAll('video')")) {
      playbackReads += 1;
      return [{ frameId: 0, result: { playing, complete: true, observedAt: fixtureNow } }];
    }
    return volumeScript(request);
  };
  const playback = [];
  const seeks = [];
  f.chrome.tabs.sendMessage = (id, message, options, callback) => {
    if (typeof options === 'function') { callback = options; options = undefined; }
    if (message.type === 'state-request') { callback?.({ playing, musicPolicyVersion: 1 }); return; }
    if (['pause-youtube', 'resume-youtube', 'explicit-pause-video', 'explicit-play-video'].includes(message.type)) {
      const isPause = message.type.includes('pause');
      const changed = isPause ? playing : !playing;
      playing = !isPause; playback.push(message.type);
      callback?.({ paused: isPause && changed, resumed: !isPause && changed, reason: 'fixture' }); return;
    }
    if (message.type === 'seek-youtube') {
      seeks.push(message);
      callback?.({ sought: true, movedSeconds: Math.abs(message.seekSeconds), reason: 'fixture' }); return;
    }
    return volumeSend(id, message, options, callback);
  };
  for (const message of messages) { f.native(message); await f.run('dictationOpChain'); }
  await new Promise(setImmediate);
  const replies = f.nativeReplies.filter(m => cases.some(c => c.request.requestId === m.requestId));
  for (const input of cases) assert.ok(replies.some(r => r.requestId === input.request.requestId),
    `production worker replies to forwarded ${input.request.action}`);
  const relative = replies.filter(r => ['adjustVolume'].includes(r.videoAction));
  assert.equal(relative.length, 2);
  assert.ok(relative.every(r => r.confirmed === true));
  const released = replies.find(r => r.videoAction === 'replyHoldRelease');
  assert.equal(released.leaseReleased, true);
  assert.equal(f.run('replyVideoHolds.size'), 0);
  assert.ok(playback.includes('pause-youtube') && playback.includes('resume-youtube'));
  assert.deepEqual(seeks.map(m => m.seekSeconds), [-5, -10, -37]);
  assert.ok(seeks.every(m => m.spokenRewind === true && m.expiresAt === fixtureNow + 2500),
    'same original 2500ms deadline reaches exact page handler');
  const observed = replies.find(r => r.videoAction === 'playbackStatus');
  assert.equal(observed.confirmed, true);
  assert.equal(observed.changed, false);
  assert.equal(observed.extensionTimestamp, fixtureNow);
  assert.ok(observed.capabilities.includes('videoPlaybackStateV1'));
  const beforeReadReplay = { playback: playback.length, seeks: seeks.length, reads: playbackReads, mutations: f.mutations() };
  f.native(messages.find(m => m.videoAction === 'playbackStatus'));
  await new Promise(setImmediate);
  assert.deepEqual({ playback: playback.length, seeks: seeks.length, reads: playbackReads, mutations: f.mutations() }, beforeReadReplay,
    'a read-only request has one result and cannot replay reads or media effects');
  for (const [action, reason] of [['rewindStatus', 'rewind-supported'], ['seekStatus', 'custom-seek-supported']]) {
    const reply = replies.find(r => r.videoAction === action);
    assert.equal(reply.reason, reason); assert.equal(reply.changed, false);
  }
  for (const [action, seconds] of [['rewindFive', -5], ['rewindTen', -10], ['rewind', -37]]) {
    const reply = replies.find(r => r.videoAction === action);
    assert.equal(reply.changed, true); assert.equal(reply.seekSeconds, seconds);
  }
  const completedSeeks = seeks.length;
  for (const message of messages.filter(m => ['rewindFive', 'rewindTen', 'rewind'].includes(m.videoAction))) {
    f.native(message); await f.run('dictationOpChain');
  }
  assert.equal(seeks.length, completedSeeks, 'duplicate relative requests are never replayed');
  f.native({ ...messages.find(m => m.videoAction === 'rewind'), requestId: uuid(9999), issuedAt: fixtureNow - 3000 });
  await f.run('dictationOpChain');
  assert.equal(seeks.length, completedSeeks, 'expired direct worker request cannot seek');
  assert.equal(f.nativeReplies.find(r => r.requestId === uuid(9999)).reason, 'stale-request');
  console.log(`Actual menu→native-handler/framing→worker: ${cases.length} supported actions, ${invalid.length + clocks.length + badTypes.length + malformedMenu.length} invalid/unavailable envelopes passed`);
} finally {
  fs.rmSync(temporary, { recursive: true, force: true });
}
