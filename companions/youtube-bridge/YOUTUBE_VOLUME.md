# YouTube volume

The page-world adapter calls the selected YouTube player's `setVolume`/`getVolume`; it does not write `video.volume` directly or dispatch arrow keys. The ordinary player controls own the slider and the next keyboard step. The exact media element, document, source, paused state and mute state are checked. A missing player API or uncertain result is a refusal/unconfirmed result, never a raw-DOM fallback or a replay.

Mouse Up/Down remains exactly five percentage points. Up retains its explicit unmute behavior; Down and H Chat volume preserve the existing mute state. Paused video volume does not start playback. The same-player numeric output is inside the video near its existing speed controls. `?` indicates an unconfirmed outcome; it is not a claimed level. One volume-change listener follows later manual slider, mute and keyboard changes; it updates only the displayed current observation, never fabricates a command acknowledgement. Reinjection removes the prior listener and badge.

## Existing Mouse notification adapter

Keep the existing `com.ethansk.agenticmouse.youtube.volumeIncreaseFivePercent` and `volumeDecreaseFivePercent` names, with a nil object. Empty/nil payloads retain legacy one-shot behavior. Correlated senders provide exactly:

```json
{"protocolVersion":1,"requestId":"00000000-0000-4000-8000-000000000001","issuedAt":1700000000000}
```

The caller's exact UUID spelling is echoed; internal duplicate keys are case-insensitive. Preserve the original issue time. A command must be younger than 2000 ms, including time spent queued. The name supplies the fixed direction; the sender cannot substitute a larger delta. No status probe is sent on these action notifications.

Observe `com.ethansk.agenticmouse.youtube.volumeResult`, nil object. Replies contain protocolVersion, requestId, issuedAt, volumeDeltaPercent, state, reason and capabilities. Final observed values may add volumePercent, muted and paused.

- `accepted` / `dispatched` with `youtubeVolumeReceiptsV1` confirms native admission only.
- `confirmed` additionally requires `youtubePlayerVolumeV1` from the actual synchronized player result.
- `rejected`, `unavailable` and `unconfirmed` must be presented truthfully. Missing, late or uncertain results never authorize replaying a relative step.

The H Chat namespace, recording/Reply ownership and existing playback/seek/zoom controls are separate. One Mouse volume queue preserves quick changes and reversals. Read-only discovery binds one exact document/player; no second player is tried after a write. A stale cached PiP claim is reclassified using live player state before selecting the current paused video.

## Verification

`bash scripts/test.sh` runs the full companion suite and native envelope fixtures. `node tests/test-youtube-player-volume-sync.mjs` models distinct player and DOM authority, endpoints, paused/mute behavior and uncertain setters. The actual packaged dependency test executes the packaged page adapter and worker. These isolated checks do not establish actual YouTube slider rendering, keyboard continuation, persistence, audible output or physical mouse acceptance; verify those on a disposable player after the real extension is loaded, preserving personal media.
