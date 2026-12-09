// H Chat's two spoken rewind distances. Seeking also works on paused videos and preserves playback.
globalThis.AgentFlowExplicitRewind = (video, command, expiresAt) => {
  if (!Number.isFinite(expiresAt) || Date.now() >= expiresAt) return { ok: false, reason: 'stale-request' };
  const seconds = command === 'explicit-rewind-five' ? 5 : command === 'explicit-rewind-ten' ? 10 : 0;
  if (!seconds) return { ok: false, reason: 'invalid-request' };
  if (!video) return { ok: false, reason: 'no-video' };
  const before = video.currentTime;
  if (!Number.isFinite(before) || !video.seekable?.length) return { ok: false, reason: 'not-seekable' };
  try {
    for (let index = 0; index < video.seekable.length; index++) {
      const start = video.seekable.start(index);
      if (before < start || before > video.seekable.end(index)) continue;
      const target = Math.max(start, before - seconds);
      if (target === before) return { ok: true, sought: false, reason: 'at-start' };
      video.currentTime = target;
      const sought = Math.abs(video.currentTime - target) < 0.05 && video.currentTime < before;
      return { ok: sought, sought, reason: sought ? 'rewound' : 'seek-unconfirmed' };
    }
  } catch { return { ok: false, reason: 'seek-unconfirmed' }; }
  return { ok: false, reason: 'not-seekable' };
};
