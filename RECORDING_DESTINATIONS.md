# Recording controls and paste destinations

## Stop and typing-box submit

After ordinary Primary Stop or typing-box submit seals the live selection,
Agent Flow publishes a one-way `com.ethansk.agentflow.primaryFinishing.v1`
activity signal with the process ID, monotonic time and aggregate input counters.
Model Bar alone may use it to check the focused Conversation. No input, app,
selection text or mode travels with it. No reply is expected. The existing
selection delay during recording, system paste and single send remain independent.
Cancel, clipboard-only, paused, Next and queued Codex finishes do not signal.

## Current timing — the original send, with two short Codex follow-ups

On 2026-12-07 Ethan superseded the repeated-Enter experiment and requested the
exact paste-and-Enter behavior from a few days earlier. Build 601 restores
`CursorPaster.swift` and `TranscriptionDelivery.swift` byte-for-byte to the
December 3 baseline `0dc6826c`: current-input paste, the existing 500 ms allowance,
and one configured key. Primary does not find or focus a recipient input, read
its draft, classify its app, or retry Enter. Separate Mode resolution, context
capture, the opt-in Codex queue and saved Next routes retain their existing roles.
The reported blue pane outline does not establish which component moved focus.

On 2026-11-28 Ethan requested Enter another 100 ms later after occasional missed
submissions. The normal Primary allowance is now 500 ms. Paste-only still skips
the wait; cancellation, FIFO tail suppression and the single generic key remain.
This timing adjustment does not establish the cause of every missed submission.

Ethan removed the experimental early 50 ms Send and conditional retry on
2026-11-09 after reporting worse submission. Normal Primary delivery again posts
one system-focused paste, waits the previous 400 ms only when auto-send is enabled,
and posts the configured generic key once. It performs no recipient read-back,
archive-marker proof, early attempt or retry. Paste-only Modes have no Send wait.
FIFO tail suppression, cancellation and HUD-keyboard ownership still gate that
one key at its existing final boundary. Exact Next routes are unchanged.

## Current UI override — secondary app icon removed

Ethan requested removal on 2026-10-31 because the secondary icon was mostly an unused
warning. Mini and notch recorders now show only the current-focus app icon, and
compact pending cards omit the saved-destination icon too. The old two-slot,
locked-outline and Next-icon-pulse descriptions below are historical UI contracts.
This presentation change does not alter capture, paste, Next eligibility, auto-send
or real delivery-error reporting. The remaining icon never represents a saved target.

## Media keys

From build 699, macOS handles Next Track while Agent Flow is idle, recording, paused,
transcribing or fading out. The recorder never subscribes to system media keys.
This includes hardware buttons and commands from Hey Mac and Agentic Mouse. No app
exception or Logitech mapping is required.

A normal stop uses the field focused when the text arrives. The former Next Track
shortcut for choosing a different field after stopping has been removed. The original
recording-start capture was already disabled. Its old preference cannot re-enable either
gesture. The saved-input types below remain for compatibility and regression tests.

On the source-tagged mouse transport, only fully idle Start moves to physical button-down.
Its matching release does nothing. Every non-idle action still enters the existing Primary
gesture classifier on release; a down while recording or paused does not stop, finalize, or
change a destination. Source-specific press cycles, stable recording-start identity, and native
session generations reject duplicate/orphan releases and events from a closed receiver lifetime.
This transport adds no destination route and does not alter the independent keyboard shortcut.

## Real-time transcription stays in the recorder

After the normal both-Command/both-Option keyboard finish, a standalone Shift
tap may choose Won't paste for that exact stopped result while transcription is
still pending and completion policy has not frozen. Capture the stopped session
ID before asynchronous finalization, accept either Shift key only on release,
and reject capital-letter/modifier-chord use, newer active captures, stale results
and alternate/reset boundaries. This reuses the existing formatted clipboard and
History route; it adds no destination and never undoes a completed delivery.

When a provider such as Soniox streams partial words during recording, VoiceInk++ displays those
partials only in the black recorder bar. It never writes, migrates, or removes provisional text in
another app while Ethan is speaking. On stop, the provider finalizes the transcript and the existing
session performs one final paste and its configured auto-send. This keeps
real-time latency without creating a second mutable draft inside the destination app.

