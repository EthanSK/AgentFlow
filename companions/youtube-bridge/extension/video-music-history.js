// Keeps each exact document/player's pre-pause Spotify choice in memory only.
// Native observations explain our suppression; unknown/manual changes invalidate old choices. — GPT-6.1 Sol
function createVideoMusicHistory(uuid = () => globalThis.crypto?.randomUUID?.()) {
  const videos = new Map();
  let bridge = null, provider = null, epoch = 0, suppression = null, af = null;
  const validUUID = value => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
  const fingerprint = value => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value);
  const known = value => value && fingerprint(value.spotifyFingerprint) && ['playing', 'paused', 'stopped'].includes(value.state);
  const invalidate = () => {
    epoch += 1;
    for (const value of videos.values()) { value.history = null; value.revision += 1; }
  };
  const bindBridge = instance => {
    if (!validUUID(instance)) return false;
    if (bridge !== instance.toUpperCase()) {
      bridge = instance.toUpperCase(); provider = null; suppression = null; af = null; invalidate();
    }
    return true;
  };
  const seed = video => {
    if (video.history || !video.playing || !known(provider) || suppression) return;
    video.history = { policy: provider.state === 'playing' ? 'allowCurrentMusic' : 'pauseCurrentMusic',
      spotifyFingerprint: provider.spotifyFingerprint, observedAt: provider.observedAt, observationEpoch: epoch };
  };
  const observeVideo = (tabId, documentId, report) => {
    if (!Number.isInteger(tabId) || typeof documentId !== 'string' || !documentId ||
        !validUUID(report.musicContextId) || !validUUID(report.musicDocumentToken)) {
      if (videos.has(tabId)) videos.delete(tabId);
      return;
    }
    let video = videos.get(tabId);
    if (!video || video.documentId !== documentId || video.contextId !== report.musicContextId ||
        video.documentToken !== report.musicDocumentToken) {
      video = { documentId, contextId: report.musicContextId, documentToken: report.musicDocumentToken,
        playing: report.playing === true, history: null, revision: 0 };
      videos.delete(tabId); videos.set(tabId, video);
      while (videos.size > 64) videos.delete(videos.keys().next().value);
    } else { video.playing = report.playing === true; }
    seed(video);
  };
  const observeProvider = value => {
    if (!value || value.protocolVersion !== 1 || !validUUID(value.bridgeInstanceId) ||
        value.bridgeInstanceId.toUpperCase() !== bridge || !validUUID(value.observerInstanceId) ||
        !Number.isSafeInteger(value.observerPid) || value.observerPid <= 0 ||
        !Number.isSafeInteger(value.observationSequence) || value.observationSequence < 0 ||
        !Number.isSafeInteger(value.observedAt) || value.observedAt < 0 ||
        !['playing', 'paused', 'stopped', 'notRunning', 'unknown'].includes(value.state)) {
      invalidate(); return false;
    }
    const previous = provider;
    const sameObserver = previous && previous.observerInstanceId === value.observerInstanceId &&
      previous.observerPid === value.observerPid;
    const sameState = previous && previous.state === value.state && previous.spotifyFingerprint === value.spotifyFingerprint;
    if (sameObserver && value.observationSequence === previous.observationSequence && sameState &&
        value.observedAt >= previous.observedAt) { provider = { ...value }; return true; }
    const contiguous = sameObserver && value.observationSequence === previous.observationSequence + 1 &&
      value.observedAt >= previous.observedAt;
    const expectedSuppression = contiguous && known(value) &&
      suppression?.fingerprint === value.spotifyFingerprint &&
      ((['willPause', 'paused'].includes(suppression.phase) && value.state === 'paused') ||
       (['willResume', 'resumed'].includes(suppression.phase) && value.state === 'playing'));
    provider = { ...value };
    if (expectedSuppression) {
      if (value.state === 'playing') suppression = null;
      return true;
    }
    if (contiguous && known(previous) && known(value) &&
        previous.spotifyFingerprint === value.spotifyFingerprint) {
      // Music listened to while the video is paused does not rewrite what the
      // user previously watched together. It DOES retire an already-issued
      // snapshot, so an intervening manual action cannot be overwritten late.
      epoch += 1;
      suppression = null;
      for (const video of videos.values()) {
        video.revision += 1;
        if (video.playing) { video.history = null; seed(video); }
      }
      return true;
    }
    // Sequence gaps, replaced observer/process/track and unexplained state changes
    // retire old history. While actually watching, fresh evidence can establish a
    // new choice; a paused video can never manufacture its previous preference.
    invalidate();
    suppression = null;
    if (!previous || contiguous) for (const video of videos.values()) seed(video);
    return true;
  };
  const observeSuppression = value => {
    if (!value || !validUUID(value.agentFlowInstanceId) || !Number.isSafeInteger(value.agentFlowPid) ||
        value.agentFlowPid <= 0 || !Number.isSafeInteger(value.eventSequence) || value.eventSequence < 0) {
      suppression = null; invalidate(); return;
    }
    const same = af && af.instance === value.agentFlowInstanceId && af.pid === value.agentFlowPid;
    if (value.phase === 'ownerEnded') {
      if (!af || same) { af = null; suppression = null; invalidate(); }
      return;
    }
    if (value.phase === 'ownershipSnapshot' && typeof value.suppressionActive === 'boolean' && value.eventSequence >= 0) {
      if (same && value.eventSequence < af.sequence) return;
      if (!same || value.eventSequence !== af.sequence) {
        invalidate();
        suppression = value.suppressionActive ? { fingerprint: null, phase: 'unobserved' } : null;
      } else if (!value.suppressionActive && suppression?.phase === 'unobserved') { suppression = null; }
      af = { instance: value.agentFlowInstanceId, pid: value.agentFlowPid, sequence: value.eventSequence };
      return;
    }
    if ((af && !same) || (same && value.eventSequence !== af.sequence + 1) || (!af && value.eventSequence !== 1)) invalidate();
    af = { instance: value.agentFlowInstanceId, pid: value.agentFlowPid, sequence: value.eventSequence };
    if (!fingerprint(value.spotifyFingerprint) || value.phase === 'indeterminate') {
      suppression = null; invalidate(); return;
    }
    // A provider callback can overtake the cross-process pre-Pause receipt. Its
    // already-paused observation cannot establish the prior co-play choice.
    // Found and fixed by GPT-6.1 Sol during final ordering review.
    if (value.phase === 'willPause' && provider?.state === 'paused' &&
        provider.spotifyFingerprint === value.spotifyFingerprint &&
        Number.isSafeInteger(value.observedAt) && provider.observedAt >= value.observedAt) invalidate();
    if (['willPause', 'paused', 'willResume', 'resumed'].includes(value.phase)) {
      suppression = { fingerprint: value.spotifyFingerprint, phase: value.phase };
    } else if (['retiring', 'retired', 'notPaused'].includes(value.phase)) {
      suppression = null;
    } else { suppression = null; invalidate(); }
  };
  const freeze = tabId => {
    const video = videos.get(tabId);
    if (!video?.history || !known(provider) || video.history.spotifyFingerprint !== provider.spotifyFingerprint) return null;
    return { tabId, videoContextId: video.contextId, documentId: video.documentId,
      documentToken: video.documentToken, revision: video.revision, ...video.history,
      providerObserver: provider.observerInstanceId, providerPid: provider.observerPid,
      providerSequence: provider.observationSequence, providerState: provider.state };
  };
  const finish = (frozen, response, preparation, issuedAt, now = Date.now()) => {
    const contextId = uuid();
    if (!validUUID(contextId) || now >= issuedAt + 2500) return null;
    const video = frozen && videos.get(frozen.tabId);
    const observation = preparation?.musicProviderObservation;
    const valid = video && video.revision === frozen.revision && video.contextId === frozen.videoContextId &&
      video.documentId === frozen.documentId && video.documentToken === frozen.documentToken &&
      response.musicContextId === frozen.videoContextId && response.musicDocumentToken === frozen.documentToken &&
      preparation?.musicPreparationConfirmed === true && known(observation) &&
      observation.spotifyFingerprint === frozen.spotifyFingerprint && known(provider) &&
      provider.spotifyFingerprint === frozen.spotifyFingerprint &&
      observation.observerInstanceId === provider.observerInstanceId && observation.observerPid === provider.observerPid &&
      observation.observationSequence === provider.observationSequence;
    const result = { version: 1, contextId, videoContextId: video?.contextId ?? (validUUID(response.musicContextId) ? response.musicContextId : contextId),
      policy: valid ? frozen.policy : 'unknown', ...(valid ? { spotifyFingerprint: frozen.spotifyFingerprint } : {}),
      observationEpoch: valid ? frozen.observationEpoch : epoch,
      observedAt: valid ? frozen.observedAt : now, validUntil: issuedAt + 2500 };
    if (valid && frozen.policy === 'allowCurrentMusic') {
      // Allow never starts music. If it stayed paused, that is now what the
      // user actually watches together; seed it on this or the next live report.
      video.history = null;
      seed(video);
    }
    return result;
  };
  const manualVideo = (tabId, action) => {
    const video = videos.get(tabId);
    if (!video) return;
    video.revision += 1;
    if (action === 'play') { video.history = null; seed(video); }
  };
  return { bindBridge, observeVideo, observeProvider, observeSuppression, freeze, finish, manualVideo,
    remove: tabId => videos.delete(tabId), invalidate };
}
