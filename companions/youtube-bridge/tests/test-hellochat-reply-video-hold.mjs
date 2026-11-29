// Inert native/worker lifecycle regressions for per-Reply browser pause ownership. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/background.js`, import.meta.url), 'utf8');
const extensionId = 'test-voiceink-extension';
const popup = { id: extensionId, url: `chrome-extension://${extensionId}/status.html` };
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); } });

function worker(stored = {}, options = {}) {
  const commands = [];
  const injections = [];
  let missedFirstPause = false;
  const native = [];
  let playing = options.initiallyPaused !== true;
  let failWrite = false;
  let clockOffset = 0;
  const clock = class extends Date { static now() { return Date.now() + clockOffset; } };
  let oldPolicy = options.oldPolicy === true;
  const runtimeMessages = event();
  const nativeMessages = event();
  const chrome = {
    runtime: {
      id: extensionId, getURL: (path) => `chrome-extension://${extensionId}/${path}`,
      onMessage: runtimeMessages, onInstalled: event(), onStartup: event(),
      connectNative: () => ({ onMessage: nativeMessages, onDisconnect: event(), postMessage: (m) => native.push(m) }),
    },
    storage: { local: {
      get: async (keys) => {
        if (options.failRead) throw new Error('storage unavailable');
        return structuredClone(Object.fromEntries((Array.isArray(keys) ? keys : [keys]).map(k => [k, stored[k]])));
      },
      set: (values) => {
        if (failWrite && 'dictationState' in values) return Promise.reject(new Error('quota'));
        Object.assign(stored, structuredClone(values));
        return Promise.resolve();
      },
    } },
    alarms: { create() {}, clear: async () => true, onAlarm: event() },
    scripting: { executeScript: async (request) => { injections.push(request); if (options.failedInjection) throw new Error('injection unavailable'); oldPolicy = false; return []; } },
    windows: { onRemoved: event(), getLastFocused: async () => ({ id: 1 }) },
    tabs: {
      onRemoved: event(), onActivated: event(), onReplaced: event(), onUpdated: event(),
      query: async () => options.tabs || [{ id: 7, windowId: 1, active: true, audible: playing, url: 'https://www.youtube.com/watch?v=fixture' }],
      get: async () => ({ id: 7, windowId: 1, active: true, audible: playing }),
      sendMessage: (id, message, callback) => {
        if (message.type === 'pause-youtube' && options.missingFirstPause && !missedFirstPause) {
          missedFirstPause = true;
          chrome.runtime.lastError = { message: 'Could not establish connection. Receiving end does not exist.' };
          callback?.();
          delete chrome.runtime.lastError;
          return Promise.resolve();
        }
        let result = message.type === 'state-request' ? { playing, musicPolicyVersion: oldPolicy ? undefined : 1 } : { playing };
        if (message.type === 'pause-youtube') {
          commands.push(message.type);
          if (options.music && message.respectMusicTitle) {
            result = { paused: false, reason: 'music-title-exempt' };
            callback?.(result);
            return Promise.resolve(result);
          }
          result = { paused: playing, reason: playing ? 'paused' : 'not-playing' };
          playing = false;
        } else if (message.type === 'resume-youtube') {
          commands.push(message.type);
          if (options.music && message.respectMusicTitle) {
            result = { resumed: false, reason: 'music-title-exempt' };
            callback?.(result);
            return Promise.resolve(result);
          }
          result = { resumed: !playing, reason: playing ? 'already-playing' : 'resumed' };
          playing = true;
        } else if (message.type === 'seek-youtube') {
          commands.push(message.type);
          result = { sought: true };
        }
        callback?.(result);
        return Promise.resolve(result);
      },
    },
  };
  const context = vm.createContext({
    chrome, console: { debug() {}, warn() {} }, Date: clock, Map, Set, Promise, URL,
    setTimeout, clearTimeout, importScripts() {},
    createChromeTabHistoryController: () => ({ initialize: async () => {}, removed() {}, activated() {}, replaced() {}, windowRemoved() {} }),
    createChromeWebsiteOpener: () => ({}),
  });
  vm.runInContext(source, context);
  const run = (code) => vm.runInContext(code, context);
  return {
    stored, commands, injections, native, run,
    now: () => clock.now(),
    advance: ms => { clockOffset += ms; },
    alarms: () => chrome.alarms.onAlarm.listeners.forEach(fn => fn({name: 'dictation-watchdog'})),
    nativeMessage: value => nativeMessages.listeners[0](value),
    failWrite: () => { failWrite = true; },
    message: (enabled, sender = popup) => new Promise(resolve => runtimeMessages.listeners[0]({ type: 'set-voiceink-auto-pause', enabled }, sender, resolve)),
    start: (reason = "voiceink-recording-started") => run("enqueueDictationOp('test-start', () => pauseYouTubeForDictation(" + JSON.stringify(reason) + "))"),
    stop: () => run("enqueueDictationOp('test-stop', () => resumeYouTubeForDictation('fixture'))"),
    finish: () => run("enqueueDictationOp('test-finish', () => finishDictationPreservingPlayback('fixture'))"),
    idle: () => run('dictationDepth === 0 && dictationPausedTabId === null'),
  };
}


