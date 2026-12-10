# Codex Voice controls and exposure

## Current policy — direct configured shortcuts, 10 December 2026

Ethan explicitly superseded the November state-reading prerequisite:
“Everything that has a [Codex] shortcut should just send the shortcut directly
without any ... accessibility checks.” For Agent Flow recording mute/restore,
dispatch the existing configured Codex microphone and speaker shortcuts directly.
Do not put AX exposure, UI-state preflight/readback, control discovery or a UI-state retry
loop before those commands. Do not silently restore the older gate below.

Keep native call/process identity, recording ownership, current bindings and
accepted command spacing. One Start owns at most one Stop inverse per channel;
overlapping captures inherit that ownership, stale/duplicate Stops never replay
it, and replacement/ended calls do not receive an old inverse. A sent toggle does
not establish prior or final mute state: log Sent and unverified rather than
claiming an observed mute or preservation of manual mute state. Existing manual
state cannot be inferred by this direct path. No focus movement or live test
toggle is added. Historical state-reading policies below are retained as dated
history, not active requirements for this path.

A temporarily uncertain native call lookup is distinct from an ended call. The
native owner may re-read that metadata up to three times with task yielding;
SQLite waits at most 100 ms for an actual database lock. This never observes UI
state or repeats a posted key. An inverse that could not be posted remains owned
for a later boundary on that same call; a completed inverse clears ownership.
Direct toggles cannot detect a manual change during that uncertainty gap either.


## Historical longer local recovery (superseded) — 8 December 2026, build 603 source

Ethan asked to try mute/restore for longer because it gives up too early.
Local Start and owned Stop retain the first ten fast checks, then allow ten
more one-second checks, within fifteen seconds from the accepted request.
Read and queueing time count toward that ceiling. Success ends checking at once;
capture, Stop, HUD and delivery never wait for this background work.

Unknown control state or uncertain identity may recover inside that window.
Known absence, a replacement call or a newer boundary still ends the attempt.
The one-pending-toggle rule below is unchanged: a longer window is more time
to observe a command, never permission to repeat an unconfirmed toggle.

Paired requests retain their existing ten-check/five-second policy and transport
budgets. An overlapping paired capture can acknowledge `joiningLocalHold`
without waiting behind local recovery; the ledger and queued transition retain
the hold. That reply confirms admission only, not mic/speaker state. Final
release and expiry still use existing cancellation and last-owner restoration.
An already-running read can finish after its deadline, but cannot post late.

## Historical pending-toggle UI confirmation (superseded) — 6 December 2026, build 596

Once an event pair is posted, keep the exact call and requested state pending
until readable matching state arrives or the call changes. A late, contrary or
missing label cannot say that Codex rejected the command. Never use timer expiry
to authorize another toggle, even across a quick Stop or successor capture. A
transport refusal that proves no key was sent can retry inside the existing
bounded checks. The app still cannot distinguish a swallowed shortcut from
late native application, so report that result as unconfirmed. This supersedes
the 500 ms/two-contradiction policy described below. Preserve earliest boundary
dispatch, paired-device ownership and 300 ms shortcut spacing.

## Historical Start and Stop UI checks (superseded) — 6 December 2026, build 595

Begin the local Voice check once the recording owns microphone admission, ahead
of hardware setup. Release that same local lease at an accepted Stop or startup
Cancel so Voice can be ready while Agent Flow finishes its existing PCM tail.
Paired-device suppression follows actual hardware cutoff. Keep the typing-only
and stale-generation checks, existing bounded recovery, speaker-first 300 ms
spacing, independent manual choices and exact-call final dispatch checks.

Distinguish an inconclusive call lookup from delayed controls for a known call,
and both from a posted command with no verified audio effect. A first-after-idle
miss on build 590 showed two mic posts, no confirmed mute, and a successful
immediate second recording for the same call. Readable AX windows and a native
post by themselves cannot locate the exact failure. No new foreground or window
observer is required for the bounded check sequence. Log accepted request,
dispatch, readback and first/last captured PCM as separate facts.

