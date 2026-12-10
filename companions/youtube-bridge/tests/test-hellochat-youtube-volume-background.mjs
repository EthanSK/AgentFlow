// Execute the production worker with isolated Chrome/message fixtures; run with Node,
// or TEST_EXTENSION_DIR to qualify the packaged worker without live media. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const read = file => fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../extension'}/${file}`, import.meta.url), 'utf8');
const event = () => ({ listeners: [], addListener(fn) { this.listeners.push(fn); } });
function setup(stored = {}, initialUrl = 'https://video.example/watch') {
  const runtimeMessages = event(), nativeMessages = event(), commands = [], injections = [], nativeReplies = [];
  let url = initialUrl;
  let liveDocument = 'embed-document';
  let playing = true;
  let playBlocked = false;
  let queryDelay = null;
  let clockOffset = 0;
  const clock = class extends Date { static now() { return Date.now() + clockOffset; } };
  const chrome = {
    runtime: { id: 'extension', getURL: p => `chrome-extension://extension/${p}`,
      onMessage: runtimeMessages, onInstalled: event(), onStartup: event(),
      connectNative: () => ({ onMessage: nativeMessages, onDisconnect: event(), postMessage: message => nativeReplies.push(message) }) },
    storage: { local: { get: async keys => Object.fromEntries((Array.isArray(keys) ? keys : [keys]).map(k => [k, structuredClone(stored[k])])),
      set: async value => Object.assign(stored, structuredClone(value)), remove: async key => { delete stored[key]; } } },
    windows: { getLastFocused: async () => ({ id: 1 }), onRemoved: event() },
    alarms: { create() {}, clear: async () => true, onAlarm: event() },
    scripting: { executeScript: async request => { injections.push(request); return []; } },
    tabs: {
      onRemoved: event(), onActivated: event(), onReplaced: event(), onUpdated: event(),
      query: async () => {
        if (queryDelay) await queryDelay();
        return []; // The volume fixture supplies candidates after normal worker startup.
      },
      get: async () => ({ id: 7, url, windowId: 1, active: true, audible: playing }),
      sendMessage(id, message, options, callback) {
        if (typeof options === 'function') { callback = options; options = undefined; }
        if (message.type === 'state-request') { callback?.({ ok: true }); return; }
        commands.push({ id, message, options });
        if (['explicit-rewind-five', 'explicit-rewind-ten'].includes(message.command ?? message.type)) {
          callback?.({ ok: true, sought: true, reason: 'rewound' }); return;
        }

        if (message.type === 'generic-video-command') {
          if (options?.documentId !== liveDocument) {
            chrome.runtime.lastError = { message: 'Document is gone' }; callback?.(); delete chrome.runtime.lastError; return;
          }
          const pause = ['pause-youtube', 'explicit-pause-video'].includes(message.command);
          const play = ['resume-youtube', 'explicit-play-video'].includes(message.command);
          const paused = pause && playing;
          const resumed = play && !playing && !playBlocked;
          if (paused) playing = false;
          if (resumed) playing = true;
          callback?.({ ok: true, paused, resumed, reason: paused || resumed ? 'changed' :
            play ? (playBlocked ? 'play-blocked' : 'already-playing') : 'not-playing',
            sought: message.command === 'seek-youtube', speedHeld: message.command !== 'end-youtube-speed-hold' });
        } else {
          const paused = message.type === 'explicit-pause-video' && playing;
          const resumed = message.type === 'explicit-play-video' && !playing;
          if (paused) playing = false;
          if (resumed) playing = true;
          callback?.({ ok: true, paused, resumed: resumed || message.type === 'resume-youtube',
            reason: paused || resumed ? 'changed' : message.type === 'explicit-pause-video' ? 'not-playing' : 'already-playing' });
        }
      },
    },
  };
  let context;
  context = vm.createContext({ chrome, console: { debug() {}, warn() {} }, Date: clock, Map, Set, Promise, URL,
    // Accelerate only the browser deadline, preserving retry/backoff semantics in other fixtures.
    setTimeout: (fn, ms) => setTimeout(fn, ms === 2000 ? 5 : ms), clearTimeout,
    importScripts: (...files) => files.forEach(file => vm.runInContext(read(file), context)),
  });
  vm.runInContext(read('background.js'), context);
  const run = expression => vm.runInContext(expression, context);
  const sender = { id: 'extension', tab: { id: 7, title: 'Synthetic video', url }, frameId: 14, documentId: liveDocument, url: 'https://embed.example/player' };
  const report = (message, senderOverride = {}) => runtimeMessages.listeners[0](message, { ...sender, ...senderOverride }, () => {});
  report({ type: 'generic-video-state', instanceId: 'embed-instance', mediaId: 'exact-video', playing: true, area: 200000 });
  return { stored, run, commands, injections, report, chrome, nativeReplies,
    native: message => nativeMessages.listeners[0](message),
    blockPlay: () => { playBlocked = true; },
    setPlaying: value => { playing = value; },
    delayQuery: fn => { queryDelay = fn; },
    advanceClock: milliseconds => { clockOffset += milliseconds; },
    start: () => run("enqueueDictationOp('fixture-start', () => pauseYouTubeForDictation('fixture'))"),
    stop: () => run("enqueueDictationOp('fixture-stop', () => resumeYouTubeForDictation('fixture'))"),
    finish: () => run("enqueueDictationOp('fixture-finish', () => finishDictationPreservingPlayback('fixture'))"),
    navigate: () => { url = 'https://www.youtube.com/watch?v=different'; liveDocument = 'replacement-document';
      chrome.tabs.onUpdated.listeners.forEach(fn => fn(7, { url }, { url })); },
  };
}


