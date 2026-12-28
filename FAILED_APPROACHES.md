# VoiceInk++ failed approaches and regression ledger

## 2026-12-28 — Shade the full sidebar for passing white spray

A list-wide fade left a visible rectangle over the moving wave, particularly below Settings. Keep any contrast treatment local to the labels. Only restore a separate sidebar backdrop if explicitly requested.

## 2026-12-22 — Rely on build flags or mode defaults for privacy

The signed distribution also defines `LOCAL_BUILD`, so selecting preferences for that flag put keys outside Keychain. Changing only starter modes would leave old configurations and retries able to supply unrelated context. Keep the credential store independent of build flags and remove collection at the source. Preserve old values on conflict or denied reads and verify every value before clearing it. See `7a95170c`, `ProviderKeychainTests` and `importedEmailCannotRestoreAmbientContext`.

## 2026-12-22 — Take a Codex window crop during a highlight

A drag could save a picture containing surrounding messages or entire rows even when the text read succeeded. The person selecting text did not realize pictures were being saved. The November approval is withdrawn. Preserve text formatting, allow manual screenshots and accept missing text when necessary. Reconsider automatic capture only after a clear advance warning about content, trigger, adjacent material, storage, retention and AI exposure, followed by new explicit approval. See f99f5461.

## 2026-12-20 — Infer Pause from a silent microphone

Both keyboard-only typing and Pause set `microphoneOff`. The voice-only capture check excludes paused sessions too. Using either flag for Codex focus would misclassify one of those states. Checking only when the text arrives also misses a Pause followed by a quick Resume. Keep the original gesture time through the empty triple-click and queued return paths. See `queuedAndLateCodexReturnsCannotCrossPauseAndResume` in febf2903.

## 2026-12-19 — Assume a stacked status badge leaves enough space for the time

In the first 284-point History render (e3b33117), moving Failed above a one-line date still left “19 Dec at…” in the available width. Even a successful entry could lose part of its time. Keep the duration intact and let the date wrap. Inspect both compact rows alongside the wide cards as in 038eb094.

## 2026-12-15 — Rely on the initial recorder bitmap alone to start timing the fade

The first full 624 preflight failed on the animated Mini panel. Its largest sampling gap was 106 ms. Replaying one delayed event outside the fade passed. In an isolated app under a short burst of 106 ms main-loop stalls, the original test saw only full opacity and zero. The same load with a bounded scheduling check before retirement captured the panel at 47.5% opacity. The burst proves a way to miss the required frame. It does not identify the work behind the first gap.

Keep the actual 220 ms production animation. Do not widen the accepted opacity range, retry a failed fade or move the setup wait past retirement. Reconsider immediate measurement only if the same loaded test reliably records the intermediate frame and validates its content.

## 2026-12-12 — Tie the duplicate Start window to a physical hold

An early up can remove the hold before another down arrives. A release-time duplicate check then accepts the second up if it lands outside the window. On the prior code a 0/3/28/133 ms replay produced an unwanted second activation for all nine source pairs. Keep the initiating down time across up, consume the companion's own up, and never extend the window on repeats. Do not add a minimum recording length or delay an intentional Stop.

## 2026-12-08 — Infer a History Copy defect from an unready or missed synthetic click

Full local603 gate20261208-212343 failed one collapsed plain-Copy assertion while the original setup subsequently passed the complete14-function window suite alone. The missed original click did not record row or native focus state. Its unrelated previous clipboard is not reproduction input and must never be logged by future failed comparisons. Keep the balanced single down/up and every exact content/independent-control assertion.

The revised fixture gives SwiftUI its real main-actor turn within the same150ms setup allowance and logs only row/activity/key-window/change-count metadata. All14 functions passed three canonical focused repetitions; original and revised successful controls were inactive/non-key, so adding activation or changing production Copy is unjustified. Reconsider a production repair only with an actual reproducible failed control path. Full-source release qualification is still separate.


## 2026-12-08 — Async observation of a220ms fade in an otherwise fresh test host

Recorder-only Mini preflight20261208-210337 failed one strict animated Mini argument after the native timer measured320.73ms without observation inside the220ms animation. All later samples saw the completed, hidden window. A timer on the native run loop did not itself guarantee a usable frame when its test had yielded through an async continuation. Keep the original failure and narrow this conclusion to observability; the work causing that gap is unproved.

Test-only synchronous run-loop observation retains real intermediate alpha/content, the original one-second bound and normal completion/cancel/reset after yielding. Focused20261208-211620 passed native7 three times and context19; an uninstalled old-Mini control still failed only the disappearing-content assertion before the restored source passed. Reconsider the async observer only with a measured observation interval compatible with the user's unchanged animation. Do not lengthen production animation, accept endpoints, remove the content assertion or present local passes as guaranteed hosted/acoustic acceptance.


### Repeating a Codex Voice toggle after a timer and two contrary labels

- Installed build 590 posted each channel three times in a single recording
  Start. Ethan saw mute, unmute, then mute. The first repeats followed the
  original posts by 1.03–1.05 seconds. A label can lag even when the toggle
  already applied, and a second press can undo it.
- Keep the existing bounded reads. Reconsider retries after a posted action
  only if the desktop integration has an idempotent directional setter or
  an acknowledgement that proves the prior action did not apply.


## 2026-12-07 — Blind repeated Enter can queue the same Codex draft more than once

Tested the installed Codex build 5307 submit and enqueue callbacks in isolation
with synthetic input and a controlled 140 ms preparation delay. Three ordinary
Enters 45 ms apart captured the same draft before it cleared and created three
distinct queue IDs. With fast preparation and a deliberately dropped first key,
the second key succeeded without a duplicate. The late-preparation case rejects
a fixed burst as a general reliability fix. Build 597 retains one Enter and no
Accessibility draft gate. Reconsider only with a reliable submission lock or
idempotency guarantee from the recipient before the second submission.

## 2026-12-07 — Make exact Codex draft readback a prerequisite for Primary Send

The 911ac391 foreground Codex exception in build 596 replaced Primary Enter
with an accessibility-verified Send or Queue action. On two real deliveries,
paste succeeded but the verification gate rejected the draft before it looked
up Send. The archived matcher also rejects correct pastes into existing
non-owned drafts and matching content with differing line-break representation.

Keep Primary on its established current-input delivery. Reconsider an
app-specific submission gate only on an explicitly scoped route with an
authoritative, stable composer identity and supported draft/submission signal
that handles ordinary existing drafts and distinguishes insertion, dispatch,
and acceptance. An uncertain readback is no basis for a second submission.

## 2026-12-02 — Comparing the whole Bridge snapshot with the private import list

Hosted 581 run 46908005715 stopped at the portable companion test. The
manifest listed six public-owned package files in addition to the private
import set. All imported hashes matched, and the strict import selector
correctly omitted the public build script, artwork, and generated resources.
The mismatch came from comparing the two sets directly.

The repaired guard verifies the exact union of the strict import set and six
named public package files. Only imported files can be copied from the private
checkout. The guard requires every snapshot hash, rejects unsupported imports,
and reproduces a failure when a public menu asset is altered. The tested and
installed 581 app is a distinct result from the failed publication attempt.

## 2026-11-28 — Readable snapshots are not atomic Voice ownership

Ethan explicitly superseded the November24 blind-toggle/reader-OFF recording policy with state preservation. Build572 revisits bounded existing-label reads without enabling exposure writes, polling, AXPress or pointer/focus changes. This is not proof that the earlier background-tree failures disappeared. The October9 refusal-only regression and November15 unreadable/deadline evidence below remain negative runtime evidence: an unknown channel is skipped and can prevent suppression or restoration. All151 focused functions passed and572 is installed, but natural audio acceptance is unverified.

Do not count a successful shortcut dispatch, stale150ms readback or one readable snapshot as applied audio or external-change provenance. The retired150ms post-read was removed; an old source test that required its sleep was corrected without relaxing any UI-mutation prohibition. A later visible unmute relinquishes the channel; an unreadable Stop discards its attempt without an inverse and can leave Voice muted for explicit restoration. Stronger same-call/manual-override guarantees require an authoritative state/change feed or agreed shared ownership. Never reintroduce a blind unknown-state fallback or report the snapshot implementation as atomic. A one-shot unknown-state fallback drafted after the natural 572 incident (19:01:33 Start posted one unverified microphone toggle; 19:01:36 Stop found the state unknown and posted no restore) was withdrawn before any build, push or install. Ethan instead requested bounded retries: build-573 source re-reads unknown state up to ten times within 5 s and posts only for a fresh mismatch after earlier posts have settled. Its source is not yet compiled or accepted in natural use. Current bounded policy: .agents/skills/learnings/references/codex-voice-accessibility.md; exact native/test source9c8338ed/e4b193de and receipts under ~/.codex/repair-notes/agent-flow/2026-11-28-voice-state-hold/.

## 2026-11-27 — Sleeping before the first explicit SwiftUI fixture layout — REJECTED

Hosted8f5b99dc/run46074119666 Passed all7native fade functions and10Python release guards, then failed only one of the1114remaining functions: the Mini clipboard-only retired-card on/off image comparison differed by0pixels versus the unchanged>80requirement. Retained logs identify the variant, but original bitmap pairs were not configured. The unchanged test then Passed alone on Mini/all4variants; no exact original paint cause or production defect is established.

Its first explicit layout was inside the on-capture after350ms. The asynchronous outline task is tied to a mounted SwiftUI leaf, so elapsed sleep before layout is not readiness proof. Test-onlye5dbdc53 materializes the real host/panel before the same yield and each capture. It retains350/100ms, both layouts/reasons, dynamic master-off and>80pixels, while recording bounded preference/time/pixel metadata and8paired synthetic frames after measurement. All19context/outline functions,2parameter arguments and4retired variants Passed on Mini; all4artifact hashes, process/lock cleanup and8images were verified. Reconsider implicit first-layout readiness only with actual mounted-tree/frame evidence on supported hosted toolchains; never add padding, lower the pixel guard or modify native app tuning to hide this failure. Follow-through: exact-source012131ff/run46078544281 Passed the full1121-function/57-suite hosted gate, all strict native/context/motion guards, signing/notarization/publication and download. Independent public570 archive/feed/signature/notary/source verification and disposable cleanup also Passed. This qualification does not retroactively prove the original missing paint state.


## 2026-11-27 — Assuming target selection filters Xcode enumeration — REJECTED

Public570/source5535e366 rejected its catalogue after both canonical actions had passed their exit/summary guards; no catalogue artifact was retained. Manual-only hosted46071037562 captured1124 entries despite `-only-testing:VoiceInkTests`: all1121 selected unit IDs matched the passing Mini catalogue, with3 additional entries from the scheme's separate VoiceInkUITests target. The unchanged5535 checker reproduced its exact rejection on these bytes. Do not infer a native fade failure or recover the lost original catalogue by assertion.

Source92b72985 derives known test-target namespaces from the actual owning scheme, accounts for the selected complete unit target and reports sibling entries separately. Sibling catalogue entries must never substitute for missing unit results; unknown/malformed targets, duplicates, skipped/failed arguments and failed canonical actions still reject qualification. All10 focused accounting/signing functions Passed on Mini, and the actual hosted catalogue reconciled with the complete prior1121-result receipt. This is not another native execution or hosted/public success. Retain the explicit test diagnostic artifact allowlist on future failures; never include signing credentials or a whole temporary directory. Reconsider a selected-target-only catalogue assumption only with actual output from every supported hosted toolchain; keep the same complete-unit coverage requirements.


## 2026-11-27 — Treating a bounded sampler as immunity to shared-host scheduling gaps — REJECTED

Hosted269987df/run46052553825 still missed standalone native interpolation and both real animated layouts despite explicit motion policies, asynchronous yielding and same-callback pixel capture. It executed1121functions/57suites and failed3observations in2functions, with measured maximum gaps223.95/175.07/518.30ms during a220ms fade; both real windows were already finished/hidden. No content-threshold assertion failed in that attempt. The underlying workload causing those gaps remains unproved. Do not infer a new capture defect or repeatedly rerun the unchanged full gate.

Test-only7a78bd88 separates the recorder UI suite into its own fresh canonical app host, then runs the disjoint remainder. Independent Xcode discovery must exactly equal the union of both named result sets; omitted/duplicate/disabled/failed tests and skipped/missing recorder arguments cannot pass. Both canonical exit statuses remain mandatory, and there is no unfiltered direct fallback. All1121functions/57suites and4style-motion cases Passed on Mini with distinct app PIDs,9accounting/signing functions and verified artifacts/cleanup. Fully hosted qualification remains pending. Reconsider the combined host only with a measured scheduling bound compatible with the same unchanged strict frame/content checks; never lengthen the user's fade or accept endpoints to satisfy CI.

## 2026-11-27 — A fading native window does not prove the recorder card remains visible

The standalone AppKit interpolation fixture passed while the real Mini stack's final downward removal made every pixel transparent before the window finished fading. Native test-only440f3b70 captured a completely transparent Mini mid-fade frame; Notch retained its content. Build570/e6002821 preserves the final Mini card in place with opacity removal and keeps immediate startup insertion and non-final stack movement separate. All36 focused canonical native functions passed, including real-stack cases and existing capture/delivery safeguards. Reconsider moving the final card only with actual hosted-stack frames proving it remains visibly painted through the native fade, not window alpha alone.

The first real-stack fixture's alpha>0.5 count also falsely rejected the intentionally fading Notch. Its retained image still had13,122 nontransparent pixels versus13,126 initially. Count nontransparent content separately from its fade opacity; e6002821 uses alpha>0.01 and retains strict intermediate window-alpha and final-hide checks. Do not claim Notch was broken from the first threshold failure.

The second hosted569 gate failed an extra immediate second-animation interpolation assertion, while its original first interpolation passed. No actual second alpha/time was captured, so its exact scheduling mechanism remains unproved. The build570 fixture gives native cancellation its own fresh, observed in-flight animation, retaining completion/reset and stale-completion protections instead of rerunning the unchanged full gate or altering production timing.

Public570 run46037535566 then exposed a separate fixture setup error: both new real-stack cases demanded an intermediate animated frame while calling managers that inherit system Reduce Motion. A fresh hosted AppKit probe46041125843 reports Reduce Motion=true; M5 reports false. The production immediate-hide policy is intentional. Parameterize both motion policies explicitly through the same native dismissal and real hosted stacks; always retain animated alpha/content checks as well as immediate-hide/reset/mouse checks. Never change Ethan’s accessibility settings or lengthen the app fade to satisfy this fixture. The exact failed VM preference was not logged; future hosted runs now log it and preserve bounded sample diagnostics. Corrected sourcef3c55f61 passed all36 selected canonical functions, including all4 style/motion cases; full hosted qualification remains pending.

The next hosted570 retry46042426785/source4e96b036 still failed the original strict interpolation function and both explicitly animated real-stack cases:5 issues among1121 functions/57 suites. The bounded log showed panels visible at alpha0 after1.02s, with completion still queued. Explicit motion arguments were therefore insufficient. Isolated hosted probe46046391481 observed real interpolation in all8 plain-AppKit cases with original/false system motion settings and run-loop/flush/async strategies; synchronous observation held the MainActor completion until an actual yield, whereas async observation completed before the final yield. This does not establish the full-suite scheduling cause. The async observer later measured154.9ms between resumed samples in a full Mini run, while a native timer alone measured211.3ms in focus. A0pixel image taken after completion/hidden state is not evidence of disappearing midfade content. Source6ebcb149 materializes the synthetic retirement layout first and captures content within the same native callback that satisfies the strict alpha band; the original1s bound, intermediate-alpha/content and completion/cancel/reset requirements remain. All1121 functions/57 suites and all4 style/motion cases Passed on Mini. An uninstalled control3fe6d748 restored only the old Mini transition and failed only content0 versus655 at genuinely intermediate alpha, proving the corrected fixture still detects the production defect. The measured layout flush itself was below1ms, so do not claim it accounts for the earlier whole sampling gap. Full hosted/public qualification remains pending. Do not lengthen the app fade or accept alpha endpoints.

## 2026-11-27 — Delivering a synthetic mouse release twice — REJECTED

A full native run on4a8424d9 passed all fade functions but missed one first post-resize paused Stop edge click at0.5scale; later cumulative expectations repeated that missing count. The unchanged fixture Passed alone, so its exact miss and the user's older physical Stop cause remain unproved. Its helper both posted a mouse-up and sent the same event directly while nesting run-loop waits. Test-only2b73d1e7 keeps one posted release and uses actual UI actor yields with the same150/50/100ms budgets. Per-click delta diagnostics retain exact final action totals and every scale/state/offset/resize/gap/Cancel/key-window guard. The focused before/after cases and final6ebcb149 full target Passed. Reconsider double delivery only with a concrete AppKit contract requiring two distinct events; never change live input handling based solely on this fixture miss.

## 2026-11-27 — One asynchronous sample inside a short native fade — REJECTED

Public569 run46024518582 executed1119 functions/57 suites and failed only the real Mini/Notch fade fixture's intermediate-alpha assertion after Task.sleep(80ms), inside an unchanged220ms animation. The old log did not record actual sample elapsed time or alphas, so the exact scheduling cause and any installed fade defect are not established. A resumed task is not guaranteed to run at80ms. Test-only478853e4 services AppKit's run loop while observing both panels for real visible alpha strictly between0 and1; endpoints cannot pass. It also proves the second fade has begun before cancellation and retains completion/reset/stale-completion assertions, with failure diagnostics. All12 selected native functions Passed through the canonical Mini action. The copied post-test wrapper separately rejected stale unrelated expected names; returned named results, canonical TEST SUCCEEDED, artifact hashes and cleanup were independently verified. The full hosted retry46029755289 then failed only the newly added second-animation/pre-cancel interpolation assertion at line102; the first actual interpolation assertion passed. No second-sample state diagnostics were recorded, so this does not prove why it failed. Further fixture/production assessment and public qualification are handed to Ethan’s requested failure-investigation chat; the run-loop sampling change is not claimed fully qualified. No production timing, wait or animation code changed. Reconsider a single asynchronous midpoint sample only with a proven isolated scheduling/time budget; never lengthen the user's fade or accept endpoints merely to pass.

## 2026-11-27 — Collapsing a fallback realtime HUD inline in the engine — REJECTED

The first568 candidatece131a81 correctly surfaced the asynchronous handshake failure, but duplicated session.showsRealtimeTranscriptHUD=false in VoiceInkEngine. The unchanged startupAudioAccountingAndFallbackHUDRemainHonest guard rejected that branch among67 executed native functions.734fbf39 keeps the sole assignment in RealtimeTranscriptionStartup via an explicitly extracted display helper; new background failures share it without cancelling the file-finalization owner. All68 final focused cases passed with the old guard intact. This was a caught source-boundary issue, not an installed user failure. Reconsider another owner only with a deliberate policy change and evidence that synchronous/late failures cannot diverge; do not relax the single-owner assertion to accommodate duplication.


## 2026-11-26 — Cancelling a completion fade only in the ordinary idle-card Start branch — REJECTED

The first566 implementation kept the black bar visible for220ms and cancelled its old completion when the unreserved idle-card branch started again. Source tracing then showed reserved hardware/typing Starts commit directly through engine.toggleRecord and the common startup flush, bypassing that branch. The old fade could therefore still hide the new capture's controls. This is a verified source-boundary defect, not a claimed live recording failure. The new reserved-start structural regression rejects that prior source; b03197d4 validates/cancels the exact accepted Start before the flush's first suspension, alongside the still-needed ordinary idle-card guard. All73 focused native functions passed, including real window fade/cancel behavior. Reconsider a narrower hook only after proving every supported accepted-Start entry passes through it; never add a start delay or retain a real session to keep decoration alive.

## Sampling a short hold after redundant capture work — 2026-11-26

10December follow-through: the same outline function also failed603/604/607 hosted
runs after local passing gates. A single green local retry did not establish a
causal fix. The latest correction primes the changed render, freezes both samples
before pixel analysis and retains the original timing/thresholds; six fixed local
actions plus the full local and hosted gates passed. Reconsider timed analysis or
a later sample only with measured rendering/capture work that fits the unchanged
hold; never retry until green or count local success as hosted acceptance.

Do not stack fixed waits, extra snapshots and PNG export before testing a short real-time animation hold. Hosted561 run45840939899 failed its late Reduce Motion sample after the hold was shortened to0.6s; all other1,103 functions passed. The exact capture elapsed time was not logged, so scheduling/serialization attribution remains bounded. Reconsider a later sample only with a measured time budget that fits the current hold. Test-only e5d91fb1 keeps the real120ms stillness and expiry checks, removes redundant timed work, samples earlier and reports actual capture elapsed time; its named Mini rerun passed. This is test-fixture evidence, not a reason to lengthen the user's accepted animation or weaken pixel thresholds.

## 2026-11-26 — Treating feathered coverage as an unfeathered clock or moving spark attenuation as ink loss — REJECTED

The first continuous-fill focus on1fd00a69 passed59 of60 named functions, including actual native colour/shape frames and the two repaired boundary checks. The remaining pure paint fixture rejected tiny early changes in a soft edge while the white spark moved, and required full coverage to start/end at the exact head/tail constants. Actual uninterrupted whole-colour coverage was0.670–1.936s, longer than the requested minimum. Test-onlyc8ee5e07 tracks whether fully opaque ink ever exposes rainbow again before exit, retains continuous full-colour coverage for at least1s across the entire nominal hold, and still requires partial entrance/exit. Native pixel thresholds were not lowered. Reconsider exact hard edge timings or monotonic partial attenuation only if the design deliberately removes feathers and the moving spark; never treat an invalid fixture assumption as a reason to remove the requested entrance/exit.

## 2026-11-26 — Replaying separate coloured laps for a continuous context acknowledgement — REJECTED

Build557/558/559 replayed the original one-second growing arc twice. Native shape/count checks passed, but Ethan observed blue, rainbow, then blue and explicitly rejected that result. His clarified intent is one animated fill of the whole stroke, at least one uninterrupted second entirely blue/magenta with motion, then an animated return to rainbow. Do not preserve the modulo reset or treat a loop-count assertion as design acceptance. Reconsider separate laps only if Ethan explicitly requests a rainbow gap between independent signals; preserve the thin stroke, entrance/exit, underlying phase, accessibility and off switch.

## 2026-11-26 — Calling fifty-percent faster braking a small difference — REJECTED

The earlier typing/speech controller used3/s braking against2/s response. Ethan reported that it still slowed too fast and asked for nearly the same rate. Native927ac9bb uses a five-percent difference and links retained-charge decay to half the braking rate to preserve resumed momentum. Reconsider the old coefficient only with an explicit changed feel preference or new comparable evidence, not because its historical tests passed. Keep200ms quiet debounce,800ms continuation, gains, shared code and phase continuity.

## 2026-11-25 — Using visual braking debounce as the stored-charge deadline — REJECTED

The first uninstalled555 draftda4e6c9b used200ms for both visual braking and retained charge. Fast10cps checks passed, but slower continuous3cps typing would lose charge between every key and plateau below1x. Sourceee47ab5d separates the existing800ms charge-retention allowance from200ms visible braking; a new1000-key3cps guard exceeds250x while the fast chain still exceeds780x. All51 focused native functions passed. The signedda4 candidate was never installed. Reconsider combining those deadlines only with explicit behavior approval and both slower/faster continuous-chain guards preserving the accepted uncapped build-up.

## 2026-11-25 — Starting a deferred SwiftUI leaf from an empty Group — REJECTED

The first554 candidate504d0626 put an asynchronous mounting task on a Group whose conditional Canvas was initially absent. Controlled leaf previews passed because their explicit frame override bypassed mounting, but actual Mini/Notch on/off image checks found no border:16 edge expectations failed in one of48 named functions. Do not weaken those checks or treat a preview as lifecycle proof.980c2221 uses a persistent transparent leaf to own the same cancellable task, and all48 functions then passed with unchanged pixel thresholds and fixture waits. Reconsider an initially empty wrapper only with an actual native host proving its task starts and both real card styles paint after mounting.


## 2026-11-25 — Using a context pulse's mask phase as the rainbow colour phase — REJECTED

Charging exposed a previously implicit assumption that both positions were the same. In361e5705 the live rainbow used text-driven phase, while the pulse painter still produced every underlying colour from the old clock, even at zero pulse strength. Reverse loading could also separate these clocks. This is source-proven; no pre-fix physical screen episode was claimed. Source8590c2b5 passes the actual background position separately and keeps the live mask frame through loading. Native initial-frame equality in both branches and independent paint assertions now protect this boundary;36 functions passed, then38 after the gentler velocity update. Retain those frame-identity checks when changing either clock. Reconsider a single position only if all consumers provably use the same phase for the whole pulse lifetime.


## 2026-11-25 — Requiring arbitrary high-speed animation snapshots to differ — REJECTED

Hosted550 had one failed processing image expectation among1079 functions/55 suites. Its filtered output did not retain the reduced-motion branch or changed-pixel count; do not attribute that observed failure specifically to aliasing or claim a production rendering defect. Independently, the fixture's assumption was invalid: at an intentionally uncapped speed, two wall-clock samples can land on the same colour after multiple complete laps. Source46dee6de uses exact frame times in the actual decorative leaf for the native pixel check, without lowering thresholds, skipping static motion/interior assertions or capping speed. Every real card still uses TimelineView's date, and independent derivatives/session-lifecycle guards remain. Reconsider a wall-clock visual-difference requirement only with a phase-aware sampling contract that cannot confuse complete laps with stopped animation and a native host whose repaint behavior is controlled.

## 2026-11-25 — Accepting a standalone native-preview speedup as a recorder improvement — REJECTED

