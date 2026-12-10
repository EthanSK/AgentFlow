// Exercise the production receiver and page-world adapter against distinct player/DOM authorities. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { installYouTubeVolumePlayer } from './fixtures/youtube-volume-player.mjs';
class Video extends EventTarget {
  constructor() { super(); Object.assign(this, { paused: true, ended: false, volume: .5, muted: false,
    currentTime: 30, duration: 120, playbackRate: 1, currentSrc: 'fixture.mp4' }); }
}
let serial = 0, listener;
const video = new Video();
const context = vm.createContext({ console, Date, URL, Promise, HTMLVideoElement: Video,
  crypto: { randomUUID: () => `00000000-0000-4000-8000-${String(++serial).padStart(12, '0')}` },
  MutationObserver: class { observe() {} disconnect() {} },
  document: { title: 'Fixture', documentElement: {}, pictureInPictureElement: null, querySelector: () => video },
  location: { href: 'https://www.youtube.com/watch?v=fixture' },
  setTimeout, clearTimeout, window: { setInterval() {}, clearInterval() {} },
  chrome: { runtime: { sendMessage(_m, cb) { cb?.(); }, onMessage: { addListener: fn => { listener = fn; }, removeListener() {} } } },
});
installYouTubeVolumePlayer(context, Video);
let previousAdapterCleaned = false;
const previousAdapterCleanup = context.__agentFlowYouTubeVolumeBridge;
context.__agentFlowYouTubeVolumeBridge = () => { previousAdapterCleaned = true; previousAdapterCleanup(); };
vm.runInContext(fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/youtube-volume-bridge.js`, import.meta.url), 'utf8'), context);
assert.equal(previousAdapterCleaned, true, 'reinjection replaces the previous adapter instead of retaining stale code');
let playerLevel = 50, sliderLevel = 50, calls = 0;
const player = { querySelector: () => video, getVolume: () => playerLevel, isMuted: () => video.muted,
  setVolume: value => { calls++; playerLevel = value; sliderLevel = value; video.volume = value / 100; },
  mute: () => { video.muted = true; }, unMute: () => { video.muted = false; } };
video.closest = () => player;
vm.runInContext(fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/content-script.js`, import.meta.url), 'utf8'), context);
const send = message => { let response; listener(message, null, value => { response = value; }); return response; };
const step = delta => send({ type: 'adjust-youtube-volume', volumeDelta: delta, expiresAt: Date.now() + 2000 });
// Reproduce the original divergence: DOM-level volume writes do not alter the player's slider or next keyboard step.
video.volume = .1;
assert.equal(playerLevel, 50); assert.equal(sliderLevel, 50);
assert.equal(step(.05).volumeAdjusted, true);
assert.equal(video.volume, .55); assert.equal(playerLevel, 55); assert.equal(sliderLevel, 55);
player.setVolume(Math.min(100, player.getVolume() + 5));
assert.equal(video.volume, .6, 'the next keyboard-equivalent player step continues from the new value');
assert.equal(video.paused, true, 'paused video never starts');
for (let n = 0; n < 12; n++) assert.equal(step(.05).confirmed, true);
assert.equal(playerLevel, 100);
for (let n = 0; n < 20; n++) assert.equal(step(-.05).confirmed, true);
assert.equal(playerLevel, 0); assert.equal(sliderLevel, 0); assert.equal(video.volume, 0);
video.volume = .25;
assert.equal(step(-.05).confirmed, true, 'zero endpoint repairs a previously divergent DOM level');
assert.equal(video.volume, 0);
assert.equal(step(.05).volumePercent, 5); assert.equal(step(-.05).volumePercent, 0);
video.muted = true;
assert.equal(step(.05).muted, false, 'mouse volume-up deliberately unmutes');
const requestId = '00000000-0000-4000-8000-999999999999';
const discover = () => send({ type: 'youtube-volume-discover', requestId, expiresAt: Date.now() + 2000 });
const binding = discover(); video.muted = true;
const absolute = send({ type: 'set-youtube-volume', requestId, playerToken: binding.playerToken,
  volumePercent: 70, expiresAt: Date.now() + 2000 });
assert.equal(absolute.confirmed, true); assert.equal(playerLevel, 70); assert.equal(sliderLevel, 70);
assert.equal(video.muted, true, 'H Chat absolute volume preserves existing mute');
assert.equal(video.paused, true);
const before = calls;
assert.equal(send({ type: 'adjust-youtube-volume', volumeDelta: .05, expiresAt: Date.now() - 1 }).volumeAdjusted, false);
assert.equal(calls, before, 'expired command never writes');
video.closest = () => ({});
assert.equal(step(.05).confirmed, false); assert.equal(video.volume, .7, 'missing player API has no raw-DOM fallback');
video.closest = () => player;
const originalSetter = player.setVolume;
player.setVolume = value => { originalSetter(value); throw new Error('receipt lost'); };
const uncertain = step(-.05);
assert.equal(uncertain.confirmed, false); assert.equal(uncertain.reason, 'volume-unconfirmed');
assert.equal(calls, before + 1, 'uncertain relative setter runs once');
assert.equal(video.volume, .65); assert.equal(playerLevel, 65);
console.log('YouTube player/DOM/slider authority, paused volume, endpoints, rapid reversal, mute and no replay: PASS');
