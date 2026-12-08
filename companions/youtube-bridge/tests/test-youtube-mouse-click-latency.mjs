// A real-worker replay of redundant Chrome metadata waits, with no live browser/media.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
const directory = process.env.TEST_EXTENSION_DIR || new URL('../extension/', import.meta.url);
const source = fs.readFileSync(typeof directory === 'string' ? path.join(directory, 'background.js') : new URL('background.js', directory), 'utf8');
const event = () => ({ addListener() {} });
function fixture({ cost = 750, changedURL = false, missing = false, uncertain = false, changeOnGet = Infinity } = {}) {
  const initialMissing = missing;
  let now = 10_000, gets = 0, owns = 0, injections = 0;
  const sends = [], replies = [], queries = [];
  const tab = { id: 7, windowId: 1, active: true, audible: true, url: 'https://www.youtube.com/watch?v=fixture' };
  const delayed = (value, duration) => {
    const completes = now + duration;
    return Promise.resolve().then(() => { now = Math.max(now, completes); return value; });
  };
  const chrome = {
    runtime: { id:'fixture', getURL:p=>p, onMessage:event(),onInstalled:event(),onStartup:event(),
      connectNative:()=>({onMessage:event(),onDisconnect:event(),postMessage:m=>replies.push(m)}) },
    alarms:{create(){},clear:async()=>true,onAlarm:event()},
    storage:{local:{get:async()=>({}),set:async()=>{},remove:async()=>{}}},
    windows:{onRemoved:event(),getLastFocused:()=>delayed({id:1},150)},
    scripting:{executeScript:async()=>{ injections++; missing=false; return []; }},
    tabs:{onRemoved:event(),onActivated:event(),onReplaced:event(),onUpdated:event(),
      query:q=>{queries.push(q);return delayed([tab],q.url.includes('https://*/*')?800:150);},
      get:async id=>{gets++;return delayed({...tab,id,url:changedURL || gets >= changeOnGet ? 'https://example.com/' : tab.url},cost);},
      sendMessage:(id,message,callback)=>{
        if(message.type!=='youtube-mouse-click'){callback?.({});return;}
        sends.push({id,...message,at:now});
        if(missing||uncertain){chrome.runtime.lastError={message:uncertain?'The message port closed before a response was received':'Receiving end does not exist'};callback();chrome.runtime.lastError=undefined;return;}
        callback({ok:now<message.expiresAt,paused:true,reason:now<message.expiresAt?'playback-paused':'invalid-or-expired-click'});
      }},
  };
  class Clock extends Date {static now(){return now;}}
  const context=vm.createContext({chrome,Date:Clock,Map,Set,Promise,URL,setTimeout,clearTimeout,
    console:{debug(){},warn(){}},importScripts(){},
    createGenericVideoRouter:()=>({waitForBrowser:operation=>operation(),owns:async()=>{owns++;return false;},aggregate:()=>null}),
    createChromeTabHistoryController:()=>({initialize:async()=>{},removed(){},activated(){},replaced(){},windowRemoved(){}}),
    createChromeWebsiteOpener:()=>({})});
  vm.runInContext(source,context);
  const run=code=>vm.runInContext(code,context);
  return {run,sends,replies,queries,stats:()=>({gets,owns,injections,now}),reset:()=>{missing=initialMissing;now=10_000;gets=owns=injections=0;sends.length=replies.length=queries.length=0;}};
}
const request={requestId:'00000000-0000-4000-8000-000000000001',videoAction:'togglePlayback',issuedAt:10_000};
const h=fixture();await new Promise(r=>setTimeout(r,0));h.reset();
await h.run(`handleYouTubeMouseClick(${JSON.stringify(request)})`);
assert.equal(h.replies.at(-1)?.reason,'playback-paused','one selected YouTube toggle must fit its ORIGINAL 2000ms deadline');
assert.equal(h.sends.length,1);assert(h.sends[0].at<h.sends[0].expiresAt);
assert.equal(h.stats().owns,0,'already-verified YouTube target must not repeat the generic adapter discovery');
assert.equal(h.stats().gets,1,'one fresh target URL read; no second browser metadata lookup');
assert(!h.queries[0].url.includes('https://*/*'),'YouTube-only toggle must not enumerate every HTTP tab');
await h.run(`handleYouTubeMouseClick(${JSON.stringify(request)})`);assert.equal(h.sends.length,1,'duplicate cannot flip playback twice');
for(const options of [{changedURL:true},{cost:2100}]){
 const f=fixture(options);await new Promise(r=>setTimeout(r,0));f.reset();
 await f.run(`handleYouTubeMouseClick(${JSON.stringify(request)})`);
 assert.equal(f.sends.length,0,'navigation and expired lookup never actuate');
 assert.equal(f.replies.at(-1)?.requestId,request.requestId,'every refused recognized request retains its correlated result');
}
const u=fixture({uncertain:true});await new Promise(r=>setTimeout(r,0));u.reset();
await u.run(`handleYouTubeMouseClick(${JSON.stringify(request)})`);
assert.equal(u.sends.length,1);assert.equal(u.stats().injections,0,'uncertain toggle never injects or retries');
for (const changeOnGet of [Infinity, 2, 3, 4]) {
 const f=fixture({cost:20,missing:true,changeOnGet});await new Promise(r=>setTimeout(r,0));f.reset();
 await f.run(`handleYouTubeMouseClick(${JSON.stringify(request)})`);
 assert.equal(f.sends.length,changeOnGet===Infinity?2:1,'only known missing receiver recovers once on the same fresh YouTube target');
 assert.equal(f.stats().injections,changeOnGet<=3?0:1,'navigation before injection must refuse recovery');
}
console.log('PASS real worker: YouTube-only narrow discovery, one adapter proof, original expiry, duplicate/navigation/refusal correlation and no uncertain replay');
