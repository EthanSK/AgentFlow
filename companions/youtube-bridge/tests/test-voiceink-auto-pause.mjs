// Exercise the recording pause/resume worker with isolated Chrome events and no personal playback.
// Run node tests/test-voiceink-auto-pause.mjs against source or TEST_EXTENSION_DIR. — GPT-6.3 Astra
import path from 'node:path';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(process.env.TEST_EXTENSION_DIR
  ? path.join(process.env.TEST_EXTENSION_DIR, 'background.js')
  : new URL('../extension/background.js', import.meta.url), 'utf8');
const extensionId = 'test-voiceink-extension';
const popup = { id: extensionId, url: `chrome-extension://${extensionId}/status.html` };
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); } });

function worker(stored = {}, options = {}) {
  const commands = [];
  const injections = [];
  const targets = [];
  const windowReads = [];
  const focusChanged = event();
  const windowRemoved = event();
  let missedFirstPause = false;
  const native = [];
  let playing = true;
  let failWrite = false;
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
        if (failWrite && 'voiceInkAutoPauseEnabled' in values) return Promise.reject(new Error('quota'));
        Object.assign(stored, structuredClone(values));
        return Promise.resolve();
      },
    } },
    alarms: { create() {}, clear: async () => true, onAlarm: event() },
    scripting: { executeScript: async (request) => { injections.push(request); if (options.failedInjection) throw new Error('injection unavailable'); oldPolicy = false; return []; } },
    windows: {
      onFocusChanged: focusChanged, onRemoved: windowRemoved, WINDOW_ID_NONE: -1,
      getLastFocused: async () => {
        windowReads.push(true);
        return options.readWindow ? options.readWindow() : { id: 1 };
      },
    },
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
        if (['pause-youtube', 'resume-youtube'].includes(message.type)) targets.push(id);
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
    chrome, console: { debug() {}, warn() {} }, Date, Map, Set, Promise, URL,
    setTimeout, clearTimeout, importScripts() {},
    createChromeTabHistoryController: () => ({ initialize: async () => {}, removed() {}, activated() {}, replaced() {}, windowRemoved() {} }),
    createChromeWebsiteOpener: () => ({}),
  });
  vm.runInContext(source, context);
  const run = (code) => vm.runInContext(code, context);
  return {
    stored, commands, injections, native, run, targets, windowReads,
    focus: id => focusChanged.listeners.forEach(listener => listener(id)),
    close: id => windowRemoved.listeners.forEach(listener => listener(id)),
    failWrite: () => { failWrite = true; },
    message: (enabled, sender = popup) => new Promise(resolve => runtimeMessages.listeners[0]({ type: 'set-voiceink-auto-pause', enabled }, sender, resolve)),
    start: (reason = "voiceink-recording-started") => run("enqueueDictationOp('test-start', () => pauseYouTubeForDictation(" + JSON.stringify(reason) + "))"),
    stop: () => run("enqueueDictationOp('test-stop', () => resumeYouTubeForDictation('fixture'))"),
    finish: () => run("enqueueDictationOp('test-finish', () => finishDictationPreservingPlayback('fixture'))"),
    idle: () => run('dictationDepth === 0 && dictationPausedTabId === null'),
  };
}

const basic = worker();
await basic.start();
await basic.stop();
assert.deepEqual(basic.commands, ['pause-youtube', 'resume-youtube']);
assert.equal(basic.idle(), true);
console.log('PASS default-on keeps normal pause/resume');

basic.commands.length = 0;
assert.equal((await basic.message(false)).ok, true);
await basic.start();
await basic.stop();
assert.deepEqual(basic.commands, []);
assert.equal(basic.idle(), true);
assert.equal(basic.stored.voiceInkAutoPauseEnabled, false);
console.log('PASS off persists and balances recording without playback');

const slept = worker(structuredClone(basic.stored));
await slept.start();
await slept.stop();
assert.deepEqual(slept.commands, []);
console.log('PASS worker restart honors saved off setting');

const active = worker();
await active.start();
active.commands.length = 0;
await active.message(false);
await active.message(true);
await active.start();
await active.stop();
assert.deepEqual(active.commands, []);
assert.equal(active.run('dictationDepth'), 1);
const rehydrated = worker(structuredClone(active.stored));
await rehydrated.stop();
assert.deepEqual(rehydrated.commands, []);
assert.equal(rehydrated.idle(), true);
await rehydrated.start();
await rehydrated.stop();
assert.deepEqual(rehydrated.commands, ['pause-youtube', 'resume-youtube']);
console.log('PASS off/on mid-recording relinquishes through overlap and worker restart');

const initiallyOff = worker({ voiceInkAutoPauseEnabled: false });
await initiallyOff.start();
await initiallyOff.message(true);
await initiallyOff.stop();
assert.deepEqual(initiallyOff.commands, []);
await initiallyOff.start();
await initiallyOff.finish();
assert.deepEqual(initiallyOff.commands, ['pause-youtube']);
assert.equal(initiallyOff.idle(), true);
console.log('PASS enabling waits for fresh recording; preserving finish never plays');

