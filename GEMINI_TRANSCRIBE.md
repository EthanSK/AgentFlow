# Gemini Transcribe in Agent Flow

**Experimental, 10 December 2026:** the real-use trial later encountered early
live disconnections and HTTP503 responses from completed-audio recovery. The
normal model was restored to GPT Live. The public integration remains in draft; short
synthetic successes and one completed recording do not qualify sustained use.

**Retest, 10 December, 22:08–22:11 UK time:** 12 isolated requests passed without
automatic retries: eight live sessions (including two native URLSession/header
checks using this prototype's setup and accumulator) and four completed-audio
requests. The previously failed 43.6-second clip succeeded in both live checks
and two completed-audio requests. Fresh first connections also succeeded; live
final responses arrived 279–677 ms after the test audio ended. No HTTP503 or
disconnect occurred in this short window. This supports current service recovery,
not full-day app reliability or a proven launch-day root cause. Normal Modes
remain on GPT Live. Build611 exposes the dedicated models for explicit selection;
these checks do not silently change existing Modes.


The recorder chooser and Mode dropdown put Gemini Transcribe Live1 (Smart) first,
GPT Live Transcribe second, then the remaining dedicated speech choices. This is
presentation order only: existing Mode choices and runtime fallback order stay
unchanged. Selecting a dedicated Gemini speech model preserves compatible
language hints; a saved English hint becomes English (UK).

Agent Flow offers Gemini's dedicated speech models alongside its existing GPT and
general Gemini models. Each speech model has a **Smart** and **Verbatim** choice
in the normal per-Mode transcription model picker. Connect the Gemini provider
with a personal API key under AI Models → Cloud first.

## Choices and hints

- **Gemini Transcribe Live 1 (Smart):** live recorder preview, filler removal,
  formatting, corrections and spoken edits. Commands intended for an agent can
  also be interpreted as dictation edits.
- **Gemini Transcribe Live 1 (Verbatim):** live preview with literal spoken words,
  without Smart's editing/rewrite behavior.
- **Gemini Transcribe 1 (Smart/Verbatim):** upload the completed recording after
  Stop, without a live preview. Live failures use this same model and selected style.
- **English (UK)** sends the explicit `en-GB` hint. Auto Detect sends no hint.
  A hint guides recognition; it does not force translation or guarantee spelling.
- Vocabulary sends up to 1,000 trimmed, deduplicated terms. The full Vocabulary
  is frozen per recording, separately from GPT's optional keyword shortlist.

Smart editing is part of Google's Smart mode. The documented API has no separate
switch that keeps Smart formatting but disables voice editing. Select Verbatim
when spoken editing commands need to remain literal.

## What Smart can edit

Every Agent Flow recording opens a fresh live session with an empty starting
document. No `sourceText`, Codex conversation, selected text, screenshot, typed
draft or existing composer content is sent to Gemini as editable source text.
Those Agent Flow context features remain on their existing local assembly path.

During one recording, Smart can turn “The meeting is at two tomorrow. Change the
time to three thirty” into “The meeting is at 3:30 tomorrow.” Saying “delete the
last paragraph” can remove a paragraph dictated earlier in that recording.

It cannot reach back into an earlier sent recording, change a file, or operate
Codex. “Tell Codex to delete the last paragraph from the document” stayed literal
in one synthetic test. A short “Write hello world. Delete everything” test kept
“Hello world.” These are observations, not an intent-recognition guarantee.

## Streaming, Stop and recovery

The app sends its existing 16 kHz mono PCM16 recording chunks. Manual activity
boundaries give Stop ownership of finalization; pauses and silence do not submit
anything. Literal interim words appear only in the recorder HUD. They never
change the destination app while recording.

Gemini Smart's authoritative final replaces the previous text. Verbatim segments
append. The adapter waits for `generationComplete` or `turnComplete` after the
final transcript before emitting one committed result into the existing pipeline.
Primary and both Next destination routes still perform their normal single final
delivery.

An acknowledged Smart deletion may omit the transcript's `text` field. That
counts as a valid empty result; it must not trigger a retry that recreates deleted
speech. History and late cancellation also discard the superseded HUD draft,
while retaining the WAV and independently authored typing/context. An entirely
empty message causes no paste or Return.

Socket/setup failure, lost audio, missing acknowledgement and timeout use the
complete saved recording once through Gemini Transcribe 1, with the same style,
language and Vocabulary. There is no prompt-quality retry loop. Completed-audio
requests disable interaction storage. Large recordings use transient Files
uploads, with deletion attempted after success or failure; Google's ordinary
file expiry remains the backstop if cleanup fails.

Live sessions support up to ten minutes. After a provider disconnect, the full
WAV remains the recovery source, so a partial live result is never substituted
for the missing tail. Long Smart output has Google's 8,192-token cap; this
integration does not claim unlimited document editing. Speaker labels and word
timestamps are not exposed in this dictation integration.

## Cost and data use

Checked 10 December 2026. Published paid rates per million input-audio/output-text
tokens are $2.50/$15 for Live and $1.25/$7.50 for completed audio. At 25 audio
tokens/second and approximately 175 output text tokens per minute, Live is
roughly $0.0064/minute; actual output length changes the total. Free quota and
rate limits depend on the project. A failed live request plus completed-audio
recovery can consume both kinds of quota/billing.

The Gemini API key uses Agent Flow's existing credential store. It never enters
model names, source files, URLs or diagnostic logs. The app sends it in a request
header. General Gemini models retain their existing request path.

Google's UK/EEA/Swiss data terms apply paid-service data protections even to
unpaid quota. Elsewhere, unpaid services can use submitted content to improve
Google products; billed projects use the paid-service data terms. This is not a
zero-retention claim. Review the current terms and project settings before use.

## Sources and verification

- [Live speech, Smart editing and limitations](https://aistudio.google.com/docs/live-api/live-transcribe)
- [Completed-audio transcription](https://aistudio.google.com/docs/transcribe)
- [Prices](https://aistudio.google.com/docs/pricing#gemini-transcribe-live-1)
- [Project limits](https://aistudio.google.com/docs/rate-limits#gemini-transcribe-live-1)
- [Data-use terms](https://aistudio.google.com/docs/terms#data-use-unpaid)
- `VoiceInkTests/GeminiTranscribeTests.swift` exercises request shapes, language,
  Vocabulary, cumulative/empty results and the real session's no-retry path.
- `VoiceInkTests/Fixtures/observed-gemini-transcribe-1.json` contains sanitized
  observed speech and silence response shapes from synthetic audio.

Agent Flow currently has no native settings MCP transport. These choices use the
existing model/Mode owners and native UI; adding general MCP settings control is
a separate app architecture change, not part of this provider adapter.