A three-window prototype suggested a persistent TextKit2 preview was faster than SwiftUI Text at75k characters. Actual optimized full-card ABBA comparison at1ed79cc7 rejected that result: native speech p95 intervals were168.97/169.38ms versus125.09/124.16ms for the original preview; typed intervals were essentially unchanged. These include scheduled cadence and host layout, not GPU frame times. The rewrite was briefly installed in549 before this proof;550 sourcefe06ffb6 removes it, and the public549 run was cancelled before publication. Preserve the bounded shared numeric geometry/editor cache, not the rejected native rewrite. Reconsider only with equivalent full-card scrolling, focus, colour, typing and layout behavior plus repeatable controlled whole-card benefit at the actual long-draft workload; a standalone component win is insufficient.

## 2026-11-25 — TextKit flags as a cure for long-paragraph measurement — REJECTED

The production height helper still shaped a full prose paragraph despite its220pt return cap. A finite native comparison found no material benefit from allowsNonContiguousLayout. Replacing boundingRect/usedRect with ensureLayout plus firstUnlaidCharacterIndex also did not improve the measured cost and returned205pt instead of the required220pt overflow height. Do not substitute those flags/queries for exact measurement reuse or silently change clipping geometry. Reconsider only with equivalent geometry across the supported widths/text shapes and isolated native measurements showing an actual improvement. Source b65b495a uses a bounded invalidated per-session numeric cache instead.


## 2026-11-24 — Keeping the old minimum frame outside a one-line version label — REJECTED

The uninstalled initial546 layout at98c42107 combined the correct version/build
text but retained the old28pt minimum frame outside fixedSize. The real compact
Mini render clipped the final digit beneath Stop. Source958714b3 moves fixedSize
outside that frame;13 affected native cases passed, and compact Mini/expanded
Notch renders show the complete identifier separate from Stop. Keep the full
identifier’s reported width; do not accept text correctness alone as proof of
visible layout. Reconsider a narrower slot only with actual nonoverlapping
rendered glyphs and control hit regions at the supported HUD sizes.


## 2026-11-24 — Treating queued synthetic wheel routing as a reliable full-suite fix — REJECTED

The owned public window-associated wheel, normal AppKit queue and verified
`NSApp.currentEvent` passed 237 selected cases and the first hosted build 545
full run's scroll assertion. A second hosted full run at `ab4a207f` nevertheless
failed its actual scroll-offset assertion once among 1,061 functions, with the
five repaired timing functions passing. That evidence rejects accepting queue
identity alone as a stable application-level synthetic wheel route; it does not
establish a production scrolling defect or the underlying AppKit cause.

The next bounded fixture check invokes the real hit-tested
`RecorderPanelDragView.scrollWheel(with:)` override using that same owned queued
event. It must still move the actual enclosing native scroll view, preserve
click/drag/nonactivation assertions and pass the complete hosted gate. It must
not call the scroll view directly, set the expected offset itself, retry a wheel
or skip the failing scale. Reconsider an application-level injected-wheel claim
only with repeatable full-suite evidence or an identified native routing cause;
physical input acceptance remains separate.

## 2026-11-24 — Counting scheduler yields as a test completion deadline — REJECTED

In the 1,061-function hosted build 545 suite, two Voice spacing fixtures exhausted
10,000 `Task.yield` attempts in 22–24 ms before required actor work completed.
Other positive completion assertions raced fixed 40/80 ms sleeps, and a simulated
60 ms typing window expired during a 405 ms scheduling gap. Passing alone did not
make those assumptions valid under the release workload. Do not lengthen product
timers or weaken route, ownership, post-count or final-state assertions to fix
this test scheduling problem.

Use an elapsed monotonic deadline with a cancellable suspension between false
observations, or hold genuine preparation with an explicit gate. Source
`3970fe7d` passed all 237 selected named functions with those test-only changes.
Reconsider a fixed-duration positive wait only when elapsed time itself is the
behavior under test and the fixture controls the relevant clock; keep negative
timer/cancellation checks and the exact-source full public gate.

## 2026-11-24 — Serializing the typing suite did not repair its scroll fixture

The combined Mini suite's synthetic scroll forwarding assertion still failed after
adding Suite.serialized to RecorderTypedInputTests. All121 cases executed on
569620ad; the same half/default-size scroll assertion failed. The trial was reverted
in a6ddc333. Together with earlier reverted pointer-window, coordinate and yielding
wait experiments, this does not establish an AppKit defect or justify changing
production scroll behavior. The focused selection still passed. Preserve the real
assertion and use exact-source full release results; do not repeat serialization
as a proven fix or silently skip the guard.


## 2026-11-24 — Hold YouTube behind unrelated Voice restoration checks

Build 536 posted the YouTube stop notification only after awaiting Voice's
recording-stop and same-call mute restoration work. Hardware capture was already
closed, so those readbacks unnecessarily delayed playback. Release only the
existing owned playback episode before that Voice work; retain the actual hardware
stop timestamp and await Voice cleanup before teardown completes. A state-blind
media toggle is still inappropriate. Ethan superseded the old post-tail timing
on 2026-12-01 for the browser video alone. See the accepted recording action
boundary in `LEARNINGS.md`.

## 2026-11-22 — CLI acceptance is not active-turn event delivery

Build 535's ordinary CLI queue delivered real recording metadata at idle boundaries,
but later per-edge notices accumulated behind manual Steer controls. Generic identical
first lines made those cards hard to distinguish. This was the chosen queue route's
observed behavior, not evidence of an independently confirmed Codex defect.

Ethan initially rejected queueing, then explicitly accepted the normal route for ONE
completed timestamped recap notice after observing a successful one-off test. That later
decision supersedes the categorical no-queue instruction for event summaries only.
Do not restore per-edge cards, ambiguous generic titles, dictated-text auto-send or
duplicate retries. Direct steering remains unverified and cannot be simulated by a
special launcher or another server. Clear backlog only through supported exact-item controls;
never remove unrelated user messages or mutate private desktop databases to force it.

## 2026-11-22 — Overlapping ordinary and parameterized test counts

A successful 1,018-test direct suite was rejected as 1,026 named passes when eight
parameterized summaries were counted in both categories. Their invisible prefix
is optional. Keep the two match sets disjoint and test both output forms; never
ignore a genuine failed test or failed canonical action to repair a count mismatch.

## 2026-11-18 — Using signature checks alone to accept a local Release build

Build 525 passed signing checks and crashed on three launches in CloudKit setup before
the app could answer a readiness request. The Xcode test command selected local storage
while the separate Release command compiled in the upstream iCloud database. Match the
store to the signed entitlements in the app target itself and verify the launched build
answers its readiness probe. Only reconsider a CloudKit build with a provisioned
container for that app and a successful cold launch of the actual signed artifact.

## 2026-11-16 — Automatic speaker control remains withdrawn after ongoing unreliability

Superseded by Ethan's explicit 2026-11-22 re-enable request and build-534 natural-call
evidence. Preserve the failure history and same-call restoration contract below.

Ethan reports recording-triggered speaker mute/unmute is still unreliable and
explicitly asks to disable it for now while keeping microphone muting. Passing
fixtures and earlier one-call observations do not overrule that withdrawal.
Production speaker reads and commands must stay disabled; manual speaker keys,
microphone suppression and recording/media handling remain intact. Reconsider
speaker automation only on Ethan's explicit request, with new actual-call proof.

## 2026-11-15 — A flattened Claude tree is not the native AX shape

The initial local Code classifier required Session tools and Session details as
direct siblings and an HTTPS `/epitaxy/local_` web URL. Its fake tree passed while
the separate real Claude5.11492.5 window was rejected in about5ms. The native
window retained many unnamed group wrappers and exposed `about:blank` after a
session started. Increasing timeouts would not repair those structural errors.

Use the measured pane shell, bounded single-child wrapper collapsing, a pane-local
This computer card and the Code-heading requirement for native blank documents.
Keep named containers and branching boundaries; do not replace this with a global
window search or accept every local_ URL, because SSH uses that prefix too.
Reconsider direct-child/HTTPS-only recognition only after a changed supported host
actually exposes that shape and the same local/remote fixtures and own-window read
pass. Keep an unknown environment inline rather than dropping its context.

## 2026-11-15 — Speaker-first ordering is insufficient when the initial tree fails

Installed515 moved both observations before mic dispatch, yet the01:36:57 live
recording still returned an unreadable microphone and a one-node speaker result
with no native search. No speaker shortcut was sent. Therefore the00:55
post-mic failure is one episode, not a complete explanation or a verified fix.
The one-node truncated=false result was also not reliable evidence of a complete
tree: the final child read can exhaust the deadline after the queue index reaches
its end. Preserve that failure and truthful timing before changing the budget.

Reconsider a larger deadline or different root lookup only after actual
production window-status/timing evidence identifies that boundary, under Ethan's
required consultation. A later3ms dialog search and H Chat's slower successful
reads do not establish that Agent Flow's entire120ms operation can succeed.
Keep existing state/call/ownership safeguards; do not treat skipped dispatch as
a Codex shortcut failure or file a product defect on that unsupported claim.

## 2026-11-15 — Parallel microphone and speaker checks can race their own toggle

Installed514 used `async let` for the local speaker path while suppressing the
microphone. In Ethan's00:55 recording the mic posted first; the following mic
verification and speaker checks were unreadable, with the speaker exhausting
120ms at node1 and skipping dispatch. The real test therefore never silenced
speakers despite the earlier checkbox fix and passing fixture suite. Keep both
channels' observations before the mic toggle and restore speakers first. Preserve
the mic snapshot through that same transition so a speaker repaint does not
convert a readable manual state to the accepted unknown-state fallback.

Three separate children queries worsen a stalled read, but an idle native
baseline found each under0.2ms; they are not the established trigger here.
Reconsider that optimization separately with measured pre-toggle pressure.
AXWindow returned-25213 for the native search predicate, so moving the search
onto window roots is not a supported shortcut. Reconsider parallel dispatch only
with actual evidence that both channels are read before either mutation and
manual state/call boundaries remain intact; a posted key or a fake graph alone
does not establish audible silence/restoration.

## 2026-11-14 — The native button search is not limited to AXButton results

A proposed floating-Voice workaround assumed a complete `AXButtonSearchKey`
result excluded checkbox toggles and therefore required another dialog walk or
checkbox search. Claude's repeated read-only probe on ChatGPT26.1111.21308 returned
both microphone/output `AXCheckBox` controls from the existing button predicate;
`AXCheckBoxSearchKey` returned none. The missing state was role/label rejection
in Agent Flow, not missing native-search coverage. This was a corrected diagnostic
hypothesis, not a shipped additional traversal. Reconsider another scan only with
exact-host evidence that the existing predicate omits a needed control while
preserving the existing work deadline and live-call safeguards.

## 2026-11-14 — Codex rejects the once-ahead renderer exposure request

`AXManualAccessibility=true` succeeded on a disposable Mini Electron host, but
the same approved, one-per-process-birth request in installed Agent Flow511
returned `-25205` (`attributeUnsupported`) for the actual Codex host. Natural
recordings still alternated between a one-node shell/no live control and an
End-only Start followed by a timed-out Stop read. An early posted speaker
shortcut therefore still lacked a matching restoration action. The request
is a failed live candidate, not proof the permission was absent or the speaker
mute state was readable.

Do not repeat the request on activation, change to enhanced UI, take focus,
lengthen the deadline or remove the accepted live-control gate to make this
candidate appear successful. Reconsider only with exact-host/version evidence
of supported exposure and readable Start/Stop controls without disrupting the
user. A disposable fixture, successful setter or passing unit suite is not
that evidence.

## 2026-11-14 — Native button search still expires with separate field reads

Build 509 reached its Stop restore, but reading six separate attributes per
toolbar button exhausted the existing 120ms bound at 342 nodes before a live
Voice control. The following Start reached that control at 388 nodes and found
the speakers already muted. Increasing the traversal limit or retaining stale
speaker ownership would not fix the repeated IPC and could invert a later manual
state or call. Batch the fields of each candidate with the existing native
multiple-attribute API, validating role and preserving the same deadline.
Reconsider longer reads or a restore retry only with new explicit timing
approval and directional applied-state acknowledgement; a posted toggle is not
such acknowledgement.

## 2026-11-14 — A fixed QWERTY position is not a configured Voice letter

The saved speaker chord used O, but the nominal physical O key produced R
on the live Dvorak layout. Validating that fixed position rejected the
entire speaker route before any shortcut. Removing validation would send
the wrong key. Resolve the base character through the current layout and
keep the mismatch guard. Reconsider fixed positions only for explicitly
physical bindings, such as the accepted F20 microphone chord.

The former depth-14/700-node control walk also could not reach the measured
deep Codex Voice buttons. Raising only the node limit would keep scanning
chat text. Use native button search and a bounded fallback instead;
reconsider a different traversal only with measured control visibility
and a preserved work deadline, without claiming a post is acknowledgement.

## 2026-11-14 — A process or an attempted microphone toggle is not restoration ownership

An active Core Audio stream can outlast a Codex Voice call, and multiple
successive calls can use the same desktop PID. A posted key event can also
leave Voice visibly listening. PID-only ownership and a Boolean verification
result misclassified these cases as safe to restore. Require matching
same-call evidence at dispatch, distinguish readable listening from missing
state, and drop ownership when a restore cannot be posted. Reconsider an
automatic retry only with a directional operation and application acknowledgement.

## 2026-11-13 — A speaker toggle receipt does not confirm restoration

**Observed in the first 506 fixture:** Start can successfully silence the
current call, then Stop can lose speaker readback. Refusing solely because
of that missing readback can strand the mute. Ethan explicitly chose one
paired attempt for a verified active call with unreadable output state.
A shortcut post does not establish the result or rule out a manual change.

**Use instead:** Keep the same-call and one-post limits. Do not claim
guaranteed restoration unless a directional operation with applied
acknowledgement is available.

## 2026-11-11 — App-targeted input did not establish a physical Claude delivery test

**Observed result:** Computer Use could focus the Prompt and select an
underlined reply inside a disposable Claude Code window. Its modifier-only
chord was rejected. The App Shortcut exercised the installed recorder and
Primary route, but Agent Flow became frontmost and the Claude chat received
no message. A posted paste and Return did not establish the intended recipient.

**Use instead:** Check macOS foreground ownership immediately before a test
that relies on system focus. For capture and focus-helper acceptance, require
a correlated selection event and the visible result in the disposable chat.

**Reconsider only if:** The controller can prove the test window owns system
focus and the recorder observes the same input gesture as on the physical path.

## 2026-11-09 — Early Send and conditional retry superseded by the original single Send

**Observed result:** Ethan reported that the early attempt was not improving
submission and felt worse, and explicitly asked to keep the delay from before
that experiment. This is user acceptance evidence, not proof that the 50 ms timer
or a particular Accessibility read caused every missed Send.

**Use instead:** Remove the early action, recipient observations, fresh-archive
proof and retry. Preserve the previous single 400 ms paste-to-Send allowance and
its existing FIFO/cancellation guards. Paste-only stays immediate; exact Next
delivery is independent.

**Reconsider only if:** Ethan explicitly asks to revisit early Send, with a
separately verified acknowledgement mechanism and disposable recipient evidence.
Do not restore the experiment merely because its policy tests passed.

## 2026-11-08 — Blind 50ms plus 400ms Return is not a conditional retry

The earlier generic Return fallback experiments already established duplicate
submission risk and that posting a key is not proof the recipient handled it.
The new fast/slow request does not make two unconditional Returns safe: the second
may reach a different input or the next message the user is typing. Candidate 492
therefore permits the early path only with a readable complete focused Codex
paste containing the current pipeline archive's fresh identifier. Matching only
the words can accept identical text already in the draft before an asynchronous
paste completes. The fresh marker is bound to this transcription and is not
inferred from arbitrary pasted text. A later retry requires unchanged same-editor
and input-event evidence. Recording event counters only after AX reads can bless
a click that occurred during those reads; bracket the observation instead.
Allowing the early action after its deadline can bunch it with the400ms retry
under UI lag. Expire that opportunity at100ms at both continuation/key-down
boundaries and retain the single original delayed action; never add another wait.
Unreadable/unsupported inputs retain the existing single 400 ms Send. Do not broaden
this exception to blind retries, background targets, semantic Send or startup
capture; reconsider another surface only with its own reliable focused composer
state and disposable end-to-end evidence. Candidate policy tests are not that
physical acceptance.

## 2026-11-08 — Reject completed audio solely from the outer TTS status

**Observed failure:** A live spoken question completed its actual audio child with exit0, but the surrounding helper returned6. Rejecting every nonzero outer result discarded the reply window, even though bounded recovery from the active OBS MKV transcribed the user's response.

**Use instead:** Admit only the audited parent outcomes with a real admitted event and natural successful audio-child receipt; retain parent cancellation, Voice/capture, source continuity and new-input guards. A failed/skipped announcement without that receipt opens no window.

**Reconsider only if:** the outer outcome independently proves the audio was incomplete and agrees with actual child/recorded-audio evidence. A late lease cleanup status alone is insufficient.

## 2026-11-08 — Test only already-flushed recording windows

**Observed failure:** Real OBS had not flushed a complete end cluster. The growth-event path used `with select.kqueue()`, but Python's macOS kqueue has no context-manager protocol and raised TypeError. Ready-file extraction and mocked whole-worker fixtures never entered that native branch.

**Use instead:** Explicitly close the native event queue in `finally` and test both a real file-write event and a bounded no-write timeout on the required Mac test machine. Private error receipts retain only frame basenames/functions/line numbers, never raw provider payloads, local variables or microphone samples.

**Reconsider only if:** a supported Python API contract and a real growing-file test prove equivalent resource cleanup. Mocked readiness is not that proof.

## 2026-11-08 — Infer live MKV isolation and timing from saved metadata alone

**Observed failures:** The saved profile differed from the running profile. Silent camera/browser sources advertised the mic track, so rejecting routing metadata alone prevented a valid source from passing. A whole-recording FFmpeg seek exceeded the bounded probe deadline on a long growing file. Assuming Timestamp was the first cluster child also rejected real OBS CRC-prefixed clusters.

**Use instead:** Read the live output/source metadata and stream identities, require complete finite source-meter evidence, structurally parse the bounded header/tail including optional CRC, and locally align the actual TTS waveform. Missing/ambiguous evidence must stop delivery.

**Reconsider only if:** new measured writer/source behavior proves an alternative meets the same bounded read, identity, complete-duration and timing guarantees. Do not restart/remux OBS, assume Track3, or silently upload the mixed system track.

## 2026-11-07 — Retry or widen inaccessible rendered-math selections

**Observed failure:** In a Mini KaTeX fixture, plain, attributed, integer-range and marker reads all omitted an aria-hidden HTML-only formula. With the default MathML copy present, a substring selected in visible math could map to the whole phrase or unselected trailing prose. A richer accessor or longer text is not proof of the highlighted glyphs. Real failed Codex reads near the report contained no prevented-widening or elsewhere rejection; weakening those guards would not repair an empty range.

**Use instead:** Preserve explicit range semantics and the existing privacy/precision guards. An independently consented, source-bound image of a fresh drag can preserve visible content as pixels; label it as a gesture area that may include nearby text, never as exact selected words. Keep synthetic API fixtures, real drags and physical Codex acceptance distinct.

**Reconsider only if:** the receiving host exposes a fresh readable range containing the actual selected rendered glyphs, or another explicitly authorized mechanism proves both content and boundaries. A full formula/paragraph, matching bounds, an extra retry, or a forced-renderer-accessibility fixture alone does not establish that proof.

**Reconsidered 2026-11-08, for a Codex double-click only:** Ethan accepted the whole underlined phrase, as Claude captures it, when he double-clicks one of its words; surrounding prose stays unacceptable. That narrow exception reads the one `AXDocumentMath` group under the pointer, labelled as the whole formula. It adds no retry and weakens no guard. Drags, partial selections and every other app keep the rules above. Do not return a paragraph for this gesture: the unmodified reader did that in the Mini fixture.

**Build 493's formula lookup also failed in live Codex:** it required the formula to be a direct child of the hit block with a box containing the pointer, and logged `no-formula:AXGroup` on Ethan's real double-clicks. The hidden copy is laid out in a different font, so its box can stop short of the drawn word. A Mini fixture with a narrower hidden copy reproduced the same log line. Do not rely on the hidden copy's box alone, and do not treat a passing Chrome page as proof for Codex.

**Reconsidered 2026-11-09, for a Codex drag that touches a formula:** Ethan accepted the whole formula here too, plus nearby plain text. A partial range inside a formula is still impossible: its visible glyphs have no Accessibility position. Point-to-marker lookup (`AXTextMarkerForPosition`), word-step marker bounds and integer character bounds all failed in live Codex, so whole elements are the only reliable boundaries. A plain end rounds out to the sentence beside the formula. Do not retry per-word or per-character geometry unless Codex's Chromium starts returning real bounds for them.

## 2026-11-06 — Apply live-event freshness or HUD-first focus to startup capture

**Observed failures:** A preselected Code range had no new watched gesture, so the bridge was skipped; an old selection-change timestamp also failed the live freshness check. A disposable Mini non-activating HUD with an automatically focused text view made Code's focused-pane query return no pane even though Code remained frontmost. The same selected range passed without that focus step.

**Use instead:** An explicit fresh startup snapshot, tied to the original proven Code pane and source window, followed by automatic HUD typing focus only after that initial capture task finishes. Preserve cancellation and explicit user focus. Startup is not permission to replay cached selection events or infer terminal focus from the last active editor.

**Reconsider only if:** the target host exposes an independently proven current pane/selection after HUD focus, with a live test demonstrating the ordering no longer matters. A non-activating window or a successful frontmost-app check alone is insufficient proof.

## 2026-11-06 — Require capture confirmation for Codex text-click focus — SUPERSEDED

The separate focus helper previously kept an uncaptured highlight selected for a
later Agent Flow Start. Ethan explicitly replaced that preference with input
focus after every chat-text click, including double/triple and modifier-assisted
selections. Keep the existing highlight settling interval (Ethan lengthened it to
3 seconds on 2026-11-11, only while Agent Flow is idle, so a highlight made just
before pressing start survives; recordings keep 300 ms) and exact pane/window,
draft-selection and newer-input guards; do not reinstate capture confirmation as
a focus veto without a fresh change to this preference. An uncaptured selection
may clear when focus moves. This does not change Primary/Next delivery or claim
physical pre-start selection preservation. See implementation afaf4070 and the
matching LEARNINGS.md entry for the Mini checks and live-acceptance boundary.

## 2026-11-05 — Treat an accepted Electron AX request as an immediately ready tree

**Observed failure:** `AXManualAccessibility=true` returned success on the isolated Mini VS Code 1.144.0 host, but immediate and 500 ms reads still returned no focused renderer element. A forced-renderer-accessibility launch passed, which proved only the ready-tree case. Electron's implementation deliberately waits two seconds after the last request; a later native request plus actual readiness check passed. Do not ship a force-flag-only test or repeatedly reissue the request while polling. The focused terminal input's tiny caret frame also cannot validate a drag across the terminal pane.

**Use instead:** The approved Code-only request is once per process identity, prepared off the recorder's critical path. Read readiness under a cancellable budget and use the bounded terminal ancestor frame. Retain the exact terminal/editor protocol distinction and generic preview fallback.

**Reconsider only if:** the target Electron version changes this documented implementation or provides a directly testable ready-tree signal. Never generalize the approval to another app or change user settings to make a test pass.

## 2026-11-01 — Sync only app and test folders for the full native suite

**Observed failure:** A disposable Fleet Runner manifest transferred `VoiceInk`,
`VoiceInkTests`, the Xcode project and build configuration but omitted
`.agents/skills/learnings/scripts/live-delivery-trace.sh`. The normal Xcode full
run executed all 787 cases: 785 passed, while
`liveTraceAllowsOnlyPrivacySafePasteboardLeaseMetadata` and
`openAIRecoveryTelemetryIsAllowlistedWithoutTranscriptContents` threw a missing-
file error while reading that tracked helper. This was missing test input, not
an installed app failure; preserve the failed job receipt rather than hiding it.

**Use instead:** Include the tracked trace helper in the native test snapshot.
These tests read its source; syncing it does not authorize running the tracing
script against a live app. Verify the runner's file plan before dispatch and
compare every compiled source entry against the signed build's source manifest.
Adding only this uncompiled test dependency does not require another app release.

**Evidence:** Fleet job `20261101-022329-agent-flow-spoken-urls474-full-397cfa`;
initial 414-file snapshot and corrected 415-file plan in the spoken-URL build-474
receipt folder. The corrected canonical full run
`20261101-023535-agent-flow-spoken-urls474-full-31949c` passed all 787 tests.
Every compiled source entry matched the signed Release; only the read-only helper
was added. The shared canonical Fleet adapter was not edited.

**Reconsider only if:** The source-contract tests move or stop reading that helper;
update their explicit repository test-input dependency at the same time.

## 2026-11-01 — Normalize spoken URLs without respecting dictionary claims

**Rejected before installation:** Running URL normalization before considering
existing user dictionary triggers consumes phrases such as `speedtest dot net`
that a configured spoken-form replacement already owns. Running the dictionary
again after normalization would also introduce an extra cascading pass, changing
existing replacement precedence.

**Use instead:** Protect original matched phrases with the dictionary's existing
case-insensitive boundary matcher, normalize the remaining explicit spoken
addresses, then run the existing replacement pass exactly once. Canonical-domain
rules can match newly formatted addresses; replacement output itself is not
normalized. Resolve protection lazily only after an address-shaped match, so
ordinary dictation does not pay for a second dictionary scan.

