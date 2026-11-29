// Exercise the actual worker's explicit Play and Chrome attention calls without real media/UI.
// Run with Node or TEST_EXTENSION_DIR to qualify the installed-path candidate. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const read = file => fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/${file}`, import.meta.url), 'utf8');
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); } });
const clone = value => JSON.parse(JSON.stringify(value));
const requestId = number => `00000000-0000-4000-8000-${String(number).padStart(12, '0')}`;
function fixture({ playing = false, windowState = 'normal', generic = false } = {}) {
  const messages = event(), nativeMessages = event(), native = [], commands = [], attention = [], stored = {};
  const targetUrl = generic ? 'https://video.example/intended' : 'https://www.youtube.com/watch?v=intended';
  const tabs = new Map([
    [7, { id: 7, windowId: 2, url: targetUrl, active: false, audible: false, lastAccessed: 3000 }],
    [8, { id: 8, windowId: 1, url: 'https://www.youtube.com/watch?v=other', active: false, audible: true, lastAccessed: 1000 }],
    [9, { id: 9, windowId: 1, url: 'https://text.example/', active: true, audible: false }],
  ]);
  const windows = new Map([[1, { id: 1, state: 'normal', focused: true }],
    [2, { id: 2, state: windowState, focused: false, left: 100, top: 200, width: 800, height: 600 }]]);
  let offset = 0, blocked = false;
  const Clock = class extends Date { static now() { return Date.now() + offset; } };
  const chrome = {
    runtime: { id: 'fixture', getURL: path => `chrome-extension://fixture/${path}`, onMessage: messages,
      onInstalled: event(), onStartup: event(), connectNative: () => ({ onMessage: nativeMessages,
        onDisconnect: event(), postMessage: message => native.push(clone(message)) }) },
    storage: { local: { get: async keys => Object.fromEntries((Array.isArray(keys) ? keys : [keys]).map(k => [k, structuredClone(stored[k])])),
      set: async values => Object.assign(stored, structuredClone(values)), remove: async key => { delete stored[key]; } } },
    alarms: { create() {}, clear: async () => true, onAlarm: event() },
    scripting: { executeScript: async () => [] },
    windows: { onRemoved: event(), getLastFocused: async () => ({ id: 1 }),
      get: async id => { if (!windows.has(id)) throw Error('closed'); return { ...windows.get(id) }; },
      update: async (id, properties) => { attention.push({ kind: 'window', id, properties: clone(properties) });
        Object.assign(windows.get(id), properties); return { ...windows.get(id) }; } },
    tabs: { onRemoved: event(), onActivated: event(), onReplaced: event(), onUpdated: event(),
      query: async () => [...tabs.values()].map(tab => ({ ...tab })),
      get: async id => { if (!tabs.has(id)) throw Error('closed'); return { ...tabs.get(id) }; },
      update: async (id, properties) => { attention.push({ kind: 'tab', id, properties: clone(properties) });
        Object.assign(tabs.get(id), properties); return { ...tabs.get(id) }; },
      sendMessage(id, message, options, callback) {
        if (typeof options === 'function') callback = options;
        if (message.type === 'state-request') { callback?.({ ok: true, musicPolicyVersion: 1 }); return; }
        const action = message.command ?? message.type;
        commands.push({ id, action });
        if (id !== 7) { callback?.({ ok: true, reason: 'already-playing' }); return; }
        const pause = ['explicit-pause-video', 'pause-youtube'].includes(action);
        const play = ['explicit-play-video', 'resume-youtube'].includes(action);
        const changed = pause ? playing : play && !playing && !blocked;
        if (changed) playing = play;
        callback?.({ ok: true, paused: pause && changed, resumed: play && changed,
          sought: action === 'seek-youtube', movedSeconds: 5,
          reason: changed ? 'changed' : play ? (blocked ? 'play-blocked' : 'already-playing') : 'not-playing' });
      } },
  };
  let context;
  context = vm.createContext({ chrome, console: { debug() {}, warn() {} }, Date: Clock, Map, Set, Promise, URL,
    setTimeout: (fn, ms) => setTimeout(fn, ms === 2000 ? 5 : ms), clearTimeout,
    importScripts: (...files) => files.forEach(file => vm.runInContext(read(file), context)) });
  vm.runInContext(read('background.js'), context);
  const run = code => vm.runInContext(code, context);
  run(`tabPlayState.set(7, { playing: ${playing}, lastPlayedAt: 1000, url: ${JSON.stringify(targetUrl)} });
    tabPlayState.set(8, { playing: true, lastPlayedAt: 2000, url: 'https://www.youtube.com/watch?v=other' })`);
  if (generic) messages.listeners[0]({ type: 'generic-video-state', instanceId: 'fixture-player', mediaId: 'exact-video',
    playing, area: 200000 }, { id: 'fixture', tab: tabs.get(7), frameId: 0, documentId: 'fixture-document', url: targetUrl }, () => {});
  return { chrome, tabs, windows, attention, commands, native, run,
    block: () => { blocked = true; }, advance: ms => { offset += ms; },
    request(action, number = 1) { nativeMessages.listeners[0]({ type: 'hellochat-video-command', requestId: requestId(number), videoAction: action, issuedAt: Clock.now() }); },
    async settle() { await run('dictationOpChain'); return await run('typeof helloChatPlayRevealTask === "undefined" ? undefined : helloChatPlayRevealTask'); } };
}

