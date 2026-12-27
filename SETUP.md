# Set up Agent Flow

Agent Flow pastes your speech with mouse highlights from supported Mac apps and saved screenshot
paths, in approximate speaking order. Install the app first, then choose any extras below.
No private API keys, mouse profiles or personal settings are bundled.

Want screenshots in your messages? [Set up screenshot saving](#set-up-screenshot-saving)
before your first recording. You can do this in macOS without Terminal or a source download.

| Piece | Needed for | How to get it |
| --- | --- | --- |
| Agent Flow app | Recording, live recorder, transcription and final paste | [Notarized Mac download](https://github.com/EthanSK/AgentFlow/releases/latest); macOS 14.4+. Xcode is only needed to build from source. |
| A voice model and macOS permissions | Dictation and pasting into other apps | Grant Microphone and Accessibility. Pick GPT Live Transcribe or Gemini Live (Smart) with your own API key, or download Parakeet for offline dictation. |
| [Context interpretation skill](.agents/skills/interpret-agent-flow-context/SKILL.md) | Helping local Codex and Claude Code read selection and screenshot references | Run the standalone skill installer below, before or after installing the app |
| [Agent Flow Bridge](companions/youtube-bridge/README.md) | Pausing the playing YouTube or supported website video when dictation starts, plus optional Agentic Mouse Chrome controls | [Signed Mac app](companions/youtube-bridge/README.md#install), then Chrome extension setup and website access |
| [Paired Voice mute](PAIRED_VOICE_MUTE.md) | Muting a paired Mac’s Codex Voice microphone and speaker while this Mac records | Agent Flow 589+ on both Macs, an Agent Bridge pairing, and the Voice Mac’s two mute shortcuts and Accessibility access |
| [Paired Vocabulary sync](PAIRED_VOCABULARY.md) | Sharing Vocabulary edits between paired Macs | Agent Flow 590+ on both Macs and an Agent Bridge pairing with a trusted SSH host key. The Settings checkbox is on by default. |
| [Agentic Mouse](https://ethansk.github.io/agentic-mouse/) | Optional hardware control layer and extra mouse actions | Separate app and setup; not bundled with Agent Flow |
| [Better Git VS Code](https://marketplace.visualstudio.com/items?itemName=EthanSK.better-git-vscode) 1.2.99+ | Mouse highlights in local code editors; code-editor use is confirmed, while diff editors have isolated-test coverage only | Install from the VS Code Marketplace and activate the updated extension; no extra LaunchAgent or permission grant |
| Programmable mouse | Optional hands-free Primary and Next buttons | Map in your own mouse software; Agent Flow also works from its keyboard shortcut |

The optional Bridge installer can register Bridge to open at login. Agent Flow
uses [Sparkle for in-app updates](UPDATING.md#in-app-agent-flow-updates) in signed releases.
The old fork auto-update LaunchAgent is intentionally disabled and is **not** part of setup.

The [Agent Flow website](https://ethansk.github.io/AgentFlow/) shows the live-context
workflow. [Ethan's setup](https://ethansk.github.io/ethan-setup/) shows his current hardware
and companion apps; it is an example, not a requirement for your Mac.

## First installation

Download [the latest Agent Flow release](https://github.com/EthanSK/AgentFlow/releases/latest), unzip it and move **Agent Flow** to Applications. The universal app is Developer ID signed, Apple notarized and stapled. Open it and finish the permissions and model setup below. [Release checksums](https://github.com/EthanSK/AgentFlow/releases/latest) are public.

**Intel Macs:** use a supported cloud transcription provider with your own key. The app's Models page warns that local models do not work reliably on Intel. Apple-silicon Macs can use the downloaded local model without a provider key. A universal executable does not guarantee equal local-model support on both architectures.

For updates, choose **Check for Updates**. Automatic checks and downloads are separate
options. If you replace the app manually, finish recording and transcription first, then
quit Agent Flow. Keep your settings, Keychain entries and recordings.

To check a download, put the ZIP and `SHA256SUMS` from that release in the same folder, then run `shasum -a 256 -c SHA256SUMS` there. A matching checksum verifies the download; macOS separately checks the signature and notarization.

To keep the microphone recording briefly after Stop, set **Recording Stop Delay** in **Audio → Recording Behavior**. Enter a value in milliseconds, or enter 0 to turn off the extra delay.

### Set up screenshot saving

Agent Flow picks up a screenshot when macOS saves the file. The floating preview can
delay that by several seconds. When the preview is on, choose **Turn Off Floating
Thumbnail** at the top of History or the Dashboard. You can turn it back on in **Settings →
Selection Context → Show Floating Thumbnail**. This affects screenshots in every app
on your Mac account. Agent Flow keeps your save folder and file format.

To choose a folder or change the preview in macOS, follow these steps.

1. Press **Shift–Command–5** to open [Screenshot](https://support.apple.com/guide/mac-help/mh26782/mac).
   Select a screenshot tool and click **Options**.
2. Under **Save to**, keep your usual folder or choose one such as **Desktop**.
   **Clipboard** and **Preview** don’t save a file there.
3. Untick **Show Floating Thumbnail** and press **Esc**. This affects all screenshots
   for your Mac account. Tick it again any time to get the preview back.

**Try it.** Start recording in Agent Flow. Press **Shift–Command–4** and drag over a
small area without holding Control. Look for the purple screenshot in the recorder
before you stop. If you keep the preview on, wait for it to disappear and the
screenshot to appear in Agent Flow.

If the file appears in Finder but the recorder misses it, check Agent Flow’s access
to that folder in **System Settings → Privacy & Security → Files & Folders**. Start a
new recording after changing folders. Agent Flow includes a local path. The receiving
app also needs access to that file to see the picture.

**Building from source?** The first-use installer turns off the preview automatically.
It leaves your folder and image format alone. From the source folder, run
`./scripts/configure-screenshot-capture.sh --check` to check the preview setting
without changing it. Omit `--check` to turn the preview off. Use the recording test above
to check capture.

### Codex message formatting

In Codex **Settings → General**, turn on **Plain text mode** for the message composer.
This keeps Agent Flow's Markdown links and LaTeX intact when you paste them; the sent
message can still render the formatting. With rich-text editing enabled, Codex can escape
the pasted Markdown instead. This is a Codex setting, separate from Agent Flow's Modes
and transcription model.

The **full prompt** link opens a local Markdown file on a standard installation.
If you use the separate [Response Preferences live viewer](https://github.com/EthanSK/response-preferences#open-a-live-file-viewer),
the link can open a visual timeline instead. If the viewer is unavailable, open the
matching `.md` file in `~/Library/Application Support/AgentFlow/Prompts/`.
The context skill works without the viewer.

For optional guidance on interpreting speech, selections, and screenshots,
put a UTF-8 Markdown file of up to 64 KiB at
`~/Library/Application Support/AgentFlow/Context Interpretation.md`. A symlink
to the installed `interpret-agent-flow-context/SKILL.md` works too. Agent Flow
copies it into the linked Markdown when the paste includes **Read the full
prompt**. The receiving agent can use that copy without opening the skill again.

### Add optional extras after installing the download

The ZIP contains the app only. Do not run `install-first-use.sh --all` after installing it:
that source-build installer deliberately refuses an existing app, even when an extras flag
is supplied.

- **Codex and Claude Code context skill:** clone the source once and run:

  ```sh
  git clone https://github.com/EthanSK/AgentFlow.git
  cd AgentFlow
  python3 scripts/install-context-skill.py
  python3 scripts/install-context-skill.py --check
  ```

  This needs Python 3, not a native app build. It installs one canonical folder at
  `~/.agents/skills/interpret-agent-flow-context`, with links from `~/.codex/skills`
  and `~/.claude/skills`. It refuses to replace existing different skills or links.
  Start a new Codex or Claude Code session to refresh its skill list. No global hooks,
  settings changes, API keys or background service are installed. The weekly skill
  update check asks before applying an available update and preserves local changes.
  In Claude Desktop, start a Code session using **This computer** and type
  `/interpret-agent-flow-context` to check that the skill is available. Local Code
  can read a screenshot path when the session has access to that file. Claude
  Chat, Cowork, and remote Code sessions need context they can access, such as
  inline text or an attached image.
- **Chrome video controls:** open the Dashboard’s **Set Up** section, or choose **Chrome Video Setup**
  under **Help & Resources**. The Mac Helper and Chrome Extension each have their own instructions and
  connection check. **Ask Agent** opens an editable Codex draft. **Copy Prompt** works with other local agents.
  [Install the signed Bridge app](companions/youtube-bridge/README.md#install) for its own updater and bundled Chrome host.

### Build from source instead

Use a Mac with full Xcode (including the SDKs listed in [BUILDING.md](BUILDING.md)),
CMake 3.28+, Git and internet access for the first dependency build:

```sh
git clone https://github.com/EthanSK/AgentFlow.git
cd AgentFlow
./scripts/install-first-use.sh
```

The script builds a locally signed Agent Flow app, verifies its bundle identity and signature,
installs it in `~/Applications`, and opens it. It refuses an existing Agent Flow app, including one under
its older name, rather than overwrite settings or interrupt a recording.
It also requires a persistent app process before reporting a successful launch.

For the signed Bridge release and Codex context skill, use
`./scripts/install-first-use.sh --all` **on a first installation only**. You can choose just
`--with-youtube-bridge` for Bridge or `--with-codex-skill` for the skill.
The read-only `--check` option reports
which local files exist and whether the floating thumbnail is disabled; it does not prove
that recording, screenshot capture, Chrome or mouse controls work.

If Agent Flow is already installed, do **not** use the first-use script. Read
[BUILDING.md](BUILDING.md) for the build/update boundary, preserve a rollback, and update only
when no recording or transcription is active. The companion has its own
[installer and update instructions](companions/youtube-bridge/README.md).

## Finish the parts macOS and Chrome cannot grant for you

If you skip setup or run the dictation practice again, check **Settings → Shortcuts →
Primary Shortcut** before recording. Starting the practice clears that shortcut.
Set it again if it’s blank, especially if a mouse button sends it.

1. In Agent Flow, grant **Microphone** and **Accessibility** when prompted, then choose your
   microphone. Screen Recording is needed only for capture features that request it.
   Review the device before recording; changing system output to a speaker is not a request to
   change your input. Do not grant access to a different app merely because its name looks similar.
2. Choose one voice model for all apps. For **GPT Live Transcribe**, get an
   [OpenAI API key](https://platform.openai.com/api-keys).
   [OpenAI bills API usage separately from ChatGPT](https://help.openai.com/en/articles/9039756).
   For **Gemini Live (Smart)**, get a [Gemini key in Google AI Studio](https://aistudio.google.com/apikey).
   Smart can interpret words meant for an agent as edits. Paste the matching key into setup
   and save it. Agent Flow stores it in macOS Keychain and sends audio to the provider you choose.
   Choose **Offline** to download Parakeet and transcribe on your Mac without an API key.
   AI actions like rewriting are optional. You can switch models later in **Model Catalog → Recommended**.
   Never paste an API key into a chat. Auto-send starts off; turn it on per app in Modes if you want
   Return pressed after paste. Check the sound settings too: fresh defaults mute system output
   while recording and pause media on built-in speakers.
3. For Agent Flow Bridge, follow [Chrome Video Setup](companions/youtube-bridge/setup/README.md)
   to find the unpacked extension folder, then load it in Chrome if setup asks. The extension asks to access HTTP and HTTPS sites,
   including signed-in pages. Verify the extension ID `kjcofljkanbdomkahdicnibojcoagmjl` and look for
   **Connected** next to **Chrome bridge** in its popup. In Agent Flow’s Chrome Video Setup, **Check Again**
   reports the Mac helper and Chrome connection separately.
4. If you installed the context skill, use a new Codex task or ask Codex to reload skills if it
   does not appear. The skill helps an agent interpret inline references; screenshot tags still
   contain **paths**, not uploaded image pixels.
5. If you want physical controls, map a mouse button to Agent Flow's configured Primary
   shortcut. Recording-start input capture is disabled; normal finish uses the keyboard-focused input.
   After a normal stop, Next can still select the currently focused input while transcription is pending.
   Read the [button glossary](TERMINOLOGY.md) and
   [destination guide](RECORDING_DESTINATIONS.md). Install and configure Agentic Mouse separately
   only if you want its additional controls.
6. For optional Chrome page details with selected text, enable **View → Developer → Allow
   JavaScript from Apple Events** in Chrome. Grant Agent Flow Automation access if macOS asks.
   Without browser scripting, selection capture can still use macOS Accessibility, but page
   title, URL and element details may be omitted.

## Verify the actual workflow

- Make a short disposable recording. Confirm live words appear in the black recorder and one
  final result pastes where you intended. Test auto-send only in a disposable input.
- While recording, mouse-highlight short text first in Codex, then in a disposable TextEdit document,
  and save a macOS screenshot to a file, not just the clipboard. Confirm both cyan selections and the purple screenshot path appear
  in capture order in the recorder and final message. Highlights use `<app_selection>`
  with their source app. Selection text is kept in full with whitespace intact, while the recorder shows a short preview.
  Some source apps impose their own limits before Agent Flow receives the text.
  Each separate highlight remains in order even if you speak nothing between them. Chrome can
  add page and DOM cues when browser scripting is available. Other apps work on a best-effort basis
  when they expose selected text through read-only macOS APIs. The receiving
  agent needs local access to the screenshot file to view its pixels.
  If a screenshot is missing, check the [save folder and preview setting](#set-up-screenshot-saving).
- If you installed the YouTube Bridge, play a disposable YouTube video, start dictation, and
  confirm that specific video pauses and resumes. An initially paused video must stay paused.
- If you installed Agentic Mouse, test its physical buttons separately. Installing Agent Flow
  does not program your mouse or prove device-specific shortcuts work.
- For VS Code, start recording and drag-select text in a disposable code editor, then a diff.
  Confirm each selection appears in the recorder and final `<app_selection>` message.
  Better Git's optional bridge reads a fresh selection in the focused editor, including drag,
  Shift-click and Command-A;
  automatic Git hunk navigation and stale selections are ignored. With Agent Flow build 487
  and Better Git 1.2.160, also try a highlight in the integrated terminal. A recent Code
  version must expose its local terminal-selection tool. With build 489 and Better Git
  1.2.162, also select text before starting Agent Flow: the existing editor or terminal
  highlight should appear before your first words without highlighting again. Agent Flow requests Code’s
  Accessibility tree to prove the pane, without changing saved settings or using Copy.
  Code can take about two seconds to expose its tree the first time; recording stays
  responsive while it prepares. Chat webviews still depend on their own Accessibility exposure.

### App support is best effort

Codex, Chrome and VS Code code-editor highlights have user-confirmed examples. The VS Code
diff bridge has isolated Mac test coverage, not everyday-use acceptance. Telegram's native selected
text is not reliably exposed: the optional highlight-area image fallback asks for consent and is
not exact selected text. Codex can omit rendered math or underlined words from selected text.
Highlighting text in Codex never takes a screenshot. Codex can leave out parts of a formula
or underlined words. Take a screenshot yourself during the recording to include them.
Other apps depend on their read-only Accessibility selection exposure;
not every rendered control or app supports it. Mouse and supported keyboard-selection gestures
are captured, but source-app limitations still apply.

Automatic paste includes highlights and screenshot paths only in the native Codex/ChatGPT,
Telegram and Claude apps. Browsers, editors and terminals receive spoken/typed prose without those tags.
Clipboard-only finishes keep the full context; raw/skip and assistant follow-up output omit it.
Click **Click to type** in the recorder to add typed words alongside speech and references; Enter
commits the typed section at the current observed speech position without stopping capture.
Shift+Enter adds a line break; Command+Enter finishes and sends. The normal finish action
pastes the message, with any still-open typing placed after the final speech.
Live recognition can revise earlier words, so XML position is an
approximate reading/speaking trail, not a precise timestamp.

For a guided agent-assisted setup, use the [companion setup prompt](companions/youtube-bridge/AGENT_SETUP.md)
and tell the agent which optional pieces you actually want. Report app build, app launch, native
host, Chrome extension, skill discovery and physical recording as separate checks; one successful
installer exit is not proof of all six.
