// The YouTube page-world adapter keeps the player's volume, slider and keyboard authority together.
// Loaded by the manifest or same-tab reinjection; it never starts playback or accepts native commands.
// Found and fixed by GPT-6.1 Sol.
(() => {
  if (!/^([^.]+\.)?youtube\.com$/i.test(location.hostname) || window.top !== window) return;
  const key = '__agentFlowYouTubeVolumeBridge';
  if (typeof globalThis[key] === 'function') globalThis[key]();
  let feedback = null;
  const clearFeedback = () => {
    if (!feedback) return;
    feedback.video.removeEventListener('volumechange', feedback.refresh);
    feedback.badge.remove();
    feedback = null;
  };
  const showFeedback = (video, result) => {
    try {
      const owner = video.closest('.html5-video-player');
      if (!owner || typeof document.createElement !== 'function' || typeof owner.appendChild !== 'function') return;
      if (feedback && (feedback.video !== video || feedback.badge.parentElement !== owner)) clearFeedback();
      if (!feedback) {
        const badge = document.createElement('output'); badge.className = 'agent-flow-volume';
        badge.setAttribute('role', 'status'); badge.setAttribute('aria-live', 'polite');
        Object.assign(badge.style, { position: 'absolute', zIndex: '60', pointerEvents: 'none',
          padding: '4px 7px', borderRadius: '4px', background: 'rgba(0,0,0,.72)',
          color: 'white', font: '600 13px/18px system-ui', whiteSpace: 'nowrap' });
        owner.appendChild(badge);
        const refresh = () => {
          try {
            if (!video.isConnected || video.closest('.html5-video-player') !== owner) { clearFeedback(); return; }
            const level = owner.getVolume(), muted = owner.isMuted();
            const confirmed = Number.isFinite(level) && level >= 0 && level <= 100 &&
              Math.abs(video.volume * 100 - level) < .01 && video.muted === muted;
            badge.textContent = confirmed ? `${muted ? '🔇' : '🔊'} ${Math.round(level)}%` : '🔊 ?';
            badge.style.border = confirmed ? '1px solid transparent' : '1px solid #fb923c';
          } catch { badge.textContent = '🔊 ?'; badge.style.border = '1px solid #fb923c'; }
        };
        feedback = { video, badge, refresh };
        video.addEventListener('volumechange', refresh);
      }
      // Follow manual slider/keyboard changes too; one event listener replaces permanent polling. — GPT-6.1 Sol
      const { badge } = feedback, bounds = video.getBoundingClientRect(), frame = owner.getBoundingClientRect();
      badge.style.left = `${Math.max(0, bounds.left - frame.left) + 12}px`;
      badge.style.top = `${Math.max(0, bounds.top - frame.top) + 42}px`;
      badge.textContent = result.confirmed ? `${result.muted ? '🔇' : '🔊'} ${result.volumePercent}%` : '🔊 ?';
      badge.style.border = result.confirmed ? '1px solid transparent' : '1px solid #fb923c';
    } catch { /* Feedback failure never repeats or changes a media receipt. */ }
  };
  const handle = event => {
    const video = event.composedPath()[0];
    if (!(video instanceof HTMLVideoElement) || !video.isConnected || video.ended) return;
    let request;
    try { request = JSON.parse(event.detail); } catch { return; }
    if (!request || typeof request.id !== 'string' || request.id.length > 80 ||
        !Number.isFinite(request.expiresAt) || Date.now() >= request.expiresAt ||
        typeof request.unmuteOnIncrease !== 'boolean') return;
    const absolute = request.volumePercent !== undefined;
    const relative = request.volumeDeltaPercent !== undefined;
    if (request.inspect !== true && (absolute === relative || (absolute
      ? !Number.isSafeInteger(request.volumePercent) || request.volumePercent < 0 || request.volumePercent > 100
      : !Number.isSafeInteger(request.volumeDeltaPercent) || request.volumeDeltaPercent < -100 || request.volumeDeltaPercent > 100))) return;
    const reply = result => {
      video.dispatchEvent(new CustomEvent('agent-flow-youtube-volume-response',
        { detail: JSON.stringify({ id: request.id, ...result }) }));
      if (request.inspect === true) return;
      // Ethan's top-left means inside this video, near its existing speed controls. — GPT-6.1 Sol
      showFeedback(video, result);
    };
    const player = video.closest('.html5-video-player');
    if (!player || typeof player.querySelector !== 'function' || player.querySelector('video.html5-main-video') !== video || typeof player.setVolume !== 'function' || typeof player.getVolume !== 'function' ||
        typeof player.isMuted !== 'function' || typeof player.unMute !== 'function') {
      reply({ confirmed: false, changed: false, reason: 'youtube-player-control-unavailable' }); return;
    }
    let attempted = false;
    try {
      const before = { volume: player.getVolume(), muted: video.muted, playerMuted: player.isMuted(), paused: video.paused, mediaVolume: video.volume, source: video.currentSrc, url: location.href };
      if (!Number.isFinite(before.volume) || before.volume < 0 || before.volume > 100 ||
          typeof before.muted !== 'boolean' || typeof before.playerMuted !== 'boolean' || typeof before.paused !== 'boolean' ||
          typeof before.mediaVolume !== 'number' || !Number.isFinite(before.mediaVolume) || before.mediaVolume < 0 || before.mediaVolume > 1) {
        reply({ confirmed: false, changed: false, reason: 'volume-unreadable' }); return;
      }
      if (request.inspect === true) {
        reply({ confirmed: true, capable: true, volumePercent: Math.round(before.volume),
          paused: before.paused, muted: before.muted }); return;
      }
      const target = absolute ? request.volumePercent
        : Math.min(100, Math.max(0, Math.round(before.volume) + request.volumeDeltaPercent));
      const shouldUnmute = request.unmuteOnIncrease && relative && request.volumeDeltaPercent > 0;
      // YouTube owns this value. Raw video.volume left its slider and next arrow-key step stale.
      // A setter exception or uncertain readback must never cause another relative write. — GPT-6.1 Sol
      if (target !== before.volume || Math.abs(before.mediaVolume * 100 - target) >= 0.01) {
        attempted = true; player.setVolume(target);
      }
      if (shouldUnmute && (before.muted || before.playerMuted)) { attempted = true; player.unMute(); }
      const volume = player.getVolume(), muted = player.isMuted();
      const confirmed = video.isConnected && video.closest('.html5-video-player') === player &&
        player.querySelector('video.html5-main-video') === video &&
        video.currentSrc === before.source && location.href === before.url &&
        video.paused === before.paused && !video.ended && Number.isFinite(volume) &&
        Math.abs(volume - target) < 0.01 && Math.abs(video.volume * 100 - target) < 0.01 &&
        muted === (shouldUnmute ? false : before.muted) && video.muted === muted;
      reply({ confirmed, changed: volume !== before.volume || muted !== before.muted || Math.abs(before.mediaVolume * 100 - target) >= 0.01,
        volumePercent: Math.round(volume), previousVolumePercent: Math.round(before.volume),
        paused: video.paused, playing: !video.paused && !video.ended, muted,
        reason: confirmed ? (volume === before.volume && muted === before.muted ? 'already-volume' : 'volume-set') : 'volume-unconfirmed' });
    } catch {
      reply({ confirmed: false, changed: false, reason: attempted ? 'volume-unconfirmed' : 'volume-unreadable' });
    }
  };
  window.addEventListener('agent-flow-youtube-volume-request', handle, true);
  globalThis[key] = () => {
    window.removeEventListener('agent-flow-youtube-volume-request', handle, true);
    clearFeedback();
  };
})();