## Earlier bounded retry policy — 28 November 2026 (build 573 source)

Ethan's later 28 November request: "instead of just doing one attempt, it does
multiple attempts and it keeps its check of the accessibility elements ... just
keep trying until it reaches the state which it expects ... ten times exponential
back off up to like ... three, five seconds." Checks must be fastest at Start;
the multi-second ceiling is recovery, not a startup delay. This supersedes the
572 one-attempt rule below and the never-built one-shot unknown-state fallback.

- Local Start and owned Stop each queue one background loop: at most ten checks
  within an absolute 5 s ceiling, first check immediately, then pauses of 20, 40,
  80, 160, 320, 640 ms and 1 s, measured from the end of the previous check.
  `prepareForCapture`/`releaseCapture` return at once; capture, Stop, HUD and
  delivery never wait for it.
- Unknown reads (unreadable label, live input stream without a unique call) retry.
  A toggle is posted only for a fresh readable mismatch, through the unchanged
  targeted shortcut transport with its final same-call/state read.
- Shared settle rule for both channels: a read that contradicts our own post is
  trusted only after 500 ms and two consecutive fresh contradictions. Only then
  can a mismatch justify another press (a missed first toggle) or a match finish
  the channel. A read that shows our post finishes immediately. Unknown breaks
  the streak.
- Keep per-channel ownership, speaker-before-microphone order and 300 ms between
  any two Voice commands. Pre-muted channels stay unowned and untouched. A known
  unmute at an owned Stop wins. Stop restores only the owned call; a proven call
  or process change ends ownership without an inverse.
- A newer local request invalidates the older loop's permit, which also gates its
  final dispatch after the AX read. A post that was already dispatched stays owned
  so the next request can settle it. At the 5 s ceiling, an unresolved Stop drops
  ownership and is never replayed later.
- Both reader surfaces are unchanged: floating Voice dialogs are searched before
  the regular windows, and the main Voice controls are still read.

Limits: labels can lag native audio. A lag longer than the settle window plus one
more backoff step can still look like a missed press, and the second press would
undo it. Reads cannot attribute an unseen external change, so this is not atomic
ownership. A Stop that never becomes readable within 5 s can leave Voice muted.
The start sound no longer waits for the first mute attempt.

### Paired-Mac recording holds

From build 588, paired Agent Flow requests use the same bounded mic and speaker
checks on the recipient. Preserve separate channel ownership and wait for the
last local or paired hold before restoring. A new capture must invalidate the
older Stop's final-dispatch permit before waiting on the transition queue.
Renewal extends the existing hold without a Voice read. See [paired setup and
acceptance](../../../../PAIRED_VOICE_MUTE.md) for readiness and log receipts.

### Recording-control progress (build 574)

`ChatGPTVoiceControlProgressPresenter` displays the actual local Start/owned Stop
attempt number without awaiting UI work from the retry actor. Its one nonactivating,
non-key, mouse-transparent panel reports confirmation only after fresh expected
channel observations. Unknown, changed-call or held outcomes are not success.
Operation identity protects a newer capture from old checks, results and dismissal
timers. Settings → Interface → Voice Control Progress is on by default; switching
it off hides presentation only and must never disable the retry/ownership mechanism.
The optional backup field preserves an older backup's omission. This app owns the
recording mic/speaker actions, not H Chat's independent speed or manual commands.

Read counts are a maximum, not a promise to complete ten checks: real AX read and
final-dispatch validation time counts toward five seconds. The installed 573 natural
Stop at 20:26 UTC completed six checks but repeated final reads were unreadable and
no restoration post was observed. That confirms Stop retry execution, not audio
restoration or a proven host-lag cause. A visible progress window does not repair
the underlying availability limit. Preserve that distinction in future reports.

## Earlier 572 recording policy — 2026-11-28 (one attempt, superseded by the bounded retries above)

