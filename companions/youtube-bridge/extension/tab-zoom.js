// Exact Chrome tab zoom for H Chat. background.js supplies the existing native-port admission;
// this module never selects a player, changes zoom settings, or emits input. — GPT-6.1 Sol
(() => {
  'use strict';

  const createController = ({ chrome, admit, now = Date.now, uuid = () => crypto.randomUUID() }) => {
    let instanceID;
    const requests = new Map();
    const bindings = new Map();
    const tabEpochs = new Map();
    let focusEpoch = 0;
    let connectionEpoch = 0;
    let activeWrite = null;
    let hasSetInFlight = false;
    let hasWriteUnsettled = false;
    const available = () => ['get', 'getZoom', 'setZoom', 'getZoomSettings'].every((key) =>
      typeof chrome.tabs?.[key] === 'function') && typeof chrome.windows?.getLastFocused === 'function' &&
      typeof chrome.scripting?.executeScript === 'function' &&
      [chrome.tabs?.onUpdated, chrome.tabs?.onRemoved, chrome.tabs?.onReplaced,
        chrome.tabs?.onActivated, chrome.tabs?.onZoomChange, chrome.windows?.onFocusChanged]
        .every((event) => typeof event?.addListener === 'function');

    const invalidateTab = (tabID) => {
      tabEpochs.set(tabID, (tabEpochs.get(tabID) ?? 0) + 1);
      for (const [token, binding] of bindings) if (binding.tabID === tabID) bindings.delete(token);
      // Only current bindings/in-flight snapshots need epochs. Bound the history of closed tabs.
      if (tabEpochs.size > 128) { bindings.clear(); tabEpochs.clear(); connectionEpoch += 1; }
    };
    const invalidateFocus = () => { focusEpoch += 1; bindings.clear(); };
    chrome.tabs?.onUpdated?.addListener((tabID, change) => {
      if (['url', 'status', 'pendingUrl', 'discarded'].some((key) => Object.hasOwn(change, key))) invalidateTab(tabID);
    });
    chrome.tabs?.onRemoved?.addListener(invalidateTab);
    chrome.tabs?.onReplaced?.addListener((added, removed) => { invalidateTab(added); invalidateTab(removed); });
    chrome.tabs?.onActivated?.addListener(invalidateFocus);
    chrome.windows?.onFocusChanged?.addListener(invalidateFocus);
    chrome.tabs?.onZoomChange?.addListener((change) => {
      // Chrome emits our own zoom event too. Accept at most its exact old→new transition;
      // any other event invalidates the observation, including a manual change back. — GPT-6.1 Sol
      if (activeWrite?.tabID === change.tabId && !activeWrite.eventSeen &&
          sameFactor(change.oldZoomFactor, activeWrite.before) && sameFactor(change.newZoomFactor, activeWrite.after) &&
          change.zoomSettings?.mode === activeWrite.settings.mode &&
          change.zoomSettings?.scope === activeWrite.settings.scope) activeWrite.eventSeen = true;
      else invalidateTab(change.tabId);
      for (const [token, binding] of bindings) if (binding.tabID === change.tabId) bindings.delete(token);
    });

    const epoch = (tabID) => `${connectionEpoch}:${focusEpoch}:${tabEpochs.get(tabID) ?? 0}`;
    const fresh = (deadline) => now() <= deadline;
    const requireFresh = (deadline) => { if (!fresh(deadline)) throw new ZoomFailure('stale-request'); };
    const call = async (deadline, operation) => {
      requireFresh(deadline);
      let timer;
      try {
        return await Promise.race([
          Promise.resolve().then(() => { requireFresh(deadline); return operation(); }),
          new Promise((_, reject) => { timer = setTimeout(() => reject(new ZoomFailure('deadline-exceeded')), Math.max(0, deadline - now())); }),
        ]);
      } finally { clearTimeout(timer); }
    };
    const snapshot = async (deadline, expected) => {
      const startFocus = focusEpoch;
      const startConnection = connectionEpoch;
      const window = await call(deadline, () => chrome.windows.getLastFocused({ populate: true, windowTypes: ['normal'] }));
      if (!window?.focused || window.type !== 'normal' || !Number.isInteger(window.id)) throw new ZoomFailure('no-focused-normal-window');
      const tabs = window.tabs?.filter((tab) => tab.active) ?? [];
      if (tabs.length !== 1 || !Number.isInteger(tabs[0].id)) throw new ZoomFailure('no-unique-active-tab');
      const tabID = tabs[0].id;
      const windowID = window.id;
      const startEpoch = epoch(tabID);
      if (expected && (tabID !== expected.tabID || windowID !== expected.windowID || startEpoch !== expected.epoch)) throw new ZoomFailure('target-changed');
      const [tab, factor, settings, documents] = await Promise.all([
        call(deadline, () => chrome.tabs.get(tabID)),
        call(deadline, () => chrome.tabs.getZoom(tabID)),
        call(deadline, () => chrome.tabs.getZoomSettings(tabID)),
        // documentId detects a same-URL reload. The constant probe reads no page content. — GPT-6.1 Sol
        call(deadline, () => chrome.scripting.executeScript({ target: { tabId: tabID, frameIds: [0] }, func: () => 0 })),
      ]);
      requireFresh(deadline);
      if (startFocus !== focusEpoch || startConnection !== connectionEpoch || startEpoch !== epoch(tabID)) throw new ZoomFailure('target-changed');
      if (tab?.id !== tabID || tab.windowId !== windowID || !tab.active || tab.discarded || tab.pendingUrl ||
          tab.status !== 'complete' || typeof tab.url !== 'string' || !/^https?:\/\//i.test(tab.url)) throw new ZoomFailure('tab-unavailable');
      if (!Number.isFinite(factor) || factor <= 0) throw new ZoomFailure('invalid-factor');
      if (settings?.mode !== 'automatic') throw new ZoomFailure('unsupported-zoom-mode');
      if (!['per-tab', 'per-origin'].includes(settings.scope) || (settings.defaultZoomFactor !== undefined &&
          (!Number.isFinite(settings.defaultZoomFactor) || settings.defaultZoomFactor <= 0))) throw new ZoomFailure('unknown-zoom-settings');
      if (!Array.isArray(documents) || documents.length !== 1 || documents[0].frameId !== 0 ||
          typeof documents[0].documentId !== 'string' || documents[0].documentId.length < 1 || documents[0].documentId.length > 256) throw new ZoomFailure('document-unavailable');
      const value = { tabID, windowID, url: tab.url, documentID: documents[0].documentId,
        factor, settings: { mode: settings.mode, scope: settings.scope, defaultZoomFactor: settings.defaultZoomFactor }, epoch: startEpoch };
      if (expected && (value.documentID !== expected.documentID || value.url !== expected.url ||
          !sameSettings(value.settings, expected.settings) || !sameFactor(value.factor, expected.factor))) throw new ZoomFailure('observation-changed');
      return value;
    };

    const handle = async (request, connectionID) => {
      const reply = (state, reason, fields = {}) => ({ protocolVersion: 1, requestId: request?.requestId,
        action: request?.action, state, reason, attempted: false, confirmed: false, changed: false,
        stage: request?.action === 'set' ? 'prewrite' : 'inspect', capabilities: available() ? [CAPABILITY] : [], ...fields });
      if (!validRequest(request) || !UUID.test(connectionID ?? '')) return reply('rejected', 'invalid-request');
      const current = now();
      if (request.issuedAt > current + 1000 || current > request.issuedAt + MAX_AGE) return reply('rejected', 'stale-request');
      for (const [key, expires] of requests) if (expires < current) requests.delete(key);
      for (const [key, binding] of bindings) if (binding.deadline < current) bindings.delete(key);
      const requestKey = request.requestId.toLowerCase();
      if (requests.has(requestKey)) return reply('rejected', 'duplicate-request');
      if (requests.size >= MAX_REQUESTS) return reply('unavailable', 'request-capacity');
      requests.set(requestKey, request.issuedAt + MAX_AGE);
      if (!available()) return reply('unavailable', 'zoom-api-unavailable');
      instanceID ??= uuid();
      let deadline = request.issuedAt + MAX_AGE;
      let originDeadline = deadline;
      const enteredConnection = connectionEpoch;
      let attempted = false;
      let ownsSet = false;
      let before;
      const proof = JSON.stringify([request.chromePID, request.chromeLaunchedAt, request.inputCounters]);
      // A later streaming word can revise our own confirmed step. Give it a NEW one-use
      // token, preserving the original proof/document/expiry; never rebaseline user input. — GPT-6.1 Sol
      const continuation = (observation) => {
        const providerBinding = uuid();
        bindings.set(providerBinding.toLowerCase(), { ...observation, deadline: originDeadline, proof, connectionID });
        return { providerBinding, providerInstanceID: instanceID, bindingExpiresAt: originDeadline };
      };
      try {
        if (request.action === 'inspect') {
          before = await snapshot(deadline);
          const admission = await call(deadline, () => admit(request, connectionID, deadline));
          requireFresh(deadline);
          if (admission !== true) throw new ZoomFailure('native-context-changed');
          if (enteredConnection !== connectionEpoch || before.epoch !== epoch(before.tabID)) throw new ZoomFailure('target-changed');
          return reply('ok', 'inspected', { confirmed: true, ...continuation(before),
            windowID: before.windowID, tabID: before.tabID, factor: before.factor,
            ...before.settings, bindingExpiresAt: deadline });
        }
        if (hasSetInFlight || hasWriteUnsettled) throw new ZoomFailure('zoom-write-in-progress');
        hasSetInFlight = true;
        ownsSet = true;
        // Swift UUID.uuidString uppercases Chrome's lowercase UUID token. UUID
        // spelling must not change its identity or permit a second use. — GPT-6.1 Sol
        const bindingKey = request.providerBinding.toLowerCase();
        const binding = bindings.get(bindingKey);
        bindings.delete(bindingKey); // One use, even when admission later refuses. — GPT-6.1 Sol
        if (!binding || binding.connectionID !== connectionID || binding.proof !== proof ||
            !sameFactor(binding.factor, request.expectedFactor)) throw new ZoomFailure('binding-unavailable');
        deadline = Math.min(deadline, binding.deadline);
        originDeadline = binding.deadline;
        before = await snapshot(deadline, binding);
        const admission = await call(deadline, () => admit(request, connectionID, deadline));
        requireFresh(deadline);
        if (admission !== true) throw new ZoomFailure('native-context-changed');
        if (enteredConnection !== connectionEpoch || before.epoch !== epoch(before.tabID)) throw new ZoomFailure('target-changed');
        if (sameFactor(before.factor, request.factor)) return reply('ok', 'already-at-factor', {
          confirmed: true, factor: before.factor, ...before.settings, ...continuation(before), windowID: before.windowID, tabID: before.tabID });
        // No await between the last checks and the ONE write. Chrome has no atomic CAS API;
        // changed context or uncertain completion after invocation is never retried. — GPT-6.1 Sol
        activeWrite = { tabID: before.tabID, before: before.factor, after: request.factor, settings: before.settings, eventSeen: false };
        requireFresh(deadline);
        attempted = true;
        const write = chrome.tabs.setZoom(before.tabID, request.factor);
        hasWriteUnsettled = true;
        Promise.resolve(write).then(() => { hasWriteUnsettled = false; }, () => { hasWriteUnsettled = false; });
        await call(deadline, () => write);
        const after = await snapshot(deadline);
        const admittedAfter = await call(deadline, () => admit(request, connectionID, deadline));
        requireFresh(deadline);
        if (admittedAfter !== true || before.epoch !== epoch(before.tabID) ||
            after.tabID !== before.tabID || after.windowID !== before.windowID || after.documentID !== before.documentID ||
            after.url !== before.url || !sameSettings(after.settings, before.settings) || !sameFactor(after.factor, request.factor)) throw new ZoomFailure('readback-changed');
        return reply('ok', 'zoom-confirmed', { attempted: true, confirmed: true, changed: true, stage: 'readback',
          factor: after.factor, previousFactor: before.factor, requestedFactor: request.factor,
          ...after.settings, ...continuation(after), windowID: after.windowID, tabID: after.tabID });
      } catch (error) {
        return reply(attempted ? 'uncertain' : 'rejected', error instanceof ZoomFailure ? error.message : 'chrome-api-failed', {
          attempted, stage: attempted ? 'write' : request.action === 'set' ? 'prewrite' : 'inspect',
        });
      } finally {
        if (attempted) activeWrite = null;
        if (ownsSet) hasSetInFlight = false;
      }
    };
    return { handle, invalidateConnection: () => { connectionEpoch += 1; bindings.clear(); } };
  };

  const MAX_AGE = 2500;
  const MAX_REQUESTS = 64;
  const CAPABILITY = 'tabZoomV1';
  const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  class ZoomFailure extends Error {}
  const sameFactor = (a, b) => Number.isFinite(a) && Number.isFinite(b) && Math.abs(a - b) <= 1e-9;
  const sameSettings = (a, b) => a?.mode === b?.mode && a?.scope === b?.scope &&
    ((a?.defaultZoomFactor === undefined && b?.defaultZoomFactor === undefined) || sameFactor(a?.defaultZoomFactor, b?.defaultZoomFactor));
  const validRequest = (r) => {
    if (!r || typeof r !== 'object' || Array.isArray(r)) return false;
    const fields = ['protocolVersion', 'requestId', 'action', 'issuedAt', 'chromePID', 'chromeLaunchedAt', 'inputCounters'];
    if (r.action === 'set') fields.push('providerBinding', 'expectedFactor', 'factor');
    if (Object.keys(r).length !== fields.length || !fields.every((key) => Object.hasOwn(r, key))) return false;
    return r.protocolVersion === 1 && UUID.test(r.requestId) && ['inspect', 'set'].includes(r.action) &&
      Number.isSafeInteger(r.issuedAt) && Number.isInteger(r.chromePID) && r.chromePID > 0 && r.chromePID <= 2147483647 &&
      Number.isFinite(r.chromeLaunchedAt) && r.chromeLaunchedAt > 0 && Array.isArray(r.inputCounters) &&
      r.inputCounters.length === 4 && r.inputCounters.every((n) => Number.isInteger(n) && n >= 0 && n <= 4294967295) &&
      (r.action === 'inspect' || (UUID.test(r.providerBinding) && Number.isFinite(r.expectedFactor) && r.expectedFactor > 0 &&
        Number.isFinite(r.factor) && r.factor >= 0.25 && r.factor <= 5));
  };
  globalThis.ChromeTabZoom = Object.freeze({ createController, validRequest, capability: CAPABILITY });
})();
