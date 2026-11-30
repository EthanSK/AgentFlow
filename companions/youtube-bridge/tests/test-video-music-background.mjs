// Drives actual worker messages and Chrome callbacks, including an unfinished metadata reply.
// Every tab, native message and playback operation is synthetic. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { randomUUID } from 'node:crypto';

const read = file => fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/${file}`, import.meta.url), 'utf8');
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); } });
const copy = value => JSON.parse(JSON.stringify(value));
function fixture() {
  const messages = event(), nativeMessages = event(), native = [], commands = [], stored = {};
  const bridge = randomUUID(), observer = randomUUID(), player = randomUUID(), documentToken = randomUUID();
  const tab = { id: 7, windowId: 1, active: true, audible: false, lastAccessed: 3000,
    url: 'https://www.youtube.com/watch?v=fixture' };
  let playing = false, replacement = false, offset = 0;
  const Clock = class extends Date { static now() { return Date.now() + offset; } };
  let currentObservation;
  const waiters = [];
  const port = { onMessage: nativeMessages, onDisconnect: event(), postMessage(message) {
    native.push(copy(message));
    for (const waiter of [...waiters]) if (message.type === waiter.type) {
      waiters.splice(waiters.indexOf(waiter), 1); waiter.resolve(message);
    }
  } };
  const chrome = {
    runtime: { id: 'fixture', getURL: path => `chrome-extension://fixture/${path}`, onMessage: messages,
      onInstalled: event(), onStartup: event(), connectNative: () => port },
    storage: { local: { get: async keys => Object.fromEntries((Array.isArray(keys) ? keys : [keys]).map(k => [k, stored[k]])),
      set: async values => Object.assign(stored, structuredClone(values)), remove: async key => { delete stored[key]; } } },
    alarms: { create() {}, clear: async () => true, onAlarm: event() },
    scripting: { executeScript: async () => [] },
    windows: { onRemoved: event(), getLastFocused: async () => ({ id: 1 }), get: async () => ({ id: 1, state: 'normal' }),
      update: async () => ({ id: 1, state: 'normal' }) },
    tabs: { onRemoved: event(), onActivated: event(), onReplaced: event(), onUpdated: event(),
      query: async () => [{ ...tab }], get: async () => ({ ...tab }), update: async () => ({ ...tab }),
      sendMessage(id, message, options, callback) {
        if (typeof options === 'function') callback = options;
        if (message.type === 'state-request') { callback?.({ ok: true, musicPolicyVersion: 1 }); return; }
        commands.push({ id, type: message.type });
        const pause = ['explicit-pause-video', 'pause-youtube'].includes(message.type);
        const play = ['explicit-play-video', 'resume-youtube'].includes(message.type);
        const changed = pause ? playing : play && !playing;
        if (changed) playing = play;
        callback?.({ ok: true, paused: pause && changed, resumed: play && changed,
          reason: changed ? 'changed' : play ? 'already-playing' : 'not-playing',
          musicContextId: replacement ? randomUUID() : player, musicDocumentToken: documentToken });
      } },
  };
  let context;
  context = vm.createContext({ chrome, console: { debug() {}, warn() {} }, Date: Clock, Map, Set, Promise, URL,
    crypto: { randomUUID }, setTimeout, clearTimeout,
    importScripts: (...files) => files.forEach(file => vm.runInContext(read(file), context)) });
  vm.runInContext(read('background.js'), context);
  const run = code => vm.runInContext(code, context);
  const receive = message => nativeMessages.listeners[0]({ ...message, bridgeInstanceId: bridge });
  const report = value => messages.listeners[0]({ type: 'youtube-state', playing: value,
    musicContextId: player, musicDocumentToken: documentToken, url: tab.url, reason: value ? 'playing' : 'pause',
    contentTimestamp: Clock.now() }, { id: 'fixture', tab, frameId: 0, documentId: 'fixture-document' }, () => {});
  return { native, commands, stored, run, receive, report, chrome,
    async seed() {
      await run('hydrateFromStorage()');
      receive({ type: 'hellochat-video-status-request', requestId: randomUUID(), issuedAt: Clock.now() });
      this.provider('paused', 0); report(true); report(false); this.provider('playing', 1);
    },
    provider(state, sequence) {
      currentObservation = { protocolVersion: 1, bridgeInstanceId: bridge, observerInstanceId: observer,
        observerPid: 10, observationSequence: sequence, observedAt: Clock.now(), state, spotifyFingerprint: 'a'.repeat(64) };
      receive({ type: 'video-music-provider-observation', musicProviderObservation: currentObservation });
    },
    request(preserve = true) {
      const requestId = randomUUID();
      receive({ type: 'hellochat-video-command', requestId, videoAction: 'play',
        issuedAt: Clock.now(), preserveMusicState: preserve });
      return requestId;
    },
    async queue() { await run('dictationOpChain'); },
    wait(type) {
      const existing = native.find(value => value.type === type);
      if (existing) return Promise.resolve(existing);
      return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(Error(`Missing actual worker message ${type}`)), 3_000);
        waiters.push({ type, resolve: value => { clearTimeout(timer); resolve(value); } });
      });
    },
    prepared(id, confirmed = true) {
      receive({ type: 'video-music-prepared', requestId: id, musicPreparationConfirmed: confirmed,
        musicProviderObservation: currentObservation });
    },
    replace() { replacement = true; }, advance(ms) { offset += ms; },
  };
}

