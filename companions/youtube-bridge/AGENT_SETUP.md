# Set up Agent Flow Bridge

Paste this into your local coding agent:

> Read the signed installation guide at https://github.com/EthanSK/AgentFlow/tree/main/companions/youtube-bridge#install and the shared Chrome setup guide. Inspect the existing Bridge app, native registration and Chrome extension separately. Reuse working components and preserve settings, recordings, replies, browser tabs and playback. Install the signed public Bridge ZIP if the app is missing. Build from source only for an explicitly requested development setup. Complete the authorized local Chrome setup through normal browser controls, including its folder picker when supported, and obtain any required confirmation at the action. Verify a fresh read-only connection. Do not rebuild or restart Agent Flow, change playback, or configure mouse hardware for this setup. Report installed versions, native registration, Chrome connection and any remaining user-only step separately.

## Agent procedure

1. Read the repository instructions and [signed installation guide](README.md#install). Check existing app paths, signatures and versions before making changes. Preserve unrelated work and personal Chrome tabs.
2. Download the published signed ZIP. Verify its checksum, Developer ID, notarization and Bridge identity before installation. Use the existing installation folder and signing identity for a replacement. Wait for the owning apps' recording, capture, reply and video-control work to finish. Use their current readiness checks; a running process or cached Chrome status is not an idle check.
3. Open the installed Bridge. Its signed bundle includes `Contents/Helpers/AgentFlowBridgeHost`; Chrome's native registration must point to that executable. Preserve the existing host name and extension origin. For a pre-updater installation, preserve the old registration for guarded rollback, then perform one normal extension Reload when idle after the new app is running. A registration change alone does not move an already-running host.
4. Open **Chrome Video Setup → Chrome Extension**. Reuse a working unpacked package. For a fresh signed installation, choose **Copy Extension Files**, then use the displayed stable folder. Never load Chrome directly from inside the app bundle, and never replace a newer working local package with the bundled copy.
5. Explain the extension's HTTP/HTTPS website access, including signed-in pages, before installation. In the intended personal Chrome profile, use `chrome://extensions`, Developer mode and **Load unpacked** with that folder. Chrome lists it as **Agent Flow Bridge**, with expected ID `kjcofljkanbdomkahdicnibojcoagmjl`. Preserve its ID, permissions and profile settings.
6. If browser-tab control cannot attach to Extensions, use the supported native Chrome controls and folder picker. Complete the permitted selection; return a step to the user only for an actual tool restriction or user-only action. Verify the displayed extension version afterward.
7. Use **Check Again**, the extension popup's **Chrome bridge** status, or H Chat's read-only video connection check. Require a fresh response; app installation and native registration do not prove Chrome is connected. Do not play, pause, seek, change volume or reload a playing page for this check.
8. Report each component's actual result. A real playback or physical Agentic Mouse test is separate and requires that requested scope. Use `scripts/uninstall.sh` only when removal is requested; Chrome's unpacked entry is managed separately.

## Development builds

Only for an explicitly requested source build, follow [Install from source for development](README.md#install-from-source-for-development). On Ethan's machines, use the established Mac Mini build workflow. The developer `scripts/install.sh` builds locally, registers an external host and creates its login LaunchAgent. Its checkout and `dist/extension` must remain in place. It is not the normal signed-app installation route.
