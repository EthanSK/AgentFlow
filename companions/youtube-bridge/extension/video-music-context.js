/* global chrome */
// Gives each exact DOM video/source a persistent opaque identity for co-play history.
// Independent of consumed volume tokens; loaded before YouTube and generic receivers. — GPT-6.1 Sol
(() => {
  globalThis.AgentFlowVideoMusicContext = {
    create() {
      const documentToken = globalThis.crypto?.randomUUID?.();
      const players = new WeakMap();
      return {
        snapshot(video, href) {
          const source = video?.currentSrc || video?.src;
          if (!documentToken || !video || typeof source !== 'string' || !source) return null;
          const identity = `${href}\0${source}`;
          let value = players.get(video);
          if (value?.source !== identity) {
            const id = globalThis.crypto?.randomUUID?.();
            if (!id) return null;
            value = { source: identity, id };
            players.set(video, value);
          }
          return { musicDocumentToken: documentToken, musicContextId: value.id };
        },
      };
    },
  };
})();