If recording B begins while normal Primary recording A is still finalizing, A may finish its
provider/formatting work and paste immediately into the system-focused input while B is recording.
A must not press Return: the live capture reservation is continuation intent, so B remains the only
eligible cohort member that may later auto-send. FIFO still governs all paste order. Exact Next
destinations, commands, responses, assistant work, raw/skip output, and every non-cohort side effect
remain mutually exclusive with active capture and wait until B stops or cancels.

A start request reserves the newer capture immediately. If A already owns a short Primary paste
lease, B's microphone handshake waits for that paste to finish, but its reservation is visible at
A's final Return boundary and suppresses Return. If B owns the microphone first, A's Primary paste
may cross that capture boundary while retaining the same suppression. Clipboard-only completion
and session-local cancellation do not wait for an unrelated active recording.

## Rapid Primary recordings paste as one FIFO cohort

When several consecutive normal **Primary** recordings overlap, VoiceInk++ keeps every transcript
and pastes them in recording order, but gives the configured auto-send key only to the newest queued
Primary paste. For A/B, A pastes without Return and B pastes then sends once. For A/B/C, A and B paste
without Return and C performs the one configured Enter, Shift-Enter, or Command-Enter. A single
recording is unchanged, and a tail whose Mode disables auto-send remains paste-only.

This is intentionally narrower than every item retained by the transcription scheduler. An exact
Next-button route, second-chance retarget, clipboard-only/recovery exit, cancellation, raw/skip
delivery, assistant follow-up, response, or custom command breaks the Primary cohort. Those actions
may target another input or may not paste at all, so they must never suppress an unrelated Return.
The decision is made inside the final delivery lease from the complete immutable job registry, not
from the scheduler's single tail task.

If a newer Primary job fails only after an earlier transcript has already pasted without Return,
VoiceInk++ leaves that earlier text safely unsent. It never posts a delayed compensating Return:
Primary deliberately owns no exact input, so the input may no longer be the one that received the
text. This is the fail-safe outcome; the text remains available for manual submission, and a quiet
warning explains that the predicted queue tail did not complete a normal Primary paste.

## Pause without finalizing

Pause also works when typing with the microphone off. While paused, a double click,
drag or keyboard selection in any application stays in that application. Agent Flow
doesn't add it to the prompt or take the keyboard back. You can still click into
the recorder to type. Resume accepts fresh selections and restores the microphone
to its state just before Pause. Previous audio, typed text and earlier highlights
stay in the same session.

While a recording is active, press the **Primary button** three times as one continuous gesture to
pause microphone capture. The first-to-second interval uses the shorter of the macOS double-click
interval and 0.45 seconds; after click two cancels the pending normal stop, click three uses the full
macOS multi-click interval. Its arrival cancels the pending clipboard-only finish and pauses instead.
VoiceInk++ stops AUHAL itself while leaving the same WAV and realtime provider session open, so no
paused audio is written or streamed. Media playback and the paired YouTube helper are left
untouched; Ethan controls playback himself while paused. Press Primary once to resume
that same session after the short second-press decision window without changing playback. Press it
twice inside that window to show the same recoverable clipboard-only “Won’t paste” choice used by
a recording-time double-click. If no third press arrives through the full macOS multi-click
interval, finish to the clipboard; a timely third press clears that choice and resumes the same
capture. VoiceInk++ may unmute system output while
capture is paused and restore its optional output mute when capture resumes, but only recording
start and final stop/cancel send the normal media/YouTube-helper pause and resume lifecycle.

Click three also keeps one full macOS multi-click continuation open. A fourth press in that same
continuous recording-time gesture finalizes the paused session through ordinary Primary
`primaryCurrentInput` delivery, restores playback owned by that recording, and forces only that
session's auto-send key to `.none`. Normal formatting/enhancement and paste remain intact; the
override does not become a new destination, exact-input route, raw/skip mode, or global setting. A
fifth press inside the already consumed gesture is ignored. Once the continuation expires, the
triple remains Pause and a later press starts the normal paused-state single/double/triple classifier.

A single Primary press while recording retains normal base-VoiceInk stop behavior after the short
double-click decision window expires. The delay is necessary because the first press
cannot be known to be single until the second-press window closes. Pause/resume never finalizes,
pastes, changes Mode, or changes the tentative recording-start destination. The live-text HUD stays
visible with its last partial frozen, and a pause symbol replaces the moving waveform on every
mirrored recorder panel.