const idle=f=>f.run('dictationOpChain');
const results=f=>f.nativeReplies.filter(m=>m.type==='hellochat-video-result');
const uuid=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const request=(f,n,value,issuedAt=Date.now())=>f.native({type:'hellochat-video-command',requestId:uuid(n),videoAction:'setVolume',volumePercent:value,issuedAt});
const tab=(id,extra={})=>({id,url:`https://www.youtube.com/watch?v=test${id}`,windowId:1,active:false,audible:false,playing:false,paused:true,pip:false,doc:`document-${id}`, ...extra});
function fixture(tabs=[tab(7,{active:true})], options={}) {
 const f=setup(options.stored || {});const map=new Map(tabs.map(t=>[t.id,t]));let discovered=0,mutations=0;
 f.run('tabPlayState.clear()');
 for(const t of tabs)if(t.playing || t.pip)f.run(`tabPlayState.set(${t.id}, ${JSON.stringify({playing:t.playing,isPiP:t.pip,lastPlayedAt:Date.now(),url:t.url})})`);
 f.chrome.tabs.query=async()=>{if(options.queryDelay)options.queryDelay(f);return tabs;};
 f.chrome.tabs.get=async id=>{if(!map.has(id))throw new Error('missing tab');return map.get(id);};
 f.chrome.scripting.executeScript=async req=>{
  f.injections.push(req);assert.equal(req.files,undefined,'discovery never injects a receiver');
  const t=map.get(req.target.tabId);return [{frameId:0,documentId:t.doc,result:t.url}];
 };
 f.chrome.tabs.sendMessage=(id,m,opts,cb)=>{
  if(typeof opts==='function'){cb=opts;opts=undefined;}
  if(m.type==='state-request'){cb?.({ok:true});return;}
  if(!['youtube-volume-discover','set-youtube-volume'].includes(m.type)){cb?.({ok:true,paused:false,resumed:false});return;}
  f.commands.push({id,message:m,options:opts});const t=map.get(id);
  if(m.type==='set-youtube-volume' && options.beforeMutation)options.beforeMutation(t,f);
  if(opts?.documentId!==t.doc || (options.missingReceiver && m.type==='set-youtube-volume')){
   f.chrome.runtime.lastError={message:'Document receiver unavailable'};cb();delete f.chrome.runtime.lastError;return;
  }
  if(m.type==='youtube-volume-discover'){
   discovered++;if(options.afterDiscovery)options.afterDiscovery(t,f);
   cb(options.discoveryFailure || (t.noVideo?{eligible:false,reason:'no-video'}:{eligible:true,playerToken:uuid(id),playing:t.playing,paused:t.paused,isPiP:t.pip,
    ...(t.oldPage?{}:{relativeVolume:true,synchronizedVolume:true})}));return;
  }
  mutations++;
  assert.equal(m.playerToken,uuid(id));
  if(m.volumeDeltaPercent!==undefined){
   const previous=t.level??50,after=Math.min(100,Math.max(0,previous+m.volumeDeltaPercent));
   cb(options.mutationFailure || {changed:after!==previous,confirmed:true,volumePercent:after,previousVolumePercent:previous,playing:t.playing,paused:t.paused,muted:true,reason:'volume-set'});return;
  }
  cb(options.mutationFailure || {changed:true,confirmed:true,volumePercent:m.volumePercent,playing:t.playing,paused:t.paused,muted:true,reason:'volume-set'});
 };
 return Object.assign(f,{map,discovered:()=>discovered,mutations:()=>mutations});
}
const writes=f=>f.commands.filter(c=>c.message.type==='set-youtube-volume');
const f=fixture();
f.native({type:'hellochat-video-status-request',requestId:uuid(0),issuedAt:Date.now()});
assert.deepEqual(Array.from(f.nativeReplies.find(m=>m.requestId===uuid(0)).capabilities),['videoPlaybackStateV1','agenticMouseYouTubeToggleV1','youtubeAbsoluteVolume','replyVideoPauseLeaseV1','explicitPlayShowsTargetV1','youtubeRelativeVolume','youtubePlayerVolumeV1','videoMusicResumeContextV1']);
request(f,1,30);request(f,1,30);await idle(f);
assert.equal(writes(f).length,1);assert.equal(results(f).length,1);assert.equal(results(f)[0].confirmed,true);
assert.equal(results(f)[0].volumePercent,30);assert.equal(results(f)[0].paused,true);assert.equal(results(f)[0].muted,true);
assert.equal(f.run('dictationPlaybackRelinquished'),false);
for(const [i,invalid] of [-1,101,1.5,true,'30',null,undefined].entries()) {request(f,10+i,invalid);await idle(f);assert.equal(results(f).at(-1).changed,false);}
assert.equal(writes(f).length,1);
request(f,50,20,Date.now()-3000);await idle(f);assert.equal(writes(f).length,1);
const generic=fixture([tab(7,{url:'https://video.example/watch',active:true})]);request(generic,60,20);await idle(generic);
assert.equal(writes(generic).length,0);assert.equal(results(generic).at(-1).reason,'no-youtube-target');
for(const options of [{mutationFailure:{confirmed:false,changed:false,reason:'volume-unconfirmed'}},{missingReceiver:true}]){
 const failed=fixture(undefined,options);request(failed,70,20);await idle(failed);
 assert.equal(results(failed).at(-1).confirmed,false);assert.equal(writes(failed).length,1);
 assert.equal(failed.injections.filter(v=>v.files).length,0);
}
const stale=fixture(undefined,{queryDelay:f=>f.advanceClock(3000)});request(stale,80,20);await idle(stale);assert.equal(writes(stale).length,0);
// The active paused page must not consume a command for audible background playback (review finding 1).
const background=fixture([tab(7,{active:true}),tab(8,{playing:true,paused:false,audible:true})]);
request(background,90,20);await idle(background);assert.equal(writes(background)[0].id,8);assert.equal(writes(background).length,1);
// A retained paused player outranks an unrelated active paused page when nothing is playing.
const retained=fixture([tab(7,{active:true}),tab(8)]);retained.run('helloChatPausedTarget={tabId:8}');
request(retained,91,20);await idle(retained);assert.equal(writes(retained)[0].id,8);
const pip=fixture([tab(7,{active:true,playing:true,paused:false,audible:true}),tab(8,{pip:true})]);
request(pip,92,20);await idle(pip);assert.equal(writes(pip)[0].id,8);
const ambiguous=fixture([tab(7,{playing:true,paused:false,audible:true}),tab(8,{playing:true,paused:false,audible:true})]);
request(ambiguous,93,20);await idle(ambiguous);assert.equal(writes(ambiguous).length,0);assert.equal(results(ambiguous).at(-1).reason,'ambiguous-youtube-target');
const none=fixture([tab(7,{noVideo:true})]);request(none,94,20);await idle(none);assert.equal(writes(none).length,0);
// Same-URL document replacement and different navigation both lose the frozen Chrome binding (finding 2).
for(const changeURL of [false,true]){
 const replaced=fixture(undefined,{beforeMutation:t=>{t.doc='replacement-document';if(changeURL)t.url+='-replacement';}});
 request(replaced,95,20);await idle(replaced);assert.equal(replaced.mutations(),0);assert.equal(writes(replaced).length,1);
 assert.equal(results(replaced).at(-1).confirmed,false);assert.equal(replaced.injections.filter(v=>v.files).length,0);
}
// Unknown discovery refuses before effect, and an uncertain effect never searches another player.
const unknown=fixture(undefined,{discoveryFailure:{eligible:true,playing:true,paused:false,isPiP:false}});
request(unknown,96,20);await idle(unknown);assert.equal(writes(unknown).length,0);
const uncertain=fixture([tab(7,{active:true,playing:true,paused:false}),tab(8)],{mutationFailure:{reason:'uncertain'}});
request(uncertain,97,20);await idle(uncertain);assert.equal(writes(uncertain).length,1);assert.equal(results(uncertain).at(-1).confirmed,false);
// Setting a level leaves the existing recording lease and explicit ownership untouched.
const owned=fixture();owned.run('dictationDepth=2;dictationPlaybackRelinquished=false');request(owned,98,20);await idle(owned);
assert.equal(owned.run('dictationDepth'),2);assert.equal(owned.run('dictationPlaybackRelinquished'),false);

