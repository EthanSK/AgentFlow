<div align="center">
  <img src="VoiceInk/Assets.xcassets/AppIcon.appiconset/256-mac.png" width="128" height="128" alt="Agent Flow app icon">

  # Agent Flow

  Speech to text for Mac, with your highlights and screenshot paths.

  [Website](https://ethansk.github.io/AgentFlow/) · [Full setup](SETUP.md) · [Ethan's setup](https://ethansk.github.io/ethan-setup/) · [Build guide](BUILDING.md) · [Button glossary](TERMINOLOGY.md) · [GitHub](https://github.com/EthanSK/AgentFlow)

  [![License: GPL v3](https://img.shields.io/badge/License-GPLv3-066b55.svg)](LICENSE)
  ![Platform: macOS 14.4+](https://img.shields.io/badge/macOS-14.4%2B-111615.svg)
  ![Swift](https://img.shields.io/badge/Swift-native-4a5452.svg)
</div>

## Download

[Download Agent Flow for Mac](https://github.com/EthanSK/AgentFlow/releases/latest). Requires macOS 14.4 or later; supports Apple silicon and Intel. The public app is Developer ID signed, Apple notarized and stapled. Unzip it and move Agent Flow to Applications, then follow [Setup](SETUP.md).

[Release notes and checksums](https://github.com/EthanSK/AgentFlow/releases/latest) · [Build from source](#build-from-source)

The app includes an Intel build, but local models are not reliable on Intel Macs; use a cloud transcription provider there. Cloud providers require your own account, key and any usage charges. Apple-silicon Macs can use the downloaded local model without a provider key.

See [in-app updates](UPDATING.md#in-app-agent-flow-updates) for update checks, downloads and installation.

## Real-time context

Highlight text with your mouse in an app that exposes its selection to macOS, or save a macOS screenshot while recording. The black recorder shows each reference in line with your words: selections in cyan, screenshots in purple. The full context keeps that approximate order:

You can also click **Click to type** in the black recorder and write part or all of your message. The panel grows to its display limit, then scrolls. Enter commits the typed section into the timeline; Shift+Enter adds a line break. Typed words stay local and are not sent to the speech-recognition model. Voice-only recording does not take the caret away from your target app. Once you explicitly start typing in the recorder, accepted highlights and screenshots can return focus there.

The recording waveform draws measured microphone loudness as white bars, one per 100 ms, with new sound at the right. It starts blank. Silence leaves gaps, and faint sound draws short, dim bars. A wider waveform shows more history, up to 16 seconds. A thin rainbow outline marks voice capture, typing and processing in both recorder styles. Typing and newly recognised speech share one momentum system: the rainbow flows slowly while idle, gently builds speed as text arrives and eases back when you pause. Text bursts change its target speed without an instant jump. Sustained input keeps adding charge; microphone noise alone does not accelerate it. During transcription it flows anti-clockwise, keeping accumulated input speed and accelerating more and more while you wait, with no top-speed limit. An accepted highlight or saved screenshot fills the outline with its blue or purple context colour, holds it briefly, then animates back to the rainbow. The outline is on by default; turn off **Settings → Interface → Recording Outline** to disable it. Reduce Motion keeps the rainbow still, briefly holds the context colour and steps the waveform instead of sliding it.

Stop immediately shrinks the recorder. The small view keeps showing the actual waveform during your configured microphone tail, then shows the full processing label. The real audio tail is preserved. Long previews retain their complete scrollback; the read-only preview and the editable typing box stay separate.

```text
Rename this function

<codex_selection index="1" source="Codex" characters="32" middle_omitted="false" truncated="false">
  <text>func loadRows(from cache: Cache)</text>
</codex_selection>

and make the empty state look like this.

<local_screenshot path="/Users/you/Desktop/Screenshot 2026-09-24 at 10.41.12.png"/>
```

- Final `<text>` keeps the full captured selection, with indentation and newlines intact and no Agent Flow line/character cutoff. Earlier builds capped it at 8,000 characters; `truncated="true"` in older prompts still means text was omitted. Source apps and bridges can impose their own limits before capture. The live recorder keeps only a compact preview. Selected text is added after speech recognition, not sent to the real-time speech model. Every separate highlight stays in capture order, even without speech between highlights. A silent run can show the agent what you were reading.
- Automatic paste includes captured selections and screenshot paths for the native Codex, ChatGPT, Claude and Telegram apps; local Codex gets them through its full-prompt link. Chrome, other browsers, editors and terminals get spoken/typed prose only—even if a browser is showing a chat website. This checks the recipient, not where you highlighted the text. Telegram is included for agent chats; this does not enable reading Telegram highlights. An explicit clipboard-only finish copies the same editable draft and full-prompt links as local Codex, whichever app is focused.
- A highlight from another app uses `<app_selection source="TextEdit" bundle_id="com.apple.TextEdit">` instead of `<codex_selection>`. Chrome can also include a page title, a query-stripped URL (retaining only a validated YouTube video ID), and the selected range's DOM tag/role/label when its on-demand browser script works. Those optional fields are omitted if Chrome blocks scripting; the app name alone does not identify a tab or element. Other apps get only their app identity. Agent Flow never issues Copy to capture a highlight.
- When Codex's active task is provable, a selection also carries its stable `task_id` and current `task_title`. An uncertain task keeps the plain tag; a title alone never identifies a chat.
- VS Code code and diff editors can use [Better Git VS Code](https://marketplace.visualstudio.com/items?itemName=EthanSK.better-git-vscode) and its local selection bridge. It reads fresh drag, Shift-click and Command-A selections without issuing Copy. Agent Flow build 487 with Better Git 1.2.160 also reads integrated-terminal highlights on recent VS Code versions that expose the local terminal-selection tool. It requests VS Code’s Accessibility tree to distinguish the terminal from the editor; this can enable automatic screen-reader behavior but does not change saved settings or copy anything. Build 489 with Better Git 1.2.162 also includes the focused editor or terminal range already highlighted when recording starts; no new selection gesture is needed. Live highlights still require their own fresh gesture. Chat webviews, remote extension hosts and multiple simultaneous selections are not covered by that bridge. Source bridges can limit large selections before Agent Flow receives them.
- Highlights in Codex add text only. If a formula or underlined words are missing, take a screenshot yourself to include them.
- A saved screenshot contributes its local path, not image pixels or an attachment. Clipboard-only screenshots are not captured. The receiving agent needs access to that file.
- Every compact Codex message keeps your words editable and ends with a **full prompt** link, even for short or typed-only messages. The message asks the agent to read the entire file before responding or acting. Even a short request can have extra instructions or skill references in the file. Selection details, screenshot paths and the timeline stay in the linked file. **Copy with flow markers** copies the complete structural text without LaTeX styling; **Copy** copies just the authored words. No model call is used for formatting. Large pastes may become host text attachments.
- Automatic Telegram paste sends one complete inline timeline, without repeating your words above it. Its receiving agent may run on another computer and be unable to read this Mac’s full-prompt file. Screenshot paths still need access to the original files.
- Claude Desktop Code uses that same compact prompt when its session's visible **Environment → This computer** card confirms local file access. Keep the session rail open for that check. Chat, Cloud, SSH, hidden cards and unrecognised layouts retain complete inline context, so a remote agent is never left with only an unreadable Mac file link. The check runs once at finish on a worker thread; it does not change focus or paste/send behaviour.
- Placement is best effort because live recognition can revise earlier words. A highlight can be reading context rather than an instruction.
- The optional prompt viewer's top-right **Close** button asks the browser to close that tab. If the browser blocks it, use the tab's own close button; closing never deletes the saved prompt.
- Provisional words stay in the recorder until final delivery. The preview grows vertically to the display's safe height, then scrolls.
- Local Codex messages keep every authored word as plain, editable text, with no length cap or ellipsis. Inline `<selection>` and `<screenshot>` markers sit at their best-effort positions, protected by Markdown backticks and separated by spaces, not forced line breaks; context payloads and attributes stay in the full prompt. The [full prompt opens as Markdown or in the optional local viewer](SETUP.md#codex-message-formatting). A very large draft may become a host text attachment, but its words and links are kept. It is still one ordinary paste. The plain file retains complete captured text, timestamps, source/task labels and screenshot paths, and History keeps the complete text. **Won’t paste** and eligible recovery Copy reuse this draft and its links. Codex desktop and the audited unified ChatGPT/Codex host pairs 26.924.22138 (11645) and 26.928.20755 (12246) support this local workflow; cloud-only chats cannot read files on your Mac. Raw/skip, response and custom Modes, and the two saved-input Next routes keep their existing output.
- Completed composing prompts are also saved privately under `~/Library/Application Support/AgentFlow/Prompts/`, with unique filenames and owner-only access. Agent Flow does not automatically delete these files. They are local documents, not a cloud backup, and screenshot paths still refer to the original images. If a local-Codex prompt cannot be saved, Agent Flow leaves it unsent and offers Copy of the complete text.

For screenshot saving and Codex paste formatting, follow the [context setup checks](SETUP.md#set-up-screenshot-saving).

For local Codex and Claude Code to interpret this context, clone the source and run `python3 scripts/install-context-skill.py`. This installs the [Agent Flow context skill](.agents/skills/interpret-agent-flow-context/SKILL.md) once, with links for both agents, and preserves any existing different skill. It does not require rebuilding Agent Flow or change app settings. Cloud-only agents cannot read local Mac paths; attach the file or use full inline context. See [Setup](SETUP.md) for permissions, verification and optional components.

The expanded recorder is 1,100 points wide before your saved UI scale, constrained to fit each display. Its live context and typing area grow only until the card reaches one quarter of that display's usable height, then scroll internally; text size is unchanged.

Drag the read-only transcript/highlight area or blank control-bar space to move the floating recorder. A click in the preview still focuses typing; wheel and trackpad gestures scroll it. Dragging within the typing field continues to select text.

## Controls

Press your recording shortcut to start, then again to stop and paste. You can map a mouse button to it, but no specific mouse or companion app is required.

**Command+Enter in the floating typing input** finishes the session and sends Command+Enter after the final paste. In Codex's default Enter-to-send composer with queued follow-ups, this steers a running local chat instead of queueing the message. Ordinary Enter commits the current typed section where speech has reached at that moment, without stopping recording; Shift+Enter inserts a newline. The gesture uses the current input, not a saved destination; raw/skip mode still suppresses submission, and normal finish shortcuts keep their configured behaviour.

Press **both Command keys and both Option keys together** to start typing with the microphone off and the input focused as soon as its initial context is captured. A preselected VS Code range is read before the floating input takes the cursor; the HUD appears while that bounded read finishes. During a session, the same chord finishes and pastes regardless of whether the floating input is focused. Hold **Shift** while pressing that chord to finish an active session with **Won’t paste**: keep the result in clipboard and History without inserting or submitting it. The Shift variant does nothing while idle. Both Command keys alone are left for your other shortcuts. You can also hold Command with the standard Shift-Control-Option start shortcut. Once typing is engaged, captured highlights and screenshots return focus to your chosen input until the session finishes. Type in the floating panel, highlight text or take screenshots, then use the normal finish action to paste once. Enter commits a typed section, and Shift+Enter inserts a newline. A typed section left open at finish follows all final speech. The microphone button enables voice when you want it; a microphone-off session sends no audio request. Speech and typed runs use `<speech>` and `<typed_text>` groups in the full context; for local Codex, that is the saved full prompt. Their `start_at`/`end_at`, and selection/screenshot `captured_at`, use compact Unix seconds with millisecond precision, e.g. `1800000000.123`. The context skill also accepts older names and ISO dates. Speech times are approximate transcript-activity times, with a five-second inactivity boundary; selection times come from mouse-up. Typing times retain the first and latest actual edit, not the later commit time; timeline placement uses the observed speech at commit and is not exact audio alignment.

While recording, press twice to finish without pasting, keeping the result on your clipboard and in History. Press three times to pause, then once to resume. Bare Escape stays with the foreground app. Another recording can start while the previous one is still transcribing.

<details>
<summary>Optional Next Track controls and other recording gestures</summary>

The **Primary button** means your normal recording shortcut. The **Next button** means macOS **Next Track**, including a keyboard media key or mapped mouse button. Next won't skip music while the recorder is visible.

**Current release:** capturing the input at recording start is disabled. Normal finish uses the input that has keyboard focus at delivery. After a normal stop, the second-chance Next route can still select a newly focused input while transcription is pending.

| Press | When | Text goes to |
| --- | --- | --- |
| Primary | While recording | The input focused when the text arrives |
| Next | While recording | No action; recording-start input capture is disabled |
| Next | While transcribing, after a Primary stop | **Second chance:** the input focused when you press Next |

Only an eligible Next route saves an exact input together with its app's Mode and auto-send. If Agent Flow can't verify that input, it shows an error instead of pasting somewhere else. The [destination guide](RECORDING_DESTINATIONS.md) has the full contract.

Build 494 looks for the whole underlined phrase when you double-click one of its words in Codex.

Build 496 also captures a Codex drag that starts or ends on an underlined phrase: you get the whole phrase, plus the sentence of ordinary text next to it.

Build 497 returns typing focus to the Agent Flow input after a Codex triple click, even when the click selects a line whose text can't be read.

Build 499 keeps a Codex highlight on screen while you type in Agent Flow's typing box, when the highlight is in the pane that already has Codex's input.

Build 498 captures the whole line or paragraph when a Codex triple click lands on text with an underlined phrase.

Build 495 restores one automatic Send 400 ms after paste, removing the experimental early attempt, recipient checks and retry. Paste-only Modes remain immediate. See [Send timing](RECORDING_DESTINATIONS.md#current-timing--one-send-after-the-existing-paste-allowance).

Primary's recording-time double-press selects **Won’t paste** and finishes to the clipboard if no third press follows; a third press in the same gesture pauses capture, and a fourth finishes with paste but no auto-send. While paused, one fresh press resumes, two select **Won’t paste** and finish to the clipboard if no third press follows, and three resume the same capture. These are recording gestures, not extra destinations. Bare Escape stays with the foreground app.

For Codex CLI or Claude Code, the terminal or editor hosting it owns the input, so the recorder shows that host's icon. Set the Mode and auto-send on the host app. No plugin or shell hook is needed.

</details>

## Recording sounds

Open **Sound Effects** in the sidebar. The switches at the top turn **Recording start**, **Recording stop** and **Codex send** on and off independently. Turning one off keeps your choices. The recorder’s speaker button mutes all three together. You can still preview sounds.

Each row plays one sound. Click the same play button again to stop, or click another row’s play button to switch straight away. The second recording of a gong has **V2** after its name. Older picks include both recordings until you change them.

Choose **Start**, **Stop** or **Codex send** on any row. Each event plays one of its selected sounds at random. A star saves a favourite. Removing the star keeps the sound selected. **Selected** shows everything you’ve chosen. The **Start**, **Stop** and **Codex send** filters show one event at a time.

For recording starts and stops, choose **Audio Settings** to use your usual sound, or the selection count to use your saved list. Adding a sound to a list selects that list again. Its switch stays as you left it. An empty recording list uses the sound from Audio Settings. **Won’t paste** plays the original Stop sound (Sound 6) when you use the app’s default Stop sound. With a different Stop sound or an active Stop list, it repeats the recording’s opening sound. Turning Stop off also silences **Won’t paste**. Typing without the microphone stays silent.

Agent Flow includes an offline gong library and leaves your Codex hooks alone. Install or update the [Gong Room hook](https://github.com/EthanSK/gong-room) to choose sounds for Codex sends, including short sounds. Send choices take effect on the next message, even with Agent Flow closed. With no sounds selected for Codex send, messages are silent.

**Match gong pitch** is on by default. It brings each gong’s ringing note to the middle pitch of the collection (250.62 Hz) while keeping the strike and the length of the recording. Turn it off to hear the original pitches. **Vary pitch** still works for short sounds and for gongs when matching is off.

Previews, recording starts and stops, and the [current Codex send hook](https://github.com/EthanSK/gong-room) use the same choice. Agent Flow prepares the matched recordings in the background. Until one is ready, you’ll hear its original. Your selections and the original recordings stay intact.

A linked library shares **Vary pitch** and **Match loudness**. The volume slider applies to previews and selected recording sounds. Codex sends have their own volume. With a standalone library, **Use My Picks** imports **Good start** and **Good end** labels and keeps an existing list if it has no new picks. Recordings and labels stay on your Mac.

**Longer sounds for longer messages** is on by default. A quick note ends with a short sound and a long one lets the gong ring out. Agent Flow compares each recording with your last 2,000, using only how many seconds they lasted. It can’t know how long you’ll speak when you press record, so start sounds go by your last 20 recordings. Short sounds play quicker or slower at the same pitch, and gongs fade early. Previews play in full. Gong Room uses the same switch for Codex sends.

The sound packs come from [Gong Room](https://github.com/EthanSK/gong-room). Refresh them with `python3 scripts/vendor-gong-room.py --source /path/to/gong-room` and verify with `python3 scripts/vendor-gong-room.py --check`. Use `--pitch` in place of `--source` to refresh only the measured pitches, or `--length` for the length settings. A full refresh or pitch measurement requires NumPy. The app ships with the catalogue, WAV audio, pitch measurements and length settings.

## Ethan's setup

The [full setup website](https://ethansk.github.io/ethan-setup/) shows Ethan's hardware, mappings and companion apps. [Agentic Mouse](https://ethansk.github.io/agentic-mouse/) is a separate, optional control layer: it can trigger Agent Flow from mouse hardware, but Agent Flow records and transcribes without it.

Ethan uses GPT Live Transcribe with his own OpenAI API account, live words in the recorder, and direct-paste Modes without an extra AI rewriting step. Auto-send is configured per app rather than required by Agent Flow.

## Bring your own voice model

In setup, choose **GPT Live Transcribe** with an [OpenAI API key](https://platform.openai.com/api-keys), **Gemini Live (Smart)** with a [Google AI Studio key](https://aistudio.google.com/apikey), or **Offline** to download Parakeet without a key. Cloud transcription sends audio to the provider you choose. Its API billing and limits apply. Agent Flow stores the key in macOS Keychain. Never paste it into a chat. **Model Catalog → Recommended** has both live options. Your choice applies to all apps, independently of optional AI actions.

The extra voice-model hints are bounded. Dictionary terms can help recognition; recent Codex chat hints are optional and currently off in Ethan's setup. Selected text and screenshot references are assembled into the final message after recognition, not sent to the speech model. [Full setup](SETUP.md) distinguishes the app, key, macOS grants, optional browser bridge, context skill and mouse mapping.

The recorder appears on every connected monitor, anchored to the screen bottom by default. Version and build number appear on one line. Recordings can overlap with earlier transcriptions without mixing their text. A visible pause/resume button, typed-input undo/redo, History recovery and retry controls let you manage a session. Normal delivery uses the current keyboard-focused input; genuine delivery errors remain visible.

## YouTube and Chrome companion

The optional Agent Flow Bridge pauses a playing YouTube video when dictation starts and resumes only the video it paused. It also supports Agentic Mouse’s YouTube controls, Chrome tab history and website shortcuts. [Install the signed Agent Flow Bridge app](companions/youtube-bridge/README.md#install), then connect its Chrome extension through Chrome Video Setup.

## OBS spoken replies (optional)

For the separate, advanced Codex speech integration, the optional [OBS spoken-reply companion](companions/obs-replies/README.md) reads the next15 seconds from an existing OBS microphone recording after a spoken reminder ends. It needs explicit setup, a current-model adapter and verified recording tracks; it is not enabled by the app download or `--all`. Question replies stay with the waiting agent, while completed-message replies use Agent Bridge's existing guarded chat delivery.

## Voice mute across paired Macs

[Paired Voice mute](PAIRED_VOICE_MUTE.md) lets an Agent Flow recording mute the microphone and speaker in a Codex Voice call on a paired Mac. With Agent Flow build 589 or later on both Macs, discovery is automatic. The Voice Mac needs the two Codex mute shortcuts and Accessibility access.

## Vocabulary across paired Macs

[Paired Vocabulary sync](PAIRED_VOCABULARY.md) shares Vocabulary terms between compatible Macs over existing Agent Bridge pairings. In build 590 or later, the checkbox is in Agent Flow Settings and is on by default.

## Build from source

Building instead of using the [public download](#download) requires **macOS 14.4 or later**, Xcode and Git. There is no Agent Flow Homebrew cask.

```sh
git clone https://github.com/EthanSK/AgentFlow.git
cd AgentFlow
./scripts/install-first-use.sh
```

The first-use installer turns off macOS **Show Floating Thumbnail** so screenshots save immediately, builds an ad-hoc signed app in `~/Applications`, opens it, and refuses to overwrite an existing Agent Flow installation. The `--all` option also installs the signed Agent Flow Bridge release and the shared Codex/Claude Code context skill. See the [full setup and verification guide](SETUP.md) for the signed downloads and optional components. `make local` builds to `build.noindex/AgentFlow.app` and refuses an existing output. [BUILDING.md](BUILDING.md) covers prerequisites and troubleshooting.

## Documentation

- [Install the complete, optional-component setup](SETUP.md)
- [Build Agent Flow](BUILDING.md)
- [Translate Ethan's mouse-button terminology](TERMINOLOGY.md)
- [Understand the Next button and recording destinations](RECORDING_DESTINATIONS.md)
- [Read the accepted implementation learnings](LEARNINGS.md)
- [Review failed approaches before retrying delivery work](FAILED_APPROACHES.md)
- [Use the self-improving Codex/Claude Code learnings skill](.agents/skills/learnings/SKILL.md)
- [Install the Agent Flow context interpretation skill](.agents/skills/interpret-agent-flow-context/SKILL.md)
- [Review update guidance](UPDATING.md)
- [Agent Flow on GitHub](https://github.com/EthanSK/AgentFlow)

## License

Agent Flow has no purchase, trial, license validation, affiliate promotion or remote promotional announcements. Paid transcription and AI providers you configure bill you directly. Contributor constraints live in [AGENTS.md](AGENTS.md).

Licensed under the [GNU General Public License v3.0](LICENSE).