const rejected = worker();
for (const [enabled, sender] of [[false, { id: extensionId, url: 'https://www.youtube.com/' }], ['false', popup], [false, { ...popup, id: 'other' }]]) {
  assert.equal((await rejected.message(enabled, sender)).ok, false);
}
assert.equal(rejected.stored.voiceInkAutoPauseEnabled, undefined);
rejected.failWrite();
assert.equal((await rejected.message(false)).ok, false);
await rejected.start();
await rejected.stop();
assert.deepEqual(rejected.commands, ['pause-youtube', 'resume-youtube']);
console.log('PASS malformed/untrusted requests and failed writes preserve preference');

const unreadable = worker({}, { failRead: true });
await unreadable.start();
await unreadable.stop();
assert.deepEqual(unreadable.commands, []);
console.log('PASS unavailable storage cannot silently enable playback automation');

const queued = worker();
const pending = [queued.start(), queued.message(false), queued.stop(), queued.message(true)];
await Promise.all(pending);
assert.deepEqual(queued.commands, ['pause-youtube']);
assert.equal(queued.idle(), true);
console.log('PASS setting writes serialize with in-flight recording edges');

const mouse = worker({ voiceInkAutoPauseEnabled: false });
await mouse.run("loadAutoPausePreference()");
await mouse.run('seekYouTubeFiveSeconds(-5)');
assert.deepEqual(mouse.commands, ['seek-youtube']);
console.log('PASS Agentic Mouse seek stays independent of automatic pausing');

const manual = worker();
await manual.start();
manual.commands.length = 0;
manual.run("handleManualPlaybackControl(7, 'play', Date.now())");
await manual.run('dictationOpChain');
await manual.stop();
assert.deepEqual(manual.commands, []);
console.log('PASS manual playback takeover still prevents auto-resume');

const fastPause = worker();
await new Promise(resolve => setImmediate(resolve));
fastPause.injections.length = 0;
await fastPause.start();
assert.deepEqual(fastPause.commands, ['pause-youtube']);
assert.equal(fastPause.injections.length, 0, 'healthy player pauses without reinjection');
await fastPause.stop();
console.log('PASS healthy recording pause uses existing listener immediately');

// Hold Chrome's window response indefinitely. A recording with just one possible target must
// finish in the current event loop without consulting it, including on a cold worker. — GPT-6.3 Astra
const stalledWindow = () => new Promise(() => {});
const single = worker({}, { readWindow: stalledWindow });
const singleStart = single.start();
await new Promise(resolve => setImmediate(resolve));
assert.deepEqual(single.targets, [7], 'a slow Chrome window read must not delay the only possible target');
assert.equal(single.windowReads.length, 0);
await singleStart;
await single.stop();
assert.deepEqual(single.targets, [7, 7]);
const empty = worker({}, { tabs: [] });
await empty.start();
await empty.stop();
assert.equal(empty.windowReads.length, 0, 'no focus read for empty candidates or empty fallback');
assert.deepEqual(empty.targets, []);
console.log('PASS sole video bypasses stalled window lookup, empty fallback does no window work');

const videoTab = (id, windowId) => ({ id, windowId, active: true, audible: true,
  url: 'https://www.youtube.com/watch?v=fixture' + id });
const windows = [videoTab(7, 1), videoTab(8, 2)];
const moving = worker({}, { tabs: windows });
moving.focus(2);
moving.focus(-1); // Leaving Chrome for the dictation app preserves Chrome's last focused window.
await moving.start();
moving.focus(1);
await moving.stop();
assert.deepEqual(moving.targets, [8, 8], 'focus change during recording cannot move resume');
await moving.start();
await moving.stop();
assert.deepEqual(moving.targets, [8, 8, 7, 7]);
windows[0] = videoTab(9, 1);
await moving.start();
await moving.stop();
assert.deepEqual(moving.targets.slice(-2), [9, 9], 'tab in the remembered window is read fresh');
assert.equal(moving.windowReads.length, 0);
moving.close(1);
await moving.start();
assert.equal(moving.windowReads.length, 1, 'closing the remembered window invalidates its identity');
await moving.stop();
console.log('PASS live focus, app switch, same-window tab replacement, owned resume and removal');

const cold = worker({}, { tabs: windows, readWindow: async () => ({ id: 2 }) });
await cold.start();
assert.deepEqual(cold.targets, [8]);
assert.equal(cold.windowReads.length, 1, 'an ambiguous cold start still resolves focus');
await cold.stop();
await cold.start();
assert.deepEqual(cold.targets, [8, 8, 8]);
assert.equal(cold.windowReads.length, 1, 'one cold answer lasts until a focus change or closure');
await cold.stop();
const changed = worker({}, { tabs: windows, readWindow: async () => {
  changed.focus(2);
  return { id: 1 };
} });
await changed.start();
assert.deepEqual(changed.targets, [8], 'new focus event wins over an older read');
await changed.stop();
const newPip = worker({}, { tabs: windows, readWindow: async () => {
  newPip.run("recordTabPlayState(8, true, '', 'https://www.youtube.com/watch?v=pip', true, 'play', Date.now())");
  return { id: 1 };
} });
await newPip.start();
assert.deepEqual(newPip.targets, [8], 'a PiP report arriving during discovery still wins');
await newPip.stop();
const pip = worker({}, { tabs: windows });
pip.focus(1);
pip.run("recordTabPlayState(8, true, '', 'https://www.youtube.com/watch?v=pip', true, 'play', Date.now())");
await pip.start();
assert.deepEqual(pip.targets, [8]);
await pip.stop();
console.log('PASS ambiguous cold start resolves focus, newer focus wins, playing PiP stays first');