// Current automatic pause ownership survives old playback recency (review finding 3).
const bindAutomatic=f=>f.run("dictationDepth=1;dictationPausedTabId=8;dictationPlaybackRelinquished=false;dictationAutoPauseSuppressed=false;dictationStartedAt=Date.now();dictationLastActivityAt=Date.now();tabPlayState.set(8,{playing:false,lastPlayedAt:Date.now()-120000,isPiP:false,url:'https://www.youtube.com/watch?v=test8'});");
const automatic=fixture([tab(7,{active:true}),tab(8)]);bindAutomatic(automatic);
request(automatic,110,10);await idle(automatic);assert.equal(writes(automatic)[0].id,8);
assert.equal(automatic.run('dictationPausedTabId'),8);assert.equal(automatic.run('dictationDepth'),1);
for(const change of ['dictationPlaybackRelinquished=true','dictationAutoPauseSuppressed=true','dictationStartedAt=Date.now()-MAX_DICTATION_MS-1','dictationDepth=0']){
 const retired=fixture([tab(7,{active:true}),tab(8)]);bindAutomatic(retired);retired.run(change);
 request(retired,111,10);await idle(retired);assert.ok(writes(retired).every(c=>c.id!==8),change);
}
const disabledOwner=fixture([tab(7,{active:true}),tab(8)],{stored:{voiceInkAutoPauseEnabled:false}});bindAutomatic(disabledOwner);
request(disabledOwner,115,10);await idle(disabledOwner);assert.ok(writes(disabledOwner).every(c=>c.id!==8));
const endedOwner=fixture([tab(7,{active:true}),tab(8,{noVideo:true})]);bindAutomatic(endedOwner);
request(endedOwner,112,10);await idle(endedOwner);assert.equal(writes(endedOwner).length,0,'no substitute for an ended retained owner');
const closedOwner=fixture([tab(7,{active:true})]);bindAutomatic(closedOwner);
request(closedOwner,113,10);await idle(closedOwner);assert.equal(writes(closedOwner).length,0,'removed target refuses before effect');
const lostDuringDiscovery=fixture([tab(7,{active:true}),tab(8)],{afterDiscovery:(t,f)=>{if(t.id===8)f.run('dictationPlaybackRelinquished=true');}});bindAutomatic(lostDuringDiscovery);
request(lostDuringDiscovery,114,10);await idle(lostDuringDiscovery);assert.equal(writes(lostDuringDiscovery).length,0,'later manual takeover invalidates the same lease');
const restored=fixture([tab(7,{active:true}),tab(8)],{stored:{dictationPausedTabId:8,dictationState:{depth:1,startedAt:Date.now(),lastActivityAt:Date.now(),token:7,playbackRelinquished:false,autoPauseSuppressed:false}}});
request(restored,115,10);await idle(restored);assert.equal(writes(restored)[0].id,8);assert.equal(restored.run('dictationDepth'),1);

