// Exercises the replacement side-button + wheel-click toggle through the real worker and existing native envelope. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../extension/background.js', import.meta.url), 'utf8');
const event = () => ({ addListener() {} });
const nativeMessages = [];
const stored = {};
const delivered = [];
let injected = 0;
let speedHeld = true;
let attentionTab = 7;
let clickReply = { sought: true };
let receiverAvailable = true;
let receiverError = 'Receiving end does not exist';
let actualUrl = 'https://www.youtube.com/watch?v=fixture';
let seekCount = 0;
let toggleAttempts = 0;

const chrome = {
  runtime: {
    id: 'test-voiceink-extension',
    lastError: undefined,
    getURL: (path) => `chrome-extension://test-voiceink-extension/${path}`,
    onMessage: event(), onInstalled: event(), onStartup: event(),
    connectNative: () => ({
      onMessage: event(), onDisconnect: event(),
      postMessage: (message) => nativeMessages.push(message),
    }),
  },
  storage: { local: {
    get: async () => stored,
    set: async (values) => Object.assign(stored, values),
    remove: async (key) => { delete stored[key]; },
  } },
  alarms: { create() {}, clear: async () => true, onAlarm: event() },
  scripting: { executeScript: async () => {
    injected += 1;
    // Injecting content-script.js runs the old script's cleanup, restoring 1×.
    speedHeld = false;
    receiverAvailable = true;
    return [];
  } },
  windows: { onRemoved: event(), getLastFocused: async () => ({ id: 1 }) },
  tabs: {
    onRemoved: event(), onActivated: event(), onReplaced: event(), onUpdated: event(),
    query: async () => [{
      id: attentionTab, windowId: 1, active: true, audible: true,
      url: 'https://www.youtube.com/watch?v=fixture',
    }],
    get: async id => ({ id, windowId: 1, active: true, audible: true, url: actualUrl }),
    sendMessage: (id, message, callback) => {
      if (message.type === 'youtube-mouse-click') toggleAttempts += 1;
      if (!receiverAvailable && message.type === 'youtube-mouse-click') {
        chrome.runtime.lastError = { message: receiverError };
        callback?.();
        chrome.runtime.lastError = undefined;
        return;
      }
      delivered.push({ id, ...message });
      if (message.type === 'youtube-mouse-click') { callback?.(clickReply); return; }
      if (message.type === 'seek-youtube') seekCount += 1;
      callback?.({
        mouseHoldProtocol: 1,
        holdAccepted: message.type.endsWith('playback-hold'),
        sought: message.type === 'seek-youtube',
      });
    },
  },
};

const context = vm.createContext({
  chrome, console: { debug() {}, warn() {} }, Date, Map, Set, Promise, URL,
  setTimeout, clearTimeout, importScripts() {},
  createChromeTabHistoryController: () => ({
    initialize: async () => {}, removed() {}, activated() {}, replaced() {}, windowRemoved() {},
  }),
  createChromeWebsiteOpener: () => ({}),
});
vm.runInContext(source, context, { filename: 'background.js' });

await new Promise(resolve => setTimeout(resolve, 0));
delivered.length = 0;
let sequence = 0;
const token = () => `00000000-0000-4000-8000-${String(++sequence).padStart(12, '0')}`;
const click = (id, issuedAt = Date.now()) => vm.runInContext(
  `handleYouTubeMouseClick(${JSON.stringify({requestId:id,videoAction:'togglePlayback',issuedAt})})`, context);
clickReply = { ok: true, paused: true, reason: 'playback-paused' };
const id = token(); await click(id); await click(id);
assert.equal(delivered.length, 1, 'duplicate delivery cannot toggle twice');
assert.equal(delivered[0].id, 7);
attentionTab = 9;
await click(token());
assert.equal(delivered[1].id, 9, 'a new gesture selects the current YouTube target');
const before = delivered.length;
await click(token(),Date.now()-2100);
actualUrl = 'https://example.com/'; await click(token()); actualUrl='https://www.youtube.com/watch?v=fixture';
assert.equal(delivered.length, before, 'stale and non-YouTube targets are inert');
const nativeId = token();
await vm.runInContext(`handleNativeMessage(${JSON.stringify({type:'seek-youtube',seekSeconds:0,requestId:nativeId,videoAction:'togglePlayback',issuedAt:Date.now()})}); mouseClickChain`,context);
assert.equal(delivered.at(-1).videoAction, 'togglePlayback');
const injectionsBefore = injected;
receiverAvailable = false;
await click(token());
assert.equal(injected, injectionsBefore + 1, 'a proven missing listener gets one fresh injection');
receiverAvailable = false; receiverError = 'The message port closed before a response was received';
const attemptsBefore = toggleAttempts;
await vm.runInContext(`sendAgenticMouseOneShotWithReinject(9, ${JSON.stringify({type:'youtube-mouse-click',requestId:token(),videoAction:'togglePlayback',expiresAt:Date.now()+2000})})`, context);
assert.equal(toggleAttempts, attemptsBefore + 1, 'an uncertain toggle is never replayed');
console.log('PASS real worker/native envelope: toggle targeting, duplicate/expiry guards, YouTube-only selection, missing receiver recovery and no uncertain replay');
