# Agent Flow Bridge

Optional macOS + Chrome helper for controlling YouTube and standard website video players. While Agent Flow records, it can pause a video and resume that same video when recording stops. Videos or playlists whose current title contains “music” keep playing during dictation; notification speech retains its normal pause/resume ownership.

## Website access

The extension requests access to **all HTTP/HTTPS websites**, including signed-in pages, to discover video players and embedded frames. Chrome's permission allows reading page contents; this implementation uses it to inspect and control video players. Install this optional component only if you want that access. It is not required for dictation, screenshots, the context skill, or Agent Flow itself.

Generic controls cover play/pause, seeking, volume and temporary 2× speed on standard HTML video players, including accessible embedded frames and open shadow roots. Navigation, player replacement and manual playback changes invalidate saved playback ownership. Closed shadow roots, inaccessible/protected players and websites that reject standard controls are not guaranteed. YouTube's own Shorts, Jump ahead and seek-history handling remain in the dedicated YouTube adapter.

## How It Works

The separate [H Chat tab zoom protocol](TAB_ZOOM.md) documents exact Chrome zoom inspection and a one-shot bound API change. It does not use video selection or playback commands.

- Hardware media-key routing is intentionally disabled. Do not re-enable the macOS media-key event tap for the Agent Flow flow.
- The menu bar app listens for Agent Flow recording lifecycle notifications and relays directional YouTube commands through the native bridge.
- The Chrome extension watches YouTube tabs and reports video play/pause state through a thin native bridge.
- The same extension records each Chrome window's tab-activation order for Agentic Mouse tab-history navigation.
- Agentic Mouse can also ask the extension to open one fixed website immediately beside Chrome's active tab.

## Agent Flow dictation auto-pause

The menu bar app also pauses a playing YouTube tab while you dictate with Agent Flow and resumes it when you finish:

The extension popup's **Pause YouTube for VoiceInk** switch controls automatic recording pause/resume and is saved locally by Chrome. Turning it off does not disable other controls and never changes current playback. Turning it on during a recording waits for the next recording session.

- Compatible Agent Flow versions (bundle `com.ethansk.VoiceInkPlusPlus`) broadcasts `com.ethansk.voiceink.recordingStarted`, `com.ethansk.voiceink.recordingStopped`, or the triple-click-specific `com.ethansk.voiceink.recordingStoppedPreservingPlayback` over macOS `DistributedNotificationCenter` from its recorder lifecycle.
- On `recordingStarted`, the menu bar app sends an untargeted directional `pause-youtube`; the extension prefers PiP, then the active YouTube tab in Chrome's last-focused window, then audible/active/playback-recency fallbacks, and remembers the tab it actually paused.
- On `recordingStopped`, the extension sends `resume-youtube` **only** to the tab it paused — so it never starts a video that wasn't already playing. An immediate new start supersedes that resume and keeps ownership of the same tab.
- If you manually press Play or Pause after recording starts, that user action relinquishes the saved playback target for the whole recording session. Later stop/cancel edges still balance bridge state but never play or pause YouTube; page autoplay, seeking, volume, speed, timeouts, and bridge reloads do not count as manual takeover.
- On `recordingStoppedPreservingPlayback`, it balances/clears the same dictation ownership without sending any play or pause command. Current Agent Flow source emits this event for the recording-time double-press clipboard finish; installing the companion alone does not add a recording gesture to an older app.
- If the extension's four-minute stale-session watchdog fires, it clears only its saved dictation ownership. Timeout, extension startup, helper restart, and content-script reinjection never call `play()`; an explicit matching `recordingStopped` event is required to resume a video paused for dictation.
- This is complementary to Agent Flow's own media pause (Spotify / Apple Music / MediaRemote): those apps stay on the VoiceInk side; YouTube tabs in Chrome — which MediaRemote can't reliably pause — are covered here.

The notification-name strings are the cross-app contract and live in both `shared/AgentFlowBridgeShared.swift` (`VoiceInkRecordingNotification`) and the Agent Flow repo's `RecordingActivityNotifier.swift`; keep them in sync.

## Hello Chat video commands

With the bridge and its Chrome extension connected, use **Pause video** or **Play video** in Hello Chat. The command targets one browser player and leaves Spotify, other apps and Codex Voice alone. Repeating it keeps that player's requested state. An accepted command during dictation takes priority over the recording's automatic resume. If Chrome blocks Play on a new site, start the video once using its own player.