// Relative volume shares discovery, selection and the one bound write; only the delta travels. — Claude Opus 5.5
const adjust=(f,n,delta,issuedAt=Date.now(),extra={})=>f.native({type:'hellochat-video-command',requestId:uuid(n),videoAction:'adjustVolume',volumeDeltaPercent:delta,issuedAt,...extra});
const rel=fixture([tab(7,{active:true,level:40})]);
adjust(rel,200,10);adjust(rel,200,10);await idle(rel);
assert.equal(writes(rel).length,1,'duplicate request id never writes twice');
assert.equal(writes(rel)[0].message.volumeDeltaPercent,10);assert.equal('volumePercent' in writes(rel)[0].message,false,'only the delta reaches the page');
assert.equal(writes(rel)[0].options.documentId,'document-7','bound to the discovered document');
let last=results(rel).at(-1);
assert.equal(last.videoAction,'adjustVolume');assert.equal(last.confirmed,true);assert.equal(last.previousVolumePercent,40);assert.equal(last.volumePercent,50);
assert.equal(last.muted,true,'mute is reported, never changed');
for(const [i,invalid] of [-101,101,1.5,true,'10',null,undefined,NaN,Infinity].entries()){adjust(rel,210+i,invalid);await idle(rel);
 assert.equal(results(rel).at(-1).reason,'invalid-or-stale-request');assert.equal(results(rel).at(-1).videoAction,'adjustVolume');}