const recoveredPause = worker({}, { missingFirstPause: true });
await new Promise(resolve => setImmediate(resolve));
recoveredPause.injections.length = 0;
await recoveredPause.start();
assert.deepEqual(recoveredPause.commands, ['pause-youtube']);
assert.equal(recoveredPause.injections.length, 1, 'missing listener is reinjected once');
await recoveredPause.stop();
assert.deepEqual(recoveredPause.commands, ['pause-youtube', 'resume-youtube']);
assert.equal(recoveredPause.idle(), true);
console.log('PASS missing pause listener retains one reinjection and same-tab recovery');

const musicOptions = { music: true, tabs: [
  { id: 7, windowId: 1, active: true, audible: true, url: 'https://www.youtube.com/watch?v=fixture' },
  { id: 8, windowId: 1, active: false, audible: true, url: 'https://www.youtube.com/watch?v=other' },
] };
const music = worker({}, musicOptions);
await music.start();
assert.deepEqual(music.commands, ['pause-youtube'], 'music exemption must end candidate/fallback search');
assert.equal(music.run('dictationPausedTabId'), null);
assert.equal(music.run('dictationAutoPauseSuppressed'), true);
await music.start();
await music.stop();
assert.deepEqual(music.commands, ['pause-youtube'], 'overlap must leave music alone');
const musicRestart = worker(structuredClone(music.stored), musicOptions);
await musicRestart.stop();
assert.deepEqual(musicRestart.commands, [], 'worker restart must not resume exempt music');
assert.equal(musicRestart.idle(), true);
console.log('PASS music exemption persists through overlap/restart and stops fallback search');

const fallbackMusic = worker({}, musicOptions);
await fallbackMusic.run('hydrateFromStorage()');
assert.equal(await fallbackMusic.run('pauseAnyPlayingYouTubeTab(new Set(), true)'), 'music-title-exempt');
assert.deepEqual(fallbackMusic.commands, ['pause-youtube']);
console.log('PASS live fallback stops at exempt music instead of changing another player');

const changingOptions = {};
const changing = worker({}, changingOptions);
await changing.start();
changingOptions.music = true;
await changing.stop();
assert.deepEqual(changing.commands, ['pause-youtube', 'resume-youtube'], 'an already-owned pause must keep its resume obligation');
assert.equal(changing.idle(), true);
console.log('PASS already-owned pause resumes once after navigation to music');

const overlapOptions = {};
const overlapMusic = worker({}, overlapOptions);
await overlapMusic.start();
overlapOptions.music = true;
await overlapMusic.start();
await overlapMusic.stop();
await overlapMusic.stop();
assert.deepEqual(overlapMusic.commands, ['pause-youtube', 'pause-youtube', 'resume-youtube']);
assert.equal(overlapMusic.idle(), true);
console.log('PASS already-owned target preserves its original resume obligation during overlap');

for (const music of [false, true]) {
  const handoff = worker({}, { music });
  await handoff.start('codex-spoken-action-reminder');
  await handoff.start();
  await handoff.stop(); // Interrupted reminder releases only its share.
  assert.equal(handoff.run('dictationDepth'), 1);
  assert.equal(handoff.run('dictationPausedTabId'), 7);
  assert.deepEqual(handoff.commands, ['pause-youtube', 'pause-youtube']);
  const restored = worker(structuredClone(handoff.stored), { music });
  await restored.stop(); // Recording releases the remaining share.
  assert.deepEqual(restored.commands, ['resume-youtube']);
  assert.equal(restored.idle(), true);
}
console.log('PASS notification-to-recording handoff keeps the exact target through restart, including music');

const manualHandoff = worker();
await manualHandoff.start('codex-spoken-action-reminder');
await manualHandoff.start();
manualHandoff.run("handleManualPlaybackControl(7, 'pause', Date.now())");
await manualHandoff.run('dictationOpChain');
await manualHandoff.stop();
await manualHandoff.stop();
assert.deepEqual(manualHandoff.commands, ['pause-youtube', 'pause-youtube']);
console.log('PASS manual playback change during interruption chain prevents automatic resume');

const stalePage = worker({}, { oldPolicy: true });
await stalePage.start();
await stalePage.stop();
assert.deepEqual(stalePage.commands, ['pause-youtube', 'resume-youtube']);
assert.ok(stalePage.injections.length > 0);
console.log('PASS new worker refreshes an old page before applying the music policy');
const blockedPolicy = worker({}, { oldPolicy: true, failedInjection: true });
await blockedPolicy.start();
await blockedPolicy.stop();
assert.deepEqual(blockedPolicy.commands, []);
console.log('PASS unreadable music policy cannot silently pause through old page code');