After confirmed **Play video**, the extension also selects that same existing tab and shows its Chrome window, restoring a minimized window when needed. It never opens another tab or enters fullscreen. This attention step runs outside the recording queue and stops when the request expires, a newer Play/Pause or recording supersedes it, or the target changes. Pause, automatic recording resume and volume commands do not bring Chrome forward. Status advertises `explicitPlayShowsTargetV1` only when the active worker supports it; a playback result alone does not prove the window was shown.

H Chat also supports **YouTube volume** followed by an integer percentage from 0 to 100 when the status reply advertises `youtubeAbsoluteVolume`. The protocol stays version 1: `setVolume` carries `volumePercent`, the original UUID and issue time, with the same 2.5-second expiry and one-request deduplication. The result includes `volumePercent`, `playing`, `paused`, `muted` and `confirmed`; already at the target is confirmed with `changed: false`. Read-only player checks choose the playing YouTube video, prioritising its picture-in-picture view, or the retained paused target when nothing is playing. Ambiguous players are refused. The one volume write is bound to the exact Chrome document and a one-use player reference; a reload, replacement or missing receiver is refused without injection or another target. Only the chosen YouTube player’s volume changes. Its playback and mute state, recording ownership, Mac output and Spotify are preserved. Unknown delivery never tries another target. The native host/menu app must be updated and the exact **Agent Flow Bridge** reloaded in Chrome before this capability is live. Replacing files alone does not activate it.

For relative changes, say **Video volume plus ten** or **YouTube volume down ten**: 40% plus ten becomes 50%, with the result clamped to 0–100. H Chat requires the extension's `youtubeRelativeVolume` and the complete native route's `relayYouTubeRelativeVolume` alongside absolute-volume support. Each native hop advertises its own compatible forwarding; older combinations refuse the relative command. The selected page must also confirm its updated relative receiver. An older or missing page receiver changes nothing; update that page through normal navigation or reload when convenient. The bridge never silently reloads it or retries the write. Results include the same player's previous and final percentage so H Chat can check the requested change.

Volume uses one exact player-level write and readback, preserving playing, paused and muted state. It does not press Up/Down, focus the player, scroll, type or change Mac/Spotify volume. YouTube's focused-player arrows use 5% steps, so they cannot express every supported numeric amount; literal key behaviour is not claimed or tested by the inert focus fixture.

## Previous music state on Play video

With a compatible H Chat and Agent Flow installed, H Chat’s default-on music preference uses `videoMusicResumeContextV1` to preserve the music choice for the exact video. If Spotify was paused while watching that video, a later explicit Play can pause the same current Spotify source. If it was playing alongside the video, Play leaves music alone; it never restarts an old track. The bridge remembers this choice in memory, tied to the actual browser document/player and Spotify process/track identity. Music changes while the video is paused do not rewrite its prior choice.

H Chat remains the only Spotify reader and writer. It uses its existing provider-change notifications, without a new polling loop or a second permission request from the bridge. Agent Flow contributes only its own recording suppression/restore evidence, so its older automatic restoration cannot later undo an accepted same-source video choice. Unknown, replaced, missed or expired evidence leaves music unchanged. The original Play request’s 2.5-second deadline also bounds any music action. Standard video playback and tab reveal still work without this optional capability.

The portable originals are [the wire and policy](protocol/video-music-resume-v1.json), [Spotify identity and golden vectors](protocol/spotify-identity-v1.json), and [recording ownership](protocol/recording-spotify-suppression-v1.json). Run `python3 ../../scripts/generate-video-music-protocol.py --check` from this directory to verify their derived native/extension constants. A newly updated worker cannot reconstruct a video’s earlier preference until it has actually observed that video and music together; an older open page receiver may require ordinary navigation or reload. Same-state actions that produce no observable provider event cannot be distinguished from no action.

## Agentic Mouse YouTube scrub

