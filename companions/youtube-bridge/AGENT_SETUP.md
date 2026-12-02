# Set up Agent Flow and the YouTube companion

Paste this into your local coding agent:

> Read the Agent Flow README, BUILDING.md and companions/youtube-bridge/README.md in https://github.com/EthanSK/AgentFlow. Inspect my existing installation and preserve local settings. Build Agent Flow and its included YouTube companion using their documented requirements. Run the companion tests, then install it when no dictation is active. Load its unpacked extension in Chrome using the agent procedure below and verify automatic YouTube pause/resume using a disposable video. Do not copy Ethan's paths or private credentials. Report build, install, extension connection and actual playback verification separately.

## Agent procedure

1. Read the repository instructions. On Ethan's machines, native builds belong on his Mac Mini; use a task-owned directory. On another user's Mac, use their authorized build machine.
2. Inspect existing Agent Flow, companion and unpacked-extension paths. Preserve unrelated work and browser tabs. Do not install or restart during an active recording. Also account for spoken-reminder and hands-free reply holds before replacing an existing helper. Use the owning system's established admission/lease checks; a cached bridge status alone does not prove every hold is idle. Preserve unknown activity rather than stopping it to install.
3. Build the main app from the repo root using BUILDING.md. Use your own transcription provider credentials or a supported local model; no private proxy is bundled.
4. Run `./scripts/test.sh` and `./scripts/build.sh` from this directory. Confirm the native host and menu app signatures with `codesign --verify --strict`, and confirm `dist/extension/manifest.json` exists.
5. Run `./scripts/install.sh` on the target Mac when safe. Follow the [shared temporary app staging rule](~/.codex/skills/development-workflow/references/macos-app-artifacts.md#temporary-staging-for-installed-apps). It rebuilds locally, registers the host for Google Chrome, copies the menu app to `~/Applications`, and creates its login LaunchAgent. Keep this directory in a stable location.
6. Explain the optional extension's all-HTTP/HTTPS website permission, including signed-in pages, before installation. In `chrome://extensions`, enable Developer mode and load this directory's `dist/extension`. Chrome lists it as **Agent Flow Bridge**. The expected extension ID is `kjcofljkanbdomkahdicnibojcoagmjl`. Accept website access only with the user's authorization, and reload only disposable video test tabs to inject the content script.
7. Open the extension's status page. Confirm the bridge connection and watched test tab. Do not infer connection from a successful build alone.
8. Play the test video, start real Agent Flow dictation, and verify it pauses. Finish dictation and verify that same video resumes. Repeat with an initially paused video: it must stay paused. Manually take over playback during dictation: the final stop must preserve your choice.
9. If Agentic Mouse is installed, check its documented seek, volume, speed and tab-history controls separately. Its hardware configuration is not bundled here. Current Agent Flow source emits the preserving-playback notification for its recording-time clipboard finish; verify the installed app version before claiming that gesture works on the user's Mac.
10. Record which runtime and physical checks actually passed. Mock tests do not prove installed playback behavior. Use `scripts/uninstall.sh` only when removal is requested; Chrome's unpacked entry is removed separately in its extension manager.

## If browser tab control cannot open Extensions

Use the supported native Chrome controls if browser tab automation cannot attach to `chrome://extensions`. Verify the intended Chrome profile and the matching unpacked package, then use **Load unpacked** and the native folder picker. Complete the selection after explaining the requested site access and obtaining any confirmation required by the tool. Hand the step back only if the supported controls cannot complete it. A successfully selected folder should be followed by checking the extension's version and a fresh read-only connection reply from the Bridge.
