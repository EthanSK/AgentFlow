// Ethan, 29 November 2026: “It just needs to send like up arrow or down arrow on the page.” This inert
// page fixture models the focus semantics those keys depend on (player focused → YouTube's 5% step;
// a focused text box → caret/typing; otherwise → page scroll) and runs the production content script's
// relative volume path against it. The production path must change the bound player's level exactly,
// with readback, and never construct or dispatch a key event, move focus, scroll, type, play, pause or
// unmute. No real page, media or Chrome. — Claude Opus 5.5
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { installYouTubeVolumePlayer } from './fixtures/youtube-volume-player.mjs';

const source = fs.readFileSync(
  new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/content-script.js`, import.meta.url), 'utf8');

const dispatched = [];
const focusCalls = [];
let keyboardEventsConstructed = 0;
class SpyTarget extends EventTarget {
  dispatchEvent(event) { dispatched.push({ type: event.type, key: event.key, target: this.label }); return super.dispatchEvent(event); }
  focus() { focusCalls.push(['focus', this.label]); }
  blur() { focusCalls.push(['blur', this.label]); }
}
class SpyKeyboardEvent extends Event {
  constructor(type, init = {}) { super(type, init); keyboardEventsConstructed++; this.key = init.key; }
}
class FakeVideo extends SpyTarget {
  constructor() {
    super(); this.label = 'video'; this.paused = false; this.ended = false; this.playbackRate = 1;
    this.currentTime = 30; this.duration = 120; this._volume = 0.5; this.muted = false; this.writes = 0; this.onWrite = null;
  }
  get volume() { return this._volume; }
  set volume(value) { this.writes++; this._volume = value; this.onWrite?.(value); }
}
class FakeTextArea extends SpyTarget {
  constructor() { super(); this.label = 'comment-box'; this.value = 'Draft comment'; this.selectionStart = 5; this.selectionEnd = 5; }
}
let video = new FakeVideo();
const player = Object.assign(new SpyTarget(), { label: 'movie_player' });
const comment = new FakeTextArea();
const page = { scrollTop: 300 };
const document = Object.assign(new SpyTarget(), {
  label: 'document', title: 'Test video', documentElement: {}, pictureInPictureElement: null,
  activeElement: comment, scrollingElement: page,
  querySelector: () => video,
});
const window = Object.assign(new SpyTarget(), { label: 'window', setInterval: () => 1, clearInterval: () => {}, scrollY: 300,
  scrollBy: () => { throw new Error('production must not scroll'); }, scrollTo: () => { throw new Error('production must not scroll'); } });

// The page's own handler, modelling YouTube's keyboard shortcuts as Ethan described them.
document.addEventListener('keydown', event => {
  if (!['ArrowUp', 'ArrowDown'].includes(event.key)) return;
  const sign = event.key === 'ArrowUp' ? 1 : -1;
  if (document.activeElement === player) {
    video.volume = Math.min(1, Math.max(0, Math.round((video.volume + sign * 0.05) * 100) / 100));
    if (sign > 0) video.muted = false; // Model a shortcut that can unmute; this is not live YouTube evidence. — GPT-6.1 Sol
  } else if (document.activeElement === comment) {
    comment.selectionStart = comment.selectionEnd = sign > 0 ? 0 : comment.value.length;
  } else { page.scrollTop += sign * -40; window.scrollY = page.scrollTop; }
});

let tokenSerial = 0;
let runtimeListener;
const context = vm.createContext({
  console, Date, URL, Promise, EventTarget, Event, KeyboardEvent: SpyKeyboardEvent, HTMLVideoElement: FakeVideo,
  crypto: { randomUUID: () => `00000000-0000-4000-8000-${String(++tokenSerial).padStart(12, '0')}` },
  MutationObserver: class { observe() {} disconnect() {} },
  document, window, location: { href: 'https://www.youtube.com/watch?v=test' }, setTimeout, clearTimeout,
  chrome: { runtime: { lastError: undefined, sendMessage: (_message, callback) => callback?.(),
    onMessage: { addListener: listener => { runtimeListener = listener; }, removeListener: () => {} } } },
});
installYouTubeVolumePlayer(context, FakeVideo);
vm.runInContext(source, context, { filename: 'content-script.js' });
assert.equal(typeof runtimeListener, 'function');

const send = message => { let response; runtimeListener(message, null, value => { response = value; }); return response; };
let serial = 0;
const discover = () => {
  const requestId = `00000000-0000-4000-8000-${String(++serial).padStart(12, '0')}`, expiresAt = Date.now() + 2000;
  return { ...send({ type: 'youtube-volume-discover', requestId, expiresAt }), requestId, expiresAt };
};
const adjust = (delta, extra = {}, binding = discover()) => send({ type: 'set-youtube-volume', playerToken: binding.playerToken,
  requestId: binding.requestId, volumeDeltaPercent: delta, expiresAt: binding.expiresAt, ...extra });
const snapshot = () => ({ active: document.activeElement, value: comment.value, caret: comment.selectionStart, scroll: page.scrollTop,
  scrollY: window.scrollY, paused: video.paused, muted: video.muted });

// 1. The fixture's focus model: a synthetic Up with the comment box focused moves its caret (and with
// nothing focused scrolls the page) rather than changing volume. This is why keys aren't used.
{
  const before = video.volume;
  document.dispatchEvent(new SpyKeyboardEvent('keydown', { key: 'ArrowUp' }));
  assert.equal(video.volume, before); assert.equal(comment.selectionStart, 0, 'fixture: key went to the focused text box');
  comment.selectionStart = comment.selectionEnd = 5;
  document.activeElement = null; document.dispatchEvent(new SpyKeyboardEvent('keydown', { key: 'ArrowDown' }));
  assert.equal(page.scrollTop, 340, 'fixture: key scrolled the page'); page.scrollTop = 300; window.scrollY = 300;
  document.activeElement = player; video.muted = true; document.dispatchEvent(new SpyKeyboardEvent('keydown', { key: 'ArrowUp' }));
  assert.equal(video.volume, 0.55); assert.equal(video.muted, false, 'fixture: modeled shortcut moves in 5% steps and unmutes');
  document.activeElement = comment; video.muted = false; video._volume = 0.5;
  dispatched.length = 0; keyboardEventsConstructed = 0; video.writes = 0;
}

// 2. Discovery advertises the relative receiver.
assert.equal(discover().relativeVolume, true);

// 3. Production relative path under every focus state: exact level, no key/focus/scroll/type/playback change.
for (const focused of [comment, player, null]) {
  for (const paused of [false, true]) for (const muted of [false, true]) {
    for (const [start, delta, expected] of [[0.4, 10, 0.5], [0.4, -25, 0.15], [0.97, 10, 1], [0.02, -10, 0], [0.333, 10, 0.43], [1, 10, 1], [0.6, 0, 0.6]]) {
      document.activeElement = focused; video.paused = paused; video.muted = muted; video._volume = start; video.writes = 0;
      const before = snapshot();
      const result = adjust(delta);
      assert.equal(result.confirmed, true, `confirmed ${start}${delta}`);
      assert.equal(video.volume, expected);
      assert.equal(result.previousVolumePercent, Math.round(start * 100));
      assert.equal(result.volumePercent, Math.round(expected * 100));
      assert.equal(result.volumePercent, Math.min(100, Math.max(0, result.previousVolumePercent + delta)), 'readback matches previous + delta');
      assert.equal(result.paused, paused); assert.equal(result.muted, muted); assert.equal(result.playing, !paused);
      assert.deepEqual(snapshot(), before, 'focus, caret, text, scroll, play/pause and mute unchanged');
      assert.ok(video.writes <= 1, 'at most one write');
      if (Math.abs(start - expected) < 1e-9) assert.equal(result.changed, false);
    }
  }
}
assert.equal(dispatched.length, 0, 'production dispatched no events of any kind');
assert.equal(keyboardEventsConstructed, 0, 'production constructed no keyboard event');
assert.deepEqual(focusCalls, [], 'production never focused or blurred anything');

// 4. An unreadable current level never becomes a guessed target, and nothing is written.
document.activeElement = comment;
for (const unreadable of [NaN, Infinity, -0.1, 1.5, undefined, '0.5']) {
  video = new FakeVideo(); video._volume = unreadable; const writes = video.writes;
  const result = adjust(10);
  assert.equal(result.confirmed, false); assert.equal(result.changed, false); assert.equal(result.reason, 'volume-unreadable');
  assert.equal(video.writes, writes, `no write for unreadable ${String(unreadable)}`);
}
video = new FakeVideo();
Object.defineProperty(video, 'volume', { get() { throw new Error('unreadable'); }, set() { throw new Error('must not write'); }, configurable: true });
assert.equal(adjust(10).reason, 'volume-unreadable', 'a throwing getter is unreadable, not unknown');
video = new FakeVideo();

// 5. Contract refusals before any write.
for (const delta of [-101, 101, 1.5, true, '10', null, NaN, Infinity]) {
  video._volume = 0.4; video.writes = 0;
  assert.equal(adjust(delta).reason, 'stale-player-or-volume'); assert.equal(video.writes, 0);
}
video.writes = 0;
assert.equal(adjust(10, { volumePercent: 30 }).reason, 'stale-player-or-volume', 'absolute and relative together refused');
assert.equal(send({ type: 'set-youtube-volume', ...discover(), volumeDeltaPercent: undefined }).reason, 'stale-player-or-volume', 'neither value refused');
assert.equal(video.writes, 0);
const once = discover(); assert.equal(adjust(10, {}, once).confirmed, true);
assert.equal(adjust(10, {}, once).reason, 'stale-player-or-volume', 'one-use player token: a relative change can never replay');
for (const mutate of [() => { video = new FakeVideo(); }, () => { video.currentSrc = 'new-source'; }, () => { context.location.href += '-other'; }, () => { video.ended = true; }]) {
  const old = video, binding = discover(); mutate(); const current = video.volume, writes = video.writes;
  assert.equal(adjust(10, {}, binding).confirmed, false); assert.equal(video.volume, current); assert.equal(video.writes, writes);
  old.ended = false; video = old; context.location.href = 'https://www.youtube.com/watch?v=test'; video.currentSrc = undefined;
}

// 6. The page answering the write by unmuting, pausing or ignoring it is never reported as confirmed.
for (const [name, onWrite] of [['unmuted', () => { video.muted = false; }], ['paused', () => { video.paused = true; }], ['changed source', () => { video.currentSrc = 'replacement'; }],
                               ['ignored', function () { this._volume = 0.4; }], ['other level', function () { this._volume = 0.45; }]]) {
  video = new FakeVideo(); video._volume = 0.4; video.muted = true; video.onWrite = onWrite.bind(video);
  const result = adjust(10);
  assert.equal(result.confirmed, false, name); assert.equal(result.reason, 'volume-unconfirmed', name);
}

// 7. The absolute contract is unchanged and carries no previous level.
video = new FakeVideo(); video._volume = 0.57;
const absolute = send({ type: 'set-youtube-volume', ...(({ playerToken, requestId, expiresAt }) => ({ playerToken, requestId, expiresAt }))(discover()), volumePercent: 30 });
assert.equal(absolute.confirmed, true); assert.equal(video.volume, 0.3); assert.equal('previousVolumePercent' in absolute, false);
assert.equal(dispatched.length, 0); assert.equal(keyboardEventsConstructed, 0);
console.log('H Chat relative YouTube volume focus/no-key production receiver cases: PASS');