Agentic Mouse can scrub the watched YouTube video without focusing Chrome by posting the no-payload
DistributedNotificationCenter names `com.ethansk.agenticmouse.youtube.seekBackwardFiveSeconds` and
`com.ethansk.agenticmouse.youtube.seekForwardFiveSeconds`. The menu-bar bridge relays the strict
`seek-youtube` / `seekSeconds: -5|5` native message; the extension
uses its existing PiP → last-focused active → audible → active → playback-recency target ordering and
sets the selected video’s `currentTime` backward or forward five seconds, clamped to zero and finite
duration. Each ratchet is a one-shot
command: if the bridge is down it is dropped, never replayed later.

## Agentic Mouse YouTube volume

Agentic Mouse can change the intended YouTube player's volume while playing or paused, without focusing Chrome. Each Up/Down step remains exactly five percentage points, clamped to 0–100. Up retains its unmute behavior; Down preserves mute. Neither direction starts playback or changes Mac/Spotify volume.

The adapter uses YouTube's own player setter/readback so its controls and next arrow-key step share one level. Ordered, expiring requests retain quick changes and reversals; a stale PiP cache does not override the current paused player. Numeric feedback stays inside the video and follows manual volume changes too, using one event listener and no polling.

The existing two notifications retain nil-payload compatibility. Optional correlated requests distinguish native admission from a confirmed player effect; missing or uncertain replies never authorize another relative write. See [YouTube volume and Mouse receipts](YOUTUBE_VOLUME.md) for the exact contract, guards and verification limits.

## Agentic Mouse hold or lock at 2× speed

Chrome mode can hold the extension-selected, currently playing YouTube video at 2× without focusing
Chrome. Agentic Mouse posts opaque-token begin/renew/end notifications. The extension reuses the same
PiP → last-focused active → audible → active → playback-recency target ordering, saves that exact
video's prior playback rate, and restores it on ordinary physical release. A same-mouse double-click
keeps that same token-bound lease renewing at 2× after release; the next same-mouse double-click
explicitly sets the bound video to 1×. A 2.5-second content-script lease still restores the saved
prior rate after a lost release, mode exit, lock, helper disconnect, extension reload, or app teardown.
It never changes play/pause state, and only the deliberate sticky unlock is allowed to request 1×.

## Agentic Mouse Chrome tab history

Chrome mode can move backward and forward through the tabs actually activated in Chrome's last-focused
normal window. The extension records a bounded 100-entry activation timeline per window, persists it
across Manifest V3 service-worker restarts, and treats a manual tab selection after Back as a new branch
that discards the old forward history. Closed or moved tabs are removed or skipped. Navigation activates
only a tab in that same Chrome window; it never focuses Chrome or jumps to another Chrome window.

Agentic Mouse posts one of the fixed no-payload notifications
`com.ethansk.agenticmouse.chrome.tabHistoryBack` or
`com.ethansk.agenticmouse.chrome.tabHistoryForward`. The helper and native host relay only exact
`back` / `forward` values to the extension.

## Agentic Mouse Chrome websites

Chrome mode's website submenu sends one allow-listed identifier for YouTube, X, Facebook, Ethan's GitHub,
LinkedIn, Gemini, or Grok. The extension is the single source of truth for those seven URLs and rejects
arbitrary values. It finds the active tab in Chrome's last-focused normal window and creates the selected
site as the active tab immediately to its right without focusing another Chrome window.

## Requirements and standalone source

This directory includes the Chrome extension, Swift native messaging host, menu bar app,
icon, build/install/uninstall scripts, and regression tests. It needs no private repository,
submodule, package registry, or credentials. It can also be copied out of Agent Flow and built
on its own. Agent Flow and Agentic Mouse are separate apps that send the documented notifications.

- macOS 13 or later, Google Chrome, and Apple Command Line Tools (`xcode-select --install`).
- Python 3 for the installer; Node.js 22 or later for tests.
- Normal builds use the included icons and ad-hoc signing.
- To regenerate the Bay Day artwork, run `./scripts/generate-icon.sh /path/to/@resvg/resvg-js` on macOS with the pinned 2.6.2 renderer. The editable Bridge artwork lives in `artwork/` and the generator exports only the Bridge app and menu-bar assets.
- The main Agent Flow app has its own Xcode and macOS requirements in [BUILDING.md](../../BUILDING.md).

See [AGENT_SETUP.md](AGENT_SETUP.md) for the agent setup prompt and verification checklist.

## Install