**Evidence:** Pre-install review of build 474; native commits `54cfafdc` and
`d7a1069d`. The canonical Mini Xcode action passed 17 focused tests, including
`URLProtectionSharesWordBoundariesAndDoesNotRepeatDictionaryPasses` and
`ordinarySpeechDoesNotScanDictionaryProtection`. No rejected candidate was installed.

**Reconsider only if:** Ethan explicitly changes dictionary precedence and the
spoken-trigger, canonical-trigger, replacement-output and no-extra-pass tests
establish the new intended behavior.

## 2026-10-31 — Explicit removal of the secondary app icon

Ethan now asks to remove the secondary app/warning icon because he does not use it.
This supersedes the historical rules below requiring two visible icon slots and a
locked outline. The earlier rejection concerned hiding a delivery regression without
permission; this is an explicit UI preference. Keep the current-focus icon honest,
preserve delivery behavior and real errors, and do not restore the secondary slot
unless Ethan asks for it again.

## 2026-10-27 — A per-line contains check did not speed up Codex scope parsing

**Mechanism:** Add `rawLine.contains(activityMarker)` before the existing
Foundation range lookup on every line of the bounded Codex log tails.
**Observed result:** On the Mini's Release-optimized 8.3 / 8.9 MB synthetic logs,
this still took roughly 226–252 ms, similar to the original 231–253 ms. It did
not remove the repeated unrelated-line work. Searching the whole buffer for
candidate marker lines first took 10–43 ms with equivalent scope results.
**Use instead:** Keep strict native-prefix and ambiguity checks on the sparse
candidate lines, unchanged byte limits and no idle polling or stale scope cache.
**Reconsider only if:** A measured implementation change demonstrates a benefit
on representative buffers while preserving the frozen parser's scope results.

## 2026-10-26 — Captured-reference hints are no longer wanted in speech recognition

- **State:** Rejected by Ethan; remove the feature completely, not a disabled flag.
- **Removed approach:** Startup and live transcription hints from captured selections
  or screenshot OCR, with intermediate audio commits for prompt changes.
- **Reason:** Ethan explicitly asked to undo this recent addition. Earlier synthetic
  protocol success did not establish that its live behavior met his needs; it must
  not be treated as current product acceptance.
- **Use instead:** Frozen original recognition guidance and one Stop-owned commit;
  preserve selections and screenshot paths for the final message only. Vocabulary,
  separately configured recent-chat context, and quiet-upload sleep are independent.
- **Reconsider only if:** Ethan explicitly requests captured-reference recognition
  again. Any future design still needs independent audio-integrity and human-voice
  qualification; the historical 25 October measurements alone are insufficient.

## 2026-10-25 — Commit a context update at an arbitrary point in speech

- **State:** Rejected by a real split-phrase negative control.
- **Attempt:** Commit each buffered item before updating context, but cut immediately
  at the selection change rather than waiting for acoustic quiet.
- **Observed:** Whole-phrase cuts preserved all three markers; arbitrary cuts at
  0.7s and2.4s lost a marker on identical audio, despite matching commit/completion IDs.
- **Use instead:** A fully analysed conservative quiet gap, exact item ownership and
  in-order private assembly into one final. Continuous sound retains the prior hint.
  Empty audible items must fail the recording, not be skipped; pad an undersized
  final network fragment to120ms without changing the WAV. Seed and preserve applied
  prompt identity so no-op/expired hints do not add unnecessary billable turns.
- **Reconsider only if:** A directly verified provider contract supplies word-safe
  boundaries or continuous context without splitting words. Do not replay the full
  recording per hint or claim socket acknowledgement proves word preservation.
- **Evidence:** Synthetic API runs 011–016 and native adapter runs 018–027;
  final native joined/short-fragment probes compared every reference word. The
  focused Mini tests and independent Opus review were followed by the 796-test
  release gate for installed build 462, 2026-10-25.

## 2026-10-25 — Treat accepted session.update as proof of preserved live audio

- **State:** Rejected by real same-audio API probes; production capability held off.
- **Attempt:** Send bounded captured-reference hints during an uncommitted GPT Live
  recording, waiting for `session.updated` before continuing PCM and one final commit.
- **Observed failure:** A prompt-only nested object first failed validation because
  `session.audio.input.transcription.model` was required. Both a full-envelope update
  and a narrow transcription-only update with the same frozen model, keywords,
  languages and delay were subsequently accepted but retained only the last spoken
  phrase. Three no-update controls retained all three markers (81 characters, five
  billed seconds); two traced narrow-update runs had 26-character finals and two
  billed seconds, one matching committed/completed item and no early completion or
  cleared event. Narrowing out PCM format and turn detection did not fix the loss.
- **Use instead:** Keep actual OpenAI mid-recording updates hard-disabled in both
  sender and adapter. Permit startup hints, preserve final references and the full
  WAV, and never force a paid fallback just because a live hint is unsupported.
  Acknowledgement, serialized socket sends, byte accounting and mock-provider tests
  alone cannot qualify this path. Do not infer the server's private reset mechanism.
- **Reconsider only if:** Identical audio with updates reliably preserves every
  spoken marker, full duration and Stop-owned item identity. Reject early/mismatched
  completions and provider errors even without silence sleep before considering a
  multi-turn/chunking design. Keep real human accuracy qualification separate.
- **Evidence:** Mini synthetic probes on 2026-10-25; private counts-only wire results
  004–010, Codex control/update comparison and Claude Opus 5.5 protocol review.
  No app installation, microphone capture or private speech upload was performed.

## 2026-10-25 — Omit a live prompt to clear it, or reuse a rejected hint in fallback

- **State:** Rejected during source/protocol review before installation.
- **Attempt:** Compose live captured-reference hints using the startup payload's
  omission-for-empty convention, then reuse the latest captured hint after a failed
  live update in the completed-WAV request.
- **Failure condition:** Official `session.update` semantics merge supplied fields
  only, so omitting `prompt` retains the previous hint. An explicitly rejected hint
  can also poison the fallback if it is submitted again. The latter was reproduced
  with an offline rejecting provider; no live provider failure is claimed.
- **Use instead:** Keep live updates held as described above. Any future qualified
  update must explicitly clear the prompt and include the required frozen model.
  After failed startup/update, use original prompt, language and Vocabulary
  for the single fallback. Keep explicit retries on the original baseline. Fit
  structured hints before JSON encoding with a conservative UTF-8 ceiling, and
  retain bounded prefixes for no-space text rather than silently clearing it.
- **Evidence:** `a53c5a14`, `LiveTranscriptionContextTests`, current official update
  contract and 95 passing focused Mini tests; final Codex/Opus source review.
- **Reconsider only if:** A documented, directly verified provider contract changes
  merge/clear semantics. Do not treat a successful socket send as acknowledgement
  or as proof of recognition accuracy.

## 2026-10-25 — Treat an Agent Flow restart or task-local CUA reset as a shared-hook reset

**Observed failure:** this task's CUA JavaScript-kernel reset left the shared
`SkyComputerUseService` and its Chrome keyboard tap present. A later isolated
restart of the unchanged Agent Flow build 460 also left Chrome doubling; Ethan
then reported Opera doubling while Codex typed normally. Neither action proved
that the shared browser input state had been reset. A zero-event passive sample
likewise proved no physical recovery.

**Use instead:** for this observed Chrome/Opera signature, freshly identify the
shared helper and its app-targeted filtering keyboard taps. Preserve concurrent
automation, warn before a bounded authorized helper-only reset, verify tap removal
without closing the browsers, and require Ethan's physical check. That operation
was accepted in this episode; the exact internal duplication mechanism is still
unproven. See the newest recovery entry in `LEARNINGS.md`.

**Reconsider these earlier actions as the repair only if:** new ownership or
controlled before/after evidence shows the fault actually belongs to Agent Flow
or the task-local kernel. Do not generalize this recovery into automatic helper
termination for every typing complaint, or resume installing the held candidate.

## 2026-10-25 — Treat doubled input as a newly introduced quiet-upload symptom

Original 8 September user text already contains doubled characters, before the
quiet-upload feature existed. That rejects the assumption that this class of
symptom began with the new feature; it does not exonerate build 461 from a distinct
contribution today or prove a common cause across incidents. The midday rollback
and Computer Use reset occurred together, so that early recovery isolates neither
action. Later Chrome/Opera recovery after a helper-only reset is separately
recorded in `LEARNINGS.md`; it does not establish the cause of every older case.

**Use instead:** Preserve original dated records, distinguish blocked typing from
doubled characters, and correlate the actual input/automation path before assigning
causality. A source review or another passing unit suite is not that evidence.
**Reconsider a specific causal assignment only if:** controlled input-path evidence
separates the candidate, prior build and automation/session state on disposable
targets. Do not run that experiment against Ethan's live MacBook typing.

## 2026-10-25 — Unit tests alone did not qualify build 461 for live typing

The ten-second quiet-upload candidate passed 42 focused and 744 full native Mini
tests. During the subsequent MacBook Audio-panel inspection, Ethan reported focus
interference and visibly doubled characters, then demanded rollback. The agent
stopped/reset Computer Use and restored the exact previous signed build 460.

This rejects the candidate's live acceptance, not a proven root cause in its two
timing constants. Do not attribute the duplication to silence detection or claim
it fixed from unit counts alone. Reconsider deployment only after the reported
focus/typing interaction is understood and verified on a disposable Mini target;
keep the change on its feature branch in the meantime, as Ethan requested.

## 2026-10-24 — Do not learn audible speech into a realtime silence floor

An initial upload gate using a −50 dBFS ceiling and 9 dB margin learned a quiet
background tone as its floor. It then withheld a synthetic −62 dBFS phrase over
that −60 dBFS tone. The full input produced the correct phrase through the actual
OpenAI GPT Live Transcribe endpoint; the gated input produced an empty final.
Keeping the full WAV alone did not make the realtime result safe.

Rejected: treating all stable low-level sound as removable silence, updating the
floor from already-active frames, or treating byte totals as proof that words
were preserved. The accepted direction uses conservative thresholds, excludes
active frames from floor learning, and fails open for audible/uncertain sound.
Reconsider a more aggressive detector only with representative soft-speech,
music/noise and onset fixtures plus actual provider recognition evidence; a
better savings ratio by itself is not sufficient. See `REALTIME_SILENCE_SLEEP.md`.

## 2026-10-17 — Treat a click-pane result or Demo panel as live keyboard focus — REJECTED

**Failure condition:** The first inspector only walked the clicked element's
ancestors, so it could not establish keyboard focus. Ethan later tried clicking
Codex while the replacement's synthetic Demo was open and reported no reaction;
his screenshot explicitly shows Demo. That mode intentionally has no AX reader
or global mouse monitor. Synthetic Different panes is not live reproduction.
**Use instead:** Keep independent click and focused-editable-input readings after
mouse release; show Live/Demo and received-event counts. Preserve explicit unknown
and read-failure evidence. Validate Demo controls independently, then hand off
Live for user-operated reads and an explicit sanitized Copy report. Never read
live Codex through this helper as an agent automation workaround.
**Reconsider only if:** A supported exact pane-to-composer identity/control path
is independently proven on disposable main and side inputs. A pane outline,
manual region, mock result or successful AX call is insufficient for routing.

## 2026-10-17 — Sample view points directly as cached bitmap pixels — REJECTED

**Failure condition:** The startup-shell pixel test passed on the Mini but failed
twice on a Retina MacBook because AppKit's cache had more backing pixels than
view points. Sampling the unscaled centre coordinate read black background,
not the grey dot. The recorder's production drawing was unchanged.
**Use instead:** Scale sample coordinates by pixelsWide/view.width and
pixelsHigh/view.height. The corrected exact fixture passed the canonical Xcode
action on both hosts; keep its hit-testing and offscreen-callback guards.
**Reconsider only if:** The fixture explicitly constructs and proves a fixed
one-pixel-per-point representation rather than assuming the display scale.

## 2026-10-17 — Treat optional realtime prepare as the proven spontaneous-stop cause — REJECTED

**Failure condition:** A catch around `try await prepare()` looked capable of
tearing down a capture on a stream connection failure. Current production
`StreamingTranscriptionSession.prepare` catches those connection errors itself
and neither throws nor suspends. Fake delayed/throwing callbacks prove useful
ownership safety, but cannot establish that today's production path caused a
reported uncommanded stop. No matching incident trace was recovered.
**Use instead:** Keep the nonthrowing optional stream setup, single Engine
teardown ownership boundary and pending-start quit veto, test them directly,
and report the original incident as uncorrelated. Distinguish optional streaming
from actual microphone/WAV capture.
**Reconsider only if:** A changed production provider can actually suspend/throw
at that boundary, or a matched real-session trace proves that exact failure
reaches shared recorder teardown. Never substitute a plausible catch block or
passing regression for causal evidence.

## 2026-10-17 — Infer a recorder leak from in-process text-view weak references — REJECTED

**Failure condition:** A Mini test expected detached recorder editors and their
Undo managers to disappear after an autorelease pool and a run-loop turn. It
retained all 30 instances even after explicit responder release and Undo clearing.
The decisive control also retained five untouched ordinary `NSTextView` objects
and five recorder subclasses that had never been attached or edited. The fixture
does not distinguish test/AppKit retention from a production ownership leak.
**Use instead:** Preserve bounded live footprint trends and native leak reports,
then establish an allocation/retention path with an independent control before
changing native Undo or editor lifecycle. The speculative detach-time Undo clear
and invalid regression were removed; the installed editor behavior was untouched.
**Reconsider only if:** A disposable native harness first releases the ordinary
AppKit control and proves a recorder-specific persistent path, or a live
allocation backtrace independently identifies that path. A failing weak reference
alone is not sufficient.

## 2026-10-17 — Resolve SwiftUI fixture buttons from in-process AX children — REJECTED

**Failure condition:** The Mini's hosted-window unit fixture rendered real Copy
and Retry controls, but `NSWindow.accessibilityChildren` did not expose their
identifiers. Walking ignored NSView subviews too still returned no match. A
missing node is not proof the control is absent or broken.
**Use instead:** Keep window-targeted native mouse events, require exact
clipboard results and no accidental expand/select, inspect the synthetic native
bitmap after layout, and retain source guards for full-width body/header
separation. Never substitute direct action invocation for a real click.
**Reconsider only if:** A disposable hosted fixture independently proves that
the supported in-process SwiftUI accessibility tree exposes those identifiers
and geometry without changing global Accessibility or probing Ethan's live apps.

## 2026-10-15 — Infer receiver readiness from socket existence and mode — REJECTED

**Failure condition:** Installed 428 had a real uid-owned mode-0600 socket but
connect returned ECONNREFUSED. Its recorded and current device numbers differed,
so the startup identity guard refused recovery. No live descriptor was bound.
**Use instead:** Verify passive datagram connect success and the owning process
after install, without sending a recording event. Recover only a recorded stale
identity under the private lock with explicit refusal and final identity recheck.
**Reconsider only if:** A supported read-only receiver health signal independently
proves a live bound endpoint. A file, test pass, signature or successful launch
does not establish transport readiness or physical button acceptance.

## 2026-10-15 — Unlock the signing keychain in a separate SSH session — REJECTED

**Failure condition:** The dedicated keychain's certificate was valid but its
user Code Signing trust was missing. Restoring that trust alone did not make a
later SSH session inherit an earlier session's unlock; codesign still failed
with errSecInternalComponent. An SSH-only trust request could not display the
required user authorization either.
**Use instead:** Ask for approval to restore the existing certificate's narrow
Code Signing trust, let the user authorize through the logged-in GUI session,
then unlock and sign together with the restored private canonical helper.
The same certificate successfully signed the 426 Release with deep/strict and
designated-requirement verification; no replacement identity was necessary.
**Reconsider only if:** Fresh keychain diagnostics establish a supported unlock
scope shared by those sessions. Do not reset all trust, change TCC or substitute
ad-hoc signing to work around this failure.

## 2026-10-14 — Treat every keyboard extension as a labelled editor event — REJECTED

**Failure condition:** In the disposable VS Code 1.139.1 editor, a window-targeted
Option-Shift-Right selected the correct five synthetic characters but its public
selection event omitted the kind. Requiring Mouse/Keyboard rejected that range.
**Correction:** Keep general Command changes excluded. An unclassified extension
must additionally retain its prior anchor and match a fresh native keyboard
gesture's direction, source, editor/version and time. Do not accept unknown
events on their own or loosen mouse/idle reads to make the example pass.
**Reconsider only if:** The supported real hosts reliably label every requested
physical word/line extension, with native installed acceptance rather than only
an API fixture. Current bridge/controller checks pass; native acceptance is pending.

## 2026-10-11 — Native draft-only Undo proves the whole HUD works — SUPERSEDED

**Failure condition:** Build 420's tests passed, but Ethan reported that physical
Undo fails both before and after Enter/highlighting. Clearing editor history at
seal with no session-owned committed undo necessarily omits the latter case.
The full hosted HUD's synthetic NSApplication dispatch also passes; its event-tap
setup fails, so it does not explain the still-typing physical failure.
**Use instead:** Keep TextKit history local, add unsent typed-reference undo/redo
at the session boundary, route exact owned shortcuts before hosting, and obtain
an installed physical receipt. Preserve every non-typed context reference and
never resurrect a sealed run in both the editor and timeline.
**Reconsider only if:** Ethan explicitly narrows Undo to the current draft, or
new physical event-path evidence identifies a different still-typing cause.
Passing a native-only or hosted fixture is not that evidence.

## 2026-10-10 — First-keystroke anchor for later committed typing — SUPERSEDED

**Failure condition:** Typing starts before subsequent speech or selections, but
Enter/finish occurs afterward. Retaining the first edit's speech anchor incorrectly
places the completed run before those intervening words. Blur during capture-end
keyboard release also commits too early when final speech has not streamed yet.
**Use instead:** Preserve first/latest edit timestamps independently; anchor a
committed run to speech observed at Enter or its accepted context boundary. Flush
without sealing during capture-end release and append any still-open run after all
final speech. Keep that run in recovery while it is outside committed references.
**Reconsider only if:** Ethan explicitly requests edit-start ordering again; exact
audio-word placement separately requires a provider's verified alignment data.

## 2026-10-10 — Fake delivery alone proves typed-error recovery — REJECTED

**Failure condition:** A pipeline fake accepts a failed record while production
delivery rejects it, or a later destination Mode restores Return/respond despite
an earlier no-submit configuration. The initial recovery candidate had both gaps.
**Use instead:** An explicit failed-typing-only request with a production gate that
rejects commands/respond/Return, production pipeline tests, and a final OS-transport
substitution only. Retries must not automatically duplicate an already pasted draft.
**Reconsider only if:** The fake models every production authorization/configuration
boundary and separately verified integration coverage remains; fake success alone
never proves native paste. Missing HUD words cannot prove captured audio was silent.


## 2026-10-09 — Hard drag-span size veto for Codex selections — WITHDRAWN

**Failure condition:** Build 414's fresh-drag rectangle policy reported repeated
overextended candidate refusals while Ethan reported missed partial-word highlights.
Its focused-marker fast return also bypassed pointer comparison. Retained prompts
and counts-only logs prove the misses/broad captures, not exact glyph geometry.
**Use instead:** Keep span size diagnostic-only; compare the bounded pointer leaf
before accepting a focused marker on Codex. Preserve an explicit foreground
pointer selection over a containing broader marker, and retain existing background,
elsewhere/window, password and editable-field safeguards. No inferred trimming.
**Reconsider only if:** The exact host supplies a proven selected-glyph/range
identity and attended partial-word, cross-symbol and cross-node checks demonstrate
no lost highlights or whole-sentence widening; synthetic rectangles alone cannot
justify a hard size veto.

## 2026-10-09 — Containment-only marker widening — REJECTED

**Failure condition:** A longer marker contains a highlighted symbol/address and
its rectangle overlaps a drag endpoint, but encompasses text outside the drag.
The previous same-box fixture selected the full sentence over the short symbol.
This can fabricate a broader context even when a narrower source range exists.
**Use instead:** Keep the narrower range unless independently consistent fresh
drag geometry shows it misses an endpoint and the marker covers both. Treat
aggregate span size as diagnostic, not a hard veto; never trim or OCR inferred glyphs.
Record counts-only range decisions for physical acceptance, preserving delayed,
multiclick and autoscroll uncertainty. Zero global-monitor clicks is a real drag,
not sufficient reason to bypass the single-drag guard.
**Reconsider only if:** The exact host supplies independently verified selected
range identity/endpoints and real cross-node plus single-address tests establish
precision without widening the user's choice. Containment/overlap alone remains
insufficient, even if the candidate includes the desired address.


## 2026-10-09 — Refusal-only microphone repair without live mute acceptance — WITHDRAWN

**Failure condition:** Build 413 required an observed listening control at the toggle boundary and a verified mute before restoration ownership. Background Codex can expose neither state, so the repair skips muting. Ethan reported that Voice no longer muted at all and requested rollback; passing policy fixtures did not establish a usable live integration.
**Use instead:** Honour the explicit rollback to exact signed build 412 and report its known manually-muted inversion limitation. Do not describe that rollback as state reconciliation or automatically reinstall the withdrawn refusal-only policy.
**Reconsider only if:** An authoritative supported state/control feed and attended initially-listening/manual-mute tests establish actual suppression and owned restoration without inversion. Do not widen permissions, poll, click the pointer, use AXPress, globally mute input or patch Codex to bypass missing support.

## 2026-10-09 — Paired microphone toggles with unknown state — REJECTED

**Runtime exception:** Ethan explicitly requested the exact build-412 rollback after build 413 failed to mute in his workflow. That restores this historical behaviour, not acceptance of its inversion risk; never silently repeat either experiment as a new fix.

**Failure condition:** ChatGPT's input stream stays active while its Voice microphone is manually muted. The old coordinator treated an unreadable control plus that active stream as permission to toggle, then remembered the accepted key event for an inverse at stop. This can unmute an already-muted call. A successful event post, retained application PID or Core Audio activity proves neither current mute state nor same-call ownership.
**Use instead:** Unknown or already-muted start state performs no input. Require a fresh observed listening state at the event boundary and verify the resulting mute before owning restoration. Unknown restoration state relinquishes ownership without a toggle; failed restoration is never replayed in another capture. Build-413 canonical Mini tests reproduce and guard these policy conditions; the user's live Voice regression remains separate acceptance evidence.
**Reconsider only if:** The exact host provides supported absolute mute control and authoritative same-session/manual-override state. Never restore a blind paired toggle merely because the current control is unreadable, and do not manufacture a state feed with AXPress, pointer automation, global microphone mute or private app patching.

## 2026-10-09 — Conditional desktop Voice output shortcuts — UNSUPPORTED

**Failure condition:** Offline inspection of ChatGPT desktop 26.1002.52244/build
13536 found a user keymap schema containing only `command` and `key`. Its resolver
returns accelerator strings, with no `when` expression or speaker-muted context.
The shared catalogue's `when` field belongs to VS Code's extension bindings,
not desktop. The Voice output handler's internal `isActive` predicate tests only
whether a call is active and invokes `toggle-output-mute`. No binding was changed
or event posted; this is source-proven missing support, not a failed audible test.
**Use instead:** Require an externally supported absolute control or an observable
same-session speaker state before automatic suppression/restoration. Do not
invent a `when` key or treat private `set-output-muted` RPC as a public API.
**Reconsider only if:** The exact installed desktop parser and dispatcher expose
a documented conditional output-state binding, or a supported absolute control
plus same-session/manual-override ownership becomes available. Verify those
semantics before any live recording/playback test or Agent Flow integration.

## 2026-10-09 — Preferring layer-zero windows under a floating selection source — REJECTED

**Failure:** The uninstalled build-410 candidate preferred a same-app layer-zero
window after filtering transient overlays. With a real floating panel above an
overlapping main window, identity bound the main window instead and stayed valid
after the floating panel disappeared. The canonical Mini regression executed and
failed two assertions for this exact arrangement before the repair.
**Use instead:** Exclude menu/tooltip-level overlays, then retain CGWindow's
front-to-back ordering among eligible content windows. A real floating source must
keep its own exact window identity and bounds. Preserve the overlapping-panel
fixture in `sourceIdentityIgnoresTransientOverlayButStillRejectsResizedWindow`.
**Reconsider only if:** An independently verified gesture-window identity replaces
the ordering policy while still rejecting removed/replaced/resized source windows;
layer zero alone must never stand in for the user's actual source.

## 2026-10-06 — Keeping unpacked rollback apps outside Applications — REJECTED