The Corsair F19 release and Razer F21/F22 releases currently enter this same Primary path through
Karabiner. Releasing both Razer DPI buttons together may emit two complete identical chords, so
VoiceInk++ filters only a second chord less than 90 ms after the last accepted one. The filter runs
before `.starting` can reinterpret that duplicate as cancellation and before a recording-time
duplicate can reinterpret it as the double-click finish. It never extends its own window or alters the
0.45-second double-click or full-system-interval triple/quadruple classifiers. A 500 ms Primary cooldown
is deliberately not used because it would make the accepted pause and clipboard gestures
impossible.

A second consecutive Primary press inside the first decision window selects **finish to clipboard**.
VoiceInk++ waits through the remaining third-press interval before committing it, because a third
press means Pause. The accepted second press immediately replaces the waveform/status with a red
**Won’t paste** indicator on every mirrored recorder panel. If click three arrives, VoiceInk++ clears
that state before showing Pause. If no third press arrives, the red state remains visible while it
stops and transcribes the same session, immediately saves the original WAV plus the last realtime HUD
transcript/translation as a local `recoverableDraft`, and leaves the final processed result on the clipboard. It does
not paste, Return, cancel/discard, run the Mode's command/response, or resolve a saved input. It also
restores only media/YouTube playback that VoiceInk++ paused when this recording began. The red recorder
state is the only expected-route feedback; clipboard-only completion does not open a separate
notification banner or play the error sound. Genuine transcription/provider failures remain visible.

An explicit cancel remains different from the double-click clipboard finish. Cancel during active microphone capture
leaves the active UI without delivery but saves the finalized WAV and any realtime HUD text in
History. Cancel while transcription/finalization is already in flight forbids paste and auto-send,
but preserves a completed provider result—or the last realtime HUD partial if that is all that
exists—in both clipboard and history as `canceledWithResult`. If neither exists, VoiceInk++ saves
the ordinary empty canceled record and does not overwrite the clipboard. These recovery records are
excluded from automatic audio/transcription cleanup; permanent deletion requires the separate
confirmed History action.

After a normal stop, Primary double-click also selects **Won’t paste** while that result is still
transcribing and no newer recording owns the microphone. Click one identifies the newest pending
result; click two cancels the prospective new recording and changes only that result to clipboard-only.
A single click still starts a new dictation after that pending-result decision window. Fully idle
starts have no such wait. If the identified result has
already finished transcription, do not select an older card or claim that an issued paste can be undone.
The policy freezes before post-processing/Mode effects. Provider errors remain quiet for this deliberate
no-paste route, and no extra playback command is sent because the earlier stop already restored owned media.

If clicks three and four continue inside the full macOS multi-click interval, keep the whole sequence
bound to the click-one session and never start another recording. Click three is an intermediate no-op;
click four atomically restores normal completion and suppresses only that session's configured
auto-send. The pipeline waits for this bounded decision before freezing completion policy, so a provider
result cannot commit the intermediate clipboard-only choice while a valid fourth press is still
possible. With no eligible pending transcription, one idle click starts immediately after reservation;
do not invent an idle quadruple action or restore the superseded startup debounce.

The normal single-stop decision still uses the shorter of the macOS double-click interval and 0.45
seconds, so ordinary dictation stays responsive. After click two has already canceled that pending
stop, its clipboard finish waits for click three through the full macOS multi-click interval (verified
as 0.8 seconds on 2026-08-02). Click three pauses and opens the same full interval for click four;
click four finishes with normal paste and no auto-send. A later click cannot inherit the finished
double, triple, or quadruple sequence.

## Terminology

The **primary button** is Ethan's normal/thumb/toggle recording button: while fully idle, one press starts immediately after reservation, without a startup debounce. Only a real pending transcription retains a short decision window so double-click can select Won't paste for that existing result. Once recording begins, pressing that same button again performs the existing normal stop.

Read [VoiceInk++ terminology](TERMINOLOGY.md) for the complete alias map, timing table, and history of the deliberately reverted Next-toggle experiment.
Before changing capture, paste, focus, Return, semantic Send, or verification, also read
[the failed-approaches ledger](FAILED_APPROACHES.md); successful API return codes and passing mocked
tests repeatedly failed on the real destination apps.

## Controls