Download the [signed Agent Flow Bridge ZIP](https://github.com/EthanSK/AgentFlow/releases/tag/bridge-v0.3.0-build.17) for macOS 13 or later. The same app supports Apple silicon and Intel. Extract it and move `Agent Flow Bridge.app` into Applications. If you already use Bridge, finish any recording or video action, quit Bridge and replace the app in its existing Applications folder.

Open the app, choose **Open Agent Flow Bridge** from its menu bar item and follow [Chrome Video Setup](setup/README.md). Setup reuses a working unpacked extension folder or copies the included Chrome files to a stable folder for a fresh setup. When moving from an older Bridge that used an external native host, use **Reload** on Agent Flow Bridge in Chrome once after the new app is running and video controls are idle. Verify that **Check Again** reports a connected Chrome bridge.

The menu’s **Check for Updates…** checks Bridge’s own update feed. Future Bridge app updates include the native host.

## Build and test without installation

```sh
./scripts/test.sh
./scripts/build.sh
```

Building writes only to this directory's `dist/`; it does not launch anything or change Chrome.
The shared native `HelloChatVideoNotification.Action` enum owns the supported video actions. The native host validates that complete typed contract instead of maintaining a second action list. `test-native-video-command-boundary.mjs` compiles the actual menu request handler and host framing, then feeds their output to the production worker in an inert fixture. It covers every action, stale and malformed arguments, unavailable Chrome, and correlated failure replies without posting live notifications or touching media. A recognizable request that cannot safely run receives a rejection; an invalid request identity or another host's request cannot claim an acknowledgement. Reconnecting never replays a command.

To use a signing certificate you own, set `YOUTUBE_SPOTIFY_MEDIA_KEY_CODESIGN_IDENTITY`.
The installer updates this helper's existing installation and restarts it, so finish any active
dictation first. Keep this folder in its chosen location after installing: Chrome's native host
registration and unpacked extension refer to its `dist/` paths. If you move it, reinstall and
load the extension from its new location.

## Install from source for development

Starting with Bridge 0.2.22, click the name and version at the top of the Bridge menu, or choose **Open Agent Flow Bridge**. Its window shows the Mac helper and Chrome connection separately. Both setup actions use the same wizard as the Agent Flow Dashboard.

Use the source installer to work on the repository’s local build and external native host. Follow [Install](#install) for the distributed app and its updater.

From the Agent Flow repository root:

```sh
cd companions/youtube-bridge
./scripts/install.sh
```

Then:

1. Open `chrome://extensions`.
2. Enable Developer mode.
3. Click Load unpacked.
4. Pick the `dist/extension` folder inside this companion directory. Chrome lists it as **Agent Flow Bridge**.
5. Accept the website-access permission, then reload only the video tabs you want to control.

To regenerate the Chrome icons from the approved Bridge app artwork, run `./scripts/generate-icon.sh /path/to/@resvg/resvg-js --extension-only` with resvg 2.6.2, then package the extension.

> After changing extension JS and rebuilding (`./scripts/build.sh` refreshes `dist/extension`), go to `chrome://extensions`, click **Reload** on this extension, then reload any open YouTube tabs so the new content script is injected. A content-script-only update can also load through the existing command-time reinjection path; verify a changed result in the live page before treating that path as installed.

YouTube playback controls support both normal watch pages and Shorts. On Shorts,
the content script selects the active Shorts player instead of a retained hidden
watch player. Rewind, five-second wheel scrubbing, five-point volume changes,
temporary 2× speed, and sticky-speed reset use the same selected video. A speed
hold ends when its clip changes, including when Shorts reuses the video element;
Picture-in-Picture retains priority. Returning to a watch page selects its player.

The install script also copies the menu bar app to `~/Applications/Agent Flow Bridge.app`, launches it, and registers a LaunchAgent so it starts at login.

The extension ID should be:

```text
kjcofljkanbdomkahdicnibojcoagmjl
```

## macOS Permissions

The Agent Flow YouTube auto-pause path does not require macOS Accessibility, Input Monitoring, or Spotify Automation permissions.

If macOS asks for Accessibility for this helper, that is a bug or an old installed build. Rebuild/install from this repo and reload the unpacked Chrome extension.

## Debug

Check Spotify state:

```sh
./dist/native-host/AgentFlowBridgeHost --spotify-state
```

Check that the installed helper will not request Accessibility:

```sh
~/Applications/YouTube\ Spotify\ Media\ Key.app/Contents/MacOS/youtube-spotify-media-key-app --request-accessibility
```

Rebuild after changes:

```sh
./scripts/build.sh
```

Uninstall the Chrome native messaging manifest:

```sh
./scripts/uninstall.sh
```

## Source and license

Packaged by Ethan SK from the existing bridge implementation, with the author's approval. The source is distributed under the repository’s GPL-3.0 license (also included in this directory). No browser profile, private settings, credentials, private Git history or installed binaries are included.

`SOURCE_SNAPSHOT.json` records the exact imported component hashes and the source checkout's base commit. That checkout contained uncommitted changes, so the file hashes—not the base commit alone—identify this snapshot. The public portable build/install wrappers and documentation are maintained here; the imported runtime source is regenerated with `python3 scripts/vendor-youtube-bridge.py --source-dir /path/to/approved/source` from the Agent Flow root. Verify it without that private source using `python3 scripts/vendor-youtube-bridge.py --check`.


### H Chat Reply video ownership

A compatible H Chat can keep a browser video paused after Reply is accepted, using the existing serialized automatic-pause cohort. Status advertises `replyVideoPauseLeaseV1` (protocol 1). The existing `com.ethansk.hellochat.video.request` / `.reply` notifications carry `replyHoldAcquire`, `replyHoldRenew`, or `replyHoldRelease`, with distinct UUID `requestId`, stable per-Reply UUID `replyLeaseId`, and integer epoch-ms `issuedAt`. Commands retain the 2500 ms age limit. There is no reconnect replay.

Successful acquire/renew receipts require `leaseConfirmed=true` and `leaseActive=true`; the absolute `leaseExpiresAt` is 15 seconds after the accepted acquire/renew. Renew from the caller's existing confirmed composition heartbeat, comfortably inside that bound. Cleanup requires the matching request/owner/action with `leaseConfirmed=true`, `leaseReleased=true`, `leaseActive=false`. `paused`, `resumed`, and `confirmed` report playback separately: cleanup may be confirmed while another recorder still holds the video paused. A posted request or missing receipt is never proof. Native unavailability before acquisition can leave ordinary replies unaffected; an uncertain attempted acquire still needs owner-specific cleanup before sending the reply.

Duplicate owners do not pause twice; End before Acquire writes a five-minute terminal ID. Anonymous recording/TTS Stop cannot consume a Reply's share. Earlier manual pauses are not adopted by Reply alone, and later manual playback takes precedence. The existing watchdog expires abandoned Reply shares without calling play or releasing another owner. At most 32 active owners and 512 recent terminal IDs are retained. Chrome can delay alarms while sleeping; elapsed time alone is not a confirmed cleanup receipt. The caller retains its original spoken-reminder/FIFO cleanup and initial Say Reply timing.

The inert `test-hellochat-reply-video-hold.mjs` and `HelloChatReplyVideoHoldContractTests.swift` exercise the actual production worker/native envelopes. Source preparation, native installation, extension Reload, and real playback acceptance are separate boundaries.


A composing-hold renewal confirms only its named ownership. It carries no fresh `paused` observation. If the existing manual-playback observer has relinquished control, renewal reports `reason=playback-control-relinquished`; callers must retire a historical pause indicator. Even before that indication, an acquisition receipt describes the time of that receipt, not continuous present playback. A finite expiry limits stale evidence but does not prove the video stayed paused. No extra player-state poll is introduced.

## Agentic Mouse YouTube Play/Pause

In Default mode, hold Corsair 6 or Razer 4 and click that same mouse's wheel to toggle the selected YouTube video between play and pause. A plain side-button click still rewinds five seconds, and a plain wheel click keeps its normal macOS media action. The bridge receives the gesture already classified by Agentic Mouse; it does not add a double-click timer or seek before toggling.

This requires both the native Bridge and extension receiver from the fixed release. Reloading an extension cannot restore a missing native handler. Fresh status replies advertise `agenticMouseYouTubeToggleV1` for the worker and `relayAgenticMouseYouTubeToggleV1` for the native relay. A requested command is not confirmed playback; inspect the matching toggle result or perform the physical mouse check.