**Failure:** macOS registered dated VoiceInk/AgentFlow backup bundles in Downloads,
Application Support and agent output directories, including hidden and `.bak` bundles.
Moving them out of Applications did not prevent app-picker clutter. Unregistering
only the original path before a Trash move also left some records at the new path.
**Use instead:** Follow the 2026-12-02 [rebuild-from-Git policy](UPDATING.md#rebuild-older-versions-from-git).
Preserve the source/build receipt and retire the temporary outgoing bundle once
the replacement passes its installed checks. For authorized cleanup, verify exact
identities, move obsolete copies to recoverable Trash, then unregister their
exact retired and stale original paths. Preserve other registrations and snapshots.
This supersedes the earlier ZIP archive procedure.

## 2026-10-05 — Hard-muting all capture during spoken reminders — SUPERSEDED

**Failure:** The accepted build-403 gate removed all captured PCM during reminder
playback, including Ethan's genuine speech. Ethan explicitly said he still wants
to dictate during reminders, replacing muting with a Potential ignore section.
**Use instead (2026-10-09):** Keep all captured audio and skip Codex TTS while recording, without waiting or replaying it later; still send the notification. Ethan replaced live Potential ignore annotation with recording-priority playback. Never revive microphone suppression; retain old annotation parsing only for saved archives.
**Reconsider only if:** Ethan explicitly requests full capture suppression again
and accepts that it also excludes his own simultaneous speech.

## 2026-10-05 — Rejecting every end notice after child-death pruning — REJECTED

**Failure:** The receiver's 100ms sweep can observe a reaped child before the
sender's matching end message arrives. A plain tombstone rejected that valid end,
leaving an inferred later overlap boundary and no usable end acknowledgement.
**Use instead:** Retain frozen original owner/start/deadline in bounded tombstones;
allow only the matching idempotent end to shorten an inferred completed window,
never restart it or extend its deadline/tail. The focused end-race test passes.
**Reconsider only if:** The transport provides a proven atomic child-exit/end
boundary without weakening process identity or bounded replay protection.

## 2026-10-03 — Treating every local app as an agent recipient — REJECTED

**Failure:** Build 400 removed source-context eligibility and made compact local
prompt links the default for Chrome, editors, terminals and unknown recipients.
Ethan's ordinary YouTube comment therefore received an agent prompt wrapper.
Classifier tests expecting Chrome links reinforced the regression.
**Use instead:** Filter ordinary automatic pastes to authored speech/typing first;
choose local-file versus inline presentation only for explicitly approved app
overrides: Codex uses local files; Telegram and, following Ethan's explicit
2026-10-17 request, Claude Desktop use inline XML. Other recipients remain plain
authored text. Keep the decision after the queue wait and respect Primary/current
versus Next/saved identity. Test the actual production pipeline with context on/off
and styling on/off; complete archives and explicit Won't paste retain context.
**Reconsider only if:** Ethan explicitly requests agent context in an ordinary
app or supplies an explicit recipient opt-in. Being local, Chrome, or unknown
is not evidence that the receiving field is an AI prompt.


## 2026-10-01 — Reusing the early Primary freeze for late typing Shift — REJECTED

Timing override, user-requested 2026-10-27: retain this lifecycle separation with
no artificial reaction interval. The user superseded both one-second and
half-second minimums with instant finish; the historical timing below is inactive.

**Failure:** The standalone Shift second-chance handler used
`acceptsCompletionDispositionChanges`. The provider-boundary freeze closes that
policy before archive preparation and delivery finish; a typed-only live trace
froze roughly 120 ms after stop while the HUD remained visible for almost a
second. Presence of the handler and immediate fixture success did not prove a
usable human reaction window. Karabiner changes cannot repair this lifecycle gap.
**Use instead:** A separate exact stopped-typing decision with a one-second
minimum, open through preparation and queue waits, sealed before the first
irreversible output effect. Keep Primary's existing freeze, balanced modifier
forwarding, stale/new-session rejection, complete clipboard/History retention
and post-wait cancellation/lineage checks. Never try to undo emitted output.
**Reconsider only if:** The visible eligibility ends at the same boundary and
physical evidence proves a usable released-chord Shift window for fast results;
do not weaken the Primary contract to make an unrelated late-Shift choice work.

## 2026-09-30 — Horizontal CSS gradients for continuous authored rainbows — REJECTED

**Failure:** A payload-wide horizontal gradient colours screen x-coordinates,
so wrapped lines repeat the same progression and new payload elements start
again. Ethan explicitly requested continuation after the preceding authored word.
**Use instead:** Fixed per-word palette spans preserving exact whitespace, one
cursor across authored cards, and a separately persisted per-chat reservation
for subsequent archives. Context is excluded and reopening consumes nothing.
**Reconsider only if:** The desired design becomes a spatial paint effect rather
than word-sequence continuity, or a renderer proves equivalent word positions
through wrapping, explicit newlines, card boundaries and later messages.

## 2026-09-30 — Checking styled History with raw plain-text substrings — REJECTED

**Failure:** The first build-396 full gate failed only the new clipboard/history
retention assertion. It searched for contiguous unformatted words inside the
canonical styled string; producer-LaTeX formulas split those words even though
the text and exact archive bytes were retained.
**Use instead:** Assert readable content through the production History
presentation's plain-text projection and independently assert canonical archive
bytes, typed timing and context metadata. Preserve the first failed gate and run
the corrected exact-source release gate; the corrected 523-test bundle passed.
**Reconsider only if:** The storage contract explicitly becomes plain text;
never remove formatting or weaken retention solely to satisfy a substring test.

## 2026-09-30 — Publishing builder paths in checksum manifests — REJECTED

**Mechanism:** Generate the public `SHA256SUMS` from an absolute path in the
builder's temporary directory and accept matching hash text as sufficient.
**Failure:** The website's build-366 ZIP matched the public hash, but the
downloaded manifest's normal `shasum -a 256 -c SHA256SUMS` command attempted to
open the absent builder path and failed before verifying the user's ZIP.
**Use instead:** Publish bare distributed filenames and run the manifest check
from a separate download directory containing the public ZIP and manifest.
**Reconsider only if:** The published verification procedure deliberately maps
paths and passes on an independent download without relying on builder state.

## 2026-09-30 — Math inside Codex file-link labels — REJECTED

**Failure:** The installed unified host's base Markdown parser accepted
`\(...\)` in a link, but its additional user-message composer-link tokenizer
escaped those delimiters and produced no math tokens. A base-parser-only check
would therefore falsely accept a raw-LaTeX link label. The replacement `$$...$$`
experiment passed that tokenizer and KaTeX, but Ethan's installed build-393
message screenshot at 01:13:49 still displayed the complete raw LaTeX in its link.
Token and standalone-math validity did not prove the bubble's link renderer.

**Use instead:** Keep a literal `full prompt` link label and both original encoded
absolute targets. Preserve the plain authored words and inline angular markers.
Do not substitute another math delimiter based on parser evidence alone.

**Reconsider only if:** A supported host mechanism or a disposable actual bubble
proves a coloured clickable label renders without raw commands; then obtain
Ethan's direction before restoring the rejected optional accent.

## 2026-09-30 — Square preview markers with forced rows — SUPERSEDED

**Failure:** Build 391 changed editable context cues to `[selection]` and
`[screenshot]`, retaining an explicit Markdown hard break after every cue.
Ethan rejected both the square brackets and forced line breaks in the compact
message preview.

**Use instead:** Keep opening-only angular markers protected by inline-code
delimiters, join words and markers with spaces, and preserve the separate footer.
Natural width-based wrapping is not a forced row. The canonical file remains
unchanged and retains exact context and timing metadata.

**Reconsider only if:** Ethan explicitly requests square markers or forced rows
again; the historical newline preference is not authority to restore them.

## 2026-09-30 — Testing compact prompts only with a generic Codex.app recipient — REJECTED

**Failure:** The generic recipient fixture still passed after the installed
ChatGPT.app local-Codex host updated to 26.928.20755/build 12246. A stale
presentation allowlist bypassed the complete compact preview, losing its opening
and footer links while delivering full styled XML. Archives themselves remained
nonempty and intact.

**Verified recurrence — 2026-10-01:** The official ChatGPT.app local-Codex host
updated again to 26.928.31416/build 12553. Installed Agent Flow build 398 still
recognizes only 11645 and 12246 for automatic compact presentation. Its separate
clipboard-only branch builds the compact linked prompt without that recipient
gate, explaining different formats from one binary depending on the completion
gesture. One current Agent Flow process, its expected signed executable, and
576 nonempty canonical prompt files were verified; this recurrence is not
evidence of an app downgrade or missing archive data. No compatibility fix was
implemented by the diagnostic sweep. Do not describe another hard-coded tuple
addition as a durable fix for host updates.

**Use instead:** Identify both known local-Codex desktop host names under
`com.openai.codex` without pinning the presentation to release versions. Exercise
the production pipeline with the actual installed host and an unknown future
version. Require both links, every authored word across inline context markers,
no XML attributes in the preview, and parity with Won't paste after normalizing
only the immutable file paths. Keep foreign/cloud-only app identities rejected,
raw output unchanged and exact-input mutation tuple gates separate.

**Reconsider only if:** A host actually loses local-file prompt support or the
user requests version-specific presentation. A renamed release string alone
must not change the generic Primary paste payload; bundle-ID-only fixtures still
cannot substitute for a production unified-host pipeline test.

## 2026-09-29 — Finishing immediately on paused Primary click two — REJECTED

- The paused-state double-click called clipboard-only finalization immediately.
  A following third click therefore could not resume the existing capture.
- Use instead: click two shows provisional Won't paste, then waits through the
  full macOS multi-click continuation for click three to resume. If no third
  click arrives, finalize clipboard-only once; a late click cannot undo it.
- Reconsider only if Ethan explicitly replaces paused triple-click Resume and
  accepts that the second press irreversibly ends the current recording.

## 2026-09-29 — Refocus on the active four-modifier typing chord — REJECTED

- The chord's active-session branch consumed the first press to restore the
  floating editor when it lacked focus, requiring another press to finish.
  Ethan explicitly disliked and reversed that behavior.
- Use instead: make both Command plus both Option finish the active session
  regardless of floating-editor focus. Preserve separate initial typing focus,
  context-capture focus return, and Shift plus chord for Won't paste.
- Reconsider only if Ethan explicitly asks to restore refocus-on-shortcut.

## 2026-09-29 — Embedding Full source after the rendered prompt — REJECTED

- The offline HTML viewer already renders each prompt event and points to its
  adjacent canonical Markdown through early `agent-flow-source` metadata and
  a Source link. Its collapsed Full source disclosure duplicated the complete
  prompt in the HTML bytes; collapsing hid text from people, not from a tool
  reading the file.
- Use instead: keep the human timeline and exact Markdown pointer, but store the
  full XML only in the canonical `.md`. Agents read that file once, never the
  whole rendered HTML or embedded image data.
- Reconsider only if a future offline viewer must remain complete after its
  separate canonical prompt has been deliberately removed, with an explicit
  user decision to trade storage and agent-reading cost for self-containment.

## 2026-09-29 — Gating Won't paste formatting on the current foreground app — REJECTED

- Build 381 prepared a compact prompt only when Codex was frontmost at clipboard
  completion. The HUD/source app can be focused then, while the actual manual
  paste happens later; the guard caused plain output with no prompt link. Mini
  production-pipeline tests reproduced it across five other app identities for
  typed-only and mixed input.
- Use instead: prepare the paste-mode clipboard prompt without a recipient lookup;
  retain raw/skip, archive-failure recovery and the normal-delivery filter.
- Reconsider only if Ethan explicitly requests destination-aware manual clipboard
  formatting and supplies a way to select that destination. Never infer the future
  recipient or add an unsolicited clipboard watcher.

## 2026-09-28 — Angle-wrapped prompt-file destinations — REJECTED

**Mechanism:** Emit `[label](<absolute path with spaces>)` and accept the Markdown
lexer's clean href as proof that the native file button resolves correctly.
**Failure:** The audited host's native scanner reparses raw Markdown, preserves
the angle brackets, and resolves the target relative to the current workspace.
The editor opens an empty untitled buffer while the actual archive remains intact.
VS Code's saved buffer URI and logs reproduce the reported build-374 failure.
**Replacement:** Percent-encoded absolute paths without angle delimiters; validate
the real native target and exact file contents as well as Markdown rendering.
**Reconsider only if:** A later host's native scanner demonstrably strips delimiters
and both generated links resolve to the existing canonical file end to end.

## 2026-09-28 — One-turn context refocus — REJECTED

**Mechanism:** Dispatch once to the main queue, abandon if a mouse button is held,
the preferred editor is unavailable or the window cannot take keyboard ownership.
**Failure:** A captured selection/screenshot can reach the controller during those
transitions. Source also let an initial capture replace pending explicit startup
focus with a nil preferred editor. No later callback repaired the discarded request.
**Replacement:** One coalesced, cancellable two-second retry tied to the active
session, verifying actual key-window/first-responder state and never dragging focus
during a held mouse gesture. No idle polling or recorder startup is introduced.
**Reconsider only if:** An event-based AppKit ownership callback is proven to cover
mouse release, delayed editor mounting and screenshot UI teardown without lost events.

## 2026-09-28 — Automatic full-attachment plus opening — SUPERSEDED

**Mechanism:** Paste a full long payload, require a new ready AX attachment card,
paste the short opening, then verify the editor before optional Return.
**Evidence:** Build 372 sometimes produced a ready card but timed out with
`openingUnconfirmed`; other normal-use attempts still refused the initial editor
capture. The user reported one successful-looking attempt and then explicitly
confirmed the split remained unreliable. Automated receipt fixtures did not prove
the live editor/card boundary. Never reinterpret that partial success as acceptance.
**Replacement:** One bounded compact preview with an explicit link to a durable
full-prompt file; no AX attachment inventory, second paste or retry.
**Reconsider only if:** The user explicitly requests actual attachment delivery
again and a permitted, representative host fixture proves both parts end to end,
including side chats, existing cards, focus changes and late user input.

## 2026-09-28 — One AX ancestor per pasted-text card — REJECTED

**Mechanism:** Ascend from each removal button until one parent contains exactly
one removal button and a ready/pending label.
**Failure:** A flattened shared attachment row can contain several removal buttons;
the scanner rejects the entire inventory rather than recognizing two ready cards.
The live build-371 failure independently reached `attachmentUnconfirmed`; its
transient logs do not establish that this tree shape was the exact live cause.
**Correction:** Count semantic controls in the already bounded single-editor
composer and require one ready receipt per card, no pending cards, exactly one
new card and all original identities retained. Never infer readiness from a timer.
**Reconsider only if:** The audited host exposes stable per-card AX containers and
an actual host fixture proves their identity with multiple existing attachments.

## 2026-09-27 — Reconstructed global-monitor CGEvent PID as source — REJECTED

**Mechanism:** Prefer `event.cgEvent.eventTargetUnixProcessID` over the foreground app.
**Failure:** Build 358–360 live logs repeatedly bound selection reads to Agent Flow's
own bundle. The prior-highlight gesture then failed its same-app check as well.
**Correction:** Sample foreground PID and Cocoa pointer synchronously in the monitor;
reject the recorder's PID at both boundaries. Keep startup capture and capture-before-labels.
**Reconsider only if:** A real global-monitor trace proves the original recipient and
geometry across focus transitions, with structural self-exclusion and physical acceptance.

## 2026-09-27 — Coloured XML without a Markdown envelope boundary — REJECTED

**Mechanism:** Wrap speech, typing, selection and screenshot XML in coloured
inline math inside `<agent_flow_context>`, validating only extracted formulas.
**Failure condition:** The actual Codex message showed those formulas literally
inside the XML block while its standalone rainbow opening rendered correctly.
**Correction:** Build 360 used plain XML; Ethan subsequently requested fixed XML
section colours again. The installed host's actual lexer confirms that a blank
line after the opening context tag ends its raw-HTML block and permits inline math.
**Validation boundary:** Test complete production messages with the outer envelope.
Passing isolated KaTeX expressions remains insufficient, and parser success is not
a physical paste/queued-row rendering receipt.

## 2026-09-27 — Current pointer location as queued mouse-event geometry — REJECTED

**Mechanism:** Sample `NSEvent.mouseLocation` in both global mouse-edge handlers.
**Failure condition:** If dispatch is delayed until the pointer stops, a real drag
can have identical sampled endpoints and be rejected as a click.
**Attempted correction, now rejected:** Event geometry and recipient were used in
build 358. The recipient caused the regression above. Synchronous pointer sampling
is restored without the extra queued actor hop; it still cannot recover a mouse-down
whose original AppKit delivery was delayed. Do not add idle AX polling.
**Reconsider event geometry only if:** A live trace proves it independently of the
rejected recipient field, across displays and delayed delivery.

## 2026-09-27 — Holding captured text until optional chat labels finish — REJECTED

**Mechanism:** Await source-label log scans before appending an already-read highlight.
**Failure condition:** A new mouse-down cancels the task during that await and loses
valid text; synchronous label scans also block the main actor's mouse/HUD work.
**Correction:** Commit text and chronology first, then enrich only its source labels
by capture identity from a serial background worker. Omit uncertain labels.
**Reconsider only if:** An alternative proves cancellation cannot discard captured
text or reorder it behind newer speech, and log work never blocks main-thread input.

## 2026-09-27 — Treating Telegram message text as an exposed AX selection — INCONCLUSIVE

**Mechanism:** Read native Telegram highlighted messages through the standard
Accessibility selection chain, or infer the highlight from a whole-text label.
**Evidence:** The inspected 12.10/282987 tree exposed no message-selection control;
upstream custom TextView keeps its selected range internally and exposes whole text
as its label. A Computer Use selection drag returned `AXError.notImplemented`, not
a successful live highlight. Older composer-delivery evidence is unrelated.
**Boundary:** Keep exact-text-only capture; Ethan explicitly chose screenshots and
declined approximate OCR. Do not use clipboard Copy as an unnoticed fallback.
**Follow-up evidence:** The cited public source predates the installed release.
Read-only arm64 method-table/disassembly inspection of installed 12.10/282987
confirmed the base view's nil accessibility parent and false accessibility-element
flag; TextView and SelectManager expose no selected-text accessor. A separate
Computer Use double-click also returned `AXError.notImplemented`. Menus can be
inspected, but neither action established a real highlighted-message test.
**Reconsider only if:** A Telegram version exposes a verifiable read-only exact
selected-text API or bridge with a real message-highlight test, or Ethan explicitly
chooses a separate exact route such as Telegram Web in Chrome or user-initiated
Copy capture. Neither alternate route is implemented or verified by this audit;
do not silently replace his client or add clipboard capture.

## 2026-09-27 — Recognizing reserved chords in every shared listener — REJECTED

**Mechanism:** Handle both Command keys in `ShortcutMonitor` even when that
instance has no typing-toggle callback, then consume the completing press.
**Failure:** Start works with the main monitor, but opening the HUD inserts the
panel monitor ahead of it. That non-owner consumes Finish and calls nothing.
The direct handler test passes because it bypasses this event-routing boundary.
**Accepted correction:** Require an installed owner callback before recognizing
or consuming the chord; replay events through the recording, panel and Mode
listeners in their real order, including releases and a second session.
**Reconsider only if:** A replacement central dispatcher proves single ownership
and passes complete multi-listener Start/Finish sequences; a reducer or action
callback test on its own remains insufficient.

## 2026-09-27 — Scaling the recorder through ancestor AppKit bounds — REJECTED

**Mechanism:** Keep the physical recorder window small but enlarge its parent
NSView bounds to map full-size SwiftUI content into that window.
**Failure:** A Mini native click fixture rendered correctly but its SwiftUI action
count stayed zero at 0.5 and 0.85, versus one at full scale. Overriding only
`acceptsFirstMouse` did not repair the coordinates. Ethan reported all HUD controls
unclickable in build 354; the app's main thread was not blocked.
**Accepted correction:** Keep AppKit frame and bounds equal and apply scale inside
SwiftUI with explicit source and physical frames. Require actual mouse-event tests
for production controls, plus installed physical acceptance.
**Reconsider only if:** A future hosting implementation proves transformed mouse,
text-editor, accessibility and layout coordinates at every supported scale; visual
geometry or AXPress alone is insufficient.

## 2026-09-27 — Replacing a protocol witness with a defaulted timestamp overload — REJECTED

**Mechanism:** Replace `RecordingSession.updateTypedInput(_:)` with
`updateTypedInput(_:at:)`, giving the timestamp a default value.
**Failure:** The recorder protocol still requires the one-argument signature, so HUD
callers select its compatibility no-op and lose typed edits. The Mini release gate
reproduced the loss before installation; concrete timed calls did not expose it.
**Accepted correction:** Keep the exact one-argument forwarding witness and verify
both text retention and grouped timing through `any RecorderStateProvider`, including
the production pipeline's typed-only completion test.
**Reconsider only if:** The protocol and all conformers/callers deliberately move to a
new signature together, and the production-interface typing regressions still pass.

## 2026-09-25 — Hard-coded Sparkle version-A helper signing — REJECTED

**Mechanism:** Sign `Sparkle.framework/Versions/A/Autoupdate` only if that path exists, then
sign nested bundles and the outer app and accept local deep/strict verification as readiness.
**Failure:** The shipped Sparkle 2 framework used version B. The helper was silently skipped;
Apple notarization rejected both architectures for invalid Developer ID signing and no secure timestamp.
**Accepted correction:** Resolve `Versions/Current/Autoupdate`, require the helper, sign it first,
and independently check its Developer ID team, runtime and timestamp. The repaired build-345
artifact passed Apple notarization, stapling and Gatekeeper without rebuilding native code.
**Reconsider only if:** A pinned framework layout has no Current alias and an explicitly verified
replacement resolves and signs the actual helper. An enclosing framework signature alone is not proof.

> **Mandatory negative evidence.** Read this file completely before changing mouse-button
> routing, target capture, exact/background delivery, auto-send, focus restoration, the recorder
> HUD, release installation, or live-test infrastructure. It records approaches that looked
> plausible, compiled, passed unit tests, or even worked once, but failed the real VoiceInk++
> contract. Do not retry an entry merely under a new name.

This is the consolidated negative-evidence companion to [LEARNINGS.md](LEARNINGS.md).
`LEARNINGS.md` is the dated positive evidence index; this file answers the equally important
question: **what did we already try, why did it fail, and what would have to be different before it
could be reconsidered?**

The initial audit covered the complete 13–19 July 2026 VoiceInk++ task transcript: 207 user
messages, 1,398 assistant messages, 115 compaction/handoff checkpoints, repository history, build
and install records, live delivery traces, and Ethan's observed results. It intentionally excludes
dictated text, clipboard contents, terminal buffers, credentials, and other private content.

## How to use this ledger

Every claim has one of these states:

- **REJECTED** — real runtime evidence disproved the mechanism or release. Do not reintroduce it
  without new evidence that directly changes the proven failure condition.
- **SUPERSEDED** — it was a useful intermediate step or worked under a narrower contract, but a
  later accepted design replaced it. Preserve the lesson, not the old implementation.
- **INCONCLUSIVE** — source, mocks, static Accessibility inspection, or event-post acceptance did
  not prove the user's real result. Do not present it as working and do not ship it merely because
  the same shallow check passes again.
- **PROCESS FAILURE** — the implementation may or may not have been sound, but the build, test,
  installation, tracing, or handoff process made the result untrustworthy.
- **ACCEPTED BOUNDARY** — a narrow condition that is currently proven. Do not generalize it to a
  different route, app, app build, input, tab, window, or focus state.

Evidence strength, from strongest to weakest:

1. A real user-visible result correlated with a trace from the uniquely identified installed app.
2. A real surface verifier, such as the exact composer clearing while the foreground stays put.
3. A live trace proving route selection, mutation, focus boundaries, and one attempted action.
4. Named tests that actually executed from the freshly built test bundle.
5. Source inspection, offline bundle inspection, mocked Accessibility trees, or successful API
   return codes.

Levels 3–5 can prove that VoiceInk++ attempted something. They cannot, by themselves, prove that
the destination app accepted paste or submitted text.

## Live selection reading trail

### A coloured preview above an unchanged white XML duplicate

- **State:** SUPERSEDED by Ethan's build-350 live feedback on 2026-09-26.
- **Evidence:** Delivered messages showed coloured selected text or a screenshot filename,
  followed by a second white XML block. The screenshot filename was not a link.
- **Use instead:** Colour the XML itself with reversible escaping, once, and put the normal
  local Markdown screenshot reference outside math. Preserve the plain fallback budget.
- **Reconsider only if:** Ethan explicitly asks for a separate display preview again.

### Treating the last active Codex stream as the highlighted pane

- **State:** REJECTED by current Codex activity logs on 2026-09-26.
- **Evidence:** Main and side chats can both emit active=true in the same primary renderer.
  The later event is not evidence that its pane contains a subsequent selection.
- **Use instead:** Carry the stable visible candidate IDs with explicit ambiguity. Never
  infer a parent relationship or selected side chat from event order or a title.
- **Reconsider only if:** A read-only source proves selection-to-pane identity at capture time.

### Collapsing consecutive highlights at the same speech anchor

- **State:** SUPERSEDED by Ethan's 2026-09-25 correction.
- **Earlier contract:** Build 339 removed a prior highlight whenever another selection arrived without a newly recognized word, even if a screenshot separated them. This treated selection gestures as edits to one intended reference.
- **Use instead:** Preserve every separately highlighted block in capture order in both the recorder HUD and final XML. A silent sequence can show what Ethan was looking at or reading. Its speech anchors remain approximate, and the receiving agent must interpret relevance best-effort rather than obey selected content.
- **Reconsider only if:** Ethan explicitly asks to discard prior highlights again after seeing the reading-trail behavior.

### Showing screenshot pixels in a Codex message through KaTeX `\includegraphics`

- **State:** REJECTED by offline bundle evidence on 2026-09-26; not attempted live.
- **Evidence:** The running Codex host, ChatGPT.app 26.924.22138 (build 11645), renders
  user-bubble math with KaTeX 0.16.45, `strict: "ignore"` and passes no
  `trust` option. KaTeX gates `\includegraphics` (and `\href`/`\url`) behind `trust`, so the
  command renders as an unsupported red command rather than loading any file.
- **Use instead:** Keep `<local_screenshot path="…"/>` as the authoritative saved-path cue; a
  styled preview may show only the filename.
- **Reconsider only if:** a Codex build is shown to pass a `trust` policy that allows local
  image sources, and Ethan explicitly accepts that exposure.

### Adding screenshot files to the Primary transcript paste

- **State:** REJECTED by offline bundle evidence on 2026-09-26; not attempted live.
- **Evidence:** The Codex composer's `handlePaste` keeps pasted images only when the plain
  text is empty, is just the image filenames, or the HTML contains media and no visible text.
  Any non-image file wins over text. One Cmd-V therefore cannot carry both the transcript and
  a screenshot. A second paste or an asynchronous attachment would add another delivery action
  before Primary's immediate generic Return, which the one-paste Primary contract forbids.
  App-server `turn/start` `localImage` is a separate client turn API, not a documented way
  to attach an image to the existing focused desktop composer.
- **Use instead:** Deliver the saved path in text; the receiving agent opens it locally.
- **Reconsider only if:** a documented Codex API attaches a local image to the exact focused
  composer without another paste, focus change, or Return race, and a disposable-task physical
  test proves the attachment arrives with the same message.
- **Scope clarification — 2026-09-28:** This rejects the single-event screenshot-plus-prose
  mechanism under the then-current one-paste Primary contract, not every prose-plus-file
  draft. Ethan's separately authorised long-message hybrid is a distinct design: bounded inline
  prose and a complete text attachment added in separate steps to the same existing draft.
  It needs an explicit route-contract decision and proven attachment/target readiness before
  optional submission. A fixed delay, separate app-server turn, or private-IPC/Computer Use
  bypass does not satisfy that gate. Source-level support for mixed drafts is not a physical
  acceptance receipt.

### Using plain-text paste to avoid Codex's long-paste conversion

- **State:** REJECTED by the installed handler and an isolated Mini fixture on
  2026-09-28; no live Codex composer was controlled.
- **Evidence:** In ChatGPT.app 26.924.22138/build 11645, `handlePaste` emits
  `pasted-text` at 5,000 UTF-16 units before its literal/plain-text insertion
  branch. Both literal-paste and plain-mode fixtures still emitted the exact long
  payload as a pasted-text event. The complete 16-test handler fixture passed.
- **Use instead:** Keep the inline payload below the observed per-paste boundary,
  or use an explicitly approved multi-part delivery design with complete retained
  context and proven readiness. Do not silently truncate the authoritative text.
- **Reconsider only if:** an inspected future host moves the literal branch before
  the size check or exposes a documented setting, followed by a permitted live
  acceptance check on that exact host.

### Chaining independent clipboard sessions for one prose-plus-file draft

- **State:** REJECTED by source inspection on 2026-09-28; not shipped or tested
  against Ethan's live clipboard.
- **Evidence:** `CursorPaster.performPasteSession` snapshots the current clipboard
  before acquiring its foreground lease. A successful session holds later mutation
  for 150 ms, but `scheduleClipboardRestore` waits at least 250 ms. An immediately
  following independent session can therefore save the first payload as the
  supposed original clipboard and later restore it, while invalidating the first
  session's guarded restoration.
- **Use instead:** For an explicitly approved multi-paste contract, design one
  transaction with a single original snapshot, per-item ownership/target checks
  and one final guarded restoration. Prove that the target consumed each item
  and that its attachment is ready before optional submission.
- **Reconsider only if:** the implementation owns the complete sequence as one
  transaction and tests prove clipboard restoration, target/cancel boundaries and
  readiness; repeated calls or a guessed sleep alone are insufficient.

## Red-box warnings

These are the highest-cost mistakes from the audited session.

1. **Never identify a binary by `v2.0.<build>` alone.** Early build 203 was reused for materially
   different binaries. Correlate the user's timestamped verdict with the immediately preceding
   install, PID, CDHash or executable checksum, and delivery architecture.
2. **Never equate “event posted,” `AXError.success`, or an accepted Accessibility setter with app
   behavior.** Electron repeatedly accepted events/actions while ignoring paste or Return.
3. **Never use process-targeted Command-V for exact background paste.** macOS can enqueue it while
   Electron/VS Code ignores it.
4. **Never use ordinary unauthenticated process-targeted Return as background submission.** It has
   the same false-success failure.
5. **Never treat `AXConfirm` as generic editor Return.** A text area accepting the action does not
   mean its host submitted.
6. **Never activate or raise a saved background app as a fallback.** Earlier versions stole Ethan's
   foreground workspace and still failed to submit.
7. **Never infer Send from an arbitrary unlabelled OpenAI square button.** The same position/state
   can be Stop while an agent is running.
8. **Never bypass a Computer Use refusal with repeated custom activation-state probes against
   ChatGPT/Codex.** That destabilized keyboard focus and apparently restarted ChatGPT.
9. **Never make broad delivery changes while fixing ordinary Primary dictation.** The accepted
   uninterrupted Primary route is deliberately insulated from all Next/background experiments.
10. **Never hide a failed or disabled destination by removing the recorder's second icon.** Keep
    the slot and show the warning honestly.
11. **Never restart VoiceInk++ while a recording may be active.** One restart destroyed a long
    in-progress dictation. Inspect state, preserve recoverable audio/history, notify, wait five
    seconds, and quit cooperatively.
12. **Never call a release shipped because source changed or an app compiled.** It must have a new
    build number, named tests, a signed installed artifact, a new verified PID/CDHash, and a real
    route trace. `/Applications/VoiceInk.app` must remain untouched.
13. **Historical (through build 629).** Starting with build 630, transcription model selection is global. Verify the recording snapshot for the actual provider. Legacy Mode models no longer override it. The old diagnosis follows.
    **Never infer the active transcription provider from `CurrentTranscriptionModel` or the legacy
    VoiceInk preference domain alone.** VoiceInk++ uses `com.ethansk.VoiceInkPlusPlus`, and each
    `modeConfigurationsV2` entry can override the top-level model and real-time setting. On
    2026-07-22 every active Mode selected Soniox V5 real-time even though the top-level value said
    tuned Deepgram; Soniox reported exhausted organization balance and the fallback timed out.
    Decode the active Mode records and correlate the provider's first live server error before
    changing delivery code, downgrading the binary, or blaming general connectivity.

## Equivalent Primary source failures

### Waiting for an accidental second click before a fully idle start

- **State:** SUPERSEDED by Ethan's 2026-09-04 correction, not a broken timer implementation.
- **Earlier contract:** Build 305 intentionally delayed idle Start by 450 ms so an accidental second
  click could prevent all recorder/audio/media startup. Build 320 overlapped reservation work with
  that deadline, but the intentional wait still delayed the HUD Ethan wanted immediately.
- **Use instead:** With no eligible pending transcription, reserve continuation and the tentative
  Next input, then start without a click-decision timer. Preserve the separate recording/paused
  gestures and the pending-transcription Won't paste decision; do not count Start as a stop click.
- **Reconsider only if:** Ethan explicitly asks again for accidental idle double-click prevention
  and accepts the resulting startup delay. Hardware duplicate coalescing is not such a request.

### Restoring the legacy 500 ms Primary shortcut cooldown

- **State:** REJECTED for the Primary toggle route.
- **Attempt:** Treat the two near-simultaneous Shift-Control-Option chords produced by releasing
  both Razer DPI buttons as an ordinary shortcut bounce and suppress every later Primary chord for
  500 ms.
- **Observed result:** VoiceInk++ deliberately bypasses that legacy cooldown for Primary toggle so
  a second press can pause/resume and a third press can finish to the clipboard. Restoring it would
  consume those accepted gestures together with the accidental duplicate.
- **Do not retry:** Coalesce only the mechanically near-simultaneous second complete chord before
  `PrimaryRecordingPressCoordinator`, using the event-tap timestamp and a window far below the
  deliberate multi-click interval. Reconsider a longer cooldown only if the accepted double/triple
  gestures are explicitly removed or the hardware transport preserves distinct source identity so
  any suppression can be scoped to one source without hiding another Primary press.

### Recovering raw F19/F21/F22 source identity after Karabiner's HID grab

- **State:** REJECTED under the current shared mouse transport.
- **Attempt:** Let VoiceInk++ open the Razer/Corsair HID source directly so it could distinguish
  which physical button produced each final Primary activation.
- **Observed result:** Karabiner's exclusive HID grab returned `0xe00002c5`; by the time VoiceInk++
  receives the event-tap input, F19, F21, and F22 have all become the same
  Shift-Control-Option chord and no originating-control identity remains.
- **Do not retry:** Keep the final duplicate boundary inside VoiceInk++ and reason from accepted
  complete-chord timestamps. Reconsider raw source attribution only if the shared transport later
  emits distinct key codes/metadata or exposes a documented source-event bridge without competing
  for the device grab.

## Current accepted boundary at the end of the audit

The installed app at the accepted checkpoint is VoiceInk++ v2.0.236. Commit `fb3ead7` is the
verified implementation for ordinary uninterrupted Primary delivery:

- Primary starts and stops in the same continuously keyboard-focused app.
- A monotonic external-app activation generation and the start PID remain unchanged.
- `focusedAtStop` uses the live caret, guarded ordinary Command-V, and one immediate HID Return.
- It does not require exact AX capture, text read-back, focus restoration, semantic Send,
  background preparation, retry, or a visible verification result.
- Switching away, including switching away and back, rejects this compatibility path.
- `recordingStart` and `focusedDuringTranscription` structurally cannot enter it.

The live v2.0.236 trace contained:

```text
destination=focusedAtStop ... primaryContinuity=true
paste: primary current-input compatibility selected ... exactCaptureRequired=false
paste: primary current-input command completed result=commandPosted
paste: primary current-input immediate HID auto-send issued=true verification=notRequired
```

Ethan observed the paste and submission working. This proves that narrow Primary case. It does **not**
prove exact background paste/Send, Next-while-recording, second-chance background submission,
Telegram, Claude Code, Chrome, Notion, or another OpenAI app/build.

The three route contracts remain:

| Physical action | Destination | Status |
| --- | --- | --- |
| Primary again while recording | `focusedAtStop`; uninterrupted same-app may use live-caret compatibility | Contract accepted; uninterrupted v236 path live-proven |
| Next while recording | `recordingStart` | Contract accepted; universal background delivery unresolved |
| Primary normal stop, then Next while newest result is transcribing | `focusedDuringTranscription` plus that target's complete Mode | Contract and atomic Mode fix accepted at `1eabb1b`; universal background delivery unresolved |

The uncommitted v234–v236 SkyLight/authenticated-Return source in the candidate worktree is not an
accepted background implementation. It must not be smuggled into policy merely because the same
installed v236 binary contains it; the accepted v236 trace returned through the separate Primary
compatibility branch before that experiment ran.

### Post-audit v2.0.243 checkpoint: Primary accepted, latch rejected

On 2026-07-20, session reconstruction identified v2.0.238 commit `bfef0e4` as the last user-accepted
Codex background-delivery baseline. Commit `5475ef2` rebuilt that source in isolation as v2.0.243,
adding only the audited `/Applications/ChatGPT.app` 26.715.52143 build-5591 tuple and tuple tests.
Later Telegram, Terminal, and Claude delivery changes are absent.

The signed build is a checkpoint because Ethan confirmed its normal Primary `focusedAtStop` route
works. It is **not** an accepted latch build. A physical Codex `focusedDuringTranscription` attempt
captured the exact composer, inserted into it while VS Code remained frontmost, resolved the bounded
FooterActions Send control, and issued one targeted Send action. The post-action composer became
unreadable and the visible message did not submit. This is another proof that action issuance plus
unreadable verification cannot be promoted to success. Both Codex Next routes remain unresolved.

The same checkpoint captured Telegram's foreground `AXTextArea`, but a second-chance run and a
Next-while-recording run both failed before insertion with `Background exact-input preparation could
not resolve the saved window`. Telegram is therefore the next isolated compatibility target. Do not
change the accepted Primary path, fold later cross-app code into this checkpoint, or add a blind Send
retry. Reconsider latch support only after a route-specific trace and explicit visible result agree.

### Post-audit v2.0.245 Telegram boundary: both background Next routes accepted

On 2026-07-21, signed v2.0.245 at `99a596b` preserved v2.0.244's pinned Telegram 12.9 build-282526
visual-header identity and added only one Telegram-specific submission primitive. After a fresh
exact-chat visual revalidation, it posts a HID-system modifier boundary, Return down/up, and live
combined-session modifier restoration to Telegram's PID. This is not the rejected ordinary
two-event process-targeted Return and is never a generic fallback.

Two disposable Saved Messages traces now agree with Ethan's visible result:

- Next while recording selected `recordingStart`, prepared `visualIdentity=true`, verified exact
  background insertion, and finished with `route=telegramTargetedHIDReturn` and
  `verification=verifiedCleared` while Terminal remained frontmost.
- Primary stop followed by Next during transcription selected `focusedDuringTranscription` and
  produced the same verified, non-activating result.

This accepts those two routes only for the pinned Telegram tuple/layout with Screen Recording
permission and a freshly matching visual identity. Foreground Primary and the wrong-chat digest-
mismatch scenario remain physically untested. Any tuple/layout drift, missing permission, identity
mismatch, focus theft, non-cleared composer, retry, or fallback rejects the route.

## Version-by-version evidence map (13–19 July 2026)

This chronology exists because “the working version” was repeatedly misidentified by build-number
proximity. It is an evidence index, not a sequence of increasingly correct releases. Several builds
were dirty, build 203 was reused, and later versions often regressed an earlier narrow success.

| Phase / version | Mechanism or intent | Observed evidence and verdict |
| --- | --- | --- |
| Pre-session contract | `cba45ba`, then `1eabb1b`, established transcription-time retarget plus atomic input/Mode ownership | Accepted behavioral contract; preserve `secondChanceRetargetCarriesAutoSendUntilDeliveryResolvesIt` |
| Rejected toggle | `671b4c7` made Next toggle destination ownership | Rejected and exactly reverted by `bed22b7`; never resurrect it |
| Early background events | `b694eac` process-targeted Command-V; `744c2ce` process-targeted Return | Both were accepted by macOS and ignored by Electron/VS Code; proven failures |
| v2.0.203–205 | Exact-location foundation, mirrored HUD, version UI, and multiple build-203 artifacts | Useful narrow ancestry, but artifacts were not consistently reproducible and build 203 is not an identity |
| v2.0.206 | Native source `96e494e`; exact-location rollback floor later restored by `b2aeaa2` | Background Codex insertion/Return worked in a bounded observation, with false verification; not universal Send proof |
| v2.0.207 | `86b50c2` plus a broad dirty delivery/focus/Terminal rewrite | Named tests passed, but latency, incomplete app proof, and overlapping installation made the release unacceptable; rejected wholesale |
| v2.0.208 | Added Claude handling and surface-specific verification | ChatGPT exact paste could work, foreground Return could insert a newline, background Send was unavailable, and focus/latency regressed; rejected |
| Rollback | `b2aeaa2` restored native source exactly to `96e494e`; main docs `413137d` recorded the rejection | Signed v206 restored and verified; accepted rollback boundary |
| v2.0.209 | Removed required rendered echo, classified clear/newline/unreadable, removed unsafe retry | Some ChatGPT/Terminal runs appeared to work; Codex could submit with a false warning; Telegram failed re-resolution; mixed only |
| v2.0.210 | One bounded background session, strict Telegram context, restricted semantic Send | Telegram attempts remained foreground and did not prove background delivery; latency remained; architecture lessons only |
| v2.0.211 | Short Telegram anchors and capture refinements | G HUB's modifier chord exposed `AXGroup`/`AXWebArea`; exact target was lost and no verified sender was found; regression |
| v2.0.212 | Larger capture/scope/focus/Telegram hardening | Signed/tested source existed, but no accepted installation/live result before work moved on; unverified |
| v2.0.213 | Suppressed only the shortcut-completing modifier event and forwarded releases | Intended to repair v211; 46 tests passed, but physical G HUB proof was still pending; strong static evidence only |
| v2.0.214 | Silence/proxy handling and current-input repair | First paste regression improved, but ChatGPT paste/Return reliability remained incomplete; mixed |
| v2.0.215 | HID-state Command-down then V-down | Electron replaced/reparented the wrapper between events and the safety preflight cancelled; proven transport regression |
| v2.0.216 | Restored the prior foreground Cmd-V event source with exact focus preflights | Foreground paste recovered; auto-send remained separate and unresolved; narrow mechanism boundary only |
| v2.0.217 | Optimized selected-task/no-caret scan | Focused ChatGPT Primary paste worked, then the version was rolled back during broader work; do not extrapolate to background Send |
| v2.0.218 | Expanded no-caret/background work | All 53 named tests passed while live Codex background submission still did not fire; physical Send failure |
| v2.0.219 | Exact flag off; base VoiceInk current-focus compatibility; Next passes through | Ethan confirmed current-input Codex worked; accepted compatibility escape hatch only |
| v2.0.220 | `13fb3a9` integration lineage | With exact off, no target was captured and the HUD showed warning; OpenAI tuples were stale and exact Send stayed unproven |
| v2.0.221 | `744b7d1`; hid the locked slot in compatibility and audited newer tuples | Hidden slot was explicitly rejected; exact-on capture failed bounded fingerprinting; tuple evidence only |
| v2.0.222 | `e9ed1f6`; separated ChatGPT host artifact from embedded Codex product | Product/host distinction is valid, but selected-task scope remained unresolved and exact delivery was not live-proven |
| v2.0.223 | `f06399b`, docs `610752d`, UI lineage `3c44ebc` | Real trace logged `incomplete bounded context fingerprint`, `recordingStart targetCaptured=false`, then clipboard fallback; warning was genuine |
| v2.0.224 | `3639f60`, docs `c10ad6c`; relaxed description/placeholder pairing | All 56 named tests passed; live trace repeated v223's fingerprint failure; hypothesis disproven and exact mode disabled again |
| v2.0.225 | v206-based branch beginning `9da9fc5`, then focus-session work | Became the experiment base; no complete accepted exact background Send result; do not call the version successful as a whole |
| v2.0.226 | Focus lifecycle around `c439317` | Correct Codex target captured, but legitimate inactive `focused element = absent` was treated as failure; regression |
| v2.0.227 | Accepted explicit absent prior focus and kept cleanup safety | Paste worked, but semantic scans cost 1–3 seconds and accepted events did not submit; paste improvement, Send failure |
| v2.0.228 | `2c33cf0`; fast exact-focus-guarded foreground HID Return | First test lacked a target; later evidence supports foreground transport only when the saved composer owns real keyboard focus |
| v2.0.229 | `c2a05bc` lineage | Replaced/lost wrapper after Return became indeterminate instead of a visible failure; useful verification rule, not Send proof |
| v2.0.230 | `76afaea`; recognized clear/placeholder/reset and unrelated status | Foreground trace looked non-failing without a preserved user verdict; background semantic Send still failed; mixed |
| v2.0.231 | `9fef647`; traversed Chromium navigation-order children | Exact background insertion worked and foreground stayed unchanged; semantic Send remained unavailable; split result |
| v2.0.232 | `be4f6ec`; bounded Send diagnostics | Trace showed `auditedUnlabelled=0`; diagnostic evidence only |
| v2.0.233 | `6d93b36`; exact tuple plus audited unlabelled idle button | Background paste succeeded and `AXPress` returned success, but the composer stayed unchanged; proven action/result gap |
| v2.0.234 | Uncommitted SkyLight-authenticated Return | One run failed before paste; another pasted then produced newline/non-empty `modifiedWithoutSubmit`; proven semantic failure |
| v2.0.235 | Continued dirty SkyLight work plus a Primary compatibility fast path | Installed without a clean accepted background result; build does not identify a reproducible source snapshot |
| v2.0.236 | `fb3ead7` implementation, `f9b13c4` docs, plus dirty v235/SkyLight source | Primary current-input compatibility traced and Ethan observed it working; both Next routes and the complete binary remain unproven/unreproducible |

The table deliberately separates source, tests, installation, traces, and user-observed behavior.
No row may be promoted merely because a later build reused part of it.

## Terminology and route misunderstandings

### Treating Next as a destination toggle

- **State:** REJECTED.
- **Attempt:** Commit `671b4c7` made Next Track toggle a paste destination on and off.
- **Observed result:** It contradicted Ethan's timing-based workflow and made later agents interpret
  the same physical button as multiple undocumented toggles.
- **Resolution:** `bed22b7` reverted it. `TERMINOLOGY.md` now defines Next as one action whose route is
  selected by lifecycle timing.
- **Do not retry:** Do not add an on/off destination state. “Latch,” “retarget,” and “second chance”
  do not mean toggle.

### Passing Next Track through while the recorder bar is still visible

- **State:** REJECTED.
- **Attempt:** Pass Next Track to media as soon as no session remains eligible for a destination
  change, even though a recorder/transcription bar is still visibly active.
- **Observed result:** A press Ethan intended as a latch could become Next Song because delivery
  crossed its internal cutoff or a session had already consumed its one latch. The visible bar still
  told him that the physical control belonged to VoiceInk++.
- **Resolution:** The visible recorder bar is now the strict ownership boundary. Eligible presses
  perform their normal route; ineligible visible-bar presses are consumed no-ops. Media pass-through
  resumes only after the bar is hidden.
- **Do not retry:** Do not make internal eligibility or the exact-delivery feature flag leak a
  visible-bar Next press to Music, Spotify, or another media app.

### Merging recording-start and second-chance routes

- **State:** REJECTED as a mental model; accepted fix at `1eabb1b`.
- **Attempt:** Several iterations treated “Next” as one generic saved-input behavior and allowed the
  locked target or Return Mode to be recomputed later.
- **Observed result:** The icon could show the chosen app while delivery used a different app's
  current Mode, or the target disappeared as transcription began.
- **Cause:** Input identity and target Mode/auto-send were sourced at different times.
- **Resolution:** `RecordingPasteTarget` owns the input and complete Mode atomically. The pipeline
  freezes the newest eligible target before destination-dependent post-processing.
- **Do not retry:** Never read formatting, enhancement, output, or auto-send solely from the global
  current Mode after a destination has been chosen.

### Falling back from Primary normal stop to the recording-start input

- **State:** REJECTED.
- **Attempt:** Use the older known recording-start target when stop-time capture/verification failed.
- **Observed result:** A normal Primary stop could paste into an old input that Ethan did not invoke.
- **Do not retry:** `focusedAtStop` never falls back to `recordingStart`. In the uninterrupted
  v236 case it follows the live caret; after any app activation it uses only the exact stop-time
  input or fails visibly and preserves the transcript.

### Inferring hardware controls from “forward,” G5, Mouse Button 4, or Mouse Button 5

- **State:** REJECTED.
- **Attempt:** Treat conversational aliases or G HUB card IDs as proof of a physical control.
- **Observed result:** Agents confused the Primary macro with the distinct Next Track assignment.
- **Accepted evidence:** The G502 X LIGHTSPEED `Desktop: Default` profile maps the upper thumb
  control's `speech to text` Shift-Control-Option macro to Primary and a separate explicitly labelled
  `Next Track` control to Next.
- **Do not retry:** Verify the active G HUB profile, software/onboard mode, resolved assignment
  diagram, and VoiceInk++ shortcut. Raw G-numbers are not identities.

## Target capture and identity failures

### Focusing ChatGPT's main composer during tentative recording-start capture

- **State:** REJECTED after the v2.0.281 Primary secondary-field regression report.
- **Temptation:** When recording begins in an audited ChatGPT window with no exact caret exposed,
  find the one proven lower main composer and set `AXFocused = true` so a possible later recording-
  time Next press already has an exact target.
- **Observed failure condition:** Recording-start capture runs before VoiceInk++ knows whether Ethan
  will stop with Primary or Next. The focus setter could therefore move the keyboard caret away from
  an annotation note or another secondary field to the main composer even though the eventual
  Primary route correctly discarded all exact destination state and used ordinary Command-V.
- **Use instead:** Keep tentative recording-start capture read-only. Preserve a genuinely focused
  exact secondary editor through the passive pre-chord snapshot; when no caret exists, tentatively
  identify one uniquely proven main composer without activation or any AX setter. Only a physical
  Next route may later prepare and use that saved exact composer.
- **Reconsider only if:** The focus mutation happens after the physical Next route has irrevocably
  selected exact delivery and every same-app/different-input guard still proves Ethan's current
  keyboard field will not be disturbed. Never restore it to tentative start capture.

### Saving only an application instead of an exact input

- **State:** REJECTED as a universal solution; bounded fallback only for the documented
  recording-start Electron case.
- **Attempt:** Remember a bundle/PID and later ask the app for whichever input is internally focused.
- **Observed result:** It cannot distinguish two inputs in the same app, another tab, another task,
  or a reused editor wrapper. The right app icon can therefore look correct while the destination is
  not owned.
- **Do not retry:** A saved app is not a saved composer. Promote any allowed app-only fallback to one
  exact, replay-safe wrapper before mutation or fail closed.

### Requiring an editable AX element for ordinary same-app Primary delivery

- **State:** SUPERSEDED by `fb3ead7`.
- **Attempt:** Make stop-time exact AX capture/read-back a prerequisite even when Ethan never left the
  app and the live keyboard caret was correct.
- **Observed result:** Electron transiently exposed `AXGroup` or no editable wrapper; ordinary
  dictation copied to the clipboard, delayed Return, or showed false errors.
- **Resolution:** The uninterrupted Primary compatibility path uses app continuity rather than input
  identity. Exact capture remains mandatory for the routes that claim to preserve a saved input.
- **Do not retry:** Do not pull the exact/background engine back into the uninterrupted Primary path.

### Treating away-and-back as uninterrupted foreground use

- **State:** REJECTED.
- **Attempt:** Compare only the start and delivery PIDs.
- **Failure:** Ethan could leave the app, change work, then return; matching final PID did not prove
  the live caret remained the intended one for the whole recording.
- **Resolution:** Use a monotonic external-app activation generation as well as PID and recheck it at
  each irreversible boundary.
- **Do not retry:** PID equality alone is insufficient continuity evidence.

### Over-strict OpenAI context fingerprints in v2.0.223/v2.0.224

- **State:** REJECTED.
- **Attempt:** Require a complete bounded task/window/scope fingerprint before accepting the real
  ChatGPT-hosted Codex composer. v224 relaxed description/placeholder matching but retained the rest
  of the gate.
- **Observed result:** Live traces captured the correct `AXTextArea` and app icon context, then logged
  `Exact-input capture rejected incomplete bounded context fingerprint`; `recordingStart` was cleared
  and delivery copied to the clipboard. All 56 named v224 tests still passed.
- **Lesson:** Tests and offline ASAR strings did not model the live missing fingerprint field.
- **Do not retry:** Do not claim a fingerprint fix until a real start trace proves
  `targetCaptured=true`, exact insertion, one verified Send, and unchanged foreground.

### Accepting a stable or UUID-shaped wrapper as task/tab identity

- **State:** REJECTED.
- **Attempt:** Treat renderer editor/window identifiers or wrapper equality as enough to survive tab,
  task, or chat changes.
- **Failure:** Chromium/Electron and Telegram can reuse wrappers across logical contexts.
- **Do not retry:** Revalidate independent semantic context at capture and irreversible mutation/action
  boundaries. Empty AX context is not identity. Telegram requires matching readable AX chat anchors
  or the narrowly audited visual-header digest described below; wrapper shape and focus never suffice.

### Conflating an absent prior focused element with an AX read failure in v2.0.226

- **State:** REJECTED; corrected in the v2.0.227 candidate.
- **Attempt:** Make every missing focused-element snapshot fail background focus preparation.
- **Observed result:** v226 showed the correct locked app icon but refused delivery with “couldn't
  focus the recording-start input.” Electron's explicit no-previous-element state was legitimate.
- **Do not retry:** Model `value`, `absent`, and `AX read failure` separately. Absence can own a valid
  cleanup path; read failure still fails closed.

### Continuously polling or recapturing focus

- **State:** REJECTED.
- **Attempt:** Continuously chase the currently focused element rather than capture at the physical
  route decision and freeze it per session.
- **Failure:** It converts Ethan's later clicks into destination changes and makes diagnostics race
  with normal computer use.
- **Do not retry:** Capture at recording start, Primary stop, or eligible transcription-time Next.
  Treat subsequent focus changes as user input, not noise to overwrite.

## Paste transport failures

### Stripping literal `&#x20;` in VoiceInk++ output

- **State:** REJECTED by source and persisted-result evidence on 2026-08-24.
- **Temptation:** Remove a trailing `&#x20;` in VoiceInk++ before paste, or repair it after Return,
  because the entity appeared immediately after a VoiceInk++ paste and Codex auto-send attempt.
- **Observed failure condition:** The correlated VoiceInk++ history row ended with ordinary text and
  contained no entity, non-breaking space, or trailing space. `CursorPaster` also exposed only its
  plain-string payload. The installed Codex renderer contains the Markdown boundary-space encoder,
  and upstream Codex issues reproduce literal `&#x20;` during draft/history restoration without
  VoiceInk++. A VoiceInk++ replacement would therefore operate before the mutation exists.
- **Use instead:** Keep exact transcript bytes unchanged and fix/update the destination composer's
  serialization/restoration boundary. Diagnose future cases by comparing the VoiceInk++ persisted
  final with the destination draft before changing Primary paste or Return.
- **Reconsider only if:** A correlated VoiceInk++ history row or owned pasteboard lease already
  contains an entity that was absent from the provider final, with the destination editor excluded
  as the mutating boundary. Any cleanup must then be provenance-aware so legitimate literal code is
  never rewritten.

### Clipboard-mutating selected-text capture during recording-context setup

- **State:** REJECTED after a physical rapid-recording regression in v2.0.285.
- **Attempt:** Let SelectedTextKit's `.menuAction` strategy snapshot the global pasteboard, issue
  Copy, poll for a change, and restore its snapshot while VoiceInk++ independently finalized and
  delivered older Primary transcripts.
- **Observed result:** An older transcript's legitimate pasteboard write satisfied the selection
  poll. The selection task then restored its stale snapshot during `CursorPaster`'s pre-paste delay,
  and the unguarded Command-V pasted that stale value even though recording and transcription
  lineage were correct.
- **Resolution:** Recording-context selected-text capture is clipboard-free (`.accessibility` and
  `.appleScript` only). Foreground paste owns a unique marker, text, and pasteboard generation,
  revalidates that lease before Command-down and V-down, serializes every VoiceInk foreground paste,
  and reacquires at most once before failing closed.
- **Do not retry:** Do not restore `.menuAction`, `.shortcut`, or `.auto` to recording-context
  capture unless the selection mechanism can prove it never mutates the global pasteboard. Generic
  pasteboard restoration timing is not a substitute for transaction ownership.

### `CGEvent.postToPid` Command-V (`b694eac`)

- **State:** REJECTED.
- **Attempt:** Paste to the saved background process without activating it by targeting Command-V at
  the PID.
- **Observed result:** macOS reported the event posted, but VS Code/Electron did not paste. Logs
  falsely looked successful while the transcript never appeared.
- **Do not retry:** Background exact text uses bounded Unicode/direct Accessibility only inside a
  verified exact-input session. Foreground compatibility may use normal system Cmd-V because the
  actual keyboard caret owns focus.

### AppleScript/System Events as background paste

- **State:** REJECTED.
- **Attempt:** Run `System Events` Command-V while another app remained active.
- **Failure:** System Events targets the system keyboard focus/frontmost surface, not an arbitrary
  saved background input.
- **Do not retry:** AppleScript is not an addressing primitive. It is legitimate only for a surface
  that already owns real system keyboard focus and only when the route's safety gate proves that.

### Synchronous System Events auto-send on MainActor

- **State:** REJECTED for every foreground delivery route.
- **Attempt:** Cache an `NSAppleScript` Return command and call `executeAndReturnError` directly from
  the MainActor delivery path.
- **Observed result:** In signed v2.0.303, the shared macOS System Events process was already wedged
  behind an unrelated Accessibility script. GPT Live finalized and Command-V succeeded, but each
  synchronous Return then blocked VoiceInk++ for roughly the full 120-second Apple Event timeout.
  The HUD remained on Transcribing and the shortcut event tap was disabled. Restarting VoiceInk++
  did not repair the shared System Events process.
- **Do not retry:** Run System Events auto-send off MainActor through `BoundedAppleScriptRunner` with
  the one-second deadline, terminate its helper at expiry, and treat timeout as an indeterminate
  one-shot Return. Never retry through CGEvent or another transport after that timeout. This remains
  a freeze-containment rule for exact foreground routes that still use System Events; it is not a
  sufficient Primary isolation boundary.

### A bounded `osascript` helper as Primary isolation from shared System Events

- **State:** REJECTED for `primaryCurrentInput` auto-send; v2.0.304's one-second helper guard was a
  useful freeze mitigation but did not isolate later Primary requests from the shared daemon.
- **Attempt:** Keep Primary Return on System Events, run it off MainActor, and terminate the client
  helper when its one-second deadline expires.
- **Observed result:** An unrelated Codex task asked System Events for Rekordbox's `entire contents`.
  The singleton daemon remained recursively wedged in an Accessibility traversal. Killing
  VoiceInk++'s timed-out helper could not cancel the Apple Event already executing server-side, so
  subsequent build-311 Primary Returns queued or failed even though paste continued to work.
- **Do not retry:** Primary owns the current system keyboard focus, so after the fixed settlement
  interval issue exactly one ordinary HID Return down/up directly. Do not put Primary back on System
  Events, do not enumerate Accessibility, do not classify the app, and do not retry an indeterminate
  Return. Keep exact Next routes surface-specific and separately guarded.

### Setting an entire generic `AXValue`

- **State:** REJECTED for generic/rich editors.
- **Attempt:** Reconstruct the full current value plus transcript and set it directly.
- **Risk/failure:** It can flatten rich text, damage Notion block semantics, overwrite concurrent
  edits, or target a reused wrapper.
- **Do not retry:** Use `AXSelectedText` only when settable and verified, or bounded targeted Unicode
  within an exact session. Fail closed for rich/contenteditable surfaces without a proven insertion
  primitive.

### Long targeted Unicode after only one initial identity check

- **State:** REJECTED.
- **Attempt:** Prove the context once, then type an arbitrarily long transcript while Ethan remains
  free to change tabs/tasks/chats.
- **Failure:** The logical context can change mid-stream while PID/window/editor wrappers remain.
- **Do not retry:** Run the expensive semantic resolver before, at bounded checkpoints, and after;
  run cheap exact PID/window/editor/focus checks per chunk. Never log the content.

### Mutating before opening the one bounded internal activation session

- **State:** REJECTED, especially for Telegram.
- **Attempt:** Strictly re-resolve a background app's hidden AX tree before preparing its bounded
  internal activation state.
- **Observed result:** Telegram v2.0.209 exposed zero background window children, so resolution failed
  before the still-live exact editor could be assessed.
- **Boundary:** Preparation cannot weaken chat identity. Telegram still requires independent matching
  chat identity immediately before every mutation/action: readable AX anchors, or the exact audited
  visual-header digest below when the app publishes no readable AX context.
- **Do not retry:** Do not solve hidden trees by trusting internal focus or geometry alone.

## Return and Send failures

### PID-targeted Return (`744c2ce` and later variants)

- **State:** REJECTED as a general mechanism.
- **Attempt:** Address Return to the saved process after paste or after restoring another foreground
  app.
- **Observed result:** Electron/VS Code accepted the post at the macOS layer but ignored it. Logs said
  “posted” while the composer remained unchanged.
- **Do not retry:** Use a proven semantic action, a host-native exact session API, or ordinary HID
  only when the intended input actually owns system keyboard focus. No success claim without the
  surface verifier.

### Global HID Return after forcing the target foreground

- **State:** REJECTED as a background fallback; accepted only for the guarded current-foreground
  compatibility route.
- **Attempt:** Activate the saved app, restore the AX input, paste, wait, send a normal Return, then
  restore Ethan's later app.
- **Observed result:** Codex was dragged front and left there when restoration failed; Return could
  still be ignored. The settle delay added visible disruption without reliability.
- **Do not retry:** Never activate a background target. A normal HID key is valid only when the exact
  route already proves real keyboard focus without taking it from Ethan.

### `AXConfirm` on text areas

- **State:** REJECTED.
- **Attempt:** Invoke the Accessibility confirm action as a generic Return substitute.
- **Observed result:** `AXError.success` was returned while Codex did nothing.
- **Do not retry:** `AXConfirm` is not editor submission. Use only an app control whose semantics
  explicitly define Confirm for that control and still verify the surface result.

### System Events Return plus “humanized” CGEvent retries

- **State:** REJECTED as a generic OpenAI fallback chain.
- **Attempt:** Try System Events, then a delayed physical-looking key-down/up, then another Return if
  the text looked unchanged.
- **Observed result:** Different apps handled different steps; Electron sometimes inserted a newline,
  sometimes ignored both, and retries created duplicate-submission risk. Terminal accepting the key
  did not prove ChatGPT/Codex would.
- **Do not retry:** One irreversible action per proven route. A readable unchanged OpenAI composer
  may justify only the explicitly documented single retry while it still owns exact keyboard focus.
  Unreadable state never justifies a retry.

### Generic nearby semantic-Send traversal

- **State:** REJECTED as a universal solution; bounded labelled actions remain legitimate.
- **Attempt:** Traverse a large AX tree for a nearby button and invoke `AXPress`.
- **Observed result:** Traversal added one-to-three seconds of latency. Electron could return AX
  success without submitting. Candidates were unavailable when the tree exposed navigation-order
  children differently, and permissive matching risked Stop or remote buttons.
- **Do not retry:** Restrict discovery to a proven chat bundle and nearest shared composer container;
  require explicit Send/Submit semantics, same PID/window, bounded geometry, enabled state, press
  action, and a final boundary check. Verify composer clear/reset.

### Treating an unlabelled OpenAI square as Send

- **State:** REJECTED unless an exact audited app/version/build/Chromium tuple and idle state have
  been independently proven at the irreversible boundary.
- **Attempt:** Use uniqueness and geometry to infer that the only square beside the composer was Send.
- **Observed result:** Running tasks expose Stop in the same slot. ChatGPT and Codex also share a
  bundle identifier while differing in versions and UI structure.
- **Do not retry:** Label-read failure is not an empty label. Stop must always be rejected. Static
  ASAR evidence is a hypothesis, not live submission proof.

### Requiring rendered-message echo after submission

- **State:** REJECTED.
- **Attempt:** Require the submitted text to appear elsewhere in the AX tree after the composer
  changed or disappeared.
- **Observed result:** Return actually submitted, but virtualization/replacement made the rendered
  echo unreadable; VoiceInk++ played an error sound and showed a false warning.
- **Resolution:** Exact composer clear/reset is the authoritative chat verifier. Rendered-message
  echo is optional telemetry.
- **Do not retry:** Never make a remote rendered copy a required success condition.

### Treating unreadable post-state as failure

- **State:** REJECTED.
- **Attempt:** After one issued Return/press, interpret a missing/replaced AX wrapper as failed Send.
- **Observed result:** ChatGPT/Codex often replaced the composer on successful submission, producing
  a false red error and sound.
- **Do not retry:** `unreadable` is indeterminate telemetry after one irreversible action. Do not
  retry and do not show a false failure. A readable unchanged composer remains a real no-op; a
  newline/non-empty mutation is `modifiedWithoutSubmit`.

### Treating “changed” as “submitted”

- **State:** REJECTED.
- **Attempt:** Verify only that current text differed from previous text.
- **Observed result:** A Return could insert a newline, or optional-string comparison could treat nil
  as changed, and the verifier claimed success.
- **Do not retry:** Chat submission requires clear/reset. Preserve explicit states for verified
  clear, unchanged, modified without submit, and unreadable.

### Counting transcript occurrences for repeated phrases

- **State:** REJECTED as insertion or submission verification.
- **Attempt:** Count matching copies of the transcript in a composer, terminal buffer, or surrounding
  AX tree and infer success when the count increases.
- **Failure:** Dictation can intentionally repeat a phrase; the same text may already exist in the
  composer, scrollback, rendered message history, or a virtualized off-screen node. Wrapper
  replacement can also change the searchable tree without proving that this invocation inserted or
  submitted anything.
- **Do not retry:** Compare the exact target's bounded before/after state and use its surface-specific
  postcondition. Chat requires the exact composer to clear/reset; Terminal/iTerm require the bound
  native session's inserted text plus prompt-tail transition. Repeated text elsewhere is telemetry.

### SkyLight-authenticated PID Return in v2.0.234–v2.0.235

- **State:** REJECTED for background ChatGPT submission; later dirty implementation remains
  INCONCLUSIVE as a broader transport experiment.
- **Attempt:** Recreate a narrow part of Computer Use's background-focus architecture: prepare an
  internal activation session, attach a SkyLight authentication message to Return down/up, post to
  the exact audited ChatGPT tuple, then verify clear/reset.
- **Observed result:** A real v234 background attempt inserted into the intended composer, then the
  authenticated Return produced a newline/non-empty mutation and explicit
  `modifiedWithoutSubmit` instead of clear/reset. Other attempts failed before paste or had
  unavailable authentication/transport. Later dirty v235/v236 code was never independently
  accepted for the background route. The one accepted v236 test used the separate Primary
  compatibility branch.
- **Do not retry:** Do not describe this as a supported exception, commit the dirty experiment, or
  generalize it to Codex, another build, Command-V, text insertion, or other keys. Reconsider only
  with a disposable target and a trace proving exact insertion, one authenticated action, composer
  clear/reset, unchanged system foreground, no latency regression, and no fallback/retry.

## Focus and workspace failures

### Activating/raising the destination and restoring later

- **State:** REJECTED for background delivery.
- **Attempt:** Use `NSRunningApplication.activate`, `NSWorkspace.openApplication`, `AXRaise`, and AX
  focus setters to bring the saved target frontmost, then try to restore Ethan's app afterward.
- **Observed result:** Visible focus theft, app jumping/spazzing, inability to click the current app,
  failed restoration, and still-unhandled Return. A foreground-to-background race could reactivate
  the target after Ethan had already moved on.
- **Do not retry:** The user's current workspace is a hard boundary, not state to repair after the
  fact. Background routes must remain non-activating or fail closed.

### Rewriting app-internal focus for same-app/different-input delivery

- **State:** REJECTED.
- **Attempt:** Make latched input A internally focused while Ethan used input B in the same app, then
  restore B.
- **Failure:** The restoration cannot distinguish VoiceInk++'s focus from a newer user click and can
  overwrite legitimate interaction.
- **Do not retry:** Use direct verified insertion plus a proven semantic action only; never perform
  an app-internal focus rewrite in this case.

### Requiring Ethan's unrelated foreground PID to remain frozen

- **State:** REJECTED.
- **Attempt:** Abort background delivery whenever the app Ethan was using changed from A to B.
- **Observed result:** It defeated the product's “keep moving” workflow even though the saved target
  remained safely backgrounded.
- **Do not retry:** Prove that the target did not become frontmost and that the exact target identity
  remains valid. Ethan may switch among unrelated foreground apps during delivery.

### Repeated private activation-state probes after Computer Use refusal

- **State:** REJECTED and unsafe.
- **Attempt:** Recreate blocked Computer Use inspection with custom AX/private activation events
  against Ethan's live ChatGPT process.
- **Observed result:** Keyboard focus destabilized and ChatGPT apparently restarted.
- **Do not retry:** Treat tool refusal as a safety boundary. Use existing traces, offline bundle
  inspection, or a truly disposable target. Never probe Ethan's active Codex/ChatGPT task this way.

### Assuming Computer Use has a second independent macOS mouse/focus channel

- **State:** REJECTED mental model.
- **Attempt:** Infer from the visible agent cursor that the helper can type/click without macOS focus
  constraints and therefore VoiceInk++ can copy one reusable API.
- **Finding:** `VirtualCursor` is presentation/targeting state. `SyntheticAppFocusEnforcer` and
  `SystemFocusStealPreventer` are OpenAI implementation types, not documented Apple APIs. The helper
  combines AX, synthesized input, refetchable trees, PID/window addressing, private mechanisms, and a
  trusted local service.
- **Do not retry:** Public AXSwift/AXorcist wrappers do not supply the full architecture. Public CUA
  projects are audit sources, not drop-in proof for delayed exact VoiceInk++ delivery.

## App-specific negative evidence

### ChatGPT.app and Codex.app identity

- **State:** ACCEPTED BOUNDARY.
- Both can report bundle identifier `com.openai.codex`.
- Session failures were repeatedly attributed to “Codex” when the target executable was actually
  `/Applications/ChatGPT.app`.
- **Rule:** Persist/verify bundle URL or executable plus short version, build, and Chromium tuple.
  Never allowlist or interpret a trace from bundle ID alone.

### ChatGPT Option-Space floating composer

- **State:** PARTIALLY PROVEN, not universal.
- It can own real system keyboard focus while another app is still reported frontmost. Treating
  `NSWorkspace.frontmostApplication` alone as truth rejects legitimate foreground-key delivery.
- Background exact insertion and ordinary main-window submission results do not prove this
  non-activating surface.
- **Rule:** Prove its exact AXTextArea and real system keyboard focus; do not synthesize app
  activation merely because the workspace frontmost app differs.

### Telegram

- **State:** PARTIALLY ACCEPTED for both background Next routes on the pinned Telegram 12.9 build
  282526 Saved Messages surface in v2.0.245; generic mechanisms remain rejected.
- Telegram can hide its background AX children and reuse an editor wrapper across chats.
- v2.0.209 failed strict pre-preparation re-resolution. Relaxing to internal focus/geometry alone
  could paste into the wrong chat.
- `AXSelectedText` may be settable, but that proves mutation capability, not chat identity or Send.
- **Rule:** Require independent matching chat identity immediately before every mutation/action.
  Prefer readable AX anchors. Empty AX context may cross only the version-pinned visual-header gate
  below; unavailable permission, blank/protected capture, tuple/layout drift, changed digest, or
  mismatched anchors fails closed. Use the dedicated Telegram live-test procedure.

#### v2.0.244 audited visual-header reconsideration

- **State:** SUPERSEDED identity foundation. v2.0.245 retained this visual gate and replaced only
  the unavailable semantic-Send assumption with the separately proven Telegram HID sequence.
- **Changed evidence:** Telegram 12.9 build 282526 exposes a parentless exact `AXTextArea` and one
  enclosing same-PID window, but no readable selected-chat title in that window's AX descendants.
  The selected chat header remains visible in a fixed audited crop of that exact window.
- **Narrow mechanism:** Capture two stable samples at the input-decision boundary, retain only their
  SHA-256 digest and dimensions, and re-sample the same window before insertion and before one
  irreversible Send action. Require the retained exact editor/window structure, Telegram's
  own internal focus, unchanged background/no-focus-theft boundary, the audited app tuple/layout, and
  Screen Recording permission. Never retain or log screenshots, OCR, chat titles, messages, or crop
  bytes. `AXSelectedText` is one-shot; no error-triggered retry or generic background Return exists.
- **Disposable/live result:** v2.0.245 passed both `recordingStart` and
  `focusedDuringTranscription` in Saved Messages with composer clear/reset and unchanged foreground.
  The second disposable-chat digest-mismatch test and foreground Primary regression remain pending;
  v2.0.243 remains the rollback checkpoint.
- **Abandon condition:** Any unaudited tuple/layout, missing capture permission, unstable/blank image,
  digest mismatch, ambiguous window, focus theft, wrong-chat mutation, unverified Send, or Primary
  regression rejects this candidate without broadening it into generic Telegram or visual delivery.

#### Hashing Telegram's complete selected-chat header crop

- **State:** REJECTED as the replay identity for the pinned visual route.
- **Attempt:** Require one SHA-256 digest of the complete audited header crop, including Telegram's
  avatar, primary chat title, and lower status/activity row.
- **Observed result:** With the exact same window and dimensions, a privacy-safe probe observed eight
  different full-header hashes in roughly one second because the lower status/activity row changes
  independently of the selected chat. The same crop later became stable again, so a two-sample arm
  could still accept a transiently quiet row and then falsely reject the unchanged chat at delivery.
- **Resolution:** Keep the full crop digest only as drift telemetry. For the exact pinned Telegram
  12.9/282526 layout, replay identity hashes only the audited avatar plus primary-title row and still
  requires byte-for-byte equality, exact dimensions, the retained editor/window structure, Telegram
  internal focus, and fresh revalidation before every mutation/action.
- **Do not retry:** Do not widen the stable region back into status/activity pixels or replace the
  exact digest with fuzzy image similarity. Reconsider only after a new Telegram tuple/layout audit
  identifies a different stable semantic region and the wrong-chat fail-closed test passes.

### Terminal, iTerm, and Claude Code

- **State:** Surface-specific; do not infer from GUI chat apps.
- Terminal accepting ordinary Enter proved only that Terminal accepted it; it did not validate
  ChatGPT/Codex.
- PID/AX text followed by a separately addressed native newline can cross sessions/tabs.
- Apple Terminal has no proven exact-session paste-only API. iTerm can write with `newline false`.
- **Rule:** Capture stable window ID plus TTY/session ID and bind transcript plus Return to the same
  pair in one host-native operation. Verify prompt-tail transition. Mutable title and wrapper identity
  are insufficient; TUI/scrollback rewrites can be indeterminate and never justify retry.

### Claude Desktop versus Claude Code

- **State:** Do not conflate them.
- v2.0.209 logs suggested Claude Desktop exact background paste/Return worked in two attempts after
  the composer was genuinely focused; that is not proof for Claude Code in Terminal/iTerm/Ghostty,
  nor for another Claude Desktop build.
- **Rule:** Record the host surface and exact session identity. A Claude bundle allowlist or unit test
  without a live disposable trace remains unverified.

### Google Chrome

- **State:** Background exact paste not universally proven; auto-send normally disabled in Ethan's
  setup.
- Browser PID/window/editor identity does not prove a tab or site context. A reused renderer wrapper
  can point at another tab.
- **Rule:** Preserve a readable window/tab/document fingerprint. Do not enable Return merely to make
  a test easier.

### Notion

- **State:** NOT LIVE-TESTED in the required selected-card/editor scenario during the audited work.
- Generic `AXValue` mutation risks damaging rich block semantics and Ethan's real board.
- **Rule:** Use a disposable page/card only. Prove the exact card/property/block and sibling safety;
  otherwise report not tested and fail closed.

## Playback and media failures

### State-blind hardware play/pause for recording media

- **State:** REJECTED by earlier live playback failures and preserved by the signed v2.0.302
  built-in-speaker implementation.
- **Temptation:** On recording start and stop, emit the hardware-equivalent Play/Pause media key.
  It appears universal and avoids app-specific control.
- **Why it fails:** Play/Pause is a toggle, not an owned pause or resume. If nothing was playing,
  another app became current media, an earlier pause arrived late, or playback was already paused,
  the stop-side toggle can start media or change the wrong source. Event acceptance also provides no
  identity for the process or track VoiceInk++ actually paused.
- **Use instead:** Snapshot the output device at recording start and reserve one exact playback
  lease. For the MacBook built-in-speaker option, issue explicit Spotify pause/play only and retain
  the exact Spotify PID plus track identity. Transfer that lease across rapid recordings, restore it
  only when the final owner stops, and treat a reserved lease with no successfully paused source as
  no action. Keep the existing explicit MediaRemote/app route for the separately enabled general
  media setting; never add a HID-toggle fallback.
- **Reconsider only if:** macOS exposes a documented, non-toggle pause and play API with stable source
  identity that can prove the same owned source at both boundaries. A new generic hardware event is
  not new evidence.

## Voice-assistant listener-mute failures

### Third-party loopback driver plus aggregate microphone

- **State:** REJECTED before installation.
- **Failure:** The proposed BlackHole transport was a third-party loopback driver. Ethan explicitly
  rejected that architecture because prior system-audio loopback software audibly changed his
  output and he requires this feature to have no speaker/output role at all. The installer was
  closed before authorization; no driver file or package receipt was installed, the experimental
  VoiceInk++ source was removed, and the Scarlett 18i8 remained the 48 kHz default input, output,
  and system output.
- **Rule:** Never bundle, install, or silently revive BlackHole or another third-party loopback for
  VoiceInk++ listener suppression. Audio MIDI Setup aggregate devices only combine existing Core
  Audio devices; they do not create a software-fed microphone or insert a per-app silence gate.
- **Reconsider only if:** Ethan explicitly reverses the third-party-driver decision. A separate
  VoiceInk++-owned Apple Core Audio input device may be investigated, but it must expose no usable
  speaker/system-output route, preserve the physical source format where possible, and be physically
  proven not to change the default or rendered output before it is installed or advertised.

### ChatGPT Voice Accessibility polling and pointer fallback

- **State:** REJECTED.
- **Failure:** `AXPress` could report success against the ChatGPT Voice mute control without changing
  its state. The attempted pointer fallback then moved and clicked Ethan's real mouse, interrupting
  his work. No documented non-activating listener API was found, and the experimental consumer was
  never installed in the accepted VoiceInk++ or YouTube-helper artifacts.
- **Rule:** Keep assistant-listener suppression disconnected from RecordingActivityNotifier and the
  YouTube playback bridge. Never poll ChatGPT Accessibility, synthesize pointer movement/clicks, or
  globally mute macOS input; global input mute would silence VoiceInk++ itself.
- **Reconsider only if:** The exact assistant exposes a documented background API that controls only
  its own listener, the API is proven without focus or pointer theft on a disposable surface, and
  Ethan explicitly asks to revive the integration. The combined policy would then be
  `voiceInkRecordingActive || youtubeVideoPlaying`, but that policy is not an implementation.

### Bare `launchctl submit` for a delayed ChatGPT relaunch

- **State:** PROCESS FAILURE.
- **Failure:** Three one-shot restart attempts submitted `sleep 3|4; open -a
  /Applications/ChatGPT.app` as launchd jobs. Launchd inferred `KeepAlive`; when the originating turn
  aborted before cleanup, each job repeatedly activated ChatGPT about every ten seconds and amassed
  roughly 1,645 runs.
- **Rule:** Never use bare `launchctl submit` for a one-shot GUI relaunch. Use one bounded awaited
  delay followed by one launch when possible. If detachment is genuinely required, cleanup must be
  explicit and the exact label must be proven absent afterward; preflight future restarts for stale
  `com.ethansk.chatgpt-relaunch*` labels.
- **Reconsider only if:** A tested wrapper provably self-removes before exit and an independent
  postcondition confirms no submitted label or relaunch process remains after success, failure, or
  task interruption.

### VAD, playback state, music labels, or polished-text style as the sole intended-speaker gate

- **State:** REJECTED as standalone hard gates.
- **Failure:** VAD answers whether audio is speech, so it accepts a YouTube presenter. A music label
  does not reject a spoken podcast or news clip and can conflict with Ethan speaking over music.
  YouTube/media-playing state cannot distinguish simultaneous Ethan speech. A polished transcript
  style is content evidence after the damage, not source or speaker identity, and Ethan may
  intentionally dictate polished prose.
- **Rule:** Never delete or withhold recording audio solely because one of these signals fires. Keep
  the raw WAV and use them only as auxiliary scores around a proven digital playback reference/AEC
  and explicit local target-speaker enrollment. Uncertain regions fail open until a labelled
  physical corpus proves a stricter policy safe.
- **Reconsider only if:** A replacement signal independently proves either the exact reproduced
  playback source or Ethan's enrolled speaker identity, and overlap tests demonstrate that Ethan's
  concurrent speech is retained.

## Shortcut settings failures

### Clearing persistent shortcut storage for capture without a transaction

- **State:** REJECTED after physical v2.0.275 verification.
- **Attempt:** `ShortcutRecorder` removed the existing stored shortcut before opening its local key
  monitor so the old global binding could not fire while the user recorded a replacement.
- **Observed failure condition:** Escape, another recorder starting, view disappearance, validation
  failure, or model teardown canceled only the local capture. The earlier binding stayed deleted and
  the cleared tombstone remained; Cancel Recording then silently appeared to have been reset to its
  default Escape behavior.
- **Use instead:** Snapshot the exact unset/cleared/stored persistence state, temporarily clear the
  live binding, commit only a validated replacement, and restore the snapshot on every abandoned
  path while the capture still owns the cleared state. Do not overwrite a newer import/settings
  write, and do not re-validate a value that was already accepted before capture.
- **Reconsider only if:** shortcut monitoring gains a proven non-persistent suspension API that
  prevents the old global binding from firing during capture without mutating stored preferences.

## Recorder HUD and feedback regressions

### Assuming 3,000 characters fill every recorder display

- **State:** REJECTED as a sizing assumption; removed from build 366 source (installed build 365 still had it at diagnosis).
- **Failure:** `transcriptHeight` and `typingHeight` jump straight to their maximum above 3,000 characters. A Mini AppKit probe at the production 18pt font and 656pt preview width measured 919pt on both sides of the threshold, while the current branch jumped from 919pt to a 1450pt cap at 3,001 characters. Ethan's long-dictation screenshot shows the resulting excess space.
- **Rule:** Preserve content-driven, screen-bounded growth without a count-based discontinuity. Cover speech and typing, scale and display bounds, and bounded measurement work; do not restore the rejected fixed-height layout.
- **Reconsider only if:** the shortcut is gated by a proven actual-layout bound for the current width/font/scale, so crossing it cannot enlarge the panel beyond the measured content or introduce a jump.

### Appending selection preview below speech inside one auto-scrolling live transcript

- **State:** REJECTED in installed build 331 after Ethan selected text in Codex while recording.
- **Failure:** The mini/notch HUD appended a potentially long selection as a permanent tail after speech. Every speech update scrolled to that tail, making live recognition appear absent even when provider partials arrived.
- **Rule:** Never append an unbounded selection as a fixed tail. Keep selected excerpts compact and in their capture-time position between speech segments; scroll to the newest composed content on either speech or selection updates. Keep provisional words HUD-only. The original 56-point envelope was a build-333 constraint; Ethan explicitly replaced it with screen-bounded vertical growth on 2026-09-24.
- **Reconsider only if:** a different layout proves the newest speech remains readable with long selections on both mini and notch panels during live updates.

### Pinning only the latest selection above live speech

- **State:** REJECTED in installed build 332 by Ethan's real recording with a second Codex highlight; the final pasted sequence was better but the black preview was not.
- **Failure:** A separate 18-point top strip exposed only `latestSelectionPreview`. Each new highlight replaced the earlier one and appeared above speech rather than after what Ethan had said before selecting it. Passing ordering tests for final XML did not validate the HUD.
- **Rule:** Publish the per-session reference list to the HUD and render bounded highlights in the same chronological flow as live speech. Re-scroll on both partial changes and newly captured selections; keep the final paste path independent. The original fixed-height requirement was superseded by Ethan's 2026-09-24 request for vertical growth.
- **Reconsider only if:** Ethan explicitly requests a separate latest-selection summary in addition to, not instead of, the chronological preview.

### Showing the HUD on only the activation monitor

- **State:** REJECTED; multi-monitor mirroring accepted.
- **Failure:** Ethan heard recording start but had to search another display for the bar.
- **Rule:** Mini and notch panels mirror the same recording sessions on every connected `NSScreen`.
  Per-screen notch geometry must remain local to each panel.

### Routine “Recording” text above the waveform

- **State:** REJECTED.
- **Failure:** It added clutter and was mistaken for warning/status content.
- **Rule:** Routine state belongs in waveform/icon affordances. Visible text above the bar is reserved
  for real warnings/errors.

### Hiding the locked destination when transcription begins

- **State:** REJECTED.
- **Cause:** Mini/notch views gated the icon on `.recording` even though the session still owned the
  target during `.transcribing` and `.delivering`.
- **Rule:** Keep the session's locked icon visible until success, failure, or cancellation; update it
  immediately after a successful second-chance retarget.

### Replacing a successful retarget icon change with a toast

- **State:** REJECTED.
- **Failure:** Text feedback was noisy and did not show which app the session now owned.
- **Rule:** A successful retarget switches/pulses the locked icon. Use selectable warning text only
  for a genuine failure.

### Collapsing current focus and locked destination into one icon

- **State:** REJECTED.
- **Failure:** One icon cannot answer both “where am I working now?” and “where will this session
  deliver?”
- **Rule:** Mode is left of the waveform. On the right, current focus is first and locked destination
  is second.

### Removing the warning/second icon to make a regression look cleaner

- **State:** REJECTED, observed around v2.0.222 compatibility work.
- **Failure:** The UI stopped disclosing that exact delivery had no owned destination. Ethan asked for
  the warning to be fixed, not hidden.
- **Rule:** Keep both slots. Exact disabled or genuine capture failure shows the warning icon.

### Treating the action pulse as persistent ownership

- **State:** REJECTED.
- **Rule:** The neon pulse is transient: Primary stop pulses current-focus; Next/latch pulses locked.
  Persistent outline belongs only to a real frozen exact destination, never the live current icon or
  an app-only preview.

### Removing or obscuring the running version

- **State:** REJECTED process/UI behavior.
- **Rule:** The recorder displays `v<marketing>` on row one and `.<build>` on row two immediately left
  of Stop. Every installed native binary receives a unique build number.

## Recording and transcription concurrency failures

### Accepting matching input format after an output-device round trip

- **State:** REJECTED as sufficient prepared-capture validity or startup acceptance.
- **Observed result:** During the build-321 incident, the Bose output disconnected immediately
  before a fresh Scarlett 48 kHz setup. Repeated recordings then connected GPT Live but delivered
  zero PCM; retained WAV metadata proved zero audio bytes. Restarting only VoiceInk++ restored
  real partials and non-zero chunks. The output-switch script changes output, not microphone input.
- **Rule:** Observe default input/output/system-output and device-list changes, force a fresh
  capture generation after route changes, and require actual PCM after AUHAL start. Defer hardware
  refresh during active/paused capture; never reset the shared audio system as an app workaround.
  Reconsider format equality alone only with a documented lifecycle guarantee and a passing real
  route-round-trip reproduction. A preparation log or unit-suite pass is not that evidence.

### Treating AudioDeviceID plus availability as prepared-AUHAL validity

- **State:** REJECTED for reusable capture preparation.
- **Observed result:** Rekordbox changed the selected Scarlett 18i8 from 48 kHz to 44.1 kHz while
  keeping the same device ID. VoiceInk++ reused its old prepared callback format, sent zero GPT Live
  chunks, and retained only a 4096-byte WAV header. Returning the device to 48 kHz made the same
  running app capture again, which isolated the stale-format boundary from provider and delivery.
- **Rule:** Snapshot and re-read the selected AUHAL input stream format plus device nominal rate
  before reuse. Treat a format notification as advisory, never write a preferred rate back to the
  device, and never tear down AUHAL during active capture; rebuild while idle or immediately after
  stop. Reconsider device-ID-only reuse only if Core Audio documents that a stable ID also freezes
  the complete stream format for the lifetime of the prepared unit.

### Streaming provisional text into destination-app ranges

- **State:** SUPERSEDED by Ethan's corrected HUD-only real-time contract; never physically accepted.
- **Attempt:** Commits `e19a123`, `459efb3`, and `2332296` added
  `RealtimeInputDraftSession`, destination-owned draft ranges, live partial insertion/migration, and
  cleanup so Soniox text could appear inside another app while Ethan was still speaking.
- **Why it is rejected:** It creates a second mutable transcript inside a destination app, adds
  focus/range/edit races to every streaming callback, and forces stop/destination changes to migrate
  or remove provisional text before final delivery. Ethan explicitly corrected the earlier request:
  partials belong only in VoiceInk++'s black recorder HUD, and stop performs one final paste plus
  auto-send through the already-selected Primary or Next route. The draft commits were not installed
  and physically accepted before that correction.
- **Resolution:** Branch from the pre-experiment lineage, publish streaming partials only through
  `RecordingSession.partialTranscript`, and keep exactly one `TranscriptionPipeline` final delivery.
  Preserve `realtimeStreamingRemainsRecorderHUDOnlyUntilFinalDelivery`.
- **Do not retry:** Do not restore the draft file, feature flag, destination ranges, migration, or
  cleanup under another name. Reconsider only if Ethan explicitly reverses the HUD-only product
  decision and a new proposal first proves disposable-app editing, route changes, cancellation,
  overlapping recordings, and final-delivery deduplication without touching his active workspace.

### Treating the retained queue tail as every in-flight job

- **State:** REJECTED.
- **Failure:** A serial queue that retains or cancels only its newest task does not prove that earlier
  work has stopped. Reset could clear that tail while an older provider or model task was still
  unwinding, then let a new generation reuse shared Whisper, FluidAudio, recorder, or streaming state.
  Cancellation is cooperative, so clearing the reference is not a drain barrier.
- **Resolution:** Retain every scheduled job until it exits, invalidate reset work with a monotonic
  generation, and keep new-generation jobs behind a barrier that awaits all cancelled old-generation
  tasks. Authorize delivery only when the immutable generation, queue sequence, recording-session ID,
  transcription ID, and normalized audio URL still match the registry.
- **Do not retry:** Never infer isolation from FIFO scheduling, one `tail` task, `Task.cancel()`, or an
  emptied sessions array. Require a test where cancelled A remains suspended, B is enqueued after
  reset, B cannot begin until A unwinds, and A can no longer authorize delivery.

### Reading mutable global recording configuration inside delayed work

- **State:** REJECTED.
- **Failure:** A fast stop or delayed transcription task could read the later global Mode, model,
  prompt, language, audio URL, recorder callback, or streaming session after another recording had
  already changed it. Queue ordering alone cannot repair a job whose inputs were rebound before it
  entered the queue.
- **Resolution:** Reserve each start synchronously, freeze all request and streaming inputs into that
  recording's job, and bind every stage to immutable lineage before any async boundary. A late
  streaming `prepare` may install its callback only while the same recording still owns the recorder.
- **Do not retry:** Do not let queued work reread `UserDefaults`, current Mode/model state, the current
  recorder callback, or a mutable "latest" session to reconstruct earlier job state. Prove two
  distinct jobs retain distinct identities, audio URLs, configurations, and injected results.

### Preloading or cleaning shared models through another live session

- **State:** REJECTED.
- **Failure:** Serializing only stopped-recording pipelines was insufficient. B could speculatively
  preload the process-wide Whisper/FluidAudio manager while A still transcribed, and A's completion
  or B's failure/cancel path could tear that same manager down while the other session still owned it.
- **Resolution:** Speculative preload is allowed only for the sole live session. Task-specific cleanup
  requires both zero remaining sessions and current retiring lineage; an in-progress cleanup is a
  start barrier. Full reset blocks new starts, cancels all jobs, awaits the reset-drain barrier, and
  only then releases shared model resources.
- **Do not retry:** Do not infer resource isolation from a serial pipeline if preload, failure, cancel,
  or cleanup lives outside that queue. Require the shared-resource policy regression and an overlap
  trace with no cleanup/preload crossing between A and B.

### Replacing the recorder callback and draining startup audio from a separate array

- **State:** REJECTED by concurrency analysis and focused interleaving tests on 2026-08-17.
- **Temptation:** Let the recorder's first callback append PCM to an array, later replace that
  callback with the live provider's sender, and copy or drain the array as a separate step.
- **Why it fails:** Callback replacement and array drainage are not one atomic ordering boundary.
  The audio thread can retain the old closure and append after the array was copied, losing that
  chunk from realtime, or a new live callback can send a later chunk before the copied startup
  chunks finish replaying. A lock around only the array does not serialize callback ownership.
- **Use instead:** Keep one recording-owned `RecordingStartupAudioRouter` callback installed for
  the whole recording. Its single lock owns both the bounded startup buffer and the live sink;
  activation replays every older chunk while holding that boundary, then exposes the sink to newer
  chunks. Any overflow rejects realtime and falls back to the complete saved WAV.
- **Reconsider only if:** The recorder itself exposes one proven atomic operation that replaces the
  callback and drains all earlier PCM in order, with concurrent tests for retained old closures and
  replay/live overtaking. Do not recreate the two-step array design under another helper name.

## Transcription provider configuration failures

### Scoping recent-transcript context by resolving the saved destination

- **State:** REJECTED by design on 2026-08-16, before implementation.
- **Temptation:** Make the recent-dictation prompt context "exact" by asking which app,
  window, chat, or document each earlier transcript was delivered into, so context never
  crosses conversations.
- **Why it fails:** Only the two Next routes own an exact input; Primary deliberately owns
  neither an exact input nor a destination Mode. Reading a destination merely to narrow a
  prompt would either invent a fourth source of destination state or push Primary through an
  Accessibility resolver, breaking the Primary isolation boundary in `AGENTS.md`. Chromium,
  Electron, Telegram, and Notion also reuse wrappers across logical contexts, so a resolved
  wrapper would not have proven "same chat" even if it were allowed.
- **Use instead:** Build 323 removes the former same-Mode/recency History fallback entirely;
  neither boundary proves conversation identity. Build 315 introduced a stronger boundary for a frontmost Codex host only:
  the current Codex process's primary selected-view event plus the exact matching local session
  JSONL. This is app-owned conversation identity, not a paste destination. Say plainly in the
  setting's help text that History is never sent and unknown task identity means no chat context. Keep the
  whole feature opt-in and off by default. The context source must continue to reference no
  destination, focus, paste, or `AXUIElement` symbol.
- **Reconsider only if:** Ethan explicitly asks for stronger scoping *and* a non-destination,
  non-Accessibility signal proves conversation identity. Never reuse `RecordingPasteTarget`,
  `FocusLockService`, or any exact-input resolver for prompt scoping.

### Inferring the active Codex task from recency, title, or shared Mode

- **State:** REJECTED by implementation audit on 2026-09-01.
- **Temptation:** Pick the newest Codex session file or database row, match a visible task title,
  or assume recent VoiceInk dictations with the same Mode belong to the Codex task receiving the
  next recording.
- **Why it fails:** Codex tasks can run and update concurrently, titles are mutable and non-unique,
  and one VoiceInk Mode intentionally spans apps and conversations. Any of those heuristics can
  silently send unrelated conversation text to OpenAI as prompt context.
- **Use instead:** Only while the verified Codex host is frontmost, read the newest `active=true`
  event for the current Codex process's visible primary renderer. Require its valid thread UUID to
  resolve to exactly one date-bounded native session file, then parse only bounded user/assistant
  message text. A later primary `active=false`, missing/ambiguous file, unreadable tail, or any
  identity failure must produce no Codex messages. Build 323 sends only static prompt plus
  Vocabulary then; the earlier History fallback is retired, not an identity-recovery mechanism.
  Never activate Codex, inspect its Accessibility tree, scrape the screen, or log thread/message
  content for this feature.
- **Reconsider only if:** Codex replaces the selected-view event/session format with a documented
  local active-task API. Update the exact parser and fail-closed tests before accepting that API;
  do not substitute a recency or title heuristic during migration.

### Assuming final Codex replies always have a channel field

- **State:** REJECTED by live build-323 follow-through on 2026-09-05.
- **Attempt:** Exclude assistant progress by requiring `payload.channel == "final"`.
- **Why it fails:** Current native rollout metadata uses `phase=final_answer` and
  `phase=commentary`, with no `channel` field. Channel-only synthetic tests passed but
  real final replies were excluded too; the app remained functional with user context only.
- **Use instead:** Build 324 accepts explicit native `phase=final_answer`, or the legacy
  `channel=final` only when phase is absent. Reject malformed, unknown and contradictory
  metadata. Test fixtures must follow the observed producer schema, not a guessed API shape.
- **Reconsider only if:** A verified new Codex producer changes that schema. Inspect metadata
  keys/enum values without exposing chat text and update the exact parser plus fixtures.

### Appending recent-transcript context to the shared provider prompt

- **State:** REJECTED by design on 2026-08-16, before implementation.
- **Temptation:** Compose the recent-dictation block straight into `TranscriptionPrompt`, or
  into `TranscriptionRequestContext.prompt`, because every provider already reads that field.
- **Why it fails:** `TranscriptionPrompt` is the single carrier for AssemblyAI, Soniox,
  Deepgram, Speechmatics, Whisper, and OpenAI-compatible custom endpoints, and the custom
  endpoint additionally encodes its `VOICEINK_CUSTOM_VOCABULARY` block there. Writing context
  into it would silently change every provider's request bytes, re-enable contextual prompting
  on providers deliberately left prompt-free, and interact with the custom vocabulary carrier.
  `WhisperPrompt.init()` also rewrites an empty English `TranscriptionPrompt` on launch, so it
  is not a safe place to store derived text.
- **Use instead:** Keep `prompt` as the untouched legacy value and add a separate
  `promptWithRecentContext` that only `model.provider == .openAI` reads. `nil` means "send the
  legacy bytes", which is also what an over-cap or ineligible composition returns.
- **Reconsider only if:** Another provider's contextual prompt is separately audited, capped,
  and physically tested, and Ethan asks for it on that provider.

### Treating an OpenAI transcription prompt as a numeral-format switch

- **State:** REJECTED by a physical `gpt-live-transcribe` test on 2026-08-01.
- **Temptation:** Put examples such as “one, two, three” to “1, 2, 3” in
  `TranscriptionPrompt` and describe the result as an OpenAI number-formatting setting.
- **Observed failure condition:** OpenAI accepted the real `prompt` field, but the live transcript
  still returned written number words. The documented prompt is contextual guidance, not a
  guaranteed formatter, and the transcription API exposes no numeral-normalization boolean.
- **Use instead:** Leave provider settings unchanged unless context itself is useful. If Ethan
  requests deterministic digit symbols, implement an explicit opt-in post-transcription formatter
  with tests for lists, uninterrupted digit strings, ordinals, quantities, dates, times, versions,
  currencies, and ambiguous prose before enabling it.
- **Reconsider only if:** OpenAI documents a dedicated numeral-normalization control and a live API
  test proves the exact spoken-number cases, or a bounded VoiceInk++ formatter is implemented and
  physically accepted.

### Opening GPT Live Transcribe as the Realtime session model

- **State:** REJECTED by the live API on 2026-07-29.
- **Temptation:** Connect to `wss://api.openai.com/v1/realtime?model=gpt-live-transcribe`
  because the provider selected that model for live transcription.
- **Observed failure condition:** The socket accepted authentication, but `session.update` failed:
  `gpt-live-transcribe` is a transcription model and cannot be the Realtime session model.
- **Do not substitute:** Opening the socket with `model=gpt-realtime-2.1` also fails because that
  creates a realtime conversation session, which rejects a transcription-type session update.
- **Use instead:** Connect to `wss://api.openai.com/v1/realtime?intent=transcription`; put
  `gpt-live-transcribe` only in `audio.input.transcription.model`. Require the synthetic provider
  probe to observe `session.updated`, at least one delta, and a non-empty completed event.
- **Reconsider only if:** OpenAI's official protocol and a real API probe both prove a new connection
  contract; changing only model availability or the in-session transcription payload is not enough.

### Clearing only `TranscriptionPrompt` before relaunch

- **State:** REJECTED.
- **Temptation:** Write an empty `TranscriptionPrompt` preference before restarting VoiceInk++ so
  AssemblyAI establishes a no-context baseline.
- **Observed failure condition:** `WhisperPrompt.init()` always calls
  `updateTranscriptionPrompt()`. For English, an empty value is replaced on launch by the inherited
  stock greeting `Hello, how are you doing? Nice to meet you.`, so clearing only the derived
  preference does not persist and silently enables irrelevant AssemblyAI contextual prompting.
- **Use instead:** Back up preferences and store an explicit English custom prompt whose raw value
  is non-empty whitespace. `WhisperPrompt` therefore selects it instead of the stock greeting,
  while `AssemblyAIStreamingProvider` trims it to `nil` and omits the prompt. Verify the saved raw
  prompt trims to zero characters. A future source fix may add a first-class explicit-empty state.
- **Reconsider only if:** `WhisperPrompt` distinguishes an explicitly blank custom prompt from a
  missing prompt, or AssemblyAI prompting is deliberately enabled with relevant reviewed context.

### Running a saved-recording AssemblyAI comparison beside live dictation without contention recovery

- **State:** REJECTED.
- **Temptation:** Stream all saved recordings sequentially and assume closing each harness socket
  is enough to avoid provider concurrency limits while Ethan continues using VoiceInk++.
- **Observed failure condition:** The first 20-recording run reached sample 12, overlapped a real
  VoiceInk++ AssemblyAI session, and failed with `Unauthorized Connection: Too many concurrent
  sessions`; without resume it would have resent and recharged every prior recording.
- **Use instead:** Await socket closure, yield with bounded backoff only for that exact transient
  error, and resume successful row IDs from the same mode-0600 report. Live dictation always wins
  contention; never stop or alter VoiceInk++ to make a benchmark finish.
- **Reconsider only if:** The account's verified concurrency contract changes and repeated
  simultaneous live-plus-harness sessions complete without rejection.

### Copying Deepgram's `en-GB` locale into Soniox

- **State:** REJECTED.
- **Temptation:** Soniox V5 recognizes English, so using Deepgram's regional `en-GB` value appears
  to be a way to configure Ethan's UK accent.
- **Observed failure condition:** Soniox's official language-hints and supported-languages
  documentation publishes ISO language codes and lists English only as `en`; it exposes no accent
  or regional-English parameter. VoiceInk++'s `SonioxProvider.languageCodes` likewise contains
  `en` but not `en-GB`, so model-language validation cannot preserve the regional value.
- **Use instead:** Keep Soniox on strict `en`. The multilingual English model handles accents
  internally. Soniox context may describe a domain, location, or audience, but arbitrary context
  is not a documented accent selector and must not be presented as one.
- **Reconsider only if:** Soniox officially documents a regional-English/accent parameter or a
  supported `en-GB` code for both `stt-rt-v5` and `stt-async-v5`, and the pinned LLMkit adapter
  transmits and verifies that exact setting.

## Verification failures and false confidence

### Unit tests passed, real app failed

- **State:** REPEATED PROCESS FAILURE.
- v2.0.208 passed 29/29 tests while ChatGPT paste succeeded and Send failed.
- v2.0.224 passed 56 named tests while the live composer still failed capture with an incomplete
  fingerprint.
- Mocked AX actions proved guard logic, not Electron handling.
- **Rule:** The required final evidence is a real disposable surface trace plus Ethan's observed
  result. Keep test claims scoped to what the test actually proves.

### Compilation mistaken for test execution

- **State:** REPEATED PROCESS FAILURE.
- Xcode's TestManager frequently built app/tests and then stalled without naming a test. XCTest can
  also print a zero-test preamble before the Swift Testing cases execute.
- Build 335's focused `-only-testing:VoiceInkTests/VoiceInkTests/testName` filters compiled but
  selected zero Swift Testing cases. The same names with `testName()` executed and passed.
- **Rule:** Canonical Xcode action first. If it stalls, preserve evidence and run the already-built
  bundle directly with correct app/framework paths. Require every expected test name and a real pass
  count. For this Swift Testing suite, include `()` in each focused test selector; reconsider that
  spelling only if a later Xcode-discovered identifier proves a different form executes the case.

### Reusing a stale direct-xctest bundle

- **State:** REJECTED.
- **Failure:** A passing old bundle can be reported against newer source.
- **Rule:** Prove the bundle was freshly built from the exact candidate. Record source commit/tree,
  derived-data path, and named output.

### Logs treated as destination proof

- **State:** REJECTED.
- **Failure:** `commandPosted`, `AXError.success`, or `targetCaptured=true` was repeatedly reported as
  working when the destination did nothing.
- **Rule:** Logs establish route/attempt. Surface-specific verification and user observation establish
  handling. Preserve `unreadable` as indeterminate.

### User interaction treated as contradictory noise

- **State:** REJECTED diagnostic behavior.
- **Failure:** Ethan was actively using the Mac; agents interpreted legitimate focus changes as
  inconsistent results or “repaired” them by stealing focus back.
- **Rule:** Check current logs after each physical reproduction. Treat user input as real. Prefer
  read-only evidence and announce any unavoidable focus-changing test.

## Build, signing, installation, and rollback failures

### Treating v2.0.207/v2.0.208 as an accepted cumulative rewrite

- **State:** REJECTED and rolled back.
- **Attempt:** Replace capture, focus, insertion, Terminal identity, semantic Send, verification, and
  fallback behavior together, then infer release readiness from 27/29 named tests and successful
  signing/install steps.
- **Observed result:** Recorder start/stop latency regressed, background ChatGPT Send remained
  unavailable, foreground Return could mutate rather than submit, repeated private focus probes
  destabilized/restarted ChatGPT, and the app matrix was never physically proved.
- **Resolution:** `b2aeaa2` restored native source exactly to the v2.0.206 `96e494e` baseline. Later
  work may reuse an individual safety constraint only after it is independently re-proven.
- **Do not retry:** Never resurrect the whole rewrite, cherry-pick it as a block, or cite its test
  count as accepted behavior.

### Editing source without replacing the running app

- **State:** REPEATED PROCESS FAILURE.
- **Failure:** UI changes appeared while delivery changes did not, or agents reasoned from source that
  was not the installed binary. Ethan repeatedly had to ask whether he was on the new version.
- **Rule:** Distinguish source, committed, built, signed, transferred, installed, launched, and
  live-confirmed. Never collapse these states.

### Reusing build 203

- **State:** REJECTED.
- **Failure:** `bf757cf` through `1eabb1b` and additional installed variants shared build 203 despite
  materially different delivery behavior. Later rollback searches by “the working 203” were
  ambiguous.
- **Rule:** Increment `CURRENT_PROJECT_VERSION` for every different installed binary and verify the
  visible badge plus checksum/CDHash.

### Re-signing the outer app without Automation entitlement

- **State:** REJECTED.
- **Failure:** A generic outer signature could pass nested verification yet silently strip
  `com.apple.security.automation.apple-events`, breaking Terminal/iTerm automation.
- **Rule:** Reapply `VoiceInk/VoiceInk.local.entitlements`, then require deep/strict verification and
  inspect the outer entitlement.

### Installing a merely ad-hoc-signed Release bundle

- **State:** PROCESS FAILURE, proven by build 336's first MacBook launch on 2026-09-24.
- **Attempt:** Archive the Mini's ad-hoc `xcodebuild build` output after deep/strict signature and
  outer-entitlement checks, then install it directly.
- **Observed result:** `open -g` returned success, but no process survived. The crash report named
  `DYLD Library missing` for `whisper.framework` because library validation rejected its signer
  identity in the outer process.
- **Rule:** On the Mini, sign the outer app and nested frameworks with the established stable
  `VoiceInk Local Signing` identity, explicitly retaining local entitlements, before archiving.
  Verify both authorities and an actual persistent MacBook PID after installation. Reconsider
  ad-hoc distribution only with a disposable MacBook launch proving nested framework loading,
  TCC persistence, and the same release boundary; deep/strict validity alone is insufficient.

### Raw recursive app-bundle transfer

- **State:** REJECTED.
- **Risk:** Bundle metadata, symlinks, or signatures can be damaged.
- **Rule:** Transfer a signed `.app` as an archive stream and verify version, signature, CDHash, and
  entitlement after extraction.

### Packaging the app from test-action DerivedData

- **State:** REJECTED by build-315 release inspection on 2026-09-01.
- **Failure:** The app host produced by `xcodebuild test` was deep/strict-signable but contained the
  injected unit-test bundle plus XCTest/Testing frameworks and support dylibs. Passing tests and a
  valid signature therefore did not make that host a clean install artifact.
- **Rule:** Run a separate ordinary `xcodebuild build` in a fresh DerivedData directory for the
  install candidate. Before signing or archiving it, fail if the app contains any `*.xctest` item
  or XCTest-named payload. Never copy the app from a test action's Products directory into the
  release merely because its executable and build number match.

### Building on the live MacBook

- **State:** REJECTED workflow.
- **Rule:** Build/test on the Mac Mini. Use the MacBook only for signed install verification and safe
  real-surface traces. Do not touch the Mini's dirty canonical checkout; use a disposable worktree.

### Assuming a Mini/OpenClaw gateway meant task progress

- **State:** PROCESS FAILURE.
- **Failure:** The gateway could be running while the delegated VoiceInk task had failed, was waiting,
  used the wrong model/thinking setting, or was not reporting to Telegram. Repeated scheduled checks
  consumed time without establishing implementation progress.
- **Rule:** Distinguish gateway health, agent reachability, active task state, candidate Git state,
  monitor runs, and an authoritative MacBook commit. The Mini is appropriate for build/test, not as a
  substitute for live Mac UI reproduction.

### Restarting during an active recording

- **State:** REJECTED and destructive.
- **Observed result:** A long in-progress dictation disappeared when VoiceInk++ was restarted.
- **Rule:** Before quit/install, inspect active recording/transcription state, preserve recoverable
  audio/history, send the five-second native warning, wait, and quit cooperatively. If state is
  uncertain, defer the restart.

### Broad cleanup on a nearly full Mini

- **State:** REJECTED.
- **Failure/risk:** Many historical DerivedData directories filled the Mini, but they may belong to
  other work. Broad deletion would violate preservation rules.
- **Rule:** Remove only disposable artifacts created by the current run, with concrete paths and
  evidence. Never clean the canonical dirty checkout.

### Installing from a stale Mini sync

- **State:** PROCESS FAILURE.
- **Failure:** A candidate could compile from an earlier rsync while newer local fixes remained only on
  the MacBook.
- **Rule:** Pin the exact Git commit/tree or transfer a small Git bundle, then verify the Mini worktree
  before building. A successful build of stale source is not validation.

## Trace and diagnostic failures

### Ad-hoc `log stream` children

- **State:** SUPERSEDED.
- **Failure:** Plain background/nohup streams were reaped when the bounded shell exited, silently
  leaving a physical test untraced or creating orphan processes.
- **Resolution:** Use `.agents/skills/learnings/scripts/live-delivery-trace.sh` with its launchd-owned
  runner.

### Logging content to make debugging easier

- **State:** REJECTED.
- **Rule:** Detailed does not mean invasive. Retain allowlisted routing metadata only. Never log the
  transcript, prompt, clipboard, selected text, audio, terminal buffer, chat text, or URL. Daily trace
  files self-prune after seven complete days and debug mode must be stopped when the investigation is
  genuinely closed.

### Changing mechanisms before reading the newest reproduction

- **State:** REPEATED PROCESS FAILURE.
- **Failure:** Several iterations fixed the previous theory while Ethan's newest trace showed a
  different route, app executable, or failure stage.
- **Rule:** At the start of an investigation and after every reported physical reproduction, inspect
  installed version/build/PID and newest trace before another edit. Correlate button route, target,
  Mode, focus boundary, paste, action, latency, verifier, and user result.

## What succeeded and therefore must not be lost

This file is mainly negative evidence, but the following accepted islands explain what superseded
the failed attempts:

- `cba45ba` established transcription-time target replacement.
- `1eabb1b` made target input plus full Mode/auto-send atomic and was repeatedly live-confirmed for
  the second-chance route.
- `bed22b7` removed the incorrect Next-toggle interpretation.
- Multi-monitor recorder mirroring, quiet routine UI, separate current/locked icons, persistent locked
  ownership, action pulses, selectable errors, and visible unique build badge are product contracts.
- `b2aeaa2` / native `96e494e` is the documented v2.0.206 rollback floor for exact-location paste,
  not proof of universal background Return.
- `fb3ead7` is the live-proven v2.0.236 uninterrupted Primary compatibility route.
- `5475ef2` is the reproducible v2.0.243 checkpoint: Ethan confirmed normal Primary current-input
  delivery works. Its Codex and Telegram latch routes are not accepted. Preserve its Primary path and
  one-shot indeterminate-verification behavior while app-specific latch work continues.
- `99a596b` is the signed v2.0.245 Telegram checkpoint: on the pinned 12.9/282526 Saved Messages
  surface, both background Next routes verified exact insertion, one Telegram-only HID Return,
  composer clear/reset, and no focus theft. Do not generalize it to another tuple, chat identity
  mechanism, app, or ordinary process-targeted Return.
- Privacy-bounded rolling traces and installed-build identity markers are accepted diagnostic
  infrastructure.

## Still unresolved or not broadly proven

Future agents must state these gaps rather than extrapolate:

- Reliable non-activating exact background Send for Codex/ChatGPT. v2.0.243 accepts only the normal
  Primary route; its latest `focusedDuringTranscription` latch attempt inserted but did not submit.
- The user-reported lag/load sensitivity of v2.0.243; require a matching failed trace before deciding
  whether capture, overlap, host responsiveness, or another timing boundary is at fault.
- Exact tab/task preservation when Chromium does not expose a readable semantic scope.
- Telegram foreground Primary and wrong-chat fail-closed behavior on v2.0.245; both background Next
  routes are accepted only for the pinned 12.9/282526 Saved Messages visual-identity boundary.
- Claude Code across Terminal, iTerm, Ghostty, Warp, VS Code, and Cursor as distinct hosts.
- Google Chrome exact tab/editor delivery beyond the specifically observed scenarios.
- Notion selected card/property/block delivery without rich-content damage.
- The v234–v236 authenticated SkyLight experiment.
- Universal verification of a submitted action when a host immediately replaces an unreadable
  composer. Indeterminate must remain honest and one-shot.

## Gate for reconsidering a rejected mechanism

A future agent may revisit a rejected mechanism only when all of these are written down first:

1. Which exact ledger entry is being revisited.
2. What new OS, app, app-build, API, or evidence changes the proven failure condition.
3. The narrow route and surface; never “all Electron apps” or “all inputs.”
4. The disposable target and how Ethan's active workspace will remain untouched.
5. The one irreversible action and why no fallback can double-submit.
6. The surface-specific verifier.
7. The focus/no-theft boundary.
8. The regression tests and exact live trace markers.
9. The new unique VoiceInk++ build number and rollback identity.
10. The criterion for abandoning the experiment without folding it into accepted docs.

If those answers are absent, use the current accepted path or fail closed. Do not rediscover this
week by iteration.
# 2026-10-26 — Wait for process exit after a one-time rejected quit — REJECTED

**Failure condition:** `applicationShouldTerminate` returned `terminateCancel`
during real work. The work finished, but no further quit request happened; a
kernel process-exit wait never woke and the old warning falsely looked current.

**Use instead:** Retain deferred quit intent in the app, observe every owner that
can block termination, and retry ordinary quit after a next-turn read proves all
are idle. Keep the same guard at the final boundary and keep **I've finished** as
an optional immediate check. Never treat one old refusal as a current recording
measurement or replace the guard with HUD visibility.

**Reconsider only if:** The running app already implements an independently
verified deferred-termination callback; a process-exit wait alone cannot provide it.


## 2026-11-01 — Back-to-back generic paste and Return — REJECTED

**Observed failure:** A Mini-built diagnostic using the production four Cmd-V events and one HID Return pair, with zero sleeps, posted in 16.2 ms. A real disposable Chrome textarea processed Return while empty, then received paste/input. Ordered event emission is not proof that the receiving app has completed asynchronous clipboard insertion.

**Accepted narrower change:** Ethan initially selected zero waits despite unreliable auto-send, then immediately superseded that choice with “retain that” and “Just make it lower.” Retain a user-approved 150 ms paste-to-Send allowance (previously 220 ms), remove the other keyboard padding, and preserve clipboard leases, balanced keys and FIFO Return suppression. One ordinary live Chrome check passed at 150 ms; focus-guarded refusal is not a busy-page pass or universal app guarantee.

**Reconsider only if:** Actual receiving-app evidence proves an ordering mechanism that preserves generic current-input Primary without AX targeting, app classification or a new delivery route; or Ethan explicitly accepts the demonstrated empty-submit risk again. Any added/increased deliberate wait still requires consultation under the global/project rule.


## 2026-11-02 — Do not accept an isolated History click pass as full-suite proof

The unmodified History copy fixture passed alone and with either preceding window test, but failed in its complete 11-test suite and twice in the 809-test run on Mini macOS 27.2. Removing only the explicit duplicate mouse-up while retaining the original mixed queued/direct event dispatch produced four other copy failures, so that partial adjustment was rejected. Queue both down and up and pump them through normal AppKit dispatch exactly once; preserve every full-content and interaction assertion. Reconsider a different event sequence only with the full window-suite and release-suite evidence, not a lone passing copy test. No production Copy behavior was changed to accommodate this fixture.


## 2026-11-03 — Attribute a particular freeze from an aggregate sample — REJECTED

A timestamp-overlapping `/usr/bin/sample` aggregate does not timestamp each collected
stack. It cannot prove which frame owned a specific typed finish's 1.2–1.6 second
main-actor resume gap. A later timestamped Instruments trace caught four different
natural voice stops and repeated 364–407 ms History layout hangs; this justified the
bounded lazy History layout fix, not retrospective attribution of the older samples.
Reconsider an exact root-frame claim only with per-sample timestamps correlated to
that finish/session and interval. Fixture speed and successful release tests also do
not establish real-user end-to-end latency after installation.


## 2026-11-08 — Quit protection based only on local sessions for a paired mute receiver — REJECTED

The first uninstalled paired-mute pass registered no work with the app's quit guard. A recipient could mute Voice for another Mac while having zero local sessions, then accept normal Quit/update and forget restoration ownership. The replacement process would reject renewals as unknown, leaving the posted mute in place after the source stopped. This was established by source review, not a destructive live restart.

Register admitted paired requests, active recipient ownership and pending outbound requests with the event-driven quit boundary. Keep release work registered until restoration has completed, not merely until the logical owner is removed. Atomically close request admission before returning final idle Quit. The focused Mini cases prove held restoration still vetoes Quit, idle exit rejects a new acquire, duplicate completion cannot clear another owner, and expiry releases protection. Reconsider an ownership-losing cooperative restart only with a separately proven same-call handover; a persisted PID or successful shortcut dispatch is not call identity.


## 2026-11-08 — Treating remote SSH AppleScript success as desktop app exit

**Rejected mechanism:** Send normal Quit and relaunch from an SSH Background bootstrap, assume a zero AppleScript exit means the logged-in desktop received Quit, then wait indefinitely for its PID.

**Observed result:** Agent Flow remained alive; the Background NSWorkspace inventory omitted it, while the same read-only update-readiness request from the GUI domain identified the idle app. The corrected GUI-domain one-shot installer completed normal quit and relaunched the verified build. No forced app exit or repeated vetoed Quit was used.

**Reconsider only if:** The exact remote execution context can identify the intended desktop instance and authoritative readiness, and actual process exit/relaunch are verified. Prefer the verified logged-in GUI domain for the one bounded installer, retain all-session vetoes and a real warning, and remove its completed transient job afterward.

## 2026-11-24 — Treating synthetic wheel hints or a longer wait as a verified scroll-test fix

The recorder's native scroll assertion passes alone/focused but fails at scaled
sizes within the complete typing/full suite on the Mini. The event is built with
`CGEvent(scrollWheelEvent2Source:)` and wrapped as `NSEvent`; diagnostics observed
`windowNumber=0`, deltaY=80 and unchanged clip offset 200. Setting the public
window-under-pointer fields did not bind `NSEvent.windowNumber`. Explicit global
or receiver locations and a main-actor-yielding one-second completion deadline
also failed. Those speculative test edits were reverted; production scrolling was
not changed. The exact root cause remains unknown.

Reconsider a fixture change only after a supported window/event route or a measured
AppKit/view-lifecycle cause proves the same actual scroll position changes under the
failing suite. Preserve the assertion, canonical runner and physical-input boundary;
do not hide the failure, use private event fields or claim a public release gate
passed from the smaller selection.

**Later bounded evidence:** The public AppKit mouse factory followed by its public
CG-event bridge did preserve the exact window number, but source `adb5f352` still
failed actual scrolling at 50%/85% inside 122 selected cases. Direct AppKit dispatch
in `9150a8a3` still failed at 50%. Treating either window association or direct
dispatch alone as sufficient is therefore rejected. Source `41de5ec1` additionally
posts/dequeues the owned wheel through AppKit's event queue, verifies the actual
current event, and passed all 122 cases, including unchanged scroll-position,
click, drag and nonactivation assertions at all three scales. This is native
fixture evidence, not physical input acceptance or full release qualification.


## 2026-11-26 — Letting entrance trim consume the context-colour minimum

**Superseded by Ethan's later explicit correction (2b0bd222):** he wanted the original entrance and exit retained, with one extra animated cycle. The minimum-whole-stroke interpretation and entrance override described below were rejected in use. Preserve this as historical reasoning, not permission to suppress the entrance.

Source review found that an empty typing session could start its 450 ms growing-outline entrance at the same time as the context acknowledgement. Merely lengthening the colour pulse would leave less than the requested minimum with the entire edge visible. Give the acknowledgement priority over entrance trimming, while preserving normal typing entrance behaviour. Reconsider overlap only with native frames in both Mini and Notch proving a complete colour loop and at least about one second of whole-edge colour. The extended entrance fixture and all 52 focused cases passed after the correction; no pre-fix native failure was claimed.

## 2026-11-30 — Treating a dark-Mac native Menu frame as appearance-independent

The recorder microphone Menu used a white foregroundStyle but inherited system appearance. Its mounted fixture still painted no readable pixels on the hosted runner. A controlled canonical Mini replay with explicit light/dark panel and SwiftUI appearances reproduced zero pixels for all three light cases and visible labels for their dark controls. Mounting and waiting alone were insufficient; the permanently black recorder needs the native control's own dark colour scheme. Keep both appearance arguments and the original visible-pixel requirement. Reconsider relying on foregroundStyle alone only after those exact light and dark native controls both prove readable without an explicit scheme; a dark-only frame or a longer sleep is not that evidence.


## 2026-12-09 — Treating every held shortcut as a release after tap loss

**Rejected mechanism:** Manufacture key-up for every held shortcut during recovery, or discard all queued recording edges by changing the callback generation whenever a tap is recovered.

**Observed result:** The old all-action cleanup executed utility commands when the real release was lost. Dropping callbacks on recovery could discard a recording press already recognized before the interruption. A draft global autorepeat filter also bypassed the existing deferred Secondary cancellation reducer; a draft Next-latch reset leaked the orphan release of an intercepted media press. None of these intermediate repair approaches was installed.

**Accepted boundary:** Reuse recording-only balancing, retain the same generation through recovery, invalidate callbacks on stop/reconfiguration, feed repeated keys through the existing reducers, and consume only the one owed Next release while asking the current owner for a fresh down. Canonical269-function focused qualification passed with unchanged Primary paste/Return contracts; the five disposable old-behavior diagnostics failed as expected. An earlier missing physical press remains unattributed without its matching producer/listener edge.

## 2026-12-10 — Raw video volume as proof of YouTube player volume

Changing `video.volume` and reading that same property does not establish that YouTube's own slider or keyboard authority changed. The reported slider/keyboard mismatch and a separate-authority receiver fixture reject this success criterion. Reconsider only with actual player/UI/keyboard persistence evidence; do not add external gain, fake slider-only success or replay an uncertain relative write. A read-only cached PiP flag also cannot overrule a live non-PiP player and the current paused video.


### 2026-12-10 — Recorder menu depending on the Mode editor warmup

Rejected using `ModeFormWarmupStore.shared.snapshot.usableTranscriptionModels` as the recorder menu's only catalogue: the store is configured by Mode views, so a fresh recorder used before opening Settings can show an empty menu despite usable models. Read the model manager once when opening the menu and revalidate at selection. Reconsider direct reuse only after the cache has an app-lifetime initialization owner and a native fresh-start-without-Settings test proves it.
# 2026-12-11 — Native-only preflight did not cover packaging fixture dependencies

The complete 1,247-function native gate passed, but public run 48843590257 failed
when its separate Python release fixture invoked a newly dependent script without
copying that helper. The same five failures reproduced locally; copying the real
helper/workflow and teaching only the mocked version response made all 11 package
tests pass. The compiler-mismatch case still rejects before either native action.
Use the shared `preflight-public-release.sh` before publication. A native-only run
is not complete public qualification unless the packaging fixture has separately
passed for the same source and that separate boundary is reported explicitly.

## 2026-12-11 — Always waiting for Chrome's window response at recording start

Parallel window and tab requests still wait for the slowest response. The old
worker failed the sole-video test with a suspended window reply. Do not restore
that dependency unless window identity can change which player is chosen.
Explicit media commands still require their own fresh attention evidence.

## 2026-12-12 — Treating an early voice Stop as cancellation

The idle branch during a committed reservation could ignore a second press, then the
same press during microphone startup could cancel the session. A blind delayed toggle
can instead start a replacement after Stop. Use the committed start ID and the audio
startup completion, keeping deliberate Cancel separate. Reconsider cancellation only for
an explicitly destructive gesture, never for an ordinary Stop.

## 2026-12-15 — A cursor callback does not prove visible resize feedback

Calling mouseEntered and checking NSCursor.current proved the app's choice
on 621 but missed the system arrow when another application was active.
Testing standard resizable panels in the same background condition also
left the arrow unchanged. Do not activate the recorder on hover. Only
remove the in-panel feedback if the displayed cursor itself is verified
across all directions with the destination still active. — GPT-6.3 Astra

## 2026-12-17 — Carrying the surfer's entire wake through the air

A trail through the preceding board positions drew a turquoise streak up
to the airborne board and back down on landing in the native scene. Fade
the short trail out at takeoff and grow it only from wet positions on
re-entry. Reconsider a continuous wake only if it stays on the water through
the aerial and landing in both the full ride and mouse-steered turns.

## 2026-12-18 — Checking the raw app name alone misses the icon label

**Failure.** Using the spaced display name only in the base Info.plist while
retaining AgentFlow.app passed a raw-plist check, but Finder displayed
AgentFlow. Installing under another path would also invalidate path-based
clients.

**Replacement.** Match the raw display lookup key to the existing wrapper,
supply the spaced label in each language including English, and verify both
the file display name and the running application name.

### 2026-12-26 — Rounding the live spectrum's pitch up to a whole pixel

In the initial layout a one-point expansion from 540 to 541 pt on Retina
cut the number of columns from 216 to 180. At 648 to 649 pt on 1x the count
fell from 216 to 162. At widths above the band limit, distribute the available
space and snap the start of each bar while preserving a clear pixel gap.
Keep wideningTheRecorderNeverDropsFrequencyDetail with the pixel tests.
