# Paired-Mac Codex Voice mute

While Agent Flow records on one Mac, it can mute the microphone and speakers of a
Codex Voice call on another paired Mac. Pause, stop, cancellation and capture
failure release the recording's hold. Resume acquires a new hold. Typing-only
sessions never acquire one.

## Setup

1. Install Agent Flow build 589 or later and keep Agent Flow running on both Macs.
2. Make sure they are paired in Agent Bridge. Check from the recording Mac with
   `agent-bridge status <recipient-name>`.
3. The Voice Mac needs its existing bindings for
   `realtimeVoice.toggleMicrophoneMute` and `realtimeVoice.toggleOutputMute` in
   `~/.codex/keybindings.json`. Agent Flow must have Accessibility permission.

The default works in either direction when both Macs are paired with each other.
At recording start Agent Flow checks up to eight distinct endpoints from its
Agent Bridge pairing list in the background. It acquires a hold only from a
reachable, ready receiver that supports automatic discovery. Aliases for the same
running receiver share one hold. Other platforms, older receivers, disabled or
unreachable peers receive no automatic mute requests.

The microphone binding for a paired request uses the recipient's configured key.
Local recordings keep their existing microphone binding rule. Both paths use the
configured speaker binding. For either command, use a supported function key or
a modified letter or digit. The binding must be unambiguous and usable on the
current keyboard layout.

### Existing settings and overrides

The defaults domain is `com.ethansk.VoiceInkPlusPlus`. An existing
`VIPPPairedVoiceMuteRecipients` array or legacy string keeps its explicit scope.
Set it to an empty array to stop outgoing requests. Delete the key to return to
automatic discovery. Explicit recipients keep working with earlier versions of
the mute protocol. Build 588 was the first to mute both Voice channels.

A paired Mac accepts requests by default. Set `VIPPPairedVoiceMuteReceiverEnabled`
to false to refuse acquisition and renewal. An explicit true also remains valid
for an existing one-way pairing. A disabled receiver still accepts a release for
an existing hold.

### Readiness probe

From the recording Mac, use the following read-only probe. It sends no controls
and makes no Voice state observations.

```sh
printf '{"v":1,"op":"status"}\n' | agent-bridge run <recipient-name> \
  'exec /usr/bin/nc -U -w 4 "$HOME/Library/Application Support/VoiceInkPlusPlus/VoiceMute/v.sock"'
```

| Reply | Meaning |
|---|---|
| `ready` with detail `ready` and `receiverID` | The receiver can participate in automatic mute and has both bindings and Accessibility permission. |
| `ready` with detail `ready` and no `receiverID` | A legacy receiver replied. Automatic discovery skips it. |
| `ready` with detail `shortcutMissing` or `shortcutUnsupported` | The microphone binding is missing or unsupported. |
| `ready` with detail `speakerShortcutMissing` or `speakerShortcutUnsupported` | The speaker binding is missing or unsupported. |
| `ready` with detail `accessibilityMissing` | Agent Flow lacks Accessibility permission. |
| `disabled` | The receiver is explicitly disabled or has no Agent Bridge pairing. |
| No JSON reply | Agent Flow may be stopped, unreachable or too old to provide the receiver. |

Confirm the recipient build separately. An older receiver can return `ready` when
only the microphone path is available. The terminal probe also cannot verify
Agent Flow's own outbound SSH, live call readability or the audible result.

## How a hold works

- The recorder sends capture boundaries over the existing Agent Bridge SSH pairing.
  The recipient's running Agent Flow accepts a bounded request on its private
  Unix socket. No chat is started or messaged, and received requests are never
  forwarded. Network work runs in the background and never delays local recording
  or transcription.
- The recipient uses Agent Flow's [direct configured Voice shortcuts](.agents/skills/learnings/references/codex-voice-accessibility.md),
  as Ethan requested on 10 December 2026. Native call identity and capture ownership
  bind one Start/Stop pair; Accessibility preflight, exposure, state readback and
  retry loops never gate dispatch. A posted shortcut is Sent, with actual audio
  state unverified. This supersedes the earlier state-preserving UI-read policy;
  a direct toggle cannot infer the user's prior or final manual mute state.
- Local and paired recordings share ownership of both channels. An overlapping
  paired recording joins an existing paired hold. The final owner releases it.
  A newly admitted capture invalidates any pending restore before a shortcut can
  be posted. Each request also has a source, recording identity and sequence so
  duplicates and late deliveries cannot start or end a newer recording's hold.
- While the recording is active, a renewal extends the lease without reading Voice
  or sending a shortcut. The default is 90 seconds, renewed every 30 seconds.
  A missed release, source crash or network loss is handled by expiry. The
  normal recipient quit guard waits for active holds and pending restoration.
  Forced recipient exit can lose ownership and leave Voice muted.
- The receiver's bounded checks obey the same local timing and settle policy. A
  denied shortcut or unavailable control can leave a channel unchanged at either
  boundary. Voice control labels may lag the audio, and cannot identify who caused
  an unseen state change. A posted shortcut or accepted lease does not establish
  audible mute or restoration.

## Verification

```sh
/usr/bin/log show --last 10m --info --predicate 'subsystem == "com.ethansk.VoiceInkPlusPlus" AND (category == "PairedVoiceMute" OR category == "PairedVoiceMuteReceiver" OR category == "ChatGPTVoiceCaptureMute")'
```

Match the source and recipient `seq` and `session` prefixes. A reply with
`status: acquired` acknowledges the hold. The `detail` field records the
microphone outcome. Optional `speakerConfirmed` reports a fresh observation of
the intended speaker state where available. No reply or a timeout leaves the
remote outcome unknown.

When a paired capture joins a local hold, `detail: joiningLocalHold` acknowledges
ownership before queued local dispatch finishes; it does not confirm either mute.
The serialized join and lease remain active. Existing five-second paired and
fifteen-second local deadlines bound queued command work, not UI-state polling.

For physical acceptance, use a disposable Voice call with its microphone and
speaker initially on. Start a normal Agent Flow recording on the other Mac and
confirm both Voice channels mute, then stop and confirm both restore. Repeat with
pause/resume and overlapping local and remote recordings. A pre-muted channel or
a manual change during a hold is a direct-toggle limitation: the two key posts
do not observe or preserve that external state. Check that replacing a call during capture leaves the
new call untouched, and that an offline recipient does not disrupt recording.

Build 491 was the original microphone-only cross-device implementation. Its
transport and a natural M1 Voice mute were verified in November 2026. That
implementation could invert an unreadable pre-muted microphone. The historical
results and build evidence are in [LEARNINGS.md](LEARNINGS.md).