| Stop action | Paste destination |
| --- | --- |
| Primary/thumb/toggle button once while recording | After the double-click interval, normal stop: base VoiceInk pastes into whichever system keyboard input is focused at delivery and uses that current Mode; it never invokes a saved input |
| Primary/thumb/toggle button twice while recording | After the third-press interval expires, finish the same session to the clipboard only, with no paste/Return, then resume only playback VoiceInk++ paused for that recording |
| Primary/thumb/toggle button three times in one genuine gesture | Pause capture without changing media playback, finalizing, or choosing a delivery route |
| Primary/thumb/toggle button once while paused | Resume capture after the short second-press decision window without changing media playback |
| Primary/thumb/toggle button twice while paused | Show “Won’t paste”; if no third press arrives through the full continuation, finish to clipboard/history only with no paste/Return |
| Primary/thumb/toggle button three times while paused | Clear “Won’t paste” and resume the same capture without finalizing or pasting |
| Next Track at any time | No change to recording, destination or submission |

The recorder shows the app with keyboard focus. A normal stop pulses that icon.
It does not promise that the same app will have focus at delivery.

“Recording start” means the moment the recording command begins, before asynchronous microphone
setup can allow another app or field to replace the intended input. It does not mean the later
transcription phase that starts after recording stops.

## Examples

### Let the current input decide, like base VoiceInk

1. Focus an input in Codex and start recording with the normal recording shortcut.
2. Move to a VS Code editor while speaking.
3. Stop with the normal recording shortcut.
4. You may keep VS Code focused or move again while transcription runs.
5. VoiceInk++ pastes into whichever keyboard input is focused when delivery posts Command-V, then
   uses that input app's current Mode for generic auto-send. No Codex, VS Code, Telegram, or other
   app-specific exact resolver runs.

### If the paste fails

Primary has no stop-time capture or exact-input verification to fail. If ordinary system-focused
paste cannot be posted, VoiceInk++ preserves the transcript on the clipboard and reports that generic
paste failure. It must never fall back to the recording-start input.

## Mouse setup

Keep the ordinary mouse button assigned to the existing VoiceInk++ recording shortcut. A normal
single fully idle press begins recording immediately after reservation, with no start-debounce
window. A still-transcribing result keeps its short new-recording versus Won't paste decision. A normal single stop
still resolves after the separate at-most-0.45-second multi-click decision window; a recording-time
double press finishes to clipboard if no third press arrives, and a triple press pauses. While
paused, one press resumes after the short decision window, two finish to the clipboard if no third
arrives through the full continuation, and a timely third resumes the same capture. None chooses an
exact delivery destination.

## Codex and Claude Code destinations

In Claude Desktop's Code tab, highlighting a reply can move the caret out of
Prompt. When Agent Flow captures a fresh mouse highlight during a session, it
can focus the unique Prompt in that same foreground session. This happens
before the typing HUD takes the keyboard back. A new gesture or recording stop
cancels pending focus work. The ordinary stop still pastes into the input that
owns system focus at delivery.

Codex desktop owns its composer directly, so VoiceInk++ can restore that exact input and use a
bounded Send action only when the current Codex surface proves one. It must fail closed when it
cannot distinguish Send from Stop or verify submission. Codex CLI and Claude Code do not own
separate macOS windows: their terminal or editor host owns the editable input. VoiceInk++ therefore
saves the exact Terminal, iTerm, Ghostty, VS Code, Cursor, or other host input and uses that host
app's configured `autoSendKey` only through a proven host-specific route.

The current-focus icon shows the host application for CLI agents. Configure a Mode for the host
app and enable Return only where automatic submission is safe.

### Compatibility notes for older exact destinations

The saved-input guidance below documents the older routes. These checks still protect
exact delivery in tests. They do not describe actions available on the media keys.

## Accessibility and safe failure behavior

Exact-input routing uses the macOS Accessibility API, which VoiceInk++ already needs for pasting.
The focused Accessibility element is stored on the individual recording session, so overlapping
background transcriptions cannot exchange destinations. The selected app's auto-send key is stored
on that same per-session target; it is not re-read from whichever app happens to be current when the
transcription service returns.

Editable Accessibility roles such as text areas, text fields, search fields, and combo boxes are
saved as exact destinations. Some apps briefly expose only a container such as `AXWebArea` or
`AXGroup` while a modifier shortcut is being handled. For the recording-start/Next Track route,
VoiceInk++ then saves the owning application as a fallback. It uses the same app fallback if Electron
replaces the saved editor's Accessibility wrapper before delivery. Normal stop-time and
transcription-time retargets still require an exact editable input, so an incidental non-editable
control cannot silently replace their destination.