adjust(rel,220,10,Date.now(),{volumePercent:30});await idle(rel);assert.equal(results(rel).at(-1).reason,'invalid-or-stale-request','absolute and relative together refused');
adjust(rel,221,10,Date.now()-3000);await idle(rel);assert.equal(results(rel).at(-1).reason,'invalid-or-stale-request');
assert.equal(writes(rel).length,1,'no invalid or stale relative request writes');
assert.equal(rel.injections.filter(v=>v.files).length,0,'relative discovery never injects');
const oldPage=fixture([tab(7,{active:true,oldPage:true})]);adjust(oldPage,230,10);await idle(oldPage);
assert.equal(writes(oldPage).length,0);assert.equal(results(oldPage).at(-1).reason,'volume-unsupported','an older page script never receives a delta');
request(oldPage,231,30);await idle(oldPage);assert.equal(writes(oldPage).length,0,'an older raw-DOM absolute receiver cannot claim player synchronization');
// The chosen player predates relative support: refuse rather than adjust a runner-up that does support it.
const mixed=fixture([tab(7,{active:true}),tab(8,{playing:true,paused:false,audible:true,oldPage:true})]);adjust(mixed,232,10);await idle(mixed);
assert.equal(writes(mixed).length,0);assert.equal(results(mixed).at(-1).reason,'volume-unsupported');
const relAmbiguous=fixture([tab(7,{playing:true,paused:false,audible:true}),tab(8,{playing:true,paused:false,audible:true})]);
adjust(relAmbiguous,233,10);await idle(relAmbiguous);assert.equal(writes(relAmbiguous).length,0);assert.equal(results(relAmbiguous).at(-1).reason,'ambiguous-youtube-target');
const relUnknown=fixture(undefined,{discoveryFailure:{eligible:true,playing:true,paused:false,isPiP:false}});
adjust(relUnknown,234,10);await idle(relUnknown);assert.equal(writes(relUnknown).length,0);
assert.equal(results(relUnknown).at(-1).reason,'discovery-unconfirmed','read-only discovery failure is a definite refusal');
const relLost=fixture(undefined,{missingReceiver:true});adjust(relLost,235,10);await idle(relLost);
assert.equal(writes(relLost).length,1);assert.equal(results(relLost).at(-1).confirmed,false);
assert.equal(results(relLost).at(-1).reason !== 'discovery-unconfirmed',true,'after the one-shot write boundary the result stays unknown');
assert.equal(relLost.injections.filter(v=>v.files).length,0,'no reinjection or retry after an unknown write');
const relUncertain=fixture([tab(7,{active:true,playing:true,paused:false}),tab(8)],{mutationFailure:{reason:'uncertain'}});
adjust(relUncertain,236,10);await idle(relUncertain);assert.equal(writes(relUncertain).length,1);assert.equal(results(relUncertain).at(-1).confirmed,false);
for(const [level,delta,after] of [[95,10,100],[3,-10,0],[100,10,100],[0,-10,0]]){
 const edge=fixture([tab(7,{active:true,level})]);adjust(edge,240,delta);await idle(edge);
 assert.equal(results(edge).at(-1).volumePercent,after);assert.equal(results(edge).at(-1).previousVolumePercent,level);
}
const relOwned=fixture();relOwned.run('dictationDepth=2;dictationPlaybackRelinquished=false');adjust(relOwned,250,-10);await idle(relOwned);
assert.equal(relOwned.run('dictationDepth'),2);assert.equal(relOwned.run('dictationPlaybackRelinquished'),false,'relative volume leaves recording ownership untouched');
const absoluteReply=fixture();request(absoluteReply,260,30);await idle(absoluteReply);
assert.equal('previousVolumePercent' in results(absoluteReply).at(-1),false,'absolute reply shape unchanged');assert.equal(results(absoluteReply).at(-1).videoAction,'setVolume');

console.log('H Chat absolute YouTube volume production worker/document/selection cases: PASS');

