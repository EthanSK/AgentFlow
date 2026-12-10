// Bind the real page-world adapter to isolated receiver tests; no browser, native host or media runs. — GPT-6.1 Sol
import fs from 'node:fs';
import vm from 'node:vm';
export function installYouTubeVolumePlayer(context, Video) {
  class DetailEvent extends Event { constructor(type, options) { super(type, options); this.detail = options?.detail; } }
  context.CustomEvent = DetailEvent;
  context.location.hostname = 'www.youtube.com';
  context.window.top = context.window;
  const listeners = new Map(), players = new WeakMap();
  context.window.addEventListener = (type, handler) => listeners.set(type, handler);
  context.window.removeEventListener = (type, handler) => { if (listeners.get(type) === handler) listeners.delete(type); };
  Video.prototype.isConnected = true;
  const originalClosest = Video.prototype.closest;
  Video.prototype.closest = function () {
    if (!players.has(this)) players.set(this, { ...originalClosest?.call(this),
      querySelector: selector => selector === 'video.html5-main-video' ? this : originalClosest?.call(this)?.querySelector?.(selector),
      getVolume: () => this.volume * 100,
      setVolume: percent => { this.volume = percent / 100; }, isMuted: () => this.muted,
      mute: () => { this.muted = true; }, unMute: () => { this.muted = false; } });
    return players.get(this);
  };
  const originalDispatch = EventTarget.prototype.dispatchEvent;
  Video.prototype.dispatchEvent = function (event) {
    listeners.get(event.type)?.({ detail: event.detail, composedPath: () => [this] });
    return originalDispatch.call(this, event);
  };
  vm.runInContext(fs.readFileSync(new URL(`${process.env.TEST_EXTENSION_DIR || '../../extension'}/youtube-volume-bridge.js`, import.meta.url), 'utf8'), context);
}
