# Chrome video setup

Agent Flow’s Dashboard and the Bridge window can compile `ChromeVideoSetupModel.swift` and `ChromeVideoSetupWizard.swift` from this directory. Agent Flow’s Xcode project references these files directly. A standalone Bridge build can pass the same files to its existing menu app Swift compilation. The native messaging host and the Chrome package need neither file.

Create one `ChromeVideoSetupModel` per window and present `ChromeVideoSetupWizard(model:step:)` with the initial `.bridge` or `.chrome` step. The wizard owns the manual instructions, draft-only **Ask Agent** action and **Copy Prompt** fallback.

- `installation.bridge` checks the Mac helper and the Chrome native registration. `launchAgentConfigured` describes the login plist, independently from the running helper.
- `installation.chrome` is evidence from Chrome’s saved profile. If the profile is ambiguous or unreadable, report it as unverified. A saved extension entry does not establish a live connection.
- `connection` reports the result of one fresh, correlated version-one status exchange through the existing H Chat video protocol. An available reply takes priority over a negative reply during the same check. A timeout cannot prove that the extension is absent. This exchange sends no playback command.

Keep the private native runtime source and the public companion packaging ownership intact. Compiling the shared setup files into another consumer does not authorize replacing its installed executable.