// Mouse steps use the same exact-document binding with independent ordered, two-second ownership.
const mouseStep = (f, n, delta, issuedAt = Date.now()) => f.native({type:'adjust-youtube-volume',
  requestId:uuid(n),issuedAt,volumeDelta:delta});
const mouseIdle = async f => {
  await f.run("typeof agenticMouseSpeedHoldOpChain === 'undefined' ? Promise.resolve() : agenticMouseSpeedHoldOpChain");
  await f.run('mouseVolumeChain');
};
const mouseResults = f => f.nativeReplies.filter(m => m.type==='youtube-volume-result');
const pausedMouse=fixture([tab(7,{active:true}),tab(8,{playing:true,paused:false,audible:true})]);
mouseStep(pausedMouse,300,.05);await mouseIdle(pausedMouse);
assert.equal(writes(pausedMouse).length,1);assert.equal(writes(pausedMouse)[0].id,7,'the intended paused active video stays eligible');
assert.equal(writes(pausedMouse)[0].message.unmuteOnIncrease,true);
assert.equal(mouseResults(pausedMouse).at(-1).requestId,uuid(300));
assert.equal(mouseResults(pausedMouse).at(-1).confirmed,true);
assert.deepEqual(Array.from(mouseResults(pausedMouse).at(-1).capabilities),['youtubePlayerVolumeV1']);
const mousePip=fixture([tab(7,{active:true}),tab(8,{pip:true})]);
mouseStep(mousePip,301,-.05);await mouseIdle(mousePip);assert.equal(writes(mousePip)[0].id,8);
const steps=fixture();
for(const [i,delta] of [.05,.05,-.05,-.05,.05].entries())mouseStep(steps,310+i,delta);
mouseStep(steps,310,.05);await mouseIdle(steps);
assert.deepEqual(writes(steps).map(c=>c.message.volumeDeltaPercent),[5,5,-5,-5,5],'arrival order and reversals survive discovery');
assert.equal(mouseResults(steps).length,5,'duplicate ID has no second effect or contradictory result');
const expiredMouse=fixture();mouseStep(expiredMouse,320,.05,Date.now()-2001);await mouseIdle(expiredMouse);
assert.equal(writes(expiredMouse).length,0);assert.equal(mouseResults(expiredMouse).at(-1).confirmed,false);
assert.ok(Number.isSafeInteger(mouseResults(expiredMouse).at(-1).issuedAt),'a definite stale refusal retains correlation through the native result hop');
const lostMouse=fixture(undefined,{missingReceiver:true});mouseStep(lostMouse,321,-.05);await mouseIdle(lostMouse);
assert.equal(writes(lostMouse).length,1);assert.equal(mouseResults(lostMouse).at(-1).confirmed,false);
assert.equal(lostMouse.injections.filter(v=>v.files).length,0,'lost write receipt is never replayed');
const wrongMouseDocument=fixture(undefined,{beforeMutation:t=>{t.doc='replacement-document';}});
mouseStep(wrongMouseDocument,322,.05);await mouseIdle(wrongMouseDocument);
assert.equal(wrongMouseDocument.mutations(),0);assert.equal(writes(wrongMouseDocument).length,1);
console.log('Mouse volume production queue/document/paused-target/receipt/no-replay cases: PASS');
// A departed PiP cache must not redirect a step away from the currently viewed paused video.
const staleMousePip=fixture([tab(7,{active:true}),tab(8,{playing:true,paused:false,audible:true})]);
staleMousePip.run("tabPlayState.set(8,{playing:true,isPiP:true,lastPlayedAt:Date.now(),url:'https://www.youtube.com/watch?v=test8'})");
mouseStep(staleMousePip,330,.05);await mouseIdle(staleMousePip);
assert.equal(writes(staleMousePip)[0].id,7,'live player PiP state overrides a stale cached PiP claim');

const soleFormerPip=fixture([tab(8,{playing:true,paused:false,audible:true})]);
soleFormerPip.run("tabPlayState.set(8,{playing:true,isPiP:true,lastPlayedAt:Date.now(),url:'https://www.youtube.com/watch?v=test8'})");
mouseStep(soleFormerPip,331,-.05);await mouseIdle(soleFormerPip);
assert.equal(writes(soleFormerPip).length,1);assert.equal(writes(soleFormerPip)[0].id,8,'the sole background player remains eligible after fresh rebinding');
console.log('Mouse stale-PiP/current-paused-target and sole-player fallback: PASS');
