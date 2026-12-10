// Run with node: exercise the production read-only video inspector with inert Chrome and DOM ports.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const source = fs.readFileSync(path.join(root, 'extension/video-playback-state.js'), 'utf8');
let checks = 0;
const test = async (name, fn) => { await fn(); checks += 1; console.log('PASS', name); };
function fixture(options = {}) {
  const issuedAt = 1_800_000_000_000;
  let clock = issuedAt;
  const calls = [];
  const context = vm.createContext({ Date: { now: () => clock }, document: options.document });
  vm.runInContext(source, context);
  const tabs = options.tabs ?? [{ id: 1, url: 'https://example.test/video' }];
  const api = {
    tabs: { query: async () => { calls.push('query'); return options.query ? options.query(() => { clock += 2500; }) : tabs; } },
    scripting: { executeScript: async request => {
      calls.push(request.target.tabId);
      assert.equal(request.target.allFrames, true);
      if (options.inspect) return options.inspect(request, () => { clock += 2500; });
      return [{ frameId: 0, result: options.document ? request.func() : { playing: true, complete: true, observedAt: clock } }];
    } },
  };
  const inspect = context.createVideoPlaybackInspector({ chromeAPI: api, now: () => clock });
  return { issuedAt, calls, inspect };
}
for (const offset of [-2500, 1]) {
  await test(`invalid request age ${offset} performs no reads`, async () => {
    const f = fixture(); const result = await f.inspect(f.issuedAt + offset);
    assert.equal(result.confirmed, false); assert.equal(f.calls.length, 0);
  });
}
await test('a current real video snapshot confirms playback', async () => {
  const f = fixture(); const r = await f.inspect(f.issuedAt);
  assert.equal(r.confirmed, true); assert.equal(r.playing, true); assert.equal(r.observedAt, f.issuedAt);
  assert.deepEqual(f.calls, ['query', 1]);
});
await test('a connected browser without eligible tabs is not playback', async () => {
  const f = fixture({ tabs: [] }); const r = await f.inspect(f.issuedAt);
  assert.equal(r.confirmed, true); assert.equal(r.playing, false); assert.deepEqual(f.calls, ['query']);
});
for (const value of [undefined, { playing: true, complete: true, observedAt: false },
  { playing: true, complete: true, observedAt: 1 }, { playing: true, complete: true, observedAt: 1_900_000_000_000 }]) {
  await test('missing or invalid measured observation is unknown', async () => {
    const f = fixture({ inspect: async () => [{ result: value }] });
    assert.equal((await f.inspect(f.issuedAt)).confirmed, false);
  });
}
await test('read failures remain unknown and never retry', async () => {
  const f = fixture({ inspect: async () => { throw new Error('unreachable'); } });
  assert.equal((await f.inspect(f.issuedAt)).confirmed, false); assert.deepEqual(f.calls, ['query', 1]);
});
await test('query expiry keeps the original bound and issues no frame read', async () => {
  const f = fixture({ query: expire => { expire(); return [{ id: 1, url: 'https://example.test/' }]; } });
  assert.equal((await f.inspect(f.issuedAt)).reason, 'stale-request'); assert.deepEqual(f.calls, ['query']);
});
await test('a late positive frame cannot grant playback authority', async () => {
  const f = fixture({ inspect: async (_, expire) => { expire(); return [{ result: { playing: true, complete: true, observedAt: 1_800_000_000_000 } }]; } });
  assert.equal((await f.inspect(f.issuedAt)).reason, 'stale-request');
});
await test('one positive read does not wait for a frozen unrelated renderer', async () => {
  const f = fixture({ tabs: [{ id: 1, url: 'https://example.test/' }, { id: 2, url: 'https://example.test/' }],
    inspect: async request => request.target.tabId === 1 ? new Promise(() => {}) : [{ result: { playing: true, complete: true, observedAt: 1_800_000_000_000 } }] });
  assert.equal((await f.inspect(f.issuedAt)).playing, true);
});
await test('read count is bounded and a partial negative stays unknown', async () => {
  const tabs = Array.from({ length: 17 }, (_, n) => ({ id: n + 1, url: 'https://example.test/' }));
  const f = fixture({ tabs, inspect: async () => [{ result: { playing: false, complete: true, observedAt: 1_800_000_000_000 } }] });
  assert.equal((await f.inspect(f.issuedAt)).confirmed, false); assert.equal(f.calls.length, 17);
});
await test('cached playing IDs prioritize a read but are not proof themselves', async () => {
  const tabs = Array.from({ length: 17 }, (_, n) => ({ id: n + 1, url: 'https://example.test/' }));
  const f = fixture({ tabs, inspect: async request => [{ result: { playing: request.target.tabId === 17, complete: true, observedAt: 1_800_000_000_000 } }] });
  assert.equal((await f.inspect(f.issuedAt, [17])).playing, true); assert.equal(f.calls[1], 17);
});
for (const state of [{ paused: false, ended: false, readyState: 2, expected: true },
  { paused: true, ended: false, readyState: 4, expected: false },
  { paused: false, ended: true, readyState: 4, expected: false },
  { paused: false, ended: false, readyState: 1, expected: false }]) {
  await test('the actual isolated-page function only reads current video properties', async () => {
    let writes = 0;
    const video = { isConnected: true, ...state, play() { writes += 1; }, pause() { writes += 1; } };
    Object.defineProperty(video, 'volume', { set() { writes += 1; }, get() { return 0.5; } });
    const document = { querySelectorAll: selector => selector === 'video' ? [video] : [] };
    const f = fixture({ document }); const r = await f.inspect(f.issuedAt);
    assert.equal(r.confirmed, true); assert.equal(r.playing, state.expected); assert.equal(writes, 0);
  });
}
await test('open shadow-root video is read without injecting a page adapter', async () => {
  const shadow = { querySelectorAll: selector => selector === 'video' ? [{ isConnected: true, paused: false, ended: false, readyState: 4 }] : [] };
  const document = { querySelectorAll: selector => selector === '*' ? [{ shadowRoot: shadow }] : [] };
  const f = fixture({ document }); assert.equal((await f.inspect(f.issuedAt)).playing, true);
});
console.log(`Video playback state: ${checks} checks passed; no live Chrome, media or ownership actions.`);