The G HUB Primary macro completes Shift, Control, and Option sequentially. On Codex/ChatGPT,
Electron can expose the exact `AXTextArea` during the earlier forwarded modifiers but only its
`AXGroup` or `AXWebArea` ancestor when the final modifier completes the shortcut. VoiceInk++
therefore takes one passive, short-lived exact-input snapshot during that forwarded partial chord.
It may recover the snapshot at recording start only when the completed-chord container belongs to
the same process, the exact editor is still a replay-safe descendant of that container, and the
saved identity re-resolves immediately. The snapshot never focuses or activates the app, never
changes which modifier events are forwarded, and never enters Primary delivery; any stale process,
task, ancestry, or identity mismatch falls back to the ordinary capture result or fails closed.
If the exact audited ChatGPT build is already frontmost at recording start but no editor owns the
caret, VoiceInk++ may passively identify and tentatively save exactly one lower-window main composer
for a later recording-time **Next** route. It revalidates the original fallback control, app, window,
build tuple, and exact composer at that read-only capture boundary. It never activates ChatGPT, sets
`AXFocused`, moves the caret, or replaces a genuinely focused secondary editor such as an annotation
note with the main composer. Primary therefore remains ordinary system-focused delivery; only the
later physical Next route may prepare and use the saved exact composer.

For an exact saved input whose app is currently backgrounded, VoiceInk++:

1. Uniquely resolves the saved Accessibility window and editor. Structural identity plus nearby
   content anchors fail closed if a stale wrapper could match a different document or tab.
2. Reproduces Electron's inactive-to-active internal notification sequence without making the app
   macOS-frontmost, restores the exact internal window/editor, and verifies both.
3. Types Unicode directly into that process in bounded chunks. It never uses background Command–V.
4. Verifies that the exact editor changed, the intended transcript appeared, and the app that Ethan
   was using remained frontmost.
5. If auto-send is enabled, uses only a proven semantic Send control or a host-native exact-session
   API. An ordinary HID Return is allowed only while the exact saved input already owns real system
   keyboard focus. Telegram verifies the exact composer clearing/resetting. Codex and ChatGPT
   expose composer state for observation, but an empty or replaced editor and an uncorrelated
   rendered message do not confirm that a new message was accepted.
6. Restores the target app's previous internal window/editor state. A pre-mutation/action failure
   copies the transcript to the clipboard and shows a visible error rather than guessing. After one
   irreversible Send attempt, an unreadable/replaced wrapper is indeterminate telemetry: do not
   retry, claim success, or show a false failure.

For a foreground saved Codex or ChatGPT input, ordinary Return requires the exact
editor to own system keyboard focus. Agent Flow may try a regular HID Return after a
confirmed failure to dispatch the original Return, if the original raw draft and
focus are still present and no user input intervened. It checks again at the actual
key boundary. A posted or uncertain Return is observed with a short bounded backoff
and never repeated based on editor contents.

ChatGPT 26.727.51351 build 6119 has one narrower preparation exception: it can make a correctly
captured Codex composer wrapper unreadable only after the app becomes backgrounded. If ordinary
strict resolution fails, VoiceInk++ may open one build-pinned targeted-input activation session
before resolving. It then requires the same capture-time task/window/editor identity, nonempty
content anchors, ChatGPT-internal window/editor focus, and a still-unrelated macOS foreground. This
path writes no Accessibility focus pointer or boolean, never activates ChatGPT, and closes the one
session without restoration mutation. Any tuple, identity, focus, or context mismatch fails closed.

Telegram's parentless composer is a narrow identity exception, not an app-only fallback. Prefer
readable matching AX chat anchors. For the exact audited Telegram 12.9 build 282526 layout only, when
the selected chat is not exposed through AX, VoiceInk++ may retain a SHA-256 digest of the fixed
avatar plus primary-title row and re-sample that same window immediately before insertion and Send.
The independently changing lower status/activity row is excluded because hashing the complete header
caused false rejection of the unchanged chat. The route still requires the exact editor/window
structure, Telegram's own internal focus, and proof the app
remained backgrounded. Screen Recording permission is required; no screenshot, OCR, title, message,
or crop bytes are retained or logged. Missing permission, an app/layout update, blank/protected
capture, or any digest mismatch fails closed. After v2.0.245 verifies insertion and revalidates that
same identity at the action boundary, Telegram alone may receive one HID-system modifier boundary,
Return down/up, and live modifier-state restoration addressed to its PID. The composer must clear;
there is no retry or generic fallback.