Ethan asks recording to preserve the current state: if H Chat or Ethan already
silenced Voice speakers or muted the microphone, leave that control alone.
Treat each channel separately and pair only a recording-owned attempt on the
exact same call. A later readable unmute takes precedence. An unreadable state
is never permission for a blind toggle or inverse. This supersedes the 24 November
Agent Flow direct-toggle/reader-OFF policy; H Chat's explicit commands stay separate.

Use bounded, background reads of existing controls. Keep the unsupported exposure
preparation dormant, no focus/AXPress/pointer changes, no polling or retry toggles.
Preserve the existing 300ms speaker-to-microphone gap and recheck local/paired
ownership and current state after it. A missing preference enables the reader;
an explicit false still skips it and leaves the state unknown.

Shortcut dispatch is not applied-state confirmation. Codex's UI can lag, and a
snapshot cannot attribute an unseen external mute/unmute/mute sequence. Do not
claim atomic cross-app ownership or audible acceptance from these checks. If
state is unreadable at restoration, discard the lease without an inverse; this
can leave Voice muted until it is restored explicitly. Stronger provenance needs
a supported state/change feed or an agreed shared ownership interface, not a
blind fallback. Verify installed code and real-use acceptance separately.

## Earlier 24 November policy (superseded for Agent Flow recording)

On 2026-11-24 Ethan explicitly chose to leave Agent Flow's microphone/UI-state
reader OFF. `VIPPVoiceMicrophoneStateReadsEnabled` is false when absent. Gate both
AX entrypoints, the post-toggle readback wait and launch/activation exposure
observers. Keep the parser dormant for a future explicit enable; do not restore
read-first behavior from the older investigation below. No settings UI is added.

Normal capture pairs direct speaker/microphone toggles on the same call, with the
requested 300 ms speaker-to-microphone gap. Recheck pending local/paired ownership
after that suspension. No duplicate toggles or blind retries. Direct dispatch
cannot identify a manually muted starting state or prove native audio acceptance.
This Agent Flow policy does not change H Chat's independent explicit controls.

## Earlier exposure investigation

Ethan approved one scoped `AXManualAccessibility=true` request for the exact
configured Codex Voice host on 2026-11-14. This does not broaden the separate
VS Code selection-capture exception. Keep it ahead of capture, off the main
thread and at most once per process birth; do not retry an unsupported result,
toggle exposure off, request enhanced UI, change focus or post audio input.
Test hosts must never prepare the user's actual Codex process.

The disposable Mini Electron fixture exposed a web area about two seconds after
one successful request while remaining backgrounded. A hidden fixture did not
expose its renderer within six seconds. Neither result proves live Codex support.
Installed build511's request returned `-25205` (`attributeUnsupported`); later
real capture found either one node/no Voice controls, or an End control at Start
followed by no live control before the existing Stop read deadline.

H Chat's explicit audio commands independently send the configured native toggle
without a button read or focus change. Automatic Agent Flow Voice recaps were
removed at Ethan's request on 2026-11-24; recording diagnostics stay local and
must not reintroduce a recap-time control read or queue submission.

Reconsider this mechanism only with new version-specific proof that the exact
host supports exposure and real Start/Stop state remains readable without focus
changes. See the matching 2026-11-14 entries in `LEARNINGS.md` and
`FAILED_APPROACHES.md` for the evidence and acceptance limits.

## Earlier 24 November speaker shortcut (superseded by the current policy)

Ethan requested direct dispatch on 2026-11-24. While recording speaker control
is enabled, resolve the configured Codex Voice output shortcut and send it once
to the exact active call, even when another chat is selected. A successful post
owns one paired toggle on the same call. Preserve the recording lease and stop
ownership after the restore attempt. The start/stop dispatch uses no speaker
control scan, mute-state check, focus change or retry.

The microphone keeps exact-call metadata and ownership. Manual-state protection
through a readable control is available only when the dormant reader is explicitly
enabled. Keep shortcut posts distinct from observed mute state and audible behavior.