for (const generic of [false, true]) {
  const f = fixture({ generic });
  f.request('play');
  const result = await f.settle();
  assert.deepEqual(f.attention, [
    { kind: 'tab', id: 7, properties: { active: true } },
    { kind: 'window', id: 2, properties: { focused: true } },
  ]);
  assert.equal(result, 'shown-confirmed');
  assert.ok(f.commands.every(command => command.id === 7), 'Do not play or reveal the unrelated background video');
  assert.equal(f.native.find(message => message.type === 'hellochat-video-result')?.reason, 'played');
}
console.log('PASS explicit Play reveals the authoritative same YouTube/generic tab and window');

for (const windowState of ['normal', 'minimized', 'maximized', 'fullscreen']) {
  const f = fixture({ playing: true, windowState });
  const bounds = { ...f.windows.get(2) };
  f.request('play');
  assert.equal(await f.settle(), 'shown-confirmed');
  assert.deepEqual(f.attention[1].properties, windowState === 'minimized' ? { focused: true, state: 'normal' } : { focused: true });
  assert.equal(f.windows.get(2).width, bounds.width);
  assert.equal(f.windows.get(2).left, bounds.left);
  assert.equal(f.native.find(message => message.type === 'hellochat-video-result')?.reason, 'already-playing');
}
console.log('PASS already-playing is revealed; only minimized state is restored, never fullscreen/geometry');

for (const change of ['fullscreen', 'tab-selection']) {
  const f = fixture({ windowState: 'minimized' });
  const get = f.chrome.windows.get;
  let reads = 0;
  f.chrome.windows.get = async id => {
    if (++reads === 2) {
      if (change === 'fullscreen') f.windows.get(id).state = 'fullscreen';
      else f.tabs.get(7).active = false;
    }
    return get(id);
  };
  f.request('play'); await f.settle();
  const focuses = f.attention.filter(call => call.kind === 'window');
  assert.deepEqual(focuses, change === 'fullscreen' ? [{ kind: 'window', id: 2, properties: { focused: true } }] : []);
}
console.log('PASS fresh window/tab state prevents undoing a newer fullscreen or selection choice');

for (const fault of ['navigate', 'move-window', 'close', 'expire', 'selection-unconfirmed', 'selection-rejected', 'focus-rejected']) {
  const f = fixture();
  const get = f.chrome.windows.get;
  f.chrome.windows.get = async id => {
    const result = await get(id);
    if (fault === 'navigate') f.tabs.get(7).url = 'https://text.example/replaced';
    if (fault === 'move-window') f.tabs.get(7).windowId = 3;
    if (fault === 'close') f.tabs.delete(7);
    if (fault === 'expire') f.advance(3000);
    return result;
  };
  if (fault === 'selection-unconfirmed') f.chrome.tabs.update = async () => undefined;
  if (fault === 'selection-rejected') f.chrome.tabs.update = async () => { throw Error('rejected'); };
  if (fault === 'focus-rejected') f.chrome.windows.update = async () => { throw Error('rejected'); };
  f.request('play');
  assert.notEqual(await f.settle(), 'shown-confirmed', fault);
  assert.ok(f.attention.every(call => call.kind === 'tab'), 'Never focus after an uncertain/replaced target');
  assert.equal(f.commands.filter(command => command.action === 'explicit-play-video').length, 1);
  f.request('play'); await f.settle();
  assert.equal(f.commands.filter(command => command.action === 'explicit-play-video').length, 1, 'Duplicate request cannot replay Play or attention');
}
console.log('PASS navigation/window changes, expiry and rejected/uncertain browser updates never retry or switch target');

for (const change of ['pause', 'capture']) {
  const f = fixture();
  let release, entered;
  const reachedWindowRead = new Promise(resolve => { entered = resolve; });
  f.chrome.windows.get = () => new Promise(resolve => {
    release = () => resolve({ id: 2, state: 'normal' }); entered();
  });
  f.request('play');
  await f.run('dictationOpChain');
  let deadline;
  try { await Promise.race([reachedWindowRead, new Promise((_, reject) => {
    deadline = setTimeout(() => reject(Error('Reveal did not reach its window read')), 1000);
  })]); } finally { clearTimeout(deadline); }
  assert.equal(typeof release, 'function', 'Attention can be pending while the media queue has already completed');
  if (change === 'pause') { f.request('pause', 2); await f.run('dictationOpChain'); }
  else f.run('dictationSessionToken += 1');
  release();
  assert.notEqual(await f.settle(), 'shown-confirmed');
  assert.deepEqual(f.attention, []);
}
console.log('PASS newer Pause/capture cancels delayed attention without holding the media queue');

const timeout = fixture();
timeout.chrome.tabs.update = () => new Promise(() => {});
timeout.request('play');
assert.equal(await timeout.settle(), 'attention-unconfirmed');
assert.deepEqual(timeout.attention, []);
assert.equal(timeout.commands.filter(command => command.action === 'explicit-play-video').length, 1);
console.log('PASS unanswered tab selection is bounded and never focuses/replays');

const blocked = fixture(); blocked.block(); blocked.request('play');
await blocked.settle(); assert.deepEqual(blocked.attention, []);
assert.equal(blocked.native.find(message => message.type === 'hellochat-video-result')?.reason, 'play-blocked');
const pause = fixture({ playing: true }); pause.request('pause'); await pause.settle(); assert.deepEqual(pause.attention, []);
console.log('PASS blocked Play and ordinary Pause never reveal Chrome');
