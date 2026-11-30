// Executes the production history and DOM-identity modules with synthetic provider/player facts.
// No browser, Spotify, native notification or playback mutation. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const read = file => fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/${file}`, import.meta.url), 'utf8');
let serial = 100;
const uuid = () => `00000000-0000-4000-8000-${String(++serial).padStart(12, '0')}`;
const bridge = uuid(), observer = uuid(), player = uuid(), documentToken = uuid(), af = uuid();
const fingerprint = 'a'.repeat(64);
const context = vm.createContext({ Map, WeakMap, Date, crypto: { randomUUID: uuid } });
vm.runInContext(read('video-music-history.js'), context);
vm.runInContext(read('video-music-context.js'), context);
const create = vm.runInContext('createVideoMusicHistory', context);

function fixture(state = 'paused') {
  const history = create(uuid);
  history.bindBridge(bridge);
  let sequence = 0;
  let observation = { protocolVersion: 1, bridgeInstanceId: bridge, observerInstanceId: observer,
    observerPid: 10, observationSequence: 0, observedAt: 1_000, state, spotifyFingerprint: fingerprint };
  history.observeProvider(observation);
  const report = playing => ({ musicContextId: player, musicDocumentToken: documentToken, playing });
  history.observeVideo(1, 'chrome-document', report(true));
  return { history, report,
    observe(state, changes = {}) {
      observation = { ...observation, state, observationSequence: ++sequence,
        observedAt: 1_000 + sequence, ...changes };
      history.observeProvider(observation);
      return observation;
    },
    finish(frozen, response = report(true), overrides = {}) {
      return history.finish(frozen, response, { musicPreparationConfirmed: true,
        musicProviderObservation: observation, ...overrides }, 2_000, 2_100);
    },
    suppression(phase, number, fields = {}) {
      history.observeSuppression({ agentFlowInstanceId: af, agentFlowPid: 20,
        eventSequence: number, observedAt: 1_100, phase, spotifyFingerprint: fingerprint, ...fields });
    },
  };
}

for (const [state, policy] of [['playing', 'allowCurrentMusic'], ['paused', 'pauseCurrentMusic'], ['stopped', 'pauseCurrentMusic']]) {
  const f = fixture(state);
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  const result = f.finish(f.history.freeze(1));
  assert.equal(result.policy, policy);
  assert.equal(result.spotifyFingerprint, fingerprint);
  assert.equal(result.observedAt, 1_000, 'Keep original co-play evidence time');
  assert.equal(result.validUntil, 4_500, 'Never extend original Play validity');
}
console.log('PASS previous exact-video playing/paused/stopped policy and original timestamps');

{
  const f = fixture('playing');
  f.suppression('willPause', 1);
  f.observe('paused');
  f.suppression('paused', 2);
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  const frozen = f.history.freeze(1);
  assert.equal(frozen.policy, 'allowCurrentMusic', 'Own recording suppression is not the co-play preference');
  f.suppression('willResume', 3);
  f.observe('playing');
  assert.equal(f.finish(frozen).policy, 'allowCurrentMusic');
}
console.log('PASS native pre-suppression and restoration evidence preserve original co-play');

for (const changes of [{ spotifyFingerprint: 'b'.repeat(64) }, { observerInstanceId: uuid() },
  { observerPid: 11 }, { observationSequence: 9 }, { state: 'unknown' }]) {
  const f = fixture();
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  const frozen = f.history.freeze(1);
  f.observe('playing', changes);
  assert.equal(f.finish(frozen).policy, 'unknown');
}
console.log('PASS source/observer replacement, sequence gap and unknown evidence invalidate old policy');

for (const replacement of [{ musicContextId: uuid() }, { musicDocumentToken: uuid() }]) {
  const f = fixture(); const frozen = f.history.freeze(1);
  assert.equal(f.finish(frozen, { ...f.report(true), ...replacement }).policy, 'unknown');
}
{
  const f = fixture(); const frozen = f.history.freeze(1);
  f.history.observeVideo(1, 'replacement-chrome-document', f.report(true));
  assert.equal(f.finish(frozen).policy, 'unknown');
  assert.equal(f.finish(f.history.freeze(1), f.report(true), { musicPreparationConfirmed: false }).policy, 'unknown');
}
console.log('PASS exact document/player/source replacement and unconfirmed restoration fail closed');

{
  const f = fixture('paused');
  f.suppression('ownershipSnapshot', 0, { suppressionActive: true, spotifyFingerprint: undefined });
  f.history.observeVideo(1, 'chrome-document', f.report(true));
  assert.equal(f.history.freeze(1), null, 'Reconnect cannot seed from an unexplained AF-paused player');
  f.suppression('ownershipSnapshot', 0, { suppressionActive: false, spotifyFingerprint: undefined });
  f.history.observeVideo(1, 'chrome-document', f.report(true));
  assert.equal(f.history.freeze(1).policy, 'pauseCurrentMusic');
}
console.log('PASS event-driven recording ownership snapshot prevents post-suppression seeding');

{
  const factory = vm.runInContext('AgentFlowVideoMusicContext.create()', context);
  const first = { currentSrc: 'blob:one' }, second = { currentSrc: 'blob:one' };
  const a = factory.snapshot(first, 'https://example/video');
  assert.equal(factory.snapshot(first, 'https://example/video').musicContextId, a.musicContextId);
  assert.notEqual(factory.snapshot(second, 'https://example/video').musicContextId, a.musicContextId);
  first.currentSrc = 'blob:two';
  assert.notEqual(factory.snapshot(first, 'https://example/video').musicContextId, a.musicContextId);
  assert.notEqual(factory.snapshot(first, 'https://example/other').musicContextId, a.musicContextId);
  assert.equal(factory.snapshot({ currentSrc: '' }, 'https://example/video'), null);
}
console.log('PASS persistent DOM identity is stable for one player and replaced for new element/source/navigation');

// Central original-request scenario: same-track music played while the video was
// paused must not silently replace what the user previously watched together.
{
  const f = fixture('paused');
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  f.observe('playing');
  assert.equal(f.finish(f.history.freeze(1)).policy, 'pauseCurrentMusic');
}
console.log('PASS same-source music during a paused video preserves previous co-play preference');

{
  const f = fixture('playing');
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  f.observe('paused');
  const frozen = f.history.freeze(1);
  f.history.observeVideo(1, 'chrome-document', f.report(true));
  assert.equal(f.finish(frozen).policy, 'allowCurrentMusic', 'Allow never restarts an old track');
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  f.observe('playing');
  assert.equal(f.finish(f.history.freeze(1)).policy, 'pauseCurrentMusic',
    'The next pause remembers the music was actually paused while watching');
}
console.log('PASS allow leaves paused music alone and remembers the next actual co-play choice');

{
  const f = fixture('playing');
  // The actual provider pause callback overtakes its older pre-suppression receipt.
  f.observe('paused', { observedAt: 1_102 });
  f.suppression('willPause', 1, { observedAt: 1_100 });
  f.history.observeVideo(1, 'chrome-document', f.report(false));
  assert.equal(f.history.freeze(1), null,
    'A late suppression receipt must retire a potentially contaminated preference');
  f.suppression('paused', 2, { observedAt: 1_103 });
  f.suppression('willResume', 3, { observedAt: 1_200 });
  f.observe('playing', { observedAt: 1_201 });
  f.history.observeVideo(1, 'chrome-document', f.report(true));
  assert.equal(f.history.freeze(1).policy, 'allowCurrentMusic',
    'Fresh observed co-play can establish history again after restoration');
}
console.log('PASS reversed provider/suppression receipt ordering never invents a prior pause preference');
