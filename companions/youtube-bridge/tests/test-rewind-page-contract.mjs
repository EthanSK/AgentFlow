// Reuse the real page-listener fixture; never start Chrome or alter live media. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const fixtureURL = new URL('./test-youtube-jump-ahead.mjs', import.meta.url);
const fixture = fs.readFileSync(fixtureURL, 'utf8');
const marker = "const send = (type, token = 'hold-token', restorePlaybackRate) => {";
assert.equal(fixture.split(marker).length, 2);
const prefix = fixture.slice(0, fixture.indexOf(marker)).replace(/^import .*;\n/gm, '')
  .replaceAll('import.meta.url', JSON.stringify(fixtureURL.href));
const { runtimeListener, video, cleanup } = new Function('assert', 'fs', 'vm',
  `${prefix}\nreturn {runtimeListener,video,cleanup};`)(assert, fs, vm);
video.seekable = {length: 1, start: () => 2, end: () => 120};
const send = extras => { let response; runtimeListener({type:'seek-youtube', spokenRewind:true,
  expiresAt:Date.now()+2500, ...extras}, null, value => response=value); return response; };
for (const paused of [true, false]) {
  for (const seconds of [-5,-10,-37,-3600]) {
    video.currentTime=90; video.paused=paused; const rate=video.playbackRate;
    const response=send({seekSeconds:seconds}); const expected=Math.max(2,90+seconds);
    assert.equal(response.sought,true); assert.equal(video.currentTime,expected);
    assert.equal(response.movedSeconds,90-expected); assert.equal(video.paused,paused);
    assert.equal(video.playbackRate,rate);
  }
}
video.currentTime=2; assert.equal(send({seekSeconds:-37}).reason,'at-start');
for (const seconds of [null,true,'-5',0,1,-0.5,-3601]) {
  video.currentTime=90; assert.equal(send({seekSeconds:seconds}).reason,'invalid-seek-contract');
  assert.equal(video.currentTime,90);
}
video.currentTime=90; assert.equal(send({seekSeconds:-5,expiresAt:Date.now()-1}).reason,'playback-command-expired');
assert.equal(video.currentTime,90);
video.seekable={length:1,start:()=>100,end:()=>120};
assert.equal(send({seekSeconds:-5}).reason,'not-seekable'); assert.equal(video.currentTime,90);
cleanup();
console.log('PASS actual content listener: fixed/custom rewind, paused/playing, actual movement, range, expiry and invalid arguments');