There is no generic process-targeted Return exception. Ordinary two-event PID posting was accepted
by macOS while Electron and Telegram ignored it. The later v2.0.233 audited-unlabelled `AXPress`
returned success while the composer stayed unchanged, and the v2.0.234 SkyLight-authenticated Return
produced `modifiedWithoutSubmit` instead of a cleared composer. The pinned Telegram sequence above
is accepted only because both background Next routes physically proved exact identity, insertion,
composer clear/reset, and no focus theft. Authentication or event acceptance alone still does not
establish application Send semantics. `AXConfirm` is likewise not a generic editor Return. See
[FAILED_APPROACHES.md](FAILED_APPROACHES.md) before proposing another targeted-event variant.

When the exact saved input already owns system keyboard focus, VoiceInk++ uses the foreground route:
it re-verifies that same app/window/input at the irreversible boundary, sends ordinary Command–V,
and performs only the surface's bounded semantic or ordinary-HID auto-send. It never activates or
internally refocuses a delivery target. If Ethan moves before Command–V, the key is cancelled and the
same frozen target may continue through the non-activating exact-input route; otherwise delivery
fails visibly. Recording-start capture is deliberately different: before the physical stop route is
known it may only passively identify a uniquely proven main composer for a possible later Next press.
It must not set Accessibility focus, move the caret, or replace a genuinely focused secondary field;
any exact preparation belongs only to the later physical Next route.

If the app closed, the input disappeared, or focus cannot be verified, VoiceInk++ copies the
transcription to the clipboard instead of risking a paste into the wrong place.

## Diagnostic logs

The logs record the physical route, selected destination, app process, Accessibility role, element
identity, activation timing, and final focus verification. Recent routing events can be inspected with:

```sh
log show --last 10m --info --style compact \
  --predicate 'process == "AgentFlow"' | \
  grep -E 'Recording shortcut|Captured focused input|paste: BEGIN|background exact|auto-send finished'
```

The important destination values are:

- `primaryCurrentInput` — normal Primary stop; system keyboard focus and current Mode at delivery.
- `recordingStart` — legacy recording-start destination.
- `focusedDuringTranscription` — legacy replacement of a pending destination.

## Implementation map

- `VoiceInk/Shortcuts/ShortcutMonitor.swift` excludes system media events from the event mask.
- `VoiceInk/Shortcuts/RecordingShortcutManager.swift` manages recording gestures.
- `VoiceInk/Transcription/Engine/VoiceInkEngine.swift` keeps Primary independent of saved targets.
- `VoiceInk/Transcription/Engine/RecordingSession.swift` owns the target for that recording.
- `VoiceInk/Modes/FocusLockService.swift` captures, re-resolves, internally focuses, and verifies exact inputs.
- `VoiceInk/Paste/CursorPaster.swift` implements bounded targeted Unicode/key events and foreground fallbacks.
- `VoiceInk/Transcription/Engine/TranscriptionDelivery.swift` isolates base current-input Primary
  delivery from app-specific foreground/background exact delivery used only by Next routes.

## Double Top: create a chat before dictation (build 464)

This start-only orchestration is not a fourth delivery destination. The receiver sends one UUID
intent to Agent Flow; the app reads `VIPPNewChatRecordingHarness` once (`codex` by default or
`claudeCode`). Settings → New Chats → App edits this same key. An unknown explicit value fails closed. The receiver must not maintain a second
harness preference. Claude Code means a fresh terminal CLI session, not Claude Desktop.

`NewChatRecordingService` uses these app-lifetime DistributedNotificationCenter messages:

| Direction | Name | Object and userInfo |
| --- | --- | --- |
| Receiver → Agent Flow | `com.ethansk.AgentFlow.newChatRecording.v1` | UUID; `version:1`, `action:"start"`, `sentAt` Unix seconds |
| Agent Flow → status consumer | `com.ethansk.AgentFlow.newChatRecording.result.v1` | same UUID; `version:1`, `phase:"creating"|"ready"|"failed"`, optional target and bounded reason |
| Agent Flow → native launcher | `com.ethansk.AgenticMouse.newChat.v1` | same UUID; `version:1`, `target:"codex"|"claudeCode"`, `sentAt` |
| Native launcher → Agent Flow | `com.ethansk.AgenticMouse.newChat.result.v1` | same UUID; `version:1`, `status:"ready"|"failed"` |
| Agent Flow → native cancel | `com.ethansk.AgenticMouse.newChat.cancel.v1` | same UUID; `version:1` |

The receiver freezes the original `sentAt` across retries. New requests expire after five seconds;
UUID statuses remain for sixty seconds, at most 128 entries. Retrying a known UUID only replays
status. Busy requests never replace the active operation. This is same-user local coordination,
not an authenticated boundary against malicious code running as the user.

**Shared voice controls.** H Chat uses this same request/result pair with a fresh UUID
string as the object. Use `recordingStatus` with just `version:1`, `action` and `sentAt` for
a read. For `startRecording` and `stopRecording` also pass the original `expiresAt` in
Unix seconds, later than `sentAt` and at most five seconds from it. Check the same UUID,
provider PID, version, action and terminal phase. Status advertises
`recordingStartOnlyProtocol:1` and `recordingStopProtocol:1`. The corresponding bundle keys
are `HChatRecordingStartProtocol` and `HChatRecordingStopProtocol`. Only a live provider
reply establishes availability. `starting` and `recording` describe voice readiness.
`stopping` means an accepted finish, including the pending microphone handshake or
configured audio tail. A ready Stop acknowledges the request. It does not prove a paste,
submission or completed transcription. Never substitute a toggle after a missing reply.

**Send Agent Flow.** H Chat resolves the optional “new chat” ending before issuing
one fresh request. Require integer 1 for both the installed
`HChatRecordingCodexSendProtocol` and live `recordingCodexSendProtocol`. Use the
same Start wire, deadline, PID checks and reply matching with exactly one action,
`sendToCurrentCodexChat` or `sendToNewCodexChat`. Neither accepts a supplied ID,
workspace, prompt or harness. Both require a fresh voice owner. They never take
over a pending start, typing input, recording or processing job. A ready reply
acknowledges the Start only. Never retry a lost acknowledgement or fall back to
ordinary Start or Double Top.

Only this recording bypasses the global queue preference. The current-chat form
pins the selected local Codex pane at admission, checks that same thread at the
start time and queues to its UUID. An ambiguous selection or missing proof cannot
be replaced by another chat. The new-chat form reserves a fresh identity and
uses local Agent Bridge's Codex create operation with a private working directory
under ~/Agent Workspace/Agent Flow only after the prompt is ready. Its receipt
means queued, without promising an open window or a completed turn. Neither path
uses the foreground field, edits drafts or changes the saved Mode. The normal
stop controls remain available. Won’t paste, suppressing Send, personal notes,
raw output and partial recovery remain local. Keep the completed prompt in
History and on the clipboard without replaying an uncertain queue write.

The initiating control does not own the recording. A separate Primary press, either
recorder's Stop, the menu and Shortcuts can finish a voice start. A deliberate Stop
during committed startup waits for that same capture. The initial button's own release,
the pending-result gesture decision and keyboard-only input keep their separate rules.
Explicit Cancel remains available. Ordinary Stop preserves the selected microphone
tail, existing transcription queue and Primary delivery. No host-specific target or
new chat is inferred from the voice command.

The native launcher owns app activation and new-empty-composer verification. `ready` means the
chosen app and its fresh input really own focus; posting a shortcut alone is insufficient.
The ten-second Agent Flow deadline, capture changes, lock or sleep cancel pending creation.
The native launcher must honor cancellation and guard each delayed mutation. Agent Flow never
retries an uncertain creation or stops an existing recording to recover it.

If the first Top already started voice capture, keep that same stable start ID. Otherwise use the
existing reserved-start overload only after the native ready reply. Typing-only, paused, replaced
or ended capture cannot be adopted. Pending creation participates in the app's cooperative quit
veto. Ordinary single Top, microphone selection, streamed HUD text and final Primary/Next delivery
remain unchanged; manual later focus changes still determine normal Primary paste.

The orchestration unit tests are separate from native launcher/physical gesture acceptance.
A successful unit suite does not establish that either external launcher is installed or that
Double Top works on the physical wand.