{
  const f = fixture(); await f.seed(); const id = f.request(); await f.queue();
  const request = await f.wait('video-music-prepare');
  assert.equal(request.musicRequiresRestoreRetirement, true);
  assert.equal(request.musicExpectedObservationSequence, 1);
  assert.equal(f.native.some(m => m.type === 'hellochat-video-result'), false,
    'The actual recording queue must finish without waiting for the required music receipt');
  f.prepared(id); const result = await f.wait('hellochat-video-result');
  assert.equal(result.musicResumeContext.policy, 'pauseCurrentMusic');
  assert.equal(f.commands.filter(c => c.type === 'explicit-play-video').length, 1);
}
console.log('PASS exact completed Play carries prior-paused context after restore receipt without blocking capture queue');

for (const reason of ['off', 'replaced-player']) {
  const f = fixture(); await f.seed();
  if (reason === 'replaced-player') f.replace();
  f.request(reason !== 'off'); await f.queue();
  const result = await f.wait('hellochat-video-result');
  assert.equal(f.native.some(m => m.type === 'video-music-prepare'), false);
  if (reason === 'off') assert.equal(result.musicResumeContext, undefined);
  else assert.equal(result.musicResumeContext.policy, 'unknown');
}
console.log('PASS disabled policy and replacement player never retire an AF restore');

for (const kind of ['unconfirmed', 'new-recording', 'provider-change', 'expired']) {
  const f = fixture(); await f.seed(); const id = f.request(); await f.queue();
  await f.wait('video-music-prepare');
  if (kind === 'new-recording') {
    f.receive({ type: 'pause-youtube', reason: 'voiceink-recording-started' }); await f.queue();
  }
  if (kind === 'provider-change') f.provider('paused', 2);
  if (kind === 'expired') f.advance(3_000);
  f.prepared(id, kind !== 'unconfirmed');
  const result = await f.wait('hellochat-video-result');
  if (kind === 'expired') assert.equal(result.musicResumeContext, undefined);
  else assert.equal(result.musicResumeContext.policy, 'unknown', kind);
  assert.equal(f.commands.filter(c => c.type === 'explicit-play-video').length, 1);
}
console.log('PASS failure, new capture, intervening provider event and original expiry cannot authorize stale music policy');

{
  const f = fixture(); await f.seed();
  assert.equal('musicContextId' in f.stored.lastYouTubeState, false);
  assert.equal('musicDocumentToken' in f.stored.lastYouTubeState, false);
  assert.equal(f.native.filter(m => m.type === 'youtube-state').every(m =>
    !('musicContextId' in m) && !('musicDocumentToken' in m)), true);
  const id = f.request(); await f.queue(); await f.wait('video-music-prepare');
  f.prepared(id);
  assert.equal((await f.wait('hellochat-video-result')).musicResumeContext.policy, 'pauseCurrentMusic');
}
console.log('PASS exact-player history remains usable without persisting its binding tokens');