const uuid = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
let nextRequest = 1;
async function command(f, action, lease = uuid(100), options = {}) {
  const requestId = options.requestId || uuid(nextRequest++);
  f.nativeMessage({type:'hellochat-video-command',requestId,videoAction:action,replyLeaseId:lease,
    issuedAt:options.issuedAt ?? f.now()});
  await f.run('dictationOpChain');
  return f.native.filter(m => m.type === 'hellochat-video-result' && m.requestId === requestId).at(-1);
}
const count = (f, name) => f.commands.filter(c => c === name).length;
const acquire = (f, id, options) => command(f, 'replyHoldAcquire', id, options);
const release = (f, id, options) => command(f, 'replyHoldRelease', id, options);
const renew = (f, id, options) => command(f, 'replyHoldRenew', id, options);

const f = worker();
const first = await acquire(f);
assert.equal(first.replyLeaseId, uuid(100)); assert.equal(first.leaseActive, true);
assert.equal(first.leaseConfirmed, true); assert.equal(first.paused, true); assert.equal(first.confirmed, true);
assert.equal(first.leaseExpiresAt, f.run('replyVideoHolds.get("'+uuid(100)+'")'));
assert.equal(f.run('dictationDepth'), 0);
assert.equal((await release(f)).leaseReleased, true);
assert.equal(f.idle(), true); assert.equal(count(f, 'resume-youtube'), 1);
console.log('PASS exact correlated acquire/release balances once and confirms playback separately');

for (const order of ['reply-first','recording-first']) {
  const w = worker();
  if (order === 'recording-first') await w.start();
  await acquire(w);
  if (order === 'reply-first') await w.start();
  await w.stop(); await w.stop(); // Anonymous duplicate Stop cannot consume the named owner.
  assert.equal(count(w,'resume-youtube'),0); assert.equal(w.run('replyVideoHolds.size'),1);
  const result = await release(w);
  assert.equal(result.leaseReleased,true); assert.equal(count(w,'resume-youtube'),1);
}
console.log('PASS both recording/Reply overlap orders plus duplicate recording Stop');

const tts = worker(); await tts.start('spoken-reminder'); await acquire(tts);
await tts.stop(); assert.equal(count(tts,'resume-youtube'),0);
await release(tts); assert.equal(count(tts,'resume-youtube'),1);
console.log('PASS original TTS share transfers through composing until its final owner finishes');

const many = worker(); await acquire(many,uuid(201)); await acquire(many,uuid(202));
await release(many,uuid(201)); assert.equal(count(many,'resume-youtube'),0);
await release(many,uuid(202)); assert.equal(count(many,'resume-youtube'),1);
console.log('PASS overlapping Reply owners release only their own shares');

const duplicate = worker(); const req=uuid(99); await acquire(duplicate,uuid(100),{requestId:req});
assert.equal(await acquire(duplicate,uuid(100),{requestId:req}),duplicate.native.filter(m=>m.requestId===req).at(-1));
await acquire(duplicate); assert.equal(duplicate.run('replyVideoHolds.size'),1); assert.equal(count(duplicate,'pause-youtube'),1);
const oldExpiry=duplicate.run('replyVideoHolds.get("'+uuid(100)+'")'); duplicate.advance(1000);
await renew(duplicate); assert.ok(duplicate.run('replyVideoHolds.get("'+uuid(100)+'")')>oldExpiry);
await release(duplicate); await release(duplicate); await renew(duplicate); await acquire(duplicate);
assert.equal(count(duplicate,'resume-youtube'),1); assert.equal(count(duplicate,'pause-youtube'),1);
console.log('PASS duplicate request/owner, renewal and late reacquire never repeat actuation');

const overtaken=worker(); await release(overtaken); const late=await acquire(overtaken);
assert.equal(late.leaseActive,false); assert.deepEqual(overtaken.commands,[]);
const cold=worker(structuredClone(overtaken.stored)); await acquire(cold);
assert.deepEqual(cold.commands,[]);
console.log('PASS End-before-Acquire tombstone survives worker restart');

const sleeping=worker(); await acquire(sleeping); const waking=worker(structuredClone(sleeping.stored));
await renew(waking); await waking.stop(); assert.equal(count(waking,'resume-youtube'),0);
await release(waking); assert.equal(count(waking,'resume-youtube'),1);
console.log('PASS worker rehydration restores exact named owner without anonymous depth');

const manual=worker(); await acquire(manual);
await manual.run("enqueueDictationOp('manual',async()=>{dictationPlaybackRelinquished=true;persistDictationState();})");
await release(manual); assert.equal(count(manual,'resume-youtube'),0);
const paused=worker({}, {initiallyPaused:true}); await acquire(paused); await release(paused);
assert.equal(count(paused,'resume-youtube'),0);
console.log('PASS manual takeover and initially paused video never authorize resume');

const preserve=worker(); await preserve.start(); await acquire(preserve); await preserve.finish();
assert.equal(count(preserve,'resume-youtube'),0); await release(preserve);
assert.equal(count(preserve,'resume-youtube'),1);
console.log('PASS clipboard-only recording finish retains Reply ownership');

