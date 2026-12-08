// Runs the REAL worker/native-port adapter against inert Chrome APIs. No player, zoom or input on
// the user's browser is touched. Native admission is an explicit fake response. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { randomUUID } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const extension = process.env.TEST_EXTENSION_DIR ?? path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../extension');
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); }, fire(...args) { this.listeners.forEach((fn) => fn(...args)); } });
const received = event(), disconnected = event(), replies = [], admissions = [], effects = [];
const timers = new Set();
let factor = 1.25;
let admitted = true;
let answerAdmissions = true;
const tab = { id: 17, windowId: 4, active: true, status: 'complete', url: 'https://example.test/fixture' };
const settings = { mode: 'automatic', scope: 'per-tab', defaultZoomFactor: 1 };
const connectionID = randomUUID();
const port = { onMessage: received, onDisconnect: disconnected, postMessage: (message) => {
  if (message.type === 'hellochat-tab-zoom-admission-request') {
    admissions.push(message);
    if (answerAdmissions) queueMicrotask(() => received.fire({ type: 'hellochat-tab-zoom-admission-result',
      bridgeId: message.bridgeId, requestId: message.tabZoomRequest.requestId,
      tabZoomNonce: message.tabZoomNonce, tabZoomAdmitted: admitted }));
  } else replies.push(message);
} };
const chrome = {
  runtime: { id: 'fixture', getURL: (p) => `chrome-extension://fixture/${p}`, onMessage: event(), onInstalled: event(), onStartup: event(), connectNative: () => port },
  storage: { local: { get: async () => ({}), set: async () => {}, remove: async () => {} } },
  alarms: { create() {}, clear: async () => true, onAlarm: event() },
  windows: { onRemoved: event(), onFocusChanged: event(), getLastFocused: async () => ({ id: 4, focused: true, type: 'normal', tabs: [{ ...tab }] }) },
  scripting: { executeScript: async (request) => { assert.equal(request.files, undefined); assert.equal(request.func(), 0);
    return [{ frameId: 0, documentId: 'fixture-document', result: 0 }]; } },
  tabs: { onUpdated: event(), onRemoved: event(), onActivated: event(), onReplaced: event(), onZoomChange: event(),
    query: async () => [], get: async () => ({ ...tab }), getZoom: async () => factor, getZoomSettings: async () => ({ ...settings }),
    setZoom: async (id, value) => { effects.push([id, value]); const old = factor; factor = value;
      chrome.tabs.onZoomChange.fire({ tabId: id, oldZoomFactor: old, newZoomFactor: value, zoomSettings: settings }); },
    sendMessage: (_id, message, _options, callback) => {
      assert.equal(message.type, 'state-request', 'tab zoom must never issue a media/content message');
      (typeof _options === 'function' ? _options : callback)?.({ ok: true });
    },
  },
};
let context;
context = vm.createContext({ chrome, console: { debug() {}, warn() {} }, crypto: { randomUUID }, URL, Date, Map, Set, Promise,
  setTimeout: (fn, ms) => { const timer = setTimeout(() => { timers.delete(timer); fn(); }, ms); timers.add(timer); return timer; },
  clearTimeout: (timer) => { timers.delete(timer); clearTimeout(timer); },
  importScripts: (...files) => files.forEach((file) => vm.runInContext(fs.readFileSync(path.join(extension, file), 'utf8'), context)),
});
try {
  vm.runInContext(fs.readFileSync(path.join(extension, 'background.js'), 'utf8'), context);
  const request = (action = 'inspect', extra = {}) => ({ protocolVersion: 1, requestId: randomUUID(), action, issuedAt: Date.now(),
    chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4], ...extra });
  const send = async (r) => {
    received.fire({ type: 'hellochat-tab-zoom-request', bridgeId: connectionID, tabZoomRequest: r });
    for (let i = 0; i < 100; i++) {
      const result = replies.find((m) => m.type === 'hellochat-tab-zoom-result' && m.tabZoomResult.requestId === r.requestId);
      if (result) return result.tabZoomResult;
      await new Promise((resolve) => setTimeout(resolve, 1));
    }
    throw Error('real worker did not reply');
  };
  const binding = await send(request());
  assert.equal(binding.confirmed, true); assert.equal(binding.factor, 1.25);
  assert.equal(admissions.length, 1); assert.equal(admissions[0].bridgeId, connectionID); assert.deepEqual(effects, []);
  const changed = await send(request('set', { providerBinding: binding.providerBinding, expectedFactor: binding.factor, factor: 1.5 }));
  assert.equal(changed.confirmed, true); assert.equal(admissions.length, 3); assert.deepEqual(effects, [[17, 1.5]]);
  admitted = false;
  const denied = await send(request()); assert.equal(denied.reason, 'native-context-changed'); assert.equal(denied.attempted, false);
  admitted = true;
  const beforeDisconnect = await send(request());
  disconnected.fire();
  vm.runInContext('connectNativeHost()', context);
  const afterDisconnect = await send(request('set', { providerBinding: beforeDisconnect.providerBinding, expectedFactor: 1.5, factor: 2 }));
  assert.equal(afterDisconnect.confirmed, false); assert.equal(effects.length, 1);
  // The stale binding failed in the same reconnected fixture port, never by replaying an action.
  answerAdmissions = false;
  console.log('tab zoom real-worker adapter: inspect/set/native refusal/disconnect checks passed');
} finally {
  for (const timer of timers) clearTimeout(timer);
}
