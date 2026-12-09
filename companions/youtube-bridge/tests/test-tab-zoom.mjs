// Isolated official-tabs-API zoom regression checks. No real Chrome, media or input is used. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const root = process.env.TEST_EXTENSION_DIR ?? path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../extension');
const source = fs.readFileSync(path.join(root, 'tab-zoom.js'), 'utf8');
const context = vm.createContext({ setTimeout, clearTimeout });
vm.runInContext(source, context);
const contract = context.ChromeTabZoom;
let serial = 1;
const uuid = () => `abcdefab-0000-4000-8000-${String(serial++).padStart(12, '0')}`;
const connection = uuid();

function fixture() {
  const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); }, fire(...args) { this.listeners.forEach((fn) => fn(...args)); } });
  const state = { time: 10000, factor: 1.25, settings: { mode: 'automatic', scope: 'per-origin', defaultZoomFactor: 1 },
    tab: { id: 7, windowId: 3, active: true, status: 'complete', url: 'https://example.test/a' }, documentID: 'document-1',
    window: { id: 3, type: 'normal', focused: true }, writes: [], reads: [], native: true };
  const chrome = {
    tabs: { onUpdated: event(), onRemoved: event(), onReplaced: event(), onActivated: event(), onZoomChange: event(),
      get: async () => ({ ...state.tab }), getZoom: async () => state.factor, getZoomSettings: async () => ({ ...state.settings }),
      setZoom: async (tab, factor) => { state.writes.push([tab, factor]); const before = state.factor; state.factor = factor;
        chrome.tabs.onZoomChange.fire({ tabId: tab, oldZoomFactor: before, newZoomFactor: factor,
          zoomSettings: { mode: state.settings.mode, scope: state.settings.scope } }); },
    },
    windows: { onFocusChanged: event(), getLastFocused: async () => ({ ...state.window, tabs: [{ ...state.tab }] }) },
    scripting: { executeScript: async (args) => { assert.equal(args.func(), 0); return [{ frameId: 0, documentId: state.documentID, result: 0 }]; } },
  };
  const controller = contract.createController({ chrome, now: () => state.time, uuid,
    admit: async (...args) => { state.reads.push(args); return typeof state.native === 'function' ? state.native(...args) : state.native; } });
  const request = (action = 'inspect', extra = {}) => ({ protocolVersion: 1, requestId: uuid(), action, issuedAt: state.time,
    chromePID: 123, chromeLaunchedAt: 1234.5, inputCounters: [1, 2, 3, 4], ...extra });
  const inspect = () => controller.handle(request(), connection);
  const set = (binding, extra = {}) => controller.handle(request('set', { providerBinding: binding.providerBinding,
    expectedFactor: binding.factor, factor: 1.5, ...extra }), connection);
  return { state, chrome, controller, request, inspect, set };
}

