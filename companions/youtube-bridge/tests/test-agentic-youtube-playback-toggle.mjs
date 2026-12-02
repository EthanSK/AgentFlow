// Verifies the replacement side-button + wheel-click toggle and ordinary immediate rewind in the actual page listener. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(
  new URL('../extension/content-script.js', import.meta.url),
  'utf8',
);

class FakeVideo extends EventTarget {
  play() { this.paused = false; this.dispatchEvent(new Event("play")); return Promise.resolve(); }
  pause() { this.paused = true; this.dispatchEvent(new Event("pause")); }
  constructor() {
    super();
    this.paused = false;
    this.ended = false;
    this.playbackRate = 1;
    this.currentTime = 30;
    this.duration = 120;
  }
}

const video = new FakeVideo();
let runtimeListener;
const reports = [];
const pageLocation = { href: "https://www.youtube.com/watch?v=test" };
const context = vm.createContext({
  console,
  Date,
  URL,
  Promise,
  EventTarget, Event,
  navigator: { userActivation: { isActive: false } },
  HTMLVideoElement: FakeVideo,
  MutationObserver: class {
    observe() {}
    disconnect() {}
  },
  document: {
    title: 'Test video',
    documentElement: {},
    pictureInPictureElement: null,
    querySelector: () => video,
  },
  location: pageLocation,
  setTimeout,
  clearTimeout,
  window: {
    setTimeout,
    setInterval: () => 1,
    clearInterval: () => {},
  },
  chrome: {
    runtime: {
      lastError: undefined,
      sendMessage: (message, callback) => { reports.push(message); callback?.(); },
      onMessage: {
        addListener: (listener) => { runtimeListener = listener; },
        removeListener: () => {},
      },
    },
  },
});

vm.runInContext(source, context, { filename: 'content-script.js' });

const send = message => new Promise(resolve => runtimeListener(message, null, resolve));
let sequence = 0;
const token = () => `00000000-0000-4000-8000-${String(++sequence).padStart(12, '0')}`;
const click = (id, videoAction = 'togglePlayback', expiresAt = Date.now()+2000) => send({
  type: 'youtube-mouse-click', requestId: id, videoAction, expiresAt,
});
for (const start of [0, 2, 30, 119.9]) {
  video.currentTime = start; video.paused = false;
  const id = token();
  assert.equal((await click(id)).paused, true);
  assert.equal(video.currentTime, start, 'toggle must not seek');
  assert.equal((await click(id)).ok, false, 'duplicate must not reverse the toggle');
  assert.equal(video.paused, true);
  assert.equal((await click(token())).paused, false, 'the next real gesture resumes');
  assert.equal(video.currentTime, start);
}
video.currentTime = 30; video.paused = false;
await send({type:'seek-youtube',seekSeconds:-5});
assert.equal(video.currentTime, 25);
await send({type:'seek-youtube',seekSeconds:-5});
assert.equal(video.currentTime, 20, 'ordinary double clicks rewind twice');
assert.equal(video.paused, false);
assert.equal((await click(token(), 'restoreAndPause')).ok, false, 'retired pause-only action rejected');
assert.equal((await click(token(), 'togglePlayback', Date.now()-1)).ok, false);
assert.equal(video.paused, false);
assert.ok(reports.some(m=>m.type==='youtube-manual-playback-control' && m.action==='pause'));
assert.ok(reports.some(m=>m.type==='youtube-manual-playback-control' && m.action==='play'));
console.log('PASS actual content listener: pause AND play, no seeks, duplicate/expiry guards, retired pause rejected, normal rewind and manual ownership');
