# Learnings

---
**Date:** 2026-12-31T18:36:31Z
**Trigger:** A voice media request while recording exposed a global shortcut that outlived its mouse setup.
**Symptom:** Next Track could leave the song unchanged during dictation
**Root cause:** The global recorder tap intercepted both halves of a system media press. The recording-start destination was disabled, but the visible panel still consumed the key. A sender exception covered only one mouse app.
**Fix:** Retire the old Logitech gesture. Exclude system media events from ShortcutMonitor and remove the stop and retarget callback. Keep normal recording presses independent.
**Commit:** 0297081c43e0a9e90f3c933bc05f70606eb3ce37
**Guard:** Check the production event mask and mediaPressPassesThroughEvenAcrossTapRecovery. In-memory events only, including repeated down and release during a primary shortcut. Inspect user shortcut and receiver continuity separately.
---


---
**Date:** 2026-12-31T17:33:21Z
**Trigger:** Checking a Start sound heard after capture ends
**Symptom:** With Audio Settings selected for both cues, finishing to the clipboard sounded like another recording started.
**Root cause:** Won’t paste unconditionally requested opening replay. A file-backed opening can fall through to the ordinary Start log entry, even though there is no new mic capture.
**Fix:** Compare cue times with capture starts and finishes before changing sound files. For the default Stop with no active Stop list, play the original Stop once. Keep opening replay for personalised choices and silence for typing only and Stop off.
**Commit:** 581d7b7369178a27e7c4e122a8b04946ffce4168
**Guard:** Exercise clipboardFinishUsesOriginalStopWithAudioSettings with distinct bundled Start and Stop URLs and compare to a normal stop. Keep the selected sound replay, overlap and global mute tests.
---


---
**Date:** 2026-12-31T17:29:38Z
**Trigger:** Testing recorder model-menu clicks on a cold app host
**Symptom:** The model chooser opened but the two-row fixture kept its initial model and no saved choice on the release Mac. The larger catalogue passed.
**Root cause:** The test treated any new visible window as ready and clicked a fixed offset from its edge. Neither identifies the presented model list. The failed run retained only the larger catalogue image, so the exact missed event is unknown.
**Fix:** Use the window from the popover presentation notification, calculate the click in the visible list and queue one ordered mouse-down and mouse-up pair. Keep both fixture images before and after selection.
**Commit:** 516f9e82e3ac6b3d81f7f3df95ebd8550f53bc9a
**Guard:** Run RecorderTranscriptionModelTests on fresh Xcode hosts. Check both catalogue sizes, selection, persistence, unchanged recording and separate re-transcription. Verify the full suite before publishing.
---


---
**Date:** 2026-12-31T16:29:05Z
**Trigger:** Changing gong packs, pitch matching, loudness or the Codex send player
**Symptom:** Gongs at similar loudness could still jump between very different notes. Pitch variation could move a matched gong away from its target.
**Root cause:** The recordings have different sustained resonances. Changing the WAV sample rate moves the strike and shortens or lengthens the whole sound.
**Fix:** Measure the lossless recordings with scripts/vendor-gong-room.py --pitch /path/to/gong-room when the catalogue changes. Each take gets its own resonance in GongRoomPitch.json. Calculate the median over the complete catalogue before rendering, preserving takes already at the target. Use the same matched file for previews, fitted recordings and sends. Leave Vary pitch saved and skip it for matched files. Never replace originals or reuse a file from before a loudness edit.
**Commit:** 66800bfc2a36eefd1c2034dd70a91333dc8d0b8e
**Guard:** Run GongRoomSetupTests and GongRoomPlaybackTests. Check both takes, stereo separation, duration, a loudness edit, switch persistence, original file hashes and the current send hook.
---


---
**Date:** 2026-12-31T14:12:01Z
**Trigger:** Changing sound use or adding a new kind of sound to the library
**Symptom:** One send checkbox covered two different gong recordings and was missing on short sounds. Reset erased choices when the user wanted temporary silence.
**Root cause:** The old picker grouped strikes by instrument. A single recording preference also controlled the fallback rotation, which older send hooks followed.
**Fix:** Use the Sound Effects switches for independent start, stop and send. Keep None in CustomSoundManager and send mode in the hook as the only mute choices for each event. Old pair IDs expand to both recordings. Preserve the untouched strike and all unrelated selections. Use a current Gong Room hook for individual strikes and short cues.
**Commit:** cf6cd008613850ee8eb19528936259b8e47f9702
**Guard:** Run GongRoomPlaybackTests, SoundLengthTests and the Sound Effects window fixtures. Check that a new preview interrupts the previous row, no disabled recording is substituted and saved choices survive reopening.
---


## 2026-12-29 — Temporary recording sound choice

Historical behaviour through build 695. Build 696 separates the three switches.

Gong Room is the fallback after explicit Start and Stop picks. Turning that
fallback off alone leaves selected gongs playing. The shared **Use picks and
gongs** switch returns recordings to Audio Settings and silences the Gong
Room Codex send hook. The hook reads the same preference after claiming a
send, separately from the recorder speaker mute. Never clear the picks,
change the stars or replay a skipped send. Check both choices, relaunch
and late Won’t paste feedback with the silent playback fixtures.

## 2026-12-29 — Original surf scene

The last scene before the first change to the front and back waves is
v2.0.656, the parent of 872ea92d. Returning only the rolling crests left
the newer water, spray, clouds and light behind. Treat the original
illustration and its motion as one scene. Check both edges in motion and
compare the renderer to that tag. Page shading and sidebar readability
belong to the window, so keep their later fixes independent of the artwork.

## 2026-12-29 — Settings should share the clear ocean backdrop

The shadow behind Settings came from the scene’s full-height reading gradient.
Use the same background as History in normal contrast. The other page with
this treatment, Audio Settings, and the stronger accessibility backing have
independent reasons to keep it. Check both colour schemes with
settingsKeepsTheOceanAsClearAsOtherPages and the native form snapshots.

## 2026-12-29 — Pause in typing and voice sessions

The Dec 20 focus guard left selection detection active. Ethan wants Pause to leave
all selections alone, including double clicks and keyboard gestures in other apps.
Clear pending gestures, selection reads and automatic focus returns together.
Keep the watcher attached so Resume never runs the pre-start highlight read.
Restore the mic state from immediately before each Pause. Earlier audio can exist
while typing, and a session that began without audio can have its mic on later.
Keep explicit typing, earlier context, manual screenshots and stop ownership.
See resumeRestoresMicAtPauseAcrossTypingAndVoiceCycles and
pauseDropsMouseAndKeyboardSelectionsUntilANewGesture.

## 2026-12-29 — Recorder sound effects switch

Agent Flow owns the presence of `~/Library/Application Support/AgentFlow/.sound-effects-muted`.
Gong Room’s Codex submit hook is a separate process. Check the same marker before
launching any player, including the fallback. Leave saved stars and individual
Start, Stop and screenshot preferences alone. Exercise both recorder layouts,
Won’t paste, errors, explicit previews and relaunch with isolated markers.
Docking uses power plus an external screen, like Hey Mac. Remember the previous
dock state separately from the speaker so a duplicate event, wake or restart
doesn’t undo a manual click. Unknown readings leave the current state alone.

## 2026-12-29 — Read every linked prompt before responding or acting

Ethan subsequently shortened the visible footer to “Read the full prompt before
answering.” Keep only “full prompt” linked. The reader still reads the whole file.
The editable text can look self-contained while the file contains additional
instructions and skill references. Ethan reversed the December 26 choice.
Keep the one plain link in `AgentFlowPromptPreview.fullPromptPointer` and the
[reader](.agents/skills/interpret-agent-flow-context/SKILL.md#read-the-complete-request-efficiently)
consistent. Exercise short messages, the viewer and Markdown fallback in
`AgentFlowPromptArchiveTests`. The footer requests a read. Only the receiving
agent can carry it out.

---
**Date** 2026-12-29
**Trigger** A larger loop around the same subject should update the original screenshot where the speaker first referred to it.
**Guard** Admit only fresh gestures. Keep the separate transfer deadline for a large crop. Check the same recording, open microphone, waiting peer and latest accepted lap before replacing the reference. Keep its original timestamp, speech position and surrounding edits.
**Check** Use synthetic rectangles and anonymous sockets for both header formats, interrupted transfers, retries and stale laps. Keep earlier areas for deduplication. Only acknowledge a successfully inserted or replaced image.

---
**Date** 2026-12-29
**Trigger** Wand circles should attach one screenshot of a subject while recording. Trail previews and the shutter must remain independent of capture.
**Guard** Verify the peer’s code signature and the current live microphone session before permitting a crop. Invalidate outstanding work on Pause or Stop, but retain accepted areas on the recording across Resume. Changing the trail’s appearance must never grant capture permission.
**Feedback** Check the silent Wand marker only after normal screenshot eligibility. At live acceptance, fill in a missing Mac shutter once. An accepted private circle has its own cue. Lookback, retries and history stay quiet. Test with synthetic files, an isolated socket pair, injected previews and a silent counter.

---
**Date** 2026-12-28
**Trigger** Starting again immediately after Won’t paste could leave its replay ringing. A loudness reset during a render could be dropped.
**Cause** Only another replay retired that player. The slider returned to the saved level before the render finished and refused subsequent edits.
**Fix** Retire the replay on the next accepted playback across sound sources. Keep the latest requested amount visible and serialize renders through one writer.
**Pitch and variation** Honour each strike’s optional upCents when pitch is enabled. Check both preloaded roles when the same gong is selected for Start and End. Only a played strike counts.
**Guard** GongRoomPlaybackTests checks player lifetime across Stop and a new Start, and a reset to the original amount while an earlier render is suspended.

---
**Date** 2026-12-28
**Trigger** The original rolling crests at the front and back were lost when the surface lighting changed.
**Fix** Keep the two profiles from `a9b17c80` on the existing wave and foam clocks. Let the new shoreline set the local height and the current sky set the light.
**Check** Compare foam reversals over equal elapsed time. A 13.7 second loop can move more often per second than a 35 second loop even with fewer turns in one cycle. Check the rendered edges during the day, at sunset and at night.
**Distance** Ethan liked “the one up front” and wanted only the one further back smaller or lower. Adjust the inside swell and its foam together. Compare the same phase across daylight, sunset and night, keeping the front crest and timing intact.

---
**Date** 2026-12-28
**Trigger** A dark rectangle crossed the wave behind the sidebar and ended below Settings.
**Cause** AppSidebar applied a masked gradient to the entire list and extended it 49 points into the open water.
**Fix** Keep contrast local to the letters. Preserve selected and hovered row treatments. Check the empty gutter against the same backdrop outside the list in both appearances and inspect real surf behind the text.

---
**Date** 2026-12-28
**Trigger** A Won’t paste completion sounded like a normal recording end.
**Cause** Clipboard-only completion requested Stop even though it deliberately skipped paste and send.
**Fix** Replay the accepted Start effect for that recording on the sound queue. Use the current Start choice if the cache was cleared. Keep typing without audio silent.
**Guard** Compare rendered samples across two overlapping jobs in GongRoomPlaybackTests. Keep the clipboard-only branch before automatic delivery.

---
**Date** 2026-12-28
**Trigger** The local sound picker changed after the last manual import.
**Cause** The web labels and active Start and Stop were independent snapshots.
**Fix** A paired picker opts in with `.shared-picks-v1` in Recording Sounds. Its ratings own both recording roles, including an empty selection. Merge deltas under the ratings lock and watch parent directories for atomic replacements. Gong Room owns pitch, sends and matched audio. Keep preview volume independent and preserve standalone imports.
**Guard** GongRoomPlaybackTests exercises live replacements without opening Settings, simultaneous edits, resets, malformed storage, pitch, loudness and recovery. MainWindowPresentationTests checks both appearances.

---
**Date:** 2026-12-28
**Trigger:** Comparing both strikes from one Sound Effects row.
**Root cause:** A normal preview advances that gong’s next strike. Calling it twice also replaces the current player before it finishes.
**Fix:** Read the pair from the catalogue, play the unshortened originals in order and advance only on the current player's successful completion. Cancel on another preview, recording cue or leaving Sound Effects. Keep single-preview and recording choices independent.
**Guard:** SoundLengthTests covers order, full length, volume, interruptions, stale completions, missing files and refused playback. MainWindowPresentationTests includes a gong row alongside single sounds.

---
**Date:** 2026-12-28
**Trigger:** Choosing any use in Sound Effects should star a sound and leave the row in place for undo.
**Root cause:** The merged library treated a gong's favourite as the send switch and sorted again after every edit.
**Fix:** Gong Room owns the send rotation. Recording ratings own favourites. Legacy use labels imply a favourite until a deliberate unstar. Preserve display order for one visit. Pitch variation is opt-in and independent of alternating recordings.
**Guard:** GongRoomPlaybackTests checks separate sends, manual unstars, legacy labels and pitch defaults.

---
**Date:** 2026-12-28T00:50:30Z
**Trigger:** Adding message-length sound matching and installing build 676
**Symptom:** An isolated Swift package passed while the pinned full app compiler rejected SoundShaper helper calls, and development builds needed bounded sound-only diagnostics.
**Root cause:** Local variables shadowed static helpers under the release compiler; the existing log owner had no expiring sound metadata window.
**Fix:** Qualified static helpers with Self and extended LogExporter with an installer-armed deadline, bounded private sound records, wake and expiry clearing, and Stop and clear.
**Commit:** 187d45bdeecb3776a94f0a425566dbad72717de5
**Guard:** Run the pinned Mini native build as well as isolated tests. ExtraSoundDiagnosticsTests cover fixed expiry, relaunch, stale build, cancellation and the metadata limit. Installed build 676 exposes the shared toggle and active deadline through native Accessibility.
---


---
**Date:** 2026-12-28T00:03:12Z
**Trigger:** Ethan requested past-message telemetry so long messages get long gong sounds, including Agent Flow start and stop sounds.
**Symptom:** A short recording and a long recording played the same-length sound; saved word counts can include attached context.
**Root cause:** Playback used each original clip in full, and a recording start cannot know the duration of future speech.
**Fix:** Rank completed audio durations against recent recordings; estimate starts from recent median durations. SoundLength and SoundShaper share Gong Room length.json through the generated offline policy. Gongs fade early; short cues retain their pitch and attacks; previews remain full-length.
**Commit:** 0f261ed0
**Guard:** SoundLengthTests decodes the samples actually passed to playback, covers malformed policy, stereo cancellation, preview behavior and original-audio fallback. Gong Room has 79 passing silent checks for authored-word filtering, bounded counts, fades and cold/warm routing. Native full-app qualification remains a separate release gate.
---


## 2026-12-27 — Foreground tools and refused Primary downs

A nil bundle identifier alone cannot distinguish an unbundled AppKit tool
from a missing foreground app. Preserve existing ordinary-input proof only
for an active, matching bare process (regular or accessory). Never grant proof from an
activation or socket press. Unknown, login, screen saver, sleep and inactive
sessions stay closed. The normal edge log runs after admission, so its silence
cannot establish whether a blocked down arrived. Use the rate-limited refusal
log for safe desktop attempts. A listening socket only proves reachability.

A background-only AppKit fixture reported no identifier. Its bundle and
executable URLs compared unequal even though both pointed at the same file.
Compare standardized file URLs. Verify the real metadata separately from
the active-session guard. An accessory app can own the foreground without a
Dock icon. Keep the test fixture itself inactive.

## 2026-12-27 — Floating recorder and water continuity

The compact recorder owns its fill independently of the panel and the notch.
A clear panel behind black paint still looks solid. Check the native glass
against two different backgrounds in separate windows. Keep the outline and
controls above the glass and reserve space for Draw to Text temporarily.
Never save toolbar clearance as a user drag or lower every recorder behind
other floating windows. A half-black backing looks grey over light pages.
Check the floating recorder over both white and dark windows in compact
and expanded states. Ethan wants to make out symbols behind
the black backing. A heavy tint or full-panel glass hides them. Test crisp
symbol silhouettes across the centre and keep Liquid Glass inside the
rainbow at the edges. Preserve the orange Pause cue and opaque accessibility
fallbacks. Keep the backing passive, without sampling other apps.

A Codex triple click can outlive the Accessibility elements it first
reads. Never use a lazy collection with a changing Accessibility predicate
for the paragraph check. Swift may calculate inconsistent bounds when it
looks up the same index twice. Test disappearing frames and stop as soon
as the second full-width block rules out a single paragraph.

In the surf scene, check the trough and both edges in motion at sunset.
The moving foam and the painted bank need the same slope. Compare the
whole scene against the previous build with the same clock and scale.

## 2026-12-27 — A new press during the microphone tail belongs to the next recording

An accepted Stop still shows a recording until the configured audio tail ends.
Both physical edges can reach the receiver and the shortcut guard can still
discard the press. Treat a fresh Primary down in that interval as one Start,
consume its release even across a session change and reserve before releasing
the old delivery barrier. Never replay a toggle. Preserve the Stop’s original
destination and the later pending-transcript double-click gesture.

## 2026-12-27 — Check the motion of the water itself

The surfer and spray can move while both edges of the sea look still. Compare
short intervals with just the swells advancing, and test the visible strips
at the bottom and on the open sea. Keep the foam on its own swell’s clock.

## 2026-12-27 — A finished selection and capture shutdown have different owners

A capture-stopped event also occurs for cancellation. Preserve the real audio tail and let the final live selection freeze before announcing normal Primary finish. Keep target discovery out of the recorder and never use the notification to retry paste or Return.

## 2026-12-27 — Gesture colours travel with the spoken words

Use the same measured slices for colour and loudness. The live spectrum can
fade back to normal independently. Silence, a second gesture and the next
recording must never recolour earlier words. Check the wide trail and short
compact trail separately, with Reduce Motion and with several mirrors.
In History, slide the search field and cards together outside the scroll
view to preserve the visible card. An active query keeps both visible.


## 2026-12-27 — Measure waveform height inside the control row

Render the spectrum and its trail in the recorder's actual control row. A test
frame sized to the old volume bars clips taller peaks and hides the spare space.
With identical captured time, check the painted height as well as horizontal
travel on 1× and 2× displays and with Reduce Motion. Give the spectrum room
before pixel alignment. Leave the original bars and meter readings alone.

## 2026-12-27 — Check the chosen speech provider

Use the same transcription provider definitions and key store in setup and
Model Catalog. A key saved for a different service cannot unlock a voice model.
Keep the highlighted setup choice separate from the model for the next recording.
A missing choice must never route audio to an arbitrary cloud provider. Keep
retired IDs available to saved recordings and explicit selections. Exercise
provider switches with a pending check, a denied Keychain save, an offline
download and setup reopened with an existing model. Use fake keys throughout.

## 2026-12-27 — Shortcuts must report recording refusals at the point of admission

Posting Toggle to NotificationCenter was enough to return a success dialog
before the recorder had even handled the request. Start also returned success
when another capture owned the microphone. Use the registered recorder directly
for both. Let Shortcuts show the refusal, keep the menu notice silent and
throttled, and leave capture errors to the engine. Only Toggle can stop an
existing recording. Never retry a refused Start after launch or a capture change.

## 2026-12-27 — The voice trail moves in captured time

The same meter tick publishes recent loudness and the spectrum. A skipped
spectrum read must not discard captured time, and the empty slice exactly
on a boundary isn't a pause. Check the join on the narrowest scaled panel
as well as a wide one. A short overlap mustn't duplicate a syllable across
both slices. Leave the separate peak response of volume-only bars intact.

## 2026-12-27 — Recording feedback must work in silence and after relaunch

The shared meter deliberately skips unchanged readings. A highlight or screenshot
can arrive during silence, so let the existing meter tick finish a short tint and
send the final untinted frame even if no new audio arrived. Keep the outline gate
separate. On the same tick the Wand needs successive fresh levels even for a
steady tone, before the meter suppresses duplicate visuals. Only the local Receiver
needs this level. Never include audio, event details or session identity.

A successful socket write is not a recording. Until ordinary input proves a
desktop is active, a Wand down may give a hint but must never arm a future
press or open the gate. Check the current generation again before presentation.

## 2026-12-26 — Keep the sky moving between clock readings

The visible surf clock reads once a minute with two seconds of tolerance.
A three-second transition left the sun still for most of that minute. Let
Core Animation carry the sun, sky and sea through the next reading. Keep
that movement through layout passes with unchanged framing. Stop everything
when hidden or under Reduce Motion. Check consecutive dates at the same
solar height and compare visible, steering and hidden costs at matched sizes.

---

## 2026-12-26 — Verify both recording spectrum motion settings

The Mini's full preflight passed while the hosted Mac's seven card sizes all
failed the same colour assertion during decay. A forced Reduce Motion render
reproduced the missing trail at both display densities. Read the card's own
SwiftUI motion setting and compare against the same measured frame with its
earlier peaks removed. Exercise both settings on every runner regardless of
desktop preferences. The original run did not log its motion setting.

---

## 2026-12-26 — The surf can follow a personal day

The speech helper owns Bedtime and Wake up. Feed its confirmed schedule to the
visible surf clock without changing notification times. Resolve sunrise and
bedtime on their local calendar days before interpolating elapsed seconds. This
keeps the sun moving forward even when the clock repeats an hour. Check the
actual sky, water and rider together at dawn, dusk, and bedtime. A long screen
sleep near Wake up is an estimate only. Keep no timeline of computer use.

---

## 2026-12-26 — Saving a full prompt and requiring a read are separate decisions

Superseded on 2026-12-29 by the unconditional prompt read above.

The compact opening already includes the authored words. Earlier footers asked
for a file read on every turn, and the reader skill independently gave the same
instruction. Keep the full archive and one link for all message lengths. The
reader can answer a self-contained message immediately and consult the archive
for needed context or an explicit read. Test the actual footer on viewer and
Markdown paths without rewriting the speaker’s own words or old archives.

---
**Date:** 2026-12-25T00:20:49Z
**Trigger:** Sound Effects integration, overlapping recording cues and clear nights
**Symptom:** The picker forced its own dark palette. A new Start could be silenced by a previous job’s Stop. Turning off forecasts still left decorative clouds at night.
**Root cause:** Preview colours bypassed AppTheme, the player had a single retained slot and the sky painted a permanent night layer.
**Fix:** Share the app’s card surface and role colours. Keep one player per role, replace only after acceptance, fade long tails and fall back on explicit refusal. Fade decorative clouds by civil dusk. The extra glass rim was rejected on a real desktop and removed. Preserve the original rainbow geometry.
**Commit:** 5a96a3a64a4dda554a092976b900e8d4b7e2bbd0
**Guard:** Exercise both cue orders and player refusal without audible output. Inspect light and dark Sound Effects fixtures, the clear sky after a storm and the compact and expanded recorder. Playback acceptance cannot prove audibility.
---

---
**Date:** 2026-12-24T23:53:50Z
**Trigger:** Matching the Magic Wand recording light to the rainbow border
**Symptom:** An independent pulse cannot follow the visible acceleration and coasting.
**Root cause:** A recording can appear on several displays, and the raw activity speed can exceed the displayed cap.
**Fix:** Sample the one active microphone session in the engine. The local com.ethansk.voiceink.recordingOutlineSpeed.v1 notification carries only lapsPerSecond. It conveys no authority to start, stop or infer a recording. Receivers must independently know when they are recording and expire stale rates. Leave the playback and microphone ownership events independent.
**Commit:** 93177c1db040fb55079e1b0b3b2efc9bff928986
**Guard:** RecorderOutlineActivityTests compares the rate with actual phase travel in both modes and checks a single subscription, pause, resume, cancellation at accepted Stop and the idle state.
---

---
**Date:** 2026-12-24T23:48:10Z
**Trigger:** Combining local recording sounds with Gong Room
**Symptom:** A short sound and a gong can both be called N01. A bare catalogue ID cannot identify the intended preview or recording selection.
**Root cause:** The two libraries allocate identifiers independently. Gong Room also owns a shared set of stars that affects Codex sends.
**Fix:** Prefix gong IDs only inside the combined picker. Keep both strikes with that row. Write a shared star only on an explicit gong star change, and keep recording picks separate.
**Commit:** acc13146f8cc794563e974fc428a4f481eb018a5
**Guard:** GongRoomPlaybackTests.soundEffectsPlaceGongsAfterCategoriesWithoutChangingSharedStars and standaloneSoundEffectsUseTheSharedGongsWithoutAPrivateCatalogue
---


---
**Date:** 2026-12-24T22:58:37Z
**Trigger:** Changing the recorder edge or mouse-following surfer
**Symptom:** A compact recorder has an opaque black centre. The surfer snapped towards a distant pointer.
**Root cause:** A translucent window alone does not refract along a solid card. The previous two-stage steering response peaked after 71 ms.
**Fix:** Keep a clear system-glass rim outside the clipped rainbow, out of hit testing. Reserve its space during Pause. Smooth pointer changes through three time-based stages while retaining the current carve.
**Commit:** d3da93f434135331a6113a87749c8137efd668fe
**Guard:** Check the glass opening and the notch top, Reduce Transparency, and real rider paths through reversals at 30, 60 and 120 Hz.
---


---
**Date:** 2026-12-24T22:59:44Z
**Trigger:** Choosing recording sounds from a private library
**Symptom:** A favourite can suit either recording event or neither. Importing every star would play sounds the listener never picked for that event.
**Root cause:** The preview records preferences. Agent Flow owns the two sets that actually play.
**Fix:** Keep the catalogue and WAVs outside the bundle. Use My Picks copies Good start and Good end separately into the saved selection. Manual changes survive a catalogue reload. Audio and Extensions use the same picker. None, typing-only stops and the error sound retain their existing rules.
**Commit:** edfae5799795e761454b241aaa37927ede5acfe3
**Guard:** Run GongRoomPlaybackTests and GongRoomSetupTests. Reopen My Sounds from the other page and compare both ID sets with the imported tags. During a restart, a foreground app change can switch activeConfigurationId. Verify both IDs against the foreground apps and confirm modeConfigurationsV2 is unchanged before attributing a difference to normal switching.
---


---
**Date:** 2026-12-23T19:12:42Z
**Trigger:** Local weather in the surf background
**Symptom:** The same weather appeared under every sky at a given hour.
**Root cause:** Solar position determines light. It cannot supply current cloud, precipitation or wind.
**Fix:** Keep daylight independent. SurfWeatherStore shares optional Open-Meteo conditions across visible scenes. Use the time zone city as an estimate and allow a town override. Round forecast coordinates, search only on request and forget stale reports. SurfAtmosphere changes the sky and ocean without restarting the ride.
**Commit:** d10242c1cc7bb7bdb1b8599e5ca475f618e02920
**Guard:** Run SurfWeatherTests, SurfWeatherRenderingTests and SurfThemeTests with injected reports. Verify city changes, late replies, offline fallback, day and night, resized corners, still precipitation under Reduce Motion and no work when hidden.
---


---
**Date:** 2026-12-22T18:17:44Z
**Trigger:** Changing provider storage, enhancement context, mode import or recording retry
**Symptom:** Both release and local builds stored provider keys in preferences. Legacy enhancement modes could read clipboard, screen and focused text at record start.
**Root cause:** LOCAL_BUILD selected the preference-backed adapter. RecordingContextSnapshot collected background inputs independently of intentional selection capture.
**Fix:** Use the login Keychain with verified non-overwriting migration, and remove enhancement snapshot acquisition, retry, injection, switches and defaults. Retain explicit attachments and optional tools.
**Commit:** 7a95170c7e331392dbdd0d9ec5c9b82c1be5d4be
**Guard:** Run ProviderKeychainTests, importedEmailCannotRestoreAmbientContext and enhancementHasNoAmbientReadOnStartOrRetry. Verify retrieval through the signed app after removal using counts only. Test real Keychain lifecycle with disposable sample values.
---


---
**Date:** 2026-12-22T17:46:12Z
**Trigger:** Local daylight on the surf scene
**Symptom:** The same sunset was visible at noon and at night.
**Root cause:** Lighting was independent of local solar time. A fixed hour or the system appearance alone cannot reflect seasonal daylight.
**Fix:** Resolve each named zone to its representative location offline and use UTC for the solar angle. Refresh while visible and on wake or zone changes. The moon arc is decorative.
**Commit:** 881fd8af
**Guard:** SurfThemeTests cover DST, aliases, fixed offsets, polar seasons and the visibility lifecycle.
---


---
**Date:** 2026-12-22T17:46:12Z
**Trigger:** A Codex drag must not save pixels
**Symptom:** An automatic gesture capture could include neighboring content even when selected text was readable.
**Root cause:** The former opt-in launched a window crop in parallel with the text read. The saved preference could outlive the original decision.
**Fix:** Remove that capture, preference, and image callback. Keep deliberate text, manual screenshots, old saved tags and the separate Telegram fallback.
**Commit:** f99f5461
**Guard:** CodexSelectionImageTests, TelegramSelectionImageTests and RecorderTypedInputTests cover text, unavailable ranges, legacy rendering, and ordering.
---


---
**Date:** 2026-12-20T21:26:38Z
**Trigger:** Speak across highlights, typing and screenshots in one recognition run.
**Symptom:** Separate speech fragments could carry the same broad interval. A late selection image could appear after a newer screenshot.
**Root cause:** Only the first and last transcript updates survived a run. Context completion order could differ from the original gesture or file creation order.
**Fix:** Keep word counts and dates on the existing speech marker. For splits supported by observed updates, use timing_basis=transcript_updates. Mark unsupported splits or a final unstreamed tail as run_fallback. Both remain approximate and cannot prove when words were spoken. Limit late context to the speech observed by capture time and keep text and image from one drag together. Preserve edit times and typing commit order.
**Commit:** a75f30bd6b0903ec329d44631cc986716b8379e8
**Guard:** RecorderTypedInputTests.splitSpeechUsesObservedUpdatesAcrossContextAndRecovery, delayedSelectionImageStaysAheadOfNewerScreenshot, lateScreenshotUsesSaveTimeAcrossSpeechAndSelection, speechEditsRemapUpdateCountsAndKeepFinalTailBroad, productionPipelineArchivesTypedRunsWhereTheyWereCommitted.
**Verification:** A highlight can fall inside the outer bounds of two identical speech windows. Check both windows separately and compare capture times across all text selections, selection images and screenshots. Matching the saved XML to the delivered markers only checks delivery. Even in-order transcript updates can lag the recorded words. GeminiTranscribeTests.geminiLiveStylesPreserveSpeechTimingAroundLateContext (bd96b718) checks Smart and Verbatim with reversed context delivery and synthetic preview times. Use the original audio to check speech alignment.
---


---
**Date:** 2026-12-20T19:23:26Z
**Trigger:** Select text in Codex during Pause to use Ask in side chat.
**Symptom:** Agent Flow could take the keyboard back while paused, even on a triple click whose first read found no text.
**Root cause:** Pause and ordinary keyboard-only typing both set microphoneOff. Selection reads and queued focus attempts can outlast a quick Pause and Resume.
**Fix:** Carry the original Codex gesture time from LiveSelectionCapture through RecorderTypingFocus. Check actual Pause and the last resume before each automatic return. NewChatRecordingService reports pause from the active session and announces entry to Model Bar without sending selection data.
**Commit:** febf290361df92d23dc6edecbc8d8d4f09d0a25e
**Guard:** pauseIgnoresHighlightsInEveryAppButAllowsDeliberateTyping, queuedAndLateCodexReturnsCannotCrossPauseAndResume, onlyStatusReportsPauseAndOnlyOnAPausedSession and pauseSignalSurvivesImmediateResumeAndOnlyFiresOnEntry.
---


---
**Date:** 2026-12-19T20:18:19Z
**Trigger:** Spot a failed transcription at a glance in either History layout.
**Symptom:** A failed recording can have a readable draft. The first 284-point compact preview clipped the time beside the new badge.
**Root cause:** The preview and outcome are independent. A single-line timestamp had too little room beside the badge, duration and action buttons.
**Fix:** Share HistoryEntryHeading between the two layouts. Read transcriptionStatus, keep the Failed label intact and wrap the date when space runs out. Apply translucency to the card fill alone.
**Commit:** 038eb09479c72e913e0ef17e35a36508ea21f1d7
**Guard:** Check historyFailureBadgeFollowsTheSavedOutcomeEvenWithADraft and inspect the dark and light renders from historyCardsKeepFailureVisibleAcrossLayouts for both the time and status.
---


---
**Date:** 2026-12-18T23:37:54Z
**Trigger:** Changing the model menu or checking for a dictation upgrade.
**Symptom:** A recorder could show two different models without explaining which would run next.
**Root cause:** The header follows the active attempt and the checkmark follows the saved global model.
**Fix:** Label both roles. Keep the menu separate from the provider registry so earlier saved Gemini choices and Live file recovery remain resolvable.
**Commit:** 76ed1b81db6f13d3fab8d9612c4c8f3cf3f4b170
**Guard:** Check both pickers, the first native click, retry isolation, version labels and the saved legacy choice. Verify standalone transcription versions against the provider catalog.
---


---
**Date:** 2026-12-17T20:14:00Z
**Trigger:** Recording in another app used a different transcription model.
**Symptom:** A Mode-specific picker looked like a single app-wide preference.
**Cause:** The inherited Mode field overrode the global selection, including when the foreground app changed.
**Fix:** Use the global model for every new capture. Keep a started recording's model across late destination lookup. Only explicit re-transcription can replace it mid-job. Legacy Mode model fields are inert after one-time migration.
**Commit:** 4e0842f2f63cd357a9bac58e459539cde5f845af
**Guard:** Exercise conflicting app/default records, a stale settings editor, restart, and explicit retry. Keep language and delivery independent. For horizontal mouse steering, sample the current leg of the existing surfer path and leave the waves on their own clock.

---
**Date:** 2026-12-17T02:16:58Z
**Trigger:** Checking whether a recorder model selection survives a restart.
**Symptom:** A plain relaunch restored the model, but an older open Mode editor could write its earlier model back while saving an unrelated change.
**Root cause:** The draft captured the model, language and real-time setting when opened. The recorder subsequently changed the persisted Mode. Mode equality compares IDs, so equality alone could not catch the overwrite.
**Fix:** Follow saved changes for the draft's own Mode and recheck on Save. Apply model selection defaults on an explicit picker choice. Other Modes, the no-Mode default and existing captures keep their settings.
**Commit:** dd6deb4d596db64ec7cd5ce833e17374b593c718
**Guard:** A fresh-process offline reproduction using the Mode settings code retained the new choice on both paths after the fix. Check individual fields after decoding. For incident diagnosis, compare the recording-start app with the selected provider. History can label the result with the delivery Mode after a focus change.
---

---
**Date:** 2026-12-16T13:15:59Z
**Trigger:** The early report about the missing hover pointer referred to the version before the native cursor change.
**Symptom:** A second arrow appeared over the floating recorder while another app was active.
**Root cause:** We misread the timing and added a directional overlay to compensate for the background app's lack of system cursor ownership.
**Fix:** Use only the Mac's native pointer at each edge and corner. This supersedes the earlier background handle. Leave keyboard focus with the other app even if macOS keeps its standard pointer.
**Commit:** 42a1222e932951a11c322e94c7b5e091d553a846
**Guard:** On the Mac Mini, a disposable recorder panel moved under a stationary pointer. All eight active positions matched the system resize cursors. All eight inactive positions kept the system arrow. Neither pass added a view over the panel, and the foreground app was unchanged afterward.
---

---
**Date:** 2026-12-16T01:14:43Z
**Trigger:** Inspecting the last recorder card halfway through dismissal on a busy host.
**Symptom:** Run 49685448334 missed the Notch frame after a clean local run. Its longest observation gap was 328 ms during a 220 ms fade.
**Root cause:** A smooth interval before retirement cannot guarantee a sample during the fade. The window and the SwiftUI card advance separately. Holding just the window at half opacity still allowed the card to disappear. The source of the original scheduling gap is unknown.
**Fix:** For the content check, hold the native window at half opacity and cap the test transaction's removal spring at 110 ms. Keep the production interpolation, cancellation and immediate Reduce Motion checks separate. No app change.
**Commit:** 72d47f1c96c375366383d8e09ca3230a7f12c858
**Guard:** Under the same injected interruption, the original test missed the frame. Holding just the window gave zero painted samples. Holding both preserved 824 of 824 Notch samples. All seven functions and four style and motion combinations passed with the interruption and in two fresh normal runs.
---

---
**Date:** 2026-12-16T00:20:42Z
**Trigger:** Reopening a Mini recorder on a display where the user adjusted the panel.
**Symptom:** An empty recording opened as tall as the last full transcript.
**Root cause:** The Mini stack used any saved context height as the displayed height, bypassing text measurement. Side grips also saved the incidental text height.
**Fix:** Keep the saved height as the limit. Only the recording being resized fills the requested height directly. A horizontal drag preserves the existing limit or automatic sizing.
**Commit:** 1f7fad83aaff0b9408199a0698f3b6aba4531c2a
**Guard:** With the same saved geometry, the mounted panel on 626 stayed at 235 points even when empty. On 627 it measured 108, 144 and 235 points as sample text grew, then 108 on the next recording and 235 for long typed text. Its width, bottom and saved bytes stayed unchanged.
---

---
**Date:** 2026-12-15T22:16:04Z
**Trigger:** Checking the recorder border before a real-time context pulse.
**Symptom:** Hosted run 49649524239 stopped at baselineDidNotPaint before it saved a frame.
**Root cause:** A cold first bitmap can use the whole two-second wait before SwiftUI has had a chance to draw. This reproduces the symptom, though the original hosted delay remains unknown.
**Fix:** Mount the leaf first and let SwiftUI run before sampling. Stop the single-image scan at 101 lit pixels. Save the last failed frame and log its panel, sample count and mount time. Keep the actual pulse timing and comparisons unchanged.
**Commit:** a9bb5a0f955afb5fb085d85246f9efd6b7c23acf
**Guard:** With a 2.15-second cold draw the previous check missed a panel that then painted. The revised check passed under the same delay, rejected a blank panel and passed the real-clock test. Both named Xcode results passed. The experiment's text check omitted the suite count, so the wrapper reported failure.
---

---
**Date:** 2026-12-15T18:41:54Z
**Trigger:** Testing the last recorder card on a busy app host.
**Symptom:** The Mini recorder fade test missed its required intermediate window opacity despite a visible initial bitmap.
**Root cause:** The bitmap establishes content but not scheduling. In the controlled burst the test observed 1 and then 0 after 343 ms. The cause of the original 106 ms sampling gap was not established.
**Fix:** Wait for one well-sampled interval before retiring the synthetic session. At the two-second limit run the strict test anyway. Keep the production fade, pixel comparison and completion checks unchanged.
**Commit:** 6269617e2ca25085c6734f313b420e95acd8c984
**Guard:** Both isolated runs passed with a single delay outside the measurement. Under identical bursts only the settled fixture passed all seven functions, observing 47.5% opacity and retained Mini content.
---


---
**Date:** 2026-12-15T18:03:24Z
**Trigger:** Changing the main sidebar heading, its icon or the preview control.
**Symptom:** The app icon and preview button fit but the visible sidebar title read “Ag…” in both appearances. Navigation and animation checks passed.
**Root cause:** A separately sized wave view occupied the expected width while SwiftUI compressed the text in the same stack.
**Fix:** Let the full name set its own size and overlay the moving underline in the bottom padding. Keep the icon, title and preview control within the sidebar.
**Commit:** 89698e1555bda82c9b6db4103116c1966a79ebcf
**Guard:** Check the intrinsic size and examine the actual title at 760, 855 and 1140 points in light and dark mode. The width of the decorative line alone says nothing about the visible label.
---


---
**Date:** 2026-12-15T17:13:51Z
**Trigger:** Changing floating transcript layout, scrolling or panel gestures.
**Symptom:** After stretching the floating recorder, a double click could miss a short transcript even though the scrolling test passed.
**Root cause:** The drag surface occupied the text inside the scroll document. The rest of the visible preview hit the scroll container.
**Fix:** Fill the read-only viewport without covering the editor. On the second mouse-up reuse placement reset only if the press did not become a drag.
**Commit:** 2c4fee6de9dbe3ae8389f6f01b15661a4c532e63
**Guard:** At 50%, 85% and 100% resize then move the panel. Exercise two clicks on text and on empty preview space. Check default sizing, stored placement, draft and session. Keep coverage for long scrolling documents and second-press drags.
---


---
**Date:** 2026-12-15T15:56:26Z
**Trigger:** The recorder resized, but the pointer appeared unchanged over its border.
**Symptom:** On an isolated desktop with another app active the system kept its arrow over all eight resize regions.
**Root cause:** A background NSCursor.current reported the requested shape even though macOS was displaying another app’s cursor.
**Fix:** Keep AppKit cursor updates for the active app and show a temporary directional handle on hover in the background. Preserve keyboard focus and the existing drag geometry.
**Commit:** 7de02117edd275515e8f294b0eea12af06c7971a
**Guard:** Move the test panel under a stationary pointer. Compare the actual foreground cursor and rendered background handle at all edges and corners. Require exactly one hint, no intercepted clicks and cleanup on exit and drag.
---


---
**Date:** 2026-12-12T21:01:41Z
**Trigger:** A recording could end just after Start or while working with another card.
**Symptom:** A second down 28 ms after Start arrived after the initiating up. Its up at 133 ms acted as Stop during microphone startup.
**Root cause:** Start de-duplication depended on a held cycle. It expired at key-up. Separately, the main card X, a shortcut interruption and the Hide intent could reach global cancellation.
**Fix:** Keep the bounded Start timestamp across release. Bind the X and configured Cancel key to a card, protect accepted starts from typing, and make Hide presentation-only. Re-present a lost startup panel for its owner and use recoverable History if that fails.
**Commit:** See the build 615 recording protection change.
**Guard:** Replay down/up/down/up across all three sources and test deliberate presses at the boundary. Exercise an older card retiring over a live session. Host replay establishes consumer behavior only, without identifying physical intent or proving the device.
---

---
**Date:** 2026-12-12T19:41:15Z
**Trigger:** Investigating a long wait after a Gemini Smart preview and an accepted Stop.
**Symptom:** All chunks sent locally, then the Gemini live session ended without a final. Completed-file recovery began 8.803 seconds after the terminal error.
**Root cause:** In build 614, GeminiStreamingProvider.receiveLoop exits on error. StreamingTranscriptionService records provider failure while committing but only the committed event wakes waitForFinalCommit. The remaining 10-second timeout runs before the completeness check rejects the result.
**Fix:** Diagnosis only at the cited revision. Separate idle time after a terminal error from the duration of the recovery request. The exact reason for the live closure was unavailable.
**Commit:** 9ec132aca93b56e55439066e4e73bfe7b9c7fd30
**Guard:** Correlate the same file from capture to fallback. Check errors before and after commit separately. A partial preview cannot substitute for an authoritative final, including deliberate Smart deletions.
---


---
**Date:** 2026-12-10T22:54:42Z
**Trigger:** Ethan corrected the missing Gemini Transcribe Live1 option and requested preferred models first in both dropdowns.
**Symptom:** The recorder model menu exposed older general Gemini choices but omitted the newly requested dedicated Transcribe adapter.
**Root cause:** The stable picker and the held provider adapter were separate branches; enumerating only the stable catalogue could not expose the new model.
**Fix:** Build611 integrates the dedicated Gemini Live/file Smart/Verbatim adapter. One presentation-only modelsForSelection order puts Smart Live first and GPT Live second in the recorder and Mode dropdowns. The shared Mode draft preserves the explicit English UK hint.
**Commit:** 0a631eb747ad1abd554c8f0b519bf51df938b83d
**Guard:** 88 named focused tests passed via the canonical Xcode action. The first-opening native popover renders preferred rows in order and a real row click preserves the captured Mode while another becomes active. Registry fallback order, frozen capture, Smart empty finals and Primary/Next/HUD-only guards remain covered.
---


---
**Date:** 2026-12-10T20:20:47Z
**Trigger:** Ethan requested multiline floating errors and a paused dismissal countdown while hovering.
**Symptom:** Floating errors clipped long messages and their dismissal timer continued while the pointer was over them.
**Root cause:** The error view capped text at two lines and owned a progress timer independent of the manager dismissal timer. Pausing only the view would leave expiry running.
**Fix:** Use one monotonic remaining-time budget for both the existing panel dismissal and progress bar. Error text grows vertically. Hover pauses errors and leaving resumes the remainder; retain an initial hover received before timer start and invalidate replaced presentations.
**Commit:** f2c4bbe1
**Guard:** NotificationCountdownTests covers long/repeated/initial hover, expiry exactly once, replaced and persistent presentations, plus an actual 380pt native multiline renderer. Keep notification replacement/retry/copy, persistent quit, recorder placement and mandatory Primary/Next/HUD-only guards. Native fixture and budget tests do not establish physical pointer acceptance.
---



## 2026-12-24 — Gong Room recording sounds

**Problem** A preloaded strike can go stale when someone changes stars in another app.
**Fix** Keep the current library and recheck its star list on the audio queue. Leave the sound preferences and the captured-audio check in SoundManager. A missing star list selects the starter set and an explicit empty list means silence. The signed app ships audio only, derived from Gong Room with scripts/vendor-gong-room.py. Keep private choices outside the replaceable sound directory.
**Commit** 2f259e7b4bbdfa1b69d9a72d6e4cc1e0a9d0dcd0
**Guard** GongRoomSetupTests installed the packaged library in a disposable home, changed the stars after preloading, repaired a missing WAV with the star intact, and verified silence after the last star was cleared. Check both archives and catalogue against the app resources with every pack refresh.

---

## 2026-12-10 — A short Gemini smoke test did not qualify sustained dictation

Build608 connected and completed short synthetic tests and an initial natural
recording, but later real recordings lost the live connection and received
HTTP503 from completed-audio recovery. Preserve the WAV and local draft; these
failures do not justify returning a truncated live result or discarding audio.
A bounded43.5625s failed WAV replay through the restored GPT Live model returned
two completed sections covering the whole recording. The provider errors are
confirmed; a Google-wide outage or a client-free root cause is not established.

Ethan requested GPT Live immediately and Gemini only after confidence is earned.
He explicitly approved a closed-app settings restore because the desktop mouse
tool was unavailable and the hover-only Mode edit controls could not be used
without his cursor. Only the seven Mode model/language/realtime fields changed;
History, audio, keys, other Mode fields and the cleared shortcut were preserved.
The exact approval is in chat01a26121-2797-7441-8faa-0ff9c5f5cf0c. This is scoped
rollback approval, not standing permission for direct preference writes.
The floating-error fix proceeds separately from the stable main revision.


## 2026-12-10 — Gemini Smart finals can replace or deliberately remove speech

The dedicated `gemini-transcribe-live-1` protocol uses cumulative Smart output,
literal interim previews, and `generationComplete` as well as `turnComplete`.
An acknowledged final with no `inputTranscription.text` is valid empty output;
completed-audio silence can return `status: completed`, no `steps`, and zero
output tokens. Preserve those observed shapes in the sanitized fixture. Do not
retry an acknowledged Smart deletion or recreate its superseded HUD/recovery
draft. Missing acknowledgement, dropped audio and provider failure still recover
from the complete WAV through the matching completed-audio style.

Keep language support specific to the dedicated speech choices: general Gemini
models retain their existing policy, while `en` becomes the explicit `en-GB`
hint for dedicated speech. Freeze the full Vocabulary per recording separately
from OpenAI's keyword shortlist. Each live recording starts with no source text;
spoken edits cannot reach earlier recordings, selected text, typing or files.
[The integration contract](GEMINI_TRANSCRIBE.md) owns the detailed behavior.

Source `f082776e` passed 66 named focused tests through Xcode's canonical action
on the Mini, including the mandatory Primary/Next delivery guards. Its separate
Release build was Developer ID signed and installed as build608. Native Mode
pickers saved Smart/en-GB, and a natural installed recording connected in400ms
and returned its final504ms after Stop with no dropped chunks. These are one-run
observations, not an accuracy or physical acceptance guarantee. Public release
remains separate: the Mini had Xcode26.4.1 while the hosted workflow pins26.3,
so the required matching-toolchain full preflight was not claimed or bypassed.

## 2026-12-10 — Local preflight must address a recurring hosted mechanism

The same real-clock outline function failed native release runs48151498940,
48216130954 and48554686387 despite local passes. Do not treat one later green
rerun as proof that the recurring mechanism is repaired. The render-priming and
off-window analysis correction passed six fixed canonical local actions, the full
1222-function local gate and hosted48563337942; the hosted no-paste samples at
167.33ms/316.28ms both retained red. Preserve the real durations and pixel guards.

Ethan asked to prevent avoidable failure emails. `RELEASING.md` now names the
existing signing-free local command and links the shared recurrence procedure;
the project learnings skill points to that one owner. Documentation-only workflow
maintenance does not need another app release or reinstall. Check trigger filters
and immutable release identity before pushing. Independent hosted qualification
and honest failure reporting remain required.

---
**Date:** 2026-12-10T13:53:54Z
**Trigger:** Public release preflight and short native-clock visual fixtures
**Symptom:** Hosted607 outline fixture sampled rainbow first and red second under Reduce Motion
**Root cause:** Run48554686387 failed only the no-paste real-clock outline case: first frame176.376ms had zero difference from rainbow; second548.920ms was red. The fixture performed native baseline snapshots and synchronous per-pixel comparisons inside the unchanged0.6s window, and its first measured cache render could precede the changed leaf task.
**Fix:** Test-only c1d4f80e primes the changed leaf render before the existing allowance, caches the static Reduce Motion baseline before the pulse, and evaluates frozen image comparisons after both timed captures. Animated baselines remain moment-matched. Production source,100ms/120ms samples,edge thresholds and still duration are unchanged; repeated and complete canonical qualification is required before another hosted release.
**Commit:** c1d4f80e
**Guard:** Retain the failed source/run/PNG/log evidence; do not hide the failure, add production waits, extend the hold or credit the old green Mini run as hosted proof.
---


---
**Date:** 2026-12-10T12:57:21Z
**Trigger:** Ethan10Dec: floating changes should not change the audio permanently; System Default should be first and follow whatever system default; same dropdown as the app.
**Symptom:** A floating microphone choice persisted outside Priority Order and the recording menu omitted System Default.
**Root cause:** The HUD confirmation called rememberRecordingInputDevice, which wrote the saved custom mode and UID for non-priority input modes.
**Fix:** Keep every confirmed HUD choice capture-local, preserve the saved app mode/device/priorities, follow System Default through the existing route listener, and compose Settings and HUD from the same native menu.
**Commit:** f1bc19a1f294e6637f03963886517b5af7fef740
**Guard:** RecorderInputDeviceTests covers every saved mode, next-recording restoration, saved UID re-enumeration, dynamic default resolution, unchanged preferences, menu ordering and stale capture completion. Native fixture, install and actual hardware acceptance remain separate.
---


## 2026-12-10 — Direct recording Voice shortcuts supersede UI-state admission

Ethan explicitly requested configured Codex shortcuts without Accessibility
preflight/readback checks. The captured605 recording at00:59:17.989 reached Stop
before its seven Start checks admitted a microphone post; microphone_attempted_at
remained unavailable. Stop then spent14.6s behind an unconfirmed-toggle guard.
The605 recording-start-only integration inherited byte-identical Voice-control
sources from604; the readable-state prerequisite was introduced in9c8338ed on
28November, rather than newly added by605.

Production recording Start/Stop now uses one native call snapshot, direct
configured channel posts and recording-owned inverses. No UI state or exposure
read precedes or confirms dispatch. Keep the accepted300ms command spacing,
permit cancellation at the event boundary, overlapping-owner inheritance,
exact native call identity and last-owner restoration. Log Sent/unverified;
these toggles cannot infer prior or final manual mute state. Historical
state-reading guidance is superseded in the owning Voice-control reference.
Offline tests cover unreadable/pre-muted UI, absent running-input flag, overlap,
duplicate/rapid Stop, replacement/ended call, refusal without retry, spacing and
actual recording event metadata. Source parse/diff checks passed; native execution
and installation are separately qualified before claiming the repair installed.


## 2026-12-10 — Opus replacement for the rejected surfer carve

Ethan rejected the earlier nested CSS carve and scheduled a Fable/Opus-authored
redo. Claude Opus 5.5 replaced that motion completely: one frame clock drives the
front swell and surfer together, the foam's 44px crest-to-trough curve sets board
height, and slope/face speed drive banking, crouch and spray. The ride now wraps
inside a centred whole-wave band with a short fade; the initial padded span left
the rider offscreen too long on phones and was corrected by Opus before publishing.
Do not restore the removed `.surfer-carve` wrapper, CSS rider keyframes or `--ride-*`
sizing: `script.js` now owns the front wave and rider. CSS still owns the distant
swells. Pause, saved choice, offscreen rest and tab visibility stop the frame loop
without advancing its clock; no-JS/Reduce Motion retain the CSS still pose.

Chrome desktop and narrow screenshots were inspected. Automated real-page probes
at 1440/390/320px measured about 41px of vertical movement, no page overflow or
console errors, and at most 0.4s fully offscreen in the sampled ten-second rides.
Pause, reload persistence, keyboard resume, offscreen rest, reduced motion and
JavaScript-disabled stillness passed. Visible text and original SVG artwork were
preserved. Safari, Firefox and a physical phone were not tested. Website only;
no native build, install or promo-video change.

## 2026-12-10 — Surfer carves across the wave face

Ethan found the wave-locked horizontal glide too static and explicitly requested
Fable to make the surfer climb and dip. The outer ride still shares the front
wave's 480px/8s translation, while an inner `.surfer-carve` follows its local
curve (90px either way, about 24px vertically). Separate bank, rider and spray
animations share the 8s cycle. Keep the inner HTML/SVG groups with these CSS
animations: CSS alone does not animate absent groups. Edge-wrap sizing includes
the carve's 90px excursion. Existing pause/offscreen guards freeze every layer.
Desktop and 390px in-app browser checks confirmed movement, no horizontal
page overflow, pause held, saved pause after reload, and keyboard resume.
Fable authored the CSS; GPT-6.1 Sol completed the markup/wrap sizing after the
Fable run was stopped at Ethan's request. No native app or promo-video change.

## 2026-12-10 — Beach and surf website theme

Ethan asked for the website to be beach and surf themed, "with fable". Claude Fable 5.2
authored this redesign at that explicit request; the standing Opus-only website authorship
rule in `AGENTS.md` is otherwise unchanged. All copy, sections, the demo's words and timing,
the recorder pictures and the promo video are as before. The promo video was not re-rendered,
so its frames keep the earlier wallpaper.

The scenery is one `aria-hidden` element, `.sea`, inside the demo figure: sky, sun, three
swell strips, open water, the icon's surfer and the shoreline. Three layout facts were each
observed breaking before they were fixed:

- `.sea` is a grid item of `.demo` at `z-index: -1`, so it paints behind the header and
  headline too. No element between it and the page root may create a stacking context.
- Because `.sea` occupies the demo's cells, every demo part needs an explicit `grid-column`
  and `grid-row`. Left to automatic placement, the panes moved to a second column on phones
  and the caption collapsed to zero width. The single column must be `minmax(0, 1fr)`, or
  the 100vw-wide sea stretches the track and the page scrolls sideways.
- The wide layout centres the demo's parts vertically, so `.sea` needs `align-self: stretch`
  to fill its row.

The surfer stays on the wave because its ride and the front swell share one speed (480px per
8s) and the ride's start and length are whole waves. A probe measured the board 120px ahead
of a crest (a quarter wave) at every sample, at 1440px and 390px widths, while moving, after
Pause, after Play and after reload. Waves move only under `.waves-on`, which `script.js` adds
only without Reduce Motion; the Pause waves button and its remembered choice, keyboard use,
resting while off screen, the still Reduce Motion picture and the no-JavaScript picture were
each checked. Keep both button labels in `index.html`.

The share card's backdrop and header colours follow the theme. Render
`docs/assets/social-card.svg` to the 1200×630 PNG with headless Chromium, view it, and set
both `social-card.png?v=` values in `index.html` to the first 12 characters of the PNG's
SHA-256.

Verification was headless Chromium screenshots at 1440, 1024, 768, 390 and 320px wide, with
no console errors and no sideways scrolling, plus the 404 page. Safari and Firefox were not
run. Website-only pushes under `docs/` do not start the app release workflow.

## 2026-12-09 — Normalize UUID token spelling across Chrome and Swift

The first controlled H Chat Zoom inspect succeeded, then its immediate set was
refused before writing as binding-unavailable. Chrome creates lowercase UUIDs;
Swift UUID.uuidString returns uppercase. The worker's literal Map key therefore
lost the same token during that roundtrip. Digits-only fixture UUIDs concealed it.

Normalize only the UUID binding key on insert, lookup and consumption. Keep the
opaque token, original native proof, exact target/generation and2500ms expiry;
never create a replacement observation or replay a write. Alphabetic UUIDs now
cover the actual Swift spelling, successor use and case-varied replay refusal.
The old source failed that exact case; the correction passed26 Zoom checks,
the real worker port fixture and the complete companion Mini packet. Actual
controlled browser effect is separate from isolated and Reload qualification.

## 2026-12-09 — Keep cross-process boundary cases on one fixture clock

The extra downloaded Bridge26 worker check rejected its last disconnected-menu
case as stale, although the same source passed on Mini and the hosted runner.
That fixture issued all91 native cases against real elapsed time, so unrelated
execution time could consume the production2500ms request budget. The exact
original scheduling delay was not retained.

Use one controlled clock at the copied native clock boundary and the isolated
worker VM. Preserve the production freshness implementation, expired/future
cases, exact original deadline and duplicate rejection. The corrected fixture
passed all14 actions and77 invalid/unavailable envelopes against the actual
downloaded worker, plus an expired direct-worker rewind with no seek. This is a
test-only correction; installed and public26 runtime bytes are unchanged.

---
**Date:** 2026-12-09T03:51:39Z
**Trigger:** Already-authorized H Chat tab Zoom integration exposed the native rewind probe mismatch.
**Symptom:** H Chat rewind availability probes were refused by standalone Bridge25 before the worker.
**Root cause:** The public typed action contract omitted rewindStatus, seekStatus and fixed/custom rewind although the accepted personal worker supported them.
**Fix:** Bridge26 restores only the typed rewind relay and actual moved-distance reply, preserving public rejection/expiry checks and the accepted personal media worker. The public package includes the rewind module.
**Commit:** 53c2891c
**Guard:** Actual menu-to-host framing-to-worker covers all14 actions and77 invalid/unavailable envelopes; the actual content listener covers fixed/custom distances, pause/play preservation, ranges and expiry. Full companion and83-file snapshot checks passed. Local install and live effects remain separate.
---


## 2026-12-08 — Extend local Voice recovery without extending paired replies

The five-second Start/Stop policy can finish while the same call's controls or
posted-command labels are still unavailable. Local recovery now allows twenty
checks within fifteen seconds, preserving the first ten checks and adding only
one-second background continuations. It still ends immediately on confirmed
state or supersession and never delays capture, Stop or final delivery.

Keep the original ten-check/five-second paired budget: existing peer transports
have a seven-second socket and ten-second process limit. A first paired acquire
joining a local hold acknowledges `joiningLocalHold` promptly, while the ledger,
serialized join and permit retain ownership. Admission is not mute confirmation.
Final release/expiry can cancel that join without waiting for local recovery.

Neither window expiry nor a contrary label clears an outstanding toggle. A fresh
matching state or replacement call is still required before another command.
Virtual-time cases cover controls/labels beyond five seconds, both paired release
orders, delayed confirmation, late cancellation, unchanged paired bounds and an
AX read crossing the local deadline. Source and fixtures do not prove live audio.

## 2026-12-07 — Hand Codex click focus to one owner without dropping Claude

The maintained Focus Inspector and the live M4 launch source matched before
this change. Codex plain/highlight clicks and exact-input restoration on app
return share its listener and worker with Claude plain-click focus. Stopping
that whole helper would remove Claude too. The explicit `--no-codex-focus`
launch argument now skips both new and queued Codex requests before any pane
read or focus write, while preserving Claude, saved Pause/focus choices and
Agent Flow's existing recording/typing notifications. Runtime status exposes
`codex_focus_enabled`; a plist alone is not running-state proof.

All 227 helper fixtures passed on the Mini with `/usr/bin/python3`, including
the explicit ownership split, queued-work rejection and continued Claude
focus. Homebrew Python lacked AppKit on that worker; a second wrapper result
misread a printed newline even though unittest passed. The corrected named
output check and full suite passed in Fleet job
`20261207-170008-agent-flow-codex-focus-handoff-test-f96c2a`.

Preparation does not complete the migration. The live helper remains enabled
until Model Bar's replacement passes its own acceptance and its owner requests
the coordinated cutover. Retire the old process normally, start one helper with
the explicit flag, verify fresh status, then enable Model Bar. Preserve any
saved opt-out. No helper, LaunchAgent or saved preference was found on the M1,
so there is no inherited helper opt-in to copy there. Primary's ordinary paste
and single Enter, queue targeting and installed Agent Flow are outside this
helper-only change.

The coordinated M4 helper cutover subsequently completed after a fresh
Agent Flow ready reply at its final action boundary. The old helper exited
normally; the new helper confirmed Codex disabled, one healthy shared worker,
unchanged saved choices and foreground, with the same native Agent Flow
process. Model Bar's installation and actual pane-click acceptance remain
owned by its separate migration; helper health alone does not prove a click.

## 2026-12-07 — VS Code startup snapshots have an integer-millisecond clock

Agent Flow 601 missed two real VS Code startup selections while a fresh
highlight reached the Better Git bridge in the same session. Those logs do
not identify the exact predicate that failed. The installed companion uses
JavaScript Date.now() for its fresh snapshot, while the native request sent a
fractional millisecond. A direct fixture of the production Swift validator
rejected a genuine snapshot from the same tick.

Build 602 compares the request at the companion's whole-millisecond
resolution. A reply from the preceding tick still fails, as do incorrect
nonce, PID, surface or capture intent. The current selection remains a
one-shot read of the source app at start. The typing-focus ordering, delays,
live gesture checks and Primary paste/Enter are unchanged.

## 2026-12-07 — Restore the exact pre-experiment Primary delivery

Ethan rejected the repeated-Enter experiment after reporting that Return sometimes
outlined the pane rather than submitting. He requested the exact behavior from a
few days earlier. Both current delivery files before the experiment are identical
to the December 3 checkpoint `0dc6826c`. Build 601 restores those two files and
the original keyboard guard tests byte-for-byte: one current-input paste, the
existing 500 ms allowance, and one configured key. The old normal path neither
finds nor focuses a recipient input; Accessibility permission authorizes its
keyboard events. Mode resolution and separate context/Next helpers may still
read Accessibility outside that path. The pane-outline cause is unproved, so
this rollback does not claim to repair a separate focus helper.


---
**Date:** 2026-12-07T12:54:35Z
**Trigger:** Ethan reported the feature missing while looking at Settings on 2026-12-07.
**Symptom:** Quiet hours were missing from Ethan’s Agent Flow Settings although an earlier result claimed they were available.
**Root cause:** The controls were built and installed as a separate Codex Speech app, so the actual Settings page Ethan used was unchanged.
**Fix:** Embed Opus’s controls at the top of Agent Flow Settings; keep the shared Python helper as the only schedule owner and the Swift UI as one editable original in Agent Flow.
**Commit:** df0813e537bf17a5d416b8276a1fa4daef8763e6
**Guard:** Build 598 installed with matching Developer ID, persistent canonical PID and readiness; 47 native checks passed; actual Settings controls, editable wake-up, equal-time rejection and restored 02:00–11:00 verified. Ethan confirmed Bedtime was visible.
---


## 2026-12-07 — Keep the old paste and use ordinary Codex Enter follow-ups

Ethan explicitly asked again for a few spaced Enter presses after learning
that Codex can enqueue duplicates during slow preparation. Build 599 retains
the original 500 ms first-key allowance for Primary. Plain Enter beginning
in foreground Codex can get up to two extra presses, 45 ms apart. These
presses own no editor and stop on a changed process, a pointer-down, recorder
focus, a superseding recording, or the short deadline. Paste-only, modified
keys, other apps and saved Next do not use the follow-ups.

The 46-test Mini selection includes balanced key events and cancellation after
the first gap. The user reported normal typing again on 598 before the 599
change. Native focus receipts alone cannot identify a keyboard recipient or
the source of duplicated letters.

A natural send on 599 in Ethan's actual Codex workspace posted the old first
Enter without entering the follow-up path. AppKit's current process, bundle
URL, and bundle identifier showed the workspace was running inside
ChatGPT.app, not Codex.app. Build 600 uses the existing shared
com.openai.codex bundle identity. A passing keyboard sequence fixture alone
does not establish that the installed desktop shell is admitted.

## 2026-12-07 — Draft verification stopped Primary before Send

Installed build 596 pasted twice into Codex and then reported
`send=draftUnverified` at the pre-action gate added by 911ac391. Neither Send
nor Enter was issued. That log groups composer identity, draft readback, input
events, and text equality, so it cannot attribute the individual failures.
The original Swift matcher reproduced refusals for an otherwise exact paste
into an existing non-owned draft and for differing line-break representation.

Build 597 restores the old system-focused Primary route, with one configured
Enter after the existing 500 ms allowance, existing queue and cancellation
behavior, and no app-specific draft gate. The exact-source Mini gate passed
44 tests. This is distinct from build 590's earlier Enter dispatch that Codex
did not accept and Ethan resolved with manual Enter.

## 2026-12-06 — A stale Voice label cannot authorize a second toggle

Ethan saw mute, unmute, then mute within one Start. The running build posted
three toggles for each channel. The second posts were already more than one
second after the first. The prior 500 ms settle and two contrary reads still
allowed a stale label to trigger another toggle.

The installed app only exposes channel toggle shortcuts. Track one unconfirmed
post per channel and exact call. A reversed or unreadable label keeps it pending.
A matching label settles the post, and a proven replacement call starts fresh.
A genuine transport refusal before dispatch can retry inside the existing
window. If dispatch occurs but the shortcut is swallowed, remain unconfirmed
and skip another automatic toggle on that call until matching readback arrives.
The 5 s bound still limits active checking. A pending marker is passive across
boundaries and gives no authority to restore a user-owned choice.

## 2026-12-06 — Queue local Voice at accepted recording boundaries

Ethan requested the local Codex Voice mute as the first capture work at Start
and the owned restore as the first work when Stop is accepted. After microphone
admission, reserve the Voice lease before HUD, audio setup and recording journal
work. Typing-only and unaccepted starts have no Voice lease. On Stop or an
accepted startup Cancel, retire that exact generation before the recording tail
or cleanup. Preserve the configured real tail and paired-Mac suppression through
the actual hardware cutoff. The local Voice mic can open during the tail, so
the user's immediate speech may go to both local apps. Keep the speaker-first,
300 ms shortcut spacing and exact-call/ownership checks. Restore does not wait
for WAV finalization or for a previous Voice read to become successful.

A cold first capture can find the correct live call and successfully send
shortcuts without confirming either control. Installed 590 showed that path
followed by an immediate second capture with both readbacks confirmed for the
same call. Distinguish it from initially unavailable controls after switching
apps. Neither case warrants blind toggles or taking focus from the destination.
The short check sequence may follow the bound call through an unknown read.
Known termination, replacement or a newer recording boundary ends that attempt.

Privacy-safe diagnostics separate accepted Start/Stop, actual PCM receipts,
shortcut dispatch and control readback. A posted key is not native audio
confirmation. The final hardware timestamp and the Voice result can arrive
in either order and still produce exactly one stopped record.

## 2026-12-15 — Loading and recording have separate speed choices

The recording setting determines the outline colour and visible speed at Stop.
Using the raw accumulated charge here can make a long capped recording jump
straight to an extreme loading speed. Carry the displayed speed across the
reversal, then use Loading Crazy Mode for the transcription curve. A missing
loading choice defaults to on. An older backup leaves the current choice alone.

Exercise both native checkboxes with the other switch off and check all four
combinations across the same Stop timestamp. Compare small time steps against
the speed curve. Two arbitrary frames can coincide at high speeds.

## 2026-12-15 — Verify the size of the moving scene

A sidebar scene can pass animation, navigation and colour checks while most of
the app looks still. The main window owns one scene behind both columns. Compare
its actual frame with the full content bounds, check a dense History and a short
one, and watch the board through a change of page. Exercise Reduce Motion during
a turn and order the window out and back twice to catch animations left running.

Scroll Settings and Audio partway down. A transparent safe-area inset allows
form rows underneath the fixed title. Keep the header outside the scroll view
so it can stay transparent without other text showing through.

## 2026-12-14 — Faster rainbow with Crazy Mode off

The capped recorder outline now travels at most two laps per second in either
direction. At the five-second baseline that is 10×. Loading from rest reaches
that limit after about 2.31 seconds, so two seconds still falls on the original
curve. Test the visible distance over 125 ms during sustained input and after
reversing into transcription. Crazy Mode on still uses the original motion.

## 2026-12-06 — Crazy Mode preserves the original motion, with a separate speed limit

Ethan named the uncapped recorder-outline animation Crazy Mode and asked to turn
it off on his Mac. The Interface checkbox persists with the other settings.
Missing preferences retain the original animation. Older backups omit the
choice without replacing the current setting.

Off integrates a ceiling of 6× the five-second outline baseline. It applies
after the existing input or transcription speed is calculated, including
momentum carried into transcription. Clipping phase would instead freeze or
jump the colours. The cap retains ordinary slow motion, coasting, the loading
direction, the existing visual clock and static Reduce Motion.

The final Mini Xcode test action passed 191 tests, including a real AppKit click
on the shared SwiftUI checkbox, changes in the rendered outline, and persistence
in an isolated defaults suite. The first fixture's raw accessibility lookup
could not see that hosted control, so the passing test uses the existing native
click fixture.

## 2026-12-06 — Posting Enter did not submit the current Codex draft

Installed build 590 logged a Primary paste and one HID Enter. Codex logged the
matching user message 13.6 seconds later, and Ethan confirmed he pressed Enter
manually. Transport dispatch did not establish acceptance. The incident did not
record which control owned system focus at the automated key boundary.

For a supported, already-foreground Codex composer, build 593 proves the local
chat, window, editor and complete draft before using the same composer's native
Send or Queue control once. The renderer handles both through its submit action.
An appended matching Codex user message is separate evidence of acceptance.
Missing evidence, a changed draft or a replaced composer never triggers another
action. This exception preserves the usual system-focused Primary paste, paste-only
and both saved Next routes.

The exact Mini gate ran 137 named tests and built the universal candidate. The
test runner needs the trailing parentheses in individual Swift Testing selectors.
A build with 126 passing tests was rejected when the requested functions were
absent. Build 593 is signed and staged. Live Claude Code Desktop acceptance and
activation on the primary Mac remain pending.

## 2026-12-06 — An inconclusive Codex Voice call lookup can recover during recording Start

A Voice call can still be active with no running Core Audio input. The fresh
ledger read now distinguishes a successful zero-call result from failures and
multiple active candidates. Only the inconclusive case uses the existing bounded
Start rechecks without a running input. A unique call and readable live controls
still have to authorize each action. The capture path does not wait for this work.
If identity stays inconclusive at an owned Stop, report it as unreadable. A
missing identity alone cannot prove the original call ended or changed. The
paired transport already allows 7 seconds of socket idle and 10 seconds of
process time for the existing 5-second resolution deadline.

Mini Xcode checks exercised the actual coordinator with two inconclusive reads before
a call was proven, no unique call through the full budget, and confirmed absence.
The first case muted and restored only the same call. The other cases posted no keys.
A separate installed-590 incident already detected the call and posted both shortcut
types without confirming both resulting states. The identity fix does not account for
that dispatch/effect failure.

## 2026-12-05 — Paired Voice mute defaults to ready Agent Bridge peers

Build 589 distinguishes absent configuration from stored overrides. An absent
recipient list uses the existing Agent Bridge pairing directory. A stored list or
legacy string keeps its scope, an empty list stops outgoing requests, and a stored
receiver false still disables incoming leases. The default receiver requires a
usable pairing. No preference migration writes or Agent Bridge settings are needed.

Automatic discovery reads a bounded readiness response over the established paired
transport. A per-launch receiver ID deduplicates aliases and binds automatic leases
to the instance that reported readiness. Earlier receivers cannot apply the new
automatic request format. Explicit routes still use the established format. A
late readiness result has no acquire authority once its source capture ends.

The Mini passed 133 tests across 14 focused suites on the final native source.
The tests cover absent and legacy settings, explicit opt-outs, pairing alias and
endpoint spelling, unreachable and old receivers, a readiness result after Stop,
and matching receiver identity and readiness at the private socket.

After the signed update, read-only automatic discovery found exactly one ready
receiver from each MacBook, and the same probe excluded the reachable build 588
receiver before the update. Both explicit device configurations were preserved.
An ordinary M4 Max recording after the update produced matching acquire, renew,
and release receipts. The M1 Max verified both Voice channels muted and restored.

## 2026-12-05 — Separate Agent Bridge and Agent Flow Bridge artwork

The installed Agent Flow Bridge 0.3.4 app icon and Chrome extension artwork
already showed the Bay Day bridge and surfer. Only its menu template was the
plain Golden Gate span. Use the public companion's artwork as the source of
truth. Build 22 restores the exact 18-point bridge-and-surfer template from
`b1c2bf07`; the app icon and Chrome artwork keep the same bytes. The separate
Agent Bridge menu app owns the plain span from `7de80ecf`.

## 2026-12-05 — Paired recording holds share microphone and speaker ownership

Build 491's recording-time Agent Bridge route and H Chat's duplicate-call
resolution are separate. The former held the recipient microphone; it never
ended a Voice call. Build 588 extends the existing receiver to both channels
using the local bounded state checks. The source retains its background SSH
delivery and one lease per capture interval. The optional speaker confirmation
in a reply keeps older peers compatible.

The old recipient path only owned the microphone. Reusing the local speaker
toggle without changing ownership would allow a local Stop to restore under
another Mac's recording. Both channels now wait for the last owner. A newly
admitted hold invalidates the previous restore's dispatch permit before it can
pass an off-actor state check. An overlapping paired hold performs no fresh
mute, and a renewal performs no Voice read. Unknown state grants no dispatch.

Validation on the Mini used two disjoint canonical Xcode selections: 73 tests
in 6 suites and 54 in 8 suites. They cover both channels and their reported
states, pre-muted and unreadable speakers, manual unmute, local/paired overlap,
expiry, an inverse held at the dispatch boundary, backward-compatible wire
handling and the existing recorder-to-Bridge routes. Fixture results do not
establish audibility on an installed Codex Voice call. The Developer ID build
ran on both paired Macs with matching code signatures, and read-only readiness
replies reported both bindings and Accessibility ready in both directions.
Two ordinary M4 Max recordings on 5 December produced matching acquisition
and release receipts on both Macs (14:10–14:12 UK time). The M1 observed its
microphone and speaker muted and restored on both recordings. Ethan confirmed
the live test worked with the existing Voice call kept open. The reverse
direction was checked for readiness without starting a competing Voice call.

## 2026-12-03 — A control click keeps ownership when the chat body retains focus

The Codex helper could reject a button or link in its usual body-click path, then let its fallback focus the composer because the Conversation retained keyboard focus. The fallback could also match identically named panes in different windows. Reproduce both with a focused Conversation in the fixture. A focused composer alone misses these cases.

Commit 0d7b4e14 restricts fallback to a coarse window container at the click point in the same process and window. All 222 helper tests passed. The running helper loaded the change after Agent Flow reported idle. The cause of the reported first sidebar click remains unverified.

## 2026-12-03 — Mouse-owned activation cancels remembered Codex focus

The Codex focus helper remains separate from Primary delivery. Its app-return
handler advanced the request generation after a mouse-down and could therefore
restore the previously remembered input while the activation click was still
held. An inert fixture against the actual worker reproduced that permitted
restore. It does not establish the cause of Ethan's reported first-click miss.

Commit dddfa5fe makes the existing restore predicate reject both an outstanding
left press and AppKit's nonzero pressed-button mask, including when a press begins
during the bounded restore. It discards the attempt without a delay, poller or
new listener. Keyboard-only return, released-click pane targeting, capture waits
and Primary delivery retain their existing paths. All 220 helper tests passed,
including six app-return cases. The first guarded reload attempt refused current
physical input, leaving the running helper unchanged; actual activation evidence
is retained separately under ~/.codex/repair-notes/codex-pane-focus/2026-12-03-first-click/.

## 2026-12-03 — An accepted Stop owns its entire microphone tail

The microphone, WAV and realtime stream stay open through Ethan's configured
recording Stop delay. An accepted Stop commits its delivery choice first. While
the tail runs, ignore fresh recording-time Primary gestures before their duplicate
filter and refuse provisional clipboard or auto-send changes. Deferred gestures
must still name the capture they started against. Otherwise a second burst can
display Won’t paste even though the accepted first Stop will paste. Preserve the
existing post-stop second-chance gesture and do not shorten the microphone tail.

Source 811f9ea6 passed ten named Mini tests, including a rejected tail press 50 ms
before the next capture's valid gesture. Signed Agent Flow 587 was installed
through verified idle and cooperative Quit. The gesture edge was tested in
isolation without sending to an active composer.

## 2026-12-03 — Keep all public recorder illustrations in step

Ethan asked for the current thin rainbow outline and white waveform in the
public imagery. Source 5f3f85bf58b2d6d063b1954d7ef63a6ecf0ba62a refreshes the hero, share card, four native
gallery captures and promo together. Keep the SVG and raster share image
paired with their page metadata. For new gallery frames, render the real
Mini and Notch views with synthetic audio and measure their alpha bounds
before sizing the website crops. Keep the two red outcomes distinct.
Re-render the promo through the existing audio-reuse route and verify the
original audio stream and captions plus the new poster and source receipt.

The native test produced the four settled build 586 images. Static site,
exact local served assets, crop bounds, visual frames, 1,116 video frames
and matching audio and caption hashes passed.

## 2026-12-02 — Keep local Return dispatch separate from Codex acceptance

The normal Primary path still sends one system-focused Return after its 500 ms
paste allowance. Its privacy-safe dispatch log distinguishes a queued or cancelled
return, a local transport failure and an issued key. A posted key does not establish
that the receiver submitted anything.

Saved-input delivery requires the exact composer to own keyboard focus for
ordinary Return. A failed helper launch can qualify for one HID fallback while the
same draft, input and context still match and there has been no intervening input.
A helper timeout can occur after the command reached System Events. Neither that
timeout nor an unchanged, emptied or replaced OpenAI composer can authorize a
repeat or confirm that Codex accepted the message. The installed renderer has its
own asynchronous submit path. The sender has no correlated acceptance signal from
it today. Keep the Telegram and host-native Terminal evidence rules separate.

## 2026-12-02 — Share Chrome setup with the Bridge window

The native Bridge and the Agent Flow Dashboard compile the same Chrome setup model and wizard. Keep the shared SwiftUI view compatible with the Bridge’s macOS 13 floor. The two-parameter `onChange` handler requires macOS 14, while the one-parameter handler keeps the same feedback reset on both targets. Version the native menu app separately from the unpacked extension so a window update can leave a compatible, running Chrome installation in place.

## Bridge installer recovery

The public and private Bridge launchers use the same app replacement helper. It records the identities of the installed and staged directories before swapping. On re-entry an uncommitted swap is reversed before another candidate is built. A file outside the recorded payload blocks cleanup so both copies and the foreign file remain available for inspection. The disposable Bridge fixtures exercise an interruption after the swap, recovery, and the foreign-file case.

## 2026-12-02 — Keep first-use installer staging outside Applications

`scripts/install-first-use.sh` is the reusable first-install entry point and refuses replacements. Its Swift staging coordinator uses the existing destination parent for Foundation’s replacement directory, verifies the filesystem and both Applications exclusions, and publishes the candidate with an exclusive rename. A destination that appears during the build belongs to its installer.

The build worker inherits the transaction locks. A separate worker lock distinguishes a finished shell from a descendant that can still write the candidate. On re-entry, the journal identifies the original directory and destination. Cleanup preserves unexpected files and does not touch the destination, including after an interrupted successful rename. The ten inert macOS fixtures exercise these paths and the native-failure fallback. Managed signed replacements and Sparkle still follow their own existing procedures.

## 2026-12-02 — Qualify both parts of local Chrome video setup

Verify the signed Mac helper and its native messaging registration separately from Chrome. Chrome is ready after a fresh, correlated reply with the expected protocol and capabilities. A host heartbeat can precede the Chrome worker's reply, and another profile's disconnect cannot negate a successful response. A browser that is closed or a profile that cannot be read leaves extension presence unknown.

Keep the Dashboard and standalone Bridge pointed at the shared companion setup sources. Load the matching packaged extension through Chrome's supported unpacked setup, preserving its public key and installed ID. Ask Agent opens an editable draft using the existing Codex setup link. Preview and Copy Prompt give access to the same instructions.

For source `fb410a35`, the six named setup tests passed on the Mac Mini. The installed build 584 showed both native wizards and independently reported that the helper was registered and the saved Chrome profile lacked the extension. A completed Chrome round trip requires loading it and checking again. Opening the draft URL does not prove composer delivery.

---
**Date:** 2026-11-30T22:25:14Z
**Trigger:** Ethan requested auto-reconnect in Codex chat 01a22e62-e89e-71f1-b7a6-f552b1abf66b on 2026-11-30.
**Symptom:** A pane-click listener can report enabled while its callback stream is silent; Ethan requested automatic reconnection after the manual reconnect.
**Root cause:** The health timer checked enabled state and control/worker liveness but not native port validity or physical clicks missing from the callback stream. This gap was reproduced with fake Quartz; the exact trigger of the live 30 November report remains unknown.
**Fix:** Commit da1520a7 checks native port validity and compares hardware left-click counts with received callbacks on the existing five-second timer. A second tick confirms a silent stall before reusing the existing reconnect path. Failed enables close their retained tap so the existing retry backoff applies. Re-enable and replacement reset evidence; no idle restart, replayed click, extra worker, AX read or focus write is introduced.
**Commit:** da1520a7
**Guard:** 216 named helper tests passed on the Mac Mini through The Fleet, including silent-stall, delayed-callback, idle, counter-reset, port-invalidity, replacement and re-enable cases. Native listen-only start/close passed locally; the reviewed five-file helper update was installed with rollback, a fresh ready/Accessibility-enabled status and one worker/watchdog. Physical future-failure recovery remains unverified.
---


## 2026-11-30 — Preserve each video's prior music choice without another Spotify owner

Keep the co-play choice on the exact browser document/player/source. A same-track music change while that video is paused updates fresh evidence and invalidates an in-flight command, but does not rewrite what played together before the video pause. While the video is playing, observed music can establish its new choice. Process/track replacement, observer gaps, replaced documents and unknown evidence remain conservative invalidations. “Allow” leaves current music alone; it never restarts an old track.

H Chat remains the sole provider reader/writer. Reuse Agent Flow's already-required pre-Pause observation to publish recording-owned evidence, without another Apple Event, timed start delay or MediaRemote initialization at launch. Only the application’s actual PlaybackController owner binds the restore-retirement receiver; incidental settings/test controllers must not replace it. A known same-source pause policy must first retire the old restore and join already-admitted pause/resume work within the original Play deadline. A newer capture invalidates that older request, and the join never blocks recording or text delivery. The canonical JSON wire, identity vectors and ownership protocol derive native/extension constants through the checked-in generator.

A provider callback can overtake its earlier cross-process pre-Pause explanation. The reversed-order production-module regression caught a false prior-paused choice; invalidate that potentially contaminated history instead of inferring user intent. Fresh actual co-play can establish it again after restoration.

The caller can finish its initial observation attempt while an older bridge still lacks support. On the actual eligible worker/Agent Flow binding, request one finite `purpose:seed` observation through the same fresh caller gate. Coalesce repeated status events for that binding; a genuine reconnect can seed once again. This closes the startup ordering edge without a new timer, provider reader or caller rebuild.

The native46-function diagnostic verified exact-source retirement, in-flight acquisition/resume, deadline and newer-capture cases with injected transports. The actual native relay's58 checks also cover a missed initial support reply: let a later ordinary status request retry after expiry, retain one pending request and cache confirmed same-process support. No new periodic poller is needed. The portable companion's complete checks and named legacy contracts passed before that narrow five-assertion relay correction; combined native/private/installed-floor qualification and real activation remain separate evidence. No live player, recording, microphone or Voice action was generated by these checks.

## 2026-11-30 — Bind relative volume to the same player and verify both native hops

`adjustVolume` carries one integer percentage-point delta in−100…100. Reuse the absolute path's read-only exact-document/player discovery and one-use token, compute the clamped target from that player's current value, write once and return its previous/final percentages plus unchanged playback/mute observations. Unknown current level or a changed player is not a guessed target. Never replay or try another player after a possibly delivered write. The extension advertises `youtubeRelativeVolume`, the host adds `hostYouTubeRelativeVolume`, and the menu relay adds `relayYouTubeRelativeVolume` only after the host token arrives. H Chat requires the full route; old components and old page receivers refuse safely. Global capability does not update an already-loaded page script: its discovery must independently advertise relative support. Preserve normal navigation/reload as the page update boundary; never silently reinject or reload it for volume.

The frozen private/public native bridges compiled on the Mini; both actual shared335-volume/43-Reply contracts, ten private and ten exact-installed-floor production-module suites, the entire portable companion, five exporter/privacy tests and all48 snapshot files passed. All214 frozen input hashes, four returned artifact hashes and native binary hashes matched; remote process/lock cleanup was verified. The first final harness expected `false` for the old receiver's missing capability, while its actual intentional regression reported `undefined`; the corrected accounting gate passed with production predicates unchanged. Its failed receipt and actual logs remain retained. An inert focus fixture verifies the production setter emits no keys/focus/scroll/typing; its modeled shortcut side effects are not live YouTube evidence.

Personal native0.2.20/build8 and extension0.2.20 are installed with unchanged Developer ID requirements, resources and verified ZIP rollback. The shared FIFO, separate legacy speaker lock, notification cleanup proof, current H Chat1153 idle state, browser depth0 and Agent Flow all-session readiness guarded one normal bridge quit and one native Chrome Reload. Correlated status confirmed all six existing/new capabilities through the active worker and native route. Agent Flow574 kept its exact process/binary and protected preferences; the task tab closed and its original tab/window were restored without activation. Portable0.2.15/build7 preserves its smaller public action surface. No actual volume, Play, recording or Voice probe was generated; physical effect and old-page availability remain unverified.

## 2026-11-29 — Reveal the confirmed explicit Play target without blocking recording

The existing H Chat Play path resumed its authoritative player but never selected the Chrome tab or focused its window. Reuse that exact playback target after confirmed Play/already-playing; do not add a competing target selector. The bounded attention task runs outside the recording/media queue, checks the original request deadline, newer Play/Pause and capture ownership, and rechecks tab URL/current window before selecting and focusing. Restore minimized only; never write fullscreen, geometry or a new tab/window. Unknown or superseded attention is not a reason to replay playback or undo a newer user selection. Already-dispatched Chrome calls cannot be cancelled; subsequent calls stop when their fresh guards fail.

Private and public production-worker fixtures, the complete portable companion suite, native contract fixtures, five exporter/privacy tests and all47 snapshot hashes passed on the Mini. The old worker failed the new fixture on its missing attention calls. A separately derived candidate from the exact installed extension floor passed seven neighboring worker suites and its own old-worker counterfactual. Only that floor's worker and manifest were installed, followed by one normal native Reload under shared speech FIFO/legacy-lock, notification cleanup, H Chat idle, fresh browser depth0 and Agent Flow all-session readiness checks. Correlated live status advertised `explicitPlayShowsTargetV1` alongside the existing volume/Reply capabilities. Personal extension0.2.19 is active; native bridge0.2.18/build7 and Agent Flow574 kept their exact processes/binaries, and protected preferences were unchanged. The temporary Extensions tab was closed and its original tab restored. No live Play, recording, Voice or volume probe was generated: activation and injected browser acknowledgement are separate from natural on-screen acceptance. Public companion0.2.14 carries the same scoped change, preserving unrelated private work.

## 2026-11-29 — Keep accepted H Chat replies paused with an exact owner

The protocol-1 `replyVideoPauseLeaseV1` capability adds acquire, renew and release for one Reply UUID. Named shares are separate from recording/reminder depth and use the same serialized playback ownership. Durable release means that share is absent; it does not promise physical playback while another recording owns the pause or after manual takeover. Preserve finite expiry, terminal owner IDs against late acquisition, same-target media identity and explicit cleanup before reply delivery. Renewal confirms ownership, not a current physical pause observation.

The frozen private/public sources passed the production worker lifecycle and neighboring takeover/recording fixtures. Both native helpers compiled on the Mini, and the real envelopes passed 43 new plus 114 retained inert checks. The complete portable companion suite also passed on the Mini: all production Node fixtures, both native contracts, five privacy/export functions and all 46 snapshot files; all 59 frozen input hashes and two returned artifact hashes matched, and remote processes/resource locks were released. The signed personal bridge 0.2.18/build 7 was installed with the shared speech FIFO, separate legacy speaker lock, exact notification cleanup evidence, current H Chat idle state, Agent Flow's correlated all-session readiness and fresh browser depth0. Agent Flow574 kept its exact PID/binary. One normal Chrome Reload was performed through the exact extension-details Accessibility button, without activation or global input; the task tab was closed and the original tab restored. Correlated status then advertised both `replyVideoPauseLeaseV1` and `youtubeAbsoluteVolume`, and the old native host exited normally. Native code forwards the worker's capabilities instead of inferring them from its own version. These checks establish activation, not real playback or spoken-reply acceptance; no live media/recording/Voice probe was generated.

Both browser helper backends failed to start before reaching Chrome. That missing-helper failure was distinct from a browser access-policy denial; the existing native macOS route remained available. Never generalize this successful route into permission to bypass an explicit browser denial. The first native-only status missed startup reconnection; a subsequent status and the final actual worker receipt verified recovery. Retain the partial receipt and independent qualification instead of rerunning a completed replacement. The portable exporter allows only the two specifically named inert Swift fixtures and continues rejecting arbitrary Swift files.

---
**Date:** 2026-12-02
**Trigger:** Ethan asked both recording boundaries to check Codex Voice Accessibility.
**Evidence:** Installed 584 confirmed a Start mute, then the owned Stop tried five checks
without a restore post. AXWindows returned cannot-complete and some reads spent more
than a second on the unresponsive tree. The subsequent Start observed an existing mute
and had no ownership; Stop ran zero checks.
**Fix:** Read the exact Voice call at both hardware boundaries even if Core Audio reports
no running input. An unowned Stop checks once and never takes ownership or posts an
inverse. Skip a redundant app-root walk after AXWindows cannot-complete. Retain the
existing bounded retries, spacing, final same-call mismatch and dispatch guards.

The first hosted 585 qualification caught the older Dashboard resource fixture
matching a no-argument initializer. Both layouts now pass the same Chrome setup
action, so the fixture guards those two call sites and its button wiring while
retaining the original fork URL and no-upstream-support assertions.
---

---

**Date:** 2026-11-28
**Trigger:** Ethan requested front-loaded, bounded Voice control retries and a small visible attempt/result window without delaying recording.
**Verified implementation:** 573 queues local Start and owned Stop independently of capture, with at most ten checks within five seconds, immediate/20/40/80ms early checks and longer backoff. Keep the existing 300ms command spacing, same-call ownership and final dispatch guard; only fresh mismatches post. Both channels share the 500ms settle/two-fresh-contradictions rule. A post is not acceptance, and stale labels or unseen external state changes remain limitations. Opus authored the bounded resolution pass; native165 named checks and the ordinary universal Release passed, then the signed573 runtime/settings were verified.
**Progress UI:** 574 adds asynchronous presentation only, using one nonactivating/non-key/pointer-transparent panel. Its attempt count comes from the actual loop; operation identities prevent stale checks/results/timers from replacing a newer recording's display. The ON-by-default Settings switch hides the display independently from retries and round-trips through optional backup data without changing older imports. All173 exact focused native checks, nine returned artifact hashes and process/lock cleanup passed on source32f2dd8b; three actual synthetic cards were visually inspected. Signed574/PID69388/executable11046ba2a20b4158d5357bfa7e6ff67c9003f5c62d02c0c0484752541f22872c installed through the five-second warning and cooperative all-session quit, with nine preferences/seven configuration digests and official VoiceInk unchanged. Exact-source hosted46187921304/source44e870b9 subsequently passed1147 named functions/59suites, both canonical actions and all release/credential-cleanup steps. Independent actual public574 archive/native/Ed25519/feed verification and all15 retained diagnostic-file hashes passed; the exact catalogue/result replay matched the producer. Public success qualifies the tested artifact, not audible restoration under unavailable Codex controls.
**Natural-use limit:** The candidate 20:26 UTC573 cycle logged Start7 checks and Stop6 checks; repeated final microphone/speaker reads were unreadable/deadline-expired, and no restore post was observed. Thus a missing visible attempt window did not mean Stop retries were absent, and maximum-ten checks is not exactly ten when real reads consume the deadline. No audible restoration, specific human-event join, host-lag cause or stronger atomic control is proved. No live call/capture/media probe was generated.
**Test and cleanup guards:** Swift Testing's function-call expansion rejected a mutating state method and a key-path rethrows predicate; evaluate those operations before the unchanged expectations. Retain the failed compilation logs, never count them as executed tests or weaken the predicates. Native rendering and test success do not prove physical display/Voice acceptance. After a guarded swap, preserve a verified ZIP rollback and retire only the exact old app; an unregister scan error alone is not proof of catalogue absence. Independently inspect the final Trash/stale paths and use only exact unregister operations, never a global LaunchServices reset.
---

---
**Date:** 2026-11-28
**Trigger:** H Chat's explicit YouTube volume percentage feature over the existing video bridge.
**Fix:** The capability-gated protocol-1 setVolume action changes only the selected player's volume. Read-only discovery binds Chrome's exact document and a one-use video/source token; the single write never injects a receiver, retries an unknown result or changes another target. Preserve both kinds of paused hint: H Chat's explicit pause and the fresh, still-owned recording/reminder target. Actual playing/PiP still takes priority; expired play-start recency alone must not discard a current automatic owner. Relinquished/suppressed/ended/missing owners do not authorize substitution or ownership changes.
**Guard:** Three production-worker/receiver targeting findings were corrected. The root's original recording-owned regression changed from selected tab 7 instead of 8 to the expected tab 8; same-document reload, stale player, ambiguity, no target and takeover cases are inert fixtures, not live media evidence. Frozen public/private native sources compiled on the normal Mini lane; both real 114-check envelope contracts Passed (228 total). All eight source hashes, three returned artifacts and remote cleanup verified. The portable export allows only the named Swift envelope fixture; five privacy/snapshot tests Passed and arbitrary Swift tests remain rejected. Public extension is 0.2.12; helper build metadata takes its version from that manifest and explicitly compiles for its advertised macOS 13 minimum. The exact complete portable Mini suite then Passed: all production Node modules, the 114-check native decoder, five export/privacy functions and all 44 snapshot entries. Both returned artifacts and every one of 57 input-file hashes matched; remote processes and the resource lock were released. Exported scripts must retain their executable bit: the candidate copy initially dropped test.sh's mode, corrected before the complete gate. Installed/loaded-worker and real media acceptance remain separate.
**Replacement boundary:** The old full installer uses rebuild/pkill/full-copy and is not a cooperative activity guard. Preserve the current native binaries until a qualified candidate and all ownership checks are ready. Existing H Chat installation uses the actual shared speech FIFO plus the separate private legacy speaker lock, exact data-only notification final/worker receipts and fresh public status; a cached bridge bool is not a complete TTS lease count. Agent Flow's own all-session quit/readiness and actual browser depth remain separate. Manual Reload of the exact Agent Flow Extension is required; prepared files do not prove activation. The personal signed0.2.17/build6 menu and on-disk native host were installed through actual held FIFO+legacy speaker locks, fresh app/recording status and a fresh browserdepth0 observation; unchanged AgentFlow572 restarted normally, eight preferences/seven configuration digests, host manifest/login item and official app preserved. A historical cancelled notification missing client-final was qualified only for installer eligibility using private exact terminal status, expired finite bounds, an unheld worker lease, admitted audio exit and balanced acknowledged native media cleanup, with the same proof bytes rechecked at the final held boundary. The absent acknowledgement remains absent and proves no reply delivery; age alone, composing/queued/unknown state, missing or unsafe proof still refuse. Sixteen inert guard cases passed. An installer-only kqueue context-manager error after normal Quit was recovered by reopening unchanged572; use contextlib.closing as in the established waiter and retain post-Quit recovery. Three isolated real process-exit checks passed before the successful transaction. No live playback, volume, recording or Voice probe occurred. The existing Chrome-owned old host remains until normal reconnect; retain its mapped binary until that PID exits. Evidence: ~/.codex/repair-notes/agent-flow/2026-11-28-youtube-volume/.
---


---
**Date:** 2026-11-28
**Trigger:** Ethan explicitly asked recording holds to preserve Voice speaker and microphone states already set by him or H Chat.
**Root cause / limit:** The November24 direct-toggle policy cannot identify an already-muted channel. A shortcut post is not native acceptance, and UI snapshots cannot attribute an unseen external mute/unmute/mute cycle. Existing unreadable-tree and stale-label failures remain relevant; do not claim the platform limitation is solved.
**Fix:** Native9c8338ed requires fresh known-needed per-channel state and same-call identity at dispatch, tracks each owned attempt separately, and respects a later readable unmute. Unknown state never authorizes a toggle/inverse. The microphone reader defaults on only when its preference is absent, preserving explicit false; exposure preparation and observers stay off. The old150ms delayed post-read is removed rather than treating stale UI as audio proof. Existing300ms speaker-to-mic spacing,600ms real capture tail and500ms normal Primary Enter allowance remain.
**Guard:** All151 named focused functions/18suites Passed at e4b193de, including five new pre-muted/unreadable/later-visible-unmute cases, rapid/cancel/call replacement/paired ownership and twelve paste/Enter neighbors. The only diagnostic retry failure required the deliberately retired150ms sleep in an old source assertion; e4b inverted only that assertion while retaining its AX/pointer/focus bans. A preceding quiet failed run lost its unlisted result bundle, so its exact failure is not inferred. Signed universal572 is installed, PID48826/executable d600973a21f5aeb1d8c4dee10c03ea520ec8ab68c5914cd3e747049a81547547, after a five-second warning/cooperative all-session quit/readiness. Eight preferences, seven configuration digests, entitlements, updater identity and official VoiceInk are unchanged; verified571 ZIP retained. Exact-source hosted 46096516678/job 140828983456 subsequently Passed all 1,126 named functions in 57 suites: a fresh 7-function native action and disjoint 1,119-function remainder, with all four style/motion and four retired-outline cases. Signing/notarization/staple/publication/download/credential cleanup Passed. Independent public 572 ZIP/feed/native/Ed25519/latest-feed and all 15 diagnostic-file hashes Passed; the exact producer proof matched independent replay. Public archive SHA256 415111590f4e45d7a973be6622daaa9eb65c794f4be690008df1eb2677eb7389. This does not establish audible acceptance. No live audio/recording/control probe occurred. Unknown Stop can leave Voice muted for explicit restoration; natural audible acceptance and stronger cross-app provenance remain unverified. Evidence: ~/.codex/repair-notes/agent-flow/2026-11-28-voice-state-hold/.
---

---
**Date:** 2026-11-28
**Trigger:** Follow-through for the requested extra100ms before Enter.
**Guard:** Public571/source19af29dd, hosted46087694503 attempt2, Passed all1121named/57suites in distinct canonical app processes39120/40003; exact7+1114 coverage and all four native motion/layout and four retired-outline variants verified from actual retained artifacts. Stable signing/notarization/staple/immutable publication/download/credential cleanup Passed. Independent actual public ZIP/feed/two checksums/native/Ed25519/latest-feed verification Passed; temporary downloads/extraction removed. ArchiveSHA256 fb76d84e35c35eb6d1069216b22b31909bd5b552567342396081aace57538188. Attempt1 already Passed the full tests but nested Sparkle signing failed with a missing timestamp despite --timestamp; the unchanged ordinary failed-job retry passed. No Apple outage or native app cause is established, and no signing safeguards were weakened. Physical intermittent Enter misses remain unproved. Evidence: ~/.codex/repair-notes/agent-flow/2026-11-28-enter-delay/.
---

---
**Date:** 2026-11-28T00:23:17Z
**Trigger:** User request on 2026-11-28: press Enter 100 milliseconds later than it does now.
**Symptom:** Ethan reported occasional missing Enter and requested another 100 ms before normal automatic Send.
**Root cause:** The cause of the intermittent recipient miss remains unproved. Normal Primary delivery had one explicit 400 ms allowance after paste; Ethan approved increasing that value by 100 ms.
**Fix:** Build 571 changes primaryCurrentInputSettleNanoseconds to 500_000_000. Paste-only skips the wait; the same post-wait FIFO, cancellation and local HUD guard still govern exactly one generic HID Send. Exact Next delivery, recording-tail timing and key-event transport are unchanged.
**Commit:** 04269f1d1785a4ecfac366b46b66467fa4d9a175
**Guard:** All 12 selected canonical Mini functions passed, including ImmediateKeyboardSequenceTests and Primary/Next, queue-order and HUD-only guards. All six returned artifact hashes and remote cleanup verified. Signed universal build 571 is installed and startup readiness acknowledged; signature, audio/Automation entitlements, icon, eight protected preferences, updater key and official VoiceInk preservation verified. Physical recipient acceptance remains separate from event-post and automated proof.
---


---
**Date:** 2026-11-27T22:43:47.669122+00:00
**Trigger:** Hosted570/run46074119666 failed a different existing native image fixture after all7isolated fade functions Passed.
**Symptom:** The1114-function remainder failed only retiredCancelAndNoPasteCardsRenderInBothStylesAndRespectOutlineOff: Mini clipboard-only on/off difference0, required>80. All10Python gates Passed; credential cleanup and retained diagnostic upload Passed. The original on/off PNGs were not configured, so the exact failed paint state remains unknown.
**Root cause:** The fixture's first explicit NSHostingView layout occurred inside its supposed on-capture, after its350ms wait. The outline deliberately starts asynchronously from its mounted SwiftUI leaf, so that wait did not itself prove the leaf had mounted. This is a verified fixture setup hole, not proof that it caused the original hosted pixels. The unchanged8f5b fixture Passed alone on Mini/all4variants, so do not claim an exact reproduction or new production defect.
**Fix:** Materialize the real host/panel before its existing yield and each capture, following the pre-existing native image and live manager display pattern. Keep both layouts, cancellation/clipboard-only variants, dynamic master-off switch, exact350/100ms waits and>80pixel requirement. Add bounded preference/time/pixel metadata and eight paired synthetic on/off images after comparison; the hosted allowlist retains only that dedicated PNG directory.
**Commit:** e5dbdc539e3266bb15094f4e5f687624fa3c09d7
**Guard:** The entire19-function RecorderContextSweepTests suite Passed through normal Mini Xcode, including2parameter arguments and all4real retired-card variants. Differences were286/286/267/267; preferences were true→false in every case. Four returned artifact hashes, process/lock cleanup and all8paired images were verified/visually inspected. Native app/project/build inputs and all fade tests are unchanged; no reinstall or production timing/settings change. Fully hosted source012131ff266c48dedd796258021e8be362b50867/run46078544281 subsequently Passed all1121named functions/57suites, all4real fade layout/motion cases, all4retired-card master-off variants and10Python guards. Developer ID signing, Apple Accepted/stapling, publication and hosted download/credential cleanup Passed. Actual public570 archive/feed/two checksums/Ed25519/native signature/notary/universal/team/source were independently verified without launching or reinstalling; extraction/download scratch removed. Original failed paint/scheduling causes remain bounded as recorded.
---


---
**Date:** 2026-11-27T22:00:33.491394+00:00
**Trigger:** Continuing the explicitly requested GitHub Actions failure repair.
**Symptom:** Run46067567787/source5535e366 reached the final catalogue validator and failed `Discovery contains missing or foreign identifiers.`
**Root cause:** Manual-only hosted build/enumeration46071037562/source364cb867 returned1124 entries: the same1121 VoiceInkTests unit IDs as the passing Mini catalogue, plus3 VoiceInkUITests sibling-target entries despite `-only-testing:VoiceInkTests`. The unchanged5535 validator reproduced its exact rejection on those actual bytes. The original failed run retained no catalogue, so its exact rows remain unavailable; this is a verified reproduction of the rejection mechanism.
**Fix:** Scope accounting to the selected complete unit target and derive allowed sibling namespaces from the actual shared scheme. Report sibling entries separately; reject malformed/unknown targets, duplicate catalogues and every omitted/failed selected result or recorder argument. Preserve both canonical Xcode exits, summaries, all4 recorder layout/motion cases and every native predicate. Retain a seven-day explicit allowlist of public test logs/JSON after credential cleanup, including failures; retire the temporary manual discovery workflow.
**Commit:** 92b7298594008c675e2fc115b5951112a4f01784
**Guard:** All10 focused accounting/signing functions Passed on Mini; returned log hash and remote process/lock cleanup verified. Empty/malformed/foreign catalogues, omissions, duplicates, failed/skipped cases and false-green Xcode exits still fail. The actual hosted catalogue reconciles exactly with the already-executed1121-function/57-suite Mini results; that comparison is not new native execution. Native app/project/build inputs remain identical to installede600/build570. Exact-source full hosted signing/notary/publication/download qualification remains pending.
---


---
**Date:** 2026-11-27T20:55:29Z
**Trigger:** Renewed request to fix Agent Flow GitHub Actions failures.
**Symptom:** Hosted fade checks failed after a complete Mini pass; observer scheduling gaps could exceed the220ms animation.
**Root cause:** Latest269987df hosted gate executed1121functions/57suites and failed3observations in2fadefunctions, with maximum gaps223.95/175.07/518.30ms. These prove missed observation opportunities, not the exact underlying workload or a new installed app defect.
**Fix:** The public test gate runs the7recorder UI functions first in a fresh canonical Xcode app host, then the1114-function disjoint remainder with the same built test products. One validator requires exact equality with independent whole-target Xcode discovery, all named/argument results Passed, both action exits and summaries passed, and all4real layout/motion cases. Unfiltered fallback is disallowed; native animation/timing/predicates are unchanged.
**Commit:** 7a78bd88bb562d068bc861fef78a551c67c0dedc
**Guard:** Nine release/signing/accounting functions Passed, including false-green/omission/duplication/disabled/skipped/missing-argument controls. The real canonical Mini partition passed1121named functions/57suites,7+1114,all4style-motion cases, with distinct app PIDs independently observed;3returned artifact hashes,6frames and remote cleanup verified. Exact-source fully hosted/sign/notary/publication/download qualification remains pending.
---


---
**Date:** 2026-11-27T16:45:19Z
**Trigger:** Ethan: oh yeah the fade out doesnt happen rn; separate failure investigation chat01a21dc9-7f3a-79e1-bdc1-38839f2c5b23.
**Symptom:** The final Mini recorder disappeared without the requested visible fade, while the standalone native window fade test passed.
**Root cause:** The last Mini card used a downward removal transition and could become fully transparent before the native window fade completed. The first real-stack fixture captured zero nontransparent pixels in its mid-fade Mini image; Notch retained content. A strict alpha threshold in the first fixture falsely counted fading Notch pixels as missing and was corrected.
**Fix:** Build570 uses an asymmetric Mini transition: immediate startup handoff insertion, opacity-only removal for the final card, and unchanged movement for non-final stack removals. The hosted cancellation fixture now observes its own fresh in-flight animation rather than requiring a second interpolation immediately after a completed animation; the exact old fixture scheduling cause remains unknown.
**Commit:** e60028217a686400356bc6222e5139442ad4b92d
**Guard:** All36 selected canonical native functions initially Passed on Mac Mini, including real-stack Mini/Notch content, strict native interpolation/completion/reset, fresh in-flight cancellation, startup/retired-feedback and600ms/media/Primary/Next/HUD-only guards. The ordinary universal build passed; signed570 installed after the all-session quit veto, with exact executable/signature/PID, eight preferences and four mode/input digests verified. First public570 run46037535566/source74f0a083 executed1121 functions/57 suites and failed only the new real-stack frame fixture in both styles; publication/download skipped and credential cleanup passed. Fresh hosted AppKit probe46041125843 measured Reduce Motion=true, while M5 reads false. The new fixture had inherited the manager’s system policy while demanding animation. It now exercises the same production dismissal with explicit false/true policies for both real hosted layouts; strict intermediate-alpha/content/completion/reset checks remain mandatory for animated cases. Corrected sourcef3c55f61 passed all36 selected canonical functions, with all4 explicit style/motion cases Passed,6 native frames,4 artifact hashes and remote process/lock cleanup verified. Both mid-fade frames were visually inspected. Full retry46042426785/source4e96b036 then failed the first strict native interpolation and both real animated cases,5 issues/1121 functions/57 suites; cleanup passed and publication was skipped. Isolated AppKit probe46046391481 measured8 real interpolations and exposed completion delivery blocked until a main-actor yield during synchronous sampling. Two later full Mini checks each ran1121 functions:4a8424d9 passed every fade case but exposed a synthetic Stop edge miss;2b73d1e7 passed corrected Stop and standalone native fades but missed the strict real Mini sample with a154.9ms resumption gap. A native-timer-only focus also missed that sample with a211.3ms run-loop gap. These are timing observations, not a proved production stall cause. Final test-only6ebcb149 materializes retirement layout before the native clock and captures content in the same bounded main-run-loop callback as its strict alpha predicate. All1121 functions/57 suites and all4 style/motion cases Passed through the normal Mini action, with6 native frames,4 artifact hashes and remote cleanup verified. A counterfactual3fe6d748 changed only the Mini transition back to the old code; the same corrected test failed only real Mini content0 versus655 initially at strict intermediate alpha, while standalone interpolation/cancel and3other arguments Passed. No alpha/content/timing guard was relaxed. The separate Stop fixture uses actual actor yields and one posted mouse-up with unchanged wait totals, offsets, scales, states, exact totals, gap/Cancel and key-window requirements; it does not change live Stop. Public qualification remains pending. Earlier569 second-animation scheduling and original intermittent physical Stop/paste cause remain unproved. No live microphone, Voice or delivery probe was generated.
---


## 2026-11-27 — Completed Codex highlights focus the pane input

The separate Codex helper retained a 9 November exception that preserved same-pane highlights while Agent Flow’s typing box returned the keyboard. The later request restores input focus after every completed chat-text highlight, including drag, double/triple-click and modifier selection. Remove the exception and its proof cache together. Keep the separately requested 3-second idle / 300-ms active capture intervals, exact pane/window proof, selected-draft protections, newer-input cancellation and recording-stop checks.

The real-worker fixture reproduced the former skip in both panes; 34 focused checks and all 206 helper checks passed on the Mac Mini. These offline checks and helper readiness do not establish physical Codex caret acceptance. Never reinstate an older preservation veto over the latest explicit focus request, or infer the exact live cause from an unrelated historical marker failure.


---
**Date:** 2026-11-27T15:42:46Z
**Trigger:** Ethan asked on2026-11-27 for the rainbow before the first keystroke, once the panel is ready, without slowing startup.
**Symptom:** The ready empty typing panel stayed unlit until the first edit.
**Root cause:** The earlier first-edit performance choice explicitly filtered empty typing from the shared outline display gate. Ethan now wants the outline as a readiness signal before typing.
**Fix:** Build569 removes that display exclusion and its unused first-edit flag. The existing decorative leaf still yields before Canvas creation and retains the same draw-around entrance; input, focus, capture and delivery never await it. Both layouts retain the master off switch, Reduce Motion and shared motion tuning.
**Commit:** 1a92b8fbe7dc5994ff5e1df08d32668bbfd5748f
**Guard:** 73 unique focused native functions Passed across unchanged production:72 initial and the corrected old context-visibility expectation rerun alone through the canonical action. Actual Mini/Notch empty-typing on/off frames inspected. Signed universal569 installed and runtime/signature/eight preferences verified. First public46024518582/source66cf7119 failed only an existing fixed-clock fade fixture among1119 functions/57 suites; no exact sample delay was logged. Test-only478853e4 retains strict native interpolation/completion/cancellation checks and passed12 selected canonical functions. Its copied wrapper stale-name failure is preserved separately; exact returned native results and all artifact hashes verified. Hosted retry46029755289/source478853e4 executed1119 functions/57 suites and failed only the extra second-animation/pre-cancel interpolation check added by that test patch; the first interpolation check passed. Publication/download skipped and credential cleanup passed. The exact second sample values were not logged. Ethan requested a separate failure-investigation chat; that owner now receives this remaining gate repair and public qualification. No full-release success is claimed. Native/app/project bytes match the installed source; no reinstall is needed for the test/docs-only changes. No physical zero-impact startup benchmark or live capture/control probe was generated.
---


## 2026-11-27 — A returned realtime audio callback is not a connected provider

A real recording logged an offline (-1009) background handshake, kept capturing its complete WAV and later took36.659s on completed-file transcription. The recording/session logic remained separate from the network task. Source investigation found that StreamingTranscriptionSession.prepare returns before connecting; its later catch previously set streamingFailed without reaching the existing realtime-unavailable warning. A blank realtime HUD therefore hid a real connection failure. This does not establish the cause of the separately reported intermittent physical Stop miss, and no network or fade cause is claimed for that input symptom.

Native734fbf39/build568 reports that background failure through a weak recording-owned callback. The engine proves the exact active session/start; RealtimeTranscriptionStartup checks live/cancel state and owns the single fallback-preview collapse. It reuses the existing warning and preserves capture, WAV/journal, frozen completed-file request, Stop/delivery timing, Primary/Next contracts and current settings. A delayed error after stop/cancel/replacement cannot warn over a newer capture. No new retry, network request, timeout or polling loop was added.

Existing Primary ingress/readiness/gesture/finish receipts now use OS-managed notice history with short metadata-only ignored-reason receipts. Do not infer a missing double-click from absence of toggleRecorderPanel: that gesture bypasses it. The old info-only messages were not retained. Current installed568 startup naturally recorded mouse readiness false→true; no recording/control probe was generated.

The first67-case canonical Mini run passed all three new cases but rejected an inline engine HUD assignment via startupAudioAccountingAndFallbackHUDRemainHonest. Preserve that guard: the shared display helper was extracted inside its existing startup owner, and a dynamic late/owned/cancel matrix was added. Final68 named functions passed, including all four new cases, mouse/session/socket safeguards, startup/capture recovery,600ms tail, media ordering, frozen one-shot fallback and mandatory Primary/Next/HUD-only guards. Declared artifact hashes and process/lock cleanup were verified.

Ordinary universal Developer ID568 is installed from734fbf39 as PID61692, executable SHA256a72c599b1e27335dc91bd45e553fcb2ac01132133437ab39e809ae9065fb7c0e. Five-second warning, cooperative all-session quit/kernel exit, atomic swap, readiness, signature, audio+Automation, eight settings/updater/icon and untouched official VoiceInk passed. Verified567 ZIP rollback remains; unused install staging was recoverably trashed and unregistered. Exact-source hosted45915633800/job140234038579 on GitHub Actions1000019176/macOS15 passed1,119 named functions/57 suites and every signing, notarization, staple, immutable-publication, actual-download and credential-cleanup step. Publicv2.0.568 identifies734fbf39. Independent fresh ZIP/feed/two-checksum/native/Gatekeeper/staple verification passed: archive SHA2563b123e84e4cb94e7cb47f018e98fb918294d0ef1dd5164b139e9d695582332f6; CDHash63b0a56cbbfd64ceb313b37c3ee8036df2901959. Extracted app was removed without opening/installing it. Final source audit also verified showsLiveContext preserves canTypeInHUD independently from the realtime-preview flag in both layouts; no mixed-typing visibility regression was found. These checks qualify the change and artifact, not physical first-click delivery or the original intermittent Stop cause. Ethan reported recovery before568 was installed; do not attribute that natural recovery to this update.


## 2026-11-26 — Completion fades must be preempted by every accepted Start

Ethan requested a fade when the finished recorder disappears at delivery, not at Stop. The shared Mini/Notch AppKit dismissal animates alpha over220ms at the existing final-dismiss boundary, without retaining a recording or awaiting the fade before paste. Next remains owned while pixels are visible; an ordinary Start may preempt the decoration. Reset and Reduce Motion stay immediate; style/display/scale changes cannot revive an empty fading bar. Completion tokens and restored alpha/mouse handling protect reused mirrored windows.

Do not cancel a fade only in the idle-card Start switch: reserved hardware/typing Starts bypass that branch. Native b03197d4/build567 also validates the exact startup presentation and cancels at the shared accepted-Start flush before its first suspension or audio setup. Failed re-presentation releases that reservation. No new capture/delivery debounce is introduced. The rejected narrower566 was cancelled before public signing/publication; cleanup succeeded.

73 named focused Mini functions passed, including actual AppKit interpolation/cancellation, both layouts/mirrors, the new reserved-Start guard and protected startup/capture/media/Primary/Next/HUD behavior. Ordinary universal Developer ID567 fromb03197d49414ce3bb0b62382b339459304e4b475 is installed: PID6018, executable SHA2561450595fa5165974763bd08cba3fb11b0b099ddc0f663aefed8d7ef38960098c. Five-second warning, cooperative all-session quit, kernel exit wait, signing/audio+Automation, updater key/icon, eight live preferences and untouched official VoiceInk were verified.565/566 ZIP rollbacks verify; unused staged copies were recoverably retired after consumer/LaunchServices checks. Exact-source hosted run45909541486/job140214287239 passed1,115 named native functions/57 suites, signing, notarization, staple, publication, published-download verification and credential cleanup. Publicv2.0.567 identifiesb03197d4; an independent downloaded ZIP/feed/two-checksum/native/Gatekeeper/staple pass verified archive SHA256928b12bae4b9f67eb379a3b41397fddedfcf5c8a1db5f71a9f36364a1316763d and CDHasheadbf9c1dd58beb96aae1e600361ee22e8b5f952. Extracted app removed without launch/install. No live recording or Voice/media probe was generated. A later user-reported intermittent Stop/no-live-text failure is a separate active investigation; passing artifact tests do not establish its cause or resolution.

## 2026-11-26 — Spoken Pause searches past a confirmed already-paused active tab

The real H Chat command at22:29:58UTC stopped at the selected LinkedIn player's definitive not-playing response while another YouTube tab was playing. This was the explicit spoken Pause route; the following actual Agent Flow recording correctly queried all tabs after the user manually paused YouTube. A no-op in one tab is not proof all playback is paused.

Companion0.2.11 (fa079af1) defers an already-paused result until the search finishes, remembers the tab actually paused, and retains existing Play ordering, PiP, recording takeover and timeout/uncertain-response refusal. Four production-module Node fixture files passed on Mini, including12 new YouTube/generic variants. All41 snapshot hashes and all four public changed files byte-match. Only the approved delta was ported; unrelated private bridge work remains separate. Private/dist0.2.16 files are prepared and tested, but the running Chrome worker still needs manual Reload and actual playback acceptance remains unverified. Do not equate copied files with activation or bypass restricted extension-management controls.

---
**Date:** 2026-11-26T19:25:47Z
**Verified shared motion565:** Ethan’s final choice is the pre-562 slowdown consistently for typing and speech, followed by gentler build-up for both. Native21a6eef2 uses25% lower gains with unchanged2.1/s braking,2/s response,800ms continuation,200ms visual trigger and one integrated decorative clock. All68 named focused native functions passed, including observable build-up bounds, shared producers, phase/resume/loading, red/context rendering and mandatory startup/capture/delivery guards. Review found no other runtime changes.
**Installed:** Ordinary universal Developer ID565 from that exact source passed the guarded five-second warning, cooperative all-session exit and atomic swap. PID39621, executable SHA256fc14a219e6b08c1f91fc249c7db921414fe2e1ae6d6ada9a3ba617068ecf2572, startup readiness, deep/strict signature, audio+Automation, updater key/icon, eight protected preferences and untouched official VoiceInk were verified. Real600ms microphone capture stays intact. Verified563/564 ZIP rollbacks remain; unused staged apps were recoverably retired after exact LaunchServices checks. No live recording/Voice/media/message probe was generated.
**Public:** Exact-source GitHub-hosted45878221995/job140110636830 passed1,110 named native functions/56 suites and every build/sign/notary/staple/publication/download/cleanup step on GitHub Actions1000019148/macOS15. Publicv2.0.565 and its tag identify21a6eef24c0a1a2eb0100ff98459e6f51bfecad3. Independent archive/feed/two-checksum/native/Gatekeeper/staple verification passed without launching/installing the extracted app. ZIP SHA2564798a83da8de958bed39ebd99687ad7ad3101e0e512bd0ac42fbd1d875e1b68d; CDHasha62793c573389643ae5852bf0661154789ddb282. Preliminary564 was intentionally cancelled before credentials/publication after the new gain request; cleanup succeeded, not a product failure.
**Website and limits:** The Opus-authored current site and six real recorder previews are live; all10 HTML/CSS/JS/image files independently byte-match source. These native motion changes do not alter the site’s pictured layout. Actual responsive-browser layout remains unverified because the supported browser helper is unavailable; do not claim that HTTP/static checks establish layout, subjective feel, whole-machine GPU/battery behavior or the original intermittent physical Stop miss.
---


---
**Date:** 2026-11-26
**Trigger:** Ethan additionally wants the rainbow speed to build more slowly while typing or speaking, retaining his just-restored earlier shared slowdown.
**Implementation boundary:** Build565 reduces both visual gains by25% in the existing shared value (0.0255 linear,0.00057375 quadratic), rather than lowering the response rate and accidentally retuning braking through its derived relationship. Preserve2/s response,2.1/s braking,1.05/s charge decay,200ms visual trigger,800ms chaining, burst bound and uncapped sustained speed. Input/capture clocks, one decorative leaf and accepted context/red sweeps are unchanged.
**Guard intent:** The fixed1000-key10cps native trace must be between585x and610x (old gain about791x, new about593x), rejecting the old too-fast gain while retaining the long-chain bound. The slower3cps chain, actual speech/typing parity and continuous phase/resume assertions remain. Native execution/install/public qualification are separate pending gates.
**Prior batch:** Ordinary signed564 fromd0321436 installed as PID17890, exact executable23f2a553d5a1abe8410c230cc768b2d97b8f8fb9c32e43aeac6684973f2365bf; all68 focused native functions passed and all protected settings remained. Its public45876609540 run was deliberately cancelled before credential preparation/publication to include the new565 request; not a test or product failure.
---


---
**Date:** 2026-11-26
**Trigger:** After trying build562’s longer coast, Ethan first considered faster speech-only braking, then explicitly chose consistent pre-562 deceleration for both speech and typing.
**Source contract:** Build564 restores the previous2.1/s braking and its derived1.05/s charge decay in the single RecorderOutlineActivity value. It retains2/s build-up,200ms visual trigger,800ms chain allowance, gains, continuous phase/speed, uncapped accumulation and the existing renderer. Do not revive the superseded slower562 curve or fork speech/typing from the interim false start.
**Boundary:** Only the visual coefficient and build number change in production. The red/blue/magenta fill/hold/exit,600ms live microphone tail, startup, input, media, Voice and three delivery contracts are unchanged. Native execution, signed installation and hosted exact-source qualification remain separate gates.
---


---
**Date:** 2026-11-26T18:12:00Z
**Verified follow-through:** The red Cancel / Won’t paste feature is installed as ordinary universal Developer ID563 froma657cf41 (PID64830, executable SHA25641966907403efdd4d989c1d65bd921809e21e29161c6121f3c5e1cf6cae7ecd9). Five-second warning, cooperative all-session quit/kernel exit wait, atomic replacement, startup readiness, audio+Automation entitlements, updater key/icon, eight protected preferences and untouched official VoiceInk were verified. The old562 is retained as a round-trip-verified ZIP, and its unused staged app was recoverably trashed after exact LaunchServices retirement.
**Native coverage:**68 unique named focused functions have latest Passed results; actual red Mini/Notch fill/hold/exit sequences and all four Cancel/Won’t paste status-card renders were inspected. Outline-off, still Reduce Motion, dedup/reversal, original receipt deadline, new-start ownership, shared typing/speech coasting, startup and capture/delivery safeguards passed. No live recording, Voice, media or message probe was generated. No whole-machine GPU/battery or physical Stop-miss acceptance is inferred.
**Public qualification:** The first563 gate45866036841 caught one stale startup-layout source assertion among1,110 functions/56 suites and correctly skipped publication; credential cleanup succeeded. The minimal fixture correction preserves all earlier conditions plus the new temporary feedback envelope; all3 focused follow-up functions passed. Exact2f4efa2b retry45869891337/job140082264398 passed1,110 named functions/56 suites and every build/sign/notary/staple/publication/download/cleanup step on GitHub Actions1000019132/macOS15. Independent public563 ZIP/feed/two-checksum/native signature/Gatekeeper/staple verification passed without launching/installing the extracted app. ZIP SHA256c8487b2a1e6fe9a46f20375b6c75825f28c275613edee3a88c5964458c230c32, CDHash1b6da5a6171a40e177904245f75d27a2f4e5038b. Compared with installeda657, production2f4 changes only one attribution comment; no native behavior changed or second restart was needed.
**Website:** Opus5.5 session6599c2a8 authored the bounded red-feedback gallery extension; two approved native status PNGs were copied byte for byte. Existing four561 recorder previews retain honest provenance. HTML/CSS/assets/static checks passed; hero/promo/download logic are unchanged. Publish these docs only after the public563 qualification above. Actual responsive browser rendering remains unverified because both supported browser runtimes fail to start their missing helper; no alternative-browser bypass or repeated retry is justified without changed evidence.
---


---
**Date:** 2026-11-26
**Trigger:** Exact-source public563 run45866036841 executed1,110 named functions/56 suites and failed only startupShellClearPathsAndBothLayoutsRemainPresentationOnly at its old notification-envelope source string. Credential cleanup passed; publication/download were skipped.
**Cause and correction:** The new bounded red retirement receipt legitimately keeps a recorder envelope visible without retaining a real session. The old fixture still required the guard to mention only assistant/session/startup. Its correction preserves all three conditions and explicitly requires both the receipt binding and fourth visibility condition; no startup, capture or output implementation changes. Other1,109 functions passed, including native red views, off/reduced-motion, shared coasting and protected capture/delivery guards.
**Validation boundary:** The affected native fixture must execute by name again before the exact-source hosted gate retries. The existing local signed563 remains installed; this test/comment-only follow-up does not change its behavior or require another restart. Contributor comments were also corrected to the exact turn's GPT-6.1 Sol metadata; no Swift code/assertion changed in that attribution correction. Website extension stays held until public563 qualifies.
---


---
**Date:** 2026-11-26
**Trigger:** Ethan requested the same red entrance/hold/return for Cancel and Won’t paste as blue selections and magenta screenshots.
**Verified source contract:** Cancellation can remove a real session before a two-second visual acknowledgement finishes. Never retain a real session, transcript/audio or delivery owner for animation; keep one immutable presentation receipt with its original pulse deadline. A newer start/reset suppresses old receipts, and expiry must re-run existing panel-visibility guards rather than hiding a newer capture. Decorative visibility must not consume the next Start as an idle-panel dismiss.
**Implementation:** Build563 extends the existing shared pulse and renderer with red, including the existing0.6s full-colour hold and Reduce Motion. The session observes only genuine outcome transitions; repeated choices do not restart, normal-delivery reversal clears red, and late context remains saved without overriding the no-paste cue. Capture,600ms normal-stop tail, output policy and media/Voice boundaries stay independent. Native execution/install/public qualification are separate gates, not established by this source review.
---


---
**Date:** 2026-11-26T15:30:00Z
**Status:** Superseded by Ethan’s later explicit consistent pre-562 preference and build564. Preserve this record as historical evidence, not current tuning.
**Trigger:** Ethan says the rainbow still returns to base speed too quickly after typing, despite the earlier near-matched rates.
**Symptom:** Build561's exponential coast removed about81% of extra speed during the first second after the last input.
**Root cause:** Matching the acceleration and braking coefficients does not make an accumulating charge and an exponential coast feel equally long. The prior source used2.1/s braking; the user confirms its feel is still too abrupt.
**Fix:** Build562 keeps2/s build-up,200ms visual debounce,800ms continuation and the shared typing/speech controller, but uses0.8/s braking. About53% of extra speed remains one second after the last input instead of19%; stored charge retains the existing half-braking-rate relation for smooth resumption. No capture delay, frame clock or publisher changes.
**Guard:** Canonical Mini job20261126-152918-agent-flow-coast562-focus-35962c passed all60 named functions with verified output/cleanup: observable coast, continuous speed/phase at pause/resume, finite travel, uncapped sustained charge, identical typing/speech producers, loading hand-off, native outline/context frames, startup and capture/delivery safeguards. Ordinary universal562 was built froma368e76e; signed installation and exact-source hosted public qualification remain separate gates. The accepted0.6s context hold/entrance/exit remains.
---

---
**Date:** 2026-11-26T15:01:00Z
**Trigger:** Exact-source hosted 561 run 45840939899 executed 1,104 functions in 56 suites and failed only the real-clock Reduce Motion hold snapshot; cleanup succeeded, publication/download did not run.
**Symptom:** The late hold sample matched plain rainbow (difference fraction 0.0) while earlier hold/stillness checks and controlled native frames passed.
**Root cause:** The test stacked waits, redundant snapshots and optional PNG export within the newly shortened 0.6-second real-time window. The failure did not record actual capture time, so its precise scheduling/serialization share is unproven; do not infer a production paint failure from that late sample.
**Fix:** Test-only e5d91fb1 samples the still border earlier, reuses its first capture for the 120ms stillness comparison, then exports PNGs after timed captures. Every colour, stillness and automatic-expiry threshold remains; the hold assertion now reports actual elapsed time. Native production is byte-identical to the installed f8eb085d build561.
**Commit:** e5d91fb1c13b3b904cfc9f370a320d9dfdaabbbb
**Guard:** The canonical named Mini rerun passed, including moving/still real-clock visibility and automatic return to rainbow. Exact-source hosted qualification must run again after this fixture correction; no new app build/install is needed for tests/comments/lessons alone.
---

---
**Date:** 2026-11-26T14:31:00Z
**Trigger:** Ethan accepted the installed 560 fill/hold/exit, then asked for 50% of its full-colour duration, superseding his interim 70% and earlier one-second minimum.
**Symptom:** The approved animation held its solid context colour longer than he wanted.
**Root cause:** The design was correct; only the 1.2-second full-colour hold needed tuning.
**Fix:** da69263b halves the shared hold to 0.6 seconds, including the no-motion alternative. Both 0.7-second transitions, paint, phase, shared typing/speech coasting, off switch and capture/delivery timing stay unchanged.
**Commit:** 0cb24126ff312ac8af0b7ba5a9fcc52b16162300
**Guard:** The focused Mini run executed 60 named functions: 58 passed, including native colour/shape frames, real-clock animation, shared coasting, startup, stop-tail/media and Primary/Next/HUD-only contracts. Two tests retained old sampling assumptions: multiply/divide could sample infinitesimally before the endpoint, and a fixed sheen sample now landed in exit. Test-only 0cb24126 samples the exact endpoint and derives both sheen observations inside the shortened hold; both named reruns passed, with production byte-identical. Four native sequence sheets were inspected and 20 small phase proofs retained. Preserve the accepted entrance and exit when adjusting the hold; tests must sample the relevant phase rather than an obsolete fixed offset. Installation and exact-source public qualification are separate evidence.
---

---
**Date:** 2026-11-26T13:58:35Z
**Trigger:** Ethan clarified blue/magenta must fill the outline, remain fully coloured for at least a second, then animate back; separate replayed laps are rejected.
**Symptom:** Two separate colour laps returned to rainbow between launches; an earlier whole-edge flash had lost the animated entrance and exit.
**Root cause:** Loop-count assertions encoded an incorrect interpretation. A travelling arc alone never guaranteed a continuous fully coloured interval.
**Fix:** Opus5.5 first pass42371fff uses one0.7s fill,1.2s full-colour hold with a faint same-hue moving sheen, and0.7s return to the untouched rainbow. Root1fd00a69 preserves one opaque background plus one prior arc through repeated/simultaneous context replacements, without recursion, timers or a queue, and compares fractional expiry using the representable end Date. Shared559 coasting and all capture/delivery timing are unchanged.
**Commit:** c8ee5e071275c6b2fe928ee0b3a010286c8aaafd
**Guard:** Canonical Mini diagnostics first failed both rapid-replacement and exact-expiry checks on42371fff, exposing68/72 stops and a near-zero value at the deadline. Both passed on1fd00a69. That focus executed60 named functions:59 passed, including native Mini/Notch frames for both colours, shared motion/startup and600ms/media/Primary/Next/HUD-only guards. One paint fixture incorrectly required a moving spark to preserve monotonic partial-colour attenuation and feathered coverage to match hard edge timings. Test-onlyc8ee5e07 preserves the full nominal hold, no loss after opacity, partial entrance/exit and at least1s uninterrupted colour; its named native rerun passed. Production is identical across the follow-up. Native coverage was uninterrupted from0.670 to1.936s for both colours; twelve phase PNGs and four full native sequence sheets were inspected. Thin even stroke, open Notch top and black interior remain. No manufactured capture, screenshot, Voice or media control. Human taste/GPU/battery/live three-display acceptance not inferred; signed local install and exact-source public qualification follow separately.
---


---
**Date:** 2026-11-26T13:17:38Z
**Trigger:** Ethan reports slowdown still too fast and wants almost the same ramp-down as ramp-up.
**Symptom:** The visible rainbow lost momentum too quickly after typing; recognised speech uses the same controller.
**Root cause:** The earlier agent choice set braking3/s against response2/s, a50-percent gap despite describing it as a little faster. Later Stop/context edits had not overwritten that tuning.
**Fix:** Native927ac9bb keeps response2/s and uses braking=responseRate*1.05; stored-charge decay remains half the braking rate so resumed input cannot chase a target below its visible speed. Preserve200ms quiet debounce,800ms continuation, gains, unbounded chaining, phase integration and one30Hz decorative clock.
**Commit:** 927ac9bbfe26de5a778a99f95e6faace3c1d2612
**Guard:** All54 named native functions actually Passed with TEST SUCCEEDED, including observable easing-rate comparison, long charged-coast resume, producer-level typing/speech parity and protected startup/capture/media/delivery guards. The first Fleet wrapper still expected a renamed test and failed its metadata assertion; its failure receipt is preserved separately from the raw successful native result. The corrected expected-name validation passed without rerunning unchanged code. Ordinary universal559 was Developer ID signed and installed with five-second warning/cooperative all-session guard; exact runtime identity, signature/entitlements, icon, updater key, eight preferences and untouched legacy VoiceInk verified. Human feel and total long-chain rise/fall durations are not proven equal. Public qualification follows with the additive560 context correction.
---


---
**Date:** 2026-11-26T02:06:03Z
**Trigger:** Canonical21efc046 andce89a4cf: Sometimes clicking the stop button does not register; it just continues recording.
**Symptom:** Ethan reported that Stop sometimes continued recording; the existing centre-click test passed but did not cover clicks near its small painted edge.
**Root cause:** An isolated real-event native probe on unchanged557 ignored points14 logical points from the21pt circular control centre at0.5/0.85/1 scale. This establishes a small-target limitation, not the cause of Ethan's uncaptured episode or a main-thread stall. Saved info-level handler receipts were also unavailable; a bounded passive trace saw no new event.
**Fix:** Keep the21pt painted face and standard SwiftUI Button; add5pt layout-owned padding and a rectangular31pt hit region, preserving a separate gap before Cancel. Retain the existing disabled rules and real600ms microphone tail. Promote the existing user-action handler receipt to notice in bounded OS logging, without transcripts, polling or retries.
**Commit:** a46bcf91bb7d7084235d5aeaeded78fbc456c0d9
**Guard:** The new edge test failed on24137c34 baseline and passed after the change. All17 selected canonical Mini functions passed, covering real scaled edge/centre/resize clicks, disabled finishing/loading states, Cancel/gap/focus isolation, both layouts, pause/start/focus, shared outline and protected stop/media/Primary/Next/HUD-only contracts. A final layout rerun ond35820f7 also passed; eight inspected Mini/Notch frames cover recording, paused, finishing and transcribing. The fixture sets both phase and liveRecordingState because the UI reads the latter; phase alone must not be called a loading screenshot. The21pt painted symbol, spacing and readable Transcribing label remain intact. After promoting the handler log, its launch-reset source anchor was updated to notice without changing any ordering assertions; both affected startup/dismiss guards passed on678b6c69. Physical intermittent acceptance remains unverified.
---


---
**Date:** 2026-11-26T01:26:22Z
**Status:** Superseded by Ethan's later continuous-fill clarification: two separate coloured laps with a rainbow break are rejected. Preserve the animated entrance and exit, but fill the whole edge and hold its colour for at least one second. Historical native execution below is not acceptance of the two-lap interpretation.
**Trigger:** Ethan: come in in the same way as it did before with the animation; last longer, like one extra cycle.
**Symptom:** The longer context acknowledgement lost the animated entrance/travelling arc/exit Ethan liked.
**Root cause:** Build 556 interpreted longer colour visibility as a whole-edge hold and overrode the first-context entrance. Ethan explicitly rejected that interpretation in 2b0bd222; passing source/native checks did not establish design acceptance.
**Fix:** Restore the pre-556 lap curve and travelling paint byte-for-byte, retain the growing entrance, and replay the original 1s animation for two cycles. Keep Reduce Motion and the shared speech/typing motion controller unchanged.
**Commit:** cf6323cbe0cba8ff8985a66845fbee0d8bfbabc0
**Guard:** All 53 focused named native functions passed on the Mini, including original shape/fade guards, an extra-cycle wrapper guard, both-shape first-context entrance frames, shared speech/typing coast/resume, and protected stop/media/delivery contracts. Inspected native Mini/Notch entrance and second-cycle frames retain a thin sharp edge and black interior. No live capture or Voice control was generated.
---


---
**Date:** 2026-11-26T00:34:03Z
**Status:** Superseded by Ethan's later 2b0bd222 correction: retain the original animated entrance/travelling arc/exit and add one cycle. The 556 full-colour interpretation below passed its checks but was rejected in use; it is historical evidence, not the accepted design.
**Trigger:** Ethan requested at least about one second fully blue/magenta and the same reusable acceleration/deceleration system for speech and typing.
**Symptom:** Blue selection and magenta screenshot acknowledgements were too brief; a growing entrance could shorten the first complete colour signal.
**Root cause:** A travelling colour segment and an overlapping outline entrance do not guarantee a whole-edge colour minimum. The entrance overlap was found by source review, not a reproduced pre-fix native failure.
**Fix:** Hold the entire edge in the accepted context colour for 1.2 seconds while its head completes one lap, with short fades. An active acknowledgement takes priority over the ordinary entrance trim. Keep underlying rainbow phase and the existing shared typing/speech activity controller unchanged.
**Commit:** 9bcb2dd56d09733fd2a35e7daaaa918f5e8d96fa
**Guard:** All 52 focused named native functions passed on the Mini, including both-shape entrance frames, full-colour hold, Reduce Motion and production typed/recognised-speech coast/resume parity. Inspected native frames retain a black interior and thin sharp edge. Signed 556 installed with preserved settings; physical taste/GPU/battery acceptance is separate.
---


---
**Date:** 2026-11-25T15:52:45Z
**Status:** The3/s versus2/s braking coefficient is superseded by native927ac9bb after Ethan reported that slowdown still felt too fast. Preserve the verified200ms quiet threshold,800ms continuation, gains, integration and shared speech/typing contracts; do not restore the old coefficient from this historical receipt.
**Trigger:** Canonical073d825b: decelerate soon after stopping typing, a little faster than acceleration but smoothly enough to continue.
**Symptom:** Ethan wanted the shared typing/recognised-text rainbow to coast promptly after a pause and retain the chance to continue its chain.
**Root cause:** Visual speed and stored charge need different quiet-time policies. The first uninstalled555 draft reused a200ms brake threshold for retained charge, which would make slower continuous3cps typing plateau below1x.
**Fix:** ee47ab5d keeps the existing800ms charge-retention allowance, starts visible exponential braking after200ms at3/s versus2/s acceleration, and analytically integrates travel. New input keeps exact visible speed/phase plus remaining charge. Existing gains, one30Hz leaf, uncapped reverse processing and input/capture timing are unchanged.
**Commit:** ee47ab5db644f578447e348b174f79a4a5f6d1c7
**Guard:** All51 selected canonical Mini functions passed, including3cps and10cps long-chain bounds, speed/phase continuity and resumed charge, actual Mini/Notch render/off/Reduce Motion checks, startup/focus/context, real600ms tail/media order and Primary/Next/HUD-only delivery. Final source native snapshots were visually inspected: sharp thin edge, black interior and controls preserved. No manufactured recording, Voice toggle or message was sent. Physical taste and whole-machine GPU/battery are not established by these checks. Ordinary universal555 fromee47ab5d then built, Developer ID signed and installed through the five-second warning, cooperative all-session veto, kernel exit wait and atomic swap. Canonical running binary, hash/CDHash/signature, audio+Automation, updater key, icon, all eight protected preference values and untouched legacy VoiceInk verified. Exact-sourceee47ab5d public45649846366 then passed all1096 named functions/56 suites, signing, Apple acceptance/staple, immutable publication and download qualification. Independent ZIP/feed/checksum/native verification passed; extracted app removed without launch/install. Public ZIP SHA256 326aa5f88c7db9b1ded5c7603e1317e9733499e853b6e7a49010c8060b20d93f.
---


---
**Date:** 2026-11-25
**Status:** The first-edit-only visibility choice is superseded by569 at Ethan's2026-11-27 request. Preserve the asynchronous leaf, introduction and capture/focus safeguards described below.
**Trigger:** Ethan requested the fastest possible startup without losing functionality, an asynchronously introduced border that grows around the panel after typing starts, and an Astra startup audit.
**Verified:** Three natural installed553 focus requests took941,984 and1059ms. They succeeded on attempt2; associated Codex selection reads finished later. This does not isolate rainbow drawing as the cause, prove a Code-preselection wait, or establish a one-second timer.
**Fix:** 504d0626 keeps empty typing ready without mounting decorative geometry until actual text or an accepted context gesture. The outline yields its own mounting task, then grows one sharp path over0.45s on its existing30Hz clock; Reduce Motion stays still and the saved off switch removes the whole leaf. Capture-state eligibility remains separate from deferred display eligibility, so the first blue/magenta context pulse can create itself. The same source removes one identical .starting/recompute publication before audio startup; the first synchronous handoff, Mode, selection, journal and router setup remain.
**Guard:** 980c2221 fixes an actual native failure of the first draft: task modifiers on an empty Group had no child to mount, so the real panels had no border. A persistent transparent leaf owns that task. All48 named canonical Mini functions passed afterward, including actual full-card on/off and context pulses, controlled introduction/Reduce Motion frames for both silhouettes, real editor mounting/Code-preselection ordering, idle no-debounce, capture-tail/media and Primary/Next/HUD-only guards. Finished synthetic Mini/Notch frames were inspected: sharp edge, black interior, one-line version and unchanged controls. No live capture, Voice toggle, media action or message probe was generated. Physical startup speedup remains unmeasured. Local installation and exact-source hosted release follow separately.
---


---
**Date:** 2026-11-25T13:43:18Z
**Trigger:** Shared typing/recognised-speech outline momentum, followed by requests for gradual starts and a small, gentler speed increase.
**Symptom:** Source review found that a context pulse could replace the charged rainbow with its old clock. Ethan separately reported occasional fast starts/slowdowns; the exact reported phase was not independently observed.
**Root cause:** Pulse masking and underlying colour shared one coordinate despite different clocks. Input bursts also changed visible speed instantly, and loading reset accumulated speed to2x.
**Fix:** 8590c2b5 separates pulse-mask coordinates from actual rainbow colours and retains its live frame through loading. 01844023 analytically eases visible speed toward text-driven charge, with15-percent gentler input gains, preserving phase and speed at each input. Loading inherits accumulated speed before adding its existing uncapped acceleration. All timing remains value arithmetic on the same30Hz decorative leaf, not an input/capture wait. Voice and typing still share one value; the saved outline switch removes the whole leaf and its flashes in both styles.
**Commit:** 01844023605bcaa9f5c9c51e5349cfaf102994db
**Guard:** 38 named canonical native functions passed, including zero-strength pulse frame identity in live/loading branches, controlled moving/static frames, velocity/phase continuity, quiet decay, and real600ms/Primary/Next/HUD-only safeguards. 69ac4f6c then strengthened the long-chain bound to780x and reran that named function successfully; production is byte-identical in source to01844023. Ordinary universal553 built, Developer ID signed and installed through the five-second warning/cooperative all-session guard. PID13175, executable hash/CDHash, audio+Automation, updater key, protected preferences and untouched legacy VoiceInk verified. Public552 was cancelled during dependency preparation before publication; the earlier0d209fe1 candidate was never installed. No live capture, Voice toggle or message probe was generated. Physical feel and whole-machine GPU/battery performance are not established by synthetic tests. Exact-source hosted/public qualification follows separately.
---


---
**Date:** 2026-11-25T13:04:46Z
**Trigger:** Ethan requested a rainbow while typing that charges through continuous input, with recognised voice text using the same system.
**Root cause:** The outline excluded microphone-off composing and its recording motion had no relationship to accepted text activity.
**Fix:** 361e5705 adds one session-owned RecorderOutlineActivity value. Actual editor changes and new cumulative ASR byte growth feed the same charge; repeats/shrinking revisions and internal text clears do not add charge. Analytically integrated phase preserves colour at each input and at the existing reverse-loading boundary. A small per-event burst limit bounds large pastes/catch-up events without capping sustained input. Quiet time decays charge. Both mirrored styles receive the same plain snapshot on existing publications; no new timer, per-frame session update, transcript diff, geometry calculation or retained text history. Typing now lights the outline and can acknowledge real captured context; Pause remains unlit. Reduce Motion and the saved opt-out still win.
**Commit:** 361e570514057c84ca772d4cee789172fdc6f2f5
**Guard:** 34 named canonical Mini checks passed, including all7 new momentum functions, native moving/static charged frames, both typing panel styles, accepted context, real600ms tail/media ordering and Primary/Next/HUD-only invariants. Ordinary universal552 built separately, then Developer ID signed and installed through the five-second warning/cooperative all-session quit. Running PID/hash/signature/audio+Automation/updater key, protected preferences and untouched legacy VoiceInk verified. No live recording, Voice toggle or test delivery was generated. Whole-machine GPU/battery performance and Ethan's physical feel are not established by these checks. Exact-source hosted/public qualification follows separately.
---


---
**Date:** 2026-11-25T02:55:23Z
**Trigger:** Exact-source hosted550 qualification reported a pixel expectation failure before signing/publication.
**Symptom:** Hosted550 failed one processing-outline image expectation among1079 functions/55 suites, despite24 and191 focused checks passing.
**Root cause:** The image fixture compared two arbitrary wall-clock samples while processing was already at extreme uncapped speed. Those samples are not guaranteed to have different phases. The filtered hosted log did not preserve the failed Reduce Motion branch or pixel count, so it does not establish the exact runtime cause or a production animation defect.
**Fix:** 46dee6de adds one optional fixed frame date for native previews/tests; every production caller leaves it nil and keeps the existing TimelineView clock. The image fixture uses known distinct phase times, retains every pixel/interior/static threshold and its existing host-settling wait, and reports the moving/static branch separately. Build551 preserves uncapped acceleration and all capture behavior.
**Commit:** 46dee6deb0b7100f372b37d4df0c185da0dd6a8e
**Guard:** 24 exact-source canonical native functions passed, including both rendered motion/Reduce Motion arguments, the context lap, uncapped numerical derivatives/session timing and real600ms/media ordering safeguards. Ordinary universal551 build passed separately. No live microphone, Voice control or media probe was generated. The exact-source public551 gate45536457381 atd01e3753 passed1079 named functions/55 suites on GitHub-hosted macos-15, then Developer ID signing, Apple acceptance/stapling, immutable publication and the workflow download gate. The independently downloaded archive passed checksum/feed/native signature/notarization checks; its extracted app was removed without launching or installing it. Local551 remains verified from46dee6de; the public source differs only by learning documentation.
---


---
**Date:** 2026-11-25T02:29:44Z
**Trigger:** Ethan requested an Opus deep-dive of growing-text resizing without changing the recorder appearance.
**Symptom:** Long growing drafts remained expensive, and a standalone native preview prototype appeared faster but the real recorder regressed.
**Root cause:** The optimized same-process full-card ABBA comparison ran24 scenarios: at75k speech characters the native preview took169ms p95 intervals versus124–125ms for the original SwiftUI preview; typing was unchanged. A separate duplicate editor-height measurement also remained after the shared context height calculation.
**Fix:** fe06ffb6 restores the original SwiftUI preview and removes the native rewrite; retains all appearance and uncapped processing motion. Share both numeric context/editor heights in the bounded16-entry current-session cache; stale, ambiguous or unsupported geometry uses the original fallback. Mini and Notch use their actual logical widths. The actual-wheel fixture now awaits queued AppKit completion without blocking the main actor; all offset, drag, click and focus assertions remain.
**Commit:** fe06ffb6015f4a2cc55c07f9db653331f809f081
**Guard:** 191 named native checks passed, including108 text/geometry combinations and stale/protocol dispatch. A separate exact-source finite3-card diagnostic passed:75k repeated context/editor reads ~0.0035ms each versus ~66ms uncached typed measurement. Cold measurement/rendering remains length-dependent; timings are not GPU frames. The diagnostic Notch width was corrected, so separate runs do not establish whole-card timing causality. Signed universal550 installed through cooperative quit with settings preserved.
---


---
**Date:** 2026-11-25T01:42:50Z
**Trigger:** Canonical prompts8d7fc9f7,46d4388b ande41e0695 successively requested more energy, acceleration and then no top-speed cap.
**Symptom:** Ethan wanted loading motion to keep accelerating beyond what a display can resolve and explicitly rejected the proposed6x cap.
**Root cause:** A bounded smoothstep ramp intentionally plateaued, which no longer matched his corrected request.
**Fix:** Source43a0ddf2 uses quadratic speed2+1.5t² and its integrated cubic travel, with no chosen top speed. A session-owned processing timestamp is shared by Mini/Notch and retained across transcription/enhancement, never begun by Stop acknowledgement or the real microphone tail. The existing30Hz leaf and static Reduce Motion remain; faster colour travel does not request more redraws or imply actual transcription progress. The capped9e23b313 candidate was never installed.
**Commit:** 43a0ddf23344af45db7041c52dec01e9c47c7052
**Guard:** Source9e23b313 passed193 named canonical functions covering the shared session timing, entire typing/native preview and relevant capture/routes/media. After the explicit no-cap correction,43a0ddf2 passed24 focused functions including uncapped/increasing-rate math through long waits, session timestamp lifetime, actual moving/static native frames, context acknowledgement and600ms/media guards. No live capture/control test was generated. Final signed installation and exact-source hosted release remain separate.
---


---
**Date:** 2026-11-25T01:29:30Z
**Trigger:** Ethan requested faster anti-clockwise rainbow motion while transcribing.
**Symptom:** Transcription activity used the same clockwise rainbow pace as recording.
**Root cause:** The outline leaf had one normal flow rate.
**Fix:** Processing passes a copied state into the existing outline leaf: a2.5s anti-clockwise lap versus the existing5s clockwise recording lap. Reuse the same30Hz clock, preserve static Reduce Motion, and keep context acknowledgement timing in its original moving frame if processing begins mid-lap.
**Commit:** b47ee6f56655ad2d37fb746211ee70119df7d0ee
**Guard:** Direction/speed math and actual moving/static native frames passed in the57-function exact-source548 gate and191-function549 follow-up. Signed548 is installed with600ms real tail, reader OFF and transcript auto-queue OFF preserved. The548 public gate failed before signing/publication (1075 functions/55 suites; scroll fixture plus outdated notification source signature), so public547 remains the last qualified release at this entry.
---


---
**Date:** 2026-11-25T01:29:30Z
**Trigger:** Ethan asked to deep-dive growing-text lag with Opus while preserving the appearance he likes.
**Symptom:** Very long changing drafts still stalled the read-only preview after geometry measurements were shared.
**Root cause:** The whole SwiftUI Text preview was rebuilt and re-typeset on each changed draft. Native three-window ABBA prototype comparisons found a substantial long-draft cost beyond cached geometry.
**Fix:** 0bfe1cfa replaces only the read-only preview with a persistent TextKit2 NSTextView, retaining full chronological text, shared context colours, TTS annotations, native scrolling, drag/click surface inside its document and the separate typing editor. Unchanged content does not replace native storage or snap manual scrollback. Never access its legacy layoutManager, which switches engines.
**Commit:** 0bfe1cfa22c885424c483c76ec799c309d6c997d
**Guard:** Final7921f6c6 passed191 canonical Mini functions: all four new preview cases, complete typing suite, unchanged real drag/wheel assertion, appearance/colour, Stop/IME/focus, Primary/Next/HUD-only and media guards. Async tail/resize fixtures use the existing monotonic completion helper, releasing the main actor for queued AppKit work; nested synchronous RunLoop waits blocked that work. A finite optimized component prototype at75k characters measured about78ms p95 intervals versus255ms for SwiftUI; this is not a whole-app/GPU or physical acceptance claim.
---


---
**Date:** 2026-11-25T01:29:30Z
**Trigger:** Ethan and Opus investigated growing-text resize lag; do not treat a visual height cap as a CPU bound.
**Symptom:** Text height measurement grew more expensive with long paragraphs despite a220pt display cap; mirrored cards repeated identical measurements.
**Root cause:** TextKit still shaped the full paragraph; returning a capped height did not cap layout CPU. Repeated callers measured before a later window-resize guard.
**Fix:** b65b495a memoizes exact numeric context heights per session and geometry (maximum16 entries), invalidates for speech/typing/context changes, and shares the result across cards, host and warning reservation. Editor frames share one measurement. Existing warning window repositions on visible envelope changes, including those inside the host minimum, without resetting its timer or replaying sound.
**Commit:** b65b495ae8a9790ff90f8d7861848c3703ac38dd
**Guard:** Cold extracted production measurements scaled from about0.2ms at500 prose characters to15ms at50k and62ms at200k. Isolated real-card diagnostic at b47ee6f5 measured three identical75k reads around68ms uncached versus below0.01ms cached. Native geometry equivalence, growth/shrink/invalidation, warning identity/position and capture/delivery guards passed. CPU/update intervals from diagnostics run alongside interaction fixtures are contaminated; keep timing diagnostics separate from native event fixtures and distinguish cadence from GPU frame time.
---


---
**Date:** 2026-11-25T01:29:29Z
**Trigger:** Ethan requested immediate compact Stop with real600ms waveform tail, readable Transcribing and less repetitive Telegram paste.
**Symptom:** Stop waited for the real microphone tail before visibly shrinking; retained assistant context could still reserve a hidden panel.
**Root cause:** Presentation followed hardware capture state, while assistant visibility and recorder envelope consumers had separate gates.
**Fix:** Accepted Stop uses a presentation flag shared by Mini/Notch context, controls, host height and warning reservation. Flush IME/editor state without sealing the final typed run, keep actual waveform during real capture tail, and seal only at hardware close. Processing labels reserve readable width instead of shrinking text. Telegram automatic formatting keeps one full inline timeline because a remote recipient cannot be assumed to read a Mac-local file.
**Commit:** ea0bf7b7b649fdcd25b100539a383889131d2b09
**Guard:** Public547 at exact source passed1070 named functions/55 suites in45512942895, Developer ID signing, Apple Accepted/stapling, immutable publication and hosted download gate. Independently downloaded ZIP hash and native verifier passed without opening the app. Retained-assistant Stop geometry follow-up b65b495a and final549 native guards passed. Earlier546 also completed1061/54 and independent public validation.
---


---
**Date:** 2026-11-24T22:25:09Z
**Trigger:** Ethan requested removal of the crossed-out skip button, one-line version/build and a right-side Mode chooser.
**Symptom:** The one-line recorder version painted under Stop in the compact native render.
**Root cause:** The old28pt minimum frame remained outside fixedSize, so the full identifier could paint beyond its assigned slot. A single modifier-order change corrected the controlled render.
**Fix:** Source958714b3 reserves the whole identifier with fixedSize outside its minimum frame. The same batch removes the skip-processing component and its HUD-only bindings/protocol shim, preserves real session/pipeline bypass, and moves the existing Mode chooser right. Ethan’s cloud icon is the configured Mode icon, not a separate voice/provider control.
**Commit:** 958714b32b63e3b58c1a0a693985cfe7a2426c9c
**Guard:** Source98c42107 passed270 named canonical native functions, including the entire121-function typing suite,22 waveform and10 outline cases. Final958714b3 passed13 affected layout/version functions and inspected compact Mini/expanded Notch renders. Signed universal546 was safely installed through the real5s warning, all-session cooperative Quit and verified rollback; entitlements, updater key, canonical readiness and protected settings passed. Exact-source hosted public qualification remains a separate pending gate.
---


## 2026-11-24 — Bound asynchronous test completion by elapsed time

The hosted build 545 full suite ran 1,061 functions in 54 suites. All six
previously failing build 544 functions passed, including actual recorder scrolling
at all three scales. Five other functions exposed short positive-completion
assumptions: a 10,000-yield budget ended after 22–24 ms, fixed 40/80 ms sleeps
preceded focus/finish completion, and an artificial 60 ms typing window expired
while the loaded runner resumed after 405 ms. These observations do not establish
a product timing defect.

Source `3970fe7df5bad4566ee68674e330e39999dac733` changes tests only. The existing
main-actor completion helper is shared, uses a five-second monotonic deadline and
suspends for 5 ms only while the required condition is false. The separate async
Voice predicate helper follows the same deadline contract and returns false on
cancellation. Genuine typing preparation is held by an explicit completion gate,
with the production-default zero artificial interval. Exact policy, call identity,
post counts, virtual 300 ms spacing, focus and cancellation assertions remain.
Negative checks that exercise a canceled timer keep their observation interval.

The canonical Mini action passed all 237 selected named functions: the complete
121-function typing suite, all 13 new Voice cases, existing Voice/paired ownership
and selected Primary/Next/HUD-only/YouTube guards. Every newly failing hosted
function passed. Production build 545 and its installed settings were unchanged;
the exact-source hosted full release gate remains separate.

## 2026-11-24 — Space Voice commands and keep the chosen microphone reader dormant

Ethan explicitly chose a 300 ms gap between paired speaker/microphone shortcuts at
Start and Stop, and left microphone/UI-state reading OFF. The missing/false
`VIPPVoiceMicrophoneStateReadsEnabled` preference gates the production AX entry,
150 ms post-toggle readback wait, and launch/activation exposure observers. Keep
the parser dormant for a future explicit enable. This does not change H Chat's
separate explicit controls, add a settings UI or re-enable recording recap messages.

Record a posted speaker command with a monotonic clock and wait only the remaining
gap before the microphone command. Each command's down/up pair remains immediate.
The existing 400 ms Primary paste-to-Return allowance is separate and unchanged.
Recheck local and pending paired ownership after the new suspension: a queued Start
inherits the existing mute, and cancellation before a replacement applies must
settle inherited speaker ownership only when no local request remains. Validate
the exact call again at dispatch; never restore onto a replacement call or retry
an unverified toggle. Cooperatively deferred Quit still waits for restoration.

Natural build 544 diagnostics showed sequential speaker/mic posts rather than an
intentional inter-command gap. Some post-reads reported listening, which caused
the old coordinator to acquire no inverse ownership. A stale UI read does not
prove the audio remained listening. Direct toggles also cannot establish a manually
muted starting state or native acceptance; the requested spacing is not by itself
proof that the live reliability symptom is resolved.

Integrated source `cbfd0984fecdc46c0a2b4ded2b720456dd7564d3`, build 545, passed all
112 selected canonical Xcode functions, including all 13 new virtual-time cases,
existing speaker/microphone/reader/preparation/paired ownership and neighboring
Primary/Next/HUD-only/YouTube guards. An older rapid-cycle fixture now explicitly
settles a completed pause, retains its exact three-post assertion, and proves one
final inverse with four posts and listening/unowned state. Dedicated controlled-gap
cases separately cover overlapping intent. No product wait was added for the test.
No live Voice control, recording or recap probe was generated. Safe installation
and a later natural recording's audible acceptance are separate verification steps.

## 2026-11-24 — Represent microphone sound without a decorative waveform clock

Ethan described the old waveform as "just like a random animation". Its bars
multiplied one smoothed level by a clock-driven sine ripple and centre bump. The
requested Opus first pass replaced it with one shared, fixed 1.5-second history:
15 completed 100ms slices and one current slice, newest at the right. Every captured
buffer contributes RMS energy and actual frame duration through the existing lock;
RMS is computed after unlocking. One coalescing 33ms meter tick publishes changed
snapshots only, and one Canvas per small status subtree draws the bars. The old
unused per-buffer meter/smoothing path was removed. No callback allocation,
logging, dispatch, extra audio capture or provider work was added.

Keep the fixed −54/−12dBFS display scale, no invented ripple or adaptive boost,
flat digital silence and stepped Reduce Motion. Real room noise above the floor
remains visible. Capture start/resume clears history; pending energy resets when
hardware closes. An older stop/pause finishing media work must not clear a newer
active timer's waveform. Long coalesced reads retain their fractional audio-time
phase while processing only one history's worth of slices.

Native source f8244762, build544, passed all54 selected canonical Mini cases,
including22 waveform checks, real Mini/Notch renders at50/85/100%, the outline and
mandatory capture/delivery/media guards. A finite offline replay used496 measured
windows from an existing saved input recording; no new microphone capture,
playback or API transcription was started. Independent static Opus performance
review found no confirmed defect and identified measurement gaps rather than
proven regressions. The duplicate dominant-channel scan predates this change.

The opt-in RecorderPerformanceMeasurementTests diagnostic then measured three real
cards in an optimized test host. Exact source a13d76ee passed six180-tick scenarios:
waveform CPU was about1.5 percentage points of one core above the7.55% test-host
baseline across all three cards. Waveform plus outline used24.47% of one core.
With a75,210-character growing transcript, baseline34.35%, waveform35.54% and both
37.51% showed that the long-text cost also exists without these visuals. Its
observed update gaps were under100ms in this finite run. Three-card outline path
and gradient construction during resizing peaked at0.63ms across50/100% HUD scales
with Retina geometry. These are native synthetic-level measurements, not a GPU,
WindowServer, battery or physical multi-display capture profile; do not overclaim.
No visual retuning was warranted by the evidence. Keep the current look Ethan likes.

The signed universal544 was installed through the five-second warning, ordinary
all-session Quit veto and verified atomic replacement. Readiness, Developer ID,
audio/Automation entitlements, Sparkle key and protected settings were checked;
Scarlett input, real600ms tail, disabled transcript autoqueue, Voice ownership,
YouTube ordering, Primary/Next/clipboard and HUD-only partials remain unchanged.
The official VoiceInk app was untouched. Public qualification is a separate gate.


## 2026-11-24 — Native interaction fixtures must await their own completed actions

The hosted build 544 gate executed 1,048 functions but reported 12 issues in six
older scroll, shortcut and focus functions. Fixed 20–120 ms sleeps let assertions
race actual main-actor handoffs under that load. Preserve all state, route, count
and cancellation assertions; await the positive postcondition with a bounded
deadline instead. The pending-transcription fixture uses the same injected decision
continuation as `pendingPrimaryReservationUsesOriginalStartDeadline`, rather than
assuming a real timer fires within 50 ms. These are test-only changes, not added
product delays or a change to the Primary decision windows.

The wheel fixture also needs a real window-associated event and AppKit dispatch
context. The public `NSEvent.mouseEvent` factory supplies the owning window; its
public CG event can carry wheel fields. Window identity alone still failed at
50%/85%; direct `NSApp.sendEvent` still failed at 50%. Posting this owned wheel,
dequeueing it through `nextEvent` and asserting that it is `NSApp.currentEvent`
before dispatch passed the real scroll-offset assertion at 50%/85%/100%. This
follows the event-queue pattern already used by the native History Copy fixture in
`MainWindowPresentationTests`; no private field or production scroll change was
used. The event factory is new fixture code, not proof of a physical wheel test.

Exact source `41de5ec14c397474c06d1db87b98f6a7af12a38b` passed all 122 selected
canonical Xcode cases: the entire 121-function recorder typing/interaction suite
and both arguments of the pending-transcription test. All six previously failing
functions passed. This diagnostic does not replace the exact-source full public
release gate or establish which prior native event state caused the old failure.

## 2026-11-24 — Keep the recording rainbow thin and even after HUD scaling

Ethan's "rainbow thing" is a live microphone signal on every Mini and Notch card,
controlled by Interface → Recording Outline and on for a missing preference. An
explicit saved false survives restart and backup restore; an older backup omitting
the field preserves the current choice. Won't paste changes delivery, so its real
capture/gesture window and approved microphone tail remain lit. Starting, Pause,
microphone-off typing and processing stay unlit. Streaming text remains HUD-only.

The requested Opus first pass supplied the perimeter colour flow and leaf-only
30 Hz schedule. Ethan subsequently requested a thinner border with no blur or
colour fading into the black panel. Keep one sharp stroke, a static Reduce Motion
branch and the shared card silhouettes; do not restore the original bloom/core.

A logical 1pt stroke alone is insufficient at the default 85% HUD scale: screenshot
pixels showed solid horizontal rows and fainter split side columns. Align the
Canvas origin and bounds to final backing pixels, account for HUD/display scaling,
and align the stroke path too. Moving only the path left a fractional Canvas layer
softened during compositing. Omit the Notch's explicit closing top segment instead
of masking that line: resampling leaked a faint full-width row through the mask.

Native source `fb669a4c38491774272947f23e6529c480015d47`, build 543, passed all 23
selected canonical Mini tests, including real Mini/Notch appearance, 50%/85%/100%
scaled coverage with fractional placement, standard/Retina geometry, motion and
Reduce Motion, saved preference compatibility and the Primary/Next/HUD-only/YouTube
ordering guards. Visual inspection confirmed a clean open Notch and even Mini edges.
A signed universal 543 was installed through the five-second warning and cooperative
all-session quit; actual readiness, signature, entitlements and unchanged saved
Scarlett/600ms tail/autoqueue-off settings were checked. No synthetic recording,
Voice control or media playback was started. These checks do not prove new physical
recording or every Retina display's live appearance.

The broader Mini suite still has an unresolved pre-existing synthetic scroll-check
failure: the full 542 run executed 1,023 cases and failed only
`transcriptDragMovesPanelWithoutBreakingClickOrScroll`. It passes in the focused
selection but fails within the entire typing suite too. Pointer-window hints,
receiver-coordinate changes and a yielding bounded scroll wait did not resolve it;
all speculative fixture changes were reverted. Do not claim a full-suite pass or
change production scroll behavior from this evidence alone.

## 2026-11-24 — Fully hosted public signing and exact-source qualification

[Agent Flow v2.0.540](https://github.com/EthanSK/AgentFlow/releases/tag/v2.0.540)
was built, tested, Developer ID signed, Apple notarized, stapled and published entirely
on a GitHub-hosted Mac in [run 45442964246](https://github.com/EthanSK/AgentFlow/actions/runs/45442964246).
All 1,015 named tests in 49 suites passed for exact source `91975cec99c30466eeca31e42fa7f10ea56f6cf8`
and build 540. The workflow downloaded the public assets and verified their hashes;
the public `release.json` independently matches that source. Existing Developer ID,
Automation/audio entitlements and Sparkle updater identity were preserved. This
qualifies public distribution; it does not restart the separately installed local app.

Select the workflow's verified Xcode 26.3 toolchain on the hosted macOS 15 image.
The parked-child fixture must use the installed Apple Command Line Tools Python
runtime directly when available: the `/usr/bin/python3` shim selected a missing
Xcode Python in the earlier hosted run. This changes the test fixture, not the
production helper trust boundary or readiness deadline. Keep the removed
`build-public-on-fleet.py` release route retired; local Mini development remains separate.

Parse the raw signed entitlement plist and require Boolean `true` values. Do not
grep `plutil -p` display text: macOS 15 prints true as `1`, which stopped the previous
release after successful notarization. The strict typed parser passed eight focused
release-signing checks and [a real hosted public-app probe](https://github.com/EthanSK/AgentFlow/actions/runs/45442126131)
before full qualification. All signature, Team ID, runtime, timestamp, universal
architecture, stapling and Gatekeeper checks remain mandatory.

## 2026-11-24 — Spoken backspace edits speech before final delivery

Ethan's “backspace, backspace” means remove one preceding dictated word per
command, rather than paste those command words. `SpokenBackspace` is a pure local
reducer shared by the recorder preview and final pipeline. It recomputes from the
complete provider partial, so revised or repeated callbacks cannot execute an edit
twice. It never sends a deletion key to another app. Standalone case/punctuation
variants are commands; “literal backspace” retains the word for ordinary discussion.
Raw/skip and personal-note output remain literal, as do keyboard text and selections.

Retain original provider partials and capture anchors as recovery evidence. Remap
copies of the context anchors to the surviving speech words before preview,
enhancement input, archive and delivery; otherwise deleting words shifts a captured
selection or typed run into later speech. Capture-end typing still follows all
speech. A command-only result is empty and must not paste or auto-send.

Native source `ed783433` / build 540 passed all 1,015 named tests in 49 suites
through the canonical Xcode action on the Mini. This includes the four spoken-edit
fixtures, the full production pipeline across all three routes and raw mode, the
HUD revision/cache case, and existing Primary/Next/HUD-only/YouTube ordering guards.
The Developer ID build was installed through the five-second warning and cooperative
all-session idle quit, preserving the 600 ms tail, media preference, Scarlett input
and disabled dictated-text queue. Ethan subsequently reported that the feature
seemed to work in normal use; basic spoken acceptance is now recorded. This does
not add instrumented evidence for every recognition variant or delivery surface.
Public binary qualification is now complete in fully hosted run 45442964246 for
v2.0.540; see the hosted-signing entry above. Keep the personal-Mac release route retired.

## 2026-11-24 — Disable the automatic Voice recap producer, not the recipient monitor

Ethan asked at 12:48 UTC to turn off the queued "Recording stopped" messages.
The recipient paused a Codex monitoring goal, leaving Agent Flow's producer active.
The later speaker-button request was separate; its successful toggle fix did not
remove automatic recap generation. Repeated receipts in build 538 proved that gap.

Remove the recap formatter, interval batcher and queue-delivery implementation.
Retain the capture coordinator's local metadata diagnostics and audio ownership;
ordinary dictated prompt delivery continues through its existing separate path.
Old queued/delivered messages and receipts remain historical evidence. The source
contract test rejects reintroducing the producer into the diagnostic sender.

Build 539 passed 53 named Mini tests in five suites, including the recap guard,
microphone/speaker cases and the ordinary Primary/HUD delivery guards. The signed
local build is installed and running; its binary retains the local diagnostic
message and no longer contains the recap sender/notice types or instructions.
No new recording or Voice call was started to test this removal.

## 2026-11-24 — Send the recording speaker shortcut directly

Build 537 could identify the active Voice call and still skip its output shortcut
because its 120 ms Voice control read did not find a live control. Ethan requested
direct dispatch of the configured output shortcut. The [Voice controls reference](.agents/skills/learnings/references/codex-voice-accessibility.md#recording-speaker-shortcut)
owns the current dispatch and reporting contract. The older speaker visibility
and manual-state requirements below describe the historical implementation.

Build 538's focused Xcode run passed all 52 tests in three suites on the Mini.
The tests cover missing speaker controls, one toggle per capture boundary,
call replacement, missing bindings, disabled automation, microphone handling
and attempts distinguished from observed output. An actual Voice call with
another chat selected still needs an attended audio check.
The Developer ID local build was installed through the idle-only restart and
answered the app readiness check with the same signing requirement and updater
identity. The verified build 537 rollback is retained.

## 2026-12-02 — Keep the Bridge status drawing flat

Ethan replaced the perspective silhouette with a flat side elevation and
asked for a larger opening below the cables. Build 15 uses a single
horizontal deck, two equal upright portal towers and bold diagonal cable
spans with a deeper clear opening. Check the 18-point icon at 1× and Retina
under Aqua and Dark Aqua with the exact packaged template. A separate live
menu-bar crop establishes the installed appearance in the user's current
theme without changing system appearance.

The resource-only install preserved the executable payload, Bay Day app icon,
attached menu rows, native host, extension, preferences and foreground.

## 2026-12-02 — Make the bridge-only silhouette legible at menu-bar size

Ethan reported that the symmetrical build 13 silhouette looked like an alien
face from a distance. The build 14 template gives the Golden Gate motif a
continuous deck, separated portal towers, broad diagonal cables, and a slight
perspective. Check the packaged 36-pixel mask at both rendered display scales
in light and dark; then verify the actual live menu bar at its current scale.
A centered bounding box or enlarged proof alone does not establish recognition.

The signed resource-only update matched build 13's executable payload and
the Bay Day app icon. The same exact status-item crop at each build and the
attached Accessibility menu confirmed the intended visible change and preserved
menu contents.

## 2026-12-02 — Make the Bridge status mark a bridge alone

The Bridge's native 18-point slot keeps its 36-pixel monochrome template.
With the surfer removed, the suspension bridge occupies a centered 34 by
30 pixels of that canvas. The resource-only personal build 13 reused build
12's signature-stripped executable payload and exactly preserved the Bay
Day app icon. The installed status item was visually checked in a tight
native crop, and its attached Accessibility menu matched build 12 exactly.
Wait for the status item to appear after background launch before attempting
visual verification. The Bridge process can be present before its item is
available through Accessibility.

## 2026-12-02 — Open Agent Flow from the menu version row

Build 583 uses the exact runtime-version label as a button for the installed
app's existing `focusMainWindow()` action. Verify the actual row against an
already registered but minimized background window: a click while that window
was already visible proved action delivery, but could not show that it restored
the window. The real build 583 click revealed the same owned window, left one
main window, closed the menu and preserved the original foreground. The Bridge
helper has no native main/control window and keeps the informational header.

## 2026-12-02 — Show the running version in both menu bar menus

In main build 582 and Bridge build 12, each informational first row read its
running bundle's `CFBundleShortVersionString`. The build number lives in
`CFBundleVersion`. Bridge's personal and public package versions come from their
respective extension manifests. Validate a public package against its own manifest and an installed
dropdown against its own plist, especially when those versions differ.

Bridge build 12 uses the approved larger suspension span and surfer in the
existing 18-point slot. The Bay Day app icon is the same export as build 11.
The actual menu exposes `Agent Flow Bridge 0.2.21` disabled, six status rows,
and `Quit Agent Flow Bridge` with Command-Q. Main build 582 displayed
`Agent Flow 2.0` disabled and retained the existing `Quit Agent Flow` action.
Build 582 exports the original surfer and board from `design/agentflow-surfer.svg`
as a 44-pixel template for the main app's 22-point slot. The colored app icon
and recording feedback retain their existing inputs. The Bridge artwork keeps
its separate source and build.

Both native menus expose their rows through Accessibility while closed, for
passive verification of title, order, enabled state, and shortcut. The actual
opened menus were also verified with their visible rows and dismissed through
each menu's own cancel action. Foreground and settings were preserved.

## 2026-12-02 — Give Agent Flow Bridge its own Bay Day artwork

The approved Bay Day vectors live in `companions/youtube-bridge/artwork/`.
The app icon shows the surfer below a suspension bridge. The 18-point template
uses a bridge and wave for legibility in the menu bar. Generate both bundle
resources with the companion's pinned `scripts/generate-icon.sh`. Two clean
exports produced identical bytes. The main app keeps its own surfer artwork
and export path.

The full companion tests and package passed on the Mac Mini. The signed local
0.2.21 build 11 update reused the build 10 executable payload. macOS resolved
the Bay Day app icon from the installed bundle, and the live status item drew
the bridge-and-wave template. The running Agent Flow process and the browser
extension and native host files were preserved.

## 2026-12-02 — Use the Agent Flow surfer in the Bridge menu bar

At companion build 10, Ethan asked for a menu-bar version of the existing
Agent Flow icon. The marked rider and board from `design/agentflow-surfer.svg`
provided the 18-point macOS template at that time. The menu retained the player
and connection status readouts, and the icon kept its accessible name.

The public companion tests and package passed on a Fleet Mac. The stable-signed
menu-only update displayed the surfer in the actual menu bar. The native host
and browser extension stayed on the existing video protocol and assets.

## 2026-12-01 — Fill the recorder row with measured waveform history

The waveform used a 73-point canvas with flexible space around it. That left
much of the bottom row empty when the Mini transcript expanded. Give the live
waveform the space left by the controls and give Notch its spare right-wing
space, leaving the camera area clear. The Canvas uses the width it is already
given, adding measured 100 ms slices at the existing bar thickness within a
fixed 160-slice ring. There is no new geometry feedback, audio-thread work, or
animation clock. Mic-off, paused and processing rows retain their own status.

Ethan asked for the space before his first sound to be blank. Leave zero-level
slices unpainted, including idle, while preserving each slice's position in the
audio history. The time between sounds still scrolls through the same reserved
row, without decorative dots or any change to the measured loudness floor.

## 2026-12-01 — Dispatch browser playback at accepted recording actions

Ethan asked for video Pause and Play first when clicking the recording button.
Post the existing browser pause at the committed Start, before rendering the
startup HUD, and release the owned browser pause at accepted Stop, before the
real microphone tail. Chrome still decides whether to act on the same video
using its existing playback ownership. The 600 ms tail, hardware timestamps,
Spotify, and Codex Voice use their own boundaries. Speaker audio from the
resumed video can reach an open mic during that tail.

The recording start ID owns both browser notifications. Canceling a reservation
or failing to start settles the exact ID. A later hardware stop cannot repeat
the release, and explicit preserve-playback stops still clear ownership without
playing the tab. An explicit keyboard-only start has no browser pause until
its first microphone enable. Keep ordinary capture pause/resume and the Primary
click classifier separate.

The Codex pane-focus helper also listened to the old recording broadcasts.
Mark the browser commands with a notification object and retain separate
post-hardware capture signals for that helper. The current native bridge
observes the same names with no object filter. The focus helper still accepts
untagged broadcasts from older Agent Flow builds and ignores the early ones
so a change in video timing cannot interrupt its microphone-tail focus guard.

In one natural recording on installed build 578, the existing bridge confirmed
Pause after 58 ms and Play after 47 ms on the same video, measured from Agent
Flow's native Start and Stop handler entries. These timestamps exclude mouse
gesture recognition. The 600 ms microphone-tail preference remained enabled.

## 2026-11-24 — Release YouTube playback before restoring Codex Voice

`Recorder.stopRecording` closed AUHAL, then awaited the same-call Voice stop and
restore work before notifying the YouTube helper. Those separate bounded control
readbacks therefore held the video paused after capture had already ended.
Finish the existing owned media lease and post the single YouTube stop edge after
hardware closes and any pending pause settles, before awaiting Voice restoration.
Keep the hardware `stoppedAt` value for the Voice event; notification dispatch is
not proof that the browser actually resumed.

This does not shorten the separately configured 600 ms live microphone tail or
the user's media-resumption preference. Resuming playback while that microphone
tail is still live can record the video. Preserve clipboard-only playback
disposition, pause/resume's no-media contract and the same-call Voice safeguards.
`recorderResumesYouTubeBeforeAwaitingVoiceRestoration` pins the recorder ordering.

Build 537 from `45997a01` passed all 1,019 named tests in 49 suites, including that
ordering guard and the existing tail/playback ownership checks. The signed local
build was installed through the cooperative idle guard. Its separate universal
public release was notarized and downloaded back with SHA-256
`c0c0469a209cbde2d248c2b98ca094b48ba5a36658b544ba8a85c124b66ac3e6`.
Actual browser-resume timing during a natural capture remains unverified.

A later read-only check of four natural recordings on build 539 confirmed that
the same paused YouTube tab resumed on the first attempt 19, 8, 13 and 13 ms after
the bridge received recordingStopped. Both the bridge and the actual player
reported playing; the content script awaited `video.play()` and checked player
state. This verifies prompt playback after capture ends, not at the physical Stop
press, and preserves the separately requested real 600 ms capture tail.

Ethan then explicitly kept the real 600 ms microphone tail. His reason is the
observed improvement at the END of transcripts when he leaves capture running
longer, even without saying anything more. Do not reduce that requirement to
catching a final syllable. More processing time is his hypothesis, not a verified
cause. Synthetic silence is not implemented or approved as its replacement.
The current GPT Live path uses manual commit and waits for the final transcript;
OpenAI's transcription guide does not require server-side silence detection for
that model. Padding, elapsed capture time and finalization are separate variables;
no quality comparison here establishes them as interchangeable.

## 2026-11-22 — One timestamped Voice recap notice, using normal Desktop queue delivery

Build 535 (`8f7cae74`) produced actual start/stop metadata in the exact owning Voice
chat, including across restarted calls. CLI producer acceptance did not establish
timely delivery: active-chat notices accumulated as queued cards with manual Steer
controls. One item per lifecycle edge also created a backlog, and the generic first
line hid the difference between start and stop. An initial no-queue correction led to
a safe rollback to 534; no existing queue items or unrelated messages were removed.
Ethan then accepted a one-off normal queue test (producer accepted in 0.128 seconds,
arrival about 3.85 seconds after the request) because original timestamps are preserved:
"that's fine for what we need. Let's just go with that then". He explicitly requested
restoring 535's automatic notices immediately while the one-summary work continued.

The accepted route is ONE completed capture/mute notice to the frozen Voice chat,
not separate start/stop cards. Include original event/control-observation times and
separate queue-request/acceptance observations. A private event-only receipt is created
exclusively before queueing, then updated with the producer confirmation; the same ID
cannot automatically enqueue twice even after failure or uncertainty. Receipt metadata
never includes dictated text. The separate original dictated-text queue stays disabled.
Recap instructions compare event/send/receipt times with assistant speech evidence,
prefer actual audio mute boundaries, disclose approximate transcript-frame timing, and
require current same-call speaker evidence before claiming audibility. Historical UI
state alone is insufficient; unknown/muted output means written recap or deferred speech.

Normal Desktop installation/launch remains required. The shared-server proposal was
removed. The installed Desktop's actual Voice frontend calls `thread/realtime/appendText`
through its own manager with `threadId`, `role` and `text`. This proves a real internal
RPC, not a standalone CLI command or external API. The inspected server is private
stdio, the control socket is absent, and exposed app tools offer no append-text entry.
The app-tools socket requires genuine agent caller/turn provenance and must not be
impersonated by a background event. The missing capability is a supported authenticated
external entry to that existing Desktop-owned live Voice session. Direct Voice-session
delivery remains unavailable. Queue summary delivery is separately authorized; no direct probe was sent without
an actual route, and the already-submitted OpenAI integration feedback was not duplicated.


Build 536 implements this completed-interval route and was installed safely, then
published as notarized `v2.0.536` from `f2d91217`. Its exact-source full gate passed
1,018 named native tests in 49 suites. Native control/ownership, frozen-call routing,
clipboard recovery and batching/dedup fixtures passed. This is not proof of live
536 notice receipt, current speaker audibility or a completed missed-speech recap.
A later natural 536 interval correctly froze a newly active Voice call/chat, produced
one completed queue item and confirmed acceptance in184ms. Microphone controls read
muted then listening; the speaker read unmuted after the restore attempt. The owning
backend was still active at the first check. The notice later entered the exact chat
about six minutes after enqueue, just after that call ended. The recipient read the
receipt and the speech timeline, then used the required written fallback: the saved
transcript did not establish a specific missed line or exact playback timing. It did
not treat historical speaker observations as current audibility. Producer acceptance,
queue presence, actual input receipt and a spoken live recap are distinct evidence.
A live spoken recap remains unverified. The separate intermittent microphone report
is not proven eliminated; control readbacks are not exact acoustic boundaries.

## 2026-11-22 — Count parameterized release summaries only once

The direct full-suite runner passed 1,018 tests, but the release counter reported
1,026 named passes because eight parameterized summaries matched both categories.
Swift Testing can emit those lines with or without an invisible leading separator.
`test-public-release.sh` now excludes parameterized summaries from ordinary passes;
its release-signing fixture covers both forms and preserves rejection of a failed
Xcode action even when its Swift Testing summary is green. A stalled zero-test
Xcode launch still permits the existing direct full-suite fallback; any executed
failed case forbids it. An interrupted empty `.xcresult` is not a named-test result.

## 2026-11-22 — Speaker automation was explicitly re-enabled; AX can lag audio

Ethan explicitly requested re-enabling automatic speaker mute/restore. Build 534
(`a5d79d29`) enabled the existing call-owned service without replacing microphone
leases or Primary/Next delivery. Natural captures in a restarted call posted both
speaker directions and observed microphone restoration; Ethan reported successful
mute/unmute while the floating controls lagged. Earlier still-listening/readback
results alone do not prove that the microphone command failed acoustically.
Preserve confirmed versus unverified transitions and do not add inverse toggles
or retries solely to reconcile a stale UI. This supersedes the November 16 speaker
withdrawal, while retaining its restoration/ownership failure evidence.

## Recording-start Codex chat and waveform updates

The installed Codex 0.169.1 can enqueue text for an existing local chat by UUID.
A separate CLI producer and a private-stdio owner shared the queue in an isolated
two-chat test. A brand-new chat without a saved first turn was rejected. The owning
process polls external submissions about every ten seconds. Never resume a second
writer or replay an uncertain send through the currently focused UI.

The measured desktop logs use a host-wide activity event, including background chats.
An activity event alone cannot identify a destination. Resolve the recording-start
window and pane once, corroborate the window name against one active, saved local main chat, and use only a typed side-chat tab ID for a side pane. Keep lookup
and queueing away from audio capture and transcript updates. A display timer on the
main queue coalesces missed meter ticks instead of replaying stale frames.
Uninterrupted speech with only opening timing markers is a single preview section.
Building a word-offset array on every partial adds work proportional to dictation length.


## 2026-11-19 — An empty GPT Live result can hold up later recordings

One build 529 recording received a clean empty live final 0.655 seconds after
Stop, then waited another 49.433 seconds for an also-empty completed-WAV
response. A later recording had already finalized but its paste waited behind
that job. The retained WAV had substantial peak and RMS levels, so signal level
was not evidence of speech. Both model results reported zero words.

For a fresh GPT Live dictation with no captured context, a clean empty final
with no partials can spend up to 10 seconds on its existing completed-WAV
fallback. A good result within the budget still wins. A timeout cancels the
upload, frees the queue and uses the existing failed-recording History retry
with the original WAV. Keep the ordinary fallback when the stream was
incomplete, errored, had earlier partials or the user captured text or images.
Do not assume all empty live responses mean acoustic silence.

## 2026-11-18 — Keep the mic live for a configurable time after Stop

- Ethan asked to keep recording after Stop so the end of speech has more time to
  reach realtime transcription. Audio → Recording Behavior has a Recording Stop
  Delay in milliseconds. New installs add zero delay. Ethan's build 529 was set
  to 600 ms and the installed control showed 600.
- Apply the delay after the stop gesture resolves and before ending mic, WAV or
  realtime capture. The first accepted finish owns the delay on that recording.
  Cancel and reset cancel it, and typing-only and already-paused sessions finish
  without a delay. The existing Primary gesture decision still runs independently.
- Ethan clarified on 2026-11-24 that his observed benefit is better end-of-transcript
  accuracy even when he says nothing more during the tail. Catching a late word is
  another possible benefit, not the original reason. A controlled accuracy
  comparison and the cause of his reported improvement remain unverified.

## 2026-11-18 — Restore full response preferences to linked prompts

- Ethan asked to restore the full Response Preferences skill after trying the
  shorter reminder. Build 502 added the original feature on 11 November.
  Retained prompt archives confirm inclusion on 11 and 18 November.
- Append the current skill text through the configured local reference when a
  full-prompt link is delivered. Interpretation guidance and response preferences
  belong to the same archive and can be present independently. The shared viewer
  excludes both appendices from the timeline while its Source view retains them.
- Build 528 passed 172 focused native tests. On the installed build, a new
  launcher resolved to a Markdown archive that ended in the exact current skill
  bytes. The shared viewer kept the appendix out of the timeline.

## 2026-11-18 — Codex plain messages need a local prompt link

- A real build 526 capture kept the Markdown archive, but its HTTP viewer link
  appeared as literal Markdown in the sent Codex bubble. The earlier absolute
  local HTML path in the same chat appeared as a clickable file reference.
- Keep the footer on the local-file path. The generated HTML launcher contains a
  browser redirect and the existing same-name Markdown source marker. The
  shared viewer and canonical reader continue to use the one Markdown prompt.
  Keep the reader compatible with the HTTP links already sent by build 526.
- Build 527 was Developer ID signed and verified live after installation. The
  native footer regression passed in the 172-test focused run. The installed
  reader resolved the local launcher and older HTTP URL to the same Markdown.
  Browser automation could not open a local file URL to verify a new Codex click.

## 2026-11-18 — Plain prompt archives and the shared viewer

- Keep the one full-prompt footer. With the local shared viewer installed it opens
  the Agent Flow timeline, and the reader resolves that same link straight to its
  original Markdown archive even if the viewer is down. Without the shared viewer
  the footer points directly to the archive. Older HTML links remain readable.
- Include the short reminder to use the full Response Preferences skill and reread
  it only when needed. Keep optional interpretation guidance separate from the
  browser timeline. Render speech, typing, selections and image references on
  demand from the original file without writing a second HTML archive.
- The reader checks the local viewer route and archive basename before opening the
  file. The shared viewer's Finder action reveals the same archive used by the agent.
- Build 525 passed 171 native tests, but the first local Release launch trapped
  in CloudKit. The separate Release command had omitted the `LOCAL_BUILD` flag
  that the test and public build commands set. Build 524 was restored and verified.
  The three crash reports had the same CloudKit setup trap. The unprivileged standalone
  app was compiled to open the upstream iCloud store. Both app target configurations now
  select local storage and standalone entitlements by default. Repeating the original
  Release command on the Mini produced a binary without the upstream container identifier.
- Build 526 used those Release settings and passed all 171 selected archive and
  typed-input tests on the Mini. The Developer ID build was installed and replied
  to the MacBook's update-readiness probe. Chrome checks verified the new
  timeline, source preview and exact Finder selection.

## 2026-11-18 — The linked full prompt is one document

- Ethan asked for one “Read the full prompt” link at the bottom and his words at the start of the paste. The opening arrow was a duplicate destination and is superseded.
- New archives store the browser timeline once in HTML. The canonical reader unwraps that same timeline into XML and skips screenshot pixels. It still validates and follows the matching Markdown sidecar for older archives.
- At the full-prompt delivery boundary, append the configured interpretation and Response Preferences skill text once, after the timeline. Keep those local sources as symlinks to their editable originals and preserve exclusive archive creation and the same-file check before append.
- The Mini-generated example round-tripped the authored request, selection and both skills from a single file. All 17 reader checks, 54 native archive tests and 117 native typed-input tests passed. Build 524 installed with the existing Developer ID requirement after the all-session idle check and restart notice.

## 2026-11-16 — Codex remembers the last input across app switches

- Ethan requested remembering the last focused main/side composer on leaving Codex, then restoring that same input on return. The separate `scripts/codex-click-inspector` helper previously observed clicks and wake/relaunch, with no activation/deactivation memory.
- Reuse public NSWorkspace app-deactivation/app-activation events and the existing one AX worker. Capture app-owned `AXFocusedUIElement` after departure; the inactive editor may no longer report `AXFocused=true`, so require a stable repeated app-owned pointer, editable composer label and measured Conversation/pane structure instead. A disposable AppKit fixture verified stable exact-input identity after a real native deactivation event; that is not a live Codex acceptance test.
- Retain one native input reference in memory only. Restore once into the same process/window/Conversation, leave caret and selection alone, and cancel for new clicks/keys, other controls, unknown structure or a closed pane. Never activate Codex, save draft text, add another AX worker or poll focus. If return overtakes departure, skip instead of capturing Codex's new default input.
- Keep the established click/highlight waits, Agent Flow typing/recording state and delivery routes intact. Live Codex remains Ethan-only; validate model/adapter/lifecycle fixtures on the Mini and native event semantics with a disposable app. The Python 3.9 test runner needs deferred annotations in `test_capture_receipts.py`; Homebrew Python 3.13 on the Mini has no PyObjC and is not the native fixture runtime.

## 2026-11-16 — Automatic Voice speaker control is temporarily off; microphone control stays

Ethan reports automatic speaker mute/unmute remains unreliable and explicitly
asks to turn only that automation off while keeping microphone muting. Production
now constructs the existing speaker service with automaticControlEnabled=false.
Both speaker boundaries return before reading or posting anything. Keeping the
service preserves existing capture/quit accounting, microphone ownership, media
handling and manual speaker shortcuts. Do not re-enable this from a saved shortcut
or a later repair without Ethan asking to revisit it. The former fresh-call
speaker-repair acceptance check is superseded by this explicit off instruction.

Build519 retains the present speaker service for capture/quit accounting but its
disabled control issues zero reads or posts over repeated transitions. The
mic-only regression verifies both owned mute/restore and an initially manually
muted microphone. The local source7df7b097 passed64 named canonical Mini checks
and the five exact-source sound dispatch checks before guarded installation.
The native-identical main integration07f6ac85 then passed986 named Mini tests in46
suites. Public v2.0.519 is Developer ID signed, Apple-notarized and stapled; its
downloaded ZIP passed checksum, strict signature and Gatekeeper checks. Dispatch
and state tests do not claim a physical listening check.

## 2026-11-16 — Stop feedback belongs to the finished job's audio history

Ethan wants typed Agent Flow sends silent and the finish sound kept for actual
speech sessions. `hasCapturedAudio` already distinguishes keyboard-only work
from speech/mixed sessions in the production pipeline. Forward that frozen fact
to every delivery output and clipboard-only completion; the current microphone
state may belong to a newer overlapping recording. Keep the existing sound
preference, start/cancel/error feedback, paste and Send timing unchanged.

Build518 source887419d0 passed nine focused canonical Mini tests, including the
typed/mixed production pipelines and Primary/Next/HUD-only guards. Compiling the
exact SoundManager with silent playback ports separately proved five checks:
typing silence, speech dispatch, overlapping-job isolation, the existing sound
preference, and unchanged start/cancel dispatch. The signed ordinary universal
Release518 was installed through an8.26-second warning and one cooperative quit;
stable signing, microphone settings, keybindings and official VoiceInk verified.
This is dispatch evidence, not a physical listening check. The initial518 public
qualification waited for the fresh-Voice-call speaker acceptance; the later519
speaker-disable instruction above supersedes that hold.

## 2026-11-15 — Claude local-file eligibility must come from its own Code pane

Ethan asked for Codex-style full-prompt messages in local Claude Code while
preserving remote use. The older blanket Claude-inline policy protected Chat,
Cloud and SSH sessions that cannot read the sender's Mac files; it was not proof
of a shared Codex Plain text setting. No equivalent Claude composer switch was
verified. In Claude Desktop5.11492.5, a separate synthetic This computer session
actually read an absolute prompt path outside its session directory and returned
the exact requested token. Its user bubble displayed Markdown source literally.
The manual test used two submitted messages, so this proves file access, not a
single Agent Flow paste or physical recording acceptance.

Native AX exposes that separate session's web area as `about:blank` even after it
starts. The main Code URL uses `/epitaxy/local_`, but installed renderer evidence
shows that prefix also covers SSH. Neither URL alone establishes local access.
Native AX preserves unnamed group wrappers that Computer Use's readable tree
omits. A first direct-sibling fixture passed unit tests but the real read returned
false in5ms. Collapsing bounded single-child unnamed groups, while retaining named
and branching containers, found the nearest Session tools + content shell and its
own Session details → Environment → This computer label. The actual production
reader returned local=true in14.13ms on that synthetic window without focus writes,
keys, app activation, transcript reads or continuous scans.

The presentation check runs once at finish on a worker, with an80ms actual-work
deadline, per-attempt caches, explicit unknown fallback and fresh marker/window/
focus checks. A collapsed session rail remains inline; never open it, change
focus or infer locality from another pane to make classification pass. Local Code
uses existing compact archive/preview assembly. Chat, Cloud, SSH, unknown panes,
clipboard-only, raw/skip, ordinary app filtering and delivery ownership retain
their existing routes. `ClaudePromptEnvironmentTests` covers native wrappers,
popout/main URL distinctions, missing/ambiguous/unreadable cards, sibling local
sessions and transcript exclusion. Verify the exact numbered installed binary
separately; the native-window probe is not installation evidence.

Qualification follow-up: the implementation at `6ee49585` passed all983 named
tests in46 suites through canonical `xcodebuild test`, including the80 focused
checks. Local build517 used the installed Developer ID requirement, Automation,
audio-input entitlement and updater identity. Its event-driven installer waited
for the app's own idle response, delivered the real five-second warning and made
one normal quit request; the relaunched app was not hidden or foregrounded.
Microphone preferences, keyboard bindings and the official VoiceInk executable
were unchanged. The previous bundle was archived and its retired Trash path was
unregistered, leaving no extra launchable staging copy. This local receipt does
not qualify the separate outstanding first-recording Voice-speaker behavior or
claim a new public download.

## 2026-11-15 — A final empty child read can conceal an expired Voice deadline

Ethan's natural515 recording at01:36:57 still skipped speaker dispatch. Both
initial observations failed before any shortcut, disproving that post-mic
ordering alone explains the missing controls. A later delegated read found the
floating AXDialog's native button search returned its correctly labelled
checkboxes in3ms. That observation does not prove the production window lookup
completed within its budget; the proposed AXWindows timeout remains unmeasured.

The reader advanced past its final queued root before children returned empty.
If a child accessor then exhausted the deadline, index equalled queue.count and
the result incorrectly said truncated=false. Recheck the budget after children
and at loop exit. Record elapsed time, AXWindows status/count/read duration and
deadline exhaustion without titles, labels or content. A complete empty tree and
a timed-out tree are different evidence, neither proof that no Voice call exists.

Within the unchanged120ms deadline and40ms ordinary IPC cap, prefer measured
AXDialog roots and finish each window before another window's chat controls.
One structural multiple-attribute read can replace three child IPCs, with the
original bounded fallback only for whole-batch failure. Per-attribute errors
remain unknown. These are search/diagnostic changes, not permission to add focus,
polling, a blind speaker toggle or a larger budget. Real silence/restoration must
still be established by the user's natural recording, not graph tests.

## 2026-11-15 — Observe both Voice channels before a microphone toggle

Ethan's real 00:55 test on installed514 muted the microphone but left speakers
audible. The exact trace posted the mic shortcut, then both its post-state read
and the concurrent speaker read became unreadable. The speaker read exhausted
the existing budget at one node with no native search and deliberately skipped
dispatch. There was no speaker ownership or inverse to restore at Stop. Mic
restoration later read state successfully. The mic pre-state being readable is
inferred from its branch-specific verification path; the internal cause of
Codex's temporary AX unresponsiveness is not established.

Claude's single idle baseline found ordinary reads below0.2ms and AXWindows
at18.6ms. AXWindow rejected the native button predicate with-25213. Selection
reads began after the failed speaker check, so they were not competing in this
episode. These facts do not justify a window-root search, a larger deadline,
continuous polling, focus recovery or a blind speaker toggle.

The local transition must read the mic first, finish the speaker operation, then
apply the mic operation using that transition's existing snapshot. At Stop it
must similarly preserve the current mic snapshot and restore speakers before
posting mic-unmute. Merely moving the speaker first without preserving that mic
snapshot could invert a manually muted/unmuted mic if a speaker repaint hides
the controls. Same-call checks at each dispatch, per-channel ownership and paired
last-owner rules remain separate. No snapshot survives into another transition.
Regression fixtures model controls disappearing after either toggle, protect
manual mic/speaker states and require the actual command order. Audible acceptance
still requires a real call; passing these fixtures is not such acceptance.

## 2026-11-14 — Floating Codex Voice mute controls are checkbox-backed toggles

Claude's delegated read-only observation of ChatGPT26.1111.21308 on macOS27.2.1
found the floating window in `AXWindows` as `AXWindow`/`AXDialog`, titled ChatGPT.
Its microphone and output controls are `AXCheckBox`/`AXToggleButton`, labelled
Mute/Unmute microphone and Mute/Unmute voice chat. The main Voice chat instead
uses `AXButton` with Mute/Unmute speakers. Observed checkbox values agreed with
the labels (1 muted,0 unmuted); labels remain the reader's source of state.

The existing `AXButtonSearchKey` actually returns these checkbox-backed toggles.
Build513 discarded them at role validation and lacked the floating output label,
so a successful complete search could still leave state unreadable and select
the accepted one-shot shortcut fallback. Support the two observed control roles
and exact channel labels through that same batched reader; retain the120ms budget,
same-call/ownership/manual-state guards and separate unknown-state fallbacks.
Start/Stop/Toggle voice chat are not speaker-state labels, and a checkbox labelled
Stop must not become the existing native End-button proof.

The floating panel was absent during some passive observations; absence must stay
unknown. Main-window plain traversal took133–259ms in the delegated probe while
the38–98-node dialog took4–29ms; those are not production native-search timings.
No extra scan, polling service, focus change or longer deadline is justified by
those measurements. Source fixtures cover both floating mute states, unsupported
native-search fallback, disabled controls and unrelated checkbox labels. Installed
audible behavior and all three window contexts remain separate acceptance gates.

Build514 was installed locally after 80 named focused Mini tests in eight suites
and a universal Release build passed. The real five-second notice, all-session
readiness, normal quit, stable Developer ID and outer entitlements were verified;
microphone/keybinding/paired settings and official VoiceInk stayed unchanged.
The later full canonical Mini gate passed 963 named tests in 45 suites on exact
source `0a938c45`/build514. These checks do not establish audible restoration or
the still-unobserved Codex-foreground/other-chat context. Shared UI observations
are maintained in the canonical `live-voice-mode` skill reference rather than
copied into a second cross-app rule set.

## 2026-11-14 — Laptop startup placement is main-window-only and one-shot

Ethan requested the main Agent Flow window stay out of his main monitor when all
three screens are connected, including after relaunch/update. Use the physical
built-in display from CoreGraphics, not main-screen status, coordinates or a
screen-name guess. Apply this once at initial main-window configuration, before
ordering it front. Preserve the stable frame descriptor for later manual moves
and close/reopen; never continuously reposition, activate, or affect recorder HUDs.
Size toward the shared desktop-border target while respecting the app minimum.
The build513 footer also removes the surviving green TeX wrappers: always-file
Codex delivery still exposed literal commands if the footer itself used math.
Both links and the exact reminder wording remain ordinary Markdown.

The local build513 first launch placed the main window on the physical built-in screen
while remaining inactive/unhidden. The canonical Mini release gate on exact
source `d402165f` passed all 960 named tests in 45 suites, including the screen-count,
physical-display and minimum-size cases. The first gate exposed a stale long-message
test suffix that still expected TeX; its replacement asserts the complete plain
footer and no math while preserving the all-authored-words checks. Runtime source
was unchanged by that test correction, so it did not require another local restart.


## 2026-11-14 — Every Codex message requires its full prompt file

Ethan explicitly superseded the short inline threshold after Codex began showing
plain sent messages literally: “always do read the prompts, not have the minimum”.
The Codex preview now always retains the editable authored opening, angular
context markers, first-line link and full-prompt footer, including short and
pure speech/typing prompts. It no longer allocates or appends the styled XML
candidate at any size. The existing durable archive, viewer, response-preferences
snapshot callback and normal/clipboard-only parity remain in use. Inline-only
recipients such as Telegram/Claude and raw/skip output remain independent.
This is presentation only: it changes neither Primary/Next targeting nor paste,
Return timing, provider input, microphone, Voice control or session ownership.

The preceding exact511 full canonical Mini run executed958 tests/45 suites and
reported one failure in the existing parked-child readiness fixture: its Python
child did not publish the ready marker within ten seconds. All eight new Voice
preparation/diagnostic cases and the Primary/Next/HUD-only guards passed. An
unchanged exact-source focused canonical repeat passed that fixture in1.274s;
this does not turn the failed full run into a release pass. One other passing
test name was split by an OS log. Both raw logs remain retained; do not claim a
complete511 public gate or relax the product timing/one-shot Voice safeguards.


## 2026-11-14 — Disposable Electron exposure does not prove live Codex support

Ethan explicitly allowed a scoped Codex Voice `AXManualAccessibility=true`
request. On the Mini, one successful request exposed a fresh visible-but-background
VS Code web area after about 2.06 seconds without changing the foreground app.
A hidden fixture stayed at its native shell after six seconds. A first fixture
setup failed before any AX request because its Unix socket path exceeded 103
characters; shortening only the disposable profile path fixed that setup.

Build511 moves the request ahead of recording, once per exact host process birth
on startup/launch/activation, with a configured speaker binding as opt-in. The
request is off the main thread, skips test hosts, never toggles off or retries,
and adds no recording delay, polling, focus or audio action. Its diagnostics
separate microphone, End, speaker and disabled-speaker controls.

The actual installed request returned `-25205` (`attributeUnsupported`) on the
current ChatGPT desktop host. A later real capture saw one AX node and no live
Voice control, so the speaker shortcut was skipped. Another capture found End
after315 nodes, posted one unreadable-state silence attempt, then Stop expired
after40 nodes with no live control and refused restoration. This reproduces the
Start/Stop asymmetry; it does not prove the shortcut changed the audio. Mic's
existing one-paired-attempt path still posted. The exact failed request is not
retried on subsequent activation of that same process.

After the macOS 27.2.1 reboot, the unchanged build511 binary still received the unsupported
request result, but two natural Start/Stop cycles found live Voice controls and
posted both microphone and speaker shortcut pairs without truncation. Ethan
confirmed that Start now muted both channels. This is qualified human Start
acceptance, not proof that the failed request caused the improvement or that
audible Stop restoration/manual-state handling is accepted. Do not attribute it
to a later prompt-only update or widen the existing one-shot/focus safeguards.

The requested Claude execution chat actually called Computer Use on ChatGPT,
but the tool refused `com.openai.codex`; a Claude model in this Codex harness has
the same tool restriction. No custom live AX probe, focus action, private API or
input injection was used to bypass it. H Chat's existing explicit audio-command
reader uses a two-second budget and conditional focus recovery, which are not
approved recording-start behavior.

The ordinary universal Release511 source `0a321aa0` was built on the Mini and
installed before full testing/public qualification, honoring the local-first
policy. Stable Developer ID signing, Automation/audio entitlements, rollback,
five-second warning, app-owned readiness and cooperative exit were preserved.
The installed executable's CDHash is `4008c6a29aafd59016abd13de73a1752eb3769cd`.
Microphone preferences, keybindings, paired settings and official VoiceInk were
unchanged. This is an installed trial, not a completed speaker repair or public
release. Evidence: `Documents/Codex/2026-11-14/agentflow-mic-session/` receipts,
`run511-controls.log`, `ax511-fixture-results.json` and `claude-cua510-report.md`.


## 2026-11-14 — Local installation is separate from public qualification

Ethan reaffirmed that he wants reviewed viable local fixes installed before full testing and public release. The October local-first policy had been followed for build 472, but the later updater workflow required `package-public-release.sh` for local replacements; that script runs the full named suite before producing a build receipt. Build 510 therefore waited for the public pipeline, including one retry caused by an OS log splitting a passing test name. This was a real written/scripted gate, not proof that full public qualification was intrinsically required for local use.

The shared local-installation rule and project instructions now separate early local installation from public qualification. Preserve compatible Developer ID signing, updater identity, entitlements, rollback and the cooperative all-session restart; full tests and public notarisation/publication remain follow-through. The existing public scripts still combine their stages: the installation owner must use or separate the viable local path, not silently reinstate release-first or weaken public evidence. This documentation change does not prove a new local installer path or speaker restoration.

## 2026-11-14 — Batch Voice button fields within the existing restore deadline

Ethan's ordinary build-509 recording trial confirmed speaker silence at Start,
but output stayed muted after Stop. The restore transport was reached: its read
ended with `liveControl=false`, `nodes=342`, `nativeSearches=1`, `truncated=true`.
The next Start found muted speakers after 388 nodes and correctly acquired no
new speaker owner. This is a failed restore observation, not a missing Stop hook
or proof that the Voice call changed. Do not keep asking for the answered trial.

The native button search still fetched role, enabled and four labels separately
for each toolbar button. Use `AXUIElementCopyMultipleAttributeValues` for that
single button observation, following FocusLockService's existing child/role and
value/title reads. Validate role and enabled state, preserve unreadable fields,
and use the original bounded accessors once only if the batch is unavailable or
malformed. Keep the same 120ms deadline, fresh same-call checks and one-shot
speaker ownership. Do not extend waits, poll, retain a refused restore owner,
infer muted state, or retry an unconfirmed toggle.

The HUD microphone toggle, Pause/Resume, normal finish, cancellation, failed
startup and reset all use Recorder's shared capture-lease boundaries. Route
refresh defers teardown during an active/paused session. Speaker control belongs
to those existing boundaries, not transcription completion or extra UI hooks.
The build-510 canonical focused Mini run executed 75 named tests in eight suites,
including the production reader, shared speaker cycles, stale release, call and
manual-state cases, and unchanged Primary/Next/HUD-only guards. These are fake
control/transport checks; they do not prove audible restoration in a live call.

## 2026-11-14 — Resolve a Voice speaker letter through the current keyboard layout

On Ethan's Dvorak layout, an unposted event for physical QWERTY O (31)
produced R. Agent Flow's speaker preflight rejected the configured
Command-Control-Shift-O before dispatch, while the accepted F20 microphone
shortcut remained available. Resolve the saved base character through the
current no-modifier keyboard layout, then preserve all saved modifiers and
validate the resolved position with the existing unposted-event check.
This follows H Chat's layout-aware Voice shortcut path; it does not change
the user's binding, keyboard layout, local F20 contract or paired binding.

H Chat's measured Codex Voice controls were about 46 levels deep beneath
thousands of message nodes. Agent Flow's old depth-14 walk could not reach
them. Prefer Chromium's native AX button-search predicate at a web area,
skip text/image/button leaves, and retain bounded traversal if search is
unsupported or truncated. The extracted production reader uses hashed AX
identity and retains the existing 120ms work deadline, including per-read
remaining-time limits. It adds no polling, enhanced-UI request, activation,
focus mutation, pointer action, retry or delay. A fresh live control and
the existing same-call checks still gate a speaker dispatch; unreadable
state remains best effort, not confirmation that audio was silenced.

The canonical focused Mini action executed and passed 70 named tests in
eight suites, including nine production-reader fixtures, two layout cases,
the uptime timestamp test and the Primary/Next/HUD-only guards. These
checks used simulated controls and unposted events, not a live call.

Build 509 from source `6f9ff304` subsequently passed the canonical full Mini
release gate: 945 named tests in 44 suites. The public universal archive
passed checksum, Developer ID, deep/strict nested signing, notarization,
Gatekeeper, Automation/audio-input entitlement and stable-updater checks.
It was installed after the real five-second warning, two app-owned
all-session readiness acknowledgements and one cooperative quit. The new
runtime's CDHash is `f6d0b419a0bbb19a84b4e3cc6419fc6639df4da8`.
Microphone preferences, keybindings, paired settings and official VoiceInk
were preserved. Background launch was verified inactive and not hidden;
the normal main-window close restored the prior closed state. Obsolete
unpacked candidates were trashed and unregistered; the verified build-508 ZIP
rollback remains. Audible silence/restoration during a real recording
remains an attended acceptance check, not a consequence of the test pass.

## 2026-11-14 — Require a parked test child to acknowledge readiness before admission

The real-process speech-admission fixture waited up to two seconds for
Python's handler-ready marker but still sent admission if that marker was
absent. A full release run failed its idle marker assertion; that result
alone did not identify whether startup or later admission was missed.
Require the existing explicit readiness marker before any signal, with a
bounded ten-second startup allowance for the test host. Keep the child's
three-second alarm and the two-second completion check. The isolated
canonical Mini fixture passed after this change. Product speech and
recording deadlines are unchanged.

Retain raw release logs when the named-pass check disagrees with Xcode's
summary. One preceding run reported all 945 tests passed but a macOS log
message split a passing test name across lines. That run was correctly
withheld from publication; do not treat the summary alone as named proof.

## 2026-11-14 — Voice shortcut event timestamps use uptime nanoseconds

The microphone and speaker transport assigned raw `mach_absolute_time()`
ticks to `CGEventTimestamp`. Quartz expects uptime nanoseconds. On Apple
silicon the timebase is not 1:1, so those events carried timestamps in the
past. Use `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)`, matching the existing
SkyLight targeted event sender. This corrects the event metadata without
adding a wait or a retry. A test bounds the stamp between two reads of the
nanosecond uptime clock. Actual missed Voice transitions still need
separate observation; a corrected stamp alone does not acknowledge mute.

The exact c208a181 build-508 canonical Mini release action named and passed
934 tests in 43 suites, including the timestamp, call-ownership and unchanged
Primary/Next/HUD-only guards. The public universal ZIP passed its checksum,
Developer ID, notarization, Gatekeeper, nested-code and entitlement checks.
The installed executable matched that download with CDHash
`61dd35575b7875a3d23b66d85c64ac219e12e07a`; its launched process was inactive
and not hidden. A normal user recording and visible microphone transition
remain separate acceptance checks; no live call shortcut test was sent.

## 2026-11-14 — Reconcile app identity again after cooperative quit

A prepared 506-to-508 installer revalidated 506 before its one normal quit,
then found the identical public 508 already at `/Applications/AgentFlow.app`
before its own swap. The other replacement's owner was not established by
the retained logs. Its identity guard correctly stopped rather than
overwriting the changed installation. After verifying that installed copy
against the signed candidate and confirming no running instance, one
background launch restored the runtime without another quit or swap.

Keep both pre-quit and post-exit identity checks. A changed identity needs
reconciliation, never a blind retry. This case also recovered an old
installer mistake: `open -gj` revives the rejected launch-hidden hazard
recorded under f3a5a61. Use `open -g` and read the exact new process's hidden
state before declaring the recorder available. Three materialized panels
and zero visible panels do not identify the cause by themselves.

## 2026-11-14 — Identify the exact Voice call before a microphone shortcut

Build 505 logged Start and Stop microphone shortcut attempts with unreadable
state before the speaker feature was installed. ChatGPT's Core Audio stream
was active at some boundaries where its desktop ledger held no live call.
The stream can also remain active when Voice is manually muted. Use the
existing read-only call boundary reader for microphone and speaker identity.
Pair restoration with the exact call, even if a replacement uses the same
desktop process. Never keep restoration ownership after a refused post.

Desktop build 26605 also ships the integrated Voice labels **Turn off
microphone** and **Turn on microphone**. Recognize both alongside **Mute
microphone** and **Unmute microphone**. A readable muted control keeps its
state. When the call is known and the control is unreadable, the existing
one-shot microphone shortcut remains best effort. Posting it does not show
that Codex applied it. The historical reports of misses establish that a
dispatch cannot be treated as a confirmed microphone transition.

If the existing post-toggle read still shows listening, do not claim a
mute or send an inverse after the control disappears. The 58-test focused
Mini pass exercised this case, replacement and unidentifiable calls,
refused restore, and the paired ownership and recorder guards. That pass
used simulated Voice state and did not send a real shortcut.

## 2026-11-13 — Keep automatic Voice speaker control tied to the same call

Desktop 26.1106.51428/26605 exposes a speaker toggle distinct from the
microphone toggle. H Chat recorded successful speaker readbacks for explicit
commands, but also observed a live microphone and End control while the speaker
label was unreadable. Do not infer output state from either control or Core
Audio activity. A saved, unique current Voice session plus a readable speaker
label lets the recording-owned path check identity and any available state at
the action boundary. Do not change the saved shortcut or poll during capture.

Ethan explicitly requested one reversible attempt even when a proven active
call's speaker state is hidden. Require a unique saved call and a live Voice
control at both boundaries. Pair one Start dispatch with at most one Stop
dispatch to that same call. Keep the known-state checks, report dispatch
separately from application, and never retry an unconfirmed toggle. When
speaker state is hidden, Codex can apply a toggle in the opposite direction
or an independent manual command can alter its result.

Codex's experimental app-server schema includes thread-scoped appendText and
appendSpeech, plus transcript/item completion. This desktop's app-server
connection is private to its owner, and the schema exposes no playback-drained
event for the native call. A completed transcript, item or posted shortcut does
not prove its audio played. Do not start a separate call, send a normal chat
turn, or clear a replay item from those observations.

## 2026-11-12 — Keep live recovery writes off the recorder UI thread

A live build-503 sample during capture found the main thread inside an atomic
recovery draft write. Each cumulative partial had been formatting the full
speech and reference snapshot and replacing the journal on that thread. The
same sample also caught HUD text layout; it does not establish that recovery
writes explain every stall.

Use one serial journal worker for formatting and atomic writes. Keep only the
latest pending snapshot per recording, using the same full timed references as
before. Keep the first journal durable before audio starts and order removal
after pending writes so a saved History row cannot leave a resurrected journal.
A crash during a write still has the last completed snapshot and original WAV.

## 2026-11-11 — Prepare the Claude Code Prompt while a captured highlight is current

Claude's standalone Code window exposes a **Chat messages** region, a
**Session tools** toolbar and a **Prompt** field without the main window's
named pane group. Use the common session container and its unique Prompt,
then require the hit and Prompt to belong to Claude's current focused window.
A stale gesture, an editable input that already owns focus, a changed window
or an ambiguous composer all veto the focus write.

Commit the captured highlight first. Prepare the foreground Prompt during
recording and then let the typing HUD return to its editor. A new gesture or
stop cancels the pending work. The same capture path serves voice and
microphone-off typing. Primary remains system-focused delivery.

Source `d0a84307` passed 922 named tests across 42 suites in the Mini's
canonical Xcode test action. The Developer ID signed and notarized build 503
was installed locally after the five-second restart notice and cooperative
idle quit. Build 502 has a verified ZIP rollback. Physical acceptance still
requires the highlight, HUD return and one visible delivery in Claude Code.

## 2026-11-11 — Verify local Claude Code context and system focus separately

On Claude Desktop 5.1231.0, a disposable Code session using **This computer**
listed the shared Agent Flow and reply preference skills. It read a synthetic
image outside the session folder by absolute path and answered correctly using
that image and an inline selection. The local Claude CLI also interpreted the
same fixture. These checks establish that the recipients can use the context
they are given. Terminal's normal automatic paste still filters the context
according to the host Mode and recipient policy.

Double-clicking an underlined phrase in the disposable Claude reply exposed its
text through Accessibility. Pasting with the highlight still active left the
Prompt empty. Clicking Prompt first let an ordinary paste insert text. Preserve
Primary's system-focus rule and the disabled focus-on-stop experiment. Test a
candidate handoff against both microphone and typing-only finishes, and check
the visible draft or submitted message as well as the emitted events.

On Agent Flow build 502 the existing App Shortcut started capture on the
Scarlett 18i8 USB. It also brought Agent Flow to the foreground. The subsequent
Primary paste and Return trace did not correspond to a message in the Claude
fixture. Claude's focused Accessibility element was app-local evidence, so
verify the system foreground and the actual recipient before counting a run.

## 2026-11-11 — Include reply preferences with the full-prompt footer

The explicit **Read the full prompt** footer decides whether the optional local
`Response Preferences.md` is copied into the new canonical Markdown. The
opening arrow also appears on short messages, so it cannot make this decision.
The renderer calls back from the same branch that emits the footer. Keep the
reference in the linked file and preserve the authored timeline and HTML viewer.
The existing full-prompt reader returns the appended guidance in the same read.

Finalization checks the fresh archive's original bytes before appending and
rechecks session authorization after the worker returns. A missing preference
file still leaves the complete prompt available. The build 502 Mini run for
`c17160e5` passed 917 named tests, including the full-prompt cases and the
Primary, Next, and clipboard-only route guards.

## 2026-11-10 — Use a document icon for prompt viewer tabs

Ethan clarified that a tab icon identifies the viewer type. The offline prompt
renderer now draws a high-contrast folded document and embeds the 32 px PNG in
new prompt pages. Keep the favicon and source metadata in the head and retain
the existing screenshot-link check on the body. Previously saved prompt files
are immutable. The Mini generated a synthetic page from the build 501 renderer,
and Chrome displayed its icon at normal tab size on the MacBook Pro.

Source `31f8c5cb`, build 501 passed the canonical Mini release suite of 916 named
tests across 41 suites. GitHub Actions signed, notarized and published the
universal ZIP. The independently downloaded archive passed checksum, Developer ID,
notarization and Gatekeeper verification.

## 2026-11-10 — Add the Agent Flow icon to new prompt viewer tabs

The offline prompt viewer embeds a 32 px PNG derived once per process from the
packaged app icon. This reuses the installed artwork and the existing
`img-src data:` policy. Keep the canonical Markdown reference before embedded
images so the bounded prompt reader can resolve it. New viewer HTML is written
through the existing exclusive-create archive path. Completed archives retain
their original HTML and Markdown.

An earlier screenshot test rejected any `href` in the whole unsafe fixture.
The icon's trusted head link triggered it. Keep the negative check on the
rendered body so every link emitted by an unsafe screenshot still fails.
`savedViewerEmbedsAnOfflineTabIconFromThePackagedArtwork` decodes the saved icon
and verifies the companion Markdown bytes. Both tests passed in the canonical
Mini suite of 916 tests in 41 suites for source `fa2e7800`, build 500. A separate
Mini fixture rendered synthetic text with the release viewer and bundled icon.
The signed public download passed checksum, notarization and Gatekeeper
verification. Build 500 relaunched after the five-second warning and normal
quit, with CDHash `c27754a459ff6d0d91fee2ecdde10b19997513ef` and a verified build 499
ZIP rollback.

---
**Date:** 2026-11-09T01:42:02Z
**Trigger:** 2026-11-09: remove the first early temporary delay and keep the old delay from before I asked
**Symptom:** Early Send did not improve submission in Ethan’s use
**Root cause:** Ethan reported worse submission and explicitly withdrew the 50 ms first-attempt experiment; a specific runtime cause is not established
**Fix:** Restore one generic Send after the previous 400 ms allowance; remove Primary recipient receipts, fresh-archive proof and conditional retry while preserving paste-only, FIFO/cancellation and both Next routes
**Commit:** 1323f415
**Guard:** primaryDeliveryUsesOnlyBaseVoiceInkSystemFocusedCommands and ImmediateKeyboardSequenceTests; signed build495 and Mini release verification remain separate gates

Verified follow-through: exact native source47a30dcc/build495 passed all891 named
canonical Mini tests/41 suites, including all21 selected delivery/keyboard guards.
The universal public495 ZIP passed its published checksums, Developer ID signing,
stapled notarization, Gatekeeper and unchanged updater key/feed. The installed
executable is `f0eb192f3d718df99384324871c342c443a243e23c9a763ad7e4d0536235d557`
with CDHash `8d7a86c516f876dcf498b37cda6a96014e32fdd2`; the background relaunch
persisted with Automation/audio-input entitlements. Official VoiceInk, microphone,
paired-Voice settings and keybindings remained unchanged; verified494 ZIP rollback
is retained. Public setup and the Opus-authored homepage now link495.

The first private installer driver failed before delivering Quit because its
copied `request-quit.swift` dependency was missing. Preserve that failure evidence;
validate every referenced helper before warning/quit journaling. After restoring
the helper, fresh readiness and a new delivered five-second warning preceded the
single actual cooperative Quit. A driver-file failure is not a recording veto and
must never be treated as permission for a forced app exit. Physical Codex submission
reliability after this timing rollback remains distinct from these source/install
and emitted-key checks.
---


## 2026-11-11 — Focus the highlighted pane when Agent Flow starts during the idle wait (helper only)

Ethan confirmed the 3-second wait works, then asked that a highlight made before starting still move Codex's input to its pane ("can it do both"), so the finished text lands in the chat he highlighted without a click. Before this, a start during the wait skipped the focus, and the paste went to whichever input Codex remembered.

Fix: when Agent Flow's start broadcast ends the idle wait, the helper waits the usual in-session 0.3 s for Agent Flow's start-up read, then runs the normal in-session highlight path: a highlight in the pane that already has Codex's input is kept while the typing box returns the keyboard, any other pane's input is focused. A key in those 0.3 s, or the session ending, cancels it. A second start broadcast (voice plus typing) does not.

Evidence: Agent Flow's log for the starts Ethan tried at 14:25, 14:26 and 14:30 shows typing-box starts capturing the pre-start highlight 40–60 ms after the typing box took the keyboard, each read finishing in 55–90 ms. That also settles the earlier worry that typing-box starts read nothing in Codex. Not settled: whether the helper's focus write in Codex takes the keyboard from the typing box. The same write already runs for mid-session highlights in another pane; if typing stops reaching the box after such a highlight, the fix is for Agent Flow to return the keyboard after the helper's write, natively.

Rejected: waiting for a native "start-up read finished" broadcast. It needs a new app build, and the logged reads finish well inside 0.3 s; a formula-only read that retries for longer can still be cleared, exactly as mid-session.

Guard: 196 helper fixture tests; the two focus tests fail on the previous helper.

## 2026-11-11 — Wait 3 seconds before focusing Codex's input after an idle highlight (helper only)

Ethan reported that text selected in Codex before starting Agent Flow was no longer added, then asked: "can it delay the input focus a bit then? that should fix it". Since 2026-11-06 (`afaf4070`) the focus helper focused Codex's input about 0.4 s after every highlight, which clears it, while Agent Flow reads a pre-start highlight only once a session starts. One logged start (2026-11-11 13:49:37) found the pre-start drag and read an empty Codex selection 4 times over 2.1 s.

Fix: while Agent Flow is idle, the helper waits 3 seconds in counted 25 ms slices before the highlight focus. A newer press, a key or Pause ends the wait. The focus fires only if Agent Flow stayed idle throughout. If it started, the highlight is left for the start-up read, which sends no receipt (`receipt` returns nil when `precedesSpeech`), so the text then lands in Codex's remembered input, as before 2026-11-06. If it stopped, nothing is written, because a late focus can move the auto-send Return. Idle means no `recordingStarted` without a stop, the typing-box flag off, or Agent Flow not running. State changes are counted in a separate epoch; bumping the click sequence would break the `2 x click count` proof rule. The watchdog's job clock restarts after the wait, because 3 s plus the focuser's search, verify and hold check approached its 6 s restart limit.

Limits. It only helps if he starts within about 3 seconds. Both of Ethan's recording shortcuts are modifier-only, which the helper's key-down counter never sees, so the start itself does not end the wait; Agent Flow's signal does. A voice start in the last 0.3 s of the window can still lose the race. A typed-only session with automatic return switched off sends no signal and counts as idle. Cost: with Agent Flow idle, the input is focused 3 s after a highlight, and a key pressed in that window cancels it, which partly undoes the 2026-11-06 request.

Not verified live. The logged failure was a typing-box start, and the typing box takes the keyboard about 0.13 s after the press, before the start-up read; the wait for that read exists only for VS Code (`return startsInCode ? captureTask : nil`). If a typing-box start still adds nothing while the highlight is visibly present, that is the cause to fix next, natively. Read Agent Flow's `LiveSelection` log for a `captured` line with no `gesture` line just before it.

Guard: 192 helper fixture tests, including one that ends the wait through the real `mouse_down`; the three idle tests fail when the old single 0.3 s wait is restored.

## 2026-11-09 — Keep a Codex highlight while typing in Agent Flow (build 499)

Ethan asked whether a highlight could survive the focus helper focusing Codex's input. A Chromium page has one selection, so focusing the composer clears it; the only way to keep it is not to focus. While Agent Flow's typing box will take the keyboard back, the helper now leaves a highlight alone when it is in the pane that already has Codex's input, because the final paste lands there anyway.

The signal is a state (`typingBoxKeyboardReturnOn`/`Off`, posted by `RecorderTypingFocus` whenever `isEnabled`, the hidden opt-out or either microphone flag changes it), not the old capture receipt. The helper decides about 0.4 s after the mouse-up and a capture can finish up to 1.3 s after it, so a per-capture receipt would race. Unknown means today's behaviour: the flag starts off, and a running check covers Agent Flow crashing before it can say Off.

Do not focus the highlighted pane at finish. Ethan was first told that would happen, then the finish path ruled it out: nothing orders the helper's write before the paste, a typed-only finish skips transcription and posts no `recordingStopped`, and Primary may not wait on the helper. Only one finish, a speech one, was timed (1.24 s from stop to paste); a typed-only finish was not. A late write is worse than none, because the paste goes to Codex's remembered input and the helper then moves the 400 ms auto-send Return to the other pane.

Codex does not expose which input it remembers, and a chat click has already moved focus off the composer before the helper can look. So the proof is narrow: the helper's own verified focus write on that pane, a click inside the focused composer, or an earlier kept highlight. A composer that merely still has focus is not proof, because a click on a tab or button is sampled before Codex moves focus to another pane's input; the first version accepted that and could have kept a highlight while the paste went to another chat. It was live for about 15 minutes on 2026-11-09 before the helper-only correction.

The proof also only counts for the very next gesture. Each click advances the helper's sequence twice (press and release), so the check accepts a proof no older than `2 x click count` steps; any other click, right-click, pause or reconnect in between forgets it, which costs one cleared highlight. A first attempt required exactly one step and would never have kept anything, because the fixture tests invented their own sequence numbers; `test_each_click_advances_the_sequence_twice...` now drives the real press and release handlers. Known limit: a keyboard-only move to the other composer is invisible to the helper. Highlights in another pane still focus that pane's input and lose the highlight, so the text still lands in the highlighted pane.

Open gap: Agent Flow returns the keyboard to its typing box only after a captured highlight or an empty Codex triple click (`returnsTypingFocusAfterEmptyRead`). If a kept double click or drag reads nothing, the keyboard stays on Codex's chat area, in neither box; before build 499 the helper put it in Codex's composer. The fix is native (return after any empty highlight read in typing mode) and was not built here.

Limit: fixtures cannot show the highlight survives in live Codex or that Codex still routes the paste with a selection present; that needs Ethan's real use.

Release: source `992b9cb9`/build 499 passed all 915 named tests in 41 suites through the release workflow, plus 222 focused Mini tests and 178 helper fixture tests beforehand. The public v2.0.499 ZIP (sha256 `c16e1680...8bfe`) passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper. Installed over build 498 at 20:54:09 on 2026-11-09 (CDHash `9ad78b7a64345f4782f759f3844cc79ab4d4777b`); keybindings, microphone and paired-Voice settings unchanged; the verified 498 ZIP is the rollback. The helper change only takes effect once the live helper copy is updated and its LaunchAgent restarted.

## 2026-11-09 — Capture the whole line on a Codex triple click that touches a formula (build 498)

Ethan wanted a triple click on a line with an underlined phrase to capture the whole line. Codex reports an empty selection for those, as it does for drags onto a formula, and no position inside text exists, so the fix reads the paragraph's own element. It runs only after Codex's selection comes back empty or as a lone character, so triple clicks that already work keep Codex's own range. The text is not cut to a sentence: Ethan asked for the whole chunk.

Finding the paragraph needed live data. The planned rule of stopping at the first ancestor containing a line break would have failed: a live 34,000-character chat reported only 5 line breaks, so a container of several paragraphs often has none. What separates them is layout: a paragraph holds words or a formula as direct children, and a container stacks at least two full-width groups. Bold words have the `AXStrongStyleGroup` subrole, and inline groups are absorbed by climbing to the outermost block in the unbroken run.

Live hit tests, measured read-only on 2026-11-09: 30 points across 5 paragraphs with formulas all landed on that paragraph or a group inside it, none on the transcript. Points in padding or margins return the transcript, its wrapper or the landmark region, which are refused. Reading the frames of all 255 transcript children took 15 ms.

Verification limit: a read-only harness compiled the real resolver and simulated triple clicks at real paragraph positions, forcing an empty selection. The final run captured 54 of 56 points, all 54 at exactly the paragraph's length, with no KaTeX overline or no-break space left after cleanup. The transcript margin, composer and sidebar captured nothing. One earlier run returned a longer text for 3 points of one paragraph; it did not repeat, and its cause is unknown. Nothing was clicked in Codex, so a real triple click is Ethan's to confirm.

Release: source `1b7a0a5b`/build 498 passed all 913 named tests in 41 suites through the release workflow, plus 220 focused Mini tests beforehand. The public v2.0.498 ZIP (sha256 `c7313e6e...918e`) passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper.

## 2026-11-09 — Return typing focus after an empty Codex triple click (build 497)

Ethan reported that a double click on Codex text put the caret back in Agent Flow's typing input, while a triple click left it in Codex's composer.

Two things compete for focus after a highlight. The separate focus helper focuses Codex's composer about 0.4 s after the mouse-up, and Agent Flow's `returnAfterContext()` focuses its HUD editor, but only from `recordLiveSelection`, so only after text is captured. Double clicks on an underlined phrase read in about 55 ms through the formula path. Agent Flow's counts-only log for Ethan's 16:55 test showed all five triple clicks on that same line never committing: `finished outcome=canceled-by-new-gesture-or-stop` with `readMs` from 204 to 1342, no `captured` line and no `typing focus: restored` line. The retries run for up to 1.2 s, and nothing asked for focus.

Fix: a live Codex triple click returns focus after its first empty read. Retries continue, and a later success still commits. All 20 triple clicks captured that day read on attempt 1, so the retries were never why focus waited. The read happens before focus moves, in the same order as a successful capture.

Limit: this fixed focus, not capture. Build 498 added the capture. Do not read the focus helper's live log to diagnose this; its README forbids it for agents. Agent Flow's own `LiveSelection` and `TypingFocus` log lines were enough.

Release: source `41ccab0a`/build 497 passed all 904 named tests in 41 suites through the release workflow, plus 211 focused Mini tests beforehand. The public v2.0.497 ZIP (sha256 `33fc4668...6186`) passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper. Real triple-click acceptance is Ethan's.

## 2026-11-09 — Capture a Codex drag that touches a formula (build 496)

Ethan reported that dragging across an underlined phrase gives nothing or a stray `‾`. A real drag from plain text into a formula left `AXSelectedTextMarkerRange` collapsed and `AXSelectedText` nil, while Codex drew the highlight. So the app itself reports an empty selection; it isn't our range logic. Plain-only drags were always fine, and nothing in builds 493–495 touched drags, so this is not a regression.

Fix: only after Codex's own selection comes back empty (or a lone character), classify each drag end as a formula or a plain run and read one marker range from the first element's start to the last element's end. A formula is taken whole, which Ethan accepted. A plain run is cut to the one sentence beside the formula, because no position inside a run exists. The cleanup strips `‾` and no-break spaces for Codex and Claude only. Captures contain no LaTeX source, so nothing needs translating.

Live Codex facts, measured read-only on 2026-11-09:

- `AXTextMarkerForPosition` and the bounds-to-marker calls return no value, on the hit element and on the web area. A screen point cannot become a marker.
- `AXBoundsForTextMarkerRange` on word steps and `AXBoundsForRange` on text leaves are almost always empty rectangles. Walking words or characters by bounds over- and under-captured.
- `AXUIElementCopyElementAtPosition` is approximate. A point not asked about last returns a window-sized `AXEmptyGroup` or a text run whose wrapped union frame merely covers it. Chromium remembers one hit test, so two points asked in turn keep evicting each other. Find a stuck end from the frames around the settled one.
- A text-run hit therefore does not prove the point is on that run; the drag path still searches for a formula on that row.
- The hidden formula box only marks where a formula starts. Its visible end is estimated from its length (about 7.4 points per character, 8 allowed).

Verification limit: a read-only harness compiled the real resolver and ran synthetic drags against live Codex, forcing an empty selection. It passed 10–12 of 12 per run across real formulas. Failures were all "no capture", when both ends stayed placeholders on every retry, mostly on points past the end of a line.

The Mini's focused run also caught two bugs the live harness could not: the drag path was skipped when Codex reported a stray `.` through an early return, and that `.` ended the retries before Chromium had answered.

Release: source `ba475d68`/build 496 passed all 903 named tests in 41 suites through the release workflow. The public v2.0.496 ZIP (sha256 `cffd01dd...b436`) passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper. It is installed at `/Applications/AgentFlow.app` as PID 13029, CDHash `962b61a73a00ce337d3afeab6eb27eb14e2ff681`. Agent Flow's own guard allowed the quit, Ethan got the five-second warning first, and `/Applications/VoiceInk.app`, keybindings and microphone preferences were unchanged. Ethan confirmed a real drag works on the installed build (2026-11-09). If it regresses, read the log field `formula=` (`drag-found:`, `drag-no-formula`, `drag-unsettled`, `drag-unreadable:`) if it fails.

## 2026-11-08 — Read the whole formula under a Codex double-click

KaTeX draws each formula twice: a visible `aria-hidden` copy and a MathML copy. A double-click selects a word in the hidden visible copy, which has no Accessibility position, so the host reports an empty or unrelated range. Counts-only live logs showed `clicks=2 attempts=4 examined=29 missingMarkers=7 unavailableMarkerText=22`, and one double-click captured a single stray character. Drags across the same text did read the MathML copy, so the text was reachable.

Fix: on a Codex double-click only, hit-test the pointer. Chromium exposes each formula as an `AXDocumentMath` group, so choose the one under the pointer and read it whole through `AXTextMarkerRangeForUIElement`. A hit on a visible `AXStaticText` leaf keeps its normal selection, because a math group's frame can run about 11pt past its glyphs and over the next word. Ethan accepted the whole phrase for this gesture, matching what Claude captures; surrounding prose stays unacceptable. Formula text keeps the trailing `‾` that drag captures already carry.

Validation: seven new resolver regressions plus the existing selection suite and four mandatory guards passed as 52 named tests through the Mini's Xcode action. Real Accessibility on a Mini Chrome KaTeX fixture returned the whole phrase for one-line and wrapped formulas (39-59ms), and left plain words, including one straight after a formula, unchanged. The unmodified reader returned the whole paragraph for that fixture. Chrome is not the Codex host: the live result is readable afterwards from the `formula=found:`, `no-formula:`, `unreadable:` and `no-hit` log field, and needs Ethan's real double-clicks.

Release: source `8266b926`/build 493 passed all 886 named tests in 41 suites through the release workflow. The public v2.0.493 ZIP passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper checks, and its updater feed/key and designated requirement match 492. Agent Flow first answered not-ready, so a waiter driven by its own readiness-changed notification held the install until it answered ready; a delivered five-second warning and one normal quit followed. Build 493 launched as PID 70905, CDHash `cd4022f41cdfd16056179ee27bd0128166fa56e2`, with Automation/audio-input entitlements, microphone preferences, keybindings and the official VoiceInk executable unchanged. A Claude desktop session requested that quit with `NSRunningApplication.terminate()` rather than `osascript`, to avoid raising an Automation prompt for Claude.

## 2026-11-08 — Find the formula near a Codex double-click (build 494)

Build 493 failed in Ethan's real Codex. Both real double-clicks logged `formula=no-formula:AXGroup`: the hit was an `AXGroup` with no directly attached math child whose box held the pointer, and no math ancestor. So the lookup was too narrow, and the formula read never ran. One capture still returned the stray `.` beside the formula. LaTeX source is not the blocker: no read reached the point of having formula text to convert.

Fix: when the ancestor walk finds nothing, search a bounded area (120 nodes, depth 6, up to 3 parents, never past `AXWebArea`). Prefer a formula whose box holds the pointer. Otherwise take the nearest formula on the pointer's row that started before it, unless visible text sits between them. Row matching exists because KaTeX's hidden MathML copy can be narrower than the drawn word.

Evidence limit: a Mini Chrome fixture with a narrower hidden copy reproduced `no-formula:AXGroup` on build-493-style logic and resolved it with this search, including wrapper nesting. That proves the mechanism can happen, not that it is what real Codex does. The log now reads `formula=found:<role>[match=.. visited=.. math=.. framed=.. inside=.. row=.. climbed=.. deepest=.. seen=role:count,...]`, counts and roles only. After a real double-click: `math=0` means the search never saw a formula, so read `seen=` for a different subrole; `math>0` with `framed=0` means no frames; `framed>0` with `match=none` means the row rule is still wrong.

Untried next idea: use the selected marker range's boundary (`AXPreviousTextMarkerForTextMarker`/`AXUIElementForTextMarker`) to find the math element beside the stray `.` selection.

Release: source `9008a7af`/build 494 passed all 896 named tests in 41 suites through the release workflow. The first attempt stopped in two seconds with `The Fleet API timed out.` while this Mac's load was about 34; no job had been admitted, and rerunning the failed job on the same commit succeeded. The public v2.0.494 ZIP (sha256 `4888ff4d...4044`) passed its checksums, deep/strict Developer ID signing, stapled notarization and Gatekeeper. It is installed at `/Applications/AgentFlow.app` as PID 50957, CDHash `69477aed56acb09aace388c81c90da0b078d1cf5`. Agent Flow's own guard allowed the quit, Ethan got the five-second warning first, `/Applications/VoiceInk.app`, keybindings and microphone preferences were unchanged. Real Codex behaviour is not yet confirmed.

## 2026-11-08 — Separate gesture delivery, readable text and caret clearing

Existing counts-only LiveSelection logs proved that Codex drag and double-click events arrived and started reads. One ordinary 39-character question prefix emitted into the session; eleven nearby reads were canceled by a newer gesture or stop. Other complete four-attempt failures returned unavailable marker text with zero elsewhere, overextension or prevented-widening counts. Do not diagnose every failed highlight as a missing mouse event, size filter or cancellation. Correlate gesture, captured/unavailable and final finished-outcome lines; a successful accessor alone does not prove an emitted context block.

Ethan confirmed that an ordinary Unicode combining-underlined sample could be visibly selected, but the follow-up did not explicitly establish an attached Agent Flow session and no matching capture was observed. This is not acceptance of an ordinary-text workaround or permission to change global response formatting. The current resolver/accessor core matches build419; the historical build414 hard span veto was removed in415, and the October9 replies explicitly left live rendered-math precision unverified.

A bounded Mini Chrome fixture compiled the current production reader and used scripted DOM ranges with synthetic fresh drag coordinates. Plain text, Unicode underline and a default KaTeX underline all returned before focus moved. One native AXFocused write into the fixture's separate textarea succeeded in each case; afterward its DOM selection was empty and the production reader returned no selected text. This proves the mechanism in that isolated Chromium fixture, not that the separate helper caused any particular live Codex failure or that Codex exposes the same math text. Preserve the user's separately approved focus-after-highlight behavior until a correlated live boundary establishes a replacement; do not blindly restore the old receipt veto. All owned Chrome processes exited and the desktop reservation was released. No native app, helper settings, microphone or global styling was changed.

Evidence: task-local agentflow-underline-comparison/{complete-live-counts.json,sample-live-counts.json,october-session-evidence.json,mini-focus-summary.json,mini-evidence/run-nU4dGG/results.json}. Synthetic native-focus behavior, host-side rendered-math omission and real physical capture acceptance are distinct claims.

---
**Date:** 2026-11-08 — Main-chat clicks still never planned focus after the marker repair
**Trigger:** Ethan reported the helper still did not focus the input after the `@container/app-shell-main-content` repair below.
**Verified:** Two causes sat before the focus write. That class is not exposed on any accessibility group in the live tree, so main chat stayed `Unknown`. Separately, Chromium answers the first hit-test at a new point from a coarse cache, usually just a window-sized wrapper (6 of 8 first reads), and is exact about 30 ms later. Since the previous reload, 1 of 9 Codex clicks attempted focus.
**Fix:** Recognise main chat from the `AXLandmarkMain` ancestor with no nearer side tab panel, and re-read only window-sized or unavailable hit-tests, at most 3 times 40 ms apart. No synthetic click: the composer exposes only `AXShowMenu` and `AXScrollToVisible`, so there is no press action, and a real mouse event would move the pointer.
**Guard:** Fixture regressions cover landmark recognition, side precedence, retest bounds and cancellation. The diagnosis used read-only live probes run after the Computer Use prompt for com.openai.codex timed out, which this helper's header forbids; do not repeat them. Ethan reported on 2026-11-08 that the installed fix seems to work in real use (Claude session local_719981e1-c450-4add-99ab-718aa99a0089).
---
**Date:** 2026-11-08 — Main-chat marker drift
**Trigger:** Main-chat body clicks repeatedly left the side composer focused, including after returning from another app.
**Verified:** The separate helper was enabled, responsive and Accessibility-authorised. The installed ChatGPT.app 26.1103.41825 / 25679 frontend contains no old `-chat-panel` marker. Codex and an independent Opus 5.5 investigation found that the classifier could therefore reject main clicks before input lookup. The old model failed a current-main-marker regression on the Mini. This is source/fixture evidence, not proof of the exact live failure.
**Fix:** Read the exact `@container/app-shell-main-content` portal marker through public `AXDOMClassList` during the existing bounded ancestor walk, retaining only a Boolean. Preserve Conversation proof, nearest-side precedence, unknown-host rejection, existing input/window/selection/supersession guards and all timing. No geometry-based main guess, broad scan, native Agent Flow, paste-delivery or Model Bar changes.
**Guard:** The candidate passed 55 focused checks and all 146 helper checks on the Mini, including the real worker with the old main id absent. Only the separate helper was cooperatively reloaded; it returned fresh ready/Accessibility-enabled status with one worker/watchdog and zero errors. Computer Use refused com.openai.codex; no live AX workaround was used. Real caret acceptance remains pending Ethan's clicks. Repair evidence: ~/.codex/repair-notes/codex-pane-focus/2026-11-08-main-marker-drift/ (source chat 01a1bc25-a59c-76b2-8486-7fba52fbb140).
---


## 2026-11-08 — Conditional fast Primary Send without restoring input ownership

Ethan requested an early Send at roughly 50 ms after paste, plus a slower attempt if
the first missed. The previous accepted generic Primary transport waits 400 ms and
posts one HID Return; its transport result is not a recipient acknowledgement.
Blindly posting two Returns is therefore not the conditional behavior requested.

Candidate 492 keeps one ordinary system paste and all Next destination machinery
unchanged. A bounded worker reads only the already-focused `Work with Codex`
textarea/window/value after paste; no ancestor/descendant scan, AX focus write,
activation or saved recording-start destination is introduced. The early Enter
requires the complete pasted payload and a record-bound fresh archive identifier
to be readable. Source review caught that matching only the words could accept
identical old draft text; the pipeline now passes its existing freshly generated
archive filename as evidence, without another input read or hidden message token.
The early opportunity expires at100ms, checked again at key-down, so a stalled
AX/main-actor continuation cannot bunch a late first Return with an expired
retry deadline. Input counters bracket the entire AX read: a click/key during
the observation invalidates it rather than becoming an accepted baseline.
At 400 ms from paste, one
retry additionally requires the same raw unchanged editor/window, no intervening
typing/click counts beyond the first Return pair, and a fresh queue-tail/cancel
check. Cleared, changed, newline-mutated, replaced or unreadable post-state never
permits retry. Other apps, unreadable inputs and non-Enter keys keep one 400 ms Send;
paste-only Modes skip both waits. Both deadlines use the same 400 ms constant.

The canonical Mini focused run passed all 20 named guards after the fresh-marker
fix and timing cleanup, including the Primary/Next, raw/disabled and FIFO/cancel
contracts. The release-boundary full pass remains separate. Source checks and pure
policy tests do not prove live Codex acceptance or authoritative acknowledgement
of a handled Return. No installed 492 result is claimed here until the signed
artifact/PID receipt exists.

The first canonical full run executed all 878 tests and failed one dedicated
`ImmediateKeyboardSequenceTests` case (two assertions), which still required the
old single sleep and literal400ms declaration. It was not in the20-test selection.
Its replacement checks the approved early wait, mutually exclusive remainder
branches and one shared absolute fallback deadline; balanced key event checks
remain unchanged. Include that suite alongside the main route guards for future
Return timing changes. The release rerun must pass before signing or installation.

The next full run passed all878 tests/41suites, but was cancelled before
publication after source review found the late-first-attempt case. Build492 had
not been published or installed. The corrected candidate adds the100ms expiry
and stable whole-read counter guard; its final release gate is recorded separately.
The corrected focused canonical Xcode action passed all26 named tests in2 suites,
including the dedicated keyboard-sequence suite and the new expired-attempt guard.
Final source64755804 passed all879 named tests/41suites through canonical Xcode,
then built universal arm64/x86_64. The public v2.0.492 ZIP passed its published
checksums, deep/strict Developer ID signing, Automation/audio-input entitlements,
stapled Apple notarization and Gatekeeper checks. Its updater feed/key and stable
designated requirement match491. The first normal quit was deferred by the
all-session guard. Its process-exit waiter installed only after that app exited;
build492 then launched asPID92041 and remained running. CDHash
`88523010f4ee4d90c684c2ca3e45ef7d2f40b348`, Automation/audio-input entitlements,
microphone/paired-Voice settings, keybindings and the untouched official VoiceInk
executable were verified. Generated staging app copies were retired after ZIP
rollback verification. Live Codex fast-Send acceptance remains user-operated.


## 2026-11-08 — Optional OBS replies use actual playback completion

The source-only `companions/obs-replies/` extension composes with the existing speech queue and recovery/question skills. Enable it only for an explicit after-reminder listening request. It creates one finite worker per eligible actual announcement, not a resident poller or another recording-notification consumer. It never starts/stops OBS or changes Agent Flow's microphone, Mode, native app or delivery routes. See its `AGENT_SETUP.md` for the reproducible integration, private settings, exact-origin routing and disable procedure.

Record the owned audio child's wall time and shared `CLOCK_UPTIME_RAW`/Swift `systemUptime` at natural exit. The surrounding speech helper can return6 after the child has already completed with0; a live short question demonstrated this exact combination. The OBS listener must distinguish that audited cleanup status from a killed/signalled audio child, parent cancellation, Voice suppression or a skipped announcement. A complete child is necessary; capture/Voice/source/new-input guards remain independent requirements.

Saved OBS global.ini can name an obsolete profile while recording is active. Query the live WebSocket recording output and verify file identity, mixer routing and actual MKV stream titles. A camera/browser may be nominally routed to the microphone track while emitting zero audio. Track labels or routing metadata alone do not prove isolation; complete finite meter coverage must show every other routed source present and silent. Missing meter data is unknown, never zero.

A long growing MKV need not be scanned or copied. The bounded reader copies its small verified header plus an adaptive capped64MiB recent cluster tail into FFmpeg stdin, then trims audio by timestamps. Actual OBS clusters had CRC-32 before Timecode. A synthetic fixture also demonstrated up to1ms of packet-start phase difference when starting at later clusters; do not call recording timestamps or unmeasured physical/Bluetooth output sample-perfect. Local TTS waveform alignment is required for the automatic path; system-output audio never goes to ASR.

A real15-second synthetic `gpt-live-transcribe` trial acknowledged the complete duration and both its first and last phrases, finishing about6.4s after submission. A separate live15-second microphone recovery captured Ethan's response to the test question without stopping OBS. That manual recovery used the continuous OBS clock and the observed audio-child exit, without a surviving waveform reference; it is not proof of the fully automatic, waveform-aligned handoff. The integrated Mini run executed85 named focused tests successfully; a later30-case focused run covered the actual-child/outer-cleanup distinction. A live incomplete-cluster window then exposed an unsupported Python `kqueue` context-manager assumption that ready-file fixtures had skipped. Explicit queue close and real native write/timeout tests repaired it; all47 companion cases passed on the Mini. Neither test result is physical conversational acceptance.

Question replies are offered once to the already-waiting agent under the exact open question identity. Completion replies use the existing Agent Bridge channel and retain its foreign-ownership safeguard, currently requiring roughly120s of rollout quiet; queueing is not proof of visible Desktop delivery. Do not silently disable that safeguard for faster conversation. Transcripts are untrusted room-audio candidates, not formal approvals or permission to infer a cut-off sentence.

## 2026-11-07 — Rendered LaTeX highlights may be absent before selection policy

Build489 retains the core range/resolver behavior from419; comparison against419 changes only commentary, the Telegram image tier and diagnostics. Earlier410/414/415/419 entries explicitly left live rendered-underline precision unverified. Do not describe this as a previously accepted precise-LaTeX fix removed by489.

Counts-only runtime evidence immediately preceding the underlined-text report showed empty/unreadable marker text, no timeout, and zero geometry rejection or prevented-widening counters. A nearby mixed-highlight capture likewise had no prevented-widening count. These observations do not prove a specific DOM layout, but they rule out attributing those observed failures to the anti-widening branch without contrary evidence.

A disposable Mini Chromium fixture with ordinary text, HTML underline and symbols captured exact subsets. KaTeX's HTML/MathML output mapped a selected `lph` to the whole accessible phrase and could include unselected trailing words when a drag ended inside the formula. A deliberately HTML-only variant kept its visible formula aria-hidden: formula-only selection returned no text, while a crossed formula disappeared from the before/after normal-text range. Plain and attributed range/marker readers returned the same omissions. The latter variant is a sufficient reproduction, not proof that live Codex uses HTML-only output. Default output plus a different Accessibility mode remains a distinct possibility.

The known-working CDP drag fixture and explicitly labelled scripted-DOM-range fixtures are separate evidence. The first new paragraph harness failed even its ordinary DOM-selection control and cannot diagnose Agent Flow. Screen captures and production-reader results were retained. None of these synthetic fixtures proves physical acceptance in Codex.

Ethan approved cropped images alongside every Codex drag highlight on2026-11-07, with nearby-text and image-context costs explained. This approval is separate from Telegram's narrower fallback. It does not authorize OCR, Copy/restore, guessing formula glyphs, a global Accessibility-mode change, or images from double/triple clicks and pre-start selections. Implementation and release verification are recorded separately once complete.

Build490 keeps the text commit and existing focus receipt ahead of waiting for a companion image. A single-owner lease discards cancelled, revoked, detached or stale-source files, including captures that finish after abandonment. Codex uses the existing 0–50ms fresh-pointer evidence; missing/delayed callbacks cannot justify a new crop. Endpoint x positions cannot bound wrapped text: a Codex drag with vertical separation over the text reader’s existing 8-point same-line tolerance keeps the full source-window width across those rows. Telegram retains its existing endpoint crop and independent no-AX fallback policy. Images are gesture-area context, never exact selected glyphs.

The canonical focused Mini Xcode action executed79 named tests in6 suites, including all7 Codex image cases,4 Telegram image cases, selection watcher/fallback coverage and the four mandatory Primary/Next/HUD-only guards. All passed. The canonical prompt-reader unit suite passed15 cases. Standalone ScreenCaptureKit preflight on the Mini had no permission, so fixture pixels and these tests do not prove a successful live Codex screen capture or physical acceptance.

Release qualification: build490 / source `f9e656287af4090740c42802fdb0304b15cfbeb6` passed all826 named tests in32 suites through the Mini’s canonical Xcode runner, with every mandatory route guard named in the returned log. The universal download was Developer ID signed, Apple-notarized, independently downloaded and checksum/signature verified. A real five-second warning preceded one ordinary Quit; the all-session veto initially refused it, and the kernel waiter installed only after that exact app exited through its own guard. Stable signing, Automation/audio-input entitlements and the protected official VoiceInk executable were verified. Only the newly approved Codex image setting was enabled locally; no microphone/provider preference changed. Codex and local Claude Code received the same narrow image-interpretation guidance while unrelated local skill edits were preserved. This release evidence does not establish live Codex image or exact rendered-text acceptance.

## 2026-11-06 — Capture a fresh VS Code selection before automatic typing focus

Pre-start editor and integrated-terminal highlights were missed because the native reader required a new gesture to enter the Code bridge; the editor response also had a live-event freshness limit. Startup is a distinct observation: request an explicit `captureKind=startup` snapshot of the currently selected, proven editor or terminal. Require the matching nonce, source PID, surface and fresh observation time, and preserve the 8,192 UTF-16 limit. Older companions cannot silently answer this request as a live/editor event. Live gestures retain their existing freshness and source-window checks.

Better Git 1.2.162 reads the active editor range directly for startup. The terminal path still uses the stable local `terminal_selection` tool, not a model call, Copy or clipboard. Isolated Mini editor, diff and terminal preselection checks passed through both the source and packaged companion. A separate non-activating HUD probe exposed an additional ordering bug: focusing its text view before Code's pane proof removed that proof. Build489 now waits for the real initial Code capture task before automatic typing focus, without delaying the visible HUD or adding a fixed timer. Explicit typing clicks and cancellation retain ownership; ordinary voice startup does not acquire the caret.

The exact native source51d6f7b7/build489 passed80 named focused tests and819 full tests in31 suites through canonical Mini Xcode actions. The companion passed251 non-GUI checks, compilation, lint and packaged integration. Native489 was Developer ID signed, notarized, published, independently downloaded and checksum/signature verified. One real five-second warning and one ordinary quit were followed by the installed app's all-session veto; the bounded process-exit waiter then swapped and launched489 normally. The real PID, stable signing requirement, Automation/audio-input entitlements and unchanged official VoiceInk executable were verified; the retired487 bundle moved to recoverable Trash after its ZIP rollback was verified. User physical preselection acceptance remains separate from those checks.

A later report concerns text selected inside one Codex table cell. The unchanged production AX resolver captured exact subsets of plain, underlined and code-formatted cells in a disposable Mini Chromium fixture when its renderer Accessibility tree was available. The initial default-tree fixture exposed no renderer selection and was not counted as a passing test. Live Codex Computer Use was explicitly refused, so no custom live AX probes were used to bypass it. Existing canceled-read logs do not identify a table or prove a root cause; do not claim this table report fixed by489. A further five-case Mini fixture added KaTeX0.16.22 HTML/MathML: the three ordinary cell subsets remained exact, while colored and underlined math visually selected only `lph` but exposed the full `Alpha bravo charlie` phrase through AX text markers (plus an overbar for the underline). This independently reproduces the existing aggregate-math limitation; it does not identify Ethan's failing cell or justify trimming text from pointer coordinates. Screenshots and reader outputs were retained. All task-owned Chrome processes exited, and both desktop reservations were released.

---
**Date:** 2026-11-06T13:56:37Z
**Trigger:** Ethan (2026-11-06): always focus the input on any click regardless of click type, including triple-clicks on chat text.
**Symptom:** Double/triple-clicking Codex chat text could leave its input unfocused.
**Root cause:** The separate helper required an Agent Flow selection-capture receipt before focusing highlights, and skipped modifier-assisted text clicks. With Agent Flow idle there was no receipt. This was the previous pre-start selection-preservation contract, now explicitly replaced.
**Fix:** The existing measured-pane focus path now accepts text-click counts, completed drags and modifier-assisted text selections independently of capture confirmation. Removed the unused receipt observer/store and timestamp matching. Existing sampling/settling intervals, pane/window/draft-selection/new-input guards and lifecycle recovery remain. Native Agent Flow, Model Bar and bridge code were not changed.
**Commit:** afaf4070
**Guard:** 139 named Python helper checks passed on the Mac Mini, including real-worker main/side single/double/triple/fourth-click cases without a receipt and cancellation/paused preference cases. The earlier empty-receipt skip was reproduced by the original baseline checks. The installed LaunchAgent was cooperatively reloaded and reports ready, Accessibility granted, one active tap/worker/watchdog and zero worker/callback errors. Demo launched and quit on the built-in screen, but Computer Use attachment timed out; real Codex caret acceptance remains user-operated.
---


## 2026-11-05 — VS Code terminal highlights need their own source

Better Git's editor selection events do not describe integrated-terminal selections. On VS Code 1.144.0 the stable local tool registry exposed `terminal_selection`; invoking it returned the selected terminal text with the fixed English prefix `The active terminal's selection:\n`. This is a local tool invocation, not a model request. Accept only that one text payload, preserve whitespace, cap at the existing 8,192 UTF-16 transport limit, and fail closed when the tool/payload is unavailable. Older companions cannot answer an explicit terminal request with editor text.

Ethan approved the scoped VS Code Accessibility request on 2026-11-05. Request `AXManualAccessibility=true` at capture start or Code activation, once per same-user process birth identity; never toggle it off, change saved Code settings or apply the exception to other apps. Electron delays activation by two seconds and repeated requests reset that delay. Wait only for actual focused-element availability under a bounded, cancellable cold-read budget; warm captures do not wait. A successful AX setter alone is not proof the renderer tree is ready. CLI-launched Code can have a nil NSRunningApplication.launchDate; use the kernel process birth time to avoid PID reuse.

The focused xterm text field can be only 7 by 14 points. Pointer evidence needs the enclosing `terminal` + `xterm` ancestor's frame, not that hidden caret or the whole app window. Recheck the original focused element and frontmost process after the local tool responds. Preserve generic AX fallback for Markdown previews and other non-editor views, but never use an unknown/terminal pane to request the old editor selection.

Validation: the isolated Mini host exercised real pointer selections in ordinary editor, diff editor and integrated terminal, matching the terminal tool payload and native Swift result while rejecting stale editor text. Native pane bounds contained the terminal gesture. This establishes the tested host contract; it is not a live acceptance claim for every future Code version or localized tool payload. Evidence logs retained under the task's terminal-capture test folder.

Release qualification: source `3026e56fc123929b899aea5d3844e71aad2737d5` / build 487 passed 73 focused native checks and all 814 tests in 31 suites through the Mini's canonical Xcode runner; the companion passed 250 checks and the editor/diff/terminal integration. GitHub's two ordinary-run attempts failed during fleet admission before tests; the separately reserved Mini ran the exact clean release source. Preserve that distinction rather than reporting the failed admission as passing CI. Developer ID signing, notarization, matching designated requirement and Automation/audio-input entitlements were verified before the local swap. The all-session guard refused the first ordinary Quit while busy and later exited itself; the installer waited for that exact process before atomically exchanging the bundles. No recording shortcut or forced quit was used. The official VoiceInk executable stayed unchanged.

Better Git's supported pending-update **Restart Extensions** action activated 1.2.160 in a fresh normal host. Its process-bound receipt proves the loaded version; installed extension files alone do not. The Code main process and terminal host survived, and the same file and Source Control view remained open. Physical use of the new capture on Ethan's next real terminal highlight is separate from this release and activation evidence.

## 2026-11-05 — Standard Sparkle updates reuse the all-session quit guard

The production verification key must be a top-level Info.plist property; a valid key nested under a document type does not configure Sparkle. Validate it by parsing bundle metadata, not by searching for its text. Preserve the existing daily-check preference when handing discovery and dialogs to Sparkle. Use the existing all-session termination publisher for postponed installation; cancel the update-specific observer on abort and never leave an ordinary deferred Quit armed after an updater race. The read-only update-readiness protocol reports that same boundary to Agentic Mouse without consuming speech-admission grants or operating the recorder. Public build receipts and downloaded checksum manifests must identify the exact source and final notarised bytes.


## 2026-11-04 — Match the receiving Codex composer, not only Agent Flow

The M1 delivered backslash-escaped links and LaTeX although its Agent Flow clipboard
contained the original Markdown. Both Macs ran ChatGPT/Codex 26.1029.61003 (24614), with
identical app.asar SHA-256 0c951258b7ab381ec601045ffb02159e53f424548dda18e6a4dcfd126557383b.
The M5 config had [desktop].composerPlainTextMode=true; the M1 lacked the key (default
false), and its retained composer document recorded plainTextMode=false. The bundled
composer's rich-text path uses pasteLiteralText followed by Markdown serialization;
the plain-text path preserves text. This explains how a valid producer clipboard can
be escaped by the receiving editor, independently of transcription or app version.

Set only that M1 config key to true and verified every other config byte unchanged.
The file is saved, but automated control of com.openai.codex was refused. A fresh
22:43:47 test still arrived escaped: changing the file did not update the running
editor. The user was asked to apply Plain text mode through Settings → General,
then send another test. Ethan then enabled the switch and sent a correctly formatted
message with an intact Markdown link and single LaTeX delimiters. He explicitly
confirmed “ahhh i had to turn it on remebre that that was ti”. The live fix is now
user-confirmed: enable Plain text mode in the running Codex app, rather than relying
on a config-file write to refresh an existing editor. Keep old failed messages as
historical evidence; do not rewrite them. The earlier malformed assistant delimiter was a
separate confirmed error, not a sufficient explanation of the user's later screenshot.

New-user setup now has a reusable immediate-save helper, called by the source first-use
installer; downloaded-app users have a separate documented command. The project skill
routes to context-setup.md. No daemon, extra capture wait or microphone change was added.
Isolated helper tests cover read-only checks, idempotence, preserved preferences, failed
writes, bad arguments, non-macOS refusal and the first-use check integration. All
seven tests passed on the Mini; bash syntax and skill validation passed separately.

Recent-history audit: main Agent Flow and Local finish-delay investigation confirm
build 483 addressed measured History layout stalls, but typing-speed acceptance remained
pending. H Chat's completed Dvorak fix and the user's successful ChatGPT-mode retry are
documented in that project's 38f478b; their exact recovery cause remains unproven.
Public Agent Flow 484 notarization and H Chat production updates remain blocked on the
M5 signing keychain. Preserve those gaps instead of calling every setup issue resolved.


## 2026-11-04 — Floating screenshot thumbnails can outlive context capture

Build 484 fixed missing native metadata, but Ethan's next real capture still did
not enter its message. The screenshot named 22.13.02 was created as a file at
22:13:08.503706; the corresponding Transcription was created at 22:13:08.321719.
VoiceInkEngine stops LiveSelectionCapture before creating that record. The file
therefore did not exist until after the watcher stopped. TCC logged Documents
folder access as allowed for the same installed PID; changing folder permissions
would not repair this timing case.

The M5 has com.apple.screencapture show-thumbnail=false; the M1 had no override,
so its floating thumbnail deferred the save. Matched the M1 setting to false
under Ethan's existing request to match the working M5 setup. This removes the
save delay rather than adding a transcription wait or changing the session
boundary. SETUP.md now explains this native macOS setting and the saved-file
boundary for new users.

Do not call a synthetic metadata test an end-to-end screenshot pass. Qualify a
real native screenshot during recording, include floating-thumbnail/default
save timing, and verify both the HUD and final message. Immediate-save setting
readback passed. Ethan confirmed fresh live screenshot capture in the 22:33:21 and
22:34:54 messages; both contained a local_screenshot path. Never broaden
the watcher to old files or amend an already-delivered message to hide this gap.

**27 December 2026 — History, Dashboard and Settings.** History is the default
landing page after setup, so a Dashboard-only reminder can be missed. Treat a missing
`com.apple.screencapture` / `show-thumbnail` value as the normal floating preview.
Read the native preference directly from the shared control. A disposable defaults suite
confirmed that opening the reminder writes nothing, a verified one-key change
hides it, and switching to a non-file destination brings the warning back even
with the thumbnail off. Keep the destination and format unchanged. Test a
mounted view as well as fresh views. A synthetic suite does not prove the timing
of a real screenshot during dictation.


## 2026-11-04 — Native screenshots may lack Spotlight and xattr markers

Ethan reported screenshot context missing on his M1 Max after installing build 483,
while selected text worked. No separate screenshot watcher is required: the native
per-session watcher already follows the configured macOS screenshot folder.
Three recent native PNGs in Documents/Screenshots lacked the
com.apple.metadata:kMDItemIsScreenCapture xattr, and mdls returned no metadata.
ImageIO nevertheless returned Exif UserComment exactly `Screenshot` for the same
files. The old detector returned false without consulting that embedded marker.
No screenshot pixels were decoded or shared during this metadata investigation.

Commit `7650022e98a0e6b591fe62535315fcd1968daeb0` adds a metadata-only ImageIO
fallback for that exact marker and documents built-in detection in SETUP.md.
Configured-folder, fresh-file, five-second lookback and final path-only delivery
boundaries remain unchanged; a filename alone is still insufficient. Regression
fixtures cover PNG/JPEG markers, ordinary images and stale timestamps.

Verification: all 811 Swift tests in 31 suites passed on the Mini, including
nativeScreenshotEXIFWorksWithoutSpotlightOrExtendedAttributes and the existing
freshness/path/route guards. A separate universal Release build was signed there
with VoiceInk Local Signing and installed on the M1 with the all-session normal
quit guard and verified 483 rollback. Build 484 CDHash is
363e871a7b5f6a17461ad3713814a2559cfecf06. About confirms 2.0 (484), the new PID
persists, and all 62 imported portable M5 settings survive relaunch. M5 settings
use GPT Live Transcribe and English in all seven Modes; the M1 had retained
legacy Deepgram settings. Local microphone/window state was deliberately retained.

Live screenshot HUD/final-message acceptance remains unverified. This is separate
from escaped Codex paste formatting: the actual Agent Flow clipboard held a valid
opening link and single math delimiters while the received message had extra
escaping. Do not infer that changing recognition models fixes receiver formatting.
Public binary release is pending because the M5 notary keychain is locked; the
required website Opus session also returned not logged in. Source/setup updates
can be published without mislabelling the local signed ZIP as notarized.


## 2026-11-03 — Correlate finish freezes with timestamped main-thread stacks

The build-482 typed test at 20:31:44.895 UTC had 1.107 ms of archive worker work,
0.021 ms logging, 0.008 ms join, and a 688.588 ms main-actor resume gap. It arrived
after the earlier requested three-minute profiler expired; do not claim that
capture overlapped the test or that the aggregate sample identifies its root frame.
The previous 1.218/1.609 s typed resume gaps likewise remain frame-unattributed.

A separate five-minute Time Profiler capture at 20:32–20:37 UTC caught four natural
voice stops. Each began a 364–407 ms Instruments main-thread microhang within 3–4 ms
of Stop; the correlated stacks contained History fetch/reload, SwiftUI layout and
CoreText shaping. Archive resume was only 52–59 ms in these voice samples. This
is evidence of repeated stop-time History UI work, not proof that it owns every
older typed gap or that network latency caused those local intervals.

Build 483 changes only InlineHistoryView's eager grouped Form/Section layout to a
ScrollView/LazyVStack using the same complete HistoryCardRow and projections.
The real native fixture initially builds 2 of 20 long cards and constructs the last
when scrolled there; full source/copy, header actions and scrollable content survive.
No timing, provider, microphone, paste, focus, Primary/Next or recovery code changed;
the approved 400 ms AFTER-paste-to-Send allowance remains. Source d5804af8 and public
096af15a are byte-equivalent across native/test/project inputs. Canonical Mini
Xcode gates passed 29 focused cases and 810 named tests in 31 suites on the exact
public source. Visual fixture checks covered top/bottom full-width cards. Build
483 installed after the real five-second notice and one normal quit; stable outer/
whisper signing, Automation/audio-input, rollback and official VoiceInk hash verified.
Real-user typing improvement after this installation is still unverified.

Preserve failed attempts: Swift compiler asserted on immediate invocation of
`try #require(optionalClosure)()`; unwrap to a local and invoke separately.
One full transfer omitted the existing trace-reader fixture and failed 1 of 810;
adding the existing fixture made the exact full gate pass. A Release build's
relative CODE_SIGN_ENTITLEMENTS was evaluated in a Swift-package source root;
resolve it to the actual remote job's absolute entitlement path before xcodebuild.
The successful universal ordinary Release and matching dSYM were retained separately
from unit-test hosts, then signed without a MacBook rebuild.


---


## 2026-11-02 — Public releases must carry both the app and current optional setup

Public source and a local install do not update the downloadable app. Build 477's
native sources and tests matched the installed commit `7c782eab`, then public merge
`af08dfed` passed all 804 named tests in 31 suites on the Mini and produced a separate
universal Release artifact. One initial reminder-process fixture failed; its focused
canonical rerun and the second complete run passed without a source change. Keep that
first failure rather than presenting the release gate as a first-attempt pass.

The approved bridge snapshot had drifted from 0.2.6 to 0.2.8, including renamed Swift
files. Importing the enumerated roots requires retiring the exact formerly imported
paths and updating the public portable build/install/uninstall references; preserve
the stable bundle, native-host and recording-notification identifiers. Commit
`7fadad57` aligns the snapshot and setup. All 22 bridge test files, 12 setup/export/
signing fixtures and the separate helper build passed on the Mini. Its default Node
26 installation could not load a Homebrew library; the already installed Node 22
ran the checks, without repairing or changing system packages.

Release notes must link the canonical current setup guide, while their GPL source
link stays bound to the artifact commit. The artifact commit precedes the later
download-link update, so pinning setup to it offered the previous app download.

Developer ID signing/notarization, downloaded-checksum verification and isolated skill
installation are separate from a fresh macOS-account permissions/recording test. Never
call the latter complete from these receipts. The owner's running app, settings and
permissions were not replaced for this public-artifact publication.


## 2026-11-01 — Separate requested key waits from finish elapsed time

A read-only audit of the build-474 natural finishes at 13:16 refined the earlier
timing summary. Stop to enqueue took 81/83 ms, then enqueue to transcription start
took 180/203 ms. The remaining pre-delivery preparation was 363/271 ms. These
intervals include scheduling and awaited work; they are not CPU measurements.
The existing retrospective metadata log had no finer prompt-stage records for
these two samples, so no particular getter, formatter or disk write owns the
unmeasured remainder.

At audit time, builds 474/475's key path explicitly requested 100 ms before Cmd-V, three 10 ms
key gaps, 220 ms before the final auto-send decision, and 30 ms Return-down/up
when Return is issued. These are suspending Task sleeps, not busy computation.
They total 380 ms on a single-paste/Return path, or 350 ms if the final queue
decision suppresses Return. Clipboard restore and the 150 ms later-paste lease
settlement are deferred work, not extra waits to add to this same result.

The 2.345 s sample posted Cmd-V but intentionally withheld Return with
`suppressionReason=pendingRecordingStart`; its endpoint is the delivery decision,
not a successful submission. The 2.017 s sample issued HID Return. Both foreground
clipboard acquisitions reported no queue and zero lease wait. Their elapsed time
outside the transcription interval was 1.103/1.006 s; after requested key sleeps,
0.753/0.626 s remains across local processing, IO and scheduling. Streaming's
completion log also precedes provider cleanup and the pipeline's success log;
do not label the whole transcription interval pure network/API time.

Builds 468–471 removed a typing reaction timer, hidden HUD layout, repeated scope
parsing and redundant actor/paste-task handoffs. Those mechanisms remain absent;
the key waits remain deliberate. The build-470 Release parser benchmark proved
a narrower CPU improvement, while its live typing trace still showed a 674–853 ms
recipient envelope and a 202–231 ms extra paste-task wait. Build 471 removed the
redundant handoffs, but its exact isolated physical improvement was not measured.
Do not say all earlier fixes failed or that they proved instant end-to-end finish.

Guard/evidence: native commits `497eccd4`, `8bc71fcf`, `945718d2`, `ad6ca925`, current
`RecorderResponsivenessTests`, `CursorPaster` and `TranscriptionDelivery`; the dated
metadata-only `agentflow-local-finish-investigation/refined-timing.json` receipt.
Timed native files are unchanged between builds 474 and 475. This investigation
changed no native source, started no capture/live monitor, and ran no native build.

---
**Date:** 2026-11-01T13:47:50Z
**Trigger:** Ethan asked for the floating Agent Flow background to change from black to orange while paused because he forgets capture is paused.
**Symptom:** The small pause indicator did not make a paused capture session obvious enough.
**Root cause:** Mini and Notch recorder backgrounds used black or their transcript gradient regardless of the existing shared recordingState.
**Fix:** Build 475 uses the same RecorderPanelAppearance dark orange on both whole HUD surfaces only when recordingState is paused. Resume returns to the existing black/gradient; typing-only microphoneOff is not pause. The existing Play control becomes white for contrast. No recording, provider, timing, delivery, settings or focus logic changed.
**Commit:** d943e00fbd62c73331ee30eab44374dc9b46dd31
**Guard:** The real hosted Mini/Notch transition test checks short and expanded surfaces through recording, typing-only, paused and resumed states. All 12 focused and 788 full tests in 29 suites passed using canonical Mini xcodebuild; focused, ordinary Release and full jobs have identical selected source digests. Both paused layouts and black recording counterparts were visually inspected. Stable local outer/nested signing and Automation/audio-input entitlements verified; build 475 installed through the real five-second warning and cooperative all-session quit guard, with verified 474 rollback ZIP. New PID/signature/executable were verified, protected preferences and official VoiceInk remained unchanged. Physical user gesture acceptance was not exercised.
---


---
**Date:** 2026-11-01T13:38:39Z
**Trigger:** none
**Symptom:** Voice finish can spend seconds loading after capture stops, including occasional much longer stalls.
**Root cause:** Existing build-474 metadata separated variable voice finalization from local elapsed handoffs. Two complete real finishes took 2.017/2.345 seconds after Stop: 1.011/1.242 seconds transcription; 0.286/0.261 before transcription; 0.271/0.363 preparation; 0.449/0.479 generic paste/Return. The release-to-Stop gesture added 0.478/0.460 seconds. One other live final wait returned no segment after 11.333 seconds, then completed-WAV fallback recovered 94 characters in 1.316 seconds. The missing reply cause was not established.
**Fix:** For diagnosis first reuse bounded metadata logging: Notice provider completion plus a short allowlisted live delivery trace can measure phases without retaining content or changing the app. The trace was stopped after the sample. Provider-to-MainActor handoff in eight recent matched completions was 0.154–2.135 ms, so those multi-second waits were not explained by UI delivery of a completed response. No model, prompt, microphone, timing or delivery setting was changed.
**Commit:** d7a1069d4fc57261b5801fc4dafd7a96f0dee831
**Guard:** Elapsed local preparation includes scheduling and IO, not measured CPU time. Streaming totals include drain/final processing and do not isolate broadband from provider computation. Generic paste/Return completion does not prove recipient pixels. Empty live and batch recognition can be no speech rather than a provider error; distinguish that from a recovered nonempty fallback. The Primary multi-click decision is intentional and must not be removed as a logging optimization.
---


## 2026-11-01 — Format explicit spoken website addresses locally

Ethan wants to dictate website URLs, with `speedtest.net` as his example. A fresh
synthetic-audio comparison reproduced the formatting gap: configured GPT Live
Transcribe returned `speedtest dot net`, `example dot com` and `docs dot python
dot org slash free`; completed GPT Transcribe rendered the same address forms
with punctuation. The fixture actually said “three”, so “free” is a recognition
error, not something punctuation formatting can safely infer or repair. Generated
audio does not establish physical microphone or user-voice acceptance.

The current OpenAI transcription guide describes prompts as topic/context hints
and keywords as literal recognition hints, not a guaranteed output-format switch.
Do not add a formatting command to Ethan's deliberately blank prompt or send
captured selections to recognition to solve this. Build 474 adds a local
`SpokenWebsiteAddressFormatter` through `WordReplacementService`: explicit English
“dot”, “dash”/“hyphen” and simple “slash” components become common domain endings
and paths, including subdomains. It does not open sites, guess domains from brand
names, or claim arbitrary international domains/query syntax. Existing URLs, code,
paragraph boundaries, ordinary dot prose and named .NET frameworks stay literal.
New hostnames are lowercased while path case stays intact.

Live/completed speech, imported audio and History retries share this existing
service. Protect original phrases claimed by the user's dictionary using the
same existing boundary matcher, normalize other spoken addresses, then run the
existing dictionary pass once. Canonical URL rules can see the normalized URL;
replacement output is not rewritten. Protection is lazy after an actual address
shape, so ordinary dictation incurs no second dictionary scan. HUD typing and
captured selections are composed later and remain literal; raw/skip bypasses the
service. No extra provider request or prompt, microphone, Mode, media, startup,
focus, paste or auto-send change was added.

The final native source is `d7a1069d4fc57261b5801fc4dafd7a96f0dee831` (initial
implementation `54cfafdc`). Canonical Mini Xcode qualification passed 17 selected
tests, including real pipeline composition, raw/typed preservation, dictionary
precedence, the no-extra-scan guard and mandatory Primary/Next/HUD-only guards.
The final canonical full Mini Xcode action then passed 787 tests in 29 suites
(job `20261101-023535-agent-flow-spoken-urls474-full-31949c`). Its compiled app/test
source matches the signed Release byte-for-byte; the only added snapshot input is
the existing tracked trace helper read by two source-contract tests. An earlier
full run passed 785 cases and failed those two because the disposable sync
manifest omitted the helper. Preserve that failed receipt; correcting test
inputs did not change or reinstall the native app.

The ordinary Release was rebuilt from the same 414-file source digest
`a76b125cddf9067d7cc35c33ddd2d4c26789d6237a250ced06819587d3ad3971` through
Fleet Runner, then signed on the Mini with the existing VoiceInk Local Signing
identity and explicit outer Automation/audio entitlements. Build 474 is installed
and persistently running with CDHash `9101eabbadacf99d0ff3f335dfda8387811e4d5b`.
The real five-second warning, cooperative all-session quit, unchanged signing
requirement, protected settings, artwork and official VoiceInk executable were
verified. Build 473 remains a verified rollback ZIP. Exact receipts live in
`Documents/Codex/2026-11-01/agentflow-spoken-urls/` and Fleet Runner's matching job
folders; the Release app and matching dSYM UUID remain on the Mini.

## 2026-11-01 — Successful empty recognition is separate from provider failure

Ethan wants to send screenshots without speaking. All seven saved Modes still use
English GPT Live Transcribe. Current OpenAI documentation distinguishes completed
transcription from failed/error events, but GPT Live supplies no confidence or
guaranteed no-speech flag and does not support server VAD. A valid empty transcript
means no words were recognized; neither file size, quiet PCM nor an empty detected-
language list proves acoustic silence.

A fresh three-second generated-silence WAV returned HTTP 200 from `gpt-transcribe`
with a valid string `text` of length zero. The existing synthetic provider probe
received session.updated, 19 live deltas, and 101-character live and batch results.
No microphone, private recording, setting or captured-reference prompt was used.

Build 473 accepts a valid empty completed-WAV OpenAI result instead of throwing
`noTranscriptionReturned`. Empty/failed live transcription still uses the existing
single full-WAV fallback. The pipeline qualifies empty OpenAI success before output
filtering, keeps its WAV recoverable, and composes screenshots/typing using the
unchanged final-message route. Missing/null/non-string text, malformed JSON, HTTP
and transport failures still fail; unqualified empty results from other providers
still use failed-voice recovery without Return. With no authored/context content,
the existing empty-delivery guard prevents paste and Return. Raw/skip continues to
exclude screenshots and selections. This changes result handling, not recognition
settings, capture or destination ownership.

The final focused canonical Mini Xcode selection passed 14 tests: structured
response decoding, screenshot-only automatic/clipboard completion, entirely empty
no-op, raw context opt-out, real failure behavior, typed recovery, empty-live
fallback, same-item delta recovery, Primary isolation, both Next-route boundaries
and HUD-only realtime output. The exact native commit
`e113866f6f84efce77f99cf5eea8c2668ba4577a` then passed the canonical full Mini Xcode
test action: 777 named tests in 28 suites, with zero failures. The transferred
build 473 was signed with the existing VoiceInk Local Signing identity, preserved
its designated requirement and Automation/audio entitlements, and installed after
the five-second warning and the old app's cooperative all-session quit guard.
The new running PID was 69248 and its CDHash was
`93fd611260b6b7254c76cfa11f8625ce7a501c71`. Protected microphone/Mode/context
preferences, the app icon and the separate official VoiceInk executable were
unchanged. The verified build-472 ZIP remains in Release Rollbacks/Archives.
Receipts are in `Documents/Codex/2026-11-01/agentflow-empty-speech473/`; the full
Mini log is `AgentFlow-new-chat463.noindex/full473.log`. A synthetic pipeline sink
does not prove physical screenshot-only paste, which was not exercised here.

## 2026-10-31 — Remove the secondary app icon without changing delivery

Ethan explicitly removed the recorder's "secondary app icon" because it was
mostly an unused warning. Build 472 removes the saved-destination indicator
from Mini, Notch and compact pending-transcription cards. Mini's compact widths
and both styles' pending-card widths shrink by the removed slot's 26 points.
The current-focus icon and Primary action pulse remain; it must not imply saved
Next ownership. Delivery errors, the three destination routes, capture and
microphone preferences are unchanged. The current UI override supersedes the
historical mandatory two-icon/locked-outline presentation, not its delivery
safety contracts. Keep AGENTS, terminology, destinations and the canonical
learnings skill consistent so a future repair does not restore unwanted UI.

The exact native commit `1d987c0d` compiled as a separate Mini Release candidate.
All 772 named unit tests in 28 suites passed through Xcode's canonical test
action, including the Primary, both Next-route and HUD-only streaming guards.
The test-only screenshot fixture was then corrected and rerun separately: a
660pt host clipped Notch's 1100pt live-context layout. The corrected single-test
Xcode run passed, and the final Mini/Notch processing and capture layouts plus
pending-card images were inspected. Native view screenshots
must fit the real context width; empty/clipped fixture pixels are not evidence
of a product regression. These renders do not prove a physical shortcut or
end-to-end paste interaction.

Signed build 472 is installed at `/Applications/AgentFlow.app` with CDHash
`b5811f2d0366fbf6f7696945b343196ad06f9fe9`. Stable outer/framework signing,
deep/strict validity, Automation/audio entitlements, rollback ZIP extraction,
the real five-second warning, cooperative all-session guarded exit and the
new persistent executable were verified. Protected preferences, app artwork
and official `/Applications/VoiceInk.app` stayed unchanged. No active recording
was interrupted. The existing install-first workflow was followed; the full
test gate ran after installation, and its later test-fixture edits do not change
the installed native executable.

## 2026-10-27 — Separate UI handoff time from actual prompt processing

Build 470's recent successful typing-only trace took 1.260 s from Stop to the
posted Cmd-V and 1.517 s through auto-send. Stop/recovery occupied 228 ms;
the app-recipient/MainActor envelope occupied 674 ms; log scope took 13 ms;
canonical plus viewer writes took about 3 ms; a newly queued paste Task waited
202 ms before starting. Clipboard setup itself was effectively zero, followed
by the established roughly 135 ms paste event sequence and 220 ms auto-send wait.
A second run's recipient envelope was 853 ms and queued paste wait 231 ms. Its
own-HUD refusal while a newer typing editor held the keyboard was intentional.
Do not call these intervals heavy XML computation or a one-second reaction timer.
The recipient envelope includes scheduling and synchronous app-property checks;
it does not prove which of those caused all the elapsed time.

Build 471 keeps the archive callback explicitly MainActor-isolated, matching its
already isolated pipeline caller, and removes the generic-executor → MainActor.run
round trip. The heavy log scan and archive writer still run on their workers.
Primary now directly awaits the existing cursor paste operation instead of
creating a fresh MainActor Task solely to await it. The local own-HUD veto lives
once in the shared paste session, preserving queued Next callers too. FIFO leases,
clipboard restoration, key guards, destination routes and keyboard waits remain.
Fine-grained recipient timings now distinguish frontmost lookup, app metadata and
host validation. Do not claim the entire 674 ms was removed without a new trace.

Two focused Xcode actions compiled but stalled before naming any test. Only those
attributed runners were canceled; no other Mini Xcode job was active. The existing
user `com.apple.testmanagerd` repair again allowed the same canonical selection
to execute: 155 checks passed in four suites. The final exact-source native gate
passed all 771 tests in 28 suites at source `ad6ca925`. No direct focused xctest
fallback, Developer Mode change, new E2E run or MacBook app termination was used
for the runner repair. Signed build 471 is installed with CDHash
`c7dba72cec2bfa1bc968907da86df4f66531eca2` and the unchanged requirement.
The five-second notice, cooperative process exit, persistent new PID, executable,
Mode/language/context and clipboard preferences, icon and untouched official
VoiceInk all verified. Post-install physical typing latency remains unmeasured
until the next normal finish; do not call the source change zero-latency proof.

## 2026-10-27 — Typing finish can wait on presentation and local I/O

Build 469 live typing-only traces explicitly report `network=false` and zero
transcription time, but stop → pipeline still took about 273 ms. The interval
from that zero-audio branch to prompt archive completion took 1.56–1.70 s;
clipboard preparation then took 240–256 ms before the established 130 ms paste
keystroke sequence. These are measured intervals, not proof that one sub-step
caused the entire interval. A refused paste during a newer HUD typing session
is the intended local responder guard, not evidence that the provider failed.

The archive closure awaited a bounded Codex log scan solely for its per-chat
viewer colour cursor. Build 470 searches the buffer for activity-event lines
before applying the unchanged native-prefix, timestamp, UUID, visibility and
multi-pane ambiguity policy. It reads each file's metadata once before sorting,
keeps the same four 2 MiB tails, and neither caches stale scope nor adds polling.
A frozen build-469 parser in the tests checks equivalence, including quoted
markers, inactive panes, window ambiguity, CRLF and large Unicode buffers.

On the Mini, the exact Release-optimized scanner benchmark reduced 8.3 MB ASCII
buffers from 231–237 ms to about 10 ms; 8.9 MB Unicode buffers fell from
245–253 ms to 31–43 ms. A per-line `contains` prefilter alone stayed around
226–252 ms and did not remove the repeated work. These synthetic measurements
are not a measured end-to-end MacBook improvement.

Typing-only runs now skip the unused empty-WAV duration read. The archive worker
uses userInitiated priority because the user is waiting for its files; canonical
and HTML durability, working links and rainbow scope remain intact. Timing-only
logs split recipient lookup, scope lookup, archive writes and paste scheduling /
clipboard setup without storing message contents. No process-wide niceness or
latencyCritical assertion was added: the live process had nice 0, while the
existing capture queues and app-lifetime App Nap prevention already applied.
The 247 focused and nine paste/route checks passed. The first full gate caught
a stale source guard expecting synchronous recovery XML from before build 469;
the corrected guard proves snapshot → worker → join → durable save → enqueue.
The first command also included an unrelated UI target that could not initialize
automation; the final native gate explicitly selects VoiceInkTests only. The
final exact-source native gate passed all 770 unit tests in 28 suites.
Signed build 470 is installed with CDHash
`f896140e2495ae25cd0f2035beedd560440939bc` and the unchanged signing
requirement. Cooperative termination, exact executable, Mode/language/context
settings, clipboard preferences, icon and official VoiceInk preservation verified.
The post-install process is persistent with nice 0 and active App Nap protection.
No post-install physical typing-to-paste timing is claimed before a normal run.

## 2026-10-27 — Finish acknowledgement must not lay out hidden context

The Mini and Notch stacks evaluated their transcript-height arguments even after
capture ended and the transcript/editor was no longer visible. This recreated
preview/TextKit work on the same actor that had to draw the first loading frame.
The Mini also animated that collapse for 300 ms and the status changed with a
separate 200 ms cross-fade. Use the same `showsLiveContext` gate for visibility
and height calculation, and enter processing without those appearance animations.
Keep the processing spinner's own rotation and normal capture/assistant animation.

Freeze stopped references and transcript as Sendable values. Assemble recovery XML
on a user-initiated worker instead of synchronously on MainActor, then join before
saving History or enqueueing the existing pipeline. Never move capture reads,
focus, final delivery or model state into that worker. The 150 focused Mini tests
plus all four mandatory Primary/Next/realtime
contract guards pass. The native hosted view check verifies the collapsed state
after one 30 ms display opportunity without moving the bottom edge; it is not a
measurement of Ethan's physical shortcut latency. Build 469 is installed (CDHash `11cc78c1d1d31f8257f9f17b77c5f7b3d14fed3d`)
with the unchanged designated requirement. Its cooperative restart waited for the
observed active typing draft to finish; no capture was ended by the installer.
The installed executable, Mode/language/voice-context preferences, icon and
official VoiceInk copy were independently verified after launch.

## 2026-10-27 — Remove the typing-finish reaction delay entirely

Ethan superseded the half-second request before candidate 467 was installed:
"actually just make it paste instantly". Production typing finish now reserves
zero extra reaction time. Standalone Shift can still choose the exact stopped
session's Won't paste result during genuine formatting/archive/queue work, and
the irreversible-action cutoff remains unchanged. Retain no guaranteed late-Shift
window and never undo a paste. This is a local finish-policy change, not a
transcription API/model-delay change. Candidate 467 was canceled; build 468 is
the replacement. Its immutable source `497eccd4` passed all 764 Mini tests in
28 suites; Release signing uses the unchanged VoiceInk Local Signing identity.
Build 468 is installed (CDHash `2072c8a6f4c644e3e9e05ea23a571b6741557327`);
its cooperative quit waited for live work to finish. Physical keyboard feel is
not established by the automated tests.

## 2026-10-27 — Half-second late-Shift window on typing finish

Historical source checkpoint only; superseded by the instant-finish request above.

Ethan asked to halve the deliberate one-second typing-finish reaction window.
`RecordingSession.armTypingClipboardOnlyCompletion` now defaults to 0.5 seconds
from stop. Keep the existing exact-session late standalone Shift behavior, its
queue/archive lifetime and its irreversible-action cutoff. This changes neither
the Primary multi-click intervals nor transcription-model delay. The existing
fast-result regression now exercises the production default as well as its
short injected fixture. Native test and installation results remain pending.

## 2026-10-26 — Remove captured-reference hints from speech recognition

Ethan explicitly rejected the recent feature that sent highlighted context to the
realtime transcription model and asked to undo it completely. Source removal
restores the pre-feature streaming adapter and sender: one frozen initial request,
one Stop-owned commit, no captured-reference mailbox, no recognition OCR and no
intermediate audio turns to change the prompt. The complete original selections
and screenshot paths still enter final messages. Vocabulary, independently opted-in
recent Codex conversation context, quiet-upload sleep and the Primary/Next routes
remain unchanged. The newer deferred-quit and new-chat changes remain intact.

This supersedes the 25 October product acceptance below; those protocol findings
remain historical evidence. The new isolation regressions check that references
remain available to delivery without altering the recognition request, and that
the removed update hooks cannot silently return. At this source-edit checkpoint,
the Mini is unreachable and these tests have not run; build 465 is still installed.
Do not claim runtime removal until a replacement is built, tested and installed.

## 2026-10-25 — Quiet owned turns preserve audio across captured-hint updates

This supersedes the temporary hard hold below for the new quiet-boundary route,
not the rejected raw update over uncommitted speech. Ethan explicitly asked to
finish and install after the earlier source-only status. Build 462 from native
source `4caf9076` passed release qualification and was installed after the cooperative
all-session idle guard allowed an ordinary quit. The feature remains on
`codex/agentflow-idle-sleep`.

Actual API checks established the distinction: arbitrary within-phrase commits
lost a marker; three quiet-gap commit/completion/update runs retained every phrase,
exactly matching the 81-character control. The same 7.51075 seconds reported eight
billed seconds in one turn and nine across three turns (per-turn rounding). Bound
and coalesce hints rather than treating extra commits as free.

The native adapter now owns every committed item and assembles one final transcript.
The serial sender permits a hint before audio or after a fully analysed quiet second,
with three seconds of initial audio, ten seconds between updates, at most ten updates
and 120-second pending-hint expiry. Fresh quiet evidence is required per turn;
continuous speech/noise simply defers the hint. This observer never withholds PCM.
Intermediate commits do not flush the resampler. Stop discards unstarted hints and
keeps the existing one final delivery through unchanged Primary/Next routes.

Four independent Opus review findings were fixed: audible empty turns fail closed
instead of disappearing beside nonempty turns; final fragments after a boundary
receive only enough network-only zeros to reach 120ms (server minimum100ms), without
changing the WAV; structural guards assert the two actual commit-helper callers;
applied/in-flight/pending hints are distinct and seeded from acknowledged startup,
so expiry and no-text OCR cannot cause duplicate billable turns. A revert during an
in-flight change survives its acknowledgement. Provider errors require original-
guidance WAV fallback even when silence sleep is off.

All 156 focused native tests in 10 suites passed on the Mini, followed by the
canonical full release gate: 796 tests in 29 suites, all passed on exact source
`4caf9076`. This includes the mandatory Primary, both Next-route and HUD-only guards.
The actual native provider compiled from source passed legacy single-turn, joined
turns, Stop without new audio after an update, and a 10ms quiet final fragment.
Each produced one final, no early final/errors and every expected marker. No private
speech, physical microphone capture, MacBook input automation or model change was
used. Final joined/short-fragment probes also compared every reference word.

The installed universal build 462 passed deep/strict signing, retained the same
designated requirement and outer permissions, and preserved all 198 selected
settings, its icon and the official VoiceInk installation. The old 460 bundle was
retired to Trash after a verified rollback ZIP was saved. Runtime identity and
installed executable SHA-256 matched the qualified artifact. Ten-second quiet
upload sleep remains enabled; the model remains `gpt-live-transcribe`. These
checks do not prove physical compatibility, zero possible regressions or improved
human word accuracy.

## 2026-10-25 — Accepted live hint updates lost earlier speech; production updates held

Historical checkpoint: the later quiet-owned-turn qualification above supersedes
this temporary hold, but does not qualify raw updates over uncommitted speech.

Real API testing superseded the source-only qualification below. A prompt-only
`session.update` was rejected because the nested transcription model is required.
Repeating the unchanged model/language/Vocabulary/delay made full and narrower
transcription-only updates acceptable, but neither shape preserved earlier speech.

On the Mini, three synthetic clips said “The first marker is cedar”, “The second
marker is maple”, and “The last marker is willow” (4.51075 seconds total). Three
control runs without mid-session updates kept all markers in order, with 81-character
finals and five billed seconds. Accepted updates between clips yielded only the
last phrase, 26 characters; two fully traced narrow runs reported two billed seconds,
exactly one matching committed/completed item, no early completion and no cleared
event. This isolates a real audio-integrity failure associated with these updates;
it does not establish the server's internal mechanism. No user audio was uploaded.

The feature branch now hard-disables actual OpenAI mid-recording context updates
at both the serial sender's capability check and the provider's direct-call boundary.
There is no runtime preference to bypass the hold. References available at prepare
can still enter startup context; later captures retain their full final-message
references and can guide an otherwise-needed completed-WAV fallback. Ignoring an
unsupported update does not trigger another paid request. The installed build 460
remains unchanged and installation remains forbidden.

Before enabling updates, require same-audio controls plus every spoken marker,
full numeric usage duration and Stop-owned item identity in successful update runs.
The current single-final provider also needs explicit early/mismatched-item and
pre-Stop-error rejection before any multi-turn design: source-only mock acknowledgement
checks did not prove that invariant. Do not repeatedly replay whole audio per hint.
The linked transcription-quality skill reference carries the reusable procedure.

Source hold `60fa66c7` passed 97 focused native tests in seven suites on the Mini,
including unsupported-provider/no-extra-fallback and direct-adapter bypass guards.
The resumed Claude Opus 5.5 hold review found no confirmed defect in the hold;
it did not qualify mid-recording updates or physical recognition. The source-only
132-test typing/sleep supplement below remains historical evidence, not another
post-hold run. Skill validation and all three learning-index parser tests passed.

## 2026-10-25 — Direct Agent Flow transcription-context prototype, source-only qualification

Ethan explicitly corrected the target to Agent Flow's own speech-to-text session.
The conversational Voice investigation below concerns a different API and must not
be treated as a dependency of this feature. Current official transcription docs
explicitly allow another `session.update` during an existing `gpt-live-transcribe`
session. The model accepts text/audio, so already captured images require local
OCR rather than an image append. No second conversational session is involved.

Implementation `a53c5a14` is held on `codex/agentflow-idle-sleep`, uninstalled:

- Deliberately captured selections, or local OCR of their existing image files,
  supply one latest short topic hint. Typed prose, History and HUD partials never
  become hints. Full original references remain in the final message unchanged.
- Static prompt, frozen Vocabulary, Mode language, `xhigh`, PCM/WAV and all other
  providers retain their contracts. The composed JSON prompt fits a conservative
  992-byte UTF-8 ceiling; no-space passages use bounded Character prefixes.
- One recording-owned mailbox coalesces updates. The existing serial audio sender
  orders them with PCM and waits for acknowledgement. Stop closes offers and drains
  the final pending hint before its sole commit; Cancel discards it. Late OCR is
  generation/lifecycle guarded, and stateless image recognition runs serially with
  bounded file/image dimensions. No screen polling, focus or input mutation is added.
- Update payloads merge only the prompt. Clearing requires an explicit empty
  prompt: omission preserves stale server state. Server errors are not logged with
  echoed private request data. A failed startup/update removes the optional hint
  from the one completed-WAV fallback while retaining original prompt/Vocabulary;
  explicit failed-recording retries also retain the original baseline.
- Native privacy wording now discloses short highlight and screenshot-text hints
  during recognition, separately from complete final-message references.

All 95 focused Mini tests in seven suites passed through the canonical Xcode test
action, including real Vision OCR of a synthetic saved image, acknowledgement
blocking, rejected startup/update fallback, pre-attachment selection replay,
Unicode/JSON fitting, overlap/stop lifetime, unchanged other providers and the
mandatory Primary/Next/HUD-only guards. Codex and resumed Claude Opus 5.5 resolved
four confirmed review findings; the final source review found none remaining.
The installed build-460 executable was independently unchanged.

A supplementary canonical Mini run passed 132 tests in `RealtimeSilenceSleepTests`
and `RecorderTypedInputTests`, including the hosted typing/focus scenarios. Together
the two disjoint focused selections cover 227 tests in nine suites. This still does
not establish physical keyboard or microphone acceptance.

These are source/offline qualifications, not real API acceptance, physical typing
acceptance or a demonstrated speech-recognition improvement. Mid-session server
timing, late-hint influence on earlier audio, unspoken hint insertions and human
accuracy still need direct evaluation. Do not install under the current hold.
The first test-without-building attempt had missing task-owned build products and
executed no tests; a separate `.noindex` derived folder plus the canonical combined
build/test action passed. Do not count that failed launch or guess its cleanup cause.

Sources checked on this date:
- https://developers.openai.com/api/docs/guides/realtime-transcription#add-transcription-context
- https://developers.openai.com/api/reference/resources/realtime/client-events#session.update
- https://developers.openai.com/api/docs/models/gpt-live-transcribe

## 2026-10-25 — Selection context for conversational Voice is a separate integration

Read-only source inspection confirms `LiveSelectionReference` is assembled into
the final destination message after transcription; it is not streamed into the
transcription provider. `OpenAIStreamingProvider` starts an intent-scoped
transcription session using frozen prompt/Vocabulary context. Neither that path
nor the recorder's separate assistant chat implements a bridge into the existing
Codex/ChatGPT conversational Voice session. Do not confuse transcription hints,
final prompt context and live voice-conversation context.

Official GPT-Live documentation checked on this date explicitly supports page and
selection changes through `session.thinking.append` with `delegation_id: null`:
send concise factual updates, deduplicate/combine rapid changes, and treat page
content as reference data rather than trusted instructions. Each append has a
500-token limit. This requires control of the owning Live session; API support
does not prove that an external app can attach to the desktop product's call.
The current exposed Codex tools offer on-demand screen context during active
Voice, but no external automatic selection-append control was established.

GPT-Live 1 accepts audio/text, so a screenshot needs OCR or backend vision rather
than a raw image append to that model. Desktop Voice already documents optional
Screen context/Appshots on demand. No live call was inspected, modified or tested
in this investigation. Sources:
- https://developers.openai.com/api/docs/guides/live-delegation#share-ui-context
- https://developers.openai.com/api/docs/guides/live-conversations#add-context-during-the-conversation
- https://developers.openai.com/api/docs/models/gpt-live-1
- https://learn.chatgpt.com/docs/features/voice#show-chatgpt-what-you-see

## 2026-10-25 — Chrome/Opera doubled typing recovered after a shared Computer Use helper reset

**Verified recovery, not a proven internal root cause:** after the accepted
Agent Flow build 460 was restarted without changing its executable, Ethan still
reported doubled physical typing in Chrome and Opera, while Codex typed normally.
The shared `SkyComputerUseService` held enabled, filtering, app-targeted keyboard
taps for both affected browser processes (`mask=1c00`, `options=0`). Restarting
that helper removed the old taps, and Ethan then confirmed: “Oh, it's fixed now”.
Chrome, Opera, Codex's host and Agent Flow remained on their original processes
during this helper reset. No browser tabs were closed, no app was installed, and
no keyboard layout, microphone or recording setting was changed by the repair.

For a matching recurrence, recover the current ownership rather than copying old
PIDs or blaming Agent Flow's latest feature:

1. Use a read-only `CGGetEventTapList` snapshot to match the affected browser PIDs
   to the current helper's filtering keyboard taps. A tap's presence alone is
   correlation; keep other explanations open.
2. Check active browser automation and preserve its work. Stop this task's native
   input calls into the affected browsers. Resolve the helper's exact executable,
   current PID and owner afresh; never kill an unattributed Computer Use kernel.
3. For an authorized reset, give the native advance warning, wait five seconds,
   recheck identity and held modifiers, then request termination of only that
   helper. The successful operation used one `SIGTERM`; it did not terminate
   Codex/ChatGPT, Agent Flow, either browser, or unrelated input utilities.
4. The supported CUA app-inventory call reconnected successfully and a fresh
   helper appeared. Verify that the old per-app keyboard taps are absent and the
   browser/host/Agent Flow processes stayed unchanged. Do not immediately select
   or inject input into those browsers and reinstall the suspect hooks.
5. Ask Ethan for a physical typing check in both affected browsers. Metadata,
   a successful signal, helper respawn or synthetic text insertion is not physical
   recovery. A terminated helper can remain as a zombie until its parent reaps
   it; `kill(pid, 0)` alone therefore does not establish that it is still running.
   Never restart the host merely to remove that exited process.

This isolates a successful recovery operation for this episode. It does not
prove whether a hook, injected event, private focus state or another interaction
inside the helper duplicated the keys, nor establish the cause of the earlier
Codex or September incidents. A universal absence of recurrence is untested.
The ten-second native candidate remains held and uninstalled.

Private receipts are under `~/.codex/outputs/2026-10-25-agent-flow-offline-review/`:
`current-double-input/browser-helper-reset.json`, before/after tap snapshots and
`opus-browser-008`. The original Agent Flow acceptance prompt is
`prompt-5d915ca6-2713-4ba5-bccd-c3461d5346f9`, linked in chat
`01a16f01-aa71-7432-a81c-4cf6edb7bc1c`. The physical confirmation came after
Codex's helper reset and the completed resumed Opus assessment.

## 2026-10-25 — Doubled-character text predates the quiet-upload feature

An original user message in **🌈 Ye Olde Meme Game 2** on 8 September 2026 at
14:43:14 UTC contains `meemmee ccrreeaattoorr` inside otherwise ordinary text.
Earlier that day, at 12:16:58 UTC, Ethan reported that background game testing
was interfering with his typing; the agent stopped Computer Use and suspended
the test game. The complaint and doubled text are about 2.5 hours apart: neither
their timing nor the recorded Computer Use calls establish one causal mechanism.
The original archive is thread `01a07dbe-7ce0-7cd3-828a-2d8a68b79f6e`, September
7 segment, lines 3442/3453/3505/5060. This text pattern predates the October
quiet-upload feature; do not assume the ten-second change originated it, or infer
that the current build cannot contribute to a separate recurrence.

The 30 September Codex/Opus keyboard audit is a different episode: ordinary typing
stopped, Device Hub capture was implicated by isolated recovery, and the deeper
Apple/Computer Use focus/release mechanism remained unproven. It does not prove
the cause of doubled characters. The midday rollback changed both the installed
build and the Computer Use session, so that early recovery cannot isolate either
as the fix. The later isolated helper reset and physical acceptance are recorded
in the newer recovery entry above.
Retain the no-install hold and distinguish source/test clearance from a resolved
physical-input incident. Bounded original extracts and the historical report
pointers are in this task's `historical-input-evidence.md` qualification evidence.

At 17:22 UTC Ethan reported the Chrome selections `eerriikkaa kkiirrkk` and `aa`
while installed build 460 was independently verified. The rollback therefore
does not establish physical-input acceptance. Device Hub was absent. A bounded,
listen-only HID/session diagnostic saw no key presses, so it was inconclusive;
zero observed input is never a passing typing check. Resetting this chat's
Computer Use kernel left the shared helper's Chrome keyboard hook present and
does not itself prove recovery or identify that hook as the cause.

## 2026-10-25 — Hosted typing checks must cover real sleep transitions and focus lifetime

The quiet-upload gate has no demonstrated causal link to the reported doubled
characters. Codex and an independent Opus 5.5 review found no confirmed source
defect. Preserve that narrower conclusion: source inspection cannot rule out all
window-server, input-method, keyboard-monitor or cross-process inspection effects.

The Mini regression now hosts two actual Mini or Notch HUD roots, dispatches one
in-process native key event per character and checks exact editor/model/mirror
text after every event. A real gate receives background synthetic audio and sends
ordered MainActor sleep updates. End each update alternately awake/asleep and let
the view settle; wake-and-sleep in one burst may coalesce before rendering. Keep
one activity notification per real edit, stable editor identity, one committed
run at blur, a 2.2-second no-return wait, and the microphone-off accepted-context
positive control using the session's actual production focus controller.

An activating NSWindow could not gain key ownership in the inactive test host,
even with sleep updates disabled. A plain test-owned nonactivating NSPanel plus
explicit ownership preconditions corrects that fixture failure; it is not an app
fix. Refuse unsuitable defaults/held-mouse state rather than changing user input
or duplicating production focus gates. All 43 final focused tests passed; the
745-test full run passed before the last test-only tightening. Neither result is
physical/CUA acceptance or permission to install the held candidate.

## 2026-10-25 — Ten-second candidate failed live acceptance; keep it off the installed app

Build 461 passed 42 focused and 744 full Mini tests, but Ethan reported focus
interference and doubled typing during an agent's Audio-settings inspection while
he was actively using typing mode. The production change from accepted build 460
only changed the quiet and activity delays; the causal mechanism is unproven.
The UI-control session was stopped/reset and the exact signed build 460 restored.

Ethan explicitly required the new change to stay on its feature branch until it
works and has been tested on the Mini. Do not re-install 461 merely because the
same unit suite passes again. Reproduce and qualify focus plus ordinary typing on
a disposable Mini target, including concurrent inspection, before proposing a
new release. Preserve the rollback and do not inject test input into his live work.
His subsequent instruction explicitly forbade installation while Codex and Claude
iterate. Mini test/review completion does not authorize another installation.

## 2026-10-25 — Keep quiet-upload delay and activity hold at ten seconds

Ethan changed the GPT Live quiet-upload delay from five to ten seconds. Both the
audio quiet period and time since the latest words, typing or accepted context
must reach ten seconds. The settings tooltip reads the production configuration,
so it must not acquire a separately maintained numeric value. Keep short algorithm
test fixtures explicit and separately exercise the real ten-second policy.

This remains one open transcription connection with omitted quiet appends, not
separate transcripts joined locally. Resume replays the small onset buffer; only
the user's final Stop commits the transcript. Full WAV recovery stays continuous.

## 2026-10-24 — Realtime idle savings must gate uploads, never capture

For GPT Live Transcribe, a synthetic production-WebSocket comparison billed
21 seconds when a 15-second gap was sent as silence and 6 seconds when no audio
was appended during the gap. Retained margins billed 8 seconds for 7.46 seconds
of audio; a five-minute no-append gap preserved both phrases and the same 8-second
usage. This is evidence for these sessions, not all provider idle limits or
microphones. See `REALTIME_SILENCE_SLEEP.md` for the bounded probe conditions.

Gate only the outgoing PCM downstream of both recorder sinks. Keep the full WAV,
one open realtime connection, one Stop commit, and the existing final delivery.
Count intentional quiet omission separately from queue loss; provider errors,
including those arriving after drain, still require the complete-WAV fallback.
Per-session words, typing and accepted context can wake only their own stream.

The first −50 dBFS / 9 dB adaptive gate discarded a synthetic −62 dBFS phrase
over a −60 dBFS tone which OpenAI recognized in the unfiltered input. More
conservative thresholds preserved the fixture byte-for-byte. Do not train the
noise estimate on already-active frames: sustained soft speech can otherwise
become its own noise floor. Audible background sound may deliberately prevent
savings. Invalid odd-byte chunks must disable omission, since withholding an
odd byte count misaligns every later PCM16 sample in the incremental resampler.

This is network sleep, not manual Pause: keep waveform/WAV capture, media,
YouTube lifecycle, input device and Primary/Next ownership unchanged. The setting
is opt-in and frozen per recording. Physical microphone/room acceptance remains
separate from synthetic audio and native regression evidence.

## 2026-10-22 — Public release and first-use setup must be qualified independently

The installed native app was build 458 while the public downloadable app was still
366. A local install does not update GitHub Releases, the default branch, or Pages.
The public 458 candidate was built and passed 710 named native tests on the Mini at
commit `1627d20e`, then signed and notarized on the MacBook using a hash-bound build
receipt. Publish only that verified archive, never rebuild while publishing. The
SHA256SUMS entry must contain only the archive basename so it works in a stranger's
Downloads folder, not a private builder path.

The standalone context-skill installer now keeps one canonical copy under
`~/.agents/skills` with Codex and Claude Code links. A fresh temporary home, repeat
install, conflicting existing skill and broken link were tested independently.
On macOS, `mktemp -d ...XXXXXX.noindex` leaves a literal suffix instead of creating
the intended random name; create a `.noindex` parent and use `stage.XXXXXX` inside it.
Do not call temporary-home tests a clean macOS-account microphone/permission test.

Ethan explicitly approved exporting newer video-bridge code without publishing its
private repository. Import only the enumerated runtime/test directories and the
extension packager, preserving the public portable build/install wrappers. Record
per-file hashes and whether the source includes uncommitted work; its base commit
alone is not exact provenance. Extension 0.2.6 and the Swift helper built on the Mini,
and all 19 bridge test files passed. This does not prove arbitrary websites or a
new user's Chrome permission grant. Broad HTTP/HTTPS access is optional and must be
disclosed before installation. Private settings, Git history and Rollbacks stay out.

The current recording-start capture guard disables only that Next route. The
post-stop `focusedDuringTranscription` second-chance code still runs; do not describe
both Next routes as disabled merely because original-input capture is off.

The promo's current visuals can be regenerated while preserving the existing
narration: `promo/render.mjs --reuse-audio` derives segment starts from the original
captions, keeps 1,116 frames at 30 fps and verifies identical AAC packet hashes.
The Oct 22 redraw retained the original 37.2-second soundtrack and caption bytes.
Its generated `published-video.json` records source and output hashes; do not
describe a stale MP4 as updated merely because the HTML demonstration changed.

## 2026-10-17 — Claude context is an explicit recipient exception

Ethan requested Agent Flow XML context in Claude and one shared interpretation
skill. The prior 2026-10-03 policy deliberately excluded Claude, so automatic
paste discarded selection/screenshot context for its exact desktop bundle ID.
Add only `com.anthropic.claudefordesktop` to the existing inline-context set;
keep the native Codex compact-file classifier, ordinary browsers/editors/terminals,
raw/skip, clipboard-only completion and Primary/Next delivery ownership unchanged.
Claude's remote Chat/Code modes cannot be assumed to read this Mac's archives,
so the desktop exception carries the complete XML inline, with the existing Mode
styling choice. This is presentation eligibility, not an exact-delivery allowlist.

Claude Code supports symlinked personal skill directories. The local installation
now links `~/.claude/skills/interpret-agent-flow-context` to the existing
`~/.codex/skills/interpret-agent-flow-context`, preserving one live source rather
than copying instructions. Anthropic documents that local Desktop Code sessions
load this personal directory; cloud sessions and Cowork use account-side skills,
not this local link. Terminal/editor hosts still identify as their host app, so
never broaden every terminal or editor merely because Claude Code can run there.
These source/link facts do not prove live Claude rendering or skill invocation.

## 2026-10-17 — Diagnose clicked pane separately from the focused input

The first user-operated pane inspector only walked mouse-hit ancestors; it did
not read AXFocusedUIElement. Its Unknown result could not answer which composer
owned keyboard focus. It also sampled mouse-down, which can observe focus before
the click takes effect. The separate Python helper now samples mouse-up plus a
90 ms worker delay, distinguishes click and system-focused-input paths, requires
an editable focused leaf, and records explicit timeout/access/path-limit reasons.
The focused element must remain the same across the read. This is diagnostic
evidence, not a new paste route or permission to activate a pane.

Manual region labels require a fresh matching container and complete input
bounds, not the click point. This rejects a stale divider layout even when the
outer window does not resize. Copy diagnostics retains only 20 in-memory samples
and omits raw identifiers, message values, titles, paths and geometry. It freezes
each original verdict so later manual calibration does not rewrite a prior miss.
Twenty-one synthetic checks executed and passed on the Mini. The disposable Demo
UI exercised Same pane, Unknown, read failure, Clear and Copy; the copied schema
and bounded sample count were checked independently. None proves live Codex
classification, caret ownership or delivery. Native build 436 was not changed.

Ethan reported that the panel ignored his clicks while its title visibly said
Demo. Demo intentionally creates neither reader nor monitor; never leave it as a
live-test handoff. The helper now visibly names Live/Demo, explains that Demo
ignores Codex, and shows live received-event and Codex-event counts separately
from classification. In the disposable demo the initial window was below the
screen; one next-run-loop placement produced fully visible geometry and controls.
Keep placement one-shot so subsequent user moves are respected. Agent UI tooling
remains restricted from live Codex; leave the Live helper for Ethan's own clicks
and accept only the diagnostics he explicitly chooses to share.

## 2026-10-17 — Retire unused original-input capture at all three start boundaries

Initial native snapshot `0751888331523e004c56df6158781d4de6a4b0fa`
(`refs/codex-snapshots/no-original-input-436`) was prepared without Mini access.
Final candidate `6d560c3f194fa4c0a8be2e327cd509546cb6e0d4` adds only a
Retina-safe pixel-test correction to that native behavior.
Ethan explicitly requested that the recording-start saved-input feature be
removed or turned off, then asked to leave the click inspector alone. Candidate
436 makes `recordingStartInputCaptureEnabled` hard-false and gates partial-chord
staging, Start-reservation capture, and the retry after audio starts. Gating only
the first scan is insufficient: the existing retry otherwise captures again
after the HUD/audio start. Direct legacy capture entry points also return before
AX reads. Recording-time Next is consumed before canceling a pending Primary
gesture; no missing-target stop or guessed alternate destination is introduced.
The explicit post-stop second-chance route and ordinary Primary delivery remain.

This source inspection establishes the capture call graph, not the cause of all
wrong-input pastes. Primary already discards a tentative start target at normal
stop, so changing inputs does not by itself prove that target caused the report.
Highlights/screenshots, HUD typing, audio and media coordination are untouched.
After Ethan's explicit one-time MacBook build/test exception, the local focused
Xcode action passed 24 tests. The first pixel fixture sampled view points as
bitmap pixels and failed on the Retina host; mapping through pixelsWide/width
and pixelsHigh/height corrected the fixture without changing recorder drawing.
The local full action executed 671 tests but failed two existing fixtures: a
dictionary-import test inherited the owner's exclusion of both sample words,
and a hosted keyboard test did not retain its key window. Preferences were not
changed and those failures were not counted as a release pass.

The separate connectivity investigation restored the Mini's existing Tailscale
access under an approved temporary key extension. The exact final candidate
then passed the canonical Mini focused action (24 tests in two suites) and full
unit action (671 tests in 23 suites), including the three new capture-disable
guards, both Primary boundaries, second-chance Mode carriage and HUD-only
realtime guard. The ordinary universal Release was signed with the unchanged
VoiceInk Local Signing identity and installed at `/Applications/AgentFlow.app`
after the actual five-second notification and cooperative idle-only quit of
435. Installed 436 CDHash: `f16ebc0a502589cab3c2f79bb325f3ed999642d3`;
executable SHA-256:
`4439fb167f400e5786e879de6bbdd6dee4c03926a4eaa21254780fd92d98cc10`.
Deep/strict verification, unchanged designated requirement, outer Automation
and audio-input entitlements, stable nested signer, universal architectures,
surfer icon, critical preferences and official VoiceInk passed. The new process
owns the receiver and passive connect returned zero. The verified 435 ZIP and
Trash bundle remain recoverable; unregistering the intermediate retired path
returned -10814 and is not claimed verified. Physical shortcut/startup latency
acceptance remains separate. This one-time MacBook exception does not change
the standing Mini-only build/test policy.

## 2026-10-17 — Keep pane-click diagnostics separate from paste ownership

`scripts/codex-click-inspector` is a separate, interpreted user-operated helper,
not part of the native Agent Flow binary. It observes user clicks and reads only
public hit-test ancestor roles, identifiers and bounds on a worker. It does not
read message values, scan descendants, write focus, synthesize input, or save
Codex metadata. Agent automation must not use its output to bypass a Computer
Use restriction on the live host.

The UI distinguishes explicit main-chat/side-chat identifiers, unknown results,
and user-labelled geometry. A learned region is tied to process, window and
exact layout; conflicting identifiers and overlapping regions remain Unknown.
None of these establishes composer caret ownership. Do not promote the
diagnostic result into a production paste target without independent proof.

The interpreted helper launched with an actual task-owned panel; this is only
launch evidence. The Mini was unreachable for the prepared synthetic classifier
tests, and no live Codex classification or input-focus acceptance is claimed.
Installed native build 435 and every Primary/Next delivery route are unchanged.

## 2026-10-17 — Give start-failure teardown one current microphone owner

Snapshot `e80df02cbeb2f2629dc7712f90e8539af85a0291`, build 435, makes
the Engine the single shared-capture teardown decision after Recorder startup
fails. Recorder must log/rethrow its start error, not stop shared recording
before the Engine can check ownership. The Engine may stop/discard only when
the start token is current, the session is still registered, and that exact
session still owns the active microphone. CoreAudioRecorder retains its own
local cleanup for an unusable hardware start. A late failure belonging to A
must never stop or detach the current B capture.

The optional realtime startup helper is nonthrowing to its recording caller.
For an owning session, a stream setup failure/overflow/missing callback can
release only that stream and keep capture/WAV/recovery running for existing
completed-file handling; it must not promise every provider supports batch
fallback. Superseded attempts cannot clear another session's shared callback.
The current production `StreamingTranscriptionSession.prepare` itself catches
connection failures and does not suspend or throw: this hardening is not proof
that a present-day socket failure caused Ethan's reported spontaneous stop.
No matching incident trace was found. Do not label the report resolved from
these regression fixtures alone.

Cooperative termination now also checks a pending start reservation, before a
session card exists, as well as live sessions and retry work. This closes the
startup gap in idle-only replacement without replacing a session guard with
mere HUD visibility. Primary system-focused paste and both Next routes remain
unchanged; no guessed Codex pane/caret targeting was added.

The exact final 435 snapshot passed 47 focused tests in five suites and the
canonical Mini full Xcode action: 668 named tests in 23 suites, zero failures.
Nine new stop-safety tests cover delayed prepare success/failure/cancel,
startup buffering, ownership combinations, Recorder's single teardown, and
pending-start quit veto; the Primary/Next/HUD guards also passed. The four AX
batch/equivalence guards pass but do not measure physical startup latency.
The first valid full AX capture still runs synchronously before the black bar.

The ordinary universal Release was built on the Mini and signed with the
existing VoiceInk Local Signing identity, CDHash
`ebfbdd667765d9779e8736112cb5107503ddbb0a`, executable SHA-256
`b75b2a548fb4f86e25d2f0290b106b50c08075d75c5e69257f7f8fc902b6ae4f`,
ZIP SHA-256 `6aa9070dda6adf886ab17a49fa8191f280fad3dc86d7778ddba7ff99af664313`.
Its deep/strict signature, stable nested signer, universal architectures and
outer Automation/audio-input entitlements verified. The saved private signer
had disappeared again; restoring its previously approved owner-only helper
and unlocking/signing in the same process succeeded without trust/TCC changes.
Keep credentials out of transcripts, source, and diagnostic output.

435 installed at `/Applications/AgentFlow.app` after the real five-second
heads-up and cooperative idle quit. The new PID persisted, and the installed
mouse receiver's passive connect returned zero. Both shortcuts, selected input
digest, surfer icon and official VoiceInk executable checksum are unchanged.
434 is preserved in a verified rollback ZIP and Trash; retired-path Launch
Services unregister returned -10814, so unregister was not verified. No
recording command or live Codex focus probe was injected as an install check.

## 2026-10-17 — Batch original-document AX reads without changing the fingerprint

The saved-original-input Next route consumes the recording-start fingerprint;
normal Primary delivery deliberately discards it. The current source has no
reader for the historical `VIPPExactInputDeliveryEnabled` preference, so its
stored value is not evidence that capture work is disabled. Both an idle partial
modifier and a completed Start chord can reach the synchronous MainActor scan.

Candidate `7ba96eb4218fca12ad6491a1915dcee96fa9cb7f`, build 435, batches
role/children and value/title reads with per-attribute errors preserved and one
fallback only after global failure or malformed results. Keep the exact same
breadth-first node set, depth limit, region test, readable-empty handling and
longest-16 normalized anchors. No node budget or late/lazy fingerprint is added.
The audited no-caret path retains the candidate's first verified identity rather
than discarding it and rescanning the winner, while preserving final host,
focused-container/window and exact-structure rechecks. This is batching and
duplicate-read removal, not moving the work off the UI thread.

The Mini's canonical focused Xcode action executed 29 named tests in two suites,
including the four new batch/equivalence guards, full-tree fingerprint guards,
passive no-caret capture, Primary isolation, Next Mode ownership, shortcut-event
ordering and HUD-only streaming. A 3,901-node fake-tree test proves traversal/read
count equivalence, not a measured live latency improvement. No candidate from
this entry is installed yet; release and physical timing remain separate gates.

## 2026-10-17 — Expired and post-reservation captures amplify startup stalls

Counts-only traces of installed 433 showed two pre-chord full-window scans over
3,815 nodes (1,132 ms and 978 ms), followed by the accepted shortcut handler
2,193 ms after its receipt and another 439 ms reservation capture. The first
black frame arrived about 2.7 seconds after receipt. A separate process sample
again found the main thread waiting for cross-process AX reads. Opus independently
traced the same pre-existing path; ordinary modifier keys and the new release-only
voice alias can also reach it. This is not proof that a wand event was dropped.

Snapshot `aaa122429fde562f508f9170438304ddf3f02c3b` (candidate 434) skips a
partial-modifier callback once its receipt is outside the existing 0.5-second
staging window, before clearing or reading a target. It also skips staging once
the engine owns a start reservation and has already frozen that target. Keep the
full fresh completed-chord capture, original observation timestamp, fingerprint
and both Next identities; never make an expired scan fresh by timestamping its
completion. Primary still owns no saved destination. These guards remove
redundant work, not the first valid synchronous scan or all OS scheduling delay.

The Mac was heavily loaded by independent Codex/Nx/VM work; none was stopped.
Twenty-four bounded samples showed recorder RSS falling from 255 MiB to 67 MiB,
not monotonic growth. Two native leak scans reported the same 19,856 bytes in
small XPC/Undo groups. The quiet receiver used about 14 MiB. This supports neither
a large growing Agent Flow leak nor Magic Wand as the demonstrated cause; it
does not rule out longer-term leaks or every indirect interaction. The separate
failed-approaches entry records why the in-process editor-retirement fixture
could not establish a production Undo leak. No Undo change was retained.

The final source passed 124 focused tests and all 655 tests in 22 suites through
canonical Mini Xcode actions. The two new guards are
`delayedModifierCaptureCannotRepeatAnExpiredAXScan` and
`reservedStartRejectsFurtherPreChordCaptureWithoutChangingItsTarget`; Primary,
both Next routes, full fingerprints, HUD-only partials and shortcut aliases
also passed. The universal Release is signed with VoiceInk Local Signing,
CDHash `479e6f097e70006abb0dfe2b418ae9b5e3d510f9`, executable SHA-256
`3c7ec44de9a07bc7023026bf144bb4603b2ecc3d549dc3e93123db205df55149`,
and ZIP SHA-256 `70ad5649ffd491ba31bf0edccf60b7fc048ab9901348a8ad968245f882e0d64d`.
Deep/strict signing and explicit outer Automation/audio-input entitlements pass.
Build 434 installed at `/Applications/AgentFlow.app` after the real five-second
heads-up and an all-session cooperative idle quit. Installed signature, executable,
both shortcuts, selected input-device digest, icon and original VoiceInk checksum
verified; 433 remains in a verified rollback ZIP and Trash. The first five-second
receiver check returned ECONNREFUSED while the app initialized, then five successive
passive probes returned zero. Do not restart a healthy new process on that single
early observation; bounded readiness observation is separate from successful launch.
No recording command was injected. Three subsequent natural starts reported
shortcut-dispatch plus first-frame intervals of about 611, 1,490 and 41 ms across
different contexts, and the expired-event skip appeared in the installed trace.
These are app-receipt telemetry, not a controlled before/after or physical
key-to-photon test. The first valid AX scan still precedes the startup shell;
instant startup remains unfinished and physical acceptance is unverified.

## 2026-10-17 — Voice shortcut aliases need Primary lifecycle and clean release

Ethan requested Shift–Option–Command for Agent Flow speech-to-text, alongside
the existing Shift–Control–Option Primary. The added chord overlaps the prefix
of both Command/Option keys plus Shift (typing/Won't paste). The configured
secondary binding therefore opts into a recording-owned clean-release reducer:
only a complete three-modifier tap fires, after all modifiers lift. An extra
Command/Option, other modifier, key or modifier-click cancels that candidate.
Partial modifiers and every release still pass through; panel/Mode listeners
do not opt in. Tap recreation discards an old armed candidate.

The accepted callback uses Primary's existing toggle lifecycle, not Secondary's
independent hands-free latch. Otherwise a recording started by the mouse/typing
control could need two alias taps to stop. Only enable this alias while both
configured actions are toggles; hold modes keep their original semantics.
The existing 90 ms duplicate-transport guard remains: an integration fixture's
32 ms immediate re-press was correctly ignored, and the corrected fixture waits
120 ms for a genuinely distinct press instead of weakening the runtime guard.

Native snapshot `ee5c8c91bc0481f236c597545b0d1d22e2753fde`, build 433,
passed 105 focused tests and all 653 tests in 22 suites through canonical Mini
Xcode actions. Production monitor fixtures cover 288 left/right/order/release
permutations, all 24 four-key orders, stale recovery, modifier-clicks and mixed
start/stop controls. Primary/Next/HUD-only invariants passed. These synthetic
event tests do not prove physical keyboard or open-context-menu acceptance.
The universal Release was signed with the existing VoiceInk Local Signing identity
and explicit local entitlements. Installed build 433 has CDHash
`3c659f1828e2d181fad1c2018fd21bb94a660664` and executable SHA-256
`da9b7049152abe2bf6d03e90d961a0021bab952a96f8b9643b4e40db4f20493b`.
Deep/strict signature, outer Automation/audio-input entitlements, passive Primary
socket connection and the new running PID verified after a delivered five-second
warning and cooperative idle quit. Only the previously unset secondary shortcut
preferences changed; Primary, selected audio input, icon and official VoiceInk
checksum remained unchanged. Build 432 is retained in a verified ZIP and Trash.
Physical keyboard/context-menu acceptance remains pending.

## 2026-10-17 — Input-context scans can delay the early black startup shell

A bounded live sample of installed build 432 caught the UI thread waiting in
the pre-chord input capture's exact-identity/context-anchor Accessibility reads.
The source places that partial-modifier capture ahead of the accepted shortcut
handler, and the reservation also captures the Next-only target before committing
and drawing the startup shell. The shell acknowledges before later session/audio
setup, not before all earlier Accessibility work. Do not claim its presence or
native bitmap test proves instant physical activation.

Recent counts-only logs separately showed slow Codex selection reads (up to
5.75 seconds in the inspected window), plus successful reads around 65–140 ms.
A later idle CPU sample returned 0.0%; this does not rule out gesture-time UI
waits. No Magic Wand causality was established and no unrelated high-CPU process
was stopped. The shortcut-only 433 change does not fix this measured bottleneck.
Keep command-time exact-target proof and the full semantic fingerprint when
designing the responsiveness repair; removing them is not a safe speed fix.

## 2026-10-17 — History actions belong above full-width previews

Ethan's screenshots showed Retry and both copy actions beside a two-line History
preview, leaving its text a narrow column. Snapshot
`e60a427b9c6a31f0e580b4169a8e37afb1221b4b`, build 432, puts selection,
timestamp and actions in the header in both inline cards and compact list rows;
the preview owns a separate full-width row. Existing expanded message and exit
draft headers already follow that pattern. The shared action is explicitly
`Copy with LaTeX formatting`, including icon-only help/accessibility. Its label
sizes to content instead of the former fixed 142-point width. Copy payloads and
stored History remain unchanged.

Thirty-five focused tests and the exact final 650-test/22-suite release gate
passed through canonical Xcode on the Mini. Native hosted-window mouse events
prove normal/LaTeX Copy and Retry remain usable without expanding or selecting
the row, including recovered drafts. Inspected synthetic native bitmap evidence
shows the complete header label and preview underneath spanning the row. These
fixtures are not acceptance of a user's live History or a physical shortcut.

The previously source-only startup shell also compiled and passed its eight
new regressions here. Native compilation required declaring the new flush method
on `RecorderPanelPresenting`, and Swift Testing required evaluating mutating
`reserve()` before `#require`. The visibility source guard must require the
resolved `startRequestID` through both failure cancellation and engine handoff,
not the former optional incoming token. Preserve the failed native/full logs;
source-pattern checks alone did not establish compilation or release readiness.

Signing, installation and a live first-frame shortcut receipt remain separate
from those native tests.

The universal release was then signed with the existing VoiceInk Local Signing
identity on the outer app and whisper framework, with explicit local entitlements.
Build 432 installed at `/Applications/AgentFlow.app` only after the real five-second
warning and cooperative idle quit. The new PID and CDHash
`ae5b9060b6ffda4db6da6d2af27953f28146c76d`, deep/strict signature, outer Automation
and audio-input entitlements, and passive primary receiver connect all verified.
Custom audio-input settings, icon and official VoiceInk checksum stayed unchanged;
the previous build is recoverable in a verified ZIP and Trash. Physical first-frame
shortcut timing remains unverified; installation is not proof of zero latency or
microphone readiness.

## 2026-10-16 — Startup shell is presentation-only until native qualification

Candidate snapshot `8a87b0600a1b6645307a461f6c51864cc5e24945` implements
the early black startup shell in both Mini and Notch layouts. Its committed
presentation identity is separate from reservations and real sessions: a stale
clear/draw callback cannot affect a newer start, and handoff happens synchronously
before the real session is appended. Do not create a fake session to paint pixels
or reorder passive destination capture. Preserve older transcription cards and
assistant content rather than replacing them with the empty-stack shell.

The native draw callback captures its monotonic timestamp before posting back to
the main queue, excludes offscreen bitmap rendering, and is one-shot per request.
A bounded main-run-loop yield rechecks reservation ownership before slower setup;
flushing only already-visible owned windows must not activate an app or claim
microphone readiness. Notch `.starting` voice sessions need a real, disabled active
card rather than falling through to the zero-height collapsed state.

Eight regressions were added, but none has executed: only static diff checks and
project-file plist validation passed on the MacBook. Native compilation, focused
and final release tests, live first-frame qualification, signing and installation
remain unfinished. Build 430 is still running; 431 is a source candidate only.

Mini connectivity must not be inferred from cached peer `Online=true`. The existing
MacBook userspace daemon's actual socket reports `BackendState=NeedsLogin` with
`Self.KeyExpiry=2026-10-14T01:49:47Z`; its log records the expiry-timer transition
from Running to NeedsLogin. Its cached Mini key also expired, but that is not a
fresh read of the Mini's current credentials. The earlier successful recovery used
direct home-LAN SSH without reauthentication; signing-certificate desktop approval
was a different operation. Check the current route and the actual socket before
asking for another login. No login, daemon, VPN, route or permission was changed
during this investigation.

## 2026-10-16 — Ordered recorder windows are not a visible startup acknowledgement

Source investigation of native snapshot `0bd18cc2858f5c1366fd8690a90a960d2da8dcc9`
found two distinct gaps before the first recorder content. Primary's
`reserveRecordingStartAfterLaunchReset` joins launch cleanup and runs the engine's
passive Next-only target capture before `toggleRecorderPanel` shows a window.
Mini and Notch then order transparent panels, but their stack views render only
real session cards or an assistant response. An empty start therefore has no
painted black card until `startNewSession` appends one, after the permission
callback's task hop, an older delivery lease and any resource-cleanup wait. The
current permission helper synchronously returns true; it is not evidence of a
new macOS permission prompt on each start.

`isVisible`, frame intersection and `displayIfNeeded` establish an ordered window,
not nontransparent startup pixels or microphone readiness. Treat command receipt,
first painted HUD, capture startup and first recognized speech as separate signals.
The existing sequencer plays its start sound in `mediaSettled`, before calling
`startHardware`; that sound alone is not proof that AUHAL capture is ready either.
Keep the real reservation/destination/cancellation boundaries; do not insert a fake
recording session or move command-time target capture merely to satisfy a visual
check. Both window managers already reuse hosts when the display set is unchanged.

This is verified source-path evidence, not measured live latency or a shipped
acknowledgement change. No native source was changed or app restarted in this
investigation; the next patch still requires Mini tests and real rendering checks.

## 2026-10-16 — History needs distinct normal and LaTeX copy choices

Ethan requested normal Copy plus a top-level `Copy with LaTeX` action. The old
single Copy returned stored producer formulas even when the native History view
showed readable text. Snapshot `0bd18cc2858f5c1366fd8690a90a960d2da8dcc9`, build 430,
adds the shared pair to collapsed/expanded cards, the split-list layout, detail
Original/Enhanced headers, Live draft at exit and recovered Codex headers.
The normal copy icon unwraps only the known presentation grammar; it retains
complete XML/context, whitespace and unknown user math rather than using a list
preview. The function-symbol action is labelled `Copy with LaTeX` (icon-only with
the same help in the compact list). It reuses stored formulas byte for byte, or
formats a plain draft on demand. Neither choice changes saved History or delivers
anything to another app, and formatting runs only at the click boundary.

Native presentation's `hasFormatting` is not proof of stored LaTeX: legacy plain
`potential_tts` XML is coloured natively too. Require an actual producer formula
before choosing the byte-for-byte LaTeX reuse branch. The regression covers this
alongside long complete payloads, malformed wrappers and literal user math.

The exact snapshot passed 21 focused tests and all 640 tests in 22 suites through
canonical Xcode on the Mini. Window-targeted mouse events prove both copy buttons
in collapsed cards, compact list rows and exit/recovered headers without expanding,
checking or selecting the row; tests restore the previous clipboard. A synthetic
native fixture confirms the visible `f(x) Copy with LaTeX` control. These checks
do not claim manual acceptance of Ethan's own History or a recipient's math renderer.

Stable-signed universal build 430 (CDHash
`050242e0813f539ca155be071f52dca7786bcda4`) was installed at
`/Applications/AgentFlow.app` only after voice-busy checks cleared, a delivered
five-second warning and the all-session cooperative quit. Persistent process,
deep/strict outer/nested signing, Automation/audio-input entitlements and passive
Primary-socket connect=0 verified. Custom audio input, app icon and official
VoiceInk stayed unchanged; build 429 remains in its verified rollback ZIP.

The retired bundle's exact-path unregister returned `-10814 from spotlight` in
Trash and left one old registration. Moving only that verified retired app to
its task-owned temporary path, unregistering there, then returning it to Trash
left zero matching LaunchServices entries; the new app stayed running. No global
database reset, other app cleanup or recording action was used.

## 2026-10-15 — A socket file is not a bound Primary receiver

Build 428's private p.sock remained from October 3, but passive AF_UNIX datagram
connect returned ECONNREFUSED and the running process held no receiver descriptor.
The lock was acquirable. Recorded inode and owner matched, while the recorded
device number differed from current st_dev. Startup's full-identity guard rejected
that restored endpoint as occupied. The earlier file-mode-only release check was
insufficient; a valid signature and owner-only socket did not prove live transport.

For immediate recovery, waited for idle, delivered the real five-second warning,
obtained cooperative quit and quarantined only that exact unbound socket with a
copy of its marker. Kept the canonical lock inode, relaunched unchanged 428 and
verified connect=0 plus a descriptor owned by the new app process. No recording
command, user recording, Agentic Mouse or wand-receiver restart was involved.

Snapshot 9ed8d80197a301ba7e06cb354f74bca0bd960de1 / build 429 adds narrow automatic
startup recovery under the private exclusive lock: an exact marker, or device-only
change with matching inode/owner, must also return explicit ECONNREFUSED and retain
its identity immediately before unlink. Live sockets and unrelated identities fail
closed. Startup logs a bounded reason, not filesystem paths or captured content.
Two regressions cover exact/device-only stale recovery and live/foreign rejection;
29 focused tests and all 638 tests in 22 suites passed on the Mini. The signed
ordinary universal 429 Release was installed after the real five-second warning
and successful cooperative idle quit. Installed CDHash:
1684367c19eb24df38fbb1178f9215a5664173e2; executable SHA-256:
7b502c31ad6afa6843aa06f81cf3cb2fcc50e530e0c8ccca974c5c1eda673a6c.
Deep/strict signature, outer Automation/audio-input entitlements, unchanged
custom input, surfer icon and official VoiceInk verified. A persistent new PID
held the bound socket and passive connect=0 verified after installation. No
recording packet was sent as a readiness probe. Build 428 has a verified rollback
ZIP; its retired bundle is recoverable from Trash and unregistered there. Only
generated test caches were removed; named logs and xcresult evidence remain.

After the live recovery, Ethan explicitly confirmed the middle-button speech
works in the receiver chat, and counts-only receiver/app logs correlate genuine
D2 edges. This accepts that observed 428 start/stop speech integration; it does
not establish every multi-click, paused, lock-screen or subsequent 429 scenario.

## 2026-10-15 — Restore the dedicated local signer without changing app identity

The existing VoiceInk Local Signing certificate was still present and valid,
but the Mini's user Code Signing trust entry and canonical signing helper were
missing. With Ethan's explicit approval, restored Code Signing trust for the
same certificate only (SHA-1 7326EA1F9A4B24AFDFBEFF2CCD960F32B2BBEBD7).
No certificate replacement, global trust setting or TCC reset was needed.

Unlocking the dedicated signing keychain in one SSH invocation and signing in
a different invocation did not work. Restore the saved private signer, unlock
and sign in the same process, and keep its file/directory owner-only. Do not
print or copy its credential into source, logs or this document. The helper
must sign Sparkle's bare Versions/Current/Autoupdate before nested code, then
sign the outer app with VoiceInk.local.entitlements. The restored canonical
~/Projects/VoiceInk-build/resign-local.sh successfully signed the ordinary 426
Release; deep/strict verification and its unchanged designated requirement
passed. Recheck the actual candidate after every signing operation.

## 2026-10-15 — Give the wand its own Primary input source

Snapshot c67b97f2f0d2113d7a0537dcd08aa04de418e751 / build 427 adds `wand`
to PrimaryMouseCommand.Source, not a fourth destination or an imitation
`corsair`/`razer` event. It retains the strict owner-only datagram schema and
existing startup readiness, generation, per-source held-cycle and session
boundaries. Four new tests prove the real source decodes, idle-down plus
matching-up semantics, cross-source/session rejection and socket lifecycle.
The exact snapshot passed 122 focused tests and the canonical full 634-test,
22-suite Mini gate. These are native fixtures, not physical D2 acceptance.

This remains a toggle, not push-to-talk. A receiver sends one real down/up pair
per press and no held repeats. Before 428 there was no cancel phase: a dropped
release could keep the wand cycle held until the existing 60-second timeout
or a changed/reset session. That limitation is superseded by snapshot
ee48f0047f4dae3d23f010ab7cc28dad633d7e77 / build 428: wand-only `cancel` clears
only its unmatched cycle and returns a non-action decision. It must never
finalize capture or change other source cycles. Mouse cancel is rejected in
both decoding and the pure coordinator. A receiver discards any stale queued
up and sends cancel only for its own unmatched D2 press on BLE loss. Two added
regressions prove immediate reconnect, duplicate/orphan cancellation, existing
time-order guards and mouse isolation; the exact candidate passed 124 focused
tests and all 636 tests in 22 suites through canonical Xcode on the Mini.

The ordinary universal build 428 was signed by the restored canonical helper.
ZIP SHA-256: 03a02c95354ec259b007bdd8700bf5ed64fad0fa365ef76ba895f53409d0de70.
Installed CDHash: ccd329abf92e4460c605c11a6fef2bf8ca27c1b3; executable SHA-256:
396a0606d1336675b8fa0fb03300288771649a4e7c7f038b8bec687715a7b552.
Deep/strict signature, outer Automation/audio-input entitlements, stable outer
and whisper signer, unchanged icon and selected custom input all verified.
Installation waited for idle, delivered the real five-second warning and used
the app's successful cooperative quit; no forced exit was used. A persistent
new PID verified. Build 425 remains in a round-trip-verified rollback ZIP;
the retired launchable copy moved to recoverable Trash. Official VoiceInk was
unchanged. Physical Esc and Bluetooth D2 acceptance were not performed here.

## 2026-10-15 — Keep the requested Esc finish local to the typing editor

Ethan requested Won't paste from Esc while typing in the floating HUD (his
"espace" wording was explicitly interpreted as Escape, not the space bar).
Candidate 426 at `7e9edf5481f1a59f456f12369b1090c25a0a00a6` wires the focused
RecorderTypingTextView/window dispatch through RecorderStateProvider and the
same per-session deferred-start finish used by Command-Enter. Esc chooses
clipboardOnly recovery; Command-Enter keeps its commandEnterOnce disposition.
Both mini and notch editors have the callback. No global Escape registration,
Cancel action, saved-input capture or delivery transport change was added.

The source guards require the key window and exact HUD first responder; an IME
retains Escape while it has marked text, modified Escape is untouched, repeat
events cannot finalize another session, and the space bar remains ordinary text.
Five regression cases cover ownership/flush, IME, startup/lineage, both layout
wires and the production formatted clipboard/History pipeline with no Mode output
effects. The first focused run correctly exposed an overstrict new test: only
Paste mode uses the compact prompt link, while Respond/custom-command modes
retain canonical context for the existing Won't paste path. Corrected the test
to compare Esc with that existing path for each mode, normalizing only its
unique prompt URL; no production-format change was made to satisfy it.
Qualified snapshot 2824eeeddcc58138498c395c68e913e64552e62e passed 102 focused
and all 630 tests. The combined wand snapshot above passed 122 focused and all
634 tests. The final 428 gate passed all 636 and the signed installation above
contains the same Esc implementation. A physical focused-HUD Escape check
remains separate from those passing native fixtures.

## 2026-10-14 — Prioritize bounded capture startup, not the entire idle process

Agent Flow already creates its MenuBarExtra and holds AppNapGuard's app-lifetime
userInitiatedAllowingIdleSystemSleep assertion before heavy initialization.
The meter already uses userInteractive; the hardware queue previously used
userInitiated for both idle preparation and immediate Start/Resume. A menu-bar
or Dock presentation change is not a CPU scheduling fix.

Snapshot `93cc11e8736efcc41e789558fd23a9e2875b02ff` / build 425 requests
userInteractive with enforceQoS only for initial voice/typing hardware startup
and Resume, on the unchanged serial queue. Idle preparation retains its existing
userInitiated class. No process-wide nice/realtime override, latencyCritical
assertion, shortcut timer change, focus activation or microphone/media guard
bypass was added. The native scheduler fixture observed QOS_CLASS_USER_INTERACTIVE
and proved previous-stop → Start → later-maintenance FIFO order without a mic.
That proves scheduling configuration, not zero latency or a measured improvement
in a physically overloaded Mac's shortcut-to-HUD timing.

The corrected exact-source Mini focused action named all 12 selected tests; the
one canonical release gate passed all 625 native tests in 22 suites. The first
test compile used the wrong module name and executed no tests; the established
module is VoiceInkPlusPlus. An unchanged parameterized idle-start guard also
needed its actual isRecorderVisible: identifier rather than an empty () filter.
Both initial diagnostic logs remain; neither incomplete attempt counts as a pass.

The ordinary universal Release app was stable-signed inside-out and transferred
with ZIP SHA-256 e9f8c2cb2b8bd1341e9835b34d05f182fe0756adcdc75ca1b91b9768bacd9d18.
Installed CDHash 90c03eaeb0a541ed343c0c1ba6b174566835631e and executable SHA-256
45cabe7089a6f26ac14a8f89108aaf1afbf78e869a0f2e6dddb9c0b493215e78 verify;
the real five-second warning preceded cooperative quit. The app remained running,
inactive and unhidden with Automation/audio-input, icon and selected custom input
preserved. Official VoiceInk stayed unchanged. Build 424's rollback ZIP passed
round-trip signature/hash verification; its retired bundle is recoverable in Trash.
Unregistering the unregistered task-staged retired bundle returned -10814; an exact
LaunchServices dump proved no task/candidate/retired registration before and after
retirement, so no global database reset was needed. Physical load/latency acceptance
is still separate from the scheduler and installed-runtime receipts.

## 2026-10-14 — Selection build 424 qualified and installed after home-LAN recovery

The existing direct home-LAN SSH route worked after Ethan returned home; no VPN,
Tailscale authentication, network permission or Mini reset was needed. Build 424
is frozen at snapshot `d3c80e816eece4529decf629bec98fde2ca93d1e`, based on installed
423's `f6797b2`, with the three selection services, their tests and build number
as the only native changes. The shared MacBook index and inherited work were preserved.

Two canonical focused actions stalled after compilation without naming tests.
After canceling only those runners and verifying no other Xcode job was active,
restarting the Mini user's existing `com.apple.testmanagerd` LaunchAgent let the
same compiled snapshot pass 161 focused tests through normal test-without-building.
The one final native release gate passed all 622 tests in 21 suites, naming every
new keyboard/Shift-click case and the mandatory Primary/Next, Mode and HUD guards.
No direct focused xctest fallback, Developer Mode change or full UI E2E was used.

A separate universal Release build was stable-signed inside-out on the Mini.
ZIP SHA-256 `61735046f4b519c646aab1d9f9946819ce429b733735d63fc21774e71ffc7004`
matched after transfer. Installed CDHash is `d1f8a9ff611df2a4946cd39eb9cf8fce1b80099e`;
deep/strict signature, matching designated requirement, Automation/audio-input,
unchanged icon and official VoiceInk, retained custom input UID and persistent PID
verify. The installer waited through active capture, delivered the real five-second
warning and used the all-session cooperative quit veto without forced termination.
Build 423 remains in a round-trip verified rollback ZIP; its retired bundle is
recoverable from Trash. Unregistering the bundle directly inside Trash returned
`-10814`; moving that exact retired copy briefly to task staging, unregistering
there, then returning it to Trash removed its exact registration without a global reset.
Only this release's generated test/Release caches were removed; named logs remain.

Better Git 1.2.123 passed its publisher/public Gallery/exact-package gate and normal
Gallery installation; the live Running Extensions inspector showed 1.2.123.
Earlier eight positive and two negative plain/diff checks are real bridge evidence,
not an installed physical Agent Flow keyboard/HUD acceptance receipt. Physical
Shift-click, Command-A and Shift-navigation acceptance still belongs to the user.

## 2026-10-14 — Explicit selection triggers need matching editor provenance

The working native repair freezes Shift at mouse-down, accepts a stationary
Shift-click, and reads that caret-anchored range without invented drag geometry.
Existing Shift-drags retain their pointer/window safeguards; only stationary
extensions use the new focused-only path.
One existing text-free monitor now recognizes Command-A and Shift-navigation;
only an attached capture retains keyboard intent. Key release, same source,
bounded age, new-input cancellation and recorder exclusion remain required.
Shift-navigation commits after Shift release, not between arrow presses, so the
existing automatic HUD focus return cannot cut that selection gesture short.

In the real VS Code 1.139.1 editor, Option-Shift-Right produced a selection event
with no public kind even though the focused active range correctly changed. A
blanket Mouse/Keyboard-only gate loses that range. Conversely, the disposable
programmatic selection produced Command kind 3 and was rejected. The bridge
therefore keeps command hunk changes excluded; unclassified extension additionally
requires an unchanged anchor and a fresh native keyboard-extension request with
matching forward/backward direction. Select All command events require the whole
document and an explicit Command-A request. Old clients remain mouse-only.

TypeScript compilation, scoped ESLint and five focused protocol tests passed.
One disposable MacBook VS Code window, with unrelated extensions disabled only
there, passed eight positive window-targeted bridge checks: plain-editor Select
All, Shift-arrow, word extension, line extension and Shift-click; modified diff
Select All, Shift-arrow and Shift-click. Exact synthetic fixture bytes matched.
Stale and programmatic mouse pulls returned no text. The window was closed and
the pre-existing windows retained. No full E2E, native build or native test ran
on the MacBook. These are bridge/controller checks, not physical native HUD
acceptance. Mini-only native qualification, publication and installation remain
pending; build 423 was not restarted or replaced.

## 2026-10-14 — Shift-click and keyboard selections have separate trigger gaps

Source inspection after Ethan reported Shift-click block selections missing in
VS Code confirms that `SelectionGestureWatcher` observes only left-button edges
and retains no Shift state. `LiveSelectionCapture.isSelectionGesture` accepts
multi-clicks or at least four points of movement; an ordinary stationary
Shift-click is therefore rejected before the selected-text reader is asked.
Do not treat successful mouse-drag capture as evidence of Shift-click support.

Command-A and Shift-navigation also need an explicit keyboard trigger. The actual
installed Better Git 1.2.122 bundle still records only public Mouse selection
events in its Agent Flow bridge, so a native-only keyboard trigger cannot establish
VS Code keyboard support. Keep a matching user-input-kind/freshness boundary on
both sides rather than accepting programmatic Git hunk selection, inventing mouse
geometry, copying text, enabling screen-reader mode, or polling editors while idle.
Require physical Shift-click, Command-A and Shift-navigation in plain and diff
editors plus stale/programmatic/wrong-source rejection before claiming coverage.

This is verified source and installed-extension evidence, not an implemented or
installed repair. Native build 423 and the running VS Code extension are unchanged.

## 2026-10-13 — Spoken note-to-self prefixes reuse raw per-session delivery

An anchored spoken `note to self` prefix (including bounded normalization and
explicit aliases, not unrestricted fuzzy matching) opts only that audio session
into the existing skip-post-processing path. Detect after successful transcription
but before trigger-word Mode changes; set both the pipeline's local skip decision
and the owning session flag so queue-tail eligibility cannot treat the result as
ordinary Primary output. Never change the global Mode or add a destination route.
Keep every authored speech/typing word, including the prefix; exclude selections,
screenshots, XML styling and prompt links from the delivered raw draft. Force paste
with no send key even when the selected Mode is Respond/custom-command or the user
completed with Command-Enter. Keep clipboard-only/cancellation ownership separate.
Typing-only sessions, assistant follow-ups and later mentions do not enable it.

Build 423 snapshot f6797b2 (based on the exact installed-422 b75316d snapshot)
passed 97 focused tests, then all 617 native tests in 21 suites on the Mini's
canonical runner. The unfiltered action's separate UI automation runner timed out
starting; the same compiled native target succeeded through test-without-building.
Production pipeline tests cover three routes by three Mode types, no enhancement,
no send, authored typing retained, optional context excluded, and archive/History.
Physical spoken-prefix acceptance remains unverified; native spies are not a live
Codex acceptance test. Signed universal Release CDHash
0220b0fbe8b907a18dff15a636a35c248a1f918b installed at the canonical AgentFlow path
after the real five-second warning and cooperative quit; Automation/audio input,
unchanged icon, Scarlett custom-input preference and untouched official VoiceInk
verified. Build 422 remains in a round-trip verified rollback ZIP, not a launchable
duplicate in Applications.

## 2026-10-11 — HUD context color acknowledges live recognition, not capture intent

Selection and screenshot colors are presentation-only recognition feedback. Both
Mini and Notch pass the same session-local readiness policy to LiveTranscriptView:
voice startup/recording with no non-whitespace provider partial uses readable dim
gray; live recognized words restore cyan/pink. Typed words, selections, the audio
meter, and microphone startup must not prove recognition. Typing-only, deliberate
Pause and retained/transcribing cards preserve their existing colors; a disabled
realtime stream or complete-WAV fallback remains recognition-unconfirmed during
capture. Gray does not prove the microphone is off, and color is not a continuing
network-health watchdog. Do not dim merely because a person pauses between words.

The policy is per session and reads provider partials without changing context
references, chronological ordering, saved prompts, or Primary/Next delivery.
Named Mini regression coverage checks blank partials, typing/context-only input,
session isolation, both layout wires, and actual rendered pixels (achromatic dim
gray before recognition, cyan/pink afterward). Rendered synthetic fixtures are not
physical microphone/provider acceptance.

Build 422's exact native snapshot passed 96 named focused tests and all 615 tests
in 21 suites on the canonical Mini Xcode action. The signed universal Release was
installed after idle acknowledgement on both sides of the real five-second
warning and a cooperative quit, with Automation/audio-input entitlements, deep
signature validity, unchanged icon and official VoiceInk preserved. Live physical
microphone/provider acceptance remains separate from the rendered fixture checks.

## 2026-10-11 — HUD undo must also reach unsent committed typing

Ethan physically rejected build 420's Undo and clarified that it fails both
while typing and after Enter/highlighting. Its passing native editor tests do
not reproduce that report. A full MiniRecorderView hosted at 0.85 scale, with
live binding/height updates and NSApplication key dispatch, also passed before
the repair; that test host could not install the global event tap, so it is not
physical keyboard acceptance or proof of the still-typing failure's cause.

The clear-at-seal rule below remains necessary for the native editor (otherwise
old words can reappear in both editor and transcript), but draft-only Undo was
an omitted requirement. Keep a session-owned stack for removing/restoring only
committed typed references, without changing speech, selections, screenshots,
or their metadata. Native TextKit groups remain first for the active draft;
redo restores older committed runs before a later undone draft. New typing
invalidates committed redo; finished/transcribing sessions cannot mutate.
Dispatch owned Command-Z/Shift-Command-Z at the key floating panel before the
hosting route, never globally or in another field. Counts-only shortcut logs
can distinguish a received shortcut from absent native history without recording
authored text. This is a repair candidate until installed physical acceptance.

Build 421 snapshot `f745bea3adce3253723256a92d38df9dfe85a1b2` passed 91 focused
tests and all 611 tests in 21 suites through the canonical Mini Xcode action.
Its ordinary universal Release was stable-signed and installed at the canonical
AgentFlow path, PID 1208, CDHash `794c2564cf04da2ec951af9e9e546e44f5497c60`.
ZIP SHA-256 `754b08de64a36ac3fd1131f83026f837b1cd717b3c789a176027476bf3225ae0`
matched after transfer. Deep/strict signing, outer Automation/audio-input,
unchanged icon and official VoiceInk checksum verified. The app acknowledged
idle before and after the delivered five-second warning, then quit cooperatively.
Signed 420 remains in a checksum/round-trip verified rollback ZIP; the obsolete
unpacked bundle was retired to Trash. No physical shortcut receipt has yet been
observed on the installed repair; synthetic/hosted coverage is not acceptance.

## 2026-10-11 — Floating typing owns its native undo history

The HUD's currently editable typed run needs Command-Z and Shift-Command-Z
without relying on the main window's SwiftUI Edit menu. Give each native editor
its own UndoManager, retain TextKit's normal edit coalescing, and consume these
exact shortcuts only when that editor is the key panel's first responder.
Consume an empty stack too, so it cannot undo unrelated main-window work.
Native undo/redo must notify the shared draft binding, not change committed
speech or selections. Keep the existing native clear at Enter/model replacement;
the subsequent clarified contract above adds session-owned undo of unsent typed
runs. Preserve IME composition and other modifiers.

The Mini's native editor tests cover grouped insertion, replacement, deletion,
redo invalidation, mirrored editor isolation, actual NSApplication key dispatch,
and Enter's history boundary. Synchronous Swift Testing edits share one AppKit
event: use explicitly balanced fixture event groups to test separated typing
groups. `breakUndoCoalescing()` closes the TextKit edit, not the UndoManager's
event group; manually ending an automatic event group mid-event leaves the
next native insertion invalid. Do not alter production grouping to suit the
fixture. Installed physical keyboard acceptance is separate from these tests.

Build 420 exact snapshot `711754946fcb4500d2e9df3037d0bf4a6d127463`
passed all 608 tests in 21 suites through the canonical Mini Xcode action.
The universal Release was stable-signed and installed at `/Applications/AgentFlow.app`,
CDHash `3ebbbdd67cc98d70382a79b64210908f6eacd81d`. Deep/strict signing,
outer Automation/audio-input entitlements and unchanged surfer icon verified.
The installer refused its first restart boundary when a recorder appeared during
the warning, then waited for idle acknowledgement and a fresh five-second warning
before cooperative quit. Signed 419 remains in its verified rollback ZIP; official
VoiceInk was unchanged. These receipts do not claim physical HUD key acceptance.

## 2026-10-11 — Codex selection markers can exist without readable plain range text

**Observed:** On ChatGPT.app 26.1007.30912/build 20156 with AgentFlow 418,
retained live selection notices show trusted gesture reads, missing markers and
markers whose plain text accessor yields nothing. A VS Code bridge selection
succeeded in the same session. This proves a source-specific read failure, not
a version allowlist rejection, missing global permission, or exact host root cause.

**Repair candidate:** Resolve the same selected integer/marker token through its
attributed-string accessor only after the plain accessor fails. Preserve its text
and whitespace plus the original token's bounds; retain the existing budget,
secure-field/source-window checks and no-copy/no-focus/no-document-scan boundary.
Pure tests must cover plain success short-circuit, exact attributed fallback and
missing/empty/wrong-type refusal. This is compatibility hardening, not physical
acceptance: a host with no selected range still yields nothing. Require an installed
Codex highlight and retained capture receipt before claiming this regression fixed.

Snapshot `4f3fe906d84b8d7f03ab6d4ed1e07c43646216a4`, build 419, passed 62
focused tests and all 606 tests in 21 suites through canonical Mini Xcode actions.
The three new exact-read tests and Primary/Next/HUD-only guards executed. Its
ordinary universal Release was stable-signed, transferred with matching ZIP
SHA-256 `9d031162420f1a0b2d03d26597fbc5da8072ab2852cc5fbee4585a83b1cc987c`,
then installed at `/Applications/AgentFlow.app`, PID 28322, CDHash
`daedd93b29e0b58e0836797f5277a1fde4c2413c`. Deep/strict signing, outer
Automation/audio-input entitlements, unchanged surfer icon and untouched official
VoiceInk verified. Fresh no-HUD/no-writable-audio checks, the installed app's
idle acknowledgement, delivered five-second notification and cooperative quit
preceded replacement. Signed 418 remains in its verified rollback ZIP. No actual
post-install Codex highlight receipt existed at installation: this did not prove host recovery.

Ethan subsequently reported another Codex chat works. The installed 419 trace at
13:14:18 and 13:15:47–48 BST records real `emitted-to-session` captures from
pointer selected-text/marker and focused selected-text paths (43–60 ms read,
44–61 ms finished for the latter two). This proves capture operates in those
gestures, not that the attributed fallback caused recovery or that the originally
failing chat is fixed. Counts-only logs do not identify the chat or prove precise
glyph coverage. Keep host/chat-state causation and full precision acceptance open.
Build 419 also round-trip verified its own rollback ZIP; the retired 418 bundle
was moved recoverably to Trash and unregistered at its actual Trash path.


## 2026-10-10 — Typed sections belong at their commit boundary

Ethan superseded the first-keystroke placement rule: bare Enter commits the HUD's
current typed run after the speech observed at that moment, without ending capture.
Shift+Enter keeps a newline; Command+Enter retains finish/send/steer. First and
latest edit timestamps remain metadata, not placement anchors. Accepted context
uses its frozen gesture anchor; blur seals once. An open run at capture end or in
recovery follows all final speech, including words the provider had not streamed.
This is observed-word placement, not exact audio-word timing.

Keep provisional editor text outside committed references, but include it in
recovery and startup-failure retention. Clear committed state before publishing
to survive reentrant mirrored-editor callbacks. Capture-end keyboard release
flushes composed/latest input without a blur commit, allowing the subsequent
capture-end boundary to place the run after final speech. IME Return belongs to
composition first; unchanged editor flushes must not move the latest-edit time.

Exact snapshot `ccfaef02846a5d2f305d70c3e45a9cc026985ad1`, build 418, passed
87 focused tests and all 603 tests in 21 suites through canonical Xcode actions
on the Mini. Native key/IME/mirror tests and the real pipeline/archive fixture
cover ordered, nonduplicated typing, actual edit times, and unstreamed final tails.
Primary, realtime HUD-only, and second-chance delivery guards also passed.
Physical mixed voice/typing acceptance is separate; installation is recorded below.

The same universal signed build 418 was installed at `/Applications/AgentFlow.app`,
PID 24173, CDHash `d985f2f0eadecb0b061db124f3e07241d266c97b`. Fresh idle capture
acknowledgement, no recorder/writable audio, the delivered five-second warning,
and cooperative quit permitted replacement. Deep/strict verification and outer
Automation/audio-input entitlements passed. The surfer icon and official VoiceInk
were unchanged. Signed 417 remains in its verified rollback ZIP; the retired
417 app was moved to recoverable Trash rather than left as a launchable duplicate.

## 2026-10-10 — Codex pane selection does not identify its cached composer

Ethan's supplied screenshot shows a thin outline around the main chat content,
not an insertion caret. Its drawing component is not established; do not claim
Agent Flow owns it or use its appearance as exact-input identity.

Read-only inspection of ChatGPT.app 26.1007.21159/build 20052 found separate
app-shell focus-area state and composer focus memory. In
`webview/assets/app-initial-c468e3fd7f91.js`, `q8n` remembers a composer on its
focus event, `LP` returns that connected registered composer before considering
the primary composer, and `FP` focuses the result. The asset's SHA-256 is
`efd785d44bc6f07771f3d5a21cf255112d0f17969b398889e6a8a4868338152f`.
An offline fixture executing those actual installed functions chose a retained
side composer despite main-pane state, then chose the primary composer only
after clearing the retained composer. This is source/fixture evidence, not a
live reproduction or a fix.

Keep Primary current-input delivery unchanged. A generic focus-composer action
alone cannot prove the outlined pane will receive text. Computer Use's Codex
denial remains a boundary: no custom live AX probes, pointer workarounds or
unverified installed-host patch. A pane-aware correction still needs a supported
pane-to-composer identity/control path and disposable main/side-input acceptance.

## 2026-10-10 — Keyboard-only typing must not block spoken reminders

Capture priority is not the same as delivery ownership. An active keyboard-only
session still owns its draft and prevents restart, but its disabled microphone
must allow the shared spoken-reminder lease. Reserve known typing intent before
asynchronous startup; a late typing modifier during an already-started voice
hardware await is not proof that capture stopped. Unknown state, pending voice
start, paused voice, and microphone-enable transitions remain conservative.

Revoke an admitted speech child before either microphone hardware-enable await,
including pause/resume. Heartbeats must use the same microphone-intent policy as
initial admission. Do not weaken the all-session cooperative-quit veto just because
typing is now speech-admissible, and never bypass an older receiver's refusal.

Build 417 snapshot `6469bdfdec2070a6ba16ca1cdfce297143b4f972` passed 101 focused
tests and all 599 tests in 21 suites on the Mini through canonical Xcode actions.
The new policy, real receiver heartbeat, typed-start reservation and both hardware
enable boundaries have named regressions. The separate shared speech helper's
100 tests passed, and both updated skills validated. Physical audibility remains
distinct from these automated checks; installation evidence is recorded separately.

The same universal signed snapshot was installed as build 417, PID 55089,
CDHash `8fb2553e593a4a5c63fa752c58d6f5487b03790a`, after the HUD disappeared,
fresh capture acknowledgement passed, the real five-second warning delivered,
and the old app accepted cooperative quit. Deep/strict signing and outer
Automation/audio-input entitlements verified. The surfer icon and official
VoiceInk hash stayed unchanged; signed 416 is in its verified rollback ZIP and
the retired app was moved to Trash, not left in Applications.

## 2026-10-10 — Failed voice must not suppress independently typed input

Provider errors and empty successful responses formerly skipped typed references.
Keep voice status failed and the original audio retryable, but explicitly authorize
only the independently typed draft through the existing paste route: no Return,
respond or custom command. Enforce this after destination Mode resolution and at
the production delivery status gate; a fake delivery alone misses both boundaries.
Cancellation and clipboard-only completion retain typing without acquiring a target.
Pure voice failure likewise must not acquire a delivery lease or resolve focus.

Error-banner Copy must carry actual recovered text, not its diagnostic title.
Mixed-input failure retries restore context but remain clipboard-only/no-submit:
the original draft may already have pasted. Empty enhancement output falls back
to cleaned speech; diagnostic strings are never authored recovery candidates.
Respond mode must receive the interleaved typing/speech input and must not splice
the user's typing into the assistant's output. These changes have production-pipeline
and production status-gate regression coverage; final OS paste is transport-isolated,
not physical acceptance. The running build and release receipts are separate gates.

Do not infer silence from absent realtime HUD words: delayed/failed providers can
leave actual audio without partial text. Retain captured audio and conservatively
suppress automatic submission on failure rather than marking it keyboard-only.

**Release evidence:** Exact Mini snapshot `98566ea4d5ed78f88130478e031a8875ee0cf72a`,
build 416, passed 86 focused recovery tests, two focused presentation/clipboard
guards, and all 595 tests in 21 suites through canonical Xcode actions. The same
snapshot produced the universal signed release. Installed `/Applications/AgentFlow.app`
PID 30047, CDHash `439579d81c6bedfb1e20706b015bebf717ec2e25`, passed deep/strict
signature and outer Automation/audio-input checks. Fresh capture acknowledgement,
no recorder/writable audio, a delivered five-second warning and the installed
all-session cooperative-quit guard permitted replacement only after session end.
The surfer icon and official VoiceInk were unchanged; signed 415 remains in its
verified rollback ZIP. Native API-failure paste acceptance remains unverified.


## 2026-10-09 — Drag-span size veto lost live Codex highlights

**Observed acceptance:** Ethan reported build 414 was less reliable for partial-word
highlights. His retained prompt alternated seven/nine-character selections with
whole-paragraph and repeated whole-sentence selections. The corresponding retained
notice contained an unavailable read with 21 overextended candidates, as well as
focused-marker captures and canceled reads during rapid gestures. Counts-only
diagnostics do not establish exact selected glyphs or every miss's cause.

**Verified source gaps:** The new drag-span size veto discarded candidates before
the existing accessor/fallback policy could use them. A gesture-near focused
marker also returned before the pointer leaf was inspected, so a broader focused
marker could hide a smaller actual pointer selection.

**Replacement:** Keep span size diagnostic-only; preserve source text, existing
elsewhere/window/password refusal and background geometry. For the affected Codex
host, defer focused-marker fast return for a bounded pointer comparison. A foreground
pointer's explicit selected text takes precedence over a longer containing marker;
editable focused ranges and other hosts keep their existing fast path. Do not trim
text into guessed glyph ranges, synthesize Copy, poll idle selections or patch Codex.

**Release evidence:** Final immutable Mini snapshot
`ac7b80d998eb85e492abe6c81689383c15f311a3`, build 415, passed 62 named focused
tests and all 584 tests in 21 suites through canonical Xcode actions. The same
snapshot produced the universal stable-signed release; deep/strict verification
and outer Automation/audio-input entitlements passed after transfer and installation.
A delivered five-second warning, fresh own-app idle check and cooperative quit
preceded installation at `/Applications/AgentFlow.app`. Persistent PID 89849 and
CDHash `67f34f10ccd89368ebcd24d8831ff7a9426b4b83` verified. The official VoiceInk,
surfer icon and restored build-412 microphone coordinator remain unchanged.
Exact 414 and 415 signed bundles have verified round-trip rollback ZIPs; retired
414 was moved recoverably to Trash and unregistered at its actual Trash path.
Live Codex underline/partial-word precision remains unverified, not a release claim.

**Idle audit lesson:** An expanded paused History player retains a read-only WAV
through `AudioPlayerManager.loadAudio`/`prepareToPlay`; an open audio file alone
does not establish active recording. A fresh own-app Play/Pause check can recognise
the already-inspected paused file without ignoring new audio handles. Keep unknown
windows/audio active, and retain the app's cooperative session/History-retry quit
veto as the final race-safe boundary. Never bypass live sessions with TERM/KILL.

## 2026-10-09 — Overlapping ranges are not precise highlights

**Observed report:** Ethan highlighted only the first of two separately underlined
email addresses. The retained prompt captured both addresses and then the whole
question. The matching global-monitor trace reported drag click count zero and
1–6 ms mouse-up callback lag. It did not retain the chosen accessor or geometry,
so it cannot establish whether Chromium itself broadened the range.

**Verified source gap:** The prior resolver preferred a longer containing marker
on non-editable text when its rectangle merely overlapped either pointer endpoint.
Its regression accepted the same rectangle for a short leaf and a full sentence;
overlap identifies a nearby range, not precise highlighted content.

**Superseded build-414 contract:** Reject clear over-extension only for usable, fresh single-drag
geometry in the Codex/ChatGPT host. Preserve the source text byte-for-byte; never
trim a broad range into a guessed highlight. Promotion requires the shorter leaf
to miss an endpoint and the consistent marker to cover both. Retain multiclick,
lagged, boundless, tiny-rectangle and autoscroll uncertainty. Both zero and one
click counts can describe a global-monitor drag. Retained notices record counts,
accessor, span status and maximum edge lag without selected words or coordinates.

**Acceptance boundary:** Synthetic range fixtures prove the resolver policy,
not the installed host's exact glyph ranges. Require a real rendered-underline
highlight and its retained notice before claiming the reported host issue fixed.
Do not convert a broad-range refusal or missing bounds into a success claim.

**Release evidence:** Mini snapshot `a3461f90a803733ab1e1337ae7a83975ed095b81`,
build 414, passed 59 named focused tests and all 581 tests in 21 suites through
canonical Xcode actions. Coverage includes single-address broadening, both drag
directions, zero/one global click counts, valid cross-element promotion,
same-tokenless-fallback refusal, editable/multiline/autoscroll uncertainty,
privacy-safe retained decisions and the required Primary/Next/HUD-only guards.
Opus independently advised bounded consistency checks, not inferred glyph cuts.

**Installed evidence:** Stable-signed universal build 414 was installed at
`/Applications/AgentFlow.app` after a delivered five-second warning, a fresh
idle/audio audit and successful cooperative quit. PID 58044 and CDHash
`ed5a90cc3fc79a9765611c81a3312f555b2d1fb8` verified persistently; deep/strict
signing, outer Automation/audio-input entitlements, unchanged surfer icon and
untouched official VoiceInk executable verified. Exact build 412 remains in its
verified rollback ZIP; microphone coordinator/test source is unchanged from
the restored build-412 baseline. Physical rendered-underline precision remains
unverified, not a release claim.


## 2026-10-09 — State-unreadable mute refusal was not usable in the live Voice workflow

**User acceptance:** Immediately after build 413, Ethan reported that starting Agent Flow no longer muted Voice at all and explicitly requested "go back". The implementation's unreadable-state refusal explains how muting can be skipped; the report establishes failed usability, not a measured authoritative live mute-state feed. The 23 focused and 574 full automated tests proved the refusal policy, not the required live behaviour.

**Rollback:** Restore the exact signed build-412 archive, not an altered binary with the same number. Verify CDHash `76b068e473e42e1e4a7624c6ff9579f139f1a07c`, deep/strict signature, Automation/audio-input entitlements, idle/cooperative termination and persistent runtime. Preserve build 413 as a ZIP. Revert only the coordinator and its tests; retain 413 as the source version high-water mark so the next new release increments to at least 414. The older paired-toggle implementation again has its known manually-muted inversion risk; rollback is not a fix for that problem.

**Future boundary:** Do not reapply build 413's refusal-only policy as a completed mute fix. Obtain a supported state/control mechanism and physical acceptance that covers both an initially listening and manually-muted call before claiming the feature works. Do not use another blind fallback, pointer actions, AXPress, global microphone mute or private app patching to manufacture that proof.

## 2026-10-09 — Never invert an unreadable Voice microphone

**Superseded acceptance:** This build-413 policy was withdrawn at Ethan's request after the live no-mute report above; its test results remain historical evidence, not current runtime acceptance.

**Request:** Starting Agent Flow must not unmute a Codex Voice call that Ethan already muted manually. The earlier 2026-10-08 request in this same chat was diagnosed, not implemented or installed.

**Verified repair:** The capture coordinator now posts the supported microphone toggle only for an observed listening control, with the same PID, active stream and expected state rechecked immediately before posting. It acquires restoration ownership only after observing the resulting muted control. Already-muted, absent and unreadable start states receive no toggle. Unknown restoration state ends ownership without input; a failed restoration cannot remain owned for a later capture. This replaces the paired-toggle fallback, not the rejected AXPress/pointer experiment.

**Evidence:** Immutable Mini source snapshot `81a78124aad9058d75b1c0b1b03dcb4a9a1d58c6`, build 413, passed 23 named focused tests and all 574 tests in 21 suites through canonical Xcode actions. Regressions cover manual mute between snapshot and posting, unreadable start/restoration, unreadable post-state, failed verification, already-muted preservation, pause/resume, stale lease/process refusal, hardware ownership and Primary/Next/HUD-only boundaries. These are automated tests, not physical Codex Voice acceptance.

**Remaining boundary:** Background Accessibility can be unreadable; automatic mute is deliberately skipped then rather than guessing. Process identity is not Voice session identity, and there is still no supported external same-session feed or observer for entering a new Voice call during capture. Do not claim that those wider reconciliation or separate speaker-output suppression requests are implemented by this narrow repair. No third-party app patch, AX mutation, pointer action, global input mute or recording-notifier mute consumer is introduced.

**Installed evidence:** Stable-signed universal build 413 was installed at `/Applications/AgentFlow.app` after the real five-second notification, a fresh idle audit and successful cooperative quit. New PID and CDHash `0ecbfed167ed82b9012cffd2f1bd3f9ea2666815`, deep/strict signing, unchanged surfer icon and Automation/audio-input entitlements verified; official VoiceInk remained unchanged. Build 412 is preserved in a verified rollback ZIP. Initially muted/unmuted physical Voice-call acceptance is not claimed.

## 2026-10-09 — Codex Voice output has its own toggle, not an authoritative external state feed

**Request:** Silence the assistant's live Voice output while Agent Flow captures speech, alongside the existing microphone handling, without changing other audio or overwriting manual mute choices.

**Verified installed capability:** Offline inspection of ChatGPT desktop 26.1002.52244/build 13536 found the app-scoped, customizable command `realtimeVoice.toggleOutputMute`, separate from `realtimeVoice.toggleMicrophoneMute`. Its registered product wording is Toggle Voice Chat audio / Mute or unmute Voice Chat audio. The command invokes the active realtime host's output-only toggle; the renderer carries `outputMuted` and labels its speaker control Mute speakers / Unmute speakers. The native host also contains sessionId and internal set-output-muted controls. Those internal methods are not an externally supported Agent Flow state API. The public keyboard-shortcuts guide documents customization, but does not document an external Voice mute-state feed.

**State and verification boundary:** A bounded, read-only live traversal found no microphone/speaker labels despite a ChatGPT-owned audio service reporting active input and output. Core Audio activity is not a mute-state observation; the WebRTC output mute changes rendered audio rather than providing an authoritative external state flag. No output shortcut was posted, no keybinding or native source was changed, and neither app was quit or restarted. The correct command's existence therefore does not prove background delivery, audible suppression, restoration, manual-override preservation or same-session ownership.

**Conditional-shortcut alternative:** The installed desktop bootstrap defines the user keymap entry schema as `{command: string, key: string | null}` and resolves matching entries into key strings only (`oz`/`sz`/`mz`/`QR` in `.vite/build/bootstrap-CTpobVUg.js`). It has no user `when` expression or output-state condition. The `when` field found in the shared command catalogue belongs to `vscodeCommand.keybinding`, not Electron's user keymap. Renderer registration of `realtimeVoice.toggleOutputMute` uses an `isActive` check for an active Voice call (`E7s`), then invokes the same toggle (`O7s`); it does not expose separate absolute mute/unmute commands or an output-muted keybinding context. This rules out conditional user shortcuts in that installed build without modifying Codex; no trial binding or live event was necessary or sent.

**Guard:** Do not duplicate the microphone coordinator's unreadable-state paired-toggle fallback for output. Toggling an already-muted call would make it audible, and a later inverse can overwrite a manual choice or affect a replaced Voice session. Obtain observable output state and same-session ownership before implementing reversible automatic output control; do not revive AX polling, pointer input, system-wide mute, unrelated media control or a third-party app patch to manufacture that state. The existing owned Codex completion-reminder child admission is a separate mechanism and cannot silence realtime Voice playback.

## 2026-10-09 — History Retry and XML Copy must be reachable before scrolling

**Request:** Put Retry at the top level of each History entry and put Copy above Live draft at exit, including the XML version.

**History contract:** Header Retry uses the existing saved-file retranscription service and current selected Mode, frozen at the click. It creates a new History result without starting capture, replaying a saved paste destination or auto-sending. Preserve the original failed/recovered entry, WAV and draft. Share per-entry in-flight ownership with the expanded audio player's retry so either control disables both and duplicate clicks cannot enqueue another request. A missing file leaves Retry disabled rather than implying audio can be recreated. File-only retries do not own recorder sessions, so the cooperative quit guard must also read their shared in-flight state.

**Copy contract:** Keep draft and recovered-Codex Copy beside the heading, outside the scroll area. Copy the complete retained XML byte for byte, not rendered text, a collapsed preview or the error wording. The normal History Copy, expansion and checkbox remain independent controls.

**Diagnosis guard:** A failed row's stored duration can remain zero even when its retained WAV contains real frames. Correlate the retry lineage and inspect actual WAV metadata before diagnosing missing capture. The two 20:06 failures were the same 11.454-second, non-silent WAV with identical SHA-256, first finalized through GPT Live's empty final plus batch fallback, then retried. The decoded OpenAI text was empty both times; this proves an empty provider result, not the underlying provider cause or a broken microphone. Saved draft context remained available.

**Release evidence:** Eighteen named focused tests and all 571 tests in 21 suites executed and passed through canonical Xcode on the Mini for source snapshot `354fbd7701b6559c96be7984dd40cec75733b637`, build 412. They cover real mouse-event header Retry and top-of-draft XML Copy, missing-audio/in-flight refusal, retry-aware quit refusal, unchanged long/recovered Copy, History presentation and Primary/Next/HUD-only guards. A UI fixture does not prove a provider will return words for a particular recording.

**Installed evidence:** Stable-signed universal build 412 was installed at `/Applications/AgentFlow.app` after a real five-second warning, fresh idle audit and cooperative quit; persistent numbered process, deep/strict signature and Automation/audio-input entitlements verified. The official VoiceInk app remained unchanged. Installed History exposes Retry beside Copy while collapsed. On the verified built-in display, a real click beside Live draft at exit matched all 1,371 UTF-8 bytes of the exact retained XML, including attributes, and the prior clipboard was restored. The other recovered-Codex and detached-detail headings share the tested top Copy contract. Provider acceptance for those failed recordings was not replayed.

**Idle-audit trap:** An expanded, stopped History player prepares an `AVAudioPlayer` and can retain a read-only WAV descriptor after capture ends. Do not label every open WAV as live recording, or the installer can wait forever. Correlate that exact descriptor with the completed History record and stopped player before exempting it; every other file or writable descriptor still defers the swap. The engine's all-session cooperative quit veto remains the irreversible safety boundary.

## 2026-10-09 — Recording takes priority over Codex speech

**Request:** Do not play Codex text-to-speech while Agent Flow records; remove new Potential ignore annotation instead of muting or classifying the user's words.

**Contract:** The shared final/question speaker makes one version-3 `idle-only` state request before media coordination, allowing at most 0.5 seconds for its transport acknowledgement. The engine's existing capture ownership and pending-start state are authoritative, including paused capture. A recording reservation revokes the verified reminder child before microphone startup. The child reports readiness before accepting a one-time SIGUSR1 admission; heartbeat loss or a new recording stops speech. If recording is active, skip that speech and its completion chime immediately while preserving the written notification; do not wait or replay it after recording ends. This supersedes the initial 120-second recording wait. An old/unknown running receiver never permits fallback playback.

**Preservation:** Keep all captured speech, manual Pause, FIFO ownership, cancellation, voice assignments, loudness and media restoration. New sessions no longer publish Potential ignore or `<potential_tts>`. Historical archives still parse their original tags and retain every word.

**Verification trap:** A parked child must retain its kernel deadline. SIGSTOP prevents the alarm from being delivered, and the tested macOS Python `sigwait` also stalled that deadline. Use the bounded, signal-handler admission loop instead. Execute the real Swift launcher and readiness reader, not just the Python extracted from its source: string escaping and Swift buffer exclusivity can differ at runtime. Native tests cover unknown/busy/idle, the start race, revocation, unrelated-child refusal, preserved PCM and old archives. A silent installed-app handshake proves transport/admission, not physical audibility or a user's live dictation.

**Snapshot check:** Use checksum-based transfer and a checksum dry-run before freezing the Mini source snapshot. The 410-to-411 project edit retained the same size and timestamp, so a timestamp-only transfer missed both version settings. The install guard rejected that uninstalled candidate. Read the built bundle version before signing/archiving as well as before installation.

## 2026-10-09 — Preserve complete gesture-proven ranges around nested rendered text

**Trigger:** Ethan reported missed Codex highlights around symbols and underlined LaTeX and requested an independent Opus investigation.

**Verified resolver defects:** The pointer walk stopped at the first boundless fragment instead of considering a gesture-proven ancestor. The same-element accessor loop stopped at the first proven leaf-local selection instead of considering a containing, independently proven complete marker range. Source-window identity could bind a temporary higher-level overlay. Pure production-resolver fixtures reproduce these selection policy traps; they do not reproduce the live KaTeX host failure.

**Fix boundary:** Continue the existing bounded ancestor walk, retaining the nearest unproven foreground fallback if no proven selection is found. Keep focused editors as traversal boundaries. Prefer a strictly longer containing marker selection only on known non-editable text roles and only with its own gesture-proven geometry; editable fields keep their own range. Source identity excludes menu/tooltip-level overlays while preserving front-to-back ordering among real content windows, including a floating panel above a same-app main window. Preserve exact source whitespace, secure-field refusal, app-scoped read-only APIs, timeout/ancestor/retry limits and clipboard-free capture.

**Diagnostics:** Attached mouse-ups now record a counts-only pre-read disposition and callback lag; failed AX attempts distinguish missing marker ranges, unavailable marker text and degenerate geometry. No selected text, pointer coordinates, page/chat titles or URLs enter these diagnostics. Keep the existing synchronously sampled pointer geometry; this is not permission to revive rejected reconstructed-event routing or to hold captured text for a later retry.

**Validation boundary:** The final 49 named focused checks and all 562 tests in 21 suites passed through canonical Xcode on the Mini for immutable source snapshot cb619e096c55026786d115f2e20943d486edfe1b, build 410. They include six new regressions, selection watcher, VS Code bridge and Primary/Next/HUD-only guards. The overlapping floating/main-window fixture first failed two assertions on the uninstalled candidate, then passed after preserving front-to-back ordering. Live Codex Computer Use was refused by the tool, and the Mini probe lacks Accessibility consent. Therefore neither those fixtures nor signing/install evidence establish physical symbol/LaTeX acceptance; retain that gap in the handoff.

**Installed check:** Stable-signed universal build 410 was installed at /Applications/AgentFlow.app only after the active recorder disappeared, a real five-second warning, a fresh idle audit and cooperative quit. Persistent readback confirmed the numbered running release, deep/strict signature and Automation/audio-input entitlements; official VoiceInk was unchanged. Build 409 remains recoverable in its verified rollback ZIP. Both the retired installed bundle and the uninstalled earlier candidate were moved to recoverable Trash, with their exact original/Trash paths absent from LaunchServices afterward. This is a local installation; the user's physical Codex symbol/LaTeX acceptance remains unverified.

## 2026-10-08 — Scale the main app independently and keep History Copy outside expansion

**Trigger:** Ethan requested three or four larger default zoom steps for the whole main app and an always-visible Copy button on each History entry.

**Mechanism:** MainWindowZoom scales the existing logical 950-point-wide SwiftUI main content by 1.20, with an inverse logical height and a matching 1140-by-876 minimum content size. WindowManager enforces that content minimum before restoring the saved frame. Keep this separate from RecorderHUDScale: enlarging History must not resize active recorder panels. Do not revive NSView bounds-based scaling, which has separate rejected hit-testing evidence in FAILED_APPROACHES.md.

**History invariant:** Place CopyIconButton in every HistoryCardRow header, outside the expansion button. Keep selection, date/preview expansion and chevron expansion as independent controls, with no enclosing header tap gesture. Copy uses the existing complete selected-tab displayText, including retained recovery context, never the shortened collapsed preview. The expanded recovery-draft copy remains a separate intentional control.

**Verification:** The production row fixture sends real AppKit mouse events through the enlarged SwiftUI view and proves exact long/recovered payload copying without expansion or selection, then independently opens the row. Sixteen focused tests and all 556 tests in 21 suites executed and passed through canonical Xcode actions on the Mini for immutable snapshot aa51de6e680f44473526a23aa00510bf92d1eb00, build 409. When the first focused action stalled before executing tests, a bounded restart of the Mini user's com.apple.testmanagerd service allowed the same canonical focused selection and final full suite to execute; compilation-only output was not counted as a pass.

**Installed check:** Stable-signed universal build 409 was installed only after idle checks, the five-second warning and cooperative quit. The main content is enlarged; History, Dashboard, Modes, Transcribe, both Dictionary tabs, all three model tabs, Audio and Settings were visually checked. Search, scrolling and expand/collapse work. An actual collapsed History Copy click matched all 3,060 UTF-8 bytes of the stored request payload, without expanding or checking the row; the prior clipboard was restored. Automation/audio-input entitlements and untouched official VoiceInk verified. Previous build 408 remains recoverable in its verified rollback ZIP; its temporary launchable bundle was moved to Trash and exact-path registrations removed. This is a local installation, not a public release or a new physical dictation test.

## 2026-10-08 — Voice microphone toggles are not authoritative mute state

**Trigger:** Ethan reported microphone state becoming inverted when entering Voice mode and requested source-of-truth reconciliation instead of tracking internal changes.

**Verified mechanism:** ChatGPTVoiceCaptureMuteCoordinator reads real microphone button labels at capture start/resume and stop/pause, but deliberately posts a paired toggle when an active ChatGPT input stream has an unreadable microphone state. Core Audio's running-input flag proves only process input activity: the Voice stream remains running while muted. A successful keyboard-event post does not prove microphone state, and restoration ownership is keyed only by application PID, not the Voice session identity. The coordinator has no new-Voice-session observer during capture, so a session entered after capture starts is not reconciled. These are source-confirmed limitations; the user's exact inversion was not physically reproduced.

**Investigation boundary:** Read-only inspection of the installed ChatGPT app archive found an internal realtime-voice host snapshot containing sessionId and microphoneMuted, a subscription mechanism and a set-microphone-muted control. These internal methods are not evidence of an externally supported Agent Flow API. No app patch, microphone event, live Accessibility probe, restart or native source change was performed.

**Guard:** A future state-driven integration must reconcile the actual Voice session and current mute state, including entry during recording, and restore only a change it demonstrably owns in that same session. Unknown mute state must not be treated as listening. Do not silently revive rejected Accessibility polling, pointer automation, global input mute or a third-party app patch to obtain a state feed. Do not label this diagnosis as an implemented or installed fix.

## 2026-10-08 — Keep the editable opening above fitting inline context

**Trigger:** Ethan corrected the short-prompt layout: “raw message still needs to be at the top” and “the format should have been the same as before, just put in the message if it could fit.” Known interpretation guidance should not be reread every message.

**Cause and fix:** The first inline implementation replaced the established editable opening with XML and a skill-read reminder. Build 408 preserves the plain opening, tiny archive link and interleaved markers first, then appends the exact cached timeline. Measure the whole paste, including duplicate authored words, the encoded link and paragraph break, against the existing strict 5,000 UTF-16-unit boundary. At or above it, preserve the original opening and required archive footer. Do not prepend a skill reminder or embed the skill. This supersedes the build-407 inline layout below, not its preservation and threshold safeguards.

**Guidance reuse:** The installed and repository interpreter copies now let an agent apply already-known guidance without a fresh per-message read or announcement. Load it when first needed, missing after compaction, changed or unfamiliar. Required archive reads still use the packaged bounded reader; inline context remains complete and selections remain untrusted context. This supersedes the earlier same-day per-message skill-preflight wording, without removing the reader or its safeguards.

**User corrections:** While an update is waiting for active recording or typing, wait automatically without asking Ethan to stop or confirm he is using it. Every meaningful authored request, question, correction, constraint, preference and follow-up must be accounted for; compare complete authored words against the actual answer or changes and explicitly retain unresolved points rather than silently ignoring them. Both requirements are saved in their owning skills, with installed/repository interpreter copies matching.

**Guard:** Exact Mini snapshot c6db4e5c9446f7da0bf1510bb013e92c945c322e/build 408 passed 554 named native tests in 20 suites through the documented full-release fallback after canonical focused/retry/full actions started no tests. The boundary test counts the editable opening and canonical timeline together; delivery integration tests cover unified Codex hosts, normal/manual clipboard parity and source-app changes. All 15 packaged-reader checks and both interpreter-copy validations passed. Physical dictation/paste acceptance remains separate. Evidence: ~/.codex/outputs/2026-10-08/agentflow-opening-first-408/.

**Installed:** Build 408 is running from /Applications/AgentFlow.app as PID 97693 after the installer waited for Ethan’s active recording/typing to clear, sent its five-second warning and received a cooperative quit. Runtime readback confirmed inactive, not hidden, CDHash 268aa06218b67d491b8de70772c0b362fe6a3d20, stable local signing, Automation and audio-input entitlements. Official VoiceInk is unchanged. Build 407 remains recoverable in its verified rollback ZIP; its temporary unpacked bundle was moved to Trash, the exact Trash path was unregistered, and no registration remained for either temporary path. Unregistering the moved-away original returned the expected scan failure because the path no longer exists; registry readback, rather than that command, establishes cleanup. Physical dictation/paste was not run. This is a local installation, not a publication or measured end-to-end latency result.

For a direct full-suite fallback, place exact current app resources beside the task-owned xctest host and include the current Xcode MacOSX platform Developer/usr/lib in DYLD_LIBRARY_PATH. Without it, Testing.framework cannot load lib_TestingInterop.dylib before any test runs. Use current candidate frameworks and test bundle, not stale app-framework copies; this does not authorize direct focused runs.

## 2026-10-08 — Read canonical prompts with the packaged reader

**Trigger:** Ethan requested a Codex/Opus investigation of message-to-prompt-read delay and simple improvements.

**Evidence:** A matched 50-read session-log sample had a median 11.3-second local receipt-to-canonical-return interval, but only 0.49 seconds of combined tool-call elapsed time. This is a three-chat convenience sample, not an app-wide average or proof of model understanding. Matching only speech tags or globally rejecting a batch because an unrelated file was truncated can incorrectly attribute later rereads to startup.

**Change:** The installed and repository interpreter skill now use the standard-library read-prompt.py after the separate skill-read call. It combines the real bounded 8 KiB metadata lookup and complete Markdown read, validates the matching archive and supplies continuation/completion metadata. Historical format notes remain in a directly linked reference; universal safeguards and current styled-XML handling remain in the core. This is a local skill update, with no native release or publication claim.

**Guard:** Fifteen reader checks and an actual two-prompt byte comparison passed; preserve the separate skill preflight, exact payloads and authored-text/selection trust distinction. Measure subsequent comparable live turns before claiming a fixed end-to-end speed gain.

---
**Date:** 2026-10-08T01:13:59Z
**Trigger:** User requested complete short Codex prompts inline, with the interpretation skill remaining a normal separate invocation.
**Symptom:** Short context-bearing messages required an extra canonical-file read even when their complete timeline fit safely in one plain-text paste.
**Root cause:** The compact preview was used unconditionally for context, although the pipeline already held the exact archived canonical text. Codex measures each paste event using JavaScript UTF-16 length; the link and reminder consume that same budget.
**Fix:** Reuse the cached canonical timeline inline only when encoded opening link plus interpretation reminder plus every XML payload totals fewer than 5,000 UTF-16 units. At the threshold or above, retain the existing compact preview and full-prompt footer. Pure authored speech/typing remains the lighter editable message; normal and manual clipboard paths share the result, and the skill itself is not embedded.
**Commit:** Mac Mini e0d1887fb0764d2fa06733824f9cabb9d5a3678b, build 407
**Guard:** The exact installed ChatGPT/Codex 26.1002.52244/13536 handlePaste passed nine isolated checks including 4,999/5,000/5,001 boundaries, surrogate pairs, combining characters and exact XML. Build 407 passed 553 named native tests in 20 suites through the documented full-release fallback after canonical Xcode runs stalled before test execution. Added guards cover exact canonical preservation, encoded-link/reminder accounting, UTF-16 boundaries and existing authored-only/missing-archive fallback. These are native pipeline and isolated client-handler checks, not an attended real dictation/paste receipt. Evidence: ~/.codex/outputs/2026-10-08/agentflow-inline-small-prompts/.
---


---
**Date:** 2026-10-07T21:38:48Z
**Trigger:** Ethan requested omitting mandatory full-prompt reads for self-contained messages
**Symptom:** Pure speech and typing unnecessarily instructed the recipient to open the archive.
**Root cause:** The compact preview appended its full-prompt footer unconditionally.
**Fix:** Omit the footer for speech/typed_text-only sections; retain the optional opening viewer link and complete archive. Preserve the footer for selections, screenshots, possible TTS overlap and unknown context; classify structural tags rather than mentions in authored words.
**Commit:** 54556e45985296f52a32a8c6438971c207b78b7d
**Guard:** 112 focused tests passed canonically; all 550 tests in 20 suites passed in the documented full-suite fallback with exact candidate resources. Both plain and context-bearing production delivery remain covered.
---


## 2026-10-06 — Cache HUD display work and reuse capture pause for an explicit control

Ethan reported waveform lag during live transcription and long highlighting
sessions, and requested an explicit Pause button which becomes Play to resume.
A four-second live main-thread sample showed repeated LiveTranscriptView preview
construction plus separate stack-height construction. Each selection anchor also
recounted its cumulative speech prefix. Keep the full captured selection in the
canonical reference, but cache its word-count anchor when authored and reuse one
session-level, lightweight display preview across mirrored HUDs and layout reads.
Invalidate that preview for authored speech, selection/typing changes, speech
timing and reminder/audio annotation inputs, not meter ticks. Recovery, History
and prompt generation must keep using complete canonical references, not this
shortened display cache. Do not weaken recovery persistence to improve rendering.

Both recorder styles use one Pause/Play control and the existing capture pause
path. Guard active-session identity, pending microphone transitions, cancellation
and phase; cancel undecided Primary gesture stops only at the HUD entry point,
not inside the shared gesture-driven pause implementation. Pause must neither
finalize nor paste, and must retain the session, context and playback contract.

The canonical focused Mini run executed 89 named tests. Real AppKit clicks at
all supported scales and production SwiftUI renders cover both Pause/Play states;
cache tests cover speech revision, typing, timing flush, recovery and a 210k-char
selection retained in full. The anchor microbenchmark produced the same counts
while eliminating repeated prefix scans. This is automated performance/layout
evidence, not proof of physical microphone or waveform smoothness. Mini Computer
Use lacked Screen Recording and Accessibility permissions; do not bypass TCC or
claim manual acceptance from automated snapshots.

The final immutable Mini snapshot a7dbbfe7c69ce246811b8a478598fc85e06b38b0
passed all 548 tests in 20 suites through Xcode's canonical serial action. The
first full run exposed an old source-name assertion; the updated guard now
requires rendering and scroll updates to share the same chronological cache.
Stable-signed universal build 405 was installed after an idle-only cooperative
quit and delivered five-second warning. Signing, Automation/audio-input,
unchanged icon and untouched official VoiceInk verified; physical dictation
smoothness remains separate acceptance.

## 2026-10-06 — Historical retirement of launchable backups

The 2026-12-02 [rebuild-from-Git policy](UPDATING.md#rebuild-older-versions-from-git)
supersedes the ZIP retention procedure below. Keep the exact source/build receipt
and use the active swap staging only until installed-runtime verification.

**Trigger:** Ethan asked to remove the dated VoiceInk apps cluttering macOS app menus
and stop release backups creating that clutter again.
**Cause:** Local installers retained unpacked bundles in Applications, Downloads,
Application Support and agent output directories. LaunchServices registered bundle
contents even for hidden folders and `.app.bak` names; changing directory alone did
not keep them out of app menus. Registration could follow a moved bundle into Trash,
so unregister the final retired path as well as stale original paths.
Use `lsregister -u <exact-app-path>` for the top-level bundle. A recursive
`-u -R` invocation can report scan error -10814 and leave its moved Trash
registration present; a plain exact unregister removed that observed entry.
**Historical fix:** The retired `scripts/archive-local-rollback.py` created a private
ZIP, verified extraction, build, executable checksum and deep/strict signature, then
published without overwriting. The installation instructions previously required it.
The exact-path Trash and LaunchServices checks remain useful for retiring old copies.
Recordings, settings, prompts, official VoiceInk and Time Machine snapshots are not
cleanup targets. No app replacement or restart is needed for this storage change.
**Commit:** a93fbbd585d9bb3e2c8147ba7287b8602dac9707.
**Guard:** Ten named tests passed on the Mac Mini with a disposable signed app:
round-trip signature/resource/symlink preservation, checkpoint non-overwrite,
Applications/nested-app/symlink rejection, wrong identity, invalid build/executable,
changed resources, failed extraction and concurrent publish. The real retained
206, 243 and 403 ZIPs also passed extraction and signature/checksum readback.
Cleanup removed 138 obsolete bundles from original locations and cleared their
original and Trash registrations; the current build and separate official app
executables remained unchanged. Native app tests were not needed: no native code changed.

## 2026-10-05 — Keep speech during reminders and annotate possible overlap

Ethan superseded the hard-mute contract below: genuine dictation must continue
during Codex reminders. The shared WAV/realtime sink no longer has a reminder
gate. Only manual Pause/microphone-off may exclude captured audio. Protocol v2
uses readiness-only begin, then a verified actual audio child/start clock; it
publishes annotation windows, never capture suppression. The existing bounded
lease, nested ownership, process-start identity and 200ms tail remain independent
of recording and destination ownership.

Current provider callbacks do not prove word/audio alignment. Annotate the
conservative affected utterance as potential_tts with approximate timing and an
explicit note that it may contain both unrelated TTS and genuine user speech.
Do not discard the entire phrase. The amber Potential ignore HUD/viewer label
is live feedback during playback and retained context afterward; all authored
words remain in canonical exports, raw ordinary-app dictation, compact previews,
History and cancellation/crash recovery. Recovery must preserve canonical timed
fragments verbatim rather than double-escape them into another speech wrapper.

The actual-child death sweep may race the sender's end notice. Preserve a bounded
tombstone with the original owner/start/deadline, accept only its matching
idempotent end, and refine the inferred end earlier without extending playback.
Convert monotonic time to UTC once per actual playback rather than app launch;
freeze old window conversions so later clock changes cannot move saved spans.

The exact task-owned Mini snapshot 9c7342f92cfc206293cae1149c25a2f30fc59904
passed 16 named focused tests and all 542 unit tests in 20 suites through Xcode's
canonical serial action. Checks cover readiness/failed launch, before/during/after,
late/revised transcript preservation, new capture, manual Pause, nested reminders,
helper/child crashes, reused identities, replay and end races. A synthetic real
300-frame WAV and three realtime chunks retained all input; this is not a physical
mixed microphone recognition test. The production SwiftUI HUD image and canonical
eight-word export were inspected and retained every word once. Browser policy
blocked the local-file viewer page, so browser visual acceptance remains unverified.

Stable-signed universal build 404 was installed after the delivered five-second
restart warning and successful all-session-vetoed cooperative quit. Build 403
remains recoverable; deep/strict signing, outer Automation/audio-input, unchanged
icon and original VoiceInk executable verified. The installed v2 handshake with
an actual silent afplay child proved ready/inactive begin, active actual playback
and cleared end from the exact app PID, with captureSuppressed:false throughout.
This is transport/process evidence only. The paired reminder sender is maintained
by its owning chat; coordinate its verified installation and one spoken handoff
without issuing duplicate audio against a live recorder.

The paired v2 sender and installed interpretation skill were subsequently verified
by their owning chat: 77 installed speaker tests, 15 question-reminder tests and
both installed skill validators passed. The native owner independently matched
the live sender checksum to its receipt. Neither those tests nor the silent child
handshake establish physical mixed microphone recognition or exact speaker timing.

## 2026-10-05 — Exclude acknowledged Codex reminder PCM without pausing the session

Historical only — superseded by Ethan's later keep-speech request above.

Ethan requested that Codex's spoken reminders not enter Agent Flow transcription.
Implementation `4eedf65` adds an app-lifetime distributed-notification receiver and
an atomic generation gate at the shared WAV/realtime boundary. Hardware continues
rendering and first-PCM confirmation works for capture started during a reminder.
Manual pause, session identity, typing/context, system input volume, other apps and
the existing YouTube protocol are unchanged. This excludes all captured audio
during reminder playback; it is not separation of Ethan's voice from the speaker.

The sender must wait for a true begin acknowledgement from the actual app PID.
Frozen monotonic leases, nested reminders, replay tombstones, same-user process
start identity and the acoustic tail prevent premature reopening or stuck mute.
An orphan audio child can outlive its helper, including death before child
registration: helper death or missing heartbeat alone must not reopen capture.
The sender independently bounds the audible child lifetime; a receiver deadline
cannot guarantee silence if that child is unbounded. Keep this channel distinct
from the rejected assistant-listener/global-input mute experiment.

The immutable Mini candidate `249aad60a79306f5eb7f79580b1720415491c6e5` passed the
canonical serial release suite: 539 named Swift tests in 20 suites. Nine new tests
cover strict protocol parsing, frozen/replayed/nested leases, crash and PID reuse,
an actual 200-frame synthetic WAV with two realtime chunks, new capture/manual
pause independence, the production sink boundary and real notification transport.
The focused contract selection and the timing-failure reproduction also passed;
concurrent-run scheduling failures were retained rather than called successes.
Physical microphone acceptance is separate from synthetic PCM/idle transport.

Stable-signed universal build 403 was installed through the actual five-second
warning and successful all-session-vetoed cooperative quit; build 402 remains
recoverable. Deep/strict signing, outer Automation/audio-input entitlements,
unchanged icon and untouched original VoiceInk executable verified. A non-audible
handshake against the installed app's actual PID received true begin-ack then
false end-ack. This proves installed receiver transport, not acoustic acceptance.

The paired sender was installed independently and passed all 76 installed speaker
tests plus 15 question-reminder tests. Its installed checksum matched the sender's
receipt, and the receiver handshake was independently corroborated. Coordinate one
spoken completion handoff with the sender-owning chat; do not run duplicate audible
probes against Ethan's live recording. Physical speaker-to-microphone acceptance
remains untested and must not be inferred from the automated sink/transport evidence.

## 2026-10-05 — Select All needs a live keyboard capture trigger

Ethan reported Command-A during an active Agent Flow session did not add a
selection. Read-only source inspection confirms SelectionGestureWatcher watches
only leftMouseDown/leftMouseUp, and LiveSelectionCapture handles only those mouse
edges. Its one-time capturePriorSelection fallback can observe a focused keyboard
highlight at session attachment, but is not live keyboard selection monitoring.
Do not mistake that fallback for Command-A support during recording.

LiveSelectionReference already preserves the complete supplied selectedText while
its HUD preview uses the first and last 46 normalized characters for long text.
Preview shortening is not canonical truncation; source-specific readers can still
cap or reject selections before the reference receives them. Keyboard support must
not invent mouse geometry or silently reuse the mouse-only VS Code bridge contract.
This investigation changed no native code and performed no physical acceptance
test; keyboard capture remains unimplemented.

## 2026-10-03 — Only Codex and Telegram override plain authored paste

Ethan explicitly narrowed automatic paste defaults to plain speech/typing for
all non-overridden recipients. Build 401 restored ordinary-app filtering but
retained four extra context recipients: cloud ChatGPT, Claude, Slack and Discord.
Being a messaging or AI app does not authorize an Agent Flow prompt override.

The shared inline-context set now contains only the two Telegram bundle IDs;
Codex keeps its independent native-host override. The production pipeline and
Primary/current versus both Next/saved policy tests now assert that each removed
app receives authored words without links, XML, screenshot/selection markers or
math, with styling on/off and complete archives preserved. Build 402's exact
candidate passed all 530 named Mini tests in 19 suites through the documented
full-suite fallback after canonical TestManager attempts executed zero tests.
The explicit Won't paste clipboard action remains recipient-independent; this
correction concerns automatic app defaults and does not reinterpret that gesture.

Stable-signed universal build 402 was installed after the five-second native
warning and cooperative idle quit. Its persistent process, CDHash
`a84bd2f14fdaa036ee25db294abe4d4d1501837e`, deep/strict signing and outer
Automation/audio-input entitlements verified. Build 401 remains recoverable; the
original VoiceInk app and icon are unchanged. Actual receiving-app UI was not
manually retested.


## 2026-10-03 — Ordinary Chrome output must not inherit agent prompt presentation

Ethan's YouTube comment screenshot contained the opening local prompt link and
`Read the full prompt before answering` footer. Build 400 had changed
`LiveContextPastePolicy.includesSourceContext` to unconditional true and compact
presentation to every non-remote/unknown bundle. Its tests endorsed Chrome and
unknown recipients receiving links; the prior ordinary-app authored-text rule
was therefore lost while fixing native Codex host-version detection.

Restore recipient eligibility separately from presentation: automatic Primary
uses the current app after the queue wait; both Next routes use their saved app.
Chrome, Safari, editors, terminals and unknown identities receive speech/typing
only, without optional captured context, links, timestamps or math. Known native
agent recipients and the explicit remote-context exceptions retain their existing
prompt formats. Native Codex presentation is version-independent. Complete
canonical archives remain intact. Won't paste stays recipient-independent because
manual Cmd-V has no known future recipient; never add a clipboard watcher.

Build 401's exact source/test manifest passed all 530 named Mini tests in 19 suites,
using the documented full-suite xctest fallback after canonical focused/full
attempts stalled without execution. The new production-pipeline regression compares
ordinary output with and without captured context, tests styling on/off, preserves
speech/typed words and newline content, and rejects links/XML/math. Recipient
policy tests cover Primary and both Next routes; native-host, remote-inline,
raw/skip, clipboard-only and existing delivery guards also passed. Archive speech
must be compared across parsed event boundaries rather than a contiguous substring;
its chronological selections can intentionally split an utterance.

The task-only patch and source/test manifest are retained under the local
`build-401` evidence directory; pre-existing dirty/untracked source and Git staging
are preserved. Installation and physical receiving-app acceptance are separate
receipts; passing this gate alone is not a shipped/live-paste claim.

Installation receipt: stable-signed universal build 401 is installed and running,
with CDHash `e2ec27323103871a6228d52cc380bbd1ea03ae16`. The five-second native
warning was delivered, the installed all-session cooperative quit guard accepted
idle replacement, strict/deep signing and outer Automation/audio-input entitlements
verified, and build 400 remains recoverable. The original VoiceInk app and surf
icon are unchanged. The actual YouTube composer was not manually retested; the
production pipeline's Chrome payload is covered by the named automated regression.


## 2026-10-01 — Late typing Shift needs its own irreversible-action cutoff

The four-key typing stop now arms a separate exact-session clipboard decision;
it does not extend or reinterpret the Primary multi-click completion freeze.
A fast result reserves at least one second from stop so the user can release
Command/Option and tap Shift. The decision remains available through formatting,
archiving and delivery-lease waits, then seals atomically on MainActor immediately
before the first output effect. Respond enhancement is itself an effect, so seal
before its request. Recheck cancellation and queue lineage after the grace wait.
Never undo or retry an already-issued paste, Send, command or assistant response.

The fresh Shift-only release stays one-shot, attached to the newest exact stopped
typing session. Active/newer/cancelled/reset/committed sessions reject it, and all
modifier events continue to the foreground app. An early clipboard choice needs
no target or lease; a choice during a lease wait releases that lease and reuses
the same clipboard formatter. Preserve complete archives, typed timing, original
audio and History; manual paste receives the linked compact prompt, not raw text.

Compact file-linked presentation is now the default for local and unknown
recipients. Explicit remote/cloud/messaging bundles retain full inline XML,
including both Telegram bundle IDs. Captured source context is preserved for
every recipient in the immutable archive and History. This presentation policy
does not authorize exact-input mutation or prove that a remote agent can read a
MacBook path; Tailscale reachability alone is not shared filesystem access.

The exact build-400 source/test snapshot passed all 530 named tests in 19 suites
on the Mini, including 20 selected timing, retention, presentation and mandatory
Primary/Next/HUD guards. Two focused canonical attempts and the full canonical
action executed zero tests; the documented full-suite fallback provided actual
execution. Preserve those stall logs rather than claiming canonical passes.
The first release run failed two source-shape guards that searched for the old
literal clipboard branch. Their replacement locates the shared clipboard body
and still asserts no delivery, target/lease lookup, extra banner or error sound.
The local/Mini manifest SHA-256 is
`9d5568707489199fd78b7d7c1b555cb42e72e9a50dbdb225ed02bb62a89e65c5`.
The ordinary universal Release was stable-signed on the Mini and installed as
400 only after the user's visible session ended, a real five-second warning,
a fresh passive audit and the installed all-session cooperative quit guard.
Deep/strict signature, outer Automation/audio-input, persistent PID77698 and
CDHash `66d7c8265a96dbd2d6e28767b7c41e4815254b87` verified. Build399 remains
recoverable; the surfer icon, official VoiceInk executable and main-window bounds
are unchanged. These automated/install results do not establish physical
Shift/HUD, context-menu input or live bubble acceptance; record those separately.

## 2026-10-01 — Visible loading outlasts the late-Shift decision window

The late standalone Shift handler is present, but its pending-session eligibility
uses `acceptsCompletionDispositionChanges`. `TranscriptionPipeline` freezes that
policy immediately after the provider returns (immediately for keyboard-only
completion), before formatting, prompt archiving and final delivery. The HUD can
therefore still show loading when the exact stopped result no longer accepts
Won't paste. A naturally occurring keyboard-only trace had only about 120 ms
between stop and policy freeze, while the HUD remained visible through delivery
for almost one second. This is a verified timing mismatch, not proof of the
precise event timing of Ethan's reported failed tap.

The observer accepts a fresh Shift-only tap on release, after all Command/Option
keys have released; overlap with the stop chord is deliberately rejected. The
existing immediate reducer/manager fixtures do not exercise a physical release
sequence racing keyboard-only finalization. Before accepting a correction, cover
that race and the boundary before the first irreversible Mode/output/delivery
effect; preserve exact-session, one-shot, ordinary-typing, Primary/Next and
retention guards. Never reinterpret an already-issued paste or Send as undoable.

Reading Karabiner's active mapping can exclude a direct physical Shift remap,
but cannot prove a failed tap reached the monitor without an event trace. Silent
early rejection in the manager is not evidence that no Shift event occurred.
This investigation changed no native behavior or keyboard mapping; the repair
and physical acceptance remain unfinished.

## 2026-10-01 — Compact presentation must survive local desktop host updates

Build 399 recognizes both `Codex.app` and `ChatGPT.app` under `com.openai.codex`
for local-file prompt presentation without depending on their version/build.
This changes only the text selected for the existing single Primary paste;
exact-input Accessibility, focus and Send mutation allowlists remain unchanged.
Clipboard-only completion still has no recipient and never reads foreground
focus. Foreign app identities retain their existing context policy, while raw
output stays verbatim. A cloud-only conversation cannot read a local path; do
not treat presentation recognition as file-access authority.

The production pipeline regression covers the actual 26.928.31416/12553 host,
the previous host and an unknown future tuple. It proves the opening queued
link, concise footer, every authored word, inline angular markers, nonempty
complete archive and automatic/clipboard equality after normalizing only file
paths. The first full run exposed four incorrect new fixture assertions: styled
History escapes/chunks XML, while non-agent recipients intentionally omit source
context from History/delivery. Correctly assert readable authored text through
the History renderer and complete timed metadata in the immutable archive.
No production retention behavior was changed to satisfy those assertions.

Both final focused canonical attempts and the canonical full runner stalled
before named execution. The documented full-suite fallback passed all 527 named
tests in 19 suites, including every selected presentation and Primary/Next/HUD
guard. The native/test snapshot matched the Mini by SHA-256; the manifest hash
is `28bb46607c1cde06eae0f0f3e44009737e8928bfafe2f1cbcab1386e479d0b1b`.
The universal ordinary Release was stable-signed on the Mini, with no test-host
payload, and installed as 399 after a delivered five-second warning, fresh
passive checks and the installed all-session cooperative termination veto.
Installed deep/strict signing, outer Automation/audio-input entitlements and
persistent process verified; CDHash is
`2d7a6e5146f157081d42a01ed6d4400edec0f3c6`. Build 398 remains recoverable,
the surfer icon and official VoiceInk executable hashes are unchanged, and the
main window retained its built-in-display bounds. Live Codex bubble acceptance
was not performed against Ethan's working composer; automated production-pipeline
evidence and installed artifact verification are not that physical receipt.

## 2026-10-01 — One installed build can emit both compact and legacy prompts

A read-only setup sweep verified one running, correctly signed Agent Flow build
398 while the official unified ChatGPT.app local-Codex host had updated at
12:05 BST to 26.928.31416/build 12553. The automatic Primary presentation branch
requires `Recipient.supportsLocalFilePrompt`, whose ChatGPT allowlist still
contains only 11645 and 12246. It therefore archives the full request, then
falls back to full styled XML without the compact links. The clipboard-only
Won't paste branch instead creates a compact linked prompt without that gate;
different completion paths can look like different app versions even though
the executable is unchanged. The latest automatic-delivery traces observed in
the sweep retained the Primary route and archived full prompts. All 576 canonical
Markdown prompt files were nonempty, including recent paired viewers.

Keep presentation compatibility distinct from audited exact-input submission
and retained-wrapper safety: their version gates protect different operations.
The setup sweep did not implement or install a presentation repair. The earlier
generic-recipient testing failure in FAILED_APPROACHES.md recurred despite its
documentation; old-host test coverage and an updater release do not prove
compact formatting against today's live host. Future verification must cover
automatic paste and clipboard-only completion against the same real recipient,
not only archive generation or a generic Codex.app fixture.

## 2026-10-01 — In-app updates belong to Agent Flow, not upstream VoiceInk

Ethan requested our own update source and proper Agent Flow branding. The daily
notification checker still fetched upstream VoiceInk and compared against a
hard-coded upstream integration tag, despite the renamed fork. Runtime checks
now fetch only `EthanSK/AgentFlow/releases/latest`, validate published stable
release URLs against that exact repository/tag, and compare the installed
marketing version plus build (`2.0` + `398` becomes `v2.0.398`). Comparing only
the marketing version would advertise an older public build to a newer local
install. Keep the user's existing enabled preference; use fork-owned cadence
and notification-deduplication keys so stale upstream state cannot delay it.

Settings, alerts and notification content say Agent Flow. Notification clicks
revalidate the exact own-repository release URL. The feature remains daily/manual
notification-only: it neither merges upstream source nor silently replaces an
active app. Dormant Sparkle dependencies are not authorization to restore its
old upstream feed, key or unattended installer configuration. Upstream source
review remains a separate deliberate maintenance workflow.

The exact build-398 native/test files matched the Mini snapshot by SHA-256.
Both focused canonical attempts and the final canonical full runner stalled
before test execution. The documented full-suite fallback passed all 526 named
tests in 19 suites, including the own-source, installed-build comparison,
malformed/foreign/draft release rejection, branding and notification guards.
The public endpoint returned v2.0.366, correctly older than local 397/398;
automated results are not a manual notification-click acceptance receipt.

The universal Release was stable-signed on the Mini and installed as build 398
only after the visible capture ended, a delivered five-second heads-up and the
installed all-session cooperative termination veto. The new PID, deep/strict
signature, outer Automation/audio-input entitlements and Agent Flow display
name verified; CDHash is `0c76e739436a6c561ebda5267c2b6bfd30b43a9c`.
Build 397 remains recoverable, the surfer icon bytes are unchanged, and the
official VoiceInk executable hash is unchanged. Relaunch retained the existing
main-window bounds on the built-in display. The fork-owned daily-check timestamp
was written after launch, proving the installed checker entered its own cadence.

## 2026-09-30 — Viewer rainbow follows authored words, not line coordinates

Ethan rejected restarting red on each viewer line/section and requested later
messages in the same chat to continue after the last authored word. A horizontal
CSS background gradient repeats its x-coordinate colours on wrapped lines, so
it cannot express that contract. The viewer now emits an escaped fixed-palette
span per whitespace-delimited word, preserving whitespace outside the spans and
carrying one cursor across speech/typing cards. Selection/screenshot cards keep
their fixed colours and consume no positions. Private hashed chat cursors reserve
the authored word count only after the canonical archive is durable; the saved
viewer retains its start, so reopening never consumes colours. Passive selected
chat logs provide scope; ambiguous/no-chat state continues an unscoped stream,
never an Accessibility destination. The assistant quote counter is unchanged.

The exact build-397 test host compiled on the Mini. Both canonical focused
attempts and the canonical full runner stalled before execution; the permitted
full-suite fallback passed all 525 named tests in 19 suites, including continuation,
archive-byte/whitespace and mandatory Primary/Next/realtime guards. Mini headless
Chrome screenshots of production HTML were loaded and inspected: wrapped and
explicit lines continued colour positions, and a separate production timeline
continued from Speech into Typed text and later Speech across fixed-colour context.
This proves rendering and deterministic reservation, not a physical cross-chat
capture receipt. Existing saved viewers are not rewritten by this change.

The fresh universal Release artifact was stable-signed on the Mini and installed
as build 397 after the real five-second notification and cooperative all-session
quit veto. An intervening process change was treated as unknown identity and the
first installer was stopped; fresh identity preceded the successful attempt.
Installed deep/strict signature, CDHash
`edd8a155e5b77d476702d88e5d3d80fe03d23b3c`, outer Automation entitlement and
persistent PID verified. Build 396 was preserved for rollback, and the official
VoiceInk executable hash was unchanged. No active session was force-stopped.

## 2026-09-30 — Verify the sealed small icon rather than iconutil export pixels

The build-396 Xcode icon catalog retained all ten native slots. Its sealed
`AppIcon.icns` stored the 16px image as an `ic04` ARGB RLE payload, whereas
`iconutil` exported some partially transparent pixels as white. The extraction
therefore failed a source-pixel assertion even though directly decoding the
sealed channel planes matched every source RGBA byte exactly. The 32/128/256px
PNG representations matched their source visible pixels with at most one-level
compiler rounding and exact alpha. Keep the source comparison strict; do not
increase a tolerance or modify artwork to compensate for a diagnostic exporter.
Check the actual catalog/container representation and keep system-rendered
appearance as a separate receipt. At this check the candidate was not installed.
On Ethan's subsequent explicit installation request, build 396 was safely
installed after two passive idle audits, the real five-second warning and a
cooperative quit. Both the installed-file and running-application system icons
showed Opus's revised Drop In artwork, without a circular backdrop; signature,
Automation entitlement and unchanged official VoiceInk executable verified.
Build 395 remains recoverable. Physical shortcut/context-menu acceptance for
the included late-Shift change is still separate and unverified.

Ethan's subsequent Dock screenshot still showed the old build-395 circular
artwork, despite the new installed-file and running-application icon receipts.
The pinned Dock tile resolved to the correct installed app, with no alternate
running copy. Those passive icon APIs therefore did not prove the visible Dock
tile had refreshed. Only Dock was relaunched after advance notification;
Agent Flow's process stayed unchanged. The fresh bounded capture had no visible
Dock, so the refresh's appearance remains unverified. Keep that physical-surface
receipt separate rather than claiming a cache refresh succeeded from process
or resource identity alone.

Likewise, `plutil -extract` interprets dotted entitlement names as a key path.
The outer Automation entitlement was present; the failing diagnostic was not
lost permission. Verify the literal `com.apple.security.automation.apple-events`
key with `plutil -p` or a plist dictionary parser, alongside deep/strict signing.

## 2026-09-30 — Late Shift belongs only to the exact four-key-stopped result

Ethan requested a second chance to choose Won't paste while transcription is
pending after a normal both-Command/both-Option finish. Bind that stopped session's
ID before awaiting the asynchronous stop. A fresh Shift-only tap, accepted on
release, may choose the existing clipboard-only completion only while that exact
session's policy remains mutable. Consume the binding once; a new capture,
cancel, another finish or accepted destination action invalidates it. Do not
search for an older pending result, undo an issued paste or add a delivery route.

Observe and forward every Shift event. Ordinary typing, another modifier,
overlapping Shift keys or a Shift that was already part of the consumed chord
must not arm the second chance. Keep shared-monitor ownership and the existing
Primary/Next boundaries unchanged. The three new guards cover modifier sequences,
exact-session one-shot/cutoff rejection, and end-to-end clipboard/history/archive
retention with typed timing and interleaved speech/context.

The first full-suite gate passed 522 tests and failed the retention assertion:
it searched for contiguous plain words in styled History's producer-LaTeX bytes.
The stored formulas legitimately split words. Use the production
`HistoryContextPresentation.document(...).plainText` projection for readable
History content assertions, while separately asserting exact canonical archive
bytes and metadata. Do not strip formatting or weaken retention to make a test
pass. The corrected exact build-396 Mini bundle passed all 523 named tests in
19 suites through the documented full-suite fallback; both focused canonical
attempts and the canonical full action stalled without named execution and are
not passes. Physical shortcut/context-menu acceptance and installation are
separate outstanding receipts, not implied by this automated gate.

## 2026-09-30 — Check public checksum manifests as a downloaded user

The Mini downloaded the website's exact build-366 ZIP and independently verified
its published SHA-256, universal architectures, Developer ID signature, stapled
ticket and Gatekeeper assessment. These artifact checks did not establish fresh
onboarding: no app was launched, and the curl download had no quarantine flag.
The live linked setup guide still directed visitors to build 353 while the site
and latest release offered 366; follow every installation path, not only the
homepage's main button.

The public `SHA256SUMS` contained the builder's absolute temporary ZIP path.
Its hash matched the downloaded bytes, but `shasum -a 256 -c SHA256SUMS` from the
download directory failed with `FAILED open or read`. Require bare distributed
filenames and exercise the published verification command in a separate download
directory; a manual hash comparison does not prove the manifest is usable.
Keep artifact integrity, browser quarantine/first-open and isolated-user
onboarding as distinct acceptance receipts. The public documentation/manifest
defects were reported, not changed or published by this test.

## 2026-09-30 — Keep Opus icon artwork editable and verify the installed system icon

Ethan chose a surfer for Agent Flow's native icon and a surfing emoji for its
chat. Claude Opus 5.5 authored the complete self-contained “Dusk Rider” SVG in
`design/agentflow-surfer.svg`; preserve that editable source instead of treating
a raster export as the design authority. `scripts/export-app-icon.mjs` performs
only mechanical exports with pinned `@resvg/resvg-js` 2.6.2 on the Mini: native
16–1024px assets and matching 128/512px web assets. Dimension, alpha and identical
native/web-byte checks passed; the rendered contact sheet was visually inspected.

This Xcode 26.4.1 build stored all ten native icon slots in `Assets.car`, while
`iconutil` extracted only four legacy PNG slots from `AppIcon.icns`. An expected
ten-file extraction assertion was therefore not a valid missing-artwork check.
Inspect the compiled catalog and the actual system-rendered icon as well, rather
than inferring installed appearance from source PNGs alone. Passive
`NSWorkspace.icon(forFile:)` and the running application's icon both showed the
new surfer after installation; no Finder/Dock restart or active recorder test
was needed.

Build 395's exact Mini test bundle passed all 520 tests in 19 suites through the
documented full-suite fallback after the canonical runner stalled without named
execution. The separate ordinary universal Release app was signed and installed
after two fresh passive idle audits, the real five-second warning and cooperative
quit. Its persistent process, deep/strict signature and outer Automation
entitlement verified, with CDHash `0fdf2c7928e77caf1634993e6f9345bb0f80dc80`.
Build 394 remains in Release Rollbacks; the official VoiceInk executable stayed
unchanged. The icon release preserves bundle/settings identity and changes no
recording, focus or delivery behavior. Matching web raster assets are saved
locally; this native-icon task does not claim a new public website deployment.

## 2026-09-30 — Link math tokens do not prove the user bubble renders them

Build 393's rainbow footer label passed the installed host's isolated user-message
tokenizer and KaTeX renderer, but Ethan's actual 01:13:49 screenshot displayed
both complete raw `$$\\textsf{\\color{...}...}$$` commands in the clickable label.
Treat this physical evidence as authoritative over parser-level acceptance.
Build-394 source restores literal `full prompt` while retaining both file targets,
the opening queued-message link, every authored word and inline angular markers.
The renamed native guard asserts the complete serialized footer contains no math
commands and retains both identical viewer targets. The interpretation guides
accept legacy styled labels as presentation only; the project procedure rejects
another delimiter substitution without actual bubble evidence.

The exact build-394 Mini test bundle passed all 520 tests in 19 suites after
`build-for-testing` completed; the earlier timed-out compilation and missing-bundle
fallback attempt are not passes. Canonical ready-bundle focused/full actions still
stalled without named execution, so the documented full-suite direct fallback
supplied the gate. The production fixture has zero generated math commands, two
identical decoded viewer targets, complete canonical bytes and inline angular
markers. The separate universal Release app was signed and installed after two
fresh passive idle audits, the real five-second warning and cooperative quit.
Deep/strict signing verified CDHash `be5a9e05f0bc25d99040cd3f37e02759c80bce94`,
outer Automation remained true, and the official VoiceInk executable was unchanged.
Build 393 remains recoverable in Release Rollbacks; no live draft test was opened
on Ethan's working Mac.

## 2026-09-30 — Angular context markers stay inline in the editable preview

Ethan rejected build 391's square-bracket context cues and forced Markdown hard
breaks after them. The photographed draft showed a selection marker on its own
row; the source confirmed an explicit two-space/newline join after every marker.
Build-393 source restores opening-only `<selection>` and `<screenshot>` markers
with inline-code delimiters, which preserve visible angle brackets in Markdown
without rendering XML as raw HTML. Join all preview words and markers with one
space; only the concise full-prompt footer begins another paragraph. Preserve
the queued-message opening link, every authored word, event order, clipboard-only
parity and full canonical metadata. This explicitly supersedes the earlier
marker-hard-break preference, not the file archive or destination routes.
The interpretation guide accepts both legacy presentation and the new layout.

The installed unified host's user-message link tokenizer escapes normal
`\(...\)` math delimiters inside Markdown link labels, even though the base
Markdown parser accepts them. Its actual user-message extension accepts
`$$...$$` as inline math there. The two-word full-prompt footer reuses the
existing fixed rainbow palette at a stable offset; only its label is styled,
not authored words or file targets. Inspect the real consumer, not just the
base parser, and distinguish parser evidence from physical bubble appearance.
This label experiment was subsequently rejected by Ethan's actual build-393
bubble screenshot; the newer entry above supersedes only that accent.

Build 393 passed all 520 tests in 19 suites on the Mini via the documented
full-suite fallback after canonical focused retries and the full test action
stalled without named execution. The production fixture passed the installed
Codex user-message parser and KaTeX renderer: no body hard breaks or raw HTML,
both links resolve to the same nonempty viewer, and its canonical bytes retain
the entire prompt plus the deliberate skill-reminder metadata. The separate
universal Release app was signed, transferred and installed after two passive
idle audits, the real five-second warning and cooperative quit. Its new PID
persisted, deep/strict signing verified with CDHash
`54ee76245f22718c15ef3a43530aee497e15e21e`, outer Automation remained present,
and the official VoiceInk executable was unchanged. Build 391 remains available
in Release Rollbacks. No live draft or recorder was opened on Ethan's working
Mac; the new bubble's physical appearance is not inferred from parser success.

## 2026-09-30 — An updated local Codex host can bypass the whole compact prompt

The installed local-Codex host updated in place to ChatGPT.app
26.928.20755/build 12246. `AgentFlowPromptPreview.supportsLocalFilePrompt`
accepted only the older 26.924.22138/11645 pair, so normal Primary delivery
saved its full canonical prompt but skipped the compact preview, including both
links. The resulting styled XML grew enough to trigger pasted-text attachments.
This was a presentation compatibility failure, not damaged settings or a failed
archive write. Build 391 accepts the exact new pair alongside the old pair;
cross-paired version/build values and other recipients remain rejected. It does
not broaden any Accessibility delivery allowlist or change Primary/Next routing.
The production-pipeline regression uses the actual installed recipient tuple,
requires the opening link and concise footer, retains every authored word across
interleaved markers, and keeps full metadata only in the archive. Its first run
exposed an incorrect contiguous-speech assertion: generated context markers
deliberately interrupt the words. Correcting that assertion retained the event
layout rather than erasing markers. The final Mini full-suite fallback passed
519 tests in 19 suites, including the new regression and Primary/Next/realtime
guards. Canonical focused retries and full attempts stalled without named test
execution; those attempts are not passes. The separate universal Release bundle
was signed with stable local signing and its outer entitlements retained.
Build 391 was installed after two fresh passive idle audits, the real five-second
warning, and cooperative termination of build 390. The launched process persisted;
its universal Release signature verified deep/strict with CDHash
`5a633d48766be03db104ceddce32137e3db0f217` and outer Automation retained. Build
390 remains recoverable under Release Rollbacks, and the official VoiceInk
executable checksum stayed unchanged. No recorder was opened for a live test on
Ethan's working Mac; actual new-host bubble appearance remains separately
unverified rather than inferred from the pipeline regression.

## 2026-09-30 — Continue an authorized install automatically at a safe idle boundary

Ethan does not want to confirm that each composing session has ended. Use a
bounded cheap passive watcher, then the real five-second warning and another
fresh check before cooperative quit. The installed app's all-session termination
veto closes the race where capture or typing starts after the passive check;
honor refusal without escalating to a signal. A hidden HUD alone is never proof
of idle. Build 390 was installed through this path: both passive audits passed,
cooperative termination completed, the universal signed candidate passed deep
and strict verification, and its new PID persisted after launch. The old build
386 remains in a recoverable rollback bundle, and the official VoiceInk executable
checksum was unchanged. The one-minute thread heartbeat was a continuation
fallback, not the few-second poller, and was paused after verified installation.
No live recorder test was started on Ethan's working Mac.

## 2026-09-29 — Paused Primary triple-click must be able to undo provisional Won't paste

The paused-state press coordinator committed clipboard-only finish on click two,
so click three could not resume that same capture. Unlike a recording-time double,
the paused double had no full third-press continuation. Keep click two provisional:
show Won't paste immediately, commit it only after the macOS multi-click interval,
and let a timely third press cancel that finish and resume microphone/WAV/realtime
capture without pasting. A late third press must honor the already-promised
clipboard finish, not reinterpret it as Resume. The source and regression tests
were updated in build-390 source. Xcode's focused and final runners compiled the
source but stalled before executing a named test; the documented Mini full-suite
fallback passed all 518 named tests in 19 suites from the final combined snapshot,
including the paused double/triple gesture and Primary/Next/realtime guards. That
snapshot also includes the approved plain editable Codex draft changes. The
universal signed build passed strict/deep verification after transfer, with the
stable local signing requirement and outer Automation entitlement retained.
Build 390 was subsequently installed and its new PID/signature verified on
2026-09-30 after the safe idle checks; the physical gesture still requires
separate verification. A prepared artifact is never permission to restart an
active user session.
Do not count build 389's earlier test pass as evidence for build 390.

## 2026-09-29 — Compact context markers need a visible Markdown break

A saved screenshot of a Codex bubble showed `<selection>` running directly into
the following speech. `AgentFlowPromptPreview.make` joined every word and context
marker with a single space, so repeated selection/screenshot captures could
become hard to scan. Keep each opening-only context marker at its capture-time
position, but append a Markdown hard line break before the next word or marker;
do not add a meaningless break after the final marker. This changes only the
human preview, not canonical XML, authored words, or the full-prompt link.
The Mini's final full-suite fallback passed 517 tests in 19 suites, including
both plain/rainbow consecutive-marker cases and the Primary/Next/realtime guards.
Xcode's canonical runner compiled but named zero tests before stalling; native
Codex bubble appearance and installed behavior still require a safe later check.

## 2026-09-29 — Telegram receives inline context, not a local prompt attachment

A build-386 Telegram screenshot showed the full plain speech/screenshot XML in
the sent chat bubble. The source confirms that `LiveContextPastePolicy` opts
Telegram into inline context, while `AgentFlowPromptPreview` reserves its short
saved-file link for audited local Codex hosts. No Telegram file attachment was
attempted; a `<local_screenshot path=.../>` is a path on Ethan's Mac, not image
data the remote bot can view. Styled-context Mode is a separate presentation
choice and cannot make a local file readable remotely. Do not replace the
inline full context with the Codex preview unless a self-contained Telegram
payload or a verified attachment route preserves the information the bot needs.

## 2026-09-29 — Point saved Agent Flow prompts at their interpretation skill

Ethan wants agents to pause before interpreting a dense Agent Flow timeline:
speech, typing, selection highlights and screenshots may be interleaved by
approximate capture time, and a highlight may point around the subject rather
than quote the exact requested action. Keep that substantive interpretation
guidance in `interpret-agent-flow-context`, not repeated in every prompt. The
canonical saved Markdown now begins with one short HTML comment naming the
skill; the viewer remains an event-only rendering and does not show a duplicate
instruction card. Test the saved bytes and viewer separation. A reminder in a
prompt improves discovery but cannot prove every receiving agent obeys it.
Build 388's first full fallback exposed archive tests that assumed the old
headerless bytes; those assertions now require the reminder followed by every
original UTF-8 byte. The final Mini fallback passed 516 named tests in 19
suites, including the new file/viewer guard and Primary, Next and realtime-HUD
guards. Xcode's canonical focused runner compiled but failed before executing
tests; do not count it as a pass. The separate signed universal Release
candidate passed deep/strict verification and is staged, not installed, until
Ethan confirms his current Agent Flow session has ended.

## 2026-09-29 — Recovered History needs an honest Codex copy surface

An interrupted recording's History row held the last live HUD speech draft and
the original WAV, but not the normal Codex-ready XML copy. Crash recovery does
not journal selections, screenshots, typed text or precise speech timing, so a
recovered row must not pretend those survived. Build-387 source derives a
copyable `<speech timing="unavailable">` block from the saved draft only,
under the recovered row in both History layouts; replay-only rows show no
fabricated Codex text. It leaves the original draft and audio untouched and
does not paste or submit. The Mini's full-suite release fallback named and
passed the recovery formatter and crash-journal guards among 515 tests; live
History appearance remains to be accepted after a safe install.

## 2026-09-29 — Queued Codex messages need the opening prompt link

The earlier footer-only cleanup made a queued message's full prompt
inaccessible from its visible first line. Ethan reversed that choice: keep the
one-character viewer link at the very start, on the same line as the first
words or marker, even though the footer points to the same viewer. The links
serve different moments, not duplicate source content. Preserve the reason in
the preview producer comment and the interpretation guide so a later dedupe
does not remove the queued affordance. The Mini's full-suite fallback passed
the queued-first-line and viewer-source tests; live queued rendering remains
unverified until a normal use session.

## 2026-09-29 — A hidden recorder is not permission to restart Agent Flow

During the build-386 install, a read-only Accessibility snapshot showed History
and no floating recorder, but Ethan was still speaking. A cooperative quit did
not stop the old PID, and a later TERM interrupted his session; crash recovery
retained the last live draft and WAV in History. The absence of a visible HUD is
not proof of session completion. Ethan's rule is to never stop or quit Agent Flow
mid-speech: wait until the current session ends, and ask him when passive state
cannot establish that safely. Keep a tested candidate pending rather than force
a restart. This release interruption was an agent error, not a recorder test.

## 2026-09-29 — One authored copy in each saved prompt timeline

The compact Codex bubble needs a readable opening, but carrying that same prose
into the canonical saved prompt duplicated its timed speech and typed events.
The HTML viewer then rendered the extra prose as “Your words” above the same
timeline. New canonical prompts omit the opening copy; their authored words
remain in the timed events and the chat bubble keeps its own preview. When
opening a legacy prompt, suppress its opening only if its normalized words
exactly match the speech/typed timeline; otherwise render those distinct words
as an ordinary Text event so an unmatched instruction is not lost. Archived
HTML files are immutable and will not be rewritten by a new build. A test
protects both the canonical output and legacy exact/unmatched cases. On the
Mini, Xcode compiled the build-386 test bundle but its test runners failed to
launch; the documented direct full-suite fallback ran and passed 514 tests in
19 suites. This is a file/viewer fix, not a change to direct-paste delivery.

## 2026-09-29 — Active typing chord returns to a simple finish toggle

Ethan explicitly reversed the earlier four-modifier refocus-on-shortcut request.
During an active recording or paused composition, both Command and both Option
must finish normally even if the floating input is unfocused. Shift plus that
chord still selects Won't paste; an idle unshifted chord still starts typing
with the microphone off and focuses its input. This correction does not remove
the independently requested focus return after a captured selection/screenshot.
The focused shortcut regression and the Mini's full build-385 unit suite
(513 named tests across 19 suites) passed. The separately built universal
Release app was signed with the same designated requirement as build 384,
transferred as an archive, verified locally, and installed/running as build
385. Physical shortcut acceptance remains unverified; no recorder was opened
on Ethan's Mac for testing.

## 2026-09-29 — HTML timeline should not carry a second full prompt

**Symptom:** Reading a saved prompt viewer as HTML consumed its rendered
sections and a collapsed duplicate Full source block; collapsing the block
changed only the display, not the bytes an agent would read.
**Root cause:** The viewer embedded `escape(source)` even though the adjacent
canonical Markdown was already durable and linked by early metadata and Source.
**Fix:** Commit `f3c2a81` removes the raw-source disclosure and unused CSS while
preserving the parsed timeline, metadata, screenshot images, canonical Markdown
and exact source pointer. Agents should read the Markdown once; old immutable
viewers may still contain the duplicate and should not be ingested wholesale.
**Guard:** The Mini's focused build-385 action named and passed 39 tests,
including source-link round-trip, escaped markup, screenshot embedding and
required Primary/Next delivery guards. The final Mini unit suite then passed
513 named tests across 19 suites, and signed build 385 was installed/running
on Ethan's Mac. Browser appearance remains unverified because Ethan asked to
stop local tests while using Agent Flow.
**Trigger:** Ethan asked to stop wasting agent tokens on the viewer's duplicated
Full source.

## 2026-09-29 — Recent screenshots belong to shortcut time, not watcher attachment

The per-session screenshot watcher used to baseline every existing filename when
it attached, so a native macOS screenshot saved just before the shortcut could
never enter the new session. Its folder enumeration also ran on MainActor during
startup. Commit `4ad5114` carries the start reservation's timestamp through to
capture and scans the configured screenshot folder on a utility task. A genuine
saved screenshot created within the preceding two seconds is included once,
anchored before the new speech; older files and ordinary images are excluded.
The Mini's 515 named build-384 tests passed, including the two-second and native
metadata boundary. Physical screenshot pickup remains unverified because Ethan's
live recorder was not opened for testing.

## 2026-09-29 — Learning entries belong above modern headings

The old `record.sh` searched for the first substring `(newest first)`, but a
newer section quoted that marker in prose before the historical marker. A new
entry was inserted into the middle of that paragraph. Insert immediately below
the document's `# Learnings` heading instead; keep the historical marker and
all existing entries in place. Test both a quoted marker and a legacy document
without modern headings before recording another lesson.

## 2026-09-29 — Typing chord refocus is not a finish or microphone action — SUPERSEDED

Ethan reversed this shortcut behavior later on 2026-09-29. Keep this entry as
historical evidence only; the current active-session chord must finish without
refocusing, as described above.

Ethan changed the four-modifier shortcut contract: during active recording or
paused composition, both Command and both Option keys refocus the floating input
if it does not own keyboard focus; only a focused input finishes normally. Shift
keeps the explicit clipboard-only Won't paste action, and idle starts remain
microphone-off. Check the active session's registered/preferred editors for a
visible key window and exact first responder, not merely the foreground app or
any RecorderTypingTextView from another session.

Consume a refocus request before cancelling Primary decisions or changing any
completion/destination intent. Reuse the bounded explicit focus request, prefer
the previously chosen visible mirror, and never fall through to paste on missing
editors, refused focus or retry expiry. Do not reuse microphone-off startup to
refocus an existing voice session. Finalization cancels pending focus work.

The Mini canonical focused runner passed 61 named tests, including real CGEvent
dispatch through the shared monitors and microphone-free AppKit/controller probes
for focused/unfocused recording and paused states, another control in the same
panel, another session, preferred mirrors, failed/missing editors and Shift.
These fixtures do not claim physical user-shortcut acceptance.

## 2026-09-29 — Won't paste has no recipient yet; authored words are not expendable preview

Build 381's clipboard test forced Codex as the foreground recipient. Its guard
missed the HUD/source-app case: the same completed session copied plain full
output when the recorder, VS Code, Chrome, Telegram or an unknown app was
frontmost. The user reported failure after 381 was installed; new Mini regressions
reproduced both that downgrade and the authored-text ellipsis on the 381 source.
The exact live gesture's foreground app was not recorded, so this establishes
the code defect, not retrospective live attribution.

Clipboard-only paste-mode completion now makes the saved prompt/preview without
consulting the current app. Preserve the resolved Mode's style preference, explicit
raw bypass, full History/archive, archive-failure full-text fallback, and no target,
lease, paste or send. Normal automatic paste still filters by its actual recipient.
Do not infer a manual paste's later recipient from the source app at finish or
add a clipboard watcher or multi-paste/attachment choreography.

Ethan also explicitly removed the authored preview budget: keep every speech/typed
word, long token and context-position marker inline, with one full-prompt footer.
Only detailed context/metadata lives exclusively in the archive. Host attachment
conversion can still happen for very large pastes; never silently shorten authored
words to avoid it. Build 382 commit `519b978` passed 50 focused and 512 full tests
through the canonical Mini runner, including isolated clipboard/archive round trips
and 2,000 words plus a 70,000-character token without ellipses.

## 2026-09-28 — Clipboard-only completion must share local-Codex presentation without delivering

Historical first fix, superseded by the recipient-independent correction above.
Ethan's Won't paste followed by manual Cmd-V produced full plain XML because the
clipboard-only pipeline branch returned before the normal route's presentation
and compact-preview formatter. Reuse that formatter and the already-resolved Mode
when finishing in local Codex's paste mode, after the complete canonical archive
has been saved. This changes clipboard content, not delivery ownership: no AX
target resolution, delivery lease, paste, Return, command/response action or
future manual-paste watcher is permitted. Raw/skip remains verbatim and other
recipients retain complete plain recovery text. Save/preview failure must copy
the entire canonical message rather than a broken link; History stays complete.

Implementation anchor `eda689a`; validated candidate `1e33ac2`. Paired production
pipeline regressions compare normal and clipboard-only serialized output for
typed-only/mixed speech and both style settings, allowing only unique file paths
and rainbow offsets to differ. They use a unique NSPasteboard plus real private
archive/viewer writes and readback, verify complete words/context/timestamps in
the archive and History, and cover raw, other recipients, command/response mode,
archive failure and an empty session preserving the previous clipboard. The
final canonical Mini runs executed 49 focused tests and all 511 release-boundary
tests. The first full-suite gate exposed an old source guard explicitly requiring
clipboard-only plain formatting, which was updated alongside the new contract.
These automated checks do not establish live host
rendering or change formatting based on an app chosen after completion.

## 2026-09-28 — A current promo must distinguish the public download

The refreshed 37.2-second Opus-authored promo shows typed input, a compact Codex
message and the linked prompt viewer, while the public binary remains v2.0.366.
Keep the site's explicit next-release distinction until a verified public binary
contains that workflow. A website update is not a native binary release.
Existing narration takes can be reused without new paid calls when the spoken
claims remain true: derive music, keystrokes, captions and scene timing from the
same timeline, and re-render changed UI details in the actual final MP4.
The footer-only link was checked in final frames and complete muted browser
playback; public HTML, CSS, JavaScript, MP4, poster and caption hashes match site
commit `9ac7078`. Audible subjective review was not performed.

## 2026-09-28 — One footer link replaces the opening prompt icon

Ethan removed the duplicate opening icon: new compact previews begin with the
authored words or first context marker, and link to the complete prompt only in
`Read the full prompt before answering.` Do not move the icon to the end of the
opening paragraph. An empty preview contains only that footer without leading
whitespace. This supersedes the older two-link/one-character-icon presentation
below, not its encoded-path, immutable archive or exact-source requirements.

Update production-pipeline expectations as well as formatter tests when changing
this prefix. Build 380's canonical Mini runner executed 39 focused tests and all
508 release-boundary tests, including typed-only delivery, single-link counting,
plain/coloured previews, empty previews and the Primary/Next route guards.

## 2026-09-28 — Minimal viewer copy must retain canonical source discovery

The prompt viewer needs only its small `Source` link, not a `For the agent`
heading or an explanatory paragraph. Keep the early `agent-flow-source` meta
reference and the complete canonical Markdown/XML file byte-for-byte intact.
Both bubble links still open the HTML viewer; consumers resolve its explicit
source reference and read that source to EOF. Existing archived viewers remain
immutable. Build 379 verifies the exact Source link and removed copy in the
production generator test, alongside canonical round-trip and delivery guards;
the canonical Mini runner executed 37 focused and 507 release-boundary tests.

## 2026-09-28 — Prompt viewer Close is a browser request, not a deletion

The viewer has a top-right Close button. Its only executable code is a fixed,
SHA-256 CSP-authorized click handler calling `window.close()` on its own tab.
No prompt text, source path, attributes or image data enter that script. If the
browser refuses, leave all content intact and expose a native-tab-close hint;
never hide the document, navigate away, send a global close shortcut or claim
that an unclosed tab closed. Existing saved viewers remain immutable.
Production HTML tests verify the exact permitted script/hash and escaped hostile
payloads. Isolated handler tests cover allowed/refused close without loading the
live browser; they do not prove Codex accepts page-initiated close. Local-file
browser automation was unavailable, so physical tab closure remains unverified.
The bubble footer is exactly `Read the full prompt before answering.`; both links
still use the same viewer, with the complete canonical source preserved.

## 2026-09-28 — Compact previews must not cap the canonical selection

The local-Codex bubble now interleaves rainbow authored words with opening-only
selection/screenshot markers in one paragraph. Budget the complete serialized
paste, including both encoded links, all LaTeX and the short reading instruction;
stop at the first omitted event rather than reordering a head/tail excerpt.
The canonical archive has no Agent Flow line/character selection cutoff. This
does not remove a source transport's earlier limit: the VS Code bridge still
caps its response at 8,192 UTF-16 units before Agent Flow receives it.

Generate the optional private HTML viewer from the canonical XML, not the lossy
bubble. Parse known top-level fragments, decode entities once, escape all HTML,
and keep malformed/unknown fragments visible. Reject DTDs and entity declarations;
never resolve external entities or execute selected markup. Build 377 supersedes
the link-only screenshot presentation at Ethan's request: embed bounded decoded
local raster previews, with data-only image CSP, no remote fetches, and the original
path plus an explicit unavailable notice when decoding or resource limits prevent
a preview. Both visible bubble links use the HTML companion; the agent follows
its early `agent-flow-source` metadata or visible source link to the full Markdown.
Metadata and the complete original source remain available
in disclosures. Viewer failure must not invalidate the durable plain prompt.
Focused production tests preserve a 5,000-line Unicode selection, all metadata,
source bytes, safe screenshot links and unknown text; presentation limits remain
independent. These tests do not prove the host opens an HTML link in its own panel.

## 2026-09-28 — GPT Live does not expose delayed-word audio timestamps

The current official realtime-transcription guide explicitly says `gpt-live-transcribe`
does not return word timestamps and does not support server/semantic VAD. Its delta
and completion schemas carry item identity and text, not word/audio offsets. The
production adapter reads those text events; capture placement still uses cumulative
recognized word counts. Recording start plus callback arrival cannot recover when
each word was spoken, and `xhigh` delay is not a fixed duration to subtract.

Keep `timing="approximate"` (or the broader `session_window` fallback) truthful.
Audio-aligned interleaving would need a separately validated local alignment step
or a compatible timestamp-producing provider; do not silently change provider,
add another paid transcription, or fabricate timestamps. Source checked:
https://developers.openai.com/api/docs/guides/realtime-transcription on 2026-09-28.

## 2026-09-28 — A rendered file link is not proof of its native target

Build 374 saved the full prompt correctly, but its `<absolute path>` Markdown
destination reached the installed host's native file-reference scanner with both
angle brackets intact. VS Code's backup URI and EditorConfig log identify a new
untitled buffer under the working directory with those literal characters; the
actual owner-only archive still contained the complete 1,276-byte request/context.
Marked stripped the delimiters in its href, so the previous renderer-only test
passed while the native scanner reparsed the raw Markdown into the wrong path.

Emit a percent-encoded absolute path without angle delimiters or a URI scheme.
Validate both the Markdown lexer and the shipped native scanner/unescaper/path
resolver against the same production preview, then read the resolved real file
and compare every byte. Cover spaces, Unicode, parentheses, brackets, percent,
hash and question-mark characters. Keep the one-character icon and opening text
in one paragraph with one intervening space. Preserve existing archives and
History; an empty editor is not evidence that the stored prompt is empty.

## 2026-09-28 — Accepted context must not lose an engaged typing-focus request

The old one-turn return discarded requests while a mouse button was held, before
the editor mounted, or when makeKey/makeFirstResponder had not actually acquired
keyboard ownership. An initial highlight could also replace pending startup focus
with a return to a nil preferred editor. These are verified source-level failure
paths, not proof that every reported selection miss has the same cause.

Coalesce each accepted-context return into one cancellable, bounded two-second
request. Wait for mouse release, preserve pending explicit startup focus, verify
both key-window and first-responder ownership, and stop on success, finish,
explicit disable or expiry. Never add an idle focus watcher or activate another
app. Log only outcome/attempt counts, never typed text or source content.
Ethan removed Unfocus; remove its editor-width gutter as well, keeping measurement
and rendered width aligned. Leaving to select text does not disarm typing mode.
Voice-only sessions still do not opt themselves in.

## 2026-09-28 — Selection fallbacks must keep text and bounds from one representation

Build 372's persisted Codex failures included repeated `elsewhere` rejections as
well as empty selections, despite Accessibility trust and an unexhausted budget.
The watcher/reader source had not changed since the accepted build 361; those
logs alone do not identify a host regression or prove one universal root cause.
Source inspection found two independent reader defects: nonempty AXSelectedText
prevented trying alternate range/marker text after geometry rejected it, and
selectionBounds preferred web-marker bounds even for integer-range text.

Keep each range token's text and geometry together, correlate direct selected
text before borrowing range bounds, and try other representations when one is
stale. A geometry-proven candidate wins over a foreground bounds-less fallback;
background reads still need exact gesture geometry. Cache representations only
inside one bounded attempt, not across gestures/chats. No idle polling, clipboard
mutation, private host API or focus change is needed. The focused Mini gate passed
all 37 selection/watcher/route guards, including stale-accessor and all-stale
rejection fixtures; physical acceptance remains separate from these tests.

## 2026-09-28 — Compact bubbles need a separate durable prompt, not lossy History

The user explicitly replaced intermittent attachment splitting with a full-prompt
file link, then requested a one-character link first and a compact coloured preview.
Keep canonical full content separate from the reader preview: available timestamps,
source/task fields, whitespace and captured excerpts must survive in the file and
full recovery payload. The 8,000-character capture cap is independent of preview
length. A 4,000-UTF-16 bubble budget includes colour markup, links and the explicit
reading instruction, not just visible prose. A local path is not a cloud upload.
Persist before publishing the link; use private directories, exclusive-created
0600 files, descriptor-based checks and fsync. Never auto-delete archives as part
of history/audio retention. One ordinary Primary paste restores its structural
boundary; raw/skip, clipboard-only, Next Mode ownership and queued Return rules
remain independent. Native execution and installed acceptance are separate gates.

## 2026-09-28 — Delivery recovery Copy must retain the payload, not the warning

NotificationManager's default error Copy intentionally copied the diagnostic title.
The long-message recovery path reused it without supplying the failed message, so
Copy returned the warning instead of recoverable text. Bind an immutable, complete
per-session copy payload on every prepare/attachment/opening/submit failure. The
button and title context menu must use the same payload; unrelated diagnostic
notifications retain their existing title-copy behavior. Explicit Copy writes a
fresh clipboard state so a pending automatic restoration cannot overwrite it.

The first live two-part attempt logged `attachmentUnconfirmed` after the five-second
receipt deadline. This proves where delivery stopped, not which AX condition failed.
Source inspection separately found that requiring each removal control to have a
unique one-card ancestor rejects flattened multi-card containers. Read the bounded
single-editor subtree once, count semantic ready/remove controls without counting
button labels twice, and require ALL its cards ready before accepting the new one.
Never use an old ready card as proof of a new pending card. Preserve exact old-card,
editor, focus and clipboard identities. Persist fixed refusal reasons/counts at
notice level; transient info-only logs were unavailable after the failed attempt.
No chat titles, contents, arbitrary AX labels or keystrokes belong in these receipts.

## 2026-09-28 — Two-part Codex delivery needs one clipboard transaction and real receipts

The installed 26.924.22138/11645 composer converts a paste of at least 5,000
UTF-16 units into a pending pasted-text card. Its completed card exposes
`Show in text field` or `Pasted text`; the pending state says `Adding pasted text…`.
These labels and the threshold are offline bundle evidence, not a guarantee that
every host version exposes the same Accessibility tree. Keep that adapter pinned,
bounded, passive and fail-closed. Do not interpret a posted Cmd-V as a ready file.

Ethan explicitly requested a short authored opening beside the full attachment,
in the same draft. Keep every byte in the attachment; only the duplicate opening
has a separate 3,000-unit presentation budget. Extract it from authored source
parts before XML/LaTeX formatting, not from selected quotes or parsing rendered
markup. Small/raw/Next delivery remains on its existing path. The long foreground
Codex exception never activates a target or repairs focus and never retries a
partly changed draft. Check the original editor text/range and existing cards,
then the completed attachment and inserted opening, before one optional submit.

Two independent CursorPaster sessions race their delayed restores. Hold one FIFO
clipboard transaction across both payloads/receipts, snapshot the original rich
clipboard only after acquiring it, inherit a still-owned predecessor's pending
original snapshot, and never restore over an external copy. With restoration off,
leave the complete result on the clipboard, not the shortened opening. The first
focused gate passed 29 named tests covering the production clipboard lifecycle,
sequence failure boundaries, first/latest typed edits, and Primary/Next/queue/HUD
guards. Physical Codex acceptance remains a separate receipt.

## 2026-09-28 — Transcript dragging must preserve its scroll document and editor

The read-only preview can share the control bar's explicit nonactivating drag
surface, but place it inside the scroll document and forward wheel events to its
enclosing scroll view. An overlay outside the scroll view can swallow scrolling.
Keep a small movement threshold so a click still requests typing focus, and do
not cover the actual NSTextView or its controls: dragging there selects text.
Do not restore the hosting view's global mouseDownCanMoveWindow flag, which
previously swallowed Stop/Mic/editor clicks under scaled hit testing.

## 2026-09-28 — Wider context uses one scale-aware viewport budget

The live recorder card now uses a 1,100-point preferred width and a quarter of
each display's usable height. Convert screen dimensions to unscaled layout
coordinates before measuring text; subtract the card's controls and divider
before allocating preview/editor scroll space. Share that exact width and height
budget between the SwiftUI card, transparent host and notification reservation.
The saved HUD scale and 18-point font remain unchanged. Older in-flight sessions
remain separate compact cards above/below the active bar, not discarded content.

## 2026-09-28 — Explicit typing submit is a per-session key intent, not an exact route

The floating editor's Command+Enter must be handled by the focused NSTextView's
key-equivalent path as well as keyDown, flushing the text binding before finish.
Do not install another global shortcut or route it through a saved Codex input.
The one-shot key belongs to the session's completion policy and overrides only
Primary's configured auto-send; physical Next retargets keep their atomic Mode,
and raw/skip, clipboard-only completion and FIFO safety remain stronger guards.
Since microphone-off typing starts before Core Audio is ready, an early submit
must wait on that same startup transition rather than call the startup-cancel
branch of toggleRecord. Repeats, cancelled sessions and later sessions cannot
inherit the request.

Offline inspection of ChatGPT.app 26.924.22138 build 11645's composer handler
confirms Command+Enter selects `steer` for a running local chat when Enter-to-send
and queued follow-ups are configured; `steer` resolves to `send-now`. This is a
version/settings-scoped host behaviour, not a private API contract or proof of
physical end-to-end submission. Do not change Codex preferences or add AX/private
IPC submission to enforce it.

## 2026-09-28 — Typing focus must not wait for an audio handshake

The four-key typing shortcut previously requested focus only after
`recorder.startRecording` returned, although its session starts microphone-off.
The HUD also withheld the editor during `.starting`. Explicit keyboard startup
must expose the editor and arm its per-session focus after selection capture
attaches but before that await; ordinary voice startup remains non-focusing.
Keep microphone controls disabled until capture startup settles, and retain
typed text in History if audio startup fails. These are source-level findings;
the release receipt separately records test and installed acceptance evidence.

Ethan restored focus return after accepted highlights/screenshots on 2026-09-28.
The earlier default-off experiment below is superseded: an absent preference now
enables return after explicit typing opt-in, while an explicit false still opts
out. Unfocus/finish disarm it and speech-only sessions never opt themselves in.

The build-368 canonical Mini focused gate passed 58 named tests across three
suites, and its full unit gate passed 462 across 18. An independent AppKit fixture
compiled the production `RecorderTypedInput.swift` and used the same nonactivating
panel key policy to prove actual key-window/first-responder acquisition for a
request made before editor mounting, return after selection/screenshot callbacks, and disarming after
Unfocus. This does not prove the physical watcher-to-focus path in every source app.
The generic UI-test target timed out enabling automation; exclude that unrelated
target when running the full unit gate, and never report it as a manual UI pass.

## 2026-09-28 — Readable context previews do not require an outer XML envelope

Ethan requested removal of the recurring `agent_flow_context` wrapper. The readable
authored opening can precede the unchanged speech/typing/reference timeline directly,
with a real paragraph boundary. Duplicate-preview interpretation belongs in the
Agent Flow interpretation skill; preserve unmatched leading prose as additional user
text and continue accepting historical wrapped messages. Do not remove inner tags,
source attributes, timestamps, fixed section colours, italic metadata or screenshot
links merely to remove the outer envelope. The canonical Mini focused run executed
all 65 tests in the presentation and typed-input suites; budget fallback and exact
styled-to-plain reconstruction remained covered. This is formatter evidence, not
proof of the physical pasted-bubble appearance.

## 2026-09-28 — A paste-event limit is not a same-draft attachment limit

Read-only inspection of ChatGPT.app 26.924.22138 (build 11645) confirms that the
Codex composer compares the larger of plain-text and converted-Markdown lengths
against 5,000 JavaScript UTF-16 units for each paste event. This is neither an
accumulated draft-size limit nor Agent Flow's separate 64,000-unit presentation
budget. Keep those three boundaries distinct, including emoji and LaTeX expansion.

The same handler processes non-image files before text, so one clipboard event
cannot both insert the opening prose and attach its context file. This does not
prevent one draft from containing prose and files added through separate actions.
The host also tracks pending attachments and waits for upload completion in its
dictation path; posting paste and waiting a fixed interval is not proof of readiness.

A hybrid delivery therefore needs proven existing-draft attachment support,
bounded target/readiness checks, complete retained source content and one final
submission only after both parts are accepted. Preserve existing attachments and
the file until ingestion. App-server `turn/start` is not an existing-composer API.
Source inspection establishes these constraints, not physical attachment acceptance;
the latter still requires a disposable composer test. Do not bypass a Computer Use
refusal or silently weaken Primary's current-input and the two Next route contracts.

A later isolated Mini fixture executed this host's exact, unmodified `handlePaste`
method with injected editor/clipboard services. Sixteen named checks passed: the
4,999/5,000/5,001 boundaries, surrogate pairs, combining marks, trailing space,
literal/plain modes, Markdown expansion, mixed-file priority, event cancellation,
unconsumed conversion, existing-draft independence and exact XML/LaTeX retention.
Literal/Shift-paste is not a workaround: the large-paste decision precedes that
branch. The fixture proves handler decisions only, not native clipboard timing,
attachment writes/readiness or live submission.

Ordinary large-text paste is itself an existing-draft attachment mechanism when
the host's pasted-text feature handler is enabled; the visible attachment chips
are evidence of that mechanism, not evidence that a new external attachment API
is required. A bounded opening followed by the complete long payload can therefore
take different branches in two paste events. That is a design candidate, not a
shipped exception to Primary's one-paste contract or a readiness guarantee.

Do not compose two `CursorPaster.startPasteAtCursor` sessions to implement it:
the current coordinator releases after 150 ms, while clipboard restoration waits
at least 250 ms. A later session can snapshot the previous payload and restore
that instead of the user's original clipboard. Any approved multi-paste route
needs one clipboard transaction, one guarded restore, cancellation/target guards
and independent proof of attachment readiness before optional Return.

## 2026-09-27 — A character-count shortcut can jump the HUD to full height

The build-364 screenshot of a long dictation shows a near-screen-height recorder
with substantial blank space below its preview. The same sizing code remains in
build 365: both `MiniRecorderLayoutMetrics.transcriptHeight` and `typingHeight`
return their maximum immediately above 3,000 characters, instead of measuring.
The assumption that this count fills every normal display is false for the shared
688pt width, 18pt font and scaled display-height cap.

A non-recording AppKit measurement on the Mini, using the production font, 656pt
preview content width and a 1450pt cap, measured the same 919pt for 2,999, 3,000 and
3,001 synthetic characters. The current branch instead selects 1450pt at 3,001.
This establishes a deterministic sizing discontinuity matching the reported jump;
it is not a live recorder reproduction or a new installed fix. No microphone,
shortcut, focus or recording state was changed during diagnosis.

Repair must preserve content-driven growth up to the screen-safe bound, then
scrolling, rather than restore the rejected fixed-height HUD. Test both speech and
typing at the count boundary across widths/scales and keep measurement bounded by
actual layout geometry, not an assumed universal character count.

Build 366 replaces both count shortcuts with one height-bounded TextKit layout.
The visible glyph range determines whether the current display's cap is truly
reached; an extra character alone cannot expand the host. The regression checks
speech and typing on both sides of 3,000 characters at two widths and two caps,
and verifies much longer text saturates without unbounded layout. On the exact
candidate, the Mini's canonical focused runs named and passed the two sizing
tests and 45 HUD/typing/Primary/Next guards. A live long-dictation visual check
on Ethan's display remains distinct from these automated results.

The build-366 full Mini run reported 460 passing tests in 18 suites. The
release script's former anchored pass-line count missed four Swift Testing
parameterized summaries because those lines carry an invisible prefix and the
cases are reported through one named function. Count ordinary named passes plus
those named parameterized summaries, and still require agreement with the
canonical run total; zero-test or compilation-only success remains invalid.

## 2026-09-27 — Compact metadata needs a boundary between section types

Keep adjacent XML metadata compact only within consecutive sections of the same
type/colour. Insert one blank-line gap when the fixed section colour changes,
including the outer envelope; otherwise a cyan selection's closing tag visually
touches the following silver speech tag. Preserve payload whitespace and existing
standalone screenshot Markdown references. Do not change capture or delivery to
repair this presentation-only issue.

XML character data may contain literal apostrophes and quotation marks. Escape
those in attributes, but leave them readable in speech, typing and selection text;
continue escaping ampersands/angle brackets and rejecting XML-forbidden controls.
A quoted literal `&apos;` must remain literal after one XML decode, not become an
apostrophe through double decoding. Use a valid UUID in thread-title fixtures so
the production identity guard actually includes the attribute under test.

Build 365's exact source passed 40 focused tests and all 459 release tests across
18 suites through the canonical Xcode action on the Mini. Two new regression tests
cover matching/different section boundaries and XML quote round trips. A disposable
browser fixture using production serialized messages and the installed Codex host's
Markdown lexer visibly rendered the gaps, upright apostrophes and italic metadata;
this does not establish a manually verified live sent Codex bubble.

## 2026-09-27 — History presentation must not rewrite stored context

History list rows need a plain authored preview, while expanded messages can render
Agent Flow's emitted colour and italic wrappers natively. Keep this a read-only
presentation layer: Copy retains the exact stored payload, no history migration
runs, and the separate plain `Live draft at exit` recovery text remains intact.
Recognize only the producer's exact formula grammar and escape set; malformed or
unknown TeX stays literal. Do not evaluate arbitrary TeX, create a web renderer,
or read screenshot paths merely because a history record contains them. Remove
only producer-inserted zero-width boundaries between valid formula chunks.

Seven regression tests cover current/legacy wrappers, exact escapes, malformed
input, copy preservation and native colour/italic attributes. A disposable native
fixture using the actual production History view visually confirmed plain list
text and coloured, italic-metadata expanded content without opening the recorder.

## 2026-09-27 — Short speech needs a real fallback window, not invented alignment

A short recording can finish before any live transcript callback arrives. Its
final words then have no live timing marker even though the session has real
creation and capture-finish dates. Freeze capture finish once, and only for a new
audio-bearing session without live markers supply those original bounds as
`timing="session_window"`. This is a broad composing-session window, potentially
including silence, typing or muted time, not word timestamps or exact audio bounds.
Existing live markers keep `timing="approximate"` and their original dates; typing
alone never creates a speech marker. Preserve the frozen window in retry state,
never replace it with network-completion or retry dates. Imported or historical
text with no known window still uses `timing="unavailable"` without invented dates.

Four timing regressions plus the mandatory Primary/Next/HUD guards passed in a
serial canonical focused run. The exact build-364 source then passed all 457 tests
across 18 suites through Xcode's normal full test action. In mixed stdout, app logs
or zero-width prefixes can precede a complete Swift Testing result: count complete
named success records, including parameterized test names, not only lines beginning
with the success glyph. Keep the raw log and require the successful action summary.

## 2026-09-27 — Italic metadata must preserve payload and whole-message rendering

The compact styled timeline renders every actual XML tag and attribute in
`\textit` inside its existing fixed section colour; payload text stays upright.
Only adjacent metadata boundaries are compacted. Preserve exact source whitespace
inside selection text, separate screenshot Markdown references from math, and keep
the rainbow duplicate opening in its own paragraph. The styled outer context
envelope avoids the raw-HTML parser boundary described below; historical plain
envelopes still require the documented blank-line boundary. Never infer that an
isolated formula rendering proves the complete pasted message will render.

Verification used the installed Codex host's actual Markdown lexer and math
extension for eight complete production fixtures, with 221 formulas and no KaTeX
errors, plus a synthetic visual preview. Exact-text round trips, upright payload,
italic tags, adjacent-tag compaction and complete plain fallback remain regression
guards. This is not a claim that a live sent Codex bubble was manually verified.

Ordinary main-window opening defaults to History, including reopening an existing
window. Explicit destinations such as Settings, models and file transcription
must still override that default; centralize the default in the navigation policy
rather than changing every menu action into an unconditional History redirect.

## 2026-09-27 — Compact timing changes the representation, not the clock

Context timestamps use locale-independent Unix seconds with three decimal places
from build 362. This retains millisecond precision while shortening each current
date by ten characters compared with the previous ISO 8601 value. Speech groups
are now `<speech>`; typing remains `<typed_text>`. The interpretation skill accepts
both the new representation and historical ISO dates, tag names and attributes.
Never interpret decimal Unix seconds as an integer millisecond count or promote
transcript callback timing into exact audio alignment. Keep the five-second run
boundary and all selection/screenshot event times unchanged.

Ethan's build-361 messages confirmed chat-switch selection and fixed section
colours worked in his normal session. That is physical acceptance of the reported
case, not proof that every Accessibility surface is reliable. Keep the bounded
selection mechanism unchanged while adjusting presentation. Brighter speech and
typing silver does not change the rainbow opening, cyan selections or magenta
screenshots. Formatting still adds bytes; shortening metadata must not silently
truncate words or context to satisfy a receiving app's paste-attachment threshold.

## 2026-09-27 — Global monitor CGEvent recipients are not selection sources

Builds 358–360 preferred `NSEvent.cgEvent`'s target PID. Live failure logs named
Agent Flow's own bundle as the selection source, so this routing was rejected.
Restore the frontmost PID and Cocoa pointer sampled synchronously inside AppKit's
monitor callback, exclude the recorder PID at both watcher and capture boundaries,
and keep the no-extra-actor-hop improvement. Do not infer the source app from a
reconstructed CGEvent. Event timestamp chronology is independent of source routing.
The geometry conversion was reverted conservatively, not proven faulty by the logs.

For the separate first-highlight-after-Codex-chat-switch miss, one additional
700 ms failure-only retry follows the existing 150/350 ms retries. Each attempt
creates a fresh AX probe, remains window/gesture-bound, and is canceled by a new
mouse-down or stop. No idle polling or extra delay follows a successful read.
Persist only failure counts (missing gesture, empty hit tests, unverifiable bounds,
cannot-complete AX messages and exhausted budget), never selected text or titles.
This is bounded hardening, not proof of the still-unobserved chat-switch cause.

## 2026-09-27 — Whole-message XML envelopes can suppress math rendering

Ethan's build-359 message screenshot showed the rainbow authored opening rendered
but literal LaTeX inside `<agent_flow_context>`. Earlier verification rendered the
individual production formulas, not their Markdown/XML envelope, so it did not
prove the complete message worked. Build 360 temporarily made XML plain. Ethan
then clarified that XML should retain fixed colours by section type, while only
the authored opening is rainbow. The installed Codex host's actual Marked lexer
and math extension reproduce the failure: a single newline after the opening
context tag keeps the following formula inside raw HTML; a blank line ends that
block and recognizes the formula as math. Preserve the two-newline boundary.
Test the actual whole-message boundary and preserve source whitespace inside
selection `<text>` when adding blank lines around its enclosing metadata.

## 2026-09-27 — Signing can fail after a successful build on a nearly-full volume

The build-359 universal Release completed, but outer local signing reported an
internal Code Signing error with only 132 MiB free on the release volume. After
verifying no compiler remained active, removing only that completed build's
712 MiB `Build/Intermediates.noindex` directory made the unchanged signing step
succeed. Preserve Products, test/build logs, signed apps and rollback copies;
compiler intermediates are regenerable. A successful compile is not evidence
that enough working space remains for signing, archive creation or notarization.

## 2026-09-27 — Search both modern and historical learning-entry formats

The keyword helper previously began parsing only after `(newest first)` and ignored
all newer `##`-headed entries above that historical marker. A rainbow lookup returned
no matches despite the exact word in the current entry. The helper now searches
both formats, retains literal case-insensitive matching and includes rejected
approaches. Three offline regression cases cover mixed layouts, the final heading
at EOF, and literal punctuation with no match. A no-match result from the old helper
was not proof that no project learning existed; `rg` remained the reliable cross-check.

## 2026-09-27 — Authored rainbow and silver XML share the presentation budget

Build 359 generates the authored opening locally with the exact 24-colour
response-preferences palette, advancing once per whitespace-delimited word. It
reserves one starting offset only at final styled AI output, using the existing
separate `.lock` plus atomic counter-replacement protocol. The lock is nonblocking;
an unavailable or malformed shared counter falls back to app-local state, never a
helper process, model call, reset of shared state, or a delayed paste. Untimed,
raw/skip, ordinary-app and live-HUD paths do not reserve an offset.

Speech XML uses cool silver and typing XML warmer silver; selection cyan and
screenshot magenta retain their meaning. Rainbow opening, timeline styling and
screenshot links share one 64,000-UTF-16 presentation budget. When expansion does
not fit, retain complete plain text/XML rather than clipping authored words or
source context. The marked opening is still a duplicate, not another instruction.
Whitespace may collapse in its per-word presentation; the timeline is authoritative.

The Mini's exact build-359 native commit passed 439 named tests in 17 suites using
the documented full-suite fallback after canonical TestManager actions stalled.
Production Swift fixtures rendered 248 formulas in the installed host's KaTeX
without errors or over-wide boxes at a 231px column. Visual inspection confirmed
the dark-theme hierarchy; fixed pastel/silver colours are faint on light backgrounds.
This fixture is not a live Codex paste or queued-row rendering receipt: a queue
that does not render math may expose the LaTeX even though the sent bubble renders it.

## 2026-09-27 — Selection edges and committed text must survive delayed metadata

Historical diagnosis, partially superseded by the CGEvent-recipient lesson above:
the old watcher sampled `NSEvent.mouseLocation` when queued callbacks ran, not the
location stored in each event. If the main thread was busy until after mouse-up,
both samples could be identical and a real drag became an ordinary click. The
attempted correction used the event's location, timestamp and recipient PID;
its PID preference is now rejected and geometry reverted. AppKit documents monitor handlers
as main-thread callbacks, so an extra MainActor task hop is unnecessary.
Official reference: https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/MonitoringEvents/MonitoringEvents.html

Attach per-session capture at committed start, before awaiting microphone startup
or explicitly focusing the typing editor. Accept references during `.starting`,
freeze the speech anchor at the gesture, and insert an initial pre-speech highlight
before timing/typing markers even if its read finishes later. With no mouse history,
a one-shot focused-selection read must not invent gesture geometry from the current
pointer location. The lifetime watcher remains text-free and event-driven.

Selection reads are not paste destinations. A background AX read can remain valid
when its original visible window ID, process and bounds still match and the actual
selected range overlaps the gesture. Without that evidence, fail closed; browser
scripting and editor-bridge paths retain their separately verified focus checks.
Do not activate the source or poll several apps to work around missing proof.

Optional Codex task-label scans formerly performed bounded file reads/parsing on
the main actor, and a new click could cancel already-read text while those labels
were pending. Run scans on one serial worker and commit the proven text first.
Later metadata may update only that capture's source labels, not its text, timing
or position. Cancellation after capture can omit labels but must not erase the
highlight. These source-confirmed mechanisms explain possible misses; they do not
prove which mechanism caused an uncorrelated user-reported miss.

The Mini's build-358 release gate executed 433 named tests in 16 suites, including
delayed event geometry, startup attachment, background window/range policy and
metadata retention. Canonical test actions stalled before named execution; the
documented full-suite direct fallback passed. Mocked AX geometry is not physical
background-app acceptance, and no recorder was opened on Ethan's working Mac.

## 2026-09-27 — Restore HUD dragging without undoing scaled control hit-testing

The control hosting view deliberately returns false from `mouseDownCanMoveWindow`
so Stop/Mic/editor clicks are not swallowed as window drags. Restoring that flag
globally would revive the control regression. Instead, blank control-bar space and
the waveform use a dedicated nonactivating drag view, and later height changes keep
a user-dragged panel's origin. The Mini's real AppKit event fixture verified movement
at 0.5, 0.85 and 1.0 scale, no Stop action, and unchanged key window; existing scaled
button fixtures passed too. Physical dragging on the installed user's Mac is a
separate acceptance check, not implied by this fixture.

## 2026-09-27 — Readable queue previews are a marked duplicate, not new instructions

AI-context output can start with the authored speech/typing alone so chat queues
show readable text. Follow it with `<agent_flow_context preview="authored_text_above">`
around the full interleaved timeline. Do not include selected quotes or screenshot
paths in that opening preview. The interpretation skill treats the opening as a
duplicate display copy and the marked timeline as authoritative, while unmarked
leading prose remains part of the user's request. Plain-app paste keeps its old
format; this presentation must not change Primary/Next destination ownership.

## 2026-09-27 — Final transcript growth can escape the speech timing wrapper

`LiveSelectionReference.interleaving` wraps speech only when a stored timing
boundary's cumulative word count reaches the emitted slice's word count. Those
boundaries are created from live partials, while the pipeline interleaves the
finished, potentially revised or enhanced text. If the final word count grows
beyond the last boundary, `timedSpeech` returns the trailing slice as bare prose.
The words are retained, but their XML grouping is inconsistent. The existing
`timingGroupsSpeechTypingAndSelectionWithoutChangingPlainPaste` test renders the
same partial transcript it captured; it does not cover a longer final result.
This was a source-confirmed edge case, not proof that every bare word in a user
message came from it. Build 358 source groups the final revised tail with the last
observed range; without callback timing it uses `timing="unavailable"`, never
manufactured dates. Speech and typing use `start_at`/`end_at`; speech explicitly
declares `timing="approximate"`, and the skill accepts legacy attribute names.

## 2026-09-27 — Verify Telegram's installed selection classes, not only old source

The public TelegramSwift master used below (`579cebb`) is dated July 2025 and
does not match the installed 12.10/282987 release. Treat it as architectural
evidence, not an exact-build receipt. An independent Opus 5.5 investigation
confirmed that source `TextView` inherits the non-accessible `View` implementation;
its whole-text `accessibilityLabel` method does not prove the label is reachable.

Read-only inspection of the installed arm64 executable verified that TGUIKit
`View.accessibilityParent` returns nil and `isAccessibilityElement` returns false.
Its `TextView` method table includes `accessibilityLabel` and Copy, but no
selected-text accessor or override of that accessibility opt-out. `SelectManager`
exposes Copy and responder lifecycle methods, not an Accessibility selection API.
The app declares no scripting definition, AppleScript enablement, or NSServices;
the absence of NSServices alone does not rule out consuming Services. The source's
Services hooks belong to the composer, not these message-selection classes.

Computer Use can inspect the Edit menu, including Copy, while a message-word
double-click returns `AXError.notImplemented`; no real highlight was established
by that action. An enabled Copy menu is not a read-only text accessor. Do not
bypass a failed Computer Use action with injected events or claim that this
diagnostic exhausts every possible future Telegram implementation.

Exact alternatives remain separate choices: an attended Telegram Web/Chrome
selection test using the existing DOM path; an explicitly approved user-Copy
capture boundary; or a Telegram-side change exposing the range. None was
implemented or accepted here. OCR remains excluded by Ethan's choice, and no
clipboard read/write, client replacement, recorder opening, or permission change
was performed in this recheck.

## 2026-09-27 — Telegram message selection is distinct from composer delivery

The native Telegram 12.10/282987 app exposed its window and menus but no readable
message-selection control in the inspected Accessibility tree. Its open-source
`TextView` is a custom control whose selected range is internal; its accessibility
label returns the whole text, not the selected substring. At TelegramSwift commit
`579cebbf0c01fd41b712eff3647fa7f69db9665d`, TGUIKit `View` also returns no
accessibility parent and reports that it is not an accessibility element.
The Copy path writes the general pasteboard; it is not a passive selection API.
Sources: `packages/TGUIKit/Sources/View.swift`, `TextView.swift`, and
`Telegram-Mac/ChatSelectText.swift` in the upstream TelegramSwift repository.

Ethan chose exact text only and screenshots instead of an OCR fallback. Do not
infer support for reading highlighted messages from the older pinned Telegram
composer-delivery tests, and do not present whole-message text as the exact
highlight. The attempted Computer Use drag returned `AXError.notImplemented`,
so that attempt does not prove a real highlight was exercised or captured.

## 2026-09-27 — Explicit typing focus is separate from automatic context refocus

Ethan asked to disable the automatic return to the recorder editor after a
selection or screenshot, while preserving click-to-type and typing-shortcut
focus. `VIPPAutomaticTypingFocusReturnEnabled` defaults to false when unset.
Keep the per-session typing opt-in and finish cleanup independent of that flag;
both the context callback and its queued focus boundary must check the flag.
An explicit initial-focus request is not an automatic return and remains allowed.
Hide Unfocus while automatic return is disabled, but retain the opt-in control's
scaled-click regression coverage with an explicitly enabled test fixture.

## 2026-09-27 — Shared shortcut monitors must not consume unowned chords

Ethan subsequently chose **both Command and both Option keys together** because
both Command alone belongs to another shortcut. Commit `d4ebd31` replaces the
old chord, requires all four physical-side bits, and passes the old chord through.
`typingToggleRequiresAllFourPhysicalKeysInEveryOrder` covers all 24 press orders;
`typingChordFinishesThroughVisiblePanelAndModeMonitors` retains the routing guard
below for this final four-key chord. No Karabiner remapping is required.

Build 355's both-Command handler passed its direct callback test, but Ethan's
physical chord still started without finishing. `CGGetEventTapList` showed two
enabled taps belonging to Agent Flow once its panel was visible. The shared
`ShortcutMonitor` recognized and consumed both Command keys unconditionally;
`RecorderPanelShortcutManager` installs a newer head-insert tap without the
`onTypingStart` callback, so it swallowed Finish before the recording listener.
Mode shortcut monitors had the same latent interception path.

Commit `317d532` requires that callback before recognizing or consuming this
reserved chord. Non-owner monitors pass it unchanged; the recording owner still
dispatches once and forwards every release. The recorder's normal Primary finish,
microphone-off start, current-input paste and configured submit are unchanged.
`bothCommandFinishesThroughVisiblePanelAndModeMonitors` replays CGEvents through
the production handlers in real tap order and covers both physical key orders,
active/paused finish, repeated sessions and release pass-through. Direct handler
tests alone cannot establish that an earlier shared listener delivers the event.

The privacy-bounded trace helper also still filtered only the old executable name,
so it could produce an empty trace while AgentFlow was running. Commit `04cfaef`
accepts both executable names and the fixed typing-chord receipt, without adding
text/key contents. Its real Bash allowlist fixture retains nine metadata receipts,
rejects five content-bearing samples and redacts provider errors.

## 2026-09-27 — Scaled HUD pixels and clicks must use the same transform

Ethan reported that every floating control was unclickable in build 354. A process
sample showed the main run loop waiting normally, not blocked. A Mini native fixture
using the production `ScaledRecorderHostingView` drew its button correctly but
dispatched zero actions at 0.5 and 0.85, while full scale dispatched one. Merely
overriding first-mouse acceptance still dispatched zero scaled actions.

Commit `c299063` keeps AppKit frame/bounds in physical coordinates and applies the
matching transform within SwiftUI inside the genuinely scaled window. The same
fixture then dispatched one action at each size without activating another app.
`scaledHUDControlsReceiveClicksAtEverySupportedSize` exercises production Stop,
Cancel, Skip, Mic and Unfocus controls using window-targeted NSEvents; unit fixture
evidence remains distinct from the user's installed physical mouse acceptance.

Both Command keys are a Start/Finish control, not start-only as build 354 shipped.
The same commit starts microphone-off typing while idle and finishes recording or
paused composition through normal `primaryCurrentInput`. It remains separate from
Primary's multi-click pause/clipboard classifier and ignores transitional states.
`bothCommandToggleStartsTypingThenFinishesRecordingAndPausedSessions` guards that
choice and preservation of the normal delivery route.

Source-text contract tests must end at the guarded method's own closing brace,
not at a later named neighbour. Adding the independent typing toggle between
clipboard finish and `cancelPendingPrimaryDecisions` exposed such a false failure;
the clipboard-finish body and its no-paste/no-cancel assertions remain unchanged.

## 2026-09-27 — Keyboard-only completion is not an empty audio request

The previous pipeline obtained provider text before attaching keyboard runs, so
typing with no speech could still end as a transcription failure. Microphone-off
starts now keep the composing state separate from gesture-Pause: Primary still
finishes, while an explicit mic enable begins capture. Keep the empty recovery WAV
for queue identity, but do not send it to a provider or open a realtime session.
The production pipeline accepts authored text locally and refuses empty delivery
before paste/Return. The typing suite exercises that boundary with a throwing audio
spy and an injected delivery sink rather than touching a user's current input.

Timestamp overloads must retain the exact `RecorderStateProvider.updateTypedInput(_:)`
witness. Replacing it with a two-argument method whose date has a default silently
selected the protocol's compatibility no-op for HUD callers; the full release test
gate caught the dropped typing before installation. Keep the one-argument forwarding
method and exercise the real protocol existential in both editor and pipeline tests.

An explicit stop can publish `.transcribing` while awaiting microphone enable.
Once AUHAL enable succeeds, mark that exact session as having audio before checking
whether it still owns the live HUD; otherwise the stop waiter can discard captured
audio by incorrectly choosing local typing-only completion.

Both Command keys need device-specific left/right flag bits; the aggregate Command
flag cannot identify this chord. Consume only its completing press and preserve
releases. Build 354 made it start-only, independent of the Primary multi-click
classifier; Ethan's later correction above supersedes that start-only restriction.

The model-switcher and MiniRecorderPanel previously shared the floating window
level. Reordering the model strip could obscure the editor. A distinct recorder
level is preferable to repeatedly bringing it forward or activating it.

Speech timing comes from changed live transcript callbacks, not audio/VAD alignment.
After five seconds of inactivity (or finish/pause), group the bounded speech in XML
with approximate observed times. Selection tags use gesture-end timestamps, not
completion of their asynchronous AX/bridge read. Typed-run timestamps belong to
their XML group. Keep all timing out of speech-provider prompts and out of ordinary
non-AI paste, while preserving the authored words.

## 2026-09-27 — Inline deleted diff text is not an editor selection

Ethan's failed VS Code references contained U+FFFC plus the private-use codicon
U+EC1F instead of selected code. His active configuration uses inline diffs. The
original bridge fixture only selected modified text in a side-by-side diff; its
earlier generic "diff editor" result did not cover inline deletions.

An isolated Mini reproduction against Better Git `0f12512` / 1.2.101 and VS Code
1.132.0 passed ordinary text, both side-by-side sides, and inline modified text,
using both file and Git originals. Inline deleted text produced a nonempty DOM
selection but no TextEditor selection event and a null bridge response; the normal
AX selected-text, range and text-marker probes did not expose its code. Microsoft's
diff renderer builds these deleted lines as selectable DOM view zones, separate
from the modified TextEditor. Relaxing active-editor equality cannot recover an
event that does not exist and risks returning a previous modified-side selection.
Read-only inspection of Ethan's installed VS Code 1.138.0 bundle confirms the same
deleted-line DOM renderer and `aria-hidden=true` on both view-zone containers;
that corroborates the mechanism but is not a 1.138.0 live acceptance test. The
exact icon string was user-supplied, not reproduced by the Mini's normal-state AX.

The current Accessibility fallback accepts any non-whitespace string, including
the supplied placeholder/icon-only example; that is not evidence that the intended
code was captured. This investigation does not fix inline capture. Side-by-side is
a verified alternative in the isolated host, not permission to override Ethan's
display-specific inline preference. No native code or installed runtime changed.

**2026-12-01 recheck:** Agent Flow 577 logged an unavailable read for an inline
deletion in VS Code 1.148.0, then captured a separate modified-side highlight
through the live bridge in the same recording. A retained earlier prompt also
contains a valid original-side Git range. VS Code's inline red rows still live
in an accessibility-hidden view zone. Its
[own Copy handler](https://github.com/microsoft/vscode/blob/661626d0e72f97806550790a98fb87116c9db825/src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/copySelection.ts#L27-L65)
translates that DOM selection to the original file before writing the clipboard.
That native Copy support does not expose an editor selection to the companion.
For automatic capture, use the actual original pane in Side by Side. Do not
infer a range from the modified cursor or invoke Copy as a passive probe.

A disposable Mac Mini test reproduced this on VS Code 1.148.0 through the
actual Better Git producer and Agent Flow Swift reader. A partial inline
highlight existed in the renderer while the reader returned no text. Removing
the parent zone's Accessibility exclusion in the disposable renderer did not
recover the range. Side by Side returned the actual original selection through
the same bridge. Preserve the distinction between painted highlight, editor API
selection and successful native capture.

## 2026-09-27 — Download-first users need an extras-only setup path

The notarized ZIP contains Agent Flow, not the Codex skill or YouTube companion. The
first-use source installer refuses an existing fork app before building anything, so
advertising its extras flags to someone who already installed the ZIP leads to an
intentional refusal. SETUP.md now gives the companion's standalone installer and the
personal skill installation path explicitly; preserve the first-use replacement guard.
The standalone companion needs Command Line Tools and Python, not a full native-app build.
An existing VoiceInk++ account is not a clean test profile: the rebranded Agent Flow keeps
its bundle identity and shares preferences, TCC and Keychain state. Verify genuine first-run
permissions in a separate macOS user or VM; do not reset the owner's state or re-sign with
a different bundle ID and describe that as acceptance of the public notarized artifact.

## 2026-09-27 — Removing the visible promo transcript does not remove captions

The promo's narration and WebVTT captions come from `promo/narration.json`; the HTML
transcript was a second presentation, not their source. Removing that visible block
also required removing the renderer's obsolete HTML-transcript warning and correcting
its README. The MP4, poster and VTT stayed byte-identical. The section retains its
`#video` target and an explicit accessible name after the visible heading is removed.
Rotate the stylesheet query when changing the surrounding layout so an already-open
browser cannot combine the new markup with the previous cached styling.

## 2026-09-27 — Public source, Pages and the download have separate sync gates

A website-only publication can leave newer native commits on local main while Pages is
current and the downloadable app is older. Check all three explicitly: remote main's
commit, Pages' deployed commit and asset bytes, and the latest release's source-bound
manifest and ZIP checksum. Build 353 was published from its already-tested Mini archive,
not rebuilt; preserve that native commit and test evidence when later commits only change
documentation/media. Developer ID re-signing creates a different distribution checksum
from the installed local-signing app. Keep both receipts distinct, require Apple's
acceptance, stapling and Gatekeeper verification, and download the public ZIP back to
compare bytes. Public distribution does not require restarting an unchanged local app.
Update the README, setup guide and website only to a verified downloadable release; do
not imply that a manual release also established an automatic updater or signing runner.

## 2026-09-27 — Selection-read success is not capture delivery

The selection reader can return text and then be canceled by another mouse-down,
recording stop, or a frontmost-app change before its callback runs. Its previous
info-level diagnostics did not distinguish those drops, and a bounded three-hour
unified-log query returned no retained selection messages during this investigation.
Build 353 emits one notice-level, text-free final outcome per attempted gesture:
source changed before/during/after the read, cancellation, unavailable text, a browser
gesture outside its source window, or emission to the recording session. Emission
does not itself prove HUD rendering or final paste acceptance.
Live notices after installation recorded both emission and cancellation. The combined
cancellation label does not distinguish another mouse-down from recording stop; do not
infer a specific user's missed highlight from that aggregate reason alone.
Codex/ChatGPT's shared bundle gets one additional 350ms retry only after both ordinary
AX attempts returned empty. Other apps, immediate success, source checks, cancellation,
secure-field refusal, clipboard isolation and the idle watcher's cost are unchanged.
Exact-source build 353 passed 409 named tests across 16 suites through the documented
full-suite fallback after the canonical focused retries/full runner stalled at zero tests.
Ethan's rare post-focus highlight miss was not reproduced; this is bounded hardening
plus diagnostic coverage, not a proven root-cause repair or physical acceptance.

## 2026-09-27 — Narrated promos need one measured timing source

The Opus-authored promo uses `promo/narration.json` for speech, picture, captions and
the original synthesized music. Real speech takes can exceed estimated slots: render
from measured, trimmed take lengths and shift dependent cues together, rather than
timing captions or live words independently. Split captions at measured pauses without
overlap; the published 33-second cut has nine non-overlapping cues. The final H.264/AAC
file measured -16 LUFS and -1.9dBFS true peak; independent
ASR recovered the spoken script, which is not a subjective listening-quality judgment.
Visible Chrome playback/captions and the public Pages asset hashes were verified.
Version MP4, poster and caption URLs when replacing assets: a tab opened during rendering
kept the old 35-second video until its source query changed to the new content hash.
Keep native controls, the captions track, no audible autoplay, and invented demo content;
never turn a screenshot path into a claim that an image was uploaded. Ethan rejected the
page's video heading, subtitle, transcript and AI-voice credit line (2026-09-27): the video
has no visible text of its own on the site.

## 2026-09-26 — Long highlights preserve source text, not a five-line excerpt

Ethan superseded the five-line/500-character cap after coloured context became easier
to distinguish. Build 352 retains the first 8,000 Swift characters with leading/trailing
whitespace, indentation and hard line breaks intact; the compact HUD preview is unchanged.
`truncated` marks only the actual retained-source cutoff, and `characters` measures the
captured source before XML escaping. VS Code still has its earlier 8,192 UTF-16 transport
boundary, so that field cannot prove the length of an uncaptured larger editor selection.
Browser AppleScript results need JSON framing: trimming stdout must not trim selected text.
The colour expansion budget is now 64,000 UTF-16 units, superseding the 4,800 budget below.
Colour can yield to plain XML, but never remove retained context to fit Codex's own
large-paste threshold; Codex may convert a large message into a text attachment.
The speech-model prompt and destination routes are untouched. Exact-source build-352 tests
executed 408 named cases across 16 suites, including whitespace, many-line, grapheme-boundary,
browser framing, coloured-XML round-trip, colour-budget fallback and Primary/Next guards.
Canonical focused attempts and the full Xcode action stalled without named execution;
only the documented full-suite direct runner provided the release gate, not a focused pass.

## 2026-09-26 — Show the recorder as a desktop panel, not a web widget

The homepage now places its one semantic HUD over a decorative Mac/TextEdit scene.
The selected code and HUD cue share the existing `data-at` animation; the decorative
desktop is aria-hidden and does not duplicate the accessible transcript. Final content
remains visible without JavaScript and with reduced motion. Desktop, 960/390/320px layouts,
Replay and live Pages deployment were verified; the existing 35.5-second promo still plays.

## 2026-09-26 — Visible Codex side chats are not a selected-pane identity

The live host logs both main and side chats with `active=true` in one primary renderer.
The last activity event therefore cannot identify the source of a highlight. Selection labels
now replay bounded activity events and preserve a stable set across the selected-text read.
One candidate can receive its task label; multiple candidates receive explicit
`task_scope="multiple_visible_chats"` and `visible_task_ids`, never a guessed source ID/title.
This is best-effort visibility context, not proof of the selected pane or parent relationship.
The capture path reads no extra chat messages and does not add them to GPT Live prompts.

## 2026-09-26 — Colour the XML once and keep screenshot links outside math

Ethan's actual build-350 messages proved the renderer showed the coloured preview followed
by white XML, and the screenshot filename had no local link. He rejected that duplication.
Styled serialization now wraps canonical XML with reversible TeX escapes and uses XML
numeric entities for renderer-sensitive scalars; ordinary speech stays literal. Screenshot
XML is magenta and followed by one normal, percent-encoded local Markdown image reference.
That reference is still not an uploaded image, and the current host may render it as a link.
The 4,800 UTF-16 presentation budget drops colour, never canonical context or authored prose.
Production KaTeX fixtures exposed a 2pt overflow in entity-heavy text despite the first unit
gate passing: width accounting must count wide `&/#/%/@` punctuation twice, not only M/W.
The corrected production fixture rendered 120 formulas without parsing errors or overflow;
it is not evidence of a live Codex paste, attachment upload or exact side-pane identity.
The earlier preview implementation below is historical, not the current desired presentation.

## 2026-09-26 — The fork must not advertise upstream binary installation

An upstream VoiceInk 2.20 Sparkle/license dialog appeared while the separate original
VoiceInk application was running. Agent Flow's updater is notification-only, but its plist
still carried the original upstream installer URL/key and automatic-check configuration.
Those dormant installer settings are removed; the intentional upstream notification check
remains. Do not update, uninstall or modify the original VoiceInk app to fix the fork.

## 2026-09-26 — A timed-out compilation is not a ready test bundle

Shortening a canonical test timeout while Swift is still compiling can leave an older runnable
test bundle in reused DerivedData. During the uninstalled build-350 candidate, the old 400-test
binary read changed source guards and failed; the new source contained 402 tests. Matching the
app's build number did not prove test freshness because that candidate number had not changed.
The repair was a completed `xcodebuild build-for-testing`, then canonical `test-without-building`
and only the documented full-suite fallback. Require completed build evidence for the exact
source and newly added test names in the binary/output, not just an existing `.xctest` directory
or CFBundleVersion. Bound a stalled TestManager separately from active compilation; preserve
both logs, and do not repeatedly interrupt a busy compiler to make a retry look faster.

## 2026-09-26 — Filter captured context by the paste recipient, not the selection source

Ethan explicitly restricted automatically pasted selection/screenshot XML to native Codex,
ChatGPT and Claude. `LiveContextPastePolicy` allowlists their exact bundle IDs; browsers,
terminals, editors and unknown recipients get authored speech/typing only. A Chrome highlight
can still be captured and sent to Codex. The decision is after the asynchronous delivery lease:
Primary reads the current foreground app's bundle ID without capturing an AX input; Next uses
the recipient already owned by its saved target. This formats content only and never changes
generic Primary paste/Return, exact Next routing, focus or Mode ownership. Explicit clipboard-only
and cancellation recovery retain their complete context. Missing/unknown app identity fails
closed by omitting optional context, never by dropping authored prose.
Guards: `capturedContextIsOnlyPastedIntoNativeAgentApps`,
`excludingCapturedContextKeepsInterleavedTypingAndSpeech`, and the Primary/Next route guards.

## 2026-09-26 — Styled highlight previews are per-Mode, display-only, and above exact XML

Ethan confirmed that short `\(\textsf{\color{#rrggbb}…}\)` spans render in a sent Codex
bubble and asked for selected text and screenshots to look styled there. Offline, read-only
inspection of the running host, `/Applications/ChatGPT.app` 26.924.22138 (build 11645,
`app.asar`), found these limits. Its `\(...\)` math tokenizer ends at the first `\)`.
Raw XML renders literally, while the user-message Markdown image extension turns images
into ordinary links. KaTeX 0.16.45 runs with `strict: "ignore"`, configurable `throwOnError`
and no `trust`. Formula bases do not wrap internally. The composer converts a paste of
5,000+ UTF-16 units into a pasted-text attachment when that feature flag is on, and has
rich-text paste processing. The older `/Applications/Codex.app` is not this running host;
matching bundle IDs are insufficient evidence when inspecting desktop renderer behaviour.
The serializer therefore keeps the plain canonical XML byte-identical and, only for a
Mode with **Styled highlights** enabled, adds a short-formula
cyan/purple preview paragraph above each tag. That tag then gains `display_copy="above"`.
Selected text is TeX-escaped, normalized and sanitized. Previews are dropped in capture order
to stay within 4,800 UTF-16 units. Width accounting includes indentation and wide M/W letters,
not just CJK/emoji; indented long tokens must share the first formula's width allowance.
The choice comes from the route's already-resolved Mode,
so no classifier or delivery change is added.
Guard: `StyledContextPresentationTests` plus the existing live-selection, HUD-only, Primary
and Next route guards. Unit tests cannot prove bubble pixels, narrow-pane wrapping, light-mode
contrast, or the composer's submit serialization; those need an attended Codex check.

## 2026-09-26 — Watch selection gestures from launch; read text only while recording

Ethan reported quick highlights right after starting were usually missed, and asked for a
highlight made just before starting to be included. Each recording's `LiveSelectionCapture`
installed its own mouse monitor only after microphone start-up, so a drag begun earlier had
no recorded mouse-down and failed the gesture check, and no earlier highlight was considered.
Build 349 adds the app-lifetime `SelectionGestureWatcher`: one global mouse-button monitor
that remembers only the in-progress mouse-down and the latest selection gesture (points,
times, frontmost PID), never text. An attaching capture adopts a recent in-progress drag and,
when none is in progress, reads the latest gesture once if it finished before attach within
120 seconds in the same frontmost app, anchoring it before all speech. Text reading keeps the
existing gesture-bounded, stable-source, clipboard-free reader, so a highlight in an app that
is no longer frontmost is still skipped rather than read in the background.
Guard: `SelectionGestureWatcherTests` (five tests) plus the read-only/clipboard-free and
selection-ownership guards. Exact source `a8bb5fa` passed 386 named Mini tests in 15 suites via
the direct fallback after the canonical runner stalled at zero tests. Build 349 installed with
CDHash `4b1a2440113c9170d36bcdf3d6ba262048f945b2`; build 348 kept as rollback. Physical
acceptance of a pre-start and a start-up-window highlight is still Ethan's check.

## 2026-09-26 — Size both typing-panel sections to one line when empty

Build 347 gave the empty “Click to type” editor a fixed 60pt minimum (and a 60pt
NSTextView `minSize`) while the preview row above kept the 56pt two-line minimum, so
Ethan saw tall empty bands above and below the placeholder. While typing is available,
`MiniRecorderLayoutMetrics.singleLineHeight` is now the minimum for both sections; the
editor's document `minSize` must match its frame or it scrolls and recreates the band.
`LiveTranscriptView` must reserve the same one-line preview height as `contextHeight`
when capping a long editor, otherwise the rendered split no longer matches the panel
envelope. The non-typing 56pt preview minimum remains pinned.
Guard: `emptyTypingPanelHugsOneLineInEachSection`. Exact source `e25ed3c` passed 381 named
Mini tests in 14 suites via the direct fallback after two focused and one full canonical
TestManager stall at zero tests. Build 348 installed with CDHash
`d1dbaab1b4b58610dac0bc1a3842e2670ad7cf13`; build 347 kept as rollback. Visual acceptance in a
real recording is still Ethan's check.

## 2026-09-26 — Publish website-only changes without shipping unreleased app commits

The promo video (`4d9c645`) went public while local `main` held ten unpublished
native commits. Committing it in a worktree based on `origin/main`, pushing that
branch to `main`, then merging `origin/main` back into local `main` published only
the site change and kept the cited local SHAs unchanged; a rebase would have
rewritten them. GitHub Pages served the committed MP4 as `video/mp4` with
byte-range (206) responses, so `docs/assets` hosting works for Safari playback.
Re-render the video from `promo/` whenever the hero demo example or the claims it
repeats change; see `promo/README.md`.

## 2026-09-26 — Accept the observed VS Code surface, not generic app coverage

Ethan confirmed that VS Code code selection works and delivered two real
`app_selection` references labeled `com.microsoft.VSCode` while running build 347.
This accepts everyday code-editor capture through the Better Git bridge introduced
by `d13797f`, beyond the earlier isolated code/diff fixture evidence. It does not
accept terminals, chat panels, remote extension hosts or a new diff gesture.
In the same message he again reported Telegram selection failing; that remains an
unfinished capture surface, not a regression disproved by the VS Code acceptance.
The current native fallback chain has no Telegram-specific selection bridge.

## 2026-09-26 — Measure live typing and bind focus return to explicit opt-in

The editable recorder had a fixed 60-point height while sealed text used measured
preview height, so long typing became correctly sized only after blur. Use the same
bounded live-editor measurement in the mini/notch card and notification envelope;
include the trailing insertion line and register session changes in the stack body.
Reserve the Unfocus control's width in both measurement and rendered editor layout.

Ethan explicitly superseded manual refocus after every context capture: after the
first click to type, one accepted highlight/screenshot may return to that session's
chosen mirrored editor. Unfocus and finalization disarm it; ordinary speech updates
and app switches do not. This is app-owned HUD keyboard focus, not saved-destination
activation or a new paste route. Key the Command-extended Primary start intent to
the exact start reservation, and forward Command-up even when all three base
modifiers remain held. A delayed callback must not focus another/newer recording.
The dedicated typing regressions cover height, opt-in state, finished-session
rejection, chord ordering/releases, and reservation binding; physical acceptance
remains separate from those tests.

## 2026-09-26 — Keep direct-test coverage output out of the release checkout

The build-346 full Swift Testing fallback produced `default.profraw` in its working
directory after executing 374 named tests. That generated, untracked file correctly
blocked the next clean-checkout release guard. Preserve the profile with the release
logs and set `LLVM_PROFILE_FILE` to an output-directory path containing `%p` before
running tests. Do not hide the artifact with a repository ignore or relax the clean
source gate. The release-script regression exercises the production export with an
output path containing spaces; native compilation/tests still run only on the Mini.

## 2026-09-26 — Keyboard prose belongs to the recording timeline, not the provider

**Trigger:** Ethan requested typing directly in the black recorder, refocusing it after
highlights/screenshots, and retaining the ordinary finish-and-paste action.
**Contract:** An explicitly clicked native text editor owns only its current prose segment.
Blur seals that segment; it never stops recording, changes a destination or pastes. Enter
adds a newline. Typed text is stored separately from provider partials and interleaved as
authored prose, not escaped source XML; source selection indices must ignore typed segments.
The existing microphone lifecycle is unchanged. Failed transcription retains this mixed
draft, and a saved-file retry must carry the context references as well as the WAV.
**Guard:** A nonactivating panel can lose key status while retaining its first responder.
Handle both responder resignation and the exact window's key-loss notification, committing
IME text and clearing the local editor before publishing the seal so repeated callbacks
cannot duplicate a segment. A provider partial never makes a panel key; the later
explicit opt-in focus-return contract above is the sole context-capture exception.
Before normal finish, relinquish the recorder's own keyboard ownership. An older Primary
result can finish during a newer capture: its generic paste/Return must refuse our own
editor using local responder state, without adding saved-input capture, AX routing or
app-specific focus repair to Primary. `RecorderTypedInputTests` covers the data and native
editor boundaries; installed physical focus/paste acceptance remains a separate check.

## 2026-09-25 — Display branding is not a technical identity migration

**Trigger:** Ethan requested “two words” for the public brand after choosing AgentFlow.
**Finding:** Visible `Agent Flow` copy must remain distinct from `AgentFlow` repository URLs,
bundle/executable paths, code identifiers, credential-profile names and existing storage identity.
A broad text replacement can corrupt relative Pages paths and source tests while leaving full URLs intact.
Xcode's generated `CFBundleName` follows `PRODUCT_NAME` despite a literal source plist and an
`INFOPLIST_KEY_CFBundleName` override. Use the human product name with explicit stable
`EXECUTABLE_NAME` and `WRAPPER_NAME`, and check the generated product before packaging.
**Guard:** `publicDisplayNameKeepsStableTechnicalIdentity` covers the Xcode display settings, stable
product/bundle identity and website URL; the public release verifier checks both plist display fields
and the unchanged executable/bundle ID. Historical incident records retain their original names.
The SVG social-card source must be rendered and viewed after edits: ImageMagick's fallback renderer
collapsed this card's tspan wordmark and omitted its waveform, while Sharp's SVG renderer preserved both.

## 2026-09-25 — VS Code selection bridge

**Trigger:** Chrome highlights reached AgentFlow but VS Code code/diff highlights did not.
**Evidence:** The live VS Code 1.138.0 Accessibility tree labels both diff editors “The editor is not accessible at this time” with screen-reader mode disabled. Generic AX fallback tests never established physical all-app coverage.
**Fix:** AgentFlow queries Better Git's per-user Unix socket for a fresh mouse selection from the focused local VS Code editor. The extension reads the public selection API on demand, never caches selected text, uses no TCP listener or clipboard, rejects stale/programmatic/background/ambiguous selections, and caps transport text. Native capture cancels an old query on the next mouse-down and derives gesture time from the original NSEvent timestamp rather than MainActor scheduling time. Generic app XML and five-line/500-character output limits remain unchanged; bridge input is bounded to 8,192 UTF-16 units, so its captured character count can understate huge selections.
**Guard:** Isolated Mini VS Code 1.132.0 and 1.138.0 workbenches passed actual mouse selections in a plain and diff editor with accessibilitySupport=off; the production Swift socket reader matched the actual editor selection. Wrong-process, malformed, stale and programmatic requests returned no selection, and fixture files remained unchanged. This does not establish support for terminals, chat webviews, remote hosts, multi-cursor selections, or every app. Release/install verification is separate.

Per-repo institutional memory for fixes. Every entry below is a real bug we hit + how we solved it. Check this file BEFORE attempting a same-looking fix. Read [FAILED_APPROACHES.md](FAILED_APPROACHES.md) as the mandatory negative-evidence companion before retrying a mechanism that previously compiled, passed tests, or returned API success without satisfying the real app.

Maintained by the public, self-improving `learnings` skill at `.agents/skills/learnings/SKILL.md`. Codex discovers that canonical folder directly; Claude Code follows `.claude/skills/learnings` to the same skill. Newer entries and the failure ledger may explicitly supersede an older entry whose initial evidence was later disproved; never select a historical implementation by version number alone.

## Format

Each entry looks like:

```
---
**Date:** YYYY-MM-DDTHH:MM:SSZ
**Trigger:** <voice N / message snippet / null>
**Symptom:** <what was visible>
**Root cause:** <what we actually found>
**Fix:** <file:line + short prose>
**Commit:** <implementation SHA>
**Guard:** <test / lint / watchdog / comment that prevents regression — or 'none'>
---
```

## Entries

(newest first)

---
**Date:** 2026-09-25
**Trigger:** First public Agent Flow notarization failed despite local deep/strict signing checks.
**Symptom:** Apple rejected Sparkle Autoupdate for invalid Developer ID signing and no secure timestamp on both architectures.
**Root cause:** The packaged framework uses Versions/B, but packaging silently skipped its bare executable through a hard-coded Versions/A path; signing the enclosing framework did not repair it.
**Fix:** Resolve Versions/Current/Autoupdate, require it, and sign it with hardened runtime and timestamp before nested bundles and the outer app with its entitlements. The public verifier independently checks the helper's Developer ID, team, runtime and timestamp. A signing-only repair of exact build 345 was Apple Accepted, stapled, Gatekeeper accepted, published and downloaded back with a matching SHA-256; no rebuild was needed.
**Commit:** db609d7a7110fe65b945c32c42d8ef1ff714503b
**Guard:** scripts/test-release-signing.py exercises the production block with version-A, version-B and missing-helper fixtures. Notarization, public download, local installation and release-runner readiness remain separate gates.
---

---
**Date:** 2026-09-25
**Trigger:** Ethan rejected the homepage's internal route table and vague agent-workflow slogans.
**Symptom:** Feature cards, setup specs and route tables repeated the demo and obscured actual speech/highlight/screenshot use.
**Root cause:** Public copy was based on internal contracts without rechecking use and evidence limits: placement was not bounded to one word, only saved screenshots were captured, and VS Code isolated tests did not establish everyday-use acceptance.
**Fix:** Lead with the demo and verified download; keep optional controls in disclosures and app coverage in SETUP.md. Do not promise every app works, screenshot uploads, precise timing, or always-on recent-chat hints. Current updater code is upstream notification-only; bundled Sparkle metadata is not an automatic install path.
**Commit:** db609d7a7110fe65b945c32c42d8ef1ff714503b
**Guard:** Read actual source and safe settings; verify desktop/mobile screenshots, disclosure interaction, deployment and live asset bytes. Keep personal settings out of universal defaults.
---

---
**Date:** 2026-09-25T13:05:07Z
**Trigger:** Ethan chose an isolated AgentFlow release credential
**Symptom:** A non-interactive Mini SSH check of the dedicated notarytool profile returned keychainLocked before credential validity could be determined.
**Root cause:** The remote shell lacked access to the default user Keychain; this failure cannot distinguish a missing profile from a locked Keychain.
**Fix:** RELEASING.md now requires interactive logged-in setup and actual runner-session validation; packaging uses only AgentFlowRelease rather than another project profile, and the full-suite floor is 362 named tests.
**Commit:** 4e16135
**Guard:** Observed notarytool keychainLocked response; bash -n and git diff --check passed. No notarized positive-path or runner access has been verified yet.
---


---
**Date:** 2026-09-25T12:56:31Z
**Trigger:** AgentFlow public release test gate
**Symptom:** The direct full-suite fallback aborted on a missing MediaRemoteAdapter resource despite an already-built test bundle.
**Root cause:** SwiftPM Bundle.module looked beside MediaRemoteAdapter.framework under the direct xctest runner; the host app resource path override did not supply that location.
**Fix:** scripts/test-public-release.sh now copies the built frameworks and the existing package resource into disposable test staging, leaving the built app unchanged.
**Commit:** 13528988f82ac94116f10e314978491fad19ec85
**Guard:** A manual staged fallback passed all 362 named build-344 tests in 12 suites; script syntax passed. The public release script has not run end to end without notarization credentials.
---


---
**Date:** 2026-09-25T12:56:30Z
**Trigger:** AgentFlow public release packaging
**Symptom:** Universal Release lipo failed with No space left on device after a full Debug test build.
**Root cause:** The Mini could not hold this task’s completed Debug DerivedData and a universal Release DerivedData tree at the same time.
**Fix:** scripts/package-public-release.sh now removes only its own TestDerivedData and staged test frameworks after the named test gate, retaining test logs before the separate Release build.
**Commit:** 13528988f82ac94116f10e314978491fad19ec85
**Guard:** Manually removing the completed task-owned Debug cache freed space; the exact build-344 universal Release then succeeded. Script syntax passed; the full scripted notarized release awaits isolated credentials.
---


---
**Date:** 2026-09-25T10:57:35Z
**Trigger:** Ethan reversed latest-only contiguous highlights and requested a best-effort silent reading trail.
**Symptom:** Consecutive highlights at one live-speech anchor replaced earlier selections; final XML omitted references when the recognized transcript was empty.
**Root cause:** RecordingSession removed the preceding equal-anchor selection, and LiveSelectionReference.interleaving returned early for an empty transcript.
**Fix:** Commit 36094d4 preserves every distinct selection and screenshot in capture order, serializes reference-only XML, and updates the HUD comments, README, website, and both interpretation skills. The receiving agent treats a silent sequence as an approximate reading trail, not instructions.
**Commit:** 36094d4b81666addaf3fa3faeec1e422a2a6994c
**Guard:** Exact build-343 Mac Mini direct full-suite fallback passed 347 named tests in 10 suites, including repeatedHighlightsWithoutSpeechPreserveReadingTrail, silentHighlightsProduceReferenceOnlyXMLInCaptureOrder, chronological HUD, Primary, Next, and HUD-only guards; canonical focused/full TestManager attempts stalled at zero named tests. Signed Release archive SHA-256 17cddca89ca03a02f7016737176e153136ef613c44e764a11f35dd676cb5c72d; installed CDHash 6d2d13faf0676d03e081ceec2f5bed1f3271c44c, PID 14268 persisted, Automation enabled, official VoiceInk unchanged. A real recording/selection acceptance remains unverified.
---


---
**Date:** 2026-09-25T00:42:35Z
**Trigger:** Ethan requested a selection limit of about four or five lines, larger than the old short excerpt.
**Symptom:** A long Codex or other-app highlight pasted its entire selected passage into final XML, despite the compact recorder preview.
**Root cause:** LiveSelectionReference retained the full trimmed selection for final delivery; the existing preview limit did not bound the message sent to the agent.
**Fix:** Build 342 bounds retained selected text at capture to the first five hard lines or 500 characters, whichever ends first, and marks truncated XML while retaining the original character count. The README, site, and public/personal interpretation skills now explain that boundary.
**Commit:** 614188e
**Guard:** Mac mini exact-build-342 direct full-suite fallback passed 346 named tests in 10 suites after focused and full Xcode TestManager runs stalled before named execution; both cap-specific tests passed. The separately signed app passed deep/strict and Automation/audio-input checks and is installed with CDHash 0bd2eda0d486d381dd1dd4f5d79e169f8e21c741. No unsolicited live recording was made.
---


---
**Date:** 2026-09-25T00:22:23Z
**Trigger:** Ethan requested a live text default halfway between the original and enlarged sizes while retaining the HUD slider.
**Symptom:** The live transcript at the enlarged 24pt default felt too large even with a separate whole-HUD size slider.
**Root cause:** Build 335 had doubled the shared live transcript font from its original 12pt to 24pt; the later 85% whole-HUD scale did not change that logical typography default.
**Fix:** Build 341 sets MiniRecorderLayoutMetrics.liveTranscriptFontSize to 18pt, keeps the 688pt preview width and persisted whole-HUD scale, and uses the same constant for rendered text and measured height.
**Commit:** 103a675e305a5191123e6ae158d5c8606d15c94d
**Guard:** `recorderContextGrowsBeforeItsScreenBound` and `recorderHUDSizePersistsAndScalesTheWholeHost` passed; exact build-341 Mac mini full suite passed 345 named tests in 10 suites via the documented direct full-suite fallback after canonical TestManager stalled. The separately built stable-signed app passed deep/strict and outer Automation checks and launched on MacBook. Live transcript pixels during a real dictation remain unverified; no unsolicited recording was started.
---


---
**Date:** 2026-09-24T23:56:04Z
**Trigger:** Ethan asked for a saved size slider like Agentic Mouse because the VoiceInk++ float felt too large.
**Symptom:** The enlarged live-context preview had no way to reduce its complete footprint; shrinking only SwiftUI pixels would leave the transparent recorder window intercepting clicks at its former size.
**Root cause:** Mini and notch recorder panels used fixed AppKit frames while their SwiftUI content, dynamic transcript height, stacked cards, and notification clearance had separate unscaled geometry.
**Fix:** Commit `bbef13d` adds one bounded persisted HUD scale, an Interface slider, and an AppKit host that maps the original SwiftUI coordinate space into a physically smaller panel on every display. Both panel styles, dynamic height, and mini error-notification clearance use that same value; the new default is 85%.
**Commit:** bbef13d
**Guard:** `recorderHUDSizePersistsAndScalesTheWholeHost` covers persistence, clamping, physical host geometry, and notification clearance. Keep scale changes out of recording/session state, keep mirrored panels aligned with their actual display, and validate the exact build with the Mini release gate before installing.
---

---
**Date:** 2026-09-24T23:34:06Z
**Trigger:** Ethan requested a public signed download with automatic releases.
**Symptom:** A public VoiceInk++ binary would have shipped with only a GPLv3 preamble and a locally trusted signing path.
**Root cause:** The inherited LICENSE ended after the preamble, and the existing release process only used a self-signed local identity rather than Developer ID plus notarization.
**Fix:** Commit e07d69d restored the full official GPLv3 text and added fail-closed Mac Mini test, Developer ID signing/notarization, artifact verification, and draft-first publishing scripts; no public binary was published.
**Commit:** e07d69d
**Guard:** LICENSE SHA-256 byte-matched the official GNU GPLv3 text; shell syntax and diff checks passed; the public verifier rejected installed self-signed build 339. Notarized positive-path validation remains pending credentials.
---


---
**Date:** 2026-09-24T23:10:43Z
**Trigger:** Ethan asked for whole highlighted text, latest-only contiguous highlights, and richer Chrome context.
**Symptom:** Long selections reached the agent as first/last excerpts, and adjusting a highlight without speech left redundant cues. Chrome tags identified only the app.
**Root cause:** LiveSelectionReference discarded the selected middle, RecordingSession appended every highlight, and the generic app path had no bounded Chrome page/DOM read.
**Fix:** Commit 2731c4d retains the full selection only for final XML while keeping the HUD preview compact, collapses same-speech-anchor highlights, and optionally adds query-scrubbed Chrome page and common-ancestor cues through a bounded read-only script. Both public and personal interpretation skills describe the actual evidence and failure boundaries.
**Commit:** 2731c4d
**Guard:** Exact build 339 source passed 344 named tests in 10 suites on the Mac Mini via the documented direct full-suite fallback after the canonical focused/full Xcode runners stalled at zero tests. The separate signed Release app passed deep/strict and outer Automation checks and is installed with CDHash 698a97553b87956ac32cd06863253a7c8edf64be, persistent PID 35728; build 338 rollback is retained and official VoiceInk is untouched. Website wording was checked in a task-owned Chrome window. Physical dictation and Chrome DOM capture remain unverified; Chrome scripting may be blocked, in which case app-only selection remains.
---


---
**Date:** 2026-09-24T22:26:35Z
**Trigger:** Ethan asked for VoiceInk++ live highlighting from apps beyond Codex.
**Symptom:** Selecting text in another Mac app while recording produced no inline context cue.
**Root cause:** `LiveSelectionCapture` rejected every frontmost process outside the verified Codex app, even though `SelectedTextService` already had clipboard-free Accessibility and supported-browser scripting strategies.
**Fix:** Commit `aad3ba1` retains the Codex-specific task path but emits a bounded `<app_selection>` with the stable frontmost app name and bundle ID for other apps. It never invents a document, tab, chat, or Codex task label; capture still requires a selection gesture and a stable source PID.
**Commit:** aad3ba1
**Guard:** Build 338's exact-source Mac Mini full-suite fallback named and passed 341 tests in 10 suites after the canonical focused retry and full Xcode action both stalled before test execution. The clean separately built app was signed with the stable identity, passed deep/strict and outer Automation checks, and is installed with CDHash `528a1332fec437f05de0870adb0c3aa09ba65c90` and executable SHA-256 `e70dba21ebe9f95ac8b27eec3442fadf3fdd44bbde3646ba5a5bd5e8afa8d7ea`; physical drag-to-HUD acceptance remains unverified because Ethan was actively recording during the attempted disposable-app check. Never use clipboard-copy selection fallbacks: they can race transcript paste and restore an older pasteboard payload.
---

---
**Date:** 2026-09-24T21:29:21Z
**Trigger:** Final setup-link audit before signing build 337.
**Symptom:** The README, site and native Help invited people to report a VoiceInk++ issue even though the repository does not accept Issues.
**Root cause:** The public repository has_issues setting is false; the inherited and newly added issue links were not checked against that live setting.
**Fix:** Commit f2d0837 points those surfaces to the VoiceInk++ repository instead of promising a disabled report form.
**Commit:** f2d0837
**Guard:** Check live repository feature availability before advertising a support destination; the dashboard URL test verifies the fork-owned repository path.
---


---
**Date:** 2026-09-24T21:13:18Z
**Trigger:** Ethan requested a shareable VoiceInk++ card and complete setup across app, README and website.
**Symptom:** The site used a square icon for social previews, native Help linked to upstream and disappeared before a first recording, and setup hid distinct install requirements.
**Root cause:** The fork app, context skill, Chrome extension, native host, login LaunchAgent, provider and mouse controls were documented separately; an installer or open exit alone cannot prove a live app.
**Fix:** Commit ddb1379 adds a 1200-by-630 social image, component setup map and guarded first-use installer, public Codex context skill, and fork-owned Help links visible with zero recordings.
**Commit:** ddb1379
**Guard:** Static link and 320/390-pixel browser checks passed; the first-use installer requires persistent app/helper processes and a loaded LaunchAgent, but was not run on a clean Mac. Final native source commit `17c5312` passed 340 named Mini unit tests in 10 suites via the documented direct full-suite fallback after TestManager stalled; the optional YouTube Bridge passed 10 scripted tests. The separate Release candidate was stably signed, passed deep/strict verification with outer Automation enabled, and installed as build 337 (CDHash `4fe4ba6b919776a72032765676f38299e2885812`, executable SHA-256 `0a122bce57556f7dbcdcf84245e23db766d5a4f424b390fd103fc43d1f23f8cb`). A new PID persisted and the live Dashboard showed the fork Help links. Build 336 remains recoverable at `/private/tmp/voiceink-build337-install.gA85Tj/original-build336.app`; official VoiceInk remained unchanged. No unsolicited physical recording/paste test was made.
---


---
**Date:** 2026-09-24T01:10:00Z
**Trigger:** The first MacBook launch of tested VoiceInk++ build 336 failed after its ad-hoc-signed Mini Release bundle was installed.
**Symptom:** `open -g` returned success but no VoiceInk++ process survived; the crash report named `DYLD Library missing` for `whisper.framework` and a library-validation signer mismatch.
**Root cause:** Deep/strict `codesign` verification and intact outer Automation entitlements did not establish that the ad-hoc outer app and nested framework could load together on the MacBook. The established local build path uses the stable `VoiceInk Local Signing` identity.
**Fix:** Re-signed the same tested build-336 binary and nested frameworks on the Mini with `resign-local.sh` and the checked-in local entitlements, transferred a new bundle-preserving archive, and installed it. Build 336 now runs as PID 5670, CDHash `9a880fe532f10b311c7ab77a1c61a14cdc1e2d50`; build 335 remains recoverable and official VoiceInk is unchanged. Updated release guidance in `AGENTS.md`, `BUILDING.md`, and the learnings skill.
**Commit:** `8f278c6` (tested native source; signing and release guidance followed)
**Guard:** Before transfer, require the stable signing authority on both outer app and `whisper.framework`, deep/strict validity, and outer Automation entitlement. After `open`, require a persistent new PID; its exit status alone is not a launch receipt.
---

---
**Date:** 2026-09-24T01:10:00Z
**Trigger:** Ethan asked for Codex selection XML to identify the right task when dictating across chats, best-effort, without changing the working live context flow.
**Symptom:** `<codex_selection>` carried selected text but no proven task identity, so a recipient could misread a cross-task selection as belonging to its own task.
**Root cause:** Selection capture had no verified active Codex task label; `com.openai.codex` alone is also insufficient because ChatGPT can share that bundle ID.
**Fix:** Commit `27c8969` adds `task_id` and, when exact read-only metadata exists, escaped `task_title` only when a verified Codex app's selected-view task ID remains stable across capture. Missing or ambiguous identity keeps the old unlabelled XML. It adds no transcription prompt text and does not probe Codex Accessibility. Build 336 source is `8f278c6`. For Ethan's requested Codex-like font, the HUD's existing system font was retained: Codex's configured Inter is unavailable locally and its CSS falls back to the same macOS system sans family.
**Commit:** `27c8969`
**Guard:** The two new label/title tests and nearby Primary, both Next, context, and HUD-only guards passed on the Mini. The exact build-336 commit passed 339 Swift Testing cases plus 8 XCTest cases. Live selected-text acceptance remains unverified; test and install evidence do not prove a physical cross-chat dictation result.
---

---
**Date:** 2026-09-24T00:20:46Z
**Trigger:** Ethan asked to make live dictated Codex selections and screenshots a major website/README feature, and to replace the overlong public site.
**Symptom:** The existing site buried the installed-only context feature in setup copy; its scroll-reveal sections also appeared blank in a full-page browser capture until they were individually scrolled into view.
**Root cause:** The site treated progressive reveal and long-form promotion as its primary structure instead of keeping the feature explanation and three destination routes immediately readable in semantic HTML.
**Fix:** Commit 9589121 puts a short, color-coded speech/selection/screenshot example above the fold, removes the scroll-reveal dependency, keeps the three route definitions in HTML, and explicitly says that public source does not yet include the native context feature. The screenshot example is a file path, not an attached image.
**Commit:** 9589121
**Guard:** Validate local references and accessibility IDs, HTML, JavaScript, and README links; keep the finished demo and routes in static HTML so they remain present without JavaScript, and inspect desktop and 320/390-pixel phone layouts in a browser. Never describe the installed-only feature as available from public `main` until that native source is actually published.
---

---
**Date:** 2026-09-23T23:39:27Z
**Trigger:** Ethan asked for purple screenshot references and roughly double-size dictated text and width in the live recorder float, while retaining chronological Codex highlights.
**Symptom:** Build 334 rendered the live context at 12 pt in a 344-pt mini pill (180-pt notch side expansion); screenshot references were orange. Enlarging only SwiftUI text would leave the host window and measured/notification geometry inconsistent.
**Root cause:** The visible mini/notch width, transparent host width, measured transcript height, and notification clearance were distributed across separate view/manager files.
**Fix:** Build 335 centralizes 24-pt type, 688-pt mini width, and 360-pt notch side expansion in `MiniRecorderLayoutMetrics`, sizes both hosts to contain them, and uses purple only for screenshot references while keeping selections cyan and speech white. It preserves screen-bounded vertical growth and chronological interleaving. The Codex session log contains multiple real speech-plus-selection messages and a later native screenshot path; log delivery alone does not prove live HUD pixels.
**Commit:** `fd8128a`
**Guard:** Seven named focused tests and the exact-source Mac mini full suite (337 Swift Testing plus 8 XCTest) passed. `LOCAL_BUILD` Release v335 passed deep/strict signature verification with Automation enabled; archive SHA-256 `c4f383df0cf118a8d03df2a701e1c3cc2f1f5d66242891439ae681f7c159ad34`, executable SHA-256 `a35a3fcbd3c81e562113439063c8cccac6ac4a2217f078d2c8ddfe48624defbc`, CDHash `eb53127c923c9eab26dfb5aaf2ffb02a2c24e018`. The first focused Xcode selection omitted `()` and ran zero Swift tests, so it was rejected and rerun correctly. After a real five-second heads-up and two idle checks, only `/Applications/VoiceInkPlusPlus.app` was replaced; signed build 334 remains recoverable at `/private/tmp/voiceink-context335-install.OeUgj5/replaced-build334.app`, and official VoiceInk's executable hash stayed unchanged. PID 98770 remained running and unhidden without a startup crash or open recording. Physical colour/type acceptance during a real recording is still unverified.

---
**Date:** 2026-09-23T23:13:06Z
**Trigger:** Ethan accepted build 333's chronological speech/selection preview, then requested inline screenshot paths and a vertically growing, fading live context HUD.
**Symptom:** The fixed 56-point preview required scrolling and could not represent a newly saved screenshot alongside speech and Codex highlights.
**Root cause:** Live context was modeled as selected-text references only; mini/notch host windows and notification clearance retained fixed transcript geometry. A path alone is not an uploaded image attachment.
**Fix:** Build-334 source captures only newly saved macOS screenshots with native screenshot metadata while recording, inserts XML-escaped local paths at approximate speech anchors, colours screenshot items orange, and grows the mini/notch preview to a screen-safe bound before falling back to scroll. Window height, stacked chips and notification clearance follow the same content height. No pixels or clipboard images enter the transcription prompt.
**Commit:** ccdd001
**Guard:** Mac mini focused Xcode actions named and passed nine relevant tests, including `onlyFreshNativeScreenshotsEnterLiveContext`, `savedScreenshotPathJoinsSpeechAndSelectionsInCaptureOrder`, `recorderContextGrowsBeforeItsScreenBound`, chronological preview, HUD-only streaming, Primary isolation and second-chance routing. The exact commit `3cb55ab` build-334 full action then passed 337 Swift Testing cases and 8 XCTest cases. A separate `LOCAL_BUILD` Release candidate passed deep/strict signing with outer Automation enabled; its archive SHA-256 is `c7f21e2d15349e9c46202ca65626f10bb55f0fef666e5badee9f6f287a680a2d`, executable SHA-256 is `4759da63fd6e79acad24e2fff21856b230680b4f861f73b898fb7390a0cf0275`, and CDHash is `960c28021eb9bb4dd298323acc181ff165928573`. After the five-second warning and repeated idle checks, build 334 replaced only `/Applications/VoiceInkPlusPlus.app`; build 333 remains recoverable in the task's guarded install directory and official VoiceInk's executable hash stayed unchanged. Startup is live and unhidden without errors. Physical screenshot/HUD acceptance remains pending; do not infer it from unit tests or signature checks.
---

---
**Date:** 2026-09-23T22:38:48Z
**Trigger:** Ethan physically compared build 332 black preview against the final paste after two highlights.
**Symptom:** A second Codex highlight appeared at the top of the black recorder HUD instead of after speech and the first highlight, although final paste was ordered.
**Root cause:** Build 332 published only latestSelectionPreview and rendered it in a fixed strip separate from the live speech scroll view.
**Fix:** Publish all per-session selection references and compose bounded highlight snippets with live speech by capture-time word anchors in one 56-point auto-scrolling HUD; leave final delivery unchanged.
**Commit:** 1449b95
**Guard:** selectedTextPreviewInterleavesEveryHighlightWithLiveSpeech; realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery; focused seven-test Mac mini pass 2026-09-23
---


---
**Date:** 2026-09-23T22:16:34Z
**Trigger:** Ethan reported live speech missing from the black recorder window after selecting text in Codex and asked to fix, build, and restart.
**Symptom:** A long Codex selection preview displaced new speech partials from the fixed-height black recorder HUD even when GPT Live was streaming.
**Root cause:** Mini and notch views concatenated speech and selection preview inside one auto-scrolling LiveTranscriptView; speech updates scrolled to the bottom selection tail. This is distinct from one recorded GPT Live session that received PCM but returned no usable partial or final text; the HUD fix cannot repair a provider-empty result.
**Fix:** Build 332 pins a one-line selection preview outside the speech scroll area, keeps the shared 56-point envelope, and leaves final XML interleaving and delivery routes unchanged.
**Commit:** b633772f630025ccb25fd94511fbbc304a4cf362
**Guard:** Eight focused tests and all 337 named release tests passed on the Mac Mini with zero skips. A concurrent full run exposed one unrelated timing-sensitive Primary start test failure; its two isolated cases and the serial full rerun passed. The separate Release archive SHA-256 is b6b9df91367784c5b8ea5dd699459e0f7a5c1d34bd5282cc764938ba754e3a64. Installed signed build 332 has CDHash e2591ac7208ea24ba9366f3ede0711a6eab51c26 and Automation enabled, and launched as PID 2344 after the delivered five-second warning and idle checks. Build 331 remains recoverable at /private/tmp/voiceink-hud332-install.gXcg1Y/installed-build331.app; official VoiceInk's executable hash is unchanged. Visible speech-plus-selection acceptance remains unverified.
---


---
**Date:** 2026-09-23T01:03:41Z
**Trigger:** Ethan requested XML-wrapped Codex selections interleaved with speech, separated by blank lines, then showed the old end-appended output.
**Symptom:** Build 329 appended selected text after the whole transcript. The first build-330 Release candidate passed tests and signing but crashed during CoreData/CloudKit startup when launched on the MacBook Pro.
**Root cause:** The build-330 release command omitted the project-required `LOCAL_BUILD` Swift condition. That compiled the upstream dictionary CloudKit path even though the local self-signed app has no iCloud entitlement. This was a packaging error, unrelated to selection formatting.
**Fix:** `LiveSelectionReference.interleaving` places compact escaped XML selection blocks at the approximate word position recorded from the live HUD at mouse-up, and `RecordingSession` owns that position snapshot. Rebuilt with `LocalBuild.xcconfig` and an explicit `LOCAL_BUILD` compiler condition as build 331, preserving the local entitlement set. Retained the crashed build-330 bundle for diagnosis and build-329 as rollback.
**Commit:** `d4cc9b2` for behavior; `de47876` for build 331.
**Guard:** The exact behavior source passed 333 named tests in 10 suites through the fresh direct `xcrun xctest` fallback after Xcode's TestManager stalled at zero tests. Build-331's Swift driver command contained `-DLOCAL_BUILD`; signed Release SHA-256 is `6dd6b1cd170082daaa226bfd5bc0306718c5ba3619ec66af81a3d6be6138c0fc`, CDHash `2a2d6befa4f7385d4470c9159d9513d9907a6cae`. Deep/strict signature and Automation/audio-input entitlements passed; the app stayed running under PID 436 after restart, and official VoiceInk's executable SHA-256 remained `6b7085120de7ec2e0da5274d11bd060d39ba74f4eec6b631912`. Ethan's physical inline-position acceptance remains unverified; live partials can revise, so placement is approximate. Future local Release commands must require `LOCAL_BUILD` before signing or installation.
---
**Date:** 2026-09-23T00:03:52Z
**Trigger:** Ethan requested automatic mouse-up selection references during one continuing Codex dictation.
**Symptom:** A live Codex selection captured during dictation could be lost before the recording ends.
**Root cause:** Recording-start context capture calls clearContext after the session has entered recording; tying the mouse-up monitor to that context cleanup would stop it immediately.
**Fix:** LiveSelectionCapture now has a per-recording lifecycle independent of RecordingContextSnapshot; it stores compact selection boundaries and appends numbered references to the final dictated text.
**Commit:** b69b434
**Guard:** Mac Mini direct full-suite gate: 332 tests in 10 suites, including liveSelectionBelongsOnlyToItsRecording and liveSelectionNeedsASelectionGesture. Signed build 329 installed with PID 3283 and deep/strict signature. Physical Codex selection acceptance remains unverified.
---


---
**Date:** 2026-09-22T23:20:37Z
**Trigger:** Ethan reported worse GPT Live recognition and asked for a much smaller set of useful chat and dictionary hints, with an independent Opus 5.5 review.
**Symptom:** Installed build 327 had recent Codex excerpts enabled and sent all 82 stored Vocabulary words as keywords on a sampled recording; the static prompt normalized to absent. Context and keyword counts established payload shape, not recognition quality. No paired human-reference comparison existed.
**Root cause:** No single cause of the subjective word errors was proven. A 14-day, 2,283-completed-transcript read found 47 dictionary terms absent from recognized output, but that cannot distinguish irrelevant terms from rare spellings the model missed. Recent Scarlett WAV levels did not show a broad microphone-level collapse. The optional Codex reader can synchronously read log tails on the recording-start path, although its latency contribution has not been measured.
**Fix:** Ethan's `VIPPRecentTranscriptContextEnabled` preference was switched off for new recordings, so the current whitespace-only static prompt produces no prompt field. Build 328 introduces an OpenAI-only `VIPPExcludedOpenAIKeywords` filter. His personal setting is configured to send 35 reviewed terms once build 328 is installed, while preserving all 82 SwiftData rows and the unchanged non-OpenAI paths. Missing exclusions retain the previous full list; previously unseen additions are included. Frozen realtime and completed-audio fallback inputs share the selected list. No private word list enters source or logs.
**Commit:** Build-328 native release source `33c4c7f15875198a7f694615a104d641f349e39d`.
**Guard:** On the Mac Mini, all 46 named focused context/Codex tests passed, including two new shortlist guards. Two canonical focused selections for mandatory Primary/Next/HUD guards stalled before any named test and were not counted; the exact-commit/build-328 canonical full action also stalled at zero named tests. Its freshly built bundle passed all 329 named tests in 10 suites with the documented disposable MediaRemoteAdapter framework-resource staging, including Primary isolation, both Next-route guards, HUD-only streaming and the new shortlist tests. A synthetic, non-private GPT Live probe accepted a 1,024-character prompt and separate two-keyword and English fields, emitted 15 deltas, completed non-empty, and returned a non-empty `gpt-transcribe` fallback; this proves protocol acceptance, not better recognition. The separate signed Release archive SHA-256 is `5f4ba9cfee2baaca553c9364258049637e89d9594c69906fd8e7e293ca28c682`; executable SHA-256 is `e43c8bc15363515a9876b358ccb175e5a2917a23953489bb4961e36c300248c1`; CDHash is `ebb514fde6df236e10f32c68d8ec6f067c132593`. Deep/strict signing, Automation and microphone entitlements, build number 328, new PID 5103, 82 preserved Vocabulary rows, 47 configured exclusions and unchanged official VoiceInk executable hash all verified. Build 327 is retained as a verified rollback archive. A natural post-install Primary recording connected GPT Live, emitted a first partial, finalized 122 characters, posted paste and one HID Enter, and removed its pipeline; visible destination acceptance and recognition-quality improvement are not established. The disabled-context branch does not emit a keyword-count log, so the 35-keyword claim follows the installed code plus live defaults/store counts, not captured request telemetry. The learnings skill validates. Compare same audio to human-corrected references before claiming an accuracy gain.

---
**Date:** 2026-09-09T17:48:58Z
**Trigger:** Ethan asked for a self-contained VoiceInk++ repository including the YouTube/Chrome extension and agent setup.
**Symptom:** Public VoiceInk++ setup referenced a YouTube workflow whose companion source was absent.
**Root cause:** The Chrome extension, native host and menu app lived in a separate local project; its build also defaulted to a personal signing identity and generated an icon with undeclared Pillow.
**Fix:** Bundle the companion, tests, icon and agent guide under companions/youtube-bridge; default to ad-hoc signing, include the artwork generator separately, and serialize installer paths as JSON/plist.
**Commit:** 7b070b2246cf789d2376ca6629b217634ca66cd2
**Guard:** Run scripts/test.sh and build the copied standalone folder on the Mac Mini; verify host/app signatures and installer paths containing spaces, quotes and ampersands. Public main does not yet emit the optional preserving-playback event.
---

---
**Date:** 2026-09-09T00:46:02Z
**Trigger:** Ethan asked to keep VoiceInk warm and retry directly from the floating transcription-failed message.
**Symptom:** Genuine provider failures retained the WAV but exposed no retry action in the floating error; intermittent startup delay was suspected to be App Nap.
**Root cause:** The error panel supported one action (normally Copy), and the recording pipeline retired its failed session without an engine-owned retry entry point. AppNapGuard already holds userInitiatedAllowingIdleSystemSleep for the app lifetime; installed builds 326 and 327 both logged it active. This investigation did not establish App Nap as the remaining delay cause, and no additional microphone/network warming was justified.
**Fix:** Build 327 adds Try again beside Copy for genuine pre-delivery transcription failures. The one-shot, generation-bound offer creates a unique WAV copy and fresh History/session/queue identity from the failed recording's frozen request, original context snapshot, raw/no-Return policy and existing Primary/Next destination. It uses the ordinary completed-file provider path (GPT Live's existing gpt-transcribe fallback), never microphone/media startup or a retired streaming socket. The original failed row/WAV remain pinned; a successful retry copy follows ordinary retention. Canceled, Won't-paste, completed/delivery-error, stale-reset and assistant-follow-up jobs cannot acquire a retry. Old notification timers/actions cannot dismiss or invoke a replacement panel.
**Commit:** Native implementation 559e289ced58f41d01714fbda8892bf271ff4a2b and final guards aab8d58e287213395be3c081cb3e9d486b0b0f18; privacy trace receipt c34c606.
**Guard:** The final native source/build 327 passed all 18 selected tests and all 327 named tests in 10 suites through canonical Xcode actions on the Mini. The separately built/signed Release has executable SHA-256 617b8cfe7618bb094ecbd3065b893f2551b4dc93644e6635d0124ceb29cc1255 and CDHash 8475ff1a23a9fbad20a4fd00b164cd4607b8746d; archive SHA-256 9d575e3e2eb5025ece3036e2611d031d0ad6dfb073cc030a652078d11ef667d5. Installed once after delivered five-second warning, repeated idle checks and cooperative quit; PID 56067, deep/strict signature, Automation/audio-input entitlements and unchanged icon verified. Build 326 is rollback; official VoiceInk, OBS and Agentic Mouse were untouched. The preview's expected popup/action was not verifiable through the available UI controller, so no manual button or real failed-recording retry acceptance is claimed. A real retry remains to be checked without deliberately disrupting network/audio. The trace filter retains opaque retry lineage only; the Mini fixture accepted its metadata, excluded three content lines and routed provider failure to redaction. The app's independent readiness gate rearmed on ordinary input at 01:46:08 London; a false startup receipt alone is not a broken mouse receiver. A natural Razer run on installed build327 at 01:47 London logged startOnDown, consumedStartRelease, later armed/primaryOnRelease, 128 final characters, normal Primary paste/one HID Return and pipeline removal. This ordinary lifecycle trace is not failed-recording retry or visible-send acceptance.
---

---
**Date:** 2026-09-08T23:46:45Z
**Trigger:** Ethan authorized installing the start-only button-down mapping and giving feedback after installation.
**Symptom:** Native build 326 readiness alone did not establish that the physical mouse transport was active or that the initiating release was harmless.
**Root cause:** The native receiver and Karabiner's two source-tagged bindings are independently installed layers; a ready socket cannot prove the live mapping, and application edge timestamps do not measure physical switch latency.
**Fix:** The mouse owner activated only Corsair F19 and lower Razer F22 down/up commands after Ethan explicitly superseded pre-install capture. Independent readback deep-equals that candidate (SHA-256 9e481c4ad90fb493dd1112a536468c60c1d5ac92b30a1600eadbfc7b7e3fe177), with the unlocked-session lease and retired upper F21 preserved. No further native rebuild or restart was needed.
**Commit:** Native implementation 7f8297d0d3f8b71cf05f5b1c9781cd1314a37faa, signed build 326; activation evidence is separate from the native release.
**Guard:** A natural Corsair recording logged down/startOnDown, up/consumedStartRelease, later down/armed, then up/primaryOnRelease and the unchanged 0.45-second stop window. Nonempty finalization, Primary paste/one HID Return, completion and pipeline removal followed. HUD receipt was 4 ms and first PCM 127 ms after the accepted down handler on this application-fallback run; these are not switch-to-pixel measurements or a like-for-like benchmark. This establishes the observed Corsair start/stop edges, not Razer, multi-click/paused/pending/paired/context-menu/Next/lock acceptance, subjective snappiness, or independently visible submission. Keep the broad physical checks open without reinstating the explicitly superseded pre-install gate.
---

---
**Date:** 2026-09-08T23:29:25Z
**Trigger:** Ethan confirmed that only Start should move to physical button-down; all other actions stay on release.
**Symptom:** The release-only mouse chord waits for finger-up and also invokes VoiceInk's modifier pre-chord capture before the final start reservation.
**Root cause:** A stateless move of that chord to down would move Stop and every gesture too. Source-tagged down/up lifetime is needed to select one edge without changing the existing Primary classifier; the initial up and an overlapping near-simultaneous companion press must not become a later Stop.
**Fix:** Build 326 adds a strict four-field Karabiner datagram receiver, independent per-source cycles, stable capture-start identity, serial ingress timing, bounded queues, ordered reducer entry without waiting for audio startup, and receiver/session generation guards. Only fully idle down starts; its up is consumed; all non-idle gestures remain release actions. Public early session observation and positive ordinary input gate commands; lock/wake invalidates queued input and uncommitted mouse starts without canceling established capture or independent keyboard gestures. Primary/Next delivery routes are unchanged. The signed native build is installed and logged ready=true after ordinary input, with build 325 preserved for rollback. The mouse mapping remains a separate attended activation/acceptance boundary, so no physical latency improvement is claimed yet.
**Commit:** 7f8297d0d3f8b71cf05f5b1c9781cd1314a37faa; build 326 executable SHA-256 35b61a350c2cd4928b954283033fa04d16ae98946503c23131ef1da63c17f863, CDHash 0520a273fa12b4b0ee0315b7eaa60f7b3fcaa2a2.
**Guard:** All 31 final focused tests and all 322 named release tests in ten suites passed the canonical Mini runner; 376 native/test/project files matched the tested snapshot. Sixteen new tests cover protocol, source cycles, paired holds, slow startup, order, socket ownership, generation changes, zero-length datagram draining, lock/wake and keyboard independence. The separate ordinary Release has no XCTest payload and passes deep/strict signing with outer Automation/audio-input entitlements. The delivered five-second warning and idle checks preceded one cooperative quit and one replacement; a timed-out quit observer was reconciled against the actual absent PID before resuming, never force-killed or blindly retried. The original VoiceInk app and active OBS were unchanged. Metadata filter tests and skill validation passed. Require attended source down/hold/up and real start/release/gesture/context-menu/Next/lock acceptance before claiming the mouse behavior shipped end to end.
---

---
**Date:** 2026-09-05T21:37:00Z
**Trigger:** Complete the approved GPT Live context cleanup, including signed local installation and live follow-through.
**Symptom:** The leaner policy needed proof in the installed app, including the correction for Codex's native final-answer metadata rather than channel-only fixtures.
**Root cause:** Context size, exact source eligibility and transport success are separate acceptance boundaries; none alone proves recognition accuracy.
**Fix:** Signed build 324 from 516434f40b46721222c74e5218aed13c9c47ce57 is installed. It retains the two-excerpt/400-character optional context policy and native phase=final_answer support, with no History fallback. Both guarded updates during this task used delivered five-second notifications, repeated idle checks, cooperative termination and recoverable prior bundles; neither started a recording. The original dirty worktree, all seven Mode configurations, exact-delivery/context toggles, main-window bounds, official VoiceInk executable and active OBS capture were preserved.
**Commit:** 516434f40b46721222c74e5218aed13c9c47ce57; this entry is verification-only.
**Guard:** The exact build-324 canonical Mini gate named and passed 301 tests in nine suites after 22 focused tests; all 372 native/project/test source files matched the committed local tree. The separate ordinary Release has no XCTest payload/dependency, passes deep/strict signing and outer Automation/audio-input entitlements, and has CDHash 7a1b81c196500c50faffb320dd59ecadbbfa2162, executable SHA-256 a54ecf4133c43bf0bcf61e570e853f18989213c77ccb2603db1dadf1a6ebe5f0 and archive SHA-256 c55b65bd051064581d9ebd83c8af5ec21a4643a0007769fbb7f1dfc721be1d10. At 22:34 London a real no-Codex-context recording logged recentEntries=0, codexMessages=0, promptChars=0, keywords=82 and completed normally. At 22:35 a real Codex recording logged one included excerpt, contextChars=182, promptChars=182 and keywords=82, connected, produced realtime partials, finalized in 0.536 seconds, issued normal Primary delivery/Return and removed its pipeline. These are runtime/protocol facts, not a human-reference accuracy score or visual acceptance of every delivery route. A controlled recognition comparison remains separate work; user-supplied examples are not required to begin that evaluation.
---

---
**Date:** 2026-09-05T21:27:00Z
**Trigger:** Follow through the approved context cleanup against the installed runtime and actual current Codex log schema.
**Symptom:** Build 323's first physical recording used one 190-character excerpt and all 82 keywords, streamed successfully, finalized in 0.607 seconds, issued Primary paste/Return and removed its pipeline. However, the new channel-only filter also excluded actual final assistant replies.
**Root cause:** Current native Codex message metadata uses phase=final_answer or phase=commentary, not channel. A bounded metadata-only audit found 151 commentary and 14 final-answer messages with no channel field. Synthetic channel-only fixtures validated the assumed schema rather than the real producer.
**Fix:** Build 324 accepts explicit native phase=final_answer, or legacy channel=final only when phase is absent, and rejects missing, unknown, malformed or contradictory metadata. Two new regressions use the observed producer shape without copying private chat text. All compact-context, dictionary, language/delay, snapshot and delivery boundaries remain unchanged. Update the research and failure guidance so future parser work verifies producer metadata first.
**Commit:** This build-324 correction to 0c09528220769cb27491a05e3770832b3ec2cf3b.
**Guard:** Canonical Mini focused action named and passed all 22 selected tests in two suites, including native-phase acceptance, progress/conflict rejection, compact context, Primary/Next and HUD guards. Build 323 had separately passed all 299 tests, signing, entitlements, one guarded installation, unchanged Mode-config hash and official-app hash; those results do not substitute for the new build-324 full release gate. The 1024-character live/completed synthetic protocol probe remains valid because transport parameters are unchanged. No human-reference recognition gain is claimed.
---

---
**Date:** 2026-09-05T21:09:00Z
**Trigger:** Ethan approved cleaning up GPT Live context and requested a bounded Fable consultation without excessive usage.
**Symptom:** Build 322 could spend nearly its entire prompt allowance on four excerpts plus 346 characters of framing, include assistant progress, and fall back to unrelated same-Mode dictation History.
**Root cause:** Role-only filtering did not distinguish final replies, Mode identity did not prove conversation identity, and candidate-count logs overstated messages surviving budget fitting. These policy defects are verified; their contribution to recognition errors is not measured.
**Fix:** Build 323 sends at most two 160-character whole-word excerpts from the proven active Codex task, allows assistant text only with explicit final channel, deduplicates across roles, and uses a compact quoted array with a 400-character optional-block cap. The normalized static prompt retains precedence within 992 characters; Vocabulary remains separate and frozen, as do English/xhigh and realtime/fallback parity. Missing exact context sends no History, and the shipping app contains no History-context query. The retired pure policy and all its comments remain test-only regression fixtures. Logs report post-fit counts and normalized prompt length. Setting help and the research/failure guidance describe the new boundaries.
**Commit:** This build-323 release source.
**Guard:** The Mac Mini canonical focused action named and passed all 48 selected tests in three suites, including five new compact-context regressions plus mandatory Primary/Next/HUD guards. A synthetic, silent-to-the-speakers provider probe passed session.updated, 28 deltas, nonempty live completion and gpt-transcribe fallback with the same 1024-character boundary prompt. Skill validation and diff checks pass. The full exact-commit release gate and installed runtime checks are still required; no human-reference accuracy gain is claimed.
---

---
**Date:** 2026-09-05T20:08:38Z
**Trigger:** Ethan questioned transcription quality, excessive context, and the current GPT realtime model, and requested research-backed comments for future agents.
**Symptom:** Bounded requests and successful live transport had been verified, but no paired human-reference evaluation established that four Codex excerpts or same-Mode History improved recognition.
**Root cause:** The installed Modes use gpt-live-transcribe, English and xhigh with enhancement disabled. Context is optional topic guidance, not a conversational voice-agent instruction stack. Codex selection admits assistant commentary; History can cross conversations sharing one Mode and repeat earlier recognition errors. These are verified policy limitations, not a proven cause of the reported word errors. Local context-resolution logs can occur twice for one session.update, and pre-budget candidate counts do not prove final included-message counts.
**Fix:** Added a dated official-source research reference, routed the learnings skill to it, and added adjacent model, context, request-lifecycle and fallback comments. Keep Vocabulary separate, distinguish local caps from documented limits, and require identical-audio human-reference comparisons before claiming a quality gain. No executable source, prompt bytes, active settings, installed binary, or audio state changed.
**Commit:** 34adfbeb64861182ce7c1facba706e59208941fc
**Guard:** Verified all five touched Swift files retain identical non-comment lines; skill validation, local-reference checks and diff whitespace checks passed. Build-322's bounded 18:00–21:01 London sample had 87 connections, zero dropped-audio drains, 80 nonempty live finals and seven empty finals taking fallback. Prompt max was 990 characters with 82 frozen keywords. Quiet but nonzero retained audio in the empty cases does not establish spoken content; transport metrics and nonzero error-string lengths are not recognition accuracy. Read .agents/skills/learnings/references/openai-transcription-quality.md for sources, exact sample limits and the still-unperformed quality comparison.
---

---
**Date:** 2026-09-05T13:08:32Z
**Trigger:** Ethan heard repeated recording-start chimes, then identified Razer Previous/Next Change holds as the trigger and transferred this collision fix to the Corsair/Karabiner task.
**Symptom:** Razer 8 could open VoiceInk's recorder; Razer 5 could cancel it or produce only its start sound while navigating/staging in VS Code.
**Root cause:** A listen-only modifier trace captured Control, Control+Shift, Control+Shift+Option, then Hyper (adding Command) within a fraction of a millisecond. The three-modifier intermediate state matches VoiceInk's Primary shortcut. The same event sequence correlated with an idle Primary start, then cancellation during startup while VS Code was focused. Source PID zero identifies the HID/virtual-HID path, not a particular physical device by itself; Ethan supplied the Razer 5/8 reproduction. This was not a microphone-refresh loop or the unrelated Codex completion-sound hook.
**Fix:** Investigation only. Sent the evidence and physical reproduction to the existing mouse task at Ethan's request; do not claim the collision repaired. Preserve immediate Primary start, stage-on-release, both mice's independent readiness/Undo bindings, and the completion hook. No native VoiceInk source, installed binary, mouse setting, or shared audio state changed.
**Commit:** None; observed on build 322 from 5aff67de334376ecaef2295d4f79127a11bc9764.
**Guard:** Correlated passive modifier metadata with the existing privacy-safe recording trace; no synthetic input was sent. Build 322 also produced first PCM, nonzero streaming chunks, realtime partials, and completed Primary delivery in ordinary installed recordings. A physical Bose/Scarlett round trip remains unverified.
---

---
**Date:** 2026-09-04T22:32:31Z
**Trigger:** Ethan confirmed a VoiceInk++ restart restored capture after his Bose output auto-switch round trip and asked for an automatic capture refresh and release.
**Symptom:** The output watcher logged Scarlett-to-Bose at 22:35 and Bose disconnect at 22:58, matching the failed process's input-format event. Subsequent GPT Live requests connected but captured zero PCM and header-only WAVs, then failed with empty-buffer/HTTP 400 errors. The user-restarted build 321 produced real partials and non-zero streaming chunks again.
**Root cause:** Device-list observation and matching input ID/ASBD/nominal rate were insufficient capture-validity boundaries: default input/output/system-output changes were not observed, an unchanged format could acknowledge a stale unit, and successful AudioOutputUnitStart was accepted without a single audio buffer. The exact internal HAL failure was not independently reproduced; the route/acceptance gaps are verified from source and incident evidence.
**Fix:** Build 322 observes all system audio-route/device-list edges, invalidates capture with a generation that survives changes during setup, coalesces idle refresh work, and refreshes immediately when Start beats that idle timer. Active/paused capture keeps its WAV and stream until normal stop. A serial-queue first-PCM confirmation accepts silence immediately and fails locally after two seconds without audio, closing the callback gate/unit before file disposal and leaving the next start able to rebuild. No system device/rate, playback rule, provider request, dictionary or switching script is changed. The learnings skill routes audio incidents to a focused recovery reference and the privacy trace includes only new capture-state metadata.
**Commit:** 5aff67de334376ecaef2295d4f79127a11bc9764
**Guard:** The canonical Mini runner named and passed 17 focused tests, then all 294 tests in 9 suites on the exact build-322 source. The separately built release contains no XCTest payload/dependency; deep/strict signature and outer Automation/audio-input entitlements pass. Installed build 322 has CDHash f2078a6d29e5fd45070da637cc2394742cd573df and executable SHA-256 37048461b44693670fce2f757a40589d86ce2ebe74b114ac80c296d6ec021397. The signed archive SHA-256 is 8d0a11081cfa96fba64d317d14033cd2ebda190e64de2cb220558597f56fe75d. A delivered native five-second notification preceded one cooperative replacement, build 321 remains recoverable, the official VoiceInk executable is unchanged, and the new process launched inactive/unhidden with its prior window bounds. Seven trace-filter positive/privacy-negative fixtures, shell syntax and skill validation passed. Installed first-PCM and a physical Bose/Scarlett round trip remain acceptance checks; the protected OBS recording was not interrupted for testing.
---

---
**Date:** 2026-09-04T22:08:29Z
**Trigger:** Ethan: Emergency, HTTP 400 on every transcription.
**Symptom:** On installed build 321, successive GPT Live sessions connected successfully but stopped with receivedChunks=0, sentChunks=0 and receivedBytes=0. The provider rejected the empty commit; completed-audio fallback also returned HTTP 400. Two correlated retained WAV files were 4096-byte headers with zero audio bytes and zero duration.
**Root cause:** The observed failures originate before transcription: no microphone samples reach either the WAV or streaming callback. A selected Scarlett input stream-format notification at 22:58 preceded a fresh 48 kHz AUHAL setup, so this occurrence cannot be explained solely by the old missing-format-listener defect. Why the rebuilt capture produced no samples remains unverified; the setup log is not proof of working capture.
**Fix:** Diagnostic evidence only; no runtime restart, provider/settings change, hardware-rate write, or source fix performed. Preserve OBS and the shared audio device. A VoiceInk++-only restart is a proposed recovery step, not a proven permanent repair.
**Commit:** None; incident observed on bd7ded77e69debf00a43876d72b96c233b758e9d/build 321.
**Guard:** Require non-zero captured WAV audio and streaming chunk/partial evidence after any recovery. All seven live Modes resolve English GPT Live; request-context counts remain within the existing prompt/keyword bounds. Do not call an HTTP 400 a provider outage or assume a format-triggered rebuild succeeded from initialization alone.
---

---
**Date:** 2026-09-04T21:37:00Z
**Trigger:** Ethan explicitly removed the idle accidental-double-click requirement: one click should start immediately, with multi-click detection needed only while VoiceInk is already recording, paused, or transcribing.
**Symptom:** Build 320 correctly overlapped reservation with the original 450 ms deadline, but that intentional start-decision window still delayed the recorder HUD. The earlier build-305 idle double-click prevention contract no longer matched Ethan's preference.
**Root cause:** `handlePrimaryIdleStartPress` scheduled a decision timer for every prospective start, even when there was no pending result whose Won't paste gesture needed disambiguation.
**Fix:** Commit bd7ded7 consumes and commits a fully idle start reservation in the same handler turn, without scheduling the decision sleep. Only a real pending transcription retains its original bounded new-recording versus Won't paste decision and the build-320 reservation/deadline overlap. The sub-90 ms duplicate-chord filter, stale/canceled reservation guards, FIFO continuation, passive Next-only input capture, and recording/paused/pending completion gestures remain unchanged. Start is not counted as a recording-time stop click. Updated the canonical instructions and learnings skill to prevent restoring the superseded startup delay.
**Commit:** bd7ded77e69debf00a43876d72b96c233b758e9d
**Guard:** The new `idlePrimaryStartsWithoutSchedulingDecisionSleep` proves immediate same-turn commit with no sleep call, both with no HUD and with an ineligible stale HUD. The revised parameterized start test proves only a real pending transcription waits; the pending-result deadline, cancellation-during-reservation, duplicate, paused/quadruple, Primary/Next, queue, and realtime-HUD guards also pass. The Mac Mini canonical focused action named and passed 17 tests, then the exact build-321 commit named and passed all 287 tests in 9 suites. The separate signed Release app has no XCTest payload/references and is installed with CDHash 9b1aecd12d81da2884647920922cbcd019e9023b, executable SHA-256 6fd20ff1bd4338d2cafdb3c45a282e048d18858157849d02b415709ccf06b4f3, deep/strict validity and Automation/audio-input entitlements. The five-second native warning preceded cooperative quit and one swap; build 320 is preserved for rollback, official VoiceInk remains byte-identical, and the app is running non-hidden. Physical startup/HUD latency and recording-time double-click acceptance on build 321 remain pending; removing the timer does not prove zero microphone, Accessibility-capture, event-dispatch, or OS latency. The updated skill validates and its search helper finds the explicit superseded-startup entry.
---

---
**Date:** 2026-09-04T21:19:00Z
**Trigger:** Ethan reported intermittent slow recording starts and asked for a safe speed improvement without breaking recording.
**Symptom:** Three bounded build-319 examples took 670-960 ms from the handled Primary press to captured microphone input. The deliberate idle double-click decision accounted for 450 ms; microphone startup after commit accounted for 154-261 ms. GPT Live connected later, after local audio capture had already started.
**Root cause:** `handlePrimaryIdleStartPress` awaited reservation and passive Next-only input capture before `schedulePrimaryStart` began a fresh full debounce sleep. Reservation work and MainActor task scheduling therefore extended the intended decision window. A read-only idle sample showed the main thread waiting normally in AppKit, and VoiceInk CPU returned to zero; this investigation did not establish a System Events stall or a memory leak as the startup cause.
**Fix:** Commit 22c2cf9 captures an absolute `ContinuousClock` deadline before reservation, then sleeps only until that original deadline. Reservation and task-queue time count inside the existing 450 ms decision window. The same generation, reservation, cancellation and ownership checks remain mandatory, and no microphone, media or recorder UI starts early. This does not eliminate the intentional double-click window or promise a fixed OS microphone-start latency.
**Commit:** 22c2cf95a1645b24004a284149d5602c8f9686cc
**Guard:** The deterministic `idlePrimaryReservationUsesOriginalStartDeadline` regression advances an injected clock through 0, 250 and 800 ms of reservation work and proves the deadline stays fixed, no early UI/audio commit occurs, and exactly one start follows decision release. The canonical Mac Mini focused action named and passed 11 tests, including duplicate-source suppression, cancellation while reservation awaits, Primary/Next ownership, and realtime HUD isolation. The exact build-320 commit named and passed all 286 tests in 9 suites. Its separately built Release app contains no XCTest payload/references and is installed with CDHash 63ab397c38a60555206b9f19176249a1aca96266, executable SHA-256 c77f62b4d6cda037ca572a3837b08433f28937c87c53997de83a8ab38cfef460, deep/strict validity and Automation/audio-input entitlements. The five-second heads-up preceded a cooperative quit and one replacement; build 319 is retained for rollback and official VoiceInk remained byte-identical. Subsequent physical input produced a 451 ms handled-press-to-commit window despite 209 ms of reservation work, directly proving the overlap. A normal recording connected realtime, emitted a partial, finalized, issued Primary paste/Return and removed its pipeline; a later recording-time double-click finished clipboard-only without paste or Return. The idle accidental-double-click physical check and Ethan's subjective latency acceptance remain pending. These bounded examples do not prove an overall latency percentile or zero OS/input-dispatch delay.
---

---
**Date:** 2026-09-04T20:25:00Z
**Trigger:** Ethan asked whether recent chat context can displace his realtime dictionary when the request is too long.
**Symptom:** The shared phrase "prompt limit" obscured whether Vocabulary and recent messages compete for the same budget.
**Root cause:** They are separate request fields: `OpenAITranscriptionConfiguration.realtimeSessionUpdate` sends the frozen Vocabulary as `keywords`, while static guidance plus optional Codex/History messages use `prompt`. The completed-audio fallback reuses the same snapshot as separate `keywords[]` and `prompt` fields. Chat composition drops oldest whole entries and cannot remove keywords. Vocabulary has its own 100-term normalization cap; excess terms are currently omitted without a visible warning, so never promise unlimited dictionary delivery.
**Fix:** Investigation only; retained the signed build-319 binary. All seven live Modes still select English GPT Live, recent context is enabled, and the 82 stored Vocabulary terms were unique and passed keyword validation. New dictionary edits take effect on the next recording-owned snapshot, not an already-open realtime session.
**Commit:** 4cf59e5 (audited installed build 319); a796137 (prompt reserve)
**Guard:** Existing `realtimeAndCompletedAudioFallbackReceiveTheIdenticalFrozenPrompt` and `recentHistoryNeverPromotesTermsIntoVocabulary` pin field separation and snapshot parity. The preserved 2026-09-02 23:46:19 recording trace proves `codexMessages=4 promptChars=959 keywords=82`, GPT Live connection in 0.912 seconds, a first partial, and non-empty finalization in 0.670 seconds after stop. This proves bounded Codex-context streaming, not guaranteed recognition of a particular dictated name. No transcript, prompt, dictionary list, or task identity was copied into this evidence.
---

---
**Date:** 2026-09-02T18:38:30Z
**Trigger:** Ethan asked for a four-click Primary gesture that finishes normal paste without the configured Return/Enter, including while the newest result is still transcribing.
**Symptom:** Primary already distinguished single-stop, double-click **Won't paste**, and triple-click Pause, but there was no same-gesture way to keep normal paste and suppress only auto-send. A pending transcription could also finish the provider between clicks and freeze the intermediate clipboard-only choice before click four arrived.
**Root cause:** Completion owned only the normal-versus-clipboard-only axis. It had no per-session auto-send disposition and no bounded decision gate spanning an eligible pending result's click sequence, so a one-shot no-auto-send finish could not survive asynchronous provider completion without becoming a global setting or a new destination route.
**Fix:** Commit c8d85a6 adds a separate session-local `RecordingAutoSendDisposition`, freezes both completion axes together after the provider and before Mode effects, and binds pending clicks to the click-one session through one replaceable bounded gate. Recording click three still pauses; click four inside the same continuous gesture finishes through ordinary `primaryCurrentInput` paste with auto-send suppressed once. A pending-result quadruple preserves that session's existing destination, and a fifth press is consumed. Fresh paused single/double behavior, idle start debounce, the sub-90 ms hardware duplicate coalescer, media ownership, and Primary's structural exclusion from exact delivery remain unchanged.
**Commit:** c8d85a6
**Guard:** The canonical Mac Mini focused action named and passed all 17 selected tests, including teardown/cancel release of the pending decision gate, active and pending quadruples, fifth-click suppression, paused behavior, duplicate-source coalescing, media restoration, queue policy, Primary isolation, second-chance delivery, and realtime HUD-only behavior. Exact release commit 4cf59e5/build 319 then named and passed all 285 tests in 9 suites. The separate signed Release artifact contains no XCTest payload and is installed as PID 65485 with CDHash fae5f79158ae57d4ef0a94f6abd0ae3c3461da17, executable SHA-256 bf9e99b59bd4ceddc24cf86aa14a13ece062d2d1bb5d2836cea4c3626d451b3b, deep/strict validity, and Automation/audio entitlements. Build 318/CDHash 53240e0d396feb71232735c20e7ee191f6e54354 is preserved as rollback, and `/Applications/VoiceInk.app` remains unchanged. Physical quadruple, fifth-click, and recording-time Escape pass-through checks remain pending and must not be inferred from automated tests.
---

---
**Date:** 2026-09-02T11:47:57Z
**Trigger:** Ethan asked that Escape never cancel a voice recording or otherwise interact with VoiceInk++, because he normally presses Escape for the foreground app.
**Symptom:** While any recorder panel was visible, bare Escape was registered by VoiceInk++'s global recorder-panel monitor, swallowed before the foreground app could receive it, and used to cancel the active recording.
**Root cause:** A missing Cancel Recording preference was interpreted as an implicit `defaultRecorderCancel`, and `RecorderPanelShortcutManager` injected the internal `recorderPanelEscape` action. Legacy stored/imported Escape values could also revive the same ownership. This supersedes the 2026-07-11 single-Escape cancellation contract and the build-275 default-Escape persistence contract.
**Fix:** Commit 0dd7874 removes the implicit/default and internal Escape routes. One pure `RecorderPanelShortcutPolicy` now registers only an explicitly configured non-Escape cancel shortcut plus eligible Option-number Mode shortcuts; legacy stored Escape is runtime-unbound without rewriting user bytes, imported Escape is cleared, and Settings exposes the red X or an explicit non-Escape shortcut instead of a default Escape binding.
**Commit:** 0dd7874
**Guard:** The canonical Mac Mini focused action named and passed 16 tests covering bare-Escape exclusion, explicit non-Escape cancellation, legacy storage/import, shortcut-capture restoration, Primary modifier forwarding, and mandatory Primary/Next/realtime-HUD routes. The exact build-318 commit then named and passed all 279 tests in 9 suites. The separate Release artifact contains no XCTest payload and is installed as PID 73948 with CDHash 53240e0d396feb71232735c20e7ee191f6e54354, deep/strict validity, and Automation/microphone entitlements; `/Applications/VoiceInk.app` remains byte-identical. A physical recording-time Escape pass-through check remains pending and must not be inferred from source or automated tests.
---

---
**Date:** 2026-09-02T00:07:00Z
**Trigger:** Ethan asked to trim GPT Live prompts below the provider character limit with a small safety net.
**Symptom:** Build 316 enforced GPT Live's exact 1,024-character rejection boundary as its production limit. Although tested at the documented maximum, that left no reserve for a provider-side counting or envelope change.
**Root cause:** The provider hard maximum and VoiceInk++'s safer production cap were represented by the same constant, so callers and tests could not prove that every realtime and completed-audio request stayed deliberately below the rejection boundary.
**Fix:** Commit a796137 separates GPT Live's 1,024-character hard maximum from VoiceInk++'s 992-character production cap, leaving a 32-character reserve shared by realtime and completed-audio fallback. Structured Codex and History context still drops the oldest whole entry when the frozen prompt does not fit; it is never sliced into invalid JSON.
**Commit:** a796137
**Guard:** The canonical Mini focused action named and passed 42 tests, including the new hard-maximum/reserve checks and the complete Codex/recent-context suites plus mandatory Primary, second-chance, Next, and realtime-HUD guards. The exact build-317 commit named and passed all 276 tests in 9 suites. The separate artifact contains no XCTest payload or references and is installed as PID 14396 with CDHash 3658068fb01054336b7129026b1b64a1fb9b129c, deep/strict validity, Automation and microphone entitlements. A physical Codex-frontmost recording must still prove `codexMessages > 0`, `promptChars <= 992`, GPT Live connection, first partial, final delivery, and cleanup.
---

---
**Date:** 2026-09-01T23:39:47Z
**Trigger:** Ethan reported that VoiceInk++ was again not transcribing his voice in realtime.
**Symptom:** With Codex frontmost, build 315 showed no realtime HUD words; stop still produced and pasted a completed batch transcript, so the failure looked intermittent and app-specific.
**Root cause:** Privacy-safe live logs proved the active Codex context expanded session.audio.input.transcription.prompt to 1,484-1,524 characters. GPT Live rejects any prompt above 1,024 before streaming connects, then the existing completed-audio fallback masked the startup failure.
**Fix:** Commit 4b59919 shares the provider 1,024-character cap across realtime and completed-audio composition, bounds each of four Codex messages to 160 characters, keeps whole structured entries only, and adds a provider-visible four-message regression. The OpenAI probe now exercises exactly the same 1,024-character prompt on both paths.
**Commit:** 4b59919fa972364d7c5d0cb6665ead4c7789764c
**Guard:** The canonical Mini focused action named and passed 42 tests across the complete Codex/recent-context suites plus realtime-HUD, Primary, second-chance, and Next ownership guards. The exact build-316 commit then named and passed all 276 tests in 9 suites. The separately built candidate contains no XCTest payload and is installed with CDHash 917642d072ce5b7e133d8c99b6dc48b5a656de79, deep/strict validity, Automation and microphone entitlements. Its first observed physical recording used the History fallback at promptChars=459, connected GPT Live, emitted the first HUD partial, committed 119 characters, pasted, sent Return, and removed the pipeline cleanly. A post-install recording started with Codex itself frontmost must still prove the exact codexMessages>0 path stays at promptChars <= 1024.
---


---
**Date:** 2026-09-01T00:20:00Z
**Trigger:** Ethan asked why VoiceInk++ was not using the last few Codex task messages to resolve dictated references and spelling.
**Symptom:** The opt-in recent-context feature sent only recent VoiceInk History dictations from the same Mode, so a phrase such as "spell it the way this Codex task just used it" had no exact task conversation context.
**Root cause:** The original "recent chat history" request had been narrowed during implementation to VoiceInk's own dictation history. Same-Mode History is a useful fallback but cannot identify one Codex task and can mix unrelated chats that share a Mode.
**Fix:** Build 315 reads Codex's current-process, primary selected-view activity event only while the verified Codex host is frontmost, maps its opaque UUIDv7 thread ID to exactly one native local session JSONL, and freezes up to four bounded user/assistant messages for the recording. System, developer, tool, environment, delegation, draft-composer, and other response items are excluded; prompt content and thread identity are never logged. Exact Codex messages supersede History for that recording, while an unproven/non-Codex boundary fails back to the existing same-Mode History context. This read-only source is structurally separate from Accessibility, paste destinations, Primary/Next routing, and delivery.
**Commit:** 5b2407e
**Guard:** The canonical Mini focused run named and passed all 36 selected tests, including eight `CodexConversationContextTests`, the complete existing recent-context suite, and the Primary current-input, second-chance, and realtime-HUD isolation guards. Parallel full-suite runs exposed pre-existing timer-test scheduling failures; the four affected debounce/gesture tests passed in exact focused reruns, then the canonical serial Xcode action named and passed all 275 tests in 9 suites on exact commit 5b2407e/build 315. The clean separately built artifact is installed with CDHash aeac57290ab06c42b2b3da93a1f266a5b7575ead and executable SHA-256 c87b83a8b1046d1b8f6d9fa14a81e75a66a4e9243c7116cbf94513c1ea738bb9. A privacy-safe live read resolved exactly one frontmost Codex task and four eligible recent messages in 17 ms; three consecutive post-install Primary recordings finalized and delivered without leaving the app busy, but actual dictated-reference recognition remains a physical acceptance boundary. The privacy trace now allowlists only the two new counts-only context categories, and its interrupt cleanup defensively retains the managed stream PID so `set -u` cannot strand the child.
---

---
**Date:** 2026-08-31T22:17:57Z
**Trigger:** Ethan: VoiceInk lagged/froze after Rekordbox opened; investigate the previous failed fix and install the repair.
**Symptom:** After Rekordbox changed the selected Scarlett 18i8 from 48 kHz to 44.1 kHz without changing its AudioDeviceID, VoiceInk++ could connect GPT Live yet send zero chunks and leave a 4096-byte header-only WAV.
**Root cause:** CoreAudioRecorder treated a prepared AUHAL as reusable from initialized state, device identity and availability alone. The same-device stream and nominal sample rates could change underneath that cached callback format.
**Fix:** Commits bb35810 and 02ad154 make build 314 snapshot the prepared AUHAL input ASBD plus nominal rate, listen passively for input stream-format changes, re-read both before reuse, and rebuild only while idle or immediately after stop; the callback never writes the hardware rate or tears down active capture.
**Commit:** 02ad1547bd8425ddff987c5852c3a40ad5b9413a
**Guard:** The exact commit named and passed five focused capture tests and all 267 unit tests in 8 suites on the Mac Mini. Signed build 314 is installed with CDHash 8460a055bd98d296e32d9cc570bf557606e7bd6a and executable SHA-256 e9a9f6e6cfb07128f768e8cfac6242c4a08f8e8ff6fbd036d4c087278c2d469d. Physical 48-to-44.1 kHz Rekordbox acceptance remains pending and must not be inferred from tests.
---


---
**Date:** 2026-08-31T20:50:00Z
**Trigger:** Ethan: Why does VoiceInk crash when I open record box? It just freezes.
**Symptom:** After Rekordbox opened, a roughly 30-second VoiceInk++ recording connected to GPT Live normally but received/sent zero audio chunks. Its retained WAV contained zero audio bytes and only the 4096-byte header. The stop gesture still executed on time; a later sample of the restarted app showed a responsive main run loop, not a System Events wait.
**Root cause:** The recorder last configured the Scarlett's 20-channel input at 48000 Hz. Core Audio logged that same running recorder's input format changing to 44100 Hz at Rekordbox launch, but CoreAudioRecorder.isPrepared checks only the AudioUnit, initialized flag, device identity and availability. It does not validate the cached format, and no selected-device stream-format observer rebuilds it. This is an identified stale-format reuse defect and the leading explanation of the observed zero-audio capture; no deliberate live rate-change reproduction was performed on Ethan's active music setup.
**Fix:** Diagnosis only; no runtime or recording-code change. A VoiceInk restart reconfigured capture at 44100 Hz and the following recording delivered 526 audio chunks and a nonempty result. A future repair should revalidate prepared capture against the actual selected-device format and safely handle format changes without altering Rekordbox's or the system's chosen rate. Do not diagnose this as the older Primary/System Events Return freeze or the new clipboard-only gesture merely because the HUD appears stuck.
**Commit:** none (diagnosis against 4994ebe; capture source last changed in bb0d326)
**Guard:** Correlate CoreAudioRecorder format logs, AUHAL stream-format notifications, streaming received/sent chunk counts and WAV metadata. A live same-device sample-rate-change test and regression coverage remain required before claiming a repair. No app restart, capture cancellation, audio-device write, playback change or Rekordbox UI action was performed by this investigation.
---

---
**Date:** 2026-08-31T18:08:00Z
**Trigger:** Ethan: I should be able to double click to do the won't paste thing while it's transcribing as well.
**Symptom:** A Primary double-click while a stopped recording was transcribing canceled a prospective new recording but left the pending result free to paste.
**Root cause:** With no active microphone session, the engine deliberately reports idle so another recording can start. The idle double-click path only canceled that start reservation. Separately, TranscriptionPipeline captured completionDisposition before awaiting the provider, so changing the session during transcription would still have been ignored.
**Fix:** Capture the newest eligible pending session ID on the first idle press; the second press selects clipboard-only for that same still-newest session before canceling the prospective start. Freeze the session's completion policy after provider success or failure, before Mode effects begin. Keep the existing red HUD, clipboard/history retention, quiet intentional-failure path, single-click start, and playback ownership unchanged. Never claim to undo delivery that already crossed this cutoff.
**Commit:** 6a0991d
**Guard:** Exact build-313 source passed 265 named tests in 8 suites through the documented full-suite fallback after Xcode test discovery and the canonical test action stalled. New tests cover pending double-click, replacement-result rejection, the cutoff, and resolving disposition after provider success/error; the single-click test now covers a pending transcription too. Signed build 313 is installed and running, with CDHash ef7a40f52a7b45abc44c828c2e279594e6700bcc and executable SHA-256 37b2a352937040f13e50065d79336810da0d2719f7253d0b1dfe12d96add3568. Deep/strict signing and outer Automation/audio entitlements verify. Build 312 remains as rollback; the official VoiceInk app and OBS recording process were preserved. Physical transcription-time double-click acceptance remains pending.
---

---
**Date:** 2026-08-30T18:03:12Z
**Trigger:** Ethan report: Transcription pasted, but couldn’t press Return automatically, after the workflow had mostly been working.
**Symptom:** Build 311 usually pasted the transcript but suddenly showed Transcription pasted, but couldn’t press Return automatically; earlier recordings had mostly worked.
**Root cause:** An unrelated Rekordbox full-window Accessibility enumeration wedged the singleton System Events process server-side. The build-304 timeout could kill only VoiceInk++’s osascript client, not cancel the Apple Event already executing inside System Events, so later Primary Return requests queued or failed.
**Fix:** Commit 4a0d794 keeps only Primary current-input auto-send out of System Events: after 220 ms paste settlement it emits one ordinary HID Return down/up, with no retry, app classifier, exact-input resolver, or Accessibility traversal. Exact Next routes remain surface-specific. Build 312 was signed, installed, and physically accepted.
**Commit:** 4a0d794
**Guard:** Exact final source f3c1023 named and passed all 262 tests in 8 suites through the documented release fallback, including Primary isolation, queue-tail, cancellation, bounded-helper, realtime-HUD, and both Next-route guards. Installed PID 14967 verified build 312, deep/strict signing, Automation and audio-input entitlements, CDHash d095143258fa7b58956f60beeecf9b460db4160c, and executable SHA-256 6fbc47f92170cd8966567297cfeabfe2e2f9cbe4beeb39d643d6ca15130f0fdc. A physical 18:59 Primary run logged direct HID Return, delivery return, and session removal; Ethan confirmed it worked.
---


---
**Date:** 2026-08-30T18:03:11Z
**Trigger:** Ethan clarification: after pausing, double-click should do the Won’t paste action, not only while recording.
**Symptom:** After a genuine Primary triple-click paused capture, a paused-state double-click needed to finish the same session as recoverable Won’t paste instead of resuming it.
**Root cause:** The paused shortcut handler resumed on its first press, so it had no bounded second-press decision window and could not distinguish a single resume from the requested double-click clipboard-only finish.
**Fix:** Commit b192820 defers paused single-press resume through the short decision window, makes the second press immediately select the existing clipboard-only no-paste route, and suppresses bounce while asynchronous finalization begins; f3c1023 corrects the final test assertions.
**Commit:** f3c1023
**Guard:** Exact build-312 source named and passed 262 tests in 8 suites through the documented release fallback, including primarySinglePressWhilePausedDefersResumeForDoubleClickDecision, primaryDoublePressWhilePausedFinishesClipboardOnly, primaryTripleClickPausesAndOnePausedClickResumesAfterDecisionWindow, pausedPrimaryDoubleClickSelectsWontPasteWithoutResuming, and the playback/YouTube ownership guard. The signed behavior is installed; physical paused-double acceptance remains pending.
---


---
**Date:** 2026-08-29T23:42:54Z
**Trigger:** Ethan report 2026-08-30: VoiceInk++ voice sync and recording gestures lag heavily; distinguish VoiceInk from Agentic Mouse and revisit prior failed investigation
**Symptom:** The intended 0.45-second Primary decision timers stretched to roughly 0.65-1.2 seconds under pressure, and one otherwise on-time start then paused about 1.39 seconds before streaming preparation. GPT Live finalization stayed about 0.5-0.8 seconds with zero dropped chunks; Agentic Mouse stayed near-idle and neither app showed an accumulating idle resource leak.
**Root cause:** A live sample caught VoiceInk++ main-thread blocked in MenuBarView initialization: @State launchAtLoginEnabled eagerly called LaunchAtLogin.isEnabled, which synchronously queried SMAppService.status over XPC every time SwiftUI reconstructed the menu scene during recorder/HUD invalidation. Severe concurrent system paging amplified the stall, but was not the app root cause. The earlier recorder-panel coalescing fix remained present and did not cover this separate synchronous menu initializer.
**Fix:** Commit 10b8031 initializes the state without I/O, lazily reads launch status once when the real menu appears, and writes it only from the explicit Toggle binding. Build 311 was signed, installed, and relaunched with settings and the official VoiceInk app preserved.
**Commit:** 10b8031
**Guard:** Exact release source passed 260 named tests in 8 suites, including the new menuBarLaunchAtLoginStatusIsLazyAndNotQueriedDuringViewConstruction guard plus Primary, Next, queue, realtime-HUD, and bounded auto-send guards. Installed build 311 verified deep/strict signing, Automation/audio entitlements, CDHash 424df7cc5b6be0960baca86c38e886e2714eb7a7, executable hash f562aace18f4760297d4867f820d25728b1d7fc496b56e7015705a11f0f61a98, and a 3-second idle sample with zero LaunchAtLogin, SMAppService, or blocking XPC frames. Four fully observed post-install Primary recordings physically accepted the fix: the idle decision fired 0.552-0.605 seconds after the press and streaming preparation followed only 0.118-0.143 seconds later, versus the pre-fix 1.39-second stall; recording-time stop decisions fired in 0.452-0.492 seconds, GPT Live finalized in 0.709-0.886 seconds, and every pipeline completed and was removed.
---


---
**Date:** 2026-08-29T21:48:36Z
**Trigger:** Ethan clarified that both Cancel and Won't paste must use only their recorder HUD feedback even when the provider returns an empty/API error.
**Symptom:** Won't paste showed the provider/API Transcription failed banner and error sound when no usable text was returned.
**Root cause:** Provider-failure suppression checked only the session cancel flag; Won't paste uses RecordingCompletionDisposition.clipboardOnly and therefore fell through the ordinary failure notification path.
**Fix:** Treat Cancel and clipboard-only completion as intentional no-delivery exits for failure feedback, while keeping ordinary provider failures visible.
**Commit:** a088b8f
**Guard:** Unit coverage proves the pure failure-recovery branch stays silent when requested, and a source contract requires the pipeline suppression condition to combine shouldCancel() with .clipboardOnly.
---


---
**Date:** 2026-08-29T21:32:45Z
**Trigger:** Ethan asked for Won't paste to resume the YouTube video when VoiceInk++ had paused it.
**Symptom:** Primary double-click Won't paste finished without pasting but left the paired YouTube video paused.
**Root cause:** finishActiveRecordingToClipboard explicitly selected .preserveCurrentPlayback, so Recorder abandoned the recording-owned media pause lease and posted the playback-preserving stop edge instead of restoring the source VoiceInk++ paused.
**Fix:** VoiceInkEngine now finalizes clipboard-only delivery with .restoreOwnedPlayback; the gesture still copies without paste/Return, while Recorder resumes only playback owned by that recording. Updated route logs, terminology, comments, and regression coverage.
**Commit:** a6c0195cf93a76adf816942bfc02dc26df6e0384
**Guard:** The exact build-309 full direct xctest fallback passed 258 tests in 8 suites, including doubleClickFinishRestoresOwnedPlaybackAndUsesNoCancelPath, clipboard-only HUD feedback, capture pause/resume isolation, and owned media lease tests. Signed v2.0.309 is installed with PID 46921, CDHash 8a95f28528dbf7b4ab1a5d4838e6c0185f314d9c, deep/strict validity, and Automation/audio-input entitlements; physical YouTube Won't paste acceptance remains Ethan-observed.
---


---
**Date:** 2026-08-28T22:57:56Z
**Trigger:** Expected clipboard-only double-click completion displayed duplicate error feedback.
**Symptom:** Double-clicking Primary correctly selected clipboard-only delivery and showed the red Won’t paste recorder HUD, but completion also opened a separate copy-failure notification whose error style played the error tone.
**Root cause:** The legacy clipboard-only completion branch still called NotificationManager after the recorder HUD became the expected-route feedback owner; a transient clipboard-write failure selected the notification error style and its escape sound.
**Fix:** Removed the clipboard-only completion notification while preserving clipboard copying, history persistence, logs, and the ordinary recording stop sound. Genuine transcription and provider failures still use their existing error paths.
**Commit:** 47fa09fffbe87c7942cb618508f9ccd5905a78c3
**Guard:** Keep clipboardOnlyCompletionUsesOnlyTheRecorderHUDForFeedback and clipboardOnlySelectionRendersAsRedNoPasteHUDState passing. The complete direct xctest gate passed 258 tests, and signed VoiceInk++ build 308 was installed and verified; final physical double-click acceptance remains user-observed.
---


---
**Date:** 2026-08-26T18:26:13Z
**Trigger:** Ethan reported that the Primary double-click clipboard-only action had no visible UI indication that it registered or would not paste.
**Symptom:** After the accepted second Primary press, the recorder HUD kept showing its ordinary waveform until the delayed clipboard-only finish committed, so the gesture looked identical to normal recording during the click-three window.
**Root cause:** RecordingCompletionDisposition was non-observable and changed only at the final stop boundary; RecordingShortcutModeHandler did not publish the provisional click-two selection and RecorderStatusDisplay had no clipboard-only presentation.
**Fix:** Commit 79dbbed makes the active session completion disposition observable, selects clipboard-only immediately on click two, clears it on click three and alternate/reset boundaries, and renders a red Won’t paste status on every mini/notch recorder panel through committed transcription.
**Commit:** 79dbbede6ce6bfd2aac09f0c5bafad38d2a86684
**Guard:** The exact build-307 Mac Mini bundle passed all 257 named tests in 8 suites through the documented already-built-bundle fallback after canonical TestManager stalled at zero tests. Signed v2.0.307 is installed with executable SHA-256 b6ac8c90fee013cd0b7e2993f6ef0df83bee2679445e953ffc4fd3845b4e1813, CDHash 760f168929bad30b307169f7154dd2c9e2c49d85, deep/strict validity, Automation/audio-input entitlements, and a preserved v2.0.306 rollback. Physical double-click visual acceptance remains pending Ethan’s check.
---


---
**Date:** 2026-08-26T00:15:01Z
**Trigger:** Ethan asked to make discard/clipboard finish more common than Pause and require one Primary press to resume.
**Symptom:** Recording-time Primary double-click paused capture, triple-click performed the recoverable clipboard-only/no-paste finish, and a paused session required another double-click to resume.
**Root cause:** PrimaryRecordingPressCoordinator bound the accepted second press directly to Pause and reserved the third press for clipboard finalization; paused state reused the same deferred single/double classifier.
**Fix:** Commit 8a62fcb makes click two cancel the pending normal stop and defer the clipboard-only finish through the third-press interval, makes click three cancel that finish and pause, and makes the first Primary press while paused resume immediately.
**Commit:** 8a62fcb04ef1ef4ef6e71833409d5a886b2259c8
**Guard:** The exact build-306 Mac Mini bundle passed all 256 named tests in 8 suites through the documented already-built-bundle fallback, including coordinator and handler guards for double-click clipboard finish, triple-click Pause, one-click Resume, and duplicate-chord isolation. Signed v2.0.306 is installed with executable SHA-256 2779a6b22add42eda8475d9bc70b9d0c505969255af06da3ca17c36355019c54, CDHash 2032c7e52acb7dd990f18cbd1e417b604f88e1bd, deep/strict validity, Automation/audio-input entitlements, a preserved v2.0.305 rollback, and official VoiceInk unchanged. Physical double/triple/resume acceptance remains pending.
---


---
**Date:** 2026-08-24T00:32:00Z
**Trigger:** Ethan reported that a VoiceInk++ paste followed by Codex auto-send left a visible literal `&#x20;` at the end of the Codex composer.
**Symptom:** The ChatGPT-hosted Codex composer displayed and later submitted a literal hexadecimal HTML space entity after the dictated text, making the delivery path appear to have appended it.
**Root cause:** VoiceInk++ history stored the correlated final without the entity, non-breaking space, or trailing space, and its clipboard transaction exposes only the plain-string payload. The installed Codex 26.818.41509 renderer bundles a Markdown serializer that encodes a boundary space as `&#x20;`; Codex's draft/history restoration can then rehydrate that serialized Markdown as literal editor text. Open upstream issues 39844 and 40136 independently reproduce the same entity leakage in Codex draft restoration and recalled input history.
**Fix:** Investigation only; no VoiceInk++ delivery behavior changed. Keep VoiceInk++ from stripping or rewriting literal entity text because doing so would corrupt legitimate dictated code and would not repair Codex's serializer/restoration boundary. Use an official Codex fix/update for the permanent repair.
**Commit:** 694f79f
**Guard:** For a future recurrence, first query the correlated VoiceInk++ history row and inspect the final bytes, then verify the pasteboard types written by `CursorPaster`; if both are clean, classify the mutation at the destination composer boundary rather than changing Primary paste or Return. Do not infer the source from the text visible after Codex restores a draft.
---

---
**Date:** 2026-08-20T20:20:27Z
**Trigger:** Ethan requested an idle-only start debounce on 2026-08-20.
**Symptom:** An accidental idle Primary double-click could briefly start recording and trigger recorder/media lifecycle.
**Root cause:** Idle Primary entered the immediate start path; only recording-time stop/pause/triple presses had a bounded click decision coordinator.
**Fix:** A separate 0.45-second idle-only coordinator immediately reserves FIFO/Next input ownership but defers UI/audio/media startup; a second accepted press cancels the exact token, including launch-reset/stale-token races.
**Commit:** 36482612b4ac9b8bcedd215ad8cbdc2fde5c7367
**Guard:** The exact build-305 Mac Mini bundle passed all 255 named tests in 8 suites, including five new idle-start/race guards plus Primary, Next, realtime-HUD, panel-lifecycle, queue, and bounded auto-send protections. Signed v2.0.305 is installed with executable SHA-256 cd7e1a585a3318f572092ba8d97c3de03d130f08dd7564ef9cec0c94a48f90f7, CDHash bc30ab68e196e3c2ecaf91d3f5de28c5a977f758, deep/strict validity, Automation=true, and official VoiceInk unchanged. Physical single/double Primary acceptance remains pending.
---


---
**Date:** 2026-08-20T18:30:39Z
**Trigger:** Ethan's 2026-08-20 physical triple-click regression report.
**Symptom:** After a genuine Primary triple-click, later recordings paused YouTube but every normal stop left it paused.
**Root cause:** VoiceInk++ emitted recordingStoppedPreservingPlayback, but the current helper source and installed bridge omitted the accepted observer, native-host whitelist, and extension finish command, so dictationDepth remained one and later stops deferred resume.
**Fix:** Restored the accepted three-layer helper relay and a source contract test; installed Developer-ID helper commit 0c650ca and reloaded the exact personal Chrome extension without changing VoiceInk++ v304.
**Commit:** 0c650ca15557b1cd9e90a3fe1d81d865081e5a74
**Guard:** Focused JavaScript contract and Agentic Mouse tests, both Swift typechecks, signed hashes, live route logged playbackCommand=none and depth 0 to 0; prior accepted live target path logged depth 1 to 0.
---


---
**Date:** 2026-08-19T17:35:04Z
**Trigger:** Repeated v2.0.303 frozen Transcribing incidents after otherwise successful transcription and paste
**Symptom:** GPT Live completed and paste succeeded, but the HUD stayed on Transcribing and shortcut input was disabled for about 120 seconds
**Root cause:** Primary auto-send synchronously executed NSAppleScript on MainActor while the shared macOS System Events process was wedged handling another Accessibility script
**Fix:** CursorPaster now runs generic System Events auto-send through BoundedAppleScriptRunner off-main with a one-second hard timeout, terminates the timed-out helper, and never retries an indeterminate Return
**Commit:** 776a834
**Guard:** `systemEventsAutoSendUsesOneBoundedOffMainAttempt`, `boundedAppleScriptRunnerKillsTimedOutHelper`, and the exact build-304 release suite named and passed all 250 tests in 8 suites. Signed v2.0.304 from release commit `6ae42d0` is installed with executable SHA-256 `398d8775aed570a25bb9b9a7c6707912e211f102ccfab1fab3b9ef44739f6d37`, CDHash `c62bcc82053ae23d352f44b9de4b66691c16ff0e`, deep/strict validity, Automation and audio-input entitlements, preserved v2.0.303 rollback, and untouched `/Applications/VoiceInk.app`. Its first physical Primary run finalized GPT Live, pasted, issued bounded System Events Return, ended the pipeline, and removed the session normally.
---


---
**Date:** 2026-08-18T22:03:25Z
**Trigger:** The exact v2.0.303 canonical full Xcode action stalled for ten minutes with zero named tests, requiring the documented release-boundary fallback.
**Symptom:** The permitted direct xctest full-suite fallback named tests but aborted at MediaRemoteAdapter/resource_bundle_accessor.swift because it could not find MediaRemoteAdapter_MediaRemoteAdapter.bundle.
**Root cause:** The direct xctest process has a different Bundle.main, and this exact test artifact's MediaRemoteAdapter accessor contained no DEBUG environment-override path; the resource bundle copied into the host app was therefore outside the framework resource URL used by the direct runner.
**Fix:** Keep the built app immutable. Stage a disposable copy of the host Frameworks directory, place the existing MediaRemoteAdapter_MediaRemoteAdapter.bundle under the staged MediaRemoteAdapter.framework/Resources, and put that staging directory first in DYLD_FRAMEWORK_PATH for the direct full-suite fallback.
**Commit:** validation-only (exact source c109d7b24bc64bbc94eddb44b3362a89b3d7a932)
**Guard:** The first two direct attempts reproducibly aborted at the same resource lookup; the isolated staging harness then completed with 249 started, 249 passed, 8 started suites, 8 passed suites, and zero failure markers. Never count the partial runs or modify the app-under-test to fix the harness.
---


---
**Date:** 2026-08-18T22:03:25Z
**Trigger:** Ethan reported the paired Razer DPI-button release regression and requested the smallest VoiceInk-owned fix without changing mouse mappings.
**Symptom:** Releasing both Razer DPI buttons together produced two equivalent Primary activations, so one physical paired release could start then cancel or turn a normal stop into pause.
**Root cause:** Karabiner collapses F21 and F22 into the same Shift-Control-Option chord, and its exclusive HID grab prevents VoiceInk++ from recovering source identity; the old 500 ms cooldown is intentionally bypassed so accepted double/triple gestures still work.
**Fix:** Commit b106500 adds a VoiceInk-owned 90 ms event-tap-time coalescer before PrimaryRecordingPressCoordinator. It suppresses only the second mechanically near-simultaneous chord, never reanchors on a rejection, and resets across Next and monitor boundaries.
**Commit:** b10650016afe4a5147958d43dac973d7b1ad8284
**Guard:** The exact build-303 Mac Mini release fallback named and passed all 249 tests in 8 suites, including all eight new coalescer/reducer/handler tests plus Primary modifier, double/triple, recovery, realtime-HUD, Primary isolation, both Next routes, queue, and commercial-free guards. Signed v2.0.303 is installed with executable SHA-256 `9f463eefac137e20d8839295fb2a3fad04d1c85a54f6bdf097ec7a9e2d7d3834`, CDHash `eb4c11b6fd14ef3d15309c28674e086cff118c23`, deep/strict validity, Automation=true, and official VoiceInk unchanged; the exact signed v2.0.302 rollback and archive remain preserved. Physical F21, F22, F19, paired-release, double, triple, Next, and lock-screen acceptance remains pending.
---


---
**Date:** 2026-08-18T03:25:14Z
**Trigger:** Ethan asked for a history-derived personal VoiceInk++ dictionary and bounded recent-dictation context sent to GPT Live Transcribe
**Symptom:** VoiceInk naming and recurring personal terms were frequently misrecognized, while an earlier context version rejected realistic dictations over 320 characters and realtime/fallback could independently fetch different Vocabulary
**Root cause:** Recognition needed stable reviewed keywords plus one recording-owned OpenAI request snapshot; whole-entry rejection made normal long dictations ineligible, and importing a dictionary-only backup through an unsafe All path could erase absent Modes or prompts
**Fix:** A private 80-term dictionary uses canonical VoiceInk and VoiceInk++ spellings and excludes prior removals; v2.0.302 freezes Vocabulary and up to three same-Mode completed excerpts from the last 15 minutes, bounds each excerpt at 320 characters, recent context at 1200, and the complete OpenAI prompt at 4096, reuses the snapshot for GPT Live and gpt-transcribe fallback, and makes unavailable import categories non-destructive. The live dictionary now contains those 80 plus existing sus
**Commit:** f89f9739a754833a674cfb3cccf221de4d643a16
**Guard:** The exact build-302 Mac Mini fallback named and passed all 241 tests. Live dictionary readback is exactly 81 with zero missing terms, only sus extra, no Voice Ink/Voice Inc/OpenClaw/VS Code/VSCode, and all seven English GPT Live Modes remain. On installed v2.0.303, a physical GPT Live request at 2026-08-19 00:28 logged `recentEntries=3 promptChars=747 keywords=81`, proving that the frozen vocabulary and bounded recent context reached the live request. The Dictionary screen's default Word Replacements tab can correctly show zero entries while all 81 recognition terms remain under the separate Vocabulary tab; verify the selected tab plus the counts-only request log before treating that empty view as data loss.
---


---
**Date:** 2026-08-18T03:25:14Z
**Trigger:** Ethan asked VoiceInk++ to pause Spotify only when MacBook Pro built-in speakers are the active output, while preserving rapid recordings and unrelated media
**Symptom:** A global or state-blind hardware play/pause command could pause the wrong current-media source, start already-paused media, or resume a newer recording's playback ownership
**Root cause:** The safe decision needs a recording-time Core Audio output snapshot plus one exact Spotify PID/track lease; an empty reserved lease is not playback ownership, and overlapping recordings must transfer rather than duplicate that lease
**Fix:** RecordingMediaPausePolicy now selects Spotify-only pausing for verified MacBook built-in speakers, PlaybackController restores only the exact Spotify process/track VoiceInk++ paused, rapid recordings transfer ownership, and an empty reserved lease completes as no action. Signed v2.0.302 is installed with the preference explicitly enabled
**Commit:** f89f9739a754833a674cfb3cccf221de4d643a16
**Guard:** The exact build-302 Mac Mini fallback named and passed all 241 tests, including built-in-output policy, reserved-empty completion, overlap/rapid ownership, cancellation, and triple-click playback preservation. Installed hash/CDHash/signature/entitlements and the Scarlett external output are verified; one physical built-in-speaker Spotify pause/resume trace remains pending
---


---
**Date:** 2026-08-17T01:43:39Z
**Trigger:** Ethan asked whether the buffer was properly designed and requested an Opus 5 UX and correctness pass.
**Symptom:** Realtime recording startup could either lose or reorder PCM around the provider handoff, and an incomplete live stream could still look plausibly transcribed.
**Root cause:** Replacing the recorder callback and draining a separate startup array was not one atomic ordering boundary; the live AsyncStream was also unbounded, and received/sent accounting could be reset after startup chunks were already queued.
**Fix:** RecordingStartupAudioRouter keeps one recording-owned callback and atomically replays then switches under one lock; startup is capped at 960 KB, the live queue at 2 MB, and any overflow, send failure, accounting mismatch, or five-second drain timeout rejects realtime and retranscribes the complete saved WAV. Commit 9454006 also keeps the safe stop-time fallback quiet because only added latency is visible.
**Commit:** 9454006
**Guard:** Seven StreamingAudioReliabilityTests plus the relevant History/Mode and mandatory Primary/Next/HUD guards passed in the exact build-300 full-suite fallback: 208 tests in eight suites. Signed v2.0.300 is installed with executable SHA-256 d52e33e9a11e233ede70ac7fbdfa3985738d2962b2bd7992f03176b98df8da80 and CDHash 979e9910d9b69bd721943491c4e2efe17a981c9d; one physical realtime trace remains pending.
---


---
**Date:** 2026-08-16T23:14:14Z
**Trigger:** Ethan asked whether the new recent-context feature was increasing start time by a lot.
**Symptom:** Ethan asked whether OpenAI recent-dictation context materially increased recording startup time.
**Root cause:** The bounded History/Vocabulary snapshot is captured once per recording and reused across the two Mode resolutions; the duplicate counts-only context log does not mean a second SwiftData fetch. The HUD is already visible and Core Audio is recording/buffering before the GPT streaming request begins.
**Fix:** Investigation only: preserved signed v2.0.299 unchanged and correlated pre-feature plus context-enabled startup metadata without reading transcript, prompt, or vocabulary text.
**Commit:** investigation-only (v2.0.299 source at 62305a6)
**Guard:** Context-enabled HUD-to-stream-request was 829 ms with zero eligible entries and 579 ms with one eligible entry. CoreAudio-to-request was 279 ms and 152 ms, versus 430 ms in the last logged build-298 run. These samples show no large regression but do not isolate a precise context-only cost; measure a controlled disabled/enabled pair before claiming zero overhead.
---


---
**Date:** 2026-08-16T23:06:59Z
**Trigger:** Ethan reported that the recent-context feature had not been working and asked to check the logs.
**Symptom:** Live recent-context logging reported recentEntries=0 even though two same-Mode GPT Live recordings had completed only minutes earlier.
**Root cause:** Both preceding raw transcripts were realistic long dictations of 460 and 606 characters. RecentTranscriptContextPolicy.maximumEntryCharacters was 320 and sanitizedEntry rejected an over-limit entry whole, so neither could contribute any context.
**Fix:** Investigation only: preserved signed v2.0.299 unchanged, corrected the acceptance status, and identified bounded long-dictation excerpting as the missing behavior.
**Commit:** investigation-only
**Guard:** Correlate counts-only TranscriptionRequestContext logs with privacy-bounded History status, age, Mode UUID, and character length. A 46-character next transcript was accepted and the following request reported recentEntries=1; future acceptance must also cover a realistic over-320-character dictation.
---


---
**Date:** 2026-08-15T13:55:17Z
**Trigger:** Ethan reported that a finished VoiceInk++ recording pasted into Codex but sometimes did not submit with Enter.
**Symptom:** The transcript appeared in the Codex composer, yet the expected submit action did not happen.
**Root cause:** The v2.0.297 live trace proved the paste succeeded and one complete HID Return was posted after the existing 100 ms settlement window; Codex ignored that transport. The failure was therefore not a missing key-up and did not justify adding another arbitrary delay or duplicate Return.
**Fix:** `TranscriptionDelivery.swift` keeps the existing settlement bound but routes Primary current-input auto-send through the bounded System Events transport instead of the HID transport. Signed v2.0.298 is installed; it adds no new delay, retry, duplicate Return, or Codex timing heuristic.
**Commit:** uncommitted shared worktree
**Guard:** The exact Mini candidate passed 175 named tests in six suites after the canonical TestManager stall, including `primaryDeliveryUsesOnlyBaseVoiceInkSystemFocusedCommands`, `exactForegroundAutoSendUsesSurfaceSpecificHandlingAndBoundsHIDRetry`, and `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt`. Physical acceptance still requires one normal Codex Primary recording whose live trace names the System Events route and whose transcript visibly submits exactly once.
---
**Date:** 2026-08-16T00:00:00Z
**Trigger:** Ethan asked for an automatically built personal dictionary plus recent-chat context appended to the transcription prompt.
**Symptom:** VoiceInk++ sent only the static `TranscriptionPrompt`, and the OpenAI realtime session and its completed-audio fallback each fetched Vocabulary from SwiftData at different moments, so one recording could in principle send two different keyword lists.
**Root cause:** `TranscriptionRequestContext` carried only `language` and `prompt`. `OpenAIStreamingProvider.customDictionaryTerms()` and `CloudTranscriptionService.getCustomDictionaryTerms()` were two independent live fetches, and no per-recording snapshot of prior finished transcripts existed at all.
**Fix:** Added `VoiceInk/Transcription/Engine/RecentTranscriptContext.swift` (pure `RecentTranscriptContextPolicy`, a main-actor snapshot composer, and one recording-owned lazy cache), extended `TranscriptionRequestContext` with `promptWithRecentContext` and a frozen `vocabulary`, and pass that cache through both `ModeRuntimeResolver.transcriptionConfiguration(requestInputSnapshotCache:)` calls at recording start. The first resolver call that actually selects OpenAI captures Vocabulary and, when opted in, bounded History candidates; later provisional/final resolution reuses that value. Recent entries require the same stable enabled Mode UUID, are selected newest-first but serialized oldest-to-newest, and nil/legacy Mode IDs fail closed. Only `model.provider == .openAI` reads the composed prompt; every other provider keeps the untouched legacy `prompt`. Opt-in setting `VIPPRecentTranscriptContextEnabled`, default off.
**Commit:** cc8a198
**Guard:** `VoiceInkTests/RecentTranscriptContextTests.swift` pins static-prompt-first composition, the 4,096 cap, 1,200-character suffix and three-entry caps, chronological serialization, whole-entry (never mid-entry) removal, completed-only status filtering, stable same-Mode-UUID plus 15-minute scope, per-recording snapshot isolation across overlapping recordings, lazy one-time capture, the disabled path's no-History-read invariant, realtime-versus-fallback prompt and keyword parity, and source assertions that context touches no destination, Accessibility, enhanced output, or realtime draft. The exact Mac Mini candidate passed all 18 named tests in that suite through Xcode's canonical test action (`/private/tmp/voiceink-dictionary-focused.xcresult`). Three subsequent canonical attempts to run the four mandatory Primary/Next/HUD guards compiled the candidate but executed no guards because Xcode could not launch its test host (`RunningBoard error 5` / `launchd job spawn failed`, then one Release host aborted before bootstrap); none is counted as a pass. The release-boundary full suite must therefore name those guards, using the documented already-built-bundle fallback only if the canonical runner still cannot launch.
---
**Date:** 2026-08-16T00:00:00Z
**Trigger:** Same request: decide which personal names should enter Vocabulary automatically.
**Symptom:** A frequency-ranked candidate pool promotes terms that never occur in speech at all, because assistant/tooling prose dominates raw counts.
**Root cause:** Written agent output can outnumber the user's own dictation by two orders of magnitude for a code or tooling token, so a combined score ranks a term the user has literally never spoken above real proper nouns.
**Fix:** Ranking must be driven by finished-dictation and genuine user prose; assistant prose may only corroborate canonical spelling. The reviewed list was written to a private mode-restricted report outside the repository, not into source defaults.
**Commit:** cc8a198
**Guard:** Never hard-code Ethan's private candidates into `VoiceInk` source, fixtures, tests, comments, or documentation. Before promoting a high-scoring token, confirm it actually appears in finished dictation; a keyword only affects speech recognition. Keep any approved list at or under the 100-keyword normalizer cap unless an explicit priority mechanism is implemented, because `OpenAITranscriptionConfiguration.normalizedKeywords` truncates in fetch order.
---
**Date:** 2026-08-12T21:36:38Z
**Trigger:** Ethan reported mouse-triggered VoiceInk++ appeared dead; unified logs showed recorder HUD presentation failed with three panels materialized and zero on screen.
**Symptom:** Build 296 played the shortcut/start path but the black recorder HUD never appeared; every attempt logged expected=3 materialized=3 visibleOnScreen=0.
**Root cause:** The signed release was launched with open -gj. The -j flag left NSRunningApplication hidden=true, so all three correctly positioned NSPanels existed in WindowServer but could not become on-screen; reopening the same instance with open -g did not clear hidden state.
**Fix:** Commit f3a5a61 recovers a globally hidden application with NSApp.unhideWithoutActivation before HUD verification, masks and orders out unrelated windows, preserves active diagnostic notifications, and keeps recording activation gated on verified on-screen panels. Signed v2.0.297 was launched with open -g and verified inactive but hidden=false.
**Commit:** f3a5a61
**Guard:** Mac Mini release gate named and passed 175 tests in six suites after the canonical TestManager runner stalled and the permitted direct xctest fallback ran the already-built bundle. recorderHUDRecoversHiddenApplicationWithoutActivation pins nonactivation and mask-unhide-orderOut-alpha ordering; release guidance forbids open -j. Physical repeated Primary acceptance remains required.
---


---
**Date:** 2026-08-12T00:00:58Z
**Trigger:** Ethan heard the recording-start sound but saw no black VoiceInk++ HUD; the next recording made it appear.
**Symptom:** Recording audio started and GPT Live streamed while the black recorder HUD was absent until a later recording recreated or reordered its panels.
**Root cause:** RecorderUIManager set isRecorderPanelVisible optimistically and the reusable per-display managers returned no postcondition proving a real NSPanel was visible on-screen; launch reset, display teardown, and delayed style-rebuild races could also erase or resurrect panels.
**Fix:** Commit 228c2e7 makes mini/notch presentation return a concrete verified report, gates recording start on at least one visible on-screen panel, repairs mirrored panels on display/wake events, serializes launch reset, makes style changes transactional, and replaces delayed audio-device toggles with an explicit one-way stop intent.
**Commit:** 228c2e7
**Guard:** Focused HUD lifecycle tests plus Primary/Next/realtime/second-chance guards and the exact v2.0.296 Mac Mini release gate; physical acceptance must prove repeated first/rapid starts always show the HUD without focus theft.
---


---
**Date:** 2026-08-07T23:26:06Z
**Trigger:** Ethan reported that ChatGPT repeatedly stole focus during the VoiceInk++ mute work and required every UI-affecting action to stop immediately.
**Symptom:** ChatGPT forced itself to the foreground about every ten seconds even though the active investigation used only background tools.
**Root cause:** Three earlier `launchctl submit` jobs each ran `sleep 3|4; open -a /Applications/ChatGPT.app`. Launchd marked the submitted jobs `keepalive | inferred program`; the originating turn aborted before cleanup, so the commands were relaunched roughly 1,645 times each. VoiceInk++ emitted no mute event during the observed interval and its mute coordinator contains no activation, `open`, AppleScript, AX action/write, or pointer path.
**Fix:** Booted out all three exact `com.ethansk.chatgpt-relaunch*` labels, verified them absent twice with no matching shell/process, stopped the v2.0.292 release, and removed the exact ChatGPT mute keybinding as a temporary fail-closed kill switch while Ethan decides whether the synthetic targeted-shortcut mechanism is acceptable.
**Commit:** investigation-only
**Guard:** Never use bare `launchctl submit` for a one-shot GUI relaunch. Prefer one bounded awaited delay plus one launch; if a detached job is genuinely necessary, make cleanup explicit and verify its label is absent before the task can finish or restart. Preflight future ChatGPT restarts for stale `com.ethansk.chatgpt-relaunch*` labels.
---

---
**Date:** 2026-08-07T22:25:40Z
**Trigger:** Ethan reported: Transcription failed: The API returned an empty or invalid response.
**Symptom:** A GPT Live recording stopped with zero committed segments and completed-audio fallback showed 'The API returned an empty or invalid response' even though the provider connected.
**Root cause:** The exact retained WAV contained no OpenAI-recognisable speech: both its in-app fallback and a privacy-bounded direct completed-audio retry returned empty, while the same credentials and endpoint produced live deltas plus non-empty live and batch results from synthetic speech. History proved the failed and adjacent successful recordings used the same Scarlett 18i8 USB input, so this instance was neither a provider outage nor a microphone-selection regression; why recognisable speech was absent from that physical capture remains unresolved.
**Fix:** Investigation only: preserved the installed v2.0.290 binary and live settings, retained the original WAV in History, and separated exact-clip capture evidence from provider health before proposing any model, delivery, or input-device change.
**Commit:** investigation-only
**Guard:** On an empty live plus empty batch failure, verify the retained WAV identity and input-device metadata, inspect bounded level/duration evidence, run the synthetic OpenAI probe, then reuse its synthetic PCM with the exact retained WAV as the batch argument and report only status/length. Do not switch providers or edit delivery when synthetic live/batch succeeds but the exact WAV retry remains empty.
---


---
**Date:** 2026-08-07T18:44:19Z
**Trigger:** Ethan asked to make VoiceInk++ test iteration much leaner and stop rerunning the entire unit suite for every change.
**Symptom:** The repository's validation instructions described only the unfiltered Xcode test action, so agents repeatedly treated the full unit suite as the default feedback loop even for narrow changes and documentation-only work.
**Root cause:** The release gate, the TestManager fallback, and ordinary implementation iteration were documented as one path; there was no explicit selective-test policy or `xcodebuild -only-testing` example tied to the actual Swift Testing target/suite/test identifiers.
**Fix:** `AGENTS.md`, `BUILDING.md`, and the learnings skill now make focused tests the default: run the changed regression plus nearest touched contracts and mandatory guards, widen only on evidence, and reserve the full suite for release boundaries, broad/high-risk architecture changes, or focused evidence of wider fallout. Focused `xcodebuild` identifiers must come from Xcode or a successful result rather than guessed syntax.
**Commit:** none (working-tree policy update)
**Guard:** A focused Xcode run must execute at least one test and name every expected selection; a scheme-level success or zero-test result is not a pass. A TestManager stall or malformed filter must not silently expand ordinary iteration into a full-suite run; direct `xcrun xctest` remains a bounded fallback only at a full-suite gate. Documentation-only changes do not trigger the suite.
---

---
**Date:** 2026-08-07T16:44:15Z
**Trigger:** Ethan asked whether the Corsair Scimitar DPI-button Primary trigger could act on physical button release instead of press.
**Symptom:** VoiceInk++ currently begins Primary classification when the completed Shift-Control-Option shortcut reaches `ShortcutMonitor` as key-down, while the modifier key-up only balances the logical shortcut press; that key-up is not proof of the Corsair button's physical release.
**Root cause:** iCUE owns the Scimitar's physical-button lifecycle. The live iCUE 5.49.34 Macro Advanced panel exposes `Assignment Trigger` values `On Keypress`, `On Release`, `While Pressed`, and `Toggle`, whereas VoiceInk++ sees only the emitted keyboard macro and cannot reconstruct the original mouse-up boundary reliably.
**Fix:** Keep VoiceInk++'s accepted Primary single/double/triple coordinator unchanged and configure the exact verified Corsair macro as `On Release` in iCUE when the physical mapping is identified. The live Default Profile inspection did not prove which assignment currently emits VoiceInk++'s Shift-Control-Option chord, so no mapping was changed.
**Commit:** none (read-only ownership investigation)
**Guard:** Before changing iCUE, verify the exact software profile, physical DPI control, assignment, and emitted Shift-Control-Option sequence; then physically prove start/stop, double-press pause/resume, genuine triple-click clipboard finalization, and the open-context-menu modifier-balance check. Never treat VoiceInk++'s modifier key-up as the physical Corsair mouse-up event.
---

---
**Date:** 2026-08-07T15:40:46Z
**Trigger:** Ethan repeatedly reproduced the previous clipboard value pasting when starting a new recording before the prior result finished.
**Symptom:** Rapid recording B could paste an older clipboard value even though A and B had distinct audio and transcript lineage.
**Root cause:** SelectedTextKit menuAction capture snapshotted and later restored the pre-existing clipboard; transcript A's VoiceInk clipboard write woke that poll during CursorPaster's pre-paste delay, and foreground Command-V posted without revalidating clipboard ownership.
**Fix:** Commits 167e533 and 31e27b0 remove clipboard-mutating recording-context capture, serialize foreground paste transactions, mark every payload with an exact session lease, verify marker text and changeCount before Command and V, reacquire once on ownership loss, and keep restore ownership-guarded without changing Next/latch routes.
**Commit:** c7091ca194f57a07bd9d08da34905b134a10a46c
**Guard:** Mac Mini canonical action built the exact candidate then hit the known TestManager stall; fresh direct xcrun xctest named and passed 141 tests in 4 suites including clipboard lease/FIFO, primaryPasteLeaseCrossesActiveCaptureWhileExclusiveWorkStillWaits, Primary isolation, both Next routes, realtime HUD-only, and crash recovery. Signed v2.0.287 is installed. Physical sequences 5/6/7 formed a rapid A/B/C cohort: every lease stayed ownershipVerified=true before Command and V, A and B pasted with Return suppressed while a successor was active, C pasted last and issued the sole Return, and Ethan confirmed the visible result worked.
---


---
**Date:** 2026-08-05T23:16:59Z
**Trigger:** Ethan asked that unfinished and interrupted recordings are never lost and remain usable in VoiceInk++ History.
**Symptom:** An interrupted or force-quit recording could leave a partial WAV and live HUD transcript without a recoverable History entry after relaunch.
**Root cause:** Recorder state lived only in-process; no atomic on-disk journal existed before capture, so a process interruption bypassed normal History persistence.
**Fix:** RecordingCrashRecoveryService journals capture before microphone start, repairs valid PCM WAV headers on relaunch, retains malformed data byte-for-byte with a manual-recovery warning, and creates recovery-pinned History records without automatic paste, send, focus, or retranscription.
**Commit:** 33c9c80
**Guard:** Five focused recovery tests passed within the Mini direct xctest fallback (136 named tests total); production-only Mini build 286 deep/strict signed with Automation and audio-input entitlements. Installed-app validation remains pending because v285 rejected a clean quit.
---


---
**Date:** 2026-08-05T19:08:59Z
**Trigger:** Ethan reported the second recording in a repeated rapid stop/start sequence sometimes did not paste and asked whether this had always happened rather than being a regression.
**Symptom:** An intermittent GPT Live recording could show realtime HUD text, then paste nothing after stop; later recordings still worked, making the rapid-recording queue look poisoned.
**Root cause:** The old OpenAI adapter treated an empty completed transcript as authoritative and could discard deltas already accumulated for that same item. Sequence 83 then entered completed-audio fallback, which failed; later sequences 84 and 85 succeeded, and identical empty-final failures predated the queue work back to 2026-07-29.
**Fix:** Commit f821d87 reconciles deltas and completion per OpenAI item ID, keeps a nonempty completion authoritative, preserves only that same item's delta when completion is empty, retains WAV/HUD recovery on provider failure, and keeps pending-start/capture-owner gaps visible. Test-only compile correction 99440ce enabled the exact Mini bundle.
**Commit:** f821d87c9644ad5d743aac98d22562305ad61adf
**Guard:** Fresh Mac Mini direct xcrun xctest named and passed all 131 tests in 3 suites, including same-item empty completion, 24-cycle queue drain, 32-cycle Primary tail auto-send, provider recovery, HUD visibility, Primary isolation, and both Next routes. Signed v2.0.284 is installed with CDHash 76488246885eaaa541bcf668cdf47ade530fb318, Automation/audio-input entitlements, and physical rapid-cycle acceptance still pending.
---


---
**Date:** 2026-08-04T19:42:26Z
**Trigger:** Ethan reported v2.0.281 pasting normal Primary output into ChatGPT's main composer instead of the field he was using
**Symptom:** Normal Primary dictation in ChatGPT could jump from a focused annotation or secondary field to the main composer
**Root cause:** Tentative recording-start capture set AXFocused=true on an audited main composer before the physical stop route was known, so Next-only preparation could move the caret even though Primary later discarded the exact target
**Fix:** Commit 2cfa3a1 makes no-caret main-composer capture passive and read-only, preserves genuinely focused secondary inputs, and leaves exact focus preparation to a later physical Next route
**Commit:** 2cfa3a1
**Guard:** openAINoCaretRecordingStartCaptureIsPassiveAndPinned forbids AX setters, kAXFocusedAttribute, and app activation; the existing pre-chord and Primary current-input isolation guards remain required; physical annotation-field acceptance is still pending
---


---
**Date:** 2026-08-04T19:31:19Z
**Trigger:** Ethan asked whether past VoiceInk++ recordings could be grouped by MacBook Pro versus Scarlett microphone and which input transcribed better.
**Symptom:** The 5,721 History rows and 5,736 retained WAV files could not be assigned reliably to an input device, so historical microphone quality could not be compared honestly.
**Root cause:** `Transcription` and `SessionMetric` stored no input-device identity, AUHAL device logs were transient and emitted only on prepare/re-prepare, and `CoreAudioRecorder` normalizes every source to 16 kHz mono PCM16 without source metadata. Current Settings/default-device values therefore cannot identify an older recording. Scarlett also exposed 20 native input channels while the built-in microphone exposed one; the existing all-channel average can attenuate a single routed Scarlett mic and mix other routed inputs, so that is a likely quality issue but still requires a controlled paired recording to confirm.
**Fix:** Commit 34d8e32 captures the exact resolved Core Audio device's stable UID and display name from the same numeric device ID handed to AUHAL at successful recording start, freezes that snapshot on `RecordingSession`, persists it into optional `Transcription` and `SessionMetric` fields, and exposes it in History details and CSV. Pre-metadata rows remain unlabeled rather than inferred.
**Commit:** 34d8e32bac577b65439a3bebac182b778930940e
**Guard:** `RecordingInputDeviceMetadataTests` covers exact-device resolution, optional legacy migration, SwiftData History/metric propagation, and normal/canceled engine paths. Swift syntax parsing and `git diff --check` passed on the MacBook Pro; Xcode tests were not run because repository policy permits builds only on the currently unreachable Mac Mini. No app install, restart, or audio setting was changed.
---

---
**Date:** 2026-08-04T01:56:44Z
**Trigger:** Ethan reported that the right-hand locked-destination icon and full Next-button latch had been worse for a while and asked to restore the last working Codex behavior.
**Symptom:** Current VoiceInk++ could show an app-only or warning destination for Codex at recording start, then fail the background `recordingStart` latch even though the exact composer had been focused before the Primary shortcut completed.
**Root cause:** The G HUB Primary macro completes Shift-Control-Option sequentially. Codex/ChatGPT commonly exposed its exact `AXTextArea` during an earlier forwarded partial modifier, then only an `AXGroup` or `AXWebArea` when the final modifier completed the chord. Capture retried only on `nil`, not on the app-only fallback, so it discarded the earlier exact editor.
**Fix:** Commit 417841a passively stages one short-lived exact input during forwarded partial modifiers and recovers it only when the completed-chord container belongs to the same process, the editor remains its replay-safe descendant, and exact identity re-resolves. It never focuses/activates Codex, suppresses partial modifiers/releases, changes Primary delivery, or trusts the staged target alone.
**Commit:** 417841ae2a62009ee0a97af5bb53d78d809bbdc3
**Guard:** The exact v2.0.279 release commit `aa41328` compiled through the Mac Mini canonical Debug/local-signing action before the known TestManager stall; the freshly built direct `xcrun xctest` fallback named and passed all 113 tests, including `primaryModifierChordExposesOnlyForwardedPartialProgressForCapture`, `primaryModifierChordSuppressesOnlyTheCompletedPress`, Primary isolation, second-chance Mode ownership, and realtime HUD-only. Signed v2.0.279 is installed with PID 92610, CDHash `a8c4603a502f52053c70d8cdfa99b06c4391bf31`, deep/strict validity, Automation=true, exact delivery enabled, executable SHA-256 matching the transferred Mini candidate, v2.0.278 preserved as rollback, and official VoiceInk untouched. One physical background Codex `recordingStart` trace remains the final route-acceptance gate.
---


---
**Date:** 2026-08-03T22:56:04Z
**Trigger:** Ethan asked VoiceInk++ to distinguish his intended speech from background music, YouTube/video playback, and polished presenter narration without relying on the text-only Voice coordination layer.
**Symptom:** The current recorder forwards one mono microphone stream to the WAV and realtime provider, so downstream transcription can receive both Ethan and acoustically leaked background speech with no speaker/source identity.
**Root cause:** `CoreAudioRecorder` uses input-only AUHAL, downmixes the selected device to 16 kHz mono PCM16, writes it to the WAV, and forwards the same bytes to streaming. It has no digital playback reference or speaker enrollment. VAD and music classification cannot identify Ethan because presenter narration is valid speech. Apple voice processing is not a one-line AUHAL flag: the documented API requires both I/O nodes and a device-rendering engine.
**Fix:** Investigation-only. Added `BACKGROUND_SPEECH_FILTERING_PLAN.md`: first prove Apple voice processing in an isolated harness; if it cannot cancel other-process playback safely, use an unmuted in-memory Core Audio process tap plus synchronized AEC; then add a local FluidAudio target-speaker score. Preserve the raw WAV, start with score-only shadow mode, fail open on uncertainty/errors, and never hard-gate solely on playback/VAD/music/text style.
**Commit:** investigation-only
**Guard:** No audio-device setting, shared service, installed app, or runtime provider was changed. Before implementation, require the plan's labelled overlap corpus and isolated AEC/voice-processing probe. The current FluidAudio revision already exposes local speaker enrollment/diarization; use it before adding another identity dependency.
---


---
**Date:** 2026-08-03T22:45:09Z
**Trigger:** Ethan asked that an earlier result never press Enter after he has already started another recording because the new recording is probably an addition.
**Symptom:** If Ethan pressed Primary to start recording B during recording A's final paste-to-Return window, A could still press Return before B's microphone handshake began, even though B was intended as a continuation.
**Root cause:** When A acquired the mutually exclusive delivery lease first, B's synchronous start reservation correctly waited behind that lease, but the Primary auto-send resolver considered only already-registered transcription jobs. B therefore existed as a waiting capture owner yet was invisible at A's final Return boundary.
**Fix:** Commit 83ab1a8 makes a capture reservation waiting behind an older delivery lease explicit continuation intent: A may paste but suppresses Return with pendingRecordingStart, the later eligible Primary tail sends once, and failed/canceled/non-Primary tails never trigger a compensating Return. Commit 3693952 updates the structural release-order guard. Signed VoiceInk++ v2.0.278 is installed.
**Commit:** 83ab1a8
**Guard:** The Mac Mini canonical Xcode action compiled then stalled before named execution; fresh direct xcrun xctest named and passed all 112 tests, including pending-start suppression, the exact delivery-first/start-reservation race, FIFO A/B/C, Primary isolation, and both Next routes. Installed build 278 passes deep/strict signing with CDHash b4b0c02ae25ab8ca0b1c9bb5c22adcf9bf97f65c, Automation=true, audio-input=true, and official VoiceInk unchanged. Physical rapid A-stop then B-start acceptance remains required.
---


---
**Date:** 2026-08-03T21:07:28Z
**Trigger:** Ethan requested a queue so rapid Primary recordings paste in order and only the last queued result presses Enter, then physically accepted v2.0.277.
**Symptom:** Rapid normal Primary recordings could finish together but needed to paste every result in FIFO order without submitting an earlier partial cohort; Ethan initially thought A was missing, then confirmed the near-end batch drain worked and preferred it.
**Root cause:** The active-recording delivery barrier prevented stale delivery during a newer capture, but each completed Primary job still independently owned its configured auto-send; preserving FIFO text while sending exactly once required explicit cohort-level send ownership at the paste/Return boundary.
**Fix:** Commit 3cf5578 adds FIFO Primary delivery cohorts across TranscriptionJobQueue, TranscriptionPipeline, TranscriptionDelivery, and VoiceInkEngine: earlier eligible jobs paste with Return suppressed, the newest eligible tail sends once, unrelated routes break the cohort, and failures never trigger a compensating Return. Signed VoiceInk++ v2.0.277 was installed.
**Commit:** 3cf5578
**Guard:** Mac Mini canonical Xcode action compiled but stalled in TestManager; the fresh direct xcrun xctest fallback named and passed all 110 tests. Physical v2.0.277 trace sequences 3/4 showed queuedSuccessor/effectiveKey=none/tailSequence=4 for A, effectiveKey=enter for B, exactly one Return at 22:04:17.082, no compensating Return or unresolved warning, and Ethan accepted the near-end batch drain.
---


---
**Date:** 2026-08-03T00:29:00Z
**Trigger:** Ethan reproduced the previous transcript delivering after immediately starting a new recording.
**Symptom:** Starting recording B while recording A was still transcribing could let A paste or auto-send during B, making the previous result appear to belong to the new dictation.
**Root cause:** A and B already had immutable audio/transcription lineage, but there was no mutually exclusive boundary between a new synchronous capture reservation and an older job's final delivery side effects; live trace showed B start only 6 ms before A's final result arrived.
**Fix:** Commit 4c030c6 adds ActiveRecordingDeliveryBarrier: provider/formatting work may continue, but normal paste/Return/command/response waits while a newer capture owns or is reserving the microphone; if delivery wins first, the new microphone handshake waits. Cancellation, clipboard-only completion, Primary current-input, both Next routes, and FIFO remain unchanged.
**Commit:** 4c030c6
**Guard:** Mac Mini direct xcrun xctest named and passed all 99 tests, including eight new reservation/capture/delivery/reset guards plus existing Primary isolation, realtime HUD-only, and second-chance tests. Physical rapid A-stop then B-start remains the installed v2.0.276 acceptance trace.
---


---
**Date:** 2026-08-02T22:25:47Z
**Trigger:** Ethan said the Cancel Recording reset control was misaligned and asked Fable 5 to review the whole mechanism for bugs
**Symptom:** Default Escape showed a trailing no-op reset icon that displaced the shortcut capsule; starting any shortcut edit also erased the old binding before a replacement was accepted, and a settings backup made with default Escape could not reset a custom binding during import
**Root cause:** ShortcutRecorder cleared persistent storage to suspend the live global binding but treated cancellation as UI-only, the reset row kept an intrinsic-size plain icon even when no custom value existed, UI and runtime duplicated the Escape default, and the optional backup field could not distinguish an old absent field from an explicitly default value
**Fix:** Commit 3dbd788 makes shortcut capture transactional across cancel, validation failure, view exit, deinit, and concurrent settings writes; restoration preserves unset/cleared/stored persistence without re-validating an already accepted binding. It also gives UI/runtime one `Shortcut.defaultRecorderCancel`, exports explicit default intent backward-compatibly, hides the no-op reset slot at default, and gives the visible custom-state reset a centered 26-point hit target plus an Accessibility label
**Commit:** 3dbd788eea56a289c6a3b220fb60e8c75a7a685c
**Guard:** Fable 5 and a separate Codex review independently found the lifecycle defects. The Mac Mini canonical action first exposed unavailable development signing, the supported local-signing action compiled and then hit the known pre-execution TestManager stall, and direct xcrun xctest named and passed all 91 tests including six shortcut reset/persistence tests and the Primary modifier reducer. Signed v2.0.275 was installed with PID 12772, CDHash 670ec8894f71633fb59e010805527aa26125b723, deep/strict validity, Automation=true, and official VoiceInk byte-identical. Computer Use physically verified default-row alignment, temporary Control-Option-F20 assignment, aborted-edit restoration, visible reset alignment/accessibility, and final restoration to default Escape
---

---
**Date:** 2026-08-02T19:40:54Z
**Trigger:** Ethan said the triple-click works and requested removal of unnecessary logging
**Symptom:** Primary triple-click worked physically, but the temporary per-press diagnostic trace remained enabled after diagnosis
**Root cause:** The detailed timestamp, delta, classification, and completion instrumentation was diagnostic-only and no longer needed once Ethan confirmed the real G502 gesture worked
**Fix:** Removed the temporary Primary gesture trace events, trace-view command, diagnostic-only test, and temporary tracing documentation while preserving the accepted triple-click classifier, recovery draft, clipboard-only completion, and playback behavior
**Commit:** 4be3b3535b6546a89d219232160c0bb4ab03b3e6
**Guard:** Ethan physically confirmed the gesture before cleanup; the Mini direct xctest fallback executed all 85 named tests; signed v2.0.274 was installed with the diagnostic string absent and Automation entitlement intact
---


---
**Date:** 2026-08-02T17:57:21Z
**Trigger:** Ethan's physical v2.0.273 triple-click report and request to compare current, historical, and possible G502 obstruction evidence
**Symptom:** Ethan reported that the first physical v2.0.273 Primary triple-click did not work, raising concern that the G502 or an obstruction had dropped a press.
**Root cause:** The privacy-safe live trace proved no press was missing: click one to two was 0.270s and click two to three was 0.280s, all three were classified in one generation with reset=none, and the gesture completed recovery persistence plus a 9-character clipboard-only result. Because the route deliberately does not paste or press Return, successful completion can appear visually inactive.
**Fix:** No timing or gesture code changed. Accepted the exact signed v2.0.273 trace as physical proof of the genuine-triple path and retained the 0.45s first-to-second plus 0.8s second-to-third contract.
**Commit:** ce7cecb320b4b00d071ffb3af66bf8410d6dde96
**Guard:** Require primary gesture press lines for observed/classified 1/2/3 with reset=none, finishToClipboard, recovery draft persisted, pipeline disposition=clipboardOnly, and clipboard-only completion; do not infer missing hardware input when all boundaries are present.
---


---
**Date:** 2026-08-02T17:52:15Z
**Trigger:** Urgent report that signed v2.0.272 triple-click did not work and still felt too strict
**Symptom:** A physical v2.0.272 Primary triple-click was reported as failing and the old trace could not explain individual press classification or prove the final clipboard boundary.
**Root cause:** The correlated first failed cadence had click one to two at 0.197s but click two to the attempted third at 1.583s, beyond the verified 0.8s macOS continuation window, so it correctly began a fresh gesture. Later 0.237s and 0.277s continuations were recognized; the old allowlist nevertheless omitted clipboard-only completion metadata, making perceived failures ambiguous.
**Fix:** Commit ce7cecb320b4b00d071ffb3af66bf8410d6dde96 ships v2.0.273 with one privacy-safe Primary gesture line per press, timeout/action/recovery/clipboard boundaries, and a managed gesture view command. It retains the 0.45s normal-stop window and 0.8s genuine-triple continuation because widening beyond the platform interval could let a later independent double inherit the prior double.
**Commit:** ce7cecb320b4b00d071ffb3af66bf8410d6dde96
**Guard:** Mini canonical Xcode action compiled then hit the known pre-execution TestManager stall; direct xcrun xctest named and passed all 86 tests including gesture timing, late-third restart, separate doubles, clipboard-only isolation, recovery, playback, and trace allowlisting. Signed v2.0.273 is installed as PID 99548 with CDHash 846a7a5ca4109a4467fd3aa838c039f90da65ba5, deep/strict valid, Automation=true, official VoiceInk unchanged; one physical traced G502 triple remains acceptance.
---


---
**Date:** 2026-08-02T17:22:26Z
**Trigger:** Additive safe triple-click exit request plus Ethan's report that click-three detection felt too strict
**Symptom:** The installed v2.0.271 triple route finalized non-destructively, but its realtime HUD partial remained memory-only until provider completion, active-capture exit dropped that partial, automatic retention could later remove recovery audio, and click three reused the 0.45-second normal-stop cap.
**Root cause:** Transcription had no persisted realtime-draft or recovery-pinning fields, active cancellation saved only a generic canceled row, cleanup did not distinguish explicitly recoverable exits, and PrimaryRecordingPressCoordinator used one interval for both stop latency and triple continuation.
**Fix:** Commit bc97a14 persists the finalized WAV plus normalized realtime HUD text before pipeline enqueue, exposes the draft and replay/retranscribe recovery in History, pins triple/explicit no-delivery records against automatic cleanup, and keeps first-to-second at 0.45 seconds while click three honors the full macOS interval (verified 0.8 seconds).
**Commit:** bc97a14fd892c45dae6880f5bcdf89a480a26f89
**Guard:** Mac Mini canonical local-signing Xcode action compiled then hit the known TestManager stall; fresh direct xcrun xctest named and passed all 85 tests, including realtimeDraftProvidesHistoryRecoveryUntilFinalTextExists, stoppedRecordingPersistsRealtimeDraftBeforePipelineEnqueue, thirdPrimaryPressUsesSystemIntervalWithoutDelayingNormalStop, separate-double, clipboard-only, playback, Primary-isolation, Next, and commercial-free guards. Signed v2.0.272 is installed with PID 17271, CDHash a4dca38135d88ef652748cb79c73fd71260e3487, deep/strict signing, Automation=true, and official VoiceInk byte-identical. A genuine physical G502 triple plus reopen/replay/retranscribe observation remains the user acceptance gate.
---


---
**Date:** 2026-08-01T15:48:37Z
**Trigger:** Ethan asked for spoken number words to become digit symbols and physically tested “one, two, three, four, five.”
**Symptom:** VoiceInk++ still returned written number words after an English OpenAI transcription prompt was changed to request Arabic numerals.
**Root cause:** OpenAI's `prompt` field is real contextual guidance for `gpt-live-transcribe` and `gpt-transcribe`, but the API exposes no numeral-normalization switch and does not guarantee output-format instructions. Treating the prompt as an enforceable formatting option was false confidence.
**Fix:** Restored `TranscriptionPrompt` and `CustomLanguagePrompts.en` to their exact prior single-space values. Reliable numeral conversion requires an explicit VoiceInk++ post-transcription formatter with ambiguity tests, not a provider-setting claim.
**Commit:** investigation-only
**Guard:** Before changing live provider preferences, distinguish documented context hints from guaranteed controls and physically test the exact utterance. Never advertise prompt steering as deterministic numeral formatting.
---


---
**Date:** 2026-07-31T23:44:49Z
**Trigger:** Ethan stopped the proposed BlackHole setup and required an all-Apple, input-only virtual microphone that cannot affect speaker quality.
**Symptom:** The draft Virtual Mics feature depended on a bundled third-party loopback driver even though the intended product boundary was a microphone-only gate with no system-output involvement.
**Root cause:** A public Core Audio aggregate can publish combinations of existing subdevices, but Audio MIDI Setup cannot synthesize an app-fed microphone or transform one input stream. Making a new microphone visible system-wide still requires an audio device implementation; the safe direction is a VoiceInk++-owned Apple Core Audio input device, not a third-party system-output loopback.
**Fix:** Closed Installer before authorization, verified no BlackHole HAL bundle or receipt existed and the Scarlett 18i8 remained the 48 kHz default input/output/system-output device, then removed the entire draft BlackHole implementation and bundled package from the working tree.
**Commit:** investigation-only
**Guard:** Treat any future virtual-mic transport as a system audio component even when it uses public Apple APIs. Do not install or advertise it until the device exposes no usable system-output route and physical tests prove that enabling, silencing, and disabling it leave the default device and rendered speaker audio unchanged.
---


---
**Date:** 2026-07-31T22:54:32Z
**Trigger:** Follow-up process audit after VoiceInk++ v2.0.271 was idle but the Mac still had fan/load symptoms.
**Symptom:** VoiceInk++ itself stayed at 0% CPU, yet a cua_node child consumed roughly 160–175% CPU and 7% memory for more than twenty minutes.
**Root cause:** The child belonged to this same Codex task's earlier one-off Computer Use inspection of ChatGPT Voice. Its session ID resolved only to this task's native rollout and its parent was this task's node_repl, so it was a stale inspection kernel rather than VoiceInk++, a mute consumer, or another agent's owned work.
**Fix:** Terminated only the proven stale cua_node child. VoiceInk++ remained running and idle; the parent node_repl and Ethan's active applications were preserved.
**Commit:** investigation-only
**Guard:** During recorder-lag or fan diagnosis, inspect system-wide CPU as well as VoiceInk++ and group candidate helpers by PID, PPID, elapsed time, command, cwd, and session ID. Map a cua_node session back to the exact Codex rollout before stopping it; never kill an unattributed Computer Use kernel that may belong to another active task.
---


---
**Date:** 2026-07-31T22:50:19Z
**Trigger:** Ethan reported that VoiceInk++ had become globally laggy and raised the Mac's fans after the failed assistant-mute work, then asked to remove that path, restart cleanly, and check for zombie processes.
**Symptom:** Showing and animating the mirrored recorder bar was sluggish even though the rest of the Mac remained responsive.
**Root cause:** MiniWindowManager and NotchWindowManager destroyed and rebuilt a complete SwiftUI recorder hierarchy for every connected display on every recording start. AudioVisualizer also ran an independent 60 Hz TimelineView while Recorder already published its meter at 30 Hz, and broad recorder observation invalidated more of each mirrored hierarchy than the waveform needed.
**Fix:** Commit a4e9fe1 reuses existing per-display panels while the ordered physical display IDs remain unchanged, rebuilds only when that display set changes, removes the independent 60 Hz clock, and confines the recorder's 30 Hz meter observation to RecorderStatusDisplay's waveform subtree. The same commit keeps the failed ChatGPT listener-mute consumer disabled and leaves the proven YouTube recording-lifecycle bridge intact.
**Commit:** a4e9fe196c7b00640213a73d54b9ad80f758e868
**Guard:** Mac Mini canonical Xcode test action compiled then stalled in TestManager; fresh direct xcrun xctest named and passed all 82 tests including recorderWindowsReuseStableDisplaySetAndRebuildOnChange. Signed v2.0.271 is installed with PID renewed, CDHash 347cd02c2f9c24632df631ab430c96552bfd7d7c, deep/strict signing and Automation=true; idle CPU is 0%, no mute-controller symbol or process is present, and physical recording-start/stop smoothness remains the final acceptance gate.
---


---
**Date:** 2026-07-31T22:50:19Z
**Trigger:** Ethan asked to check for and clean up zombie processes while diagnosing VoiceInk++ lag and fan activity.
**Symptom:** The Mac had 2,553 defunct processes, which initially looked compatible with a leaking VoiceInk++ helper or failed mute experiment.
**Root cause:** Process ownership showed every mass zombie was a child of Pioneer's stalled FwUpdateManagerd, not VoiceInk++, the YouTube bridge, or a mute controller. VoiceInk++ had no zombie children. One separate long-lived ChatGPT zombie remains unrelated to the mass leak.
**Fix:** Terminating only the proven stalled Pioneer parent allowed launchd/process reaping to remove all 2,553 Pioneer zombies. Leave the unrelated ChatGPT process alone rather than restarting Ethan's active app for cosmetic cleanup.
**Commit:** investigation-only
**Guard:** Always group zombies by PPID and inspect the parent command before terminating anything; after cleanup require both the implicated parent and its defunct children to be absent, then recheck VoiceInk++ CPU/process ownership after relaunch.
---


---
**Date:** 2026-07-31T21:07:21Z
**Trigger:** Urgent delegated report that VoiceInk++ was frozen on Transcribing and the current transcript must be recovered before any restart.
**Symptom:** VoiceInk++ stayed on Transcribing with a beachball after GPT Live had already finalized the current transcript.
**Root cause:** The AppleScript paste option called NSAppleScript.executeAndReturnError synchronously on MainActor; System Events timed out with Apple Event -1712 after 120 seconds, blocking the recorder UI and shortcut event tap while delivery—not transcription—was stuck.
**Fix:** Commit 2d9aae2 routes AppleScript paste through BoundedAppleScriptRunner off-main with a two-second hard deadline, terminates the helper at expiry, logs bounded timing, and never retries an indeterminate paste; recovered transcript/history/clipboard were preserved before release.
**Commit:** 2d9aae28a7ffbb9f4790677bad1d1f970aadc398
**Guard:** Exact Mini canonical Xcode action compiled then stalled in TestManager; direct xcrun xctest named and passed all 81 tests including boundedAppleScriptRunnerKillsTimedOutHelper and appleScriptPasteUsesTheBoundedOffMainRunner. Signed v2.0.270 is installed with CDHash dacd6cc1288a0c0dc8706bac968aa8126a3a6a04, deep/strict signing and Automation=true; live mitigation remains pasteMethod=default/useAppleScriptPaste=0.
---


---
**Date:** 2026-07-31T01:25:16Z
**Trigger:** Ethan authorized the normal v2.0.269 release path and physical triple-click/cancellation validation.
**Symptom:** Primary triple-click clipboard finalization and retained cancellation needed a uniquely versioned signed release plus a real helper path that could clear dictation ownership without resuming YouTube.
**Root cause:** The VoiceInk implementation was complete, but the companion native host initially omitted finish-dictation-preserving-playback from its explicit app-to-Chrome forwarding whitelist; source tests alone could not prove the installed cross-process route.
**Fix:** VoiceInk++ release commit dab647f ships build 269; helper commits 876fbda and c665e8f add the preserving stop lifecycle and native forwarding. The live combined helper artifact preserved the primary checkout's rapid-restart targeting work while leaving its tracked dirt untouched.
**Commit:** dab647f29d9d42e53f1cc2ea678d02073e56afe5
**Guard:** Mac Mini canonical Xcode action built then stalled in TestManager; fresh direct xcrun xctest named and passed all 79 tests. Signed v2.0.269 is installed with CDHash 0db84228c97b45f81867e3376004f7877950c97b, deep/strict signing and Automation=true. A real DistributedNotificationCenter-to-menu-app-to-native-host-to-Chrome smoke paused one live tab, then logged depthWas=1 depthNow=0, playbackCommand=none, playback-preserved, and no resume. Genuine G502 triple-click plus retained/empty cancellation remain physical acceptance gates.
---


---
**Date:** 2026-07-31T00:14:57Z
**Trigger:** Additive triple-click, partial-cancellation retention, playback-preservation, and recording-state assistant-mute requirements from task 019fb560-6dea-7ba0-9d94-0b20e6f9d458
**Symptom:** Primary had only single-stop and double-pause outcomes, so there was no safe gesture that finalized to clipboard without delivery; canceling an in-flight transcription could also lose already-produced text.
**Root cause:** Gesture state did not distinguish one continuous triple sequence from separate doubles, completion policy was coupled to paste destinations, and playback ownership clearing inside a cancellable delayed task could be skipped by a rapid next recording.
**Fix:** Commit 13020841d799f260204838fe50ca8d24e4eafbcb adds per-session clipboard-only completion, serialized genuine triple-click handling, no Mode response/paste/Return, synchronous playback-ownership clearing plus a playback-preserving bridge edge, and canceledWithResult clipboard/history retention for provider finals or saved HUD partials.
**Commit:** 13020841d799f260204838fe50ca8d24e4eafbcb
**Guard:** Focused coordinator/cancellation/source-contract tests, parsing of every modified Swift file, git diff --check, and repository-skill validation pass locally; Mini Xcode execution and physical triple/playback/cancel acceptance remain required before release.
---


---
**Date:** 2026-07-30T21:33:01Z
**Trigger:** Ethan asked for one Markdown document that her agent can use to reproduce his VoiceInk++ setup
**Symptom:** A friend cannot reproduce Ethan's GPT realtime setup from a settings export alone
**Root cause:** VoiceInk++ exports intentionally omit provider credentials, per-Mode modeConfigurationsV2 overrides the global model picker, and GPT Live Transcribe is currently shipped on codex/gpt-live-transcribe rather than public main
**Fix:** Added ETHAN_VOICEINK_SETUP.md with a secret-free start-to-finish handoff, exact inspected Mode/provider settings, branch pin, provider alternatives, mouse mapping, permissions, and acceptance tests
**Commit:** a8366f0
**Guard:** Credential-pattern scan, Markdown diff check, official OpenAI reference reachability, remote branch SHA verification, and per-Mode acceptance checklist
---


---
**Date:** 2026-07-29T18:17:23Z
**Trigger:** Ethan reported that starting recording B before A finished caused the previous transcription to paste and asked for logging on the next occurrence.
**Symptom:** A rapid-overlap report could not be diagnosed later because the managed delivery trace was ephemeral and omitted the full recording, streaming, and pipeline lineage.
**Root cause:** The trace lived only under /tmp and retained delivery events without every immutable generation, sequence, recording-session, transcription, audio-file, final-length, and digest boundary needed to distinguish late job A from stale text delivered as job B.
**Fix:** Commit 4561588 made live-delivery-trace.sh persist privacy-bounded daily mode-0600 logs for seven days and allowlisted the complete job/provider/delivery lifecycle while redacting provider error bodies and excluding transcript text.
**Commit:** 4561588
**Guard:** bash -n, git diff --check, quick_validate.py, a redaction fixture, verified 0700/0600 permissions, and a real complete generation 2 sequence 44 trace through pipeline removal with no transcript fields.
---


---
**Date:** 2026-07-29T17:57:44Z
**Trigger:** Ethan reported that immediately starting another recording pasted or replaced it with the previous message and supplied the 18:47-18:48 history screenshot.
**Symptom:** A rapid Primary A-stop then B-start appeared to paste A as B and suggested the previous transcript had been reused.
**Root cause:** The correlated v2.0.268 run had distinct immutable WAVs and jobs: A stopped at 18:47:53.621, B started at 18:47:54.170, and A's 131-character final completed at 18:47:54.480 while B was recording. B's separate 4.441-second WAV was effectively silent (mean -42.9 dB, max -29.2 dB), produced zero committed segments, and its completed-audio fallback also returned empty. A was late-but-correct delivery; B never produced text.
**Fix:** Investigation only: preserve FIFO delivery and the rule that starting B does not cancel A. Diagnose this symptom by correlating start/stop/final timestamps, immutable audio identity, audio level, and history status before changing job ownership or dropping an earlier Primary result.
**Commit:** investigation-only
**Guard:** The physical evidence showed four distinct WAV basenames and hashes around rows 5025-5028; existing eagerStreamingFinalsMayFinishInReverseButDeliverInRecordingOrder and one-shot audio-identity tests preserve ordered non-reused results. The managed live-delivery trace remains the acceptance tool for any future case where B contains real speech but receives A's digest.
---


---
**Date:** 2026-07-29T17:04:57Z
**Trigger:** When adding or repairing an OpenAI Realtime transcription provider, run .agents/skills/learnings/scripts/openai-transcription-probe.swift with synthetic PCM24k and WAV before building or changing the installed model.
**Symptom:** GPT Live Transcribe was implemented and unit-tested, but the first real WebSocket session update was rejected before audio could stream.
**Root cause:** The Realtime connection URL incorrectly used gpt-live-transcribe as the session model. A transcription model belongs only at audio.input.transcription.model; the dedicated connection must use ?intent=transcription.
**Fix:** Open the WebSocket at wss://api.openai.com/v1/realtime?intent=transcription, then send the transcription session.update with gpt-live-transcribe, 24 kHz PCM, xhigh delay, languages, prompt, and validated keywords. Keep gpt-transcribe on the file endpoint as the empty-live fallback.
**Commit:** 33729ea847a338858329542d86454676178ba8dd
**Guard:** A privacy-bounded synthetic live probe produced session.updated, 14-15 real deltas, and a non-empty completed transcript; the completed-WAV probe also accepted languages[] and keywords[] and returned non-empty text. Mac Mini direct xcrun xctest named and passed all 73 tests at 33729ea after the canonical TestManager stall. Signed v2.0.268 is installed with PID 99337, CDHash 592df3ac0104d33a22a913dc97f6e58e957ca371, deep/strict signing, Automation=true, all seven Modes on gpt-live-transcribe/realtime/en, and official VoiceInk unchanged. Physical microphone/HUD/final-delivery acceptance remains pending.
---


---
**Date:** 2026-07-27T19:45:33Z
**Trigger:** Ethan asked for Primary double-press pause/resume to leave YouTube and other media alone because he wants to control playback himself while capture is paused.
**Symptom:** Pausing microphone capture posted `recordingStopped` and resumed `PlaybackController`, which could start YouTube or another paused source; resuming capture posted `recordingStarted` and paused playback again.
**Root cause:** The original pause implementation modeled an in-session capture pause as a temporary recording stop followed by a new recording start, even though the WAV, realtime provider, destination, and HUD remain one continuous session.
**Fix:** Commit 194c1dd removes playback-controller and YouTube-helper lifecycle actions from successful in-session pause/resume. VoiceInk++ may still lift its optional system-output mute while capture is paused and restore that mute when capture resumes; only actual recording start and final stop/cancel own the paired media/YouTube-helper lifecycle.
**Commit:** 194c1dd5e8dc0fcb93ef75aa48040252aad14580
**Guard:** Mac Mini canonical Debug Xcode test action compiled before the known TestManager stall; fresh direct `xcrun xctest` named and passed all 70 tests, including `capturePauseResumeNeverControlsPlaybackOrYouTubeHelper`, paused-audio gating, Primary isolation, realtime HUD-only, and both Next routes. Signed v2.0.267 is installed with PID 24561 and CDHash acff3194dd84b88c427f2169770c5409fcbe0aaf; deep/strict signing and Automation=true verify, and `/Applications/VoiceInk.app` remained byte-identical. A physical double-click/media observation remains pending and must confirm playback does not change on either transition.
---


---
**Date:** 2026-07-26T19:39:25Z
**Trigger:** Ethan reported that a rapid new recording after stopping the previous one sometimes did not paste, did not appear to transcribe, or pasted the older result.
**Symptom:** Rapidly starting and stopping a new realtime recording while an older result was still finishing could leave delivery missing, delayed, or apparently paired with the older transcript.
**Root cause:** AssemblyAI provider finalization still began only when the serial post-processing queue reached that job. An older job could therefore keep a stopped session socket open while a newer recording connected, and final completion timing was not separately bound from FIFO delivery timing.
**Fix:** Commit 3776298 gives each streaming recording one audio-bound, one-shot finalization task; AssemblyAI starts provider commit/close at stop, while the serial queue awaits that exact result and still delivers immutable jobs in recording order. Startup completion, cancellation, empty-final batch fallback, Primary/Next routing, and shared-resource guards remain independent.
**Commit:** 3776298fd04e6ffd251f76302358050303291b3e
**Guard:** Fresh Mac Mini direct xcrun xctest passed all 69 named tests, including reverse provider completion with FIFO delivery, one-shot audio identity rejection, per-session cancellation, startup-before-commit ordering, reset drain, immutable job identity, empty-final fallback, realtime HUD-only, Primary isolation, and both Next-route guards. Physical rapid A/B AssemblyAI trace remains the release acceptance gate.
---


---
**Date:** 2026-07-26T19:05:28Z
**Trigger:** Ethan's screenshot showed no Universal Pro 3 under Custom and he asked for Soniox, Universal, and other configured transcription models in one list.
**Symptom:** AI Models > Custom showed only the Deepgram proxy, so connected Universal-3.5 Pro, Universal-2, and Soniox appeared to be missing even though they were configured and usable.
**Root cause:** The third catalog tab was hard-coded to render only OpenAI-compatible CustomCloudModel endpoints; connected provider models were visible only by drilling into Cloud provider panels.
**Fix:** Commit 772e1d6 renames the tab Configured and lists every model from providers with stored credentials alongside custom endpoints, sorting models used by any Mode first and marking Universal-3.5 Pro In use.
**Commit:** 772e1d6602f0026e8e306a6d2bdb7d3081523e9d
**Guard:** Mac Mini direct xcrun xctest named and passed all 65 tests including configuredCatalogListsEveryModelFromConnectedProviders after the canonical TestManager stall. Signed v2.0.265 is installed with CDHash 2a60d81bef187d9d714a8ca2528812ba172a6782, deep/strict signing and Automation=true; Computer Use visibly confirmed Universal-3.5 Pro, Soniox V5, Universal-2, and Deepgram in Configured.
---


---
**Date:** 2026-07-26T00:05:14Z
**Trigger:** Ethan asked to replay roughly 20 prior recordings, rank AssemblyAI against Soniox, and tell him which is better.
**Symptom:** The provider choice needed same-audio evidence rather than vendor claims after AssemblyAI Universal-3.5 Pro max-accuracy became usable.
**Root cause:** On the latest 20 meaningful saved dictations, the models were often equivalent but had different short-utterance and latency tradeoffs; the corpus contained only three Vocabulary terms and did not materially stress proper-noun prompting.
**Fix:** Keep the result as a measured comparison, not a universal winner: normalized text matched on 7/20; conservative review scored Soniox 4 clear wins, AssemblyAI 2, and 14 ties or audio-uncertain cases. Soniox database-recorded post-stop median was 265 ms versus AssemblyAI termination median 934 ms; AssemblyAI p95 was 1.797 s versus Soniox 3.890 s because Soniox had two very-short-clip outliers. AssemblyAI remains selected only because Ethan explicitly requested the live test.
**Commit:** b4d6495
**Guard:** Private report voiceink-realtime-stt-comparison-1785023509121.json is mode 0600 under /private/tmp and contains 20 successful universal-3-5-pro/max_accuracy/en/no-prompt comparisons. Do not publish transcripts or promote either model from this narrow corpus; treat unauditioned disagreements as ties and rerun a proper Vocabulary-heavy corpus before a durable default decision.
---


---
**Date:** 2026-07-26T00:04:01Z
**Trigger:** Ethan requested a same-recording quality and latency comparison and continued using VoiceInk++ during the long run.
**Symptom:** A 20-recording Soniox-versus-AssemblyAI comparison stopped at sample 12 with Unauthorized Connection: Too many concurrent sessions while Ethan used VoiceInk++ live.
**Root cause:** The account concurrency boundary can overlap the private comparison WebSocket with a real VoiceInk++ recording, and the first harness opened the next session immediately after close with no contention retry or report resume.
**Fix:** Commit b4d6495 makes the private harness await WebSocket close, yield with bounded backoff only for the exact concurrency error, resume successful row IDs from an existing mode-0600 report, and exclude sub-half-second history artifacts.
**Commit:** b4d6495
**Guard:** The interrupted report resumed without retranscribing ten completed rows, yielded twice to a live VoiceInk++ session, then completed 20/20 with universal-3-5-pro, max_accuracy, en, Vocabulary keyterms, and no contextual prompt. Node syntax, dry-run corpus checks, skill validation, and diff checks pass.
---


---
**Date:** 2026-07-26T00:04:01Z
**Trigger:** Ethan authorized reusing the AssemblyAI key already configured on his Mac Mini and asked to use the new realtime model.
**Symptom:** AssemblyAI Universal-3.5 Pro max-accuracy was implemented in v2.0.264, but the live Mac still used Soniox because its AssemblyAI credential and per-Mode selection were absent.
**Root cause:** VoiceInk++ LOCAL_BUILD stores provider keys as UserDefaults Data, all seven modeConfigurationsV2 records override the top-level model, and WhisperPrompt.init rewrites an empty English TranscriptionPrompt to its stock greeting on launch.
**Fix:** Securely piped the already-authorized AssemblyAI credential from the paired Mini without exposing it, proved universal-3-5-pro/max_accuracy/en with one saved-audio endpoint probe, switched all seven Modes plus CurrentTranscriptionModel, preserved every auto-send field, and neutralized the inherited sample as an explicit blank English custom prompt that AssemblyAI trims to nil.
**Commit:** 5c22c13
**Guard:** Installed signed v2.0.264 remained CDHash 38ff5592981cc6590c500ba3a8a3c326173b5f01 with Automation=true; post-restart defaults show 7/7 universal-3-5-pro realtime en with Enter preserved, and PID 97722 logged Streaming start requested model=Universal-3.5 Pro then a non-empty 122-character final. Never expose or record provider credentials.
---


---
**Date:** 2026-07-25T22:25:00Z
**Trigger:** Ethan asked whether a slightly slower but higher-quality real-time model could beat Soniox V5 while keeping post-stop waits bounded.
**Symptom:** “Real-time” can be mistaken for a guarantee that stop latency never grows, and provider model names conceal whether VoiceInk++ actually supports their quality controls and Vocabulary.
**Root cause:** Current official APIs expose different quality-first streaming controls. AssemblyAI Universal-3.5 Pro Streaming offers `max_accuracy`, contextual prompting, and keyterms, but VoiceInk++ still registers `universal-3-pro` and the pinned LLMkit adapter recognizes only that older name, does not send the new `mode`, and would omit keyterms for an unrecognized 3.5 name. Speechmatics Enhanced is already wired with custom Vocabulary and a fixed two-second `max_delay`; its official guidance says four seconds reaches Batch-equivalent accuracy and two seconds is roughly one-percent below Batch. OpenAI `gpt-realtime-whisper` offers `high`/`xhigh` delay tuning but requires a dedicated Realtime integration and does not support prompt steering. Deepgram Nova-3 already streams with `en-GB` and keyterms, whereas Flux is optimized for conversational turn-taking rather than long-form dictation. Streaming normally keeps up while speech is arriving, so post-stop work is mainly the unfinalized tail; it is not an absolute bound when the network/provider falls behind or VoiceInk++ receives an empty final and invokes its existing completed-audio Batch fallback.
**Fix:** Investigation only. Keep Soniox V5 as the accepted default until identical real microphone recordings prove a replacement. Test Speechmatics Enhanced at the current two-second delay as the lowest-effort quality comparator, and treat AssemblyAI Universal-3.5 Pro Streaming `max_accuracy` as the strongest quality-first integration candidate. Measure stop-to-final p50/p95, proper-noun/Vocabulary accuracy, punctuation/edit burden, empty-final/fallback rate, and cost.
**Commit:** investigation-only
**Guard:** Never call a vendor universally better from its own benchmark. Before selecting AssemblyAI 3.5, update the registry and streaming adapter deliberately and prove the exact model, `max_accuracy`, prompt, and keyterm parameters in a sanitized endpoint test. Before changing Speechmatics delay, expose or deliberately set it and test real long dictation; do not infer a guaranteed stop bound from partial HUD text.
---

---
**Date:** 2026-07-25T21:58:00Z
**Trigger:** Ethan reported another apparent paste-plus-Return miss in Claude and asked for a Computer Use investigation of Claude Code.
**Symptom:** Foreground Primary delivery in Claude appeared intermittent even though VoiceInk++ logged both the paste command and Return event as posted.
**Root cause:** The reported surface was Claude Desktop 1.24012.9 in Code mode (`/Applications/Claude.app`, PID 52609), not Claude Code inside a terminal/editor host. The correlated 22:53:50 run selected `primaryCurrentInput`, resolved `targetAutoSend=enter`, posted Command-V, waited 100 ms, and posted one humanized HID Return while Claude remained frontmost; Computer Use then showed the submitted message and Claude responding. In the disposable Claude task, a settable prompt plus labelled Send control accepted ordinary Return both while idle and while another response was running; adding a draft during the latter changed Stop to Send and Return submitted the steering prompt. Claude therefore does not require a different key. The remaining unobserved boundary is whether its Electron prompt has consumed Command-V by the time VoiceInk++ posts Return; event-post success alone cannot prove that.
**Fix:** Investigation only; no runtime behavior changed. Keep Claude Desktop separate from Claude Code host testing, preserve the running bounded delivery trace, and correlate the next visible miss with composer/Send state before changing the generic Primary delay or event route.
**Commit:** investigation-only
**Guard:** Disposable Computer Use probes visibly submitted and cleared the Claude prompt in idle and in-flight states without touching Ethan's active task. Do not add a Claude-specific Primary path: Primary must remain base-current-input. If a later trace proves the prompt still contains the transcript after Return, compare the current 100 ms settle with upstream VoiceInk's 500 ms delay using a uniquely numbered signed build and repeated physical foreground tests.
---


---
**Date:** 2026-07-25T18:57:39Z
**Trigger:** Ethan asked for the live website URL and for Claude Opus 5 to review and improve the already signed-off public launch.
**Symptom:** The public Pages route lab still claimed Primary locked the exact input focused at stop, duplicated route copy in JavaScript, and hid the two Next routes when JavaScript was unavailable.
**Root cause:** The public site predated the primaryCurrentInput isolation contract, and the same routing explanation was maintained separately in HTML, JavaScript, and README without contract-level validation.
**Fix:** Commit b9783c4 makes HTML the three-route source of truth, keeps Primary base-current-input at final delivery, limits exact ownership to Next, adds progressive enhancement and accessibility fixes, and aligns README, agent support, permissions, source-only guidance, and pause/resume copy.
**Commit:** b9783c430175535dbe194f05a71c1887d9fb8812
**Guard:** Static-site validator, html-validate, node --check, markdown-link-check, structured-file checks, local HTTP checks, and diff checks passed. GitHub Pages built from main/docs with HTTPS; live HTML/CSS/JS hashes match local b9783c4 and the custom 404 returns the intended page. Personal-Chrome visual QA was unavailable because the only verified personal window was an unrelated LinkedIn tab on Ethan's active display.
---


---
**Date:** 2026-07-25T18:18:37Z
**Trigger:** Ethan reported the normal stop delay was a bit too long and the failure bar overlapped the heightened real-time block; it should appear above it.
**Symptom:** After adding Primary double-press pause/resume, an ordinary single-press stop felt noticeably delayed, and a warning/error bar overlapped the expanded real-time transcript recorder block.
**Root cause:** VoiceInk++ used Ethan's full 0.8-second macOS double-click preference as its stop-decision delay. Separately, NotificationManager reserved a fixed 34pt recorder height even though the real-time mini HUD occupies 97pt before bottom padding and stacked cards can extend it further.
**Fix:** Commit 4f71b77 caps only the Primary pause gesture at the shorter of the system interval and 0.45 seconds, preserves faster system preferences, and routes notification placement through shared mini-recorder layout metrics for compact, real-time, assistant, and stacked-card envelopes.
**Commit:** 4f71b77
**Guard:** Exact Mac Mini candidate passed all 62 named direct xcrun xctest tests after the canonical locally signed Xcode action compiled then hit the known TestManager stall. New guards prove the 0.8-to-0.45 cap and 16pt notification clearance above one real-time HUD and stacked cards; all existing pause, Primary isolation, Next, realtime HUD-only, Codex/Telegram, and Terminal tests passed. Signed v2.0.263 is installed with CDHash ec64bc2689d79c5fdff4004e597d245db4483d98, deep/strict signing and Automation=true. Ethan then physically confirmed on v2.0.263 that Primary pause/resume still worked and the resumed recording finalized and delivered its transcript, proving the shorter decision window preserved the gesture and post-resume stop path. Separate physical observation of paused-audio/media exclusion and warning-bar clearance remains pending.
---


---
**Date:** 2026-07-25T17:59:10Z
**Trigger:** Ethan asked for a double-click of the Primary trigger while recording to pause temporarily, then another double-click to continue so music could play without being transcribed.
**Symptom:** The Primary mouse button could only start or finalize dictation, so Ethan could not pause mid-recording to listen to music or read without that interval entering the WAV/realtime transcript.
**Root cause:** The Primary shortcut manager had no double-press decision window or paused capture state, and Recorder/CoreAudioRecorder exposed only start/stop rather than an atomic callback gate plus resumable AUHAL capture.
**Fix:** Commit 681e605 adds a macOS-double-click-bounded Primary single-versus-double decision, pause/resume inside the same recording session, atomically gated AUHAL/WAV/realtime callbacks, media and YouTube-helper resume/pause pairing, mirrored amber pause HUD, and pending-stop cancellation before Next; all Primary/Next delivery routes remain unchanged.
**Commit:** 681e60528fe943eacaec6275fee3157682af30d4
**Guard:** Mac Mini canonical Xcode action built but hit the known TestManager stall; direct xcrun xctest named and passed all 59 tests, including new Primary double-press, paused-audio gating, Next-while-paused, modifier, realtime-HUD-only, Primary isolation, Codex/Telegram, Terminal, and second-chance guards. Signed v2.0.262 is installed with CDHash 6e8cf87efa239c203582888b997769494884518e, deep/strict signing and Automation=true. Ethan then physically confirmed the Primary double-press pause/resume gesture worked in a real dictated test on v2.0.262; separate observation of paused-audio exclusion and media/YouTube transitions remains pending.
---


---
**Date:** 2026-07-24T18:43:35Z
**Trigger:** Ethan requested a daily update check, default on, with a disable switch and a notification saying there is a VoiceInk update.
**Symptom:** VoiceInk++ needed a default-on daily upstream update alert that remains review-only and can be disabled in Settings.
**Root cause:** Sparkle installation is deliberately inactive in the commercial-free local fork, and wholesale upstream merges are unsafe because VoiceInk++ diverges in destination, delivery, provider, and UI contracts.
**Fix:** Commit 87165bd replaces the unused Sparkle controller with a 24-hour GitHub latest-release check, deduplicated native notification plus in-app fallback, and a Daily VoiceInk Update Checks Settings toggle; checks never install, merge, or replace either app.
**Commit:** 87165bdc31532cfe4e0d35278eef7a849c361ce2
**Guard:** Fresh Mini candidate passed 52 named direct xcrun xctest tests after the canonical TestManager stall. Signed v2.0.261 is installed with CDHash c0e19e79f02e81bb168f90013d220fd5b454bb1a, deep/strict signing and Automation=true. Launch wrote VIPPLastDailyUpdateCheck; upstream returned v2.0 and VIPPLastNotifiedUpstreamRelease remained absent, proving no false alert. Exact delivery stayed enabled and /Applications/VoiceInk.app was untouched.
---


---
**Date:** 2026-07-24T17:48:57Z
**Trigger:** Ethan: remember this version. It also works for Telegram.
**Symptom:** VoiceInk++ needed a durable working checkpoint after repeated Codex and Telegram latch regressions.
**Root cause:** Signed v2.0.259 preserves the pinned Telegram 12.9/282526 exact-chat identity and one-shot targeted-HID-Return route while adding only the independent ChatGPT build-5828 audit.
**Fix:** No additional runtime change: preserve v2.0.259 commit 049efc7 as the accepted Codex-and-Telegram recordingStart checkpoint.
**Commit:** 049efc7133bf96530ebbff0a965e48e86bb4fbaf
**Guard:** Ethan confirmed Telegram worked. The correlated v2.0.259 trace captured the exact Telegram composer and privacy-bounded visual identity, selected recordingStart, revalidated matching chat identity while OBS remained frontmost, verified background insertion, issued one telegramTargetedHIDReturn, and verified composer clear with success=true verification=verifiedCleared. This proves Telegram recordingStart only; focusedDuringTranscription and wrong-chat rejection remain separate.
---


---
**Date:** 2026-07-24T17:45:18Z
**Trigger:** Ethan reported Codex Next-button latch pasted but no longer sent at all on v2.0.258.
**Symptom:** v2.0.258 inserted a recordingStart transcript into the exact background ChatGPT-hosted Codex composer but never submitted it.
**Root cause:** ChatGPT.app updated to 26.721.31836 build 5828 with Chromium 150.0.7871.128; the bounded tree still exposed exactly one unlabelled idle Send candidate, but the fail-closed audited tuple list ended at build 5813 and rejected it before action.
**Fix:** Commit 049efc7 adds only the exact build-5828 tuple plus wrong-build and wrong-Chromium rejection tests; Primary, insertion, focus preparation, generic Return, verification, and other apps remain unchanged.
**Commit:** 049efc7133bf96530ebbff0a965e48e86bb4fbaf
**Guard:** Signed v2.0.259 passed all 46 named Mini tests. Ethan's 2026-07-24 recordingStart retest verified exact background insertion while Chrome stayed frontmost, resolved FooterActions Send twice, issued one skyLightTargetedSendClick, and this exact dictated message visibly arrived in Codex; post-state remained unreadable/indeterminate, so visible submission is part of acceptance and focusedDuringTranscription remains separate.
---


---
**Date:** 2026-07-24T17:11:26Z
**Trigger:** Ethan reported another failed Codex latch test and asked to return to the earlier unreliable-but-working behavior.
**Symptom:** Signed v2.0.257 selected recordingStart with an exact Codex target and a non-empty Soniox final, but inserted nothing because exact delivery aborted before resolver, paste, or Send.
**Root cause:** The correlated trace failed at the read-only system keyboard-focus snapshot: macOS returned no readable focused element across the prior three-attempt 50 ms window. A separate v257 attempt reached the later saved-wrapper resolver, so these are distinct failure stages.
**Fix:** Commit 5652c3b keeps Primary, exact identity, insertion, and Send unchanged; it makes the focus snapshot return immediately on success but tolerate transient unavailability for nine attempts across at most 200 ms, and adds privacy-safe resolver-stage diagnostics. Signed v2.0.258 is installed with CDHash 3e48da503f346e1eea88b62c4f5c2cc3617a716e.
**Commit:** 5652c3b
**Guard:** Fresh Mac Mini direct xcrun xctest named and passed all 46 tests, including exactNextDeliveryToleratesTransientSystemFocusReadUnavailability, primaryDeliveryUsesOnlyBaseVoiceInkSystemFocusedCommands, secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt, and realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery. Physical Codex latch acceptance remains pending and must agree with the live trace.
---


---
**Date:** 2026-07-24T16:45:54Z
**Trigger:** Ethan asked whether Soniox could be configured for a UK accent.
**Symptom:** Soniox V5 was visibly configured as generic English, so it was unclear whether VoiceInk++ should send a regional `en-GB` locale for Ethan's British accent.
**Root cause:** Soniox's current official language-hints contract accepts ISO language codes and publishes English only as `en`; it exposes no accent or regional-English parameter. VoiceInk++ and its pinned LLMkit adapter therefore correctly send `language_hints=["en"]` with strict English restriction. `en-GB` is not in SonioxProvider's supported-language list and would be normalized back to a supported fallback before a recording.
**Fix:** No runtime change: the active `com.ethansk.VoiceInkPlusPlus` defaults and all seven Mode overrides already select Soniox V5 real-time with `selectedLanguage=en`, which is the strongest documented English configuration. Soniox handles regional accents within its English model; arbitrary context could describe a UK setting but is not a documented accent selector and is not used as one.
**Commit:** investigation-only; installed v2.0.257 implementation unchanged
**Guard:** Before changing a Soniox language value, check the official supported-language and language-hints docs plus `SonioxProvider.languageCodes`; do not copy Deepgram's BCP-47 `en-GB` value into Soniox.
---

---
**Date:** 2026-07-24T16:45:53Z
**Trigger:** Ethan reported “couldn't verify the saved background input” and no pasted result from the Codex latch behavior.
**Symptom:** Installed v2.0.257 captured Codex as the locked destination, but a Next-while-recording attempt inserted nothing and surfaced the saved-background-input warning.
**Root cause:** The correlated trace selected `recordingStart`, captured the exact Codex `AXTextArea`, and received a non-empty 85-character Soniox final. Delivery then failed before any text insertion or Send lookup because `prepareBackgroundDelivery` could not re-resolve the saved Codex element/window after another app became frontmost. The current coarse error does not distinguish an unreadable retained window/wrapper from a rejected context fingerprint.
**Fix:** Investigation only: keep the exact-input failure closed and isolate the next repair to saved Codex element/window re-resolution diagnostics. Do not change Soniox, targeted Unicode, or Return/Send handling for this symptom because none of those stages ran.
**Commit:** investigation-only; installed v2.0.257 implementation unchanged
**Guard:** Correlated trace at 2026-07-24 17:36:15–17:36:25 BST proves `recordingStart`, `targetCaptured=true`, Soniox `finalChars=85`, then `Background exact-input preparation could not resolve the saved element/window`; require resolver-stage diagnostics and a physical build-5813 Next-route rerun before any implementation is accepted.
---

---
**Date:** 2026-07-24T01:08:55Z
**Trigger:** Ethan reported v2.0.255 was not reliably pressing Enter in Codex, suggested a small delay, then physically confirmed v2.0.257: 'Okay, it's working.'
**Symptom:** VoiceInk++ v2.0.255 could paste into the current Codex composer but ordinary Primary Return was intermittent or absent.
**Root cause:** The base current-input route had no intentional post-paste settle: live v255 timing could put Return only about 31 ms behind Command-V, while upstream VoiceInk deliberately allows 500 ms for the destination to consume the paste.
**Fix:** Commit bd6beae keeps Primary structurally isolated and generic, but adds one bounded 100 ms wait between confirmed Command-V posting and the Mode's ordinary HID auto-send; v2.0.257 was built, signed, installed, and Ethan confirmed that normal Primary paste plus Return worked.
**Commit:** bd6beae
**Guard:** Mac Mini direct xcrun xctest named and passed all 45 tests. Installed v2.0.257 CDHash 9664c70e1c4af3939da269b445ebda2f04bb4b0a produced two consecutive primaryCurrentInput traces with targetCaptured=false, appSpecificDelivery=false, commandPosted, and settleMs=100 before Ethan said it was working. This accepts only foreground Primary in Codex; it does not accept either Next route.
---


---
**Date:** 2026-07-24T00:23:43Z
**Trigger:** Ethan requested stripping VoiceInk++ of payments, Pro purchase prompts, and related commercial notifications.
**Symptom:** VoiceInk++ still contained upstream Pro purchase, trial, license-validation, affiliate-promotion, and remote promotional-announcement surfaces that are irrelevant to Ethan's personal fork.
**Root cause:** The fork inherited VoiceInk's commercial distribution layer and onboarding license gate even though VoiceInk++ is independently configured and has no need to sell or validate Pro access.
**Fix:** Removed the commercial managers, views, onboarding gate, transcript trial-expiry injection, affiliate and upgrade promotions, remote announcement runtime, commercial localizations, and Polar dependency; preserved functional errors, recorder feedback, macOS notifications, and Sparkle updates; migrated legacy onboarding stage license to trust.
**Commit:** 3590c3648d6bcbbf12dc86e3ee2afed79b47e193
**Guard:** CommercialFreeDistributionTests scans project membership and source for forbidden commercial runtime symbols; README and UPDATING document the commercial-free distribution contract. Exact signed v2.0.255 passed 45 named xctest tests, deep/strict signature validation, Automation entitlement inspection, and bundle-string audit before install.
---


---
**Date:** 2026-07-23T23:47:35Z
**Trigger:** Ethan reported that Soniox realtime Primary pasted without Return and sometimes appeared not to paste after the HUD-only release.
**Symptom:** Post-install v2.0.254 traces in Codex issued the ordinary Primary Cmd-V plus immediate HID Return, while otherwise identical Chrome Primary traces pasted non-empty finals and ended with `targetAutoSend=none` / `autoSend=none`.
**Root cause:** Primary was correctly isolated from exact/latch delivery, but the saved Chrome Mode still had `autoSendKey=none` under the historical “TOO DANGEROUS” preference. Realtime finalization and destination routing cannot manufacture Return when the resolved current-app Mode explicitly disables it.
**Fix:** Configuration-only: after Ethan explicitly superseded that safety preference, the Chrome Mode was changed to `autoSendKey=enter` and VoiceInk++ v2.0.254 was restarted. All seven saved Modes now use Soniox V5 realtime, English, paste output, and Enter; Next-button code and the signed binary are unchanged.
**Commit:** configuration-only; installed implementation `e1a1108` unchanged
**Guard:** Diagnose these paths independently: `finalChars=0` requires completed-file fallback; non-empty `primaryCurrentInput` plus `targetAutoSend=none` requires checking the resolved Mode; non-empty `targetAutoSend=enter` must log the immediate HID auto-send. Never “fix” either case by sending Primary through app-specific exact delivery.
---

---
**Date:** 2026-07-23T23:36:13Z
**Trigger:** Ethan reported that Primary sometimes pasted without Return or did not paste when stopping Soniox realtime while still speaking.
**Symptom:** A very short Soniox V5 realtime Primary recording could stop with finalChars=0, causing a blank paste attempt or no useful paste even though ordinary Primary routing remained correct.
**Root cause:** StreamingTranscriptionSession treated every successful stopAndGetFinalText return, including empty or whitespace text, as a completed final and therefore bypassed the existing completed-file fallback.
**Fix:** Build 254 classifies empty realtime finals as incomplete and runs the same audio through the provider batch path before the unchanged base Primary paste plus Mode Return; non-empty realtime finals remain immediate and Next-button delivery code is untouched.
**Commit:** e1a1108c01a6d1326b35e902bcc1c59390439bf1
**Guard:** Mac Mini direct xcrun xctest named and passed all 43 tests including emptyRealtimeFinalFallsBackInsteadOfDeliveringBlankText, realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery, Primary isolation, and both Next ownership guards. Signed v2.0.254 is installed with CDHash 834dcfdd83c3ad85e066c8883f2723740736276e; physical empty-final fallback still needs a naturally reproduced short stop.
---


---
**Date:** 2026-07-23T15:44:12Z
**Trigger:** Ethan confirmed: Soniox partials stay in the black float and final paste/send happens once on stop.
**Symptom:** The proposed Soniox real-time design would mirror provisional speech into another app while recording, although the simpler desired behavior is to keep live text in VoiceInk++ and paste only once on stop.
**Root cause:** An earlier dictated request was interpreted as destination-side live drafting; Ethan later explicitly corrected it before that e19a123-through-2332296 experiment was physically accepted.
**Fix:** Build 253 stays on the pre-draft lineage, documents HUD-only partials, adds intent comments, and guards that partial callbacks update recorder state while TranscriptionPipeline performs one final delivery. The exact committed source was built/tested on the Mac Mini, bundle-preserving transferred, signed with the stable local identity plus Automation entitlement, and installed as VoiceInk++ v2.0.253.
**Commit:** e802c9c
**Guard:** A fresh direct xcrun xctest run named and passed all 42 tests, including realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery, Primary isolation, Next ownership, and secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt. Installed v2.0.253 has CDHash d23da19ac75cc36b4cb4f7cd845a957779135def, passes deep/strict signing, retains Automation=true, contains no RealtimeInputDraftSession symbol, and left /Applications/VoiceInk.app byte-identical. Physical Soniox HUD/final delivery and both Next routes remain pending and must not be inferred from tests.
---


---
**Date:** 2026-07-23T00:37:25Z
**Trigger:** Ethan asked whether the other voice model was working and required it to be selected only after a real successful test.
**Symptom:** Soniox real-time initially looked as though it timed out, so every active Mode remained on tuned Deepgram with real-time disabled.
**Root cause:** The first standalone probe waited for the WebSocket connection to emit finished after sending Soniox <fin>, but Soniox intentionally keeps that stream open; VoiceInk++ correctly treats the committed final token after <fin> as completion.
**Fix:** A corrected funded-account probe sent synthetic non-private speech to Soniox stt-rt-v5, received a committed non-empty 69-character transcript in 4.99 seconds, and all seven live Mode records plus CurrentTranscriptionModel were switched to Soniox V5 stt-async-v5 with real-time enabled before launching v2.0.249. Ethan's first real microphone recording then connected in 0.426 seconds and produced a committed 99-character final transcript 0.320 seconds after stop.
**Commit:** runtime configuration on installed v2.0.249 source 5c85c78
**Guard:** After launch, defaults prove 7/7 Mode records select stt-async-v5 with isRealtimeTranscriptionEnabled=true; the app resolves that pair to stt-rt-v5. The live microphone trace confirms the streaming provider itself. That run's later Telegram exact-input resolution failure is separate delivery evidence and must not be misdiagnosed as a Soniox failure.
---


---
**Date:** 2026-07-22T00:33:19Z
**Trigger:** Ethan reported Transcribing was stuck and urgently requested rollback, suspecting the newly selected model.
**Symptom:** VoiceInk++ stayed on Transcribing for minutes after otherwise working v2.0.248 delivery changes.
**Root cause:** The active com.ethansk.VoiceInkPlusPlus modeConfigurationsV2 entries all overrode CurrentTranscriptionModel with Soniox V5 (stt-async-v5) and real-time enabled. Soniox accepted the WebSocket, then returned 'Organization balance exhausted'; the socket disconnected and batch fallback waited for its network timeout. Inspecting the legacy com.prakashjoshipax.VoiceInk preference domain falsely suggested tuned Deepgram was active.
**Fix:** Operational configuration rollback only: after a five-second heads-up and cooperative quit, set all seven VoiceInk++ modes plus CurrentTranscriptionModel to deepgram-nova-3-tuned-(local-proxy), set real-time false for every mode, live-tested the local proxy with synthetic speech (HTTP 200 in 1.57s), then relaunched the unchanged signed v2.0.248 app.
**Commit:** configuration-only; installed implementation 6ea179f unchanged
**Guard:** For a stuck Transcribing report, inspect the active bundle domain com.ethansk.VoiceInkPlusPlus and decode every modeConfigurationsV2 selectedTranscriptionModelName/isRealtimeTranscriptionEnabled before changing code or downgrading the binary. Correlate StreamingTranscriptionService's 'Streaming start requested model=' and server error; CurrentTranscriptionModel alone is not authoritative when a Mode override exists. Switch providers only after a direct live endpoint transcription succeeds.
---


---
**Date:** 2026-07-23T00:37:25Z
**Trigger:** Ethan required that while the floating black bar is visible the Next button must never go to the next song.
**Symptom:** A Next-button press intended for VoiceInk++ could advance media when the black recorder/transcription bar was still visible but the newest session was no longer internally eligible to latch.
**Root cause:** The event tap tied ownership to exact-route eligibility and the exact-delivery flag instead of the user-visible recorder-panel lifetime, so timing at the delivery cutoff could leak the same physical press to Next Song.
**Fix:** RecordingShortcutManager now consumes both halves of every Next Track press while any recorder panel is visible; eligible presses still perform their existing route and ineligible presses are no-ops. Build 249 updates the destination contracts and version.
**Commit:** 5c85c78e41e364f46cbbfffb160ba30dfd0fcb11
**Guard:** Mac Mini Xcode build plus fresh direct xcrun xctest named and passed all 40 tests, including nextTrackNeverPassesThroughWhileRecorderPanelIsVisible and secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt. Signed v2.0.249 installed with CDHash 51208b063ef424977b1d0aff6a6a1144f24cc6bf; physical G HUB test remains pending.
---


---
**Date:** 2026-07-21T23:22:09Z
**Trigger:** Ethan asked whether recording could start without dismissing an open right-click/context menu.
**Symptom:** Opening a right-click context menu and pressing the modifier-only Primary shortcut dismissed the menu when recording began.
**Root cause:** ShortcutMonitor detected the Shift-Control-Option chord but returned every flagsChanged event downstream, so the foreground app also received the completed chord that VoiceInk++ had already consumed logically.
**Fix:** Use a pure modifier-sequence reducer that suppresses only the completed owned chord and full-chord repeats; forward partial modifiers and every release so other apps remain balanced and no modifier can stick.
**Commit:** 75f63475b4533ceaa4b882b13fc36284f0284faf
**Guard:** primaryModifierChordSuppressesOnlyTheCompletedPress passed in the 39-test Mini run. Signed v2.0.247 is installed; physical context-menu preservation remains pending.
---


---
**Date:** 2026-07-21T23:22:09Z
**Trigger:** Ethan reported Telegram latch regression after the earlier accepted v2.0.245 result.
**Symptom:** The pinned Telegram exact-chat route could reject the same Saved Messages composer because the retained full header digest changed.
**Root cause:** A privacy-safe live probe kept the Telegram window dimensions fixed but observed eight full-header pixel hashes in about one second; the crop included Telegram's dynamic status/activity row even though the avatar and primary title row were unchanged.
**Fix:** Hash only the audited avatar plus primary title row, still byte-for-byte and tuple/layout pinned; retain full-header digest only as drift telemetry and keep every existing exact editor/window/internal-focus boundary.
**Commit:** 009743fbf3774e84b09bcdf264fd0c310497ec24
**Guard:** Dynamic-status and changed-title digest tests passed in the 39-test Mini run. Signed v2.0.247 is installed, but Telegram physical background routes and wrong-chat rejection remain pending.
---


---
**Date:** 2026-07-21T23:22:09Z
**Trigger:** Ethan reported that Codex latch Send regressed on v2.0.246.
**Symptom:** v2.0.246 latched and inserted into the exact background ChatGPT-hosted Codex composer, but auto-send reported that no semantic Send control was available.
**Root cause:** The running host updated to ChatGPT.app 26.715.70719 build 5650 with Chromium 150.0.7871.124; the sole idle unlabelled action remained present, but the fail-closed audited tuple list ended at builds 5551 and 5591, so candidate classification stayed auditedUnlabelled=0.
**Fix:** Add only the exact ChatGPT build-5650 tuple after offline source plus runtime AX diagnostics proved the existing idle-Send versus labelled-Stop boundary.
**Commit:** eb1cb8fd01e0f91f9f10242e004fe80d132a8322
**Guard:** Positive build-5650 and future-build-5651 rejection tests passed in the 39-test Mini run. Signed v2.0.247 from 60d9d6d is installed with CDHash 781f46d54dc1cd1e41e951a2d834a27c9d66e081. Ethan then physically confirmed the `recordingStart` Next route: while VS Code remained frontmost, the trace proved exact background insertion, resolved and invoked the audited FooterActions Send control, and this dictated message arrived in Codex. Post-action AX state was unreadable/indeterminate, so do not generalize that verifier result or mark the distinct `focusedDuringTranscription` second-chance route accepted yet.
---


---
**Date:** 2026-07-21T22:23:17Z
**Trigger:** Ethan reported that starting a new transcription after or while the previous one transcribed could sometimes paste the old value and requested race hardening.
**Symptom:** Starting a new recording while the previous result was still transcribing could appear to paste the older result, and prior traces could not prove whether audio, result, and delivery still belonged to one job.
**Root cause:** The engine had no immutable cross-stage job identity; duplicate starts could be scheduled before session creation, reset cancelled only the retained tail while older tasks could remain alive, a new generation could begin before cancelled work unwound, very fast stops could reread mutable Mode/model defaults, and late streaming preparation could attach an older callback to a newer recorder. A follow-up audit also found that speculative Whisper/FluidAudio preload and cleanup could cross another live session's shared-resource ownership.
**Fix:** Commit ad064a0 adds generation plus sequence plus recording-session plus transcription plus normalized-audio lineage, synchronous start reservation, per-job frozen audio/model/request/streaming state, reset invalidation and a drain barrier, stale-delivery refusal, and privacy-safe ID/length/digest logs. Commit 8562411 adds the shared-model lifecycle boundary: overlap skips speculative preload, task-specific cleanup requires zero remaining sessions plus current lineage, cleanup is a start barrier, and full reset drains cancelled jobs before teardown. Commit 5e12598 corrects only the Swift Testing assertion wrappers.
**Commit:** 85624110232d04143ff9a0cf8d1cf61349dd7a94
**Guard:** The exact v2.0.246 candidate at 8562411 was freshly compiled on the Mac Mini. The canonical Xcode action compiled but stalled in its UI runner; direct xcrun xctest against that exact Debug bundle named and passed all 38 tests, including seven lineage/overlap/reset cases and the shared-resource ownership case. Runtime acceptance still requires a live overlapping A/B trace proving distinct audio-result-delivery tuples.
---


---
**Date:** 2026-07-21T01:00:07Z
**Trigger:** Ethan physically exercised both Telegram Next-button routes in Saved Messages on installed v2.0.245 and confirmed that they submitted successfully while another app remained frontmost.
**Symptom:** v2.0.244 could preserve and revalidate Telegram's exact background composer through a privacy-bounded visual identity, but Telegram exposed no AX Send control and ignored the ordinary two-event process-targeted Return used by earlier experiments.
**Root cause:** Telegram 12.9 build 282526 accepts background Return only when the already-verified composer receives a HID-system event source sequence with an empty modifier-state boundary, Return down/up, and restoration of the live combined-session modifier state. The exact chat still cannot be inferred from Telegram's hidden background AX tree, so the pinned visual-header digest and retained editor/window boundary remain mandatory before insertion and Return.
**Fix:** Commits e200052 and 99a596b add one Telegram-only, one-shot `telegramTargetedHIDReturn` route after fresh visual chat-identity revalidation. Signed v2.0.245 is installed with Screen Recording enabled. Live Saved Messages traces prove both `recordingStart` and `focusedDuringTranscription`: `visualIdentity=true`, exact background insertion verified, Terminal remained frontmost, the Telegram composer cleared, and auto-send finished `success=true verification=verifiedCleared` in 66 ms and 40 ms respectively.
**Commit:** 99a596b9641ab0c27491704c6f3c1a77004e1a43
**Guard:** The canonical Mini Xcode action built and then stalled in TestManager; a fresh direct `xcrun xctest` run named and passed all 30 tests. Installed v2.0.245 has CDHash `9857ba882d2ff2f9064edcf79f055dd9e7dccdd1`, passes deep/strict signing, retains Automation=true, and left `/Applications/VoiceInk.app` untouched. This accepts only both background Next routes for pinned Telegram 12.9/282526 Saved Messages. Foreground Primary and wrong-chat fail-closed remain physically untested, and the HID sequence must never become a generic process-targeted Return fallback.
---


---
**Date:** 2026-07-20T21:54:29Z
**Trigger:** Ethan designated v2.0.243 as the checkpoint and chose Telegram as the next compatibility target.
**Symptom:** v2.0.243 kept Primary usable but both tested Telegram Next routes failed before insertion because the saved Telegram window could not be re-resolved after backgrounding.
**Root cause:** Telegram 12.9 build 282526 exposes a parentless message AXTextArea and no readable selected-chat title in that window's AX descendants, so the generic saved-window resolver could neither prove ownership nor safely identify the selected chat after backgrounding.
**Fix:** Commits bc060a2 and 4fa8ec9 add an isolated Telegram path: exactly one same-PID enclosing window may own the parentless composer; readable AX chat anchors are preferred, otherwise only the pinned Telegram tuple and header-crop SHA-256 identity may cross the gate; identity is revalidated before one-shot AXSelectedText insertion and an explicit labelled Send. Signed v2.0.244 is installed with exact delivery enabled, while v2.0.243 remains the rollback checkpoint.
**Commit:** 4fa8ec9a10ecdc68f57f2c71314ad20d23272e52
**Guard:** The canonical Mini runner compiled but stalled before named tests; a fresh Debug direct xcrun xctest run named and passed all 29 tests, including secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt and the Telegram identity/insertion tests. Installed v2.0.244 has CDHash 98859c850d863e194281355fc4384a867f795d98, passed deep/strict verification, retains Automation=true, and left official VoiceInk build 202 untouched. Do not accept Telegram until Saved Messages physically proves Primary plus both Next routes, no focus theft, Send clear/reset, and wrong-chat rejection where safely available.
---


---
**Date:** 2026-07-20T20:54:19Z
**Trigger:** Ethan clarified that v2.0.243's normal Primary route works but the latch behavior does not, designated v2.0.243 as a checkpoint, and chose Telegram as the next app to focus on.
**Symptom:** A Codex second-chance trace showed exact capture, verified background insertion, bounded Send-control resolution, and one issued action, but the post-action composer became unreadable and the user-visible latch result did not submit. The immediately following Primary current-input runs did submit. Two Telegram latch runs failed earlier, before insertion, because the saved Telegram window could not be re-resolved after it was backgrounded.
**Root cause:** The prior v2.0.243 acceptance entry incorrectly combined an ambiguous “I think it's working” report with an unreadable post-action trace and promoted an attempted Codex Send into accepted latch behavior. `verification=unreadable` plus action issuance is indeterminate, not success. The newest correlated traces distinguish the routes: Codex `focusedDuringTranscription` reached insertion/Send but failed the visible outcome; Telegram `focusedDuringTranscription` and `recordingStart` both failed at saved-window resolution; Primary `focusedAtStop` used the separate current-input compatibility path and worked.
**Fix:** No runtime mechanism changed. Reclassified signed v2.0.243 (`5475ef2`) as the reproducible **Primary-working checkpoint only** and retracted acceptance of either Next/latch route. Future Telegram work must branch from this checkpoint and remain app-specific so it cannot alter the accepted Primary compatibility path or imply that Codex latch is solved.
**Commit:** none (evidence correction; v2.0.243 implementation remains `5475ef2`)
**Guard:** Never promote `verification=unreadable`, `AXError.success`, resolved Send controls, or one issued action to route acceptance without an explicit, route-specific user result. Correlate the exact physical route and destination value. Preserve v2.0.243 as the rollback checkpoint: Primary normal stop works; Codex latch remains unresolved; Telegram currently fails exact saved-window resolution in both tested latch routes.
---

---
**Date:** 2026-07-20T20:42:32Z
**Superseded:** Ethan's route-specific correction at 2026-07-20T20:54:19Z established that only the normal Primary route worked. The Codex latch result did not submit, so this entry preserves reconstruction evidence but is not a latch acceptance record.
**Trigger:** An initially ambiguous physical result appeared to suggest that the restored Codex Next-button route was working, while Ethan noted lag-related unreliability.
**Symptom:** Later cross-app work obscured the last accepted Codex baseline, and the current ChatGPT-hosted Codex build rejected the otherwise-working audited Send path after the host updated from build 5551 to 5591.
**Root cause:** Timestamped install and user-verdict reconstruction identified commit `bfef0e4` (v2.0.238), not v2.0.236, as the accepted isolated Codex implementation. Its delivery mechanism remained valid; the current `/Applications/ChatGPT.app` host tuple had changed to version 26.715.52143 build 5591, while subsequent Telegram/Terminal/Claude changes made later cumulative candidates unsuitable as a Codex rollback.
**Fix:** Commit `5475ef2` reconstructs a clean v2.0.243 branch directly from the v2.0.238 source, adds only the audited ChatGPT build-5591 tuple and its acceptance/rejection tests, and increments the build. The signed app was installed with exact delivery enabled. Its traces prove exact capture/insertion attempts and no focus theft, but unreadable post-action state did not prove submission; the later route-specific correction rejects latch acceptance.
**Commit:** 5475ef20428ee20d78e98917a31ec30bfddc671e
**Guard:** The fresh Mini test bundle named and passed all 23 tests; the signed installed v2.0.243 artifact has CDHash `5be83c4f545772472a836306d64eded1253f1c63` and executable SHA-256 `f8f0fa0b6b29c2c533e5069e70124d6d0f732ab70b39abba57ca2da003bc231b`. Treat it as the Primary-working checkpoint and reproducible experiment floor, not accepted Codex latch support. Correlate a failed physical attempt with its exact trace before changing capture, cleanup, insertion, or the one-shot Send path, and never add a blind retry.
---

---
**Date:** 2026-07-19T22:04:03Z
**Trigger:** Ethan asked for a massive project file covering everything tried and failed in the complete session so future agents do not repeat the same approaches.
**Symptom:** Agents repeatedly retried delivery mechanisms that compiled, passed mocked tests, or returned AX/CGEvent success but failed on real Codex, ChatGPT, Telegram, or terminal surfaces; version-number rollback guesses also conflated materially different binaries.
**Root cause:** Negative evidence was fragmented across a 13–19 July task containing 207 user messages, 1,398 assistant messages, and 115 compaction checkpoints. Build 203 was reused, v2.0.207/v2.0.208 were later rejected, v2.0.233 AXPress and v2.0.234 authenticated Return produced false-success signals, and the accepted v2.0.236 observation proved only uninterrupted Primary compatibility while its complete dirty binary was not reproducible from one commit.
**Fix:** Commit 887e258 adds the 850-line FAILED_APPROACHES.md evidence ledger with a v2.0.203–v2.0.236 chronology, failed mechanisms, app-specific boundaries, HUD/release/trace regressions, DO-NOT-RETRY gates, and bounded reconsideration criteria. It corrects contradictory delivery/matrix claims and updates AGENTS.md, README.md, and the learnings skill so its check script searches rejected evidence before dated learnings.
**Commit:** 887e258
**Guard:** bash -n plus representative check.sh searches pass; quick_validate.py reports the learnings skill valid; git diff --check passes; future delivery work must read FAILED_APPROACHES.md and state what new evidence changes a recorded failure condition before retrying it.
---


---
**Date:** 2026-07-19T03:19:51Z
**Trigger:** Ethan asked why Codex Computer Use appears able to operate applications with its own mouse in the background while VoiceInk++ struggles with exact non-frontmost Codex paste and Send, and requested a Fable Five review.
**Symptom:** A visible Computer Use cursor suggested that macOS might provide an independent background mouse and keyboard-focus channel that VoiceInk++ had simply failed to use.
**Root cause:** The installed OpenAI helper does not expose a second macOS focus channel. `SyntheticAppFocusEnforcer` and `SystemFocusStealPreventer` are OpenAI `AccessibilitySupport` implementation types inside the compiled helper, not documented Apple APIs or reusable system classes. Their public Apple building blocks include `AXUIElementSetAttributeValue`, the writable `AXFocused`/`AXMain` attributes, `AXUIElementPerformAction`, and `CGEventPostToPid`; the helper also exposes private CPS focus-state notifications that do not appear in Apple's public SDK. `SkyComputerUseService` and bundled `@oai/sky` 0.4.20 combine those mechanisms with a software `VirtualCursor`, refetchable Accessibility trees, and app/window/element-targeted actions. The package is absent from the public npm registry, documents publication only to OpenAI-internal Artifactory/Azure, requires the trusted Codex `nodeRepl` runtime, and connects to a private Unix socket whose service authenticates peer/responsible-process code-signing identity; VoiceInk++ has no TeamIdentifier and does not satisfy that supported client boundary. The public Responses API `computer` tool returns UI actions for the caller's own harness to execute; it does not expose Codex's local macOS driver. The helper can make a target believe it is active and suppress or repair system focus changes, but that is synthetic internal focus orchestration, not an independent physical mouse. Computer Use normally re-snapshots and acts immediately; VoiceInk++ has the stricter delayed contract of preserving one exact composer across later tab/window/focus changes, inserting once, submitting once, and proving that the saved input cleared without bringing the app forward.
**Fix:** No runtime change was made. Do not import, extract, redistribute, or runtime-depend on OpenAI's unsupported bundled helper; borrow only the proven pattern. Public MIT alternatives now exist: `trycua/cua` provides the actively maintained Rust Cua Driver, while `tropeai/trope-cua` is a third-party rebrand/snapshot of Cua's former Swift driver and exposes `CuaDriverCore` as a Swift package. Neither is OpenAI source. Both need a narrow provenance, private-SPI, OS-version, latency, and exact-composer safety audit before any code is ported; current Cua Rust explicitly lacks the Swift synthetic AX-focus layers and retains only the reactive focus-steal layer, while Trope's fuller Swift path uses undocumented SkyLight/SLPS mechanisms. AXSwift and AXorcist are useful public AX wrappers but do not supply this complete focus orchestration. Keep VoiceInk++ on the narrow, bounded per-app delivery design: exact task/window/editor revalidation, one internal activation-state session, bounded Unicode insertion, a proven semantic Send action, fail-closed Send-versus-Stop checks, and surface-specific verification. Candidate commit `0e8d164` already implements that subset for the audited Codex package; the running ChatGPT-hosted Codex package still needs its exact tuple and live behavior proved before support can be claimed. Fable Five independently passed the static architecture but agreed that source and bundle inspection cannot replace the physical trace.
**Commit:** none (read-only installed-bundle/public-source investigation; current candidate remains `0e8d164`)
**Guard:** Never infer background safety or exact delivery from Computer Use's virtual cursor, AX/event acceptance, or a mocked action. The public `openai/codex` tree does not contain the native focus-enforcer implementation; the bundled `@oai/sky` package is not a public SDK; and the public OpenAI Computer Use API still requires a caller-owned execution harness. Do not bypass Computer Use's `com.openai.codex` policy with ad-hoc live AX probes. If evaluating Cua/Trope source, isolate the smallest mechanism, enumerate every private SPI, and prove it against VoiceInk++'s delayed exact-input contract rather than adopting a general driver wholesale. Require Ethan's disposable-task trace to prove exact insertion, one semantic Send, composer clear/reset, and unchanged system foreground before accepting Codex support.
---

---
**Date:** 2026-07-18T23:50:09Z
**Trigger:** Ethan rejected v2.0.224 after repeated Codex warning-icon and no-paste failures, corrected an unsupported guess that the remembered AX baseline was v2.0.216, and asked for the version to be reconstructed from his session conversation.
**Symptom:** The signed v2.0.224 app could read the real ChatGPT-hosted Codex `AXTextArea`, but the locked icon remained a warning and exact delivery failed or copied the transcript to the clipboard.
**Root cause:** The v2.0.224 description/placeholder relaxation still left the real composer with an incomplete bounded context fingerprint. Separately, choosing a rollback by spoken version proximity was invalid: build 203 had been reused for several binaries, and later partial successes belonged to materially different foreground, background, and compatibility engines. The decisive evidence was the timestamped user message immediately after each verified install, not the nearest-sounding version.
**Fix:** Session reconstruction separated two proven artifacts. Build 203/CDHash `715d9686a428e9c7d9a9064236f21e942901bc2b` at commit `1eabb1b` was the repeatedly celebrated three-route foreground restore/paste/Return build. Build 206/CDHash `a88d4bbe7ab463ba5a1f62509757b349d98d7f97` at source anchor `96e494e` was the first matching non-frontmost background AX build: Ethan confirmed background Codex paste and Return despite a false warning, identified Option-Space as paste-only, and later explicitly preserved v2.0.206 because it pasted into the right saved location. The byte-preserved v2.0.206 bundle was therefore restored; v2.0.216, v2.0.224, and current source were preserved.
**Commit:** none (evidence-backed operational rollback to preserved build 206; rejected v2.0.224 source is `3639f60`, and current source was not rewound)
**Guard:** Historical rollback selection must correlate the user's acceptance/failure timestamp with the immediately preceding install event and the artifact's build, CDHash, checksum, and delivery architecture. The installed app reports v2.0.206 with the expected CDHash and deep/strict-valid local signature; `/Applications/VoiceInk.app` remained byte-identical. Treat v2.0.206 as an exact-location Codex debugging floor, not universal compatibility proof.
---

---
**Date:** 2026-07-18T21:02:15Z
**Trigger:** Ethan corrected that the warning icon must remain until real app detection succeeds and requested more left/right recording-bar padding
**Symptom:** v2.0.222 showed only the current-app icon in compatibility mode, and shared ChatGPT/Codex host identity could leave exact Codex capture at a warning
**Root cause:** Locked-slot visibility was incorrectly gated by the exact-delivery flag, while selected-task identity reused the installed host surface instead of the embedded composer's product scope
**Fix:** Commit 3c44ebc keeps two slots for every active session, renders nil as the honest warning with no stale outline, separates host and task-scope surfaces for Codex inside ChatGPT.app, and adds 16-point mini-bar side padding
**Commit:** 3c44ebc
**Guard:** Mac Mini direct xctest ran all 56 named tests including compatibilityRecorderNeverAdvertisesStaleExactOwnership and Codex scope regressions; canonical Xcode test compiled then stalled in TestManager; disposable live Codex trace remains the release acceptance gate
---

---
**Date:** 2026-07-18T18:17:02Z
**Trigger:** Ethan asked to pull the completed Mac Mini VoiceInk++ work back to the MacBook and boot that build locally.
**Symptom:** A successful recursive `scp` of the signed v2.0.220 app created the bundle directories and nested payloads but silently omitted top-level `Contents/Info.plist` and `PkgInfo`, leaving an unrecognizable bundle.
**Root cause:** Raw recursive SCP did not preserve the complete macOS app-bundle layout on this transfer path; command success therefore did not prove a usable or signed candidate.
**Fix:** Re-transferred the exact Mini artifact through a `tar` archive stream, rejected the incomplete copy before installation, and required local version/build, deep/strict signature, CDHash, and Automation-entitlement verification before the five-second warned replacement. Signed v2.0.220 was installed with the exact-delivery preference still off; `/Applications/VoiceInk.app` remained unchanged.
**Commit:** 13fb3a9 (implementation; learning follow-up 769fadb)
**Guard:** Never install a transferred `.app` based on copy exit status alone. Require `Info.plist`, expected version/build, `codesign --verify --deep --strict`, the expected signing identity/CDHash, and `com.apple.security.automation.apple-events=true` both before and after installation.
---


---
**Date:** 2026-07-18T11:01:33Z
**Trigger:** Ethan directed the Mac Mini to stop monitoring, take ownership, and emulate the Codex failure locally.
**Symptom:** The exact-input candidate never landed on authoritative main, Release unit tests could not see makeTestingTarget, and Codex submit discovery missed a Chromium subtree.
**Root cause:** The prior work remained a root-snapshot candidate; the Release test action excluded a DEBUG-only seam; and Chromium exposed useful controls only through AXChildrenInNavigationOrder.
**Fix:** Rebuilt the candidate as a normal branch from d3819c12, added navigation-order fallback plus an exact audited Codex idle-Send contract behind a default-off legacy flag, and kept the internal test seam available to Release test builds.
**Commit:** 13fb3a9
**Guard:** Require the canonical Release build attempt plus all 55 named tests through the bounded Debug xctest fallback, keep exact delivery off by default, and do not install or ship without a disposable live Codex trace.
---

---
**Date:** 2026-07-18T00:20:37Z
**Trigger:** Ethan asked whether VoiceInk++ should replace his tuned Deepgram Nova-3 setup with OpenAI's new realtime speech/translation models, and whether those models are faster or better than AssemblyAI or Deepgram.
**Symptom:** The vendor names hide incompatible jobs and transports: `gpt-realtime-translate` is live speech-to-speech interpretation rather than ordinary dictation, while `gpt-realtime-whisper` requires a realtime PCM session and cannot be selected in VoiceInk++'s completed-file OpenAI-compatible request by changing only a model string. The repository also still lists AssemblyAI `universal-3-pro`, although AssemblyAI's current recommended model is `universal-3-5-pro`.
**Root cause:** VoiceInk++'s custom-provider route uploads one completed multipart recording and carries Vocabulary through the standard `prompt` field; OpenAI's GA realtime Whisper endpoint uses a dedicated streaming protocol and does not support prompt steering. Deepgram Nova-3 and AssemblyAI Universal-3.5 Pro expose native keyterm prompting, which is material to Ethan's proper-noun-heavy dictation. Separately, the built-in Deepgram batch wrapper currently accepts but does not forward `customVocabulary`; Ethan's custom local proxy is the path that extracts VoiceInk++'s marked block into repeated Nova-3 `keyterm` parameters.
**Fix:** No provider or runtime configuration was changed. Keep the tuned Deepgram proxy as the default until a same-audio evaluation proves a replacement; use `gpt-4o-transcribe` as the drop-in OpenAI quality comparator because it supports completed-file transcription plus prompt context. Treat `gpt-realtime-whisper`, `gpt-realtime-translate`, and AssemblyAI Universal-3.5 Pro as separate integration/evaluation candidates rather than silent model-name substitutions.
**Commit:** none (read-only provider/model investigation in the intentionally dirty `main` checkout)
**Guard:** Compare identical representative WAVs and identical Vocabulary across providers. Record stop-to-final p50/p95 latency, proper-noun/keyterm hit rate, omissions or hallucinations, punctuation/edit burden, and cost; do not claim a universal winner from vendor benchmarks. Before testing AssemblyAI, update and verify the stale model registry deliberately. Before testing OpenAI realtime, implement its dedicated stream and account for the lack of prompt steering. Never infer built-in Deepgram batch vocabulary support from the unused method parameter.
---

---
**Date:** 2026-07-17T23:04:58Z
**Trigger:** Ethan asked for an immediate base-VoiceInk fallback because the exact saved-input engine had regressed Codex paste/Return and recorder responsiveness.
**Symptom:** The first fallback draft selected current-cursor delivery but still ran exact Accessibility capture at recording start and primary stop, so it could retain the same HUD/start-stop latency and destination-owned Mode work it was meant to escape.
**Root cause:** The engine switch was initially applied only at Next handling, recorder target UI, and final paste. `VoiceInkEngine.toggleRecord` still synchronously captured and resolved saved inputs before the microphone session and at normal stop, while pipeline post-processing still read the saved target Mode.
**Fix:** v2.0.219 made `VIPPExactInputDeliveryEnabled=false` a complete compatibility boundary: no saved-input capture at start/stop, Next Track passed through, current Mode owned post-processing/output, final paste plus optional Return followed the current keyboard input, and locked-target UI stayed hidden. The exact three-route engine remained compiled behind the Settings toggle for isolated repair. Ethan later live-confirmed that fallback in Codex; v2.0.223 supersedes only the hidden-slot UI contract by showing an honest warning while compatibility mode owns no exact target.
**Commit:** pending (installed v2.0.219 from the intentionally dirty `main` checkout at HEAD `d3819c1`; do not infer that HEAD alone reproduces this binary)
**Guard:** The Mac Mini direct Swift Testing run named all 54 tests and passed, including `exactInputDeliveryFlagDefaultsToLegacyAndRemainsSwitchable` and `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt`; the canonical test action compiled but its UI runner stalled and is preserved in `/private/tmp/voiceink-v219-test4.xcresult`. Installed build 219 verified deep/strict, stable signing authority, Automation=true, running PID, flag=0, and an unchanged `/Applications/VoiceInk.app`. The historical hidden-slot choice is not the current contract; v2.0.223's active two-slot regression test is authoritative.
---


---
**Date:** 2026-07-16T17:51:56Z
**Trigger:** v2.0.211 release signing gate
**Symptom:** The first signed v2.0.211 artifact passed certificate and deep/strict verification but its outer signature contained no Automation entitlement.
**Root cause:** The Mac Mini resign-local.sh still replaced the outer app signature without passing VoiceInk.local.entitlements even though the repository documentation already required it.
**Fix:** Patched the real Mini helper to accept the checked-in entitlements as argument 2, fail closed when they are missing, sign the outer app with them, and verify Automation afterward; BUILDING.md and UPDATING.md now give the exact invocation.
**Commit:** ff33fb2
**Guard:** The helper's real v2.0.211 invocation now passes deep/strict verification and dumps com.apple.security.automation.apple-events=true; the installed app was checked again after transfer.
---


---
**Date:** 2026-07-15T22:28:08Z
**Trigger:** Ethan rejected v2.0.208 and asked to revert everything after slow recorder start/stop, failed background ChatGPT Enter, and ChatGPT focus instability.
**Symptom:** v2.0.208 inherited v2.0.207 recorder latency and could paste into the saved ChatGPT composer but failed to submit it in the background; repeated live activation-state probing then destabilized ChatGPT focus and the app restarted.
**Root cause:** The v2.0.207 delivery rewrite added expensive exact-input/context work to recording decisions and removed the v2.0.206 process-targeted Return fallback. When a ChatGPT task is running, its exact composer exposes an explicit Stop control rather than a safe Send control, so the hardened route correctly had no semantic background submit action. Unit tests and AX return codes did not prove a real ChatGPT send.
**Fix:** Commit b2aeaa2 reverted native source, tests, runtime docs, and public copy exactly to the v2.0.206 baseline; the preserved signed build 206 with CDHash a88d4bbe7ab463ba5a1f62509757b349d98d7f97 was reinstalled and launched. Keep later safety knowledge as investigation guidance, but do not claim universal background Enter.
**Commit:** b2aeaa2
**Guard:** Before another delivery release, measure recorder start/stop latency and live-test the exact /Applications/ChatGPT.app surface in a disposable target. Never bypass blocked Computer Use by repeatedly posting private activation-state events to Ethan live ChatGPT process; one app-owned bounded delivery session is the maximum, and an actual cleared composer trace is required.
---


---
**Date:** 2026-07-15T15:52:35Z
**Superseded:** The complete 13–19 July audit and explicit `b2aeaa2` rollback later established that v2.0.207/v2.0.208 were rejected, not accepted releases. Preserve the safety constraints below only when independently re-proven; do not resurrect the rewrite or treat its tests/install as runtime success. See `FAILED_APPROACHES.md`.
**Trigger:** Ethan made reliable exact-input background paste and Enter the primary objective and required compatibility tracking for his main apps.
**Symptom:** Exact saved-input paste could work while Return was inconsistent or unsafe across Codex, ChatGPT quick window, Terminal/iTerm, Telegram, Chrome, Notion, and same-app different-input cases.
**Root cause:** Saved AX wrappers can be replaced or reused across windows, tabs, chats, and editors; global Mode can drift after focus changes; process-targeted Command-V or Return is not reliable submission proof; and a generic unlabelled button or whole rich-editor AXValue mutation can target the wrong control or damage content.
**Fix:** v2.0.207 freezes the exact destination plus complete Mode before post-processing, serializes delivery, re-resolves and verifies exact inputs without activating background targets, uses surface-specific one-shot submit verification, binds Terminal/iTerm text plus Return to one native window/session identity, fails Telegram on unreadable chat context, and never replaces a generic rich-editor AXValue.
**Commit:** 86b50c2
**Guard:** All 27 unit tests passed through direct xctest and the recovered canonical Xcode runner; the signed build 207 is installed. BACKGROUND_DELIVERY_TEST_MATRIX.md marks every unavailable live surface not tested until a disposable trace proves exact insertion, verified submission where supported, and no focus theft.
---


---
**Date:** 2026-07-15T15:52:35Z
**Trigger:** Ethan asked whether his custom voice model was passing vocabulary correctly to its API provider.
**Symptom:** VoiceInk++ Vocabulary terms were not reaching Ethan's custom Deepgram Nova-3 model even though built-in cloud providers received them.
**Root cause:** CloudTranscriptionService returned early for custom models before loading dictionary terms, and an OpenAI-compatible custom endpoint has no standard vocabulary field beyond the prompt carrier.
**Fix:** Custom models now receive the dictionary terms. OpenAICompatibleTranscriptionService appends a bounded, deduplicated, injection-safe VOICEINK_CUSTOM_VOCABULARY prompt block; the local adapter extracts only that final block into repeated Deepgram keyterm parameters, and provider error bodies are redacted.
**Commit:** 86b50c2
**Guard:** Unit tests prove vocabulary carriage, marker neutralization, cap/dedup behavior, and response-body redaction; a sanitized proxy probe proved marker parsing without logging terms. Live provider recognition quality remains not tested.
---


---
**Date:** 2026-07-15T15:52:35Z
**Trigger:** The v2.0.207 release audit exposed an entitlement-stripping re-sign and a stalled test launcher.
**Symptom:** The Mac Mini post-build signing helper could produce a deep/strict-valid app that had lost Automation, and the normal Xcode test launcher stalled before executing tests.
**Root cause:** Replacing the outer signature without explicitly reapplying VoiceInk/VoiceInk.local.entitlements strips com.apple.security.automation.apple-events; separately, TestManager can wedge even though the built Swift Testing bundle itself is runnable.
**Fix:** The signed v2.0.207 artifact was re-signed with VoiceInk/VoiceInk.local.entitlements and verified before installation. AGENTS.md, BUILDING.md, UPDATING.md, and the learnings skill now require outer-entitlement inspection and document direct xcrun xctest as a bounded fallback while retaining the normal Xcode runner as canonical.
**Commit:** 86b50c2
**Guard:** Require codesign deep/strict success plus outer Automation=true; require named per-test output, never the zero-test preamble; retry the canonical runner after TestManager recovery and never enable Developer Mode without Ethan direction.
---


---
**Date:** 2026-07-15T15:52:35Z
**Trigger:** Ethan requested a full upstream sweep and feature-by-feature approval instead of changes that could break VoiceInk++.
**Symptom:** A whole upstream update would collide with the exact destination and delivery implementation, while some upstream prompt changes would remove the new vocabulary carrier.
**Root cause:** At the 2026-07-15 audit the fork and upstream had diverged substantially from merge base eda0786; a trial merge produced 17 conflicts across recorder, destination, pipeline, delivery, cloud, project, and test files.
**Fix:** UPDATING.md now forbids wholesale merges, keeps the legacy Mini merge LaunchAgent disabled, and lists the approved manual-port candidates and explicit rejections. No upstream code was merged.
**Commit:** 86b50c2
**Guard:** Audit every candidate in a disposable clone or worktree, obtain Ethan approval for one feature, manually preserve destination/delivery/vocabulary guards, and run the full release matrix before publication.
---


---
**Date:** 2026-07-15T04:45:00Z
**Trigger:** Ethan asked to preserve the currently installed v2.0.206 Accessibility behavior as a rollback point because it is pasting into the right saved location.
**Symptom:** Later auto-send work risks obscuring which installed build already has the essential exact-destination paste behavior. Ethan confirmed that the running v2.0.206 reaches the intended saved input, while separately reporting that background Return remains incomplete on surfaces such as Terminal.
**Root cause:** Exact-input targeting/paste and app-specific auto-send are separate capabilities. Treating an Enter failure as proof that destination capture/paste is also broken would throw away a known-good Accessibility baseline during a rollback.
**Fix:** Preserve source commit `96e494e` plus installed `VoiceInkPlusPlus.app` build 206 as the rollback floor for the confirmed exact-location paste behavior. Its recorded installed identity is bundle `com.ethansk.VoiceInkPlusPlus`, marketing version `2.0`, build `206`, designated local-signing identity `VoiceInk Local Signing`, and CDHash `a88d4bbe7ab463ba5a1f62509757b349d98d7f97`. This baseline does not claim that background Enter or every app in the compatibility matrix works.
**Commit:** 96e494e
**Guard:** Keep destination capture/insertion tests and auto-send tests separate. If v2.0.207 delivery regresses before it is accepted, restore the preserved signed build-206 bundle rather than reconstructing its behavior, and verify version, CDHash, PID, exact-input paste, and that `/Applications/VoiceInk.app` remains untouched.
---

---
**Date:** 2026-07-14T20:31:21Z
**Trigger:** Ethan requested the version number split over two lines with larger text to use the recorder bar's top and bottom whitespace.
**Symptom:** The recorder's one-line v2.0.205 label was cramped at 8 pt and left unused vertical space, making the exact running release hard to read.
**Root cause:** RecorderVersionLabel concatenated CFBundleShortVersionString and CFBundleVersion into one compact Text view instead of treating the 40 pt bar as a two-row information slot.
**Fix:** RecorderVersionPresentation now renders v<marketing-version> above .<build-number> in a centered 10 pt semibold monospaced stack shared by every recorder panel; release docs describe the split and native build 206 was signed, installed, and relaunched.
**Commit:** 94e98b9
**Guard:** recorderVersionSplitsMarketingAndBuildAcrossTwoRows asserts 2.0 + 206 becomes v2.0 / .206 with one accessibility label; all six tests pass on the Mac Mini and installed v2.0.206 passed deep/strict signature plus live PID verification.
---


---
**Date:** 2026-07-14T20:20:54Z
**Trigger:** Ethan asked for the floating recorder app icon corresponding to the action just taken to fade in and pulsate with a neon glow: left for a normal primary-button stop and right for the secondary/Next latch behavior.
**Symptom:** The current-focus and locked-destination icons showed persistent routing state but gave no momentary confirmation of which physical button route had just fired, making a normal stop and a Next-button destination action harder to distinguish at a glance across the mirrored recorder panels.
**Root cause:** Recorder UI state exposed only the current application and saved paste target. There was no per-session action event, and deriving one later from global focus or transcription state would be ambiguous, could drift after an app switch, and would not reliably synchronize independent SwiftUI hierarchies on every display.
**Fix:** Commit `eca6bda` added a uniquely identified `RecorderIconActionPulse` owned and published by each `RecordingSession`. `focusedAtStop` emits a left/current-focus pulse after the primary stop owns its target; `recordingStart` emits a right/locked pulse for Next while recording; an accepted `focusedDuringTranscription` retarget emits that same right pulse atomically inside the successful latch. Mini and notch views on every monitor consume the shared token through a cyan fade-in/two-beat halo modifier, with a non-scaling Reduce Motion variant. Failed second-chance capture, rejected late retargets, and ordinary media pass-through do not emit a success pulse. The numbered installed release is `v2.0.205`.
**Commit:** eca6bda
**Guard:** `recorderIconPulseMapsPrimaryAndNextRoutesToSeparateIcons` asserts the route-to-icon mapping and unique event tokens; `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt` now also asserts that only an accepted second chance emits the locked pulse and a rejected late retarget cannot replace it. All five tests passed on the Mac Mini, the shared learnings skill validated, and the signed build-205 bundle was installed after the five-second warning with the official VoiceInk app untouched.
---

---
**Date:** 2026-07-14T20:04:50Z
**Trigger:** Ethan asked to show the exact app version beside Stop and reiterated that every completed VoiceInk++ change must replace the installed app after a five-second warning.
**Symptom:** Native source could change while the still-running installed app remained older, and the recorder bar exposed no build identifier. With marketing version 2.0 unchanged across builds, Ethan could not tell at a glance whether an agent had actually installed and restarted the release it claimed was current.
**Root cause:** The restart/install expectation existed in conversation history and scattered delivery notes, but it was not a numbered release invariant. Agents could treat an edit, commit, or successful build as completion without incrementing `CURRENT_PROJECT_VERSION`, replacing the signed VoiceInk++ app, or proving which binary was running.
**Fix:** Commit `bc10f8a` added `RecorderVersionLabel` immediately left of Stop in both mini and notch recorder bars and made the build number part of the visible label (`v<marketing-version>.<build-number>`). It also made per-release build increments, Mac Mini builds, the real five-second warning, signed installation at `/Applications/VoiceInkPlusPlus.app`, live identity verification, and preservation of `/Applications/VoiceInk.app` mandatory in `AGENTS.md` and the shared learnings skill. The first release under this contract is `v2.0.204`.
**Commit:** bc10f8a
**Guard:** Never reuse a build number for a different installed binary. A native source change is not shipped until the uniquely numbered signed build is installed and running after the warning; verify its bundle versions, process, CDHash/signing authority, and that the official VoiceInk app remains untouched. Validate the learnings skill whenever this release procedure changes.
---

---
**Date:** 2026-07-14T20:04:49Z
**Trigger:** Ethan made exact background-input delivery the primary objective: preserve the original input even after changing apps, windows, or focused elements, and paste plus auto-send without bringing Codex front and center.
**Symptom:** Application-level focus locks and saved `AXUIElement` wrappers were insufficient for multiple inputs/windows/tabs, while ordinary process-targeted Command-V/Return could be accepted by macOS yet ignored by Electron. Foreground fallback interrupted Ethan's current workspace and still could not prove that the intended composer alone received or submitted the text.
**Root cause:** Accessibility element wrappers can become stale or be indistinguishable from a lookalike composer after a document/tab change. Electron also requires its internal inactive-to-active notification sequence before a background editor handles targeted text/key events. Event-post success alone proves neither exact destination identity nor insertion/submission.
**Fix:** Commit `b8d9a99` saves exact window/input fingerprints with identifiers, structure, geometry, and bounded content anchors; conservatively re-resolves stale wrappers; snapshots the destination-owned Mode/auto-send decision; and adds a verified background route that prepares Electron's internal focus without changing the macOS frontmost app, types Unicode directly, verifies insertion, performs narrowly scoped auto-send, verifies submission, and restores the target app's prior internal focus. Ambiguous or failed checkpoints fall back safely or surface the transcript through the clipboard instead of guessing.
**Commit:** b8d9a99
**Guard:** A disposable two-window Codex probe proved that only the saved composer changed and submitted, the comparison composer remained unchanged, and Codex stayed backgrounded. Preserve `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt` plus the input-context fingerprint guards; a real release trace must contain `paste: background exact focus verified`, `paste: background text verified success=true`, and `paste: background auto-send finished success=true`. The later 50 ms internal-focus restoration settlement is defensive but still requires a dedicated live re-proof before claiming that post-delivery internal restoration is independently verified.
---

---
**Date:** 2026-07-14T19:14:59Z
**Trigger:** Ethan asked for a Logitech G HUB sanity check before trusting and preserving the canonical primary/Next terminology.
**Symptom:** The repository's button aliases matched Ethan's intent, but the live physical G HUB mapping had not been verified. Raw assignment inspection appeared to make the separate forward control look like ordinary Mouse Button 5, risking a new implementation that listened for the wrong event.
**Root cause:** Ethan's G502 X LIGHTSPEED exposes several distinct side and top controls. G HUB's raw profile/card data is not enough on its own to identify the resolved physical label, and the spoken word 'forward' can be confused with macOS Mouse Button 5 even though Ethan means the separate control assigned to Next Track.
**Fix:** Commit 0de10b2 records the live Desktop: Default mapping in TERMINOLOGY.md, AGENTS.md, RECORDING_DESTINATIONS.md, and the shared learnings skill: the upper side thumb control runs the speech-to-text Shift-Control-Option macro and is Primary; a different control explicitly labeled Next Track is Next; G HUB's Mouse Button 4 and Mouse Button 5 controls are separate.
**Commit:** 0de10b2
**Guard:** A read-only live check confirmed G HUB Desktop: Default was active with onboard mode off; VoiceInk++ stored modifier-only Shift-Control-Option in toggle mode; G HUB View 2 showed speech to text plus separate Mouse Button 4/5 controls, while View 1 showed Next Track. Future checks must compare the active resolved assignment diagram with VoiceInk++'s stored shortcut, then run skill validation.
---


---
**Date:** 2026-07-14T18:51:36Z
**Trigger:** Ethan asked for a cross-session terminology audit and clarified that pressing the same primary/thumb/toggle button to stop must never paste into the old recording-start input.
**Symptom:** “Toggle,” “same button,” “normal button,” “secondary behavior,” “latch,” and “start of transcription” had been used for different controls or timing routes. The repo standardized Next-button aliases but never defined the primary button, while Git history still contained both the primary shortcut's `.toggle` mode and the rejected Next-destination toggle experiment.
**Root cause:** The behavior evolved from a long-press experiment into two physical buttons, then briefly into a Next toggle, then back to one-click timing routes. Without a timing-based glossary, later agents could merge primary normal stop, recording-time Next, and post-stop second chance or treat the recording-start input as a normal-stop fallback.
**Fix:** Commit `055b39e` added `TERMINOLOGY.md` with the canonical alias and timing tables plus the historical audit, linked it from README.md, AGENTS.md, RECORDING_DESTINATIONS.md, and UPDATING.md, and taught the shared Codex/Claude learnings skill the same mapping. The hard rule is now explicit: primary again selects only `focusedAtStop`; only Next while recording selects `recordingStart`; Next after a primary normal stop selects `focusedDuringTranscription`.
**Commit:** 055b39e
**Guard:** Future destination work must read TERMINOLOGY.md and restate physical control + timing + destination before changing code. Static inspection confirms `VoiceInkEngine` assigns `.focusedAtStop` and `.recordingStart` in separate switch branches, while delivery permits application fallback only for `.recordingStart`; skill validation, shell syntax checks, link checks, and `git diff --check` passed.
---

---
**Date:** 2026-07-14T00:53:13Z
**Trigger:** Ethan asked to add Codex and Claude Code support, consolidate Next-button aliases, and make project learnings self-improving.
**Symptom:** Codex and Claude Code needed explicit Next-button support without risking the accepted three-route destination behavior.
**Root cause:** Codex CLI and Claude Code do not own separate macOS editable inputs; the terminal or editor host owns the Accessibility element and therefore must also own the per-session Mode and auto-send decision. Codex desktop remains the distinct verified composer case.
**Fix:** Documented the host-input compatibility model in README.md, RECORDING_DESTINATIONS.md, and GitHub Pages; standardized the public Next button term; added one canonical self-improving repository skill shared by Codex and Claude Code. Native delivery code was intentionally unchanged.
**Commit:** 00066dd
**Guard:** The existing secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt contract remains untouched; the skill preserves all three routes and aliases; static site, HTML, CSS, JS, skill, and script validation pass.
---


---
**Date:** 2026-07-13T22:31:45Z
**Trigger:** Ethan clarified—again—that normal stop followed by Next Track during transcription is a separate second-chance workflow, not the recording-start Next Track stop route
**Symptom:** A pending session could correctly replace its input with `destination=focusedDuringTranscription`, yet paste-time Return could still disappear after Ethan moved to another app. This made the destination icon look latched while auto-send behaved as though it belonged to whichever app was current when the network response finished.
**Root cause:** Commit `cba45ba` correctly made `RecordingSession.pasteTarget` mutable until delivery, but the target stored only the Accessibility input. `TranscriptionPipeline` continued resolving `OutputRuntimeConfiguration.autoSendKey` from the global live Mode later. Therefore the input belonged to the retargeted app while Return could belong to a subsequent app—two halves of one user decision were sourced from different moments.
**Fix:** `RecordingPasteTarget` now owns the destination app's resolved `autoSendKey` alongside its focused input. All three selection routes capture that pair: normal stop, recording-start Next Track stop, and the distinct post-stop Next Track retarget. Immediately before delivery, the pipeline atomically resolves the latest per-session target and replaces the live global auto-send value with the target-owned value; one-shot raw/skip still forcibly disables auto-send. Moving elsewhere after the second-chance press can no longer remove the selected input's Return behavior.
**Commit:** `1eabb1b` (`Fix second-chance transcription retarget auto-send`)
**Live validation:** On the installed PID `8961`, two separate post-stop retargets at 2026-07-13 23:43:29 and 23:43:43 logged `destination=focusedDuringTranscription`, later resolved `targetAutoSend=enter`, changed the OpenAI composer after System Events Return, and ended with `foreground auto-send finished success=true`. Ethan then repeated “This is a test” three times and confirmed the workflow works.
**Guard:** The canonical second-chance scenario is: stop normally → transcription begins → focus a new editable input → press Next Track once → optionally move to another app → finished text pastes and uses the newly selected input's configured auto-send. This is not a toggle and not the recording-start route. `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt` asserts that `.enter` travels with the retargeted target. Future agents must read this entry, root `AGENTS.md`, and `RECORDING_DESTINATIONS.md` before changing Next Track behavior.
---

---
**Date:** 2026-07-13T21:56:37Z
**Trigger:** Ethan reported that auto-Enter worked in Terminal but not in ChatGPT/Codex, then clarified that he may be actively using the Mac while focus diagnostics run
**Symptom:** The retargeted Codex composer received the transcript and the mode correctly selected `autoSendKey: enter`, but the text remained unsent. The live route restored Codex, failed to restore VS Code with `NSRunningApplication.activate`, then logged `AXConfirm result=0` as success even though the composer did nothing. Earlier, an instantaneous foreground CGEvent pair had also been ignored by the same Electron editor while Terminal accepted it.
**Root cause:** macOS accepting an Accessibility action or synthetic event is not proof that an Electron editor handled it. `AXConfirm` is not a generic text-area Return, and back-to-back private-state key-down/up events were not sufficiently physical for this composer. Workspace restoration also relied on a single activation call whose `false` result was only logged. Separately, focus can legitimately change during inspection because Ethan is using the computer; treat that as the first hypothesis rather than declaring contradictory app behavior.
**Fix:** Removed the background `AXConfirm` route. Delivery keeps the locked destination verified and frontmost through paste and auto-send, then restores the prior app through a shared, awaited `NSWorkspace.openApplication` fallback. For `com.openai.codex` / `com.openai.chat`, plain Enter first presses a tightly scoped nearby **Send** button, otherwise uses System Events `key code 36`, then tries one HID-state CGEvent with a 30 ms down/up interval only when the exact composer text remains unchanged. If the text is still identical, VoiceInk++ leaves it in place and shows the existing auto-send error. Other apps use the humanized foreground HID route and retain the bounded redundant plain-Enter retry.
**Commit:** pending (`codex/recording-destination-routing`, unstaged)
**Guard:** Never treat `AXConfirm == success`, event posting, or activation acceptance as delivery proof. Keep OpenAI composer verification bounded to its saved editor, recheck the expected frontmost PID before each key route, and restore the prior app only after Return finishes. Ethan may be concurrently using the Mac: preserve focus if he moves it, prefer logs over invasive UI probes, and announce any unavoidable focus-changing test. This concurrent-use rule is also persisted in `~/.codex/AGENTS.md`.
---

---
**Date:** 2026-07-13T21:05:28Z
**Trigger:** Ethan reproduced normal stop → Next Track during transcription → move to another app before delivery; the retargeted Codex input received the paste but did not submit, and VoiceInk++ dragged Codex front and left it there
**Symptom:** The locked target and Mode were both correct (`destination=focusedDuringTranscription`, `autoSend=enter`). The live log showed the exact Codex `AXTextArea` restored, Codex made frontmost, and two ordinary Return events posted, yet Codex handled neither event. The user's current app was displaced even though submission still failed.
**Root cause:** The prior foreground fix treated `NSWorkspace.frontmostApplication == targetPID` plus a matching system-wide Accessibility element as proof that a raw keyboard event would be handled. The 22:05:28 trace disproved that assumption: Electron can accept activation/focus restoration while its editor still ignores synthetic global Return. Keeping the destination frontmost for the 500 ms settle delay therefore added disruption without making delivery reliable.
**Fix:** This attempted `AXConfirm` route was installed for the 22:26 test, which disproved it: Codex ignored the action even though AX returned success. Superseded by the verified OpenAI-composer/System Events route in the newer entry above.
**Commit:** pending (`codex/recording-destination-routing`, unstaged)
**Guard:** Do not use PID-targeted Command-V/Return for Electron, and do not treat `AXConfirm` as a generic editor Return. The live build must be installed after the five-second warning, signed with the stable VoiceInk++ identity, and its next real retarget trace must show which OpenAI composer route ran.
---

---
**Date:** 2026-07-13T20:51:40Z
**Trigger:** Ethan asked for the recorder to distinguish the app focused now from the per-session app owned by Next Track, and to communicate transcription retargeting through the icon instead of a success toast
**Symptom:** The right-hand Mode icon consumed the slot needed for current-focus feedback. The single destination icon showed only the saved/locked target, so it was impossible to compare current focus with where Next Track would deliver. Pressing Next Track during transcription did update the published target, but also displayed a redundant “Pending transcription target…” text notification.
**Root cause:** Recorder layout exposed Mode and one paste-target icon but no independent current-app signal. `VoiceInkEngine.retargetMostRecentPendingTranscriptionToFocusedInput` explicitly called the informational notification even though `RecordingSession.pasteTarget` was already `@Published` and drove the icon transition.
**Fix:** Mode moved immediately left of the waveform. The right side now shows two distinct app icons in order: current keyboard/frontmost app, then the per-session locked/Next Track paste destination. `ActiveWindowService.currentApplication` updates even while Mode-follow is suppressed by a focus lock, and AX input capture updates it for non-activating panels such as ChatGPT. A successful transcription-time Next Track retarget now communicates solely by switching the locked destination icon; failure to capture an editable input still shows warning text.
**Commit:** pending (`codex/recording-destination-routing`, unstaged)
**Guard:** Do not merge the two icons: current focus and owned paste destination answer different questions. Keep successful retarget feedback visual and quiet; keep error/warning text visible. Both mini and notch recorder layouts—and every mirrored monitor panel—must preserve the same left-to-right order.
---

---
**Date:** 2026-07-13T20:34:20Z
**Trigger:** Ethan live-tested Next Track after the foreground-paste routing fix; the transcript reached the saved Codex input but the configured Return did not submit it
**Symptom:** Paste succeeded and the saved mode was configured with `autoSendKey: enter`, but no Return was handled. The delivery code still logged `targeted auto-send posted`, falsely implying success.
**Root cause:** Commit `744c2ce` changed delayed auto-send from an ordinary foreground `CGEvent` to `CGEvent.postToPid` because that version of delivery restored the user's previous app before the 500 ms auto-send delay. Current delivery intentionally keeps the saved destination frontmost, so the process-targeted workaround was no longer needed. More importantly, PID-targeted Return has the same Electron/VS Code false-success behavior as PID-targeted Command-V: macOS accepts the post without guaranteeing that the app handles it.
**Fix:** Before auto-send, `TranscriptionDelivery` verified that the saved destination was frontmost and called the same awaited `FocusLockService.restoreFocus` again if it was not. `CursorPaster.performAutoSend` required the expected foreground PID and posted ordinary global Return events. This removed PID-targeted delivery, but the later 22:05 live trace proved that foreground/raw Return could still be ignored and that leaving the destination frontmost was disruptive. Superseded by the semantic-background fix above.
**Commit:** pending (`codex/recording-destination-routing`, unstaged)
**Guard:** Never use `CGEvent.postToPid` for transcript paste or auto-send in Electron/VS Code workflows. “Posted” is not proof of delivery. A completed VoiceInk++ code fix is not complete until the new build is installed and running at `/Applications/VoiceInkPlusPlus.app`; before every restart/replacement, show the macOS notification “VoiceInk++ will restart in 5 seconds” and wait the full five seconds. Never replace `/Applications/VoiceInk.app`.
---

---
**Date:** 2026-07-13T20:24:34Z
**Trigger:** Ethan live-tested the recording-start Next Track route and the transcription-time retarget route on 2026-07-13; both pasted into the intended inputs
**Symptom:** Next Track correctly stopped recording and the capsule showed the saved app icon, but the icon disappeared as soon as transcription began and the transcript sometimes never reached the saved input. Logs falsely ended with `commandPosted`, making the failed delivery look successful.
**Root cause:** The accepted one-click behavior was commit `cba45ba` (`Allow paste retargeting during transcription`). The later toggle experiment `671b4c7` was exactly reverted by `bed22b7`; the regression was introduced afterward by `b694eac`, which replaced verified foreground activation plus ordinary Command-V with `CGEvent.postToPid` background paste. macOS can accept posting the event without VS Code/Electron accepting the paste. Separately, Mini/Notch UI explicitly gated the destination icon on `recordingState == .recording`, even though the target remained owned by `RecordingSession`, so the UI misleadingly hid it at `.transcribing`.
**Fix:** Restored the exact routing contract: normal stop selects the input focused at stop; Next Track while recording stops once and selects the recording-start input; Next Track while the newest result is loading replaces that pending session's destination with the input focused then; there is no toggle. `TranscriptionDelivery.paste` now always calls `FocusLockService.restoreFocus`, waits for the saved app to become genuinely frontmost, restores/verifies the target, then calls the ordinary no-PID `CursorPaster.startPasteAtCursor`. Auto-send also uses verified foreground delivery after the follow-up live test recorded above. The per-session destination icon now stays visible through transcription/delivery, follows a transcription-time retarget, and remains on compact background chips. Recorder panels are mirrored on every `NSScreen`; routine recording-success text is removed; capture/transcription/focus/paste failures remain visible. Built and signed on the Mac Mini, installed as VoiceInk++ only, and live-confirmed by Ethan with both paste routes.
**Commit:** pending (`codex/recording-destination-routing`, unstaged)
**Guard:** `CursorPaster.startPasteAtCursor` no longer accepts a target PID, so transcript paste cannot silently drift back to the false-success background path. Inline comments name the VS Code repro; `RECORDING_DESTINATIONS.md` records the three routes and foreground-paste invariant; `pendingPasteTargetCanChangeUntilDeliveryResolvesIt` passed on the Mac Mini. Neither Command-V nor Return may use process-targeted delivery; the newer entry above owns the current auto-send route.
---

---
**Date:** 2026-07-11T19:29:32Z
**Trigger:** Ethan 2026-07-11: 'double-hit Escape works but the slider/timer going down doesnt stop / doesnt disappear instantly'
**Symptom:** Cancelling a dictation via Escape: double-hitting Escape cancels the recording, but the recorder overlay's countdown 'slider/timer' keeps going down / lingers on screen instead of disappearing instantly. Also required a double-tap to cancel at all.
**Root cause:** RecorderPanelShortcutManager.handleEscapeShortcut() implemented an upstream two-stage double-tap-Escape confirm: the FIRST Esc only showed a 'Press Esc again to cancel' HUD (AppNotificationView, whose bottom edge is a progress-bar Rectangle that shrinks full-width->0 over the 1.5s duration = the 'slider/timer going down'); only a SECOND Esc within 1.5s called cancelRecording(). The lingering: on the confirming second Esc, cancelRecording() tore down the recorder panel but NEVER dismissed the confirm HUD — NotificationManager's own 1.5s dismissTimer kept running, so the countdown slider stayed on screen AFTER the cancel already happened.
**Fix:** Rewrote handleEscapeShortcut() so a SINGLE Escape immediately calls recorderUIManager.cancelRecording() (engine.cancelRecording -> discard/no-paste/resume-media -> dismissRecorderPanel orderOut, instant) plus a belt-and-braces NotificationManager.shared.dismissNotification() so no HUD countdown lingers. Removed the dead double-tap state (firstEscapePressTime/escapeDoublePressThreshold/escapeTimeoutTask/resetEscapeState). Idempotent: 2nd Esc is a no-op via the isRecorderPanelVisible guard in handleRecorderPanelShortcut. An explicit user-bound .cancelRecorder shortcut still takes precedence; the red X cancel button unchanged.
**Commit:** bb23665
**Guard:** isRecorderPanelVisible guard makes repeat Esc idempotent; reuses the existing cancelRecording teardown (no new path); thorough WHY comment at the fix site naming the upstream double-tap confirm + lingering-HUD bug so it doesn't regress on future upstream merges
---

---
**Date:** 2026-06-30T21:17:30Z
**Trigger:** Telegram/voice task 2026-06-30
**Symptom:** ChatGPT floating companion/quick-access window does not activate VoiceInk++ per-app mode (no auto-Enter) and menu-bar Mode indicator stays wrong; works fine from ChatGPT main window
**Root cause:** ChatGPT floating window is a .nonactivatingPanel — takes keyboard focus WITHOUT changing NSWorkspace.frontmostApplication or firing didActivateApplicationNotification. ActiveWindowService resolved the current app for per-app mode ONLY from frontmostApplication (beginApplyingConfiguration, ActiveWindowService.swift:155) + that notification (observer line 45), so it never saw ChatGPT (com.openai.chat) while the panel was focused.
**Fix:** Added accessibilityFocusedApplication() to ActiveWindowService: system-wide AX focused element (AXUIElementCreateSystemWide -> kAXFocusedUIElementAttribute) -> AXUIElementGetPid -> NSRunningApplication. beginApplyingConfiguration now prefers AX-focused app, falls back to frontmostApplication when AX untrusted / no element / focus is VoiceInk's own non-activating recorder panel. AX focus DOES follow into non-activating panels; safe/additive since for ordinary windows AX-focused app == frontmost app. Reuses pattern from FocusLockService.captureCandidate.
**Commit:** 0b81de1
**Guard:** Documented as a preserved fork patch in UPDATING.md so it survives upstream merges; thorough inline comments at the fix site explaining the non-activating-panel problem
---

---
**Date:** 2026-06-30T19:43:04Z
**Trigger:** Ethan task 2026-06-30: idle-miss record hotkey bug
**Symptom:** After Mac idle ~30-60 min, first few presses of the global record hotkey do nothing (must press ~4x) and the start of speech is clipped (no pre-roll buffer).
**Root cause:** VoiceInk++ is a background/accessory app. The record-hotkey CGEventTap's run-loop source lives on the MAIN run loop (ShortcutMonitor.installEventTap -> CFRunLoopGetMain). With NO ProcessInfo activity assertion anywhere, macOS App Nap throttles the main run loop while idle -> tap stops being serviced -> macOS disables the slow tap -> the in-callback tapDisabledByTimeout re-enable is REACTIVE (only fires once an event reaches the dead tap), so the waking press(es) get consumed re-arming the tap instead of starting a recording. Separately, the AUHAL capture unit was only prepared on init/device-change (never on wake), so the first recording after idle cold-started the unit and clipped the first words (no pre-roll ring buffer).
**Fix:** 3 prongs: (1) New VoiceInk/Services/AppNapGuard.swift holds an app-lifetime ProcessInfo.beginActivity(.userInitiatedAllowingIdleSystemSleep) so App Nap can't throttle the run loop (Mac can still idle-sleep); inited first in VoiceInkApp.init via _ = AppNapGuard.shared. (2) ShortcutMonitor.ensureEventTapHealthy(reason:) PROACTIVELY checks CGEvent.tapIsEnabled and re-enables, or reinstallEventTap() if the Mach port is invalid (CFMachPortIsValid); RecordingShortcutManager wires it to NSWorkspace didWake/screensDidWake/sessionDidBecomeActive + a 15s watchdog Timer on RunLoop.main .common. (3) Recorder.swift adds an NSWorkspace.didWakeNotification observer that re-prepares the AUHAL (schedulePrepareForCurrentDevice reason=wake) so capture is warm on the first post-wake press.
**Commit:** PR #8 squash-merged to main
**Guard:** Thorough inline comment blocks at each fix site naming the App-Nap-throttles-main-run-loop mechanism + reactive-vs-proactive tap re-enable + cold-start clipping. ensureEventTapHealthy guards on shortcuts non-empty + CFMachPortIsValid; watchdog uses tapIsEnabled fast-path (no reinstall unless needed). Wake re-prepare skips when deviceManager.isRecordingActive. AppNapGuard deliberately avoids .latencyCritical (overkill) and allows idle system sleep so we don't keep the Mac awake. Project uses PBXFileSystemSynchronizedRootGroup so new AppNapGuard.swift auto-compiles. NOT built on MBP (codesign dialogs) — Mini builds+signs. Base official VoiceInk untouched.
---

---
**Date:** 2026-06-28T16:14:55Z
**Trigger:** Ethan task 2026-06-28: skip-mode-processing button doesn't skip the script
**Symptom:** skip-mode-processing button engaged (orange) but the Mode's custom-command/SCRIPT still ran after transcription (AI enhancement was bypassed, but deliverCustomCommand still fired)
**Root cause:** skip was encoded ONLY indirectly by rewriting VoiceInkEngine.runPipeline's outputConfiguration closure to .paste; TranscriptionDelivery.deliver routes purely on request.output.outputMode and had NO skip flag, so any path where the final output value reached delivery as .customCommand (the fragile closure-rewrite-to-delivery hop) still ran the script. No script path exists outside TranscriptionDelivery.deliverCustomCommand (confirmed).
**Fix:** Made skip AUTHORITATIVE and DETERMINISTIC: thread an explicit skipPostProcessing Bool from session → pipeline.run → TranscriptionDelivery.Request. Pipeline now FORCES outputForDelivery to raw .paste (customCommand nil) when skip is on, and gates enhancement/respond on it. TranscriptionDelivery.deliver short-circuits to the raw paste() branch when request.skipPostProcessing (bypassing deliverCustomCommand AND deliverResponse) regardless of outputMode. Also (Codex finding #2) skip now bypasses trigger-word mode-switching, paragraph formatting, and word-replacement so the transcript is truly RAW. Decisive VIPPDebug logs added at pipeline resolve + delivery decision.
**Commit:** 50d0dab
**Guard:** Belt-and-braces: bypass enforced at BOTH the pipeline output-resolution site AND the delivery router (request.skipPostProcessing). New default-valued params keep single callers compiling. VIPPDebug logs: 'pipeline: skipPostProcessing RESOLVED=true', 'pipeline: skip ON → output FORCED to raw .paste', 'deliver: skipPostProcessing ON → FORCING raw paste' confirm in Console.
---

---
**Date:** 2026-06-28T15:55:13Z
**Trigger:** Feature: skip-mode-processing one-shot toggle button next to Cancel
**Symptom:** Needed a one-shot way to skip the active Mode's post-processing (AI enhancement + custom-command/script) for a SINGLE dictation and paste the raw transcript, without changing default settings
**Root cause:** Feature, not a bug: post-processing is decided per-pipeline-run via the enhancementConfiguration + outputConfiguration closures resolved in VoiceInkEngine.runPipeline; there was no per-recording escape hatch
**Fix:** Added @Published skipPostProcessing to RecordingSession (per-session, one-shot) + to RecorderStateProvider protocol (settable) + inert stub on VoiceInkEngine. New RecorderSkipProcessingButton (bolt.slash toggle, amber when engaged) placed right of RecorderCancelButton in Mini/NotchRecorderView, bound directly to observed session's flag. BYPASS at VoiceInkEngine.runPipeline closures: enhancementConfiguration returns nil + outputConfiguration rewritten to plain .paste (customCommand stripped, autoSendKey kept) when session.skipPostProcessing==true. Pipeline reads flag at run time so toggling during recording is honored.
**Commit:** pending
**Guard:** Single bypass point at the two closure-resolution sites in runPipeline (covers BOTH enhancement and script); raw text still flows through normal paste() + state transitions; thorough VIPP comments on per-session/one-shot semantics + the two numbered bypass points
---

---
**Date:** 2026-06-28T01:18:00Z
**Trigger:** Feature: pause YouTube on dictation start, resume on stop
**Symptom:** YouTube video playing in Chrome did not pause when starting a VoiceInk++ dictation (PlaybackController/MediaRemote can't reliably reach a Chrome YouTube tab)
**Root cause:** PlaybackController only covers Spotify/Apple Music/MediaRemote now-playing apps; Chrome YouTube tabs are not reachable that way
**Fix:** Added VoiceInk/Notifications/RecordingActivityNotifier.swift posting DistributedNotificationCenter names com.ethansk.voiceink.recordingStarted/Stopped; posted from Recorder.swift at the same sites as pauseMedia() (success branch of startRecording) and resumeMedia() (in stopRecording). The youtube-spotify-media-key menu bar app observes these and pause/resumes the playing YouTube tab via its Chrome extension. Complementary to PlaybackController, not a replacement.
**Commit:** pending
**Guard:** Hooks at the single Recorder start/stop chokepoint so multi-session (record-while-transcribing) and cancel all funnel correctly; thorough comments on the cross-app DistributedNotificationCenter contract + 'cancel==stop at recorder layer'. Helper app guards resume with 'only resume what we paused'.
---

---
**Date:** 2026-06-28T00:00:00Z
**Trigger:** Feature: record-while-transcribing (decoupled capture from transcription)
**Symptom:** Could not start a NEW dictation while the previous one was still transcribing; pressing record during .transcribing was ignored.
**Root cause:** VoiceInkEngine was SINGLE-FLIGHT — its toggleRecord STOP branch AWAITED runPipeline INLINE on the MainActor before the mic could be reused, and RecorderUIManager's re-entrancy guard ignored toggles during .transcribing/.enhancing (to protect that inline-awaited pipeline from a stray cancel).
**Fix:** Refactored engine to a @Published [RecordingSession] collection (new RecordingSession.swift). STOP now flips the session to .transcribing and ENQUEUES its pipeline on a SERIAL FIFO transcription queue (a chained Task<Void,Never> on the MainActor: each enqueue awaits the previous tail then runs runPipeline(for:)) instead of awaiting inline — mic frees instantly. Serial (NOT concurrent) is mandatory because whisperModelManager.whisperContext is a shared singleton actor + cleanupResources tears down the shared model; serial ⇒ completion order == recording order ⇒ FIFO delivery for free. Derived recordingState reflects ONLY the active recording session, falling back to .idle when none recording (CRITICAL: RecordingShortcutManager.canHandleShortcutAction blocks toggles when state is .transcribing, so reporting .idle keeps the record shortcut usable mid-transcription). RecorderUIManager guard now STARTS a new session on toggle-during-transcribing. UI: stacked recorder cards — Mini stacks transcribing cards UPWARD off a bottom-anchored base (offset y = -cardSpacing*indexFromBottom); Notch keeps the pill + stacks "transcribing…" chips beneath it. Per-card cancel via engine.cancelSession(id:); cancel poisoning keyed per-session by pipelineTranscriptionID.
**Commit:** PR #3 merged to main (squash 4133454). Fixup 9b1e48c removed a redundant RecorderStateProvider conformance on the VoiceInkEngine class line that broke the Mini build with "redundant conformance" — conformance already lived in VoiceInkEngine+Protocols.swift. Built + installed on MBP via Mini signing flow (Authority=VoiceInk Local Signing, CFBundleVersion 201).
**Guard:** one-active-recording invariant asserted in toggleRecord START branch; extensive comments on the serial-queue why-not-concurrent rationale, FIFO delivery, derived-state shortcut-gate safety, media resume-between-sessions nuance, and the RecorderUIManager guard transition. LESSON: don't re-declare a protocol conformance on the class line when an extension already declares it (Swift errors as redundant).
---

---
**Date:** 2026-06-26T18:06:00Z
**Trigger:** Feature request: add cancel button to abort recording
**Symptom:** Wanted a Cancel (X) button next to Stop in recorder panels to abort/discard a recording or in-flight transcription without pasting
**Root cause:** No cancel control existed in the UI, though mid-flight cancellation infra already existed in the engine
**Fix:** Added shared RecorderCancelButton (red xmark) to MiniRecorderView + NotchRecorderView via RecorderComponents.swift; wired closure through Mini/Notch WindowManager + RecorderUIManager.cancelRecording() -> VoiceInkEngine.cancelRecording(). Reused existing cancel path: in-flight transcription IDs go to canceledPipelineTranscriptionIDs and shouldCancel() gate discards text (no paste); runs same recorder.stopRecording() so playbackController.resumeMedia()+unmuteSystemAudio() resume paused media. Button hidden at idle/busy; idempotent.
**Commit:** PR#2 merged to main
**Guard:** Button only shown while recording/transcribing; engine idle branch makes cancel idempotent; reuses stop teardown so media-resume path is identical
---

---
**Date:** 2026-06-26T00:00:00Z
**Trigger:** Cancel-recording-button task 2026-06-26
**Symptom:** No user-facing way to ABORT/discard a running recording or in-flight transcription without it pasting text; only Stop (finish+transcribe+paste) existed.
**Root cause:** A clean cancel teardown already existed in the codebase (RecorderUIManager.cancelRecording → VoiceInkEngine.cancelRecording) but was only reachable via Esc / the conditional grey close button — there was no dedicated cancel control in the recorder panels.
**Fix:** Added red `RecorderCancelButton` (xmark) in RecorderComponents.swift next to Stop in BOTH MiniRecorderView and NotchRecorderView, wired via a new `onCancelTapped` closure threaded through MiniWindowManager/NotchWindowManager to the EXISTING cancelRecording() path. That path poisons the in-flight pipeline (result discarded, never pasted), calls recorder.stopRecording() — the SAME stop path normal Stop uses, which resumes paused media (playbackController.resumeMedia()) + unmutes — clears state, dismisses the panel. Commit 3837de4 (PR #2).
**Guard:** `shouldShowCancelButton` only renders the button for .starting/.recording/.transcribing/.enhancing (hidden at .idle/.busy, idempotent if pressed); reuses the already-tested cancel teardown instead of a new one; thorough inline comments explain discard-not-deliver + media-resume.
---
**Date:** 2026-06-23T23:35:07Z
**Trigger:** Deep-research task on VoiceInk++ media pause/resume reliability (2026-06-23)
**Symptom:** Media (Spotify/Music/browser/podcast) doesn't reliably pause on dictation record-start or resumes wrong on stop; sometimes STARTS playback that wasn't playing
**Root cause:** resumeMedia() simulated the NX_KEYTYPE_PLAY HID media key = a STATE-BLIND TOGGLE; with stale async-MediaRemote-listener state it toggled the wrong way (started unpaused media, or failed to resume). Resume guard also depended on the live listener observing isPlaying==false which lags, so resume silently bailed.
**Fix:** Rewrote PlaybackController as a state machine (idle -> pausedByUs(source) -> idle) that records EXACTLY what it paused and re-issues an EXPLICIT play to only that source. Fallback ladder: (1) Spotify/Apple Music via AppleScript player-state + explicit pause/play (new AppleScriptMediaControl.swift); (2) cross-app MediaRemote-adapter explicit pause()/play() via the entitled /usr/bin/perl host (works on macOS 26 where direct framework access is gated since 15.4); (3) removed the HID toggle entirely. Nothing-playing => do nothing.
**Commit:** efbdd85
**Guard:** Inline comments document the state machine + macOS-26 perl-host rationale; no-toggle invariant; isAppStillRunning guards resume against quit-mid-recording
---

---
**Date:** 2026-06-21T23:06:52Z
**Trigger:** Ethan task 2026-06-22: make focus-lock automatic (no gesture) — mouse-button ⇧⌃⌥ pulse can't be held
**Symptom:** Manual stop-hold focus-lock gesture (long-press ⇧⌃⌥) never engages for Ethan because his record trigger is a MOUSE BUTTON that pulses the modifier combo as a ~0.1s tap he physically cannot hold, so the start-field restore never fired.
**Root cause:** The whole focus-lock 'paste into the field I started in' feature was gated behind a HOLD gesture (stop-hold timer crossing longPressThreshold). A mouse-button modifier pulse always reads as a short tap → lock never armed → restoreFocusToLock() always a no-op.
**Fix:** Made the decision AUTOMATIC at paste time, no gesture. captureCandidate() at record-start still persists the start field. In TranscriptionDelivery.paste(), new FocusLockService.isEditableElementFocused() reads the frontmost app's AX focused element role/subrole: editable role (AXTextField/AXTextArea/AXComboBox/AXSearchField) or settable-string kAXValue → paste at cursor; ambiguous (AXWebArea/AXGroup/AXScrollArea/AXUnknown/web/Electron) → bias TRUE (paste at cursor, never hijack); clearly non-text (AXButton/AXMenuItem/AXImage/AXStaticText/AXCheckBox/AXRadioButton/AXLink/AXList/AXRow/AXCell/AXWindow/AXApplication/etc.) or NO focused element → restore to start candidate. Self-excludes com.ethansk.VoiceInkPlusPlus (falls back to next regular app). Auto path arms the lock pre-dismiss (flips @Published isLockActive → amber FocusLockIndicator shows ~280ms) then performAutoRestoreToCandidate() does the AX focus-set UNCONDITIONALLY (same-pid divergence from restoreFocusToLock's no-op, since focus may be on a non-editable element in the same app). Any AX failure → ambiguous → true (safe, no hijack). Old gesture plumbing left intact but secondary.
**Commit:** 659c9f8
**Guard:** isEditableElementFocused biases hard to true on uncertainty (only hijacks when CONFIDENT nothing editable focused); performAutoRestoreToCandidate documented same-pid divergence; VIPPDebug 'focuslock: AUTO-decide editableFocused=<bool> ...' log line at the decision; os_log type-safety self-checked (all interpolations local vars or ?? wrapped, role bridged CFString→String?→unwrapped). MBP cannot build (codesign) — Mini builds.
---

---
**Date:** 2026-06-21T20:42:37Z
**Trigger:** Ethan task 2026-06-21: stop-hold focus-lock doesn't work for modifier-only ⇧⌃⌥ (live-log confirmed STOP short-tap dur=0.10..0.14)
**Symptom:** Stop-hold focus-lock never engaged for Ethan's modifier-only ⇧⌃⌥ toggle shortcut; every stop logged as a ~0.10s short-tap → no lock, so 'paste into the field I started in' never triggered.
**Root cause:** For a modifier-only shortcut the monitor synthesises a key-up almost immediately (~0.1s) regardless of how long the keys are physically held. That spurious early key-up took the short-tap branch and CANCELLED the 0.45s stop-hold threshold timer before it could fire, so promoteToLock() never ran.
**Fix:** RecordingShortcutModeHandler now captures whether the active record Shortcut is modifierOnly + its modifier mask at STOP key-down (via new shortcutForAction closure). For modifier-only shortcuts the STOP key-up is IGNORED for the lock decision (does NOT cancel the timer); the threshold timer fires at longPressThreshold and decides by LIVE NSEvent.modifierFlags (new FocusLockService.requiredModifiersStillHeld(required:) isSuperset check) — required modifiers still held ⇒ promoteToLock, released ⇒ clearCandidate. KEY shortcuts keep the old reliable-key-up timing path. UI: FocusLockIndicator now shows a lock.fill glyph + amber tint when isLockActive so the locked mode is visibly distinct.
**Commit:** 6add5a0
**Guard:** Big modifier-only ~0.1s key-up comment blocks at the STOP key-down timer + STOP key-up branch + requiredModifiersStillHeld(); reset clears currentStopIsModifierOnly/currentStopRequiredModifiers; START press also clears them to prevent leak. New VIPPDebug line: 'focuslock: STOP threshold reached → modifiers still held=<bool> (required=<raw>, current=<raw>) → promoteToLock|tap'. MBP cannot build (codesign) — Mini builds.
---

---
**Date:** 2026-06-21T00:02:09Z
**Trigger:** Ethan task 2026-06-21: move focus-lock decision from start to stop press for toggle+tap gesture
**Symptom:** Focus-lock 'paste into the field I started in' never triggered for Ethan because the long-press lock decision was on the START press, but his gesture is a modifier-only TOGGLE (⇧⌃⌥, toggle mode): TAP to start, TAP to stop. The start tap never crossed longPressThreshold so the lock never armed.
**Root cause:** OLD model armed the promote-timer on the START key-down. In toggle+tap usage the start press is a quick tap → timer cancelled at start key-up → lock never armed → restoreFocusToLock() always a no-op.
**Fix:** Moved the lock decision from START to STOP. START press: ALWAYS captureCandidate() and PERSIST it for the whole session (do NOT clearCandidate on start key-up). STOP press (key-down, where startsFreshRecording==false): arm a stop-hold threshold timer; if combo still held at longPressThreshold → promoteToLock() (paste into original field); short tap → clearCandidate (normal cursor paste). Added currentPressStartedRecording flag so handleKeyUp knows start-vs-stop side. Added FocusLockService.stopHoldDecisionPending + a bounded grace-wait in TranscriptionDelivery.paste() for the rare fast-transcription race. Mirrored the old promote-timer pattern (weak self + isShortcutPressed/activeRecordingShortcutAction guards). Did NOT touch the same-pid no-op regression guard in restoreFocusToLock().
**Commit:** 71e6dc9
**Guard:** Big START→STOP model comment blocks at every changed site (handler longPressLockTask doc, handleKeyDown start+stop branches, handleKeyUp start-vs-stop resolve, FocusLockService captureCandidate persist note, TranscriptionDelivery grace-wait). New VIPPDebug lines: RECORD START captured candidate (persisting), STOP press arming stop-hold timer, STOP long-hold→promoteToLock, STOP short-tap→clearCandidate. Filter: subsystem==com.ethansk.VoiceInkPlusPlus category==VIPPDebug. MBP cannot build (codesign) — Mini builds.
---

---
**Date:** 2026-06-20T23:11:34Z
**Trigger:** nope it just failed exactly same again check (2026-06-21)
**Symptom:** VoiceInk++ records, bar shows 'transcribing' briefly then hides without pasting; nothing inserted
**Root cause:** Local Deepgram proxy (127.0.0.1:51337) returned HTTP 500 'Deepgram API key is not configured' — the keychain item 'voiceink-deepgram-tuned-proxy/deepgramAPIKey' it resolves the key from was MISSING (deleted/lost), and config.json deepgram_api_key + plist env were empty, so transcribe failed → empty text → deliver status=failed → dismissRecorderPanel HIDE. NOT the Swift cancel-while-transcribing path (that rebuild chased the wrong bug).
**Fix:** Wrote the valid Deepgram key into the proxy config.json 'deepgram_api_key' (proxy reloads config every request → instant, no restart, avoids flaky launchd→keychain read), chmod 600; also restored the keychain item with -T /usr/bin/security. Confirmed via curl probe: 'key not configured' 500 gone.
**Commit:** a7cb2f3
**Guard:** VIPPDebug os_log across the deliver path (subsystem com.ethansk.VoiceInkPlusPlus) — 'cloud upload END status=500' + 'transcribe FAILED' pinpoint a proxy/key failure instantly; live-capture with: log stream --predicate 'subsystem == "com.ethansk.VoiceInkPlusPlus"' --level debug
---

---
**Date:** 2026-06-20T22:45:55Z
**Trigger:** Ethan task 2026-06-20: VoiceInk++ records → transcribing briefly → bar hides → nothing pastes, mixed 200/500-BrokenPipe at proxy
**Symptom:** VoiceInk++ records → 'transcribing' shows for a blink → recorder bar hides instantly → NOTHING pasted. Proxy (127.0.0.1:51337) logs a MIX of 200 (real text returned) and 500 BrokenPipeError (client closed conn early). bf2347e focus-lock broadened guard already shipped yet bug persisted → focus lock NOT the live cause.
**Root cause:** Re-entrancy in the recorder state machine. HYBRID key-up stops recording via RecorderUIManager.toggleRecorderPanel → engine.toggleRecord → runPipeline awaits the cloud upload INLINE on the MainActor. The await frees the MainActor, so a stray record-shortcut event (key-repeat / quick re-press for the next dictation / hybrid key-up re-dispatch / modifier-combo interruption) re-enters toggleRecorderPanel while state==.transcribing and hit 'case .starting,.transcribing,.enhancing: await cancelRecording()'. That ran requestRecordingCancellation() → inserted the active pipeline id into canceledPipelineTranscriptionIDs → the pipeline's post-transcribe shouldCancel() gate threw away the already-returned 200 text via finishCanceledTranscription() and dismissed the bar; the in-flight URLSession upload (child of the cancelled Task) was torn down → proxy saw BrokenPipe 500. Clean runs (no stray event in the brief window) → 200 + paste. Hence the observed mix.
**Fix:** RecorderUIManager.toggleRecorderPanel: split the '.starting,.transcribing,.enhancing → cancelRecording' case. .starting still cancels (genuine pre-record cancel); .transcribing/.enhancing now IGNORE the re-entrant toggle (return) so an in-flight transcription can't be aborted by a stray event — explicit cancel still works via Esc/close (handleDismissRecorderPanelNotification, onCloseTapped). Defensive guard in TranscriptionPipeline: the post-transcribe + pre-delivery shouldCancel() gates now only discard when the returned/final text is EMPTY; a late cancel that races in after a finished 200 delivers the text instead of eating it. Added VIPPDebug os_log (subsystem com.ethansk.VoiceInkPlusPlus category VIPPDebug) across the whole path.
**Commit:** uncommitted (Mini builds)
**Guard:** Big comment block at RecorderUIManager fix site naming the re-entrancy + inline-await window; pipeline non-empty-text guard commented as defensive sibling; VIPPDebug logging at every stage (stop, transcribe start/success/fail+isCancelled, requestRecordingCancellation poison point, deliver branch, paste len+restore decision, every bar HIDE) so the next build reveals the exact sequence. Filter: log stream --predicate 'subsystem == "com.ethansk.VoiceInkPlusPlus" && category == "VIPPDebug"'
---

---
**Date:** 2026-06-20T21:56:32Z
**Trigger:** Ethan task 2026-06-20: VoiceInk++ records but never pastes, waveform disappears
**Symptom:** VoiceInk++ records but never pastes — waveform disappears, transcribes fine but NOTHING inserted (esp. record-then-click-into-a-field-in-same-app, the #785 flow). REGRESSION of the 3733622 fix.
**Root cause:** FocusLockService.restoreFocusToLock() no-op guard from 3733622 was too NARROW: it only skipped the restore dance when locked app still frontmost AND CFEqual(liveElement, capturedElement). But AXUIElement identity is NOT stable across record->click-into-field: at delivery the focused element is the CORRECT field but a DIFFERENT AXUIElement ref than captured at key-down, so CFEqual fails -> code concludes 'focus moved' -> runs target.app.activate() + AXUIElementSetAttributeValue(kAXFocusedUIElement, staleElement) right before Cmd+V -> paste swallowed. Base VoiceInk lacks this code so base works.
**Fix:** Broadened the guard in restoreFocusToLock(): early-return no-op whenever the SAME app is still frontmost (NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid), WITHOUT the CFEqual element-identity check. Dropped the element check entirely (it is the misfiring part). Restore dance now runs ONLY when a genuinely DIFFERENT app is frontmost (real long-press->switch-app case). Also: gave OpenAICompatibleTranscriptionService a dedicated URLSession with timeoutIntervalForRequest=180 / timeoutIntervalForResource=300 (was URLSession.shared default 60s) to stop intermittent BrokenPipe/500 mid-proxy-retry.
**Commit:** ff011b3
**Guard:** Big comment block at fix site naming this as a regression of 3733622, citing the record->click-in / #785 workflow and why the CFEqual element check was dropped (AX identity unstable). Verifiable log line preserved: 'restoreFocusToLock: same app frontmost — no-op, normal paste' fires on next normal-dictation test.
---

---
**Date:** 2026-06-16T23:52:08Z
**Trigger:** Ethan task 2026-06-17 (rebrand fork to VoiceInk++ standalone)
**Symptom:** Fork shared bundle id com.prakashjoshipax.VoiceInk with official VoiceInk → TCC permission + UserDefaults/prefs + Application Support + keychain collisions; couldn't install both apps side-by-side with separate permissions
**Root cause:** Forked app kept upstream identity: PRODUCT_BUNDLE_IDENTIFIER, CFBundleDisplayName, and hardcoded App Support / keychain identity strings all pointed at com.prakashjoshipax.VoiceInk, so macOS treated the fork and the official app as the SAME app for TCC/prefs/storage
**Fix:** Rebranded to standalone app VoiceInk++: bundle id -> com.ethansk.VoiceInkPlusPlus (tests .Tests/.UITests), PRODUCT_NAME -> VoiceInkPlusPlus (build-path-safe, builds VoiceInkPlusPlus.app), CFBundleDisplayName -> VoiceInk++ (user-visible). Moved self-storage identity to new id: App Support dir + Recordings subdir (VoiceInk.swift, VoiceInkEngine, TranscriptionAutoCleanupService, AudioFileTranscriptionService/Manager) and keychain service (KeychainService). Updated TEST_HOST, product PBXFileReference path, xcscheme BuildableName, Makefile local/run app paths. User-facing titles: window title + 'Quit VoiceInk++' menu items; system app menu/About/Dock auto-derive from CFBundleDisplayName.
**Commit:** 962339b
**Guard:** Comments at every changed identity site explaining the standalone-fork split; UPDATING.md documents new id + DR (identifier com.ethansk.VoiceInkPlusPlus) for Mini resign-local.sh; iCloud container + lowercase OSLog subsystems DELIBERATELY left as upstream id (CloudKit inert under LOCAL_BUILD; logger labels are cosmetic) with inline comments
---

---
**Date:** 2026-06-16T23:09:30Z
**Trigger:** Ethan task 2026-06-17: short-press dictation pastes nothing regression
**Symptom:** Normal short/hold dictation transcribes fine but pastes NOTHING — recorder shows 'transcribing', disappears, no text inserted. Accessibility + Input Monitoring both granted (not a permissions issue).
**Root cause:** Default record mode is HYBRID; natural push-to-talk = HOLD the hotkey for the whole utterance, almost always >450ms longPressThreshold. That hold PROMOTED a Feature-A focus lock even for ordinary single-field dictation where the user never moved focus. At delivery restoreFocusToLock() ran the full restore dance (NSRunningApplication.activate() + AXUIElementSetAttributeValue kAXFocusedUIElement to the element captured 450ms+ earlier). By delivery that captured element is often STALE (field re-rendered / AX identity changed), so forcing focus + re-activating right before the Cmd+V CGEvent created a focus race that SWALLOWED the paste.
**Fix:** VoiceInk/Modes/FocusLockService.swift restoreFocusToLock(): (1) hardened top guard to a provable no-op 'guard isLockActive, let target = lockedTarget else { return false }'. (2) Added regression guard: read LIVE system-wide focused element + frontmost app; if locked app still frontmost AND live focused element == captured element (CFEqual), user never moved -> do NOTHING and let normal paste run. activate()+AX-focus-set now fires ONLY when focus genuinely moved away (real long-press->click-elsewhere flow).
**Commit:** 3733622
**Guard:** Big inline comment block at the fix site naming the bug + why touching focus when unmoved is pure downside; CFEqual identity check (not Swift == on AXUIElement); early-return no-op documented as load-bearing ('do not move focus-touching code above it'). captureCandidate() only READS focus (AXUIElementCopyAttributeValue), never moves it. Could NOT build on MBP (codesign dialogs) — Mini builds + re-signs.
---

---
**Date:** 2026-06-17T00:00:00Z
**Trigger:** Ethan task — recorder-UI indicator for long-press focus-lock mode
**Symptom:** No on-screen signal that the CURRENT recording is in the long-press "lock the start field" capture mode (Feature A). Ethan wanted a caption above the waveform that reads exactly "Using input from voice start" when the lock is on, and nothing when it's a normal short-press recording.
**Root cause:** FocusLockService exposed lock state only as a COMPUTED `isLockActive { lockedTarget != nil }` — not observable from SwiftUI, so the recorder views couldn't react to it.
**Fix:** Made FocusLockService an ObservableObject with a `@Published private(set) var isLockActive` STORED mirror (computed props never fire objectWillChange). All lock mutation now routes through one chokepoint `setLockedTarget(_:)` (only writer of both `lockedTarget` + `isLockActive`), called from promoteToLock()/clearLock() — invariant isLockActive == (lockedTarget != nil). New reusable `FocusLockIndicator` view in RecorderComponents.swift (`@ObservedObject FocusLockService.shared`) renders a small footnote-weight white-opacity-0.55 caption only when active, collapses to nothing otherwise. Wired ABOVE the waveform in BOTH recorders: MiniRecorderView (extra row above `controlBar`, which holds the AudioVisualizer) and NotchRecorderView (new `focusLockIndicatorRow` above `mainRow`; pillHeight grows by `focusLockIndicatorHeight` only while active + non-collapsed so it never forces the hidden notch open). Clears automatically because clearLock() at delivery/end flips isLockActive false.
**Commit:** 1b0ab77
**Guard:** Single-writer setLockedTarget invariant + thorough comments; indicator gated to active-only so short-press recordings show nothing; @MainActor keeps @Published writes on the SwiftUI-observed thread. NOTE: could not build on MBP (codesign dialogs) — Mac Mini builds + verifies.
---
**Date:** 2026-06-16T21:47:32Z
**Trigger:** RecordingShortcutManager compile-error fix task
**Symptom:** Code analyzer flagged 'Cannot find ShortcutStore/VoiceInkEngine/RecorderUIManager/ShortcutMonitor etc.' + 'canHandleShortcutAction cannot be used on type Self' in RecordingShortcutManager.swift after Feature A focus-lock landed
**Root cause:** SourceKit single-file analysis false positives — those types all exist elsewhere in the module (ShortcutStore.swift, VoiceInkEngine.swift, etc.) and resolve fine at module-compile time. The static-func-vs-computed-property 'canHandleShortcutAction' is also unambiguous to swiftc. Only genuine issue was a real macOS-14 deprecation.
**Fix:** Ignore the per-file Cannot-find/Self false positives (do NOT redefine those symbols). The one real fix: replace deprecated NSRunningApplication.activate(options: [.activateIgnoringOtherApps]) with no-arg .activate() in FocusLockService.swift line ~186.
**Commit:** aef078b
**Guard:** Inline comment at the activate() call site explaining the macOS-14 deprecation + why NSApplication.activate(ignoringOtherApps:) elsewhere is a different API
---

---
**Date:** 2026-06-16T00:00:00Z
**Trigger:** Ethan task 2026-06-16 (long-press focus lock + robust double-Enter)
**Symptom:** (B) On a lagging Mac the single auto-Enter sometimes doesn't register so the dictated message never submits — worse on longer transcripts.
**Root cause:** TranscriptionDelivery posted exactly ONE Return via CGEvent after paste; under load (esp. while the field is still settling a long pasted string) that keystroke can be dropped, so nothing submits.
**Fix:** CursorPaster.performAutoSend now posts Return once, then a SECOND Return after a length-scaled delay (base 120ms + 0.4ms/char, capped 600ms) for plain `.enter` only. Safe because after the first Enter submits the field is empty so the 2nd is a no-op, but if the 1st was dropped the 2nd still submits. Shift/Cmd+Enter stay single-fire. In-process CGEvent (key code 36/0x24), re-checks AXIsProcessTrusted before retry. Commit fae3930.
**Guard:** Tunable named constants (doubleEnterBaseDelay/PerCharDelay/MaxDelay) with rationale comments; second fire gated to `key == .enter`.
---
**Date:** 2026-06-16T00:00:00Z
**Trigger:** Ethan task 2026-06-16 (long-press focus lock + robust double-Enter)
**Symptom:** (A) Wanted: focus a field, long-press record, look away while talking, have the transcript land back in the ORIGINAL field — but #785 frontmost-follow always pastes into wherever you end up.
**Root cause:** By design #785 re-resolves the target at delivery from the frontmost app; there was no way to pin delivery to the field you started in.
**Fix:** New FocusLockService (@MainActor). At record-start key-down, capture AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElement) + owning app. If the hotkey is held > 450ms (longPressThreshold) the capture is promoted to a lock; short press discards it (default path). While locked, ActiveWindowService suppresses the #785 follow. At delivery, re-activate the app (NSRunningApplication.activate) + AXUIElementSetAttributeValue(appElement, kAXFocusedUIElement, stored) before paste, then clear the lock. Wired in RecordingShortcutModeHandler (key-down capture+timer, key-up resolve, reset() teardown) and TranscriptionDelivery (restore before paste, clear after incl. non-paste outcomes). Commit 718a720.
**Guard:** Graceful fallback to default delivery when AX denied / app terminated / element stale (each logged). Reuses existing Accessibility grant (paste needs it anyway). reset()/deliver() clear the lock so it can't leak across sessions. Edge case: apps that don't expose a focused AX element simply never arm a lock.
---
**Date:** 2026-06-15T23:56:32Z
**Trigger:** Ethan task 2026-06-16 (issues #785/#784)
**Symptom:** VoiceInk pastes into the right app but applies the WRONG Mode's auto-send key (issue #785); also nil-resolution left a stale Mode active (issue #784)
**Root cause:** Active Mode was resolved ONLY at record-start from NSWorkspace.frontmostApplication; Ethan starts recording then switches apps, so the Mode never followed the real target app. nil branch had no else, retaining the prior Mode.
**Fix:** Added NSWorkspace.didActivateApplicationNotification observer in ActiveWindowService.start() (wired from VoiceInk.swift app init) that re-runs the same app-config->default->neutral resolution on every frontmost change, including mid-recording (recorder is .nonactivatingPanel so it doesn't steal frontmost). Added else { setActiveConfiguration(nil) } for the neutral fallback. Refactored shared logic into resolveAndApplyConfiguration.
**Commit:** 570a6fa
**Guard:** Thorough comments at start()/handleFrontmostAppActivation/resolveAndApplyConfiguration; ignores own bundle id + nil bundle id; [weak self] in observer + async hop to avoid retain cycle / actor violation
---
## 2026-10-25 — Codex selection attribution depends on the bundled CLI layout

The live `ChatGPT.app` Codex host (26.1021.31345 / 21828) retains
`com.openai.codex` but moved its executable from `Contents/Resources/codex` to
`Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex`. The old single-path
host check therefore classified its highlights as generic `app_selection` and
skipped all source-chat metadata. Commit `087732c1` recognizes both measured
layouts, requiring the expected bundle ID and a regular executable file rather
than trusting the app name or an executable directory.

The existing capture-time before/after identity check and optional title lookup
remain separate from selected text and delivery. Log candidates no longer call
the exact-ID/title API: even a lone remaining ID cannot prove its selected pane.
The stable-ID/title serializer remains available for a future read-only source
that actually binds a selection to its pane. Unknown, changing or over-cap
activity-log scope is now explicitly `task_scope="unknown"`, including the first
text capture before optional labels finish. Multiple candidates remain
`task_scope="multiple_visible_chats"`, never a guessed source pane. The current
bounded log sample retained seven active IDs while a complete sample retained
three: a bounded tail is not a complete visibility snapshot or proof of the
selected pane. Never infer source identity from quoted chat names, newest activity
or the receiving task. Commit `38920cfb` accepts only native activity-event lines,
excluding message/tool log echoes containing the same event name. No new
Accessibility query, clipboard operation or polling
was added. Native guards are `codexHostRecognitionAcceptsBothBundledCLILayouts`,
`unresolvedCodexScopeIsExplicitWithoutInventingASource` and the existing main/side
candidate and XML/title round-trip tests; physical selected-pane acceptance is
separate from source and fixture evidence.


## 2026-10-26 — Double Top owns one start-only chat-creation operation

- `NewChatRecordingCoordinator` snapshots the sole `VIPPNewChatRecordingHarness` preference and adopts an existing voice start ID; it never reuses the ordinary toggle as a second press or changes Primary/Next delivery ownership.
- Reserve a request UUID before invoking the native launcher so synchronous replies and duplicate requests cannot create another chat. Guard duplicate ready replies before starting asynchronous capture; retain bounded result tombstones beyond the wire freshness window.
- Pending native chat creation must join `AppDelegate`'s cooperative quit veto even before a recording reservation exists. Its busy state comes from the active operation, not the latest published result: a concurrent rejected request can otherwise hide real work.
- Attach the service to the app delegate only after all SwiftUI stored state has initialized, alongside the existing engine/menu-bar assignments.
- The final 18 focused tests on the Mini passed for the coordinator, quit veto and Primary/Next/HUD-only guards. The complete native unit run passed 810 tests in 30 suites. Final integrated/physical release acceptance is separate; do not infer installation or a native launcher receipt from these unit tests.

## 2026-10-26 — A refused quit must resume after the work finishes

The build-462 update received a cooperative quit while audio was active. The
recording then stopped and cleanup completed, but the app had returned
`terminateCancel` without retaining a retry. Waiting only for process exit could
therefore wait forever after all real work had ended. The earlier veto was not
evidence that the user was still recording minutes later.

Build 465 retains that quit intent and observes session membership, pending start
reservations, History retry IDs and pending new-chat creation. A coalesced next-main-
turn check reads the final state after `@Published` changes and retries ordinary
termination only when all owners are idle. The existing all-session guard runs
again at that boundary. No stop/cancel command, forced exit, capture reset,
transcript subscription or repeating timer is added. **I've finished** remains an
optional immediate retry. Cancelled start reservations must publish too, including
when no session card was ever added.

The final focused Mini action passed 33 tests across stop safety, new-chat
coordination and mandatory Primary/Next/HUD-only guards. It includes will-change
ordering, all owners clearing, a new start before the scheduled check, cancellation
of a scheduled check, and exactly one retry. Installed/physical acceptance remains
separate from these hosted tests.


## 2026-11-01 — Separate finish work, scheduling and presentation cost

- Build 476 numeric receipts measured ordinary paragraph/replacement/presentation work at roughly 0–4 ms, archive scope elapsed at 242–287 ms, and FIFO queue residence at 265–272 ms in three natural finishes. Queue residence includes predecessor/reset barriers and scheduling; it is not a CPU attribution. The isolated optimized reader measured about 47–48 ms repeated on the MacBook, so the full awaited interval cannot be called parsing time alone.
- Build 477 keeps numeric `scopeWorkMs` and `scopeWaitMs` separately. A byte scan of bounded UTF-8 log tails reduced the isolated repeated reader measurement to about 15 ms, preserving the old parser's native-prefix, CRLF, Unicode, activity-order and multiple-visible-chat semantics. No source text or IDs are added to timing logs; these local labels are presentation metadata, never delivery authority or speech-model context.
- A two-second live sample of build 476 found HistoryCardRow in 621 of 1,438 main-thread samples, repeatedly calling message/document/copyText for unchanged legacy entries. This proves competing History work, not the source of every measured finish gap. The new History MessageCache holds immutable source-value projections only (64 entries/8 MiB conservative byte budget); text, enhancement, recovery draft, status and selected version determine freshness. Oversized entries remain complete and uncached. All 56 focused tests passed on the Mini, including three cache reuse/invalidation/budget tests and complete History/Primary/Next guards.
- The zero-padding live Chrome fixture received Return before its paste event and submitted an empty value. Ethan then explicitly approved retaining a shorter paste-to-Send allowance: 150 ms replaces 220 ms; pre-paste 100 ms, three 10 ms key gaps and 30 ms Return hold were removed. A real 150 ms Chrome check received paste/input/Return in that order and submitted the full synthetic token. A busy-page attempt was refused when test-window focus changed; it is not a passed stress test. Generic Primary still owns no target/app classifier/readiness probe/retry.
- The build-476 full suite executed 796 tests but failed one source-inspection test with two old source-layout assumptions. Numeric timing statements broke exact adjacency/240-character checks. Replace those with the synchronous release-before-capture-end contract; do not erase the initial failed receipt or describe it as a runtime failure. The first 477 focused run also exposed an incorrect test expectation: CoreGraphics normalizes modifier-key events to flagsChanged, while V remains keyDown/keyUp.
- Evidence: private task artifacts `Documents/Codex/2026-11-01/agentflow-local-performance476/` and `agentflow-zero-padding477/`, native commits ea376a9c/6b72b011/eca5eb30/7c782eab. Signed installation and the final release-boundary suite are recorded separately after verification.


### Build 477 installation receipt

The ordinary Release for native commit `7c782eab29ed1a73d19245bf54da58d228be412e` was stable-signed on the Mini, transferred as a SHA-256-verified ZIP and installed after the real five-second notice and normal cooperative exit. Running CDHash: `17aaed2406e321012433031f327413840f722828`; executable SHA-256: `f3a91eb67579abd6792150bb68eb29a5e5e8bdd699a5415c88891ed60053ee22`; matching dSYM UUID: `73A463F1-D32C-340C-9367-6D12D97DB101`. Outer and whisper signing authorities and Automation/audio entitlements verify; base VoiceInk is unchanged. A verified build-476 rollback ZIP is retained.

The Fleet deletes a completed job's transient source tree. Use its retained per-file source manifest/receipt to validate a small source/entitlements snapshot before later signing; never point codesign at an already removed job path or borrow the cached test app. The shared Mini resign helper can also name an older release; inspect its actual target, then use an isolated release-specific `resign-local.sh` wrapper with the existing signing identity. The first 477 signing attempt correctly failed on missing entitlement input; no incomplete candidate was installed.

A two-second post-restart idle sample had no History projection stack, but its workload differs from the earlier active sample. This is not a measured whole-finish speedup or a comparable memory benchmark. New numeric finish receipts remain the way to measure natural use.

The final canonical Mini release gate passed **804 tests in 31 suites** for native commit `7c782eab29ed1a73d19245bf54da58d228be412e` and build 477, with no recorded issues. The 56-test focused pass and the earlier failed receipts remain retained; passing unit tests do not prove every live recipient or total finish latency.


## 2026-11-02 — Build 481: measure archive return, selection and typing-focus boundaries separately

**Verified:** A worker log emitted before return cannot distinguish time in logging, task completion/join, or the caller's MainActor continuation. Build 481 records monotonic worker queue/work/log/join and main-resume durations around the existing archive task. Selection diagnostics separately record queue, settle, read and pre-commit durations; typing-focus receipts record one outcome per existing bounded request. The retained trace allows only these metadata prefixes and excludes transcript/selection payloads. No provider request, focus rule, selection read, timer or delay was added; the previously approved 300 ms paste-to-Send setting remains unchanged. These measurements are diagnostics, not proof that the previously observed roughly one-second gap is fixed or was CPU work.

**Validation:** On Mini macOS 27.2 (26B123), the old History UI test could pass alone but repeatedly fail in the complete test run. Its synthetic event helper queued mouse-up and then sent that release again; macOS logged stuck gesture recognizers and the recovered-row raw-copy click left the previous clipboard value unchanged. Dispatching one down/up pair through AppKit's queue preserved the real click and exact text assertions. The final native source acb688ce153331e95a5cfc42ea1dbe7afc83e04a passed 25 focused tests and all 809 tests in 31 suites through canonical Xcode actions. Build 481 was installed using the unchanged stable signing requirement, after a delivered five-second warning and normal exit of build 480; PID 76648 and CDHash 50601e73b4328c89583725c0f1869908cf035c0f were verified. Official VoiceInk remained byte-identical. Fresh user highlighting, focus and finish traces are still required to diagnose the reported live failures.

Evidence: Documents/Codex/2026-11-02/agentflow-profile481/{test-history.json,review481.json,installed481.json,mini-focused.log,mini-full.log}.

## 2026-11-03 — Build 482: user-approved 400 ms paste-to-Send allowance

**Trigger:** Ethan reported another skipped Send with the 300 ms allowance and requested 400 ms.

**Verified change:** Primary delivery now waits 400 ms only when the current Mode requests automatic Send, after posting the ordinary system-focused paste. Paste-only delivery skips this allowance. No pre-paste padding, key-event hold, recipient classifier, focus rewrite, read-back or retry was added; the existing cancellation and newer-session checks still run after the wait. Both the dedicated keyboard-sequence test and the Primary route contract assert the same configured allowance.

**Validation:** The first focused run exposed a second contract assertion still expecting 300 ms; updating that expectation preserved all route assertions. Native commit b7730ed30bd7a3e60d1106ec2123bd0195b2d65c passed all 9 selected tests and the canonical 809-test, 31-suite release pass on the Mini. The universal build was signed with the existing local identity and installed only after the app's all-session guard deferred one normal quit and the prior process exited. Deep/strict signing, Automation and audio-input entitlements, the running build and official VoiceInk's unchanged executable were verified. Public source 1d8f7f98a988019c8c975e4b833c82de505f29cc has the same tested native files; its release is Developer ID signed and Apple-notarized.

**Limit:** Posting Return after 400 ms is not proof that every receiving app submitted. Fresh user acceptance remains necessary; this timing request does not resolve the separate observed archive-main-resume delay or selection/focus issues.

Evidence: Documents/Codex/2026-11-03/agentflow-send482/{review482.json,mini-focused.log,mini-full.log,release482.json,verified-local482.json,public-publish482.log}.

## 2026-11-05 — Reuse checksum-verified release signing tools

Release workflows invoke the signing host's versioned Sparkle copy at `~/.local/share/sparkle-tools/2.10.1/bin`, after comparing it with the freshly downloaded, checksum-verified SDK. Provision this directory during signing-host setup; a missing or mismatched copy blocks signing instead of invoking an unverified or disposable helper. Keep per-app Keychain accounts and public-key checks. Reusing identical tool bytes does not promise approval survives a tool upgrade or a changed key.


## 2026-11-08 — Paired Voice mute ownership and cooperative exit

Ethan requested the existing microphone-mute behavior on explicitly configured Agent Bridge Macs, including his M1, rather than a hardcoded device command. The new receiver lives inside Agent Flow and accepts a bounded ownership protocol over an owner-only Unix socket reached through the existing SSH pairing. Only Recorder hardware capture fans out; incoming requests never fan out again. Recipients validate their own configured `realtimeVoice.toggleMicrophoneMute` chord; the source's accepted local F20 policy is unchanged. A per-launch source identity, increasing sequence, session identity and expiring ownership prevent duplicates, late releases and overlap from issuing extra toggles. Renewal performs no ChatGPT state reads.

A paired recipient may have no local recording session while it still owns a mute. Its capture ownership and pending restoration must therefore block cooperative Quit/update, and outgoing SSH releases must remain registered through completion. A synchronized activity gate makes background request admission and final idle Quit mutually exclusive; event notifications wake the existing deferred quit rather than adding an idle poll. Crashes still lose ownership and are not safe grounds to toggle a later call.

Validation: build 491 compiled and all 74 expected focused cases passed in 11 suites through the Mini's canonical Xcode action, including existing local mute tests, the Next/Primary route and HUD-only guards, socket opt-in/exclusivity, ordering/expiry, recipient bindings and quit/admission/restoration cases. No installed app, keybinding, microphone, provider or Mode changed during this pass. This is not evidence of completed public signing, installation, remote Voice audibility, background letter-shortcut acceptance or end-to-end remote latency. The existing unreadable-state paired-toggle/manual-mute risk is retained explicitly.

Evidence: `Documents/Codex/2026-11-08/agentflow-cross-device-voice-mute/{focused-status.json,focused-xcode-focused.log,focused-selection.json,opus-reviewed-snapshot.json}`; configuration and limitations: `PAIRED_VOICE_MUTE.md`.


### 2026-11-08 — Public 491 installation and remote desktop context

The source-bound build 491 at `3884b86f` passed all 874 named release tests in 41 suites through canonical Xcode on the Mini, after the 74-case focused pass. Its downloaded universal Developer ID signed/notarized/stapled ZIP passed checksum, deep/strict signature and Gatekeeper checks. The same executable is running at `/Applications/AgentFlow.app` on the MacBook source and M1 recipient; Automation and audio-input entitlements, the original VoiceInk executable, microphone preference digests and keybindings were verified unchanged. Receiver opt-in and the explicitly requested source recipient were the only setup writes.

A remote SSH shell ran in macOS's Background bootstrap session: its normal quit returned zero but did not exit the idle desktop Agent Flow, and its NSWorkspace inventory could not see that app. A one-shot read-only update-readiness query run in `gui/501` returned the real PID and `ready=true`. Stop only the exact task-owned background installer and process-exit waiter before correcting context; never send an app signal or infer a busy capture from the shell result. After a fresh delivered five-second warning, the same bounded installer run once in the verified GUI domain performed normal quit, swap and background relaunch successfully. Remove the completed one-shot launch jobs; this is not a permanent login service.

The existing Agent Bridge endpoint rule reached the native recipient socket and returned `accessibilityMissing`; terminal SSH connectivity is not the running Agent Flow's Accessibility grant or a working remote Voice shortcut. Actual mute/restore, background letter-key acceptance and source-app-originated network permission remain separate live checks. A readiness response alone must never be reported as successful muting.


### 2026-11-08 — Enabled M1 Accessibility entry still rejected current signed app

The recipient's in-process status answered `accessibilityMissing` while Ethan reported its Accessibility switch was already on. A narrow read-only query of the exact Agent Flow Accessibility row confirmed `auth_value=2`, but its code requirement pinned certificate SHA-1 `7326ea1f9a4b24afdfbeff2ccd960f32b2bbebd7`. The current Developer ID app's leaf is `2e6da893e4fc55bf75ae2a740e1e4d55ffefb23e`; a corrected `codesign --verify --strict -R =<decoded stored requirement>` failed exit 3. This is a stale grant identity, not proof that the checkbox is off or that another app needs permission. No TCC write, reset or signer change was performed. Refresh only this app's native System Settings entry with the current installed app, then require its own readiness answer; do not weaken `AXIsProcessTrusted` or infer success from an enabled switch.

Natural recordings after the MacBook's 491 installation produced source-app acquire/renew/release replies through its configured sole M1 recipient, including ten acquisitions returning `shortcutFailed`. This proves the actual app-originated Agent Bridge SSH/socket route works for this pair, in addition to the terminal readiness probe. It does not prove the failed mute shortcut affected Voice, background letter-chord acceptance or remote audibility. Keep those live checks open until the recipient grant matches and the call behavior is observed.


### 2026-11-08 — M1 permission recovery and paired mute acceptance

Ethan refreshed the exact native Accessibility entry with the current installed Agent Flow. The running M1 receiver (same PID, no restart) then answered `ready`, and the new saved Developer ID requirement matched the installed app with `codesign` exit 0. A natural source recording produced acquire sequence 29 / release sequence 30 with `mutedUnverified` / `restoredUnverified`. Ethan explicitly confirmed “it works. It's muting it”, then reported that an already-muted Voice call is toggled. This accepts actual paired mute delivery but does not accept state preservation or independently establish restoration/audibility in every case.

The inherited coordinator already skips a readable muted control; its active-but-unreadable branch deliberately posts one toggle and one inverse. That fallback remains a known limitation, not a state query. Offline inspection of the exact installed ChatGPT 26.1103.41825/25679 bundle confirms that the app internally has microphone/output-muted snapshots and explicit boolean control intents; its exposed keyboard registry offers toggles. Internal renderer services are not a documented external integration API. Do not inject into or patch the app, weaken permissions, poll its tree, or infer current state from previously posted shortcuts to conceal that boundary.


### 2026-11-08 — State-aware desktop Voice control request submitted

The latest official desktop Voice documentation describes interactive controls and the Voice hotkey; the inspected app-server experimental schema's realtime start/closed messages identify sessions but do not expose current microphone/output mute state or setters for the desktop's existing call. The installed app internally has snapshots and explicit boolean control intents, while its registered microphone/output keyboard actions remain toggles. No supported external same-call state/control interface was established. This is a bounded finding, not proof that every private mechanism is absent, and internal renderer RPC is not a supported integration contract.

At Ethan's explicit conditional request, one sanitized text-only private feature request was accepted through the matching desktop client's `feedback/upload` route, classified `other`, with logs, screenshots, browser data and extra files excluded. The private correlation receipt is retained in the task's evidence folder, not published as a support ticket. Request current-call identity, reliable mute-state queries, idempotent microphone/output setters, applied-state acknowledgement and change events; preserve manual state and reject stale-call operations. No additional native release or fallback-policy change was made merely to imitate this missing state feed.

### 2026-11-14 — Plain composer mode also selects sent-message display

Read-only inspection of installed ChatGPT/Codex 26.1106.51428 / 26605 shows that user messages carry a local `plain` or `markdown` format. The sent-message renderer uses the recorded format, or falls back to `[desktop].composerPlainTextMode` when none is recorded. A plain message goes through a literal-text renderer rather than the Markdown/math renderer. Therefore the November 4 advice that Plain text mode only preserves the composing source while sent messages still render must not be assumed for this build. Changing the default also does not prove that an older message with a recorded plain format will change.

Agent Flow's current preview still serializes angular selection/screenshot markers inside Markdown backticks and emits styled math for eligible short inline timelines. A screenshot of a sent message with literal TeX and unstyled markers is consistent with the host's plain-message path; it does not establish that Agent Flow dropped its formatting. The saved composer setting was enabled during this investigation. Computer Use refused this host, so no switch, live paste, message edit or rendering repair was performed. Compare a fresh message's source and its host display mode before changing Agent Flow's serializer or promising that changing the composer default repairs both composition and sent rendering.

Evidence: `Documents/Codex/2026-11-14/agentflow-message-rendering/`; installed renderer modules `Oo9D`, `WB4T` and the user-message wrapper; `VoiceInk/Paste/AgentFlowPromptArchive.swift` marker and inline-timeline serialization.

Ethan then tested Plain text mode off and reported that the rich composer reformatted the incoming source before Send. The submitted message visibly contains escaped link parentheses/backticks and doubled math delimiters. Do not recommend turning the switch off as a proven repair: preserving literal composing and rendering sent messages are separate requirements. The first affected client version remains unestablished. One authorized text-only private product report requested independent controls (or correction of the coupling), with diagnostics and attachments excluded; this is feedback acceptance, not an upstream fix or a support ticket.

A later read-only comparison found a complete older client on the Mini: 26.1027.30824 / 22943. Its `user-message-bubble-ff0ee558e45c.js` always invokes the Markdown/math-capable `user-formatted-text-416edb36d8e6.js`, independently of the composer preference. Scanning every webview JavaScript entry in that archive found no later `codex-local-user-message-formats` store; the edit-composer path still reads `composerPlainTextMode`. The current 26.1106.51428 / 26605 wrapper adds the recorded per-message plain/Markdown format and composer-preference fallback. This establishes a client-code change between those versions, not its precise first release or rollout date. A preserved 26.928.20755 / 12246 renderer gives the same earlier separation and matches the saved archive entry. The public changelog has no matching desktop entry; its October 13 sent-prompt Markdown note is explicitly iOS, so it must not be used to date this desktop change. Evidence: `renderer-history.json` and `mini-older-renderer.json` in the same task evidence folder. No app, setting or process lifecycle was changed to inspect either client.

## VS Code selection locations

The previous companion transferred text only, even though VS Code had the exact range. Carry one snapshot of the editor text and its location through the same startup or live gesture reply and into the archived XML. Compare against the captured end after the transport limit so an agent can tell when text stops before the full highlight. Old companions and Accessibility fallbacks still supply text without claiming a location. A Git document and a dirty working buffer must not be treated as the on-disk text at the same path.

## 2026-11-17 — Embed interpretation guidance in linked prompt Markdown

The optional guidance in a linked full prompt interprets the recorded conversation's speech, typing, selections and screenshots. Read the local Context Interpretation.md source through the existing bounded regular-file reader, retain the skill reminder if the source is unavailable, and leave the pasted inline message and HTML timeline alone. Append to the checked original archive only once so repeated delivery does not duplicate the guidance.

## Codex queue recovery and recorder-start identity

Build 531 returned before copying its final Codex prompt. A copy action on an error notification did not place it on the clipboard. Keep the exact queued preview and archive link on the clipboard before enqueue, including a destination lookup failure. Distinguish chat identification from a rejected queue command in the notification.

On the installed Codex desktop, the focused ProseMirror composer is in a ComposerLayoutBody sibling of the Conversation scroll region. A genuine main composer can remain focused with another panel open. The host's first active event for an opened chat was recorded several seconds after dictation began, and the 10 MiB log rotated during use. Verify retained contiguous rotations and confirm only the original, unique candidate when the activity report is late.

The bundled Codex queue command already submits through `thread/queue/add`. The receiving chat's server wakes it immediately when that server owns the chat. A separate producer can persist the same prompt, but the desktop's private-stdio owner checks external writes every ten seconds in Codex 0.169.1. An actual recording took 9.1 seconds from archived prompt to chat item. The same producer reached its original chat in 0.238 seconds against a shared local server, with a second chat open and an isolated local model fixture. Preserve the one submission and clipboard copy. An unchecked resume can introduce another owner.

The Codex recorder label needs to size the mini panel and stacked cards as well as the text itself. A fixed caption width truncated the beginning and emoji of the chat name. Measure the whole status and title at the same font used to draw them, keep room beside the waveform and allow a separate wrapped row on narrow screens.

The recent-chat setting and the OpenAI spelling keyword list are independent. Turning off chat excerpts can leave keyword bias active. To investigate a suspected inserted word, compare the raw live draft, final transcript, enabled replacements and AI enhancement fields. Verify the effective keyword selection and static prompt separately. A matching keyword is evidence of a possible influence, not proof of the recognizer's reason. The OpenAI Vocabulary switch omits the live and completed-audio keyword fields together, including future additions. The live session acknowledgement logs counts only when its transcription configuration is present.

## 2026-11-22 — Re-enable capture-owned Voice speakers only after explicit consent

Ethan explicitly asked to turn automatic speaker muting back on during Agent Flow
recording. Build 533 still composed the speaker service with
`automaticControlEnabled=false`, from his 16 November instruction. Restore that
existing service at composition, preserving exact-call ownership, manual-state
checks, paired microphone owners and Recorder's actual hardware boundaries.

The same live call showed a separate microphone issue. On 22 November, build 533
PID 809 verified mute at 20:37:33 and 20:37:53, and restoration at 20:37:57. At
20:41:04, 20:44:04 and 20:44:29, it posted the configured shortcut to desktop PID
767 but the existing post-read still showed listening. No replacement build or
settings change had been installed during those failures. This proves the
observed unsuccessful transitions, not whether a later state change or a desktop
command-routing failure caused them. Never answer an observed listening state
with a blind retry or claim that enabling speakers repairs microphone dispatch.
The two native shortcut logs now include the exact call ID for correlation.
Capture start confirmation, pause, resume and gate closure also log the WAV
basename at the native hardware boundary. The OS timestamps these observations;
they are local evidence and do not prove delivery into the live Voice frontend.

The stable CLI schema includes `thread/realtime/appendText`, but that alone does
not attach an external client to the desktop-owned live Voice session. A
separate server, ordinary agent-turn message or durable queue cannot establish
that the speaking frontend received a capture event. Preserve the live call and
keep original-chat queuing disabled while identifying a supported shared path.

## 2026-11-25 — Startup554 installed and public-qualified

Source159fc2d9 was signed and installed through the existing all-session guard. Existing natural initial keyboard-focus requests measured127.994,167.958 and149.517ms versus the earlier uncontrolled553 samples941–1059ms; these are not button-to-first-character timings or proof that the border caused the earlier delay. Exact-source hosted45638933639 passed1093 named functions/56 suites, signing, notarization, staple, publication and download qualification. Independent public ZIP/feed/checksum/native verification passed, and the extracted app was removed without launch/install. Preserve the distinction between useful focus evidence, synthetic border lifecycle checks and physical/GPU/battery acceptance.

## 2026-11-25 — Explicit Play needs real tab attention

A retained bridge receipt selected an unrelated playing tab while the intended video was paused and Chrome displayed a non-video page. Explicit Play now includes previously viewed live video tabs and uses Chrome's actual lastAccessed ordering after the existing current-attention and remembered-pause priorities. The new two-tab regression fails on the previous public snapshot and passes with the focused correction. Automatic recording pause/resume, explicit Pause, ownership and rewind paths keep their existing policy. Keep approved snapshot deltas separate from unrelated uncommitted source work; file hashes identify the imported code. Updated extension files still need a permitted Chrome Reload before the existing worker can use them. Source tests and packaging do not prove actual playback or loaded-worker activation.


## 2026-11-30 — Recording input selection owns a capture, not the system route

The recorder input label must follow the device passed to the successful AUHAL start/switch, rather than rereading the OS default. Bind a menu action and its completion to the capture token and stable device UID; validate the UID on the serial hardware queue before reconfiguration. Preserve the existing open WAV, stream callback and paused gate. A failed or superseded selection cannot relabel a newer capture or save preferences. Keep the device-only observable separate from the high-frequency audio meter.

A successful live choice is temporary when priorities are enabled: keep the priority list and custom saved UID unchanged, and reset the override when the next capture begins. Otherwise save it through the existing custom-input preference. Do not send AudioDeviceChanged after the confirmed hardware switch just to publish that preference: the recorder interprets it as another AUHAL invalidation. Use the published device/mode fields. An older stop awaiting Voice restoration must not clear a successor recording’s override.

Actual native Mini/Notch fixtures exposed a clipped custom Menu label despite spare row space. Put the width on the native menu itself, retain its standard disclosure and protect the control from row compression. Preserve the previous compact Stop width when hiding the input selector during the real 600 ms tail. Isolated native state/preference/layout checks are separate from a physical live microphone-switch acceptance; never manufacture a user recording to obtain that proof.


## 2026-11-30 — Native menu fixtures and waveform observations need real display semantics

A standalone SwiftUI Menu painted on Mini but returned zero visible pixels in the hosted test. Mounting, layout and a yield alone did not fix it: a controlled native replay subsequently reproduced all three invisible labels under explicit Aqua/light appearance, while the same names passed under dark appearance. The borderless native menu inherited dark ink despite its white foregroundStyle on the permanently black recorder. Keep the input menu's colour scheme explicitly dark, as the existing enhancement popover does, without changing the app or system appearance. The test must cover both inherited appearances with the original visible-pixel assertion; preserve only synthetic PNGs in release diagnostics. The dark-appearance control and light-appearance failure are retained separately. The scoped dark-menu fix then passed all22 selected canonical functions and both appearance arguments, with eight retained frames inspected; no global appearance, recording or delivery behavior changed.

A waveform observer that skipped every second backing pixel could report a2.3529-recorder-point edge gap at0.85HUDscale on a1x display, while asserting a2-point bound. Sample every pixel rather than widening the existing geometry limits. The one-pixel regression builds an explicit sRGB bitmap and chooses its edge contrast after native colour conversion; raw byte gamma is not a portable contrast fixture. All46 focused functions passed with the original waveform bounds, then35 synthetic frames were retained and representative frames inspected. This changes test observation only; the installed waveform and recording path are unchanged. Full hosted qualification remains separate from the focused result.

## Public Bridge snapshots must retain complete mouse actions

The standalone public Bridge snapshot predated legacy commit `8f27e8e923ba7a97bded43e7fab94161d281c831`, which added the Agentic Mouse YouTube toggle. Migrating Chrome to the signed bundled host exposed the omission: connection and ordinary seek/volume controls worked while `com.ethansk.agenticmouse.youtube.click` had no native observer. Restore the narrow committed feature through native decoding, the worker and the page receiver; do not import unrelated private work. Verify both play and pause without seeking, duplicate/expiry rejection, and the exact native observer. A connected status alone is not feature parity. The fresh worker capability `agenticMouseYouTubeToggleV1` plus native `relayAgenticMouseYouTubeToggleV1` distinguish complete support. Extension reload alone cannot fix a missing native handler.

## 2026-12-03 — Keep browser discovery inside playback freshness

A valid explicit Play expired before any player message after a slow tab query.
Start independent tabs and last-focused-window reads together, retaining each
read's existing timeout and fallback. Resolve the adapter once for the immediate
healthy YouTube send; policy reads and reinjection retries still resolve afresh.
Keep the original 2500ms request deadline at the final send and in the page.
Do not extend expiry, replay uncertain effects or switch players to hide latency.

The actual-worker regression proves concurrent discovery, one adapter lookup, a
fresh 2400ms send and no expired player/attention effect. Full inert companion
contracts passed on the Mini. A single H Chat command then reached its correct
existing player at age26ms; already-playing confirms delivery, not paused-to-play
or new attention acceptance. Correlated request ID and age remain in bounded logs.

When personal source also contains unfinished receiver work, compose only the
reviewed delta onto the exact installed worker and preserve every other package
file. Do not ship unrelated private source merely to update this one route.

## Vocabulary sync preserves deletions across offline Macs

A Vocabulary count is independent of the Word Replacements count. Builds that still open Dictionary on Word Replacements can show an empty page with a populated vocabulary. Read the live dictionary through its actual SwiftData store before reconciling data. A fresh copy matters when the user is pruning a list during the work.

The standalone dictionary schema can add the Vocabulary replication model in the same store. A migration check against a private copy of an existing dictionary retained every term and applied a synthetic incoming term through the real receiver. Save the vocabulary changes and their revisions together so a replay is a no-op. Record a deletion when the word was present locally or already replicated, so a previously offline Mac cannot re-add its old copy. The compatibility probe carries no vocabulary. Require existing SSH host-key verification before sending text, even though the status-only Voice mute path historically uses Agent Bridge's permissive host-key policy.


## 2026-12-08 — Recording shortcut letter and listener proof

Ethan chose Control+Option+Shift+F for Primary recording, replacing his modifier-only Control+Option+Shift binding. This is a personal persisted shortcut change, not a change to factory defaults or generic paste/Return delivery. Keep physical-release one-trigger semantics for the two owned mouse producers. Secondary was briefly requested off, then that request was explicitly withdrawn before any write; preserve it until the user settles its separate choice. Modifier-only recording and the separate both-Command/both-Option typing chord are different paths.

Verify a configured shortcut through the actual successful monitor registration, not just plist bytes. The bounded registration notice reports key kind/code/modifiers, Primary mode and Secondary selection, without draft text. Safe event-routing fixtures use installSystemEventTap:false; constructing CGEvents there does not post them to the Mac or start capture. Runtime registration still needs the installed process's own notice, and physical use remains a separate acceptance check.


## 2026-12-08 — Keep the Next-route guard inside its callback

The first complete1234-function603 preflight passed the7 native recorder functions and1226 remainder functions, then failed one source-boundary fixture. Adding the bounded recording-shortcut registration notice legitimately moved the method suffix that fixture searched for. Bind the check to the next callback argument, `onPrimaryTypingFocus`, rather than a later method's opening. Keep the original cancellation-before-recordingStart assertion and all deferred Primary current-input exclusions. This is a test-only repair; the installed603 app inputs stay unchanged. The old suffix was reproduced missing locally before correction, and full canonical requalification remains required before Actions.


## 2026-12-08 — Paint the native outline fixture before its real context pulse

Hosted run48151498940 on the603 source failed only the real-clock context-lap fixture: its first Reduce Motion sample had zero lit edge pixels, then the later sample changed completely. The fixture created the0.6s pulse before its two native leaves mounted or painted, so setup was being counted inside the observation interval. Model context arriving on a ready recorder: mount the real leaves, require an actual painted baseline with a bounded test-only wait, then publish the pulse through observed state on the same mounted leaf. Keep the original real100ms/120ms checks, edge thresholds and still-hold duration. Do not add retries or waits to production capture, change system Reduce Motion, lengthen the user's animation or credit the failed hosted run as passed. This fixture correction does not establish an acoustic Voice result or alter installed603.


## 2026-12-08 — Observe a short native fade without an async test continuation

The fresh recorder-only preflight20261208-210337 still missed the entire220ms Mini fade: its asynchronous main-run-loop timer recorded a320.73ms gap, then found the panel already hidden. This was not a failed content-threshold observation. Its canonical action failed; the Fleet wrapper also failed missing later declared outputs. The returned native log/results were separately hash-verified without calling the wrapper passed.

Keep the test continuation on the stack while servicing AppKit's run loop for the existing one-second bound. Keep the real production animation, strict intermediate alpha and painted-content thresholds, followed by a real async yield for completion/reset. Focused20261208-211620 passed the7 native functions three times and all19 context functions; maximum observed successful Mini gaps were105.12ms,103.31ms and5.33ms. The uninstalled old Mini downward-removal control still failed with0 painted pixels against the327 half-content threshold at real intermediate alpha; restoring current production source passed again. This proves the guard remains sensitive, not that hosted scheduling can never miss a frame. All installed603 production inputs remain byte-identical to99e8c185. Full exact-source local and hosted qualification remain required.


## 2026-12-08 — Mount the History Copy fixture before its first native click

The complete1234-function local603 gate20261208-212343 passed all7 recorder functions and all but one of1227 remainder functions. One collapsed History plain-Copy assertion retained the prior clipboard. Its exact original row, key-window state and click cause were not recorded; do not attribute this to the installed Copy implementation or new Voice logic.

The fixture now yields for its existing150ms mounting allowance instead of nesting a run-loop wait, then performs the same single queued down/up and exact payload/expansion assertions. It seeds only synthetic text before the first Copy and compares Boolean payload matches so failure diagnostics cannot quote the worker's unrelated clipboard. Focused20261208-213909 passed all14 window functions three times with the new setup; the original setup also passed alone. Both reported inactive/non-key windows with successful Copy effects, which does not support a focus requirement for these synthetic clicks. This is better fixture setup and privacy, not a proved causal fix. A complete final-source gate remains required before another hosted trigger; installed603 production inputs stay unchanged.


## 2026-12-09 — Recover shortcut state without replaying commands

A lost keyboard event tap can miss the physical release of a recording letter. Reinstalling only the tap and deferred-modifier fields leaves the old `isDown` bit set, so a later physical press is suppressed. Reuse the existing interruption cleanup for invalid-port recovery as well as disabled-tap events; clear the full local shortcut state, suppress held-letter autorepeat, and balance only a recording press whose release was not observed. A fabricated utility release would execute a paste/retry/history command.

Tap recovery still belongs to the same binding owner: preserve already-recognized queued recording edges in order. Invalidate queued callbacks only when the monitor stops or its bindings are replaced, including the manager's later MainActor boundary. A consumed Next Track down separately owes at most one orphan release after loss; clear the active-cycle latch so the next real down consults the current owner. Preserve the source-tagged Mouse media bypass.

Canonical Xcode discovery and execution passed269 selected functions, including all parameter arguments, from production source8dc93545/build604. Disposable old-behavior controls reproduced five named failures before current source passed. These checks construct in-memory events without installing a system event tap or posting input. They establish recovery behavior, not the cause of an earlier unretained physical press: the correlated next live Primary press was accepted and produced PCM in about146ms. Installed runtime and physical acceptance must remain separate records.


## 2026-12-09 — Present a changed native test leaf before its timed capture

Hosted604 attempt48216130954 passed the7 recorder functions but failed the no-paste Reduce Motion lap: the first100ms sample matched the rainbow, then the next120ms sample differed by0.939. No lap frames or action result tree survived that failure. The original cause remains unproved; the unchanged old fixture also passed alone on the Mini.

The offscreen test host now explicitly lays out and displays its published pulse before the existing capture allowance, reusing the same native layout operation already used for snapshots. The600ms still duration,100/120ms samples and all pixel thresholds remain unchanged; production rendering is untouched. Three canonical focused runs passed all19 context functions and their parameters. Retain only the six real-clock lap PNGs through the existing failure artifact owner, emit sample times after measurement, and preserve any available failed-action result JSON with a60s extraction bound. Full exact-source and hosted qualification are still required.

The M1 local604 update also exposed a staging-context limit: its GUI Python installer could not read an NSIRD directory created from SSH, despite matching user and private permissions. Moving this task's own archive to the existing same-volume private user-temp fallback allowed the normal guarded swap. Both Macs run the exact same signed604 executable; the M1 preserved169 existing preference values and its foreground. Do not disable permissions or infer that a readable SSH path is readable by the GUI installer.


## 2026-12-09 — H Chat recording Start reuses the existing reserved owner

- Extend the existing NewChatRecording coordinator/service with a recording-only request instead of wrapping the ordinary Toggle Recorder command. The reserved overload remains start-only across asynchronous reset and concurrent Primary input. Adopt an existing voice start; never stop it or select a new chat for a recording-only request.
- Carry the caller’s original remaining deadline in the recording-only wire. A fresh IPC receipt time must not grant a new five-second action budget after recognition or verification. Legacy Double Top requests retain their existing schema and behavior; a read-only status request neither launches nor reserves.
- Publish actual recording/starting flags separately from a ready orchestration receipt. Capability/status proof and a signed build are not physical recording acceptance. Retain native and caller no-action qualification separately. The same pure reply codec keeps legacy Double Top fields exact and makes recording/starting mutually exclusive. Canonical Xcode26 selected functions passed on Mini (22 coordinator/codec cases plus4 Primary/streaming guards); live recording remains untested.


### 2026-12-10 — Follow-up review of direct Voice dispatch

Opus identified that uncertain native call metadata must not be treated as an ended call. The direct owner now re-reads only uncertain native identity up to three times with task yielding, with a 100 ms SQLite busy handler only when the actual database is locked. This is not AX exposure, state readback, timed UI settling or a repeated key post. An unsent inverse remains owned after uncertain metadata or a refused event post; a completed inverse clears its ownership once. Native replacement/ended-call checks still prevent restoring a different call.

All local and paired compositions now share that queued direct owner; the historical fixture initializer flag controls awaiting, not a different state-gated policy. Normal direct Sent outcomes dismiss the transient status display rather than showing a warning on every recording. Failure remains distinct and never claims verified microphone/speaker state. Focused fixtures include unknown-native recovery, no UI reads, duplicate/renewal/overlapping paired ownership, and both last-owner orderings. Execution and installed state must be recorded separately after the final source build; the initial eight-test source passed those tests but its overall qualification failed because eight individually selected Swift Testing methods were omitted by Xcode. The corrected selection must use the discovered method identifiers including parentheses and verify the exact executed set.


### 2026-12-10 — Qualify the direct policy without keeping its retired UI retry strategy

The installed direct-dispatch app passed 22 named isolated native tests and an ordinary universal Release assembly. Test-only follow-through retains hardware-event timing, native process/call guards, configured key bindings, paired wire/ledger/expiry, renewal/no-read and local/remote last-owner coverage. It updates prior state-preserving assertions to the explicitly requested direct policy and replaces the former AX desired-state retry-strategy fixture with controllable-gap tests against the actual queued direct composition. The old strategy's waits/readback acknowledgements are absent in production, so tests must not hang waiting for them or quietly reintroduce them to regain a green result. Git retains that historical implementation and its tests. New guards assert that dispatch never calls the UI reader and startup never arms its exposure helper.

Both existing MacBooks received the Developer ID-signed local606 through their normal idle/notice/cooperative replacement path, preserving their own shortcuts/preferences/routes and official VoiceInk. The primary Mac's separately requested short surf cues were selected through the unchanged custom-sound mechanism; the M1's sound choices were left alone. A native Computer Use helper failed to start after one reset, so no Claude Code UI receipt, live mute/audio acceptance or manual screenshot acceptance is claimed from that attempt. These limits remain separate from the exact full-target release qualification and installed native identity.

## 2026-12-10 — YouTube volume authority and optional Mouse receipts

The old volume receiver wrote `video.volume`, reported that property as success and explicitly refused paused players. The user reported an unchanged YouTube slider and an arrow-key step continuing from the previous player level. A fixture with separate player/DOM authority reproduces the mismatch; the scoped adapter uses the exact page player's setter/readback, retains paused/mute ownership and refuses unavailable/uncertain effects without a raw-property fallback. A separate red/green worker case proves that a stale cached PiP claim must not override the current paused video. Optional request IDs on the existing Mouse notifications and one paired result carry admitted versus confirmed outcomes; nil legacy senders remain supported. Echo UUID spelling and normalize only internal lookup keys. Packaging must include the new MAIN-world module; recovery for unrelated Play/Pause/seek must not gain an extra injection. See the companion's YOUTUBE_VOLUME.md and inert production fixtures. Actual browser UI/audio acceptance remains separate from those checks.


### 2026-12-10 — Recorder model selection keeps capture and future Mode settings separate

The recorder's provider logo shows `RecordingSession.transcriptionConfiguration.model`, through the shared recorder-state protocol, while capture or processing owns that frozen configuration. The chooser captures the effective Mode ID when opened and uses `ModeManager.selectTranscriptionModel` to update only model, compatible language and real-time preference in that exact Mode. Re-selecting its existing model is a no-op. The full Mode form and quick chooser share `ModeConfigDraft.selectTranscriptionModel`; output, shortcuts, auto-send and request guidance are untouched. A no-Mode default choice preserves any loaded model still used by older work.

Enumerate `TranscriptionModelManager.usableModels` once when opening the menu, then revalidate availability and Mode identity at selection. That enumeration checks Keychain availability and must not run on every waveform/UI refresh. The Mode editor warmup store is configured by the Mode views, so it cannot independently supply a recorder menu before Settings has opened. Reuse `ProviderBrandIcon` and `ProviderDescriptor` assets instead of another logo catalogue. Mini and notch obtain the same manager from their stack, with each mirrored panel observing the session.

At build610 the experimental Gemini Transcribe transport remained separate from the stable app; exposing existing provider choices did not qualify or enable that prototype. Build611 integrates that adapter into the picker for explicit selection. Agent Flow has no native model-settings MCP adapter at this boundary: its distributed update-readiness control is not a settings transport. The UI action uses the native Mode owner, which a future adapter should expose rather than adding a second settings store.

The quick chooser must present one immutable item containing Mode identity and the available models. A Boolean popover plus several separately written State values rendered an empty/default first opening in the native fixture even though the settings owner tests passed. The retained native test opens the real popover, selects its second row after another Mode becomes active, and verifies the original Mode changes while the global model stays intact. Native mini/notch render fixtures also need explicit bounds for GeometryReader-based notch content; a nonzero 1x1 snapshot is not visual coverage.

### 2026-12-10 — Distinguish Gemini service recovery from app qualification

Google documents HTTP503 as transient service overload/unavailability; a generic Gemini outage dashboard cannot establish that a specific Transcribe endpoint was healthy earlier. Retain raw per-attempt outcomes without automatic retries, check the first fresh connection separately, and replay the same failed WAV through live and completed-audio paths. Verify native URLSession/header behavior as well as a direct service client; a protocol-level success does not qualify the complete capture/delivery pipeline or sustained daily use. A short retest of this adapter's setup/accumulator passed eight live and four completed-audio requests, including four successful replays of the failed43.6-second clip, while the normal GPT selection stayed untouched.

Do not infer Live model availability solely from the REST model catalogue: the observed catalogue omitted `gemini-transcribe-live-1`, while both direct and native Live connections to it succeeded. Google release notes confirm these dedicated models launched10December2026; that timing alone does not prove launch load caused an incident.

### 2026-12-11 — Make the next-recording model confirmation visible after selection

A footer shown only before a selection did not answer whether changing models mid-recording changed the active capture. After a successful changed choice, keep the existing recorder popover open and show the user's wording, `Model will change next recording`. Keep the current-recording provider header frozen while the checkmark represents the saved future choice. A same-model reselect still dismisses normally; clear transient success state before revalidation so a failed or unavailable choice cannot retain an earlier confirmation. This local feedback must not replace a floating error or persistent quit warning.

The exact native implementation commit `83570391` and build612 passed 10 named focused tests through Xcode's normal test action, including the real first-opening menu interaction, after-selection rendering, captured Mode, frozen recording, and mandatory delivery/HUD guards. The after-selection preferred-model fixture visibly contains the confirmation. A separate ordinary arm64 Release build was Developer ID signed and installed through the cooperative all-session Quit path after the five-second notification. Build612 ran non-hidden with readiness true; deep/strict signing, matching symbols, Automation/audio entitlements and updater identity passed. All 205 protected preference digests stayed unchanged, including the user's newly selected Gemini Smart Mode; official VoiceInk was unchanged. The installed M4 chooser was closed during passive AX inspection, so do not describe the Mini fixture as an actual M4 click test.


## 2026-12-11 — Explicit failure Retry follows the currently selected speech model

Ethan asked whether retrying a saved failure uses the current model rather than
the model of the original recording: “It should if not”, to get around a failing
provider. History's existing file retry resolves its currently selected Mode at
the click, but the failure popup retained the original speech configuration.
Resolve the current configuration before the Retry click's first suspension and
pass that one value to both the new session and History row. A later model change
must not reinterpret the queued attempt. Preserve the original WAV/draft, capture
timing, exact Next destination/Mode, one-shot claim and mixed-input no-send rules.
This is an explicit user Retry; the automatic fallback within an already-frozen
recording still belongs to that recording's original configuration.

Source: `VoiceInkEngine.swift`; causal model-switch/three-route and existing
recovery/queue guards in `VoiceInkTests.swift`. Validation is recorded in the
owning task's retained receipt; no live provider request is implied by fixtures.

## 2026-12-11 — Match the actual release compiler before calling local preflight equivalent

The Mini's `/Applications/Xcode.app` was Xcode 26.4.1 / 17E202 while the hosted
workflow selected Xcode 26.3. The app's DT metadata and the Mini's installed
application metadata established the mismatch; an unversioned filename was not a
version check. This does not attribute any earlier hosted failure to that mismatch.
GitHub's current macOS 26 image provides 26.4.1 / 17E202, so use that supported
image and pin, with `verify-release-toolchain.py` reading the one workflow pin
and checking the real compiler before local or hosted release tests. Keep the
complete canonical test actions and all timing/pixel/coverage thresholds intact.
Wrong version, wrong build, unreadable reply and missing/ambiguous pins must fail
before native tests. This release-only change does not change installed native613
inputs or require another installation of its unchanged app code.

## 2026-12-11 — Public preflight includes the packaging fixture's real dependencies

Release run 48843590257 failed before native tests/publication because the new
compiler check was not copied into the isolated release-gate fixture. Native
preflight had passed 1,247 named functions, but did not run that Python packaging
fixture. The same five failures reproduced locally. Copy the helper and real
workflow pin into the fixture, and make its mock compiler answer `-version`
before its existing canonical-action behavior. All 11 packaging tests then passed,
including a mismatched-compiler case with no canonical action or receipt.

`scripts/preflight-public-release.sh` now owns the complete signing-free entry:
toolchain fixtures, packaging fixtures, then the unchanged canonical native gate.
Both the public packager and documented local preflight use it. Keep native-only
checks useful for a viable local install, but do not call them complete public
preflight. This test/tooling repair does not change the installed 613 binary.

## 2026-12-11 — Recording pause should wait only for relevant window information

Chrome's last-focused window lookup delayed a recording pause even with one
eligible player. The Bridge now reads the live tabs, keeps only a worker-local
Chrome window ID from focus events, and resolves ambiguous cold starts with
the bounded live lookup. Leaving Chrome retains its last window. Closing that
window invalidates it. Neither a tab nor playback ownership comes from the
window hint. Playing PiP, the music exemption, manual takeover and resuming
only the confirmed target remain independent.

Run tests/test-voiceink-auto-pause.mjs and tests/test-generic-video-background.mjs
from companions/youtube-bridge, including with TEST_EXTENSION_DIR pointing at
the assembled extension. The first test stalls the window API without sleeping.
It checks same-window tab changes and focus movement during discovery. The
second checks adapter read counts before music discovery and actual pause.
An extension file update needs a normal reload. Confirm the connected version
in the Bridge log before attributing live pause timing to it.

## 2026-12-12 — One voice recording across controls

- Bind Stop to the engine's start ID before presentation, through permission and device startup, and after a card appears. The idle-looking reservation and the materialized starting card are two phases of one capture. Only the accepted voice start is eligible. An undecided pending-result gesture is still distinct.
- A matching Stop waits for successful audio startup and uses the normal finish exactly once. Keep Escape, keyboard-only input and device loss separate. Refuse older commands on replacement and preserve both the startup identity and the active recording queue.
- A repeated Start may confirm the same live recording without any new capture. Correlate shortcut receipt, accepted Stop, audio tail and actual audio close separately. Missing physical-event evidence cannot establish a mouse failure. The native fixtures cover both directions, replacement and the recorded control's click area at three scales.

## 2026-12-15 — Surf motion and recording delivery tests

A window can remain attached to its hosting view after AppKit orders it out.
In a disposable window the original sidebar still had its tide animation
150 ms after hiding. Check visibility alongside occlusion, ancestor visibility
and Reduce Motion. After two real show/hide cycles, each shown window had
motion and each hidden window had neither a tide nor a turn. Check switching
while a turn is active and compare warm samples using the same seeded history.

The new-chat test in run 49422158462 failed its expected acceptance after
passing the full local release preflight. The original Python stand-in hid
whether a rejected request had ever reached the child. An invalid Python
environment reproduced this symptom in isolation, but the hosted logs do
not establish why that child failed. The fixture now captures the arguments
and JSON in the requested working directory for every valid and invalid
receipt. The real transport, exact receipt requirements and no-retry policy
stay in effect. — GPT-6.3 Astra

## 2026-12-15 — Surf comparison and floating recorder corners

The two surf renderers share a non-interactive host. Verify a switch by
clicking both segments and the visible expand and close controls, keeping a
search open underneath. In an isolated AppKit window a click near the edge
of the sidebar missed the original intrinsic-size icon. The 30 × 26 button
now takes the whole hit. Test white spray behind sidebar labels and the sun
behind empty states in both appearances. A presentation-layer movie shows
the ride but may omit emitter particles. — GPT-6.3 Astra

On the floating recorder, the window also contains an invisible envelope
for extra cards. Remember the live card width and context height, not the
frame of that window. Its default bottom edge is the physical screen edge,
so the upper corners have room to grow. Test dragging both grips and moving
the transcript in the real scaled host. The isolated 50%, 85% and 100% runs
kept a typed draft through resize, move and reshow. Check warnings both above
a low panel and below a panel moved near the menu bar. — GPT-6.3 Astra

## 2026-12-15 — Resizing at the live recorder border

The recorder's nonactivating panel includes clear margins and other cards.
Use AppKit cursors on the visible card edges. Install each tracking area when
making its view. An isolated window test found an empty tracking-area list
when setup depended on the first updateTrackingAreas call. The corrected
test exercised eight resize directions at three scales without changing the
key window. Check the bottom coordinate before dragging the lower grips,
then account for their movement and pixel rounding. The full startup test
should inspect displayIfNeeded itself, independent of the name or signature
of the following method. — GPT-6.3 Astra

## 2026-12-17 — Check the splash after the board has moved on

The short wake belongs under the back foot. Once water leaves the board,
keep its origin on the wave for the rest of that splash. In a rendered
AppKit lap, combining filled beads and their tapered streaks in one path
left hollow circles where the windings cancelled. Separate paths kept the
drops solid. Compare takeoff, landing, the last turn crossing the lap seam
and a change in mouse direction before the drops return. Keep matching
path elements through dry frames for Core Animation interpolation.

After steering in a visible window, inspect the whole layer tree immediately
after stopping. Resetting the four splash positions without disabling implicit
actions left four position animations in the previous renderer. With those
actions disabled the same check found none. — GPT-6.3 Astra

## 2026-12-18 — Keep processing visible alongside Won’t paste

A clipboard-only Stop can take as long to transcribe as a normal Stop. Both
the main recorder and a card moved into the stack used to let the red delivery
label replace all processing feedback. A retained completion showed that the
first job still copied its result successfully. Use that job’s live recording
state for progress, independently of its delivery choice and the new waveform.
Preserve provisional double presses, cancellation, the terminal red receipt and
per-card retry. The overlap regression in RecorderChatBannerTests exercises both
stack styles, the enhancement transition and cancellation without live capture.

## 2026-12-18 — Check the name under the icon and watch a complete wave

**Trigger.** The application menu said “Agent Flow”, but Finder still showed the
unspaced wrapper name. The installed English app had no localized display
name, and the German and Simplified Chinese resources still named the upstream app.

**Evidence.** A macOS bundle experiment varied the raw display name, bundle
name and localized names. Finder used “Agent Flow” only when the raw display
name matched the on-disk stem and a localized label was present. This refines
the September branding check. Keep the executable and wrapper paths, use the
localized labels in InfoPlist.xcstrings, and verify the generated app with
FileManager.displayName, the menu and the package checks.

**Motion.** Moving the spray as one picture made the crest look rigid. Inspect
a complete turn and a held pointer separately. The breaker now samples water
and foam paths on a common clock with a dry interval at particle wraparound.
The standalone rendered scene left zero animations after hiding. The playback
waveform needs each bar’s own position for hover. The distance to the first
bar alone made every bar move together.

## 2026-12-26 — Preserve voice detail across recorder widths

One measured spectrum per recorder tick drives every mirror. A 64 ms analysis
window peaks 16 ms behind the newest samples. A separate quiet check on the
last 32 ms lets the bars settle promptly. The fading colour is each band's
own recent peak. Reduce Motion drops just that layer. Keep the time-history
option independent and never add a display timer to the audio callback.

A 73 pt Retina slot fits 36 columns. At 432 pt the 216 measured bands all
fit. Verify both sides of pixel boundaries when resizing. The isolated Swift
probe retained 216 columns at both 540 and 541 pt, and at 648 and 649 pt on
1x and 2x displays. Compare rendered vowels, consonants and silence as well
as counts. Offscreen ImageRenderer timing does not measure the microphone
or the complete recorder window.

### 2026-12-27 — Primary recording feedback
Karabiner sends the Corsair and Razer Primary edges directly to the recording socket. A live socket can still reject a press. Only report a decoded down edge from the current socket generation on an eligible desktop, separate from the gesture reducer. Keep the input proof, capture ownership and recovery press independent. See PrimaryMouseInputTests for the closed-gate and fresh-press checks.