let checks = 0;
const test = async (name, body) => { await body(); checks += 1; console.log(`PASS ${name}`); };
await test('inspect actual factor/scope, then one proportional API write with correlated readback', async () => {
  const f = fixture(); const b = await f.inspect(); assert.equal(b.state, 'ok'); assert.equal(b.factor, 1.25);
  assert.equal(b.scope, 'per-origin'); assert.equal(b.bindingExpiresAt, 12500); assert.equal(f.state.writes.length, 0);
  const result = await f.set(b, { factor: b.factor * 1.2 }); assert.equal(result.confirmed, true);
  assert.equal(result.previousFactor, 1.25); assert.equal(result.factor, 1.5); assert.deepEqual(f.state.writes, [[7, 1.5]]);
  assert.equal(f.state.reads.length, 3);
});
for (const action of ['manual zoom and back', 'same-URL reload', 'active tab', 'window', 'native input', 'disconnect', 'expiry']) {
  await test(`reject ${action} before writing`, async () => {
    const f = fixture(); const b = await f.inspect();
    if (action === 'manual zoom and back') f.chrome.tabs.onZoomChange.fire({ tabId: 7, oldZoomFactor: 1.25, newZoomFactor: 1.25 });
    if (action === 'same-URL reload') f.state.documentID = 'document-2';
    if (action === 'active tab') f.state.tab.id = 8;
    if (action === 'window') f.state.window.id = 4;
    if (action === 'native input') f.state.native = false;
    if (action === 'disconnect') f.controller.invalidateConnection();
    if (action === 'expiry') f.state.time += 2501;
    const r = await f.set(b); assert.equal(r.confirmed, false); assert.equal(r.attempted, false); assert.equal(f.state.writes.length, 0);
  });
}
await test('original native proof is not rebaselined for the set request', async () => {
  const f = fixture(); const b = await f.inspect(); const r = await f.set(b, { inputCounters: [2, 2, 3, 4] });
  assert.equal(r.reason, 'binding-unavailable'); assert.equal(f.state.writes.length, 0);
});
await test('binding and request ID are one-use, including case-varied duplicate ID', async () => {
  const f = fixture(); const b = await f.inspect(); assert.equal((await f.set(b)).confirmed, true);
  assert.equal((await f.set(b)).confirmed, false);
  const r = f.request(); await f.controller.handle(r, connection);
  assert.equal((await f.controller.handle({ ...r, requestId: r.requestId.toUpperCase() }, connection)).reason, 'duplicate-request');
  assert.equal(f.state.writes.length, 1);
});
await test('Swift UUID roundtrip preserves one-use binding and successor ownership', async () => {
  const f = fixture(); const b = await f.inspect();
  const result = await f.set({ ...b, providerBinding: b.providerBinding.toUpperCase() });
  assert.equal(result.confirmed, true, 'Swift UUID.uuidString uppercases the original provider token');
  assert.equal((await f.set(b)).reason, 'binding-unavailable', 'case variation cannot reuse a consumed token');
  assert.equal((await f.set({ ...result, providerBinding: result.providerBinding.toUpperCase() }, { factor: 2 })).confirmed, true);
  assert.deepEqual(f.state.writes, [[7, 1.5], [7, 2]]);
});
for (const mode of ['manual', 'disabled']) await test(`refuse ${mode} without zoomSettings mutation`, async () => {
  const f = fixture(); f.state.settings.mode = mode; assert.equal((await f.inspect()).reason, 'unsupported-zoom-mode'); assert.equal(f.state.writes.length, 0);
});
await test('reject unknown/request fields, bad counters and reset/default factor', async () => {
  const f = fixture();
  for (const extra of [{ repeat: 2 }, { inputCounters: [1] }, { inputCounters: [true, 2, 3, 4] }, { chromePID: -1 }]) {
    assert.equal((await f.controller.handle(f.request('inspect', extra), connection)).reason, 'invalid-request');
  }
  const b = await f.inspect(); for (const factor of [0, 0.1, 6, Infinity, NaN]) assert.equal((await f.set(b, { factor })).reason, 'invalid-request');
  assert.equal(f.state.writes.length, 0);
});
await test('missing capability API, navigating tab or popup are unavailable without write', async () => {
  for (const change of [(f) => { f.chrome.tabs.getZoom = undefined; }, (f) => { f.state.tab.pendingUrl = 'https://other.test'; },
    (f) => { f.state.window.type = 'popup'; }]) { const f = fixture(); change(f); assert.equal((await f.inspect()).confirmed, false); assert.equal(f.state.writes.length, 0); }
});
await test('late native admission never writes', async () => {
  const f = fixture(); const b = await f.inspect(); f.state.native = () => { f.state.time += 2501; return true; };
  assert.equal((await f.set(b)).attempted, false); assert.equal(f.state.writes.length, 0);
});
await test('after invocation navigation or API failure is uncertain, with no retry', async () => {
  for (const failure of ['navigation', 'api']) {
    const f = fixture(); const b = await f.inspect(); const normal = f.chrome.tabs.setZoom;
    f.chrome.tabs.setZoom = async (...args) => { await normal(...args);
      if (failure === 'api') throw Error('private error must not escape'); f.state.documentID = 'changed'; };
    const r = await f.set(b); assert.equal(r.state, 'uncertain'); assert.equal(r.attempted, true);
    assert.equal(r.confirmed, false); assert.equal(f.state.writes.length, 1); assert.ok(!JSON.stringify(r).includes('private error'));
  }
});
await test('no-op factor confirms without an API write', async () => {
  const f = fixture(); const b = await f.inspect(); const r = await f.set(b, { factor: b.factor }); assert.equal(r.confirmed, true); assert.equal(r.attempted, false);
});
await test('fresh replay IDs are never evicted to admit a 65th request', async () => {
  const f = fixture(); for (let i = 0; i < 64; i++) assert.equal((await f.inspect()).confirmed, true);
  assert.equal((await f.inspect()).reason, 'request-capacity'); f.state.time += 2501; assert.equal((await f.inspect()).confirmed, true);
});
await test('concurrent sets are refused rather than queued or replayed', async () => {
  const f = fixture(); const b1 = await f.inspect(); const b2 = await f.inspect(); let resume;
  f.state.native = () => new Promise((resolve) => { resume = resolve; });
  const pending = f.set(b1); while (!resume) await new Promise((resolve) => setTimeout(resolve, 0));
  assert.equal((await f.set(b2)).reason, 'zoom-write-in-progress'); f.state.native = true; resume(true);
  assert.equal((await pending).confirmed, true); assert.equal(f.state.writes.length, 1);
});
await test('a timed-out write blocks another set until the original API settles', async () => {
  const f = fixture(); const b = await f.inspect(); let settle;
  f.chrome.tabs.setZoom = () => new Promise((resolve) => { settle = resolve; });
  const r = await f.set(b, { issuedAt: f.state.time - 2490 });
  assert.equal(r.state, 'uncertain'); assert.equal(r.attempted, true);
  const next = await f.inspect(); assert.equal((await f.set(next)).reason, 'zoom-write-in-progress');
  settle(); await Promise.resolve();
});
await test('streaming revision uses a new own-confirmed binding and original factor/expiry', async () => {
  const f = fixture(); const b = await f.inspect(); const first = await f.set(b, { factor: 1.5 });
  assert.notEqual(first.providerBinding, b.providerBinding); assert.equal(first.bindingExpiresAt, b.bindingExpiresAt);
  f.state.time += 100;
  const revised = await f.set(first, { factor: b.factor * 1.2 });
  assert.equal(revised.confirmed, true); assert.equal(revised.factor, 1.5);
  assert.equal(revised.attempted, false); assert.equal(revised.bindingExpiresAt, b.bindingExpiresAt);
  const final = await f.set(revised, { factor: b.factor * 1.4 });
  assert.equal(final.factor, 1.75); assert.equal(final.confirmed, true);
  assert.deepEqual(f.state.writes, [[7, 1.5], [7, 1.75]]);
});
for (const change of ['manual zoom', 'original deadline', 'native input']) await test(`streaming continuation refuses ${change}`, async () => {
  const f = fixture(); const first = await f.set(await f.inspect());
  if (change === 'manual zoom') f.chrome.tabs.onZoomChange.fire({ tabId: 7, oldZoomFactor: 1.5, newZoomFactor: 1.5 });
  if (change === 'original deadline') f.state.time += 2501;
  if (change === 'native input') f.state.native = false;
  const r = await f.set(first, { factor: 2 }); assert.equal(r.attempted, false); assert.equal(f.state.writes.length, 1);
});
await test('Chrome optional defaultZoomFactor is not guessed or required for an actual factor write', async () => {
  const f = fixture(); delete f.state.settings.defaultZoomFactor; const b = await f.inspect();
  assert.equal(b.confirmed, true); assert.equal(b.defaultZoomFactor, undefined);
  assert.equal((await f.set(b)).confirmed, true); assert.equal(f.state.writes.length, 1);
});
console.log(`tab zoom: ${checks} checks passed`);
