import assert from 'node:assert/strict';
import '../extension/explicit-rewind.js';

const rewind = globalThis.AgentFlowExplicitRewind;
const deadline = Date.now() + 3000;
for (const paused of [true, false]) {
  const video = { currentTime: 21, paused, seekable: { length: 1, start: () => 2, end: () => 30 } };
  assert.equal(rewind(video, 'explicit-rewind-five', deadline).sought, true);
  assert.equal(video.currentTime, 16);
  assert.equal(rewind(video, 'explicit-rewind-ten', deadline).sought, true);
  assert.equal(video.currentTime, 6);
  assert.equal(rewind(video, 'explicit-rewind-ten', deadline).sought, true);
  assert.equal(video.currentTime, 2);
  assert.equal(rewind(video, 'explicit-rewind-five', deadline).reason, 'at-start');
  assert.equal(video.paused, paused);
  assert.equal(rewind(video, 'explicit-rewind-ten', Date.now()-1).reason, 'stale-request');
}
assert.equal(rewind(null, 'explicit-rewind-five', deadline).reason, 'no-video');
console.log('PASS rewind while paused or playing, seek range, start boundary, stale and missing target');