const expiry=worker(); await acquire(expiry); expiry.advance(15001); expiry.alarms(); await expiry.run('dictationOpChain');
assert.equal(expiry.run('replyVideoHolds.size'),0); assert.equal(count(expiry,'resume-youtube'),0);
await renew(expiry); assert.equal(expiry.run('replyVideoHolds.size'),0);
const expireOther=worker(); await expireOther.start(); await acquire(expireOther); expireOther.advance(15001);
expireOther.alarms(); await expireOther.run('dictationOpChain'); assert.equal(expireOther.run('dictationDepth'),1);
await expireOther.stop(); assert.equal(count(expireOther,'resume-youtube'),1);
console.log('PASS orphan expiry abandons only its share, never plays and preserves a recorder');

const wrong=worker(); await acquire(wrong); await renew(wrong,uuid(888)); await release(wrong,uuid(888));
assert.equal(wrong.run('replyVideoHolds.size'),1); assert.equal(count(wrong,'resume-youtube'),0);
const stale=await release(wrong,uuid(100),{issuedAt:wrong.now()-2501});
assert.equal(stale.leaseReleased,false); assert.equal(wrong.run('replyVideoHolds.size'),1);
await acquire(wrong,'invalid'); assert.equal(wrong.run('replyVideoHolds.size'),1);
console.log('PASS wrong owner, invalid UUID and stale cleanup cannot affect a live share');

const off=worker({voiceInkAutoPauseEnabled:false}); const offAck=await acquire(off); await release(off);
assert.equal(offAck.confirmed,false); assert.deepEqual(off.commands,[]);
const noStorage=worker({}, {failRead:true}); const failed=await acquire(noStorage);
assert.equal(failed.confirmed,false); assert.deepEqual(noStorage.commands,[]);
const noWrite=worker(); noWrite.failWrite(); const unconfirmed=await acquire(noWrite);
assert.equal(unconfirmed.leaseConfirmed,false); assert.equal(unconfirmed.confirmed,false); assert.equal(unconfirmed.reason,'reply-hold-unconfirmed');
console.log('PASS disabled automation and unavailable persistence never fabricate confirmed playback');

const queued=worker(); const requests=[];
for (const action of ['replyHoldAcquire','replyHoldRelease','replyHoldAcquire']) {
 requests.push(command(queued,action));
}
await Promise.all(requests); assert.equal(queued.run('replyVideoHolds.size'),0);
assert.equal(count(queued,'pause-youtube'),1); assert.equal(count(queued,'resume-youtube'),1);
console.log('PASS rapid commands preserve arrival order with no reacquisition after End');

const liveFlags=worker(); await acquire(liveFlags);
liveFlags.run('dictationPlaybackRelinquished=true');
await release(liveFlags); assert.equal(count(liveFlags,'resume-youtube'),0);
console.log('PASS hydration cannot overwrite a newer in-memory manual takeover');

const noAdoption=worker({}, {initiallyPaused:true}); await acquire(noAdoption);
noAdoption.run('recentManualPauses.set(7,dictationStartedAt-100)');
await noAdoption.run("enqueueDictationOp('delayed-manual-report',()=>maybeAdoptManualPause())");
assert.equal(noAdoption.run('dictationPausedTabId'),null,'Reply-only ownership cannot adopt an earlier manual pause');
await release(noAdoption); assert.equal(count(noAdoption,'resume-youtube'),0);
console.log('PASS delayed manual pause report remains outside Reply-only resume ownership');

const pruning=worker(); await pruning.start();
pruning.run('dictationDepth=0; closedReplyVideoHolds.set("00000000-0000-4000-8000-000000009999",Date.now()-REPLY_HOLD_CLOSED_MS-1); persistDictationState()');
await pruning.start();
assert.equal(pruning.run('dictationPausedTabId'),7,'Pruning old terminal IDs must retain a rapid-restart target');
await pruning.stop(); assert.equal(count(pruning,'resume-youtube'),1);
console.log('PASS tombstone pruning cannot erase a pending recording restart target');

const takeoverReceipt=worker(); await acquire(takeoverReceipt);
takeoverReceipt.run("handleManualPlaybackControl(7,'play',Date.now())"); await takeoverReceipt.run('dictationOpChain');
const renewedTakeover=await renew(takeoverReceipt);
assert.equal(renewedTakeover.leaseConfirmed,true); assert.equal(renewedTakeover.leaseActive,true);
assert.equal(renewedTakeover.confirmed,false); assert.equal(renewedTakeover.paused,undefined);
assert.equal(renewedTakeover.reason,'playback-control-relinquished');
const releasedTakeover=await release(takeoverReceipt);
assert.equal(releasedTakeover.leaseConfirmed,true); assert.equal(releasedTakeover.leaseReleased,true);
assert.equal(releasedTakeover.leaseActive,false); assert.equal(releasedTakeover.resumed,false);
assert.equal(count(takeoverReceipt,'resume-youtube'),0);
console.log('PASS renewal exposes observed manual takeover without claiming current playback; cleanup remains separately confirmed');
