/* global chrome */
// A bounded, read-only video snapshot for H Chat's sentence timing. No page content,
// playback command, reinjection, ownership change or polling. — GPT-6.1 Sol
function createVideoPlaybackInspector({ chromeAPI = chrome, now = Date.now, bounded = operation => operation() } = {}) {
  const lifetime = 2500;
  const maximumTabs = 16;
  const fresh = issuedAt => Number.isSafeInteger(issuedAt) && issuedAt > 0 &&
    Number.isFinite(now()) && now() >= issuedAt && now() - issuedAt < lifetime;
  const unavailable = reason => ({ confirmed: false, reason });

  // Chrome executes this constant function in each accessible frame's isolated world.
  // Reading video properties cannot clear a recording lease or restore a speed hold.
  // Open shadow roots are bounded; an incomplete scan cannot prove no video is playing.
  // — GPT-6.1 Sol
  const readFrame = () => {
    const roots = [document];
    const seen = new Set();
    let complete = true;
    for (let index = 0; index < roots.length && index < 64; index += 1) {
      const root = roots[index];
      if (seen.has(root)) continue;
      seen.add(root);
      for (const video of root.querySelectorAll('video')) {
        if (video.isConnected && !video.paused && !video.ended && video.readyState >= 2) {
          return { playing: true, complete: true, observedAt: Date.now() };
        }
      }
      const elements = root.querySelectorAll('*');
      for (let n = 0; n < elements.length && n < 2048; n += 1) {
        if (elements[n].shadowRoot) roots.push(elements[n].shadowRoot);
      }
      if (elements.length > 2048) complete = false;
    }
    if (roots.length > 64) complete = false;
    return { playing: false, complete, observedAt: Date.now() };
  };

  return async (issuedAt, preferred = []) => {
    if (!fresh(issuedAt)) return unavailable('stale-request');
    let tabs;
    try {
      tabs = await bounded(() => chromeAPI.tabs.query({ url: ['http://*/*', 'https://*/*'] }), 'playback-state-tabs');
    } catch { return unavailable('playback-state-unavailable'); }
    if (!fresh(issuedAt)) return unavailable('stale-request');
    if (!Array.isArray(tabs)) return unavailable('playback-state-unavailable');
    const priority = new Set(preferred);
    const score = tab => (priority.has(tab.id) ? 100 : 0) + (tab.active === true ? 20 : 0) + (tab.audible === true ? 10 : 0);
    const unique = new Map(tabs.filter(tab => Number.isInteger(tab.id) && /^https?:\/\//.test(tab.url || '')).map(tab => [tab.id, tab]));
    const candidates = [...unique.values()].sort((a, b) => score(b) - score(a));
    if (!candidates.length) return { confirmed: true, playing: false, observedAt: now(), reason: 'no-browser-video' };
    const results = [];
    const reads = candidates.slice(0, maximumTabs).map(async tab => {
      let result = unavailable('playback-state-unavailable');
      try {
        if (!fresh(issuedAt)) throw new Error('expired');
        const frames = await bounded(() => chromeAPI.scripting.executeScript({ target: { tabId: tab.id, allFrames: true }, func: readFrame }), 'playback-state-frame');
        if (!fresh(issuedAt)) throw new Error('expired');
        if (!Array.isArray(frames) || !frames.length) throw new Error('no-frame');
        const values = frames.map(frame => frame.result);
        const valid = value => value && typeof value.playing === 'boolean' && typeof value.complete === 'boolean' &&
          Number.isSafeInteger(value.observedAt) && value.observedAt >= issuedAt && value.observedAt <= now();
        const playing = values.find(value => valid(value) && value.playing);
        if (playing) result = { confirmed: true, playing: true, observedAt: playing.observedAt, reason: 'video-playing' };
        else if (values.every(value => valid(value) && value.complete)) {
          result = { confirmed: true, playing: false, observedAt: Math.min(...values.map(value => value.observedAt)), reason: 'video-not-playing' };
        }
      } catch { /* Unknown stays unknown; no second request or media action. */ }
      results.push(result);
      if (result.confirmed && result.playing && fresh(issuedAt)) return result;
      throw new Error('no-playing-proof');
    });
    try {
      const result = await Promise.any(reads);
      return fresh(issuedAt) ? result : unavailable('stale-request');
    }
    catch {
      if (!fresh(issuedAt)) return unavailable('stale-request');
      if (candidates.length <= maximumTabs && results.length === candidates.length && results.every(value => value.confirmed)) {
        return { confirmed: true, playing: false, observedAt: Math.min(...results.map(value => value.observedAt)), reason: 'video-not-playing' };
      }
      return unavailable('playback-state-unavailable');
    }
  };
}
